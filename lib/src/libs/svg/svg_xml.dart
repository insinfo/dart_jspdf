/// Minimal, dependency-free XML parser tailored for SVG documents.
///
/// Supports elements, attributes (single/double quoted and lenient
/// unquoted values), predefined and numeric character entities, custom
/// entities declared in a `<!DOCTYPE [...]>` internal subset, CDATA
/// sections, comments and processing instructions.
///
/// The parser is intentionally lenient: mismatched closing tags are
/// recovered from, unclosed elements are closed at end of input and stray
/// `<` characters in text are kept as text. Only the absence of a root
/// element is reported as a [FormatException].
library;

/// Base class for nodes produced by [parseSvgXml].
abstract class SvgXmlNode {
  /// Parent element, or `null` for the document root.
  SvgXmlElement? parent;
}

/// A text (or CDATA) node.
class SvgXmlText extends SvgXmlNode {
  /// Decoded text content.
  final String text;

  /// Whether this node came from a `<![CDATA[...]]>` section.
  final bool isCData;

  /// Creates a text node.
  SvgXmlText(this.text, {this.isCData = false});

  @override
  String toString() => isCData ? '<![CDATA[$text]]>' : text;
}

/// An XML element.
class SvgXmlElement extends SvgXmlNode {
  /// Qualified element name as written in the source (e.g. `svg:rect`).
  final String name;

  /// Attributes in document order (later duplicates override earlier ones).
  final Map<String, String> attributes;

  /// Child nodes in document order.
  final List<SvgXmlNode> children = <SvgXmlNode>[];

  SvgXmlDocument? _document;

  /// Parsed inline `style` (see `StyleSheets.inlineStyle`), valid while
  /// [inlineStyleSource] is identical to the `style` attribute.
  Map<String, String>? inlineStyleCache;

  /// `style` attribute value [inlineStyleCache] was parsed from.
  String? inlineStyleSource;

  /// Creates an element.
  SvgXmlElement(this.name, [Map<String, String>? attributes])
      : attributes = attributes ?? <String, String>{};

  /// Document this element belongs to (the document whose root is the
  /// topmost ancestor), or `null` for detached trees.
  SvgXmlDocument? get ownerDocument {
    SvgXmlElement current = this;
    while (current.parent != null) {
      current = current.parent!;
    }
    return current._document;
  }

  /// Local name without namespace prefix (`svg:rect` → `rect`).
  String get localName {
    final int colon = name.indexOf(':');
    return colon < 0 ? name : name.substring(colon + 1);
  }

  /// Namespace prefix, or `null` when the name is unprefixed.
  String? get prefix {
    final int colon = name.indexOf(':');
    return colon < 0 ? null : name.substring(0, colon);
  }

  /// Child elements only.
  Iterable<SvgXmlElement> get childElements =>
      children.whereType<SvgXmlElement>();

  /// Concatenated text of all descendant text nodes.
  String get textContent {
    final StringBuffer buffer = StringBuffer();
    void visit(SvgXmlNode node) {
      if (node is SvgXmlText) {
        buffer.write(node.text);
      } else if (node is SvgXmlElement) {
        node.children.forEach(visit);
      }
    }

    children.forEach(visit);
    return buffer.toString();
  }

  /// Returns attribute [attributeName], also matching any namespace-prefixed
  /// form (e.g. `href` matches `xlink:href`).
  String? attribute(String attributeName) {
    final String? direct = attributes[attributeName];
    if (direct != null) return direct;
    final String suffix = ':$attributeName';
    for (final MapEntry<String, String> entry in attributes.entries) {
      if (entry.key.endsWith(suffix) && !entry.key.startsWith('xmlns')) {
        return entry.value;
      }
    }
    return null;
  }

  /// Index of this element among its parent's child elements.
  int get elementIndex {
    final SvgXmlElement? p = parent;
    if (p == null) return 0;
    int index = 0;
    for (final SvgXmlElement sibling in p.childElements) {
      if (identical(sibling, this)) return index;
      index++;
    }
    return index;
  }

