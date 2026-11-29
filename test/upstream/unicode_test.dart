// Port of jsPDF test/specs/unicode.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: Unicode: Russian', () {
    final String ptSans = loadBinaryResource('reference/PTSans.ttf');

    test('simple pdf with russian text (1 line)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
        filters: <String>['ASCIIHexEncode'],
        putOnlyUsedFonts: true,
        floatPrecision: 2,
      ));

      doc.addFileToVFS('PTSans.ttf', ptSans);
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      doc.setFont('PTSans'); // set font
      doc.setFontSize(10);
      doc.text('А ну чики брики и в дамки!', 10, 10);

      comparePdf(doc.output() as String, 'russian-1line.pdf', 'unicode');
    });

    test('simple pdf with russian text (2 line)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
        filters: <String>['ASCIIHexEncode'],
        putOnlyUsedFonts: true,
        floatPrecision: 2,
      ));

      doc.addFileToVFS('PTSans.ttf', ptSans);
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      doc.setFont('PTSans'); // set font
      doc.setFontSize(10);
      doc.text(<String>['А ну чики брики', 'и в дамки!'], 10, 10);

      comparePdf(doc.output() as String, 'russian-2line.pdf', 'unicode');
    });
  });
}
