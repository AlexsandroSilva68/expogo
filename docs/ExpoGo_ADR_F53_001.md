# ADR-F53-001 — Edição, pacote de dados e identidade de lugar

- **Status:** aceito em 2026-10-20 (F5.3.1, só documentação; nada implementado)
- **Fase:** F5.3 (preparação local); F5.4 (origem remota, API, painel e
  sincronização)
- **Base de referência:** `main` @ `837986c`, base espacial da F5.1C.2:
  - `nos.csv` 36663124a98284ad736b2a6e865fe68c6251a0d73e258febc11968c91710c1bb
  - `arestas.csv` c58d92ef56caebc81af696a728a7af36bcf1bca478160939156f99e1950a2533
  - `arestas_geometria.csv` fd11dfa78ed8111790025d1dd28e43bddf9f13e4a05c014e2f856ffb73277061
  - `referencias_ponto.csv` 79e2cf7cca554c19a1295d3dae244ec662f51bfb3fdcaaebbdaa6a47d582da4d
  - planta oficial (fora do git) 29eaa2b9871f6e7e56bffa5edbb9a4351bf86052b310906d80c78e77ecc81e08

Documento de decisão para anexar ao `CLAUDE.md` (§0.3). Prepara o ExpoGo
para revisões e edições futuras da ABCasa sem perder a navegação offline
nem os dados do visitante.

---

## 1. Contexto

Hoje o ExpoGo carrega **uma única base**, embutida no APK:

- `NavigationSessionController.initialize()` calcula o fingerprint SHA-256
  dos 6 CSVs de `assets/base_espacial/`
  (`BaseEspacialLoader.computeAssetsFingerprint`) e o compara com
  `base_metadata.dataset_fingerprint`. Se diferir, valida
  (`BaseEspacialLoader.loadFromContents`) e importa
  (`BaseEspacialImporter.import`, numa única transação) em `expogo.db`.
- Os dados do visitante ficam em outro arquivo, `expogo_usuario.db`
  (`MinhaFeiraStore`):
  - `favoritos(tipo, id)`, `visitas(id_expositor)`, `gastos(id_expositor)`;
  - `preferencias(chave, valor)`, com `orcamento_centavos` e
    `orientacao_por_voz`;
  - **sem versão de esquema e sem noção de edição**.
- Há constantes da ABCasa no código: `MapFrame.abcasa` (2918 × 3040),
  `abcasaPlanAsset` (4 telas), `kStandSideUnverifiedNodeIds` e o texto
  "ABCasa" em `explore_map_screen.dart`.
- O nome `abcasa-2026` não está nos dados: os CSVs não marcam edição nem
  ano (o "2026" de `arestas.csv` é o id `E2026`). O ano vem da planta
  oficial (`PLANTA-ABCASA-2026.png`).

**Escopo confirmado:**

- **Dentro da F5.3:**
  - exclusivamente a ABCasa;
  - uma edição ativa por vez;
  - plantas e grafos previamente mapeados;
  - importação simples de CSV/XLSX, sem IA;
  - navegação offline preservada.
- **A base espacial técnica (os 6 CSVs) fica oculta do administrador.**
  Uma camada de importação administrativa simplificada virá depois.
- **Fora da F5.3:** painel web, API, PostgreSQL, sincronização e origem
  remota (F5.4); outros organizadores; geração de corredores, acessos ou
  rotas por planilha.

## 2. Termos

- **Edição:** uma realização da feira (ex.: ABCasa 2026). Identificada por
  `editionId`.
- **Revisão:** uma versão publicada dos dados de uma mesma edição (correção
  de cadastro, campanha geométrica). Identificada por `packageVersion`.
- **Pacote:** o conjunto completo de arquivos de uma revisão (D8).
- **Lugar:** expositor ou ponto de interesse (WC incluído) que o visitante
  pode guardar.

## 3. Decisões

### D1 — `editionId` inicial: `abcasa-2026`

O conteúdo hoje embutido no APK (os hashes do cabeçalho) passa a ser a
revisão 1 da edição `abcasa-2026`.

- Formato do `editionId`: `[a-z0-9]+(-[a-z0-9]+)*`, imutável depois de
  publicado.
- O identificador é **declarado** e ancorado nos hashes, não deduzido dos
  dados.

**Aceitação:**
- o manifesto declara `editionId = "abcasa-2026"` e `packageVersion = 1`;
- os hashes declarados para os 4 CSVs espaciais são os da F5.1C.2;
- depois do boot, `base_metadata` contém `edition_id = abcasa-2026` e
  `package_version = 1`.

### D2 — Identidade de lugar: `(editionId, tipo, idLocal)`

- `tipo` ∈ {`expositor`, `poi`}; o WC é `poi`, como hoje em
  `SavedPlaceKind`.
- `idLocal` é o id cadastral (`EXP094`, `POI002`, `WC001`).
- O `Place.id` das telas (`expositor:EXP094`) continua sem edição: a edição
  é implícita, porque só existe uma ativa.
- Todo dado persistido do visitante grava a edição:
  - **favoritos:** chave primária composta `(edition_id, tipo, id)`;
  - **visitas:** chave primária composta `(edition_id, id_expositor)`;
  - **gastos:** **mantêm** a chave atual
    `id INTEGER PRIMARY KEY AUTOINCREMENT` e ganham `edition_id NOT NULL`.
    A tabela não é reconstruída só para mudar a chave (§4);
  - **orçamento:** uma linha por edição, com chave `edition_id` (D6).
- Toda consulta e operação de gastos filtra pela edição ativa: listar,
  somar o total, inserir e apagar. Apagar por `id` também confere a edição.

**Aceitação:**
- o esquema v1 tem exatamente as chaves acima, e `gastos.id` continua
  `INTEGER PRIMARY KEY AUTOINCREMENT`;
- um teste mostra o mesmo `idLocal` guardado em duas edições como dois
  registros independentes (favorito e visita);
- gastos de duas edições:
  - a lista e o total de uma edição ignoram os da outra;
  - apagar um gasto pelo `id` com a outra edição ativa não apaga nada;
- as consultas do `MinhaFeiraStore` filtram pela edição ativa.

### D3 — IDs estáveis: nunca reutilizados para outra entidade na mesma edição

