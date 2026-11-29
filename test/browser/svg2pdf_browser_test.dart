@TestOn('browser')
library;

import 'dart:html';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

String _pageContent(JsPdf doc) {
  final String out = doc.output() as String;
  final int start = out.indexOf('stream\n');
  final int end = out.indexOf('\nendstream', start);
  return out.substring(start + 7, end);
}

void main() {
  test('pdf.svg() accepts a live DOM <svg> element', () async {
    final DivElement host = DivElement()
      ..setInnerHtml(
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">'
          '<style>.k { fill: lime }</style>'
          '<rect class="k" width="40" height="20"/>'
          '<circle cx="70" cy="25" r="10" style="fill: blue"/>'
          '<text x="5" y="45">DOM</text></svg>',
          treeSanitizer: NodeTreeSanitizer.trusted);
    document.body!.append(host);
    try {
      final Element svg = host.querySelector('svg')!;
      // Script-modified attributes are seen by the engine.
      svg.querySelector('rect')!.setAttribute('x', '7');
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      expect(await doc.svg(svg, const Svg2pdfOptions(x: 10, y: 10)), same(doc));
      final String content = _pageContent(doc);
      expect(content, contains('7. 0. m'));
      expect(content, contains('0. 1. 0. rg'));
      expect(content, contains('0. 0. 1. rg'));
      expect(content, contains('(DOM) Tj'));
    } finally {
      host.remove();
    }
  });

  test('non-element objects are rejected', () {
    expect(() => JsPdf().svgSync(Object()), throwsArgumentError);
  });
}
