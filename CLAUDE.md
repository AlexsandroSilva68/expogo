# CLAUDE.md — ExpoGo: Sistema de Navegação Indoor com Orientação Visual Guiada

> Este arquivo é lido automaticamente pelo Claude Code no início de toda
> sessão neste projeto. Ele é o contrato do projeto — se um prompt específico
> contradisser algo aqui, este arquivo prevalece. Não altere a arquitetura
> descrita abaixo sem justificar tecnicamente por quê, e sem que isso seja
> pedido explicitamente.

## 0.1 Decisões arquiteturais vigentes (base espacial ABCasa)

Seis decisões fechadas em `docs/ExpoGo_Decisoes_A_B_C.md` e já incorporadas
às seções abaixo. Em caso de dúvida, elas prevalecem:

1. O peso das arestas representa **custo geométrico relativo, não metros**
   (§7.1).
2. A navegação usa **checkpoints confirmados pelo usuário** como posição
   lógica (§14).
3. O pedômetro **não é requisito** para progressão automática da rota (§13).
4. Sensores são **evidência auxiliar de possível desvio**, não medida de
   progresso (§15).
5. Dados importados da planta usam eixo Y de imagem; o domínio converte
   para **+Y para cima**, com transformação explícita e reversível (§7.4).
6. O Módulo 5 atual é **experimental**, da estratégia anterior, e não se
   integra ao novo roteamento até ser redesenhado (§23.1).

## 0.2 Decisão posterior: dois modos de acompanhamento (M3.0)

O ExpoGo tem **dois modos visuais de acompanhamento da mesma navegação —
Mapa e Câmera/HUD —, ambos no MVP**. Não são dois mecanismos de navegação:
os dois leem a mesma rota e a mesma sessão de checkpoints (§11.1). O mapa
deixou de ser "complementar pós-MVP".

## 0.3 Decisão posterior: edição e pacote de dados (ADR-F53-001, F5.3)

Fechada em `docs/ExpoGo_ADR_F53_001.md` (2026-10-20). **Decidida, ainda
não implementada.** A implementação segue a ordem do ADR (§5 dele), a
partir da F5.3.2. Em resumo:

- O foco é exclusivamente a ABCasa, com **uma edição ativa por vez**. A
  edição inicial é **`abcasa-2026`**: o conteúdo hoje embutido no APK é a
  revisão 1 dela.
- **Identidade de lugar:** `(editionId, tipo, idLocal)`. Um id nunca é
  reutilizado para outra entidade na mesma edição. Um id retirado só
  volta, como a mesma entidade, com confirmação explícita no manifesto.
- **Revisões** (`packageVersion`, inteiro crescente) mantêm a edição e os
  dados do visitante.
- **Dados do visitante:** favoritos, visitas, gastos e orçamento ficam
  **por edição**; a orientação por voz é global. Não há transferência
  automática de favoritos entre edições, e itens removidos nunca são
  apagados.
- **Pacote:** manifesto ao lado dos CSVs em `assets/base_espacial/`
  (mesmos caminhos), com hashes, tamanhos, dimensões da planta, convenção
  espacial e compatibilidade. A planta continua fora do git, e o manifesto
  registra o hash dela.
- **Ativação** de pacote só na inicialização segura, sem rota ativa.
- **Importador** de planilha (só a da ABCasa): normaliza o cadastro e
  associa a nós de aproximação já existentes. Nunca cria nós, corredores,
  acessos ou rotas; mudança de associação em `nos.csv` exige validação
  espacial.
- **F5.3** usa só pacotes locais controlados. Painel web, API, PostgreSQL e
  sincronização ficam na **F5.4**.

## 0. Nome do projeto

**ExpoGo** — nome comercial do app. Nome técnico do pacote Flutter:
`expogo`. Use `ExpoGo` em textos, títulos de tela e documentação; use
`expogo` (minúsculo) em identificadores de código, `pubspec.yaml` e nome do
pacote Android.

