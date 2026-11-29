/// CSS `@font-face` model and font matching — port of `libs/fontFace.js`.
///
/// Implements the subset of the CSS Fonts 3 font matching algorithm
/// (https://www.w3.org/TR/css-fonts-3/#font-matching-algorithm) used by
/// jsPDF's `html()` / `context2d` to choose a registered font for a CSS
/// `font` rule:
///
/// * [parseFontFamily] — parses a CSS `font-family` list;
/// * [normalizeFontFace] — normalizes family/style/weight/stretch;
/// * [buildFontFaceMap] — builds a `family → stretch → style → weight` map;
/// * [resolveFontFace] — resolves the best face for a list of rules.
///
/// Pure Dart: works on the Dart VM and on the Web.
library;

/// A `src` entry of a CSS `@font-face` rule.
class FontFaceSrc {
  /// URL (or VFS file name) of the font file.
  final String url;

  /// Font format, e.g. `truetype`, `opentype`, `woff`.
  final String format;

  /// Creates a font source.
  const FontFaceSrc({required this.url, this.format = 'truetype'});

  @override
  String toString() => 'FontFaceSrc($url, $format)';
}

/// Reference to a font registered through `JsPdf.addFont()`.
class FontFaceRef {
  /// Font name passed to `addFont` / `setFont`.
  final String name;

  /// Font style id passed to `addFont` / `setFont`.
  final String style;

  /// Creates a font reference.
  const FontFaceRef({required this.name, required this.style});

  @override
  bool operator ==(Object other) =>
      other is FontFaceRef && other.name == name && other.style == style;

  @override
  int get hashCode => Object.hash(name, style);

  @override
  String toString() => 'FontFaceRef($name, $style)';
}

/// A (possibly un-normalized) CSS font face.
///
/// [weight] may be an [int] (100..900), a numeric [String] (`'700'`) or a
/// keyword (`'bold'`, `'normal'`). Use [normalizeFontFace] to obtain a
/// [NormalizedFontFace].
class FontFace {
  /// Font family name (quotes are stripped during normalization).
  final String family;

  /// `normal`, `italic` or `oblique`.
  final String? style;

  /// Weight: int, numeric string or keyword.
  final Object? weight;

  /// `ultra-condensed` .. `ultra-expanded`.
  final String? stretch;

  /// Font sources.
  final List<FontFaceSrc> src;

  /// Explicit reference to the `addFont()` registration.
  final FontFaceRef? ref;

  /// Creates a font face description.
  const FontFace({
    required this.family,
    this.style,
    this.weight,
    this.stretch,
    this.src = const <FontFaceSrc>[],
    this.ref,
  });
}

/// A font face with normalized values (lower-case family, numeric weight).
class NormalizedFontFace extends FontFace {
  /// Creates a normalized font face. Prefer [normalizeFontFace].
  const NormalizedFontFace({
    required super.family,
    required String super.style,
    required int super.weight,
    required String super.stretch,
    required super.src,
    required FontFaceRef super.ref,
  });

  /// Normalized style (`normal`, `italic`, `oblique`).
  String get normalizedStyle => style!;

  /// Normalized weight (100..900).
  int get normalizedWeight => weight! as int;

  /// Normalized stretch.
  String get normalizedStretch => stretch!;

  /// Reference used with `addFont()` / `setFont()`.
  FontFaceRef get fontRef => ref!;

  /// Returns a copy with a different [family].
  NormalizedFontFace withFamily(String newFamily) => NormalizedFontFace(
        family: newFamily,
        style: normalizedStyle,
        weight: normalizedWeight,
        stretch: normalizedStretch,
        src: src,
        ref: fontRef,
      );

  @override
  String toString() =>
      'NormalizedFontFace($family, $style, $weight, $stretch, ref: $ref)';
}

/// Nested lookup map: family → stretch → style → weight → face.
typedef FontFaceMap
    = Map<String, Map<String, Map<String, Map<int, NormalizedFontFace>>>>;

/// Fallback order used when the requested style is not available.
const Map<String, List<String>> fontStyleOrder = <String, List<String>>{
  'italic': <String>['italic', 'oblique', 'normal'],
  'oblique': <String>['oblique', 'italic', 'normal'],
  'normal': <String>['normal', 'oblique', 'italic'],
};

