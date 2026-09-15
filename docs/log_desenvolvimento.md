# Log de Desenvolvimento — ExpoGO

> Registro incremental do desenvolvimento do TCC, para reaproveitamento na
> monografia (capítulos de desenvolvimento e de testes/validação). Nunca
> sobrescrever ou apagar entradas anteriores — apenas acrescentar no final.

---

## Módulo 0 — Verificação de ambiente — 2026-08-25

### O que foi implementado

Nenhuma implementação de código. Executada verificação do ambiente de
desenvolvimento na máquina Windows do autor, conforme
`docs/prompts/Prompt_Modulo_00_Verificacao_Ambiente.md`, antes de iniciar o
Módulo 1 (grafo + A* + tela mínima em Flutter/Dart).

Verificações realizadas (todas somente leitura, sem alterar o sistema):

- `flutter doctor -v` (tentado via Bash e via PowerShell).
- Busca do executável `flutter` no `PATH` e em diretórios comuns de
  instalação (`%LOCALAPPDATA%\flutter`, `C:\flutter`, `C:\src\flutter`,
  `%USERPROFILE%\flutter`, `%USERPROFILE%\dev\flutter`, `C:\tools\flutter`).
- Variáveis de ambiente `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `JAVA_HOME`.
- Presença de Android SDK em diretórios comuns
  (`%LOCALAPPDATA%\Android\Sdk`, `C:\Android\Sdk`).
- Presença do Android Studio (`%LOCALAPPDATA%\Programs\Android Studio`,
  `C:\Program Files\Android\Android Studio`).
- Versão do Git e do VS Code (CLI `code`), como verificação complementar de
  ferramentas de apoio já presentes na máquina.

### Decisões técnicas e por quê

Nenhuma decisão de arquitetura foi tomada nesta etapa — é puramente
diagnóstica. Conforme regra explícita do prompt do Módulo 0, nenhuma
dependência foi instalada nem nenhuma configuração de sistema foi alterada
automaticamente; qualquer ação corretiva fica pendente de decisão do autor.

### Como testar

Reproduzir a verificação com:

```powershell
flutter doctor -v
```

(vai falhar com "termo não reconhecido" até o Flutter SDK estar instalado e
no PATH).

### Resultados dos testes

Ambiente **não está pronto** para o Módulo 1. Resumo do que foi encontrado:

- **Flutter SDK**: não encontrado. Comando `flutter` não reconhecido nem no
  Bash (Git Bash) nem no PowerShell. Não localizado em nenhum diretório
  comum de instalação verificado.
- **Dart SDK**: não verificado separadamente — normalmente é distribuído
  junto ao Flutter SDK; como o Flutter não está instalado, presume-se
  ausente também.
- **Toolchain Android (SDK, licenças)**: `ANDROID_HOME` e
  `ANDROID_SDK_ROOT` não definidos; nenhum diretório de Android SDK
  encontrado nos locais usuais. Android Studio também não encontrado nos
  locais usuais de instalação — portanto as licenças do Android SDK não
  podem ter sido aceitas ainda.
- **Dispositivo/emulador disponível**: não verificável sem o Flutter SDK
  instalado (não há como rodar `flutter devices` ou `flutter emulators`).
- **Ferramentas de apoio já presentes**: Git 2.54.0 (windows.1) e VS Code
  1.134.0 (CLI `code` disponível) — ambos funcionando normalmente.

### Problemas encontrados e como foram resolvidos

Nenhum problema foi corrigido nesta etapa — apenas diagnosticado. Conforme
regra do prompt do Módulo 0, a IA não instalou nem alterou nada; as
pendências abaixo aguardam decisão e execução manual do autor.

### Pendências / próximos passos

Antes de iniciar o Módulo 1, o autor precisa, na máquina de desenvolvimento:

1. Instalar o **Flutter SDK** (inclui o Dart SDK) e adicioná-lo ao `PATH`
   do usuário. Isso não exige permissão de administrador se instalado em
   um diretório do próprio usuário (ex.: `%USERPROFILE%\dev\flutter`), mas
   altera variáveis de ambiente do sistema/usuário.
2. Instalar o **Android Studio** (ou ao menos o **Android SDK Command-line
   Tools**) e definir `ANDROID_HOME`/`ANDROID_SDK_ROOT`. Isso instala
   software e pode exigir permissão administrativa dependendo do local de
   instalação escolhido.
3. Aceitar as **licenças do Android SDK** com `flutter doctor --android-licenses`
   (requer o Flutter e o Android SDK já instalados).
4. Disponibilizar um **dispositivo Android físico** (com depuração USB
   ativada) ou criar um **emulador Android (AVD)** via Android Studio.
5. Após os passos acima, rodar novamente `flutter doctor -v` para
   confirmar que o ambiente está pronto, e então reexecutar esta
   verificação (ou seguir diretamente para o Módulo 1).

Nenhuma dessas ações foi executada automaticamente — aguardando decisão do
autor sobre como e onde instalar cada componente.

---

## Módulo 0 — Verificação de ambiente (conclusão) — 2026-08-25

### O que foi implementado

Nenhuma implementação de código. Conclusão da verificação de ambiente
iniciada na entrada anterior, após o autor instalar as dependências
faltantes. Ações realizadas nesta etapa:

- Instalação do Flutter SDK via extensão Flutter do VS Code (SDK instalado
  em `C:\Users\Alexsandro\Downloads\flutter`).
- Instalação do Android Studio pelo autor (instalação padrão/"Standard"),
  que provisionou o Android SDK em
  `C:\Users\Alexsandro\AppData\Local\Android\sdk`.
- Instalação do componente **Android SDK Command-line Tools (latest)** via
  SDK Manager do Android Studio (estava faltando na primeira checagem).
  Após essa instalação, `flutter doctor -v` passou a detectar corretamente
  a plataforma `android-37.0` e o `build-tools 36.0.0`.
  Cuidado: caso volte a acontecer, provavelmente a versão do build-tools/
  platform vai divergir do valor aqui.
- Tentativa de aceitar as licenças do Android SDK via
  `flutter doctor --android-licenses`: o próprio Flutter reportou "Warning:
  The --licenses option is no longer needed", pois o `cmdline-tools`
  instalado já usa a nova ferramenta **Android CLI** (substituta do
  `sdkmanager` clássico). Foi confirmado manualmente que
  `sdk\licenses\android-sdk-license` já existe em disco — a licença
  principal está de fato aceita.
- Conexão de um dispositivo físico Android via USB (depuração USB ativada
  pelo autor). Reconhecido pelo Flutter como `2409BRN2CA`, Android 16 (API
  36), arquitetura `android-arm64`.

### Decisões técnicas e por quê

Optou-se por usar um **dispositivo físico** em vez de criar um emulador
Android, para evitar o download de uma imagem de sistema (não havia nenhuma
`system-image` instalada — apenas `platform-tools` e `platforms/android-37.0`
— o que exigiria alguns GB de download). Essa decisão foi confirmada
explicitamente com o autor antes de prosseguir. Fica como possível trabalho
futuro configurar também um emulador, caso seja útil para testes sem o
aparelho físico em mãos.

### Como testar

```powershell
flutter doctor -v
flutter devices
```

### Resultados dos testes

`flutter doctor -v` reporta o ambiente funcional para o Módulo 1, com 2
avisos não bloqueantes:

- **Flutter** (3.47.1, stable) — OK.
- **Windows Version** — OK.
- **Android toolchain** — SDK, platform-tools, build-tools, emulator CLI e
  Java (JDK embutido no Android Studio) detectados. Único aviso: "Android
  license status unknown" — considerado um falso positivo do `flutter
  doctor` (ver decisão acima), já que o arquivo de licença existe em disco
  e o próprio Flutter afirma que `--licenses` não é mais necessário com a
  ferramenta nova.
- **Chrome** — OK (não relevante ao escopo do MVP).
- **Visual Studio (C++ desktop)** — incompleto (falta workload "Desktop
  development with C++"). Não bloqueia o MVP, que tem Android como
  plataforma principal (`CLAUDE.md`, seção 5) — não será instalado a menos
  que o projeto passe a exigir build Windows desktop nativo.
- **Connected device** — 4 dispositivos disponíveis, incluindo o celular
  físico `2409BRN2CA` (Android 16, API 36) e a plataforma desktop/web
  (irrelevantes ao MVP, mas não atrapalham).

`flutter devices` confirma o celular físico reconhecido e pronto para
`flutter run`.

### Problemas encontrados e como foram resolvidos

1. **`cmdline-tools component is missing`**: a instalação padrão do Android
   Studio não incluiu esse componente por padrão. Resolvido instalando-o
   manualmente pelo SDK Manager (aba "SDK Tools").
2. **Aceitação de licenças via `--android-licenses` não funcionou como
   esperado**: o comando não apresentou os prompts interativos de
   aceite (`y/N`) porque o `cmdline-tools` mais recente substituiu o
   `sdkmanager` pela nova ferramenta Android CLI, que gerencia licenças de
   forma diferente. Resolvido verificando diretamente a existência do
   arquivo `android-sdk-license` em
   `C:\Users\Alexsandro\AppData\Local\Android\sdk\licenses\`, confirmando
   que a licença principal já estava aceita. O aviso "Android license
   status unknown" no `flutter doctor` permanece como um falso positivo
   conhecido dessa combinação de versões (Flutter 3.47.1 + Android CLI
   novo) — não impede build nem execução do app.

### Pendências / próximos passos

- Nenhum emulador Android foi configurado (uso de dispositivo físico foi a
  opção escolhida). Se for necessário testar sem o aparelho físico
  disponível, será preciso instalar uma `system-image` e criar um AVD
  (`flutter emulators --create`), o que ainda não foi feito.
- Ambiente considerado **pronto para o Módulo 1** (grafo + A* + tela mínima
  em Flutter/Dart). Próxima etapa: seguir o prompt do Módulo 1, sem pular
  etapas, conforme `CLAUDE.md` (seção 23).

---

## Módulo 1 — Projeto Flutter + Grafo + A* local — 2026-08-26

### O que foi implementado

Criação do projeto Flutter `expogo` (nome do app **ExpoGo**) e implementação
completa do escopo do Módulo 1, conforme
`docs/prompts/01_grafo_astar.md`:

- **Projeto Flutter**: criado com `flutter create --org com.expogo
  --project-name expogo .`, na raiz do repositório. Application ID Android:
  `com.expogo.expogo`.
- **Estrutura de pastas** (`lib/`), conforme seção 22 do `CLAUDE.md`:
  - `lib/core/app_constants.dart` — constante `AppConstants.appName`.
  - `lib/domain/graph/` — modelo puro do grafo, sem dependência de Flutter:
    `graph_node.dart` (`GraphNode`, enum `GraphNodeType`), `graph_edge.dart`
    (`GraphEdge`, aresta não-direcionada com `distanceMeters` cadastrado),
    `navigable_graph.dart` (`NavigableGraph`, agrega nós/arestas e expõe
    `edgesFrom(nodeId)`).
  - `lib/domain/routing/` — `route_result.dart` (sealed class `RouteResult`
    com `RouteFound`/`RouteNotFound`) e `astar.dart` (`AStarRouter`,
    algoritmo A* usando `package:collection`'s `HeapPriorityQueue`).
  - `lib/data/fixtures/sample_corridor_graph.dart` — grafo de exemplo fixo
    (`SampleCorridorGraph`), 7 nós (2 cruzamentos) simulando um trecho
    simplificado de corredor da UNIP.
  - `lib/features/route_planner/route_planner_screen.dart` — tela mínima
    (`RoutePlannerScreen`) com dois dropdowns (origem/destino), botão
    "Calcular rota" e exibição do caminho + distância total.
  - `lib/main.dart` — atualizado para abrir `RoutePlannerScreen` como tela
    inicial, título do app via `AppConstants.appName`.
- **Dependência adicionada**: `collection: ^1.19.1` (fila de prioridade do
  A*).
- **Testes automatizados**:
  - `test/domain/routing/astar_test.dart` — cobre os 5 casos exigidos pelo
    critério de aceite: rota direta, rota com nós intermediários, ausência
    de aresta direta (caminho alternativo), destino inalcançável (grafo
    com componente desconexo, sem exceção) e cálculo correto da distância
    total.
  - `test/widget_test.dart` — substituído o teste padrão do template
    (contador) por um smoke test da `RoutePlannerScreen` real: abre o app,
    toca em "Calcular rota" e verifica que a distância e o caminho
    aparecem na tela.

### Decisões técnicas e por quê

- **`NavigableGraph` em vez de `Graph`**: nome mais específico para deixar
  explícito, já no tipo, que ele representa apenas conexões fisicamente
  possíveis (RF07/RN17) — evita que o nome genérico "Graph" sugira que
  aceitaria qualquer aresta, inclusive uma marcada como "não navegável".
- **Arestas não-direcionadas** (`GraphEdge.nodeAId`/`nodeBId`, sem
  direção): fisicamente, se é possível andar de A até B em um corredor, é
  possível andar de volta. Simplifica o modelo do MVP; nada nos requisitos
  pede arestas de mão única.
- **`RouteResult` como sealed class** (Dart 3), com `RouteFound` e
  `RouteNotFound`: torna o caso "sem rota" parte do tipo de retorno, não
  uma exceção nem um valor nulo — atende diretamente RF09.1 ("nunca uma
  exceção não tratada") e facilita o uso exaustivo de `switch` na UI.
- **`package:collection` (`HeapPriorityQueue`) para o A***: evita
  reimplementar uma fila de prioridade à mão; é uma dependência mantida
  pelo próprio time do Dart, de baixo risco. Heurística euclidiana é
  admissível porque nenhuma aresta cadastrada pode ter distância real
  menor que a distância em linha reta entre os nós que conecta (ver
  `CLAUDE.md`, seção 8).
- **Grafo de exemplo com 7 nós / 2 cruzamentos, sem aresta direta entre a
  porta principal e a praça de alimentação**: deliberado, para que o teste
  de "conexão direta inexistente" (item 4 do critério de aceite) use o
  próprio grafo de exemplo, sem precisar de um grafo especial só para esse
  caso.
- **`ndkVersion` fixado manualmente em `android/app/build.gradle.kts`**
  (`"30.0.16138531"`, versão já instalada localmente) em vez do padrão do
  template Flutter (`flutter.ndkVersion`, que pede `28.2.13676358`): ver
  detalhes na seção "Problemas encontrados" abaixo. O projeto não usa
  código nativo/NDK (nem está previsto usar — sensores, câmera e pedômetro
  no Flutter usam Platform Channels em Kotlin, não NDK), então a versão
  exata da NDK é irrelevante para a build atual.

### Como testar

```powershell
flutter analyze
flutter test
flutter run -d <id-do-dispositivo>   # ex.: celular físico Android
```

Na tela do app: escolher Origem e Destino nos dropdowns, tocar em
"Calcular rota" e conferir o caminho (lista de nós) e a distância total
exibidos.

### Resultados dos testes

- `flutter analyze`: **nenhum problema encontrado**.
- `flutter test`: **5 de 5 testes passaram** (4 casos do A* + 1 smoke test
  de widget).
- `flutter run` no celular físico (`2409BRN2CA`, Android 16 / API 36):
  app instalado e executado com sucesso após os ajustes descritos abaixo.
  Validado manualmente pelo autor: os dois dropdowns aparecem
  corretamente, e ao tocar em "Calcular rota" o caminho e a distância
  total são exibidos na tela.

### Problemas encontrados e como foram resolvidos

1. **Build Android falhava com `sdkmanager.bat` travando**
   (`NTSTATUS 0xC0000409`, estouro de buffer) ao tentar auto-baixar a NDK
   na versão padrão do template (`flutter.ndkVersion` =
   `28.2.13676358`). Causa: a versão do Android SDK Command-line Tools
   instalada nesta máquina substitui o `sdkmanager` clássico por uma nova
   ferramenta ("Android CLI"), e o shim de compatibilidade
   `sdkmanager.bat` está instável quando chamado programaticamente pelo
   Gradle. **Resolvido** instalando a NDK manualmente pelo SDK Manager do
   Android Studio (versão `30.0.16138531` ficou disponível localmente) e
   fixando essa versão exata em `ndkVersion` no
   `android/app/build.gradle.kts`, evitando que o Gradle precise chamar o
   `sdkmanager.bat` para a NDK.
   **Risco conhecido para o futuro**: esse mesmo travamento pode se
   repetir se algum módulo futuro (ex.: um novo plugin) exigir um
   componente do SDK (platform, build-tools etc.) que ainda não esteja
   instalado localmente, pois o Gradle tentaria de novo baixar via
   `sdkmanager.bat`. Mitigação recomendada: sempre que aparecer um erro
   parecido, instalar o componente faltante manualmente pelo SDK Manager
   do Android Studio (interface gráfica, não usa o `sdkmanager.bat`) antes
   de rodar `flutter run` de novo, em vez de deixar o Gradle tentar
   auto-baixar.
   Durante essa mesma tentativa de build, o Gradle também precisou baixar
   sozinho (com sucesso, sem travar) o **Android SDK Platform 36**, que
   não estava instalado — esse download específico não apresentou o
   mesmo problema.
2. **`INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`** ao
   instalar o APK no celular físico via `adb`. Causa: a opção "Instalar
   via USB" nas Opções do desenvolvedor do Android estava desativada.
   **Resolvido** pelo autor ativando essa opção diretamente no aparelho.

### Pendências / próximos passos

- Nenhuma pendência dentro do escopo do Módulo 1 — critério de aceite
  cumprido integralmente (testes passando, `flutter run` funcional no
  Android físico, código do grafo/A* isolado de widgets Flutter).
- Próxima etapa (Módulo 2, quando solicitado explicitamente): SQLite local
  (persistir grafo, expositores, categorias), conforme ordem definida no
  `CLAUDE.md` (seção 23). Não iniciar sem confirmação explícita.

---

## Módulo 2 — Persistência local com SQLite — 2026-08-27

### O que foi implementado

Implementação completa do escopo do Módulo 2, conforme
`docs/prompts/02_sqlite.md`:

- **Dependências**: `sqflite` e `path` (dependencies); `sqflite_common_ffi`
  (dev_dependency, para testes de banco sem dispositivo/emulador).
- **Modelos de domínio novos** (Dart puro, sem Flutter), em
  `lib/domain/catalog/`: `Expositor` (id, name, accessNodeId) e
  `Categoria` (id, name).
- **Schema SQLite** (`lib/data/db/app_database.dart`, classe
  `AppDatabase`): tabelas `nodes`, `edges` (com `ativo` para bloqueio
  temporário, nunca para "não navegável"), `categorias`, `expositores` e
  `expositor_categorias` (associação N:N). `PRAGMA foreign_keys = ON`
  aplicado via `onConfigure` (roda antes de `onCreate`/`onOpen`, inclusive
  em reconexões).
- **Repositórios** (`lib/data/repositories/`): `GraphRepository`
  (insere/lê `GraphNode`/`GraphEdge`, reconstrói `NavigableGraph`,
  filtrando arestas com `ativo = 0` na própria query) e
  `ExpositorRepository` (insere/lê `Expositor`/`Categoria`, associação N:N,
  busca por nome via `LIKE`).
- **Seed idempotente** (`lib/data/db/corridor_seeder.dart`, classe
  `CorridorSeeder`): reaproveita `SampleCorridorGraph` (Módulo 1) para
  popular nós/arestas, mais 2 expositores de exemplo (associados aos nós
  de acesso já existentes no grafo) e 1 categoria. Verifica `COUNT(*)` em
  `nodes` antes de popular — só roda se o banco estiver vazio.
- **`lib/main.dart`**: `main()` agora é assíncrono; abre o banco (via
  `getDatabasesPath()` + `sqflite`), roda o seed, e injeta a `Database` no
  `ExpoGoApp` (novo parâmetro obrigatório).
- **`RoutePlannerScreen`**: recebe a `Database` por parâmetro; carrega o
  `NavigableGraph` via `GraphRepository.loadGraph()` de forma assíncrona
  (mostra `CircularProgressIndicator` enquanto carrega). Nenhuma outra
  mudança visual — dropdowns, botão e exibição de rota idênticos ao
  Módulo 1.
- **Testes novos**:
  - `test/data/repositories/graph_repository_test.dart` — round-trip
    nó/aresta, exclusão de arestas `ativo = false` do grafo reconstruído
    (com confirmação de que o A* não as usa), rejeição de aresta
    apontando para nó inexistente (FK), e comparação da rota calculada a
    partir do grafo do seed com o resultado esperado do Módulo 1 (mesmo
    caminho, mesma distância total).
  - `test/data/repositories/expositor_repository_test.dart` — round-trip
    de expositor, busca por nome parcial (RF05), rejeição de
    `node_acesso_id` inexistente (FK).
  - `test/data/db/corridor_seeder_test.dart` — seed rodado duas vezes não
    duplica linhas em nenhuma tabela.
  - `test/widget_test.dart` — atualizado para abrir um banco em memória
    (`sqflite_common_ffi`) e validar a tela ponta a ponta como no Módulo 1.
  - Todos os testes de persistência usam banco em memória isolado por
    teste (`setUp`/`tearDown` abrindo e fechando uma conexão nova), sem
    depender de ordem de execução.

### Decisões técnicas e por quê

- **Arestas continuam não-direcionadas ao persistir**: o Módulo 1 já
  define esse comportamento explicitamente (comentário em
  `navigable_graph.dart`: "As arestas são não-direcionadas"). `node_a_id`/
  `node_b_id` no schema são apenas armazenamento das duas pontas — sem
  significado de direção — preservando o comportamento existente sem
  decidir nada novo sobre isso.
- **`id` de `edges` como `INTEGER PRIMARY KEY AUTOINCREMENT`**: o domínio
  `GraphEdge` não tem (nem precisa ter) um id próprio — é só um par de nós
  mais uma distância. O id da tabela existe só para a tabela ter uma chave
  primária; o repositório não expõe esse id de volta ao domínio.
- **Seed idempotente por contagem de linhas** (`COUNT(*) FROM nodes`),
  em vez de `INSERT OR IGNORE`: mais simples de raciocinar (uma checagem
  no início, tudo ou nada) e suficiente para o caso de uso (o seed só
  roda uma vez, na primeira abertura do app).
- **`GraphRepository.loadGraph()` filtra `ativo = 1` na própria query**
  SQL, em vez de carregar tudo e filtrar em Dart: garante, por construção,
  que uma aresta bloqueada nunca chega a existir no `NavigableGraph`
  entregue ao A* — não depende de nenhum código externo lembrar de
  filtrar.
- **Dois expositores de exemplo no seed, associados aos nós
  `acesso_expositor_12`/`acesso_expositor_45`** (já existentes no grafo do
  Módulo 1): exercita a FK de `expositores.node_acesso_id` e a tabela de
  associação `expositor_categorias` sem inventar dados desconexos do
  grafo de exemplo.

### Como testar

```powershell
flutter analyze
flutter test
flutter run -d <id-do-dispositivo>   # ex.: celular físico Android
```

Na tela do app: os dropdowns de Origem/Destino (agora carregados do
SQLite) e o botão "Calcular rota" devem se comportar exatamente como no
Módulo 1.

### Resultados dos testes

- `flutter analyze`: nenhum problema encontrado.
- `flutter test`: **13 testes passaram** (4 do A* já existentes do Módulo
  1, 4 do `GraphRepository`, 3 do `ExpositorRepository`, 1 do seed, 1
  smoke test de widget).
- `flutter run` no celular físico (`2409BRN2CA`, Android 16 / API 36):
  app compilado, instalado e executado com sucesso, lendo o grafo do
  SQLite. Validado manualmente pelo autor: dropdowns e cálculo de rota
  continuam idênticos ao Módulo 1.

### Problemas encontrados e como foram resolvidos

1. **`flutter test` travava indefinidamente** ao rodar o teste de widget
   junto com os testes de repositório. Isolado com um script Dart mínimo
   (`dart run`, fora do `flutter test`) que a versão do pacote `sqlite3`
   resolvida neste projeto (3.5.2) usa o mecanismo novo de **native
   assets/build hooks** do Dart (compila/obtém a biblioteca nativa do
   SQLite automaticamente na primeira execução, via
   `native_toolchain_c`/`code_assets`) em vez do antigo
   `DynamicLibrary.open('sqlite3.dll')` manual — isso funcionou
   normalmente via `dart run`. O travamento real acontecia só dentro de
   `testWidgets` (`test/widget_test.dart`): `databaseFactoryFfi` (usado
   nos testes de repositório) executa cada operação de banco numa
   *isolate* separada, e essa comunicação entre isolates trava dentro da
   zona de tempo "fake" que `pumpAndSettle` usa para simular o passar do
   tempo. **Resolvido** usando `databaseFactoryFfiNoIsolate` (em vez de
   `databaseFactoryFfi`) especificamente em `test/widget_test.dart` — os
   testes de repositório continuam com `databaseFactoryFfi` normalmente,
   já que rodam como `test()` puro, sem essa zona especial.
   **Risco conhecido para o futuro**: qualquer novo teste que combine
   `testWidgets`/`pumpAndSettle` com `sqflite_common_ffi` precisa usar
   `databaseFactoryFfiNoIsolate`, não `databaseFactoryFfi`.
2. **Conexão com o celular caiu durante a primeira validação manual**
   (`Lost connection to device`, sem nenhum erro do app) — USB solto ou
   tela bloqueada. **Resolvido** reconectando o cabo/desbloqueando a tela
   e rodando `flutter run` de novo; não é um problema de código.

### Pendências / próximos passos

- Nenhuma pendência dentro do escopo do Módulo 2 — critério de aceite
  cumprido integralmente (testes passando via `sqflite_common_ffi` sem
  dispositivo, `flutter run` funcional no Android físico lendo do SQLite,
  A* inalterado).
- Próxima etapa (Módulo 3, quando solicitado explicitamente): câmera +
  HUD direcional, conforme ordem definida no `CLAUDE.md` (seção 23). Não
  iniciar sem confirmação explícita.

---

## Módulo 3 — Câmera + HUD direcional — 2026-08-28

### O que foi implementado

Implementação completa do escopo do Módulo 3, conforme
`docs/prompts/03_camera_hud.md`:

- **Dependência**: `camera: ^0.12.0+2` (via `flutter pub add camera`).
- **Permissões Android** (`android/app/src/main/AndroidManifest.xml`):
  `<uses-permission android:name="android.permission.CAMERA" />` e duas
  `<uses-feature>` (câmera e autofoco) com `required="false"`, para não
  impedir a instalação em um aparelho sem câmera — o app trata esse caso em
  tempo de execução (ver item de tela abaixo) em vez de bloquear na loja.
- **Convenção de coordenadas** (item 2 do prompt): não havia convenção
  explícita anterior nos Módulos 1/2 além de "`x`/`y` em metros, plano
  local" — nenhum conflito foi encontrado no código nem em
  `docs/requisitos_v2.md`. Adotado plano cartesiano com `+x` para a direita
  e `+y` para cima, documentado em comentário em
  `lib/domain/navigation/navigation_instruction_deriver.dart`.
- **Domínio novo** (Dart puro, sem Flutter), em `lib/domain/navigation/`:
  - `navigation_instruction_type.dart` — enum `NavigationInstructionType`
    (`start`, `straight`, `turnLeft`, `turnRight`, `arrived`), sem nenhum
    texto associado.
  - `navigation_instruction.dart` — `NavigationInstruction` (tipo + nó do
    caminho em que ocorre).
  - `navigation_constants.dart` — `NavigationConstants.turnAngleThresholdDegrees`
    (30°), constante nomeada usada para decidir entre `straight` e
    `turnLeft`/`turnRight` (RNF13).
  - `navigation_instruction_deriver.dart` — `NavigationInstructionDeriver`,
    deriva a lista de instruções a partir do caminho ordenado do A*,
    calculando o rumo de cada trecho com `atan2(dy, dx)` e comparando o
    ângulo de entrada com o de saída em cada nó intermediário.
- **Tela de navegação** (`lib/features/navigation/navigation_screen.dart`):
  `NavigationScreen`, câmera em tela cheia (preferindo
  `CameraLensDirection.back`, com fallback para a primeira câmera
  disponível) com HUD sobreposto (seta rotacionada + texto, derivados do
  tipo de instrução só na camada de apresentação — nunca no domínio),
  botão "Próximo" para avanço manual, e tela de "Você chegou ao destino"
  com botão "Encerrar navegação". Erros de câmera (permissão negada,
  câmera indisponível, falha de inicialização) são capturados
  (`CameraException` e `catch` genérico) e exibidos como mensagem clara com
  botão "Voltar", sem exceção não tratada.
- **Integração com a tela existente**
  (`lib/features/route_planner/route_planner_screen.dart`): botão "Iniciar
  navegação" exibido após uma rota (`RouteFound`) ser calculada, que deriva
  as instruções via `NavigationInstructionDeriver` e navega para
  `NavigationScreen`.
- **Testes automatizados** (`test/domain/navigation/navigation_instruction_deriver_test.dart`):
  trecho reto (`straight`), curva à esquerda (`turnLeft`), curva à direita
  (`turnRight`), rota mínima de dois nós (`[start, arrived]`, sem curva no
  meio), rota de um único nó (origem igual ao destino) e caminho vazio —
  os dois últimos como casos extras de robustez além do exigido pelo
  prompt, para garantir que nenhum índice inexistente seja acessado.

### Decisões técnicas e por quê

- **`NavigationInstructionType` separado do texto exibido**: o tipo de
  domínio não sabe nada sobre "Vire à direita" — essa tradução vive em uma
  função privada (`_instructionText`) na camada de apresentação
  (`navigation_screen.dart`), conforme exigido no item 3 do prompt.
- **Limiar de curva como constante nomeada** (`NavigationConstants.turnAngleThresholdDegrees = 30`),
  em vez de configurável em tempo de execução: o prompt (item 4) só exige
  que não seja um número mágico espalhado pelo código, não que seja
  ajustável pelo usuário ainda.
- **Ângulo de curva via diferença de rumo (`atan2`) entre o trecho anterior
  e o próximo**, normalizado para `(-180°, 180°]`: um aumento do ângulo
  (sentido anti-horário) é tratado como curva à esquerda, na convenção
  `+x` direita / `+y` cima adotada — fisicamente consistente (uma pessoa
  andando no eixo `+x` que passa a andar no eixo `+y` girou para a
  esquerda).
- **Fallback para a primeira câmera disponível quando não há câmera
  traseira**: o prompt pede preferência pela traseira, não exclusividade —
  um aparelho só com câmera frontal ainda consegue abrir a tela em vez de
  ficar bloqueado.
- **`uses-feature` com `required="false"`** no manifesto Android: mantém a
  instalabilidade do app em aparelhos sem câmera (o cenário já é tratado
  com mensagem de erro em tempo de execução), em vez de excluir esses
  aparelhos na Play Store — mais alinhado com "trata de forma segura" do
  que com "exige hardware específico para instalar".

### Como testar

```powershell
flutter analyze
flutter test
flutter run -d <id-do-dispositivo>   # ex.: celular físico Android
```

Na tela do Módulo 1/2: calcular uma rota e tocar em "Iniciar navegação";
na tela de navegação, tocar em "Próximo" repetidamente até "Você chegou ao
destino" e tocar em "Encerrar navegação".

### Resultados dos testes

- `flutter analyze`: nenhum problema encontrado.
- `flutter test`: **19 testes passaram** (13 já existentes dos Módulos 1/2
  + 6 novos de `NavigationInstructionDeriver`: trecho reto, curva à
  esquerda, curva à direita, rota mínima de dois nós, rota de nó único,
  caminho vazio).
- **Validação manual no celular físico** (`2409BRN2CA`, Android 16 / API
  36), feita pelo autor (a IA não conseguiu interagir diretamente com a
  tela — ver "Problemas encontrados", item 2):
  - Rota calculada (Porta Principal → Porta Fundos, 40 m, 5 nós) e botão
    "Iniciar navegação" tocado com sucesso.
  - Permissão de câmera **negada** de propósito (via Ajustes do Android,
    já que o sistema só pergunta uma vez por padrão): confirmado que
    aparece mensagem de erro clara na tela, sem travar o app.
  - Permissão de câmera **aceita**: a câmera abre em tela cheia com o HUD
    sobreposto (seta + texto).
  - Botão "Próximo" tocado repetidamente: confirmado que a seta gira
    corretamente conforme a instrução (reto/esquerda/direita) e o texto
    muda junto.
  - Ao alcançar a última instrução: confirmado que aparece "Você chegou ao
    destino", e o botão de encerrar volta para a tela de rota.

### Problemas encontrados e como foram resolvidos

1. **Botão "Iniciar navegação" ficava parcialmente coberto pela barra de
   navegação do Android (botões de voltar/início/recentes)**, encontrado
   pelo autor na primeira validação manual. Causa: a tela
   `RoutePlannerScreen` (Módulo 1/2) nunca teve um `SafeArea` — isso não
   era visível antes porque o conteúdo terminava em uma lista rolável
   (`Expanded`) sem nada fixo abaixo dela; o novo botão "Iniciar
   navegação", adicionado logo depois do `Expanded` neste módulo, passou a
   ser o elemento mais baixo da tela e caiu exatamente sobre a área da
   barra de navegação do sistema (aparelho Android 16 com navegação por
   3 botões). **Resolvido** envolvendo o `Padding` do corpo da tela em um
   `SafeArea`. Confirmado visualmente (screenshot via `adb screencap`)
   antes e depois do fix, e depois confirmado pelo autor no aparelho. A
   tela `NavigationScreen` (nova, deste módulo) já nasceu com `SafeArea`
   corretamente e não apresentou esse problema.
2. **Não foi possível a IA interagir diretamente com a tela do aparelho
   físico** para validar de ponta a ponta sozinha: `adb shell input tap` e
   `input keyevent` retornaram
   `SecurityException: Injecting input events requires... INJECT_EVENTS
   permission` — este aparelho bloqueia injeção de eventos de toque via
   ADB por política de segurança do fabricante/Android. A IA conseguiu
   usar `adb screencap` (leitura de tela) normalmente para diagnosticar o
   problema acima, mas toda a interação (toques, aceitar/negar permissão)
   precisou ser feita manualmente pelo autor, com a IA orientando os
   passos e conferindo screenshots entre eles.
3. **Conexão USB com o celular caiu algumas vezes durante a sessão**
   (`Lost connection to device`), o mesmo problema transitório já
   documentado no Módulo 2 — resolvido reconectando; não chegou a afetar o
   app já instalado no aparelho, só a sessão de hot-reload do `flutter
   run`.

### Pendências / próximos passos

- Nenhuma pendência dentro do escopo do Módulo 3 — critério de aceite
  cumprido integralmente (testes automatizados passando, fluxo completo
  validado manualmente no Android físico, incluindo os cenários de erro de
  permissão).
- O fix do `SafeArea` também beneficia a tela do Módulo 1/2 de forma geral
  (não só o botão novo), mas não foi feita nenhuma outra alteração visual
  nessa tela além do necessário para o botão "Iniciar navegação".
- Próxima etapa (Módulo 4, quando solicitado explicitamente): sensores
  (orientação relativa) + pedômetro, conforme ordem definida no
  `CLAUDE.md` (seção 23). Não iniciar sem confirmação explícita.

---

## Módulo 4 — Sensores (orientação relativa) + pedômetro — 2026-08-30

### O que foi implementado

Implementação completa do escopo do Módulo 4, conforme
`docs/prompts/04_sensores_pedometro.md`:

- **Dependências**: `sensors_plus`, `pedometer`, `permission_handler`.
- **Sensor de rotação — Platform Channel nativo em Kotlin**
  (`android/app/src/main/kotlin/com/expogo/expogo/MainActivity.kt`):
  antes de escrever qualquer código, o código-fonte do pacote
  `sensors_plus` (7.1.0) foi inspecionado diretamente — ele expõe apenas
  acelerômetro, giroscópio, magnetômetro, acelerômetro sem gravidade e
  barômetro; **não expõe rotation vector nem game rotation vector**. Por
  isso foi implementado um `EventChannel` nativo (`expogo/orientation_sensor`)
  que lê `Sensor.TYPE_GAME_ROTATION_VECTOR` diretamente via
  `SensorManager` do Android (sem referência geomagnética, conforme
  CLAUDE.md seção 5 e RN13) e converte o rotation vector em um ângulo de
  rumo (heading) em graus.
  - **Conversão do quaternion para ângulo**: em vez de usar
    `SensorManager.getOrientation()`/`remapCoordinateSystem()` (a
    abordagem "padrão" de tutoriais), a conversão foi derivada
    diretamente da matriz de rotação (`getRotationMatrixFromVector`),
    porque `getOrientation()` assume o aparelho deitado (tela para cima)
    e fica numericamente instável perto de 90° de inclinação — exatamente
    a inclinação do ExpoGo usado na vertical (RN19/CLAUDE.md 12.1). A 3ª
    coluna da matriz de rotação representa, no referencial do sensor, a
    direção do eixo Z do aparelho (que aponta para fora da tela, para
    quem segura); como a câmera traseira (direção de deslocamento) é o
    eixo **-Z**, o rumo é `atan2(-R[2], -R[5])`, normalizado para
    `[0°, 360°)`. Essa derivação foi verificada matematicamente com dois
    casos de referência (apontando para a referência do sensor → 0°;
    girado 90° a partir dela → 90°) antes de ser usada, e documentada em
    comentário extenso no próprio `MainActivity.kt`.
- **Domínio novo** (Dart puro, sem Flutter), em `lib/domain/sensors/`:
  - `sensor_constants.dart` — `SensorConstants.metersPerStep` (0.7m,
    constante nomeada e configurável).
  - `orientation_calibration.dart` — `OrientationCalibration`: calibração
    explícita (RF11) e cálculo do ângulo relativo, com normalização
    correta do cruzamento 0°/360° nos dois sentidos. Nunca calibra
    sozinha.
  - `heading_convention.dart` — `compassAngleToMathAngle`: converte o
    ângulo relativo do sensor (convenção de bússola) para a convenção
    matemática do grafo/`NavigationInstructionDeriver`. Adicionada depois
    de o autor identificar, antes de fechar o módulo, que as duas
    convenções têm sinal oposto — ver "Problemas encontrados", item 6.
  - `step_session.dart` — `StepSession`: baseline da contagem bruta de
    passos, passos da sessão (`contagem_atual − baseline`), tratamento de
    reset do contador do sistema (nova baseline em vez de valor negativo),
    e conversão para distância estimada.
- **Camada de dados**, em `lib/data/sensors/`:
  - `native_orientation_source.dart` — envolve o `EventChannel` nativo
    como `Stream<double>` de rumo bruto.
  - `pedometer_source.dart` — solicita a permissão
    `ACTIVITY_RECOGNITION` (`permission_handler`) e expõe
    `Pedometer.stepCountStream` como `Stream<int>` de contagem bruta.
- **Permissões Android** (`android/app/src/main/AndroidManifest.xml`):
  `android.permission.ACTIVITY_RECOGNITION` (necessária a partir do
  Android 10 para o sensor de passos).
- **Tela de calibração inicial explícita** (RF11)
  (`lib/features/calibration/calibration_screen.dart`): mostra "Aponte o
  celular na direção de: <nome do nó de origem da rota>" e um botão
  "Calibrar". A leitura de rumo bruto e a contagem bruta de passos no
  momento do toque em "Calibrar" viram, respectivamente, a referência zero
  da orientação e a baseline da sessão de passos. Trata explicitamente
  sensor de orientação indisponível (mensagem + opção "Continuar sem
  calibrar") e permissão de passos negada (mensagem, sem bloquear o
  fluxo).
- **Painel de diagnóstico** (Módulo 4, item 5), sobreposto no canto
  superior esquerdo da tela de navegação (`lib/features/navigation/navigation_screen.dart`,
  `_SensorDiagnosticsPanel`): mostra em tempo real o ângulo relativo desde
  a calibração e a distância estimada por passos, com estados distintos
  para "calibrando…"/"—" (ainda sem leitura) e "indisponível" (sensor
  genuinamente ausente ou permissão negada).
- **Fluxo conectado**: `RoutePlannerScreen` → `CalibrationScreen` →
  `NavigationScreen` (antes ia direto para `NavigationScreen`, criado no
  Módulo 3). A lógica de instruções do Módulo 3
  (`NavigationInstructionDeriver`) e o A* não foram alterados.
- **Testes automatizados**:
  - `test/domain/sensors/orientation_calibration_test.dart` — calibração
    seguida de leitura igual (0°), diferença simples, normalização do
    cruzamento 0°/360° nos dois sentidos (350°→10° ≈ +20°; 10°→350° ≈
    -20°), e recalibração.
  - `test/domain/sensors/step_session_test.dart` — baseline inicial (0
    passos), incremento após a baseline, valor padrão de `metersPerStep`,
    e reset do contador do sistema sem distância negativa.

### Decisões técnicas e por quê

- **Platform Channel nativo em vez de forçar o uso de `sensors_plus`**:
  decisão direta do item 1 do prompt — o pacote simplesmente não expõe o
  sensor necessário (verificado no código-fonte, não por tentativa e
  erro). `sensors_plus` continua como dependência declarada (o prompt pede
  explicitamente para adicioná-la e só usar o Platform Channel "se o
  pacote não expuser isso diretamente"), mesmo não sendo usada para o
  rotation vector especificamente.
- **`atan2` sobre a matriz de rotação em vez de
  `getOrientation`/`remapCoordinateSystem`**: ver derivação detalhada
  acima — evita a zona de instabilidade numérica do azimute padrão do
  Android exatamente na postura de uso do ExpoGo (aparelho vertical), e é
  mais direto de justificar/verificar do que acertar a combinação certa
  de eixos de remapeamento (que tem convenções fáceis de inverter por
  engano — a validação manual no aparelho físico foi o critério final de
  aceite para essa parte, não só a derivação matemática).
- **Baseline do pedômetro registrada de forma resiliente, não só no
  momento do toque em "Calibrar"**: encontrado como bug real durante a
  validação manual (ver "Problemas encontrados" abaixo) — a decisão de
  repassar o `stepCountStream` para `NavigationScreen` depende apenas da
  permissão concedida, não de já ter chegado uma leitura; e
  `NavigationScreen` registra a baseline sozinha assim que vê a primeira
  leitura, caso a tela de calibração não tenha conseguido a tempo.
- **`Center` explícito na tela de calibração**: `Column` encolhe para a
  largura do filho mais largo por padrão (não preenche a tela toda) e
  `Padding` não centraliza um filho mais estreito — sem um `Center`
  envolvendo, o conteúdo fica ancorado à esquerda. Esse padrão já estava
  correto em `_CameraErrorView` (Módulo 3), só a tela nova reproduziu o
  problema — ver "Problemas encontrados".
- **`compileSdk` fixado em 37** (`android/app/build.gradle.kts`), em vez
  de `flutter.compileSdkVersion` (que resolve para 36 nesta versão do
  Flutter): o plugin `permission_handler_android` exige compileSdk 37+.
  A platform 37.0 já estava instalada localmente (usada no Módulo 1),
  então não dependeu de novo download via `sdkmanager.bat`.
- **Reconciliação de convenção de ângulo entre grafo e sensor — cada
  domínio mantém sua convenção natural, com conversão explícita em vez de
  forçar as duas a coincidir.** Identificado pelo autor antes de fechar o
  módulo (ver "Problemas encontrados", item 6): `NavigationInstructionDeriver`
  (Módulo 3) usa convenção matemática (plano `+x` direita/`+y` cima,
  positivo = anti-horário = `turnLeft`); o sensor de orientação (Módulo
  4) usa convenção de bússola (positivo = horário = girar à direita) —
  sinais opostos. Duas soluções eram possíveis: (a) inverter o sinal do
  sensor para bater com a convenção matemática do grafo, ou (b) manter
  cada um na sua convenção natural e centralizar a conversão numa função
  só, testada e nomeada. Optou-se por (b)
  (`lib/domain/sensors/heading_convention.dart`,
  `compassAngleToMathAngle`): inverter o sensor mudaria o sinal dos
  valores já validados manualmente no aparelho físico (+92°
  direita/-97° esquerda), enquanto a função de conversão isola o ponto
  exato de reconciliação (que só o Módulo 5, ao comparar os dois, vai
  precisar) sem tocar em nenhum dos dois módulos já testados e
  commitados. Também é mais robusto: uma função central e testada é mais
  difícil de esquecer de aplicar do que lembrar de inverter o sinal em
  todo lugar que ler o sensor.

### Como testar

```powershell
flutter analyze
flutter test
flutter run -d <id-do-dispositivo>   # ex.: celular físico Android
```

No app: calcular uma rota, tocar em "Iniciar navegação", apontar o
celular numa direção e tocar em "Calibrar" (aceitar a permissão de
passos), depois observar o painel de diagnóstico na tela de navegação
enquanto gira o aparelho e caminha.

### Resultados dos testes

- `flutter analyze`: nenhum problema encontrado.
- `flutter test`: **35 testes passaram** (19 já existentes dos Módulos
  1–3 + 16 novos: 6 de `OrientationCalibration`, 5 de `StepSession`, 5 de
  `compassAngleToMathAngle`, incluindo os valores reais observados na
  validação manual, +92°/-97°, travados como teste de regressão).
- **Validação manual no celular físico** (`2409BRN2CA`, Android 16 / API
  36), feita pelo autor (a IA não consegue interagir com a tela nesse
  aparelho — `adb input` bloqueado por política de segurança, já
  registrado no Módulo 3):
  - Tela de calibração abre corretamente ao tocar em "Iniciar navegação",
    com o nome do nó de origem da rota como referência.
  - Permissão de contagem de passos pedida e concedida normalmente.
  - **Ângulo relativo**: responde em tempo real ao girar o aparelho.
    Teste numérico de sinal feito depois (calibrado em ~0°, tentando
    girar ~90° para cada lado): **girar para a esquerda deu -97°; girar
    para a direita deu +92°** — confirma exatamente a convenção derivada
    no `MainActivity.kt` (rumo cresce ao girar para a direita, decresce
    ao girar para a esquerda) e com boa precisão numérica (valores
    próximos dos 90° reais tentados). Sinal e magnitude confirmados no
    aparelho físico — não é mais uma pendência para o Módulo 5.
  - **Distância estimada por passos**: comportamento observado é
    irregular por natureza do sensor de contagem de passos do Android
    (`TYPE_STEP_COUNTER`, usado pelo pacote `pedometer`), não por bug do
    app: os valores avançam em saltos (ex.: de uma vez para 6,2 m ou 7 m,
    equivalente a ~9–10 passos de uma vez) em vez de subir passo a passo;
    só foi reconhecido caminhando na rua, não dentro de ônibus (o sensor
    filtra o padrão de movimento e corretamente ignora vibração de
    veículo — comportamento esperado, não uma falha) nem dentro de casa
    (causa não identificada — possivelmente poucos passos consecutivos
    para o sensor confirmar um padrão de caminhada); em uma ocasião a
    distância parou de atualizar por um tempo e voltou a mudar logo após
    o autor tocar em "Próximo" — o mais provável é uma coincidência de
    timing do lote de eventos do sensor do Android (não há nenhum código
    no app que ligue o toque em "Próximo" à leitura do pedômetro). Está
    de acordo com RN15/CLAUDE.md seção 13 (estimativa aproximada, nunca
    posição exata) — não foi feita nenhuma tentativa de "suavizar" ou
    tornar o pedômetro mais responsivo em tempo real, pois isso está fora
    do que o módulo pede.

### Problemas encontrados e como foram resolvidos

1. **Build falhava**: `permission_handler_android` exige `compileSdk 37+`,
   e o projeto compilava contra `android-36`
   (`flutter.compileSdkVersion`). **Resolvido** fixando
   `compileSdk = 37` em `android/app/build.gradle.kts` — a platform 37.0
   já estava instalada localmente, sem risco do travamento do
   `sdkmanager.bat` já documentado no Módulo 1.
2. **Bug de corrida (race condition) no pedômetro**: encontrado pelo
   autor na validação manual — o painel de diagnóstico ficava travado em
   "indisponível" pelo resto da sessão de navegação. Causa: a decisão de
   repassar o `stepCountStream` para `NavigationScreen` dependia de já
   ter chegado uma leitura do sensor de passos **antes** do toque em
   "Calibrar" — e a primeira leitura do `TYPE_STEP_COUNTER` pode demorar
   mais que o tempo que o usuário leva para tocar no botão. **Resolvido**
   separando "permissão concedida" (decide se o stream é repassado) de
   "já recebi uma leitura" (só usado para a baseline "otimista"), e
   fazendo `NavigationScreen` registrar a baseline sozinha assim que vir
   a primeira leitura, caso a tela de calibração não tenha conseguido a
   tempo.
3. **Botão "Calibrar" e o texto acima dele apareciam desalinhados à
   esquerda** em vez de centralizados, encontrado pelo autor na validação
   manual (confirmado com prints anotados e depois medido a nível de
   pixel via `adb screencap` + script Python, comparando os quatro
   elementos da tela — todos com o mesmo centro deslocado ~87px para a
   esquerda do centro real da tela). Causa: `Column` (dentro de
   `Padding`, sem `Center`) encolhe para a largura do filho mais largo em
   vez de preencher a tela toda, e `Padding` não centraliza um filho mais
   estreito — ele fica ancorado à esquerda da área com padding. Uma
   instrumentação temporária com `print(MediaQuery.of(context)...)` +
   `adb logcat` confirmou que não havia nenhum inset assimétrico do
   sistema explicando o deslocamento (padding/viewPadding vinham com
   `0.0` dos dois lados), isolando o problema no widget tree do app.
   **Resolvido** envolvendo o `Column` em um `Center` (`Padding > Center
   > Column`, `mainAxisSize: MainAxisSize.min`). Esse padrão já estava
   correto em `_CameraErrorView` (Módulo 3, que já usava `Center`) — só a
   tela de calibração nova (única tela do app com um `Column` "solto",
   sem `Center`/`Align`/`stretch`) reproduziu o problema. Confirmado
   visualmente pelo autor após o fix.
4. **Sessões de teste em dois dias diferentes**: o autor precisou
   interromper a validação manual e retomar depois; nenhum código foi
   alterado nesse intervalo, só a validação foi pausada e retomada.
5. **Conexão USB caiu várias vezes durante a sessão** (`Lost connection
   to device`), o mesmo problema transitório já documentado nos Módulos 2
   e 3 — resolvido reconectando; nunca afetou o app já instalado no
   aparelho, só a sessão de hot-reload do `flutter run`.
6. **Inconsistência crítica de convenção de ângulo entre o grafo (Módulo
   3) e o sensor (Módulo 4), encontrada pelo autor logo depois da
   confirmação numérica do sinal do ângulo**, antes de o módulo ser dado
   como encerrado. `NavigationInstructionDeriver` usa convenção
   matemática (positivo = anti-horário = `turnLeft`); o sensor de
   orientação usa convenção de bússola (positivo = horário = direita) —
   sinais opostos entre si. Se o Módulo 5 comparasse os dois ângulos
   brutos diretamente (o que era o plano original, já que o Módulo 4 só
   constrói a "tubulação" que o Módulo 5 consome), a heurística de
   confiança interpretaria giros para a direita como se fossem para a
   esquerda e vice-versa — um bug silencioso e crítico na funcionalidade
   central do MVP. **Resolvido** com uma função de conversão explícita e
   testada, `compassAngleToMathAngle`
   (`lib/domain/sensors/heading_convention.dart` — ver "Decisões técnicas"
   para a explicação de por que se optou por uma função de conversão em
   vez de inverter o sinal do sensor). Os testes novos travam essa
   relação com valores conhecidos, incluindo os valores reais observados
   na validação manual (+92°/-97°), para que qualquer alteração futura
   que quebre essa relação seja pega automaticamente pelo `flutter test`.

### Pendências / próximos passos

- Nenhuma pendência dentro do escopo do Módulo 4 — critério de aceite
  cumprido integralmente: testes automatizados passando, calibração +
  painel de diagnóstico + sinal e magnitude do ângulo relativo validados
  manualmente no Android físico, e a reconciliação de convenção de
  ângulo entre grafo e sensor (item 6 acima) resolvida e testada.
- **Importante para o Módulo 5**: ao comparar o ângulo observado do
  sensor com o ângulo/instrução esperado do grafo, sempre usar
  `compassAngleToMathAngle` (`lib/domain/sensors/heading_convention.dart`)
  — nunca comparar `OrientationCalibration.relativeAngleDegrees` com a
  saída do `NavigationInstructionDeriver` diretamente.
- Próxima etapa (Módulo 5, quando solicitado explicitamente): checkpoints
  automáticos + heurística de confiança, conforme ordem definida no
  `CLAUDE.md` (seção 23). Não iniciar sem confirmação explícita.

---

## [Fase 0 — preparação] — Troca da base espacial e revisão do contrato — 2026-09-13

### O que foi implementado

Nenhum código de produção foi escrito. Esta foi uma tarefa de preparação de
repositório e de revisão do contrato do projeto (`CLAUDE.md`), motivada pela
chegada da base espacial real da ABCasa Fair, que substitui o grafo fictício
de exemplo usado dos Módulos 1 ao 5.

**Arquivos organizados:**

- `docs/prompts/ExpoGo_Prompt_Fases_ClaudeCode_V3.md` — movido de `docs/`
  para `docs/prompts/`, junto dos demais prompts de fase.
- `assets/base_espacial/` — `nos.csv` (1.099 nós) e `arestas.csv` (2.127
  arestas). Única parte da base que viaja dentro do APK.
- `docs/base_espacial/` — as 4 planilhas `.xlsx` (base validada, POIs/zonas/
  barreiras, referências de ponto, grafo). Fonte de desenvolvimento e
  validação, deliberadamente fora do APK.

**`pubspec.yaml`:**

- Declarada a seção `assets:` com a pasta `assets/base_espacial/` (com barra
  no final, não arquivo por arquivo).
- Adicionada a dependência `csv: ^6.0.0` para leitura da base.

**`CLAUDE.md` — seis decisões incorporadas** (fonte:
`docs/ExpoGo_Decisoes_A_B_C.md`):

- Nova seção §0.1 com o resumo das seis decisões vigentes.
- §7 reescrito: peso de aresta é custo geométrico relativo, não metro.
  Subseções novas: §7.1 (o peso não é metro), §7.2 (barreiras são ausência
  de aresta), §7.3 (POI/POI_WC/CONTROLE são destino, não passagem), §7.4
  (base espacial e conversão do eixo Y).
- §8 reescrito: heurística admissível em relação à unidade do peso;
  Dijkstra puro na validação, Manhattan depois.
- §3 (escopo do MVP) atualizado: checkpoints confirmados pelo usuário no
  lugar de avanço automático por confiança.
- §6 (arquitetura) atualizado: remoção da heurística de confiança da
  descrição da camada do app.
- §13 reescrito: pedômetro não é requisito para progressão; no máximo
  evidência fraca de possível desvio.
- §14 reescrito: checkpoints confirmados pelo usuário como posição lógica;
  progresso na UI por etapa ("Etapa 2 de 4"), nunca por porcentagem.
- §15 reescrito: sensores como evidência auxiliar; níveis de alerta
  (normal / possível desvio / perdido) no lugar dos níveis de confiança que
  decidiam avanço.
- §16 e §17 ajustados em coerência com os anteriores.
- §22 (estrutura de pastas) e §23 (ordem de implementação) atualizados;
  nova §23.1 registrando o Módulo 5 como experimental e fora do fluxo.

### Decisões técnicas e por quê

**Por que o peso deixou de ser metro.** A planta da ABCasa é o desenho de um
pavilhão real e portanto tem escala, mas essa escala não está declarada no
arquivo. Chamar o peso de "metro" seria inventar um número. O peso passa a
ser custo geométrico relativo, usado só para comparar rotas entre si — nunca
convertido, nunca exibido.

**Por que o Módulo 5 sai do fluxo principal.** A heurística de confiança do
Módulo 5 compara distância estimada pelo pedômetro (metros reais) com a
distância esperada do trecho (peso da aresta). Com o peso deixando de ser
metro, os dois lados da comparação passam a estar em unidades diferentes e a
heurística perde a base.

Foi considerada uma saída por proporção (percorrido / esperado), supondo que
ela dispensaria a calibração peso→metro. **Não dispensa**: os dois valores
precisam estar na mesma unidade, e não há razão fisicamente significativa
entre metros do pedômetro e unidades de planta sem o fator de conversão.
Além disso, o problema observado em campo no `TYPE_STEP_COUNTER` não é erro
sistemático constante — há atraso e entrega em lote, que normalização
proporcional nenhuma corrige.

A alternativa (calibrar peso→metro para salvar o Módulo 5) foi descartada
por reintroduzir exatamente a dependência que motivou a mudança de
arquitetura.

**O que muda no modelo de grafo.** Além do peso, a base nova exige:

- Tipos de nó que o enum atual não cobre (`POI_WC` e `CONTROLE`).
- Tipo de aresta (ACESSO, CORREDOR, ACESSO_WC, ACESSO_POI, PORTAO) e a
  **via** (rua/avenida), que o modelo atual não carrega e da qual as Fases 2
  e 3 dependem para contar mudanças de via e gerar instruções.
- Expositor com **múltiplos** pontos de aproximação (342 dos 372 têm; o BTC
  DECOR tem 7), contra o `accessNodeId` único de hoje.
- Bloqueio de expansão *através* de POI/POI_WC/CONTROLE no roteador.

**Conversão do eixo Y.** Os CSVs trazem coordenada de imagem (+y para
baixo); o domínio usa +y para cima, convenção já validada fisicamente no
Módulo 4. A conversão (`yApp = maxY - yCsv`) acontece só na fronteira de
importação, preservando a coordenada de imagem original para a renderização
sobre a planta. Registrada no `CLAUDE.md` a armadilha do sinal do produto
vetorial, que **inverte** após a conversão em relação ao que o prompt V3
descreve para o CSV cru.

### Como testar

```
flutter analyze
flutter test
```

### Resultados dos testes

- `flutter analyze`: **No issues found** (estado inicial e final idênticos).
- `flutter test`: **63 testes, todos passando**, antes e depois das
  alterações. Nenhum código de produção foi tocado nesta fase, então a
  suíte serve aqui como verificação de que a mudança de `pubspec.yaml`
  (assets + dependência `csv`) não quebrou nada.
- Contagens da base conferidas na origem: `nos.csv` com 1.100 linhas (1
  cabeçalho + 1.099 nós) e `arestas.csv` com 2.128 linhas (1 cabeçalho +
  2.127 arestas) — batem com os critérios de aceite da Fase 1.

### Problemas encontrados e como foram resolvidos

1. **Divergência entre os caminhos pedidos e a árvore real.** A instrução
   pedia para mover dois arquivos "soltos na raiz", mas nenhum dos dois
   estava lá: `ExpoGo_Decisoes_A_B_C.md` já estava em `docs/` (destino
   correto, nada a fazer) e o prompt V3 estava em `docs/`, não na raiz. Só
   o V3 precisou ser movido, de `docs/` para `docs/prompts/`. O
   `ExpoGo_Prompt_Fases_ClaudeCode_V2.md`, que existia na raiz na auditoria
   anterior, foi substituído pelo V3.

2. **Pastas e arquivos já existiam.** As pastas `assets/base_espacial/` e
   `docs/base_espacial/` já estavam criadas e os seis arquivos já haviam
   sido adicionados, com os tamanhos e contagens esperados. Nada foi criado
   nem sobrescrito.

3. **Caminho divergente dentro do próprio documento de decisões.** O
   `ExpoGo_Decisoes_A_B_C.md` propunha `data/source/` para as planilhas,
   enquanto a estrutura adotada é `docs/base_espacial/`. Seguindo a regra de
   tratar a árvore de arquivos como fonte de verdade, o documento foi
   atualizado para refletir a estrutura real, com nota explicando a mudança
   — nenhum arquivo foi movido.

4. **Resíduo duplicado ao reescrever o §7.** A primeira edição do `CLAUDE.md`
   deixou dois bullets antigos sobre barreiras e `ativo`/`inativo` logo
   abaixo das subseções novas que já cobriam o mesmo conteúdo. Detectado na
   releitura do arquivo e removido.

5. **`.gitignore` conferido.** Nenhuma regra ignorando `*.csv` ou `*.xlsx`
   (nem a pasta `assets/`). Ambos os tipos serão versionados normalmente,
   como exigido — confirmado também pelo `git status`, que lista
   `assets/` e `docs/base_espacial/` como *untracked*, não como ignorados.

### Pendências / próximos passos

- **Fase 1 não foi iniciada** — esta rodada foi só preparação, conforme
  pedido explícito.
- O Módulo 5 (`lib/domain/confidence/`) permanece no repositório, não
  commitado e **não integrado** ao novo roteamento (§23.1). Fica como
  registro do experimento para o capítulo de resultados da monografia.
- As telas em `lib/features/` ainda exibem "Distância total: X m"
  (`route_planner_screen.dart`), o que contraria o §7.1. A correção faz
  parte da Fase 1/2, junto da renomeação de `distanceMeters` → `weight`.
- Renomeações pendentes para a Fase 1: `GraphEdge.distanceMeters` →
  `weight`, coluna `distancia_metros` do schema, e extensão de
  `GraphNodeType` com `poiWc` e `controle`.

---

## [Fase 1] — Carregamento e validação da base espacial da ABCasa — 2026-09-13

### O que foi implementado

Carregamento e validação estrutural, **em memória**, dos CSVs da base
espacial real da ABCasa. Nada foi persistido no SQLite ainda, e o
roteamento da Fase 2 não foi tocado.

**Domínio** (`lib/domain/spatial/`):

- `spatial_coordinate_transform.dart` — `SpatialCoordinateTransform`,
  a conversão explícita e reversível entre coordenada de imagem da planta
  (+y para baixo) e coordenada do domínio (+y para cima), conforme
  `CLAUDE.md` §7.4. Construída a partir dos valores reais da base
  (`fromImageYValues`), nunca de um número fixo em código.

**Camada de dados** (`lib/data/base_espacial/`):

- `base_espacial_types.dart` — enums `BaseEspacialNodeType` (APROXIMACAO,
  CRUZAMENTO, POI_WC, POI, CONTROLE) e `BaseEspacialEdgeType` (ACESSO,
  CORREDOR, ACESSO_WC, ACESSO_POI, PORTAO), com o texto exato do CSV.
- `base_espacial_parse_error.dart` — `BaseEspacialParseError`, com
  arquivo, linha (base 1, contando o cabeçalho) e motivo.
- `base_espacial_rows.dart` — `BaseEspacialNodeRow` e
  `BaseEspacialEdgeRow`, preservando a coordenada de imagem (`imageY`) e
  todos os campos de origem, inclusive `zona` e `modelo_wc`.
- `base_espacial_parser.dart` — `BaseEspacialParser`, usando o pacote
  `csv`.
- `base_espacial_validation.dart` — `BaseEspacialValidator`,
  `BaseEspacialCountCheck` (sempre carrega obtido **e** esperado),
  `BaseEspacialValidationReport` e `BaseEspacialExpectations` com os
  números dos critérios de aceite.
- `base_espacial_loader.dart` — `BaseEspacialLoader`, que junta parsing,
  validação e transformação. Separa `loadFromContents` (puro, usado pelos
  testes com os CSVs reais lidos do disco) de `loadFromAssets` (runtime,
  via `rootBundle`).

### Decisões técnicas e por quê

**Parser de CSV de verdade, não split por vírgula.** `nos.csv` tem 26
linhas com campos entre aspas contendo vírgulas — por exemplo a coluna
`avenida` de um POI com várias vias (`"Avenida H, Avenida I, Rua 15, Rua
14"`). Separar na mão desalinha as colunas dessas linhas **sem gerar erro
visível**. Isso não é hipotético: a análise exploratória inicial deste
trabalho, feita com `awk -F','`, produziu uma distribuição errada do campo
`zona` exatamente por esse motivo (ver "Problemas encontrados", item 1).