  /// Previous element sibling, or `null`.
  SvgXmlElement? get previousElementSibling {
    final SvgXmlElement? p = parent;
    if (p == null) return null;
    SvgXmlElement? previous;
    for (final SvgXmlElement sibling in p.childElements) {
      if (identical(sibling, this)) return previous;
      previous = sibling;
    }
    return null;
  }

  /// Depth-first iteration over this element and all its descendants.
  Iterable<SvgXmlElement> get descendantsAndSelf sync* {
    yield this;
    for (final SvgXmlElement child in childElements) {
      yield* child.descendantsAndSelf;
    }
  }

  @override
  String toString() =>
      '<$name ${attributes.entries.map((MapEntry<String, String> e) => '${e.key}="${e.value}"').join(' ')}>';
}

/// A processing instruction (`<?target data?>`) found outside the root
/// element, e.g. `<?xml-stylesheet href="a.css"?>`.
class SvgXmlProcessingInstruction {
  /// Instruction target (`xml-stylesheet`).
  final String target;

  /// Raw instruction data (everything after the target).
  final String data;

  /// Creates a processing instruction.
  const SvgXmlProcessingInstruction(this.target, this.data);

  @override
  String toString() => '<?$target $data?>';
}

/// Result of [parseSvgXml].
class SvgXmlDocument {
  /// Root element.
  final SvgXmlElement root;

  /// Custom entities declared in the DOCTYPE internal subset.
  final Map<String, String> entities;

  /// Processing instructions that appear outside the root element (the
  /// `<?xml ...?>` declaration is not included).
  final List<SvgXmlProcessingInstruction> processingInstructions;

  /// Creates a document and links [root] back to it (see
  /// [SvgXmlElement.ownerDocument]).
  SvgXmlDocument(this.root, this.entities,
      [this.processingInstructions = const <SvgXmlProcessingInstruction>[]]) {
    root._document = this;
  }
}

/// Entities predefined by XML plus a handful of common HTML entities that
/// frequently appear in hand-written SVG.
const Map<String, String> svgXmlPredefinedEntities = <String, String>{
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'copy': '©',
  'reg': '®',
  'deg': '°',
  'times': '×',
  'middot': '·',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'euro': '€',
  'trade': '™',
  'laquo': '«',
  'raquo': '»',
  'bull': '•',
};

/// Decodes character and entity references in [input].
///
/// Unknown entities are left untouched. [customEntities] take precedence
/// over the predefined ones.
String decodeSvgXmlEntities(String input,
    [Map<String, String> customEntities = const <String, String>{}]) {
  if (!input.contains('&')) return input;
  final StringBuffer out = StringBuffer();
  int i = 0;
  while (i < input.length) {
    final int amp = input.indexOf('&', i);
    if (amp < 0) {
      out.write(input.substring(i));
      break;
    }
    out.write(input.substring(i, amp));
    final int semi = input.indexOf(';', amp + 1);
    if (semi < 0 || semi - amp > 32) {
      out.write('&');
      i = amp + 1;
      continue;
    }
    final String ref = input.substring(amp + 1, semi);
    String? replacement;
    if (ref.startsWith('#x') || ref.startsWith('#X')) {
      final int? code = int.tryParse(ref.substring(2), radix: 16);
      if (code != null && code >= 0 && code <= 0x10FFFF) {
        replacement = String.fromCharCode(code);
      }
    } else if (ref.startsWith('#')) {
      final int? code = int.tryParse(ref.substring(1));
      if (code != null && code >= 0 && code <= 0x10FFFF) {
        replacement = String.fromCharCode(code);
      }
    } else {
      replacement = customEntities[ref] ?? svgXmlPredefinedEntities[ref];
    }
    if (replacement == null) {
      out.write(input.substring(amp, semi + 1));
    } else {
      out.write(replacement);
    }
    i = semi + 1;
  }
  return out.toString();
}

/// Parses [source] into an [SvgXmlDocument].
///
/// Throws [FormatException] when no root element is found.
SvgXmlDocument parseSvgXml(String source) {
  return _SvgXmlParser(source).parse();
}

