/// SQL **literal e completo** do banco do visitante v1 (contrato v1,
/// F5.3.2C). Nenhuma instrução é montada por concatenação ou interpolação:
/// cada texto aqui é exatamente o que vai ao SQLite.
///
/// ## Origem do DDL
///
/// O DDL é o texto validado pelas sondas N16 (desktop, SQLite 3.53.4) e H8
/// (Android 15, SQLite 3.44.5), copiado do gerador das sondas sem nenhuma
/// alteração. O teste `user_database_v1_sql_test.dart` reconstrói o texto
/// com uma cópia independente daquele gerador e confere o SHA-256.
///
/// ## Edição
///
/// O identificador da edição **nunca** aparece neste arquivo: o DML recebe a
/// edição por parâmetro (`?`), vinda da definição única em
/// `FairEdition.currentId`. A regra de formato (`EDICAO_VALIDA`) está
/// expandida em cada `CHECK` e gatilho:
///
/// ```sql
/// typeof(x) = 'text' AND instr(x, char(0)) = 0
/// AND length(x) BETWEEN 1 AND 64
/// AND x NOT GLOB '*[^a-z0-9-]*' AND x NOT GLOB '-*'
/// AND x NOT GLOB '*-' AND x NOT GLOB '*--*'
/// ```
///
/// `instr(x, char(0))` vem antes de `length` porque `length()` de um texto
/// para no primeiro NUL. Toda condição está em `coalesce(…, 0)`: um `NULL`
/// nunca passa por um `CHECK` nem escapa de um gatilho.
///
/// ## `gastos`
///
/// A tabela **nunca é reconstruída** (o `AUTOINCREMENT` e o
/// `sqlite_sequence` são preservados): o banco novo cria o `gastos` v0
/// literal e aplica o mesmo `ALTER` da migração, de modo que os dois
/// caminhos terminam no mesmo esquema. O padrão `''` da coluna nova é uma
/// sentinela **inválida**: um `INSERT` sem edição é recusado pelo gatilho.
library;

// ==========================================================================
// DDL (texto das sondas N16/H8)
// ==========================================================================

const String v1FavoritosDdl = r"""CREATE TABLE favoritos (
  edition_id TEXT NOT NULL CHECK (coalesce(
      typeof(edition_id) = 'text'
      AND instr(edition_id, char(0)) = 0
      AND length(edition_id) BETWEEN 1 AND 64
      AND edition_id NOT GLOB '*[^a-z0-9-]*'
      AND edition_id NOT GLOB '-*'
      AND edition_id NOT GLOB '*-'
      AND edition_id NOT GLOB '*--*', 0)),
  tipo TEXT NOT NULL CHECK (coalesce(tipo IN ('expositor', 'poi'), 0)),
  id TEXT NOT NULL CHECK (coalesce(typeof(id) = 'text' AND length(id) > 0, 0)),
  nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)),
  categoria TEXT CHECK (categoria IS NULL OR typeof(categoria) = 'text'),
  criado_em INTEGER NOT NULL CHECK (coalesce(typeof(criado_em) = 'integer', 0)),
  PRIMARY KEY (edition_id, tipo, id)
)""";

const String v1VisitasDdl = r"""CREATE TABLE visitas (
  edition_id TEXT NOT NULL CHECK (coalesce(
      typeof(edition_id) = 'text'
      AND instr(edition_id, char(0)) = 0
      AND length(edition_id) BETWEEN 1 AND 64
      AND edition_id NOT GLOB '*[^a-z0-9-]*'
      AND edition_id NOT GLOB '-*'
      AND edition_id NOT GLOB '*-'
      AND edition_id NOT GLOB '*--*', 0)),
  id_expositor TEXT NOT NULL CHECK (coalesce(typeof(id_expositor) = 'text' AND length(id_expositor) > 0, 0)),
  nome TEXT NOT NULL CHECK (coalesce(typeof(nome) = 'text', 0)),
  categoria TEXT CHECK (categoria IS NULL OR typeof(categoria) = 'text'),
  ordem INTEGER NOT NULL CHECK (coalesce(typeof(ordem) = 'integer', 0)),
  visitado INTEGER NOT NULL DEFAULT 0 CHECK (coalesce(typeof(visitado) = 'integer' AND visitado IN (0, 1), 0)),
  PRIMARY KEY (edition_id, id_expositor)
)""";

