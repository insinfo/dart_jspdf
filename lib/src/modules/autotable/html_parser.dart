// Port of jsPDF-AutoTable v5.0.9 `src/htmlParser.ts` (MIT, Simon
// Bengtsson), plus a small tolerant HTML table parser so that HTML tables
// given as markup strings also work outside the browser.

import '../../rgb_color.dart';
import 'common.dart';
import 'config.dart';
import 'css_parser.dart';
import 'html_dom.dart';

/// Rows of an HTML table grouped by section.
class AutoTableHtmlContent {
  /// `<thead>` rows.
  final List<AutoTableHtmlRowInput> head;

  /// `<tbody>` rows and rows directly in `<table>`.
  final List<AutoTableHtmlRowInput> body;

  /// `<tfoot>` rows.
  final List<AutoTableHtmlRowInput> foot;

  /// Creates HTML content.
  AutoTableHtmlContent({
    List<AutoTableHtmlRowInput>? head,
    List<AutoTableHtmlRowInput>? body,
    List<AutoTableHtmlRowInput>? foot,
  })  : head = head ?? <AutoTableHtmlRowInput>[],
        body = body ?? <AutoTableHtmlRowInput>[],
        foot = foot ?? <AutoTableHtmlRowInput>[];
}

/// Parses an HTML table (`parseHtml`).
///
/// [input] may be markup (a string starting with `<`), an
/// [AutoTableHtmlNode], or — on the Web only — a CSS selector or a DOM
/// table element. Returns `null` when [input] can only be handled by a
/// browser and none is available.
AutoTableHtmlContent? autoTableParseHtml(
  AutoTableDocHandler doc,
  Object input, {
  bool includeHiddenHtml = false,
  bool useCss = false,
}) {
  final List<String> supportedFonts = doc.getFontList().keys.toList();
  final double scaleFactor = doc.scaleFactor();
  AutoTableHtmlNode? table;
  if (input is AutoTableHtmlNode) {
    table =
        input.tagName == 'table' ? input : input.findFirst('table') ?? input;
  } else if (input is String && input.trimLeft().startsWith('<')) {
    final AutoTableHtmlNode root = autoTableParseHtmlMarkup(input);
    table =
        root.findFirst('table') ?? (root.findFirst('tr') != null ? root : null);
    if (table == null) {
      autoTableLog('Html table could not be found with input: $input');
      return AutoTableHtmlContent();
    }
  } else {
    return autoTableParseDomTable(
      input,
      supportedFonts: supportedFonts,
      scaleFactor: scaleFactor,
      includeHiddenHtml: includeHiddenHtml,
      useCss: useCss,
    );
  }

  final AutoTableHtmlContent content = AutoTableHtmlContent();
  for (final AutoTableHtmlNode element in table.tableRows()) {
    final String? tagName = element.parent?.tagName;
    final AutoTableHtmlRowInput? row = _parseNodeRow(
        supportedFonts, scaleFactor, element, includeHiddenHtml, useCss);
    if (row == null) continue;
    if (tagName == 'thead') {
      content.head.add(row);
    } else if (tagName == 'tfoot') {
      content.foot.add(row);
    } else {
      // Add to body both if parent is tbody or table
      content.body.add(row);
    }
  }
  return content;
}

AutoTableHtmlRowInput? _parseNodeRow(
  List<String> supportedFonts,
  double scaleFactor,
  AutoTableHtmlNode row,
  bool includeHidden,
  bool useCss,
) {
  final AutoTableHtmlRowInput resultRow = AutoTableHtmlRowInput(row);
  for (final AutoTableHtmlNode cell in row.children) {
    if (cell.tagName != 'td' && cell.tagName != 'th') continue;
    if (includeHidden || cell.getStyle('display') != 'none') {
      resultRow.cells.add(AutoTableCellDef(
        rowSpan: cell.spanAttribute('rowspan'),
        colSpan: cell.spanAttribute('colspan'),
        styles: useCss
            ? autoTableParseCss(supportedFonts, cell, scaleFactor)
            : null,
        element: cell,
        content: autoTableHtmlCellText(cell.innerHtml),
      ));
    }
  }
  if (resultRow.cells.isNotEmpty &&
      (includeHidden || row.getStyle('display') != 'none')) {
    return resultRow;
  }
  return null;
}

