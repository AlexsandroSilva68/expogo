import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'sqlite_journal.dart';
import 'user_database_exclusivity.dart';

/// Resultado da verificação/recuperação transacional.
sealed class RecoveryOutcome {
  const RecoveryOutcome();
}

/// O `-journal` não indica recuperação pendente; nada foi aberto.
class RecoveryNotNeeded extends RecoveryOutcome {
  final JournalInspection journal;
  const RecoveryNotNeeded(this.journal);
}

/// O SQLite desfez a transação interrompida no original. A evidência de
/// pré-recuperação, o ensaio e o estado posterior estão em [evidenceDir].
class RecoveryDone extends RecoveryOutcome {
  final String evidenceDir;
  final JournalInspection antes;
  final JournalInspection depois;
  const RecoveryDone(this.evidenceDir, this.antes, this.depois);
}

/// Estado não reconhecido ou condição insegura: o original **não** foi
/// aberto com escrita.
class RecoveryRefused extends RecoveryOutcome {
  final String motivo;
  final String? evidenceDir;

  /// Se uma nova tentativa num boot seguinte faz sentido.
  final bool transitoria;
  const RecoveryRefused(this.motivo, {this.evidenceDir, this.transitoria = false});
}

/// A recuperação foi tentada no original e não se confirmou. A evidência
/// de pré-recuperação continua íntegra em [evidenceDir]; nada é restaurado
/// automaticamente.
class RecoveryFailed extends RecoveryOutcome {
  final String motivo;
  final String? evidenceDir;
  final bool transitoria;
  const RecoveryFailed(this.motivo, {this.evidenceDir, this.transitoria = false});
}

/// Cópia de arquivo (substituível nos testes de falha).
typedef RecoveryCopy = Future<void> Function(String from, String to);

Future<void> _defaultCopy(String from, String to) async {
  await File(from).copy(to);
}

/// Recuperação **transacional** do banco do visitante: o próprio SQLite
/// desfaz uma transação interrompida durante a escrita (hot journal), antes
/// de qualquer leitura, backup ou migração.
///
/// ## Não é restauração
///
/// Recuperação devolve o banco ao **último estado confirmado**, pelo
/// `-journal`. Restauração a partir do backup (P8) é outra coisa, manual e
/// fora desta etapa. A evidência gravada aqui **não** é backup operacional.
///
/// ## Sequência (qualquer falha interrompe; o original fica intocado)
///
/// 1. **Classificação** do journal: só `ativo` segue. Banco regular; nenhum
///    outro arquivo `<banco>-*` além do `-journal` (WAL, super-journal ou
///    desconhecido ⇒ recusa).
/// 2. **Exclusividade, garantida à parte** (o erro do SQLite não a prova):
///    trava de recuperação por caminho neste processo; nenhuma conexão de
///    uso aberta ([UserDatabaseExclusivity]); e hashes estáveis do banco e
///    do journal da captura até imediatamente antes da abertura gravável.
/// 3. **Captura integral**: banco e journal copiados para uma pasta
///    exclusiva como `banco_anterior.bin` e `journal_anterior.bin` (nomes
///    que o SQLite nunca associa), com SHA-256 conferido nas cópias e no
///    original depois da cópia.
/// 4. **Necessidade**: uma abertura somente leitura do original precisa
///    falhar com `SQLITE_READONLY_ROLLBACK` (o SQLite exige desfazer). Leitura
///    bem-sucedida ou outro erro ⇒ recusa.
/// 5. **Ensaio isolado**: a pasta `ensaio/` recebe o par com os nomes
///    corretos (`<banco>` e `<banco>-journal`), reconstruído das cópias, e é
///    aberta com a **mesma fábrica e as mesmas opções** que serão usadas no
///    original (no Android, o mesmo `SQLiteDatabase` gravável do sqflite, com
///    o tratamento padrão de corrupção). Precisa terminar com o arquivo
///    presente, o journal sem pendência e `integrity_check` = `ok`. O sucesso
///    do ensaio não é garantia: só um pré-requisito.
/// 6. **Revalidação**: trava, conexões, outros arquivos, hashes e a
///    necessidade (passo 4) de novo.
/// 7. **Original**: conexão gravável, sem versão, que só executa
///    `PRAGMA integrity_check` (a primeira leitura faz o SQLite desfazer) e
///    `PRAGMA user_version`. Depois: o arquivo precisa existir, o journal
///    sem pendência e a integridade `ok`.
///
/// ## Risco conhecido (Android)
///
/// O `sqflite_android` abre em modo gravável com o tratamento padrão do
/// Android, que **apaga** o arquivo se o SQLite reportar corrupção, e não
/// permite trocá-lo. O ensaio no mesmo caminho de abertura e a evidência
/// integral reduzem, mas não eliminam, esse risco no original. Uma abertura
/// nativa com tratamento próprio exigiria um canal Kotlin (não implementado).
class UserDatabaseRecovery {
  UserDatabaseRecovery({
    required this.factory,
    required this.databasePath,
    required this.evidenceParent,
    DateTime Function()? now,
    RecoveryCopy? copyFile,
  }) : _now = now ?? (() => DateTime.now().toUtc()),
       _copy = copyFile ?? _defaultCopy;

