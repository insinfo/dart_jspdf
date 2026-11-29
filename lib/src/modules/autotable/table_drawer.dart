// Port of jsPDF-AutoTable v5.0.9 `src/tableDrawer.ts`
// (MIT, Simon Bengtsson).

import 'dart:math' as math;

import '../../jspdf.dart';
import 'autotable_text.dart';
import 'common.dart';
import 'config.dart';
import 'models.dart';
import 'table_printer.dart';

/// Draws [table] on [jsPdfDoc] starting at `settings.startY`, adding pages
/// as needed, and stores it as the document's last table (`drawTable`).
void autoTableDrawTable(JsPdf jsPdfDoc, AutoTableResult table) {
  final AutoTableSettings settings = table.settings;
  final double startY = settings.startY;
  final AutoTableMarginPadding margin = settings.margin;
  final AutoTablePos cursor = AutoTablePos(margin.left, startY);
  final double sectionsHeight =
      table.getHeadHeight(table.columns) + table.getFootHeight(table.columns);
  double minTableBottomPos = startY + margin.bottom + sectionsHeight;

  if (settings.pageBreak == 'avoid') {
    final double tableHeight = table.body
        .fold<double>(0, (double acc, AutoTableRow row) => acc + row.height);
    minTableBottomPos += tableHeight;
  }

  final AutoTableDocHandler doc = AutoTableDocHandler(jsPdfDoc);

  if (settings.pageBreak == 'always' ||
      minTableBottomPos > doc.pageSize().height) {
    _nextPage(doc);
    cursor.y = margin.top;
  }
  table.callWillDrawPageHooks(doc, cursor);

  final AutoTablePos startPos = cursor.copy();

  table.startPageNumber = doc.pageNumber();

  if (settings.horizontalPageBreak) {
    // managed flow for split columns
    _printTableWithHorizontalPageBreak(doc, table, startPos, cursor);
  } else {
    // normal flow
    doc.applyStyles(doc.userStyles);

    if (settings.showHead == 'firstPage' || settings.showHead == 'everyPage') {
      for (final AutoTableRow row in table.head) {
        _printRow(doc, table, row, cursor, table.columns);
      }
    }

    doc.applyStyles(doc.userStyles);
    for (int index = 0; index < table.body.length; index++) {
      final bool isLastRow = index == table.body.length - 1;
      _printFullRow(doc, table, table.body[index], isLastRow, startPos, cursor,
          table.columns);
    }
    doc.applyStyles(doc.userStyles);

    if (settings.showFoot == 'lastPage' || settings.showFoot == 'everyPage') {
      for (final AutoTableRow row in table.foot) {
        _printRow(doc, table, row, cursor, table.columns);
      }
    }
  }

  autoTableAddTableBorder(doc, table, startPos, cursor);
  table.callEndPageHooks(doc, cursor);

  table.finalY = cursor.y;
  jsPdfDoc.pluginData[autoTableLastTableKey] = table;
  doc.applyStyles(doc.userStyles);
}

