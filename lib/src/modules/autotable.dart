/// Tables for [JsPdf]: a pure Dart port of jsPDF-AutoTable v5.0.9
/// (MIT, Copyright (c) 2014 Simon Bengtsson,
/// https://github.com/simonbengtsson/jsPDF-AutoTable).
///
/// ```dart
/// final JsPdf doc = JsPdf();
/// doc.autoTable(<String, dynamic>{
///   'head': <List<String>>[<String>['Name', 'Email', 'Country']],
///   'body': <List<String>>[
///     <String>['David', 'david@example.com', 'Sweden'],
///     <String>['Castille', 'castille@example.com', 'Spain'],
///   ],
///   'startY': 20,
///   'theme': 'grid',
/// });
/// print(doc.lastAutoTable!.finalY);
/// ```
///
/// The same options are available typed through [AutoTableOptions].
library;

import '../jspdf.dart';
import 'autotable/autotable_text.dart';
import 'autotable/common.dart';
import 'autotable/config.dart';
import 'autotable/html_parser.dart';
import 'autotable/input_parser.dart';
import 'autotable/models.dart';
import 'autotable/table_calculator.dart';
import 'autotable/table_drawer.dart';

export 'autotable/autotable_text.dart' show AutoTableTextStyles;
export 'autotable/config.dart';
export 'autotable/css_parser.dart' show AutoTableCssElement;
export 'autotable/html_parser.dart'
    show AutoTableHtmlContent, AutoTableHtmlNode, autoTableParseHtmlMarkup;
export 'autotable/models.dart';

/// Draws a table on [doc] and returns [doc] (`autoTable(doc, options)`).
///
/// [options] is an [AutoTableOptions] or a JS-like `Map<String, dynamic>`
/// with the same keys as jsPDF-AutoTable (`head`, `body`, `foot`,
/// `columns`, `html`, `startY`, `margin`, `theme`, `styles`, `headStyles`,
/// `columnStyles`, hooks, ...). Global and per-document defaults (see
/// [autoTableSetDefaults]) are merged first.
JsPdf autoTable(JsPdf doc, Object options) {
  final AutoTableInput input = autoTableParseInput(doc, options);
  final AutoTableResult table = autoTableCreateTable(doc, input);
  autoTableDrawTable(doc, table);
  return doc;
}

/// Parses [options] and lays out the table without drawing it
/// (`__createTable`, experimental upstream).
AutoTableResult createAutoTable(JsPdf doc, Object options) =>
    autoTableCreateTable(doc, autoTableParseInput(doc, options));

/// Draws a table created by [createAutoTable] (`__drawTable`).
void drawAutoTable(JsPdf doc, AutoTableResult table) =>
    autoTableDrawTable(doc, table);

/// Sets default options for every table (`jsPDF.autoTableSetDefaults`), or
/// only for tables of [doc] when given (`doc.autoTableSetDefaults`).
/// [defaults] is an [AutoTableOptions], a map, or `null` to clear.
void autoTableSetDefaults(Object? defaults, [JsPdf? doc]) =>
    AutoTableDocHandler.setDefaults(defaults, doc);

/// Draws [text] (`String` or `List<String>`) at [x]/[y] (top of the first
/// line) with `halign`/`valign` support. [styles] is an
/// [AutoTableTextStyles] or a map.
JsPdf autoTableText(
  JsPdf doc,
  Object text,
  double x,
  double y, [
  Object? styles,
]) =>
    autoTableDrawText(doc, text, x, y, styles);

/// Result of [autoTableHtmlToJson].
class AutoTableHtmlJson {
  /// Contents of the first head row.
  final List<Object?> columns;

  /// Body rows.
  final List<AutoTableHtmlRowInput> rows;

  /// Body rows (same as [rows]).
  List<AutoTableHtmlRowInput> get data => rows;

  /// Creates a result.
  const AutoTableHtmlJson(this.columns, this.rows);
}

/// Converts an HTML table into rows (`doc.autoTableHtmlToJson`). [table]
/// is markup, an [AutoTableHtmlNode] or — on the Web — a DOM table element
/// or selector. Returns `null` when the input needs a browser.
AutoTableHtmlJson? autoTableHtmlToJson(
  JsPdf doc,
  Object table, [
  bool includeHiddenElements = false,
]) =>
    _htmlToJson(doc, table, includeHiddenElements);

AutoTableHtmlJson? _htmlToJson(
  JsPdf doc,
  Object table,
  bool includeHiddenElements,
) {
  final AutoTableHtmlContent? content = autoTableParseHtml(
    AutoTableDocHandler(doc),
    table,
    includeHiddenHtml: includeHiddenElements,
  );
  if (content == null) {
    autoTableLog('Cannot run autoTableHtmlToJson in non browser environment');
    return null;
  }
  final List<Object?> columns = content.head.isEmpty
      ? <Object?>[]
      : content.head[0].cells.map((AutoTableCellDef c) => c.content).toList();
  return AutoTableHtmlJson(columns, content.body);
}

/// jsPDF-AutoTable plugin methods on [JsPdf].
extension JsPdfAutoTable on JsPdf {
  /// Draws a table (`doc.autoTable(options)`); see the top-level
  /// [autoTable].
  JsPdf autoTable(Object options) {
    final AutoTableInput input = autoTableParseInput(this, options);
    autoTableDrawTable(this, autoTableCreateTable(this, input));
    return this;
  }

  /// Last table drawn on this document (`doc.lastAutoTable`), or `null`.
  AutoTableResult? get lastAutoTable {
    final Object? table = pluginData[autoTableLastTableKey];
    return table is AutoTableResult ? table : null;
  }

  /// Replaces or clears (`null`) the last table, which is used to place a
  /// following table without `startY`.
  set lastAutoTable(AutoTableResult? table) {
    if (table == null) {
      pluginData.remove(autoTableLastTableKey);
    } else {
      pluginData[autoTableLastTableKey] = table;
    }
  }

  /// Sets default options for the tables of this document.
  JsPdf autoTableSetDefaults(Object? defaults) {
    AutoTableDocHandler.setDefaults(defaults, this);
    return this;
  }

  /// See the top-level [autoTableText].
  JsPdf autoTableText(Object text, double x, double y, [Object? styles]) =>
      autoTableDrawText(this, text, x, y, styles);

  /// See the top-level [autoTableHtmlToJson].
  AutoTableHtmlJson? autoTableHtmlToJson(
    Object table, [
    bool includeHiddenElements = false,
  ]) =>
      _htmlToJson(this, table, includeHiddenElements);
}
