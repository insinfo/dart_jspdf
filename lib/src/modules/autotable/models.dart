// Port of jsPDF-AutoTable v5.0.9 `src/models.ts` and `src/HookData.ts`
// (MIT, Simon Bengtsson).

import 'dart:collection';
import 'dart:math' as math;

import '../../jspdf.dart';
import 'common.dart';
import 'config.dart';

/// Mutable position (`Pos`). Hooks receive the live cursor and may move it.
class AutoTablePos {
  /// Horizontal position.
  double x;

  /// Vertical position.
  double y;

  /// Creates a position.
  AutoTablePos(this.x, this.y);

  /// Copy of this position.
  AutoTablePos copy() => AutoTablePos(x, y);

  @override
  String toString() => 'AutoTablePos($x, $y)';
}

/// Resolved table settings (`Settings`).
class AutoTableSettings {
  /// Include hidden HTML rows/cells.
  final bool includeHiddenHtml;

  /// Use CSS styles of HTML tables.
  final bool useCss;

  /// Theme name.
  final String theme;

  /// Start position.
  final double startY;

  /// Page margins.
  final AutoTableMarginPadding margin;

  /// `'auto'`, `'avoid'` or `'always'`.
  final String pageBreak;

  /// `'auto'` or `'avoid'`.
  final String rowPageBreak;

  /// `'auto'`, `'wrap'` or a `double`.
  final Object tableWidth;

  /// `'everyPage'`, `'firstPage'` or `'never'`.
  final String showHead;

  /// `'everyPage'`, `'lastPage'` or `'never'`.
  final String showFoot;

  /// Width of the table border.
  final double tableLineWidth;

  /// Color of the table border.
  final Object? tableLineColor;

  /// Split columns over pages.
  final bool horizontalPageBreak;

  /// `'immediately'` or `'afterAllRows'`.
  final String horizontalPageBreakBehaviour;

  /// Repeated column key(s)/index(es) or `null`.
  final Object? horizontalPageBreakRepeat;

  /// Creates settings.
  const AutoTableSettings({
    required this.includeHiddenHtml,
    required this.useCss,
    required this.theme,
    required this.startY,
    required this.margin,
    required this.pageBreak,
    required this.rowPageBreak,
    required this.tableWidth,
    required this.showHead,
    required this.showFoot,
    required this.tableLineWidth,
    required this.tableLineColor,
    required this.horizontalPageBreak,
    required this.horizontalPageBreakBehaviour,
    required this.horizontalPageBreakRepeat,
  });
}

/// Merged style inputs (`StylesProps`) as JS-like maps.
class AutoTableStylesProps {
  /// `styles`.
  final Map<String, Object?> styles;

  /// `headStyles`.
  final Map<String, Object?> headStyles;

  /// `bodyStyles`.
  final Map<String, Object?> bodyStyles;

  /// `footStyles`.
  final Map<String, Object?> footStyles;

  /// `alternateRowStyles`.
  final Map<String, Object?> alternateRowStyles;

  /// `columnStyles`, keyed by `dataKey`/index converted to a string.
  final Map<String, Map<String, Object?>> columnStyles;

  /// Creates style props.
  const AutoTableStylesProps({
    required this.styles,
    required this.headStyles,
    required this.bodyStyles,
    required this.footStyles,
    required this.alternateRowStyles,
    required this.columnStyles,
  });

  /// Styles of [column] from `columnStyles` (by `dataKey`, then index).
  Map<String, Object?>? columnStylesFor(AutoTableColumn column) =>
      columnStyles[column.dataKey.toString()] ??
      columnStyles[column.index.toString()];
}

/// Hooks grouped by kind (`HookProps`): global, document, then table.
class AutoTableHooks {
  /// `didParseCell` handlers.
  final List<AutoTableCellHook> didParseCell;

  /// `willDrawCell` handlers.
  final List<AutoTableCellHook> willDrawCell;

  /// `didDrawCell` handlers.
  final List<AutoTableCellHook> didDrawCell;

  /// `willDrawPage` handlers.
  final List<AutoTablePageHook> willDrawPage;

  /// `didDrawPage` handlers.
  final List<AutoTablePageHook> didDrawPage;