- Um `idLocal` que existiu numa revisão da edição só pode reaparecer
  designando a **mesma** entidade.
- Ids retirados ficam no manifesto (`idsRetirados`).
- **Retorno da mesma entidade:** um id retirado pode voltar numa revisão
  posterior só com confirmação explícita no manifesto
  (`idsReativados: [{id, justificativa}]`). Sem essa confirmação, o
  validador bloqueia.

**Aceitação:**
- o validador, com a revisão anterior, **reprova** um id retirado que
  reaparece sem confirmação e **aceita** com confirmação;
- quando o mesmo id muda de nome além da normalização (acento, caixa,
  espaços), o validador **avisa** e exige confirmação;
- há testes dos três casos.

### D4 — Revisões mantêm a edição e os dados do visitante

- Uma nova revisão aumenta `packageVersion` e mantém `editionId`.
- Aplicar uma revisão nunca altera `expogo_usuario.db`.
- Um favorito ou visita cujo lugar não existe mais aparece como
  "indisponível nesta edição"; nunca é apagado.
- **Gastos ligados a um expositor removido são preservados**, com a
  descrição, o nome copiado e o valor.

**Aceitação:**
- um teste aplica a revisão 2 sem um expositor que estava em favoritos,
  visitas e gastos:
  - os três registros continuam no banco;
  - favorito e visita aparecem como indisponíveis;
  - o gasto continua somando no total;
- os dados do visitante (contagem e conteúdo exportado) são idênticos antes
  e depois.

### D5 — Sem transferência automática de favoritos entre edições

Trocar de edição mostra os dados do visitante dessa edição, vazios na
primeira vez. Os dados da edição anterior ficam guardados, não são apagados
nem copiados.

**Aceitação:** teste com favoritos em `abcasa-2026`; ao ativar outra
edição, a lista está vazia; ao voltar para `abcasa-2026`, os favoritos
continuam lá.

### D6 — Orçamento por edição; orientação por voz global

- O orçamento sai de `preferencias['orcamento_centavos']` e passa a ser
  guardado por edição.
- `preferencias['orientacao_por_voz']` continua global.

**Aceitação:**
- depois da migração, o orçamento atual aparece em `abcasa-2026`;
- outra edição começa sem orçamento;
- a preferência de voz é a mesma em qualquer edição.

### D7 — Revisão ativa completa e ativação segura

**Revisão completa.** Uma revisão só é válida quando três componentes são
mutuamente compatíveis:

1. o banco espacial (`expogo.db`) importado daquela revisão;
2. o manifesto dela (`editionId`, `packageVersion`, hashes e tamanhos);
3. a planta declarada no manifesto (arquivo, dimensões e hash; ver D8 para
   o ambiente de desenvolvimento).

Uma transação SQLite protege **só o banco**. Sozinha, ela não garante a
recuperação do conjunto banco + manifesto + planta: essa compatibilidade é
conferida à parte.

**Seleção recuperável da revisão ativa** (a implementar):

- **Registro da revisão ativa:** `editionId`, `packageVersion`, fingerprint
  do dataset e hash da planta. É gravado em `expogo.db` **na mesma
  transação** da importação.
- **Conferência a cada boot:** antes de carregar o grafo, o app confere que
  o manifesto e a planta disponíveis correspondem a esse registro. Não
  basta saber que "a base já foi importada", como hoje: atualmente, um
  fingerprint igual pula toda validação, e a planta nunca é conferida.
- **Preparação não mexe no registro:** uma revisão em preparação não altera
  o registro até a ativação terminar. Um encerramento inesperado em
  qualquer ponto deixa o registro apontando para a última revisão ativada
  por completo.
- **Mesma versão, conteúdo diferente:** mesmo `editionId` e mesma
  `packageVersion` com conteúdo diferente (fingerprint ou hash da planta
  divergente) é **rejeitado**. Conteúdo novo exige `packageVersion` nova.

**Ativação:**

- Só em `initialize()`, **antes** de carregar o grafo, e nunca com rota
  calculada ou `CheckpointSession` em memória.
- **Motivo:** o `PlaceCatalog` lê o banco ao vivo, e uma troca no meio da
  viagem quebraria a rota em curso. Um pacote que chegue com uma rota
  ativa fica pendente.
- **Sequência:**
  1. conferir hash e tamanho de **todos** os componentes, inclusive a
     planta;
  2. validar com `loadFromContents` e com as regras do manifesto
     (`maxImageY`, dimensões, compatibilidade);
  3. importar numa transação, gravando o registro da revisão ativa nela.
- A ativação só acontece depois da validação integral. Uma falha antes do
  passo 3 não grava nada; uma falha no passo 3 desfaz a transação inteira.

**Revisão anterior (fallback):**

- A revisão anterior só é usada se **todos** os componentes dela estiverem
  disponíveis e compatíveis entre si.
- **Não se presume que os arquivos de um APK antigo continuam
  disponíveis.** Na F5.3, a origem é o APK, e a atualização dele substitui
  o manifesto e a planta anteriores. Depois de uma atualização, a revisão
  anterior **não** está completa: o banco antigo nunca é combinado com o
  manifesto ou a planta novos.
- Guardar revisões completas fora do APK, para um fallback real, é da F5.4,
  junto com o download de pacotes.
- **Sem revisão completa válida:** erro controlado no boot. O estado
  `error` do `NavigationSessionController` já existe. O grafo não é
  carregado, não há navegação, e o banco do visitante não é tocado.

**Aceitação** (cada caso com teste):

- **A. Falha depois de atualizar o APK:**
  - situação: o banco tem a revisão N, e o APK novo traz a N+1 inválida;
  - a N+1 não é ativada;
  - a N não está completa (o manifesto e a planta dela saíram com o APK
    antigo), então o resultado é erro controlado, sem grafo e sem
    navegação;
  - `expogo.db` e `expogo_usuario.db` ficam inalterados.
- **B. Primeira instalação com pacote inválido:** erro controlado; nenhuma
  linha nem registro de revisão ativa gravados no banco espacial; o banco
  do visitante é criado vazio ou fica intacto.
