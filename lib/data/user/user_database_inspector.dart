import 'package:sqflite/sqflite.dart';

import 'sql_tokens.dart';
import 'user_database_schema.dart';
import 'user_database_v1_sql.dart';

/// Capacidade do SQLite em uso, decidida pela **versão** — nunca por
/// tentativa: um `PRAGMA` desconhecido é ignorado em silêncio pelo SQLite e
/// devolve vazio, o que pareceria "tabela sem colunas".
class SqliteCapability {
  final int major;
  final int minor;
  final int patch;

  const SqliteCapability(this.major, this.minor, this.patch);

  /// `PRAGMA table_xinfo` existe a partir do SQLite 3.26.0. O Android 7
  /// (`minSdk 24`) traz um SQLite da faixa 3.9: usa a alternativa.
  bool get hasTableXinfo => _atLeast(3, 26, 0);

  bool _atLeast(int ma, int mi, int pa) =>
      major > ma ||
      (major == ma && (minor > mi || (minor == mi && patch >= pa)));

  /// Interpreta `sqlite_version()` (`"3.9.2"`, `"3.45.1"`). `null` quando o
  /// texto não tem a forma esperada — o chamador recusa como não validável.
  static SqliteCapability? parse(String version) {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(version.trim());
    if (match == null) return null;
    return SqliteCapability(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  }

  @override
  String toString() => '$major.$minor.$patch';
}

/// Resultado da inspeção: a classe e os motivos que a justificam.
class UserDatabaseInspection {
  final UserDatabaseClass classe;

  /// Motivos legíveis (para diagnóstico e testes); vazio nas classes aceitas.
  final List<String> motivos;
  final int? userVersion;
  final SqliteCapability? capability;

  /// Se a metadata reconhecida da plataforma (`android_metadata`) está
  /// presente e válida.
  final bool comMetadataDaPlataforma;

  /// Tabelas v0 presentes e exatas (útil no legado parcial).
  final List<String> tabelasV0;

  const UserDatabaseInspection({
    required this.classe,
    this.motivos = const [],
    this.userVersion,
    this.capability,
    this.comMetadataDaPlataforma = false,
    this.tabelasV0 = const [],
  });

  @override
  String toString() => 'UserDatabaseInspection($classe, $motivos)';
}

/// Divergência estrutural: o banco é `desconhecido`.
class _Unknown implements Exception {
  final String motivo;
  const _Unknown(this.motivo);
}

/// A estrutura não pôde ser validada com segurança: `naoValidavel`.
class _NotValidatable implements Exception {
  final String motivo;
  const _NotValidatable(this.motivo);
}

/// Classificador **inerte** do banco do visitante (F5.3.2B1).
///
/// Recebe uma conexão **já aberta e controlada pelo chamador** e só faz
/// leituras (`PRAGMA`s, `sqlite_master` e contagens): nenhum `INSERT`,
/// `UPDATE`, DDL ou mudança de `PRAGMA`. Não abre arquivos, não gerencia
/// transações nem trava, não copia nada — isso é da F5.3.2B2/B3. Também não
/// assume a segurança da abertura no Android: quem abre a conexão é o
/// chamador.
///
/// A classificação é conservadora: tudo que não bate **exatamente** com uma
/// especificação conhecida é recusado.
class UserDatabaseInspector {
  /// Substitui a versão lida de `sqlite_version()` — só para testes do
  /// caminho alternativo (`table_info`) e de versões não reconhecidas.
  final String? sqliteVersionOverride;

  const UserDatabaseInspector({this.sqliteVersionOverride});

  Future<UserDatabaseInspection> inspect(DatabaseExecutor db) async {
    final int userVersion;
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      final ok = integrity.length == 1 &&
          integrity.single.values.single?.toString() == 'ok';
      if (!ok) {
        return UserDatabaseInspection(
          classe: UserDatabaseClass.ilegivel,
          motivos: [
            'integrity_check: ${integrity.map((r) => r.values.first).join('; ')}',
          ],
        );
      }
      userVersion = Sqflite.firstIntValue(
            await db.rawQuery('PRAGMA user_version'),
          ) ??
          0;
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.ilegivel,
        motivos: ['leitura falhou: $e'],
      );
    }

