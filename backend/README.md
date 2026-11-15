# ExpoGo — Painel administrativo (F5.4)

Painel web para gerir as **edições** da feira. FastAPI, páginas HTML
(Jinja2) e PostgreSQL, conforme o `CLAUDE.md` (§5, §6 e §19) e o
ADR-F53-001.

O painel é **fonte de dados**: não calcula rotas e não participa da
navegação, que continua local no app. Nesta etapa ele não lê nem altera os
dados do app (CSVs, grafo, checkpoints e coordenadas).

## O que existe nesta etapa

- **Autenticação de administrador:**
  - senha guardada com Argon2id;
  - sessão em cookie assinado (HttpOnly, SameSite=Lax e, por padrão, só
    HTTPS);
  - CSRF em todos os formulários;
  - sessão renovada no login.
- **Gestão de edições:**
  - criar, renomear e duplicar;
  - mudar o estado: rascunho → em teste → publicada → arquivada;
  - nunca se apaga uma edição: ela é arquivada.
- **Publicação bloqueada:** fica bloqueada, com o motivo explicado, até as
  edições terem planta, estandes, expositores e grafo validados.
- **Plantas por revisão:**
  - envio de PNG ou JPEG (até 30 MB);
  - dimensões lidas do arquivo; hash SHA-256 e tamanho registrados;
  - renomear, e remover se nenhum estande a usa.
- **Estandes por revisão:**
  - identificação oficial única na revisão (ex.: `A-12`), descrição
    opcional e associação a uma planta da **mesma** revisão;
  - cadastrar, editar e remover.
- **Expositores por revisão:**
  - nome, categoria opcional e código opcional da planilha, único na
    revisão;
  - vínculo com um ou mais estandes da **mesma** revisão, informados pela
    identificação ("A-12, B-07"); um estande pode ter mais de um expositor;
  - cadastrar, editar, remover e pesquisar por nome, categoria, código ou
    estande, sem diferenciar maiúsculas nem acentos.
  - Um estande com expositor vinculado não pode ser removido.
- **Edição só em rascunho:** só revisões em rascunho, de edições em rascunho
  ou em teste, aceitam alterações; edições arquivadas ficam somente leitura.
- **Limite de tentativas de login:** 5 falhas por e-mail ou 20 por IP em 15
  minutos.

## Organização do painel (modernização, 2026-11-15)

**Menu fixo, igual em todas as páginas**, com a conta e "Sair" no rodapé:

| Área | O que reúne |
|---|---|
| **Edições** | Só escolher (ou criar) a feira em trabalho: escolher abre o Dashboard dela. |
| **Dashboard** | Métricas e gráficos da feira em trabalho: visitantes no app (rotas, navegações, chegadas, taxa de conclusão, favoritos, visitas), funil da navegação, empresas mais procuradas, gráficos diários (com tabela), expositores e acessos, feed e preparação. |
| **Configurar feira** | **Visão geral** (estado, pendências, nome, datas, estado e edição padrão), **Preparar** (planta, grafo, alinhamento, rotas, estandes, posições, sugestões), **Publicar** (pacote, certificação e publicação da revisão em preparação) e **Histórico** (revisões, diferenças, restauração, nova edição, operações). |
| **Expositores** | Na feira em trabalho: **Cadastros** (lista, cadastro manual e importação), **Gerenciar** (estandes, associação expositor↔estande, posições e chegadas, sugestões, pendências) e **Convites** (responsáveis, convites por e-mail, validade, equipe e suspensão). |
| **Moderação do feed** | Global, com filtros por edição, empresa, situação e moderação. |

**Edição em trabalho:** fica no seletor da barra superior, junto com a
situação (no ar: revisão N · em preparação: revisão M · padrão do app). É só
contexto de navegação, guardado na sessão:
- abrir uma página de outra edição a torna a edição em trabalho;
- `/admin/dashboard` (ou `/admin/indicadores`), `/admin/configurar` e
  `/admin/expositores` abrem a edição em trabalho (ou a padrão, ou a mais
  recente);
