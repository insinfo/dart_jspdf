@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'fixtures.dart';
import 'inflate_compare.dart';

JsPdf _a4([List<String>? filters]) => JsPdf(JsPdfOptions(
    orientation: 'p',
    unit: 'pt',
    format: 'a4',
    filters: filters,
    floatPrecision: 2));

void main() {
  group('Module: PNGSupport', () {
    final String colortype6Rgba8BitPng = fixture('colortype_6_rgba_8_bit_png');

    test('colortype_6_rgba_8_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(
          colortype6Rgba8BitPng, 'PNG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String, 'colortype_6_rgba_8_bit_png.pdf');
    });

    test('colortype_6_rgba_8_bit_png_NONE', () {
      // ASCIIHexEncode so that we can compare it
      final JsPdf doc = _a4(<String>['ASCIIHexEncode']);
      doc.addImage(
          colortype6Rgba8BitPng, 'PNG', 100, 200, 280, 210, null, 'NONE');

      comparePdf(doc.output() as String, 'colortype_6_rgba_8_bit_png_NONE.pdf',
          'addimage');
    });

    test('colortype_6_rgba_8_bit_png_SLOW', () {
      // ASCIIHexEncode so that we can compare it
      final JsPdf doc = _a4(<String>['ASCIIHexEncode']);
      doc.addImage(
          colortype6Rgba8BitPng, 'PNG', 100, 200, 280, 210, null, 'SLOW');

      // Compressed with our DEFLATE encoder (jsPDF: fflate/pako): compare
      // the decoded streams.
      comparePdfInflated(
          doc.output() as String, 'colortype_6_rgba_8_bit_png_SLOW.pdf');
    });

    test('colortype_6_rgba_8_bit_png_MEDIUM', () {
      // ASCIIHexEncode so that we can compare it
      final JsPdf doc = _a4(<String>['ASCIIHexEncode']);
      doc.addImage(
          colortype6Rgba8BitPng, 'PNG', 100, 200, 280, 210, null, 'MEDIUM');

      // Compressed with our DEFLATE encoder (jsPDF: fflate/pako): compare
      // the decoded streams.
      comparePdfInflated(
          doc.output() as String, 'colortype_6_rgba_8_bit_png_MEDIUM.pdf');
    });

    test('colortype_6_rgba_8_bit_png_FAST', () {
      // ASCIIHexEncode so that we can compare it
      final JsPdf doc = _a4(<String>['ASCIIHexEncode']);
      doc.addImage(
          colortype6Rgba8BitPng, 'PNG', 100, 200, 280, 210, null, 'FAST');

      // Compressed with our DEFLATE encoder (jsPDF: fflate/pako): compare
      // the decoded streams.
      comparePdfInflated(
          doc.output() as String, 'colortype_6_rgba_8_bit_png_FAST.pdf');
    });

    test('colortype_6_rgba_16_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_6_rgba_16_bit_png'), 'PNG', 100, 200, 280,
          210, null, null);

      // jsPDF byte-swaps the samples of 16-bit PNGs with alpha (see
      // unpredict16BitSwap); the Dart port writes them big-endian.
      comparePdfInflated(
          doc.output() as String, 'colortype_6_rgba_16_bit_png.pdf',
          transformExpected: unpredict16BitSwap,
          transformActual: unpredict16Bit);
    });

    test('colortype_4_grayscale_alpha_8_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_4_grayscale_alpha_8_bit_png'), 'PNG', 100,
          200, 280, 210, null, null);

      comparePdf(doc.output() as String,
          'colortype_4_grayscale_alpha_8_bit_png.pdf', 'addimage');
    });

    test('colortype_4_grayscale_alpha_16_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_4_grayscale_alpha_16_bit_png'), 'PNG',
          100, 200, 280, 210, null, null);

      // jsPDF byte-swaps the samples of 16-bit PNGs with alpha (see
      // unpredict16BitSwap); the Dart port writes them big-endian.
      comparePdfInflated(
          doc.output() as String, 'colortype_4_grayscale_alpha_16_bit_png.pdf',
          transformExpected: unpredict16BitSwap,
          transformActual: unpredict16Bit);
    });

    test('colortype_3_indexed_single_colour_alpha_8_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_3_indexed_single_colour_alpha_8_bit_png'),
          'PNG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String,
          'colortype_3_indexed_single_colour_alpha_8_bit_png.pdf', 'addimage');
    });

    test('colortype_3_indexed_multi_colour_alpha_8_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_3_indexed_multi_colour_alpha_8_bit_png'),
          'PNG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String,
          'colortype_3_indexed_multi_colour_alpha_8_bit_png.pdf', 'addimage');
    });

    test('colortype_3_indexed_single_colour_alpha_4_bit_png', () {
      final JsPdf doc = _a4(<String>['ASCIIHexEncode']);
      doc.addImage(fixture('colortype_3_indexed_single_colour_alpha_4_bit_png'),
          'PNG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String,
          'colortype_3_indexed_single_colour_alpha_4_bit_png.pdf', 'addimage');
    });

    test('colortype_3_indexed_multi_colour_alpha_4_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_3_indexed_multi_colour_alpha_4_bit_png'),
          'PNG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String,
          'colortype_3_indexed_multi_colour_alpha_4_bit_png.pdf', 'addimage');
    });

    test('colortype_2_rgb_8_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_2_rgb_8_bit_png'), 'PNG', 100, 200, 280,
          210, null, null);

      comparePdf(
          doc.output() as String, 'colortype_2_rgb_8_bit_png.pdf', 'addimage');
    });

    test('colortype_2_rgb_16_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_2_rgb_16_bit_png'), 'PNG', 100, 200, 280,
          210, null, null);

      comparePdf(
          doc.output() as String, 'colortype_2_rgb_16_bit_png.pdf', 'addimage');
    });

    test('colortype_1_grayscale_16_bit_png', () {
      final JsPdf doc = _a4();
      doc.addImage(fixture('colortype_1_grayscale_16_bit_png'), 'PNG', 100, 200,
          280, 210, null, null);

      comparePdf(doc.output() as String, 'colortype_1_grayscale_16_bit_png.pdf',
          'addimage');
    });

    group('more PNGs', () {
      void runTest(String fileName, String compression) {
        final String testName =
            fileName.replaceFirst(RegExp(r'\.png$', caseSensitive: false), '');
        final String pngData = loadBinaryResource('reference/images/$fileName');
        final JsPdf doc = JsPdf(const JsPdfOptions(
            unit: 'pt',
            format: <double>[100, 100],
            filters: <String>[],
            precision: 2));
        doc.addImage(pngData, 'PNG', 0, 0, 100, 100, null, compression);
        final String file = 'png-$testName-$compression.pdf';
        if (testName.contains('16bit') &&
            (testName.startsWith('2') || testName.startsWith('4'))) {
          // jsPDF byte-swaps the samples of 16-bit PNGs with alpha (see
          // unpredict16BitSwap); the Dart port writes them big-endian.
          comparePdfInflated(doc.output() as String, file,
              transformExpected: unpredict16BitSwap,
              transformActual: unpredict16Bit);
        } else if (compression != 'NONE') {
          // Compressed with our DEFLATE encoder (jsPDF: fflate/pako):
          // compare the decoded streams.
          comparePdfInflated(doc.output() as String, file);
        } else {
          comparePdf(doc.output() as String, file);
        }
      }

      // 1 channel
      test('1channels-8bit_NONE', () => runTest('1channels-8bit.png', 'NONE'));
      test('1channels-8bit_MEDIUM',
          () => runTest('1channels-8bit.png', 'MEDIUM'));

      test(
          '1channels-16bit_NONE', () => runTest('1channels-16bit.png', 'NONE'));
      test('1channels-16bit_MEDIUM',
          () => runTest('1channels-16bit.png', 'MEDIUM'));

      // 2 channels
      test('2channels-8bit_NONE', () => runTest('2channels-8bit.png', 'NONE'));
      test('2channels-8bit_MEDIUM',
          () => runTest('2channels-8bit.png', 'MEDIUM'));

      test(
          '2channels-16bit_NONE', () => runTest('2channels-16bit.png', 'NONE'));
      test('2channels-16bit_MEDIUM',
          () => runTest('2channels-16bit.png', 'MEDIUM'));

      // 3 channels
      test('3channels-8bit_NONE', () => runTest('3channels-8bit.png', 'NONE'));
      test('3channels-8bit_MEDIUM',
          () => runTest('3channels-8bit.png', 'MEDIUM'));

      test(
          '3channels-16bit_NONE', () => runTest('3channels-16bit.png', 'NONE'));
      test('3channels-16bit_MEDIUM',
          () => runTest('3channels-16bit.png', 'MEDIUM'));

      test('3channels-indexed-8bit_NONE',
          () => runTest('3channels-indexed-8bit.png', 'NONE'));
      test('3channels-indexed-8bit_MEDIUM',
          () => runTest('3channels-indexed-8bit.png', 'MEDIUM'));

      // 4 channels
      test('4channels-8bit_NONE', () => runTest('4channels-8bit.png', 'NONE'));
      test('4channels-8bit_MEDIUM',
          () => runTest('4channels-8bit.png', 'MEDIUM'));

      test(
          '4channels-16bit_NONE', () => runTest('4channels-16bit.png', 'NONE'));
      test('4channels-16bit_MEDIUM',
          () => runTest('4channels-16bit.png', 'MEDIUM'));

      test('4channels-indexed-8bit_NONE',
          () => runTest('4channels-indexed-8bit.png', 'NONE'));
      test('4channels-indexed-8bit_MEDIUM',
          () => runTest('4channels-indexed-8bit.png', 'MEDIUM'));
    });
  });
}