**Erro de parsing nunca é silenciado.** Cada problema vira um
`BaseEspacialParseError` com arquivo, linha e motivo, e **qualquer**
ocorrência reprova a base inteira (`BaseEspacialValidationReport.isValid`).
O parser coleta todos os erros em vez de parar no primeiro, para que uma
correção na origem possa resolver vários de uma vez. Casos cobertos: tipo
desconhecido (nó e aresta), coordenada ou peso não numérico, peso não
positivo, número errado de colunas, id duplicado, aresta ligando um nó a
ele mesmo, origem/destino vazio e cabeçalho inesperado.

**Contagens sempre reportam obtido × esperado**, inclusive quando batem —
`BaseEspacialCountCheck` carrega os dois números sempre, e o relatório
imprime `APROXIMACAO: 885 / 885`. "Está correto" vira uma leitura, não uma
suposição.

**A BFS de conectividade não aplica a regra de POI como destino.** A regra
"POI/POI_WC/CONTROLE são destino, não passagem" (`CLAUDE.md` §7.3) é de
**roteamento**, e entra na Fase 2. O que a Fase 1 mede é conectividade
estrutural: se algum nó ficou desligado da malha. Aplicar a regra de
roteamento aqui esconderia nós legitimamente desconectados atrás de um POI,
e faria a BFS a partir dos próprios nós CONTROLE não sair do lugar. Há um
teste específico fixando essa distinção.

