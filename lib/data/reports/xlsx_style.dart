import 'package:excel/excel.dart';

/// Cores do painel administrativo do ExpoGo (`backend/app/static/admin.css`,
/// `:root`), usadas no Excel dos relatórios. Hex sem `#`.
abstract final class XlsxPalette {
  static const navy = '0B2545';
  static const primary = '1A66F0';
  static const primarySoft = 'E8EFFE';
  static const success = '16A36B';
  static const successSoft = 'E3F6EE';
  static const warning = 'C27803';
  static const warningSoft = 'FFF4DC';
  static const error = 'D1342F';
  static const border = 'E4E9F2';
  static const textSecondary = '5A6478';

  /// Fundo do cabeçalho e das linhas alternadas das tabelas do painel.
  static const tableHeader = 'F8FAFD';
  static const white = 'FFFFFF';
}

ExcelColor _color(String hex) => ExcelColor.fromHexString('#$hex');

/// Formatos numéricos dos relatórios.
abstract final class XlsxFormats {
  static final money = NumFormat.custom(
    formatCode: r'"R$ "#,##0.00;"-R$ "#,##0.00',
  );
  static final percent = NumFormat.custom(formatCode: '0.0%');
  static final integer = NumFormat.custom(formatCode: '#,##0');
  static final date = NumFormat.custom(formatCode: 'dd/mm/yyyy');
  static final dateTime = NumFormat.custom(formatCode: 'dd/mm/yyyy hh:mm');
}

/// Estilos de célula dos relatórios, no padrão visual do painel.
///
/// Cada estilo é criado uma vez e reaproveitado: o pacote `excel` gera um
/// registro de estilo por combinação distinta.
class ReportStyles {
  static final _thinBorder = Border(
    borderStyle: BorderStyle.Thin,
    borderColorHex: _color(XlsxPalette.border),
  );

  // ----------------------------------------------------------- cabeçalhos

  /// Faixa de título da aba (azul-marinho, texto branco).
  final titleBand = CellStyle(
    bold: true,
    fontSize: 15,
    fontColorHex: _color(XlsxPalette.white),
    backgroundColorHex: _color(XlsxPalette.navy),
    verticalAlign: VerticalAlign.Center,
  );

  /// Linha de identificação logo abaixo do título.
  final subtitle = CellStyle(
    fontColorHex: _color(XlsxPalette.textSecondary),
    verticalAlign: VerticalAlign.Center,
  );

  /// Título de seção (Destaques, Totais por dia...).
  final section = CellStyle(
    bold: true,
    fontSize: 12,
    fontColorHex: _color(XlsxPalette.navy),
    bottomBorder: Border(
      borderStyle: BorderStyle.Medium,
      borderColorHex: _color(XlsxPalette.navy),
    ),
  );

