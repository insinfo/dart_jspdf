import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// 8x8 RGB PNG (red/blue squares on white), used for image patterns.
final Uint8List _tilePng = base64.decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAH0lEQVQI12P8z4AE/iN4TAw4'
    'AOkSLMjmMjJSYhROCQACrQUP+9P6sQAAAABJRU5ErkJggg==');

JsPdf _doc([double width = 200, double height = 200]) =>
    JsPdf(JsPdfOptions(unit: 'pt', format: <double>[width, height]));

String _page(JsPdf pdf, int page) => pdf.internal.pages[page].join('\n');

/// Returns the body of object [id] in [output].
String _object(String output, int id) {
  final RegExpMatch? match =
      RegExp('(?:^|\\n)$id 0 obj\\n([\\s\\S]*?)\\nendobj').firstMatch(output);
  expect(match, isNotNull, reason: 'object $id not found');
  return match!.group(1)!;
}

/// Object number of resource [name] in [category] of the resource dict.
int _resourceId(String output, String category, String name) {
  final RegExpMatch? dict =
      RegExp('/$category <<\\n([\\s\\S]*?)\\n>>').firstMatch(output);
  expect(dict, isNotNull, reason: '/$category dictionary missing');
  final RegExpMatch? entry =
      RegExp('/$name (\\d+) 0 R').firstMatch(dict!.group(1)!);
  expect(entry, isNotNull, reason: '/$name missing in /$category');
  return int.parse(entry!.group(1)!);
}

