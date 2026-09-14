# Prompt Mestre — Módulo 5: Checkpoints automáticos + heurística de confiança

> Pré-requisito: Módulo 4 concluído, testado e commitado (incluindo a
> reconciliação de convenção de ângulo via `compassAngleToMathAngle`). Cole
> este prompt como nova mensagem no Claude Code, na mesma pasta do projeto.

---

## CONTEXTO

Módulos 1–4 concluídos: grafo + A* local, SQLite, câmera + HUD (avanço
manual), orientação relativa + pedômetro (painel de diagnóstico, ainda não
conectado à navegação). Agora você vai implementar **o núcleo mais
importante do projeto**: a heurística que decide, combinando as evidências
dos sensores, se o usuário atingiu o próximo checkpoint da rota — e o que
fazer em cada nível de confiança. Consulte `CLAUDE.md` (seções 14, 15, 16,
17) e `docs/requisitos_v2.md` (RF16 a RF18, RF40–RF42, RN14, RN18) antes de
começar; este prompt detalha apenas o escopo desta etapa.

**Regra inegociável, repetida aqui porque é a mais importante do módulo:**
a decisão de confiança é uma **heurística por regras**. Não implemente
filtro de Kalman, filtro de partículas ou qualquer abordagem probabilística.

**Use sempre `compassAngleToMathAngle` (Módulo 4) antes de comparar
qualquer leitura do sensor de orientação com o ângulo esperado calculado
pelo `NavigationInstructionDeriver` (Módulo 3). Nunca compare os valores
brutos do sensor diretamente com os ângulos de rota — essa reconciliação já
existe e resolve a inversão de convenção entre os dois domínios. A
heurística deste módulo deve trabalhar exclusivamente com a convenção
matemática já reconciliada — não duplique dentro da heurística a
responsabilidade da função de conversão em si.**

**Duas distinções conceituais que precisam ficar claras na implementação
(detalhadas nos itens 4 e 5 abaixo), porque é fácil confundir as duas sem
perceber:**
- *Calibração absoluta* (`OrientationCalibration`, Módulo 4) — a referência
  única estabelecida no início da navegação (RF11). Só muda por
  confirmação manual/recalibração explícita (RN18). Avanço automático por
  confiança alta **nunca** deve alterar essa referência.
- *Baseline do trecho atual* — um conceito novo deste módulo: a distância e
  a variação angular acumuladas *desde o último checkpoint confirmado*
  (automático ou manual), usadas para avaliar apenas o trecho corrente.
  Isso precisa ser reiniciado a cada avanço de checkpoint (pra não carregar
  evidência do trecho anterior para o próximo), **sem** que isso signifique
  alterar a calibração absoluta.

## Escopo deste módulo

1. Crie uma camada de domínio (`lib/domain/confidence/` ou equivalente,
   Dart puro, sem widgets) que recebe como entrada:
   - A distância estimada percorrida **desde o último checkpoint
     confirmado** — não desde a calibração absoluta (ver distinção acima).
     Isso é a "baseline do trecho atual": cada vez que um checkpoint é
     confirmado (automático ou manual), reinicie essa contagem para o
     próximo trecho, usando `StepSession` do Módulo 4 como fonte de dados
     brutos, mas mantendo esse recorte por trecho na camada deste módulo
     (não altere `StepSession` para "esquecer" a contagem total da sessão —
     apenas calcule a diferença relevante para o trecho atual aqui).
   - A variação angular observada **desde o último checkpoint confirmado**
     (mesmo princípio de baseline por trecho, aplicado sobre
     `OrientationCalibration` já convertida por `compassAngleToMathAngle`).
     Isso é evidência local do trecho, e é diferente da referência absoluta
     de calibração inicial — avaliar um trecho não deve, em nenhuma
     hipótese, alterar essa referência absoluta.
   - O trecho esperado da rota até o próximo checkpoint: distância esperada
     e tipo de curva esperado (`straight`/`turnLeft`/`turnRight`, do
     `NavigationInstructionDeriver` do Módulo 3).
   E produz um dos três níveis de confiança: `alta`, `intermediaria`,
   `baixa` (ver `CLAUDE.md`, seção 15, para a definição de cada uma).