## 1. Contexto e problema real

TCC de Sistemas de Informação (UNIP). O sistema resolve um problema real de
wayfinding: em feiras B2B de grande porte, com centenas de expositores
distribuídos em pavilhões extensos (estudo de caso: ABCasa Fair), visitantes
perdem tempo relevante da visita localizando expositores e pontos de
interesse, por falta de orientação ativa (mapas estáticos exigem que o
próprio visitante interprete posição e trace o caminho).

> Números específicos do evento (área, quantidade de expositores/visitantes)
> ficam de fora deste contrato — não afetam a implementação. Use-os na
> monografia apenas com a fonte oficial confirmada.

## 2. Objetivo do sistema

Orientar o visitante, em tempo real, do ponto onde está até um destino
escolhido, usando um grafo do ambiente + roteamento local + orientação visual
pelo mapa da feira e pela câmera — sem depender de GPS, QR Codes ou beacons
instalados no evento.

## 3. Escopo do MVP

Grafo + roteamento local, seleção de origem/destino, **modo Mapa** (planta,
rota e progresso por checkpoint), calibração inicial explícita, **modo
Câmera** + HUD direcional, orientação relativa por sensores,
**checkpoints confirmados pelo usuário** como posição lógica, SQLite local,
sincronização com backend (FastAPI + PostgreSQL).

## 4. Explicitamente FORA do MVP

- Seta de AR ancorada espacialmente em 3D (ARCore/ARKit) — só entra depois do
  núcleo funcionar, se houver tempo.
- GPS como mecanismo de localização.
- Posicionamento contínuo do visitante, e distância ou tempo (ETA)
  apresentados como se fossem localização real (§11.1).
- QR Codes ou beacons instalados no evento.
- Categorias avançadas, favoritos, histórico, avaliação, assistente com IA,
  navegação por voz.
- Funcionalidades promocionais (orçamento, descontos), lista de visitas e
  funcionalidades sociais.
- Filtros probabilísticos (Kalman ou similar) — a decisão de checkpoint é por
  regras/heurística, deliberadamente mais simples.
- Calibração individual de comprimento de passada por usuário.
- Firebase — o modelo de dados é relacional (PostgreSQL já decidido).

**Não implemente nada da lista acima antes que o núcleo do MVP esteja
completo e validado, mesmo que pareça simples de adiantar.**

> **Nota (2026-10-20, ADR-F53-001).** Favoritos, lista de visitas,
> gastos/orçamento e orientação por voz foram implementados como
> **extensão aprovada** na M3 (segunda rodada, 2026-10-01, "Minha feira"
> e "Mais"), fora do núcleo do MVP. A lista acima continua como registro
> do escopo original. Os demais itens dela seguem fora e não devem ser
> implementados sem pedido explícito.

> **Nota (2026-11-15, pedido explícito do autor).** Duas extensões
> aprovadas no Início, fora do núcleo do MVP:
>
> - **Busca por voz:** a fala vira texto na busca que já existe
>   (`speech_to_text`). É ditado, e não navegação por voz.
> - **"Pergunte ao ExpoGo":** assistente com IA (Gemini). Regras:
>   - roda **só no backend**, e a chave fica no servidor;
>   - responde **só com a base publicada** da edição;
>   - cada lugar devolvido é conferido contra essa base;
>   - nunca calcula rota nem afirma posição do visitante;
>   - precisa de internet, e o resto do app segue offline.

## 5. Stack decidida

- App: Flutter + Dart. Android como plataforma principal de validação; iOS
  secundário/opcional.
- Roteamento: grafo + A*, implementados em Dart, **executados localmente no
  app** (não no backend).
- Banco local: SQLite via `sqflite`.
- Backend: FastAPI (Python).
- Banco do servidor: PostgreSQL — fonte oficial dos dados.
- Sincronização: API REST, pacote único (grafo + expositores + categorias),
  sob demanda — não em tempo real.