- **C. Falha entre preparação e ativação:**
  - situação: o processo é encerrado depois da validação, antes ou durante
    a transação;
  - no boot seguinte, o registro aponta para a revisão anterior, sem
    resíduo da preparação;
  - a partir daí valem as regras de fallback: usa a anterior se estiver
    completa; senão, erro controlado.
- **D. Revisão anterior indisponível:** o registro aponta para uma revisão
  cujo manifesto ou planta não estão disponíveis ou não batem. Resultado:
  erro controlado; o banco antigo nunca é usado com componentes de outra
  revisão.
- **E. Grafo e planta incompatíveis:**
  - planta com hash, tamanho ou dimensões diferentes do manifesto: erro
    controlado no boot, e a planta nunca é desenhada;
  - nós fora do quadro declarado (largura × altura), ou `maxImageY`
    declarado diferente do derivado: o pacote é reprovado na validação e
    na certificação (D8).
- **Mesma versão, conteúdo diferente:** mesmo `editionId` e
  `packageVersion` com conteúdo diferente é rejeitado.
- **Navegação ativa:** nada é aplicado, e o pacote fica pendente.

### D8 — Pacote oficial completo

**Caminhos:** os 6 CSVs ficam onde estão hoje (`assets/base_espacial/`),
com um `manifest.json` ao lado. A planta continua **fora do git** em
`assets/map/planta_abcasa_2026.png`; o manifesto registra o hash e as
dimensões dela.

**O manifesto** (`formatoPacote = 1`) contém:

- **identificação:** `editionId`, `packageVersion` (**inteiro crescente**),
  `publicadoEm` e nomes de exibição (evento, edição);
- **compatibilidade:** `schemaBase` (hoje 4) e `appMinimo` (versionCode);
- **arquivos:** para cada CSV, `caminho`, `bytes` e `sha256`;
- **planta:** `arquivo`, `largura` e `altura` (unidades da planta),
  `bytes` e `sha256`;
- **convenção espacial:**
  - `eixoY`: imagem, +y para baixo;
  - `unidade`: unidade da planta, não metro;
  - `transformacao`: `yApp = maxImageY - yCsv`;
  - `maxImageY` declarado, que precisa ser igual ao derivado dos nós;
- **`idsRetirados`** e **`idsReativados`** (D3);
- **`regrasLocais`:** dados hoje fixos no código, como os pontos com lado
  não confirmado (`kStandSideUnverifiedNodeIds`).

**Fingerprint:** o fingerprint do dataset, que decide reimportar o banco,
cobre o manifesto e os 6 CSVs. A planta não entra no banco; o hash dela
entra no registro da revisão ativa (D7).

**Certificação de pacote ou APK oficial** (validador de pacote e
`conferir_apk.py`):

- a planta é **obrigatória**;
- o arquivo precisa existir, e `bytes`, `sha256` e dimensões precisam ser
  iguais aos do manifesto (dimensões lidas do próprio arquivo de imagem);
- todos os nós precisam estar dentro do quadro declarado;
- qualquer inconsistência **reprova**: um pacote ou APK sem planta, ou com
  planta divergente, nunca é certificado.

**Ambiente de desenvolvimento** (app rodando com assets locais, sem
certificação):

- **Planta ausente:** permite só a visualização técnica do traçado. Esse
  comportamento **já existe**: o `ExpoMapView` desenha só o traçado quando
  a imagem não carrega.
- Isso **não certifica** o pacote, e um teste no aparelho com APK sem
  planta não vale como validação espacial oficial.
- **Planta presente mas incompatível nunca é sobreposta ao grafo**; o boot
  termina em erro controlado (D7, caso E).
- Hoje o app **não** confere a planta: a imagem é esticada ao quadro com
  `BoxFit.fill`. Essa conferência é **comportamento a implementar**.

**Aceitação:**
- cada caso abaixo é **reprovado**, com teste próprio:
  - arquivo faltando, ou arquivo a mais não listado;
  - `bytes` ou `sha256` divergente;
  - `maxImageY` declarado diferente do derivado;
  - dimensões ≤ 0;
  - `schemaBase` ou `appMinimo` incompatível;
  - na certificação: planta ausente, planta com dimensões da imagem
    diferentes das declaradas, ou nó fora do quadro;
- no app, uma planta presente com hash ou dimensões divergentes não é
  desenhada, e o boot termina em erro controlado (teste);
- no app em desenvolvimento, sem a planta, o mapa mostra o traçado como
  hoje (teste existente continua passando);
- `MapFrame` e a imagem da planta vêm do manifesto, sem `MapFrame.abcasa`
  nem `abcasaPlanAsset` nas telas;
- os testes do mapa passam com o mesmo quadro (2918 × 3040);
- `conferir_apk.py` confere os CSVs e a planta pelo manifesto.

### D9 — O importador só normaliza o cadastro e associa a nós existentes

O importador é uma ferramenta fora do app. Lê CSV/XLSX simples com um
**perfil de mapeamento da planilha da ABCasa** (outros formatos ficam para
depois) e produz `expositores.csv` no formato do ExpoGo, mais um relatório
de erros.

**Pode alterar:**
- `expositores.csv`, em todas as colunas;
- `referencias_ponto.csv`, só `id_expositor` e `rotulo_app`;
- `nos.csv`, **só** `id_expositor` e `rotulo` dos nós `APROXIMACAO` já
  existentes.

**Nunca altera:**
- ids, tipos e coordenadas de nós;
- qualquer linha de `arestas.csv` ou `arestas_geometria.csv`.

**Nunca cria** nós, corredores, acessos nem rotas.

**Regras:**

- Um expositor sem estande associável é **erro**: o app já reprova
  `expositoresSemNo`.
- Uma revisão que altere associações em `nos.csv` exige **validação
  espacial** antes de ser publicada: `conferir_apk.py` mais conferência no
  aparelho, como numa campanha.
- **Relatório:** linha, coluna, valor, regra, severidade (erro bloqueia;
  aviso não) e um resumo.

**Aceitação:**
- `arestas.csv` e `arestas_geometria.csv` byte a byte iguais;
- em `nos.csv`, só as colunas permitidas mudam (teste coluna a coluna);
- fixtures cobrindo:
  - CSV com `;` e com `,`;
  - XLSX;
  - cabeçalho fora da primeira linha;
  - código duplicado;
  - campo obrigatório vazio;
  - estande sem nó;