  /// Creates hook lists.
  AutoTableHooks({
    List<AutoTableCellHook>? didParseCell,
    List<AutoTableCellHook>? willDrawCell,
    List<AutoTableCellHook>? didDrawCell,
    List<AutoTablePageHook>? willDrawPage,
    List<AutoTablePageHook>? didDrawPage,
  })  : didParseCell = didParseCell ?? <AutoTableCellHook>[],
        willDrawCell = willDrawCell ?? <AutoTableCellHook>[],
        didDrawCell = didDrawCell ?? <AutoTableCellHook>[],
        willDrawPage = willDrawPage ?? <AutoTablePageHook>[],
        didDrawPage = didDrawPage ?? <AutoTablePageHook>[];
}

/// The table model (`Table`), also returned by `doc.lastAutoTable`.
class AutoTableResult {
  /// `tableId` option.
  final Object? id;

  /// Resolved settings.
  final AutoTableSettings settings;

  /// Merged style inputs.
  final AutoTableStylesProps styles;

  /// Hooks.
  final AutoTableHooks hooks;

  /// Columns.
  final List<AutoTableColumn> columns;

  /// Head rows.
  final List<AutoTableRow> head;

  /// Body rows.
  final List<AutoTableRow> body;

  /// Foot rows.
  final List<AutoTableRow> foot;

  /// Page of the table currently being drawn (1 = first page of the table).
  int pageNumber = 1;

  /// Y position just below the table once drawn.
  double? finalY;

  /// Document page on which the table started.
  int? startPageNumber;

  /// Creates a table model.
  AutoTableResult({
    required this.id,
    required this.settings,
    required this.styles,
    required this.hooks,
    required this.columns,
    required this.head,
    required this.body,
    required this.foot,
  });

  /// Height of the head rows for [columns].
  double getHeadHeight(List<AutoTableColumn> columns) => head.fold<double>(
      0, (double acc, AutoTableRow row) => acc + row.getMaxCellHeight(columns));

  /// Height of the foot rows for [columns].
  double getFootHeight(List<AutoTableColumn> columns) => foot.fold<double>(
      0, (double acc, AutoTableRow row) => acc + row.getMaxCellHeight(columns));

  /// Head, body and foot rows.
  List<AutoTableRow> allRows() => <AutoTableRow>[...head, ...body, ...foot];

  /// Calls [handlers] for [cell]; `false` if one of them returned `false`.
  bool callCellHooks(
    AutoTableDocHandler doc,
    List<AutoTableCellHook> handlers,
    AutoTableCell cell,
    AutoTableRow row,
    AutoTableColumn column,
    AutoTablePos? cursor,
  ) {
    for (final AutoTableCellHook handler in handlers) {
      final AutoTableCellHookData data =
          AutoTableCellHookData(doc, this, cell, row, column, cursor);
      final bool result = handler(data) == false;
      // Keep the text list growable even if a hook assigned a const list.
      cell.text = List<String>.of(cell.text);
      if (result) return false;
    }
    return true;
  }

  /// Calls the `didDrawPage` hooks.
  void callEndPageHooks(AutoTableDocHandler doc, AutoTablePos cursor) {
    doc.applyStyles(doc.userStyles);
    for (final AutoTablePageHook handler in hooks.didDrawPage) {
      handler(AutoTableHookData(doc, this, cursor));
    }
  }

  /// Calls the `willDrawPage` hooks.
  void callWillDrawPageHooks(AutoTableDocHandler doc, AutoTablePos cursor) {
    for (final AutoTablePageHook handler in hooks.willDrawPage) {
      handler(AutoTableHookData(doc, this, cursor));
    }
  }

  /// Table width for a page of width [pageWidth].
  double getWidth(double pageWidth) {
    final Object tableWidth = settings.tableWidth;
    if (tableWidth is num) return tableWidth.toDouble();
    if (tableWidth == 'wrap') {
      return columns.fold<double>(
          0, (double total, AutoTableColumn col) => total + col.wrappedWidth);
    }
    final AutoTableMarginPadding margin = settings.margin;
    return pageWidth - margin.left - margin.right;
  }
}

/// Cells of a row keyed like a JavaScript object: keys are converted to
/// strings, so `cells[0]` and `cells['0']` are the same entry and map rows
/// are also reachable by `dataKey`.
class AutoTableRowCells extends MapBase<Object, AutoTableCell> {
  final Map<String, AutoTableCell> _cells = <String, AutoTableCell>{};

  @override
  AutoTableCell? operator [](Object? key) => _cells[key.toString()];

  @override
  void operator []=(Object key, AutoTableCell value) {
    _cells[key.toString()] = value;
  }