- toda rota continua recebendo e conferindo o `edition_id` da URL.

**Progresso da edição:** são 6 etapas verificáveis: planta, cópia do grafo,
alinhamento, estandes e expositores, posições e chegadas, e **publicação**.
Esta última só conta concluída com a revisão mais recente publicada.

**Menu leve:** desenhar o menu não calcula mais grafo, rotas nem alinhamento.
Os alertas aparecem na página Preparar edição.

**Telas pequenas (até 860 px):** o menu é recolhível, abre por cima do
conteúdo e fecha com Esc ou com um toque fora dele. Fechado, ele sai também
do alcance do teclado. Há link para pular ao conteúdo e foco visível.

**CSS:** o painel carrega só o `admin.css`. As regras compartilhadas com o
Portal dos Expositores saíram do `portal.css` para o `admin.css`. O portal
continua carregando os dois arquivos, sem mudança visual.

## Modelo de versionamento

```
Edição (editions)             slug imutável = editionId do app (ex.: abcasa-2026)
 └── Revisão (edition_revisions)   package_version 1, 2, 3...
      ├── plantas (floor_plans)    imagem no armazenamento, pelo SHA-256
      ├── estandes (stands)        identificação única na revisão
      ├── expositores (exhibitors) ↔ estandes (exhibitor_stands)
      └── [futuro] grafo
```

- **Cada edição tem dados independentes.** Os dados espaciais e cadastrais
  pertencerão à revisão.
- **Duplicar uma edição** cria uma edição nova com a revisão 1 apontando
  para a revisão de origem (`source_revision_id`) e **copia** as plantas,
  os estandes e os expositores dela como linhas novas, com os vínculos
  apontando para os estandes copiados. As imagens são compartilhadas pelo
  hash: são imutáveis, e os bytes não são copiados. A edição de origem
  nunca é alterada.
- **Publicar** será: validar a revisão, marcá-la como publicada e marcar a
  anterior como substituída.

## Importação de expositores por planilha (CSV ou XLSX)

Em **Expositores → Importar planilha**, só em revisões editáveis:

1. **Envio:**
   - CSV (`;`, `,` ou tabulação, em UTF-8 ou Windows-1252) ou XLSX (a
     primeira aba), até 5 MB e 5.000 linhas;
   - a primeira linha é o cabeçalho;
   - nada é gravado nos expositores: as linhas ficam numa importação
     pendente (`spreadsheet_imports`).
2. **Colunas:** o administrador escolhe a coluna do nome (obrigatória), da
   categoria, do **código oficial** e dos estandes. A sugestão automática
   vem pelos cabeçalhos.
3. **Prévia:** cada linha vira **novo**, **atualizar** (o código oficial já
   existe na revisão), **sem alteração** ou **erro**. Os erros incluem:
   - nome ausente;
   - código inválido ou repetido no arquivo;
   - estande inexistente na revisão.

   O relatório de erros sai em CSV, com fórmulas neutralizadas.
4. **Confirmação:** o plano é recalculado e só é gravado se **não houver
   nenhum erro**, numa única transação. Uma falha no meio desfaz tudo.

**Regras:**
- **Sem exclusão automática:** expositores fora da planilha são mantidos.
- **Coluna não mapeada numa atualização:** o valor atual é mantido.
- **Mesma validação do formulário:** toda linha passa por `ExhibitorInput`
  (`app/exhibitors.py`), e o expositor gravado fica com `source=planilha`.
- **Pendência de publicação:** expositores sem estande aparecem como
  pendência na edição.

## Importação de estandes por planilha (CSV ou XLSX)

Em **Estandes → Importar planilha**, com o mesmo fluxo, os mesmos limites e
as mesmas garantias da importação de expositores (envio, colunas, prévia,
confirmação tudo ou nada, relatório de erros em CSV):

