// Port of html2canvas src/__tests__/index.ts.
//
// Upstream calls `html2canvas(element)` with jest mocks of the logger,
// `parseBounds` (200x50), `DocumentCloner`, `parseTree`, the stacking
// context and `CanvasRenderer`, and asserts the arguments the renderer
// constructor receives. In the Dart port `html2canvas()` is the browser
// entry point (`platform/dom_html.dart`, `dart:html`): it needs a real
// `Element` attached to a document, clones it into the live DOM and builds
// the `CanvasRenderer` internally, and Dart has no module mocking to
// intercept those collaborators. On the VM `html2canvas()` is a stub that
// throws `UnsupportedError`. The four cases run in Chrome, observing the same
// facts through the port's API (log, painted Context2D, clone container), in
// test/browser/upstream/html2canvas_index_browser_test.dart.
library;

import 'package:test/test.dart';

const String _skip = 'html2canvas() needs a browser DOM (dart:html); ported '
    'to Chrome in test/browser/upstream/html2canvas_index_browser_test.dart';

void main() {
  group('html2canvas', () {
    test('should render with an element', () {}, skip: _skip);

    test('should have transparent background with backgroundColor: null', () {},
        skip: _skip);

    test('should use existing canvas when given as option', () {}, skip: _skip);

    test('should not remove cloned window when removeContainer: false', () {},
        skip: _skip);
  });
}
