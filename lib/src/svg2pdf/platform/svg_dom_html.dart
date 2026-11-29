/// Web implementation of the svg2pdf DOM helper.
library;

import 'dart:html' as html;

/// Serialized form of a DOM element passed to `svg2pdf`.
class SvgDomSnapshot {
  /// XML markup of the element (inline `style` attributes included).
  final String markup;

  /// `href`s of the owner document's `<?xml-stylesheet?>` instructions.
  final List<String> xmlStylesheetHrefs;

  /// Creates a snapshot.
  const SvgDomSnapshot(this.markup, this.xmlStylesheetHrefs);
}

/// Serializes a DOM [element] (e.g. an inline `<svg>`) with
/// `XMLSerializer`, so that the pure-Dart parser sees exactly the live DOM
/// (including script-modified attributes and inline styles). Returns `null`
/// when [element] is not a DOM element.
SvgDomSnapshot? snapshotSvgDomElement(Object element) {
  if (element is! html.Element) return null;
  // ignore: deprecated_member_use
  final String markup = html.XmlSerializer().serializeToString(element);
  final List<String> hrefs = <String>[];
  final html.Document? owner = element.ownerDocument;
  if (owner != null) {
    for (final html.Node node in owner.childNodes) {
      if (node is html.ProcessingInstruction &&
          node.target == 'xml-stylesheet') {
        final RegExpMatch? m =
            RegExp(r'''href=["'](.*?)["']''').firstMatch(node.data ?? '');
        if (m != null) hrefs.add(m.group(1)!);
      }
    }
  }
  return SvgDomSnapshot(markup, hrefs);
}
