import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// 8x8 RGB PNG (red/blue squares on white).
final Uint8List _tilePng = base64.decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAH0lEQVQI12P8z4AE/iN4TAw4'
    'AOkSLMjmMjJSYhROCQACrQUP+9P6sQAAAABJRU5ErkJggg==');

JsPdf _doc([double width = 120, double height = 120]) =>
    JsPdf(JsPdfOptions(unit: 'pt', format: <double>[width, height]));

/// Returns the body of object [id] in [output].
String _object(String output, int id) {
  final RegExpMatch? match =
      RegExp('(?:^|\\n)$id 0 obj\\n([\\s\\S]*?)\\nendobj').firstMatch(output);
  expect(match, isNotNull, reason: 'object $id not found');
  return match!.group(1)!;
}

/// Object number of resource [name] in [category] of the resource dict.
int _resourceId(String output, String category, String name) {
  final RegExpMatch? dict =
      RegExp('/$category <<\\n([\\s\\S]*?)\\n>>').firstMatch(output);
  expect(dict, isNotNull, reason: '/$category dictionary missing');
  final RegExpMatch? entry =
      RegExp('/$name (\\d+) 0 R').firstMatch(dict!.group(1)!);
  expect(entry, isNotNull, reason: '/$name missing in /$category');
  return int.parse(entry!.group(1)!);
}

final RegExp _layer = RegExp(r'^q (?:/(C2dMk\d+) gs )?/(C2dX\d+) Do Q$');

/// Role of a form: `D` (blue destination), `S` (red source) or the group
/// marker `G`.
String _role(String form) {
  if (RegExp(r'/C2dBM\d+ gs /C2dX\d+ Do').hasMatch(form)) return 'G';
  if (form.contains('0 0 1 rg') || form.contains('0. 0. 1. rg')) return 'D';
  if (form.contains('1 0 0 rg')) return 'S';
  return '?';
}

/// Decodes the soft mask ExtGState [body] as `kind(role)`.
String _maskOf(String output, String body) {
  final RegExpMatch m = RegExp(
          r'/SMask << /Type /Mask /S /(\w+) /G (\d+) 0 R(?: /TR << [^>]*/N (\d+) >>)? >>')
      .firstMatch(body)!;
  final String kind = switch (m.group(3)) {
    null => m.group(1) == 'Luminosity' ? 'lum' : 'alpha',
    '1' => 'inverse',
    _ => 'step',
  };
  final String form = _object(output, int.parse(m.group(2)!));
  return '$kind(${m.group(1) == 'Luminosity' ? 'gray' : _role(form)})';
}

/// Composition layers emitted on [page], e.g. `['D|step(S)', 'S|alpha(D)']`.
List<String> _layers(JsPdf pdf, [int page = 1]) {
  final String out = pdf.output() as String;
  final List<String> result = <String>[];
  for (final String line in pdf.internal.pages[page]) {
    final RegExpMatch? m = _layer.firstMatch(line);
    if (m == null) continue;
    final String form = _object(out, _resourceId(out, 'XObject', m.group(2)!));
    final String? mask = m.group(1);
    result.add(mask == null
        ? _role(form)
        : '${_role(form)}|'
            '${_maskOf(out, _object(out, _resourceId(out, 'ExtGState', mask)))}');
  }
  return result;
}

/// MDN example: blue square (destination), red circle (source).
JsPdf _mdn(String operation, {void Function(Context2D ctx)? beforeSource}) {
  final JsPdf pdf = _doc();
  final Context2D ctx = pdf.context2d
    ..fillStyle = 'blue'
    ..fillRect(10, 10, 50, 50);
  beforeSource?.call(ctx);
  ctx
    ..globalCompositeOperation = operation
    ..fillStyle = 'red'
    ..beginPath()
    ..arc(50, 50, 30, 0, 2 * pi)
    ..fill();
  return pdf;
}