**Conversão de eixo só na fronteira, com a coordenada de imagem
preservada.** `BaseEspacialNodeRow.imageY` guarda o valor cru do CSV; a
conversão para o domínio acontece quando pedida explicitamente
(`BaseEspacialLoadResult.domainYOf`). Como a transformação é uma reflexão
(involução), a mesma fórmula serve nos dois sentidos, e a renderização da
rota sobre a planta usa a inversa.

**`maxImageY` derivado da base, não fixado em código.** Vale 2820,0 na base
atual. Um valor fixo deslocaria o grafo inteiro em silêncio se a planta
mudasse. Base vazia lança `ArgumentError` em vez de assumir um padrão.

**`zona` e `modelo_wc` carregados sem regra de negócio.** A Fase 1 só
preserva os campos; as regras de zona pública (POIs e banheiros que não
recebem rota) são da Fase 4.

### Como testar

```
flutter analyze
flutter test
flutter test test/data/base_espacial/ test/domain/spatial/
```

### Resultados dos testes

`flutter analyze`: **No issues found**.
`flutter test`: **105 testes, todos passando** (63 antes, 42 novos).

Relatório de validação da base real — todos os critérios verdes:

```
-- Erros de parsing --
OK   nenhum erro de parsing

-- Nós por tipo (obtido / esperado) --
  OK   APROXIMACAO: 885 / 885
  OK   CRUZAMENTO: 165 / 165
  OK   POI_WC: 32 / 32
  OK   POI: 14 / 14
  OK   CONTROLE: 3 / 3
  OK   TOTAL de nós: 1099 / 1099

-- Arestas por tipo (obtido / esperado) --
  OK   ACESSO: 1763 / 1763
  OK   CORREDOR: 293 / 293
  OK   ACESSO_WC: 35 / 35
  OK   ACESSO_POI: 33 / 33
  OK   PORTAO: 3 / 3
  OK   TOTAL de arestas: 2127 / 2127

-- Integridade estrutural --
  OK   nenhuma aresta aponta para nó inexistente
  OK   nenhum nó APROXIMACAO órfão

-- Conectividade (BFS a partir dos nós CONTROLE) --
  OK   nós CONTROLE usados como origem: 3 / 3
  OK   nós alcançados pela BFS: 1099 / 1099

RESULTADO: base VÁLIDA — todos os critérios estruturais verdes.
```

