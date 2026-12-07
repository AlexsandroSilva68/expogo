# ExpoGo: documentação técnica

Navegação indoor por etapas para feiras de grande porte · estudo de caso ABCasa 2026 · versão de 18/11/2026

---

## 1. Visão geral

O ExpoGo leva o visitante do ponto onde ele está até um expositor escolhido dentro do pavilhão, **sem GPS, QR Code ou beacon**. A rota é calculada **no próprio celular**, sobre um grafo da planta real da feira. O visitante avança por **checkpoints que ele mesmo confirma** ("Cheguei aqui").

O sistema tem três partes:

| Parte | Para quem | Tecnologia |
|---|---|---|
| **App ExpoGo** (Android) | Visitante (comprador) e vendedor | Flutter / Dart (+ Kotlin para um sensor) |
| **Painel Administrativo** | Organização da feira | FastAPI + Jinja2 (HTML/CSS/JS) |
| **Painel dos Expositores** | Empresas expositoras | FastAPI + Jinja2 (HTML/CSS/JS) |

Os dois painéis e a API do app rodam no **mesmo servidor** (FastAPI) e usam o **mesmo banco** (PostgreSQL).

### Diagrama 1: arquitetura geral

```mermaid
flowchart TB
  subgraph CEL["1 · Celular (Android): app ExpoGo em Flutter/Dart"]
    direction LR
    APP["App ExpoGo"]
    DB1[("expogo.db<br/>grafo e catálogo")]
    DB2[("expogo_usuario.db<br/>Minha feira, por conta")]
    SEC["Armazenamento seguro<br/>token da sessão"]
  end
  subgraph SRV["2 · Servidor: um processo FastAPI (Python)"]
    direction LR
    API["API do app<br/>/api/v1"]
    ADM["Painel Admin<br/>/admin"]
    POR["Painel dos Expositores<br/>/portal"]
  end
  subgraph DAD["3 · Dados do servidor"]
    direction LR
    PG[("PostgreSQL<br/>fonte oficial")]
    ARQ[["Arquivos por hash<br/>plantas, fotos, pacotes"]]
  end
  subgraph EXT["4 · Serviços externos"]
    direction LR
    SMTP["SMTP (Gmail)<br/>e-mails"]
    GEM["Google Gemini<br/>assistente"]
  end
  APP --- DB1
  APP --- DB2
  APP --- SEC
  APP <-- "HTTPS / JSON" --> API
  SRV --> DAD
  SRV --> SMTP
  API --> GEM
```

**Como ler o diagrama 1.** De cima para baixo:

1. **O celular.** O app guarda dois bancos SQLite: um com o mapa da feira (grafo e catálogo), que pode ser recriado, e um com os dados pessoais do visitante, que nunca é recriado. O token da sessão fica no armazenamento seguro do Android.
2. **O servidor.** Um único processo FastAPI atende a API do app e os dois painéis web. O app conversa só com a API, por HTTPS e JSON.
3. **Os dados do servidor.** O PostgreSQL é a fonte oficial. Plantas, fotos das publicações e pacotes ficam numa pasta, **endereçados pelo conteúdo** (hash SHA-256).
4. **Serviços externos:**
    - **SMTP:** usado pela API e pelos dois painéis para enviar e-mails.
    - **Gemini:** usado só pela API, para o assistente.

**Ponto central do projeto: depois de baixar os dados da feira, a navegação funciona sem internet.** O servidor não participa do cálculo de rota.

---

## 2. Linguagens, tecnologias e por que cada uma

| Tecnologia | Onde | Por que foi escolhida |
|---|---|---|
| **Dart + Flutter** | App | Um único código para Android (e iOS no futuro), desenho de interface próprio (mapa, cartões, barras), bom desempenho e muitos pacotes prontos (SQLite, câmera, sensores, voz). |
| **Kotlin** | App, um *Platform Channel* | O pacote `sensors_plus` não expõe o sensor `TYPE_GAME_ROTATION_VECTOR` do Android (orientação sem bússola). Uma ponte nativa em Kotlin (`MainActivity.kt`) entrega a leitura ao Dart. |
| **SQLite** (`sqflite`) | App | Banco local, embutido e sem servidor. Permite navegar **offline** e guardar a Minha feira no aparelho. |
| **Python 3 + FastAPI** | Servidor | API REST com validação automática dos dados (Pydantic), rápida de escrever e testar. O mesmo processo serve os painéis web. |
| **SQLAlchemy 2** | Servidor | Mapeia as tabelas em classes Python (ORM), com transações e travas de linha explícitas. |
| **PostgreSQL 17** | Servidor | Banco relacional robusto, a fonte oficial dos dados. O modelo é relacional (edições → revisões → expositores → estandes...), por isso não Firebase. |
| **Alembic** | Servidor | Migrações versionadas do banco: 22 até hoje, de `0001_inicial` a `0022_publicacoes_salvas`. |
| **Jinja2 + HTML/CSS/JavaScript** | Painéis | Páginas geradas no servidor, sem framework de front-end: simples de manter, rápidas e acessíveis. JavaScript só em pontos pequenos (prévia da publicação, contadores, filtros). |
| **argon2-cffi** | Servidor | Hash das senhas com Argon2, o algoritmo recomendado hoje. |
| **Pillow** | Servidor | Abre e confere de verdade as imagens enviadas (tipo, tamanho, dimensões) antes de aceitar. |
| **openpyxl** | Servidor | Lê as planilhas `.xlsx` de expositores e estandes na importação. |
| **Docker** | Desenvolvimento | Sobe o PostgreSQL igual em qualquer máquina (`docker compose`). |
| **SMTP (Gmail)** | Servidor | Envio dos e-mails de conta, convite e aviso. |
| **Google Gemini (API REST)** | Servidor | Modelo de linguagem do assistente "Pergunte ao ExpoGo". |

