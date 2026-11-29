// Port of jsPDF test/specs/jspdf.unit.spec.js.
//
// The upstream spec exercises `doc.__private__.*` / `doc.internal.*`. In the
// Dart port those are mapped as follows:
// - document-level state (fonts, colors, modes, properties, ...) -> public
//   `JsPdf` methods with the same name;
// - low-level writer functions (`out`, `write`, `newObject`, `putStream`,
//   `putHeader`, `putCatalog`, ...) -> `doc.internal` (`PdfDocumentBuilder`);
// - pure helpers (`f2`, `f3`, `padd2`, `pdfEscape`, ...) -> top-level
//   functions of `package:jspdf`.
//
// JS-only checks (passing a value of the wrong type, `this` binding, legacy
// argument orders that Dart's static signatures cannot express) are dropped
// from the individual tests with a comment; the remaining assertions are kept
// verbatim. JS `null` as path style ("build the path but do not paint it") is
// `''` in Dart, where `null` means "use the default path operation" (JS
// `undefined`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Matches an error whose message is exactly [message] (jsPDF throws
/// `new Error(message)`; the Dart port throws `ArgumentError(message)`).
Matcher _throwsMessage(String message) => throwsA(predicate((Object? e) {
      if (e is ArgumentError) return e.message == message;
      if (e is StateError) return e.message == message;
      if (e is FormatException) return e.message == message;
      return false;
    }, 'an error with message "$message"'));

const JsPdfOptions _fp2 = JsPdfOptions(floatPrecision: 2);

/// jsPDF `doc.__private__.setCustomOutputDestination(writeArray)`.
List<String> _capture(JsPdf doc) {
  final List<String> writeArray = <String>[];
  doc.internal.setCustomOutputDestination(writeArray);
  return writeArray;
}

const List<String> _expectedDocument = <String>[
  '%PDF-1.3',
  '%ºß¬à',
  '3 0 obj',
  '<</Type /Page',
  '/Parent 1 0 R',
  '/Resources 2 0 R',
  '/MediaBox [0 0 595.28 841.89]',
  '/Contents 4 0 R',
  '>>',
  'endobj',
  '4 0 obj',
  '<<',
  '/Length 10',
  '>>',
  'stream',
  '0.57 w\n0 G',
  'endstream',
  'endobj',
  '1 0 obj',
  '<</Type /Pages',
  '/Kids [3 0 R ]',
  '/Count 1',
  '>>',
  'endobj',
  '5 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Helvetica',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '6 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Helvetica-Bold',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '7 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Helvetica-Oblique',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '8 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Helvetica-BoldOblique',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '9 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Courier',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '10 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Courier-Bold',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '11 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Courier-Oblique',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '12 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Courier-BoldOblique',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '13 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Times-Roman',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '14 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Times-Bold',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '15 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Times-Italic',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '16 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Times-BoldItalic',
  '/Subtype /Type1',
  '/Encoding /WinAnsiEncoding',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '17 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /ZapfDingbats',
  '/Subtype /Type1',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '18 0 obj',
  '<<',
  '/Type /Font',
  '/BaseFont /Symbol',
  '/Subtype /Type1',
  '/FirstChar 32',
  '/LastChar 255',
  '>>',
  'endobj',
  '2 0 obj',
  '<<',
  '/ProcSet [/PDF /Text /ImageB /ImageC /ImageI]',
  '/Font <<',
  '/F1 5 0 R',
  '/F2 6 0 R',
  '/F3 7 0 R',
  '/F4 8 0 R',
  '/F5 9 0 R',
  '/F6 10 0 R',
  '/F7 11 0 R',
  '/F8 12 0 R',
  '/F9 13 0 R',
  '/F10 14 0 R',
  '/F11 15 0 R',
  '/F12 16 0 R',
  '/F13 17 0 R',
  '/F14 18 0 R',
  '>>',
  '/XObject <<',
  '>>',
  '>>',
  'endobj',
  '19 0 obj',
  '<<',
  '/Producer (jsPDF ${JsPdf.version})',
  "/CreationDate (D:19871210000000+00'00')",
  '>>',
  'endobj',
  '20 0 obj',
  '<<',
  '/Type /Catalog',
  '/Pages 1 0 R',
  '/OpenAction [3 0 R /FitH null]',
  '/PageLayout /OneColumn',
  '>>',
  'endobj',
  'xref',
  '0 21',
  '0000000000 65535 f ',
  '0000000184 00000 n ',
  '0000002001 00000 n ',
  '0000000015 00000 n ',
  '0000000124 00000 n ',
  '0000000241 00000 n ',
  '0000000366 00000 n ',
  '0000000496 00000 n ',
  '0000000629 00000 n ',
  '0000000766 00000 n ',
  '0000000889 00000 n ',
  '0000001018 00000 n ',
  '0000001150 00000 n ',
  '0000001286 00000 n ',
  '0000001414 00000 n ',
  '0000001541 00000 n ',
  '0000001670 00000 n ',
  '0000001803 00000 n ',
  '0000001905 00000 n ',
  '0000002249 00000 n ',
  '0000002335 00000 n ',
  'trailer',
  '<<',
  '/Size 21',
  '/Root 20 0 R',
  '/Info 19 0 R',
  '/ID [ <0000000000000000000000000BADFACE> '
      '<0000000000000000000000000BADFACE> ]',
  '>>',
  'startxref',
  '2439',
  '%%EOF',
];

/// jsPDF `bufferFromString` (char codes truncated to bytes).
Uint8List _bufferFromString(String string) {
  final Uint8List buffer = Uint8List(string.length);
  for (int i = 0; i < string.length; i++) {
    buffer[i] = string.codeUnitAt(i);
  }
  return buffer;
}

/// The text block emitted by `doc.text("This is a test.", 10, 10)` with
/// [extra] operators between the color and the position.
String _testBlock([List<String> extra = const <String>[]]) => <String>[
      'BT',
      '/F1 16 Tf',
      '18.4 TL',
      '0 g',
      ...extra,
      '28.35 813.54 Td',
      '(This is a test.) Tj',
      'ET',
    ].join('\n');

void _expectPageInfo(PageInfo info, int pageNumber) {
  expect(info.objId, 0);
  expect(info.pageNumber, pageNumber);
  final PageContext context = info.pageContext;
  expect(context.mediaBox.bottomLeftX, 0);
  expect(context.mediaBox.bottomLeftY, 0);
  expect(context.mediaBox.topRightX, 595.28);
  expect(context.mediaBox.topRightY, 841.89);
  expect(context.artBox, isNull);
  expect(context.bleedBox, isNull);
  expect(context.cropBox, isNull);
  expect(context.trimBox, isNull);
  expect(context.userUnit, 1.0);
  expect(context.objId, 0);
  expect(context.contentsObjId, 0);
  expect(context.annotations, isEmpty);
}