**Reversibilidade do eixo Y:** testada sobre os **1.099 nós**, não sobre
uma amostra — com 1.099 registros não havia razão para amostrar. Para cada
nó, `toImageY(toDomainY(imageY))` devolveu o valor original com igualdade
**exata** (não `closeTo`): nenhum caso divergente. `maxImageY` = 2820,0.

Distribuições reais confirmadas (com parsing correto):

- `zona`: FEIRA 1096, PORTAO 3 — nenhum valor vazio.
- `modelo_wc`: vazio 1067, TERMINAL 24, INTERIOR 8.

### Problemas encontrados e como foram resolvidos

1. **Análise exploratória inicial com `awk` produziu dados errados.** Ao
   inspecionar a base antes de escrever o parser, usei `awk -F','` e obti
   para o campo `zona`: FEIRA 1070, vazio 18, TERMINAL 6, PORTAO 3,
   INTERIOR 2. Escrevi um teste baseado nesses números e ele **falhou**.

   A investigação mostrou que o teste estava errado, não a base: `awk`
   separa por vírgula sem tratar aspas, então nas 26 linhas com campos
   entre aspas as colunas ficaram deslocadas. `TERMINAL` e `INTERIOR` são
   valores de `modelo_wc`, não de `zona`, e os "18 vazios" eram artefato do
   mesmo deslocamento.

   Confirmei a distribuição correta com um parser independente (módulo
   `csv` do Python), que bateu exatamente com o resultado do parser Dart
   (FEIRA 1096, PORTAO 3). O teste foi corrigido para os valores reais.

   Vale registrar para a monografia: este é precisamente o tipo de erro que
   o prompt da V3 alerta — "todos passavam nos testes superficiais". A
   falha só apareceu porque o teste comparava contra um valor esperado
   explícito.