void main() {
  group('gradient transparent stops (premultiplied like canvas)', () {
    test('transparent stop takes neighbour colors', () {
      final CanvasGradient g = CanvasGradient('linear', <double>[0, 0, 1, 0])
        ..addColorStop(0, 'red')
        ..addColorStop(0.5, 'rgba(0, 0, 0, 0)')
        ..addColorStop(1, 'blue');
      final List<CanvasColorStop> stops = g.normalizedStops();
      expect(stops.length, 4);
      expect(<int>[stops[1].rgba.r, stops[1].rgba.b], <int>[255, 0]);
      expect(<int>[stops[2].rgba.r, stops[2].rgba.b], <int>[0, 255]);
      expect(stops[1].rgba.a, 0);
      expect(stops[2].offset, 0.5);
    });

    test('fade to transparent keeps the opaque color', () {
      final CanvasGradient g =
          CanvasGradient('radial', <double>[0, 0, 0, 0, 0, 1])
            ..addColorStop(0, 'rgb(255, 0, 0)')
            ..addColorStop(1, 'rgba(255, 0, 0, 0)');
      final List<CanvasColorStop> stops = g.normalizedStops();
      expect(stops.last.rgba.r, 255);
      expect(stops.last.rgba.a, 0);
      final CanvasGradient t = CanvasGradient('linear', <double>[0, 0, 1, 0])
        ..addColorStop(0, 'transparent')
        ..addColorStop(1, '#00ff00');
      expect(t.normalizedStops().first.rgba.g, 255);
    });
  });

  group('gradients', () {
    test('linear gradient fills with an axial shading pattern', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      final CanvasGradient gradient = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, '#ff0000')
        ..addColorStop(1, 'blue');
      ctx
        ..fillStyle = gradient
        ..fillRect(10, 20, 100, 50);

      expect(ctx.fillStyle, '#ff0000');
      expect(ctx.fillPaint, same(gradient));
      final String content = _page(pdf, 1);
      expect(content, contains('/Pattern cs /C2dP1 scn'));
      expect(content, contains('10 180 m'));
      expect(content, contains('\nf\nQ'));

      final String out = pdf.output() as String;
      final String pattern = _object(out, _resourceId(out, 'Pattern', 'C2dP1'));
      expect(pattern, contains('/Type /Pattern /PatternType 2'));
      expect(pattern, contains('/Matrix [1 0 0 -1 0 200]'));
      final int shadingId = int.parse(
          RegExp(r'/Shading (\d+) 0 R').firstMatch(pattern)!.group(1)!);
      final String shading = _object(out, shadingId);
      expect(shading, contains('/ShadingType 2'));
      expect(shading, contains('/ColorSpace /DeviceRGB'));
      expect(shading, contains('/Coords [0 0 100 0]'));
      expect(
          shading,
          contains(
              '/FunctionType 2 /Domain [0 1] /C0 [1 0 0] /C1 [0 0 1] /N 1'));
      expect(shading, contains('/Extend [true true]'));
    });

    test('multiple stops use a stitching function over exponentials', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 0, 100)
        ..addColorStop(0, 'red')
        ..addColorStop(0.25, 'lime')
        ..addColorStop(0.5, 'blue')
        ..addColorStop(1, 'black');
      ctx.fillRect(0, 0, 50, 100);

      final String out = pdf.output() as String;
      expect(out, contains('/FunctionType 3 /Domain [0 1] /Functions ['));
      expect(out, contains('/Bounds [0.25 0.5] /Encode [0 1 0 1 0 1]'));
      expect(RegExp('/FunctionType 2').allMatches(out).length, 3);
    });

    test('stops are sorted and padded to cover [0, 1]', () {
      final CanvasGradient gradient =
          CanvasGradient('linear', <double>[0, 0, 1, 0])
            ..addColorStop(0.8, 'blue')
            ..addColorStop(0.2, 'red');
      final List<CanvasColorStop> stops = gradient.normalizedStops();
      expect(
          stops.map((CanvasColorStop s) => s.offset), <double>[0, 0.2, 0.8, 1]);
      expect(stops.first.color, 'red');
      expect(stops.last.color, 'blue');
    });

    test('radial gradient uses ShadingType 3 with both circles', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createRadialGradient(50, 50, 0, 60, 50, 40)
        ..addColorStop(0, 'white')
        ..addColorStop(1, 'black');
      ctx
        ..beginPath()
        ..arc(50, 50, 40, 0, 2 * pi)
        ..fill();

      final String out = pdf.output() as String;
      expect(out, contains('/ShadingType 3'));
      expect(out, contains('/Coords [50 50 0 60 50 40]'));
      expect(out, contains('/C0 [1 1 1] /C1 [0 0 0]'));
    });

    test('pattern matrix includes the CTM and the page flip', () {
      final JsPdf pdf = _doc(200, 300);
      final Context2D ctx = pdf.context2d
        ..translate(10, 20)
        ..scale(2, 3);
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 10, 0)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx.fillRect(0, 0, 10, 10);

      final String out = pdf.output() as String;
      expect(out, contains('/Matrix [2 0 0 -3 10 280]'));
    });

    test('pattern matrix accounts for the document scale factor', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'mm', format: <double>[100, 100]));
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 10, 0)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx.fillRect(0, 0, 10, 10);
      final double k = pdf.scaleFactor;
      final String out = pdf.output() as String;
      final RegExpMatch m =
          RegExp(r'/Matrix \[([\d.]+) 0 0 (-[\d.]+) 0 ([\d.]+)\]')
              .firstMatch(out)!;
      expect(double.parse(m.group(1)!), closeTo(k, 1e-5));
      expect(double.parse(m.group(2)!), closeTo(-k, 1e-5));
      expect(double.parse(m.group(3)!), closeTo(100 * k, 1e-4));
    });

    test('gradient strokes use the Pattern stroke color space', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.strokeStyle = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx.strokeRect(10, 10, 50, 50);
      expect(_page(pdf, 1), contains('/Pattern CS /C2dP1 SCN'));
      expect(_page(pdf, 1), contains('\nS\nQ'));
    });

    test('identical paints reuse the same pattern resource', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx
        ..fillRect(0, 0, 10, 10)
        ..fillRect(20, 0, 10, 10);
      expect(RegExp('/C2dP1 scn').allMatches(_page(pdf, 1)).length, 2);
      final String out = pdf.output() as String;
      expect(RegExp('/PatternType 2').allMatches(out).length, 1);
    });

    test('uniform stop alpha becomes a fill opacity ExtGState', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, 'rgba(255, 0, 0, 0.5)')
        ..addColorStop(1, 'rgba(0, 0, 255, 0.5)');
      ctx.fillRect(0, 0, 10, 10);
      final String out = pdf.output() as String;
      expect(out, contains('/ca 0.5'));
      expect(out, isNot(contains('/SMask')));
    });

    test('varying stop alpha is rendered with a luminosity soft mask', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, 'rgba(255, 0, 0, 1)')
        ..addColorStop(1, 'rgba(255, 0, 0, 0)');
      ctx.fillRect(0, 0, 100, 10);

      final String content = _page(pdf, 1);
      final RegExpMatch gs = RegExp(r'/(C2dSM\d+) gs').firstMatch(content)!;
      final String out = pdf.output() as String;
      final String ext =
          _object(out, _resourceId(out, 'ExtGState', gs.group(1)!));
      expect(ext, contains('/SMask << /Type /Mask /S /Luminosity /G'));
      expect(out, contains('/ColorSpace /DeviceGray'));
      expect(out, contains('/C0 [1] /C1 [0]'));
      expect(
          out,
          contains(
              '/Group << /Type /Group /S /Transparency /CS /DeviceGray >>'));
    });

    test('gradient without stops or with degenerate geometry paints nothing',
        () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 100, 0);
      ctx.fillRect(0, 0, 10, 10);
      ctx.fillStyle = ctx.createLinearGradient(5, 5, 5, 5)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx.fillRect(0, 0, 10, 10);
      expect(_page(pdf, 1), isNot(contains(' re\n')));
      expect(_page(pdf, 1), isNot(contains('\nf\n')));
    });

    test('addColorStop validates offset and radial radii', () {
      final Context2D ctx = _doc().context2d;
      final CanvasGradient gradient = ctx.createLinearGradient(0, 0, 1, 1);
      expect(() => gradient.addColorStop(1.5, 'red'), throwsRangeError);
      expect(() => gradient.addColorStop(double.nan, 'red'), throwsRangeError);
      expect(
          () => ctx.createRadialGradient(0, 0, -1, 0, 0, 1), throwsRangeError);
    });

    test('gradient text is clipped text (7 Tr) filled with the pattern', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..font = '20px helvetica';
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 100, 0)
        ..addColorStop(0, 'red')
        ..addColorStop(1, 'blue');
      ctx.fillText('Hi', 10, 50);
      final String content = _page(pdf, 1);
      expect(content, contains('7 Tr'));
      expect(
          content,
          matches(RegExp(
              r'\(Hi\) Tj\nET\n/Pattern cs /C2dP1 scn\n0 0 200 200 re\nf\nQ')));
    });

    test('without a JsPdf the gradient falls back to its first color', () {
      final _FakePdf fake = _FakePdf();
      final Context2D ctx = Context2D(fake);
      ctx.fillStyle = ctx.createLinearGradient(0, 0, 10, 0)
        ..addColorStop(0, '#00ff00')
        ..addColorStop(1, 'blue');
      ctx.fillRect(0, 0, 10, 10);
      expect(fake.raw.join('\n'), contains('0 1 0 rg'));
    });
  });

  group('image patterns', () {
    test('createPattern renders a tiling pattern with its own image', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      final CanvasPattern pattern = ctx.createPattern(_tilePng, 'repeat');
      expect(pattern.width, 8);
      expect(pattern.height, 8);
      ctx
        ..fillStyle = pattern
        ..fillRect(10, 10, 80, 80);

      expect(_page(pdf, 1), contains('/Pattern cs /C2dP1 scn'));
      final String out = pdf.output() as String;
      final String tiling = _object(out, _resourceId(out, 'Pattern', 'C2dP1'));
      expect(tiling, contains('/Type /Pattern'));
      expect(tiling, contains('/PatternType 1'));
      expect(tiling, contains('/PaintType 1'));
      expect(tiling, contains('/TilingType 1'));
      expect(tiling, contains('/BBox [0 0 8 8]'));
      expect(tiling, contains('/XStep 8'));
      expect(tiling, contains('/YStep 8'));
      expect(tiling, contains('/Matrix [1 0 0 -1 0 200]'));
      expect(tiling, contains('q 8 0 0 -8 0 8 cm /C2dIm Do Q'));
      final int imageId = int.parse(RegExp(r'/XObject << /C2dIm (\d+) 0 R')
          .firstMatch(tiling)!
          .group(1)!);
      final String image = _object(out, imageId);
      expect(image, contains('/Subtype /Image'));
      expect(image, contains('/Width 8'));
    });

    test('repeat-x / repeat-y / no-repeat use huge steps on the other axis',
        () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d;
      ctx
        ..fillStyle = ctx.createPattern(_tilePng, 'repeat-x')
        ..fillRect(0, 0, 50, 50)
        ..fillStyle = ctx.createPattern(_tilePng, 'repeat-y')
        ..fillRect(0, 0, 50, 50)
        ..fillStyle = ctx.createPattern(_tilePng, 'no-repeat', 20, 10)
        ..fillRect(0, 0, 50, 50);
      final String out = pdf.output() as String;
      expect(out, contains('/XStep 8\n/YStep 100000'));
      expect(out, contains('/XStep 100000\n/YStep 8'));
      expect(out, contains('/BBox [0 0 20 10]\n/XStep 100000\n/YStep 100000'));
    });

    test('createPattern validates the repetition', () {
      final Context2D ctx = _doc().context2d;
      expect(
          () => ctx.createPattern(_tilePng, 'diagonal'), throwsArgumentError);
      expect(ctx.createPattern(_tilePng, '').repetition, 'repeat');
    });
  });

  group('auto paging', () {
    test('content beyond the page height is drawn on page 2', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..autoPaging = true;
      ctx.fillRect(10, 250, 50, 20);

      expect(pdf.getNumberOfPages(), 2);
      expect(_page(pdf, 1), isNot(contains(' rg')));
      final String page2 = _page(pdf, 2);
      // y 250..270 on page 2 => 50..70 => PDF 150..130 (jsPDF numbers).
      expect(page2, contains('10. 150. m'));
      expect(page2, contains('60. 130. l'));
    });

    test('shapes crossing a page break are drawn on both pages', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..autoPaging = 'slice';
      ctx.fillRect(10, 150, 50, 100);

      expect(pdf.getNumberOfPages(), 2);
      expect(_page(pdf, 1), contains('10. 50. m'));
      expect(_page(pdf, 1), contains('60. -50. l'));
      expect(_page(pdf, 2), contains('10. 250. m'));
      expect(_page(pdf, 2), contains('60. 150. l'));
    });

    test('margins offset the content and clip pages when it spans', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..autoPaging = true
        ..margin = 10;
      ctx.fillRect(10, 170, 20, 20);

      final String page1 = _page(pdf, 1);
      final String page2 = _page(pdf, 2);
      // jsPDF: `rect(margin...).clip().discardPath()` in a q/Q block.
      const String marginClip = 'q\n10. 190. 180. -180. re\nW\nn';
      expect(page1, contains(marginClip));
      // device (10,170) + (margin 10, top margin 10) => (20,180) => PDF y 20
      expect(page1, contains('20. 20. m'));
      // page 2 shift: -180 + 10 => y 170 => 0 => PDF 200, y 190 => PDF 180
      expect(page2, contains('20. 200. m'));
      expect(page2, contains('40. 180. l'));
      expect(page2, contains(marginClip));
    });

    test('posX/posY shift content on the first page', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..autoPaging = true
        ..posX = 5
        ..posY = 30;
      ctx.fillRect(0, 0, 10, 10);
      expect(_page(pdf, 1), contains('5. 170. m'));
      expect(pdf.getNumberOfPages(), 1);
    });

    test('text beyond the page lands on page 2 with the page offset', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..autoPaging = true
        ..font = '10px helvetica';
      ctx.fillText('Hello', 10, 250);

      expect(pdf.getNumberOfPages(), 2);
      expect(_page(pdf, 1), isNot(contains('(Hello) Tj')));
      final String page2 = _page(pdf, 2);
      expect(page2, contains('(Hello) Tj'));
      expect(page2, matches(RegExp(r'10\.? 150\.? Td')));
    });

    test("'text' mode moves a cut line to the next page", () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..autoPaging = 'text'
        ..margin = <double>[10, 10, 10, 10]
        ..font = '20px helvetica';
      // Usable height 180: a line at baseline 178 (ascent 16, descent 4)
      // crosses the bottom margin of page 1.
      ctx.fillText('first', 0, 100);
      ctx.fillText('cut', 0, 178);

      expect(pdf.getNumberOfPages(), 2);
      expect(_page(pdf, 1), contains('(first) Tj'));
      expect(_page(pdf, 1), isNot(contains('(cut) Tj')));
      expect(_page(pdf, 2), contains('(cut) Tj'));
      // jsPDF text box: height = getTextDimensions().h (20) and bottom =
      // baseline + descent, descent = 20 × (lineHeightFactor − 1) = 3, so
      // the box is y 161..181 (171..191 on page 1, bottom margin at 190).
      expect(ctx.prevPageLastElemOffset, closeTo(19, 1e-9));
      // The text top is aligned with the top margin of page 2.
      final RegExpMatch td =
          RegExp(r'([\d.]+) ([\d.]+) Td\n\(cut\)').firstMatch(_page(pdf, 2))!;
      expect(200 - double.parse(td.group(2)!), closeTo(10 + 20 - 3, 1e-6));
    });

    test("slice mode draws the cut line on both pages", () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..autoPaging = true
        ..font = '20px helvetica';
      ctx.fillText('cut', 0, 198);
      expect(_page(pdf, 1), contains('(cut) Tj'));
      expect(_page(pdf, 2), contains('(cut) Tj'));
    });

    test('getPagesByPath maps y positions to pages and adds pages', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..margin = <double>[10, 0, 10, 0];
      expect(
          ctx.getPagesByPath(<String, dynamic>{'type': 'lt', 'x': 0, 'y': 10}),
          <int>[1]);
      expect(
          ctx.getPagesByPath(<String, dynamic>{
            'type': 'rect',
            'x': 0,
            'y': 170,
            'w': 5,
            'h': 200
          }),
          <int>[1, 3]);
      expect(pdf.getNumberOfPages(), 3);
      expect(
          ctx.getPagesByPath(
              <String, dynamic>{'type': 'arc', 'x': 0, 'y': 180, 'radius': 5}),
          <int>[1, 2]);
    });

    test('pageNumberByYPosition honours manual page breaks', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..pageWrapYEnabled = true
        ..pageWrapY = 100
        ..pageBreaks = <double>[50];
      expect(ctx.pageNumberByYPosition(10), 1);
      expect(ctx.pageNumberByYPosition(60), 2);
    });

    test('clip regions are re-applied on every page', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..autoPaging = true;
      ctx
        ..beginPath()
        ..rect(0, 0, 100, 400)
        ..clip()
        ..fillRect(10, 150, 10, 100);
      expect(_page(pdf, 1), contains('W\nn'));
      expect(_page(pdf, 2), contains('W\nn'));
    });
  });

  group('text baseline and alignment', () {
    double yFor(String baseline) {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..font = '16px Helvetica'
        ..textBaseline = baseline
        ..fillText('Hello', 10, 100);
      return fake.textCalls.single.y;
    }

    double xFor(String align, [String direction = 'ltr']) {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..font = '16px Helvetica'
        ..direction = direction
        ..textAlign = align
        ..fillText('Hello', 100, 100);
      return fake.textCalls.single.x;
    }

    // Fake metrics: font 12pt => ascent 9, descent 3, width 20.
    test('textBaseline offsets use the font ascent/descent', () {
      expect(yFor('alphabetic'), closeTo(100, 1e-9));
      expect(yFor('top'), closeTo(109, 1e-9));
      expect(yFor('hanging'), closeTo(107.2, 1e-9));
      expect(yFor('middle'), closeTo(103, 1e-9));
      expect(yFor('ideographic'), closeTo(97, 1e-9));
      expect(yFor('bottom'), closeTo(97, 1e-9));
    });

    test('textAlign offsets use the measured width', () {
      expect(xFor('left'), closeTo(100, 1e-9));
      expect(xFor('start'), closeTo(100, 1e-9));
      expect(xFor('center'), closeTo(90, 1e-9));
      expect(xFor('right'), closeTo(80, 1e-9));
      expect(xFor('end'), closeTo(80, 1e-9));
      expect(xFor('start', 'rtl'), closeTo(80, 1e-9));
      expect(xFor('end', 'rtl'), closeTo(100, 1e-9));
    });

    test('align is resolved by Context2D (not passed to pdf.text)', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..textAlign = 'center'
        ..fillText('x', 0, 0);
      expect(fake.textCalls.single.align, isNull);
    });

    test('jsPDF getBaseline drives the top baseline with JsPdf', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..font = '20px helvetica'
        ..textBaseline = 'top';
      final Context2dTextMetrics metrics = ctx.measureText('Hg');
      ctx.fillText('Hg', 0, 0);
      final RegExpMatch td =
          RegExp(r'([\d.]+) ([\d.]+) Td').firstMatch(_page(pdf, 1))!;
      // jsPDF `getBaseline('top')`: y + fontSize - descent, with
      // descent = fontSize × (lineHeightFactor − 1) = 3.
      expect(200 - double.parse(td.group(2)!), closeTo(20 - 3, 1e-6));
      final Context2D probe = JsPdf(const JsPdfOptions(unit: 'pt')).context2d
        ..font = '20px helvetica';
      final double ascent = probe.measureText('Hg').fontBoundingBoxAscent;
      expect(metrics.fontBoundingBoxAscent, closeTo(0, 1e-9));
      expect(metrics.alphabeticBaseline, closeTo(-ascent, 1e-9));
    });

    test('measureText reports width and bounding boxes', () {
      final _FakePdf fake = _FakePdf();
      final Context2D ctx = Context2D(fake)
        ..font = '16px Helvetica'
        ..textAlign = 'center';
      final Context2dTextMetrics m = ctx.measureText('Hello');
      expect(m.width, closeTo(20, 1e-9));
      expect(m.actualBoundingBoxLeft, closeTo(10, 1e-9));
      expect(m.actualBoundingBoxRight, closeTo(10, 1e-9));
      expect(m.hangingBaseline, closeTo(7.2, 1e-9));
      expect(m.ideographicBaseline, closeTo(-3, 1e-9));
    });

    test('rotated text is emitted with a text matrix (jsPDF angle)', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..font = '10px helvetica'
        ..translate(50, 50)
        ..rotate(pi / 2);
      ctx.fillText('R', 0, 0);
      final String content = _page(pdf, 1);
      // 90° clockwise on screen: the baseline points down the page and the
      // glyph "up" vector points right => text matrix [0 -1 1 0 50 150]
      // (jsPDF: `text(..., {angle: -90})`, cos(-90°) printed with the
      // default float precision).
      expect(content,
          contains('0.0000000000000001 -1. 1. 0.0000000000000001 50. 150. Tm'));
    });

    test('strokeText uses render mode 1 and the stroke color', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..strokeStyle = '#0000ff'
        ..lineWidth = 2
        ..font = '10px helvetica'
        ..strokeText('S', 10, 10);
      final String content = _page(pdf, 1);
      expect(content, contains('1 Tr'));
      expect(content, contains('0. 0. 1. RG'));
      expect(content, contains('2. w'));
    });

    test('line-height in the font shorthand is exposed as lineHeight', () {
      final Context2D ctx = _doc().context2d..font = 'bold 16px/1.5 serif';
      expect(ctx.lineHeight, 1.5);
      ctx.font = '20px/30px serif';
      expect(ctx.lineHeight, 1.5);
      ctx.font = '12px serif';
      expect(ctx.lineHeight, isNull);
    });

    test('font resolution uses registered fonts, then fallbacks', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..font = 'bold 12px "Unknown Font", Courier'
        ..fillText('a', 0, 10)
        ..font = '12px "Unknown Font", serif'
        ..fillText('b', 0, 20);
      final String content = _page(pdf, 1);
      final String courierBold = pdf.fontsByKey.entries
          .firstWhere((MapEntry<String, PdfFont> e) =>
              e.value.postScriptName == 'Courier-Bold')
          .key;
      final String times = pdf.fontsByKey.entries
          .firstWhere((MapEntry<String, PdfFont> e) =>
              e.value.postScriptName == 'Times-Roman')
          .key;
      expect(content, contains('/$courierBold 12 Tf'));
      expect(content, contains('/$times 12 Tf'));
    });
  });

  group('drawing state', () {
    test('globalCompositeOperation maps to a PDF blend mode', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d
        ..globalCompositeOperation = 'multiply'
        ..fillRect(0, 0, 10, 10);
      ctx.globalCompositeOperation = 'not-a-mode';
      expect(ctx.globalCompositeOperation, 'multiply');

      final String content = _page(pdf, 1);
      final RegExpMatch gs = RegExp(r'/(C2dBM\d+) gs').firstMatch(content)!;
      expect(RegExp(r'/C2dBM\d+ gs').allMatches(content).length, 1);
      final String out = pdf.output() as String;
      expect(_object(out, _resourceId(out, 'ExtGState', gs.group(1)!)),
          contains('/BM /Multiply'));
    });

    test('clearRect is ignored by default and paints white otherwise', () {
      final JsPdf pdf = _doc();
      final Context2D ctx = pdf.context2d..fillStyle = '#ff0000';
      ctx.clearRect(0, 0, 10, 10);
      expect(_page(pdf, 1), isNot(contains('re')));
      expect(_page(pdf, 1), isNot(contains('m\n')));

      ctx
        ..ignoreClearRect = false
        ..globalAlpha = 0.5
        ..clearRect(0, 0, 10, 10);
      expect(_page(pdf, 1), contains('1. 1. 1. rg'));
      expect(_page(pdf, 1), isNot(contains('gs')));
      // Dart fix: jsPDF leaves fillStyle white after clearRect.
      expect(ctx.fillStyle, '#ff0000');
    });

    test('clip persists for later operations until restore', () {
      final _FakePdf fake = _FakePdf();
      final Context2D ctx = Context2D(fake)
        ..save()
        ..beginPath()
        ..rect(0, 0, 50, 50)
        ..clip('evenodd')
        ..fillRect(10, 10, 100, 100);
      expect(fake.raw.join('\n'), contains('0 200 m'));
      expect(fake.raw.join('\n'), contains('W* n'));
      fake.raw.clear();
      ctx
        ..restore()
        ..fillRect(10, 10, 100, 100);
      expect(fake.raw.join('\n'), isNot(contains('W')));
    });

    test('save/restore restores styles, transform and paints', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..fillStyle = '#ff0000'
        ..lineWidth = 3;
      final CanvasGradient gradient = ctx.createLinearGradient(0, 0, 1, 0);
      ctx
        ..save()
        ..fillStyle = gradient
        ..strokeStyle = 'blue'
        ..lineWidth = 7
        ..translate(5, 5)
        ..setLineDash(<double>[1, 2])
        ..lineDashOffset = 3
        ..globalAlpha = 0.3
        ..shadowColor = 'red'
        ..beginPath()
        ..moveTo(1, 1);
      expect(ctx.fillPaint, same(gradient));
      ctx.restore();
      expect(ctx.fillStyle, '#ff0000');
      expect(ctx.fillPaint, '#ff0000');
      expect(ctx.strokeStyle, '#000000');
      expect(ctx.lineWidth, 3);
      expect(ctx.getTransform().isIdentity, isTrue);
      expect(ctx.getLineDash(), isEmpty);
      expect(ctx.lineDashOffset, 0);
      expect(ctx.globalAlpha, 1);
      expect(ctx.shadowColor, 'rgba(0, 0, 0, 0)');
      // The current path is not part of the drawing state.
      expect(ctx.path.last['type'], 'mt');
      expect(ctx.path.last['x'], 6);
    });

    test('transform, setTransform, resetTransform and getTransform', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..translate(10, 0)
        ..transform(2, 0, 0, 2, 1, 1);
      expect(ctx.getTransform(), PdfMatrix(2, 0, 0, 2, 11, 1));
      ctx.setTransform(1, 0, 0, 1, 5, 6);
      expect(ctx.getTransform(), PdfMatrix(1, 0, 0, 1, 5, 6));
      ctx.setTransform(PdfMatrix(3, 0, 0, 3, 0, 0));
      expect(ctx.getTransform(), PdfMatrix(3, 0, 0, 3, 0, 0));
      ctx.setTransform(2, double.nan);
      expect(ctx.getTransform(), PdfMatrix(2, 0, 0, 1, 0, 0));
      ctx.resetTransform();
      expect(ctx.getTransform().isIdentity, isTrue);
      ctx.setTransformValues(1, 0, 0, 1, 2, 2);
      ctx.applyTransform(1, 0, 0, 1, 1, 1);
      expect(ctx.getTransform(), PdfMatrix(1, 0, 0, 1, 3, 3));
      expect(() => ctx.translate(double.nan, 0), throwsArgumentError);
    });

    test('lineDashOffset and odd dash arrays are emitted', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..setLineDash(<double>[5])
        ..lineDashOffset = 3
        ..strokeRect(0, 0, 10, 10);
      expect(fake.raw.join('\n'), contains('[5 5] 3 d'));
    });

    test('non-uniform transforms stroke in user space with cm', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..scale(2, 1)
        ..lineWidth = 4
        ..strokeRect(0, 0, 10, 10);
      final String raw = fake.raw.join('\n');
      expect(raw, contains('2 0 0 -1 0 200 cm'));
      expect(raw, contains('4 w'));
      expect(raw, contains('10 0 l'));
    });

    test('uniform scale strokes in device space with scaled width', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..scale(2, 2)
        ..lineWidth = 3
        ..setLineDash(<double>[1, 2])
        ..strokeRect(0, 0, 10, 10);
      final String raw = fake.raw.join('\n');
      expect(raw, contains('6 w'));
      expect(raw, contains('[2 4] 0 d'));
      expect(raw, contains('20 180 l'));
      expect(raw, isNot(contains(' cm')));
    });

    test('shadows paint an offset copy before the shape', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..shadowColor = '#808080'
        ..shadowOffsetX = 5
        ..shadowOffsetY = 5
        ..fillStyle = '#ff0000'
        ..fillRect(0, 0, 10, 10);
      final String raw = fake.raw.join('\n');
      final int shadow = raw.indexOf('0.502 0.502 0.502 rg\n5 195 m');
      final int shape = raw.indexOf('1 0 0 rg\n0 200 m');
      expect(shadow, greaterThanOrEqualTo(0));
      expect(shape, greaterThan(shadow));
    });

    test('stores imageSmoothing, shadowBlur and direction', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..imageSmoothingEnabled = false
        ..imageSmoothingQuality = 'high'
        ..shadowBlur = 4
        ..direction = 'rtl';
      expect(ctx.imageSmoothingEnabled, isFalse);
      expect(ctx.imageSmoothingQuality, 'high');
      expect(ctx.shadowBlur, 4);
      expect(ctx.direction, 'rtl');
    });

    test('globalAlpha ignores out-of-range values', () {
      final Context2D ctx = Context2D(_FakePdf())..globalAlpha = 0.4;
      ctx.globalAlpha = 2;
      ctx.globalAlpha = -1;
      expect(ctx.globalAlpha, 0.4);
    });

    test('fillRect and strokeRect do not touch the current path', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..moveTo(1, 2)
        ..fillRect(0, 0, 5, 5)
        ..strokeRect(0, 0, 5, 5);
      expect(ctx.path.length, 2);
      expect(ctx.path.last['type'], 'mt');
    });

    test('evenodd fill uses f*', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..beginPath()
        ..rect(0, 0, 10, 10)
        ..rect(2, 2, 5, 5)
        ..fill('evenodd');
      expect(fake.raw.join('\n'), contains('\nf*\nQ'));
    });
  });

  group('path geometry', () {
    test('full circle arc is four cubic segments', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..beginPath()
        ..arc(50, 50, 10, 0, 2 * pi)
        ..stroke();
      final String raw = fake.raw.join('\n');
      expect(RegExp(r' c\n').allMatches(raw).length, 4);
      expect(raw, contains('60 150 m'));
      // First quarter goes clockwise on screen through (50, 60).
      expect(raw, contains('50 140 c'));
    });

    test('arc keeps the start angle and draws counterclockwise arcs', () {
      // jsPDF stores an `arc` element, expanded to beziers when drawn.
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..arc(0, 0, 10, pi / 2, 0, true);
      expect(ctx.path[1], <String, dynamic>{
        'type': 'arc',
        'x': 0.0,
        'y': 0.0,
        'radius': 10.0,
        'startAngle': pi / 2,
        'endAngle': 0.0,
        'counterclockwise': true,
      });
      final JsPdf pdf = _doc();
      pdf.context2d
        ..beginPath()
        ..arc(0, 0, 10, pi / 2, 0, true)
        ..stroke();
      final String content = _page(pdf, 1);
      // Starts at (0, 10) and, 90° counterclockwise, is a single segment.
      // (x is cos(-3π/2) × 10 printed with the default float precision.)
      expect(
          content,
          contains(
              '-0.0000000000000018 190. m\n5.52 190. 10. 194.48 10. 200. c'));
      expect(RegExp(r' c\n').allMatches(content), hasLength(1));
    });

    test('arc connects to the current point with a line', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..beginPath()
        ..moveTo(0, 0)
        ..arc(20, 0, 5, 0, pi)
        ..stroke();
      expect(_page(pdf, 1), contains('0. 200. m\n25. 200. l\n'));
    });

    test('arcs stay exact under non-uniform scale (ellipse points)', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..scale(2, 1)
        ..beginPath()
        ..arc(0, 0, 10, 0, pi / 2);
      expect(ctx.path[1]['x'], closeTo(20, 1e-9));
      expect(ctx.path.last['x'], closeTo(0, 1e-9));
      expect(ctx.path.last['y'], closeTo(10, 1e-9));
      final Map<String, dynamic> curve = ctx.path.last;
      // Control points of the standard quarter arc scaled by (2, 1).
      const double kappa = 0.5522847498;
      expect(curve['x1'], closeTo(20, 1e-6));
      expect(curve['y1'], closeTo(10 * kappa, 1e-6));
      expect(curve['x2'], closeTo(20 * kappa, 1e-6));
    });

    test('ellipse honours radii and rotation', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..ellipse(0, 0, 20, 10, pi / 2, 0, pi);
      expect(ctx.path[1]['x'], closeTo(0, 1e-9));
      expect(ctx.path[1]['y'], closeTo(20, 1e-9));
      expect(ctx.path.last['x'], closeTo(0, 1e-9));
      expect(ctx.path.last['y'], closeTo(-20, 1e-9));
      expect(() => ctx.ellipse(0, 0, -1, 1, 0, 0, 1), throwsRangeError);
    });

    test('arcTo builds the tangent arc', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..moveTo(0, 0)
        ..arcTo(10, 0, 10, 10, 5);
      final Map<String, dynamic> line = ctx.path[2];
      expect(line['type'], 'lt');
      expect(line['x'], closeTo(5, 1e-9));
      expect(line['y'], closeTo(0, 1e-9));
      expect(ctx.path.last['type'], 'bct');
      expect(ctx.path.last['x'], closeTo(10, 1e-9));
      expect(ctx.path.last['y'], closeTo(5, 1e-9));
    });

    test('arcTo with collinear points degrades to lineTo', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..moveTo(0, 0)
        ..arcTo(10, 0, 20, 0, 5);
      expect(ctx.path.last['type'], 'lt');
      expect(ctx.path.last['x'], 10);
    });

    test('quadratic curves are converted to cubic with the 2/3 rule', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..beginPath()
        ..moveTo(0, 0)
        ..quadraticCurveTo(30, 30, 60, 0)
        ..stroke();
      expect(fake.raw.join('\n'), contains('20 180 40 180 60 200 c'));
    });

    test('closePath emits h and a new subpath starts at the start point', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..beginPath()
        ..moveTo(0, 0)
        ..lineTo(10, 0)
        ..lineTo(10, 10)
        ..closePath()
        ..lineTo(0, 10)
        ..stroke();
      expect(fake.raw.join('\n'), contains('h\n0 200 m\n0 190 l'));
    });

    test('lineTo without a current point acts as moveTo', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..lineTo(3, 4);
      expect(ctx.path.last['type'], 'mt');
    });

    test('isPointInPath supports nonzero and evenodd', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..beginPath()
        ..rect(0, 0, 100, 100)
        ..rect(25, 25, 50, 50);
      expect(ctx.isPointInPath(10, 10), isTrue);
      expect(ctx.isPointInPath(50, 50), isTrue);
      expect(ctx.isPointInPath(50, 50, 'evenodd'), isFalse);
      expect(ctx.isPointInPath(150, 50), isFalse);
      ctx
        ..beginPath()
        ..arc(0, 0, 10, 0, 2 * pi);
      expect(ctx.isPointInPath(5, 5), isTrue);
      expect(ctx.isPointInPath(9, 9), isFalse);
    });

    test('isPointInStroke uses the line width', () {
      final Context2D ctx = Context2D(_FakePdf())
        ..lineWidth = 4
        ..beginPath()
        ..moveTo(0, 0)
        ..lineTo(100, 0);
      expect(ctx.isPointInStroke(50, 1.5), isTrue);
      expect(ctx.isPointInStroke(50, 3), isFalse);
    });

    test('invalid arguments throw like the JS plugin', () {
      final Context2D ctx = Context2D(_FakePdf());
      expect(() => ctx.moveTo(double.nan, 0), throwsArgumentError);
      expect(() => ctx.bezierCurveTo(0, 0, 0, 0, double.infinity, 0),
          throwsArgumentError);
      expect(() => ctx.arc(0, 0, -5, 0, 1), throwsRangeError);
      expect(() => ctx.fillRect(double.nan, 0, 1, 1), throwsArgumentError);
      expect(() => ctx.toDataURL(), throwsUnsupportedError);
    });
  });

  group('images', () {
    test('drawImage with 3 arguments uses the natural image size', () {
      final JsPdf pdf = _doc();
      pdf.context2d.drawImage(_tilePng, 10, 20);
      expect(_page(pdf, 1), matches(RegExp(r'8\.? 0 0 8\.? 10\.? 172\.? cm')));
      expect(_page(pdf, 1), contains('/I0 Do'));
    });

    test('drawImage under rotation is placed with a cm matrix', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..translate(100, 100)
        ..rotate(pi / 2)
        ..drawImage(_tilePng, 0, 0, 16, 8);
      final String content = _page(pdf, 1);
      expect(content, contains('0 -1 1 0 100 100 cm'));
      expect(content, matches(RegExp(r'16\.? 0 0 8\.? 0\.? -8\.? cm')));
      expect(content, contains('/I0 Do'));
    });

    test('drawImage honours globalAlpha and clipping', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..globalAlpha = 0.5
        ..beginPath()
        ..rect(0, 0, 50, 50)
        ..clip()
        ..drawImage(_tilePng, 10, 10, 20, 20);
      final String content = _page(pdf, 1);
      expect(content, contains('W n'));
      expect(content, contains('/GS1 gs'));
    });

    test('drawImage paints a rectangular shadow before the image', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowOffsetX = 3
        ..shadowOffsetY = 3
        ..drawImage(_tilePng, 10, 10, 20, 20);
      final String content = _page(pdf, 1);
      expect(content.indexOf('13 187 m'), greaterThanOrEqualTo(0));
      expect(content.indexOf('13 187 m'), lessThan(content.indexOf('/I0 Do')));
    });

    test("'text' auto paging crops text to the page width", () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..autoPaging = 'text'
        ..font = '20px helvetica'
        ..fillText('alpha beta gamma delta epsilon', 120, 50);
      final String content = _page(pdf, 1);
      expect(content, contains('(alpha) Tj'));
      expect(content, isNot(contains('epsilon')));
    });

    test('drawImage with autoPaging lands on the right page', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..autoPaging = true
        ..drawImage(_tilePng, 10, 210, 20, 20);
      expect(pdf.getNumberOfPages(), 2);
      expect(_page(pdf, 1), isNot(contains('Do')));
      expect(
          _page(pdf, 2), matches(RegExp(r'20\.? 0 0 20\.? 10\.? 170\.? cm')));
    });
  });

  group('canvas wrapper', () {
    test('getContext applies extended attributes', () {
      final JsPdf pdf = _doc();
      final CanvasGradient gradient = pdf.context2d
          .createLinearGradient(0, 0, 1, 0)
        ..addColorStop(0, '#123456');
      final Context2D? ctx = pdf.canvas.getContext('2d', <String, dynamic>{
        'fillStyle': gradient,
        'globalCompositeOperation': 'screen',
        'shadowOffsetX': 2,
        'autoPaging': 'text',
        'margin': 5,
      });
      expect(ctx!.fillPaint, same(gradient));
      expect(ctx.globalCompositeOperation, 'screen');
      expect(ctx.shadowOffsetX, 2);
      expect(ctx.autoPaging, 'text');
      expect(ctx.margin, <double>[5, 5, 5, 5]);
    });
  });
  group('blurred shadows', () {
    test('fillRect shadow is a Flate image with soft mask under the shape', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = 'rgba(0, 0, 0, 0.5)'
        ..shadowBlur = 10
        ..shadowOffsetX = 5
        ..shadowOffsetY = 5
        ..fillStyle = '#ff0000'
        ..fillRect(20, 20, 50, 40);
      final String content = _page(pdf, 1);
      final int shadow = content.indexOf('/C2dSh1 Do');
      expect(shadow, greaterThanOrEqualTo(0));
      expect(content.indexOf('1 0 0 rg'), greaterThan(shadow));
      // No sharp vector copy of the shape.
      expect(content, isNot(contains('0 0 0 rg')));

      final String output = pdf.output() as String;
      final _ShadowImage image = _shadowImage(pdf, output);
      // Energy: area × alpha (pixels at 2 px/pt).
      expect(
          image.energy, closeTo(50 * 40 * 0.5 * 4, 50 * 40 * 0.5 * 4 * 0.02));
      expect(image.maxAlpha, lessThanOrEqualTo(128));
      // Centre of mass at the rect centre + offsets (page y is flipped).
      expect(image.centerX, closeTo(20 + 25 + 5, 0.3));
      expect(image.centerY, closeTo(20 + 20 + 5, 0.3));
      // Soft edges: the blur spreads beyond the rect by ~3σ.
      expect(image.left, lessThan(25 - 10));
      expect(image.left, greaterThan(25 - 20));
    });

    test('shadowResolution controls the raster size', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowResolution = 1
        ..shadowColor = '#000000'
        ..shadowBlur = 4
        ..fillRect(50, 50, 20, 20);
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      expect(image.energy, closeTo(400, 8));
      expect(image.width, lessThan(40));
    });

    test('offsets ignore the transform; the shape follows it', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 6
        ..shadowOffsetX = 10
        ..shadowOffsetY = -4
        ..scale(2, 2)
        ..fillRect(10, 20, 20, 10);
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      expect(image.centerX, closeTo(2 * 20 + 10, 0.3));
      expect(image.centerY, closeTo(2 * 25 - 4, 0.3));
      expect(image.energy, closeTo(40 * 20 * 4, 40 * 20 * 4 * 0.02));
    });

    test('stroke shadow follows the stroke outline', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 4
        ..lineWidth = 4
        ..strokeRect(40, 40, 60, 60);
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      // Outer 64² minus inner 56².
      const double area = 64.0 * 64 - 56 * 56;
      expect(image.energy, closeTo(area * 4, area * 4 * 0.03));
      // The centre of the square is (almost) free of shadow.
      expect(image.alphaAt(70, 70), lessThan(10));
    });

    test('non-uniform transforms stroke in user space', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 2
        ..scale(1, 3)
        ..lineWidth = 2
        ..beginPath()
        ..moveTo(20, 20)
        ..lineTo(120, 20)
        ..stroke();
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      // 100 long × 2 wide, scaled ×3 vertically.
      expect(image.energy, closeTo(600 * 4, 600 * 4 * 0.03));
    });

    test('evenodd hole stays light', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 2
        ..beginPath()
        ..rect(20, 20, 100, 100)
        ..rect(50, 50, 40, 40)
        ..fill('evenodd');
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      expect(image.alphaAt(70, 70), lessThan(5));
      expect(image.alphaAt(30, 30), greaterThan(250));
    });

    test('identical shadows share one image; clip wraps the shadow', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 4
        ..fillRect(20, 20, 30, 30)
        ..fillRect(20, 20, 30, 30)
        ..beginPath()
        ..rect(0, 0, 100, 100)
        ..clip()
        ..fillRect(120, 120, 40, 30);
      final String content = _page(pdf, 1);
      expect('/C2dSh1 Do'.allMatches(content).length, 2);
      expect(content, matches(RegExp(r'l\nW n\n[-\d. ]+ cm\n/C2dSh2 Do\nQ')));
    });

    test('fully transparent shadow color draws nothing', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = 'rgba(0, 0, 0, 0)'
        ..shadowBlur = 4
        ..fillRect(20, 20, 30, 30);
      expect(_page(pdf, 1), isNot(contains(' Do')));
    });

    test('drawImage shadow blurs the image rectangle', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..shadowColor = '#000000'
        ..shadowBlur = 6
        ..shadowOffsetX = 3
        ..drawImage(_tilePng, 10, 10, 20, 20);
      final String content = _page(pdf, 1);
      expect(content.indexOf('/C2dSh1 Do'), greaterThanOrEqualTo(0));
      expect(
          content.indexOf('/C2dSh1 Do'), lessThan(content.indexOf('/I0 Do')));
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      expect(image.centerX, closeTo(23, 0.3));
      expect(image.energy, closeTo(400 * 4, 400 * 4 * 0.02));
    });

    test('standard font text: box blur for large blurs, sharp for small', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..font = '20px helvetica'
        ..shadowColor = '#000000'
        ..shadowBlur = 8
        ..fillText('Hello', 20, 50);
      String content = _page(pdf, 1);
      expect(content, contains('/C2dSh1 Do'));
      expect('(Hello) Tj'.allMatches(content).length, 1);

      final JsPdf small = _doc();
      small.context2d
        ..font = '20px helvetica'
        ..shadowColor = '#000000'
        ..shadowBlur = 2
        ..shadowOffsetX = 2
        ..fillText('Hello', 20, 50);
      content = _page(small, 1);
      expect(content, isNot(contains(' Do')));
      expect('(Hello) Tj'.allMatches(content).length, 2);
    });

    test('TrueType text shadow uses the glyph outlines', () {
      final JsPdf pdf = _doc(300, 200)
        ..addFileToVFS('tiny.ttf', String.fromCharCodes(_tinyTtf()))
        ..addFont('tiny.ttf', 'tiny');
      pdf.context2d
        ..font = '100px tiny'
        ..shadowColor = '#000000'
        ..shadowBlur = 2
        ..fillText('II', 20, 150);
      final _ShadowImage image = _shadowImage(pdf, pdf.output() as String);
      // Each 'I' is a 300 × 700 unit bar (upem 1000) with a 500 advance.
      expect(image.energy, closeTo(2 * 30 * 70 * 4, 2 * 30 * 70 * 4 * 0.02));
      // Bars at x = 30..60 and 80..110 (side bearing 10, advance 50),
      // y = 80..150 (baseline 150).
      expect(image.alphaAt(45, 100), greaterThan(250));
      expect(image.alphaAt(95, 100), greaterThan(250));
      expect(image.alphaAt(70, 100), lessThan(5));
      expect(image.alphaAt(45, 75), lessThan(5));
      expect(image.left, closeTo(30 - 3, 1.5));
    });

    test('fakes without addImageFromRGBA keep the sharp shadow', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..shadowColor = '#808080'
        ..shadowBlur = 6
        ..shadowOffsetX = 5
        ..shadowOffsetY = 5
        ..fillStyle = '#ff0000'
        ..fillRect(0, 0, 10, 10);
      expect(fake.raw.join('\n'), contains('0.502 0.502 0.502 rg\n5 195 m'));
    });

    test('fakes with addImageFromRGBA receive the blurred RGBA image', () {
      final _RgbaFakePdf fake = _RgbaFakePdf();
      Context2D(fake)
        ..shadowColor = 'rgba(255, 0, 0, 1)'
        ..globalAlpha = 0.5
        ..shadowBlur = 8
        ..shadowOffsetX = 10
        ..fillStyle = 'rgba(0, 0, 255, 0.5)'
        ..fillRect(20, 20, 40, 30);
      expect(fake.images, hasLength(1));
      final _RgbaCall call = fake.images.single;
      final Uint8List rgba = call.data.data;
      double energy = 0;
      double moment = 0;
      int partial = 0;
      for (int i = 0; i < rgba.length; i += 4) {
        expect(rgba[i], 255);
        expect(rgba[i + 1], 0);
        final int a = rgba[i + 3];
        energy += a / 255;
        moment += a / 255 * ((i ~/ 4) % call.data.width + 0.5);
        if (a > 0 && a < 60) partial++;
      }
      final double scale = call.data.width / call.width;
      // Shadow alpha = color alpha × globalAlpha × fill alpha = 0.25.
      expect(energy / (scale * scale), closeTo(40 * 30 * 0.25, 6));
      expect(call.x + moment / energy / scale, closeTo(20 + 20 + 10, 0.3));
      expect(partial, greaterThan(0));
      // The shape itself is still drawn as vector.
      expect(fake.raw.join('\n'), contains('0 0 1 rg'));
    });
  });
}