/// Ordered list of `font-stretch` keywords.
const List<String> fontStretchOrder = <String>[
  'ultra-condensed',
  'extra-condensed',
  'condensed',
  'semi-condensed',
  'normal',
  'semi-expanded',
  'expanded',
  'extra-expanded',
  'ultra-expanded',
];

/// Valid numeric font weights.
const List<int> fontWeights = <int>[
  100,
  200,
  300,
  400,
  500,
  600,
  700,
  800,
  900
];

/// Generic CSS families mapped to the jsPDF standard fonts.
const Map<String, String> defaultGenericFontFamilies = <String, String>{
  'sans-serif': 'helvetica',
  'fixed': 'courier',
  'monospace': 'courier',
  'terminal': 'courier',
  'cursive': 'times',
  'fantasy': 'times',
  'serif': 'times',
};

/// CSS system font keywords mapped to jsPDF standard fonts.
const Map<String, String> systemFonts = <String, String>{
  'caption': 'times',
  'icon': 'times',
  'menu': 'times',
  'message-box': 'times',
  'small-caption': 'times',
  'status-bar': 'times',
};

const List<String> _defaultFont = <String>['times'];

String _normalizeFontStretch(String? stretch) {
  final String value = stretch == null || stretch.isEmpty ? 'normal' : stretch;
  return fontStretchOrder.contains(value) ? value : 'normal';
}

String _normalizeFontStyle(String? style) {
  final String value = style == null || style.isEmpty ? 'normal' : style;
  return fontStyleOrder.containsKey(value) ? value : 'normal';
}

int _normalizeFontWeight(Object? weight) {
  if (weight == null) return 400;
  if (weight is num) {
    final int w = weight.toInt();
    return w == weight && w >= 100 && w <= 900 && w % 100 == 0 ? w : 400;
  }
  final String value = weight.toString();
  if (value.isEmpty) return 400;
  if (RegExp(r'^\d00$').hasMatch(value)) return int.parse(value);
  switch (value) {
    case 'bold':
      return 700;
    case 'normal':
    default:
      return 400;
  }
}

/// Normalizes a [FontFace]: strips quotes from and lower-cases the family,
/// validates style/stretch and converts the weight to a number. When the face
/// has no [FontFace.ref], one is derived as `{name: family, style:
/// "&lt;stretch&gt; &lt;style&gt; &lt;weight&gt;"}`.
NormalizedFontFace normalizeFontFace(FontFace fontFace) {
  final String family =
      fontFace.family.replaceAll(RegExp('"|\''), '').toLowerCase();
  final String style = _normalizeFontStyle(fontFace.style);
  final int weight = _normalizeFontWeight(fontFace.weight);
  final String stretch = _normalizeFontStretch(fontFace.stretch);

  return NormalizedFontFace(
    family: family,
    style: style,
    weight: weight,
    stretch: stretch,
    src: fontFace.src,
    ref: fontFace.ref ??
        FontFaceRef(
          name: family,
          style: <String>[stretch, style, '$weight'].join(' '),
        ),
  );
}

/// Turns a list of font faces into a [FontFaceMap] for fast lookup.
FontFaceMap buildFontFaceMap(Iterable<FontFace> fontFaces) {
  final FontFaceMap map =
      <String, Map<String, Map<String, Map<int, NormalizedFontFace>>>>{};
  for (final FontFace face in fontFaces) {
    final NormalizedFontFace normalized = normalizeFontFace(face);
    map
            .putIfAbsent(normalized.family,
                () => <String, Map<String, Map<int, NormalizedFontFace>>>{})
            .putIfAbsent(normalized.normalizedStretch,
                () => <String, Map<int, NormalizedFontFace>>{})
            .putIfAbsent(
                normalized.normalizedStyle,
                () =>
                    <int, NormalizedFontFace>{})[normalized.normalizedWeight] =
        normalized;
  }
  return map;
}

/// Searches [matchingSet] starting at [pivot] in direction [dir] (-1/1) and
/// then in the opposite direction.
V? _searchFromPivot<K, V>(
    Map<K, V> matchingSet, List<K> order, int pivot, int dir) {
  for (int i = pivot; i >= 0 && i < order.length; i += dir) {
    final V? value = matchingSet[order[i]];
    if (value != null) return value;
  }
  for (int i = pivot; i >= 0 && i < order.length; i -= dir) {
    final V? value = matchingSet[order[i]];
    if (value != null) return value;
  }
  return null;
}

