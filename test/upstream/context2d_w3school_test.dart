// Port of jsPDF test/specs/context2d.w3school.spec.js.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

JsPdf _ptA4([int? floatPrecision]) => JsPdf(JsPdfOptions(
      unit: 'pt',
      floatPrecision: floatPrecision ?? 16,
    ));

void main() {
  group('Module: Context2D W3School', () {
    test('context2d: w3s fillStyle', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.fillStyle = '#FF0000';
      ctx.fillRect(20, 20, 150, 100);

      comparePdf(doc.output() as String, 'w3s_fillStyle.pdf', 'context2d');
    });

    test('context2d: w3s strokeStyle', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.strokeStyle = '#FF0000';
      ctx.strokeRect(20, 20, 150, 100);

      comparePdf(doc.output() as String, 'w3s_strokeStyle.pdf', 'context2d');
    });

    test('context2d: w3s closePath v1', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.moveTo(20, 20);
      ctx.lineTo(20, 100);
      ctx.lineTo(70, 100);
      ctx.closePath();
      ctx.stroke();
      comparePdf(doc.output() as String, 'w3s_closePath_v1.pdf', 'context2d');
    });

    test('context2d: w3s closePath v2', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.moveTo(20, 20);
      ctx.lineTo(20, 100);
      ctx.lineTo(70, 100);
      ctx.closePath();
      ctx.stroke();
      ctx.fillStyle = 'red';
      ctx.fill();
      comparePdf(doc.output() as String, 'w3s_closePath_v2.pdf', 'context2d');
    });

    test('context2d: w3s lineCap round', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineCap = 'round';
      ctx.moveTo(20, 20);
      ctx.lineTo(200, 20);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineCap_round.pdf', 'context2d');
    });

    test('context2d: w3s lineCap butt', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineCap = 'butt';
      ctx.moveTo(20, 20);
      ctx.lineTo(200, 20);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineCap_butt.pdf', 'context2d');
    });

    test('context2d: w3s lineCap square', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineCap = 'square';
      ctx.moveTo(20, 20);
      ctx.lineTo(200, 20);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineCap_square.pdf', 'context2d');
    });

    test('context2d: w3s lineJoin round', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineJoin = 'round';
      ctx.moveTo(20, 20);
      ctx.lineTo(100, 50);
      ctx.lineTo(20, 100);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineJoin_round.pdf', 'context2d');
    });

    test('context2d: w3s lineJoin bevel', () {
      final JsPdf doc = _ptA4();
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineJoin = 'bevel';
      ctx.moveTo(20, 20);
      ctx.lineTo(100, 50);
      ctx.lineTo(20, 100);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineJoin_bevel.pdf', 'context2d');
    });

    test('context2d: w3s lineJoin miter', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineJoin = 'miter';
      ctx.moveTo(20, 20);
      ctx.lineTo(100, 50);
      ctx.lineTo(20, 100);
      ctx.stroke();

      comparePdf(doc.output() as String, 'w3s_lineJoin_miter.pdf', 'context2d');
    });

    test('context2d: w3s lineTo', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.canvas.getContext('2d')!;
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.lineTo(300, 150);
      ctx.stroke();
      comparePdf(doc.output() as String, 'w3s_lineTo.pdf', 'context2d');
    });

    test('context2d: w3s arc', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.canvas.getContext('2d')!;
      ctx.beginPath();
      ctx.arc(100, 75, 50, 0, 2 * math.pi);
      ctx.stroke();
      comparePdf(doc.output() as String, 'w3s_arc.pdf', 'context2d');
    });

    test('context2d: w3s bezierCurveTo', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.canvas.getContext('2d')!;
      ctx.beginPath();
      ctx.moveTo(20, 20);
      ctx.bezierCurveTo(20, 100, 200, 100, 200, 20);
      ctx.stroke();
      comparePdf(doc.output() as String, 'w3s_bezierCurveTo.pdf', 'context2d');
    });

    test('context2d: w3s quadraticCurveTo', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;
      ctx.beginPath();
      ctx.moveTo(20, 20);
      ctx.quadraticCurveTo(20, 100, 200, 20);
      ctx.stroke();
      comparePdf(
          doc.output() as String, 'w3s_quadraticCurveTo.pdf', 'context2d');
    });

    test('context2d: w3s clip', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;
      ctx.rect(50, 20, 200, 120);
      ctx.stroke();
      ctx.clip();
      // Draw red rectangle after clip()
      ctx.fillStyle = 'red';
      ctx.fillRect(0, 0, 150, 100);
      comparePdf(doc.output() as String, 'w3s_clip.pdf', 'context2d');
    });

    test('context2d: w3s scale', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.strokeRect(5, 5, 25, 15);
      ctx.scale(2, 2);
      ctx.strokeRect(5, 5, 25, 15);
      ctx.scale(2, 2);
      ctx.strokeRect(5, 5, 25, 15);
      ctx.scale(2, 2);
      ctx.strokeRect(5, 5, 25, 15);
      ctx.scale(2, 2);
      ctx.strokeRect(5, 5, 25, 15);
      comparePdf(doc.output() as String, 'w3s_scale.pdf', 'context2d');
    });

    test('context2d: w3s rotate', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.rotate((20 * math.pi) / 180);
      ctx.fillRect(50, 20, 100, 50);
      comparePdf(doc.output() as String, 'w3s_rotate.pdf', 'context2d');
    });

    test('context2d: w3s translate', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.fillRect(10, 10, 100, 50);
      ctx.translate(70, 70);
      ctx.fillRect(10, 10, 100, 50);
      comparePdf(doc.output() as String, 'w3s_translate.pdf', 'context2d');
    });

    test('context2d: w3s transform', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.fillStyle = 'yellow';
      ctx.fillRect(0, 0, 250, 100);

      ctx.transform(1, 0.5, -0.5, 1, 30, 10);
      ctx.fillStyle = 'red';
      ctx.fillRect(0, 0, 250, 100);

      ctx.transform(1, 0.5, -0.5, 1, 30, 10);
      ctx.fillStyle = 'blue';
      ctx.fillRect(0, 0, 250, 100);
      comparePdf(doc.output() as String, 'w3s_transform.pdf', 'context2d');
    });

    test('context2d: w3s setTransform', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.fillStyle = 'yellow';
      ctx.fillRect(0, 0, 250, 100);

      ctx.setTransform(1, 0.5, -0.5, 1, 30, 10);
      ctx.fillStyle = 'red';
      ctx.fillRect(0, 0, 250, 100);

      ctx.setTransform(1, 0.5, -0.5, 1, 30, 10);
      ctx.fillStyle = 'blue';
      ctx.fillRect(0, 0, 250, 100);
      comparePdf(doc.output() as String, 'w3s_setTransform.pdf', 'context2d');
    });

    test('context2d: w3s font', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      ctx.font = '30px Arial';
      ctx.fillText('Hello World', 10, 50);
      comparePdf(doc.output() as String, 'w3s_font.pdf', 'context2d');
    });

    test('context2d: w3s textBaseline', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      // Draw a red line at y=100
      ctx.strokeStyle = 'red';
      ctx.moveTo(5, 100);
      ctx.lineTo(395, 100);
      ctx.stroke();

      ctx.font = '20px Arial';

      // Place each word at y=100 with different textBaseline values
      ctx.textBaseline = 'top';
      ctx.fillText('Top', 5, 100);
      ctx.textBaseline = 'bottom';
      ctx.fillText('Bottom', 50, 100);
      ctx.textBaseline = 'middle';
      ctx.fillText('Middle', 120, 100);
      ctx.textBaseline = 'alphabetic';
      ctx.fillText('Alphabetic', 190, 100);
      ctx.textBaseline = 'hanging';
      ctx.fillText('Hanging', 290, 100);
      comparePdf(doc.output() as String, 'w3s_textBaseline.pdf', 'context2d');
    });

    test('context2d: w3s textAlign', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;

      // Create a red line in position 150
      ctx.strokeStyle = 'red';
      ctx.moveTo(150, 20);
      ctx.lineTo(150, 170);
      ctx.stroke();

      ctx.font = '15px Arial';

      // Show the different textAlign values
      ctx.textAlign = 'start';
      ctx.fillText('textAlign=start', 150, 60);
      ctx.textAlign = 'end';
      ctx.fillText('textAlign=end', 150, 80);
      ctx.textAlign = 'left';
      ctx.fillText('textAlign=left', 150, 100);
      ctx.textAlign = 'center';
      ctx.fillText('textAlign=center', 150, 120);
      ctx.textAlign = 'right';
      ctx.fillText('textAlign=right', 150, 140);
      comparePdf(doc.output() as String, 'w3s_textAlign.pdf', 'context2d');
    });

    test('context2d: w3s fillText', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;
      ctx.font = '20px Georgia';
      ctx.fillText('Hello World!', 10, 50);
      comparePdf(doc.output() as String, 'w3s_fillText.pdf', 'context2d');
    });

    test('context2d: w3s strokeText', () {
      final JsPdf doc = _ptA4(2);
      final Context2D ctx = doc.context2d;
      ctx.font = '20px Georgia';
      ctx.strokeText('Hello World!', 10, 50);
      comparePdf(doc.output() as String, 'w3s_strokeText.pdf', 'context2d');
    });
  });
}