**Principais pacotes do app:**

| Função | Pacotes |
|---|---|
| Banco local | `sqflite` |
| Ler CSV e conferir hashes | `csv`, `crypto` |
| Câmera, sensores e passos | `camera`, `sensors_plus`, `pedometer` |
| Voz (falar e ouvir) | `flutter_tts`, `speech_to_text` |
| Token da sessão | `flutter_secure_storage` |
| Fotos | `image_picker` |
| Relatórios | `pdf`, `excel` |

---

## 3. Organização do código

```
lib/                       App (Flutter)
  domain/                  regras puras, sem tela: grafo, roteamento,
                           instruções, mapa, sensores, transformação de eixo
  data/                    SQLite, API, pacotes, contas, feed, métricas, voz
  app/                     estado central da navegação (controller e sessão)
  features/                telas: início, mapa, rota, navegação, Minha feira,
                           expositores, feed, vendedor, perfil, conta
backend/
  app/                     FastAPI: models, regras, rotas da API e dos painéis
  app/templates/           páginas Jinja2 (admin e portal)
  app/static/              CSS e JS dos painéis; logo dos e-mails
  alembic/versions/        22 migrações do banco
  tests/                   testes automatizados (pytest)
assets/base_espacial/      a base da feira: 6 CSVs + manifest.json
tool/                      ferramentas: campanhas geométricas, pacote,
                           feira simulada da apresentação
test/                      testes do app (flutter test)
```

**Por que separar `domain`, `data` e `features`.**
- **`domain`** não depende do Flutter. O roteador e as instruções são testados sozinhos, em milissegundos.
- **`data`** é a única camada que fala com banco, arquivos e rede.
- **`features`** é só a tela.

Assim, mudar o visual não mexe no A*, na rota nem na sessão de checkpoints.

---

## 4. A base espacial: como o grafo é feito

### 4.1 De onde vêm os dados

1. **Planta oficial da ABCasa** (imagem de 2918 × 3040 px), usada como referência.
2. **Planilhas de desenvolvimento** (`docs/base_espacial/*.xlsx`): nós, arestas, expositores, pontos de interesse e referências, levantados sobre a planta. Elas não vão para o app.
3. **Geração dos CSVs** em `assets/base_espacial/`, que vão dentro do APK:

| Arquivo | Linhas | Conteúdo |
|---|---|---|
| `nos.csv` | 1.100 | id, tipo, rótulo, x, y, rua, avenida, expositor, lado |
| `arestas.csv` | 2.112 | id, origem, destino, **peso**, tipo, via, sentido |
| `arestas_geometria.csv` | 30 | pontos de forma de arestas que não são retas |
| `expositores.csv` | 372 | código (EXP…), nome, categoria, região |
| `pois.csv` | 70 | pontos de interesse e banheiros |
| `referencias_ponto.csv` | 885 | rótulo amigável de cada ponto de aproximação |

4. **Campanhas geométricas** (`tool/geometry_campaign/`): correções da malha com manifesto próprio. Antes de qualquer teste no aparelho, confere-se que o APK instalado tem os hashes certos.
5. **Manifesto** (`manifest.json`): versão do pacote, edição (`abcasa-2026`), hash SHA-256 e tamanho de cada CSV e da planta, e compatibilidade. Ele **certifica** o pacote.

### 4.2 Os elementos do grafo

- **Nós** (`GraphNode`), com coordenadas da planta (não metros):
  - **cruzamentos** de rua com avenida;
  - **pontos de aproximação** (cada lado acessível de um estande);
  - **pontos de interesse** e **banheiros**;
  - **controles de acesso** (portões).
- **Arestas** (`GraphEdge`), só as conexões fisicamente possíveis:
  - `CORREDOR` (de cruzamento a cruzamento), `ACESSO`, `ACESSO_POI`, `ACESSO_WC` e `PORTAO`.
  - Cada aresta tem um **peso**: um custo geométrico relativo, em unidades da planta.

