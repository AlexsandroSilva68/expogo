import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'user_database_backup.dart';
import 'user_database_gate.dart';
import 'user_database_marker.dart';
import 'user_database_seal.dart';

/// Relatório da limpeza: o que saiu e o que ficou (com o motivo).
class StagingCleanupReport {
  final List<String> removidas;
  final Map<String, String> preservadas;

  /// Motivo para não ter examinado nada (pré-condição não atendida).
  final String? naoExecutada;

  const StagingCleanupReport({
    this.removidas = const [],
    this.preservadas = const {},
    this.naoExecutada,
  });

  @override
  String toString() =>
      'StagingCleanupReport(removidas: $removidas, preservadas: $preservadas'
      '${naoExecutada == null ? '' : ', não executada: $naoExecutada'})';
}

/// Limpeza **conservadora** das pastas `tentativa_*` que o backup v0 deixa
/// em `expogo_preparacao/`.
///
/// ## Quando roda
///
/// Só com **todas** as pré-condições:
/// - o marcador é válido e está `pronto` (nenhuma preparação em andamento);
/// - o backup oficial `expogo_usuario.v0.backup/` existe e o selo confere
///   com o arquivo ([verifySeal]).
///
/// Sem backup oficial (instalação nova) ou com qualquer dúvida, nada é
/// examinado nem apagado.
///
/// ## O que pode sair
///
/// Uma pasta `tentativa_<sufixo>` (diretório real, não link) cujo conteúdo é
/// **exatamente** a estrutura que o backup cria e nada mais:
/// - `verif/verif_<sufixo>/` com só `candidato.db`, de bytes iguais aos do
///   backup oficial (tamanho e SHA-256): cópia de verificação;
/// - `pub/` vazio (publicado por `rename`) ou com exatamente o par `bak` +
///   selo, selo igual ao oficial **e** `.bak` local conferido por
///   [verifySeal] (cópia duplicada de uma tentativa interrompida).
///
/// Qualquer auxiliar SQLite (`-journal`, `-wal`, `-shm`) em qualquer ponto
/// preserva a pasta inteira.
///
/// ## O que nunca sai
///
/// O backup oficial, o marcador (válido ou inválido), as evidências
/// `recuperacao_*`, qualquer entrada que não seja `tentativa_*`, e qualquer
/// `tentativa_*` com conteúdo desconhecido, link, `pub` com selo ausente,
/// ilegível ou diferente do oficial (pode guardar dados de outro momento).
/// Na dúvida, preserva.
class UserDatabaseStagingCleanup {
  UserDatabaseStagingCleanup({
    required this.backupDir,
    required this.markerStore,
  });

  /// Pasta que contém `expogo_usuario.v0.backup/` e `expogo_preparacao/`.
  final String backupDir;
  final InstallationMarkerStore markerStore;

  static final RegExp _tentativa = RegExp(r'^tentativa_[A-Za-z0-9]+$');
  static final RegExp _verif = RegExp(r'^verif_[A-Za-z0-9]+$');

  String get _stagingParent =>
      p.join(backupDir, UserDatabaseBackup.stagingParentName);

  Future<StagingCleanupReport> run() async {
    try {
      final marker = await markerStore.read();
      if (marker is! MarkerValid || marker.marker.estado != MarkerState.pronto) {
        return const StagingCleanupReport(
          naoExecutada: 'marcador não está pronto',
        );
      }
      final official = await _officialSeal();
      if (official == null) {
        return const StagingCleanupReport(
          naoExecutada: 'sem backup oficial verificado',
        );
      }
      if (await FileSystemEntity.type(_stagingParent, followLinks: false) !=
          FileSystemEntityType.directory) {
        return const StagingCleanupReport(naoExecutada: 'sem pasta de preparação');
      }

      final removidas = <String>[];
      final preservadas = <String, String>{};
      final entries = await Directory(_stagingParent).list(followLinks: false).toList();
      for (final e in entries) {
        final name = p.basename(e.path);
        if (!_tentativa.hasMatch(name)) continue; // não é desta política
        final type = await FileSystemEntity.type(e.path, followLinks: false);
        if (type != FileSystemEntityType.directory) {
          preservadas[name] = 'não é diretório real ($type)';
          continue;
        }
        final reason = await _whyKeep(e.path, official);
        if (reason != null) {
          preservadas[name] = reason;
          continue;
        }
        try {
          await Directory(e.path).delete(recursive: true);
          removidas.add(name);
        } on IOException catch (err) {
          preservadas[name] = 'remoção falhou: $err';
        }
      }
      return StagingCleanupReport(removidas: removidas, preservadas: preservadas);
    } on IOException catch (e) {
      return StagingCleanupReport(naoExecutada: 'E/S: $e');
    }
  }