- Sensores: orientação relativa via sensor de rotação sem referência
  geomagnética (equivalente ao `game rotation vector` do Android — evite
  depender do magnetômetro/bússola como referência principal). Acesso via
  `sensors_plus` e, se necessário, Platform Channel nativo em Kotlin.
- Passos: pacote `pedometer`.
- Câmera: pacote `camera`, como fundo do HUD (sem processamento de imagem).

## 6. Arquitetura

Duas camadas desacopladas:

- **App (offline-first):** grafo, roteamento, SQLite, mapa, câmera/HUD e a leitura
  de sensores rodam inteiramente no dispositivo. Após a sincronização
  inicial, a navegação **não depende do backend estar no ar**.
- **Backend (fonte de dados):** FastAPI + PostgreSQL fornecem e sincronizam
  grafo, expositores e categorias. Não participa do cálculo de rota em tempo
  real nem da lógica de navegação.

## 7. Modelo do grafo

- `GraphNode`: id, nome, coordenadas locais (x, y — **unidades da planta,
  não metros e não lat/long**), tipo.
- `GraphEdge`: conecta dois nós e carrega um **peso**: custo geométrico
  relativo em unidades da planta, dado cadastrado (não calculado a partir
  das coordenadas).

### 7.1 O peso não é metro (decisão 1)

O peso de uma aresta é **custo geométrico relativo**, em unidades da
planta. Serve exclusivamente para comparar custos entre rotas.

- **Nunca converter** peso em metros.
- **Nunca exibir** peso como distância ao usuário.
- O identificador no código é `weight`/`peso` — nunca `distanceMeters` ou
  `distancia_metros`.

A planta é o desenho de um pavilhão real e portanto tem escala, mas essa
escala não está declarada nela. Afirmar metros seria inventar um número.
Calibração física é pesquisa futura e externa ao grafo: se um dia for
medida, vive na camada de apresentação, nunca no modelo espacial.

### 7.2 Barreiras são ausência de aresta

As arestas representam **exclusivamente conexões fisicamente possíveis**.
Uma área não navegável (parede, interior de estande, barreira da planta)
não gera aresta — simplesmente não existe conexão ali. Não modele "não
navegável" como aresta com flag `false`, e **não reconstrua a malha a
partir do grid completo de ruas e avenidas**: isso ressuscita ligações
inexistentes.

### 7.3 POI, POI_WC e CONTROLE são destino, não passagem

O roteador **não pode expandir através** desses nós. Eles podem ser origem
ou destino de uma rota, nunca nó intermediário. Sem essa regra, um banheiro
ligado a duas avenidas vira atalho gratuito entre elas.

Um estado `ativo`/`inativo` pode existir em uma aresta para bloquear
**temporariamente** uma conexão que fisicamente existe (ex.: corredor
interditado) — isso é diferente de "não navegável" e é opcional para o
MVP.

### 7.4 Base espacial e eixo Y (decisão 5)

A base espacial da ABCasa é a fonte dos dados do grafo:

- `assets/base_espacial/` — `nos.csv` (1.100 nós e 2.112 arestas em
  `arestas.csv` desde a campanha F5.1C.1, mantidos na F5.1C.2; 2.117 na F5.1B.1; 1.099/2.127 até a F5.1B). São os assets da base espacial declarados no `pubspec.yaml`;
  viajam no APK. Além deles, só `assets/map/` (infraestrutura visual do
  mapa, M3) está declarado: a pasta é versionada, mas a planta oficial que
  vai nela é cópia local, fora do git — declarar a pasta não torna a planta
  versionável nem publicável. `assets/reference/` continua fora do
  repositório.
- `docs/base_espacial/` — as 4 planilhas `.xlsx`, fonte de desenvolvimento
  e validação, **deliberadamente fora do APK**. Se o app precisar de outros
  dados em runtime, gerar CSV/JSON a partir delas — nunca embutir Excel.