### 4.3 Regras importantes do modelo

- **O peso não é metro.** A planta não declara escala. O peso serve só para comparar rotas e nunca é mostrado como distância.
- **Barreira é ausência de aresta.** Parede ou estande não geram aresta "bloqueada": simplesmente não existe conexão ali.
- **POI, banheiro e controle são destino, nunca passagem.** O roteador não atravessa esses nós. Sem essa regra, um banheiro de esquina viraria atalho entre duas vias.
- **Eixo Y.** Os CSVs usam coordenada de imagem (+y para baixo). O domínio do app usa +y para cima. A conversão é feita **uma única vez**, na importação, por uma reflexão vertical explícita e reversível (`SpatialCoordinateTransform`): `yApp = maxY − yCsv`, com `maxY = 2795`, guardado no banco. O desenho no mapa usa a conversão inversa.

### Diagrama 2: da planta ao grafo no celular

```mermaid
flowchart TD
  P["Planta oficial (imagem)"] --> X["Planilhas de desenvolvimento<br/>(nós, arestas, expositores)"]
  X --> C["CSVs da base espacial<br/>+ campanhas geométricas"]
  C --> M["manifest.json<br/>(hashes, versão, planta)"]
  M --> APK["APK do app<br/>(revisão 1 embutida)"]
  M --> SRV["Painel Admin<br/>(revisões novas)"]
  SRV --> PKG["Pacote publicado<br/>(mesmo formato)"]
  APK --> IMP["Importação no 1º uso<br/>valida → converte eixo Y"]
  PKG --> IMP
  IMP --> DB[("expogo.db<br/>nodes, edges, catálogo")]
  DB --> G["NavigableGraph em memória<br/>(roteamento)"]
```

**Como ler o diagrama 2.**
- **O caminho da planta até o grafo:** a planta vira planilhas, as planilhas viram CSVs, e os CSVs ganham um manifesto que os certifica.
- **Dois caminhos até o app:**
  - o pacote **embutido no APK**;
  - um **pacote novo** publicado pelo painel, no mesmo formato.
- **No app**, o pacote é validado (hashes e estrutura), o eixo Y é convertido e tudo é gravado no `expogo.db`. Depois o grafo é carregado em memória para calcular rotas.

---

## 5. Como a rota é calculada

O cálculo é feito **inteiramente no celular** (`lib/domain/routing/`). O servidor tem uma cópia fiel em Python (`backend/app/routing.py`) só para **validar** rotas no painel.

**Critério oficial, em duas etapas:**

1. **Etapa A: menor custo** (`MinWeightSearch`).
    - Dijkstra puro, ou seja, A* com heurística zero, da origem até **todos** os pontos de aproximação do destino.
    - O resultado é `Dmin`, o menor custo possível.
    - Dijkstra foi escolhido porque, com cerca de 1.100 nós, o desempenho é irrelevante e a heurística sai como fonte de dúvida.
2. **Etapa B: multicritério** (`MulticriteriaRouter`).
    - Entre as rotas com custo **até 2% acima** de `Dmin` (`peso ≤ Dmin × 1,02`), vence a de **menos mudanças de via** (menos curvas).
    - Empatando, vence a de menor peso.

**Por que funciona.**
- **Estado da busca:** é o par **(nó, última via)**, porque o custo futuro de curvas depende de por qual via o nó foi alcançado.
- **Poda segura:** um rótulo só elimina outro no **mesmo estado**, quando é não pior em peso e em mudanças.
- **Multigrafo:** a busca percorre arestas individuais, então duas arestas paralelas entre os mesmos nós são alternativas independentes.
- **Sem rota:** devolve um resultado explícito de "sem rota", nunca uma exceção.

**Origem dos 2%.** Em 100 pares sorteados da base real (semente 2026), o roteador foi medido com tolerâncias de 0, 1, 2, 5 e 10% e comparado com o Dijkstra puro (`docs/avaliacao_tcc/sensibilidade/`):

| Tolerância | Mudanças de via (média) | Acréscimo médio de custo | Acréscimo máximo |
|---|---|---|---|
| Dijkstra puro | 2,71 | 0% | 0% |
| 0% | 1,82 | 0% | 0% |
| 1% | 1,76 | 0,029% | 0,771% |
| **2%** | **1,69** | **0,138%** | **1,923%** |
| 5% | 1,54 | 0,552% | 4,709% |
| 10% | 1,39 | 1,648% | 9,924% |

Em 13 dos 100 pares, a tolerância de 2% reduziu as mudanças de via em relação a 0% (Wilcoxon, p = 0,0003). A tolerância de 2% dá **menos mudanças de via com acréscimo médio de custo de 0,138%**; o acréscimo não é zero, e o pior par chega a 1,923%. O valor de 2% é a configuração adotada pelo aplicativo; tolerâncias maiores reduzem mais as mudanças, ao custo de rotas mais longas.

