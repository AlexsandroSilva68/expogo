# Prompt Mestre — Módulo 3: Câmera + HUD direcional

> Pré-requisito: Módulo 2 concluído, testado e commitado. Cole este prompt
> como nova mensagem no Claude Code, na mesma pasta do projeto.

---

## CONTEXTO

Módulos 1 e 2 concluídos: grafo + A* local, dados persistidos em SQLite.
Agora você vai implementar **apenas o Módulo 3**: exibir a câmera com um HUD
direcional (seta 2D) indicando a próxima instrução da rota já calculada.

**Importante — o que este módulo NÃO inclui ainda:** não há sensores de
orientação (isso é Módulo 4) e não há avanço automático de checkpoint por
confiança (isso é Módulo 5). Neste módulo, o avanço entre instruções da rota
é **manual** (um botão "Próximo"), só para provar que a exibição do HUD
funciona corretamente a partir dos dados da rota. Consulte `CLAUDE.md` e
`docs/requisitos_v2.md` para o contexto completo — este prompt só detalha o
escopo desta etapa.

## Escopo deste módulo

1. Adicionar a dependência `camera` e configurar as permissões necessárias
   no Android (`AndroidManifest.xml`).
2. **Antes de calcular qualquer ângulo, verifique e documente a convenção de
   coordenadas do grafo usada nos Módulos 1/2** (não assuma coordenadas de
   tela). Se não houver uma convenção explícita já estabelecida no código,
   adote plano cartesiano local com `+x` para a direita e `+y` para cima, e
   documente essa escolha em comentário no código. **Se isso conflitar com
   algo já implementado nos Módulos 1 ou 2 (ex.: coordenadas já usadas em
   outro sentido), pare e me informe antes de alterar qualquer coisa —
   não decida sozinho.**
3. Criar uma função pura de domínio (`lib/domain/navigation/` ou pasta
   equivalente, sem dependência de widgets) que, dada a lista ordenada de
   nós de uma rota já calculada (saída do A* do Módulo 1), deriva uma lista
   de instruções de navegação. **Represente cada instrução por um tipo de
   domínio próprio** (ex.: um enum ou sealed class
   `NavigationInstructionType` com valores como `start`, `straight`,
   `turnLeft`, `turnRight`, `arrived`) — **não gere diretamente a string de
   texto do HUD dentro dessa função.** O texto exibido na tela (ex.: "Vire à
   direita") deve ser derivado desse tipo na camada de apresentação, nunca
   ser a própria lógica de decisão.
4. O limiar angular usado para decidir entre `straight` e `turnLeft`/
   `turnRight` deve ser um valor nomeado e configurável (constante clara,
   não um número mágico espalhado pelo código) — ver RNF13 em
   `docs/requisitos_v2.md` (parametrização). Não precisa ser ajustável em
   tempo de execução ainda, só não pode estar hardcoded sem nome.
5. Criar uma nova tela de navegação (`lib/features/navigation/` ou
   equivalente) que:
   - Exibe a câmera em tela cheia como fundo (sem nenhum processamento de
     imagem — é só o preview da câmera). **Use preferencialmente a câmera
     traseira do dispositivo.**
   - **Trata de forma segura** os cenários de permissão de câmera negada,
     câmera indisponível, ou falha de inicialização — nesses casos, exiba
     uma mensagem clara ao usuário e permita voltar à tela anterior sem
     lançar exceção não tratada e sem travar o app.
   - Sobrepõe um HUD 2D simples: um ícone de seta (rotacionado conforme a
     instrução atual — frente, esquerda, direita) e um texto curto,
     derivado do tipo de instrução (item 4) — ex.: `turnRight` → "Vire à
     direita".
   - Tem um botão "Próximo" que avança manualmente para a próxima instrução
     da lista gerada no item 3.
   - Ao chegar na instrução `arrived`, mostra claramente "Você chegou ao
     destino" e permite encerrar a navegação (voltar para a tela de
     origem/destino).
6. Conectar essa tela ao fluxo existente: depois que uma rota for calculada
   na tela do Módulo 1/2, adicionar um botão "Iniciar navegação" que leva
   para a nova tela de câmera/HUD, já carregando as instruções derivadas
   daquela rota.

## O que NÃO fazer neste módulo

- Não implemente nenhuma leitura de sensor de orientação, giroscópio ou
  pedômetro — isso é Módulo 4.
- Não implemente avanço automático de instrução por confiança/checkpoint —
  isso é Módulo 5. O avanço aqui é manual, por botão.
- Não implemente nenhuma seta ancorada espacialmente em 3D (ARCore/ARKit) —
  fora do MVP (ver `CLAUDE.md`, seção 4).
- Não implemente processamento de imagem, visão computacional ou qualquer
  análise do que a câmera está capturando — ela é usada apenas como fundo
  visual.
- Não altere o algoritmo A* nem os repositórios do Módulo 2.

## Sobre testes neste módulo

- A função de derivação de instruções (item 3) deve ser testada com testes
  unitários puros (Dart, sem widget): cobrir pelo menos um trecho reto, uma
  curva à esquerda e uma curva à direita, usando coordenadas conhecidas.
- **Teste também uma rota mínima** (ex.: apenas dois nós, origem conectada
  diretamente ao destino, sem nó intermediário) para garantir que a geração
  de instruções não acesse índices inexistentes nem lance erro — deve
  produzir corretamente algo como `[start, arrived]`, sem instrução de
  curva no meio.
- O preview de câmera em si normalmente não é testável de forma automatizada
  de maneira confiável (depende de hardware real) — não é obrigatório criar
  teste de widget para a tela de câmera. Valide isso manualmente no
  dispositivo físico, incluindo o comportamento de erro (ex.: negar a
  permissão de câmera de propósito e confirmar que o app não trava), e
  descreva o que foi validado manualmente no log.

## Critério de aceite

- `flutter test` passa, incluindo os novos testes da lógica de instrução.
- `flutter run` no dispositivo físico mostra a câmera com o HUD sobreposto,
  e o botão "Próximo" avança corretamente pelas instruções até "você chegou
  ao destino", usando uma rota real calculada pelo grafo de exemplo.
- Uma entrada foi acrescentada em `docs/log_desenvolvimento.md`, incluindo o
  que foi validado manualmente no dispositivo (já que parte deste módulo não
  é testável por teste automatizado).
- Ao final, resuma o que foi criado e pare — não avance para o Módulo 4
  (sensores) sem confirmação.
