import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/modules/context2d.dart';
import 'package:test/test.dart';

CssParsedDeclaration css(Map<String, String> props) =>
    CssParsedDeclaration.fromMap(<String, String>{
      'display': 'block',
      'color': 'rgb(0, 0, 0)',
      ...props
    });

ElementContainer box(Map<String, String> props, Bounds bounds) =>
    ElementContainer(css(props), bounds);

/// Records drawImage calls while delegating everything else.
class RecordingContext2D extends Context2D {
  RecordingContext2D(super.pdf);

  final List<List<Object?>> images = <List<Object?>>[];

  @override
  void drawImage(dynamic img,
      [double? sx,
      double? sy,
      double? swidth,
      double? sheight,
      double? dx,
      double? dy,
      double? dwidth,
      double? dheight]) {
    images
        .add(<Object?>[img, sx, sy, swidth, sheight, dx, dy, dwidth, dheight]);
  }
}

String contentStream(JsPdf doc) {
  final String out = doc.output() as String;
  final int start = out.indexOf('stream');
  return out.substring(start, out.indexOf('endstream', start));
}

Future<String> render(ElementContainer root,
    {RenderConfigurations? options,
    Html2CanvasResourceCache? cache,
    Context2D Function(JsPdf doc)? context}) async {
  final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
  root.flags |= ContainerFlags.createsRealStackingContext;
  final Context2D ctx = context?.call(doc) ?? doc.context2d;
  await CanvasRenderer(
    Html2CanvasContext(cache: cache ?? MapResourceCache()),
    options ?? const RenderConfigurations(width: 300, height: 200),
    ctx,
  ).render(root);
  return contentStream(doc);
}