- reimportar a planilha da base atual reproduz exatamente o
  `expositores.csv` atual;
- o pacote resultante passa no validador do app (D8).

### D10 — F5.3 usa só pacotes locais controlados; F5.4 cuida da origem remota

- **F5.3:** a única origem em produção é o pacote embutido no APK,
  produzido e conferido pelas ferramentas do repositório.
- **F5.4:** origem autenticada, API, PostgreSQL, painel administrativo e
  sincronização. O contrato de D7 e D8 é o que a F5.4 vai usar.

**Aceitação:**
- nenhum código de rede na F5.3;
- a ativação (D7) recebe um provedor de pacote injetável, que é o ponto de
  extensão da F5.4, testado com um pacote em pasta temporária.

### Decisões complementares

- **Tabelas legadas do `CorridorSeeder`** (`expositores`, `categorias`,
  `expositor_categorias` em `expogo.db`): a remoção fica **adiada**.
- **Sem IA** nesta fase, nem na importação nem no app.
- **Favoritos, lista de visitas, gastos/orçamento e orientação por voz**
  foram implementados como **extensão aprovada** na M3 (segunda rodada,
  2026-10-01), fora do núcleo do MVP. O `CLAUDE.md` §4 e os requisitos
  registram isso como nota, mantendo o histórico do escopo original.

## 4. Migração não destrutiva de `expogo_usuario.db` (v0 → v1)

**Armadilha a cobrir com teste:** o banco atual tem `user_version = 0`. No
sqflite, abrir com `version: 1` um banco na versão 0 chama **`onCreate`**,
não `onUpgrade`, mesmo com as tabelas já existindo. O `onCreate` precisa
detectar o esquema legado (`sqlite_master`) e migrar, em vez de criar. O
comportamento exato deve ser confirmado por teste na primeira etapa da
implementação.

**Passos:**

1. **Cópia de segurança consistente**, antes de migrar:
   `expogo_usuario.v0.bak`, criada só se não existir e nunca sobrescrita.
   - **Consistente** quer dizer feita com o banco fechado e sem transação
     ou journal pendente (`-wal`/`-journal`). Se houver pendência, o banco
     é aberto só para concluí-la e fechado de novo antes da cópia.
   - Onde a versão do SQLite do aparelho suportar, pode-se usar
     `VACUUM INTO`. Ele não é o único caminho, porque o `minSdk 24` pode ter
     um SQLite anterior ao suporte.
   - A cópia é verificada com `PRAGMA integrity_check` e pela comparação dos
     valores com o original. Se a cópia falhar, a migração não começa.
2. **Uma única transação:**
   - `favoritos_v1(edition_id, tipo, id, nome, categoria, criado_em,
     PRIMARY KEY (edition_id, tipo, id))`, copiada com
     `edition_id = 'abcasa-2026'`;
   - `visitas_v1(edition_id, id_expositor, nome, categoria, ordem,
     visitado, PRIMARY KEY (edition_id, id_expositor))`, copiada;
   - **`gastos` não é reconstruída:**
     - `ALTER TABLE gastos ADD COLUMN edition_id TEXT NOT NULL DEFAULT
       'abcasa-2026'`;
     - a chave `id INTEGER PRIMARY KEY AUTOINCREMENT` continua a mesma;
     - continuam iguais os ids, `valor_centavos`, `descricao`,
       `id_expositor`, `nome_expositor` e `criado_em`;
     - a sequência do `AUTOINCREMENT` (`sqlite_sequence`) é mantida, então
       o próximo gasto recebe um id maior que todos os anteriores;
   - `orcamentos(edition_id PRIMARY KEY, valor_centavos)`, a partir de
     `preferencias['orcamento_centavos']`, se existir;
   - **conferência:** todos os valores de favoritos e visitas copiados são
     comparados com os originais; depois, `DROP` das tabelas antigas e
     `RENAME` das novas;
   - `PRAGMA user_version = 1`.
3. **Falha:** rollback completo. O store entra no estado de falha que já
   existe (`MinhaFeiraUnavailableException`); nada é apagado, e a cópia de
   segurança fica.
4. **Instalação nova:** cria a v1 diretamente.
5. **Reabertura:** com `user_version = 1`, não faz nada (idempotente).

**Testes**, a partir de um banco no esquema atual com dados de exemplo:

- **comparação de todos os valores** de cada registro antes e depois (não só
  contagens):
  - favoritos, visitas e gastos, coluna a coluna, incluindo `gastos.id`,
    `valor_centavos`, `descricao` e `criado_em`;
  - `edition_id = abcasa-2026` em todos os registros;
- o orçamento migrado para `orcamentos`;
- a voz continua global;
- `sqlite_sequence` preservada: um gasto inserido depois da migração recebe
  um id maior que o maior anterior;
- uma falha injetada deixa o banco original intacto;
- a segunda abertura não altera nada;
- a cópia de segurança existe, passa no `integrity_check`, tem os mesmos
  valores do original e não é sobrescrita.

## 5. Ordem de implementação da F5.3

Cada etapa é pequena e mantém os testes verdes (929 Flutter na `main`
`837986c`), `flutter analyze` limpo e os hashes espaciais da F5.1C.2.

1. **F5.3.1** — este ADR, mais as notas no `CLAUDE.md` e nos requisitos.
2. **Banco do visitante v1** (§4, D2, D6). É a etapa de maior risco, por
   isso vem cedo e isolada.
3. **Manifesto da revisão 1 de `abcasa-2026`** (D1, D8): o fingerprint
   passa a cobrir o manifesto, e `base_metadata` grava a edição e a versão.
4. **Planta e regras locais vindas do manifesto** (D8).
5. **`MinhaFeiraStore` filtrando pela edição ativa, mais o aviso
   "indisponível nesta edição"** (D4, D5).
6. **Ativação segura com provedor de pacote injetável** (D7, D10).
7. **Ferramenta de montagem e validação de pacote**, com `conferir_apk`
   lendo o manifesto (D3, D8).
8. **Importador da planilha da ABCasa** (D9).

## 6. Consequências

