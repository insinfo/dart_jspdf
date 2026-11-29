import '../jspdf.dart';
import '../utils.dart';
import 'split_text_to_size.dart';

/// Plugin de tabelas (cell) para PDF.
///
/// Permite criar tabelas com cabeçalhos, linhas, alinhamento
/// e auto-quebra de página.
///
/// Portado de modules/cell.js do jsPDF.

/// Alinhamento de texto em uma célula.
enum CellAlign { left, center, right, justify }

/// Margens de uma tabela (esquerda, topo, base, direita) e largura útil.
class CellMargin {
  final double left;
  final double top;

  /// Margem inferior usada na quebra automática de página.
  final double bottom;

  /// Margem direita.
  final double right;

  /// Largura útil da tabela (padrão: largura da página).
  final double? width;

  const CellMargin({
    this.left = 0,
    this.top = 0,
    this.bottom = 0,
    this.right = 0,
    this.width,
  });
}

/// Definição de uma coluna para tabelas.
class TableColumn {
  /// Nome/chave da coluna.
  final String name;

  /// Texto exibido no cabeçalho.
  final String prompt;

  /// Largura da coluna.
  final double width;

  /// Alinhamento do texto (opcional).
  final CellAlign align;

  /// Padding interno.
  final double padding;

  const TableColumn({
    required this.name,
    required this.prompt,
    required this.width,
    this.align = CellAlign.left,
    this.padding = 3,
  });
}

/// Configuração de uma tabela.
class TableConfig {
  /// Largura das linhas de borda.
  final double lineWidth;

  /// Tamanho da fonte do cabeçalho.
  final double headerFontSize;

  /// Tamanho da fonte do corpo.
  final double fontSize;

  /// Margem da tabela.
  final CellMargin margin;

  /// Se o cabeçalho deve ser desenhado na primeira linha.
  final bool printHeaders;

  /// Se deve usar auto quebra de página.
  final bool autoSize;

  /// Padding vertical interno dos cells.
  final double padding;

  /// Cor de fundo do cabeçalho (hex). Padrão do jsPDF: `#c8c8c8`.
  final String? headerBackColor;

  /// Cor de fundo das linhas alternadas.
  final String? alternateRowColor;

  /// Cor do texto do cabeçalho (padrão `#000`).
  final String? headerTextColor;

  /// Chamado antes de cada linha com `{'row': índice, 'data': linha}`.
  final void Function(Map<String, dynamic> info, JsPdf pdf)? rowStart;

  /// Chamado antes de cada célula com `{'row', 'col', 'data'}`.
  final void Function(Map<String, dynamic> info, JsPdf pdf)? cellStart;

  const TableConfig({
    this.lineWidth = 0.1,
    this.headerFontSize = 12,
    this.fontSize = 12,
    this.margin = const CellMargin(),
    this.printHeaders = true,
    this.autoSize = false,
    this.padding = 3,
    this.headerBackColor,
    this.alternateRowColor,
    this.headerTextColor,
    this.rowStart,
    this.cellStart,
  });
}

/// Extensão para desenho de células individuais e tabelas.
///
/// Funciona com a classe JsPdf principal via métodos internos.
/// Exemplo de uso com dados de mapa:
/// ```dart
/// final headers = [
///   TableColumn(name: 'id', prompt: 'ID', width: 40),
///   TableColumn(name: 'name', prompt: 'Name', width: 120),
/// ];
/// final data = [
///   {'id': '1', 'name': 'Alice'},
///   {'id': '2', 'name': 'Bob'},
/// ];
/// drawTable(pdf, headers, data, config: TableConfig());
/// ```

/// Calcula a altura necessária para renderizar texto em multilinha.
double calculateLineHeight(
  String text,
  double columnWidth,
  double fontSize,
) {
  final charWidth = fontSize * 0.55; // Estimativa média
  final maxCharsPerLine = (columnWidth / charWidth).floor();
  if (maxCharsPerLine <= 0) return fontSize * 1.5;

  final lines = (text.length / maxCharsPerLine).ceil();
  return lines * fontSize * 1.5;
}

/// Calcula a altura de uma linha da tabela (maior célula).
double calculateRowHeight(
  List<TableColumn> columns,
  Map<String, String> rowData,
  double fontSize,
) {
  var maxHeight = fontSize * 1.5;

  for (final col in columns) {
    final text = rowData[col.name] ?? '';
    final cellHeight = calculateLineHeight(
      text,
      col.width - col.padding * 2,
      fontSize,
    );
    if (cellHeight > maxHeight) {
      maxHeight = cellHeight;
    }
  }

  return maxHeight;
}