**Base operacional = baseline pós-M2 + deltas de campanhas geométricas.**
As planilhas continuam fonte histórica/de desenvolvimento da baseline
(o `ExpoGo_Grafo.xlsx` é referência pós-M2, não espelho das campanhas).
Campanhas geométricas posteriores (`tool/geometry_campaign/`) materializam
deltas versionados nos CSVs: o manifesto de cada uma é a autoridade do seu
delta, e os CSVs operacionais — incluindo `arestas_geometria.csv`, gerado
pela campanha — são o artefato que o app consome. **Proveniência do APK:**
nenhum teste Android de campanha espacial é válido se os assets espaciais
do APK instalado não tiverem os hashes da versão em teste
(`tool/geometry_campaign/conferir_apk.py --adb`).

**Pacote da edição (ADR-F53-001; a implementar a partir da F5.3.2).** Os
CSVs passam a formar a revisão de uma edição (`abcasa-2026`, revisão 1 =
base da F5.1C.2), descrita por um `manifest.json` em `assets/base_espacial/`.
O manifesto registra:

- os 6 CSVs, com hash e tamanho;
- a planta: hash e dimensões (2918 × 3040 na ABCasa);
- a convenção espacial desta seção;
- a compatibilidade.

O fingerprint do dataset passará a cobrir o manifesto. A proveniência do
APK passará a ser conferida contra o manifesto, inclusive a planta. As
dimensões da planta e as regras locais (como os pontos de lado não
confirmado) saem do código e passam a vir do manifesto.

Os CSVs trazem **coordenadas de imagem, com +y para baixo**. O domínio do
ExpoGo usa **+y para cima**, convenção já validada fisicamente no Módulo 4
(`compassAngleToMathAngle`). A conversão acontece **apenas na fronteira de
importação**:

```
yApp = maxY - yCsv
```

`maxY` é o maior y de imagem dos nós da base importada (2795 desde a
F5.1C.2, quando a Rua 1 deixou de ficar dentro da Sala VIP; era 2820),
persistido no banco junto com a base — nunca uma constante de código.

A reflexão vertical não altera custos relativos, só a orientação do eixo.
A coordenada de imagem original deve ser **preservada**, com uma
transformação explícita e reversível (`SpatialCoordinateTransform`) nos
dois sentidos — a renderização da rota sobre a planta usa a conversão
inversa.

> **Atenção ao sinal do produto vetorial.** Em coordenada de imagem (+y
> para baixo), `cross > 0` significa **direita**. No domínio do ExpoGo (+y
> para cima), `cross > 0` significa **esquerda**. Confundir os dois troca
> esquerda por direita de forma sistemática — erro consistente, e por isso
> difícil de notar em teste isolado.

## 8. Funcionamento do A*

A heurística precisa ser **admissível em relação à unidade do peso** — que
é custo relativo de planta, não metro (§7.1). Nunca assuma escala métrica
sem confirmar a origem dos dados do grafo em uso.

Na base da ABCasa todas as arestas têm peso igual à distância L1 entre as
coordenadas dos seus extremos, o que torna a heurística de **Manhattan
admissível**. Ainda assim, **comece com Dijkstra puro (`h(n) = 0`) na
validação**: com ~1.100 nós o desempenho é irrelevante, e isso elimina a
heurística como fonte de dúvida enquanto o resto é testado. Trocar por A*
depois, verificando que as rotas não mudam.

Retorno: lista ordenada de nós do caminho + custo total (nunca rotulado
como distância em metros), ou um resultado explícito de "sem rota" — nunca
uma exceção não tratada.

## 9. Origem e destino

Seleção restrita a pontos previamente cadastrados (nunca coordenadas livres).
Se a origem tiver múltiplas frentes possíveis, o sistema deve solicitar o
lado/ponto de referência correspondente antes de calcular a rota.

## 10. Calibração inicial

