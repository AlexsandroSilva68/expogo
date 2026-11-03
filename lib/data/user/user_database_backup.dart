import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'sqlite_journal.dart';
import 'sqlite_value_codec.dart';
import 'user_database_gate.dart';
import 'user_database_materializer.dart';
import 'user_database_seal.dart';
import 'user_database_source_capture.dart';

/// Backup v0 publicado (ou reaproveitado). **Só dados**, nenhuma conexão.
class PublishedBackup {
  /// `<backupDir>/expogo_usuario.v0.backup`.
  final String containerPath;
  final String bakPath;
  final String sealPath;
  final UserDatabaseSeal seal;

  /// `true` quando um par já publicado, íntegro e com o mesmo S0, foi
  /// reaproveitado sem nenhuma escrita.
  final bool reused;

  /// Staging de onde o par veio (`null` quando [reused]).
  final String? stagingPath;

  const PublishedBackup({
    required this.containerPath,
    required this.bakPath,
    required this.sealPath,
    required this.seal,
    required this.reused,
    this.stagingPath,
  });
}

/// Pontos de injeção **só para testes de falha e de corrida**.
class BackupHooks {
  const BackupHooks({
    this.writeSeal,
    this.beforePublish,
    this.renameDirectory,
    this.afterPublish,
  });

  /// Grava os bytes do selo no arquivo do staging (já reservado).
  final Future<void> Function(File file, List<int> bytes)? writeSeal;

  /// Chamado depois da última checagem do destino e antes do `rename`.
  final Future<void> Function(String containerPath)? beforePublish;

  /// Publica o diretório do staging no destino.
  final Future<Directory> Function(Directory staged, String target)?
  renameDirectory;

  /// Chamado logo após o `rename`, antes da conferência final.
  final Future<void> Function(String containerPath)? afterPublish;
}

/// Orquestração isolada do backup v0 do banco do visitante (F5.3.2B2.2b-5).
///
/// Inerte (não ligada ao app). [step] é um `PreparationStep` para
/// `UserDatabaseGate.prepare`; o gate garante só que não haja duas
/// preparações na mesma instância, não a exclusão de outros acessos ao
/// arquivo (premissa P1; exclusão do `MinhaFeiraStore` é da integração).
///
/// Sequência: pré-verificação → captura consistente
/// ([captureConsistentSource]) → reaproveitamento → staging exclusivo →
/// materialização → selo → selo gravado e relido → nova verificação →
/// **um único `Directory.rename`** do staging para
/// `<backupDir>/expogo_usuario.v0.backup/` → conferência do par publicado.
///
/// **Publicação sem perda de conteúdo:** pelo contrato do `dart:io`,
/// `Directory.rename` falha se o destino for arquivo, link ou diretório não
/// vazio; o par aparece inteiro ou não aparece. **Em POSIX, um diretório
/// vazio que surja no destino durante a corrida é substituído** (nenhum
/// dado se perde). No cenário operacional esperado, o `Directory.rename`
/// publica o diretório de forma atômica. **Não há garantia de durabilidade
/// após queda de energia**: o `dart:io` não sincroniza o diretório
/// (`fsync`). Depois de uma reinicialização, o estado encontrado precisa
/// ser inspecionado e validado; nenhum par é válido sem selo íntegro e
/// [verifySeal] bem-sucedido.
///
/// **Falhas:** antes da publicação, os [StepResult] dos componentes são
/// preservados; a partir da chamada ao `rename`, qualquer falha ou dúvida é
/// [StepUncertain], sem repetição automática. Nada é apagado: staging
/// incompleto nunca é backup válido, e o que existir no destino nunca é
/// sobrescrito.
class UserDatabaseBackup {
  UserDatabaseBackup({
    required this.factory,
    required this.sourcePath,
    required this.backupDir,
    this.hooks = const BackupHooks(),
  });

  final DatabaseFactory factory;
  final String sourcePath;
  final String backupDir;
  final BackupHooks hooks;

