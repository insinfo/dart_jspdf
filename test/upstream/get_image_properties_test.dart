@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('Module: addimage getImageProperties', () {
    test('one blackpixel', () {
      final String blackpixel = fixture('blackpixel');
      final PdfImage result = JsPdf().getImageProperties(blackpixel);

      expect(result.width, 1);
      expect(result.height, 1);
      expect(result.fileType, 'JPEG');
      expect(result.colorSpace, 'DeviceRGB');
      expect(result.bitsPerComponent, 8);
    });

    test('jpg', () {
      final String jpg = fixture('jpg');
      final PdfImage result = JsPdf().getImageProperties(jpg);

      expect(result.width, 280);
      expect(result.height, 210);
      expect(result.fileType, 'JPEG');
      expect(result.colorSpace, 'DeviceRGB');
      expect(result.bitsPerComponent, 8);
    });

    test('colortype_1_grayscale_8_bit_png', () {
      // Upstream names this data colortype_1_grayscale_8_bit_png, but it is
      // the 16-bit image of png.spec.js (hence bitsPerComponent 16).
      final String colortype1Grayscale8BitPng =
          fixture('colortype_1_grayscale_16_bit_png');
      final PdfImage result =
          JsPdf().getImageProperties(colortype1Grayscale8BitPng);

      expect(result.width, 280);
      expect(result.height, 210);
      expect(result.fileType, 'PNG');
      expect(result.colorSpace, 'DeviceGray');
      expect(result.bitsPerComponent, 16);
    });
  });
}