void _printTableWithHorizontalPageBreak(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos startPos,
  AutoTablePos cursor,
) {
  // calculate width of columns and render only those which can fit the page
  final List<AutoTableColumnFitResult> allColumnsCanFitResult =
      autoTableColumnsPerPage(doc, table);
  final AutoTableSettings settings = table.settings;

  if (settings.horizontalPageBreakBehaviour == 'afterAllRows') {
    for (int index = 0; index < allColumnsCanFitResult.length; index++) {
      final AutoTableColumnFitResult colsAndIndexes =
          allColumnsCanFitResult[index];
      doc.applyStyles(doc.userStyles);
      if (index > 0) {
        // Do not print the footers again: they were printed in this loop.
        _addPage(doc, table, startPos, cursor, colsAndIndexes.columns, true);
      } else {
        _printHead(doc, table, cursor, colsAndIndexes.columns);
      }
      _printBody(doc, table, startPos, cursor, colsAndIndexes.columns);
      _printFoot(doc, table, cursor, colsAndIndexes.columns);
    }
  } else {
    int lastRowIndexOfLastPage = -1;
    final AutoTableColumnFitResult? firstColumnsToFitResult =
        allColumnsCanFitResult.isNotEmpty ? allColumnsCanFitResult[0] : null;

    while (lastRowIndexOfLastPage < table.body.length - 1) {
      // Print the first columns, taking note of the last row printed
      int lastPrintedRowIndex = lastRowIndexOfLastPage;

      if (firstColumnsToFitResult != null) {
        doc.applyStyles(doc.userStyles);
        final List<AutoTableColumn> firstColumnsToFit =
            firstColumnsToFitResult.columns;
        if (lastRowIndexOfLastPage >= 0) {
          _addPage(doc, table, startPos, cursor, firstColumnsToFit, true);
        } else {
          _printHead(doc, table, cursor, firstColumnsToFit);
        }
        lastPrintedRowIndex = _printBodyWithoutPageBreaks(
            doc, table, lastRowIndexOfLastPage + 1, cursor, firstColumnsToFit);
        _printFoot(doc, table, cursor, firstColumnsToFit);
      }

      // Rows printed, so that the next columns do not print more than that
      final int maxNumberOfRows = lastPrintedRowIndex - lastRowIndexOfLastPage;

      // Print the next columns, never exceeding maxNumberOfRows
      for (final AutoTableColumnFitResult colsAndIndexes
          in allColumnsCanFitResult.skip(1)) {
        doc.applyStyles(doc.userStyles);
        _addPage(doc, table, startPos, cursor, colsAndIndexes.columns, true);
        _printBodyWithoutPageBreaks(doc, table, lastRowIndexOfLastPage + 1,
            cursor, colsAndIndexes.columns, maxNumberOfRows);
        _printFoot(doc, table, cursor, colsAndIndexes.columns);
      }

      if (lastPrintedRowIndex <= lastRowIndexOfLastPage) {
        // Upstream would loop forever when a row never fits a page.
        autoTableLog('A row could not fit an empty page; '
            'horizontal page break aborted');
        break;
      }
      lastRowIndexOfLastPage = lastPrintedRowIndex;
    }
  }
}

void _printHead(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos cursor,
  List<AutoTableColumn> columns,
) {
  final AutoTableSettings settings = table.settings;
  doc.applyStyles(doc.userStyles);
  if (settings.showHead == 'firstPage' || settings.showHead == 'everyPage') {
    for (final AutoTableRow row in table.head) {
      _printRow(doc, table, row, cursor, columns);
    }
  }
}

void _printBody(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos startPos,
  AutoTablePos cursor,
  List<AutoTableColumn> columns,
) {
  doc.applyStyles(doc.userStyles);
  for (int index = 0; index < table.body.length; index++) {
    final bool isLastRow = index == table.body.length - 1;
    _printFullRow(
        doc, table, table.body[index], isLastRow, startPos, cursor, columns);
  }
}

int _printBodyWithoutPageBreaks(
  AutoTableDocHandler doc,
  AutoTableResult table,
  int startRowIndex,
  AutoTablePos cursor,
  List<AutoTableColumn> columns, [
  int? maxNumberOfRows,
]) {
  doc.applyStyles(doc.userStyles);
  final int maxRows = maxNumberOfRows ?? table.body.length;
  final int endRowIndex = math.min(startRowIndex + maxRows, table.body.length);
  int lastPrintedRowIndex = -1;
  for (int index = startRowIndex; index < endRowIndex; index++) {
    final AutoTableRow row = table.body[index];
    final bool isLastRow = index == table.body.length - 1;
    final double remainingSpace =
        _getRemainingPageSpace(doc, table, isLastRow, cursor);
    if (row.canEntireRowFit(remainingSpace, columns)) {
      _printRow(doc, table, row, cursor, columns);
      lastPrintedRowIndex = index;
    } else {
      break;
    }
  }
  return lastPrintedRowIndex;
}