  static const String containerName = 'expogo_usuario.v0.backup';
  static const String bakName = 'expogo_usuario.v0.bak';
  static const String sealName = 'expogo_usuario.v0.bak.selo.json';
  static const String stagingParentName = 'expogo_preparacao';

  String get containerPath => p.join(backupDir, containerName);

  /// Compatível com `PreparationStep<PublishedBackup>`.
  Future<StepResult<PublishedBackup>> step(PreparationAttempt attempt) =>
      run();

  Future<StepResult<PublishedBackup>> run() async {
    // ------------------------------------------- 1. pré-verificação
    final FileSystemEntityType existing;
    try {
      final problem = await _preCheck();
      if (problem != null) return StepRefused(problem);
      existing = await _type(containerPath);
      if (existing != FileSystemEntityType.notFound &&
          existing != FileSystemEntityType.directory) {
        return StepRefused(
          'destino $containerPath existe e não é diretório ($existing)',
        );
      }
    } on IOException catch (e) {
      return StepRetryable('pré-verificação falhou: $e');
    }

    // ------------------------------------------- 2. captura consistente
    final captured = await captureConsistentSource(factory, sourcePath);
    final MaterializationSource src;
    switch (captured) {
      case StepSucceeded(:final value):
        src = value;
      case StepRefused(:final motivo):
        return StepRefused(motivo);
      case StepRetryable(:final motivo):
        return StepRetryable(motivo);
      case StepUncertain(:final motivo):
        return StepUncertain(motivo);
    }

    // Um journal que ficou "quente" durante a captura (escritor
    // concorrente, fora da premissa P1) invalida a captura.
    try {
      final journal = await journalProblem(sourcePath);
      if (journal != null) return StepRefused('depois da captura: $journal');
    } on IOException catch (e) {
      return StepRetryable('conferência do -journal falhou: $e');
    }

    // ------------------------------------------- 3. reaproveitamento
    if (existing == FileSystemEntityType.directory) {
      return _reuse(src);
    }

    // ------------------------------------------- 4–8. staging
    final Directory staging;
    final Directory pub;
    final Directory verif;
    try {
      final parent = Directory(p.join(backupDir, stagingParentName));
      await parent.create();
      if (await _type(parent.path) != FileSystemEntityType.directory) {
        return StepRefused('${parent.path} não é diretório');
      }
      staging = await parent.createTemp('tentativa_');
      pub = await Directory(p.join(staging.path, 'pub')).create();
      verif = await Directory(p.join(staging.path, 'verif')).create();
    } on IOException catch (e) {
      return StepRetryable('staging não pôde ser criado: $e');
    }
    final stagedBak = p.join(pub.path, bakName);
    final stagedSeal = p.join(pub.path, sealName);

    final materialized = await UserDatabaseMaterializer(factory: factory)
        .materialize(
          src,
          targetPath: stagedBak,
          verificationParent: verif.path,
          forbiddenPaths: [sourcePath],
        );
    final MaterializedCandidate candidate;
    switch (materialized) {
      case StepSucceeded(:final value):
        candidate = value;
      case StepRefused(:final motivo):
        return StepRefused('materialização: $motivo');
      case StepRetryable(:final motivo):
        return StepRetryable('materialização: $motivo');
      case StepUncertain(:final motivo):
        return StepUncertain('materialização: $motivo');
    }

    final sealed = await sealCandidate(src, candidate);
    final UserDatabaseSeal seal;
    switch (sealed) {
      case StepSucceeded(:final value):
        seal = value;
      case StepRefused(:final motivo):
        return StepRefused('selo: $motivo');
      case StepRetryable(:final motivo):
        return StepRetryable('selo: $motivo');
      case StepUncertain(:final motivo):
        return StepUncertain('selo: $motivo');
    }

    try {
      final file = File(stagedSeal);
      await file.create(exclusive: true);
      final bytes = encodeSeal(seal);
      await (hooks.writeSeal ?? _writeFlushed)(file, bytes);
      final reread = await file.readAsBytes();
      if (!_sameBytes(reread, bytes)) {
        return const StepRefused('selo relido difere do gravado');
      }
      if (decodeSeal(reread) != seal) {
        return const StepRefused('selo relido não decodifica no mesmo valor');
      }
      final pair = await _pairProblem(pub.path);
      if (pair != null) return StepRefused('staging: $pair');
    } on IOException catch (e) {
      return StepRetryable('gravação do selo no staging falhou: $e');
    } on UserDatabaseSealFormatException catch (e) {
      return StepRefused('selo relido inválido: $e');
    }
    switch (await verifySeal(seal, stagedBak)) {
      case StepSucceeded():
        break;
      case StepRefused(:final motivo):
        return StepRefused('candidato antes da publicação: $motivo');
      case StepRetryable(:final motivo):
        return StepRetryable('candidato antes da publicação: $motivo');
      case StepUncertain(:final motivo):
        return StepUncertain('candidato antes da publicação: $motivo');
    }

    // ------------------------------------------- 9. publicação
    try {
      if (await _type(containerPath) != FileSystemEntityType.notFound) {
        return StepRefused('destino $containerPath surgiu antes da publicação');
      }
    } on IOException catch (e) {
      return StepRetryable('checagem final do destino falhou: $e');
    }
    // A partir daqui: qualquer falha ou dúvida é StepUncertain.
    try {
      await hooks.beforePublish?.call(containerPath);
      await (hooks.renameDirectory ?? _rename)(pub, containerPath);
      await hooks.afterPublish?.call(containerPath);
    } catch (e) {
      return StepUncertain(
        'publicação por rename falhou ou é incerta: $e; staging '
        '${staging.path} preservado',
      );
    }

    // ------------------------------------------- 10. conferência final
    try {
      final verified = await _verifyPublished(seal);
      if (verified != null) {
        return StepUncertain('par publicado não confere: $verified');
      }
    } catch (e) {
      return StepUncertain('conferência do par publicado falhou: $e');
    }
    return StepSucceeded(
      PublishedBackup(
        containerPath: containerPath,
        bakPath: p.join(containerPath, bakName),
        sealPath: p.join(containerPath, sealName),
        seal: seal,
        reused: false,
        stagingPath: staging.path,
      ),
    );
  }

