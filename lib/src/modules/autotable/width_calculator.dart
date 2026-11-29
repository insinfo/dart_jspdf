// Port of jsPDF-AutoTable v5.0.9 `src/widthCalculator.ts`
// (MIT, Simon Bengtsson).

import 'dart:math' as math;

import 'common.dart';
import 'config.dart';
import 'models.dart';

/// Calculates column widths, applies spans and fits the content
/// (`calculateWidths`).
void autoTableCalculateWidths(AutoTableDocHandler doc, AutoTableResult table) {
  _calculate(doc, table);

  final List<AutoTableColumn> resizableColumns = <AutoTableColumn>[];
  double initialTableWidth = 0;

  for (final AutoTableColumn column in table.columns) {
    final double customWidth = column.getMaxCustomCellWidth(table);
    if (autoTableTruthyNum(customWidth)) {
      // final column width
      column.width = customWidth;
    } else {
      // initial column width (will be resized)
      column.width = column.wrappedWidth;
      resizableColumns.add(column);
    }
    initialTableWidth += column.width;
  }

  // width difference that needs to be distributed
  double resizeWidth = table.getWidth(doc.pageSize().width) - initialTableWidth;

  // first resize attempt: with respect to minReadableWidth and minWidth
  if (autoTableTruthyNum(resizeWidth)) {
    resizeWidth = autoTableResizeColumns(
        resizableColumns,
        resizeWidth,
        (AutoTableColumn column) =>
            math.max(column.minReadableWidth, column.minWidth));
  }

  // second resize attempt: ignore minReadableWidth but respect minWidth
  if (autoTableTruthyNum(resizeWidth)) {
    resizeWidth = autoTableResizeColumns(resizableColumns, resizeWidth,
        (AutoTableColumn column) => column.minWidth);
  }

  resizeWidth = resizeWidth.abs();
  if (!table.settings.horizontalPageBreak &&
      resizeWidth > 0.1 / doc.scaleFactor()) {
    // The table can't get smaller due to custom-width or minWidth
    // restrictions; it is up to the user to reduce the content.
    resizeWidth = resizeWidth < 1 ? resizeWidth : autoTableJsRound(resizeWidth);
    autoTableLog('Of the table content, '
        '${_jsNumber(resizeWidth)} units width could not fit page');
  }

  _applyColSpans(table);
  _fitContent(table, doc);
  _applyRowSpans(table);
}

String _jsNumber(double value) =>
    value == value.truncateToDouble() ? value.toStringAsFixed(0) : '$value';

final RegExp _wordSplit = RegExp(r'[^\S ]+');

void _calculate(AutoTableDocHandler doc, AutoTableResult table) {
  final double sf = doc.scaleFactor();
  final bool horizontalPageBreak = table.settings.horizontalPageBreak;
  final double availablePageWidth = autoTablePageAvailableWidth(doc, table);
  for (final AutoTableRow row in table.allRows()) {
    for (final AutoTableColumn column in table.columns) {
      final AutoTableCell? cell = row.cells[column.index];
      if (cell == null) continue;
      table.callCellHooks(
          doc, table.hooks.didParseCell, cell, row, column, null);

      final double padding = cell.padding('horizontal');
      cell.contentWidth =
          autoTableStringWidth(cell.text, cell.styles, doc) + padding;

      // Split on all whitespace except non-breaking spaces ( ).
      final double longestWordWidth = autoTableStringWidth(
          cell.text.join(' ').split(_wordSplit), cell.styles, doc);
      cell.minReadableWidth = longestWordWidth + cell.padding('horizontal');

      final Object cellWidth = cell.styles.cellWidth;
      if (cellWidth is num) {
        cell.minWidth = cellWidth.toDouble();
        cell.wrappedWidth = cellWidth.toDouble();
      } else if (cellWidth == 'wrap' || horizontalPageBreak) {
        // cell width should not be more than available page width
        if (cell.contentWidth > availablePageWidth) {
          cell.minWidth = availablePageWidth;
          cell.wrappedWidth = availablePageWidth;
        } else {
          cell.minWidth = cell.contentWidth;
          cell.wrappedWidth = cell.contentWidth;
        }
      } else {
        // auto
        final double defaultMinWidth = 10 / sf;
        cell.minWidth = autoTableTruthyNum(cell.styles.minCellWidth)
            ? cell.styles.minCellWidth
            : defaultMinWidth;
        cell.wrappedWidth = cell.contentWidth;
        if (cell.minWidth > cell.wrappedWidth) {
          cell.wrappedWidth = cell.minWidth;
        }
      }
    }
  }

  for (final AutoTableRow row in table.allRows()) {
    for (final AutoTableColumn column in table.columns) {
      final AutoTableCell? cell = row.cells[column.index];

      // The minWidth and wrappedWidth of colspan cells are ignored when
      // calculating column widths.
      if (cell != null && cell.colSpan == 1) {
        column.wrappedWidth = math.max(column.wrappedWidth, cell.wrappedWidth);
        column.minWidth = math.max(column.minWidth, cell.minWidth);
        column.minReadableWidth =
            math.max(column.minReadableWidth, cell.minReadableWidth);
      } else {
        // Respect cellWidth set in columnStyles even if there are no cells
        // for this column or it only has colspan cells.
        final Map<String, Object?> columnStyles =
            table.styles.columnStylesFor(column) ?? <String, Object?>{};
        final Object? cw = columnStyles['cellWidth'];
        final Object? cellWidth = (cw is num && autoTableTruthyNum(cw)) ||
                (cw is String && cw.isNotEmpty)
            ? cw
            : columnStyles['minCellWidth'];
        if (cellWidth is num && autoTableTruthyNum(cellWidth)) {
          column.minWidth = cellWidth.toDouble();
          column.wrappedWidth = cellWidth.toDouble();
        }
      }

      if (cell != null) {
        // Make sure all columns get at least min width.
        if (cell.colSpan > 1 && !autoTableTruthyNum(column.minWidth)) {
          column.minWidth = cell.minWidth;
        }
        if (cell.colSpan > 1 && !autoTableTruthyNum(column.wrappedWidth)) {
          column.wrappedWidth = cell.minWidth;
        }
      }
    }
  }
}

