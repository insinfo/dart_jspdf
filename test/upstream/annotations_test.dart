// Port of jsPDF test/specs/annotations.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: Annotations', () {
    test('should draw a closed annotation', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.createAnnotation(PdfAnnotation(
        type: AnnotationType.text,
        title: 'note',
        bounds: const AnnotationBounds(x: 10, y: 10, w: 200, h: 80),
        contents: 'This is text annotation (closed by default)',
        open: false,
      ));
      comparePdf(doc.output() as String, 'closed.pdf', 'annotations');
    });

    test('should draw an open annotation', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.createAnnotation(PdfAnnotation(
        type: AnnotationType.text,
        title: 'note',
        bounds: const AnnotationBounds(x: 10, y: 10, w: 200, h: 80),
        contents: 'This is text annotation (open by default)',
        open: true,
      ));
      comparePdf(doc.output() as String, 'open.pdf', 'annotations');
    });

    test('should draw a free text annotation', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.createAnnotation(PdfAnnotation(
        type: AnnotationType.freetext,
        bounds: const AnnotationBounds(x: 0, y: 10, w: 200, h: 20),
        contents: 'This is a freetext annotation',
        color: '#ff0000',
      ));
      comparePdf(doc.output() as String, 'freetext.pdf', 'annotations');
    });

    test('should escape free text annotation style strings', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.createAnnotation(PdfAnnotation(
        type: AnnotationType.freetext,
        bounds: const AnnotationBounds(x: 0, y: 10, w: 200, h: 20),
        contents: 'This is a freetext annotation',
        color: '000000) /AA <</E <</S /JavaScript /JS (alert("x"))>>>> (',
      ));

      final String output = doc.output() as String;
      final RegExpMatch? dsMatch =
          RegExp(r'/DS\((.*)\) /Border \[0 0 0\]').firstMatch(output);

      expect(dsMatch, isNotNull);
      expect(
          dsMatch!.group(1),
          contains(r'color:#000000\) /AA <</E <</S /JavaScript /JS '
              r'\(alert\("x"\)\)>>>> \('));
    });

    test('should draw a link on the text with link after add page', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          unit: 'px', format: <double>[200, 300], floatPrecision: 2));

      doc.textWithLink(
          'Click me!', 10, 10, const LinkOptions(url: 'https://parall.ax/'));

      doc.addPage('a4');

      doc.text('New page with difference size', 10, 10);

      comparePdf(
          doc.output() as String, 'insertLinkAddPage.pdf', 'annotations');
    });

    test('should add a multline link to the page', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));

      doc.textWithLink('This is a very long link text!', 10, 10,
          const LinkOptions(url: 'https://parall.ax/', maxWidth: 20));

      comparePdf(
          doc.output() as String, 'multiLineLinkWithText.pdf', 'annotations');
    });

    test('should align text link based on the align option', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          unit: 'px', format: <double>[200, 300], floatPrecision: 2));

      final double x = doc.getPageWidth() / 2;
      doc.textWithLink('Left aligned Link', x, 10,
          const LinkOptions(align: 'left', url: 'https://www.google.com'));
      doc.textWithLink('Center aligned Link', x, 30,
          const LinkOptions(align: 'center', url: 'https://www.google.com'));
      doc.textWithLink('Justify aligned Link', x, 50,
          const LinkOptions(align: 'justify', url: 'https://www.google.com'));
      doc.textWithLink('Right aligned Link', x, 70,
          const LinkOptions(align: 'right', url: 'https://www.google.com'));

      comparePdf(doc.output() as String, 'textLinkWithAlignOptions.pdf',
          'annotations');
    });
  });
}
