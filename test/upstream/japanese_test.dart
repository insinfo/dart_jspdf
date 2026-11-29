// Port of jsPDF test/specs/japanese.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: Unicode: Japanese', () {
    test('Unicode: Japanese - Kana', () {
      // https://www.freejapanesefont.com/mouhitsu-bold-font-download/
      final String mouhitsuBold =
          loadBinaryResource('reference/MouhitsuBold.ttf');

      final JsPdf doc = JsPdf(const JsPdfOptions(
        filters: <String>['ASCIIHexEncode'],
        floatPrecision: 2,
      ));

      doc.addFileToVFS('MouhitsuBold.ttf', mouhitsuBold);
      doc.addFont('MouhitsuBold.ttf', 'Mouhitsu', fontStyle: 'bold');

      doc.setFont('Mouhitsu', fontStyle: 'bold'); // set font
      doc.setFontSize(20);

      doc.text('なに', 20, 20);

      comparePdf(doc.output() as String, 'japanese-kana-nani.pdf', 'unicode');
    });
  });
}