Sempre explícita — nunca automática. O app pede que o usuário aponte o
aparelho para uma referência conhecida indicada na tela e confirme. A partir
disso, estabelece-se a relação entre a orientação física do aparelho e a
orientação do grafo.

## 11. Câmera + HUD

HUD direcional (seta 2D sobreposta ao vídeo da câmera) é o mecanismo do MVP.
**Não é** uma seta ancorada em AR 3D (ver seção 4). A câmera serve apenas
como fundo visual — sem processamento de imagem/visão computacional. É um
dos dois modos de acompanhamento da navegação (§11.1).

## 11.1 Dois modos de acompanhamento: Mapa e Câmera/HUD

Mapa e Câmera **não são dois mecanismos de navegação**: são duas formas de
visualizar e acompanhar a **mesma** rota e a **mesma** sessão.

```
A* → RoutePlan → CheckpointSession → estado único da navegação
                                       (NavigationSessionController)
                                        ├── Modo Mapa
                                        └── Modo Câmera/HUD
```

O estado fica centralizado no `NavigationSessionController`. Trocar de modo
**não** recalcula a rota, não cria outro `RoutePlan` nem outra
`CheckpointSession`, não reinicia a navegação, não altera origem ou destino
e não perde checkpoints confirmados. Exemplo: no checkpoint 4 no mapa →
muda para a câmera, que continua no 4 → confirma o 5 → volta ao mapa, que
mostra o 5 como último ponto confirmado.

**Modelo de localização.** O ExpoGo **não tem localização contínua
confiável**. Nenhum dos dois modos simula GPS: não há marcador se deslocando
sozinho, nem posição contínua do visitante, nem distância restante em
metros, ETA ou minutos estimados, e a UI nunca afirma conhecer a posição
física exata. A posição lógica é o **último checkpoint confirmado** (§14), e
o avanço principal é a confirmação explícita "Cheguei aqui".

**Modo Mapa (M3).** Acompanha a rota sobre a planta da feira: planta,
origem, destino, rota calculada, checkpoints, último checkpoint confirmado,
próximo checkpoint, instrução atual e progresso. Desenha o `RoutePlan`
existente — **nenhum cálculo de rota dentro do mapa** — e converte as
coordenadas com a `SpatialCoordinateTransform` (§7.4).

**Modo Câmera/HUD (M4).** Câmera, seta 2D, instrução atual, próximo
checkpoint e "Cheguei aqui", sobre o mesmo `RoutePlan`, a mesma
`CheckpointSession` e o mesmo `NavigationSessionController` do mapa.

**Fluxo conceitual:** Home → seleção de origem/destino → cálculo da rota →
`RoutePlan` → início da navegação → Mapa ⇄ Câmera → confirmações "Cheguei
aqui" → chegada. A ordem de seleção implementada (origem → destino) se
mantém; inverter para destino → origem é decisão de UX ainda em aberto.

**Interface.** Hierarquia inspirada em apps modernos de navegação, sem
copiar nenhum: mapa como elemento visual importante, interface limpa,
cards/bottom sheets, rota destacada, instruções claras e poucos elementos
simultâneos. A Home prioriza busca, explorar a feira, expositores, POIs
existentes e categorias suportadas pelos dados — nada fictício só para
preencher tela. A UI é componentizada e **desacoplada da lógica de
navegação**: mudar layout não exige mexer em A*, `RoutePlan` ou
`CheckpointSession`.

## 12. Sensores e orientação relativa

A orientação captada é sempre relativa à última calibração — nunca ao norte
geográfico. Não implemente lógica que assuma ou exiba orientação absoluta.

**Orientação do aparelho não é localização do visitante.** Game rotation
vector e giroscópio podem orientar a seta do HUD, mas nunca são fonte de
posição: o sistema continua sem saber continuamente onde o visitante está
(§11.1).

### 12.1 Premissa de utilização durante a navegação