    if (userVersion < 0) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.versaoInvalida,
        motivos: ['user_version = $userVersion'],
        userVersion: userVersion,
      );
    }
    if (userVersion > 1) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.futura,
        motivos: ['user_version = $userVersion'],
        userVersion: userVersion,
      );
    }
    if (userVersion == 1) return _inspectV1(db, userVersion);

    final SqliteCapability? capability;
    try {
      final version = sqliteVersionOverride ??
          (await db.rawQuery('SELECT sqlite_version() AS v')).single['v']
              as String;
      capability = SqliteCapability.parse(version);
      if (capability == null) {
        return UserDatabaseInspection(
          classe: UserDatabaseClass.naoValidavel,
          motivos: ['versão do SQLite não reconhecida: "$version"'],
          userVersion: userVersion,
        );
      }
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: ['sqlite_version() falhou: $e'],
        userVersion: userVersion,
      );
    }

    try {
      final result = await _classifyV0(db, capability);
      return UserDatabaseInspection(
        classe: result.$1,
        motivos: result.$1 == UserDatabaseClass.v0Parcial
            ? [
                'tabelas v0 ausentes: '
                    '${v0Tables.map((t) => t.name).where((n) => !result.$3.contains(n)).join(', ')}',
              ]
            : const [],
        userVersion: userVersion,
        capability: capability,
        comMetadataDaPlataforma: result.$2,
        tabelasV0: result.$3,
      );
    } on _Unknown catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.desconhecido,
        motivos: [e.motivo],
        userVersion: userVersion,
        capability: capability,
      );
    } on _NotValidatable catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: [e.motivo],
        userVersion: userVersion,
        capability: capability,
      );
    } on SqlTokenizeException catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: ['SQL não analisável: $e'],
        userVersion: userVersion,
        capability: capability,
      );
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.ilegivel,
        motivos: ['inspeção falhou: $e'],
        userVersion: userVersion,
        capability: capability,
      );
    }
  }

  /// Valida o banco contra a especificação v1 **ignorando** o
  /// `user_version`: é a conferência feita dentro da transação de versão do
  /// sqflite, onde o `user_version` só passa a 1 no commit. Fora dela, use
  /// [inspect].
  ///
  /// Devolve [UserDatabaseClass.v1Completo] ou o motivo da recusa
  /// ([UserDatabaseClass.v1Divergente], `naoValidavel`, `ilegivel`).
  Future<UserDatabaseInspection> inspectAsV1(DatabaseExecutor db) async {
    final int userVersion;
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      final ok = integrity.length == 1 &&
          integrity.single.values.single?.toString() == 'ok';
      if (!ok) {
        return UserDatabaseInspection(
          classe: UserDatabaseClass.ilegivel,
          motivos: [
            'integrity_check: ${integrity.map((r) => r.values.first).join('; ')}',
          ],
        );
      }
      userVersion = Sqflite.firstIntValue(
            await db.rawQuery('PRAGMA user_version'),
          ) ??
          0;
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.ilegivel,
        motivos: ['leitura falhou: $e'],
      );
    }
    return _inspectV1(db, userVersion);
  }

  /// Corpo comum da classificação v1 (a integridade já foi conferida).
  Future<UserDatabaseInspection> _inspectV1(
    DatabaseExecutor db,
    int userVersion,
  ) async {
    final SqliteCapability? capability;
    try {
      final version = sqliteVersionOverride ??
          (await db.rawQuery('SELECT sqlite_version() AS v')).single['v']
              as String;
      capability = SqliteCapability.parse(version);
      if (capability == null) {
        return UserDatabaseInspection(
          classe: UserDatabaseClass.naoValidavel,
          motivos: ['versão do SQLite não reconhecida: "$version"'],
          userVersion: userVersion,
        );
      }
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: ['sqlite_version() falhou: $e'],
        userVersion: userVersion,
      );
    }

    try {
      final hasMetadata = await _classifyV1(db, capability);
      return UserDatabaseInspection(
        classe: UserDatabaseClass.v1Completo,
        userVersion: userVersion,
        capability: capability,
        comMetadataDaPlataforma: hasMetadata,
      );
    } on _Unknown catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.v1Divergente,
        motivos: [e.motivo],
        userVersion: userVersion,
        capability: capability,
      );
    } on _NotValidatable catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: [e.motivo],
        userVersion: userVersion,
        capability: capability,
      );
    } on SqlTokenizeException catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.naoValidavel,
        motivos: ['SQL não analisável: $e'],
        userVersion: userVersion,
        capability: capability,
      );
    } catch (e) {
      return UserDatabaseInspection(
        classe: UserDatabaseClass.ilegivel,
        motivos: ['inspeção falhou: $e'],
        userVersion: userVersion,
        capability: capability,
      );
    }
  }

  /// Classifica o esquema e os dados contra a especificação v1. Devolve se a
  /// metadata da plataforma está presente; qualquer divergência lança
  /// [_Unknown].
  Future<bool> _classifyV1(
    DatabaseExecutor db,
    SqliteCapability capability,
  ) async {
    final objects = await db.rawQuery(
      'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY name',
    );

    final v1ByName = {for (final t in v1Tables) t.name: t};
    final triggersByName = {for (final t in v1Triggers) t.name: t};
    final expectedAutoIndexes = {
      for (final t in v1Tables)
        if (t.autoIndex != null) t.autoIndex!.name: t.name,
    };

    final presentTables = <String>{};
    final presentTriggers = <String>{};
    final presentIndexes = <String>{};
    var hasSequence = false;
    var hasMetadata = false;

    for (final o in objects) {
      final type = o['type'] as String?;
      final name = o['name'] as String?;
      final tblName = o['tbl_name'] as String?;
      final sql = o['sql'] as String?;
      if (type == 'table' && v1ByName.containsKey(name)) {
        presentTables.add(name!);
      } else if (type == 'table' && name == sqliteSequenceTable.name) {
        hasSequence = true;
      } else if (type == 'table' && name == androidMetadataTable.name) {
        hasMetadata = true;
      } else if (type == 'index' &&
          sql == null &&
          expectedAutoIndexes[name] != null &&
          expectedAutoIndexes[name] == tblName) {
        presentIndexes.add(name!);
      } else if (type == 'trigger' &&
          triggersByName[name] != null &&
          triggersByName[name]!.table == tblName) {
        if (sql == null) {
          throw _NotValidatable('gatilho "$name" sem SQL de criação');
        }
        if (!sameCreateStatement(sql, triggersByName[name]!.acceptedSql)) {
          throw _Unknown('SQL do gatilho "$name" diferente da especificação');
        }
        presentTriggers.add(name!);
      } else {
        throw _Unknown('objeto não reconhecido: $type "$name" (tabela "$tblName")');
      }
    }

    final missingTables = v1ByName.keys.where((n) => !presentTables.contains(n));
    if (missingTables.isNotEmpty) {
      throw _Unknown('tabelas v1 ausentes: ${missingTables.join(', ')}');
    }
    final missingTriggers =
        triggersByName.keys.where((n) => !presentTriggers.contains(n));
    if (missingTriggers.isNotEmpty) {
      throw _Unknown('gatilhos v1 ausentes: ${missingTriggers.join(', ')}');
    }
    final missingIndexes =
        expectedAutoIndexes.keys.where((n) => !presentIndexes.contains(n));
    if (missingIndexes.isNotEmpty) {
      throw _Unknown('índices automáticos ausentes: ${missingIndexes.join(', ')}');
    }
    // `gastos` usa AUTOINCREMENT: a tabela de sequência existe sempre.
    if (!hasSequence) {
      throw _Unknown('tabela com AUTOINCREMENT sem sqlite_sequence');
    }

    if (hasMetadata) {
      await _validateTable(db, capability, androidMetadataTable, objects);
      final rows = await db.rawQuery(
        'SELECT typeof(locale) AS t FROM android_metadata',
      );
      if (rows.length > 1) {
        throw _Unknown('android_metadata com ${rows.length} linhas');
      }
      if (rows.length == 1 && rows.single['t'] != 'text') {
        throw _Unknown('android_metadata.locale do tipo ${rows.single['t']}');
      }
    }
    await _validateTable(db, capability, sqliteSequenceTable, objects);
    for (final spec in v1Tables) {
      await _validateTable(
        db,
        capability,
        spec,
        objects,
        expectedTriggers: v1Triggers
            .where((t) => t.table == spec.name)
            .map((t) => t.name)
            .toSet(),
      );
    }

    // Dados: CHECK e gatilhos garantem o que é gravado, mas não o que já
    // estava lá se eles tiverem sido contornados (N09). A conferência por
    // consulta é a que decide.
    for (final check in v1DataChecks.entries) {
      final violations = Sqflite.firstIntValue(await db.rawQuery(check.value));
      if (violations != 0) {
        throw _Unknown('${check.key}: $violations linha(s) fora do contrato v1');
      }
    }
    return hasMetadata;
  }

  /// Classifica um banco com `user_version = 0`. Devolve a classe, se a
  /// metadata da plataforma está presente e as tabelas v0 encontradas.
  Future<(UserDatabaseClass, bool, List<String>)> _classifyV0(
    DatabaseExecutor db,
    SqliteCapability capability,
  ) async {
    final objects = await db.rawQuery(
      'SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY name',
    );

    final v0ByName = {for (final t in v0Tables) t.name: t};
    final expectedAutoIndexes = {
      for (final t in v0Tables)
        if (t.autoIndex != null) t.autoIndex!.name: t.name,
    };

    final presentTables = <String>{};
    var hasSequence = false;
    var hasMetadata = false;

    for (final o in objects) {
      final type = o['type'] as String?;
      final name = o['name'] as String?;
      final tblName = o['tbl_name'] as String?;
      final sql = o['sql'] as String?;
      if (type == 'table' && v0ByName.containsKey(name)) {
        presentTables.add(name!);
      } else if (type == 'table' && name == sqliteSequenceTable.name) {
        hasSequence = true;
      } else if (type == 'table' && name == androidMetadataTable.name) {
        hasMetadata = true;
      } else if (type == 'index' &&
          sql == null &&
          expectedAutoIndexes[name] != null &&
          expectedAutoIndexes[name] == tblName) {
        // Índice automático de PK; conferido junto da tabela.
      } else {
        throw _Unknown('objeto não reconhecido: $type "$name" (tabela "$tblName")');
      }
    }

    // Índice automático sem a tabela dele.
    for (final o in objects.where((o) => o['type'] == 'index')) {
      if (!presentTables.contains(o['tbl_name'])) {
        throw _Unknown('índice "${o['name']}" sem a tabela "${o['tbl_name']}"');
      }
    }

    if (hasMetadata) {
      await _validateTable(db, capability, androidMetadataTable, objects);
      final rows = await db.rawQuery(
        'SELECT typeof(locale) AS t FROM android_metadata',
      );
      if (rows.length > 1) {
        throw _Unknown('android_metadata com ${rows.length} linhas');
      }
      if (rows.length == 1 && rows.single['t'] != 'text') {
        throw _Unknown('android_metadata.locale do tipo ${rows.single['t']}');
      }
    }

    final usesAutoincrement = presentTables.any(
      (n) => v0ByName[n]!.autoincrement,
    );
    if (hasSequence != usesAutoincrement) {
      throw _Unknown(
        hasSequence
            ? 'sqlite_sequence sem tabela com AUTOINCREMENT'
            : 'tabela com AUTOINCREMENT sem sqlite_sequence',
      );
    }
    if (hasSequence) {
      await _validateTable(db, capability, sqliteSequenceTable, objects);
      final autoTables = {
        for (final n in presentTables)
          if (v0ByName[n]!.autoincrement) n,
      };
      final seqNames = (await db.rawQuery('SELECT name FROM sqlite_sequence'))
          .map((r) => r['name']);
      for (final seqName in seqNames) {
        if (!autoTables.contains(seqName)) {
          throw _Unknown('sqlite_sequence com entrada inesperada "$seqName"');
        }
      }
    }

    for (final name in presentTables) {
      await _validateTable(db, capability, v0ByName[name]!, objects);
    }

    final found = [
      for (final t in v0Tables)
        if (presentTables.contains(t.name)) t.name,
    ];
    if (found.isEmpty) return (UserDatabaseClass.vazia, hasMetadata, found);
    if (found.length == v0Tables.length) {
      return (UserDatabaseClass.v0Completo, hasMetadata, found);
    }
    return (UserDatabaseClass.v0Parcial, hasMetadata, found);
  }

  /// Valida uma tabela contra a especificação: SQL por tokens, colunas,
  /// índices, FKs e triggers ([expectedTriggers]: os nomes exatos dos
  /// gatilhos da tabela, cujo SQL o chamador já conferiu; vazio no v0).
  Future<void> _validateTable(
    DatabaseExecutor db,
    SqliteCapability capability,
    TableSpec spec,
    List<Map<String, Object?>> objects, {
    Set<String> expectedTriggers = const {},
  }) async {
    final quoted = _quote(spec.name);
    final row = objects.firstWhere(
      (o) => o['type'] == 'table' && o['name'] == spec.name,
    );
    final sql = row['sql'] as String?;
    if (sql == null) {
      throw _NotValidatable('tabela "${spec.name}" sem SQL de criação');
    }
    // `sameCreateStatement` lança SqlTokenizeException quando o SQL não é
    // analisável: vira `naoValidavel` no chamador.
    if (!spec.acceptedSql.any((accepted) => sameCreateStatement(sql, accepted))) {
      throw _Unknown('SQL de "${spec.name}" diferente da especificação: $sql');
    }

    // Colunas: table_xinfo quando o SQLite tem; senão table_info, que basta
    // aqui porque o SQL acima já foi conferido por tokens (colunas ocultas
    // só existem em tabelas virtuais, e colunas geradas só a partir do 3.31).
    final columns = await db.rawQuery(
      capability.hasTableXinfo
          ? 'PRAGMA table_xinfo($quoted)'
          : 'PRAGMA table_info($quoted)',
    );
    if (columns.isEmpty) {
      throw _NotValidatable('introspecção de "${spec.name}" sem colunas');
    }
    if (columns.length != spec.columns.length) {
      throw _Unknown(
        '"${spec.name}" tem ${columns.length} colunas; esperado '
        '${spec.columns.length}',
      );
    }
    for (var k = 0; k < columns.length; k++) {
      final c = columns[k];
      final e = spec.columns[k];
      final hidden = capability.hasTableXinfo ? (c['hidden'] as int? ?? 0) : 0;
      final matches = c['cid'] == k &&
          c['name'] == e.name &&
          c['type'] == e.type &&
          (c['notnull'] as int) == (e.notNull ? 1 : 0) &&
          c['dflt_value']?.toString() == e.defaultValue &&
          (c['pk'] as int) == e.pkPosition &&
          hidden == 0;
      if (!matches) {
        throw _Unknown('coluna $k de "${spec.name}": $c; esperado $e');
      }
    }

    // Índices: só o automático da PK, quando previsto.
    final indexes = await db.rawQuery('PRAGMA index_list($quoted)');
    final auto = spec.autoIndex;
    if (auto == null) {
      if (indexes.isNotEmpty) {
        throw _Unknown('"${spec.name}" com índices inesperados: $indexes');
      }
    } else {
      if (indexes.length != 1) {
        throw _Unknown('"${spec.name}" com ${indexes.length} índices: $indexes');
      }
      final index = indexes.single;
      if (index['name'] != auto.name ||
          index['unique'] != 1 ||
          index['origin'] != 'pk' ||
          (index['partial'] as int? ?? 0) != 0) {
        throw _Unknown('índice de "${spec.name}" diferente: $index');
      }
      final indexColumns = await db.rawQuery(
        'PRAGMA index_info(${_quote(auto.name)})',
      );
      final names = [
        for (final r in (indexColumns.toList()
          ..sort((a, b) => (a['seqno'] as int).compareTo(b['seqno'] as int))))
          r['name'],
      ];
      if (names.length != auto.columns.length ||
          !List.generate(names.length, (i) => names[i] == auto.columns[i])
              .every((ok) => ok)) {
        throw _Unknown('colunas do índice "${auto.name}": $names');
      }
    }

    final fks = await db.rawQuery('PRAGMA foreign_key_list($quoted)');
    if (fks.isNotEmpty) {
      throw _Unknown('"${spec.name}" com foreign keys: $fks');
    }

    // Triggers já são recusadas como objeto não reconhecido; conferência
    // explícita para a tabela, por defesa em profundidade.
    final triggers = {
      for (final o in objects)
        if (o['type'] == 'trigger' && o['tbl_name'] == spec.name) o['name'],
    };
    if (triggers.length != expectedTriggers.length ||
        !triggers.containsAll(expectedTriggers)) {
      throw _Unknown('"${spec.name}" com triggers $triggers');
    }
  }

  static String _quote(String identifier) =>
      '"${identifier.replaceAll('"', '""')}"';
}
