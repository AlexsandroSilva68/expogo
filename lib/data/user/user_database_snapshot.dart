import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'sql_tokens.dart';
import 'user_database_schema.dart';

/// Um valor de célula com o tipo de armazenamento do SQLite (`typeof()`):
/// `1` (integer) e `'1'` (text) são valores **diferentes**.
class SnapshotValue {
  final String sqliteType;

  /// Representação canônica: texto/número como texto; BLOB em hexadecimal;
  /// `null` para NULL.
  final String? canonical;

  const SnapshotValue(this.sqliteType, this.canonical);

  @override
  bool operator ==(Object other) =>
      other is SnapshotValue &&
      other.sqliteType == sqliteType &&
      other.canonical == canonical;

  @override
  int get hashCode => Object.hash(sqliteType, canonical);

  @override
  String toString() => '$sqliteType:$canonical';
}

/// Parte da aplicação (S0.app): tudo que não é metadata reconhecida da
/// plataforma — objetos do esquema, linhas de todas as tabelas (inclusive
/// `sqlite_sequence` e preferências desconhecidas) e `user_version`.
class AppSnapshot {
  final int userVersion;

  /// Objeto do esquema → SQL normalizado por tokens (ou `null`, para os
  /// índices automáticos). Chave: `tipo:nome:tabela`.
  final Map<String, String?> schema;

  /// Tabela → (rowid → coluna → valor).
  final Map<String, Map<int, Map<String, SnapshotValue>>> rows;

  const AppSnapshot({
    required this.userVersion,
    required this.schema,
    required this.rows,
  });
}

/// Parte da plataforma (S0.plat): `android_metadata`.
class PlatformSnapshot {
  final bool present;

  /// Estrutura exatamente `android_metadata(locale TEXT)` com no máximo uma
  /// linha de texto. Sem significado quando [present] é `false`.
  final bool structureValid;

  /// Valores de `locale`, na ordem do `rowid`.
  final List<String?> locales;

  const PlatformSnapshot({
    required this.present,
    required this.structureValid,
    required this.locales,
  });
}

/// Snapshot lógico S0 de um banco do visitante.
///
/// **Limite:** compara dois instantes. Uma alteração externa transitória
/// que comece e seja desfeita entre duas capturas não deixa rastro — a
/// proteção contra isso é a premissa de processo e isolate únicos (plano da
/// F5.3.2B, P1), não o snapshot.
class UserDatabaseSnapshot {
  final AppSnapshot app;
  final PlatformSnapshot plat;

  const UserDatabaseSnapshot(this.app, this.plat);

  /// Captura o snapshot por uma conexão já aberta, só com leituras.
  ///
  /// Toda tabela que não seja `android_metadata` entra em S0.app — inclusive
  /// tabelas desconhecidas e `sqlite_sequence` —, para que a comparação
  /// detecte qualquer acréscimo ou perda.
  ///
  /// **Nenhuma linha é descartada em silêncio.** Cada linha é identificada
  /// pelo `rowid` interno, lido por um nome que nenhuma coluna declarada
  /// esconde (ver [_captureRows]). Quando isso não é possível — os três nomes
  /// internos (`rowid`, `_rowid_`, `oid`) declarados como colunas, ou tabela
  /// `WITHOUT ROWID` —, ou quando aparece uma chave repetida ou a contagem
  /// não bate, a captura inteira é **recusada** com
  /// [SnapshotCaptureException]: nunca há snapshot parcial.
  static Future<UserDatabaseSnapshot> capture(DatabaseExecutor db) async {
    final userVersion =
        Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')) ?? 0;
    final objects = await db.rawQuery(
      'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name',
    );

    final schema = <String, String?>{};
    final rows = <String, Map<int, Map<String, SnapshotValue>>>{};
    PlatformSnapshot plat = const PlatformSnapshot(
      present: false,
      structureValid: true,
      locales: [],
    );

    for (final o in objects) {
      final type = o['type'] as String;
      final name = o['name'] as String;
      final table = o['tbl_name'] as String;
      final sql = o['sql'] as String?;

      if (type == 'table' && name == androidMetadataTable.name) {
        plat = await _capturePlatform(db, sql);
        continue;
      }
      schema['$type:$name:$table'] = sql == null
          ? null
          : normalizedCreateTokens(sql).join(' ');
      if (type == 'table') {
        rows[name] = await _captureRows(db, name);
      }
    }

    return UserDatabaseSnapshot(
      AppSnapshot(userVersion: userVersion, schema: schema, rows: rows),
      plat,
    );
  }

