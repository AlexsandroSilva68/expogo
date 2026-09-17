import 'package:expogo/domain/catalog/place.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Place — identidade', () {
    test('identidade independe do nome exibível: mesmo displayName, id '
        'diferente, lugares diferentes', () {
      const a = Place(
        id: 'wc:WC001',
        type: PlaceType.wc,
        displayName: 'Banheiro — Rua 16 / Avenida K (oeste)',
        technicalId: 'WC001',
      );
      const b = Place(
        id: 'wc:WC002',
        type: PlaceType.wc,
        displayName: 'Banheiro — Rua 16 / Avenida K (oeste)',
        technicalId: 'WC002',
      );

      expect(a.displayName, b.displayName);
      expect(a, isNot(b));
      expect(a.id, isNot(b.id));
    });

    test('== e hashCode dependem só de id, nunca de displayName/subtitle', () {
      const a = Place(
        id: 'expositor:EXP001',
        type: PlaceType.expositor,
        displayName: '3UD PLASTIC',
        subtitle: 'Utilidades',
        technicalId: 'EXP001',
      );
      const mesmoId = Place(
        id: 'expositor:EXP001',
        type: PlaceType.expositor,
        displayName: 'nome diferente só para provar o ponto',
        subtitle: null,
        technicalId: 'EXP001',
      );

      expect(a, mesmoId);
      expect(a.hashCode, mesmoId.hashCode);
    });
  });
}
