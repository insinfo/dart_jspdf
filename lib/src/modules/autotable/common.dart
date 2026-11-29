// Port of jsPDF-AutoTable v5.0.9 `src/common.ts` and
// `src/documentHandler.ts` (MIT, Simon Bengtsson).

import '../../fonts.dart';
import '../../jspdf.dart';
import '../split_text_to_size.dart';
import 'config.dart';
import 'models.dart';

/// `pluginData` key holding the last drawn table (`doc.lastAutoTable`).
const String autoTableLastTableKey = 'autoTable.lastAutoTable';

/// `pluginData` key holding the per-document defaults
/// (`doc.__autoTableDocumentDefaults`).
const String autoTableDocumentDefaultsKey = 'autoTable.documentDefaults';

Map<String, Object?> _globalDefaults = <String, Object?>{};

/// JavaScript truthiness for numbers (`0` and `NaN` are falsy).
bool autoTableTruthyNum(num? value) =>
    value != null && value != 0 && !value.isNaN;

/// JavaScript `Math.round` (halves round towards +∞).
double autoTableJsRound(double value) => (value + 0.5).floorToDouble();

/// Thin wrapper around [JsPdf] (`DocHandler`). A new handler snapshots the
/// user's current styles so they can be restored after drawing.
class AutoTableDocHandler {
  /// Wrapped document.
  final JsPdf document;

  /// Styles active when the handler was created.
  final Map<String, Object?> userStyles;

  /// Wraps [document] and records its current styles.
  AutoTableDocHandler(this.document)
      : userStyles = <String, Object?>{
          'textColor': document.getTextColor(),
          'fontSize': document.getFontSize(),
          'fontStyle': document.getFont().fontStyle,
          'font': document.getFont().fontName,
          'lineWidth': document.getLineWidth(),
          'lineColor': document.getDrawColor(),
        };

  /// Sets the global (`doc == null`) or per-document defaults.
  static void setDefaults(Object? defaults, [JsPdf? doc]) {
    final Map<String, Object?> normalized =
        AutoTableOptions.normalize(defaults);
    if (doc != null) {
      doc.pluginData[autoTableDocumentDefaultsKey] = normalized;
    } else {
      _globalDefaults = normalized;
    }
  }

  static List<Object?>? _unifyColor(Object? c) {
    if (c is List) return c;
    if (c is num) return <Object?>[c, c, c];
    if (c is String) return <Object?>[c];
    return null;
  }

  static void _applyColor(
    Object? color,
    void Function(dynamic ch1, [dynamic ch2, dynamic ch3, dynamic ch4]) setter,
  ) {
    final List<Object?>? c = _unifyColor(color);
    if (c == null || c.isEmpty) return;
    switch (c.length) {
      case 1:
        setter(c[0]);
      case 2:
        setter(c[0], c[1]);
      case 3:
        setter(c[0], c[1], c[2]);
      default:
        setter(c[0], c[1], c[2], c[3]);
    }
  }

  /// Applies [styles] (a style map, [AutoTableStyles] or
  /// [AutoTableCellStyles]) to the document. With [fontOnly] only the font
  /// family, style and size are applied.
  void applyStyles(Object styles, [bool fontOnly = false]) {
    final Map<String, Object?> s = styles is Map<String, Object?>
        ? styles
        : AutoTableStyles.normalize(styles);
    final PdfFont current = document.getFont();
    String fontName = current.fontName;
    String fontStyle = current.fontStyle;
    final Object? font = s['font'];
    final Object? style = s['fontStyle'];
    if (font is String && font.isNotEmpty) fontName = font;
    if (style is String && style.isNotEmpty) {
      fontStyle = style;
      // Fall back to an available style of custom fonts that lack, for
      // example, a bold variant (upstream issue #653).
      final List<String>? available =
          getFontList()[fontName] ?? getFontList()[fontName.toLowerCase()];
      if (available != null &&
          available.isNotEmpty &&
          !available.contains(fontStyle)) {
        fontStyle = available.first;
      }
    }
    document.setFont(fontName, fontStyle: fontStyle);

    final Object? fontSize = s['fontSize'];
    if (fontSize is num && autoTableTruthyNum(fontSize)) {
      document.setFontSize(fontSize.toDouble());
    }

    if (fontOnly) return;

    _applyColor(s['fillColor'], document.setFillColor);
    _applyColor(s['textColor'], document.setTextColor);
    _applyColor(s['lineColor'], document.setDrawColor);

    final Object? lineWidth = s['lineWidth'];
    if (lineWidth is num) document.setLineWidth(lineWidth.toDouble());
  }

  /// Splits [text] into lines that fit [size].
  List<String> splitTextToSize(Object text, double size, {double? fontSize}) =>
      List<String>.of(document.splitTextToSize(text, size, fontSize: fontSize));

  /// Adds a rectangle with style `'S'`, `'F'`, `'DF'` or `'FD'`.
  void rect(double x, double y, double width, double height, String style) {
    document.rect(x, y, width, height, style);
  }

  /// Last table drawn on the document.
  AutoTableResult? getLastAutoTable() {
    final Object? last = document.pluginData[autoTableLastTableKey];
    return last is AutoTableResult ? last : null;
  }

  /// Width of [text] with the current font.
  double getTextWidth(String text) => document.getTextWidth(text);

  /// The wrapped document.
  JsPdf getDocument() => document;

  /// Sets the active page.
  void setPage(int page) => document.setPage(page);

  /// Adds a page.
  void addPage() => document.addPage();

  /// Fonts and their styles.
  Map<String, List<String>> getFontList() => document.getFontList();

  /// Global defaults.
  Map<String, Object?> getGlobalOptions() => _globalDefaults;

