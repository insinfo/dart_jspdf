// Port of jsPDF test/specs/text.spec.js.
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'resource_loader.dart';

Matcher _throwsMessage(String message) => throwsA(predicate(
    (Object? e) => e is ArgumentError && e.message == message,
    'ArgumentError("$message")'));

void main() {
  group('Core: Standard Text', () {
    test('should load', () {
      // JS checks `typeof jsPDF === "function"`.
      expect(JsPdf(), isA<JsPdf>());
    });

    test('should generate blank page', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      comparePdf(doc.output() as String, 'blank.pdf', 'text');
    });

    test('should allow text insertion', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test!', 10, 10);
      comparePdf(doc.output() as String, 'standard.pdf', 'text');
    });

    test('should allow text insertion at an angle', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test!', 20, 20, angle: 20);
      comparePdf(doc.output() as String, 'angle.pdf', 'text');
    });

    test('should render different font faces', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));

      doc.text('This is the default font.', 20, 20);

      doc.setFont('courier');
      doc.setFont(null, fontStyle: 'normal');
      doc.text('This is courier normal.', 20, 30);

      doc.setFont('times');
      doc.setFont(null, fontStyle: 'italic');
      doc.text('This is times italic.', 20, 40);

      doc.setFont('helvetica');
      doc.setFont(null, fontStyle: 'bold');
      doc.text('This is helvetica bold.', 20, 50);

      doc.setFont('courier');
      doc.setFont(null, fontStyle: 'bolditalic');
      doc.text('This is courier bolditalic.', 20, 60);

      comparePdf(doc.output() as String, 'font-faces.pdf', 'text');
    });

    test('should support multiple pages', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Hello world!', 20, 20);
      doc.text('This is client-side JavaScript, pumping out a PDF.', 20, 30);
      doc.addPage();
      doc.text('Do you like that?', 20, 20);
      comparePdf(doc.output() as String, 'two-page.pdf', 'text');
    });

    test('should support different size fonts', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setFontSize(22);
      doc.text('This is a title', 20, 20);

      doc.setFontSize(16);
      doc.text('This is some normal sized text underneath.', 20, 30);
      comparePdf(doc.output() as String, 'different-sizes.pdf', 'text');
    });

    test('should support multiline text', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a line\nbreak', 20, 20);
      comparePdf(doc.output() as String, 'line-break.pdf', 'text');
    });

    test('should support strokes', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Stroke on', 20, 20, stroke: true);
      doc.text('Stroke on', 20, 40, stroke: true);
      doc.text('Stroke off', 20, 60, stroke: false);
      doc.text('Stroke on', 20, 80, stroke: true);

      comparePdf(doc.output() as String, 'stroke.pdf', 'text');
    });

    test('should display two red lines of text by rgb', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setTextColor('#FF0000');
      doc.text('Red on', 20, 20);
      doc.setTextColor(255, 0, 0);
      doc.text('Red on', 20, 40);

      comparePdf(doc.output() as String, 'color.pdf', 'text');
    });

    test('should display two red lines of text by colorname', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setTextColor('red');
      doc.text('Red on', 20, 20);
      doc.setTextColor(255, 0, 0);
      doc.text('Red on', 20, 40);

      comparePdf(doc.output() as String, 'color.pdf', 'text');
    });

    test('should display one line of red, one black by rgb', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setTextColor('#FF0000');
      doc.text('Red', 20, 20);
      doc.setTextColor('#000000');
      doc.text('Black', 20, 40);

      comparePdf(doc.output() as String, 'red-black.pdf', 'text');
    });

    test('should display one line of red, one black by colorname', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setTextColor('red');
      doc.text('Red', 20, 20);
      doc.setTextColor('black');
      doc.text('Black', 20, 40);

      comparePdf(doc.output() as String, 'red-black.pdf', 'text');
    });

    test('should display alternating styles when using getter functions', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setTextColor('#FF0000');
      doc.setFontSize(20);
      doc.text('Red', 20, 20);
      String previousColor = doc.getTextColor();
      final double previousSize = doc.getFontSize();
      doc.setTextColor('#000000');
      doc.setFontSize(10);
      doc.text('Black', 20, 40);
      doc.setTextColor(previousColor);
      doc.setFontSize(previousSize);
      doc.text('Red', 20, 60);
      // test grayscale and text styles
      doc.setTextColor(200);
      doc.setFont(null, fontStyle: 'bold');
      doc.text('Bold Gray', 20, 80);
      previousColor = doc.getTextColor();
      final String previousStyle = doc.getFont().fontStyle;
      doc.setTextColor(155);
      doc.setFont(null, fontStyle: 'italic');
      doc.text('Italic Dark Gray', 20, 100);
      doc.setTextColor(previousColor);
      doc.setFont(null, fontStyle: previousStyle);
      doc.text('Bold Gray', 20, 120);
      comparePdf(
          doc.output() as String, 'alternating-text-styling.pdf', 'text');
    });

    // @TODO: Document alignment
    test('should center align text', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setFont('times', fontStyle: 'normal');
      doc.text('This is centred text.', 105, 80, align: 'center');
      doc.text('And a little bit more underneath it.', 105, 90,
          align: 'center');
      doc.text('This is right aligned text', 200, 100, align: 'right');
      doc.text('And some more', 200, 110, align: 'right');
      doc.text('Back to left', 20, 120);

      comparePdf(doc.output() as String, 'alignment.pdf', 'text');
    });

    test('should justify custom font', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      final String ptSansPath =
          packageFileUrl('test/upstream/reference/PTSans.ttf');
      doc.allowFsRead = <String>[ptSansPath];
      final String ptSans = doc.loadFile(ptSansPath)!;
      doc.addFileToVFS('PTSans.ttf', ptSans);
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');
      doc.setFont('PTSans');
      doc.setFontSize(10);
      doc.text(
        'А ну чики брики и в дамки! А ну чики брики и в дамки! А ну чики '
        'брики и в дамки! А ну чики брики и в дамки! А ну чики брики и в '
        'дамки! А ну чики брики и в дамки! А ну чики брики и в дамки! А ну '
        'чики брики и в дамки! А ну чики брики и в дамки! ',
        10,
        10,
        align: 'justify',
        maxWidth: 100,
      );
      comparePdf(doc.output() as String, 'justify-custom-font.pdf', 'text');
    });

    test('should throw an error if not a string', () {
      expect(() {
        final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
        // Legacy JS call `doc.text(10, 10, 43290943)`: text = 10.
        doc.text(10, 10, 43290943);
      },
          _throwsMessage(
              'Type of text must be string or Array. "10" is not recognized.'));
    });

    test('should throw an error when passed incorrect alignment', () {
      expect(() {
        final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
        doc.text('This is text with a moose alignment.', 105, 80,
            align: 'moose');
      },
          _throwsMessage('Unrecognized alignment option, use "left", '
              '"center", "right" or "justify".'));
    });

    test('should render letter spaced text', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('hello', 10, 10, charSpace: 0);
      doc.text('hello', 10, 20, charSpace: 2);
      doc.text('hello', 10, 30, charSpace: 5);
      doc.text('hello', 10, 40, charSpace: 10);
      comparePdf(doc.output() as String, 'letter-spacing.pdf', 'text');
    });

    test('should render horizontally scaled text', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('hello', 10, 10, horizontalScale: 0.5);
      doc.text('hello', 10, 20, horizontalScale: 0.75);
      doc.text('hello', 10, 30, horizontalScale: 1);
      doc.text('hello', 10, 40, horizontalScale: 1.5);
      comparePdf(doc.output() as String, 'text-horizontal-scaling.pdf', 'text');
    });

    test('should respect autoencode and noBOM flags', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));

      doc.text('Default:', 10, 10);
      doc.text('é\'"´`\'’', 150, 10);

      doc.text('autoencode=false:', 10, 30);
      doc.text('é\'"´`\'’', 150, 30,
          flags: <String, dynamic>{'autoencode': false});

      doc.text('noBOM=false:', 10, 60);
      doc.text('é\'"´`\'’', 150, 60, flags: <String, dynamic>{'noBOM': false});

      doc.text('noBOM=false,autoencode=false (garbled):', 10, 90);
      doc.text('é\'"´`\'’', 150, 90,
          flags: <String, dynamic>{'autoencode': false, 'noBOM': false});

      comparePdf(doc.output() as String, 'text-encoding-flags.pdf', 'text');
    });
  });
}
