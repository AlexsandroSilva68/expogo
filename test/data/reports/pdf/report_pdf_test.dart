import 'dart:convert' show latin1;
import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/data/reports/pdf/report_pdf.dart';
import 'package:expogo/data/reports/pdf/report_pdf_content.dart';
import 'package:expogo/domain/reports/fair_report.dart';
import 'package:flutter_test/flutter_test.dart';

/// Desenho dos três PDFs (F5.5 Parte 2) com as fontes reais: arquivos
/// válidos, A4, com páginas suficientes para listas grandes e sem falha com
/// dados vazios, textos longos e caracteres que a fonte não tem.
void main() {
  late ReportPdfFonts fonts;
  setUpAll(() {
    ByteData ler(String nome) =>
        File('assets/fonts/$nome').readAsBytesSync().buffer.asByteData();
    fonts = ReportPdfFonts.fromData(
      ler('Roboto-Regular.ttf'),
      ler('Roboto-Bold.ttf'),
    );
  });

  FairReport relatorio({
    List<ReportVisit> visitas = const [],
    List<ReportExpense> gastos = const [],
    int? orcamento,
  }) => FairReport.of(
    FairReportSnapshot(
      generatedAt: DateTime(2026, 11, 1, 18, 5),
      favorites: const [],
      visits: visitas,
      expenses: gastos,
      budgetCents: orcamento,
    ),
  );

  List<ReportVisit> muitasVisitas(int n) => [
    for (var i = 0; i < n; i++)
      ReportVisit(
        expositorId: 'E$i',
        name: 'Expositor número $i com nome razoavelmente longo',
        category: 'Categoria ${i % 7}',
        visited: i.isEven,
        region: 'Região ${i % 4}',
        nearbyReference: 'Cruzamento Rua ${i % 20} × Avenida K',
      ),
  ];

  List<ReportExpense> muitosGastos(int n) => [
    for (var i = 0; i < n; i++)
      ReportExpense(
        id: i + 1,
        description: 'Despesa $i',
        expositorId: i % 3 == 0 ? 'EXP$i' : null,
        expositorName: i % 3 == 0 ? 'Expositor $i' : null,
        expositorCategory: i % 3 == 0 ? 'Categoria ${i % 5}' : null,
        valueCents: 1000 + i,
        registeredAt: DateTime(2026, 10, 27 + i % 4, 8 + i % 10, i % 60),
      ),
  ];

  /// Lê o PDF sem compressão: páginas e tamanho delas.
  ({int pages, List<List<double>> mediaBoxes}) estrutura(Uint8List bytes) {
    final texto = latin1.decode(bytes, allowInvalid: true);
    return (
      pages: RegExp(r'/Type\s*/Page(?![a-zA-Z])').allMatches(texto).length,
      mediaBoxes: [
        for (final m in RegExp(r'/MediaBox\s*\[([^\]]*)\]').allMatches(texto))
          m[1]!.trim().split(RegExp(r'\s+')).map(double.parse).toList(),
      ],
    );
  }

  void valido(Uint8List bytes) {
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    final fim = latin1.decode(bytes.sublist(bytes.length - 8), allowInvalid: true);
    expect(fim, contains('%%EOF'));
  }

  test('os três PDFs completos: válidos, A4, uma página', () async {
    final r = relatorio(
      visitas: muitasVisitas(6),
      gastos: muitosGastos(8),
      orcamento: 5000,
    );
    for (final gerar in [buildSummaryPdf, buildVisitsPdf, buildFinancePdf]) {
      final bytes = await gerar(r, fonts, compress: false);
      valido(bytes);
      final e = estrutura(bytes);
      expect(e.pages, 1);
      // A4: 210 × 297 mm = 595,28 × 841,89 pt, em todas as páginas.
      expect(e.mediaBoxes, isNotEmpty);
      for (final box in e.mediaBoxes) {
        expect(box[2] - box[0], closeTo(595.28, 0.01));
        expect(box[3] - box[1], closeTo(841.89, 0.01));
      }
    }
  });

  test('sem nenhum dado: os três gerados, sem erro', () async {
    final r = relatorio();
    for (final gerar in [buildSummaryPdf, buildVisitsPdf, buildFinancePdf]) {
      final bytes = await gerar(r, fonts, compress: false);
      valido(bytes);
      expect(estrutura(bytes).pages, 1);
    }
  });

  test('1.000 visitas e 1.000 despesas: várias páginas, sem erro', () async {
    final r = relatorio(
      visitas: muitasVisitas(1000),
      gastos: muitosGastos(1000),
      orcamento: 1000000,
    );
    final visitas = await buildVisitsPdf(r, fonts, compress: false);
    valido(visitas);
    expect(estrutura(visitas).pages, greaterThan(20));
    final financeiro = await buildFinancePdf(r, fonts, compress: false);
    valido(financeiro);
    expect(estrutura(financeiro).pages, greaterThan(20));
    // O resumo continua em uma página, qualquer que seja o volume.
    final resumo = await buildSummaryPdf(r, fonts, compress: false);
    expect(estrutura(resumo).pages, 1);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('textos longos, quebras de linha e caracteres sem glifo (emoji): '
      'gerados sem erro, com a nota', () async {
    final longo = 'Café ☕ com açúcar — ação "especial" 😀\n' * 40;
    final r = relatorio(
      visitas: [
        ReportVisit(
          expositorId: 'E1',
          name: longo,
          category: longo,
          visited: true,
          region: longo,
          nearbyReference: longo,
        ),
      ],
      gastos: [
        ReportExpense(
          id: 1,
          description: longo,
          expositorId: 'E1',
          expositorName: longo,
          expositorCategory: longo,
          valueCents: 990,
          registeredAt: DateTime(2026, 10, 29, 20, 30),
        ),
      ],
      orcamento: 100,
    );
    for (final gerar in [buildSummaryPdf, buildVisitsPdf, buildFinancePdf]) {
      valido(await gerar(r, fonts));
    }
  });

  group('marcação com as fontes reais', () {
    test('texto do português, valores e pontuação: inalterados', () {
      const textos = [
        'Ação, Pão, Têxtil, Último — ç ã õ ê º ª × · …',
        r'R$ 1.234,56 · 113,1% · (Decoração) "especial" [nota] {x} @ # & / !?',
        'ÁÉÍÓÚ áéíóú ÂÊÔ âêô ÃÕ ãõ À à Ç ç Ü ü',
      ];
      for (final t in textos) {
        expect(fonts.represent(t), (text: t, replaced: false), reason: t);
      }
    });

    test('ideogramas e emoji: um marcador por sequência', () {
      expect(
        fonts.represent('Pedido 東京'),
        (text: 'Pedido [?]', replaced: true),
      );
      expect(fonts.represent('東京'), (text: '[?]', replaced: true));
      expect(
        fonts.represent('Café ☕ com 😀😀 leite'),
        (text: 'Café [?] com [?] leite', replaced: true),
      );
      // Sequência emoji com junção (ZWJ): um marcador só.
      expect(fonts.represent('Família 👨‍👩‍👧').text, 'Família [?]');
    });

    test('controles viram espaço; substituto solto vira marcador, sem '
        'exceção', () {
      expect(fonts.represent('linha 1\nlinha 2\tfim').text, 'linha 1 linha 2 fim');
      final solto = 'a${String.fromCharCode(0xD83D)}b';
      expect(fonts.represent(solto), (text: 'a[?]b', replaced: true));
    });

    test('PDFs com caracteres não representados e textos longos: válidos, '
        'uma página, com a nota', () async {
      final r = relatorio(
        visitas: [
          ReportVisit(
            expositorId: 'E1',
            name: '東京',
            category: 'Decoração 😀',
            visited: true,
            region: 'Norte',
            nearbyReference: 'Rua 1 × Avenida A',
          ),
        ],
        gastos: [
          ReportExpense(
            id: 1,
            description: 'Pedido 東京 ${'muito detalhado ' * 40}',
            expositorId: null,
            expositorName: null,
            expositorCategory: null,
            valueCents: 12345,
            registeredAt: DateTime(2026, 10, 29, 20, 30),
          ),
        ],
        orcamento: 100000,
      );
      expect(summaryContentOf(r, clean: fonts.represent).note, isNotNull);
      expect(visitsContentOf(r, clean: fonts.represent).note, isNotNull);
      expect(financeContentOf(r, clean: fonts.represent).note, isNotNull);
      for (final gerar in [buildSummaryPdf, buildVisitsPdf, buildFinancePdf]) {
        final bytes = await gerar(r, fonts, compress: false);
        valido(bytes);
        expect(estrutura(bytes).pages, 1);
      }
    });
  });

  test('acima do limite de linhas: erro explícito, antes de desenhar', () {
    final r = relatorio(visitas: muitasVisitas(10), gastos: muitosGastos(10));
    expect(
      () => buildVisitsPdf(r, fonts, maxRows: 9),
      throwsA(isA<ReportTooLargeException>()),
    );
    expect(
      () => buildFinancePdf(r, fonts, maxRows: 9),
      throwsA(isA<ReportTooLargeException>()),
    );
  });
}
