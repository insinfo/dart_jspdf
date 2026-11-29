// Port of jsPDF-AutoTable v5.0.9 `src/tableCalculator.ts`
// (MIT, Simon Bengtsson).

import '../../jspdf.dart';
import 'common.dart';
import 'config.dart';
import 'input_parser.dart';
import 'models.dart';
import 'width_calculator.dart';

/// Builds the table model from [input] and calculates the column widths
/// and row heights (`createTable`).
AutoTableResult autoTableCreateTable(JsPdf jsPdfDoc, AutoTableInput input) {
  final AutoTableDocHandler doc = AutoTableDocHandler(jsPdfDoc);
  final double sf = doc.scaleFactor();
  final AutoTableContentInput content = input.content;
  final List<AutoTableColumn> columns = _createColumns(content.columns);

  // If no head or foot is set, try generating it with content from columns.
  if (content.head.isEmpty) {
    final Map<String, Object?>? sectionRow =
        _generateSectionRow(columns, 'head');
    if (sectionRow != null) content.head.add(sectionRow);
  }
  if (content.foot.isEmpty) {
    final Map<String, Object?>? sectionRow =
        _generateSectionRow(columns, 'foot');
    if (sectionRow != null) content.foot.add(sectionRow);
  }

  final String theme = input.settings.theme;
  final AutoTableStylesProps styles = input.styles;
  final AutoTableResult table = AutoTableResult(
    id: input.id,
    settings: input.settings,
    styles: styles,
    hooks: input.hooks,
    columns: columns,
    head: _parseSection('head', content.head, columns, styles, theme, sf),
    body: _parseSection('body', content.body, columns, styles, theme, sf),
    foot: _parseSection('foot', content.foot, columns, styles, theme, sf),
  );

  autoTableCalculateWidths(doc, table);
  doc.applyStyles(doc.userStyles);
  return table;
}

class _RowSpanLeft {
  int left;
  int times;
  _RowSpanLeft(this.left, this.times);
}

Object? _rawCellOf(Object? rawRow, AutoTableColumn column, int listIndex) {
  if (rawRow is AutoTableHtmlRowInput) {
    return listIndex >= 0 && listIndex < rawRow.cells.length
        ? rawRow.cells[listIndex]
        : null;
  }
  if (rawRow is List) {
    return listIndex >= 0 && listIndex < rawRow.length
        ? rawRow[listIndex]
        : null;
  }
  if (rawRow is Map) {
    final Object key = column.dataKey;
    if (rawRow.containsKey(key)) return rawRow[key];
    final String keyString = key.toString();
    if (rawRow.containsKey(keyString)) return rawRow[keyString];
    final int? keyInt = int.tryParse(keyString);
    return keyInt != null ? rawRow[keyInt] : null;
  }
  return null;
}

List<AutoTableRow> _parseSection(
  String sectionName,
  List<Object?> sectionRows,
  List<AutoTableColumn> columns,
  AutoTableStylesProps styleProps,
  String theme,
  double scaleFactor,
) {
  final Map<int, _RowSpanLeft> rowSpansLeftForColumn = <int, _RowSpanLeft>{};
  final List<AutoTableRow> result = <AutoTableRow>[];
  for (int rowIndex = 0; rowIndex < sectionRows.length; rowIndex++) {
    final Object? rawRow = sectionRows[rowIndex];
    int skippedRowForRowSpans = 0;
    final AutoTableRowCells cells = AutoTableRowCells();

    int colSpansAdded = 0;
    int columnSpansLeft = 0;
    for (final AutoTableColumn column in columns) {
      final _RowSpanLeft? spans = rowSpansLeftForColumn[column.index];
      if (spans == null || spans.left == 0) {
        if (columnSpansLeft == 0) {
          final Object? rawCell = _rawCellOf(rawRow, column,
              column.index - colSpansAdded - skippedRowForRowSpans);

          Object? cellInputStyles;
          if (rawCell is AutoTableCellDef) {
            cellInputStyles = rawCell.styles;
          } else if (rawCell is Map) {
            cellInputStyles = rawCell['styles'];
          }
          final AutoTableCellStyles styles = _cellStyles(
            sectionName,
            column,
            rowIndex,
            theme,
            styleProps,
            scaleFactor,
            AutoTableStyles.normalize(cellInputStyles),
          );
          final AutoTableCell cell =
              AutoTableCell(rawCell, styles, sectionName);
          // dataKey is kept for backwards compatibility in hooks.
          cells[column.dataKey] = cell;
          cells[column.index] = cell;

          columnSpansLeft = cell.colSpan - 1;
          rowSpansLeftForColumn[column.index] =
              _RowSpanLeft(cell.rowSpan - 1, columnSpansLeft);
        } else {
          columnSpansLeft--;
          colSpansAdded++;
        }
      } else {
        spans.left--;
        columnSpansLeft = spans.times;
        skippedRowForRowSpans++;
      }
    }
    result.add(AutoTableRow(rawRow, rowIndex, sectionName, cells));
  }
  return result;
}

