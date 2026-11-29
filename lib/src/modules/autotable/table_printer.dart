// Port of jsPDF-AutoTable v5.0.9 `src/tablePrinter.ts`
// (MIT, Simon Bengtsson).

import 'common.dart';
import 'models.dart';

/// Columns that fit on one horizontal page (`ColumnFitInPageResult`).
class AutoTableColumnFitResult {
  /// Indexes of the columns.
  final List<int> colIndexes;

  /// The columns.
  final List<AutoTableColumn> columns;

  /// Index of the last non-repeated column.
  final int lastIndex;

  /// Creates a result.
  const AutoTableColumnFitResult(this.colIndexes, this.columns, this.lastIndex);
}

AutoTableColumnFitResult _getColumnsCanFitInPage(
  AutoTableDocHandler doc,
  AutoTableResult table, {
  int start = 0,
}) {
  double remainingWidth = autoTablePageAvailableWidth(doc, table);

  // Column data keys to repeat
  final Set<int> repeatColumns = <int>{};
  final List<int> colIndexes = <int>[];
  final List<AutoTableColumn> columns = <AutoTableColumn>[];

  final Object? repeatSetting = table.settings.horizontalPageBreakRepeat;
  List<Object?> horizontalPageBreakRepeat = <Object?>[];
  if (repeatSetting is List) {
    horizontalPageBreakRepeat = repeatSetting;
  } else if (repeatSetting is String || repeatSetting is num) {
    // It can be a single value of type string or number (even 0).
    horizontalPageBreakRepeat = <Object?>[repeatSetting];
  }

  for (final Object? field in horizontalPageBreakRepeat) {
    AutoTableColumn? col;
    for (final AutoTableColumn item in table.columns) {
      if (item.dataKey == field || item.index == field) {
        col = item;
        break;
      }
    }
    if (col != null && !repeatColumns.contains(col.index)) {
      repeatColumns.add(col.index);
      colIndexes.add(col.index);
      columns.add(table.columns[col.index]);
      remainingWidth -= col.wrappedWidth;
    }
  }

  bool first = true;
  int i = start;
  while (i < table.columns.length) {
    // Prevent duplicates
    if (repeatColumns.contains(i)) {
      i++;
      continue;
    }

    final double colWidth = table.columns[i].wrappedWidth;

    // Take at least one column even if it doesn't fit
    if (first || remainingWidth >= colWidth) {
      first = false;
      colIndexes.add(i);
      columns.add(table.columns[i]);
      remainingWidth -= colWidth;
    } else {
      break;
    }
    i++;
  }

  return AutoTableColumnFitResult(colIndexes, columns, i - 1);
}

/// Groups the columns into horizontal pages
/// (`calculateAllColumnsCanFitInPage`).
List<AutoTableColumnFitResult> autoTableColumnsPerPage(
  AutoTableDocHandler doc,
  AutoTableResult table,
) {
  final List<AutoTableColumnFitResult> allResults =
      <AutoTableColumnFitResult>[];
  for (int i = 0; i < table.columns.length; i++) {
    final AutoTableColumnFitResult result =
        _getColumnsCanFitInPage(doc, table, start: i);
    if (result.columns.isNotEmpty) {
      allResults.add(result);
      i = result.lastIndex;
    }
  }
  return allResults;
}
