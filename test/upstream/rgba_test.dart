@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: RGBASupport', () {
    test('black pixel', () {
      final Uint8ClampedList blackpixel =
          Uint8ClampedList.fromList(<int>[0, 0, 0, 255]);
      final Map<String, Object> blackpixelData = <String, Object>{
        'data': blackpixel,
        'width': 1,
        'height': 1,
      };

      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(blackpixelData, 'RGBA', 15, 40, 1, 1);

      comparePdf(doc.output() as String, 'blackpixel_rgba.pdf', 'addimage');
    });

    test('without format', () {
      // Upstream passes "RGBA" here too; the Dart equivalent of the
      // `{data, width, height}` object is RgbaImageData.
      final RgbaImageData blackpixelData = RgbaImageData(
          data: Uint8List.fromList(<int>[0, 0, 0, 255]), width: 1, height: 1);

      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(blackpixelData, 'RGBA', 15, 40, 1, 1);

      comparePdf(doc.output() as String, 'blackpixel_rgba.pdf', 'addimage');
    });

    // Upstream runs the next two tests in Chrome only, on the ImageData of
    // a canvas. The canvas is replaced by the equivalent ImageData built
    // here: fillRect of opaque colors gives exact pixels, and the
    // semi-transparent rect is composited source-over onto white.
    test('from canvas', () {
      // ctx.fillStyle = "#FF6600"; ctx.fillRect(0, 0, 150, 75);
      final Map<String, Object> dataFromCanvas =
          _imageData(150, 75, (int x, int y) => <int>[0xff, 0x66, 0x00, 255]);
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(dataFromCanvas, 'RGBA', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String, 'rgba.pdf', 'addimage');
    });

    test('with alpha', () {
      // ctx.fillStyle = "#FFFFFF"; ctx.fillRect(0, 0, 150, 60);
      // ctx.fillStyle = "#AA00FF77"; ctx.fillRect(10, 10, 130, 40);
      const double a = 0x77 / 255;
      int over(int src, int dst) => (src * a + dst * (1 - a)).round();
      final Map<String, Object> dataFromCanvas = _imageData(
          150,
          60,
          (int x, int y) => x >= 10 && x < 140 && y >= 10 && y < 50
              ? <int>[over(0xaa, 255), over(0x00, 255), over(0xff, 255), 255]
              : <int>[255, 255, 255, 255]);

      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'px', format: 'a4', floatPrecision: 2));
      doc.addImage(dataFromCanvas, 10, 10, 150, 60);

      comparePdf(doc.output() as String, 'rgba_alpha.pdf', 'addimage');
    });
  });
}

/// A canvas `ImageData` (`{data: Uint8ClampedArray, width, height}`).
Map<String, Object> _imageData(
    int width, int height, List<int> Function(int x, int y) pixel) {
  final Uint8ClampedList data = Uint8ClampedList(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      data.setAll((y * width + x) * 4, pixel(x, y));
    }
  }
  return <String, Object>{'data': data, 'width': width, 'height': height};
}
