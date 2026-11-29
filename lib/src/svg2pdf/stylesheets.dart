part of 'svg2pdf.dart';

/// CSS rules of an SVG document (port of svg2pdf.js `StyleSheets`).
///
/// Collects `<style>` elements (and, with `loadExternalStyleSheets`,
/// `<link rel="stylesheet">` elements and `<?xml-stylesheet?>`
/// instructions) of the root SVG, splits selector groups and resolves
/// property values by `!important`, specificity and source order.
class StyleSheets {
  final SvgXmlElement _rootSvg;
  final bool _loadExternalSheets;
  final List<String> _xmlStylesheetHrefs;
  final List<SvgCssRule> _rules = <SvgCssRule>[];
  final Map<SvgXmlElement, Map<String, String>> _inlineCache =
      Map<SvgXmlElement, Map<String, String>>.identity();
  final Map<SvgXmlElement, Map<String, String?>> _valueCache =
      Map<SvgXmlElement, Map<String, String?>>.identity();

  /// Creates style sheets for [rootSvg]. [xmlStylesheetHrefs] are the
  /// `href`s of the owner document's `xml-stylesheet` instructions.
  StyleSheets(SvgXmlElement rootSvg, bool loadExternalSheets,
      {List<String> xmlStylesheetHrefs = const <String>[]})
      : _rootSvg = rootSvg,
        _loadExternalSheets = loadExternalSheets,
        _xmlStylesheetHrefs = xmlStylesheetHrefs;

  /// Collects and parses all sheets, loading external ones with [loader].
  Future<void> load(Svg2pdfResourceLoader loader) async {
    final List<Future<String?>> texts = <Future<String?>>[];
    for (final _SheetSource source in _collectSources()) {
      if (source.text != null) {
        texts.add(Future<String?>.value(source.text));
      } else {
        texts.add(loader(source.href!)
            .then(_decodeSheet, onError: (Object _) => null));
      }
    }
    parseCssSheets((await Future.wait(texts)).whereType<String>().toList());
  }

  /// Synchronous variant of [load].
  void loadSync(Svg2pdfSyncResourceLoader loader) {
    final List<String> texts = <String>[];
    for (final _SheetSource source in _collectSources()) {
      if (source.text != null) {
        texts.add(source.text!);
      } else {
        String? text;
        try {
          text = _decodeSheet(loader(source.href!));
        } on Object {
          text = null;
        }
        if (text != null) texts.add(text);
      }
    }
    parseCssSheets(texts);
  }

  static String? _decodeSheet(Uint8List? bytes) =>
      bytes == null ? null : utf8.decode(bytes, allowMalformed: true);

  List<_SheetSource> _collectSources() {
    final List<_SheetSource> sources = <_SheetSource>[];
    if (_loadExternalSheets) {
      for (final String href in _xmlStylesheetHrefs) {
        sources.add(_SheetSource(href: href));
      }
    }
    for (final SvgXmlElement element in _rootSvg.descendantsAndSelf.skip(1)) {
      if (nodeIs(element, 'style')) {
        sources.add(_SheetSource(text: element.textContent));
      } else if (_loadExternalSheets &&
          nodeIs(element, 'link') &&
          element.attributes['rel'] == 'stylesheet' &&
          element.attributes.containsKey('href')) {
        sources.add(_SheetSource(href: element.attributes['href']));
      }
    }
    return sources;
  }

  /// Parses [sheetTexts] (in cascade order).
  void parseCssSheets(List<String> sheetTexts) {
    for (final String sheetText in sheetTexts) {
      for (final SvgCssRule rule
          in parseSvgCss(sheetText, startOrder: _rules.length)) {
        _rules.add(SvgCssRule(rule.selector,
            _expandShorthandDeclarations(rule.declarations), rule.order));
      }
    }
    _valueCache.clear();
  }

  /// The parsed rules, in cascade order.
  List<SvgCssRule> get rules => List<SvgCssRule>.unmodifiable(_rules);

  /// Declarations of the `style` attribute of [node] (cached).
  Map<String, String> inlineStyle(SvgXmlElement node) {
    // Cached on the element (it only depends on its `style` attribute).
    final String? source = node.attributes['style'];
    final Map<String, String>? cached = node.inlineStyleCache;
    if (cached != null && identical(node.inlineStyleSource, source)) {
      return cached;
    }
    final Map<String, String> parsed = _parseInlineStyle(node);
    node
      ..inlineStyleCache = parsed
      ..inlineStyleSource = source;
    return parsed;
  }