/// `gastos` v0 literal, como o `MinhaFeiraStore` v0 o criava. Só no banco
/// novo; na migração a tabela já existe.
const String v0GastosDdl = r"""      CREATE TABLE IF NOT EXISTS gastos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        descricao TEXT NOT NULL,
        id_expositor TEXT,
        nome_expositor TEXT,
        valor_centavos INTEGER NOT NULL CHECK (valor_centavos > 0),
        criado_em INTEGER NOT NULL
      )""";

const String v1AlterGastos =
    r"""ALTER TABLE gastos ADD COLUMN edition_id TEXT NOT NULL DEFAULT ''""";

const String v1GatilhoInsertDdl = r"""CREATE TRIGGER gastos_valida_insert AFTER INSERT ON gastos
WHEN coalesce(
      typeof(NEW.edition_id) = 'text'
      AND instr(NEW.edition_id, char(0)) = 0
      AND length(NEW.edition_id) BETWEEN 1 AND 64
      AND NEW.edition_id NOT GLOB '*[^a-z0-9-]*'
      AND NEW.edition_id NOT GLOB '-*'
      AND NEW.edition_id NOT GLOB '*-'
      AND NEW.edition_id NOT GLOB '*--*'
      AND typeof(NEW.descricao) = 'text'
      AND (NEW.id_expositor IS NULL OR typeof(NEW.id_expositor) = 'text')
      AND (NEW.nome_expositor IS NULL OR typeof(NEW.nome_expositor) = 'text')
      AND typeof(NEW.valor_centavos) = 'integer'
      AND NEW.valor_centavos > 0
      AND typeof(NEW.criado_em) = 'integer', 0) = 0
BEGIN SELECT RAISE(ABORT, 'gastos: registro invalido'); END""";

const String v1GatilhoUpdateDdl = r"""CREATE TRIGGER gastos_valida_update AFTER UPDATE ON gastos
WHEN coalesce(
      typeof(NEW.edition_id) = 'text'
      AND instr(NEW.edition_id, char(0)) = 0
      AND length(NEW.edition_id) BETWEEN 1 AND 64
      AND NEW.edition_id NOT GLOB '*[^a-z0-9-]*'
      AND NEW.edition_id NOT GLOB '-*'
      AND NEW.edition_id NOT GLOB '*-'
      AND NEW.edition_id NOT GLOB '*--*'
      AND typeof(NEW.descricao) = 'text'
      AND (NEW.id_expositor IS NULL OR typeof(NEW.id_expositor) = 'text')
      AND (NEW.nome_expositor IS NULL OR typeof(NEW.nome_expositor) = 'text')
      AND typeof(NEW.valor_centavos) = 'integer'
      AND NEW.valor_centavos > 0
      AND typeof(NEW.criado_em) = 'integer', 0) = 0
BEGIN SELECT RAISE(ABORT, 'gastos: registro invalido'); END""";

/// `preferencias` v0 literal. Só no banco novo; na migração a tabela fica
/// intocada.
const String v0PreferenciasDdl = r"""      CREATE TABLE IF NOT EXISTS preferencias (
        chave TEXT PRIMARY KEY,
        valor TEXT NOT NULL
      )""";

const String v1OrcamentosDdl = r"""CREATE TABLE orcamentos (
  edition_id TEXT NOT NULL PRIMARY KEY CHECK (coalesce(
      typeof(edition_id) = 'text'
      AND instr(edition_id, char(0)) = 0
      AND length(edition_id) BETWEEN 1 AND 64
      AND edition_id NOT GLOB '*[^a-z0-9-]*'
      AND edition_id NOT GLOB '-*'
      AND edition_id NOT GLOB '*-'
      AND edition_id NOT GLOB '*--*', 0)),
  valor_centavos INTEGER NOT NULL CHECK (coalesce(typeof(valor_centavos) = 'integer' AND valor_centavos > 0, 0))
)""";

/// Banco novo: a mesma sequência de DDL da migração, na ordem das sondas.
const List<String> v1CreationDdl = [
  v1FavoritosDdl,
  v1VisitasDdl,
  v0GastosDdl,
  v1AlterGastos,
  v1GatilhoInsertDdl,
  v1GatilhoUpdateDdl,
  v0PreferenciasDdl,
  v1OrcamentosDdl,
];

// ==========================================================================
// Migração v0 → v1 (DML com a edição por parâmetro)
// ==========================================================================

const String v1RenameFavoritos =
    'ALTER TABLE favoritos RENAME TO favoritos_v0';

/// Parâmetro: edição.
const String v1CopyFavoritos =
    'INSERT INTO favoritos (edition_id, tipo, id, nome, categoria, criado_em) '
    'SELECT ?, tipo, id, nome, categoria, criado_em FROM favoritos_v0';