class _FakePdf {
  final List<String> raw = <String>[];
  final List<_TextCall> textCalls = <_TextCall>[];

  double getPageHeight() => 200;

  _FakePdf addRawContent(String content) {
    raw.add(content);
    return this;
  }

  _FakePdf setTextColor(dynamic r, [dynamic g, dynamic b]) => this;

  _FakePdf setFontSize(double size) => this;

  _FakePdf setFont(String fontName, {String fontStyle = 'normal'}) => this;

  Map<String, double> measureTextMetrics(
    String text,
    String fontName,
    String fontStyle,
    double fontSize,
  ) {
    return <String, double>{
      'width': text.length * fontSize / 3,
      'actualBoundingBoxAscent': fontSize * 0.75,
      'actualBoundingBoxDescent': fontSize * 0.25,
      'fontBoundingBoxAscent': fontSize * 0.75,
      'fontBoundingBoxDescent': fontSize * 0.25,
    };
  }

  _FakePdf text(
    String text,
    double x,
    double y, {
    double? maxWidth,
    String? align,
    double? angle,
    double? lineHeightFactor,
  }) {
    textCalls.add(_TextCall(text, x, y, align));
    return this;
  }
}

class _TextCall {
  final String text;
  final double x;
  final double y;
  final String? align;

  const _TextCall(this.text, this.x, this.y, this.align);
}