void main() {
  test('paints background, border and text', () async {
    final ElementContainer root = box(<String, String>{
      'background-color': 'rgb(255, 0, 0)',
      'border-top-width': '2px',
      'border-top-style': 'solid',
      'border-top-color': 'rgb(0, 0, 255)',
    }, const Bounds(0, 0, 200, 100));
    final ElementContainer p = box(<String, String>{
      'color': 'rgb(0, 128, 0)',
      'font-size': '16px',
      'font-family': 'Arial',
      'text-decoration-line': 'underline',
    }, const Bounds(10, 10, 100, 20));
    p.textNodes.add(TextContainer('Hello',
        <TextBounds>[const TextBounds('Hello', Bounds(10, 10, 40, 18))]));
    root.elements.add(p);

    final String ops = await render(root);
    // Context2D writes colors and coordinates like jsPDF (default float
    // precision 16).
    expect(ops, contains('1. 0. 0. rg'), reason: 'red background');
    expect(ops, contains('0. 0. 1. rg'), reason: 'blue top border');
    expect(ops, contains('200. 839.8899999999999864 l'),
        reason: 'border is 2pt high');
    expect(ops, contains('(Hello) Tj'));
    expect(ops, matches(RegExp(r'0\.? 0\.502 0\.? rg')), reason: 'green text');
    // Underline: 1px rect at the baseline (10 + 0.9 * 16 = 24.4 -> 24).
    expect(ops, contains('10. 817.8899999999999864 m'));
    // Painting order: background before text.
    expect(ops.indexOf('1. 0. 0. rg'), lessThan(ops.indexOf('(Hello) Tj')));
  });

  test('applies scale and translation like html2canvas', () async {
    final ElementContainer root = box(<String, String>{
      'background-color': 'rgb(0, 0, 0)',
    }, const Bounds(100, 50, 200, 100));
    final String ops = await render(root,
        options: const RenderConfigurations(
            scale: 0.5, x: 100, y: 50, width: 200, height: 100));
    // (100,50)-(300,150) -> translate(-100,-50) -> scale 0.5 -> (0,0)-(100,50)
    expect(ops, contains('0. 841.8899999999999864 m'));
    expect(ops, contains('100. 791.8899999999999864 l'));
  });

  test('stacking order follows z-index', () async {
    final ElementContainer root =
        box(<String, String>{}, const Bounds(0, 0, 300, 200));
    final ElementContainer high = box(<String, String>{
      'position': 'relative',
      'z-index': '2',
      'background-color': 'rgb(0, 0, 255)',
    }, const Bounds(0, 0, 50, 50))
      ..flags |= ContainerFlags.createsRealStackingContext;
    final ElementContainer low = box(<String, String>{
      'position': 'relative',
      'z-index': '1',
      'background-color': 'rgb(0, 255, 0)',
    }, const Bounds(0, 0, 50, 50))
      ..flags |= ContainerFlags.createsRealStackingContext;
    final ElementContainer negative = box(<String, String>{
      'position': 'relative',
      'z-index': '-1',
      'background-color': 'rgb(255, 0, 0)',
    }, const Bounds(0, 0, 50, 50))
      ..flags |= ContainerFlags.createsRealStackingContext;
    root.elements.addAll(<ElementContainer>[high, low, negative]);

    final StackingContext stack = parseStackingContexts(root);
    expect(stack.positiveZIndex.length, 2);
    expect(stack.negativeZIndex.length, 1);

    final String ops = await render(root);
    final int red = ops.indexOf('1. 0. 0. rg');
    final int green = ops.indexOf('0. 1. 0. rg');
    final int blue = ops.indexOf('0. 0. 1. rg');
    expect(red, greaterThanOrEqualTo(0));
    expect(red, lessThan(green));
    expect(green, lessThan(blue));
  });

  test('list markers are generated for list items', () async {
    final ElementContainer root =
        box(<String, String>{}, const Bounds(0, 0, 300, 200));
    final OlElementContainer ol = OlElementContainer(
        css(<String, String>{}), const Bounds(0, 0, 300, 60),
        start: 3)
      ..flags |= ContainerFlags.isListOwner;
    for (int i = 0; i < 2; i++) {
      ol.elements.add(LiElementContainer(
          css(<String, String>{
            'display': 'list-item',
            'list-style-type': 'decimal',
            'font-size': '12px',
          }),
          Bounds(40, i * 20.0, 200, 20)));
    }
    root.elements.add(ol);
    final StackingContext stack = parseStackingContexts(root);
    final List<String?> markers = stack.nonInlineLevel
        .map((ElementPaint p) => p.listValue)
        .whereType<String>()
        .toList();
    expect(markers, <String>['3. ', '4. ']);

    final String ops = await render(root);
    expect(ops, contains('(3. ) Tj'));
    expect(ops, contains('(4. ) Tj'));
  });

  test('opacity, transform and overflow effects', () async {
    final ElementContainer root =
        box(<String, String>{}, const Bounds(0, 0, 300, 200));
    final ElementContainer translucent = box(<String, String>{
      'opacity': '0.5',
      'background-color': 'rgb(0, 0, 255)',
      'transform': 'matrix(1, 0, 0, 1, 20, 10)',
      'overflow': 'hidden',
    }, const Bounds(0, 0, 50, 50))
      ..flags |= ContainerFlags.createsRealStackingContext;
    root.elements.add(translucent);
    final String ops = await render(root);
    expect(ops, contains('/GS'), reason: 'opacity uses an ExtGState');
    expect(ops, contains('W n'), reason: 'overflow clip');
    // translate(25,25) * matrix(.., 20, 10) * translate(-25,-25): +20/+10.
    expect(ops, contains('20 831.89 m'));
  });

  test('dashed, dotted and double borders', () async {
    final ElementContainer root = box(<String, String>{
      'border-top-width': '4px',
      'border-top-style': 'dashed',
      'border-top-color': 'rgb(255, 0, 0)',
      'border-bottom-width': '2px',
      'border-bottom-style': 'dotted',
      'border-bottom-color': 'rgb(0, 255, 0)',
      'border-left-width': '6px',
      'border-left-style': 'double',
      'border-left-color': 'rgb(0, 0, 255)',
    }, const Bounds(0, 0, 200, 100));
    final String ops = await render(root);
    expect(ops, contains('1. 0. 0. RG'));
    expect(ops, matches(RegExp(r'\[\d+\.\d* \d+\.\d*\] [\d.]+ d')),
        reason: 'dash pattern');
    expect(ops, contains('1 J'), reason: 'dotted uses round caps');
    expect(ops, contains('0. 0. 1. rg'), reason: 'double border filled');
  });

  test('linear gradient background', () async {
    final ElementContainer root = box(<String, String>{
      'background-image':
          'linear-gradient(to right, rgb(255, 0, 0), rgb(0, 0, 255))',
      'background-size': 'auto',
      'background-repeat': 'no-repeat',
    }, const Bounds(0, 0, 100, 50));
    final String ops = await render(root);
    // Native CanvasGradient -> PDF shading pattern; approximation -> many fills.
    expect(
        ops.contains('/Pattern') ||
            ops.contains(' scn') ||
            ops.contains('sh') ||
            RegExp(r' rg').allMatches(ops).length > 10,
        isTrue);
  });

  test('replaced elements and background images use drawImage', () async {
    final Object fakeImage = Object();
    final MapResourceCache cache = MapResourceCache(<String, Html2CanvasImage>{
      'a.png': Html2CanvasImage(fakeImage, 10, 10),
    });
    final ElementContainer root = box(<String, String>{
      'background-image': 'url(a.png)',
      'background-repeat': 'repeat-x',
      'background-size': 'auto',
    }, const Bounds(0, 0, 25, 10));
    root.elements.add(ImageElementContainer(
        css(<String, String>{'display': 'inline'}), const Bounds(0, 20, 40, 20),
        src: 'a.png', intrinsicWidth: 10, intrinsicHeight: 10));

    late RecordingContext2D recorder;
    await render(root, cache: cache, context: (JsPdf doc) {
      recorder = RecordingContext2D(doc);
      return recorder;
    });
    // 3 background tiles (10 + 10 + 5 cropped) + 1 <img>.
    expect(recorder.images.length, 4);
    expect(recorder.images[2].sublist(1), <double>[0, 0, 5, 10, 20, 0, 5, 10]);
    expect(
        recorder.images.last.sublist(1), <double>[0, 0, 10, 10, 0, 20, 40, 20]);
    expect(identical(recorder.images.last.first, fakeImage), isTrue);
  });

  test('inputs: checkbox mark and text value', () async {
    final ElementContainer root =
        box(<String, String>{}, const Bounds(0, 0, 300, 200));
    root.elements.add(InputElementContainer(
        css(<String, String>{'display': 'inline-block'}),
        const Bounds(0, 0, 20, 10),
        type: 'checkbox',
        checked: true,
        value: ''));
    root.elements.add(InputElementContainer(
        css(<String, String>{'display': 'inline-block', 'font-size': '10px'}),
        const Bounds(0, 30, 100, 20),
        type: 'password',
        value: inputDisplayValue(type: 'password', value: 'abc')));
    final String ops = await render(root);
    // jsPDF `setFillColor` precision (2 decimals): 42/255 and 222/255.
    expect(ops, contains('0.16 0.16 0.16 rg'), reason: 'check mark color');
    expect(ops, contains('0.87 0.87 0.87 rg'), reason: 'checkbox bg');
    expect(ops, contains('Tj'), reason: 'password bullets');
  });

  test('invisible elements are skipped', () async {
    final ElementContainer root =
        box(<String, String>{}, const Bounds(0, 0, 300, 200));
    root.elements.add(box(<String, String>{
      'visibility': 'hidden',
      'background-color': 'rgb(255, 0, 0)',
    }, const Bounds(0, 0, 10, 10)));
    final String ops = await render(root);
    expect(ops, isNot(contains('1 0 0 rg')));
  });

  test('BoundCurves with radius produce bezier paths', () {
    final ElementContainer element = box(<String, String>{
      'border-top-left-radius': '10px',
      'border-top-width': '2px',
    }, const Bounds(0, 0, 100, 50));
    final BoundCurves curves = BoundCurves(element);
    expect(curves.topLeftBorderBox, isA<BezierCurve>());
    expect(curves.topRightBorderBox, isA<Vector>());
    final List<PathSegment> top = parsePathForBorder(curves, 0);
    expect(top.length, 4);
    expect(contentBox(element), const Bounds(0, 2, 100, 48));
    expect(paddingBox(element), const Bounds(0, 2, 100, 48));
  });

  test('background size and repeat path', () {
    final ElementContainer element = box(<String, String>{
      'background-size': 'contain',
      'background-repeat': 'no-repeat',
      'background-position': '50% 50%',
    }, const Bounds(0, 0, 200, 100));
    final BackgroundRendering r =
        calculateBackgroundRendering(element, 0, <double?>[50, 50, 1]);
    expect(<double>[r.width, r.height], <double>[100, 100]);
    expect(r.offsetX, 50);
    expect(r.offsetY, 0);
  });
}