2. **Classifique a evidência angular observada de forma explícita e
   testada**, com sua própria função de domínio (ex.:
   `classifyAngularEvidence(anguloMatematico) → straight | turnLeft |
   turnRight`), usando limiares nomeados e configuráveis (a mesma ideia de
   limiar do `NavigationInstructionDeriver`, mas como função própria deste
   módulo, não reaproveitando cegamente a constante do Módulo 3 sem
   avaliar se o mesmo valor faz sentido aqui). Não espalhe números mágicos
   pelo código da heurística — a heurística deve consumir o resultado
   dessa classificação, nunca comparar ângulos brutos diretamente.
3. Regras sugeridas de confiança (ajuste os limiares conforme fizer
   sentido, mas todos devem ser **constantes nomeadas e configuráveis**,
   nunca números mágicos — RNF13):
   - **Alta**: distância percorrida dentro de uma faixa de tolerância ao
     redor da distância esperada **E** a curva observada é compatível com o
     tipo esperado (mesmo critério de compatibilidade do RF17/Módulo 3).
   - **Intermediária**: distância percorrida perto da faixa esperada, mas a
     curva observada não é claramente compatível nem claramente
     incompatível (evidência insuficiente).
   - **Baixa**: distância muito além do esperado sem checkpoint detectado,
     ou uma curva significativa detectada muito antes da distância esperada
     (RF17.1 — possível direção incorreta).
4. Comportamento por nível de confiança (RF16.1–RF16.3):
   - **Alta**: avança automaticamente para a próxima instrução do
     `NavigationInstructionDeriver`. **Isso atualiza o estado da navegação,
     mas não redefine a posição de referência da calibração** (RF16.4/RN18
     — não trate isso como recalibração).
   - **Intermediária**: expõe um estado que a UI deve traduzir em uma
     pergunta simples de confirmação (sim/ainda não) — ver item 6.
   - **Baixa**: expõe um estado que a UI deve traduzir em um alerta pedindo
     atualização manual da localização (RF18/RF40) — reaproveite o
     mecanismo de atualização manual já existente (RF19, ainda que a tela
     de seleção manual completa possa ser simples nesta etapa).
5. **Somente** confirmação manual do usuário, ou uma referência absoluta
   conhecida (ex.: recalibração explícita), pode redefinir a *calibração
   absoluta* (`OrientationCalibration`) — RN18. Avanço automático por
   confiança alta **nunca** deve resetar `OrientationCalibration` como se
   fosse uma nova calibração absoluta. O que **pode** e **deve** ser
   reiniciado a cada avanço de checkpoint (automático ou manual) é a
   *baseline do trecho atual* (item 1) — a contagem de distância/ângulo
   usada para avaliar o próximo trecho, para não carregar indevidamente a
   evidência acumulada do trecho anterior. Essas são duas coisas
   diferentes: resetar a baseline do trecho é rotina e esperado a cada
   checkpoint; resetar a calibração absoluta é uma ação rara e deliberada.
   **Se tiver qualquer dúvida sobre essa distinção ao implementar, pare e
   me pergunte antes de decidir — não misture as duas.**
6. **Evite diálogos ou alertas repetidos para o mesmo checkpoint.** Uma vez
   que uma confirmação de confiança intermediária esteja pendente (aguardando
   resposta do usuário) ou um alerta de confiança baixa já esteja visível,
   não dispare novamente o mesmo diálogo/alerta a cada nova leitura de
   sensor enquanto não houver mudança relevante de estado (ex.: o usuário
   respondeu, ou a situação evoluiu para outro nível de confiança). Trate
   isso explicitamente no estado da tela de navegação (item 7), não deixe
   que o problema apareça só na prática ao testar no dispositivo.
