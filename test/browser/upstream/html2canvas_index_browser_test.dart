// Port of html2canvas src/__tests__/index.ts, in Chrome.
//
// Upstream calls `html2canvas(element, options)` with jest mocks of the
// logger, `parseBounds` (200x50), `DocumentCloner`, `parseTree` and
// `CanvasRenderer`, and asserts the context/RenderConfigurations passed to
// the `CanvasRenderer` constructor and whether `DocumentCloner.destroy` was
// called. Dart cannot mock those collaborators, so the same facts are
// observed through the port's API on a real DOM:
//
// * an element really laid out at 200x50 px, with the window scrolled to
//   (12, 34) (upstream: `pageXOffset: 12, pageYOffset: 34`);
// * the debug log (`logging: true` + `logSink`), which reports the window
//   bounds, the render size and the scale the renderer is created with;
// * the painted Context2D (the background is `fillRect(x, y, width,
//   height)` of the render configuration, in the target's coordinates);
// * the clone container (`.html2canvas-container`) in the live DOM, which
//   `DocumentCloner.destroy()` removes.
//
// The port paints into a jsPDF `Context2D` given as the (mandatory) target
// instead of an HTML canvas: "use existing canvas" is ported as "renders
// into the given target context".
@TestOn('browser')
library;

import 'dart:html' as html;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

const String _container = '.html2canvas-container';

void main() {
  group('html2canvas', () {
    late html.DivElement element;
    late html.DivElement spacer;
    late List<String> log;

    setUp(() {
      // Make the page scrollable and scroll it to (12, 34).
      spacer = html.DivElement()
        ..style.position = 'absolute'
        ..style.left = '0'
        ..style.top = '0'
        ..style.width = '10000px'
        ..style.height = '10000px';
      element = html.DivElement()
        ..style.position = 'absolute'
        ..style.left = '0'
        ..style.top = '0'
        ..style.width = '200px'
        ..style.height = '50px'
        ..style.margin = '0';
      html.document.body!
        ..append(spacer)
        ..append(element);
      html.window.scrollTo(12, 34);
      log = <String>[];
    });

    tearDown(() {
      element.remove();
      spacer.remove();
      html.document
          .querySelectorAll(_container)
          .forEach((html.Element e) => e.remove());
      html.window.scrollTo(0, 0);
    });

    Html2CanvasOptions options({
      String? backgroundColor = '#ffffff',
      bool removeContainer = true,
    }) =>
        Html2CanvasOptions(
          backgroundColor: backgroundColor,
          removeContainer: removeContainer,
          logging: true,
          logSink: (String level, String message) => log.add(message),
        );

    JsPdf newDoc() => JsPdf(const JsPdfOptions(unit: 'pt', floatPrecision: 2));

    /// The render configuration as reported by the renderer.
    void expectRenderConfiguration() {
      final num scale = html.window.devicePixelRatio;
      // windowBounds: left 12, top 34.
      expect(log, contains(endsWith('scrolled to -12,-34')));
      // width 200, height 50.
      expect(log, contains(endsWith(' with size 200x50')));
      // scale: devicePixelRatio (1 in jest and in headless Chrome).
      expect(
          log,
          contains(endsWith('Canvas renderer initialized (200x50) with scale '
              '${scale.toInt() == scale ? scale.toInt() : scale}')));
    }

    /// The background `fillRect(x, y, width, height)` of the render
    /// configuration: at the target origin (x: 0, y: 0), 200x50 CSS px
    /// times the scale.
    List<double> backgroundBox() {
      final double scale = html.window.devicePixelRatio.toDouble();
      return <double>[0, 0, 200 * scale, 50 * scale];
    }

    test('should render with an element', () async {
      final JsPdf doc = newDoc();
      await html2canvas(element, doc.context2d, options());

      expectRenderConfiguration();
      final String out = doc.output() as String;
      // backgroundColor: 0xffffffff.
      expect(out, contains('1. 1. 1. rg\n'));
      expect(_filledBoxes(doc), <List<double>>[backgroundBox()]);
      // DocumentCloner.destroy: the clone container is removed.
      expect(html.document.querySelector(_container), isNull);
    });

    test('should have transparent background with backgroundColor: null',
        () async {
      final JsPdf doc = newDoc();
      await html2canvas(element, doc.context2d, options(backgroundColor: null));

      expectRenderConfiguration();
      // Transparent: the background is not painted at all.
      expect(_filledBoxes(doc), isEmpty);
    });

    test('should use existing canvas when given as option', () async {
      // The given target (a jsPDF Context2D) is the one painted into and
      // returned.
      final JsPdf doc = newDoc();
      final Context2D target = doc.context2d;
      final Context2D result = await html2canvas(element, target, options());

      expect(identical(result, target), isTrue);
      expect(_filledBoxes(doc), <List<double>>[backgroundBox()]);
    });

    test('should not remove cloned window when removeContainer: false',
        () async {
      final JsPdf doc = newDoc();
      await html2canvas(
          element, doc.context2d, options(removeContainer: false));

      expectRenderConfiguration();
      expect(_filledBoxes(doc), <List<double>>[backgroundBox()]);
      // DocumentCloner.destroy was not called: the clone is still attached.
      final html.Element? container = html.document.querySelector(_container);
      expect(container, isNotNull);
      expect(container!.isConnected, isTrue);
    });
  });
}

/// Bounding boxes `[x, y, width, height]` (top-left origin, document
/// units) of the filled paths (`m`/`l` ... `f`) of the first page.
List<List<double>> _filledBoxes(JsPdf doc) {
  final String out = doc.output() as String;
  final String content =
      RegExp(r'stream\n([\s\S]*?)endstream').firstMatch(out)!.group(1)!;
  final double pageHeight = doc.getPageHeight();
  final List<List<double>> boxes = <List<double>>[];
  final List<List<double>> points = <List<double>>[];
  for (final String line in content.split('\n')) {
    final RegExpMatch? m = RegExp(r'^(\S+) (\S+) [ml]$').firstMatch(line);
    if (m != null) {
      points
          .add(<double>[double.parse(m.group(1)!), double.parse(m.group(2)!)]);
    } else if (line == 'f' && points.isNotEmpty) {
      final Iterable<double> xs = points.map((List<double> p) => p[0]);
      final Iterable<double> ys =
          points.map((List<double> p) => pageHeight - p[1]);
      final double x0 = xs.reduce((double a, double b) => a < b ? a : b);
      final double y0 = ys.reduce((double a, double b) => a < b ? a : b);
      final double x1 = xs.reduce((double a, double b) => a > b ? a : b);
      final double y1 = ys.reduce((double a, double b) => a > b ? a : b);
      double r(double v) => (v * 100).round() / 100;
      boxes.add(<double>[r(x0), r(y0), r(x1 - x0), r(y1 - y0)]);
      points.clear();
    } else if (!RegExp(r' (w|rg|G|J|j)$').hasMatch(line)) {
      points.clear();
    }
  }
  return boxes;
}