- **Positivas:**
  - os dados do visitante deixam de ser ambíguos entre edições;
  - o app deixa de ter constantes da ABCasa no código;
  - a proveniência passa a ser por pacote;
  - a F5.4 só troca a origem do pacote.
- **Custos:**
  - a migração do banco do visitante (o único passo sem volta, exceto pela
    cópia de segurança);
  - uma reimportação no primeiro boot, porque o fingerprint muda;
  - ajustes nas ferramentas de proveniência.
- **Inalterados:** grafo, A*, checkpoints, esquema de `expogo.db`
  (`schemaBase` 4), regras do `CLAUDE.md` §7.

## 7. Alternativas descartadas

- **Hierarquia organizador/evento/edição/estande no app:** sem uso na F5.3.
- **Edição dentro do `Place.id`** (`abcasa-2026:expositor:EXP094`): muda
  todas as telas sem ganho, já que só há uma edição ativa.
- **Aplicar o pacote em segundo plano:** quebraria uma rota em curso (D7).
- **Recriar `expogo_usuario.db` na migração:** perderia os dados do
  visitante.
- **Gerar grafo, corredores ou rotas por planilha:** contraria o
  `CLAUDE.md` §7.2 (não reconstruir a malha).
- **Mover os CSVs para `assets/pacotes/`:** mudaria caminhos, testes e
  proveniência sem necessidade nesta fase.
- **Versionar a planta no git:** a planta oficial continua cópia local; só
  o hash dela é registrado.

## 8. Adendo — contrato v1 do banco do visitante (2026-11-02)

Este adendo registra como a §4 foi implementada na F5.3.2C (Blocos A e B,
migrador **isolado**, ainda não ligado ao app). O texto da §4 fica como
registro da decisão original; onde houver diferença, vale este adendo.

**Mudanças em relação à §4:**

- **Padrão de `gastos.edition_id`:** `DEFAULT ''` (sentinela inválida) em
  vez de `DEFAULT 'abcasa-2026'`. Um `INSERT` sem edição é recusado; a
  migração grava a edição com `UPDATE` e confere o número de linhas.
- **Validação no banco:** `CHECK` com `coalesce(…, 0)` nas tabelas novas e
  dois gatilhos `AFTER` (`gastos_valida_insert`, `gastos_valida_update`)
  com `RAISE(ABORT)`. A regra de edição recusa NUL embutido
  (`instr(x, char(0)) = 0`). Confirmado pelas sondas N16 e H8.
- **Troca de tabelas:** as antigas são renomeadas para `*_v0`, as novas são
  criadas com o nome final, e os `DROP` vêm depois das conferências (em vez
  de `*_v1` + `RENAME`). O banco novo executa a mesma sequência de DDL.
- **Transação:** a do próprio sqflite (`BEGIN EXCLUSIVE` em volta do
  callback de versão). `onDowngrade` e `onUpgrade` lançam erro; um
  `user_version` maior que 1 nunca é rebaixado.
- **Validação final:** depois dos `DROP`, ainda dentro da transação, com a
  especificação v1 completa do classificador (objetos, SQL por tokens,
  colunas, índices, gatilhos, sequência e dados).
- **Cópia de segurança:** a do pipeline B2, com selo; o hash do S0 é
  recalculado dentro da transação e comparado com o selo.
- **Orçamento:** interpretado pelo `int.tryParse` do v0, o valor que o
  visitante via. Zero, negativo ou não interpretável não geram linha; o
  texto original fica em `preferencias`.
- **Pré-validação:** qualquer dado fora do contrato recusa a migração
  inteira, sem alterar nada.
- **Edição:** uma única definição (`FairEdition.currentId`); o SQL recebe a
  edição por parâmetro.
- **Marcador `expogo_preparacao/instalacao.json`:** só evidência. Gravação
  por arquivo temporário, `rename` e releitura; sem garantia de durabilidade
  do diretório após queda de energia. **Decisão de 2026-11-02:** marcador
  inválido ou estado irrecuperável **bloqueia** o Minha Feira, preservando
  dados e evidência; não há reconstituição automática a partir de um
  marcador inválido, nem abertura do v0 em modo de leitura.

**Pendente de aprovação:** a política de tentativas entre inicializações
(`V1AttemptPolicy`, proposta: transitória sempre tenta; interrupção tenta
até a terceira seguida e depois só por ação explícita; estrutural não repete
com o mesmo migrador).

**Pendente de implementação:** integração ao `MinhaFeiraStore` com
coordenação única de abertura (Bloco C) e validação no Android (Bloco D),
incluindo a política do `-journal` persistente (`journal_mode = persist`)
diante do pré-cheque do backup.

## 9. Adendo — Bloco C, política de tentativas e journal PERSIST (2026-11-03)

- **Política de tentativas aprovada:** uma tentativa automática por
  inicialização; falha transitória repete no boot seguinte; três
  interrupções seguidas exigem ação manual; falha estrutural não repete com
  o mesmo migrador. O contador de interrupções é persistente (marcador) e
  só zera quando uma tentativa registra resultado ou conclui. A ação manual
  não ignora verificações, não sobrescreve marcador inválido e não descarta
  dados.
- **Store por edição:** `MinhaFeiraStore.v1` recebe a edição
  explicitamente; leituras e gravações filtram por ela; o orçamento fica em
  `orcamentos`; a voz continua global. O construtor legado continua sendo o
  fluxo operacional, sem mudança de SQL.
- **Coordenador único** (`UserDatabaseCoordinator`): uma preparação por
  processo (`Future` compartilhado), conexão de uso aberta só depois de
  `V1Ready`, um consumidor por vez.
- **Ativação desligada:** nada no app cria o coordenador nem o store v1; um
  teste garante isso.
- **Journal PERSIST:** a existência do `-journal` não é mais tratada como
  pendência. O backup só o recusa se o cabeçalho (28 bytes) não estiver
  zerado. Nenhum journal é apagado e a origem nunca é escrita. A
  confirmação no Android (leitura somente leitura com journal persistido,
  destino do backup criado pelo `SQLiteDatabase`, API 24) é do Bloco D.

## 10. Adendo — journal e recuperação transacional (2026-11-03)

- O `-journal` é classificado pelas regras do SQLite: com o magic zerado é
  `residual` (sem pendência); com o magic presente é `ativo` (interrupção
  durante a escrita); qualquer outro conteúdo é `invalido`. Isto substitui a
  regra de 28 bytes zerados do §9.
