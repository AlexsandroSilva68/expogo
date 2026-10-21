import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'sql_tokens.dart';
import 'sqlite_catalog_capture.dart';
import 'sqlite_text_bytes_capture.dart';
import 'sqlite_value_codec.dart';
import 'user_database_gate.dart';
import 'user_database_reader.dart';
import 'user_database_schema.dart';
import 'user_database_snapshot.dart';

/// Dados de origem, **já capturados** em modo somente leitura. O
/// materializador nunca recebe o caminho nem uma conexão do banco original.
class MaterializationSource {
  /// Classificação (deve ser `v0Completo`) e S0 da B2.2a.
  final UserDatabaseReadCapture capture;

  /// Catálogo original (B2.2b-1).
  final SqliteCatalog catalog;

  /// Bytes originais das células TEXT e a codificação do banco.
  final TextBytesCapture textBytes;

  const MaterializationSource({
    required this.capture,
    required this.catalog,
    required this.textBytes,
  });
}

/// Destino integralmente verificado. **Só dados**, nenhuma conexão.
///
/// Significa apenas que o destino é **fiel e autossuficiente em relação às
/// entradas recebidas**. Não afirma consistência temporal entre as capturas
/// independentes que formaram a origem.
class MaterializedCandidate {
  final String path;

  /// Cópia isolada (só o arquivo principal) usada na verificação.
  final String verificationCopyPath;

  /// Serialização canônica de S0.app (B2.2b-2), idêntica à da origem.
  final Uint8List s0AppCanonical;

  MaterializedCandidate({
    required this.path,
    required this.verificationCopyPath,
    required Uint8List s0AppCanonical,
  }) : s0AppCanonical = Uint8List.fromList(s0AppCanonical);
}

/// Materializador de backup lógico do banco do visitante v0 (F5.3.2B2.2b-3).
///
/// Inerte (não ligado ao app). Escreve **exclusivamente** num arquivo novo,
/// reservado com `File.create(exclusive: true)`, e só devolve sucesso depois
/// de verificar uma cópia isolada (só o arquivo principal), aberta somente
/// leitura. Arquivos de destino incompletos **não são apagados**: um
/// resultado que não seja [StepSucceeded] significa "não aprovado".
///
/// Contrato do resultado ([StepResult] da B2.1): [StepRefused] para entrada
/// incompatível ou divergência definitiva; [StepRetryable] para falha
/// recuperável com recursos liberados; [StepUncertain], com prioridade, se
/// algum fechamento lançar.
class UserDatabaseMaterializer {
  UserDatabaseMaterializer({required this.factory});

  final DatabaseFactory factory;

  static const String _expectedEncoding = 'UTF-8';
  static const List<String> _auxSuffixes = ['-wal', '-journal', '-shm'];