  final DatabaseFactory factory;
  final String databasePath;

  /// Pasta onde a evidência é criada (`recuperacao_<instante>_*`).
  final String evidenceParent;
  final DateTime Function() _now;
  final RecoveryCopy _copy;

  /// Mesmas opções no ensaio e no original.
  static OpenDatabaseOptions get _writableOptions =>
      OpenDatabaseOptions(singleInstance: false);

  String get _journalPath => '$databasePath-journal';

  Future<RecoveryOutcome> run() async {
    final JournalInspection antes;
    try {
      antes = await inspectRollbackJournal(databasePath);
    } on IOException catch (e) {
      return RecoveryRefused('leitura do journal falhou: $e', transitoria: true);
    }
    if (antes.state == JournalState.invalido) return RecoveryRefused(antes.motivo);
    if (antes.state != JournalState.ativo) return RecoveryNotNeeded(antes);

    if (!UserDatabaseExclusivity.tryBeginRecovery(databasePath)) {
      return const RecoveryRefused(
        'outra recuperação deste banco está em andamento',
        transitoria: true,
      );
    }
    try {
      return await _recover(antes);
    } finally {
      UserDatabaseExclusivity.endRecovery(databasePath);
    }
  }

  Future<RecoveryOutcome> _recover(JournalInspection antes) async {
    // 1–2. Arquivos e exclusividade.
    final unsafe = await _unsafeConditions();
    if (unsafe != null) return RecoveryRefused(unsafe.$1, transitoria: unsafe.$2);

    // 3. Captura integral, com hashes conferidos.
    final String evidence;
    final _Pair original;
    try {
      original = await _Pair.read(databasePath, _journalPath);
      await Directory(evidenceParent).create(recursive: true);
      final stamp = _now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
      evidence = (await Directory(evidenceParent).createTemp('recuperacao_${stamp}_')).path;
    } on IOException catch (e) {
      return RecoveryRefused('captura não pôde começar: $e', transitoria: true);
    }
    final dbCopy = p.join(evidence, 'banco_anterior.bin');
    final journalCopy = p.join(evidence, 'journal_anterior.bin');
    try {
      await _copy(databasePath, dbCopy);
      await _copy(_journalPath, journalCopy);
      final copies = await _Pair.read(dbCopy, journalCopy);
      final again = await _Pair.read(databasePath, _journalPath);
      if (copies != original) {
        return RecoveryRefused(
          'cópia da evidência não confere com o original',
          evidenceDir: evidence,
          transitoria: true,
        );
      }
      if (again != original) {
        return RecoveryRefused(
          'o original mudou durante a captura (possível escritor ativo)',
          evidenceDir: evidence,
          transitoria: true,
        );
      }
      await _writeJson(p.join(evidence, 'estado_anterior.json'), {
        'nota': 'evidência de pré-recuperação; NÃO é backup operacional '
            'validado e nunca é restaurada automaticamente',
        'instante': _now().toIso8601String(),
        'journal': _describe(antes),
        'original': original.toJson(),
        'copias': {
          'banco_anterior.bin': copies.db.toJson(),
          'journal_anterior.bin': copies.journal.toJson(),
        },
      });
    } catch (e) {
      return RecoveryRefused(
        'captura da evidência falhou: $e',
        evidenceDir: evidence,
        transitoria: true,
      );
    }

    // 4. Necessidade, confirmada pelo SQLite (não prova exclusividade).
    final need = await _needsRollback();
    if (need != null) return RecoveryRefused(need.$1, evidenceDir: evidence, transitoria: need.$2);

    // 5. Ensaio isolado, pelo mesmo caminho de abertura.
    final trial = await _trial(evidence, dbCopy, journalCopy, original);
    if (trial != null) {
      return RecoveryRefused('ensaio da recuperação falhou: $trial', evidenceDir: evidence);
    }

    // 6. Revalidação imediatamente antes do original.
    final unsafeAgain = await _unsafeConditions();
    if (unsafeAgain != null) {
      return RecoveryRefused(unsafeAgain.$1, evidenceDir: evidence, transitoria: unsafeAgain.$2);
    }
    try {
      if (await _Pair.read(databasePath, _journalPath) != original) {
        return RecoveryRefused(
          'o original mudou depois da captura',
          evidenceDir: evidence,
          transitoria: true,
        );
      }
    } on IOException catch (e) {
      return RecoveryRefused('revalidação falhou: $e', evidenceDir: evidence, transitoria: true);
    }
    final needAgain = await _needsRollback();
    if (needAgain != null) {
      return RecoveryRefused(needAgain.$1, evidenceDir: evidence, transitoria: needAgain.$2);
    }

    // 7. Original: só leituras; o SQLite desfaz a transação.
    final (integrity, userVersion, openError) = await _openAndCheck(databasePath);
    final exists = await File(databasePath).exists();
    final depois = await inspectRollbackJournal(databasePath);
    await _writeJson(p.join(evidence, 'estado_posterior.json'), {
      'instante': _now().toIso8601String(),
      'banco_existe': exists,
      'journal': _describe(depois),
      'integrity_check': integrity,
      'user_version': userVersion,
      'erro_abertura': openError,
      if (exists) 'banco': (await _FileFacts.of(databasePath)).toJson(),
    }).catchError((_) {});
    if (!exists) {
      return RecoveryFailed(
        'o banco deixou de existir depois da abertura de recuperação; a '
        'evidência de pré-recuperação está íntegra (nada foi restaurado)',
        evidenceDir: evidence,
      );
    }
    if (openError != null) {
      return RecoveryFailed('abertura de recuperação falhou: $openError', evidenceDir: evidence);
    }
    if (!depois.semPendencia) {
      return RecoveryFailed(
        'o journal continua ${depois.state.name} depois da recuperação',
        evidenceDir: evidence,
      );
    }
    if (integrity != 'ok') {
      return RecoveryFailed('integrity_check: $integrity', evidenceDir: evidence);
    }
    return RecoveryDone(evidence, antes, depois);
  }

