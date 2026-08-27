import 'package:sqflite/sqflite.dart';

/// Abre (e cria, se necessário) o banco SQLite local com o schema do
/// grafo, expositores e categorias.
///
/// Não decide o caminho do arquivo — recebe [path] pronto, para que o
/// mesmo schema sirva tanto para o banco real do app (via
/// `getDatabasesPath()`) quanto para bancos de teste em memória
/// (`sqflite_common_ffi`, `inMemoryDatabasePath`).
class AppDatabase {
  const AppDatabase._();

  static const int schemaVersion = 1;

  static Future<Database> open(String path) {
    return databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // PRAGMA precisa ser aplicado em onConfigure: roda antes de
        // onCreate/onUpgrade e em toda vez que a conexão é aberta.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _createSchema,
      ),
    );
  }

  static Future<void> _createSchema(Database db, int version) async {
    // Uma linha em `edges` representa uma conexão fisicamente possível.
    // A ausência de conexão nunca é modelada como linha — só a ausência da
    // própria linha (CLAUDE.md, seção 7 / RN17). `ativo` serve apenas para
    // bloqueio temporário de uma conexão que existe fisicamente (RF07.1).
    await db.execute('''
      CREATE TABLE nodes (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        tipo TEXT NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE edges (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        node_a_id TEXT NOT NULL,
        node_b_id TEXT NOT NULL,
        distancia_metros REAL NOT NULL,
        ativo INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (node_a_id) REFERENCES nodes (id),
        FOREIGN KEY (node_b_id) REFERENCES nodes (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE categorias (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE expositores (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        node_acesso_id TEXT NOT NULL,
        FOREIGN KEY (node_acesso_id) REFERENCES nodes (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE expositor_categorias (
        expositor_id TEXT NOT NULL,
        categoria_id TEXT NOT NULL,
        PRIMARY KEY (expositor_id, categoria_id),
        FOREIGN KEY (expositor_id) REFERENCES expositores (id),
        FOREIGN KEY (categoria_id) REFERENCES categorias (id)
      )
    ''');
  }
}
