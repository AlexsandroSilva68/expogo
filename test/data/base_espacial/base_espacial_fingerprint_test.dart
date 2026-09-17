import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes do fingerprint de freshness do dataset (fechamento da Fase 4.1).
///
/// Exercitam apenas `BaseEspacialLoader.fingerprintOf` — a função pura que
/// combina nome + tamanho + bytes de cada CSV antes do SHA-256 — sem tocar
/// em `rootBundle`/asset bundle nenhum. O caminho que lê os assets reais
/// (`computeAssetsFingerprint`) é exercitado indiretamente pelos testes de
/// boot em `test/app/navigation_session_controller_test.dart` e
/// `test/widget_test.dart`.
void main() {
  group('BaseEspacialLoader.fingerprintOf', () {
    test('determinístico: o mesmo conjunto de arquivos produz sempre o mesmo '
        'fingerprint', () {
      final files = [
        ('nos.csv', 'id,tipo\nN1,CRUZAMENTO\n'.codeUnits),
        ('arestas.csv', 'id,origem,destino,peso\nE1,N1,N2,1.0\n'.codeUnits),
      ];

      final a = BaseEspacialLoader.fingerprintOf(files);
      final b = BaseEspacialLoader.fingerprintOf(files);

      expect(a, b);
    });

    test('sensível: alterar um único byte de um dos arquivos muda o '
        'fingerprint', () {
      final original = [
        ('nos.csv', 'id,tipo\nN1,CRUZAMENTO\n'.codeUnits),
        ('arestas.csv', 'id,origem,destino,peso\nE1,N1,N2,1.0\n'.codeUnits),
      ];
      final alterado = [
        ('nos.csv', 'id,tipo\nN1,CRUZAMENTO\n'.codeUnits),
        // peso 1.0 -> 1.1: um único caractere diferente no segundo CSV.
        ('arestas.csv', 'id,origem,destino,peso\nE1,N1,N2,1.1\n'.codeUnits),
      ];

      expect(
        BaseEspacialLoader.fingerprintOf(original),
        isNot(BaseEspacialLoader.fingerprintOf(alterado)),
      );
    });

    test('concatenação inequívoca: dividir os mesmos bytes totais de forma '
        'diferente entre arquivos produz fingerprints diferentes', () {
      // Sem o tamanho embutido em cada entrada, "ab" + "cd" e "a" + "bcd"
      // produziriam exatamente a mesma sequência de bytes de entrada.
      final a = [('f1', 'ab'.codeUnits), ('f2', 'cd'.codeUnits)];
      final b = [('f1', 'a'.codeUnits), ('f2', 'bcd'.codeUnits)];

      expect(
        BaseEspacialLoader.fingerprintOf(a),
        isNot(BaseEspacialLoader.fingerprintOf(b)),
      );
    });

    test('formato: string hexadecimal de 64 caracteres (SHA-256)', () {
      final fingerprint = BaseEspacialLoader.fingerprintOf([
        ('nos.csv', 'id,tipo\nN1,CRUZAMENTO\n'.codeUnits),
      ]);

      expect(fingerprint, hasLength(64));
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(fingerprint), isTrue);
    });
  });
}