class _SvgXmlParser {
  final String _s;
  int _pos = 0;
  final Map<String, String> _entities = <String, String>{};
  final List<SvgXmlElement> _stack = <SvgXmlElement>[];
  final List<SvgXmlProcessingInstruction> _instructions =
      <SvgXmlProcessingInstruction>[];
  SvgXmlElement? _root;

  _SvgXmlParser(String source)
      : _s = source.startsWith('﻿') ? source.substring(1) : source;

  SvgXmlDocument parse() {
    while (_pos < _s.length) {
      if (_s.codeUnitAt(_pos) == 0x3C /* < */) {
        _parseMarkup();
      } else {
        _parseText();
      }
    }
    final SvgXmlElement? root = _root;
    if (root == null) {
      throw const FormatException('SVG/XML: no root element found.');
    }
    return SvgXmlDocument(root, Map<String, String>.unmodifiable(_entities),
        List<SvgXmlProcessingInstruction>.unmodifiable(_instructions));
  }

  bool _startsWith(String token) => _s.startsWith(token, _pos);

  void _parseMarkup() {
    if (_startsWith('<!--')) {
      final int end = _s.indexOf('-->', _pos + 4);
      _pos = end < 0 ? _s.length : end + 3;
      return;
    }
    if (_startsWith('<![CDATA[')) {
      final int end = _s.indexOf(']]>', _pos + 9);
      final String text = _s.substring(_pos + 9, end < 0 ? _s.length : end);
      _pos = end < 0 ? _s.length : end + 3;
      _appendText(SvgXmlText(text, isCData: true));
      return;
    }
    if (_startsWith('<?')) {
      final int end = _s.indexOf('?>', _pos + 2);
      final String body = _s.substring(_pos + 2, end < 0 ? _s.length : end);
      _pos = end < 0 ? _s.length : end + 2;
      if (_stack.isEmpty) {
        final RegExpMatch? m =
            RegExp(r'^([^\s?]+)\s*([\s\S]*)$').firstMatch(body);
        if (m != null && m.group(1)!.toLowerCase() != 'xml') {
          _instructions.add(
              SvgXmlProcessingInstruction(m.group(1)!, m.group(2)!.trim()));
        }
      }
      return;
    }
    if (_startsWith('<!')) {
      _parseDeclaration();
      return;
    }
    if (_startsWith('</')) {
      _parseEndTag();
      return;
    }
    if (_pos + 1 < _s.length && _isNameStart(_s.codeUnitAt(_pos + 1))) {
      _parseStartTag();
      return;
    }
    // Stray '<' — keep as text.
    _appendText(SvgXmlText('<'));
    _pos++;
  }

  void _parseDeclaration() {
    // <!DOCTYPE ... [ internal subset ]> or other <!...> declarations.
    int depth = 0;
    int i = _pos + 2;
    String? quote;
    while (i < _s.length) {
      final String ch = _s[i];
      if (quote != null) {
        if (ch == quote) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '[') {
        depth++;
      } else if (ch == ']') {
        depth--;
      } else if (ch == '>' && depth <= 0) {
        break;
      }
      i++;
    }
    final String body = _s.substring(_pos, i < _s.length ? i : _s.length);
    final RegExp entityRx =
        RegExp(r'''<!ENTITY\s+([^\s%]+)\s+(["'])([\s\S]*?)\2\s*>''');
    for (final RegExpMatch m in entityRx.allMatches(body)) {
      _entities[m.group(1)!] = decodeSvgXmlEntities(m.group(3)!, _entities);
    }
    _pos = i < _s.length ? i + 1 : _s.length;
  }

  void _parseEndTag() {
    final int end = _s.indexOf('>', _pos + 2);
    final String name =
        _s.substring(_pos + 2, end < 0 ? _s.length : end).trim();
    _pos = end < 0 ? _s.length : end + 1;
    for (int i = _stack.length - 1; i >= 0; i--) {
      if (_stack[i].name == name) {
        _stack.removeRange(i, _stack.length);
        return;
      }
    }
    // Unmatched end tag: ignored.
  }

