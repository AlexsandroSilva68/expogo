import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/catalog/place_search.dart';
import 'package:flutter_test/flutter_test.dart';

/// Busca global (F5.2): relevância, acento e só nome/endereço.
void main() {
  const bonatto = Place(
    id: 'expositor:EXP292',
    type: PlaceType.expositor,
    displayName: 'BONATTO PRESENTES',
    subtitle: 'Presentes',
    technicalId: 'EXP292',
    locationLabel: 'Cruzamento Rua 2 × Avenida D',
  );
  const bono = Place(
    id: 'expositor:EXP030',
    type: PlaceType.expositor,
    displayName: 'BONO HOME',
    technicalId: 'EXP030',
    locationLabel: 'Rua 6, no trecho entre Avenida N e Avenida O',
  );
  const emporio = Place(
    id: 'expositor:EXP060',
    type: PlaceType.expositor,
    displayName: 'EMPÓRIO DAS FLORES',
    technicalId: 'EXP060',
    locationLabel: 'Rua 7, no trecho entre Avenida C e Avenida D',
  );
  const carbono = Place(
    id: 'expositor:EXP900',
    type: PlaceType.expositor,
    displayName: 'CARBONO',
    technicalId: 'EXP900',
    locationLabel: 'Cruzamento Rua 11 × Avenida P',
  );
  const praca = Place(
    id: 'poi:POI002',
    type: PlaceType.poi,
    displayName: 'Praça de Alimentação',
    subtitle: 'FEIRA',
    technicalId: 'POI002',
    locationLabel: 'Rua 15, Rua 14 · Avenida H, Avenida I',
  );
  final rua9D = const Crossing(
    nodeId: 'X|Rua 9|Avenida D',
    rua: 'Rua 9',
    avenida: 'Avenida D',
  ).asOriginPlace;
  final rua10G = const Crossing(
    nodeId: 'X|Rua 10|Avenida G',
    rua: 'Rua 10',
    avenida: 'Avenida G',
  ).asOriginPlace;
  final todos = [carbono, praca, emporio, rua10G, bono, bonatto, rua9D];

  test('termo vazio (ou só espaço): nenhuma sugestão', () {
    expect(searchPlaces(todos, ''), isEmpty);
    expect(searchPlaces(todos, '   '), isEmpty);
  });

  test('início do nome antes de palavra, de parte do nome e de endereço', () {
    // "bon": BONATTO e BONO começam com o termo; CARBONO só contém.
    expect(searchPlaces(todos, 'bon'), [bonatto, bono, carbono]);
  });

  test('palavra do nome que começa com o termo vem antes de parte do nome',
      () {
    expect(searchPlaces(todos, 'flores'), [emporio]);
    expect(searchPlaces(todos, 'alim'), [praca]);
  });

  test('só o endereço casa: vem por último', () {
    // "Avenida D" está no nome do cruzamento e no endereço de BONATTO e
    // EMPÓRIO; o cruzamento vem primeiro.
    final r = searchPlaces(todos, 'avenida d');
    expect(r.first, rua9D);
    expect(r.toSet(), {rua9D, bonatto, emporio});
  });

  test('cruzamento por rua: "rua 9" não traz "Rua 10" pela metade do número',
      () {
    final r = searchPlaces(todos, 'rua 9');
    expect(r, [rua9D]);
  });

  test('ignora caixa e acento nos dois sentidos', () {
    expect(searchPlaces(todos, 'emporio'), [emporio]);
    expect(searchPlaces(todos, 'PRACA'), [praca]);
    expect(searchPlaces(todos, 'empório'), [emporio]);
  });

  test('nunca busca por id técnico, que o visitante não vê', () {
    expect(searchPlaces(todos, 'EXP292'), isEmpty);
    expect(searchPlaces(todos, 'POI002'), isEmpty);
    expect(searchPlaces(todos, 'X|Rua'), isEmpty);
  });

  test('ordem estável: alfabética dentro do mesmo nível; limite opcional', () {
    expect(searchPlaces(todos.reversed, 'bon'), [bonatto, bono, carbono]);
    expect(searchPlaces(todos, 'bon', limit: 2), [bonatto, bono]);
  });
}
