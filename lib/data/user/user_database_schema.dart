/// Especificações literais dos esquemas do banco do visitante
/// (`expogo_usuario.db`), usadas pelo classificador da F5.3.2B1.
///
/// Escritas à mão a partir do esquema v0 produzido pelo `MinhaFeiraStore` em
/// `b7283aa`/`d647304` — **não** derivadas do código que cria o banco, para
/// que uma mudança futura nele não altere em silêncio o que conta como v0.
///
/// ## Sem contrato v1 nesta etapa
///
/// O ADR-F53-001 fixa as **chaves** do v1 (D2, §4), mas não um DDL completo e
/// aprovado (tipos, `NOT NULL` e padrões das colunas novas). Por isso não há
/// especificação v1 aqui: o classificador nunca declara um banco "v1
/// válido" — `user_version = 1` é classificado como
/// `UserDatabaseClass.v1SemContrato` e recusado (ver o inspetor).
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

  /// `user_version = 1`. Não há contrato v1 aprovado: recusado até existir.
  v1SemContrato,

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