  // ======================================================================

  /// Tamanho do cabeçalho do rollback journal do SQLite.
  static const int journalHeaderBytes = sqliteJournalHeaderBytes;

  /// Motivo de recusa do `-journal` da origem, ou `null` se ele não indica
  /// recuperação pendente ([inspectRollbackJournal]). **Só leitura**: nunca
  /// apaga nem altera o journal.
  ///
  /// - `ausente`, `vazio` ou `residual` (magic zerado — inclusive o journal
  ///   do modo `PERSIST` depois do commit e o de uma transação interrompida
  ///   antes de escrever no banco): sem pendência. A confirmação é a própria
  ///   captura, que lê a origem numa conexão somente leitura: se o SQLite
  ///   considerasse o journal quente, essa leitura falharia;
  /// - `ativo` (magic do SQLite presente): recusa. A recuperação transacional
  ///   precisa acontecer antes, pela preparação (`UserDatabaseRecovery`);
  /// - `invalido`: recusa.
  static Future<String?> journalProblem(String sourcePath) async {
    final j = await inspectRollbackJournal(sourcePath);
    if (j.semPendencia) return null;
    return 'origem com -journal ${j.state.name} (${j.length} bytes): '
        '${j.motivo}';
  }

  /// Origem: arquivo regular sem journal pendente ([journalProblem]) e sem
  /// WAL. Diretório-base: diretório real.
  Future<String?> _preCheck() async {
    if (await _type(sourcePath) != FileSystemEntityType.file) {
      return 'origem ausente ou não regular: $sourcePath';
    }
    final journal = await journalProblem(sourcePath);
    if (journal != null) return journal;
    for (final suffix in ['-wal', '-shm']) {
      if (await _type('$sourcePath$suffix') != FileSystemEntityType.notFound) {
        return 'origem com $suffix presente';
      }
    }
    if (await _type(backupDir) != FileSystemEntityType.directory) {
      return 'diretório de backup ausente ou não regular: $backupDir';
    }
    return null;
  }