/// Text of a cell from its inner HTML, like upstream `parseCellContent`:
/// markup line breaks and repeated spaces are removed, `<br>` becomes a
/// line break and the text content is returned with entities decoded.
String autoTableHtmlCellText(String innerHtml) {
  String html = innerHtml
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      // Browsers serialize U+00A0 as &nbsp;, so it survives trim().
      .replaceAll(' ', '&nbsp;')
      .replaceAll('\n', '')
      .replaceAll(RegExp(' +'), ' ');
  html = html
      .split(RegExp(r'<br.*?>', caseSensitive: false))
      .map((String part) => part.trim())
      .join('\n');
  html = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  return autoTableDecodeEntities(html);
}

const Map<String, String> _entities = <String, String>{
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'euro': '€',
  'cent': '¢',
  'pound': '£',
  'yen': '¥',
  'sect': '§',
  'para': '¶',
  'deg': '°',
  'plusmn': '±',
  'times': '×',
  'divide': '÷',
  'middot': '·',
  'bull': '•',
  'hellip': '…',
  'ndash': '–',
  'mdash': '—',
  'lsquo': '‘',
  'rsquo': '’',
  'ldquo': '“',
  'rdquo': '”',
  'laquo': '«',
  'raquo': '»',
  'iexcl': '¡',
  'iquest': '¿',
  'ordf': 'ª',
  'ordm': 'º',
  'Agrave': 'À',
  'Aacute': 'Á',
  'Acirc': 'Â',
  'Atilde': 'Ã',
  'Auml': 'Ä',
  'Ccedil': 'Ç',
  'Egrave': 'È',
  'Eacute': 'É',
  'Ecirc': 'Ê',
  'Iacute': 'Í',
  'Ntilde': 'Ñ',
  'Oacute': 'Ó',
  'Ocirc': 'Ô',
  'Otilde': 'Õ',
  'Ouml': 'Ö',
  'Uacute': 'Ú',
  'Uuml': 'Ü',
  'szlig': 'ß',
  'agrave': 'à',
  'aacute': 'á',
  'acirc': 'â',
  'atilde': 'ã',
  'auml': 'ä',
  'ccedil': 'ç',
  'egrave': 'è',
  'eacute': 'é',
  'ecirc': 'ê',
  'iacute': 'í',
  'ntilde': 'ñ',
  'oacute': 'ó',
  'ocirc': 'ô',
  'otilde': 'õ',
  'ouml': 'ö',
  'uacute': 'ú',
  'uuml': 'ü',
};

/// Decodes HTML character references (named subset and numeric).
String autoTableDecodeEntities(String value) => value.replaceAllMapped(
      RegExp(r'&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);'),
      (Match m) {
        final String entity = m.group(1)!;
        if (entity.startsWith('#')) {
          final bool hex =
              entity.length > 1 && (entity[1] == 'x' || entity[1] == 'X');
          final int? code = int.tryParse(
              hex ? entity.substring(2) : entity.substring(1),
              radix: hex ? 16 : 10);
          if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
          return String.fromCharCode(code);
        }
        return _entities[entity] ?? m.group(0)!;
      },
    );

// ---------------------------------------------------------------------------
// Tolerant markup parser
// ---------------------------------------------------------------------------

const Set<String> _voidElements = <String>{
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'param', 'source', 'track', 'wbr',
};

const Set<String> _rawTextElements = <String>{
  'script', 'style', 'textarea', 'title', //
};

const Set<String> _sectionTags = <String>{'thead', 'tbody', 'tfoot'};

/// Element (or text node) of the markup parsed by
/// [autoTableParseHtmlMarkup]. Exposes inline-style based "computed" CSS
/// for `useCss`.
class AutoTableHtmlNode implements AutoTableCssElement {
  /// Lower-case tag name; `'#text'` for text and `'#root'` for the root.
  final String tagName;

  /// Attributes with lower-case names (entities decoded).
  final Map<String, String> attributes;

  /// Child nodes.
  final List<AutoTableHtmlNode> children = <AutoTableHtmlNode>[];

  /// Parent node.
  AutoTableHtmlNode? parent;

  final String _source;
  final int _innerStart;
  int _innerEnd;
  Map<String, String>? _style;