- **Colunas:** identificação oficial (obrigatória), descrição e planta.
- **Chave:** a identificação oficial, normalizada (`a-12` = `A-12`). Já
  existente na revisão, o estande é **atualizado** (descrição e planta);
  senão, é criado.
- **Vínculos com expositores:** o estande atualizado é o mesmo registro, e
  os expositores vinculados continuam vinculados. A prévia mostra quantos
  são.
- **Planta pelo nome**, entre as plantas desta revisão, sem diferenciar
  acentos nem maiúsculas. Um nome inexistente é erro: a importação não cria
  plantas, e uma planta de outra edição nunca é aceita.
- **Remoção da planta só explícita:** uma célula vazia na coluna de planta
  **mantém** a planta atual. Para tirar o estande da planta, a célula deve
  conter `SEM PLANTA`; a prévia mostra "Remover da planta".
- **Erros:** identificação ausente, inválida ou repetida no arquivo, planta
  inexistente (ou nome ambíguo) e descrição longa demais.
- **Sem exclusão automática:** estandes fora da planilha são mantidos.
- **Fora do escopo:** posição do estande na planta e qualquer alteração dos
  grafos.

O código comum às duas importações (leitura do CSV/XLSX, sugestão de
colunas, relatório) fica em `app/spreadsheet.py`.

## Posicionamento dos estandes na planta

Em **Plantas → Posicionar estandes** (ou "Ver posições", em revisões
somente leitura):

- **Editor:**
  - a planta abre ajustada à tela, com zoom (roda do mouse, pinça, botões
    ou teclas `+`/`-`/`0`) e movimentação (arrastar ou setas);
  - a lista ao lado mostra os estandes desta planta e os sem planta, com
    filtro por texto e por situação ("Sem posição" ou "Posicionados") e a
    contagem de pendentes;
  - selecione um estande e clique na planta: o marcador aparece com a
    identificação, e um novo clique move o estande;
  - "Remover posição" tira a posição.
- **Coordenadas relativas:** `stands.pos_x` e `pos_y` guardam a fração da
  largura e da altura da imagem (0 a 1), com origem no canto superior
  esquerdo e y para baixo, em 6 casas decimais (menos de 0,01 px numa
  planta de 3.000 px). O pixel da imagem é `pos_x × largura`. Não
  dependem do tamanho da tela nem do zoom. É o sistema da imagem; a
  conversão para o domínio do app (+y para cima) fica para o alinhamento
  planta ↔ grafo.
- **Regras:**
  - só revisões editáveis gravam; as demais só consultam;
  - planta e estande precisam ser da revisão (404 em qualquer outro caso);
  - um estande sem planta passa a ser da planta ao ser posicionado;
  - um estande de **outra** planta não é movido pelo mapa: a troca de
    planta é feita no cadastro;
  - trocar a planta (no cadastro ou pela importação) **descarta** a
    posição, que era relativa à planta anterior, e a prévia da importação
    avisa;
  - a duplicação da edição copia as posições;
  - as gravações exigem o token CSRF.
- **Fora do escopo:** grafos, checkpoints, coordenadas da base espacial e
  navegação do app não são tocados.

## Cópia do grafo e alinhamento planta ↔ grafo

Em **Edição → Grafo e alinhamento** (por revisão):

- **Cópia do grafo:**
  - envie `nos.csv`, `arestas.csv` e, opcionalmente,
    `arestas_geometria.csv`, no formato de `assets/base_espacial/`;
  - a cópia é **somente leitura**: nós, arestas, pesos e coordenadas ficam
    exatamente como nos arquivos (coordenada de imagem, +y para baixo), com
    o SHA-256 de cada arquivo;
  - o painel valida ids repetidos, tipos de nó, coordenadas, pesos,
    extremos inexistentes e traçados de arestas inexistentes, e mostra
    todos os problemas de uma vez;
  - a substituição é recusada se algum ponto de alinhamento usa um nó que
    deixaria de existir;
  - o app continua usando os próprios arquivos.