/// Distributes [resizeWidth] over [columns] proportionally to their
/// wrapped widths, respecting [getMinWidth]; returns the width that could
/// not be distributed (`resizeColumns`).
double autoTableResizeColumns(
  List<AutoTableColumn> columns,
  double resizeWidth,
  double Function(AutoTableColumn column) getMinWidth,
) {
  final double initialResizeWidth = resizeWidth;
  final double sumWrappedWidth = columns.fold<double>(
      0, (double acc, AutoTableColumn column) => acc + column.wrappedWidth);

  for (int i = 0; i < columns.length; i++) {
    final AutoTableColumn column = columns[i];

    final double ratio = column.wrappedWidth / sumWrappedWidth;
    final double suggestedChange = initialResizeWidth * ratio;
    final double suggestedWidth = column.width + suggestedChange;

    final double minWidth = getMinWidth(column);
    final double newWidth =
        suggestedWidth < minWidth ? minWidth : suggestedWidth;

    resizeWidth -= newWidth - column.width;
    column.width = newWidth;
  }

  resizeWidth = autoTableJsRound(resizeWidth * 1e10) / 1e10;

  // Run the resizer again if there's remaining width to distribute and
  // there are columns that can be resized.
  if (autoTableTruthyNum(resizeWidth)) {
    final List<AutoTableColumn> resizableColumns = columns
        .where((AutoTableColumn column) => resizeWidth < 0
            ? column.width > getMinWidth(column) // can shrink
            : true) // can grow
        .toList();

    if (resizableColumns.isNotEmpty) {
      resizeWidth =
          autoTableResizeColumns(resizableColumns, resizeWidth, getMinWidth);
    }
  }

  return resizeWidth;
}

class _RowSpanCell {
  final AutoTableCell cell;
  int left;
  _RowSpanCell(this.cell, this.left);
}

void _applyRowSpans(AutoTableResult table) {
  final Map<int, _RowSpanCell> rowSpanCells = <int, _RowSpanCell>{};
  int colRowSpansLeft = 1;
  final List<AutoTableRow> all = table.allRows();
  for (int rowIndex = 0; rowIndex < all.length; rowIndex++) {
    final AutoTableRow row = all[rowIndex];
    for (final AutoTableColumn column in table.columns) {
      final _RowSpanCell? data = rowSpanCells[column.index];
      if (colRowSpansLeft > 1) {
        colRowSpansLeft--;
        row.cells.remove(column.index);
      } else if (data != null) {
        data.cell.height += row.height;
        colRowSpansLeft = data.cell.colSpan;
        row.cells.remove(column.index);
        data.left--;
        if (data.left <= 1) rowSpanCells.remove(column.index);
      } else {
        final AutoTableCell? cell = row.cells[column.index];
        if (cell == null) continue;
        cell.height = row.height;
        if (cell.rowSpan > 1) {
          final int remaining = all.length - rowIndex;
          final int left = cell.rowSpan > remaining ? remaining : cell.rowSpan;
          rowSpanCells[column.index] = _RowSpanCell(cell, left);
        }
      }
    }
  }
}

