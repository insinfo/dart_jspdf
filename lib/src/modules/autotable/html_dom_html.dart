// Browser implementation of DOM based HTML table parsing (port of the DOM
// part of jsPDF-AutoTable v5.0.9 `src/htmlParser.ts`, MIT, Simon Bengtsson).

import 'dart:html' as html;

import 'config.dart';
import 'css_parser.dart';
import 'html_parser.dart';

class _DomCssElement implements AutoTableCssElement {
  final html.Element element;
  html.CssStyleDeclaration? _style;

  _DomCssElement(this.element);

  @override
  String getStyle(String property) =>
      (_style ??= element.getComputedStyle()).getPropertyValue(property);

  @override
  AutoTableCssElement? get parentElement {
    final html.Element? parent = element.parent;
    return parent == null ? null : _DomCssElement(parent);
  }
}

/// Parses a DOM table given as a [html.TableElement] or a CSS selector.
/// Returns `null` when [input] is neither.
AutoTableHtmlContent? autoTableParseDomTable(
  Object input, {
  required List<String> supportedFonts,
  required double scaleFactor,
  bool includeHiddenHtml = false,
  bool useCss = false,
}) {
  html.Element? element;
  if (input is String) {
    try {
      element = html.document.querySelector(input);
    } catch (_) {
      element = null;
    }
  } else if (input is html.Element) {
    element = input;
  } else {
    return null;
  }

  final AutoTableHtmlContent content = AutoTableHtmlContent();
  if (element is! html.TableElement) {
    autoTableLog('Html table could not be found with input: $input');
    return content;
  }

  for (final html.TableRowElement row in element.rows) {
    final String? tagName = row.parent?.tagName.toLowerCase();
    final AutoTableHtmlRowInput? parsed = _parseRowContent(
        supportedFonts, scaleFactor, row, includeHiddenHtml, useCss);
    if (parsed == null) continue;
    if (tagName == 'thead') {
      content.head.add(parsed);
    } else if (tagName == 'tfoot') {
      content.foot.add(parsed);
    } else {
      // Add to body both if parent is tbody or table
      content.body.add(parsed);
    }
  }
  return content;
}

AutoTableHtmlRowInput? _parseRowContent(
  List<String> supportedFonts,
  double scaleFactor,
  html.TableRowElement row,
  bool includeHidden,
  bool useCss,
) {
  final AutoTableHtmlRowInput resultRow = AutoTableHtmlRowInput(row);
  for (final html.TableCellElement cell in row.cells) {
    final html.CssStyleDeclaration style = cell.getComputedStyle();
    if (includeHidden || style.display != 'none') {
      resultRow.cells.add(AutoTableCellDef(
        rowSpan: cell.rowSpan,
        colSpan: cell.colSpan,
        styles: useCss
            ? autoTableParseCss(
                supportedFonts, _DomCssElement(cell), scaleFactor)
            : null,
        element: cell,
        // Work on a clone so the source table is never modified.
        content: autoTableHtmlCellText(
            (cell.clone(true) as html.Element).innerHtml ?? ''),
      ));
    }
  }
  final html.CssStyleDeclaration style = row.getComputedStyle();
  if (resultRow.cells.isNotEmpty &&
      (includeHidden || style.display != 'none')) {
    return resultRow;
  }
  return null;
}
