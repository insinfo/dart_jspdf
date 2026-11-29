// Port of jsPDF test/specs/context2d.complex.spec.js.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

/// `new jsPDF({orientation: "portrait", unit: "pt", floatPrecision: 3})`.
JsPdf _doc() => JsPdf(
    const JsPdfOptions(orientation: 'portrait', unit: 'pt', floatPrecision: 3));

/// Content stream of the first page.
String _pageContent(String pdf) {
  final int start = pdf.indexOf('stream\n') + 'stream\n'.length;
  return pdf.substring(start, pdf.indexOf('\nendstream', start));
}

void main() {
  group('Module: Context2D Complex Examples', () {
    test('context2d: smiley', () {
      final JsPdf doc = _doc();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.arc(75, 75, 50, 0, math.pi * 2, true); // Outer circle
      ctx.moveTo(110, 75);
      ctx.arc(75, 75, 35, 0, math.pi, false); // Mund
      ctx.moveTo(65, 65);
      ctx.arc(60, 65, 5, 0, math.pi * 2, true); // Linkes Auge
      ctx.moveTo(95, 65);
      ctx.arc(90, 65, 5, 0, math.pi * 2, true); // Rechtes Auge
      ctx.stroke();
      comparePdf(doc.output() as String, 'smiley.pdf', 'context2d');
    });

    //http://www.williammalone.com/articles/html5-canvas-example/
    void drawWarnSign(Context2D context) {
      const String primaryColor = '#ffc821';
      const String secondaryColor = 'black';
      const String tertiaryColor = 'black';
      const double lineWidth = 10;
      // Dimensions of the triangle
      const double width = 125;
      const double height = 100;
      const double padding = 20;

      // Create a triangluar path
      context.beginPath();
      context.moveTo(padding + width / 2, padding);
      context.lineTo(padding + width, height + padding);
      context.lineTo(padding, height + padding);
      context.closePath();

      // Create fill gradient
      CanvasGradient gradient = context.createLinearGradient(0, 0, 0, height);
      gradient.addColorStop(0, primaryColor);
      gradient.addColorStop(1, secondaryColor);

      // Add a shadow around the object
      context.shadowBlur = 10;
      context.shadowColor = 'black';

      // Stroke the outer outline
      context.lineWidth = lineWidth * 2;
      context.lineJoin = 'round';
      context.strokeStyle = gradient;
      context.stroke();

      // Turn off the shadow, or all future fills will have shadows
      context.shadowColor = 'transparent';

      // Fill the path
      context.fillStyle = gradient;
      context.fill();

      // Add a horizon reflection with a gradient to transparent
      gradient = context.createLinearGradient(0, padding, 0, padding + height);
      gradient.addColorStop(0, 'transparent');
      gradient.addColorStop(0.5, 'transparent');
      gradient.addColorStop(0.5, tertiaryColor);
      gradient.addColorStop(1, secondaryColor);

      context.fillStyle = gradient;
      context.fill();

      // Stroke the inner outline
      context.lineWidth = lineWidth;
      context.lineJoin = 'round';
      context.strokeStyle = '#333';
      context.stroke();

      // Draw the text exclamation point
      context.textAlign = 'center';
      context.textBaseline = 'middle';
      context.font = "bold 60px 'Times New Roman', Times, serif";
      context.fillStyle = '#333';
      context.fillText('!', padding + width / 2, padding + height / 1.5);
    }

    test('context2d: warnsign', () {
      final JsPdf doc = _doc();
      drawWarnSign(doc.context2d);

      // jsPDF has no gradients nor shadows: it paints a gradient with its
      // first color stop (the reflection gradient starts with
      // 'transparent', so jsPDF skips that fill) and ignores
      // shadowBlur/shadowColor, which is what warnsign.pdf contains. The
      // Dart Context2D renders real blurred shadows and real shading
      // patterns (intentional, documented extensions) as self-contained
      // `q ... Q` blocks. Everything else (operators written by the style
      // setters, the plain stroke, line joins, fonts, text placement) must
      // be byte-for-byte jsPDF's: compare the page contents without the
      // three jsPDF paints and without the Dart extension blocks.
      final String expected =
          _pageContent(resetFile(loadBinaryResource('reference/warnsign.pdf')));
      final String actual = _pageContent(doc.output() as String);

      final RegExp jsPaints = RegExp(
          r'20\. w\n(?:82\.5 821\.89 m\n145\. 721\.89 l\n20\. 721\.89 l\n'
          r'h\n[Sf]\n)?20\. w\n');
      expect(jsPaints.allMatches(expected), hasLength(3));
      final RegExp dartBlocks = RegExp(r'q\n[\s\S]*?\nQ\n');
      final List<String> blocks = dartBlocks
          .allMatches(actual)
          .map((RegExpMatch m) => m.group(0)!)
          .toList();
      expect(blocks, hasLength(4), reason: actual);
      expect(blocks[0], contains(' Do\n')); // blurred shadow image
      expect(blocks[1], contains('/Pattern CS')); // gradient stroke
      expect(blocks[2], contains('/Pattern cs')); // gradient fill
      expect(blocks[3], contains('/Pattern cs')); // reflection gradient

      expect(
          actual.replaceAll(dartBlocks, ''), expected.replaceAll(jsPaints, ''));
    });

    test('context2d: sierpinski', () {
      final JsPdf doc = _doc();
      final Context2D c = doc.context2d;

      const double width = 400;
      const double height = 300;
      const double centerX = width / 2;

      const double x1 = centerX;
      const double y1 = 0;
      const double x2 = width;
      const double y2 = height;
      const double x3 = 0;
      const double y3 = height;
      const int depth = 6;

      void drawTriangle(
          double x1, double y1, double x2, double y2, double x3, double y3) {
        c.beginPath();
        c.moveTo(x1, y1);
        c.lineTo(x2, y2);
        c.lineTo(x3, y3);
        c.closePath();
        c.fill();
      }

      void sierpinski(double x1, double y1, double x2, double y2, double x3,
          double y3, int depth) {
        if (depth == 0) {
          drawTriangle(x1, y1, x2, y2, x3, y3);
        } else {
          final double x12 = (x1 + x2) / 2;
          final double y12 = (y1 + y2) / 2;
          final double x13 = (x1 + x3) / 2;
          final double y13 = (y1 + y3) / 2;
          final double x23 = (x2 + x3) / 2;
          final double y23 = (y2 + y3) / 2;

          sierpinski(x1, y1, x12, y12, x13, y13, depth - 1);
          sierpinski(x12, y12, x2, y2, x23, y23, depth - 1);
          sierpinski(x13, y13, x23, y23, x3, y3, depth - 1);
        }
      }

      sierpinski(x1, y1, x2, y2, x3, y3, depth);
      comparePdf(doc.output() as String, 'sierpinski.pdf', 'context2d');
    });

    //https://developer.mozilla.org/en-US/docs/Web/API/Canvas_API/Tutorial/Compositing#A_clip_example
    test('context2d: stars', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      final math.Random random = math.Random();

      final Context2D ctx = doc.context2d;
      ctx.fillRect(0, 0, 150, 150);
      ctx.translate(75, 75);

      // Create a circular clipping path
      ctx.beginPath();
      ctx.arc(0, 0, 60, 0, math.pi * 2, true);
      ctx.clip();

      // draw background
      final CanvasGradient lingrad = ctx.createLinearGradient(0, -75, 0, 75);
      lingrad.addColorStop(0, '#232256');
      lingrad.addColorStop(1, '#143778');

      ctx.fillStyle = lingrad;
      ctx.fillRect(-75, -75, 150, 150);

      void drawStar(Context2D ctx, int r) {
        ctx.save();
        ctx.beginPath();
        ctx.moveTo(r.toDouble(), 0);
        for (int i = 0; i < 9; i++) {
          ctx.rotate(math.pi / 5);
          if (i % 2 == 0) {
            ctx.lineTo((r / 0.525731) * 0.200811, 0);
          } else {
            ctx.lineTo(r.toDouble(), 0);
          }
        }
        ctx.closePath();
        ctx.fill();
        ctx.restore();
      }

      // draw stars
      for (int j = 1; j < 50; j++) {
        ctx.save();
        ctx.fillStyle = '#fff';
        ctx.translate(75 - random.nextInt(150).toDouble(),
            75 - random.nextInt(150).toDouble());
        drawStar(ctx, random.nextInt(4) + 2);
        ctx.restore();
      }
      // No comparison upstream (random star positions).
    }, skip: 'Disabled upstream (xit); random output, no assertion.');
  });
}