void _printFoot(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos cursor,
  List<AutoTableColumn> columns,
) {
  final AutoTableSettings settings = table.settings;
  doc.applyStyles(doc.userStyles);
  if (settings.showFoot == 'lastPage' || settings.showFoot == 'everyPage') {
    for (final AutoTableRow row in table.foot) {
      _printRow(doc, table, row, cursor, columns);
    }
  }
}

int _getRemainingLineCount(
  AutoTableCell cell,
  double remainingPageSpace,
  AutoTableDocHandler doc,
) {
  final double lineHeight = doc.getLineHeight(cell.styles.fontSize);
  final double vPadding = cell.padding('vertical');
  final int remainingLines =
      ((remainingPageSpace - vPadding) / lineHeight).floor();
  return math.max(0, remainingLines);
}

AutoTableRow _modifyRowToFit(
  AutoTableRow row,
  double remainingPageSpace,
  AutoTableResult table,
  AutoTableDocHandler doc,
) {
  final AutoTableRowCells cells = AutoTableRowCells();
  row.spansMultiplePages = true;
  row.height = 0;

  double rowHeight = 0;

  for (final AutoTableColumn column in table.columns) {
    final AutoTableCell? cell = row.cells[column.index];
    if (cell == null) continue;

    final AutoTableCell remainderCell = AutoTableCell.copyOf(cell)
      ..text = <String>[];

    final int remainingLineCount =
        _getRemainingLineCount(cell, remainingPageSpace, doc);
    if (cell.text.length > remainingLineCount) {
      remainderCell.text = cell.text.sublist(remainingLineCount);
      cell.text = cell.text.sublist(0, remainingLineCount);
    }

    final double scaleFactor = doc.scaleFactor();
    final double lineHeightFactor = doc.getLineHeightFactor();
    cell.contentHeight = cell.getContentHeight(scaleFactor, lineHeightFactor);

    if (cell.contentHeight >= remainingPageSpace) {
      cell.contentHeight = remainingPageSpace;
      // Shared styles object, as in upstream.
      remainderCell.styles.minCellHeight -= remainingPageSpace;
    }
    if (cell.contentHeight > row.height) row.height = cell.contentHeight;

    remainderCell.contentHeight =
        remainderCell.getContentHeight(scaleFactor, lineHeightFactor);
    if (remainderCell.contentHeight > rowHeight) {
      rowHeight = remainderCell.contentHeight;
    }

    cells[column.index] = remainderCell;
  }
  final AutoTableRow remainderRow =
      AutoTableRow(row.raw, -1, row.section, cells, spansMultiplePages: true);
  remainderRow.height = rowHeight;

  for (final AutoTableColumn column in table.columns) {
    final AutoTableCell? remainderCell = remainderRow.cells[column.index];
    if (remainderCell != null) remainderCell.height = remainderRow.height;
    final AutoTableCell? cell = row.cells[column.index];
    if (cell != null) cell.height = row.height;
  }

  return remainderRow;
}

bool _shouldPrintOnCurrentPage(
  AutoTableDocHandler doc,
  AutoTableRow row,
  double remainingPageSpace,
  AutoTableResult table,
) {
  final double pageHeight = doc.pageSize().height;
  final AutoTableMarginPadding margin = table.settings.margin;
  final double marginHeight = margin.top + margin.bottom;
  double maxRowHeight = pageHeight - marginHeight;
  if (row.section == 'body') {
    // Should also take into account that head and foot are not on every
    // page with some settings.
    maxRowHeight -=
        table.getHeadHeight(table.columns) + table.getFootHeight(table.columns);
  }

  final double minRowHeight = row.getMinimumRowHeight(table.columns, doc);
  final bool minRowFits = minRowHeight < remainingPageSpace;
  if (minRowHeight > maxRowHeight) {
    autoTableLog('Will not be able to print row ${row.index} correctly since '
        "it's minimum height is larger than page height");
    return true;
  }

  if (!minRowFits) return false;

  final bool rowHasRowSpanCell = row.hasRowSpan(table.columns);
  final bool rowHigherThanPage =
      row.getMaxCellHeight(table.columns) > maxRowHeight;
  if (rowHigherThanPage) {
    if (rowHasRowSpanCell) {
      autoTableLog('The content of row ${row.index} will not be drawn '
          'correctly since drawing rows with a height larger than the page '
          'height and has cells with rowspans is not supported.');
    }
    return true;
  }

  // A new page is required whenever a rowspan row doesn't fit a page.
  if (rowHasRowSpanCell) return false;

  if (table.settings.rowPageBreak == 'avoid') return false;

  // In all other cases print the row on current page
  return true;
}

