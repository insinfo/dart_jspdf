library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('Module: addimage bas64Validation', () {
    test('addImage: base64 validation in use with addImage-Call', () {},
        skip: 'browser-only; runs in '
            'test/browser/upstream/base64_browser_test.dart');

    test('addImage: extractImageFromDataUrl', () {
      final String blackpixel = fixture('blackpixel_charset');

      // JS: new jsPDF("p", "pt", "a4", false); doc.__addimage__...
      JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', compress: false));
      final String? data = extractImageFromDataUrl(blackpixel);
      expect(data, base64Payload(fixture('blackpixel')));
      expect(extractImageFromDataUrl(null), null);
    });

    test('addImage: validateStringAsBase64', () {
      final String blackpixel = base64Payload(fixture('blackpixel'));

      JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', compress: false));
      expect(validateStringAsBase64(blackpixel), true);
      expect(validateStringAsBase64(), false);
      expect(validateStringAsBase64('123'), false);
      expect(validateStringAsBase64('1234'), true);
      expect(validateStringAsBase64('12345'), false);
      expect(validateStringAsBase64('سبثلقصثق'), false);

      //see issue #2112
      expect(
          validateStringAsBase64(
              '/Content/Images/female.png?id=2bc66217-ba0a-49e5-8195-c97f40e9b3ef'),
          false);
      expect(
          validateStringAsBase64(
              '/Content/Images/employee.png?id=0f10e0cb-b0fc-4e60-ba38-fad827795154'),
          false);
    });
  });
}