**Bloqueio informado pelo visitante.** Na ajuda da navegação, o visitante pode bloquear:
- uma via inteira;
- só um trecho, entre dois cruzamentos.

As arestas bloqueadas saem **só do cálculo daquela rota**, numa cópia do grafo (`withoutEdges`). O grafo certificado não muda.

---

## 6. Instruções e checkpoints

`RouteInstructionGenerator` transforma o caminho em **instruções por trecho de via**:
- **N trechos** geram **N instruções** e **N + 1 checkpoints** (origem, cada mudança de via e chegada).
- **Esquerda ou direita** sai do produto vetorial entre o vetor de chegada e o de saída, já com +y para cima:
  - `cross > 0` é esquerda e `cross < 0` é direita;
  - o limiar é o seno de 15°, independente da escala.

  Há teste ancorado num cruzamento real para impedir a troca de lados.
- **"Até o fim da via"** só é dito quando há duas evidências espaciais (`via_terminal_rule`).
- **Na chegada,** o app diz de que lado fica o estande, quando a fachada está cadastrada.
- **Voz:** as instruções podem ser lidas em voz alta (`flutter_tts`). Nomes em maiúsculas são convertidos para não serem soletrados, e a velocidade é ajustável no Perfil.

**Checkpoints confirmados (`CheckpointSession`).** A posição lógica do visitante é o **último checkpoint que ele confirmou**. O progresso é por etapa ("Etapa 2 de 4"), nunca por porcentagem ou metros. "Voltar uma etapa" desfaz uma confirmação acidental.

### Diagrama 3: sequência de uma navegação

```mermaid
sequenceDiagram
  actor V as Visitante
  participant T as Tela (mapa)
  participant C as NavigationSessionController
  participant R as Roteador (no celular)
  participant S as CheckpointSession
  participant Q as Fila de métricas
  V->>T: escolhe destino e diz onde está
  T->>C: selecionar origem/destino
  C->>R: calcular rota (Dijkstra + 2%)
  R-->>C: RoutePlan + instruções
  C->>Q: rota_solicitada
  V->>T: Iniciar navegação
  C->>S: começa na etapa 1
  C->>Q: navegacao_iniciada
  loop cada trecho
    T-->>V: instrução + próximo checkpoint
    V->>T: "Cheguei aqui"
    T->>S: confirma o checkpoint
  end
  S-->>T: chegada
  C->>Q: chegada_confirmada
```

**Como ler o diagrama 3.**
- **Cálculo:** o visitante escolhe origem e destino, e a rota é calculada no celular.
- **Avanço:** a cada "Cheguei aqui", a sessão avança uma etapa.
- **Eventos:** em três momentos (rota pedida, navegação iniciada, chegada confirmada), um evento anônimo vai para uma fila local e é enviado depois ao servidor (seção 13).
- **Sem localização automática:** nada avança sozinho, porque não há GPS nem estimativa de posição.

---

## 7. O app por dentro

### 7.1 Início do app (boot)

1. **Abre o `expogo.db`.** Se ele não tem a base, importa o pacote embutido no APK: valida os hashes e a estrutura, converte o eixo Y e grava tudo numa transação.
2. **Ativa um pacote novo,** se houver um **preparado** (seção 9), antes de liberar a tela.
3. **Carrega o grafo** em memória e o catálogo (expositores, POIs, cruzamentos).
4. **Retoma a sessão da conta** (token no armazenamento seguro) e, com a conta, abre o banco da Minha feira **daquela conta**.

### 7.2 Telas principais

| Tela | O que faz |
|---|---|
| **Início** | Busca (digitada ou por voz), atalhos por categoria e a planta. |
| **Planejar rota** | No mapa, origem e destino com busca, microfone e atalhos (Ruas e avenidas, Expositores). Se o estande tem vários lados, pergunta "Por qual lado você está?". |
| **Navegação** | Instrução no topo, mapa com a rota e o último ponto confirmado, e o painel com "Cheguei aqui" e "Preciso de ajuda". A ajuda tem duas opções: "Errei o caminho" e "O caminho está bloqueado". |
| **Minha feira** | Favoritos, visitas planejadas, gastos e orçamento. **Só com login, separada por conta.** |
| **Expositores** | Descoberta por categoria, região e busca. |
| **Novidades (feed)** | Publicações dos expositores, com reações ao segurar e arrastar, comentários, salvos, "Como chegar" e "Visitar". **Só com login.** |
| **Perfil** | Conta, preferências (voz, velocidade, vibração), ajuda e "Sobre". |

### 7.3 O mapa

- **Desenho:** a planta oficial é a imagem de fundo, e a rota, os checkpoints e as vias evitadas são desenhados por cima (`ExpoMapView`).
- **Coordenadas:** a conversão do grafo (+y para cima) para o pixel da planta usa a transformação inversa do eixo Y.
- **Movimento:** zoom e arraste por gesto.

