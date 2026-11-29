/// Small CSS subset parser used by the SVG renderer.
///
/// Supports `<style>` sheets with comments, comma separated selector
/// groups, compound selectors made of type / universal / `.class` / `#id` /
/// `[attr]` / `[attr=value]` (also `~=`, `^=`, `$=`, `*=`, `|=`) parts,
/// `:first-child`, the descendant, child (`>`), adjacent (`+`) and general
/// sibling (`~`) combinators, `!important`, and `@media` blocks (whose
/// inner rules are always applied). Other at-rules are skipped.
library;

import 'svg_xml.dart';

/// A single CSS declaration (`property: value`).
class SvgCssDeclaration {
  /// Lower-cased property name.
  final String property;

  /// Trimmed value without the `!important` suffix.
  final String value;

  /// Whether the declaration was flagged `!important`.
  final bool important;

  /// Creates a declaration.
  const SvgCssDeclaration(this.property, this.value, {this.important = false});

  @override
  String toString() => '$property: $value${important ? ' !important' : ''}';
}

/// A style rule with exactly one (non-grouped) selector.
class SvgCssRule {
  /// The parsed selector.
  final SvgCssSelector selector;

  /// Declarations in source order.
  final List<SvgCssDeclaration> declarations;

  /// Position of the rule in the sheet (used to break specificity ties).
  final int order;

  /// Creates a rule.
  const SvgCssRule(this.selector, this.declarations, this.order);
}

/// A complex selector: compound selectors joined by combinators.
class SvgCssSelector {
  /// Original selector text.
  final String text;

  /// Compound selectors from left to right.
  final List<SvgCssCompound> compounds;

  /// Combinators between compounds: `' '`, `'>'`, `'+'` or `'~'`
  /// (`combinators[i]` sits between `compounds[i]` and `compounds[i + 1]`).
  final List<String> combinators;

  /// Specificity packed as `ids * 10000 + classes * 100 + types`.
  final int specificity;

  /// Creates a selector.
  const SvgCssSelector(
      this.text, this.compounds, this.combinators, this.specificity);

  /// Whether this selector matches [element].
  bool matches(SvgXmlElement element) =>
      _matchFrom(element, compounds.length - 1);

  bool _matchFrom(SvgXmlElement element, int index) {
    if (!compounds[index].matches(element)) return false;
    if (index == 0) return true;
    final String combinator = combinators[index - 1];
    switch (combinator) {
      case '>':
        final SvgXmlElement? parent = element.parent;
        return parent != null && _matchFrom(parent, index - 1);
      case '+':
        final SvgXmlElement? previous = element.previousElementSibling;
        return previous != null && _matchFrom(previous, index - 1);
      case '~':
        SvgXmlElement? previous = element.previousElementSibling;
        while (previous != null) {
          if (_matchFrom(previous, index - 1)) return true;
          previous = previous.previousElementSibling;
        }
        return false;
      default:
        SvgXmlElement? ancestor = element.parent;
        while (ancestor != null) {
          if (_matchFrom(ancestor, index - 1)) return true;
          ancestor = ancestor.parent;
        }
        return false;
    }
  }
}

/// An attribute condition inside a compound selector.
class SvgCssAttributeCondition {
  /// Attribute name.
  final String name;

  /// Operator (`''` for presence, `=`, `~=`, `^=`, `$=`, `*=`, `|=`).
  final String operator;

  /// Expected value (empty for presence tests).
  final String value;

  /// Creates a condition.
  const SvgCssAttributeCondition(this.name, this.operator, this.value);

  /// Whether [element] satisfies this condition.
  bool matches(SvgXmlElement element) {
    final String? actual = element.attribute(name);
    if (actual == null) return false;
    switch (operator) {
      case '':
        return true;
      case '=':
        return actual == value;
      case '~=':
        return actual.split(RegExp(r'\s+')).contains(value);
      case '^=':
        return value.isNotEmpty && actual.startsWith(value);
      case r'$=':
        return value.isNotEmpty && actual.endsWith(value);
      case '*=':
        return value.isNotEmpty && actual.contains(value);
      case '|=':
        return actual == value || actual.startsWith('$value-');
    }
    return false;
  }
}

/// A compound selector such as `rect.a.b#c[x]`.
class SvgCssCompound {
  /// Element name, or `null` for universal / omitted.
  final String? tag;

  /// Required id, if any.
  final String? id;

  /// Required classes.
  final List<String> classes;

  /// Attribute conditions.
  final List<SvgCssAttributeCondition> attributes;

  /// Supported pseudo-classes (only `first-child` is implemented).
  final List<String> pseudoClasses;

  /// Whether the compound contains an unsupported construct and therefore
  /// never matches.
  final bool unsupported;

