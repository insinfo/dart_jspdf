@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'fixtures.dart';

Uint8List convertDataURIToArrayBuffer(String dataURI) {
  const String base64Marker = ';base64,';
  final int base64Index = dataURI.indexOf(base64Marker) + base64Marker.length;
  return base64.decode(dataURI.substring(base64Index));
}

void main() {
  group('Module: addimage Uint8Array', () {
    final Uint8List jpgImageUint8Array =
        convertDataURIToArrayBuffer(fixture('blackpixel'));

    test('Uint8Array: getImageFileTypeByImageData', () {
      expect(getImageFileTypeByImageData(jpgImageUint8Array), 'JPEG');
    });

    test('Uint8Array: addImagae', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(jpgImageUint8Array, 'JPEG', 15, 40, 1, 1);

      comparePdf(doc.output() as String, 'blackpixel.pdf', 'addimage');
    });
  });
}