  AutoTableHtmlNode._(this.tagName, this.attributes, this._source,
      this._innerStart, this._innerEnd);

  /// Source markup between the start and the end tag.
  String get innerHtml => _source.substring(_innerStart, _innerEnd);

  /// Concatenated text of all descendant text nodes (entities decoded).
  String get textContent {
    if (tagName == '#text') return autoTableDecodeEntities(innerHtml);
    return children.map((AutoTableHtmlNode c) => c.textContent).join();
  }

  /// First descendant (depth first) with [tag].
  AutoTableHtmlNode? findFirst(String tag) {
    for (final AutoTableHtmlNode child in children) {
      if (child.tagName == tag) return child;
      final AutoTableHtmlNode? found = child.findFirst(tag);
      if (found != null) return found;
    }
    return null;
  }

  /// Rows of this table in `HTMLTableElement.rows` order: `<thead>` rows,
  /// then `<tbody>` and direct rows, then `<tfoot>` rows.
  List<AutoTableHtmlNode> tableRows() {
    final List<AutoTableHtmlNode> head = <AutoTableHtmlNode>[];
    final List<AutoTableHtmlNode> body = <AutoTableHtmlNode>[];
    final List<AutoTableHtmlNode> foot = <AutoTableHtmlNode>[];
    Iterable<AutoTableHtmlNode> rowsOf(AutoTableHtmlNode n) =>
        n.children.where((AutoTableHtmlNode c) => c.tagName == 'tr');
    for (final AutoTableHtmlNode child in children) {
      switch (child.tagName) {
        case 'thead':
          head.addAll(rowsOf(child));
        case 'tfoot':
          foot.addAll(rowsOf(child));
        case 'tbody':
          body.addAll(rowsOf(child));
        case 'tr':
          body.add(child);
      }
    }
    return <AutoTableHtmlNode>[...head, ...body, ...foot];
  }

  /// `rowspan`/`colspan` attribute as an int (`1` when absent or invalid).
  int spanAttribute(String name) {
    final int? value = int.tryParse((attributes[name] ?? '').trim());
    return value == null || value < 1 ? 1 : value;
  }

  @override
  AutoTableCssElement? get parentElement =>
      parent == null || parent!.tagName == '#root' ? null : parent;

  Map<String, String> get _inlineStyle =>
      _style ??= _parseStyleAttribute(attributes['style'] ?? '');

  static const Set<String> _inherited = <String>{
    'color',
    'font-size',
    'font-weight',
    'font-style',
    'font-family',
    'line-height',
    'text-align',
  };

  bool get _isCell => tagName == 'td' || tagName == 'th';

  @override
  String getStyle(String property) {
    final String? own = _inlineStyle[property];
    if (own != null && own != 'inherit') {
      return _computeValue(property, own);
    }
    final AutoTableHtmlNode? p =
        parent != null && parent!.tagName != '#root' ? parent : null;
    if (property == 'display') {
      return attributes.containsKey('hidden') ? 'none' : '';
    }
    if (own == 'inherit' || _inherited.contains(property)) {
      if (property == 'font-weight' && tagName == 'th' && own == null) {
        return '700';
      }
      return p != null ? p.getStyle(property) : _rootDefault(property);
    }
    if (property == 'vertical-align' &&
        (_isCell || tagName == 'tr' || _sectionTags.contains(tagName))) {
      // UA stylesheet: td/th inherit, tr/tbody/thead/tfoot are `middle`.
      if (_isCell || tagName == 'tr') {
        final AutoTableHtmlNode? parentNode = p;
        if (parentNode != null &&
            (parentNode.tagName == 'tr' ||
                _sectionTags.contains(parentNode.tagName) ||
                parentNode.tagName == 'table')) {
          final String? parentOwn = parentNode._inlineStyle[property];
          if (parentOwn != null) return parentOwn;
          if (parentNode.tagName != 'table') {
            return parentNode.getStyle(property);
          }
        }
      }
      return 'middle';
    }
    if (property.startsWith('padding-')) return _isCell ? '1px' : '0px';
    if (property.endsWith('-width') && property.startsWith('border-')) {
      return '0px';
    }
    if (property.endsWith('-color') && property.startsWith('border-')) {
      return getStyle('color');
    }
    if (property == 'background-color') return 'rgba(0, 0, 0, 0)';
    return '';
  }