class _RgbaCall {
  final RgbaImageData data;
  final double x;
  final double y;
  final double width;
  final double height;

  const _RgbaCall(this.data, this.x, this.y, this.width, this.height);
}

class _RgbaFakePdf extends _FakePdf {
  final List<_RgbaCall> images = <_RgbaCall>[];

  _RgbaFakePdf addImageFromRGBA(
      RgbaImageData data, double x, double y, double width, double height,
      [String? alias]) {
    images.add(_RgbaCall(data, x, y, width, height));
    return this;
  }
}

/// Decoded soft mask of a shadow image plus its placement (page units,
/// y down).
class _ShadowImage {
  final Uint8List alpha;
  final int width;
  final int height;
  final double left;
  final double top;
  final double unitWidth;
  final double unitHeight;

  _ShadowImage(this.alpha, this.width, this.height, this.left, this.top,
      this.unitWidth, this.unitHeight);

  double get pixelsPerUnit => width / unitWidth;

  /// Sum of alpha in pixels (255 = 1).
  double get energy => alpha.fold<int>(0, (int a, int b) => a + b) / 255;

  int get maxAlpha => alpha.fold<int>(0, max);

  double _moment(bool horizontal) {
    double sum = 0;
    double weighted = 0;
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final int a = alpha[y * width + x];
        sum += a;
        weighted += a * ((horizontal ? x : y) + 0.5);
      }
    }
    return weighted / sum / pixelsPerUnit;
  }

  double get centerX => left + _moment(true);
  double get centerY => top + _moment(false);

  /// Alpha at page position (x, y).
  int alphaAt(double x, double y) {
    final int px = ((x - left) * pixelsPerUnit).floor();
    final int py = ((y - top) * pixelsPerUnit).floor();
    if (px < 0 || py < 0 || px >= width || py >= height) return 0;
    return alpha[py * width + px];
  }
}