  static Future<PlatformSnapshot> _capturePlatform(
    DatabaseExecutor db,
    String? sql,
  ) async {
    var valid = sql != null &&
        androidMetadataTable.acceptedSql.any((s) => sameCreateStatement(sql, s));
    final columns = await db.rawQuery('PRAGMA table_info("android_metadata")');
    valid = valid &&
        columns.length == 1 &&
        columns.single['name'] == 'locale' &&
        columns.single['type'] == 'TEXT' &&
        columns.single['notnull'] == 0 &&
        columns.single['dflt_value'] == null &&
        columns.single['pk'] == 0;
    final locales = <String?>[];
    if (columns.any((c) => c['name'] == 'locale')) {
      final values = await db.rawQuery(
        'SELECT locale, typeof(locale) AS t FROM android_metadata ORDER BY rowid',
      );
      for (final v in values) {
        locales.add(v['locale']?.toString());
        if (v['t'] != 'text') valid = false;
      }
      if (values.length > 1) valid = false;
    }
    return PlatformSnapshot(
      present: true,
      structureValid: valid,
      locales: locales,
    );
  }

  /// Nomes pelos quais o SQLite expõe o `rowid` interno. Uma coluna
  /// **declarada** com um desses nomes (sem diferença de maiúsculas) o
  /// esconde: `SELECT rowid` passa a ler a coluna, que pode repetir valores.
  static const List<String> _internalRowidNames = ['rowid', '_rowid_', 'oid'];

  static Future<Map<int, Map<String, SnapshotValue>>> _captureRows(
    DatabaseExecutor db,
    String table,
  ) async {
    final quoted = _quote(table);
    final columns = [
      for (final c in await db.rawQuery('PRAGMA table_info($quoted)'))
        c['name'] as String,
    ];

    // Um nome interno que nenhuma coluna declarada esconda. Se a coluna for
    // `INTEGER PRIMARY KEY` com um desses nomes, ela É o rowid, e o próximo
    // nome livre continua lendo o mesmo identificador interno.
    final declared = {for (final c in columns) c.toLowerCase()};
    final rowidName = _internalRowidNames
        .where((n) => !declared.contains(n))
        .firstOrNull;
    if (rowidName == null) {
      throw SnapshotCaptureException(
        table,
        'os três nomes do rowid interno (rowid, _rowid_, oid) estão '
        'declarados como colunas; a identidade das linhas não pode ser '
        'garantida',
      );
    }

    final select = [
      '$rowidName AS "__rowid"',
      for (var k = 0; k < columns.length; k++) ...[
        '${_quote(columns[k])} AS "__v$k"',
        'typeof(${_quote(columns[k])}) AS "__t$k"',
      ],
    ].join(', ');
    final List<Map<String, Object?>> result;
    final int count;
    try {
      result = await db.rawQuery(
        'SELECT $select FROM $quoted ORDER BY $rowidName',
      );
      count = Sqflite.firstIntValue(
            await db.rawQuery('SELECT count(*) FROM $quoted'),
          ) ??
          -1;
    } catch (e) {
      throw SnapshotCaptureException(
        table,
        'leitura pelo rowid interno falhou (tabela WITHOUT ROWID ou '
        'ilegível): $e',
      );
    }

    final out = <int, Map<String, SnapshotValue>>{};
    for (final r in result) {
      final id = r['__rowid'];
      if (id is! int) {
        throw SnapshotCaptureException(table, 'rowid interno não inteiro: $id');
      }
      if (out.containsKey(id)) {
        throw SnapshotCaptureException(table, 'rowid interno repetido: $id');
      }
      out[id] = {
        for (var k = 0; k < columns.length; k++)
          columns[k]: SnapshotValue(
            r['__t$k'] as String,
            _canonical(r['__v$k']),
          ),
      };
    }
    // Defesa final: o que foi guardado precisa ser exatamente o que existe.
    if (out.length != count || result.length != count) {
      throw SnapshotCaptureException(
        table,
        'linhas capturadas (${out.length}) diferentes de count(*) ($count)',
      );
    }
    return out;
  }