Map<String, Map<int, NormalizedFontFace>> _resolveFontStretch(String stretch,
    Map<String, Map<String, Map<int, NormalizedFontFace>>> matchingSet) {
  final Map<String, Map<int, NormalizedFontFace>>? exact = matchingSet[stretch];
  if (exact != null) return exact;

  final int pivot = fontStretchOrder.indexOf(stretch);
  final int dir = pivot <= fontStretchOrder.indexOf('normal') ? -1 : 1;
  final Map<String, Map<int, NormalizedFontFace>>? match =
      _searchFromPivot(matchingSet, fontStretchOrder, pivot, dir);
  if (match == null) {
    throw StateError(
        'Could not find a matching font-stretch value for $stretch');
  }
  return match;
}

Map<int, NormalizedFontFace> _resolveFontStyle(
    String fontStyle, Map<String, Map<int, NormalizedFontFace>> matchingSet) {
  final Map<int, NormalizedFontFace>? exact = matchingSet[fontStyle];
  if (exact != null) return exact;

  for (final String candidate in fontStyleOrder[fontStyle]!) {
    final Map<int, NormalizedFontFace>? match = matchingSet[candidate];
    if (match != null) return match;
  }
  throw StateError('Could not find a matching font-style for $fontStyle');
}

NormalizedFontFace _resolveFontWeight(
    int weight, Map<int, NormalizedFontFace> matchingSet) {
  final NormalizedFontFace? exact = matchingSet[weight];
  if (exact != null) return exact;
  if (weight == 400 && matchingSet[500] != null) return matchingSet[500]!;
  if (weight == 500 && matchingSet[400] != null) return matchingSet[400]!;

  final int pivot = fontWeights.indexOf(weight);
  final int dir = weight < 400 ? -1 : 1;
  final NormalizedFontFace? match =
      _searchFromPivot(matchingSet, fontWeights, pivot, dir);
  if (match == null) {
    throw StateError('Could not find a matching font-weight for value $weight');
  }
  return match;
}

String _ruleToString(NormalizedFontFace? rule) => rule == null
    ? ''
    : <Object?>[rule.stretch, rule.style, rule.weight, rule.family].join(' ');

/// Resolves the best matching face in [fontFaceMap] for the first rule (in
/// order) whose family exists in the map. Generic families
/// (`sans-serif`, `serif`, ...) are mapped through [genericFontFamilies]
/// (merged over [defaultGenericFontFamilies]). Falls back to
/// [defaultFontFamily] when no family matches.
///
/// Throws a [StateError] when not even the default family is available.
NormalizedFontFace resolveFontFace(
  FontFaceMap fontFaceMap,
  List<FontFace> rules, {
  String defaultFontFamily = 'times',
  Map<String, String> genericFontFamilies = const <String, String>{},
}) {
  final Map<String, String> generic = <String, String>{
    ...defaultGenericFontFamilies,
    ...genericFontFamilies,
  };

  NormalizedFontFace? rule;
  Map<String, Map<String, Map<int, NormalizedFontFace>>>? matches;

  for (final FontFace candidate in rules) {
    rule = normalizeFontFace(candidate);
    final String? mapped = generic[rule.family];
    if (mapped != null) rule = rule.withFamily(mapped);
    if (fontFaceMap.containsKey(rule.family)) {
      matches = fontFaceMap[rule.family];
      break;
    }
  }

  matches ??= fontFaceMap[defaultFontFamily];
  if (matches == null) {
    throw StateError("Could not find a font-family for the rule "
        "'${_ruleToString(rule)}' and default family '$defaultFontFamily'.");
  }

  final NormalizedFontFace effective =
      rule ?? normalizeFontFace(FontFace(family: defaultFontFamily));
  final Map<String, Map<int, NormalizedFontFace>> byStretch =
      _resolveFontStretch(effective.normalizedStretch, matches);
  final Map<int, NormalizedFontFace> byStyle =
      _resolveFontStyle(effective.normalizedStyle, byStretch);
  return _resolveFontWeight(effective.normalizedWeight, byStyle);
}