- **Alinhamento** (por planta, em **Alinhamento com o grafo**):
  - o grafo é desenhado sobre a planta;
  - clique num nó (ou procure-o) e depois no lugar real dele na planta;
  - cada par vira um ponto de referência (`alignment_points`), guardado
    em fração da imagem, como a posição dos estandes;
  - os pontos ajustam, por mínimos quadrados, uma **similaridade** do
    grafo para os pixels da planta (escala, rotação e deslocamento, sem
    reflexão, porque os dois lados usam +y para baixo);
  - com 0 pontos o grafo aparece como no CSV; com 1, só desloca; com 2 ou
    mais, escala e gira.
- **Validação da precisão:** para cada ponto, o ajuste é refeito **sem**
  ele e mede-se onde ele seria previsto (erro de verificação). O
  alinhamento é **válido** quando:
  - há pelo menos 3 pontos;
  - todos os erros de verificação ficam dentro da tolerância (0,25% da
    diagonal da planta, cerca de 10 px na ABCasa);
  - os pontos cobrem pelo menos 30% da diagonal.

  As outras situações são "Provisório" (menos de 3 pontos), "Impreciso"
  (nomeia o pior ponto) e "Pontos concentrados".
- **Versionamento:** a cópia e os pontos são da revisão; a duplicação os
  copia como linhas novas; remover uma planta remove os pontos dela; só
  revisões editáveis gravam.
- **Fora do escopo:** o painel não altera nós, arestas, checkpoints,
  coordenadas originais nem o A*, e a navegação do app ainda não usa o
  alinhamento.

## Nó de chegada dos estandes

No editor de posições (**Plantas → Posicionar estandes**):

- **Sugestões:** ao selecionar um estande, o painel mostra:
  - os 5 nós de **aproximação** (APROXIMACAO) mais próximos, numerados na
    lista e na planta, com linhas até o estande;
  - a distância em **pixels da planta**, só para comparar candidatos e
    nunca metros;
  - os nós já usados por outros estandes.

  As sugestões vêm do servidor e usam o alinhamento da planta para levar
  os nós do grafo à imagem. Se o alinhamento não está válido, o painel
  avisa que elas podem estar deslocadas.
- **Busca manual** por id ou rótulo, também só entre nós de aproximação.
- **Escolha sempre explícita:** só o botão "Escolher" grava. O clique num
  candidato no mapa apenas o destaca na lista, e nada é associado por
  proximidade.
- **Validação:** o nó precisa existir na cópia do grafo da revisão e ser
  APROXIMACAO.
- **Dados:** `stands.arrival_node_id` guarda só o id do nó. Nós, arestas,
  pesos e coordenadas da cópia não mudam.
- **Proteção:** substituir a cópia do grafo é recusado se um nó de chegada
  deixaria de existir ou de ser de aproximação.
- **Indicação:** estandes com expositores sem nó de chegada aparecem com o
  selo "Sem chegada", no filtro e na contagem.
- **Um nó de chegada por estande** nesta versão.
- **Estande movido:** mover, tirar a posição ou trocar a planta **mantém** o
  nó de chegada, mas o marca para revisão (selo "Revisar chegada"). A
  revisão termina ao escolher um nó ou ao clicar em "Manter este nó".
  Enquanto isso, é pendência de publicação.
- **Duplicação:** copia o nó de chegada dos estandes e a marca de revisão.
- **Publicação:** para os estandes com expositores (destinos de rota),
  exige:
  - cópia do grafo na revisão;
  - **alinhamento válido** de cada planta que os contém;
  - **nó de chegada** existente no grafo e sem revisão pendente.

## Validação das rotas antes da publicação

Em **Rotas** (menu lateral), por revisão. A página só consulta e nunca
grava, então também funciona em revisões somente leitura.