  /// Reaproveita o par publicado só se ele estiver exato, íntegro e com o
  /// mesmo S0 da captura atual. Nunca escreve nem apaga.
  Future<StepResult<PublishedBackup>> _reuse(MaterializationSource src) async {
    final bakPath = p.join(containerPath, bakName);
    final sealPath = p.join(containerPath, sealName);
    final UserDatabaseSeal seal;
    try {
      final pair = await _pairProblem(containerPath);
      if (pair != null) {
        return StepRefused('par publicado não reaproveitável: $pair');
      }
      seal = decodeSeal(await File(sealPath).readAsBytes());
    } on UserDatabaseSealFormatException catch (e) {
      return StepRefused('selo publicado inválido: $e');
    } on IOException catch (e) {
      return StepRetryable('leitura do par publicado falhou: $e');
    }
    switch (await verifySeal(seal, bakPath)) {
      case StepSucceeded():
        break;
      case StepRefused(:final motivo):
        return StepRefused('par publicado adulterado: $motivo');
      case StepRetryable(:final motivo):
        return StepRetryable('par publicado: $motivo');
      case StepUncertain(:final motivo):
        return StepUncertain('par publicado: $motivo');
    }
    final app = src.capture.snapshot.app;
    final List<int> canonical;
    try {
      canonical = encodeS0AppCanonical(app);
    } on S0CanonicalEncodingException catch (e) {
      return StepRefused('S0 atual não serializável: $e');
    }
    if (canonical.length != seal.s0AppBytes ||
        sha256.convert(canonical).toString() != seal.s0AppSha256 ||
        app.userVersion != seal.userVersion ||
        src.textBytes.encoding != seal.encoding ||
        src.capture.classe.name != seal.classe) {
      return const StepRefused(
        'par publicado é de outro S0; nada é sobrescrito',
      );
    }
    return StepSucceeded(
      PublishedBackup(
        containerPath: containerPath,
        bakPath: bakPath,
        sealPath: sealPath,
        seal: seal,
        reused: true,
      ),
    );
  }

  /// O diretório precisa conter **exatamente** os dois arquivos regulares.
  static Future<String?> _pairProblem(String dir) async {
    final entries = await Directory(dir).list(followLinks: false).toList();
    final names = {for (final e in entries) p.basename(e.path)};
    if (entries.length != 2 || !names.containsAll([bakName, sealName])) {
      return 'conteúdo inesperado em $dir: ${names.toList()..sort()}';
    }
    for (final name in [bakName, sealName]) {
      if (await _type(p.join(dir, name)) != FileSystemEntityType.file) {
        return '$name não é arquivo regular';
      }
    }
    return null;
  }

  Future<String?> _verifyPublished(UserDatabaseSeal seal) async {
    if (await _type(containerPath) != FileSystemEntityType.directory) {
      return 'destino não é diretório';
    }
    final pair = await _pairProblem(containerPath);
    if (pair != null) return pair;
    final published = decodeSeal(
      await File(p.join(containerPath, sealName)).readAsBytes(),
    );
    if (published != seal) return 'selo publicado diferente do gerado';
    final verified = await verifySeal(seal, p.join(containerPath, bakName));
    return switch (verified) {
      StepSucceeded() => null,
      StepRefused(:final motivo) ||
      StepRetryable(:final motivo) ||
      StepUncertain(:final motivo) => motivo,
    };
  }

  static Future<FileSystemEntityType> _type(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  static Future<void> _writeFlushed(File file, List<int> bytes) =>
      file.writeAsBytes(bytes, flush: true);

  static Future<Directory> _rename(Directory staged, String target) =>
      staged.rename(target);

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
