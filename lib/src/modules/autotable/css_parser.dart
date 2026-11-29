// Port of jsPDF-AutoTable v5.0.9 `src/cssParser.ts` (MIT, Simon Bengtsson).
//
// Limitations (as upstream): no border spacing, no transparency.

import 'common.dart';
import 'config.dart';

/// Element whose computed CSS can be read by [autoTableParseCss].
///
/// Implemented for DOM elements on the Web (via `getComputedStyle`) and for
/// [AutoTableHtmlNode]s parsed from markup on every platform.
abstract class AutoTableCssElement {
  /// Computed value of the CSS [property] (kebab-case, e.g.
  /// `'background-color'`), or `''`.
  String getStyle(String property);

  /// Parent element, or `null` at the root.
  AutoTableCssElement? get parentElement;
}

/// JavaScript `parseInt(value)` (leading integer, `NaN` when absent).
double autoTableJsParseInt(String? value) {
  if (value == null) return double.nan;
  final RegExpMatch? m = RegExp(r'^\s*([+-]?\d+)').firstMatch(value);
  return m == null ? double.nan : double.parse(m.group(1)!);
}

/// JavaScript `parseFloat(value)` (leading number, `NaN` when absent).
double autoTableJsParseFloat(String? value) {
  if (value == null) return double.nan;
  final RegExpMatch? m =
      RegExp(r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)')
          .firstMatch(value);
  return m == null ? double.nan : double.parse(m.group(1)!);
}

double _orZero(double value) => value.isNaN ? 0 : value;

/// Converts the computed CSS of a table cell into partial styles
/// (`parseCss`).
Map<String, Object?> autoTableParseCss(
  List<String> supportedFonts,
  AutoTableCssElement element,
  double scaleFactor,
) {
  final Map<String, Object?> result = <String, Object?>{};
  const double pxScaleFactor = 96 / 72;

  final List<int>? backgroundColor = _parseColor(element, 'background-color');
  if (backgroundColor != null) result['fillColor'] = backgroundColor;

  final List<int>? textColor = _parseColor(element, 'color');
  if (textColor != null) result['textColor'] = textColor;

  final AutoTableMarginPadding? padding = _parsePadding(element, scaleFactor);
  if (padding != null) result['cellPadding'] = padding;

  String borderColorSide = 'border-top-color';

  final double finalScaleFactor = pxScaleFactor * scaleFactor;
  final String btw = element.getStyle('border-top-width');
  if (element.getStyle('border-bottom-width') == btw &&
      element.getStyle('border-right-width') == btw &&
      element.getStyle('border-left-width') == btw) {
    final double borderWidth =
        _orZero(autoTableJsParseFloat(btw)) / finalScaleFactor;
    if (autoTableTruthyNum(borderWidth)) result['lineWidth'] = borderWidth;
  } else {
    double side(String name) =>
        _orZero(autoTableJsParseFloat(element.getStyle(name))) /
        finalScaleFactor;
    final AutoTableLineWidths lineWidth = AutoTableLineWidths(
      top: side('border-top-width'),
      right: side('border-right-width'),
      bottom: side('border-bottom-width'),
      left: side('border-left-width'),
    );
    result['lineWidth'] = lineWidth;
    // Choose the border color of the first available side.
    if (lineWidth.top == 0) {
      if (lineWidth.right != 0) {
        borderColorSide = 'border-right-color';
      } else if (lineWidth.bottom != 0) {
        borderColorSide = 'border-bottom-color';
      } else if (lineWidth.left != 0) {
        borderColorSide = 'border-left-color';
      }
    }
  }

  final List<int>? borderColor = _parseColor(element, borderColorSide);
  if (borderColor != null) result['lineColor'] = borderColor;

  final String textAlign = element.getStyle('text-align');
  if (const <String>['left', 'right', 'center', 'justify']
      .contains(textAlign)) {
    result['halign'] = textAlign;
  }
  final String verticalAlign = element.getStyle('vertical-align');
  if (const <String>['middle', 'bottom', 'top'].contains(verticalAlign)) {
    result['valign'] = verticalAlign;
  }
  final double res = autoTableJsParseInt(element.getStyle('font-size'));
  if (!res.isNaN) result['fontSize'] = res / pxScaleFactor;
  final String fontStyle = _parseFontStyle(element);
  if (fontStyle.isNotEmpty) result['fontStyle'] = fontStyle;

  final String font = element.getStyle('font-family').toLowerCase();
  if (supportedFonts.contains(font)) result['font'] = font;

  return result;
}

String _parseFontStyle(AutoTableCssElement element) {
  String res = '';
  final String fontWeight = element.getStyle('font-weight');
  if (fontWeight == 'bold' ||
      fontWeight == 'bolder' ||
      autoTableJsParseInt(fontWeight) >= 700) {
    res = 'bold';
  }
  final String fontStyle = element.getStyle('font-style');
  if (fontStyle == 'italic' || fontStyle == 'oblique') res += 'italic';
  return res;
}

final RegExp _rgbaPattern =
    RegExp(r'^rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*(\d*\.?\d*))?\)$');

List<int>? _parseColor(AutoTableCssElement element, String property) {
  final String? cssColor = _realColor(element, property);
  if (cssColor == null || cssColor.isEmpty) return null;

  final RegExpMatch? rgba = _rgbaPattern.firstMatch(cssColor);
  if (rgba == null) return null;

  final List<int> color = <int>[
    int.parse(rgba.group(1)!),
    int.parse(rgba.group(2)!),
    int.parse(rgba.group(3)!),
  ];
  // `parseInt` of the alpha, as upstream: any alpha below 1 is transparent.
  final double alpha = autoTableJsParseInt(rgba.group(4));
  if (alpha == 0) return null;
  return color;
}

String? _realColor(AutoTableCssElement element, String property) {
  final String bg = element.getStyle(property);
  if (bg == 'rgba(0, 0, 0, 0)' ||
      bg == 'transparent' ||
      bg == 'initial' ||
      bg == 'inherit') {
    final AutoTableCssElement? parent = element.parentElement;
    if (parent == null) return null;
    return _realColor(parent, property);
  }
  return bg;
}

AutoTableMarginPadding? _parsePadding(
  AutoTableCssElement element,
  double scaleFactor,
) {
  final List<String> val = <String>[
    element.getStyle('padding-top'),
    element.getStyle('padding-right'),
    element.getStyle('padding-bottom'),
    element.getStyle('padding-left'),
  ];

  final double pxScaleFactor = 96 / (72 / scaleFactor);
  final double linePadding =
      (autoTableJsParseInt(element.getStyle('line-height')) -
              autoTableJsParseInt(element.getStyle('font-size'))) /
          scaleFactor /
          2;

  final List<double> inputPadding = val
      .map((String n) =>
          autoTableJsParseInt(n.isEmpty ? '0' : n) / pxScaleFactor)
      .toList();
  final AutoTableMarginPadding padding = autoTableParseSpacing(inputPadding, 0);
  if (linePadding > padding.top) padding.top = linePadding;
  if (linePadding > padding.bottom) padding.bottom = linePadding;
  return padding;
}