### 7.4 Busca por voz

- **Fala em texto:** o `speech_to_text` usa o reconhecimento do Android, que costuma precisar de internet.
- **Interpretação** (`matchSpokenPlaces`):
  - converte "rua cinco" em "rua 5" e "avenida éle" em "avenida l";
  - ignora "estou perto do";
  - coloca o cruzamento dito em primeiro lugar;
  - sem resultado exato, faz uma busca aproximada por palavras.
- **Nunca escolhe sozinha:** só sugere, e o visitante toca no lugar.

### 7.5 Sensores, calibração e câmera (estado atual)

- **Implementados nos módulos 3 a 5:**
  - **Orientação relativa** pelo *game rotation vector*, sem bússola, via Kotlin.
  - **Calibração explícita:** o visitante aponta o celular para uma referência e confirma.
  - **Pedômetro.**
  - **Tela de câmera com seta 2D** (HUD).
- **O avanço automático pelo pedômetro** (Módulo 5) é **experimental e está fora do fluxo**. Em campo, a contagem de passos variou demais entre aparelhos.
- **Hoje:**
  - a navegação principal usa o **mapa + checkpoints confirmados**;
  - os sensores ficam como evidência auxiliar;
  - a tela de câmera/HUD é da estratégia anterior e não está ligada ao fluxo atual.

---

## 8. Onde os dados ficam

### 8.1 No celular

| Lugar | O que guarda | Regras |
|---|---|---|
| **`expogo.db`** (SQLite) | `nodes`, `edges`, `edge_geometry`, `expositores`, `categorias`, catálogo de POIs e referências, `base_metadata` (inclui o `maxY`) | **Derivado do pacote.** Pode ser recriado a qualquer momento: não tem dado do usuário. |
| **`contas/<hash do e-mail>/expogo_usuario.db`** (SQLite, um por conta) | `favoritos`, `visitas`, `gastos`, `orcamentos`, `preferencias` (voz, velocidade, vibração), separados por edição | **Nunca é recriado.** Tem selo, cópia de segurança, recuperação e migração protegida. Cada conta tem a sua pasta, e o nome dela é o hash do e-mail, sem o e-mail em texto. |
| **Armazenamento seguro do Android** | Token da sessão | Criptografado pelo aparelho e nunca escrito em log. |
| **Pasta de pacotes** (`PackageStore`) | Revisões baixadas: manifesto, CSVs e planta | Gravação atômica (prepara numa pasta temporária e renomeia). |
| **Fila de métricas** (SQLite) | Eventos ainda não enviados | Enviados em lotes de até 200. Descartados depois de 89 dias sem envio. |

### 8.2 No servidor

**PostgreSQL** (34 tabelas, versionadas pelo Alembic), em grupos:

| Grupo | Tabelas |
|---|---|
| Edições | `editions`, `edition_revisions`, `floor_plans`, `stands`, `exhibitors`, `graph_copies`, `alignment_points`, `package_sources`, `package_exports` |
| Contas do app | `app_users`, `user_sessions`, `user_tokens`, `account_auth_attempts` |
| Expositores e acessos | `exhibitor_spaces`, `exhibitor_space_links`, `exhibitor_memberships` (+ permissões e eventos), `exhibitor_invitations` (+ permissões) |
| Feed | `publications`, `publication_images`, `publication_events`, `publication_likes` (reações), `publication_comments`, `publication_saves`, `publication_moderations` |
| Métricas | `metric_events` |
| Administração | `admin_users`, `login_attempts`, `admin_audit_events` |

**Arquivos endereçados pelo conteúdo (SHA-256):**
- **O que guardam:** plantas, fotos das publicações e pacotes.
- **Imutáveis e sem duplicação:** o mesmo arquivo serve a várias revisões, e o banco guarda só os metadados.

### Diagrama 4: caminho de um dado do visitante

```mermaid
flowchart LR
  A["Toque em 'Visitar'<br/>ou favorito"] --> B[("expogo_usuario.db<br/>da conta, no celular")]
  A --> Q[("Fila de métricas<br/>(anônima)")]
  Q -- "lote de até 200<br/>POST /metricas" --> API["API"]
  API --> PG[("metric_events")]
  PG --> D1["Dashboard do Admin"]
  PG --> D2["Dashboard do Expositor"]
```

**Como ler o diagrama 4.**
- **Um toque gera dois registros:**
  - o **dado pessoal** (a visita na lista do visitante) fica **só no celular**, no banco daquela conta;
  - um **evento anônimo** ("visita marcada para o expositor EXP292") vai para a fila.
- **Envio:** quando há conexão, a fila envia os eventos em lote. Cada um tem um código único, então reenviar não duplica nada.
- **Uso:** os dashboards somam esses eventos.
- **Nunca saem do celular:** gastos, orçamento e a identidade do visitante.