void main() {
  group('Porter-Duff compositing', () {
    test('source-over and blend modes stay plain vector operators', () {
      final JsPdf pdf = _mdn('source-over');
      pdf.context2d
        ..globalCompositeOperation = 'multiply'
        ..fillRect(0, 0, 5, 5);
      final String content = pdf.internal.pages[1].join('\n');
      // Plain operations are written like jsPDF (setters write the colors).
      expect(content, contains('0. 0. 1. rg'));
      expect(content, contains('1. 0. 0. rg'));
      expect(content, isNot(contains('C2dX')));
      expect(content, isNot(contains('C2dMk')));
    });

    const Map<String, List<String>> expected = <String, List<String>>{
      'copy': <String>['S'],
      'source-in': <String>['S|alpha(D)'],
      'source-out': <String>['S|inverse(D)'],
      'source-atop': <String>['D|step(S)', 'S|alpha(D)'],
      'destination-over': <String>['S', 'D'],
      'destination-in': <String>['D|alpha(S)'],
      'destination-out': <String>['D|inverse(S)'],
      'destination-atop': <String>['S|step(D)', 'D|alpha(S)'],
      'xor': <String>['D|inverse(S)', 'S|inverse(D)'],
      'lighter': <String>['G'],
    };
    for (final MapEntry<String, List<String>> entry in expected.entries) {
      test('${entry.key} paints ${entry.value.join(', ')}', () {
        final JsPdf pdf = _mdn(entry.key);
        expect(_layers(pdf), entry.value);
        // The captured content left the page (only its graphics state is
        // replayed after the composition).
        final String content = pdf.internal.pages[1].join('\n');
        expect(content, isNot(contains(' f\n')));
        expect(content, isNot(contains('1 0 0 rg')));
      });
    }

    test('forms are transparency groups on the shared resources', () {
      final JsPdf pdf = _mdn('source-atop');
      final String out = pdf.output() as String;
      final List<RegExpMatch> forms =
          RegExp(r'/(C2dX\d+) (\d+) 0 R').allMatches(out).toList();
      expect(forms, hasLength(2));
      final int resources = pdf.internal.resourceDictionaryObjId;
      for (final RegExpMatch form in forms) {
        final String body = _object(out, int.parse(form.group(2)!));
        expect(body, contains('/Type /XObject'));
        expect(body, contains('/Subtype /Form'));
        expect(body, contains('/BBox [0 0 120 120]'));
        expect(body,
            contains('/Group << /Type /Group /S /Transparency /I true >>'));
        expect(body, contains('/Resources $resources 0 R'));
      }
      // Step transfer function of the atop operator.
      expect(
          out,
          contains('/TR << /FunctionType 2 /Domain [0 1] /C0 [1] /C1 [0] '
              '/N 1000 >>'));
    });

    test(
        'lighter screens the source over the destination in an isolated '
        'group', () {
      final JsPdf pdf = _mdn('lighter');
      final String out = pdf.output() as String;
      final RegExpMatch layer = _layer.firstMatch(pdf.internal.pages[1].first)!;
      final String group =
          _object(out, _resourceId(out, 'XObject', layer.group(2)!));
      expect(group, contains('/I true'));
      expect(group, contains('0. 0. 1. rg'));
      final RegExpMatch screen =
          RegExp(r'q /(C2dBM\d+) gs /(C2dX\d+) Do Q').firstMatch(group)!;
      expect(_object(out, _resourceId(out, 'ExtGState', screen.group(1)!)),
          contains('/BM /Screen'));
      expect(_role(_object(out, _resourceId(out, 'XObject', screen.group(2)!))),
          'S');
    });

    test('the source form keeps alpha, clip and paint of the operation', () {
      final JsPdf pdf = _mdn('source-in', beforeSource: (Context2D ctx) {
        ctx
          ..globalAlpha = 0.5
          ..beginPath()
          ..rect(0, 0, 55, 100)
          ..clip();
      });
      final String out = pdf.output() as String;
      final String source = RegExp(r'/C2dX\d+ (\d+) 0 R')
          .allMatches(out)
          .map((RegExpMatch m) => _object(out, int.parse(m.group(1)!)))
          .firstWhere((String body) => body.contains('1 0 0 rg'));
      expect(
          source,
          contains('0 120 m\n55 120 l\n55 20 l\n0 20 l\n0 120 l\n55 120 l\n'
              '0 120 l\nW n'));
      expect(source, contains('/GS1 gs'));
      expect(out, contains('/ca 0.5'));
    });

    group('clipping region', () {
      void clip(Context2D ctx) => ctx
        ..beginPath()
        ..rect(0, 0, 55, 100)
        ..clip();

      test('operators clearing the destination keep it outside the clip', () {
        for (final String op in <String>['copy', 'source-in', 'source-out']) {
          final JsPdf pdf = _mdn(op, beforeSource: clip);
          final List<String> layers = _layers(pdf);
          expect(layers.first, 'D|lum(gray)', reason: op);
          final String out = pdf.output() as String;
          final RegExpMatch first =
              _layer.firstMatch(pdf.internal.pages[1].first)!;
          final String gs =
              _object(out, _resourceId(out, 'ExtGState', first.group(1)!));
          final String mask = _object(out,
              int.parse(RegExp(r'/G (\d+) 0 R').firstMatch(gs)!.group(1)!));
          expect(mask, contains('/CS /DeviceGray'));
          // White page, black inside the clip: luminosity = 1 − clip.
          expect(
              mask,
              contains('1 g\n0 0 120 120 re f\nq\n'
                  '0 120 m\n55 120 l\n55 20 l\n0 20 l\n0 120 l\n55 120 l\n'
                  '0 120 l\nW n\n'
                  '0 g\n0 0 120 120 re f\nQ'));
        }
      });

      test('destination-in keeps D outside the clip and masks it inside', () {
        final JsPdf pdf = _mdn('destination-in', beforeSource: clip);
        expect(_layers(pdf), <String>['D|lum(gray)']);
        final String out = pdf.output() as String;
        // The clip mask paints white through the alpha of S inside the clip.
        expect(
            RegExp(r'W n\n0 g\n0 0 120 120 re f\nq /C2dMk\d+ gs 1 g '
                    r'0 0 120 120 re f Q\nQ')
                .hasMatch(out),
            isTrue);
      });

      test('operators keeping D where S is transparent need no clip mask', () {
        for (final String op in <String>[
          'source-atop',
          'destination-out',
          'destination-over',
          'xor',
        ]) {
          final JsPdf pdf = _mdn(op, beforeSource: clip);
          expect(_layers(pdf), expected[op], reason: op);
        }
      });
    });

    test('a transparent destination needs no capture', () {
      final JsPdf kept = _doc();
      kept.context2d
        ..globalCompositeOperation = 'copy'
        ..fillStyle = 'red'
        ..fillRect(10, 10, 20, 20);
      expect(kept.internal.pages[1].join('\n'), contains('1 0 0 rg'));
      expect(kept.internal.pages[1].join('\n'), isNot(contains('C2dX')));

      final JsPdf dropped = _doc();
      dropped.context2d
        ..globalCompositeOperation = 'source-in'
        ..fillStyle = 'red'
        ..fillRect(10, 10, 20, 20);
      // Only the fill color written by the fillStyle setter remains.
      expect(dropped.internal.pages[1].join('\n'), isNot(contains('1 0 0 rg')));
      expect(dropped.internal.pages[1].join('\n'), isNot(contains(' f\n')));
    });

    test('plain JsPdf content is captured and its state is replayed', () {
      final JsPdf pdf = _doc()
        ..setFillColor(0, 0, 255)
        ..setDrawColor(0, 128, 0)
        ..setLineWidth(3)
        ..rect(10, 10, 50, 50, 'F');
      pdf.context2d
        ..globalCompositeOperation = 'destination-out'
        ..beginPath()
        ..arc(60, 60, 20, 0, 2 * pi)
        ..fill();
      final List<String> page = pdf.internal.pages[1];
      expect(page.first, matches(_layer));
      // Color, line width and stroke color set before the capture still
      // apply to content drawn after it.
      final String rest = page.skip(1).join('\n');
      expect(rest, contains('0. 0. 1. rg'));
      expect(rest, contains('3. w'));
      expect(rest, contains('0. 0.5 0. RG'));
      pdf.rect(70, 70, 10, 10, 'FD');
      expect(page.last, 'B');
      // The source form starts with the replayed state (blue fill color).
      expect(_layers(pdf), <String>['D|inverse(D)']);
    });

    test('clipping paths written on the page are replayed after', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..beginPath()
        ..rect(0, 0, 55, 100)
        ..clip()
        ..fillStyle = 'blue'
        ..fillRect(10, 10, 50, 50)
        ..globalCompositeOperation = 'destination-out'
        ..fillRect(20, 20, 10, 10);
      final List<String> page = pdf.internal.pages[1];
      expect(page.first, matches(_layer));
      // The jsPDF clip (`W n` on the page) still clips later content.
      expect(
          page.skip(1).join('\n'),
          contains('0. 120. m\n55. 120. l\n55. 20. l\n0. 20. l\n0. 120. l\n'
              '55. 120. l\n0. 120. l\nW\nn'));
    });

    test('open q levels are balanced in the forms and reopened after', () {
      final JsPdf pdf = _doc()
        ..saveGraphicsState()
        ..setFillColor(0, 0, 255)
        ..rect(10, 10, 50, 50, 'F');
      pdf.context2d
        ..globalCompositeOperation = 'destination-out'
        ..fillRect(20, 20, 10, 10);
      final String out = pdf.output() as String;
      final String destination = RegExp(r'/C2dX\d+ (\d+) 0 R')
          .allMatches(out)
          .map((RegExpMatch m) => _object(out, int.parse(m.group(1)!)))
          .firstWhere((String body) => body.contains('0. 0. 1. rg'));
      expect(destination, endsWith('Q\nendstream'));
      final List<String> page = pdf.internal.pages[1];
      expect(
          page.sublist(1), <String>['0.200025 w', '0 G', 'q', '0. 0. 1. rg']);
      pdf.restoreGraphicsState();
      expect(page.last, 'Q');
    });

    test('repeated composites nest and track the destination alpha', () {
      final JsPdf pdf = _mdn('xor');
      pdf.context2d
        ..globalCompositeOperation = 'source-over'
        ..fillStyle = 'lime'
        ..fillRect(80, 80, 10, 10)
        ..globalCompositeOperation = 'source-in'
        ..fillStyle = 'red'
        ..fillRect(0, 0, 120, 120);
      final List<String> layers = _layers(pdf);
      // The second source is masked by a luminosity form tracking the alpha
      // of the first composition (no second reference to its content).
      expect(layers, <String>['S|lum(gray)']);
      final String out = pdf.output() as String;
      expect(out, contains('/BM /Difference'));
      // Linear structure: one destination form per capture.
      expect(RegExp(r'/S /Luminosity').allMatches(out).length,
          greaterThanOrEqualTo(1));
    });

    test('consecutive destination-out operations merge into one source', () {
      final JsPdf pdf = _mdn('destination-out');
      final List<String> before = List<String>.of(pdf.internal.pages[1]);
      pdf.context2d.fillRect(0, 0, 10, 10);
      pdf.context2d.fillRect(100, 100, 10, 10);
      final List<String> after = pdf.internal.pages[1];
      expect(after.first, same(before.first));
      final String out = pdf.output() as String;
      expect(RegExp(r'/C2dX\d+ \d+ 0 R').allMatches(out).length, 1);
      final String source = _object(
          out,
          int.parse(RegExp(r'/G (\d+) 0 R')
              .firstMatch(out.substring(out.indexOf('/SMask')))!
              .group(1)!));
      // Circle and both rectangles in the same source form.
      expect('1 0 0 rg'.allMatches(source).length, 3);
      expect(source, contains('0 120 m\n10 120 l'));
      expect(source, contains('100 20 m\n110 20 l'));
    });

    test('shadows are composited before the shape', () {
      final JsPdf pdf = _mdn('source-in', beforeSource: (Context2D ctx) {
        ctx
          ..shadowColor = 'black'
          ..shadowOffsetX = 5
          ..shadowOffsetY = 5;
      });
      // Shadow and shape are two captures: the last one masks the shape
      // by the alpha of the first composition.
      expect(_layers(pdf), <String>['S|lum(gray)']);
      expect(pdf.context2d.globalCompositeOperation, 'source-in');
    });

    test('text and images are composited too', () {
      final JsPdf pdf = _mdn('destination-over');
      pdf.context2d
        ..fillStyle = 'red'
        ..font = '20px Helvetica'
        ..fillText('Hi', 10, 100);
      final String out = pdf.output() as String;
      final List<String> layers = _layers(pdf);
      expect(layers, hasLength(2));
      final RegExpMatch first = _layer.firstMatch(pdf.internal.pages[1].first)!;
      expect(_object(out, _resourceId(out, 'XObject', first.group(2)!)),
          contains('(Hi) Tj'));

      final JsPdf image = _mdn('destination-in');
      image.context2d.drawImage(_tilePng, 0, 0, 40, 40);
      final RegExpMatch layer =
          _layer.firstMatch(image.internal.pages[1].first)!;
      final String imageOut = image.output() as String;
      final String gs = _object(
          imageOut, _resourceId(imageOut, 'ExtGState', layer.group(1)!));
      final String source = _object(imageOut,
          int.parse(RegExp(r'/G (\d+) 0 R').firstMatch(gs)!.group(1)!));
      expect(source, matches(RegExp(r'/I\d+ Do')));
    });

    test('autoPaging composites on the touched pages', () {
      final JsPdf pdf = _doc(100, 100)..addPage();
      pdf.setPage(1);
      final Context2D ctx = pdf.context2d..autoPaging = true;
      ctx
        ..fillStyle = 'blue'
        ..fillRect(10, 60, 60, 80)
        ..globalCompositeOperation = 'source-in'
        ..fillStyle = 'red'
        ..fillRect(40, 120, 50, 10);
      // Only page 2 is touched by the source.
      expect(pdf.internal.pages[1].join('\n'), contains('0. 0. 1. rg'));
      expect(pdf.internal.pages[2].first, matches(_layer));
      expect(_layers(pdf, 2), <String>['S|alpha(D)']);
    });

    test('output() is repeatable and composite forms are encrypted', () {
      JsPdf build({bool encrypt = false}) {
        final JsPdf pdf = JsPdf(JsPdfOptions(
          unit: 'pt',
          format: <double>[120, 120],
          encryption: encrypt
              ? const PdfEncryptionOptions(ownerPassword: 'owner')
              : null,
        ));
        pdf.context2d
          ..fillStyle = 'blue'
          ..fillRect(10, 10, 50, 50)
          ..globalCompositeOperation = 'xor'
          ..fillStyle = 'red'
          ..fillRect(30, 30, 50, 50);
        return pdf;
      }

      final JsPdf plain = build();
      final String first = plain.output() as String;
      expect(plain.output() as String, first);
      expect(first, contains('0. 0. 1. rg'));

      final String encrypted = build(encrypt: true).output() as String;
      expect(encrypted, contains('/Encrypt'));
      expect(encrypted, contains('/Subtype /Form'));
      expect(encrypted, isNot(contains('0. 0. 1. rg')));
      expect(encrypted, isNot(contains('1 0 0 rg')));
    });

    test('targets other than JsPdf fall back to plain operators', () {
      final _FakePdf fake = _FakePdf();
      Context2D(fake)
        ..fillRect(0, 0, 10, 10)
        ..globalCompositeOperation = 'xor'
        ..fillStyle = 'red'
        ..fillRect(5, 5, 10, 10);
      expect(fake.raw.join('\n'), contains('1 0 0 rg'));
    });

    test('alpha of consecutive blocks is always emitted', () {
      final JsPdf pdf = _doc();
      pdf.context2d
        ..globalAlpha = 0.5
        ..fillRect(0, 0, 10, 10)
        ..fillRect(20, 0, 10, 10);
      expect(
          RegExp(r'/GS\d+ gs')
              .allMatches(pdf.internal.pages[1].join('\n'))
              .length,
          2);
    });
  });
}

class _FakePdf {
  final List<String> raw = <String>[];

  void addRawContent(String content) => raw.add(content);
  double getPageHeight() => 120;
  double getPageWidth() => 120;
}
