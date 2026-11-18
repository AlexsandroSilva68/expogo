import 'package:expogo/domain/catalog/place.dart';
import 'package:expogo/domain/catalog/spoken_place_query.dart';
import 'package:flutter_test/flutter_test.dart';

/// Busca falada: o que o reconhecimento de voz devolve é associado aos
/// lugares da base, sem inventar nenhum.
void main() {
  Place exp(String id, String name) => Place(
        id: 'expositor:$id',
        type: PlaceType.expositor,
        displayName: name,
        technicalId: id,
      );
  Place cruz(String rua, String av) => Place(
        id: 'cruzamento:X|$rua|$av',
        type: PlaceType.crossing,
        displayName: '$rua × $av',
        technicalId: 'X|$rua|$av',
      );
  const wc = Place(
    id: 'wc:WC001',
    type: PlaceType.wc,
    displayName: 'Banheiro — Rua 16 / Avenida Q',
    technicalId: 'WC001',
  );

  final places = [
    exp('EXP1', 'DANI DECORAÇÕES'),
    exp('EXP2', 'BONATTO PRESENTES'),
    exp('EXP3', 'EMPÓRIO DAS FLORES'),
    exp('EXP4', 'LAGUIOLE LA TOUR'),
    cruz('Rua 5', 'Avenida L'),
    cruz('Rua 5', 'Avenida K'),
    cruz('Rua 15', 'Avenida H'),
    wc,
  ];

  List<String> names(String spoken) =>
      [for (final p in matchSpokenPlaces(places, spoken)) p.displayName];

  group('spokenToQuery', () {
    test('números por extenso depois de "rua" e letras depois de "avenida"', () {
      expect(spokenToQuery('Rua cinco com avenida éle'), 'rua 5 com avenida l');
      expect(spokenToQuery('rua quinze e avenida agá'), 'rua 15 e avenida h');
      expect(spokenToQuery('av jota'), 'avenida j');
    });

    test('tira as expressões de abertura', () {
      expect(spokenToQuery('Estou em frente ao Bonatto'), 'bonatto');
      expect(spokenToQuery('eu estou perto da Dani Decorações'), 'dani decoracoes');
      expect(spokenToQuery('quero ir para o banheiro'), 'banheiro');
    });

    test('não troca número fora de "rua" nem letra fora de "avenida"', () {
      expect(spokenToQuery('cinco estrelas'), 'cinco estrelas');
      expect(spokenToQuery('ele mesmo'), 'ele mesmo');
    });
  });

  group('matchSpokenPlaces', () {
    test('cruzamento falado vem primeiro', () {
      expect(names('estou na rua cinco com avenida éle').first, 'Rua 5 × Avenida L');
      expect(names('rua 5 avenida L').first, 'Rua 5 × Avenida L');
    });

    test('só a rua: os cruzamentos dela', () {
      expect(names('rua cinco'), ['Rua 5 × Avenida K', 'Rua 5 × Avenida L']);
    });

    test('nome com erro pequeno do reconhecimento (singular, letra trocada)', () {
      expect(names('dani decoração'), ['DANI DECORAÇÕES']);
      expect(names('laguiole la tur'), ['LAGUIOLE LA TOUR']);
      expect(names('em frente ao bonato'), ['BONATTO PRESENTES']);
    });

    test('frase de abertura + nome exato', () {
      expect(names('estou perto do empório das flores'), ['EMPÓRIO DAS FLORES']);
      expect(names('banheiro'), ['Banheiro — Rua 16 / Avenida Q']);
    });

    test('nada parecido: nenhuma sugestão inventada', () {
      expect(names('xyz qualquer coisa'), isEmpty);
      expect(names(''), isEmpty);
    });
  });
}
