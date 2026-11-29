// Port of jsPDF test/specs/putTotalPages.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

/// Writes the two pages of the custom font cases and calls putTotalPages.
void _writeTwoPages(JsPdf doc) {
  const String totalPagesExp = '{totalPages}';
  doc.text('Page 1 of {totalPages}', 10, 10);
  doc.addPage();

  doc.text('Page 2 of {totalPages}', 10, 10);

  doc.putTotalPages(totalPagesExp);
}

JsPdf _customFontDoc() {
  final String ptSans = loadBinaryResource('reference/PTSans.ttf');
  final JsPdf doc = JsPdf(const JsPdfOptions(
      filters: <String>['ASCIIHexEncode'], floatPrecision: 2));
  doc.addFileToVFS('PTSans.ttf', ptSans);
  return doc;
}

void main() {
  group('Module: putTotalPages', () {
    test('standardfont', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      _writeTwoPages(doc);
      comparePdf(doc.output() as String, 'standardfont.pdf', 'putTotalPages');
    });

    test('customfont', () {
      final JsPdf doc = _customFontDoc();
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      doc.setFont('PTSans');

      _writeTwoPages(doc);

      comparePdf(doc.output() as String, 'customfont.pdf', 'putTotalPages');
    });

    test('customfont with encoding without passing fontWeight', () {
      final JsPdf doc = _customFontDoc();
      doc.addFont('PTSans.ttf', 'PTSans',
          fontStyle: 'normal', encoding: 'Identity-H');

      doc.setFont('PTSans');

      _writeTwoPages(doc);

      comparePdf(doc.output() as String, 'customfont.pdf', 'putTotalPages');
    });

    test('customfont check without passing fontweight in setfont', () {
      final JsPdf doc = _customFontDoc();
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      doc.setFont('PTSans', fontStyle: 'normal');

      _writeTwoPages(doc);
      comparePdf(doc.output() as String, 'customfont.pdf', 'putTotalPages');
    });

    test('customfont with fontweight', () {
      final JsPdf doc = _customFontDoc();
      doc.addFont('PTSans.ttf', 'PTSans',
          fontStyle: 'normal', fontWeight: 200, encoding: 'Identity-H');

      doc.setFont('PTSans', fontStyle: 'normal', fontWeight: 200);

      _writeTwoPages(doc);
      comparePdf(doc.output() as String, 'customfont.pdf', 'putTotalPages');
    });

    test('customfont with samevalue in fontweight and fontstyle ', () {
      final JsPdf doc = _customFontDoc();
      doc.addFont('PTSans.ttf', 'PTSans',
          fontStyle: 'normal', fontWeight: 'normal', encoding: 'Identity-H');

      doc.setFont('PTSans', fontStyle: 'normal', fontWeight: 'normal');

      _writeTwoPages(doc);
      comparePdf(doc.output() as String, 'customfont.pdf', 'putTotalPages');
    });
  });
}
