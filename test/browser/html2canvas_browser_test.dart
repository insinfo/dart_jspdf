@TestOn('browser')
library;

import 'dart:html';

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/modules/fileloading.dart';
import 'package:jspdf/src/modules/html.dart';
import 'package:test/test.dart';

String contentStreams(JsPdf doc) {
  final String out = doc.output() as String;
  final StringBuffer buffer = StringBuffer();
  int index = 0;
  while (true) {
    final int start = out.indexOf('stream', index);
    if (start < 0) break;
    final int end = out.indexOf('endstream', start);
    if (end < 0) break;
    buffer.writeln(out.substring(start, end));
    index = end + 9;
  }
  return buffer.toString();
}

Element fixture() {
  final DivElement root = DivElement()
    ..style.width = '400px'
    ..style.padding = '10px'
    ..style.backgroundColor = 'rgb(255, 255, 0)'
    ..style.border = '3px solid rgb(0, 0, 255)'
    ..style.fontFamily = 'Arial, sans-serif'
    ..style.fontSize = '16px'
    ..style.color = 'rgb(255, 0, 0)';
  root.setInnerHtml(
    '<p style="margin:0">Hello <b>PDF</b> world</p>'
    '<ul style="margin:0"><li>One</li><li>Two</li></ul>'
    '<div style="width:50px;height:20px;background:linear-gradient(to right, rgb(255,0,0), rgb(0,0,255))"></div>'
    '<input type="checkbox" checked>'
    '<span style="opacity:0.5">faded</span>',
    validator: NodeValidatorBuilder()
      ..allowHtml5()
      ..allowInlineStyles(),
  );
  document.body!.append(root);
  return root;
}

void main() {
  test('DOM is available', () {
    expect(isDomAvailable, isTrue);
    expect(isDomElement(DivElement()), isTrue);
    expect(fileLoadingImplementation, 'html');
  });

  test('html2canvas paints a DOM tree into Context2D', () async {
    final Element root = fixture();
    addTearDown(root.remove);
    final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
    await html2canvas(
        root,
        doc.context2d,
        const Html2CanvasOptions(
            scale: 1, backgroundColor: null, hasBackgroundColor: true));
    final String ops = contentStreams(doc);

    expect(ops, contains('1. 1. 0. rg'), reason: 'yellow background');
    expect(ops, contains('0. 0. 1. rg'), reason: 'blue border');
    expect(ops, contains('(Hello) Tj'));
    expect(ops, contains('(PDF) Tj'));
    expect(ops, contains('(world) Tj'));
    expect(ops, contains('(One) Tj'));
    expect(ops, contains('Tf'), reason: 'fonts selected');
    expect(ops, contains('/GS'), reason: 'opacity');
    // Clone container is removed after rendering.
    expect(document.querySelector('.html2canvas-container'), isNull);
  });

  test('text is positioned using DOM text bounds', () async {
    final DivElement root = DivElement()
      ..style.position = 'absolute'
      ..style.left = '0'
      ..style.top = '0'
      ..style.width = '300px'
      ..style.fontFamily = 'Arial'
      ..style.fontSize = '20px'
      ..style.color = 'black'
      ..style.paddingLeft = '50px'
      ..text = 'Shift';
    document.body!.append(root);
    addTearDown(root.remove);
    final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
    await html2canvas(
        root,
        doc.context2d,
        const Html2CanvasOptions(
            scale: 1, backgroundColor: null, hasBackgroundColor: true));
    final RegExpMatch? m = RegExp(r'([\d.]+) ([\d.]+) Td\s*\(Shift\) Tj')
        .firstMatch(contentStreams(doc));
    expect(m, isNotNull);
    expect(double.parse(m!.group(1)!), closeTo(50, 1.5));
  });

  test('doc.html() renders an HTML string with scaling', () async {
    final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
    bool called = false;
    await doc.html(
      '<div style="font-family:Arial;font-size:20px;color:#000;background:#0f0">'
      'Scaled text<script>window.evil = 1;</script></div>',
      HtmlToPdfOptions(
        width: 400,
        windowWidth: 800,
        x: 0,
        y: 0,
        autoPaging: false,
        callback: (dynamic pdf) => called = true,
      ),
    );
    expect(called, isTrue);
    final String ops = contentStreams(doc);
    expect(ops, contains('(Scaled) Tj'));
    expect(ops, contains('0. 1. 0. rg'), reason: 'green background');
    expect(document.querySelector('.html2pdf__overlay'), isNull);
    // Scale 0.5: the 800px wide container becomes 400pt wide.
    expect(ops, matches(RegExp(r'(^|\s)400\.? ')));
  });

  test('html() accepts an Element and keeps the source untouched', () async {
    final Element root = fixture();
    addTearDown(root.remove);
    final String before = root.outerHtml!;
    final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
    await htmlAsync(doc, root,
        options: const HtmlToPdfOptions(width: 300, windowWidth: 500));
    expect(root.outerHtml, before);
    expect(contentStreams(doc), contains('(Hello) Tj'));
  });

  test('loadFile uses XHR (sync and async)', () async {
    final Blob blob = Blob(<Object>['ABÿ'], 'application/octet-stream');
    final String url = Url.createObjectUrlFromBlob(blob);
    addTearDown(() => Url.revokeObjectUrl(url));
    final JsPdf doc = JsPdf();
    final String? sync = doc.loadFile(url);
    expect(sync, isNotNull);
    expect(sync!.codeUnits.take(2), <int>[0x41, 0x42]);
    expect((await doc.loadFileAsync(url))!.length, sync.length);
    expect(doc.loadFile('/definitely-missing-file.bin'), isNull);
  });
}