2. **Dois lints de `prefer_initializing_formals` no `BaseEspacialLoader`.**
   O construtor recebia `parser`/`validator` e atribuía a campos privados.
   Parâmetros nomeados não podem ser privados em Dart, então a correção foi
   tornar os campos públicos e usar `this.parser`/`this.validator`.

3. **`sed` corrompeu um import.** Ao renomear as referências `_parser.` →
   `parser.`, o `sed` também atingiu a linha do import, transformando
   `base_espacial_parser.dart` em `base_espacialparser.dart`. Detectado
   imediatamente pelo diagnóstico do analisador e corrigido.

4. **Resíduo de código durante a escrita do parser.** Uma primeira versão
   do tratamento de `id` vazio em `parseNodes` usava `line: 0` e uma
   extensão `_noop()` sem propósito. Substituído pelo número de linha
   correto e a extensão removida.

### Pendências / próximos passos

- **Fase 2 não iniciada** (roteamento com mínimas mudanças de via sob
  tolerância de 2%), conforme autorização restrita à Fase 1.
- **Persistência no SQLite não foi feita nesta rodada.** Os critérios
  estruturais estão todos verdes, que era a pré-condição; a persistência em
  si não estava na lista de itens a reportar e implica um conjunto grande de
  alterações em código estável (renomear `GraphEdge.distanceMeters` →
  `weight`, renomear a coluna `distancia_metros`, estender `GraphNodeType`
  com `poiWc` e `controle`, adicionar tipo de aresta e via, migrar o schema
  e trocar o insert linha a linha por transação). Aguardando autorização
  explícita antes de mexer nisso.