Durante a navegação guiada, pressupõe-se que o usuário mantenha o
dispositivo à frente do corpo, em posição aproximadamente compatível com sua
direção de deslocamento. Movimentos independentes do aparelho — como girar o
celular enquanto permanece caminhando reto, ou guardá-lo no bolso — podem
afetar a interpretação da orientação. Isso é uma **limitação conhecida do
protótipo**, não um bug a ser resolvido no MVP; não implemente detecção ou
compensação desse comportamento a menos que solicitado.

## 13. Pedômetro (decisões 3 e 4)

**O pedômetro não é requisito para a progressão da rota.** Ele nunca mede
progresso e nunca faz a navegação avançar.

Passos podem entrar, no máximo, como **evidência fraca de possível
desvio** — por exemplo, muito deslocamento aparente sem nenhum checkpoint
confirmado. Nunca como medida de progresso, nunca como posição.

Motivo técnico, observado em validação de campo: o `TYPE_STEP_COUNTER` do
Android não apresenta erro sistemático constante — há atraso, entrega em
lote e sensibilidade à postura de uso do aparelho, e a contagem varia muito
entre fabricantes. Nenhuma normalização proporcional corrige isso.

Não implemente calibração individual de comprimento de passada (fora do
MVP, §4). E **não tente converter peso de aresta em metros** para comparar
com passos: isso reintroduziria exatamente a dependência que motivou a
mudança de arquitetura (§7.1).

## 14. Checkpoints confirmados pelo usuário (decisão 2)

**A navegação usa checkpoints confirmados pelo usuário como posição
lógica.** O checkpoint confirmado — não uma estimativa de deslocamento — é
o que define onde o sistema considera que o visitante está.

Checkpoints (cruzamentos, mudanças de direção, portas) existem no grafo e
correspondem às transições entre instruções. A confirmação do usuário é o
mecanismo normal de avanço, não uma exceção nem um fallback.

**Progresso na UI: por etapa** — "Etapa 2 de 4" — nunca por porcentagem de
deslocamento percorrido. É o que se sabe objetivamente.

## 15. Sensores como evidência auxiliar (decisão 4)

Sensores são **evidência auxiliar de possível desvio**, não medida de
progresso. Servem para orientar (para onde apontar a seta) e para alertar
(parece que você virou onde não devia), nunca para decidir sozinhos que um
checkpoint foi atingido.

Qualquer lógica aqui é **heurística por regras — não implemente filtro de
Kalman, filtro de partículas ou qualquer filtro probabilístico** (§4).

Níveis de alerta ao usuário:

- **Normal:** orientação seguindo a instrução atual.
- **Possível desvio:** sinaliza e sugere conferir a posição.
- **Perdido:** interrompe a orientação e solicita atualização manual da
  localização.

## 16. Quando perguntar ao usuário

A confirmação de checkpoint é o mecanismo normal (§14) — pergunta simples
tipo sim/não (ex.: "Chegou ao cruzamento com a Avenida B?").

Além disso, pergunte quando os sensores indicarem possível desvio (§15) ou
quando a origem tiver múltiplas frentes possíveis (§9).

## 17. Quando recalibrar

Quando o usuário atualiza manualmente sua posição a qualquer momento
durante a navegação, ou em estado de "perdido". Além disso:

- **Checkpoints confirmados pelo usuário, ou por uma referência absoluta
  conhecida**, redefinem a posição de referência (recalibração real).
- **Evidência de sensor, isoladamente, nunca é fonte de recalibração
  absoluta.** Se a heurística errou ao sinalizar, tratar esse mesmo
  resultado como correção de posição consolidaria o erro em vez de
  corrigi-lo.

## 18. SQLite / offline

Cópia local de grafo, expositores, categorias e pontos. A navegação já
iniciada deve continuar funcionando integralmente offline após a
sincronização inicial — nunca deve depender de conexão ativa.

São dois arquivos SQLite, com regras opostas:

- **`expogo.db`:** derivado do pacote e recriado sem cerimônia (decisão D4
  de `AppDatabase`).
