// Non-browser fallback for DOM based HTML table parsing.

import 'html_parser.dart';

/// Parses a DOM table (Web only). Outside the browser this always returns
/// `null`, meaning that [input] (a CSS selector or DOM element) cannot be
/// handled.
AutoTableHtmlContent? autoTableParseDomTable(
  Object input, {
  required List<String> supportedFonts,
  required double scaleFactor,
  bool includeHiddenHtml = false,
  bool useCss = false,
}) =>
    null;
