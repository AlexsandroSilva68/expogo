import 'dart:convert';
import 'dart:io';

import 'package:expogo/data/user/user_database_marker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// F5.3.2C — marcador de instalação. Só pastas temporárias exclusivas.
void main() {
  late Directory directory;
  late InstallationMarkerStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('expogo_marker_');
    store = InstallationMarkerStore(p.join(directory.path, 'expogo_preparacao'));
  });
  tearDown(() async => directory.delete(recursive: true));

  InstallationMarker marker({
    MarkerState estado = MarkerState.preparando,
    MarkerOrigin origem = MarkerOrigin.migracao,
    String? s0 = 'ab12000000000000000000000000000000000000000000000000000000000000',
    int tentativas = 1,
    int interrupcoes = 0,
    MarkerAttemptResult resultado = MarkerAttemptResult.emAndamento,
  }) => InstallationMarker(
    estado: estado,
    origem: origem,
    s0: origem == MarkerOrigin.migracao ? s0 : null,
    tentativas: tentativas,
    interrupcoesSeguidas: interrupcoes,
    ultimoResultado: resultado,
    atualizadoEm: '2026-11-02T12:00:00.000Z',
  );

  Map<String, Object?> json(InstallationMarker m) =>
      jsonDecode(utf8.decode(m.encode())) as Map<String, Object?>;

  List<int> bytesOf(Map<String, Object?> m) => utf8.encode(jsonEncode(m));

  group('formato', () {
    test('codificação canônica e ida e volta', () {
      final m = marker();
      expect(
        utf8.decode(m.encode()),
        '{"formato":1,"estado":"preparando","origem":"migracao",'
        '"s0":"ab12000000000000000000000000000000000000000000000000000000000000",'
        '"tentativas":1,"interrupcoesSeguidas":0,'
        '"ultimoResultado":"emAndamento","migrador":1,'
        '"atualizadoEm":"2026-11-02T12:00:00.000Z"}',
      );
      final back = InstallationMarker.decode(m.encode());
      expect(back.encode(), m.encode());
    });

    test('nenhum dado do visitante: só as chaves do protocolo', () {
      expect(json(marker()).keys.toSet(), {
        'formato', 'estado', 'origem', 's0', 'tentativas',
        'interrupcoesSeguidas', 'ultimoResultado', 'migrador', 'atualizadoEm',
      });
    });

    final invalidos = <String, List<int> Function()>{
      'JSON quebrado': () => utf8.encode('{"formato":1'),
      'UTF-8 inválido': () => [0xff, 0xfe],
      'raiz lista': () => utf8.encode('[]'),
      'chave a mais': () => bytesOf({...json(marker()), 'extra': 1}),
      'chave a menos': () => bytesOf(json(marker())..remove('migrador')),
      'formato 2': () => bytesOf({...json(marker()), 'formato': 2}),
      'tentativas texto': () => bytesOf({...json(marker()), 'tentativas': '1'}),
      'tentativas real': () => bytesOf({...json(marker()), 'tentativas': 1.0}),
      'estado desconhecido': () => bytesOf({...json(marker()), 'estado': 'x'}),
      's0 fora do formato': () => bytesOf({...json(marker()), 's0': 'AB'}),
      's0 na criação nova': () => bytesOf({
        ...json(marker(origem: MarkerOrigin.nova)),
        's0': 'a' * 64,
      }),
      'pronto com emAndamento': () =>
          bytesOf({...json(marker()), 'estado': 'pronto'}),
      'preparando com concluida': () =>
          bytesOf({...json(marker()), 'ultimoResultado': 'concluida'}),
      'reconstituido em preparação': () => bytesOf({
        ...json(marker(origem: MarkerOrigin.nova)),
        'origem': 'reconstituido',
      }),
      'mais interrupções que tentativas': () =>
          bytesOf({...json(marker()), 'interrupcoesSeguidas': 2}),
      'data sem fuso UTC': () =>
          bytesOf({...json(marker()), 'atualizadoEm': '2026-11-02T12:00:00'}),
      'forma não canônica (espaços)': () => utf8.encode(
        const JsonEncoder.withIndent(' ').convert(json(marker())),
      ),
      'grande demais': () => List.filled(InstallationMarker.maxBytes + 1, 32),
    };
    invalidos.forEach((caso, bytes) {
      test('recusa: $caso', () {
        expect(
          () => InstallationMarker.decode(bytes()),
          throwsA(isA<InstallationMarkerFormatException>()),
        );
      });
    });
  });

  group('leitura e gravação', () {
    test('ausente → grava, relê e confere', () async {
      expect(await store.read(), isA<MarkerAbsent>());
      final r = await store.write(marker(), expected: const MarkerAbsent());
      expect(r, isA<MarkerWritten>());
      final read = await store.read();
      expect(read, isA<MarkerValid>());
      expect((read as MarkerValid).bytes, marker().encode());
      // Nenhum temporário sobra numa gravação bem-sucedida.
      expect(
        Directory(store.directory).listSync().map((e) => p.basename(e.path)),
        [InstallationMarkerStore.fileName],
      );
    });

    test('troca condicional: só sobre o marcador esperado', () async {
      await store.write(marker(), expected: const MarkerAbsent());
      final current = await store.read() as MarkerValid;
      // Esperado "ausente", mas há marcador: conflito, nada muda.
      expect(
        await store.write(marker(tentativas: 2), expected: const MarkerAbsent()),
        isA<MarkerConflict>(),
      );
      expect((await store.read() as MarkerValid).bytes, current.bytes);
      // Com o esperado certo, grava.
      expect(
        await store.write(marker(tentativas: 2), expected: current),
        isA<MarkerWritten>(),
      );
      expect((await store.read() as MarkerValid).marker.tentativas, 2);
      // O esperado antigo já não vale.
      expect(
        await store.write(marker(tentativas: 3), expected: current),
        isA<MarkerConflict>(),
      );
    });

    test('marcador inválido nunca é sobrescrito', () async {
      await Directory(store.directory).create(recursive: true);
      final file = File(store.path);
      await file.writeAsString('{"formato":1,"lixo":true}');
      final original = await file.readAsBytes();
      final read = await store.read();
      expect(read, isA<MarkerInvalid>());
      for (final expected in [read, const MarkerAbsent()]) {
        expect(
          await store.write(marker(), expected: expected),
          isA<MarkerConflict>(),
        );
      }
      expect(await file.readAsBytes(), original);
    });

    test('diretório no lugar do marcador → inválido, intocado', () async {
      await Directory(store.path).create(recursive: true);
      expect(await store.read(), isA<MarkerInvalid>());
      expect(
        await store.write(marker(), expected: const MarkerAbsent()),
        isA<MarkerConflict>(),
      );
      expect(await Directory(store.path).exists(), isTrue);
    });

    test('temporários de uma gravação interrompida não afetam a leitura', () async {
      await store.write(marker(), expected: const MarkerAbsent());
      final leftover = File('${store.path}.123.tmp');
      await leftover.writeAsString('parcial');
      final read = await store.read();
      expect(read, isA<MarkerValid>());
      expect(
        await store.write(marker(tentativas: 2), expected: read),
        isA<MarkerWritten>(),
      );
      // O temporário alheio não é apagado.
      expect(await leftover.readAsString(), 'parcial');
    });

    test('pasta do marcador é arquivo → falha controlada', () async {
      await File(store.directory).writeAsString('não é pasta');
      expect(await store.read(), isNot(isA<MarkerValid>()));
      final r = await store.write(marker(), expected: const MarkerAbsent());
      expect(r, isNot(isA<MarkerWritten>()));
      expect(await File(store.directory).readAsString(), 'não é pasta');
    });
  });
}
