# Prompt Mestre — Módulo 2: Persistência local com SQLite

> Pré-requisito: Módulo 1 concluído, testado e commitado. Cole este prompt
> como nova mensagem no Claude Code, na mesma pasta do projeto.

---

## CONTEXTO

O Módulo 1 (grafo + A* em Dart puro, tela mínima de origem/destino) está
concluído e commitado. Agora você vai implementar **apenas o Módulo 2**:
persistência local em SQLite. Consulte `CLAUDE.md` e `docs/requisitos_v2.md`
antes de começar — este prompt não repete tudo que já está lá, só detalha o
escopo desta etapa.

## Escopo deste módulo

1. Adicionar a dependência `sqflite` (e `sqflite_common_ffi` como
   dependência de desenvolvimento, para permitir rodar os testes do banco
   sem depender de um dispositivo/emulador Android).
2. Definir o schema do banco local com estas tabelas (nomes sugeridos,
   ajuste se fizer sentido, mas mantenha os campos):
   - `nodes`: id, nome, tipo, x, y.
   - `edges`: id, node_a_id, node_b_id, distancia_metros, ativo (boolean,
     default true). **Lembre-se: uma linha em `edges` representa uma
     conexão fisicamente possível. Não crie uma linha de `edges` para
     representar "não navegável" — se a conexão não existe fisicamente,
     simplesmente não deve haver linha para ela.** O campo `ativo` serve
     apenas para bloqueio *temporário* de uma conexão que existe (ver
     `CLAUDE.md`, seção 7, e RN17/RF07.1 em `docs/requisitos_v2.md`).
   - `expositores`: id, nome, node_acesso_id (referência ao nó de acesso no
     grafo, não ao interior do estande — RN03).
   - `categorias`: id, nome.
   - `expositor_categorias`: tabela de associação N:N entre expositores e
     categorias (schema pronto para o futuro, mesmo que a busca por
     categoria em si seja funcionalidade de Prioridade 2/3 e não seja
     exposta na UI neste módulo).
   - Habilite e utilize chaves estrangeiras no SQLite (`PRAGMA foreign_keys
     = ON`), impedindo referências inválidas — por exemplo, um expositor
     apontando para um `node_acesso_id` inexistente, ou uma aresta
     apontando para um nó que não existe.
3. **Direção das arestas — verifique antes de assumir.** O Módulo 1 já
   define o comportamento de `GraphEdge` (bidirecional ou direcional).
   Antes de projetar como `node_a_id`/`node_b_id` serão persistidos e
   reconstruídos, verifique exatamente como o domínio atual trata isso, e
   preserve esse comportamento sem alteração implícita — não transforme uma
   aresta bidirecional em direcional (ou vice-versa) só porque o schema
   relacional tem duas colunas ordenadas. **Se o modelo atual do Módulo 1
   não deixar esse comportamento explícito no código, pare e me avise antes
   de tomar essa decisão estrutural — não decida sozinho.**
4. Criar repositórios (`GraphRepository`, `ExpositorRepository`, etc.) que
   leem do SQLite e retornam os mesmos tipos de domínio já existentes
   (`GraphNode`, `GraphEdge`, `NavigableGraph`) — o algoritmo A* do Módulo 1
   não deve mudar nada; ele continua recebendo um `NavigableGraph`,
   independente de essa estrutura agora vir do banco em vez de um fixture em
   memória.
5. Criar uma função de **seed**, reaproveitando os dados do grafo de
   exemplo do Módulo 1 (`sample_corridor_graph.dart`) como fonte. **O seed
   deve ser idempotente**: executá-lo mais de uma vez não pode duplicar
   nós, arestas, expositores ou categorias. Só popule o banco quando ele
   estiver vazio, ou utilize uma estratégia equivalente que garanta
   segurança contra duplicação (ex.: `INSERT OR IGNORE`, verificação prévia
   de contagem de linhas, ou chave única).
6. Atualizar a tela mínima do Módulo 1 para carregar origem/destino a partir
   dos dados persistidos no SQLite (via repositório), em vez do fixture em
   memória direto. O comportamento visual para o usuário deve continuar o
   mesmo de antes.
7. Testes:
   - Round-trip: inserir um nó/aresta/expositor e recuperar, confirmando que
     os dados batem.
   - Confirmar que arestas com `ativo = false` são excluídas do grafo
     reconstruído para roteamento (o A* nunca deve recebê-las).
   - Confirmar que uma rota calculada a partir do grafo reconstruído do
     SQLite (usando os dados do seed) dá o mesmo resultado que o teste
     equivalente do Módulo 1 com o fixture em memória — isso garante que a
     migração de fonte de dados não alterou o comportamento de roteamento.
   - Busca de expositor por nome (suporte a RF05) — validado por teste de
     repositório; não é necessário criar tela nova para isso neste módulo.
   - Confirmar que o seed é idempotente (rodar duas vezes e verificar que a
     contagem de linhas não dobra).
   - **Cada teste de persistência deve usar uma instância/banco isolado e
     controlado**, sem depender de estado deixado por outro teste. Feche e
     limpe os recursos ao final de cada teste (ex.: banco em memória por
     teste, ou `setUp`/`tearDown` recriando o banco do zero), de forma que a
     ordem de execução dos testes nunca influencie o resultado.

## O que NÃO fazer neste módulo

- Não implemente FastAPI, backend ou qualquer chamada de rede.
- Não implemente câmera, HUD, sensores ou pedômetro.
- Não implemente checkpoints ou heurística de confiança.
- Não exponha na UI busca por categoria, favoritos ou qualquer
  funcionalidade de Prioridade 2/3 — só o schema de dados para elas pode
  existir desde já (ver item 2), não a funcionalidade.
- Não altere a lógica do algoritmo A* em si (arquivos de
  `lib/domain/routing/`) — só a fonte dos dados de entrada deve mudar.

## Critério de aceite

- `flutter test` roda sem falhas, incluindo os novos testes de persistência
  (usando `sqflite_common_ffi`, sem exigir dispositivo conectado).
- `flutter run` no dispositivo físico continua funcionando como no Módulo 1,
  agora lendo os dados do SQLite.
- Uma entrada foi acrescentada em `docs/log_desenvolvimento.md`, seguindo o
  template do `CLAUDE.md` (seção 26).
- Ao final, resuma o que foi criado e pare — não avance para o Módulo 3
  (câmera/HUD) sem confirmação.