const String v1RenameVisitas = 'ALTER TABLE visitas RENAME TO visitas_v0';

/// Parâmetro: edição.
const String v1CopyVisitas =
    'INSERT INTO visitas '
    '(edition_id, id_expositor, nome, categoria, ordem, visitado) '
    'SELECT ?, id_expositor, nome, categoria, ordem, visitado FROM visitas_v0';

/// Parâmetro: edição.
const String v1UpdateGastosEdition = 'UPDATE gastos SET edition_id = ?';

/// Parâmetros: edição, valor em centavos.
const String v1InsertOrcamento =
    'INSERT INTO orcamentos (edition_id, valor_centavos) VALUES (?, ?)';

const String v1DropFavoritosV0 = 'DROP TABLE favoritos_v0';
const String v1DropVisitasV0 = 'DROP TABLE visitas_v0';

/// Chave do orçamento v0 em `preferencias` (lida, nunca alterada).
const String v0BudgetKey = 'orcamento_centavos';

/// Parâmetro: [v0BudgetKey].
const String v0SelectBudget =
    'SELECT valor, typeof(valor) AS t FROM preferencias WHERE chave = ?';

// ==========================================================================
// Pré-validação do v0 (somente leitura): cada consulta conta violações
// ==========================================================================

const String v0ViolacoesFavoritos =
    "SELECT count(*) FROM favoritos WHERE "
    "NOT coalesce(typeof(tipo) = 'text' AND tipo IN ('expositor', 'poi'), 0) "
    "OR NOT coalesce(typeof(id) = 'text' AND length(id) > 0, 0) "
    "OR NOT coalesce(typeof(nome) = 'text', 0) "
    "OR NOT (categoria IS NULL OR typeof(categoria) = 'text') "
    "OR NOT coalesce(typeof(criado_em) = 'integer', 0)";

const String v0ViolacoesVisitas =
    "SELECT count(*) FROM visitas WHERE "
    "NOT coalesce(typeof(id_expositor) = 'text' AND length(id_expositor) > 0, 0) "
    "OR NOT coalesce(typeof(nome) = 'text', 0) "
    "OR NOT (categoria IS NULL OR typeof(categoria) = 'text') "
    "OR NOT coalesce(typeof(ordem) = 'integer', 0) "
    "OR NOT coalesce(typeof(visitado) = 'integer' AND visitado IN (0, 1), 0)";

const String v0ViolacoesGastos =
    "SELECT count(*) FROM gastos WHERE "
    "NOT coalesce(typeof(id) = 'integer', 0) "
    "OR NOT coalesce(typeof(descricao) = 'text', 0) "
    "OR NOT (id_expositor IS NULL OR typeof(id_expositor) = 'text') "
    "OR NOT (nome_expositor IS NULL OR typeof(nome_expositor) = 'text') "
    "OR NOT coalesce(typeof(valor_centavos) = 'integer' AND valor_centavos > 0, 0) "
    "OR NOT coalesce(typeof(criado_em) = 'integer', 0)";

const String v0ViolacoesPreferencias =
    "SELECT count(*) FROM preferencias WHERE "
    "NOT coalesce(typeof(chave) = 'text' AND typeof(valor) = 'text', 0)";

/// `sqlite_sequence` coerente com `gastos` (v0 e v1): só a entrada
/// `gastos`, com `seq` inteiro maior ou igual ao maior `id`; e entrada
/// presente sempre que houver linhas.
const String violacoesSequencia =
    "SELECT "
    "(SELECT count(*) FROM sqlite_sequence WHERE name IS NOT 'gastos') "
    "+ (SELECT count(*) FROM sqlite_sequence WHERE name = 'gastos' AND NOT "
    "coalesce(typeof(seq) = 'integer' "
    "AND seq >= (SELECT coalesce(max(id), 0) FROM gastos), 0)) "
    "+ (CASE WHEN (SELECT count(*) FROM sqlite_sequence "
    "WHERE name = 'gastos') > 1 THEN 1 ELSE 0 END) "
    "+ (CASE WHEN EXISTS (SELECT 1 FROM gastos) "
    "AND NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name = 'gastos') "
    "THEN 1 ELSE 0 END)";

// ==========================================================================
// Conferência de dados do v1: cada consulta conta violações
// ==========================================================================