  /// `(motivo, transitória)` se o estado não é seguro para seguir.
  Future<(String, bool)?> _unsafeConditions() async {
    if (UserDatabaseExclusivity.hasOpenConnection(databasePath)) {
      return ('há conexão de uso aberta para o banco', true);
    }
    if (await FileSystemEntity.type(databasePath, followLinks: false) !=
        FileSystemEntityType.file) {
      return ('journal ativo sem banco regular', false);
    }
    final name = p.basename(databasePath);
    final dir = Directory(p.dirname(databasePath));
    await for (final e in dir.list(followLinks: false)) {
      final other = p.basename(e.path);
      if (other.startsWith('$name-') && other != '$name-journal') {
        return ('arquivo auxiliar inesperado ao lado do banco: $other', false);
      }
    }
    if (await FileSystemEntity.type(_journalPath, followLinks: false) !=
        FileSystemEntityType.file) {
      return ('-journal não é arquivo regular', false);
    }
    return null;
  }

  /// `null` quando o SQLite confirma que precisa desfazer
  /// (`SQLITE_READONLY_ROLLBACK`); senão `(motivo, transitória)`.
  Future<(String, bool)?> _needsRollback() async {
    try {
      final ro = await factory.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        await ro.rawQuery('SELECT count(*) FROM sqlite_master');
      } finally {
        await ro.close();
      }
      return (
        'o SQLite leu o banco sem desfazer nada: o journal não está quente '
            '(possível escritor ativo)',
        true,
      );
    } on DatabaseException catch (e) {
      final code = e.getResultCode();
      if (code == 776 || '$e'.contains('READONLY_ROLLBACK') || '$e'.contains('(776)')) {
        return null;
      }
      return ('abertura somente leitura falhou: $e', true);
    } catch (e) {
      return ('abertura somente leitura falhou: $e', true);
    }
  }

  /// Ensaio na pasta `ensaio/`: par reconstruído com os nomes corretos.
  Future<String?> _trial(
    String evidence,
    String dbCopy,
    String journalCopy,
    _Pair original,
  ) async {
    final dir = p.join(evidence, 'ensaio');
    final trialDb = p.join(dir, p.basename(databasePath));
    try {
      await Directory(dir).create();
      await _copy(dbCopy, trialDb);
      await _copy(journalCopy, '$trialDb-journal');
      if (await _Pair.read(trialDb, '$trialDb-journal') != original) {
        return 'par do ensaio não confere com a evidência';
      }
    } catch (e) {
      return 'montagem do ensaio falhou: $e';
    }
    final (integrity, userVersion, openError) = await _openAndCheck(trialDb);
    final exists = await File(trialDb).exists();
    final journal = await inspectRollbackJournal(trialDb);
    await _writeJson(p.join(evidence, 'ensaio.json'), {
      'banco_existe': exists,
      'journal': _describe(journal),
      'integrity_check': integrity,
      'user_version': userVersion,
      'erro_abertura': openError,
    }).catchError((_) {});
    if (!exists) return 'o banco do ensaio deixou de existir';
    if (openError != null) return 'abertura: $openError';
    if (!journal.semPendencia) return 'journal do ensaio continua ${journal.state.name}';
    if (integrity != 'ok') return 'integrity_check: $integrity';
    return null;
  }

  Future<(String?, int?, String?)> _openAndCheck(String path) async {
    try {
      final db = await factory.openDatabase(path, options: _writableOptions);
      try {
        final integrity = (await db.rawQuery('PRAGMA integrity_check'))
            .map((r) => r.values.first)
            .join('; ');
        final version = Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version'));
        return (integrity, version, null);
      } finally {
        await db.close();
      }
    } catch (e) {
      return (null, null, '$e');
    }
  }

  static Map<String, Object?> _describe(JournalInspection j) => {
    'estado': j.state.name,
    'bytes': j.length,
    'cabecalho': j.header.toList(),
    'motivo': j.motivo,
  };

  static Future<void> _writeJson(String path, Map<String, Object?> data) =>
      File(path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(data),
        flush: true,
      );
}

class _FileFacts {
  final int bytes;
  final String sha256Hex;
  const _FileFacts(this.bytes, this.sha256Hex);

  static Future<_FileFacts> of(String path) async {
    var length = 0;
    final digest = await sha256
        .bind(File(path).openRead().map((c) {
          length += c.length;
          return c;
        }))
        .single;
    return _FileFacts(length, digest.toString());
  }

  Map<String, Object?> toJson() => {'bytes': bytes, 'sha256': sha256Hex};

  @override
  bool operator ==(Object other) =>
      other is _FileFacts && other.bytes == bytes && other.sha256Hex == sha256Hex;

  @override
  int get hashCode => Object.hash(bytes, sha256Hex);
}

class _Pair {
  final _FileFacts db;
  final _FileFacts journal;
  const _Pair(this.db, this.journal);

  static Future<_Pair> read(String db, String journal) async =>
      _Pair(await _FileFacts.of(db), await _FileFacts.of(journal));

  Map<String, Object?> toJson() => {'banco': db.toJson(), 'journal': journal.toJson()};

  @override
  bool operator ==(Object other) =>
      other is _Pair && other.db == db && other.journal == journal;

  @override
  int get hashCode => Object.hash(db, journal);
}
