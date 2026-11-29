// Port of jsPDF test/specs/context2d.likeARealOne.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Module: Context2D: HTML comparison tests', () {
    test('default values like a real 2d-context', () {
      final JsPdf doc = JsPdf();

      final Context2D ctx = doc.canvas.getContext('2d')!;

      expect(ctx.fillStyle, '#000000');
      // `filter` is not implemented (neither in jsPDF).
      expect(ctx.font, '10px sans-serif');
      expect(ctx.globalAlpha, 1);
      expect(ctx.globalCompositeOperation, 'source-over');
      expect(ctx.imageSmoothingEnabled, true);
      expect(ctx.imageSmoothingQuality, 'low');
      expect(ctx.lineCap, 'butt');
      expect(ctx.lineDashOffset, 0);
      expect(ctx.lineJoin, 'miter');
      expect(ctx.lineWidth, 1);
      expect(ctx.miterLimit, 10);
      expect(ctx.shadowBlur, 0);
      expect(ctx.shadowColor, 'rgba(0, 0, 0, 0)');
      expect(ctx.shadowOffsetX, 0);
      expect(ctx.shadowOffsetY, 0);
      expect(ctx.strokeStyle, '#000000');
      expect(ctx.textAlign, 'start');
      expect(ctx.textBaseline, 'alphabetic');
    },
        skip: 'Disabled upstream (xit): jsPDF defaults differ from a real '
            "2d context (globalCompositeOperation 'normal', textAlign "
            "'left', no filter).");
  });
}