- Com journal `ativo`, a preparação executa a **recuperação transacional**
  do próprio SQLite antes de qualquer leitura, backup ou migração. Primeiro
  grava a evidência (hashes e cópia só do journal). Depois abre uma conexão
  com escrita que só lê (`integrity_check`, `user_version`). Por fim confere
  o journal e a integridade. Journal `invalido` bloqueia sem tocar em nada.
- Recuperação transacional não é restauração do backup (P8), que segue
  manual e fora desta etapa.
- Validado no Android 15 (SQLite 3.44.5) com encerramento real do processo
  de sondas em 5 pontos. A API 24 continua sem validação.
- Divergência registrada: no Android, um `BEGIN` do usuário dentro do
  callback de versão é aceito e deixa o banco bloqueado. Por isso o
  migrador nunca executa `BEGIN`/`COMMIT` manual.

## 11. Adendo — Fase 1 do pacote: manifesto da revisão 1 (2026-11-03, sem commit)

Implementa o passo 3 da §5, **só o contrato**: o manifesto
(`assets/base_espacial/manifest.json`), o modelo e o validador
(`lib/data/package/package_manifest.dart`) e o gerador
(`tool/package/gerar_manifesto.py`). O app ainda não lê o manifesto. O
boot, o fingerprint do dataset (só os 6 CSVs), `base_metadata`,
`MapFrame.abcasa`, `kStandSideUnverifiedNodeIds` e
`FairEdition.currentId` ficam como estavam (passos 4 em diante).

**Estrutura (D8):**
- `formatoPacote`, `editionId`, `packageVersion`, `publicadoEm`;
- `nomes.{evento, edicao}`;
- `compatibilidade.{schemaBase, appMinimo}`;
- `arquivos[]` (`caminho`, `bytes`, `sha256`), os 6 CSVs em ordem de
  caminho;
- `planta.{arquivo, largura, altura, bytes, sha256}`;
- `convencaoEspacial.{eixoY, unidade, transformacao, maxImageY}`;
- `idsRetirados[]`, `idsReativados[{id, justificativa}]`;
- `regrasLocais.pontosLadoNaoConfirmado[]`.

**Valores da revisão 1:**
- derivados dos arquivos:
  - os 4 CSVs espaciais e a planta com os hashes do cabeçalho deste ADR;
  - `expositores.csv` `265a3f88…1b6ef8` e `pois.csv` `e7a37c73…423da1`;
  - planta 2918 × 3040, lida do `IHDR`;
  - `maxImageY` 2795;
- lidos do código: `schemaBase` 4 e `appMinimo` 1 (o `versionCode`);
- listas de ids vazias;
- 5 pontos de lado não confirmado.

**Escolhas provisórias, que pedem confirmação antes de o contrato ficar
definitivo:**
1. **`publicadoEm` = `2026-10-20`**, a data da certificação do APK
   integrado da F5.1C.2. Formato `AAAA-MM-DD`, sem hora.
2. **`nomes`** = "ABCasa Fair" / "ABCasa 2026".
3. **Valores fixos da convenção:** `eixoY` = `imagem_y_para_baixo`,
   `unidade` = `unidade_da_planta`, `transformacao` =
   `yApp = maxImageY - yCsv`.
4. **`idsRetirados`:** lista de `idLocal` de lugares
   (`^(EXP|POI|WC)[0-9]+$`), sem o `tipo` (o prefixo já o identifica).
   Um id em `idsReativados` precisa estar em `idsRetirados`. A
   verificação reprova um retirado presente no catálogo sem confirmação e
   um reativado ausente dele. A comparação com a revisão anterior (D3, com
   o aviso de mudança de nome) fica para a ferramenta de pacote.
5. **`regrasLocais`:** só `pontosLadoNaoConfirmado`, com ids `P|PA…` que
   precisam ser pontos de aproximação da base.
6. **`appMinimo` = `versionCode` atual (1):** um APK anterior a este não
   lê manifesto.

**Risco de fim de linha:** o repositório não tem `.gitattributes`, e o
`core.autocrlf` desta máquina é `true`. Os CSVs estão em LF no Git e em
CRLF no disco. Os hashes deste ADR e do manifesto são dos arquivos com
CRLF, que são os que entram no APK compilado aqui. Num checkout com outra
configuração, os bytes mudariam e o pacote deixaria de conferir. O
`manifest.json` foi gerado em LF. Uma decisão sobre o fim de linha dos
arquivos do pacote (por exemplo, `.gitattributes` explícito) é necessária
antes de o fingerprint passar a cobrir o manifesto.

## 12. Adendo — decisões da Fase 1 e fim de linha do pacote (2026-11-04)

Fecha as escolhas provisórias do §11 e o risco de fim de linha. Com isso,
a **Fase 1 está concluída**: o contrato do manifesto e a revisão 1.

**Decisões aprovadas (contrato do manifesto):**
- **Valores:**
  - `editionId` = `abcasa-2026`, `packageVersion` = 1, `schemaBase` = 4;
  - `appMinimo` = 1, interpretado como o **`versionCode` mínimo** do app;
  - `nomes` = "ABCasa Fair" / "ABCasa 2026".
- **`publicadoEm` = `2026-10-20`:** é a **data de referência da
  certificação do pacote** (o APK integrado da F5.1C.2), não
  necessariamente a data de publicação na retaguarda.
- **Convenção espacial:** `eixoY` = `imagem_y_para_baixo`, `unidade` =
  `unidade_da_planta`, `transformacao` = `yApp = maxImageY - yCsv`,
  `maxImageY` = 2795.
- **`regrasLocais.pontosLadoNaoConfirmado`:** os 5 pontos de hoje.
- **`idsRetirados` e `idsReativados`:**
  - listas simples de ids com prefixo tipado (`EXP…`, `POI…`, `WC…`), cada
    uma sem repetição;
  - uma reativação corresponde a uma retirada **anterior**, não
    necessariamente na mesma revisão. No manifesto de uma revisão, isso
    vale como: o id reativado consta em `idsRetirados`, que é cumulativo;
  - na revisão 1, ambas vazias;
  - a verificação histórica entre revisões (D3) fica para a Fase 5.