- A tela `route_planner_screen.dart` ainda exibe "Distância total: X m",
  contrariando o `CLAUDE.md` §7.1. Corrigir junto da renomeação acima.
- `BaseEspacialNodeType.isDestinationOnly` já está definido, mas **não é
  usado** por nenhum roteamento ainda — é a regra §7.3, que entra na Fase 2.

---

## [Integração e Persistência] — Base espacial da ABCasa no SQLite — 2026-09-13

### O que foi implementado

Etapa independente entre as Fases 1 e 2: o modelo de grafo passou a
representar o vocabulário da base da ABCasa, e a base real (1.099 nós,
2.127 arestas) passou a ser importável e relegível pelo SQLite.

**Passo 1 — renomeação semântica `distanceMeters` → `weight`**

- `GraphEdge.distanceMeters` → `GraphEdge.weight`; `assert` e `toString`
  atualizados (sem o sufixo `m`, que sugeria metro).
- `RouteFound.totalDistanceMeters` → `RouteFound.totalWeight`.
- `AStarRouter` acumula `edge.weight`.
- `route_planner_screen.dart` **deixou de exibir a distância**: o custo da
  rota é peso relativo de planta e não pode ser mostrado como metro
  (CLAUDE.md §7.1). A tela passou a mostrar "Caminho (N pontos)".
- `expected_leg_distances.dart` (Módulo 5): adaptação **mínima** para
  compilar, com aviso explícito de que o valor devolvido não é metro e não
  pode ser comparado com o pedômetro.

**Passos 2 e 3 — modelo e schema (executados juntos, ver "Decisões")**

- `GraphNodeType` ganhou `poiWc` e `accessControl`, cobrindo os 5 tipos da
  base sem perder os do grafo de exemplo.
- Novo `graph_edge_type.dart` com `GraphEdgeType` (corridor, access,
  accessWc, accessPoi, gate) e `GraphEdgeDirection` (bidirectional, aToB,
  bToA).
- `GraphEdge` ganhou `type` e `direction` **obrigatórios**, e `via`
  nullable. Novo método `isTraversableFrom`.
- Schema SQLite **v1 → v2**: coluna `distancia_metros` → `peso`; `edges`
  ganhou `tipo`, `via`, `sentido`; `nodes` ganhou `zona`, `modelo_wc`,
  `rua`, `avenida`, `id_expositor`, `lado`; nova tabela `base_metadata`;
  índices em `edges(node_a_id)` e `edges(node_b_id)`.
- `GraphRepository` mapeia os campos novos, expõe `writeMaxImageY` /
  `readMaxImageY` e `readNodeAttributes`.

**Passo 4 — importador em transação/batch**

- Novo `base_espacial_importer.dart`: traduz os DTOs da Fase 1 para
  `GraphNode`/`GraphEdge` e grava dentro de uma única `db.transaction`,
  com um `batch` para nós e outro para arestas.
- Importa **somente** se `report.isValid`; base reprovada lança
  `BaseEspacialImportException` sem gravar nada.
- A conversão do eixo Y acontece aqui, na fronteira.

### Decisões técnicas e por quê

**Passos 2 e 3 foram executados juntos, deliberadamente.** O plano os
separava, mas mantê-los separados criaria um estado intermediário em que o
`GraphRepository` precisaria construir um `GraphEdge` com `type` e
`sentido` obrigatórios a partir de um schema v1 que não tem essas colunas —
ou seja, inventar valores. Isso é exatamente o default mascarando dado
ausente que a decisão D5 proíbe. Unir os dois passos foi a forma de
respeitar D5 sem deixar o repositório mentir sobre a origem do dado.

**Coordenada persistida (D1).** O banco guarda apenas a coordenada de
**domínio** (+y para cima) e o `maxImageY` em `base_metadata`. A coordenada
de imagem é recuperável pela transformação reversível. Sem o metadado a
volta seria impossível — é ele que torna a escolha de guardar só uma
coordenada viável.

**Estratégia de migração (D4).** `onUpgrade`/`onDowngrade` recriam as
tabelas derivadas (`DROP` + `CREATE`) para reimportação da fonte
versionada. Justificativa registrada no próprio `app_database.dart`: o
banco é inteiramente derivado dos CSVs e não guarda dado de usuário.

A recriação é **explícita e restrita à migração de versão**. Não existe
nenhum caminho em que um erro de importação dispare reset do banco: o
importador lança exceção e não apaga nada — há teste cobrindo isso.

Ficou registrado no código que essa estratégia precisa ser revista quando
existirem dados de usuário (favoritos, histórico).

**`via` nullable, `type`/`weight`/`direction` obrigatórios (D5).** `via`
nula tem significado real: as 3 arestas `PORTAO` da base legitimamente não
pertencem a via, e as outras 2.124 têm via preenchida. Os fixtures e os 5
pontos de construção nos testes foram atualizados, em vez de enfraquecer o
modelo com defaults.

**`sentido` explícito (D3).** Toda a base é `bidirecional` hoje, mas o
sentido é representado como enum. `GraphEdge.isTraversableFrom` existe para
que o roteamento nunca precise presumir bidirecionalidade. Sentido
desconhecido no CSV é erro, nunca um padrão silencioso.

**Nenhuma segunda representação do grafo.** Os DTOs
(`BaseEspacialNodeRow`/`EdgeRow`) vivem só entre o CSV e o SQLite; o
importador é o único consumidor. Depois disso, quem lê o grafo é o
`GraphRepository`, devolvendo `NavigableGraph` — o roteamento continua sem
saber que a base veio de CSV.

**Módulo 5 permaneceu isolado.** Nenhuma conversão de peso em metro foi
criada para satisfazer compilação. `deriveExpectedLegDistances` continua
compilando e seus 3 testes continuam passando, agora com um aviso no
cabeçalho de que o valor não é metro e não pode ser comparado com o
pedômetro (CLAUDE.md §13 e §23.1).

### Como testar

```
flutter analyze
flutter test
flutter test test/data/base_espacial/base_espacial_importer_test.dart
```

### Resultados dos testes

| Passo | `flutter analyze` | `flutter test` |
|---|---|---|
| Baseline | No issues found | 105 |
| Passo 1 | No issues found | 105 |
| Passos 2+3 | No issues found | 105 |
| Passo 4 | No issues found | **128** |

23 testes novos: 11 em `graph_edge_test.dart` (modelo) e 15 em
`base_espacial_importer_test.dart` (ciclo completo), menos sobreposição de
contagem por grupo.

**Contagens persistidas × esperadas** (base real, banco in-memory):

```
nós gravados:           1099 / 1099
arestas gravadas:       2127 / 2127
nós relidos no domínio: 1099 / 1099
arestas relidas:        2127 / 2127

por tipo de nó:    APROXIMACAO 885/885 · CRUZAMENTO 165/165
                   POI_WC 32/32 · POI 14/14 · CONTROLE 3/3
por tipo de aresta: ACESSO 1763/1763 · CORREDOR 293/293
                    ACESSO_WC 35/35 · ACESSO_POI 33/33 · PORTAO 3/3
```

**Round-trip dos atributos** `CSV → DTO → SQLite → GraphRepository/domínio`:

- `weight` — aresta E0001 chega ao domínio com peso 221, valor do CSV.
- `tipo` — as 5 contagens por tipo sobrevivem ao ciclo.
- `via` — 2.124 com via, 3 sem; as 3 sem via são exatamente as de portão.
- `sentido` — 100% bidirecional, e `isTraversableFrom` responde `true` nos
  dois extremos.
- `zona` — FEIRA 1096 / PORTAO 3, sem regra de negócio aplicada.
- `id_expositor` — 885 nós com valor, 372 expositores distintos.
- Atributos extras — `P|PA0001` mantém nome "3UD PLASTIC", lado
  "Sul (voltado para a Rua 11)" e avenida "Rua 11"; `W|WC001` mantém
  `modelo_wc = TERMINAL`.
- Coordenadas — `I|POI002` guarda x = 1248,5 (nunca convertido) e y de
  domínio = 2820,0 − 482,0; o valor de imagem 482,0 **não** está no banco.
- `maxImageY` = 2820,0 persistido em `base_metadata`.
- **Reversibilidade** — para os **1.099 nós**, ler `y` do banco e aplicar
  `toImageY` com o `maxImageY` persistido devolveu a coordenada de imagem
  original com igualdade **exata**. Zero divergências.

### Problemas encontrados e como foram resolvidos

1. **Conflito entre a separação Passo 2 / Passo 3 e a decisão D5.** Ver
   "Decisões": os dois passos foram unidos para não obrigar o repositório a
   inventar `tipo`/`sentido` ao ler o schema v1.