  /// Per-document defaults.
  Map<String, Object?> getDocumentOptions() {
    final Object? options = document.pluginData[autoTableDocumentDefaultsKey];
    return options is Map<String, Object?> ? options : <String, Object?>{};
  }

  /// Size of the current page in document units.
  ({double width, double height}) pageSize() =>
      (width: document.getPageWidth(), height: document.getPageHeight());

  /// Points per document unit.
  double scaleFactor() => document.scaleFactor;

  /// Line height factor of the document.
  double getLineHeightFactor() => document.getLineHeightFactor();

  /// Line height for [fontSize] in document units.
  double getLineHeight(double fontSize) =>
      (fontSize / scaleFactor()) * getLineHeightFactor();

  /// Current page number.
  int pageNumber() => document.getCurrentPageInfo().pageNumber;
}

/// Width of the widest line of [text] using [styles] (`getStringWidth`).
double autoTableStringWidth(
  Object text,
  Object styles,
  AutoTableDocHandler doc,
) {
  doc.applyStyles(styles, true);
  final List<String> lines = text is List
      ? text.map((dynamic e) => e.toString()).toList()
      : <String>[text.toString()];
  double widest = 0;
  for (final String line in lines) {
    final double w = doc.getTextWidth(line);
    if (w > widest) widest = w;
  }
  return widest;
}

/// Draws the outer table border (`addTableBorder`).
void autoTableAddTableBorder(
  AutoTableDocHandler doc,
  AutoTableResult table,
  AutoTablePos startPos,
  AutoTablePos cursor,
) {
  final double lineWidth = table.settings.tableLineWidth;
  final Object? lineColor = table.settings.tableLineColor;
  doc.applyStyles(
      <String, Object?>{'lineWidth': lineWidth, 'lineColor': lineColor});
  final String? fillStyle = autoTableFillStyle(lineWidth, false);
  if (fillStyle != null) {
    doc.rect(
      startPos.x,
      startPos.y,
      table.getWidth(doc.pageSize().width),
      cursor.y - startPos.y,
      fillStyle,
    );
  }
}

/// Rect style for a border width and fill color (`getFillStyle`).
String? autoTableFillStyle(double lineWidth, Object? fillColor) {
  final bool drawLine = lineWidth > 0;
  final bool drawBackground = _truthyColor(fillColor) || fillColor == 0;
  if (drawLine && drawBackground) return 'DF';
  if (drawLine) return 'S';
  if (drawBackground) return 'F';
  return null;
}

bool _truthyColor(Object? color) {
  if (color == null || color == false) return false;
  if (color is num) return autoTableTruthyNum(color);
  if (color is String) return color.isNotEmpty;
  return true;
}

/// Whether [color] is truthy in JavaScript terms.
bool autoTableTruthyColor(Object? color) => _truthyColor(color);

double? _num(Object? value) => value is num ? value.toDouble() : null;

/// Resolves a margin/padding input (`parseSpacing`): a number, a list of
/// 1–4 numbers, a map/[AutoTableSpacing] with `top`, `right`, `bottom`,
/// `left`, `horizontal`, `vertical`, or an [AutoTableMarginPadding].
AutoTableMarginPadding autoTableParseSpacing(
  Object? value,
  double defaultValue,
) {
  // `value = value || defaultValue`
  Object? v = value;
  if (v == null ||
      v == false ||
      (v is num && !autoTableTruthyNum(v)) ||
      v == '') {
    v = defaultValue;
  }
  if (v is List) {
    final List<double> l = v.map((dynamic e) => _num(e) ?? double.nan).toList();
    if (l.length >= 4) {
      return AutoTableMarginPadding(
          top: l[0], right: l[1], bottom: l[2], left: l[3]);
    } else if (l.length == 3) {
      return AutoTableMarginPadding(
          top: l[0], right: l[1], bottom: l[2], left: l[1]);
    } else if (l.length == 2) {
      return AutoTableMarginPadding(
          top: l[0], right: l[1], bottom: l[0], left: l[1]);
    } else if (l.length == 1) {
      v = v[0];
    } else {
      v = defaultValue;
    }
  }

  if (v is AutoTableMarginPadding) {
    return AutoTableMarginPadding(
        top: v.top, right: v.right, bottom: v.bottom, left: v.left);
  }
  if (v is AutoTableSpacing || v is Map) {
    double? top, right, bottom, left, horizontal, vertical;
    if (v is AutoTableSpacing) {
      top = v.top;
      right = v.right;
      bottom = v.bottom;
      left = v.left;
      horizontal = v.horizontal;
      vertical = v.vertical;
    } else if (v is Map) {
      top = _num(v['top']);
      right = _num(v['right']);
      bottom = _num(v['bottom']);
      left = _num(v['left']);
      horizontal = _num(v['horizontal']);
      vertical = _num(v['vertical']);
    }
    if (vertical != null) {
      top = vertical;
      bottom = vertical;
    }
    if (horizontal != null) {
      right = horizontal;
      left = horizontal;
    }
    return AutoTableMarginPadding(
      left: left ?? defaultValue,
      top: top ?? defaultValue,
      right: right ?? defaultValue,
      bottom: bottom ?? defaultValue,
    );
  }

  final double n = v is num ? v.toDouble() : defaultValue;
  return AutoTableMarginPadding(top: n, right: n, bottom: n, left: n);
}

/// Page width minus the horizontal margins (`getPageAvailableWidth`).
double autoTablePageAvailableWidth(
  AutoTableDocHandler doc,
  AutoTableResult table,
) {
  final AutoTableMarginPadding margins =
      autoTableParseSpacing(table.settings.margin, 0);
  return doc.pageSize().width - (margins.left + margins.right);
}
