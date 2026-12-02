import 'dart:math' as math;
import 'dart:typed_data';

import 'package:jspdf/src/fonts.dart';
import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/libs/svg/svg.dart';
import 'package:jspdf/src/modules/svg.dart';
import 'package:jspdf/src/svg2pdf/svg2pdf.dart';
import 'package:test/test.dart';

/// 1×1 opaque PNG.
const String _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==';

/// 2×1 opaque PNG (aspect ratio 2:1).
const String _png2x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGP4zwAE/wEHAAH/4iOeWQAAAABJRU5ErkJggg==';

final RegExp _numberToken =
    RegExp(r'(?<=^|[\s\[])-?(?:\d+\.?\d*|\.\d+)(?=$|[\s\]])');

/// Reformats every number of [content] compactly (4 decimals, no trailing
/// zeros) so that expectations do not depend on jsPDF's float printing.
String _norm(String content) =>
    content.replaceAllMapped(_numberToken, (Match m) {
      String v = double.parse(m.group(0)!).toStringAsFixed(4);
      v = v.replaceFirst(RegExp(r'0+$'), '');
      if (v.endsWith('.')) v = v.substring(0, v.length - 1);
      return v == '-0' ? '0' : v;
    });

/// Returns the (normalized) content stream of the first page.
String _pageContent(JsPdf doc) {
  final String out = doc.output() as String;
  final int start = out.indexOf('stream\n');
  final int end = out.indexOf('\nendstream', start);
  return _norm(out.substring(start + 7, end));
}

/// Renders [svg] into a [w]×[h] pt box at the page origin of a pt document.
String _render(String svg, {double w = 100, double h = 100}) {
  final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
  doc.addSvgAsImage(svg, 0, 0, w, h);
  return _pageContent(doc);
}

List<String> _lines(String content) =>
    content.split('\n').map((String l) => l.trim()).toList();

int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

/// Filter renderer recording the requests it receives.
class _RecordingFilterRenderer implements SvgFilterRenderer {
  final List<SvgFilterRequest> requests = <SvgFilterRequest>[];
  final bool handle;

  _RecordingFilterRenderer({this.handle = false});

  @override
  bool render(SvgFilterRequest request) {
    requests.add(request);
    if (handle) {
      final String source = request.captureSourceGraphic();
      request.pdf.addRawContent('% filtered ${source.length}');
    }
    return handle;
  }
}