/// Gera os operadores PDF para uma célula.
///
/// Retorna uma lista de strings de conteúdo PDF para uma célula.
List<String> cellToPdf({
  required double x,
  required double y,
  required double width,
  required double height,
  required String text,
  CellAlign align = CellAlign.left,
  double padding = 3,
  bool drawBorder = true,
  double lineWidth = 0.1,
}) {
  final ops = <String>[];

  // Borda
  if (drawBorder) {
    ops.add('${_f(lineWidth)} w');
    ops.add('${_f(x)} ${_f(y)} ${_f(width)} ${_f(-height)} re S');
  }

  // Posição do texto baseada no alinhamento
  double textX;
  switch (align) {
    case CellAlign.center:
      textX = x + width / 2 - (text.length * 0.55 * 10 / 2);
      break;
    case CellAlign.right:
      textX = x + width - padding - (text.length * 0.55 * 10);
      break;
    case CellAlign.left:
    case CellAlign.justify:
      textX = x + padding;
      break;
  }

  // Trunca texto se necessário
  final escaped = pdfEscape(text);
  ops.add('BT');
  ops.add('${_f(textX)} ${_f(y - padding - 10)} Td');
  ops.add('($escaped) Tj');
  ops.add('ET');

  return ops;
}

String _f(double v) {
  return v.toStringAsFixed(2);
}

/// Uma célula de tabela (`Cell` do cell.js).
class PdfCell {
  double? x;
  double? y;
  double? width;
  double? height;

  /// Texto (String ou lista de linhas).
  dynamic text;

  /// Linha lógica da tabela (células com o mesmo número ficam lado a lado).
  int? lineNumber;

  /// Alinhamento: `left`, `center` ou `right`.
  String? align;

  PdfCell(
    this.x,
    this.y,
    this.width,
    this.height, [
    this.text,
    this.lineNumber,
    this.align,
  ]);

  /// Cópia desta célula.
  PdfCell clone() => PdfCell(x, y, width, height, text, lineNumber, align);

  /// Valores como lista `[x, y, width, height, text, lineNumber, align]`.
  List<dynamic> toArray() =>
      <dynamic>[x, y, width, height, text, lineNumber, align];
}

/// Estado do plugin cell por documento (`internal.__cell__` do jsPDF).
class _CellState {
  double padding = 3;
  List<double> Function(JsPdf pdf, int pages)? headerFunction;
  CellMargin margins;
  PdfCell lastCell = PdfCell(null, null, null, null);
  int pages = 1;
  List<PdfCell>? tableHeaderRow;
  bool printHeaders = true;
  double tableFontSize = 12;
  String headerBackgroundColor = '#c8c8c8';
  String headerTextColor = '#000';
  bool printingHeaderRow = false;
  double? tableX;
  double? tableY;

  _CellState(this.margins);
}

/// Extensão do JsPdf com o plugin cell (`cell`, `table`, ...) do jsPDF.
extension JsPdfCell on JsPdf {
  static const double _px2pt = (0.264583 * 72) / 25.4;

  _CellState get _cell {
    final Object? existing = pluginData['__cell__'];
    if (existing is _CellState) {
      return existing;
    }
    final _CellState state = _CellState(CellMargin(width: getPageWidth()));
    pluginData['__cell__'] = state;
    return state;
  }

  /// Define a função chamada ao imprimir o cabeçalho; deve retornar
  /// `[x, y, width, height]` da última célula.
  JsPdf setHeaderFunction(
      List<double> Function(JsPdf pdf, int pages)? function) {
    _cell.headerFunction = function;
    return this;
  }

  /// Adiciona uma página e reinicia a posição das células.
  JsPdf cellAddPage() {
    final _CellState state = _cell;
    addPage();
    state.lastCell = PdfCell(state.margins.left, state.margins.top, null, null);
    state.pages += 1;
    return this;
  }

