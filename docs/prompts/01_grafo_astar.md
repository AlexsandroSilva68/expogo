# Prompt Mestre — Módulo 1: Projeto Flutter + Grafo + A* local

> Como usar: abra o Claude Code na pasta onde o projeto deve ser criado e cole o
> conteúdo abaixo (do "CONTEXTO" até o fim) como sua primeira mensagem. Não pule
> módulos — os próximos prompts desta série assumem que este foi concluído e
> validado antes de continuar.

---

## CONTEXTO

Este é o início da implementação de um TCC de Sistemas de Informação: um sistema
de navegação indoor para feiras e eventos, com orientação visual guiada por
câmera (HUD), sem GPS, QR Codes ou beacons. A arquitetura completa já foi
definida e fechada — não está em discussão. Você vai implementar **apenas o
Módulo 1** desta arquitetura, descrito abaixo. Não implemente nada além do que
está listado em "Escopo deste módulo".

## Arquitetura geral (contexto — não implementar tudo agora)

- App: Flutter + Dart, Android como plataforma principal.
- Grafo do mapa e algoritmo A* rodam **localmente no app** (não no backend).
- Banco local: SQLite (sqflite) — módulo futuro.
- Backend: FastAPI + PostgreSQL, fonte oficial de dados e sincronização — módulo futuro.
- Navegação por câmera + HUD direcional (seta 2D sobre o vídeo) — módulo futuro.
- Checkpoints com avanço automático por níveis de confiança (heurística por
  regras, sem filtro de Kalman ou similar) — módulo futuro.
- Orientação relativa via sensor de rotação sem referência geomagnética — módulo futuro.

## Escopo deste módulo (Módulo 1 — o único que você deve implementar agora)

1. Criar um novo projeto Flutter do zero, nome do pacote `expogo` (nome do
   app: **ExpoGo**), organizado com uma
   separação clara de camadas desde o início (ex.: `lib/core`, `lib/data`,
   `lib/domain`, `lib/features`) — vamos crescer esse projeto por módulos, então
   a estrutura de pastas importa.
2. Implementar, em Dart puro (sem depender de widgets Flutter), um modelo de
   **grafo navegável**:
   - Nó (`GraphNode`): id, nome/label, coordenadas (x, y — não precisa ser
     lat/long, é um plano local em metros), tipo (ex.: cruzamento, porta,
     ponto de interesse, acesso a expositor).
   - Aresta (`GraphEdge`): conecta dois nós, tem uma distância aproximada em
     metros (valor real, não calculado por coordenadas — pense nisso como um
     dado cadastrado, obtido por medição manual).
   - O grafo deve representar **exclusivamente conexões fisicamente
     possíveis**. Uma conexão fisicamente impossível (atravessar parede,
     interior de estande, área inacessível) não deve existir como aresta no
     grafo — não modele isso como uma aresta com uma flag de "não
     navegável"; a ausência de conexão já é a informação. O roteamento nunca
     pode gerar um caminho que exija uma conexão que não existe.
3. Implementar o algoritmo **A*** operando sobre esse grafo:
   - Entrada: nó de origem, nó de destino.
   - Saída: lista ordenada de nós do caminho + distância total acumulada, ou
     um resultado explícito de "nenhuma rota encontrada" se não houver caminho
     válido.
   - Heurística: distância euclidiana entre coordenadas (admissível, já que as
     distâncias reais das arestas nunca são menores que a distância em linha reta).
4. Escrever **testes unitários** (não pule isso) cobrindo:
   - Rota simples entre dois nós conectados diretamente.
   - Rota que exige passar por múltiplos nós intermediários.
   - Grafo em que a conexão direta entre dois nós simplesmente **não existe**
     (não é uma aresta desativada — é a ausência da aresta) — confirmar que
     o A* encontra um caminho alternativo válido por outros nós, sem tentar
     usar uma conexão inexistente.
   - Destino inalcançável — confirmar que o retorno é o caso "nenhuma rota
     encontrada", sem lançar exceção não tratada.
   - Cálculo correto da distância total do caminho retornado.
5. Criar um **grafo de exemplo fixo** (fixture, em código ou JSON de teste)
   representando um corredor simples com pelo menos 6 nós e 2 cruzamentos,
   para servir de base aos testes acima e a testes futuros. Pense nele como
   uma versão simplificada de um trecho de corredor da UNIP.
6. Uma tela única e mínima no app (pode ser bem simples, sem preocupação
   visual neste módulo) que:
   - Carrega o grafo de exemplo.
   - Permite escolher origem e destino em dois dropdowns.
   - Mostra o caminho resultante (lista de nós) e a distância total na tela.
   - Essa tela existe apenas para você conseguir validar visualmente que o A*
     está funcionando de ponta a ponta — não é a UI final do app.

## O que NÃO fazer neste módulo

- Não implemente câmera, HUD, sensores, pedômetro ou qualquer coisa de
  orientação/AR.
- Não implemente SQLite, backend, API ou sincronização.
- Não implemente checkpoints, heurística de confiança ou qualquer lógica de
  navegação em tempo real.
- Não crie autenticação, telas de login, ou qualquer funcionalidade não
  listada acima.
- Não tente antecipar ou "deixar pronto para" os próximos módulos além de uma
  estrutura de pastas razoável — implementação prematura de código que ainda
  não tem requisito definido tende a gerar retrabalho.

## Critério de aceite (antes de considerar este módulo concluído)

- `flutter test` roda sem falhas e cobre os casos listados no item 4.
- `flutter run` abre a tela mínima, permite selecionar origem/destino do
  grafo de exemplo e exibe uma rota calculada corretamente.
- O código do grafo e do A* está isolado em arquivos próprios, sem
  dependência de widgets do Flutter (testável em isolamento).
- Uma entrada foi acrescentada em `docs/log_desenvolvimento.md`, seguindo o
  template do `CLAUDE.md` (seção 26), com o que foi implementado, decisões
  tomadas, como testar e os resultados dos testes.
- Ao final, apresente um resumo curto do que foi criado (estrutura de pastas
  e arquivos principais) e pare — não continue para funcionalidades de
  outros módulos sem que eu peça explicitamente.
