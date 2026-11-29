@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

// JS: jsPDF.API.__addimage__.getImageFileTypeByImageData and
// jsPDF.API.__addimage__.convertBase64ToBinaryString.
String _type(String binary, [String? fallback]) =>
    getImageFileTypeByImageData(binary, fallback);

const String _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAAAXN'
    'SR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAMSURBVBhX'
    'Y/j//z8ABf4C/qc1gYQAAAAASUVORK5CYII=';

const String _bmp = 'data:image/bmp;base64,Qk06AAAAAAAAADYAAAAoAAAAAQAAAAEA'
    'AAABABgAAAAAAAQAAADEDgAAxA4AAAAAAAAAAAAA////AA==';

void main() {
  group('Module: addimage filetypeRecognition', () {
    test('webp dataUrl', () {
      final String webp = fixture('webp');

      expect(_type(convertBase64ToBinaryString(webp)), 'WEBP');
    });

    test('jpeg dataUrl', () {
      final String jpgImage = fixture('blackpixel');
      expect(_type(convertBase64ToBinaryString(jpgImage)), 'JPEG');
    });

    test('jpeg base64', () {
      final String jpgImage = base64Payload(fixture('blackpixel'));
      expect(_type(convertBase64ToBinaryString(jpgImage)), 'JPEG');
    });

    test('png dataUrl', () {
      const String pngImage = _png;
      expect(_type(convertBase64ToBinaryString(pngImage)), 'PNG');
    });

    test('png base64', () {
      final String pngImage = base64Payload(_png);
      expect(_type(convertBase64ToBinaryString(pngImage)), 'PNG');
    });

    test('gif89a dataUrl', () {
      final String gifImage = fixture('gif_1x1');
      expect(_type(convertBase64ToBinaryString(gifImage)), 'GIF89a');
    });

    test('gif89a base64', () {
      final String gifImage = base64Payload(fixture('gif_1x1'));
      expect(_type(convertBase64ToBinaryString(gifImage)), 'GIF89a');
    });

    test('bmp dataUrl', () {
      const String bmpImage = _bmp;
      expect(_type(convertBase64ToBinaryString(bmpImage)), 'BMP');
    });

    test('bmp base64', () {
      final String bmpImage = base64Payload(_bmp);
      expect(_type(convertBase64ToBinaryString(bmpImage)), 'BMP');
    });

    test('tiff dataUrl', () {
      final String tiffImage = fixture('tiff_1x1');
      expect(_type(convertBase64ToBinaryString(tiffImage)), 'TIFF');
    });

    test('tiff base64', () {
      final String tiffImage = base64Payload(fixture('tiff_1x1'));
      expect(_type(convertBase64ToBinaryString(tiffImage)), 'TIFF');
    });

    test('UNKNOWN base64', () {
      const String invalidImage = 'invalid';
      expect(_type(convertBase64ToBinaryString(invalidImage, 'UNKNOWN')),
          'UNKNOWN');
      expect(_type(convertBase64ToBinaryString(invalidImage)), 'UNKNOWN');
      expect(_type(convertBase64ToBinaryString(invalidImage), 'PNG'), 'PNG');
    });
  });
}