Map<String, Object?>? _generateSectionRow(
  List<AutoTableColumn> columns,
  String section,
) {
  final Map<String, Object?> sectionRow = <String, Object?>{};
  for (final AutoTableColumn col in columns) {
    if (col.raw != null) {
      final Object? title = _getSectionTitle(section, col.raw);
      if (title != null) sectionRow[col.dataKey.toString()] = title;
    }
  }
  return sectionRow.isNotEmpty ? sectionRow : null;
}

Object? _getSectionTitle(String section, Object? column) {
  if (section == 'head') {
    if (column is AutoTableColumnDef) return column.header;
    if (column is Map) return column['header'];
    if (column is String || column is num) return column;
  } else if (section == 'foot') {
    if (column is AutoTableColumnDef) return column.footer;
    if (column is Map) return column['footer'];
  }
  return null;
}

List<AutoTableColumn> _createColumns(List<Object?> columns) {
  final List<AutoTableColumn> result = <AutoTableColumn>[];
  for (int index = 0; index < columns.length; index++) {
    final Object? input = columns[index];
    Object key = index;
    if (input is AutoTableColumnDef) {
      key = input.dataKey ?? index;
    } else if (input is Map) {
      key = input['dataKey'] ?? index;
    }
    result.add(AutoTableColumn(key, input, index));
  }
  return result;
}

AutoTableCellStyles _cellStyles(
  String sectionName,
  AutoTableColumn column,
  int rowIndex,
  String themeName,
  AutoTableStylesProps styles,
  double scaleFactor,
  Map<String, Object?> cellInputStyles,
) {
  final Map<String, Map<String, Object?>> theme = autoTableTheme(themeName);
  Map<String, Object?>? sectionStyles;
  if (sectionName == 'head') {
    sectionStyles = styles.headStyles;
  } else if (sectionName == 'body') {
    sectionStyles = styles.bodyStyles;
  } else if (sectionName == 'foot') {
    sectionStyles = styles.footStyles;
  }
  final Map<String, Object?> otherStyles = <String, Object?>{
    ...?theme['table'],
    ...?theme[sectionName],
    ...styles.styles,
    ...?sectionStyles,
  };
  final Map<String, Object?> columnStyles =
      styles.columnStylesFor(column) ?? <String, Object?>{};
  final Map<String, Object?> colStyles =
      sectionName == 'body' ? columnStyles : <String, Object?>{};
  final Map<String, Object?> rowStyles =
      sectionName == 'body' && rowIndex % 2 == 0
          ? <String, Object?>{
              ...?theme['alternateRow'],
              ...styles.alternateRowStyles,
            }
          : <String, Object?>{};
  final Map<String, Object?> defaults = autoTableDefaultStyles(scaleFactor);
  final Map<String, Object?> merged = <String, Object?>{
    ...defaults,
    ...otherStyles,
    ...rowStyles,
    ...colStyles,
    ...cellInputStyles,
  };
  return AutoTableCellStyles.fromMap(merged, defaults);
}
