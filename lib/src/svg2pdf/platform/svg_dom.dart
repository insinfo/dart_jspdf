/// Conditional access to browser DOM elements for `svg2pdf` (Web only).
library;

export 'svg_dom_stub.dart' if (dart.library.html) 'svg_dom_html.dart';
