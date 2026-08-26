# CLAUDE.md — ExpoGo: Sistema de Navegação Indoor com Orientação Visual Guiada

> Este arquivo é lido automaticamente pelo Claude Code no início de toda
> sessão neste projeto. Ele é o contrato do projeto — se um prompt específico
> contradisser algo aqui, este arquivo prevalece. Não altere a arquitetura
> descrita abaixo sem justificar tecnicamente por quê, e sem que isso seja
> pedido explicitamente.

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
via câmera — sem depender de GPS, QR Codes ou beacons instalados no evento.

## 3. Escopo do MVP

Grafo + roteamento local, seleção de origem/destino, calibração inicial
explícita, câmera + HUD direcional, orientação relativa por sensores,
pedômetro como evidência, checkpoints com avanço automático por confiança,
SQLite local, sincronização com backend (FastAPI + PostgreSQL).

## 4. Explicitamente FORA do MVP

- Seta de AR ancorada espacialmente em 3D (ARCore/ARKit) — só entra depois do
  núcleo funcionar, se houver tempo.
- GPS como mecanismo de localização.
- QR Codes ou beacons instalados no evento.
- Categorias avançadas, favoritos, histórico, avaliação, assistente com IA,
  navegação por voz, mapa 2D complementar.
- Filtros probabilísticos (Kalman ou similar) — a decisão de checkpoint é por
  regras/heurística, deliberadamente mais simples.
- Calibração individual de comprimento de passada por usuário.
- Firebase — o modelo de dados é relacional (PostgreSQL já decidido).

**Não implemente nada da lista acima antes que o núcleo do MVP esteja
completo e validado, mesmo que pareça simples de adiantar.**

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

- **App (offline-first):** grafo, A*, SQLite, câmera/HUD, sensores e a
  heurística de confiança rodam inteiramente no dispositivo. Após a
  sincronização inicial, a navegação **não depende do backend estar no ar**.
- **Backend (fonte de dados):** FastAPI + PostgreSQL fornecem e sincronizam
  grafo, expositores e categorias. Não participa do cálculo de rota em tempo
  real nem da lógica de navegação.

## 7. Modelo do grafo

- `GraphNode`: id, nome, coordenadas locais (x, y em metros — não é
  lat/long), tipo (cruzamento, porta, ponto de interesse, acesso a
  expositor).
- `GraphEdge`: conecta dois nós, distância aproximada em metros (dado
  cadastrado/medido manualmente, não calculado a partir das coordenadas).
- As arestas representam **exclusivamente conexões fisicamente possíveis**.
  Uma área não navegável (parede, interior de estande) não gera aresta no
  grafo — simplesmente não existe conexão ali. Não modele "não navegável"
  como uma aresta com flag `false`.
- Um estado `ativo`/`inativo` pode existir em uma aresta para bloquear
  **temporariamente** uma conexão que fisicamente existe (ex.: corredor
  interditado) — isso é diferente de "não navegável" e é opcional para o
  MVP.

## 8. Funcionamento do A*

Heurística: distância euclidiana entre coordenadas, **somente quando as
coordenadas locais estiverem calibradas em escala métrica consistente** com
as distâncias cadastradas nas arestas (é o caso do grafo da UNIP, medido
manualmente). Quando essa condição não puder ser garantida (ex.: grafo da
ABCasa com distâncias aproximadas, sem escala oficial), utilize `h(n) = 0`
— o algoritmo se comporta como Dijkstra e o roteamento continua correto,
apenas sem o ganho de performance da heurística. Nunca assuma escala métrica
sem confirmar a origem dos dados do grafo em uso.
Retorno: lista ordenada de nós do caminho + distância total, ou um resultado
explícito de "sem rota" — nunca uma exceção não tratada.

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
como fundo visual — sem processamento de imagem/visão computacional.

## 12. Sensores e orientação relativa