  @override
  void clear() => _cells.clear();

  @override
  Iterable<Object> get keys => _cells.keys;

  @override
  AutoTableCell? remove(Object? key) => _cells.remove(key.toString());
}

/// A table row (`Row`).
class AutoTableRow {
  /// Raw input (list, map, or the source HTML row element).
  final Object? raw;

  /// Source HTML row element, if any.
  final Object? element;

  /// Index within its section (`-1` for the remainder of a split row).
  final int index;

  /// `'head'`, `'body'` or `'foot'`.
  final String section;

  /// Cells keyed by column index and `dataKey`.
  final AutoTableRowCells cells;

  /// Whether the row was split over pages.
  bool spansMultiplePages;

  /// Row height.
  double height = 0;

  /// Creates a row.
  AutoTableRow(
    Object? raw,
    this.index,
    this.section,
    this.cells, {
    this.spansMultiplePages = false,
  })  : raw = raw is AutoTableHtmlRowInput ? raw.element : raw,
        element = raw is AutoTableHtmlRowInput ? raw.element : null;

  /// Height of the tallest cell among [columns].
  double getMaxCellHeight(List<AutoTableColumn> columns) =>
      columns.fold<double>(
          0,
          (double acc, AutoTableColumn column) =>
              math.max(acc, cells[column.index]?.height ?? 0));

  /// Whether a cell among [columns] spans several rows.
  bool hasRowSpan(List<AutoTableColumn> columns) => columns
      .any((AutoTableColumn column) => (cells[column.index]?.rowSpan ?? 0) > 1);

  /// Whether the whole row fits in [height].
  bool canEntireRowFit(double height, List<AutoTableColumn> columns) =>
      getMaxCellHeight(columns) <= height;

  /// Height of one line plus vertical padding of the tallest cell.
  double getMinimumRowHeight(
    List<AutoTableColumn> columns,
    AutoTableDocHandler doc,
  ) {
    double acc = 0;
    for (final AutoTableColumn column in columns) {
      final AutoTableCell? cell = cells[column.index];
      if (cell == null) {
        // Mirrors upstream, where a missing cell resets the accumulator.
        acc = 0;
        continue;
      }
      final double lineHeight = doc.getLineHeight(cell.styles.fontSize);
      final double oneRowHeight = cell.padding('vertical') + lineHeight;
      if (oneRowHeight > acc) acc = oneRowHeight;
    }
    return acc;
  }
}

/// A table cell (`Cell`).
class AutoTableCell {
  /// Raw input, or the source HTML cell element.
  Object? raw;

  /// Resolved, mutable styles.
  AutoTableCellStyles styles;

  /// Lines of text.
  List<String> text;

  /// `'head'`, `'body'` or `'foot'`.
  String section;

  /// Columns spanned.
  int colSpan;

  /// Rows spanned.
  int rowSpan;

  /// Height of the content including padding.
  double contentHeight = 0;

  /// Width of the content including padding.
  double contentWidth = 0;

  /// Width without wrapping.
  double wrappedWidth = 0;

  /// Width of the longest word plus padding.
  double minReadableWidth = 0;

  /// Minimum width.
  double minWidth = 0;

  /// Final width.
  double width = 0;

  /// Final height.
  double height = 0;

  /// Horizontal position once drawn.
  double x = 0;

  /// Vertical position once drawn.
  double y = 0;

  /// Creates a cell from [raw] input (`String`, number, `null`, list, map or
  /// [AutoTableCellDef]).
  AutoTableCell(this.raw, this.styles, this.section)
      : text = <String>[],
        colSpan = 1,
        rowSpan = 1 {
    final Object? raw = this.raw;
    Object? content = raw;
    if (raw is AutoTableCellDef) {
      rowSpan = _span(raw.rowSpan);
      colSpan = _span(raw.colSpan);
      content = raw.content;
      if (raw.element != null) this.raw = raw.element;
    } else if (raw is Map) {
      rowSpan = _span(raw['rowSpan']);
      colSpan = _span(raw['colSpan']);
      content = raw['content'];
      final Object? element = raw['_element'] ?? raw['element'];
      if (element != null) this.raw = element;
    }
    // Stringify 0 and false, but not null.
    final String str = autoTableJsString(content);
    text = str.split(RegExp(r'\r\n|\r|\n'));
  }