  /// Cabeçalho de tabela claro, como as listas do painel.
  final tableHeader = CellStyle(
    bold: true,
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.tableHeader),
    bottomBorder: _thinBorder,
    topBorder: _thinBorder,
    verticalAlign: VerticalAlign.Center,
  );

  // ------------------------------------------------------------ indicadores

  /// Rótulo de um cartão de indicador.
  final kpiLabel = CellStyle(
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.primarySoft),
    verticalAlign: VerticalAlign.Bottom,
  );

  /// Dica pequena abaixo do valor de um cartão.
  final kpiHint = CellStyle(
    fontSize: 9,
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.primarySoft),
    verticalAlign: VerticalAlign.Top,
  );

  /// Valor de um cartão: azul, grande. [format] para moeda, percentual ou
  /// inteiro; [alert] em vermelho (orçamento ultrapassado).
  ///
  /// Alinhado à direita **explicitamente**: o pacote `excel` não grava o
  /// alinhamento à esquerda (o padrão), e o Excel então alinharia números à
  /// direita e textos à esquerda no mesmo tipo de cartão.
  CellStyle kpiValue({NumFormat? format, bool alert = false}) => CellStyle(
    bold: true,
    fontSize: 18,
    fontColorHex: _color(alert ? XlsxPalette.error : XlsxPalette.primary),
    backgroundColorHex: _color(XlsxPalette.primarySoft),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
    numberFormat: format ?? NumFormat.standard_0,
  );

  /// Valor ausente num cartão ("Sem visitas planejadas", "Não definido").
  final kpiAbsent = CellStyle(
    bold: true,
    fontSize: 11,
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.primarySoft),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
  );

  // ------------------------------------------- faixa compacta (relatórios)

  /// Rótulo da faixa de indicadores das abas de relatório: discreto, sobre
  /// o fundo claro das tabelas do painel, alinhado com o valor (à direita).
  final stripLabel = CellStyle(
    fontSize: 9,
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.tableHeader),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Bottom,
  );

  /// Valor da faixa de indicadores: azul-marinho, sem destaque de cartão;
  /// [alert] em vermelho (orçamento ultrapassado).
  CellStyle stripValue({NumFormat? format, bool alert = false}) => CellStyle(
    bold: true,
    fontSize: 12,
    fontColorHex: _color(alert ? XlsxPalette.error : XlsxPalette.navy),
    backgroundColorHex: _color(XlsxPalette.tableHeader),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
    numberFormat: format ?? NumFormat.standard_0,
  );

  /// Valor ausente na faixa ("Não definido").
  final stripAbsent = CellStyle(
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.tableHeader),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
  );

  /// Coluna da faixa sem indicador (completa o fundo).
  final stripFill = CellStyle(
    backgroundColorHex: _color(XlsxPalette.tableHeader),
  );

  // ------------------------------------------------------------ células

  /// Texto comum de tabela (a tabela nativa cuida das linhas alternadas).
  final text = CellStyle(verticalAlign: VerticalAlign.Center);

  /// Texto secundário (informação ausente: "Não disponível").
  final muted = CellStyle(
    fontColorHex: _color(XlsxPalette.textSecondary),
    verticalAlign: VerticalAlign.Center,
  );

  /// Ordem da visita, centralizada na coluna A (larga o bastante para o
  /// nome da categoria do resumo abaixo da tabela).
  final order = CellStyle(
    numberFormat: XlsxFormats.integer,
    horizontalAlign: HorizontalAlign.Center,
  );
  final money = CellStyle(numberFormat: XlsxFormats.money);

  /// Data e hora numa célula só (o registro de um gasto).
  final dateTime = CellStyle(
    numberFormat: XlsxFormats.dateTime,
    horizontalAlign: HorizontalAlign.Left,
  );

  /// Status "Visitado": texto verde sobre fundo verde suave, sem negrito.
  final statusDone = CellStyle(
    fontColorHex: _color(XlsxPalette.success),
    backgroundColorHex: _color(XlsxPalette.successSoft),
    horizontalAlign: HorizontalAlign.Center,
  );

  /// Status "Pendente": texto âmbar sobre fundo âmbar suave, sem negrito.
  final statusPending = CellStyle(
    fontColorHex: _color(XlsxPalette.warning),
    backgroundColorHex: _color(XlsxPalette.warningSoft),
    horizontalAlign: HorizontalAlign.Center,
  );

  /// Linha de total de uma tabela de resumo.
  CellStyle total({NumFormat? format}) => CellStyle(
    bold: true,
    backgroundColorHex: _color(XlsxPalette.primarySoft),
    topBorder: _thinBorder,
    numberFormat: format ?? NumFormat.standard_0,
  );

  /// Célula de tabela de resumo (estática, sem tabela nativa): borda inferior
  /// discreta e, em linhas pares, o fundo alternado do painel.
  ///
  /// [border] `false` em células mescladas: o pacote `excel` descarta o
  /// estilo das células cobertas pela mesclagem, e a borda apareceria só
  /// sob a primeira coluna. O fundo alternado, ao contrário, cobre a área
  /// mesclada inteira.
  CellStyle summaryCell({
    required bool striped,
    NumFormat? format,
    bool bold = false,
    bool border = true,
  }) => CellStyle(
    bold: bold,
    backgroundColorHex: striped
        ? _color(XlsxPalette.tableHeader)
        : ExcelColor.none,
    bottomBorder: border ? _thinBorder : null,
    numberFormat: format ?? NumFormat.standard_0,
    verticalAlign: VerticalAlign.Center,
  );

  /// Destaque: o valor em azul, alinhado à direita (célula mesclada, sem
  /// borda).
  CellStyle highlightValue({required bool striped, NumFormat? format}) =>
      CellStyle(
        bold: true,
        fontColorHex: _color(XlsxPalette.primary),
        backgroundColorHex: striped
            ? _color(XlsxPalette.tableHeader)
            : ExcelColor.none,
        horizontalAlign: HorizontalAlign.Right,
        verticalAlign: VerticalAlign.Center,
        numberFormat: format ?? NumFormat.standard_0,
      );

  /// Detalhe de um destaque: quebra a linha (o texto pode vir do visitante,
  /// como a descrição de uma despesa, e não transborda de célula mesclada).
  CellStyle highlightDetail({required bool striped}) => CellStyle(
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: striped
        ? _color(XlsxPalette.tableHeader)
        : ExcelColor.none,
    textWrapping: TextWrapping.WrapText,
    verticalAlign: VerticalAlign.Center,
  );

  /// Cabeçalho de tabela claro para células mescladas (sem bordas, pelo
  /// mesmo motivo de [summaryCell]).
  final mergedHeader = CellStyle(
    bold: true,
    fontColorHex: _color(XlsxPalette.textSecondary),
    backgroundColorHex: _color(XlsxPalette.tableHeader),
    verticalAlign: VerticalAlign.Center,
  );

  /// Aviso de gráfico sem dados.
  final chartPlaceholder = CellStyle(
    italic: true,
    fontColorHex: _color(XlsxPalette.textSecondary),
  );
}