void _printFullRow(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTableRow row,
  bool isLastRow,
  AutoTablePos startPos,
  AutoTablePos cursor,
  List<AutoTableColumn> columns,
) {
  final double remainingSpace =
      _getRemainingPageSpace(doc, table, isLastRow, cursor);
  if (row.canEntireRowFit(remainingSpace, columns)) {
    // The row fits in the current page
    _printRow(doc, table, row, cursor, columns);
  } else if (_shouldPrintOnCurrentPage(doc, row, remainingSpace, table)) {
    // The row gets split in two here, each piece in one page
    final AutoTableRow remainderRow =
        _modifyRowToFit(row, remainingSpace, table, doc);
    _printRow(doc, table, row, cursor, columns);
    _addPage(doc, table, startPos, cursor, columns);
    _printFullRow(
        doc, table, remainderRow, isLastRow, startPos, cursor, columns);
  } else {
    // The row gets printed entirely on the next page
    _addPage(doc, table, startPos, cursor, columns);
    _printFullRow(doc, table, row, isLastRow, startPos, cursor, columns);
  }
}

void _printRow(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTableRow row,
  AutoTablePos cursor,
  List<AutoTableColumn> columns,
) {
  cursor.x = table.settings.margin.left;
  for (final AutoTableColumn column in columns) {
    final AutoTableCell? cell = row.cells[column.index];
    if (cell == null) {
      cursor.x += column.width;
      continue;
    }
    doc.applyStyles(cell.styles);

    cell.x = cursor.x;
    cell.y = cursor.y;

    final bool result = table.callCellHooks(
        doc, table.hooks.willDrawCell, cell, row, column, cursor);
    if (!result) {
      cursor.x += column.width;
      continue;
    }

    _drawCellRect(doc, cell, cursor);

    final AutoTablePos textPos = cell.getTextPos();
    autoTableDrawText(
      doc.getDocument(),
      cell.text,
      textPos.x,
      textPos.y,
      AutoTableTextStyles(
        halign: cell.styles.halign,
        valign: cell.styles.valign,
        maxWidth: (cell.width - cell.padding('left') - cell.padding('right'))
            .ceilToDouble(),
        textOptions: cell.styles.textOptions,
      ),
    );

    table.callCellHooks(
        doc, table.hooks.didDrawCell, cell, row, column, cursor);

    cursor.x += column.width;
  }

  cursor.y += row.height;
}

void _drawCellRect(
  AutoTableDocHandler doc,
  AutoTableCell cell,
  AutoTablePos cursor,
) {
  final AutoTableCellStyles cellStyles = cell.styles;

  // https://github.com/simonbengtsson/jsPDF-AutoTable/issues/774
  doc.getDocument().setFillColor(doc.getDocument().getFillColor());

  final Object lineWidth = cellStyles.lineWidth;
  if (lineWidth is num) {
    // Draw cell background with normal borders
    final String? fillStyle =
        autoTableFillStyle(lineWidth.toDouble(), cellStyles.fillColor);
    if (fillStyle != null) {
      doc.rect(cell.x, cursor.y, cell.width, cell.height, fillStyle);
    }
  } else if (lineWidth is AutoTableLineWidths) {
    // Draw cell background
    if (autoTableTruthyColor(cellStyles.fillColor)) {
      doc.rect(cell.x, cursor.y, cell.width, cell.height, 'F');
    }
    // Draw cell individual borders
    _drawCellBorders(doc, cell, cursor, lineWidth);
  }
}