/// Reads the [index]th shadow image XObject (`/C2dSh<n>`) of [pdf].
_ShadowImage _shadowImage(JsPdf pdf, String output, [int index = 1]) {
  final RegExpMatch? place = RegExp(
          '([-\\d.]+) 0 0 ([-\\d.]+) ([-\\d.]+) ([-\\d.]+) cm\\n/C2dSh$index Do')
      .firstMatch(_page(pdf, 1));
  expect(place, isNotNull, reason: 'shadow image not drawn');
  final int id = _resourceId(output, 'XObject', 'C2dSh$index');
  final String body = _object(output, id);
  final int maskId =
      int.parse(RegExp(r'/SMask (\d+) 0 R').firstMatch(body)!.group(1)!);
  final String mask = _object(output, maskId);
  expect(mask, contains('/FlateDecode'));
  expect(mask, contains('/DeviceGray'));
  final int width =
      int.parse(RegExp(r'/Width (\d+)').firstMatch(mask)!.group(1)!);
  final int height =
      int.parse(RegExp(r'/Height (\d+)').firstMatch(mask)!.group(1)!);
  final String stream = mask.substring(
      mask.indexOf('stream\n') + 7, mask.lastIndexOf('\nendstream'));
  final Uint8List alpha = const ZLibCodec()
      .decode(stream.codeUnits.map((int c) => c & 0xff).toList());
  expect(alpha.length, width * height);
  final double k = pdf.scaleFactor;
  final double w = double.parse(place!.group(1)!) / k;
  final double h = double.parse(place.group(2)!) / k;
  final double x = double.parse(place.group(3)!) / k;
  final double y = double.parse(place.group(4)!) / k;
  final double top = pdf.getPageHeight() - y - h;
  return _ShadowImage(alpha, width, height, x, top, w, h);
}

