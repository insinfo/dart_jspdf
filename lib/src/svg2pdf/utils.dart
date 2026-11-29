part of 'svg2pdf.dart';

// ===========================================================================
// Numbers (JavaScript `parseFloat` semantics)
// ===========================================================================

final RegExp _jsFloatPrefix = RegExp(
    r'^[\s﻿\xA0]*([+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?))');

/// JavaScript `parseFloat`: parses the longest numeric prefix of [value]
/// (after leading whitespace); `NaN` when there is none or [value] is null.
double jsParseFloat(String? value) {
  if (value == null) return double.nan;
  final RegExpMatch? m = _jsFloatPrefix.firstMatch(value);
  if (m == null) return double.nan;
  return _parseNumberToken(m.group(1)!);
}

double _parseNumberToken(String token) {
  if (token.endsWith('Infinity')) {
    return token.startsWith('-') ? double.negativeInfinity : double.infinity;
  }
  String t = token;
  // "5." and "5.e3" are valid JS numbers; normalize for every platform.
  t = t.replaceFirst(RegExp(r'\.(?=[eE]|$)'), '.0');
  if (t.startsWith('.') || t.startsWith('-.') || t.startsWith('+.')) {
    t = t.replaceFirst('.', '0.');
  }
  return double.tryParse(t) ?? double.nan;
}

/// JavaScript truthiness of a number (`0` and `NaN` are falsy).
bool _truthy(double value) => !(value == 0 || value.isNaN);

/// `a || b` for numbers.
double _or(double a, double Function() b) => _truthy(a) ? a : b();

/// `a || b` for strings (`null` and `''` are falsy).
String? _orStr(String? a, String? Function() b) =>
    (a != null && a.isNotEmpty) ? a : b();

final RegExp _floatsRegex =
    RegExp(r'[+-]?(?:(?:\d+\.?\d*)|(?:\d*\.?\d+))(?:[eE][+-]?\d+)?');

/// Parses a comma, sign and/or whitespace separated list of numbers
/// (svg2pdf.js `parseFloats`).
List<double> parseFloats(String? str) {
  if (str == null) return <double>[];
  return _floatsRegex
      .allMatches(str)
      .map((RegExpMatch m) => _parseNumberToken(m.group(0)!))
      .toList();
}

// ===========================================================================
// Lengths
// ===========================================================================

final RegExp _lengthRegex = RegExp(
    r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*(px|pt|pc|mm|cm|in|em|ex|%)?',
    caseSensitive: false);

/// User units per absolute CSS unit.
const Map<String, double> _absoluteUnits = <String, double>{
  'px': 1,
  'pt': 96 / 72,
  'pc': 16,
  'mm': 96 / 25.4,
  'cm': 96 / 2.54,
  'in': 96,
};

/// Parses an SVG length like svg2pdf.js' `parseFloat`, additionally
/// converting absolute units (`pt`, `mm`, `in`, ...), `em`/`ex` (relative
/// to [fontSize]) and percentages (relative to [percentBase], when given).
/// Returns `NaN` for non-numeric input.
double parseLength(String? value, {double? percentBase, double fontSize = 16}) {
  if (value == null) return double.nan;
  final RegExpMatch? m = _lengthRegex.firstMatch(value);
  if (m == null) return jsParseFloat(value);
  final double number = _parseNumberToken(m.group(1)!);
  final String? unit = m.group(2)?.toLowerCase();
  if (unit == null) return number;
  if (unit == '%') {
    return percentBase == null ? number : number * percentBase / 100;
  }
  if (unit == 'em') return number * fontSize;
  if (unit == 'ex') return number * fontSize / 2;
  return number * _absoluteUnits[unit]!;
}

/// `parseLength(value || '0')`.
double _lengthOr0(String? value, {double? percentBase, double fontSize = 16}) =>
    parseLength((value == null || value.isEmpty) ? '0' : value,
        percentBase: percentBase, fontSize: fontSize);

/// Diagonal percentage base (`sqrt((w² + h²) / 2)`) of [viewport].
double _diagonal(Viewport viewport) => math.sqrt(
    (viewport.width * viewport.width + viewport.height * viewport.height) / 2);