**Fim de linha (opção B: CRLF canônico):**
- **CRLF para os CSVs:**
  - os 6 CSVs do pacote são distribuídos em **CRLF**, os bytes
    certificados. Os hashes do cabeçalho deste ADR e do manifesto são os
    desses arquivos e **não mudam**;
  - o CRLF é uma dependência histórica de `tool/geometry_campaign`, que
    exige CRLF (`_check_crlf`), grava em CRLF e encadeia hashes CRLF nos
    lotes `lote_f51a` … `lote_f51c2`, também conferidos por
    `conferir_apk.py`;
  - numa cópia só em LF, a suíte de campanha falhou (5 falhas e 21 erros
    em 282 testes); em CRLF, passa.
- **Regras de portabilidade** (`.gitattributes`, só para o pacote; nenhuma
  configuração global muda):
  - os 6 CSVs de `assets/base_espacial/`: `text eol=crlf`;
  - `assets/base_espacial/manifest.json`: `text eol=lf`;
  - `assets/map/*.png`: `-text` (binário; a planta continua fora do git).
- **Como o Git trata os arquivos:** internamente, o Git guarda os CSVs em
  LF. Com as regras, o checkout escreve CRLF em qualquer valor de
  `core.autocrlf`. Nenhuma renormalização foi feita, e o índice não mudou.
- **Conferência em clones isolados**, com `core.autocrlf` em `false`,
  `true` e `input`: os 6 CSVs saem com os hashes certificados, o
  manifesto sai com `de4d96fc…1361e00` e o `git status` fica limpo nos
  três.
- **Fingerprint e boot:** inalterados. Os bytes que o app lê e empacota são
  os mesmos de antes, então não há reimportação do `expogo.db`.
- **Migração futura para LF:** se for desejada, é uma tarefa própria. Ela
  exige adaptar a ferramenta de campanha, os lotes históricos (com um
  registro de equivalência entre CRLF e LF) e o `conferir_apk.py`.

## 13. Adendo — Fase 5: montagem e certificação de pacotes (2026-11-04)

**Ferramenta:** `tool/package/montar_pacote.py`. O contrato completo está no
cabeçalho do arquivo.

**Entrada:**
- os 6 CSVs, em CRLF (um arquivo em LF é recusado, nunca convertido);
- a planta PNG, obrigatória;
- as declarações (edição, versão, data, nomes);
- `--regras`, ou as regras herdadas da `--anterior`;
- opcionalmente: `--historico` (`idsRetirados`/`idsReativados`), `--anterior`
  (o pacote da revisão anterior) e `--confirmar-renome ID`.

**Saída:** a estrutura dos assets do app
(`assets/base_espacial/{6 CSVs, manifest.json}`, `assets/map/<planta>`), a
mesma que `FilePackageSource` e `PackageStore.prepare` leem.
- Os arquivos são copiados byte a byte.
- O manifesto é o do gerador (`gerar_manifesto.construir_manifesto`).
- A saída é determinística, e só aparece se a certificação passar.

**Certificação** (`--certificar DIR`; roda sempre na montagem). Reprova:
- arquivo ausente ou a mais;
- hash ou tamanho divergente;
- CSV fora de CRLF;
- planta inválida ou com dimensões diferentes;
- `maxImageY` divergente;
- nó fora do quadro;
- id duplicado;
- aresta, geometria, referência ou expositor ligados a nó inexistente;
- id retirado reutilizado sem reativação;
- reativação incoerente;
- esquema ou `appMinimo` incompatível com o app.

A conferência definitiva no app continua sendo a do `PackageStore.prepare`.

**Comparação com a revisão anterior (D3, com `--anterior`):**
- a mesma edição, com `packageVersion` maior;
- um id de lugar que sumiu precisa estar em `idsRetirados`;
- o histórico é cumulativo: os retirados antes continuam listados;
- a reativação exige retirada anterior, justificativa e presença no
  catálogo;
- uma mudança de nome além de acento, caixa e espaços exige
  `--confirmar-renome`.

A revisão 1 não tem anterior: sem `--anterior`, o histórico precisa ser
vazio.

**Referência:** a revisão 1 montada pela ferramenta a partir dos assets
reproduz o `manifest.json` certificado byte a byte.

**`conferir_apk.py`:**
- confere também o pacote: o manifesto do APK precisa ser igual ao da
  working tree, e os 6 CSVs e a planta precisam bater com ele;
- APK sem manifesto (anterior à Fase 1, como os das campanhas): só o lote,
  com aviso;
- `--pacote` exige o manifesto;
- `--sem-lote` confere só o pacote.

Os lotes históricos não mudaram.

## 14. Adendo — Fase 6: exportação do pacote pela retaguarda (2026-11-04)

**Origem preservada, não reconstruída.** A cópia do grafo (`GraphCopy`)
guarda só o necessário para visualizar e alinhar. Ela descarta as colunas
`rua`, `avenida`, `id_expositor`, `lado`, `modelo_wc` e `zona`, além de
`pois.csv`, `referencias_ponto.csv` e o manifesto. Por isso ela não serve de
fonte para a exportação.

Cada revisão passa a ter um **pacote de origem** (`package_sources`): o
pacote certificado completo (manifesto, 6 CSVs e planta), guardado byte a
byte no armazenamento endereçado pelo conteúdo, que é o mesmo das plantas.
- **Registro:** `python -m app.cli package-source`. Exige certificação da
  Fase 5, a mesma edição da revisão e um `packageVersion` que não seja
  posterior ao dela.
- **Cópia do grafo:** o registro regrava a cópia do grafo com os mesmos
  arquivos, de modo que as duas não divergem. A exportação bloqueia se elas
  divergirem.
- **Duplicação:** a revisão duplicada herda a origem.

**Exportação** (`app/package_export.py`, botão "Exportar e certificar" na
página Pacote da revisão, ou `package-export`):
1. Parte dos arquivos de origem.
2. Aplica o cadastro de expositores do painel, que é a única alteração
   autorizada nesta fase: `nome` e `categoria`, casados por `external_code`
   = `id_expositor`. Só as linhas alteradas são reescritas.
