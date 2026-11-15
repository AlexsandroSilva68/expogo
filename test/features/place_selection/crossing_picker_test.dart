import 'package:expogo/domain/catalog/crossing.dart';
import 'package:expogo/features/place_selection/crossing_picker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Agrupamento da escolha em duas etapas: por rua (como vem do catálogo) ou
/// por avenida, sempre só com os pares que existem.
void main() {
  const r2a = Crossing(nodeId: 'X|Rua 2|Avenida A', rua: 'Rua 2', avenida: 'Avenida A');
  const r2b = Crossing(nodeId: 'X|Rua 2|Avenida B', rua: 'Rua 2', avenida: 'Avenida B');
  const r10a = Crossing(nodeId: 'X|Rua 10|Avenida A', rua: 'Rua 10', avenida: 'Avenida A');
  final byRua = {
    'Rua 2': [r2a, r2b],
    'Rua 10': [r10a],
  };

  test('por rua: ruas em ordem natural, avenidas em ordem', () {
    final g = crossingsByVia(byRua, ViaKind.rua);
    expect(g.keys, ['Rua 2', 'Rua 10']);
    expect(g['Rua 2']!.map((c) => c.avenida), ['Avenida A', 'Avenida B']);
  });

  test('por avenida: cada avenida só com as ruas que a cruzam, em ordem '
      'natural', () {
    final g = crossingsByVia(byRua, ViaKind.avenida);
    expect(g.keys, ['Avenida A', 'Avenida B']);
    expect(g['Avenida A']!.map((c) => c.rua), ['Rua 2', 'Rua 10']);
    expect(g['Avenida B']!.map((c) => c.rua), ['Rua 2']);
    // Nada inventado: o total de cruzamentos é o mesmo.
    expect(g.values.expand((l) => l).length, 3);
  });
}
