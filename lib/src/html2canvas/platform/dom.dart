/// Conditional selection of the html2canvas DOM layer: `dom_html.dart` in
/// browsers (`dart.library.html`), `dom_stub.dart` elsewhere.
library;

export 'dom_stub.dart' if (dart.library.html) 'dom_html.dart';
