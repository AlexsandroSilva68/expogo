import 'dart:async';
import 'dart:io';

import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Dados pessoais do visitante num SQLite próprio — separado da base
/// espacial — e persistentes entre aberturas do app.
void main() {
  setUpAll(sqfliteFfiInit);

  const cincoL = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP094',
    name: '5L TREVISAN',
    category: 'Decoração',
  );
  const bestKaza = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP198',
    name: 'BEST KAZA',
  );
  const bonatto = SavedPlace(
    kind: SavedPlaceKind.expositor,
    id: 'EXP292',
    name: 'BONATTO PRESENTES',
  );
  const praca = SavedPlace(
    kind: SavedPlaceKind.poi,
    id: 'POI002',
    name: 'Praça de Alimentação',
  );

  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_usuario_');
    path = p.join(dir.path, MinhaFeiraStore.fileName);
  });
  tearDown(() async {
    // Roda depois do fechamento dos bancos (tearDowns em ordem inversa).
    await dir.delete(recursive: true);
  });

  final abertos = <MinhaFeiraStore>[];
  tearDown(() async {
    for (final s in abertos) {
      await s.close();
    }
    abertos.clear();
  });

  Future<MinhaFeiraStore> abrir() async {
    final store = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(path),
    );
    await store.load();
    abertos.add(store);
    return store;
  }

  test('favoritos: expositores e pontos de interesse, alternando', () async {
    final s = await abrir();
    expect(s.isLoaded, isTrue);
    await s.toggleFavorite(cincoL);
    await s.toggleFavorite(praca);
    expect(s.favorites.map((f) => f.id), ['EXP094', 'POI002']);
    expect(s.isFavorite(SavedPlaceKind.poi, 'POI002'), isTrue);
    await s.toggleFavorite(cincoL);
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isFalse);
  });

  test('visitas: planejar, reordenar, marcar visitado — favoritar é outra '
      'coisa', () async {
    final s = await abrir();
    await s.addVisit(cincoL);
    await s.addVisit(bestKaza);
    await s.addVisit(bonatto);
    await s.addVisit(cincoL); // repetido: ignorado
    expect(s.planned.map((v) => v.place.id), ['EXP094', 'EXP198', 'EXP292']);
    expect(s.favorites, isEmpty, reason: 'planejar não favorita');

    await s.reorderPlanned(2, 0); // BONATTO para o topo
    expect(s.planned.map((v) => v.place.id), ['EXP292', 'EXP094', 'EXP198']);

    await s.setVisited('EXP094', true);
    expect(s.planned.map((v) => v.place.id), ['EXP292', 'EXP198']);
    expect(s.visited.map((v) => v.place.id), ['EXP094']);

    await s.removeVisit('EXP198');
    expect(s.planned.map((v) => v.place.id), ['EXP292']);
  });

  test(
    'gastos: orçamento, gasto em expositor real e em categoria livre',
    () async {
      final s = await abrir();
      await s.setBudget(50000);
      await s.addExpense(valueCents: 8000, expositor: cincoL);
      await s.addExpense(valueCents: 6500, expositor: bestKaza);
      await s.addExpense(valueCents: 3500, description: 'Alimentação');
      expect(s.spentCents, 18000);
      expect(s.budgetCents! - s.spentCents, 32000);
      expect(
        s.expenses.where((e) => e.expositor?.id == 'EXP094'),
        hasLength(1),
      );
      expect(
        s.expenses.where((e) => e.description == 'Alimentação'),
        hasLength(1),
      );

      await s.removeExpense(
        s.expenses.firstWhere((e) => e.expositor == null).id,
      );
      expect(s.spentCents, 14500);
    },
  );

  test('tudo persiste ao reabrir o aplicativo', () async {
    final a = await abrir();
    await a.toggleFavorite(cincoL);
    await a.addVisit(bestKaza);
    await a.setBudget(50000);
    await a.addExpense(valueCents: 8000, expositor: cincoL);
    await a.setVoiceGuidance(true);
    await a.close();

    final b = await abrir();
    expect(b.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    expect(b.planned.single.place.id, 'EXP198');
    expect(b.budgetCents, 50000);
    expect(b.spentCents, 8000);
    expect(b.voiceGuidance, isTrue);
  });

  test('velocidade da voz e vibração: padrão normal e ligada; persistem', () async {
    final a = await abrir();
    expect(a.voiceSpeed, VoiceSpeed.normal);
    expect(a.vibrateOnConfirm, isTrue);
    await a.setVoiceSpeed(VoiceSpeed.lenta);
    await a.setVibrateOnConfirm(false);
    expect(a.voiceSpeed, VoiceSpeed.lenta);
    await a.close();

    final b = await abrir();
    expect(b.voiceSpeed, VoiceSpeed.lenta);
    expect(b.vibrateOnConfirm, isFalse);
  });

  // ---------------------------------------------------------------------
  // F02 — gravações concorrentes: decisão, banco e estado coerentes.
  // ---------------------------------------------------------------------

  /// O que está gravado no arquivo, lido por outra conexão.
  Future<List<Map<String, Object?>>> noBanco(String sql) async {
    // Conexão própria: a padrão é compartilhada com o store, e fechá-la
    // fecharia o banco dele.
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
    );
    try {
      return await db.rawQuery(sql);
    } finally {
      await db.close();
    }
  }

  test('F02: dois toques concorrentes no mesmo favorito — sem erro de '
      'chave; liga e desliga, banco e estado iguais', () async {
    final s = await abrir();
    await Future.wait([s.toggleFavorite(cincoL), s.toggleFavorite(cincoL)]);
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isFalse);
    expect(await noBanco('SELECT id FROM favoritos'), isEmpty);

    await Future.wait([
      s.toggleFavorite(cincoL),
      s.toggleFavorite(praca),
      s.toggleFavorite(cincoL),
      s.toggleFavorite(cincoL),
    ]);
    // Liga, (praça), desliga, liga: o 5L foi favoritado por último.
    expect(s.favorites.map((f) => f.id), ['POI002', 'EXP094']);
    expect(
      (await noBanco('SELECT id FROM favoritos ORDER BY id'))
          .map((r) => r['id']),
      ['EXP094', 'POI002'],
    );
  });

  test('F02: duas visitas concorrentes (inclusive repetida) — uma linha por '
      'expositor, posições distintas', () async {
    final s = await abrir();
    await Future.wait([
      s.addVisit(cincoL),
      s.addVisit(cincoL),
      s.addVisit(bestKaza),
    ]);
    expect(s.planned.map((v) => v.place.id), ['EXP094', 'EXP198']);
    final linhas = await noBanco(
      'SELECT id_expositor, ordem FROM visitas ORDER BY ordem',
    );
    expect(linhas.map((r) => r['id_expositor']), ['EXP094', 'EXP198']);
    expect(linhas.map((r) => r['ordem']).toSet(), hasLength(2));
  });

  test('F02: adicionar e remover concorrentes valem na ordem pedida', () async {
    final s = await abrir();
    await Future.wait([s.addVisit(bonatto), s.removeVisit('EXP292')]);
    expect(s.isInVisits('EXP292'), isFalse);
    expect(await noBanco('SELECT * FROM visitas'), isEmpty);

    await Future.wait([
      s.addVisit(bonatto),
      s.removeVisit('EXP292'),
      s.addVisit(bonatto),
    ]);
    expect(s.planned.map((v) => v.place.id), ['EXP292']);
    expect(await noBanco('SELECT * FROM visitas'), hasLength(1));
  });

  test('N03: uma gravação que falha DENTRO da fila volta com erro para quem '
      'a pediu, e a seguinte grava de verdade', () async {
    final s = await abrir();
    // O banco real passa a recusar um gasto específico: um gatilho criado
    // por outra conexão. Nada muda no código de produção — o valor é
    // válido e passa pela validação; a recusa acontece no INSERT, já
    // dentro da fila.
    final admin = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await admin.execute('''
      CREATE TRIGGER falha_simulada BEFORE INSERT ON gastos
      WHEN NEW.descricao = 'FALHA'
      BEGIN SELECT RAISE(ABORT, 'falha simulada'); END''');
    await admin.close();

    final primeira = s.addExpense(valueCents: 100, description: 'FALHA');
    final segunda = s.addExpense(valueCents: 1234, description: 'Café');

    // MinhaFeiraWriteException só nasce dentro da fila, em volta do erro
    // que o banco devolveu na ação enfileirada.
    await expectLater(
      primeira,
      throwsA(
        isA<MinhaFeiraWriteException>().having(
          (e) => e.cause,
          'cause',
          isA<DatabaseException>(),
        ),
      ),
    );
    await segunda; // a fila não ficou envenenada
    await s.toggleFavorite(cincoL);

    expect(s.expenses.map((e) => e.description), ['Café']);
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    final gastos = await noBanco(
      'SELECT descricao, valor_centavos FROM gastos',
    );
    expect(gastos, [
      {'descricao': 'Café', 'valor_centavos': 1234},
    ]);
    expect(await noBanco('SELECT id FROM favoritos'), hasLength(1));
  });

  // ---------------------------------------------------------------------
  // F03 — ordem das visitas depois de remoções.
  // ---------------------------------------------------------------------

  SavedPlace exp(String id) =>
      SavedPlace(kind: SavedPlaceKind.expositor, id: id, name: 'Expositor $id');

  test('F03: A/B/C/D, remove A e B, inclui E → C/D/E (E depois da maior '
      'posição); reordenar, remover, incluir e reabrir', () async {
    final s = await abrir();
    for (final id in ['A', 'B', 'C', 'D']) {
      await s.addVisit(exp(id));
    }
    await s.removeVisit('A');
    await s.removeVisit('B');
    await s.addVisit(exp('E'));
    expect(s.planned.map((v) => v.place.id), ['C', 'D', 'E']);
    expect(
      (await noBanco('SELECT ordem FROM visitas ORDER BY ordem'))
          .map((r) => r['ordem'])
          .toSet(),
      hasLength(3),
      reason: 'nenhuma posição repetida',
    );

    // Reordenar: E para o topo; depois remover o do meio e incluir F.
    await s.reorderPlanned(2, 0);
    expect(s.planned.map((v) => v.place.id), ['E', 'C', 'D']);
    await s.removeVisit('C');
    await s.addVisit(exp('F'));
    expect(s.planned.map((v) => v.place.id), ['E', 'D', 'F']);

    // Um visitado no meio: o novo continua no fim de tudo.
    await s.setVisited('D', true);
    await s.addVisit(exp('G'));
    expect(s.planned.map((v) => v.place.id), ['E', 'F', 'G']);
    expect(s.visited.map((v) => v.place.id), ['D']);
    await s.close();

    final b = await abrir();
    expect(b.planned.map((v) => v.place.id), ['E', 'F', 'G']);
    expect(b.visited.map((v) => v.place.id), ['D']);
  });

  // ---------------------------------------------------------------------
  // F05 — validação monetária.
  // ---------------------------------------------------------------------

  test('F05: parseBrl recusa NaN, infinito, negativo, zero e o que vira 0 '
      'centavo', () {
    for (final invalido in [
      'NaN',
      'Infinity',
      '-Infinity',
      '1e400',
      '-5',
      '-0,50',
      '0',
      '0,00',
      '0,001',
      '0,004',
      '0.001',
    ]) {
      expect(parseBrl(invalido), isNull, reason: invalido);
    }
    expect(parseBrl('80'), 8000);
    expect(parseBrl('12,34'), 1234);
    expect(parseBrl('0,01'), 1);
    expect(parseBrl(r'R$ 1.234,56'), 123456);
  });

  test('F05: o store recusa centavos não positivos sem gravar; o valor '
      'válido persiste em centavos', () async {
    final s = await abrir();
    await expectLater(
      s.addExpense(valueCents: 0, description: 'x'),
      throwsArgumentError,
    );
    await expectLater(
      s.addExpense(valueCents: -100, description: 'x'),
      throwsArgumentError,
    );
    await expectLater(s.setBudget(0), throwsArgumentError);
    await expectLater(s.setBudget(-1), throwsArgumentError);
    expect(s.expenses, isEmpty);
    expect(s.budgetCents, isNull);
    expect(await noBanco('SELECT * FROM gastos'), isEmpty);

    await s.setBudget(parseBrl('500,00'));
    await s.addExpense(valueCents: parseBrl('12,34')!, description: 'Café');
    await s.close();

    final b = await abrir();
    expect(b.budgetCents, 50000);
    expect(b.expenses.single.valueCents, 1234);
    expect(
      (await noBanco('SELECT valor_centavos FROM gastos'))
          .single['valor_centavos'],
      1234,
    );
  });

  // ---------------------------------------------------------------------
  // F07 — gravação antes de o armazenamento estar pronto.
  // ---------------------------------------------------------------------

  test('F07: gravar durante a abertura ESPERA a abertura e grava de '
      'verdade', () async {
    final gate = Completer<void>();
    final s = MinhaFeiraStore(
      openDatabase: () async {
        await gate.future;
        return databaseFactoryFfi.openDatabase(path);
      },
    );
    abertos.add(s);
    final load = s.load();
    var gravou = false;
    final escrita = s.toggleFavorite(cincoL).then((_) => gravou = true);
    final escrita2 = s.addVisit(bestKaza);

    await pumpEventQueue();
    expect(s.isLoaded, isFalse);
    expect(gravou, isFalse, reason: 'nada de sucesso antes de abrir');

    gate.complete();
    await Future.wait([load, escrita, escrita2]);
    expect(gravou, isTrue);
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    expect(s.planned.single.place.id, 'EXP198');
    await s.close();

    final b = await abrir();
    expect(b.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    expect(b.planned.single.place.id, 'EXP198');
  });

  test('F07: gravar pedido antes do load também espera por ele', () async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(path),
    );
    abertos.add(s);
    final escrita = s.setVoiceGuidance(true);
    await s.load();
    await escrita;
    expect(s.voiceGuidance, isTrue);
  });

  test('F07: abertura que falha → a gravação FALHA explicitamente (nada de '
      'sucesso silencioso)', () async {
    final s = MinhaFeiraStore(
      openDatabase: () async => throw const FileSystemException('sem disco'),
    );
    abertos.add(s);
    final escrita = s.toggleFavorite(cincoL);
    await s.load();
    expect(s.error, isNotNull);
    await expectLater(escrita, throwsA(isA<MinhaFeiraUnavailableException>()));
    await expectLater(
      s.addVisit(bestKaza),
      throwsA(isA<MinhaFeiraUnavailableException>()),
    );
    expect(s.favorites, isEmpty);
    expect(s.planned, isEmpty);
  });

  test('F07: depois de fechado, gravar falha explicitamente', () async {
    final s = await abrir();
    await s.close();
    await expectLater(
      s.toggleFavorite(cincoL),
      throwsA(isA<MinhaFeiraUnavailableException>()),
    );
  });

  // ---------------------------------------------------------------------
  // N02 — ciclo de vida: abertura, prontidão e fechamento coordenados.
  // ---------------------------------------------------------------------

  /// Store cuja abertura fica parada até [gate] ser liberado. A conexão
  /// obtida fica em [conexoes] para o teste conferir se foi fechada.
  MinhaFeiraStore storeComAberturaPendente(
    Completer<void> gate,
    List<Database> conexoes,
  ) => MinhaFeiraStore(
    openDatabase: () async {
      await gate.future;
      final db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      conexoes.add(db);
      return db;
    },
  );

  test('N02-A: load pendente → close → abertura liberada: conexão fechada, '
      'isLoaded false, nenhuma notificação, Futures terminam', () async {
    final gate = Completer<void>();
    final conexoes = <Database>[];
    final s = storeComAberturaPendente(gate, conexoes);
    var notificacoes = 0;
    s.addListener(() => notificacoes++);

    final load = s.load();
    final escrita = s.toggleFavorite(cincoL);
    await pumpEventQueue();

    // close não espera a abertura (que pode nunca terminar).
    await s.close();
    await expectLater(escrita, throwsA(isA<MinhaFeiraUnavailableException>()));

    gate.complete();
    await load;
    expect(conexoes, hasLength(1));
    expect(conexoes.single.isOpen, isFalse, reason: 'conexão tardia fechada');
    expect(s.isLoaded, isFalse);
    expect(notificacoes, 0);
    await expectLater(
      s.addVisit(bestKaza),
      throwsA(isA<MinhaFeiraUnavailableException>()),
    );

    // Nenhuma gravação fantasma.
    final b = await abrir();
    expect(b.favorites, isEmpty);
    expect(b.planned, isEmpty);
  });

  test('N02-B: load pendente → dispose → abertura liberada: zero notify, '
      'zero FlutterError, conexão fechada', () async {
    final erros = <FlutterErrorDetails>[];
    final anterior = FlutterError.onError;
    FlutterError.onError = erros.add;
    addTearDown(() => FlutterError.onError = anterior);

    final gate = Completer<void>();
    final conexoes = <Database>[];
    final s = storeComAberturaPendente(gate, conexoes);
    var notificacoes = 0;
    s.addListener(() => notificacoes++);

    final load = s.load();
    final escrita = s.setVoiceGuidance(true);
    await pumpEventQueue();
    s.dispose();
    await expectLater(escrita, throwsA(isA<MinhaFeiraUnavailableException>()));

    gate.complete();
    await load; // não lança (antes: notifyListeners depois do dispose)
    await pumpEventQueue();
    expect(erros, isEmpty);
    expect(notificacoes, 0);
    expect(conexoes.single.isOpen, isFalse);
    expect(s.isLoaded, isFalse);
  });

  test('N02-C: escrita antes do load → close: a escrita falha, o close '
      'termina, nada é gravado', () async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(path),
    );
    final escrita = s.toggleFavorite(cincoL);
    await s.close(); // antes: ficava esperando uma prontidão que não viria
    await expectLater(escrita, throwsA(isA<MinhaFeiraUnavailableException>()));

    // load depois do close não abre nada nem notifica.
    var notificacoes = 0;
    s.addListener(() => notificacoes++);
    await s.load();
    expect(s.isLoaded, isFalse);
    expect(notificacoes, 0);

    final b = await abrir();
    expect(b.favorites, isEmpty);
  });

  test('N02: close repetido e dispose depois do close não quebram; load '
      'repetido abre uma vez só', () async {
    var aberturas = 0;
    final s = MinhaFeiraStore(
      openDatabase: () {
        aberturas++;
        return databaseFactoryFfi.openDatabase(path);
      },
    );
    await Future.wait([s.load(), s.load()]);
    expect(aberturas, 1);
    expect(s.isLoaded, isTrue);
    await s.toggleFavorite(cincoL);

    await Future.wait([s.close(), s.close()]);
    await s.close();
    expect(s.isLoaded, isFalse);
    s.dispose();
    await expectLater(
      s.toggleFavorite(praca),
      throwsA(isA<MinhaFeiraUnavailableException>()),
    );

    final b = await abrir();
    expect(b.favorites.map((f) => f.id), ['EXP094']);
  });

  test('N02: close durante uma gravação em andamento espera ela terminar e '
      'só depois fecha', () async {
    final s = await abrir();
    final gravando = s.addVisit(bestKaza);
    final fechando = s.close();
    await gravando; // a gravação já na fila conclui
    await fechando;
    final b = await abrir();
    expect(b.planned.single.place.id, 'EXP198');
  });

  // ---------------------------------------------------------------------
  // N04 — gravação concluída, mas a releitura do estado falha.
  // ---------------------------------------------------------------------

  /// Executa [sql] numa conexão própria (não a do store).
  Future<void> noBancoExecuta(List<String> sql) async {
    final admin = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      for (final s in sql) {
        await admin.execute(s);
      }
    } finally {
      await admin.close();
    }
  }

  /// Faz a LEITURA de `preferencias` falhar (a última releitura do store):
  /// a tabela vira uma view sobre uma tabela que deixa de existir. Gravar
  /// em `gastos` continua funcionando normalmente.
  Future<void> quebrarReleitura() => noBancoExecuta([
    'ALTER TABLE preferencias RENAME TO preferencias_reais',
    'CREATE TABLE sumiu (chave TEXT, valor TEXT)',
    'CREATE VIEW preferencias AS SELECT chave, valor FROM sumiu',
    'DROP TABLE sumiu',
  ]);

  Future<void> consertarReleitura() => noBancoExecuta([
    'DROP VIEW preferencias',
    'ALTER TABLE preferencias_reais RENAME TO preferencias',
  ]);

  test('N04: gasto gravado mas releitura falha → MinhaFeiraRefreshException '
      '(nada de DatabaseException crua); gravado UMA vez; estado em memória '
      'não finge que atualizou', () async {
    final s = await abrir();
    await quebrarReleitura();

    await expectLater(
      s.addExpense(valueCents: 1234, description: 'Café'),
      throwsA(
        isA<MinhaFeiraRefreshException>().having(
          (e) => e.cause,
          'cause',
          isA<DatabaseException>(),
        ),
      ),
    );

    // Gravou, uma única vez.
    expect(await noBanco('SELECT descricao, valor_centavos FROM gastos'), [
      {'descricao': 'Café', 'valor_centavos': 1234},
    ]);
    // O estado em memória é o anterior, inteiro — não um meio-termo.
    expect(s.expenses, isEmpty);
  });

  test('N04: escrita recusada E releitura quebrada → a falha principal '
      'continua sendo a da escrita (sem mascaramento)', () async {
    final s = await abrir();
    await noBancoExecuta([
      '''CREATE TRIGGER falha_simulada BEFORE INSERT ON gastos
         WHEN NEW.descricao = 'FALHA'
         BEGIN SELECT RAISE(ABORT, 'falha simulada'); END''',
    ]);
    await quebrarReleitura();

    await expectLater(
      s.addExpense(valueCents: 100, description: 'FALHA'),
      throwsA(isA<MinhaFeiraWriteException>()),
    );
    expect(await noBanco('SELECT * FROM gastos'), isEmpty);
  });

  test('N04: a falha de releitura não envenena a fila; a gravação seguinte '
      'roda, e a primeira releitura boa traz as duas', () async {
    final s = await abrir();
    await quebrarReleitura();

    final primeira = s.addExpense(valueCents: 1234, description: 'Café');
    // Enfileirada junto: grava também, e também não consegue reler.
    final segunda = s.addExpense(valueCents: 500, description: 'Água');
    await expectLater(primeira, throwsA(isA<MinhaFeiraRefreshException>()));
    await expectLater(segunda, throwsA(isA<MinhaFeiraRefreshException>()));
    expect(s.expenses, isEmpty);

    await consertarReleitura();
    await s.toggleFavorite(cincoL); // gravação seguinte, normal
    expect(s.isFavorite(SavedPlaceKind.expositor, 'EXP094'), isTrue);
    expect(s.expenses.map((e) => e.description).toSet(), {'Café', 'Água'});
    expect(await noBanco('SELECT id FROM gastos'), hasLength(2));
  });

  test('formato e leitura de valores em reais', () {
    expect(formatBrl(8000), r'R$ 80,00');
    expect(formatBrl(123456), r'R$ 1.234,56');
    expect(parseBrl('80'), 8000);
    expect(parseBrl('80,5'), 8050);
    expect(parseBrl('1.234,56'), 123456);
    expect(parseBrl('80.50'), 8050);
    expect(parseBrl('abc'), isNull);
    expect(parseBrl('0'), isNull);
  });
}
