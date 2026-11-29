// Port of jsPDF test/specs/pages.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Core: Paging', () {
    test('should add new page', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.addPage();
      doc.addPage();
      doc.text('Text that will end up on page 3', 20, 20);
      doc.setPage(1);
      doc.text('Text that will end up on page 1', 20, 20);
      doc.setPage(2);
      doc.text('Text that will end up on page 2', 20, 20);

      comparePdf(doc.output() as String, '3pages.pdf', 'pages');
    });

    test('should insert new page at the beginning', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Text that will end up on page 2', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 3', 20, 20);
      doc.insertPage(1);
      doc.text('Text that will end up on page 1', 20, 20);

      comparePdf(doc.output() as String, '3pages.pdf', 'pages');
    });

    test('should insert new page in the middle', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Text that will end up on page 1', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 3', 20, 20);
      doc.insertPage(2);
      doc.text('Text that will end up on page 2', 20, 20);

      comparePdf(doc.output() as String, '3pages.pdf', 'pages');
    });

    test('should delete a page in the middle', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Text that will end up on page 1', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 2', 20, 20);
      doc.addPage();
      doc.text('This page is being deleted', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 3', 20, 20);
      doc.deletePage(3);
      comparePdf(doc.output() as String, '3pages.pdf', 'pages');
    });

    test('should insert two pages and make them swap places', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Text that will end up on page 2', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 1', 20, 20);
      doc.movePage(2, 1);

      comparePdf(doc.output() as String, '2pages.pdf', 'pages');
    });

    // Upstream reuses the previous `it` name for the movePage(1, 2) variant.
    test('should insert two pages and make them swap places (1, 2)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Text that will end up on page 2', 20, 20);
      doc.addPage();
      doc.text('Text that will end up on page 1', 20, 20);
      doc.movePage(1, 2);

      comparePdf(doc.output() as String, '2pages.pdf', 'pages');
    });

    test('portrait mode and landscape mode should not switch', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(orientation: 'landscape'));
      doc.addPage();
      expect(doc.getPageWidth(0), doc.getPageWidth(1));
      expect(doc.getPageHeight(0), doc.getPageHeight(1));
    });
  });
}
