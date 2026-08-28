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