  /// Creates a compound selector.
  const SvgCssCompound({
    this.tag,
    this.id,
    this.classes = const <String>[],
    this.attributes = const <SvgCssAttributeCondition>[],
    this.pseudoClasses = const <String>[],
    this.unsupported = false,
  });

  /// Whether [element] matches this compound.
  bool matches(SvgXmlElement element) {
    if (unsupported) return false;
    if (tag != null && tag != element.localName && tag != element.name) {
      return false;
    }
    if (id != null && element.attributes['id'] != id) return false;
    if (classes.isNotEmpty) {
      final List<String> own =
          (element.attributes['class'] ?? '').trim().split(RegExp(r'\s+'));
      for (final String cls in classes) {
        if (!own.contains(cls)) return false;
      }
    }
    for (final SvgCssAttributeCondition condition in attributes) {
      if (!condition.matches(element)) return false;
    }
    for (final String pseudo in pseudoClasses) {
      if (pseudo == 'first-child' && element.elementIndex != 0) return false;
    }
    return true;
  }
}

/// Removes `/* ... */` comments and HTML comment delimiters from [css].
String stripSvgCssComments(String css) {
  return css
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
      .replaceAll('<!--', ' ')
      .replaceAll('-->', ' ');
}

/// Parses a declaration block body (`a: b; c: d !important`).
///
/// Semicolons inside parentheses or quotes (e.g. data URLs) are respected.
List<SvgCssDeclaration> parseSvgCssDeclarations(String body) {
  final List<SvgCssDeclaration> result = <SvgCssDeclaration>[];
  for (final String part in _splitTopLevel(stripSvgCssComments(body), ';')) {
    final int colon = part.indexOf(':');
    if (colon <= 0) continue;
    final String property = part.substring(0, colon).trim().toLowerCase();
    String value = part.substring(colon + 1).trim();
    if (property.isEmpty || value.isEmpty) continue;
    bool important = false;
    final RegExpMatch? importantMatch =
        RegExp(r'!\s*important\s*$', caseSensitive: false).firstMatch(value);
    if (importantMatch != null) {
      important = true;
      value = value.substring(0, importantMatch.start).trim();
    }
    result.add(SvgCssDeclaration(property, value, important: important));
  }
  return result;
}

/// Parses an inline `style="..."` attribute into a property → value map.
Map<String, String> parseSvgStyleAttribute(String style) {
  final Map<String, String> result = <String, String>{};
  for (final SvgCssDeclaration declaration in parseSvgCssDeclarations(style)) {
    result[declaration.property] = declaration.value;
  }
  return result;
}

/// Parses a style sheet into rules, one per selector of each group.
///
/// [startOrder] offsets rule ordering when several sheets are combined.
List<SvgCssRule> parseSvgCss(String css, {int startOrder = 0}) {
  final List<SvgCssRule> rules = <SvgCssRule>[];
  _parseBlockContent(stripSvgCssComments(css), rules, startOrder);
  return rules;
}

void _parseBlockContent(String css, List<SvgCssRule> rules, int startOrder) {
  int i = 0;
  while (i < css.length) {
    final int open = _indexOfOutsideQuotes(css, '{', i);
    if (open < 0) break;
    final String prelude = css.substring(i, open).trim();
    final int close = _matchingBrace(css, open);
    final String body = css.substring(open + 1, close < 0 ? css.length : close);
    i = close < 0 ? css.length : close + 1;

    // Drop statement at-rules (e.g. "@import url(x);") that precede us.
    String selectorText = prelude;
    final int lastSemi = selectorText.lastIndexOf(';');
    if (lastSemi >= 0) {
      selectorText = selectorText.substring(lastSemi + 1).trim();
    }

    if (selectorText.startsWith('@')) {
      final String lower = selectorText.toLowerCase();
      if (lower.startsWith('@media') || lower.startsWith('@supports')) {
        _parseBlockContent(body, rules, startOrder + rules.length);
      }
      continue;
    }
    final List<SvgCssDeclaration> declarations = parseSvgCssDeclarations(body);
    for (final String selector in _splitTopLevel(selectorText, ',')) {
      final SvgCssSelector? parsed = parseSvgCssSelector(selector.trim());
      if (parsed != null) {
        rules.add(SvgCssRule(parsed, declarations, startOrder + rules.length));
      }
    }
  }
}

