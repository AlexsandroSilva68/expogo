/// Especificações literais dos esquemas do banco do visitante
/// (`expogo_usuario.db`), usadas pelo classificador da F5.3.2B1.
///
/// Escritas à mão a partir do esquema v0 produzido pelo `MinhaFeiraStore` em
/// `b7283aa`/`d647304` — **não** derivadas do código que cria o banco, para
/// que uma mudança futura nele não altere em silêncio o que conta como v0.
///
/// ## Especificação v1 (F5.3.2C)
///
/// Com o contrato v1 aprovado, [v1Tables] e [v1Triggers] descrevem o único
/// esquema v1 aceito. Também são escritas à mão, numa formatação diferente
/// da do DDL de criação (`user_database_v1_sql.dart`): a comparação é por
/// tokens normalizados, então a coincidência é uma conferência
/// independente, não uma cópia. Antes do contrato, `user_version = 1` era
/// recusado como "v1 sem contrato"; agora é `v1Completo` ou `v1Divergente`.
library;

/// Uma coluna esperada, como o SQLite a descreve em `PRAGMA table_info`.
class ColumnSpec {
  final String name;

  /// Tipo declarado, exatamente como o SQLite o devolve.
  final String type;
  final bool notNull;

  /// `dflt_value` de `table_info`: o **texto** da expressão padrão, ou `null`.
  final String? defaultValue;

  /// Posição na chave primária (0 = fora da PK; 1, 2… = ordem na PK).
  final int pkPosition;

  const ColumnSpec(
    this.name,
    this.type, {
    this.notNull = false,
    this.defaultValue,
    this.pkPosition = 0,
  });

  @override
  String toString() =>
      '$name $type notnull=$notNull dflt=$defaultValue pk=$pkPosition';
}

/// Um índice automático esperado (criado pelo SQLite para uma PK não
/// inteira), com as colunas na ordem.
class AutoIndexSpec {
  final String name;
  final List<String> columns;

  const AutoIndexSpec(this.name, this.columns);
}

/// Uma tabela esperada: SQL de criação aceito (comparado por tokens),
/// colunas, índice automático da PK e se usa `AUTOINCREMENT`.
class TableSpec {
  final String name;

  /// Variantes aceitas do `CREATE TABLE`, comparadas por tokens
  /// normalizados (sem `IF NOT EXISTS`). Lista **fechada**: só o que o app
  /// realmente produziu.
  final List<String> acceptedSql;
  final List<ColumnSpec> columns;
  final AutoIndexSpec? autoIndex;
  final bool autoincrement;

  const TableSpec({
    required this.name,
    required this.acceptedSql,
    required this.columns,
    this.autoIndex,
    this.autoincrement = false,
  });
}