void main() {
  group('Core: Unit Tests', () {
    // PubSub-Functionality

    test('jsPDF PubSub basic check', () {
      // JS: `new PubSub({})` works and `new PubSub("invalid")` throws
      // "Invalid Context passed to initialize PubSub". The Dart PubSub has
      // no context (callbacks are closures), so there is nothing to validate.
      expect(PubSub(), isA<PubSub>());
      expect(JsPdf(_fp2).events, isA<PubSub>());
    });

    test('jsPDF PubSub subscribe/subscribe', () {
      PubSub pubSub = PubSub();
      String token;

      expect(() => pubSub.subscribe('testEvent', (_) {}, once: true),
          returnsNormally);
      // JS: subscribe("testEvent", "invalid"), subscribe(1, fn) and
      // subscribe("testEvent", fn, "invalid") throw on the argument types,
      // which Dart rejects at compile time.

      expect(pubSub.subscribe('testEvent', (_) {}), isA<String>());
      expect(pubSub.topics.length, 1);

      // check token
      expect(pubSub.subscribe('testEvent', (_) {}).isNotEmpty, isTrue);

      pubSub = PubSub();
      pubSub.subscribe('testEvent', (_) {});
      expect(pubSub.topics.length, 1);
      pubSub.subscribe('testEvent', (_) {});
      expect(pubSub.topics.length, 1);

      token = pubSub.subscribe('testEvent2', (_) {});
      expect(pubSub.topics.length, 2);

      pubSub.unsubscribe('invalid');
      expect(pubSub.topics.length, 2);

      pubSub.unsubscribe(token);
      expect(pubSub.topics.length, 1);

      token = pubSub.subscribe('testEvent2', (_) {});
      expect(pubSub.topics.length, 2);

      token = pubSub.subscribe('testEvent2', (_) {});
      expect(pubSub.topics.length, 2);

      pubSub.unsubscribe(token);
      expect(pubSub.topics.length, 2);
    });

    test('jsPDF PubSub publish', () {
      // JS binds `this` to the PubSub context; Dart callbacks capture it.
      final Map<String, Object?> testContext = <String, Object?>{
        'success': false,
      };
      String tmpErrorMessage = '';
      final PubSub pubSub = PubSub();

      runZoned(() {
        String token = pubSub.subscribe('testEvent', (_) {
          testContext['success'] = true;
        });
        pubSub.publish('testEvent');
        expect(testContext['success'], isTrue);
        pubSub.unsubscribe(token);
        testContext['success'] = false;

        token = pubSub.subscribe('testEvent', (_) {
          // JS: this.malFunction() with malFunction === null.
          (testContext['malFunction'] as void Function())();
        });
        pubSub.publish('testEvent');
        // JS: console.error("jsPDF PubSub Error", ex.message, ex).
        expect(tmpErrorMessage, startsWith('jsPDF PubSub Error'));
        expect(testContext['success'], isFalse);
        pubSub.unsubscribe(token);

        pubSub.subscribe('testEvent', (_) {
          testContext['success'] = true;
        }, once: true);
        pubSub.publish('testEvent');
        expect(pubSub.topics.length, 0);
      }, zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
          tmpErrorMessage = line;
        },
      ));
    });

    test('jsPDF internal/private function getPDFVersion', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.pdfVersion, '1.3');
    });

    test('jsPDF private function setPDFVersion', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.pdfVersion, '1.3');
      doc.pdfVersion = '1.5';
      expect(doc.pdfVersion, '1.5');
      final List<String> writeArray = _capture(doc);
      doc.internal.putHeader();
      expect(writeArray.first, '%PDF-1.5');
    });

    test('jsPDF private function getPageFormats', () {
      expect(pageFormats.length, 41);
    });

    test('jsPDF private function getPageFormat', () {
      expect(getPageFormat('a4')![0], 595.28);
      expect(getPageFormat('a4')![1], 841.89);
    });

    test('jsPDF private function f2', () {
      expect(f2(2.22222), '2.22');
      // JS passes "invalid" (NaN); Dart needs a num.
      expect(() => f2(double.nan),
          _throwsMessage('Invalid argument passed to jsPDF.f2'));
    });

    test('jsPDF private function roundToPrecision', () {
      expect(roundToPrecision(2.22222, 2), '2.22');
      expect(() => roundToPrecision(double.nan, 2),
          _throwsMessage('Invalid argument passed to jsPDF.roundToPrecision'));
    });

    test('jsPDF private function scale', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.scale(1), 2.834645669291339);
      expect(() => doc.scale(double.nan),
          _throwsMessage('Invalid argument passed to jsPDF.scale'));
    });

    test('jsPDF private function f3', () {
      expect(f3(2.22222), '2.222');
      expect(() => f3(double.nan),
          _throwsMessage('Invalid argument passed to jsPDF.f3'));
    });

    test('jsPDF private function getFileId, setFileId', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setFileId('0000000000000000000000000BADFACE');
      expect(doc.getFileId(), '0000000000000000000000000BADFACE');
    });

    test('jsPDF public function getFileId, setFileId', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setFileId('0000000000000000000000000BADFACE');
      expect(doc.getFileId(), '0000000000000000000000000BADFACE');
    });

    void expectSameDate(DateTime actual, DateTime expected) {
      expect(actual.year, expected.year);
      expect(actual.month, expected.month);
      expect(actual.day, expected.day);
      expect(actual.hour, expected.hour);
      expect(actual.minute, expected.minute);
      expect(actual.second, expected.second);
    }

    test('jsPDF private function getCreationDate', () {
      final JsPdf doc = JsPdf(_fp2);
      final RegExp regexPDFCreationDate = RegExp(
          r"^D:(20[0-2][0-9]|203[0-7]|19[7-9][0-9])(0[0-9]|1[0-2])([0-2][0-9]|3[0-1])(0[0-9]|1[0-9]|2[0-3])(0[0-9]|[1-5][0-9])(0[0-9]|[1-5][0-9])(\+0[0-9]|\+1[0-4]|\-0[0-9]|\-1[0-1])\'(0[0-9]|[1-5][0-9])\'?$");

      // JS private setCreationDate() returns the new date string; the Dart
      // setter is chainable, so the value is read back with the getter.
      doc.setCreationDate();
      expect(
          regexPDFCreationDate.hasMatch(doc.getCreationDate() as String), true);

      final DateTime creationDate = DateTime.now();
      doc.setCreationDate(creationDate);
      expectSameDate(doc.getCreationDate('jsDate') as DateTime, creationDate);
    });

    test('jsPDF private function setCreationDate', () {
      final JsPdf doc = JsPdf(_fp2);
      final DateTime creationDate = DateTime(1987, 12, 10, 0, 0, 0);
      const String pdfDateString = "D:19871210000000+00'00'";
      doc.setCreationDate(pdfDateString);
      expectSameDate(doc.getCreationDate('jsDate') as DateTime, creationDate);

      expect(() => doc.setCreationDate('invalid'),
          _throwsMessage('Invalid argument passed to jsPDF.setCreationDate'));
    });

    test('jsPDF public function getCreationDate', () {
      final JsPdf doc = JsPdf(_fp2);
      final DateTime creationDate = DateTime.now();
      doc.setCreationDate(creationDate);
      expectSameDate(doc.getCreationDate('jsDate') as DateTime, creationDate);
    });

    test('jsPDF public function setCreationDate', () {
      final JsPdf doc = JsPdf(_fp2);
      final DateTime creationDate = DateTime(1987, 12, 10, 0, 0, 0);
      const String pdfDateString = "D:19871210000000+00'00'";
      doc.setCreationDate(pdfDateString);
      expectSameDate(doc.getCreationDate('jsDate') as DateTime, creationDate);
    });

    test('jsPDF private function padd2', () {
      expect(padd2(2), '02');
      expect(padd2(23), '23');
      expect(padd2(234), '34');
    });

    test('jsPDF private function padd2Hex', () {
      expect(padd2Hex(2), '02');
      expect(padd2Hex(23), '23');
      expect(padd2Hex(234), '34');
    });

    test('jsPDF private function getFilters', () {
      JsPdf doc = JsPdf(_fp2);
      expect(doc.getFilters(), <String>[]);
      // JS also accepts a bare string (`filters: "FlateEncode"`), returned
      // unchanged; Dart's option is a List<String>.
      doc = JsPdf(const JsPdfOptions(filters: <String>['FlateEncode']));
      expect(doc.getFilters(), <String>['FlateEncode']);
      doc = JsPdf(const JsPdfOptions(compress: true));
      expect(doc.getFilters(), <String>['FlateEncode']);
      doc = JsPdf(const JsPdfOptions(compress: false));
      expect(doc.getFilters(), <String>[]);
    });

    test('jsPDF private function newObject', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.internal.newObject(), 3);
      expect(doc.internal.newObject(), 4);
      expect(doc.internal.newObject(), 5);
    });

    test('jsPDF private function newAdditionalObject', () {
      final JsPdf doc = JsPdf(_fp2);
      final PdfAdditionalObject obj = doc.internal.newAdditionalObject();
      expect(obj.objId, 3);
      expect(obj.content, '');
    });

    test('jsPDF private function newObjectDeferred', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.internal.newObjectDeferred(), 3);
      expect(doc.internal.newObjectDeferred(), 4);
      expect(doc.internal.newObjectDeferred(), 5);
    });

    test('jsPDF private function out', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      // JS out(2) stringifies the number.
      doc.internal.out(2.toString());
      expect(writeArray[0], '2');
      doc.internal.resetCustomOutputDestination();
    });

    test('jsPDF private function out', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.internal.out(2.toString());
      expect(writeArray[0], '2');
      doc.internal.resetCustomOutputDestination();
    });

    test('jsPDF private function write', () {
      JsPdf doc = JsPdf(_fp2);
      List<String> writeArray = _capture(doc);
      doc.internal.write(<String>['test']);
      expect(writeArray[0], 'test');

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal.write(<String>['test', 'test2']);
      expect(writeArray[0], 'test test2');
    });

    test('jsPDF private function pdfEscape', () {
      expect(pdfEscape('Test'), 'Test');
      expect(pdfEscape('(Test'), '\\(Test');
      expect(pdfEscape('(Test)'), '\\(Test\\)');
      expect(pdfEscape('\\Test'), '\\\\Test');
      expect(pdfEscape('\\(Test'), '\\\\\\(Test');
    });

    test('jsPDF private function getNumberOfPages', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getNumberOfPages(), 1);
      doc.addPage();
      expect(doc.getNumberOfPages(), 2);
      doc.addPage();
      expect(doc.getNumberOfPages(), 3);
      doc.addPage();
      expect(doc.getNumberOfPages(), 4);
    });

    test('jsPDF internal function getPageInfo', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.addPage();
      doc.addPage();
      _expectPageInfo(doc.getPageInfo(1), 1);
      _expectPageInfo(doc.getPageInfo(2), 2);
      _expectPageInfo(doc.getPageInfo(3), 3);
      // JS: getPageInfo("invalid") and getPageInfo(3.14) throw; Dart only
      // accepts ints, so out-of-range pages are checked instead.
      expect(() => doc.getPageInfo(0),
          _throwsMessage('Invalid argument passed to jsPDF.getPageInfo'));
    });

    test('jsPDF private function getCurrentPageInfo', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.addPage();
      doc.addPage();
      _expectPageInfo(doc.getCurrentPageInfo(), 3);
    });

    test('jsPDF private function getArrayBuffer', () {
      final JsPdf doc = JsPdf(_fp2);
      final ByteBuffer buffer = doc.getArrayBuffer('A');
      expect(buffer.lengthInBytes, 1);
      expect(buffer, isA<ByteBuffer>());
    });

    test('jsPDF private function getBlob', () {
      // Upstream only runs this in browsers (`global.isNode !== true`).
    },
        skip: 'browser-only; runs in '
            'test/browser/upstream/jspdf_unit_browser_test.dart');

    test('jsPDF private function output', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");

      final String data = _expectedDocument.join('\n');
      expect(doc.output(), data);

      expect(doc.output('arraybuffer'), isA<ByteBuffer>());
      // JS: output("blob") instanceof Blob is checked only in browsers.

      final String base64Data = base64.encode(latin1.encode(data));
      expect(doc.output('datauristring'),
          'data:application/pdf;filename=generated.pdf;base64,$base64Data');
      expect(doc.output('dataurlstring'),
          'data:application/pdf;filename=generated.pdf;base64,$base64Data');

      expect(doc.output('invalid'), isNull);
    });

    // Font-Functionality
    test('jsPDF private function getStandardFonts', () {
      expect(
        standardFonts
            .map((StandardFont f) => <String?>[
                  f.postScriptName,
                  f.fontName,
                  f.fontStyle,
                  f.encoding,
                ])
            .toList(),
        <List<String?>>[
          <String?>['Helvetica', 'helvetica', 'normal', 'WinAnsiEncoding'],
          <String?>['Helvetica-Bold', 'helvetica', 'bold', 'WinAnsiEncoding'],
          <String?>[
            'Helvetica-Oblique',
            'helvetica',
            'italic',
            'WinAnsiEncoding',
          ],
          <String?>[
            'Helvetica-BoldOblique',
            'helvetica',
            'bolditalic',
            'WinAnsiEncoding',
          ],
          <String?>['Courier', 'courier', 'normal', 'WinAnsiEncoding'],
          <String?>['Courier-Bold', 'courier', 'bold', 'WinAnsiEncoding'],
          <String?>['Courier-Oblique', 'courier', 'italic', 'WinAnsiEncoding'],
          <String?>[
            'Courier-BoldOblique',
            'courier',
            'bolditalic',
            'WinAnsiEncoding',
          ],
          <String?>['Times-Roman', 'times', 'normal', 'WinAnsiEncoding'],
          <String?>['Times-Bold', 'times', 'bold', 'WinAnsiEncoding'],
          <String?>['Times-Italic', 'times', 'italic', 'WinAnsiEncoding'],
          <String?>[
            'Times-BoldItalic',
            'times',
            'bolditalic',
            'WinAnsiEncoding',
          ],
          <String?>['ZapfDingbats', 'zapfdingbats', 'normal', null],
          <String?>['Symbol', 'symbol', 'normal', null],
        ],
      );
    });

    test('jsPDF private function getFontList', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getFontList(), <String, List<String>>{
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
      expect(doc.getFontList().keys.toList(), <String>[
        'helvetica',
        'Helvetica',
        'courier',
        'Courier',
        'times',
        'Times',
        'zapfdingbats',
        'ZapfDingbats',
        'symbol',
        'Symbol',
      ]);
    });

    test('jsPDF public function getFontSize', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getFontSize(), 16);
    });

    test('jsPDF public function setFontSize', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getFontSize(), 16);
      doc.setFontSize(20);
      expect(doc.getFontSize(), 20);
    });

    test('jsPDF private function getCharSpace', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getCharSpace(), 0);
    });

    test('jsPDF private function setCharSpace', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setCharSpace(2);
      expect(doc.getCharSpace(), 2);
      expect(() => doc.setCharSpace(double.nan),
          _throwsMessage('Invalid argument passed to jsPDF.setCharSpace'));
    });

    test('jsPDF private function getLineWidth', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setLineWidth(595.28);
      expect(doc.getLineWidth(), 595.28);
    });

    test('jsPDF private function setLineDash', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 3));
      List<String> writeArray = _capture(doc);

      // JS: setLineDash("") must not throw (a falsy dash array).
      expect(() => doc.setLineDash(<num>[]), returnsNormally);

      writeArray = _capture(doc);
      expect(() => doc.setLineDash(), returnsNormally);
      expect(writeArray, <String>['[] 0. d']);

      // JS: setLineDash("1 1", "1") and setLineDash("1 1", 1) throw on the
      // argument types, which Dart rejects at compile time.

      writeArray = _capture(doc);
      expect(() => doc.setLineDash(<num>[1, 1], 1), returnsNormally);
      expect(writeArray, <String>['[2.835 2.835] 2.835 d']);
    });

    test('jsPDF private function getLineHeight', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getLineHeight(), 16 * 1.15);
    });

    test('jsPDF private function setLineHeightFactor', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getLineHeight(), 16 * 1.15);
      doc.setLineHeightFactor(1.0);
      expect(doc.getLineHeight(), 16);
    });

    test('jsPDF public function setLineHeightFactor', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getLineHeight(), 16 * 1.15);
      doc.setLineHeightFactor(1.0);
      expect(doc.getLineHeight(), 16);
    });

    test('jsPDF private function getHorizontalCoordinateString', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getHorizontalCoordinateString(10), '28.35');
      expect(doc.getHorizontalCoordinateString(100), '283.46');
    });

    test('jsPDF private function getVerticalCoordinateString', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getVerticalCoordinateString(10), '813.54');
    });

    test('jsPDF public function pageSize', () {
      JsPdf doc = JsPdf(_fp2);
      expect(doc.pageSize.getHeight(), 297.0000833333333);

      const JsPdfOptions ptA4 =
          JsPdfOptions(orientation: 'p', unit: 'pt', format: 'a4');
      doc = JsPdf(ptA4);
      expect(doc.pageSize.getHeight(), 841.89);
      expect(doc.pageSize.height, 841.89);
      expect(doc.pageSize.getWidth(), 595.28);
      expect(doc.pageSize.width, 595.28);

      doc = JsPdf(ptA4);
      doc.pageSize.setHeight(595.28);
      expect(doc.pageSize.getHeight(), 595.28);
      expect(doc.pageSize.height, 595.28);
      expect(doc.pageSize.getWidth(), 595.28);
      expect(doc.pageSize.width, 595.28);

      doc = JsPdf(ptA4);
      doc.pageSize.height = 595.28;
      expect(doc.pageSize.getHeight(), 595.28);
      expect(doc.pageSize.height, 595.28);
      expect(doc.pageSize.getWidth(), 595.28);
      expect(doc.pageSize.width, 595.28);

      doc = JsPdf(ptA4);
      doc.pageSize.setWidth(841.89);
      expect(doc.pageSize.getHeight(), 841.89);
      expect(doc.pageSize.height, 841.89);
      expect(doc.pageSize.getWidth(), 841.89);
      expect(doc.pageSize.width, 841.89);

      doc = JsPdf(ptA4);
      doc.pageSize.width = 841.89;
      expect(doc.pageSize.getHeight(), 841.89);
      expect(doc.pageSize.height, 841.89);
      expect(doc.pageSize.getWidth(), 841.89);
      expect(doc.pageSize.width, 841.89);

      doc = JsPdf(ptA4);
      doc.pageSize.height = 595.28;
      doc.pageSize.width = 841.89;
      expect(doc.pageSize.getHeight(), 595.28);
      expect(doc.pageSize.height, 595.28);
      expect(doc.pageSize.getWidth(), 841.89);
      expect(doc.pageSize.width, 841.89);
    });

    test('jsPDF private function getR2L', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getR2L(), false);
    });

    test('jsPDF private function setR2L', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getR2L(), false);
      doc.setR2L(true);
      expect(doc.getR2L(), true);
    });

    test('jsPDF public function setR2L', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getR2L(), false);
      doc.setR2L(true);
      expect(doc.getR2L(), true);
    });

    test('jsPDF public function getR2L', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getR2L(), false);
    });

    test('jsPDF private function setR2L', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getR2L(), false);
      doc.setR2L(true);
      expect(doc.getR2L(), true);
    });

    test('jsPDF private function setZoomMode, getZoomMode', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setZoomMode(2);
      expect(doc.getZoomMode(), 2);
      doc.setZoomMode('200%');
      expect(doc.getZoomMode(), '200%');
      doc.setZoomMode('fullwidth');
      expect(doc.getZoomMode(), 'fullwidth');
      doc.setZoomMode('fullheight');
      expect(doc.getZoomMode(), 'fullheight');
      doc.setZoomMode('original');
      expect(doc.getZoomMode(), 'original');
      expect(
        () => doc.setZoomMode('invalid'),
        _throwsMessage(
            'zoom must be Integer (e.g. 2), a percentage Value (e.g. 300%) or '
            'fullwidth, fullheight, fullpage, original. "invalid" is not '
            'recognized.'),
      );
    });

    test('jsPDF private function setLayoutMode, getLayoutMode', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setLayoutMode('continuous');
      expect(doc.getLayoutMode(), 'continuous');
      expect(
        () => doc.setLayoutMode('invalid'),
        _throwsMessage('Layout mode must be one of continuous, single, '
            'twoleft, tworight. "invalid" is not recognized.'),
      );
    });

    test('jsPDF private function setPageMode, getPageMode', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setPageMode('UseNone');
      expect(doc.getPageMode(), 'UseNone');
      expect(
        () => doc.setPageMode('invalid'),
        _throwsMessage('Page mode must be one of UseNone, UseOutlines, '
            'UseThumbs, or FullScreen. "invalid" is not recognized.'),
      );
    });

    test('jsPDF private function setDisplayMode', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setDisplayMode('200%', 'continuous', 'UseNone');
      expect(doc.getZoomMode(), '200%');
      expect(doc.getLayoutMode(), 'continuous');
      expect(doc.getPageMode(), 'UseNone');
    });

    test('jsPDF private function getTextColor', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getTextColor(), '#000000');
    });

    test('jsPDF private function setTextColor', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setTextColor(255, 0, 0);
      expect(doc.getTextColor(), '#ff0000');
    });

    test('jsPDF private function getFillColor', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getFillColor(), '#000000');
    });

    test('jsPDF private function getFillColor', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setFillColor(255, 0, 0);
      expect(doc.getFillColor(), '#ff0000');
    });

    test('jsPDF private function getStrokeColor', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getStrokeColor(), '#000000');
    });

    test('jsPDF private function setStrokeColor', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setStrokeColor(255, 0, 0);
      expect(doc.getStrokeColor(), '#ff0000');
    });

    test('jsPDF private function encodeColorString', () {
      String enc(dynamic ch1,
              [dynamic ch2, dynamic ch3, dynamic ch4, int? precision]) =>
          encodeColorString(precision == null
              ? ColorOptions(ch1: ch1, ch2: ch2, ch3: ch3, ch4: ch4)
              : ColorOptions(
                  ch1: ch1,
                  ch2: ch2,
                  ch3: ch3,
                  ch4: ch4,
                  precision: precision,
                ));

      expect(enc(255, 0, 0), '1. 0. 0. rg');
      expect(enc(255, 0, 0, null, 2), '1. 0. 0. rg');
      expect(enc(255, 0, 0, null, 3), '1. 0. 0. rg');
      expect(enc('red'), '1. 0. 0. rg');
      expect(enc('#f00'), '1. 0. 0. rg');
      expect(enc('#ff0000'), '1. 0. 0. rg');
      // JS encodeColorString("red") (a bare string) == {ch1: "red"}.
      expect(enc('red'), '1. 0. 0. rg');
      expect(enc('#f00'), '1. 0. 0. rg');
      expect(enc('#ff0000'), '1. 0. 0. rg');
      expect(enc('gray'), '0.502 g');
      expect(enc(128, null, null, null, 2), '0.5 g');
      expect(enc(128, null, null, null, 3), '0.502 g');
      expect(enc('0.502'), '0.502 g');
      expect(enc('1.000', '0.000', '0.000'), '1.000 0.000 0.000 rg');
      expect(enc(255, 0, 0, <String, num>{'a': 0}), '1. 1. 1. rg');
      expect(enc(255, 0, 0, <String, num>{'a': 0.5}), '1. 0. 0. rg');
      expect(
          enc('1.000', '0.000', '0.000', '1.000'), '1.000 0.000 0.000 1.000 k');
      expect(enc(1.0, 0.0, 0.0, 1.0, 3), '1. 0. 0. 1. k');
      expect(enc(1.0, 0.0, 0.0, 1.0, 2), '1. 0. 0. 1. k');
      expect(enc(0.4, 0.2, 0.4, 0.1, 2), '0.4 0.2 0.4 0.1 k');
      expect(
        () => enc('invalid'),
        _throwsMessage(
            'Invalid color "invalid" passed to jsPDF.encodeColorString.'),
      );
    });

    test('jsPDF private function decodeColorString', () {
      expect(decodeColorString('1. 0. 0. rg'), '#ff0000');
      expect(decodeColorString('1. 0. 0. rg'), '#ff0000');
      expect(decodeColorString('1. 1. 0. RG'), '#ffff00');
      expect(decodeColorString('1. 1. 1. RG'), '#ffffff');
      expect(decodeColorString('0. 0. 1. rg'), '#0000ff');
      expect(decodeColorString('0.33 0.1 1. rg'), '#5419ff');
      expect(decodeColorString('0 g'), '#000000');
      expect(decodeColorString('0 G'), '#000000');
      expect(decodeColorString('0.39 G'), '#636363');
      expect(decodeColorString('1. G'), '#ffffff');
      expect(decodeColorString('0.32 0.67 0.1 0.32 k'), '#75399c');
      expect(decodeColorString('1. 0. 0. 0. K'), '#00ffff');
      expect(decodeColorString('1. 0. 1. 0. K'), '#00ff00');
    });

    test('jsPDF private function getDocumentProperty, setDocumentProperty', () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setDocumentProperty('title', 'Title');
      expect(doc.getDocumentProperty('title'), 'Title');

      expect(
          () => doc.setDocumentProperty('invalid', 'Title'),
          _throwsMessage(
              'Invalid arguments passed to jsPDF.setDocumentProperty'));
      expect(
          () => doc.getDocumentProperty('invalid'),
          _throwsMessage(
              'Invalid argument passed to jsPDF.getDocumentProperty'));
    });

    test('jsPDF private function getDocumentProperties, setDocumentProperties',
        () {
      final JsPdf doc = JsPdf(_fp2);
      doc.setDocumentProperties(<String, String>{'title': 'Title'});
      expect(doc.getDocumentProperty('title'), 'Title');

      expect(doc.getDocumentProperties(), <String, String>{
        'title': 'Title',
        'subject': '',
        'author': '',
        'keywords': '',
        'creator': '',
      });
    });

    test('jsPDF private function isValidStyle', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.isValidStyle('F'), true);
      expect(doc.isValidStyle('S'), true);
      expect(doc.isValidStyle('DF'), true);
      expect(doc.isValidStyle('X'), false);
    });

    test('jsPDF private function getStyle', () {
      final JsPdf doc = JsPdf(_fp2);
      expect(doc.getStyle('F'), 'f');
      expect(doc.getStyle('X'), 'S');
      expect(doc.getStyle('S'), 'S');
      expect(doc.getStyle('FD'), 'B');
      expect(doc.getStyle('DF'), 'B');
      expect(doc.getStyle('f'), 'f');
      expect(doc.getStyle('f*'), 'f*');
      expect(doc.getStyle('B'), 'B');
      expect(doc.getStyle('B*'), 'B*');
    });

    test('jsPDF private function lines', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 3));
      const List<List<num>> segments = <List<num>>[
        <num>[2, 2],
        <num>[-2, 2],
        <num>[1, 1, 2, 2, 3, 3],
        <num>[2, 1],
      ];
      const List<String> path = <String>[
        '600.945 530.079 m',
        '606.614 524.41 l',
        '600.945 518.74 l',
        '603.78 515.906 606.614 513.071 609.449 510.236 c',
        '615.118 507.402 l',
      ];

      List<String> writeArray = _capture(doc);
      doc.lines(segments, 212, 110);
      expect(writeArray, <String>[...path, 'S']);

      // JS also accepts the old header lines(x, y, lines, scale), which
      // Dart's typed signature cannot express.

      writeArray = _capture(doc);
      doc.lines(segments, 212, 110, <num>[1, 1]);
      expect(writeArray, <String>[...path, 'S']);

      writeArray = _capture(doc);
      doc.lines(segments, 212, 110, <num>[1, 1], 'F');
      expect(writeArray, <String>[...path, 'f']);
      expect(() => doc.lines(segments, 212, 110), returnsNormally);

      writeArray = _capture(doc);
      doc.lines(segments, 212, 110, <num>[1, 1], '');
      expect(writeArray, path);
      expect(() => doc.lines(segments, 212, 110), returnsNormally);

      expect(() => doc.lines(segments, 212, 110, <num>[1, 1]), returnsNormally);
      expect(() => doc.lines(segments, 212, 110, <num>[1, 1], 'F'),
          returnsNormally);
      expect(() => doc.lines(segments, 212, 110, <num>[1, 1], 'F', false),
          returnsNormally);

      // JS: lines "invalid", scale "invalid" and closed "invalid" are type
      // errors in Dart; x/y "invalid" are NaN in JS.
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.lines');
      expect(
          () => doc.lines(segments, double.nan, 110, <num>[1, 1], 'F', false),
          invalid);
      expect(
          () => doc.lines(segments, 212, double.nan, <num>[1, 1], 'F', false),
          invalid);
      expect(() => doc.lines(segments, 212, 110, <num>[1, 1], 'invalid', false),
          invalid);
    });

    test('jsPDF private function line', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.line');
      expect(() => doc.line(1, 2, 3, 4), returnsNormally);
      expect(() => doc.line(double.nan, 2, 3, 4), invalid);
      expect(() => doc.line(1, double.nan, 3, 4), invalid);
      expect(() => doc.line(1, 2, double.nan, 4), invalid);
      expect(() => doc.line(1, 2, 3, double.nan), invalid);
    });

    test('jsPDF private function triangle', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.triangle');
      const double nan = double.nan;
      expect(() => doc.triangle(1, 2, 3, 4, 5, 6, 'F'), returnsNormally);
      expect(() => doc.triangle(nan, 2, 3, 4, 5, 6, 'F'), invalid);
      expect(() => doc.triangle(1, nan, 3, 4, 5, 6, 'F'), invalid);
      expect(() => doc.triangle(1, 2, nan, 4, 5, 6, 'F'), invalid);
      expect(() => doc.triangle(1, 2, 3, nan, 5, 6, 'F'), invalid);
      expect(() => doc.triangle(1, 2, 3, 4, nan, 6, 'F'), invalid);
      expect(() => doc.triangle(1, 2, 3, 4, 5, nan, 'F'), invalid);
      expect(() => doc.triangle(1, 2, 3, 4, 5, 6, 'invalid'), invalid);

      expect(doc.triangle(1, 2, 3, 4, 5, 6, 'F'), same(doc));
    });

    test('jsPDF private function roundedRect', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.roundedRect');
      const double nan = double.nan;
      expect(() => doc.roundedRect(1, 2, 3, 4, 5, 6, 'F'), returnsNormally);
      expect(() => doc.roundedRect(nan, 2, 3, 4, 5, 6, 'F'), invalid);
      expect(() => doc.roundedRect(1, nan, 3, 4, 5, 6, 'F'), invalid);
      expect(() => doc.roundedRect(1, 2, nan, 4, 5, 6, 'F'), invalid);
      expect(() => doc.roundedRect(1, 2, 3, nan, 5, 6, 'F'), invalid);
      expect(() => doc.roundedRect(1, 2, 3, 4, nan, 6, 'F'), invalid);
      expect(() => doc.roundedRect(1, 2, 3, 4, 5, nan, 'F'), invalid);
      expect(() => doc.roundedRect(1, 2, 3, 4, 5, 6, 'undefined'), invalid);

      expect(doc.roundedRect(1, 2, 3, 4, 5, 6, 'F'), same(doc));
    });

    test('jsPDF private function ellipse', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.ellipse');
      const double nan = double.nan;
      expect(() => doc.ellipse(1, 2, 3, 4, 'F'), returnsNormally);
      expect(() => doc.ellipse(nan, 2, 3, 4, 'F'), invalid);
      expect(() => doc.ellipse(1, nan, 3, 4, 'F'), invalid);
      expect(() => doc.ellipse(1, 2, nan, 4, 'F'), invalid);
      expect(() => doc.ellipse(1, 2, 3, nan, 'F'), invalid);
      expect(() => doc.ellipse(1, 2, 3, 4, 'undefined'), invalid);

      expect(doc.ellipse(1, 2, 3, 4, 'F'), same(doc));

      const List<String> path = <String>[
        '11.34 836.22 m',
        '11.34 842.48 7.53 847.56 2.83 847.56 c',
        '-1.86 847.56 -5.67 842.48 -5.67 836.22 c',
        '-5.67 829.96 -1.86 824.88 2.83 824.88 c',
        '7.53 824.88 11.34 829.96 11.34 836.22 c',
      ];
      List<String> writeArray = _capture(doc);
      doc.ellipse(1, 2, 3, 4, '');
      expect(writeArray, path);

      writeArray = _capture(doc);
      doc.ellipse(1, 2, 3, 4, 'F');
      expect(writeArray, <String>[...path, 'f']);
    });

    test('jsPDF private function rect', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.rect');
      const double nan = double.nan;

      List<String> writeArray = _capture(doc);
      doc.rect(1, 2, 3, 4, 'F');
      expect(writeArray, <String>['2.83 836.22 8.5 -11.34 re', 'f']);

      writeArray = _capture(doc);
      doc.rect(1, 2, 3, 4, '');
      expect(writeArray, <String>['2.83 836.22 8.5 -11.34 re']);

      expect(() => doc.rect(1, 2, 3, 4, 'F'), returnsNormally);
      expect(() => doc.rect(nan, 2, 3, 4, 'F'), invalid);
      expect(() => doc.rect(1, nan, 3, 4, 'F'), invalid);
      expect(() => doc.rect(1, 2, nan, 4, 'F'), invalid);
      expect(() => doc.rect(1, 2, 3, nan, 'F'), invalid);
      expect(() => doc.rect(1, 2, 3, 4, 'invalid'), invalid);

      writeArray = _capture(doc);
      doc.rect(1, 2, 3, 4, 'F');
      expect(writeArray, <String>['2.83 836.22 8.5 -11.34 re', 'f']);

      expect(doc.rect(1, 2, 3, 4, 'F'), same(doc));
    });

    test('jsPDF private function circle', () {
      final JsPdf doc = JsPdf(_fp2);
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.circle');
      const double nan = double.nan;
      expect(() => doc.circle(1, 2, 3, 'F'), returnsNormally);
      expect(() => doc.circle(nan, 2, 3, 'F'), invalid);
      expect(() => doc.circle(1, nan, 3, 'F'), invalid);
      expect(() => doc.circle(1, 2, nan, 'F'), invalid);
      expect(() => doc.circle(1, 2, 3, 'undefined'), invalid);

      expect(doc.circle(1, 2, 3, 'F'), same(doc));
    });

    test('jsPDF private function clip', () {
      JsPdf doc = JsPdf(_fp2);
      List<String> writeArray = _capture(doc);
      doc.clip('evenodd');
      expect(writeArray, <String>['W*']);

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.clip();
      expect(writeArray, <String>['W']);
    });

    test('jsPDF private function discardPath', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.discardPath();
      expect(writeArray, <String>['n']);
    });

    test('jsPDF private function text', () {
      JsPdf doc = JsPdf(_fp2);
      List<String> writeArray;
      final Matcher invalid =
          _throwsMessage('Invalid arguments passed to jsPDF.text');

      expect(() => doc.text('valid', 10, 10), returnsNormally);
      expect(() => doc.text(null, 10, 10), invalid);
      // JS: text("valid", undefined | "invalid", ...) - NaN in Dart; the
      // calls with missing coordinates do not compile in Dart.
      expect(() => doc.text('valid', double.nan, 10), invalid);
      expect(() => doc.text('valid', 10, double.nan), invalid);

      // check for latest method header (text, x, y, options);
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10);
      expect(writeArray, <String>[_testBlock()]);

      // check for old method header (x, y, text): not expressible with the
      // typed Dart signature; it is the same call as above.

      // check for latest method header (text, x, y, options); text is Array
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text(<String>['This is a test.'], 10, 10);
      expect(writeArray, <String>[_testBlock()]);

      // multiline
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a line\nbreak', 10, 10);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '28.35 813.54 Td',
          '(This is a line) Tj',
          'T* (break) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for angle-functionality;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, angle: 10);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '0.98 0.17 -0.17 0.98 28.35 813.54 Tm',
          '(This is a test.) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for charSpace-functionality;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, charSpace: 10);
      expect(writeArray, <String>[
        _testBlock(<String>['28.35 Tc']),
      ]);

      // check for R2L-functionality;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, r2l: true);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '28.35 813.54 Td',
          '(.tset a si sihT) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for renderingMode-functionality
      const List<List<Object>> renderingModes = <List<Object>>[
        <Object>['fill', 0],
        <Object>[0, 0],
        <Object>[false, 0],
        <Object>['stroke', 1],
        <Object>[1, 1],
        <Object>[true, 1],
        <Object>['fillThenStroke', 2],
        <Object>[2, 2],
        <Object>['invisible', 3],
        <Object>[3, 3],
        <Object>['fillAndAddForClipping', 4],
        <Object>[4, 4],
        <Object>['strokeAndAddPathForClipping', 5],
        <Object>[5, 5],
        <Object>['fillThenStrokeAndAddToPathForClipping', 6],
        <Object>[6, 6],
        <Object>['addToPathForClipping', 7],
        <Object>[7, 7],
      ];
      for (final List<Object> mode in renderingModes) {
        doc = JsPdf(_fp2);
        writeArray = _capture(doc);
        doc.text('This is a test.', 10, 10, renderingMode: mode[0]);
        expect(
            writeArray,
            <String>[
              _testBlock(<String>['${mode[1]} Tr']),
            ],
            reason: 'renderingMode: ${mode[0]}');
      }

      // check for renderingMode-functionality - reset on second call;
      doc = JsPdf(_fp2);
      doc.text('This is a test.', 10, 10,
          renderingMode: 'addToPathForClipping');
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10);
      expect(writeArray, <String>[
        _testBlock(<String>['0 Tr']),
      ]);

      // check for align-functionality - right;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 200, 10, align: 'right');
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '472.85 813.54 Td',
          '(This is a test.) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for align-functionality - center;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 200, 10, align: 'center');
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '519.89 813.54 Td',
          '(This is a test.) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for align-functionality - justify;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, align: 'justify', maxWidth: 30);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '12.84 Tw',
          '28.35 813.54 Td',
          '(This is a) Tj',
          '0 Tw',
          '0. -18.4 Td',
          '(test.) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for align-functionality - throw Error;
      expect(
        () => doc.text('This is a test.', 200, 10, align: 'invalid'),
        _throwsMessage('Unrecognized alignment option, use "left", "center", '
            '"right" or "justify".'),
      );

      // check for maxWidth-functionality - too wide;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, maxWidth: 600);
      expect(writeArray, <String>[_testBlock()]);

      // check for maxWidth-functionality - has to split;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.', 10, 10, maxWidth: 30);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '28.35 813.54 Td',
          '(This is a) Tj',
          'T* (test.) Tj',
          'ET',
        ].join('\n'),
      ]);

      // check for maxWidth-functionality - has to split, preserving
      // multiline;
      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.text('This is a test.\nThis is a test too.', 10, 10, maxWidth: 30);
      expect(writeArray, <String>[
        <String>[
          'BT',
          '/F1 16 Tf',
          '18.4 TL',
          '0 g',
          '28.35 813.54 Td',
          '(This is a) Tj',
          'T* (test.) Tj',
          'T* (This is a) Tj',
          'T* (test too.) Tj',
          'ET',
        ].join('\n'),
      ]);
    });

    test('jsPDF test text with line height', () {
      final JsPdf doc1 = JsPdf();
      final List<String> writeArray1 = _capture(doc1);
      doc1.setLineHeightFactor(1.5);
      doc1.text('Some text', 10, 10, baseline: 'middle');

      final JsPdf doc2 = JsPdf();
      final List<String> writeArray2 = _capture(doc2);
      doc2.text('Some text', 10, 10, lineHeightFactor: 1.5, baseline: 'middle');

      expect(writeArray1, writeArray2);
    });

    test('jsPDF private function setLineCap', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.setLineCap('miter');
      expect(writeArray, <String>['0 J']);
      expect(
        () => doc.setLineCap('invalid'),
        _throwsMessage("Line cap style of 'invalid' is not recognized. See or "
            'extend .CapJoinStyles property for valid styles'),
      );
    });

    test('jsPDF private function setLineJoin', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.setLineJoin('butt');
      expect(writeArray, <String>['0 j']);
      expect(
        () => doc.setLineJoin('invalid'),
        _throwsMessage("Line join style of 'invalid' is not recognized. See "
            'or extend .CapJoinStyles property for valid styles'),
      );
    });

    test('jsPDF private function setLineMiterLimit', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.setLineMiterLimit(1);
      expect(writeArray, <String>['2.83 M']);
      expect(() => doc.setLineMiterLimit(double.nan),
          _throwsMessage('Invalid argument passed to jsPDF.setLineMiterLimit'));
    });

    test('jsPDF private function putHeader', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.internal.putHeader();
      expect(writeArray, <String>['%PDF-1.3', '%ºß¬à']);
    });

    test('jsPDF private function putCatalog', () {
      // JS putCatalog({rootDictionaryObjId: 1}) reads the document's
      // display modes; the Dart builder receives them explicitly.
      List<String> catalog(void Function(JsPdf doc) setup) {
        final JsPdf doc = JsPdf(_fp2);
        setup(doc);
        final List<String> writeArray = _capture(doc);
        doc.internal.putCatalog(
          zoomMode: doc.getZoomMode()?.toString(),
          layoutMode: doc.getLayoutMode(),
          pageMode: doc.getPageMode(),
        );
        return writeArray;
      }

      List<String> expected(String openAction, String pageLayout,
              [String? pageMode]) =>
          <String>[
            '3 0 obj',
            '<<',
            '/Type /Catalog',
            '/Pages 1 0 R',
            '/OpenAction [3 0 R $openAction]',
            '/PageLayout $pageLayout',
            if (pageMode != null) '/PageMode $pageMode',
            '>>',
            'endobj',
          ];

      // putCatalog, default Values
      expect(catalog((_) {}), expected('/FitH null', '/OneColumn'));

      // putCatalog zoomModes
      expect(catalog((JsPdf d) => d.setZoomMode(2)),
          expected('/XYZ null null 2.', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setZoomMode('200%')),
          expected('/XYZ null null 2.', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setZoomMode('fullwidth')),
          expected('/FitH null', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setZoomMode('fullheight')),
          expected('/FitV null', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setZoomMode('fullpage')),
          expected('/Fit', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setZoomMode('original')),
          expected('/XYZ null null 1', '/OneColumn'));

      // putCatalog layoutModes
      expect(catalog((JsPdf d) => d.setLayoutMode('continuous')),
          expected('/FitH null', '/OneColumn'));
      expect(catalog((JsPdf d) => d.setLayoutMode('single')),
          expected('/FitH null', '/SinglePage'));
      expect(catalog((JsPdf d) => d.setLayoutMode('twoleft')),
          expected('/FitH null', '/TwoColumnLeft'));
      expect(catalog((JsPdf d) => d.setLayoutMode('two')),
          expected('/FitH null', '/TwoColumnLeft'));
      expect(catalog((JsPdf d) => d.setLayoutMode('tworight')),
          expected('/FitH null', '/TwoColumnRight'));

      // putCatalog pageModes
      expect(catalog((JsPdf d) => d.setPageMode('UseNone')),
          expected('/FitH null', '/OneColumn', '/UseNone'));
      expect(catalog((JsPdf d) => d.setPageMode('UseOutlines')),
          expected('/FitH null', '/OneColumn', '/UseOutlines'));
      expect(catalog((JsPdf d) => d.setPageMode('UseThumbs')),
          expected('/FitH null', '/OneColumn', '/UseThumbs'));
      expect(catalog((JsPdf d) => d.setPageMode('FullScreen')),
          expected('/FitH null', '/OneColumn', '/FullScreen'));
    });

    test('jsPDF private function putInfo', () {
      // JS putInfo() reads the document state; the Dart builder receives
      // the document properties and the creation date explicitly.
      JsPdf doc = JsPdf(_fp2);
      List<String> writeArray = _capture(doc);
      const String pdfDateString = "D:19871210000000+00'00'";
      doc.setCreationDate(pdfDateString);
      doc.internal.putInfo(
        documentProperties: doc.getDocumentProperties(),
        creationDate: doc.getCreationDate() as String,
      );
      expect(writeArray, <String>[
        '3 0 obj',
        '<<',
        '/Producer (jsPDF ${JsPdf.version})',
        "/CreationDate (D:19871210000000+00'00')",
        '>>',
        'endobj',
      ]);

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.setCreationDate(pdfDateString);
      doc.setDocumentProperties(<String, String>{
        'title': 'Title',
        'subject': 'Subject',
        'author': 'Author X',
        'keywords': 'Keyword1, Keyword2',
        'creator': 'Creator',
      });
      doc.internal.putInfo(
        documentProperties: doc.getDocumentProperties(),
        creationDate: doc.getCreationDate() as String,
      );
      expect(writeArray, <String>[
        '3 0 obj',
        '<<',
        '/Producer (jsPDF ${JsPdf.version})',
        '/Title (Title)',
        '/Subject (Subject)',
        '/Author (Author X)',
        '/Keywords (Keyword1, Keyword2)',
        '/Creator (Creator)',
        "/CreationDate (D:19871210000000+00'00')",
        '>>',
        'endobj',
      ]);
    });

    test('jsPDF private function putTrailer', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.internal.putTrailer(fileId: doc.getFileId());
      expect(writeArray, <String>[
        'trailer',
        '<<',
        '/Size 3',
        '/Root 2 0 R',
        '/Info 1 0 R',
        '/ID [ <0000000000000000000000000BADFACE> '
            '<0000000000000000000000000BADFACE> ]',
        '>>',
      ]);
    });

    test('jsPDF private function putXRef', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.internal.putXRef();
      expect(writeArray, <String>[
        'xref',
        '0 3',
        '0000000000 65535 f ',
        '0000000040 00000 n ',
        '0000000060 00000 n ',
      ]);
    });

    test('jsPDF private function putStream', () {
      JsPdf doc = JsPdf(_fp2);
      List<String> writeArray = _capture(doc);
      doc.internal.putStream(
        data: 'someData',
        filters: <String>[],
        alreadyAppliedFilters: <String>[],
      );
      expect(writeArray, <String>[
        '<<',
        '/Length 8',
        '>>',
        'stream',
        'someData',
        'endstream',
      ]);

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal.putStream(
        data: 'someData',
        filters: <String>[],
        alreadyAppliedFilters: <String>[],
        addLength1: true,
      );
      expect(writeArray, <String>[
        '<<',
        '/Length 8',
        '/Length1 8',
        '>>',
        'stream',
        'someData',
        'endstream',
      ]);

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal.putStream(
        data: 'someData',
        filters: <String>[],
        alreadyAppliedFilters: <String>['/FlateDecode', '/SomeFilter'],
      );
      expect(writeArray, <String>[
        '<<',
        '/Length 8',
        '/Filter [/FlateDecode /SomeFilter]',
        '>>',
        'stream',
        'someData',
        'endstream',
      ]);

      // JS also accepts alreadyAppliedFilters as a single string
      // ("/FlateDecode /SomeFilter"); Dart's parameter is a List<String>.

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal.putStream();
      expect(writeArray, <String>['<<', '>>']);

      final Uint8List expected = _bufferFromString(<String>[
        '<<',
        '/Length 18',
        '/Filter /FlateDecode',
        '>>',
        'stream',
        'x\u009C+.)JMÌuI,I\u0004\u0000\u0016Ò\u0004\u0007',
        'endstream',
      ].join('\n'));

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal
          .putStream(data: 'streamData', filters: <String>['FlateEncode']);
      expect(_bufferFromString(writeArray.join('\n')), expected);

      // JS `filters: true` is shorthand for `filters: ["FlateEncode"]`
      // (asserted above); Dart's parameter is a List<String>.

      doc = JsPdf(_fp2);
      writeArray = _capture(doc);
      doc.internal.putStream(
        data: 'x\u009C+.)JMÌuI,I\u0004\u0000\u0016Ò\u0004\u0007',
        alreadyAppliedFilters: <String>['/FlateDecode'],
      );
      expect(_bufferFromString(writeArray.join('\n')), expected);
    });

    test('jsPDF public function comment', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.comment('test');
      // jsPDF writes '#test', which is not valid PDF syntax; the port writes
      // a real PDF comment.
      expect(writeArray, <String>['%test']);
    });

    test('jsPDF private function putPage', () {
      // JS putPage receives a page object; the Dart builder emits page
      // [pageNumber] from its own page list, so the same page is set up in
      // the document first.
      final JsPdf doc = JsPdf(_fp2);
      final PageContext context = doc.getPageInfo(1).pageContext
        ..objId = 3
        ..contentsObjId = 4;
      expect(context.mediaBox.topRightX, 595.28);
      expect(context.mediaBox.topRightY, 841.89);
      doc.internal.pages[1]
        ..clear()
        ..add('streamData');
      final List<String> writeArray = _capture(doc);
      doc.internal.putPage(1);

      expect(writeArray, <String>[
        '3 0 obj',
        '<</Type /Page',
        '/Parent 1 0 R',
        '/Resources 2 0 R',
        '/MediaBox [0 0 595.28 841.89]',
        '/Contents 4 0 R',
        '>>',
        'endobj',
        '4 0 obj',
        '<<',
        '/Length 10',
        '>>',
        'stream',
        'streamData',
        'endstream',
        'endobj',
      ]);
    });

    test('jsPDF private function buildDocument', () {
      final JsPdf doc = JsPdf(_fp2);
      final List<String> writeArray = _capture(doc);
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");
      // JS buildDocument() is reached through output() in Dart.
      doc.output();
      expect(writeArray, _expectedDocument);
    });

    test('jsPdf public function beginFormObject, endFormObject', () {
      final JsPdf doc = JsPdf();
      final PageContext startContext = doc.getCurrentPageInfo().pageContext;
      doc.beginFormObject(0, 0, 100, 100, PdfMatrix(1, 0, 0, 1, 0, 0));
      expect(doc.getCurrentPageInfo().pageContext, isNot(same(startContext)));
      doc.endFormObject('testFormObject');
      expect(doc.getCurrentPageInfo().pageContext, same(startContext));

      // Adding a form object with the same id twice should keep stack intact
      doc.beginFormObject(0, 0, 100, 100, PdfMatrix(1, 0, 0, 1, 0, 0));
      expect(doc.getCurrentPageInfo().pageContext, isNot(same(startContext)));
      doc.endFormObject('testFormObject');
      expect(doc.getCurrentPageInfo().pageContext, same(startContext));
    });
  });
}
