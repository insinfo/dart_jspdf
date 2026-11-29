// Port of jsPDF test/specs/init.spec.js.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

const String _browserOnly =
    'Browser-only: needs window.open / a DOM popup document '
    '(not available on the Dart VM; jsPDF also skips it under Node).';

void main() {
  group('Core: Initialization Options', () {
    test('should make a compressed document', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(compress: true, floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      // The FlateDecode bytes come from our own DEFLATE encoder (jsPDF uses
      // fflate), so the streams are compared after inflating them; every
      // other line (except /Length and the xref offsets) must match.
      _compareInflatedPdf(doc.output() as String, 'compress.pdf');
    });

    test('should make a landscape document', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.text('This is a test!', 10, 10);
      comparePdf(doc.output() as String, 'landscape.pdf', 'init');
    });

    test('should set document properties', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setProperties(<String, String>{
        'title': 'Title',
        'subject': 'This is the subject',
        'author': 'James Hall',
        'keywords': 'generated, javascript, parallax',
        'creator': 'jsPDF',
      });
      comparePdf(doc.output() as String, 'properties.pdf', 'init');
    });

    test('should return font list', () {
      final JsPdf doc = JsPdf();
      final Map<String, List<String>> fontList = doc.getFontList();
      expect(fontList, <String, List<String>>{
        'helvetica': <String>['normal', 'bold', 'italic', 'bolditalic'],
        'Helvetica': <String>['', 'Bold', 'Oblique', 'BoldOblique'],
        'courier': <String>['normal', 'bold', 'italic', 'bolditalic'],
        'Courier': <String>['', 'Bold', 'Oblique', 'BoldOblique'],
        'times': <String>['normal', 'bold', 'italic', 'bolditalic'],
        'Times': <String>['Roman', 'Bold', 'Italic', 'BoldItalic'],
        'zapfdingbats': <String>['normal'],
        'ZapfDingbats': <String>[''],
        'symbol': <String>['normal'],
        'Symbol': <String>[''],
      });
    });

    test('should return an ArrayBuffer', () {
      final JsPdf doc = JsPdf();
      expect(doc.output('arraybuffer'), isA<ByteBuffer>());
    });

    test('should return a Blob', () {}, skip: _browserOnly);

    test('should return a bloburl', () {}, skip: _browserOnly);

    test('should return a datauri', () {
      final JsPdf doc = JsPdf();
      expect(doc.output('datauristring'), contains('data:'));
      expect(doc.output('dataurlstring'), contains('data:'));
    });

    test('should open a new window', () {},
        skip: 'xit upstream (disabled); browser-only window.open.');

    test(
        'should safely render dataurlnewwindow content with attacker '
        'controlled filenames',
        () {},
        skip: _browserOnly);

    test(
        'should safely render pdfjsnewwindow content with attacker '
        'controlled filenames',
        () {},
        skip: _browserOnly);

    test(
        'should safely render pdfobjectnewwindow content with attacker '
        'controlled options',
        () {},
        skip: _browserOnly);

    test('should set SRI attributes when using default pdfobject URL', () {},
        skip: _browserOnly);

    test('should omit SRI attributes when using custom pdfobject URL', () {},
        skip: _browserOnly);

    test(
        'should encode filename in datauristring to prevent data URI '
        'corruption', () {
      final JsPdf doc = JsPdf();
      const String payload = 'evil;base64,PHNjcmlwdD4=;fakeparam';
      final String result =
          doc.output('datauristring', <String, dynamic>{'filename': payload})
              as String;
      expect(result, contains('filename=${Uri.encodeComponent(payload)}'));
      expect(result, isNot(contains('filename=$payload')));
    });

    test('should safely handle pdfjsnewwindow with malicious pdfJsUrl', () {},
        skip: _browserOnly);

    void renderBoxes(JsPdf doc) {
      for (int i = 0; i < 100; i++) {
        doc.rect(0, 0, i.toDouble(), i.toDouble());
      }
    }

    test('should render text 100pt away from the top left', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'pt', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'pt.pdf', 'init');
    });

    test('should render text 100mm away from the top left', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'mm', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'mm.pdf', 'init');
    });

    test('should render text 100cm away from the top left', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'cm', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'cm.pdf', 'init');
    });

    test('should render text 2in away from the top left', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'in', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'in.pdf', 'init');
    });

    test('should render text 2px away from the top left', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'px', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'px.pdf', 'init');
    });

    // Upstream reuses the previous `it` name for the `pc` case.
    test('should render text 2px away from the top left (pc)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'portrait', unit: 'pc', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'pc.pdf', 'init');
    });

    test(
        'should render text 2px away from the top left with alternative '
        'syntax', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'pc', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'pc.pdf', 'init');
    });

    test(
        'should render text 2em away from the top left with alternative '
        'syntax', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'em', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'em.pdf', 'init');
    });

    test(
        'should render text 2ex away from the top left with alternative '
        'syntax', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'ex', floatPrecision: 2));
      renderBoxes(doc);
      comparePdf(doc.output() as String, 'ex.pdf', 'init');
    });

    Matcher throwsInvalidUnit = throwsA(predicate<Object>(
        (Object e) => e.toString().contains('Invalid unit: invalid'),
        'error "Invalid unit: invalid"'));

    test('should warn me about an invalid unit', () {
      expect(
          () => JsPdf(const JsPdfOptions(unit: 'invalid')), throwsInvalidUnit);
    });

    test(
        'should warn me about an invalid unit when passed as second '
        'argument', () {
      // jsPDF("portrait", "invalid"): the Dart port only has the options
      // object form.
      expect(
          () => JsPdf(
              const JsPdfOptions(orientation: 'portrait', unit: 'invalid')),
          throwsInvalidUnit);
    });

    test('getCreationDate', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(orientation: 'portrait', unit: 'cm'));
      final DateTime creationDate = DateTime.now();
      doc.setCreationDate(creationDate);
      final DateTime got = doc.getCreationDate('jsDate') as DateTime;
      expect(got.year, creationDate.year);
      expect(got.month, creationDate.month);
      expect(got.day, creationDate.day);
      expect(got.hour, creationDate.hour);
      expect(got.minute, creationDate.minute);
      expect(got.second, creationDate.second);
    });

    test('setCreationDate', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(orientation: 'portrait', unit: 'cm'));
      final DateTime creationDate = DateTime(1987, 12, 10, 0, 0, 0);
      const String pdfDateString = "D:19871210000000+00'00'";
      doc.setCreationDate(pdfDateString);
      final DateTime got = doc.getCreationDate('jsDate') as DateTime;
      expect(got.year, creationDate.year);
      expect(got.month, creationDate.month);
      expect(got.day, creationDate.day);
      expect(got.hour, creationDate.hour);
      expect(got.minute, creationDate.minute);
      expect(got.second, creationDate.second);
    });
  });
}

/// Inflates every FlateDecode stream and masks `/Length` values and xref
/// offsets, which depend on the compressed byte count.
String _normalizeCompressed(String pdf) {
  return resetFile(pdf.trim())
      .replaceAllMapped(RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream'),
          (Match m) {
        final List<int> raw =
            m.group(1)!.codeUnits.map((int c) => c & 0xff).toList();
        final String inflated =
            String.fromCharCodes(ZLibDecoder().convert(raw));
        return 'stream\n$inflated\nendstream';
      })
      .replaceAll(RegExp(r'/Length \d+'), '/Length <n>')
      .replaceAll(RegExp(r'^\d{10} 00000 n', multiLine: true), '<offset> n')
      .replaceAll(RegExp(r'startxref\r?\n\d+'), 'startxref\n<n>');
}

void _compareInflatedPdf(String actual, String expectedFile) {
  final String expected =
      _normalizeCompressed(loadBinaryResource('reference/$expectedFile'));
  expect(_normalizeCompressed(actual).split('\n'), expected.split('\n'));
}