  static String _rootDefault(String property) {
    switch (property) {
      case 'color':
        return 'rgb(0, 0, 0)';
      case 'font-size':
        return '16px';
      case 'font-weight':
        return '400';
      case 'font-style':
        return 'normal';
      case 'line-height':
        return 'normal';
      case 'text-align':
        return 'start';
    }
    return '';
  }

  String _computeValue(String property, String value) {
    if (property == 'color' ||
        property == 'background-color' ||
        (property.startsWith('border-') && property.endsWith('-color'))) {
      if (value == 'currentcolor') return getStyle('color');
      return _normalizeColor(value);
    }
    if (property == 'font-size') {
      final double parentSize = autoTableJsParseFloat(
          parent != null && parent!.tagName != '#root'
              ? parent!.getStyle('font-size')
              : '16px');
      return _lengthToPx(value, parentSize, fontSizeKeywords: true);
    }
    if (property.startsWith('padding-')) {
      return _lengthToPx(value, autoTableJsParseFloat(getStyle('font-size')));
    }
    if (property.startsWith('border-') && property.endsWith('-width')) {
      final String side = property.substring(7, property.length - 6);
      final String style = _inlineStyle['border-$side-style'] ?? 'none';
      if (style == 'none' || style == 'hidden') return '0px';
      return _lengthToPx(value, autoTableJsParseFloat(getStyle('font-size')));
    }
    if (property == 'font-weight') {
      if (value == 'normal') return '400';
      if (value == 'bold') return '700';
      return value;
    }
    if (property == 'line-height' && value != 'normal') {
      final double fontSize = autoTableJsParseFloat(getStyle('font-size'));
      final double? unitless = double.tryParse(value);
      if (unitless != null) return '${unitless * fontSize}px';
      return _lengthToPx(value, fontSize);
    }
    return value;
  }
}

String _normalizeColor(String value) {
  final String v = value.trim().toLowerCase();
  if (v == 'transparent') return 'rgba(0, 0, 0, 0)';
  final RGBColor color = RGBColor(v);
  if (!color.ok) return v;
  if (color.a >= 1) return 'rgb(${color.r}, ${color.g}, ${color.b})';
  return 'rgba(${color.r}, ${color.g}, ${color.b}, ${color.a})';
}

String _lengthToPx(
  String value,
  double emBase, {
  bool fontSizeKeywords = false,
}) {
  final String v = value.trim().toLowerCase();
  const Map<String, double> widthKeywords = <String, double>{
    'thin': 1,
    'medium': 3,
    'thick': 5,
  };
  const Map<String, double> sizeKeywords = <String, double>{
    'xx-small': 9,
    'x-small': 10,
    'small': 13,
    'medium': 16,
    'large': 18,
    'x-large': 24,
    'xx-large': 32,
  };
  if (fontSizeKeywords && sizeKeywords.containsKey(v)) {
    return '${sizeKeywords[v]}px';
  }
  if (!fontSizeKeywords && widthKeywords.containsKey(v)) {
    return '${widthKeywords[v]}px';
  }
  final RegExpMatch? m =
      RegExp(r'^([+-]?(?:\d+\.?\d*|\.\d+))([a-z%]*)$').firstMatch(v);
  if (m == null) return v;
  final double n = double.parse(m.group(1)!);
  final double base = emBase.isNaN ? 16 : emBase;
  double px;
  switch (m.group(2)) {
    case '':
    case 'px':
      px = n;
    case 'pt':
      px = n * 96 / 72;
    case 'pc':
      px = n * 16;
    case 'in':
      px = n * 96;
    case 'cm':
      px = n * 96 / 2.54;
    case 'mm':
      px = n * 96 / 25.4;
    case 'em':
      px = n * base;
    case 'rem':
      px = n * 16;
    case '%':
      px = n * base / 100;
    default:
      return v;
  }
  return '${px}px';
}

/// Splits a CSS value into tokens, keeping `rgb(...)`-like groups intact.
List<String> _cssTokens(String value) {
  final List<String> tokens = <String>[];
  final StringBuffer current = StringBuffer();
  int depth = 0;
  for (int i = 0; i < value.length; i++) {
    final String ch = value[i];
    if (ch == '(') depth++;
    if (ch == ')' && depth > 0) depth--;
    if (depth == 0 && (ch == ' ' || ch == '\t' || ch == '\n')) {
      if (current.isNotEmpty) tokens.add(current.toString());
      current.clear();
    } else {
      current.write(ch);
    }
  }
  if (current.isNotEmpty) tokens.add(current.toString());
  return tokens;
}

