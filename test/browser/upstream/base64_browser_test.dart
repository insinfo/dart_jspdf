// Browser-only case of jsPDF test/specs/base64.spec.js (the VM-runnable ones
// live in test/upstream/base64_test.dart).
@TestOn('browser')
library;

import 'dart:html';
import 'dart:math';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Module: addimage bas64Validation', () {
    test('addImage: base64 validation in use with addImage-Call', () {
      final JsPdf doc = JsPdf();
      final CanvasElement canvas = CanvasElement(width: 100, height: 100);
      final CanvasRenderingContext2D ctx = canvas.context2D;
      final ImageData image =
          ctx.getImageData(0, 0, canvas.width!, canvas.height!);
      final Random random = Random();
      for (int i = 0; i < image.data.length; i++) {
        image.data[i] = (random.nextDouble() * 255).floor();
      }
      ctx.putImageData(image, 0, 0);

      expect(() => doc.addImage(canvas.toDataUrl(), 10, 10), returnsNormally);
    });
  });
}
