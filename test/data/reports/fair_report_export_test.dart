import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:excel/excel.dart' show Excel;
import 'package:expogo/data/base_espacial/catalogo_rows.dart';
import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:expogo/data/reports/fair_report_xlsx.dart';
import 'package:expogo/data/reports/pdf/report_pdf.dart';
import 'package:expogo/data/user/minha_feira_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Exportação do Excel de ponta a ponta sobre o banco real do visitante
/// (arquivo SQLite): gera e grava o arquivo uma vez, sem gravar nada no
/// banco.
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
    final exportado = await exportFairReportExcel(
      store: s,
      files: PlatformReportFileHandler(
        tempDirectory: () async => Directory(p.join(dir.path, 'cache')),
      ),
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
    expect(p.basename(exportado.path), exportado.fileName);
    expect(notificacoes, 0);
    // O banco do visitante continua byte a byte igual.
    expect(sha256.convert(await File(path).readAsBytes()), antes);

    final arquivo = File(exportado.path);
    expect(await arquivo.length(), exportado.byteLength);
    final excel = Excel.decodeBytes(await arquivo.readAsBytes());
    expect(excel.tables.keys.toList(), [
      kSummarySheet,
      kVisitsSheet,
      kExpensesSheet,
    ]);
    // Aba Visitas: pendentes e realizadas, na ordem de "Minhas visitas",
    // com a localização do catálogo quando há.
    final visitas = excel.tables[kVisitsSheet]!;
    List<String?> linha(int i) =>
        visitas.row(i).take(6).map((c) => c?.value.toString()).toList();
    expect(visitas.row(4).take(6).map((c) => c?.value.toString()).toList(),
        kVisitsColumns);
    expect(linha(5), [
      '1',
      '5L TREVISAN',
      'Decoração',
      'Pendente',
      'Não disponível',
      'Não disponível',
    ]);
    expect(linha(6), [
      '2',
      'BEST KAZA',
      'Utilidades',
      'Visitado',
      'Norte / Leste',
      'Cruzamento Rua 11 × Avenida P',
    ]);
  });

  test('os três PDFs: um arquivo por relatório, com tipo e nome próprios, '
      'sem alterar o banco do visitante', () async {
    await preencher();
    final antes = sha256.convert(await File(path).readAsBytes());
    final s = await aberto();
    var notificacoes = 0;
    s.addListener(() => notificacoes++);
    Future<ReportPdfFonts> fontes() async => ReportPdfFonts.fromData(
      File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync().buffer.asByteData(),
      File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync().buffer.asByteData(),
    );
    final files = PlatformReportFileHandler(
      tempDirectory: () async => Directory(p.join(dir.path, 'cache')),
    );
    for (final (kind, nome) in [
      (ReportKind.summary, 'ExpoGo_ABCasa_2026_Resumo_20261028_1405.pdf'),
      (ReportKind.visits, 'ExpoGo_ABCasa_2026_Visitas_20261028_1405.pdf'),
      (ReportKind.finance, 'ExpoGo_ABCasa_2026_Financeiro_20261028_1405.pdf'),
    ]) {
      final f = await exportFairReport(
        kind: kind,
        store: s,
        files: files,
        now: () => DateTime(2026, 10, 28, 14, 5),
        loadPdfFonts: fontes,
      );
      expect(f.fileName, nome);
      expect(f.mimeType, kPdfMimeType);
      final bytes = await File(f.path).readAsBytes();
      expect(bytes.length, f.byteLength);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
    await s.close();
    expect(notificacoes, 0);
    expect(sha256.convert(await File(path).readAsBytes()), antes);
  });

  test('falha das fontes do PDF: erro de geração, nada gravado', () async {
    final s = await aberto();
    final files = PlatformReportFileHandler(
      tempDirectory: () async => Directory(p.join(dir.path, 'cache')),
    );
    await expectLater(
      exportFairReport(
        kind: ReportKind.summary,
        store: s,
        files: files,
        loadPdfFonts: () async => throw StateError('fonte ausente'),
      ),
      throwsA(
        isA<ReportExportException>().having(
          (e) => e.step,
          'step',
          ReportExportStep.generate,
        ),
      ),
    );
    expect(Directory(p.join(dir.path, 'cache', 'relatorios')).existsSync(), isFalse);
  });

  test('falha ao gravar chega intacta (com a etapa)', () async {
    final s = await aberto();
    await expectLater(
      exportFairReportExcel(
        store: s,
        files: _FalhaFiles(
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

/// Falha na gravação; nenhuma outra ação deve ser chamada.
class _FalhaFiles implements ReportFileHandler {
  final Object error;

  _FalhaFiles(this.error);

  @override
  Future<SavedReportFile> save(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) =>
      Future.error(error);

  @override
  Future<ReportShareStatus> share(SavedReportFile file) =>
      throw UnimplementedError();

  @override
  Future<ReportOpenStatus> open(SavedReportFile file) =>
      throw UnimplementedError();

  @override
  Future<void> discard(SavedReportFile file) => throw UnimplementedError();
}