---

## 9. Atualização dos dados da feira (pacotes)

- **Formato:** cada edição tem **revisões**. Uma revisão publicada vira um **pacote**: manifesto, 6 CSVs e planta, todos com hash.
- **Embutido:** a revisão 1 da `abcasa-2026` vai dentro do APK.

### Diagrama 5: publicação e atualização de uma revisão

```mermaid
sequenceDiagram
  participant Adm as Admin (painel)
  participant Srv as Servidor
  participant App as App (celular)
  Adm->>Srv: edita a revisão (planta, estandes, expositores)
  Adm->>Srv: valida e publica
  Srv->>Srv: monta e certifica o pacote (hashes)
  App->>Srv: GET /edicoes/{slug}/publicada/manifest.json
  Srv-->>App: manifesto (versão, hashes)
  App->>Srv: GET /pacotes/{hash}/{arquivo} (só o que mudou)
  App->>App: confere hashes e estrutura, guarda como "preparado"
  Note over App: nada muda durante o uso
  App->>App: no próximo boot, sem rota ativa: ativa a revisão
```

**Como ler o diagrama 5.**
- **No painel:** o administrador edita e publica uma revisão, e o servidor monta e certifica o pacote.
- **No app:**
  1. pergunta qual é a revisão publicada e compara com a dele;
  2. baixa os arquivos pelo hash;
  3. confere cada um e guarda o pacote como **preparado**.
- **Ativação:** só no **próximo início do app**, nunca com uma rota ativa.
- **Se algo falha,** o app continua na revisão anterior.
- **O que não muda:** os dados do visitante (Minha feira) **nunca** são alterados por uma revisão.
- **Segurança da conexão:** em produção, só HTTPS. HTTP é aceito apenas para o próprio computador, durante o desenvolvimento.

---

## 10. O servidor (FastAPI)

**Rotas, por área:**

| Área | Prefixo | Exemplos |
|---|---|---|
| API do app | `/api/v1` | `auth/register`, `auth/login`, `me`, `feed/{edição}`, `feed/publicacoes/{id}/curtida`, `metricas/{edição}/eventos`, `assistente/{edição}`, `edicoes/{slug}/publicada/manifest.json`, `pacotes/{hash}/…`, `exhibitors/{id}/publicacoes` |
| Painel Admin | `/admin` | edições e revisões, planta, importação de planilhas, estandes, grafo e alinhamento, validação de rotas, publicação, cadastros, convites e acessos, moderação, dashboard |
| Painel dos Expositores | `/portal` | entrar, dashboard, publicações, vendedores, dados da empresa |

**Execução:**
- `uvicorn` (servidor ASGI) na porta 8010.
- A configuração vem de variáveis de ambiente: banco, chave secreta, pasta de arquivos, SMTP e Gemini.
- Os segredos ficam no `backend/.env`, fora do git.

### 10.1 Painel Administrativo: o que ele faz

1. **Edições e revisões:** criar, duplicar (copia grafo, estandes e associações) e arquivar. Nada é apagado.
2. **Planta:** enviar a imagem.
3. **Planilhas** de expositores e de estandes (CSV ou XLSX):
    - fluxo de envio → mapeamento de colunas → pré-visualização → confirmação **tudo ou nada**;
    - nunca há exclusão automática.
4. **Cópia do grafo e alinhamento:** pontos de referência ligam o nó ao pixel da planta, e uma similaridade é ajustada por mínimos quadrados (escala, rotação e deslocamento), com o erro de cada ponto.
5. **Validação de rotas:** a porta em Python do roteador do app aponta estandes inalcançáveis e partes desconexas.
6. **Publicar no app:** monta o pacote certificado.
7. **Cadastros, convites e acessos:**
    - convite por e-mail para o responsável da empresa;
    - habilitar, suspender, prazos de acesso;
    - pré-cadastro de vendedor.
8. **Moderação do feed:** retirar uma publicação com justificativa. Só o admin libera de volta.
9. **Dashboard:**
    - rotas, navegações, chegadas e taxa de conclusão;
    - favoritos e visitas;
    - ranking de expositores, horários de pico, categorias e feed;
    - filtro por dia da feira.

### 10.2 Painel dos Expositores

- **Responsável:**
  - **Dashboard da empresa:** rotas até o estande, chegadas, favoritos, visitas, curtidas, horários de pico e publicações que trouxeram visitantes.
  - **Publicações:** criar numa tela só, com fotos, publicar, editar, retirar e excluir.
  - **Vendedores:** cadastrar e definir as permissões.
- **Vendedor:** publica pelo **app** com a conta dele. O pré-cadastro feito pelo responsável liga a conta automaticamente quando o e-mail é confirmado.

---

## 11. Contas e segurança

