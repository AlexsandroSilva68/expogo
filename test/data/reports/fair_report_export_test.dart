import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:excel/excel.dart' show Excel;
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:expogo/data/reports/fair_report_xlsx.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Exportação do Excel de ponta a ponta sobre o banco real do visitante
/// (arquivo SQLite): gera, entrega ao compartilhamento e não grava nada.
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

  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('expogo_export_');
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

  Future<void> preencher() async {
    final s = await aberto();
    await s.toggleFavorite(cincoL);
    await s.addVisit(cincoL);
    await s.addVisit(bestKaza);
    await s.setVisited('EXP198', true);
    await s.setBudget(50000);
    await s.addExpense(valueCents: 8000, expositor: cincoL);
    await s.addExpense(valueCents: 3500, description: 'Alimentação');
    await s.close();
  }

  test('exporta o Excel completo sem alterar o banco do visitante', () async {
    await preencher();
    final antes = sha256.convert(await File(path).readAsBytes());

    final s = await aberto();
    var notificacoes = 0;
    s.addListener(() => notificacoes++);
    final sharer = _GravaSharer(dir);
    final exportado = await exportFairReportExcel(
      store: s,
      sharer: sharer,
      loadExpositores: () async => const [
        ExpositorCatalogRow(
          idExpositor: 'EXP198',
          nome: 'BEST KAZA',
          categoria: 'Utilidades',
          regiao: 'Norte / Leste',
          referenciaProxima: 'Cruzamento Rua 11 × Avenida P',
        ),
      ],
      now: () => DateTime(2026, 10, 28, 14, 5),
    );
    await s.close();

    expect(exportado.fileName, 'ExpoGo_ABCasa_2026_20261028_1405.xlsx');
    expect(exportado.status, ReportShareStatus.shared);
    expect(notificacoes, 0);
    // O banco do visitante continua byte a byte igual.
    expect(sha256.convert(await File(path).readAsBytes()), antes);

    final arquivo = File(p.join(dir.path, 'saida', exportado.fileName));
    expect(await arquivo.length(), exportado.byteLength);
    final excel = Excel.decodeBytes(await arquivo.readAsBytes());
    expect(excel.tables.keys.toList(), [
      kSummarySheet,
      kVisitsSheet,
      kExpensesSheet,
    ]);
    final visitas = excel.tables[kVisitsSheet]!;
    final linha = visitas.row(4).map((c) => c?.value.toString()).toList();
    expect(linha, [
      'BEST KAZA',
      'Utilidades',
      'Norte / Leste',
      'Cruzamento Rua 11 × Avenida P',
      'Não registrado',
      'Não registrado',
    ]);
  });

  test('falha do compartilhamento chega intacta (com a etapa)', () async {
    final s = await aberto();
    await expectLater(
      exportFairReportExcel(
        store: s,
        sharer: _FalhaSharer(
          ReportExportException(ReportExportStep.save, StateError('disco')),
        ),
      ),
      throwsA(
        isA<ReportExportException>().having(
          (e) => e.step,
          'step',
          ReportExportStep.save,
        ),
      ),
    );
  });
}

/// Grava os bytes numa pasta do teste, como faria o compartilhamento real.
class _GravaSharer implements ReportFileSharer {
  final Directory root;

  _GravaSharer(this.root);

  @override
  Future<ReportShareStatus> share(Uint8List bytes, String fileName) async {
    final out = Directory(p.join(root.path, 'saida'))..createSync();
    await File(p.join(out.path, fileName)).writeAsBytes(bytes);
    return ReportShareStatus.shared;
  }
}

class _FalhaSharer implements ReportFileSharer {
  final Object error;

  _FalhaSharer(this.error);

  @override
  Future<ReportShareStatus> share(Uint8List bytes, String fileName) =>
      Future.error(error);
}