/// Minimal TrueType font: glyph 1 ('I') is a 300 × 700 bar at x = 100,
/// advance 500, upem 1000.
Uint8List _tinyTtf() {
  List<int> u16(int v) => <int>[(v >> 8) & 0xff, v & 0xff];
  List<int> u32(int v) => <int>[...u16((v >> 16) & 0xffff), ...u16(v & 0xffff)];
  final List<int> glyph = <int>[
    ...u16(1), ...u16(100), ...u16(0), ...u16(400), ...u16(700), // header
    ...u16(3), ...u16(0), // endPts, no instructions
    1, 1, 1, 1, // on-curve, 16-bit deltas
    ...u16(100), ...u16(300), ...u16(0), ...u16(0x10000 - 300), // x
    ...u16(0), ...u16(0), ...u16(700), ...u16(0), // y
  ];
  if (glyph.length.isOdd) glyph.add(0);
  final Map<String, List<int>> tables = <String, List<int>>{
    'cmap': <int>[
      ...u16(0), ...u16(1), ...u16(3), ...u16(1), ...u32(12), //
      ...u16(4), ...u16(32), ...u16(0), ...u16(4), ...u16(4), ...u16(1),
      ...u16(0), // format 4 header (2 segments)
      ...u16(0x49), ...u16(0xffff), ...u16(0), // endCode + pad
      ...u16(0x49), ...u16(0xffff), // startCode
      ...u16((1 - 0x49) & 0xffff), ...u16(1), // idDelta
      ...u16(0), ...u16(0), // idRangeOffset
    ],
    'glyf': glyph,
    'head': <int>[
      ...u32(0x00010000), ...u32(0x00010000), ...u32(0), ...u32(0x5F0F3CF5),
      ...u16(0), ...u16(1000), ...List<int>.filled(16, 0), //
      ...u16(0), ...u16(0), ...u16(500), ...u16(800), // bbox
      ...u16(0), ...u16(8), ...u16(2), ...u16(0), ...u16(0),
    ],
    'hhea': <int>[
      ...u32(0x00010000),
      ...u16(800),
      ...u16(0x10000 - 200),
      ...u16(0),
      ...u16(500),
      ...List<int>.filled(12, 0),
      ...List<int>.filled(8, 0),
      ...u16(0),
      ...u16(2),
    ],
    'hmtx': <int>[...u16(500), ...u16(0), ...u16(500), ...u16(100)],
    'loca': <int>[...u16(0), ...u16(0), ...u16(glyph.length ~/ 2)],
    'maxp': <int>[...u32(0x00005000), ...u16(2)],
    'name': <int>[...u16(0), ...u16(0), ...u16(6)],
    'post': <int>[
      ...u32(0x00030000),
      ...u32(0),
      ...u16(0),
      ...u16(0),
      ...u32(0),
      ...List<int>.filled(16, 0),
    ],
  };
  final List<String> tags = tables.keys.toList()..sort();
  final List<int> out = <int>[
    ...u32(0x00010000),
    ...u16(tags.length),
    ...u16(0),
    ...u16(0),
    ...u16(0),
  ];
  int offset = 12 + 16 * tags.length;
  final List<int> data = <int>[];
  for (final String tag in tags) {
    final List<int> table = tables[tag]!;
    out
      ..addAll(tag.codeUnits)
      ..addAll(u32(0))
      ..addAll(u32(offset + data.length))
      ..addAll(u32(table.length));
    data.addAll(table);
    while (data.length % 4 != 0) {
      data.add(0);
    }
  }
  return Uint8List.fromList(<int>[...out, ...data]);
}