  /// Desenha uma célula (borda + texto) na posição calculada a partir da
  /// última célula (`cell` do jsPDF).
  JsPdf cell(
    dynamic xOrCell, [
    double? y,
    double? width,
    double? height,
    dynamic text,
    int? lineNumber,
    String? align,
  ]) {
    final PdfCell currentCell = xOrCell is PdfCell
        ? xOrCell
        : PdfCell((xOrCell as num?)?.toDouble(), y, width, height, text,
            lineNumber, align);
    final _CellState state = _cell;
    final PdfCell lastCell = state.lastCell;
    final double padding = state.padding;
    final CellMargin margins = state.margins;
    final List<PdfCell>? tableHeaderRow = state.tableHeaderRow;

    if (lastCell.lineNumber != null) {
      if (lastCell.lineNumber == currentCell.lineNumber) {
        currentCell.x = (lastCell.x ?? 0) + (lastCell.width ?? 0);
        currentCell.y = lastCell.y ?? 0;
      } else {
        if ((lastCell.y ?? 0) +
                (lastCell.height ?? 0) +
                (currentCell.height ?? 0) +
                margins.bottom >
            getPageHeight()) {
          cellAddPage();
          currentCell.y = margins.top;
          if (state.printHeaders && tableHeaderRow != null) {
            printHeaderRow(currentCell.lineNumber ?? 0, true);
            currentCell.y = currentCell.y! + (tableHeaderRow[0].height ?? 0);
          }
        } else {
          final double next = (lastCell.y ?? 0) + (lastCell.height ?? 0);
          currentCell.y = next != 0 ? next : currentCell.y;
        }
      }
    }

    final dynamic cellText = currentCell.text;
    final bool hasText = cellText is String
        ? cellText.isNotEmpty
        : (cellText is List && cellText.isNotEmpty);
    if (hasText) {
      final double cx = currentCell.x ?? 0;
      final double cy = currentCell.y ?? 0;
      final double cw = currentCell.width ?? 0;
      rect(cx, cy, cw, currentCell.height ?? 0,
          state.printingHeaderRow ? 'FD' : null);
      if (currentCell.align == 'right') {
        this.text(cellText, cx + cw - padding, cy + padding,
            align: 'right', baseline: 'top');
      } else if (currentCell.align == 'center') {
        this.text(cellText, cx + cw / 2, cy + padding,
            align: 'center', baseline: 'top', maxWidth: cw - padding - padding);
      } else {
        this.text(cellText, cx + padding, cy + padding,
            align: 'left', baseline: 'top', maxWidth: cw - padding - padding);
      }
    }
    state.lastCell = currentCell;
    return this;
  }

  /// Desenha uma tabela a partir de [data] (`table` do jsPDF).
  ///
  /// [headers] pode ser `null` (usa as chaves da primeira linha), uma lista
  /// de nomes (`List<String>`, largura automática) ou uma lista de
  /// [TableColumn] (larguras em px, convertidas como no jsPDF).
  JsPdf table(
    double x,
    double y,
    List<Map<String, dynamic>> data, [
    List<dynamic>? headers,
    TableConfig config = const TableConfig(),
  ]) {
    if (data.isEmpty) {
      throw ArgumentError('No data for PDF table.');
    }
    final _CellState state = _cell;
    final double fontSize = config.fontSize;
    final double padding = config.padding;
    final CellMargin margins = config.margin.width == null
        ? CellMargin(
            left: config.margin.left,
            top: config.margin.top,
            bottom: config.margin.bottom,
            right: config.margin.right,
            width: getPageWidth(),
          )
        : config.margin;

    state
      ..lastCell = PdfCell(null, null, null, null)
      ..pages = 1
      ..printHeaders = config.printHeaders
      ..margins = margins
      ..tableFontSize = fontSize
      ..padding = padding
      ..headerBackgroundColor = config.headerBackColor ?? '#c8c8c8'
      ..headerTextColor = config.headerTextColor ?? '#000';
    setFontSize(fontSize);

    List<String> headerNames;
    List<String> headerLabels;
    List<String> headerAligns;
    final Map<String, double> columnWidths = <String, double>{};
    final bool stringHeaders = headers != null &&
        headers.isNotEmpty &&
        headers.every((dynamic h) => h is String);

    if (headers == null || headers.isEmpty) {
      headerNames = data.first.keys.toList();
      headerLabels = headerNames;
      headerAligns = headerNames.map((String _) => 'left').toList();
    } else if (stringHeaders) {
      headerNames = headers.cast<String>();
      headerLabels = headerNames;
      headerAligns = headerNames.map((String _) => 'left').toList();
    } else {
      final List<TableColumn> columns = headers.cast<TableColumn>();
      headerNames = columns.map((TableColumn c) => c.name).toList();
      headerLabels = columns
          .map((TableColumn c) => c.prompt.isNotEmpty ? c.prompt : c.name)
          .toList();
      headerAligns = columns.map((TableColumn c) => c.align.name).toList();
      for (final TableColumn column in columns) {
        columnWidths[column.name] = column.width * _px2pt;
      }
    }

    if (config.autoSize || stringHeaders || columnWidths.isEmpty) {
      for (int i = 0; i < headerNames.length; i++) {
        final String headerName = headerNames[i];
        final List<double> columnMinWidths = <double>[];
        setFont(null, fontStyle: 'bold');
        columnMinWidths.add(getTextDimensions(headerLabels[i],
                fontSize: fontSize, scaleFactor: scaleFactor)
            .w);
        setFont(null, fontStyle: 'normal');
        for (final Map<String, dynamic> record in data) {
          columnMinWidths.add(getTextDimensions(
                  (record[headerName] ?? '').toString(),
                  fontSize: fontSize,
                  scaleFactor: scaleFactor)
              .w);
        }
        columnWidths[headerName] =
            columnMinWidths.reduce((double a, double b) => a > b ? a : b) +
                padding +
                padding;
      }
    }

    if (config.printHeaders) {
      final Map<String, dynamic> row = <String, dynamic>{
        for (int i = 0; i < headerNames.length; i++)
          headerNames[i]: headerLabels[i],
      };
      final double rowHeight = _cellLineHeight(row, columnWidths);
      setTableHeaderRow(<PdfCell>[
        for (int i = 0; i < headerNames.length; i++)
          PdfCell(x, y, columnWidths[headerNames[i]], rowHeight,
              headerLabels[i], null, headerAligns[i]),
      ]);
      printHeaderRow(1, false);
    }

    final Map<String, String> align = <String, String>{
      for (int i = 0; i < headerNames.length; i++)
        headerNames[i]: headerAligns[i],
    };
    for (int i = 0; i < data.length; i++) {
      config.rowStart?.call(<String, dynamic>{'row': i, 'data': data[i]}, this);
      final double lineHeight = _cellLineHeight(data[i], columnWidths);
      for (int j = 0; j < headerNames.length; j++) {
        final dynamic cellData = data[i][headerNames[j]];
        config.cellStart?.call(
          <String, dynamic>{'row': i, 'col': j, 'data': cellData},
          this,
        );
        cell(PdfCell(x, y, columnWidths[headerNames[j]], lineHeight,
            cellData?.toString() ?? '', i + 2, align[headerNames[j]]));
      }
    }
    state
      ..tableX = x
      ..tableY = y;
    return this;
  }