/// Converts `em`, `px` and bare numbers to pixels (svg2pdf.js `toPixels`),
/// plus the absolute units. Anything else yields `0`.
double toPixels(String? value, double pdfFontSize) {
  if (value == null) return 0;
  final RegExpMatch? m = RegExp(
          r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)(em|px|pt|pc|mm|cm|in|ex|)\s*$',
          caseSensitive: false)
      .firstMatch(value);
  if (m == null) return 0;
  final double number = _parseNumberToken(m.group(1)!);
  final String unit = m.group(2)!.toLowerCase();
  if (unit == 'em') return number * pdfFontSize;
  if (unit == 'ex') return number * pdfFontSize / 2;
  if (unit.isEmpty || unit == 'px') return number;
  return number * _absoluteUnits[unit]!;
}

/// First entry of a coordinate list attribute (`x="10 20"` → `"10"`).
/// svg2pdf.js does not support lists (it yields 0); using the first value
/// positions the text where browsers put its first glyph.
String? _firstListValue(String? value) {
  if (value == null) return null;
  final String trimmed = value.trim();
  final int sep = trimmed.indexOf(RegExp(r'[\s,]'));
  return sep < 0 ? trimmed : trimmed.substring(0, sep);
}

// ===========================================================================
// Colors (port of svg2pdf.js `RGBColor` / `parseColor`)
// ===========================================================================

/// An RGB color with an optional alpha (port of the `rgbcolor` class used
/// by svg2pdf.js, including its quirks: `#` colors use the first six
/// digits, spaces are removed before matching).
class RgbColor {
  /// Whether the string was recognized.
  bool ok = false;

  /// Red (0–255).
  int r = 0;

  /// Green (0–255).
  int g = 0;

  /// Blue (0–255).
  int b = 0;

  /// Alpha (0–1), `null` when unspecified.
  double? a;

  /// An unparsed (not ok) black color.
  RgbColor();

  /// Parses [colorString] with the `rgbcolor` rules.
  RgbColor.parse(String? colorString) {
    if (colorString == null || colorString.isEmpty) return;
    String s = colorString;
    if (s.startsWith('#')) {
      s = s.substring(1, math.min(s.length, 7));
    }
    s = s.replaceAll(' ', '').toLowerCase();
    final String? named = _simpleColors[s];
    if (named != null) s = named;

    RegExpMatch? bits =
        RegExp(r'^rgb\((\d{1,3}),\s*(\d{1,3}),\s*(\d{1,3})\)$').firstMatch(s);
    if (bits != null) {
      r = int.parse(bits.group(1)!);
      g = int.parse(bits.group(2)!);
      b = int.parse(bits.group(3)!);
      ok = true;
    }
    bits = RegExp(r'^(\w{2})(\w{2})(\w{2})$').firstMatch(s);
    if (bits != null) {
      r = _jsParseIntHex(bits.group(1)!);
      g = _jsParseIntHex(bits.group(2)!);
      b = _jsParseIntHex(bits.group(3)!);
      ok = true;
    }
    bits = RegExp(r'^(\w)(\w)(\w)$').firstMatch(s);
    if (bits != null) {
      r = _jsParseIntHex(bits.group(1)! * 2);
      g = _jsParseIntHex(bits.group(2)! * 2);
      b = _jsParseIntHex(bits.group(3)! * 2);
      ok = true;
    }
    r = r < 0 ? 0 : (r > 255 ? 255 : r);
    g = g < 0 ? 0 : (g > 255 ? 255 : g);
    b = b < 0 ? 0 : (b > 255 ? 255 : b);
  }

  /// Creates an ok color from channels.
  RgbColor.rgb(this.r, this.g, this.b, [this.a]) : ok = true;

  /// `rgb(r, g, b)`.
  String toRgb() => 'rgb($r, $g, $b)';

  /// `rgba(r, g, b, a)` (alpha `0`/unset prints as `1`, as in JS).
  String toRgba() =>
      'rgba($r, $g, $b, ${(a == null || a == 0 || a!.isNaN) ? '1' : _jsNumberString(a!)})';

  /// `#rrggbb`.
  String toHex() =>
      '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}';

  @override
  String toString() => toRgba();
}

/// JS `parseInt(s, 16)` clamped like rgbcolor (`NaN` → 0).
int _jsParseIntHex(String s) {
  int value = 0;
  int digits = 0;
  for (int i = 0; i < s.length; i++) {
    final int? d = int.tryParse(s[i], radix: 16);
    if (d == null) break;
    value = value * 16 + d;
    digits++;
  }
  return digits == 0 ? 0 : value;
}