  static String? _canonical(Object? value) => switch (value) {
    null => null,
    Uint8List bytes =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    List<int> bytes =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    _ => value.toString(),
  };

  static String _quote(String identifier) =>
      '"${identifier.replaceAll('"', '""')}"';

  /// Compara este snapshot com [other] nos **dois sentidos**.
  ///
  /// S0.app é estrito: objetos, linhas (por `rowid`), colunas, valores e
  /// tipos, `sqlite_sequence` e `user_version` precisam ser iguais; qualquer
  /// acréscimo ou perda é divergência.
  ///
  /// S0.plat só tem as tolerâncias previstas no plano: a **presença** de
  /// `android_metadata` e o **valor** de `locale` podem diferir (são
  /// registrados em [SnapshotComparison.toleradas]); uma estrutura inválida
  /// em qualquer lado é divergência.
  SnapshotComparison compareWith(UserDatabaseSnapshot other) {
    final divergencias = <String>[];
    final toleradas = <String>[];

    if (app.userVersion != other.app.userVersion) {
      divergencias.add(
        'user_version: ${app.userVersion} ≠ ${other.app.userVersion}',
      );
    }

    for (final key in {...app.schema.keys, ...other.app.schema.keys}) {
      final inThis = app.schema.containsKey(key);
      final inOther = other.app.schema.containsKey(key);
      if (!inOther) {
        divergencias.add('objeto ausente no segundo: $key');
      } else if (!inThis) {
        divergencias.add('objeto a mais no segundo: $key');
      } else if (app.schema[key] != other.app.schema[key]) {
        divergencias.add('SQL diferente: $key');
      }
    }

    for (final table in {...app.rows.keys, ...other.app.rows.keys}) {
      final a = app.rows[table];
      final b = other.app.rows[table];
      if (a == null || b == null) continue; // já contado como objeto
      for (final rowid in {...a.keys, ...b.keys}) {
        final ra = a[rowid];
        final rb = b[rowid];
        if (rb == null) {
          divergencias.add('$table: linha $rowid ausente no segundo');
        } else if (ra == null) {
          divergencias.add('$table: linha $rowid a mais no segundo');
        } else {
          for (final column in {...ra.keys, ...rb.keys}) {
            if (ra[column] != rb[column]) {
              divergencias.add(
                '$table: linha $rowid, $column: ${ra[column]} ≠ ${rb[column]}',
              );
            }
          }
        }
      }
    }

    if (plat.present && !plat.structureValid) {
      divergencias.add('android_metadata inválida no primeiro');
    }
    if (other.plat.present && !other.plat.structureValid) {
      divergencias.add('android_metadata inválida no segundo');
    }
    if (plat.present != other.plat.present) {
      toleradas.add(
        'android_metadata ${plat.present ? 'só no primeiro' : 'só no segundo'}',
      );
    } else if (plat.present &&
        !_sameList(plat.locales, other.plat.locales)) {
      toleradas.add('locale: ${plat.locales} → ${other.plat.locales}');
    }

    return SnapshotComparison(divergencias, toleradas);
  }

  static bool _sameList(List<String?> a, List<String?> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((ok) => ok);
}

/// A captura do snapshot foi recusada porque não era possível garantir que
/// todas as linhas de [table] fossem capturadas com identidade única. Nenhum
/// snapshot é produzido — nunca um parcial.
class SnapshotCaptureException implements Exception {
  final String table;
  final String message;

  const SnapshotCaptureException(this.table, this.message);

  @override
  String toString() => 'SnapshotCaptureException("$table"): $message';
}

/// Resultado de [UserDatabaseSnapshot.compareWith].
class SnapshotComparison {
  /// Diferenças que impedem considerar os bancos equivalentes.
  final List<String> divergencias;

  /// Diferenças previstas no plano e aceitas (só em S0.plat).
  final List<String> toleradas;

  const SnapshotComparison(this.divergencias, this.toleradas);

  bool get equivalente => divergencias.isEmpty;

  @override
  String toString() =>
      'SnapshotComparison(divergencias: $divergencias, toleradas: $toleradas)';
}