const String v1ViolacoesFavoritos =
    "SELECT count(*) FROM favoritos WHERE "
    "NOT coalesce(typeof(edition_id) = 'text' "
    "AND instr(edition_id, char(0)) = 0 "
    "AND length(edition_id) BETWEEN 1 AND 64 "
    "AND edition_id NOT GLOB '*[^a-z0-9-]*' "
    "AND edition_id NOT GLOB '-*' "
    "AND edition_id NOT GLOB '*-' "
    "AND edition_id NOT GLOB '*--*', 0) "
    "OR NOT coalesce(typeof(tipo) = 'text' AND tipo IN ('expositor', 'poi'), 0) "
    "OR NOT coalesce(typeof(id) = 'text' AND length(id) > 0, 0) "
    "OR NOT coalesce(typeof(nome) = 'text', 0) "
    "OR NOT (categoria IS NULL OR typeof(categoria) = 'text') "
    "OR NOT coalesce(typeof(criado_em) = 'integer', 0)";

const String v1ViolacoesVisitas =
    "SELECT count(*) FROM visitas WHERE "
    "NOT coalesce(typeof(edition_id) = 'text' "
    "AND instr(edition_id, char(0)) = 0 "
    "AND length(edition_id) BETWEEN 1 AND 64 "
    "AND edition_id NOT GLOB '*[^a-z0-9-]*' "
    "AND edition_id NOT GLOB '-*' "
    "AND edition_id NOT GLOB '*-' "
    "AND edition_id NOT GLOB '*--*', 0) "
    "OR NOT coalesce(typeof(id_expositor) = 'text' AND length(id_expositor) > 0, 0) "
    "OR NOT coalesce(typeof(nome) = 'text', 0) "
    "OR NOT (categoria IS NULL OR typeof(categoria) = 'text') "
    "OR NOT coalesce(typeof(ordem) = 'integer', 0) "
    "OR NOT coalesce(typeof(visitado) = 'integer' AND visitado IN (0, 1), 0)";

const String v1ViolacoesGastos =
    "SELECT count(*) FROM gastos WHERE "
    "NOT coalesce(typeof(edition_id) = 'text' "
    "AND instr(edition_id, char(0)) = 0 "
    "AND length(edition_id) BETWEEN 1 AND 64 "
    "AND edition_id NOT GLOB '*[^a-z0-9-]*' "
    "AND edition_id NOT GLOB '-*' "
    "AND edition_id NOT GLOB '*-' "
    "AND edition_id NOT GLOB '*--*', 0) "
    "OR NOT coalesce(typeof(id) = 'integer', 0) "
    "OR NOT coalesce(typeof(descricao) = 'text', 0) "
    "OR NOT (id_expositor IS NULL OR typeof(id_expositor) = 'text') "
    "OR NOT (nome_expositor IS NULL OR typeof(nome_expositor) = 'text') "
    "OR NOT coalesce(typeof(valor_centavos) = 'integer' AND valor_centavos > 0, 0) "
    "OR NOT coalesce(typeof(criado_em) = 'integer', 0)";

const String v1ViolacoesOrcamentos =
    "SELECT count(*) FROM orcamentos WHERE "
    "NOT coalesce(typeof(edition_id) = 'text' "
    "AND instr(edition_id, char(0)) = 0 "
    "AND length(edition_id) BETWEEN 1 AND 64 "
    "AND edition_id NOT GLOB '*[^a-z0-9-]*' "
    "AND edition_id NOT GLOB '-*' "
    "AND edition_id NOT GLOB '*-' "
    "AND edition_id NOT GLOB '*--*', 0) "
    "OR NOT coalesce(typeof(valor_centavos) = 'integer' AND valor_centavos > 0, 0)";

/// `preferencias` continua só com texto no v1 (a tabela é a do v0).
const String v1ViolacoesPreferencias = v0ViolacoesPreferencias;

/// Todas as conferências de dados do v1, rotuladas.
const Map<String, String> v1DataChecks = {
  'favoritos': v1ViolacoesFavoritos,
  'visitas': v1ViolacoesVisitas,
  'gastos': v1ViolacoesGastos,
  'orcamentos': v1ViolacoesOrcamentos,
  'preferencias': v1ViolacoesPreferencias,
  'sqlite_sequence': violacoesSequencia,
};

/// Todas as pré-validações do v0, rotuladas.
const Map<String, String> v0DataChecks = {
  'favoritos': v0ViolacoesFavoritos,
  'visitas': v0ViolacoesVisitas,
  'gastos': v0ViolacoesGastos,
  'preferencias': v0ViolacoesPreferencias,
  'sqlite_sequence': violacoesSequencia,
};

// ==========================================================================
// Conferências da migração, dentro da transação (antes dos DROP)
// ==========================================================================