String _jsNumberString(double v) {
  if (v == v.truncateToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toString();
}

/// Parses a color like svg2pdf.js `parseColor` (`transparent`,
/// `currentColor`, `rgba()`, `rgbcolor` syntaxes). Colors the `rgbcolor`
/// parser rejects (`hsl()`, percentages, `#rgba`/`#rrggbbaa`, decimal
/// channels) fall back to the full CSS parser so that they are not dropped.
RgbColor parseColor(String colorString, RgbColor? currentcolor) {
  if (colorString == 'transparent') {
    return RgbColor.parse('rgb(0,0,0)')..a = 0;
  }
  if (colorString.trim().toLowerCase() == 'currentcolor') {
    return currentcolor ?? RgbColor.parse('rgb(0,0,0)');
  }
  final String trimmed = colorString.trim();
  if (trimmed.startsWith('#') && (trimmed.length == 5 || trimmed.length == 9)) {
    final SvgColor? c = SvgColor.parse(trimmed);
    if (c != null) return RgbColor.rgb(c.r, c.g, c.b, c.a);
  }
  final RegExpMatch? match =
      RegExp(r'\s*rgba\(((?:[^,)]*,){3}[^,)]*)\)\s*').firstMatch(colorString);
  RgbColor color;
  if (match != null) {
    final List<double> floats = parseFloats(match.group(1));
    color =
        RgbColor.parse('rgb(${floats.take(3).map(_jsNumberString).join(',')})');
    color.a = floats.length > 3 ? floats[3] : null;
  } else {
    color = RgbColor.parse(colorString);
  }
  if (!color.ok) {
    final SvgColor? c = SvgColor.parse(colorString);
    if (c != null) {
      return RgbColor.rgb(c.r, c.g, c.b, c.a == 1 ? color.a : c.a);
    }
  }
  return color;
}

const Map<String, String> _simpleColors = <String, String>{
  'aliceblue': 'f0f8ff',
  'antiquewhite': 'faebd7',
  'aqua': '00ffff',
  'aquamarine': '7fffd4',
  'azure': 'f0ffff',
  'beige': 'f5f5dc',
  'bisque': 'ffe4c4',
  'black': '000000',
  'blanchedalmond': 'ffebcd',
  'blue': '0000ff',
  'blueviolet': '8a2be2',
  'brown': 'a52a2a',
  'burlywood': 'deb887',
  'cadetblue': '5f9ea0',
  'chartreuse': '7fff00',
  'chocolate': 'd2691e',
  'coral': 'ff7f50',
  'cornflowerblue': '6495ed',
  'cornsilk': 'fff8dc',
  'crimson': 'dc143c',
  'cyan': '00ffff',
  'darkblue': '00008b',
  'darkcyan': '008b8b',
  'darkgoldenrod': 'b8860b',
  'darkgray': 'a9a9a9',
  'darkgrey': 'a9a9a9',
  'darkgreen': '006400',
  'darkkhaki': 'bdb76b',
  'darkmagenta': '8b008b',
  'darkolivegreen': '556b2f',
  'darkorange': 'ff8c00',
  'darkorchid': '9932cc',
  'darkred': '8b0000',
  'darksalmon': 'e9967a',
  'darkseagreen': '8fbc8f',
  'darkslateblue': '483d8b',
  'darkslategray': '2f4f4f',
  'darkslategrey': '2f4f4f',
  'darkturquoise': '00ced1',
  'darkviolet': '9400d3',
  'deeppink': 'ff1493',
  'deepskyblue': '00bfff',
  'dimgray': '696969',
  'dimgrey': '696969',
  'dodgerblue': '1e90ff',
  'feldspar': 'd19275',
  'firebrick': 'b22222',
  'floralwhite': 'fffaf0',
  'forestgreen': '228b22',
  'fuchsia': 'ff00ff',
  'gainsboro': 'dcdcdc',
  'ghostwhite': 'f8f8ff',
  'gold': 'ffd700',
  'goldenrod': 'daa520',
  'gray': '808080',
  'grey': '808080',
  'green': '008000',
  'greenyellow': 'adff2f',
  'honeydew': 'f0fff0',
  'hotpink': 'ff69b4',
  'indianred': 'cd5c5c',
  'indigo': '4b0082',
  'ivory': 'fffff0',
  'khaki': 'f0e68c',
  'lavender': 'e6e6fa',
  'lavenderblush': 'fff0f5',
  'lawngreen': '7cfc00',
  'lemonchiffon': 'fffacd',
  'lightblue': 'add8e6',
  'lightcoral': 'f08080',
  'lightcyan': 'e0ffff',
  'lightgoldenrodyellow': 'fafad2',
  'lightgray': 'd3d3d3',
  'lightgrey': 'd3d3d3',
  'lightgreen': '90ee90',
  'lightpink': 'ffb6c1',
  'lightsalmon': 'ffa07a',
  'lightseagreen': '20b2aa',
  'lightskyblue': '87cefa',
  'lightslateblue': '8470ff',
  'lightslategray': '778899',
  'lightslategrey': '778899',
  'lightsteelblue': 'b0c4de',
  'lightyellow': 'ffffe0',
  'lime': '00ff00',
  'limegreen': '32cd32',
  'linen': 'faf0e6',
  'magenta': 'ff00ff',
  'maroon': '800000',
  'mediumaquamarine': '66cdaa',
  'mediumblue': '0000cd',
  'mediumorchid': 'ba55d3',
  'mediumpurple': '9370d8',
  'mediumseagreen': '3cb371',
  'mediumslateblue': '7b68ee',
  'mediumspringgreen': '00fa9a',
  'mediumturquoise': '48d1cc',
  'mediumvioletred': 'c71585',
  'midnightblue': '191970',
  'mintcream': 'f5fffa',
  'mistyrose': 'ffe4e1',
  'moccasin': 'ffe4b5',
  'navajowhite': 'ffdead',
  'navy': '000080',
  'oldlace': 'fdf5e6',
  'olive': '808000',
  'olivedrab': '6b8e23',
  'orange': 'ffa500',
  'orangered': 'ff4500',
  'orchid': 'da70d6',
  'palegoldenrod': 'eee8aa',
  'palegreen': '98fb98',
  'paleturquoise': 'afeeee',
  'palevioletred': 'd87093',
  'papayawhip': 'ffefd5',
  'peachpuff': 'ffdab9',
  'peru': 'cd853f',
  'pink': 'ffc0cb',
  'plum': 'dda0dd',
  'powderblue': 'b0e0e6',
  'purple': '800080',
  'red': 'ff0000',
  'rosybrown': 'bc8f8f',
  'royalblue': '4169e1',
  'saddlebrown': '8b4513',
  'salmon': 'fa8072',
  'sandybrown': 'f4a460',
  'seagreen': '2e8b57',
  'seashell': 'fff5ee',
  'sienna': 'a0522d',
  'silver': 'c0c0c0',
  'skyblue': '87ceeb',
  'slateblue': '6a5acd',
  'slategray': '708090',
  'slategrey': '708090',
  'snow': 'fffafa',
  'springgreen': '00ff7f',
  'steelblue': '4682b4',
  'tan': 'd2b48c',
  'teal': '008080',
  'thistle': 'd8bfd8',
  'tomato': 'ff6347',
  'turquoise': '40e0d0',
  'violet': 'ee82ee',
  'violetred': 'd02090',
  'wheat': 'f5deb3',
  'white': 'ffffff',
  'whitesmoke': 'f5f5f5',
  'yellow': 'ffff00',
  'yellowgreen': '9acd32',
};

// ===========================================================================
// References, baselines
// ===========================================================================

final RegExp _iriReference = RegExp(r'''url\(\s*["']?#([^"')]+?)["']?\s*\)''');

/// Id of a `url(#id)` reference in [value], or `null`.
String? iriReferenceId(String? value) {
  if (value == null) return null;
  final RegExpMatch? m = _iriReference.firstMatch(value);
  final String? id = m?.group(1)?.trim();
  return (id == null || id.isEmpty) ? null : id;
}

/// SVG alignment baselines mapped to jsPDF `text()` baselines.
const Map<String, String> alignmentBaselineMap = <String, String>{
  'bottom': 'bottom',
  'text-bottom': 'bottom',
  'top': 'top',
  'text-top': 'top',
  'hanging': 'hanging',
  'middle': 'middle',
  'central': 'middle',
  'center': 'middle',
  'mathematical': 'middle',
  'ideographic': 'ideographic',
  'alphabetic': 'alphabetic',
  'baseline': 'alphabetic',
};

/// jsPDF baseline for an SVG alignment baseline (default `alphabetic`).
String mapAlignmentBaseline(String value) =>
    alignmentBaselineMap[value] ?? 'alphabetic';

// ===========================================================================
// Fonts
// ===========================================================================

/// Generic / common CSS families mapped to jsPDF standard fonts (svg2pdf.js
/// `fontAliases`). Mutable: add entries to map more families.
final Map<String, String> svg2pdfFontAliases = <String, String>{
  'sans-serif': 'helvetica',
  'verdana': 'helvetica',
  'arial': 'helvetica',
  'fixed': 'courier',
  'monospace': 'courier',
  'terminal': 'courier',
  'serif': 'times',
  'cursive': 'times',
  'fantasy': 'times',
};

/// First family of [fontFamilies] that is available in the document (with
/// the current style) or has an alias; `times` otherwise (svg2pdf.js
/// `findFirstAvailableFontFamily`). Registered font names are matched
/// case-insensitively because the Dart port stores them lower-cased.
String findFirstAvailableFontFamily(
    AttributeState attributeState, List<String> fontFamilies, Context context) {
  final String fontType = combineFontStyleAndFontWeight(
      attributeState.fontStyle, attributeState.fontWeight);
  final Map<String, List<String>> availableFonts = context.pdf.getFontList();
  for (final String font in fontFamilies) {
    final List<String>? availableStyles =
        availableFonts[font] ?? availableFonts[font.toLowerCase()];
    if (availableStyles != null && availableStyles.contains(fontType)) {
      return font;
    }
    final String lower = font.toLowerCase();
    if (svg2pdfFontAliases.containsKey(lower)) return lower;
  }
  return 'times';
}

/// svg2pdf.js `combineFontStyleAndFontWeight` (jsPDF ≥ 2.4 variant).
String combineFontStyleAndFontWeight(String fontStyle, String fontWeight) {
  final String w = fontWeight.trim();
  if (w == '400' || w == 'normal') {
    return fontStyle == 'italic' ? 'italic' : 'normal';
  }
  if ((w == '700' || w == 'bold') && fontStyle == 'normal') return 'bold';
  return '${w == '700' ? 'bold' : w}$fontStyle';
}

/// Parses a CSS `font-family` value into family names (port of the
/// `font-family-papandreou` parser): quoted names keep their content,
/// unquoted identifiers are joined by single spaces, CSS escapes are
/// decoded. Lenient: malformed input never throws.
List<String> parseFontFamily(String value) {
  final List<String> result = <String>[];
  final StringBuffer current = StringBuffer();
  bool pendingSpace = false;
  int i = 0;
  final int n = value.length;

  String readEscape() {
    // value[i] == '\\'
    i++;
    if (i >= n) return '';
    final RegExpMatch? hex =
        RegExp(r'^[0-9a-fA-F]{1,6}').firstMatch(value.substring(i));
    if (hex != null) {
      i += hex.group(0)!.length;
      if (i < n && RegExp(r'\s').hasMatch(value[i])) i++;
      final int code = int.parse(hex.group(0)!, radix: 16);
      return (code == 0 || code > 0x10FFFF) ? '�' : String.fromCharCode(code);
    }
    final String ch = value[i];
    i++;
    if (ch == '\n') return '';
    return ch;
  }

  void finish() {
    final String name = current.toString().trim();
    if (name.isNotEmpty) result.add(name);
    current.clear();
    pendingSpace = false;
  }

  while (i < n) {
    final String ch = value[i];
    if (ch == '"' || ch == "'") {
      final String quote = ch;
      i++;
      if (pendingSpace && current.isNotEmpty) current.write(' ');
      pendingSpace = false;
      while (i < n && value[i] != quote) {
        if (value[i] == '\\') {
          current.write(readEscape());
        } else {
          current.write(value[i]);
          i++;
        }
      }
      i++; // closing quote
    } else if (ch == ',') {
      finish();
      i++;
    } else if (RegExp(r'\s').hasMatch(ch)) {
      pendingSpace = true;
      i++;
    } else {
      if (pendingSpace && current.isNotEmpty) current.write(' ');
      pendingSpace = false;
      if (ch == '\\') {
        current.write(readEscape());
      } else {
        current.write(ch);
        i++;
      }
    }
  }
  finish();
  return result;
}

// ===========================================================================
// Text helpers (svg2pdf.js utils/text.ts)
// ===========================================================================

/// PDF text rendering mode for the fill/stroke state.
String getTextRenderingMode(AttributeState attributeState) {
  final bool doStroke =
      attributeState.stroke != null && attributeState.strokeWidth != 0;
  final bool doFill = attributeState.fill != null;
  if (doFill && doStroke) return 'fillThenStroke';
  if (doFill) return 'fill';
  if (doStroke) return 'stroke';
  return 'invisible';
}

/// Applies `xml:space` processing to a whole text content.
String transformXmlSpace(String text, AttributeState attributeState) {
  String trimmed = removeNewlines(text);
  trimmed = replaceTabsBySpace(trimmed);
  if (attributeState.xmlSpace == 'default') {
    trimmed = trimmed.trim();
    trimmed = consolidateSpaces(trimmed);
  }
  return trimmed;
}

/// Removes `\n` and `\r`.
String removeNewlines(String str) => str.replaceAll(RegExp(r'[\n\r]'), '');

/// Replaces tabs by spaces.
String replaceTabsBySpace(String str) => str.replaceAll('\t', ' ');

/// Collapses runs of spaces.
String consolidateSpaces(String str) => str.replaceAll(RegExp(r' +'), ' ');

/// Removes leading whitespace.
String trimLeft(String str) => str.replaceFirst(RegExp(r'^\s+'), '');

/// Removes trailing whitespace.
String trimRight(String str) => str.replaceFirst(RegExp(r'\s+$'), '');

/// Applies `text-transform`.
String transformText(SvgXmlElement node, String text, Context context) {
  final String? textTransform =
      getAttribute(node, context.styleSheets, 'text-transform');
  switch (textTransform) {
    case 'uppercase':
      return text.toUpperCase();
    case 'lowercase':
      return text.toLowerCase();
    case 'capitalize':
      return text.replaceAllMapped(RegExp(r'(^|\s)(\S)'),
          (Match m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');
    default:
      return text;
  }
}

// ===========================================================================
// Geometry (svg2pdf.js utils/geometry.ts)
// ===========================================================================

/// Angle of the vector [from] → [to].
double getAngle(List<double> from, List<double> to) =>
    math.atan2(to[1] - from[1], to[0] - from[0]);

/// Converts a quadratic control point to a cubic one.
List<double> toCubic(List<double> from, List<double> to) => <double>[
      2 / 3 * (to[0] - from[0]) + from[0],
      2 / 3 * (to[1] - from[1]) + from[1],
    ];

/// Normalizes [v].
List<double> normalizeVector(List<double> v) {
  final double length = math.sqrt(v[0] * v[0] + v[1] * v[1]);
  return <double>[v[0] / length, v[1] / length];
}

/// Unit vector from [from] to [to].
List<double> getDirectionVector(List<double> from, List<double> to) =>
    normalizeVector(<double>[to[0] - from[0], to[1] - from[1]]);

/// Vector sum.
List<double> addVectors(List<double> v1, List<double> v2) =>
    <double>[v1[0] + v2[0], v1[1] + v2[1]];

/// `vec * matrix`.
List<double> multVecMatrix(List<double> vec, PdfMatrix matrix) {
  final double x = vec[0];
  final double y = vec[1];
  return <double>[
    matrix.a * x + matrix.c * y + matrix.e,
    matrix.b * x + matrix.d * y + matrix.f,
  ];
}

/// Converts an [SvgMatrix] to a [PdfMatrix].
PdfMatrix _pdfMatrix(SvgMatrix m) => PdfMatrix(m.a, m.b, m.c, m.d, m.e, m.f);

// ===========================================================================
// DOM helpers (svg2pdf.js utils/node.ts)
// ===========================================================================

/// Whether the (local, lower-cased) tag name of [node] is one of the comma
/// separated [tagsString].
bool nodeIs(SvgXmlElement node, String tagsString) =>
    tagsString.split(',').contains(node.localName.toLowerCase());

/// Child elements of [node] (svg2pdf.js `forEachChild`).
List<SvgXmlElement> _elementChildren(SvgXmlElement node) =>
    node.childElements.toList();

/// Value of [propertyNode] for [node]: inline `style` first, then the style
/// sheets, then the presentation attribute (svg2pdf.js `getAttribute`).
String? getAttribute(
    SvgXmlElement node, StyleSheets styleSheets, String propertyNode,
    [String? propertyCss]) {
  final String css = propertyCss ?? propertyNode;
  final String? inline = styleSheets.inlineStyle(node)[css];
  if (inline != null && inline.isNotEmpty) return inline;
  final String? fromSheets = styleSheets.getPropertyValue(node, css);
  if (fromSheets != null && fromSheets.isNotEmpty) return fromSheets;
  final String? attribute = node.attributes[propertyNode];
  if (attribute == null || attribute.isEmpty) return null;
  return attribute;
}

/// Raw attribute (svg2pdf.js `element.getAttribute`).
String? _attr(SvgXmlElement node, String name) => node.attributes[name];

/// `href` / `xlink:href` (any namespace prefix).
String? _href(SvgXmlElement node, {bool xlinkFirst = false}) {
  final String? plain = node.attributes['href'];
  final String? xlink = node.attributes['xlink:href'] ?? node.attribute('href');
  final String? first = xlinkFirst ? xlink : plain;
  final String? second = xlinkFirst ? plain : xlink;
  return _orStr(first, () => second);
}

/// svg2pdf.js `svgNodeIsVisible`.
bool svgNodeIsVisible(SvgNode svgNode, bool parentVisible, Context context) {
  // Bits 0..3 of the memo (see SvgNode.visibilityMemo).
  final int shift = parentVisible ? 2 : 0;
  final int? memo = _visibilityMemo(svgNode, context, shift);
  if (memo != null) return memo == 1;
  final bool result = _svgNodeIsVisible(svgNode, parentVisible, context);
  svgNode.visibilityMemo |= (result ? 3 : 1) << shift;
  return result;
}

bool _svgNodeIsVisible(SvgNode svgNode, bool parentVisible, Context context) {
  if (getAttribute(svgNode.element, context.styleSheets, 'display') == 'none') {
    return false;
  }
  bool visible = parentVisible;
  final String? visibility =
      getAttribute(svgNode.element, context.styleSheets, 'visibility');
  if (visibility != null) visible = visibility != 'hidden';
  return visible;
}

/// svg2pdf.js `svgNodeAndChildrenVisible`.
bool svgNodeAndChildrenVisible(
    SvgNode svgNode, bool parentVisible, Context context) {
  // Bits 4..7 of the memo (see SvgNode.visibilityMemo).
  final int shift = parentVisible ? 6 : 4;
  final int? memo = _visibilityMemo(svgNode, context, shift);
  if (memo != null) return memo == 1;
  final bool result =
      _svgNodeAndChildrenVisible(svgNode, parentVisible, context);
  svgNode.visibilityMemo |= (result ? 3 : 1) << shift;
  return result;
}

/// Memoized result at [shift] (`1` visible, `0` hidden), or `null`.
int? _visibilityMemo(SvgNode node, Context context, int shift) {
  if (!identical(node.visibilityMemoSheets, context.styleSheets)) {
    node
      ..visibilityMemoSheets = context.styleSheets
      ..visibilityMemo = 0;
    return null;
  }
  final int bits = (node.visibilityMemo >> shift) & 3;
  return bits == 0 ? null : bits >> 1;
}

bool _svgNodeAndChildrenVisible(
    SvgNode svgNode, bool parentVisible, Context context) {
  bool visible = svgNodeIsVisible(svgNode, parentVisible, context);
  if (svgNode.element.children.isEmpty) return false;
  for (final SvgNode child in svgNode.children) {
    if (child.isVisible(visible, context)) visible = true;
  }
  return visible;
}

// ===========================================================================
// Bounding boxes (svg2pdf.js utils/bbox.ts)
// ===========================================================================

/// Union of the children's boxes, starting from `[0, 0, 0, 0]` (svg2pdf.js
/// `getBoundingBoxByChildren`; child transforms are ignored, as in JS).
List<double> getBoundingBoxByChildren(Context context, SvgNode svgnode) {
  if (getAttribute(svgnode.element, context.styleSheets, 'display') == 'none') {
    return <double>[0, 0, 0, 0];
  }
  List<double> boundingBox = <double>[0, 0, 0, 0];
  for (final SvgNode child in svgnode.children) {
    final List<double> nodeBox = child.getBoundingBox(context);
    if (nodeBox.length < 4) continue;
    boundingBox = <double>[
      math.min(boundingBox[0], nodeBox[0]),
      math.min(boundingBox[1], nodeBox[1]),
      math.max(boundingBox[0] + boundingBox[2], nodeBox[0] + nodeBox[2]) -
          math.min(boundingBox[0], nodeBox[0]),
      math.max(boundingBox[1] + boundingBox[3], nodeBox[1] + nodeBox[3]) -
          math.min(boundingBox[1], nodeBox[1]),
    ];
  }
  return boundingBox;
}

/// Box from `x1/x2/y1/y2`, `x/y/width/height` or `cx/cy/r` (svg2pdf.js
/// `defaultBoundingBox`).
List<double> defaultBoundingBox(SvgXmlElement element, Context context) {
  double pf(String? v) => parseLength(v);
  String? a(String name) => getAttribute(element, context.styleSheets, name);
  final double x1 = _or(pf(_attr(element, 'x1')),
      () => _or(pf(a('x')), () => _or(pf(a('cx')) - pf(a('r')), () => 0)));
  final double x2 = _or(
      pf(_attr(element, 'x2')),
      () => _or(
          x1 + pf(a('width')), () => _or(pf(a('cx')) + pf(a('r')), () => 0)));
  final double y1 = _or(pf(_attr(element, 'y1')),
      () => _or(pf(a('y')), () => _or(pf(a('cy')) - pf(a('r')), () => 0)));
  final double y2 = _or(
      pf(_attr(element, 'y2')),
      () => _or(
          y1 + pf(a('height')), () => _or(pf(a('cy')) + pf(a('r')), () => 0)));
  return <double>[
    math.min(x1, x2),
    math.min(y1, y2),
    math.max(x1, x2) - math.min(x1, x2),
    math.max(y1, y2) - math.min(y1, y2),
  ];
}

/// svg2pdf.js `computeViewBoxTransform`.
PdfMatrix computeViewBoxTransform(
  SvgXmlElement node,
  List<double> viewBox,
  double eX,
  double eY,
  double eWidth,
  double eHeight,
  Context context, [
  bool noTranslate = false,
]) {
  final double vbX = viewBox[0];
  final double vbY = viewBox[1];
  final double vbWidth = viewBox[2];
  final double vbHeight = viewBox[3];

  double scaleX = eWidth / vbWidth;
  double scaleY = eHeight / vbHeight;

  String align;
  String meetOrSlice;
  final String? preserveAspectRatio = _attr(node, 'preserveAspectRatio');
  if (preserveAspectRatio != null && preserveAspectRatio.isNotEmpty) {
    List<String> parts = preserveAspectRatio
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.isNotEmpty && parts[0] == 'defer') parts = parts.sublist(1);
    align = parts.isNotEmpty ? parts[0] : 'xMidYMid';
    meetOrSlice = parts.length > 1 ? parts[1] : 'meet';
  } else {
    align = 'xMidYMid';
    meetOrSlice = 'meet';
  }

  if (align != 'none') {
    if (meetOrSlice == 'meet') {
      scaleX = scaleY = math.min(scaleX, scaleY);
    } else if (meetOrSlice == 'slice') {
      scaleX = scaleY = math.max(scaleX, scaleY);
    }
  }

  if (noTranslate) return PdfMatrix(scaleX, 0, 0, scaleY, 0, 0);

  double translateX = eX - vbX * scaleX;
  double translateY = eY - vbY * scaleY;

  if (align.contains('xMid')) {
    translateX += (eWidth - vbWidth * scaleX) / 2;
  } else if (align.contains('xMax')) {
    translateX += eWidth - vbWidth * scaleX;
  }
  if (align.contains('YMid')) {
    translateY += (eHeight - vbHeight * scaleY) / 2;
  } else if (align.contains('YMax')) {
    translateY += eHeight - vbHeight * scaleY;
  }

  final PdfMatrix translate = PdfMatrix(1, 0, 0, 1, translateX, translateY);
  final PdfMatrix scale = PdfMatrix(scaleX, 0, 0, scaleY, 0, 0);
  return context.pdf.matrixMult(scale, translate);
}

/// Parses a `transform` attribute (SVG semantics, invalid lists yield the
/// identity).
PdfMatrix parseTransform(String? transformString, Context context) {
  if (transformString == null ||
      transformString.isEmpty ||
      transformString == 'none') {
    return context.pdf.unitMatrix;
  }
  return _pdfMatrix(parseSvgTransform(transformString));
}
