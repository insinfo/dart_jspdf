// Browser-only cases of jsPDF test/specs/addimage.spec.js (the VM-runnable
// ones live in test/upstream/addimage_test.dart).
@TestOn('browser')
library;

import 'dart:html';
import 'dart:math';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// A 100x100 canvas filled with random pixels (as in the upstream spec).
CanvasElement _randomCanvas() {
  final CanvasElement canvas = CanvasElement(width: 100, height: 100);
  final CanvasRenderingContext2D ctx = canvas.context2D;
  final ImageData image = ctx.getImageData(0, 0, canvas.width!, canvas.height!);
  final Random random = Random();
  for (int i = 0; i < image.data.length; i++) {
    image.data[i] = (random.nextDouble() * 255).floor();
  }
  ctx.putImageData(image, 0, 0);
  return canvas;
}

void main() {
  group('Module: addimage', () {
    test('addImage: canvas in addImage', () {
      final JsPdf doc = JsPdf();
      final CanvasElement canvas = _randomCanvas();

      expect(() => doc.addImage(canvas, 10, 10), returnsNormally);
    });

    test('addImage: empty canvas in addImage should throw', () {
      final JsPdf doc = JsPdf();
      final CanvasElement canvas = CanvasElement(width: 0, height: 100);

      expect(
          () => doc.addImage(canvas, 10, 10),
          throwsA(predicate<Object>(
              (Object e) => e.toString().contains(
                  'Given canvas must have data. Canvas width: 0, height: 100'),
              'error "Given canvas must have data. Canvas width: 0, '
              'height: 100"')));
    });

    test('addImage: HTMLImageElement in addImage', () {
      final JsPdf doc = JsPdf();
      final CanvasElement canvas = _randomCanvas();

      final ImageElement imageElement = ImageElement()
        ..setAttribute('src', canvas.toDataUrl());

      expect(() => doc.addImage(imageElement, 10, 10), returnsNormally);
    });
  });
}