- **Roteador da retaguarda** (`app/routing.py`): porta fiel do critério do
  app, sem alterá-lo:
  - pesos cadastrados na cópia do grafo;
  - POI, POI_WC e CONTROLE nunca como passagem;
  - `sentido` de cada aresta respeitado;
  - `Dmin` por Dijkstra e rotas admissíveis até `Dmin × 1,02`;
  - menos mudanças de via e, empatando, menor peso;
  - aresta sem via conta como conector.

  O custo é relativo à planta, **não é metro**. Os oráculos de rota da
  base real usados nos testes do app (PA0593 → MIMO STYLE = 764,0 e
  outros) são conferidos também aqui.
- **Validação** (`app/route_validation.py`). Cada problema diz se
  **impede a publicação**; os que impedem entram nas pendências da edição.
  - **Impedem:** cópia sem `via`/`sentido` (é preciso reenviar os
    arquivos), POI ou banheiro inalcançável a partir de alguma entrada
    (nós CONTROLE), estande com expositores cujo nó de chegada é
    inalcançável, nó isolado que seja destino e nó de chegada que não é de
    aproximação.
  - **Avisos:** nós isolados, partes desconectadas, falta de entradas,
    pontos de aproximação sem estande inalcançáveis, nó de chegada
    distante do estande (mais de 2% da diagonal da planta) e arestas com
    peso zero.
- **Teste de rota:**
  - escolha a origem (busca, atalho das entradas ou clique no mapa) e o
    destino (estande pelo nó de chegada, expositor, POI ou qualquer nó);
  - o painel calcula no servidor e desenha a rota sobre a planta, pelo
    alinhamento;
  - mostra o custo relativo, `Dmin`, o limite de 2%, as mudanças de via,
    a sequência de vias e o caminho nó a nó.
- **Diferença conhecida:** no painel, o estande tem um nó de chegada. No
  app, um expositor pode ter vários pontos de aproximação, e a rota
  escolhe o melhor deles. Em empates exatos, a ordem da busca pode escolher
  outra rota equivalente pelo critério.

## Custo das pendências de publicação

As pendências de publicação, o menu lateral e a visão geral percorrem os
vínculos expositor ↔ estande da revisão. `editions.load_stand_links`
carrega esses vínculos em consultas agrupadas (os dois lados), antes de
percorrê-los. Assim, o número de consultas não depende de quantos
cadastros e estandes a revisão tem: 9 em `publication_issues` e de 14 a 17
nas páginas do painel, com 5 e com 125 cadastros (antes: 405 consultas com
200 cadastros). As regras e os resultados não mudaram: os testes de
`tests/test_publication_queries.py` comparam os dois caminhos.

## Rodar localmente

Dentro de `backend/`:

1. Criar o ambiente e instalar as dependências:

   ```powershell
   python -m venv .venv
   .venv\Scripts\python -m pip install -r requirements-dev.txt
   ```

2. Subir o PostgreSQL. Precisa do Docker Desktop aberto e de
   `POSTGRES_PASSWORD` no arquivo `.env`, que fica fora do git:

   ```powershell
   docker compose up -d
   ```

3. Definir as variáveis de ambiente. O segredo precisa ter pelo menos 32
   caracteres:

   ```powershell
   $env:EXPOGO_ADMIN_DATABASE_URL = "postgresql+psycopg://expogo_admin:<senha>@127.0.0.1:55432/expogo_admin"
   $env:EXPOGO_ADMIN_SECRET_KEY = "<segredo aleatório>"
   $env:EXPOGO_ADMIN_STORAGE_DIR = "C:\expogo-admin\plantas"   # fora do repositório
   $env:EXPOGO_ADMIN_COOKIE_SECURE = "0"   # só em desenvolvimento, sem HTTPS
   ```

   **Opcional: o assistente "Pergunte" do app.** Coloque estas variáveis
   no `backend/.env`, que fica fora do git:

   ```powershell
   $env:EXPOGO_GEMINI_API_KEY = "<chave do Google AI Studio>"   # nunca no git
   $env:EXPOGO_GEMINI_MODEL = "gemini-2.5-flash"                # opcional
   ```

   - **Sem a chave**, `POST /api/v1/assistente/{edicao}` responde 503
     (`assistant_unavailable`) e nunca simula uma resposta.
   - **Base usada:** só a do pacote publicado da edição (`expositores.csv`
     e `pois.csv`).
   - **Conferência:** cada lugar da resposta é conferido contra essa base,
     e o que não existir nela é descartado.
   - **Limite:** 30 perguntas por IP por hora.

