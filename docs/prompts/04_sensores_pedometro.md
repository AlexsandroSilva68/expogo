# Prompt Mestre — Módulo 4: Sensores (orientação relativa) + pedômetro

> Pré-requisito: Módulo 3 concluído, testado e commitado. Cole este prompt
> como nova mensagem no Claude Code, na mesma pasta do projeto.

---

## CONTEXTO

Módulos 1–3 concluídos: grafo + A* local, SQLite, câmera + HUD com avanço
manual de instrução. Agora você vai implementar **apenas o Módulo 4**:
leitura de orientação relativa do dispositivo, calibração inicial explícita,
e contagem de passos (pedômetro) como evidência de deslocamento.

**Importante — o que este módulo NÃO inclui ainda:** não há avanço
automático de instrução por confiança (isso é Módulo 5) — o botão "Próximo"
do Módulo 3 continua sendo o mecanismo de avanço. Este módulo só constrói a
"tubulação" de sensores que o Módulo 5 vai consumir depois. Consulte
`CLAUDE.md` (seções 5, 12, 12.1, 13, RN13/RN15/RN19 em
`docs/requisitos_v2.md`) antes de começar.

## Escopo deste módulo

1. Adicionar a dependência `sensors_plus`. **Verifique se ela expõe um
   sensor equivalente ao "rotation vector" sem referência geomagnética do
   Android** (idealmente `TYPE_GAME_ROTATION_VECTOR` ou equivalente). Se o
   pacote não expuser isso diretamente, implemente um Platform Channel
   nativo em Kotlin que leia esse sensor específico do Android e exponha os
   valores para o lado Dart via `EventChannel`. Documente no
   `docs/log_desenvolvimento.md` qual caminho foi necessário e por quê.
   **Não use o magnetômetro/bússola como referência principal de
   orientação** (ver `CLAUDE.md`, seção 5 e RN13).
   **Cuidado especial na conversão do rotation vector (quaternion) para um
   ângulo de rotação horizontal utilizável:** não escolha arbitrariamente um
   componente de ângulo de Euler (x, y, z, pitch, roll ou yaw) sem justificar
   que ele de fato representa a rotação horizontal desejada. Documente
   claramente o sistema de eixos do Android e a transformação utilizada,
   considerando a premissa de uso do ExpoGo (RN19/seção 12.1 do
   `CLAUDE.md`): o aparelho é segurado em posição compatível com a
   navegação/câmera (tipicamente vertical, na frente do corpo), não deitado
   sobre uma mesa. Um sensor pode parecer funcionar girando o telefone
   deitado e se comportar de forma completamente diferente nessa postura
   real. **Se houver ambiguidade relevante nessa transformação, pare e me
   informe antes de decidir.**
2. A orientação lida é sempre **relativa** — nunca trate nem exiba como
   orientação absoluta/geográfica (RN13). Implemente uma camada de domínio
   (`lib/domain/sensors/` ou equivalente) que:
   - Recebe o fluxo bruto de leituras de orientação (injetado por
     dependência, não acoplado diretamente ao plugin — isso facilita testar
     essa lógica sem hardware real).
   - Implementa **calibração explícita**: ao receber um evento de
     "calibrar agora", grava a leitura atual como referência zero. Toda
     leitura seguinte é reportada como a diferença angular em relação a essa
     referência (cuidado com o "wrap-around" em 0°/360° — normalize
     corretamente).
   - Nunca calibra automaticamente — a calibração só acontece quando
     explicitamente solicitada (RF11).
3. Adicionar a dependência `pedometer`. Implemente uma camada de domínio
   equivalente para passos:
   - Recebe o fluxo bruto de contagem de passos (também injetado por
     dependência, testável sem hardware).
   - **A contagem bruta do pedômetro é tipicamente acumulada pelo sistema
     desde um evento do Android (não começa em zero quando o ExpoGo é
     aberto).** Ao iniciar/calibrar uma sessão de navegação, registre a
     contagem bruta atual como baseline, e calcule os passos da sessão como
     `contagem_atual − baseline`. Não tente zerar o sensor do sistema.
     Trate também a possibilidade de reinício/reset inesperado do contador
     (ex.: o valor bruto cair abaixo do baseline) sem produzir distância
     negativa — nesse caso, trate como uma nova baseline em vez de
     propagar um valor inválido.
   - Converte os passos da sessão em distância aproximada usando uma
     constante nomeada e configurável (ex.: `metersPerStep`, valor padrão
     ~0.7m) — **não implemente calibração individual de comprimento de
     passada por usuário** (fora do MVP, ver `CLAUDE.md` seção 13).
   - Trate isso sempre como uma **estimativa aproximada**, nunca como
     posição exata (RN15) — não crie nenhuma API que sugira precisão maior
     do que isso.
   - **Verifique e configure as permissões Android necessárias** para
     contagem de passos (conforme a versão do Android alvo). Se o sensor de
     passos não estiver disponível no dispositivo, ou a permissão for
     negada, trate esse cenário explicitamente — exiba um estado claro de
     "indisponível" na tela de diagnóstico (item 5), sem lançar exceção não
     tratada e sem travar o app.