/// Builds a style id for use with `addFont()`: `"<weight> <style> <stretch>"`.
String toStyleName(FontFace font) =>
    <Object?>[font.weight, font.style, font.stretch].join(' ');

List<String>? _parseQuotedFontFamily(String input, String quote) {
  final int index = input.indexOf(quote);
  if (index < 0) return null;
  return <String>[input.substring(0, index), input.substring(index + 1)];
}

List<String>? _parseNonQuotedFontFamily(String input) {
  final RegExpMatch? match =
      RegExp(r'^(-[a-z_]|[a-z_])[a-z0-9_-]*', caseSensitive: false)
          .firstMatch(input);
  if (match == null) return null;
  return <String>[match.group(0)!, input.substring(match.group(0)!.length)];
}

/// Parses a CSS `font-family` value into its list of families.
///
/// Quoted and unquoted identifiers are supported. Invalid input yields the
/// default `['times']`, system font keywords map to [systemFonts].
List<String> parseFontFamily(String input) {
  final List<String> result = <String>[];
  String remaining = input.trim();

  if (remaining.isEmpty) return List<String>.of(_defaultFont);
  final String? system = systemFonts[remaining];
  if (system != null) return <String>[system];

  while (remaining.isNotEmpty) {
    remaining = remaining.trimLeft();
    final String ch = remaining.isEmpty ? '' : remaining[0];
    List<String>? parsed;
    if (ch == '"' || ch == "'") {
      parsed = _parseQuotedFontFamily(remaining.substring(1), ch);
    } else {
      parsed = _parseNonQuotedFontFamily(remaining);
    }
    if (parsed == null) return List<String>.of(_defaultFont);

    result.add(parsed[0]);
    remaining = parsed[1].trimLeft();
    if (remaining.isNotEmpty && remaining[0] != ',') {
      return List<String>.of(_defaultFont);
    }
    remaining = remaining.replaceFirst(RegExp(r'^,'), '');
  }
  return result;
}

/// Converts a `JsPdf.getFontList()` result (`family → [styles]`) into font
/// faces whose [FontFace.ref] points back to the registered font — port of
/// `convertToFontFaces` from jsPDF's `context2d.js`.
///
/// Styles other than `normal`/`bold`/`italic`/`bolditalic` (e.g. faces added
/// through the `fontFaces` option of `html()`) are skipped.
List<FontFace> fontFacesFromFontList(Map<String, List<String>> fontList) {
  final List<FontFace> faces = <FontFace>[];
  fontList.forEach((String family, List<String> styles) {
    for (final String style in styles) {
      final FontFaceRef ref = FontFaceRef(name: family, style: style);
      switch (style) {
        case 'bold':
          faces.add(FontFace(family: family, weight: 'bold', ref: ref));
          break;
        case 'italic':
          faces.add(FontFace(family: family, style: 'italic', ref: ref));
          break;
        case 'bolditalic':
          faces.add(FontFace(
              family: family, weight: 'bold', style: 'italic', ref: ref));
          break;
        case '':
        case 'normal':
          faces.add(FontFace(family: family, ref: ref));
          break;
      }
    }
  });
  return faces;
}

/// Convenience used by renderers: resolves the [FontFaceRef] to use for a
/// CSS font described by [fontFamily] (CSS list), [fontStyle] and
/// [fontWeight], given the fonts registered in the document ([fontList], as
/// returned by `JsPdf.getFontList()`) plus extra [fontFaces].
FontFaceRef resolveCssFont({
  required String fontFamily,
  String? fontStyle,
  Object? fontWeight,
  String? fontStretch,
  Map<String, List<String>> fontList = const <String, List<String>>{},
  List<FontFace> fontFaces = const <FontFace>[],
}) {
  final FontFaceMap map = buildFontFaceMap(
      <FontFace>[...fontFacesFromFontList(fontList), ...fontFaces]);
  final List<FontFace> rules = parseFontFamily(fontFamily)
      .map((String family) => FontFace(
            family: family,
            style: fontStyle,
            weight: fontWeight,
            stretch: fontStretch ?? 'normal',
          ))
      .toList();
  return resolveFontFace(map, rules).fontRef;
}