const Set<String> _borderStyles = <String>{
  'none', 'hidden', 'dotted', 'dashed', 'solid', 'double', 'groove', //
  'ridge', 'inset', 'outset',
};

bool _isLength(String token) =>
    RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)[a-z%]*$').hasMatch(token) ||
    token == 'thin' ||
    token == 'medium' ||
    token == 'thick';

List<String> _boxValues(String value) {
  final List<String> t = _cssTokens(value);
  if (t.isEmpty) return const <String>[];
  if (t.length == 1) return <String>[t[0], t[0], t[0], t[0]];
  if (t.length == 2) return <String>[t[0], t[1], t[0], t[1]];
  if (t.length == 3) return <String>[t[0], t[1], t[2], t[1]];
  return t.sublist(0, 4);
}

const List<String> _sides = <String>['top', 'right', 'bottom', 'left'];

Map<String, String> _parseStyleAttribute(String style) {
  final Map<String, String> result = <String, String>{};
  for (final String declaration in style.split(';')) {
    final int colon = declaration.indexOf(':');
    if (colon < 0) continue;
    final String name = declaration.substring(0, colon).trim().toLowerCase();
    String value = declaration.substring(colon + 1).trim();
    value = value.replaceAll(RegExp(r'\s*!important$'), '');
    final String lower = value.toLowerCase();
    if (name.isEmpty || value.isEmpty) continue;

    void border(String side, String v) {
      for (final String token in _cssTokens(v.toLowerCase())) {
        if (_borderStyles.contains(token)) {
          result['border-$side-style'] = token;
        } else if (_isLength(token)) {
          result['border-$side-width'] = token;
        } else {
          result['border-$side-color'] = token;
        }
      }
      result.putIfAbsent('border-$side-width', () => 'medium');
    }

    switch (name) {
      case 'padding':
        final List<String> box = _boxValues(lower);
        for (int i = 0; i < box.length; i++) {
          result['padding-${_sides[i]}'] = box[i];
        }
      case 'border':
        for (final String side in _sides) {
          border(side, lower);
        }
      case 'border-top':
      case 'border-right':
      case 'border-bottom':
      case 'border-left':
        border(name.substring(7), lower);
      case 'border-width':
      case 'border-style':
      case 'border-color':
        final String kind = name.substring(7);
        final List<String> box = _boxValues(lower);
        for (int i = 0; i < box.length; i++) {
          result['border-${_sides[i]}-$kind'] = box[i];
        }
      case 'background':
        for (final String token in _cssTokens(lower)) {
          if (!token.startsWith('url(') &&
              (RGBColor(token).ok || token == 'transparent')) {
            result['background-color'] = token;
          }
        }
      default:
        result[name] = name == 'font-family'
            ? value.replaceAll(RegExp('["\']'), '').split(',').first.trim()
            : lower;
    }
  }
  return result;
}

final RegExp _tagPattern = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9-]*)');
final RegExp _attributePattern = RegExp(
    r'''\s*([^\s"'>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?''');

