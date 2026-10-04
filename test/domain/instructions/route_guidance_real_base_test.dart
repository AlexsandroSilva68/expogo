/// Orientação por referências estruturadas, sobre a **base real**.
///
/// Motivo: no teste físico, a rota 5L TREVISAN → AD VELAS produziu
///
/// ```
/// Siga pela Avenida L.
/// Vire à esquerda na Rua 9 e siga até AD VELAS.
/// ```
///
/// A primeira frase não diz para que lado caminhar; a segunda não diz onde
/// parar. Este arquivo trava as duas correções contra os dados reais, não
/// contra fixtures — e trava também o que **não** pode acontecer: mandar o
/// visitante alcançar um cruzamento que fica além do destino.
///
/// As rotas aqui saem do `MulticriteriaRouter` de verdade, com as arestas
/// exatas que ele escolheu. Nenhuma sequência de nós é codificada como
/// regra: os testes afirmam propriedades do resultado.
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:expogo/data/base_espacial/base_espacial_importer.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/repositories/graph_repository.dart';
import 'package:expogo/domain/graph/graph_node.dart';
import 'package:expogo/domain/graph/navigable_graph.dart';
import 'package:expogo/domain/instructions/route_instruction_generator.dart';
import 'package:expogo/domain/instructions/route_instruction_renderer.dart';
import 'package:expogo/domain/instructions/spatial_evidence.dart';
import 'package:expogo/domain/routing/multicriteria_router.dart';
import 'package:expogo/domain/routing/route_plan.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late NavigableGraph graph;
  const router = MulticriteriaRouter();
  const generator = RouteInstructionGenerator();
  const renderer = RouteInstructionRenderer();

  setUpAll(() async {
    final load = const BaseEspacialLoader().loadFromContents(
      nodesCsv: File('assets/base_espacial/nos.csv').readAsStringSync(),
      edgesCsv: File('assets/base_espacial/arestas.csv').readAsStringSync(),
      edgeGeometryCsv: File('assets/base_espacial/arestas_geometria.csv')
          .readAsStringSync(),
    );
    db = await AppDatabase.open(inMemoryDatabasePath);
    await BaseEspacialImporter(db).import(load);
    graph = await GraphRepository(db).loadGraph();
  });

  tearDownAll(() async => db.close());

  /// Roteia de verdade e devolve o plano escolhido pelo roteador.
  RoutePlanFound route(String originId, Set<String> destinationIds) {
    final result = router.findRoute(
      graph,
      originId: originId,
      destinationIds: destinationIds,
    );
    expect(result, isA<RoutePlanFound>(), reason: '$originId -> $destinationIds');
    return result as RoutePlanFound;
  }

  List<String> textsOf(RoutePlanFound plan, {required String label}) =>
      renderer.renderAll(
        generator.generate(plan).instructions,
        graph: graph,
        destinationLabel: label,
      );

  // Pontos reais usados nos testes. Conferidos por inspeção direta dos
  // CSVs com o módulo `csv` do Python, nunca por separação por vírgula na
  // mão (erro que já produziu conclusão errada neste projeto).
  const origem5lAvenidaL = 'P|PA0208'; // 5L TREVISAN, lado Avenida L
  const adVelasRua9 = 'P|PA0005'; // AD VELAS, lado Rua 9
  const adVelasAvenidaI = 'P|PA0006'; // AD VELAS, lado Avenida I

  group('5L TREVISAN → AD VELAS (a rota do teste físico)', () {
    test('a base confirma a geometria pressuposta — e mostra que o rótulo '
        'cadastral NÃO pode ser a fonte', () {
      final origem = graph.nodeById(origem5lAvenidaL)!;
      final destino = graph.nodeById(adVelasRua9)!;

      // Campos estruturados chegaram ao domínio.
      expect(origem.avenida, 'Avenida L');
      expect(destino.rua, 'Rua 9');

      // A origem fica entre a Rua 7 e a Rua 5 na Avenida L: as duas únicas
      // vizinhas dela por essa via. Trecho conferido na planta pelo autor
      // (gate do L2, Etapa C): a base antiga a colocava entre a Rua 8 e a
      // Rua 7 por causa do desempate do gerador.
      final vizinhasDaOrigem = graph
          .edgesFrom(origem.id)
          .where((e) => e.via == 'Avenida L')
          .map((e) => e.otherNode(origem.id))
          .toSet();
      expect(vizinhasDaOrigem, {'X|Rua 7|Avenida L', 'X|Rua 5|Avenida L'});

      // O rótulo cadastral ("entre a Rua 7 e a Rua 5") agora coincide com a
      // estrutura, mas continua não sendo a fonte: a orientação usa
      // `rua`/`avenida`, nunca `rotulo`/`rotulo_app`.
      expect(origem.name, isNot(contains('Rua 7')));

      // O destino fica entre a Avenida I e a Avenida H na Rua 9.
      final vizinhasDoDestino = graph
          .edgesFrom(destino.id)
          .where((e) => e.via == 'Rua 9')
          .map((e) => e.otherNode(destino.id))
          .toSet();
      expect(vizinhasDoDestino, {'X|Rua 9|Avenida I', 'X|Rua 9|Avenida H'});
    });

    test('a primeira instrução termina no ponto de decisão (Rua 8), sem '
        'narrar a Rua 7 de passagem', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final texts = textsOf(plan, label: 'AD VELAS');

      // Modelo por ponto de decisão (M3.2, pós-teste físico): via de
      // partida e o próximo checkpoint — o cruzamento onde a rota vira.
      expect(texts.first, 'Siga pela Avenida L até a Rua 8.');
      // A Rua 7 é só passagem: não vira referência da frase.
      expect(texts.first, isNot(contains('Rua 7')));
    });

    test('a instrução final localiza o AD VELAS antes da Rua 9, sem mandar '
        'alcançar a Rua 9', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final texts = textsOf(plan, label: 'AD VELAS');

      // O ponto escolhido é o do lado da Avenida I (PA0006, entre a Rua 9 e
      // a Rua 8 — trecho conferido na planta no gate do L2): chegando pela
      // Rua 8, ele é o ponto de aproximação mais barato do AD VELAS.
      expect(plan.path.last.id, adVelasAvenidaI);

      final ultima = texts.last;
      expect(ultima, contains('Avenida I'));
      expect(ultima, contains('AD VELAS'));
      // A etapa começa no cruzamento Rua 8 × Avenida I: não há cruzamento
      // atravessado antes do destino, então não há referência anterior...
      expect(ultima, isNot(contains('depois da')));
      // ...mas o limite posterior continua dito.
      expect(ultima, contains('antes da Rua 9'));

      // O visitante nunca é mandado até a Rua 9 — ela está além do destino.
      // Nenhuma formulação de alvo pode citá-la.
      expect(ultima, isNot(contains('até a Rua 9')));
      expect(ultima, isNot(contains('até o cruzamento com a Rua 9')));
      expect(ultima, isNot(contains('em direção à Rua 9')));
    });

    test('nenhuma instrução da rota promete metros, tempo ou lado do '
        'estande', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final texts = textsOf(plan, label: 'AD VELAS');

      for (final text in texts) {
        expect(text, isNot(contains('metro')));
        expect(text, isNot(contains('minuto')));
        expect(text, isNot(contains('km')));
        expect(text, isNot(contains('à sua esquerda')));
        expect(text, isNot(contains('à sua direita')));
        expect(text, isNot(contains('entrada')));
      }
    });

    test('o ponto de aproximação escolhido é o do plano, e a referência '
        'acompanha ele', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final instructions = generator.generate(plan).instructions;
      final ultima = instructions.last;

      // A instrução final descreve o approach que o roteador escolheu —
      // não "um approach do AD VELAS".
      expect(ultima.destinationNode!.id, plan.destinationNodeId);
      expect(plan.path.last.id, plan.destinationNodeId);

      // E a via da instrução é a via da última aresta realmente percorrida.
      expect(ultima.via, plan.edges.last.via);
      // As arestas da instrução são instâncias do próprio plano: o
      // multigrafo não é reconstruído por par de nós.
      for (final edge in ultima.segmentEdges) {
        expect(
          plan.edges.any((e) => identical(e, edge)),
          isTrue,
          reason: 'aresta reencontrada em vez de reaproveitada',
        );
      }
    });

    test('inspeção: imprime a rota do teste físico', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final texts = textsOf(plan, label: 'AD VELAS');

      // ignore: avoid_print
      print('\n=== 5L TREVISAN (Avenida L) -> AD VELAS ===');
      // ignore: avoid_print
      print('caminho: ${plan.path.map((n) => n.id).join(' -> ')}');
      for (var i = 0; i < texts.length; i++) {
        // ignore: avoid_print
        print('  ${i + 1}. ${texts[i]}');
      }
    });
  });

  group('Sentido oposto de aproximação', () {
    test('chegando ao AD VELAS pelo outro lado, a referência-limite troca '
        'de avenida', () {
      // Origem a oeste do destino na Rua 9: a aproximação passa a vir da
      // Avenida H, e o limite passa a ser a Avenida I — o espelho exato do
      // caso anterior.
      final plan = route('X|Rua 9|Avenida G', {adVelasRua9});
      final texts = textsOf(plan, label: 'AD VELAS');
      final ultima = texts.last;

      expect(ultima, contains('depois da Avenida H'));
      expect(ultima, contains('antes da Avenida I'));
      // E agora é a Avenida I que não pode ser alvo.
      expect(ultima, isNot(contains('até a Avenida I')));
      expect(ultima, isNot(contains('depois da Avenida I')));

      // ignore: avoid_print
      print('\n=== Rua 9 × Avenida G -> AD VELAS (sentido oposto) ===');
      for (final text in texts) {
        // ignore: avoid_print
        print('  $text');
      }
    });

    test('os dois sentidos produzem textos diferentes — a referência não é '
        'uma constante do destino', () {
      final aLeste = textsOf(
        route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI}),
        label: 'AD VELAS',
      ).last;
      final aOeste = textsOf(
        route('X|Rua 9|Avenida G', {adVelasRua9}),
        label: 'AD VELAS',
      ).last;

      expect(aLeste, isNot(aOeste));
    });
  });

  group('Rotas longas e várias mudanças de via', () {
    test('via única com muitos cruzamentos: a frase vai até o destino, sem '
        'listar os cruzamentos de passagem', () {
      // Extremos opostos da Rua 9: muitos cruzamentos no mesmo trecho.
      final plan = route('X|Rua 9|Avenida R', {'X|Rua 9|Avenida D'});
      final instructions = generator.generate(plan).instructions;

      expect(instructions, hasLength(1), reason: 'via única, uma instrução');
      final guidance = instructions.single.guidance!;
      expect(
        guidance.passedCrossings.length,
        greaterThan(3),
        reason: 'o trecho atravessa vários cruzamentos',
      );

      final texto = textsOf(plan, label: 'o destino').single;
      // Modelo por ponto de decisão (M3.2): a frase leva até o destino sem
      // listar os cruzamentos de passagem — legibilidade no celular. O
      // primeiro deles (antes, "em direção a…") não é mais citado.
      expect(texto, startsWith('Siga pela Rua 9 até o destino'));
      expect(texto.split('Avenida').length - 1, lessThanOrEqualTo(1));
      expect(
        texto,
        isNot(contains(guidance.passedCrossings.first.nameAlong('Rua 9'))),
        reason: 'cruzamento de passagem não entra na frase',
      );
    });

    test('várias mudanças de via: cada etapa termina no cruzamento do '
        'checkpoint seguinte', () {
      final plan = route('X|Rua 16|Avenida I', {'X|Rua 4|Avenida F'});
      final result = generator.generate(plan);
      final texts = textsOf(plan, label: 'o destino');

      expect(result.instructions.length, greaterThan(1));

      for (var i = 0; i < result.instructions.length - 1; i++) {
        final guidance = result.instructions[i].guidance!;
        // O fim da etapa i é exatamente o nó do checkpoint i+1 — o mesmo
        // que o botão "Cheguei aqui" confirma.
        expect(guidance.endNode.id, result.checkpoints[i + 1].node.id);

        final cruzamento = guidance.endCrossing;
        if (cruzamento != null) {
          expect(
            texts[i],
            contains(cruzamento.nameAlong(result.instructions[i].via)),
            reason: 'a etapa precisa dizer onde termina',
          );
        }
      }
    });
  });

  group('Casos em que não há referência a afirmar', () {
    test('destino antes do próximo cruzamento: sem referência anterior, mas '
        'ainda com o limite', () {
      // Saindo do cruzamento vizinho do AD VELAS, não há cruzamento
      // intermediário antes do destino.
      final plan = route('X|Rua 9|Avenida I', {adVelasRua9});
      final instructions = generator.generate(plan).instructions;
      final guidance = instructions.single.guidance!;

      expect(
        guidance.passedCrossings,
        isEmpty,
        reason: 'nenhum cruzamento entre a origem e o destino',
      );

      final texto = textsOf(plan, label: 'AD VELAS').single;
      expect(texto, contains('AD VELAS'));
      // Sem referência anterior, o texto não inventa uma...
      expect(texto, isNot(contains('depois da')));
      // ...mas o limite posterior continua honesto e útil.
      expect(texto, contains('antes da Avenida H'));
    });

    test('sem grafo, nenhuma referência posterior é afirmada', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      // `renderAll` sem grafo: a adjacência além do caminho é
      // desconhecida, então o limite simplesmente não aparece.
      final texts = renderer.renderAll(
        generator.generate(plan).instructions,
        destinationLabel: 'AD VELAS',
      );

      // Com grafo, esta rota termina "...AD VELAS, que fica antes da Rua 9".
      // Sem grafo, o limite posterior (Rua 9) não pode aparecer.
      expect(texts.last, contains('AD VELAS'));
      expect(
        texts.last,
        isNot(contains('Rua 9')),
        reason: 'sem grafo não há como saber o que vem depois do destino',
      );

      // A referência ANTERIOR vem do próprio caminho e sobrevive sem grafo:
      // Rua 9 × Avenida G -> AD VELAS (lado Rua 9) atravessa a Avenida H.
      final oposto = renderer.renderAll(
        generator
            .generate(route('X|Rua 9|Avenida G', {adVelasRua9}))
            .instructions,
        destinationLabel: 'AD VELAS',
      );
      expect(oposto.last, contains('depois da Avenida H'));
      expect(
        oposto.last,
        isNot(contains('Avenida I')),
        reason: 'sem grafo não há como saber o que vem depois do destino',
      );
    });

    test('rota de custo zero não produz instrução nem direção fictícia', () {
      final plan = route(adVelasRua9, {adVelasRua9});
      final result = generator.generate(plan);

      expect(plan.edges, isEmpty);
      expect(result.instructions, isEmpty);
      expect(result.checkpoints, hasLength(1));
      expect(textsOf(plan, label: 'AD VELAS'), isEmpty);
    });
  });

  group('Contrato de checkpoints preservado', () {
    test('as referências do texto NÃO viram checkpoints: N instruções e '
        'N+1 checkpoints', () {
      for (final caso in [
        (origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI}),
        ('X|Rua 9|Avenida R', {'X|Rua 9|Avenida D'}),
        ('X|Rua 16|Avenida I', {'X|Rua 4|Avenida F'}),
      ]) {
        final plan = route(caso.$1, caso.$2);
        final result = generator.generate(plan);

        expect(
          result.checkpoints,
          hasLength(result.instructions.length + 1),
          reason: '${caso.$1} -> ${caso.$2}',
        );

        // Cruzamentos citados no texto podem ser muitos; checkpoints não.
        final referenciasCitadas = result.instructions
            .expand((i) => i.guidance!.passedCrossings)
            .length;
        expect(
          result.checkpoints.length,
          lessThanOrEqualTo(referenciasCitadas + result.instructions.length + 1),
        );
        // Nenhum cruzamento apenas atravessado virou checkpoint.
        final idsDeCheckpoint = result.checkpoints.map((c) => c.node.id).toSet();
        for (final instruction in result.instructions) {
          final passados = instruction.guidance!.passedCrossings;
          for (final crossing in passados) {
            expect(
              idsDeCheckpoint.contains(crossing.node.id),
              isFalse,
              reason: '${crossing.node.id} é referência, não checkpoint',
            );
          }
        }
      }
    });
  });

  group('Multigrafo e identidade das arestas', () {
    test('arestas paralelas não são colapsadas: a guidance acompanha as '
        'arestas do plano', () {
      final plan = route(origem5lAvenidaL, {adVelasRua9, adVelasAvenidaI});
      final result = generator.generate(plan);

      final arestasDasInstrucoes =
          result.instructions.expand((i) => i.segmentEdges).toList();
      expect(arestasDasInstrucoes, hasLength(plan.edges.length));
      for (var i = 0; i < plan.edges.length; i++) {
        expect(
          identical(arestasDasInstrucoes[i], plan.edges[i]),
          isTrue,
          reason: 'a instrução precisa carregar a instância do plano',
        );
      }
    });

    test('caminho empatado: a orientação depende do caminho escolhido, não '
        'de um id de aresta', () {
      // A origem tem duas saídas de peso idêntico na Avenida L (Rua 11 e
      // Rua 10). Qualquer que seja a escolhida, a referência de sentido é o
      // primeiro cruzamento do caminho — nunca uma aresta arbitrária.
      //
      // Até o M3.2.3A a origem era a 5L (PA0208, Rua 8 / Rua 7, 80,5 e
      // 80,5); com a Rua 7 × Avenida L no corredor real (y 1869) o empate
      // deixou de existir (80,5 e 123,5). COMERCIAL CARVALHO & SANTORINI
      // (PA0047, 133,5 e 133,5) mantém a premissa, com um cruzamento
      // atravessado no primeiro trecho, como a 5L tinha.
      const origemEmpatada = 'P|PA0047'; // COMERCIAL CARVALHO, Avenida L
      final pesos = graph
          .edgesFrom(origemEmpatada)
          .where((e) => e.via == 'Avenida L')
          .map((e) => e.weight)
          .toList();
      expect(pesos, hasLength(2));
      expect(pesos.toSet(), hasLength(1), reason: 'as duas saídas empatam em peso');

      final plan = route(origemEmpatada, {adVelasRua9, adVelasAvenidaI});
      final guidance = generator.generate(plan).instructions.first.guidance!;
      final primeiroCruzamento = guidance.orientationCrossing;

      expect(primeiroCruzamento, isNotNull);
      expect(
        primeiroCruzamento!.node.id,
        plan.path[1].id,
        reason: 'a referência é o segundo nó do caminho, seja ele qual for',
      );
    });
  });

  group('Nomes de cruzamento', () {
    test('o cruzamento é citado pela via que o visitante ainda não está '
        'percorrendo', () {
      final plan = route('X|Rua 9|Avenida R', {'X|Rua 9|Avenida D'});
      final guidance = generator.generate(plan).instructions.single.guidance!;

      for (final crossing in guidance.passedCrossings) {
        expect(crossing.rua, 'Rua 9');
        // Andando pela Rua 9, o que identifica o cruzamento é a avenida.
        expect(crossing.nameAlong('Rua 9'), crossing.avenida);
        // Sem via de referência, o nome completo continua correto.
        expect(crossing.nameAlong(null), '${crossing.rua} × ${crossing.avenida}');
      }
    });

    test('nó que não é cruzamento não vira referência', () {
      expect(CrossingReferenceProbe.isCrossing(graph, adVelasRua9), isFalse);
      expect(
        CrossingReferenceProbe.isCrossing(graph, 'X|Rua 9|Avenida I'),
        isTrue,
      );
    });
  });

  group('Água e Café: destino em cima do cruzamento (finding de alta '
      'severidade)', () {
    const aguaECafe = 'I|POI003';
    const cruzamentoDoAgua = 'X|Rua 11|Avenida K';

    test('a base confirma a coincidência — e as arestas paralelas', () {
      final poi = graph.nodeById(aguaECafe)!;
      final cruz = graph.nodeById(cruzamentoDoAgua)!;

      // Mesma coordenada de domínio, exatamente.
      expect(poi.x, cruz.x);
      expect(poi.y, cruz.y);
      expect(
        classifySpatialRelation(
          destination: poi,
          reference: cruz,
          approachFrom: null,
        ),
        SpatialRelation.coincident,
      );

      // E o POI só tem esse vizinho, por duas arestas paralelas com vias
      // diferentes — multigrafo real.
      final vizinhos = graph
          .edgesFrom(aguaECafe)
          .map((e) => e.otherNode(aguaECafe))
          .toSet();
      expect(vizinhos, {cruzamentoDoAgua});
      expect(graph.edgesFrom(aguaECafe), hasLength(2));
      expect(
        graph.edgesFrom(aguaECafe).map((e) => e.via).toSet(),
        {'Rua 11', 'Avenida K'},
      );
      // O peso 1 dessas arestas é de cadastro, não medida — e nada na
      // redação o usa como distância.
      expect(graph.edgesFrom(aguaECafe).map((e) => e.weight).toSet(), {1.0});
    });

    test('chegando pela Rua 11, NUNCA diz "depois da Avenida K"', () {
      final plan = route('X|Rua 11|Avenida H', {aguaECafe});
      final texts = textsOf(plan, label: 'Água e Café');
      final ultima = texts.last;

      expect(
        ultima,
        isNot(contains('depois da Avenida K')),
        reason: 'o visitante não ultrapassa o cruzamento: ele chega nele',
      );
      expect(ultima, isNot(contains('depois da')));
      // A relação comprovada é a coincidência.
      expect(ultima, contains('no cruzamento com a Avenida K'));
      expect(ultima, contains('Água e Café'));

      // ignore: avoid_print
      print('\n=== Rua 11 × Avenida H -> Água e Café ===');
      // ignore: avoid_print
      print('caminho: ${plan.path.map((n) => n.id).join(' -> ')}');
      for (final texto in texts) {
        // ignore: avoid_print
        print('  $texto');
      }
    });

    test('o cruzamento coincidente também não vira limite posterior', () {
      final plan = route('X|Rua 11|Avenida H', {aguaECafe});
      final ultima = textsOf(plan, label: 'Água e Café').last;

      expect(ultima, isNot(contains('antes da')));
    });

    test('a guidance identifica o cruzamento, mas a relação espacial é '
        'coincidência — não precedência', () {
      final plan = route('X|Rua 11|Avenida H', {aguaECafe});
      final instruction = generator.generate(plan).instructions.last;
      final antes = instruction.guidance!.lastCrossingBeforeEnd;

      // Topologicamente o cruzamento antecede o destino...
      expect(antes, isNotNull);
      expect(antes!.node.id, cruzamentoDoAgua);
      // ...e ainda assim não há deslocamento a afirmar.
      expect(
        classifySpatialRelation(
          destination: instruction.destinationNode!,
          reference: antes.node,
          approachFrom: instruction.guidance!.approachFrom,
        ),
        SpatialRelation.coincident,
      );

      // O predecessor imediato é o próprio cruzamento coincidente, e por
      // isso não serve como origem de vetor. O recuo dentro do trecho
      // encontra o nó anterior, que é espacialmente distinto — é o que
      // permite decidir o que está adiante sem inventar direção.
      expect(instruction.guidance!.nodeBeforeEnd!.id, cruzamentoDoAgua);
      final approachFrom = instruction.guidance!.approachFrom;
      expect(approachFrom, isNotNull);
      expect(
        approachFrom!.id,
        isNot(cruzamentoDoAgua),
        reason: 'usar o predecessor imediato daria vetor nulo',
      );
      expect(approachFrom.id, 'X|Rua 11|Avenida J');
    });

    test('todos os 17 destinos coincidentes da base ficam livres de '
        '"depois"/"antes" do cruzamento em que estão', () {
      // Varredura da população inteira, não de um caso isolado.
      var verificados = 0;
      for (final node in graph.nodes) {
        for (final edge in graph.edgesFrom(node.id)) {
          final vizinho = graph.nodeById(edge.otherNode(node.id));
          if (vizinho == null) continue;
          if (vizinho.type != GraphNodeType.crossing) continue;
          final relacao = classifySpatialRelation(
            destination: node,
            reference: vizinho,
            approachFrom: null,
          );
          if (relacao != SpatialRelation.coincident) continue;
          if (node.type == GraphNodeType.crossing) continue;

          verificados++;
          // Nenhum deles pode ser classificado como "atrás" ou "à frente",
          // qualquer que seja o nó de aproximação informado.
          for (final outro in graph.nodes.take(5)) {
            expect(
              classifySpatialRelation(
                destination: node,
                reference: vizinho,
                approachFrom: outro,
              ),
              SpatialRelation.coincident,
              reason: '${node.id} coincide com ${vizinho.id}',
            );
          }
        }
      }
      expect(
        verificados,
        greaterThanOrEqualTo(17),
        reason: 'a base tem 17 pares destino/cruzamento coincidentes',
      );
    });
  });
}

/// Pequeno auxiliar de leitura: diz se um nó da base real seria aceito
/// como referência de cruzamento.
class CrossingReferenceProbe {
  const CrossingReferenceProbe._();

  static bool isCrossing(NavigableGraph graph, String nodeId) {
    final node = graph.nodeById(nodeId);
    return node != null &&
        node.type == GraphNodeType.crossing &&
        (node.rua?.isNotEmpty ?? false) &&
        (node.avenida?.isNotEmpty ?? false);
  }
}