/// Esquema v0 do banco do visitante: quatro tabelas, sem índices além dos
/// automáticos das PKs, sem FKs, triggers ou views.
const List<TableSpec> v0Tables = [
  TableSpec(
    name: 'favoritos',
    acceptedSql: [
      'CREATE TABLE favoritos ('
          'tipo TEXT NOT NULL, id TEXT NOT NULL, nome TEXT NOT NULL, '
          'categoria TEXT, criado_em INTEGER NOT NULL, '
          'PRIMARY KEY (tipo, id))',
    ],
    columns: [
      ColumnSpec('tipo', 'TEXT', notNull: true, pkPosition: 1),
      ColumnSpec('id', 'TEXT', notNull: true, pkPosition: 2),
      ColumnSpec('nome', 'TEXT', notNull: true),
      ColumnSpec('categoria', 'TEXT'),
      ColumnSpec('criado_em', 'INTEGER', notNull: true),
    ],
    autoIndex: AutoIndexSpec('sqlite_autoindex_favoritos_1', ['tipo', 'id']),
  ),
  TableSpec(
    name: 'visitas',
    acceptedSql: [
      'CREATE TABLE visitas ('
          'id_expositor TEXT PRIMARY KEY, nome TEXT NOT NULL, categoria TEXT, '
          'ordem INTEGER NOT NULL, visitado INTEGER NOT NULL DEFAULT 0)',
    ],
    columns: [
      ColumnSpec('id_expositor', 'TEXT', pkPosition: 1),
      ColumnSpec('nome', 'TEXT', notNull: true),
      ColumnSpec('categoria', 'TEXT'),
      ColumnSpec('ordem', 'INTEGER', notNull: true),
      ColumnSpec('visitado', 'INTEGER', notNull: true, defaultValue: '0'),
    ],
    autoIndex: AutoIndexSpec('sqlite_autoindex_visitas_1', ['id_expositor']),
  ),
  TableSpec(
    name: 'gastos',
    acceptedSql: [
      'CREATE TABLE gastos ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, descricao TEXT NOT NULL, '
          'id_expositor TEXT, nome_expositor TEXT, '
          'valor_centavos INTEGER NOT NULL CHECK (valor_centavos > 0), '
          'criado_em INTEGER NOT NULL)',
    ],
    columns: [
      ColumnSpec('id', 'INTEGER', pkPosition: 1),
      ColumnSpec('descricao', 'TEXT', notNull: true),
      ColumnSpec('id_expositor', 'TEXT'),
      ColumnSpec('nome_expositor', 'TEXT'),
      ColumnSpec('valor_centavos', 'INTEGER', notNull: true),
      ColumnSpec('criado_em', 'INTEGER', notNull: true),
    ],
    autoincrement: true,
  ),
  TableSpec(
    name: 'preferencias',
    acceptedSql: [
      'CREATE TABLE preferencias (chave TEXT PRIMARY KEY, valor TEXT NOT NULL)',
    ],
    columns: [
      ColumnSpec('chave', 'TEXT', pkPosition: 1),
      ColumnSpec('valor', 'TEXT', notNull: true),
    ],
    autoIndex: AutoIndexSpec(
      'sqlite_autoindex_preferencias_1',
      ['chave'],
    ),
  ),
];

/// Condição de formato da edição (`edition_id`), escrita por extenso como
/// nos `CHECK` (só para as especificações abaixo, comparadas por tokens).
const String _edicaoValida =
    "coalesce(typeof(edition_id) = 'text' AND instr(edition_id, char(0)) = 0 "
    'AND length(edition_id) BETWEEN 1 AND 64 '
    "AND edition_id NOT GLOB '*[^a-z0-9-]*' AND edition_id NOT GLOB '-*' "
    "AND edition_id NOT GLOB '*-' AND edition_id NOT GLOB '*--*', 0)";