/// Parses [html] with a small, tolerant HTML parser (implicit end tags of
/// table elements, void elements, comments, raw-text elements) and returns
/// a `'#root'` node.
AutoTableHtmlNode autoTableParseHtmlMarkup(String html) {
  final AutoTableHtmlNode root =
      AutoTableHtmlNode._('#root', <String, String>{}, html, 0, html.length);
  final List<AutoTableHtmlNode> stack = <AutoTableHtmlNode>[root];
  final int length = html.length;
  int i = 0;

  void close(int count, int position) {
    for (int n = 0; n < count && stack.length > 1; n++) {
      stack.removeLast()._innerEnd = position;
    }
  }

  // Index in the stack of the nearest [tags] element that is above any
  // [boundary] element, or -1.
  int find(Set<String> tags, Set<String> boundary) {
    for (int s = stack.length - 1; s > 0; s--) {
      final String tag = stack[s].tagName;
      if (tags.contains(tag)) return s;
      if (boundary.contains(tag)) return -1;
    }
    return -1;
  }

  void addText(int start, int end) {
    if (end <= start) return;
    final AutoTableHtmlNode text =
        AutoTableHtmlNode._('#text', <String, String>{}, html, start, end);
    text.parent = stack.last;
    stack.last.children.add(text);
  }

  int textStart = 0;
  while (i < length) {
    if (html.codeUnitAt(i) != 0x3C /* < */) {
      i++;
      continue;
    }
    if (html.startsWith('<!--', i)) {
      addText(textStart, i);
      final int end = html.indexOf('-->', i + 4);
      i = end < 0 ? length : end + 3;
      textStart = i;
      continue;
    }
    final Match? tag = _tagPattern.matchAsPrefix(html, i);
    if (tag == null) {
      if (html.startsWith('<!', i) || html.startsWith('<?', i)) {
        addText(textStart, i);
        final int end = html.indexOf('>', i);
        i = end < 0 ? length : end + 1;
        textStart = i;
      } else {
        i++;
      }
      continue;
    }
    addText(textStart, i);
    final int tokenStart = i;
    final bool isEnd = tag.group(1) == '/';
    final String name = tag.group(2)!.toLowerCase();
    // Attributes
    int j = tag.end;
    final Map<String, String> attributes = <String, String>{};
    while (j < length) {
      final int c = html.codeUnitAt(j);
      if (c == 0x3E /* > */) break;
      if (c == 0x2F /* / */ ||
          c == 0x20 ||
          c == 0x09 ||
          c == 0x0A ||
          c == 0x0D ||
          c == 0x0C) {
        j++;
        continue;
      }
      final Match? m = _attributePattern.matchAsPrefix(html, j);
      if (m == null || m.end == j) {
        j++;
        continue;
      }
      final String attrName = m.group(1)!.toLowerCase();
      attributes.putIfAbsent(
          attrName,
          () => autoTableDecodeEntities(
              m.group(2) ?? m.group(3) ?? m.group(4) ?? ''));
      j = m.end;
    }
    i = j < length ? j + 1 : length;
    textStart = i;

    if (isEnd) {
      Set<String> boundary;
      if (name == 'td' ||
          name == 'th' ||
          name == 'tr' ||
          _sectionTags.contains(name)) {
        boundary = const <String>{'table'};
      } else if (name == 'table') {
        boundary = const <String>{};
      } else {
        boundary = const <String>{'td', 'th', 'table'};
      }
      final int index = find(<String>{name}, boundary);
      if (index > 0) close(stack.length - index, tokenStart);
      continue;
    }

    // Implicit end tags
    if (name == 'td' || name == 'th') {
      final int index = find(const <String>{'td', 'th'},
          const <String>{'tr', 'table', 'thead', 'tbody', 'tfoot'});
      if (index > 0) close(stack.length - index, tokenStart);
    } else if (name == 'tr') {
      final int index = find(const <String>{'tr'},
          const <String>{'table', 'thead', 'tbody', 'tfoot'});
      if (index > 0) {
        close(stack.length - index, tokenStart);
      } else {
        final int cell =
            find(const <String>{'td', 'th'}, const <String>{'table'});
        if (cell > 0) close(stack.length - cell, tokenStart);
      }
    } else if (_sectionTags.contains(name)) {
      final int table = find(const <String>{'table'}, const <String>{});
      if (table > 0) close(stack.length - table - 1, tokenStart);
    }

    final AutoTableHtmlNode node =
        AutoTableHtmlNode._(name, attributes, html, i, i);
    node.parent = stack.last;
    stack.last.children.add(node);
    if (_voidElements.contains(name)) continue;
    if (_rawTextElements.contains(name)) {
      final Iterator<RegExpMatch> endTag =
          RegExp('</$name', caseSensitive: false).allMatches(html, i).iterator;
      final int end = endTag.moveNext() ? endTag.current.start : -1;
      final int contentEnd = end < 0 ? length : end;
      node._innerEnd = contentEnd;
      final int gt = end < 0 ? -1 : html.indexOf('>', end);
      i = gt < 0 ? length : gt + 1;
      textStart = i;
      continue;
    }
    stack.add(node);
  }
  addText(textStart, length);
  close(stack.length - 1, length);
  return root;
}