/// Linhas de `favoritos_v0` sem par idêntico (valor **e** tipo de
/// armazenamento) em `favoritos` da edição, e vice-versa. Parâmetros:
/// edição, edição.
const String v1DiffFavoritos =
    'SELECT (SELECT count(*) FROM ('
    'SELECT tipo, typeof(tipo), id, typeof(id), nome, typeof(nome), '
    'categoria, typeof(categoria), criado_em, typeof(criado_em) '
    'FROM favoritos_v0 EXCEPT '
    'SELECT tipo, typeof(tipo), id, typeof(id), nome, typeof(nome), '
    'categoria, typeof(categoria), criado_em, typeof(criado_em) '
    'FROM favoritos WHERE edition_id = ?)) '
    '+ (SELECT count(*) FROM ('
    'SELECT tipo, typeof(tipo), id, typeof(id), nome, typeof(nome), '
    'categoria, typeof(categoria), criado_em, typeof(criado_em) '
    'FROM favoritos WHERE edition_id = ? EXCEPT '
    'SELECT tipo, typeof(tipo), id, typeof(id), nome, typeof(nome), '
    'categoria, typeof(categoria), criado_em, typeof(criado_em) '
    'FROM favoritos_v0))';

/// Como [v1DiffFavoritos], para `visitas`. Parâmetros: edição, edição.
const String v1DiffVisitas =
    'SELECT (SELECT count(*) FROM ('
    'SELECT id_expositor, typeof(id_expositor), nome, typeof(nome), '
    'categoria, typeof(categoria), ordem, typeof(ordem), '
    'visitado, typeof(visitado) '
    'FROM visitas_v0 EXCEPT '
    'SELECT id_expositor, typeof(id_expositor), nome, typeof(nome), '
    'categoria, typeof(categoria), ordem, typeof(ordem), '
    'visitado, typeof(visitado) '
    'FROM visitas WHERE edition_id = ?)) '
    '+ (SELECT count(*) FROM ('
    'SELECT id_expositor, typeof(id_expositor), nome, typeof(nome), '
    'categoria, typeof(categoria), ordem, typeof(ordem), '
    'visitado, typeof(visitado) '
    'FROM visitas WHERE edition_id = ? EXCEPT '
    'SELECT id_expositor, typeof(id_expositor), nome, typeof(nome), '
    'categoria, typeof(categoria), ordem, typeof(ordem), '
    'visitado, typeof(visitado) '
    'FROM visitas_v0))';

/// Colunas v0 de `gastos`, com o tipo de armazenamento (antes e depois).
const String gastosV0Columns =
    'SELECT id, typeof(id) AS t_id, descricao, typeof(descricao) AS t_desc, '
    'id_expositor, typeof(id_expositor) AS t_ide, '
    'nome_expositor, typeof(nome_expositor) AS t_nome, '
    'valor_centavos, typeof(valor_centavos) AS t_valor, '
    'criado_em, typeof(criado_em) AS t_criado '
    'FROM gastos ORDER BY id';

/// Linhas de `gastos` fora da edição. Parâmetro: edição.
const String gastosForaDaEdicao =
    'SELECT count(*) FROM gastos WHERE edition_id IS NOT ?';

const String preferenciasRows =
    'SELECT chave, typeof(chave) AS t_chave, valor, typeof(valor) AS t_valor '
    'FROM preferencias ORDER BY chave';

const String sequenciaRows =
    'SELECT name, typeof(name) AS t_name, seq, typeof(seq) AS t_seq '
    'FROM sqlite_sequence ORDER BY name';

/// Contagem de linhas por tabela (nomes fixos; nada é interpolado).
const Map<String, String> countQueries = {
  'favoritos': 'SELECT count(*) FROM favoritos',
  'visitas': 'SELECT count(*) FROM visitas',
  'gastos': 'SELECT count(*) FROM gastos',
  'preferencias': 'SELECT count(*) FROM preferencias',
  'orcamentos': 'SELECT count(*) FROM orcamentos',
  'favoritos_v0': 'SELECT count(*) FROM favoritos_v0',
  'visitas_v0': 'SELECT count(*) FROM visitas_v0',
};

/// Restos da troca de tabelas: precisa ser 0 depois dos `DROP`.
const String restosV0 =
    "SELECT count(*) FROM sqlite_master "
    "WHERE name IN ('favoritos_v0', 'visitas_v0')";

const String orcamentosRows =
    'SELECT edition_id, valor_centavos, typeof(valor_centavos) AS t_valor '
    'FROM orcamentos ORDER BY edition_id';