2. **`inMemoryDatabasePath` compartilha a mesma instância dentro do
   processo de teste.** O teste que verifica "base inválida não grava nada"
   abriu um segundo banco com `inMemoryDatabasePath` e encontrou 1.099 nós —
   era o mesmo banco já populado pelos testes anteriores, não uma falha do
   importador. Corrigido usando um banco próprio em arquivo temporário.
   Vale registrar: um teste de isolamento que usa `:memory:` compartilhado
   não testa isolamento nenhum.

3. **`widget_test` dependia da exibição de metros.** A asserção
   `find.textContaining('Distância total:')` deixou de existir quando a UI
   parou de mostrar distância. Adaptada para `'Caminho ('` + `ListTile`, que
   continua provando que a rota foi calculada. Era a única regressão
   prevista no plano, e foi tratada no mesmo passo.

### Pendências / próximos passos

- **Fase 2 não iniciada.** Roteamento multicritério, regra de
  POI/POI_WC/CONTROLE como não passagem e escolha global do ponto de
  destino continuam fora.
- **A base da ABCasa não entra no boot do app** (decisão D6): `main.dart`
  segue com o `CorridorSeeder` e o grafo de exemplo. O Passo 5 do plano não
  foi executado. A base real é exercitada apenas nos testes.
- `SampleCorridorGraph` teve suas arestas adaptadas ao modelo novo, todas
  na via "Corredor Central". Como não há mudança de via nele, **não serve
  para testar o critério da Fase 2** — que precisará de fixture própria
  (decisão D7).
- `Expositor` continua com `node_acesso_id` único. Os 372 expositores e
  seus múltiplos pontos estão preservados nos nós (`id_expositor`), mas a
  relação 1:N fica para depois (decisão D2).
- Com 1.099 nós, os dois dropdowns de `RoutePlannerScreen` seriam
  inutilizáveis — risco R2 do plano, ainda aberto, a tratar quando a tela de
  busca da Fase 4 existir.

---

## [Persistência — verificação] — Precisão de weight e round-trip de coordenadas — 2026-09-14

### O que foi implementado

Somente testes. Duas verificações finais sobre a etapa de persistência,
antes de autorizar a Fase 2. Nenhuma alteração de arquitetura ou de código
de produção.

Acrescentados a `test/data/base_espacial/base_espacial_importer_test.dart`:

- `a coluna SQLite de peso é REAL, não INTEGER`
- `a base real contém pesos com parte decimal` (1.021 de 2.127)
- `pesos decimais reais chegam ao domínio sem truncamento nem arredondamento`
- `nenhum peso da base inteira é truncado no ciclo`
- `arestas paralelas da base sobrevivem ao ciclo sem se colapsarem`
- `REGRESSÃO: peso fracionário sintético sobrevive ao round-trip pelo SQLite`
- `maxImageY persistido vale exatamente 2820.0`
- `o nó persistido guarda SOMENTE a coordenada de domínio`
- `ciclo completo num nó real: CSV → DTO → SQLite → domínio → imagem
  reconstruída com o maxImageY lido do banco`

### Decisões técnicas e por quê

Nenhuma decisão nova. A verificação foi desenhada para provar propriedades
do pipeline, não para reconfirmar o que a Fase 1 já cobria: o `maxImageY`
usado na reconstrução é **lido do metadado no SQLite**, nunca recalculado do
CSV nem fixado em código, justamente para que o teste exercite o ciclo
completo pelo banco.

### Como testar

```
flutter analyze
flutter test
```

### Resultados dos testes

`flutter analyze`: No issues found. `flutter test`: **137 testes** (128 antes).

Precisão de weight — coluna `peso` é `REAL NOT NULL` (conferido via
`PRAGMA table_info(edges)`). Exemplos reais com decimal:

```
edgeId | CSV   | DTO   | SQLite        | domínio
E0294  | 26.2  | 26.2  | 26.2 (double) | 26.2 (double)
E0295  | 78.8  | 78.8  | 78.8 (double) | 78.8 (double)
E0299  | 159.8 | 159.8 | 159.8 (double)| 159.8 (double)
E0303  | 22.2  | 22.2  | 22.2 (double) | 22.2 (double)
```

Verificação ampla: os 2.127 pesos reaparecem idênticos no domínio.
Teste sintético com 123.456789 sobrevive ao round-trip sem arredondamento.

Coordenadas, ciclo completo em `I|POI002`:

```
nodeId              = I|POI002
xCsv                = 1248.5
yImageCsv           = 482.0
maxImageYPersistido = 2820.0   (lido de base_metadata)
xDomain             = 1248.5
yDomain             = 2338.0   (= 2820.0 - 482.0)
yImageReconstruído  = 482.0    (exato)
```

Colunas de `nodes`: id, nome, tipo, x, y, zona, modelo_wc, rua, avenida,
id_expositor, lado — **nenhuma coluna de coordenada de imagem**.

### Problemas encontrados e como foram resolvidos

1. **A verificação anterior de weight era insuficiente.** O relatório da
   etapa de persistência conferiu apenas E0001 = 221, um valor inteiro.
   A base tem **1.021 arestas com parte decimal** — ou seja, o caso mais
   sujeito a truncamento não estava coberto. Corrigido com os testes acima.
   O pipeline estava correto; o que faltava era prova.

2. **A base tem 15 pares de arestas paralelas.** Descoberto porque um teste
   novo falhou: `E2095: DTO 138.0 != domínio 1.0`. A causa não era a
   persistência, e sim o próprio teste, que indexava as arestas por
   `(origem, destino)` e colapsava paralelas.

   Os mesmos dois nós podem estar ligados duas vezes, por vias diferentes e
   com pesos diferentes — por exemplo `I|POI002 ↔ X|Rua 14|Avenida H` existe
   como "Avenida H" (peso 138) e como "Rua 14" (peso 1). Faz sentido: um POI
   de esquina é acessível pela avenida ou pela rua, com custos distintos.
   `(origem, destino, via)` é único na base inteira (conferido).

   Teste corrigido para chavear pela tripla, mais um teste específico
   garantindo que as paralelas não se colapsam na persistência.

   **Isto é relevante para a Fase 2**: o roteador vai operar sobre um
   multigrafo, e a escolha entre duas arestas paralelas muda tanto o custo
   quanto a via — que é justamente o critério de contagem de mudanças de via.

### Pendências / próximos passos

- Fase 2 não iniciada; aguardando autorização.
- Registrar no planejamento da Fase 2 o tratamento de arestas paralelas
  (multigrafo), incluindo o efeito sobre a contagem de mudanças de via.

---

## [Persistência — encerramento] — Achados finais da base espacial — 2026-09-14

Consolidação dos achados da etapa de Integração e Persistência, para
referência da Fase 2 e da monografia. Nenhuma alteração de código nesta
entrada.

### Precisão numérica do peso

- `weight` permanece `double` em todo o pipeline
  `CSV → DTO → SQLite → GraphRepository → GraphEdge`; a coluna SQLite é
  `peso REAL NOT NULL`.
- **1.021 das 2.127 arestas têm parte decimal** — ou seja, o caso sujeito a
  truncamento é a maioria da base, não uma exceção.
- Exemplos conferidos ponta a ponta: E0294 (26.2), E0295 (78.8),
  E0299 (159.8), E0303 (22.2). Todos chegam ao domínio idênticos.
- Teste de regressão com valor sintético **123.456789** garante que uma
  regeneração futura da base, com mais casas decimais, também será
  preservada sem arredondamento introduzido pela aplicação.

### Coordenadas

- **`maxImageY = 2820.0`** persistido em `base_metadata`, derivado da base
  validada — não é default nem constante de código.
- Round-trip validado **através do SQLite**, com o `maxImageY` lido do
  metadado persistido:
  `I|POI002`: xCsv 1248.5 · yImageCsv 482.0 · xDomain 1248.5 ·
  yDomain 2338.0 · yImageReconstruído 482.0 (exato).
- O nó persiste **somente a coordenada de domínio**. Não existe coluna de
  coordenada de imagem; a volta é sempre pela transformação reversível.

### Arestas paralelas — a base é um multigrafo

- **15 pares de arestas paralelas, todas do tipo `ACESSO_POI`** (30 arestas).
  Os mesmos dois nós ligados duas vezes, por vias diferentes e com pesos
  diferentes.
- Exemplo: `I|POI002 ↔ X|Rua 14|Avenida H` existe como via "Avenida H"
  (peso 138) e como via "Rua 14" (peso 1).
- `(origem, destino, via)` é único na base atual — mas isso é uma
  propriedade observada, não uma garantia conceitual.
- **O roteador da Fase 2 deve tratar o grafo como multigrafo**: não colapsar
  adjacência por `(origem, destino)`, e manter cada aresta paralela como
  alternativa independente durante a busca. Escolher uma paralela diferente
  altera o peso e a última via relevante, o que afeta diretamente a contagem
  futura de mudanças de via.

### Peso 1 como piso intencional

- 39 arestas têm peso exatamente 1: `PORTAO` (3), `ACESSO_WC` (6) e
  `ACESSO_POI` (30). Nenhuma aresta da base tem peso abaixo de 1.
- Nas 30 arestas envolvidas em pares paralelos, 28 têm peso 1.
- Esse valor é um **piso intencional para evitar custo zero** quando o POI
  está praticamente sobre o cruzamento — **não é erro de dados** e não deve
  ser "corrigido".

### Consequência direta: POI, POI_WC e CONTROLE não são trânsito

O piso de peso 1 torna concreto o risco descrito no `CLAUDE.md` §7.3: um POI
de esquina ligado por duas arestas de peso 1 vira um atalho de custo quase
nulo entre duas vias.

`POI`, `POI_WC` e `CONTROLE` **não podem ser usados como nós intermediários
de trânsito** — só como origem ou destino. A Fase 2 precisa provar isso com
teste de efeito observável (uma rota entre dois cruzamentos não pode passar
pelo POI, mesmo quando atravessá-lo daria custo menor), e não apenas com
teste estrutural de não expansão.

### Baseline final da etapa

**137 testes**, `flutter analyze` sem nenhuma issue.

---

## [Fase 2] — Roteamento multicritério da base espacial — 2026-09-14

### O que foi implementado

Roteador que implementa o critério oficial da Fase 2: minimizar o número de
mudanças de via, sujeito a `weight <= 1,02 × Dmin`, desempatando pelo menor
peso. Nada de penalidade arbitrária de curva, nada de "escadinha", e o
resultado nunca é chamado de "rota mais rápida" — peso segue sendo custo
geométrico relativo de planta.

**Arquivos criados** (todos em `lib/domain/routing/`):

- `via_progress.dart` — `ViaProgress` (valor imutável com a última via
  nomeada e a contagem de mudanças) e `namedViaSequence`. Concentra a
  semântica de `via == null`.
- `transit_policy.dart` — `TransitPolicy`: quais tipos de nó podem ser
  trânsito. A regra vive no roteador, não na persistência.
- `routing_constants.dart` — fator de tolerância (1,02, configurável),
  folga numérica e `withinLimit`.
- `min_weight_search.dart` — `MinWeightSearch`, Stage A: Dijkstra puro
  (`h = 0`) e `globalMinWeight` para o `Dmin` global.
- `route_plan.dart` — `RoutePlanResult` selado, com `RoutePlanFound`
  (caminho, arestas percorridas, peso, mudanças, destino escolhido, `Dmin`,
  limite, `viaSequence`) e `RoutePlanNotFound`.
- `multicriteria_router.dart` — `MulticriteriaRouter`, Stage B.

**Arquivos modificados**: nenhum. O A* do Módulo 1 segue intacto e em uso
pelos fixtures; o roteador novo é um componente separado, com nome e
responsabilidade próprios.

**Testes criados**: `via_progress_test.dart` (16),
`routing_constants_test.dart` (7), `multicriteria_router_test.dart` (25),
`multicriteria_router_real_base_test.dart` (9).

### Decisões técnicas e por quê

**Modelo de estado.** O estado da busca é `(nodeId, última via nomeada)`, e
não apenas `nodeId`. O custo futuro de mudança de via depende de por qual
via o nó foi alcançado, então dois caminhos que chegam ao mesmo nó por vias
diferentes **não** têm continuações equivalentes e não podem competir.

**Dominância.** Dois rótulos só competem no mesmo estado. Lá, um domina o
outro quando é não pior em peso, não pior em mudanças, e melhor em pelo
menos um. A poda é segura porque, a partir de um mesmo estado, as
continuações são idênticas: qualquer extensão do dominado é igualada ou
batida pela mesma extensão do dominante, e como todo peso é positivo, cortar
prefixo que já estourou o limite também é seguro.

**Ordem da fila: lexicográfica `(mudanças, peso)`.** Estender um rótulo
nunca diminui as mudanças e sempre aumenta o peso, então essa chave cresce
de forma monótona — o primeiro rótulo de destino retirado da fila já é o
ótimo do critério. Isso evita enumerar materialmente todas as rotas, com
justificativa formal em vez de heurística.

**Multigrafo.** A busca percorre `graph.edgesFrom(...)`, que devolve os
objetos de aresta individuais — paralelas incluídas. Não existe adjacência
colapsada por `(origem, destino)` em nenhum ponto. O roteador **não**
depende de `(origem, destino, via)` ser único: ele trabalha sobre as
arestas, não sobre uma chave derivada.

**`via == null`.** Conector sem via nomeada: não conta mudança, não apaga a
última via nomeada, e a primeira via nomeada nunca conta como mudança. Fica
tudo em `ViaProgress`, testável isoladamente.