4. Criar as tabelas e o primeiro administrador. A senha é pedida no
   terminal, e não existe usuário padrão:

   ```powershell
   .venv\Scripts\python -m alembic upgrade head
   .venv\Scripts\python -m app.cli create-admin --email voce@exemplo.com
   ```

5. Abrir o painel em http://127.0.0.1:8000/admin/login:

   ```powershell
   .venv\Scripts\python -m uvicorn --factory app.main:create_app --port 8000
   ```

## Testes

```powershell
.venv\Scripts\python -m pytest
```

Os testes usam SQLite em memória (e um arquivo temporário para as
migrações), sem precisar do PostgreSQL.

Para rodá-los no PostgreSQL, use **só** o container descartável dos testes
(`docker-compose.test.yml`): projeto, porta (55433) e armazenamento em
memória próprios, sem tocar no banco do painel. A fixture apaga e recria o
esquema, por isso `tests/db_guard.py` interrompe tudo antes do primeiro
teste se o banco não for comprovadamente descartável. É exigido:

- `EXPOGO_TEST_ENV=1`;
- servidor local;
- nome terminado em `_test`, confirmado em `EXPOGO_TEST_DB_CONFIRM`;
- banco diferente do painel;
- a tabela-marcador que só esse container cria.

```powershell
docker compose -p expogo_f61_test -f docker-compose.test.yml up -d
$env:EXPOGO_TEST_ENV = "1"
$env:EXPOGO_TEST_DB_CONFIRM = "expogo_f61_test"
$env:EXPOGO_ADMIN_TEST_DATABASE_URL = "postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test"
.venv\Scripts\python -m pytest
docker compose -p expogo_f61_test -f docker-compose.test.yml down
```

Os testes de concorrência das contas externas
(`tests/test_identity_concurrency.py`) só rodam assim; no SQLite eles são
pulados.

## Contas externas (F6.1)

Compradores, o acesso principal de cada expositor e os funcionários
autorizados têm contas próprias (`app_users`), separadas dos
administradores. A API JSON fica em `/api/v1`; o painel não muda.

O que existe:

- **Contas:** cadastro, verificação de e-mail, login com token `Bearer`,
  renovação e revogação de sessões, recuperação de senha.
- **Expositores:**
  - espaços estáveis por edição, associados explicitamente aos cadastros
    das revisões;
  - vínculos e permissões;
  - convites;
  - sessão única no Portal do Expositor.
- **Comandos do administrador:** `python -m app.cli space-create`,
  `space-link`, `space-enable`, `space-suspend`, `space-invite-owner`,
  `space-revoke-owner`, `space-unlink`, `space-revoke-invite`, `space-list`,
  `space-show` e `user-deactivate`. Todos registram o histórico
  administrativo do espaço (F6.2 / E1, `docs/ExpoGo_F62_Acesso_Expositores.md`).
  Os que alteram dados pedem a senha do administrador de `--admin` no
  terminal (sem eco, nunca em argumento), conferida como no login do painel.
  `space-invite-owner --manual` gera o convite de acesso principal e o
  mostra **uma vez** (código e, com `EXPOGO_INVITE_BASE_URL`, o link), sem
  enviar nada (F6.2 / E2).

Sem provedor de e-mail configurado, cadastro, recuperação e convites
respondem 503: nada é simulado. Entidades, permissões, contratos da API,
fluxos e limitações estão em `docs/ExpoGo_F61_Identidade.md`.