void main() {
  // ==========================================================================
  // XML parser
  // ==========================================================================
  group('SVG XML parser', () {
    test('parses elements, attributes and self-closing tags', () {
      final SvgXmlDocument doc = parseSvgXml(
          '<?xml version="1.0"?><svg a="1" b=\'two\'><g><rect/><circle r="2"/></g></svg>');
      expect(doc.root.name, 'svg');
      expect(doc.root.attributes, <String, String>{'a': '1', 'b': 'two'});
      final SvgXmlElement g = doc.root.childElements.single;
      expect(g.childElements.map((SvgXmlElement e) => e.name),
          <String>['rect', 'circle']);
      expect(g.childElements.last.attributes['r'], '2');
      expect(g.childElements.first.parent, same(g));
    });

    test('decodes predefined, numeric and DOCTYPE entities', () {
      final SvgXmlDocument doc = parseSvgXml('''
<!DOCTYPE svg [
  <!ENTITY ns_svg "http://www.w3.org/2000/svg">
  <!ENTITY brand "ACME">
]>
<svg xmlns="&ns_svg;"><text t="&lt;&amp;&gt;">&brand; &#65;&#x42; &unknown; &nbsp;</text></svg>''');
      expect(doc.root.attributes['xmlns'], 'http://www.w3.org/2000/svg');
      final SvgXmlElement text = doc.root.childElements.single;
      expect(text.attributes['t'], '<&>');
      expect(text.textContent, 'ACME AB &unknown;  ');
      expect(doc.entities['brand'], 'ACME');
    });

    test('keeps CDATA, skips comments and processing instructions', () {
      final SvgXmlDocument doc = parseSvgXml(
          '﻿<!-- c --><svg><?pi x?><style><![CDATA[a > b { fill: red }]]></style><!-- <rect/> --></svg>');
      final SvgXmlElement style = doc.root.childElements.single;
      expect(doc.root.childElements.length, 1);
      expect(style.children.single, isA<SvgXmlText>());
      expect((style.children.single as SvgXmlText).isCData, isTrue);
      expect(style.textContent, 'a > b { fill: red }');
    });

    test('is lenient with mismatched tags, unquoted values and stray <', () {
      final SvgXmlDocument doc =
          parseSvgXml('<svg><g w=10><rect></g><text>a < b</text></svg>');
      final List<SvgXmlElement> kids = doc.root.childElements.toList();
      expect(kids.map((SvgXmlElement e) => e.name), <String>['g', 'text']);
      expect(kids.first.attributes['w'], '10');
      expect(kids.last.textContent, 'a < b');
    });

    test('normalizes whitespace in attribute values', () {
      final SvgXmlDocument doc = parseSvgXml('<svg d="M0\n0\tL1 1"/>');
      expect(doc.root.attributes['d'], 'M0 0 L1 1');
    });

    test('attribute() matches namespace-prefixed names', () {
      final SvgXmlDocument doc =
          parseSvgXml('<svg><use xlink:href="#a"/><use href="#b"/></svg>');
      final List<SvgXmlElement> uses = doc.root.childElements.toList();
      expect(uses[0].attribute('href'), '#a');
      expect(uses[1].attribute('href'), '#b');
      expect(parseSvgXml('<svg:svg xmlns:svg="x"/>').root.localName, 'svg');
    });

    test('throws FormatException without a root element', () {
      expect(() => parseSvgXml('  <!-- nothing --> '), throwsFormatException);
      expect(() => parseSvgXml(''), throwsFormatException);
    });
  });

  // ==========================================================================
  // CSS
  // ==========================================================================
  group('SVG CSS parser', () {
    test('parses groups, comments, at-rules and !important', () {
      final List<SvgCssRule> rules = parseSvgCss('''
        /* comment */
        @import url(x.css);
        @font-face { font-family: X; src: url(a) }
        rect, .a { fill: red; stroke: blue !important }
        @media print { #id { fill: green } }
      ''');
      expect(rules.map((SvgCssRule r) => r.selector.text),
          <String>['rect', '.a', '#id']);
      expect(rules.first.declarations.first.property, 'fill');
      expect(rules.first.declarations.last.important, isTrue);
      expect(rules.first.declarations.last.value, 'blue');
    });

    test('style attribute keeps semicolons inside url()', () {
      final Map<String, String> style =
          parseSvgStyleAttribute('fill: url("data:x;y"); STROKE : red ;; bad');
      expect(
          style, <String, String>{'fill': 'url("data:x;y")', 'stroke': 'red'});
    });

    test('computes specificity', () {
      expect(parseSvgCssSelector('rect')!.specificity, 1);
      expect(parseSvgCssSelector('.a.b')!.specificity, 200);
      expect(parseSvgCssSelector('g #x .y rect')!.specificity, 10102);
    });

    test('matches compound, descendant, child, sibling and attribute selectors',
        () {
      final SvgXmlElement root = parseSvgXml(
              '<svg><g class="k"><rect id="r" class="a b" data-x="1"/><circle/></g></svg>')
          .root;
      final SvgXmlElement g = root.childElements.first;
      final SvgXmlElement rect = g.childElements.first;
      final SvgXmlElement circle = g.childElements.last;
      bool m(String selector, SvgXmlElement el) =>
          parseSvgCssSelector(selector)!.matches(el);
      expect(m('rect.a.b#r', rect), isTrue);
      expect(m('rect.c', rect), isFalse);
      expect(m('svg rect', rect), isTrue);
      expect(m('svg > rect', rect), isFalse);
      expect(m('g.k > rect', rect), isTrue);
      expect(m('rect + circle', circle), isTrue);
      expect(m('rect ~ circle', circle), isTrue);
      expect(m('[data-x="1"]', rect), isTrue);
      expect(m('[data-x=2]', rect), isFalse);
      expect(m('*', circle), isTrue);
      expect(m('rect:first-child', rect), isTrue);
      expect(m('circle:first-child', circle), isFalse);
      expect(m('rect:hover', rect), isFalse);
    });
  });

  // ==========================================================================
  // Path data
  // ==========================================================================
  group('SVG path parser', () {
    test('expands implicit commands after moveto', () {
      expect(
          parseSvgPathData('M 0 0 10 10 20 0')
              .map((SvgPathSegment s) => s.command),
          <String>['M', 'L', 'L']);
      expect(parseSvgPathData('m1 1 2 2').map((SvgPathSegment s) => s.command),
          <String>['m', 'l']);
      expect(parseSvgPathData('L1 1 2 2 3 3').length, 0,
          reason: 'path data must start with a moveto');
      final List<SvgPathSegment> c =
          parseSvgPathData('M0 0C1 1 2 2 3 3 4 4 5 5 6 6');
      expect(c.length, 3);
      expect(c[2].command, 'C');
    });

    test('scans compact numbers', () {
      expect(parseSvgPathData('M1e-3.5').single.values, <double>[0.001, 0.5]);
      expect(parseSvgPathData('M.5.5').single.values, <double>[0.5, 0.5]);
      expect(parseSvgPathData('M-.5-.5').single.values, <double>[-0.5, -0.5]);
      expect(parseSvgPathData('M10-5').single.values, <double>[10, -5]);
      expect(parseSvgPathData('M1E2,+3').single.values, <double>[100, 3]);
      expect(parseSvgNumberList('1,2 3-4.5.5'), <double>[1, 2, 3, -4.5, 0.5]);
    });

    test('reads compact arc flags', () {
      final List<SvgPathSegment> segs = parseSvgPathData('M0 0a1,1 0 011,1');
      expect(segs[1].command, 'a');
      expect(segs[1].values, <double>[1, 1, 0, 0, 1, 1, 1]);
      final List<SvgPathSegment> segs2 = parseSvgPathData('M0 0A5 5 0 1110 0');
      expect(segs2[1].values, <double>[5, 5, 0, 1, 1, 10, 0]);
    });

    test('stops at the first error and keeps preceding segments', () {
      final List<SvgPathSegment> segs = parseSvgPathData('M0 0 L10 10 X 5 5');
      expect(segs.length, 2);
      expect(parseSvgPathData('M0 0 L10').length, 1);
    });

    test('normalizes relative, H/V, S, Q and T commands', () {
      final List<SvgPathSegment> n =
          parseAndNormalizeSvgPath('m10 10 h5 v5 H0 V0 l1 1 z l2 2');
      expect(n, <SvgPathSegment>[
        SvgPathSegment('M', <double>[10, 10]),
        SvgPathSegment('L', <double>[15, 10]),
        SvgPathSegment('L', <double>[15, 15]),
        SvgPathSegment('L', <double>[0, 15]),
        SvgPathSegment('L', <double>[0, 0]),
        SvgPathSegment('L', <double>[1, 1]),
        SvgPathSegment('Z', <double>[]),
        SvgPathSegment('M', <double>[10, 10]),
        SvgPathSegment('L', <double>[12, 12]),
      ]);

      final List<SvgPathSegment> s =
          parseAndNormalizeSvgPath('M0 0 C0 10 10 10 10 0 S20 -10 20 0');
      expect(s[2].values, <double>[10, -10, 20, -10, 20, 0]);

      final List<SvgPathSegment> q =
          parseAndNormalizeSvgPath('M0 0 Q3 3 6 0 T12 0');
      expect(q[1], SvgPathSegment('C', <double>[2, 2, 4, 2, 6, 0]));
      // T reflects the control point (3,3) about (6,0) → (9,-3).
      expect(q[2], SvgPathSegment('C', <double>[8, -2, 10, -2, 12, 0]));
    });

    test('converts arcs to cubic Béziers', () {
      final List<SvgPathSegment> semi =
          parseAndNormalizeSvgPath('M0 0 A10 10 0 0 1 20 0');
      expect(semi.length, 3); // M + two quarter arcs
      expect(semi[1].values[4], closeTo(10, 1e-9));
      expect(semi[1].values[5], closeTo(-10, 1e-9));
      expect(semi[2].values.sublist(4), <double>[20, 0]);

      // Radii too small are scaled up: same semicircle.
      final List<SvgPathSegment> scaled =
          parseAndNormalizeSvgPath('M0 0 A1 1 0 0 1 20 0');
      expect(scaled[1].values[5], closeTo(-10, 1e-9));

      // sweep=0 goes the other way.
      final List<SvgPathSegment> other =
          parseAndNormalizeSvgPath('M0 0 A10 10 0 0 0 20 0');
      expect(other[1].values[5], closeTo(10, 1e-9));

      // Relative arc + large-arc flag: 3/4 of a circle → 3 curves.
      final List<SvgPathSegment> large =
          parseAndNormalizeSvgPath('M10 0 a10 10 0 1 1 -10 10');
      expect(large.length, 4);
      expect(large.last.values.sublist(4), <double>[0, 10]);

      // Degenerate arcs.
      expect(svgArcToCubics(0, 0, 0, 5, 0, false, true, 10, 0), <List<double>>[
        <double>[10, 0]
      ]);
      expect(svgArcToCubics(1, 1, 5, 5, 0, false, true, 1, 1), isEmpty);
    });

    test('arc control points lie on the ellipse within tolerance', () {
      final List<List<double>> curves =
          svgArcToCubics(100, 50, 100, 50, 0, false, true, 0, 0);
      final List<double> mid = curves.first;
      // End point of the first quarter of an ellipse centred at (0,50).
      expect(math.pow(mid[4] / 100, 2) + math.pow((mid[5] - 50) / 50, 2),
          closeTo(1, 1e-9));
    });

    test('computes exact bounds for curves', () {
      final List<double>? b =
          svgPathBounds(parseAndNormalizeSvgPath('M0 0 C0 -10 10 -10 10 0'));
      expect(b![0], 0);
      expect(b[1], closeTo(-7.5, 1e-9));
      expect(b[2], 10);
      expect(b[3], 0);
    });
  });

  // ==========================================================================
  // Transforms and viewBox
  // ==========================================================================
  group('SVG transforms', () {
    test('parses each transform function', () {
      expect(parseSvgTransform('translate(10)'), SvgMatrix(1, 0, 0, 1, 10, 0));
      expect(parseSvgTransform('scale(2 3)'), SvgMatrix(2, 0, 0, 3, 0, 0));
      expect(parseSvgTransform('scale(2)'), SvgMatrix(2, 0, 0, 2, 0, 0));
      expect(parseSvgTransform('matrix(1,2,3,4,5,6)'),
          SvgMatrix(1, 2, 3, 4, 5, 6));
      final SvgMatrix skew = parseSvgTransform('skewX(45)');
      expect(skew.c, closeTo(1, 1e-12));
      final SvgMatrix rot = parseSvgTransform('rotate(90 10 10)');
      expect(rot.applyX(20, 10), closeTo(10, 1e-9));
      expect(rot.applyY(20, 10), closeTo(20, 1e-9));
    });

    test('composes lists left to right (outermost first)', () {
      final SvgMatrix m = parseSvgTransform('translate(10,0), scale(2)');
      expect(m.applyX(1, 1), 12);
      expect(m.applyY(1, 1), 2);
    });

    test('invalid transforms yield identity', () {
      expect(parseSvgTransform('translate(1,2,3)').isIdentity, isTrue);
      expect(parseSvgTransform('foo(1)').isIdentity, isTrue);
      expect(parseSvgTransform('scale(2) junk').isIdentity, isTrue);
      expect(parseSvgTransform(null).isIdentity, isTrue);
    });

    test('matrix inverse round-trips', () {
      final SvgMatrix m =
          parseSvgTransform('rotate(30) translate(5 7) scale(2)');
      final SvgMatrix i = m.multiply(m.inverse()!);
      expect(i.isIdentity, isTrue);
    });

    test('viewBox mapping honours preserveAspectRatio', () {
      const SvgViewBox vb = SvgViewBox(0, 0, 100, 50);
      final SvgMatrix meet = computeSvgViewBoxTransform(vb, 0, 0, 200, 200);
      expect(meet, SvgMatrix(2, 0, 0, 2, 0, 50));

      final SvgMatrix slice = computeSvgViewBoxTransform(
          vb, 0, 0, 200, 200, SvgPreserveAspectRatio.parse('xMidYMid slice'));
      expect(slice, SvgMatrix(4, 0, 0, 4, -100, 0));

      final SvgMatrix none = computeSvgViewBoxTransform(
          vb, 10, 20, 200, 200, SvgPreserveAspectRatio.parse('none'));
      expect(none, SvgMatrix(2, 0, 0, 4, 10, 20));

      final SvgMatrix minMax = computeSvgViewBoxTransform(
          const SvgViewBox(-10, -10, 100, 50),
          0,
          0,
          200,
          200,
          SvgPreserveAspectRatio.parse('xMinYMax meet'));
      expect(minMax, SvgMatrix(2, 0, 0, 2, 20, 120));

      expect(SvgViewBox.parse('0 0 0 10'), isNull);
      expect(SvgViewBox.parse('0,0,10,20')!.height, 20);
    });
  });

  // ==========================================================================
  // Colors
  // ==========================================================================
  group('SVG colors', () {
    test('parses CSS color syntaxes', () {
      expect(SvgColor.parse('#f00'), const SvgColor(255, 0, 0));
      expect(SvgColor.parse('#00ff0080')!.a, closeTo(128 / 255, 1e-9));
      expect(SvgColor.parse('#1234')!.a, closeTo(0x44 / 255, 1e-9));
      expect(SvgColor.parse('rgb(10, 20, 30)'), const SvgColor(10, 20, 30));
      expect(SvgColor.parse('rgb(100%,0%,50%)'), const SvgColor(255, 0, 128));
      expect(SvgColor.parse('rgba(1,2,3,.5)'), const SvgColor(1, 2, 3, 0.5));
      expect(SvgColor.parse('rgb(1 2 3 / 25%)'), const SvgColor(1, 2, 3, 0.25));
      expect(SvgColor.parse('hsl(120, 100%, 50%)'), const SvgColor(0, 255, 0));
      expect(SvgColor.parse('RED'), const SvgColor(255, 0, 0));
      expect(SvgColor.parse('transparent')!.a, 0);
      expect(SvgColor.parse('none'), isNull);
      expect(SvgColor.parse('nope'), isNull);
    });
  });

  // ==========================================================================
  // Rendering through JsPdf (svg2pdf engine)
  // ==========================================================================
  group('addSvgAsImage rendering', () {
    test('maps document units to PDF space and clips to the box', () {
      final JsPdf doc = JsPdf(); // mm, A4
      doc.addSvgAsImage(
          '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>',
          10,
          20,
          30,
          30);
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('2.8346 0 0 -2.8346 0 841.89 cm'));
      expect(lines, contains('1 0 0 1 10 20 cm'));
      expect(lines, contains('0 0 30 30 re'));
      expect(lines, contains('W'));
      expect(lines, contains('3 0 0 3 0 0 cm'));
      expect(lines.where((String l) => l == 'q').length,
          lines.where((String l) => l == 'Q').length);
    });

    test('rect emits a path + fill color; rounded rect uses curves', () {
      final String c = _render(
          '<svg viewBox="0 0 100 100"><rect x="1" y="2" width="30" height="40" fill="#ff0000"/>'
          '<rect x="0" y="0" width="20" height="20" rx="5" fill="blue"/></svg>');
      final List<String> lines = _lines(c);
      expect(lines,
          containsAll(<String>['1 2 m', '31 2 l', '31 42 l', '1 42 l', 'h']));
      expect(lines, contains('1 0 0 rg'));
      expect(lines, contains('f'));
      expect(lines, contains('0 0 1 rg'));
      expect(lines, contains('5 0 m'));
      expect(c, contains(' c\n'));
    });

    test('stroke properties map to PDF operators', () {
      final List<String> lines = _lines(_render(
          '<svg viewBox="0 0 100 100"><line x1="0" y1="0" x2="10" y2="10" stroke="rgb(0,255,0)"'
          ' stroke-width="3" stroke-linecap="round" stroke-linejoin="bevel"'
          ' stroke-miterlimit="7" stroke-dasharray="4 2 1" stroke-dashoffset="1"/></svg>'));
      expect(
          lines,
          containsAll(<String>[
            '3 w',
            '1 J',
            '2 j',
            '7 M',
            '[4 2 1] 1 d', // PDF repeats odd dash arrays like SVG does
            '0 1 0 RG',
            '0 0 m',
            '10 10 l',
            'S',
          ]));
    });

    test('fill + stroke uses B, evenodd uses f*/B*', () {
      final List<String> lines = _lines(_render(
          '<svg viewBox="0 0 100 100"><polygon points="0,0 10,0 10,10" fill="red" stroke="black"/>'
          '<path d="M0 0h10v10z" fill-rule="evenodd"/>'
          '<polygon points="0,0 1,0 1,1" fill-rule="evenodd" stroke="red"/></svg>'));
      expect(lines, contains('B'));
      expect(lines, contains('f*'));
      expect(lines, contains('B*'));
      expect(lines, contains('h'));
    });

    test('transforms emit cm; arcs become curves', () {
      final String c = _render(
          '<svg viewBox="0 0 100 100"><g transform="translate(5 6) scale(2)">'
          '<path d="M0 0 A10 10 0 0 1 20 0" stroke="black" fill="none"/></g></svg>');
      final List<String> lines = _lines(c);
      expect(lines, contains('2 0 0 2 5 6 cm'));
      expect(lines.where((String l) => l.endsWith(' c')).length, 2);
      expect(lines, contains('S'));
    });

    test('presentation attributes inherit; style beats attributes', () {
      final List<String> lines = _lines(_render(
          '<svg viewBox="0 0 100 100"><g fill="blue" stroke="red">'
          '<circle cx="5" cy="5" r="5"/>'
          '<rect width="1" height="1" fill="green" style="fill: yellow; stroke: none"/>'
          '</g></svg>'));
      expect(lines, contains('0 0 1 rg'));
      expect(lines, contains('1 0 0 RG'));
      expect(lines, contains('1 1 0 rg'));
      expect(lines, isNot(contains('0 0.5 0 rg')));
    });

    test('CSS class, id and element selectors apply with specificity', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <style>
    rect { fill: red }
    .blue { fill: blue }
    #special { fill: lime }
    circle { stroke: black !important }
    #c2 { stroke: red }
    ellipse, #c3 { stroke: blue }
  </style>
  <rect width="1" height="1"/>
  <rect class="blue" width="2" height="2"/>
  <rect id="special" class="blue" width="3" height="3"/>
  <circle id="c2" r="4"/>
  <circle id="c3" r="4" style="stroke: lime"/>
</svg>'''));
      expect(lines, contains('1 0 0 rg'));
      expect(lines, contains('0 0 1 rg'));
      expect(lines, contains('0 1 0 rg'));
      // !important beats the more specific #c2 rule ...
      expect(lines, contains('0 G'));
      expect(lines, isNot(contains('1 0 0 RG')));
      // ... but, as in svg2pdf.js, inline style wins over everything.
      expect(lines, contains('0 1 0 RG'));
    });

    test(
        'fill-opacity/stroke-opacity use ExtGStates; group opacity a transparency group',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage(
          '<svg viewBox="0 0 10 10"><g opacity="0.5"><rect width="5" height="5" fill-opacity="0.5"/>'
          '<rect x="2" width="5" height="5"/></g>'
          '<rect width="1" height="1" stroke="red" stroke-opacity="0.2"/></svg>',
          0,
          0,
          10,
          10);
      final String out = doc.output() as String;
      final String content = _pageContent(doc);
      expect(out, contains('/Type /ExtGState'));
      expect(out, contains('/ca 0.5'));
      expect(out, contains('/CA 0.2'));
      expect(out, contains('/ca 0.5 /CA 0.5'));
      expect(
          out,
          contains(
              '/Group << /Type /Group /S /Transparency /CS /DeviceRGB >>'));
      expect(content, matches(RegExp(r'/SvgGS\d+ gs\n/SvgTG\d+ Do')));
      // The group's children are not individually faded by the group opacity.
      expect(_count(out, '/ca 0.25'), 0);
    });

    test('use, symbol and defs become form XObjects', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 100 100" xmlns:xlink="http://www.w3.org/1999/xlink">
  <defs><rect id="r" width="10" height="10"/></defs>
  <symbol id="s" viewBox="0 0 10 10"><circle cx="5" cy="5" r="5" fill="red"/></symbol>
  <use xlink:href="#r" x="20" y="30" fill="blue"/>
  <use href="#s" x="50" y="50" width="20" height="20"/>
  <use href="#missing"/>
</svg>''', 0, 0, 100, 100);
      final String out = _norm(doc.output() as String);
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('1 0 0 1 20 30 cm'));
      expect(lines, contains('0 0 1 rg'));
      expect(lines, contains('50 50 20 20 re'));
      expect(lines, contains('2 0 0 2 50 50 cm'));
      expect(_count(_pageContent(doc), ' Do'), 2);
      expect(out, contains('/Subtype /Form'));
      expect(out, contains('1 0 0 rg')); // symbol content in the form
      // The defs content itself is not painted on the page.
      expect(lines, isNot(contains('10 0 l')));
    });

    test('use cycles do not recurse forever', () {
      expect(
          () => _render(
              '<svg><g id="a"><use href="#a"/><rect width="1" height="1"/></g></svg>'),
          returnsNormally);
    });

    test('clipPath emits W n (objectBoundingBox units, clip-rule)', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <clipPath id="c"><circle cx="10" cy="10" r="10"/></clipPath>
  <clipPath id="b" clipPathUnits="objectBoundingBox"><rect width="0.5" height="1"/></clipPath>
  <clipPath id="e"><path d="M0 0h5v5z" clip-rule="evenodd"/></clipPath>
  <rect width="50" height="50" clip-path="url(#c)"/>
  <rect x="10" y="10" width="40" height="20" clip-path="url(#b)"/>
  <rect width="5" height="5" style="clip-path: url('#e')"/>
</svg>'''));
      expect(lines, contains('W'));
      expect(lines, contains('n'));
      expect(lines, contains('20 10 m'));
      // objectBoundingBox: bbox (10,10,40,20) scales the unit rect.
      expect(lines, contains('40 0 0 20 10 10 cm'));
      expect(lines, contains('W*'));
    });

    test('gradients become shading patterns (with href and stroke support)',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 100 100">
  <linearGradient id="g" x1="0" x2="1">
    <stop offset="0" stop-color="red"/>
    <stop offset="50%" stop-color="lime"/>
    <stop offset="1" style="stop-color: blue"/>
  </linearGradient>
  <radialGradient id="r" href="#g"/>
  <rect width="100" height="50" fill="url(#g)"/>
  <circle cx="50" cy="75" r="20" fill="url(#r)" stroke="url(#g)"/>
</svg>''', 0, 0, 100, 100);
      final String out = doc.output() as String;
      final List<String> lines = _lines(_pageContent(doc));
      expect(out, contains('/ShadingType 2'));
      expect(out, contains('/ShadingType 3'));
      expect(out, contains('/PatternType 2'));
      expect(lines.where((String l) => l.endsWith(' sh')).length, 2);
      // objectBoundingBox: bbox (0,0,100,50).
      expect(lines, contains('100 0 0 50 0 0 cm'));
      expect(
          lines.any(
              (String l) => RegExp(r'^/Pattern CS /SvgSP\d+ SCN$').hasMatch(l)),
          isTrue);
    });

    test('gradient stop count fallbacks and unresolved references', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <linearGradient id="one"><stop offset="0.3" stop-color="#00ff00"/></linearGradient>
  <linearGradient id="empty"/>
  <rect width="10" height="10" fill="url(#one)"/>
  <rect width="11" height="11" fill="url(#empty)"/>
  <rect width="12" height="12" fill="url(#nope) #ffff00"/>
  <rect width="13" height="13" fill="url(#nope)"/>
</svg>'''));
      expect(lines, contains('0 1 0 rg'));
      expect(lines, contains('1 1 0 rg'));
      expect(lines, contains('0 g')); // svg2pdf.js fills black
      // A gradient without stops paints nothing.
      final int i = lines.indexOf('11 0 l');
      expect(lines.sublist(i, i + 5), contains('n'));
    });

    test('tiling patterns honour the CTM (offset, scale)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 50 50">
  <pattern id="p" width="10" height="10" patternUnits="userSpaceOnUse">
    <rect width="5" height="5" fill="red"/>
  </pattern>
  <rect width="50" height="50" fill="url(#p)"/>
</svg>''', 20, 30, 100, 100);
      final String out = _norm(doc.output() as String);
      expect(out, contains('/PatternType 1'));
      // pattern space -> page: scale 2 (viewBox), offset (20, 30), y flip.
      expect(out, contains('/Matrix [2 0 0 -2 20 811.89]'));
      expect(out, contains('/XStep 10'));
    });

    test('text renders with font, anchor and color', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 200 100">
  <text x="10" y="20" font-family="Courier New, monospace" font-size="10" fill="red">Hello (x)</text>
  <text x="100" y="50" text-anchor="end" font-weight="bold" font-style="italic"
        font-family="serif">AB<tspan fill="blue" dy="5">CD</tspan></text>
</svg>''', 0, 0, 200, 100);
      final String content = _pageContent(doc);
      final List<String> lines = _lines(content);
      expect(lines, contains('BT'));
      expect(lines, contains('ET'));
      expect(lines, contains('1 0 0 -1 10 20 Tm'));
      expect(lines, contains('(Hello \\(x\\)) Tj'));
      expect(lines, contains('1 0 0 rg'));
      expect(lines, contains('0 0 1 rg'));
      final List<PdfFont> fonts = doc.fontsByKey.values.toList();
      final String courierKey =
          fonts.firstWhere((PdfFont f) => f.postScriptName == 'Courier').key;
      final String timesBiKey = fonts
          .firstWhere((PdfFont f) => f.postScriptName == 'Times-BoldItalic')
          .key;
      expect(lines, contains('/$courierKey 10 Tf'));
      expect(lines, contains('/$timesBiKey 16 Tf'));
      final String abLine = lines.firstWhere(
          (String l) => l.startsWith('1 0 0 -1') && l.endsWith(' 50 Tm'));
      final double abX = double.parse(abLine.split(' ')[4]);
      final String cdLine = lines.firstWhere(
          (String l) => l.startsWith('1 0 0 -1') && l.endsWith(' 55 Tm'));
      final double cdX = double.parse(cdLine.split(' ')[4]);
      expect(abX, lessThan(100));
      expect(cdX, greaterThan(abX));
      expect(cdX, lessThan(100));
    });

    test('text whitespace, coordinate lists, baseline and rendering mode', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <text x="10 20" y="30" dominant-baseline="middle" font-size="10">
     ab   c
  </text>
  <text x="0" y="0" stroke="red" fill="none">s</text>
  <text x="0" y="0" xml:space="preserve">  two  spaces </text>
</svg>'''));
      // x="10 20": per-character positions (a at 10, "b c" at 20)
      expect(lines, contains('(a) Tj'));
      expect(lines, contains('(b c) Tj'));
      expect(
          lines.any(
              (String l) => l.startsWith('1 0 0 -1 10 ') && l.endsWith(' Tm')),
          isTrue);
      expect(lines, isNot(contains('1 0 0 -1 10 30 Tm'))); // shifted to middle
      expect(lines, contains('1 Tr'));
      expect(lines, contains('(  two  spaces ) Tj'));
    });

    test('embedded PNG image is drawn bottom up in user space', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage(
          '<svg viewBox="0 0 10 10"><image x="1" y="2" width="4" height="4" '
          'href="data:image/png;base64,$_png1x1"/></svg>',
          0,
          0,
          10,
          10);
      final String out = doc.output() as String;
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('4 0 0 4 1 6 cm'));
      expect(lines, contains('1 0 0 -1 0 0 cm'));
      expect(out, contains('/I0 Do'));
      expect(out, contains('/Subtype /Image'));
    });

    group('raster image preserveAspectRatio', () {
      List<String> drawImage(String par) {
        final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
        doc.addSvgAsImage(
            '<svg viewBox="0 0 10 10"><image x="1" y="2" width="4" height="4" '
            '$par href="data:image/png;base64,$_png2x1"/></svg>',
            0,
            0,
            10,
            10);
        return _lines(_pageContent(doc));
      }

      test('default (xMidYMid meet) fits the image without stretching', () {
        final List<String> lines = drawImage('');
        // 2:1 in a 4x4 box: 4x2, centered vertically (y 3..5)
        expect(lines, contains('4 0 0 2 1 5 cm'));
        expect(lines, isNot(contains('4 0 0 4 1 6 cm')));
      });

      test('xMinYMax meet aligns to the bottom', () {
        expect(drawImage('preserveAspectRatio="xMinYMax meet"'),
            contains('4 0 0 2 1 6 cm'));
      });

      test('xMidYMid slice covers the box and clips to it', () {
        final List<String> lines =
            drawImage('preserveAspectRatio="xMidYMid slice"');
        // 8x4, centered horizontally (x -1..7), clipped to the 4x4 box
        expect(lines, contains('8 0 0 4 -1 6 cm'));
        expect(lines, contains('1 2 4 4 re'));
        expect(lines, contains('W'));
      });

      test('none stretches over the box', () {
        expect(drawImage('preserveAspectRatio="none"'),
            contains('4 0 0 4 1 6 cm'));
      });

      test('preserveImageAspectRatio: false keeps svg2pdf.js stretching', () {
        List<String> imageScales(Svg2pdfOptions options) {
          final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
          svg2pdfSync(
              '<svg viewBox="0 0 10 10" width="10" height="10">'
              '<image x="1" y="2" width="4" height="4" '
              'preserveAspectRatio="xMidYMid slice" '
              'href="data:image/png;base64,$_png2x1"/></svg>',
              doc,
              options);
          return _lines(_pageContent(doc))
              .where((String l) =>
                  RegExp(r'^4 0 0 [24] ').hasMatch(l) ||
                  RegExp(r'^8 0 0 4 ').hasMatch(l))
              .toList();
        }

        const Svg2pdfOptions base = Svg2pdfOptions(width: 10, height: 10);
        expect(imageScales(base), <Matcher>[startsWith('8 0 0 4 ')]);
        expect(imageScales(base.copyWith(preserveImageAspectRatio: false)),
            <Matcher>[startsWith('4 0 0 4 ')]);
      });
    });

    test('nested SVG data URL images render as vector content', () {
      final String c = _render('<svg viewBox="0 0 10 10">'
          '<image width="10" height="10" href="data:image/svg+xml;utf8,%3Csvg viewBox=%220 0 1 1%22%3E%3Crect width=%221%22 height=%221%22 fill=%22red%22/%3E%3C/svg%3E"/>'
          '<image width="10" height="10" href="data:text/plain,nope"/>'
          '<image width="10" height="10" href="missing.png"/></svg>');
      final List<String> lines = _lines(c);
      expect(lines, contains('1 0 0 rg'));
      expect(lines, contains('10 0 0 10 0 0 cm'));
      expect(lines, contains('1 1 l'));
    });

    test('rotation rotates around the bottom-left corner of the box', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage(
          '<svg viewBox="0 0 10 10"><rect width="1" height="1"/></svg>',
          10,
          10,
          20,
          20,
          rotation: 90);
      final List<String> lines = _lines(_pageContent(doc));
      // translate(10,10) then rotate(-90°) around (10, 30)
      expect(lines, contains('0 -1 1 0 -10 30 cm'));
    });

    test('nested svg, display:none, visibility and unknown elements', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <svg x="10" y="10" width="20" height="20" viewBox="0 0 2 2"><rect width="1" height="1" fill="red"/></svg>
  <rect width="7" height="7" display="none"/>
  <g style="display:none"><rect width="8" height="8"/></g>
  <rect width="9" height="9" visibility="hidden"/>
  <foo><rect width="11" height="11"/></foo>
</svg>'''));
      expect(lines, contains('10 10 20 20 re'));
      expect(lines, contains('10 0 0 10 10 10 cm'));
      expect(lines, contains('1 0 l'));
      for (final int size in <int>[7, 8, 9, 11]) {
        expect(lines, isNot(contains('$size 0 l')));
      }
    });

    test('switch renders the first renderable child', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100"><switch>
  <foreignObject requiredFeatures="http://www.w3.org/TR/SVG11/feature#Extensibility"><div>html</div></foreignObject>
  <text x="1" y="2">fallback</text>
  <text x="1" y="2">second</text>
</switch></svg>'''));
      expect(lines, contains('(fallback) Tj'));
      expect(lines, isNot(contains('(second) Tj')));
    });

    test('intrinsic size and units', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      // 96px = 72pt; height derived from aspect ratio.
      doc.addSvg(
          '<svg width="96" height="48"><rect width="96" height="48"/></svg>',
          0,
          0);
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('0 0 72 36 re'));
      expect(lines, contains('0.75 0 0 0.75 0 0 cm'));

      final List<String> units = _lines(_render(
          '<svg width="1in" height="1in"><rect width="50%" height="10mm" stroke-width="1pt" stroke="red"/></svg>'));
      // 1in = 96 user units mapped onto 100pt.
      expect(units, contains('48 0 l'));
      expect(units, contains('48 37.7953 l'));
      expect(units, contains('1.3333 w'));
    });

    test('validates arguments', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.addSvgAsImage('<svg/>', double.nan, 0, 1, 1),
          throwsArgumentError);
      expect(() => doc.addSvgAsImage('<svg/>', 0, 0, double.nan, 1),
          throwsArgumentError);
      expect(() => doc.addSvgAsImage('<html/>', 0, 0, 1, 1),
          throwsFormatException);
      expect(
          doc.addSvgAsImage('<svg/>', 0, 0, 1, 1,
              alias: 'a', compression: 'FAST'),
          same(doc));
    });
  });

  // ==========================================================================
  // svg2pdf API
  // ==========================================================================
  group('svg2pdf API', () {
    test('svg2pdf / pdf.svg / svgSync accept markup and parsed elements',
        () async {
      final JsPdf a = JsPdf(const JsPdfOptions(unit: 'pt'));
      await svg2pdf(
          '<svg width="10" height="10"><rect width="5" height="5"/></svg>',
          a,
          const Svg2pdfOptions(x: 10, y: 20));
      expect(_lines(_pageContent(a)), contains('1 0 0 1 10 20 cm'));
      expect(a.isAdvancedAPI(), isFalse);

      final SvgXmlElement root =
          parseSvgXml('<svg width="10" height="10"><circle r="3"/></svg>').root;
      final JsPdf b = JsPdf(const JsPdfOptions(unit: 'pt'));
      expect(await b.svg(root), same(b));
      expect(_pageContent(b), contains(' c\n'));

      final JsPdf c = JsPdf(const JsPdfOptions(unit: 'pt'));
      expect(
          c.svgSync(
              '<svg width="1" height="1"><rect width="1" height="1"/></svg>'),
          same(c));
      expect(() => c.svgSync(42), throwsArgumentError);
      expect(() => c.svgSync('<html/>'), throwsFormatException);
    });

    test('width/height options define the outermost viewport', () async {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      await doc.svg(
          '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>',
          const Svg2pdfOptions(width: 50, height: 20));
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('0 0 50 20 re'));
      expect(lines, contains('2 0 0 2 15 0 cm')); // xMidYMid meet
    });

    test('external style sheets and images are loaded with the loader',
        () async {
      final List<String> requested = <String>[];
      Future<Uint8List?> loader(String url) async {
        requested.add(url);
        if (url == 'a.css') {
          return Uint8List.fromList('.k { fill: lime }'.codeUnits);
        }
        if (url == 'x.css') {
          return Uint8List.fromList('.x { stroke: blue }'.codeUnits);
        }
        if (url == 'img.svg') {
          return Uint8List.fromList(
              '<svg viewBox="0 0 1 1"><rect width="1" height="1" fill="red"/></svg>'
                  .codeUnits);
        }
        return null;
      }

      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      await doc.svg(
          '<?xml-stylesheet href="x.css" type="text/css"?>'
          '<svg width="10" height="10"><link rel="stylesheet" href="a.css"/>'
          '<rect class="k x" width="5" height="5"/><image href="img.svg" width="4" height="4"/></svg>',
          Svg2pdfOptions(loadExternalStyleSheets: true, loadResource: loader));
      final List<String> lines = _lines(_pageContent(doc));
      expect(requested, containsAll(<String>['a.css', 'x.css', 'img.svg']));
      expect(lines, contains('0 1 0 rg'));
      expect(lines, contains('0 0 1 RG'));
      expect(lines, contains('1 0 0 rg'));

      // Without loadExternalStyleSheets, sheets are not requested.
      requested.clear();
      await JsPdf().svg(
          '<svg width="10" height="10"><link rel="stylesheet" href="a.css"/></svg>',
          Svg2pdfOptions(loadResource: loader));
      expect(requested, isEmpty);
    });

    test('same ids in several SVGs on one document do not clash', () async {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      for (final String color in <String>['red', 'blue']) {
        await doc.svg('<svg width="10" height="10"><linearGradient id="g">'
            '<stop offset="0" stop-color="$color"/><stop offset="1" stop-color="white"/>'
            '</linearGradient><rect width="10" height="10" fill="url(#g)"/></svg>');
      }
      final String content = _pageContent(doc);
      final List<String> shadings = RegExp(r'/(Sh\d+) sh')
          .allMatches(content)
          .map((Match m) => m.group(1)!)
          .toList();
      expect(shadings.length, 2);
      expect(shadings.toSet().length, 2);
    });

    test('CSS font shorthand is expanded (style sheets and inline)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 100 100">
  <style>.t { font: bold 12px/1.5 "Courier New", monospace }</style>
  <text class="t" x="1" y="20">a</text>
  <text style="font: italic 9px serif" x="1" y="40">b</text>
</svg>''', 0, 0, 100, 100);
      final List<String> lines = _lines(_pageContent(doc));
      final List<PdfFont> fonts = doc.fontsByKey.values.toList();
      String key(String ps) =>
          fonts.firstWhere((PdfFont f) => f.postScriptName == ps).key;
      expect(lines, contains('/${key('Courier-Bold')} 12 Tf'));
      expect(lines, contains('/${key('Times-Italic')} 9 Tf'));
    });

    test('markers honour orient and markerUnits', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <marker id="a" orient="auto" markerWidth="4" markerHeight="4"><path d="M0 0L4 2L0 4z"/></marker>
  <marker id="f" markerUnits="userSpaceOnUse" markerWidth="4" markerHeight="4"><path d="M0 0L4 2L0 4z"/></marker>
  <path d="M10 10 L10 50" stroke="black" stroke-width="2" marker-end="url(#a)"/>
  <path d="M20 10 L20 50" stroke="black" stroke-width="2" marker-end="url(#f)"/>
</svg>'''));
      // auto: rotated 90° and scaled by the stroke width.
      expect(lines, contains('0 2 -2 0 10 50 cm'));
      // orient defaults to 0 and userSpaceOnUse disables the scaling.
      expect(lines, contains('1 0 0 1 20 50 cm'));
    });
  });

  // ==========================================================================
  // Masks and filters (beyond svg2pdf.js)
  // ==========================================================================
  group('masks', () {
    test('luminance mask becomes a /Luminosity soft mask', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 100 100">
  <mask id="m"><rect x="0" y="0" width="50" height="100" fill="white"/></mask>
  <rect width="100" height="100" fill="red" mask="url(#m)"/>
</svg>''', 0, 0, 100, 100);
      final String out = doc.output() as String;
      final String content = _pageContent(doc);
      expect(
          out,
          matches(
              RegExp(r'/SMask << /Type /Mask /S /Luminosity /G \d+ 0 R >>')));
      expect(
          _count(
              out, '/Group << /Type /Group /S /Transparency /CS /DeviceRGB >>'),
          2);
      expect(content, matches(RegExp(r'q\n/SvgGS\d+ gs\n/SvgTG\d+ Do\nQ')));
      // The masked element is not painted directly on the page.
      expect(content, isNot(contains('1 0 0 rg')));
      // Form XObjects of the groups share the document resources.
      expect(out, matches(RegExp(r'/Resources \d+ 0 R')));
    });

    test('mask-type="alpha", maskUnits and maskContentUnits', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage('''
<svg viewBox="0 0 100 100">
  <mask id="a" mask-type="alpha" maskUnits="userSpaceOnUse" x="0" y="0" width="60" height="60">
    <rect width="100" height="100" fill-opacity="0.5"/>
  </mask>
  <mask id="b" maskContentUnits="objectBoundingBox"><circle cx="0.5" cy="0.5" r="0.5" fill="white"/></mask>
  <g mask="url(#a)"><rect width="100" height="100" fill="blue"/></g>
  <rect x="10" y="20" width="40" height="40" fill="green" mask="url(#b)"/>
  <rect width="10" height="10" mask="url(#missing)"/>
</svg>''', 0, 0, 100, 100);
      final String out = _norm(doc.output() as String);
      expect(out, contains('/S /Alpha'));
      expect(out, contains('/S /Luminosity'));
      // userSpaceOnUse region (0,0,60,60) clips the mask content ...
      expect(out, contains('0 0 60 60 re'));
      // ... default objectBoundingBox region is bbox ± 10%.
      expect(out, contains('6 16 48 48 re'));
      // objectBoundingBox content units map the unit circle onto the bbox.
      expect(out, contains('40 0 0 40 10 20 cm'));
      // a missing mask reference renders the element unmasked
      expect(_lines(_pageContent(doc)), contains('10 0 l'));
    });

    test('an empty mask region hides the element', () {
      final List<String> lines = _lines(_render('''
<svg viewBox="0 0 100 100">
  <mask id="m" width="0"><rect width="100" height="100" fill="white"/></mask>
  <rect width="30" height="30" fill="red" mask="url(#m)"/>
</svg>'''));
      expect(lines, isNot(contains('30 0 l')));
      expect(lines.join('\n'), isNot(contains('Do')));
    });
  });

  group('filters', () {
    const String filtered = '''
<svg viewBox="0 0 100 100">
  <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%" style="flood-color: red">
    <feGaussianBlur in="SourceAlpha" stdDeviation="2" result="blur"/>
    <feOffset dx="3" dy="3" result="off"/>
    <feMerge><feMergeNode in="off"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <rect x="10" y="10" width="50" height="20" fill="blue" filter="url(#shadow)"/>
</svg>''';

    test('with renderFilters: false filtered elements are drawn unfiltered',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvg(filtered, 0, 0,
          width: 100,
          height: 100,
          options: const Svg2pdfOptions(renderFilters: false));
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines, contains('0 0 1 rg'));
      expect(lines, contains('10 10 m'));
    });

    test('the renderer receives the parsed filter model', () {
      final _RecordingFilterRenderer renderer = _RecordingFilterRenderer();
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvg(filtered, 0, 0,
          width: 100,
          height: 100,
          options: Svg2pdfOptions(filterRenderer: renderer));
      expect(renderer.requests, hasLength(1));
      final SvgFilterRequest request = renderer.requests.single;
      final SvgFilterDefinition f = request.filter;
      expect(f.id, 'shadow');
      expect(f.filterUnits, 'objectBoundingBox');
      expect(f.primitives.map((SvgFilterPrimitive p) => p.type),
          <String>['feGaussianBlur', 'feOffset', 'feMerge']);
      expect(f.primitives.first.input, 'SourceAlpha');
      expect(f.primitives.first.attributes['stdDeviation'], '2');
      expect(f.primitives.last.children.map((SvgFilterPrimitive p) => p.input),
          <String>['off', 'SourceGraphic']);
      expect(request.boundingBox, <double>[10, 10, 50, 20]);
      expect(request.filterRegion, <double>[0, 6, 70, 28]);
      expect(request.element.localName, 'rect');
      // Returned false: drawn unfiltered.
      expect(_lines(_pageContent(doc)), contains('0 0 1 rg'));
    });

    test('a handling renderer replaces the element drawing', () {
      final _RecordingFilterRenderer renderer =
          _RecordingFilterRenderer(handle: true);
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvg(filtered, 0, 0,
          width: 100,
          height: 100,
          options: Svg2pdfOptions(filterRenderer: renderer));
      final List<String> lines = _lines(_pageContent(doc));
      expect(lines.any((String l) => l.startsWith('% filtered ')), isTrue);
      expect(lines, isNot(contains('0 0 1 rg')));
    });
  });
}