  double _cellLineHeight(
    Map<String, dynamic> model,
    Map<String, double> columnWidths,
  ) {
    final _CellState state = _cell;
    final double padding = state.padding;
    double result = 0;
    for (final MapEntry<String, dynamic> entry in model.entries) {
      final double width = (columnWidths[entry.key] ?? 0) - padding - padding;
      final int lineCount = width > 0
          ? splitTextToSize((entry.value ?? '').toString(), width).length
          : 1;
      final double height = getLineHeightFactor() *
              lineCount *
              state.tableFontSize /
              scaleFactor +
          padding +
          padding;
      if (height > result) {
        result = height;
      }
    }
    return result;
  }

  /// Define as células do cabeçalho repetido nas quebras de página.
  JsPdf setTableHeaderRow(List<PdfCell> config) {
    _cell.tableHeaderRow = config;
    return this;
  }

  /// Imprime a linha de cabeçalho com o número de linha [lineNumber].
  JsPdf printHeaderRow(int lineNumber, [bool newPage = false]) {
    final _CellState state = _cell;
    final List<PdfCell>? header = state.tableHeaderRow;
    if (header == null) {
      throw StateError('Property tableHeaderRow does not exist.');
    }
    state.printingHeaderRow = true;
    if (state.headerFunction != null) {
      final List<double> position = state.headerFunction!(this, state.pages);
      state.lastCell =
          PdfCell(position[0], position[1], position[2], position[3], null, -1);
    }
    setFont(null, fontStyle: 'bold');
    final List<PdfCell> tempHeaderConf = <PdfCell>[];
    for (final PdfCell headerCell in header) {
      final PdfCell tableHeaderCell = headerCell.clone();
      if (newPage) {
        tableHeaderCell.y = state.margins.top;
        tempHeaderConf.add(tableHeaderCell);
      }
      tableHeaderCell.lineNumber = lineNumber;
      final String currentTextColor = getTextColor();
      setTextColor(state.headerTextColor);
      setFillColor(state.headerBackgroundColor);
      cell(tableHeaderCell);
      setTextColor(currentTextColor);
    }
    if (tempHeaderConf.isNotEmpty) {
      setTableHeaderRow(tempHeaderConf);
    }
    setFont(null, fontStyle: 'normal');
    state.printingHeaderRow = false;
    return this;
  }
}