/// Esquema v1: cinco tabelas da aplicação. `gastos` é o v0 com a coluna do
/// `ALTER` no fim; `preferencias` é a do v0.
const List<TableSpec> v1Tables = [
  TableSpec(
    name: 'favoritos',
    acceptedSql: [
      'CREATE TABLE favoritos ('
          'edition_id TEXT NOT NULL CHECK ($_edicaoValida), '
          "tipo TEXT NOT NULL CHECK (coalesce(tipo IN ('expositor', 'poi'), 0)), "
          'id TEXT NOT NULL CHECK '
          "(coalesce(typeof(id) = 'text' AND length(id) > 0, 0)), "
          "nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)), "
          'categoria TEXT CHECK '
          "(categoria IS NULL OR typeof(categoria) = 'text'), "
          'criado_em INTEGER NOT NULL CHECK '
          "(coalesce(typeof(criado_em) = 'integer', 0)), "
          'PRIMARY KEY (edition_id, tipo, id))',
    ],
    columns: [
      ColumnSpec('edition_id', 'TEXT', notNull: true, pkPosition: 1),
      ColumnSpec('tipo', 'TEXT', notNull: true, pkPosition: 2),
      ColumnSpec('id', 'TEXT', notNull: true, pkPosition: 3),
      ColumnSpec('nome', 'TEXT', notNull: true),
      ColumnSpec('categoria', 'TEXT'),
      ColumnSpec('criado_em', 'INTEGER', notNull: true),
    ],
    autoIndex: AutoIndexSpec(
      'sqlite_autoindex_favoritos_1',
      ['edition_id', 'tipo', 'id'],
    ),
  ),
  TableSpec(
    name: 'visitas',
    acceptedSql: [
      'CREATE TABLE visitas ('
          'edition_id TEXT NOT NULL CHECK ($_edicaoValida), '
          'id_expositor TEXT NOT NULL CHECK (coalesce(typeof(id_expositor) '
          "= 'text' AND length(id_expositor) > 0, 0)), "
          "nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)), "
          'categoria TEXT CHECK '
          "(categoria IS NULL OR typeof(categoria) = 'text'), "
          'ordem INTEGER NOT NULL CHECK '
          "(coalesce(typeof(ordem) = 'integer', 0)), "
          'visitado INTEGER NOT NULL DEFAULT 0 CHECK (coalesce(typeof(visitado) '
          "= 'integer' AND visitado IN (0, 1), 0)), "
          'PRIMARY KEY (edition_id, id_expositor))',
    ],
    columns: [
      ColumnSpec('edition_id', 'TEXT', notNull: true, pkPosition: 1),
      ColumnSpec('id_expositor', 'TEXT', notNull: true, pkPosition: 2),
      ColumnSpec('nome', 'TEXT', notNull: true),
      ColumnSpec('categoria', 'TEXT'),
      ColumnSpec('ordem', 'INTEGER', notNull: true),
      ColumnSpec('visitado', 'INTEGER', notNull: true, defaultValue: '0'),
    ],
    autoIndex: AutoIndexSpec(
      'sqlite_autoindex_visitas_1',
      ['edition_id', 'id_expositor'],
    ),
  ),
  TableSpec(
    name: 'gastos',
    acceptedSql: [
      'CREATE TABLE gastos ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, descricao TEXT NOT NULL, '
          'id_expositor TEXT, nome_expositor TEXT, '
          'valor_centavos INTEGER NOT NULL CHECK (valor_centavos > 0), '
          'criado_em INTEGER NOT NULL, '
          "edition_id TEXT NOT NULL DEFAULT '')",
    ],
    columns: [
      ColumnSpec('id', 'INTEGER', pkPosition: 1),
      ColumnSpec('descricao', 'TEXT', notNull: true),
      ColumnSpec('id_expositor', 'TEXT'),
      ColumnSpec('nome_expositor', 'TEXT'),
      ColumnSpec('valor_centavos', 'INTEGER', notNull: true),
      ColumnSpec('criado_em', 'INTEGER', notNull: true),
      ColumnSpec('edition_id', 'TEXT', notNull: true, defaultValue: "''"),
    ],
    autoincrement: true,
  ),
  TableSpec(
    name: 'preferencias',
    acceptedSql: [
      'CREATE TABLE preferencias (chave TEXT PRIMARY KEY, valor TEXT NOT NULL)',
    ],
    columns: [
      ColumnSpec('chave', 'TEXT', pkPosition: 1),
      ColumnSpec('valor', 'TEXT', notNull: true),
    ],
    autoIndex: AutoIndexSpec(
      'sqlite_autoindex_preferencias_1',
      ['chave'],
    ),
  ),
  TableSpec(
    name: 'orcamentos',
    acceptedSql: [
      'CREATE TABLE orcamentos ('
          'edition_id TEXT NOT NULL PRIMARY KEY CHECK ($_edicaoValida), '
          'valor_centavos INTEGER NOT NULL CHECK (coalesce(typeof(valor_centavos) '
          "= 'integer' AND valor_centavos > 0, 0)))",
    ],
    columns: [
      ColumnSpec('edition_id', 'TEXT', notNull: true, pkPosition: 1),
      ColumnSpec('valor_centavos', 'INTEGER', notNull: true),
    ],
    autoIndex: AutoIndexSpec('sqlite_autoindex_orcamentos_1', ['edition_id']),
  ),
];

/// Um gatilho esperado: nome, tabela e SQL aceito (comparado por tokens).
class TriggerSpec {
  final String name;
  final String table;
  final String acceptedSql;

  const TriggerSpec(this.name, this.table, this.acceptedSql);
}

