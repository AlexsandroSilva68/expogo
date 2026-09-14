import 'package:sqflite/sqflite.dart';

/// Abre (e cria, se necessário) o banco SQLite local com o schema do
/// grafo, expositores e categorias.
///
/// Não decide o caminho do arquivo — recebe [path] pronto, para que o
/// mesmo schema sirva tanto para o banco real do app (via
/// `getDatabasesPath()`) quanto para bancos de teste em memória
/// (`sqflite_common_ffi`, `inMemoryDatabasePath`).
///
/// ## Estratégia de migração (decisão D4)
///
/// O banco local é **inteiramente derivado de uma fonte versionada** — os
/// CSVs de `assets/base_espacial/` — e não guarda nenhum dado criado pelo
/// usuário. Por isso a migração de versão **recria as tabelas derivadas e
/// reimporta a fonte**, em vez de aplicar `ALTER TABLE` incremental: não há
/// nada a preservar, e uma sequência de `ALTER` deixaria estados
/// intermediários meio-migrados difíceis de auditar.
///
/// Essa recriação é **explícita e previsível**, acontecendo apenas em
/// [_recreateDerivedSchema] durante `onUpgrade`/`onDowngrade`. Ela **nunca**
/// é usada como fallback silencioso para erro em tempo de execução: se uma
/// importação falhar, o erro é reportado e o banco não é apagado para
/// "resolver" o problema.
///
/// Quando houver dados de usuário (favoritos, histórico), esta estratégia
/// precisa ser revista — essas tabelas terão de ser preservadas na
/// migração.
class AppDatabase {
  const AppDatabase._();

  /// v1 — schema inicial (Módulo 2), com `edges.distancia_metros`.
  /// v2 — base espacial da ABCasa: peso relativo em vez de metros, tipo/via/
  ///      sentido nas arestas, atributos de origem nos nós e metadados.
  static const int schemaVersion = 2;

  static Future<Database> open(String path) {
    return databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        // PRAGMA precisa ser aplicado em onConfigure: roda antes de
        // onCreate/onUpgrade e em toda vez que a conexão é aberta.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _createSchema(db),
        onUpgrade: (db, oldVersion, newVersion) =>
            _recreateDerivedSchema(db, from: oldVersion, to: newVersion),
        onDowngrade: (db, oldVersion, newVersion) =>
            _recreateDerivedSchema(db, from: oldVersion, to: newVersion),
      ),
    );
  }

  /// Recriação controlada das tabelas derivadas da base espacial.
  ///
  /// Documentada e intencional (decisão D4): descarta o conteúdo derivado e
  /// recria o schema, para que a fonte versionada seja reimportada em
  /// seguida. Quem chama a abertura do banco é responsável por reimportar.
  static Future<void> _recreateDerivedSchema(
    Database db, {
    required int from,
    required int to,
  }) async {
    // Ordem inversa das dependências de chave estrangeira.
    const derivedTables = [
      'expositor_categorias',
      'expositores',
      'categorias',
      'edges',
      'nodes',
      'base_metadata',
    ];
    for (final table in derivedTables) {
      await db.execute('DROP TABLE IF EXISTS $table');
    }
    await _createSchema(db);
  }

  static Future<void> _createSchema(Database db) async {
    // Metadados da base espacial importada.
    //
    // Guarda, entre outras coisas, o `maxImageY` usado pela
    // `SpatialCoordinateTransform`. Os nós persistem **apenas a coordenada
    // de domínio** (+y para cima, decisão D1); a coordenada de imagem é
    // obtida de volta pela transformação reversível, e sem este valor essa
    // volta seria impossível.
    await db.execute('''
      CREATE TABLE base_metadata (
        chave TEXT PRIMARY KEY,
        valor TEXT NOT NULL
      )
    ''');

    // `x` e `y` são coordenada de **domínio** (+y para cima), já
    // convertidas na importação (CLAUDE.md §7.4). Nunca coordenada de
    // imagem.
    //
    // As colunas a partir de `zona` preservam atributos que vêm da base e
    // ainda não têm regra de negócio associada (decisão D2): guardá-los
    // agora evita uma nova migração quando as Fases 3 e 4 precisarem deles.
    await db.execute('''
      CREATE TABLE nodes (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        tipo TEXT NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        zona TEXT,
        modelo_wc TEXT,
        rua TEXT,
        avenida TEXT,
        id_expositor TEXT,
        lado TEXT
      )
    ''');

    // Uma linha em `edges` representa uma conexão fisicamente possível.
    // A ausência de conexão nunca é modelada como linha — só a ausência da
    // própria linha (CLAUDE.md §7.2). `ativo` serve apenas para bloqueio
    // temporário de uma conexão que existe fisicamente (RF07.1).
    //
    // `peso` é custo geométrico relativo, **não metro** (CLAUDE.md §7.1) —
    // por isso a coluna não se chama mais `distancia_metros`.
    //
    // `via` é nullable por um motivo real, não por dado faltando: na base
    // da ABCasa as 3 arestas de portão legitimamente não pertencem a uma
    // via. As outras 2.124 têm via preenchida.
    await db.execute('''
      CREATE TABLE edges (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        node_a_id TEXT NOT NULL,
        node_b_id TEXT NOT NULL,
        peso REAL NOT NULL,
        tipo TEXT NOT NULL,
        via TEXT,
        sentido TEXT NOT NULL,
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

    // Índices para a leitura do grafo: a montagem da adjacência varre as
    // arestas pelos dois extremos.
    await db.execute('CREATE INDEX idx_edges_node_a ON edges (node_a_id)');
    await db.execute('CREATE INDEX idx_edges_node_b ON edges (node_b_id)');
  }
}