| Tema | Como é feito |
|---|---|
| **Senhas** | Hash **Argon2**. Mínimo de 8 caracteres, máximo de 256. Nunca em texto e nunca em log. |
| **Tokens** (sessão, confirmação de e-mail, troca de senha) | Gerados com `secrets.token_urlsafe(32)`. O banco guarda só o **SHA-256** do token. |
| **Validade** | Sessão do app: 30 dias. Sessão do portal: 8 horas. Código de confirmação: 24 horas. Troca de senha: 1 hora. Sessões revogáveis. |
| **Freio de tentativas** | Login: 5 por e-mail e 20 por IP a cada 15 minutos. Cadastro, confirmação, troca de senha, comentários, assistente e métricas também têm limite. |
| **E-mail confirmado** | Obrigatório para entrar. |
| **Papéis e permissões** | Responsável (tudo) e vendedor (permissões escolhidas: publicar, gerir publicações, ver estatísticas, gerir equipe). Conferidos **no momento da escrita**, com travas de linha. |
| **Painéis web** | Cookie de sessão assinado e proteção CSRF em todos os formulários. |
| **Feed** | O feed, o detalhe da publicação e as fotos **só com login**, no app e no servidor. |
| **Minha feira** | Só com login, num banco separado por conta no celular. |
| **Métricas** | Anônimas: guardam o expositor e um código da jornada, nunca o visitante. |
| **Chave do Gemini** | Só no servidor (`.env`). Nunca no app. |

### Diagrama 6: criar conta e confirmar o e-mail

```mermaid
sequenceDiagram
  actor V as Visitante
  participant App
  participant API
  participant PG as PostgreSQL
  participant M as SMTP (Gmail)
  V->>App: nome, e-mail, senha (≥ 8)
  App->>API: POST /auth/register
  API->>PG: cria conta (senha em Argon2) + token (só o hash)
  API->>M: e-mail "Confirme o seu e-mail" com o código
  API-->>App: 202 (mesma resposta se o e-mail já existir)
  M-->>V: e-mail com o código
  V->>App: cola o código
  App->>API: POST /auth/email/verify
  API->>PG: marca o e-mail como confirmado
  App->>API: POST /auth/login
  API-->>App: token da sessão (guardado no armazenamento seguro)
```

**Como ler o diagrama 6.**
- **Cadastro:** a senha é gravada só como hash Argon2, e o código de confirmação só como hash SHA-256. O código em texto existe apenas dentro do e-mail.
- **Resposta igual:** a resposta do cadastro é a mesma com ou sem conta existente. Isso impede descobrir quem tem conta. Quem já tem conta recebe um aviso por e-mail.
- **Confirmação:** depois de confirmar o e-mail, o login devolve o token. Ele fica no armazenamento seguro e vai no cabeçalho `Authorization: Bearer`.

---

## 12. E-mails

- **Envio:** por **SMTP** (Gmail, STARTTLS na porta 587, com senha de app).
- **Configuração:** em `backend/.env`: `EXPOGO_SMTP_HOST`, `PORT`, `USER`, `PASSWORD`, `FROM` e `SECURITY`.
- **Tipos** (`MailKind`):

| Tipo | Quando | Conteúdo |
|---|---|---|
| Confirmar e-mail | Cadastro no app | Código de 24 horas |
| Conta existente | Cadastro com e-mail já usado | Aviso, sem código |
| Redefinir senha | "Esqueci a senha" | Código de 1 hora |
| Convite do Painel | Admin convida a empresa | Botão **Ativar meu acesso** (link individual) + código de reserva, válido por 7 dias |
| Aviso de vendedor | Responsável cadastra um vendedor | Como entrar no app (sem código nem link) |

- **Formato:** cada mensagem vai em **texto simples e em HTML**.
  - O HTML tem cabeçalho azul-marinho com a **logo embutida** na própria mensagem (`cid:`), título, código em destaque, botão, passos numerados e rodapé.
  - Os dados variáveis (nome da empresa, e-mail) são escapados.
- **Se o SMTP falhar,** a operação é desfeita e a resposta é "tente de novo" (503), sem detalhes do provedor.
- **Nos testes,** um `MemoryMailer` guarda as mensagens em memória, e nada é enviado.

---

## 13. Feed, publicações e métricas

**Publicações:**
- Título (nome interno, só no painel) e **legenda** (o texto que aparece no feed).
- Até **6 fotos** (PNG ou JPEG, até 5 MB e 6000 px por lado), conferidas de verdade com o Pillow.
- Estados: rascunho, publicada e retirada. Todo o histórico é gravado.
- **No app:** reações (curtir, amei, quero ver, parabéns, uau; uma por conta), comentários (com limite por conta), salvos, "Como chegar" (abre a rota até o estande) e "Visitar" (adiciona ou tira das visitas).

**Métricas:**
- **Eventos:**
  - rota solicitada, navegação iniciada e chegada confirmada;
  - visita marcada e desmarcada, favorito adicionado e removido.
