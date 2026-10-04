import 'package:expogo/domain/graph/graph_edge.dart';
import 'package:expogo/domain/graph/graph_edge_type.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/route_reference.dart';
import 'package:expogo/domain/instructions/spatial_evidence.dart';
import 'package:expogo/domain/routing/route_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Casos-limite da orientação por referências, com fixtures controladas.
///
/// As regras espaciais principais são verificadas contra a base real em
/// `route_guidance_real_base_test.dart`. Aqui ficam as situações que a base
/// atual não exibe (ou exibe raramente) e as provas de que implementações
/// erradas seriam detectadas — cada grupo constrói um caso em que a versão
/// ingênua daria uma resposta diferente da correta.
void main() {
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  GraphNode crossing(String rua, String avenida, double x, double y, {
    String? name,
  }) => GraphNode(
    id: 'X|$rua|$avenida',
    name: name ?? '$rua × $avenida',
    x: x,
    y: y,
    type: GraphNodeType.crossing,
    rua: rua,
    avenida: avenida,
  );

  GraphNode approach(String id, double x, double y, {String name = 'Estande'}) =>
      GraphNode(
        id: id,
        name: name,
        x: x,
        y: y,
        type: GraphNodeType.exhibitorAccess,
      );

  GraphEdge edge(GraphNode a, GraphNode b, String? via, {double weight = 10}) =>
      GraphEdge(
        nodeAId: a.id,
        nodeBId: b.id,
        weight: weight,
        type: GraphEdgeType.corridor,
        via: via,
        direction: GraphEdgeDirection.bidirectional,
      );

  RoutePlanFound planOf(List<GraphNode> path, List<GraphEdge> edges) =>
      RoutePlanFound(
        path: path,
        edges: edges,
        totalWeight: edges.fold(0, (sum, e) => sum + e.weight),
        viaChanges: 0,
        destinationNodeId: path.last.id,
        dminWeight: 0,
        weightLimit: 0,
      );

  group('Sentido: o primeiro cruzamento do caminho, não o último', () {
    test('trecho com três cruzamentos orienta pelo primeiro e termina no '
        'último', () {
      // A → K → J → I → destino, tudo na Rua 9.
      final a = approach('P|A', 0, 0);
      final k = crossing('Rua 9', 'Avenida K', 10, 0);
      final j = crossing('Rua 9', 'Avenida J', 20, 0);
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');

      final edges = [
        edge(a, k, 'Rua 9'),
        edge(k, j, 'Rua 9'),
        edge(j, i, 'Rua 9'),
        edge(i, destino, 'Rua 9'),
      ];
      final plan = planOf([a, k, j, i, destino], edges);
      final guidance = generator.generate(plan).instructions.single.guidance!;

      expect(
        guidance.orientationCrossing!.node.id,
        k.id,
        reason: 'orientar pelo último cruzamento mandaria para o lado certo '
            'por acaso nesta rota, mas erra assim que a rota inverte',
      );
      expect(guidance.lastCrossingBeforeEnd!.node.id, i.id);
      expect(
        guidance.passedCrossings.map((c) => c.node.id).toList(),
        [k.id, j.id, i.id],
        reason: 'a ordem é a do caminho',
      );
    });

    test('o mesmo trecho invertido inverte as referências — é o que prova '
        'que a ordem do caminho manda', () {
      final destino = approach('P|A', 0, 0, name: 'ALVO');
      final k = crossing('Rua 9', 'Avenida K', 10, 0);
      final j = crossing('Rua 9', 'Avenida J', 20, 0);
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final origem = approach('P|D', 35, 0);

      final edges = [
        edge(origem, i, 'Rua 9'),
        edge(i, j, 'Rua 9'),
        edge(j, k, 'Rua 9'),
        edge(k, destino, 'Rua 9'),
      ];
      final plan = planOf([origem, i, j, k, destino], edges);
      final guidance = generator.generate(plan).instructions.single.guidance!;

      expect(guidance.orientationCrossing!.node.id, i.id);
      expect(guidance.lastCrossingBeforeEnd!.node.id, k.id);
    });
  });

  group('Rótulo cadastral contraditório não determina a geometria', () {
    test('cruzamento cujo nome mente continua sendo nomeado pelos campos '
        'estruturados', () {
      // Espelha o problema real encontrado na auditoria: `P|PA0208` tem
      // rótulo "entre a Rua 7 e a Rua 5" e fica entre a Rua 8 e a Rua 7.
      final origem = approach('P|A', 0, 0, name: 'Avenida L — entre a Rua 7 e a Rua 5');
      // O cruzamento citado pela frase (o limite "depois da…") é o que tem
      // o rótulo mentiroso: é ele que prova que a estrutura vence o nome.
      final rua8 = crossing('Rua 8', 'Avenida L', 0, 10);
      final rua9 = crossing('Rua 9', 'Avenida L', 0, 20, name: 'Rua 99 × Avenida Z');
      final destino = approach('P|D', 0, 25, name: 'ALVO');

      final edges = [
        edge(origem, rua8, 'Avenida L'),
        edge(rua8, rua9, 'Avenida L'),
        edge(rua9, destino, 'Avenida L'),
      ];
      final plan = planOf([origem, rua8, rua9, destino], edges);
      final texto = renderer
          .renderAll(generator.generate(plan).instructions)
          .single;

      expect(
        texto,
        contains('depois da Rua 9'),
        reason: 'o nome estruturado vence o rótulo',
      );
      expect(texto, isNot(contains('Rua 99')));
      expect(texto, isNot(contains('Avenida Z')));
      expect(texto, isNot(contains('Rua 5')));
    });
  });

  group('Ausência de dados não produz referência inventada', () {
    test('cruzamento sem avenida cadastrada não vira referência', () {
      const semAvenida = GraphNode(
        id: 'X|meio',
        name: 'meio',
        x: 10,
        y: 0,
        type: GraphNodeType.crossing,
        rua: 'Rua 9',
      );
      expect(CrossingReference.of(semAvenida), isNull);

      final origem = approach('P|A', 0, 0);
      final destino = approach('P|D', 20, 0, name: 'ALVO');
      final edges = [
        edge(origem, semAvenida, 'Rua 9'),
        edge(semAvenida, destino, 'Rua 9'),
      ];
      final plan = planOf([origem, semAvenida, destino], edges);
      final texto = renderer
          .renderAll(generator.generate(plan).instructions)
          .single;

      expect(texto, 'Siga pela Rua 9 até ALVO.');
      expect(texto, isNot(contains('depois')));
      expect(texto, isNot(contains('direção')));
    });

    test('ponto de aproximação intermediário não é usado como referência', () {
      // O nó do meio é um approach de outro expositor, não um cruzamento:
      // usá-lo como referência mandaria o visitante procurar um estande
      // que não é o dele.
      final origem = approach('P|A', 0, 0);
      final vizinho = approach('P|V', 10, 0, name: 'OUTRO ESTANDE');
      final destino = approach('P|D', 20, 0, name: 'ALVO');
      final edges = [
        edge(origem, vizinho, 'Rua 9'),
        edge(vizinho, destino, 'Rua 9'),
      ];
      final plan = planOf([origem, vizinho, destino], edges);
      final instruction = generator.generate(plan).instructions.single;

      expect(instruction.guidance!.passedCrossings, isEmpty);
      final texto = renderer.renderAll([instruction]).single;
      expect(texto, isNot(contains('OUTRO ESTANDE')));
      expect(texto, 'Siga pela Rua 9 até ALVO.');
    });

    test('conector sem via nomeada não inventa nome nem referência', () {
      final origem = approach('P|A', 0, 0);
      final destino = approach('P|D', 10, 0, name: 'ALVO');
      final plan = planOf(
        [origem, destino],
        [edge(origem, destino, null)],
      );
      final texto = renderer
          .renderAll(generator.generate(plan).instructions)
          .single;

      expect(texto, 'Siga em frente até ALVO.');
      expect(texto, isNot(contains('null')));
    });

    test('destino em cima do cruzamento: "no cruzamento", nunca "depois"',
        () {
      // Reproduz a forma do caso real do Água e Café: destino e cruzamento
      // na mesma coordenada. Precedência no caminho não é ultrapassagem.
      final origem = approach('P|A', 5, 5);
      final gemeo = approach('P|B', 5, 5);
      final cruz = crossing('Rua 9', 'Avenida K', 5, 5);
      final destino = approach('P|D', 5, 5, name: 'ALVO');
      // Peso positivo mínimo: o degenerado aqui é a **coordenada**, não o
      // custo — `GraphEdge` exige peso > 0 desde o Módulo 1. E o peso
      // nunca é usado como prova de distância física.
      final edges = [
        edge(origem, gemeo, 'Rua 9', weight: 0.001),
        edge(gemeo, cruz, 'Rua 9', weight: 0.001),
        edge(cruz, destino, 'Rua 9', weight: 0.001),
      ];
      final plan = planOf([origem, gemeo, cruz, destino], edges);

      final instruction = generator.generate(plan).instructions.single;
      expect(
        instruction.guidance!.passedCrossings.map((c) => c.node.id).toList(),
        [cruz.id],
        reason: 'o gêmeo não é cruzamento; o cruzamento entra pela ordem',
      );
      // Todo o trecho é degenerado: não há vetor de aproximação a recuperar.
      expect(instruction.guidance!.approachFrom, isNull);

      final texto = renderer.renderAll([instruction]).single;
      expect(
        texto,
        isNot(contains('depois da Avenida K')),
        reason: 'o visitante não ultrapassa o cruzamento; ele chega nele',
      );
      expect(texto, 'Siga pela Rua 9 até ALVO, no cruzamento com a Avenida K.');
    });

    test('aproximação degenerada não inventa direção para o limite '
        'posterior', () {
      // Destino em cima do cruzamento de onde se veio, e ainda existe um
      // vizinho adiante na via. Sem vetor de aproximação, o limite é
      // omitido em vez de adivinhado.
      final cruz = crossing('Rua 9', 'Avenida K', 5, 5);
      final destino = approach('P|D', 5, 5, name: 'ALVO');
      final adiante = crossing('Rua 9', 'Avenida J', 50, 5);
      final graph = NavigableGraph(
        nodes: [cruz, destino, adiante],
        edges: [
          edge(cruz, destino, 'Rua 9', weight: 0.001),
          edge(destino, adiante, 'Rua 9'),
        ],
      );
      final plan = planOf(
        [cruz, destino],
        [
          graph
              .edgesFrom(cruz.id)
              .firstWhere((e) => e.otherNode(cruz.id) == 'P|D'),
        ],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(
        texto,
        isNot(contains('antes da')),
        reason: 'sem vetor de aproximação não se decide o que está adiante',
      );
      // O cruzamento é o início do trecho, não um cruzamento atravessado,
      // então também não há "no cruzamento" a afirmar. Sobra a frase
      // simples — curta e verdadeira.
      expect(texto, isNot(contains('depois da')));
      expect(texto, 'Siga pela Rua 9 até ALVO.');
    });
  });

  group('Referência posterior ao destino', () {
    /// Grafo em que o destino fica entre duas avenidas na mesma via.
    ({NavigableGraph graph, GraphNode i, GraphNode h, GraphNode destino})
    corredor() {
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final h = crossing('Rua 9', 'Avenida H', 40, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final graph = NavigableGraph(
        nodes: [i, h, destino],
        edges: [edge(i, destino, 'Rua 9'), edge(destino, h, 'Rua 9')],
      );
      return (graph: graph, i: i, h: h, destino: destino);
    }

    test('chegando pela I, o limite é a H; chegando pela H, o limite é a I',
        () {
      final c = corredor();

      final deI = planOf(
        [c.i, c.destino],
        [c.graph.edgesFrom(c.i.id).firstWhere((e) => e.otherNode(c.i.id) == 'P|D')],
      );
      final textoDeI = renderer
          .renderAll(
            generator.generate(deI).instructions,
            graph: c.graph,
            destinationLabel: 'ALVO',
          )
          .single;
      expect(textoDeI, contains('antes da Avenida H'));
      expect(textoDeI, isNot(contains('Avenida I')));

      final deH = planOf(
        [c.h, c.destino],
        [c.graph.edgesFrom(c.h.id).firstWhere((e) => e.otherNode(c.h.id) == 'P|D')],
      );
      final textoDeH = renderer
          .renderAll(
            generator.generate(deH).instructions,
            graph: c.graph,
            destinationLabel: 'ALVO',
          )
          .single;
      expect(
        textoDeH,
        contains('antes da Avenida I'),
        reason: 'ignorar o nó de onde se veio daria sempre a mesma avenida',
      );
      expect(textoDeH, isNot(contains('Avenida H')));
    });

    test('o limite nunca aparece como alvo da caminhada', () {
      final c = corredor();
      final plan = planOf(
        [c.i, c.destino],
        [c.graph.edgesFrom(c.i.id).firstWhere((e) => e.otherNode(c.i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: c.graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(texto, contains('até ALVO'));
      expect(texto, isNot(contains('até a Avenida H')));
      expect(texto, isNot(contains('até o cruzamento com a Avenida H')));
      expect(texto, isNot(contains('em direção à Avenida H')));
    });

    test('vizinho ATRÁS do destino não vira limite posterior', () {
      // O cenário do finding: chegando de I em (0,0) para o destino em
      // (10,0), o vizinho H em (5,0) está geometricamente **atrás**.
      // Aceitá-lo por ser "o único que sobrou" produziria uma frase falsa.
      final i = crossing('Rua 9', 'Avenida I', 0, 0);
      final destino = approach('P|D', 10, 0, name: 'ALVO');
      final h = crossing('Rua 9', 'Avenida H', 5, 0);
      final graph = NavigableGraph(
        nodes: [i, destino, h],
        edges: [edge(i, destino, 'Rua 9'), edge(destino, h, 'Rua 9')],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(
        texto,
        isNot(contains('antes da Avenida H')),
        reason: 'a Avenida H está atrás do destino no sentido de chegada',
      );
      expect(texto, isNot(contains('Avenida H')));
      expect(texto, contains('até ALVO'));
    });

    test('vizinho LATERAL (T) não vira limite posterior', () {
      // Projeção positiva, mas 90° fora do corredor: adjacência não prova
      // continuação física.
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final lateral = crossing('Rua 9', 'Avenida G', 40, 40);
      final graph = NavigableGraph(
        nodes: [i, destino, lateral],
        edges: [edge(i, destino, 'Rua 9'), edge(destino, lateral, 'Rua 9')],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(texto, isNot(contains('antes da')));
      expect(texto, isNot(contains('Avenida G')));
    });

    test('vizinho COINCIDENTE com o destino não vira limite posterior', () {
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final emCima = crossing('Rua 9', 'Avenida H', 35, 0);
      final graph = NavigableGraph(
        nodes: [i, destino, emCima],
        edges: [edge(i, destino, 'Rua 9'), edge(destino, emCima, 'Rua 9')],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(texto, isNot(contains('antes da Avenida H')));
    });

    test('dois candidatos realmente adiante: nenhuma referência é afirmada',
        () {
      // Agora ambos estão à frente e alinhados — a ambiguidade é genuína,
      // e o texto cala.
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final h = crossing('Rua 9', 'Avenida H', 40, 0);
      final g = crossing('Rua 9', 'Avenida G', 45, 0);
      final graph = NavigableGraph(
        nodes: [i, destino, h, g],
        edges: [
          edge(i, destino, 'Rua 9'),
          edge(destino, h, 'Rua 9'),
          edge(destino, g, 'Rua 9'),
        ],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(texto, isNot(contains('antes da')));
      expect(texto, contains('até ALVO'));
    });

    test('arestas paralelas para o mesmo vizinho contam como um candidato '
        'só', () {
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final h = crossing('Rua 9', 'Avenida H', 40, 0);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final graph = NavigableGraph(
        nodes: [i, h, destino],
        edges: [
          edge(i, destino, 'Rua 9'),
          // Duas arestas paralelas destino <-> H, como o multigrafo real
          // permite.
          edge(destino, h, 'Rua 9', weight: 10),
          edge(destino, h, 'Rua 9', weight: 12),
        ],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(
        texto,
        contains('antes da Avenida H'),
        reason: 'paralelas não podem virar ambiguidade',
      );
    });

    test('vizinho por outra via não é limite da via de aproximação', () {
      final i = crossing('Rua 9', 'Avenida I', 30, 0);
      final outraVia = crossing('Rua 10', 'Avenida H', 35, 10);
      final destino = approach('P|D', 35, 0, name: 'ALVO');
      final graph = NavigableGraph(
        nodes: [i, outraVia, destino],
        edges: [
          edge(i, destino, 'Rua 9'),
          edge(destino, outraVia, 'Avenida H'),
        ],
      );
      final plan = planOf(
        [i, destino],
        [graph.edgesFrom(i.id).firstWhere((e) => e.otherNode(i.id) == 'P|D')],
      );
      final texto = renderer
          .renderAll(
            generator.generate(plan).instructions,
            graph: graph,
            destinationLabel: 'ALVO',
          )
          .single;

      expect(texto, isNot(contains('antes da')));
    });
  });

  group('classifySpatialRelation', () {
    final destino = approach('P|D', 10, 0, name: 'ALVO');

    test('coincidência vence tudo, inclusive sem vetor de aproximação', () {
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida K', 10, 0),
          approachFrom: null,
        ),
        SpatialRelation.coincident,
      );
      // Dentro da tolerância de planta ainda é o mesmo ponto.
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida K', 10.5, 0),
          approachFrom: approach('P|A', 0, 0),
        ),
        SpatialRelation.coincident,
      );
    });

    test('atrás e à frente dependem do sentido de chegada', () {
      final vindoDaEsquerda = approach('P|A', 0, 0);
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida I', 5, 0),
          approachFrom: vindoDaEsquerda,
        ),
        SpatialRelation.behindDestination,
      );
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 20, 0),
          approachFrom: vindoDaEsquerda,
        ),
        SpatialRelation.aheadOfDestination,
      );

      // Invertendo a chegada, os papéis trocam.
      final vindoDaDireita = approach('P|B', 30, 0);
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 20, 0),
          approachFrom: vindoDaDireita,
        ),
        SpatialRelation.behindDestination,
      );
    });

    test('desvio angular relevante é indeterminado, mesmo com projeção '
        'positiva', () {
      final vindoDaEsquerda = approach('P|A', 0, 0);
      // 45°: o produto escalar é positivo, mas não é o mesmo corredor.
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 30, 20),
          approachFrom: vindoDaEsquerda,
        ),
        SpatialRelation.undetermined,
      );
      // 90°: projeção nula.
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 10, 20),
          approachFrom: vindoDaEsquerda,
        ),
        SpatialRelation.undetermined,
      );
    });

    test('pequeno desvio dentro de 15° continua sendo o mesmo corredor', () {
      final vindoDaEsquerda = approach('P|A', 0, 0);
      // ~5,7° de desvio.
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 110, 10),
          approachFrom: vindoDaEsquerda,
        ),
        SpatialRelation.aheadOfDestination,
      );
    });

    test('sem vetor de aproximação utilizável, nada é afirmado', () {
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 20, 0),
          approachFrom: null,
        ),
        SpatialRelation.undetermined,
      );
      // Predecessor em cima do destino: vetor nulo.
      expect(
        classifySpatialRelation(
          destination: destino,
          reference: crossing('Rua 9', 'Avenida H', 20, 0),
          approachFrom: approach('P|A', 10, 0),
        ),
        SpatialRelation.undetermined,
      );
    });
  });

  group('CrossingReference', () {
    test('só aceita cruzamento com as duas vias', () {
      expect(CrossingReference.of(null), isNull);
      expect(CrossingReference.of(approach('P|A', 0, 0)), isNull);
      expect(
        CrossingReference.of(crossing('Rua 9', 'Avenida K', 0, 0)),
        isNotNull,
      );
      const semRua = GraphNode(
        id: 'X|x',
        name: 'x',
        x: 0,
        y: 0,
        type: GraphNodeType.crossing,
        avenida: 'Avenida K',
      );
      expect(CrossingReference.of(semRua), isNull);
    });

    test('nameAlong devolve a outra via, e o nome completo quando a via não '
        'é nenhuma das duas', () {
      final c = CrossingReference.of(crossing('Rua 9', 'Avenida K', 0, 0))!;
      expect(c.nameAlong('Rua 9'), 'Avenida K');
      expect(c.nameAlong('Avenida K'), 'Rua 9');
      expect(c.nameAlong('Avenida Z'), 'Rua 9 × Avenida K');
      expect(c.nameAlong(null), 'Rua 9 × Avenida K');
    });
  });
}