/// Parses a single (non-grouped) selector. Returns `null` when empty.
SvgCssSelector? parseSvgCssSelector(String text) {
  final String source = text.trim();
  if (source.isEmpty) return null;
  final List<SvgCssCompound> compounds = <SvgCssCompound>[];
  final List<String> combinators = <String>[];
  int ids = 0;
  int classes = 0;
  int types = 0;

  int i = 0;
  String? pendingCombinator;
  while (i < source.length) {
    final String ch = source[i];
    if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
      if (compounds.isNotEmpty) pendingCombinator ??= ' ';
      i++;
      continue;
    }
    if (ch == '>' || ch == '+' || ch == '~') {
      pendingCombinator = ch;
      i++;
      continue;
    }
    // Parse a compound.
    String? tag;
    String? id;
    final List<String> classList = <String>[];
    final List<SvgCssAttributeCondition> attrs = <SvgCssAttributeCondition>[];
    final List<String> pseudos = <String>[];
    bool unsupported = false;
    while (i < source.length) {
      final String c = source[i];
      if (c == '*') {
        i++;
      } else if (c == '.') {
        i++;
        final int start = i;
        while (i < source.length && _isIdentChar(source.codeUnitAt(i))) {
          i++;
        }
        classList.add(source.substring(start, i));
        classes++;
      } else if (c == '#') {
        i++;
        final int start = i;
        while (i < source.length && _isIdentChar(source.codeUnitAt(i))) {
          i++;
        }
        id = source.substring(start, i);
        ids++;
      } else if (c == '[') {
        final int end = source.indexOf(']', i);
        final String inner =
            source.substring(i + 1, end < 0 ? source.length : end).trim();
        i = end < 0 ? source.length : end + 1;
        final RegExpMatch? m = RegExp(
                r'''^([\w:-]+)\s*(?:([~^$*|]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\s\]]*)))?$''')
            .firstMatch(inner);
        if (m == null) {
          unsupported = true;
        } else {
          attrs.add(SvgCssAttributeCondition(
            m.group(1)!,
            m.group(2) ?? '',
            m.group(3) ?? m.group(4) ?? m.group(5) ?? '',
          ));
        }
        classes++;
      } else if (c == ':') {
        i++;
        if (i < source.length && source[i] == ':') i++;
        final int start = i;
        while (i < source.length && _isIdentChar(source.codeUnitAt(i))) {
          i++;
        }
        final String pseudo = source.substring(start, i).toLowerCase();
        if (i < source.length && source[i] == '(') {
          final int end = source.indexOf(')', i);
          i = end < 0 ? source.length : end + 1;
          unsupported = true;
        } else if (pseudo == 'first-child') {
          pseudos.add(pseudo);
        } else {
          unsupported = true;
        }
        classes++;
      } else if (_isIdentChar(c.codeUnitAt(0))) {
        final int start = i;
        while (i < source.length && _isIdentChar(source.codeUnitAt(i))) {
          i++;
        }
        // Allow namespace-qualified type selectors such as svg|rect.
        if (i < source.length && source[i] == '|') {
          i++;
          final int localStart = i;
          while (i < source.length && _isIdentChar(source.codeUnitAt(i))) {
            i++;
          }
          tag = source.substring(localStart, i);
        } else {
          tag = source.substring(start, i);
        }
        types++;
      } else {
        break;
      }
    }
    if (compounds.isNotEmpty) combinators.add(pendingCombinator ?? ' ');
    pendingCombinator = null;
    compounds.add(SvgCssCompound(
      tag: tag,
      id: id,
      classes: classList,
      attributes: attrs,
      pseudoClasses: pseudos,
      unsupported: unsupported,
    ));
    if (i < source.length &&
        !' \t\n\r>+~'.contains(source[i]) &&
        !_isIdentChar(source.codeUnitAt(i)) &&
        !'.#[:*'.contains(source[i])) {
      // Unknown character: give up on this selector.
      return SvgCssSelector(
          source,
          <SvgCssCompound>[const SvgCssCompound(unsupported: true)],
          const <String>[],
          0);
    }
  }
  if (compounds.isEmpty) return null;
  return SvgCssSelector(
      source, compounds, combinators, ids * 10000 + classes * 100 + types);
}

bool _isIdentChar(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x2D ||
    c == 0x5F ||
    c > 0x7F;

List<String> _splitTopLevel(String input, String separator) {
  final List<String> parts = <String>[];
  int depth = 0;
  String? quote;
  int start = 0;
  for (int i = 0; i < input.length; i++) {
    final String ch = input[i];
    if (quote != null) {
      if (ch == '\\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '(' || ch == '[') {
      depth++;
    } else if (ch == ')' || ch == ']') {
      if (depth > 0) depth--;
    } else if (ch == separator && depth == 0) {
      parts.add(input.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(input.substring(start));
  return parts.where((String p) => p.trim().isNotEmpty).toList();
}

int _indexOfOutsideQuotes(String input, String target, int from) {
  String? quote;
  for (int i = from; i < input.length; i++) {
    final String ch = input[i];
    if (quote != null) {
      if (ch == quote) quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == target) {
      return i;
    }
  }
  return -1;
}

int _matchingBrace(String input, int open) {
  int depth = 0;
  String? quote;
  for (int i = open; i < input.length; i++) {
    final String ch = input[i];
    if (quote != null) {
      if (ch == quote) quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}
