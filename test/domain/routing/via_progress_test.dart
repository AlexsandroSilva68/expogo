import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/domain/routing/via_progress.dart';

/// Semântica de contagem de mudanças de via, incluindo o tratamento de
/// `via == null` (conector sem via nomeada).
void main() {
  group('ViaProgress — primeira via nomeada', () {
    test('a primeira via nomeada não conta como mudança', () {
      final progress = ViaProgress.initial.advance('Rua A');

      expect(progress.changes, 0);
      expect(progress.lastNamedVia, 'Rua A');
    });

    test('null → Rua A não conta como mudança', () {
      // A aresta sem via não introduz via nomeada, então "Rua A" continua
      // sendo a primeira.
      final progress = ViaProgress.initial.advance(null).advance('Rua A');

      expect(progress.changes, 0);
      expect(progress.lastNamedVia, 'Rua A');
    });
  });

  group('ViaProgress — conector sem via (null)', () {
    test('atravessar null não incrementa a contagem', () {
      final progress = ViaProgress.initial.advance('Rua A').advance(null);

      expect(progress.changes, 0);
    });

    test('atravessar null não apaga a última via nomeada', () {
      final progress = ViaProgress.initial.advance('Rua A').advance(null);

      expect(
        progress.lastNamedVia,
        'Rua A',
        reason: 'se null zerasse a última via, a próxima via nomeada seria '
            'tratada como primeira e a mudança sumiria da contagem',
      );
    });

    test('Rua A → null → Rua B conta 1 mudança', () {
      final progress = ViaProgress.initial
          .advance('Rua A')
          .advance(null)
          .advance('Rua B');

      expect(progress.changes, 1);
      expect(progress.lastNamedVia, 'Rua B');
    });

    test('Rua A → null → Rua A não adiciona mudança', () {
      final progress = ViaProgress.initial
          .advance('Rua A')
          .advance(null)
          .advance('Rua A');

      expect(progress.changes, 0);
      expect(progress.lastNamedVia, 'Rua A');
    });

    test('vários conectores seguidos continuam sem contar', () {
      final progress = ViaProgress.initial
          .advance('Rua A')
          .advance(null)
          .advance(null)
          .advance(null);

      expect(progress.changes, 0);
      expect(progress.lastNamedVia, 'Rua A');
    });
  });

  group('ViaProgress — mudanças de via nomeada', () {
    test('permanecer na mesma via não conta', () {
      final progress =
          ViaProgress.initial.advance('Rua A').advance('Rua A').advance('Rua A');

      expect(progress.changes, 0);
    });

    test('cada via nomeada diferente conta uma mudança', () {
      final progress = ViaProgress.initial
          .advance('Rua A')
          .advance('Rua B')
          .advance('Rua C');

      expect(progress.changes, 2);
      expect(progress.lastNamedVia, 'Rua C');
    });

    test('voltar para uma via anterior também conta como mudança', () {
      final progress = ViaProgress.initial
          .advance('Rua A')
          .advance('Rua B')
          .advance('Rua A');

      expect(progress.changes, 2);
    });

    test('é imutável: advance devolve um novo valor', () {
      const inicial = ViaProgress.initial;
      final avancado = inicial.advance('Rua A');

      expect(inicial.lastNamedVia, isNull);
      expect(inicial.changes, 0);
      expect(avancado.lastNamedVia, 'Rua A');
      expect(identical(inicial, avancado), isFalse);
    });
  });

  group('namedViaSequence', () {
    test('ignora conectores e não repete vias consecutivas', () {
      final sequence =
          namedViaSequence(['Rua A', null, 'Rua A', 'Rua B', null, 'Rua B']);

      expect(sequence, ['Rua A', 'Rua B']);
    });

    test('a sequência é coerente com a contagem de mudanças', () {
      const vias = ['Rua A', null, 'Rua B', 'Rua B', 'Rua C'];

      var progress = ViaProgress.initial;
      for (final via in vias) {
        progress = progress.advance(via);
      }
      final sequence = namedViaSequence(vias);

      expect(sequence, ['Rua A', 'Rua B', 'Rua C']);
      expect(progress.changes, sequence.length - 1);
    });

    test('caminho só com conectores produz sequência vazia', () {
      expect(namedViaSequence([null, null]), isEmpty);
    });
  });
}