  void _parseStartTag() {
    _pos++; // '<'
    final String name = _readName();
    final SvgXmlElement element = SvgXmlElement(name);
    bool selfClosing = false;
    while (_pos < _s.length) {
      _skipWhitespace();
      if (_pos >= _s.length) break;
      final String ch = _s[_pos];
      if (ch == '>') {
        _pos++;
        break;
      }
      if (ch == '/' && _startsWith('/>')) {
        _pos += 2;
        selfClosing = true;
        break;
      }
      if (ch == '/') {
        _pos++;
        continue;
      }
      final String attrName = _readAttributeName();
      if (attrName.isEmpty) {
        _pos++;
        continue;
      }
      _skipWhitespace();
      String value = '';
      if (_pos < _s.length && _s[_pos] == '=') {
        _pos++;
        _skipWhitespace();
        value = _readAttributeValue();
      }
      element.attributes[attrName] =
          decodeSvgXmlEntities(_normalizeAttributeWhitespace(value), _entities);
    }

    if (_stack.isEmpty) {
      if (_root != null) {
        // Content after the root element: ignore (lenient).
        return;
      }
      _root = element;
    } else {
      element.parent = _stack.last;
      _stack.last.children.add(element);
    }
    if (!selfClosing) _stack.add(element);
  }

  void _parseText() {
    final int next = _s.indexOf('<', _pos);
    final int end = next < 0 ? _s.length : next;
    final String raw = _s.substring(_pos, end);
    _pos = end;
    _appendText(SvgXmlText(decodeSvgXmlEntities(raw, _entities)));
  }

  void _appendText(SvgXmlText node) {
    if (_stack.isEmpty) return;
    final SvgXmlElement parent = _stack.last;
    if (!node.isCData &&
        parent.children.isNotEmpty &&
        parent.children.last is SvgXmlText &&
        !(parent.children.last as SvgXmlText).isCData) {
      final SvgXmlText previous = parent.children.removeLast() as SvgXmlText;
      final SvgXmlText merged = SvgXmlText(previous.text + node.text)
        ..parent = parent;
      parent.children.add(merged);
      return;
    }
    node.parent = parent;
    parent.children.add(node);
  }

  String _readName() {
    final int start = _pos;
    while (_pos < _s.length && _isNameChar(_s.codeUnitAt(_pos))) {
      _pos++;
    }
    return _s.substring(start, _pos);
  }

  String _readAttributeName() {
    final int start = _pos;
    while (_pos < _s.length) {
      final int c = _s.codeUnitAt(_pos);
      if (_isWhitespace(c) ||
          c == 0x3D /* = */ ||
          c == 0x3E /* > */ ||
          c == 0x2F /* / */) {
        break;
      }
      _pos++;
    }
    return _s.substring(start, _pos);
  }

  String _readAttributeValue() {
    if (_pos >= _s.length) return '';
    final String quote = _s[_pos];
    if (quote == '"' || quote == "'") {
      final int end = _s.indexOf(quote, _pos + 1);
      final String value = _s.substring(_pos + 1, end < 0 ? _s.length : end);
      _pos = end < 0 ? _s.length : end + 1;
      return value;
    }
    final int start = _pos;
    while (_pos < _s.length) {
      final int c = _s.codeUnitAt(_pos);
      if (_isWhitespace(c) || c == 0x3E) break;
      if (c == 0x2F && _startsWith('/>')) break;
      _pos++;
    }
    return _s.substring(start, _pos);
  }

  void _skipWhitespace() {
    while (_pos < _s.length && _isWhitespace(_s.codeUnitAt(_pos))) {
      _pos++;
    }
  }

  static bool _isWhitespace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;

  static bool _isNameStart(int c) =>
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F ||
      c == 0x3A ||
      c > 0x7F;

  static bool _isNameChar(int c) =>
      _isNameStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x2E;
}

final RegExp _attributeWhitespace = RegExp(r'[\t\n\r]');

/// XML attribute-value normalization: tabs and line breaks become spaces.
String _normalizeAttributeWhitespace(String value) =>
    value.contains('\n') || value.contains('\r') || value.contains('\t')
        ? value.replaceAll(_attributeWhitespace, ' ')
        : value;