- **`expogo_usuario.db`:** dados do visitante (favoritos, visitas, gastos,
  orçamento, preferências). **Nunca é recriado.**

Pelo ADR-F53-001, o banco do visitante ganha versão de esquema e passa a
separar os dados por edição. A migração é não destrutiva: cópia de
segurança consistente e verificada, uma única transação, rollback em
qualquer falha.
Aplicar uma revisão do pacote nunca altera o banco do visitante.

## 19. FastAPI / PostgreSQL / sincronização

Backend fornece um pacote único de sincronização (grafo + expositores +
categorias), sob demanda. Não implemente sincronização em tempo real nem
websockets — não é necessário para este projeto.

O formato desse pacote e a regra de ativação estão fechados no
ADR-F53-001:

- manifesto com hashes, tamanhos, versão inteira crescente e
  compatibilidade;
- uma revisão só é válida com banco espacial, manifesto e planta
  mutuamente compatíveis; a ativação acontece só na inicialização segura,
  sem rota ativa e depois da validação integral;
- a revisão anterior só serve de fallback se todos os componentes dela
  estiverem disponíveis (os arquivos de um APK substituído não estão); sem
  revisão completa válida, o boot termina em erro controlado, sem
  navegação.

A F5.3 prepara isso só com pacotes locais. Origem autenticada, API,
PostgreSQL, painel administrativo e sincronização efetiva são da **F5.4**.

## 20–21. Requisitos funcionais e não funcionais V2

Requisitos completos (RF01–RF49, RN01–RN21, RNF01–RNF14) estão documentados
em `docs/requisitos_v2.md` (adicione o documento de requisitos ao repositório
antes de iniciar a implementação). Consulte esse arquivo para o detalhamento
completo de cada requisito ao implementar a funcionalidade correspondente.

## 22. Estrutura sugerida de pastas

```
lib/
  core/        # utilitários, constantes, configuração
  domain/      # modelos puros (GraphNode, GraphEdge, rota) e lógica de
               # negócio (roteamento, instruções) — sem dependência de
               # widgets Flutter, testável em isolamento
  data/        # SQLite, cliente HTTP do backend, repositórios
  features/    # telas e widgets, organizados por funcionalidade
backend/
  app/         # FastAPI
  ...
```

## 23. Ordem obrigatória de implementação

1. Projeto Flutter + grafo + A* local (tela mínima: origem, destino, rota exibida)
2. SQLite local (persistir grafo, expositores, categorias)
3. Câmera + HUD direcional
4. Sensores (orientação relativa) + pedômetro
5. ~~Checkpoints automáticos + heurística de confiança~~ — **suspenso**, ver §23.1
6. FastAPI + PostgreSQL
7. Sincronização app ↔ backend

**Não pule etapas. Não implemente a etapa N+1 antes da etapa N estar
funcional e testável.**

### 23.1 Módulo 5 é experimental e está fora do fluxo (decisão 6)

O Módulo 5 implementado (`lib/domain/confidence/`) é a implementação
experimental da **estratégia anterior**, baseada em progresso estimado por
passos. Com as decisões 1 a 4, essa base deixou de valer.

- **Não integrar** o Módulo 5 atual ao novo roteamento até ser redesenhado.
- Não tentar salvá-lo via calibração peso→metros (§13).
- Não apagar: o código e os testes ficam como registro do experimento, úteis
  para o capítulo de resultados da monografia.
- **O que se aproveita quando for redesenhado:** orientação, detecção de
  mudança relevante de direção, debounce de diálogos e níveis de alerta.

O trabalho sobre a base espacial da ABCasa segue as fases do prompt
`docs/prompts/ExpoGo_Prompt_Fases_ClaudeCode_V3.md` (Fase 0 a 5), que
substitui a etapa 5 acima no fluxo principal.

### 23.2 Roteiro vigente do MVP (M2–M7)

