import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Contrato v0 congelado em b7283aa. Não usa o criador de schema de produção:
/// uma mudança futura nele não pode alterar silenciosamente a fixture legada.
/// O chamador fornece exclusivamente um caminho temporário isolado.
const legacySchema = <String, String>{
  'favoritos': '''
    CREATE TABLE favoritos (
      tipo TEXT NOT NULL,
      id TEXT NOT NULL,
      nome TEXT NOT NULL,
      categoria TEXT,
      criado_em INTEGER NOT NULL,
      PRIMARY KEY (tipo, id)
    )''',
  'visitas': '''
    CREATE TABLE visitas (
      id_expositor TEXT PRIMARY KEY,
      nome TEXT NOT NULL,
      categoria TEXT,
      ordem INTEGER NOT NULL,
      visitado INTEGER NOT NULL DEFAULT 0
    )''',
  'gastos': '''
    CREATE TABLE gastos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      descricao TEXT NOT NULL,
      id_expositor TEXT,
      nome_expositor TEXT,
      valor_centavos INTEGER NOT NULL CHECK (valor_centavos > 0),
      criado_em INTEGER NOT NULL
    )''',
  'preferencias': '''
    CREATE TABLE preferencias (
      chave TEXT PRIMARY KEY,
      valor TEXT NOT NULL
    )''',
};

// Somente entidades fictícias; timestamps e centavos deliberadamente fixos.
const legacyRows = <String, List<Map<String, Object?>>>{
  'favoritos': [
    {
      'tipo': 'expositor', 'id': 'TEST_EXP_A', 'nome': 'Loja "A", São João',
      'categoria': null, 'criado_em': 1700000000123,
    },
    {
      'tipo': 'poi', 'id': 'TEST_POI_A', 'nome': 'Café de teste',
      'categoria': 'Serviço', 'criado_em': 1700000000456,
    },
  ],
  'visitas': [
    {
      'id_expositor': 'TEST_EXP_A', 'nome': 'Loja "A", São João',
      'categoria': null, 'ordem': 3, 'visitado': 0,
    },
    {
      'id_expositor': 'TEST_EXP_B', 'nome': 'Expositor retirado fictício',
      'categoria': 'Teste', 'ordem': 11, 'visitado': 1,
    },
  ],
  'gastos': [
    {
      'id': 7, 'descricao': 'Compra, "amostra"', 'id_expositor': 'TEST_EXP_B',
      'nome_expositor': 'Expositor retirado fictício',
      'valor_centavos': 12345, 'criado_em': 1700000000789,
    },
    {
      'id': 23, 'descricao': 'Água', 'id_expositor': null,
      'nome_expositor': null, 'valor_centavos': 1,
      'criado_em': 1700000000999,
    },
  ],
  'preferencias': [
    {'chave': 'orcamento_centavos', 'valor': '50001'},
    {'chave': 'orientacao_por_voz', 'valor': '1'},
    {'chave': 'preferencia_futura_ficticia', 'valor': 'não descartar'},
  ],
};

enum LegacyShape { complete, partial, unknown }

Future<Database> openTemporaryUserDb(String path, {OpenDatabaseOptions? options}) =>
    databaseFactoryFfi.openDatabase(
      path,
      options: options ?? OpenDatabaseOptions(singleInstance: false),
    );

Future<void> createLegacyFixture(
  String path, {
  LegacyShape shape = LegacyShape.complete,
}) async {
  final db = await openTemporaryUserDb(path);
  try {
    // Parcial reproduz uma interrupção da criação antiga após favoritos,
    // sem chamar MinhaFeiraStore (que completaria as tabelas ausentes).
    final tables = shape == LegacyShape.partial
        ? ['favoritos']
        : legacySchema.keys;
    for (final table in tables) {
      await db.execute(legacySchema[table]!);
      for (final row in legacyRows[table]!) {
        await db.insert(table, row);
      }
    }
    if (shape != LegacyShape.partial) {
      // Maior ID histórico removido: MAX(id)=23, sqlite_sequence.seq=90.
      await db.insert('gastos', {
        ...legacyRows['gastos']!.first,
        'id': 90,
      });
      await db.delete('gastos', where: 'id = ?', whereArgs: [90]);
    }
    if (shape == LegacyShape.unknown) {
      await db.execute('ALTER TABLE favoritos ADD COLUMN origem_externa BLOB');
      await db.execute('CREATE TABLE dado_desconhecido (conteudo TEXT)');
      await db.insert('dado_desconhecido', {'conteudo': 'preservar'});
    }
  } finally {
    await db.close();
  }
}

/// Snapshot SQL bruto, sem conversões dos modelos do app.
/// Inclui o SQL das tabelas (e de índices explícitos, se houver), os dados de
/// cada tabela e a sequência histórica (`sqlite_sequence`). Os índices
/// automáticos (`sqlite_autoindex_*`) e os demais objetos internos `sqlite_*`
/// ficam de fora; as chaves que eles implementam continuam no SQL da tabela.
Future<Map<String, Object?>> legacySnapshot(Database db) async {
  final schema = await db.rawQuery(
    "SELECT type, name, tbl_name, sql FROM sqlite_master "
    "WHERE name NOT LIKE 'sqlite_%' OR name = 'sqlite_sequence' "
    'ORDER BY type, name',
  );
  final rows = <String, Object?>{};
  for (final entry in schema.where((r) => r['type'] == 'table')) {
    final name = entry['name'] as String;
    final quoted = '"${name.replaceAll('"', '""')}"';
    rows[name] = await db.rawQuery('SELECT * FROM $quoted ORDER BY rowid');
  }
  return {'version': await db.getVersion(), 'schema': schema, 'rows': rows};
}