4. Implemente a **tela/fluxo de calibração inicial explícita** (RF11): antes
   de iniciar a navegação (tela do Módulo 3), o usuário deve apontar o
   aparelho para uma **direção de referência conhecida do ambiente/grafo**,
   apresentada pela interface (pode ser um texto simples indicando o nome do
   ponto de referência, ex.: "Aponte o celular na direção da Porta
   Principal" — não precisa de elemento visual sofisticado neste módulo), e
   confirmar com um botão "Calibrar". A leitura física do sensor naquele
   momento passa a ser a referência que corresponde àquela orientação
   conhecida do grafo — **não trate "qualquer direção que o usuário estiver
   olhando" como o zero arbitrário**; a calibração precisa estabelecer a
   relação entre a orientação física do aparelho e uma direção conhecida do
   ambiente, mesmo que a correção automática de checkpoints só venha no
   Módulo 5.
5. Adicione uma **tela ou painel de diagnóstico simples** (pode ser uma
   tela extra de debug, ou uma sobreposição discreta na tela de navegação)
   mostrando, em tempo real: o ângulo relativo atual desde a última
   calibração, e a distância estimada percorrida (passos × metersPerStep)
   desde a calibração. O objetivo é permitir validar visualmente, no
   dispositivo físico, que os sensores estão respondendo corretamente —
   isso não substitui nem antecipa a heurística de confiança do Módulo 5.

## O que NÃO fazer neste módulo

- Não implemente avanço automático de instrução, checkpoints ou qualquer
  nível de confiança — isso é Módulo 5 inteiro.
- Não use o magnetômetro/bússola como referência principal de orientação.
- Não implemente calibração automática ou implícita — só a explícita do
  item 4.
- Não implemente calibração individual de comprimento de passada por
  usuário.
- Não altere a lógica de instruções do Módulo 3
  (`NavigationInstructionDeriver`) nem o algoritmo A*.
- Não tente compensar ou detectar o usuário segurando o celular de forma
  diferente da premissa de uso (RN19/seção 12.1 do `CLAUDE.md`) — isso é
  limitação conhecida do protótipo, não algo a resolver aqui.

## Sobre testes neste módulo

- A lógica de calibração (item 2) deve ser testada com testes unitários
  puros, usando um fluxo de leituras **simulado/injetado** (fake), cobrindo
  pelo menos: calibração seguida de leitura igual (deve dar 0°), leitura com
  diferença simples, e a normalização de ângulo nos **dois sentidos** do
  cruzamento 0°/360° — por exemplo, calibração em 350° com leitura em 10°
  deve dar aproximadamente `+20°`, e calibração em 10° com leitura em 350°
  deve dar aproximadamente `-20°` (nunca algo como `-340°` ou `+340°`).
- A conversão de passos em distância (item 3) deve ser testada com valores
  conhecidos de contagem de passos, incluindo: cálculo correto da baseline
  no início da sessão (contagem bruta inicial → 0 passos da sessão),
  incremento correto após a baseline, e o caso de reset do contador (valor
  bruto cai abaixo da baseline) sem produzir distância negativa.
- A leitura real de hardware (sensores/pedômetro do dispositivo) não é
  testável de forma automatizada confiável — valide manualmente no
  dispositivo físico e descreva no log o que foi observado (ex.: girar o
  aparelho 90° e conferir se o painel de diagnóstico mostra algo próximo
  disso; andar um número conhecido de passos e conferir a distância
  estimada).

## Critério de aceite

- `flutter test` passa, incluindo os novos testes de calibração e conversão
  de passos.
- `flutter run` no dispositivo físico permite calibrar, depois gira o
  aparelho e vê o ângulo relativo mudar corretamente no painel de
  diagnóstico; andar alguns passos reais mostra a distância estimada
  aumentando de forma razoável.
- Uma entrada foi acrescentada em `docs/log_desenvolvimento.md`, incluindo
  qual caminho foi necessário para acessar o sensor de rotação (pacote
  padrão ou platform channel) e o que foi validado manualmente.
- Ao final, resuma o que foi criado e pare — não avance para o Módulo 5
  (checkpoints + heurística de confiança) sem confirmação.
