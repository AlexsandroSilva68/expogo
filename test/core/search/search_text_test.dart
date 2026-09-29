import 'package:expogo/core/search/search_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Normalização de busca (Fase 4.6A.1).
///
/// A auditoria depois do teste físico mostrou que a busca comparava
/// `toLowerCase().contains(...)` cru, então acento era obrigatório —
/// "agua" não encontrava "ÁGUA" e "praca" não encontrava "Praça".
///
/// Os nomes usados aqui são os que existem de verdade no catálogo da
/// ABCasa: `Praça de Alimentação` (com acento) e `AGUA E CAFÉ ABCasa Fair`
/// (com "AGUA" sem acento e "CAFÉ" com). É justamente essa mistura que
/// impede exigir uma grafia do visitante.
void main() {
  group('normalizeForSearch', () {
    test('minúsculas e sem acento', () {
      expect(normalizeForSearch('ÁGUA'), 'agua');
      expect(normalizeForSearch('água'), 'agua');
      expect(normalizeForSearch('Praça de Alimentação'), 'praca de alimentacao');
      expect(normalizeForSearch('São João'), 'sao joao');
    });

    test('remove espaço das pontas, mas não do meio', () {
      expect(normalizeForSearch('  Rua 11  '), 'rua 11');
    });

    test('texto sem acento passa inalterado a não ser pela caixa', () {
      expect(normalizeForSearch('ZEEK'), 'zeek');
      expect(normalizeForSearch('X|Rua 11|Avenida Q'), 'x|rua 11|avenida q');
    });
  });

  group('matchesSearch', () {
    test('as quatro grafias de "água" encontram o nome acentuado', () {
      for (final query in ['AGUA', 'ÁGUA', 'agua', 'água']) {
        expect(
          matchesSearch('Praça da Água', query),
          isTrue,
          reason: 'consulta "$query"',
        );
      }
    });

    test('e encontram também o nome cadastrado sem acento', () {
      for (final query in ['AGUA', 'ÁGUA', 'agua', 'água']) {
        expect(
          matchesSearch('AGUA E CAFÉ ABCasa Fair', query),
          isTrue,
          reason: 'consulta "$query"',
        );
      }
    });

    test('"praca" encontra "Praça de Alimentação"', () {
      expect(matchesSearch('Praça de Alimentação', 'praca'), isTrue);
      expect(matchesSearch('Praça de Alimentação', 'PRAÇA'), isTrue);
      expect(matchesSearch('Praça de Alimentação', 'alimentacao'), isTrue);
    });

    test('consulta vazia é "sem filtro", não "nada encontrado"', () {
      expect(matchesSearch('ZEEK', ''), isTrue);
      expect(matchesSearch('ZEEK', '   '), isTrue);
    });

    test('não casa o que realmente não está no texto', () {
      expect(matchesSearch('ZEEK', 'agua'), isFalse);
      expect(matchesSearch('Praça de Alimentação', 'zeek'), isFalse);
    });

    test('campo ausente não casa — mas também não quebra', () {
      expect(matchesSearch(null, 'zeek'), isFalse);
      expect(matchesSearch(null, ''), isTrue);
    });
  });

  group('matchesAnySearch', () {
    test('casa em qualquer um dos campos', () {
      expect(matchesAnySearch(['ZEEK', 'Utilidades'], 'utilidades'), isTrue);
      expect(matchesAnySearch(['ZEEK', 'Utilidades'], 'zeek'), isTrue);
      expect(matchesAnySearch(['ZEEK', null], 'zeek'), isTrue);
    });

    test('não casa quando nenhum campo contém a consulta', () {
      expect(matchesAnySearch(['ZEEK', 'Utilidades'], 'decoracao'), isFalse);
      expect(matchesAnySearch([null, null], 'zeek'), isFalse);
    });

    test('consulta vazia casa mesmo com todos os campos nulos', () {
      expect(matchesAnySearch([null, null], ''), isTrue);
    });
  });
}