void _applyColSpans(AutoTableResult table) {
  final List<AutoTableRow> all = table.allRows();
  for (int rowIndex = 0; rowIndex < all.length; rowIndex++) {
    final AutoTableRow row = all[rowIndex];

    AutoTableCell? colSpanCell;
    double combinedColSpanWidth = 0;
    int colSpansLeft = 0;
    for (int columnIndex = 0;
        columnIndex < table.columns.length;
        columnIndex++) {
      final AutoTableColumn column = table.columns[columnIndex];

      // Width and colspan
      colSpansLeft -= 1;
      if (colSpansLeft > 1 && columnIndex + 1 < table.columns.length) {
        combinedColSpanWidth += column.width;
        row.cells.remove(column.index);
      } else if (colSpanCell != null) {
        final AutoTableCell cell = colSpanCell;
        row.cells.remove(column.index);
        colSpanCell = null;
        cell.width = column.width + combinedColSpanWidth;
      } else {
        final AutoTableCell? cell = row.cells[column.index];
        if (cell == null) continue;
        colSpansLeft = cell.colSpan;
        combinedColSpanWidth = 0;
        if (cell.colSpan > 1) {
          colSpanCell = cell;
          combinedColSpanWidth += column.width;
          continue;
        }
        cell.width = column.width + combinedColSpanWidth;
      }
    }
  }
}

void _fitContent(AutoTableResult table, AutoTableDocHandler doc) {
  double rowSpanCount = 0;
  double rowSpanHeight = 0;
  for (final AutoTableRow row in table.allRows()) {
    for (final AutoTableColumn column in table.columns) {
      final AutoTableCell? cell = row.cells[column.index];
      if (cell == null) continue;

      doc.applyStyles(cell.styles, true);
      final double textSpace = cell.width - cell.padding('horizontal');
      final Object overflow = cell.styles.overflow;
      if (overflow == 'linebreak') {
        // Add one pt to textSpace to fix rounding error
        cell.text = doc.splitTextToSize(
          cell.text,
          textSpace + 1 / doc.scaleFactor(),
          fontSize: cell.styles.fontSize,
        );
      } else if (overflow == 'ellipsize') {
        cell.text =
            autoTableEllipsize(cell.text, textSpace, cell.styles, doc, '...');
      } else if (overflow == 'hidden') {
        cell.text =
            autoTableEllipsize(cell.text, textSpace, cell.styles, doc, '');
      } else if (overflow is Function) {
        final Object? result = overflow is Object Function(List<String>, double)
            ? overflow(cell.text, textSpace)
            : Function.apply(overflow, <Object?>[cell.text, textSpace]);
        if (result is String) {
          cell.text = <String>[result];
        } else if (result is List) {
          cell.text = result.map((dynamic e) => e.toString()).toList();
        }
      }

      cell.contentHeight =
          cell.getContentHeight(doc.scaleFactor(), doc.getLineHeightFactor());

      double realContentHeight = cell.contentHeight / cell.rowSpan;
      if (cell.rowSpan > 1 &&
          rowSpanCount * rowSpanHeight < realContentHeight * cell.rowSpan) {
        rowSpanHeight = realContentHeight;
        rowSpanCount = cell.rowSpan.toDouble();
      } else if (rowSpanCount > 0) {
        if (rowSpanHeight > realContentHeight) {
          realContentHeight = rowSpanHeight;
        }
      }
      if (realContentHeight > row.height) row.height = realContentHeight;
    }
    rowSpanCount--;
  }
}

/// Shortens every line of [text] to [width], appending [overflow]
/// (`ellipsize`).
List<String> autoTableEllipsize(
  List<String> text,
  double width,
  Object styles,
  AutoTableDocHandler doc,
  String overflow,
) =>
    text
        .map((String str) => _ellipsizeStr(str, width, styles, doc, overflow))
        .toList();

String _ellipsizeStr(
  String text,
  double width,
  Object styles,
  AutoTableDocHandler doc,
  String overflow,
) {
  final double precision = 10000 * doc.scaleFactor();
  final double w = (width * precision).ceilToDouble() / precision;

  if (w >= autoTableStringWidth(text, styles, doc)) return text;
  String result = text;
  while (w < autoTableStringWidth(result + overflow, styles, doc)) {
    if (result.length <= 1) break;
    result = result.substring(0, result.length - 1);
  }
  return result.trim() + overflow;
}
