import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/reports/fair_report_capture.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Captura dos dados dos relatórios sobre o armazenamento real do visitante
/// (SQLite), sem gravar nada.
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

  const catalogo = [
    ExpositorCatalogRow(
      idExpositor: 'EXP094',
      nome: '5L TREVISAN',
      categoria: 'Decoração',
      regiao: 'Sul / Oeste',
      referenciaProxima: 'Cruzamento Rua 3 × Avenida F',
    ),
    ExpositorCatalogRow(
      idExpositor: 'EXP198',
      nome: 'BEST KAZA',
      categoria: 'Utilidades',
      regiao: 'Norte / Leste',
      referenciaProxima: 'Cruzamento Rua 11 × Avenida P',
    ),
  ];

  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_relatorio_');
    path = p.join(dir.path, MinhaFeiraStore.fileName);
  });
  tearDown(() => dir.delete(recursive: true));

  Future<MinhaFeiraStore> aberto() async {
    final s = MinhaFeiraStore(
      openDatabase: () => databaseFactoryFfi.openDatabase(path),
    );
    await s.load();
    addTearDown(s.close);
    return s;
  }

  Future<MinhaFeiraStore> preenchido() async {
    final s = await aberto();
    await s.toggleFavorite(cincoL);
    await s.toggleFavorite(bestKaza);
    await s.toggleFavorite(praca);
    await s.addVisit(cincoL);
    await s.addVisit(bestKaza);
    await s.addVisit(bonatto);
    await s.setVisited('EXP198', true);
    await s.setVisited('EXP292', true);
    await s.setBudget(100000);
    await s.addExpense(valueCents: 8000, expositor: cincoL);
    await s.addExpense(valueCents: 3500, description: 'Alimentação');
    return s;
  }

  test('favoritos sem POIs; visitas e gastos como registrados', () async {
    final s = await preenchido();
    final foto = await captureFairReport(
      store: s,
      loadExpositores: () async => catalogo,
      now: () => DateTime(2026, 10, 28, 14, 5),
    );
    expect(foto.fairName, 'ABCasa 2026');
    expect(foto.generatedAt, DateTime(2026, 10, 28, 14, 5));
    expect(foto.favoriteExpositores, 2);
    expect(foto.pendingVisits, 1);
    expect(foto.budgetCents, 100000);

    expect([for (final v in foto.visited) v.expositorId], ['EXP198', 'EXP292']);
    final best = foto.visited.first;
    // Sem categoria gravada na visita: completa pelo catálogo.
    expect(best.category, 'Utilidades');
    expect(best.region, 'Norte / Leste');
    expect(best.nearbyReference, 'Cruzamento Rua 11 × Avenida P');
    // Fora do catálogo: localização ausente, nada inventado.
    final bon = foto.visited.last;
    expect((bon.category, bon.region, bon.nearbyReference), (null, null, null));

    // Gastos em ordem cronológica.
    expect([for (final e in foto.expenses) e.valueCents], [8000, 3500]);
    final emExpositor = foto.expenses.first;
    expect(emExpositor.atExpositor, isTrue);
    expect(emExpositor.expositorName, '5L TREVISAN');
    expect(emExpositor.expositorCategory, 'Decoração');
    final outro = foto.expenses.last;
    expect(outro.atExpositor, isFalse);
    expect(outro.description, 'Alimentação');
    expect(outro.expositorCategory, isNull);

    final r = FairReport.of(foto);
    expect(r.completion.total, 3);
    expect(formatPercentBr(r.budget.fraction!), '11,5%');
  });

  test('todas as visitas planejadas, na ordem gravada, com o status; '
      'favoritos só de expositores', () async {
    final s = await preenchido();
    // Volta ao fim dos planejados: a ordem gravada muda, e a foto a segue.
    await s.returnToPlanned('EXP198');
    final foto = await captureFairReport(
      store: s,
      loadExpositores: () async => catalogo,
    );
    expect(
      [for (final v in foto.visits) (v.expositorId, v.visited)],
      [('EXP094', false), ('EXP292', true), ('EXP198', false)],
    );
    expect(foto.pendingVisits, 2);
    expect([for (final v in foto.visited) v.expositorId], ['EXP292']);
    // Favoritos: só expositores (o POI favoritado fica de fora).
    expect(
      [for (final f in foto.favorites) (f.expositorId, f.name)],
      [('EXP094', '5L TREVISAN'), ('EXP198', 'BEST KAZA')],
    );
  });

  test('a categoria gravada na visita prevalece sobre o catálogo', () async {
    final s = await aberto();
    await s.addVisit(cincoL);
    await s.setVisited('EXP094', true);
    final foto = await captureFairReport(
      store: s,
      loadExpositores: () async => const [
        ExpositorCatalogRow(
          idExpositor: 'EXP094',
          nome: '5L TREVISAN',
          categoria: 'Outra categoria',
          regiao: null,
          referenciaProxima: '',
        ),
      ],
    );
    final v = foto.visited.single;
    expect(v.category, 'Decoração');
    expect((v.region, v.nearbyReference), (null, null));
  });

  test('catálogo indisponível: relatório segue sem localização', () async {
    final s = await preenchido();
    final foto = await captureFairReport(
      store: s,
      loadExpositores: () async => throw StateError('catálogo fechado'),
    );
    expect(foto.visited, hasLength(2));
    expect(foto.visited.every((v) => v.region == null), isTrue);
    expect(foto.expenses.first.expositorCategory, isNull);
  });

  test('sem nenhum registro', () async {
    final s = await aberto();
    final foto = await captureFairReport(store: s);
    expect(foto.favoriteExpositores, 0);
    expect(foto.visited, isEmpty);
    expect(foto.pendingVisits, 0);
    expect(foto.expenses, isEmpty);
    expect(foto.budgetCents, isNull);
  });

  test('a captura não grava nada no banco do visitante', () async {
    final s = await preenchido();
    await s.close();
    final antes = sha256.convert(await File(path).readAsBytes());

    final releitura = await aberto();
    await captureFairReport(
      store: releitura,
      loadExpositores: () async => catalogo,
    );
    await releitura.close();

    expect(sha256.convert(await File(path).readAsBytes()), antes);
  });
}