7. Atualize a tela de navegação (Módulo 3) para consumir essa heurística
   continuamente durante a navegação (ao invés do botão "Próximo" manual
   isolado, que pode continuar existindo como fallback manual sempre
   disponível — RF19):
   - Confiança alta → instrução avança sozinha, com uma pequena indicação
     visual de que avançou automaticamente.
   - Confiança intermediária → mostra um diálogo/banner simples: "Chegou a
     [nome do checkpoint]? [Sim] [Ainda não]" — sem repetição indevida
     (item 6).
   - Confiança baixa → mostra um alerta claro e oferece a opção de
     atualizar a localização manualmente (reexecutar a seleção de origem,
     reaproveitando a tela existente) — sem repetição indevida (item 6).
8. Instrução antecipada (RF41): quando a distância percorrida se aproximar
   da distância esperada até o próximo checkpoint (mas ainda não a
   atingiu), atualize o texto do HUD para uma variante "prepare-se para..."
   antes da instrução definitiva.

## O que NÃO fazer neste módulo

- Não implemente filtro de Kalman, filtro de partículas ou qualquer
  abordagem probabilística — heurística por regras, sempre.
- Não implemente FastAPI, backend ou sincronização — isso é Módulo 6/7.
- Não implemente seta ancorada em AR 3D.
- Não compare ângulos de sensor e de rota sem passar por
  `compassAngleToMathAngle`.
- Não trate avanço automático (confiança alta) como recalibração absoluta
  de posição.
- Não remova o mecanismo de atualização manual de localização — ele
  continua sendo a rede de segurança final em qualquer nível de confiança.

## Sobre testes neste módulo

Este é o módulo com mais lógica de decisão do projeto — capriche na
cobertura de teste da heurística (Dart puro, sem necessidade de hardware):

- Cenário de confiança alta: distância e curva compatíveis com o esperado.
- Cenário de confiança intermediária: distância compatível, curva ambígua.
- Cenário de confiança baixa por excesso de distância sem detecção de
  checkpoint.
- Cenário de confiança baixa por curva significativa detectada cedo demais
  (RF17.1).
- `classifyAngularEvidence`: teste separado cobrindo reto, curva à esquerda
  e curva à direita, com os limiares nomeados do item 2.
- **Baseline por trecho**: confirme que, após um avanço de checkpoint
  (automático ou manual), a evidência de distância/ângulo do trecho
  anterior não "vaza" para a avaliação do próximo trecho (ex.: simule dois
  trechos consecutivos e confirme que o segundo é avaliado só com a
  evidência acumulada depois do avanço).
- Confirme, por teste, que uma sequência de confiança alta nunca aciona
  nenhuma função de "recalibração absoluta" (`OrientationCalibration`) — só
  confirmação manual aciona essa função.
- **Debounce de diálogo/alerta**: confirme que, estando uma confirmação de
  confiança intermediária pendente, novas leituras de sensor no mesmo
  estado não geram uma segunda solicitação de confirmação até a primeira
  ser respondida (mesmo princípio para o alerta de confiança baixa).
- Pelo menos um teste usando os valores reais de conversão de ângulo
  observados na validação do Módulo 4 (+92°/-97° convertidos), para garantir
  que a heurística consome o ângulo já na convenção correta — sem duplicar
  a lógica de `compassAngleToMathAngle` dentro da heurística, apenas
  consumindo seu resultado.

Validação manual no dispositivo físico continua necessária para o
comportamento end-to-end (andar de verdade pelos checkpoints do grafo de
exemplo) — descreva o que foi observado no log, já que o comportamento fim a
fim com sensores reais não é 100% replicável em teste automatizado.

## Critério de aceite

- `flutter test` passa, incluindo todos os cenários de confiança listados
  acima.
- `flutter run` no dispositivo físico: seguindo o grafo de exemplo,
  andar/girar de forma compatível com a rota faz a navegação avançar
  automaticamente; um desvio proposital aciona confirmação ou alerta,
  conforme o nível de confiança correspondente.
- Uma entrada foi acrescentada em `docs/log_desenvolvimento.md`, incluindo o
  resultado da validação física end-to-end.
- Ao final, resuma o que foi criado e pare — não avance para o Módulo 6
  (backend) sem confirmação.