  Map<String, String> _parseInlineStyle(SvgXmlElement node) {
    return _inlineCache.putIfAbsent(node, () {
      final String? style = node.attributes['style'];
      if (style == null || style.isEmpty) return const <String, String>{};
      final Map<String, String> map = parseSvgStyleAttribute(style);
      final String? font = map['font'];
      if (font != null) {
        final Map<String, String>? expanded = expandFontShorthand(font);
        if (expanded != null) {
          for (final MapEntry<String, String> e in expanded.entries) {
            map.putIfAbsent(e.key, () => e.value);
          }
        }
      }
      return map;
    });
  }

  /// Value of [propertyCss] for [node] from the most specific matching rule
  /// (`!important` first, ties broken by source order), or `null`.
  String? getPropertyValue(SvgXmlElement node, String propertyCss) {
    if (_rules.isEmpty) return null;
    final Map<String, String?> cache =
        _valueCache.putIfAbsent(node, () => <String, String?>{});
    if (cache.containsKey(propertyCss)) return cache[propertyCss];

    SvgCssRule? best;
    bool bestImportant = false;
    String? bestValue;
    for (final SvgCssRule rule in _rules) {
      SvgCssDeclaration? declaration;
      for (final SvgCssDeclaration d in rule.declarations) {
        if (d.property == propertyCss && d.value.isNotEmpty) declaration = d;
      }
      if (declaration == null || !rule.selector.matches(node)) continue;
      if (best == null) {
        best = rule;
        bestImportant = declaration.important;
        bestValue = declaration.value;
        continue;
      }
      // svg2pdf.js keeps the previous rule only if it compares strictly
      // greater; equal rules are won by the later one.
      final bool keepPrevious;
      if (bestImportant != declaration.important) {
        keepPrevious = bestImportant;
      } else {
        keepPrevious = best.selector.specificity > rule.selector.specificity;
      }
      if (!keepPrevious) {
        best = rule;
        bestImportant = declaration.important;
        bestValue = declaration.value;
      }
    }
    final String? value =
        (bestValue == null || bestValue.isEmpty) ? null : bestValue;
    cache[propertyCss] = value;
    return value;
  }
}

/// Expands the `font` shorthand (browsers' CSSOM does this for svg2pdf.js).
List<SvgCssDeclaration> _expandShorthandDeclarations(
    List<SvgCssDeclaration> declarations) {
  if (!declarations.any((SvgCssDeclaration d) => d.property == 'font')) {
    return declarations;
  }
  final List<SvgCssDeclaration> result = <SvgCssDeclaration>[];
  for (final SvgCssDeclaration d in declarations) {
    if (d.property != 'font') {
      result.add(d);
      continue;
    }
    final Map<String, String>? expanded = expandFontShorthand(d.value);
    if (expanded == null) continue;
    for (final MapEntry<String, String> e in expanded.entries) {
      result.add(SvgCssDeclaration(e.key, e.value, important: d.important));
    }
  }
  return result;
}

/// Splits a CSS `font` shorthand (`italic bold 12px/1.2 "Open Sans", serif`)
/// into longhand properties; `null` when it is not a valid shorthand.
Map<String, String>? expandFontShorthand(String value) {
  final RegExpMatch? m = RegExp(
          r'^\s*((?:(?:normal|italic|oblique|small-caps|bold|bolder|lighter|[1-9]00)\s+)*)'
          r'([+-]?(?:\d+\.?\d*|\.\d+)(?:px|pt|pc|mm|cm|in|em|ex|%)?|xx-small|x-small|small|medium|large|x-large|xx-large|smaller|larger)'
          r'(?:\s*/\s*\S+)?\s+(.+)$',
          caseSensitive: false)
      .firstMatch(value);
  if (m == null) return null;
  String style = 'normal';
  String weight = 'normal';
  for (final String token in m
      .group(1)!
      .trim()
      .split(RegExp(r'\s+'))
      .where((String t) => t.isNotEmpty)) {
    final String t = token.toLowerCase();
    if (t == 'italic' || t == 'oblique') {
      style = t;
    } else if (t != 'normal' && t != 'small-caps') {
      weight = t;
    }
  }
  const Map<String, String> keywordSizes = <String, String>{
    'xx-small': '9px',
    'x-small': '10px',
    'small': '13px',
    'medium': '16px',
    'large': '18px',
    'x-large': '24px',
    'xx-large': '32px',
  };
  final String size = m.group(2)!;
  return <String, String>{
    'font-style': style,
    'font-weight': weight,
    'font-size': keywordSizes[size.toLowerCase()] ?? size,
    'font-family': m.group(3)!.trim(),
  };
}

class _SheetSource {
  final String? text;
  final String? href;

  _SheetSource({this.text, this.href});
}
