// Port of jsPDF test/specs/split_text_to_size.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

const String _lorem = 'Lorem ipsum dolor sit amet, consetetur sadipscing '
    'elitr, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna '
    'aliquyam erat, sed diam voluptua.';

void main() {
  group('Module: split_text_to_size', () {
    test('getStringUnitWidth', () {
      final JsPdf doc = JsPdf();
      doc.setFont('Courier');

      expect(doc.getStringUnitWidth('Lorem Ipsum'), 6.599999999999999);
      expect(doc.getStringUnitWidth(_lorem), 92.99999999999983);

      doc.setFont('Helvetica');

      expect(doc.getStringUnitWidth('Lorem Ipsum'), 5.8);
      expect(doc.getStringUnitWidth(_lorem), 69.5499999999999);
    });

    test('getTextWidth', () {
      final JsPdf doc = JsPdf();
      doc.setFont('Courier');

      expect(doc.getTextWidth('Lorem Ipsum'), 37.25333333333332);
      expect(doc.getTextWidth(_lorem), 524.9333333333324);

      doc.setFont('Helvetica');

      expect(doc.getTextWidth('Lorem Ipsum'), 32.73777777777777);
      expect(doc.getTextWidth(_lorem), 392.5711111111105);
    });

    test('getCharWidthsArray', () {
      final JsPdf doc = JsPdf();
      doc.setFont('Courier');

      for (int i = 0; i < 'Lorem Ipsum'.length; i++) {
        expect(doc.getCharWidthsArray('Lorem Ipsum')[i], 0.6);
      }

      doc.setFont('Helvetica');

      expect(doc.getCharWidthsArray('Lorem Ipsum')[0], 0.55);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[1], 0.55);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[2], 0.33);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[3], 0.55);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[4], 0.83);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[5], 0.28);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[6], 0.28);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[7], 0.55);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[8], 0.5);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[9], 0.55);
      expect(doc.getCharWidthsArray('Lorem Ipsum')[10], 0.83);
    });

    test('getCharWidthsArray with kerning', () {
      final JsPdf doc = JsPdf();
      // check fixed width font
      doc.setFont('Courier');

      // verify sizes for string without kerning
      expect(doc.getCharWidthsArray('uesday'),
          <double>[0.6, 0.6, 0.6, 0.6, 0.6, 0.6]);

      // add a character that could normally be kerned in other fonts (but
      // not in fixed width font); we expect all characters should stay the
      // same size
      expect(doc.getCharWidthsArray('Tuesday'),
          <double>[0.6, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6]);

      // change to non fixed width font and try again
      doc.setFont('Helvetica');

      // verify sizes for string without kerning
      expect(doc.getCharWidthsArray('uesday'),
          <double>[0.55, 0.55, 0.5, 0.55, 0.55, 0.5]);

      // add a character that should be kerned and only the next character
      // should be modified
      expect(doc.getCharWidthsArray('Tuesday'), <double>[
        0.61,
        0.43000000000000005,
        0.55,
        0.5,
        0.55,
        0.55,
        0.5,
      ]);
    });

    test('splitTextToSize', () {
      final JsPdf doc = JsPdf();
      doc.setFont('Courier');

      expect(doc.splitTextToSize(_lorem, 100).length, 6);
      expect(
          doc.splitTextToSize(_lorem, 100)[0], 'Lorem ipsum dolor sit amet,');
      expect(
          doc.splitTextToSize(_lorem, 100)[1], 'consetetur sadipscing elitr,');
      expect(
          doc.splitTextToSize(_lorem, 100)[2], 'sed diam nonumy eirmod tempor');
      expect(
          doc.splitTextToSize(_lorem, 100)[3], 'invidunt ut labore et dolore');
      expect(
          doc.splitTextToSize(_lorem, 100)[4], 'magna aliquyam erat, sed diam');
      expect(doc.splitTextToSize(_lorem, 100)[5], 'voluptua.');

      doc.setFont('Helvetica');

      expect(doc.splitTextToSize(_lorem, 100).length, 5);
      expect(doc.splitTextToSize(_lorem, 100)[0],
          'Lorem ipsum dolor sit amet, consetetur');
      expect(doc.splitTextToSize(_lorem, 100)[1],
          'sadipscing elitr, sed diam nonumy');
      expect(doc.splitTextToSize(_lorem, 100)[2],
          'eirmod tempor invidunt ut labore et');
      expect(doc.splitTextToSize(_lorem, 100)[3],
          'dolore magna aliquyam erat, sed diam');
      expect(doc.splitTextToSize(_lorem, 100)[4], 'voluptua.');
    });
  });
}