Numeração própria, **distinta dos "Módulos" da lista acima** (o
"Módulo 4" de §7.4 e o "Módulo 5" de §23.1 são os da lista original).

- **M2 — Base espacial / grafo:** campanha padrão concluída, 240 casos
  padrão tratados. Quatro casos excepcionais permanecem **retidos** para
  análise separada: PA0029, PA0309, PA0391, PA0790.
- **M3 — Mapa visual interativo / navegação pelo mapa:** planta, zoom/pan,
  overlays, origem/destino, rota, checkpoints, progresso por confirmação,
  navegação pelo mapa.
- **M4 — Câmera / HUD:** câmera, seta 2D, instrução, próximo checkpoint,
  "Cheguei aqui", integrados à mesma sessão do mapa.
- **M5 — Orientação / sensores:** calibração, game rotation vector,
  giroscópio, orientação auxiliar do HUD (§12, §15).
- **M6 — Pedômetro / confiança:** experimental, evidência auxiliar (§13);
  nunca substitui a confirmação do usuário.
- **M7 — Polimento e validação do MVP.**

Backend e sincronização (etapas 6 e 7 acima) seguem descritos em §6 e §19,
mas não são requisito da demonstração local nem da navegação.

## 24. Critério de conclusão de cada etapa

Cada etapa só é considerada concluída quando: (a) testes automatizados
relevantes passam, (b) a funcionalidade é demonstrável rodando o app, (c) não
introduziu dependência de uma etapa futura ainda não implementada.

## 25. Regra de trabalho incremental (aplica-se a toda sessão)

Não implemente o sistema inteiro de uma vez. Trabalhe incrementalmente.
Antes de iniciar uma nova etapa, garanta que a etapa anterior esteja
funcional e testável. Não adicione funcionalidades não solicitadas. Não
altere a arquitetura definida neste arquivo sem justificar tecnicamente e
sem que isso seja pedido explicitamente. Ao final de cada tarefa, resuma o
que foi feito e pare — não avance para a próxima etapa sem confirmação.

## 26. Log de desenvolvimento (obrigatório, toda fase)

Este projeto é um TCC — o desenvolvimento precisa ficar documentado para uso
posterior na monografia (capítulos de desenvolvimento e de testes/validação).

Ao final de **cada fase ou tarefa relevante** (não apenas nas fases
"grandes" do roadmap, mas também correções significativas), acrescente uma
entrada em `docs/log_desenvolvimento.md` — **crie o arquivo se ainda não
existir; nunca sobrescreva ou apague entradas anteriores, apenas acrescente
no final.** Use este template para cada entrada:

```markdown
## [Fase/Tarefa] — Título curto — AAAA-MM-DD

### O que foi implementado
(resumo objetivo do que foi criado/alterado — arquivos, classes, funções principais)

### Decisões técnicas e por quê
(qualquer escolha que tenha mais de uma opção razoável: por que essa e não
outra; trade-offs considerados; qualquer desvio ou ajuste em relação ao
CLAUDE.md ou requisitos_v2.md, com justificativa)

### Como testar
(comandos exatos para reproduzir os testes, ex.: `flutter test test/...`)

### Resultados dos testes
(o que passou, o que falhou, valores relevantes obtidos — não apenas "passou")

### Problemas encontrados e como foram resolvidos
(erros, comportamento inesperado, e a solução aplicada — isso é
particularmente útil para o capítulo de resultados/dificuldades da
monografia)

### Pendências / próximos passos
(o que ficou propositalmente fora desta fase e deve ser tratado depois)
```

Escreva essas entradas em português, com linguagem clara — o autor do
projeto vai reaproveitar isso quase diretamente na monografia, então
priorize precisão e clareza sobre formalidade excessiva. Sempre que reportar
o resumo de uma fase para o usuário no chat, garanta que a entrada
correspondente já foi escrita em `docs/log_desenvolvimento.md` antes de
encerrar a tarefa.