const String _condicaoGastos =
    "coalesce(typeof(NEW.edition_id) = 'text' "
    'AND instr(NEW.edition_id, char(0)) = 0 '
    'AND length(NEW.edition_id) BETWEEN 1 AND 64 '
    "AND NEW.edition_id NOT GLOB '*[^a-z0-9-]*' "
    "AND NEW.edition_id NOT GLOB '-*' AND NEW.edition_id NOT GLOB '*-' "
    "AND NEW.edition_id NOT GLOB '*--*' "
    "AND typeof(NEW.descricao) = 'text' "
    "AND (NEW.id_expositor IS NULL OR typeof(NEW.id_expositor) = 'text') "
    "AND (NEW.nome_expositor IS NULL OR typeof(NEW.nome_expositor) = 'text') "
    "AND typeof(NEW.valor_centavos) = 'integer' AND NEW.valor_centavos > 0 "
    "AND typeof(NEW.criado_em) = 'integer', 0) = 0";

/// Os dois gatilhos `AFTER` de `gastos` do v1 — e nenhum outro gatilho.
const List<TriggerSpec> v1Triggers = [
  TriggerSpec(
    'gastos_valida_insert',
    'gastos',
    'CREATE TRIGGER gastos_valida_insert AFTER INSERT ON gastos '
        'WHEN $_condicaoGastos '
        "BEGIN SELECT RAISE(ABORT, 'gastos: registro invalido'); END",
  ),
  TriggerSpec(
    'gastos_valida_update',
    'gastos',
    'CREATE TRIGGER gastos_valida_update AFTER UPDATE ON gastos '
        'WHEN $_condicaoGastos '
        "BEGIN SELECT RAISE(ABORT, 'gastos: registro invalido'); END",
  ),
];

/// Tabela interna do SQLite que guarda a sequência do `AUTOINCREMENT`.
/// Existe se, e só se, alguma tabela da aplicação usa `AUTOINCREMENT`.
const TableSpec sqliteSequenceTable = TableSpec(
  name: 'sqlite_sequence',
  acceptedSql: ['CREATE TABLE sqlite_sequence(name,seq)'],
  columns: [ColumnSpec('name', ''), ColumnSpec('seq', '')],
);

/// Metadata reconhecida da plataforma Android: `android_metadata(locale
/// TEXT)`, criada pela abertura gravável do `SQLiteDatabase` (o sqflite não
/// usa `NO_LOCALIZED_COLLATORS`). Só esta estrutura exata é aceita, com no
/// máximo uma linha de valor `TEXT`.
const TableSpec androidMetadataTable = TableSpec(
  name: 'android_metadata',
  acceptedSql: ['CREATE TABLE android_metadata (locale TEXT)'],
  columns: [ColumnSpec('locale', 'TEXT')],
);

/// Classificação de um banco do visitante **já aberto** (F5.3.2B1).
///
/// Classes que dependem do estado dos arquivos (banco ausente, original
/// ausente com cópia de segurança) são da F5.3.2B2: o classificador só
/// recebe uma conexão.
enum UserDatabaseClass {
  /// `user_version = 0`, nenhum objeto da aplicação; no máximo a metadata
  /// reconhecida da plataforma.
  vazia,

  /// `user_version = 0` e as quatro tabelas v0 exatamente conforme a
  /// especificação.
  v0Completo,

  /// `user_version = 0`, só parte das tabelas v0, todas exatas, sem nenhum
  /// outro objeto da aplicação. Recusado (H2).
  v0Parcial,

  /// `user_version = 1` e o esquema e os dados exatamente conforme a
  /// especificação v1 ([v1Tables], [v1Triggers]).
  v1Completo,

  /// `user_version = 1` com qualquer divergência da especificação v1
  /// (objeto, coluna, `CHECK`, gatilho, sequência ou dado). Recusado.
  v1Divergente,

  /// Qualquer objeto ou divergência não reconhecidos. Recusado (H3).
  desconhecido,

  /// A estrutura não pôde ser validada com segurança (SQL não analisável,
  /// versão do SQLite não reconhecida, introspecção incompleta). Recusado.
  naoValidavel,

  /// `user_version > 1`. Recusado.
  futura,

  /// `user_version < 0`. Recusado.
  versaoInvalida,

  /// Integridade ou leitura falhou. Recusado.
  ilegivel,
}
