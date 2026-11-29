/// Non-Web implementation of the svg2pdf DOM helper: there is no DOM.
library;

/// Serialized form of a DOM element passed to `svg2pdf`.
class SvgDomSnapshot {
  /// XML markup of the element (inline `style` attributes included).
  final String markup;

  /// `href`s of the owner document's `<?xml-stylesheet?>` instructions.
  final List<String> xmlStylesheetHrefs;

  /// Creates a snapshot.
  const SvgDomSnapshot(this.markup, this.xmlStylesheetHrefs);
}

/// Returns `null`: DOM elements only exist on the Web.
SvgDomSnapshot? snapshotSvgDomElement(Object element) => null;
