// Port of html2canvas src/css/property-descriptors/__tests__/font-family.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

List<String> fontFamilyParse(String value) =>
    parseFontFamilyValue(Parser.parseValues(value));

void main() {
  group('property-descriptors', () {
    group('font-family', () {
      test('sans-serif',
          () => expect(fontFamilyParse('sans-serif'), <String>['sans-serif']));

      test(
          'great fonts 40 library',
          () => expect(fontFamilyParse('great fonts 40 library'),
              <String>["'great fonts 40 library'"]));

      test(
          'preferred font, "quoted fallback font", font',
          () => expect(
                  fontFamilyParse(
                      'preferred font, "quoted fallback font", font'),
                  <String>[
                    "'preferred font'",
                    "'quoted fallback font'",
                    'font',
                  ]));

      test(
          "'escaping test\\'s font'",
          () => expect(fontFamilyParse("'escaping test\\'s font'"),
              <String>["'escaping test's font'"]));
    });
  });
}