A orientação captada é sempre relativa à última calibração — nunca ao norte
geográfico. Não implemente lógica que assuma ou exiba orientação absoluta.

### 12.1 Premissa de utilização durante a navegação

Durante a navegação guiada, pressupõe-se que o usuário mantenha o
dispositivo à frente do corpo, em posição aproximadamente compatível com sua
direção de deslocamento. Movimentos independentes do aparelho — como girar o
celular enquanto permanece caminhando reto, ou guardá-lo no bolso — podem
afetar a interpretação da orientação. Isso é uma **limitação conhecida do
protótipo**, não um bug a ser resolvido no MVP; não implemente detecção ou
compensação desse comportamento a menos que solicitado.

## 13. Pedômetro

Estimativa aproximada de deslocamento, tratada como uma evidência entre
outras — nunca como posição exata. Não implemente calibração individual de
comprimento de passada no MVP (valor padrão aproximado é suficiente).

## 14. Checkpoints automáticos

Checkpoints (cruzamentos, mudanças de direção, portas) existem
internamente no grafo, mas a navegação normal **não deve exigir confirmação
manual em todo checkpoint**. O avanço é determinado pelo nível de confiança
(ver seção 15).

## 15. Modelo heurístico de confiança

Combine: distância estimada percorrida, rotação observada, e o trecho
esperado da rota (distância + ângulo de curva esperados). **Isso é uma
heurística por regras — não implemente filtro de Kalman, filtro de
partículas ou qualquer filtro probabilístico.** Três níveis de saída:

- **Alta:** avança automaticamente para a próxima instrução.
- **Intermediária:** solicita confirmação simples ao usuário.
- **Baixa:** interrompe a orientação automática e solicita atualização
  manual da localização.

## 16. Quando perguntar ao usuário

Apenas em confiança intermediária (checkpoint provável, mas evidência
insuficiente) — pergunta simples tipo sim/não (ex.: "Chegou ao cruzamento
com a Avenida B?").

## 17. Quando recalibrar

Em confiança baixa, ou quando o usuário atualiza manualmente sua posição a
qualquer momento durante a navegação. Além disso:

- **Checkpoints confirmados manualmente, ou por uma referência absoluta
  conhecida**, podem redefinir a posição de referência (recalibração real).
- **Checkpoints detectados automaticamente** (confiança alta) podem
  atualizar o estado da navegação (avançar para a próxima instrução), mas
  **não devem ser tratados como correção absoluta de posição**. Se a
  heurística errou ao decidir avançar automaticamente, tratar esse mesmo
  resultado como fonte de recalibração consolidaria o erro em vez de
  corrigi-lo.

## 18. SQLite / offline

Cópia local de grafo, expositores, categorias e pontos. A navegação já
iniciada deve continuar funcionando integralmente offline após a
sincronização inicial — nunca deve depender de conexão ativa.

## 19. FastAPI / PostgreSQL / sincronização

Backend fornece um pacote único de sincronização (grafo + expositores +
categorias), sob demanda. Não implemente sincronização em tempo real nem
websockets — não é necessário para este projeto.

## 20–21. Requisitos funcionais e não funcionais V2

Requisitos completos (RF01–RF44, RN01–RN16, RNF01–RNF13) estão documentados
em `docs/requisitos_v2.md` (adicione o documento de requisitos ao repositório
antes de iniciar a implementação). Consulte esse arquivo para o detalhamento
completo de cada requisito ao implementar a funcionalidade correspondente.

## 22. Estrutura sugerida de pastas

```
lib/
  core/        # utilitários, constantes, configuração
  domain/      # modelos puros (GraphNode, GraphEdge, rota) e lógica de
               # negócio (A*, heurística de confiança) — sem dependência de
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
5. Checkpoints automáticos + heurística de confiança
6. FastAPI + PostgreSQL
7. Sincronização app ↔ backend

**Não pule etapas. Não implemente a etapa N+1 antes da etapa N estar
funcional e testável.**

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