  /// Materializa [src] em [targetPath] e verifica numa cópia criada dentro
  /// de um diretório **novo e exclusivo** sob [verificationParent].
  ///
  /// [forbiddenPaths] são caminhos que nunca podem ser destino (por exemplo,
  /// o banco real); `expogo_usuario.db` é sempre proibido como nome.
  Future<StepResult<MaterializedCandidate>> materialize(
    MaterializationSource src, {
    required String targetPath,
    required String verificationParent,
    Iterable<String> forbiddenPaths = const [],
  }) async {
    // -------------------------------------------------- validação prévia
    final Uint8List canonical;
    final List<SqliteCatalogEntry> appTables;
    try {
      canonical = _validate(src);
      appTables = _appTablesInOrder(src.catalog);
      _validateTarget(targetPath, verificationParent, forbiddenPaths);
    } on _Refusal catch (e) {
      return StepRefused(e.message);
    }

    // -------------------------------------------------- reserva exclusiva
    try {
      await File(targetPath).create(exclusive: true);
    } on FileSystemException catch (e) {
      return StepRefused('destino não pôde ser reservado (já existe?): $e');
    }
    // Um auxiliar surgido entre a checagem e a reserva também recusa.
    for (final suffix in _auxSuffixes) {
      if (FileSystemEntity.typeSync('$targetPath$suffix') !=
          FileSystemEntityType.notFound) {
        return StepRefused(
          'auxiliar $suffix surgiu após a reserva; "$targetPath" não aprovado',
        );
      }
    }

    // -------------------------------------------------- escrita
    final Database db;
    try {
      db = await factory.openDatabase(
        targetPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
    } catch (e) {
      // Nenhuma conexão entregue: nada a liberar. Nova tentativa exige
      // outro caminho, pois a reserva permanece.
      return StepRetryable(
        'abertura do destino falhou; "$targetPath" não aprovado: $e',
      );
    }
    StepResult<MaterializedCandidate>? writeFailure;
    try {
      await db.rawQuery('PRAGMA journal_mode=DELETE');
      await db.transaction((txn) async {
        await _write(txn, src, appTables);
      });
    } catch (e) {
      // Violação de restrição = entrada incompatível com o esquema
      // (definitiva); qualquer outra falha é tratada como recuperável.
      final message = 'escrita falhou; "$targetPath" não aprovado: $e';
      writeFailure = _isConstraintError(e)
          ? StepRefused(message)
          : StepRetryable(message);
    }
    try {
      await db.close();
    } catch (e) {
      return StepUncertain(
        'fechamento do destino falhou ($e); "$targetPath" não aprovado',
      );
    }
    if (writeFailure != null) return writeFailure;

    // -------------------------------------------------- verificação
    return _verify(src, canonical, targetPath, verificationParent);
  }

  // ======================================================================
  // Validação (nenhuma escrita)
  // ======================================================================

  Uint8List _validate(MaterializationSource src) {
    final capture = src.capture;
    if (capture.classe != UserDatabaseClass.v0Completo) {
      throw _Refusal('classe ${capture.classe.name} não é v0Completo');
    }
    _validateCatalog(src.catalog, capture.snapshot.app);

    final Uint8List canonical;
    try {
      canonical = encodeS0AppCanonical(capture.snapshot.app);
    } on S0CanonicalEncodingException catch (e) {
      throw _Refusal('S0 inválido: $e');
    }

    _validateRowidAliases(capture.snapshot.app);
    _validateTextBytes(src.textBytes, capture.snapshot.app);
    return canonical;
  }

  /// O catálogo precisa ser **exatamente** o do v0 admitido (com
  /// `android_metadata` opcional) e coerente com o esquema do S0.
  void _validateCatalog(SqliteCatalog catalog, AppSnapshot app) {
    final v0ByName = {for (final t in v0Tables) t.name: t};
    final expectedIndexes = {
      for (final t in v0Tables)
        if (t.autoIndex != null) t.autoIndex!.name: t.name,
    };
    final seen = <String>{};

    for (final e in catalog.entries) {
      if (!seen.add('${e.type}:${e.name}')) {
        throw _Refusal('objeto repetido no catálogo: ${e.type} ${e.name}');
      }
      if (e.type == 'table' && v0ByName.containsKey(e.name)) {
        final spec = v0ByName[e.name]!;
        final sql = e.sql;
        if (e.tblName != e.name || sql == null) {
          throw _Refusal('tabela "${e.name}" inconsistente no catálogo');
        }
        final bool accepted;
        try {
          accepted = spec.acceptedSql.any((a) => sameCreateStatement(sql, a));
        } on SqlTokenizeException catch (err) {
          throw _Refusal('SQL de "${e.name}" não analisável: $err');
        }
        if (!accepted) {
          throw _Refusal('SQL de "${e.name}" fora do esquema v0: $sql');
        }
      } else if (e.type == 'table' && e.name == sqliteSequenceTable.name) {
        if (e.sql == null ||
            !sqliteSequenceTable.acceptedSql
                .any((a) => sameCreateStatement(e.sql!, a))) {
          throw _Refusal('sqlite_sequence inesperada: ${e.sql}');
        }
      } else if (e.type == 'table' && e.name == androidMetadataTable.name) {
        if (e.sql == null ||
            !androidMetadataTable.acceptedSql
                .any((a) => sameCreateStatement(e.sql!, a))) {
          throw _Refusal('android_metadata inesperada: ${e.sql}');
        }
      } else if (e.type == 'index' &&
          e.sql == null &&
          expectedIndexes[e.name] == e.tblName) {
        // Índice automático de PK: nasce do CREATE TABLE.
      } else {
        throw _Refusal(
          'objeto não admitido no catálogo: ${e.type} "${e.name}" '
          '(tabela "${e.tblName}")',
        );
      }
    }
    for (final t in v0Tables) {
      if (!seen.contains('table:${t.name}')) {
        throw _Refusal('tabela v0 ausente do catálogo: ${t.name}');
      }
      final auto = t.autoIndex;
      if (auto != null && !seen.contains('index:${auto.name}')) {
        throw _Refusal('índice automático ausente: ${auto.name}');
      }
    }
    if (!seen.contains('table:${sqliteSequenceTable.name}')) {
      throw _Refusal('sqlite_sequence ausente do catálogo');
    }

    // Coerência com o esquema do S0 (capturas independentes).
    final fromCatalog = <String, String?>{
      for (final e in catalog.entries)
        if (e.name != androidMetadataTable.name)
          '${e.type}:${e.name}:${e.tblName}': e.sql == null
              ? null
              : normalizedCreateTokens(e.sql!).join(' '),
    };
    if (fromCatalog.length != app.schema.length ||
        fromCatalog.entries.any(
          (kv) =>
              !app.schema.containsKey(kv.key) || app.schema[kv.key] != kv.value,
        )) {
      throw _Refusal('catálogo e esquema do S0 divergem');
    }
    for (final t in [...v0Tables.map((t) => t.name), 'sqlite_sequence']) {
      if (!app.rows.containsKey(t)) {
        throw _Refusal('S0 sem as linhas de "$t"');
      }
    }
    if (app.rows.length != v0Tables.length + 1) {
      throw _Refusal('S0 com tabelas além do v0: ${app.rows.keys}');
    }
  }

  /// Em tabelas cujo rowid é uma coluna `INTEGER PRIMARY KEY` (`gastos.id`),
  /// a chave do S0 precisa ser igual ao valor da coluna.
  void _validateRowidAliases(AppSnapshot app) {
    for (final spec in v0Tables) {
      final alias = _rowidAlias(spec);
      if (alias == null) continue;
      for (final row in app.rows[spec.name]!.entries) {
        final v = row.value[alias];
        if (v == null ||
            v.sqliteType != 'integer' ||
            v.canonical != row.key.toString()) {
          throw _Refusal(
            '"${spec.name}.$alias" diferente do rowid ${row.key}: $v',
          );
        }
      }
    }
  }

  /// Exige bytes originais para **todas** as células TEXT do S0 (sem
  /// faltantes nem extras) e iguais à representação reconstruída, na
  /// codificação do banco.
  void _validateTextBytes(TextBytesCapture bytes, AppSnapshot app) {
    if (bytes.encoding != _expectedEncoding) {
      throw _Refusal(
        'codificação ${bytes.encoding} não suportada (exigido $_expectedEncoding)',
      );
    }
    final expected = _expectedTextBytes(app);
    if (!bytes.sameAs(expected)) {
      throw _Refusal(
        'bytes originais de TEXT divergem da representação reconstruída '
        '(TEXT incompatível, faltante ou extra)',
      );
    }
  }

  TextBytesCapture _expectedTextBytes(AppSnapshot app) =>
      _TextBytesExpectation.build(_expectedEncoding, app);

  // ======================================================================
  // Escrita
  // ======================================================================

  List<SqliteCatalogEntry> _appTablesInOrder(SqliteCatalog catalog) => [
    for (final e in catalog.entries)
      if (e.type == 'table' && v0Tables.any((t) => t.name == e.name)) e,
  ]..sort((a, b) => a.schemaRowid.compareTo(b.schemaRowid));

  Future<void> _write(
    Transaction txn,
    MaterializationSource src,
    List<SqliteCatalogEntry> appTables,
  ) async {
    final app = src.capture.snapshot.app;

    // 1. Só as tabelas da aplicação, com o SQL original já validado.
    for (final t in appTables) {
      await txn.execute(t.sql!);
    }

    // 2. Linhas, por parâmetros, com rowid explícito.
    for (final t in appTables) {
      final spec = v0Tables.firstWhere((s) => s.name == t.name);
      final alias = _rowidAlias(spec);
      final rows = app.rows[t.name]!;
      for (final rowid in rows.keys.toList()..sort()) {
        final row = rows[rowid]!;
        final columns = row.keys.toList();
        final names = [
          if (alias == null) 'rowid',
          for (final c in columns) _quote(c),
        ];
        final args = <Object?>[
          if (alias == null) rowid,
          for (final c in columns) reconstructSqliteValue(row[c]!).argument,
        ];
        await txn.execute(
          'INSERT INTO ${_quote(t.name)} (${names.join(', ')}) '
          'VALUES (${List.filled(args.length, '?').join(', ')})',
          args,
        );
      }
    }

    // 3. sqlite_sequence: a criada automaticamente é substituída pelas
    //    linhas originais (rowid, nome e sequência), sem deduplicar.
    await txn.execute('DELETE FROM sqlite_sequence');
    final seq = app.rows['sqlite_sequence']!;
    for (final rowid in seq.keys.toList()..sort()) {
      final row = seq[rowid]!;
      final columns = row.keys.toList();
      await txn.execute(
        'INSERT INTO sqlite_sequence (rowid, '
        '${columns.map(_quote).join(', ')}) '
        'VALUES (${List.filled(columns.length + 1, '?').join(', ')})',
        [
          rowid,
          for (final c in columns) reconstructSqliteValue(row[c]!).argument,
        ],
      );
    }

    // 4. user_version (inteiro já validado no S0).
    await txn.execute('PRAGMA user_version = ${app.userVersion}');
  }

  // ======================================================================
  // Verificação
  // ======================================================================

  Future<StepResult<MaterializedCandidate>> _verify(
    MaterializationSource src,
    Uint8List canonical,
    String targetPath,
    String verificationParent,
  ) async {
    // 1. Nenhuma dependência de WAL/journal ao lado do destino.
    for (final suffix in ['-wal', '-journal']) {
      final aux = File('$targetPath$suffix');
      if (aux.existsSync() && aux.lengthSync() > 0) {
        return StepRefused(
          'destino depende de $suffix (${aux.lengthSync()} bytes); '
          '"$targetPath" não aprovado',
        );
      }
    }

    // 2. Cópia SÓ do arquivo principal, num diretório novo e exclusivo.
    final String copyPath;
    try {
      final dir = await Directory(verificationParent).createTemp('verif_');
      copyPath = p.join(dir.path, 'candidato.db');
      await File(targetPath).copy(copyPath);
    } catch (e) {
      return StepRetryable('cópia de verificação falhou: $e');
    }

    // 3–5. Leitura somente leitura da cópia: integridade, classe, S0.
    final read = await UserDatabaseReader(factory: factory).read(copyPath);
    final UserDatabaseReadCapture copy;
    switch (read) {
      case StepSucceeded(:final value):
        copy = value;
      case StepUncertain(:final motivo):
        return StepUncertain('verificação: $motivo');
      case StepRetryable(:final motivo):
        return StepRetryable('verificação: $motivo');
      case StepRefused(:final motivo):
        return StepRefused('verificação recusou a cópia: $motivo');
    }
    if (copy.classe != UserDatabaseClass.v0Completo) {
      return StepRefused('cópia classificada como ${copy.classe.name}');
    }
    final comparison = src.capture.snapshot.compareWith(copy.snapshot);
    if (!comparison.equivalente) {
      return StepRefused('S0.app divergente: ${comparison.divergencias}');
    }

    // 6. Serialização canônica byte a byte.
    final Uint8List copyCanonical;
    try {
      copyCanonical = encodeS0AppCanonical(copy.snapshot.app);
    } on S0CanonicalEncodingException catch (e) {
      return StepRefused('S0 da cópia não serializável: $e');
    }
    if (!_sameBytes(canonical, copyCanonical)) {
      return StepRefused('serialização canônica divergente');
    }

    // 7–8. Catálogo literal e bytes de TEXT, numa conexão somente leitura
    //       própria à cópia.
    final Database ro;
    try {
      ro = await factory.openDatabase(
        copyPath,
        options: UserDatabaseReader.openOptions,
      );
    } catch (e) {
      return StepRefused('abertura somente leitura da cópia falhou: $e');
    }
    StepResult<MaterializedCandidate>? failure;
    try {
      final catalog = await const SqliteCatalogCapture().capture(ro);
      if (!_sameAppCatalog(src.catalog, catalog)) {
        failure = const StepRefused('catálogo literal divergente');
      } else {
        final bytes = await const SqliteTextBytesCapture().capture(
          ro,
          tables: src.capture.snapshot.app.rows.keys,
        );
        if (!bytes.sameAs(src.textBytes)) {
          failure = const StepRefused('bytes de TEXT ou codificação divergentes');
        }
      }
    } catch (e) {
      failure = StepRetryable('leitura de verificação falhou: $e');
    }
    try {
      await ro.close();
    } catch (e) {
      return StepUncertain('fechamento da verificação falhou: $e');
    }
    if (failure != null) return failure;

    return StepSucceeded(
      MaterializedCandidate(
        path: targetPath,
        verificationCopyPath: copyPath,
        s0AppCanonical: canonical,
      ),
    );
  }

  // ======================================================================
  // Auxiliares
  // ======================================================================

  void _validateTarget(
    String targetPath,
    String verificationParent,
    Iterable<String> forbiddenPaths,
  ) {
    final target = p.normalize(p.absolute(targetPath));
    if (p.basename(target).toLowerCase() == 'expogo_usuario.db') {
      throw _Refusal('destino com o nome do banco real é proibido');
    }
    for (final f in forbiddenPaths) {
      if (p.equals(target, p.normalize(p.absolute(f)))) {
        throw _Refusal('destino igual a um caminho proibido: $f');
      }
    }
    for (final suffix in ['', ..._auxSuffixes]) {
      if (FileSystemEntity.typeSync('$target$suffix') !=
          FileSystemEntityType.notFound) {
        throw _Refusal('destino ou auxiliar já existe: $target$suffix');
      }
    }
    if (!Directory(verificationParent).existsSync()) {
      throw _Refusal('diretório de verificação inexistente');
    }
  }

  /// Nome da coluna `INTEGER PRIMARY KEY` que é o próprio rowid, ou `null`.
  static String? _rowidAlias(TableSpec spec) {
    final pk = spec.columns.where((c) => c.pkPosition > 0).toList();
    if (pk.length == 1 && pk.single.type.toUpperCase() == 'INTEGER') {
      return pk.single.name;
    }
    return null;
  }

  static bool _sameAppCatalog(SqliteCatalog a, SqliteCatalog b) {
    Set<(String, String, String, String?)> app(SqliteCatalog c) => {
      for (final e in c.entries)
        if (e.name != androidMetadataTable.name)
          (e.type, e.name, e.tblName, e.sql),
    };
    final x = app(a);
    final y = app(b);
    return x.length == y.length && x.containsAll(y);
  }

  static bool _isConstraintError(Object e) =>
      e is DatabaseException &&
      e.toString().toLowerCase().contains('constraint');

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _quote(String identifier) =>
      '"${identifier.replaceAll('"', '""')}"';
}

/// Bytes de TEXT esperados a partir do S0 (já validado como UTF-16 bem
/// formado): `hex(utf8(texto))` em maiúsculas, para todas as células TEXT.
class _TextBytesExpectation {
  static TextBytesCapture build(String encoding, AppSnapshot app) {
    final expected = <String, Map<int, Map<String, String>>>{
      for (final t in app.rows.entries)
        t.key: {
          for (final r in t.value.entries)
            r.key: {
              for (final c in r.value.entries)
                if (c.value.sqliteType == 'text')
                  c.key: _hex(utf8.encode(c.value.canonical!)),
            },
        },
    };
    return TextBytesCapture.fromCells(encoding, expected);
  }

  static String _hex(List<int> bytes) => bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
}

/// Erro interno de validação: vira [StepRefused] sem nenhuma escrita.
class _Refusal implements Exception {
  final String message;
  const _Refusal(this.message);
}
