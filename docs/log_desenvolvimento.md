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

---

## [Fase 3] — Geração de instruções de navegação em texto — 2026-09-15

### Objetivo

Transformar um `RoutePlanFound` já calculado pela Fase 2 em uma sequência
determinística de instruções textuais, como domínio puro e independente de
UI, para a Fase 4 consumir sem recalcular geometria.

### Auditoria prévia do RoutePlan

Confirmado antes de escrever qualquer classe:

- `RoutePlanFound.edges` é `List<GraphEdge>` e guarda os **objetos de aresta
  exatos** que o roteador percorreu (montados em `_buildPlan` a partir da
  cadeia de rótulos, com as arestas vindas de `graph.edgesFrom`).
- `GraphEdge` **não** sobrescreve `==` nem `hashCode`, então a identidade é
  por referência. É exatamente o que a Fase 3 precisa: a aresta do plano é
  distinguível de uma paralela equivalente.
- `GraphNode` sobrescreve `==` por `id`, o que é irrelevante aqui — nós são
  inequívocos por id.

Conclusão: o plano preserva informação suficiente. Em nenhum ponto da Fase 3
se procura "uma aresta entre A e B".

### Classes criadas

Namespace novo, `lib/domain/instructions/`:

- `turn_direction.dart` — `TurnDirection` (left/right/straight),
  `TurnGeometryConstants` e `classifyTurn`.
- `route_instruction.dart` — `RouteInstructionKind`
  (departure/continueAhead/turnLeft/turnRight) e `RouteInstruction`.
- `route_checkpoint.dart` — `RouteCheckpointKind`
  (origin/viaChange/arrival) e `RouteCheckpoint`.
- `route_instruction_generator.dart` — `RouteInstructionGenerator` e
  `RouteInstructions`.
- `route_instruction_renderer.dart` — `RouteInstructionRenderer`, texto em
  português.

Nenhum arquivo existente foi modificado.

### Decisões técnicas e por quê

**Segmentação por via, verbo pela geometria.** A rota é quebrada em trechos
de via; a geometria decide apenas *qual ação* anunciar naquele ponto. Isso
resolve as duas armadilhas do requisito de uma só vez:

- mudança de via com trajetória reta gera `continueAhead`, não "vire" — a
  instrução existe porque o nome da via mudou, mas o verbo vem da geometria;
- variação geométrica dentro da mesma via não gera instrução nenhuma, porque
  só limite de trecho produz instrução. É o que impede curva falsa vinda da
  digitalização da planta.

**Seno normalizado em vez de produto vetorial cru.** O produto cru cresce
com o comprimento dos vetores, então o mesmo ângulo daria valores de ordens
de grandeza diferentes em trecho curto e longo. Dividindo pelos módulos, o
limiar fica independente de escala. Limiar: `sin(15°) ≈ 0,2588`. A malha da
ABCasa é um grid alinhado aos eixos (ruas em `y` constante, avenidas em `x`
constante), então curvas reais dão seno 1,0 e retas dão 0,0 — os 15° separam
com folga e ainda absorvem ruído. Há teste nos dois lados do limiar (14° é
reto, 16° é curva).

**Trecho degenerado não inventa direção.** Se um dos vetores tem módulo
abaixo de `1e-6`, `classifyTurn` devolve `straight`. Regra determinística e
conservadora: uma instrução de "continue" equivocada desorienta menos que
uma curva que não existe.

**Chegada fundida na última perna.** O último trecho carrega
`endsAtDestination = true` em vez de existir instrução separada de chegada.
Para `N` mudanças reais de via saem exatamente `N + 1` instruções, nunca
`N + 2`. O evento de chegada continua disponível para a Fase 4 por
`endsAtDestination`, por `destinationNode` e pelo checkpoint
`RouteCheckpointKind.arrival`.

Consequência deliberada: `RouteInstructionKind` **não** tem valor `arrival`.
A chegada é um atributo do último trecho, não uma ação separada. Isso é o que
faz a regra da última perna valer por construção, em vez de depender de o
renderer "lembrar" de fundir.

**Via única dá uma única frase.** Origem e destino na mesma via, sem mudança
real, produz exatamente uma instrução: "Siga pela Avenida J até o destino."

**`via == null` segue transparente.** Mesma semântica da Fase 2
(`ViaProgress`): não abre trecho, não conta mudança, não apaga a via
corrente. `Avenida J → null → Avenida J` é um trecho só; a primeira via
nomeada após um conector é partida, não curva.

**Nome do destino no texto.** O renderer cita o nome do nó quando ele é um
lugar citável (`exhibitorAccess`, `pointOfInterest`, `poiWc`) e diz "o
destino" caso contrário — um cruzamento tem nome técnico ("Rua 16 × Avenida
J"), que soaria mal como destino de frase.

**Texto no domínio, divergindo do Módulo 3.** O M3 mantinha texto fora do
domínio de propósito. A Fase 3 diverge: as frases são parte do que esta fase
entrega e precisa testar. Segue código puro, sem Flutter, isolado em um
arquivo só, de modo que a Fase 4 possa trocar a redação sem tocar no gerador.

### Convenção espacial

Cálculo feito **exclusivamente** com coordenadas de domínio: `+x` direita,
`+y` **cima**. A inversão do eixo Y da planta acontece só na fronteira de
importação (`yDominio = maxImageY - yImagem`); a Fase 3 não aplica nenhuma
inversão nova e nunca toca coordenada crua de imagem/CSV.

Fórmula: `cross = incoming.x * outgoing.y - incoming.y * outgoing.x`, com
`cross > 0` = esquerda, `cross < 0` = direita, `≈ 0` = reto.

### Caso real usado para validar esquerda/direita

Geometria conferida diretamente nos dados (coordenadas de domínio):

- **Avenida J** é vertical: todos os nós em `x = 1514,0`;
- **Rua 16** é horizontal: todos os nós em `y = 2529,0`;
- `X|Rua 16|Avenida J = (1514,0 ; 2529,0)` é o extremo **norte** da Avenida J;
- `X|Rua 16|Avenida K = (1636,0 ; 2529,0)` fica a **leste**;
- `X|Rua 16|Avenida I = (1293,0 ; 2529,0)` fica a **oeste**.

Arestas reais usadas: `E0198` (Rua 15→Rua 16 pela Avenida J), `E0002`
(Avenida J→Avenida K pela Rua 16) e `E0001` (Avenida I→Avenida J pela Rua 16).

Casos ancorados, com expectativa escrita explicitamente e **não** calculada
pela fórmula da implementação:

| Movimento físico | Esperado |
|---|---|
| subindo a Avenida J, entra na Rua 16 para **leste** | `TurnDirection.right` — "Vire à direita na Rua 16 e siga até o destino." |
| subindo a Avenida J, entra na Rua 16 para **oeste** | `TurnDirection.left` — "Vire à esquerda na Rua 16 e siga até o destino." |
| subindo a Avenida J, segue reto | uma única instrução, sem curva |

O espelho também é caso real da base, não sintético. Um teste separado
confirma antes que a geometria pressuposta (Avenida J vertical, Rua 16
horizontal, Avenida K a leste) realmente corresponde aos dados.

### Resultado da mutação do eixo Y

Mutação temporária aplicada em `classifyTurn`, invertendo o sinal como se o
eixo fosse de imagem:

```dart
return sine > 0 ? TurnDirection.right : TurnDirection.left; // MUTACAO
```

Os **dois** testes ancorados na planta real falharam, como esperado:

```
Âncora semântica do eixo Y na planta real
  subindo a Avenida J e entrando na Rua 16 para LESTE: vire à DIREITA   [FALHOU]
  espelho: ... para OESTE: vire à ESQUERDA                              [FALHOU]
```

Mutação revertida imediatamente, ausência de resíduo verificada por `grep`,
e a suíte completa reexecutada em seguida: 237 testes passando, analyze
limpo.

### Relação com o Módulo 3 e isolamento do Módulo 5

Auditoria do código anterior de instruções (`lib/domain/navigation/`):

- `NavigationInstruction` é `(type, node)` — não carrega via nem aresta, logo
  não consegue representar nem a via nem a identidade de aresta que a base
  multigrafo exige;
- `NavigationInstructionType` não tem como distinguir "mudou de via seguindo
  reto" de "virou";
- `NavigationInstructionDeriver` deriva curva por `atan2` sobre nós, o que
  só servia ao corredor sintético do M3;
- consumidores atuais: o Módulo 5 (`checkpoint_tracker`,
  `confidence_evaluation`) e as três telas de feature.

Decisão: **não tocar no M3**. Forçar o modelo novo dentro dele quebraria o
M5 e as telas, sem ganho. Os tipos novos vivem em namespace separado. O que
se reaproveitou foi a *convenção*, não o código: o M3 já usava `+y` para
cima com positivo = esquerda, e a Fase 3 mantém a mesma orientação.

Do M5 não se reaproveitou nada: nenhum `expectedDistance`, nenhum
`distanceMeters`, nenhuma confiança por pedômetro, nenhum avanço automático.
`RouteCheckpoint` é só um ponto lógico da rota — sem score, sem detecção
automática.

### Como testar

```
flutter analyze
flutter test
flutter test test/domain/instructions/
```

### Resultados dos testes

`flutter analyze`: No issues found. `flutter test`: **237 testes** (194 de
baseline + 43 da Fase 3).

Testes adicionados:

- `turn_direction_test.dart` (14) — direções cardinais nos quatro sentidos,
  reto, limiar de 15° dos dois lados, trechos degenerados, independência de
  escala;
- `route_instruction_generator_test.dart` (22) — rota trivial, via única com
  exatamente 1 frase, curvas esquerda/direita, mudança nominal de via com
  geometria reta, variação pequena dentro da mesma via, trecho curto,
  `via == null` nos quatro cenários, regra da última perna (2 mudanças → 3
  frases), multigrafo por identidade de aresta, checkpoints em ordem,
  ausência de distância física, ordem das instruções;
- `route_instructions_real_base_test.dart` (7) — conferência da geometria da
  base, os dois casos ancorados, reto real, paralelas reais do `I|POI002`, e
  quatro rotas reais completas com verificação de propriedades.

Rotas reais inspecionadas:

```
X|Rua 16|Avenida I -> X|Rua 4|Avenida F   (2 mudanças, 3 instruções)
  Siga pela Avenida I.
  Vire à direita na Rua 5.
  Vire à esquerda na Avenida F e siga até o destino.

C|CTR001 -> I|POI002                      (1 mudança, 2 instruções)
  Siga pela Rua 16.
  Vire à esquerda na Avenida I e siga até Praça de Alimentação.

C|CTR002 -> W|WC001                       (1 mudança, 2 instruções)
  Siga pela Rua 5.
  Vire à esquerda na Avenida K e siga até WC Rua 16 / Avenida K — módulo
  oeste, sobre TOPMAX.

X|Rua 10|Avenida G -> P|PA0001            (1 mudança, 2 instruções)
  Siga pela Avenida G.
  Vire à direita na Rua 11 e siga até 3UD PLASTIC.
```

Propriedades verificadas por assert nessas rotas: contagem
`instruções == viaChanges + 1`; primeira instrução é partida na origem; só a
última fecha no destino; índices e checkpoints sequenciais;
`checkpoints == instruções + 1`; as arestas dos trechos reproduzem
`plan.edges` por **identidade** (`same`), na ordem, sem nenhuma aresta de
fora do plano; as vias das instruções batem com `plan.viaSequence`; nenhum
texto com unidade de distância; nenhuma frase só de chegada.

### Problemas encontrados e como foram resolvidos

1. **Asserção própria errada sobre "sem metros".** Escrevi um teste que
   proibia qualquer dígito no texto, e ele falhou em "Vire à direita na Rua
   16." — o dígito é do **nome da via**, perfeitamente legítimo. A
   propriedade real é ausência de distância física, não de dígitos.
   Corrigido para procurar unidade/quantidade de distância
   (`\d+\s*(m|km|metros?)`, "metro", "faltam"), mantendo a força do teste
   sem proibir nome de via com número. O bug era do teste, não da
   implementação.

2. **Helper morto no gerador.** A primeira versão terminava com uma função
   `segmentStartNode` que só devolvia `instruction.decisionNode`. Removida,
   junto do import que ficou órfão.

### Limitações e pendências

- **Rótulo de banheiro longo demais para frase.** A instrução do `W|WC001`
  sai como "... siga até WC Rua 16 / Avenida K — módulo oeste, sobre
  TOPMAX.", que repete a via e é longa. O prompt original da V3 previa um
  tratamento próprio para banheiro TERMINAL ("siga até o fim da {via}"), mas
  isso não estava no escopo desta rodada — **não implementado de propósito**,
  registrado para decisão.
- Inversão de sentido (~180°) cai em `straight`, porque o seno é ~0 nos dois
  extremos. Não ocorre nas rotas do ExpoGo, já que o roteador minimiza peso e
  voltar sobre o próprio caminho nunca é ótimo. Documentado no código.
- O renderer gera português fixo, sem internacionalização.
- Fase 4 não iniciada: nada de mapa, tela, câmera, HUD ou sensores.

---

## [Fase 3 — extensão] — Destino amigável e WC TERMINAL — 2026-09-15

### Decisão definitiva sobre chegada

**Não criar `RouteInstructionKind.arrival`.** A chegada continua
representada por `RouteInstruction.endsAtDestination`,
`RouteInstruction.destinationNode` e `RouteCheckpointKind.arrival`.

Justificativa: sem um valor de enum para chegada, a regra "N mudanças reais
de via → N + 1 instruções" vale **por construção**. Se existisse um tipo
`arrival`, evitar a frase redundante passaria a depender de o renderer
lembrar de fundir — uma garantia que se perde na primeira alteração
distraída. A Fase 4 continua com o evento de chegada disponível pelos três
caminhos acima.

### Caminho completo de `modelo_wc`

Auditado etapa por etapa antes de qualquer alteração:

| Etapa | Situação antes desta rodada |
|---|---|
| `nos.csv`, coluna 10 | existe |
| `BaseEspacialNodeRow.modeloWc` | existe (parser, linha 151) |
| SQLite `nodes.modelo_wc TEXT` | existe desde o schema v2 |
| `BaseEspacialImporter` | grava |
| `GraphRepository.nodeToRow` / `insertNode` | gravam |
| `GraphRepository.readNodeAttributes` | lê a linha crua |
| **`GraphNode`** | **não tinha o campo** |
| `GraphRepository.nodeFromRow` | **descartava o valor** |
| `RoutePlanFound.path` | consequentemente não carregava |

Ou seja: o dado já estava persistido e chegava até a borda do domínio, mas
`nodeFromRow` o descartava ao montar o `GraphNode`.

**Mudança mínima aplicada** — propagação local, sem expansão arquitetural:

- novo enum `WcLayout { terminal, interior }` em `graph_node.dart`, com
  `fromCsv` que devolve `null` para vazio e **lança** para valor
  desconhecido (nunca padrão silencioso);
- `GraphNode.wcLayout`, parâmetro **opcional** (default `null`);
- `GraphRepository.nodeFromRow` passa a mapear a coluna;
- `BaseEspacialImporter.toGraphNode` passa a mapear o DTO.

Impacto medido antes de decidir: **32 construções de `GraphNode` em 14
arquivos**. Como o parâmetro é opcional, nenhuma delas precisou mudar.
**Sem** alteração de schema, **sem** migração, **sem** alteração dos CSVs,
**sem** reconstrução de pipeline.

### TERMINAL cadastral não é conclusão espacial

Regra implementada em `via_terminal_rule.dart`
(`isViaTerminalDestination`), exigindo as **duas** dimensões:

1. **Cadastral**: `type == poiWc` **e** `wcLayout == terminal`.
2. **Topológica**, tudo junto:
   - grau navegável do destino `== 1`;
   - a aresta incidente pertence a uma via nomeada;
   - essa via é a mesma pela qual a rota chegou (`approachVia`);
   - o vizinho é um nó transitável;
   - o vizinho é o **último ponto navegável** da via na direção do destino —
     nenhum outro ponto navegável da via fica além dele.

O tipo do nó entrou na condição 1 depois de um teste próprio expor o furo:
sem ele, um ponto de aproximação de expositor com `modelo_wc` incoerente
receberia "até o fim", justamente o que o requisito proíbe.

Nós não transitáveis são excluídos ao procurar "pontos além do vizinho":
sem isso, um banheiro gêmeo na mesma coordenada apareceria como ponto além e
invalidaria o caso — foi o que aconteceu na primeira versão da auditoria.

**Nenhuma heurística de string.** Nada olha prefixo "WC", texto após
travessão, a palavra "módulo" ou endereço embutido no rótulo.

### Auditoria estrutural dos TERMINAL da base atual

Dos **24** nós com `modelo_wc == TERMINAL` (todos `POI_WC`; os outros 8
`POI_WC` são `INTERIOR`):

- **21 satisfazem** a regra completa;
- **3 não satisfazem** e por isso **não** recebem "até o fim":

| Nó | Motivo |
|---|---|
| `W|WC027` | grau 2 — liga-se a `Rua 6` **e** a `Rua 4`, não é folha |
| `W|WC023` | coordenada coincidente com a do vizinho: sem direção, não há "fim" a afirmar |
| `W|WC024` | idem |

Padrão dos válidos: aresta `ACESSO_WC` de peso 120, vizinho `CRUZAMENTO`, WC
120 unidades além do vizinho ao longo da via.

Esses números (24/8, 21/3) são **propriedades desta versão da base**, não
constantes de domínio. Os testes que os fixam dizem isso explicitamente.

### WC real usado no teste

`W|WC001`, conferido nos dados e com expectativa escrita explicitamente:

```
modelo_wc   = TERMINAL
tipo        = POI_WC
coordenadas = (1636,0 ; 2649,0)   [domínio, +y para cima]
grau        = 1
aresta      = ACESSO_WC, via "Avenida K", peso 120
vizinho     = X|Rua 16|Avenida K = (1636,0 ; 2529,0), CRUZAMENTO
```

O teste prova, sobre o grafo: o cadastro, o grau 1, a via da aresta, o tipo
do vizinho, que nenhum cruzamento da Avenida K fica além do vizinho, e que o
WC está além dele. Só então fixa o texto esperado:

```
Vire à esquerda na Avenida K e siga até o fim.
```

### Comportamentos fixados

| Caso | Resultado |
|---|---|
| TERMINAL válido, mesma via | "Siga pela Avenida K até o fim." |
| TERMINAL válido após curva | "Vire à esquerda na Avenida K e siga até o fim." |
| TERMINAL com grau > 1 | **não** afirma o fim |
| TERMINAL coincidente com o vizinho | **não** afirma o fim |
| TERMINAL com ponto navegável além do vizinho | **não** afirma o fim |
| via de chegada ≠ via do acesso terminal | **não** afirma o fim |
| `WcLayout.interior` | **não** afirma o fim |
| expositor, POI, cruzamento, porta (folhas) | **não** afirmam o fim |
| expositor com `wcLayout` incoerente | **não** afirma o fim |
| sem grafo informado | **não** afirma o fim (fallback determinístico) |

### destinationLabel

`RouteInstructionRenderer.render` e `renderAll` passaram a aceitar
`destinationLabel` opcional, que **prevalece** sobre o rótulo técnico do nó.
Label em branco cai no fallback. Ausente, o comportamento anterior é
preservado: nome do nó quando é lugar citável, senão "o destino".

`renderAll` também aceita `graph` opcional; com ele, a última instrução é
avaliada pela regra do terminal. Sem ele, a regra nunca é aplicada — a
confirmação topológica é impossível sem o grafo, e afirmar "o fim" sem
confirmação seria exatamente o erro que a regra existe para evitar.

Quando a regra confirma o terminal, a formulação do fim da via **vence** o
`destinationLabel`: a informação navegacional útil ali é o terminal, não o
nome do módulo. Comportamento determinístico e coberto por teste.

### `nome_curto` adiado para a Fase 4

Não adicionado ao `nos.csv`. Alterar o CSV agora mexeria em parser, DTO,
persistência, importador e testes de regressão sem necessidade. Fica
registrado para a Fase 4: **avaliar campo estruturado `nome_curto`/
`displayName` para POIs**, preservando a descrição técnica completa para
rastreabilidade. Até lá, `destinationLabel` cobre a necessidade de
apresentação.

### Geometria preservada

Nada alterado: seno normalizado, limiar `sin(15°)`, vetor degenerado
`< 1e-6` → `straight`. Os testes de 14° e 16° continuam verdes, e os dois
casos ancorados Avenida J → Rua 16 (leste = direita, oeste = esquerda)
foram reexecutados especificamente e passam.

### Como testar

```
flutter analyze
flutter test
flutter test test/domain/instructions/
```

### Resultados

`flutter analyze`: No issues found. `flutter test`: **268 testes**
(237 antes desta extensão + 31 novos).

Testes adicionados:

- `via_terminal_rule_test.dart` (23) — TERMINAL válido na mesma via e após
  curva; os quatro modos de invalidação estrutural; INTERIOR; WC sem
  cadastro; expositor/POI/cruzamento/porta folhas; expositor com cadastro
  incoerente; `destinationLabel` prevalecendo, em branco e ausente; label
  não vencendo o terminal; via única e última perna preservadas;
  `WcLayout.fromCsv` incluindo valor desconhecido.
- `route_instructions_real_base_test.dart` (+8) — `W|WC001` com cadastro e
  topologia provados nos dados; o texto "até o fim"; fallback sem grafo;
  auditoria programática dos 24 TERMINAL (21 válidos, 3 nomeados); os 3
  inválidos não recebem a formulação; os 8 INTERIOR não recebem; 200 folhas
  não-WC não recebem; `destinationLabel` em WC real.

### Problemas encontrados

1. **Furo na própria regra, exposto por teste.** A primeira versão checava
   só `wcLayout == terminal`, sem o tipo do nó. Um ponto de aproximação com
   cadastro incoerente recebia "até o fim". Corrigido exigindo
   `type == poiWc`, e o teste que documentava o comportamento errado foi
   reescrito para afirmar o correto.

2. **Auditoria inicial subcontou os válidos (13/24).** A primeira versão da
   checagem considerava qualquer nó da via como "ponto além do vizinho",
   inclusive os próprios banheiros gêmeos na mesma coordenada. Restringindo
   a nós transitáveis, o número real é 21/24 — e os 3 restantes são
   exceções estruturais legítimas, não artefato.

### Limitações

- **Rótulo técnico ainda é o fallback.** Para WC `INTERIOR` e para os 3
  TERMINAL estruturalmente inválidos, o texto continua citando o rótulo
  completo da base (ex.: "WC Rua 16 / Avenida K — módulo oeste, sobre
  TOPMAX"), a menos que a Fase 4 informe `destinationLabel`. Resolver isso
  na fonte é o item `nome_curto` adiado.
- `W|WC027` (grau 2) é uma exceção estrutural da base, não um defeito do
  código. Se o cadastro pretendia que ele fosse terminal de uma das duas
  vias, a correção é na base.
- Fase 4 não iniciada.

---

## [Fase 3 — encerramento] — Pendências da base e congelamento funcional — 2026-09-15

### Diagnóstico externo dos três WC TERMINAL incompatíveis

A investigação da fonte confirmou que o comportamento do código está
correto: nos três casos, recusar a instrução espacial forte foi o resultado
certo, porque os dados não a sustentam.

**Nada foi alterado nesta execução** — nem base, nem código, nem exceções.

### Pendências para uma futura regeneração controlada da base

Estas correções pertencem à fonte, não ao código, e devem preferencialmente
sair juntas em **uma única regeneração controlada**, seguida da suíte
completa de regressão espacial.

**1. `W|WC027` — reclassificar TERMINAL → INTERIOR**

Está cadastrado como `TERMINAL`, mas tem duas vias de acesso (`Rua 6` e
`Rua 4`) e grau 2. Um nó ligado a duas vias não é o fim de nenhuma delas,
então semanticamente o cadastro correto é `INTERIOR`.

**2. `W|WC023` e `W|WC024` — revisar/preencher a Via de Acesso**

A Via de Acesso está ausente/incompleta na origem usada para gerar a base. O
fallback da geração os posicionou sem trecho terminal coerente — daí a
coordenada coincidente com a do vizinho, que é o que impede afirmar "o fim".

Há indicação de que a `Rua 9` seja a via correta de acesso, mas isso
**precisa ser validado contra a planta** antes de qualquer alteração. Não foi
assumido nem corrigido automaticamente.

Se, depois da validação, eles forem realmente terminais, corrigir também o
posicionamento/topologia para que o WC fique além do último ponto navegável
da via.

**3. POIs — avaliar `nome_curto`/`displayName`**

Campo estruturado de apresentação para POIs, preservando a descrição técnica
completa para rastreabilidade. Hoje o fallback textual cita o rótulo
completo da base (ex.: "WC Rua 16 / Avenida K — módulo oeste, sobre
TOPMAX") quando a Fase 4 não informa `destinationLabel`.

### O que NÃO foi feito, de propósito

Nenhuma exceção para esses casos entrou no código:

- nenhum ID de nó (`W|WC023`, `W|WC024`, `W|WC027`) aparece em
  `lib/` — apenas em testes, e ali como característica documentada da
  versão atual da base;
- a validação topológica não foi relaxada;
- a regra continua exigindo classificação cadastral **mais** confirmação
  topológica, nunca `wcLayout == terminal` isolado;
- CSV, XLSX, schema e base intactos.

A propriedade que se quer preservar é justamente esta: **quando os dados são
incoerentes, a instrução espacial forte é recusada** em vez de afirmar algo
que a malha não sustenta.

### Fase 3 congelada funcionalmente

Aprovado e encerrado. Permanecem em vigor: `RoutePlan` preservando a
`GraphEdge` exata; suporte a multigrafo; segmentação por via; `via == null`
transparente; seno normalizado com limiar `sin(15°)`; vetor degenerado →
`straight`; `+Y` para cima; testes reais Avenida J / Rua 16; última perna
combinada com a chegada; via única → uma instrução; `endsAtDestination`;
`destinationNode`; `RouteCheckpoint.arrival`; ausência de
`RouteInstructionKind.arrival`; `destinationLabel` opcional; `WcLayout` no
`GraphNode`; validação semântica **e** topológica do WC TERMINAL.

### Resultados finais da Fase 3

`flutter analyze`: No issues found. `flutter test`: **268 testes passando**.

---

## [Correção documental] — Diagnóstico revisado dos WC TERMINAL — 2026-09-15

Esta entrada **corrige** o diagnóstico registrado na entrada
`[Fase 3 — encerramento]` do mesmo dia. Nenhuma entrada anterior foi
reescrita; vale o que está aqui.

### O que estava errado no diagnóstico anterior

A entrada anterior registrou, para `W|WC023` e `W|WC024`, a hipótese de que
a **Via de Acesso estaria ausente/incompleta por falha da geração**, com
indicação de revisar a `Rua 9` como possível via correta.

**Isso foi superado pela investigação da fonte.** A Via de Acesso vazia
estava **correta**: esses nós representam elementos junto à parede oeste,
com acesso lateral pelo corredor. Não são terminal de via nenhuma, então não
há via de acesso a preencher e a `Rua 9` não é a correção.

### Diagnóstico atualizado

| Nó | Correção na base |
|---|---|
| `W|WC023` | reclassificar `TERMINAL` → `INTERIOR` — acesso lateral pelo corredor, Via de Acesso vazia está correta |
| `W|WC024` | reclassificar `TERMINAL` → `INTERIOR` — mesmo caso |
| `W|WC027` | reclassificar `TERMINAL` → `INTERIOR` — duas vias de acesso (`Rua 6` e `Rua 4`), grau 2 |

### Pendência ampliada: revisar os outros 21 TERMINAL

O critério original de classificação — **"encostado em parede = terminal"** —
mostrou-se **insuficiente**. Encostar numa parede não implica estar no fim de
uma via.

Portanto, os outros **21 nós atualmente classificados como `TERMINAL`**
precisam ser revisados **individualmente**, com critério espacial/topológico,
não apenas por adjacência a parede. Passar na regra atual do código é
evidência a favor, mas não substitui a conferência contra a planta.

### O que isso não muda no código

Nada. O comportamento implementado continua correto e não foi alterado:

- a regra exige classificação cadastral **mais** confirmação topológica;
- os três casos incoerentes têm a instrução espacial forte recusada;
- nenhuma exceção ou id de nó foi introduzido em `lib/`.

Depois da regeneração, espera-se que os três saiam de `TERMINAL` na fonte —
e aí a recusa passa a vir do cadastro, não da topologia. O teste que hoje
fixa "21 válidos / 3 inválidos" precisará ser atualizado junto da
regeneração, porque esses números descrevem a versão atual da base.

---

## [Regeneração da base] — Reimportação, catálogos e regressão espacial — 2026-09-15

### O que foi feito

Integração da base espacial regenerada (5 CSVs no lugar de 2), extensão da
persistência para os catálogos de apresentação e regressão completa contra a
base anterior. **Nenhuma interface foi implementada**; o boot continua no
`CorridorSeeder`, como previsto.

### Contrato dos cinco CSVs

```
grafo     -> nos.csv (1.099)   arestas.csv (2.127)
catálogo  -> expositores.csv (372)   pois.csv (70)   referencias_ponto.csv (885)
```

| Arquivo | Colunas |
|---|---|
| `nos.csv` | id, tipo, rotulo, x, y, rua, avenida, id_expositor, lado, modelo_wc, zona |
| `arestas.csv` | id, origem, destino, peso, tipo, via, sentido |
| `expositores.csv` | id_expositor, nome, categoria, regiao, referencia_proxima |
| `pois.csv` | id_poi, nome, nome_curto, tipo_funcional, zona, modelo_wc, via_acesso, rua, avenida |
| `referencias_ponto.csv` | id_no, id_ponto, id_expositor, via, lado, rotulo_app |

O schema de `nos.csv` e `arestas.csv` **não mudou** — mesmas 11 e 7 colunas.

### Revisão dos 24 WC antes classificados como TERMINAL

Os 24 foram auditados individualmente. **21 mantidos**, 3 corrigidos:

| Nó | Antes | Depois | Motivo |
|---|---|---|---|
| `WC023` | TERMINAL | INTERIOR | acesso lateral pelo corredor; `via_acesso` vazia estava correta |
| `WC024` | TERMINAL | INTERIOR | mesmo caso |
| `WC027` | TERMINAL | INTERIOR | duas vias de acesso, grau 2 |

Resultado no grafo: **TERMINAL = 21, INTERIOR = 11**.

### Regressão do grafo: antiga × nova

Comparação com parser CSV real, classificando cada diferença.

**A — alterações espaciais (as únicas esperadas)**

Coordenadas: **apenas `W|WC027`**.

```
x: 2848 -> 2728   (dx = -120, dy = 0)
domínio: (2848,0 ; 779,0) -> (2728,0 ; 779,0)
```

Com isso o WC027 passou a ficar **exatamente sobre** o cruzamento
`X|Rua 6|Avenida R` (2728, 2041).

Pesos: **apenas as duas arestas do WC027**, e ambos os novos valores são
geometricamente corretos:

| Aresta | Conexão | Peso antigo | Peso novo | L1 da nova posição |
|---|---|---|---|---|
| `E2089` | `W|WC027 ↔ X|Rua 4|Avenida R` via Rua 4 | 120 | **339,0** | 339,0 — confere exato |
| `E2088` | `W|WC027 ↔ X|Rua 6|Avenida R` via Rua 6 | 120 | **1** | 0,0 — recebe o piso intencional de peso 1 |

Observação relevante: na base **antiga** esses dois pesos eram ambos 120,
enquanto a distância L1 real de `E2089` era 459. Ou seja, a regeneração não
só moveu o nó como corrigiu pesos que já estavam geometricamente errados.

Conectividade: **idêntica**. Zero conexões removidas, zero novas, zero
endpoints alterados, zero vias de aresta alteradas, zero tipos alterados.

**B — normalização semântica (sem efeito geométrico)**

As colunas `rua` e `avenida` passaram a separar as vias por tipo. O escopo
real é **maior do que o previsto**: não 46 nós, mas **438**.

| Tipo | Nós afetados | Padrão |
|---|---|---|
| APROXIMACAO | **414** | `avenida = "Rua N"` → `rua = "Rua N"`, `avenida` vazia (100% uniforme) |
| POI | 14 | lista mista dividida: `"Avenida H, Avenida I, Rua 15, Rua 14"` → `rua = "Rua 15, Rua 14"`, `avenida = "Avenida H, Avenida I"` |
| POI_WC | 10 | mesmo padrão dos APROXIMACAO; os outros 22 já estavam corretos |

A regra é exatamente a descrita; só o alcance foi subestimado. Os 414
APROXIMACAO tinham o mesmo defeito que motivou a normalização — guardar uma
Rua na coluna `avenida`. Essa esquisitice já havia sido registrada na Fase 1
como observação; a regeneração a corrigiu.

Confirmado que essa categoria **não** alterou coordenadas, conectividade,
endpoints, pesos nem geometria de aresta.

**Nenhuma diferença fora dessas duas categorias.**

### Achado: id de aresta não é identificador estável

A regeneração **reatribuiu os ids das arestas**: `E0001` designava
`Rua 16/Av I ↔ Rua 16/Av J` (peso 221) e agora designa
`Rua 10/Av G ↔ Rua 10/Av H` (peso 174). **293 das 2.127 arestas (14%)**
passaram a designar outra conexão.

Consequência metodológica: comparar bases por id de aresta produz um diff
inteiramente falso — a primeira tentativa de regressão acusou "todas as
arestas mudaram". A identidade estável é **(par de nós não ordenado, via)**,
que já se sabia única desde a etapa de persistência. Refeita a comparação
sobre essa chave, o diff real apareceu: duas arestas.

Isto vale para o futuro: nenhum teste ou código deve tratar id de aresta
como identificador estável entre regenerações.

### Extensão da persistência

**Parser** — três métodos novos (`parseExpositores`, `parsePois`,
`parseReferencias`) sobre um esqueleto comum com as mesmas garantias do
grafo: cabeçalho exato, número de colunas exato, id obrigatório e único,
linha malformada nunca silenciada.

**Schema v2 → v3** — três tabelas novas, com a mesma estratégia de recriação
controlada já documentada:

- `catalogo_expositores (id_expositor PK, nome, categoria, regiao, referencia_proxima)`
- `catalogo_pois (id_poi PK, nome, nome_curto, tipo_funcional, zona, modelo_wc, via_acesso, rua, avenida)`
- `catalogo_referencias (id_no PK, id_ponto, id_expositor, via, lado, rotulo_app, FK -> nodes)`

Mais dois índices: `nodes(id_expositor)` e `catalogo_referencias(id_expositor)`.

**A relação expositor → pontos de aproximação não é persistida.** Ela é
derivada do grafo (`nodes.id_expositor`). Persistir a lista criaria uma
segunda verdade que pode divergir do grafo.

As tabelas legadas `expositores`/`categorias` continuam existindo para o
`CorridorSeeder` do fluxo antigo. Elas têm forma incompatível com o catálogo
real — um único `node_acesso_id`, enquanto 342 dos 372 expositores têm mais
de um ponto. A aposentadoria delas é da Fase 4.1, junto da troca do boot.

**Importador** — grava os três catálogos na mesma transação do grafo: ou
tudo entra, ou nada entra.

**Repositório novo** — `CatalogoRepository`, com `approachNodeIdsOf(EXPxxx)`
que devolve o `Set<String>` de destinos direto do grafo, e
`routableNodeIdOfPoi`, que devolve `null` quando o POI é apenas cadastral.

### `pois.csv` como fonte canônica cadastral de `modelo_wc`

Decisão registrada no código. A duplicação existe por responsabilidades
diferentes:

```
pois.csv  -> fonte canônica cadastral
nos.csv   -> projeção necessária ao grafo/roteamento/instruções
```

**Nenhuma lógica de produção escolhe qual arquivo "vence".** Divergência
reprova a importação, com o id divergente nomeado na exceção.

A validação opera sobre a **interseção dos ids**, nunca sobre os totais:

```
banheiros no grafo    : 32   (TERMINAL 21, INTERIOR 11)
banheiros no catálogo : 39   (TERMINAL 21, INTERIOR 18)
só no catálogo        :  7   zona pública, sem nó roteável — diferença intencional

interseção comparada  : 32
consistentes          : 32
divergências          :  0
```

Há teste que adultera `pois.csv` para criar uma divergência e prova que a
importação é reprovada **sem gravar nada**.

### Integridade verificada

| Item | Resultado |
|---|---|
| nós / arestas | 1.099 / 2.127 |
| expositores | 372, todos com nó; nenhum `id_expositor` de nó fora do catálogo |
| pontos por expositor | soma 885; 342 com mais de um; máximo 7 |
| POIs | 70 — **46 roteáveis**, **24 apenas cadastrais** |
| `nome_curto` repetido | 6 pares, intencional; os 70 ids seguem distintos |
| referências | 885, todos os `id_no` existem em `nos.csv` |
| FK inválida / órfão | nenhum |
| alcançabilidade | 1.099 / 1.099 |

### Regressão de roteamento e instruções

Algoritmo **não** alterado. Multigrafo, arestas paralelas independentes,
política de trânsito, múltiplos `destinationIds`, limite de 2%, minimização
de mudanças de via e desempate por peso: todos preservados.

**Nenhuma rota real mudou.** Os três casos de referência produzem valores
idênticos aos de antes da regeneração:

```
X|Rua 16|Avenida I -> X|Rua 4|Avenida F
  Dmin 2582,0 · limite 2633,64 · peso 2582,0 · 2 mudanças
  Avenida I -> Rua 5 -> Avenida F

C|CTR001 -> I|POI002
  Dmin 345,0 · peso 345,0 · 1 mudança · Rua 16 -> Avenida I

C|CTR001 -> EXP001 (2 pontos)
  Dmin 1428,2 · peso 1428,2 · 1 mudança · ponto P|PA0001
  Avenida J -> Rua 11
```

Coerente: a única mudança geométrica foi num nó-folha não transitável, por
onde nenhuma rota passa.

Instruções: os 21 TERMINAL restantes continuam elegíveis à regra estrutural
e **todos os 21 a satisfazem**. WC023/WC024/WC027 não recebem comportamento
terminal — e agora a recusa vem do **cadastro**, não mais da topologia.

### Expectativas atualizadas, com a causa demonstrada antes

Cinco testes falharam, todos por consequência direta de mudança aprovada. Em
cada caso a causa foi demonstrada antes de mexer na expectativa:

| Teste | Esperava | Obteve | Causa |
|---|---|---|---|
| `POI002.avenida` | `'Avenida H, Avenida I, Rua 15, Rua 14'` | `'Avenida H, Avenida I'` | normalização |
| `P|PA0001.avenida` | `'Rua 11'` | `null` (foi para `rua`) | normalização |
| contagem `modelo_wc` | `{TERMINAL:24, INTERIOR:8}` | `{TERMINAL:21, INTERIOR:11}` | reclassificação |
| auditoria TERMINAL | 24 | 21 | reclassificação |
| WC INTERIOR | 8 | 11 | reclassificação |

Nenhuma asserção foi enfraquecida. A auditoria dos TERMINAL ficou **mais
forte**: antes aceitava 3 inválidos nomeados; agora exige que **todos** os
TERMINAL satisfaçam a regra completa.

### Achado metodológico — a vírgula entre aspas, terceira ocorrência

Ao escrever o teste que adultera `pois.csv` para forçar divergência, usei uma
regex de campos `^WC001,([^,]*),([^,]*),...`. Não casou: o campo `nome` do
WC001 é `"WC Rua 16 / Avenida K — módulo oeste, sobre TOPMAX"`, uma string
entre aspas que contém vírgula. O teste passou verde pelo motivo errado — a
adulteração simplesmente não acontecia.

É a terceira vez que esse mesmo detalhe morde neste projeto (antes: o `awk`
da Fase 1 e a análise de `zona`). Corrigido substituindo a linha inteira em
vez de campos. Reforça a regra já adotada: **nunca tratar estes CSVs por
padrão de vírgula** — nem em produção, nem em teste, nem em diagnóstico.

### Resultados

`flutter analyze`: No issues found. `flutter test`: **287 testes**
(268 antes + 19 novos de catálogo).

### Pendências

- Boot ainda no `CorridorSeeder` — a troca é da Fase 4.1.
- Tabelas legadas `expositores`/`categorias` a aposentar na Fase 4.1.
- `nome_curto` já está persistido no catálogo, ainda não consumido por
  nenhuma camada de apresentação.
- Agrupamento de POIs com `nome_curto` equivalente: os dados estão
  preservados para que uma futura camada de catálogo resolva
  "opção apresentada → vários ids → vários destinationIds". Não
  implementado, e explicitamente não deve virar `groupBy` em widget.

---

## [Regeneração — fechamento] — Causa raiz e achados metodológicos — 2026-09-15

Fechamento da reimportação. As divergências entre a previsão inicial e o que
foi medido na base real foram verificadas e aceitas. Esta entrada consolida
os achados; a entrada anterior preserva o detalhamento da regressão.

### Causa raiz do peso incorreto do WC027

Não foi erro de digitação nem inconsistência cadastral isolada. Foi uma
**premissa estrutural não verificada no gerador**.

O gerador deslocava os nós `TERMINAL` 120 unidades para fora da malha e
atribuía esse mesmo 120 como **custo fixo** às arestas do nó deslocado. A
premissa implícita era:

```
um nó TERMINAL possui exatamente uma aresta de acesso
```

A premissa valia para os terminais legítimos, de acesso único — mas **nunca
era validada**. O `WC027` a violava, com duas vias de acesso e grau 2.
Consequência: as duas arestas receberam `peso = 120`, embora uma delas
tivesse distância L1 real de **459**.

A regeneração corrigiu fazendo o peso refletir a distância geométrica em
todos os casos: `E2089` passou a 339,0 (L1 exato) e `E2088` a 1 (piso
intencional, L1 = 0 por coincidência de posição).

**Por que isso importa como aprendizado:** o cadastro era internamente
consistente. A premissa só apareceu quando a classificação cadastral foi
confrontada com a topologia do grafo — que é exatamente o que a regra de WC
TERMINAL da Fase 3 faz, e por isso ela recusou o WC027 antes mesmo da
correção da base. Validação estrutural e topológica não é zelo excessivo:
foi o que expôs um defeito que nenhuma verificação cadastral pegaria.

### Achado metodológico — id sequencial não é identidade espacial

`E0001`…`E2127` são atribuídos sequencialmente pela ordem de enumeração do
gerador. **293 das 2.127** passaram a designar outra conexão nesta
regeneração.

Comparar bases por `Edge.id` produz diff inteiramente falso — a primeira
tentativa de regressão acusou "todas as arestas mudaram". A identidade
estrutural correta é **par não ordenado de endpoints + via**, respeitando o
multigrafo. Refeita sobre ela, o diff real eram duas arestas.

Regra: nenhum teste ou código deve assumir estabilidade de `Edge.id` entre
regenerações. IDs determinísticos ficam como possível melhoria futura do
gerador — o benefício atual não justifica o diff nem o risco para o MVP.

### Achado metodológico — parsing de CSV, terceira ocorrência

CSV deve ser interpretado por **parser compatível com quoting**. Nunca usar,
para validação estrutural, `split(',')`, `awk` por vírgulas ou regex que
suponha a posição física das vírgulas: campos textuais contêm vírgulas entre
aspas.

Três ocorrências no projeto, todas produzindo conclusão errada que parecia
correta:

1. **Fase 1** — `awk -F','` na análise exploratória atribuiu valores de
   `modelo_wc` à coluna `zona`, e o teste escrito a partir disso falhou;
2. **persistência** — a mesma armadilha ao conferir a distribuição de `zona`;
3. **esta etapa** — a regex `^WC001,([^,]*),...` do teste que adultera
   `pois.csv` não casou, porque o campo `nome` do WC001 é
   `"WC Rua 16 / Avenida K — módulo oeste, sobre TOPMAX"`. O teste passou
   verde **pelo motivo errado**: a adulteração simplesmente não acontecia.

Vale para produção, teste e diagnóstico.

Este é o quinto aprendizado metodológico do projeto, junto de: parsing CSV
com vírgulas entre aspas; falso isolamento com `inMemoryDatabasePath`;
colapso indevido do multigrafo por chave `(origem, destino)`; verificação da
suíte por mutação.

### Normalização `rua`/`avenida` — alcance medido

**438 nós**, não os 46 previstos: 414 APROXIMACAO, 14 POI, 10 POI_WC (os
outros 22 POI_WC já estavam corretos). Os nós de aproximação tinham
exatamente o mesmo defeito dos POIs — uma Rua guardada na coluna `avenida`.

Exclusivamente cadastral/semântica: verificado que não alterou coordenadas,
conectividade, endpoints, pesos nem geometria.

### WC027 — alteração geométrica confirmada

```
x: 2848 → 2728   (dx = −120, dy = 0)
```

Apenas no eixo X. Reclassificado `TERMINAL → INTERIOR`.

### `modelo_wc` — decisão preservada

`pois.csv` é a fonte canônica cadastral; `nos.csv` é a projeção necessária
ao grafo. Validação cruzada apenas na **interseção**: 32 comparados, 32
consistentes, 0 divergências. Os totais (32 no grafo, 39 no catálogo) não
são comparados entre si — os 7 adicionais são da zona pública e não são
roteáveis.

### Estado final validado

| Item | Valor |
|---|---|
| nós | 1.099 |
| arestas | 2.127 |
| expositores | 372 |
| POIs | 70 (46 roteáveis, 24 só cadastrais) |
| referências | 885 |
| alcançabilidade | 1.099 / 1.099 |
| testes | 287 passando |

- **Nenhuma rota real de regressão foi alterada.**
- **O algoritmo de roteamento não foi alterado.**

### Documentação

`docs/base_espacial/README.md` veio com a regeneração e foi revisado para
refletir o que foi efetivamente medido: o deslocamento do WC027 corrigido
para "apenas eixo X" (o texto original dizia "duas direções ao mesmo
tempo"), o alcance real de 438 nós na normalização, a causa raiz do peso, a
instabilidade dos ids de aresta, a regra de parsing de CSV, a validação
cruzada dos 32 WCs e o estado final com 287 testes.

Também alinhado o trecho sobre `nome_curto`: o agrupamento pertence à camada
de catálogo, não a widget.

---

## [Fase 4.1] — Fundação da aplicação e boot com a base real — 2026-09-16

### O que foi implementado

Primeiro boot do ExpoGo sobre a **base espacial real** (1.099 nós, 2.127
arestas, catálogos), substituindo o `CorridorSeeder` no caminho de
produção. Esta fase implementa **somente** a fundação de boot — nenhuma
seleção de origem/destino, rota, instrução ou checkpoint visual.

**Arquivos criados:**

- `lib/app/navigation_session_status.dart` — `NavigationSessionStatus`
  (idle/loading/ready/error), estado explícito em vez de booleanos
  independentes.
- `lib/app/navigation_session_controller.dart` — `NavigationSessionController`
  (`ChangeNotifier`). Única responsabilidade: abrir o banco, garantir a
  base real importada (reaproveitando `BaseEspacialLoader`/
  `BaseEspacialImporter`/`GraphRepository` já existentes, sem criar um
  segundo importador), carregar o grafo, expor `status`/`graph`/`database`/
  `error`/`errorMessage`, e `retry()`.
- `lib/features/boot/app_boot_screen.dart` — `AppBootScreen`, entry point de
  produção. Mostra `loading`/`ready`/`error` via `ListenableBuilder`, sem
  navegar para lugar nenhum depois de `ready` — é só prova técnica de que o
  app está rodando sobre a base real.
- `test/app/navigation_session_controller_test.dart` — 8 testes do
  controller.

**Arquivos modificados nesta fase (fora da reformatação):**

- `lib/main.dart` — reescrito: `main()` deixou de ser `async` e não tem mais
  nenhum `await` antes de `runApp()`.
- `test/widget_test.dart` — reescrito para o novo entry point.

**Reformatação (`dart format .`, pedido explicitamente na verificação):**
55 arquivos, incluindo muitos fora do escopo desta fase (`domain/confidence`,
`domain/routing`, `domain/instructions`, `domain/sensors` etc.). Conferido
por amostragem: são exclusivamente mudanças de quebra de linha/espaçamento
— `dart format` nunca altera semântica. Nenhum algoritmo de fase anterior
foi tocado.

### Auditoria feita antes de implementar

Confirmado no código real (não presumido a partir do prompt):

- `main.dart` abria o banco e rodava `CorridorSeeder.seedIfEmpty()` **antes**
  de `runApp()` — bloqueava o primeiro frame.
- O mecanismo de importação da base real (`BaseEspacialLoader.loadFromAssets()`
  + `BaseEspacialImporter.import()`) já existia, mas **nunca era chamado em
  produção** — só em testes.
- `GraphRepository.readMaxImageY()` já existia e é escrito **apenas** pelo
  `BaseEspacialImporter` — nunca pelo `CorridorSeeder`. Usado como sinal de
  idempotência sem inventar nenhum mecanismo novo.
- `MulticriteriaRouter`/`RouteInstructionGenerator`/`RouteInstructionRenderer`
  — assinaturas conferidas por grep; nenhuma foi tocada nesta fase.

### Decisões técnicas e por quê

**Nenhum `await` antes de `runApp()`.** `main()` deixou de ser `async`: não
há mais nada para esperar antes de `runApp()`. Abrir o banco, importar a
base (se necessário) e carregar o grafo são responsabilidade assíncrona do
`NavigationSessionController`, disparada por `AppBootScreen.initState()`
**depois** da primeira renderização.

**Idempotência via `readMaxImageY()`, sem inventar versionamento novo.**
`base_metadata.max_image_y` só existe depois de uma importação real bem
sucedida. Presente → pula a importação e só recarrega o grafo. Ausente →
importa. Não há re-escrita de nós/arestas quando a base já está lá.

**Estado explícito de quatro valores**, não múltiplos booleanos — evita
combinações sem sentido (`loading` e `error` simultâneos, por exemplo).

**Dependências do controller limitadas ao que o boot realmente usa.** Só
`BaseEspacialLoader` (injetável) e um `Future<Database> Function()
openDatabase` (injetável, com um default de produção que resolve
`getDatabasesPath()` + `AppDatabase.open`). `GraphRepository`/
`BaseEspacialImporter` são construídos internamente a partir do `Database`
— são wrappers baratos e sem estado, no mesmo padrão que o resto do
código já usa (`RoutePlannerScreen` faz `GraphRepository(widget.database)`
inline). **Não foram injetados**: `CatalogoRepository`,
`MulticriteriaRouter`, `RouteInstructionGenerator`,
`RouteInstructionRenderer` — nenhum é usado nesta fase.

**Nenhum campo especulativo de estado.** Sem `origem`, `destino`,
`RoutePlan`, `instructions`, `checkpoints`, `etapaAtual` — nada disso é
consumido ainda.

**Conexão reaproveitada, não recriada por tela.** `database` fica exposto
no controller para fases futuras reaproveitarem a mesma conexão, em vez de
cada tela abrir o banco de novo.

**`RoutePlannerScreen` não foi apagada nem alterada** — só deixou de ser o
`home` do `MaterialApp`. Continua disponível para uso manual/testes.

**`CorridorSeeder` removido só do boot de produção, não apagado.** Segue em
uso legítimo em `test/data/db/corridor_seeder_test.dart` e como fixture
auxiliar de outros testes existentes (`SampleCorridorGraph` continua
fixture de domínio válida, intocada).

### Descoberta de ambiente — SQLite FFI trava sob `testWidgets`

O maior imprevisto da fase, investigado até a causa antes de qualquer
solução:

1. **`pumpAndSettle()` roda numa zona `FakeAsync`, incompatível com I/O
   real.** Isolado com um teste `flutter test` plano (fora de
   `testWidgets`): o boot completo (abrir SQLite via
   `databaseFactoryFfiNoIsolate`, ler os 5 CSVs reais via `rootBundle`,
   importar 1.099/2.127 linhas) termina em **385ms**. O mesmo boot, disparado
   dentro de `pumpAndSettle()`, nunca retornava — travou por mais de 9
   minutos até o timeout externo interromper. `WidgetTester.runAsync()`
   existe exatamente para isso (rodar I/O real fora da zona fake).

2. **Mesmo com `runAsync`, abrir SQLite num arquivo real trava.** Isolado
   num diagnóstico à parte: só `AppDatabase.open(caminhoDeArquivo)`, sem
   nenhuma importação, ficava preso indefinidamente em
   `dart:isolate _RawReceivePort._handleMessage` dentro de `testWidgets`
   neste ambiente. Trocando para `AppDatabase.open(inMemoryDatabasePath)`,
   a mesma chamada resolveu instantaneamente.

**Solução aplicada**, sem alterar nenhum algoritmo de fase anterior:

- `AppBootScreen` ganhou `autoInitialize` (default `true`, produção
  inalterada) — só existe para o teste desligar o disparo automático do
  `initState` e controlar exatamente quando `initialize()` roda.
- O único `testWidgets` do projeto passou a chamar
  `controller.initialize()` via `tester.runAsync()`.
- Esse mesmo teste usa `inMemoryDatabasePath` em vez de arquivo temporário
  — decisão registrada explicitamente como **não sendo** uma repetição do
  problema de falso isolamento documentado em fase anterior: aquele era
  sobre *vários* testes no mesmo arquivo reabrindo a mesma conexão
  `:memory:` já populada por um teste anterior. Este arquivo tem um único
  `testWidgets`, sem outro teste para compartilhar estado. Todos os demais
  testes desta fase (controller) continuam usando arquivo temporário
  isolado, como já era o padrão do projeto.

Achado registrado como pendência de investigação futura (não bloqueia a
Fase 4.1, e não é um defeito do ExpoGo): abertura de SQLite baseada em
arquivo, via FFI, parece incompatível com o binding de teste do Flutter
neste ambiente Windows específico. Vale revisitar se a Fase 4.2 precisar de
mais widget tests com banco real em arquivo.

### Fluxo final de inicialização

```
main()                                    [nenhum await]
  -> WidgetsFlutterBinding.ensureInitialized()
  -> runApp(ExpoGoApp())
       -> MaterialApp(home: AppBootScreen())
            -> initState(): NavigationSessionController(); controller.initialize() [sem await]
            -> primeiro build(): status == idle -> _BootLoadingView
            -> (assíncrono) abre banco -> já importado? não -> loadFromAssets()
               -> valida -> BaseEspacialImporter.import() -> loadGraph()
            -> status == ready -> notifyListeners() -> rebuild -> _BootReadyView
```

Em caso de qualquer exceção em qualquer etapa: `status = error`, grafo
permanece `null`, `errorMessage` disponível para exibição, botão
"Tentar novamente" chama `retry()` (reaproveita a conexão já aberta, se
houver).

### Como testar

```
dart format .
flutter analyze
flutter test
flutter test test/app/navigation_session_controller_test.dart
flutter test test/widget_test.dart
```

### Resultados dos testes

`dart format .`: 55 arquivos reformatados (estilo, sem mudança semântica —
conferido por amostragem). `flutter analyze`: No issues found. `flutter
test`: **295 testes** (287 de baseline + 8 novos).

Testes do controller (`test/app/navigation_session_controller_test.dart`,
8): estado `idle` antes de `initialize()`; `loading` observável
sincronamente antes do término (prova de não-bloqueio); `ready` expõe o
grafo real (1.099/2.127, explicitamente não os 7 nós fictícios); base
reprovada na validação cai em `error` sem gravar nada; erro na abertura do
banco cai em `error`; `retry()` recupera de uma falha transitória de
abertura; idempotência na mesma instância (segunda chamada não reimporta,
contagens inalteradas); idempotência entre instâncias diferentes sobre o
mesmo arquivo (simula o app relançado).

Todos os testes "válidos" usam a base real (parseada uma única vez em
`setUpAll`, reaproveitada por um loader que só devolve o resultado pronto)
— não um grafo sintético pequeno, porque `BaseEspacialValidator` compara
contagens fixas da base real e reprovaria qualquer grafo minúsculo só pelas
contagens. Achado registrado para não ser confundido com bug do controller.

Widget test (`test/widget_test.dart`, 1): `AppBootScreen` mostra a tela de
carregamento no primeiro frame, depois `runAsync` dispara o boot real
(rootBundle + FFI + importação completa) e o teste confirma a tela `ready`
com as contagens corretas.

### Problemas encontrados e como foram resolvidos

1. **Grafo sintético pequeno sempre reprovava a validação.** A primeira
   versão dos testes do controller usava um grafo de 2 nós/1 aresta para
   testar o caminho feliz — e todos falhavam em `error`, não `ready`.
   Investigado antes de mexer no controller: `BaseEspacialValidator`
   compara contagens **fixas** da base real (885 APROXIMACAO, 165
   CRUZAMENTO etc.), então qualquer base sintética pequena reprova só pelas
   contagens, independente de estar bem formada. Corrigido usando a base
   real (parseada uma vez, reaproveitada) nos cenários que precisam chegar
   a `ready`, e um cabeçalho de CSV inválido — que reprova por motivo
   independente de contagem — no cenário de erro.

2. **`pumpAndSettle()` travando com I/O real** — detalhado na seção
   dedicada acima. Isolado metodicamente (teste plano fora de
   `testWidgets` primeiro, depois diagnóstico mínimo dentro) antes de
   aplicar qualquer solução, em vez de tentar ajustes às cegas.

3. **Lint `curly_braces_in_flow_control_structures`** depois do `dart
   format .` reescrever um `if` de um teste em duas linhas sem chaves.
   Corrigido adicionando as chaves.

### Limitações e pendências

- Boot ainda não navega para lugar nenhum depois de `ready` — não há Home,
  seleção de origem/destino, rota nem checkpoints. É a Fase 4.2.
- `RoutePlannerScreen` permanece no repositório, alcançável apenas
  manualmente (não é mais o `home` de produção).
- Abertura de SQLite por arquivo dentro de `testWidgets` parece
  incompatível com este ambiente de teste — registrado acima, não
  resolvido (contornado usando `inMemoryDatabasePath` no único teste que
  precisava de um widget real).
- `CatalogoRepository` e os algoritmos de roteamento/instrução continuam
  implementados e testados, mas **não conectados** ao boot — entram na
  Fase 4.2 em diante, quando a UI realmente precisar deles.

## [Fase 4.1] Fechamento do freshness da base espacial — 2026-09-17

### O que foi implementado

Um fingerprint SHA-256 do conteúdo dos cinco CSVs da base espacial,
usado pelo boot para decidir se o SQLite corresponde ao dataset
*atualmente* empacotado no app — fechando uma lacuna encontrada na
revisão final da Fase 4.1.

- `BaseEspacialLoader.canonicalAssetOrder`, `computeAssetsFingerprint()`
  e `fingerprintOf()` (método estático puro, testável sem `rootBundle`):
  cada CSV entra no hash como nome canônico + tamanho + bytes exatos,
  nessa ordem — o tamanho embutido evita que duas divisões diferentes dos
  mesmos bytes totais produzam o mesmo fingerprint por ambiguidade de
  concatenação. Sem normalização: qualquer alteração de byte no asset
  muda o resultado.
- `GraphRepository.datasetFingerprintKey` e `readDatasetFingerprint()`,
  espelhando `maxImageYKey`/`readMaxImageY()` já existentes.
- `BaseEspacialImporter.import()` ganhou um parâmetro opcional
  `datasetFingerprint`, gravado em `base_metadata` **dentro da mesma
  transação** da importação — se a importação falhar, o fingerprint
  também não é gravado. Opcional para não obrigar os testes das Fases
  1–3 (que só importam o grafo, sem se importar com freshness) a passar
  um.
- `NavigationSessionController.initialize()` trocou o critério de
  "já importado" de `readMaxImageY() != null` para comparar o
  fingerprint calculado dos assets atuais com o persistido no banco.
- `pubspec.yaml`: `crypto` (já entrava como dependência transitiva,
  versão 3.0.7) declarado como dependência direta, por ser importado
  diretamente agora. `pubspec.lock` só mudou `dependency: transitive` ->
  `"direct main"` na mesma versão já resolvida — nenhuma versão de
  pacote mudou.

### Decisões técnicas e por quê

**Por que fingerprint, e não `readMaxImageY() != null`.** A revisão
final da Fase 4.1 identificou que `readMaxImageY() != null` só prova que
*alguma* base real foi importada alguma vez — nunca que é a base *hoje*
empacotada no app. Cenário concreto: o app importa os CSVs da edição V1;
`maxImageY` fica preenchido; o app é atualizado com CSVs da edição V2,
sem bump de `AppDatabase.schemaVersion` (que só existe para mudança de
*estrutura* de tabela, não de *conteúdo*); o boot reutilizaria
silenciosamente a V1. `schemaVersion` continua representando só a
estrutura das tabelas; o novo `dataset_fingerprint` é quem representa o
conteúdo da base — os dois não são a mesma coisa e não devem ser
confundidos. `maxImageY` continua com significado exclusivamente
espacial (entrada de `SpatialCoordinateTransform`), sem nenhuma
responsabilidade de versionamento.

**Por que a chave do fingerprint é opcional em `import()`, não
obrigatória.** Tornar `datasetFingerprint` obrigatório quebraria a
assinatura para todo chamador existente — incluindo os testes das Fases
1–3 (`multicriteria_router_real_base_test.dart`,
`route_instructions_real_base_test.dart`, `catalogo_test.dart`,
`base_espacial_importer_test.dart`), que usam o importador só para
montar um grafo de teste e não têm nenhuma relação com freshness de
boot. Deixá-lo opcional manteve esses quatro arquivos **inteiramente
intocados** — zero linhas de diff — respeitando a instrução de não
alterar o comportamento de fases já fechadas.

**Problema real encontrado durante a implementação: reimportação sobre
banco já populado colidia com as chaves primárias.** O design inicial
(comparar fingerprint, reimportar se diferente) presumia que uma
reimportação era segura, mas `BaseEspacialImporter` nunca limpava
`nodes`/`edges`/tabelas de catálogo antes de inserir — só
`AppDatabase._recreateDerivedSchema` fazia essa limpeza, e só dispara em
`onUpgrade`/`onDowngrade` (mudança de `schemaVersion`), não numa
reimportação disparada por divergência de conteúdo na mesma versão de
schema. O teste "dataset antigo: reimporta e atualiza o fingerprint"
reproduziu isso imediatamente: a segunda importação falhava com conflito
de chave primária em `nodes`/`edges`, e o controller caía em `error` em
vez de `ready`.

Corrigido adicionando, no início da transação de `import()`, a limpeza
de `catalogo_referencias`, `catalogo_pois`, `catalogo_expositores`,
`edges` e `nodes` (ordem inversa das FKs) antes de inserir os dados
novos — a mesma estratégia de "recriação controlada" já documentada em
`AppDatabase` (decisão D4), só que disparada por mudança de fingerprint
em vez de `schemaVersion`. Um `REPLACE` por id, em vez de limpar antes,
foi descartado: os ids da base **não são estáveis** entre regenerações
(já observado numa fase anterior do projeto), então um `REPLACE`
deixaria para trás linhas de ids removidos na nova edição, corrompendo
silenciosamente o grafo. `DELETE` sobre tabela vazia (primeira
importação) é imediato — sem custo relevante no caminho comum.

As tabelas legadas do `CorridorSeeder` (`expositores`, `categorias`,
`expositor_categorias`) não são tocadas por essa limpeza — o importador
nunca escreve nelas.

**Ownership do `Database` não foi alterado.** A correção ficou inteira
dentro de `BaseEspacialImporter`/`GraphRepository`/
`NavigationSessionController.initialize()` — nenhuma mudança em quem
abre, mantém ou fecha a conexão.

### Como testar

```
flutter test
flutter test test/app/navigation_session_controller_test.dart
flutter test test/data/base_espacial/base_espacial_fingerprint_test.dart
flutter analyze
```

### Resultados dos testes

304 testes passando (295 da Fase 4.1 anterior + 9 novos: 5 no grupo
"Freshness do dataset (fingerprint)" de
`navigation_session_controller_test.dart` — instalação nova, dataset
atual não reimporta, dataset antigo reimporta e atualiza o fingerprint,
banco legado com `maxImageY` mas sem fingerprint reimporta, falha de
importação não marca o fingerprint como atual — e 4 em
`base_espacial_fingerprint_test.dart`, sobre `fingerprintOf()`:
determinismo, sensibilidade a byte alterado, ausência de ambiguidade de
concatenação e formato do hash). `flutter analyze`: nenhum problema.

### Problemas encontrados e como foram resolvidos

Ver "Problema real encontrado durante a implementação" acima — resumo:
reimportação por divergência de fingerprint colidia com PKs de uma
importação anterior porque só a migração de `schemaVersion` limpava as
tabelas derivadas; resolvido replicando a mesma limpeza dentro de
`BaseEspacialImporter.import()`, disparada pela própria reimportação em
vez de depender de `onUpgrade`.

Durante a auditoria de diff desta tarefa, `dart format` aplicado aos
arquivos genuinamente alterados também reformatava código pré-existente
não relacionado (`graph_repository.dart`, `base_espacial_importer.dart`,
`base_espacial_loader.dart` — nenhum dos três é "format-clean" na
`HEAD` atual, um resíduo dos 51 arquivos revertidos na revisão final
anterior). Resolvido revertendo cada arquivo para `HEAD` e reaplicando
manualmente só os trechos genuínos desta tarefa, preservando o
estilo/formatação pré-existente do restante — sem rodar `dart format .`
no arquivo inteiro.

### Pendências / próximos passos

Nenhuma pendência nova desta correção. A Fase 4.2 (catálogo, busca,
seleção de origem/destino, tela de rota, etc.) continua fora do escopo.

## [Fase 4.2] Catálogo de lugares (PlaceCatalog) — 2026-09-17

### O que foi implementado

Camada de apresentação que projeta o catálogo cadastral já persistido
(`CatalogoRepository`) em `Place` — lugares compreensíveis para o
visitante, sem `EXP001`/`P|PA0001`/`WC001` na apresentação. Não
implementa telas, busca, roteamento ou seleção — só os dados que a Fase
4.3 vai consumir.

- `lib/domain/catalog/place.dart`: `PlaceType` (`expositor`,
  `referencePoint`, `poi`, `wc`) e `Place` (`id` namespaced —
  `"<tipo>:<idTécnico>"`, `type`, `displayName`, `subtitle?`,
  `technicalId`). Modelo puro, sem I/O, igualdade por `id`.
- `lib/data/repositories/place_catalog.dart`: `PlaceCatalog`, consumindo
  só `CatalogoRepository` — `listExpositores()`, `listPois()`,
  `listOrigins()`, `placeById(id)`, `approachNodeIdsOfExpositor(id)`
  (delega) e `routableNodeIdOfPoi(id)` (delega). Nenhum SQL próprio.
- `CatalogoRepository.allReferencias()`: único método novo no
  repositório existente, mesma forma de `allExpositores()`/`allPois()`
  — faltava para `listOrigins()`.

### Decisões técnicas e por quê

**Separação entidade cadastral × nó espacial × Place.** `Place` nunca
guarda `nodeId`: um expositor pode ter vários pontos de aproximação
(até 7 na base atual), e o `Place` de expositor não escolhe nenhum —
`approachNodeIdsOfExpositor` continua devolvendo o conjunto inteiro,
delegado a `CatalogoRepository.approachNodeIdsOf` (derivado do grafo,
sem segunda relação persistida). A escolha do melhor ponto é do
`MulticriteriaRouter`, Fase 4.4.

**Banheiro é `PlaceType.wc` derivado de `modelo_wc`, não do tipo do
nó nem de texto.** `pois.csv` é a fonte canônica; um POI catalog-only
sem nó no grafo ainda é classificado corretamente como banheiro só
pelo campo cadastral. `GraphNodeType.poiWc` não é usado para essa
decisão — um POI sem nó nenhum não teria como consultá-lo.

**POI roteável × catalog-only preservados como estavam.**
`routableNodeIdOfPoi` continua podendo devolver `null`; `PlaceCatalog`
não fabrica nó nem promove um POI catalog-only a roteável — só delega.

**Identidade (`Place.id`) namespaced por tipo, não o id cru do CSV.**
Motivo: nomes exibíveis podem repetir (seis pares de banheiros gêmeos
compartilham `nomeCurto`) e não servem como chave; o `id` do `Place`
(`"wc:WC001"`, `"expositor:EXP001"`, `"referencia:P|PA0001"`) também
deixa o prefixo auto-descritivo, e `placeById` valida que o prefixo
pedido bate com o tipo real (um `"poi:WC001"` não resolve — o real é
`"wc:WC001"`).

**Origem = referência de ponto, com subtítulo do expositor.**
`listOrigins()` projeta `referencias_ponto.csv` (885 linhas nesta
edição) como `Place.referencePoint`; `subtitle` traz o nome do
expositor associado (pré-carregado uma vez, não por linha, para evitar
N+1 consultas).

### Como testar

```
flutter test test/domain/catalog/place_test.dart
flutter test test/data/repositories/place_catalog_test.dart
flutter test
flutter analyze
```

### Resultados dos testes

320 testes passando (304 da Fase 4.1 + 16 novos: 2 em `place_test.dart`
sobre identidade/igualdade pura do modelo, 14 em
`place_catalog_test.dart` sobre a base real — expositor com um e com
vários pontos, delegação sem duplicar persistência, POI roteável e
catalog-only, banheiro semântico, POI comum, colisão de nome sem
colisão de identidade, referência sem id técnico exposto, cobertura de
`listOrigins`/`listPois`, e `placeById` com prefixo errado/inexistente).
`flutter analyze`: nenhum problema.

### Problemas encontrados e como foram resolvidos

Nenhum problema inesperado nesta fase — só uma lacuna simples
(`CatalogoRepository` não tinha `allReferencias()`), resolvida com um
método no mesmo padrão dos já existentes.

### Pendências / próximos passos

`PlaceCatalog` ainda não tem busca textual, ranking nem "mais
próximo" — deliberadamente fora desta fase. Telas de origem/destino,
autocomplete e integração com o roteador entram na Fase 4.3/4.4.

## [Fase 4.3] Seleção amigável de origem e destino — 2026-09-17

### O que foi implementado

Objetivo: dar à interface um jeito de o usuário informar onde está e
para onde quer ir usando o catálogo real da Fase 4.2 — seleção de
lugares e preparação de estado, sem calcular rota nenhuma ainda.

Fluxo: `AppBootScreen` (ready) → botão "Iniciar navegação" →
`OriginSelectionScreen` ("Onde você está?", `PlaceCatalog.listOrigins()`,
busca textual) → `DestinationSelectionScreen` ("Para onde você quer
ir?", `listExpositores()+listPois()`, busca + filtro por tipo) →
`TripSummaryScreen` ("Você está em: / Destino: / Continuar") →
placeholder explícito da Fase 4.4. Sem bottom navigation/tabs.

`NavigationSessionController` ganhou: `placeCatalog` (getter derivado
de `database`, nunca um segundo estado), `origin`/`destination`,
`hasOriginAndDestination`, `selectOrigin(Place)` (só aceita
`PlaceType.referencePoint`, lança `ArgumentError` caso contrário) e
`selectDestination(Place)` (expositor e referência sempre aceitos, sem
tocar em nó nenhum; POI/banheiro passam por
`PlaceCatalog.routableNodeIdOfPoi` e, sem nó, lançam a nova
`PlaceNotRoutableException` em vez de fabricar um nó ou promover o
lugar silenciosamente).

**Expositor**: `selectDestination` nunca chama
`approachNodeIdsOfExpositor` nem escolhe um ponto de aproximação — o
`Place` do expositor é preservado como entidade cadastral; a escolha
do melhor ponto continua sendo responsabilidade do
`MulticriteriaRouter`, fora do escopo desta fase.

**POI/banheiro roteável**: resolvido via `routableNodeIdOfPoi`; com nó,
a seleção é aceita normalmente, igual a expositor/referência.

**POI catalog-only**: `routableNodeIdOfPoi` devolve `null` →
`PlaceNotRoutableException` → a tela mostra só "Este local ainda não
está disponível para navegação.", sem detalhe técnico; o destino
anterior no controller não é substituído.

### Correções feitas após revisão independente

A primeira versão desta fase foi revisada e reprovada por três
problemas concretos, todos corrigidos nesta mesma entrada:

1. **Carregamento sem recuperação de erro.** `_load()` em
   `OriginSelectionScreen`/`DestinationSelectionScreen` não tinha
   `try/catch`: uma falha da fonte de dados deixava a tela presa em
   `CircularProgressIndicator` para sempre. Corrigido com um estado
   explícito de três valores (`loading`/`loaded`/`error`, enum privado
   por tela) — em erro, mostra mensagem amigável fixa ("Não foi
   possível carregar as opções.") e um botão "Tentar novamente" que
   reexecuta o mesmo carregador real (`loadOrigins`/`loadDestinations`
   injetado, ou o `PlaceCatalog` de verdade em produção). Falhas
   inesperadas durante a seleção de destino (diferentes de
   `PlaceNotRoutableException`) também passaram a cair numa mensagem
   genérica amigável ("Não foi possível selecionar este destino. Tente
   novamente."), nunca a exceção técnica. Como `selectDestination` só
   atribui `_destination` depois de toda checagem de roteabilidade
   passar, uma seleção que falha nunca chegava a sobrescrever o destino
   anterior — propriedade que já existia estruturalmente e ficou
   coberta por teste explícito.

2. **Seleções concorrentes de destino.** Não havia nenhuma trava contra
   dois toques rápidos em itens diferentes: cada um disparava sua
   própria resolução assíncrona de roteabilidade, e a que terminasse
   por último vencia — podendo sobrescrever `_destination` e empilhar
   mais de uma navegação para a confirmação. Corrigido com uma flag de
   estado (`_selecting`) que: (a) faz `_select` ignorar chamadas
   reentrantes enquanto uma seleção está pendente; (b) desabilita
   `onTap` de todos os itens da lista nesse intervalo; (c) mostra um
   `LinearProgressIndicator` como feedback visual simples. Nenhuma
   biblioteca nova. Todo acesso a `context`/`setState` depois de um
   `await` é precedido por `if (!mounted) return` — se o usuário
   abandonar a tela antes da conclusão, a conclusão tardia não navega
   nem atualiza nada.

3. Esta entrada do log, registrando a fase e as correções (não existia
   antes desta revisão).

### Testes

**Controller (`navigation_session_controller_test.dart`), base real**:
origem só aceita `referencePoint`; destino expositor preserva o
`Place` sem escolher approach; POI roteável (`WC001` → nó
`W|WC001`) e catalog-only (`WC033`, sem nó — os dois confirmados por
inspeção direta dos CSVs, nunca pela própria função testada) como
destino; troca de origem/destino; `hasOriginAndDestination`; destino
preservado quando uma seleção falha (`PlaceNotRoutableException` e
`StateError` antes da checagem de roteabilidade).

**Widgets (`test/features/place_selection/`), dados injetados, sem
SQLite**: listagem sem id técnico, busca textual, filtro por tipo,
seleção bem-sucedida navegando adiante, mensagem de POI catalog-only,
confirmação com nomes amigáveis e botão condicionalmente habilitado,
erro de carregamento com retry (para as duas telas), erro inesperado
na seleção com mensagem genérica, e dois testes de concorrência
determinísticos com `Completer` (nunca `Future.delayed` arbitrário):
uma segunda tentativa durante a seleção pendente não dispara outra
chamada e só uma navegação ocorre ao final; abandonar a tela antes da
conclusão não causa navegação tardia.

**O que não foi testado, e por quê**: o fluxo integrado completo
(boot real → toque em "Iniciar navegação" → `OriginSelectionScreen`
consultando `PlaceCatalog` sobre SQLite real, tudo dentro do mesmo
`testWidgets`) **não foi validado por teste automatizado**. O único
`testWidgets` com SQLite real do projeto (`test/widget_test.dart`) já
depende de `WidgetTester.runAsync` para contornar a incompatibilidade
documentada entre I/O real e a zona `FakeAsync` de
`pumpAndSettle`/`pumpWidget`; estender esse teste para cobrir a
navegação subsequente exigiria disparar a consulta real de dentro de
`runAsync` também, e uma `Future` criada fora dele fica presa nessa
zona incompatível pelo resto de sua vida (não é algo que se conserte
só entrando em `runAsync` depois). Não implementei essa extensão por
risco de reintroduzir o mesmo tipo de travamento já documentado na
Fase 4.1, e por não ser necessária para validar o comportamento em si
— que está coberto pela combinação dos dois grupos de teste acima.
Registrando isto explicitamente para não passar a impressão de que o
fluxo integrado foi validado quando não foi.

### Resultados finais

348 testes passando: 320 antes da Fase 4.3 (fim da Fase 4.2), +19 na
implementação inicial desta fase, +9 nesta correção pós-revisão (2 no
controller, 7 nas telas). `flutter analyze`: nenhum problema.

## [Fase 4.4] Integração da rota real e geração de instruções — 2026-09-17

### O que foi implementado

Objetivo: conectar o que as fases anteriores já entregavam separadamente,
sem reimplementar nada. O fluxo passou a ser:

```
Início -> Onde você está? -> Para onde você quer ir? -> Rota recomendada
```

- `lib/app/recommended_route.dart`: `RecommendedRouteResult` (sealed) com
  `RecommendedRouteFound` (origem/destino como `Place`, `RoutePlanFound`
  intacto, `RouteInstructions` e os textos redigidos) e
  `RecommendedRouteUnavailable` com motivo **categórico**
  (`originNotInGraph`, `destinationNotRoutable`, `noRouteFound`).
- `lib/app/recommended_route_service.dart`: `RecommendedRouteService`, a
  única peça nova de orquestração. Resolve quais nós entram na busca,
  chama `MulticriteriaRouter`, repassa o plano ao
  `RouteInstructionGenerator` e ao `RouteInstructionRenderer`. Sem estado:
  grafo e catálogo vêm por parâmetro.
- `lib/app/route_request_status.dart`: `RouteRequestStatus`
  (`idle`/`calculating`/`ready`/`unavailable`/`error`), separado do status
  de boot.
- `lib/features/route/recommended_route_screen.dart`: tela "Rota
  recomendada".
- `NavigationSessionController`: ganhou `routeService` (injetável),
  `routeStatus`, `route`, `routeUnavailableReason`, `routeError` e
  `calculateRoute()`.
- `TripSummaryScreen`: "Continuar" deixou de levar ao placeholder e passou
  a encaminhar para a tela de rota, que é quem dispara o cálculo real.

### Decisões técnicas e por quê

**Nenhum algoritmo foi movido ou duplicado.** O serviço não calcula
`Dmin`, não aplica a tolerância de 2%, não conta mudança de via, não
escolhe ponto de aproximação e não deriva esquerda/direita. Foi uma
verificação deliberada antes de implementar: o `MulticriteriaRouter` já
recebia `Set<String> destinationIds` e já fazia `Dmin` e escolha
**globais** (documentado no próprio `findRoute`), então **não houve
nenhuma lacuna de API a preencher** — nada precisou ser alterado nas
Fases 2 e 3.

**Origem**: o `technicalId` de um `Place` de `referencePoint` já **é** o
id do nó (`referencias_ponto.id_no`, Fase 4.2). A resolução é isso, e
nada mais — sem pedir id técnico ao usuário, sem GPS/sensor/pedômetro e
sem colocar `GraphNode` dentro do modelo de apresentação. Origem de outro
tipo lança `ArgumentError`: é erro de programação, não estado de UI.

**POI/banheiro**: via `routableNodeIdOfPoi`. Catalog-only devolve conjunto
vazio de candidatos e o resultado é `destinationNotRoutable` — nenhum nó
fabricado, nenhuma rota falsa. A Fase 4.3 já barra isso na UI; a
orquestração é defensiva de todo modo.

**Expositor com vários approaches**: `approachNodeIdsOfExpositor` devolve
**todos**, e todos vão numa única chamada ao roteador. Não existe
pré-seleção, "primeiro approach", nem uma rota por approach. O ponto
final é o `plan.destinationNodeId` que o roteador escolheu.

**Multigrafo**: `RoutePlanFound` é repassado como veio, com as arestas
exatas. O gerador da Fase 3 já trabalha sobre `plan.edges`; em nenhum
ponto a rota é reconstruída procurando "alguma aresta entre A e B".

**Mesmo ponto**: comportamento já definido pelo roteador (origem contida
nos destinos devolve plano de custo zero e sem arestas) e pelo gerador
(sem arestas, sem instruções). A tela diz "Você já está no destino." —
nenhum deslocamento inventado. Caso **real** na base: `P|PA0001` é um dos
pontos de aproximação do próprio EXP001.

**Sem metros e sem tempo**: a tela mostra vias e pontos de decisão. O
`weight` não aparece em lugar nenhum da interface.

**Invalidação da seleção**: trocar origem ou destino zera o estado da
rota. Sem isso, a tela poderia exibir uma rota calculada para outro
destino — foi um ajuste pequeno, com teste próprio.

### Como testar

```
flutter test test/app/recommended_route_service_test.dart
flutter test test/app/navigation_session_controller_test.dart
flutter test test/features/route/recommended_route_screen_test.dart
flutter test
flutter analyze
```

### Resultados dos testes

375 testes passando (348 antes desta fase, +27). `flutter analyze`:
nenhum problema.

Distribuição dos 27: 13 em `recommended_route_service_test.dart`
(integração), 8 no grupo novo de `navigation_session_controller_test.dart`
(estados do cálculo), 6 em `recommended_route_screen_test.dart` (tela).
O teste do `TripSummaryScreen` que esperava o placeholder da 4.4 foi
atualizado para verificar o encaminhamento à tela de rota — não foi
enfraquecido, mudou o comportamento esperado junto com o código.

Cenários que valem registro, todos verificados contra dados reais ou
contra grafos desenhados para detectar erro:

- **grafo sintético 1** — a rota correta **não** é a mais curta (peso 101
  com 0 mudanças vence peso 100 com 1 mudança): detecta uma integração que
  escolhesse "menor distância" ou "primeiro approach".
- **grafo sintético 2** — approach a 110 com 0 mudanças fica **fora** do
  limite global (Dmin 100, limite 102): detecta 2% aplicado por approach.
- **multigrafo sintético** — duas arestas paralelas com vias diferentes;
  o teste exige que a instrução use a instância exata escolhida
  (`identical`) e que o texto nomeie "Rua 1", não "Avenida A".
- **base real** — origem `P|PA0001` resolve para o nó certo; `WC001`
  chega a `W|WC001`; `WC033` (catalog-only) não gera rota; EXP201 entrega
  seus **7** approaches ao roteador e o `Dmin` confere com o menor entre
  as rotas ótimas individuais (conferência independente); rota real até
  EXP001 produz instruções cujo texto termina em "3UD PLASTIC", sem `|`,
  sem `EXP001`, sem `PA0`, sem "metro"/"km"; e as arestas que chegam às
  instruções são as instâncias exatas do plano, na ordem.

### Problemas encontrados e como foram resolvidos

Dois problemas reais, os dois em teste, não em produção:

1. `_StubController` (teste de widget) tentou usar um campo chamado
   `status`, que colide com o `status` de boot do controller. Renomeado
   para `statusValue`.
2. O teste do `TripSummaryScreen` quebrou com `pumpAndSettle timed out`
   depois de tocar em "Continuar": a tela de rota abre no estado
   "calculando", e o `CircularProgressIndicator` anima indefinidamente —
   `pumpAndSettle` nunca assenta. Resolvido com pumps explícitos. Mesmo
   motivo pelo qual o teste do estado "calculando" usa `pump()`.

Nenhuma divergência de API: tudo que a fase precisava já existia com o
contrato esperado.

### Pendências / próximos passos

Fase 4.5: "Cheguei aqui", avanço e retrocesso de checkpoint, progresso por
etapa, detecção de desvio e reroute. Os checkpoints já saem prontos do
gerador (`RouteInstructions.checkpoints`) e ainda não são consumidos.
Mapa, câmera/HUD e sensores seguem fora. A identidade visual é da Fase
4.6 — esta tela é deliberadamente simples.

### Correções após revisão independente da Fase 4.4

A revisão (Codex, somente leitura) reprovou a primeira versão desta fase
por três problemas concretos, todos corrigidos:

1. **Resultado de rota obsoleto / corrida entre requisições.** Trocar
   origem ou destino chamava `_resetRouteState()`, que só mexia no estado
   visual: um cálculo já pendente em `await routeService.plan(...)`
   continuava vivo e podia publicar resultado (ou erro) sobre uma seleção
   mais nova — e, como o estado voltava a `idle`, um segundo cálculo podia
   começar com o primeiro ainda em voo. Corrigido com um contador de
   geração privado (`_routeRequestGeneration`): cada cálculo captura o seu
   e só publica se ainda for o corrente, tanto no caminho de sucesso
   quanto no de erro; `_resetRouteState()` passou a incrementá-lo,
   invalidando o que estiver pendente. `RouteRequestStatus` continua sendo
   estado de apresentação — a validade da operação é outra coisa. A
   proteção contra disparo concorrente foi preservada.

2. **`notifyListeners()` durante o ciclo de build.**
   `RecommendedRouteScreen.initState` chamava `calculateRoute()` direto, e
   esse método notifica de forma síncrona antes do primeiro `await` —
   enquanto a `TripSummaryScreen`, que observa o mesmo controller, ainda
   está montada na transição. Isso podia produzir "setState() or
   markNeedsBuild() called during build". Corrigido agendando o disparo em
   `addPostFrameCallback`, com guarda de `mounted`: inicia automaticamente
   e uma única vez, não notifica durante build e não dispara nada se a
   tela sair antes do frame. Nenhum `notifyListeners()` foi removido do
   controller.

3. **Teste de multigrafo frágil.** A primeira aresta paralela cadastrada
   era justamente a correta, então uma reconstrução que pegasse "a
   primeira aresta entre A e B" ainda passaria. A ordem foi invertida: a
   primeira disponível agora é a **errada** (Avenida A, peso 12, fora do
   limite) e a correta é a segunda (Rua 1, peso 10). O teste afirma
   explicitamente via, peso, o texto que depende dessa via, e mantém
   `identical()` apenas como verificação complementar.

Testes acrescentados (3, todos determinísticos com `Completer`): seleção
muda antes de A terminar e o resultado de A não é publicado; A termina
depois de B e não sobrescreve B; erro tardio de requisição obsoleta não
derruba o resultado corrente. O teste de transição
`TripSummaryScreen -> RecommendedRouteScreen` passou a usar um stub que
**reproduz** o `notifyListeners()` síncrono real (em vez de só contar
chamadas) e verifica, com `tester.takeException()`, que nenhuma exceção de
build acontece.

Resultado final desta rodada: 378 testes passando; `flutter analyze` sem
problemas. Nenhuma divergência de API encontrada, e nada das Fases 2 e 3
precisou mudar.

## [Fase 4.5] Navegação por checkpoints confirmados — 2026-09-18

### O que foi implementado

Objetivo: transformar a rota já calculada na Fase 4.4 em uma sessão de
navegação por etapas, em que **o usuário confirma cada checkpoint**.

- `lib/app/checkpoint_session.dart`: `CheckpointSession`, valor imutável
  com a rota e quantos checkpoints já foram confirmados. Expõe
  `totalSteps`, `currentStepNumber`, `currentInstruction(Text)`,
  `logicalPosition`, `pendingCheckpoint`, `hasArrived`, e as transições
  `confirm(checkpoint)` / `goBack()` (ambas devolvendo nova instância ou
  `null` quando não se aplicam).
- `NavigationSessionController`: `checkpointSession`, `startNavigation()`,
  `confirmCheckpoint(checkpoint)` e `goBackOneCheckpoint()`.
- `lib/features/route/checkpoint_navigation_screen.dart`: tela "Seguindo a
  rota" com "Etapa X de Y", a instrução atual em destaque, o botão
  "Cheguei aqui", estado de chegada e "Voltar uma etapa".
- `RecommendedRouteScreen`: botão "Iniciar navegação" sobre a rota **já
  calculada** — nada é recalculado ao começar a seguir.

### Relação real entre instruções e checkpoints (verificada, não suposta)

O `RouteInstructionGenerator` produz, para uma rota com N trechos de via,
**N instruções e N+1 checkpoints**:

```
instruções   :  i0        i1        i2
checkpoints  :  c0 ------ c1 ------ c2 ------ c3
                origin    viaChange viaChange arrival
```

`instructions[k]` é o que se faz **a partir de** `checkpoints[k]`, e
`checkpoints[k+1]` é onde aquele trecho termina. As listas **não têm o
mesmo tamanho**, então `instruction[i] == checkpoint[i]` seria falso — a
sessão navega pelos dois explicitamente. O checkpoint de origem não é
confirmável (é onde o usuário já está), então os confirmáveis são `c1..cN`
— exatamente N, que é o "de Y" de "Etapa X de Y". Isso foi confirmado
contra uma rota real da ABCasa, não apenas contra fixture.

`RouteCheckpoint` foi reutilizado como está; nenhum conceito paralelo novo
foi criado. Como `RouteCheckpoint` não define igualdade de valor, a
primeira versão desta fase usou o `index` como critério de comparação na
confirmação — estratégia que a revisão independente mostrou ser
**insuficiente** e que foi corrigida (ver "Correção após revisão
independente da Fase 4.5", adiante). O estado final é:

- `index` representa **ordem/posição** do checkpoint dentro da rota, e
  segue em uso para progressão, ordenação e apresentação;
- `index` sozinho **não comprova pertencimento à sessão** — ele reinicia
  em cada rota;
- a confirmação exige a **mesma instância** do `pendingCheckpoint` da
  sessão atual;
- a cadeia atual (gerador → `RecommendedRouteFound` → `CheckpointSession`
  → UI → controller) preserva essa identidade de instância.

### Posição lógica

`logicalPosition = checkpoints[confirmedSteps]`: a origem antes da
primeira confirmação, o último checkpoint confirmado durante o percurso, e
o checkpoint de chegada no fim. Não existe posição interpolada entre
checkpoints — o ExpoGo não sabe continuamente onde o usuário está
(`CLAUDE.md` §14). Nada de sensor, pedômetro, timer ou heurística avança
etapa.

### "Cheguei aqui" e atomicidade

A confirmação recebe **qual** checkpoint está sendo confirmado, não um
"avançar". `confirm` só aceita o `pendingCheckpoint` corrente — e a
autorização é por **identidade de instância**, não pelo índice (ver a
correção pós-revisão abaixo). Um segundo toque no botão ainda não
reconstruído carrega o checkpoint já confirmado e é ignorado. Isso dá
atomicidade pelo próprio estado, sem debounce por tempo. Nunca pula
checkpoint e nunca passa da chegada.

### Chegada

`hasArrived` é derivado (`confirmedSteps >= totalSteps`), não um flag
separado. Na chegada não há instrução atual nem checkpoint pendente, o
botão de confirmação desaparece e a tela mostra a chegada com o nome
amigável do destino.

### Origem igual ao destino

A rota de custo zero da Fase 4.4 (nenhuma instrução, um único checkpoint
de chegada) faz a sessão **nascer chegada**: `totalSteps == 0`, sem etapa
fictícia para confirmar. A tela de rota, nesse caso, nem oferece "Iniciar
navegação" — já diz que o usuário está no destino.

### Invalidação da sessão

A sessão pertence a **uma** rota. `_resetRouteState()` (acionado por troca
de origem ou destino) passou a descartá-la, e `calculateRoute()` também a
zera ao começar um novo cálculo — então um retry, ou qualquer recálculo,
começa limpo. Nunca existe rota B com progresso da rota A. A proteção de
geração da Fase 4.4 (`_routeRequestGeneration`) foi preservada.

### Retrocesso

Implementado: `goBack()` cabia naturalmente no modelo imutável (é
`confirmedSteps - 1`), sem arquitetura adicional. Volta exatamente uma
etapa, nunca antes da origem, e como `hasArrived` é derivado, voltar da
chegada desmarca a chegada automaticamente.

### Lifecycle

A tela de navegação não inicializa nada por conta própria: quem chama
`startNavigation()` é o botão da tela de rota, dentro de um handler de
toque — fora do build. O disparo pós-frame da Fase 4.4 em
`RecommendedRouteScreen` continua intacto.

### Testes

21 novos, 399 no total. `flutter analyze` sem problemas.

- `test/app/checkpoint_session_test.dart` (11): início na origem, avanço
  de uma etapa por confirmação, ordem exata dos checkpoints confirmados,
  confirmação fora de ordem/repetida ignorada, limite da chegada, rota de
  custo zero, retrocesso e desmarcação da chegada — e **dois testes sobre
  a rota real da ABCasa** (`P|PA0003` → EXP001) provando a relação N/N+1 e
  percorrendo a rota inteira até a chegada, com a instrução de cada etapa
  vinda da estrutura (`same(...)` na instrução e `instructionIndex` do
  checkpoint), não de um índice de lista de textos.
- `test/app/navigation_session_controller_test.dart` (+6): iniciar/avançar/
  chegar pelo controller, confirmação repetida sem efeito, sem rota não há
  o que iniciar, troca de origem e de destino descartam o progresso, rota
  nova não reaproveita etapa da anterior, retry zera o progresso.
- `test/features/route/checkpoint_navigation_screen_test.dart` (4): fluxo
  visível completo (iniciar → etapa 1 → etapa 2 → chegada, sem passar do
  fim), dois toques rápidos avançando uma única etapa, retrocesso e rota
  de custo zero. O controller de teste sobrescreve **apenas** `route` e
  `routeStatus`: `startNavigation`/`confirmCheckpoint`/`goBackOneCheckpoint`
  e `checkpointSession` são os de produção.

### Adaptação necessária

`startNavigation()` lê `route`/`routeStatus` pelos getters em vez dos
campos privados. Em produção é o mesmo valor; a diferença é permitir que um
controller de teste forneça uma rota pronta sem SQLite e ainda assim
exercite a lógica real de sessão — em vez de o teste reimplementar a
progressão num stub (problema que a revisão da 4.4 apontou em outro
contexto).

### Limitações conhecidas

Sem detecção automática de checkpoint, desvio, reroute, voz/TTS, sensores,
pedômetro, mapa, câmera e HUD — tudo fora desta fase. A sessão **não é
persistida**: fechar o app perde o progresso. A implementação experimental
do Módulo 5 continua fora do fluxo, sem integração e sem conversão de
`weight` em distância física.

### Correção após revisão independente da Fase 4.5

A revisão (Codex, somente leitura) reprovou a primeira versão desta fase
por **um bloqueador de gravidade alta**, corrigido nesta rodada.

**Causa raiz.** `CheckpointSession.confirm()` autorizava a confirmação
comparando `checkpoint.index != pending.index`. O índice de um
`RouteCheckpoint` é **posição dentro da sua própria rota** e reinicia em 0
a cada rota — ele não prova pertencimento à sessão. Consequência concreta:
guardando o checkpoint pendente (índice 1) da rota A, trocando o destino,
calculando a rota B e iniciando a sessão B — cujo pendente também é o de
índice 1 —, uma chamada `confirmCheckpoint(checkpointDaRotaA)` era aceita e
**avançava a sessão B**, por coincidência estrutural. A documentação
anterior, que tratava o índice como "identidade estável dentro da rota",
estava justificando exatamente esse erro.

**Distinção que passou a valer explicitamente:**

- `RouteCheckpoint.index` → **ordem/posição** da etapa na rota. Continua
  em uso para progressão, ordenação e apresentação.
- **identidade do checkpoint autorizado** → outra coisa, e é o que a
  confirmação exige.

**Mecanismo adotado.** A autorização passou a ser
`identical(checkpoint, pendingCheckpoint)`. Isso funciona porque a cadeia
inteira preserva as instâncias, o que foi verificado no código:
`RouteInstructionGenerator` cria cada `RouteCheckpoint` uma única vez,
`RecommendedRouteFound` guarda aquela lista, `CheckpointSession` a lê da
própria rota (`route.instructions.checkpoints`) e a UI devolve ao
controller exatamente o `pendingCheckpoint` que recebeu. Nada recria
checkpoints no caminho, então não foi preciso introduzir `routeId`, UUID,
hash de rota ou qualquer infraestrutura nova. A proteção contra toque duplo
continua valendo pelo mesmo mecanismo: depois da primeira confirmação o
pendente passa a ser **outra** instância, e a referência antiga do botão
deixa de autorizar.

**Testes acrescentados: 4, dos quais 3 distinguem as duas
implementações** — reprovam a autorização antiga por índice e passam com a
correção, verificado revertendo a linha:

- checkpoint pendente da rota A contra a sessão da rota B, com colisão de
  índice comprovada no próprio teste (`index` igual, `kind` igual, nó
  igual, instâncias distintas): confirmação rejeitada, `confirmedSteps`,
  posição lógica e pendente de B inalterados;
- checkpoint **fabricado** fora da rota, com todos os campos iguais ao
  pendente: rejeitado;
- no `NavigationSessionController`, o cenário real A → B: guardar o
  checkpoint da rota A, trocar destino, calcular e iniciar B, tentar
  confirmar o antigo — sessão B intacta na origem —, e em seguida
  confirmar o pendente **de B**, que avança normalmente.

O quarto teste — confirmação válida usa a própria instância pendente
(`identical` na posição lógica resultante) — passa nas **duas**
implementações e por isso **não** conta como detector da regressão: ele
existe para fixar o comportamento positivo, não para distinguir a
autorização antiga da nova.

**Achado de dado real durante o teste.** A primeira versão do teste A → B
usava EXP002 como destino da rota B e falhou com `pendingCheckpoint` nulo:
`P|PA0003` (a origem usada nos testes) **é um dos pontos de aproximação do
próprio EXP002**, então aquela rota é de custo zero e nasce chegada — sem
etapa pendente. O teste passou a usar EXP003, com uma asserção explícita
de que a rota B tem etapa a confirmar. Nenhum dado foi alterado para
acomodar o teste.

Resultado desta rodada: 403 testes passando; `flutter analyze` sem
problemas. Nada das Fases 2 e 3 precisou mudar.

## [Fase 4.6A] Identidade visual, Design System e primeira Home — 2026-09-18

### Objetivo

Dar ao ExpoGo a primeira identidade visual consistente e uma fundação de
Design System reutilizável, além de uma Home que substitua a sensação de
"tela técnica de protótipo" por uma entrada de produto. Fase
predominantemente de **apresentação**: nenhuma semântica de domínio,
roteamento, instruções ou checkpoints foi alterada.

### Referência visual

O usuário forneceu uma imagem conceitual do ExpoGo junto do prompt, usada
como **direção** (paleta azul-marinho + azul vivo + branco, aparência de
produto B2B, cards, hierarquia limpa, marca em destaque), **não** como
especificação pixel-perfect. A imagem **não está no repositório** — nenhum
caminho foi inventado para ela e nenhum arquivo externo foi copiado.
Recomendação registrada no relatório: se for mantida, guardar em
`docs/referencias/`.

### Identidade escolhida

- azul-marinho `#0B2545` como base institucional (cabeçalho, splash, card
  de destaque);
- azul vivo `#1A66F0` como cor primária/interativa;
- branco nas superfícies, `#F4F6FA` como fundo de tela, `#E1E6EF` nas
  bordas;
- texto `#0E1726` / secundário `#5A6478`;
- semânticas para sucesso, atenção e erro.

Contrastes verificados nas combinações realmente usadas: branco sobre
primária ≈ 5:1, branco sobre navy ≈ 15:1, texto secundário sobre branco
≈ 6:1 — todos acima de 4,5:1.

Marca: wordmark **Expo**+**Go** em texto, com o "Go" diferenciado em peso e
cor, mais um ícone de navegação (`near_me_rounded`). Nenhuma dependência
nova, nenhum asset gráfico, nenhum SVG — apenas widgets do Flutter. A
tipografia usa a fonte padrão da plataforma; nenhuma fonte externa foi
adicionada.

### Componentes criados

- `lib/core/design/expogo_colors.dart` — paleta (fonte única das cores);
- `lib/core/design/expogo_dimensions.dart` — espaçamentos, raios e alvo
  mínimo de toque;
- `lib/core/design/expogo_theme.dart` — `ThemeData` completo (color
  scheme, hierarquia tipográfica, `AppBar`, botões, campos, chips,
  divisores, snackbar, progresso);
- `lib/core/design/expogo_wordmark.dart` — `ExpoGoWordmark` e
  `ExpoGoWordmarkWithTagline`;
- `lib/core/design/expogo_card.dart` — `ExpoGoCard` (superfície, raio,
  borda e sombra sutil num lugar só);
- `lib/features/home/home_screen.dart` — a Home.

Componentes foram criados apenas onde há reuso real: o wordmark aparece na
Home e na abertura do boot; o card, no destaque e na seção "Como
funciona". Não houve botão customizado — a identidade dos botões vem do
tema (`ElevatedButtonThemeData`), o que a aplica de uma vez em todas as
telas das Fases 4.3–4.5 sem tocar nelas.

### Home

Estrutura: marca + assinatura "Navegue. Descubra. Conecte-se." →
"Olá, visitante!" com uma linha de contexto → card navy de destaque
"Navegar pela feira" com a CTA **"Começar uma rota"** → seção "Como
funciona" em três passos.

A CTA empurra `OriginSelectionScreen`, exatamente o fluxo já existente
(origem → destino → resumo → rota recomendada → navegação por
checkpoints). Nenhuma lógica desse fluxo foi duplicada na Home.

A seção "Como funciona" é texto descrevendo o fluxo real — é o que dá
corpo à tela sem inventar recurso.

`AppBootScreen` continua responsável só pelos estados do boot; no estado
`ready` ele passou a entregar a `HomeScreen`. A tela de carregamento
ganhou a marca sobre fundo navy, e a de erro foi restilizada (mesma
mensagem e mesmo botão de nova tentativa).

### Decisões tomadas

**As contagens técnicas saíram da tela.** A antiga view de boot pronto
mostrava "1099 pontos · 2127 conexões" — informação de protótipo, não de
produto. A garantia de que a base carregada é a **real** (e não o corredor
fictício de 7 nós) continua asserida no teste, agora no nível do
controller, que é onde ela realmente pertence. Nenhuma asserção foi
enfraquecida.

**Nenhum controle de funcionalidade futura.** Sem campo de busca, card de
mapa, favoritos, "Minha visita", notificações ou perfil — nem desabilitado,
nem decorativo. Um controle com aparência de pronto é uma promessa falsa. A
busca global fica para uma fase posterior, como o próprio prompt permite.

**Sem navegação inferior.** Nenhuma bottom bar com destinos vazios. A
Home é uma coluna rolável, então introduzir abas depois não exige
redesenho. "Orçamento" continua fora do produto; a direção futura
(Favoritos / Lista de visitas / Visitados) não foi bloqueada por nenhuma
decisão visual.

**Sem distância e sem localização.** Nada de metros, km, ETA ou tempo
estimado — `weight` é custo geométrico relativo (`CLAUDE.md` §7.1). Nada
de "você está aqui" automático: a posição continua vindo do checkpoint que
o usuário confirma (§14).

### Problema real encontrado

Com a fonte do sistema ampliada (1,6×) em tela pequena, a marca estourava
a linha — `RenderFlex overflowed by 20 pixels`, capturado pelo teste de
responsividade, não por inspeção visual. Corrigido envolvendo o wordmark em
`FittedBox(fit: scaleDown)`: a marca reduz para caber, como elemento
gráfico, enquanto o texto de conteúdo continua escalando normalmente.

### Fora do escopo (confirmado)

Mapa, câmera/HUD, AR, TTS/voz, sensores, pedômetro, favoritos, lista de
visitas, visitados, orçamento, perfil/login, notificações, histórico,
relatório de stands, busca global, filtros avançados, ranking/proximidade,
reroute, backend e sincronização — nada disso foi implementado, nem
simulado.

### Testes

407 passando (403 antes desta fase, +4). `flutter analyze` sem problemas.

`test/features/home/home_screen_test.dart` (4): marca/saudação/CTA
presentes; a CTA empurra `OriginSelectionScreen` **exatamente uma vez**
(verificado por `NavigatorObserver`, sem montar a tela de destino — que
sem boot consultaria o catálogo real); nenhuma funcionalidade futura
aparece como ação, nenhum campo de busca, nenhuma bottom bar, nenhuma
distância em metros, e uma única ação na tela; e a marca não estoura em
tela pequena com fonte 1,6×.

`test/widget_test.dart` foi ajustado ao novo estado pronto: em vez de
procurar "Base espacial carregada" e as contagens, verifica que a Home
aparece ("Olá, visitante!", "Começar uma rota") e mantém — no controller —
as asserções de 1.099 nós / 2.127 arestas que provam a base real.

### Limitações

Primeira versão visual, a ser avaliada no aparelho físico e possivelmente
refinada. Só tema claro nesta fase. Sem otimização para tablet.

---

## [Fase 4.6A.1] — Correções de UX e de encerramento após o teste físico — 2026-09-18

### O que motivou esta fase

A Fase 4.6A foi validada tecnicamente e instalada no aparelho físico
(Android 16). O teste de uso real expôs três problemas que nenhum teste
automatizado tinha como pegar, porque eram problemas de **desenho**, não de
implementação:

1. **Origem contaminada por texto de vizinhança.** A tela "Onde você está?"
   pesquisava direto nas 885 linhas de `referencias_ponto.csv`, filtrando
   pelo `rotulo_app`. Buscar `ZEEK` trazia também pontos de estandes
   vizinhos, porque o rótulo deles menciona ZEEK como referência
   ("Avenida P — entre a Rua 12 e a Rua 11 — ao lado de ZEEK"). O visitante
   via "Avenida P" como se fosse um lado da ZEEK.
2. **Duas telas dizendo a mesma coisa.** `TripSummaryScreen` mostrava
   origem e destino e pedia "Continuar"; `RecommendedRouteScreen` repetia
   as duas linhas logo em seguida, agora com a rota. Um toque a mais para
   ver a mesma informação duas vezes.
3. **A viagem não terminava.** Ao chegar ao destino, a sessão continuava
   concluída, a rota continuava `ready` e origem/destino continuavam
   escolhidos. A única ação oferecida era "Voltar uma etapa"; voltar com o
   gesto do sistema devolvia à rota recomendada de uma viagem já
   terminada, cujo "Iniciar navegação" reaproveitava a sessão concluída e
   abria direto na tela de chegada.

A auditoria do código somou dois achados relacionados: a busca não
normalizava acentos, e o rótulo visível "POIs" é vocabulário interno de
catálogo, não de visitante.

### O que foi implementado

#### Busca tolerante a acento — `lib/core/search/search_text.dart` (novo)

`normalizeForSearch`, `matchesSearch` e `matchesAnySearch`. Minúsculas +
dobra de diacríticos por mapa explícito (o Dart não expõe decomposição
canônica Unicode, e um mapa fechado é auditável).

O problema é real no catálogo da ABCasa, não hipotético: parte dos nomes
tem acento (`Praça de Alimentação`) e parte não (`AGUA E CAFÉ ABCasa
Fair`). Nenhuma das duas grafias pode ser exigida do visitante. **Os nomes
canônicos não foram alterados** — a normalização existe só na comparação.

#### Origem redesenhada: três formas, cada uma estrutural

`OriginSelectionScreen` deixou de ser uma lista e passou a escolher a
**forma** de dizer a posição:

```
Onde você está?
├── Estou em um expositor         -> ExpositorOriginScreen
│                                    -> ExpositorSideSelectionScreen
├── Estou em um ponto de interesse -> PoiOriginScreen
└── Estou em uma rua ou avenida    -> CrossingOriginScreen
                                     -> CrossingAvenueSelectionScreen
```

**Origem por expositor.** A busca inicial é sobre
`catalogo_expositores.nome`, não sobre `rotulo_app`. Escolhido o expositor,
`PlaceCatalog.approachPointsOfExpositor` devolve os pontos **próprios**
dele, derivados de `catalogo_referencias.id_expositor` — relação
estrutural, sem `contains`, sem parsing e sem nome de vizinho.

**Origem por rua/avenida.** `CatalogoRepository.allCruzamentos()` lê os 165
nós `CRUZAMENTO` pelos campos **estruturados** `nodes.rua`/`nodes.avenida`.
`PlaceCatalog.crossingsByRua()` agrupa; escolhida a rua, só as avenidas que
formam cruzamento real com ela são oferecidas. `crossingOf(rua, avenida)`
devolve `null` para um par inexistente — nenhum nó é fabricado, nenhuma
coordenada é criada e o schema não mudou.

**Origem por POI.** `selectOrigin` passou a aceitar POI roteável, e
`PoiOriginScreen` lista apenas os que têm nó (`listRoutableOriginPois`),
para não convidar a escolher algo que seria recusado depois. A recusa
amigável continua existindo como rede de segurança. Um POI roteável
resolve **direto** para o seu nó: nenhum "lado" de POI foi inventado,
porque a base não representa isso.

#### `PlaceType.crossing` e a resolução única da origem

Um cruzamento vem do grafo, com `rua`/`avenida` estruturados, e não existe
em `referencias_ponto.csv` — tratá-lo como `referencePoint` faria
`placeById` prometer uma linha de catálogo inexistente. Daí o novo valor de
enum.

`PlaceCatalog.originNodeIdOf(place)` é a **fonte única** da resolução
"lugar -> nó de origem", usada tanto pela seleção (para recusar na hora)
quanto por `RecommendedRouteService.plan` (para montar a busca). Duas
implementações separadas poderiam divergir.

`selectOrigin` virou `Future<void>`, por simetria com `selectDestination` e
pelo mesmo motivo: resolver a roteabilidade de um POI é consulta ao
catálogo. Passou a recusar **expositor** com `ArgumentError` (um expositor
não é um ponto — há casos com 7 lados na base; escolher um deles seria
adivinhar de onde o visitante olha) e **POI catalog-only** com
`PlaceNotRoutableException`.

#### `TripSummaryScreen` fora do fluxo

O destino agora leva direto a `RecommendedRouteScreen`, que assumiu as duas
responsabilidades de apresentação: confirmar a viagem (origem/destino, com
rótulo e detalhe) e mostrar a rota calculada.

O arquivo e o teste foram **removidos**, não mantidos inertes: uma tela
inalcançável mais a sua suíte é peso morto que apodrece. A garantia
valiosa daquele teste — a proteção contra "markNeedsBuild during build" na
transição — foi **portada** para
`test/features/place_selection/destination_selection_screen_test.dart`,
onde o risco agora mora: é a tela de destino que continua montada
observando o controller quando a de rota dispara o cálculo.

Preservados integralmente: o disparo pós-frame de `calculateRoute()`, o
`mounted` check, o disparo único e a proteção de resultado obsoleto por
`_routeRequestGeneration`.

#### Navegação por checkpoints: apresentação refinada

A lógica de sessão (`CheckpointSession`, `identical(checkpoint, pending)`,
proteção de toque duplo) **não foi tocada**. Mudou só a apresentação:
destino em destaque, "Etapa X de Y", instrução principal grande, "Cheguei
aqui" como ação primária e "Voltar uma etapa" como secundária.

**Progresso visual discreto**, derivado exclusivamente de
`confirmedSteps`/`totalSteps`: marcadores ligados por traço (até 8 etapas)
ou barra equivalente acima disso. Nunca metros, nunca percentual de
distância física, nunca posição contínua.

**Ícone da manobra** derivado de `RouteInstruction.kind`, que a Fase 3 já
classificou pela geometria (`classifyTurn`). A UI não recalcula geometria e
não lê o texto para decidir o lado. Curva à esquerda e à direita ganham
seta de manobra, porque "esquerda" e "direita" são relativas ao sentido de
deslocamento na rota — o que a instrução realmente afirma. Partida e
continuação ganham uma **placa de sinalização**, não uma seta: o ExpoGo não
sabe para onde o corpo ou o aparelho do visitante estão apontando (sem
sensor nesta fase, e a orientação é sempre relativa à última calibração,
`CLAUDE.md` §12). Uma seta "para cima" afirmaria conhecer essa direção.
Nenhum sensor foi integrado.

#### Encerramento explícito da viagem

`NavigationSessionController.finishNavigation()` limpa sessão, rota,
motivo/erro, origem e destino, e incrementa a geração da requisição (um
cálculo em voo da viagem encerrada não pode aterrissar depois). O boot
**não** é desfeito: banco, grafo e catálogo continuam carregados —
finalizar uma viagem não é reiniciar o app.

A tela de chegada mostra ✓ / "Você chegou!" / destino / "Rota concluída" /
**[Finalizar navegação]**, e mantém "Voltar uma etapa" — uma confirmação
acidental precisa ser corrigível antes do encerramento.

Ordem que importa: **primeiro o estado, depois a pilha**. `finishNavigation`
garante a pós-condição; o `popUntil((route) => route.isFirst)` só reflete
isso na navegação (a Home é a raiz da árvore, montada por
`AppBootScreen`). Resolver só com `pop` era exatamente o bug.

#### Outros ajustes

- Filtro de destino "POIs" -> **"Outros locais"**; dica de busca "expositor,
  banheiro ou local". Os conceitos internos (`PlaceType.poi`) não foram
  renomeados.
- `SearchablePicker` (novo) concentra carregamento, erro com "Tentar
  novamente", busca normalizada e trava de seleção concorrente. Existe
  porque esta fase criou quatro listas com o mesmo comportamento, e
  repetir isso quatro vezes garantiria que uma ficasse sem uma proteção.
- Home: nenhum redesenho, conforme o escopo desta correção.

### Decisões técnicas e por quê

**Pertencimento estrutural, não textual.** `referenciasOfExpositor` já
existia desde a Fase 4.2 e consulta `id_expositor`. O conserto foi usá-la,
não filtrar melhor o rótulo. Qualquer heurística de texto erraria de novo
na próxima base regenerada.

**Nenhum ponto colapsado por nome de via.** Há 8 pares (expositor, via) com
dois pontos próprios na base atual — por exemplo EXP201 com dois pontos na
`Rua 8` e EXP163 com dois na `Avenida R`. Tratar "mesma via" como "mesmo
lugar" esconderia um lado real do estande. A lista tem uma entrada por nó;
quando a via se repete dentro do expositor, aqueles pontos recebem o
`rotulo_app` completo como contexto de desempate. A identidade (`nodeId`)
nunca é substituída por texto.

Curiosidade útil encontrada na base: o campo `lado` **não** desempata
sozinho — EXP163 tem dois pontos na `Avenida R` com `lado` idêntico
("Oeste (voltado para a Avenida R)"), e só o `rotulo_app` os distingue
("entre a Rua 7 e a Rua 6" vs. "entre a Rua 6 e a Rua 4"). Por isso o
desempate usa o rótulo completo, não o `lado`.

**Apresentação da origem: expositor como nome, lado como detalhe.** O
`Place` de origem de um lado de expositor recebe `displayName` = nome do
expositor e `subtitle` = o lado, mantendo `technicalId` = nó. Isso produz
"ZEEK / Avenida Q" sem nenhum campo novo no modelo, e o rótulo longo do
cadastro deixa de aparecer na tela de rota.

**Ordenação natural das vias.** As ruas saem como `Rua 1 … Rua 16`, não
`Rua 1, Rua 10, Rua 11…`. É ordenação de apresentação sobre um campo já
estruturado, com fallback textual se o sufixo numérico não existir — não é
extrair estrutura de um rótulo.

**Nenhuma escolha por proximidade.** Se a busca devolver vários locais
equivalentes, todos aparecem individualmente. Nada é decidido em silêncio:
nem o primeiro, nem o de menor id, nem o "mais próximo", nem o de menor
custo de rota. Escolher pelo custo seria especialmente ruim — exigiria
rotear antes de o usuário pedir e transformaria a decisão dele numa
otimização invisível.

**Nenhum POI novo cadastrado.** A base atual tem **um único** "AGUA E CAFÉ
ABCasa Fair" (POI003). Nada foi acrescentado aos CSVs. O teste de
múltiplos resultados usa dois POIs sintéticos passados ao componente, só
para provar que a arquitetura continua correta se um dia houver mais.

**Mapa continua fora.** Nenhum placeholder falso de mapa foi criado. A
planta 2D com a rota desenhada segue sendo a Fase 4.7.

### Divergências e verificações contra a base real

Todos os pressupostos do prompt foram confirmados na base, por inspeção
direta com o módulo `csv` do Python (nunca separação por vírgula na mão,
que já causou conclusão errada em fases anteriores):

- **ZEEK = EXP371**, com exatamente dois pontos próprios: `P|PA0882`
  (`Rua 11`) e `P|PA0883` (`Avenida Q`). Confere com o prompt.
- **`Avenida P` não é lado da ZEEK.** O ponto `P|PA0002` está na
  `Avenida P`, menciona ZEEK no rótulo e pertence a **EXP001 = 3UD
  PLASTIC**. Simetricamente, os dois pontos da ZEEK mencionam
  "3UD PLASTIC" no rótulo — as duas vizinhas se citam. É a confirmação de
  que o filtro textual estava lendo vizinhança como pertencimento.
- **`Rua 11 + Avenida Q` = `X|Rua 11|Avenida Q`.** Confere.
- **Combinações inexistentes existem de fato**: dos 16 × 18 = 288 pares
  teóricos, só 165 são cruzamentos reais. A `Rua 11` cruza da `Avenida G` à
  `Avenida R`; `Rua 11 × Avenida A` não existe.
- **POIs roteáveis são um subconjunto estrito**: 70 POIs cadastrados, dos
  quais os da zona pública (POI001, POI005–POI008, POI011–POI019 e os três
  depósitos) não têm nó navegável. 32 dos 39 banheiros são roteáveis.

Nenhum pressuposto teve de ser forçado, e **nada na base espacial foi
alterado**.

Sobre `docs/requisitos_v2.md`: **não há contradição a corrigir**. RF03
("solicitar o lado/ponto de referência quando a origem possuir múltiplas
frentes") e RN02 ("uma origem com múltiplas frentes não pode ser utilizada
sem a identificação do lado") descrevem exatamente o que a nova seleção por
expositor passou a fazer — antes desta fase o app, na prática, não cumpria
o RF03. Nenhuma revisão documental geral foi feita.

### Como testar

```
flutter test
flutter analyze
```

Suítes novas ou mais relevantes:

```
flutter test test/core/search/search_text_test.dart
flutter test test/data/repositories/place_catalog_test.dart
flutter test test/features/place_selection
flutter test test/features/route
flutter test test/app/navigation_session_controller_test.dart
```

### Resultados dos testes

**469 passando** (407 antes; −3 da suíte removida da `TripSummaryScreen`,
+65 novos). `flutter analyze`: "No issues found!". `git diff --check`: sem
problemas de espaço em branco.

Distribuição dos acréscimos:

- `test/core/search/search_text_test.dart` (12): as quatro grafias de
  "água" encontram tanto `Praça da Água` quanto `AGUA E CAFÉ ABCasa Fair`;
  "praca" encontra "Praça de Alimentação"; consulta vazia é "sem filtro" e
  não "nada encontrado"; campo nulo não casa nem quebra.
- `test/data/repositories/place_catalog_test.dart` (+15, sobre a base
  real): ZEEK resolve para EXP371 com `{Rua 11, Avenida Q}` e
  `{P|PA0882, P|PA0883}`; `Avenida P` não é oferecida **e** o teste prova
  independentemente que o ponto da Avenida P que menciona ZEEK pertence à
  3UD PLASTIC; buscar "zeek" na lista de expositores devolve um só
  resultado; a identidade do nó sobrevive ao `asOriginPlace`; dois pontos
  na mesma via não são colapsados (o caso é **descoberto pelas referências
  cruas**, não pelo método em teste, para não haver circularidade);
  `Rua 11 + Avenida Q` resolve e `Rua 11 + Avenida A` devolve `null`; os
  165 cruzamentos entram, em ordem natural (`Rua 2` antes de `Rua 10`);
  POI003 resolve para nó, POI001 não (verificado direto no grafo, não pela
  resposta do método); `listRoutableOriginPois` é subconjunto estrito.
- `test/app/navigation_session_controller_test.dart` (+9): origem aceita
  referência, cruzamento e POI roteável; recusa expositor
  (`ArgumentError`) e POI catalog-only (`PlaceNotRoutableException`), sem
  substituir a origem já escolhida — as duas recusas verificadas com
  `expectLater` sobre o `Future`, porque um `throw` síncrono dentro de um
  corpo `async` chega como Future rejeitado e `expect(() => …)` não o
  veria; `finishNavigation` limpa tudo e notifica uma vez; sessão
  concluída não é reaproveitável; nova viagem começa limpa e funciona;
  cálculo em voo não aterrissa depois do encerramento; o boot sobrevive; e
  a rota de custo zero (`P|PA0003` é, ele mesmo, ponto de aproximação de
  EXP002) finaliza corretamente sem etapa fictícia.
- `test/features/place_selection/` (37 no total): o seletor de forma
  oferece as três opções e cada uma empurra a tela real exatamente uma vez
  (um teste por forma, porque depois de um `tap` que empurra rota a
  transição já começou e um segundo toque na mesma árvore não chega ao
  cartão de baixo); busca de expositor não traz a vizinhança; os lados da
  ZEEK não incluem Avenida P; escolher um lado produz `technicalId`
  `P|PA0883` com apresentação "ZEEK / Avenida Q"; dois lados na mesma via
  continuam sendo duas entradas distinguíveis e cada uma leva ao seu nó;
  só avenidas válidas são oferecidas; destino navega **direto** para
  `RecommendedRouteScreen` (verificado pelo builder da rota, não só pelo
  texto) e não há "Confirmar"/"Continuar" no caminho; a busca de destino
  ignora acento nos dois sentidos; dois locais homônimos aparecem
  individualmente e nada é escolhido sozinho.
- `test/features/route/` (17 no total): origem e destino amigáveis com
  rótulo `ORIGEM`/`DESTINO` e sem o rótulo longo do cadastro; "Iniciar
  navegação" inicia a sessão e navega uma única vez; o progresso visual
  acompanha `confirmedSteps` (1 marcador preenchido no início, 2 após uma
  confirmação, de volta a 1 ao voltar uma etapa) e não exibe percentual
  nem metros; a tabela `RouteInstructionKind -> ícone` é verificada
  diretamente, inclusive que **nenhum** tipo usa seta de orientação
  absoluta; a tela usa essa tabela (placa na partida, seta à direita na
  segunda etapa); toque duplo continua avançando uma etapa só; "Voltar uma
  etapa" funciona e continua disponível **depois** da chegada; "Finalizar
  navegação" limpa o estado antes de voltar à Home, e o retorno à raiz
  remove de fato as telas da viagem da pilha.

### Problemas encontrados e como foram resolvidos

**`selectOrigin` assíncrono e os testes existentes.** Tornar o método
`Future<void>` quebrou o teste que verificava a recusa de expositor:
`expect(() => controller.selectOrigin(x), throwsArgumentError)` não falha
mais, porque o lançamento síncrono dentro de um corpo `async` volta como
Future rejeitado. Mesmo erro já corrigido na Fase 4.3 — a solução é
`await expectLater(future, throwsA(...))`. Os 9 pontos de chamada foram
ajustados para `await`.

**Onde colocar a proteção contra `notifyListeners()` durante build.**
Removendo a `TripSummaryScreen`, o teste que provava essa proteção ficaria
sem tela. Em vez de descartá-lo, o controller de teste
`_NotifyingRouteController` migrou para a suíte da tela de destino, que é
a nova tela anterior — a proteção continua sendo exercitada exatamente
onde o risco existe.

**Contagem de navegações e a rota raiz.** Um `NavigatorObserver` registra
também o push da rota `/`. Os testes passaram a guardar a contagem antes da
ação e a medir a diferença, em vez de esperar `hasLength(1)`.

**Um `tap` por árvore quando o toque empurra rota.** Tocar nas três opções
do seletor em sequência, na mesma árvore, registrava só a primeira
navegação: depois do primeiro `tap` a transição já começou e o toque
seguinte não alcança mais o cartão de baixo. O teste foi dividido em um
caso por forma, com a árvore recém-montada.

### Pendências / próximos passos

- Avaliar no aparelho físico o novo fluxo completo (origem em três formas,
  rota, navegação, chegada e finalização) e refinar o visual conforme a
  observação real.
- Home: evolução visual maior, deliberadamente fora desta correção.
- **Fase 4.7**: planta 2D, `RoutePlan` desenhado sobre ela, origem/destino
  e eventualmente a posição lógica por checkpoint.
- Atalhos para alterar origem/destino a partir da tela de rota: só
  "Mudar o destino" (voltar uma tela) foi oferecido. Um atalho que pulasse
  direto para a origem teria de desmontar telas intermediárias e reordenar
  a pilha — complexidade sem retorno nesta fase, deliberadamente deixada
  de fora.
- Continua fora: mapa, TTS, câmera/HUD, sensores, pedômetro, backend,
  favoritos/Minha Visita/orçamento e proximidade automática.

---

## [Fase 4.6A.1 — pós-review] Correções após revisão independente #1 — 2026-09-18

A revisão read-only do Codex retornou **NÃO APROVADO** com quatro achados
concretos. Esta entrada registra só as correções; o histórico anterior da
fase permanece como estava.

### 1. Race condition na seleção assíncrona de origem (severidade alta)

**O problema.** `selectOrigin` virou `Future<void>` nesta fase, e para POI
ele consulta o catálogo antes de publicar. Isso abriu uma janela real entre
o `await` e a publicação:

```
selectOrigin(POI A)    -> começa, fica pendente no catálogo
selectOrigin(B)        -> conclui e publica B
(resolução de A volta) -> publicava A por cima de B
```

A mesma janela permitia dois estragos piores: uma seleção pendente
**ressuscitar** uma viagem já encerrada por `finishNavigation()`, e uma
resolução vencida chamar `_resetRouteState()` e **derrubar a rota** que
pertencia a uma seleção mais nova.

`_routeRequestGeneration` não cobria isso, e não deveria: ele responde "este
*cálculo de rota* em voo ainda vale?", não "esta *seleção* em voo ainda
vale?".

**A proteção.** Um token próprio, `_selectionGeneration`, deliberadamente
**separado** de `_routeRequestGeneration`. Cada seleção tira um ticket antes
de qualquer `await` e só publica se ele ainda for o corrente. Incrementam o
contador: `selectOrigin`, `selectDestination` e `finishNavigation`.

`_resetRouteState()` **não** toca nele, de propósito: ele também é chamado
por `calculateRoute`, e um recálculo não pode descartar uma seleção que o
usuário acabou de fazer e que ainda está resolvendo. As duas
responsabilidades permanecem independentes — misturá-las trocaria um bug
por outro.

Uma resolução vencida é descartada **em silêncio**: não publica, não zera
rota e não chama `notifyListeners()`, que reconstruiria a UI sem nenhuma
mudança de estado.

O ticket é tirado **depois** do guarda de `ArgumentError` para expositor
(que é erro de programação, não intenção do usuário) e **antes** do `await`.

`selectDestination` recebeu a mesma proteção: a janela entre o `await` do
catálogo e a publicação é idêntica nos dois, e deixar só um protegido seria
arbitrário.

### 2. Custo zero ficava sem saída (severidade média)

**O problema.** Quando origem e destino resolvem para o mesmo nó, a
`RecommendedRouteScreen` diz "Você já está no destino" e — corretamente —
não abre a navegação por etapas, porque não há etapa para confirmar. Só que
o "Finalizar navegação" implementado na Fase 4.6A.1 mora justamente na tela
de chegada, dentro da navegação por etapas. Resultado: a viagem de custo
zero ficava presa com origem, destino e rota ainda escolhidos, sem nenhuma
forma de encerrar.

**A correção.** O estado de custo zero passou a oferecer **Finalizar
navegação**, com a mesma semântica do encerramento normal. Nenhum checkpoint
fictício foi criado e a tela de navegação por etapas não é aberta só para
dar acesso ao botão.

A regra de ordem ("primeiro o estado, depois a pilha") foi extraída para
`lib/features/route/trip_exit.dart` — `finishTripAndReturnHome` —, usada
agora pelas duas telas que encerram viagem. Duplicá-la abriria a porta para
uma das duas esquecer a ordem, que foi exatamente o bug original.

### 3. Teste pós-frame não reproduzia a regressão (severidade média)

**O problema.** Ao remover a `TripSummaryScreen`, o teste de "notifyListeners
durante build" migrou para a suíte da tela de destino. Mas
`DestinationSelectionScreen` **não observa o controller**: não havia ninguém
montado para sofrer a notificação síncrona, então o teste ficaria verde mesmo
se o `addPostFrameCallback` fosse removido. Um `expect(takeException(),
isNull)` sobre uma árvore sem observador não prova nada.

**A correção.** Em produção quem observa é a Home envolvida pelo
`ListenableBuilder` de `AppBootScreen`, que continua montada enquanto
origem, destino e rota são empilhadas. Os testes passaram a reproduzir essa
montagem (`_AppComHomeObservadora` + `_HomeObservadora`), e o grupo tem dois
casos que se contrastam:

- uma tela **deliberadamente errada** (`_RotaSemPosFrame`, que chama
  `calculateRoute()` direto no `initState`) é aberta nessa montagem, e o
  teste exige que a exceção ocorra e contenha `markNeedsBuild` — é a prova
  de que a montagem detecta a regressão;
- a tela real, na **mesma** montagem e pelo fluxo real, não lança nada, e o
  observador ancestral é visto reconstruindo (`rota: idle` ->
  `rota: calculating` -> `rota: ready`) — prova de que a notificação chegou
  nele, só num momento seguro.

A implementação não foi alterada: pós-frame, `mounted`, disparo único e
proteção de requisição obsoleta seguem como estavam.

### 4. Teste de POIs homônimos era fraco (severidade média)

**O problema.** O teste mostrava dois POIs de mesmo nome e terminava em
`expect(selecionados, isEmpty)` — sem tocar em nenhum. Uma implementação que
sempre selecionasse o primeiro passaria.

**A correção.** O teste agora localiza o **segundo** pelo seu contexto
amigável (`find.ancestor` do subtítulo até o `ListTile`), toca nele e exige:
exatamente uma seleção, `technicalId` igual a `POI901`, `id` igual ao do
segundo, e exatamente uma navegação. O `technicalId` continua fora da UI —
a desambiguação visível é o contexto cadastral, não o id.

### Como testar

```
flutter test
flutter analyze
```

Suítes diretamente afetadas:

```
flutter test test/app/navigation_session_controller_test.dart
flutter test test/features/place_selection/destination_selection_screen_test.dart
flutter test test/features/route/recommended_route_screen_test.dart
```

### Resultados dos testes

**480 passando** (469 antes; +11). `flutter analyze`: "No issues found!".
`git diff --check`: sem problemas de espaço em branco.

Testes acrescentados:

- **Race de seleção (7)**, todos com `Completer` mantendo a primeira
  resolução realmente pendente, e com a proteção verificada **no
  controller** (nenhum widget participa):
  - CASO A — POI A pendente, origem B conclui, A termina depois: a origem
    final continua sendo B;
  - CASO A (variação) — a resolução vencida também não zera a rota que
    pertence a B;
  - CASO B — POI A pendente, `finishNavigation()`, A termina: `origin`,
    `destination`, `route` e `checkpointSession` continuam nulos;
  - CASO C — duas seleções assíncronas, B conclui primeiro, A depois: B
    permanece;
  - descartar uma resolução vencida não gera nenhuma notificação;
  - o destino tem a mesma proteção;
  - um recálculo de rota **não** invalida uma seleção pendente (controle
    positivo das proteções independentes).
- **Custo zero (2)**, pelo caminho real (Home raiz -> destino -> rota):
  a tela mostra "Você já está no destino" sem "Iniciar navegação" nem
  "Etapa"; "Finalizar navegação" chama a API real, deixa origem, destino,
  rota e sessão limpos e volta à Home removendo as telas da viagem; e a
  rota encerrada não é reaproveitável.
- **Pós-frame (2)**, o par contrastante descrito acima.
- **Homônimos (1)**, reescrito conforme o item 4.

### Verificação por mutação

Cada correção foi conferida revertendo temporariamente a implementação e
confirmando que os testes **falham**:

- removendo as duas linhas `if (generation != _selectionGeneration) return;`
  -> **6 testes falham**, incluindo os quatro casos exigidos (A, A-variação,
  B e C). O controle positivo ("recálculo não invalida seleção") continua
  passando nas duas versões, como esperado — por isso ele não conta como
  detecção;
- removendo o botão "Finalizar navegação" do estado de custo zero -> **2
  testes falham**;
- fazendo a lista de destino selecionar sempre `filtered.first` -> o teste
  de homônimos **falha**;
- o par pós-frame já é autoverificável: o primeiro caso do grupo exige que
  a versão errada quebre.

### Problemas encontrados e como foram resolvidos

**Como manter uma resolução de POI realmente pendente num teste.** Ordenação
de microtasks não serve — a consulta ao catálogo completa sozinha. A solução
foi um `_GatedCatalog`, subclasse do `PlaceCatalog` real que intercepta
apenas `originNodeIdOf`/`routableNodeIdOfPoi` e devolve o `Future` de um
`Completer` que o teste controla, mais um controller que passa a servir esse
catálogo depois do boot. Todo o resto continua sendo o catálogo de verdade
sobre a base importada, e nenhum método de seleção é sobrescrito: a
proteção sob teste é a de produção.

**O silêncio do descarte e a tela que chamou.** Uma seleção descartada
completa o `Future` sem publicar, então, em teoria, a tela que fez
`await selectOrigin(...)` poderia navegar adiante com a origem errada. Na
prática não pode, e vale registrar por quê: só duas coisas invalidam uma
seleção pendente — outra seleção, que a trava `_selecting` do
`SearchablePicker` impede de acontecer na mesma tela; e
`finishNavigation()`, que volta à raiz e desmonta as telas de seleção,
fazendo o `if (!context.mounted) return` barrar a navegação tardia. Um
retorno booleano de `selectOrigin` resolveria isso de forma mais explícita,
mas mudaria a assinatura dos quatro seams de tela sem ganho concreto hoje —
fica anotado como possibilidade se o fluxo passar a ter mais pontos de
seleção concorrente.

### Pendências / próximos passos

Nada novo além do que a entrada da Fase 4.6A.1 já registra. A fase segue
aguardando nova revisão independente, sem commit e sem push.

---

## [Fase 4.6A.1 — orientação] Instruções por referências estruturadas — 2026-09-19

### Problema observado no teste físico

A rota **5L TREVISAN (lado Avenida L) → AD VELAS** produziu, no aparelho:

```
1. Siga pela Avenida L.
2. Vire à esquerda na Rua 9 e siga até AD VELAS.
```

Duas lacunas concretas, e nenhuma delas é erro de roteamento:

1. **A primeira frase não diz para que lado caminhar.** Quem está parado na
   Avenida L tem dois sentidos possíveis e o texto não desempata.
2. **A segunda não diz onde parar.** O AD VELAS fica no meio de um
   quarteirão da Rua 9; sem referência, o visitante só descobre que passou
   quando já passou.

O fluxo em si — seleção, rota, checkpoints, chegada e finalização —
funcionou corretamente.

### Causa

As instruções eram redigidas a partir de **apenas dois dados**: a ação
(partir/virar/continuar) e o nome da via. Tudo o que daria sentido ao
percurso — quais cruzamentos são atravessados, em que ordem, onde a etapa
termina, o que vem logo depois do destino — já existia no `RoutePlan`, mas
nunca chegava ao texto.

Não era falta de dado; era falta de **modelo**. O gerador produzia o trecho
e descartava o contexto dele.

### Solução: contexto estrutural derivado do plano

Duas peças novas em `lib/domain/instructions/route_reference.dart`:

- **`CrossingReference`** — um cruzamento reconhecível, construído a partir
  dos campos **estruturados** do nó (`rua`/`avenida`). `nameAlong(via)`
  resolve como citá-lo para quem já está numa das duas vias: quem anda pela
  Avenida L reconhece `Rua 9 × Avenida L` como "a Rua 9".
- **`RouteSegmentGuidance`** — o contexto de um trecho: os cruzamentos
  atravessados **na ordem do caminho**, o nó em que o trecho termina, esse
  nó como cruzamento quando for um, e o nó imediatamente anterior ao fim.

O `RouteInstructionGenerator` passou a anexar a guidance a cada
`RouteInstruction`, lendo `plan.path` entre o início e o fim do trecho. O
`RouteInstructionRenderer` passou a usá-la na redação.

O resultado real, gerado pelo roteador de verdade:

```
caminho: P|PA0208 -> X|Rua 8|Avenida L -> X|Rua 9|Avenida L
         -> X|Rua 9|Avenida K -> X|Rua 9|Avenida J -> X|Rua 9|Avenida I
         -> P|PA0005

1. Siga pela Avenida L em direção à Rua 8 e continue até o cruzamento com
   a Rua 9.
2. Vire à esquerda na Rua 9 em direção à Avenida K e siga até AD VELAS,
   que fica depois da Avenida I e antes da Avenida H.
```

E pelo sentido oposto, partindo do cruzamento Rua 9 × Avenida G:

```
Siga pela Rua 9 até AD VELAS, que fica depois da Avenida H e antes da
Avenida I.
```

### Decisões técnicas e por quê

**O sentido vem da ordem do caminho, não da coordenada.** O primeiro
cruzamento atravessado num trecho só pode estar à frente de quem parte do
início dele. Isso dispensa comparar coordenadas, projetar vetores ou
adivinhar orientação — e, por construção, nunca cita um cruzamento atrás do
visitante nem fora da rota.

**Os campos `rua`/`avenida` subiram para o domínio.** `GraphNode` ganhou os
dois como opcionais, preenchidos por `GraphRepository.nodeFromRow` a partir
de colunas que a persistência **já gravava** desde o schema v2. Mesmo
caminho e mesma justificativa do `wcLayout` (decisão D2): sem mudança de
schema, sem migração e sem tocar nos CSVs.

**O rótulo não é fonte espacial — e a base prova isso.** `P|PA0208` tem
`rotulo_app` "Avenida L — entre a Rua 7 e a Rua 5", mas está ligado a
`X|Rua 8|Avenida L` e `X|Rua 7|Avenida L`, e sua coordenada (y=1745,5)
fica entre a Rua 8 (1665) e a Rua 7 (1826). `P|PA0001` diz "entre a Avenida
P e a Avenida Q" e está entre a O (2276) e a P (2381), em x=2302,2.
Orientar por esse texto mandaria o visitante para o lado errado. Registrado
abaixo como questão cadastral; **nenhuma correção especulativa foi feita nos
dados**.

> **Atualização posterior (2026-09-28).** A leitura acima estava invertida: o
> `rotulo_app` concorda com o cadastro, e o que diverge é a **coordenada**. A
> auditoria da base espacial mostrou que `P|PA0001` (3UD PLASTIC, face da
> Rua 11) é um caso M2: o gerador original o pôs no trecho Av O → Av P, e o
> correto é Av P → Av Q — confirmado depois pelo responsável do projeto na
> planta. `P|PA0208` está no mesmo grupo (M2 de alta confiança, conferido na
> planta durante a auditoria). Nenhum dos dois foi corrigido ainda: os M2
> pertencem à futura Etapa C.

**A referência-limite é limite, nunca alvo.** O cruzamento logo depois do
destino é encontrado por adjacência: vizinhos do destino por arestas da
**mesma via de aproximação**, descartando aquele de onde o visitante veio
(`nodeBeforeEnd`). É esse descarte que faz a referência trocar quando a
aproximação muda de sentido. O texto diz que o destino "fica antes da
Avenida H" e em nenhuma formulação manda alcançá-la.

**Sem certeza, o texto cala.** Zero ou mais de um candidato além do destino
→ nenhuma referência. Cruzamento sem as duas vias → não é referência. Sem
grafo → sem limite posterior. Trecho sem cruzamento intermediário → sem
frase de sentido. Em todos esses casos sai a redação simples da Fase 3, que
continua verdadeira.

**Legibilidade no celular.** A frase cita a referência de saída e a de
aproximação, não a lista inteira de cruzamentos. Num trecho longo da Rua 9
isso é a diferença entre duas linhas e um parágrafo.

**Nada de lado físico do estande.** O texto não diz "à sua esquerda" nem
indica entrada: a base cadastra o *lado da via* a que o ponto pertence, não
de que lado ele fica para quem caminha num sentido ou noutro.

### Contratos preservados

Intocados: `MulticriteriaRouter`, `Dmin` global + 2%, `RoutePlan` e suas
arestas exatas, `GraphEdge.weight` como custo relativo,
`SpatialCoordinateTransform`, `compassAngleToMathAngle`, política de
trânsito por POIs, M5 experimental isolado e a base espacial.

**Checkpoints: nenhum acrescentado.** Continua valendo N instruções ↔ N+1
checkpoints, posição lógica no último checkpoint confirmado, avanço só por
"Cheguei aqui", retrocesso, chegada,
`identical(checkpoint, pendingCheckpoint)` e proteção contra toque duplo.

**Referência textual e checkpoint confirmável são coisas diferentes.** Um
cruzamento citado como referência (a Rua 8, a Avenida K) é informação de
leitura: o visitante passa por ele sem confirmar nada. Só os checkpoints da
Fase 3 pedem confirmação. Há teste que percorre rotas reais e verifica que
nenhum cruzamento apenas atravessado virou checkpoint.

A tela de navegação ganhou uma linha dizendo **qual lugar** o botão
confirma ("Confirme quando chegar: Rua 9 × Avenida L"). Ela lê o
`pendingCheckpoint` **uma única vez** e usa a mesma instância no rótulo e no
botão — recriar um checkpoint para exibir quebraria a autorização por
identidade.

As duas telas consomem `route.instructionTexts`, o mesmo texto: não há
lógica geométrica duplicada na UI.

### Como testar

```
flutter test test/domain/instructions/route_guidance_real_base_test.dart
flutter test test/domain/instructions/route_guidance_test.dart
flutter test test/features/route/checkpoint_navigation_screen_test.dart
flutter test
flutter analyze
```

### Resultados dos testes

**519 passando** (480 antes; +39). `flutter analyze`: "No issues found!".
`git diff --check`: sem problemas de espaço em branco.

- **`route_guidance_real_base_test.dart` (18)** — sobre a base real, com
  rotas do `MulticriteriaRouter` de verdade: a geometria pressuposta
  confere e o rótulo cadastral a contradiz; a primeira instrução indica o
  sentido (Rua 8) e o ponto de decisão (Rua 9), sem confundir uma com a
  outra; a chegada ao AD VELAS fica entre a I e a H e nenhuma formulação
  manda alcançar a H; a aproximação pelo sentido oposto troca a referência
  posterior, e os dois sentidos produzem textos diferentes; a referência
  acompanha o approach e as arestas que o plano escolheu; via única longa
  funciona sem depender da instrução seguinte; destino antes do próximo
  cruzamento não ganha referência anterior inventada; sem grafo não há
  limite posterior; custo zero não produz instrução nem direção; N/N+1
  preservado e nenhum cruzamento atravessado virou checkpoint; caminho
  empatado (as duas saídas da origem têm peso idêntico) não depende de id
  de aresta.
- **`route_guidance_test.dart` (14)** — fixtures para os casos-limite: o
  mesmo trecho invertido inverte as referências; rótulo mentiroso não
  determina o nome; cruzamento sem avenida, approach intermediário e
  conector sem via não viram referência; coordenadas idênticas não quebram
  nem inventam sentido; dois candidatos além do destino silenciam a
  referência; arestas paralelas contam como um candidato; vizinho por outra
  via não é limite.
- **`checkpoint_navigation_screen_test.dart` (+6)** — o alvo da confirmação
  é nomeado pelos campos estruturados; na última etapa é o destino; sem via
  cadastrada nada é inventado; rótulo e botão falam do mesmo checkpoint e a
  confirmação continua avançando; prévia e etapa ativa mostram o mesmo
  texto.
- **`navigation_session_controller_test.dart` (+1)** — um cálculo obsoleto
  não publica o texto de instrução antigo.

### Verificação por mutação

Cada regra foi conferida revertendo a implementação e confirmando que os
testes acusam:

- orientar pelo **último** cruzamento em vez do primeiro → **4 testes
  falham**;
- procurar o limite **sem descartar o nó de onde se veio** → **6 testes
  falham**;
- nomear o cruzamento pelo **rótulo** do nó → **11 testes falham**;
- a tela **recriar** o checkpoint para exibir → a suíte não passa: a
  confirmação vira no-op e o teste que anda até a chegada nunca termina, o
  que é o sintoma esperado de `identical` deixando de valer.

### Problemas encontrados e como foram resolvidos

**A primeira redação perdeu o verbo de progressão.** A versão inicial saía
como "Vire à esquerda na Avenida I. Praça de Alimentação fica depois da Rua
15." — dizia onde o destino estava, mas não mandava caminhar até ele, e
quebrava o contrato de a instrução final conter "até". Também produzia "O o
destino fica" quando não havia nome de apresentação. Resolvido mantendo o
"siga até $destino" e anexando as referências como oração relativa.

**Um teste âncora do eixo Y comparava a frase inteira.** O teste protege a
ausência de curva/instrução extra ao seguir reto pela Avenida J; a
expectativa por igualdade literal quebrou com a frase nova. Atualizado para
a frase atual **e** reforçado com as asserções que expressam a intenção real
(nenhum verbo de manobra no texto).

**`GraphEdge` exige peso positivo.** A fixture de geometria degenerada usava
peso 0; o degenerado ali é a coordenada, não o custo. Trocado por 0,001.

### Limitações

**Divergências cadastrais de `rotulo_app` (questão separada).** Pelo menos
dois pontos de aproximação têm rótulo incompatível com a geometria —
`P|PA0208` e `P|PA0001`. A implementação não depende deles, mas o rótulo
continua visível em telas que o exibem como nome de referência. Corrigir os
CSVs é decisão de cadastro e **não foi feita aqui**: exigiria revisão da
planta, não inferência.

**Sem validação física.** As frases foram verificadas contra a estrutura da
base, não caminhando pelo pavilhão. Se a sinalização real da feira nomear
ruas e avenidas de forma diferente da planta, a referência fica correta no
grafo e inútil no local.

**Sem lado do estande e sem entrada.** Continua fora do que a base sustenta.

**A referência-limite depende de o destino ter exatamente um vizinho além
dele na via.** Em nós com topologia mais rica o texto simplesmente omite o
limite — correto, porém menos informativo.

### Pendências / próximos passos

- Validar as novas frases no aparelho, na mesma rota do teste físico.
- Fase 4.7: planta 2D com o `RoutePlan` desenhado, onde as mesmas
  referências podem virar marcações visuais.
- Revisão cadastral dos `rotulo_app` divergentes, fora desta tarefa.

---

## [Fase 4.6A.1 — orientação, pós-review] Evidência geométrica para relações espaciais — 2026-09-19

A revisão independente do Codex retornou **NÃO APROVADO** com dois findings
funcionais nas instruções enriquecidas. Ambos têm a mesma raiz: a
implementação tratava **ordem no caminho** e **relação espacial** como se
fossem a mesma coisa. Não são.

### Finding 1 (alta) — "depois de" em coordenadas coincidentes

**O problema.** O Água e Café (`I|POI003`) ocupa exatamente a coordenada
`(1636, 930)` do cruzamento `X|Rua 11|Avenida K`. Chegando pela Rua 11, o
cruzamento era identificado como `lastCrossingBeforeEnd` — corretamente, ele
*antecede* o destino no caminho — e a frase afirmava "depois da Avenida K".
Falso: o visitante não ultrapassa cruzamento nenhum, ele chega **no**
cruzamento.

O teste que existia era cúmplice do erro: montava justamente uma fixture com
coordenadas coincidentes e **exigia** a expressão errada.

**Quantos casos.** Não é exceção isolada. Varrendo as 1.831 adjacências
entre um destino (aproximação/POI/banheiro) e um cruzamento da mesma via, a
base tem **27 arestas com separação exatamente 0**, correspondendo a **17
pares de nós distintos** — POIs e banheiros sentados sobre cruzamentos
(`I|POI003`, `I|POI004`, `W|WC015`, `W|WC023`…).

### Finding 2 (média) — o vizinho que sobrou não está necessariamente adiante

**O problema.** O limite posterior era escolhido assim: vizinhos do destino
na mesma via, descarta-se aquele de onde se veio, e aceita-se o único que
restar. Sobrar não é prova de estar à frente. Com `I` em `(0,0)`, destino em
`(10,0)` e `H` em `(5,0)`, chegando de `I`, a regra antiga produzia "antes
da Avenida H" — e `H` está **atrás** do destino.

### Correção: uma camada de evidência geométrica

Novo `lib/domain/instructions/spatial_evidence.dart`, com
`classifySpatialRelation` devolvendo quatro respostas distintas —
`behindDestination`, `aheadOfDestination`, `coincident` e `undetermined`.

**Regra de coincidência.** Referência e destino separados por até
`kCoincidentPositionTolerance` = **1,0 unidade de planta** são o mesmo
ponto. O limiar não é palpite: as duas populações da base não têm zona
cinzenta — separação 0 nos 17 pares coincidentes, e **nenhuma separação real
abaixo de 17,5** entre as demais. 1,0 fica duas ordens de grandeza abaixo da
menor separação legítima e muito acima do ruído de ponto flutuante da
transformação de eixo. Não é distância física e não vira metro.

**Regra do limite posterior.** Um candidato só é aceito com **cinco**
condições simultâneas: mesma via de aproximação; identidade estrutural de
cruzamento (`rua` e `avenida` cadastradas); não ser nó já percorrido no
trecho; progressão no sentido de chegada com separação mensurável; e
**compatibilidade direcional** — o desvio angular entre o vetor de
aproximação e o vetor destino→candidato precisa caber em **15°**, a mesma
tolerância que a Fase 3 já usa para separar "seguir reto" de "virar"
(`TurnGeometryConstants.turnSineThreshold`). Reusar a constante existente
evita inventar um segundo critério angular no projeto.

A condição angular é o que impede tratar qualquer produto escalar positivo
como prova de corredor contínuo: num T, o vizinho lateral tem projeção
positiva e mesmo assim não está adiante no corredor por onde se caminha.

**Predecessor utilizável (`approachFrom`).** `nodeBeforeEnd` continua sendo a
identidade estrutural da chegada — é ele que precisa ser descartado na busca
por vizinhos. Mas ele nem sempre dá vetor: nos 17 casos coincidentes,
`endNode - nodeBeforeEnd` é o vetor nulo. `RouteSegmentGuidance` ganhou
`approachFrom`, o nó mais próximo do fim que está espacialmente separado
dele, achado recuando **dentro do trecho**. É leitura de `plan.path` na
ordem que o roteador entregou: não reconstrói rota, não toca na identidade
das arestas e não atravessa mudança de via (o vetor do corredor anterior
teria outra direção). Sem nó utilizável no trecho, `approachFrom` é `null` e
nenhuma direção é afirmada.

**Política de omissão.** Quando a evidência não sustenta a relação, o texto
**cala**. Zero ou mais de um candidato aprovado, desvio angular relevante,
coincidência entre candidato e destino, vetor de aproximação degenerado,
ausência de grafo — em todos, a frase perde a oração relativa e fica na
redação simples da Fase 3. Mais curta, nunca mentirosa.

### Comportamento efetivo

```
Rua 11 × Avenida H -> Água e Café
  Siga pela Rua 11 em direção à Avenida I até Água e Café,
  no cruzamento com a Avenida K.

5L TREVISAN (Avenida L) -> AD VELAS
  1. Siga pela Avenida L em direção à Rua 8 e continue até o cruzamento
     com a Rua 9.
  2. Vire à esquerda na Rua 9 em direção à Avenida K e siga até AD VELAS,
     que fica depois da Avenida I e antes da Avenida H.

Rua 9 × Avenida G -> AD VELAS (sentido oposto)
  Siga pela Rua 9 até AD VELAS, que fica depois da Avenida H e antes da
  Avenida I.
```

O caso do teste físico ficou intacto nos dois sentidos, e o Água e Café
deixou de afirmar ultrapassagem que não existe.

### Contratos preservados

`MulticriteriaRouter`, `Dmin` global + 2%, `RoutePlan` e suas arestas
exatas, `plan.destinationNodeId`, pesos relativos, `SpatialCoordinateTransform`,
sensores/M5, política de POIs, CSVs e schema do banco: **intocados**.
`CrossingReference`, `RouteSegmentGuidance`, referências de sentido e de
decisão, instruções compartilhadas entre prévia e checkpoints, custo zero e
o fallback de texto simples: preservados.

**Checkpoints:** N ↔ N+1, identidade por `identical`, confirmação manual,
retrocesso, chegada e proteção contra toque duplo continuam iguais. Nenhum
checkpoint intermediário foi acrescentado — referências continuam sendo
texto, não pontos de confirmação.

A deduplicação de arestas paralelas na **busca por vizinhos** foi mantida e
não colapsa as arestas do `RoutePlan`: o Água e Café é ligado ao seu
cruzamento por duas arestas paralelas, com vias diferentes, e o teste real
cobre isso.

### Como testar

```
flutter test test/domain/instructions/route_guidance_real_base_test.dart
flutter test test/domain/instructions/route_guidance_test.dart
flutter test
flutter analyze
```

### Resultados dos testes

**533 passando** (519 antes; +14, dos quais 2 são testes anteriores
corrigidos). `flutter analyze`: "No issues found!". `git diff --check`: sem
problemas de espaço em branco.

Corrigidos:

- o teste degenerado que exigia "depois da Avenida K" passou a exigir
  exatamente o oposto, mais a formulação "no cruzamento com a Avenida K";
- o teste de "dois candidatos" usava um T, cuja perna lateral agora é
  reprovada pela regra angular; virou dois testes — um de vizinho lateral
  rejeitado e outro com dois candidatos genuinamente alinhados à frente.

Acrescentados — base real: coincidência e arestas paralelas do Água e Café
conferidas na base; chegada pela Rua 11 nunca diz "depois da Avenida K"; o
cruzamento coincidente também não vira limite; a guidance identifica a
precedência topológica mas a relação continua sendo coincidência; o recuo do
`approachFrom` encontra `X|Rua 11|Avenida J` em vez do cruzamento
coincidente; e uma varredura confirma que **todos os 17** destinos
coincidentes da base ficam livres de "depois"/"antes" do cruzamento em que
estão.

Acrescentados — fixtures: vizinho atrás do destino (o cenário exato do
finding), vizinho lateral em T, vizinho coincidente com o destino, dois
candidatos realmente adiante, aproximação degenerada sem direção inventada,
e cinco testes diretos de `classifySpatialRelation` (coincidência vence sem
vetor; atrás/à frente dependem do sentido; 45° e 90° são indeterminados;
~5,7° continua sendo o mesmo corredor; sem vetor utilizável nada é
afirmado).

### Verificação por mutação

- remover a detecção de coincidência → **4 testes falham**, entre eles a
  regressão real do Água e Café e a varredura dos 17 pares;
- aceitar o vizinho que sobrou sem prova de progressão → **4 testes
  falham** (atrás, lateral, coincidente e aproximação degenerada);
- usar o predecessor imediato como `approachFrom`, sem recuo → **2 testes
  falham**, um deles na base real.

### Limitações remanescentes

**A coincidência é de cadastro, não de realidade física.** Dizer "no
cruzamento com a Avenida K" é o mais honesto que os dados permitem, mas na
feira o Água e Café ocupa área, não um ponto. Se o estande ficar visivelmente
deslocado do cruzamento, a frase fica correta no grafo e imprecisa no local.

**A tolerância de 1,0 unidade depende desta edição da base.** O vão entre 0
e 17,5 é característica dos dados atuais. Uma regeneração que introduza
separações de fração de unidade exigiria revisitar o limiar — ele está
isolado numa constante documentada justamente por isso.

**O critério angular de 15° é conservador por escolha.** Corredores reais
com curvatura suave podem ter o limite posterior omitido. Preferiu-se perder
informação a afirmar continuidade que a geometria não mostra.

**O limite posterior continua exigindo exatamente um candidato aprovado.**
Topologias mais ricas omitem o limite.

**As divergências de `rotulo_app`** (`P|PA0208`, `P|PA0001`) seguem como
questão cadastral aberta, sem correção especulativa.

> **Atualização posterior (2026-09-28).** Não é questão cadastral: é erro de
> coordenada/trecho gerado pelo `grafo.py` original (casos M2). Ver a nota
> na entrada "[Fase 4.6A.1 — orientação]" e as entradas da Etapa A abaixo.

### Pendências / próximos passos

- Validar no aparelho as duas rotas: 5L TREVISAN → AD VELAS e qualquer rota
  até o Água e Café.
- Fase 4.7: planta 2D com o `RoutePlan` desenhado.
- Revisão cadastral dos rótulos divergentes, fora desta tarefa.

## [Base espacial] Correção isolada do acesso da GS INTERNACIONAL pela Rua 8 (PA0302) — 2026-09-28

### O que foi implementado
- `assets/base_espacial/nos.csv`: `P|PA0302` passou de (1117,0; 1665) para
  (1030,0; 1665) — a mesma coordenada de `X|Rua 8|Avenida G`. Nenhum outro
  campo mudou (rua, lado, rótulo, expositor, tipo).
- `assets/base_espacial/arestas.csv`: `E0895` (PA0302 ↔ Rua 8 × Av G, via
  Rua 8) peso 87,0 → 1; `E0896` reaproveitada: deixou de ligar à
  Rua 8 × Av H e passou a ligar PA0302 ↔ Rua 8 × Av G, via Avenida G, peso 1.
- `docs/base_espacial/ExpoGo_Grafo.xlsx`: as mesmas três células de dado
  espelhadas (edição pontual do XML das planilhas; o resto do arquivo
  intacto).
- Teste novo: `test/domain/instructions/gs_internacional_rua8_real_base_test.dart`.

### Decisões técnicas e por quê
- **Problema físico confirmado.** No aparelho, pela Rua 8 a rota parava no
  quarteirão Av G–Av H, em frente à TUUT, com o texto "…que fica antes da
  Avenida G". O PA0302 estava no trecho errado — mesmo mecanismo do gerador
  visto na auditoria (âncora sem trecho do lado certo → ponto posto no trecho
  oposto). Roteador e texto estavam corretos para o dado que receberam.
- **Validação humana.** O acesso fica no fim da Rua 8, no encontro com a
  Avenida G, com a GS de frente para quem chega, do outro lado da avenida.
- **Representação (opção C).** O ponto fica sobre o cruzamento, com uma
  aresta de peso 1 por via do cruzamento (Rua 8 e Avenida G) — o padrão já
  usado pelos POIs em cruzamento (`I|POI003`, Água e Café). Chegar por
  qualquer das duas vias já é chegar: nenhuma mudança de via artificial e
  nenhuma continuação falsa da Rua 8. Rejeitadas: uma aresta só com via
  "Rua 8" (cria "Continue pela Rua 8" quando se chega pela Av G) e conector
  sem via (reservado às arestas de portão, contrato travado em teste).
- **Peso 1** é o piso positivo já usado nas 40 arestas de nós coincidentes
  com cruzamentos; não é distância nem metro.
- **Exceção registrada:** o PA0302 é o primeiro ponto de aproximação com uma
  aresta numa via diferente da sua via cadastral (Rua 8); a própria VALIDADA
  associa o ponto ao cruzamento Rua 8 × Avenida G.
- `Lado do Stand` não foi alterado; a antiga hipótese Sul → Norte segue
  refutada (partia de premissa espacial errada e o campo não é lido pelo
  roteador nem pelo texto).

### Como testar
`flutter test test/domain/instructions/gs_internacional_rua8_real_base_test.dart`
e a suíte completa (`flutter test`, `flutter analyze`).

### Resultados dos testes
O SDK Flutter/Dart não estava disponível na máquina no momento da correção
(o caminho registrado no projeto não existe mais). Os testes Dart foram
escritos mas **ainda não executados**. Verificação feita por ports Python do
roteador e do renderer (já validados contra saídas reais do Dart):
Rua 8 × Av I → PA0302, 0 mudanças, "Siga pela Rua 8 em direção à Avenida H
até GS INTERNACIONAL, no cruzamento com a Avenida G."; Rua 9 × Av G →
PA0302, 0 mudanças, "Siga pela Avenida G até GS INTERNACIONAL, no cruzamento
com a Rua 8."; Rua 7 × Av F → PA0301; Rua 7 × Av G e Rua 7 × Av H → PA0300.
Comparando todas as 62.496 rotas (168 origens × 372 expositores) antes e
depois, só mudaram 134 rotas, todas com destino GS; o PA0302 não aparece
como nó intermediário em nenhuma. Contagens mantidas: 1.099 nós, 2.127
arestas, 1.763 ACESSO, 2.124 com via, 3 sem via (portões).

**Atualização posterior (mesma data, depois da reinstalação do SDK).** Com o
Flutter 3.47.5 / Dart 3.13.4, o teste específico passou (11/11). A primeira
execução da suíte completa teve 1 falha: `multicriteria_router_real_base_test`
esperava 15 pares de arestas paralelas e encontrou 16 — o par novo é
justamente PA0302 ↔ X|Rua 8|Avenida G. Com autorização, a expectativa foi
atualizada (15 → 16 pares, 30 → 32 arestas) com comentário explicando o par.
Depois disso: `flutter test` 544/544 e `flutter analyze` sem issues. A versão
foi instalada no aparelho, e a correção foi validada fisicamente no app pelo
responsável do projeto.

### Problemas encontrados e como foram resolvidos
Nenhum durante a edição. O `ExpoGo_Grafo.xlsx` já divergia dos CSVs em
registros não relacionados (defasagem conhecida da auditoria); essa
divergência não foi tocada.

### Pendências / próximos passos
- Executar os testes novos e a suíte completa com o SDK Dart real.
- Validar no aparelho a chegada à GS pela Rua 8 e pela Avenida G.
- Os demais casos da auditoria seguem fora do escopo.

## [Base espacial — Etapa A] Ferramenta determinística de auditoria dos pontos de aproximação — 2026-09-28

### O que foi implementado
- `tool/approach_audit/` (Python 3 + openpyxl, fora do runtime Flutter):
  `sources.py` (leitura), `rule.py` (regra estrutural), `audit.py` (diff e
  CLI), `validacoes_humanas.json`, `test_approach_audit.py`, `README.md`.
- Modo único: **dry-run**. Não existe modo de escrita na base.

### Decisões técnicas e por quê
- **Causa-raiz.** O código original do `grafo.py` foi recuperado da conversa
  que gerou a base: quando a âncora do ponto coincidia com um cruzamento
  (`a == b`), o desempate escolhia sempre o trecho de coordenada menor
  (oeste nas ruas, norte nas avenidas), sem consultar o lado do estande. A
  reprodução desse algoritmo sobre a VALIDADA gera as 885 coordenadas atuais.
  Duas classes de erro: **M1** (a via termina na âncora do lado do estande —
  caso da GS) e **M2** (o trecho certo existe, mas o ponto foi para o vizinho).
- **Sem raciocínio circular.** A regra decide o trecho só com dados anteriores
  às coordenadas: colunas Rua/Avenida/Quarteirão do ponto, Lado dos pontos
  **irmãos**, ORDEM_QUARTEIRAO, cruzamentos, arestas CORREDOR e BARREIRAS.
  Coordenada, arestas ACESSO e pesos atuais dos pontos são lidos só para o
  diff. O Lado do próprio ponto não decide nada.
- **T real só com validação humana.** Os dados provam "fim de via no lado do
  estande", mas não distinguem T de corredor curto; a promoção a
  `M1_T_REAL_CONFIRMADO` depende de `validacoes_humanas.json`, fora da regra.
- **Posição dentro do trecho (`pos_fileira` / 0,5) fora do escopo.**

### Como testar
`python -m unittest discover -s tool/approach_audit -p "test_*.py"` e
`python tool/approach_audit/audit.py` (resumo por classe).

### Resultados dos testes
Classificação dos 885: COERENTE 570, COERENTE_CRUZAMENTO 1 (GS),
M1_T_REAL_CONFIRMADO 7, M1_CORREDOR_CURTO 20, M1_INDETERMINADO 15,
M1_BARREIRA 2, M2_ALTA_CONFIANCA 244, M2_VALIDAR 10, AMBIGUO 7, BARREIRA 8,
TRECHO_MULTISEGMENTO 1 — mesmos conjuntos, por ID, da investigação anterior.
Gabaritos: 11/11 M2 (3UD PLASTIC e 10 casos conferidos pelo responsável na
planta, 10 de 10 corretos) e 7/7 M1. Ferramenta 21/21; `flutter test`
544/544; `flutter analyze` sem issues; base oficial com hash inalterado.

### Problemas encontrados e como foram resolvidos
- Quarteirão com uma via só de um lado era lido como borda oeste: corrigido
  (uma via só não informa lado).
- A aba BARREIRAS tem dois formatos (trecho de rua e faixa entre ruas); a
  primeira versão os confundia e marcava PA0064 como barreira. Corrigido.
- PA0299 (GP INOX) foi pedido como controle coerente, mas é M1 (corredor
  curto). Tirado da lista de coerentes e testado à parte: nunca é movido.

### Pendências / próximos passos
Primeira revisão do Codex: **não aprovado** — três achados, tratados na A.1.

## [Base espacial — Etapa A.1] Correções da ferramenta após revisão do Codex — 2026-09-28

### O que foi implementado
- `--output`: nova `resolve_output` valida a localização canônica **antes**
  de abrir o arquivo (`realpath` estrito do pai e do próprio arquivo,
  comparação por identidade com os arquivos oficiais, contenção no projeto);
  falha fechado em qualquer dúvida. Resolve aliases 8.3 do Windows.
- Perpendiculares: todas as referências são validadas; duplicata vira
  `TRECHO_DIVERGENTE`; ordem pela topologia da via; mais de um trecho vira
  `TRECHO_MULTISEGMENTO`.
- Continuidade: TRECHO, BLOCO e LADO exigem aresta CORREDOR entre os
  cruzamentos; sem corredor, `BARREIRA` se uma barreira cadastrada cobre o
  trecho inteiro, senão `TRECHO_DIVERGENTE`.

### Decisões técnicas e por quê
Correções cirúrgicas; arquitetura preservada. A classificação dos 885 não
mudou (nenhum ponto real tinha 3+ perpendiculares ou duplicata; os 8 casos de
barreira são todos explicados por barreira cadastrada).

### Como testar
Mesmos comandos da Etapa A.

### Resultados dos testes
Ferramenta 37/37 (16 testes novos, incluindo alias 8.3 real);
`flutter test` 544/544; `flutter analyze` sem issues; hashes da base
inalterados. Segunda revisão do Codex: **aprovado**.

### Problemas encontrados e como foram resolvidos
Nenhum além dos três achados. Teste com junction real não foi feito por
risco de apagar arquivos do projeto; ela é resolvida pelo mesmo `realpath`.

### Pendências / próximos passos
Etapa B autorizada: aplicar somente os 7 M1 T reais confirmados.

## [Base espacial — Etapa B] Aplicação dos 7 M1 com T real confirmado — 2026-09-28

### O que foi implementado
- `nos.csv`, `arestas.csv` e `ExpoGo_Grafo.xlsx`: PA0725 (CORTBRÁS, Rua 13 ×
  Av G), PA0726 (CORTBRÁS, Rua 12 × Av G), PA0244 (BY FABIO DIAS, Rua 10 ×
  Av G), PA0381 (ROZAC, Av L × Rua 16), PA0538 (GP6, Av O × Rua 16), PA0206
  (ZEIN, Av Q × Rua 4) e PA0779 (INTERPONTE, Av R × Rua 4) passam para a
  coordenada exata do cruzamento, como nós próprios, com duas arestas ACESSO
  de peso 1 (uma por via do cruzamento).
- 14 IDs de aresta reaproveitados; nenhum criado, nenhum removido. XLSX com
  as mesmas 7 + 14 linhas espelhadas.
- `validacoes_humanas.json`: os 7 passam para "já aplicado" (texto da
  validação preservado).
- Teste novo `m1_t_real_real_base_test.dart` (28 testes).

### Decisões técnicas e por quê
Mesmo padrão da GS: igualdade geométrica sem fusão lógica; chegar por
qualquer via do cruzamento já é chegar. Aplicação feita por script avulso
fora do repositório, depois de um pré-diff validado (exatamente 7 pontos,
todos confirmados, cruzamento esperado). GS preservada. **Os 244 M2 não foram
aplicados e o `pos_fileira` não foi alterado.**

### Como testar
`flutter test test/domain/instructions/m1_t_real_real_base_test.dart`, a
suíte completa, `flutter analyze` e os testes da ferramenta.

### Resultados dos testes
28/28 específicos; `flutter test` 572/572; `flutter analyze` sem issues;
ferramenta 37/37. Invariantes mantidas: 1.099 nós, 2.127 arestas, 885
pontos, 165 cruzamentos, 1.763 ACESSO. Pares paralelos 16 → 23 (32 → 46
arestas); pesos decimais 1021 → 1017 (quatro arestas de 169,5 viraram 1).
Todas as chegadas geram "… no cruzamento com a …", sem mudança de via
artificial; nenhum dos pontos vira atalho. A ferramenta passa a mostrar os
7 como COERENTE_CRUZAMENTO.

### Problemas encontrados e como foram resolvidos
- O teste de pesos decimais não estava previsto no pré-diff; a suíte
  completa apontou, a causa foi conferida e a expectativa atualizada.
- Um destino do teste de atalho (`X|Rua 5|Avenida R`) não existia; trocado por
  um cruzamento existente, com verificação de existência.

### Pendências / próximos passos
Revisão do Codex: **aprovado com ressalvas** (uma ressalva de cobertura).

## [Base espacial — Etapa B.1] Ressalva de cobertura da Etapa B — 2026-09-29

### O que foi implementado
`m1_t_real_real_base_test.dart`: assertion explícita `plan.viaChanges == 0`
nos 17 cenários de chegada representativa, com mensagem que identifica
expositor, origem, ponto e sequência de vias.

### Decisões técnicas e por quê
Nenhuma correção espacial era necessária; só proteger a propriedade contra
regressão.

### Como testar
`flutter test test/domain/instructions/m1_t_real_real_base_test.dart`.

### Resultados dos testes
28/28 específicos; `flutter test` 572/572; `flutter analyze` sem issues.
Ressalva do Codex resolvida.

### Pendências / próximos passos
- Etapa C (244 M2 de alta confiança): **não iniciada**.
- M1 com corredor curto, indeterminados, M2 a validar, ambíguos e barreiras
  seguem para decisão humana.
- `pos_fileira` / posição dentro do trecho: fora do escopo até a fase do mapa.

## [Base espacial — Etapa C] Lotes padrão M2 encerrados (L0 a L3) — 2026-09-30

### O que foi implementado
- `tool/approach_audit/apply_m2.py` e `lotes_m2.json`: aplicador auditado dos
  M2 de alta confiança, com manifesto por lote, dry-run por padrão, conferência
  de antes/depois de cada ponto e escrita transacional com recuperação.
- Quatro lotes aplicados em `nos.csv`, `arestas.csv` e `ExpoGo_Grafo.xlsx`, um
  commit por lote: L0_CANARIO (11 pontos com gabarito humano), L1_RUAS (98),
  L2_AVENIDAS_C_M (85) e L3_AVENIDAS_N_R (46). **Total: 240 casos padrão
  tratados.**
- Em cada ponto muda só a coordenada do eixo da via (x em Rua, y em Avenida) e
  as duas arestas ACESSO (peso e, em uma delas, o cruzamento de destino).
  Nenhum nó ou aresta criado ou removido.
- Testes: fixture PRE-L0 (`pre_l0_fixture.py`) para os testes da ferramenta e
  a classe `EstadoOficialVigente`, único ponto que muda a cada lote.

### Decisões técnicas e por quê
Aplicação em lotes pequenos, cada um validado e revisado antes do seguinte. O
L2 só foi aplicado depois da confirmação humana de PA0208 (5L TREVISAN, Avenida
L entre Rua 7 e Rua 5) e PA0006 (AD VELAS, Avenida I entre Rua 9 e Rua 8). Os
quatro retidos — **PA0029, PA0309, PA0391 e PA0790** — ficaram fora de todos os
lotes e **não foram corrigidos automaticamente**. `pos_fileira` não foi
alterado.

### Como testar
`python -B -m unittest discover -s tool/approach_audit -p "test_*.py" -v`,
`flutter test` e `flutter analyze`. Estado dos lotes:
`python -B tool/approach_audit/apply_m2.py --estado`.

### Resultados dos testes
Python 219/219 (0 falhas, 0 erros, 0 pulados); `flutter test` 572/572;
`flutter analyze` sem issues. Auditoria final: COERENTE 810,
M2_ALTA_CONFIANCA 4, COERENTE_CRUZAMENTO 8, MOVE_SEGMENT_CANDIDATE 4; os quatro
restantes são exatamente os retidos. Invariantes mantidas: 1.099 nós, 2.127
arestas, 885 aproximações, 165 cruzamentos. As 2.017 divergências históricas
CSV × XLSX continuam idênticas. Reaplicar um lote já aplicado é recusado sem
escrita. Hashes pós-L3:
- `nos.csv` 8fe5da2284fde3ee09eeeae68f5de6e5252e22fd7f3579b98079f613c7951135
- `arestas.csv` 10096e7c746a22fd983cd82d7675641a585795c1e65798fd8a27ef6588f22739
- `ExpoGo_Grafo.xlsx` ccf696fdd4f7ffb41db051d179ab736325000fd9dbed56be431105894d36e3f2

### Problemas encontrados e como foram resolvidos
- A fixture PRE-L0 dava hash diferente conforme o fim de linha do checkout;
  resolvido materializando com `core.autocrlf=true`.
- O XLSX recompactado varia com o zlib; a comparação passou a ser estrutural
  (conteúdo descompactado), não byte a byte.
- Expectativas que dependiam da geometria antiga foram atualizadas uma a uma,
  com o motivo registrado (rota 5L TREVISAN → AD VELAS no L2; contagem de pesos
  decimais 1015 → 991 → 995 no L2 e no L3).

### Pendências / próximos passos
- **Lotes padrão M2 encerrados.** Os quatro retidos (PA0029, PA0309, PA0391,
  PA0790) seguem para análise excepcional separada.
- Dívida técnica registrada, não bloqueante: achado LOW sobre `GIT_CONFIG_COUNT`.

## [M3.0 / M3.1] Mapa no MVP e fundação do mapa visual (M3.1 concluído) — 2026-09-30

### O que foi implementado
- **M3.0 (commit `eaeb748`):** o `CLAUDE.md` passou a tratar Mapa e
  Câmera/HUD como dois modos de acompanhamento da mesma navegação, ambos no
  MVP (§0.2, §11.1), com o roteiro M2–M7 (§23.2).
- **M3.1 (concluído):** planta da ABCasa integrada localmente ao modo mapa.
  - `lib/domain/map/map_frame.dart`: `MapFrame` (referencial da planta,
    2918 × 3040) projeta nós do grafo para o pixel da planta pela
    `SpatialCoordinateTransform` existente; `MapPoint` e `MapSegment` sem
    dependência de Flutter.
  - `lib/domain/map/map_diagnostics.dart`: cruzamentos e corredores do grafo
    real, projetados, para a camada de validação.
  - `NavigationSessionController.spatialTransform`: getter só de leitura,
    reconstruído do `maxImageY` persistido na importação.
  - `lib/features/map/`: `ExpoMapView` (planta + `InteractiveViewer` +
    camadas), `MapControls` (aproximar, afastar, enquadrar) e
    `ExploreMapScreen` ("Mapa da feira", com "Pontos de validação").
  - Home: card "Explorar a feira".

### Decisões técnicas e por quê
- **Planta como asset local, fora do git:** não há autorização para
  redistribuí-la. `assets/map/` é rastreada só com um `README.md` e está
  declarada no `pubspec.yaml`; a imagem (`planta_abcasa_2026.png`) é copiada
  localmente e ignorada pelo `.gitignore`. Sem ela o app compila e o mapa
  mostra o traçado dos corredores com um aviso de diagnóstico, nunca uma
  planta falsa.
- `maxImageY` (2820, eixo de reflexão) e a altura da planta (3040) são
  números diferentes; o mapa só desfaz a reflexão da importação.
- Sem dependência nova: `InteractiveViewer`, `Image` e `CustomPainter`.

### Como testar
`flutter test`, `flutter analyze` e
`python -B -m unittest discover -s tool/approach_audit -p "test_*.py"`.

### Resultados dos testes
`flutter test` 589/589 (572 anteriores + 17 novos); `flutter analyze` sem
issues; Python 219/219. Os 1.099 nós projetados voltam exatamente ao x/y do
CSV e cabem na planta; a camada de validação tem exatamente os 165
cruzamentos. Base espacial e os 4 retidos inalterados.

Após a revisão independente: `flutter test` 596/596 (7 testes novos de
mapa, com gestos reais de pinça, imagem realmente decodificada e asset
ausente), `flutter analyze` sem issues, Python 219/219.

**Validação física inicial aprovada** (2409BRN2CA, Android 16): a planta real
abriu; zoom, pan e controles funcionaram; os 165 pontos acompanharam a malha
da planta, sem erro global de escala, espelhamento ou deslocamento.

### Problemas encontrados e como foram resolvidos
- O teste da Home listava "Explorar a feira" como funcionalidade que não
  podia aparecer; a ação passou a existir de verdade, então saiu da lista e
  ganhou teste próprio.
- A revisão independente (Codex) apontou dois achados MEDIUM, os dois
  reproduzidos por teste antes da correção e corrigidos:
  - a matriz de enquadramento/zoom escalava x e y mas deixava z em 1; o
    `InteractiveViewer` mede a escala por `getMaxScaleOnAxis()` (x, y, z) e
    lia 1 com a planta enquadrada, então a pinça escapava dos limites
    (chegou a 0,03 com mínimo de 0,18). Agora z acompanha a escala;
  - o listener auxiliar que detecta falha da planta recebia um clone da
    imagem e não o descartava (um handle a mais por tela aberta). Agora
    descarta.
- `CLAUDE.md` §7.4 dizia que os CSVs eram os únicos assets declarados;
  corrigido para incluir `assets/map/`, sem tornar a planta versionável.

O fallback com `AssetImage` apontando para arquivo inexistente (clone
limpo) foi testado: aviso de diagnóstico, traçado de corredores e controles
funcionando, sem exceção. Revisão técnica final independente: "APROVADO —
M3.1 PODE SER CHECKPOINTADO".

### Pendências / próximos passos
- **M3.1 concluído:** planta local (fora do git) ou traçado de corredores,
  referencial 2918 × 3040, zoom/pan/reenquadramento e camada de diagnóstico
  dos 165 cruzamentos.
- O mapa ainda **não desenha rota nem acompanha navegação**: isso começa no
  M3.2, ainda não iniciado.

## [M3.2] Rota visual sobre a planta (aguardando validação física) — 2026-09-30

### O que foi implementado
- `lib/domain/map/route_map_geometry.dart`: `RouteMapGeometry` projeta o
  `RoutePlan` já calculado na planta — um ponto por nó de `plan.path`, na
  ordem do plano — com origem, destino e `MapBounds` da rota. Só desenho:
  não roteia, não simplifica, não altera o plano.
- `ExpoMapView`: overlay de rota (`RouteOverlayPainter`: linha azul com
  contorno, anel na origem, pino navy no destino, espessura constante na
  tela) e enquadramento por área (`fitBoundsTransform`).
- `RecommendedRouteScreen`: a rota recomendada agora é uma pré-visualização
  no mapa — origem/destino compactos no topo, mapa em destaque enquadrado
  na rota, e embaixo etapas, mudanças de via, instruções e "Iniciar
  navegação". A navegação por etapas não mudou.

### Decisões técnicas e por quê
- O mapa recebe geometria pronta; quem projeta é a tela, uma vez por rota.
- O enquadramento tem folga mínima, então rota reta ou de um ponto só não
  divide por zero; a escala fica entre a planta inteira e o zoom máximo.
- Sem planta no build, a rota aparece sobre o traçado dos corredores.
- A camada de diagnóstico (165 cruzamentos) fica só em "Explorar a feira".

### Como testar
`flutter test`, `flutter analyze` e
`python -B -m unittest discover -s tool/approach_audit -p "test_*.py"`.

### Resultados dos testes
`flutter test` 618/618 (596 + 22 novos: geometria sobre rotas reais da base
e a tela com mapa), `flutter analyze` sem issues, Python 219/219. Base
espacial e os 4 retidos inalterados.

### Problemas encontrados e como foram resolvidos
Com o tema real do app os botões têm largura infinita; lado a lado numa
linha, quebravam o layout, e em tela estreita com fonte ampliada o painel
estourava. Botões empilhados e texto do resumo com quebra de linha; um
teste de tela pequena cobre o caso.

### Pendências / próximos passos
**Validação física pendente** (3UD PLASTIC → 5L TREVISAN e uma rota em
outra região). O M3.2 só é concluído depois disso. M3.3 não iniciado.

## [M3.2.1] Redação das instruções de rota (M3.2 ainda aguardando validação física) — 2026-09-30

### O que foi implementado
- `RouteInstructionRenderer`: "para onde ir" e "onde parar" viraram frases
  separadas ("Siga pela Avenida L em direção à Rua 7. Continue até o
  cruzamento com a Rua 8."), e a localização do destino também ("... e siga
  até AD VELAS. Fica antes da Rua 9.").
- "Em direção a" passou a exigir evidência geométrica de que a referência
  está **à frente** de quem sai: `classifyAlongHeading` (em
  `spatial_evidence.dart`) reaproveita `classifySpatialRelation` com o
  sentido de saída. Referência coincidente com a origem é pulada; atrás,
  lateral ou fora de 15° cancela a referência.
- `RouteSegmentGuidance.firstStep` (preenchido pelo gerador): o primeiro nó
  do trecho, que dá o sentido de saída. Campo aditivo, só leitura.

### Decisões técnicas e por quê
- Mesmas referências e mesmas regras de limite; só a forma do texto mudou.
  Direita/esquerda continuam vindo só do gerador (curva acima de 15°;
  geometria degenerada vira "Continue pela ...", nunca uma curva).
- Numa varredura de 1.165 rotas reais (3.237 instruções), a regra
  geométrica concordou com a anterior em todos os casos: ela protege os
  casos atípicos (origem em cima de cruzamento, referência atrás ou
  lateral), que ganharam testes sintéticos.
- Uma única fonte de texto: a prévia da rota e a navegação por etapas leem
  as mesmas frases.

### Como testar
`flutter test test/domain/instructions`, `flutter test`, `flutter analyze`.

### Resultados dos testes
`flutter test` 639/639 (618 + 21 novos), `flutter analyze` sem issues,
Python 219/219. Nenhuma rota, instrução ou checkpoint mudou: caminho,
sequência de vias, tipos de instrução e checkpoints das rotas reais
conferidos contra o estado anterior.

### Problemas encontrados e como foram resolvidos
Um teste comparava a frase exata antiga ("..., que fica depois da Rua 15");
atualizado para a nova forma, com a mesma referência e relação.

### Pendências / próximos passos
Validação física do M3.2 com as novas frases. M3.3 não iniciado.

## [M3.2.2] Chegada ao expositor: acesso no corredor e lado do stand (M3.2 aguardando validação física) — 2026-09-30

### O que foi implementado
- `lib/domain/map/arrival_access.dart`: `ArrivalAccess` (ponto de acesso =
  fim da rota) e `standSideOf` (lado do corredor em que o stand fica, a
  partir do `lado` cadastrado), com `PlanDirection` no referencial da
  planta. Lista explícita de pontos sem lado confiável: `PA0668` e os
  quatro retidos.
- `PlaceCatalog.approachFacadeOf` lê o `lado` do catálogo; o
  `RecommendedRouteService` o guarda em `RecommendedRouteFound`
  (`destinationFacade`, opcional) depois de rotear.
- `RouteOverlayPainter`: o pino de destino virou um disco de **acesso** no
  fim da linha, mais uma seta curta apontando para o lado do stand quando o
  cadastro permite. `fitBoundsTransform` ganhou folga em pixels de tela
  para a seta não ficar cortada.

### Decisões técnicas e por quê
- A validação física do M3.2 (3UD PLASTIC → 5L TREVISAN) mostrou uma chegada
  ambígua. A auditoria confirmou que PA, `RoutePlan` e projeção estavam
  corretos: todo PA fica no eixo do corredor, e o pino, com o corpo sempre
  para cima, parecia marcar o quarteirão ao norte da Rua 7 — o stand da 5L
  fica ao sul. O problema era semântico: o acesso era apresentado como se
  fosse o stand.
- `lado` é a fachada do stand voltada para a via (Norte → stand ao sul da
  via), conferida contra a planilha validada: 788 de 789 pontos concordam.
- O `lado` vem do catálogo, não do `GraphNode`: é metadado de apresentação
  e não entra no grafo de roteamento.
- A posição exata do stand continua desconhecida e não é desenhada: nada de
  pino, linha ou ponto dentro do stand.

### Como testar
`flutter test test/domain/map test/features/route`, `flutter test`,
`flutter analyze`.

### Resultados dos testes
`flutter test` 654/654 (639 + 15 novos), `flutter analyze` sem issues,
Python 219/219. Nenhuma geometria de rota mudou: caminho, destino,
polyline, limites, checkpoints e frases iguais.

### Problemas encontrados e como foram resolvidos
Nenhum teste antigo precisou ser adaptado.

### Pendências / próximos passos
Validação física da nova chegada. As frases por ponto de decisão e "o
stand fica à sua esquerda/direita" ficam para depois dela. M3.2 não
concluído; M3.3 não iniciado.

## [M3.2 — correção pós-teste físico] Chegada ao expositor e instruções por ponto de decisão (M3.2 aguardando nova validação física) — 2026-09-30

### O que foi implementado
- **Instruções por ponto de decisão**: cada frase diz o que fazer, por
  qual via e até o próximo checkpoint, sem narrar cruzamentos de passagem
  ("Siga pela Rua 11 até a Avenida L." / "Vire à esquerda e siga pela
  Avenida L até a Rua 7." / "Vire à direita e siga pela Rua 7 até 5L
  TREVISAN. O stand fica à sua esquerda.").
- `lib/domain/instructions/stand_side.dart`: `standSideOnArrival` diz de
  que lado de quem chega o stand fica, a partir do `lado` cadastrado e do
  sentido de chegada; neutro para `PA0668`, os quatro retidos, lado
  ausente/inválido e chegada perpendicular. O `lado` vem do catálogo e é
  passado ao renderer pelo serviço de rota.
- Mapa: a seta do M3.2.2 e o `ArrivalAccess` foram **removidos**; o fim da
  rota tem um alvo compacto centrado no acesso.

### Decisões técnicas e por quê
- A validação física reprovou a chegada: a rota parecia terminar em outro
  expositor. Consistência PA↔expositor não prova posição na planta; a
  nova auditoria usou a planta e a ordem de fileira da planilha validada.
- Causa encontrada: o `PA0207` está na posição certa **ao longo** da Rua 7
  (x = 1772,5, dentro da 5L na planta, x 1709–1799; NATUARTE a oeste, como
  na planilha). O desvio é da **linha da Rua 7**: na base ela é reta em
  y = 1826; na planta o corredor anda em degraus (≈1808 a oeste, ≈1869 no
  centro, ≈1886 a leste). No trecho da 5L a linha da base passa 43 px ao
  norte, dentro do stand RIBEIRO E PAVANI. A Rua 8 e partes da Rua 5 têm
  degraus parecidos.
- Nenhum dado foi alterado: corrigir a Rua 7 muda 67 nós, 245 arestas e
  100 PAs de avenida (inclui o retido `PA0391`) e exige mudar a topologia
  — fora do escopo de uma correção cirúrgica. Nenhum deslocamento visual
  foi aplicado no app para esconder o desvio.
- `classifyAlongHeading` e `firstStep` ficam como evidência para a decisão
  pendente sobre orientar a saída ("em direção a"); o renderer não os usa
  mais na frase.

### Como testar
`flutter test test/domain/instructions`, `flutter test`, `flutter analyze`.

### Resultados dos testes
`flutter test` 647/647, `flutter analyze` sem issues, Python 219/219.
Caminho, checkpoints, sessão (avanço e toque duplo) e destino iguais aos de
antes. 24 testes antigos tinham frases do modelo reprovado e foram
adaptados; os 15 da seta foram removidos com ela.

### Problemas encontrados e como foram resolvidos
Os testes verdes não pegaram o problema porque validavam a base contra ela
mesma. A chegada da 5L agora tem regressão contra a planta e a planilha.

### Pendências / próximos passos
- **Decisão humana**: geometria da Rua 7 (e trechos da Rua 8 e da Rua 5)
  diferente da planta. Até lá, nesses trechos a linha da rota aparece
  sobre os stands do quarteirão vizinho.
- Nova validação física. M3.2 não concluído; M3.3 não iniciado.

## [M3.2.3A] Infraestrutura de traçado físico das arestas (neutra) — 2026-09-30

### O que foi implementado
- **Motivação:** a auditoria M3.2.3 mostrou divergência entre o grafo
  lógico e a geometria física da planta (Rua 7 central, entre outras). A
  correção exige que uma aresta possa ter um traçado diferente da reta entre
  seus nós.
- `GraphEdge` ganhou `id` (o id oficial de `arestas.csv`, antes descartado
  na importação) e `geometry`: pontos **intermediários** só de forma
  (`EdgeGeometryPoint`, coordenada de domínio), de A para B, com
  `geometryFrom` para percorrer nos dois sentidos.
- Nova fonte `assets/base_espacial/arestas_geometria.csv`
  (`id_aresta,ordem,x,y`, coordenada de imagem) — **só com o cabeçalho**.
  Parser e loader validam colunas, ordem inteira ≥ 1 sem repetição,
  coordenada finita e aresta existente; nada é descartado em silêncio.
- SQLite v4: `edges.id_aresta` e tabela `edge_geometry` (chave
  aresta+ordem), pela recriação controlada da decisão D4. A conversão
  imagem → domínio acontece uma vez, na importação; `maxImageY` continua
  vindo só dos nós.
- `RouteMapGeometry` monta a linha pelas arestas **exatas** do plano (nó →
  traçado → nó…), com `nodePolylineIndices` para localizar os nós; limites
  incluem o traçado. `edgeL1Length` calcula o comprimento L1 de uma aresta
  com traçado (regra futura de peso; nada a usa hoje).
- `test/support/planta_oracle.dart`: regiões medidas na planta (Rua 7
  central, Avenida L, RIBEIRO E PAVANI, 5L, NATUARTE) para testes
  independentes da base.

### Decisões técnicas e por quê
- Pontos de traçado **não são nós**: não entram no caminho do roteador, não
  viram checkpoint, instrução, origem nem destino.
- O traçado pertence à aresta exata (multigrafo), nunca ao par de nós.
- `arestas_geometria.csv` é um asset novo e independente, ainda vazio; o
  mecanismo autoritativo (aba espelho na planilha e ferramenta auditada)
  será fechado antes do primeiro dado real, no M3.2.3B.
- Heurística: o roteador oficial usa Dijkstra puro (`h = 0`); só o A* do
  Módulo 1, fora do fluxo, usa estimativa euclidiana. Como o L1 de um
  traçado nunca é menor que o L1 entre as pontas, um peso futuro definido
  por ele mantém qualquer estimativa admissível.

### Como testar
`flutter test`, `flutter analyze` e
`python -B -m unittest discover -s tool/approach_audit -p "test_*.py"`.

### Resultados dos testes
`flutter test` 680/680 (647 + 33 novos), `flutter analyze` sem issues,
Python 219/219. Neutralidade: as 4.452 rotas da varredura oficial têm o
mesmo digest de antes da mudança (caminho, arestas, custo, mudanças de via
e destino idênticos). Base, planilhas e manifestos com o mesmo hash.

### Problemas encontrados e como foram resolvidos
O id oficial da aresta existia no CSV e no parser, mas era perdido na
importação (o SQLite usava um inteiro interno). Passou a ser propagado.

### Pendências / próximos passos
- **A Rua 7 NÃO foi corrigida**; o `PA0207` e os outros 16 PAs do trecho
  seguem na posição antiga. O M3.2.3B será o primeiro lote real.
- O oráculo da planta hoje confirma o defeito (sentinela); o M3.2.3B deve
  invertê-lo.
- M3.2 continua aguardando validação física final.

## [M3.2.3B] Correção física da Rua 7 central (G→N) — primeiro lote real de traçado (aguardando revisão independente e teste físico) — 2026-09-30

### O que foi implementado
Primeiro lote real de geometria física, aplicado à base operacional depois
de uma simulação de ida e volta perfeita. O M3.2.3A (infraestrutura de
traçado, neutra) é a base técnica deste lote.

**Dados (via manifesto, nunca à mão):**
- 7 cruzamentos da Rua 7 (Avenidas H a N) de y 1826 para 1869 (imagem), x
  preservado. Rua 7 × G e Rua 7 × O **não** movidos.
- 19 pontos de aproximação: os 17 PAs da Rua 7 entre G e N para y 1869, e
  PA0216 (ALUMÍNIO NACIONAL / THIKA, EXP097) e PA0785 (LEHAVÍ, EXP327) para
  y 1880, na faixa N–O. x, expositor, lado e demais campos preservados.
- 8 arestas com traçado: E0156 G→H [(1030,1869)], E0163 N→O
  [(2135,1880),(2276,1880)], E0811 e E1281 (CROMUS → G) [(1030,1869)], E0723 e
  E1857 (→ N) [(2135,1880)], E0724 e E1858 (→ O) [(2276,1880)].
- 103 arestas incidentes auditadas, 65 pesos alterados (16 CORREDOR, 49
  ACESSO) = L1 do percurso físico; 38 incidentes conferidas sem mudança (as 6
  horizontais internas H→N e 32 acessos dos 17 PAs, cujas pontas se movem
  juntas). Tabela completa no fim desta entrada.

**Ferramenta da campanha** (`tool/geometry_campaign/`, nova; o `apply_m2.py`
não foi tocado):
- `campaign.py`: `status`, `validate`, `apply`, `revert`, `recover`, com
  dry-run por padrão e `--write` explícito.
- `lote_m323b.json`: manifesto do delta, com identidade estrutural de cada
  registro, antes/depois, traçado, justificativa, protegidos, contagens e
  hashes de entrada/saída.
- `test_campaign.py` (41 testes) e `README.md` (modelo, garantias,
  recuperação).

**M2 histórico:** `tool/approach_audit/pos_m2_fixture.py` (novo) materializa o
pós-M2 do commit `af1e402`. A classe `EstadoOficialVigente` de
`test_apply_m2.py` passou a provar o pós-M2 sobre essa fixture, sem ler a
working tree.

**App (genérico, sem caso especial de Rua 7):**
- `classifyTurnAlongEdges` (`turn_direction.dart`): a direção na decisão
  vem do segmento físico local das arestas exatas do plano. Uma perna de
  traçado colinear ao segmento do outro lado é descartada:
  - **sentido oposto:** é o espigão de retorno, e a mais curta sai;
  - **mesmo sentido:** a perna já está na outra via.

  Sem traçado o resultado é exatamente o de `classifyTurn`.
- O gerador de instruções passou a usá-la.
- `RouteSegmentGuidance.arrivalPoint`: ponto físico de chegada.
- `standSideOnArrival(arrivalPoint:)` usa o último segmento físico.

**Documentação:** CLAUDE.md §7.4 (base operacional = pós-M2 + deltas de
campanha; o `ExpoGo_Grafo.xlsx` é referência pós-M2),
`docs/base_espacial/README.md` e `tool/approach_audit/README.md`.

### Decisões técnicas e por quê
- **Três conceitos:** baseline pós-M2 (imutável), manifesto (autoridade só
  do delta) e CSVs operacionais (materializados).
- **O `ExpoGo_Grafo.xlsx` não foi atualizado:** 16 das 87 células-alvo já
  divergiam historicamente do CSV, e escrever nelas mudaria o conjunto
  congelado de divergências do M2.
- **Campanha M2 encerrada em pós-L3:** o `apply_m2.py` recusa a base
  operacional (estado misto), por desenho. A suíte histórica não depende
  de revert do M3; o "revert(M3) = pós-M2" é teste da campanha.
- **Estado reconhecido por hash e por registro.** Apply e revert provam o
  estado inteiro antes de escrever e recusam parcial, adulterado,
  reaplicação e revert de estado não-posterior. Tudo que é derivado
  (incidentes, pesos L1, formato, ortogonalidade, contagens, hashes) é
  recalculado e comparado com o manifesto.
- **Escrita transacional** (journal PREPARED/COMMITTED, backups, lock) com
  `recover`. Não é atômica entre arquivos; um estado intermediário é sempre
  detectado e recusado.
- **Faixa N–O em y 1880, não 1869.** Em y 1869 o corredor N–O está ~34–36%
  livre (sobre o ALUMÍNIO); a faixa livre medida é 1870–1904.
- **Pesos L1 só nas arestas da campanha.** A regra não foi imposta à base
  inteira.
- **Regra de direção refinada durante a implementação.** A regra literal
  "último segmento físico" dava "seguir reto" em dois casos reais criados
  pelo lote:
  - espigão de retorno: a rota chega pela Avenida O vindo do sul, sobe 54
    até O e desce de volta;
  - perna final já sobre a avenida seguinte: a rota vem pela faixa N–O e
    sobe a Avenida O para o norte.

  Nos dois a curva física é antes do nó. A refinação é genérica e só
  descarta pernas de traçado, nunca segmentos nó a nó.

### Simulação obrigatória (antes de tocar a working tree)
Cópia temporária da baseline M3.2.3A:
1. `status` = BASELINE;
2. `apply --write`;
3. `validate` = APLICADO, hashes = saída do manifesto;
4. reaplicação recusada (rc 3);
5. Dart na cópia (loader válido, importação, varredura de 4.452 rotas);
6. `revert --write`;
7. `validate` = BASELINE.

Ida e volta **byte a byte** nos 3 CSVs, e a cópia inteira (11 arquivos de
assets e docs) ficou idêntica à working tree. Só então o lote foi aplicado
à working tree.

### Como testar
```
python tool/geometry_campaign/campaign.py validate lote_m323b.json
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
python -m unittest discover -s tool/approach_audit -p "test_*.py"
flutter test
flutter analyze
```

### Resultados dos testes
- **Flutter:** 716/716 (680 antes + 36 novos).
- **Análise:** sem issues.
- **Python:** M2 histórico 221/221 (219 + 2); campanha M3 41/41.
- `git diff --check` limpo.
- **Hashes de saída:**

  | Arquivo | SHA-256 |
  |---|---|
  | `nos.csv` | `9f9f7c23…` |
  | `arestas.csv` | `a94049d5…` |
  | `arestas_geometria.csv` | `5a776221…` |

- **XLSX inalterados**, incluindo o `ExpoGo_Grafo.xlsx` (`ccf696fd…`).

**Varredura das 4.452 rotas:** digest `2a29f6e4…` → `c69960a0…`.

| Medida | Igual | Diferente |
|---|---|---|
| Caminho | 3.799 | 653 |
| Sequência de arestas (ids) | 3.799 | 653 |
| PA de destino | 4.357 | 95 |
| Custo | 3.899 | 553 |
| Mudanças de via | 4.139 | 313 |

- Nas 3.799 rotas com a mesma sequência de arestas, instruções e
  checkpoints são **idênticos** aos de antes.
- Total de instruções: 11.985 → 12.504.

**Explicação das 653 rotas alteradas.** Para cada uma, o caminho antigo
foi recalculado com os pesos novos:

| Explicação | Rotas |
|---|---|
| Ficou fora de 1,02 × Dmin | 612 |
| Mesmas vias, mas mais caro que o novo | 25 |
| Dentro do limite, mas com mais vias que o novo | 10 |
| Empate exato (custo e vias) | 6 |
| **Não explicadas** | **0** |

Arestas que mais pesaram:

| Aresta | Mudança | Rotas |
|---|---|---|
| E0156 (Rua 7 G→H) | +43 | 546 |
| E0163 (Rua 7 N→O) | +65 | 321 |
| Avenidas H–N, trecho Rua 5→Rua 7 | −43 | — |
| Avenidas H–N, trecho Rua 7→Rua 8 | +43 | — |

**Regra 1,02 (95 PAs de destino alterados).** Tabela completa no fim desta
entrada.

| Categoria | Casos |
|---|---|
| A: o PA antigo saiu do limite | 28 |
| B: o novo PA entrou no limite (o Dmin subiu) com menos vias | 10 |
| C: o PA antigo só cabe no limite com mais vias, o novo tem menos | 51 |
| E: empate exato, desempatado pela ordem do heap (todos do EXP201, 7 PAs) | 6 |

**Rotas críticas:**
- **3UD (Rua 11) → 5L:** PA0207 mantido, custo 1557,7 → 1600,7 (+43 da
  Avenida L Rua 8→Rua 7); PA0208 com 1679,2 fica fora do limite 1632,7.
  Checkpoints PA0001 → Rua 11 × L → Rua 7 × L → PA0207. Frases idênticas,
  com "O stand fica à sua esquerda". A linha não corta a RIBEIRO e termina
  no corredor em frente à 5L (oráculo da planta).
- **3UD (Avenida P) → 5L:** mesmo caminho e frases, custo 1571,0 → 1636,0
  (+65 de N→O); passa pela faixa N–O.
- **SHOW HOUSE (Rua 10) → SMO:** inalterada (2986,8).
- **SHOW HOUSE (Avenida Q) → SMO:** **mudou de 2 para 4 instruções**.
  Pela Rua 7 custava 2933 e passou a 3041 (+43 G→H, +65 N→O), fora de
  1,02 × 2933 = 2991,7. O caminho pela Rua 9 e Avenida D, que já empatava
  em 2933, assumiu: "Siga pela Avenida Q até a Rua 9." / "Vire à direita e
  siga pela Rua 9 até a Avenida D." / "Vire à esquerda e siga pela Avenida
  D até a Rua 7." / "Vire à direita e siga pela Rua 7 até SMO IMPORTADORA.
  O stand fica à sua esquerda."
- **G→H real:** NATUARTE → TREES & CO numa instrução, linha desviando pela
  Avenida G.
- **N→O real:** XDX (Avenida O) → HUB.ME: "Siga pela Avenida O até a Rua
  7." / "Vire à esquerda e siga pela Rua 7 até HUB.ME. O stand fica à sua
  direita."

### Problemas encontrados e como foram resolvidos
- **Primeira tentativa interrompida (condições de parada).** O `apply_m2`
  quebrava, o XLSX tinha células-alvo divergentes e dois PAs fora da lista
  e os acessos da CROMUS ficariam diagonais. As quatro decisões foram
  autorizadas após auditoria independente.
- **Teste de rollback com falha simulada errada.** Ele contava as chamadas
  de `os.replace` sem considerar a do journal; foi corrigido para falhar
  na troca do `arestas.csv`.
- **Retrocesso físico em 22 rotas novas** (O 18, N 2, G 1, K 1). Origem:
  rotas que chegam pela avenida do lado da faixa e sobem até um nó que
  ficou no nível antigo. A regra de direção refinada corrigiu as
  instruções (antes saía "Continue pela Rua 7", fisicamente errado), e as
  3.799 rotas inalteradas mantêm instruções idênticas. O desenho no mapa
  continua mostrando o pequeno trecho de ida e volta pela avenida (54 em
  O, 43 em G, 11 em N): é fiel ao grafo e some quando o nível de O for
  corrigido (M3.2.3C).
- **Testes de base real montavam o grafo sem o traçado.** 10 deles foram
  alinhados ao app (`edgeGeometryCsv` real).
- **Empate do teste "caminho empatado" deixou de existir.** A origem 5L
  (PA0208) passou a ter saídas de 80,5 e 123,5; o teste passou a usar
  PA0047, com saídas empatadas de 133,5.

### Testes antigos alterados (um a um)
- **`tool/approach_audit/test_apply_m2.py`:**
  - `EstadoOficialVigente` lê a fixture pós-M2 do Git (não a working
    tree), sem perder nenhuma garantia;
  - +2 testes: fixture independente e working tree sem resíduo M2;
  - `test_working_tree_nao_contamina_a_fixture` compara conteúdo em vez de
    `lot_states` da working tree, que agora recusaria.
- **`edge_geometry_import_test.dart`:** o teste A agora confere o asset
  real (9 linhas, 8 arestas); o caso "só cabeçalho" virou o A2.
- **`edge_geometry_neutrality_test.dart` → `route_sweep_real_base_test.dart`:**
  - a neutralidade valia para o M3.2.3A;
  - agora pina o digest operacional e documenta o histórico;
  - as 4 rotas reais ganharam os custos novos, com o anterior anotado.
- **`planta_oracle_test.dart`:** sentinela invertida (exigência) e oráculo
  expandido.
- **`route_phrasing_real_base_test.dart`:** SHOW HOUSE (Avenida Q) → SMO
  com a rota nova; a mudança e o motivo estão anotados no caso.
- **`route_guidance_real_base_test.dart`:** "caminho empatado" com a
  origem PA0047.
- **10 testes de base real:** acrescentam `edgeGeometryCsv` real, para o
  grafo do teste ser o mesmo do app (`loadFromAssets` já carrega o
  traçado):
  - `checkpoint_session`, `navigation_session_controller`,
    `recommended_route_service`;
  - `base_espacial_real_base`, `gs_internacional_rua8`, `m1_t_real`;
  - `route_guidance`, `route_instructions`, `route_phrasing`,
    `route_map_geometry`.

### Pendências / próximos passos
- **Revisão independente (Codex) e teste físico** do M3.2.3B no aparelho.
  O M3.2 **não** está concluído.
- **M3.2.3C** (Rua 7 leste O→R e Rua 8 leste, envolve o PA0391) não
  iniciado. Ele deve corrigir o nível do cruzamento O, o que elimina o
  espigão de retorno em O.
- **Pontos de avenida junto à Rua 7 central** (45 com peso de acesso
  alterado) mantiveram o y; a posição longitudinal deles não foi
  reauditada contra a planta (a auditoria M2 segue COERENTE).
- **CLAUDE.md §8** ainda diz que todas as arestas têm peso = L1 entre as
  pontas. Com traçado, 8 arestas têm peso = L1 do percurso físico (≥ L1
  das pontas; a heurística segue admissível). Não foi alterado: decisão
  do usuário.
- **Desempate exato no EXP201** depende da ordem do heap. É
  pré-existente, não foi alterado aqui.

### Tabela: os 65 pesos alterados (coordenada de imagem)

| # | aresta | tipo | via | origem → destino | peso antes | peso depois | traçado (imagem) |
|---|---|---|---|---|---|---|---|
| 1 | E0036 | CORREDOR | Avenida L | Rua 5 × Avenida L → Rua 7 × Avenida L | 334 | 291 | — |
| 2 | E0037 | CORREDOR | Avenida L | Rua 7 × Avenida L → Rua 8 × Avenida L | 161 | 204 | — |
| 3 | E0055 | CORREDOR | Avenida M | Rua 5 × Avenida M → Rua 7 × Avenida M | 334 | 291 | — |
| 4 | E0056 | CORREDOR | Avenida M | Rua 7 × Avenida M → Rua 8 × Avenida M | 161 | 204 | — |
| 5 | E0095 | CORREDOR | Avenida J | Rua 5 × Avenida J → Rua 7 × Avenida J | 334 | 291 | — |
| 6 | E0096 | CORREDOR | Avenida J | Rua 7 × Avenida J → Rua 8 × Avenida J | 161 | 204 | — |
| 7 | E0116 | CORREDOR | Avenida H | Rua 5 × Avenida H → Rua 7 × Avenida H | 334 | 291 | — |
| 8 | E0117 | CORREDOR | Avenida H | Rua 7 × Avenida H → Rua 8 × Avenida H | 161 | 204 | — |
| 9 | E0140 | CORREDOR | Avenida N | Rua 5 × Avenida N → Rua 7 × Avenida N | 334 | 291 | — |
| 10 | E0141 | CORREDOR | Avenida N | Rua 7 × Avenida N → Rua 8 × Avenida N | 161 | 204 | — |
| 11 | E0156 | CORREDOR | Rua 7 | Rua 7 × Avenida G → Rua 7 × Avenida H | 174 | 217 | (1030, 1869) |
| 12 | E0163 | CORREDOR | Rua 7 | Rua 7 × Avenida N → Rua 7 × Avenida O | 141 | 206 | (2135, 1880) (2276, 1880) |
| 13 | E0167 | CORREDOR | Avenida I | Rua 5 × Avenida I → Rua 7 × Avenida I | 334 | 291 | — |
| 14 | E0168 | CORREDOR | Avenida I | Rua 7 × Avenida I → Rua 8 × Avenida I | 161 | 204 | — |
| 15 | E0206 | CORREDOR | Avenida K | Rua 5 × Avenida K → Rua 7 × Avenida K | 334 | 291 | — |
| 16 | E0207 | CORREDOR | Avenida K | Rua 7 × Avenida K → Rua 8 × Avenida K | 161 | 204 | — |
| 17 | E0308 | ACESSO | Avenida J | PA0008 → Rua 7 × Avenida J | 167.0 | 124.0 | — |
| 18 | E0310 | ACESSO | Avenida K | PA0009 → Rua 7 × Avenida K | 167.0 | 124.0 | — |
| 19 | E0392 | ACESSO | Avenida I | PA0050 → Rua 7 × Avenida I | 167.0 | 124.0 | — |
| 20 | E0394 | ACESSO | Avenida J | PA0051 → Rua 7 × Avenida J | 167.0 | 124.0 | — |
| 21 | E0414 | ACESSO | Avenida H | PA0061 → Rua 7 × Avenida H | 167.0 | 124.0 | — |
| 22 | E0416 | ACESSO | Avenida I | PA0062 → Rua 7 × Avenida I | 167.0 | 124.0 | — |
| 23 | E0461 | ACESSO | Avenida L | PA0085 → Rua 7 × Avenida L | 167.0 | 124.0 | — |
| 24 | E0527 | ACESSO | Avenida I | PA0118 → Rua 7 × Avenida I | 167.0 | 124.0 | — |
| 25 | E0529 | ACESSO | Avenida J | PA0119 → Rua 7 × Avenida J | 167.0 | 124.0 | — |
| 26 | E0604 | ACESSO | Avenida K | PA0156 → Rua 7 × Avenida K | 80.5 | 123.5 | — |
| 27 | E0606 | ACESSO | Avenida L | PA0157 → Rua 7 × Avenida L | 80.5 | 123.5 | — |
| 28 | E0708 | ACESSO | Avenida L | PA0208 → Rua 7 × Avenida L | 167.0 | 124.0 | — |
| 29 | E0723 | ACESSO | Rua 7 | PA0216 → Rua 7 × Avenida N | 70.5 | 81.5 | (2135, 1880) |
| 30 | E0724 | ACESSO | Rua 7 | PA0216 → Rua 7 × Avenida O | 70.5 | 124.5 | (2276, 1880) |
| 31 | E0792 | ACESSO | Avenida L | PA0250 → Rua 7 × Avenida L | 167.0 | 124.0 | — |
| 32 | E0794 | ACESSO | Avenida M | PA0251 → Rua 7 × Avenida M | 167.0 | 124.0 | — |
| 33 | E0809 | ACESSO | Avenida H | PA0259 → Rua 7 × Avenida H | 80.5 | 123.5 | — |
| 34 | E0811 | ACESSO | Rua 7 | PA0260 → Rua 7 × Avenida G | 87.0 | 130.0 | (1030, 1869) |
| 35 | E0816 | ACESSO | Avenida H | PA0262 → Rua 7 × Avenida H | 80.5 | 123.5 | — |
| 36 | E0820 | ACESSO | Avenida L | PA0264 → Rua 7 × Avenida L | 80.5 | 123.5 | — |
| 37 | E0822 | ACESSO | Avenida M | PA0265 → Rua 7 × Avenida M | 80.5 | 123.5 | — |
| 38 | E0829 | ACESSO | Avenida L | PA0269 → Rua 7 × Avenida L | 167.0 | 124.0 | — |
| 39 | E0831 | ACESSO | Avenida M | PA0270 → Rua 7 × Avenida M | 167.0 | 124.0 | — |
| 40 | E1056 | ACESSO | Avenida M | PA0383 → Rua 7 × Avenida M | 80.5 | 123.5 | — |
| 41 | E1058 | ACESSO | Avenida N | PA0384 → Rua 7 × Avenida N | 80.5 | 123.5 | — |
| 42 | E1160 | ACESSO | Avenida M | PA0435 → Rua 7 × Avenida M | 167.0 | 124.0 | — |
| 43 | E1162 | ACESSO | Avenida N | PA0436 → Rua 7 × Avenida N | 167.0 | 124.0 | — |
| 44 | E1281 | ACESSO | Rua 7 | PA0496 → Rua 7 × Avenida G | 87.0 | 130.0 | (1030, 1869) |
| 45 | E1287 | ACESSO | Avenida H | PA0499 → Rua 7 × Avenida H | 167.0 | 124.0 | — |
| 46 | E1299 | ACESSO | Avenida L | PA0505 → Rua 7 × Avenida L | 80.5 | 123.5 | — |
| 47 | E1301 | ACESSO | Avenida M | PA0506 → Rua 7 × Avenida M | 80.5 | 123.5 | — |
| 48 | E1376 | ACESSO | Avenida M | PA0543 → Rua 7 × Avenida M | 80.5 | 123.5 | — |
| 49 | E1410 | ACESSO | Avenida J | PA0560 → Rua 7 × Avenida J | 80.5 | 123.5 | — |
| 50 | E1412 | ACESSO | Avenida K | PA0561 → Rua 7 × Avenida K | 80.5 | 123.5 | — |
| 51 | E1478 | ACESSO | Avenida K | PA0594 → Rua 7 × Avenida K | 167.0 | 124.0 | — |
| 52 | E1496 | ACESSO | Avenida J | PA0603 → Rua 7 × Avenida J | 167.0 | 124.0 | — |
| 53 | E1498 | ACESSO | Avenida K | PA0604 → Rua 7 × Avenida K | 167.0 | 124.0 | — |
| 54 | E1548 | ACESSO | Avenida N | PA0629 → Rua 7 × Avenida N | 80.5 | 123.5 | — |
| 55 | E1552 | ACESSO | Avenida I | PA0631 → Rua 7 × Avenida I | 80.5 | 123.5 | — |
| 56 | E1556 | ACESSO | Avenida H | PA0633 → Rua 7 × Avenida H | 80.5 | 123.5 | — |
| 57 | E1558 | ACESSO | Avenida I | PA0634 → Rua 7 × Avenida I | 80.5 | 123.5 | — |
| 58 | E1587 | ACESSO | Avenida H | PA0649 → Rua 7 × Avenida H | 167.0 | 124.0 | — |
| 59 | E1589 | ACESSO | Avenida I | PA0650 → Rua 7 × Avenida I | 167.0 | 124.0 | — |
| 60 | E1670 | ACESSO | Avenida H | PA0691 → Rua 7 × Avenida H | 80.5 | 123.5 | — |
| 61 | E1672 | ACESSO | Avenida I | PA0692 → Rua 7 × Avenida I | 80.5 | 123.5 | — |
| 62 | E1802 | ACESSO | Avenida K | PA0757 → Rua 7 × Avenida K | 167.0 | 124.0 | — |
| 63 | E1857 | ACESSO | Rua 7 | PA0785 → Rua 7 × Avenida N | 70.5 | 81.5 | (2135, 1880) |
| 64 | E1858 | ACESSO | Rua 7 | PA0785 → Rua 7 × Avenida O | 70.5 | 124.5 | (2276, 1880) |
| 65 | E2036 | ACESSO | Avenida J | PA0875 → Rua 7 × Avenida J | 80.5 | 123.5 | — |

### Tabela: regra 1,02 — os 95 PAs de destino alterados

Varredura oficial (12 origens × 372 expositores). Candidatos dentro do limite no formato `PA custo/mudanças de via`; o roteador escolhe, entre eles, o de menos mudanças de via e, empatando, o mais barato.

| # | rota (origem>expositor) | PA antes → depois | Dmin antes / depois | limite antes / depois | no limite antes (PA custo/vias) | no limite depois | motivo |
|---|---|---|---|---|---|---|---|
| 1 | PA0001>EXP023 | PA0049 → PA0051 | 1926.7 / 1969.7 | 1965.2 / 2009.1 | PA0049 1926.7/2 | PA0049 1969.7/2; PA0051 1983.2/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 2 | PA0001>EXP201 | PA0475 → PA0478 | 1511.7 / 1511.7 | 1541.9 / 1541.9 | PA0472 1511.7/2; PA0475 1528.2/1; PA0478 1528.2/1 | PA0472 1511.7/2; PA0475 1528.2/1; PA0478 1528.2/1 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 3 | PA0001>EXP210 | PA0496 → PA0499 | 2213.2 / 2256.2 | 2257.5 / 2301.3 | PA0496 2213.2/2 | PA0496 2256.2/2; PA0499 2293.2/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 4 | PA0001>EXP327 | PA0785 → PA0787 | 1124.7 / 1161.7 | 1147.2 / 1184.9 | PA0785 1124.7/2 | PA0785 1178.7/2; PA0787 1161.7/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 5 | PA0075>EXP023 | PA0049 → PA0051 | 1319.0 / 1362.0 | 1345.4 / 1389.2 | PA0049 1319.0/2 | PA0049 1362.0/2; PA0051 1375.5/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 6 | PA0075>EXP201 | PA0475 → PA0478 | 904.0 / 904.0 | 922.1 / 922.1 | PA0472 904.0/2; PA0475 920.5/1; PA0478 920.5/1 | PA0472 904.0/2; PA0475 920.5/1; PA0478 920.5/1 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 7 | PA0149>EXP013 | PA0028 → PA0027 | 3571.5 / 3571.5 | 3642.9 / 3642.9 | PA0027 3629.7/3; PA0028 3571.5/2 | PA0027 3629.7/3; PA0028 3571.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 8 | PA0149>EXP081 | PA0179 → PA0178 | 2769.0 / 2769.0 | 2824.4 / 2824.4 | PA0178 2790.7/3; PA0179 2769.0/2 | PA0178 2790.7/3; PA0179 2769.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 9 | PA0149>EXP152 | PA0347 → PA0346 | 3031.0 / 3031.0 | 3091.6 / 3091.6 | PA0346 3059.7/3; PA0347 3031.0/2; PA0348 3059.7/3; PA0349 3031.0/2 | PA0346 3059.7/3; PA0347 3031.0/4; PA0348 3059.7/3; PA0349 3031.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 10 | PA0149>EXP182 | PA0426 → PA0429 | 2695.0 / 2695.0 | 2748.9 / 2748.9 | PA0426 2695.0/1; PA0429 2741.0/2 | PA0426 2695.0/3; PA0429 2741.0/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 11 | PA0149>EXP261 | PA0630 → PA0631 | 1770.0 / 1770.0 | 1805.4 / 1805.4 | PA0630 1795.3/1; PA0631 1770.0/2 | PA0631 1770.0/2 | A: PA antigo saiu do limite 1,02 |
| 12 | PA0149>EXP340 | PA0816 → PA0815 | 2995.0 / 2995.0 | 3054.9 / 3054.9 | PA0815 3037.0/3; PA0816 2995.0/2 | PA0815 3037.0/3; PA0816 2995.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 13 | PA0223>EXP150 | PA0342 → PA0344 | 2143.5 / 2143.5 | 2186.4 / 2186.4 | PA0342 2143.5/1; PA0344 2144.5/2 | PA0342 2143.5/3; PA0344 2144.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 14 | PA0223>EXP182 | PA0426 → PA0429 | 2843.5 / 2843.5 | 2900.4 / 2900.4 | PA0426 2843.5/1; PA0429 2889.5/2 | PA0426 2843.5/3; PA0429 2889.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 15 | PA0223>EXP261 | PA0630 → PA0631 | 1918.5 / 1918.5 | 1956.9 / 1956.9 | PA0630 1943.8/1; PA0631 1918.5/2 | PA0631 1918.5/2 | A: PA antigo saiu do limite 1,02 |
| 16 | PA0223>EXP340 | PA0816 → PA0815 | 3143.5 / 3143.5 | 3206.4 / 3206.4 | PA0815 3185.5/3; PA0816 3143.5/2 | PA0815 3185.5/3; PA0816 3143.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 17 | PA0223>EXP350 | PA0841 → PA0842 | 2303.5 / 2303.5 | 2349.6 / 2349.6 | PA0841 2317.0/1; PA0842 2303.5/2 | PA0841 2317.0/3; PA0842 2303.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 18 | PA0297>EXP031 | PA0068 → PA0069 | 1028.5 / 1028.5 | 1049.1 / 1049.1 | PA0068 1043.5/1; PA0069 1028.5/2 | PA0068 1043.5/3; PA0069 1028.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 19 | PA0297>EXP091 | PA0200 → PA0202 | 1028.5 / 1028.5 | 1049.1 / 1049.1 | PA0200 1043.5/1; PA0202 1028.5/2 | PA0200 1043.5/3; PA0202 1028.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 20 | PA0297>EXP150 | PA0342 → PA0344 | 1571.5 / 1571.5 | 1602.9 / 1602.9 | PA0342 1571.5/1; PA0344 1572.5/2 | PA0342 1571.5/3; PA0344 1572.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 21 | PA0297>EXP201 | PA0473 → PA0472 | 326.5 / 326.5 | 333.0 / 333.0 | PA0472 326.5/1; PA0473 326.5/1; PA0476 326.5/1 | PA0472 326.5/1; PA0473 326.5/1; PA0476 326.5/1 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 22 | PA0297>EXP350 | PA0841 → PA0842 | 1731.5 / 1731.5 | 1766.1 / 1766.1 | PA0841 1745.0/1; PA0842 1731.5/2 | PA0841 1745.0/3; PA0842 1731.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 23 | PA0371>EXP023 | PA0049 → PA0051 | 1219.5 / 1262.5 | 1243.9 / 1287.8 | PA0049 1219.5/2 | PA0049 1262.5/2; PA0051 1276.0/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 24 | PA0445>EXP001 | PA0002 → PA0001 | 3547.4 / 3547.4 | 3618.3 / 3618.3 | PA0001 3547.4/4; PA0002 3560.7/3 | PA0001 3547.4/4; PA0002 3560.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 25 | PA0445>EXP051 | PA0113 → PA0112 | 3467.2 / 3467.2 | 3536.5 / 3536.5 | PA0112 3507.2/4; PA0113 3467.2/3 | PA0112 3507.2/4; PA0113 3467.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 26 | PA0445>EXP056 | PA0126 → PA0125 | 3808.2 / 3808.2 | 3884.4 / 3884.4 | PA0125 3849.7/4; PA0126 3808.2/3 | PA0125 3849.7/4; PA0126 3808.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 27 | PA0445>EXP063 | PA0141 → PA0140 | 4072.2 / 4072.2 | 4153.6 / 4153.6 | PA0140 4080.7/4; PA0141 4072.2/3 | PA0140 4080.7/4; PA0141 4072.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 28 | PA0445>EXP070 | PA0155 → PA0156 | 1933.7 / 1901.2 | 1972.4 / 1939.2 | PA0155 1944.2/2; PA0156 1933.7/3 | PA0155 1901.2/4; PA0156 1933.7/3 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 29 | PA0445>EXP098 | PA0220 → PA0219 | 3773.7 / 3773.7 | 3849.2 / 3849.2 | PA0219 3774.2/4; PA0220 3773.7/3 | PA0219 3774.2/4; PA0220 3773.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 30 | PA0445>EXP117 | PA0260 → PA0261 | 1327.7 / 1327.7 | 1354.3 / 1354.3 | PA0260 1334.2/2; PA0261 1327.7/3 | PA0261 1327.7/3 | A: PA antigo saiu do limite 1,02 |
| 31 | PA0445>EXP139 | PA0319 → PA0318 | 3039.2 / 3039.2 | 3100.0 / 3100.0 | PA0318 3039.2/4; PA0319 3099.2/3 | PA0318 3039.2/4; PA0319 3099.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 32 | PA0445>EXP142 | PA0326 → PA0325 | 3685.2 / 3685.2 | 3758.9 / 3758.9 | PA0325 3733.7/4; PA0326 3685.2/3 | PA0325 3733.7/4; PA0326 3685.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 33 | PA0445>EXP169 | PA0394 → PA0393 | 3333.2 / 3333.2 | 3399.9 / 3399.9 | PA0393 3387.0/4; PA0394 3333.2/3 | PA0393 3387.0/4; PA0394 3333.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 34 | PA0445>EXP179 | PA0418 → PA0417 | 4021.2 / 4021.2 | 4101.6 / 4101.6 | PA0417 4023.2/4; PA0418 4021.2/3 | PA0417 4023.2/4; PA0418 4021.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 35 | PA0445>EXP198 | PA0466 → PA0465 | 3898.2 / 3898.2 | 3976.2 / 3976.2 | PA0465 3907.2/4; PA0466 3898.2/3 | PA0465 3907.2/4; PA0466 3898.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 36 | PA0445>EXP204 | PA0485 → PA0484 | 3773.7 / 3773.7 | 3849.2 / 3849.2 | PA0484 3787.0/4; PA0485 3773.7/3 | PA0484 3787.0/4; PA0485 3773.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 37 | PA0445>EXP219 | PA0519 → PA0518 | 3942.2 / 3942.2 | 4021.0 / 4021.0 | PA0518 3979.7/4; PA0519 3942.2/3 | PA0518 3979.7/4; PA0519 3942.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 38 | PA0445>EXP223 | PA0532 → PA0531 | 3119.7 / 3119.7 | 3182.1 / 3182.1 | PA0531 3119.7/4; PA0532 3120.2/3 | PA0531 3119.7/4; PA0532 3120.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 39 | PA0445>EXP238 | PA0570 → PA0569 | 2865.7 / 2865.7 | 2923.0 / 2923.0 | PA0569 2865.7/4; PA0570 2886.2/3 | PA0569 2865.7/4; PA0570 2886.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 40 | PA0445>EXP251 | PA0609 → PA0608 | 4072.2 / 4072.2 | 4153.6 / 4153.6 | PA0608 4117.7/4; PA0609 4072.2/3 | PA0608 4117.7/4; PA0609 4072.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 41 | PA0445>EXP255 | PA0617 → PA0616 | 3025.7 / 3025.7 | 3086.2 / 3086.2 | PA0616 3072.7/4; PA0617 3025.7/3 | PA0616 3072.7/4; PA0617 3025.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 42 | PA0445>EXP282 | PA0681 → PA0680 | 3293.2 / 3293.2 | 3359.1 / 3359.1 | PA0680 3293.2/4; PA0681 3333.2/3 | PA0680 3293.2/4; PA0681 3333.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 43 | PA0445>EXP297 | PA0715 → PA0714 | 3507.2 / 3507.2 | 3577.3 / 3577.3 | PA0714 3507.2/4; PA0715 3573.7/3 | PA0714 3507.2/4; PA0715 3573.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 44 | PA0445>EXP324 | PA0780 → PA0781 | 4239.7 / 4239.7 | 4324.5 / 4324.5 | PA0780 4285.2/3; PA0781 4239.7/4 | PA0780 4285.2/5; PA0781 4239.7/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 45 | PA0445>EXP326 | PA0784 → PA0783 | 3025.7 / 3025.7 | 3086.2 / 3086.2 | PA0783 3039.2/4; PA0784 3025.7/3 | PA0783 3039.2/4; PA0784 3025.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 46 | PA0445>EXP362 | PA0863 → PA0862 | 3233.2 / 3233.2 | 3297.9 / 3297.9 | PA0862 3293.2/4; PA0863 3233.2/3 | PA0862 3293.2/4; PA0863 3233.2/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 47 | PA0445>EXP369 | PA0878 → PA0877 | 3333.7 / 3333.7 | 3400.4 / 3400.4 | PA0877 3333.7/4; PA0878 3360.7/3 | PA0877 3333.7/4; PA0878 3360.7/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 48 | PA0519>EXP013 | PA0028 → PA0027 | 4153.0 / 4153.0 | 4236.1 / 4236.1 | PA0027 4211.2/3; PA0028 4153.0/2 | PA0027 4211.2/3; PA0028 4153.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 49 | PA0519>EXP081 | PA0179 → PA0178 | 3350.5 / 3350.5 | 3417.5 / 3417.5 | PA0178 3372.2/3; PA0179 3350.5/2 | PA0178 3372.2/3; PA0179 3350.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 50 | PA0519>EXP152 | PA0349 → PA0346 | 3612.5 / 3612.5 | 3684.8 / 3684.8 | PA0346 3641.2/3; PA0347 3612.5/2; PA0348 3641.2/3; PA0349 3612.5/2 | PA0346 3641.2/3; PA0347 3612.5/4; PA0348 3641.2/3; PA0349 3612.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 51 | PA0519>EXP178 | PA0415 → PA0414 | 3144.0 / 3144.0 | 3206.9 / 3206.9 | PA0414 3144.0/3; PA0415 3199.5/2 | PA0414 3144.0/3; PA0415 3199.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 52 | PA0519>EXP182 | PA0426 → PA0429 | 3276.5 / 3276.5 | 3342.0 / 3342.0 | PA0426 3276.5/1; PA0429 3322.5/2 | PA0426 3276.5/3; PA0429 3322.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 53 | PA0519>EXP261 | PA0630 → PA0631 | 2351.5 / 2351.5 | 2398.5 / 2398.5 | PA0630 2376.8/1; PA0631 2351.5/2 | PA0631 2351.5/2 | A: PA antigo saiu do limite 1,02 |
| 54 | PA0519>EXP340 | PA0816 → PA0815 | 3576.5 / 3576.5 | 3648.0 / 3648.0 | PA0815 3618.5/3; PA0816 3576.5/2 | PA0815 3618.5/3; PA0816 3576.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 55 | PA0593>EXP001 | PA0002 → PA0001 | 1648.7 / 1691.7 | 1681.7 / 1725.5 | PA0001 1648.7/2; PA0002 1662.0/1 | PA0001 1691.7/2 | A: PA antigo saiu do limite 1,02 |
| 56 | PA0593>EXP070 | PA0156 → PA0155 | 126.0 / 136.5 | 128.5 / 139.2 | PA0156 126.0/1 | PA0155 136.5/0 | A: PA antigo saiu do limite 1,02 |
| 57 | PA0593>EXP081 | PA0179 → PA0178 | 1307.0 / 1285.7 | 1333.1 / 1311.4 | PA0178 1328.7/2; PA0179 1307.0/1 | PA0178 1285.7/2 | A: PA antigo saiu do limite 1,02 |
| 58 | PA0593>EXP136 | PA0310 → PA0309 | 1084.0 / 1123.0 | 1105.7 / 1145.5 | PA0310 1084.0/1 | PA0309 1123.0/4 | A: PA antigo saiu do limite 1,02 |
| 59 | PA0593>EXP152 | PA0349 → PA0348 | 1569.0 / 1554.7 | 1600.4 / 1585.8 | PA0346 1597.7/2; PA0347 1569.0/1; PA0348 1597.7/2; PA0349 1569.0/1 | PA0346 1554.7/2; PA0348 1554.7/2 | A: PA antigo saiu do limite 1,02 |
| 60 | PA0593>EXP201 | PA0476 → PA0473 | 439.0 / 482.0 | 447.8 / 491.6 | PA0473 439.0/2; PA0476 439.0/2 | PA0473 482.0/2; PA0476 482.0/2 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 61 | PA0593>EXP277 | PA0667 → PA0668 | 858.0 / 815.0 | 875.2 / 831.3 | PA0667 869.0/1; PA0668 858.0/2 | PA0668 815.0/2 | A: PA antigo saiu do limite 1,02 |
| 62 | PA0593>EXP279 | PA0672 → PA0674 | 979.5 / 1022.5 | 999.1 / 1043.0 | PA0672 979.5/2 | PA0672 1022.5/2; PA0674 1042.5/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 63 | PA0593>EXP300 | PA0722 → PA0723 | 1489.0 / 1532.0 | 1518.8 / 1562.6 | PA0722 1489.0/2 | PA0722 1532.0/2; PA0723 1562.5/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 64 | PA0593>EXP323 | PA0779 → PA0778 | 1578.2 / 1535.2 | 1609.8 / 1565.9 | PA0778 1578.2/2; PA0779 1601.5/1 | PA0778 1535.2/4; PA0779 1558.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 65 | PA0593>EXP324 | PA0780 → PA0781 | 2341.0 / 2384.0 | 2387.8 / 2431.7 | PA0780 2386.5/1; PA0781 2341.0/2 | PA0781 2384.0/2 | A: PA antigo saiu do limite 1,02 |
| 66 | PA0593>EXP364 | PA0868 → PA0867 | 1543.0 / 1586.0 | 1573.9 / 1617.7 | PA0867 1543.0/2; PA0868 1557.0/1 | PA0867 1586.0/2 | A: PA antigo saiu do limite 1,02 |
| 67 | PA0593>EXP369 | PA0878 → PA0877 | 1435.0 / 1478.0 | 1463.7 / 1507.6 | PA0877 1435.0/2; PA0878 1462.0/1 | PA0877 1478.0/2 | A: PA antigo saiu do limite 1,02 |
| 68 | PA0667>EXP097 | PA0216 → PA0217 | 345.0 / 355.0 | 351.9 / 362.1 | PA0216 345.0/1 | PA0217 355.0/0 | A: PA antigo saiu do limite 1,02 |
| 69 | PA0667>EXP116 | PA0259 → PA0258 | 1427.0 / 1535.0 | 1455.5 / 1565.7 | PA0259 1427.0/2 | PA0258 1551.0/1; PA0259 1535.0/2 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 70 | PA0667>EXP133 | PA0300 → PA0302 | 1601.0 / 1682.5 | 1633.0 / 1716.2 | PA0300 1601.0/2 | PA0300 1709.0/2; PA0302 1682.5/1 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 71 | PA0667>EXP201 | PA0473 → PA0476 | 1308.0 / 1308.0 | 1334.2 / 1334.2 | PA0473 1308.0/1; PA0475 1324.5/2; PA0476 1308.0/1; PA0478 1324.5/2 | PA0473 1308.0/1; PA0475 1324.5/2; PA0476 1308.0/1; PA0478 1324.5/2 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 72 | PA0667>EXP205 | PA0486 → PA0487 | 2261.7 / 2306.0 | 2306.9 / 2352.1 | PA0486 2261.7/1; PA0487 2306.0/4 | PA0487 2306.0/4 | A: PA antigo saiu do limite 1,02 |
| 73 | PA0667>EXP245 | PA0593 → PA0594 | 866.5 / 866.5 | 883.8 / 883.8 | PA0593 869.0/1; PA0594 866.5/2 | PA0594 866.5/2 | A: PA antigo saiu do limite 1,02 |
| 74 | PA0667>EXP287 | PA0692 → PA0690 | 1338.0 / 1446.0 | 1364.8 / 1474.9 | PA0692 1338.0/2 | PA0690 1463.0/1; PA0692 1446.0/2 | B: novo PA entrou no limite (Dmin subiu), com menos vias |
| 75 | PA0667>EXP291 | PA0702 → PA0701 | 1601.0 / 1638.0 | 1633.0 / 1670.8 | PA0702 1601.0/2 | PA0701 1638.0/1 | A: PA antigo saiu do limite 1,02 |
| 76 | PA0741>EXP070 | PA0155 → PA0156 | 2021.5 / 1989.0 | 2061.9 / 2028.8 | PA0155 2032.0/1; PA0156 2021.5/2 | PA0155 1989.0/3; PA0156 2021.5/2 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 77 | PA0741>EXP117 | PA0260 → PA0261 | 1415.5 / 1415.5 | 1443.8 / 1443.8 | PA0260 1422.0/1; PA0261 1415.5/2 | PA0261 1415.5/2 | A: PA antigo saiu do limite 1,02 |
| 78 | PA0741>EXP139 | PA0319 → PA0318 | 3127.0 / 3127.0 | 3189.5 / 3189.5 | PA0318 3127.0/3; PA0319 3187.0/2 | PA0318 3127.0/3; PA0319 3187.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 79 | PA0741>EXP147 | PA0337 → PA0336 | 2766.5 / 2766.5 | 2821.8 / 2821.8 | PA0336 2820.8/3; PA0337 2766.5/2 | PA0336 2820.8/3; PA0337 2766.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 80 | PA0741>EXP201 | PA0477 → PA0474 | 1869.5 / 1869.5 | 1906.9 / 1906.9 | PA0473 1869.5/3; PA0474 1886.0/2; PA0476 1869.5/3; PA0477 1886.0/2 | PA0473 1869.5/3; PA0474 1886.0/2; PA0476 1869.5/3; PA0477 1886.0/2 | E: empate exato (custo e vias) — desempate pela ordem do heap |
| 81 | PA0741>EXP238 | PA0570 → PA0569 | 2953.5 / 2953.5 | 3012.6 / 3012.6 | PA0569 2953.5/3; PA0570 2974.0/2 | PA0569 2953.5/3; PA0570 2974.0/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 82 | PA0741>EXP255 | PA0617 → PA0616 | 3113.5 / 3113.5 | 3175.8 / 3175.8 | PA0616 3160.5/3; PA0617 3113.5/2 | PA0616 3160.5/3; PA0617 3113.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 83 | PA0741>EXP326 | PA0784 → PA0783 | 3113.5 / 3113.5 | 3175.8 / 3175.8 | PA0783 3127.0/3; PA0784 3113.5/2 | PA0783 3127.0/3; PA0784 3113.5/4 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 84 | PA0815>EXP112 | PA0249 → PA0250 | 1782.5 / 1782.5 | 1818.2 / 1818.2 | PA0249 1787.0/2; PA0250 1782.5/3 | PA0250 1782.5/3 | A: PA antigo saiu do limite 1,02 |
| 85 | PA0815>EXP116 | PA0259 → PA0258 | 1178.0 / 1215.0 | 1201.6 / 1239.3 | PA0259 1178.0/3 | PA0258 1215.0/4 | A: PA antigo saiu do limite 1,02 |
| 86 | PA0815>EXP117 | PA0260 → PA0261 | 1004.0 / 1004.0 | 1024.1 / 1024.1 | PA0260 1010.5/2; PA0261 1004.0/3 | PA0261 1004.0/3 | A: PA antigo saiu do limite 1,02 |
| 87 | PA0815>EXP147 | PA0337 → PA0336 | 2355.0 / 2409.3 | 2402.1 / 2457.5 | PA0337 2355.0/3 | PA0336 2409.3/4 | A: PA antigo saiu do limite 1,02 |
| 88 | PA0815>EXP150 | PA0342 → PA0343 | 2381.0 / 2404.0 | 2428.6 / 2452.1 | PA0342 2381.0/2; PA0343 2404.0/4; PA0344 2382.0/3 | PA0343 2404.0/4; PA0344 2405.0/5 | A: PA antigo saiu do limite 1,02 |
| 89 | PA0815>EXP168 | PA0391 → PA0390 | 2245.0 / 2245.0 | 2289.9 / 2289.9 | PA0390 2245.0/4; PA0391 2277.0/3 | PA0390 2245.0/4 | A: PA antigo saiu do limite 1,02 |
| 90 | PA0815>EXP201 | PA0477 → PA0476 | 1458.0 / 1458.0 | 1487.2 / 1487.2 | PA0473 1458.0/4; PA0474 1474.5/3; PA0476 1458.0/4; PA0477 1474.5/3 | PA0473 1458.0/4; PA0474 1474.5/5; PA0476 1458.0/4; PA0477 1474.5/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 91 | PA0815>EXP238 | PA0570 → PA0569 | 2542.0 / 2542.0 | 2592.8 / 2592.8 | PA0569 2542.0/4; PA0570 2562.5/3 | PA0569 2542.0/4; PA0570 2562.5/5 | C: PA antigo só cabe no limite com mais vias; novo tem menos |
| 92 | PA0815>EXP249 | PA0602 → PA0603 | 1468.5 / 1478.5 | 1497.9 / 1508.1 | PA0602 1468.5/2; PA0603 1478.5/3 | PA0603 1478.5/3 | A: PA antigo saiu do limite 1,02 |
| 93 | PA0815>EXP254 | PA0613 → PA0614 | 2381.0 / 2404.0 | 2428.6 / 2452.1 | PA0613 2381.0/2; PA0614 2404.0/4 | PA0614 2404.0/4 | A: PA antigo saiu do limite 1,02 |
| 94 | PA0815>EXP255 | PA0617 → PA0616 | 2702.0 / 2749.0 | 2756.0 / 2804.0 | PA0616 2749.0/4; PA0617 2702.0/3 | PA0616 2749.0/4 | A: PA antigo saiu do limite 1,02 |
| 95 | PA0815>EXP326 | PA0784 → PA0783 | 2702.0 / 2715.5 | 2756.0 / 2769.8 | PA0783 2715.5/4; PA0784 2702.0/3 | PA0783 2715.5/4 | A: PA antigo saiu do limite 1,02 |

## [M3.2.3B — correção pré-apresentação] Coerência mapa ↔ checkpoint ↔ instrução nas fronteiras do lote — 2026-10-01

### O que foi implementado
- `lib/domain/routing/route_physical_path.dart` (novo): `RoutePhysicalPath`,
  o percurso físico de uma rota (nós + traçado das arestas exatas do plano,
  em coordenada de domínio). É a fonte única do desenho da linha, do ponto
  físico de cada decisão e do sentido da curva.
- `RouteInstructionGenerator`: a curva de cada mudança de via vem de
  `RoutePhysicalPath.turnAt`; cada checkpoint ganhou `decisionPoint`
  (`RouteCheckpoint`, campo opcional), o ponto físico da decisão.
- `RouteMapGeometry`: desenha o mesmo percurso físico.
- `turn_direction.dart`: removido o classificador heurístico
  `classifyTurnAlongEdges` (descartava segmentos sem mudar checkpoint nem
  desenho, e era assimétrico com traçado dos dois lados). Fica
  `classifyTurnVectors`, a mesma fórmula do `classifyTurn` sobre vetores.

### Decisões técnicas e por quê
- **Causa raiz:** nas fronteiras do lote (O, e em menor escala N e G) um
  único nó lógico representa um cruzamento cujo ponto físico está em
  outro lugar (O em y 1826; a Rua 7 × Avenida O física é na faixa, y 1880).
  A rota que chega pela avenida do lado da faixa tinha de subir até o nó e
  descer de volta pela perna de traçado. O desenho mostrava esse
  vai-e-volta, o checkpoint ficava no nó e a curva era "corrigida" à parte.
- **Correção definitiva (fora de hoje):** mover O para a faixa, o que
  arrasta a Rua 7 leste (M3.2.3C) e exige reaplicar o manifesto (proibido
  nesta intervenção). Não feito.
- **Correção mínima adotada (só código, genérica):**
  1. onde o percurso volta exatamente sobre a própria linha **e um dos
     segmentos é de traçado**, o trecho sobreposto é removido — ninguém o
     anda — e o nó passa a estar, fisicamente, no ponto da curva;
  2. se o percurso atravessa um nó de decisão em linha reta e a curva
     física está numa perna de traçado contígua, o ponto de decisão é essa
     curva (a mais próxima; empate = o próprio nó, sem lado);
  3. a curva é classificada **nesse ponto**, com os segmentos que chegam e
     saem dele no percurso desenhado.

  A rota inversa produz o mesmo percurso invertido, então o ponto de
  decisão é o mesmo e esquerda/direita se espelham por construção.
- Topologia, checkpoints (nós), pesos e roteamento **não mudaram**.
  Retornos só entre nós (padrão de acesso PA → cruzamento → PA, anterior ao
  traçado) não são tocados: sem traçado, tudo é exatamente como antes.

### Como testar
`flutter test test/domain/routing/route_physical_path_test.dart
test/domain/map/rua7_central_real_base_test.dart`; suíte completa com
`flutter test`.

### Resultados dos testes
- `flutter test` 721/721; `flutter analyze` sem issues; Python M2
  histórico 221/221; campanha 41/41 (só em cópias); `git diff --check`
  limpo.
- Varredura das 4.452 rotas: digest `c69960a0…` inalterado (mesmos
  caminhos, custos e destinos); instruções e checkpoints idênticos aos de
  antes desta correção em todas as 4.452. Nas 3.799 rotas com as mesmas
  arestas do M3.2.3A, instruções idênticas às do M3.2.3A.
- Retornos sobre perna de traçado no percurso físico: 21 → 0 (O 18,
  N 2, G 1). Restam 22 retornos só entre nós (padrão de acesso, nenhum em
  ponto de traçado; inclui K).
- Ponto físico de decisão ≠ posição do nó só em Rua 7 × G (→ 1030,1869;
  15 rotas da varredura), × N (→ 2135,1880; 5) e × O (→ 2276,1880; 31).
- PA0667 → HUB.ME e PA0593 → BONO HOME: a linha não passa por O
  (y 1826); curva, checkpoint e linha no mesmo ponto (2276,1880); rota
  inversa espelhada. 5L: frases, PA0207 e custo 1600,7 inalterados.

### Problemas encontrados e como foram resolvidos
A auditoria (Codex) mostrou que o classificador anterior acertava o lado,
mas por descarte de segmentos sem refletir isso no desenho nem no
checkpoint, e era assimétrico com traçado dos dois lados. Substituído pela
representação única do percurso físico.

### Pendências / próximos passos
- O custo das rotas que viram em O pela avenida ainda inclui a perna
  topológica (até 2 × 54): só o reposicionamento de O (M3.2.3C) resolve.
- `campaign.py`: recover pode sobrescrever alteração externa observável e
  remover lock de operação ativa (achados do Codex) — pendentes.
- Diferença 52 × 49 casos do classificador literal: não reconciliada.
- CLAUDE.md §8 (peso = L1 entre pontas) a corrigir.
- Revisão do Codex e teste físico.

## [M3 — UI da pré-apresentação] Telas no padrão da referência visual — 2026-10-01

### O que foi implementado
Redesenho das seis telas do fluxo a partir da imagem de referência (Home,
seleção de origem, seleção de destino, rota recomendada, navegação e
chegada), mantendo toda a lógica funcional: `NavigationSessionController`,
`CheckpointSession`, roteamento, instruções e checkpoints não mudaram.

- **App em abas** (`lib/features/shell/app_shell.dart`, novo): barra inferior
  Início / Mapa / Expositores / Mais. A aba Início tem navegação própria
  (origem e destino abrem com a barra visível); rota, navegação e chegada
  abrem em tela cheia. `AppBootScreen` passa a abrir o `AppShell`.
- **Home** (tela 1): cabeçalho azul com a marca, slogan e a busca "Para onde
  você quer ir?"; atalhos Expositores / Ruas e avenidas / Pontos de
  interesse (começam a rota com a aba de destino correspondente); cartão com
  a planta real da feira, que abre a aba Mapa.
- **Origem** (tela 2): "De onde você vai começar?", três cartões (Expositor,
  Rua ou Avenida, Ponto de interesse) — mesmos caminhos de antes.
- **Destino** (tela 3): abas Expositores / Ruas e Avenidas / POIs, busca por
  nome ou código, cartões com selo de iniciais e código (EXP094). Ruas e
  Avenidas oferece os 165 cruzamentos reais como destino (o serviço de rota
  já aceitava cruzamento).
- **Rota recomendada** (tela 4): cartões Origem/Destino com "×" para trocar,
  resumo (vias, mudanças de via, instruções, checkpoints), mapa com pino de
  origem, pino de destino e pontos de checkpoint, botões redondos (camadas,
  centralizar no destino, enquadrar a rota) e instruções numeradas.
- **Navegação** (tela 5): cabeçalho escuro com ícone da manobra, instrução,
  próximo checkpoint e botão de som; mapa com marcador no último checkpoint
  confirmado; cartão "2 de 3", etapas restantes, barra por etapa e "Cheguei
  aqui".
- **Chegada** (tela 6): "Você chegou a", nome e código, lado do stand,
  "Finalizar rota", "Nova rota" e "Ver detalhes do expositor".
- **Novos:** aba Mais (sobre / como funciona), aba Expositores e tela de
  detalhes do expositor; `InstructionVoice` (TTS, pacote `flutter_tts`,
  consulta ao serviço de TTS declarada no `AndroidManifest`);
  `RecommendedRouteFound.arrivalStandSide` e
  `RouteInstructionRenderer.arrivalStandSide` (o lado que a frase final
  afirma); `PlaceCatalog.expositorDetails`; `ExpoMapView` com marcadores de
  rota, botões redondos, camada de corredores e `ExpoMapController`.

### Decisões técnicas e por quê
Elementos da referência que contrariam o `CLAUDE.md` foram decididos pelo
autor antes da implementação:
- **Distância e tempo** ("1,6 km ~22 min", "120 m", "1,2 km restantes")
  substituídos por dados reais: vias, mudanças de via, instruções,
  checkpoints, "2 de 3" e etapas restantes, com barra de progresso por etapa
  (§7.1, §11.1, §14).
- **Marcador azul de posição** fixo no último checkpoint confirmado — nunca
  posição detectada; só se move com "Cheguei aqui" (§11.1).
- **Fotos e logos**: a base não tem; nenhuma imagem inventada. Home usa a
  planta real; a lista usa selo com iniciais; a chegada não tem foto.
- **Ícone de som** mantido e funcional (leitura em voz alta da instrução
  atual e da chegada — o mesmo texto da tela). Aba **Mais** com conteúdo
  real. **Ver detalhes do expositor** só aparece com catálogo carregado e
  mostra só dados reais (nome, código, categoria, região, referência).
  Nenhum botão sem função.
- O lado do stand na chegada vem da mesma regra da frase final (extraída do
  renderizador), nunca de leitura do texto.
- "Voltar uma etapa" foi mantido (discreto) para corrigir confirmação
  acidental, embora não apareça na imagem.
- Em tela baixa (aparelho pequeno ou fonte ampliada) a rota recomendada usa
  um modo compacto (mapa em altura fixa e instruções roláveis, ação
  principal fixa) — sem isso o mapa ficava sem altura e o `InteractiveViewer`
  falhava (escala mínima zero).

### Como testar
`flutter analyze` e `flutter test`; os testes de interface ficam em
`test/features/` (novo: `test/features/shell/app_shell_test.dart`).

### Resultados dos testes
`flutter analyze` sem issues; `flutter test` 737/737; `git diff --check`
limpo. Base espacial inalterada (`campaign status` = APLICADO).

### Problemas encontrados e como foram resolvidos
- Estouro de layout com fonte ampliada na busca da Home e na rota
  recomendada — corrigidos (texto com reticências; modo compacto).
- Testes de interface antigos (36) dependiam de textos e componentes da UI
  anterior ("Onde você está?", "Etapa 1 de 2", "Você chegou!", chips
  Todos/Banheiros/Outros locais, botões de zoom). Foram atualizados para a
  nova UI preservando as mesmas garantias funcionais (encaminhamento único,
  trava de seleção concorrente, autorização por identidade do checkpoint,
  encerramento explícito, ausência de distância/tempo).

### Pendências / próximos passos
- Teste visual no aparelho e revisão.
- Achados do Codex no `campaign.py` (recover) e CLAUDE.md §8 continuam
  pendentes.

## [M3 — UI, segunda rodada] Nova arquitetura de navegação: Início | Minha feira | Expositores | Mais — 2026-10-01

### O que foi implementado
- **Barra inferior** (`lib/features/shell/app_shell.dart`): Início | Minha
  feira | Expositores | Mais. A aba Mapa saiu da barra; o mapa (sem
  nenhuma alteração em `ExploreMapScreen`/`ExpoMapView`) abre pelo cartão
  "Explore a planta da feira" da Home e continua no centro da rota
  recomendada e da navegação.
- **Início**: cabeçalho azul-marinho, "Para onde você quer ir?", três
  atalhos e o cartão da planta real. Sem "Planeje sua visita".
- **Fluxo "destino primeiro"** a partir da Home (busca e atalhos):
  destino → "De onde você vai começar?" → rota recomendada → navegação
  (`lib/features/place_selection/route_flow.dart`). Os três modos reais de
  origem não mudaram; só a ordem das perguntas.
- **Minha feira** (`lib/features/minha_feira/`): Favoritos (filtros Todos /
  Expositores / Pontos de interesse), Minhas visitas (Planejados /
  Visitados, ordem por arrasto, marcar visitado, remover, adicionar
  expositor real) e Meus gastos (orçamento, gasto, restante, registros em
  expositor real ou categoria livre), mais o resumo com contadores.
- **Persistência local isolada** (`lib/data/user/minha_feira_store.dart`):
  arquivo SQLite próprio `expogo_usuario.db`, separado da base espacial
  (o banco da base é recriado a cada mudança de esquema; dado do usuário
  ali seria perdido). Tabelas `favoritos`, `visitas`, `gastos`,
  `preferencias`.
- **Expositores como descoberta**: busca por nome/código/categoria,
  categorias reais em carrossel, filtros Região (valores reais), Ordenar
  (nome A–Z, Z–A, código) e Quantidade (3, 5, 10, Todos); estrela de
  favorito; detalhes com "Adicionar às minhas visitas" e "Criar rota até
  aqui" (fluxo real de rota).
- **Mais**: Como funciona, Acessibilidade, Orientação por voz (chave
  guardada; a navegação começa com a voz ligada quando ativada) e Sobre.
- **Navegação**: vibração ao confirmar "Cheguei aqui". **Chegada**: favoritar
  e adicionar às visitas quando o destino é expositor.
- **Correção**: as telas em tela cheia (rota, navegação, chegada, detalhes)
  não enxergavam o app em abas — "Finalizar rota" e "Nova rota" não limpavam
  o fluxo da aba Início. O elo agora fica acima do Navigator
  (`ExpoGoAppScope` em `MaterialApp.builder`).

### Decisões técnicas e por quê
- Ordem destino → origem: o CLAUDE.md §11.1 tratava a inversão como decisão
  de UX em aberto; o autor a decidiu nesta rodada. A troca de origem ou
  destino a partir da rota volta à escolha correspondente (`/origem`,
  `/destino`).
- Categorias e regiões lidas dos dados (8 categorias, 10 regiões).
  "Cozinha" e "Móveis", da imagem de referência, não existem na base e não
  aparecem.
- Não implementados de propósito: "Otimizar ordem da visita" (exigiria
  algoritmo de múltiplos destinos), "Preferências" (sem conteúdo real),
  câmera/HUD da referência (fica para a etapa seguinte), fotos e logos
  (a base não tem).
- Núcleo intocado: CSVs, pesos, geometria, roteamento, `RoutePhysicalPath`,
  checkpoints e campanhas.

### Como testar
`flutter analyze`; `flutter test` (novos: `test/data/user/`,
`test/features/minha_feira/`, `test/features/expositores/`,
`test/features/shell/`).

### Resultados dos testes
`flutter analyze` sem issues; `flutter test` 752/752; `git diff --check`
limpo; hashes da base iguais à saída do M3.2.3B (`campaign status` =
APLICADO). Rota 3UD → 5L TREVISAN: PA0207 e as três frases exatas
(teste de base real).

### Problemas encontrados e como foram resolvidos
- Botão "Limpar filtros" numa linha estourava (o tema dá largura mínima
  infinita aos botões) — tamanho mínimo explícito.
- Itens da aba Mais dentro de cartão decorado escondiam o efeito de toque —
  `Material` próprio.

### Pendências / próximos passos
- Teste visual no aparelho.
- Câmera/HUD sobre a mesma sessão; otimização de ordem de visitas (futuro).
- Pendências técnicas anteriores (campaign.py recover, CLAUDE.md §8).

## [M3 — Estabilização F01–F07] Correções cirúrgicas pós-revisão da UI — 2026-10-02

### O que foi implementado
Sete achados de revisão externa corrigidos, sem mudança visual e sem tocar
no núcleo de navegação:

- **F01 — Voltar entre abas** (`lib/features/shell/app_shell.dart`):
  `_TabNavigator` recebe `active`; o `NavigatorPopHandler` usa
  `enabled: active` e o callback só recua a pilha se a aba estiver ativa.
- **F02 — gravações concorrentes** (`lib/data/user/minha_feira_store.dart`):
  toda gravação passa por uma fila única (`_write`), uma de cada vez, na
  ordem pedida; as decisões de "já existe?" (favoritar/desfavoritar,
  visita repetida) consultam o **banco**, dentro da fila, e não a cópia em
  memória. O erro de uma gravação volta para quem a pediu e não trava as
  seguintes.
- **F03 — ordem das visitas**: nova visita recebe `MAX(ordem) + 1` em vez
  de `quantidade de itens`.
- **F04 — voz** (`lib/features/route/instruction_voice.dart`): inicialização
  do motor de voz compartilhada (um único init); contador de geração —
  `stop()` e o novo `dispose()` invalidam falas pendentes, mesmo antes de
  o motor existir; a fala só sai se ainda for a mais recente. Motor
  injetável (`VoiceEngine`/`VoiceEngineFactory`) para teste. A tela de
  navegação descarta a própria voz ao sair. A deduplicação (`_lastSpoken`)
  foi mantida.
- **F05 — valores em reais**: `parseBrl` rejeita NaN e infinito e valida o
  valor **final em centavos** (0,001 → 0 centavo → recusado); o store
  recusa centavos ≤ 0 em `addExpense` e `setBudget`, sem gravar nada.
- **F06 — "Limpar filtros"** (`lib/features/expositores/expositores_screen.dart`):
  o campo de busca ganhou `TextEditingController`, esvaziado junto com os
  filtros.
- **F07 — gravação antes do armazenamento abrir**: política de
  **espera**. A gravação aguarda a abertura; se a abertura falhou, ou o
  store já foi fechado, falha com `MinhaFeiraUnavailableException` — não há
  mais retorno silencioso.

### Decisões técnicas e por quê
- **Fila serializada, não transação/upsert por operação.** Resolve de uma
  vez as três corridas (favorito, visita repetida, adicionar/remover) e
  mantém a ordem pedida pelo usuário. O `CHECK`/PK do SQLite continuam no
  esquema: nada foi escondido; só deixam de ser atingidos por corrida.
- **Sem migração.** A correção do F03 vale para bancos já existentes: as
  lacunas antigas em `ordem` continuam válidas, e o próximo valor é sempre
  maior que todos.
- **F07 por espera, e não rejeição imediata.** No app, o store é aberto no
  boot; um toque logo no início deve gravar, não falhar. A rejeição fica
  para o caso real de indisponibilidade.
- **Futures criados sob demanda.** O `Completer` de prontidão e a fila não
  são criados no construtor: um `Future` pertence à zona onde nasce, e nos
  widget tests o construtor roda na zona de tempo falso, o que travava as
  gravações feitas dentro de `runAsync` (ver Problemas).
- **Orçamento inválido** no diálogo continua sendo tratado como
  "cancelar" (`parseBrl` → `null`), sem mudança de interface.

### Como testar
```
flutter analyze
flutter test
flutter test test/features/shell/app_shell_back_test.dart
flutter test test/data/user/minha_feira_store_test.dart
flutter test test/features/route/instruction_voice_test.dart
flutter test test/features/expositores/expositores_discovery_test.dart
python -m unittest discover -s tool/approach_audit -p "test_*.py"
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
```

### Resultados dos testes
- `flutter analyze`: sem issues.
- `flutter test`: 772/772 (eram 752; 20 testes novos).
- Python: approach_audit 221/221 e geometry_campaign 41/41.
- Rota 3UD (P|PA0001, Rua 11) → 5L TREVISAN: aproximação P|PA0207, custo
  1600.7, mesmas três frases e mesmos checkpoints (testes de base real
  sem alteração).
- **Prova de regressão:** cada teste novo foi executado contra o código
  antigo, reconstituído temporariamente e restaurado em seguida:
  - F01: 2/2 falham;
  - F06: 1/1 falha;
  - F04: 4 de 6 falham;
  - store (F02, F03, F05, F07): 10 de 12 falham.

### Problemas encontrados e como foram resolvidos
- **Suíte travada.** A primeira execução completa não terminava. Com
  timeout por teste, o travamento apareceu em `minha_feira_screens_test`.
  Causa: fila e `Completer` eram criados no construtor do store, dentro da
  zona FakeAsync do widget test, e as continuações nunca rodavam dentro de
  `runAsync`. Correção: criá-los sob demanda.
- **Helper de leitura fechava o banco do store.** A abertura padrão do
  sqflite reaproveita a mesma instância; o teste passou a usar
  `singleInstance: false`.
- **Falha transitória no approach_audit.** Uma execução Python simultânea
  à suíte Flutter teve 1 falha; ao repetir isolada, 221/221. Nenhum
  arquivo Python ou de dados foi alterado.

### Pendências / próximos passos
- Validar no aparelho: Voltar entre abas e voz ligar/desligar durante a
  inicialização do TTS.
- Possível melhoria fora do escopo: avisar visualmente quando uma gravação
  falhar por indisponibilidade (hoje o erro chega ao chamador, sem UI
  própria).

## [M3 — Estabilização N01–N03] Falhas de gravação na interface e ciclo de vida de "Minha feira" — 2026-10-03

### O que foi implementado
Três achados da auditoria pós-F01–F07, sem mudar o visual nem o núcleo de
navegação:

- **N01 — falha de gravação na interface.** As exceções de gravação do
  `MinhaFeiraStore` escapavam dos callbacks como erro assíncrono não
  tratado. Agora:
  - novo helper `saveWithFeedback` (`lib/features/common/store_feedback.dart`)
    executa a gravação, captura só as falhas de persistência
    (`MinhaFeiraStoreException`) e mostra um SnackBar simples;
  - os 14 pontos que gravam passam por ele: favorito (estrela, chegada),
    adicionar visita (detalhes, chegada, Minhas visitas), reordenar,
    marcar visitado / voltar para planejados / remover, orçamento,
    adicionar gasto, remover gasto (botão e gesto) e orientação por voz;
  - o gesto de arrastar para remover gasto era otimista (o item sumia
    antes de gravar) e passou a usar `confirmDismiss`: só some se o banco
    removeu.
- **N02 — ciclo de vida do store** (`lib/data/user/minha_feira_store.dart`):
  - `load()` e `close()` são únicos (chamadas repetidas reaproveitam a
    mesma);
  - `close()` libera na hora quem esperava a abertura e não espera uma
    abertura em andamento;
  - uma abertura que termina depois do fechamento fecha a própria conexão
    e não publica nada (`isLoaded` continua `false`, ninguém é notificado);
  - depois de `dispose()`, nenhum `notifyListeners`;
  - nova família de exceções: `MinhaFeiraStoreException`, com
    `MinhaFeiraUnavailableException` e `MinhaFeiraWriteException` (esta
    envolve o `DatabaseException` da ação enfileirada).
- **N03 — teste da fila:** o teste antigo usava `valueCents: 0`, recusado
  antes de entrar na fila. O novo instala um gatilho SQL que faz o banco
  recusar um gasto específico; a falha acontece dentro da ação
  enfileirada.

### Decisões técnicas e por quê
- **Helper, não arquitetura nova.** Uma função de cerca de 20 linhas cobre
  todos os pontos.
  - O `ScaffoldMessenger` é obtido antes da espera, e o `context` não é
    usado depois dela; o aviso aparece mesmo que a tela já tenha saído.
  - Erros que não são de persistência (por exemplo, argumento inválido)
    seguem adiante de propósito, para não esconder erro de programação.
- **Sem estado otimista.** Favoritos e visitas já eram desenhados a partir
  do store. Numa falha, o store recarrega do banco e a tela mostra o que
  está gravado. A única exceção era o gesto de arrastar (corrigido).
- **Gravação aceita antes do fechamento é concluída.**
  - O `close` espera a fila, como já documentado.
  - Só falha a gravação que dependia de uma abertura que o fechamento
    tornou impossível.
- **Sem migração**, nenhum pacote novo, sem atrasos nem polling na
  produção.

### Como testar
```
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub test/data/user/minha_feira_store_test.dart
flutter test --no-pub test/features/minha_feira/minha_feira_store_failure_test.dart
python -m unittest discover -s tool/approach_audit -p "test_*.py"
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
```

### Resultados dos testes
- `flutter analyze`: sem issues.
- `flutter test`: 781/781 (eram 772; 9 testes novos, já descontado o teste
  substituído do N03).
- Python: approach_audit 221/221 e geometry_campaign 41/41.
- Rota 3UD → 5L: aproximação P|PA0207, custo 1600.7 (custo relativo, não
  metros); checkpoints e frases inalterados.
- **Prova de regressão** (código antigo reconstituído temporariamente e
  restaurado):
  - N01: os 4 testes de widget falham;
  - N02: os cenários A, B e C falham;
  - N03: com a fila envenenada, o novo teste falha.

### Problemas encontrados e como foram resolvidos
- **Store travava no teardown do teste.** A fila do store nascia na zona de
  tempo falso do widget test, e `runAsync(close)` esperava por ela na zona
  real. É um artefato do ambiente de teste (no app há uma só zona). O
  teste passou a fechar o store na mesma zona, esperando por condição.
- **Formatação fora do escopo.** Um `dart format lib/features` usado para
  reordenar imports reformatou cinco arquivos fora do escopo, só
  espaçamento:
  - `calibration_screen`, `navigation_screen` e `route_planner_screen`
    foram restaurados idênticos ao HEAD;
  - `app_boot_screen` e `explore_map_screen` foram reconstruídos a partir
    do HEAD mais as edições registradas das rodadas anteriores.

### Pendências / próximos passos
- Validar no aparelho a mensagem de falha (difícil de provocar de
  propósito fora dos testes).

## [M3 — Estabilização N04] Gravação concluída com falha na atualização do estado — 2026-10-04

### O que foi implementado
- `MinhaFeiraStore._write` (`lib/data/user/minha_feira_store.dart`) foi
  separado em duas fases:
  - **gravação**: a ação roda uma única vez;
  - **releitura do estado**.
- Antes, a releitura ficava num `finally`. Se ela falhasse, uma
  `DatabaseException` crua escapava do store, e o `saveWithFeedback` não a
  tratava.
- Nova exceção na hierarquia selada `MinhaFeiraStoreException`:
  `MinhaFeiraRefreshException`, que significa "gravou, mas não conseguiu
  reler".
- `_reload` passou a ser atômico: lê tudo primeiro e só então troca o
  estado em memória. Numa falha, o estado anterior fica inteiro, e nunca
  pela metade.
- `saveWithFeedback` (`lib/features/common/store_feedback.dart`) ganhou a
  mensagem "A alteração foi salva, mas não foi possível atualizar os dados
  na tela." Nenhum call site precisou mudar.

### Decisões técnicas e por quê
- **Três falhas distintas para a interface:**
  - armazenamento indisponível: nada foi tentado;
  - escrita recusada: nada foi gravado, e o visitante pode tentar de novo;
  - escrita concluída com falha na releitura: o dado **está** salvo. A
    mensagem diz isso e não manda repetir, porque repetir duplicaria um
    gasto.
- **Sem mascaramento.** Se a escrita falha e a releitura também, a falha
  da escrita continua sendo a principal, e a da releitura é descartada.
- **Sem nova tentativa automática.** A mutação nunca roda de novo; a
  próxima releitura bem-sucedida (na gravação seguinte) traz o dado.
  Assim não há laço de repetição.
- Erros de programação na ação continuam saindo intactos, com a pilha
  original.

### Como testar
```
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub test/data/user/minha_feira_store_test.dart --plain-name N04
flutter test --no-pub test/features/minha_feira/minha_feira_store_failure_test.dart
```
A falha de leitura é provocada de forma determinística: outra conexão
troca `preferencias` por uma view sobre uma tabela já removida. Ler essa
tabela falha, e gravar em `gastos` continua funcionando.

### Resultados dos testes
- `flutter analyze`: sem issues.
- `flutter test`: 785/785 (781 + 4 novos).
- Python: approach_audit 221/221 e geometry_campaign 41/41.
- Oráculo 3UD → 5L inalterado.
- **Prova de regressão:** com a releitura antiga (sem tratamento), os 4
  testes novos falham; o arquivo foi restaurado e conferido com `cmp`.

### Problemas encontrados e como foram resolvidos
- A releitura antiga também deixava o estado **meio atualizado**: os
  gastos eram trocados antes de a leitura das preferências falhar.
  Resolvido com a troca atômica do estado.

### Pendências / próximos passos
- Nenhuma.

## [Fase 5.1A] Correção espacial do Anexo Oeste (Rua 4 e Rua 5, Avenidas C a F) — 2026-10-04

### O que foi implementado
- **Campanha geométrica F5.1A** (`tool/geometry_campaign/lote_f51a.json`),
  aplicada pela ferramenta transacional sobre a base operacional pós-M2 +
  M3.2.3B. O delta:
  - 7 cruzamentos: Rua 5 em C, D e E, de y 2160 para 2230; Rua 4 em C, D,
    E e F, de 2380 para 2434;
  - 22 pontos de aproximação das próprias Ruas 4 e 5 no recorte
    (acompanham a via);
  - o Controle de acesso Sudoeste (`C|CTR003`), cadastrado na mesma
    coordenada de Rua 4 × Avenida F;
  - 60 pesos recalculados como L1 do percurso físico;
  - 6 traçados novos.
- **Transição entre as grades.** O cruzamento Rua 5 × Avenida F **não se
  move**: é onde a Rua 5 do salão principal (y 2160) encontra a Avenida F.
  A Rua 5 do anexo chega à Avenida F em y 2230 e sobe por ela, num degrau
  ortogonal com traçado `[[800, 2230]]`. É o mesmo princípio da Avenida G
  na M3.2.3B.
- **Extensões retrocompatíveis em `campaign.py`**, para campanhas
  encadeadas:
  - `geometria_herdada`;
  - `arestas_incidentes_peso_mantido`;
  - contagem opcional `controles`.
  O lote M3.2.3B continua se comportando igual (41/41).
- **Novos arquivos:**
  - `gerar_lote_f51a.py`: gera o manifesto a partir das decisões
    primárias; só lê CSVs;
  - `validar_planta.py`: conferência local contra a PNG, opcional;
  - `test_campaign_f51a.py`: 43 testes;
  - `test/domain/map/anexo_oeste_real_base_test.dart`: 16 testes, incluindo
    o novo oráculo de rota;
  - regiões medidas do anexo em `test/support/planta_oracle.dart`.

### Decisões técnicas e por quê
- **Eixos medidos, não deslocamentos aplicados às cegas.** Faixas
  horizontais livres de estande, idênticas nas três faixas C–D, D–E e E–F:
  - Rua 5: y 2218–2242 (eixo 2230);
  - Rua 4: y 2418–2451 (eixo 2434,5, arredondado para 2434 porque os
    pesos de CORREDOR são inteiros);
  - Rua 6 (2041) e Rua 3 (2552) já coincidiam e não entram no lote;
  - as colunas livres das avenidas confirmam C 387, D 510, E 649 e F 800:
    nenhuma avenida se move.
  A auditoria tinha estimado +58 e +38; a medição direta deu +70 e +54.
- **CTR003 acompanha o cruzamento** porque está cadastrado nele (aresta
  PORTAO de comprimento zero). A ferramenta já recusa deixar para trás um nó
  coincidente. Nenhuma passagem física nova foi decidida.
- **Pesos fora da regra L1 mantidos.** E2059 (PORTAO) e E2117/E2118 (acessos
  do POI028, peso 1) não seguiam a regra L1 já na baseline. Corrigi-los
  está fora da fase; ficam declarados e com percurso obrigatoriamente
  ortogonal.
- **E0921 (PA0315, fora do escopo).** O trecho em y 2380 fica como estava;
  como o cruzamento F desce, a aresta ganha a perna vertical pela Avenida F
  (738 → 792). Sem ela, a aresta ficaria diagonal.
- **Testes antigos re-apontados, e não afrouxados.** O que fixava "base
  operacional = pós-M2 + M3.2.3B" passou a verificar a cadeia (o F5.1A
  revertido é exatamente a saída da M3.2.3B). O digest da varredura de
  4.452 rotas e as listas de arestas com traçado foram atualizados com
  histórico.

### Como testar
```
python tool/geometry_campaign/campaign.py status lote_f51a.json
python tool/geometry_campaign/campaign.py validate lote_f51a.json
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
python -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py --detalhe   # só com a planta local
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub test/domain/map/anexo_oeste_real_base_test.dart
```

### Resultados dos testes
- `flutter analyze`: sem issues.
- `flutter test`: 801/801 (785 + 16).
- geometry_campaign: 84/84 (41 M3.2.3B + 43 F5.1A; sem a planta, 2 pulados).
- approach_audit: 221/221.
- **Contra a planta:**
  - arestas do recorte com trecho sobre estande: 34 de 51 → 0;
  - cruzamentos do recorte fora do eixo da rua: 8 → 0;
  - fora do recorte: o mesmo conjunto de 78 arestas, com os mesmos trechos
    (sem regressão);
  - nenhuma das 108 arestas incidentes do lote toca estande.
- **Oráculo 3UD → 5L** inalterado: P|PA0207, 1600.7, mesmos checkpoints e
  frases.
- **Novo oráculo, BELA FLOR (Avenida C) → HWJ:**
  - acesso P|PA0769, custo 523,7 (era 453,7);
  - frases "Siga pela Avenida C até a Rua 5." e "Vire à esquerda e siga
    pela Rua 5 até HWJ. O stand fica à sua direita.";
  - a linha passa de y 2160 (por dentro dos stands) para y 2230 (no
    corredor).
- **Varredura de 4.452 rotas:** 1.121 linhas mudam, todas explicadas por
  arestas re-pesadas pelo lote; nenhuma sem explicação.
  - 985 só nos pesos individuais;
  - 49 com outra sequência: 38 em que o caminho antigo ficou mais caro, 2
    empates e 9 pelo critério de 1,02 × Dmin com menos mudanças de via;
  - 127 com outro custo e 41 com outro destino.
- **Prova:** com o F5.1A revertido na working tree, 7 testes do anexo
  falham; reaplicado, os hashes voltam aos do manifesto.

### Problemas encontrados e como foram resolvidos
- **A ferramenta não suportava uma segunda campanha** (supunha baseline sem
  traçado). Foi estendida com chaves opcionais, sem mudar o comportamento
  da M3.2.3B.
- **Testes que definiam a M3.2.3B por "qualquer aresta com traçado"**
  passaram a incluir o F5.1A por engano. Foram restritos às 8 arestas da
  M3.2.3B.
- **Formatação fora do escopo.** O `dart format` reflowou 3 linhas antigas
  do oráculo da planta; o arquivo foi reconstruído só com o acréscimo.

### Pendências / próximos passos
- **Fora do escopo, só registrados:**
  - ala leste (Ruas 4, 7, 8 e 15; Avenidas Q e R);
  - acessos longos PA0666/PA0786/PA0029 (Rua 6 sobre CROMUS) e PA0315
    (Rua 4, 738);
  - 6 arestas diagonais de POI/WC;
  - pesos de POI abaixo de L1.
- **Validação humana:** que o Controle de acesso Sudoeste pertence mesmo ao
  cruzamento Rua 4 × Avenida F (a planta não marca o portão).

## [Fase 5.1B] Correção espacial da Ala Leste — 2026-10-04

### O que foi implementado
- **Motivo.** As Ruas 8, 7 e 4 da Ala Leste usavam o y do salão principal,
  e não o eixo do corredor real da planta. Por isso, 75 dos 78 alertas de
  aresta sobre estande estavam ali.
- **Campanha F5.1B** (`tool/geometry_campaign/lote_f51b.json`, gerada por
  `gerar_lote_f51b.py`), encadeada M3.2.3B → F5.1A → F5.1B:
  - 13 cruzamentos:
    - Rua 8 × O/P/Q/R: 1665 → 1727;
    - Rua 7 × O/P/Q/R: 1826 → 1880;
    - Rua 4 × O/P/Q/R: 2380 → 2321;
    - Rua 15 × R: (2728, 413) → (2728, 540).
  - 50 pontos de aproximação: as ruas, os 13 pontos de avenida da quadra
    Rua 8–Rua 7 (1745,5 → 1803,5) e 5 protegidos.
  - O WC026.
  - 96 pesos recalculados.
  - Traçados: 5 novos (E0091, E0697, E0721, E0054, E0802), 1 redefinido
    (E0163) e 2 removidos (E0724, E1858).
- **Fronteiras com a Avenida N.** Rua 8 × N (1665) e Rua 7 × N (1869) não
  se movem; a passagem para o nível leste é feita por degrau ortogonal pela
  Avenida N.
- **Rua 15 Q–R.** O trecho passa pelo vão entre NIX HOUSE e CLEAN TECH
  (x 2681) até o nível da Rua 14. O cruzamento antigo ficava fora da parede
  do pavilhão. Rua 15 × R e Rua 14 × R continuam nós distintos, a 11
  unidades um do outro.
- **Extensão de `campaign.py`.** A ferramenta passou a aceitar
  `geometria_herdada_alterada`: redefinir ou remover traçado herdado com
  antes e depois verificados (apply exige o antes, revert exige o depois).
  Também ganhou `protegidos_movidos` e as contagens `pois`,
  `geometrias_redefinidas` e `geometrias_removidas`. M3.2.3B e F5.1A
  continuam reproduzíveis.
- **Testes novos:**
  - `test_campaign_f51b.py` (40);
  - `test/domain/map/ala_leste_real_base_test.dart` (25: oráculos A–D,
    Rua 15, ZEIN/INTERPONTE e invariantes);
  - regiões medidas da Ala Leste e da Rua 15 em `test/support/planta_oracle.dart`.

### Decisões técnicas e por quê
- **Eixos medidos na planta**, com a mesma faixa nas colunas O–P, P–Q e Q–R:
  - Rua 8: 1700–1755;
  - Rua 7: 1870–1903 (1880 por continuidade com a M3.2.3B);
  - Rua 4: 2299–2342.
  As avenidas já estavam dentro das colunas livres.
- **Validação humana:**
  - ZEIN é estande de esquina, com acesso pela Rua 4 e pela Avenida Q;
  - INTERPONTE tem acesso pela Rua 4 e direto pela Avenida R;
  - a passagem da Rua 15 pelo vão NIX/CLEAN foi confirmada.
  Os protegidos acompanham a malha sem mudar classificação; os acessos de
  esquina ficaram preservados (os pontos continuam empilhados nos
  cruzamentos, com peso 1).
- **Exceções de peso 1 / comprimento 0** (E0703, E0704, E1845, E1846)
  mantidas, como o PORTAO na F5.1A.
- **Os 27 REVIEW da Ala Leste** não foram tocados: a classificação deles é
  topológica e vai para a 5.1C.

### Como testar
```
python tool/geometry_campaign/campaign.py validate lote_f51b.json
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
python -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py --detalhe   # só com a planta local
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter analyze`: sem issues.
- `flutter test`: 826/826 (801 + 25).
- Campanhas: 124/124 (41 + 43 + 40).
- approach_audit: 221/221.
- **Planta:**
  - arestas sobre estande: 78 → 7 (3 da Rua 6 e 4 da Rua 16 P–Q, todas
    preexistentes e pendentes para a 5.1C; ver a correção da auditoria
    abaixo);
  - Ala Leste: 75 → 4;
  - pontos de aproximação sobre estande: 40 → 3 (Ala Leste: 37 → 0);
  - acessos sobre estande: 46 → 6;
  - nenhum alerta novo.
- **Varredura** (4.452 rotas): 883 linhas mudam; 220 com outra sequência,
  215 com outra sequência de vias, 319 com outro custo e 50 com outro acesso.
  Todas são explicadas por pesos re-pesados, pelo critério de 1,02 × Dmin
  com menos mudanças de via, ou por empates exatos. Não há rota com mais
  mudanças de via a custo igual, e a varredura é determinística.
- **Oráculos antigos** (3UD → 5L e BELA FLOR → HWJ) inalterados.
- **Novos oráculos:**
  - MIMO STYLE: Rua 7 em 1880; acesso PA0344, porque a rota pela Rua 7
    até PA0342 sai da tolerância;
  - MARÍLIA: virada em 1727;
  - PLASTSU: Rua 4 em 2321;
  - FULL FIT: degrau pela Avenida N.
- **Prova:** com a F5.1B revertida, 15 testes da Ala Leste falham;
  reaplicada, os hashes voltam aos do manifesto.

### Problemas encontrados e como foram resolvidos
- A ferramenta recusava alterar traçado herdado. Foi estendida com antes e
  depois explícitos, sem bypass.
- Os testes de integridade operacional da M3.2.3B e da F5.1A afirmavam
  "working tree = até a minha campanha". Foram re-apontados para a cadeia:
  as campanhas de cima são revertidas numa cópia.
- Os testes da M3.2.3B que fixavam valores mudados por decisão da F5.1B
  (cruzamento O, protegidos da Rua 4, E0163/E0724/E1858) foram atualizados
  com nota.

### Pendências / próximos passos (5.1C)
- 27 REVIEW da Ala Leste.
- PA0254 / PA0255 / PA0256 (CLEAN TECH).
- PA0029 / PA0315 / PA0666 / PA0786.
- Coluna F–G (ZOOP TOYS e outros).
- Nomes duplicados.
- Lados suspeitos.
- **Rua 16 P–Q** (E0139, E0464, E1503, E1850): divergência espacial
  preexistente identificada na planta, pendente de validação/correção.

### Correções da auditoria Codex (ressalva não bloqueante)
- **`protegidos_movidos` virou autorização obrigatória.** Antes era só
  registro: a auditoria removeu a chave de uma cópia do manifesto e a CLI
  aplicou mesmo assim os cinco movimentos protegidos.
  - Agora `campaign.py` (`check_protection_chain`, chamada em toda
    classificação: apply, revert, status, validate) lê os protegidos da
    campanha anterior (`baseline.campanha_anterior`) e os compara com o
    delta.
  - Todo protegido herdado continua protegido, com o mesmo snapshot, ou sai
    por entrada própria em `protegidos_movidos` (`id`, `y_antes`, `y_depois`,
    justificativa). O `y_antes` precisa ser igual ao snapshot herdado, e os
    dois valores iguais aos do delta.
  - O conjunto declarado é exatamente o dos protegidos herdados que o delta
    move: chave ausente, lista vazia, id faltando ou id extra são recusados.
  - Aresta protegida só sai da lista se o delta a tratar.
  - M3.2.3B e F5.1A não movem protegido e continuam sem declaração.
  - O gerador da F5.1B não subtrai mais "todos os movidos": compara os
    protegidos movidos com os cinco autorizados (PA0309, PA0205, PA0206,
    PA0778, PA0779; Rua 4, 2380 → 2321) e aborta em qualquer diferença.
  - O manifesto regenerado só ganhou `y_antes`/`y_depois` nas cinco
    declarações; os hashes de saída e os CSVs não mudaram.
  - 17 testes novos em `test_campaign_f51b.py` (classe `ProtegidosMovidos`)
    reproduzem o experimento pela CLI.
- **Rua 16 P–Q reclassificada.** Não é "toque aceitável": o segmento em
  y=291 atravessa o preenchimento de JMD II (x ~2505–2533, 29 px
  consecutivos). É divergência espacial preexistente identificada na planta,
  pendente de validação/correção em fase posterior; o corredor não foi
  validado fisicamente. Um teste prova só que ela já existia antes da F5.1B,
  não é tocada pelo lote e não foi agravada. Nada da Rua 16 foi alterado.
- **E0054 em `edge_geometry_import_test.dart`.** A asserção comparava só os
  x ([2681, 2681]) e não distinguia a ordem dos pontos. Agora compara a
  sequência completa de `EdgeGeometryPoint` no domínio e a projeção de volta
  na planta: (2681, 413) → (2681, 540).

### Correção da reauditoria Codex (ancestralidade)
- **Bypass encontrado.** `inherited_protection` só carregava a proteção da
  campanha anterior quando `baseline.campanha_anterior` estava declarada.
  Removendo esse campo e `protegidos_movidos` de uma cópia do manifesto
  F5.1B (hashes e movimentos intactos), status, validate, apply --write e
  revert --write aceitavam e moviam os cinco protegidos.
- **Regra nova (`check_ancestry`).** A ancestralidade é conferida pelos
  hashes, contra os manifestos conhecidos (`lote_*.json`).
  - Se a baseline é a saída de uma campanha conhecida, `campanha_anterior`
    é obrigatória e precisa ser exatamente essa campanha.
  - Sem o campo, a baseline precisa ser a `BASELINE_INICIAL` reconhecida
    pela ferramenta: pós-M2 (af1e402) com traçado só com cabeçalho, a raiz da
    M3.2.3B.
  - A regra roda em toda classificação, antes de qualquer escrita.
- **Por que uma âncora explícita.** Sem ela, apagar também o manifesto da
  anterior faria uma campanha encadeada parecer inicial. A constante é
  conferida em teste contra `lote_m323b.json` e contra a fixture pós-M2.
- **Testes.** Classe `Ancestralidade` em `test_campaign_f51b.py` (11):
  - o bypass do Codex nos quatro fluxos da CLI, com recusa e base byte a
    byte idêntica, sem journal nem lock;
  - omissão só de `campanha_anterior`;
  - anterior divergente;
  - baseline desconhecida sem anterior;
  - raiz declarando anterior;
  - controles da cadeia legítima.
- **Sem efeito espacial.** CSVs, manifestos e digest da varredura
  inalterados.

## [Fase 5.1B.1] Validação física da Ala Leste (teste no Android) — 2026-10-05

### O que foi implementado
- **Motivo.** O teste no Android reprovou o fechamento da F5.1B:
  - "Rua 15 × Avenida R" aparecia na altura da Rua 14;
  - os destinos de LP HOUSE, MAXEB e TT BRASIL terminavam do outro lado da
    Avenida R;
  - a TOP ÚTIL como origem começava na altura da MAXEB.
  A investigação (só leitura) achou as causas na planta.
- **Campanha F5.1B.1** (`lote_f51b1.json`, gerada por `gerar_lote_f51b1.py`),
  encadeada sobre a F5.1B:
  - **"Rua 15 × Avenida R" saiu da base.** Na planta, a Rua 15 termina na
    fachada oeste da CLEAN TECH e não cruza a Avenida R; a Avenida R ao norte
    da Rua 14 é uma faixa sem saída (só o PA0254). O nó e as 4 arestas que
    chegavam nele (E0054, E0802, E0286, E0799) foram removidos.
  - **Passagem NIX/CLEAN e junção da Rua 14:** o vão desemboca na Rua 14 em
    x 2681. O nó novo `X|Rua 14|Passagem NIX-CLEAN` é do tipo CRUZAMENTO só
    com a rua; o catálogo não o oferece e as instruções não o nomeiam. Ele
    se liga:
    - à Rua 15 × Q pelo vão (E2128, 225);
    - ao PA0255 (E2129, 138,0);
    - à Rua 14 dos dois lados, com a E0115 dividida em E2130 (87) e E2131
      (47);
    - aos acessos USUAL UTILIDADES (E2132) e CLEAN TECH Rua 14 (E2133).
  - **Lado da CLEAN TECH:** PA0254 "Oeste" → "Leste (voltado para a Avenida
    R)"; PA0255 "Norte" → "Oeste (voltado para a Rua 15)". A mudança vale em
    `nos.csv` e, igual, em `referencias_ponto.csv` (o quarto arquivo).
  - **Coluna a leste da Avenida R:** os pontos de rua de FU XING (PA0080,
    PA0081), LP HOUSE (PA0112), MAXEB (PA0123), TT BRASIL (PA0862), SAKÕES
    (PA0841) e RIO DE OURO (PA0378, PA0379) saem do trecho Q–R (x 2661) para
    o corredor a leste de R, em frente à fachada (x 2772/2773). A ligação de
    cada um com Rua × Q, que atravessava o cruzamento com R, foi removida.
  - **L&T:** a Rua 8 não continua a leste de R (a L&T ocupa y 1688–1760).
    O PA0783 vai ao fim da Rua 8, empilhado no cruzamento (E1854, peso 1), e
    o PA0784 vai para 1743,5. A F5.1B o tinha levado para a fachada da SAKÕES.
  - **Pontos de avenida:** TOP ÚTIL (PA0405/0406) e LP HOUSE (PA0113) para
    1251; MAXEB (PA0124) para 1322; ALLMIX (PA0681/0682) para 1343. Antes,
    todos estavam em 1304, o ponto médio do quarteirão.
  - **CLEAN TECH:** PA0255 na boca do vão (2681, 413); PA0256 no centro da
    fachada sul (2706, 551).
  - **Totais:**
    - pontos: 19 no delta (11 também mudam x; o PA0254 muda só o lado);
    - nós: 1 removido e 1 adicionado;
    - arestas: 16 removidas e 6 adicionadas;
    - 25 pesos recalculados e 2 traçados novos (E1049, E2128);
    - base final: 1.099 nós e 2.117 arestas (ACESSO 1.753, CORREDOR 293).
- **Ferramenta (`campaign.py`), extensão de topologia:**
  - `x_antes`/`x_depois` no nó;
  - `arestas_removidas`/`arestas_adicionadas` com a linha inteira do CSV
    (arquivo em ordem de id, revert byte a byte);
  - `desempilhados` (separar pontos que coincidiam exige declaração);
  - `arestas_empilhadas` (comprimento 0, peso 1);
  - `reverter_ate` (estado de qualquer campanha da cadeia, em memória);
  - `nos_removidos`/`nos_adicionados` (linha inteira; nó removido sem
    aresta restante, nó adicionado ligado por aresta adicionada);
  - `lado_antes`/`lado_depois` no nó, espelhados em `referencias_alteradas`.
    O `referencias_ponto.csv` entra nos hashes só da campanha que o declara;
  - `check_schema`: antes de qualquer escrita, a base resultante inteira
    passa pelo esquema do importador (tipos de nó e de aresta, sentidos,
    pesos, campos obrigatórios, extremos existentes). Linhas adicionadas
    fora do esquema já são recusadas no manifesto.
  M3.2.3B, F5.1A e F5.1B continuam idênticas.
- **Oráculo de fachada** (`validar_planta.py --fachadas`, `conferir_fachadas`):
  o ponto precisa encarar, na direção do `lado` cadastrado, um estande só
  do próprio expositor. O validador anterior só verificava se o ponto
  estava em cima de algum estande, e por isso o erro sistemático passou.
- **App:** as contagens esperadas da Fase 1
  (`base_espacial_validation.dart`) passam de ACESSO 1763 / total 2127 para
  1753 / 2117. É a primeira mudança de topologia da base. Roteador,
  instruções e UI não mudaram.

### Decisões técnicas e por quê
- **Nó de junção na saída da passagem.** A primeira versão (reprovada)
  dispensava esse nó, afirmando que nenhum caminho físico ficaria mais
  curto com ele. A afirmação estava errada. Contraexemplo da reauditoria:
  PA0255 → USUAL UTILIDADES.
  - Pela planta, o caminho vai de (2681, 413) a (2681, 551) e depois a
    (2661, 551), comprimento 158. Sem a junção, a base forçava 250, passando
    pela Avenida R.
  - O nó é do tipo CRUZAMENTO só com a rua, e não um tipo novo. O domínio
    já trata assim um conector: `CrossingReference` exige rua e avenida, e
    o catálogo ignora cruzamento sem as duas. Por isso o nó não aparece na
    seleção e as instruções não o nomeiam.
- **Remover o falso cruzamento, em vez de renomear.** Na planta não existe
  cruzamento Rua 15 × Avenida R. A faixa da Avenida R ao norte da Rua 14 só
  leva ao PA0254. Manter o nó, mesmo escondido, deixaria a modelagem
  enganosa.
- **Lado de fachada perpendicular à via.** O modelo de lado (`stand_side`)
  só afirma esquerda/direita para fachada paralela à via; nos outros casos
  devolve `null`.
  - O lado verdadeiro do PA0255 é "Oeste" (a Rua 15 termina na fachada),
    então o app diz a frase neutra "Siga pela Rua 15 até CLEAN TECH.".
  - Nenhum valor novo foi inventado.
- **Coordenadas derivadas, não digitadas.**
  - Caixas dos estandes e faixas dos corredores ficam no gerador; ponto de
    rua = centro da fachada × eixo do corredor; ponto de avenida = eixo ×
    centro da fachada.
  - O teste local mede de novo na planta (tolerância de 1 px da borda).
- **Coincidências restantes têm justificativa física:** duas fachadas se
  encaram no mesmo trecho com a mesma extensão (FU XING/LP HOUSE na Rua 10;
  MAXEB/TT BRASIL na Rua 9; TOP ÚTIL/LP HOUSE na Avenida R).
- **CLINK IMPORT (E1270)** fica fora: ainda passa por cima da Rua 13 × R,
  mas não estava entre os pontos autorizados.

### Como testar
```
python tool/geometry_campaign/campaign.py validate lote_f51b1.json
python tool/geometry_campaign/gerar_lote_f51b1.py
python -m unittest discover -s tool/geometry_campaign -p "test_*.py"
python -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py --fachadas --xmin 2594   # só com a planta local
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- **Campanhas:** 41 + 43 + 69 + 55 (F5.1B.1).
- **Flutter:** 842/842. Na Ala Leste, 16 testes novos:
  - Rua 15, passagem, junção, seleção e contraexemplo;
  - pontos junto ao estande certo;
  - texto de chegada sem lado falso, com roteador e renderer reais.
- **Varredura** (4.452 rotas): digest `b7159bfb…` → `0a9d5506…`. Mudam 118
  linhas, nenhuma fica sem rota e nenhuma ganha mudança de via a custo igual:
  - 75 usavam aresta removida;
  - 26 têm a mesma sequência com aresta re-pesada;
  - 3 tiveram o caminho antigo encarecido;
  - 2 estão dentro de 1,02 × Dmin com menos mudanças de via;
  - 12 são empates exatos sem aresta da campanha (ordem de exploração).

  Em 30 o ponto de destino muda:
  - 10 ficaram mais baratos;
  - 12 ficaram mais caros: o ponto antigo estava do lado errado da avenida
    ou tinha a ligação falsa com a Avenida Q;
  - 8 são empates exatos: NATALUZ (6) e BTC DECOR (1) na mesma coordenada,
    e HOME QUADROS (1) com mesmo custo e vias.

  Não é verdade que todas as chegadas ficaram "mais perto".
- **Oráculo de fachada** (faixa x ≥ 2594): antes, 9 conflitos de estande
  envolvendo os expositores do lote; depois, nenhum. Restam as pendências
  abaixo.
- **Planta:** nenhum alerta novo de aresta sobre estande; todos os
  percursos novos só em piso.

### Problemas encontrados e como foram resolvidos
- **Base rejeitada no boot.** As contagens fixas da Fase 1 reprovaram a
  base nova (2118 arestas) e derrubaram o boot. Atualizei a constante e os
  literais 2127/1763 dos testes.
- **Varredura "antes".** A base F5.1B não importava mais com a contagem
  nova. Gerei o despejo "antes" com as constantes antigas repostas
  temporariamente; o arquivo de validação voltou idêntico (hash conferido).
- **WC TERMINAL.** WC014, WC025 e WC026 deixaram de receber "até o fim da
  via": agora há fachadas de expositor entre o cruzamento e o banheiro, e a
  regra (inalterada) não confirma mais o fim da via. A frase cai no texto
  normal.
- **`dart format` em `planta_oracle.dart`** reformatou linhas existentes;
  foram restauradas.
- **`approach_audit`.** É a primeira campanha que muda a topologia lida pela
  auditoria.
  - A auditoria passou a entender a junção: cruzamento só com uma via não
    delimita trecho e é atravessado (`through_junctions`, `corridor_linked`).
    Com isso PA0416 e PA0256 continuam no trecho Q–R.
  - O teste da base oficial declara exatamente o que mudou
    (`F51B1_TOPOLOGIA`):
    - os 9 pontos da coluna leste mudam só de trecho, mantendo a classe M1;
    - PA0783 vira COERENTE_CRUZAMENTO;
    - PA0254 e PA0255 ficam além do último cruzamento da via e passam a
      SEM_EVIDENCIA (REVIEW); o lado deles é conferido no texto de chegada;
    - PA0812 (NIX HOUSE) passa de M2_VALIDAR a M1_INDETERMINADO, ainda em
      REVIEW.
  - A contagem de arestas foi para 2117.

### Correções da reauditoria Codex (bloqueantes da primeira versão)
- **CLEAN TECH com lado falso.** Com o roteador e o renderer reais, o app
  dizia "à sua direita" chegando de oeste pela Rua 15 (o estande fica à
  frente) e ao subir a Avenida R até o PA0254 (o estande fica à esquerda).
  - O `lado` vem de `referencias_ponto.csv` e alimenta o `stand_side`.
  - Agora fica "Leste" no PA0254 e "Oeste" no PA0255, com testes sobre o
    texto. Uma checagem genérica cobre as rotas de cada cruzamento até cada
    expositor do lote: se o texto afirma um lado, ele precisa ser o lado
    real do estande na planta.
- **"Rua 15 × Avenida R" oferecido como cruzamento.** O nó existia, era
  selecionável e aparecia nas instruções ("até Rua 15 × Avenida R"). Foi
  removido, e a junção da Rua 14 entrou no lugar como nó de circulação.
- **Validação semântica da campanha.** A reauditoria gravou tipo e sentido
  inválidos com hashes coerentes. Agora o manifesto e a base resultante
  passam pelo esquema do importador antes de qualquer escrita, com testes
  negativos pela CLI.
- **Documentação.** `CLAUDE.md` passou a citar 2.117 arestas. A explicação
  das chegadas da varredura foi corrigida (8 empates, não "todas mais
  perto"). A justificativa errada para dispensar o nó estrutural foi
  removida.

### Pendências / próximos passos (5.1C)
- NIX HOUSE (quarteirão Q–R): os pontos de rua PA0812/PA0813 estão no
  trecho P–Q, o mesmo padrão da coluna leste (REVIEW no `approach_audit`).
- A passagem usa a via "Rua 15": o texto diz "Siga pela Rua 15." ao descer
  o vão. Não é falso (a passagem continua a circulação da Rua 15), mas um
  nome próprio para a passagem fica para validação humana.
- E1270 (CLINK) atravessa a Rua 13 × R.
- Pontos sem fachada à frente: LILA HOME, BEST KAZA, JMD.
- 10 pares de pontos de avenida no ponto médio que encaram o mesmo estande
  (ANALENI/KI-CERÂMICA, ALUMINNI/RELOBRAZ, A5/PEDREIRA, CASART/XPERT,
  GIRA/TUUT, e quatro no quarteirão P–Q).
- No mapa inteiro, o oráculo lista 96 pontos sem fachada e 158 estandes
  disputados para triagem humana (há falsos positivos de estandes vizinhos
  sem borda escura).
- Pendências anteriores: 27 REVIEW, Rua 16 P–Q, coluna F–G, nomes
  duplicados.

## [Fase 5.1B.1 final] Passagem NIX/CLEAN com identidade própria, pontos junto à fachada e proveniência do APK — 2026-10-06

### O que foi implementado
- **Motivo.** A segunda investigação no Android (só leitura) achou defeitos
  reais que sobravam na F5.1B.1:
  - a descida do vão era anunciada como "Siga pela Rua 15." (a passagem não
    tinha identidade);
  - o PA0255 (CLEAN TECH, Rua 15) dependia de um empate frágil de custo:
    E0801 + E2129 = E2128 + E2129;
  - nos pontos de TOP ÚTIL, ALLMIX (eixo da Avenida R) e TT BRASIL (eixo da
    Rua 9), o pin parecia do stand vizinho.

  A mesma investigação mostrou que o APK do aparelho era o da F5.1B, e não o
  da versão em teste.
- **Campanha F5.1B.1 regenerada** (`gerar_lote_f51b1.py` →
  `lote_f51b1.json`), ainda encadeada sobre a F5.1B. Tudo está no
  manifesto (antes→depois, justificativa, hashes); nenhum CSV foi editado à
  mão.
  - **Passagem com identidade própria.** Dois nós estruturais mínimos, do
    tipo CRUZAMENTO só com a rua: não selecionáveis, não se passam por
    rua × avenida e as instruções não os nomeiam.
    - entrada `X|Rua 15|Passagem NIX-CLEAN` (2681, 413), no fim da Rua 15;
    - saída `X|Rua 14|Passagem NIX-CLEAN` (2681, 551), na Rua 14.

    Arestas:
    - E2128: Rua 15 × Q → entrada (Rua 15, 87);
    - **E2129: entrada → saída, via "Passagem entre NIX HOUSE e CLEAN
      TECH" (138, reta)**;
    - E2130/E2131: a Rua 14 Q–R dividida na saída (87 + 47);
    - E2132/E2133: acessos de USUAL UTILIDADES e CLEAN TECH (Rua 14);
    - E2134: PA0255 → entrada (5).
  - **PA0255** vai para x 2686, entre a entrada (2681) e a fachada oeste da
    CLEAN TECH (2691), ligado só à entrada. A E0801 (PA0255 → Rua 15 × Q)
    foi removida: passava pela entrada sem se ligar a ela.
  - **Junto à própria fachada** (`AJUSTE_FACHADA`, medido na planta). A
    folga é de 7 px, a mesma do eixo da Avenida R à coluna leste
    (2735 − 2728), sempre no piso:
    - PA0406 (TOP ÚTIL) e PA0682 (ALLMIX): x 2728 → 2705 (fachada 2698 + 7).
      Antes ficavam a 7 px da LP HOUSE/MAXEB e a 30/31 do próprio stand;
    - PA0862 (TT BRASIL): y 1411 → 1462 (fachada 1469 − 7). Antes ficava a
      58 dela e a 55 da MAXEB, coincidente com o PA0123.
    - Novos ganchos de chegada ortogonais (traçado de 1 ponto):
      E1102/E1103, E1652/E1653 e E2010.
  - **Totais:**
    - delta de 19 pontos (13 mudam x);
    - nós: 1 removido (Rua 15 × R) e 2 adicionados;
    - arestas: 17 removidas e 7 adicionadas;
    - 24 pesos recalculados e 6 traçados no lote.
    - base final:
      - 1.100 nós (CRUZAMENTO 166, dos quais 164 selecionáveis);
      - 2.117 arestas (ACESSO 1.752, CORREDOR 294);
      - 21 arestas com traçado.
- **Oráculo/auditoria** (`validar_planta.py`; triagem, não verdade absoluta):
  - `--ambiguidade` / `conferir_ambiguidade`: ponto mais perto do stand do
    outro lado do corredor do que do próprio, e empate em corredor largo;
  - `--semantica` / `conferir_semantica`:
    - curva > 45° dentro de uma aresta;
    - CORREDOR cujo nome não descreve a direção do trecho;
    - pontos coincidentes de expositores com fachadas opostas.
- **Proveniência do APK** (`conferir_apk.py`): compara o SHA-256 dos 4
  arquivos espaciais dentro do APK (`assets/flutter_assets/…`) com a saída
  do manifesto e com a working tree. `--adb` puxa o APK instalado no
  aparelho. A regra entrou no `CLAUDE.md` (§7.4) e no README da ferramenta.
- **App:** só a constante de aceite da Fase 1
  (`base_espacial_validation.dart`: 1.100 nós, CRUZAMENTO 166, ACESSO
  1.752, CORREDOR 294). Roteador, gerador de instruções e renderer não
  mudaram.
- **Testes:**
  - `test_campaign_f51b1.py`: topologia final, derivação, oráculo novo e
    proveniência;
  - `test_approach_audit.py`: contagens;
  - literais de contagem nos testes Dart;
  - `ala_leste_real_base_test.dart`: grupo da passagem reescrito e grupo
    novo com os casos A–I;
  - digest e histórico da varredura.

### Decisões técnicas e por quê
- **A passagem como via própria, e não como exceção no gerador.** O gerador
  já cria instrução em toda troca de via. Bastou dar à passagem o seu nome:
  a regra global "curva dentro da mesma via não gera instrução" e a
  tolerância 1,02 ficaram intactas, e nenhuma frase foi fixada no código. Os
  textos saem do pipeline real:
  - "Siga pela Rua 15."
  - "Vire à esquerda e siga pela Passagem entre NIX HOUSE e CLEAN TECH."
  - "Vire à direita e siga pela Rua 14 até USUAL UTILIDADES. O stand fica à
    sua esquerda."
- **Dois nós mínimos e não mais.** A entrada é necessária: sem ela, a
  passagem começaria no meio da E2128, e a troca Rua 15 → passagem não
  existiria no grafo. A saída já existia. Os dois seguem o padrão do
  conector de circulação (rua sem avenida), que o catálogo e o renderer já
  tratam.
- **PA0255 como ponto sem saída.** É a forma de não depender do empate. Com
  a E0801, o ponto do expositor era atalho entre a Rua 15 e a passagem
  (custos iguais, desempate pela ordem de exploração). Ligado só à entrada,
  nenhuma rota que atravessa a Rua 15 passa por ele (teste).
- **Caso A (Rua 15 × Q → Rua 14 × R) não passa pela passagem, e isso é
  correto.** Pela passagem o custo é 87 + 138 + 47 = 272; pela Avenida Q e
  Rua 14 é 138 + 87 + 47 = 272. É simetria de Manhattan. A passagem tem 2
  mudanças de via e a outra rota tem 1, e o roteador prefere menos mudanças.
  Forçar a passagem exigiria mudar a tolerância ou o critério, o que é
  proibido. A troca explícita Rua 15 → passagem → Rua 14 é testada com
  origem na própria Rua 15 (PA0255 → Rua 14 × R e PA0255 → USUAL).
- **Folga de 7 px.** Não é número arbitrário: é a distância já existente do
  eixo da Avenida R à fachada da coluna leste. LP HOUSE (PA0113) e MAXEB
  (PA0124) já ficavam a 7 px da própria fachada e funcionam como controle.
  Os pontos continuam dentro do piso (Avenida R 2700–2734; Rua 9 1357–1468).
- **Texto neutro na chegada a TT BRASIL/TOP ÚTIL/ALLMIX.** O último trecho
  agora aponta para a fachada (gancho). Por isso `stand_side` não afirma
  lado e a frase fica neutra ("até TT BRASIL." / "Fica depois da Rua 10.").
  É verdadeiro; antes havia a ambiguidade visual.
- **Triagem não edita a base.** Os achados preexistentes fora do escopo
  ficam como pendência para validação humana, com a lista fixada em teste.

### Como testar
```
python tool/geometry_campaign/gerar_lote_f51b1.py
python tool/geometry_campaign/campaign.py validate tool/geometry_campaign/lote_f51b1.json
python -W ignore -m unittest discover -s tool/geometry_campaign -p "test_campaign*.py"
python -W ignore -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py
python tool/geometry_campaign/validar_planta.py --fachadas [--xmin 2594]
python tool/geometry_campaign/validar_planta.py --ambiguidade [--xmin 2594]
python tool/geometry_campaign/validar_planta.py --semantica
python tool/geometry_campaign/conferir_apk.py [APK | --adb]
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- **Python:**
  - campanhas: 218/218 (M3.2.3B 41, F5.1A 43, F5.1B 69, F5.1B.1 65);
  - `approach_audit`: 221/221.
- **Flutter:** 851/851; `flutter analyze` sem achados.
- **Cadeia:**
  - F5.1B → apply → saída final;
  - final → revert → F5.1B byte a byte nos 4 arquivos;
  - gerador reproduz o manifesto; `validate` APLICADO.
- **Hashes finais (SHA-256):**
  - `nos.csv` 3a2b2fa6759c4c167cf3d4e68d0bceb2719fa868a4d8eb6db188d16d8245dec4
  - `arestas.csv` 6caffe003072666d4ec17114bba76aa482dec2b53ac5c7c1af2cb5bfbdfd6eb6
  - `arestas_geometria.csv` 3029f2c51c1abbf6471390e263dcb7dcb4abce513f63e1da100c93ea9f552ecb
  - `referencias_ponto.csv` 80ad526c340518c55f0d383781e85872778c5101a262845797e7dab295f9e0a5
- **Varredura** (4.452 rotas): digest `637ffcdd…`.
  - **Contra a F5.1B:** 112 linhas mudam:
    - 76 usavam aresta removida;
    - 25 só re-pesadas;
    - 3 com o caminho antigo mais caro;
    - 2 dentro de 1,02 × Dmin com menos mudanças de via;
    - 6 empates exatos.

    27 com outro destino: 22 porque a campanha moveu ou religou um ponto,
    e 5 empates exatos (NATALUZ, BTC DECOR, HOME QUADROS). Nenhuma fica sem
    rota, e nenhuma ganha mudança de via a custo igual.
  - **Contra a F5.1B.1 anterior:** 17 linhas:
    - 7 só re-pesadas (ganchos de fachada);
    - 2 usavam a E0801;
    - 8 empates exatos (4 + 1 com outro destino empatado).
  - A passagem (E2129) não aparece na varredura: as 12 origens ficam longe
    dela.
- **Casos A–I** (pipeline do app, origem da CLEAN TECH escolhida pela lista
  "Por qual lado você está?"):

  | Caso | Origem → destino | Resultado |
  |---|---|---|
  | A | Rua 15 × Q → Rua 14 × R | Avenida Q + Rua 14, 272, 1 mudança de via |
  | A | PA0255 → Rua 14 × R | Rua 15 → passagem → Rua 14, explícito |
  | B | Rua 15 × Q → CLEAN TECH | PA0255, 92, "Siga pela Rua 15 até CLEAN TECH." |
  | C | PA0255 → USUAL | 163 = 5 + 138 + 20, só em piso |
  | D | PA0254 → USUAL | PA0419, 134 |
  | D | PA0255 → USUAL | PA0416, 163 |
  | D | PA0256 → USUAL | PA0416, 45 |
  | E | CLEAN TECH → TT BRASIL | PA0862 nos 3 lados |
  | F | CLEAN TECH → TOP ÚTIL | PA0406 nos 3 lados |
  | G | CLEAN TECH → ALLMIX | PA0682; do PA0255, PA0681 |
  | H | CLEAN TECH → LP HOUSE | PA0113, inalterado |
  | I | CLEAN TECH → MAXEB | PA0124, inalterado |

  - No caso G, a origem PA0255 chega ao PA0681 pela Avenida Q: 1.022 com 1
    mudança de via, contra 1.005 com 3 (dentro de 1,02 × Dmin).
  - Nos casos E–I, o ponto de chegada é o stand medido mais próximo.
- **Oráculo, números finais:**
  - padrão: 7 arestas sinalizadas, todas fora do recorte; 21 com traçado e
    0 px sobre stand;
  - `--fachadas`, mapa inteiro: 9 esquinas, **96 sem fachada** e 158
    disputados. Na faixa x ≥ 2594: 3 esquinas, 4 sem fachada e 10
    disputados, todos pendências preexistentes;
  - `--ambiguidade`, mapa inteiro: 171 vizinho-mais-perto e 1 empate largo.
    Na faixa x ≥ 2594: 33 e 1 (PA0123, MAXEB na Rua 9). Nenhum ponto
    auditado entra na lista;
  - `--semantica`:
    - 21 curvas > 45° dentro de aresta: 4 CORREDOR preexistentes (E0091,
      E0156, E0163, E0267) e 17 ganchos ACESSO de chegada;
    - 0 vias incoerentes;
    - 504 pares coincidentes opostos (convenção dos pontos de avenida),
      nenhum novo.
- **`conferir_apk.py`** contra o `app-release.apk` existente: DIVERGENTE. Os
  4 hashes são os da F5.1B (`54787d7a…`), o que confirma a causa da
  investigação inválida.

### Problemas encontrados e como foram resolvidos
- **APK antigo no aparelho.** A investigação no Android rodou a F5.1B. A
  regra de proveniência e o script impedem que isso se repita.
- **`dart format` reflui arquivos antigos inteiros.** O HEAD não está
  uniformemente formatado. Reconstruí `edge_geometry_import_test`,
  `planta_oracle_test`, `place_catalog_test` e `route_sweep_real_base_test`
  a partir do HEAD, só com as mudanças semânticas. O formatador ficou
  apenas no arquivo novo da Ala Leste.
- **Régua do teste.** O vão termina em y 545 e a passagem chega a 551, já no
  piso da Rua 14; a conferência passou a usar a união dos dois retângulos.
  O PA0112 (controle) fica a 20 px da LP HOUSE, no eixo da Rua 10 estreita:
  o critério de associação passou a ser "o próprio stand é o mais
  próximo", com teto de 30 px.
- **Número do log.** A entrada anterior dizia "98 pontos sem fachada"; o
  valor medido na base final é 96 (corrigido lá).

### Pendências / próximos passos
- Triagem de ambiguidade na faixa x ≥ 2594: 33 pontos em que o vizinho fica
  mais perto. São o mesmo padrão sistemático, fora do escopo autorizado:
  - pontos no eixo das Avenidas Q/R voltados para o quarteirão do outro
    lado;
  - pontos de rua no meio do quarteirão.

  Vão para validação humana; a triagem não autoriza edição automática.
- PA0123 (MAXEB, Rua 9): empate largo (55 × 58 px, corredor de 111 px). É
  controle e não foi alterado.
- 4 curvas escondidas em CORREDOR preexistentes (Rua 8, Rua 7, Rua 5).
- Pendências 5.1C mantidas: E1270/CLINK, PA0812/PA0813 NIX HOUSE, pontos
  sem fachada (LILA HOME, BEST KAZA, JMD), 10 pares disputados e achados
  globais.
- Novo teste no Android **só** com APK conferido por `conferir_apk.py --adb`.

## [Fase 5.1B.1 final] Proveniência completa, comentários e APK certificado — 2026-10-06

### O que foi implementado
- **`conferir_apk.py`:** a certificação completa passou a exigir os quatro
  arquivos espaciais (`nos.csv`, `arestas.csv`, `arestas_geometria.csv`,
  `referencias_ponto.csv`). Achado não bloqueante do Codex.
  - Antes, manifesto sem algum hash (ex.: o da F5.1B, só três) fazia o
    arquivo ser ignorado e certificava parcialmente.
  - Agora é recusado ("sem hash no manifesto — certificação completa
    recusada"). Manifesto inválido também é recusado, sem exceção solta.
- **Testes novos (`ProvenienciaDoApk`, 8 no total):**
  - manifesto com três arquivos;
  - manifesto sem cada um dos quatro hashes;
  - APK sem cada um dos quatro assets;
  - hash divergente em cada um;
  - APK correto.
- **Comentários e documentação** (sem mudança de comportamento):
  - contagens antigas "165" em `catalogo_repository.dart`, `crossing.dart`,
    `graph_node.dart`, `crossing_origin_screen.dart` e
    `destination_selection_screen.dart`. Estado atual: 1.100 nós, 166
    CRUZAMENTO estruturais, 164 cruzamentos selecionáveis e 2.117 arestas;
  - README da ferramenta: manifesto e transação com quatro arquivos na
    F5.1B.1.
- **APK gerado, certificado e instalado.** Nenhuma alteração de base,
  geometria, roteamento ou instruções.

### Decisões técnicas e por quê
- Recusar em vez de ignorar: um APK só serve de base a teste no aparelho se
  os quatro assets forem conferidos.
- Instalação com `adb install -r` (substitui preservando dados). A assinatura
  do release (chave de debug) é a mesma do APK anterior.

### Como testar
```
python -W ignore -m unittest tool/geometry_campaign/test_campaign_f51b1.py
python tool/geometry_campaign/conferir_apk.py build/app/outputs/flutter-apk/app-release.apk --manifesto tool/geometry_campaign/lote_f51b1.json
python tool/geometry_campaign/conferir_apk.py --adb --manifesto tool/geometry_campaign/lote_f51b1.json
```

### Resultados dos testes
- F5.1B.1: 69/69 (proveniência 8/8). `flutter analyze` sem achados.
  `git diff --check` limpo.
- **Identidade do APK de teste:**
  - HEAD `83d50c2ef80982009db52f32e410750bf68e7e7e` + working tree F5.1B.1
    final;
  - release `build/app/outputs/flutter-apk/app-release.apk`, 54.334.889
    bytes, build de 2026-10-06 19:18:22 (-03:00);
  - SHA-256 `a742f19ad683aca26f4acd1f6ac54b6ad3d8a33b1885a59ccc54921ca52b5d39`;
  - assets dentro do APK = hashes aprovados: nos `3a2b2fa6…`, arestas
    `6caffe00…`, geometria `3029f2c5…`, referências `80ad526c…`.
- **Instalação:** aparelho `ZX4LTWGYWSOVB6PF` (2409BRN2CA), `Success`,
  lastUpdateTime 2026-10-06 19:18:41.
  - `conferir_apk.py --adb`: conforme, 4/4;
  - o `base.apk` puxado do aparelho tem o mesmo SHA-256 do APK gerado.

### Problemas encontrados e como foram resolvidos
- Nenhum nesta rodada.

### Pendências / próximos passos
- Teste Android pelo usuário com este APK.
- As pendências da entrada anterior continuam.

## [Fase 5.1B.1 final] Validação física no Android e fechamento da Fase 5.1B — 2026-10-06

### O que foi implementado
- Nenhuma mudança de implementação. Esta entrada registra a validação física
  e o fechamento da fase.
- **F5.1B.1 validada fisicamente no Android pelo usuário.** O APK foi
  certificado antes do teste:
  - os quatro hashes da base (`nos.csv` `3a2b2fa6…`, `arestas.csv`
    `6caffe00…`, `arestas_geometria.csv` `3029f2c5…`,
    `referencias_ponto.csv` `80ad526c…`) conferem dentro do APK;
  - o APK instalado é o APK gerado (SHA-256 `a742f19a…`);
  - `conferir_apk.py --adb` deu conforme.

### Decisões técnicas e por quê
- A fase foi fechada só depois da validação no aparelho com APK de
  proveniência comprovada, para evitar repetir o caso do APK antigo.

### Como testar
- Testes de aparelho feitos pelo usuário. Antes do commit, regressão completa
  (`flutter test`, `flutter analyze`, `approach_audit`, campanhas M3.2.3B,
  F5.1A, F5.1B e F5.1B.1, `git diff --check`).

### Resultados dos testes
- Rotas, chegadas e instruções foram consideradas corretas pelo usuário no
  aparelho, nos cinco testes:
  - Rua 15 × Avenida Q → CLEAN TECH;
  - CLEAN TECH (PA0255) → USUAL UTILIDADES;
  - CLEAN TECH (PA0255) → TT BRASIL;
  - CLEAN TECH (PA0255) → TOP ÚTIL;
  - CLEAN TECH (PA0255) → ALLMIX.

### Problemas encontrados e como foram resolvidos
- Nenhum nesta etapa.

### Pendências / próximos passos (F5.1C)
- E1270/CLINK.
- PA0812/PA0813 (NIX HOUSE).
- PA0123 (MAXEB, empate largo na Rua 9).
- Os 33 casos de ambiguidade na faixa x ≥ 2594.
- Os achados globais dos oráculos.

## [Fase 5.1C.1] Topologia crítica: Rua 12 J–K, Rua 16 / fim da Avenida Q / JMD, CLINK — 2026-10-07

### O que foi implementado
- **Contexto.** A auditoria visual global e o teste no Android confirmaram,
  entre outros, a linha da Rua 12 atravessando o WC entre as Avenidas J e K.
  O plano da F5.1C foi aprovado em quatro subfases. Esta entrada cobre **só a
  F5.1C.1**; as subfases .2, .3 e .4 seguem bloqueadas.
- **Campanha F5.1C.1** (`gerar_lote_f51c1.py` → `lote_f51c1.json`), encadeada
  sobre a F5.1B.1. Tudo está declarado no manifesto, com antes/depois,
  justificativa e hashes.
  - **Rua 12 J–K.** O bloco do WC ocupa a largura toda do quarteirão (x
    1532–1615, y 736–911). A aresta **E0068 sai**. Não houve traçado
    artificial nem nó novo: os contornos físicos, Rua 13 e Rua 11 entre J e
    K, já existiam.
  - **Rua 16 P–Q, fim da Avenida Q e JMD.**
    - Em y 291 o JMD ocupa x 2505–2533, e a parede diagonal começa em x 2584.
      Em x 2594 o piso só começa em y 302.
    - O falso cruzamento `X|Rua 16|Avenida Q` (2594, 291), que fica fora da
      parede, sai com as 9 arestas dele e mais a E1848.
    - Entra o nó de circulação `X|Avenida Q|Fim norte` (2594, 320). Ele tem
      só a avenida, não é selecionável e não é nomeado nas instruções.
    - Esse nó recebe a Avenida Q desde a Rua 15 (E2137), a GRUPO MB pela
      avenida (E2138, sem mover o ponto) e os WCs externos WC007/WC008
      (E2140/E2141, pela mesma reta de antes).
    - O acesso da **JMD pela Avenida Q (PA0780)** passa de (2594, 352), que
      ficava em frente à GRUPO MB, para (2540, 285): a 7 px da face leste do
      JMD, com lado "Leste". O gancho ortogonal (E2139) passa pelo triângulo
      de piso sob a parede.
  - **CLINK IMPORT.** A E1270 ia até a Rua 14 × R passando por cima da Rua
    13 × R. Foi trocada por **E2135** (Rua 13 × R, 59,5) e **E2136** (Rua 12 ×
    R, 56,5), os cruzamentos do próprio trecho. A linha desenhada é a mesma.
  - **Totais:**
    - 12 arestas removidas e 7 adicionadas; 1 nó removido e 1 adicionado;
      1 ponto movido, com lado alterado;
    - base: 1.100 nós (CRUZAMENTO continua 166, agora 163 selecionáveis) e
      2.112 arestas (ACESSO 1.749, CORREDOR 292, ACESSO_WC 35);
    - 22 arestas com traçado (23 pontos).
- **App:** só as contagens de aceite da Fase 1 (`base_espacial_validation.dart`).
  Roteador, gerador, renderer e UI não mudaram.
- **Ferramentas.**
  - `conferir_apk.py` passa a usar por padrão o manifesto da versão em teste
    (`lote_f51c1.json`).
  - Os testes antigos que reconstroem a cadeia a partir da árvore de trabalho
    passam a reverter também a F5.1C.1, no mesmo padrão da F5.1B.1.
- **Testes novos:**
  - `test_campaign_f51c1.py` (30): manifesto e escopo fechado, derivação com
    casos negativos, apply e revert byte a byte, cadeia completa até o
    pós-M2, árvore de trabalho e conferência contra a planta;
  - `test/domain/map/topologia_critica_real_base_test.dart` (10): itens A–H
    pelo pipeline real.
  - A `approach_audit` declara as 7 reclassificações em `F51C1_TOPOLOGIA`.

### Decisões técnicas e por quê
- **Remover, e não contornar, a E0068.** A planta não tem passagem entre J e
  K na Rua 12. Um traçado contornando o WC duplicaria a Rua 13 ou a Rua 11,
  que já existem; o roteador escolhe sozinho o caminho físico.
- **Fim da Avenida Q como nó novo, e não o cruzamento renomeado.** Segue o
  precedente da F5.1B.1, que removeu o falso "Rua 15 × R": o id antigo
  afirmaria um cruzamento inexistente.
  - O nó fica só com a avenida: o catálogo e o renderer já tratam como
    conector qualquer CRUZAMENTO sem uma das vias.
  - A posição (y 320) é o primeiro ponto do eixo com folga de 14 px até a
    parede.
- **JMD pela face leste, com a folga de 7 px da F5.1B.1.** A face leste é
  alcançável pelo triângulo de piso (y 247–295). O ponto anterior encarava a
  GRUPO MB. Agora a frase de chegada é neutra ("Siga pela Avenida Q até JMD
  IMPORTS."), porque o último trecho aponta para a fachada.
- **PA0781 (JMD pela Rua 16) fora do escopo.** O ponto fica a 17 px a oeste do
  JMD, no fim da Rua 16, sem atravessar o stand. A frase atual, "à sua
  esquerda", não é claramente falsa, já que o JMD sobe para o norte a partir
  dali. Mudar o lado exigiria alterar a regra de coincidência da ferramenta,
  então a decisão fica para a subfase de pontos.
- **Fresta de 8 px sob o JMD** (entre y 295 e 304): é espaçamento entre
  contornos de stand, não corredor (as ruas têm 35–50 px). Ficou registrada
  como evidência.
- **WC007/WC008 ficam fora da parede, como antes.** Só foram religados ao fim
  da Avenida Q. Consequência: como a chegada da JMD pela Avenida Q fica além
  desse fim, a regra inalterada de "WC TERMINAL" deixa de afirmar "até o fim"
  para os dois. A frase cai no texto normal, sem afirmação falsa.

### Como testar
```
python tool/geometry_campaign/gerar_lote_f51c1.py
python tool/geometry_campaign/campaign.py validate tool/geometry_campaign/lote_f51c1.json
python -W ignore -m unittest discover -s tool/geometry_campaign -p "test_campaign*.py"
python -W ignore -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py [--fachadas|--ambiguidade|--semantica]
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- **Python:**
  - campanhas 41 + 43 + 69 + 69 + 30 (F5.1C.1), todas passando;
  - `approach_audit` 221/221.
- **Flutter:** 861/861; `flutter analyze` sem achados.
- **Hashes de saída:**
  - `nos.csv` e0a261a7a92243dae17041e5206ee2823eb3a080a7c044e6dc75433914202c45
  - `arestas.csv` c625d760bf18c84b4d0a5a1e2465a4a1a22bd8e71575333d6100bb0af98fb469
  - `arestas_geometria.csv` 54b82ed53a0954c77c2816a1ca1c115543c8c2ffce7b66cb9ecc4678e7b552f6
  - `referencias_ponto.csv` 79e2cf7cca554c19a1295d3dae244ec662f51bfb3fdcaaebbdaa6a47d582da4d
- **Revert:** volta byte a byte à F5.1B.1 nos 4 arquivos.
- **Varredura oficial** (4.452 rotas): digest `637ffcdd…` → `23d37f25…`. Mudam
  93 linhas:
  - 69 usavam a E0068;
  - 12 usavam a E1270;
  - 4 usavam arestas da região JMD / Avenida Q;
  - 8 são empates exatos.

  Em 27 o ponto de chegada muda.
- **Varredura completa** pelo roteador real (porte validado 4.452/4.452):
  60.636 rotas comparáveis (163 cruzamentos × 372 expositores). Mudam 2.605,
  todas explicadas, e nenhuma fica sem caminho:
  - 2.173 por causa da E0068;
  - 159 por causa da CLINK;
  - 154 pela região JMD / Avenida Q;
  - 119 são empates exatos.

  Em 701 o ponto de chegada muda.
- **Oráculos:**
  - `validar_planta`: de 7 para 3 arestas sobre stand (ficam só as da "Rua 6"
    fantasma, da F5.1C.3);
  - `--fachadas`: 95 pontos sem fachada (eram 96);
  - `--semantica`: 23 curvas internas (+2, do gancho da JMD) e 503 pares
    coincidentes (eram 504);
  - nenhuma aresta passa por cima de cruzamento (a E1270 era a última).

### Problemas encontrados e como foram resolvidos
- **Coincidência.** A regra da ferramenta trata como "movido" todo ponto
  listado, e o PA0781 coincide com GRUPO MB e PLASDURAN. A mudança só de lado
  do PA0781 foi retirada do escopo, em vez de alterar a ferramenta ou
  declarar um desempilhamento falso.
- **Testes de pixel da Rua 12.** A coluna central do WC tem uma divisória fina
  entre os sanitários. O teste passou a exigir que nenhuma faixa de piso
  dentro do bloco tenha mais de 4 px.

### Pendências / próximos passos
- **Validação Android da F5.1C.1**, com APK certificado (`conferir_apk.py --adb`).
- **Decisões humanas antes das próximas subfases:** o Food Truck Park (antes
  da .2) e a Rua 6 entre N e O (antes da .3).
- **F5.1C.2 a F5.1C.4** continuam bloqueadas.
- **Lado do PA0781** (JMD pela Rua 16): rever na subfase de pontos.

## [Fase 5.1C.1 final] Validação física no Android e fechamento da F5.1C.1 — 2026-10-07

### O que foi implementado
- Nenhuma mudança na base espacial nem no app. Esta entrada registra a
  validação física e o fechamento da F5.1C.1.
- **APK certificado antes do teste:**
  - SHA-256 do APK `899eae1e63b8101c1dedc1270db4f8fbf21f3f42067a645456beba9c4a4baa6a`;
  - os 4 assets espaciais dentro do APK conferem com os hashes da F5.1C.1 (4/4);
  - o APK puxado do aparelho (`conferir_apk.py --adb`) tem o mesmo SHA-256
    do APK gerado;
  - aparelho: modelo 2409BRN2CA, serial ZX4LTWGYWSOVB6PF.

### Decisões técnicas e por quê
- Os problemas visuais encontrados depois dos 5 testes (NATALUZ, NOVO TEMPO,
  CIDADE PROIBIDA) **não bloqueiam o fechamento**: a investigação read-only
  mostrou que já existiam antes da F5.1C.1. Corrigi-los agora misturaria as
  subfases .3/.4 neste commit.

### Como testar
- Testes de aparelho feitos pelo usuário. Antes do commit, regressão completa
  (`flutter test`, `flutter analyze`, campanhas M3.2.3B a F5.1C.1,
  `approach_audit`, `git diff --check`).

### Resultados dos testes
- **Testes físicos principais, todos aprovados:**
  1. Rua 12 × Avenida J → Rua 12 × Avenida K: a rota não atravessa mais o WC.
  2. Rua 16 × Avenida P → JMD IMPORTS: PA0781 aprovado fisicamente (marcador,
     aproximação e orientação de chegada).
  3. Rua 14 × Avenida R → CLINK IMPORT: rota visualmente contínua.
  4. Rua 15 × Avenida Q → JMD IMPORTS: PA0780 aprovado fisicamente (gancho e
     chegada neutra).
  5. Rua 16 × Avenida Q não aparece mais como cruzamento selecionável.

### Problemas encontrados e como foram resolvidos
- **Achados posteriores, não bloqueantes.** Testes exploratórios mostraram
  marcadores fora do lugar em três expositores. A investigação read-only
  (roteador portado, comparação antes/depois da C.1) concluiu:
  - **NATALUZ:** PA0347 e PA0349 estão espacialmente errados e compartilham
    a mesma coordenada, em frente à BAZAR ROSA. A troca PA0349 → PA0347
    observada depois da C.1 é um empate exato na mesma coordenada e não
    deslocou o marcador. Problema preexistente.
  - **NOVO TEMPO:** pontos ligados a trecho ou quarteirão inadequado (rótulos
    "entre F e G" gerados no trecho E–F, porque o anexo não tem cruzamento com
    a Avenida G nas Ruas 3 e 4). Problema preexistente.
  - **CIDADE PROIBIDA:** mesma causa; além disso, o ponto da Avenida F repete
    a coordenada do NOVO TEMPO no trecho errado. Problema preexistente.
  - A investigação também achou uma classe mais ampla de inconsistências:
    rótulo que descreve outro trecho que não o das arestas (41 divergências) e
    pontos coincidentes com rótulos de trechos diferentes (20 grupos).
  - Nada disso foi corrigido nesta rodada.

### Pendências / próximos passos
- **F5.1C.3:** pontos em trecho ou quarteirão errado (NOVO TEMPO, CIDADE
  PROIBIDA, NATALUZ PA0349 e a classe rótulo × topologia).
- **F5.1C.4:** ponto médio, aproximação e fachada, quando aplicável
  (NATALUZ PA0347 e os pontos com a ponta fora do próprio stand).
- **Decisões humanas** antes das próximas subfases: o Food Truck Park (antes
  da .2) e a Rua 6 entre N e O (antes da .3).
- O lado do PA0781 deixa de ser pendência: foi aprovado no aparelho.

## [Fase 5.1C.2] Eixos do Anexo Oeste: Rua 1, Rua 7 e Rua 9 (NÃO VALIDADA fisicamente) — 2026-10-07

### O que foi implementado
- **Contexto.** O planejamento read-only da F5.1C.2 mediu, na planta, a faixa
  de piso de todas as ruas e avenidas do Anexo Oeste. Só três eixos estavam
  deslocados de forma sistemática; os demais ficam a até ±4,5 px do centro.
- **Campanha F5.1C.2** (`gerar_lote_f51c2.py` → `lote_f51c2.json`), encadeada
  sobre a F5.1C.1. Só o y dos nós muda; x, lado e expositor ficam iguais.
  - **Rua 1, D–F: y 2820 → 2795.** O piso vai de 2783 a 2807; em y 2820 só
    havia o branco do Restaurante Oficial / Sala VIP, e a Rua 1 × E ficava
    dentro da Sala VIP. Movidos: os 3 cruzamentos e os PAs PA0287, PA0704,
    PA0747 e PA0872.
  - **Rua 7, A–F: y 1826 → 1808.** O piso vai de 1792 a 1825; o eixo antigo
    corria sobre a borda dos stands da fileira sul (os PAs "Norte" ficavam a
    1 px do stand, os "Sul" a 37 px; agora todos ficam a 19 px). Movidos: os
    6 cruzamentos, o POI031 (POSTO, na mesma coordenada de A) e 12 PAs.
    A Rua 7 × G não se move: é a fronteira com o pavilhão. A Rua 7 volta ao
    nível F–G (y 1826) por um degrau na Avenida F, traçado `[(800, 1826)]` em
    E0155, E0656, E0893 e E1983.
  - **Rua 9 do anexo, D até a Avenida G: y 1411 → 1380.** O piso vai de 1357 a
    1403. A parede oeste do pavilhão (x 870) só abre em y 1362–1398, então a
    E0024 antiga atravessava a parede. Movidos: Rua 9 × D e E, os POIs
    POI009 e POI010 (na mesma coordenada de E) e o PA0794. A Rua 9 do pavilhão
    (y 1411) fica; a transição é um degrau na Avenida G, traçado
    `[(1030, 1380)]` em E0024 e E1874.
  - **Totais:** 11 cruzamentos, 17 PAs e 3 POIs movidos; 97 arestas
    incidentes, das quais 49 mudam de peso (12 de corredor, 37 de acesso);
    7 acessos de POI com peso 1 mantêm o peso; 7 arestas com traçado novo.
    Continuam 1.100 nós, 2.112 arestas e 163 cruzamentos selecionáveis.
- **Decisões humanas aprovadas e aplicadas:**
  1. **E1866** (LILY DESIGN, PA0790 → Rua 9 × E) sai da lista de protegidos só
     para o recálculo do peso (207,5 → 238,5). O PA0790 continua protegido e
     parado; a entrada fantasma pela "Avenida E" fica para a F5.1C.3.
  2. **E2122 → E2142** (CORREIOS). A E2122 já era diagonal e fora da regra L1
     (peso 123). A E2142 desce pela Avenida C até a Rua 1 corrigida, com
     traçado `[(387, 2795)]` e peso L1 143. O piso foi conferido na planta.
  3. **BONATTO PA0704** não foi corrigido (ver pendências).
- **Food Truck Park.** A passagem Rua 9 ↔ interior ↔ Avenida D (E0186, reta em
  x 510) é preservada, com peso 415 → 428. Ela se sustenta na confirmação
  física do usuário, apesar de a planta desenhar a parede norte do pavilhão
  contínua em y 1636–1638. Agora a Rua 9 × D fica no piso da Rua 9, diante da
  face norte do bloco (antes ficava 5 px dentro dele). Nenhum acesso novo.
- **Ferramenta de campanha.**
  - Nova chave opcional `referencias_intactas` em `campaign.py`. Ela faz o
    manifesto cobrir os 4 arquivos e exige que `referencias_ponto.csv` tenha o
    mesmo hash na baseline e na saída. Sem ela, um manifesto que não altera
    referências cobriria só 3 arquivos, e o `conferir_apk.py` recusaria a
    certificação do APK, como deve.
  - Os manifestos antigos não mudam de comportamento.
  - `conferir_apk.py` passa a usar por padrão o `lote_f51c2.json`.
- **Testes novos:**
  - `test_campaign_f51c2.py` (37): manifesto e escopo fechado; casos
    negativos (peso, diagonal, coincidente deixado para trás, E1866 mantida
    protegida, E2122 sem troca, referências); apply e revert byte a byte;
    cadeia até o pós-M2; working tree; certificação do APK; conferência
    contra a planta.
  - `test/eixos_anexo_real_base_test.dart` (16), pelo pipeline real: os três
    eixos; os degraus; pesos L1 e ortogonalidade; a passagem E0186;
    invariantes; conectividade; os 5 casos Android.

### Decisões técnicas e por quê
- **Degrau da Rua 7 na Avenida F, e não mover a Rua 7 × G.** Mover G mudaria o
  peso de três traçados herdados da M3.2.3B (E0156, E0811, E1281) sem mudar o
  traçado, e a ferramenta recusa isso por desenho. O degrau na Avenida F
  repete o precedente da Rua 5 na F5.1A. O trecho F–G em 1826 está dentro do
  piso aberto (1780–1846).
- **Degrau da Rua 9 na Avenida G.** A Rua 9 do pavilhão está certa em 1411
  (piso 1392–1429). A Avenida G é piso livre de 1353 a 1429, e o padrão
  repete o da E0156.
- **Pontos coincidentes acompanham o eixo; pontos fora do eixo, não.** Os
  POIs na mesma coordenada de um cruzamento se movem com ele, para manter a
  relação de peso 1. Os PAs que só ligam por avenida a um cruzamento movido
  ficam onde estão, e só o peso é recalculado:
  - PA0069 e PA0202 (Avenida D, fora do pavilhão);
  - PA0764 e PA0790 (Avenida E fantasma);
  - os pontos médios Rua 6–7;
  - os PAs do trecho F–G.

  Esses pontos são da F5.1C.3 ou da F5.1C.4.
- **`maxImageY` da transformação de eixo: 2820 → 2795.** O eixo de reflexão é
  o maior y de imagem dos nós (CLAUDE.md §7.4), que era a Rua 1. Com a Rua 1
  corrigida, todas as coordenadas de domínio mudam juntas. A transformação
  continua explícita e reversível, e os custos não dependem dela. O app não
  muda: o fingerprint dos assets força a reimportação, e `nodes` e
  `edge_geometry` (as únicas tabelas com coordenadas) são regravados juntos.

### Como testar
```
python tool/geometry_campaign/gerar_lote_f51c2.py
python tool/geometry_campaign/campaign.py validate tool/geometry_campaign/lote_f51c2.json
python -W ignore -m unittest discover -s tool/geometry_campaign -p "test_campaign*.py"
python -W ignore -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/validar_planta.py [--fachadas|--ambiguidade|--semantica]
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- **Python:**
  - campanhas: M3.2.3B 41, F5.1A 43, F5.1B 69, F5.1B.1 69, F5.1C.1 30 e
    F5.1C.2 37, todas passando;
  - `approach_audit`: 221/221, sem nenhuma mudança de classificação.
- **Flutter:** 877/877 (861 + 16 novos); `flutter analyze` sem achados.
- **Hashes de saída:**
  - `nos.csv` 36663124a98284ad736b2a6e865fe68c6251a0d73e258febc11968c91710c1bb
  - `arestas.csv` c58d92ef56caebc81af696a728a7af36bcf1bca478160939156f99e1950a2533
  - `arestas_geometria.csv` fd11dfa78ed8111790025d1dd28e43bddf9f13e4a05c014e2f856ffb73277061
  - `referencias_ponto.csv` 79e2cf7cca554c19a1295d3dae244ec662f51bfb3fdcaaebbdaa6a47d582da4d (inalterado)
- **Revert:** volta byte a byte à F5.1C.1 nos 4 arquivos.
- **Varredura oficial (4.452 rotas):** digest
  `23d37f25b3a2747571ea00d03ccb93be3fbb19f06eb884e3d613234e49de2b99` →
  `e2552012cd336fad052575471a3a4ddc962c1cc0061a4acebfddb9b4dd7c0bfd`.
  - Mudam 752 linhas: 419 só no peso, 333 com outro caminho (3 delas são
    empates exatos).
  - 43 trocam o ponto de destino.
  - Nenhuma rota fica sem caminho.
- **Varreduras com o roteador Dart de produção, comparando F5.1C.1 com
  F5.1C.2.** A sonda reproduz o digest oficial, e os resultados são idênticos
  aos da simulação do planejamento.

  | | Cruzamentos × expositores | Todas as origens |
  |---|---|---|
  | Rotas comparáveis | 60.636 | 388.971 |
  | Mudam | 10.001 | 57.232 |
  | Só peso | 7.972 | 42.811 |
  | Outro caminho | 2.029 | 14.421 |
  | Outro ponto de chegada | 446 | 2.703 |
  | Sem caminho | 0 | 0 |
  | Mais mudanças de via | 455 | 2.613 |
  | Empates exatos sem aresta alterada | 50 | 776 |

  - Todas as rotas com mais mudanças de via têm explicação: a rota antiga
    ficou mais cara ou saiu da janela de 1,02 × Dmin.
  - **Trocas de chegada (cruzamentos):** 67 ruim → bom (a NATALUZ passa aos
    pontos corretos da Rua 5 em 38 rotas) e 49 bom → ruim (32 da BONATTO).
  - **Trocas de chegada (ampliada):** 392 ruim → bom e 323 bom → ruim:
    BONATTO PA0704 em 216, BICHOS DE PANO PA0028 em 67, NATUARTE PA0594 em 29,
    OLYMPORT PA0140 em 7 e LUNNE PA0793 em 4.
  - Efeito físico legítimo: SHOW HOUSE (Avenida Q) → SMO deixa de atravessar o
    Food Truck Park e passa pela Avenida G (2.951 contra 2.977).
- **Oráculos:**
  - planta: 3 arestas sinalizadas (só a Rua 6 fantasma, como antes);
  - fachadas: 95 → 91 pontos sem fachada (os 4 PAs da Rua 1 saem da Sala VIP)
    e 158 → 160 fachadas disputadas (BONATTO PA0704 encarando a FAZZOLETTI e
    VELAS GLIMM encarando a ESTRELA D'ÁGUA, erros preexistentes que agora
    ficam visíveis);
  - ambiguidade: 171 e 1, sem mudança;
  - semântica: 23 → 30 curvas internas (os 7 degraus) e 503 pares
    coincidentes.

### Problemas encontrados e como foram resolvidos
- **Manifesto sem referências não certificaria APK.** Resolvido com a chave
  `referencias_intactas`. Ao aplicar, um ponto de `check_only_targets` ainda
  supunha `referencias_alteradas`; foi corrigido antes de qualquer escrita (o
  erro ocorreu na preparação, e nada foi gravado).
- **Testes que fixavam `maxImageY` 2820:** atualizados para o valor derivado
  (2795), mantendo a exigência de que ele seja o maior y da base.
- **Bloco do Food Truck atravessado também por E0429 e E0695** (EMPÓRIO e
  WINMAX pela mesma reta x 510 da Avenida D). O invariante passou a exigir
  que o bloco só seja atravessado pela reta da Avenida D ou pelas duas
  entradas fantasmas já conhecidas.

### Pendências / próximos passos
- **A F5.1C.2 NÃO está validada fisicamente.** Falta revisão do Codex, APK
  certificado (`conferir_apk.py --adb` com `lote_f51c2.json`) e testes Android:
  1. Rua 9 × Avenida H → Rua 9 × Avenida D (abertura e alinhamento da Rua 9);
  2. Rua 7 × Avenida D → LUNNE IMPORT (E0186, passagem pelo Food Truck Park);
  3. Rua 7 × Avenida H → SMO IMPORTADORA (Rua 7 e degrau na Avenida F);
  4. Rua 1 × Avenida D → ESTRELA D'ÁGUA (Rua 1 fora da Sala VIP);
  5. Rua 10 × Avenida G → BONATTO PRESENTES (exposição do PA0704; não aprovar
     se o pin continuar errado).
- **F5.1C.3:**
  - **BONATTO PA0704, prioridade obrigatória:** 216 rotas da varredura ampliada
    passam a chegar a esse ponto, que está em trecho errado. A chegada NÃO
    está validada visualmente.
  - Entradas fantasmas de GRILLO (E1816) e LILY (E1866) pela "Avenida E",
    através do Food Truck Park.
  - Identidade de "Rua 9 × Avenida E" e dos POIs ABCASA TALKS / CASA CLUBE.
  - EMPÓRIO (PA0068) e FLORIDIS (PA0078).
  - NOVO TEMPO, CIDADE PROIBIDA e NATALUZ PA0349.
  - Rua 6 entre N e O (decisão humana).
- **F5.1C.4:** NATALUZ PA0347, PA0069 e PA0202 (Avenida D, fora do pavilhão),
  VELAS GLIMM PA0872, LUNNE PA0794, e os PAs de ponto médio da Rua 6–7.

## [Fase 5.1C.2 — ressalva do Codex] Proteção da E1866 restaurada após a exceção pontual — 2026-10-08

### O que foi implementado
- **Causa-raiz.** Pela regra da cadeia de proteção, uma aresta protegida só
  saía da lista se o delta a tratasse, e saía de vez: `inherited_protection`
  entregava à campanha seguinte só os `protegidos` da anterior. Por isso a E1866
  (LILY DESIGN), liberada na F5.1C.2 para o recálculo de peso, deixaria de ser
  protegida em todas as campanhas futuras.
- **Correção em `campaign.py`:**
  - nova chave opcional `protecao_suspensa`, uma lista de
    `{id, antes, depois, justificativa}`. Ela suspende a proteção de uma aresta
    só na campanha que a declara, e só para mudar o peso: `validate_manifest`
    exige linha inteira, mesma identidade e pontas, sem traçado, e pesos iguais
    aos da aresta no delta;
  - `inherited_protection` entrega às campanhas seguintes as proteções
    mantidas e também as suspensas, estas com o snapshot `depois`;
  - nova função `restored_protection`: identifica as arestas com proteção
    restaurada ao longo da cadeia;
  - `check_protection_chain`: tratar uma aresta restaurada no delta não basta
    mais para tirá-la da lista; é preciso uma nova `protecao_suspensa` cujo
    `antes` seja o snapshot herdado.
- **`gerar_lote_f51c2.py`:** declara a suspensão da E1866 (207,5 → 238,5).
  - O manifesto muda só no registro; os CSVs e os hashes de saída ficam iguais.

### Decisões técnicas e por quê
- **A regra antiga continua valendo para as demais arestas.** A F5.1B liberou
  11 arestas protegidas por tratamento, e torná-la estrita para todas
  invalidaria um manifesto fechado. A exigência nova vale só para as arestas
  com proteção restaurada.
- **Nenhum manifesto anterior muda.** A cadeia histórica passa inteira.

### Como testar
```
python -W ignore -m unittest discover -s tool/geometry_campaign -p "test_campaign*.py"
```

### Resultados dos testes
- **Campanhas:** 41 / 43 / 69 / 69 / 30 / **48** (C.2: +11, classe
  `ProtecaoE1866`). Os testes novos cobrem:
  - a exceção pontual aplicada;
  - a proteção restaurada com o snapshot de peso 238,5;
  - a sucessora que mantém a proteção (passa);
  - snapshot antigo recusado;
  - alteração sem autorização recusada;
  - nova autorização explícita (passa);
  - propagação para a C.4;
  - declarações malformadas recusadas;
  - apply/revert byte a byte.
- **Base e rotas:** os hashes espaciais e o digest
  `e2552012cd336fad052575471a3a4ddc962c1cc0061a4acebfddb9b4dd7c0bfd` ficam
  iguais.

### Problemas encontrados e como foram resolvidos
- Nenhum além da própria ressalva.

### Pendências / próximos passos
- As mesmas da entrada F5.1C.2 (validação física pendente).

## [F5.2] Busca global na barra "Para onde você quer ir?" — 2026-10-19

### O que foi implementado
- **Contexto.** A barra da Home abria a escolha de destino por categorias,
  na aba Expositores, e a busca só filtrava dentro da aba ativa: "Rua 9" ou
  "banheiro" digitados ali não achavam nada. O diagnóstico read-only da F5.2
  foi aprovado com três decisões: tela de busca global sem abas, atalhos
  intactos e o expositor abrindo os detalhes que já existem.
- **Ambiente separado.** A F5.1C.2 continua sem commit na `main`, aguardando
  os testes físicos. A F5.2 foi feita num `git worktree` próprio
  (`../ExpoGo-F52`, branch `feat/f52-busca-global`, a partir de `19dcfe67`),
  sem tocar na working tree da `main`.
- **`Place.locationLabel`** (`lib/domain/catalog/place.dart`): campo opcional
  com o endereço legível, preenchido só pelo catálogo e só com campos
  cadastrais:
  - expositor: `referencia_proxima` (ex.: "Cruzamento Rua 2 × Avenida D");
  - ponto de interesse: `rua` e `avenida` do cadastro, como vierem (ex.:
    "Rua 15, Rua 14 · Avenida H, Avenida I"), por `poiLocationLabel`;
  - cruzamento: "Cruzamento da Rua 9 com a Avenida D", da rua e da avenida
    estruturadas do nó.
- **`searchPlaces`** (`lib/domain/catalog/place_search.dart`): busca pura e
  testável. Reaproveita a normalização de `search_text.dart` (caixa e acento)
  e procura só no nome e no endereço, nunca em ids técnicos. A relevância
  segue esta ordem:
  1. o nome começa com o termo;
  2. uma palavra do nome começa com o termo;
  3. o nome contém o termo;
  4. só o endereço contém o termo.

  Dentro de cada nível, a ordem é alfabética.
- **`GlobalSearchScreen`** (`lib/features/search/global_search_screen.dart`):
  - campo no topo com foco e teclado abertos;
  - sugestões enquanto o visitante digita, cada uma com **só** o nome e o
    endereço;
  - a mesma fonte local da escolha de destino (expositores, cruzamentos e
    POIs no SQLite), sem rede;
  - ao escolher, só as ações do tipo:
    - expositor: abre `ExpositorDetailsScreen` (Rotas, Favoritos e Adicionar
      na lista, que já existiam);
    - ponto de interesse: Rotas (só com nó roteável) e Favoritos (só com o
      armazenamento local disponível);
    - cruzamento: só Rotas.

  "Rotas" segue o fluxo existente (`selectDestination` →
  `continueAfterDestination`), com a mesma trava contra toque duplo e a
  mesma mensagem para POI sem rota.
- **Ligação.** `AppShellState.openSearch()` abre a busca como `startRoute`
  (encerra a navegação anterior e volta à Home), registrada com o nome da
  escolha de destino, para o "×" da rota recomendada voltar a ela. Na Home,
  mudou só o destino do toque na barra; os três atalhos, o layout, o cartão
  da planta e a barra inferior ficaram como estavam.

### Decisões técnicas e por quê
- **Endereço no `Place`, e não um lookup na tela.** O `PlaceCatalog` já é o
  ponto único que monta lugares a partir do cadastro. O campo é opcional,
  então nenhum outro uso de `Place` muda.
- **Nada inferido da geometria.** O endereço mostrado é o oficial do
  cadastro, mesmo quando o ponto de aproximação no grafo ainda tem problema
  (ex.: BONATTO PA0704, pendência da F5.1C.3).
- **Ações só onde existem.** Cruzamento não é favoritável e a lista de
  visitas só aceita expositores (tabela `visitas` por `id_expositor`).
  Esconder a ação evita mudar o schema do banco do usuário.
- **Busca só por nome e endereço.** O visitante não vê ids técnicos, então
  achar um lugar por "EXP292" seria surpresa.

### Como testar
```
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub test/domain/catalog/place_search_test.dart test/features/search/global_search_screen_test.dart
```

### Resultados dos testes
- `flutter test`: **886/886** (861 da linha de base do worktree + 25 novos);
  `flutter analyze` sem achados.
- **Novos:**
  - `place_search_test.dart` (8): relevância, acento, termo vazio, nenhum id
    técnico, ordem estável;
  - `global_search_screen_test.dart` (12): foco e teclado, busca única, só
    nome e endereço, relevância, ações por tipo, favorito gravado de verdade,
    POI sem rota, "Rotas" levando à escolha da origem, recusa amigável,
    "Tentar novamente";
  - `place_catalog_test.dart` (+4, base real): os 605 lugares (372 + 163 + 70)
    com endereço igual ao campo cadastral, nenhum id técnico em nome ou
    endereço, busca real ("rua 9", "bonatto", "banheiro");
  - `app_shell_test.dart` (+1): a barra abre a busca na aba Início, o "×" da
    rota volta a ela e os atalhos continuam na escolha por categoria.
- **Ajustado de propósito:** `home_screen_test.dart`. O caso "a busca abre a
  aba Expositores" virou "a barra abre a busca global"; os três atalhos
  continuam testados como antes.

### Problemas encontrados e como foram resolvidos
- O `flutter pub get` no worktree regenerou 7 arquivos de registro de
  plugins só com diferença de fim de linha (conteúdo idêntico). Foram
  restaurados.

### Pendências / próximos passos
- Revisão e teste no aparelho da busca global.
- Integrar a branch `feat/f52-busca-global` à `main` só depois do commit da
  F5.1C.2. As duas mexem no fim de `docs/log_desenvolvimento.md` (conflito
  trivial de entradas acrescentadas); fora isso, não há arquivos em comum.

## [F5.2 — revisão do Codex] Contexto da busca e viagem em curso preservados — 2026-10-19

### O que foi implementado
- **Achado 1 — a busca saía da pilha ao criar rota.**
  - **Causa:** o expositor escolhido na busca abria os detalhes que já
    existiam, cujo "Criar rota até aqui" chamava
    `AppShellState.startRouteTo`. Esse método chama `goHome()` e esvazia a
    aba Início, levando a busca junto. Por isso "Voltar" na escolha da
    origem caía na Home, e "Trocar o destino" na rota recomendada
    (`backToSelection('/destino')`), sem achar a busca, abria a escolha
    antiga por categorias.
  - **Correção:** `openExpositorDetails` e `ExpositorDetailsScreen` aceitam
    uma ação opcional `onCreateRoute`. A busca passa a dela, que fecha os
    detalhes e segue o fluxo de destino a partir da própria busca
    (`selectDestination` → `continueAfterDestination`). A pilha fica Home →
    Busca → Origem. As outras entradas (aba Expositores, favoritos, visitas,
    navegação) continuam no `startRouteTo` de antes.
- **Achado 2 — abrir a busca encerrava a viagem.**
  - **Causa:** `openSearch()` chamava `finishNavigation()` ao abrir.
  - **Correção:** a chamada saiu de `openSearch()`. Pesquisar, favoritar,
    adicionar na lista ou fechar a busca não mexem em origem, destino, rota
    nem checkpoints. Só o pedido explícito de rota nova encerra a viagem
    anterior ("Rotas" num resultado, ou "Criar rota até aqui" dos detalhes
    abertos pela busca), como já acontece nos atalhos da Home.
- **Achado 3:** o texto da revisão chegou cortado e este item não foi
  recebido; nada foi alterado por conta dele.

### Decisões técnicas e por quê
- **Ação opcional nos detalhes, e não um `startRouteTo` com parâmetro de
  "preservar pilha".** Quem conhece o contexto (a busca) decide o que fazer;
  o shell e as demais entradas não mudam.
- **`finishNavigation()` antes de escolher o destino em "Rotas".** É o mesmo
  efeito que `startRoute`/`startRouteTo` tinham, agora no momento do pedido
  de rota e não ao abrir a busca. A origem é perguntada de novo.

### Como testar
```
flutter test --no-pub test/features/search/global_search_flow_test.dart
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter test`: **888/888** (+2); `flutter analyze` sem achados.
- **Novo `global_search_flow_test.dart`** (2 casos), no app em abas completo
  sobre a base real importada:
  1. busca → BONATTO → detalhes → "Criar rota até aqui" → origem, com a
     busca ainda na pilha; "Voltar" volta à busca com o termo; "Trocar o
     destino" volta à busca, nunca à escolha por categoria; uma busca só na
     pilha;
  2. com viagem em curso (origem, destino e rota calculada), abrir a busca,
     favoritar um POI e fechar a busca mantêm origem, destino e a mesma
     rota; "Rotas" num cruzamento começa a rota nova.
- **Os testes pegam os defeitos.** Com cada defeito reintroduzido
  temporariamente, o teste correspondente falhou: com o `finishNavigation()`
  de volta em `openSearch`, a origem virou `null`; com o `startRouteTo`
  forçado nos detalhes, a busca sumiu da pilha. Depois o código foi
  restaurado.

### Problemas encontrados e como foram resolvidos
- **O teste de fluxo travava no fechamento dos bancos.** A gravação do
  favorito disparada no tempo simulado do teste deixava a fila de escrita
  parada. Passou a ser feita em `runAsync`, e o app é desmontado antes do
  tearDown.

### Pendências / próximos passos
- Receber o texto do Achado 3 da revisão.
- Revisão do Codex destas correções; teste no aparelho.

## [F5.2 — revisão do Codex, achado 3] Pedido de rota protegido e confirmação de troca de viagem — 2026-10-19

### O que foi implementado
- **Achado 3 — toques repetidos na folha de ações.**
  - **Causa-raiz:** o callback de "Rotas" (e o "Criar rota até aqui" dos
    detalhes abertos pela busca) chamava `Navigator.pop()` **antes** de
    entrar em `_routeTo`, onde estava a trava `_selecting`. Dois
    acionamentos antes do rebuild faziam dois `pop()`: o primeiro fechava a
    folha e o segundo podia fechar a própria busca ou outra tela. A seleção
    era feita uma vez só, mas a pilha já estava errada.
  - **Correção:** um caminho único, `_requestRoute`, protegido por inteiro:
    1. a trava é conferida e ligada antes de qualquer `pop()`;
    2. a folha ou os detalhes são fechados uma única vez;
    3. lugar sem nó roteável é recusado sem mexer na viagem;
    4. a confirmação de troca (abaixo);
    5. rota nova: `finishNavigation` → `selectDestination` →
       `continueAfterDestination`;
    6. a trava é desligada num `finally`, em sucesso, falha, cancelamento ou
       tela descartada.

    A trava vale na lógica, não só no botão desabilitado.
- **Confirmação de troca de viagem (regra de produto aprovada).** Não
  existia. Se o visitante está seguindo uma rota (sessão de checkpoints
  iniciada), "Rotas" e "Criar rota até aqui" perguntam: "Você já está
  seguindo uma rota. Deseja substituí-la pelo novo destino?", com as opções
  "Manter rota atual" e "Iniciar nova rota".
  - Manter, ou fechar o diálogo, preserva origem, destino, rota e
    checkpoints.
  - Iniciar encerra a viagem uma vez e segue o fluxo de rota nova.
  - Sem viagem ativa, não há diálogo.
- **API de testes da tela:** `onOpenExpositor` passa a receber a ação de
  rota da busca, e `hasActiveTrip` pode ser injetado. O padrão de
  `hasActiveTrip` é a sessão de checkpoints do controller.

### Decisões técnicas e por quê
- **"Viagem ativa" = navegação iniciada (sessão de checkpoints).** É o que
  "seguindo uma rota" descreve. Com rota apenas calculada e ainda não
  iniciada, não há confirmação, como antes; essa definição pode ser
  revista.
- **A roteabilidade é checada antes de encerrar qualquer coisa.** Um lugar
  sem rota nunca derruba a viagem atual.

### Como testar
```
flutter test --no-pub test/features/search/
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter test`: **900/900** (+12); `flutter analyze` sem achados.
- **Novo `global_search_route_request_test.dart`** (11 casos):
  - A: dois toques no mesmo quadro;
  - B: callback chamado duas vezes, pela folha e pelos detalhes;
  - C: seleção pendente com `Completer`;
  - D: falha e destravamento;
  - E: volta à busca, destravada;
  - F: busca descartada com seleção pendente;
  - lugar sem rota não encerra a viagem;
  - sem viagem ativa, sem diálogo;
  - "Manter rota atual";
  - fechar o diálogo tocando fora;
  - "Iniciar nova rota", com um segundo pedido descartado enquanto o
    diálogo está aberto.

  Os casos contam `pop()`, seleções, chamadas de `finishNavigation` e telas
  de origem empurradas.
- **`global_search_flow_test.dart`** (+1, base real): navegação iniciada →
  "Rotas" → confirmação; "Manter" preserva a mesma rota e a mesma sessão;
  "Iniciar nova rota" zera a sessão e pergunta a origem. Os dois casos dos
  achados 1 e 2 continuam passando.
- **Os testes pegam o defeito:** com a ordem antiga reintroduzida
  temporariamente (fechar antes da trava), B e C falharam com 2 `pop()`. O
  caso A passa mesmo assim, porque o próprio framework ignora toques numa
  rota que está sendo fechada; quem cobre a lógica são B e C. O código
  correto foi restaurado.

### Problemas encontrados e como foram resolvidos
- Com a operação pendente (diálogo aberto ou seleção esperando), a barra de
  progresso anima e `pumpAndSettle` não assenta. Os testes passaram a
  avançar quadros com tempo.

### Pendências / próximos passos
- Nova auditoria independente do Codex; teste no aparelho.
- Decidir se uma rota apenas calculada, ainda não iniciada, também conta
  como viagem ativa.

## [F5.2 — segunda auditoria do Codex] Falha na consulta de roteabilidade tratada — 2026-10-19

### O que foi implementado
- **Causa-raiz.** Em `_requestRoute`, a consulta `await _isRoutable(place)`
  (que vai ao SQLite) ficava dentro de um `try/finally` sem `catch`; só a
  etapa seguinte, `select(place)`, tinha tratamento. Se a consulta lançasse
  depois de a folha já ter mostrado "Rotas", a exceção escapava sem
  mensagem. Como os botões disparam `_requestRoute` sem `await`, virava um
  erro assíncrono não tratado.
- **Correção** (`global_search_screen.dart`): a consulta ganhou `try/catch`
  próprio. Na falha:
  - aparece uma única mensagem amigável ("Não foi possível selecionar este
    destino. Tente novamente."), mostrada no contexto da busca, que continua
    montada mesmo com a folha já fechada;
  - nenhuma navegação nem `pop()` adicional;
  - a viagem fica intacta, porque nada dela foi tocado até ali;
  - o `finally` existente libera a trava para uma nova tentativa.

### Decisões técnicas e por quê
- **Mesma mensagem das outras falhas de seleção.** O visitante não precisa
  distinguir "não consegui verificar" de "não consegui escolher"; nos dois
  casos a ação é tentar de novo.

### Como testar
```
flutter test --no-pub test/features/search/
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter test`: **903/903** (+3); `flutter analyze` sem achados;
  `git diff --check` limpo.
- **Regressão** (`global_search_route_request_test.dart`): a 1ª consulta de
  roteabilidade é bem-sucedida e mostra "Rotas"; a 2ª, ao pedir a rota,
  lança. O teste verifica:
  - nenhuma exceção não tratada e uma única mensagem;
  - viagem preservada (`finishNavigation` não chamado, nada escolhido,
    nenhum diálogo);
  - nenhuma navegação e só a folha fechada;
  - trava liberada;
  - nova tentativa completa, com confirmação e rota nova.

  Sem a correção, o teste falha: a exceção "SQLite indisponível" escapa e
  nenhuma mensagem aparece.
- **Complementares:**
  - botão Voltar do Android no diálogo de troca: o mesmo que "Manter rota
    atual";
  - pela navegação real (busca → "Rotas" → origem escolhida na interface →
    rota recomendada → "Trocar o destino"), a volta à busca, sem chamar
    `backToSelection()` no teste.

### Problemas encontrados e como foram resolvidos
- Nenhum além do próprio achado.

### Pendências / próximos passos
- Nova auditoria do Codex; teste no aparelho.

## [F5.2 — ajuste de UX] Busca na própria Home, sem tela separada — 2026-10-19

### O que foi implementado
- **Pedido do usuário após o teste no Android:** a busca deve acontecer na
  própria Home. Antes, tocar em "Para onde você quer ir?" abria uma tela de
  busca separada.
- **`HomeScreen`** (`lib/features/home/home_screen.dart`) passou a ter
  estado. A barra vira o próprio campo de texto, no mesmo lugar e com o mesmo
  visual, com foco e teclado abertos.
  - As sugestões aparecem num `OverlayPortal` ancorado logo abaixo da barra,
    da largura dela até o fim da área da aba (acima do teclado e da barra
    inferior). Elas sobrepõem o conteúdo só enquanto há termo; sem termo, a
    Home aparece e responde normalmente.
  - O "×" do campo fecha a busca e restaura a Home.
  - Com a busca aberta, o Voltar do Android fecha a busca primeiro
    (`PopScope`).
  - Atalhos, cartão da planta, barra inferior e identidade visual ficaram
    iguais.
- **`GlobalSearchPanel`** (`lib/features/search/global_search_panel.dart`)
  substitui a antiga `GlobalSearchScreen`. É a mesma lógica já auditada,
  agora sem `Scaffold` próprio: busca offline, relevância, endereços,
  ações por tipo, detalhes do expositor, confirmação de troca de viagem,
  trava contra toques repetidos e tratamento de erros. O termo vem da barra
  (`query`), e `onRouteRequested` avisa a Home quando um pedido de rota
  segue para a escolha da origem.
- **Navegação** (`app_shell.dart`). Como não há mais tela de busca na pilha,
  o shell perdeu `openSearch()` e ganhou `noteDestinationFromHomeSearch()`.
  Com essa marca, "Trocar o destino" (`backToSelection('/destino')`) volta à
  Home, que mantém a busca aberta com o termo, em vez de abrir a escolha por
  categoria. `startRoute` e `startRouteTo` desfazem a marca, e as outras
  entradas mantêm o comportamento de antes. "Voltar" da origem cai na Home
  com a busca aberta (a Home fica montada embaixo). Abrir a busca não encerra
  a viagem.

### Decisões técnicas e por quê
- **`OverlayPortal` em vez de reorganizar o layout da Home.** A lista
  (`ListView`) da Home continua idêntica; as sugestões ficam por cima só
  enquanto há termo. O overlay herda o contexto da Home (navegador da aba,
  mensagens, armazenamento), então as ações funcionam como antes.
- **Painel montado durante toda a busca.** Assim os lugares carregados e a
  trava de pedido de rota sobrevivem a apagar e redigitar o termo.

### Como testar
```
flutter test --no-pub test/features/home/home_screen_test.dart test/features/search/ test/features/shell/app_shell_test.dart
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter test`: **907/907**; `flutter analyze` sem achados; `git diff
  --check` limpo.
- **Home (+4):**
  - tocar na barra a torna editável, com foco e teclado, sem abrir tela
    nenhuma;
  - as sugestões ficam abaixo da barra, sem substituir a Home;
  - "×" restaura a Home e fecha o teclado;
  - o Voltar do Android fecha primeiro a busca.
- **Shell:**
  - a barra vira campo na Home e os atalhos seguem para a escolha por
    categoria;
  - "Trocar o destino" volta à Home com a marca e à escolha por categoria
    sem ela; um atalho desfaz a marca.
- **Painel:** os testes de widget e os de pedido de rota (achado 3, segunda
  auditoria, confirmação de troca) foram mantidos, montados num hospedeiro
  mínimo (campo + painel).
- **Fluxo com a base real (4):**
  - voltar da origem cai na Home com a busca;
  - "Trocar o destino" pela tela de rota recomendada volta à Home com o
    termo;
  - abrir, usar e fechar a busca preservam a viagem;
  - confirmação de troca com a navegação iniciada.

### Problemas encontrados e como foram resolvidos
- A Home foi montada a partir de dois trechos e ficou com quebras de linha
  misturadas; foi normalizada.
- Os arquivos novos de busca e o teste do shell passaram pelo `dart format`.
  O teste do shell já estava formatado no commit; a diferença ficou só nos
  trechos acrescentados.

### Pendências / próximos passos
- Nova revisão do Codex; novo APK só com autorização; validação no aparelho.

## [F5.2 — revisão do Codex da busca na Home] Sugestões presas à barra e foco ao trocar de aba — 2026-10-19

### O que foi implementado
- **Achado 1 — sugestões desalinhadas.**
  - **Causa:** `_buildSuggestions` media a barra durante o build
    (`localToGlobal`) e fixava o resultado num `Positioned`. Um listener de
    rolagem reconstruía a Home a cada pixel rolado, e a posição ficava sempre
    um quadro atrasada. Com o teclado aberto fora do app em abas, o painel
    descia até o fim da tela, atrás do teclado.
  - **Correção** (`home_screen.dart`):
    - `LayerLink` com `CompositedTransformTarget` na barra e
      `CompositedTransformFollower` no painel. A posição é aplicada na
      pintura, a cada quadro, sem reconstruir nada.
    - A largura sai das restrições do overlay (`LayoutBuilder`), com a mesma
      margem do cabeçalho (`_barInset`, fonte única), e é refeita no próprio
      layout quando a tela muda de tamanho.
    - A altura disponível (até o fim do overlay da aba ou o topo do teclado,
      o que vier antes) é medida depois do layout, em `addPostFrameCallback`.
      Só é medida quando muda algo (abrir a busca, tamanho do overlay,
      `MediaQuery`, fim da rolagem) e só reconstrói se o valor mudar.
    - Um `ClipRect` nos limites do overlay impede o painel de invadir teclado
      ou barra inferior.
    - O listener de rolagem foi removido.
- **Achado 2 — foco preso na Home oculta.**
  - **Verificação:** no Flutter instalado (3.47.5), o próprio `IndexedStack`
    envolve as abas não selecionadas em `ExcludeFocus` (`indexed_stack.dart`,
    linha 68). Por isso, ao trocar de aba, o campo já perdia o foco e o
    teclado fechava, e o teste do comportamento passa com ou sem a correção.
  - **Correção mantida:** `AppShellState.selectTab` retira o foco ao trocar
    de aba, para garantir o comportamento sem depender desse detalhe interno
    do framework (versões anteriores não excluíam o foco). O termo
    permanece; voltar à Início não reabre o teclado; o visitante retoma
    tocando na barra.

### Decisões técnicas e por quê
- **Altura medida depois do layout, e não por camada.** O
  `CompositedTransformFollower` resolve a posição, mas não informa ao layout
  quanto espaço sobra abaixo da barra. Durante a rolagem, a altura pode
  ficar momentaneamente menor ou maior; o `ClipRect` cobre o intervalo, e
  ela é refeita ao fim da rolagem.

### Como testar
```
flutter test --no-pub test/features/home/home_screen_test.dart test/features/shell/app_shell_test.dart
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- `flutter test`: **912/912** (+5); `flutter analyze` sem achados; `git diff
  --check` limpo.
- **Home (+4)**, em tela de celular pequena (390 × 620), em que a Home rola:
  - rolagem: alinhamento conferido no meio do gesto, um quadro após cada
    passo, e no fim; o termo não muda;
  - redimensionamento para 600 × 700: largura igual à da barra e posição
    logo abaixo dela;
  - teclado de 300 px (`viewInsets`): o painel termina acima dele e o
    resultado continua tocável; ao fechar o teclado, o painel volta a
    ocupar o espaço;
  - os atalhos não se movem com as sugestões abertas.
- **Os testes pegam o defeito:** com o posicionamento antigo reintroduzido
  temporariamente:
  - no meio da rolagem, o painel ficou em y 220 com a barra exigindo 200;
  - com o teclado, terminou em y 608 com limite de 308.

  O código corrigido foi restaurado.
- **Shell (+1):** no app em abas real, a busca aberta com termo; troca para
  Minha feira, Expositores e Mais (sem foco, teclado fechado, campo sem
  conexão de entrada) e volta para a Início (termo preservado, teclado
  fechado, retomada tocando na barra); os atalhos continuam na escolha por
  categoria.

### Problemas encontrados e como foram resolvidos
- Os testes procuravam o campo da aba oculta e não o achavam: era preciso
  `skipOffstage: false` também no localizador interno.

### Pendências / próximos passos
- Nova revisão independente; validação no aparelho com novo APK, quando
  autorizado.

## [F5.2 — acabamento] Barra de busca sem contorno interno — 2026-10-19

### O que foi implementado
- **Problema visto no Android:** ao tocar em "Para onde você quer ir?",
  aparecia um contorno azul arredondado em volta do texto, parecendo um
  segundo campo dentro da barra branca.
- **Causa (verificada no código).** O tema do app (`expogo_theme.dart`)
  define para todos os campos `focusedBorder` como `OutlineInputBorder` azul
  (`primary`, 1,6 px) e `enabledBorder` cinza. O campo da barra usava
  `InputDecoration.collapsed`, que só zera `border`. O `applyDefaults` do
  Flutter preenche as bordas nulas a partir do tema
  (`focusedBorder ?? theme.focusedBorder`), então o campo focado herdava o
  contorno azul, e sem foco herdaria o cinza.
- **Correção** (`home_screen.dart`, só o campo da barra): decoração explícita
  com `isCollapsed`, `contentPadding` zero, `filled: false` e todas as bordas
  (`border`, `enabled`, `focused`, `disabled`, `error` e `focusedError`) em
  `InputBorder.none`. O tema global não mudou; os demais campos do app
  continuam como antes.

### Decisões técnicas e por quê
- **Corrigir o campo, e não o tema.** O contorno do tema é o desejado nas
  outras telas (escolha de destino, origem, expositores).

### Como testar
```
flutter test --no-pub test/features/home/home_screen_test.dart
flutter analyze --no-pub
flutter test --no-pub
```

### Resultados dos testes
- **Novo teste na Home**, com o tema real: a decoração efetiva do campo não
  tem nenhuma borda nem preenchimento próprio, focado (antes e depois de
  digitar) e sem foco; o cursor e o "×" continuam. Antes da correção, falhou
  com `OutlineInputBorder` herdado do tema.
- `flutter test`: **913/913**; `flutter analyze` sem achados; `git diff
  --check` limpo. Os testes de rolagem, redimensionamento e teclado das
  sugestões continuam passando.

### Problemas encontrados e como foram resolvidos
- Nenhum além do próprio achado.

### Pendências / próximos passos
- Revisão; conferir no aparelho com novo APK, quando autorizado.

## [Integração F5.1C.2 + F5.2] Eixos do Anexo Oeste e busca global na mesma base — 2026-10-19

### O que foi implementado
- **Branch de integração `integ/f51c2-f52`**, no worktree novo
  `ExpoGo-INT`, criada a partir da F5.1C.2. As pastas de origem e a `main`
  não foram alteradas.
- **Commits de origem**, ambos sobre a base comum `19dcfe6`:
  - F5.1C.2: `7bc77bcd8181864722516b408aae52c704040c85`
    (`feat(f51c2): ajustar eixos do Anexo Oeste`);
  - F5.2: `3185289efe5b197384904b1f6940e2ce8e5ae3a3`
    (`feat(f52): integrar busca global na Home`).
- **Merge `--no-ff`:** `7712f22720b337d7d519abc53309f577f3a3d2ac`.

### Decisões técnicas e por quê
- **Conflito único, neste log.** As duas fases só acrescentavam entradas no
  fim do arquivo, no mesmo ponto. O Git espalhou o conflito em dois blocos,
  porque alinhou linhas comuns dos dois lados (cabeçalhos repetidos). Em vez
  de editar os marcadores à mão, o arquivo foi refeito a partir das três
  versões do índice: base + acréscimo da F5.1C.2 + acréscimo da F5.2. Antes,
  verificou-se que cada lado era só acréscimo sobre a base. A ordem é
  cronológica (07 e 08/10, depois 19/10), e nenhuma entrada foi alterada.
- **Nenhum outro arquivo conflitou.** Os 16 arquivos de código e testes da
  F5.2 entraram idênticos ao commit dela, e a base espacial, a campanha e os
  testes da F5.1C.2 continuaram idênticos ao commit dela.
- **A planta do mapa** (`assets/map/planta_abcasa_2026.png`, fora do git) foi
  copiada da pasta original, com SHA-256 conferido
  (`29eaa2b9871f6e7e56bffa5edbb9a4351bf86052b310906d80c78e77ecc81e08`).

### Como testar
```
flutter analyze --no-pub
flutter test --no-pub
python -W ignore -m unittest tool/geometry_campaign/test_campaign*.py
python -W ignore -m unittest discover -s tool/approach_audit -p "test_*.py"
python tool/geometry_campaign/campaign.py validate tool/geometry_campaign/lote_f51c2.json
```

### Resultados dos testes
- `flutter analyze`: sem achados.
- `flutter test`: **929/929**, isto é, 913 da F5.2 mais os 16 novos da
  F5.1C.2, como previsto no diagnóstico de integração. Inclui a busca na
  Home, expositores, cruzamentos e POIs, favoritos e visitas, troca de
  viagem, rotas com A*, checkpoints e os testes de rota sobre a base real.
  Os testes da busca que usam a base real (fluxo de busca e catálogo)
  passaram sobre os eixos novos da F5.1C.2.
- **Python:**
  - campanhas: M3.2.3B 41, F5.1A 43, F5.1B 69, F5.1B.1 69, F5.1C.1 30 e
    F5.1C.2 48, todas OK;
  - os 26 testes pulados dependem da planta de referência local
    (`assets/reference/`), que fica fora do git e não foi copiada para o
    worktree;
  - `approach_audit`: 221/221;
  - `campaign.py validate lote_f51c2.json`: "APLICADO; derivação conferida".
- **Integridade:** os quatro CSVs têm os hashes da saída da F5.1C.2
  (`nos.csv` 36663124…, `arestas.csv` c58d92ef…, `arestas_geometria.csv`
  fd11dfa7…, `referencias_ponto.csv` 79e2cf7c…). Continuam 1.100 nós e
  2.112 arestas, com os mesmos ids; a única troca é E2122 → E2142, da
  própria F5.1C.2. Nenhuma alteração em `pubspec`, esquema do banco,
  importador, roteamento ou checkpoints.

### Problemas encontrados e como foram resolvidos
- `flutter pub get` resolveu as dependências, mas terminou com erro de
  ambiente: o Windows sem Modo de Desenvolvedor não cria os links simbólicos
  dos plugins de desktop. Como efeito colateral, reescreveu 7 arquivos
  gerados de plugins (linux, macos, windows) só com fim de linha diferente;
  o `git diff` mostra zero linhas alteradas. Esses arquivos não entram neste
  commit.

### Pendências / próximos passos
- **F5.2:** validada no Android anteriormente, com APK da base espacial da
  F5.1C.1; falta conferir a busca sobre a base nova.
- **F5.1C.2: continua PENDENTE de validação física**, e não está encerrada.
  Os testes no aparelho exigem APK certificado com
  `conferir_apk.py --adb` contra o `lote_f51c2.json`.
- Rodar os 26 testes Python que dependem da planta de referência onde ela
  estiver disponível.
- A `main` só recebe a integração depois da validação física e de
  autorização; push também só com autorização.

## [Integração F5.1C.2 + F5.2 — encerramento] APK integrado certificado e validado no Android — 2026-10-20

### O que foi implementado
- **Integração** da F5.1C.2 com a F5.2 na branch `integ/f51c2-f52`
  (worktree `ExpoGo-INT`):
  - merge `--no-ff`: `7712f22720b337d7d519abc53309f577f3a3d2ac`;
  - commit de registro: `75a3903ab37d37b1c6904e7a9c6a13e396f1f876`;
  - commits de origem: F5.1C.2 `7bc77bc` e F5.2 `3185289`, sobre a base
    comum `19dcfe6`.
- **APK release integrado**, gerado em 20/10/2026 às 13:05 a partir do
  `75a3903`:
  - SHA-256 `8d2e8ae0508ed9d0779b027d586ff989bbe8a2b48533ae706dbc88c79d82106d`;
  - 54.384.321 bytes; `com.expogo.expogo` 1.0.0 (versionCode 1);
  - assinado com o mesmo certificado dos APKs anteriores.
- **Instalação** com `adb install -r` no aparelho autorizado (2409BRN2CA),
  em 20/10/2026 às 13:17. Os dados foram preservados: a data da primeira
  instalação continua 18/09/2026; não houve desinstalação, `pm clear` nem
  remoção de banco.
- Nenhuma alteração de código, testes ou assets nesta etapa; só este
  registro.

### Decisões técnicas e por quê
- **Certificação em duas camadas, antes e depois de instalar:**
  - o `conferir_apk.py` com `lote_f51c2.json`, no APK gerado e no APK
    puxado do aparelho (`--adb`);
  - uma extração independente dos assets do APK, que conferiu também
    `expositores.csv`, `pois.csv` e a planta do mapa.
- **Presença da F5.2 conferida no binário, não pela lista de arquivos.**
  Textos exclusivos da F5.2 (o diálogo de troca de rota, "Manter rota
  atual", "Iniciar nova rota", "Cruzamento da …" e as chaves da busca)
  aparecem no código compilado (`libapp.so`). Eles não aparecem no APK
  anterior da F5.1C.2, que serviu de controle.
- **Os 26 testes Python que dependem da planta** rodaram com uma cópia
  temporária e idêntica da planta oficial em `assets/reference/`, criada
  só para a execução e removida em seguida. A planta do mapa e a planta de
  referência são byte a byte iguais (`29eaa2b9…0e08`).

### Como testar
```
flutter analyze --no-pub
flutter test --no-pub
python -W ignore -m unittest tool/geometry_campaign/test_campaign*.py   # com a planta em assets/reference/
flutter build apk --release
python tool/geometry_campaign/conferir_apk.py build/app/outputs/flutter-apk/app-release.apk --manifesto tool/geometry_campaign/lote_f51c2.json
python tool/geometry_campaign/conferir_apk.py --adb --manifesto tool/geometry_campaign/lote_f51c2.json
```

### Resultados dos testes
- **Validação automatizada:**
  - Flutter: **929/929**; `flutter analyze` sem achados.
  - Python com a planta: **259/259**, nenhum pulado:
    - F5.1A 43, F5.1B 69, F5.1B.1 69, F5.1C.1 30 e F5.1C.2 48;
    - incluem os 26 testes contra a planta, antes pulados, todos
      aprovados (piso e paredes, fachadas, acessos e os eixos das Ruas 1,
      7 e 9).
  - Codex: auditoria independente da integração aprovada.
- **Certificação espacial:** os quatro CSVs no APK gerado e no APK
  instalado têm os hashes da saída da F5.1C.2:
  - `nos.csv` 36663124…;
  - `arestas.csv` c58d92ef…;
  - `arestas_geometria.csv` fd11dfa7…;
  - `referencias_ponto.csv` 79e2cf7c….

  O APK instalado tem o mesmo SHA-256 do APK gerado.
- **Validação no Android, confirmada pelo usuário:**
  - Home funcionando e planta carregando;
  - favoritos e lista de visitas preservados após a atualização e a
    reimportação da base;
  - reabertura do app funcionando;
  - funcionamento das rotas testadas.
- No log do aparelho, desde a instalação, nenhuma exceção do Flutter,
  crash ou ANR do ExpoGo.

### Problemas encontrados e como foram resolvidos
- **A primeira abertura assistida não pôde ser concluída pela leitura da
  tela.** O aparelho entrou na tela de bloqueio, que não foi desbloqueada
  remotamente. A Home, a planta, os favoritos, as visitas e a reabertura
  foram conferidos pelo usuário no próprio aparelho.
- **Comando inadequado para abrir o app:** usou-se primeiro o `adb shell
  monkey`, que além de abrir o app injeta um evento aleatório; nas duas
  vezes, esse evento abriu a gaveta de notificações. Passou-se a usar
  `am start -n com.expogo.expogo/.MainActivity`, que não gera toque. Uma
  captura que registrou notificações pessoais foi apagada na hora, e as
  capturas seguintes passaram a ler só elementos do ExpoGo.

### Pendências / próximos passos
- **Ressalva sobre as rotas:** o usuário confirmou o funcionamento das
  rotas testadas, mas não especificou quais dos cinco trajetos previstos
  foram percorridos. Por isso, este registro **não** declara cobertura
  individual de cada cenário; a cobertura por trajeto fica pendente de
  registro.
- **F5.1C.3** (Rua 6 fantasma; prioridade de BONATTO, PA0704)
  permanece pendente.
- **A F5.1 como um todo não está encerrada.**
- A `main` só recebe a integração com autorização (`--ff-only` a partir
  de `integ/f51c2-f52`); push também só com autorização.

## [F5.3.1] ADR-F53-001: edição, pacote de dados e identidade de lugar — 2026-10-20

### O que foi implementado
Só documentação: nenhum código, CSV, planta ou banco foi alterado.

- **`docs/ExpoGo_ADR_F53_001.md` (novo):** decisões D1–D10 sobre a edição
  `abcasa-2026`, a identidade de lugar `(editionId, tipo, idLocal)`, ids
  estáveis, revisões, dados do visitante por edição, ativação segura,
  pacote com manifesto, limites do importador e divisão F5.3/F5.4. Cada
  decisão tem critérios de aceitação verificáveis. O ADR traz também o
  plano de migração não destrutiva de `expogo_usuario.db` (v0 → v1) e a
  ordem de implementação.
- **`CLAUDE.md`:**
  - nova §0.3 (decisão posterior, ainda não implementada);
  - nota no §4 registrando favoritos, lista de visitas, gastos/orçamento e
    orientação por voz como extensão aprovada na M3 (a lista original foi
    mantida);
  - parágrafo do pacote da edição no §7.4;
  - os dois bancos SQLite e suas regras no §18;
  - contrato do pacote e divisão F5.3/F5.4 no §19;
  - faixas de requisitos atualizadas no §20–21.
- **`docs/requisitos_v2.md`:**
  - nova etiqueta `[EXTENSÃO]`;
  - RF45–RF49 (edição e revisão, validação e ativação do pacote, dados do
    visitante por edição, importação da planilha, planta vinda do
    manifesto) e nota de contrato no RF43;
  - RN20 (ids estáveis) e RN21 (o importador não cria grafo);
  - RNF14 (integridade do pacote);
  - nota sobre os itens de RF22–RF39 já implementados como extensão.

### Decisões técnicas e por quê
- **`abcasa-2026` é um identificador declarado.** Os CSVs não trazem edição
  nem ano (o único "2026" é o id da aresta `E2026`). O ano vem da planta
  oficial, e o ADR ancora a revisão 1 nos hashes da F5.1C.2.
- **Conflito documental resolvido com o usuário antes de editar.** O
  `CLAUDE.md` §4 e os requisitos punham favoritos, visitas, orçamento e voz
  fora do MVP, mas eles estão implementados desde a M3. Decisão: registrar
  como extensão aprovada, preservando o histórico, sem mover para o núcleo
  do MVP.
- **Duas decisões em aberto da proposta, fechadas pelo usuário:**
  - um id retirado pode voltar, como a mesma entidade, só com confirmação
    explícita no manifesto;
  - o importador da F5.3 atende só a planilha da ABCasa.
- **Recomendações confirmadas e incorporadas:**
  - manter os caminhos atuais dos CSVs, com o manifesto ao lado;
  - planta fora do git, com hash registrado;
  - validação espacial quando uma atualização alterar associações em
    `nos.csv`;
  - gastos de expositores removidos preservados;
  - `packageVersion` inteiro crescente;
  - remoção das tabelas legadas do `CorridorSeeder` adiada;
  - sem IA.
- **Armadilha registrada para a migração:** num banco com
  `user_version = 0`, o sqflite chama `onCreate` (e não `onUpgrade`), mesmo
  com as tabelas existentes. O ADR exige detectar o esquema legado e
  confirmar esse comportamento por teste na primeira etapa.

### Como testar
Etapa só de documentação. Conferências feitas:
```
git status --short          # só os 3 documentos e o ADR novo
git diff --stat
git diff --check
```

### Resultados dos testes
- Nenhum teste executado: nenhum código foi alterado. A referência continua
  a da `main` `837986c` (Flutter 929/929, Python 259/259).
- Os quatro CSVs espaciais e a planta não foram tocados.

### Problemas encontrados e como foram resolvidos
- O conflito entre o `CLAUDE.md` §4 / RF22–RF39 e os recursos já
  implementados de "Minha feira". Parei antes de editar a parte afetada e
  registrei a decisão do usuário (extensão aprovada).

### Pendências / próximos passos
- **F5.3.2:** migração do banco do visitante (v0 → v1). Não iniciada;
  aguarda autorização.
- **Inconsistências antigas observadas, fora do escopo desta etapa e não
  alteradas:**
  - RF08, RF10 e RN05 dos requisitos ainda falam em metros, o que contradiz
    a decisão 1 (peso não é metro);
  - `docs/base_espacial/README.md` ainda cita 1.099 nós e 2.127 arestas.
- **Documentos a atualizar nas etapas de implementação:**
  - `docs/base_espacial/README.md` (manifesto e importador);
  - `assets/map/README.md` (hash da planta no manifesto);
  - `tool/geometry_campaign/README.md` (`conferir_apk` pelo manifesto);
  - comentários de `app_database.dart` e `minha_feira_store.dart`.

### [F5.3.1 — correções pós-auditoria] Três inconsistências do ADR-F53-001 corrigidas — 2026-10-20

Subentrada da F5.3.1. **Correções exclusivamente documentais:** nenhum
comportamento foi implementado, e nenhum código, banco ou asset foi
alterado.

- **Auditoria independente do Codex.** Apontou três inconsistências
  contratuais no ADR-F53-001 e bloqueou o commit. O escopo arquitetural
  foi aprovado.
- **1. Recuperação (D7 reescrito).**
  - Banco espacial, manifesto e planta formam uma **unidade de
    compatibilidade**: uma revisão só é válida com os três compatíveis.
  - A transação SQLite protege **apenas o banco**. A seleção recuperável da
    revisão ativa (um registro gravado na transação da importação e
    conferido a cada boot) ficou como comportamento a implementar.
  - Sem revisão anterior completa, ocorre **erro controlado**: sem grafo e
    sem navegação. Os arquivos de um APK substituído não continuam
    disponíveis, então, na F5.3, não há fallback entre APKs; isso fica
    para a **F5.4**.
  - Critérios de aceitação A–E: falha após atualizar o APK, primeira
    instalação com pacote inválido, falha entre preparação e ativação,
    revisão anterior indisponível e grafo × planta incompatíveis. Também a
    rejeição de mesma edição e mesma `packageVersion` com conteúdo
    diferente.
- **2. Planta (D8, RNF14, RF49).**
  - A certificação de pacote ou APK oficial exige a imagem **íntegra e
    compatível**: arquivo, bytes, hash e dimensões iguais aos do
    manifesto, com os nós dentro do quadro.
  - A ausência da planta é tolerada **só no ambiente de desenvolvimento**,
    com a visualização técnica do traçado que já existe (`ExpoMapView`).
    Isso não certifica o pacote.
  - Uma planta incompatível **nunca é sobreposta ao grafo**. Hoje o app não
    confere a planta (a imagem é esticada com `BoxFit.fill`); a conferência
    ficou registrada como a implementar.
- **3. Gastos (D2 e migração, §4 do ADR).**
  - A chave `id INTEGER PRIMARY KEY AUTOINCREMENT` é **preservada**, sem
    reconstruir a tabela.
  - `edition_id NOT NULL` será adicionado na futura migração, com
    `ALTER TABLE`.
  - Todas as operações (listar, somar, inserir, apagar) ficam isoladas por
    edição.
  - Favoritos e visitas usam chaves compostas com `edition_id`.
  - Também entraram: testes de migração comparando todos os valores dos
    registros, e uma cópia de segurança consistente e verificada
    (`integrity_check`).
- **Arquivos corrigidos:**
  - `docs/ExpoGo_ADR_F53_001.md`;
  - `docs/requisitos_v2.md` (RF46, RF49, RNF14);
  - `CLAUDE.md`: duas frases que contradiziam as correções, no §19
    (fallback) e no §18 (cópia de segurança).
- **Segunda auditoria do Codex:** confirmou os três bloqueios como
  **RESOLVIDOS**.
- **F5.3.2** (migração do banco do visitante) **ainda não foi iniciada**.

## [F5.3.2A] Contrato e testes de caracterização do banco do visitante v0 — 2026-10-20

### O que foi implementado
Só testes e documentação de teste. Nenhum código de produção, migração,
banco real ou asset foi alterado.

- **`test/data/user/fixtures/legacy_user_database.dart`: fixtures do banco
  legado v0** (`expogo_usuario.db`).
  - `legacySchema` é o SQL congelado das 4 tabelas (`favoritos`, `visitas`,
    `gastos`, `preferencias`), escrito à parte de propósito: não usa o
    criador de esquema de produção, que vai mudar na F5.3.2B.
  - `legacyRows` traz dados fictícios: nulos, aspas, vírgulas, acentos,
    `ordem` com lacunas, gastos de ids 7 e 23 e uma preferência desconhecida.
  - Há três formas de banco (completa, parcial, desconhecida) e um snapshot
    SQL bruto.
  - A forma completa grava a **sequência histórica 90** (`sqlite_sequence`)
    com `MAX(id) = 23`.
- **`test/data/user/legacy_user_database_test.dart`: 9 testes de
  caracterização.**
  - O esquema da fixture é igual ao que o store atual cria, constraints e
    índices implícitos incluídos.
  - Valores brutos, ids, timestamps e sequência sobrevivem a duas
    reaberturas pelo store.
  - O `AUTOINCREMENT` respeita o maior id histórico: o próximo gasto recebe
    **91**, e não 24.
  - A forma dos legados parcial e desconhecido.
  - **O store v0 atual diante deles:** no parcial, cria as tabelas ausentes
    vazias e preserva os favoritos; no desconhecido, abre sem alterar nada.
    Ambos ficam na versão 0.
  - Duas sondas do sqflite: um banco com `user_version = 0` aberto com
    `version: 1` chama **`onCreate`**, não `onUpgrade` (a armadilha prevista
    no ADR-F53-001 §4); e uma exceção no callback desfaz DDL, dados e versão.
- **`test/data/user/MIGRATION_CONTRACT.md`:** cenários executáveis agora,
  pendências M01–M15 da F5.3.2B/C e como substituir as caracterizações do
  store v0 quando a migração existir.

### Decisões técnicas e por quê
- **Trabalho iniciado pelo Codex, aproveitado.** Por engano, o prompt de
  implementação foi enviado primeiro ao Codex, que criou os três arquivos e
  parou sem executar nada. A revisão do Claude conferiu que estavam corretos
  e no escopo, e os aproveitou.
- **Sem esquema v1 improvisado nos testes.** Os cenários que dependem da
  migração (M01–M15) ficaram documentados como pendentes, sem `skip` nem
  teste vazio contando como aprovado: um v1 de teste validaria só uma
  implementação paralela.
- **Caracterização, e não política.** O que o store atual faz com legados
  parcial ou desconhecido é a linha de base para a decisão da F5.3.2B
  (M06/M07), não a regra futura.

### Como testar
```
flutter analyze --no-pub test/data/user
flutter test --no-pub test/data/user/legacy_user_database_test.dart
flutter test --no-pub test/data/user test/features/minha_feira
```

### Resultados dos testes
- `legacy_user_database_test.dart`: **9/9**.
- `test/data/user` mais `test/features/minha_feira`: **42/42**.
- `flutter analyze`: sem achados.
- Todos os testes usam só pastas temporárias exclusivas e o FFI injetado;
  **nenhum dado real foi acessado ou modificado**, e nenhuma pasta
  temporária ficou para trás.

### Problemas encontrados e como foram resolvidos
- **Revisão do Claude sobre os arquivos do Codex (duas lacunas):**
  - os testes de legado parcial e desconhecido só conferiam a própria
    fixture; foram acrescentados os dois testes do store v0 atual diante
    deles;
  - o contrato não avisava que 5 testes caracterizam o store v0 e vão
    deixar de valer, por desenho, na F5.3.2B; foi acrescentada a orientação
    de substituição.
- **Auditoria independente do Codex: APROVADO COM RESSALVAS NÃO
  BLOQUEANTES.** Duas ressalvas, ambas corrigidas:
  1. O comentário do snapshot dizia incluir índices implícitos, mas a
     consulta exclui os `sqlite_autoindex_*`. Só a descrição foi corrigida;
     o comportamento não mudou.
  2. A orientação para substituir o teste de esquema na F5.3.2B mandava
     comparar a fixture com o próprio SQL que a criou, o que seria
     tautológico. Passou a exigir expectativas independentes: colunas via
     `PRAGMA table_info`, chaves, `AUTOINCREMENT` e constraints verificadas
     por comportamento.
- Na saída dos testes, `error Bad state: falha fictícia no callback during
  open, closing...` é o log esperado da sonda de exceção do sqflite, não uma
  falha.

### Pendências / próximos passos
- **M01–M15** (no contrato): migração completa, sequência, orçamento e voz,
  idempotência, banco novo, política para legado parcial ou desconhecido,
  rollback por ponto de falha, encerramento do processo, isolamento por
  edição, item ausente do catálogo, ciclo de vida, cópia de segurança e WAL.
- **Nenhuma migração implementada.** As F5.3.2B/C ainda não foram
  iniciadas.

## [F5.3.2B1] Classificador inerte do banco do visitante — 2026-10-20

### O que foi implementado
Módulos de produção **inertes**: nenhum código do app os importa, e eles
não fazem nenhuma escrita no banco. Não houve integração com o
`MinhaFeiraStore`, cópia de segurança nem migração.

- **`lib/data/user/sql_tokens.dart`:** analisador léxico de SQL para
  comparação estrutural.
  - Preserva literais (com o escape `''`), identificadores entre aspas
    (`"…"`, `[…]`, `` `…` ``), BLOBs, números e operadores compostos (`>=`,
    `<>`, `!=`, `||`, …).
  - Descarta só espaços, comentários e `IF NOT EXISTS` no início.
  - Construções não terminadas ou caracteres desconhecidos lançam erro.
- **`lib/data/user/user_database_schema.dart`:** especificações literais do
  v0 (colunas, PKs, índices automáticos, SQL aceito, `AUTOINCREMENT`),
  de `sqlite_sequence` e de `android_metadata`, além das classes do banco.
  **Não há especificação v1.**
- **`lib/data/user/user_database_inspector.dart`:** classificador
  conservador sobre uma conexão já aberta pelo chamador.
  - **Classes aceitas:** `vazia` e `v0Completo`.
  - **Classes recusadas:** `v0Parcial` (H2), `desconhecido` (H3),
    `naoValidavel`, `v1SemContrato`, `futura`, `versaoInvalida` e
    `ilegivel`.
  - **Validação:** o conjunto exato de objetos em `sqlite_master`; o SQL
    por tokens; colunas, índices da PK, FKs e triggers; `sqlite_sequence`
    existe se, e só se, há `AUTOINCREMENT`.
  - **`android_metadata`:** reconhecimento restrito a `(locale TEXT)`, com
    no máximo uma linha de texto.
  - **Compatibilidade com SQLite antigo:** a capacidade é decidida pela
    versão (`sqlite_version()`): `table_xinfo` a partir do 3.26, e
    `table_info` mais a conferência do SQL abaixo disso (Android 7,
    `minSdk 24`, mantido).
- **`lib/data/user/user_database_snapshot.dart`:** snapshot lógico S0.
  - **S0.app:** objetos, linhas com valor e tipo SQLite (`typeof`), ids,
    `sqlite_sequence`, preferências e `user_version`.
  - **S0.plat:** `android_metadata`.
  - A comparação é **nos dois sentidos**. As únicas tolerâncias são a
    presença e o locale de `android_metadata`.

### Decisões técnicas e por quê
- **Sem "v1 válido".** O ADR-F53-001 fixa só as chaves do v1, não um DDL
  completo aprovado; por isso `user_version = 1` é recusado
  (`v1SemContrato`).
- **Capacidade pela versão, nunca por tentativa.** Um `PRAGMA` desconhecido
  é ignorado em silêncio pelo SQLite e devolveria "tabela sem colunas".
- **Classes que dependem dos arquivos ficaram para a B2.** `nova` e
  `originalAusenteComBackup` exigem olhar o estado dos arquivos, e o
  classificador recebe só uma conexão.
- **S0 não detecta tudo:** não pega uma alteração externa transitória
  desfeita entre duas capturas. Isso está documentado, e a proteção
  contra esse caso é a premissa de processo único (P1 do plano).

### Como testar
```
flutter analyze --no-pub lib/data/user test/data/user
flutter test --no-pub test/data/user/sql_tokens_test.dart test/data/user/user_database_inspector_test.dart test/data/user/user_database_snapshot_test.dart
flutter test --no-pub test/data/user test/features/minha_feira
```

### Resultados dos testes
- **B1: 96 testes aprovados.**
  - `sql_tokens_test` 23: equivalências aceitas, 12 pares que mudam o
    esquema recusados, tokens preservados e construções inseguras.
  - `user_database_inspector_test` 47:
    - todas as classes;
    - o v0 criado pelo `MinhaFeiraStore` real;
    - 19 fixtures adversariais (sem `AUTOINCREMENT`, sem `CHECK`, `CHECK`
      alterado, trigger, índices, view, FK, tipo, `NOT NULL`, padrão,
      `WITHOUT ROWID`, caixa, aspas, `sqlite_stat1`, `sqlite_sequence`
      estranha, objetos sem tabela convencional), todas conferindo que a
      inspeção não altera o banco;
    - 7 variações inválidas de `android_metadata`;
    - caminho alternativo forçado (`3.9.2`) em 8 cenários.
  - `user_database_snapshot_test` 26: divergências nos dois sentidos,
    tolerâncias de S0.plat e os testes de regressão do `rowid`.
- **Relacionados** (`test/data/user` mais `test/features/minha_feira`):
  **138 aprovados**.
- `flutter analyze`: sem achados.
- Todos os testes usam só bancos fictícios em pastas temporárias, sem a
  factory global e sem caminho real do app.

### Problemas encontrados e como foram resolvidos
- **Teste de troca de tipo sem efeito.** Na coluna `INTEGER`, o SQLite
  converte o texto `'…'` de volta para inteiro. O teste passou a usar
  `sqlite_sequence.seq`, que não tem afinidade.
- **Auditoria independente do Codex: um defeito bloqueante, perda
  silenciosa de linhas no S0.**
  - **Causa:** uma coluna declarada `rowid` (ou `_rowid_`, ou `oid`)
    escondia o identificador interno, e linhas com o mesmo valor
    sobrescreviam umas às outras no `Map`.
  - **Correção:** a captura usa o primeiro nome interno não declarado.
    Recusa com `SnapshotCaptureException` quando os três estão escondidos
    ou a tabela é `WITHOUT ROWID`. Detecta chave repetida antes de inserir
    e confere o total com `count(*)`. Nunca produz snapshot parcial.
  - Foram acrescentados 9 testes de regressão, entre eles o exemplo exato
    da auditoria (as duas linhas são preservadas).
  - **Reauditoria do Codex: APROVADO**, com o defeito resolvido.

### Pendências / próximos passos
- **Os módulos continuam inertes:** nenhuma integração com o app, nenhuma
  cópia de segurança, nenhuma migração.
- **Contrato v1 completo pendente**, necessário antes da F5.3.2C.
- **Testes no Android (H8) pendentes,** sob autorização separada:
  - abertura real e `android_metadata` real;
  - mudança de idioma;
  - SQLite antigo de fato (API 24);
  - corrupção com o tratamento do Android.
- **F5.3.2B2/B3 continuam bloqueadas:**
  - trava;
  - proteção bruta;
  - caminhos A e B da cópia de segurança;
  - abertura versionada;
  - pendências P2–P9 do plano.

## [F5.3.2B2.1] Gate inerte de preparação do banco do visitante — 2026-10-21

### O que foi implementado
Uma máquina de estados **inerte**, em Dart puro, em
`lib/data/user/user_database_gate.dart`. Não tem imports, IO, plataforma,
SQLite nem integração com o app: o trabalho real é uma operação injetada
(`PreparationStep`), simulada nos testes.

- **Estados:** `livre`, `emPreparacao`, `entregue` e `incerto`.
  - **Transições permitidas:**
    - `livre` → `emPreparacao`;
    - `emPreparacao` → `entregue`, `livre` ou `incerto`;
    - `entregue` → `livre` ou `incerto` (`releaseDelivery`).
  - `incerto` é **terminal na instância**.
  - **Transições proibidas:** `prepare` fora de `livre` devolve uma recusa
    sem executar a operação; `releaseDelivery` fora de `entregue` lança
    `StateError`.
- **Reentrância:** a verificação e a mudança para `emPreparacao` acontecem
  antes de qualquer `await` e antes de ler o tempo. Uma segunda chamada,
  inclusive de dentro da própria operação, é **recusada na hora**
  (`ocupado`), sem fila.
- **Identidade:** `ProcessIdentity` é um valor abstrato **injetado**, só
  registrado e repassado. Não prova exclusividade.
- **Fonte de tempo monotônica:** `MonotonicClock`, com o `stopwatchClock()`
  (`Stopwatch`) como padrão. O gate nunca lê o relógio civil; uma fonte que
  retroceda é tratada como falha e resulta em `incerto`.
- **Orçamento configurável** (`PreparationBudget`, padrão 3 tentativas e
  15 s), validado em tempo de execução (`maxAttempts >= 1`,
  `maxDuration >= 0`, com `ArgumentError`).
  - A primeira tentativa sempre começa, e o prazo só limita tentativas
    **adicionais**, inclusive na fronteira exata.
  - Com `maxDuration` zero, só a primeira acontece.
  - **Sem cancelamento fictício:** uma tentativa iniciada é aguardada, e o
    resultado tardio é respeitado.
- **Exceções:** qualquer exceção inesperada depois da mudança de estado (da
  operação, da fonte de tempo ou interna) produz uma recusa explícita
  `incerto`. `prepare()` nunca termina em `emPreparacao`.
- **Contrato dos `StepResult`** (o gate confia no que a operação informa e
  não verifica recursos reais):
  - `StepSucceeded`: `entregue`;
  - `StepRetryable`: falha recuperável **sem recursos pendentes**;
  - `StepRefused`: recusa definitiva **sem recursos pendentes**, volta a
    `livre`;
  - `StepUncertain`: dúvida sobre a liberação, vai para `incerto`.

### Decisões técnicas e por quê
- **Escopo autorizado pelo Codex na quarta auditoria do plano:** só a
  máquina de estados. A B2 completa (cópias P/W, prova bruta, `.bak`,
  marcadores) continua bloqueada.
- **`Stopwatch`, e não `DateTime.now`:** o relógio civil pode ser ajustado
  para trás ou para a frente e distorceria o orçamento.
- **Configuração inválida é rejeitada, e não corrigida:** uma duração
  negativa não vira zero em silêncio.

### Como testar
```
flutter analyze --no-pub lib/data/user test/data/user
flutter test --no-pub test/data/user/user_database_gate_test.dart
flutter test --no-pub test/data/user test/features/minha_feira
```

### Resultados dos testes
- **B2.1: 29/29.**
  - Transições válidas e proibidas, reentrância (concorrente e de dentro da
    operação) e estado incerto.
  - Fonte de tempo:
    - lança na primeira leitura;
    - lança depois de uma falha recuperável;
    - retrocede.
  - Orçamento:
    - valores iniciais;
    - configurações inválidas;
    - prazo zero;
    - tentativas esgotadas;
    - fronteira exata de 15 s e 14,999 s;
    - retrocesso do relógio civil sem efeito;
    - `Stopwatch` monotônico;
    - resultado tardio respeitado.
  - Identidades diferentes e iguais em instâncias independentes, e ausência
    de efeitos colaterais.
  - Nenhum teste usa SQLite, arquivos ou esperas reais.
- **Relacionados** (`test/data/user` mais `test/features/minha_feira`):
  **167/167**.
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Primeira auditoria do Codex: BLOQUEADO**, com três achados de gravidade
  média, todos resolvidos:
  1. **Exceção da fonte de tempo:** podia deixar o gate preso em
     `emPreparacao`. Agora há um `try/catch` único depois da mudança de
     estado, e o resultado é `incerto`.
  2. **`DateTime.now` não monotônico e orçamento validado só por `assert`:**
     agora a fonte é monotônica, com validação em tempo de execução e a
     semântica do prazo zero definida.
  3. **Contrato de liberação de recursos** do `StepRefused` não declarado:
     agora está documentado para todos os subtipos.
- **Reauditoria do Codex: APROVADO**, com os três achados resolvidos e
  nenhuma regressão.

### Pendências / próximos passos
- **Limitações:**
  - o estado `incerto` existe **só em memória**, na instância;
  - **não há persistência entre engines** nem entre isolates (isso depende
    do marcador de processo);
  - **nenhuma integração com o app**;
  - **nenhum SQLite, cópia de segurança ou migração**.
- **F5.3.2B2.2 e B3 continuam bloqueadas.**

## [F5.3.2B2.2a] Leitor SQLite somente leitura — 2026-10-21

### O que foi implementado
Um leitor **inerte**, em `lib/data/user/user_database_reader.dart`, sem
nenhuma ligação com o app. Não faz cópia de segurança, migração nem
restauração.

- **`UserDatabaseReader.read(path)`:** abre o banco **exclusivamente** com
  `readOnly: true` e `singleInstance: false`, **sem** `version` e **sem**
  callbacks. Nunca recorre a uma abertura gravável, nem como contingência.
- **Por que somente leitura:** no Android, a abertura somente leitura do
  sqflite (`sqflite_android` 2.4.3, `Database.openReadOnly()`) usa um
  tratamento de corrupção que **não apaga** o arquivo. A abertura gravável
  usa o tratamento padrão do framework, que apaga `.db`, `-journal`, `-shm`
  e `-wal` e recria um banco vazio (confirmado nas fontes da API 37).
- **Reutiliza a B1:** classificação e S0. O S0 só é capturado para as
  classes admitidas (`v0Completo` e `vazia`).
- **Dupla captura com comparação, nesta ordem:**
  1. primeira classificação, que precisa ser admitida;
  2. primeira captura;
  3. segunda classificação, que precisa dar a mesma classe;
  4. só então a segunda captura;
  5. comparação estrita das duas capturas.
- **Cópia defensiva profundamente imutável:** o resultado
  (`UserDatabaseReadCapture`) é uma cópia congelada em todos os níveis
  (`freezeInspection`, `freezeSnapshot`), sem conexão e sem nenhuma
  estrutura mutável compartilhada com os objetos da B1.
- **Resultado como `StepResult` da B2.1:**
  - `StepSucceeded`: captura **só de dados**;
  - `StepRefused`: abertura impossível, classe recusada ou captura
    estruturalmente impossível;
  - `StepRetryable`: divergência entre as capturas ou falha não estrutural;
  - **`StepUncertain` sempre que o `close()` lançar**, com precedência
    sobre qualquer outro resultado.
- **Fechamento em todos os caminhos** antes de devolver.

### Decisões técnicas e por quê
- **Estratégia** escolhida na investigação da B2.2 (alternativa A):
  abertura somente leitura e, numa etapa futura, cópia lógica. Ela
  substitui o protocolo de cópia bruta da revisão 4 do plano.
- **Os contratos da B2.1 bastam:** o valor do `StepSucceeded` é só dado,
  sem recurso transferido; usado com o gate, ele pode ser liberado com
  `closeConfirmed: true`. O gate não foi alterado.
- **Sem `transaction()` e sem `BEGIN`:** o sqflite não abre transação em
  modo somente leitura. A dupla captura é **premissa**, e não prova de
  isolamento.

### Como testar
```
flutter analyze --no-pub lib/data/user test/data/user
flutter test --no-pub test/data/user/user_database_reader_test.dart
flutter test --no-pub test/data/user test/features/minha_feira
```

### Resultados dos testes
- **B2.2a: 30/30.**
  - Aceitos (v0, vazio, com `android_metadata`) e recusados (parcial,
    desconhecido, futura, `v1SemContrato`).
  - Falhas:
    - arquivo inexistente, que **não** é criado;
    - abertura;
    - classificação;
    - captura;
    - `SnapshotCaptureException`;
    - escritor concorrente simulado;
    - classe divergente.
  - Ordem da segunda classificação, inclusive o caso que faria a captura
    lançar.
  - `close` falhando em todos os caminhos, sempre com `StepUncertain`.
  - Somente leitura: opções conferidas, só `SELECT` e `PRAGMA` de leitura,
    e uma escrita direta falha.
  - Imutabilidade profunda.
  - Integração com o gate.
- **Relacionados** (`test/data/user` mais `test/features/minha_feira`):
  **197/197**.
- `flutter analyze`: sem achados.
- Só bancos fictícios em pastas temporárias (FFI).

### Problemas encontrados e como foram resolvidos
- **Auditoria independente do Codex: BLOQUEADO**, com dois achados de
  gravidade média:
  1. **A segunda captura rodava antes de conferir a segunda
     classificação.** A ordem foi corrigida: com uma classificação
     divergente, o resultado é `StepRetryable`, sem a segunda captura.
  2. **O resultado expunha coleções mutáveis da B1.** Foi implementada a
     cópia profunda congelada na fronteira do leitor, sem alterar a B1.
- **Reauditoria: APROVADO COM RESSALVAS**, com uma ressalva baixa. O teste
  de independência da cópia sobrescrevia as referências originais com a
  **segunda** captura, mas o resultado vem da **primeira**.
  - **Correção, só nos testes:** guardar e adulterar as referências da
    **primeira** inspeção e da primeira captura, com `identical()` em
    todos os níveis.
  - O teste agora falha se o leitor devolver referências compartilhadas.

### Pendências / próximos passos
- **Limitações:**
  - **sem isolamento transacional:** duas capturas iguais não provam a
    ausência de uma alteração transitória desfeita entre elas;
  - **journal "quente" e WAL que exija recuperação:** o leitor recusa,
    porque não há contingência gravável (a política está pendente);
  - **testes no Android (H8) pendentes**;
  - **o fechamento nativo não é comprovável** só pelo retorno do
    `close()` do sqflite;
  - **no S0 da B1, um BLOB é texto hexadecimal**, imutável, sem vetor de
    bytes;
  - **nenhuma cópia de segurança, migração, restauração ou integração com
    o app**.
- **B2.2b** (cópia lógica e selo) e **B3** não iniciadas.

## [F5.3.2B2.2b-1] Captura somente leitura do catálogo SQLite original — 2026-10-21

### O que foi implementado
**Objetivo:** observar fielmente o catálogo do SQLite (`sqlite_master`) do
banco do visitante, como insumo de uma futura cópia lógica. Primeira
subetapa da B2.2b. O componente é **inerte**: nenhum código do app o
importa.

- **`lib/data/user/sqlite_catalog_capture.dart`:**
  - `SqliteCatalogCapture().capture(DatabaseExecutor db) → Future<SqliteCatalog>`;
    lança `SqliteCatalogCaptureException` em qualquer falha;
  - `SqliteCatalogCapture.query`, a **única** consulta executada:
    `SELECT rowid AS schema_rowid, type, name, tbl_name, sql FROM sqlite_master ORDER BY rowid`;
  - `SqliteCatalog`: `entries`, `ofType(type)`, `byName(name)` (busca exata)
    e `orderCriterion`;
  - `SqliteCatalogEntry`: `schemaRowid`, `type`, `name`, `tblName` e `sql`
    (`String?`), com igualdade por valor.
- **`test/data/user/sqlite_catalog_capture_test.dart`:** 17 testes.

### Decisões técnicas e por quê
- **Preservação literal:** o `sql` é guardado exatamente como o SQLite o
  devolve, sem tokenizar nem normalizar. Caixa, aspas (`"…"`, `[…]`,
  `` `…` ``), espaços, quebras de linha, comentários e `IF NOT EXISTS` ficam
  intactos.
  - **Motivo:** o S0 da B1 guarda o esquema normalizado, com palavras sem
    aspas em maiúsculas, e não serve para recriar os objetos com os nomes
    originais.
- **SQL nulo e objetos internos:** `sql = null` é valor legítimo (por
  exemplo, nos `sqlite_autoindex_*`). `sqlite_sequence`, os índices
  automáticos e `android_metadata` são **observados**, nunca recriados nem
  executados.
- **Sem conexão própria:** o componente recebe a conexão do chamador e não
  abre, não fecha e não escreve. O SQL capturado nunca é executado.
- **`sqlite_master`, e não `sqlite_schema`:** o apelido `sqlite_schema` só
  existe a partir do SQLite 3.33, e o Android 7 usa uma versão anterior.
- **Ordem explícita e determinística:** pelo `rowid` do `sqlite_master`,
  crescente. **Não** é a ordem histórica de criação, porque um `rowid` pode
  ser reaproveitado depois de um `DROP`.
- **Imutabilidade e falhas sem retorno parcial:**
  - `entries` é uma cópia não modificável, e `ofType()` devolve uma lista
    nova não modificável;
  - as entradas só têm campos `final` imutáveis, e o construtor do catálogo
    é privado;
  - linhas inesperadas (tipos errados, `rowid` repetido, ordem decrescente)
    e erros de consulta lançam a exceção sem devolver nenhum catálogo.

### Como testar
```
flutter analyze --no-pub lib/data/user test/data/user
flutter test --no-pub test/data/user/sqlite_catalog_capture_test.dart
flutter test --no-pub test/data/user
```

### Resultados dos testes
- **`sqlite_catalog_capture_test`: 17/17.**
  - Catálogo do v0 e SQL literal de um v0 criado pelo `MinhaFeiraStore`
    real.
  - Caixa, aspas, espaços e comentários.
  - Índices automáticos com SQL nulo, `sqlite_sequence` e
    `android_metadata`.
  - Índice explícito, view e trigger observados.
  - Ordem pelo `rowid` (determinística e não histórica).
  - Imutabilidade.
  - Erros sem retorno parcial (6 casos).
  - Uma única leitura, sem abrir, fechar, escrever ou executar o SQL
    capturado (executor espião).
- **`test/data/user` completo: 205/205.**
- `flutter analyze`: sem achados.
- Só bancos fictícios em pastas temporárias (FFI).

### Problemas encontrados e como foram resolvidos
- Nenhum problema na implementação.
- **Auditoria independente do Codex: APROVADO**, sem achados bloqueantes.

### Pendências / próximos passos
- **Limitações:**
  - **não é snapshot transacional**: a coerência com o S0, capturado em
    outra consulta, depende da premissa de ausência de escritores (D1,
    pendente);
  - o catálogo sozinho não prova integridade nem que o banco pode ser
    restaurado;
  - **nenhuma cópia de segurança, selo, migração, restauração ou
    integração com o app**;
  - **testes no Android (H8) pendentes**.
- **B2.2b-2** (reconstrução de valores tipados e resumo canônico do S0)
  **ainda não autorizada**.

## [F5.3.2B2.2b-2] Codec tipado e serialização canônica do S0 — 2026-10-21

### O que foi implementado
Funções **puras** em `lib/data/user/sqlite_value_codec.dart`, sem IO, sem
SQLite, sem relógio e sem estado global. Operam diretamente sobre os
modelos da B1 (`SnapshotValue`, `AppSnapshot`) sem alterá-los. Nenhum
código do app as importa.

- **Reconstrução tipada dos cinco tipos SQLite:**
  - `reconstructSqliteValue(SnapshotValue) → SqliteValue`, com um tipo
    fechado de cinco casos: `SqliteNull`, `SqliteInteger`, `SqliteReal`,
    `SqliteText` e `SqliteBlob`;
  - `canonicalOfSqliteValue`, que espelha a canonicalização da B1, com a
    invariante de ida e volta `canonicalOf(reconstruct(v)) == v.canonical`;
  - rejeições tipadas (`SqliteValueRejection`).
- **Serialização canônica determinística e versionada:**
  `encodeS0AppCanonical(AppSnapshot) → Uint8List`, formato
  `expogo-s0app-canonical`, versão `1`.
  - Campos com o comprimento em bytes à frente (`<n>:<bytes UTF-8>`),
    contagens explícitas e marcadores de um byte. O documento é livre de
    prefixos.
  - Ordem por bytes UTF-8 e `rowid` numérico; a chave do esquema é tratada
    como opaca.
  - Cobre `userVersion`, o esquema normalizado e todas as tabelas (inclusive
    `sqlite_sequence`). Não cobre a plataforma nem o catálogo original.
  - É um **resumo lógico**, e não um hash de arquivo nem selo.

### Decisões técnicas e por quê
- **INTEGER:** decimal canônico (sem `+`, sem zeros à esquerda, sem `-0`)
  lido com `int.parse`, **sem passar por `double`**, com preservação dos 64
  bits. Fora da faixa é rejeitado.
- **REAL:** aceito só se `double.parse(c).toString() == c` (forma curta do
  Dart, que garante a ida e volta).
  - `-0.0` é aceito com o sinal; subnormais, extremos e `±Infinity` são
    aceitos.
  - `NaN` é rejeitado, porque o SQLite não o guarda como REAL.
- **TEXT:** sem coerção; `''` e `'null'` são TEXT, distintos de NULL pelo
  tipo.
- **BLOB:** hexadecimal minúsculo de comprimento par, vazio permitido, com
  cópia defensiva dos bytes.
- **NULL:** só com `canonical == null`.
- **UTF-16 estrito na serialização:** todo campo textual (chaves e SQL do
  esquema, nomes de tabelas e colunas, valores TEXT) é validado **antes** de
  qualquer ordenação ou codificação.
  - Um substituto alto ou baixo não pareado é rejeitado com contexto, em vez
    de virar U+FFFD em silêncio.
  - Pares válidos e o U+FFFD legítimo são aceitos.

### Como testar
```
flutter analyze --no-pub lib/data/user test/data/user
flutter test --no-pub test/data/user/sqlite_value_codec_test.dart
flutter test --no-pub test/data/user
```

### Resultados dos testes
- **`sqlite_value_codec_test`: 35/35.**
  - Os cinco tipos: limites de 64 bits e 2^53+1; REAL extremo e `-0.0`;
    NaN; Unicode e NUL; BLOB vazio e de 65.536 bytes.
  - Entradas malformadas e não canônicas, e cópia defensiva.
  - Serialização:
    - bytes exatos;
    - determinismo e sensibilidade a 10 mudanças isoladas;
    - 4 casos de colisão;
    - ordem por UTF-8 diferente do `compareTo` do Dart;
    - imutabilidade.
  - UTF-16 malformado (9 testes de regressão).
- **`test/data/user` completo: 240/240.**
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **O exemplo da especificação tinha o comprimento errado** de uma chave
  (`11:table:t:t`; o correto é `9`). O teste fixou os bytes corretos.
- **Primeira auditoria do Codex: BLOQUEADO** por um único achado:
  - o `utf8.encode` trocava substitutos UTF-16 isolados por U+FFFD, e
    strings distintas (um U+D800 isolado e um U+FFFD legítimo) geravam os
    mesmos bytes;
  - **correção:** validação estrita de UTF-16 de todos os campos antes da
    ordenação e da codificação, com rejeição e contexto.
- **Reaprovação do Codex: APROVADO**, sem bloqueadores.
- **No encerramento, a gravação deste log falhou** e truncou o arquivo: um
  `\u` do texto virou um caractere substituto real no script. O arquivo foi
  restaurado na hora a partir de uma cópia prévia, idêntico ao commit
  anterior, e a gravação passou a usar um arquivo temporário com troca
  atômica.

### Pendências / próximos passos
- **Limitações:** nenhuma cópia de segurança, selo, migração, integração
  com o app ou validação no Android (H8).
- **Obrigação futura (B2.2b-3):** **rejeitar TEXT incompatível antes de
  qualquer escrita no SQLite**:
  - substituto UTF-16 isolado, que o `reconstructSqliteValue` ainda aceita
    e o sqflite trocaria por U+FFFD;
  - TEXT com bytes que não são UTF-8 válido no banco original, que não se
    recupera a partir do S0.

  A verificação prevista é por `hex(CAST(col AS BLOB))` e
  `PRAGMA encoding`.
- **Também para a B2.2b-3:** provar no FFI a equivalência com a
  canonicalização privada da B1 e verificar a afinidade depois do `INSERT`.
- **B2.2b-3 ainda não implementada.**

## [F5.3.2B2.2b-3] Materialização isolada do backup lógico v0 em SQLite — 2026-10-21

### O que foi implementado
Dois módulos **inertes** em `lib/data/user/` (nenhum código do app os
importa), reaproveitando B1, B2.1, B2.2a, B2.2b-1 e B2.2b-2 sem
alterá-los:

- **`sqlite_text_bytes_capture.dart` — captura somente leitura dos bytes
  originais de TEXT:**
  - `SqliteTextBytesCapture.capture(db, tables:)` lê `PRAGMA encoding` e,
    por tabela, `hex(CAST(coluna AS BLOB))` de cada célula cujo `typeof` é
    `text`, identificada por tabela, rowid e coluna;
  - o rowid é lido por um nome interno que nenhuma coluna declarada
    esconde, com conferência de `count(*)` e de rowid repetido;
  - `TextBytesCapture` é profundamente imutável; `sameAs` compara
    codificação e células nos dois sentidos;
  - qualquer falha vira `TextBytesCaptureException`, sem resultado parcial.
- **`user_database_materializer.dart` — materialização isolada:**
  - `UserDatabaseMaterializer(factory).materialize(src, targetPath:,
    verificationParent:, forbiddenPaths:)` devolve um
    `StepResult<MaterializedCandidate>`;
  - a entrada (`MaterializationSource`) é só de dados: captura da B2.2a,
    catálogo da B2.2b-1 e bytes de TEXT. O materializador nunca recebe o
    caminho nem a conexão do banco original.
- **Testes FFI:** `test/data/user/sqlite_text_bytes_capture_test.dart`
  (6 testes) e `test/data/user/user_database_materializer_test.dart`
  (35 testes).

### Decisões técnicas e por quê
- **Validação completa antes de qualquer escrita.** Nenhum arquivo é criado
  se algo falhar:
  - a classe precisa ser `v0Completo`;
  - o catálogo precisa ser exatamente o v0: as 4 tabelas com SQL aceito,
    `sqlite_sequence`, os 3 índices automáticos e, no máximo, a
    `android_metadata`. Índice explícito, trigger, view ou tabela extra são
    recusados;
  - o catálogo precisa ser coerente com o esquema do S0 (as capturas são
    independentes);
  - o S0 inteiro passa pelo codec canônico, que rejeita UTF-16 malformado;
  - `gastos.id` precisa ser igual ao rowid;
  - a codificação precisa ser `UTF-8`;
  - os bytes originais de **todas** as células TEXT, sem faltantes nem
    extras, precisam ser iguais à representação reconstruída
    (`hex(utf8(texto do S0))`).
- **Destino exclusivo:**
  - o nome `expogo_usuario.db` e os caminhos proibidos são recusados, assim
    como um destino ou auxiliar (`-wal`, `-journal`, `-shm`) já existente;
  - a reserva usa `File.create(exclusive: true)`, com nova conferência dos
    auxiliares logo depois;
  - nada é sobrescrito, e um destino incompleto **não é apagado**: fica
    como "não aprovado".
- **Escrita numa única transação:**
  - só as 4 tabelas da aplicação são criadas, com o SQL original já
    validado. O SQL de `sqlite_sequence`, dos índices automáticos e da
    `android_metadata` nunca é executado: o SQLite cria os internos
    sozinho;
  - linhas inseridas por parâmetros, com valores reconstruídos pelo codec;
  - rowid explícito nas tabelas sem alias, inclusive negativo e esparso;
    em `gastos` só o `id`, nunca `rowid` e `id` juntos;
  - `sqlite_sequence` é esvaziada e recebe as linhas originais com rowid,
    nome e `seq`, sem deduplicar;
  - `user_version` é gravado dentro da mesma transação.
- **Autossuficiência provada por cópia isolada:**
  - depois do fechamento, um `-wal` ou `-journal` não vazio ao lado do
    destino recusa o resultado;
  - só o arquivo principal é copiado para um diretório novo e exclusivo;
  - a cópia é aberta somente leitura pelo leitor da B2.2a (integridade,
    classificação e captura dupla);
  - a cópia precisa ter: S0.app sem divergências, bytes canônicos iguais,
    catálogo igual por identidade e SQL literal (sem `schemaRowid`, sem a
    ordem física e sem `android_metadata`) e bytes de TEXT e codificação
    iguais.
- **Resultados:**
  - `StepRefused`: entrada incompatível ou divergência definitiva;
  - `StepRetryable`: falha recuperável, com recursos liberados;
  - `StepUncertain`: fechamento incerto, com prioridade sobre qualquer
    outra falha.
- **Significado do sucesso:** só que o destino é fiel e autossuficiente em
  relação às entradas recebidas. Não afirma consistência temporal entre
  as capturas.

### Como testar
- `flutter test test/data/user/sqlite_text_bytes_capture_test.dart test/data/user/user_database_materializer_test.dart`
- `flutter test test/data/user/`
- `flutter analyze lib/data/user test/data/user`

### Resultados dos testes
Resultados informados pelo Claude e reexecutados no encerramento:

- **testes novos: 41/41** (6 da captura de bytes e 35 do materializador);
- **`test/data/user` completo: 281/281**;
- `flutter analyze`: sem achados.

Os testes cobrem:

- ida e volta completa do v0;
- SQL literal do `MinhaFeiraStore`, byte a byte;
- `sqlite_sequence` com rowids e `seq` históricos;
- rowids negativos, esparsos e extremos (±2^63);
- INTEGER de 64 bits, REAL, TEXT, BLOB e NULL, com `typeof` e afinidade;
- UTF-16 malformado e TEXT originalmente incompatível;
- catálogo com objeto extra ou tabela ausente;
- destino e auxiliares preexistentes;
- autossuficiência sem WAL;
- falhas injetadas em abertura, escrita, restrição, commit, fechamento e
  verificação;
- ausência de abertura da origem.

O **Codex aprovou** por inspeção, sem bloqueadores obrigatórios, mas **não
executou os testes**.

### Problemas encontrados e como foram resolvidos
- **No FFI, o próprio leitor da B2.2a já recusa TEXT com UTF-8 inválido**
  (decodificação estrita). O teste de TEXT originalmente incompatível
  passou a simular o que um decodificador tolerante (como o `getString` do
  Android) entregaria: U+FFFD no S0 com os bytes originais `61 FF 62`. O
  materializador recusa esse caso pela comparação de bytes.
- Erro de tipo num teste da captura de bytes (literal de mapa sem tipo),
  corrigido no próprio teste.

### Pendências / próximos passos
**Observações não bloqueantes da auditoria do Codex:**

1. Nem todas as restrições são detectadas antes da criação do destino;
   algumas, como o CHECK, só falham na transação e deixam um arquivo não
   aprovado.
2. A separação entre violação de restrição (`StepRefused`) e as demais
   falhas, pela mensagem que contém "constraint", é heurística.
3. Algumas exceções de operações de arquivo podem escapar do `StepResult`
   local; o gate deverá tratá-las de forma conservadora.
4. O buffer de bytes canônicos devolvido é mutável; o futuro selo deve
   recalcular os bytes ou proteger a representação.

**Limites da aprovação:**

- não comprova a consistência temporal das capturas independentes;
- não comprova o comportamento no Android (H8): a `android_metadata`
  criada pela abertura gravável, o handler de corrupção, o `close()` que
  engole exceções e o `getString` tolerante;
- não implementa selo, orquestração nem migração.

**B2.2b-4 ainda não autorizada.**

## [F5.3.2B2.2b-4] Selo de integridade do candidato SQLite — 2026-10-21

### O que foi implementado
Módulo **inerte** `lib/data/user/user_database_seal.dart` (nenhum código do
app o importa), sem conexão SQLite e sem criar ou escrever arquivos. Ele
reaproveita `crypto` (já dependência direta), `StepResult` (B2.1), o codec
canônico (B2.2b-2) e o materializador (B2.2b-3), sem alterá-los:

- **`UserDatabaseSeal`:**
  - valor imutável, só com textos e inteiros, sem buffer guardado;
  - o construtor valida todos os campos, então só existem selos válidos;
  - igualdade por valor.
- **`encodeSeal` / `decodeSeal`:**
  - selo v1 em **JSON UTF-8 compacto, com ordem fixa de chaves**, sem data
    nem `editionId`;
  - a decodificação é estrita e falha com
    `UserDatabaseSealFormatException`.
- **`sealCandidate(src, candidate)`:** cria o selo de um candidato aprovado
  pela B2.2b-3.
- **`verifySeal(seal, path)`:** confere a integridade física do arquivo.
- Testes: `test/data/user/user_database_seal_test.dart` (38 testes).

### Decisões técnicas e por quê
- **Conteúdo do selo v1:**
  - **arquivo:** basename, tamanho e SHA-256 do arquivo SQLite principal;
  - **s0App:** formato e versão do canônico, mais tamanho e SHA-256 da
    serialização canônica de S0.app;
  - **banco:** `classe` (`v0Completo`), `userVersion` e `encoding`
    (`UTF-8`).
- **Sem `editionId`.** O banco v0 não tem edição, e o identificador é
  declarado no manifesto do ADR-F53-001, ainda não implementado. Incluí-lo
  agora seria inventar o dado.
- **Selo só em memória.** Gravá-lo em arquivo fica para a B2.2b-5.
- **Determinismo:** o mesmo candidato gera sempre os mesmos bytes. A
  decodificação exige os bytes idênticos à forma canônica, o que recusa
  espaços, outra ordem de chaves, chave repetida e quebra de linha final.
  Também recusa:
  - campos faltantes ou extras em qualquer nível;
  - tipos errados;
  - formato ou versão desconhecidos;
  - hashes fora de 64 hex minúsculos;
  - tamanhos negativos;
  - metadados fora da v1.
- **Criação (`sealCandidate`):**
  1. nenhum `-wal`, `-journal` ou `-shm` ao lado do destino e da cópia de
     verificação, e os dois precisam ser arquivos regulares presentes;
  2. tamanho físico e SHA-256, por stream, do destino e da cópia isolada já
     verificada, com a quantidade lida igual ao tamanho físico;
  3. destino e cópia precisam ser iguais em tamanho e hash: os bytes
     selados são os que foram verificados;
  4. o canônico de S0 é **recalculado** a partir da origem recebida. O
     buffer mutável devolvido pelo materializador só é comparado, nunca
     usado como fonte (observação 4 da auditoria da B2.2b-3);
  5. o selo é construído e conferido por ida e volta.
- **Verificação (`verifySeal`):**
  1. campos do selo;
  2. basename;
  3. arquivo ausente ou que não seja regular;
  4. auxiliares;
  5. tamanho físico;
  6. tamanho efetivamente lido e SHA-256, por stream.
- **Resultados:**
  - `StepSucceeded`: integridade física confirmada;
  - `StepRefused`: ausência, divergência ou metadados incompatíveis;
  - `StepRetryable`: erro de E/S (`IOException`), sem deixar exceção de
    arquivo escapar;
  - `StepUncertain` não é usado, porque não há conexão para fechar.

### Como testar
- `flutter test test/data/user/user_database_seal_test.dart`
- `flutter test test/data/user/`
- `flutter analyze lib/data/user test/data/user`

### Resultados dos testes
Resultados informados pelo Claude e reexecutados no encerramento:

- **testes do selo: 38/38**;
- **`test/data/user` completo: 319/319**;
- `flutter analyze`: sem achados.

Os testes cobrem:

- materialização fictícia, selo e verificação com sucesso;
- determinismo de bytes entre duas criações;
- buffer canônico alterado antes (recusa) e depois (o selo não muda) da
  criação;
- destino diferente da cópia verificada, por byte e por tamanho;
- byte alterado com o mesmo tamanho;
- arquivo truncado ou aumentado, ausente ou com um diretório no lugar;
- `-wal`, `-journal` e `-shm`, inclusive vazios;
- basename diferente;
- formato estrito: JSON, campos, versões, hashes, tamanhos, metadados e
  forma não canônica;
- outro S0 e outra codificação;
- erros de E/S simulados, inclusive no meio do stream;
- leituras curtas;
- inércia: nenhuma alteração na árvore de arquivos e nenhuma dependência de
  SQLite.

O **Codex aprovou** por validação estática, **sem executar os testes**.

### Problemas encontrados e como foram resolvidos
- **Primeira auditoria do Codex: REPROVADO** por um único bloqueador, de
  severidade média:
  - o `sealCandidate` comparava tamanho lido e hash entre destino e cópia,
    mas não exigia que a quantidade lida fosse igual ao tamanho físico;
  - se os dois streams devolvessem os mesmos 10 bytes, sairia um selo
    válido só para esse prefixo;
  - **correção:** para cada arquivo, o tamanho físico é lido e uma leitura
    curta vira `StepRefused`, mesmo com bytes e hashes iguais nos dois
    streams. A comparação de SHA-256 entre destino e cópia foi mantida;
  - **testes de regressão:**
    - os dois arquivos truncados em 10 bytes;
    - só o destino com leitura parcial;
    - só a cópia com leitura parcial;
    - a leitura integral, que preserva o selo v1 byte a byte.
- **Reaprovação do Codex: APROVADO**, sem alteração adicional de código.

### Pendências / próximos passos
**Limitações:**

- o selo é produzido só em memória; a gravação física fica para a
  B2.2b-5;
- não comprova a consistência temporal das capturas independentes;
- `verifySeal` confere só a integridade física e não substitui a
  verificação lógica SQLite. O hash de S0 só é vinculado ao arquivo na
  criação do selo, e a verificação profunda na restauração é da
  orquestração futura;
- SHA-256 não é assinatura digital nem autenticação: quem altera o arquivo
  pode regravar o selo;
- o comportamento no Android continua pendente (H8).

**B2.2b-5 ainda não autorizada.**

## [F5.3.2B2.2b-5] Orquestração isolada do backup v0 do banco do visitante — 2026-10-21

### O que foi implementado
Dois módulos **inertes** em `lib/data/user/` (nenhum código do app os
importa), que conectam os componentes já aprovados (gate B2.1, leitor
B2.2a, catálogo B2.2b-1, codec B2.2b-2, bytes de TEXT e materializador
B2.2b-3, selo B2.2b-4) sem alterá-los:

- **`user_database_source_capture.dart`:** `captureConsistentSource(factory,
  sourcePath)` captura da origem, de forma consistente, a classificação, o
  S0, o catálogo e os bytes de TEXT, e devolve uma `MaterializationSource`.
- **`user_database_backup.dart`:**
  - `UserDatabaseBackup` com `run()` e `step`, este compatível com
    `UserDatabaseGate.prepare`;
  - `PublishedBackup`: só dados;
  - `BackupHooks`: pontos de injeção usados só nos testes de falha e de
    corrida.
- **Testes FFI:** `test/data/user/user_database_source_capture_test.dart`
  (11 testes) e `test/data/user/user_database_backup_test.dart` (29
  testes, 1 deles pulado).

### Decisões técnicas e por quê
- **Captura numa única transação SQLite.**
  - O `db.transaction()` do sqflite não abre transação SQLite numa conexão
    somente leitura. Por isso a captura usa uma conexão somente leitura
    com um `BEGIN` diferido explícito.
  - Classificação, S0, catálogo e bytes de TEXT são lidos dentro dela e,
    portanto, veem a mesma versão confirmada do banco. Isso três capturas
    independentes não garantem.
  - Depois vêm `ROLLBACK` e fechamento, em todos os caminhos.
  - Se o `BEGIN` falhar, a captura é recusada e nunca continua com
    leituras independentes.
  - Um fechamento incerto vira `StepUncertain`, com prioridade sobre
    qualquer outro resultado.
- **Sequência:**
  1. pré-verificação: a origem é um arquivo regular sem `-journal`
     pendente, `-wal` ou `-shm`; o diretório de backup existe; o destino
     está ausente ou é um diretório;
  2. captura consistente;
  3. reaproveitamento (ver abaixo);
  4. staging exclusivo `expogo_preparacao/tentativa_<aleatório>/`, no
     mesmo volume do destino;
  5. materialização;
  6. selagem;
  7. selo gravado no staging com criação exclusiva, relido e decodificado;
  8. nova verificação do candidato;
  9. publicação;
  10. conferência do par publicado.
- **Publicação por um único `Directory.rename`** do staging para
  `expogo_usuario.v0.backup/`, que contém exatamente
  `expogo_usuario.v0.bak` e `expogo_usuario.v0.bak.selo.json`.
  - O par aparece inteiro ou não aparece; arquivos nunca são publicados
    um a um.
  - Pelo contrato do `dart:io`, o `rename` falha se o destino for arquivo,
    link ou diretório não vazio. Em POSIX, um diretório **vazio** que surja
    no destino durante a corrida pode ser substituído, sem perda de dado.
  - A alternativa "reservar o arquivo e depois renomear" foi descartada:
    `File.rename` remove o destino existente, então quem trocasse a reserva
    perderia o próprio arquivo.
- **Reaproveitamento:** um par publicado só é reaproveitado, sem nenhuma
  escrita, quando:
  - o diretório contém exatamente os dois arquivos;
  - o selo decodifica;
  - o `verifySeal` passa;
  - o hash canônico do S0 atual é igual ao registrado no selo.

  Fora disso, o resultado é `StepRefused`, sem sobrescrever nem apagar
  nada.
- **Falhas:**
  - antes da publicação, os `StepResult` dos componentes são preservados;
  - a partir da chamada ao `rename`, qualquer falha ou dúvida vira
    `StepUncertain`, sem repetição automática (o gate fica `incerto`);
  - nada é apagado automaticamente, e um staging incompleto nunca conta
    como backup válido.
- **Ajuste de documentação pedido no encerramento:** o comentário sobre
  queda de energia deixou de afirmar só dois estados possíveis. Agora diz
  que:
  - o `rename` publica de forma atômica no cenário operacional esperado;
  - não há garantia de durabilidade sem sincronização do diretório;
  - depois de uma reinicialização, o estado precisa ser inspecionado e
    validado;
  - nenhum par vale sem selo íntegro e `verifySeal` bem-sucedido.

### Como testar
- `flutter test test/data/user/user_database_source_capture_test.dart`
- `flutter test test/data/user/user_database_backup_test.dart`
- `flutter test test/data/user/`
- `flutter analyze lib/data/user test/data/user`

### Resultados dos testes
Resultados informados pelo Claude e reexecutados no encerramento:

- **`test/data/user` completo: 358 aprovados e 1 pulado**;
- `flutter analyze`: sem achados.

Medições relevantes:

- **Escrita concorrente:** um escritor FFI gravável que tenta `INSERT`
  durante a captura recebe `database is locked`. Os três artefatos
  refletem o estado anterior, e depois do `ROLLBACK` o escritor grava
  normalmente.
- **Corrida na publicação, no Windows:** arquivo, diretório não vazio e
  diretório **vazio** surgindo no destino fazem o `rename` falhar (errno
  183). O destino fica intacto, o staging é preservado e o resultado é
  `StepUncertain`.
- **Três orquestrações concorrentes:** exatamente um par novo, coerente e
  íntegro.
- **Reaproveitamento:** recusado, com a árvore de arquivos intacta, para
  par incompleto, arquivo extra, `.bak` adulterado, selo malformado, S0
  diferente e diretório vazio.

O **Codex aprovou** por auditoria estática, sem bloqueadores e **sem
executar os testes**.

### Problemas encontrados e como foram resolvidos
- **O teste de corrida com link no destino passava sem testar nada.** No
  Windows, `Link.create` exige privilégio (errno 1314). O link não chegava
  a ser criado, e o `StepUncertain` vinha da exceção do próprio gancho.
  - Um probe isolado, fora do repositório, confirmou isso e também o
    comportamento do `rename` para arquivo e diretórios.
  - **Correção:** o teste agora verifica antes se é possível criar link e,
    sem permissão, é **pulado explicitamente**. Assim, um teste aprovado
    nunca esconde um cenário que não foi exercitado.

### Pendências / próximos passos
- **Android (H8):**
  - no Android, o `BEGIN` cru vira `BEGIN EXCLUSIVE` e pode falhar numa
    conexão somente leitura; nesse caso a captura recusa e não há backup;
  - a consistência temporal obtida no FFI **não está validada no Android**;
  - também falta verificar o WAL de compatibilidade, o `rename(2)` em
    POSIX (que substitui diretório vazio) e a corrida com link no destino,
    não exercitada nesta máquina.
- **P1:** a exclusão real do `MinhaFeiraStore` depende da integração. O
  gate só impede duas preparações na mesma instância, e o store abre o
  banco gravável na inicialização (`main.dart:31`).
- **D6:** a política de hot journal continua aberta; por enquanto, um
  journal pendente na origem é recusado.
- **P8:** a recuperação de par incompleto, de staging abandonado e de
  `StepUncertain` continua aberta e exige decisão.
- **Durabilidade:** não há garantia de durabilidade após queda de energia
  sem sincronização do diretório.

**Integração e migração (B3) ainda não autorizadas.**

## [F5.2] "Criar rota até aqui" abre o mapa em modo de planejamento — 2026-10-22

### O que foi implementado
O botão "Criar rota até aqui", nos detalhes do expositor, deixou de levar à
tela "De onde você vai começar?". Agora ele abre direto o **mapa em modo
de planejamento**, no estilo dos apps de navegação:

- uma caixa no topo com **origem** ("Seu local") e **destino**, este já
  preenchido com o expositor escolhido;
- a planta logo abaixo;
- um painel inferior com a rota.

Arquivos:

- **Novo:** `lib/features/map/route_planning_map_screen.dart`, com
  `RoutePlanningMapScreen`, `openRoutePlanningMap`, `routePlanningRoute` e
  a rota nomeada `/planejar-rota`.
- **Alterado:** `lib/features/shell/app_shell.dart`. O `startRouteTo`,
  usado pelos detalhes abertos fora da busca (por exemplo, a aba
  Expositores), fecha os detalhes e abre o planejamento sem trocar de aba.
- **Alterado:** `lib/features/search/global_search_panel.dart`. O
  `_requestRoute` ganhou `planOnMap`: o "Criar rota até aqui" dos detalhes
  abertos pela busca da Home segue para o mapa. A folha "Rotas" de POIs e
  cruzamentos continua no fluxo antigo.
- **Testes:**
  - novo `test/features/map/route_planning_map_screen_test.dart` (7
    testes);
  - `global_search_flow_test.dart` e `global_search_route_request_test.dart`
    ajustados ao novo comportamento.

Comportamento da tela:

- **Campos editáveis:** um toque abre a busca na própria caixa, com o mesmo
  mecanismo da busca da Home (`searchPlaces`) sobre expositores,
  cruzamentos e POIs do catálogo. Mostra só nome e referência de
  localização, nunca id interno.
- **Expositor como origem:** ele não é um ponto, então a tela pergunta "Por
  qual lado você está?" com os lados próprios dele
  (`approachPointsOfExpositor`), como no fluxo existente (CLAUDE.md §9).
- **Rota:** com origem e destino, chama o `calculateRoute()` de sempre (o
  mesmo roteador). Desenha a rota na planta, lista as etapas já redigidas e
  oferece o "Iniciar navegação" existente. Trocar origem ou destino
  recalcula.
- **Inverter** origem e destino: se o destino que vira origem for
  expositor, o lado é perguntado antes.
- **Mensagens:** origem igual ao destino, ausência de caminho, local sem
  nó roteável e custo zero ("Você já está no destino").
- **Voltar e cancelar:**
  - o voltar com a busca aberta só fecha a busca;
  - o voltar fora da busca sai do mapa e limpa a seleção não usada;
  - "Cancelar" (×) tira a caixa e deixa o mapa normal.

### Decisões técnicas e por quê
- **Uma tela nova, pequena, e não uma mudança no `ExploreMapScreen`
  nem no `RecommendedRouteScreen`.** O planejamento reutiliza o
  `ExpoMapView`, a geometria (`RouteMapGeometry`,
  `routeCheckpointPoints`), a busca (`searchPlaces`) e o controller, sem
  mexer nos fluxos que já funcionam.
- **Mapa abaixo da caixa, não por baixo dela.** Assim os controles de
  zoom e enquadramento continuam visíveis e o mapa não fica coberto. Com o
  teclado aberto, só a lista de resultados recua; o mapa não é espremido.
- **"Seu local" é informado pelo visitante.** Não há GPS, câmera, sensor
  nem posicionamento automático (CLAUDE.md §11.1). Sem origem, a tela pede
  que o visitante a informe.
- **Progresso por etapas, sem distância nem tempo** (CLAUDE.md §7.1 e §14).
- **A tela "De onde você vai começar?" e os três atalhos foram mantidos**,
  assim como a escolha por categoria da Home.

### Como testar
- `flutter test test/features/map/route_planning_map_screen_test.dart`
- `flutter test test/features/search`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- Testes do planejamento: **7/7**. Cobrem:
  - abertura com o destino preenchido;
  - origem por cruzamento, com rota desenhada, etapas e início da
    navegação sem recálculo;
  - expositor como origem com escolha do lado;
  - troca de destino e inversão nos dois sentidos;
  - origem igual ao destino;
  - voltar com a busca aberta e cancelamento;
  - fluxo pelo app em abas, com os atalhos da Home preservados.
- Testes da busca: **29/29**.
- Suíte completa: **1270 aprovados, 1 pulado** (o teste de link no
  Windows, da B2.2b-5).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Teste travado.** O `startRouteTo` esperava o `push` do mapa, que só
  termina quando a tela fecha. Agora o shell abre o planejamento sem
  esperar.
- **Resultado fora da área visível.** A busca de teste "rua 10 avenida g"
  não casava com o nome do cruzamento. Passou a usar a referência de
  localização ("rua 10 com a avenida g"), que é o que a busca indexa.

### Pendências / próximos passos
- **Validação manual no celular:** comportamento do teclado e espaço da
  caixa em telas pequenas.
- **Inverter com a origem num lado de expositor:** esse lado vira destino
  como ponto exato, o que é o comportamento correto do roteador para
  pontos de referência.
- **Sem commit.**

## [F5.2] Refinamento visual do planejamento de rotas — 2026-10-22

### O que foi implementado
Depois do teste no celular, a tela de planejamento
(`lib/features/map/route_planning_map_screen.dart`) ficou mais próxima do
Google Maps, **sem mudar o funcionamento das rotas**. Quatro mudanças:

1. **Campos no estilo da busca da Home:**
   - fundo cinza-claro, cantos arredondados (`ExpoGoRadius.md`) e sem
     contorno;
   - todas as bordas do `TextField` declaradas como nenhuma. Antes, o
     `InputDecoration.collapsed` deixava o tema aplicar o contorno azul de
     foco;
   - o foco aparece como fundo branco, sombra leve e cursor, com rótulo de
     acessibilidade ("Editando Origem/Destino");
   - campos mais baixos (42 px) e caixa mais compacta.
2. **Mapa visível durante a busca:**
   - a camada branca opaca deu lugar a um **cartão de resultados** sobre o
     mapa, logo abaixo da caixa, que só aparece com texto digitado;
   - a altura do cartão acompanha os resultados e nunca passa do espaço
     acima do teclado;
   - um toque no mapa fecha a busca; arrastar e a pinça não fecham.
3. **Controles do mapa:**
   - os botões de zoom e enquadramento ficavam no canto inferior, sob o
     painel de etapas;
   - passaram a ser botões redondos no **canto superior direito** da área
     do mapa: camadas, centralizar no destino (só com rota) e enquadrar a
     rota ou a planta;
   - é o mesmo padrão da rota recomendada e da navegação; arraste e pinça
     continuam valendo.
4. **Fluxo preservado:** destino preenchido, busca da origem, escolha do
   lado, inversão, cálculo e desenho da rota, painel de etapas, "Iniciar
   navegação", cancelar e voltar.

### Decisões técnicas e por quê
- **Só a tela de planejamento mudou.** `ExpoMapView`, roteamento, grafo,
  dados espaciais e as outras telas ficaram iguais.
- **Toque no mapa fecha a busca por um `GestureDetector`** que envolve o
  mapa só durante a edição. Na disputa de gestos, arraste e pinça vencem e
  cancelam o toque, então mover o mapa não fecha a busca.
- **Rotação do mapa adiada para a fase 5.7.** Exigiria mudar o
  `ExpoMapView`, que é compartilhado com a navegação, e a matemática de
  enquadrar e ampliar, além da orientação dos pinos.

### Como testar
- `flutter test test/features/map/route_planning_map_screen_test.dart`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- Testes do planejamento: **10/10**. Os 3 novos cobrem:
  - campo sem contorno azul;
  - mapa visível com o cartão;
  - toque fora fecha e arraste não fecha;
  - cartão acima de um teclado simulado de 300 px, com o resultado ainda
    selecionável;
  - controles visíveis fora da caixa e do painel, antes e depois da rota;
  - rota ainda desenhada depois de arraste e pinça.
- Suíte completa: **1273 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Toque "fora" caía num resultado.** No teste, uma busca ampla ("rua 10")
  gera um cartão alto, e o toque no mapa acertava um resultado. O teste
  passou a usar uma busca com um único resultado para o toque fora do
  cartão.
- **Botões de zoom substituídos.** Com botões redondos, os de zoom do
  `ExpoMapView` dão lugar a eles (comportamento do componente); a pinça
  continua.

### Pendências / próximos passos
- **Conferir no celular** o aspecto final e o teclado.
- **Rotação do mapa** fica para a fase 5.7.
- **Sem commit.**

## [F5.2] Limpeza de identificadores técnicos e simplificação dos cartões — 2026-10-22

### O que foi implementado
Uma inspeção global da interface procurou identificadores internos e
regiões exibidos sem necessidade. A correção é **só de apresentação**: os
dados, as chaves e a lógica ficaram iguais.

| Tela/componente | Problema | Correção |
|---|---|---|
| Aba Expositores (cartão) | `EXP001 • Categoria` e a região (`Norte / Leste`) | Só iniciais, nome, categoria e favorito; margem vertical menor. A região continua no filtro |
| Detalhes do expositor | Linha com `EXP094`; região repetindo a localização | Código removido; a região só aparece quando não há referência próxima cadastrada |
| Minha feira: favoritos e visitas (`SavedPlaceCard`) | `EXP094 • Decoração` | Só a categoria |
| Gastos: escolha do expositor (lista) | `EXP094 • Decoração` | Só a categoria; a busca pelo código continua |
| Gastos: botão do expositor escolhido | `5L TREVISAN (EXP094)` | Só o nome |
| "Para onde você quer ir?" (cartões de destino) | `EXP094`; `POI002` como reserva | A categoria, ou a localização cadastrada do POI |
| Rota recomendada (origem e destino) | `PA0883` / `EXP001` | O lado da origem ("Avenida Q") e a categoria do destino |
| Chegada da navegação | `EXP001` abaixo do nome | Removido |

- `placeCode` continua existindo, documentado como **só para busca**, e é
  usado assim na escolha de destino.
- **Sem problema:**
  - busca global e planejamento de rotas, que já mostram nome e
    referência;
  - seleção de origem por cruzamento, POI e lado;
  - instruções e rótulos de checkpoint, montados a partir de rua e
    avenida.

### Decisões técnicas e por quê
- **Correção nos pontos de exibição.** O mesmo dado (`technicalId`,
  `idExpositor`) continua sendo a identidade de favoritos, visitas, gastos
  e rotas. O teste confirma que favoritar pelo cartão grava `EXP094`, sem
  mostrá-lo.
- **Região nos detalhes:** removida só quando a referência próxima
  existe. Sem referência, a região é a única pista espacial e fica.
- **Preservados para decisão:**
  - ordenação "Código" na aba Expositores: ordena por um código que não
    aparece mais;
  - mensagem de erro do boot: mostra o texto da exceção, útil para
    diagnóstico;
  - telas de validação antigas (`RoutePlannerScreen`, `CalibrationScreen`
    e `NavigationScreen`): mostram nós, mas não há caminho até elas no app.

### Como testar
- `flutter test test/features/expositores`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- Novo `test/features/expositores/expositores_presentation_test.dart`, com
  4 testes:
  - cartões sem código nem região, com o filtro de região mantido;
  - favorito gravado no expositor certo;
  - toque no cartão abre os detalhes;
  - detalhes sem código, com a região só quando falta a referência.
- 5 testes ajustados à nova regra: favoritos, escolha de destino, rota
  recomendada, chegada e detalhes no app em abas. Antes eles exigiam o
  código na tela.
- Suíte completa: **1277 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- Os testes antigos fixavam a exibição do código ("como na referência
  visual"). Eles foram atualizados para exigir a **ausência** do código e a
  presença da informação útil (categoria, lado, referência).

### Pendências / próximos passos
- Decidir sobre a ordenação "Código" e sobre a mensagem de erro do boot.
- **Validação visual no celular.**
- **Sem commit.**

## [F5.2] Ordenação sem "Código" e erro de inicialização amigável — 2026-10-22

### O que foi implementado
Duas pendências da limpeza de identificadores:

1. **Aba Expositores**
   (`lib/features/expositores/expositores_screen.dart`): a ordenação
   "Código" saiu do menu e do enum `ExpositorOrder`. Restam "Nome (A–Z)" e
   "Nome (Z–A)". O código interno continua no catálogo, nas consultas e na
   busca, e os filtros de categoria, região e quantidade não mudaram.
2. **Tela de inicialização** (`lib/features/boot/app_boot_screen.dart`):
   - **antes**, a tela de erro mostrava o texto da exceção (tipo de erro,
     caminhos de arquivo);
   - **agora** mostra "Não foi possível carregar os dados da feira", uma
     orientação curta e "Tentar novamente";
   - o detalhe técnico vai para o log de diagnóstico (`debugPrint`,
     visível no logcat) uma vez por falha, por um listener do controller.

### Decisões técnicas e por quê
- **Log via `debugPrint` a partir do listener do controller, e não do
  `build`.** Assim cada falha é registrada uma única vez, mesmo com várias
  reconstruções da tela. O texto fica fora da interface, onde o visitante
  não o vê.
- **O controller não foi alterado.** O `errorMessage` continua disponível;
  só a tela deixou de exibi-lo.
- **As telas antigas de validação** (fora do fluxo normal) ficaram
  intocadas, como pedido.

### Como testar
- `flutter test test/features/boot test/features/expositores`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **Novo `test/features/boot/app_boot_screen_error_test.dart`:**
  - mensagem amigável na tela;
  - nenhum trecho técnico (tipo de exceção, caminho, nome do banco);
  - o detalhe técnico registrado no log exatamente uma vez.
- **Novo teste de ordenação** em `expositores_presentation_test.dart`:
  - só "Nome (A–Z)" e "Nome (Z–A)" no menu;
  - nenhum "Código";
  - Z–A ordena de fato.
- Suíte completa: **1279 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Teste reprovado pelo framework.** O primeiro teste do boot restaurava
  o `debugPrint` no `tearDown`, e o framework confere as variáveis de
  depuração antes disso. A restauração passou para um `finally` dentro do
  próprio teste.

### Pendências / próximos passos
- **Validação visual no celular.**
- **Sem commit.**

## [F5.2] Código de expositor ainda visível em "Meus gastos" — 2026-10-22

### O que foi implementado
- **Achado no celular:** o código do expositor (ex.: `EXP094`) ainda
  aparecia em "Meus gastos".
- **Causa:** no item da lista de gastos (`_ExpenseTile`, em
  `lib/features/minha_feira/gastos_screen.dart`), a linha abaixo do nome
  exibia `Text(ex.id)`. `ex` é o `SavedPlace` do expositor vinculado ao
  gasto, e o `id` dele é o código interno.
- **Correção:** a linha foi removida. O item mostra só o nome do expositor
  (ou a descrição do gasto), o valor e a data. O vínculo do gasto com o
  expositor (`id_expositor`) não mudou, nem os registros, o banco e o
  cálculo.

### Decisões técnicas e por quê
- **Nada no lugar do código.** O gasto não guarda a categoria do
  expositor, então não há informação útil para pôr ali sem inventar.
- **Por que escapou da limpeza anterior.** A varredura procurava
  `technicalId`, `idExpositor` e `placeCode`, mas este componente usa
  `SavedPlace.id`. Uma nova varredura por qualquer `Text(...)` que exiba um
  campo de identificador (`id`, `technicalId`, `idExpositor`, `nodeId`)
  não encontrou outra ocorrência na interface.

### Como testar
- `flutter test test/features/minha_feira`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **Novo teste em `minha_feira_screens_test.dart`:**
  - reproduz o componente com um gasto de expositor já cadastrado;
  - nenhum texto `EXP` + dígito aparece;
  - o registro continua vinculado a `EXP094`, com nome e valor corretos.
- **Novo teste das visitas,** também sem código.
- Minha Feira: **11/11**.
- Suíte completa: **1281 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Os testes anteriores de "Meus gastos" não cobriam isso.** Eles
  conferiam nome, valores e totais, mas não verificavam a ausência do
  código no item da lista. O teste novo cobre exatamente esse componente.

### Pendências / próximos passos
- **Validação visual no celular,** depois de uma nova instalação
  autorizada.
- **Sem commit.**

## [F5.2] "Meus gastos": barra do orçamento por faixa e alertas — 2026-10-22

### O que foi implementado
Melhorias pontuais em `lib/features/minha_feira/gastos_screen.dart`, sem
mudar o layout, os cards, as cores da marca nem os botões:

- **Regra única de faixas,** usada pela barra e pelos alertas:
  - `budgetLevel(gasto, orçamento)` devolve a faixa do percentual
    `gasto / orçamento × 100`:
    - `ok`: menos de 60%;
    - `attention`: de 60% a menos de 85%;
    - `critical`: de 85% a 100%;
    - `exceeded`: acima de 100%;
  - sem orçamento, ou com orçamento zero, devolve `null`, sem divisão por
    zero;
  - as comparações são feitas em centavos inteiros, então os limites
    exatos não sofrem arredondamento.
- **Barra dinâmica:**
  - **cores:** verde (`success`), amarelo (`warning`), vermelho (`error`) e
    vermelho-escuro, o único tom novo, local à tela, porque o tema não tem
    um;
  - **acima de 100%** a barra fica cheia;
  - **atualização:** acontece a cada mudança do armazenamento (cadastro,
    exclusão, orçamento);
  - **tamanho e posição** não mudaram.
- **"Atenção ao orçamento!":**
  - aparece ao **entrar** na faixa de 85% ou mais (`crossesBudgetAlert`),
    depois de salvar um gasto ou de mudar o orçamento;
  - não se repete enquanto o gasto continua na faixa e volta a aparecer se
    o gasto cair abaixo e entrar de novo;
  - nunca junto com a confirmação de excedente.
- **"Ultrapassar orçamento?":**
  - perguntado na própria folha "Adicionar gasto", **antes** de persistir,
    quando o novo total passa do orçamento;
  - **"Voltar"** não salva e mantém o formulário preenchido;
  - **"Confirmar despesa"** salva normalmente, e o orçamento pode ficar
    ultrapassado;
  - não aparece ao excluir nem sem orçamento.

### Decisões técnicas e por quê
- **A confirmação fica dentro da folha.** Antes, a folha fechava e
  devolvia o gasto. Para "Voltar" manter os dados digitados, a pergunta
  precisa acontecer antes de a folha fechar.
- **Não existe edição de gastos no app** (só cadastro e exclusão). As
  regras de edição pedidas ficaram sem objeto, e a edição não foi criada,
  porque seria uma funcionalidade nova.
- **Não existe indicador de percentual na tela.** Nenhum foi acrescentado,
  para não mudar o layout.
- **O aviso de 85% depende da mudança, não de um estado salvo.** Não se
  repete enquanto o gasto continua na faixa e não exige guardar nada no
  banco.
- **Orçamento zero não chega à tela:** o armazenamento já recusa valor
  ≤ 0. A regra trata o zero mesmo assim.
- **Banco, store, cálculos e outras telas** não mudaram.

### Como testar
- `flutter test test/features/minha_feira/gastos_budget_test.dart`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **Novo `test/features/minha_feira/gastos_budget_test.dart`: 11 testes.**
  - **Regras puras:**
    - sem orçamento e orçamento zero;
    - limites exatos de 60%, 85% e 100%;
    - orçamento que não divide redondo;
    - as quatro cores;
    - transições do aviso.
  - **Tela:**
    - cor e preenchimento da barra a 50%, 60%, 85%, 100% e 120%;
    - sem orçamento, sem barra e sem pop-ups;
    - aviso ao entrar nos 85%, sem repetir dentro da faixa, voltando após
      excluir e reentrar;
    - exatamente 100%: só o aviso, barra vermelha;
    - de 50% direto para 150%: só a confirmação; "Voltar" preserva o
      formulário; "Confirmar despesa" salva e deixa a barra
      vermelho-escura e cheia;
    - já ultrapassado: novo gasto pede confirmação, e excluir não;
    - reduzir o orçamento até a faixa dos 85% também avisa.
- Suíte completa: **1292 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Gastos acumulados entre cenários.** O banco em memória era
  compartilhado entre os stores do teste. Passou a ser uma instância
  própria por store (`singleInstance: false`).
- **Testes travados no fechamento do store.** Gravações disparadas pela
  tela encadeiam a fila do armazenamento na zona de tempo simulado, e o
  `close()` do `tearDown` nunca terminava. O fechamento agora é conduzido
  com quadros bombeados até concluir. Isso foi localizado com marcadores
  temporários, já removidos.

### Pendências / próximos passos
- **Validação visual no celular.**
- **Sem commit.**

## [F5.2] "Meus gastos": proteção contra acionamentos repetidos — 2026-10-22

### O que foi implementado
Correção do problema de reentrância apontado pela auditoria somente leitura
do Codex em `lib/features/minha_feira/gastos_screen.dart`, na folha
"Adicionar gasto" (`_AddExpenseSheetState._save`):

- **Trava `_saving`:**
  - conferida e ligada antes de qualquer espera, então uma segunda chamada
    de `_save()` não abre outro diálogo nem dá outro `pop`;
  - liberada quando a tentativa termina sem fechar a folha ("Voltar"),
    permitindo nova tentativa;
  - depois do `pop` ela fica ligada, porque a folha está saindo.
- **Resposta única do diálogo:** "Voltar" e "Confirmar despesa" passam por
  `answer()`, que só dá `pop` uma vez. Um segundo acionamento não fecha a
  folha nem a tela por baixo.
- Layout, cores, limites e textos dos pop-ups não mudaram.

### Decisões técnicas e por quê
- **O defeito não se reproduz com toques reais.** Ao abrir o diálogo ou
  fechar a folha, o `Navigator` cancela os ponteiros ativos e absorve o
  segundo toque do mesmo quadro: os testes com dois toques seguidos
  passavam já no código antigo.
- **Ele se reproduz quando o callback do botão é chamado duas vezes antes
  de a tela reconstruir** (acessibilidade, teclado, ação de semântica).
  Com o código antigo, quatro testes falharam:
  - a tela de gastos era fechada por um `pop` a mais;
  - abriam dois diálogos;
  - "Confirmar despesa" processava a resposta duas vezes;
  - "Voltar" fechava a folha.
- **A correção usa o mesmo padrão de trava** já adotado na busca global
  (`_selecting`), sem nova infraestrutura.

### Como testar
- `flutter test test/features/minha_feira/gastos_budget_test.dart`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **9 testes novos em `gastos_budget_test.dart`.** Cinco usam dois toques
  reais no mesmo quadro e quatro chamam o callback duas vezes. Cobrem:
  - "Salvar gasto" com e sem excedente;
  - "Confirmar despesa" repetido;
  - "Voltar" repetido;
  - cancelamento seguido de nova tentativa válida;
  - uma única despesa registrada;
  - nenhum diálogo duplicado nem tela fechada indevidamente.
- Antes da correção, os 4 testes por callback falharam; depois, todos
  passam.
- Minha Feira: **31/31**.
- Suíte completa: **1301 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **O primeiro teste não reproduzia o defeito,** pelo cancelamento de
  ponteiros do `Navigator`. A reprodução passou a chamar o callback
  diretamente, como já fazem os testes de reentrância da busca global.

### Pendências / próximos passos
- **Sem commit.**

## [F5.2] "Meus gastos": remoção do pop-up dos 85% — 2026-10-27

### O que foi implementado
- **Removido, a pedido do autor,** o pop-up "Atenção ao orçamento!", que
  aparecia ao entrar na faixa de 85% do orçamento, em
  `lib/features/minha_feira/gastos_screen.dart`.
- **Saiu também o que só servia a ele:**
  - a regra de transição `crossesBudgetAlert`;
  - o método do diálogo `_alertIfCrossed`;
  - o cálculo das faixas antes e depois do cadastro e da mudança de
    orçamento.

  `_addExpense` e `_editBudget` voltaram a só salvar.
- **Permanecem como estavam:**
  - a barra por faixa: verde abaixo de 60%, amarelo até menos de 85%,
    vermelho de 85% a 100% e vermelho-escuro acima;
  - "Ultrapassar orçamento?", com "Voltar" preservando o formulário;
  - a proteção contra acionamentos repetidos;
  - o layout.

### Decisões técnicas e por quê
- **Remoção pontual.** A função `budgetLevel` e as cores continuam,
  porque a barra e a confirmação dos 100% as usam.
- **Os testes procuram o alerta pela chave antiga e pelo título.** Assim,
  se ele voltar por qualquer caminho, o teste acusa.

### Como testar
- `flutter test test/features/minha_feira`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **`gastos_budget_test.dart` atualizado:**
  - saiu o teste da regra de transição removida;
  - os cenários que esperavam o alerta agora verificam que **nenhuma
    ação** o exibe: entrar, permanecer, sair e voltar à faixa dos 85%;
    chegar a 100% exatos; reduzir o orçamento; abrir a tela; cadastrar sem
    orçamento;
  - os testes da barra, da confirmação de excedente e dos acionamentos
    repetidos foram mantidos.
- Minha Feira: **30/30**.
- Suíte completa: **1300 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- Nenhum.

### Pendências / próximos passos
- **Validação no celular.**
- **Sem commit:** aguarda o commit único da F5.2.

## [F5.2] "Minhas visitas": deslizar para mudar o status e cartão de visitado — 2026-10-27

### O que foi implementado
- **Planejados → Visitados:**
  - deslizar o cartão para a **direita** pelo corpo marca o expositor como
    visitado;
  - durante o gesto aparece o fundo azul (`#247DCA`) com ✓ e "Visitado";
  - o deslize só vale passando de 40% da largura;
  - os contadores das abas se atualizam, e uma mensagem discreta oferece
    "Desfazer", que devolve o item **à mesma posição**.
- **Visitados → Planejados:** deslizar para a **esquerda** mostra o fundo
  azul-marinho com ↶ e "Voltar para planejados". O expositor vai para o
  **fim** dos planejados, e "Desfazer" restaura o status e a posição de
  antes.
- **Cartão de visitado:**
  - fundo `#E6F3FF`, borda `#B8DCFA` e ícone de check `#247DCA`, com
    rótulo acessível "Visitado": o status não depende só da cor;
  - cantos, espaçamentos e dimensões iguais aos do cartão de sempre.
- **Textos de ajuda** atualizados para mencionar o deslize: a dica acima
  dos planejados e a mensagem de lista vazia dos visitados.

Arquivos:
- `lib/features/minha_feira/visitas_screen.dart`: o gesto, o fundo
  revelado, o "Desfazer" e o visual do visitado;
- `lib/features/minha_feira/favoritos_screen.dart`: `SavedPlaceCard`
  ganhou `color` e `borderColor` opcionais, e os favoritos não mudam;
- `lib/data/user/minha_feira_store.dart`:
  - `VisitItem.order`, lido da coluna `ordem` existente;
  - `returnToPlanned`, que leva o item ao fim dos planejados;
  - `restoreVisit`, que restaura status e posição para o "Desfazer".

### Decisões técnicas e por quê
- **`Dismissible` do Flutter, sem dependência nova,** no mesmo padrão já
  usado na exclusão de gastos. O status só muda depois que o banco grava
  (`confirmDismiss`); numa falha, o cartão volta ao lugar e o visitante é
  avisado.
- **Convivência de gestos:**
  - a alça de seis pontos (`ReorderableDragStartListener`) captura o
    arraste no toque inicial, então continua só reordenando, e arrastá-la
    na horizontal não muda o status;
  - rolagem vertical, toque e menu de três pontos mantêm o comportamento
    de antes.
- **Ordem:**
  - marcar como visitado não mexe na coluna `ordem`, então "Desfazer"
    devolve à posição exata;
  - voltar aos planejados grava `ordem` = maior + 1, a mesma regra de
    `addVisit`, e "Desfazer" grava de volta o valor de antes.

  Nenhuma tabela ou coluna nova.
- **O menu "Voltar para planejados" também passou a mandar o item para o
  fim** e a oferecer "Desfazer", para que gesto e menu façam a mesma coisa.
  Antes ele voltava à posição antiga.

### Como testar
- `flutter test test/features/minha_feira/visitas_swipe_test.dart`
- `flutter test`
- `flutter analyze`

### Resultados dos testes
- **Novo `visitas_swipe_test.dart`, com 7 testes:**
  - deslize à direita, com fundo azul e check durante o gesto, contadores
    atualizados e "Desfazer" na mesma posição;
  - gesto curto, rolagem vertical e toque não mudam o status, e o toque
    abre os detalhes;
  - cartão de visitado com as cores e o check com rótulo acessível;
  - deslize à esquerda para o fim dos planejados, com "Desfazer"
    restaurando;
  - cartão planejado inalterado;
  - a alça continua reordenando e não muda o status;
  - o menu segue como alternativa acessível;
  - o status persiste ao fechar e reabrir o banco, sem expositor em duas
    abas.
- Suíte completa: **1307 aprovados, 1 pulado** (o teste de link no
  Windows).
- `flutter analyze`: sem achados.

### Problemas encontrados e como foram resolvidos
- **Fundo do gesto não aparecia no teste.** O `Dismissible` só desenha o
  fundo depois de reconhecer o arraste, e o teste usava um único
  movimento. O teste passou a usar dois movimentos.

### Pendências / próximos passos
- **No celular:** sensação do gesto (limite de 40%), animações e "Desfazer"
  na prática.
- **Sem commit:** entra no commit único da F5.2.

## [F5.4] Painel administrativo: estrutura, autenticação e edições — 2026-10-27

### O que foi implementado
Primeira etapa do painel administrativo, em `backend/`, separado do app
Flutter:

- **Stack:**
  - FastAPI com páginas HTML (Jinja2);
  - SQLAlchemy 2 e Alembic;
  - PostgreSQL (via `docker-compose.yml`) em uso real e SQLite nos testes.
- **Autenticação administrativa** (`app/admins.py`, `app/security.py`,
  `app/web.py`):
  - senha com Argon2id, mínimo de 12 caracteres;
  - sessão em cookie assinado (HttpOnly, SameSite=Lax e, por padrão, só
    HTTPS), renovada no login;
  - CSRF em todos os formulários;
  - mensagem única para login inválido, sem revelar se o e-mail existe;
  - administrador inativo não entra.
  - Não existe usuário padrão: o primeiro administrador é criado por
    `python -m app.cli create-admin`, com a senha pedida no terminal.
- **Gestão de edições** (`app/editions.py`, telas em `app/templates/`):
  - **criar:** gera a edição em rascunho com a revisão 1;
  - **renomear:** o identificador é imutável;
  - **duplicar:** a edição nova registra de qual revisão veio, e a origem
    não muda;
  - **ciclo de vida:** rascunho ⇄ em teste → publicada → arquivada;
  - **arquivar** é definitivo, e não existe exclusão.
  - **Publicar fica bloqueado,** com o motivo explicado, enquanto a edição
    não tiver planta, estandes, expositores e grafo validados.
- **Modelo** (`app/models.py`, migração `alembic/versions/0001_inicial.py`):
  `admin_users`, `editions` e `edition_revisions`, com `package_version`
  único por edição e `source_edition_id`/`source_revision_id` para a
  duplicação.
- **Configuração só por variáveis de ambiente** (`app/config.py`): o painel
  não sobe sem banco ou com um segredo de sessão menor que 32 caracteres.

### Decisões técnicas e por quê
- **Iniciar a F5.4 antes de concluir a F5.3** (H8 e migração B3 pendentes)
  foi decisão explícita do autor. É um desvio de ordem do CLAUDE.md
  §23/§25, justificado porque o painel fica **isolado em `backend/`**: não
  toca no app, no grafo, nos checkpoints, nas coordenadas, nos CSVs nem no
  banco do visitante. A F5.3 continua pendente.
- **A edição é decisão arquitetural do autor: cada edição tem dados
  independentes.**
  - Os dados de planta, estandes, expositores e grafo pertencerão à
    **revisão** (`edition_revisions`), por chave estrangeira.
  - Duplicar uma edição será copiar as linhas da revisão de origem para uma
    revisão nova. Nesta etapa essas tabelas ainda não existem, e a revisão
    só guarda versão, estado e origem.
  - Isso segue o ADR-F53-001: `editionId` imutável (D1) e revisões com
    `packageVersion` crescente (D4).
- **Páginas HTML no próprio FastAPI** (escolha do autor): uma stack só, em
  Python, sem Node e sem um segundo projeto Flutter.
- **Regras de negócio fora das rotas** (`app/editions.py`), para testar sem
  HTTP. A publicação passa por `publication_blockers`, onde entrarão as
  validações dos dados.
- **Sem documentação automática da API** (`/docs` e `/openapi.json`
  desligados): o painel não expõe uma API pública.
- **Commit da F5.2 antes de começar** (`195be3a`), a pedido do autor, para o
  painel partir de uma base limpa.

### Como testar
Dentro de `backend/` (passo a passo completo no `backend/README.md`):

- `python -m venv .venv` e depois
  `.venv\Scripts\python -m pip install -r requirements-dev.txt`
- `.venv\Scripts\python -m pytest`
- com o PostgreSQL:
  - `docker compose up -d`;
  - `alembic upgrade head`;
  - `python -m app.cli create-admin --email ...`;
  - `uvicorn --factory app.main:create_app`.

### Resultados dos testes
- **`pytest`: 38/38.** Cobre:
  - Argon2 e senha curta;
  - páginas protegidas;
  - login certo e errado (mensagem única), administrador inativo;
  - CSRF no login, no logout e nos formulários, e sessão renovada no login;
  - configuração insegura recusada, cookie seguro por padrão e ausência de
    `/docs`;
  - criação, identificadores inválidos e repetidos, nome obrigatório e
    HTML escapado;
  - renomear sem mudar o identificador;
  - duplicar sem tocar na origem;
  - transições permitidas e inválidas, publicação bloqueada, arquivamento
    definitivo, ausência de exclusão e 404;
  - migração Alembic: `upgrade` cria exatamente o esquema dos modelos e
    `downgrade` desfaz.
- **Teste de fumaça real:**
  - migração aplicada num SQLite temporário;
  - `uvicorn` no ar: `/health` ok, login 200, edições sem sessão
    redirecionam ao login (303), CSS servido.
- **App Flutter:** `flutter analyze` sem achados, e nenhum arquivo do app
  alterado.

### Problemas encontrados e como foram resolvidos
- **Um teste esperava o redirecionamento 303,** mas o cliente de teste
  segue redirecionamentos por padrão. Foi ajustado no próprio teste.
- **Aviso de configuração do Alembic** (`path_separator`): resolvido no
  `alembic.ini`.
- **Validação contra o PostgreSQL não feita:** o Docker Desktop não estava
  rodando nesta máquina. Fica pendente.

### Pendências / próximos passos
- **Validar contra o PostgreSQL:** abrir o Docker Desktop, rodar
  `docker compose up -d` e `alembic upgrade head`.
- **Proteção contra tentativas repetidas de login** (limite ou bloqueio
  temporário): ainda não existe.
- **Próximas etapas do painel:**
  - tabelas de planta, estandes, expositores e grafo por revisão;
  - cópia dos dados na duplicação;
  - importação e validação dos dados;
  - publicação, com uma edição ativa por vez;
  - API de sincronização para o app (F5.4, conforme ADR D10).
- **A F5.3** (H8 e migração B3) continua pendente.
- **Sem commit do painel.**

## [F5.4] Validação no PostgreSQL e limite de tentativas de login — 2026-10-27

### O que foi implementado
- **PostgreSQL via Docker validado:**
  - o Docker Desktop foi iniciado e o contêiner `postgres:17` (17.11) subiu
    pelo `docker-compose.yml`;
  - a senha fica no `backend/.env`, fora do git;
  - as migrações `0001_inicial` e `0002_login_attempts` foram aplicadas no
    banco de desenvolvimento.
- **Testes também no PostgreSQL:** com `EXPOGO_ADMIN_TEST_DATABASE_URL`, a
  suíte roda contra um banco descartável (`expogo_admin_test`), separado do
  de desenvolvimento. Sem a variável, continua no SQLite em memória.
- **Limite de tentativas de login** (`app/throttle.py`, tabela
  `login_attempts`, migração `0002`):
  - 5 falhas por e-mail ou 20 por IP, numa janela de 15 minutos, bloqueiam
    novas tentativas (HTTP 429, "Muitas tentativas de login...");
  - durante o bloqueio a senha não é conferida, nem a certa;
  - um login bem-sucedido limpa as falhas do e-mail;
  - falhas fora da janela são descartadas ao registrar uma nova.

### Decisões técnicas e por quê
- **Falhas no banco, e não na memória do processo:** valem com vários
  processos do servidor e sobrevivem a reinícios.
- **O bloqueio vale para qualquer e-mail, exista ou não,** para não revelar
  quais estão cadastrados. O limite por IP pega quem testa muitos e-mails
  diferentes.
- **Porta do PostgreSQL no host: 55432,** configurável por `EXPOGO_PG_PORT`.
  A 5432 já estava ocupada por outro serviço desta máquina, que não foi
  tocado.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com o contêiner no ar (`docker compose up -d`), definir
  `EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_admin:<senha>@127.0.0.1:55432/expogo_admin_test`
  e rodar o `pytest` (PostgreSQL).

### Resultados dos testes
- **`pytest`: 44/44 no SQLite e 44/44 no PostgreSQL 17.11.** Os 6 testes
  novos do limite cobrem:
  - 5 falhas bloqueiam até a senha certa;
  - o bloqueio expira depois da janela;
  - o login certo zera as falhas;
  - e-mail inexistente também bloqueia;
  - limite por IP com e-mails diferentes;
  - falhas antigas descartadas.
- **Banco de desenvolvimento:** `alembic_version` = `0002_login_attempts`,
  com as tabelas `admin_users`, `editions`, `edition_revisions` e
  `login_attempts`.

### Problemas encontrados e como foram resolvidos
- **Porta 5432 ocupada no host:** o compose passou a usar a 55432.
- **Os testes no PostgreSQL apagariam o banco de desenvolvimento:** foi
  criado o banco `expogo_admin_test`, só para os testes.

### Pendências / próximos passos
- **Gestão de plantas e estandes por revisão** (próxima etapa).
- **Atrás de um proxy reverso,** o IP do cliente precisará vir do cabeçalho
  confiável do proxy. Hoje é o IP da conexão.

## [F5.4] Painel: plantas e estandes por edição e revisão — 2026-10-27

### O que foi implementado
Segunda etapa do painel (`backend/`), sobre o commit da F5.4 inicial
(`92e0347`):

- **Plantas por revisão** (`floor_plans`):
  - envio de PNG ou JPEG de até 30 MB;
  - dimensões lidas do próprio arquivo (cabeçalho PNG `IHDR` ou JPEG
    `SOF`), sem dependência nova;
  - SHA-256 e tamanho registrados;
  - renomear;
  - remover, só se nenhum estande usa a planta;
  - ver a imagem, só com login.
- **Armazenamento das imagens** (`app/storage.py`):
  - pasta própria (`EXPOGO_ADMIN_STORAGE_DIR`, fora do repositório);
  - arquivo endereçado pelo SHA-256 e imutável;
  - escrita atômica (arquivo temporário + `os.replace`).
- **Estandes por revisão** (`stands`):
  - identificação oficial normalizada (maiúsculas, espaços simples), única
    na revisão, com letras, números, espaço, ponto, hífen e barra, até 32
    caracteres;
  - descrição opcional;
  - associação opcional a uma planta da **mesma** revisão;
  - cadastrar, editar e remover.
- **Telas:** lista de plantas com envio, renomeação e remoção; lista e
  cadastro de estandes; edição de estande. Os detalhes da edição passaram a
  mostrar, por revisão, a contagem de plantas e estandes, com links.
- **Duplicar uma edição agora copia as plantas e os estandes** da revisão de
  origem como linhas novas (`copy_revision_data`), sem tocar na origem. As
  imagens são compartilhadas pelo hash, sem copiar bytes.
- **Migração `0003_plantas_estandes`**, aplicada no PostgreSQL de
  desenvolvimento.

### Decisões técnicas e por quê
- **Isolamento por revisão.** Toda rota leva a edição **e** a revisão no
  endereço e confere que uma pertence à outra, e que a planta ou o estande
  pertence à revisão.
  - Um identificador de outra edição dá 404, nunca acesso cruzado.
  - Associar um estande a uma planta de outra revisão é recusado.
  - A mesma identificação de estande pode existir em edições diferentes.
- **Versionamento.** Só a revisão em **rascunho**, de edição em rascunho ou
  em teste, aceita alterações (`is_editable`). Uma edição arquivada fica
  somente leitura, inclusive pela camada de serviço.
- **Imagem fora do banco.**
  - **Endereçada pelo conteúdo:** a duplicação não copia bytes, e nenhuma
    revisão altera a imagem de outra.
  - **Metadados no banco:** guarda o que o manifesto do ADR-F53-001 exige da
    planta (hash, tamanho e dimensões).
- **Remover em rascunho é edição normal do rascunho.** Não há migração
  destrutiva. Uma planta usada por estandes não pode ser removida.
- **Fora desta etapa,** como pedido:
  - posicionar estandes na planta e alinhar a planta ao grafo;
  - expositores;
  - edição visual do grafo;
  - publicação automática.
- **App Flutter, grafo, checkpoints, coordenadas e A\*** não foram tocados.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- PostgreSQL: com o contêiner no ar, definir
  `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test` e
  rodar o `pytest`.

### Resultados dos testes
- **`pytest`: 68/68 no SQLite e 68/68 no PostgreSQL 17.11.**
- **24 testes novos em `test_plans_stands.py`:**
  - dimensões de PNG e JPEG;
  - arquivos que não são planta e planta grande demais;
  - envio com metadados e arquivo guardado, e a imagem servida igual ao
    enviado;
  - planta inválida ou com nome repetido;
  - imagem exige login;
  - renomear e remover planta, e planta com estandes não é removida;
  - estande com identificação normalizada, inválida (5 casos) ou repetida;
  - editar e remover estande;
  - **isolamento entre edições** (404 cruzado, planta de outra revisão
    recusada, mesma identificação em edições diferentes);
  - edição arquivada somente leitura;
  - duplicação copiando plantas e estandes sem alterar a origem e
    compartilhando o arquivo;
  - edição nova vazia;
  - CSRF.
- **Teste de fumaça com o PostgreSQL:** `/health` ok, login 200, plantas sem
  login redirecionam ao login.
- **`flutter analyze`:** sem achados, e nenhum arquivo do app alterado.

### Problemas encontrados e como foram resolvidos
- **Um teste de isolamento procurava "Pavilhão" na página da outra
  edição** e o achava no exemplo do campo de envio ("Pavilhão principal").
  Passou a verificar a mensagem de lista vazia.
- **Configuração:** `EXPOGO_ADMIN_STORAGE_DIR` passou a ser obrigatória.
  Dois testes de configuração foram ajustados.

### Pendências / próximos passos
- **Expositores por revisão,** com associação a estandes.
- **Posição dos estandes na planta** e alinhamento planta ↔ grafo.
- **Importação da base atual da ABCasa** para uma revisão, sem alterar os
  CSVs do app.
- **Validação e publicação.**
- **Sem commit desta etapa.**

## [F5.4] Painel: expositores por edição e revisão — 2026-10-27

### O que foi implementado
Terceira etapa do painel (`backend/`), sobre o commit de plantas e estandes
(`dfa113e`):

- **Expositores por revisão** (`exhibitors`):
  - nome, categoria opcional e **código da planilha** opcional (ex.:
    `EXP001`), normalizado em maiúsculas e único na revisão;
  - origem do cadastro (`source`: `manual` ou `planilha`).
- **Vínculo com estandes** (`exhibitor_stands`, muitos para muitos):
  - um expositor tem um ou mais estandes, e um estande pode ter mais de um
    expositor (coexpositores);
  - os estandes são informados pela identificação ("A-12, B-07") e
    resolvidos **só dentro da revisão**;
  - identificações repetidas são ignoradas, e uma desconhecida recusa o
    formulário com a lista do que não foi encontrado.
- **Telas:**
  - lista com pesquisa e cadastro;
  - edição e remoção;
  - expositor sem estande sinalizado ("Sem estande");
  - a lista de estandes mostra os expositores de cada um;
  - os detalhes da edição mostram a contagem por revisão.
- **Pesquisa** por nome, categoria, código ou estande, sem diferenciar
  maiúsculas nem acentos ("decoracao" encontra "Decoração").
- **Remover um estande com expositor vinculado é recusado.** Remover um
  expositor apaga só os vínculos dele; os estandes continuam.
- **Duplicar uma edição** passou a copiar também os expositores e os
  vínculos, apontando para os estandes **copiados**.
- **Preparação da importação por planilha** (não implementada):
  - entrada única validada (`ExhibitorInput` → `_validate`), usada pelo
    formulário e a ser reusada pela importação;
  - `external_code` como chave estável de cada linha, para a importação
    atualizar em vez de duplicar;
  - `source` para a origem.
- **Migração `0004_expositores`**, aplicada no PostgreSQL de
  desenvolvimento.

### Decisões técnicas e por quê
- **Expositor sem estande é permitido, mas sinalizado.** Exigir ao menos um
  estande impediria cadastrar expositores antes de a revisão ter estandes
  e, no futuro, importar uma planilha com linhas ainda sem estande.
- **Muitos para muitos** porque feiras têm estandes compartilhados e
  expositores com mais de um estande.
- **Estandes informados pela identificação, e não por uma lista de
  marcação:** com centenas de estandes, uma lista de caixas seria pouco
  prática, e o formato por identificação é o mesmo de uma futura coluna da
  planilha.
- **Pesquisa em Python, sobre os expositores da revisão,** e não em SQL:
  ignorar acentos funciona do mesmo jeito no SQLite e no PostgreSQL, e uma
  revisão tem centenas de expositores, não milhões.
- **Mesmas regras das etapas anteriores:**
  - isolamento por edição e revisão nas rotas (404 cruzado);
  - edição só em revisão em rascunho, de edição em rascunho ou em teste;
  - CSRF em todos os formulários;
  - HTML escapado.
- **App Flutter, grafos e dados da ABCasa** não foram tocados.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

### Resultados dos testes
- **`pytest`: 97/97 no SQLite e 97/97 no PostgreSQL 17.11.**
- **29 testes novos em `test_exhibitors.py`:**
  - cadastro com vários estandes, sem repetidos;
  - estande com mais de um expositor;
  - expositor sem estande sinalizado;
  - estande inexistente recusado;
  - validação de nome, categoria e código (5 casos);
  - código único na revisão, e sem código à vontade;
  - HTML escapado;
  - edição trocando dados e estandes, mantendo o próprio código;
  - remoção que mantém os estandes;
  - estande com expositor não é removido;
  - pesquisa (8 casos, inclusive sem acento e por estande);
  - isolamento entre edições;
  - edição arquivada somente leitura;
  - duplicação copiando expositores e vínculos sem alterar a origem;
  - CSRF;
  - entrada única com origem `planilha` e recusa de código repetido;
  - separação das identificações de estandes.
- **Banco de desenvolvimento:** `alembic_version` = `0004_expositores`.
- **`flutter analyze`:** sem achados, e nenhum arquivo do app alterado.

### Problemas encontrados e como foram resolvidos
- **Import circular** entre `revision_data` (cópia da revisão) e
  `exhibitors`: a cópia dos expositores é importada dentro da função.

### Pendências / próximos passos
- **Importação por planilha:** leitura do arquivo, prévia das mudanças e
  aplicação pela entrada única.
- **Posição dos estandes na planta** e alinhamento planta ↔ grafo.
- **Validação e publicação.**
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Painel: importação de expositores por CSV/XLSX — 2026-10-27

### O que foi implementado
Quarta etapa do painel (`backend/`), sobre o commit dos expositores
(`c5f177e`):

- **Importação por planilha** (`app/exhibitor_import.py`,
  `app/web_import.py`, telas `import_upload.html` e `import_review.html`):
  1. **Envio:**
     - CSV com `;`, `,` ou tabulação, em UTF-8 ou Windows-1252, ou XLSX
       (primeira aba), até 5 MB e 5.000 linhas;
     - as linhas ficam numa importação **pendente** (`exhibitor_imports`),
       sem tocar nos expositores.
  2. **Mapeamento de colunas:** nome (obrigatório), categoria, código
     oficial e estandes, com sugestão automática pelos cabeçalhos.
  3. **Pré-visualização:** cada linha vira novo, atualizar (código oficial
     já existente na revisão), sem alteração ou erro. A prévia mostra
     totais, expositores fora da planilha (mantidos) e o **relatório de
     erros em CSV**.
  4. **Confirmação:** o plano é recalculado e só é gravado sem nenhum erro,
     numa única transação. A importação fica registrada como aplicada, com
     o resumo.
- **Validações:**
  - nome ausente;
  - código inválido;
  - **código repetido no arquivo** (todas as linhas envolvidas);
  - **estande inexistente na revisão**;
  - limites dos campos.

  É a mesma validação do formulário (`ExhibitorInput` → `_validate`).
- **Expositores sem estande viram pendência de publicação**
  (`publication_blockers`), mostrada nos detalhes da edição, como pedido
  pelo autor.
- **Migração `0005_importacoes`**, aplicada no PostgreSQL de
  desenvolvimento.
- **Dependência nova:** `openpyxl` 3.1.5, para ler XLSX, instalada no venv
  do painel e registrada no `requirements.txt`.

### Decisões técnicas e por quê
- **Tudo ou nada.**
  - Com qualquer linha com erro, a confirmação é recusada e nada é gravado.
  - Se uma gravação falhar no meio (por exemplo, o estado mudou entre a
    prévia e a confirmação), a transação inteira é desfeita com `rollback`
    e a importação continua pendente.
  - Optou-se pelo `rollback` da transação da requisição em vez de um
    savepoint, que tem limitações no driver SQLite do Python.
- **Sem exclusão automática:** expositores que não estão na planilha são
  mantidos, e a prévia diz quantos.
- **Atualização pelo código oficial** (`external_code`, único na revisão).
  - Linhas sem código viram cadastros novos.
  - Numa atualização, uma coluna **não mapeada** mantém o valor atual, e
    uma coluna mapeada substitui (inclusive os estandes).
- **As linhas lidas ficam no banco, e não na sessão:** o cookie de sessão
  não comporta milhares de linhas, e o registro serve de histórico.
- **Plano recalculado na confirmação:** o que vale é o estado do banco no
  momento de gravar, não o da prévia.
- **Mesmas regras das etapas anteriores:**
  - só revisões editáveis, tanto no envio quanto na confirmação;
  - isolamento por edição e revisão (a importação de uma edição dá 404 pelo
    endereço de outra);
  - CSRF;
  - HTML escapado.
- **O relatório de erros neutraliza fórmulas** (`=`, `+`, `-`, `@`) para o
  Excel não executar conteúdo vindo da planilha.
- **Ajuste nas rotas de expositor:** o identificador foi restrito a números
  (`{exhibitor_id:int}`) para não capturar `/expositores/importar`.
- **App Flutter e grafos** não foram tocados.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pip install -r requirements-dev.txt` (inclui o
  openpyxl);
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

### Resultados dos testes
- **`pytest`: 118/118 no SQLite e 118/118 no PostgreSQL 17.11.**
- **21 testes novos em `test_import.py`:**
  - leitura de CSV com `;` e acentos em UTF-8, com `,` em Windows-1252, e
    de XLSX com números e linhas vazias;
  - arquivos recusados (5 casos);
  - sugestão de colunas;
  - prévia que classifica e não grava, e confirmação que grava com
    `source=planilha` e mantém quem está fora da planilha;
  - XLSX ponta a ponta;
  - linha igual fica sem alteração;
  - colunas não mapeadas mantêm valores;
  - **erros bloqueiam tudo e geram relatório** (código duplicado, estande
    inexistente, nome ausente, fórmula neutralizada);
  - **falha simulada no meio da gravação sem alteração parcial**;
  - mapeamento inválido;
  - só revisões editáveis;
  - importação aplicada não é reaplicada;
  - **isolamento entre edições**;
  - CSRF;
  - expositor sem estande como pendência de publicação.
- **Banco de desenvolvimento:** `alembic_version` = `0005_importacoes`.
- **`flutter analyze`:** sem achados, e nenhum arquivo do app alterado.

### Problemas encontrados e como foram resolvidos
- **A rota `/expositores/{id}` capturaria `/expositores/importar`** e
  responderia 422. O parâmetro passou a aceitar só números.
- **Um teste de sugestão de colunas estava permissivo demais:** foi
  reescrito com a comparação exata.

### Pendências / próximos passos
- **Importação de estandes por planilha** (a de expositores exige que os
  estandes já existam).
- **Posição dos estandes na planta** e alinhamento planta ↔ grafo.
- **Validação completa e publicação.**
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Painel: importação de estandes por CSV/XLSX — 2026-10-27

### O que foi implementado
Quinta etapa do painel (`backend/`), sobre o commit da importação de
expositores (`8c3536b`):

- **Importação de estandes por planilha** (`app/stand_import.py`), em
  **Estandes → Importar planilha**, só em revisões editáveis, com o mesmo
  fluxo da de expositores:
  1. **Envio:** CSV ou XLSX, mesmos limites (5 MB, 5.000 linhas).
  2. **Mapeamento:** identificação oficial (obrigatória), descrição e
     planta, com sugestão pelos cabeçalhos.
  3. **Pré-visualização:**
     - cada linha vira novo, atualizar, sem alteração ou erro;
     - mostra quantos expositores estão vinculados a cada estande
       atualizado e quantos estandes fora da planilha serão mantidos;
     - relatório de erros em CSV.
  4. **Confirmação:** o plano é recalculado e gravado tudo ou nada.
- **Validações:**
  - identificação ausente, inválida ou repetida no arquivo (`a-12` e `A-12`
    contam como a mesma);
  - planta inexistente na revisão ou nome ambíguo;
  - descrição longa demais.
- **Reaproveitamento:**
  - a leitura de CSV/XLSX, a sugestão de colunas, o mapeamento vindo do
    formulário e o relatório saíram de `exhibitor_import.py` para o módulo
    comum `app/spreadsheet.py`;
  - as rotas (`app/web_import.py`) e as telas (`import_upload.html`,
    `import_review.html`) passaram a servir os dois tipos, cada um sob o seu
    trecho do endereço (`/expositores/...` ou `/estandes/...`).
- **Migração `0006_importacao_estandes`:**
  - a tabela `exhibitor_imports` passa a se chamar `spreadsheet_imports` e
    ganha a coluna `kind` (expositores ou estandes);
  - as importações existentes ficam como de expositores;
  - a migração é reversível;
  - foi aplicada no PostgreSQL de desenvolvimento.
- As rotas de estande passaram a aceitar só identificadores numéricos
  (`{stand_id:int}`), para não capturarem `/estandes/importar`.

### Decisões técnicas e por quê
- **A identificação oficial é a chave dentro da revisão.**
  - Uma linha com identificação já cadastrada atualiza a descrição e a
    planta; as demais criam estandes.
  - A identificação nunca é alterada pela importação.
- **Vínculos com expositores preservados:** a atualização altera o **mesmo
  registro** (mesmo id), em vez de apagar e recriar. Os vínculos
  expositor ↔ estande continuam valendo, e a prévia mostra quantos são.
- **Sem exclusão automática:** estandes fora da planilha ficam como estão.
  Isso também protege os vínculos com expositores.
- **Planta indicada pelo nome:**
  - a comparação, entre as plantas **da revisão**, ignora acentos e
    maiúsculas;
  - a importação não cria plantas: um nome inexistente é erro, e uma planta
    de outra edição nunca é aceita, mesmo com o mesmo nome.
- **Coluna mapeada substitui, coluna não mapeada mantém** (mesma regra dos
  expositores). Com a coluna de planta mapeada, uma célula vazia deixa o
  estande sem planta.
- **Tudo ou nada:** com qualquer erro, nada é gravado. Uma falha no meio
  desfaz a transação inteira (`rollback`), e a importação continua
  pendente.
- **Uma tabela para as duas importações, com `kind`,** em vez de uma tabela
  por tipo:
  - o registro é o mesmo (arquivo, cabeçalhos, linhas, situação, resumo);
  - uma importação só é encontrada pelo endereço do seu tipo, da sua
    revisão e da sua edição (404 em qualquer outro).
- **Fora do escopo, como pedido:** a posição do estande na planta e
  qualquer alteração dos grafos.
- **App Flutter:** não foi tocado.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

### Resultados dos testes
- **`pytest`: 136/136 no SQLite e 136/136 no PostgreSQL 17.11.** Os 118
  testes anteriores continuam passando, sem mudança de comportamento na
  importação de expositores.
- **17 testes novos em `test_stand_import.py`:**
  - sugestão de colunas e mapeamento inválido;
  - prévia que classifica e não grava, e confirmação que grava (planta
    reconhecida sem acento e em minúsculas);
  - **atualização preserva o registro e os expositores vinculados**;
  - estandes fora da planilha mantidos;
  - coluna não mapeada mantém a planta;
  - XLSX ponta a ponta;
  - nada a importar;
  - **erros bloqueiam tudo** (identificação duplicada, ausente e inválida,
    planta inexistente, descrição longa) e geram o relatório;
  - fórmulas neutralizadas no relatório;
  - planta de outra edição recusada;
  - **falha simulada no meio da gravação sem alteração parcial**;
  - só revisões editáveis;
  - importação aplicada não é reaplicada;
  - **isolamento entre edições e entre tipos de importação**;
  - CSRF;
  - rotas de estande intactas.
- **1 teste novo de migração:** uma importação criada na 0005 passa, na
  0006, a ser de expositores, e volta intacta no downgrade.
- **Banco de desenvolvimento:** `alembic_version` = `0006_importacao_estandes`.
- **App Flutter:** nenhum arquivo do app alterado (`git diff` vazio em
  `lib/`, `assets/`, `android/` e `test/`).

### Problemas encontrados e como foram resolvidos
- **No PostgreSQL, o banco de testes ainda tinha a tabela antiga
  `exhibitor_imports`**, de execuções anteriores. O `drop_all` dos testes
  não a conhece e falhava, porque ela depende de `edition_revisions`.
  Solução: os testes descartam antes as tabelas com nomes antigos
  (`_OLD_TABLES` no `conftest.py`). O teste de migração faz o mesmo.

### Pendências / próximos passos
- **Posição dos estandes na planta** e alinhamento planta ↔ grafo.
- **Validação completa e publicação** da revisão.
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Ajuste: célula vazia de planta não remove o vínculo — 2026-10-27

### O que foi implementado
Ajuste na importação de estandes, antes do commit dela, a pedido do autor:

- **Célula vazia (ou só com espaços) na coluna de planta mantém a planta
  atual** do estande. Isso substitui a regra da entrada anterior, em que a
  célula vazia tirava o estande da planta.
- **A remoção passou a ser explícita:**
  - a célula deve conter `SEM PLANTA`, sem diferenciar maiúsculas
    (`REMOVE_PLAN` em `app/stand_import.py`);
  - a prévia mostra "Remover da planta" na linha;
  - as telas de envio e de colunas explicam a regra.
- Em estande **novo**, a célula vazia deixa o estande sem planta, porque não
  há vínculo a preservar.

### Decisões técnicas e por quê
- **Omissão nunca apaga dados.** Uma planilha incompleta não deve desfazer
  silenciosamente associações feitas no painel. É o mesmo princípio de não
  excluir estandes ausentes.
- **Um marcador textual para a remoção**, em vez de uma opção na tela: a
  decisão fica registrada linha a linha na própria planilha.
- **Uma planta chamada "Sem planta" torna o marcador ambíguo:** a linha vira
  erro e pede para renomear a planta, em vez de adivinhar a intenção.
- **Vínculos com expositores:** não são afetados pela remoção da planta.

### Como testar
Dentro de `backend/`, `.venv\Scripts\python -m pytest` (SQLite), e com
`EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
(PostgreSQL).

### Resultados dos testes
- **`pytest`: 140/140 no SQLite e 140/140 no PostgreSQL 17.11.**
- **4 testes novos:**
  - célula vazia mantém a planta (a linha fica "sem alteração");
  - célula vazia em estande novo deixa o estande sem planta;
  - remoção explícita com `sem planta`: remove, mantém os expositores
    vinculados e não conta como mudança em estande que já estava sem
    planta;
  - marcador ambíguo com uma planta de mesmo nome dá erro.
- **1 teste ajustado:** o de vínculos com expositores agora confere que a
  planta foi mantida.

### Problemas encontrados e como foram resolvidos
Nenhum.

### Pendências / próximos passos
- **Posicionamento visual dos estandes na planta** (próxima etapa).

## [F5.4] Painel: posicionamento visual dos estandes na planta (v1) — 2026-10-27

### O que foi implementado
Sexta etapa do painel (`backend/`), sobre o commit da importação de estandes
(`806155a`):

- **Editor de posições** (`app/web_positions.py`,
  `templates/plan_positions.html`, `static/plan_positions.js`), aberto pela
  lista de plantas ("Posicionar estandes"):
  - a planta abre ajustada à tela;
  - **zoom** pela roda do mouse (em torno do cursor), pinça com dois dedos,
    botões e teclas `+`/`-`/`0`;
  - **movimentação** arrastando a imagem ou pelas setas;
  - lista dos estandes **desta planta e dos sem planta**, com filtro por
    texto e por situação, selo "Posicionado"/"Sem posição" e contagem
    ("2 de 3 posicionado(s) · 1 sem posição");
  - **marcadores** com a identificação de cada estande posicionado, sempre
    do mesmo tamanho na tela, independentemente do zoom, e com opção de
    ocultar os rótulos;
  - selecionar um estande e clicar na planta grava a posição; um novo
    clique move o estande, e "Remover posição" tira a posição.
- **Dados:** `stands.pos_x` e `pos_y` (migração `0007_posicao_estandes`,
  `DOUBLE PRECISION` no PostgreSQL), aplicada no banco de desenvolvimento.
- **Serviço** (`app/revision_data.py`): `set_stand_position`,
  `clear_stand_position` e `parse_position`.
  - `update_stand` descarta a posição quando a planta muda.
  - `copy_revision_data` copia as posições na duplicação.
- **Rotas JSON**, com CSRF:
  - `POST .../plantas/{id}/posicoes` (estande, x, y);
  - `POST .../plantas/{id}/posicoes/{estande}/remover`.
- **Indicação nas telas:**
  - lista de plantas: "N de M posicionado(s)";
  - lista de estandes: coluna Posição, com link "Sem posição" para o editor;
  - cadastro do estande: link para posicionar e aviso de que trocar a
    planta descarta a posição;
  - prévia da importação de estandes: avisa quando a posição será
    descartada.

### Decisões técnicas e por quê
- **Coordenadas relativas à imagem (0 a 1), e não pixels da tela:**
  - a posição não depende do tamanho da janela, do zoom nem do dispositivo;
  - o pixel da imagem é obtido por `pos_x × largura` (as dimensões ficam
    na planta);
  - ficam 6 casas decimais (`POSITION_DECIMALS`): na planta da ABCasa
    (2918 × 3040), o arredondamento é menor que 0,01 px.
- **Sistema da imagem (origem no canto superior esquerdo, y para baixo).**
  - É o mesmo sistema dos CSVs da base espacial antes da conversão.
  - A conversão para o domínio do app (+y para cima, §7.4) não é feita
    aqui. Ela pertence à futura etapa de alinhamento planta ↔ grafo, para
    não haver duas conversões.
- **Um estande de outra planta não é movido pelo mapa.** Trocar de planta
  é uma decisão do cadastro, explícita; um clique no mapa não deve fazer
  isso por acidente. Um estande **sem** planta passa a ser da planta ao
  ser posicionado: é o caso comum depois da importação.
- **Trocar a planta descarta a posição,** porque ela era relativa à planta
  anterior. A importação avisa isso na prévia, e salvar o cadastro sem
  trocar a planta mantém a posição.
- **JavaScript próprio, sem biblioteca:**
  - a imagem fica num "palco" do tamanho natural da planta, deslocado e
    escalado por CSS (`transform`);
  - o marcador tem tamanho zero no ponto exato e compensa a escala
    (`--inv`);
  - o DOM é montado com `textContent`, sem HTML vindo de dados;
  - o painel não depende de CDN.
- **Gravação imediata, por clique,** em vez de um "salvar tudo": cada
  posição é uma alteração pequena e validada no servidor, e nada fica
  perdido se a página fechar.
- **Versionamento e isolamento como nas etapas anteriores:**
  - só revisões editáveis gravam;
  - revisões somente leitura abrem o editor em modo de consulta;
  - planta e estande de outra revisão dão 404.
- **Grafos, checkpoints, coordenadas da base espacial e o app Flutter**
  não foram tocados.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

Teste de interface (fora do repositório): o painel foi servido com um
SQLite temporário e dirigido no Chrome real por um roteiro Playwright, num
ambiente Python separado, sem alterar as dependências do painel.

### Resultados dos testes
- **`pytest`: 162/162 no SQLite e 162/162 no PostgreSQL 17.11.**
- **22 testes novos em `test_positions.py`:**
  - o editor mostra os estandes da planta e os sem planta (e não os de
    outra planta);
  - as listagens indicam os pendentes;
  - a posição é gravada em fração da imagem, e o pixel é derivado das
    dimensões da planta;
  - **precisão sub-pixel** (erro < 0,01 px em 2918 × 3040);
  - bordas 0 e 1 aceitas;
  - valores inválidos recusados (fora de 0–1, texto, NaN, infinito,
    vazio);
  - estande sem planta passa a ser da planta;
  - estande de outra planta recusado;
  - mover e remover a posição;
  - trocar a planta no cadastro descarta a posição;
  - a importação avisa e descarta a posição só quando a planta muda;
  - a duplicação copia as posições sem ligar as edições;
  - somente revisões editáveis, na rota e no serviço;
  - isolamento entre edições;
  - CSRF;
  - login exigido.
- **Teste de interface no Chrome: 22/22 verificações**, entre elas:
  - ajuste à tela;
  - clique gravando exatamente (0,25; 0,5) no pixel (300, 450);
  - zoom de 400% com o marcador fixo sobre o mesmo pixel e do mesmo
    tamanho na tela;
  - arrasto que move a imagem sem gravar posição;
  - gravação sob zoom igual ao pixel sob o cursor;
  - filtros e contagem;
  - estande sem planta;
  - clique fora da planta recusado;
  - remoção;
  - ocultar rótulos;
  - largura de celular (390 px) sem rolagem horizontal;
  - nenhum erro no console.
- **Banco de desenvolvimento:** `alembic_version` = `0007_posicao_estandes`.
- **App Flutter:** nenhum arquivo alterado (`git diff` vazio em `lib/`,
  `assets/`, `android/` e `test/`).

### Problemas encontrados e como foram resolvidos
- **Cada clique gravava a posição deslocada de 1 pixel de tela** (0,0012 da
  largura). Só o teste no navegador real revelou isso.
  - Causa: o editor media a partir da caixa externa do viewport, que
    inclui a borda de 1 px, enquanto a imagem é posicionada dentro dela.
  - Correção: todos os cálculos usam a área interna (`clientLeft`,
    `clientWidth`), e o teste passou a exigir a posição exata.
- **`button { display: inline-block }` anulava o atributo `hidden`**, e o
  botão "Remover posição" aparecia sem posição. Foi acrescentada a regra
  global `[hidden] { display: none !important; }`.
- **Os rótulos dos filtros quebravam linha** no desktop ("Sem / posição"),
  porque todo `label` é bloco no painel. O CSS foi ajustado.
- O único recurso com 404 no navegador é o `favicon.ico`, que o painel
  nunca teve. Não tem relação com o editor.

### Pendências / próximos passos
- **Alinhamento planta ↔ grafo:** relacionar a imagem do painel ao sistema
  da base espacial (conversão para +y para cima), sem alterar os grafos.
- **Posições como pendência de publicação** (estandes sem posição), se o
  autor quiser.
- **Validação completa e publicação** da revisão.
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Painel: pendência de estandes sem posição e alinhamento planta ↔ grafo (v1) — 2026-10-27

### O que foi implementado
Sétima etapa do painel (`backend/`), sobre o commit do posicionamento
(`1c24f3d`):

- **Pendência de publicação** (`publication_blockers`): estandes **com
  expositores** e ainda sem posição na planta. Eles são destinos de rota e
  precisam ser navegáveis. Estandes sem expositores não entram.
- **Análise do formato atual do grafo**, só leitura, em
  `assets/base_espacial/`:
  - `nos.csv`: 1.100 nós (885 APROXIMACAO, 166 CRUZAMENTO, 32 POI_WC,
    14 POI, 3 CONTROLE), com coordenadas de imagem (+y para baixo) da
    planta 2918 × 3040; 924 são fracionárias;
  - `arestas.csv`: 2.112 arestas bidirecionais, com peso cadastrado e
    nenhum extremo inexistente;
  - `arestas_geometria.csv`: 30 pontos intermediários em 29 arestas;
  - não há `manifest.json` ainda (previsto para a F5.3.2).
- **Cópia somente leitura do grafo por revisão** (`app/graph_copy.py`,
  tabela `graph_copies`):
  - lê os três CSVs no formato do app e guarda nós, arestas (com peso),
    traçados e o SHA-256 de cada arquivo;
  - valida ids repetidos, tipos de nó, coordenadas e pesos inválidos,
    extremos e traçados de arestas inexistentes, e reúne todos os
    problemas numa só mensagem.
- **Alinhamento por pontos de referência** (`app/alignment.py`, tabela
  `alignment_points`, por planta da revisão):
  - cada ponto associa um nó do grafo a um lugar na imagem da planta, em
    fração de 0 a 1;
  - uma **similaridade** (escala, rotação e deslocamento) é ajustada por
    mínimos quadrados;
  - a **precisão** é validada por verificação cruzada: o ajuste é refeito
    sem cada ponto.
- **Telas:**
  - "Grafo e alinhamento" da revisão (`revision_graph.html`), com o envio
    da cópia, o resumo e a situação do alinhamento de cada planta;
  - editor de alinhamento (`plan_alignment.html`,
    `static/plan_alignment.js`).
- **Editor de alinhamento:**
  - grafo em SVG sobre a planta, já transformado, com camadas de arestas
    e nós e controle de opacidade;
  - busca de nó;
  - lista de pontos com resíduo, erro de verificação e remoção;
  - quadro com escala, rotação, deslocamento, RMS, maior erro, tolerância
    e espalhamento.
- **Visualizador compartilhado** (`static/plan_viewer.js`): o zoom, a
  movimentação e a pinça do editor de posições foram extraídos para um
  módulo usado pelos dois editores.
- **Migração `0008_grafo_alinhamento`**, aplicada no PostgreSQL de
  desenvolvimento.

### Decisões técnicas e por quê
- **Uma cópia do grafo na revisão, em vez de ler os arquivos do app.**
  - O alinhamento pertence à edição e à revisão, e a duplicação precisa
    levá-lo junto.
  - Os hashes registram exatamente qual versão dos arquivos foi alinhada.
  - O painel não depende do caminho do repositório Flutter nem pode
    alterá-lo.
- **A cópia preserva os valores originais** (coordenadas, pesos e ids).
  Nenhuma conversão de eixo é aplicada: a transformação do alinhamento é
  derivada e só é usada no desenho. Nós, arestas, checkpoints e o A* não
  são tocados (CLAUDE.md §7, §8).
- **Similaridade, e não transformação afim ou projetiva:**
  - planta e grafo são o mesmo desenho, então só cabem escala uniforme,
    rotação e deslocamento;
  - uma afim (6 parâmetros) absorveria erros de marcação como
    "cisalhamento" e esconderia pontos errados;
  - não há reflexão, porque os dois lados estão em coordenada de imagem
    (+y para baixo);
  - a rotação positiva é horária, como se vê na tela.
  - A conversão para o domínio do app (+y para cima, §7.4) continua na
    fronteira de importação do app e não foi tocada.
- **A validação da precisão usa o erro de verificação (deixar um de
  fora),** e não só o resíduo.
  - Com poucos pontos, o resíduo é otimista: com 2 é sempre zero.
  - O erro de verificação mede se o alinhamento acerta um lugar que não
    foi usado para construí-lo.
  - Por isso são exigidos **3 pontos** no mínimo.
- **Tolerância relativa à planta:** 0,25% da diagonal, cerca de 10 px na
  ABCasa. O critério continua coerente se a planta for enviada em outra
  resolução.
- **Espalhamento mínimo de 30% da diagonal:** pontos exatos, mas todos num
  canto, não garantem o restante da planta.
- **Substituir a cópia nunca apaga pontos por omissão:** é recusada se
  algum ponto usa um nó que deixaria de existir. Mesmo princípio da
  importação.
- **Gravação atômica:** se o ajuste for recusado (nós distintos nas mesmas
  coordenadas), o ponto não fica gravado (`rollback`).
- **A navegação do app não foi integrada,** como pedido.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

Testes de interface (fora do repositório): o painel foi servido com um
SQLite temporário e dirigido no Chrome real por roteiros Playwright, num
ambiente Python separado.

### Resultados dos testes
- **`pytest`: 189/189 no SQLite e 189/189 no PostgreSQL 17.11.**
- **26 testes novos em `test_alignment.py`:**
  - o ajuste recupera escala 1,5, rotação 10° e deslocamento (120, 40)
    exatos;
  - casos com 0, 1 e 2 pontos;
  - nós no mesmo lugar são recusados;
  - **leitura dos CSVs reais do app: 1.100 nós, 2.112 arestas e 29
    traçados, com coordenadas e pesos idênticos aos do CSV e hashes dos
    arquivos inalterados antes e depois**;
  - problemas dos arquivos reunidos;
  - arquivos mal formados;
  - resumo da cópia, e envio com erro que não grava;
  - editor com as coordenadas originais e o traçado em ordem;
  - alinhamento válido que recupera a transformação;
  - **ponto 25 px fora detectado (erro de verificação de 25,0 px)** e
    corrigido;
  - pontos concentrados não validam;
  - remover ponto;
  - pontos inválidos recusados;
  - ajuste recusado não deixa o ponto gravado;
  - a cópia não muda com o alinhamento;
  - **grafo real da ABCasa sobre uma planta de 2918 × 3040: os pontos nos
    próprios nós dão a identidade**;
  - somente revisões editáveis;
  - substituição que não apaga pontos;
  - duplicação independente;
  - remover a planta remove os pontos dela;
  - isolamento entre edições;
  - CSRF.
- **1 teste novo de pendência** (`test_positions.py`).
- **Interface no Chrome:**
  - **alinhamento 24/24.** Uma planta em grade e um grafo cujos nós caem
    nos cruzamentos por escala 0,8, rotação −5° e deslocamento (60, −30).
    Marcando 4 nós (3 por clique no nó e 1 pela busca), o painel recuperou
    0,80000, −5,000° e (60,00; −30,00), com **todos os 30 nós sobre os
    cruzamentos** (pior desvio 0,00 px). Também passaram: o tamanho do nó
    constante e a posição exata sob zoom de 400%, o ponto 40 px fora
    apontado como "Impreciso" (com o nó nomeado), a remoção, a busca, as
    camadas, a largura de celular e nenhum erro no navegador;
  - **editor de posições 22/22,** de novo, depois da extração do
    visualizador compartilhado.
- **Banco de desenvolvimento:** `alembic_version` = `0008_grafo_alinhamento`.
- **App Flutter e base espacial:** nenhum arquivo alterado (`git diff`
  vazio em `lib/`, `assets/`, `android/` e `test/`).

### Problemas encontrados e como foram resolvidos
- **No roteiro do navegador, nós fora da área visível:** sem pontos, o
  grafo aparece com as coordenadas do CSV e alguns cantos ficam fora da
  tela. O roteiro passou a selecionar pela busca quando o nó não está
  visível, como faria um usuário. A tela já oferece isso.
- **A comparação de tamanho do nó sob zoom usava dois nós diferentes** (um
  marcado, maior). O roteiro foi corrigido para medir o mesmo nó.
- **As mensagens usavam ponto decimal** ("40.0 px"), diferente do quadro
  ("40,0"). Foram padronizadas com vírgula.
- **Observação:** com um ponto errado, os pontos vizinhos também aparecem
  "Fora", porque o erro contamina os ajustes feitos sem eles. É o
  comportamento esperado da validação cruzada, e a mensagem nomeia o pior
  ponto.

### Pendências / próximos passos
- **Alinhar a planta real da ABCasa no painel** (a cópia local, fora do
  git) e registrar o resultado.
- Decidir se um **alinhamento válido** passa a ser pendência de
  publicação.
- **Usar o alinhamento:** associar estandes posicionados aos nós de
  aproximação (sem alterar o grafo) e, na F5.4/sincronização, levar ao
  pacote. A navegação do app continua sem integração.
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Painel: nó de chegada dos estandes (associação a nós de aproximação) — 2026-10-27

### O que foi implementado
Oitava etapa do painel (`backend/`), sobre o commit do alinhamento
(`dcd6567`):

- **Serviço** (`app/arrival.py`):
  - `arrival_options`: sugestões e busca, sem gravar nada;
  - `set_arrival_node` e `clear_arrival_node`;
  - `navigation_blockers`: pendências de publicação.
- **Dados:** coluna `stands.arrival_node_id` (migração `0009_no_de_chegada`,
  aplicada no PostgreSQL de desenvolvimento), com o id de um nó da cópia do
  grafo da revisão.
- **Rotas** (`app/web_positions.py`):
  - `GET .../plantas/{id}/chegada/opcoes` (só consulta);
  - `POST .../plantas/{id}/chegada`;
  - `POST .../plantas/{id}/chegada/{estande}/remover`, com CSRF.
- **Editor de posições:** ao selecionar um estande, aparece a seção "Nó de
  chegada", com:
  - o nó atual;
  - os 5 nós de aproximação mais próximos, numerados na lista e na planta,
    com linhas tracejadas até o estande;
  - a distância em pixels da planta e os nós já usados por outros
    estandes;
  - a busca manual por id ou rótulo;
  - o botão "Escolher" e a remoção;
  - um aviso quando o alinhamento da planta não está válido.

  A lista de estandes ganhou o selo "Sem chegada", o filtro correspondente
  e a contagem de destinos sem nó de chegada.
- **Pendências de publicação** para os estandes com expositores:
  - a revisão sem cópia do grafo;
  - planta sem alinhamento válido;
  - estandes sem nó de chegada;
  - nó de chegada inexistente no grafo.
- **Proteções e cópia:**
  - a substituição da cópia do grafo é recusada se um nó de chegada
    deixaria de existir ou de ser APROXIMACAO;
  - a duplicação da edição copia o nó de chegada.

### Decisões técnicas e por quê
- **Sugestões calculadas no servidor com o alinhamento existente.** Os nós
  APROXIMACAO são levados à planta pela similaridade da etapa anterior e
  ordenados pela distância até a posição do estande. O servidor é a fonte
  única do cálculo, e o teste automatizado cobre exatamente o que a tela
  mostra.
- **A distância é em pixels da planta**, só para comparar candidatos. Não
  é convertida nem apresentada como metros (CLAUDE.md §7.1).
- **Nunca há associação automática:**
  - a consulta das sugestões não grava;
  - um clique num candidato no mapa só destaca o botão na lista;
  - apenas o botão "Escolher" grava.

  Isso atende ao pedido de não associar o mais próximo sem confirmação.
- **Só nós de aproximação:** o nó de chegada é o ponto do grafo junto ao
  estande. Cruzamentos, POIs e controles são recusados, tanto nas
  sugestões quanto na gravação.
- **Um nó de chegada por estande nesta versão.** A base tem expositores
  com mais de uma frente (por exemplo, PA0001 e PA0002 para EXP001). Mais
  de um nó por estande, com a escolha do lado (§9), fica como evolução.
- **Nó compartilhado é permitido, mas sinalizado** ("também usado por
  B-07"). Estandes vizinhos podem, legitimamente, ter o mesmo acesso.
- **Mover o estande não apaga o nó de chegada.** A escolha é explícita e
  continua válida; as sugestões são recalculadas na hora.
- **A publicação exige alinhamento válido** só nas plantas que contêm
  destinos (estandes com expositores). Plantas sem destinos não bloqueiam.
- **Grafo, Flutter e A\*:** nós, arestas, pesos, coordenadas e checkpoints
  não foram tocados. O estande guarda só o id do nó.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

Testes de interface (fora do repositório): roteiros Playwright no Chrome
real, contra o painel servido com um SQLite temporário.

### Resultados dos testes
- **`pytest`: 210/210 no SQLite e 210/210 no PostgreSQL 17.11.**
- **21 testes novos em `test_arrival.py`:**
  - sugestões ordenadas pela distância via alinhamento, só de aproximação,
    com a distância conferida (1,5 × √13 px);
  - as sugestões mudam com o alinhamento;
  - busca por id ou rótulo (sem nós de outros tipos);
  - estande sem posição só tem a busca;
  - escolha explícita e remoção;
  - **nó inexistente, cruzamento, POI e vazio recusados**;
  - nó já usado sinalizado;
  - a associação não altera a cópia do grafo;
  - o editor indica os destinos sem chegada;
  - **pendências de publicação passo a passo** (sem alinhamento → sem nó
    → nenhuma), sem exigência para estandes sem expositores;
  - revisão sem cópia do grafo;
  - substituição da cópia que não desfaz nó de chegada (nem quando o nó
    muda de tipo);
  - somente revisões editáveis;
  - duplicação independente;
  - isolamento entre edições;
  - CSRF;
  - **grafo real da ABCasa: um estande posicionado junto do ponto PA0001
    recebe P|PA0001 como primeira sugestão (a 2,8 px), sem associação
    automática.**
- **Interface no Chrome:**
  - **nó de chegada 21/21:**
    - aviso sem alinhamento, e sugestões certas depois dele (P1 a 11 px,
      P2 a 30 px);
    - candidato desenhado exatamente sobre o nó (0,00 px);
    - clique no candidato só destaca, sem associar nem mover;
    - escolha, indicação do atual e remoção;
    - filtros e contagem;
    - busca manual;
    - pendências da edição zeradas;
    - celular sem rolagem horizontal;
    - nenhum erro no navegador.
  - **Regressão:** posições 22/22 e alinhamento 24/24.
- **Banco de desenvolvimento:** `alembic_version` = `0009_no_de_chegada`.
- **App Flutter e base espacial:** nenhum arquivo alterado.

### Problemas encontrados e como foram resolvidos
- **A linha do nó atual era desenhada duas vezes** quando ele também
  estava entre as sugestões. Foi corrigido; o teste de interface pegou o
  caso.
- **Rolagem horizontal no celular (80 px):** o quarto filtro ("Sem
  chegada") alargou a fileira de rótulos sem quebra de linha. A fileira
  passou a quebrar linha, e a coluna do layout ficou limitada
  (`minmax(0, 1fr)`).
- **Candidatos escondidos sob o marcador do estande:** os mais próximos
  ficam colados ao estande. Eles passaram a ser desenhados acima dos
  marcadores.
- **Script grande em heredoc do Bash falhou de novo:** o patch do
  JavaScript foi aplicado por um script Python gravado em arquivo.

### Pendências / próximos passos
- **Alinhar a planta real da ABCasa no painel** e associar os estandes
  reais. Os pontos de aproximação já trazem o expositor (`id_expositor`) e
  podem ajudar a conferir as escolhas.
- **Mais de um nó de chegada por estande** (estandes com mais de uma
  frente) e a escolha do lado.
- **Publicação e pacote:** levar estandes, posições e nós de chegada ao
  pacote da edição (F5.4/sincronização), sem integrar ainda a navegação do
  app.
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Ajuste: nó de chegada a revisar quando o estande muda de lugar — 2026-10-27

### O que foi implementado
Decisões confirmadas pelo autor antes do commit da associação aos nós de
chegada:

1. **Um nó de chegada por estande na V1.** Já era o comportamento
   implementado; não houve mudança.
2. **Ao mover um estande, o nó de chegada é preservado, mas sinalizado
   para revisão antes da publicação.**

Para a segunda decisão:
- **Coluna `stands.arrival_needs_review`**, incluída na migração
  `0009_no_de_chegada`, que ainda não tinha commit.
- **Quando a marca é ativada** (só se o estande já tem nó de chegada):
  - ao mover o estande para outro ponto;
  - ao tirar a posição;
  - ao trocar a planta, no cadastro ou pela importação.

  Gravar a mesma posição não ativa a marca.
- **Quando a marca é desfeita:**
  - ao escolher um nó;
  - na nova ação **"Manter este nó"**
    (`POST .../chegada/{estande}/confirmar`);
  - ao remover o nó.
- **Pendência de publicação:** "N estande(s) com nó de chegada a revisar:
  o estande mudou de lugar depois da escolha."
- **Editor:**
  - selo "Revisar chegada" na lista;
  - aviso no painel do estande, com o botão "Manter este nó";
  - contagem "N chegada(s) a revisar";
  - o filtro passou a se chamar "Chegada pendente" (sem nó ou a revisar).
- **Duplicação:** copia a marca.

### Decisões técnicas e por quê
- **Preservar e sinalizar, em vez de apagar ou trocar.** A escolha do nó é
  uma decisão do administrador e não deve ser desfeita por omissão. Também
  não pode seguir para a publicação sem ser conferida depois de o estande
  mudar de lugar.
- **A marca só existe se há nó de chegada,** e só muda quando a posição
  muda de fato.
- **A migração 0009 foi editada, e não criada uma 0010,** porque a etapa
  ainda não tinha commit. O PostgreSQL de desenvolvimento estava vazio:
  - a coluna da versão antiga da 0009 foi removida à mão;
  - o banco foi marcado em 0008;
  - a 0009 nova foi aplicada.

  A reversão automática não servia: a nova `downgrade` remove uma coluna
  que a versão antiga não criou, e o PostgreSQL desfez a tentativa inteira
  sem alterar nada.

### Como testar
Os mesmos comandos da entrada anterior (`pytest` em SQLite e PostgreSQL) e
os roteiros Playwright no Chrome.

### Resultados dos testes
- **`pytest`: 216/216 no SQLite e 216/216 no PostgreSQL 17.11.**
- **6 testes novos:**
  - mover preserva o nó e pede revisão (e "Manter este nó" encerra);
  - escolher outro nó encerra a revisão;
  - a mesma posição, ou um estande sem nó, não pede revisão;
  - tirar a posição ou trocar a planta pede revisão;
  - remover o nó encerra a revisão, e confirmar sem nó é recusado;
  - a duplicação copia a marca.
- **Interface no Chrome:**
  - **nó de chegada 25/25** (4 verificações novas: mover pelo mapa
    mantém o nó e pede revisão, selo e contagem, pendência na edição, e
    "Manter este nó" encerra);
  - **posições 22/22;**
  - **alinhamento 24/24.**
- **Banco de desenvolvimento:** `0009_no_de_chegada`, com
  `arrival_node_id` e `arrival_needs_review`.

### Problemas encontrados e como foram resolvidos
- **A reversão da 0009 editada falhou no PostgreSQL de desenvolvimento**
  (coluna inexistente). Foi resolvida como descrito acima, sem perda de
  dados: o banco estava vazio.

### Pendências / próximos passos
- **Avaliação visual do painel pelo autor**, com os dados reais da ABCasa.

## [F5.4] Painel: nova interface (menu lateral e visão geral da edição) — 2026-10-27

### O que foi implementado
Depois da avaliação visual do autor ("a tela está feia, não dá para ver as
funcionalidades"), foi feito um protótipo estático da página da edição. O
autor aprovou o protótipo, e a interface do painel foi refeita nessa
direção. A rodada foi só de interface: regras e dados não mudaram.

- **Menu lateral fixo** (`app/navigation.py`, `templates/base.html`) em
  todas as páginas logadas:
  - a edição em contexto (nome, revisão, estado);
  - Visão geral; Plantas, Grafo e Alinhamento; Estandes, Expositores e
    Posições e chegadas; Publicação e Duplicar edição;
  - contagens, o item atual destacado e um ponto onde há pendência;
  - no celular, o menu vira uma faixa no topo.
- **Visão geral da edição** (`app/overview.py`,
  `templates/edition_detail.html`), calculada dos dados reais da revisão:
  - anel de prontidão (média do progresso das 5 etapas) e cartão "Próximo
    passo";
  - miniatura do mapa: a planta, o grafo levado à imagem pelo alinhamento
    e os estandes coloridos pela situação;
  - quatro indicadores com barra: estandes no mapa, destinos com chegada,
    expositores com estande, alinhamento;
  - roteiro em 6 etapas (feita, em andamento, a fazer);
  - pendências com o botão "Resolver";
  - configurações da edição (nome, estado, revisões), como antes.
- **Pendências com endereço** (`app/issues.py`):
  - `publication_issues` (editions) e `navigation_blockers` (arrival)
    devolvem o texto (o mesmo de antes) e o endereço da tela que resolve a
    pendência;
  - `publication_blockers` continua devolvendo os textos, mais o bloqueio
    geral (`GENERAL_BLOCKER`).
- **Editor de posições:** aceita `?mostrar=sem` ou `?mostrar=chegada`, e
  os links "Resolver" abrem o editor já filtrado.
- **Outras telas:**
  - **lista de edições:** em cartões, com orientação quando está vazia;
  - **login:** centralizado, com a marca;
  - **CSS** (`static/admin.css`): componentes redesenhados (cartões,
    botões, campos com foco visível, tabelas, selos, área de envio de
    arquivo) e tabelas largas que rolam por dentro no celular.

### Decisões técnicas e por quê
- **Protótipo antes do código:** o visual foi aprovado num HTML estático,
  fora do repositório, antes de qualquer mudança no painel.
- **Os números da visão geral vêm das mesmas regras das pendências,** e os
  textos das pendências não mudaram (os testes anteriores continuam
  válidos). Só ganharam o endereço da tela que as resolve.
- **A prontidão é a média do progresso das 5 etapas de dados.** A
  publicação não entra porque ainda não existe no painel. A tela diz isso
  explicitamente e mantém o bloqueio geral.
- **Sem bibliotecas novas nem CDN:** ícones SVG próprios
  (`templates/_icons.html`) e CSS puro. O painel continua funcionando
  offline.
- **A miniatura usa o alinhamento existente:** o grafo é transformado só
  para o desenho, sem alterar a cópia nem os arquivos do app.

### Como testar
Dentro de `backend/`, `.venv\Scripts\python -m pytest` (SQLite), e com
`EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
(PostgreSQL). Testes de interface com os roteiros Playwright no Chrome.

### Resultados dos testes
- **`pytest`: 224/224 no SQLite e 224/224 no PostgreSQL 17.11.**
- **8 testes novos em `test_interface.py`:**
  - login sem menu;
  - lista em cartões com o menu;
  - menu da revisão com contagens e o item ativo certo (inclusive no
    editor);
  - visão geral vazia orientando o primeiro passo;
  - visão geral com dados, pendências com link e a miniatura;
  - `publication_blockers` mantém os textos;
  - filtro pelo endereço;
  - CSRF em todos os formulários.
- **Interface no Chrome, de novo:** posições 22/22, alinhamento 24/24 e
  chegada 25/25.
- **Demonstração com dados reais da ABCasa:** num banco temporário, com
  planta, grafo e 372 expositores reais, mais 12 estandes de teste.
  - Foram capturadas 14 telas, e nenhuma teve erro no navegador.
  - Todas as páginas ficaram sem rolagem lateral no celular (390 px).
  - O "Resolver" de "sem nó de chegada" abriu o editor filtrado
    exatamente nos estandes pendentes.
- **Arquivos originais** (`assets/base_espacial/*.csv` e a planta local):
  SHA-256 idênticos antes e depois.
- **App Flutter:** nenhum arquivo alterado.

### Problemas encontrados e como foram resolvidos
- **Um teste procurava "cópia do grafo" na página da edição para concluir
  que não havia pendência,** mas a expressão agora aparece legitimamente
  no roteiro. O teste passou a conferir as mensagens de pendência exatas.
- **No roteiro de demonstração, o primeiro botão de formulário da página
  passou a ser o "Sair" do menu.** Os seletores foram restritos ao
  conteúdo principal (`main form`).
- **A lista de estandes rolava para o lado no celular** (179 px). As
  tabelas passaram a rolar por dentro.

### Pendências / próximos passos
- **Avaliação visual do autor** no painel real (porta 8010).
- **Sem commit desta etapa:** aguarda autorização.

## [F5.4] Painel: validação das rotas de navegação antes da publicação — 2026-10-27

### O que foi implementado
Etapa sobre a nova interface do painel, que também segue sem commit:

- **Roteador da retaguarda** (`app/routing.py`): porta fiel, em Python, do
  critério do app, só para validação. O app não foi alterado. Origem de
  cada regra:
  - `transit_policy.dart`: POI, POI_WC e CONTROLE nunca são nó
    intermediário; só se expandem quando são a origem;
  - `min_weight_search.dart`: Dijkstra puro (`h = 0`), aresta por aresta
    (multigrafo), respeitando o `sentido`;
  - `multicriteria_router.dart`: `Dmin` global, rotas admissíveis até
    `Dmin × 1,02` (com a mesma folga numérica de 1e-9), fronteira de
    Pareto por estado (nó, última via nomeada), menos mudanças de via e,
    empatando, menor peso;
  - `via_progress.dart`: aresta sem via é conector.

  Também traz a conectividade (partes conexas, nós isolados) e o alcance a
  partir das entradas (nós CONTROLE).
- **A cópia do grafo passa a guardar `via` e `sentido`** das arestas
  (`[id, origem, destino, peso, tipo, via, sentido]`), validando o
  `sentido` com os mesmos valores aceitos pelo app (`bidirecional`,
  `a_b`/`origem_destino`, `b_a`/`destino_origem`). As cópias antigas, com
  5 campos, continuam legíveis, e a validação pede para reenviar.
- **Validação** (`app/route_validation.py`): lista de problemas, cada um
  marcado como **impede a publicação** ou **aviso**, com link para a tela
  que resolve.
  - **Impedem:**
    - cópia sem via e sentido;
    - POI ou banheiro inalcançável a partir de alguma entrada;
    - estande com expositores cujo nó de chegada é inalcançável a partir
      de alguma entrada;
    - nó isolado que é destino;
    - nó de chegada que não é de aproximação.
  - **Avisos:**
    - nós isolados;
    - partes desconectadas;
    - grafo sem entradas;
    - pontos de aproximação sem estande inalcançáveis;
    - nó de chegada a mais de 2% da diagonal da planta do estande;
    - arestas com peso zero.

  Os problemas que impedem entram nas pendências de publicação
  (`navigation_blockers`), e portanto na visão geral da edição e no menu.
- **Ferramenta visual** (`app/web_routes.py`, `revision_routes.html`,
  `static/routes.js`, item **Rotas** no menu lateral, com ponto de
  alerta):
  - a planta com o grafo levado pelo alinhamento;
  - a escolha da origem por busca, atalho das entradas ou clique no mapa;
  - a escolha do destino: estande (pelo nó de chegada), expositor, POI ou
    nó;
  - o cálculo no servidor (`GET .../rotas/calcular`, só consulta);
  - o traçado sobre a planta, com a geometria intermediária das arestas;
  - o custo relativo, `Dmin`, o limite de 2%, as mudanças de via, as vias
    e o caminho nó a nó.

### Decisões técnicas e por quê
- **Portar o critério do app, e não usar um Dijkstra simples:** o painel
  precisa mostrar a **mesma** rota que o visitante verá. A fidelidade foi
  provada com os oráculos de rota da base real que os testes do app já
  conferem:
  - PA0593 → MIMO STYLE = 764,0, com o caminho exato pela Rua 7;
  - PA0075 → MARÍLIA DE OLIVEIRA = 791,3;
  - PA0667 → PLASTSU = 485,3;
  - PA0023 → HWJ = 523,7;
  - o empate Rua 15 × Q → Rua 14 × R (272, decidido por 1 mudança de via:
    E0021, E2130, E2131).
- **O alcance por Dijkstra a partir de cada entrada basta para garantir
  rota:** se o destino é alcançável, a rota de peso `Dmin` é admissível
  pelo critério. Isso evita rodar a busca multicritério para cada par
  entrada × estande, e a validação da base real leva milissegundos.
- **Exigir alcance a partir de todas as entradas:** o visitante pode
  entrar por qualquer uma. Um destino que só é alcançado por algumas é
  rota quebrada para os demais.
- **Gravidade:** impede a publicação o que quebra a navegação de um
  destino. O que só merece conferência (partes isoladas sem destinos,
  distância suspeita do nó de chegada, peso zero) é aviso.
- **Só consulta:** a página e o cálculo não gravam nada e funcionam em
  revisões somente leitura. A única escrita relacionada, substituir a
  cópia do grafo, continua só em revisões editáveis.
- **Isolamento:** planta, estande e grafo da revisão do endereço; dados de
  outra edição dão 404.
- **O custo é sempre "custo relativo", nunca metro** (CLAUDE.md §7.1).
- **Diferenças conhecidas, documentadas:**
  - o painel usa o único nó de chegada do estande, enquanto o app
    considera todos os pontos de aproximação do expositor;
  - em empates exatos, a ordem da fila pode escolher outra rota
    equivalente pelo critério.
- **Nada no app mudou:** arquivos originais, checkpoints, A* e roteador do
  Flutter só foram lidos.

### Como testar
Dentro de `backend/`:
- `.venv\Scripts\python -m pytest` (SQLite);
- com `EXPOGO_ADMIN_TEST_DATABASE_URL` apontando para `expogo_admin_test`
  (PostgreSQL).

Interface com os roteiros Playwright no Chrome, contra o painel servido
com um SQLite temporário.

### Resultados dos testes
- **`pytest`: 249/249 no SQLite e 249/249 no PostgreSQL 17.11.**
- **25 testes novos em `test_routes.py`:**
  - **os 5 oráculos do app na base real;**
  - POI e controle não são passagem (mas servem de origem e destino);
  - sentido `a_b` respeitado;
  - tolerância de 2% com desempate por vias (dentro e fora do limite);
  - conector sem via;
  - casos sem rota explícitos;
  - a cópia guarda via e sentido, e recusa sentido desconhecido;
  - **base real da ABCasa sem problemas de rota** (1.100 nós, 2.112
    arestas, 1 parte conexa, 0 isolados, 3 entradas);
  - conectividade (isolado e partes);
  - destinos inalcançáveis impedem a publicação e aparecem na edição e no
    menu;
  - POI isolado;
  - grafo sem entradas;
  - cópia sem via e sentido (nova e antiga);
  - nó de chegada distante e peso zero como avisos;
  - dados do desenho;
  - rota até estande com traçado;
  - sem rota e erros;
  - o cálculo não altera a cópia;
  - revisão somente leitura consultável;
  - sem cópia do grafo;
  - isolamento entre edições.
- **Interface no Chrome:**
  - **rotas 17/17**, com os arquivos reais da ABCasa: validação sem
    impedimentos, oráculo PA0593 → PA0344 com custo 764,0 pela "Rua 7 →
    Avenida P", traçado começando exatamente na origem, 7 nós, entrada →
    estande pelo nó de chegada, destino por clique no mapa, sem pendência
    na edição, celular sem rolagem lateral e nenhum erro no navegador;
  - **regressão:** posições 22/22, alinhamento 24/24 e chegada 25/25.
- **Arquivos originais da ABCasa:** SHA-256 idênticos.
- **App Flutter:** nenhum arquivo alterado.

### Problemas encontrados e como foram resolvidos
- **No teste do navegador, o clique numa entrada (C|CTR003) selecionou um
  cruzamento colado a ela,** desenhado por cima, com a planta inteira na
  tela. As entradas passaram a ser desenhadas por último (ficam sempre
  clicáveis).
- **Ainda no roteiro do navegador, o nó estava abaixo da área visível da
  janela.** O roteiro passou a rolar a página até o nó, como faria o
  usuário.
- **Ordem de verificação no cálculo:** um estande de outra edição
  respondia 400 ("sem cópia do grafo") antes de checar o dono. O estande
  passou a ser validado primeiro (404, como no resto do painel).

### Pendências / próximos passos
- **Reenviar a cópia do grafo** onde ela foi gravada antes desta etapa,
  para trazer via e sentido. No banco de desenvolvimento não há nenhuma.
- **Vários nós de chegada por estande** (expositores com mais de uma
  frente), para igualar o app.
- **Sem commit:** esta etapa e a da nova interface aguardam autorização.

## [F5.5 — Parte 1] Relatórios em "Minha feira": indicadores e Excel completo — 2026-10-28

### O que foi implementado
Primeira parte dos Relatórios para o comprador da ABCasa 2026: um novo
cartão em "Minha feira", a tela Relatórios com dois indicadores e a
exportação de um Excel completo com três abas, compartilhado pelo menu
nativo do Android. O PDF não faz parte desta entrega.

- **Domínio** (`lib/domain/reports/fair_report.dart`, Dart puro):
  - `FairReportSnapshot`, a foto imutável dos dados;
  - `VisitCompletion` e `BudgetUsage`, os indicadores;
  - `dailyTotalsOf` e `groupTotalsOf`, os totais por dia e por
    agrupamento;
  - `formatPercentBr` e os rótulos de ausência ("Não registrado",
    "Não definido", "Sem visitas planejadas", "Orçamento não definido");
  - `FairReport.of`, que calcula tudo uma vez. A tela e o Excel leem os
    mesmos valores, e o PDF futuro também lerá.
- **Captura** (`lib/data/reports/fair_report_capture.dart`):
  - lê só os getters do `MinhaFeiraStore`, todos de uma vez antes de
    qualquer espera, e nunca chama um método que grava;
  - o catálogo de expositores só complementa região, referência próxima e
    a categoria que a visita não tiver gravado.
- **Excel** (`lib/data/reports/fair_report_xlsx.dart`): três abas, Resumo
  geral, Visitas realizadas e Gastos e orçamento, com:
  - cabeçalhos destacados e larguras de coluna;
  - moeda em reais, percentual, data e hora como valores reais do Excel;
  - totais por dia e por agrupamento ("Expositores por categoria" e
    "Outros por descrição");
  - mensagens claras quando não há registros.
- **Cabeçalho congelado e filtro** (`lib/data/reports/xlsx_sheet_views.dart`):
  ajuste pontual no XML das abas depois da geração. Detalhes em "Decisões
  técnicas".
- **Exportação** (`lib/data/reports/fair_report_export.dart`):
  - `exportFairReportExcel` faz a captura, o cálculo, a geração e o
    compartilhamento;
  - `PlatformReportFileSharer` grava em `<temporários do app>/relatorios/`
    e abre o compartilhamento (`share_plus`);
  - `ReportExportException` informa a etapa que falhou (gerar, salvar ou
    compartilhar).
- **Interface:**
  - `lib/features/minha_feira/relatorios_screen.dart`: a tela, com o bloco
    "Análise da sua feira" e o cartão "Relatório completo em Excel";
  - `minha_feira_screen.dart`: novo `_EntryCard` "Relatórios" logo abaixo
    de "Meus gastos". Só acréscimos, nenhuma linha removida.
- **Dependências:** `excel` ^4.0.6, `archive` ^3.6.1, `xml` ^6.6.1,
  `path_provider` ^2.1.6 e `share_plus` ^13.3.1. Os registradores de
  plugins de Linux, macOS e Windows foram regenerados pelo `pub add`.

### Decisões técnicas e por quê
- **Biblioteca de XLSX.** O pacote `excel` 4.0.6 foi avaliado no
  código-fonte, antes de entrar no `pubspec`.
  - Atende: várias abas, estilos, números, formatos personalizados (moeda
    e percentual), datas e horas.
  - Não atende: filtro automático e cabeçalho congelado. Não há API para
    nenhum dos dois.
  - Solução adotada: em vez de escrever um gerador próprio, um ajuste
    pontual (cerca de 200 linhas com comentários) insere `<pane>`,
    `<autoFilter>` e o nome oculto `_xlnm._FilterDatabase`.
  - O ajuste localiza cada aba pelo nome, segue a ordem de elementos
    exigida pelo formato e não toca em células nem estilos.
  - `archive` e `xml` já vinham com o `excel`; foram declarados porque o
    ajuste os usa diretamente.
- **Fórmulas.**
  - O relatório nunca grava fórmula: todo texto vai como texto, inclusive
    descrições digitadas pelo comprador como `=HYPERLINK(...)`.
  - Os totais são calculados no Dart, em centavos inteiros, e gravados
    como valores.
  - Assim, um texto perigoso nunca é executado, e o Excel mostra os mesmos
    números que a tela e os testes.
- **Centavos inteiros.** Todas as somas são feitas em `int` (centavos). O
  valor em reais só é criado na escrita (`centavos / 100`).
- **Conclusão das visitas.**
  - O total planejado é realizadas mais pendentes. O contador "Planejados"
    de Minha feira mostra só as pendentes, e os rótulos dos relatórios
    deixam isso claro.
  - Sem nenhuma visita, aparece "Sem visitas planejadas", nunca 0%.
- **Orçamento.**
  - Sem orçamento: "Orçamento não definido", sem percentual.
  - Com orçamento e sem gastos: 0%.
  - Acima do orçamento: o percentual passa de 100%, e o saldo vira "Valor
    ultrapassado", sempre positivo e com o rótulo dizendo o que é.
  - A cor da barra reaproveita `budgetLevel` e `budgetLevelColor` de "Meus
    gastos".
  - Não há alerta nem pop-up novo.
- **Agrupamento dos gastos.**
  - Gastos em expositores são agrupados pela categoria do expositor no
    catálogo, ou "Sem categoria no catálogo".
  - Gastos "Outro" são agrupados pela descrição digitada, sem diferenciar
    maiúsculas e minúsculas nem espaços extras. Acentos não são igualados,
    para não reinterpretar o que o comprador escreveu.
  - Os rótulos e uma nota na planilha deixam claro que "Outros por
    descrição" não é categoria oficial.
  - Nenhuma categoria foi gravada no banco.
- **Nada inventado.**
  - Data e horário da visita aparecem como "Não registrado": a tabela
    `visitas` não guarda esses dados.
  - Em vez de número de estande, que o app não tem, a planilha mostra a
    localização real do catálogo: região e referência próxima.
  - Gastos mostram "data e horário do registro", não da compra.
- **Banco do visitante intocado.** Como decidido na auditoria, nada de
  `visitado_em`, `ALTER TABLE` ou mudança no classificador: isso conflitaria
  com o esquema v0 exato esperado pela migração F5.3.2. A data da visita
  fica para o contrato do banco v1.
- **Compartilhamento.**
  - A pasta temporária é própria (`relatorios/`) e limpa a cada
    exportação, para não acumular arquivos.
  - Não é preciso permissão de armazenamento nem internet.
  - Fechar o compartilhamento sem escolher um destino não mostra mensagem.
  - A mensagem "Excel gerado" só aparece depois de o arquivo existir.
  - Um segundo toque durante a geração é ignorado.
- **Ponto único para a feira:** `kReportFairName = 'ABCasa 2026'`.
  Quando as edições do ADR-F53-001 existirem, virá do manifesto.

### Como testar
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test` (suíte completa) e `flutter analyze`
- `flutter build apk --debug`
- No aparelho: Minha feira → Relatórios → "Exportar Excel completo" →
  escolher um aplicativo (Drive, e-mail, Arquivos) → abrir o `.xlsx` no
  Excel.

### Resultados dos testes
- **43 testes novos, todos passando:**
  - cálculos (15): sem visitas, todas concluídas, 10 de 15 = 66,7%, sem
    orçamento, orçamento sem gastos (0%), 42%, ultrapassado (112,5% e
    saldo negativo), limite exato, 0,10 + 0,20 = 0,30, totais por dia e
    por agrupamento, imutabilidade;
  - captura sobre um SQLite real (5): favoritos sem POIs, localização
    presente e ausente, catálogo indisponível, sem registros, e **hash do
    arquivo do banco idêntico antes e depois da captura**;
  - Excel (11): o arquivo é aberto e o XML conferido célula a célula;
  - exportação de ponta a ponta (2): o banco continua byte a byte igual,
    o store não é notificado, e a falha chega com a etapa certa;
  - interface (10): posição do cartão, navegação, indicadores com dados,
    estados vazios, 0%, ultrapassado sem diálogo, carregamento com um
    toque só, compartilhamento fechado, falhas ao salvar e ao
    compartilhar.
- **No Excel (11):**
  - três abas na ordem e nenhuma fórmula;
  - `=HYPERLINK` e `+SOMA` como texto;
  - valores e totais exatos;
  - formatos de moeda, percentual e data;
  - cabeçalho congelado (3 linhas no Resumo, 4 nas demais) e filtros
    `A4:F6` e `A4:G8`, com os nomes ocultos;
  - arquivo sem registros válido;
  - reabertura pelo próprio pacote `excel`.
- **Validação prática no Microsoft Excel instalado na máquina,** por
  automação, invisível e somente leitura. As duas amostras, com e sem
  dados, abriram sem erro, e o Excel mostrou:
  - "R$ 80,10", "28/10/2026", "09:30", "66,7%" e "115,4%";
  - cabeçalho congelado e filtro reconhecidos (`AutoFilterMode`), e
    `HasFormula = False` em todas as abas.
- **Regressão:**
  - `flutter test`: **1.350 passaram**, 1 pulado já existente
    (`user_database_backup_test`, sem permissão para criar link simbólico
    no Windows);
  - `flutter analyze`: sem problemas;
  - os 37 testes anteriores de Minha feira passam sem alteração.
- **Build:** `flutter build apk --debug` concluído. O aviso de Kotlin (KGP)
  é de `flutter_tts` e `pedometer`, plugins já existentes.
- **Áreas intocadas:** sem diferenças em `lib/data/user`, roteamento,
  grafo, instruções, navegação, sensores, mapa, `lib/app`, `assets`,
  `android` e nas telas de Favoritos, Minhas visitas e Meus gastos.

### Problemas encontrados e como foram resolvidos
- **Filtro e cabeçalho congelado sem suporte no `excel` 4.0.6:** resolvido
  com o ajuste pontual descrito acima.
- **Formato de hora:** um formato personalizado `hh:mm` é tratado pelo
  pacote como data e hora, o que não combina com `TimeCellValue`. Foi
  usado o formato padrão de hora do Excel (`h:mm`, id 20).
- **Datas gravadas como `46323.0`:** é só a forma como o pacote escreve o
  número. Os testes passaram a comparar números, não texto.
- **Automação do Excel:** a chamada `Workbooks.Open` com todos os
  parâmetros falhou. Com a chamada simples (caminho e somente leitura), os
  dois arquivos abriram normalmente.
- **Build Android:** o Gradle instalou sozinho o CMake 3.22.1 no Android
  SDK na primeira compilação com os novos plugins.

### Pendências / próximos passos
- **Teste em aparelho Android real:** nenhum aparelho estava conectado.
  Falta validar o menu de compartilhamento e a abertura do arquivo no
  celular.
- **Data e horário da visita:** dependem do contrato do banco do visitante
  v1 (F5.3.2). Sem eles, ficam "Não registrado".
- **Parte 2 (PDF):** não iniciada, como pedido.
- **Sem commit:** a etapa aguarda autorização.

## [F5.5 — Parte 1] Correção: isolamento dos arquivos temporários da exportação — 2026-10-28

### O que foi implementado
Correção de concorrência apontada pela auditoria independente (Codex)
antes do commit da Parte 1.

- **Causa raiz, confirmada no código:**
  - `PlatformReportFileSharer.share` apagava recursivamente a pasta comum
    `<temporários>/relatorios` a cada exportação
    (`fair_report_export.dart`, linha 111 da versão anterior);
  - a trava `_exporting` era da instância da tela
    (`relatorios_screen.dart`, linha 300);
  - quem saísse da tela durante a exportação e voltasse ganhava uma tela
    nova, com a trava solta. Uma segunda exportação podia então apagar o
    arquivo da primeira, ou gravar outro com o mesmo nome no mesmo minuto.
  - A corrida foi identificada por análise estática; não foi reproduzida
    no aparelho.
- **Também confirmado no código do `share_plus` 13.3.1 (Android):**
  - antes de abrir o menu, o plugin copia o arquivo para a pasta de cache
    dele (`Share.kt`, `copyToShareCacheFolder`);
  - cada novo compartilhamento apaga essa pasta (`clearShareCacheFolder`);
  - um segundo `share` com o primeiro pendente encerra o primeiro como
    "unavailable" (`ShareSuccessManager.setCallback`).
  - Ou seja, o próprio plugin não suporta dois compartilhamentos ao mesmo
    tempo.
- **Correção em `lib/data/reports/fair_report_export.dart`:**
  - **pasta exclusiva por exportação**, criada com `Directory.createTemp`
    (`relatorios/exportacao_XXXX/`). O arquivo mantém o nome público, então
    duas exportações no mesmo minuto têm o mesmo nome, mas nunca o mesmo
    caminho;
  - **nenhuma exportação apaga a pasta comum nem a de outra.** Cada uma
    apaga só a própria pasta: quando o compartilhamento retorna (qualquer
    resultado), quando ele falha, ou logo depois de uma falha de gravação;
  - **sobras** de exportações interrompidas (app encerrado no meio) são
    apagadas na exportação seguinte, só depois de 24 h sem modificação.
    Isso inclui arquivos soltos da versão anterior. A limpeza nunca impede
    a exportação;
  - **`ReportExportGate`**, uma trava única no app inteiro (não por tela):
    `tryRun` liga a trava antes de qualquer espera e a solta no fim, com
    sucesso ou erro (inclusive erro síncrono). Também avisa a tela quando
    muda;
  - `PlatformReportFileSharer` recebe a pasta temporária, a função de
    compartilhar, o relógio e o prazo das sobras por parâmetro. Os valores
    padrão são os reais: `getTemporaryDirectory`, `SharePlus` e 24 h.
- **Correção em `lib/features/minha_feira/relatorios_screen.dart`:**
  - o cartão do Excel passou a `StatelessWidget`, sem `setState`;
  - o botão segue a trava global por `ListenableBuilder`;
  - o `context` só é usado antes da espera. Depois dela, só o
    `ScaffoldMessenger` do app, e apenas se ainda estiver montado;
  - `RelatoriosScreen` ganhou o parâmetro opcional `exportGate`, usado
    pelos testes. Sem ele, a tela usa a trava global.

### Decisões técnicas e por quê
- **Pasta exclusiva, não só nome exclusivo:** mantém o nome público
  legível para quem recebe o arquivo e deixa a limpeza de cada exportação
  restrita à própria pasta. `createTemp` cria o nome único de forma
  atômica, sem relógio nem contador.
- **Trava global, além do isolamento:** o isolamento protege os arquivos;
  a trava evita dois menus de compartilhamento ao mesmo tempo, que o
  `share_plus` não suporta (ver acima). Com as duas, a segurança não
  depende de nenhuma tela estar viva.
- **Quando apagar:**
  - Depois do retorno do compartilhamento. No Android o destino lê a cópia
    do plugin, não o nosso arquivo.
  - As sobras esperam 24 h, muito mais do que dura qualquer exportação, e
    por isso nunca alcançam uma exportação em andamento.
  - Nenhum arquivo é apagado enquanto o compartilhamento pode estar
    lendo.
- **Saída da tela durante a exportação:**
  - a exportação continua até o fim, sem cancelamento, porque a geração
    leva milissegundos e cancelar no meio criaria estados parciais;
  - a tela que saiu não recebe nenhuma atualização;
  - uma tela nova mostra "Gerando Excel…" e não inicia outra exportação;
  - a mensagem final vai para o `ScaffoldMessenger` do app, o mesmo padrão
    de `saveWithFeedback`.
- **Sem dependências novas.**
- **Fora do escopo desta correção:** cálculos, conteúdo das abas,
  captura, banco do visitante, migração F5.3.2, navegação, mapa, sensores
  e as telas de Favoritos, Visitas e Gastos.

### Como testar
- `flutter test test/data/reports/report_file_sharer_test.dart`
- `flutter test test/features/minha_feira/relatorios_screen_test.dart`
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze` e `flutter build apk --debug`

### Resultados dos testes
- **Novos em `report_file_sharer_test.dart` (8),** com sistema de arquivos
  real e um compartilhamento falso que só termina quando o teste manda (sem
  temporizadores):
  - duas exportações em sequência, cada uma com o próprio conteúdo;
  - **duas pendentes ao mesmo tempo com o mesmo nome público:** caminhos
    distintos, cada arquivo com o próprio conteúdo, e terminar uma (B,
    cancelada) não apaga o arquivo da outra (A continua legível com o
    conteúdo de A);
  - falha de compartilhamento: etapa "share", a própria pasta apagada e a
    pasta pendente da outra intacta;
  - falha de gravação: etapa "save", nada compartilhado, pasta apagada;
  - pasta temporária inutilizável: etapa "save";
  - limpeza de sobras: as antigas são apagadas, a recente "em uso" não;
  - `ReportExportGate`: recusa a segunda no mesmo quadro, solta a trava
    depois de erro assíncrono e de erro síncrono.
- **Novos em `relatorios_screen_test.dart` (3):**
  - dois acionamentos do mesmo callback antes de qualquer reconstrução
    resultam em uma exportação só;
  - **sair durante a exportação e voltar:** a tela nova mostra "Gerando
    Excel…" com o botão desabilitado e um toque não inicia outra; quando a
    primeira termina, o botão volta, a mensagem aparece, nenhuma exceção é
    lançada e uma nova exportação fica possível;
  - sair durante uma exportação que falha: nenhum erro de widget
    descartado, trava liberada e mensagem de falha exibida.
- **Testes anteriores de Relatórios:** passam sem alteração nos cálculos e
  nas abas. Os testes de interface passaram a injetar uma trava própria,
  porque a trava global vazaria estado entre eles.
- **Relatórios e Minha feira:** 91/91.
- **Suíte completa:** **1.361 passaram**, 1 pulado já existente
  (`user_database_backup_test`, link simbólico no Windows).
- **`flutter analyze`:** sem problemas.
- **`flutter build apk --debug`:** concluído.
- **Banco do visitante:** nenhuma diferença em `lib/data/user`, e nenhuma
  referência a `ALTER TABLE`, `visitado_em` ou `user_version` no código de
  relatórios.

### Problemas encontrados e como foram resolvidos
- **Todos os testes novos estouraram 30 s,** inclusive os da trava, que
  nem usam arquivos. A causa estava no compartilhamento falso: o `close()`
  de um `StreamController` que nunca foi escutado não termina. Ele passou
  a cancelar o iterador e fechar sem esperar.
- **Na volta à tela, o toque final caiu sobre a SnackBar** que cobre a
  parte de baixo. O teste passou a conferir que o botão está habilitado e
  a chamar o callback diretamente.

### Pendências / próximos passos
- **No aparelho Android:** confirmar o menu de compartilhamento, a abertura
  do arquivo no destino (Drive, e-mail, Arquivos) e a saída e volta à tela
  durante a exportação. A cópia feita antes do compartilhamento foi confirmada no
  código do plugin, mas não observado no aparelho.
- **iOS** (secundário) não foi avaliado.
- **Sem commit:** aguarda nova revisão antes de encerrar a Parte 1.

### Esclarecimento após a segunda auditoria do Codex (aprovada com ressalvas) — 2026-10-28
Correção de redação da entrada acima, sem mudança de código. Ela foi
acrescentada no fim, como manda o log, em vez de reescrever o texto
anterior.

- **O que protege os arquivos ativos é a trava global, não o prazo de
  24 h.**
  - A limpeza de sobras roda dentro do próprio `share`, e toda exportação
    da tela passa pela `ReportExportGate`.
  - Como só há uma exportação por vez no app, nenhuma limpeza roda ao
    mesmo tempo que outra exportação: não há como uma limpeza alcançar uma
    pasta em uso.
- **O prazo de 24 h só identifica possíveis sobras,** pastas de
  exportações interrompidas (por exemplo, app encerrado no meio). Ele não
  prova que a pasta deixou de ser usada.
  - A frase "muito mais do que dura qualquer exportação, e por isso nunca
    alcançam uma exportação em andamento" deve ser lida assim.
  - O mesmo vale para o comentário equivalente em `PlatformReportFileSharer`.
- **Pendência mantida:** a validação do compartilhamento num Android
  físico continua pendente:
  - menu nativo;
  - arquivo recebido inteiro no destino;
  - a cópia feita pelo `share_plus` antes do compartilhamento;
  - sair e voltar à tela durante a exportação.
- **Revalidação antes do commit:** os resultados de `flutter test` e
  `flutter analyze` estão no relatório desta etapa e no commit.

## [F5.5] Reformulação do Excel dos Relatórios: painel com gráficos nativos — 2026-10-30

### O que foi implementado
Reformulação visual e funcional do Excel da F5.5 Parte 1 (commit
`066a727`), com a identidade do painel administrativo. A planilha
continua com três abas, só para a feira completa.

- **Domínio** (`lib/domain/reports/fair_report.dart`), só com acréscimos:
  - a foto dos dados guarda **todas** as visitas planejadas (realizadas e
    pendentes, com o status e na ordem de "Minhas visitas") e os favoritos
    com categoria;
  - novos cálculos:
    - visitas por categoria (realizadas, pendentes e % concluído);
    - favoritos por categoria e favoritos ainda não planejados;
    - gasto acumulado por dia e as 5 maiores despesas;
    - destaques: categoria mais visitada, categoria com mais pendentes (os
      empates aparecem juntos), dia de maior gasto, média por dia com
      gasto registrado (arredondada ao centavo) e maior despesa.
  - A regra de agrupamento dos gastos, os centavos inteiros e a conclusão
    das visitas não mudaram.
- **Captura** (`fair_report_capture.dart`): junta pendentes e realizadas
  pela ordem gravada. Continua só lendo os getters do store.
- **Paleta e estilos** (`xlsx_style.dart`, novo): cores reais do painel
  (`admin.css`, `:root`):
  - faixa de título azul-marinho `#0B2545`;
  - cabeçalhos claros `#F8FAFD`, como as listas do painel;
  - indicadores em azul `#1A66F0` sobre `#E8EFFE`;
  - status "Visitado" em verde (`#16A36B`/`#E3F6EE`) e "Pendente" em âmbar
    (`#C27803`/`#FFF4DC`);
  - valor ultrapassado em vermelho `#D1342F`;
  - bordas `#E4E9F2`.
- **As três abas** (`fair_report_xlsx.dart`, reescrito):
  - **Resumo geral:**
    - 8 cartões de indicador: favoritos, planejadas, realizadas,
      pendentes, conclusão, total gasto, orçamento, saldo ou valor
      ultrapassado;
    - 4 gráficos;
    - destaques e favoritos por categoria.
  - **Visitas:**
    - indicadores no topo;
    - **uma tabela nativa única** (Ordem, Expositor, Categoria, Status,
      Região, Referência próxima), sem colunas de data e hora;
    - totais por status e por categoria;
    - 2 gráficos.
  - **Gastos e orçamento:**
    - indicadores no topo;
    - tabela nativa das despesas;
    - totais por dia (com o acumulado e o % do orçamento **da feira**),
      totais por agrupamento (com o % do total) e as maiores despesas;
    - 3 gráficos.
- **Gráficos nativos** (`xlsx_charts.dart`, novo): o pacote `excel` não
  gera gráficos, então o XML DrawingML é montado diretamente. Nove
  gráficos, cada série apontando para as células da sua tabela e com uma
  cópia dos valores:
  - roscas de realizadas × pendentes, no Resumo e em Visitas;
  - barras horizontais de categorias mais visitadas;
  - colunas empilhadas de visitas por categoria;
  - colunas de gastos por dia, no Resumo e em Gastos;
  - linhas de gasto acumulado × orçamento da feira, com o orçamento como
    linha tracejada fixa;
  - barras horizontais de gastos por agrupamento, no Resumo e em Gastos.
- **Montagem do pacote** (`xlsx_sheet_views.dart`, ampliado):
  - linhas de grade desligadas;
  - impressão em paisagem ajustada à largura;
  - cor da guia;
  - **tabelas nativas** com o estilo "ExpoGo Tabela", registrado em
    `styles.xml`;
  - desenhos e gráficos com as relações e os tipos de conteúdo;
  - remoção de desenhos órfãos;
  - **verificação de integridade** do pacote final (`verifyXlsxPackage`).
- **Tela:** o cartão do Excel passou a listar "Resumo geral • Visitas •
  Gastos e orçamento". O resto da tela não mudou.

### Decisões técnicas e por quê
- **Gráficos escritos no XML, sem pacote novo.**
  - O `excel` 4.0.6 não tem gráficos, tabelas nativas, formatação
    condicional nem configuração de impressão (conferido no código-fonte).
  - O Syncfusion foi descartado pela licença, e imagens PNG por não serem
    gráficos editáveis.
  - Só tipos simples: colunas, barras, colunas empilhadas, rosca e linhas.
  - `plotVisOnly = 0`: filtrar uma tabela não esconde dados dos gráficos.
  - Gráficos "absolutos": não se movem quando o filtro esconde linhas.
- **Correspondência gráfico × tabela:** os dados de cada gráfico vêm de
  tabelas de totais **visíveis**, abaixo da tabela principal, fora do
  filtro. O orçamento, valor único da feira, entra como série literal. Nada
  de abas ocultas.
- **Tabela única em Visitas:** o Excel permite um filtro por aba. Uma
  tabela com coluna de status filtra e ordena tudo, e a data da visita
  poderá entrar depois como mais uma coluna, sem reestruturar a aba.
- **Tabelas nativas, não filtro simples:** as linhas alternadas se mantêm
  ao ordenar. Nenhuma mesclagem dentro das regiões com filtro.
- **Congelamento:** 5 linhas nas abas Visitas e Gastos (título,
  indicadores em uma faixa compacta, nota e cabeçalho). Nenhuma no Resumo,
  que é um painel. Os gráficos ficam abaixo da linha congelada, para não
  serem cortados por ela.
- **Legibilidade dos gráficos:**
  - nas contagens e nas barras horizontais de reais, o eixo de valores sai
    e o valor aparece em cada barra; antes, o eixo mostrava frações de
    visita e rótulos de reais amontoados;
  - o zero não ganha rótulo;
  - folga no eixo para o rótulo da maior barra caber fora dela: 25% nas
    colunas e 60% nas barras horizontais.
- **Falha nunca é silenciosa:** especificação de gráfico incoerente ou
  pacote inconsistente lança erro. A exportação então falha com a
  mensagem já existente, em vez de entregar um arquivo sem gráfico.
- **Sem dados, nada inventado:** o gráfico não é criado e um aviso fica no
  lugar dele; sem orçamento, não há linha de orçamento nem coluna de %.
- **Período:** só "Feira completa", como decidido. A análise por dia fica
  por conta da tabela de gastos com filtro, dos totais por dia e dos
  gráficos.

### Como testar
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze` e `flutter build apk --debug`
- Validação no Excel desktop: amostras geradas por um teste temporário,
  com dados fictícios de teste, e abertas pelo Excel via automação,
  invisível e somente leitura. O script detecta reparos pelos registros
  `error*.xml` que o Excel grava na pasta temporária.

### Resultados dos testes
- **Domínio (23):** os 15 anteriores, adaptados, e 8 novos:
  - visitas por categoria ordenadas, com "Sem categoria" para vazias;
  - líderes com empate;
  - favoritos por categoria e não planejados;
  - acumulado;
  - dia de pico (no empate, o primeiro);
  - média arredondada (incluindo o meio centavo);
  - maiores despesas (limite de 5; no empate, a mais antiga);
  - imutabilidade.
- **Captura (6):** +1 teste, com pendentes e realizadas na ordem gravada
  depois de "voltar a planejado" e favoritos com a categoria do catálogo.
- **Excel (17, reescritos):**
  - três abas; pacote íntegro; nenhuma declaração duplicada;
  - nenhuma fórmula; `=HYPERLINK` e `+SOMA` como texto;
  - congelamento, sem linhas de grade, paisagem e cor da guia;
  - os 8 indicadores e os destaques;
  - tabela nativa de visitas com o status nas cores do painel;
  - totais por status, por categoria, por dia (com acumulado e % do
    orçamento) e por agrupamento;
  - nove gráficos dos tipos certos;
  - **cada série de cada gráfico com exatamente os valores das células que
    cita**;
  - a linha do orçamento constante;
  - sem registros (sem gráficos, tabelas nem desenhos; avisos no lugar);
  - dados parciais: só visitas, só gastos sem orçamento, só pendentes;
  - saldo × ultrapassado.
- **Gráficos e pacote (17, novos):**
  - letras de coluna, série de datas, referências com apóstrofo;
  - especificações incoerentes recusadas;
  - XML escapado e bem formado; folgas do eixo;
  - desenho fixo;
  - um desenho por aba; desenho vazio do modelo removido quando a aba não
    o usa, mantido quando usa, e substituído quando a aba ganha gráfico;
  - **`verifyXlsxPackage` barra:** tipo de conteúdo duplicado, relação
    para parte inexistente, desenho ligado a duas abas, `r:id` ausente e
    XML mal formado.
- **Exportação de ponta a ponta (2):** adaptada ao layout novo; o banco
  continua byte a byte igual.
- **Microsoft Excel desktop:** as cinco amostras (completa, vazia, só
  visitas, só gastos, só pendentes) abriram **sem nenhum registro de
  reparo**:
  - os 9 gráficos reconhecidos com os tipos certos (rosca, barras
    horizontais, colunas, colunas empilhadas, linhas com marcadores);
  - as séries com os valores das tabelas;
  - as tabelas com o estilo "ExpoGo Tabela";
  - congelamento, ausência de grade e paisagem conferidos;
  - nenhuma fórmula.
  - As abas foram capturadas em imagem e revisadas visualmente.
- **Regressão:** `flutter test` com **1.393 passando** (eram 1.361), mais o
  mesmo teste pulado de antes; `flutter analyze` sem problemas; APK de
  depuração compilado. Nenhuma diferença em `lib/data/user`, exportação,
  compartilhamento, trava, dependências, navegação, mapas, sensores e
  telas de Favoritos, Visitas e Gastos.

### Problemas encontrados e como foram resolvidos
- **O Excel recusou as primeiras amostras com gráficos,** sem abrir nem
  reparar. A causa foi isolada por eliminação:
  - sem as tabelas nativas, ainda falhava; sem os gráficos, abria;
  - uma referência gerada pelo `openpyxl` abriu normalmente;
  - duas causas encontradas:
    1. o modelo do pacote `excel` traz um desenho vazio
       (`xl/drawings/drawing1.xml`) já declarado em `[Content_Types].xml`.
       O desenho novo usou o mesmo nome e **duplicou a declaração**, e o
       Excel recusa o pacote;
    2. ao remover esse desenho órfão, a parte ficava marcada como
       "removida" mesmo depois de regravada, e **as três abas apontaram
       para o mesmo desenho**.
  - **Correções:** remoção dos desenhos órfãos; nomes livres para partes
    novas; declarações substituídas, nunca duplicadas; a marca de
    "removida" desfeita ao regravar.
  - A verificação de integridade passou a barrar os dois casos, com
    testes.
- **Alinhamento:** o pacote `excel` não grava o alinhamento à esquerda, que
  é o padrão, e números e textos saíam desalinhados nos cartões. Os
  valores passaram a ser alinhados à direita explicitamente.
- **Bordas em células mescladas:** a mesclagem do pacote descarta o estilo
  das células cobertas, e a borda aparecia só sob a primeira coluna. As
  áreas mescladas usam só o fundo alternado, sem borda.
- **Textos cortados** em células mescladas dos Destaques: textos mais
  curtos e quebra de linha no detalhe.
- **Gráficos ilegíveis na primeira versão** (eixo com frações de visita,
  rótulos de reais sobrepostos, "0" sobre colunas vazias): eixo escondido
  com o valor em cada barra, zero sem rótulo e folga no eixo.
- **Um teste temporário de amostras** foi copiado para `test/` só durante
  a geração e apagado em seguida (nada dele no repositório).

### Pendências / próximos passos
- **Avaliação do arquivo** pelo autor antes de encerrar a reformulação.
- **Excel no Android físico:** abrir o arquivo exportado no app (Excel ou
  Planilhas), conferir gráficos, tabelas e congelamento. Não validado.
- **Filtro "Dia específico":** adiado até o banco do visitante v1
  registrar a data da visita (F5.3.2).
- **Auditoria independente do Codex,** somente leitura.
- **Sem commit:** aguarda autorização.

## [F5.5] Refinamento final do Excel: um painel e dois relatórios — 2026-11-01

### O que foi implementado
Depois da avaliação do Excel no Android ("aparência agradou, mas com
excesso de informações repetidas"), as três abas foram reorganizadas em
dois tipos de apresentação. A exportação, o compartilhamento, a trava
global, o isolamento dos temporários, as regras de cálculo e as de
agrupamento ficaram como estavam.

- **Resumo geral: painel**, a única aba com gráficos.
  - **Quatro indicadores:**
    - visitas realizadas, com "de N planejadas";
    - conclusão das visitas;
    - total gasto, com o **orçamento da feira** como informação
      complementar;
    - saldo disponível ou valor ultrapassado, com o % do orçamento
      utilizado.
  - **Três gráficos:**
    - rosca de visitas realizadas × pendentes;
    - colunas de gastos por dia (data do registro);
    - barras horizontais, na largura toda, com a distribuição dos gastos
      por agrupamento.
  - **Quatro destaques:** categoria mais visitada, categoria com mais
    pendentes, dia de maior gasto registrado e favoritos ainda não
    planejados.
- **Visitas: "Relatório de visitas"**, só tabelas.
  - Cabeçalho: faixa azul-marinho e identificação "ExpoGo · ABCasa 2026
    · Feira completa · gerado em…".
  - Faixa compacta de indicadores: planejadas, realizadas, pendentes e
    conclusão.
  - Tabela nativa única (Ordem, Expositor, Categoria, Status, Região,
    Referência próxima). Status em cor suave, sem negrito.
  - Nota sobre a data da visita, que ainda não é registrada.
  - **Resumo por categoria com linha de total geral.**
- **Gastos e orçamento: "Relatório financeiro"**, só tabelas.
  - Mesmo cabeçalho.
  - Faixa compacta: orçamento da feira, total de despesas, saldo ou valor
    ultrapassado e % utilizado (este só com orçamento válido).
  - Tabela nativa das despesas: data do registro (data e hora numa
    célula), descrição, expositor, tipo de agrupamento, agrupamento e
    valor.
  - Resumo por dia: data, despesas, total registrado e total acumulado.
  - Resumo por agrupamento: tipo, agrupamento, despesas, valor total e %
    do total gasto.
  - **Total geral das despesas** destacado ao final.
- **Código:**
  - `fair_report_xlsx.dart` reescrito sobre os mesmos utilitários de
    escrita;
  - `xlsx_charts.dart` reduzido aos três tipos usados (colunas, barras e
    rosca), agora com faixas de célula **em linha**;
  - `xlsx_style.dart` com a faixa compacta dos relatórios.

### Decisões técnicas e por quê
- **Os três gráficos leem as tabelas de resumo das abas de relatório.**
  - A rosca lê o cabeçalho ("Realizadas" e "Pendentes") e a linha "Total
    geral" do Resumo por categoria, na aba Visitas. Para isso a faixa de
    células passou a aceitar linhas (`XlsxRange.row`), sem precisar de uma
    tabela auxiliar só para o gráfico.
  - Os gráficos de gastos leem o Resumo por dia e o Resumo por agrupamento.
- **Hora do registro:** a coluna separada saiu, porque é a hora do
  registro no aplicativo e não da compra, e pouco acrescentava. A
  informação foi **preservada** na própria coluna "Data do registro"
  (`dd/mm/aaaa hh:mm`), que continua filtrável por data.
- **Removidos por redundância:**
  - os cartões de favoritos, planejadas e pendentes (a conclusão e o
    "de N planejadas" já trazem isso);
  - o cartão de orçamento (agora complemento do total gasto);
  - 6 dos 9 gráficos: as roscas e colunas repetidas nas abas de
    relatório, as colunas empilhadas por categoria e o acumulado ×
    orçamento;
  - os destaques "média por dia" e "maior despesa";
  - a tabela "Favoritos por categoria";
  - as tabelas "Visitas por status" (o mesmo que o total geral por
    categoria) e "Maiores despesas";
  - a coluna "% do orçamento" do resumo por dia.
- **Sem código morto:**
  - saíram do domínio a média por dia, a maior despesa, as maiores
    despesas, os favoritos por categoria e a categoria dos favoritos;
  - saíram do gerador de gráficos as linhas, as colunas empilhadas e as
    séries literais;
  - saíram os estilos e as cores sem uso;
  - saiu a constante "Não registrado", sem uso desde a reformulação
    anterior.
- **Estilo de relatório:**
  - faixa de indicadores discreta, no fundo claro `#F8FAFD` e com o valor
    em azul-marinho, no lugar dos cartões;
  - valores financeiros alinhados à direita;
  - moeda, datas e percentuais no formato brasileiro.
- **Total geral:** o rótulo e a contagem ficam num texto só, com as
  colunas do meio vazias para ele transbordar; na primeira versão, o
  rótulo era cortado pela contagem.

### Como testar
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze` e `flutter build apk --debug`
- Validação no Excel desktop, por automação somente leitura com detecção
  de reparo, sobre amostras com dados fictícios de teste.

### Resultados dos testes
- **Domínio:** testes ajustados às remoções; continuam cobertos as
  categorias, os líderes com empate, os favoritos não planejados, o
  acumulado e o dia de pico.
- **Excel (20):**
  - três abas e pacote íntegro;
  - nenhuma fórmula; `=HYPERLINK` e `+SOMA` como texto;
  - congelamento, sem linhas de grade, paisagem e cor da guia;
  - os 4 cartões e os 4 destaques, sem os itens removidos;
  - **três gráficos, só no Resumo**, com **cada série igual às células
    que cita** (inclusive a faixa em linha da rosca);
  - faixa de indicadores e tabelas nativas de Visitas e Gastos;
  - resumo por categoria com total geral;
  - data e hora numa coluna;
  - resumos por dia e por agrupamento, e a soma dos agrupamentos igual ao
    total geral;
  - arquivo sem registros e dados parciais;
  - "% utilizado" ausente sem orçamento.
- **Gráficos e pacote (18):** faixas em coluna e em linha; rosca com uma
  cor por fatia e legenda; folgas do eixo; e todas as verificações de
  integridade (tipo de conteúdo duplicado, relação quebrada, desenho
  ligado a duas abas, `r:id` ausente, XML mal formado).
- **Relatórios e Minha feira:** 126/126.
- **Microsoft Excel desktop:** as cinco amostras (completa, vazia, só
  visitas, só gastos, só pendentes) abriram **sem nenhum registro de
  reparo**:
  - 3 gráficos no Resumo e nenhum nas outras abas;
  - tabelas com o estilo "ExpoGo Tabela";
  - abas revisadas visualmente por imagem.
- **Regressão:** `flutter test` com **1.396 passando**, mais o mesmo teste
  pulado de antes; `flutter analyze` sem problemas; APK de depuração
  compilado. Nenhuma diferença em banco, exportação, compartilhamento,
  dependências, navegação, mapas e sensores.

### Problemas encontrados e como foram resolvidos
- **Rótulo do total geral cortado** pela contagem na coluna vizinha:
  passaram a ser um texto só.
- **Teste de "desenho ligado a duas abas" sem efeito:** com os gráficos
  só no Resumo, a aba de gastos não tinha mais desenho para trocar. O
  teste passou a acrescentar à aba de gastos uma relação com o desenho do
  Resumo, que é o defeito real que a regra barra.

### Pendências / próximos passos
- **Avaliação do autor** no Android: abrir o Excel exportado no celular.
  A compatibilidade com o Android **não** foi comprovada aqui.
- **Auditoria independente do Codex,** somente leitura.
- **Filtro por dia:** continua adiado (depende da data da visita).
- **Sem commit:** aguarda autorização.

## [F5.5] Ajustes finais do Excel antes da auditoria — 2026-11-01

### O que foi implementado
Ajustes de apresentação pedidos após a avaliação visual e funcional do
arquivo exportado. Ficaram como estavam:
- a estrutura das três abas;
- os três gráficos;
- os cálculos e as regras de agrupamento;
- a exportação, o compartilhamento, a trava global e os temporários.

- **Cabeçalho único nas três abas:**
  - títulos "Resumo geral", "Relatório de visitas" e "Relatório
    financeiro";
  - abaixo, "ExpoGo · ABCasa 2026 · Dados registrados até DD/MM/AAAA às
    HH:MM", com o **mesmo instante** nas três: o da captura dos dados para
    a exportação (`generatedAt`).
  - Sem itálico e sem a frase técnica sobre a origem dos cálculos.
- **Resumo geral:** só o cabeçalho mudou. Os 4 indicadores, os 3 gráficos
  e os 4 destaques foram mantidos. O título do gráfico de colunas passou a
  "Gastos por data de registro".
- **Visitas:**
  - removida a observação sobre a data da visita;
  - a faixa de indicadores e o "Resumo por categoria" passaram para a
    coluna A, na mesma margem da tabela, com uma linha em branco entre os
    blocos;
  - tabela de 6 colunas e resumo com o total geral, sem mudança.
- **Gastos e orçamento:**
  - **a coluna "Tipo de agrupamento" saiu da tabela e do resumo.** A
    tabela ficou com Data do registro, Descrição, Expositor, Agrupamento e
    Valor. O resumo por agrupamento ficou com Agrupamento, Despesas, Valor
    total e % do total gasto, na coluna A;
  - "Resumo por dia (data do registro)" passou a "Gastos por data de
    registro";
  - removidas as duas observações técnicas (sob a tabela e sob o título
    do agrupamento);
  - faixa de indicadores na coluna A; total geral mantido ao final.
- **Domínio** (`fair_report.dart`):
  - `ExpenseGroupTotal.displayLabel`, o nome mostrado;
  - `FairReport.groupNameOf(gasto)`, o nome do grupo de cada despesa;
  - a chave lógica (origem, nome sem diferença de maiúsculas), agora em
    `_groupKeyOf`;
  - removida `expenseGroupKindLabel`, sem uso.
- **Estilos** (`xlsx_style.dart`): a linha de identificação sem itálico;
  o estilo `integer` (só usado pela Ordem) virou `order`, centralizado.

### Decisões técnicas e por quê
- **Homônimos de origens diferentes.** Um gasto em expositor de
  "Decoração" e um gasto "Outro" descrito como "decoração" já eram grupos
  separados pela chave (origem, nome). Sem a coluna de tipo, porém, os dois
  apareceriam com o mesmo nome. A solução:
  - a origem só aparece **quando há colisão**: "Decoração (em
    expositores)" e "decoração (outros gastos)";
  - sem colisão, o nome continua o original;
  - os valores nunca se misturam, e a soma dos grupos continua igual ao
    total.
- **Mesmo nome na tabela e no resumo.** A coluna Agrupamento da tabela
  passou a usar o nome do grupo, e não mais o texto de cada despesa. Assim,
  filtrar a tabela por um agrupamento mostra exatamente as despesas contadas
  naquela linha do resumo. Antes, " alimentação " e "Alimentação" somavam
  no mesmo grupo, mas apareciam escritos de jeitos diferentes na tabela.
- **Margem esquerda única sem mesclar células.** O nome da categoria (até
  21 caracteres no catálogo, "Incentivado Presentes") não cabia na coluna
  Ordem, de largura 10. Mesclar A:B não serviria: o pacote `excel` apaga as
  células cobertas e, com elas, as bordas. Por isso:
  - a coluna A passou a 22, com a Ordem centralizada;
  - na aba Gastos, a coluna A passou a 26, para caber a data e o nome do
    agrupamento;
  - "Total planejado" e "Pendentes" ficam em colunas com largura
    suficiente para o cabeçalho.
- **Gráficos.** Só as referências mudaram, acompanhando as colunas:
  - a rosca passou a ler B:C da linha "Total geral" da aba Visitas;
  - as barras passaram a ler A (nome) e C (valor) do resumo por
    agrupamento;
  - as colunas continuam em A e C do resumo por data;
  - a lógica de geração dos gráficos não foi alterada.
- **Filtros.**
  - Os indicadores e resumos são valores gravados da feira inteira no
    instante da exportação. Filtrar uma tabela só oculta linhas e não muda
    total nenhum, sem recálculo dinâmico.
  - O arquivo sai sem filtro aplicado: o `autoFilter` das tabelas não tem
    `filterColumn` nem `sortState`, e nenhuma linha está oculta.
  - Agora há teste cobrindo isso.
- **Destaques revisados:** nenhum repete os cartões. Os cartões mostram
  quantidades e valores; os destaques mostram categorias, dia de pico e
  favoritos ainda não planejados. Ficaram os quatro.

### Como testar
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze` e `flutter build apk --debug`
- Validação no Excel desktop, por automação somente leitura com detecção
  de reparo, sobre amostras com dados fictícios de teste: completa, vazia,
  só visitas, só gastos, só pendentes e homônimos.

### Resultados dos testes
- **Relatórios e Minha feira:** 131/131. Eram 126; os 5 testes novos:
  - domínio: agrupamentos homônimos de origens diferentes;
  - Excel: o mesmo cabeçalho e instante nas três abas;
  - Excel: nenhum texto técnico nem tipo de agrupamento visível;
  - Excel: tabelas sem filtro, sem ordenação e sem linha oculta;
  - Excel: homônimos separados no resumo, na tabela e no gráfico.
- **Testes ajustados à nova estrutura:**
  - faixas e resumos na coluna A;
  - tabela de gastos `A5:E10` com 5 colunas e nada à direita dela;
  - a soma das despesas, dos agrupamentos e dos percentuais (100%) bate
    com o total geral;
  - o acumulado por data termina no total;
  - as referências dos gráficos apontam para as novas colunas.
- **Microsoft Excel desktop,** por automação somente leitura:
  - seis amostras de dados fictícios (completa, vazia, só visitas, só
    gastos, só pendentes e homônimos) abriram **sem nenhum registro de
    reparo**;
  - a rosca lê `Visitas!$B$14:$C$14` e `$B$19:$C$19`;
  - as barras leem as colunas A e C do resumo por agrupamento;
  - as tabelas ficaram em `A5:F11` (visitas) e `A5:E11` (gastos), com o
    estilo "ExpoGo Tabela";
  - as abas foram revisadas por imagem, e os totais conferem (exemplo:
    R$ 1.225,40 no total geral, no acumulado e na soma dos
    agrupamentos).
- **Regressão:**
  - `flutter test`: **1.401 passando**, mais o mesmo teste pulado de
    antes;
  - `flutter analyze` sem problemas;
  - APK de depuração compilado.
  - Nenhuma alteração em banco, exportação, compartilhamento, trava,
    temporários, dependências, navegação, mapas ou sensores.

### Problemas encontrados e como foram resolvidos
- **A coluna Ordem era estreita para o nome da categoria** depois do
  alinhamento à margem. Mesclar células foi descartado, porque perderia as
  bordas. A coluna foi alargada e a Ordem centralizada.
- **Homônimos ficariam indistinguíveis** sem a coluna de tipo: a origem
  passou a ser acrescentada ao nome só quando há colisão.

### Pendências / próximos passos
- **Avaliação do autor** no Android, com os dados reais exportados pelo
  aplicativo.
- **Auditoria independente do Codex,** somente leitura.
- **Sem commit:** aguarda autorização.
- **Filtro por dia das visitas:** continua adiado, porque a data da
  visita ainda não é registrada.
- **PDF:** não iniciado.

## [F5.5] Correção da ressalva do Codex: nomes únicos dos agrupamentos — 2026-11-01

### O que foi implementado
A auditoria do Codex aprovou a F5.5 Parte 1 com uma ressalva de baixa
severidade: **grupos distintos podiam receber o mesmo nome visível**.

Exemplo:
- a categoria de expositor "Decoração" virava "Decoração (em
  expositores)";
- um gasto "Outro" descrito literalmente como "Decoração (em
  expositores)" ficava com exatamente esse nome.

As chaves internas eram diferentes, mas a tabela, o resumo e o gráfico
mostravam duas linhas iguais.

Correção, só em `lib/domain/reports/fair_report.dart`:
- **`_displayNames`** gera o nome mostrado de todos os grupos de uma vez e
  garante que sejam únicos, sem diferença de maiúsculas nem de espaços.
  Três regras, aplicadas até não haver repetição:
  1. o mesmo nome em origens diferentes ganha a origem nos dois grupos
     ("(em expositores)", "(outros gastos)");
  2. se um nome assim coincide com o de um grupo de outra origem, quem
     ainda não tem a origem a ganha;
  3. o que a origem não distingue (mesma origem, nomes que só diferem em
     espaços) ganha um número: " (2)", " (3)"...
- **`groupTotalsOf`** passou a percorrer os gastos em ordem cronológica
  (data do registro e, no empate, id). Assim, o rótulo base de cada grupo
  (a grafia do primeiro registro) não depende da ordem da lista recebida.

Nomes finais do exemplo do Codex:
- categoria de expositor "Decoração" → **Decoração (em expositores)**;
- gasto "Outro" "decoração" → **decoração (outros gastos)**;
- gasto "Outro" "Decoração (em expositores)" → **Decoração (em
  expositores) (outros gastos)**.

### Decisões técnicas e por quê
- **Uma fonte só.** O nome é calculado uma vez em `groupTotalsOf`
  (`displayLabel`) e usado pelas três estruturas: o resumo e o gráfico
  leem `displayLabel`, e a tabela lê `FairReport.groupNameOf`, que consulta
  o mesmo mapa. Nenhuma regra de nomenclatura paralela foi criada no
  gerador do Excel.
- **Não depende da ordem.** Os grupos são processados na ordem da origem
  e da chave, e o rótulo base vem do primeiro registro cronológico. A
  numeração, quando necessária, segue a mesma ordem.
- **Identificadores compreensíveis.** A origem, na linguagem do
  comprador, vem primeiro. Números só entram no caso raro de a origem não
  distinguir; ids internos nunca aparecem.
- **Preservado:**
  - chaves internas, regras de agrupamento e descrições digitadas;
  - valores, quantidades, totais e percentuais;
  - layout das abas, indicadores, os três gráficos, banco, exportação e
    compartilhamento.

### Como testar
- `flutter test test/domain/reports test/data/reports test/features/minha_feira`
- `flutter test` e `flutter analyze`
- Validação no Excel desktop, por automação somente leitura com detecção
  de reparo, sobre a amostra de homônimos (dados fictícios), que agora
  inclui o caso do Codex.

### Resultados dos testes
- **Relatórios e Minha feira:** 134/134. Eram 131; foram acrescentados 3
  testes de domínio, e o teste de homônimos do Excel foi ampliado.
- **Domínio:**
  - os três grupos do Codex, com variações de maiúsculas e espaços que
    caem nos mesmos grupos ("  DECORAÇÃO  ", " decoração   (EM
    expositores) "): nomes finais únicos, totais 8.900 + 1.800 + 900 =
    11.600 centavos, iguais ao total gasto;
  - cada despesa recebe o nome do seu grupo, e a descrição digitada fica
    intacta;
  - os mesmos nomes e totais com a lista em três outras ordens;
  - categorias da mesma origem que só diferem em espaços: "Mesa  Posta" e
    "Mesa Posta (2)".
- **Excel:** o caso do Codex aparece na tabela, no resumo e no gráfico,
  com nomes únicos. Conferidos:
  - a soma da tabela por nome é igual ao valor do resumo;
  - as categorias e os valores do gráfico, nas células e no cache, são
    iguais aos do resumo;
  - o total geral (R$ 107,00) está correto;
  - o pacote está íntegro.
- **Microsoft Excel desktop:** as amostras (homônimos com o caso do
  Codex, completa e vazia) abriram **sem nenhum registro de reparo**. A
  série das barras lê `$A$23:$A$29` e `$C$23:$C$29`, com os 7 nomes
  distintos.
- **Regressão:**
  - `flutter test`: **1.404 passando**, mais o mesmo teste pulado de
    antes;
  - `flutter analyze` sem problemas.
- **Limitação visual conhecida:** um nome longo é cortado na coluna
  Agrupamento da tabela e na coluna A do resumo. O texto completo continua
  na célula. O layout aprovado não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Unicidade só nos nomes originais:** a desambiguação comparava os
  nomes antes do sufixo, e o sufixo podia reproduzir um nome digitado. A
  verificação passou a ser feita sobre os nomes finais, repetida até não
  haver coincidência.
- **Origem inútil entre grupos da mesma origem:** acrescentá-la aos dois
  não os distinguiria. Nesse caso, o nome recebe um número.

### Pendências / próximos passos
- **Sem commit:** aguarda autorização.
- **PDF:** não iniciado.

## [F5.5] Abrir e Compartilhar o relatório Excel — 2026-11-01

### O que foi implementado
"Exportar Excel completo" deixou de abrir o compartilhamento direto. Agora
o app **gera o arquivo uma vez** e mostra um aviso, "Relatório gerado com
sucesso!", com três opções sobre o **mesmo arquivo**:
- **Abrir:** num aplicativo externo, como o Microsoft Excel;
- **Compartilhar:** o menu nativo do Android, como antes;
- **Fechar.**

Nada abre um visualizador dentro do ExpoGo.

- **`lib/data/reports/fair_report_export.dart`:**
  - `ReportFileSharer` virou **`ReportFileHandler`**, com quatro
    operações: `save`, `share`, `open` e `discard`;
  - `exportFairReportExcel` agora só gera e grava, e devolve um
    `SavedReportFile`;
  - **`ReportFileSession`** representa o arquivo gerado e as ações do
    visitante: uma por vez e mesmo arquivo; ao fechar, decide se apaga o
    arquivo ou o deixa para o app externo;
  - `PlatformReportFileHandler` substitui `PlatformReportFileSharer`;
  - novos: `ReportOpenStatus` (pedido entregue, sem app) e a etapa de
    falha `open`.
- **Android:**
  - canal `expogo/report_files` na `MainActivity`: `ACTION_VIEW` com o
    tipo XLSX e URI `content://` do novo `ReportFileProvider` (subclasse
    de `FileProvider`, não exportado, restrito a `cache/relatorios/` por
    `res/xml/report_file_paths.xml`), com `FLAG_GRANT_READ_URI_PERMISSION`;
  - devolve "requested" ou, quando não há app compatível
    (`ActivityNotFoundException`), "no_app".
- **Tela de Relatórios:**
  - o `_export` mostra o aviso `ReportReadyDialog` no navegador raiz do app
    e encerra a sessão ao fechar, por qualquer caminho;
  - estados no aviso: "Abrindo…" e "Compartilhando…", com os outros botões
    desabilitados e o voltar bloqueado durante a ação; mensagens de pedido
    enviado, sem app, falha ao abrir e falha ao compartilhar.

### Decisões técnicas e por quê
- **Canal nativo, sem pacote novo no pub.** Pacotes como `open_filex`
  resolveriam a abertura, mas trariam dependência, provider e permissões
  próprias. O canal tem cerca de 40 linhas de Kotlin, ao lado do canal de
  sensor que já existia.
  - O `FileProvider` vem do `androidx.core`, que **já ia no APK** pelo
    `share_plus` (`core-ktx:1.16.0`).
  - O app passou a declarar `androidx.core:core:1.16.0`, a mesma versão,
    só para compilar contra ela. Não entra biblioteca nova.
  - As permissões do APK foram comparadas com as da versão instalada e
    são **idênticas**. Nenhuma permissão de armazenamento foi acrescentada
    (as que aparecem já vinham de plugins anteriores).
- **Subclasse do provider.** O manifesto final já tem o provider do
  `share_plus`, que também é um `FileProvider`, e dois com a mesma classe
  colidiriam.
- **Sem `<queries>`.** `startActivity` não depende da visibilidade de
  pacotes do Android 11+. A ausência de app compatível é detectada pela
  exceção, em vez de uma consulta prévia.
- **"Pedido enviado", nunca "aberto".** O Android só confirma que entregou
  o pedido a um aplicativo. A mensagem é "Solicitação enviada para abrir o
  relatório."
- **Ciclo de vida do arquivo:**
  - Compartilhar não apaga o arquivo: o `share_plus` lê uma cópia na pasta
    dele, e o visitante ainda pode abrir depois.
  - Abrir entrega **o próprio arquivo** ao outro aplicativo, que pode
    continuar lendo depois de o visitante voltar ao ExpoGo.
  - Ao fechar o aviso, o arquivo é apagado na hora **se nenhum pedido de
    abertura foi feito**. Isso inclui os casos de "sem app" e de falha ao
    abrir. Se houve pedido, o arquivo fica.
  - As sobras, inclusive os arquivos abertos, são removidas pela limpeza
    que já existia na exportação seguinte, depois de 24 h. O Android
    também pode removê-las, porque ficam no cache do app.
- **Uma geração por vez.** A trava global continua cobrindo a geração. O
  aviso é modal sobre o app inteiro, então não há duas sessões ao mesmo
  tempo, nem dois compartilhamentos simultâneos, que o `share_plus` não
  suporta.
- **O aviso aparece mesmo se o visitante sair da tela durante a
  geração.** Ele vai para o navegador raiz, capturado antes da espera, e a
  tela pode já ter sido descartada sem erro.

### Como testar
- `flutter test test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze` e `flutter build apk --debug`
- No aparelho: Minha feira → Relatórios → "Exportar Excel completo" →
  "Abrir", "Compartilhar" e "Fechar".

### Resultados dos testes
- **Arquivos e sessão** (`report_file_handler_test.dart`, que substitui
  `report_file_sharer_test.dart`):
  - isolamento por pasta e gravação que permanece;
  - descarte só da própria pasta, nunca de uma que não seja de exportação;
  - falhas de gravação;
  - limpeza de sobras antigas, inclusive de arquivos abertos externamente;
  - compartilhar e abrir entregam o arquivo gravado, com o tipo XLSX, sem
    apagá-lo;
  - "sem app", falha e resposta inesperada ao abrir;
  - na sessão: mesmo arquivo nas duas ações; uma ação por vez; apagado ao
    fechar sem abrir, depois de compartilhar, sem app ou com falha;
    mantido depois de um pedido de abertura; fechar espera a ação em
    andamento.
- **Tela** (`relatorios_screen_test.dart`):
  - geração única e o aviso com as três ações;
  - Abrir e depois Compartilhar com o **mesmo** arquivo, sem nova geração
    e sem nunca dizer "aberto";
  - sem aplicativo compatível;
  - falha ao abrir e nova tentativa;
  - compartilhamento cancelado ou com falha;
  - Fechar sem nenhuma ação;
  - o voltar bloqueado durante uma ação;
  - dois toques em Abrir no mesmo quadro;
  - falhas de geração e de gravação;
  - acionamentos repetidos;
  - sair durante a geração e voltar (o aviso aparece no fim);
  - sair durante uma geração que falha.
- **Exportação de ponta a ponta:** o banco do visitante continua byte a
  byte igual, e o arquivo é gravado uma vez.
- **Contagem:** relatórios e tela de Relatórios, 90/90.
- **Regressão:**
  - `flutter test`: **1.423 passando**, mais o mesmo teste pulado de
    antes;
  - `flutter analyze` sem problemas.
- **Android:**
  - APK de depuração compilado; o manifesto final tem o
    `ReportFileProvider` não exportado, com autoridade
    `com.expogo.expogo.relatorios`, ao lado do provider do `share_plus`;
  - permissões e assinatura idênticas às da versão instalada;
  - instalado com `adb install -r` (`Success`), sem desinstalar nem
    limpar dados.
- **Ainda não validado:** a abertura real no aparelho. Depende da
  validação manual do autor.

### Problemas encontrados e como foram resolvidos
- **O arquivo era apagado logo depois do compartilhamento.** Isso não
  serve para "Abrir", porque o outro aplicativo lê o próprio arquivo. A
  exclusão passou a ser decidida ao fechar o aviso, conforme a abertura
  tenha sido pedida ou não.
- **O botão de voltar do Android durante uma ação** fecharia o aviso e
  descartaria o arquivo enquanto o menu ainda o usava. Durante a ação, o
  voltar fica bloqueado (`PopScope`), e o encerramento da sessão também
  espera a ação em andamento.

### Pendências / próximos passos
- **Validação manual no aparelho** do autor: "Abrir" no Excel instalado,
  "Compartilhar" e "Fechar". A abertura real depende do app externo e não
  é coberta pelos testes automáticos.
- **Auditoria final do Codex,** somente leitura.
- **Sem commit:** aguarda autorização.
- **PDF:** não iniciado.

## [F5.5] Correção do bloqueio do Codex: "Fechar" seguro no aviso do Excel — 2026-11-01

### O que foi implementado
A auditoria final do Codex reprovou a F5.5 Parte 1 por um defeito de
severidade média no botão "Fechar" do aviso "Relatório gerado com
sucesso!" (`relatorios_screen.dart`).

O botão chamava `Navigator.of(context).pop()` diretamente. A proteção
`busy` só valia para o callback escolhido no último build, então nada era
conferido dentro do handler. Isso deixava dois caminhos abertos:
1. **Dois acionamentos antes de uma reconstrução:** o segundo `pop` tirava
   também a tela de Relatórios.
2. **Abrir ou Compartilhar seguido de Fechar no mesmo quadro:** o aviso
   fechava com a ação pendente, e o arquivo podia ser descartado durante o
   compartilhamento.

Correção, só em `_ReportReadyDialogState`:
- **`_close()`**, o único caminho de fechamento. Ele confere o estado no
  momento do acionamento:
  - não faz nada se o fechamento já foi consumido (`_closing`), se o
    widget saiu (`mounted`) ou se a sessão está ocupada
    (`ReportFileSession.isBusy`, que fica verdadeiro assim que a ação
    começa, antes de qualquer quadro);
  - só tira a rota se ela for a do topo (`ModalRoute.isCurrent`), e marca
    `_closing` **antes** do `pop`.
- **Voltar do sistema:** o `PopScope` passou a `canPop: false` com
  `onPopInvokedWithResult`, que chama o mesmo `_close()`. O comportamento é
  o de antes (bloqueado durante a ação, fecha depois dela), agora sem
  depender do último build.
- **Abrir e Compartilhar** não começam depois de o fechamento ter sido
  consumido.
- **Comentário corrigido** (`fair_report_export.dart`, ressalva de baixa
  severidade): as 24 h são um **prazo de retenção em cache**, sem garantia
  de que um aplicativo externo tenha terminado de ler. O Android também
  pode remover o cache a qualquer momento. O prazo não mudou.

### Decisões técnicas e por quê
- **Estado da sessão, e não do widget.** O `_running` do widget só muda no
  `setState`, ou seja, no quadro seguinte. Já o `isBusy` da sessão muda
  sincronamente quando a ação começa. Por isso o fechamento consulta a
  sessão.
- **`isCurrent` antes do `pop`.** Garante que o `pop` só remove este aviso,
  nunca a rota de baixo. Como o aviso é modal e o último empilhado, no uso
  normal ele é sempre o topo.
- **Mudança mínima.** Não houve refatoração nem alteração visual. Geração,
  abas, gráficos, cálculos, FileProvider, canal Kotlin, `share_plus`,
  banco e navegação ficaram como estavam.

### Como testar
- `flutter test test/features/minha_feira/relatorios_screen_test.dart test/data/reports`
- `flutter test`, `flutter analyze`, `git diff --check` e
  `flutter build apk --debug`

### Resultados dos testes
- **Cinco testes novos** (grupo "Fechar seguro"). A tela de Relatórios
  fica empilhada sobre uma rota raiz, e os testes chamam o **callback real**
  dos botões, lido do widget montado, várias vezes seguidas, **sem
  `pump()` entre as chamadas**:
  1. **Fechar duas vezes:** só o aviso sai; Relatórios continua no topo,
     sobre a raiz; um descarte.
  2. **Abrir e Fechar no mesmo quadro:** o aviso fica, e nada é
     descartado. Depois da abertura concluída, Fechar funciona e o arquivo
     fica para o app externo.
  3. **Compartilhar e Fechar duas vezes no mesmo quadro:** o aviso fica, e
     nada é descartado enquanto o menu está aberto. Depois do menu, Fechar
     descarta uma vez.
  4. **Fechar e depois Abrir e Compartilhar no mesmo quadro:** nada é
     aberto nem compartilhado depois do fechamento.
  5. **Voltar do sistema no mesmo quadro de Abrir:** bloqueado. Depois da
     ação, fecha só o aviso.
- **Prova de que os testes pegam o defeito:** com o handler antigo
  restaurado temporariamente (`pop()` direto e `canPop: !busy`), **os 5
  falharam**. A correção foi devolvida, e o arquivo foi conferido idêntico
  com `cmp`.
- **Relatórios** (tela e `test/data/reports`): 95/95.
- **Regressão:**
  - `flutter test`: **1.428 passando**, mais o mesmo teste pulado de
    antes;
  - `flutter analyze` sem problemas;
  - `git diff --check` sem problemas;
  - APK de depuração compilado, com a mesma assinatura.

### Problemas encontrados e como foram resolvidos
- **Desabilitar o botão não basta.** A desabilitação visual só vale a
  partir do quadro seguinte, e dois eventos podem chegar antes dele. A
  proteção passou para dentro do handler.

### Pendências / próximos passos
- **Instalação no celular:** pendente, porque o aparelho não estava
  conectado. O APK já está compilado.
- **Nova auditoria do Codex**, somente leitura, e autorização para
  encerrar a F5.5 Parte 1.
- **Sem commit:** aguarda autorização.
- **PDF:** não iniciado.

## [F5.5] Ajuste visual do aviso "Relatório gerado" — 2026-11-01

### O que foi implementado
A validação no Android mostrou o aviso desalinhado:
- "Fechar" solto no alto das ações;
- "Compartilhar" pequeno, alinhado à direita;
- "Abrir" ocupando a largura toda abaixo;
- o nome técnico do XLSX quebrado em duas linhas.

Só a apresentação do `ReportReadyDialog` mudou
(`relatorios_screen.dart`), de cima para baixo:
1. ícone verde de sucesso, centralizado;
2. o título "Relatório gerado com sucesso!";
3. o subtítulo "Seu relatório Excel está pronto.";
4. a identificação amigável, "Relatório ABCasa 2026", com ícone de
   planilha;
5. "Abrir relatório", botão primário azul com a largura toda;
6. "Compartilhar", contornado, com a mesma largura, altura e forma;
7. "Fechar", discreto e centralizado.

O nome real do arquivo (`ExpoGo_ABCasa_2026_AAAAMMDD_HHMM.xlsx`) não
mudou: continua indo para o app que abre ou recebe o relatório.

### Decisões técnicas e por quê
- **Causa do desalinhamento:** o ElevatedButton e o TextButton do tema do
  app têm `minimumSize: Size.fromHeight(...)`, isto é, largura mínima
  infinita. Na barra `actions` do AlertDialog, isso faz cada um ocupar uma
  linha inteira. O OutlinedButton, sem tema, ficava no tamanho do texto.
- **Botões no conteúdo do aviso:** passaram para uma coluna de largura
  uniforme, em vez de `actions`. O "Compartilhar" recebeu a mesma altura,
  forma e espaçamento do botão primário.
- **Telas pequenas:** `scrollable: true` e `insetPadding` de 24. O
  conteúdo rola em telas pequenas ou com fonte grande, e os rótulos quebram
  dentro dos botões, sem estouro.
- **Sem mudança funcional:** `_close()`, `_do()`, `PopScope`, as chaves
  dos botões, a geração, o nome do arquivo, o canal Kotlin, o
  FileProvider, as permissões e a retenção do arquivo ficaram como
  estavam.

### Como testar
- `flutter test test/features/minha_feira/relatorios_screen_test.dart test/data/reports`
- `flutter analyze`, `git diff --check` e `flutter build apk --debug`

### Resultados dos testes
- **Teste atualizado:** o aviso mostra o subtítulo, "Relatório ABCasa
  2026" e "Abrir relatório", e não mostra mais o nome técnico do arquivo.
- **Dois testes novos:**
  - layout: ordem vertical (arquivo, Abrir, Compartilhar, Fechar); Abrir e
    Compartilhar com a mesma largura, margem e altura; Fechar centralizado;
  - tela de 320 × 568 com fonte a 160%: nenhum estouro, as três ações
    alcançáveis, e Fechar funciona.
- **Relatórios** (tela e `test/data/reports`): 97/97.
- `flutter analyze` sem problemas; `git diff --check` sem problemas; APK
  de depuração compilado.

### Problemas encontrados e como foram resolvidos
- **No teste de tela pequena, o botão de exportar ainda não tinha sido
  construído.** A lista é preguiçosa e o botão estava fora da área
  visível. O teste passou a rolar até ele e a chamar o callback real do
  botão.

### Pendências / próximos passos
- **Instalação:** pendente, porque o celular não estava conectado.
- **Validação visual** do autor no aparelho.
- **Sem commit:** aguarda autorização.
- **PDF:** não iniciado.

## [F5.5 Parte 2] Relatórios PDF e nova tela de Relatórios — 2026-11-01

### O que foi implementado
Três relatórios em PDF, gerados offline a partir dos mesmos dados e
cálculos do Excel, e a tela de Relatórios simplificada.

- **Tela de Relatórios** (`relatorios_screen.dart`):
  - saíram "Análise da sua feira" e os dois cartões de indicadores (os
    indicadores ficam dentro dos relatórios);
  - um cartão "Relatório Excel", com a descrição das três abas e o botão
    "Exportar Excel";
  - a seção "Relatórios PDF", com três opções independentes ("Resumo da
    participação", "Relatório de visitas", "Relatório financeiro"), cada
    uma com o botão "Gerar PDF".
- **Fluxo de exportação:** depois de gerar, o mesmo aviso do Excel, com
  Abrir, Compartilhar e Fechar, agora com os textos do tipo gerado ("Seu
  relatório em PDF está pronto.", "Resumo da participação — ABCasa 2026",
  ícone de PDF).
- **`report_kind.dart`:** `ReportKind` (excel, summary, visits, finance)
  com o nome, o tipo MIME, o nome do arquivo e os textos do aviso.
- **`fair_report_export.dart`:**
  - `exportFairReport(kind)` faz uma captura, uma geração e uma gravação;
    `exportFairReportExcel` virou um atalho para ela;
  - `SavedReportFile.mimeType`: abrir e compartilhar usam o tipo do
    arquivo;
  - a trava global passou a valer para os quatro relatórios e informa
    qual está em geração (`activeKind`).
- **`pdf/report_pdf_content.dart`:** o conteúdo dos três PDFs (textos,
  valores, tabelas, barras, destaques), puro e testável, calculado do
  `FairReport`.
- **`pdf/report_pdf.dart`:** o desenho (A4 vertical, cabeçalho
  azul-marinho, rodapé "Página X de Y", tabelas, rosca e barras) e as
  fontes (`ReportPdfFonts`).
- **Fontes:** Roboto Regular e Bold, com a licença Apache 2.0, copiadas do
  SDK do Flutter para `assets/fonts/`.

**Estrutura dos PDFs:**
- **Resumo da participação (uma página A4):**
  - quatro indicadores em grade 2 × 2: visitas realizadas de N
    planejadas, conclusão, total gasto com o orçamento, e saldo ou valor
    ultrapassado com o % utilizado;
  - rosca de realizadas × pendentes;
  - os quatro destaques do Excel;
  - barras por agrupamento: até 8, e o resto somado em "Demais
    agrupamentos (N)", com a nota apontando o Relatório financeiro.
- **Relatório de visitas:**
  - faixa de indicadores;
  - tabela com Nº, Expositor, Categoria, Status (verde ou âmbar), Região e
    Referência próxima ("Não disponível" quando o dado não existe);
  - Resumo por categoria com o total geral.
- **Relatório financeiro:**
  - faixa com orçamento, total gasto, saldo ou valor ultrapassado e %
    utilizado;
  - despesas em quatro colunas (data e hora do registro, descrição,
    expositor ou "—", valor);
  - "Gastos por data de registro" com o acumulado;
  - "Resumo por agrupamento", com os nomes desambiguados;
  - Total geral destacado.

### Decisões técnicas e por quê
- **`pdf` fixado em `>=3.12.0 <3.13.0`.** A 3.13 exige `xml` 7, e o
  pós-processador do Excel usa `xml` 6 (o `excel` 4.0.6 exige `archive`
  3). Com o `pub get`, a resolução efetiva só acrescentou `pdf` 3.12.0,
  `barcode`, `bidi`, `image`, `path_parsing` e `qr`. `archive`, `xml` e
  `excel` ficaram nas mesmas versões. O `printing` não foi usado: Abrir e
  Compartilhar já existiam.
- **Recursos conferidos no código da 3.12.0 instalada:**
  - `TableRow(repeat: true)` repete o cabeçalho em cada página;
  - `Table.canSpan` quebra entre linhas, nunca no meio de uma;
  - `PieDataSet(innerRadius)` desenha a rosca, inclusive o círculo
    completo;
  - `TtfParser` é público;
  - o limite `maxPages` do `MultiPage` só é verificado em `assert`, ou
    seja, apenas em depuração.
- **Limite explícito de tamanho:** acima de 5.000 linhas numa tabela, a
  geração falha com `ReportTooLargeException`, e a tela orienta usar o
  Excel. O teto de páginas ficou em 400.
- **Linhas sem corte:** o pacote não divide uma linha de tabela entre
  páginas, e a descrição de um gasto é livre, sem limite de tamanho. Por
  isso, no PDF, cada célula tem teto de 300 caracteres, com "…" e corte
  por caractere (nunca no meio de um emoji). O Excel continua com o texto
  completo.
- **Caracteres sem glifo:** a revisão visual mostrou que o pacote desenha
  uma caixa (☒) no lugar de um emoji. As fontes passaram a calcular os
  caracteres que desenham (`TtfParser`), e o resto é omitido de todo texto
  vindo do visitante ou do catálogo. Acentos e símbolos usados no app (ç,
  ã, ê, º, ×, ·, …, —) continuam.
- **Modelo de conteúdo separado do desenho:** com fonte embutida, o texto
  não fica legível no arquivo PDF. Os testes conferem o modelo (textos,
  valores, totais), e o desenho é testado pela estrutura (PDF válido,
  páginas, A4).
- **Gráficos vetoriais:** a rosca usa o `pw.Chart` do pacote. As barras
  foram montadas com `Row` e `Expanded` proporcionais ao maior valor, para
  ter controle dos rótulos longos.
- **Desempenho:** a geração ficou no fluxo atual, como aprovado. No
  desktop, em modo de depuração:
  - casos comuns: até 153 ms;
  - 1.000 visitas: 1,6 s;
  - 1.000 despesas: 0,7 s.

  Com volumes realistas, um comprador planeja dezenas de visitas, e não
  milhares. O isolamento (`Isolate.run`) fica proposto para o caso de
  travamento perceptível no aparelho.
- **Sem mudanças em:** geração do XLSX, regras de negócio, banco, canal
  Kotlin, FileProvider e manifesto. O canal já recebia o tipo MIME, e os
  PDFs ficam na mesma pasta `cache/relatorios/`.

### Como testar
- `flutter test test/data/reports test/features/minha_feira`
- `flutter test`, `flutter analyze`, `git diff --check` e
  `flutter build apk --debug`
- Revisão visual: PDFs de amostra com dados fictícios, convertidos em
  imagem num ambiente Python isolado (`pypdfium2`) fora do projeto.

### Resultados dos testes
- **Conteúdo dos PDFs** (`report_pdf_content_test.dart`, 18 testes):
  - cabeçalho com o instante da captura;
  - indicadores iguais aos do Excel;
  - barras desambiguadas com soma igual ao total;
  - 12 agrupamentos: os 8 maiores e "Demais agrupamentos (4)", sem perder
    valor;
  - destaques;
  - visitas na ordem, com status e "Não disponível", sem coluna de data, e
    o resumo por categoria com o total geral;
  - despesas em quatro colunas, com a fórmula como texto;
  - resumos por data e por agrupamento somando o total geral (56.560
    centavos);
  - casos vazios;
  - limite de linhas;
  - textos longos e emoji no ponto de corte;
  - limpeza de caracteres em todo texto do visitante;
  - nomes e tipos dos arquivos (o do Excel inalterado).
- **Desenho** (`report_pdf_test.dart`, 6 testes):
  - os três PDFs válidos (`%PDF-` … `%%EOF`), em A4 e com uma página;
  - sem dados: os três gerados;
  - **1.000 visitas e 1.000 despesas:** mais de 20 páginas cada, e o
    Resumo continua em uma;
  - textos longos, quebras de linha e emoji: gerados sem erro;
  - limpeza: acentos ficam, emoji sai;
  - limite de linhas com erro explícito.
- **Exportação:**
  - de ponta a ponta, sobre o banco real: os três PDFs com nome e tipo
    próprios, e o banco do visitante byte a byte igual;
  - falha das fontes: erro de geração, nada gravado;
  - abrir e compartilhar levam o tipo PDF.
- **Tela** (29 testes):
  - estrutura simplificada, sem os indicadores;
  - cada PDF gerado de verdade uma vez, com "Gerando PDF…" e o Excel e os
    outros PDFs desabilitados;
  - aviso com os textos do PDF, Abrir sem app compatível, e Fechar
    descartando o arquivo;
  - o Excel em geração bloqueia os PDFs, mesmo com acionamentos no mesmo
    quadro;
  - mensagem de registros demais;
  - mensagens de falha por tipo;
  - todos os testes de antes do Excel, inclusive o Fechar seguro.
- **Revisão visual** de 12 amostras (completa, vazia, 12 agrupamentos e
  1.000 itens):
  - A4, cabeçalho repetido nas páginas, nenhuma linha cortada;
  - total geral de 1.000 despesas: R$ 14.995,00, conferido.
- **Regressão:**
  - `flutter test`: **1.460 passando** (eram 1.428), mais o mesmo teste
    pulado de antes;
  - `flutter analyze` sem problemas;
  - `git diff --check` sem problemas.
- **APK:** de depuração, compilado, com a Roboto e a licença dentro dele.

### Problemas encontrados e como foram resolvidos
- **Emoji desenhado como caixa:** resolvido com a limpeza pelos glifos da
  fonte.
- **Faixa do título e cartões de destaque** ocupavam só a largura do
  texto: passaram à largura da página.
- **Testes de tela:** a lista é preguiçosa, e o último cartão não existia
  na altura de um celular. Os testes dos PDFs usam uma tela mais alta. A
  chave dos botões foi para o próprio botão, para os testes lerem o
  callback real.
- **Medida do A4:** o PDF grava 595,27559 × 841,88976. O teste compara com
  tolerância.

### Pendências / próximos passos
- **Validação do autor:** os três PDFs no aparelho e no computador
  (layout, leitura e impressão).
- **Instalação:** pendente se o aparelho não estiver conectado.
- **Desempenho no aparelho:** medir com volume grande; se houver
  travamento, propor o isolamento.
- **Auditoria do Codex,** somente leitura.
- **Sem commit:** aguarda autorização.

## [F5.5 Parte 2] Correção do Codex: integridade dos textos nos PDFs — 2026-11-01

### O que foi implementado
A auditoria do Codex reprovou a Parte 2 por um defeito bloqueante:
`ReportPdfFonts.clean()` **removia em silêncio** os caracteres que a
Roboto não desenha. "Pedido 東京" virava "Pedido", e "東京" virava um texto
vazio. Isso valia para nomes de expositores, descrições, categorias,
agrupamentos e referências.

- **Marcação no lugar da remoção:** `ReportPdfFonts.represent()`
  (`report_pdf.dart`) devolve o texto e se houve substituição.
  - O que as fontes desenham fica igual.
  - Cada **sequência** de caracteres sem glifo vira um único `[?]`
    (`kPdfUnsupportedMarker`): "Pedido 東京" → "Pedido [?]", "東京" →
    "[?]", "Família 👨‍👩‍👧" → "Família [?]", com a junção ZWJ incluída na
    sequência.
  - Controles viram espaço.
  - A iteração é por caractere (rune): pares substitutos ficam juntos, e um
    substituto solto vira marcador, sem exceção.
- **Registro e nota** (`report_pdf_content.dart`):
  - cada documento registra, em `PdfTextLog`, se houve marcação ou
    abreviação;
  - `pdfAdaptationNote` gera uma nota discreta, logo abaixo dos
    indicadores, **só quando houve adaptação**. Os dois casos juntos viram
    uma nota consolidada;
  - textos:
    - marcação: "Alguns caracteres não puderam ser representados neste
      PDF (indicados por [?]). Consulte o relatório Excel para visualizar
      o texto original.";
    - abreviação: "Textos longos foram abreviados neste PDF (terminados em
      …). Consulte o relatório Excel para visualizar o conteúdo
      completo.".
- **Textos longos:** o limite de 300 caracteres por célula foi mantido e
  agora é sinalizado pela nota. O corte nunca parte um marcador.
- **Rótulo das barras do Resumo:** era cortado em silêncio em duas linhas
  (`maxLines: 2`). Agora é abreviado explicitamente, em 60 caracteres, com
  "…" e a nota.

### Decisões técnicas e por quê
- **`[?]` como marcador:** curto, cabe em colunas estreitas e é desenhado
  pela Roboto. É inequívoco porque a nota do documento explica o que ele
  indica. Um texto longo como "[caracteres não representados]" repetido
  por célula pesaria nas tabelas.
- **A nota cita o marcador e o "…".** Foi um pequeno acréscimo ao texto
  sugerido, para o leitor saber onde está cada adaptação.
- **Nota abaixo dos indicadores**, na primeira página. É visível sem
  procurar e flui com o documento (`MultiPage`), sem cortar conteúdo nem
  forçar página.
- **Só a representação no PDF muda.** Banco, Excel, domínio, cálculos,
  valores, agrupamentos, gráficos (exceto o rótulo da barra), fluxo
  Abrir / Compartilhar / Fechar, Kotlin, FileProvider, tela, limite de
  5.000 registros e retenção ficaram como estavam. Sem dependência nem
  fonte nova.

### Como testar
- `flutter test test/data/reports test/features/minha_feira/relatorios_screen_test.dart`
- `flutter test`, `flutter analyze`, `git diff --check` e
  `flutter build apk --debug`
- Revisão visual de amostras com dados fictícios: dados comuns, texto
  misto, texto todo sem suporte e textos longos.

### Resultados dos testes
- **Conteúdo** (`report_pdf_content_test.dart`; o grupo de textos foi
  reescrito):
  - texto normal (acentos, R$, %, pontuação) inalterado e sem nota;
  - "Pedido 東京" → "Pedido [?]";
  - "Loja 東京大阪 e 札幌!" → "Loja [?] e [?]!", um marcador por sequência;
  - "東京" e "😀😀😀" → "[?]", nunca vazio;
  - abreviação com "…" sinalizada;
  - o corte nunca parte um marcador (quatro posições testadas);
  - nota só quando houve adaptação, consolidada nos dois casos;
  - todo texto do visitante marcado nos três documentos, com a nota só no
    documento afetado, e valores e totais intocados;
  - o rótulo da barra abreviado em 60 caracteres.
- **Fontes reais** (`report_pdf_test.dart`):
  - acentuação portuguesa, R$, percentuais e pontuação inalterados;
  - ideogramas, emoji e a sequência com ZWJ viram um marcador por
    sequência;
  - controles viram espaço;
  - um substituto solto vira marcador, sem exceção;
  - os três PDFs com marcação e textos longos: válidos, em uma página e
    com a nota.
- **Relatórios** (tela e `test/data/reports`): 136/136.
- **Regressão:**
  - `flutter test`: **1.469 passando** (eram 1.460), mais o mesmo teste
    pulado de antes;
  - `flutter analyze` sem problemas;
  - `git diff --check` sem problemas;
  - APK de depuração compilado.
- **Revisão visual** de 9 amostras (comum, misto e longos, nos três
  documentos):
  - os marcadores ficam legíveis nas colunas estreitas;
  - a nota fica discreta, abaixo dos indicadores, e some no caso comum;
  - com os dois casos juntos, uma nota só;
  - todos os documentos continuaram em uma página.

### Problemas encontrados e como foram resolvidos
- **Corte silencioso no gráfico de barras:** encontrado durante a correção
  (`maxLines: 2` no rótulo). Passou a ser abreviação explícita, com a nota.
- **Amostras e suíte ao mesmo tempo:** os dois processos disputaram o
  `sqlite3.dll` da build. As amostras foram geradas depois da suíte.

### Pendências / próximos passos
- **Reauditoria pontual do Codex.**
- **Validação dos documentos** pelo autor.
- **Sem commit:** aguarda autorização.

## [F5.5 Parte 2] Refinamentos finais da tela Relatórios e dos PDFs — 2026-11-01

### O que foi implementado
Depois da aprovação da Parte 2 pelo Codex e da revisão visual dos três
PDFs, uma última rodada de ajustes pontuais, antes do commit.

- **Tela Relatórios** (`relatorios_screen.dart`):
  - subtítulo: "ABCasa 2026 • Exporte seus relatórios" (era "Analise sua
    participação");
  - título da seção do Excel: "Planilha Excel". O cartão continua
    "Relatório Excel", sem a repetição de antes;
  - descrição do Excel: "Resumo, visitas e gastos em uma planilha com
    gráficos e tabelas.";
  - cartões PDF mais compactos na vertical: margem interna vertical de 12
    (era 16) e espaço de 8 (era 12) antes do botão. O botão mantém a área de
    toque mínima.
- **Resumo da participação** (`report_pdf_content.dart`):
  - os destaques ganharam redação natural, com singular, plural e empate,
    por meio de `pdfCountPhrase`:
    - "1 visita realizada por categoria (empate)" (era "1 realizada(s) cada
      (empate)");
    - "2 visitas pendentes";
    - "R$ 377,40 em 2 despesas";
    - "de 1 favorito: …";
  - o cálculo e a escolha dos destaques não mudaram;
  - o espaçamento foi conferido nas amostras e já estava equilibrado, então
    não foi alterado.
- **Relatório financeiro:**
  - as despesas detalhadas aparecem em **ordem cronológica do registro**
    (`pdfExpensesChronological`). O desempate é estável: pelo id e, por
    fim, pela ordem recebida;
  - uma observação discreta acima da tabela (`kPdfExpenseDatesNote`): "As
    datas apresentadas correspondem ao registro das despesas no
    aplicativo.".
- **Tabelas dos PDFs** (`report_pdf.dart`): as linhas alternadas já
  existiam, mas usavam o mesmo fundo quase branco dos cartões (`#F8FAFD`).
  Passaram a ter cor própria, um pouco mais marcada (`#F1F4F9`), para
  continuar perceptíveis na impressão.

### Decisões técnicas e por quê
- **A ordenação vale só no PDF.** Ela é feita sobre uma cópia da lista: a
  lista do relatório, que o Excel usa, fica como estava. Totais, resumos por
  data e por agrupamento e percentuais não dependem da ordem, por isso ficam
  idênticos.
- **Desempate pelo id e depois pela posição.** O `List.sort` do Dart não é
  estável; levar o índice original no desempate garante o mesmo resultado
  sempre, mesmo com instante e id repetidos.
- **Observação acima da tabela.** Fica junto ao título da seção, e por isso
  é vista antes da leitura, mesmo quando a tabela continua em outras
  páginas.
- **"(s)" também nos destaques de despesas e favoritos.** O pedido citava as
  frases de visitas; as outras duas frases dos mesmos destaques tinham a
  mesma construção e foram corrigidas juntas. O total do Relatório
  financeiro ("· N registro(s)") e o Excel ficaram como estavam, fora do
  escopo.
- **A ordem das visitas foi mantida**, porque pode representar a sequência
  planejada pelo comprador.
- **Não mudaram:** captura, domínio `FairReport`, banco, Excel, valores,
  agrupamentos, marcador `[?]`, avisos de abreviação, trava global de
  exportação, fluxo Abrir / Compartilhar / Fechar, FileProvider, Android,
  navegação indoor. Nenhuma dependência nova.

### Como testar
- `flutter test test/data/reports test/features/minha_feira/relatorios_screen_test.dart`
- `flutter test`, `flutter analyze`, `git diff --check` e
  `flutter build apk --debug`

### Resultados dos testes
- **Novos testes:**
  - redação dos destaques no singular, no plural e no empate, sem "(s)" nem
    "cada";
  - despesas fora de ordem saem cronológicas, inclusive com instantes
    iguais (desempate pelo id e pela ordem recebida);
  - todas as despesas e os valores originais são preservados;
  - a lista do relatório não muda de ordem;
  - os totais são idênticos aos da ordem recebida (R$ 10,30 no caso de
    teste);
  - na tela, em 320 × 568 com a fonte em 160%, os quatro cartões aparecem
    sem estouro, e os botões mantêm a altura mínima de toque.
- **Testes atualizados:** os textos novos da tela (subtítulo, "Planilha
  Excel", descrição do Excel) e as frases dos destaques.
- **Relatórios** (tela e `test/data/reports`): 139/139.
- **Suíte completa:** **1.472 passando** (eram 1.469), mais o mesmo teste
  pulado de antes.
- `flutter analyze` sem problemas; `git diff --check` sem problemas.
- **APK de depuração:** compilado, com o pacote `com.expogo.expogo` e a
  assinatura conferidos.
- **Revisão visual** das três amostras, com dados fictícios e despesas
  gravadas fora de ordem:
  - as despesas aparecem de 28/10 a 30/10, em ordem;
  - a observação das datas está acima da tabela;
  - as frases estão naturais;
  - as linhas alternadas ficaram visíveis;
  - cada documento continua em uma página A4.

### Problemas encontrados e como foram resolvidos
- **Celular desconectado:** na hora da instalação, `adb devices` não listou
  nenhum aparelho. O APK ficou compilado, à espera da conexão.

### Pendências / próximos passos
- **Instalação no celular**, quando ele estiver conectado.
- **Validação final** do autor.
- **Sem commit:** aguarda autorização.

## [F5.5 Parte 2] Ajuste final: pluralização no total do Relatório financeiro e instalação — 2026-11-02

### O que foi implementado
- **Total do Relatório financeiro** (`report_pdf_content.dart`): a linha do
  total agora diz "Total geral das despesas · 7 registros" (era "7
  registro(s)"):
  - usa a mesma função dos destaques do Resumo, `pdfCountPhrase`;
  - resultados: "0 registros", "1 registro", "2 registros".
- Só a apresentação do PDF mudou. Cálculos, valores, tabelas e ordenação
  cronológica ficaram iguais.
- **O Excel não foi alterado** e continua com "registro(s)", como combinado
  para esta etapa.
- **Instalação no celular:**
  - `adb install -r`, depois de conferir o aparelho, o pacote
    `com.expogo.expogo` e a assinatura;
  - os dados existentes foram preservados.

### Decisões técnicas e por quê
- **Reaproveitar `pdfCountPhrase`**, criada na rodada anterior. Toda a
  pluralização dos PDFs fica numa regra só, já testada.
- **Zero no plural** ("0 registros"), como pedido e como é natural em
  português.

### Como testar
- `flutter test test/data/reports test/features/minha_feira/relatorios_screen_test.dart`
- `flutter test`, `flutter analyze`, `git diff --check` e
  `flutter build apk --debug`

### Resultados dos testes
- **Novo teste:** o total com 0, 1, 2 e 7 despesas dá "0 registros", "1
  registro", "2 registros" e "7 registros", sem "(s)".
- **Testes atualizados:** as três verificações do total que esperavam
  "registro(s)".
- **PDFs, exportação e tela Relatórios:** 140/140.
- **Suíte completa:** **1.473 passando** (eram 1.472), mais o mesmo teste
  pulado de antes.
- `flutter analyze` sem problemas; `git diff --check` sem problemas.
- **APK de depuração:**
  - compilado, com o pacote e a assinatura de sempre;
  - as fontes dos PDFs estão no APK;
  - os textos novos da tela e dos PDFs estão no código compilado.
- **Instalação:**
  - aparelho `8PGMNZIBDUHMRKTW` (2303ERA42L);
  - `Success`;
  - a data da primeira instalação continua 27/10/2026, o que confirma que
    o app foi atualizado, não reinstalado.

### Problemas encontrados e como foram resolvidos
- **Finais de linha:** o `sed -i` do Git Bash converteu o arquivo de teste
  de CRLF para LF. Isso foi detectado na hora e o CRLF foi restaurado antes
  dos testes.

### Pendências / próximos passos
- **Validação manual no Android** pelo autor:
  - Excel e os três PDFs;
  - abrir, compartilhar e fechar;
  - visual;
  - ausência de travamentos.
- **Sem commit:** aguarda autorização.

## [F6.1] Identidade, autenticação e permissões das contas externas — 2026-11-02

### O que foi implementado
Fundação de backend (FastAPI, SQLAlchemy, Alembic) para as contas externas:
compradores, o acesso principal de cada expositor e os funcionários
autorizados. Sem telas: o Flutter, o painel e o futuro Portal do
Expositor não mudaram.

- **Contas e sessões** (`backend/app/identity.py`):
  - cadastro com e-mail normalizado e único;
  - verificação de e-mail por token de uso único (24 h);
  - login com sessão `mobile` (30 dias) ou `portal` (8 h);
  - renovação, revogação individual e global;
  - recuperação de senha (token de 1 h), que revoga todas as sessões;
  - desativação de conta.
- **Expositores** (`backend/app/exhibitor_access.py`):
  - espaço estável por expositor em cada edição (`exhibitor_spaces`);
  - associação explícita com o cadastro de cada revisão
    (`exhibitor_space_links`), copiada junto com a revisão dentro da mesma
    edição;
  - vínculos com papel e permissões;
  - convites de uso único (7 dias);
  - gestão da equipe pelo acesso principal.
- **Autorização centralizada** (`backend/app/authz.py`): a cada requisição
  confere a sessão, a conta ativa, o espaço ativo, o vínculo ativo, o papel
  e a permissão.
- **API JSON** `/api/v1` (`api_auth.py`, `api_exhibitors.py`,
  `api_common.py`) e erros padronizados (`access_errors.py`).
- **Limite de tentativas próprio** (`account_throttle.py`) e **entrega de
  e-mails** (`mailer.py`): em memória só nos testes; em produção, sem
  provedor, a operação falha.
- **Migração** `0010_identidade`: 10 tabelas novas, só acréscimos.
- **Comandos do administrador** em `app/cli.py`: criar, associar,
  habilitar e suspender espaços; convidar e revogar o acesso principal;
  listar espaços; desativar contas.
- **Proteção do banco de testes** (`tests/db_guard.py`) e o container
  descartável `backend/docker-compose.test.yml`.
- **Documentação:** `docs/ExpoGo_F61_Identidade.md` e o README do backend.

### Decisões técnicas e por quê
- **Tokens opacos com SHA-256 no banco, sem JWT.** A sessão precisa ser
  revogável a qualquer momento, e cada requisição já consulta o banco.
  Um JWT exigiria uma lista de revogação e não traria ganho.
  `secrets.token_urlsafe(32)` tem entropia suficiente para um hash rápido
  (SHA-256); o Argon2 fica para as senhas.
- **Uso único por `UPDATE` condicional.** Tokens, convites e renovação só
  valem se a linha ainda estiver "livre", e o número de linhas afetadas
  decide quem venceu. No PostgreSQL, a segunda transação espera a primeira
  e falha. É mais simples e portável que travas explícitas.
- **Sessão única no portal:** a linha da conta é travada (`FOR UPDATE`) e
  um índice único parcial (`uq_portal_session_ativa`) dá a garantia final
  no banco. Da mesma forma, `uq_space_responsavel_ativo` garante um
  acesso principal ativo por expositor.
- **Espaço estável por edição, separado de `Exhibitor`.** O cadastro muda
  de id a cada cópia de revisão. A associação é explícita e copiada pela
  correspondência que a própria cópia produz (`copy_exhibitors` passou a
  devolver origem → cópia), nunca por nome ou código. Hoje o painel só
  copia revisões ao duplicar edições, e aí nada é levado (sem identidade
  entre edições, como aprovado). A cópia dentro da mesma edição está
  pronta e testada para quando houver "nova revisão".
- **Funcionário só pode receber `publicacoes.publicar`.** Gerir a equipe,
  gerir publicações e ver estatísticas são funções do portal, que o
  funcionário não acessa (decisão aprovada). O modelo de permissões
  continua extensível.
- **Sem enumeração:**
  - cadastro, reenvio e recuperação respondem igual, exista a conta ou
    não; um cadastro repetido avisa o dono por e-mail;
  - o login só informa "e-mail não verificado" ou "conta inativa" depois
    da senha certa;
  - um expositor sem vínculo responde 404, como um inexistente.
- **Corpos com campos extras recusados (422):** o cliente não consegue
  "mandar" papel ou permissão.
- **Sem simulação de e-mail em produção:** sem provedor, a resposta é 503,
  antes de olhar a conta.
- **Banco de testes:** a proteção não confia só no sufixo `_test`. Exige
  ambiente declarado, servidor local, confirmação do nome, banco diferente
  do painel e uma tabela-marcador que só o container descartável cria.
- **`api_common.py` sem `from __future__ import annotations`:** com ela, o
  FastAPI não resolvia a dependência criada dentro de uma função e passava
  a tratá-la como parâmetro de consulta (ver problemas abaixo).

### Como testar
- `cd backend` e `.venv\Scripts\python -m pytest` (SQLite em memória).
- **PostgreSQL descartável** (concorrência e migração): ver "Testes" no
  README do backend
  (`docker compose -p expogo_f61_test -f docker-compose.test.yml up -d`
  e as variáveis `EXPOGO_TEST_ENV`, `EXPOGO_TEST_DB_CONFIRM` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL`).

### Resultados dos testes
- **Backend:** **318 passando e 5 pulados.** Eram 249: são 69 testes
  novos, e os 249 anteriores continuam passando, o que mostra que o painel
  não foi afetado.
- **Novos testes:**
  - `test_identity.py` (25): cadastro, duplicidade sem enumeração,
    normalização, senha e e-mail inválidos, campos extras, 503 sem
    provedor, verificação (uso único, expiração, reenvio), login e logout,
    conta inativa (inclusive com sessão antiga), e-mail não verificado,
    limite de tentativas, token inválido ou malformado, expiração,
    revogação individual (só da própria conta) e global, renovação,
    recuperação de senha (revoga sessões, uso único, expiração, senha
    curta não gasta o link, sem enumeração, limite), isolamento do painel;
  - `test_exhibitor_access.py` (30): associação copiada para o expositor
    correspondente (com homônimo e sem código), falha da correspondência
    desfaz a cópia, duplicar edição não leva vínculos, associação só pelo
    administrador e na mesma edição, unicidade no banco, convites (válido,
    expirado, revogado, já usado, conta errada, convite novo invalida o
    anterior), acesso principal único e a troca dele, privilégios
    indevidos no convite, vínculo adicional e seleção do contexto, portal
    só para o acesso principal, sessão única no portal sem afetar o app,
    finalidade da sessão, comprador sem vínculo, funcionário sem gestão e
    sem permissão de publicar, troca de identificadores entre empresas,
    suspensão de vínculo isolada, revogação com histórico, suspensão do
    expositor, espaço pendente, autoelevação, concessão e retirada da
    publicação, listas da equipe e dos convites;
  - `test_identity_migration.py` (2): a 0010 preserva os dados do painel,
    o `downgrade` desfaz só o que ela criou, e os índices parciais
    funcionam;
  - `test_db_guard.py` (10) e `test_identity_cli.py` (2).
- **Não executados (5):** `test_identity_concurrency.py` (convite aceito
  uma vez, dois acessos principais simultâneos, link de recuperação usado
  uma vez, logins simultâneos no portal, renovações simultâneas). Eles só
  rodam no PostgreSQL descartável, e o Docker não estava disponível. Pelo
  mesmo motivo, a migração não foi testada no PostgreSQL.
- `git diff --check` sem problemas. O Flutter não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Dependência virando parâmetro de consulta:** as rotas do portal
  respondiam 422 ("query principal required"). A anotação adiada
  (`from __future__ import annotations`) impedia o FastAPI de ver a
  dependência criada dentro de `require_exhibitor`. Resolvido removendo a
  anotação adiada só em `api_common.py`.
- **Troca de permissões:** substituir a lista inteira de permissões de um
  vínculo recriaria linhas com a mesma chave (vínculo + permissão). Agora a
  troca é incremental: remove o que saiu e acrescenta o que entrou.
- **Ordem da equipe:** ordenar pelo texto do papel punha o funcionário
  antes do responsável. Agora o acesso principal vem primeiro.
- **Erro levantado vs. registro de falha:** uma falha de login precisa ser
  gravada (limite de tentativas) mesmo com a resposta de erro. O erro
  carrega `persist`, e a sessão do banco da API confirma a transação nesse
  caso.

### Pendências / próximos passos
- **Testes de concorrência e migração no PostgreSQL descartável**, quando
  o Docker estiver disponível.
- **Provedor real de e-mail:** pendência obrigatória antes da
  disponibilização pública.
- **F6.2:**
  - cookie seguro com CSRF no Portal do Expositor;
  - telas do portal e do painel;
  - login e armazenamento seguro do token no Flutter, sem misturar a
    validade da sessão com o acesso offline;
  - publicações exigindo `publicacoes.publicar` e registrando a autoria.
- **Sem commit:** aguarda a auditoria do Codex e a autorização.

## [F6.1] Correções de segurança após a auditoria do Codex — 2026-11-02

### O que foi implementado
A auditoria independente do Codex reprovou a F6.1 por duas falhas de
criticidade alta. As duas foram corrigidas, com testes de regressão.

- **Convite antigo reativava um acesso revogado**
  (`backend/app/exhibitor_access.py`):
  - suspender ou revogar um vínculo (funcionário ou acesso principal) trava
    a linha do vínculo e fecha, na mesma transação, os convites pendentes
    daquele e-mail naquele espaço;
  - o aceite trava o vínculo **antes** de consumir o convite (mesma ordem
    da revogação);
  - um convite emitido até a última suspensão ou revogação é recusado
    (defesa adicional);
  - as datas de suspensão e revogação não são mais apagadas;
  - tabela nova de histórico: `exhibitor_membership_events` (concedido,
    permissões alteradas, suspenso, reativado, revogado).
- **Login anterior à troca de senha criava sessão válida**
  (`backend/app/identity.py`):
  - "geração das credenciais" (`app_users.auth_generation`), lida junto com
    o hash no login;
  - `create_session` trava a conta e só emite se a geração não mudou;
  - `invalidate_credentials` (redefinição de senha, revogação global,
    desativação) sobe a geração e revoga as sessões sob a mesma trava;
  - a sessão grava a geração, e `resolve_session` recusa a de geração
    antiga;
  - conflito no banco ao gravar a sessão: 409 `concurrent_change`.
- **API** (`api_auth.py`, `api_exhibitors.py`): o login e o login do portal
  passam a autenticação (com a geração) para a emissão; a revogação global
  passa a usar `invalidate_credentials`.
- **Migração** `0010_identidade` ajustada no lugar (nunca aplicada em banco
  real nem versionada): colunas `auth_generation` e a tabela de histórico.
  Agora são 11 tabelas novas.
- **Documentação:** seção 11 de `docs/ExpoGo_F61_Identidade.md` (causas,
  correções, garantias, testes) e as tabelas de entidades e revogação.

### Decisões técnicas e por quê
- **Uma causa só:** nas duas falhas, uma decisão tomada com um estado lido
  antes era aplicada depois, sem conferir de novo com a linha travada. A
  correção é a mesma nos dois casos: travar a linha que representa o
  direito (o vínculo; a conta) e conferir o estado dentro da mesma
  transação em que se age.
- **Ordem única das travas, contra deadlock:** vínculo → convite (aceite,
  suspensão, revogação); token → conta (redefinição); só a conta
  (emissão). Nenhum caminho trava na ordem inversa.
- **Geração em vez de comparar datas:** a geração é um contador conferido
  com a linha travada, sem depender de relógio. A comparação de datas no
  aceite do convite é só uma defesa adicional, não o mecanismo principal
  (como pedido).
- **Geração também na sessão:** uma sessão só vale com a geração atual da
  conta. Isso protege mesmo que a revogação de uma sessão falhasse por
  outro caminho.
- **Histórico em tabela própria:** o vínculo é uma linha só por usuário e
  espaço (reaproveitada a cada novo convite). Guardar só "a última data"
  perderia os ciclos anteriores; os eventos guardam todos.
- **Migração ajustada no lugar:** a `0010` não tinha sido aplicada em
  nenhum banco real nem versionada. Uma `0011` só deixaria o histórico de
  migrações mais confuso sem proteger nada.

### Como testar
- `cd backend` e `.venv\Scripts\python -m pytest` (SQLite em memória).
- **PostgreSQL descartável** (concorrência e migração): README do backend,
  "Testes" (`docker compose -p expogo_f61_test -f docker-compose.test.yml
  up -d` e as variáveis `EXPOGO_TEST_ENV`, `EXPOGO_TEST_DB_CONFIRM` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL`).

### Resultados dos testes
- **Backend:** **335 passando e 7 pulados.** Eram 318: são 17 testes novos
  de regressão. Os 249 anteriores à F6.1 continuam passando, inclusive a
  autenticação administrativa.
- **`tests/test_security_fixes.py`** (17, SQLite):
  - suspender ou revogar fecha os convites pendentes (2 casos);
  - convite antigo recusado depois da revogação e da suspensão (2 casos),
    com o vínculo e as permissões preservados;
  - convite antigo reaberto à força continua recusado;
  - nova autorização depois da revogação, só com as permissões novas;
  - reativação deliberada;
  - histórico completo (concedido → suspenso → reativado → revogado →
    concedido);
  - isolamento do vínculo do mesmo usuário em outro expositor;
  - convite do acesso principal fechado na revogação;
  - autenticação antiga recusada depois da redefinição, da revogação global
    e da desativação (3 casos);
  - login com a senha nova;
  - redefinição revoga as sessões do app e do portal, com a sessão única do
    portal preservada e o app sem derrubar o portal;
  - sessão de geração antiga recusada mesmo com a revogação desfeita;
  - conflito na emissão: 409, nada emitido, transação utilizável;
  - renovação depois da redefinição recusada.
- **Atualizados:** os testes de migração (tabela e coluna novas) e as
  chamadas de `create_session` nos testes.
- **Não executados (7):** `tests/test_identity_concurrency.py`, os 5
  anteriores e os 2 novos (aceite do convite antigo concorrente com a
  revogação; login concorrente com a redefinição de senha, 10 rodadas
  cada). Também não foram executados o `upgrade`/`downgrade` da `0010` no
  PostgreSQL nem a verificação dos índices parciais nele. O Docker Desktop
  não estava em execução, e nada foi rodado contra outro banco. As
  garantias de concorrência continuam **não comprovadas em PostgreSQL**; o
  SQLite não substitui essa validação.
- `git diff --check` sem problemas. O Flutter não foi alterado.
- **Ressalva:** os testes de regressão reproduzem as sequências da
  auditoria, mas não foram rodados contra o código anterior à correção.

### Problemas encontrados e como foram resolvidos
- **Objeto em memória desatualizado:** o hash e a geração precisavam vir da
  mesma leitura do banco, e não de um objeto já carregado na sessão. O
  login relê a conta (`populate_existing`), e as travas leem os valores
  confirmados direto da linha.
- **Mensagem de conflito no aceite:** o erro de integridade virava sempre
  "já tem acesso principal". Agora ele é distinguido pelo índice violado, e
  outros conflitos respondem `concurrent_change`.

### Pendências / próximos passos
- **Rodar os 7 testes de concorrência e a migração no PostgreSQL
  descartável**, com o Docker Desktop aberto.
- **Nova auditoria do Codex** (somente leitura).
- **Sem commit:** aguarda autorização.

## [F6.1] Validação no PostgreSQL descartável — 2026-11-02

### O que foi implementado
Nenhuma mudança de código. Validação da F6.1 (com as correções de
segurança) em PostgreSQL 17 real, num container descartável.

- **Ambiente:** projeto `expogo_f61_test`, serviço `db_test`
  (`backend/docker-compose.test.yml`).
  - porta 127.0.0.1:55433;
  - banco `expogo_f61_test`, usuário `expogo_test`;
  - dados em `tmpfs` e nenhum volume (a única montagem é o arquivo do
    marcador, somente leitura).
- **Separado do painel:** porta, banco, usuário, credencial e
  armazenamento são outros. O container `backend-db-1` e o volume
  `backend_expogo_admin_pg` não foram usados (o container do painel ficou
  parado o tempo todo).
- **Proteção conferida antes:** `tests/db_guard.py` recusou três
  configurações erradas antes de qualquer teste:
  - sem a confirmação do nome;
  - apontando para `expogo_admin`;
  - um banco `_test` sem a tabela-marcador.
- **Ao final:** o container foi removido (`down`).

### Decisões técnicas e por quê
- **Intercalação forçada além dos testes de corrida:** um teste de corrida
  que passa não prova que as travas esperaram. Por isso, um script avulso
  (fora do repositório) segurou cada trava sem confirmar e mediu a outra
  transação esperando.
- **Docker Desktop iniciado para a validação.** Efeito colateral: ele
  religou automaticamente os containers de outro projeto do usuário
  (`vulnai-main`, que têm política de reinício). Eles não foram tocados.

### Como testar
```
docker compose -p expogo_f61_test -f docker-compose.test.yml up -d
EXPOGO_TEST_ENV=1 EXPOGO_TEST_DB_CONFIRM=expogo_f61_test
EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test
.venv\Scripts\python -m pytest tests/test_identity_concurrency.py -v
.venv\Scripts\python -m pytest
docker compose -p expogo_f61_test -f docker-compose.test.yml down
```

### Resultados dos testes
- **Concorrência, 7/7 aprovados** (`tests/test_identity_concurrency.py`):
  - mesmo convite aceito uma vez;
  - dois acessos principais simultâneos (só um vence);
  - mesmo link de recuperação usado uma vez;
  - logins simultâneos no portal (uma sessão ativa);
  - renovações simultâneas;
  - aceite de convite antigo concorrente com revogação (10 rodadas,
    sempre revogado);
  - login concorrente com redefinição de senha (10 rodadas; nenhuma
    sessão da senha antiga válida).

  Nenhum deadlock, nenhum erro fora dos esperados.
- **Intercalação forçada** (a trava fica 1,5 s sem confirmar):
  - revogação primeiro: o aceite espera e é recusado
    (`invalid_invitation`); o vínculo termina revogado;
  - aceite primeiro: a revogação espera e prevalece; o vínculo termina
    revogado;
  - redefinição primeiro: a emissão com a senha antiga espera e é recusada
    (`authentication_expired`);
  - emissão primeiro: a redefinição espera, e a sessão emitida fica
    inválida.
- **Migração `0010_identidade`:**
  - `upgrade` 0009 → 0010: as 11 tabelas novas, com colunas, nulidade,
    únicos, índices e 26 chaves estrangeiras iguais aos modelos;
  - `auth_generation` com padrão 0;
  - índices parciais criados com o `WHERE` correto, e recusando na prática
    a 2ª sessão de portal ativa e o 2º responsável ativo (`UniqueViolation`);
  - aceitos: várias sessões do app, sessão de portal revogada e
    responsável revogado;
  - FK inválida recusada (`ForeignKeyViolation`);
  - `downgrade` → 0009: as mesmas tabelas de antes, dados do painel
    preservados, índices parciais removidos;
  - novo `upgrade` até `head`: igual aos modelos;
  - `downgrade base`: nenhuma tabela restante, e o marcador intacto.
- **Suíte completa no PostgreSQL:** 336 aprovados, **1 falha**, 5 pulados
  (testes que usam um SQLite próprio).
  - A falha é `tests/test_migrations.py::test_upgrade_cria_o_esquema_dos_modelos_e_downgrade_desfaz`.
  - Ele compara todas as tabelas do banco com os modelos, e o banco
    descartável tem, de propósito, a tabela-marcador
    `expogo_disposable_test_marker`, que não é um modelo.
  - É uma incompatibilidade do teste com a proteção criada na F6.1, não um
    defeito da migração (a mesma comparação, sem o marcador, passou na
    validação acima).
  - A correção (excluir o marcador da comparação, só no teste) aguarda
    autorização.
- **Suíte completa no SQLite:** 335 aprovados, 7 pulados (os de
  concorrência). Inclui a autenticação de compradores, a sessão única do
  portal, a revogação de vínculos, o isolamento entre expositores e a
  autenticação administrativa.

### Problemas encontrados e como foram resolvidos
- **Docker Desktop parado:** iniciado para a validação.
- **Falha do `test_migrations` no PostgreSQL:** diagnosticada acima. **Não
  corrigida**, aguardando autorização.

### Pendências / próximos passos
- **Autorizar o ajuste do `test_migrations`** (excluir a tabela-marcador da
  comparação) e repetir a suíte no PostgreSQL.
- **Nova auditoria do Codex.**
- **Sem commit:** aguarda autorização.

## [F6.1] Ajuste do teste de migração para o PostgreSQL descartável — 2026-11-02

### O que foi implementado
Correção pontual, autorizada, em
`backend/tests/test_migrations.py::test_upgrade_cria_o_esquema_dos_modelos_e_downgrade_desfaz`.
Nenhum código de produção, modelo ou migração foi alterado.

- **Conjunto `_FORA_DO_ESQUEMA`** = `{"alembic_version", MARKER_TABLE}`:
  - o `alembic_version` já era desconsiderado;
  - `MARKER_TABLE` é importado de `tests/db_guard.py`, a mesma constante
    que a proteção usa.
- **As duas comparações do teste** passam a desconsiderar esse conjunto:
  as tabelas depois do `upgrade` e as que restam depois do
  `downgrade base`.
- **No PostgreSQL**, o teste agora também confere que a tabela-marcador
  sobrevive à migração.

### Decisões técnicas e por quê
- **Por que a falha acontecia:** a tabela-marcador
  (`expogo_disposable_test_marker`), criada pela proteção da F6.1, existe
  de propósito no banco descartável e não é um modelo. As duas comparações
  do teste falhavam por causa dela: a do `upgrade`, observada, e a do
  `downgrade`, porque o marcador continua lá depois do `downgrade base`.
- **Sem esconder outras tabelas:** só o marcador foi acrescentado à
  exclusão. Uma tabela inesperada qualquer continua fazendo o teste
  falhar, o que foi comprovado (ver abaixo).
- **Mesma constante da proteção:** se o nome do marcador mudar, teste e
  proteção mudam juntos.

### Como testar
- **SQLite:** `.venv\Scripts\python -m pytest tests/test_migrations.py`.
- **PostgreSQL descartável:** a mesma, com as variáveis do README do
  backend ("Testes").

### Resultados dos testes
- **Teste de migração isolado:** aprovado no PostgreSQL e no SQLite.
- **Prova de que não enfraqueceu:** com uma tabela `tabela_inesperada`
  criada no banco descartável, o teste **falhou** ("Extra items:
  'tabela_inesperada'"). A tabela foi removida em seguida.
- **Suíte completa no PostgreSQL descartável:** **337 aprovados, 0 falhas,
  5 pulados** (testes que usam um SQLite próprio).
- **Concorrência:** os 7 testes aprovados.
- **Suíte completa no SQLite:** 335 aprovados, 7 pulados (os de
  concorrência).
- `git diff --check` sem problemas.
- **Banco do painel:** o container `backend-db-1` ficou parado do início ao
  fim, e o volume `backend_expogo_admin_pg` não foi usado. O container
  descartável foi removido ao final.

### Problemas encontrados e como foram resolvidos
- **Segunda comparação:** só a primeira tinha falhado, mas a segunda
  (depois do `downgrade base`) falharia pelo mesmo motivo. As duas foram
  ajustadas da mesma forma.

### Pendências / próximos passos
- **Auditoria final do Codex** (somente leitura).
- **Sem commit:** aguarda autorização.

## [F6.1] Correções da segunda auditoria: permissão retirada e ordem das travas — 2026-11-02

### O que foi implementado
A segunda auditoria do Codex confirmou as correções da primeira e
encontrou dois problemas novos. Os dois foram corrigidos, e um terceiro,
ligado ao segundo, foi encontrado e corrigido durante o trabalho.

- **ALTO: convite antigo devolvia uma permissão retirada**
  (`backend/app/exhibitor_access.py`):
  - toda decisão de gestão sobre um vínculo fecha os convites pendentes
    daquele e-mail naquele espaço, com o vínculo travado: alterar
    permissões, suspender, reativar, revogar, revogar o acesso principal;
  - a emissão de convite trava o vínculo do destinatário antes de criar o
    convite;
  - a defesa adicional por data passou a usar a última decisão registrada
    no histórico (`exhibitor_membership_events`), no lugar das datas de
    suspensão e revogação.
- **MÉDIO: espera circular entre renovação e invalidação**
  (`backend/app/identity.py`, `backend/app/api_common.py`):
  - regra única de ordem: nenhuma escrita em `user_sessions` sem a conta
    travada antes;
  - `resolve_session` só lê; o último uso é gravado no fim da requisição
    (`touch_sessions`), depois da trava da conta;
  - renovação e revogação (uma ou todas) travam a conta primeiro;
  - deadlock, falha de serialização ou trava indisponível no PostgreSQL
    viram 409 `concurrent_change`, com a transação desfeita; os outros
    erros do banco não são mascarados.
- **Encontrado na correção** (`identity.py` e `exhibitor_access.py`): as
  travas da conta e do vínculo passaram de `FOR UPDATE` para
  `FOR NO KEY UPDATE`.
- **Documentação:** §11.4 de `docs/ExpoGo_F61_Identidade.md`, a
  documentação do módulo e as limitações.
- **Modelos e migração:** nenhuma mudança.

### Decisões técnicas e por quê
- **"A decisão mais recente prevalece", e não só para restrições.** Fechar
  os convites em toda decisão (inclusive em concessões e na reativação) é
  uma regra simples de auditar: um convite pendente reflete uma intenção
  anterior, e a decisão posterior do responsável a substitui. O
  fechamento é só daquele destinatário naquele espaço.
- **Trava do vínculo também na emissão do convite:** sem ela, um convite
  emitido ao mesmo tempo que a retirada da permissão podia ser criado
  depois do fechamento, sem ser fechado. Com a trava, um espera o outro.
- **Último uso no fim da requisição:** gravar `last_used_at` ao resolver a
  sessão travava a sessão antes da conta. Movê-lo para o fim (e travar a
  conta antes) fecha o ciclo, e o registro passou a ser no máximo uma vez
  por minuto por sessão, para não travar a conta em toda requisição.
- **`FOR NO KEY UPDATE`:** gravar uma linha com chave estrangeira para a
  conta faz o PostgreSQL tomar `FOR KEY SHARE` nela, o que conflita com
  `FOR UPDATE`. Duas requisições do mesmo responsável que gravam um evento
  e depois registram o último uso entravam em deadlock (comprovado:
  "deadlock detected" no log do PostgreSQL ao forçar `FOR UPDATE` só no
  teste). `FOR NO KEY UPDATE` serializa os mesmos caminhos entre si sem
  conflitar com as chaves estrangeiras.
- **409 só para conflitos transacionais conhecidos** (`40P01`, `40001`,
  `55P03`): pedem nova tentativa. Mapear qualquer erro do banco esconderia
  falhas reais.
- **Correção de afirmações anteriores:**
  - a entrada "Correções de segurança após a auditoria do Codex" dizia que
    nenhum caminho travava na ordem inversa. **Isso estava errado:**
    `resolve_session` gravava na sessão antes de a renovação travar a
    conta;
  - a entrada da validação no PostgreSQL dizia "nenhum deadlock". Isso
    valia só para os cenários testados, não como garantia geral;
  - a documentação foi corrigida, e as limitações agora dizem
    explicitamente que os testes não provam ausência de deadlock em todos
    os caminhos.

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest`.
- **PostgreSQL descartável:**
  `docker compose -p expogo_f61_test -f docker-compose.test.yml up -d`,
  com as variáveis `EXPOGO_TEST_ENV=1`,
  `EXPOGO_TEST_DB_CONFIRM=expogo_f61_test` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test`;
  depois `pytest` e `docker compose ... down`.

### Resultados dos testes
- **Novos em `tests/test_security_fixes.py`** (10, SQLite, todos
  aprovados):
  - retirar a permissão fecha o convite pendente;
  - o convite antigo é recusado depois da retirada, inclusive reaberto à
    força;
  - nova concessão depois da retirada (por convite novo e pela alteração
    direta);
  - a reativação fecha os convites pendentes;
  - a retirada num expositor preserva o outro e os convites de outro
    destinatário;
  - histórico das permissões;
  - sem autoelevação (convite antigo, convite de outra pessoa, rota do
    portal);
  - resolver a sessão não grava nada, e o último uso é registrado no fim;
  - conflito transacional vira 409, e outro erro do banco não é mascarado.
- **Novos em `tests/test_identity_concurrency.py`** (9, PostgreSQL, todos
  aprovados):
  - aceite do convite antigo × retirada da permissão (10 rodadas: a
    permissão termina sempre retirada);
  - renovação × redefinição de senha, × revogação global e × desativação
    (10 rodadas cada; nenhuma sessão da conta válida no fim);
  - resolver a sessão não segura trava (a redefinição conclui sem esperar,
    e a renovação seguinte é recusada);
  - ordem determinística das travas em três ordens (renovação, redefinição
    e último uso primeiro): a segunda transação espera exatamente no
    `SELECT ... FROM app_users ... FOR NO KEY UPDATE`, conferido em
    `pg_stat_activity`, e o estado final é conferido;
  - duas requisições simultâneas do responsável com evento e último uso
    (10 rodadas, as duas concluem).
- **PostgreSQL 17 descartável** (projeto `expogo_f61_test`, porta 55433,
  `tmpfs`, sem volume; o container `backend-db-1` ficou parado e o volume
  `backend_expogo_admin_pg` não foi usado):
  - os 16 testes de concorrência aprovados;
  - **suíte completa: 356 aprovados, 5 pulados, 0 falhas**;
  - testes de migração aprovados;
  - log do PostgreSQL: um único "deadlock detected", o da prova com
    `FOR UPDATE` forçado; a suíte não gerou nenhum.
- **SQLite:** **345 aprovados, 16 pulados** (os de concorrência), 0 falhas;
  testes de migração aprovados.
- `git diff --check` sem problemas. O Flutter não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Deadlock com `FOR UPDATE`:** encontrado durante a correção, comprovado
  e resolvido com `FOR NO KEY UPDATE` (ver decisões).
- **Erro no teste novo:** um teste usou como token o retorno da
  redefinição de senha (a conta). Corrigido no teste; não era defeito do
  código.

### Pendências / próximos passos
- **Terceira auditoria do Codex** (somente leitura).
- **Regra para código futuro:** toda gravação em sessões precisa travar a
  conta antes, e toda gravação em vínculos ou convites precisa travar o
  vínculo antes.
- **Sem commit:** aguarda autorização.

## [F6.1] Correções da quarta auditoria: confirmação antes da resposta e travas dos tokens — 2026-11-02

### O que foi implementado
A quarta auditoria do Codex considerou corrigidos os cinco problemas
anteriores e apontou dois novos. Os dois foram corrigidos.

- **ALTO: HTTP 2xx antes da confirmação** (`backend/app/api_common.py`):
  - a dependência de banco da API passou a ser
    `Depends(get_api_db, scope="function")`: o registro de último uso e o
    `commit` acontecem antes de a resposta ser enviada;
  - falhas nesses passos viram a resposta: 409 `concurrent_change` para
    conflitos transacionais reconhecidos, e erro (500) para o resto, sempre
    com rollback;
  - o mapeamento de conflitos vale também para falhas dentro do endpoint.
- **MÉDIO: espera circular entre redefinições** (`backend/app/identity.py`):
  - a ordem passou a ser **conta → tokens → sessões**;
  - o consumo de token descobre a conta só lendo, trava a conta e só então
    consome;
  - a emissão de token trava a conta antes de revogar os anteriores e criar
    o novo.
- **Uniformização** (`backend/app/exhibitor_access.py`): a trava do vínculo
  do destinatário na emissão de convite passou para `_create_invitation`.
  Agora vale também para o convite de acesso principal, e não só para o de
  funcionário.
- **Documentação:** §11.5 de `docs/ExpoGo_F61_Identidade.md`, com o mapa
  completo de travas, as exceções justificadas, o comportamento de
  confirmação e desfazimento, e as limitações.
- **Modelos e migração:** nenhuma mudança.

### Decisões técnicas e por quê
- **`scope="function"` em vez de confirmar dentro de cada endpoint:**
  corrige todas as rotas de uma vez, no único lugar onde a transação é
  aberta e fechada, sem repetir `commit` nos endpoints e sem risco de
  confirmar duas vezes.
  - Conferido no código do FastAPI 0.162 (`fastapi/routing.py`): a pilha
    `function` fecha depois do endpoint e antes de `await response(...)`;
    a `request`, depois.
  - As subdependências que usam a sessão não são geradoras, então a regra
    de escopo do FastAPI não as impede.
  - Os endpoints montam a resposta (dicionários) antes de a sessão fechar.
- **A conta como ponto único de sincronização dos tokens:** as transações
  passam a se encontrar primeiro na mesma linha (a conta), em vez de cada
  uma pegar um token diferente e depois disputar a conta. Isso vale para
  qualquer número de tokens e para emissão, consumo e invalidação, não só
  para o caso de dois tokens.
- **Painel administrativo não alterado:** `app/web.py` (F5.4) tem o mesmo
  padrão de confirmar depois da resposta. Fica fora do escopo autorizado e
  foi registrado nas limitações para correção própria.

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest`.
- **PostgreSQL descartável:**
  `docker compose -p expogo_f61_test -f docker-compose.test.yml up -d`,
  com as variáveis `EXPOGO_TEST_ENV=1`,
  `EXPOGO_TEST_DB_CONFIRM=expogo_f61_test` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test`;
  depois `pytest` e `docker compose ... down`.

### Resultados dos testes
- **Novos em `tests/test_security_fixes.py`** (8, ciclo real do FastAPI via
  `TestClient`, todos aprovados):
  - revogação global com `commit` falho responde 409, e não 204; geração
    inalterada e token válido; sem a falha, 204 e o token deixa de valer;
  - falha inesperada no `commit`: HTTP 500 e estado inalterado;
  - falha no registro de último uso vira a resposta (409);
  - alteração de permissões com `commit` falho: permissões, histórico e
    convite pendente intactos;
  - aceite de convite com `commit` falho: convite não consumido, nenhum
    vínculo criado, convite segue utilizável;
  - operações bem-sucedidas continuam gravando;
  - dois links válidos da mesma conta: um redefine, o outro é invalidado;
  - a emissão em série deixa um só link válido.
- **Novos em `tests/test_identity_concurrency.py`** (4, PostgreSQL, todos
  aprovados):
  - redefinições simultâneas com quatro links diferentes (10 rodadas): uma
    vence, as outras recebem `invalid_token`; geração +1, senha do
    vencedor, nenhum link restante, nenhuma sessão antiga;
  - emissão concorrente com redefinição (10 rodadas), com o estado final
    coerente;
  - ordem determinística das travas dos tokens (redefinição e emissão
    primeiro): a segunda transação espera na trava da conta
    (`pg_stat_activity`).
- **Prova da causa:** com o consumo de token na ordem antiga restaurado só
  no teste (plugin fora do repositório), o PostgreSQL registrou 3
  "deadlock detected" e o teste falhou; com a ordem nova, passa.
- **PostgreSQL 17 descartável** (porta 55433, `tmpfs`, sem volume; o
  container `backend-db-1` ficou parado e o volume `backend_expogo_admin_pg`
  não foi usado; o container de testes foi removido no fim):
  - os 20 testes de concorrência aprovados;
  - **suíte completa: 368 aprovados, 5 pulados, 0 falhas**, nenhum deadlock
    no log durante a suíte;
  - migrações aprovadas.
- **SQLite:** **353 aprovados, 20 pulados** (os de concorrência), 0 falhas;
  migrações aprovadas.
- `git diff --check` sem problemas. O Flutter não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Regressão pega pelo teste:** ao mover o `commit` para a finalização,
  uma falha transacional lançada **dentro** do endpoint deixou de virar 409.
  O mapeamento foi restaurado também no ponto do `yield`.
- **Achado no mapeamento ampliado:** o convite de acesso principal não
  travava o vínculo do destinatário. Uniformizado em `_create_invitation`.
- **Achado fora do escopo:** o painel administrativo confirma depois da
  resposta. Registrado, não alterado.

### Pendências / próximos passos
- **Quinta auditoria do Codex** (somente leitura).
- **Painel administrativo:** corrigir o momento da confirmação, em tarefa
  própria, se autorizado.
- **Sem commit:** aguarda autorização.

## [F6.1] Encerramento da fase e pendência do painel (F5.4) — 2026-11-02

### O que foi implementado
- **Encerramento:** a quinta auditoria independente do Codex aprovou a F6.1
  com ressalvas, sem bloqueadores. O commit isolado da fase foi
  autorizado.
- **Conteúdo do commit:**
  - identidade, autenticação, sessões e permissões das contas externas;
  - a migração `0010_identidade`;
  - os testes e a proteção do PostgreSQL descartável;
  - as correções das quatro auditorias;
  - a documentação (`docs/ExpoGo_F61_Identidade.md`);
  - as entradas deste log.
- **Ressalvas** (já registradas em `docs/ExpoGo_F61_Identidade.md`, §12):
  - provedor de e-mail real ainda inexistente;
  - portal com `Bearer`, sem cookie e CSRF;
  - a garantia contra deadlock depende da regra de ordem das travas.

### Decisões técnicas e por quê
- **Pendência separada, registrada como F5.4:** o painel administrativo
  (`backend/app/web.py`, `get_db`) confirma a transação depois de enviar a
  resposta, o mesmo defeito corrigido na API da F6.1. O Codex reproduziu um
  HTTP 303 de sucesso para a criação de uma edição cujo `commit` falhou.
  - A correção não entra neste commit: é de outra fase e não foi
    autorizada aqui.
  - Deve acontecer **antes** das funcionalidades administrativas da F6.2.

### Como testar
- Ver as entradas anteriores da F6.1 (SQLite e PostgreSQL descartável).

### Resultados dos testes
- **Última validação** (entrada anterior):
  - PostgreSQL descartável: 368 aprovados, 5 pulados, 0 falhas;
  - SQLite: 353 aprovados, 20 pulados, 0 falhas.

### Problemas encontrados e como foram resolvidos
- Nenhum nesta etapa.

### Pendências / próximos passos
- **F5.4: corrigir a confirmação transacional tardia no painel
  administrativo.** O 303 de sucesso não pode sair antes do `commit`.
  Obrigatória antes das funcionalidades administrativas da F6.2.
- **Provedor real de e-mail:** antes da disponibilização pública.
- **F6.2:** só depois da pendência acima.

## [F5.4] Correção: painel administrativo confirma a transação antes de responder — 2026-11-02

### O que foi implementado
Pendência registrada no encerramento da F6.1, apontada pelo Codex na
auditoria daquela fase.

- **O problema:** o painel administrativo (F5.4) respondia antes de
  confirmar a transação. O Codex reproduziu um HTTP 303 de sucesso para a
  criação de uma edição cujo `commit` falhou, sem nada gravado.
- **Correção** (`backend/app/web.py`): a dependência de banco do painel
  passou a ser `Db = Annotated[Session, Depends(get_db, scope="function")]`,
  com uma explicação em `get_db`. Nenhuma outra linha de código de produção
  mudou.
- **Testes:** `backend/tests/test_panel_transactions.py`, 7 testes novos.

### Decisões técnicas e por quê
- **Causa:** `get_db` usa `session_scope` (confirma no fim, desfaz em erro)
  numa dependência com `yield`. No FastAPI 0.162, o escopo padrão
  (`"request"`) só encerra essas dependências **depois** de enviar a
  resposta (`fastapi/routing.py`). O redirecionamento de sucesso já tinha
  saído quando o `commit` falhava.
- **Por que `scope="function"` serve aqui** (avaliado no painel, e não só
  copiado da F6.1):
  - **Rotas afetadas:** `Db` vem de `web.py` e é usado por todas as rotas
    do painel (`web`, `web_revision`, `web_import`, `web_positions`,
    `web_graph`, `web_routes`): login, edições (criar, renomear, mudar
    estado, duplicar), plantas, estandes, expositores, importações,
    posições, cópia do grafo, alinhamento, nó de chegada e validação de
    rotas. Uma única declaração corrige todas.
  - **Dependências:** a única que usa `Db` é `current_admin`, que não é
    geradora. Por isso a regra do FastAPI (uma dependência geradora de
    escopo `"request"` não pode depender de uma `"function"`) não se
    aplica.
  - **Nenhuma confirmação no meio da requisição:** nenhuma rota chama
    `commit()` explicitamente; só `session_scope`, uma vez.
  - **Respostas:** as páginas são renderizadas dentro da rota (o template é
    montado ao criar a resposta), e os redirecionamentos não usam o banco.
    O `FileResponse` da planta lê o arquivo do disco, não do banco, depois
    da rota. A fábrica de sessões já usa `expire_on_commit=False`.
  - **CSRF e autenticação:** não mudaram. Um CSRF inválido ou uma sessão
    ausente lançam exceção antes de qualquer gravação, e `session_scope`
    desfaz a transação.
  - **Login errado:** devolve a página (não lança exceção), então o
    registro da falha (limite de tentativas) continua sendo confirmado.
- **Falha no `commit`:** a transação é desfeita e o erro segue como 500.
  Como o `SessionMiddleware` não chega a enviar a resposta, o cookie não é
  atualizado: nem a mensagem de sucesso nem o login ficam gravados. O
  painel não tem página própria para esse erro; a resposta é a página
  genérica de erro do servidor.
- **`session_scope` não foi alterado:** a linha de comando também o usa.

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest tests/test_panel_transactions.py`
  (e a suíte completa).
- **PostgreSQL descartável:** como nas entradas da F6.1 (container
  `expogo_f61_test`, porta 55433).

### Resultados dos testes
- **`tests/test_panel_transactions.py`** (7, todos aprovados no SQLite e no
  PostgreSQL), pelo ciclo HTTP real do painel (login com CSRF,
  formulários, redirecionamentos), conferindo a resposta e o estado
  gravado:
  - criação de edição com `commit` bem-sucedido: 303 e a edição gravada;
  - criação de edição com `commit` falho: 500, sem redirecionamento,
    nenhuma edição gravada, sem a mensagem de sucesso;
  - renomear com `commit` falho: 500, nome anterior preservado; sem a
    falha, 303 e o nome novo gravado;
  - duplicação com `commit` falho: 500, nenhuma edição nem revisão nova;
  - login com `commit` falho: 500, sem sessão de administrador e sem data
    de último acesso gravada;
  - CSRF ausente ou errado (403) e sem login (303 para o login) continuam
    valendo, sem tentar confirmar nada;
  - login errado continua registrando a falha.
- **Prova:** com a declaração antiga restaurada por um instante, os 4
  testes de `commit` falho **falharam** (o defeito aparece). A correção foi
  recolocada em seguida e conferida.
- **Suítes completas:**
  - SQLite: **360 aprovados, 20 pulados**, 0 falhas;
  - PostgreSQL descartável: **375 aprovados, 5 pulados**, 0 falhas;
  - migrações aprovadas.

  O container de testes foi removido no fim; o banco do painel
  (`backend-db-1`) ficou parado e o volume dele não foi usado.
- `git diff --check` sem problemas. O Flutter e a API da F6.1 não foram
  alterados.

### Problemas encontrados e como foram resolvidos
- **Cópia de segurança na prova:** a primeira tentativa de copiar
  `web.py` falhou por permissão e não deixou arquivo. A cópia usada ficou na
  pasta temporária do usuário e foi apagada depois de restaurar o arquivo.

### Pendências / próximos passos
- **Auditoria do Codex** desta correção (somente leitura).
- **Página de erro do painel:** uma página própria para "não foi possível
  salvar, tente de novo" (em vez da genérica) seria uma melhoria de
  interface, não uma correção; fica para quando for pedida.
- **Arquivos de planta:** se o `commit` falhar depois do envio de uma
  planta, o arquivo gravado no armazenamento fica sem registro (comportamento
  anterior, sem efeito no banco; o armazenamento é endereçado pelo hash).
- **Sem commit:** aguarda autorização.

## [F6.2 / E1] Serviços administrativos dos espaços dos expositores — 2026-11-02

### O que foi implementado
Primeira etapa da F6.2 (habilitação e gestão de acesso dos expositores da
ABCasa). Só serviços e linha de comando, sem telas e sem rotas novas.
Detalhes em `docs/ExpoGo_F62_Acesso_Expositores.md`.

- **Histórico administrativo** (D2): modelo `ExhibitorSpaceEvent` e
  migração `0011_historico_espacos` (só acrescenta).
  - Eventos de criação, associação, desassociação, habilitação, suspensão,
    reabilitação, emissão e reemissão de convite, revogação de convite e
    revogação do acesso principal.
  - Sempre com o administrador, na mesma transação, sem tokens.
- **`backend/app/exhibitor_access.py`:**
  - trava do espaço (`_lock_space`) como primeira trava das ações do
    administrador;
  - edição arquivada só leitura;
  - revisão editável para associar e desassociar;
  - convite de acesso principal único por espaço (D3);
  - `revoke_owner_invitation` (revogação de convite pelo administrador);
  - `unlink_exhibitor`.
- **`backend/app/exhibitors.py`:** `remove_exhibitor` recusa o cadastro
  associado com erro de domínio. Antes, o painel respondia 500 por
  violação de chave estrangeira.
- **`backend/app/space_overview.py`** (novo): consultas da lista e do
  detalhe dos espaços, associações, equipe, convite pendente (sem token) e
  histórico, isoladas por edição.
- **`backend/app/api_exhibitors.py`:** o login no portal exige o acesso
  principal ativo num espaço **ativo** (D6).
- **`backend/app/cli.py`:**
  - comandos novos `space-unlink`, `space-revoke-invite` e `space-show`;
  - `space-list` mais completo;
  - `space-enable` e `space-suspend` avisam quando nada mudou.
- **Documentação:** `docs/ExpoGo_F62_Acesso_Expositores.md` (novo) e o
  README do backend.

### Decisões técnicas e por quê
- **Espaço como primeira trava:** dois administradores agindo sobre o mesmo
  espaço ficam em série. A ordem global vira espaço → vínculo → convites →
  histórico (→ conta → sessões). Nenhum caminho trava o espaço depois de
  outra coisa; o aceite de convite só lê o espaço.
- **Conferir o acesso principal depois das travas:** a emissão revoga os
  pendentes e só então confere se já há responsável, com o estado
  confirmado. Um aceite concorrente ou termina antes (e a emissão é
  recusada) ou encontra o convite revogado.
- **Revogar convites de qualquer e-mail na emissão (D3):** é o que garante
  "um pendente por espaço". Os convites de funcionário de outros e-mails
  não são tocados.
- **Dados publicados:** só o que o modelo já tem foi usado, sem estados
  novos.
  - `is_editable` (revisão em rascunho de edição em rascunho ou em teste)
    vale para associar e desassociar;
  - edição arquivada bloqueia as ações sobre o espaço;
  - os estados `publicada` e `substituida` de revisão existem, mas nenhum
    código os atribui ainda.
- **Associação já copiada:** desassociar é recusado (`link_copied`), porque
  apagar a linha quebraria a referência da cópia. É a única parte com
  risco de perda de rastreabilidade, e foi resolvida recusando.
- **Histórico sem chave estrangeira para o cadastro:** guarda id, nome e
  código, para continuar legível se o cadastro desassociado for removido.
- **Cópias automáticas de revisão sem evento:** não são ação do
  administrador e já têm `copied_from_id`.
- **Teste da F6.1 ajustado:** com a D3, "dois convites de acesso principal
  pendentes" não se alcança mais pelos serviços. O teste de concorrência
  passou a montá-los direto no banco, para continuar provando o índice
  parcial de um responsável ativo (a última defesa).

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest`.
- **PostgreSQL descartável:**
  `docker compose -p expogo_f61_test -f docker-compose.test.yml up -d`,
  com as variáveis `EXPOGO_TEST_ENV=1`,
  `EXPOGO_TEST_DB_CONFIRM=expogo_f61_test` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_test@127.0.0.1:55433/expogo_f61_test`;
  depois `pytest` e `docker compose ... down`.

### Resultados dos testes
- **`tests/test_space_admin.py`** (23 novos, aprovados no SQLite e no
  PostgreSQL):
  - histórico e desfazimento;
  - convite único, reemissão, revogação e expiração;
  - convites de funcionário intactos;
  - revogação pelo administrador (idempotente, já aceito, outro espaço);
  - associação e desassociação;
  - revisão não editável e edição arquivada;
  - associação copiada;
  - remoção de cadastro associado (serviço e painel, sem 500);
  - consultas isoladas e sem token;
  - login no portal com espaço suspenso, com vários espaços e para
    funcionário.
- **`tests/test_space_admin_concurrency.py`** (3 novos, PostgreSQL, 10
  rodadas cada, estado final conferido):
  - quatro administradores emitindo ao mesmo tempo;
  - emissão × aceite;
  - revogação × aceite.
- **CLI** (+2): histórico com o administrador; sem administrador, nada é
  registrado.
- **Migração `0011`** (+1): `upgrade` e `downgrade`, chaves estrangeiras,
  administrador obrigatório, nenhuma coluna de token.
- **Suítes completas:**
  - **PostgreSQL descartável:** 401 aprovados, 8 pulados, 0 falhas, nenhum
    deadlock no log durante a suíte. A primeira rodada teve 1 falha: o
    teste da F6.1 descrito acima, que esperava o comportamento anterior à
    D3; ajustado e aprovado;
  - **SQLite:** 386 aprovados, 23 pulados (os de concorrência), 0 falhas.
- **Banco do painel:** o container `backend-db-1` ficou parado, e o volume
  dele não foi usado. O Docker Desktop já estava aberto (nada foi
  iniciado); o container de testes foi removido no fim.
- `git diff --check` sem problemas. O Flutter não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Teste da F6.1 incompatível com a D3:** ajustado, sem relaxar o que
  ele prova (ver decisões).
- **Patch da linha de comando:** o primeiro script de alteração não
  encaixou num trecho e não gravou nada (a gravação era só no fim);
  refeito a partir de um arquivo.

### Pendências / próximos passos
- **E2:** entrega do convite pelo link manual (D1); SMTP real antes da
  produção.
- **E3 e E4:** telas de consulta e de ações no painel.
- **E5:** validação final e documentação da fase.
- **Auditoria do Codex** da E1 (somente leitura).
- **Sem commit:** aguarda autorização.

## [F6.2 / E1] Correções da revisão: edição arquivada, autoria na CLI e conflitos — 2026-11-02

### O que foi implementado
Uma revisão técnica da E1, feita pelo Claude Opus e portanto não
independente (é o implementador), apontou dois achados médios e quatro
baixos. Todos foram tratados antes do commit. A E1 continua **pendente de
auditoria retroativa do Codex**. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §2.12.

- **M1: edição arquivada só leitura também para o expositor.**
  - Convites não são aceitos.
  - A gestão da equipe pelo portal é recusada (409 `edition_archived`),
    com as consultas mantidas.
  - `authz.exhibitor_context(writable=...)`, `require_exhibitor(writable=...)`,
    `TeamWriter` nas rotas que alteram dados, e `_require_team_manager`
    com a edição.
  - Nada é apagado.
- **M2: autoria na linha de comando.** Os comandos que alteram dados pedem
  a senha do administrador no terminal (sem eco), conferida por
  `admins.authenticate` com o limite de tentativas do painel.
- **B1:** associar e remover cadastro travam o cadastro (ficam em série); a
  violação de integridade restante vira erro de domínio.
- **B2:** a associação a desfazer é travada com `FOR UPDATE`, e a violação
  de chave estrangeira vira `link_copied` (caso documentado, hoje
  inalcançável).
- **B3:** revogar o acesso principal ou suspender o espaço encerra as
  sessões de portal da conta sem nenhum espaço ativo.
- **B4:** comportamento documentado e coberto por teste.

### Decisões técnicas e por quê
- **`FOR SHARE` na edição:** basta para pôr em série o arquivamento (que
  grava a edição) com as operações que conferem a edição, sem que essas
  operações se bloqueiem entre si. A edição é travada sempre antes de
  vínculos e convites, e o arquivamento só trava a edição: não há ciclo.
- **Consulta continua em edição arquivada:** "só leitura" pede bloquear as
  alterações, não a leitura. Por isso a rota distingue `TeamManager`
  (consulta) de `TeamWriter` (alteração).
- **Senha na linha de comando com o mecanismo do painel:** reaproveita o
  Argon2id, o `authenticate` e o `login_attempts`, sem senha em argumento e
  sem decisão arquitetural nova. A conferência acontece numa transação
  própria antes do comando, para que a falha conte no limite mesmo com o
  comando recusado.
- **Travar o cadastro, e não só traduzir o erro:** com o cadastro travado,
  as duas operações ficam em série e a segunda vê o resultado da primeira
  (mensagem clara). A tradução da violação de integridade fica como última
  defesa.
- **Mesma regra de portal para revogação e suspensão:** a sessão de portal
  vale enquanto a conta for o acesso principal de algum espaço **ativo**,
  igual ao login (D6).

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest`.
- **PostgreSQL descartável:** como nas entradas anteriores (projeto
  `expogo_f61_test`, porta 55433).

### Resultados dos testes
- **Novos:**
  - `test_space_admin.py` (+7): M1 (aceite; gestão da equipe com consulta
    mantida; serviços; outra edição não afetada), B3 (dois casos) e B4;
  - `test_space_admin_concurrency.py` (+3, PostgreSQL, 10 rodadas):
    associação simultânea do mesmo cadastro, remoção × associação,
    arquivamento × aceite, com o estado final conferido;
  - `test_identity_cli.py` (+3): senha errada, bloqueio, consultas sem
    senha.
- **Ajustados:**
  - `test_identity_cli.py`: o auxiliar `run` passa a fornecer a senha pelo
    "terminal" simulado;
  - `test_exhibitor_access.py::test_suspensao_do_expositor_bloqueia_tudo`:
    o responsável cujo único espaço foi suspenso agora recebe 401 (sessão
    de portal encerrada, B3), e não 403; o funcionário continua com 403.
- **Suítes completas:**
  - PostgreSQL descartável: **411 aprovados, 11 pulados, 0 falhas**, sem
    nenhum deadlock no log;
  - SQLite: **396 aprovados, 26 pulados, 0 falhas**.
- **Banco do painel:** o container `backend-db-1` ficou parado, e o volume
  dele não foi usado. O container de testes foi removido no fim.
- `git diff --check` sem problemas. O Flutter não foi alterado.

### Problemas encontrados e como foram resolvidos
- **Script da CLI com aspas escapadas:** o script de alteração tinha aspas
  escapadas por engano e não compilava; corrigido antes de rodar, sem
  efeito nos arquivos.
- **Teste novo de remoção × associação:** lia o id de um objeto já
  removido; corrigido guardando o id antes da disputa.

### Pendências / próximos passos
- **Auditoria retroativa do Codex** da E1 inteira, incluindo esta revisão.
- **E2 a E5** não iniciadas.
- **Sem commit:** aguarda autorização.

## [F6.2 / E2] Entrega manual segura do convite de acesso principal — 2026-11-02

### O que foi implementado
Entrega do convite inicial ao responsável pelo expositor sem depender de
SMTP, só pela linha de comando. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §3.

- **`ManualDelivery`** (`backend/app/mailer.py`): um carteiro de uma
  operação, que só aceita o convite de **acesso principal**, guarda em
  memória e entrega **uma vez**. Junto vem `DeliveryChannel`
  (`email`/`manual`), declarado por todos os carteiros.
- **`space-invite-owner --manual`** (`backend/app/cli.py`): mostra o
  convite gerado (não enviado), a validade, o código e o link (com
  `EXPOGO_INVITE_BASE_URL`, token no fragmento).
  - Mensagens corrigidas: "gerado", "não enviado" e "enviado por e-mail"
    só quando há envio.
  - A saída de todos os comandos passou a ser impressa só depois da
    confirmação da transação.
- **Histórico:** coluna `exhibitor_space_events.delivery` (migração
  `0012_canal_do_convite`, só acrescenta), preenchida nos eventos de
  emissão e reemissão.
- **`backend/app/config.py`:** `invite_base_url` opcional e validada
  (https, ou http só em localhost; sem consulta nem fragmento).
- **Documentação:** §3 da F6.2 e o README do backend.

### Decisões técnicas e por quê
- **Um carteiro novo, e não mudar o serviço para devolver o token:** os
  serviços, as regras, as travas e a concorrência da E1 ficaram iguais, e o
  SMTP futuro é só outro carteiro no mesmo protocolo. O token continua
  existindo só dentro da mensagem.
- **Uma única mensagem, só de acesso principal:** se o carteiro manual
  chegasse a outro fluxo (funcionário, verificação, recuperação), ele
  falha em vez de expor um token (D-D).
- **Imprimir depois da confirmação:** sem isso, um código poderia aparecer
  para um convite que nunca chegou a existir (transação desfeita). A
  mudança vale para todos os comandos.
- **Token no fragmento da URL:** o fragmento não é enviado ao servidor, então
  não aparece em logs de acesso nem no `Referer`.
- **Nenhum atalho de verificação de e-mail (D-A):** um código entregue pelo
  administrador não prova que a pessoa controla a caixa de e-mail.

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest tests/test_invite_manual.py`
  (e a suíte completa).
- **PostgreSQL descartável:** como nas entradas anteriores.

### Resultados dos testes
- **`tests/test_invite_manual.py`** (17 novos, aprovados):
  - entrega única;
  - só convite de acesso principal;
  - código mostrado uma vez, sem dizer "enviado";
  - só o hash no banco e o canal no histórico;
  - nenhum token no histórico nem nas consultas;
  - link com token no fragmento;
  - URL base validada;
  - sem canal, nada gerado;
  - senha errada sem código;
  - nenhum código se a confirmação falhar;
  - aceite pela conta certa e recusa da errada, com uso único;
  - reemissão, revogação e expiração;
  - canal `email` com provedor;
  - entrega manual recusada para funcionário.
- **Migração `0012`** (+1): `upgrade` e `downgrade` preservando os eventos.
- **Suítes completas:**
  - PostgreSQL descartável: **419 aprovados, 21 pulados, 0 falhas**,
    nenhum deadlock;
  - SQLite: **414 aprovados, 26 pulados, 0 falhas**.
- **Banco do painel:** o container `backend-db-1` ficou parado. O Docker
  Desktop já estava aberto (nada foi iniciado); o container de testes foi
  removido no fim.
- `git diff --check` sem problemas. O Flutter, o portal e as telas não
  foram alterados.

### Problemas encontrados e como foram resolvidos
- Nenhum.

### Pendências / próximos passos
- **SMTP real** antes de disponibilizar o fluxo aos expositores (D-A): sem
  ele, o cadastro e a verificação do responsável respondem 503.
- **E3 e E4:** telas do painel (na E4, código só na resposta do `POST`,
  com `no-store` e nunca em flash).
- **Auditoria retroativa do Codex:** a E1 (com a revisão) e a E2.
- **Sem commit:** aguarda autorização.

## [F6.2 / E3] Telas de consulta do acesso dos expositores no painel — 2026-11-02

### O que foi implementado
Telas **só de consulta** do painel global para os espaços de acesso dos
expositores da ABCasa. Detalhes em `docs/ExpoGo_F62_Acesso_Expositores.md`
§4.

- **`backend/app/space_overview.py`:**
  - `list_spaces` reescrita com consultas agrupadas pela edição (mesmo
    contrato e semântica);
  - novas: `access_overview` (contadores, busca e filtro), `menu_counts`
    (consulta agregada) e `invitation_history` (situação calculada na
    hora);
  - `EventView.delivery` e as datas do espaço em `SpaceDetail`.
- **`backend/app/web_spaces.py`** (novo): `GET /admin/edicoes/{id}/acessos`
  e `GET /admin/edicoes/{id}/acessos/{public_id}`, só para o administrador
  logado, com 404 fora da edição e `Cache-Control: no-store`.
- **Telas:** `templates/spaces_list.html` e `templates/space_detail.html`
  (novos).
- **Menu:** item "Acesso dos expositores" no grupo "Feira"
  (`navigation.py`), com a contagem e um alerta.
- **Ligação e estilo:** `main.py` inclui o roteador; ícone `i-key`
  (`_icons.html`); selos de situação (`admin.css`).

### Decisões técnicas e por quê
- **Agrupar pela edição** (em vez de espaço a espaço): o número de
  consultas não depende do número de espaços. Os resumos usam joins pela
  edição, e não listas enormes de ids (`IN`).
- **Contadores e filtro sobre o mesmo resultado:** os números do topo
  (edição inteira) e o "x de y" da tabela não divergem.
- **"Convite pendente" nos contadores** conta só os ainda válidos. O
  expirado aparece na tabela como "Expirado". A situação é calculada na
  hora, sem gravar nada.
- **Campos novos com valor padrão nas classes de resultado:** o contrato
  da E1 continua valendo (a linha de comando e os testes anteriores não
  mudaram).
- **Teste de custo pela diferença para a visão geral da edição:** o menu
  da F5.4 tem um N+1 preexistente por cadastro. Comparar a página de
  acessos com uma página da F5.4 isola o custo próprio da E3.

### Como testar
- **SQLite:** `cd backend` e `.venv\Scripts\python -m pytest tests/test_web_spaces.py -s`
  (mostra a medição de consultas).
- **PostgreSQL descartável:** como nas entradas anteriores.

### Resultados dos testes
- **`tests/test_web_spaces.py`** (12 novos, aprovados no SQLite e no
  PostgreSQL):
  - autenticação e isolamento;
  - sem rotas de alteração;
  - contadores e estados; busca e filtro;
  - convite expirado; detalhe completo;
  - nenhum token ou hash no HTML;
  - edição arquivada;
  - menu;
  - custo constante;
  - equivalência com o resumo espaço a espaço.
- **Medição:** o serviço da lista faz **8 consultas com 3 e com 52
  espaços**; a página de acessos custa **3 consultas a mais** que a visão
  geral da edição, nos dois casos.
- **Suítes completas:**
  - PostgreSQL descartável: **431 aprovados, 21 pulados, 0 falhas**,
    nenhum deadlock;
  - SQLite: **426 aprovados, 26 pulados, 0 falhas**.
- **Banco do painel:** o container `backend-db-1` ficou parado. O Docker
  Desktop já estava aberto; o container de testes foi removido no fim.
- `git diff --check` sem problemas. O Flutter, o portal e as APIs externas
  não foram alterados.

### Problemas encontrados e como foram resolvidos
- **N+1 preexistente no menu lateral (F5.4):**
  `editions.publication_issues` (`editions.py:155`) carrega os estandes
  cadastro a cadastro. A visão geral da edição vai de 13 para 62 consultas
  com 1 e com 50 cadastros. Fica registrado com uma solução proporcional
  proposta (`selectinload`), **não implementada**: é código da F5.4 e
  precisa de autorização.
- **Template:** o Jinja não tem o filtro `extract` (corrigido com um laço),
  e o `set` fora dos blocos foi movido para dentro do bloco.
- **Testes:** a primeira medição de custo comparava estados diferentes da
  sessão (recarga da edição) e depois incluía o N+1 preexistente.
  Corrigida para comparar o mesmo estado e isolar o custo da E3.

### Pendências / próximos passos
- **E4:** ações no painel.
- **N+1 do menu da F5.4:** correção com autorização própria.
- **Auditoria retroativa do Codex:** a E1 (com a revisão), a E2 e a E3.
- **Sem commit:** aguarda autorização.

## [F5.4 / Correção] Consultas agrupadas nas pendências de publicação (N+1) — 2026-11-02

### O que foi implementado
Correção isolada de desempenho no painel da F5.4, achada na medição da
F6.2/E3. Feita depois do commit da E3 (`6682a5b`) e **ainda sem commit**.

- **`backend/app/editions.py`:** nova `load_stand_links(revision)`. Ela
  carrega de uma vez os vínculos expositor ↔ estande da revisão, nos dois
  sentidos (`Exhibitor.stands` e `Stand.exhibitors`), com `selectinload`.
  `publication_issues` chama essa função antes de percorrer os vínculos.
- **`backend/app/navigation.py`** (menu lateral) e
  **`backend/app/overview.py`** (visão geral): chamam a mesma função antes
  de percorrer `s.exhibitors`. Os dois percorrem esses vínculos antes de
  calcular as pendências; sem isso, o N+1 continuaria neles.
- **`backend/tests/test_publication_queries.py`** (novo, 4 testes).
- **Documentação:** seção "Custo das pendências de publicação" no
  `backend/README.md` e uma nota de atualização em
  `docs/ExpoGo_F62_Acesso_Expositores.md` §4.4 e §4.6.

### Decisões técnicas e por quê
- **Pré-carregar, sem reescrever as regras:** as pendências continuam
  calculadas pelo mesmo código Python, sobre as mesmas coleções. Só muda
  como elas são carregadas. Contagens em SQL seriam mais rápidas, mas
  reescreveriam as regras e poderiam ignorar alterações ainda não
  gravadas na sessão.
- **Carregar os dois lados do vínculo:** o N+1 medido na E3 era
  `e.stands` (um por cadastro). Com estandes cadastrados, aparece o mesmo
  problema em `s.exhibitors` (um por estande), no menu, na visão geral e
  em `arrival.navigation_blockers`.
- **Coleções já carregadas não são recarregadas:** a função não faz nada
  se todos os vínculos já estão na sessão. Por isso chamá-la no menu, na
  visão geral e nas pendências não repete consultas. O `selectinload` não
  sobrescreve coleções já carregadas, inclusive com alterações ainda não
  gravadas.
- **Fora do escopo** (sem mudança): outras telas que percorrem
  `revision.stands`, como posições e rotas. Elas não foram medidas nesta
  correção.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_publication_queries.py -s`
  (mostra a medição).
- **PostgreSQL descartável:** como nas entradas anteriores
  (`docker-compose.test.yml`, projeto `expogo_f61_test`).

### Resultados dos testes
- **`tests/test_publication_queries.py`** (4 testes, aprovados no SQLite e
  no PostgreSQL):
  - **resultados iguais com e sem a carga agrupada:** pendências, visão
    geral, menu e o HTML de quatro páginas, com casos variados e mais 30
    cadastros e 30 estandes;
  - **alteração ainda não gravada respeitada;**
  - **custo constante:** 5 e 125 cadastros (4 e 124 estandes);
  - **publicação continua bloqueada.**
- **Medição antes da correção** (2, 50 e 200 cadastros, com o mesmo número
  de estandes):
  - `publication_issues`: 9, 105 e 405 consultas;
  - visão geral: 16, 112 e 412;
  - acessos: 15, 111 e 411;
  - expositores: 14, 110 e 410.
- **Medição depois:** 9, 16, 15 e 14 consultas, iguais nos três tamanhos.
  Pelo teste, com 5 e com 125 cadastros: `[9, 17, 14, 15]` →
  `[9, 17, 14, 15]` (pendências, visão geral, expositores e acessos), no
  SQLite e no PostgreSQL.
- **Suítes completas:**
  - SQLite: **430 aprovados, 26 pulados, 0 falhas**;
  - PostgreSQL descartável: **435 aprovados, 21 pulados, 0 falhas**.
- **Bancos e ambiente:** nenhum banco real acessado. O container de testes
  foi removido no fim; `backend-db-1` não foi tocado.

### Problemas encontrados e como foram resolvidos
- **A primeira versão não reduzia nada:**
  - os objetos pré-carregados eram descartados, porque o mapa de
    identidades do SQLAlchemy só guarda referências fracas;
  - depois, `revision.exhibitors` voltava a buscar instâncias sem os
    vínculos;
  - a correção foi carregar primeiro as coleções da revisão, que mantêm
    referências fortes aos objetos.
- **O menu continuava linear:** ele percorre `s.exhibitors` antes de
  calcular as pendências. A mesma função foi chamada nele e na visão geral.
- **Comparação da visão geral entre sessões:** a miniatura do mapa guarda
  a planta (objeto do banco), que só se compara por identidade. O teste
  compara pelo id.

### Pendências / próximos passos
- **Commit desta correção:** aguarda autorização, separado da E3.
- **Auditoria retroativa do Codex** continua pendente para a E1, a E2 e a
  E3. Esta correção também entra na lista.
- **E4 não iniciada.**

## [F6.2 / E4.1] Criação de espaços e associações pelo painel — 2026-11-02

### O que foi implementado
Primeira subetapa das ações administrativas no painel. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §5. **Sem commit**; pendente de
auditoria retroativa independente do Codex.

- **`backend/app/web_spaces.py`:**
  - três rotas `POST`: criar espaço (com associação opcional na mesma
    transação), associar e desfazer associação (com confirmação);
  - tratamento comum `_attempt`: confirma antes de responder; em qualquer
    erro, desfaz tudo antes de responder;
  - auxiliares `_current_exhibitor` (cadastro da revisão atual),
    `_space_or_404` e `_current_revision` (revisão atual editável, D7).
- **`backend/app/exhibitor_access.py`:** `create_space` trava a edição
  (`FOR SHARE`, `_lock_open_edition`) antes de criar (D4).
  `_require_open_edition` passou a usar o mesmo auxiliar, sem mudança de
  comportamento.
- **Telas:**
  - `spaces_list.html`: card "Novo espaço";
  - `space_detail.html`: associar e desfazer associação;
  - `admin.css`: estilo dos formulários e da caixa de confirmação.
- **Testes:**
  - `tests/test_web_space_actions.py` (novo);
  - `tests/test_web_space_actions_concurrency.py` (novo, PostgreSQL);
  - ajuste de um teste da E3 em `tests/test_web_spaces.py`.

### Decisões técnicas e por quê
- **Rollback explícito em todo erro:** a dependência `Db` do painel
  confirma quando a rota termina sem exceção. As rotas da F5.4 capturam o
  erro e redirecionam, o que é seguro porque aqueles serviços validam
  antes de gravar. Os serviços da E1 podem ter gravado algo antes de
  recusar (ex.: o espaço criado antes de a associação falhar). Por isso
  `_attempt` desfaz antes de qualquer resposta de erro.
- **Só conflitos reconhecidos viram mensagem:**
  - viram mensagem: deadlock, serialização, trava indisponível
    (reaproveitando `api_common._is_retryable`), unicidade e chave
    estrangeira;
  - continuam sendo 500, já desfeitos: outras violações de integridade,
    erros inesperados do banco e erros de programação.
- **Trava da edição na criação (D4):** a chave estrangeira leva só
  `FOR KEY SHARE`, que não espera a gravação do estado da edição. O
  `FOR SHARE` espera, e o estado é relido do banco, não do objeto em
  memória.
- **Teste de concorrência determinístico:** em vez de sortear a ordem,
  cada teste segura a primeira transação e confirma em `pg_locks` que a
  segunda está esperando. Assim as duas ordens ficam provadas.
- **Confirmação no servidor (D6)** e **revisão atual (D7):** conferidas
  na rota antes de chamar o serviço. As regras da E1 continuam só nos
  serviços.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_web_space_actions.py tests/test_web_spaces.py`.
- **PostgreSQL descartável:** como nas entradas anteriores
  (`docker-compose.test.yml`, projeto `expogo_f61_test`), incluindo
  `tests/test_web_space_actions_concurrency.py`.

### Resultados dos testes
- **`test_web_space_actions.py`:** 28 casos, aprovados no SQLite e no
  PostgreSQL. Cobrem:
  - login obrigatório e CSRF (ausente e inválido);
  - isolamento entre edições;
  - revisão não editável e cadastro de revisão incorreta;
  - associação duplicada e associação copiada;
  - confirmação ausente;
  - falha de commit;
  - rollback de operações parcialmente executadas;
  - deadlock e serialização;
  - edição arquivada.
- **`test_web_space_actions_concurrency.py`:** 3 testes, aprovados no
  PostgreSQL:
  - criação × arquivamento, nas duas ordens;
  - duas criações simultâneas com o mesmo cadastro (5 rodadas, nenhum
    espaço órfão).
- **Verificação inversa:**
  - sem o `rollback` do erro de domínio, 6 testes falham;
  - com a `create_space` anterior, os 2 testes da D4 falham (nenhuma
    transação esperava a outra);
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **466 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **458 aprovados, 29 pulados, 0 falhas**.
- **Regressão:** E1, E2, E3 (incluindo o custo constante de consultas) e
  a correção N+1 da F5.4 continuam aprovadas.
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim; `backend-db-1` não foi tocado.

### Problemas encontrados e como foram resolvidos
- **Template da lista:** o card novo usava `c` antes do
  `{% set c = data.counts %}`. Corrigido para `data.counts.total`.
- **Teste de falha de commit:** o auxiliar de POST buscava o token CSRF
  com `setdefault`, que avalia o GET mesmo quando o token já foi passado.
  Esse GET consumia a falha armada. Trocado por uma verificação explícita.
- **Teste de concorrência pelo painel:** as threads liam `w.edition.id` de
  um objeto expirado e recarregavam o objeto pela mesma sessão do teste ao
  mesmo tempo. Os ids passaram a ser calculados antes das threads.

### Pendências / próximos passos
- **Commit da E4.1:** aguarda autorização.
- **E4.2** (habilitar e suspender), **E4.3** (convites, nonce com
  proteção contra repetição concorrente, revogação do acesso principal,
  formatação compartilhada) e **E4.4:** não iniciadas.
- **Auditoria retroativa do Codex:** E1, E2, E3, a correção F5.4 e a E4.1.

## [F6.2 / E4.2] Habilitar, reabilitar e suspender espaços pelo painel — 2026-11-02

### O que foi implementado
Segunda subetapa das ações administrativas no painel. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §5.7. **Sem commit**; pendente de
auditoria retroativa independente do Codex. Antes dela, a E4.1 foi
versionada (commit `ead3f21`).

- **`backend/app/web_spaces.py`:**
  - `POST .../acessos/{public_id}/habilitar` (`enable_space`);
  - `POST .../acessos/{public_id}/suspender` (`suspend_space`, com
    confirmação);
  - ambas pelo `_attempt` da E4.1.
- **Telas:**
  - `space_detail.html`: no card "Situação", "Habilitar", "Reabilitar" ou
    "Suspender" com confirmação;
  - `spaces_list.html` e o detalhe: texto de ajuda atualizado.
- **Testes:**
  - `tests/test_web_space_status.py` (novo);
  - dois testes de concorrência novos em
    `tests/test_web_space_actions_concurrency.py`;
  - ajuste do teste da E3 que lista as ações ainda sem rota.

### Decisões técnicas e por quê
- **Nenhuma regra nova:** habilitar, suspender e encerrar sessões de
  portal continuam só nos serviços da E1. O painel só traduz o resultado
  ("já estava ativo" ou "já estava suspenso" quando o serviço devolve
  `False`).
- **Mensagem de reabilitação pelo evento registrado:** o estado lido antes
  da trava poderia mudar por uma ação simultânea. O evento (`habilitado` ou
  `reabilitado`) foi decidido pelo serviço com o espaço travado.
- **Confirmação só na suspensão:** é a ação que bloqueia o espaço e pode
  encerrar sessões. Habilitar não tem efeito destrutivo.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_web_space_status.py tests/test_web_spaces.py`.
- **PostgreSQL descartável:** como nas entradas anteriores, incluindo
  `tests/test_web_space_actions_concurrency.py`.

### Resultados dos testes
- **`test_web_space_status.py`:** 16 casos, aprovados no SQLite e no
  PostgreSQL. Cobrem:
  - estados e mensagens; repetição;
  - confirmação ausente; CSRF; login; outra edição; edição arquivada;
  - falha de commit, com a suspensão e o encerramento das sessões
    desfeitos;
  - conflito no commit;
  - sessões com um e com vários espaços.
- **Concorrência (PostgreSQL):** aprovada, 10 rodadas cada:
  - suspensão × habilitação;
  - suspensão × emissão de convite.
- **Suítes completas:**
  - SQLite: **474 aprovados, 31 pulados, 0 falhas**;
  - PostgreSQL descartável: **483 aprovados, 21 pulados, 1 falha
    instável preexistente** (`test_b1_remocao_concorrente_com_associacao`,
    da E1, ver abaixo).
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim. Dois worktrees temporários, usados para
  rodar o teste instável no código anterior, foram criados no scratchpad e
  removidos.

### Problemas encontrados e como foram resolvidos
- **Teste instável da E1:**
  - **Causa, confirmada por traceback:** quando a remoção do cadastro
    vence, o `session.get` do próprio teste devolve `None`, e o teste o
    passa para `link_exhibitor` (`AttributeError`).
  - **Não é regressão:** reproduzido no código anterior à E4.1 (1 em 10
    execuções); a frequência varia com o tempo de execução.
  - **Encaminhamento:** não corrigido, por estar fora do escopo. Proposta:
    ajustar só o teste.
- **Janela entre suspensão e login no portal (preexistente, F6.1/E1):**
  - **Causa, reproduzida de forma determinística no PostgreSQL:**
    `portal_login` confere o espaço ativo antes de travar a conta e só
    depois cria a sessão. Uma suspensão completa nesse intervalo deixa uma
    sessão de portal ativa.
  - **Impacto limitado:** as operações do portal conferem cada espaço.
  - **Encaminhamento:** não corrigido, porque a correção é na API.
    Proposta: refazer a conferência depois de travar a conta.

### Pendências / próximos passos
- **Commit da E4.2:** aguarda autorização.
- **Autorização pedida para:**
  - corrigir o teste instável da E1;
  - corrigir a janela do login no portal.
- **E4.3 e E4.4:** não iniciadas.
- **Auditoria retroativa do Codex:** E1, E2, E3, a correção F5.4, a E4.1 e
  a E4.2.

## [F6.1 / F6.2] Correções de concorrência: login no portal e teste instável da E1 — 2026-11-02

### O que foi implementado
Correções dos dois achados da E4.2, feitas depois do commit da E4.2
(`f36a5b6`). **Sem commit**; pendentes de auditoria independente do
Codex.

- **`backend/app/identity.py`:** `create_session` ganhou o parâmetro
  opcional `require`, uma condição de acesso conferida com a conta já
  travada.
- **`backend/app/api_exhibitors.py`:**
  - nova `open_portal_session`, com a conferência do espaço ativo dentro
    da trava;
  - `portal_login` passou a usá-la (sem mudança de contrato).
- **`backend/tests/test_space_admin_concurrency.py`:**
  - `test_b1_remocao_concorrente_com_associacao` reescrito: cada lado
    carrega o cadastro antes da largada, e só os dois desfechos válidos
    são aceitos, com o estado final conferido;
  - dois testes determinísticos novos, um para cada desfecho.
- **`backend/tests/test_portal_login_race.py`** (novo).
- **Documentação:**
  - `docs/ExpoGo_F61_Identidade.md` §14;
  - `docs/ExpoGo_F62_Acesso_Expositores.md` §5.8.

### Decisões técnicas e por quê
- **Conferir dentro da trava da conta, e não repetir a consulta:** uma
  segunda consulta sem trava continuaria com janela. A trava da conta já
  é tomada pela suspensão e pela revogação do acesso principal antes de
  confirmarem (para encerrar as sessões), e são os dois únicos caminhos
  que tiram o último espaço ativo de um acesso principal. Assim, o login
  e a retirada ficam em série.
- **Ordem das travas sem mudança:**
  - o login trava só a conta (e depois as sessões);
  - a suspensão e a revogação seguem espaço → edição → … → conta →
    sessões;
  - não há ciclo possível.
- **`require` em `create_session`, em vez de expor `_lock_account`:** a
  trava continua num único lugar, junto da conferência da geração das
  credenciais. O login do app não passa `require` e não mudou.
- **Teste instável corrigido no teste, não no serviço:** o serviço já
  cumpria o contrato (`exhibitor_missing` quando o cadastro some depois de
  carregado). O defeito era o teste carregar o cadastro depois da largada
  e passar `None` ao serviço.

### Como testar
- **PostgreSQL descartável** (como nas entradas anteriores):
  `tests/test_portal_login_race.py` e
  `tests/test_space_admin_concurrency.py`.
- **SQLite:** `tests/test_portal_login_race.py` (falha de commit e login
  do app).

### Resultados dos testes
- **`test_portal_login_race.py`:** 8 casos no PostgreSQL. Cobrem login ×
  suspensão e login × revogação do acesso principal, nas duas ordens e
  com a espera conferida em `pg_locks`; vários espaços; falha de commit
  (`XX000` → 500, `40P01` → 409 `concurrent_change`, sem sessão nova e
  com a anterior preservada); e o login do app.
- **Verificação inversa:**
  - com a conferência antes da trava (código antigo), os 3 testes da
    janela falham;
  - o código foi restaurado e conferido por hash.
- **`test_b1_remocao_concorrente_com_associacao`:**
  - 15 execuções seguidas aprovadas (os dois desfechos observados);
  - os 2 testes determinísticos novos aprovados.
- **Arquivos de concorrência** (`test_space_admin_concurrency`,
  `test_identity_concurrency`, `test_portal_login_race`,
  `test_web_space_actions_concurrency`): 3 execuções seguidas, 41
  aprovados em cada.
- **Suítes completas:**
  - PostgreSQL descartável: **494 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **477 aprovados, 38 pulados, 0 falhas**.
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Os dois desfechos do teste da E1 não apareciam com a mesma
  frequência:** a associação raramente vencia. Foram acrescentados testes
  determinísticos com ordem forçada, para cobrir os dois sempre.
- **Risco residual, não corrigido:** o aceite do convite de acesso
  principal não trava o espaço. Um aceite seguido de login dentro da
  janela de uma suspensão em andamento ainda deixaria uma sessão de
  portal. Correção proposta (o aceite travar o espaço) aguarda
  autorização.

### Pendências / próximos passos
- **Commit das correções:** aguarda autorização, separado.
- **Aceite × suspensão:** decidir sobre a trava do espaço no aceite.
- **E4.3 e E4.4:** não iniciadas.
- **Auditoria do Codex:** E1, E2, E3, a correção F5.4, a E4.1, a E4.2 e
  estas correções.

## [F6.1 / F6.2] Aceite de convite trava o espaço (aceite × suspensão × login) — 2026-11-02

### O que foi implementado
Correção do risco residual registrado na correção anterior (commit
`1eaf71a`). **Sem commit**; pendente de auditoria independente do Codex.

- **`backend/app/exhibitor_access.py`:** `accept_invitation` trava o
  espaço com `FOR SHARE` antes de tudo e relê a situação dele
  (`populate_existing`). Antes, a situação vinha de
  `invitation.space.status`, sem trava.
- **`backend/tests/test_accept_suspend_race.py`** (novo).
- **Documentação:**
  - `docs/ExpoGo_F61_Identidade.md` §15;
  - `docs/ExpoGo_F62_Acesso_Expositores.md` §5.9.

### Decisões técnicas e por quê
- **Por que a trava do espaço resolve:** a suspensão trava o espaço com
  `FOR NO KEY UPDATE`, e o aceite agora com `FOR SHARE`, que conflita com
  ela.
  - Suspensão antes: o aceite espera, relê o espaço suspenso e é recusado.
  - Aceite antes: a suspensão espera, encontra o acesso principal novo e
    trava a conta para encerrar as sessões de portal dele. Essa trava já
    coordena o login, pela correção anterior.
- **`FOR SHARE`, e não uma trava exclusiva:** dois aceites no mesmo espaço
  (de pessoas diferentes) continuam sem se bloquear. Só as ações do
  administrador, que gravam o espaço, ficam em série com o aceite.
- **Ordem das travas:**
  - aceite: espaço → edição → vínculo → convite → eventos → (fim da
    requisição) conta → sessões;
  - é a ordem global das ações do administrador;
  - nenhum caminho trava algo depois do espaço e então o espaço, e a
    resolução da sessão do pedido só lê; logo, não há ciclo.
- **Escopo:** só a trava do espaço. Não foi preciso nenhuma alteração mais
  ampla.

### Como testar
- **PostgreSQL descartável** (como nas entradas anteriores):
  `tests/test_accept_suspend_race.py`.
- **SQLite:** o mesmo arquivo (os testes de concorrência são pulados).

### Resultados dos testes
- **`test_accept_suspend_race.py`:**
  - 9 casos aprovados no PostgreSQL;
  - 3 no SQLite: convite revogado ou expirado e falha de commit (`XX000`
    e `40P01`).
- **Verificação inversa:**
  - sem a trava, 5 testes falham; no teste das três operações, o
    resultado é `{'aceite': 'ok', 'login': 'ok'}`, a sessão que escaparia
    à suspensão;
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **503 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **480 aprovados, 44 pulados, 0 falhas**.
  - Os cinco arquivos de concorrência passaram em 3 execuções seguidas
    (50 aprovados em cada).
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Reprodução da janela de três operações:** para tornar a janela
  observável sem depender de tempo, a suspensão fica aberta e outra thread
  tenta aceitar e entrar no portal. O teste confere em `pg_locks` se essa
  thread ficou esperando ou se (sem a correção) terminou antes de a
  suspensão confirmar.

### Pendências / próximos passos
- **Commit desta correção:** aguarda autorização, separado.
- **E4.3 e E4.4:** não iniciadas.
- **Auditoria do Codex:** E1, E2, E3, a correção F5.4, a E4.1, a E4.2, a
  correção do login no portal (`1eaf71a`) e esta.

## [F6.1 / F6.2] Suspensões e revogações simultâneas da mesma conta — 2026-11-02

### O que foi implementado
Antes, a correção do aceite foi aprovada pela auditoria independente do
Codex e versionada (`73d87dd`). Esta entrada corrige o problema que o
Codex confirmou na mesma auditoria. **Sem commit**; pendente de
auditoria.

- **`backend/app/identity.py`:** nova `lock_account(session, user_id)`,
  forma pública da trava da conta (`FOR NO KEY UPDATE`).
- **`backend/app/exhibitor_access.py`:**
  `_revoke_portal_without_active_space` trava a conta **sempre**, antes
  de conferir se ainda há espaço ativo. Antes, travava só quando decidia
  encerrar o portal.
- **`backend/tests/test_owner_spaces_race.py`** (novo).
- **`backend/tests/test_portal_login_race.py`:** o teste de vários
  espaços foi reescrito para a nova espera, mantendo o requisito
  funcional.
- **Documentação:**
  - `docs/ExpoGo_F61_Identidade.md` §16, com a correção da afirmação da
    §14;
  - `docs/ExpoGo_F62_Acesso_Expositores.md` §5.10.

### Decisões técnicas e por quê
- **A menor correção, no helper comum:** suspensão e revogação passam
  pelo mesmo `_revoke_portal_without_active_space`, então uma linha cobre
  as quatro combinações. A conta é a unidade certa de serialização,
  porque a decisão é sobre as sessões dela.
- **Trava incondicional:** travar só quando a decisão é encerrar deixava
  a própria decisão sem proteção, e era essa a falha.
- **Ordem das travas:** espaço → edição → (vínculo → convites → eventos)
  → conta → sessões. Depois da conta nenhum espaço é travado (a
  conferência só lê); logo, não há ciclo entre operações em espaços
  diferentes da mesma conta.
- **Isolamento:** a correção depende de `READ COMMITTED`.
  - O backend não configura isolamento, então vale o padrão do
    PostgreSQL.
  - Um teste confere `SHOW transaction_isolation` e falha se isso mudar.
  - O limite com `REPEATABLE READ` e `SERIALIZABLE` está documentado.
- **Custo aceito:** com vários espaços, o login no portal e a suspensão
  de um deles agora esperam um pelo outro (milissegundos). O teste antigo
  que exigia ausência de espera foi ajustado, não removido.

### Como testar
- **PostgreSQL descartável** (como nas entradas anteriores):
  `tests/test_owner_spaces_race.py` e `tests/test_portal_login_race.py`.
- **SQLite:** `tests/test_owner_spaces_race.py` (só a falha de commit
  roda).

### Resultados dos testes
- **`test_owner_spaces_race.py`:** 10 casos no PostgreSQL. Cobrem:
  - a premissa de isolamento;
  - as quatro combinações de suspensão e revogação dos dois últimos
    espaços;
  - terceiro espaço ativo;
  - reabilitação;
  - 8 rodadas com largada simultânea;
  - login com a suspensão do penúltimo e do último espaço;
  - falha de commit (também no SQLite).
- **Verificação inversa:**
  - sem a trava antecipada, 9 testes falham;
  - a sondagem mostrou o vazamento: as duas suspensões terminam, sobra 1
    sessão de portal ativa e o token antigo responde 200;
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **513 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **481 aprovados, 53 pulados, 0 falhas**.
  - Os seis arquivos de concorrência passaram em 3 execuções seguidas (60
    aprovados em cada), sem deadlock.
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Teste de vários espaços da correção do login:** executava o login e a
  suspensão na mesma thread, esperando que não houvesse espera. Com a
  trava incondicional, a suspensão esperaria o próprio teste. Foi
  reescrito com a ordem forçada nas duas ordens, e o requisito (a sessão
  continua válida com outro espaço ativo) foi mantido.
- **Primeira verificação inversa inconclusiva:** vários testes falharam
  já na asserção de espera, antes de chegar ao estado final. Uma sondagem
  à parte mostrou o vazamento propriamente dito.

### Pendências / próximos passos
- **Commit desta correção:** aguarda autorização.
- **E4.3 e E4.4:** não iniciadas.
- **Auditoria do Codex:** esta correção. As anteriores seguem como
  registradas.

## [F6.2 / E4.3] Convites e revogação do acesso principal pelo painel — 2026-11-02

### O que foi implementado
Antes, a correção das suspensões e revogações simultâneas foi aprovada
pelo Codex e versionada (`7bffd10`). Esta entrada é a terceira subetapa
das ações no painel. Detalhes em `docs/ExpoGo_F62_Acesso_Expositores.md`
§5.11. **Sem commit**; pendente de auditoria independente do Codex.

- **`backend/app/web_spaces.py`:**
  - `POST .../convite`: gera ou reemite, mostrando o código uma vez,
    depois do commit;
  - `POST .../convites/{id}/revogar`;
  - `POST .../revogar-acesso`;
  - `_transact`: o núcleo do `_attempt` da E4.1, reaproveitado;
  - a versão dos convites no detalhe.
- **`backend/app/exhibitor_access.py`:** `last_owner_invitation_id` e o
  parâmetro `expected_last` de `invite_owner`, conferido com o espaço
  travado.
- **`backend/app/mailer.py`:** `manual_invitation_link`, o formato do link
  compartilhado entre a linha de comando e o painel.
- **`backend/app/cli.py`:** usa `manual_invitation_link`; a saída é
  idêntica.
- **Telas e estilo:**
  - `space_detail.html`: card de convites com as ações;
  - `space_invite_code.html` (nova): página do código;
  - `spaces_list.html`: texto de ajuda;
  - `admin.css`.
- **Testes:**
  - `tests/test_web_space_invites.py` (novo);
  - `tests/test_web_space_invites_concurrency.py` (novo);
  - ajuste em `tests/test_web_spaces.py`.

### Decisões técnicas e por quê
- **Versão dos convites em vez de nonce em tabela:** os dois dão consumo
  único e atômico no servidor. A versão (id do convite mais recente,
  conferido com o espaço travado) não exige migração nem gravação a cada
  abertura de página, e não sofre do problema ABA, porque os ids só
  crescem e revogar não devolve a versão anterior. Também recusa
  formulários que mostravam um estado já superado, como o de outro
  administrador.
- **Código só depois do commit:**
  - o carteiro manual é desta requisição;
  - `_transact` confirma e só então a rota retira o código e monta a
    página;
  - com qualquer erro, nada é mostrado.
- **Página do código, e não redirecionamento:** o código não pode passar
  por URL, sessão ou mensagem. A resposta 200 com `no-store` é o único
  lugar.
- **Convite de outro espaço ou de funcionário: 404 na rota**, antes do
  serviço, para isolar. O serviço confere de novo sob a trava.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_web_space_invites.py`.
- **PostgreSQL descartável:** como nas entradas anteriores, incluindo
  `tests/test_web_space_invites_concurrency.py`.

### Resultados dos testes
- **`test_web_space_invites.py`:** 21 casos aprovados no SQLite e no
  PostgreSQL, cobrindo os itens 1 a 14 e 18 do pedido.
- **`test_web_space_invites_concurrency.py`:** 3 aprovados no PostgreSQL:
  - mesmo formulário em duas requisições HTTP simultâneas, 6 rodadas;
  - reemissão × aceite, nas duas ordens.
- **Revogação × login:** já coberta nas duas ordens
  (`test_portal_login_race.py`).
- **Verificação inversa:**
  - sem a conferência da versão, as duas requisições simultâneas
    respondem 200, com dois códigos, e o segundo revoga o primeiro; 3
    testes falham;
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **537 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **502 aprovados, 56 pulados, 0 falhas**.
  - Os sete arquivos de concorrência passaram em 2 execuções seguidas (63
    aprovados em cada).
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Script de alteração:** os escapes da parte final ficaram literais
  (`"\\n"` e aspas triplas escapadas). Foram corrigidos antes de executar,
  e a alteração foi conferida pela importação do módulo.
- **Teste da E3** que exigia ausência das rotas de convite: substituído
  por "o detalhe não aceita POST".

### Pendências / próximos passos
- **Commit da E4.3:** aguarda autorização.
- **E4.4** (concorrência, regressão e documentação final) e **E5:** não
  iniciadas.
- **SMTP:** continua pendente antes da produção. Até lá, só a entrega
  manual.
- **Auditoria do Codex:** a E4.3.

## [F6.2 / E4.3] Correção: revogação do acesso principal por formulário antigo — 2026-11-02

### O que foi implementado
Correção do único bloqueador da auditoria independente do Codex sobre a
E4.3. A proteção da emissão por versão foi aprovada e não mudou. Detalhes
em `docs/ExpoGo_F62_Acesso_Expositores.md` §5.12. **Sem commit** (a E4.3
inteira aguarda autorização).

- **`backend/app/exhibitor_access.py`:**
  - `owner_grant(membership)`, que identifica a concessão;
  - parâmetro `expected_grant` de `revoke_owner`, conferido com o espaço e
    o vínculo travados.
- **`backend/app/web_spaces.py`:** a concessão vai no contexto do detalhe
  e no campo `concessao` da revogação.
- **Telas:**
  - `space_detail.html`: campo oculto `concessao`;
  - `space_invite_code.html`: falhas dos botões de copiar tratadas.
- **Testes:**
  - `tests/test_web_space_invites.py`: 8 casos novos e as asserções de
    mensagem corrigidas;
  - `tests/test_web_space_invites_concurrency.py`: 5 casos novos.

### Decisões técnicas e por quê
- **Concessão = vínculo + convite que a concedeu:**
  - o papel de acesso principal só nasce do aceite de um convite, que
    grava `invitation_id`, e cada convite é de uso único;
  - assim, o par distingue concessões sucessivas, inclusive da mesma conta
    na mesma linha de vínculo;
  - o e-mail, a conta ou só o vínculo não distinguiriam;
  - não foi preciso migração.
- **Conferência no serviço, sob as travas já auditadas** (espaço →
  edição → vínculo), antes de qualquer alteração: a recusa não deixa
  histórico nem toca em sessões.
- **Concessão ausente ou forjada:** recusada como desatualizada. O painel
  sempre envia a concessão que mostrou; a linha de comando não usa o
  parâmetro.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_web_space_invites.py`.
- **PostgreSQL descartável:** como nas entradas anteriores, incluindo
  `tests/test_web_space_invites_concurrency.py`.

### Resultados dos testes
- **Testes novos:** os 10 cenários pedidos e as duas reemissões
  simultâneas, aprovados.
- **Verificação inversa:**
  - sem a conferência da concessão, 8 testes falham;
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **550 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **510 aprovados, 61 pulados, 0 falhas**.
  - Os sete arquivos de concorrência passaram em 2 execuções seguidas (68
    aprovados em cada).
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Asserção ambígua:** o teste concorrente das duas revogações acusou
  "revogado" nas duas respostas. A causa era a asserção, que procurava
  "Acesso principal revogado", o rótulo que o histórico também mostra.
  As asserções passaram a usar o texto exclusivo da mensagem de sucesso,
  também nos testes do SQLite, e o resultado correto (uma revoga, outra é
  recusada) apareceu.
- **Teste que não discrimina:** as duas revogações simultâneas passam
  também sem a correção, porque a segunda já não tinha efeito antes. Os
  testes que discriminam a correção são os do formulário antigo.

### Pendências / próximos passos
- **Commit da E4.3:** aguarda autorização.
- **Reauditoria do Codex:** esta correção.
- **E4.4:** não iniciada.

## [F6.2 / E4.3] Correção: formulário de revogação montado com uma leitura só — 2026-11-02

### O que foi implementado
Correção do bloqueador da reauditoria do Codex: o formulário de revogação
podia mostrar um responsável e enviar a concessão de outro. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §5.13. **Sem commit** (a E4.3
inteira aguarda autorização).

- **`backend/app/space_overview.py`:**
  - `OwnerView(email, grant)` e `_owner`, uma única consulta com o
    e-mail, o vínculo e o convite;
  - `SpaceDetail.owner`;
  - `_summary` aceita o responsável já lido.
- **`backend/app/exhibitor_access.py`:** `grant_of(membership_id,
  invitation_id)`, a mesma fórmula de `owner_grant`, para quem leu os ids
  numa consulta.
- **`backend/app/web_spaces.py`:** removida a segunda consulta
  (`active_owner`) que preenchia a concessão.
- **`backend/app/templates/space_detail.html`:** o formulário de
  revogação usa só `detail.owner` (texto, campo oculto e condição).
- **`backend/tests/test_web_space_revoke_form_race.py`** (novo).

### Decisões técnicas e por quê
- **Uma leitura só para a página inteira:** o card "Situação" e o
  formulário usam o mesmo resultado. Assim, a página não mostra dois
  responsáveis diferentes, e o e-mail e a concessão nunca se misturam.
- **Sem trava no GET:** a consistência vem da leitura única, e a
  segurança contra mudanças posteriores continua na conferência do POST,
  sob as travas já auditadas.
- **Teste com intercalação em todos os pontos:**
  - a troca é feita antes de cada consulta do GET, por um gancho do
    SQLAlchemy, e não por tempo;
  - a troca alterna entre as mesmas duas contas, para o número de
    consultas ficar estável e todos os pontos serem cobertos.

### Como testar
- **PostgreSQL descartável:**
  `tests/test_web_space_revoke_form_race.py`, como nas entradas
  anteriores.

### Resultados dos testes
- **Teste novo:** aprovado. No código anterior, falha no ponto 10 (João
  mostrado com a concessão de Maria).
- **Suítes completas:**
  - PostgreSQL descartável: **551 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **510 aprovados, 62 pulados, 0 falhas**.
  - Os oito arquivos de concorrência passaram (69 aprovados).
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes foi removido no fim.

### Problemas encontrados e como foram resolvidos
- **Primeira versão do teste sem a situação esperada:** ela trocava para
  uma pessoa nova a cada ponto. A equipe crescia, o GET fazia mais
  consultas, e os pontos medidos no início não alcançavam a leitura do
  responsável. Nenhum ponto mostrou o responsável anterior.
- **Segunda versão sem fim:** ela avançava até o fim do GET, mas o GET
  crescia mais rápido que o ponto, e foi interrompida.
- **Versão final:** alterna entre João e Maria, reaproveitando os
  vínculos.
- **N+1 preexistente encontrado:** o histórico de convites (E3) faz uma
  consulta por convite. Não foi corrigido (fora do escopo); fica
  registrado com a correção proposta.

### Pendências / próximos passos
- **Commit da E4.3:** aguarda autorização.
- **Reauditoria do Codex:** esta correção.
- **N+1 do histórico de convites:** aguarda autorização.
- **E4.4:** não iniciada.

## [F6.2 / E4.4] Integração, regressão e validação do painel de acessos — 2026-11-02

### O que foi implementado
Antes, a E4.3 foi aprovada pelo Codex e versionada (`04f1a49`). A E4.4
valida o fluxo administrativo completo e corrige os defeitos concretos
encontrados, sem funcionalidades novas. Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §5.14. **Sem commit**.

- **`backend/tests/test_f62_fluxo_integrado.py`** (novo): o fluxo de
  ponta a ponta e os caminhos de erro, só por HTTP.
- **`backend/tests/test_web_space_detail_queries.py`** (novo): o custo do
  detalhe não cresce com os convites.
- **`backend/app/space_overview.py`:** `invitation_history` com
  `selectinload` das permissões (N+1 da E3).
- **`backend/app/web_spaces.py`:** a chave de rótulos passou a
  `space_status_labels`, que não sobrescreve mais a do menu.
- **Telas:**
  - `spaces_list.html` e `space_detail.html`: tabelas em `.table-wrap` e
    a chave renomeada;
  - `space_invite_code.html`: o aviso da cópia junto dos botões.
- **`backend/tests/test_web_spaces.py`:** teste de regressão do menu.

### Decisões técnicas e por quê
- **Testes integrados só por HTTP:** as regras já têm testes próprios
  (E1 a E4.3). Aqui o objetivo é provar que as peças funcionam juntas, e
  por isso nada é chamado direto nos serviços.
- **Validação visual sem instalar nada:**
  - o Chrome do sistema foi controlado por CDP, com um cliente websocket
    mínimo escrito no scratchpad;
  - o código do convite foi mascarado antes de cada captura, e o banco e
    o perfil do navegador foram apagados.
- **Só defeitos concretos:** as três correções de interface saíram das
  capturas, e nenhuma muda regra ou contrato.

### Como testar
- **SQLite:** `cd backend` e
  `.venv\Scripts\python -m pytest tests/test_f62_fluxo_integrado.py tests/test_web_space_detail_queries.py tests/test_web_spaces.py`.
- **PostgreSQL descartável:** como nas entradas anteriores.

### Resultados dos testes
- **Fluxo integrado:** 2 testes aprovados (o caminho completo e os
  caminhos de erro, com a edição arquivada).
- **Custo do detalhe:** com 3 e com 43 convites, de (16, 27) → (56, 67)
  consultas para (15, 26) nos dois casos.
- **Suítes completas:**
  - PostgreSQL descartável: **555 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **514 aprovados, 62 pulados, 0 falhas**.
  - Os oito arquivos de concorrência passaram (69 aprovados).
- **Validação visual:** 12 capturas (1366 px e 390 px). Limitações em
  §5.14.
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes e o servidor local de validação foram encerrados.

### Problemas encontrados e como foram resolvidos
- **Menu sem a situação da edição** nas páginas de acesso (defeito da
  E3, colisão de nomes): corrigido, com teste.
- **Tabelas cortadas em largura reduzida:** envolvidas em `.table-wrap`.
- **Aviso da cópia longe dos botões:** movido.
- **Expectativa errada no teste integrado:** o teste esperava 403 para o
  espaço sem vínculo, mas a autorização responde 404 por desenho (não
  revela que o espaço existe). A expectativa foi corrigida.

### Pendências / próximos passos
- **Commit da E4.4:** aguarda autorização.
- **Auditoria do Codex:** a E4.4.
- **A verificar ou decidir:**
  - cópia bem-sucedida num navegador com interface;
  - mensagens de erro com estilo próprio no painel (padrão anterior).
- **SMTP:** continua pendente antes da produção.
- **E5:** não iniciada.

## [F6.2 / E5] Validação final do acesso dos expositores — 2026-11-02

### O que foi implementado
Antes, a E4.4 foi aprovada pelo Codex e versionada (`b10c486`). A E5 é a
verificação final do módulo, com duas correções pequenas. Matriz,
segurança, validação visual e conclusão em
`docs/ExpoGo_F62_Acesso_Expositores.md` §6. **Sem commit**; pendente de
auditoria independente do Codex.

- **Mensagens de erro distinguíveis:**
  - `web._redirect(..., error=True)` marca a mensagem como erro (chave de
    sessão `flash_error`);
  - `_render` a passa ao template;
  - `base.html` aplica `flash-error` e `role="alert"`;
  - `admin.css`: `.flash.flash-error`, nas cores da classe `.error`
    existente;
  - `web_spaces._transact` usa a marca nos três caminhos de erro;
  - teste de regressão em `tests/test_web_spaces.py`.
- **Nenhuma mudança de regra, contrato ou concorrência.**

### Decisões técnicas e por quê
- **Marca de erro opcional no `_redirect`:** as demais telas do painel
  continuam iguais. Só as ações de acesso, escopo da F6.2, passam a
  mostrar o erro em vermelho. Não houve redesenho.
- **Rolagem das tabelas sem mudança:** a medição mostrou que o CSS
  existente já torna cada tabela rolável em telas estreitas. A regra
  `min-width` testada piorava o comportamento e foi revertida.
- **Cópia verificada com a permissão concedida:** a comparação foi feita
  dentro da página, e só o resultado saiu dela. O código nunca foi
  impresso nem gravado, e a área de transferência foi sobrescrita depois.

### Como testar
- **SQLite e PostgreSQL descartável:** como nas entradas anteriores. O
  teste novo é
  `tests/test_web_spaces.py::test_mensagem_de_erro_distinta_da_de_sucesso`.

### Resultados dos testes
- **Suítes completas:**
  - PostgreSQL descartável: **556 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **515 aprovados, 62 pulados, 0 falhas**.
- **Direcionados da F6.2 (PostgreSQL):** 132 aprovados, 9 pulados (a
  linha de comando da E2 usa um SQLite próprio e roda na suíte SQLite), 0
  falhas.
- **Concorrência (PostgreSQL):** 69 aprovados.
- **Validação visual:**
  - cópia exata do código e do link;
  - 7 tabelas roláveis até a última coluna em 390 px;
  - mensagens de erro em vermelho;
  - navegação; edição arquivada e espaço suspenso sem formulários;
  - código ausente das páginas seguintes.
- **Bancos e ambiente:** nenhum banco real acessado. O container de
  testes e o servidor local foram encerrados, e o banco e os perfis do
  navegador foram apagados.

### Problemas encontrados e como foram resolvidos
- **Diagnóstico errado na E4.4:** as tabelas em 390 px foram dadas como
  inacessíveis por uma captura estática. A medição da E5 mostrou que a
  própria tabela já rolava (`.list { display: block; overflow-x: auto }`
  em até 860 px). O envoltório `.table-wrap` da E4.4 ficou redundante e
  inofensivo, e foi registrado.
- **Primeira medição das tabelas:** conferia só o envoltório e acusou
  falha. Foi corrigida para medir o elemento que de fato rola.
- **Execução repetida no mesmo banco:** a segunda rodada da validação
  visual falhou porque o estado já tinha mudado. O servidor descartável
  passou a ser recriado a cada rodada.

### Pendências / próximos passos
- **Commit da E5:** aguarda autorização.
- **Auditoria do Codex:** a E5.
- **Antes da produção:** SMTP, `cookie_secure` em HTTPS e URL base dos
  convites em HTTPS.
- **Conclusão técnica da F6.2:** **APTA COM RESSALVAS** (§6.7).

## [F5.3.2C / Blocos A e B] Migrador v1 isolado do banco do visitante — 2026-11-02

### O que foi implementado
- **Edição única:** `lib/core/fair_edition.dart` (`FairEdition.currentId =
  'abcasa-2026'` e `isValidId`). Um teste garante que o literal só exista
  nesse arquivo.
- **SQL literal:** `lib/data/user/user_database_v1_sql.dart`. O DDL é o
  texto das sondas N16/H8, gerado direto do `sql.dart` das sondas
  (SHA-256 `6a34d740…961d`), sem cópia manual. Contém também o DML da
  migração (edição sempre por parâmetro), a pré-validação do v0, as
  conferências de dados do v1 e as consultas de diferença. Nenhuma
  instrução é montada por interpolação.
- **Especificação v1** em `user_database_schema.dart` (`v1Tables`,
  `v1Triggers`), escrita à mão numa formatação diferente do DDL, para que a
  comparação por tokens seja uma conferência independente. O enum trocou
  `v1SemContrato` por `v1Completo` e `v1Divergente`.
- **Inspetor:** com `user_version = 1`, classifica contra a especificação
  v1 (objetos exatos, SQL por tokens, colunas, índices automáticos,
  gatilhos, `sqlite_sequence` e dados por consulta). O novo `inspectAsV1`
  faz a mesma conferência dentro da transação, onde o `user_version` ainda
  é 0.
- **Migrador:** `user_database_v1_migrator.dart` (`createNew`, `migrate`).
  Toda escrita fica no callback de versão do sqflite. Dentro da transação:
  classificação na própria conexão; hash do S0 comparado com o do selo;
  pré-validação refeita; passos; conferências por valor e tipo de
  armazenamento; `DROP`; e validação final do esquema definitivo antes do
  commit. Depois do commit, uma conexão somente leitura reclassifica o
  banco. As falhas são classificadas como estrutural, transitória ou
  incerta.
- **Marcador:** `user_database_marker.dart`
  (`expogo_preparacao/instalacao.json`). Decodificação estrita e canônica;
  gravação por troca condicional (temporário, `flush`, `rename` e
  releitura). Um marcador inválido nunca é sobrescrito.
- **Protocolo:** `user_database_v1_protocol.dart`. Reúne a decisão de boot
  (função pura), a política de tentativas (**proposta**) e a orquestração
  isolada: classificação somente leitura → pré-validação → backup B2 →
  `preparando` → migrador → `pronto`.
- **Documentação:** seção nova no `MIGRATION_CONTRACT.md` ligando cada
  cenário M/N aos testes, e adendo §8 no ADR-F53-001.
- **Não alterados:** `MinhaFeiraStore`, `main.dart` e telas. O app continua
  no fluxo v0; nenhum código fora dos módulos `user_database_*` importa os
  arquivos novos.

### Decisões técnicas e por quê
- **Edição por parâmetro no SQL:** é a forma de cumprir ao mesmo tempo
  "SQL literal" e "edição numa definição única". O DDL não contém a edição.
- **Validação final depois dos `DROP` e dentro do callback:** uma falha
  nesse ponto ainda desfaz tudo; validar só depois do commit deixaria um v1
  ruim gravado.
- **Pré-validação somente leitura antes do backup:** um v0 que não pode ser
  migrado não gera backup nem marcador. A recusa é reavaliada a cada boot,
  sem escrita.
- **Marcador inválido bloqueia** (decisão do autor, 2026-11-02), em vez da
  reconstituição prevista no contrato. Marcador ausente com v1 válido
  continua sendo reconstituído, porque falta evidência, mas nada a
  contradiz.
- **Política de tentativas pela natureza da falha**, não por contador:
  - transitória ou incerta: tenta de novo no boot seguinte;
  - interrupção: tenta até a terceira seguida; depois, só por ação
    explícita;
  - estrutural: não repete com o mesmo migrador.

  Nenhum bloqueio é permanente. **Aguarda aprovação.**
- **`gastos` nunca é reconstruída.** O banco novo cria o `gastos` v0 e
  aplica o mesmo `ALTER`, então os dois caminhos chegam ao mesmo esquema.

### Como testar
```
flutter test test/data/user/user_database_v1_sql_test.dart
flutter test test/data/user/user_database_v1_migrator_test.dart
flutter test test/data/user/user_database_marker_test.dart
flutter test test/data/user/user_database_v1_protocol_test.dart
flutter test
flutter analyze
```

### Resultados dos testes
- **Testes novos:**

  | Arquivo | Aprovados | O que cobre |
  |---|---|---|
  | SQL | 6 | DDL igual ao gerador das sondas; SHA-256 `30777e36…6645`, 4.065 bytes; regra Dart da edição igual ao `CHECK` em 18 casos |
  | Migrador | 77 | Rollback em cada um dos 16 passos da migração e dos 9 da criação; 13 casos de orçamento; 11 dados incompatíveis; 9 divergências v1; caminho alternativo `table_info` |
  | Marcador | 26 | Formato, troca condicional e marcador inválido intocado |
  | Protocolo | 36 | 20 linhas da tabela de decisão; política; 12 cenários de ponta a ponta, entre eles interrupção antes e depois do commit, falha transitória, falha estrutural e 3 interrupções |

- **Testes existentes:** `test/data/user/` inteira passou (502 aprovados,
  1 pulado). O pulado já existia: exige criar link simbólico, sem
  privilégio no Windows.
- **Suíte completa:** 1.618 aprovados, 1 pulado (o mesmo). `flutter
  analyze`: nenhum problema.
- **P09 do desktop,** reexecutada em pasta exclusiva da sessão
  (`n16_p09_reexecucao`):
  - aprovada, SQLite 3.53.4, 0 diferenças entre banco novo e migrado;
  - comparada com a P09 do Android (H8), o esquema é idêntico, inclusive o
    texto dos gatilhos e o `table_info`; a única diferença é a
    `android_metadata`, criada pelo Android.

### Problemas encontrados e como foram resolvidos
- **Evidências do desktop sobrescritas:** os JSON da P09 e o
  `relatorio.txt` da pasta `saida` das sondas foram regravados pela execução
  da mutação M2 (gatilho `WHEN NOT (`). Os arquivos antigos não foram
  tocados; a P09 foi reexecutada numa cópia isolada, com o mesmo SQL
  (SHA-256 conferido).
- **Erros de SQL na primeira versão:** duas consultas de diferença
  somavam subconsultas com sintaxe inválida, e a detecção de entrada
  duplicada em `sqlite_sequence` ficou obscura. Ambas foram corrigidas na
  revisão, antes dos testes.
- **Caso de teste errado sobre afinidade:** um inteiro gravado numa coluna
  `TEXT` vira texto pela afinidade do SQLite, então não serve para testar
  "preferência não texto". O caso passou a usar BLOB e chave `NULL`.
- **Causa da P01 inconclusiva no Android:** o `sqflite_android` 2.4.3 usa
  uma única thread nativa para todos os bancos (`THREAD_COUNT = 1`). A
  escrita da segunda conexão bloqueia a fila, e o COMMIT da transação fica
  atrás dela. Isso reforça que a abertura do banco do visitante precisa ser
  única e coordenada.

### Pendências / próximos passos
- **Aprovação:** a política de tentativas (`V1AttemptPolicy`).
- **Bloco C:**
  - integração ao `MinhaFeiraStore` (edição no construtor, filtros,
    `orcamentos`);
  - coordenação única da abertura;
  - liberação do store só com `V1Ready`;
  - M10 a M12 e M14.
- **Bloco D (Android):**
  - P01–P03 com `androidThreadCount = 2`, só no app de sondas;
  - o migrador real em bancos fictícios no aparelho;
  - M09 com encerramento real do processo;
  - o pré-cheque do backup B2 recusa `-journal` com tamanho maior que zero,
    mas o Android usou `journal_mode = persist`, que deixa esse arquivo no
    disco (512 bytes no H8), o que precisa de decisão antes da integração;
  - API 24.
- **Fora desta entrega:** a migração dos dados reais do celular (T9), que
  exige autorização específica.
- **Commit:** aguarda autorização.

## [F5.3.2C / Bloco C] Store por edição, coordenador único e journal PERSIST — 2026-11-03

### O que foi implementado
- **`MinhaFeiraStore.v1`** (`lib/data/user/minha_feira_store.dart`): novo
  construtor com `editionId` obrigatório e validado e `openPrepared`.
  - Favoritos, visitas e gastos são lidos e gravados filtrando pela edição;
    `MAX(ordem)` e reordenação também.
  - Um gasto só é removido por `id` + edição.
  - O orçamento fica em `orcamentos`; a voz continua global, em
    `preferencias`.
  - Novo `isPreparing` para o estado de preparação.
  - O construtor antigo (`MinhaFeiraStore()`) continua sendo o fluxo
    operacional, com o mesmo SQL de antes.
- **`UserDatabaseCoordinator`** (`lib/data/user/user_database_coordinator.dart`):
  uma preparação por processo, com `Future` compartilhado; a conexão de uso
  só é aberta depois de `V1Ready`; um consumidor por vez. A ação manual só
  prepara de novo depois de um bloqueio que a admita. O bloqueio chega ao
  store como `UserDatabaseUnavailable`.
- **Backup B2 com journal PERSIST** (`user_database_backup.dart`): novo
  `journalProblem`. Aceita `-journal` vazio ou com o cabeçalho de 28 bytes
  zerado e recusa qualquer cabeçalho não zerado. A conferência é refeita
  depois da captura.
- **Política de tentativas aprovada:** documentação do código atualizada,
  com as regras do contador de interrupções e os limites da ação manual.
- **Documentação:** seção nova no `MIGRATION_CONTRACT.md` e adendo §9 no
  ADR-F53-001.
- **Não alterados:** `lib/main.dart` e as telas.

### Decisões técnicas e por quê
- **Dois construtores em vez de uma chave de configuração:** o fluxo v1 só
  existe se alguém o construir explicitamente, com a edição e um
  coordenador que não tem caminho padrão. Assim o código v1 não roda por
  acidente, e um teste garante que nada fora de `lib/data/user/` o usa.
- **Mesmo store, consultas com prefixo de edição:** uma única
  implementação das operações. No fluxo legado as funções auxiliares
  devolvem exatamente o SQL anterior, e a regressão do store legado (24
  testes) continua igual.
- **Journal PERSIST: zeragem do cabeçalho, não tamanho do arquivo.**
  - Pela documentação do SQLite, o modo PERSIST mantém o journal e zera o
    cabeçalho no fim da transação.
  - Pelo formato do arquivo, um journal com cabeçalho zerado não é "quente".
  - O próprio SQLite olha só o primeiro byte; a regra nova exige os 28
    bytes zerados.
  - Nada é apagado, e a origem nunca é escrita.
  - O backup continua sendo uma cópia lógica, feita numa leitura com
    `BEGIN` e verificada pelo selo, nunca uma cópia do arquivo `.db`.
  - A leitura é Dart puro (`dart:io`), sem depender da versão do SQLite;
    ver API 24 nas pendências.
- **Ação manual:** só desliga a política de tentativas. Marcador inválido,
  classe do banco, pré-validação, S0 do backup e conferências continuam
  valendo.

### Como testar
```
flutter test test/data/user/minha_feira_store_v1_test.dart
flutter test test/data/user/user_database_v1_activation_test.dart
flutter test test/data/user/user_database_v1_protocol_test.dart
flutter test test/data/user/user_database_backup_test.dart
flutter test test/data/user/minha_feira_store_test.dart
flutter test
flutter analyze
```

### Resultados dos testes
- **Store v1:** 19 aprovados.
  - M10: dados de 2026 não aparecem em 2027, com os mesmos idLocal.
  - Orçamento isolado por edição.
  - M11: remoção e ordem por edição.
  - M12: voz global.
  - M14: escrita durante a preparação e fechamento durante ela.
  - Nenhuma conexão simultânea durante a preparação (máximo de 1 conexão
    aberta, na criação e na migração).
  - `Future` compartilhado (uma preparação para duas chamadas).
  - Um consumidor por vez.
  - Falha de migração deixa o banco byte a byte igual.
  - Regressão das operações.
- **Ativação:** 3 aprovados. O `main.dart` usa só `MinhaFeiraStore()`;
  nenhum código fora de `lib/data/user/` usa o fluxo v1; o fluxo legado
  continua criando o v0 sem edição, sem `orcamentos` e sem marcador.
- **Protocolo:** 44 aprovados (8 novos).
  - A ação manual não ignora marcador inválido, v1 divergente,
    pré-validação nem backup divergente.
  - Regras do contador de interrupções.
  - Migração com journal PERSIST.
- **Backup:** 35 aprovados (8 novos).
  - Um journal PERSIST real, deixado pelo SQLite, publica o backup sem
    mudar a origem, inclusive no reaproveitamento.
  - Um hot journal real, copiado de uma transação aberta, é recusado com a
    origem intacta.
  - Também são recusados um cabeçalho com um byte não zero, um journal
    curto e um `-journal` que é diretório.
- **Store legado:** 24 aprovados, sem alteração.
- **Suíte completa:** 1.655 aprovados e 1 pulado (o mesmo de antes: link
  simbólico sem privilégio no Windows). `flutter analyze`: nenhum problema.

### Problemas encontrados e como foram resolvidos
- **Grupo de testes fora do lugar:** o grupo novo do backup foi fechado no
  meio do grupo de pré-verificação e, depois, inserido numa classe
  auxiliar. Foi movido para o fim do `main` do teste.
- **Matchers dentro de um record:** um teste comparava um record com
  `isEmpty`, e o matcher não é avaliado assim. As asserções foram separadas.
- **Heredoc do Bash com crases:** a edição do store passou a ser feita por
  um script gravado com o Write.

### Pendências / próximos passos
- **Bloco D (Android), mediante autorização:**
  - P01–P03 com `androidThreadCount = 2`, só no app de sondas;
  - o migrador, o backup e o store v1 sobre bancos fictícios no aparelho;
  - confirmar que a leitura somente leitura com journal persistido funciona
    e que o destino do backup não fica com `-journal` ao lado;
  - M09 com encerramento real do processo;
  - API 24.
- **Ligar o fluxo v1 no app** (criar o coordenador com o caminho real e
  usar `MinhaFeiraStore.v1` no `main.dart`), com a interface do estado
  bloqueado e do "tentar novamente": exige autorização.
- **T9** (dados reais do celular): exige autorização específica.
- **Commit:** aguarda autorização.

## [F5.3.2C / Bloco D] Journal do SQLite, recuperação transacional e validação Android — 2026-11-03

### O que foi implementado
- **`lib/data/user/sqlite_journal.dart`** (novo): classifica o `-journal`
  pelas regras do pager do SQLite.
  - `ausente` ou `vazio`: sem pendência.
  - `residual`: magic de 8 bytes zerado, o que inclui o PERSIST depois do
    commit e a interrupção antes de qualquer escrita no banco.
  - `ativo`: o magic do SQLite está presente, ou seja, houve uma
    interrupção durante a escrita.
  - `invalido`: qualquer outro conteúdo, ou entrada que não é arquivo
    regular.
- **`lib/data/user/user_database_recovery.dart`** (novo): recuperação
  transacional. Com journal `ativo`, a ordem é:
  1. grava a evidência numa pasta exclusiva (hashes do banco e do journal,
     cabeçalho e cópia **só do journal**);
  2. abre uma conexão com escrita, sem versão, que executa apenas
     `PRAGMA integrity_check` (a primeira leitura faz o SQLite desfazer a
     transação) e `PRAGMA user_version`;
  3. confere que o journal deixou de estar ativo e que a integridade deu
     `ok`, e grava a evidência posterior.
  Um journal inválido, ou ativo com `-wal`/`-shm` ou sem o banco, é
  recusado sem abrir nada.
- **`user_database_backup.dart`:** `journalProblem` passa a usar o
  classificador; só `ausente`, `vazio` e `residual` são aceitos.
- **`user_database_v1_protocol.dart`:** a preparação executa a recuperação
  antes da classificação somente leitura. Novos bloqueios:
  `journalNaoReconhecido` e `recuperacaoFalhou`.
- **Testes:** `user_database_recovery_test.dart` (novo, 17 testes) e testes
  do backup atualizados para a regra nova.
- **Android:** app de sondas `com.expogo.sondasv1` com os 22 arquivos de
  produção copiados e conferidos por SHA-256, executado no Xiaomi
  2303ERA42L (Android 15, SQLite 3.44.5) e depois removido.

### Decisões técnicas e por quê
- **Magic, e não o cabeçalho inteiro.** O SQLite grava o magic no journal
  antes de escrever qualquer página no banco, e só considera "quente" um
  journal com o primeiro byte diferente de zero. A regra anterior (28 bytes
  zerados) recusava um journal inerte e travaria a preparação depois de
  qualquer interrupção.
- **O magic não basta sozinho.** O journal `ativo` passa pela recuperação
  do SQLite e pela conferência de integridade. O `residual` é confirmado
  pela própria leitura somente leitura da captura, que falharia se o SQLite
  o considerasse quente.
- **Recuperação não é restauração.** A recuperação é o rollback do próprio
  SQLite até o último estado confirmado. A restauração a partir do backup
  (P8) continua fora desta etapa e nunca é automática.
- **Evidência sem copiar o banco possivelmente inconsistente:** só hashes,
  tamanhos e a cópia do journal.

### Como testar
```
flutter test test/data/user/user_database_recovery_test.dart
flutter test test/data/user/user_database_backup_test.dart
flutter test
flutter analyze
```

### Resultados dos testes
- **Desktop:** recuperação 17/17 e backup 37 aprovados (1 pulado, o mesmo
  de antes).
  - Imagens reais de interrupção: antes do commit, o magic fica zerado; com
    transbordo de cache durante a escrita, o magic é gravado e o banco
    recebe páginas da transação.
  - A leitura somente leitura com hot journal falha; a recuperação devolve
    exatamente o último estado confirmado.
- **Suíte completa:** 1.674 aprovados e 1 pulado. `flutter analyze` sem
  problemas.
- **Android (SQLite 3.44.5):**
  - **P02 e P03:** aprovadas.
  - **P01a (concorrência):** aprovada. A escrita da segunda conexão esperou
    o bloqueio e foi recusada sem efeito, e o COMMIT só se completou depois
    (eventos aos 12, 521, 2.555 e 2.561 ms). As duas conexões não rodaram
    em paralelo mesmo com 2 threads, e a tentativa concorrente atrasou o
    COMMIT em cerca de 2 s.
  - **P01b:** registro de divergência. No Android, um `BEGIN` executado pelo
    usuário dentro do callback de versão é **aceito** (no desktop é
    recusado) e deixa o banco bloqueado até o fim do processo. O migrador
    nunca faz isso; o contrato proíbe `BEGIN`/`COMMIT` manual.
  - **Migrador real:** 6/6 (banco novo; migração com ids 7/23 e sequência
    90 → 91; orçamento; rollback nos 16 passos; recusas; reabertura).
  - **Backup e journal:** 4/4.
    - O journal PERSIST real tem 512 bytes, todos zerados no cabeçalho.
    - O backup sai selado, sem `-journal` ao lado, com a origem byte a byte
      igual.
    - O journal ativo é recusado sem alterar a origem, e a leitura somente
      leitura falha com `SQLITE_READONLY_ROLLBACK` (776).
    - A recuperação leva 67 ms e devolve o último estado confirmado.
    - Com falha antes da publicação, nada é publicado e a execução seguinte
      publica.
  - **Store e coordenador:** dados por edição isolados, no máximo 1 conexão
    aberta durante a preparação.
  - **M09 (encerramento real só do app de sondas):** 5/5, com os resultados
    registrados antes num arquivo de estados esperados.
    - Transação e antes do commit: retomados com 2 tentativas.
    - Depois do commit: o marcador foi finalizado.
    - Durante o backup: sem marcador, novo backup.
    - Durante a escrita: o diagnóstico somente leitura deu `ilegivel`, a
      preparação executou `RecoveryDone` com evidência e terminou em
      `V1Ready`, com 502 favoritos, nenhum alterado, e 2.002 gastos.
  - **Tempos:**

    | Base | Total até o store | Backup | Migração | Validação final | Latência máx. de outro banco |
    |---|---|---|---|---|---|
    | Pequena | 511 ms | 337 ms | 268 ms | 60 ms | 1 ms |
    | Com 500 itens extras (192 KB) | 5.687 ms | 4.661 ms | 579 ms | 48 ms | 184 ms |

    Os dois casos ficam dentro dos 15 s.

### Problemas encontrados e como foram resolvidos
- **Regra de journal restritiva demais:** descoberta numa sonda no desktop
  antes da instalação e corrigida com a autorização do autor.
- **`run-as` e redirecionamento:** o redirecionamento rodava no shell
  externo do `adb`. O comando passou a ir inteiro como uma única string.
- **Pasta `res` do app de sondas removida** por algo externo à sessão:
  recriada no mínimo (dois temas, sem ícone), sem nenhuma permissão nova.
- **P01 com `BEGIN` aninhado contaminava a conferência:** separada em P01a
  e P01b.
- **Primeira execução do M09 "escrita" inválida como prova:** o diagnóstico
  da própria sonda abriu o banco com escrita e o recuperou por fora do
  protocolo. O diagnóstico passou a ser só leitura e o ponto foi repetido.
  A primeira execução ficou guardada à parte.

### Pendências / próximos passos
- **API 24:** não validada; sem aparelho ou emulador.
- **Backup cresce com a base:** 4,7 s com cerca de 3.000 linhas. A margem
  dos 15 s diminui com bases maiores; o limite não foi alterado.
- **Pasta de staging do backup** (`tentativa_*`) fica depois da publicação,
  por desenho (nada é apagado). Falta definir uma política de limpeza.
- **Interface do estado bloqueado e ativação no app:** exigem autorização.
- **Commit:** aguarda autorização.

## [F5.3.2C / Preparação da ativação] Interface de situação, limpeza e ativação preparada — 2026-11-03

### O que foi implementado
- **Resultado Android documentado** em `docs/F5.3.2C_ativacao_v1.md` §1,
  junto com a proibição de `BEGIN`/`COMMIT` manual:
  - P01a aprovada;
  - **P01b reprovada** por divergência entre Android e desktop;
  - migrador 6/6; backup e journal 4/4; M09 5/5;
  - tempos de 0,5 s e 5,7 s;
  - API 24 não validada.
- **Store:** `MinhaFeiraStore.v1` recebe `openPrepared({manualRetry})`.
  Novos `canRetry` e `retry()`: só no fluxo v1, depois de um bloqueio que
  admite ação manual; não ignora nenhuma verificação.
- **Interface** (`lib/features/minha_feira/minha_feira_status.dart`):
  `MinhaFeiraStatus` com as situações preparando, falha temporária,
  tentativa manual, bloqueio e indisponível (fluxo atual), mais o painel
  `MinhaFeiraStatusView`.
  - Ligado na tela principal, em Relatórios e, só no fluxo v1, em
    Favoritos, Visitas e Gastos.
  - O fluxo atual continua com o aviso de sempre.
- **Limpeza** (`lib/data/user/user_database_staging_cleanup.dart`): remove
  só `tentativa_*` com estrutura conhecida e dispensável. Roda depois de
  `V1Ready`, com marcador `pronto` e backup oficial verificado; o relatório
  fica em `lastCleanup`.
- **Ativação preparada** (`lib/data/user/minha_feira_v1_activation.dart`):
  `MinhaFeiraV1Activation.createStore()`, não usada. A diferença do
  `main.dart` e o plano de reversão estão no documento.

### Decisões técnicas e por quê
- **O painel não muda o fluxo atual.** Uma primeira versão mostrava o
  painel nas subtelas também no fluxo antigo, e a regressão
  (`minha_feira_store_failure_test`) apontou. Agora as subtelas só mudam
  no v1, e o erro do fluxo antigo mostra o aviso de antes.
- **A interface conhece só o tipo do erro** (`UserDatabaseUnavailable`).
  O teste de ativação passou a barrar apenas os símbolos que montam ou
  executam o fluxo v1.
- **Limpeza na dúvida, preserva:** um `pub` com cópia de outro S0 pode
  guardar dados de outro momento.
- **Reversão depois da migração não é voltar o `main.dart`:** o teste
  "REVERSÃO" mostra que o app antigo lê o v1, mas não grava.

### Como testar
```
flutter test test/features/minha_feira/minha_feira_status_test.dart
flutter test test/data/user/user_database_staging_cleanup_test.dart
flutter test test/data/user/user_database_v1_activation_test.dart
flutter test test/features/minha_feira/
flutter test
flutter analyze
```

### Resultados dos testes
- **Interface:** 10 aprovados.
- **Limpeza:** 13 aprovados.
- **Ativação:** 5 aprovados (proibição no `main.dart`, código fora de
  `lib/data/user`, fluxo legado, demonstração da ativação e reversão).
- **Store v1:** 19 aprovados.
- **Suíte completa:** 1.699 aprovados e 1 pulado (o mesmo de antes).
  `flutter analyze` sem problemas. O `lib/main.dart` não tem diferença.

### Problemas encontrados e como foram resolvidos
- **Regressão no fluxo atual:** a subtela "Meus gastos" passou a trocar o
  conteúdo pelo painel depois de um erro de abertura. Corrigido com
  `blocksSubscreen`, que só atua no v1, e com o aviso antigo para o fluxo
  legado.

### Pendências / próximos passos
- **Tempo máximo da preparação:** o coordenador não aplica os 15 s. Pela
  estimativa, o risco aparece por volta de 10.000 linhas.
- **API 24:** não validada.
- **Procedimento P8** (restauração manual a partir do backup).
- **Ativação no `main.dart` e commit:** aguardam autorização.

## [F5.3.2C / Consolidação técnica] Plano de commits e ensaio P8 — 2026-11-03

### O que foi implementado
- Criados `docs/F5.3.2C_consolidacao.md` (plano de quatro commits, arquivos,
  achados e checklist), `docs/F5.3.2C_P8_restauracao_manual.md` (procedimento
  controlado) e `test/data/user/user_database_p8_rehearsal_test.dart`.
- Nenhum código de produção alterado nesta tarefa. As mudanças anteriores
  dos Blocos A/B/C/D e preparação foram preservadas. `main.dart` continua v0.

### Decisões técnicas e por quê
- P8 permanece manual: confirmação explícita de perda de dados posteriores,
  exclusividade operacional comprovada, selo físico e S0 lógico validados,
  evidência integral antes da quarentena, auxiliares antigos separados e
  marcador `preparando/migracao` vinculado ao S0 restaurado.
- O auxiliar do ensaio é privado e cria seu próprio diretório temporário;
  não aceita caminho do banco real. Não é ferramenta de restauração Android.
- Não corrigir silenciosamente os defeitos encontrados nesta consolidação:
  registrá-los para implementação e auditoria antes da ativação.
- Commits propostos por dependência atual, não por recortes cronológicos que
  deixariam imports quebrados. Staging e commits não foram executados.

### Como testar
```text
flutter test --no-pub test/data/user/user_database_p8_rehearsal_test.dart --reporter expanded
flutter test --no-pub --reporter compact
flutter analyze --no-pub
git diff --check
```
- Nesta sessão, Flutter não estava no PATH. A execução usou o `dart.exe`
  do SDK em `C:/Users/Alexsandro/Downloads/flutter_windows_3.47.5-stable/flutter/`
  com `bin/cache/flutter_tools.snapshot` e os mesmos argumentos. A tentativa
  inicial restrita não acessava o lockfile; a execução autorizada com acesso
  ao SDK funcionou. Nenhuma dependência instalada.

### Resultados dos testes
- P8: **5/5 aprovados**, só bancos fictícios: confirmação obrigatória,
  conexão aberta recusada, adulteração recusada, restauração fiel com evidência
  e interrupção após quarentena sem restauração automática.
- Suíte completa: **1.704 aprovados, 1 pulado**, nenhuma falha.
- `flutter analyze --no-pub`: **No issues found**.
- Após a suíte/analyze, o cenário P8 foi fortalecido para migrar a fixture
  para v1 antes de registrar o gasto posterior ao backup. P8 **5/5 reexecutado
  e aprovado** nessa versão final. Não houve mudança de produção; a suíte
  completa e analyze não foram repetidos após esse ajuste exclusivo da fixture.
- `git diff --check`: limpo (avisos de conversão LF/CRLF, sem erros).

### Problemas encontrados e como foram resolvidos
- **Retry real bloqueado:** `open()` ativa `_opening` antes de `prepare()`,
  enquanto este exige `!_opening` para repetir uma preparação recusada.
  Confirmado por inspeção; não corrigido. Falta teste store → coordenador real.
- **Limpeza insuficientemente conservadora:** aceita selo igual sem conferir
  o arquivo `.bak` local nem journal pendente antes de remover o staging.
  Confirmado por inspeção; não corrigido.
- **Recuperação Android:** abertura gravável do original com handler padrão
  de corrupção, preservando só journal e hashes. A perda possível em corrupção
  não foi reproduzida no aparelho; falta preservação integral anterior ou
  recusa segura. Registrado como bloqueio de segurança para ativação.

### Pendências / próximos passos
- Corrigir e testar os três pontos antes de ativar v1; manter a preparação
  desligada até revisão independente.
- Decidir comportamento da preparação prolongada (15 s não são aplicados)
  sem tratar timeout como cancelamento de SQLite.
- Validar API 24 ou decidir explicitamente o suporte de ativação.
- P8 no dispositivo exige confirmação e controle real de todos os processos;
  o ensaio FFI não prova isso nem atomicidade contra queda de energia.
- Plano de commits aguarda aprovação. Nenhum staging, commit, push, APK,
  instalação ou acesso a dados reais. Itens locais preservados.

## [F5.3.2C / Auditoria Codex] Correção de 3 bloqueios: nova tentativa, limpeza e preservação antes da recuperação — 2026-11-03

### O que foi implementado
- **Bloqueio 1 (médio), "tentar novamente" inoperante**
  (`user_database_coordinator.dart`):
  - *Causa:* a abertura ativava `_opening`, e a nova preparação exigia
    `!_opening`, então a tentativa manual devolvia o resultado antigo.
  - *Correção:* `_preparing` controla a preparação em andamento,
    separadamente da abertura. Chamadas simultâneas recebem o mesmo
    `Future`, e `_last` é invalidado enquanto a nova tentativa corre.
  - *Novo:* contador `preparationsStarted`.
- **Bloqueio 2 (médio), limpeza sem validar o backup local**
  (`user_database_staging_cleanup.dart`):
  - `pub/` precisa estar vazio ou ter exatamente o par `bak` + selo, com
    selo igual ao oficial **e** `verifySeal()` sobre o `.bak` local.
  - A cópia de verificação precisa ser só `candidato.db`, com tamanho e
    SHA-256 iguais aos do oficial.
  - Qualquer auxiliar SQLite (inclusive `-journal`), arquivo desconhecido
    ou par incompleto preserva a pasta inteira.
- **Bloqueio 3 (alto), preservação insuficiente antes da recuperação**
  (`user_database_recovery.dart`, reescrito, e o novo
  `user_database_exclusivity.dart`):
  1. **Exclusividade, garantida à parte:** trava de recuperação por
     caminho; registro das conexões de uso entregues pelo coordenador;
     nenhum arquivo `<banco>-*` além do `-journal`. O
     `SQLITE_READONLY_ROLLBACK` só confirma que a recuperação é
     necessária.
  2. **Captura integral:** banco e journal copiados para
     `banco_anterior.bin` e `journal_anterior.bin`, nomes que o SQLite não
     associa. Os SHA-256 das cópias são conferidos, e o original é
     conferido de novo depois da cópia.
  3. **Necessidade:** a abertura somente leitura precisa falhar com
     `SQLITE_READONLY_ROLLBACK`.
  4. **Ensaio:** o par é reconstruído com os nomes corretos em `ensaio/` e
     aberto com a mesma fábrica e as mesmas opções que o original.
  5. **Revalidação:** trava, conexões, auxiliares, hashes e necessidade,
     todos de novo.
  6. **Original:** só `integrity_check` e `user_version`; depois, confere
     que o arquivo existe, que o journal não tem pendência e que a
     integridade deu `ok`.
- **Preparação:** uma recusa transitória da recuperação vira
  `recuperacaoAdiada` (com nova tentativa); uma recusa estrutural ou falha
  no original bloqueia sem botão.

### Decisões técnicas e por quê
- **O ensaio não é garantia:** é pré-requisito. Por isso o original é
  revalidado antes da abertura com escrita.
- **Handler destrutivo do Android:** o `sqflite_android` abre em modo
  gravável com o tratamento padrão de corrupção, que apaga o arquivo, e
  não oferece outro (só a abertura somente leitura tem um handler inócuo).
  Uma abertura nativa com handler próprio exigiria um canal Kotlin, não
  implementado. A mitigação: o ensaio pelo mesmo caminho absorve a
  corrupção numa cópia, e a evidência integral sobrevive a uma deleção do
  original.
- **Evidência não é backup** e nunca é restaurada automaticamente.

### Como testar
```
flutter test test/data/user/user_database_recovery_test.dart
flutter test test/data/user/user_database_staging_cleanup_test.dart
flutter test test/data/user/minha_feira_store_v1_test.dart
flutter test test/data/user/user_database_v1_protocol_test.dart
flutter test
flutter analyze
git diff --check
```

### Resultados dos testes
- **Bloqueio 1:** 3 testes novos no store v1 (total 22 aprovados).
  - Com o coordenador real: o `load` falha, a condição é corrigida e o
    `retry` prepara de novo e carrega.
  - Com dois `retry` e um `prepare` manual simultâneos, só uma nova
    preparação acontece (`preparationsStarted` = 2) e há no máximo 1
    conexão aberta.
  - O resultado anterior é anulado durante a nova tentativa.
  - Um bloqueio sem ação manual não prepara de novo.
- **Bloqueio 2:** 7 testes novos (total 20 aprovados): `.bak` adulterado
  com selo intacto, `.bak` ausente, journal no `pub` e na verificação,
  cópia com bytes diferentes, arquivo desconhecido e preservação física de
  backup oficial, marcador e evidências.
- **Bloqueio 3:** 10 testes novos (total 27 aprovados):
  - evidência integral byte a byte;
  - falha na cópia, sem nenhuma abertura gravável do original;
  - original alterado durante a captura;
  - handler destrutivo no ensaio, com o original intacto e nunca aberto
    com escrita;
  - handler destrutivo no original, com a evidência íntegra e nada
    restaurado;
  - corrupção, recusada no ensaio com `SQLITE_CORRUPT` (11);
  - super-journal inesperado;
  - conexão de uso aberta;
  - recuperação concorrente;
  - magic presente sem necessidade real de desfazer.
- **Ensaios P8:** 2 testes novos (original apagado e original recriado
  vazio): recusa controlada, sem botão, com backup e marcador intactos e
  nada restaurado.
- **Suíte completa:** 1.726 aprovados e 1 pulado (o mesmo de antes).
  `flutter analyze` sem problemas. `git diff --check` sem problemas.
  `lib/main.dart` sem diferença.

### Problemas encontrados e como foram resolvidos
- **Dois testes mal escritos:** um comparava records de mapas (igualdade
  por identidade); outro simulava o escritor entre as cópias, o que a
  conferência das cópias já pegava. Corrigidos para provar o que
  pretendiam.
- **`pubspec.lock` regravado** pelas ferramentas do Flutter, sem diferença
  de conteúdo.

### Pendências / próximos passos
- **Validação Android** desta nova recuperação (ensaio com o handler real):
  não executada, porque instalar APK não estava autorizado.
- **Exclusividade entre processos:** não verificável pelo Dart. No Android,
  vale a pasta privada do app, com processo único.
- **API 24, tempo máximo da preparação e procedimento P8 manual.**
- **Commits:** aguardam autorização.

## [F5.3.2C] — Validação Android da recuperação corrigida (R1–R6) — 2026-11-03

### O que foi implementado
Nenhum código de produção foi alterado. A validação usou o app de sondas
`com.expogo.sondasv1`, que fica fora do repositório e foi removido ao final.
- Os 25 arquivos de produção usados pelo harness (`lib/data/user/*.dart` e
  `lib/core/fair_edition.dart`) foram copiados do commit `6adb994` por
  `git show` e conferidos por SHA-256 contra os blobs do commit.
- O harness ganhou o modo `recuperacao` (R1–R5). O R6 usa o M09 "escrita".

Todos os bancos usados são fictícios.

### Decisões técnicas e por quê
- **Hot journal real em R1–R5:** banco e journal foram copiados pelo próprio
  processo com a transação aberta e páginas já transbordadas (cache de 2
  páginas), a mesma técnica dos testes desktop. O R6 usa o encerramento
  real do processo.
- **Fábrica espiã:** envolve a fábrica real do sqflite só para registrar as
  aberturas graváveis. Assim o ensaio e o original passam pelo mesmo
  caminho de abertura do Android.
- **Critério do R6 corrigido:** a primeira execução saiu reprovada por
  defeito no critério do harness, não no produto. O diagnóstico usava o
  inspetor, que captura o erro e devolve `ilegivel`, e por isso o texto
  nunca conteria "776". A conferência passou a ser uma consulta somente
  leitura direta, e o R6 foi repetido. O relatório da primeira execução
  foi preservado.

### Como testar
No app de sondas (fora do repositório):
- `run_modo.sh recuperacao` executa R1–R5;
- `run_m09.sh escrita` executa o R6, com encerramento real do processo.

Aparelho: Xiaomi 2303ERA42L, Android 15, SQLite 3.44.5.

### Resultados dos testes
- **R1 (preservação), aprovado.**
  - A leitura somente leitura falha com `SQLITE_READONLY_ROLLBACK` (776) e
    não altera o par.
  - `banco_anterior.bin` e `journal_anterior.bin` são iguais byte a byte ao
    par anterior: banco de 401.408 bytes, journal de 268.832 bytes, modo
    `persist`.
  - Os hashes estão registrados no `estado_anterior.json`.
- **R2 (recuperação), aprovado.**
  - `RecoveryDone` em 332 ms.
  - Os dados voltam ao último estado confirmado: 0 linhas alteradas,
    `integrity_check` = `ok`, journal sem pendência.
  - A segunda execução retorna `RecoveryNotNeeded`.
- **R3 (ensaio isolado), aprovado.** Houve exatamente 2 aberturas
  graváveis: primeiro o ensaio, depois o original. O `ensaio.json`
  registra integridade `ok`.
- **R4 (corrupção), aprovado.**
  - O ensaio falhou com `SQLITE_CORRUPT` (11).
  - **O tratamento destrutivo do Android apagou de fato o banco e o journal
    do ensaio.** É o risco previsto, agora observado no aparelho.
  - O original ficou igual byte a byte e nunca foi aberto com escrita; a
    evidência ficou íntegra.
- **R5 (exclusividade), aprovado.**
  - Uma conexão de uso aberta leva a recusa sem nenhuma abertura gravável.
  - Com a trava já tomada, também há recusa sem nenhuma abertura gravável.
  - Duas recuperações concorrentes resultaram em 1 `RecoveryDone` e 1
    recusa ("outra recuperação…"), com o original aberto uma única vez.
- **R6 (evidência com encerramento real), aprovado na segunda execução.**
  - O diagnóstico somente leitura dá 776 e não altera o par.
  - `RecoveryDone` pelo protocolo; a evidência é igual ao par interrompido
    e o ensaio dá `ok`.
  - Resultado `V1Ready`, com os dados sem perda nem duplicação: 502
    favoritos, 502 visitas e 2.002 gastos.
- **ExpoGo instalado:** `versionCode=1` e
  `lastUpdateTime=2026-11-02 00:51:28`, iguais antes e depois. Ele não foi
  aberto nem modificado.
- **Repositório:** `lib/main.dart` sem diferença desde `d939f23`; nenhum
  commit novo.

### Problemas encontrados e como foram resolvidos
- **Instalação recusada:** a primeira tentativa foi recusada pelo HyperOS
  (`INSTALL_FAILED_USER_RESTRICTED`). Funcionou quando o usuário repetiu a
  tentativa com o aparelho em mãos.
- **Critério do R6:** a reprovação inicial veio do critério do harness
  (descrito acima) e foi corrigida no próprio harness.

### Pendências / próximos passos
A recuperação corrigida está validada no Android. Para a ativação v1
continuam pendentes:
- validar a API 24;
- decidir o tempo máximo da preparação;
- validar o P8 em dispositivo;
- obter autorização específica para alterar o `main.dart`.

## [F5.3.2C] — P8 no Android, preparação prolongada e API 24 — 2026-11-03

### O que foi implementado
- **Registro R1–R6:** commit local `4515ffa`, só documentação
  (`docs/F5.3.2C_ativacao_v1.md` §8 e a entrada anterior deste log).
- **P8 no Android:** port do ensaio desktop para o app de sondas (fora do
  repositório), com os casos P8a–P8f. Ele foi compilado, mas não executado:
  o HyperOS recusou a instalação.
- **Preparação prolongada:** o texto do painel "Preparando seus dados"
  deixou de prometer duração (`lib/features/minha_feira/minha_feira_status.dart`).
  O teste `minha_feira_status_test.dart` passou a verificar que nenhum prazo
  é exibido.
- **Documentação:** `docs/F5.3.2C_ativacao_v1.md` §9 (P8), §10 (decisão
  sobre a preparação prolongada) e §11 (API 24).

### Decisões técnicas e por quê
- **Preparação sem timeout.** Cancelar uma transação SQLite no meio não traz
  segurança além do rollback e do journal, e cria um estado incerto. O fluxo
  v1 já não tem timeout; o orçamento do gate só limita tentativas
  adicionais.
- **Ajuste do texto do painel.** Ele é a única mudança de produção, porque o
  comportamento já atendia às demais condições: assíncrono, sem
  concorrência e com o estado visível até o fim. Esse painel só aparece no
  fluxo v1.
- **P8 no Android, port do ensaio.** O port acrescenta três verificações ao
  ensaio desktop:
  - selo adulterado;
  - interrupção por encerramento real do processo;
  - reabertura pela preparação normal depois da restauração (o passo 7 do
    procedimento).

### Como testar
- `flutter test --no-pub test/features/minha_feira/minha_feira_status_test.dart`
- `flutter test --no-pub`
- `flutter analyze --no-pub`

### Resultados dos testes
- **Teste do painel:** 10 aprovados.
- **Suíte completa:** 1.726 aprovados e 1 pulado (link simbólico no
  Windows).
- **`flutter analyze`:** sem problemas.
- **P8 no Android:** não executado (ver abaixo).
- **ExpoGo instalado:** `versionCode=1` e
  `lastUpdateTime=2026-11-02 00:51:28`, inalterado.

### Problemas encontrados e como foram resolvidos
- **Instalação do app de sondas:** o HyperOS recusou duas vezes
  (`INSTALL_FAILED_USER_RESTRICTED`). Pela regra vigente, nada foi
  contornado; a impossibilidade ficou registrada.
- **Promessa de prazo:** a inspeção do fluxo de preparação encontrou o texto
  "Isso leva só alguns segundos.", que prometia duração. Ele foi corrigido.

### Pendências / próximos passos
- Executar o P8 no Android (o port está pronto).
- API 24: a inspeção estática não achou impedimento, mas a versão **não foi
  validada**. Ficam por confirmar o texto gravado depois do `ADD COLUMN`, o
  código 776 na mensagem e o modo do journal.
- As mudanças desta etapa (§9–§11, texto do painel e teste) estão sem
  commit, à espera de autorização.

## [F5.3.2C] — P8 executado no Android 15 — 2026-11-03

### O que foi implementado
Nenhum código de produção foi alterado.
- **Commit `ba5a941`:** preparação prolongada, API 24 e a correção do
  painel.
- **Execução no aparelho:** o port do ensaio P8 rodou no app de sondas
  `com.expogo.sondasv1`, com os arquivos de produção do `6adb994`
  (inalterados até o `ba5a941`), em seis casos, P8a–P8f.
- **Registro:** os resultados estão em `docs/F5.3.2C_ativacao_v1.md` §12.

### Decisões técnicas e por quê
- **Port fiel do ensaio desktop.** O ensaio
  `user_database_p8_rehearsal_test.dart` foi portado como estava, com três
  acréscimos:
  - selo adulterado, com o `.bak` íntegro;
  - interrupção por encerramento real do processo logo depois da
    quarentena;
  - reabertura pela preparação normal depois da restauração (o passo 7 do
    procedimento).
- **Nomes dos bancos.** O banco fictício se chama `ficticio_usuario.db`,
  porque o harness recusa qualquer caminho com `expogo_usuario`.

### Como testar
No app de sondas (fora do repositório):
- `run_modo.sh p8` executa P8a–P8e;
- `run_modo.sh p8f_armar`, seguido de `am force-stop` só das sondas e de
  `run_modo.sh p8f_retomar`, executa o P8f.

### Resultados dos testes
- **P8a, P8b, P8c e P8d (recusas), aprovados.** Todos recusam antes de criar
  qualquer evidência ou quarentena, com o estado atual intacto. O P8d é
  recusado na validação da cópia ("S0 diverge do selo"), mesmo com o
  `verifySeal` aprovado.
- **P8e (restauração completa), aprovado.**
  - A restauração levou 366 ms.
  - Evidência igual byte a byte; quarentena com o conjunto antigo;
    auxiliares fora do caminho operacional.
  - O dado posterior ao backup sumiu do banco restaurado, mas continua na
    evidência; `seq` = 90.
  - Na reabertura, a preparação chega a `V1Ready` com o backup
    reaproveitado.
- **P8f (interrupção real), aprovado.**
  - Na retomada, o banco está ausente; evidência, quarentena e backup estão
    íntegros.
  - A preparação de produção recusa com `backupSemBanco`, sem restaurar nem
    recriar o banco.
- **ExpoGo instalado:** inalterado (`versionCode=1`,
  `lastUpdateTime=2026-11-02 00:51:28`).
- **Repositório:** `main.dart` sem diferença desde `d939f23`.

### Problemas encontrados e como foram resolvidos
- **Instalação recusada pelo HyperOS:** o aparelho recusou a instalação
  (`INSTALL_FAILED_USER_RESTRICTED`) com a tela bloqueada e quando o aviso
  não foi aceito. Funcionou com o aparelho desbloqueado e o aviso aceito
  pelo usuário. Nenhuma configuração foi alterada.

### Pendências / próximos passos
- Auditoria final do Codex.
- API 24 não validada.
- Ativação controlada no Android 15, que depende de autorização explícita.
- Este registro está sem commit, à espera de autorização.

## [F5.3] — Ativação da migração v1 no código-fonte — 2026-11-03

### O que foi implementado
- **Commit documental `683761b`:** registro do P8a–P8f executado no Android
  15. Ele não contém código.
- **`lib/main.dart`:** o store passa a ser criado por
  `MinhaFeiraV1Activation.createStore()..load()`, no lugar de
  `MinhaFeiraStore()..load()`. O import correspondente foi acrescentado.
  Nenhum outro mecanismo de migração foi criado, nenhum SQL manual foi
  executado e nenhuma regra mudou.
- **`test/data/user/user_database_v1_activation_test.dart`:** o teste que
  exigia o store legado agora exige que o `main.dart` use o fluxo v1 **só**
  pelo ponto de entrada preparado. A proteção continua: o `main.dart` não
  pode mencionar coordenador, preparação, migrador nem protocolo, e nenhum
  outro código fora de `lib/data/user/` pode usar a ativação.
- **Comentários atualizados** (sem mudança de código) em
  `minha_feira_store.dart`, `minha_feira_v1_activation.dart` e
  `user_database_coordinator.dart`. Eles afirmavam que o fluxo v1 não era
  usado.

### Decisões técnicas e por quê
- **Troca de uma linha, como planejado no `docs/F5.3.2C_ativacao_v1.md`
  §2.** Toda a lógica (marcador, recuperação, backup, migração, limpeza e
  painel de situação) já estava testada no desktop e validada no Android 15
  (R1–R6, P8a–P8f).
- **Teste de arquitetura mantido.** Ele foi invertido no ponto de entrada,
  em vez de removido, para impedir que o app monte o fluxo por fora da
  ativação preparada.

### Como testar
- `flutter test --no-pub test/data/user/ test/features/minha_feira/`
- `flutter test --no-pub`
- `flutter analyze --no-pub`
- `git diff --check`
- `flutter build apk --debug --no-pub`

### Resultados dos testes
- **Teste de ativação:** 5 aprovados.
- **Migração e Minha Feira:** 678 aprovados e 1 pulado.
- **Suíte completa, 1ª execução:** 1.725 aprovados e **1 falha**, em
  `visitas_swipe_test.dart` ("o status persiste ao fechar e reabrir o
  armazenamento").
- **Suíte completa, 2ª execução:** 1.726 aprovados e 1 pulado.
- **`flutter analyze`:** sem problemas.
- **`git diff --check`:** limpo.
- **Build:** APK debug compilado (`com.expogo.expogo`, `versionCode` 1,
  SHA-256 `e141db12…a73a2e`). Não foi instalado nem executado.

### Problemas encontrados e como foram resolvidos
A falha da 1ª execução da suíte foi investigada:
- **Sem relação com a ativação:** o teste usa o store legado com FFI numa
  pasta temporária e não importa o `main.dart`. As demais alterações em
  `lib/data/` são só comentários (0 linhas de código).
- **Sem reprodução isolada:** o arquivo, rodado sozinho, passou 5 de 5
  vezes.
- **Sem reprodução na suíte:** a suíte completa repetida passou.

Conclusão: instabilidade de tempo de um teste de gesto sob a carga da
suíte. Ela ficou registrada como observação, sem alteração.

### Pendências / próximos passos
- **Commit das alterações de ativação:** à espera de autorização.
- **Instalação no aparelho real (Etapa 2):** não autorizada. Ela segue o
  checklist operacional apresentado nesta entrega.
- **API 24:** continua não validada.

## [F5.3] — Etapa 2: verificações preliminares e plano de backup externo — 2026-11-03

### O que foi implementado
- **Commit local da ativação:** `a561efb`.
- **Verificações no aparelho, só leitura:**
  - identidade do pacote, versão e flags;
  - espaço livre;
  - certificado do APK instalado, comparado com o do APK novo;
  - disponibilidade do `run-as`.
- **Procedimento de backup externo:** escrito como script, fora do
  repositório, e **não executado**.

Nenhum arquivo de dados do app foi listado, lido ou alterado.

### Decisões técnicas e por quê
- **Cópia da pasta `databases/` inteira, num único `tar`.** O banco do
  visitante isolado pode não conter todas as transações confirmadas (WAL)
  nem estar consistente (hot journal). A unidade da evidência é o conjunto
  completo: banco, `-journal`/`-wal`/`-shm`, preparação e container, com os
  nomes originais.
- **Manifestos de hashes no aparelho, antes e depois da cópia.** Detectam
  qualquer mudança durante a cópia. Cada arquivo extraído no PC é conferido
  contra o manifesto do aparelho.
- **Recuperabilidade testada numa cópia de trabalho.** O SQLite pode desfazer
  o journal ou incorporar o WAL na cópia de trabalho; nunca no conjunto
  extraído, que fica somente leitura, nem no aparelho.

### Como testar
Ainda não executado. Após autorização:
`backup_externo_v0.sh <pasta_nova> [--parar-app]`.

### Resultados dos testes
- **Antes do commit:** `git diff --check` limpo; 678 aprovados e 1 pulado
  em `test/data/user/` e `test/features/minha_feira/`; `flutter analyze` sem
  problemas.
- **Aparelho:**
  - Android 15 (API 35);
  - `com.expogo.expogo` com `versionCode=1`, `versionName=1.0.0` e
    `lastUpdateTime=2026-11-02 00:51:28`;
  - `pkgFlags` com `DEBUGGABLE` e `ALLOW_BACKUP`;
  - app fora de execução;
  - 104 GB livres em `/data`.
- **Assinatura:** o APK instalado e o novo têm o mesmo certificado
  (`CN=Android Debug`, SHA-256 `acaa1beca9bf…0e420dd40b`) e o mesmo pacote e
  `versionCode`.

### Problemas encontrados e como foram resolvidos
Nenhum.

### Pendências / próximos passos
- Autorização para executar o backup externo.
- Depois do backup, autorização para instalar a versão ativada
  (`adb install -r`) e para a primeira abertura, conforme o checklist.

## [F5.3] — Etapa 2: backup externo verificável dos dados reais (v0) — 2026-11-03

### O que foi implementado
Foi executado o backup externo dos dados do ExpoGo instalado no Android 15
(`com.expogo.expogo`, `versionCode` 1), só com leitura no aparelho. A pasta
`databases/` foi copiada inteira para uma pasta persistente no computador,
fora do repositório e dos temporários. Junto com a cópia ficaram:
- os manifestos do aparelho, de antes e de depois da cópia;
- a conferência de hashes no computador;
- a verificação de recuperabilidade numa cópia de trabalho.

O caminho fica registrado só na pasta de backups do usuário, não neste log.

### Decisões técnicas e por quê
- **Correção no script antes da execução:** o `adb exec-out` junta os
  argumentos numa só linha, o que desfaria a citação. O comando passou a ir
  inteiro entre aspas simples, o padrão já validado nas sondas.
- **Classificação conferida com o inspetor de produção:** uma cópia de
  trabalho foi classificada pelo `UserDatabaseInspector`, a partir de um
  `git archive` do HEAD fora do repositório, para confirmar que a
  preparação v1 encontrará um v0 reconhecido. A cópia temporária foi apagada
  em seguida.

### Como testar
`backup_externo_v0.sh <pasta_nova>` (cópia do script guardada com o backup).

### Resultados dos testes
- **Conteúdo:** 4 arquivos, 812.032 bytes; `databases.tar` com 815.616
  bytes.
  - `expogo_usuario.db`: 45.056 bytes.
  - `expogo_usuario.db-journal`: 512 bytes.
  - `expogo.db` (base espacial, derivada): 765.952 bytes.
  - `expogo.db-journal`: 512 bytes.
- **Estabilidade:** manifesto A igual ao B (antes e depois da cópia) e igual
  a um manifesto C tirado depois da verificação; pacote igual antes e
  depois.
- **Hashes:** os 4 arquivos conferem no computador.
- **Recuperabilidade (cópia de trabalho):**
  - `integrity_check` = `ok`;
  - `user_version` = 0;
  - tabelas: `android_metadata` 1, `favoritos` 0, `gastos` 1,
    `preferencias` 1, `sqlite_sequence` 1, `visitas` 8;
  - classe pelo inspetor de produção: `v0Completo`.
- **Journal e WAL:** o `-journal` é **residual** (magic zerado), sem
  pendência; não há `-wal` nem `-shm`. Não existe pasta de preparação nem
  container de backup, o esperado para um v0.
- **Aparelho:** `versionCode=1`, `lastUpdateTime=2026-11-02 00:51:28`,
  inalterado.

### Problemas encontrados e como foram resolvidos
O defeito de citação do script foi encontrado na revisão anterior à
execução e corrigido antes de rodar.

### Pendências / próximos passos
Autorização para instalar a versão ativada (`adb install -r`) e para a
primeira abertura com a migração real.

## [F5.3] — Ativação controlada real do SQLite v1 no Android 15 — 2026-11-03

### O que foi implementado
- **App atualizado:** o ExpoGo instalado no aparelho Android 15 validado
  (serial `8PGMNZIBDUHMRKTW`) recebeu a versão com o fluxo v1 ativado, por
  `adb install -r`.
- **APK:** debug, compilado do commit `a561efb822d17aeaa871381083041eba1e573c9e`
  (código idêntico ao HEAD), SHA-256
  `c672b02827a63e32c2a8ee7b96db9231c9590643ead87fe54fea3096559565e1`. O
  `kernel_blob.bin` contém `MinhaFeiraV1Activation.createStore()..load()` e
  não contém o store legado.
- **Migração:** a migração v0 → v1 foi executada pelo próprio app, na
  primeira abertura.

Nenhum código foi alterado nesta etapa.

### Decisões técnicas e por quê
- **Verificação sempre sobre cópias consistentes.** Com o app parado, a
  pasta `databases/` foi copiada inteira via `run-as tar`, com manifestos
  SHA-256 antes e depois da cópia. O banco real nunca foi aberto por
  ferramenta externa.
- **Código de produção nas conferências.** Selo, S0 e classe foram
  conferidos com o código de produção, numa cópia do HEAD por
  `git archive`, fora do repositório. A comparação lógica foi feita campo a
  campo contra o backup externo.

### Como testar
Ver o procedimento acima (manifestos, `tar`, conferência de hashes e
verificação em cópias de trabalho).

### Resultados dos testes
- **Pré-condições:** todas aprovadas.
  - serial, Android 15 / API 35, pacote `com.expogo.expogo`, `versionCode`
    1;
  - mesma assinatura (`CN=Android Debug`, SHA-256 `acaa1bec…0e420dd40b`);
  - app parado e sem processos do uid;
  - 104 GB livres;
  - backup externo reconferido (tar `a2b2a8d3…5bb1a599`, 4 arquivos OK,
    manifestos A = B = C);
  - aparelho idêntico ao manifesto do backup.
- **Instalação:** `Success`; mesmo pacote e assinatura; `firstInstallTime`
  preservado; `lastUpdateTime` `2026-11-03 17:48:26`. Logo após a
  instalação, os dados estavam idênticos ao backup.
- **Migração:** o marcador passou de ausente para `preparando/migracao` e
  daí para `pronto`/`concluida`, com 1 tentativa e 0 interrupções. Não há
  erros do app no logcat.
- **Estrutura pós-migração:**
  - `user_version` = 1, classe `v1Completo`, `integrity_check` = `ok`;
  - container `expogo_usuario.v0.backup/` com `.bak` e selo, e `verifySeal`
    aprovado;
  - S0 do backup externo = S0 do `.bak` = S0 do selo = S0 do marcador
    (`5fc99e4e…5b30ee2`);
  - nenhuma `tentativa_*` sobrando, nenhuma tabela `*_v0` sobrando, e os 2
    gatilhos presentes.
- **Dados logo após a migração (antes dos testes funcionais):** conteúdo
  lógico **idêntico** ao v0.
  - 8 visitas e 1 gasto, campo a campo, na edição `abcasa-2026`;
  - 0 favoritos;
  - `preferencias` idêntica;
  - orçamento migrado para `orcamentos` (1 linha, `abcasa-2026`, mesmo
    valor);
  - `sqlite_sequence` preservada.
- **Reabertura:** um novo processo abriu o fluxo v1, e nenhum arquivo mudou
  (banco, marcador e backup). Não houve nova migração.
- **Validação funcional:** feita pelo usuário. Minha Feira abriu sem
  bloqueio, com as 8 visitas, o gasto e o orçamento preservados; a ação de
  favoritar e desfavoritar funcionou.
- **Verificação final, em cópia consistente depois dos testes:**
  - só o `expogo_usuario.db` mudou; marcador, `.bak`, selo e journals
    ficaram iguais byte a byte;
  - `user_version` = 1, `integrity_check` = `ok`, selo válido;
  - `preferencias` e orçamento preservados.
  - **Divergências em relação ao esperado**, todas com `criado_em` posterior
    à migração (entre 20:52 e 20:53 UTC) e na edição `abcasa-2026`:
    - **1 favorito** presente, quando o esperado era 0;
    - **1 gasto novo**, id 8 (a sequência continuou do histórico, 7 → 8);
    - **2 visitas** marcadas como visitadas.
  - Os registros históricos estão intactos nos campos não editados: as 8
    visitas mantêm todos os campos, exceto o `visitado` de 2 delas; o gasto
    id 7 está idêntico.

### Problemas encontrados e como foram resolvidos
- **Extração no PC:** o `tar` do PC tratou `C:` como host remoto. A falha
  foi só na extração local e foi resolvida com o caminho POSIX.
- **Escritas não confirmadas:** as divergências da verificação final não
  são da migração. Elas são escritas feitas pelo app depois dela e ficaram
  registradas para confirmação do usuário.

### Pendências / próximos passos
- **Classificação:** **PARCIAL**, até o usuário confirmar que o favorito que
  permaneceu, o gasto novo e as 2 visitas marcadas foram feitos por ele
  durante os testes. Se confirmado, a F5.3 fica concluída para o Android 15
  validado.
- **API 24 / Android 7:** não validada.
- **Fora desta etapa:** distribuição geral e testes em outros aparelhos.

## [F5.3] — Encerramento: SQLite v1 concluído no Android 15 validado — 2026-11-03

### O que foi implementado
- **Encerramento formal da ativação controlada.** Esta entrada fecha a
  classificação da entrada anterior ("Ativação controlada real do SQLite v1
  no Android 15"): **PARCIAL → CONCLUÍDA, para o Android 15 validado**. Pela
  regra deste log, a entrada anterior não foi editada.
- **Documentação:** status e §13 do `docs/F5.3.2C_ativacao_v1.md`.
- **Limpeza:** remoção das cópias de trabalho com dados reais usadas na
  verificação (scratchpad, fora do repositório).

### Decisões técnicas e por quê
As três divergências da verificação final eram operações legítimas, todas
gravadas depois da migração e na edição `abcasa-2026`:
- 1 gasto novo (id 8);
- 2 visitas marcadas como visitadas;
- 1 favorito mantido.

O usuário confirmou as três. Com isso, todos os critérios ficaram
atendidos.

### Como testar
Ver as entradas anteriores da F5.3 (procedimento de cópia consistente,
manifestos e verificações com o código de produção).

### Resultados dos testes
- **Dados preservados:**
  - as 8 visitas históricas (mesmos expositores e campos; só o `visitado`
    de 2 foi alterado pelo usuário);
  - o gasto histórico (id 7, idêntico);
  - a `preferencias` (idêntica);
  - o orçamento (migrado para `orcamentos`, na edição `abcasa-2026`, com o
    mesmo valor).
- **Uso depois da migração:** as gravações no fluxo v1 funcionaram (gasto,
  visitas, favoritos), e a sequência do AUTOINCREMENT continuou do
  histórico.
- **Reabertura:** não executou nova migração (marcador, backup e banco sem
  mudança).
- **Backups:** o backup externo (conferido antes e depois) e o backup
  interno (`verifySeal`, S0 igual ao do backup externo) foram validados.

### Problemas encontrados e como foram resolvidos
Nenhum novo.

### Pendências / próximos passos
- **API 24: NÃO VALIDADA.** A migração não está homologada para outras
  versões do Android.
- **Riscos residuais conhecidos** (ver `docs/F5.3.2C_ativacao_v1.md` §13):
  - o tratamento destrutivo de corrupção do Android, mitigado pelo ensaio e
    pela evidência;
  - o P8, manual e não atômico entre arquivos;
  - o app antigo, que não serve como reversão.

## [F6.2/E5] — Correções da auditoria E5 (concorrência e administração delegada) — 2026-11-03

### O que foi implementado
Correções dos quatro achados da auditoria E5 do Codex (parecer **NÃO
APTA**), detalhadas em `docs/ExpoGo_F62_Acesso_Expositores.md` §7.

- **`backend/app/exhibitor_access.py`:**
  - `_lock_team`, que trava o espaço, a edição e os vínculos e relê e
    revalida o ator, no lugar de `_require_team_manager`;
  - revogação condicional de convite;
  - emissão sob a trava do espaço;
  - revalidação de quem emitiu o convite, no aceite;
  - delegação: `DELEGATION`, `is_delegate`, `grantable_by`, `owner_only`;
  - portal para o acesso principal e os delegados (`portal_eligible`,
    `_revoke_portal_if_not_eligible`);
  - a suspensão do espaço encerra o portal dos delegados.
- **`backend/app/api_exhibitors.py`:** as rotas da equipe exigem
  `equipe.gerir`, sem o papel; o login no portal usa `portal_eligible`.
- **`backend/app/models.py`** e **migração `0013_convite_pendente_unico`:**
  índice único parcial de um convite pendente por espaço e e-mail.
- **Testes:**
  - novo: `backend/tests/test_e5_auditoria.py`, com 24 testes;
  - ajustados: `test_exhibitor_access.py`, em dois testes, por causa da
    regra nova;
  - corrigido o nome de função num comentário de
    `test_owner_spaces_race.py`.

### Decisões técnicas e por quê
- **O espaço como primeira trava de toda escrita da equipe** (`FOR NO KEY
  UPDATE`), a mesma das ações do administrador. Toda mudança de vínculo
  de um espaço fica em série, e o aceite (`FOR SHARE` no espaço) fica em
  série com todas. Uma ordem única evita deadlocks. A alternativa de travar
  só os vínculos não cobria o destinatário sem vínculo nem a suspensão do
  espaço.
- **Índice único parcial além da trava:** é a defesa no banco contra
  qualquer caminho futuro que escape da trava.
- **A delegação é uma permissão (`equipe.gerir`) de um funcionário, e não
  um papel novo.** Assim, a titularidade (o único `responsavel` ativo)
  continua intocada, e nenhuma migração de papéis é necessária.
- **Só o responsável mexe na delegação; o delegado concede só o que tem,
  sem a delegação.** Isso impede cadeias e autoelevação.
- **Convite de quem perdeu o poder de gestão deixa de valer no aceite.**
  Preferi isso a fechar os convites na revogação: a conferência no aceite
  cobre também a revogação do acesso principal pelo administrador.

### Como testar
- SQLite: `cd backend` e `.venv/Scripts/python -m pytest -q`.
- PostgreSQL descartável:
  `EXPOGO_PG_TEST_PORT=58433 docker compose -p expogo_f61_test -f docker-compose.test.yml up -d`,
  com `EXPOGO_TEST_ENV=1`, `EXPOGO_TEST_DB_CONFIRM=expogo_f61_test` e
  `EXPOGO_ADMIN_TEST_DATABASE_URL=postgresql+psycopg://expogo_test@127.0.0.1:58433/expogo_f61_test`;
  depois `.venv/Scripts/python -m pytest -q` e `docker compose … down`.

### Resultados dos testes
- **SQLite:** 529 aprovados, 72 pulados, 0 falhas.
- **PostgreSQL descartável:** 580 aprovados, 21 pulados, 0 falhas. Inclui a
  regressão da F6.1 e da F6.2, os testes de concorrência e os de migração
  (`upgrade`/`downgrade` completos).
- **E5:** os 24 testes passaram no PostgreSQL.
- **Código anterior:** os cenários de concorrência, rodados contra o
  código anterior numa worktree temporária, reproduziram os 4 defeitos:
  - convite criado num espaço suspenso;
  - convite emitido por um responsável já revogado;
  - convite aceito e revogado ao mesmo tempo, com resposta de sucesso;
  - dois convites pendentes para o mesmo e-mail.
- **Compilação e diff:** `compileall` ok; `git diff --check` limpo.

### Problemas encontrados e como foram resolvidos
- **Relatório da auditoria:** não estava disponível. As correções seguiram
  o resumo dos achados e a investigação do código.
- **Porta do PostgreSQL:** a 55433 está numa faixa de portas reservada pelo
  Windows (55367–55466). Usei a 58433 via `EXPOGO_PG_TEST_PORT`, sem
  alterar o sistema.
- **Testes antigos com a regra anterior:** dois testes de
  `test_exhibitor_access.py` exigiam que o responsável não pudesse
  conceder `equipe.gerir`. Foram atualizados para a regra aprovada,
  mantendo as demais proteções.

### Pendências / próximos passos
- Nova verificação técnica independente (Codex).
- Riscos residuais em `docs/ExpoGo_F62_Acesso_Expositores.md` §7.7.
- Commit à espera de autorização.

## [F6.2/E5] — Correções da segunda auditoria da E5 — 2026-11-03

### O que foi implementado
Complemento das correções da E5 (entrada anterior, mantida), depois da
auditoria de confirmação do Codex (parecer **NÃO APTA**). Detalhes em
`docs/ExpoGo_F62_Acesso_Expositores.md` §8.

- **`backend/app/identity.py`:**
  - `lock_accounts`, que trava várias contas juntas e em ordem crescente;
  - guarda `AccountLockOrderError` em `_lock_account`, com o registro das
    contas travadas na transação, limpo no fim dela;
  - `touch_sessions` ordenado por conta.
- **`backend/app/exhibitor_access.py`:**
  - `_lock_team` trava as contas do ator e do alvo até o commit e revalida
    `is_active` sob a trava;
  - `_check_issuance`: vínculo existente e convites substituídos na
    emissão;
  - `_check_pending_closable`, também na alteração direta;
  - o aceite revalida o emissor contra o vínculo existente e encerra o
    portal na retirada legítima da delegação.
- **Testes:**
  - `backend/tests/pg_sync.py` (novo): sincronização por PID e
    `pg_blocking_pids`;
  - `_em_ordem` e `test_accept_suspend_race.py` passaram a usá-la;
  - 14 testes novos em `test_e5_auditoria.py`, mais o teste de emissões
    simultâneas reescrito em três casos.

### Decisões técnicas e por quê
- **Contas numa única fase, em ordem crescente, logo depois dos vínculos.**
  A inversão vinha de travar contas em dois momentos (serviço e último
  uso). Ordenar só dentro de `set_staff_permissions` não resolveria, porque
  `touch_sessions` trava a conta do ator depois. Travando todas antes, o
  resto da transação só retrava.
- **Guarda de ordem em tempo de execução.** A garantia não depende de cada
  função: qualquer caminho, inclusive um futuro, que trave contas fora de
  ordem falha de imediato, em vez de causar um deadlock eventual. Um retry
  não foi usado como correção.
- **Emissão e alteração direta como decisões sobre o convite substituído e
  o vínculo existente.** Valem as mesmas regras da revogação e da alteração
  direta. Assim, a delegação só muda pelas mãos do responsável, qualquer
  que seja o caminho.

### Como testar
Como na entrada anterior, com o PostgreSQL descartável em
`EXPOGO_PG_TEST_PORT=58433`.

### Resultados dos testes
- **Testes da E5:** 38 aprovados no PostgreSQL; no SQLite, 22 aprovados e
  15 pulados (só no PostgreSQL).
- **PostgreSQL descartável completa:** 594 aprovados, 21 pulados, 0 falhas.
  Inclui a regressão da F6.1 e da F6.2, todos os testes de concorrência já
  com a sincronização por PID, e as migrações.
- **SQLite completa:** 537 aprovados, 78 pulados, 0 falhas.
- **Migração 0013 no PostgreSQL:**
  - duplicados com o mesmo instante;
  - o mais recente é preservado e os anteriores, revogados;
  - um convite aceito fica intacto;
  - nada é apagado;
  - o índice recusa um segundo pendente;
  - `downgrade` até a base.
- **Compilação e diff:** `compileall` ok; `git diff --check` limpo.

### Problemas encontrados e como foram resolvidos
- **Mesma brecha da Correção B em outro caminho:** na revisão, encontrei a
  alteração direta (`set_staff_*`), que fechava convites de delegação
  pendentes. Corrigida com a mesma regra.
- **Testes com expectativa errada:**
  - o teste antigo de emissões simultâneas esperava que o delegado
    substituísse um convite do dono com permissões que ele não tem. É
    exatamente o que a Correção B proíbe, e o teste foi reescrito com os
    casos legítimo e protegido;
  - um teste comparava o histórico com o texto errado do evento
    (`permissoes_alteradas`).
- **Heredocs com crases** quebravam no shell: os scripts de edição passaram
  a ser gravados em arquivo.

### Pendências / próximos passos
- Auditoria de confirmação do Codex.
- Riscos residuais em `docs/ExpoGo_F62_Acesso_Expositores.md` §8.7.
- Commit à espera de autorização.

## [F6.2/E5] — Consolidação das correções (auditoria final pendente) — 2026-11-03

### O que foi implementado
As correções da E5 (as duas entradas anteriores) foram consolidadas num
commit local, que inclui o código, a migração `0013`, os testes e a
documentação. Nenhum código novo foi escrito nesta tarefa.

### Decisões técnicas e por quê
Optei por consolidar sem a auditoria de confirmação do Codex, que estava
indisponível, para não bloquear o desenvolvimento. A revisão independente
continua possível sobre o commit. A E5 **não** foi declarada encerrada nem
aprovada.

### Como testar
Os mesmos comandos das entradas anteriores (SQLite e PostgreSQL
descartável em `EXPOGO_PG_TEST_PORT=58433`).

### Resultados dos testes
Testes direcionados (E5, acesso, identidade, concorrência da F6.1 e da
F6.2, fluxo integrado e migrações):
- SQLite: 88 aprovados, 77 pulados;
- PostgreSQL descartável: 164 aprovados, 1 pulado, 0 falhas.

### Problemas encontrados e como foram resolvidos
Nenhum.

### Pendências / próximos passos
- **Auditoria independente final da E5:** pendente.
- **Antes de produção (§6.6):** SMTP e HTTPS.

## [F5.3 / ADR-F53-001 Fase 1] — Manifesto do pacote espacial (revisão 1 de abcasa-2026) — 2026-11-03

### O que foi implementado
- **`assets/base_espacial/manifest.json`:** o manifesto D8 da revisão 1
  (1.900 bytes, SHA-256 `de4d96fc…1361e00`). Descreve os 6 CSVs e a
  planta como estão.
- **`lib/data/package/package_manifest.dart`:**
  - `PackageManifest.parse`, um parser estrito: chaves desconhecidas ou
    faltando, tipos, formatos, duplicidades, dimensões ≤ 0, convenção fixa
    e ids;
  - `verifyPackage`, que confere o manifesto contra os bytes do pacote:
    inventário exato, arquivo a mais, bytes, SHA-256, planta e dimensões
    lidas do PNG, compatibilidade de esquema e de app, `maxImageY`
    derivado pelo carregador do app, nós dentro do quadro, ids retirados e
    reativados contra o catálogo, e regras locais contra os pontos de
    aproximação;
  - `pngDimensions`.
- **`tool/package/gerar_manifesto.py`:** o gerador determinístico, só com a
  biblioteca padrão, com o modo `--verificar`.
- **Testes:**
  - `test/data/package/package_manifest_test.dart`: 27 testes;
  - `tool/package/test_gerar_manifesto.py`: 10 testes.
- **Documentação:** adendo §11 do ADR-F53-001.

Nenhum comportamento do app mudou. O manifesto entra no APK pela pasta já
declarada no `pubspec.yaml`, mas nada o lê ainda.

### Decisões técnicas e por quê
- **O que é derivado sai do próprio projeto,** e não é digitado: hashes,
  bytes, dimensões, `maxImageY`, `schemaBase` (`app_database.dart`),
  `appMinimo` (`pubspec.yaml`) e as regras locais (`stand_side.dart`).
  Assim o manifesto descreve o estado real, e um teste Dart confirma a
  coerência com as constantes do app.
- **Parse e verificação separados:** a estrutura pode ser conferida sem
  arquivos; a verificação usa o mesmo `BaseEspacialLoader` do boot, para
  não haver uma segunda interpretação da base.
- **Gerador sem data do relógio:** `publicadoEm` é declarado. Mesmas
  entradas, mesmos bytes.
- **Escolhas provisórias:** as que o D8 não fixa estão listadas no §11 do
  ADR e pedem confirmação (`publicadoEm`, nomes, valores da convenção,
  forma de `idsRetirados` e `idsReativados`, `regrasLocais`).

### Como testar
- `flutter test --no-pub test/data/package/package_manifest_test.dart`
- `python -m unittest discover -s tool/package -p "test_*.py" -v`
- `python tool/package/gerar_manifesto.py --verificar`
- `flutter analyze --no-pub` e `flutter test --no-pub`

### Resultados dos testes
- **Manifesto:** 27 aprovados.
- **Gerador:** 10 aprovados. Determinismo conferido: duas gerações e
  `--verificar` dão os mesmos bytes.
- **Suíte Flutter completa:** 1.753 aprovados, 1 pulado.
- **`flutter analyze`:** sem problemas.
- **Integridade:**
  - os 6 CSVs e a planta têm o SHA-256 igual antes e depois;
  - os 4 CSVs espaciais e a planta conferem com o cabeçalho do ADR
    (F5.1C.2);
  - planta 2918 × 3040, `maxImageY` 2795, todos os nós dentro do quadro.

### Problemas encontrados e como foram resolvidos
- **Fim de linha:** os CSVs estão em LF no Git e em CRLF no disco
  (`autocrlf`, sem `.gitattributes`). Os hashes valem para os arquivos com
  CRLF. Ficou registrado como risco e decisão pendente, sem alterar os
  CSVs.

### Pendências / próximos passos
- Confirmar as escolhas provisórias do contrato (ADR §11).
- Decidir o fim de linha dos arquivos do pacote.
- Fases 2 a 7 não iniciadas. A Fase 4 será planejada com retenção de uma
  revisão anterior completa.

## [F5.3 / ADR-F53-001 Fase 1] — Decisões do manifesto e CRLF canônico do pacote (conclusão) — 2026-11-04

### O que foi implementado
- **`.gitattributes`** (novo, só para o pacote):
  - os 6 CSVs de `assets/base_espacial/`: `text eol=crlf`;
  - `assets/base_espacial/manifest.json`: `text eol=lf`;
  - `assets/map/*.png`: `-text`.
- **Documentação:** adendo §12 do ADR-F53-001, com as decisões aprovadas
  do contrato e a decisão de fim de linha. A Fase 1 está concluída.

Nenhum byte de CSV, da planta ou do manifesto mudou. Nenhuma
renormalização foi feita.

### Decisões técnicas e por quê
- **CRLF canônico** (opção B, aprovada), em vez de LF:
  - `tool/geometry_campaign` exige CRLF (`_check_crlf`), grava em CRLF e
    encadeia hashes CRLF nos lotes históricos, conferidos por
    `conferir_apk.py`;
  - numa cópia em LF (medição da rodada anterior), a suíte de campanha
    teve 5 falhas e 21 erros;
  - fixar CRLF por `.gitattributes` dá a portabilidade pedida sem mudar
    hashes, lotes, ferramentas, fingerprint nem boot.
- **Regras explícitas por arquivo,** em vez de uma regra global: nada além
  do pacote é afetado.

### Como testar
- Clones isolados com `git -c core.autocrlf=<false|true|input> clone`,
  conferindo os SHA-256 dos 6 CSVs e do manifesto e o `git status`.
- `python -m unittest discover -s tool/geometry_campaign -p "test_*.py"`
- Os comandos da entrada anterior (manifesto, gerador, analyze e suíte).

### Resultados dos testes
- **Clones com `autocrlf` `false`, `true` e `input`:** hashes certificados
  nos 6 CSVs, manifesto `de4d96fc…1361e00`, `git status` limpo.
- **Suíte de campanha:**
  - repositório principal: 300 aprovados;
  - clone com `autocrlf=false`: 300 aprovados, com 26 pulados (arquivos
    locais fora do Git).
- **Manifesto e gerador:**
  - manifesto em Dart: 27 aprovados;
  - gerador: 10 aprovados;
  - `gerar_manifesto.py --verificar`: OK.
- **App:** suíte Flutter completa com 1.753 aprovados e 1 pulado;
  `flutter analyze` sem problemas.
- **Hashes:** os 6 CSVs, a planta e o manifesto ficaram iguais antes e
  depois, e o índice do Git não mudou.

### Problemas encontrados e como foram resolvidos
- **Configuração local gravada por engano:** na medição da rodada
  anterior, um `git config core.autocrlf false` executado dentro de uma
  worktree temporária gravou a chave no `.git/config` compartilhado do
  repositório. Por isso o ADR e o log apareceram como totalmente
  alterados. A chave foi removida (`git config --local --unset`), e o
  valor efetivo voltou a vir do sistema (`true`). Nenhum arquivo foi
  alterado. Os checkouts desta rodada usaram clones isolados, que têm
  configuração própria.

### Pendências / próximos passos
- **Fase 2** (leitura espacial pelo pacote): não iniciada.
- **Verificação histórica de ids entre revisões (D3):** fica para a
  Fase 5.
- **Migração do pacote para LF:** opcional, como tarefa própria (ADR §12).

## [F5.3 / ADR-F53-001 Fase 2] — Leitura espacial por pacote — 2026-11-04

### O que foi implementado
- **`lib/data/package/package_source.dart`:**
  - `PackageSource`, a origem do pacote, que entrega os bytes por caminho
    declarado no manifesto e a imagem da planta;
  - `BundledPackageSource`, o pacote embutido no APK (`rootBundle`). É o
    único ponto que sabe que a planta é um asset Flutter (`AssetImage`).
- **`lib/data/package/spatial_package.dart`:** `SpatialPackage.open`, que
  lê o manifesto, os 6 CSVs e a planta, confere a integridade e expõe aos
  consumidores:
  - `frameFor` (o quadro da planta);
  - `planImage`;
  - `standSideUnverifiedNodeIds`.
- **`package_manifest.dart`:** `verifyPackage(deep: false)`, a conferência
  só de integridade, usada no boot; e `kManifestPath`.
- **`BaseEspacialLoader`:** lê os CSVs pela `PackageSource` (`source`,
  padrão: pacote embutido), em vez do `rootBundle` direto. São os mesmos
  arquivos, bytes e ordem, e portanto o mesmo fingerprint.
- **`NavigationSessionController`:**
  - abre e confere o pacote no início do `initialize()`, antes de abrir o
    banco, e uma divergência cai em `error`;
  - expõe `spatialPackage`, `mapFrame` (criado uma vez por boot), `mapPlan`
    e `standSideUnverifiedNodeIds`;
  - repassa as regras ao cálculo da rota.
- **Regras locais:** a constante `kStandSideUnverifiedNodeIds` saiu do
  domínio. `standSideOnArrival`, `RouteInstructionRenderer` e
  `RecommendedRouteService.plan` recebem o conjunto por parâmetro, e o app
  o tira do manifesto.
- **Telas:** as 4 telas de mapa e a Home não usam mais `MapFrame.abcasa`
  nem o caminho da planta.
  - O quadro vem de `controller.mapFrame`.
  - A planta vem da origem do pacote, pelo marcador `kPackagePlan`, que é o
    padrão do parâmetro e é resolvido por `resolveMapPlan`. Os testes
    continuam passando `null` para desenhar só o traçado.
  - `ExploreMapScreen` recebe o `frame` pronto.
- **`AppConstants.versionCode = 1`:** comparado com o `appMinimo` do
  manifesto; um teste confere que é igual ao `pubspec.yaml`.
- **Gerador do manifesto:** as regras locais deixaram de ser lidas de
  `stand_side.dart`. O gerador preserva as do manifesto existente, ou usa
  as da revisão 1.

### Decisões técnicas e por quê
- **A leitura passa pela origem dentro do loader,** e os métodos que o
  controlador chama (`loadFromAssets`, `computeAssetsFingerprint`)
  continuam os mesmos. Assim os loaders falsos dos testes continuam
  valendo, e o fingerprint e a reimportação não mudam (a mudança do
  fingerprint é da Fase 3).
- **Conferência superficial no boot:** inventário, bytes, SHA-256, planta e
  compatibilidade. A conferência profunda (base reprocessada, `maxImageY`,
  quadro, ids, regras) fica nos testes e na certificação. Reprocessar a
  base a cada abertura não acrescentaria segurança: os bytes conferidos são
  os certificados.
- **Planta ausente ≠ planta divergente:**
  - ausente: o pacote abre sem planta, e o mapa desenha só o traçado, como
    antes;
  - presente com bytes, hash ou dimensões diferentes: o boot cai em erro e
    a planta nunca é desenhada (D8).
- **`kPackagePlan`, um marcador constante,** em vez de `null` como padrão:
  os testes já usam `null` para "sem planta", e esse significado foi
  mantido.
- **Regras por parâmetro, com padrão vazio no domínio:** o domínio não
  esconde nenhum dado da revisão. Quem tem o pacote (o controlador) fornece
  as regras.
- **`BoxFit.fill`, o enquadramento e o visual:** inalterados.

### Como testar
- `flutter test --no-pub test/data/package/`
- `flutter test --no-pub`
- `flutter analyze --no-pub`
- `python -m unittest discover -s tool/package -p "test_*.py"`
- `python tool/package/gerar_manifesto.py --verificar`
- `flutter build apk --debug`, conferindo no APK os bytes dos assets do
  pacote contra o manifesto.

### Resultados dos testes
- **Testes de pacote:** 42 aprovados (27 do manifesto e 15 novos de
  `spatial_package_test.dart`). Cobrem:
  - leitura do pacote embutido, com os bytes embutidos iguais aos do disco;
  - manifesto ausente ou inválido;
  - CSV ausente, adulterado ou com outro tamanho;
  - planta ausente (abre sem planta) ou adulterada (não abre);
  - app ou esquema incompatível;
  - quadro igual ao anterior, com a mesma projeção;
  - nós, arestas, pesos, coordenadas, catálogo e fingerprint iguais aos de
    antes;
  - controlador:
    - com pacote divergente, cai em `error` sem abrir o banco;
    - com pacote íntegro, fica `ready` com o quadro, a planta e as regras;
  - `versionCode` igual ao do `pubspec.yaml`.
- **Controlador:** um teste novo confirma que o cálculo da rota recebe as
  5 regras do manifesto. O teste de domínio confirma que a regra, e não a
  geometria, impede afirmar o lado.
- **Gerador:** 12 aprovados; `--verificar` OK.
- **Suíte Flutter completa:** 1.769 aprovados, 1 pulado.
- **`flutter analyze`:** sem problemas.
- **APK debug compilado:**
  - os 6 CSVs, a planta e o manifesto dentro do APK conferem com o
    manifesto, com os CSVs em CRLF e o manifesto em LF (`de4d96fc…`);
  - os arquivos de origem e o manifesto ficaram com os hashes inalterados.

### Problemas encontrados e como foram resolvidos
- **Testes sem binding:** dois arquivos de teste usavam `test()` puro sem o
  binding do Flutter, e o `rootBundle` não lia o manifesto. Eles passaram a
  chamar `TestWidgetsFlutterBinding.ensureInitialized()` (o do controlador)
  ou a fornecer o `mapFrame` no controlador falso (o do mapa da rota).
- **Literal da edição:** um comentário com `abcasa-2026` em
  `stand_side.dart` violou o teste que mantém esse literal só em
  `FairEdition`. O comentário foi corrigido.
- **Gerador e regras locais:** o gerador lia as regras da constante
  removida. Passou a preservá-las do manifesto, e o teste de planta ausente
  passou a conferir que nada é gravado.

### Pendências / próximos passos
- **Fase 3:** o fingerprint passa a cobrir o manifesto, e a revisão ativa é
  registrada em `base_metadata`.
- **`FairEdition.currentId`:** continua constante, como pedido.
- **Fases 3 a 7:** não iniciadas.

## [F5.3 / ADR-F53-001 Fase 2] — Planta obrigatória no pacote (encerramento da fase) — 2026-11-04

### O que foi implementado
Verifiquei se `SpatialPackage.open` rejeitava a ausência da planta
declarada no manifesto. **Não rejeitava:** conferia com
`requirePlan: false` e abria o pacote sem imagem.

A correção foi localizada:
- `SpatialPackage.open` passa a conferir com `requirePlan: true`. Planta
  ausente gera `SpatialPackageException`, e o boot cai em `error` antes de
  abrir o banco, sem ativar nada;
- os comentários de `spatial_package.dart` foram atualizados.

### Decisões técnicas e por quê
- **A planta declarada é componente obrigatório do pacote,** como decidido
  nesta finalização. Um pacote sem a planta não é ativado nem
  parcialmente.
- **Desenhar só o traçado continua possível** quando a tela recebe
  `mapPlan: null` (os testes de interface). Isso não passa pelo pacote.

### Como testar
`flutter test --no-pub test/data/package/ test/app/navigation_session_controller_test.dart test/features/map/ test/features/route/ test/features/home/ test/widget_test.dart`

### Resultados dos testes
- **Testes afetados:** 189 aprovados.
  - O teste "planta ausente: abre sem planta" foi substituído por "planta
    obrigatória ausente: o pacote não abre".
  - Novo: o controlador com a planta ausente cai em `error` sem abrir o
    banco, sem grafo, sem quadro e sem planta.
- **`flutter analyze`:** sem problemas.
- A suíte completa da implementação (1.769 aprovados) não foi repetida,
  porque a correção é localizada.

### Problemas encontrados e como foram resolvidos
Nenhum além do comportamento corrigido.

### Pendências / próximos passos
- **Não bloqueante:** a planta está fora do git. Num clone limpo ou num CI
  sem a planta local, o boot do app cai em `error`, e os testes que abrem o
  pacote embutido falham. Isso é coerente com a regra nova, mas o ambiente
  de testes e de CI precisa fornecer a planta, ou ter uma decisão para
  esse caso, na fase de estabilização.
- **Não bloqueante:** o custo do boot (leitura e hash de cerca de 1,6 MB a
  cada abertura) ainda não foi medido no aparelho.
- **Fase 3:** não iniciada.

## [F5.3 / ADR-F53-001 Fase 3] — Registro da revisão ativa — 2026-11-04

### O que foi implementado
- **`lib/data/package/active_revision.dart`:**
  - `ActiveRevision`: `edition_id`, `package_version`, `package_hash` e
    `plan_sha256` em `base_metadata`;
  - `ActiveRevisionStore`, que lê e grava; um registro incompleto é recusado
    com `ActiveRevisionCorrupt`;
  - `decideActivation`: registrar, sem mudança, atualizar, ou recusar com
    `ActiveRevisionConflict`.
- **`SpatialPackage`:**
  - `packageHash`, a identidade do pacote completo: o SHA-256 dos bytes do
    manifesto conferido, que fixa o hash de cada CSV e da planta;
  - `revision`, a revisão candidata.
- **`BaseEspacialImporter.import(..., revision:)`:** grava o registro na
  mesma transação dos dados e do fingerprint.
- **`NavigationSessionController.initialize()`:** pacote validado → edição =
  `FairEdition.currentId` → decisão de ativação antes de gravar qualquer
  coisa. Em seguida:
  - importação com o registro, se os CSVs mudaram;
  - só o registro, numa transação, se os CSVs são os mesmos e o registro
    falta ou é de uma revisão nova;
  - nada, se a revisão é a mesma.

  No fim, o registro relido precisa ser igual ao pacote ativado, e o
  controlador expõe `activeRevision`.

### Decisões técnicas e por quê
- **Sem mudança de esquema** (`schemaVersion` = 4): `base_metadata` é
  chave/valor.
- **Duas identidades separadas:**
  - o `dataset_fingerprint` (6 CSVs) continua decidindo a reimportação;
  - o `package_hash` (manifesto) identifica o pacote completo.

  Por isso um banco da Fase 2, ou uma revisão nova com os mesmos dados, só
  ganha o registro, sem reimportar.
- **Três estados distintos:** o pacote disponível (a origem), o validado
  (`spatialPackage`) e o ativo (`activeRevision`, relido do banco).
- **Recusas:**
  - mesma edição e versão com outro conteúdo (pacote ou planta);
  - versão anterior à ativa;
  - outra edição (a troca não existe nesta fase);
  - registro incompleto.

  Em todos os casos nada é gravado e o boot cai em `error`. Uma recusa
  antiga nunca é substituída em silêncio.

### Como testar
`flutter test --no-pub test/data/package/active_revision_test.dart`

### Resultados dos testes
- **`active_revision_test.dart`:** 10 aprovados.
  - decisões: registrar, sem mudança, atualizar e as quatro recusas;
  - 1: primeiro boot registra na mesma transação;
  - 2: banco da Fase 2 ganha o registro sem reimportar, com os dados
    preservados;
  - 3: reinício sem reimportar nem regravar;
  - 4: conteúdo divergente na mesma versão é recusado, sem nada mudar;
  - 5: falha simulada na gravação do registro desfaz tudo (sem dados, sem
    fingerprint, sem registro);
  - 6: o banco do visitante fica byte a byte igual;
  - 7: pacote inválido é recusado antes de abrir o banco;
  - registro incompleto é recusado.
- **Grupos afetados** (`test/app`, `test/data/package`,
  `test/data/base_espacial`, `test/features`, `test/widget_test.dart`): 485
  aprovados.
- **`flutter analyze`:** sem problemas.

### Problemas encontrados e como foram resolvidos
Só ajustes no próprio teste novo (valores não constantes e um import).

### Pendências / próximos passos (Fase 4)
- Retenção de uma revisão anterior completa, fora do APK, e recuperação
  segura, sem depender só do rollback da transação.
- Ativação de um pacote que não seja o embutido, só com navegação inativa.
- A recusa de versão anterior hoje leva a erro no boot (por exemplo, um APK
  antigo instalado sobre um banco mais novo). A Fase 4 deve definir o
  fallback.
- Ainda pendentes da estabilização: a planta em clone limpo e no CI, e o
  custo do boot.

## [F5.3 / ADR-F53-001 Fase 4] — Ativação segura de pacotes — 2026-11-04

### O que foi implementado
- **`lib/data/package/file_package_source.dart`:** `FilePackageSource`, um
  pacote em disco com os mesmos caminhos relativos do manifesto. A planta é
  entregue por `FileImage`.
- **`lib/data/package/package_store.dart`:** `PackageStore`, o armazém em
  `expogo_pacotes/`, ao lado do `expogo.db`:
  - `revisoes/<packageHash>/`: pacotes completos;
  - `preparando/`: cópias em andamento;
  - `pendente`: a marca do pacote preparado;
  - `falhas/`: o registro das ativações recusadas.

  Operações:
  - `prepare`: conferência completa (`verifyPackage` com `deep`, planta
    obrigatória e compatibilidade), cópia, nova conferência da cópia
    (`SpatialPackage.open`), publicação por `rename` e marca gravada por
    temporário e `rename`;
  - `retain`: guarda uma revisão completa;
  - `sourceFor`, `pendingHash`, `clearPending`, `failPending` e
    `cleanStaging`.
- **`NavigationSessionController.initialize()`**, em três passos:
  1. **Pacote preparado:** ativado só no boot, sem rota nem sessão de
     checkpoints em memória.
     - Antes: confere a integridade, recusa outra edição e decide a
       ativação; guarda a revisão anterior.
     - Ativa com `_apply`: dados e registro numa transação, ou só o registro
       quando os CSVs são os mesmos.
     - Retira a marca só depois do sucesso. Em caso de falha, registra em
       `falhas/` e segue com a revisão anterior.
  2. **Revisão em uso:** o pacote embutido, se puder ser a ativa. Senão
     (APK mais antigo ou divergente), a cópia guardada da revisão ativa. Sem
     cópia, o boot termina em erro controlado.
  3. **Retenção:** a revisão embutida em uso é guardada completa, uma vez.

  O controlador também expõe `packageStore`.

### Decisões técnicas e por quê
- **Quatro estados distintos:**
  - disponível: a origem;
  - validado: o `SpatialPackage`;
  - preparado: em `revisoes/`, com a marca `pendente`;
  - ativo: o registro no `expogo.db`.

  Preparar nunca toca o banco.
- **Recuperação sem depender só do SQLite:**
  - a revisão anterior continua em arquivo completo (`revisoes/`);
  - os arquivos só aparecem por `rename` atômico;
  - a marca só sai depois do commit;
  - um encerramento no meio deixa resíduo em `preparando/`, que é limpo,
    ou uma marca, que é retomada ou concluída de forma idempotente.
- **Sem rebaixamento automático:** um APK mais antigo que a revisão ativa
  usa a cópia guardada da ativa. Sem ela, o boot dá erro controlado e a
  revisão mais nova nunca é substituída pela antiga.
- **Falha registrada, sem nova tentativa sem nova preparação:** evita um
  laço de falha a cada boot.
- **Armazém ao lado do `expogo.db`:** com o banco em memória, não há
  armazém. Nos testes, o armazém fica isolado em cada pasta temporária.
- **Sem mudança de esquema; sem rede.**

### Como testar
`flutter test --no-pub test/data/package/package_activation_test.dart`

### Resultados dos testes
- **`package_activation_test.dart`:** 9 aprovados.
  - 1: primeiro boot embutido, com a revisão guardada;
  - 2: preparação, com a revisão ativa intacta;
  - 3: ativação da revisão 2, reimportada, com a 1 preservada;
  - 4: pacote adulterado, incompleto, com regra espacial violada, ou cópia
    adulterada depois de preparada: nenhum é ativado;
  - 5 e 10: falha simulada na gravação do registro leva à recuperação na
    revisão 1, sem resíduo, e uma rota offline é calculada;
  - 6: encerramento durante a preparação;
  - 7: encerramento durante a ativação, antes e depois do commit;
  - 8: APK antigo sobre banco mais novo, com e sem a cópia guardada;
  - com rota ativa, o pacote preparado espera.

  Item 9: em todos os testes, o banco do visitante fica byte a byte igual.
- **Testes de pacote:** 62 aprovados.
- **Regressão dos grupos afetados pelo boot** (`test/app`,
  `test/data/package`, `test/data/base_espacial`, `test/features`,
  `test/widget_test.dart`): 485 aprovados.
- **`flutter analyze`:** sem problemas.

### Problemas encontrados e como foram resolvidos
Só no teste novo: um helper abria o banco com `singleInstance` e fechava a
conexão do controlador. O helper passou a abrir conexões independentes.

### Pendências / próximos passos
- **Não bloqueantes:**
  - não há limpeza das revisões antigas em `revisoes/`: o espaço cresce cerca
    de 1,6 MB por revisão;
  - não há interface de "pacote pendente" ou de falha para o visitante;
  - o pacote preparado só é ativado no boot seguinte;
  - pendentes da estabilização: a planta em clone limpo e no CI, e o custo
    do boot.
- **Fases 5 a 7:** não iniciadas.

## [F5.3 / ADR-F53-001 Fase 5] — Montagem e certificação de pacotes — 2026-11-04

### O que foi implementado
- **`tool/package/montar_pacote.py`** (novo): montagem e certificação de um
  pacote completo.
  - A montagem lê os 6 CSVs e a planta, gera o manifesto e monta a
    estrutura dos assets numa pasta temporária, renomeada só depois de
    certificada.
  - A certificação (`--certificar DIR`) cobre integridade, regras espaciais
    e referências, histórico de ids e compatibilidade.
  - A comparação D3 com `--anterior` cobre ids que somem, histórico
    cumulativo, reativação e mudança de nome com confirmação.
- **`tool/package/gerar_manifesto.py`:** a construção do manifesto foi
  extraída para `construir_manifesto`, compartilhada com a montagem. O
  manifesto do repositório continua byte a byte igual (`--verificar` OK).
- **`tool/geometry_campaign/conferir_apk.py`:** passou a conferir também o
  pacote pelo `manifest.json`. As opções `--pacote` e `--sem-lote` foram
  acrescentadas, e um APK sem manifesto (anterior à Fase 1) continua sendo
  conferido só pelo lote.
- **Testes:**
  - `tool/package/test_montar_pacote.py`: 19 testes;
  - `test/data/package/package_tool_compat_test.dart`: 1 teste.
- **Documentação:** adendo §13 do ADR-F53-001.

### Decisões técnicas e por quê
- **Ferramenta em Python,** como as demais de `tool/`, e com o mesmo
  construtor de manifesto do gerador da Fase 1: um só formato, os mesmos
  bytes.
- **Duas camadas de certificação:** a ferramenta reprova cedo, com mensagens
  para quem monta o pacote. A conferência definitiva continua sendo a do
  app (`PackageStore.prepare`, com o mesmo validador do boot e a base
  reprocessada pelo carregador do app). O teste de compatibilidade exige as
  duas.
- **CRLF exigido, não convertido:** preserva os bytes de entrada e o formato
  canônico (§12 do ADR).
- **Histórico cumulativo de ids retirados;** a mudança de nome exige
  confirmação explícita na linha de comando (D3).
- **`conferir_apk`, regra do pacote condicional:** o pacote é exigido
  quando o APK traz o manifesto, ou quando pedido. Isso preserva a
  conferência das campanhas históricas, cujo teste monta um APK só com os 4
  arquivos espaciais.

### Como testar
- `python -m unittest discover -s tool/package -p "test_*.py"`
- `python -m unittest discover -s tool/geometry_campaign -p "test_campaign_f51*.py" -k apk`
- `flutter test --no-pub test/data/package/`
- `python tool/package/montar_pacote.py --entrada assets/base_espacial --planta assets/map/planta_abcasa_2026.png --saida <dir> --regras <regras.json>`

### Resultados dos testes
- **`tool/package`:** 31 aprovados (12 do gerador e 19 novos).
  - a revisão 1 é reproduzida byte a byte, e a montagem é determinística;
  - é recusado: LF, saída existente, regras ausentes e histórico sem
    anterior;
  - integridade, planta, compatibilidade e regras espaciais;
  - D3: versão, retirada, reativação, histórico cumulativo e renome;
  - `conferir_apk`: o pacote e o lote, e o comportamento da opção `main`.
- **Testes de APK da campanha** (`f51b1`, `f51c1`, `f51c2`): 5 aprovados.
- **Testes Dart de pacote:** 63 aprovados. No teste de compatibilidade:
  - a revisão 1 montada é igual à embutida;
  - a revisão 2, com o POI001 renomeado e confirmado, é montada pela
    ferramenta, preparada pelo `PackageStore` e ativada no boot.
- **`flutter analyze`:** sem problemas.
- **APK debug real:** conforme ao lote `f51c2` e ao pacote.

### Problemas encontrados e como foram resolvidos
- **APK sem manifesto:** tornar a conferência do pacote obrigatória sempre
  quebrava o teste histórico da campanha. A regra passou a ser condicional,
  como descrito acima.
- **Nomes repetidos nos testes novos:** a pasta de entrada e o APK falso
  usavam nomes fixos. Corrigido.

### Pendências / próximos passos (Fase 6)
- A exportação pela retaguarda precisa produzir esta mesma estrutura e
  passar pela mesma certificação. O teste de aceitação será a revisão 1
  exportada igual à embutida.
- Pré-requisito já identificado: `Exhibitor.external_code` obrigatório e
  único por edição, além dos dados hoje ignorados pela cópia do grafo no
  backend.
- A certificação Python não reproduz o cruzamento do `modelo_wc`
  (`pois.csv` × `nos.csv`). Ele continua coberto pela conferência do app no
  `prepare`.

## [F5.3 / ADR-F53-001 Fase 6] — Exportação de pacotes pela retaguarda — 2026-11-04

### O que foi implementado
- **Modelos e migração `0014_pacotes_da_revisao`:**
  - `PackageSource` (`package_sources`): o pacote de origem certificado de
    cada revisão;
  - `PackageExport` (`package_exports`): os pacotes exportados.

  Os bytes ficam no armazenamento endereçado pelo conteúdo, o mesmo das
  plantas.
- **`backend/app/package_export.py`:**
  - `register_package_source`: certifica, confere a edição e a versão,
    guarda os arquivos e regrava a cópia do grafo com eles;
  - `apply_exhibitors`: aplica o cadastro do painel ao `expositores.csv`;
  - `build_package` e `export_package`: montam e certificam com
    `tool/package/montar_pacote.py` e guardam o resultado;
  - `copy_package_source`: chamada na duplicação de revisões;
  - `write_package` e `load_files`: gravam e leem os arquivos, conferindo o
    hash.
- **Painel:** página `/admin/edicoes/{e}/revisoes/{r}/pacote` com o botão
  "Exportar e certificar" (`web_package.py`, `revision_package.html`) e
  link na tabela de revisões.
- **CLI:** `package-source` e `package-export` (`--saida` grava a estrutura
  que o app lê), autenticados como os demais comandos.
- **Testes:**
  - `backend/tests/test_package_export.py`: 15 testes;
  - `backend/tests/exportar_para_app.py`: exporta as revisões 1 e 2 para
    uma pasta;
  - `test/data/package/backend_export_compat_test.dart`.
- **Documentação:** adendo §14 do ADR-F53-001.

### Decisões técnicas e por quê
- **Preservar a origem em vez de ampliar a cópia do grafo.** A cópia
  descarta colunas, `pois.csv`, `referencias_ponto.csv` e o manifesto.
  Reconstruí-los a partir dela seria aproximação. Guardar o pacote
  certificado byte a byte é a solução mínima segura: a revisão 1 sai igual
  por construção.
- **Uma só certificação:** o backend importa a ferramenta da Fase 5 (com a
  raiz do app para o esquema e a versão) em vez de reimplementá-la. Assim
  existe um único contrato de pacote.
- **Só o cadastro de expositores é alteração autorizada** (`nome` e
  `categoria`, pelo `external_code`):
  - as linhas não alteradas mantêm os bytes da origem;
  - "incompleto" = sem estande, o mesmo critério das pendências de
    publicação: não exige código e não é exportado;
  - remoção de expositores e criação de nós não são aceitas.
- **A mesma versão da origem só sem alterações.** O app recusa a mesma
  `packageVersion` com outro conteúdo (Fase 3), então uma alteração exige
  uma revisão maior. O renome feito no painel conta como a confirmação D3.

### Como testar
- `cd backend` e `.venv/Scripts/python -m pytest -q tests/test_package_export.py tests/test_migrations.py`
- PostgreSQL: o mesmo comando, com as variáveis do banco descartável
  (porta 58433).
- `flutter test --no-pub test/data/package/`
- `python -m unittest discover -s tool/package -p "test_*.py"`

### Resultados dos testes
- **Backend, SQLite:** 133 aprovados, nos testes da exportação, migrações,
  edições, interface, alinhamento, expositores, CLI e plantas/estandes.
- **Backend, PostgreSQL:** 39 aprovados (exportação, migrações e edições).
- **Revisão 1** exportada sem alterações: os 8 arquivos byte a byte iguais
  aos do APK, com `packageHash` igual ao SHA-256 do manifesto certificado.
- **Revisão 2,** com o EXP001 renomeado:
  - só a linha 2 do `expositores.csv` e o manifesto mudam;
  - os outros 5 CSVs (com `rua`, `avenida`, `lado`, `zona` e `modelo_wc`) e
    a planta são os da origem;
  - certifica com D3 contra a revisão 1.
- **Bloqueios cobertos:** código ausente, repetido, fora da base e
  retirado; planta ausente, inválida ou sumida do armazenamento; CSV em LF;
  pacote de outra edição; falha de certificação (nenhuma exportação é
  gravada, e as mensagens não têm caminhos internos); alteração na revisão
  da origem.
- **Isolamento:** revisão de outra edição dá 404; sem CSRF, 403; sem login,
  redireciona para o login.
- **Dart:** 64 aprovados. O pacote exportado pela retaguarda é preparado
  pelo `PackageStore` e ativado no boot, com o nome novo em
  `catalogo_expositores`.
- **Ferramenta:** 31 aprovados. `flutter analyze` sem problemas.

### Problemas encontrados e como foram resolvidos
- **Docker desligado:** o Docker Desktop foi aberto para o PostgreSQL
  descartável, desligado depois dos testes.
- **`git add -N` nos itens locais:** um `git add -N` marcou dois dos itens
  locais preexistentes. A marcação foi desfeita com `git reset` (arquivos
  intactos).

### Pendências / próximos passos (Fase 7)
- **Criação de revisões:** o painel não cria revisões novas na mesma
  edição, e os testes criam a revisão 2 diretamente. A publicação precisa
  disso.
- **Publicação:** consumir o `PackageExport`, definir `publicadoEm` na
  publicação e remover o `GENERAL_BLOCKER`.
- **Retirada e reativação de ids pelo painel:** não existem; o histórico
  vem só da origem.
- **Implantação:** o backend depende de `tool/package/` e dos arquivos do
  app para a compatibilidade, o que vale no monorepo e não numa implantação
  isolada.
- **Planta fora do git:** os testes que a usam são pulados num clone limpo.

## [F5.3 / ADR-F53-001 Fase 7] — Criação e publicação de revisões — 2026-11-04

### O que foi implementado
- **Migração `0015_publicacao_de_revisoes`:**
  - índices únicos parciais de revisão publicada e em preparação por edição;
  - `package_exports.published_at`;
  - tabela `revision_id_changes` (`RevisionIdChange`, `IdChangeKind`).
- **`backend/app/publication.py`:**
  - `create_revision`: só a partir da publicada, uma em preparação por vez,
    versão + 1, dados copiados e origem igual ao pacote publicado;
  - `publish_revision`: confere, monta de novo com `publicadoEm`, compara
    com a exportação aprovada, substitui a anterior e publica;
  - `publication_problems`.
  - As duas operações travam a edição (`FOR NO KEY UPDATE`).
- **`package_export.py`:**
  - a comparação D3 passa a ser feita contra o pacote publicado da revisão
    de origem (`published_base`), com o histórico acumulado e as mudanças
    do painel (`_history`, `add_id_change`, `remove_id_change`);
  - `published_export_of`;
  - `exports_of` deixa de listar o pacote publicado.
- **`editions.py`:**
  - `GENERAL_BLOCKER` removido;
  - pendências por revisão (`revision_issues`);
  - a troca manual de estado não publica mais.
- **`revision_data.is_editable`:** revisão em preparação de edição não
  arquivada.
- **Painel:**
  - "Criar a revisão N+1" na edição;
  - na página Pacote: publicar, histórico de ids (registrar e remover),
    pacote publicado e pendências.
- **`backend/app/api_packages.py`:** a consulta pública somente leitura
  (índice, manifesto e arquivos por hash).
- **Testes:**
  - `backend/tests/test_publication.py`: 15 testes;
  - `tests/exportar_para_app.py` passa a publicar e a baixar pela API
    pública, e o teste Dart de compatibilidade usa esse resultado.

### Decisões técnicas e por quê
- **Origem da revisão nova = pacote publicado da anterior.** Base espacial e
  histórico seguem do que está oficialmente no ar, e a comparação D3 é
  sempre contra o publicado, não contra uma origem antiga.
- **Publicação monta o pacote de novo e compara com o exportado.**
  `publicadoEm` precisa ser a data da publicação, mas o pacote certificado
  não pode mudar. Montar de novo e exigir igualdade (só a data pode variar)
  cumpre os dois requisitos e detecta qualquer alteração feita depois da
  exportação, sem uma impressão digital separada para manter.
- **Retirada sem remoção de nós.** Todos os 885 nós de aproximação têm
  `id_expositor`. Retirar um expositor exigiria desfazer a associação em
  `nos.csv`, que pelo ADR (D9) exige validação espacial. Por isso o painel
  registra e valida a retirada de um id que uma origem espacial nova já não
  tem, e a reativação (com justificativa) de um id que volta.
- **Testes antigos ajustados à regra nova:**
  - sem o `GENERAL_BLOCKER`, a pendência final passa a ser a do pacote;
  - a edição publicada agora aceita revisão em preparação;
  - criar uma segunda revisão exige a primeira publicada (índice).

  Num deles, a associação copiada da revisão 1 passa a ser recusada já por
  "revisão não editável".

### Como testar
- `cd backend`:
  - `.venv/Scripts/python -m pytest -q tests/test_publication.py tests/test_package_export.py tests/test_migrations.py`
  - PostgreSQL: as mesmas variáveis do banco descartável (porta 58433). A
    concorrência só roda nele.
- `flutter test --no-pub test/data/package/`

### Resultados dos testes
- **SQLite, suíte completa do backend:** 551 aprovados e 1 falha (o texto
  do bloqueio geral em `test_interface`), corrigida. Depois disso, os
  testes da Fase 7 passaram: 13 aprovados e 2 pulados (concorrência).
- **PostgreSQL, testes direcionados:** 154 aprovados. Inclui publicação,
  exportação, migrações, edições, acesso dos expositores, administração dos
  espaços, interface e as duas concorrências:
  - na publicação dupla, a segunda espera a trava e é recusada;
  - na criação dupla, só uma revisão nova é criada.
- **PostgreSQL, corridas e concorrência da F6.2:** 109 aprovados.
- **Dart:** 64 aprovados. O pacote da revisão 2 publicado e baixado pela API
  pública é preparado e ativado; a revisão 1, substituída, ainda servida
  pelo hash, é igual ao embutido.
- **Ferramenta:** 31 aprovados. `flutter analyze`, `compileall` e
  `git diff --check` sem problemas.

### Problemas encontrados e como foram resolvidos
- **Atalho dos testes da Fase 6:** o índice de uma revisão em preparação
  barrou o atalho que criava a revisão 2 direto no banco. Os testes
  passaram a usar o fluxo real (publicar a 1, criar a 2).
- **Heredoc quebrado:** um heredoc com aspas triplas quebrou no shell; o
  script foi gravado em arquivo e executado.

### Pendências / próximos passos (sincronização Flutter ↔ FastAPI)
- **Cliente no app:**
  - consultar `/publicada` sob demanda, baixar os arquivos por hash e
    conferir SHA-256 e tamanho;
  - entregar ao `PackageStore.prepare` (por exemplo, um `PackageSource`
    remoto ou uma pasta baixada);
  - ativar só no boot seguro, que já existe.
- **Endereço do servidor e HTTPS:** a origem autenticada do pacote (D10) e
  o HTTPS em produção.
- **Retirada de expositores com nós associados:** depende de uma revisão
  espacial validada (D9), fora do painel.
- **Implantação:** o backend depende de `tool/package/` e da raiz do app
  para a compatibilidade, o que vale no monorepo.

## [Fase 8] — Sincronização Flutter ↔ FastAPI — 2026-11-04

### O que foi implementado
- **`lib/data/sync/package_server_client.dart`:**
  - `PackageServerConfig`: endereço do build (`EXPOGO_SYNC_URL`), HTTPS em
    release e limites;
  - `PackageServerClient`: índice da revisão publicada, manifesto e
    arquivos por hash, com prazo, sem redirecionamento, limite de tamanho e
    conferência de SHA-256;
  - `isPackagePath`.
- **`lib/data/sync/package_updater.dart`:** `PackageUpdater`
  (`ChangeNotifier`). Decide pelas regras da revisão ativa, baixa para
  `baixando/`, confere e entrega ao `PackageStore.prepare`. Expõe os
  estados para a interface.
- **`NavigationSessionController`:**
  - `updateClient` opcional (por padrão, o do ambiente; nos testes, nenhum);
  - verificação em segundo plano depois do boot pronto;
  - `packageUpdater`;
  - registro de "aplicada" quando o boot ativou um pacote pendente.
- **Aba Mais:** item "Dados da feira", com a revisão em uso e o estado da
  atualização, sem diálogo.
- **Android:** permissão `INTERNET` no manifesto principal.
- **Testes:**
  - `test/data/sync/package_sync_test.dart`: 12 testes, com um servidor HTTP
    local que imita a consulta pública;
  - `test/data/sync/package_sync_e2e_test.dart`: 1 teste, com a FastAPI
    real (`backend/tests/servidor_para_app.py`, uvicorn local).
  - `backend/tests/exportar_para_app.py` ganhou `published_app`.

### Decisões técnicas e por quê
- **`dart:io` em vez de um pacote HTTP:** nenhuma dependência nova, e o
  controle de redirecionamento, de prazo e do fluxo de bytes é direto.
- **Confiança mínima no servidor:** o índice só informa versão e hash. O
  manifesto baixado precisa ter SHA-256 igual ao `packageHash`, e cada
  arquivo é conferido contra o manifesto. A validação profunda continua
  sendo a do `PackageStore.prepare` (a mesma do boot).
- **Só preparar; ativar no boot seguinte:** reaproveita a ativação segura
  da Fase 4, sem um segundo mecanismo. Uma rota ou sessão em andamento
  nunca é afetada.
- **Pacote guardado e não pendente não é tentado de novo:** um pacote
  recusado na ativação fica em `revisoes/` como evidência. Sem essa regra,
  ele seria baixado e recusado a cada abertura.
- **`FairEdition.currentId` mantido:** a edição consultada é a atual. Outra
  edição nunca é trocada automaticamente.

### Como testar
- `flutter test --no-pub test/data/sync/`: o ponta a ponta precisa de
  `backend/.venv` e da planta local; sem elas, é pulado.

### Resultados dos testes
- **`test/data/sync/`:** 13 aprovados.
  - Itens 1 a 12 com o servidor local:
    - nenhuma atualização;
    - revisão nova baixada, conferida e preparada, com os bytes guardados
      iguais aos publicados;
    - já pendente não baixa de novo;
    - ativação no boot seguinte, com o estado "aplicada";
    - hash divergente e tamanho divergente;
    - servidor indisponível;
    - download interrompido (conexão cortada no meio da planta);
    - mesma versão com outro conteúdo;
    - versão inferior e outra edição;
    - atualização durante a navegação: rota e sessão intactas e base
      inalterada, inclusive num novo boot com rota ativa;
    - banco do visitante byte a byte intacto em todos os casos;
    - nenhuma pasta de download sobrando.
  - Também cobertos: redirecionamento recusado sem seguir a outra origem;
    índice inválido; regras de endereço e de caminho; indicação na aba
    Mais.
  - Item 13 com a FastAPI real: a revisão 2 publicada pelo fluxo da Fase 7
    é baixada, preparada e ativada no boot seguinte (EXP001 com o nome
    novo). Com o servidor encerrado, o app abre com a revisão 2, no estado
    "sem conexão".
- **Pacote, controlador, shell e boot:** 163 aprovados.
- **Backend** (publicação e exportação, depois da extração do helper): 28
  aprovados e 2 pulados (concorrência só no PostgreSQL).
- **`flutter analyze`** e **`git diff --check`:** sem problemas.

### Problemas encontrados e como foram resolvidos
- **`HttpClient` falso do binding de teste:** o binding de teste do Flutter
  troca o `HttpClient` por um falso, que sempre responde 400. Os testes de
  sincronização restauram o real (`HttpOverrides.global = null`).

### Pendências / próximos passos
- **Endereço de produção:** definir o servidor com HTTPS e passá-lo no
  build de release (`--dart-define`).
- **HTTP local em aparelho:** no Android, HTTP local (por exemplo,
  `10.0.2.2` no emulador) exige liberar tráfego sem criptografia na
  configuração de rede de debug. Não foi feito: a produção é HTTPS.
- **Validação em aparelho:** download real no celular, com rede lenta e
  sem rede.
- **Limpeza de revisões antigas:** sem poda das revisões antigas em
  `revisoes/`; cada revisão ocupa cerca de 1,6 MB.
- **Origem autenticada (D10):** hoje a integridade vem do hash do
  manifesto, servido pela mesma origem HTTPS.

## [Correções] — Auditorias consolidadas E5 e Fases 1–8 — 2026-11-04

### O que foi implementado
- **E5-A, convite de emissor desativado** (`exhibitor_access.accept_invitation`).
  - Antes de consumir o convite, o aceite trava as contas do emissor
    empresarial e do destinatário, juntas e em ordem crescente (ordem:
    vínculos → contas), e revalida `is_active` das duas.
  - Emissor inativo: convite inválido, sem consumir o código nem criar
    vínculo ou evento.
  - Destinatário inativo: 401.
  - O convite do administrador global segue a regra dele.
- **E5-B, sessão revogada durante a operação** (`identity.confirm_sessions`,
  `api_common._finish`).
  - Toda sessão resolvida na requisição é reconferida antes do commit, com
    a conta travada: revogação, expiração, geração e conta ativa. Se falhar,
    responde 401 e desfaz tudo.
  - As revogações feitas pela própria requisição (logout, renovação,
    revogar todas) não são recusadas (`_released`).
- **E5-C, expiração do convite.** O instante do consumo é recalculado
  depois da espera pelas travas.
- **E5-D, travas e savepoints** (`identity._forget_savepoint_locks`).
  - Cada trava de conta guarda os savepoints abertos quando foi obtida.
  - Um `ROLLBACK TO SAVEPOINT` (evento `after_soft_rollback`) tira da guarda
    as travas obtidas dentro dele, que o PostgreSQL solta.
  - O `RELEASE` mantém.
- **INT-A, PNG truncado** (`gerar_manifesto.dimensoes_png`,
  `package_manifest.pngIntegrityProblem`).
  - A validação real da planta, igual em Python e Dart:
    - blocos percorridos até o `IEND`, sem nada depois;
    - CRC de cada bloco;
    - ordem (IHDR primeiro, IDAT consecutivos) e blocos críticos
      conhecidos;
    - limites de 20.000 px por lado e 100 milhões de pixels;
    - descompactação limitada ao tamanho exato que as dimensões exigem,
      sem guardar os dados.
  - No app, a descompactação roda na certificação e no `prepare` (`deep`).
    No boot, como os bytes já são conferidos por SHA-256 contra os
    certificados, só a estrutura e os CRCs.
- **INT-B, edição concorrente à publicação** (`revision_data._require_editable`,
  `exhibitor_access._require_editable_revision`).
  - Toda alteração de revisão trava a edição em `FOR SHARE` e relê os
    estados.
  - A publicação trava a mesma edição em `FOR NO KEY UPDATE`.
  - Alterações da mesma edição não se bloqueiam entre si.
- **INT-C, manifesto inconsistente** (`montar_pacote.validar_estrutura`).
  - Estrutura estrita, com as regras do parser do app, antes de transformar
    `arquivos` em dicionário ou ler qualquer arquivo:
    - chaves exatas e tipos estritos (booleano não é inteiro);
    - hashes válidos;
    - caminhos sem repetição e só os do pacote;
    - planta só em `assets/map/*.png`.
  - O manifesto ilegível agora também reprova, em vez de lançar exceção.
  - No app, o parser passou a exigir o mesmo caminho de planta.
- **INT-D, preparação interrompida** (`PackageStore.stateOf`/`wasRejected`).
  - Os estados distinguidos são ativo, pendente, recusado (só com registro
    em `falhas/`), guardado sem marca e ausente.
  - O pacote guardado sem marca é revalidado e marcado pelo `prepare`, sem
    baixar de novo.
- **INT-E, HTTP sem prazo** (`PackageServerClient`).
  - Sem `drain()`: a conexão é encerrada à força.
  - Prazo total por requisição (`totalTimeout`, padrão 2 min), além do prazo
    por etapa.
- **INT-F, exceções assíncronas** (`PackageUpdater`, controlador).
  - UTF-8 inválido no manifesto vira recusa.
  - Qualquer outra falha vira `invalid` (estado `failed`).
  - A limpeza do download não propaga erro.
  - `catchError` na verificação disparada pelo boot.
- **Testes:**
  - `backend/tests/test_auditoria_consolidada.py`: 11 testes;
  - `test/data/package/package_validation_shared_test.dart`: 11 testes
    (cenário compartilhado Python × app);
  - 7 testes novos em `test/data/sync/package_sync_test.dart`;
  - 2 em `tool/package/test_montar_pacote.py`.

### Decisões técnicas e por quê
- **E5-B centralizada no fim da requisição,** depois de todas as travas da
  operação e antes do commit, em vez de repetir a conferência em cada
  serviço. Pela regra conta → sessões, toda revogação trava a conta antes:
  - ou a revogação já confirmou, e a reconferência a vê;
  - ou ela espera esta transação, que fica antes dela na ordem.
- **E5-D localizada:** o mecanismo de travas não mudou; só a guarda passou
  a saber quando um savepoint desfeito solta uma trava. Nenhum caminho
  atual trava conta dentro de savepoint: era uma falha latente da guarda,
  reproduzida diretamente.
- **INT-B com `FOR SHARE`:** serializa só alteração × publicação, sem
  enfileirar alterações paralelas do painel. Ela respeita a ordem da F6.2
  (espaço → edição): a trava da edição vem antes de qualquer trava de
  espaço nos serviços do painel.
- **INT-D:** a pasta em `revisoes/` sozinha nunca é recusa; só o registro
  da falha de ativação é.
- **Arquivos certificados intocados:** a planta e os CSVs embutidos
  continuam aceitos pelas duas validações (teste próprio).

### Como testar
- **Backend, SQLite:** `cd backend` e
  `.venv/Scripts/python -m pytest -q tests/test_auditoria_consolidada.py`.
- **Backend, PostgreSQL:** o mesmo comando, com as variáveis do banco
  descartável (porta 58433).
- **Ferramenta:** `python -m unittest discover -s tool/package -p "test_*.py"`.
- **Dart:** `flutter test --no-pub test/data/package/ test/data/sync/ test/app/ test/features/boot/ test/features/shell/`.

### Resultados dos testes
- **Reprodução antes das correções** (código anterior, testes novos):
  - backend no PostgreSQL: 8 falharam (E5-A sequencial e concorrente, E5-B
    na escrita e no aceite, E5-C, E5-D, INT-B nas duas ordens); 3 passaram
    (guardas: convite do administrador, logout e renovação, publicada
    recusa alteração);
  - Dart × Python: 7 de 10 cenários inválidos aceitos (PNG truncado, PNG
    corrompido com CRC válido, caminho repetido, chave ausente, chave a
    mais, `arquivos` não lista, entrada não objeto). Bytes booleano, caminho
    fora do pacote e planta fora de `assets/map` já eram recusados;
  - sincronização:
    - INT-D: a preparação interrompida era tratada como `previouslyRejected`;
    - INT-E: o redirecionamento e o gotejamento sem fim excederam o limite de
      20 s do teste;
    - INT-F: a `FormatException` escapou.
- **Depois das correções:**
  - backend, SQLite: suíte completa com 569 aprovados e 87 pulados (só
    PostgreSQL);
  - backend, PostgreSQL: identidade, acesso, todas as corridas da F6.2,
    publicação, exportação, migrações e as regressões novas. Foram 315
    aprovados e 1 falha (abaixo), mais 11 aprovados da suíte nova;
  - ferramenta: 33 aprovados, mais 5 de APK da campanha;
  - Dart: 192 aprovados (pacote, sincronização, controlador, boot e shell).
    A sincronização passou estável em 5 execuções seguidas;
  - `flutter analyze` e `git diff --check` sem problemas.

### Problemas encontrados e como foram resolvidos
- **`test_web_space_revoke_form_race`:** o helper do teste fazia, numa só
  transação, a revogação do responsável (trava a conta dele) e o aceite do
  novo, que agora trava a conta do destinatário, de id menor. A guarda de
  ordem recusou. Em produção as duas operações nunca dividem uma transação.
  O helper passou a travar as contas juntas, em ordem crescente, como a
  regra exige.
- **Teste 10 da sincronização intermitente no Windows:** o `retry()`
  dispara a verificação em segundo plano, e a desmontagem apagava a pasta
  enquanto ela lia o armazém. O teste passou a esperar a verificação em
  andamento (a mesma `Future`).
- **Heredoc quebrado** num script de correção: o script foi editado
  diretamente.

### Pendências / próximos passos
- **Custo da E5-B:** toda requisição autenticada da API passa a travar a
  conta do usuário no fim. O custo não foi medido sob carga.
- **Planta no boot:** a descompactação completa não roda no boot (só
  estrutura e CRC, com SHA-256). Uma planta válida estruturalmente e
  corrompida dentro do zlib só seria detectada na certificação ou no
  `prepare`, que são os caminhos de entrada de um pacote novo.
- **Duração do `prepare`:** a validação completa do PNG (descompactar cerca
  de 35 MB) aumenta o tempo do `prepare` e da certificação. O tempo no
  aparelho não foi medido.

## [Correções] — Correção final INT-A e INT-C — 2026-11-04

### O que foi implementado
- **INT-A, validação do PNG** (`tool/package/gerar_manifesto.py` e
  `lib/data/package/package_manifest.dart`, com as mesmas regras):
  - **`PLTE`:**
    - um só, antes do primeiro `IDAT`;
    - proibido nos tipos de cor 0 e 4 (cinza, com ou sem alfa);
    - tamanho múltiplo de 3, com ao menos uma entrada;
    - no máximo 2^profundidade entradas no indexado, ou 256 nos demais;
  - o `IDAT` de um PNG indexado exige o `PLTE` antes dele;
  - o byte de filtro de cada linha descompactada precisa estar entre 0 e 4,
    conferido no fluxo, passada a passada no entrelaçamento, sem guardar os
    dados;
  - `IEND` vazio e tamanho de bloco de até 2^31 − 1;
  - mantidos os limites de dimensão e pixels e a descompactação limitada.
- **INT-C, data do manifesto** (`tool/package/montar_pacote.py`):
  - `publicadoEm` precisa existir no calendário gregoriano proléptico
    (meses de 1 a 12, dias do mês, bissexto por 4/100/400), como
    `PackageManifest._isDate` no app;
  - a expressão passou a ser `[0-9]` com `fullmatch`: `\d` aceitava
    dígitos Unicode, e `$` aceitava uma quebra de linha final, coisas que o
    Dart recusa.
- **Testes:**
  - `test/data/package/package_validation_shared_test.dart`:
    - dois cenários compartilhados novos: planta indexada de 2918 × 3040 com
      `PLTE` vazio e manifesto coerente; `publicadoEm` `2026-02-31`;
    - variantes de PNG conferidas nos dois validadores;
  - `tool/package/test_montar_pacote.py`: `TestValidadores` (PNG indexado e
    datas).

### Decisões técnicas e por quê
- **Causa do INT-A:** os validadores registravam só a presença do `PLTE`.
  Não conferiam o conteúdo, a posição, o tipo de cor nem os filtros das
  linhas, de modo que uma imagem não decodificável passava com CRC e
  tamanho coerentes.
- **Causa do INT-C:** o Python conferia só o formato textual da data.
- **Sem dependência nova:** o Python usa `zlib` e `struct`; o Dart, o
  `ZLibDecoder` do `dart:io`. Os filtros são conferidos no fluxo
  descompactado, contando linhas: a memória extra é a lista do tamanho das
  linhas, uma entrada por linha.
- **Fora da regra:** a validação não decodifica os pixels. Um índice de
  paleta acima do número de entradas não é conferido, porque exigiria
  desfazer os filtros linha a linha. A planta oficial é RGBA, sem paleta.

### Como testar
- `python -m unittest discover -s tool/package -p "test_*.py"`
- `flutter test --no-pub test/data/package/`

### Resultados dos testes
- **Reprodução contra o commit `8e3ad53`:**
  - o validador Python aceitava o PNG indexado de paleta vazia como
    2918 × 3040;
  - aceitava todas as datas testadas, inclusive `2026-02-31`, `2023-02-29`,
    `1900-02-29`, a data com quebra de linha final e a de dígitos arábicos.
  - Depois da correção, esse PNG é recusado ("paleta inválida (0 bytes)"),
    e só `2024-02-29`, `2000-02-29` e `2026-10-20` são aceitas.
- **`tool/package`:** 35 aprovados.
- **`test/data/package`:** 78 aprovados.
  - Os cenários compartilhados, com o mesmo pacote no Python e no app,
    passaram.
  - O pacote oficial continua aceito pelos dois e preparado pelo
    `PackageStore`.
- **`flutter analyze`** e **`git diff --check`:** sem problemas.

### Problemas encontrados e como foram resolvidos
- **Divergência de expressão regular:** `\d` e `$` no Python divergiam do
  Dart. Trocados por `[0-9]` e `fullmatch`.

### Pendências / próximos passos
- **Índices de paleta:** a validação dos índices de paleta (pixel a pixel)
  continua fora, pelo custo de desfazer os filtros.

## [Painel dos Expositores] — Portal, publicações, feed e indicadores — 2026-11-14

### O que foi implementado
Painel web para as empresas expositoras, sobre as contas, vínculos,
permissões e convites da F6.1/F6.2, que foram reaproveitados sem
duplicação. Documentação e contratos em `docs/ExpoGo_Painel_Expositores.md`.

- **Acesso** (`app/exhibitor_access.py`):
  - o portal passa a aceitar o responsável e todo funcionário com ao menos
    uma permissão (`PORTAL_PERMISSIONS`, `portal_capable`);
  - antes, só o responsável e o delegado entravam;
  - as três decisões que encerram sessões de portal agora usam
    `portal_capable`, em vez de "era delegado": permissões alteradas,
    vínculo suspenso ou revogado, e reconvite.
- **Portal web** (`app/portal_web.py`, `app/templates/portal/`,
  `app/static/portal.css`):
  - login;
  - ativação por convite, com conta existente ou conta nova do e-mail do
    convite;
  - escolha da empresa;
  - início com indicadores;
  - publicações;
  - equipe: convites, permissões, suspender, reativar e revogar;
  - dados da empresa.
- **Convite sem e-mail** (`app/mailer.py`): `ManualDelivery` aceita o papel
  `funcionario`. Sem provedor, o código do convite aparece uma vez a quem o
  gerou.
- **Publicações** (`app/publications.py`):
  - rascunho → publicada ⇄ retirada;
  - exclusão lógica com confirmação;
  - até 6 imagens PNG/JPEG, conferidas pelo conteúdo;
  - histórico em `publication_events`;
  - busca e filtros.
- **Feed e interações** (`app/api_feed.py`):
  - feed público por edição, com paginação e detalhe;
  - imagens;
  - curtidas e comentários com a sessão do app;
  - dados do expositor e do estande para o "Como chegar".
- **Métricas** (`app/metrics.py`, `POST /api/v1/metricas/{edicao}/eventos`):
  - recebimento em lote, deduplicado por `event_id`;
  - agregação do painel por período e por dia.
- **Banco:** migração `0016_painel_expositores` com seis tabelas novas,
  sem alterar dados existentes.

### Decisões técnicas e por quê
- **Portal para vendedores:** o pedido exige que o vendedor crie e publique
  pelo painel. A regra de acesso foi ampliada com a mesma conferência por
  página, e cada página exige a sua permissão. Funcionário sem permissão
  continua de fora.
- **Ativação pelo convite:** a conta nova é criada já verificada, porque o
  código de uso único entregue àquele endereço prova a posse dele.
  - Isso substitui, só neste fluxo, a verificação por e-mail, que hoje
    depende de SMTP inexistente.
  - A decisão D-A da F6.2 vetava a verificação manual por comando; aqui não
    há comando: quem verifica é o próprio código do convite.
  - Se o aceite falhar, a conta criada é desfeita junto.
- **Sessão do portal no cookie assinado:**
  - o token nunca vai para a URL ou a página;
  - cada requisição resolve a sessão no banco, então a revogação vale na
    requisição seguinte;
  - antes do commit, a sessão é reconferida com a conta travada, como na
    API (E5-B).
- **Publicação ligada ao espaço:** a publicação pertence ao espaço, que é
  estável na edição, e não ao cadastro `Exhibitor`, que muda de id a cada
  revisão.
- **Métricas anônimas:**
  - sem dados do visitante, então não há contagem de visitantes únicos;
  - "chegada confirmada" não é tratada como presença física;
  - código de expositor sem espaço associado, momento sem fuso, no futuro
    ou com mais de 90 dias são recusados.
- **Curtidas e comentários:** exigem a sessão do app de uma conta
  verificada. A sessão de portal e qualquer e-mail informado pelo cliente
  são recusados como identidade.
- **Gráficos:** feitos em SVG gerado no servidor, sem biblioteca externa.

### Como testar
- `cd backend && .venv/Scripts/python -m pytest -q tests/test_painel_expositores.py`
- `cd backend && .venv/Scripts/python -m pytest -q` (suíte completa)

### Resultados dos testes
- `tests/test_painel_expositores.py`: 26 aprovados. Cobrem:
  - login com CSRF;
  - convite do administrador e da equipe, com e sem e-mail, e uso único;
  - isolamento entre empresas;
  - suspensão e revogação encerrando a sessão;
  - permissões;
  - ciclo da publicação e validações;
  - uploads (tipo, tamanho, dimensões e limite de 6);
  - feed, paginação e imagens;
  - curtidas sem duplicidade;
  - comentários;
  - deduplicação e validação de eventos;
  - painel com dados reais e isolado;
  - painel sem dados;
  - abertura de todas as páginas.
- **Suíte completa do backend:** 595 aprovados, 87 pulados (os de PostgreSQL, sem o banco descartável) e nenhuma falha; antes da etapa eram 569 aprovados.
- **Inspeção visual:** telas renderizadas com dados de exemplo e
  fotografadas com o Edge sem janela. O início, o editor com prévia e a
  equipe ficaram coerentes com a identidade do painel.

### Problemas encontrados e como foram resolvidos
- **Testes antigos:** cinco testes da F6.1/F6.2 fixavam que o vendedor não
  entra no portal. Foram reescritos para a regra nova, mantendo o que
  protegiam:
  - quem perde a delegação perde a gestão da equipe (403);
  - quem fica sem nenhuma permissão perde a sessão de portal e não entra
    de novo.
- **Sessão única de portal:** o login no portal web revoga a sessão de
  portal anterior da API (regra existente). Um teste novo usava um token
  antigo e foi ajustado.
- **Largura no celular:** a coluna principal recebeu `min-width: 0`. A foto
  em 420 px parecia cortada, mas a medição mostrou que o Edge sem janela
  não desce de 492 px de largura, então era artefato da captura.

### Pendências / próximos passos
- **App Flutter:**
  - consumir o feed, curtidas e comentários;
  - enviar os eventos de métricas com fila offline;
  - ligar o "Como chegar" ao `exhibitor.code`.

  Até lá, os indicadores de navegação ficam em zero no uso real.
- **SMTP:** sem ele, convites são repassados manualmente e compradores não
  criam conta.
- **Produção:** HTTPS e `EXPOGO_INVITE_BASE_URL=https://<host>/portal`.
- **Fora desta etapa, como pedido:** o painel administrativo geral e o app
  do comprador.

## [Correções] — Auditoria do Painel dos Expositores (3 P1 e 4 P2) — 2026-11-14

### O que foi implementado
Correções dos sete achados da auditoria dos commits `aff4f4c`, `1fa2a05` e
`05e0879`, um commit por achado:

- **P1 — verificação indevida de e-mail:**
  - aceitar o convite no portal não verifica mais o e-mail; a conta criada
    pelo convite fica provisória;
  - `identity.authenticate` e `exhibitor_access.accept_invitation` ganharam
    `allow_unverified`, usado só pelo portal web;
  - `authz.authenticate_bearer` recusa sessão `mobile` de conta não
    verificada;
  - o portal mostra um aviso de e-mail não verificado.
- **P1 — permissão revogada durante a escrita:**
  `publications.lock_writer` relê, com `FOR SHARE` e na ordem
  espaço → edição → vínculo, a empresa, a edição, o vínculo e as permissões
  antes de toda escrita de publicação.
- **P1 — imagens compartilhadas:** remover imagem ou excluir publicação
  apaga só a referência; o arquivo físico nunca é apagado pelo portal.
- **P2 — métricas arbitrárias:**
  - `POST /metricas/{edicao}/eventos` exige a sessão do app de conta
    verificada;
  - há limite de envios por conta, além do limite por IP;
  - a conta não é gravada no evento.
- **P2 — validação de imagens:** decodificação completa com Pillow
  (`verify` + `load`) depois dos limites de tamanho e de dimensões;
  `pillow==13.0.0` entrou em `requirements.txt`.
- **P2 — falso sucesso de curtidas:** só a duplicidade (`IntegrityError`)
  é tolerada, e a curtida é conferida no banco antes da resposta.
- **P2 — taxa de conclusão:**
  - eventos ganham `journey_id` (migração `0017`);
  - a taxa usa só jornadas com início no período e chegada da mesma
    jornada;
  - com menos de 5 jornadas, mostra ausência de dados.

### Decisões técnicas e por quê
- **Conta provisória em vez de verificada:** o código do convite pode ser
  repassado por canal manual, que não prova o controle do endereço. O
  acesso empresarial vem do convite; a identidade global, só da
  verificação por e-mail. Por isso a exceção ficou restrita ao portal web,
  e a API de login do portal continua estrita.
- **Travas compartilhadas na escrita:** `FOR SHARE` na ordem já usada
  pelas ações de acesso, que travam o espaço com `FOR NO KEY UPDATE`.
  Com isso, a decisão e a escrita se excluem sem criar ciclos de espera. A
  conta continua sendo travada só no fim, na reconferência da sessão.
- **Órfãos em vez de exclusão física:** com arquivos endereçados pelo
  conteúdo, "conferir que não há uso e apagar" sempre deixa uma janela de
  corrida com o reuso. O pedido aceitou manter órfãos, que nunca são
  servidos.
- **Credencial das métricas = sessão do app:** é o único mecanismo de
  identidade confiável existente; um token de aparelho gerado sem conta
  seria igualmente fabricável. Os eventos continuam sem identificar o
  visitante.
- **Coorte por início:** a taxa de um período considera as jornadas
  iniciadas nele, e a chegada pode ter ocorrido ou chegado depois
  (offline). A regra é estável para qualquer filtro, ao custo de a taxa de
  um período poder subir com eventos atrasados, o que foi documentado.

### Como testar
- `cd backend && .venv/Scripts/python -m pytest -q tests/test_auditoria_painel.py`
- `cd backend && .venv/Scripts/python -m pytest -q` (suíte completa)

### Resultados dos testes
- **`tests/test_auditoria_painel.py`:** 24 aprovados e 2 pulados.
  - Os pulados são de concorrência real: escritas simultâneas com a
    suspensão e reuso simultâneo do mesmo arquivo. Só rodam no PostgreSQL
    descartável, que não estava disponível.
  - Rodado 3 vezes seguidas, sem variação.
- **Prova contra o código antigo:** o mesmo arquivo rodado contra o commit
  `05e0879` deu **21 falhas** dos 24 testes executados, e o teste
  determinístico das imagens, acrescentado depois, também falha no código
  antigo. Os testes que passam nos dois são proteções de regressão: a
  curtida repetida e a exclusão sequencial.
- **Suíte completa do backend:** 619 aprovados, 89 pulados (PostgreSQL) e nenhuma falha; antes das correções eram 595 aprovados e 87 pulados.

### Problemas encontrados e como foram resolvidos
- **Teste travado:** o teste de reuso simultâneo com duas threads travou
  uma vez no SQLite em memória, onde as threads dividem uma conexão.
  Passou a rodar só no PostgreSQL, como os demais testes de concorrência;
  no SQLite, o achado é coberto pelo teste determinístico.
- **Separação dos commits por achado:** a numeração dos trechos muda a
  cada aplicação ao índice. Quatro commits locais saíram misturados,
  foram desfeitos (sem push) e refeitos conferindo a numeração a cada
  passo.

### Pendências / próximos passos
- **Concorrência no PostgreSQL:** rodar os dois testes de concorrência real
  quando o banco descartável estiver disponível.
- **Arquivos órfãos de imagens:** uma limpeza segura exigiria o backend
  parado. Fica para manutenção.
- **Conta "sequestrada":** quem cadastrou antes, pela API, uma conta
  provisória com o e-mail de outra pessoa impede essa pessoa de criar a
  conta pelo convite. A solução depende da redefinição de senha por
  e-mail, ou seja, de SMTP.
- **App Flutter:** seguir o contrato de envio autenticado com `journey_id`
  (`docs/ExpoGo_Painel_Expositores.md`, seção 5).

## [Painel Administrativo] — Edições, revisões, catálogo, moderação e indicadores — 2026-11-14

### O que foi implementado
Conclusão do Painel Administrativo sobre o que já existia (edições,
revisões, plantas, estandes, grafo, alinhamento, chegadas, rotas,
importação, pacote certificado, publicação e acesso dos expositores).
Documentação em `docs/ExpoGo_Painel_Administrativo.md`.

- **Preparar nova edição** (`app/edition_admin.py`, `duplicate_selective`):
  - duplicação seletiva, escolhendo plantas, estandes, posições,
    expositores, associações e grafo;
  - posições e associações ficam desmarcadas por padrão;
  - chegadas copiadas voltam marcadas "a conferir";
  - acessos dos expositores nunca passam de uma edição para outra.
- **Edição padrão do aplicativo** (`set_default_edition`, coluna
  `editions.is_default` com índice único parcial):
  - mais de uma edição pode estar publicada ao mesmo tempo;
  - a troca é explícita, travada, auditada e reversível.
- **Catálogo** `GET /api/v1/edicoes`: edições publicadas, padrão, revisão
  ativa, hash e URLs do manifesto e do inventário.
- **Restauração** (`publication.create_revision(from_revision=...)`):
  cria uma revisão nova com os dados de uma revisão já publicada; o
  `packageVersion` continua crescente.
- **Diferenças da revisão** (`app/revision_diff.py`):
  - estandes, expositores, pontos de interesse, nós, corredores e outras
    arestas;
  - marcas na planta.
- **Trilha administrativa** (`admin_audit_events`) e página de histórico
  da edição.
- **Moderação do feed** (`app/moderation.py`, `publication_moderations`):
  - retirar e liberar, sempre com justificativa;
  - publicação moderada não volta ao feed por ação do expositor.
- **Indicadores da edição** (`app/admin_dashboard.py`): cadastro, feed e
  navegação, com período, gráficos diários e taxa por jornada.
- **Importação assistida** (`app/exhibitor_import.py`):
  - sugestões de correspondência por nome, com confiança, para o mesmo
    cadastro ou para o código da edição anterior, só com aceite;
  - "você quis dizer" para códigos de estande parecidos;
  - recusa de duas linhas que aceitem o mesmo cadastro.
- **Sugestões de posição** (`app/placement_suggestions.py`): só com
  evidência (mesmo código, posicionado na edição de origem, mesma imagem
  de planta) e aplicadas por escolha.
- **Migração** `0018_painel_administrativo`. Telas novas e ajustes:
  - menu;
  - detalhe da edição: "No aplicativo", "Restaurar", "Últimas operações",
    etapa de publicação real;
  - formulário de nova edição;
  - lista de edições;
  - estilos comuns com o portal.

### Decisões técnicas e por quê
- **Restaurar cria revisão nova:** reativar a revisão antiga quebraria a
  versão crescente que o app exige e a ordem do histórico. Com uma revisão
  nova, a restauração passa pela mesma certificação e nada é apagado.
- **Edição padrão como coluna com índice único parcial:** a garantia de
  uma só padrão fica no banco. A troca trava as edições envolvidas em
  ordem de id. O histórico vem da trilha.
- **Duplicação seletiva por padrão conservadora:** o pedido proíbe copiar
  automaticamente associações e posições que podem ter mudado. Quem
  precisa de tudo marca tudo. Os testes antigos da duplicação passaram a
  marcar as opções que verificam.
- **Moderação mantém a publicação retirada ao liberar:** quem decide
  devolvê-la ao feed é a empresa. O administrador só remove o bloqueio.
- **Sugestões sem visão computacional:** semelhança de nomes (sem acentos,
  pontuação e termos societários) e evidência espacial objetiva (mesmo
  hash de planta). Sem evidência, o posicionamento é manual.
- **CSS:** o painel passou a carregar o CSS do portal (componentes
  comuns). A regra `.lead` do portal ficou restrita a `.portal`, para não
  mudar as páginas antigas.

### Como testar
- `cd backend && .venv/Scripts/python -m pytest -q tests/test_painel_administrativo.py`
- `cd backend && .venv/Scripts/python -m pytest -q` (suíte completa)

### Resultados dos testes
- **`tests/test_painel_administrativo.py`:** 17 aprovados e 1 pulado (a
  concorrência da edição padrão, só no PostgreSQL). Cobrem:
  - 2027 preparada com 2026 publicada e independente;
  - opções incoerentes;
  - duas edições publicadas e a troca e o retorno da padrão;
  - edição arquivada fora do catálogo;
  - atualização com diferenças, publicação e restauração (versão 3), com
    os pacotes antigos ainda baixáveis;
  - restauração só de revisão publicada;
  - revisão publicada somente leitura;
  - moderação: retirada, bloqueio no portal, liberação e trilha;
  - moderação exige administrador;
  - indicadores com dados reais e sem dados;
  - importação com e sem aceite, código da edição anterior, "você quis
    dizer" e aceite duplicado;
  - sugestões de posição;
  - páginas novas e isolamento entre edições.
- **Testes antigos ajustados por mudança intencional:** menu (rótulos
  novos), redirecionamento da criação de revisão (agora para as
  diferenças) e 6 testes de duplicação, que passaram a marcar as opções.
- **Suíte completa do backend:** 636 aprovados, 90 pulados (PostgreSQL, sem o banco descartável) e nenhuma falha; antes desta etapa eram 619 aprovados e 89 pulados.
- **Inspeção visual:** detalhe da edição, diferenças e indicadores
  fotografados com dados de exemplo. Isso levou à correção de dois textos
  antigos da etapa de publicação e do botão "Duplicar".

### Problemas encontrados e como foram resolvidos
- **Posição das marcas na planta:** as posições dos estandes são
  relativas à imagem (0 a 1), e a primeira versão da página de diferenças
  dividia pela largura em pixels. Corrigido antes do commit.
- **Textos desatualizados:** a página da edição ainda dizia que a
  publicação "não existe no painel". O texto passou a refletir o estado
  real das revisões.

### Pendências / próximos passos
- **App Flutter:** consumir o catálogo (`/api/v1/edicoes`), seguir a
  edição padrão e trocar de edição com a ativação segura já existente.
  Hoje o app atualiza uma única edição (Fase 8).
- **Grafo:** o painel não edita o grafo (cópia somente leitura). Mudança
  de corredor passa pelo pacote de origem da base espacial.
- **Concorrência no PostgreSQL:** rodar os testes de concorrência no banco
  descartável quando disponível.
- **Migrações no banco do painel:** antes da apresentação, rodar
  `alembic upgrade head` (`0016` a `0018`). Não foram executadas.

## [App do comprador] — Edições, novidades, conta, métricas e recálculo — 2026-11-15

### O que foi implementado
Integração do app Flutter aos painéis, sobre o que já existia (mapa,
rotas, checkpoints, Minha Feira, relatórios e sincronização de uma
edição). Documentação em `docs/ExpoGo_App_Comprador.md`.

- **`ApiClient`** (`lib/data/api/`): cliente JSON da API com as regras do
  cliente de pacotes (HTTPS em release, sem redirecionamento, prazos e
  limites).
- **Edições:**
  - `EditionCatalog` e `EditionPreference` (`GET /api/v1/edicoes`, guardado
    para uso offline);
  - edição escolhida ou padrão;
  - a troca de edição é preparada pelo `PackageUpdater`
    (`allowEditionChange`) e ativada só no boot seguinte;
  - `decideActivation(switchTo:)` com o resultado `switchEdition`;
  - `PackageStore.latestStoredOf`;
  - o Minha Feira passou a abrir depois do boot, na edição ativa.
- **Conta** (`BuyerAccount`): entrar, criar conta, confirmar o e-mail e
  sair pelos endpoints existentes. O token fica no
  `flutter_secure_storage`.
- **Novidades** (`FeedService`, `FeedScreen`):
  - feed da edição ativa, com detalhe e imagens;
  - curtidas e comentários com conta;
  - "Como chegar" pelo catálogo local.
- **Métricas** (`MetricsQueue`, `expogo_eventos.db`):
  - eventos de rota solicitada, navegação iniciada e chegada confirmada,
    com a mesma jornada entre início e chegada;
  - favoritos e visitas marcadas, ligados ao `MinhaFeiraStore.onMetric`;
  - envio só com conta.
- **Navegação** (`reroute`, `navigation_options.dart`): corrigir a
  localização, informar corredor bloqueado (só nesta jornada, numa cópia
  do grafo em memória), desfazer, alterar destino e encerrar.
- **Telas:** aba Novidades; Mais → Edição da feira e Minha conta.

### Decisões técnicas e por quê
- **Troca de edição só no boot:** preserva a regra de nunca trocar de
  grafo durante o uso (ADR-F53-001). A regra de ativação aceita outra
  edição só quando ela é o alvo explícito, o que mantém recusadas as
  trocas acidentais.
- **Minha Feira depois do boot:** a edição ativa só é conhecida depois
  dele. O teste de guarda da ativação foi atualizado para exigir a
  montagem com `editionId`.
- **Métricas autenticadas, mas sem identificar o visitante:** segue o
  contrato aprovado na auditoria. Sem conta, os eventos ficam na fila e
  não são enviados anonimamente.
- **Bloqueio local:** o roteador recebe uma cópia do grafo sem as arestas.
  O grafo certificado, o roteador e o gerador de instruções não mudam.
- **Sensores:** não entraram. O módulo de confiança continua experimental
  (CLAUDE.md §23.1), e alertas por sensor exigiriam validação física,
  que não houve.

### Como testar
- `flutter analyze --no-pub`
- `flutter test --no-pub test/data/sync/edition_switch_test.dart test/app/buyer_app_test.dart`
- `flutter test --no-pub` (suíte completa)

### Resultados dos testes
- **`edition_switch_test.dart`:** 4 aprovados.
  - A padrão do catálogo é baixada e ativada no boot seguinte.
  - A escolha manual funciona, e a volta para a 2026 funciona sem rede.
  - Um pacote corrompido não substitui a edição em uso.
  - O catálogo valida o formato.
- **`buyer_app_test.dart`:** 13 aprovados.
  - Corredor bloqueado com rota alternativa e desfazer.
  - Sem alternativa, a rota e o progresso continuam.
  - Correção de origem e ponto fora do mapa.
  - Conta: login, 401 e cadastro com 503.
  - Feed: leitura e curtida só confirmada.
  - Métricas: sem conta não envia; servidor fora do ar mantém; 401
    encerra a sessão; jornada e uuid.
- **Suíte completa e `flutter analyze`:** flutter analyze sem ocorrências; flutter test com 1.840 aprovados e 1 pulado (antes eram 1.823). APK release compilado (63,4 MB), sem servidor configurado no build.

### Problemas encontrados e como foram resolvidos
- **Atualizador assíncrono:** criar o atualizador depois do catálogo
  quebrou os testes da Fase 8, que o esperam logo depois do boot. Ele
  voltou a ser criado na hora, com o alvo do último catálogo guardado; o
  catálogo novo é consultado em paralelo e, se mudar o alvo, outra
  verificação começa depois.
- **Manifesto de teste:** o manifesto do teste usava uma chave
  inexistente (`nomeEdicao`). O validador recusou o pacote corretamente, e
  o teste foi corrigido para `nomes.edicao`.
- **Espera curta:** o teste de troca de edição tinha uma espera de 10 s,
  curta demais com a suíte inteira em paralelo. Passou para 60 s.
- **Conflito de dependência:** o `flutter_secure_storage` 9.x conflitava
  com o `share_plus` (win32). Ficou a 11.2.0.

### Pendências / próximos passos
- **Teste em aparelho:** o APK de demonstração foi compilado, mas não foi
  testado em Android físico nesta etapa.
- **Validação com o backend real:** troca de edição, feed, conta e
  métricas foram testados contra servidores locais que imitam a API.
- **SMTP:** sem ele, compradores novos não criam conta, e por isso não há
  curtidas, comentários nem métricas no uso real.
- **Sensores auxiliares e correção de origem pela planta:** não
  implementados.

## [App do comprador] — Login com papel, perfil no topo e publicação pelo vendedor — 2026-11-15

### O que foi implementado
**Backend:**
- **`SmtpMailer`** (`app/mailer.py`): envio real dos e-mails (verificação,
  recuperação de senha, convites), configurado por `EXPOGO_SMTP_*`
  (`app/config.py`, `create_app`). Os textos são em português, e o código
  vai no corpo do e-mail.
- **`app/api_publications.py`:** API de publicação pelo app (listar, criar
  com fotos por multipart, publicar, retirar, excluir), só com a sessão do
  app e as regras de `app/publications.py`.

**App:**
- **Boas-vindas** (`WelcomeScreen`) na primeira abertura com servidor e
  sem conta: Entrar, Criar conta ou Continuar sem conta.
- **Abas:** a barra de baixo ficou com quatro abas (Início, Minha feira,
  Expositores, Novidades). A aba "Mais" saiu.
- **Perfil:** `ProfileButton`, no canto superior direito de cada aba
  (`NavyHeader.trailing`, cabeçalho da Home, AppBar das Novidades), abre o
  `ProfileScreen`. Ele é a antiga tela "Mais", com o cartão da conta no
  topo: comprador ou vendedor, "Minhas publicações".
- **Vínculos:** `BuyerAccount` lê os vínculos (`/me/exhibitors`,
  `ExhibitorLink`) e calcula `sellerLinks(edição)`. A marca das
  boas-vindas fica no armazenamento seguro.
- **E-mail não confirmado:** no login, a conta não confirmada leva à
  confirmação com "Enviar código".
- **Vendedor:** `SellerService` e as telas `SellerPublicationsScreen` e
  `NewPublicationScreen`, com título, texto, até 6 fotos da galeria ou da
  câmera (`image_picker`) e "Publicar agora". As Novidades ganharam o botão
  "Publicar" para o vendedor.
- **`ApiClient.postMultipart`.**
- **Build profile:** permite HTTP só para `127.0.0.1`, para testar com o
  backend do computador via `adb reverse`.

### Decisões técnicas e por quê
- **Login oferecido, não obrigatório:** o CLAUDE.md exige que a navegação
  funcione offline e sem backend (§6, §18). Um login obrigatório travaria
  o mapa sem rede.
- **Papel decidido pelo backend:** o app só lê os vínculos para montar a
  interface. Cada chamada de publicação é autorizada de novo no servidor,
  com as linhas travadas (`lock_writer`), como no portal.
- **SMTP real em vez de caixa de saída local:** o código precisa provar a
  posse do e-mail. Sem configuração, nada muda: continua 503, sem simular
  envio.
- **Perfil reaproveita a tela "Mais":** as configurações (voz, edição) e as
  informações continuam acessíveis; só saíram da barra de baixo, a pedido.
- **Publicação numa transação:** criar, anexar fotos e publicar são uma
  única operação. Uma foto inválida desfaz tudo. Os arquivos já gravados
  ficam órfãos e nunca são servidos, como no portal.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_api_publicacoes_app.py`
- `cd backend && .venv\Scripts\python -m pytest` (suíte completa)
- `flutter test --no-pub test/app/seller_profile_test.dart test/features/shell/app_shell_test.dart`
- `flutter test --no-pub` e `flutter analyze --no-pub`

### Resultados dos testes
- **Backend:** `test_api_publicacoes_app.py` com 11 aprovados. Eles cobrem:
  - publicar com foto e aparecer no feed;
  - rascunho, publicar, retirar e excluir;
  - foto inválida desfaz tudo;
  - o vendedor só vê e gerencia as próprias publicações;
  - funcionário sem permissão: 403;
  - outra empresa: 404;
  - sessão de portal: 403;
  - configuração SMTP, texto dos e-mails e falha SMTP como 503.

  Suíte completa: 647 aprovados e 90 pulados (os de PostgreSQL, sem
  Docker de teste).
- **App:** `seller_profile_test.dart` com 9 aprovados. Eles cobrem:
  - o papel por edição, vínculo e permissão;
  - a falha nos vínculos não impede o login;
  - as boas-vindas;
  - o multipart com o token;
  - o 403 chega à tela, e um 401 encerra a sessão;
  - o Perfil;
  - a validação da nova publicação.

  Os testes do shell foram atualizados para as quatro abas e o ícone de
  perfil. Suíte completa: 1.848 aprovados, 1 pulado e 1 falha no
  `edition_switch_test`, rodando ao mesmo tempo que a compilação do APK. O
  arquivo passou sozinho (4 de 4) com a máquina livre: é a instabilidade
  por carga já registrada.
- **`flutter analyze`:** sem problemas.

### Problemas encontrados e como foram resolvidos
- **Links de convite:** o endereço base estava sem `/portal`, então o link
  gerado dava 404. A variável `EXPOGO_INVITE_BASE_URL` do servidor de
  teste foi corrigida.
- **Conta do convite não confirmada:** o convite aceito no portal não
  verifica o e-mail (auditoria P1). Por isso o login no app passou a levar
  à confirmação por código, que depende de SMTP.
- **Banco de teste sem a edição do app:** o `expogo_admin_demo` só tinha a
  edição de teste "ab27". A edição `abcasa-2026` foi criada nele a partir
  do pacote embutido (revisão 1, publicada), com a empresa de teste
  habilitada numa revisão 2 em rascunho. O banco principal não foi
  alterado.
- **Botão de envio fora da tela no teste de widget:** resolvido com
  `ensureVisible`.

### Pendências / próximos passos
- **SMTP:** configurar no `backend/.env` a senha de app do Gmail e validar
  o envio real.
- **Celular:** testar o fluxo completo no aparelho (o celular desconectou
  antes da instalação).
- **Card do feed:** mostra a empresa pelo nome do espaço. O "Como chegar"
  só funciona quando a empresa estiver associada ao cadastro da revisão
  publicada.

## [Auditoria] — Correções P2 do Codex: reentrância e respostas após o descarte — 2026-11-15

### O que foi implementado
Correções pontuais apontadas pelo Codex na auditoria dos commits `944624c`,
`4d5eea0` e `f29ccd5`, sem funcionalidade nova:

- **Ações repetidas e fechamento duplo** (`lib/features/seller/seller_screens.dart`):
  - **Lista de publicações:** a trava `_busy` agora é marcada de forma
    síncrona (`_claim`), antes de qualquer `await`, em publicar, retirar,
    excluir e abrir a nova publicação. Uma ação por vez: toques repetidos e
    ações diferentes no mesmo quadro iniciam uma única requisição.
  - **Diálogo de exclusão:** a resposta é consumida uma única vez
    (`answer`). "Excluir" repetido, ou "Excluir" e "Cancelar" juntos, fecham
    só o diálogo e excluem uma vez.
  - **Nova publicação:** `_submit` verifica a trava na entrada. Depois do
    sucesso, a tela continua ocupada até fechar. `_close` fecha uma única
    vez e só se a tela ainda for a rota atual. A escolha de foto também
    ficou protegida contra abertura dupla.
- **Respostas após o descarte:** `_load` verifica `mounted` na entrada.
  `_run`/`_perform` verificam `mounted` antes de mensagem, recarga e
  `setState`.
- **Boas-vindas** (`lib/features/account/welcome_screen.dart`): virou
  `StatefulWidget`. O fechamento ("Continuar sem conta", Voltar do Android
  ou login concluído) é consumido uma única vez e nunca fecha a rota de
  baixo; "Entrar"/"Criar conta" não abrem duas telas de conta.
- **`edition_switch_test`:** a causa da falha intermitente foi encontrada e
  corrigida (ver "Problemas").

### Decisões técnicas e por quê
- **Trava síncrona, e não só o botão desabilitado:** o botão só fica
  desabilitado no quadro seguinte. Dois toques no mesmo quadro chamam o
  mesmo callback duas vezes, então a trava precisa estar no início do
  handler.
- **Fechamento condicionado à rota atual:** evita que um `pop` atrasado
  feche a tela de baixo.
- **`backgroundWork()` no controller (`@visibleForTesting`):** torna
  observável a consulta do catálogo em segundo plano, que já existia. Não
  muda o comportamento do app: só permite que quem encerra o controller
  espere essa gravação.

### Como testar
- `flutter test --no-pub test/features/seller/seller_reentry_test.dart`
- `flutter test --no-pub test/data/sync/edition_switch_test.dart` (repetido)
- `flutter analyze --no-pub` e `flutter test --no-pub`

### Resultados dos testes
- **`seller_reentry_test.dart` (novo):** 11 aprovados.
  - Nova publicação: dois acionamentos no mesmo quadro geram 1 envio e
    fecham só a tela; um toque durante a animação de saída não faz nada; a
    falha libera para tentar de novo; resposta depois de sair não causa
    erro.
  - Lista: toques repetidos e ações diferentes no mesmo quadro geram 1
    requisição; "Excluir" confirmado repetidamente e "Cancelar" no mesmo
    quadro geram 1 exclusão, e a lista não fecha; cancelar libera as
    ações; respostas tardias da ação e da lista depois de sair não causam
    erro.
  - Boas-vindas: "Continuar" repetido, ou Voltar junto com "Continuar",
    fecha só as boas-vindas, uma vez; "Entrar" duplo abre uma tela de
    conta.
- **`edition_switch_test.dart`:**
  - antes da correção: 2 falhas em 10 execuções seguidas com a máquina
    livre;
  - depois: 30 de 30 aprovadas.
- **Suíte completa:** 1.860 aprovados e 1 pulado, sem falhas.
- **`flutter analyze`:** sem problemas.
- **Backend:** nenhum arquivo do backend mudou, então contratos,
  permissões e moderação são os mesmos.

### Problemas encontrados e como foram resolvidos
- **Falha intermitente do `edition_switch_test`:** antes, ela tinha sido
  atribuída à carga da máquina. Em execuções repetidas com a máquina
  livre, falhou em 2 de 10, então a carga não era a causa.
  - **Erro real:** estava no `tearDown`, e não numa expectativa:
    `PathAccessException ... errno 32` ao apagar a pasta temporária.
  - **Diagnóstico:** com o `tearDown` instrumentado, a pasta tinha
    `expogo_edicao.json.<n>.tmp`, a gravação atômica do catálogo disparada
    em segundo plano na segunda abertura. O `fechar()` do teste esperava só
    a verificação do pacote, e não essa gravação.
  - **Correção:** o teste passa a esperar `backgroundWork()` antes de
    fechar. Prazos e expectativas não mudaram.
- **Testes de toque duplo mais fracos que o esperado:** depois do primeiro
  `pop`, o próprio Navigator ignora toques na rota que sai, então o segundo
  toque nem chegava à trava. Os testes passaram a acionar o callback do
  botão diretamente, simulando dois toques no mesmo quadro.
- **Validade dos testes:** com as travas desligadas temporariamente, 4 dos
  testes novos falharam (envio duplo, ações simultâneas, exclusão repetida
  e "Entrar" duplo).

### Pendências / próximos passos
- **Android físico:** validar no aparelho o comportamento com toques reais
  rápidos e animações de navegação. Os testes cobrem o caso de dois
  acionamentos no mesmo quadro.

## [Auditoria] — Correção final das duas pendências P2 (seleção de foto e fechamento do diálogo) — 2026-11-15

### O que foi implementado
Correções pontuais da segunda verificação do Codex sobre `b78275e`, em
`lib/features/seller/seller_screens.dart`:

- **Envio durante a seleção de foto:**
  - `_submit` passa a recusar o envio enquanto `_picking` estiver ativo,
    na primeira linha, antes de qualquer `await`;
  - enquanto a galeria ou a câmera está aberta, os botões "Publicar",
    "Galeria" e "Câmera" ficam desabilitados;
  - `_add` também recusa com a tela ocupada ou fechando;
  - cancelamento (`null`), falha da plataforma (`PlatformException`) ou
    qualquer outro erro liberam a trava no `finally` e não acrescentam
    foto. A falha mostra a mensagem.
- **Fechamento externo do diálogo de exclusão:**
  - `answer` só fecha o diálogo se a rota dele ainda estiver ativa e for a
    atual;
  - se o diálogo já saiu (Voltar do Android ou toque fora), a resposta é
    consumida e nada é fechado;
  - depois do `showDialog`, a resposta é marcada como consumida em qualquer
    caso, então um callback atrasado de "Excluir" nunca faz `pop` na tela
    de publicações nem exclui.

### Decisões técnicas e por quê
- **A rota do diálogo, e não só a flag, decide o fechamento:** o Voltar e
  o toque fora fecham o diálogo sem passar pelos botões. Conferir
  `isActive`/`isCurrent` da rota do próprio diálogo garante que um `pop`
  atrasado não atinja a rota de baixo.
- **Trava refletida na interface:** além da trava no handler, o botão
  desabilitado deixa claro que a foto ainda está sendo escolhida.

### Como testar
- `flutter test --no-pub test/features/seller/seller_reentry_test.dart`
- `flutter analyze --no-pub` e `flutter test --no-pub`

### Resultados dos testes
- **`seller_reentry_test.dart`:** 18 aprovados, 7 deles novos.
  - Seleção pendente: o callback de "Publicar" acionado antes de a galeria
    responder não envia nada, e os botões ficam desabilitados. Ao concluir,
    a publicação sai com 1 foto.
  - Seleção cancelada: libera o envio, sem foto.
  - Falha do seletor: mostra o erro, libera o envio sem foto e não gera
    exceção.
  - Dois toques na galeria: abrem um único seletor.
  - Voltar do Android → "Excluir" duas vezes antes do próximo quadro: a
    lista continua aberta, nada é excluído e as ações voltam a funcionar.
  - Toque fora → "Excluir" atrasado: mesmo resultado.
  - Confirmação normal repetida: exclui uma vez.
- **Validade dos testes:** com as duas correções desfeitas
  temporariamente, 4 dos testes novos falharam (publicar com a seleção
  pendente, seleção cancelada, Voltar + Excluir, toque fora + Excluir).
- **Testes de toque:** os testes acionam o callback capturado do botão, e
  não só o toque na tela. Assim o cenário chega de fato ao handler, sem
  ser barrado antes pelo Navigator.
- **Suíte completa:** 1.867 aprovados e 1 pulado, sem falhas.
- **`flutter analyze`:** sem problemas.
- **Correções anteriores:** as proteções de `b78275e` e a correção do
  `edition_switch_test` foram mantidas sem alteração.

### Problemas encontrados e como foram resolvidos
- **Bytes de imagem no teste:** o primeiro teste da seleção usava bytes que
  não formam uma imagem, e a pré-visualização (`Image.memory`) falhava.
  Foi trocado por um PNG 1×1 válido.

### Pendências / próximos passos
- **Android físico:** validar o seletor real (`image_picker`) com galeria e
  câmera, o Voltar do aparelho e o toque fora do diálogo durante as
  animações. Os testes cobrem a ordem dos eventos, mas não o comportamento
  do sistema e do plugin.

## [App do comprador] — Ícone de perfil só na aba Início — 2026-11-15

### O que foi implementado
- **Ícone de perfil:** o `ProfileButton` saiu das abas Minha feira,
  Expositores e Novidades e ficou só no cabeçalho da aba Início, a pedido
  do autor.
- **Botão "Publicar":** o botão do vendedor nas Novidades continua igual.
  "Minhas publicações" continua no Perfil.

### Decisões técnicas e por quê
- Um único ponto de acesso ao Perfil deixa os cabeçalhos das outras abas
  mais limpos. A conta e as configurações não são usadas com frequência
  durante a visita.

### Como testar
- `flutter test --no-pub test/features/shell/app_shell_test.dart`

### Resultados dos testes
- **`app_shell_test`:** o teste das quatro abas passou a conferir o ícone
  só na Início e a ausência dele nas demais.
- **Testes executados:** `app_shell_test`, `seller_profile_test` e
  `widget_test`, com 18 aprovados.
- **`flutter analyze`:** sem problemas.

### Problemas encontrados e como foram resolvidos
- Nenhum.

### Pendências / próximos passos
- **Dados do visitante:** favoritos, visitas, gastos e orçamento continuam
  só no aparelho, por edição, e não por conta (CLAUDE.md §18). Sincronizar
  por conta seria uma funcionalidade nova, a decidir.

## [Painéis + app] — Fluxo de convites e acessos dos expositores — 2026-11-15

### O que foi implementado
Os quatro ajustes autorizados, com um único app para compradores e
vendedores. Detalhes em `docs/ExpoGo_Painel_Expositores.md` ("Fluxo de
convites e acessos").

- **`app/access_validity.py` (novo):** concentra as regras novas:
  - datas e fuso America/Sao_Paulo, com fim de dia **exclusivo**;
  - situação calculada (pendente, ativo, suspenso, expirado);
  - `require_open` (403 `access_expired`);
  - associação obrigatória (`require_linked`, 409 `space_not_linked`);
  - intervalo permitido para a validade.
- **Modelos e migração `0019_acesso_expositores`:**
  - `editions.fair_starts_on` / `fair_ends_on`, com `ck_edicao_datas_feira`;
  - `exhibitor_spaces.access_ends_at`;
  - `exhibitor_invitations.delivery`;
  - `exhibitor_space_events.access_ends_at`;
  - o evento `validade_definida`.

  Todas as colunas são nulas, e nenhum dado existente muda.
- **Serviços (`exhibitor_access.py`):**
  - `enable_space` exige associação e aplica a validade padrão na primeira
    habilitação;
  - `set_access_end` (novo);
  - `invite_owner` exige associação e acesso não expirado;
  - o convite guarda o canal e leva o nome da edição;
  - `accept_invitation` recusa acesso expirado e confirma o e-mail da conta
    quando o convite veio **por e-mail** e o destinatário é o próprio;
  - `portal_eligible` e a gestão da equipe respeitam a expiração.
- **Autorização:** `authz.exhibitor_context` e `publications.lock_writer`
  conferem a validade a cada operação.
- **`membership_payload`** (`/me/exhibitors`): ganhou `access_ends_at` e
  `access_expired`.
- **Painel Administrativo:**
  - datas da feira na página da edição, auditadas;
  - situação com "Expirado", validade e associação na lista e no detalhe
    do acesso;
  - "Válido até" e "Usar o padrão";
  - o convite oferece a escolha "Enviar por e-mail" ou "Repasse manual".
- **E-mail do convite:** traz a edição, o link individual, o código de
  reserva, os passos para criar a senha e o endereço de entrada no portal.
- **Portal:** o login e a escolha de empresa explicam o acesso expirado (com
  a data), separado de suspensão.
- **App:** `ExhibitorLink` considera `access_expired`, então o "Publicar"
  some. O Perfil explica que o acesso de vendedor terminou nesta edição.
  As funções de comprador não mudaram.

### Decisões técnicas e por quê
- **Fim exclusivo em UTC:** gravar 00:00 do dia seguinte (local) evita a
  lacuna de "23:59:59" e as ambiguidades de fuso. Toda comparação é entre
  instantes UTC.
- **Expiração calculada na hora:** sem tarefa agendada e sem mudar o estado
  do espaço. Por isso sessões abertas não contornam o prazo, a prorrogação
  vale na hora e o histórico fica intacto.
- **Acessos legados sem associação ou sem validade:** não são bloqueados de
  repente. O painel os mostra como pendência, e convites novos exigem a
  associação.
- **Confirmação de e-mail só no convite por e-mail:** quem usou o token
  recebeu a mensagem naquele endereço. O repasse manual não prova isso
  (mantém a decisão P1 da auditoria para esse canal).
- **Habilitar depois do fim da feira:** aplica o padrão real, já vencido. O
  acesso nasce expirado e o painel pede prorrogação, em vez de ficar sem
  prazo.
- **Falha do SMTP:** o envio acontece dentro da transação. Uma falha desfaz
  tudo (o convite anterior continua valendo), e o administrador tenta de
  novo.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_acesso_expositores.py`
- `cd backend && .venv\Scripts\python -m pytest` (suíte completa)
- `flutter test --no-pub test/app/seller_profile_test.dart` e `flutter analyze --no-pub`

### Resultados dos testes
- **`test_acesso_expositores.py` (novo):** 23 aprovados. Cobrem:
  - fim de dia exclusivo em São Paulo;
  - datas da edição: validação, auditoria e restrição do banco;
  - associação obrigatória (serviço e painel), e o acesso legado sem
    associação;
  - convite por e-mail sem código na tela, com canal e edição registrados;
  - texto do e-mail;
  - falha do SMTP sem estado inconsistente, com nova tentativa;
  - repasse manual explícito;
  - ativação por e-mail confirma e libera o app;
  - conta pendente confirmada pelo convite;
  - o convite não confirma outro e-mail;
  - token inválido ou revogado;
  - vendedor convidado por e-mail publica pelo app;
  - validade padrão e edição sem datas;
  - expiração no app, no portal (sessão aberta e login novo) e na equipe;
  - expirado, suspenso e sem permissão distintos;
  - convite e aceite recusados com o acesso expirado;
  - prorrogação e seus limites;
  - isolamento entre as edições 2026 e 2027;
  - tela do admin;
  - feira encerrada.
- **Testes antigos ajustados:** os de `test_auditoria_painel` passaram a
  usar o repasse manual, e a garantia de "não confirma" continua para esse
  canal. Três testes que convidavam ou habilitavam espaço sem associação
  passaram a associar antes.
- **Backend completo:** 670 aprovados e 90 pulados (os de PostgreSQL), sem
  falhas.
- **App:** `seller_profile_test` com 10 aprovados (novo: acesso expirado por
  edição). Suíte Flutter completa com 1.868 aprovados e 1 pulado.
- **`flutter analyze`:** sem problemas.

### Problemas encontrados e como foram resolvidos
- **Data sem fuso do SQLite:** o SQLite devolve a data e hora sem fuso, e o
  teste a convertia como hora local. A comparação passou a usar `as_utc`
  (o código já tratava assim).
- **Sessão de portal da API:** o login no portal web revoga essa sessão
  (regra existente). Os cenários da sessão aberta no portal web e na API
  ficaram em testes separados.
- **Datas da feira em teste:** datas já passadas fazem o acesso nascer
  expirado, que é o comportamento correto. O teste da tela usa datas
  futuras, e um teste próprio cobre a feira encerrada.

### Pendências / próximos passos
- **Banco de demonstração:** migrado para a 0019, com backup verificado
  antes. As edições existentes ficaram sem datas, e os acessos sem
  validade: regularizar pelo painel.
- **Banco principal:** continua na 0015 (sem autorização para migrar).
- **Validação real:** o envio real do convite (SMTP já configurado) e o
  fluxo no Android físico.

## [Painel Administrativo] — Modernização: menu de quatro áreas, abas e revisões corretas — 2026-11-15

### O que foi implementado
Reorganização do painel sem novas regras de negócio nem migrações. A
organização final está descrita em `backend/README.md` ("Organização do
painel").

1. **Identificação das revisões** (`d71786a`): o título e o menu mostravam
   "Publicada · revisão 2" com a revisão 2 em rascunho, juntando a situação
   da edição com o número da revisão mais recente. Agora aparece "No ar:
   revisão 1 · Em preparação: revisão 2", pelo estado de cada revisão.
2. **Menu de quatro áreas e seletor de edição** (`4f5cc10`):
   - `navigation.py` reescrito: Edições, Expositores, Moderação do feed e
     Indicadores, com a área ativa calculada pelo endereço da página;
   - barra superior com o seletor da edição em trabalho
     (`/admin/edicao-atual`, guardada na sessão);
   - entradas `/admin/expositores` e `/admin/indicadores`;
   - menu recolhível abaixo de 860 px, link para pular ao conteúdo e foco
     visível;
   - o painel deixou de carregar o `portal.css`: as regras compartilhadas
     passaram para o `admin.css`.
3. **Edição em três abas** (`a5fc49a`):
   - **Visão geral** compacta: resumo, preparação em 6 etapas verificáveis
     incluindo a publicação (`overview.roadmap`), próximo passo, pendências
     e miniatura da planta. Saíram o anel de porcentagem e os cartões
     repetidos;
   - **Preparar edição** (página nova): as ferramentas técnicas em grupos
     (Mapa, Feira, Publicação), com a situação e o link de cada uma, e o
     alerta de rotas que antes ficava no menu;
   - **Histórico**: revisões, diferenças, restauração, preparar nova edição
     e as operações administrativas.
4. **Expositores em três abas** (`4eaa8e6`):
   - **Cadastros**: lista, cadastro manual e importação;
   - **Gerenciar** (página nova): estandes, importação de estandes,
     associação expositor↔estande, posições e chegadas por planta,
     sugestões e as pendências relacionadas;
   - **Acessos**: as telas de convites, validade e equipe.

   As abas foram colocadas sobre as páginas existentes, com as mesmas
   rotas e serviços.
5. **Indicadores e moderação** (`8f881f3`):
   - indicadores principais em destaque, demais números e gráficos diários
     em "Mais indicadores";
   - moderação com filtros num bloco, coluna da edição, ação "Revisar" e
     estados vazios distintos;
   - o aviso de que o app "ainda não envia" eventos foi corrigido, porque
     ele já envia.
6. **Ajustes da validação visual** (`782c435`): a situação das revisões
   aparece só na barra superior, o menu fechado no celular sai do alcance
   do teclado (`visibility`) e os botões em linha não quebram.
7. **Desempenho** (`8e9c931`): as listas de expositores e estandes passaram
   a carregar os vínculos de uma vez (ver "Problemas").

### Decisões técnicas e por quê
- **Edição em trabalho na sessão, só como contexto:** o seletor não
  autoriza nada. Toda rota continua recebendo e conferindo o `edition_id`
  da URL, e abrir uma página de outra edição a torna a edição em trabalho,
  para não mostrar uma edição e operar outra.
- **Menu sem cálculos:** antes, cada página recalculava o grafo, as rotas,
  o alinhamento e as contagens só para os indicadores do menu. Esses
  avisos agora ficam na página Preparar edição.
- **Progresso verificável:** são 6 etapas concluídas ou não, e a
  publicação só conta com a revisão mais recente publicada. Antes, o anel
  mostrava uma média de 5 etapas sem a publicação e podia marcar 100% com
  um rascunho.
- **Abas sobre as páginas existentes:** nenhuma rota, serviço ou regra
  mudou. Associação obrigatória, confirmação de e-mail, expiração,
  publicação e certificação estão preservadas.
- **Estilos novos só no painel (`.admin`):** o Portal dos Expositores, que
  usa o mesmo `admin.css` e a mesma estrutura de menu, não muda.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_painel_navegacao.py tests/test_publication_queries.py`
- `cd backend && .venv\Scripts\python -m pytest` (suíte completa)
- Validação visual: script Playwright com o Chrome contra o servidor de
  demonstração (scratchpad, fora do repositório).

### Resultados dos testes
- **`test_painel_navegacao.py` (novo):** 14 aprovados. Cobrem:
  - as revisões publicada e em preparação, também no histórico;
  - o seletor e as entradas novas, com e sem edições;
  - o isolamento pela URL e o acesso sem login;
  - o menu responsivo e o CSS;
  - as abas da edição, com todas as ferramentas acessíveis;
  - as abas dos expositores sobre as páginas existentes;
  - indicadores e moderação.
- **Testes ajustados à nova organização:** `test_interface`, `test_web_spaces`,
  `test_routes` (o alerta de rotas agora fica em Preparar),
  `test_plans_stands` (a tabela de revisões agora fica no Histórico) e
  `test_publication_queries`.
- **Backend completo:** 680 aprovados e 90 pulados (os de PostgreSQL), sem
  falhas.
- **Custo de consultas:** constante com 5 ou 125 cadastros:
  `[9, 17, 11, 12, 7]` (pendências, visão geral, expositores, estandes,
  acessos).
- **Navegador (Chrome, Playwright):** 9 páginas no desktop (1440 px), 3 no
  celular (390 px) e o portal.
  - nenhum erro de JavaScript;
  - nenhuma rolagem horizontal;
  - nenhum item do menu quebrado;
  - o menu do celular abre, fecha com Esc e fica fora do teclado quando
    fechado;
  - o seletor mantém a área ao trocar de edição.
- **Flutter:** nenhum arquivo do app mudou nesta etapa.

### Problemas encontrados e como foram resolvidos
- **Regressão de desempenho escondida:**
  - **Causa:** o menu antigo chamava `load_stand_links` a cada página, e a
    lista de expositores se aproveitava disso sem depender explicitamente.
    Com o menu leve, ela passou a fazer 131 consultas com 125 cadastros.
  - **Como apareceu:** o teste de custo existente detectou.
  - **Correção:** as listas de expositores e de estandes passaram a fazer a
    carga agrupada, e o teste mede também a lista de estandes.
- **Macros do Jinja sem o contexto da página:** as macros importadas não
  recebem as variáveis da página (`status_labels`). Resolvido com
  `import ... with context`.
- **Menu do celular "fechado" ainda acessível:** o deslocamento para fora da
  tela não tirava os links do Tab. A validação no navegador acusou, e o
  menu passou a usar `visibility: hidden` quando fechado.
- **Commits incompletos ou errados:**
  - um `git add` falhou depois de `git rm`, e o commit levou só a remoção;
  - outro commit levou ao log uma entrada antiga duplicada, por causa de um
    arquivo de mesmo nome no scratchpad.

  Os dois foram emendados localmente, sem push.

### Pendências / próximos passos
- **Cadastro central de empresas** (`companies`): fica para a próxima etapa,
  com migração e a definição da chave da empresa (CNPJ ou código estável).
- **Validação em telas reais:** conferir em monitores e tablets reais;
  aqui, a validação foi feita pelo Chrome em modo automatizado.

## [Painel Administrativo] — Dashboard, Configurar feira com Publicar e Convites — 2026-11-15

### O que foi implementado
Ajuste pedido pelo autor depois da modernização, porque o painel tinha
ficado simples demais e a área de publicar tinha sumido do menu
(`97a49ea`).

- **Menu:** Edições, **Dashboard**, **Configurar feira**, Expositores e
  Moderação do feed.
- **Edições:** serve só para escolher (ou criar) a feira. O cartão
  seleciona a edição e abre o Dashboard dela.
- **Dashboard** (`/admin/dashboard`, antes "Indicadores"; o endereço
  antigo continua valendo):
  - visitantes no app: rotas solicitadas, navegações iniciadas, chegadas
    confirmadas, taxa de conclusão, favoritos adicionados e visitas
    marcadas;
  - funil da navegação e empresas mais procuradas (barras horizontais);
  - seis gráficos diários, com a tabela dos números por dia;
  - expositores e acessos: habilitadas, sem responsável, convites
    pendentes, expirados, expositores cadastrados e estandes associados;
  - feed e preparação da feira (6 etapas).
- **Configurar feira:** abas Visão geral, Preparar, **Publicar** (o pacote
  da revisão em preparação: exportar, certificar e publicar) e Histórico.
  As páginas técnicas (plantas, grafo, alinhamento, rotas, diferenças,
  pacote) também mostram essas abas.
- **Expositores:** abas Cadastros, Gerenciar e **Convites** (antes
  "Acessos").

### Decisões técnicas e por quê
- **Séries novas sem mudar o resto:** só foram acrescentadas as séries
  diárias de `favorito_adicionado` e `visita_marcada`, eventos que o app já
  enviava. Os demais cálculos são os mesmos.
- **Gráficos de uma série cada, no mesmo azul:** seguindo as boas práticas
  de visualização, cada gráfico tem uma única série, as cores de status
  (verde e vermelho) não são usadas como cor de série, há dica ao passar o
  mouse e os números ficam disponíveis em tabela.
- **Dados de acesso e preparação:** reaproveitam serviços existentes
  (`space_overview.access_overview`, `access_validity.is_expired`,
  `overview.roadmap`), só para leitura.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_painel_navegacao.py tests/test_interface.py tests/test_painel_administrativo.py`
- `cd backend && .venv\Scripts\python -m pytest`

### Resultados dos testes
- **Testes direcionados:** 87 aprovados e 3 pulados.
- **Backend completo:** 680 aprovados e 90 pulados (os de PostgreSQL), sem
  falhas.
- **Navegador (Chrome, Playwright):** sem erros de JavaScript, sem rolagem
  horizontal e sem quebra no menu, também no celular.
- **Banco de demonstração:** o Dashboard aparece com zeros, porque a feira
  ainda não tem eventos de visitantes; os gráficos se preenchem quando o
  app enviar eventos.

### Problemas encontrados e como foram resolvidos
- Nenhum novo. Os testes da organização anterior (4 áreas, aba "Acessos",
  Indicadores) foram atualizados para a nova.

### Pendências / próximos passos
- **Dashboard com dados reais:** validar com eventos reais, quando o app
  for usado na feira ou num teste com celulares.
- **Cadastro central de empresas:** continua pendente.

## [Aplicativo] — Modernização visual e de usabilidade do app — 2026-11-15

### O que foi implementado
Evolução visual do aplicativo Flutter, sem mudar funcionalidades, regras,
contratos de API, roteamento, checkpoints nem sincronização. O Painel
Administrativo e o Portal dos Expositores ficaram congelados nesta etapa.
Foram 4 commits de código: `12a4f64`, `d08fb70`, `3ae5f9b` e `7d65493`.

- **Tema e componentes** (`lib/core/design/`,
  `lib/features/common/expogo_messages.dart`):
  - O tema passou a definir `FilledButton`, `OutlinedButton`,
    `SegmentedButton`, `Card`, `Dialog`, `BottomSheet`, `Switch`, FAB e os
    campos (ajuda, erro, ícones, espaçamento).
  - Novas cores no tema: `borderStrong`, fundos suaves de sucesso, aviso e
    erro, e as cores de favoritos e relatórios (antes repetidas nas telas).
  - Três componentes comuns: `ExpoGoEmptyState` (estado vazio),
    `ExpoGoInlineMessage` (aviso com ícone, anunciado ao leitor de tela) e
    `ExpoGoSectionTitle`.
- **Boas-vindas:**
  - símbolo, marca, assinatura e três benefícios reais do app;
  - "Entrar", "Criar conta" e "Continuar sem conta" sempre visíveis sem
    rolar. Em telas baixas, o símbolo e os benefícios saem;
  - as travas de fechamento único continuam iguais.
- **Conta (entrar, criar, confirmar):**
  - título e explicação para cada modo; ícones nos campos;
    mostrar/ocultar senha; foco que passa do e-mail para a senha; envio
    pelo teclado; indicador de carregamento no botão;
  - erros e sucessos em aviso com ícone;
  - validação local antes de enviar: e-mail com "@", senha preenchida, 12
    caracteres no cadastro e código preenchido;
  - um formulário por modo, para que trocar de modo limpe os avisos e
    mantenha o que foi digitado;
  - conta aberta: avatar com a inicial, selo "Conta confirmada" e "Sair"
    destacado.
- **Perfil:**
  - seções Conta, Aplicativo (voz, edição com o nome, dados da feira) e
    Ajuda e informações;
  - papel (comprador ou vendedor) em selo com ícone; acesso de vendedor
    expirado em aviso.
- **Barra inferior:** indicador em pílula atrás do ícone da aba atual. As
  quatro abas são as mesmas.
- **Início:** a edição em uso aparece sob a mensagem e abre a tela "Edição
  da feira".
- **Expositores:**
  - o cartão mostra o nome em destaque, a categoria e a referência do
    estande (rua e avenida);
  - o cartão ganhou o atalho "Como chegar", que segue o mesmo fluxo de
    rota dos detalhes;
  - nos detalhes, "Criar rota até aqui" virou a ação principal.
- **Minha feira:**
  - o resumo virou um cartão só, e continua depois de Relatórios;
  - Meus gastos: orçamento, barra, porcentagem usada, gasto e restante num
    cartão; "Adicionar gasto" acima da lista;
  - favoritos e visitas usam o estado vazio comum.
- **Novidades:** cabeçalho igual ao das outras abas, com a edição; cartões
  mais limpos; estados vazio e de erro com "Tentar de novo"; comentários
  com avatar e contagem.
- **Publicações do vendedor:** estado com ícone, contagens discretas, aviso
  de moderação, ações compactas, formulário com ajuda no título, erro em
  linha e envio em largura total.
- **Navegação:**
  - o progresso aparece como "Etapa X de Y", com barra mais visível e
    "Cheguei aqui" maior;
  - a rota recomendada tem o título "Etapas da rota" e instruções em texto
    escuro;
  - os controles do mapa seguem o tema.

### Decisões técnicas e por quê
- **Tema antes das telas:** padronizar botões, campos e cartões no tema
  melhora todas as telas de uma vez e evita estilos duplicados.
- **`FilledButton` e `OutlinedButton` sem largura total no tema:** eles
  aparecem lado a lado em linhas. A largura total é pedida tela a tela.
- **Validação local só como atalho:** ela não substitui as regras do
  servidor, só evita viagens inúteis. O mínimo de 12 caracteres é o mesmo
  do backend.
- **Ordem do Minha feira mantida:** um teste existente fixa Relatórios
  abaixo de Meus gastos e antes do resumo. Essa decisão anterior foi
  respeitada; só o visual do resumo mudou.
- **"Etapa X de Y":** deixa explícito o progresso por etapa (CLAUDE.md
  §14). Os testes que conferiam "X de Y" foram atualizados para o novo
  texto.
- **Formulário de publicação com rolagem simples:** o formulário ficou mais
  alto, e a lista preguiçosa deixava de montar o botão de envio fora da
  tela. Com `SingleChildScrollView`, todos os campos e botões ficam
  montados. As travas de reentrância (`b78275e`, `249d3ad`) não mudaram.
- **Sem mudanças no backend, nas migrações, nos bancos, no roteador, nos
  checkpoints ou na sincronização.**

### Como testar
- `flutter analyze`
- `flutter test test/features/account` (testes novos)
- `flutter test`

### Resultados dos testes
- **`flutter analyze`:** nenhum problema.
- **Suíte completa:** 1875 aprovados e 1 pulado, sem falhas.
- **Testes novos** (`test/features/account/account_screen_test.dart`, 7
  casos):
  - validações de entrar e criar conta;
  - mostrar/ocultar senha;
  - troca de modo mantendo o e-mail;
  - conta indisponível sem servidor;
  - boas-vindas com as três opções visíveis em 360×560 e 360×900.
- **Celular (Android físico, HyperOS):**
  - o APK de perfil foi instalado e a tela Início foi conferida por
    captura, com o chip da edição e a barra nova;
  - o HyperOS bloqueia toques simulados pelo computador (`INJECT_EVENTS`),
    então as demais telas não foram percorridas automaticamente.

### Problemas encontrados e como foram resolvidos
- **Boas-vindas na altura de 900 px com 360 de largura:** "Continuar sem
  conta" passava 28 px da tela. A solução foi reduzir os espaçamentos e
  esconder os benefícios abaixo de 760 px de altura.
- **Minha feira:** o primeiro arranjo (resumo no topo) quebrou um teste que
  fixa a ordem. A ordem anterior foi restaurada.
- **Formulário de publicação:** com mais espaço entre os campos, o botão de
  envio saiu da área montada pela `ListView` nos testes. A solução foi
  trocar por `SingleChildScrollView`.
- **Teste de deslizar em Visitas:** falhou uma vez dentro da pasta, sob
  carga. Passou isolado e em duas novas execuções completas da pasta.

### Pendências / próximos passos
- **Conferência visual no celular:** percorrer manualmente boas-vindas
  (aparece só na primeira abertura), conta, Minha feira, Novidades,
  publicação do vendedor e navegação.
- **Teste de deslizar em Visitas:** acompanhar se a falha intermitente se
  repete.

## [Aplicativo] — Login mais simples e edição automática — 2026-11-15

### O que foi implementado
Ajuste pedido pelo autor depois de ver a modernização no celular
(`b076076`).

- **Conta:**
  - saíram as três abas do topo (Entrar, Criar conta, Confirmar); cada
    modo é uma tela simples;
  - a troca entre modos é feita por links abaixo do botão: "Não tem conta?
    Criar conta", "Recebeu um código por e-mail? Confirmar e-mail" e "Já
    tem conta? Entrar";
  - a linha inteira do link é o alvo de toque;
  - saiu a nota de rodapé, que repetia o que a tela de boas-vindas e o
    Perfil já dizem.
- **Edição da feira:**
  - saiu a lista "Edições publicadas" com a escolha manual;
  - a tela só mostra a edição em uso e, quando houver, o aviso de que a
    organização passou a usar outra, que vale na próxima abertura.
- **Início:** o chip da edição ficou só informativo, sem toque e sem a
  seta que sugeria um menu.

### Decisões técnicas e por quê
- **A escolha manual saiu só da interface.** No controlador, ela continua
  existindo (`chooseEdition`, `manualEditionId`) e é usada pelos testes de
  troca de edição. Sem a tela, o app segue sempre a edição padrão definida
  pela organização no painel, ou a ativa quando não há padrão.
- **O celular do autor já estava em "Seguir a edição padrão"**, então
  nenhum dado mudou com o ajuste.

### Como testar
- `flutter test test/features/account`
- `flutter analyze`

### Resultados dos testes
- **Conta:** 8 testes aprovados. Há um novo que confere os links de troca
  e outro que confere a ausência das abas.
- **Testes relacionados** (seller, app, home, shell, sync): aprovados.
- **`flutter analyze`:** nenhum problema.
- **Celular:** o APK de perfil foi reinstalado no aparelho.

### Problemas encontrados e como foram resolvidos
- **Toque no link caía fora do botão:** no teste, o toque caía no texto da
  pergunta, e não no botão. A solução foi tornar a linha inteira tocável,
  o que também ajuda no celular.

### Pendências / próximos passos
- **Edição padrão no painel:** a organização precisa marcar a edição
  padrão. Hoje a tela informa que ainda não há uma, e o app segue a ativa.

## [Aplicativo] — Rota recomendada: origem e destino num cartão só — 2026-11-15

### O que foi implementado
Pedido do autor depois de avaliar a usabilidade da tela no celular
(`6e7d4d5`).

- **Origem e destino num cartão só:**
  - antes eram dois cartões lado a lado; agora é um cartão com duas
    linhas, no estilo dos apps de mapa: ponto verde (origem) em cima e
    pino vermelho (destino) embaixo, ligados por um pontilhado;
  - cada linha mostra o nome e, em cinza, o lado, a categoria ou a
    localização;
  - tocar na linha ou no "×" troca aquela ponta, pelo mesmo fluxo de
    antes.
- **Saíram os cartões de resumo** "2 vias / 1 mudança de via" e "2
  instruções / 2 checkpoints". Nada foi colocado no lugar, a pedido do
  autor.

### Decisões técnicas e por quê
- **Repetiam a lista "Etapas da rota"**, logo abaixo.
- **Usavam termos internos** ("via", "checkpoint") que o visitante não
  usa para decidir nada.
- **Tiravam altura do mapa**, que é o elemento principal da tela.
- **Rótulos "Origem" e "Destino" só para leitores de tela:** na tela, o
  ponto verde e o pino vermelho já indicam qual é qual.
- **Giro do mapa com dois dedos:** foi avaliado e descartado pelo autor.
  Os nomes escritos na planta fazem parte da imagem e ficariam de lado ou
  de cabeça para baixo. Arrastar e aproximar com os dedos já funcionavam
  (`InteractiveViewer`).

### Como testar
- `flutter test test/features/route`

### Resultados dos testes
- **Testes de rota, busca, shell e escolha de lugar:** 125 aprovados. Os
  testes passaram a localizar origem e destino pelas chaves dos cartões e
  pelos rótulos de acessibilidade, e a conferir a ausência do resumo.
- **`flutter analyze`:** nenhum problema.
- **Celular:** o APK de perfil foi reinstalado.

### Problemas encontrados e como foram resolvidos
- Nenhum.

### Pendências / próximos passos
- **Conferir a tela no celular** com nomes longos de origem e destino.

## [Aplicativo] — Início no formato de app de mapa — 2026-11-15

### O que foi implementado
Pedido do autor, com o Google Maps como referência de formato, sem copiar
a identidade visual.

- **A planta da feira ocupa o Início inteiro:**
  - usa o mesmo `ExpoMapView` das outras telas de mapa, com arrastar,
    pinça para zoom e os botões de aproximar, afastar e enquadrar;
  - não mostra rota, posição nem "você está aqui".
- **Saíram** o texto "ExpoGo", a frase "Navegue pela feira com mais
  facilidade" e o cartão "Explore a planta da feira".
- **Busca:**
  - pílula branca flutuante no topo, com o avatar do perfil dentro dela;
  - a área de toque ocupa a altura toda da barra;
  - as sugestões continuam presas logo abaixo da barra.
- **Atalhos** (Expositores, Ruas e avenidas, Pontos de interesse): chips
  logo abaixo da busca, roláveis na horizontal.
- **Edição em uso:** selo discreto no canto inferior esquerdo do mapa.
- **`ProfileButton`:** ganhou a variante para fundo claro (`onDark:
  false`).

### Decisões técnicas e por quê
- **Sem rolagem no Início:** o mapa é fixo e as peças flutuam sobre ele.
  Por isso o teclado não encolhe a tela (`resizeToAvoidBottomInset:
  false`), e as sugestões continuam terminando acima do teclado, pela
  medição que já existia.
- **Ícones da barra de status escuros:** o Início agora tem fundo claro
  (`AnnotatedRegion`).
- **Sem planta no build:** o mapa mostra o traçado dos corredores,
  calculado uma vez por referencial. Antes de a base carregar, uma frase
  explica que o mapa aparece depois.
- **`AppShellState.openMap`:** deixou de ser chamado pelo Início, mas
  continua disponível.

### Como testar
- `flutter test test/features/home`
- `flutter test`

### Resultados dos testes
- **Testes do Início:** atualizados, 16 aprovados.
  - O teste de rolagem das sugestões e o do cartão da planta saíram,
    porque não existem mais.
  - Entraram testes que conferem a ausência da marca e do cartão, os
    atalhos logo abaixo da barra e o aviso de mapa ainda não carregado.
- **Suíte completa:** 1876 aprovados e 1 pulado.
- **`flutter analyze`:** nenhum problema.
- **Celular:** APK de perfil instalado. A captura do Início mostrou o mapa
  em tela cheia, a busca com o avatar, os atalhos, o selo da edição e os
  controles de zoom.

### Problemas encontrados e como foram resolvidos
- **Área de toque da busca:** ocupava só a altura do texto. Foi esticada
  para a altura toda da barra.

### Pendências / próximos passos
- **Usar o Início no celular:** conferir o zoom com os dedos e a busca com
  o teclado aberto.

## [Aplicativo + Backend] — Marca, começar rota, busca por voz e "Pergunte" (Gemini) — 2026-11-15

### O que foi implementado
Pedido e autorização explícita do autor, com o Google Maps como referência
de funções.

- **Marca no mapa:** selo "ExpoGo · edição em uso" no canto inferior
  esquerdo do mapa do Início (`e923a31`).
- **Começar rota:** botão azul no canto inferior direito, que abre a
  escolha do destino. Os controles de zoom subiram, com o parâmetro novo
  `controlsBottom` do `ExpoMapView` (`e923a31`).
- **Busca por voz** (`e923a31`, `33c5c6d`):
  - `lib/data/voice/voice_input.dart`, com `speech_to_text` e
    reconhecimento do aparelho em pt-BR;
  - o microfone fica na barra de busca e abre a busca sem o teclado;
  - o texto falado preenche o campo e usa a mesma busca de quem digita,
    com as sugestões ao vivo;
  - entraram a permissão `RECORD_AUDIO` e a consulta ao
    `RecognitionService` no `AndroidManifest`.
- **Backend do "Pergunte"** (`7e2a138`):
  - `app/assistant.py` e `app/api_assistant.py`, com a rota
    `POST /api/v1/assistente/{edicao}`;
  - a base vem do pacote publicado da edição: `expositores.csv` e
    `pois.csv`;
  - o Gemini recebe regras fixas: só usar a base, não inventar estande,
    distância, tempo ou posição, e responder em JSON;
  - cada lugar devolvido é conferido contra a base, e o que não existir é
    descartado (até 8 lugares).
- **App do "Pergunte"** (`80230e1`):
  - chip "Pergunte" como primeiro da fila no Início;
  - tela `AskScreen` com saudação, sugestões e conversa;
  - cartões dos lugares com "Como chegar", que entra no fluxo de rota de
    sempre;
  - pergunta digitada ou falada, enviada uma por vez.
- **CLAUDE.md:** a nota de 2026-11-15 registra as duas extensões
  aprovadas e as regras do assistente.

### Decisões técnicas e por quê
- **Gemini só no backend:** a chave (`EXPOGO_GEMINI_API_KEY`) fica no
  servidor, porque dentro do APK poderia ser extraída. O Firebase continua
  fora, como o CLAUDE.md determina.
- **Chave no cabeçalho:** vai em `x-goog-api-key`, nunca na URL, que pode
  parar em log.
- **Sem dependência nova no servidor:** a chamada HTTP usa só a biblioteca
  padrão.
- **Conferência contra a base:** é o que corta as "alucinações". O app só
  mostra lugares que existem no pacote da edição, e o roteamento continua
  sendo o A* local.
- **Privacidade:** só a pergunta e os dados públicos da feira vão ao
  Gemini. Nada da conta, favoritos, visitas ou gastos.
- **Sem conta exigida:** quem usa o app sem conta também pergunta.
- **Limite de 30 perguntas por IP por hora:** usa a tabela de tentativas
  que já existe. Não houve migração.
- **Sem chave configurada:** a rota responde 503 e nunca simula resposta.
- **Prazo do Gemini de 12 s no servidor:** cabe dentro do prazo de
  resposta do cliente do app, que é de 15 s.
- **Voz é ditado:** não é navegação por voz. O texto passa pela busca que
  já existe, e sem reconhecimento disponível o app avisa.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_assistente.py`
- `flutter test test/features/assistant test/features/home`
- `flutter analyze` e `flutter test`

### Resultados dos testes
- **Backend, assistente:** 13 testes novos aprovados. Eles cobrem:
  - a base real do pacote, com 372 expositores;
  - o descarte de lugares inventados, com tipo errado ou repetidos;
  - o limite de 8 lugares;
  - a chave no cabeçalho;
  - a resposta 503 sem chave, 502 com o modelo falhando e 429 no limite
    por IP;
  - a recusa de campo extra.
- **Backend completo:** 693 aprovados e 90 pulados (PostgreSQL).
- **App:** testes novos para o microfone (fala vira termo, aparelho sem
  voz, fechar a busca para de ouvir), o botão de rota, o chip "Pergunte" e
  a tela `AskScreen` (indisponível, sugestão, envio único, sem internet,
  pergunta falada).
- **Suíte do app:** 1886 aprovados e 1 pulado. `flutter analyze` sem
  problemas.
- **Celular:** APK instalado. A captura mostrou o microfone na busca, o
  chip "Pergunte", o selo ExpoGo e o botão de rota.

### Problemas encontrados e como foram resolvidos
- **Chip fora da tela no teste:** com quatro chips, "Pontos de interesse"
  passou a ficar fora da tela no teste. O teste agora rola até ele, como o
  visitante faria.

### Pendências / próximos passos
- **Chave do Gemini:** o autor precisa colocá-la no `backend/.env`. Depois
  disso, testar as perguntas reais e ajustar o prompt, se for preciso.
- **Voz no aparelho:** testar o reconhecimento de nomes de expositores e o
  uso sem internet.

## [Backend] — Assistente ativado com a chave real do Gemini — 2026-11-15

### O que foi implementado
- **Chave do Gemini:** o autor colocou a chave no `backend/.env`, fora do
  git. Em nenhum momento ela foi exibida ou registrada.
- **Modelo padrão:** passou de `gemini-2.5-flash` para `gemini-3.5-flash`
  (`fa05737`).

### Decisões técnicas e por quê
- **Troca de modelo:** o `gemini-2.5-flash` respondeu 404 ("no longer
  available to new users"). Entre os modelos Flash que a chave lista, o
  `gemini-3.5-flash` respondeu em cerca de 1 s, e outros dois estouraram o
  prazo.

### Como testar
- Servidor local com a chave e
  `POST /api/v1/assistente/abcasa-2026 {"pergunta": "..."}`.

### Resultados dos testes
- **Perguntas reais**, com 5 a 7 s por resposta:
  - **"onde tem expositores de flores?":** 8 expositores da categoria
    Flores;
  - **"quero comprar panelas e utensílios de cozinha":** expositores de
    Utilidades;
  - **"onde fica a praça de alimentação?":** "Ruas 14 e 15, entre as
    Avenidas H e I", com os pontos de alimentação;
  - **"qual o expositor mais perto de mim?":** o assistente explicou que o
    app não conhece a localização do visitante, como a regra pede.
- **`tests/test_assistente.py`:** 13 aprovados.

### Problemas encontrados e como foram resolvidos
- **Aspa sobrando:** a linha da chave começava com uma aspa sem
  fechamento. Ela foi removida.
- **Script do servidor local:** o script de demonstração não lia a última
  linha do `.env`, que não termina com quebra de linha. O laço de leitura
  foi corrigido.

### Pendências / próximos passos
- **Testar no celular:** perguntas digitadas e faladas, e o "Como chegar"
  dos cartões.
- **Base sem produtos:** a base só tem nome e categoria dos expositores,
  então perguntas por produto específico ("panelas") são respondidas pela
  categoria mais próxima.

## [Backend] — Assistente: tempo de resposta e modelo de reserva — 2026-11-15

### O que foi implementado
Correção depois do primeiro teste do autor no celular, em que o app
mostrou "O assistente não respondeu agora" (`fd1f4bf`).

- **Raciocínio reduzido:** o modelo principal (`gemini-3.5-flash`) passou
  a usar `thinkingLevel: low`.
- **Modelo de reserva:** se o principal falhar, ficar sobrecarregado (503)
  ou estourar o prazo, há uma única nova tentativa no
  `gemini-3.5-flash-lite`.
- **Prazos:** 8 s no principal e 5 s na reserva. Somados, ficam abaixo dos
  15 s de espera do app.
- **Log:** o motivo de cada falha passa a ir para o log do servidor, com o
  modelo e o tipo do erro, sem a chave nem a pergunta.

### Decisões técnicas e por quê
- **Medição antes de mudar:** o diagnóstico chamou o Gemini direto com a
  base real.
  - **Sem raciocínio reduzido:** as respostas levaram de 8 a 24 s, acima
    do prazo de 12 s da versão anterior.
  - **Erros 503:** duas chamadas receberam "high demand" do Google.
  - **Com `thinkingLevel: low`:** de 2,7 a 3,2 s.
  - **No modelo lite:** de 1,3 a 2,0 s.

### Como testar
- `cd backend && .venv\Scripts\python -m pytest tests/test_assistente.py`

### Resultados dos testes
- **Testes do assistente:** 14 aprovados. O teste novo confere o
  raciocínio baixo no principal, a queda para a reserva no 503 e os prazos
  somados abaixo de 15 s.
- **Perguntas reais:**
  - **diagnóstico direto no Gemini:** 4 perguntas de 1,8 a 3,9 s, inclusive
    as duas que tinham falhado antes;
  - **pelo servidor local:** uma pergunta respondida em 4,0 s.

### Problemas encontrados e como foram resolvidos
- **Lentidão e sobrecarga do Gemini:** as respostas estouravam o prazo ou
  vinham com 503. A solução foi o raciocínio reduzido e o modelo de
  reserva.

### Pendências / próximos passos
- **Nova validação no celular:** repetir os testes do autor com a correção.

## [Aplicativo] — Abas no visual claro do Início e ajustes do autor — 2026-11-15

### O que foi implementado
Pedido do autor depois de usar o app: as outras abas não pareciam o mesmo
app do Início (`85e3496`).

- **Cabeçalho das abas e das telas internas** (`NavyHeader`, nome mantido
  por compatibilidade):
  - fundo claro com linha fina, título grande escuro e voltar escuro;
  - ícones escuros na barra de status.
  - Vale para Minha feira, Favoritos, Visitas, Gastos, Relatórios,
    Expositores e Novidades.
- **Barra superior do tema** (`AppBarTheme`): também clara, com texto
  escuro, linha fina e ícones escuros na barra de status. Vale para Conta,
  Perfil, Edição, Pergunte, rota recomendada, publicações e as demais
  telas com `AppBar`.
- **Detalhes do expositor:** a faixa azul-marinho virou uma faixa azul
  clara.
- **Busca de Expositores:** pílula clara, como a do Início.
- **Continuam escuros:** a abertura do app, as boas-vindas e o cabeçalho
  da navegação por etapas, que é o modo "seguindo a rota".
- **Início:** o selo do mapa mostra só "ExpoGo", sem o nome da feira, para
  nunca ficar desatualizado quando a edição trocar.
- **"Marcado como visitado":** o aviso com "Desfazer" some sozinho em 4 s
  (`persist: false`). Antes, ele ficava na tela até ser arrastado.
- **Filtros de Expositores:**
  - saiu o filtro de quantidade (3, 5, 10, Todos), que só escondia
    resultados;
  - entrou "Favoritos", que mostra só os expositores favoritados e
    acompanha a estrela;
  - Região, Ordenar e categorias continuam.

### Decisões técnicas e por quê
- **Unificação pelo tema e pelo cabeçalho comum:** resolve todas as telas
  de uma vez, sem mexer em lógica.
- **Filtro de quantidade:** o autor questionou o filtro, que tinha entrado
  na F5.2 ("3 expositores de flores"). A lista já mostra quantos foram
  encontrados e rola até o fim. "Favoritos" usa dados que o app já tem.
- **Aviso que não sumia:** nas versões novas do Flutter, um SnackBar com
  ação fica na tela até ser arrastado. `persist: false` com duração de 4 s
  devolve o comportamento esperado.

### Como testar
- `flutter test test/features/expositores test/features/minha_feira test/features/home`
- `flutter analyze` e `flutter test`

### Resultados dos testes
- **Suíte completa:** 1888 aprovados e 1 pulado. `flutter analyze` sem
  problemas.
- **Testes novos:**
  - o aviso de visitado some sozinho;
  - o filtro "Favoritos" mostra só os favoritos e acompanha a estrela;
  - o selo do Início só tem a marca.
- **Teste de quantidade:** virou o de categoria Flores com todos os 18 e
  sem o antigo filtro.
- **Celular:** APK instalado. A captura do Início mostrou o selo só com
  "ExpoGo".

### Problemas encontrados e como foram resolvidos
- **Teste de deslizar em Visitas:** falhou de forma intermitente com a
  suíte inteira rodando. Passou nas repetições isoladas. A espera pela
  gravação real no banco subiu de 4 × 60 ms para 10 × 60 ms.

### Pendências / próximos passos
- **Conferência visual no celular:** as abas Minha feira, Expositores e
  Novidades e as telas internas. O HyperOS bloqueia toques simulados pelo
  computador, então essa conferência é manual.

## [Aplicativo] — Expositores: quantidade de 1 a 5 e deslizar para Minhas visitas — 2026-11-15

### O que foi implementado
Pedido do autor depois de usar a versão anterior (`9d4a660`).

- **Filtro de quantidade de volta:**
  - opções 1, 2, 3, 4, 5 ou Todos (antes eram 3, 5, 10 ou Todos);
  - com o filtro ligado, a contagem mostra "Mostrando N de M
    expositores";
  - o filtro "Favoritos" continua.
- **Deslizar para Minhas visitas:**
  - arrastar o cartão de um expositor para a direita revela a faixa azul
    "Adicionar às visitas";
  - ao soltar, o expositor entra no fim dos planejados de Minhas visitas
    (`MinhaFeiraStore.addVisit`), e o cartão volta ao lugar;
  - aparece o aviso "... adicionado às suas visitas.", com "Desfazer"
    (`removeVisit`), que some sozinho em 4 s;
  - se o expositor já estiver nas visitas, o aviso diz isso e nada é
    duplicado;
  - uma dica do gesto aparece acima da lista.

### Decisões técnicas e por quê
- **Mesmo gesto e mesma linguagem de Minhas visitas:** o app já usa
  `Dismissible`, a faixa colorida com ícone e o aviso com "Desfazer" para
  marcar visitado. O cartão não sai da lista (`confirmDismiss` devolve
  `false`), porque a lista de expositores não muda.
- **Sem armazenamento local:** o gesto não existe, já que não haveria onde
  guardar.

### Como testar
- `flutter test test/features/expositores`

### Resultados dos testes
- **Expositores:** 12 aprovados.
  - O teste de quantidade confere as opções de 1 a 5 (sem 10) e "Mostrando
    3 de 18".
  - O teste novo do gesto cobre adicionar, "Desfazer", não duplicar, o
    aviso de quem já está nas visitas e o aviso sumindo sozinho.
- **Suíte completa:** 1889 aprovados e 1 pulado. `flutter analyze` sem
  problemas.
- **Celular:** APK de perfil instalado.

### Problemas encontrados e como foram resolvidos
- **Teste travado no encerramento:** o teste novo passava, mas travava ao
  fechar o banco em memória. As gravações disparadas pela tela entram na
  fila do store dentro do relógio simulado, e um `runAsync(close)` simples
  espera para sempre. O auxiliar passou a fechar o store conduzindo
  quadros, como o teste de Minhas visitas já faz.

### Pendências / próximos passos
- **Gesto no celular:** conferir o arraste em convivência com a rolagem da
  lista.

## [Aplicativo] — Expositores sem a dica de texto do gesto — 2026-11-15

### O que foi implementado
- **Dica removida:** saiu, a pedido do autor, a dica "Deslize um expositor
  para a direita para colocá-lo em Minhas visitas", que ficava acima da
  lista de Expositores.
- **O gesto continua:** a faixa azul "Adicionar às visitas" aparece ao
  arrastar o cartão.

### Decisões técnicas e por quê
- **Dica desnecessária:** o autor considerou a mensagem desnecessária, e
  a faixa azul já mostra a ação durante o próprio gesto.

### Como testar
- `flutter test test/features/expositores`

### Resultados dos testes
- **Expositores:** 12 aprovados. O teste passou a conferir que a dica não
  aparece.

### Problemas encontrados e como foram resolvidos
- Nenhum.

### Pendências / próximos passos
- Nenhuma.

## [Aplicativo] — Ruas e avenidas em duas etapas, atalhos, mapa, Relatórios e gasto — 2026-11-15

### O que foi implementado
Lista de ajustes pedida pelo autor depois de usar o app (`51f9d23` e
`78baffd`).

- **Ruas e avenidas em duas etapas**, em todo o app
  (`lib/features/place_selection/crossing_picker.dart`):
  - o visitante começa por **Rua** ou **Avenida** e escolhe a via;
  - depois aparecem só as vias do outro tipo que cruzam a escolhida;
  - **aba "Ruas e Avenidas" do destino:** antes era uma lista corrida de
    164 cruzamentos;
  - **origem por via:** ganhou a opção de começar pela avenida;
  - **"Onde você está?" e mapa de planejamento:** ganharam o atalho "Rua e
    avenida";
  - **busca por texto** (Início e mapa): continua achando o cruzamento
    digitado.
- **Atalhos do Início:** cada um abre só a sua categoria, com título
  próprio e sem as abas das outras. A busca e o botão "Começar rota"
  continuam com as três abas.
- **Mapas sem + e −:** o zoom é com os dedos (pinça), e fica o botão
  "enquadrar".
- **Expositores:** a contagem e o "Limpar filtros" só aparecem com busca
  ou filtro ligado.
- **Relatórios:**
  - os três PDFs ficam num único cartão, uma linha por relatório, com o
    "Gerar PDF" compacto à direita;
  - em tela estreita ou com fonte grande, o botão desce para baixo do
    texto;
  - o Excel continua em destaque.
- **"Adicionar gasto":**
  - valor em destaque no topo;
  - "Onde foi?" com dois cartões (Expositor ou Outro);
  - expositor numa linha com "Trocar";
  - atalhos de descrição (Alimentação, Transporte, Estacionamento);
  - linha "Sobram / Passa R$ … do orçamento".

### Decisões técnicas e por quê
- **Cruzamentos vindos da estrutura:** saem de `crossingsByRua` (rua e
  avenida já separados), reagrupados por avenida quando é preciso. Nenhum
  rótulo é interpretado e nenhum par inexistente é oferecido. O
  roteamento não mudou: o cruzamento continua indo como destino ou origem,
  como antes.
- **Busca por texto mantida:** quem digita "rua 9" já encontra o
  cruzamento direto. As duas etapas são para quem navega pela lista.
- **Mapas sem + e −:** os botões saíram de todos os mapas, para manter o
  padrão. O "enquadrar" continua, como saída para quem se perde no zoom.
- **Área de toque mínima:** o "Gerar PDF" compacto mantém os 52 dp, porque
  um teste existente exige esse valor.
- **Confirmação de excesso e trava de salvar:** os mesmos de antes na
  folha de gasto.

### Como testar
- `flutter test test/features/place_selection test/features/map test/features/minha_feira test/features/expositores test/features/home`
- `flutter analyze` e `flutter test`

### Resultados dos testes
- **Suíte completa:** 1895 aprovados e 1 pulado. `flutter analyze` sem
  problemas.
- **Testes novos:**
  - agrupamento por rua e por avenida, em ordem natural e sem inventar
    pares;
  - destino em duas etapas, começando pela rua e pela avenida;
  - atalho de categoria sem abas;
  - origem começando pela avenida;
  - linha do orçamento na folha de gasto;
  - atalhos do Início sem abas e "Começar rota" com elas.
- **Testes atualizados:**
  - os de zoom passaram a usar a pinça;
  - o contador deve sumir sem filtro;
  - o fluxo de busca usa a origem em duas etapas.
- **Celular:** APK de perfil instalado.

### Problemas encontrados e como foram resolvidos
- **Relatórios:** a linha com o botão compacto estourava em 320 dp com
  fonte 1,6×. O layout passou a se adaptar à largura.
- **Fluxo de busca:** o teste procurava a rua como `ListTile` e falhou na
  suíte completa. O localizador foi atualizado para a nova lista.

### Pendências / próximos passos
- **Conferência no celular:**
  - as duas etapas de ruas e avenidas;
  - os atalhos do Início;
  - a folha de gasto;
  - a tela de Relatórios.
- **Acessibilidade:** sem + e −, quem não consegue fazer a pinça depende
  do "enquadrar". Avaliar uma alternativa, se for preciso.