3. Monta e certifica com `montar_pacote.py`.
4. Guarda o resultado em `package_exports`.

**Regras de id:**
- um expositor sem estande é incompleto: não exige código e não é
  exportado;
- com estande, um código ausente, repetido, retirado ou fora da base
  espacial bloqueia a exportação. O painel nunca cria nós.
- uma categoria vazia no painel não apaga a da origem.

**Versão:**
- **Mesmo `packageVersion` da origem:** só sem alterações, e o resultado é a
  própria origem. A revisão 1 de `abcasa-2026` sai byte a byte igual ao
  pacote embutido.
- **Com alterações:** a revisão precisa de uma versão maior. A ferramenta
  aplica D3 contra a origem, com o histórico de ids acumulado, e o renome
  feito no painel conta como confirmado.
- **Edição duplicada** (outro `editionId`): é exportada como edição nova,
  sem histórico.

A criação de revisões novas na mesma edição fica para a publicação.

## 15. Adendo — Fase 7: criação e publicação de revisões (2026-11-04)

**Estados da revisão:** em preparação (`rascunho`), publicada e
substituída. Por edição há no máximo uma publicada e uma em preparação,
garantidas também por índices únicos parciais (`uq_revisao_publicada` e
`uq_revisao_em_preparacao`, migração 0015). A edição passa a publicada
**pela publicação de uma revisão**: a troca manual de estado não publica
mais.

Uma revisão é editável quando está em preparação e a edição não está
arquivada. A revisão publicada e as substituídas são somente leitura.

**Criação** (botão "Criar a revisão N+1" na edição):
- parte sempre da revisão publicada e só existe se não houver outra em
  preparação;
- recebe `packageVersion` = maior + 1 e uma cópia dos dados da publicada;
- sua origem espacial é o **pacote publicado** da anterior, de onde vêm a
  base e o histórico de ids;
- uma origem espacial nova pode ser registrada sobre ela (`package-source`).

**Comparação D3:** a exportação compara com o pacote publicado da revisão
de onde a atual veio. O histórico acumulado vem desse pacote, somado às
mudanças registradas na revisão (`revision_id_changes`):
- **retirar** um id exige que ele exista na anterior e já não esteja na base
  desta revisão. O painel não remove nós: todo nó de aproximação tem
  `id_expositor`, e desfazer essa associação exige validação espacial (D9);
- **reativar** exige uma retirada publicada antes, uma justificativa e a
  presença do id na base.

Sem o registro, a ferramenta reprova: um id que some ou volta nunca passa em
silêncio.

**Publicação** (página Pacote da revisão). Exige:
- a revisão em preparação;
- nenhuma pendência;
- a exportação certificada **mais recente**.

No momento da publicação, o pacote é montado e certificado de novo, com
`publicadoEm` desse dia, e precisa ser igual ao exportado: os arquivos byte
a byte e o manifesto igual, salvo `publicadoEm`. Uma alteração feita depois
da exportação (cadastro, histórico ou origem) bloqueia a publicação até uma
nova exportação.

O pacote publicado fica guardado (`package_exports.published_at`). A
anterior passa a substituída na mesma transação, com a edição travada
(`FOR NO KEY UPDATE`): publicações e criações da mesma edição são
serializadas, e uma falha desfaz tudo.

A revisão 1 que é o próprio pacote de origem mantém o `publicadoEm` dela,
porque o pacote já está no APK.

**Consulta pública** (somente leitura, sem autenticação):
- `GET /api/v1/edicoes/{editionId}/publicada`: versão, hash, data e
  inventário com URLs;
- `GET /api/v1/edicoes/{editionId}/publicada/manifest.json`;
- `GET /api/v1/pacotes/{packageHash}/{caminho}`: arquivo endereçado pelo
  hash, imutável. Serve pacotes publicados, inclusive substituídos, para um
  download em andamento terminar.

Revisões em preparação, pacotes só exportados e edições arquivadas
respondem 404.

**`GENERAL_BLOCKER`:** removido. As pendências de publicação são as da
revisão: integridade do painel, rotas, existência do pacote e a
conferência do pacote na publicação.

## 16. Adendo — Fase 8: sincronização app ↔ retaguarda (2026-11-04)

**Quando:** a consulta roda depois de o boot ficar pronto, em segundo plano
(`NavigationSessionController._startUpdateCheck`). Não bloqueia a
navegação. O endereço vem do build (`--dart-define=EXPOGO_SYNC_URL=…`);
sem ele, a sincronização fica desligada e o app usa só a revisão local.

**Cliente** (`lib/data/sync/package_server_client.dart`, `dart:io`, sem
dependência nova):
- HTTPS em release; HTTP só para `localhost`, `127.0.0.1` ou `10.0.2.2`
  em desenvolvimento;
- prazo em cada etapa da requisição;
- redirecionamento recusado;
- URLs sempre montadas pelo app (as do índice são ignoradas);
- caminhos restritos ao contrato do pacote;
- leitura com limite de tamanho;
- cada arquivo conferido por tamanho e SHA-256.

O manifesto é conferido pelo próprio `packageHash`, e os demais arquivos
pelo manifesto. O índice só decide se vale baixar.

**Regras de decisão** (`lib/data/sync/package_updater.dart`), contra a
revisão ativa:

| Situação | Comportamento |
|---|---|
| Mesmo pacote | nada |
| Já pendente | nada |
| Outra edição | nada |
| Versão menor | nada (sem rebaixar) |
| Mesma versão, outro hash | recusado |
| Pacote já guardado e não pendente (recusado antes) | não é tentado de novo |
| Versão maior | baixa para `<armazém>/baixando/` e entrega ao `PackageStore.prepare` |

Falha de rede ou de conteúdo mantém a revisão local. A pasta de download é
sempre removida, e nada fica pendente pela metade.

**Ativação:** a mesma da Fase 4. A sincronização só prepara; o pacote é
ativado no próximo boot seguro, sem rota nem sessão em memória. Não há
reinício automático. A aba Mais mostra o estado discretamente: verificando,
preparando, pronta para a próxima abertura, aplicada, atualizada, sem
conexão ou falha mantendo os dados atuais.

**Android:** a permissão `INTERNET` passa a ser declarada no manifesto
principal; antes, existia só no de debug.
