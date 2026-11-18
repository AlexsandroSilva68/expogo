import 'package:expogo/features/route/instruction_voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fala não soletra nomes de expositor em maiúsculas (achado no aparelho:
/// "DAYHOME" era lido letra por letra).
void main() {
  test('nomes em maiúsculas viram palavra; siglas curtas ficam', () {
    expect(
      speechFriendly('Vire à esquerda e siga pela Avenida M até DAYHOME. '
          'O stand fica à sua direita.'),
      'Vire à esquerda e siga pela Avenida M até Dayhome. '
      'O stand fica à sua direita.',
    );
    expect(speechFriendly('Siga até BONATTO PRESENTES'), 'Siga até Bonatto Presentes');
    expect(speechFriendly('Banheiro WC da ABC'), 'Banheiro WC da ABC');
    expect(speechFriendly('EMPÓRIO DAS FLORES'), 'Empório Das Flores');
    expect(speechFriendly('LAGUIOLE LA TOUR'), 'Laguiole La Tour');
    expect(speechFriendly('ABCasa Fair'), 'ABCasa Fair');
  });
}