**Stage A respeita a regra de trânsito.** Se o Dijkstra do `Dmin` pudesse
atravessar um POI, o `Dmin` sairia artificialmente baixo e o limite de 2%
derivado dele estaria errado para todo o resto do cálculo. Há teste
específico afirmando que `dminWeight` é 100, e não 2, no cenário de atalho.

**Múltiplos pontos de aproximação.** `findRoute` recebe o conjunto de todos
os pontos candidatos. `Dmin` é o menor peso até qualquer um deles, o limite
vem desse valor global, e a escolha do ponto acontece depois — nunca antes.

**Folga numérica.** `toleranceRelativeEpsilon = 1e-9`, relativa ao limite.
Foi verificado que ela **não é load-bearing** no caso de fronteira:
`100 * 1.02` arredonda exatamente para `102.0` em ponto flutuante, então
"peso exatamente no limite" passa por aritmética genuína. A folga existe só
para absorver erro de soma acumulada, e há teste mostrando que um peso
0,001 acima do limite continua sendo rejeitado.

### Como testar

```
flutter analyze
flutter test
flutter test test/domain/routing/
```

### Resultados dos testes

`flutter analyze`: No issues found. `flutter test`: **194 testes** (137 de
baseline + 57 novos).

Cenários sintéticos, todos verdes:

| Cenário | Resultado |
|---|---|
| empate em mudanças → menor peso vence | peso 20, 0 mudanças |
| +1% de peso com menos mudanças vence | peso 101, 0 mudanças |
| menos mudanças **fora** dos 2% é rejeitada | devolve peso 100, 1 mudança — não `NotFound` |
| exatamente em `1.02 × Dmin` | aceita: peso 102, 0 mudanças |
| imediatamente acima (102,01) | rejeitada: volta para peso 100, 1 mudança |
| tolerância configurável (1,10) | aceita peso 110, 0 mudanças |
| chegada ao mesmo nó por vias diferentes | escolhe peso 20/0 mudanças, não 19,9/1 mudança |
| paralelas independentes | usa a aresta de peso 10 e ignora a de 9,9 |
| paralelas: escolha inverte com a continuação | usa a de 9,9 quando a via seguinte é a dela |
| múltiplos pontos: escolha global | destino PA2, peso 101, 1 mudança (PA1 seria 100/3) |
| ponto fora da tolerância não participa | destino PA_B, peso 101, 0 mudanças |
| POI / POI_WC / CONTROLE como atalho | rota A→B direta, peso 100, `Dmin` 100 (não 2) |
| o atalho seria mais barato se permitido | com nó comum: peso 2 via o nó do meio |
| POI como destino | alcançado, peso 1 |
| POI_WC como destino | alcançado |
| CONTROLE como origem | sai normalmente, 0 mudanças |
| CONTROLE bloqueado como intermediário mas válido como origem | ambos comprovados |
| `Rua A → null → Rua B` | 1 mudança |
| `Rua A → null → Rua A` | 0 mudanças |
| `null → Rua A` | 0 mudanças |
| componentes desconexos | `RoutePlanNotFound` |
| destino só atrás de POI | `RoutePlanNotFound` |

Regressões sobre a base real persistida (lida do SQLite após a importação):

```
=== Rotas reais (Fase 2) ===

X|Rua 16|Avenida I -> X|Rua 4|Avenida F
  Dmin              : 2582.0
  limite (1.02*Dmin): 2633.64
  weight escolhido  : 2582.0
  mudanças de via   : 2
  nós no caminho    : 15
  sequência de vias : Avenida I -> Rua 5 -> Avenida F

C|CTR001 -> I|POI002
  Dmin              : 345.0
  limite (1.02*Dmin): 351.90000000000003
  weight escolhido  : 345.0
  mudanças de via   : 1
  nós no caminho    : 5
  sequência de vias : Rua 16 -> Avenida I

C|CTR001 -> EXP001 (2 pontos de aproximação)
  Dmin              : 1428.2
  limite (1.02*Dmin): 1456.7640000000001
  weight escolhido  : 1428.2
  mudanças de via   : 1
  ponto escolhido   : P|PA0001
  nós no caminho    : 13
  sequência de vias : Avenida J -> Rua 11
```

Propriedades verificadas de forma global, não por amostra única:

- 1.099 nós e 2.127 arestas no grafo roteado;
- 15 pares / 30 arestas paralelas preservados e acessíveis pelos dois
  extremos (característica desta versão da base, não invariante);
- em ~35 rotas reais entre cruzamentos: nenhum nó restrito como passagem,
  nenhum estouro do limite de 2%, e `viaChanges == viaSequence.length - 1`
  em todas;
- o caminho é contíguo (cada aresta liga os nós consecutivos) e a soma dos
  pesos das arestas confere com o peso reportado;
- para todos os pares de vizinhos de `I|POI002`, nenhuma rota passa pelo
  POI, apesar de ele ter arestas de peso baixo para quatro cruzamentos.

### Problemas encontrados e como foram resolvidos

1. **A busca não terminava na base real.** Os 45 testes sintéticos passaram
   de primeira, mas o primeiro teste contra a base real estourou 600s.

   A investigação (instrumentação temporária contando pops, admissões e
   tamanho de fronteira) mostrou o quadro: apenas **158 estados**
   distintos, porém **uma única fronteira com mais de 45 mil rótulos**, e
   praticamente toda candidata sendo admitida.

   A causa era a definição de dominância. Eu usava dominância **estrita**
   também para recusar candidatos — e dominância estrita exige melhora em
   pelo menos uma dimensão. Então dois rótulos com `(mudanças, peso)`
   **exatamente iguais** no mesmo estado não se eliminavam: ambos ficavam na
   fronteira e ambos eram reexpandidos. Nesta base, caminhos de peso
   idêntico são comuns, o que gerou explosão combinatória.

   Correção: a fronteira passou a recusar por **dominância fraca** (não pior
   em nenhuma das duas dimensões, empate incluído), mantendo a dominância
   estrita para a remoção. É seguro e não é enfraquecimento: se um rótulo já
   presente é `<=` nas duas dimensões, qualquer extensão do candidato é
   igualada pela mesma extensão dele — inclusive quanto ao limite de peso —
   e o critério pede *uma* rota ótima, não todas as empatadas.

   Depois da correção, cada rota real resolve entre 2 e 23 ms. O Stage A
   (Dijkstra) já era 11 ms desde o início; o problema era todo do Stage B.

   Registro metodológico: os cenários sintéticos eram pequenos demais para
   expor o problema. Foi a base real que o revelou — e vale como exemplo do
   que o próprio prompt V3 alerta, de que testes superficiais passam.

2. **Prints do diagnóstico sumiam.** Ao instrumentar dentro de
   `flutter test`, a saída era engolida quando o teste estourava o timeout.
   Contornado rodando a busca por um script Dart temporário fora do test
   runner (com `stdout.writeln`), o que deu saída imediata. O script foi
   removido depois.

   Esse desvio revelou um detalhe de acoplamento: `BaseEspacialLoader`
   importa `flutter/services.dart` por causa do `rootBundle` usado em
   `loadFromAssets`, o que arrasta o Flutter inteiro para quem só quer o
   `loadFromContents` puro. Não alterei nada — mas separar o caminho de
   asset do parsing puro é uma limpeza possível no futuro.

3. **O `|` dos ids de nó quebra a linha de comando no Windows.** Passar
   `C|CTR001` como argumento fez o shell interpretar o pipe, e várias rotas
   pareceram travar quando na verdade nem rodaram. Resolvido iterando os
   casos dentro do próprio Dart. Custou uma rodada de diagnóstico errado —
   por um momento pareceu que a correção de dominância tinha resolvido só um
   caso.

4. **Verificação por mutação dos testes.** Como vários testes passaram de
   primeira, apliquei mutações deliberadas na implementação para confirmar
   que eles têm dentes:

   - estado reduzido a `nodeId` (ignorando a via) → falham os 2 testes de
     estado/dominância e 1 de paralelas;
   - `isTransitable` sempre `true` → falham os 3 testes de POI/POI_WC/
     CONTROLE como atalho, o de CONTROLE intermediário e o de ausência de
     rota atrás de POI;
   - epsilon inflado para 1% → falha o teste de "imediatamente acima do
     limite" e os de `RoutingConstants`.

   Todas as mutações foram revertidas; a suíte final roda sobre a
   implementação íntegra.

### Pendências / próximos passos

- **Fase 3 não iniciada** (instruções em texto, esquerda/direita).
- O A* de `lib/domain/routing/astar.dart` continua existindo e sendo usado
  pelos testes/fixtures do Módulo 1. Ele **não** foi substituído
  silenciosamente: o roteador novo é outro componente. Vale decidir depois
  se o A* antigo continua ou é aposentado.
- `SampleCorridorGraph` tem todas as arestas na mesma via, então não
  exercita o critério de mudanças de via. A Fase 2 usou fixtures sintéticos
  próprios, construídos dentro dos testes; um fixture compartilhado com
  várias vias pode ser útil na Fase 3.
- A base ABCasa continua fora do boot do app: o roteador novo é exercitado
  apenas por testes.
- `MinWeightSearch` usa Dijkstra puro. Trocar por A* com heurística de
  Manhattan é possível (os pesos são L1, logo admissível), mas só vale com
  verificação de que as rotas não mudam — e o desempenho atual não pede isso.

---

## [Fase 2 — encerramento] — Confirmação final e achados metodológicos — 2026-09-15

### Confirmação da suíte após a correção de dominância

A suíte completa foi executada **depois** da troca de dominância estrita por
dominância fraca na rejeição de candidatos — não são resultados reaproveitados
da execução anterior:

```
flutter analyze  -> No issues found
flutter test     -> 194 testes, todos passando
```

Os 137 testes de baseline continuam passando, os 57 novos da Fase 2 também,
e a semântica definida antes da correção permanece inalterada: os cenários
sintéticos de tolerância, dominância, multigrafo, `via == null` e
não-transitabilidade produzem exatamente os mesmos resultados de antes.

### Achado — explosão de labels por dominância estrita

Diagnóstico da execução que travou:

- os 45 testes sintéticos passaram normalmente;
- o primeiro teste contra a base real não terminou em 600s;
- instrumentação temporária mostrou **158 estados** distintos e uma única
  fronteira chegando a **~45 mil labels**, com quase toda candidata sendo
  admitida.

**Causa.** A rejeição de candidatos usava dominância **estrita**, que exige
melhora em pelo menos uma dimensão. Labels exatamente equivalentes no mesmo
estado — mesmas mudanças de via e mesmo peso — não se eliminavam: os dois
ficavam na fronteira e os dois eram reexpandidos. Caminhos de peso idêntico
são comuns nesta base, o que produziu explosão combinatória.

**Correção.** A fronteira passou a rejeitar por **dominância fraca**
(igualdade incluída): descarta o candidato quando já existe label com
`existing.viaChanges <= candidate.viaChanges` e
`existing.weight <= candidate.weight`. A dominância estrita segue em uso
apenas para remover labels já superados.

**Justificativa.** O estado é `nodeId + última via nomeada relevante`. Labels
com mesmo estado, mesmas mudanças e mesmo peso têm continuações equivalentes
— qualquer extensão de um é igualada pela mesma extensão do outro, inclusive
quanto ao limite de peso. Manter ambos não acrescenta solução nova.

Após a correção, as rotas reais voltaram a terminar normalmente. Os tempos
observados naquela execução (2 a 23 ms por rota; Stage A em 11 ms) ficam
registrados como diagnóstico daquele momento, **não** como requisito
permanente de desempenho — dependem da máquina.

### Achado metodológico — verificação por mutação

Quarto aprendizado metodológico do desenvolvimento, junto de:

1. parsing CSV com vírgulas entre aspas (Fase 1);
2. falso isolamento usando `inMemoryDatabasePath` (persistência);
3. colapso incorreto do multigrafo em teste chaveado por
   `(origem, destino)` (persistência);
4. verificação por mutação da suíte da Fase 2.

Como os testes sintéticos iniciais passaram rapidamente, foram aplicadas
mutações deliberadas na implementação para verificar se a suíte realmente
detecta violações das propriedades críticas:

| Mutação temporária | Testes que falharam |
|---|---|
| estado reduzido a `nodeId` (ignorando a via) | 2 de estado/dominância + 1 de arestas paralelas |
| `isTransitable` sempre `true` | 3 de POI/POI_WC/CONTROLE como atalho + CONTROLE intermediário + ausência de rota atrás de POI |
| epsilon inflado de 1e-9 para 1% | "imediatamente acima do limite" + testes de `RoutingConstants` |

Cada mutação foi revertida após o experimento, e a suíte final roda sobre a
implementação íntegra.

Isso é evidência de que os testes não estão apenas reproduzindo a
implementação: eles detectam violações reais das regras do domínio.

### Pendência registrada — acoplamento do BaseEspacialLoader

```
BaseEspacialLoader
    ↓
flutter/services.dart
    ↓
rootBundle
```

O acoplamento existe por causa de `loadFromAssets`. Consequência prática:
quem quer apenas o `loadFromContents` (puro) acaba arrastando o Flutter
inteiro — foi o que impediu rodar um script de diagnóstico com `dart run`
durante a Fase 2.

Separar futuramente o carregamento de asset Flutter do parsing puro reduz
esse acoplamento. **Não alterado agora**: não pertence à Fase 2.