  /// Selo do backup oficial, só se o par existir e conferir.
  Future<UserDatabaseSeal?> _officialSeal() async {
    final container = p.join(backupDir, UserDatabaseBackup.containerName);
    final sealFile = File(p.join(container, UserDatabaseBackup.sealName));
    if (!await sealFile.exists()) return null;
    final UserDatabaseSeal seal;
    try {
      seal = decodeSeal(await sealFile.readAsBytes());
    } on UserDatabaseSealFormatException {
      return null;
    }
    final verified = await verifySeal(
      seal,
      p.join(container, UserDatabaseBackup.bakName),
    );
    return verified is StepSucceeded ? seal : null;
  }

  /// `null` se a pasta é comprovadamente dispensável; senão, o motivo.
  Future<String?> _whyKeep(String dir, UserDatabaseSeal official) async {
    final entries = await Directory(dir).list(followLinks: false).toList();
    for (final e in entries) {
      final name = p.basename(e.path);
      final type = await FileSystemEntity.type(e.path, followLinks: false);
      if (type != FileSystemEntityType.directory) {
        return 'entrada desconhecida: $name';
      }
      if (name == 'verif') {
        final reason = await _whyKeepVerif(e.path, official);
        if (reason != null) return reason;
      } else if (name == 'pub') {
        final reason = await _whyKeepPub(e.path, official);
        if (reason != null) return reason;
      } else {
        return 'entrada desconhecida: $name';
      }
    }
    return null;
  }

  /// `verif/verif_*/` com **só** `candidato.db`, cujos bytes (tamanho e
  /// SHA-256) são os do backup oficial. Qualquer auxiliar SQLite
  /// (`-journal`, `-wal`, `-shm`) ou outro arquivo preserva a pasta.
  Future<String?> _whyKeepVerif(String dir, UserDatabaseSeal official) async {
    for (final e in await Directory(dir).list(followLinks: false).toList()) {
      final name = p.basename(e.path);
      if (!_verif.hasMatch(name) ||
          await FileSystemEntity.type(e.path, followLinks: false) !=
              FileSystemEntityType.directory) {
        return 'verificação com entrada desconhecida: $name';
      }
      final files = await Directory(e.path).list(followLinks: false).toList();
      if (files.isEmpty) continue; // pasta de verificação vazia
      if (files.length != 1 || p.basename(files.single.path) != 'candidato.db') {
        return 'verificação com arquivos inesperados (auxiliar ou desconhecido)';
      }
      final copy = files.single.path;
      if (await FileSystemEntity.type(copy, followLinks: false) !=
          FileSystemEntityType.file) {
        return 'verificação com entrada que não é arquivo';
      }
      final (length, digest) = await _hash(copy);
      if (length != official.fileBytes || digest != official.fileSha256) {
        return 'cópia de verificação diferente do backup oficial';
      }
    }
    return null;
  }

  /// `pub/` vazio (publicado) ou com **exatamente** o par `bak` + selo:
  /// selo legível e igual ao oficial **e** [verifySeal] sobre o `.bak`
  /// local (bytes, tamanho e ausência de auxiliares). Par incompleto,
  /// auxiliar SQLite, arquivo desconhecido ou falha de validação preservam.
  Future<String?> _whyKeepPub(String dir, UserDatabaseSeal official) async {
    final names = <String>{};
    for (final e in await Directory(dir).list(followLinks: false).toList()) {
      if (await FileSystemEntity.type(e.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return 'pub com entrada que não é arquivo';
      }
      names.add(p.basename(e.path));
    }
    if (names.isEmpty) return null;
    const bak = UserDatabaseBackup.bakName;
    const sealName = UserDatabaseBackup.sealName;
    if (names.length != 2 || !names.containsAll({bak, sealName})) {
      return 'pub incompleto, com auxiliar ou arquivo desconhecido: '
          '${names.toList()..sort()}';
    }
    final UserDatabaseSeal seal;
    try {
      seal = decodeSeal(await File(p.join(dir, sealName)).readAsBytes());
    } on UserDatabaseSealFormatException {
      return 'pub com selo ilegível';
    }
    if (seal != official) return 'pub com cópia diferente do backup oficial';
    final verified = await verifySeal(seal, p.join(dir, bak));
    if (verified is! StepSucceeded) {
      return 'pub com .bak que não confere com o selo';
    }
    return null;
  }

  static Future<(int, String)> _hash(String path) async {
    var length = 0;
    final digest = await sha256
        .bind(File(path).openRead().map((chunk) {
          length += chunk.length;
          return chunk;
        }))
        .single;
    return (length, digest.toString());
  }
}
