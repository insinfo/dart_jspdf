import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

double _fontSizeAfter(String font) {
  final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
  pdf.context2d.font = font;
  return pdf.getFontSize();
}

void main() {
  group('Context2D font size', () {
    test('px and pt are document units, as in jsPDF', () {
      expect(_fontSizeAfter('16px helvetica'), 16);
      expect(_fontSizeAfter('10pt times'), 10);
    });

    test('fractional sizes are kept (jsPDF floors them)', () {
      expect(_fontSizeAfter('12.5px helvetica'), 12.5);
    });

    test('absolute units are converted through points (jsPDF: as px)', () {
      expect(_fontSizeAfter('1in helvetica'), 72);
      expect(_fontSizeAfter('1pc helvetica'), 12);
      expect(_fontSizeAfter('2.54cm helvetica'), closeTo(72, 1e-9));
      expect(_fontSizeAfter('25.4mm helvetica'), closeTo(72, 1e-9));
    });

    test('em and % are relative to the current font size', () {
      // The document font size starts at 16.
      expect(_fontSizeAfter('2em helvetica'), 32);
      expect(_fontSizeAfter('50% helvetica'), 8);
    });
  });
}