/// Draws the specified borders, centered on the cell's edges and lengthened
/// to overlap with neighbours for sharp corners.
void _drawCellBorders(
  AutoTableDocHandler doc,
  AutoTableCell cell,
  AutoTablePos cursor,
  AutoTableLineWidths lineWidth,
) {
  void drawLine(double width, double x1, double y1, double x2, double y2) {
    doc.getDocument().setLineWidth(width);
    doc.getDocument().line(x1, y1, x2, y2, 'S');
  }

  if (lineWidth.top != 0) {
    double x1 = cursor.x;
    final double y1 = cursor.y;
    double x2 = cursor.x + cell.width;
    final double y2 = cursor.y;
    if (lineWidth.right != 0) x2 += 0.5 * lineWidth.right;
    if (lineWidth.left != 0) x1 -= 0.5 * lineWidth.left;
    drawLine(lineWidth.top, x1, y1, x2, y2);
  }

  if (lineWidth.bottom != 0) {
    double x1 = cursor.x;
    final double y1 = cursor.y + cell.height;
    double x2 = cursor.x + cell.width;
    final double y2 = cursor.y + cell.height;
    if (lineWidth.right != 0) x2 += 0.5 * lineWidth.right;
    if (lineWidth.left != 0) x1 -= 0.5 * lineWidth.left;
    drawLine(lineWidth.bottom, x1, y1, x2, y2);
  }

  if (lineWidth.left != 0) {
    final double x1 = cursor.x;
    double y1 = cursor.y;
    final double x2 = cursor.x;
    double y2 = cursor.y + cell.height;
    if (lineWidth.top != 0) y1 -= 0.5 * lineWidth.top;
    if (lineWidth.bottom != 0) y2 += 0.5 * lineWidth.bottom;
    drawLine(lineWidth.left, x1, y1, x2, y2);
  }

  if (lineWidth.right != 0) {
    final double x1 = cursor.x + cell.width;
    double y1 = cursor.y;
    final double x2 = cursor.x + cell.width;
    double y2 = cursor.y + cell.height;
    if (lineWidth.top != 0) y1 -= 0.5 * lineWidth.top;
    if (lineWidth.bottom != 0) y2 += 0.5 * lineWidth.bottom;
    drawLine(lineWidth.right, x1, y1, x2, y2);
  }
}

double _getRemainingPageSpace(
  AutoTableDocHandler doc,
  AutoTableResult table,
  bool isLastRow,
  AutoTablePos cursor,
) {
  double bottomContentHeight = table.settings.margin.bottom;
  final String showFoot = table.settings.showFoot;
  if (showFoot == 'everyPage' || (showFoot == 'lastPage' && isLastRow)) {
    bottomContentHeight += table.getFootHeight(table.columns);
  }
  return doc.pageSize().height - cursor.y - bottomContentHeight;
}

void _addPage(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos startPos,
  AutoTablePos cursor, [
  List<AutoTableColumn> columns = const <AutoTableColumn>[],
  bool suppressFooter = false,
]) {
  doc.applyStyles(doc.userStyles);
  if (table.settings.showFoot == 'everyPage' && !suppressFooter) {
    for (final AutoTableRow row in table.foot) {
      _printRow(doc, table, row, cursor, columns);
    }
  }

  // Add user content just before adding the new page so it is drawn above
  // other things on the page.
  table.callEndPageHooks(doc, cursor);

  final AutoTableMarginPadding margin = table.settings.margin;
  autoTableAddTableBorder(doc, table, startPos, cursor);
  _nextPage(doc);
  table.pageNumber++;
  cursor.x = margin.left;
  cursor.y = margin.top;
  startPos.y = margin.top;

  // call willDrawPage hooks before any content is added to the page
  table.callWillDrawPageHooks(doc, cursor);

  if (table.settings.showHead == 'everyPage') {
    for (final AutoTableRow row in table.head) {
      _printRow(doc, table, row, cursor, columns);
    }
    doc.applyStyles(doc.userStyles);
  }
}

bool _nextPage(AutoTableDocHandler doc) {
  final int current = doc.pageNumber();
  doc.setPage(current + 1);
  final int newCurrent = doc.pageNumber();

  if (newCurrent == current) {
    doc.addPage();
    return true;
  }
  return false;
}