- **Envio e gravação:**
  - enviados com a sessão, mas **gravados sem a conta**;
  - `event_id` único evita duplicar quando o lote é reenviado;
  - `journey_id` liga a navegação à chegada, para a **taxa de conclusão**, que só aparece com pelo menos 5 jornadas.
- **"Chegada confirmada"** é o toque em "Cheguei aqui" no último checkpoint, **não prova de presença física**. Os painéis dizem isso na tela.

---

## 14. Assistente "Pergunte ao ExpoGo" (Gemini)

### Diagrama 7: uma pergunta ao assistente

```mermaid
sequenceDiagram
  actor V as Visitante
  participant App
  participant API as Servidor
  participant G as Gemini (Google)
  V->>App: "onde tem luminárias?"
  App->>API: POST /api/v1/assistente/{edição}
  API->>API: limite de 30 perguntas/hora por IP
  API->>API: monta o prompt: regras + base publicada (expositores e POIs)
  API->>G: generateContent (resposta em JSON por esquema)
  G-->>API: { resposta, lugares[código] }
  API->>API: confere cada código contra a base e descarta o que não existe
  API-->>App: texto + lugares válidos
  App-->>V: cartões com "Como chegar"
```

**Como ler o diagrama 7.**
- **Pergunta:** o app manda **só a pergunta**, sem nada da conta, da Minha feira ou de gastos.
- **Prompt:** o servidor junta a pergunta com regras fixas e a **base publicada** da edição. As regras:
  - responder só com a base;
  - não inventar expositor, preço, distância ou posição;
  - não mostrar códigos internos;
  - devolver JSON.
- **Chamada ao Gemini** (`generativelanguage.googleapis.com`):
  - modelo `gemini-3.5-flash`, com reserva no `gemini-3.5-flash-lite`;
  - tempo limite de 8 e 5 segundos;
  - o formato da resposta é imposto por um **esquema JSON**.
- **Conferência:** cada lugar devolvido é **conferido contra a base**, e o que não existe é descartado.
- **O que o assistente não faz:** nunca calcula rota nem afirma onde o visitante está. "Como chegar" usa o roteador normal do app.
- **Exige internet,** mas o resto do app segue offline.
- **Sem chave configurada,** responde 503 em vez de simular uma resposta.

---

## 15. Testes e qualidade

| Onde | Quantidade | Exemplos |
|---|---|---|
| App (`flutter test`) | cerca de 1.950 verificações | Roteador (limites dos 2%, poda, multigrafo, POI não é atalho), cerca de 130 de instruções (lado da curva com eixo Y), sessão de checkpoints, mapa, telas, contas, Minha feira por conta, voz, reações |
| Base real | 4.452 rotas | Varredura oficial (12 origens × 372 expositores) com um *digest*: qualquer mudança de rota, custo ou instrução quebra o teste e precisa ser explicada |
| Servidor (`pytest`) | cerca de 730 | Contas e senhas, convites e acessos, publicações e fotos, feed com login, moderação, métricas e dashboards, pacotes, roteamento em Python, e-mails |

Cada etapa está registrada no `docs/log_desenvolvimento.md`, com "Como testar" e "Resultados".

---

## 16. Ambiente de execução

- **Banco:** `docker compose up -d db` sobe o PostgreSQL (porta 55432).
- **Bancos usados:**
  - `expogo_admin` (principal);
  - `expogo_admin_demo` (demonstração e testes de e-mail);
  - `expogo_apresentacao` (feira simulada);
  - `expogo_admin_test` (testes automatizados).
- **Servidor:** `uvicorn --factory app.main:create_app --port 8010`.
- **App:** `flutter build apk --dart-define=EXPOGO_SYNC_URL=…`. O endereço do servidor é definido no build. No desenvolvimento, `adb reverse tcp:8010 tcp:8010` liga o celular ao computador pelo cabo USB.
- **Migrações:** `alembic upgrade head`, só no banco autorizado.

---

## 17. Limitações conhecidas

- **Sem posição contínua:** o sistema não sabe onde o visitante está entre os checkpoints. Isso é por decisão de projeto: sem GPS nem beacons, afirmar posição seria inventar.
- **Origem declarada:** a origem é informada pelo visitante. Erros são corrigidos pela ajuda ("Errei o caminho") ou pelo primeiro checkpoint que não bate.
- **Peso não é metro:** não há distância nem tempo estimado na tela.
- **Sensores e pedômetro** são evidência auxiliar e experimentais. A tela de câmera/HUD é da estratégia anterior.
- **Serviços que precisam de internet:** a busca por voz e o assistente.
- **Minha feira só no celular:** fica no aparelho, por conta. Ainda não acompanha a conta em outro celular.
- **Desenvolvimento local:** os links dos convites apontam para o computador do servidor. Em produção, o endereço público precisa de HTTPS.