  /// Copies all fields of [other] (`Object.assign(new Cell(), cell)`); the
  /// styles object is shared, like in JavaScript.
  AutoTableCell.copyOf(AutoTableCell other)
      : raw = other.raw,
        styles = other.styles,
        text = List<String>.of(other.text),
        section = other.section,
        colSpan = other.colSpan,
        rowSpan = other.rowSpan,
        contentHeight = other.contentHeight,
        contentWidth = other.contentWidth,
        wrappedWidth = other.wrappedWidth,
        minReadableWidth = other.minReadableWidth,
        minWidth = other.minWidth,
        width = other.width,
        height = other.height,
        x = other.x,
        y = other.y;

  static int _span(Object? value) =>
      value is num && value.toInt() != 0 ? value.toInt() : 1;

  /// Position of the text according to the alignment styles.
  AutoTablePos getTextPos() {
    double y;
    if (styles.valign == 'top') {
      y = this.y + padding('top');
    } else if (styles.valign == 'bottom') {
      y = this.y + height - padding('bottom');
    } else {
      final double netHeight = height - padding('vertical');
      y = this.y + netHeight / 2 + padding('top');
    }

    double x;
    if (styles.halign == 'right') {
      x = this.x + width - padding('right');
    } else if (styles.halign == 'center') {
      final double netWidth = width - padding('horizontal');
      x = this.x + netWidth / 2 + padding('left');
    } else {
      x = this.x + padding('left');
    }
    return AutoTablePos(x, y);
  }

  /// Height of the text lines plus vertical padding.
  double getContentHeight(double scaleFactor,
      [double lineHeightFactor = 1.15]) {
    final int lineCount = text.length;
    final double lineHeight =
        (styles.fontSize / scaleFactor) * lineHeightFactor;
    final double height = lineCount * lineHeight + padding('vertical');
    return math.max(height, styles.minCellHeight);
  }

  /// Padding of a side, or the sum for `'vertical'`/`'horizontal'`.
  double padding(String name) {
    final AutoTableMarginPadding p =
        autoTableParseSpacing(styles.cellPadding, 0);
    switch (name) {
      case 'vertical':
        return p.top + p.bottom;
      case 'horizontal':
        return p.left + p.right;
      case 'top':
        return p.top;
      case 'bottom':
        return p.bottom;
      case 'left':
        return p.left;
      case 'right':
        return p.right;
    }
    throw ArgumentError.value(name, 'name');
  }
}

/// A table column (`Column`).
class AutoTableColumn {
  /// Raw column input.
  final Object? raw;

  /// Key used to read map rows and `columnStyles`.
  final Object dataKey;

  /// Column index.
  final int index;

  /// Width without wrapping.
  double wrappedWidth = 0;

  /// Width of the longest word.
  double minReadableWidth = 0;

  /// Minimum width.
  double minWidth = 0;

  /// Final width.
  double width = 0;

  /// Creates a column.
  AutoTableColumn(this.dataKey, this.raw, this.index);

  /// Largest numeric `cellWidth` of the cells of this column.
  double getMaxCustomCellWidth(AutoTableResult table) {
    double max = 0;
    for (final AutoTableRow row in table.allRows()) {
      final AutoTableCell? cell = row.cells[index];
      final Object? cellWidth = cell?.styles.cellWidth;
      if (cellWidth is num) max = math.max(max, cellWidth.toDouble());
    }
    return max;
  }
}

/// Data passed to page hooks (`HookData`).
class AutoTableHookData {
  /// The table.
  final AutoTableResult table;

  /// Page number relative to the table start.
  final int pageNumber;

  /// Table settings.
  final AutoTableSettings settings;

  /// The document.
  final JsPdf doc;

  /// Live cursor (`null` in `didParseCell`).
  final AutoTablePos? cursor;

  /// Creates hook data.
  AutoTableHookData(AutoTableDocHandler doc, this.table, this.cursor)
      : pageNumber = table.pageNumber,
        settings = table.settings,
        doc = doc.getDocument();
}

/// Data passed to cell hooks (`CellHookData`).
class AutoTableCellHookData extends AutoTableHookData {
  /// The cell.
  final AutoTableCell cell;

  /// The row.
  final AutoTableRow row;

  /// The column.
  final AutoTableColumn column;

  /// `'head'`, `'body'` or `'foot'`.
  final String section;

  /// Creates cell hook data.
  AutoTableCellHookData(
    super.doc,
    super.table,
    this.cell,
    this.row,
    this.column,
    super.cursor,
  ) : section = row.section;
}
