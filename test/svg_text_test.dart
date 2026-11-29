/// Structural tests of the per-character SVG text layout (`rotate`,
/// coordinate lists, `<textPath>`, spacing) and of gradient / pattern paint
/// on text. Web-safe (no `dart:io`).
library;

import 'dart:math' as math;

import 'package:jspdf/src/fonts.dart';
import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/svg2pdf/svg2pdf.dart';
import 'package:test/test.dart';

/// A text show operation: text matrix and shown string.
class _Shown {
  final List<double> m;
  final String text;

  _Shown(this.m, this.text);

  double get x => m[4];
  double get y => m[5];

  /// Rotation of the glyph x axis in degrees (user space, y down).
  double get angle => math.atan2(m[1], m[0]) * 180 / math.pi;

  @override
  String toString() => '$text @ $m';
}

/// Renders [svg] at the origin of a pt document (user space = Tm space).
JsPdf _doc(String svg) {
  final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
  doc.svgSync(svg);
  return doc;
}

String _content(JsPdf doc) {
  final String out = doc.output() as String;
  final int start = out.indexOf('stream\n');
  final int end = out.indexOf('\nendstream', start);
  return out.substring(start + 7, end);
}

/// All `Tm` + `Tj` pairs of [content] in order.
List<_Shown> _shown(String content) {
  final List<String> lines = content.split('\n');
  final List<_Shown> result = <_Shown>[];
  List<double>? m;
  for (final String raw in lines) {
    final String line = raw.trim();
    if (line.endsWith(' Tm')) {
      m = line
          .substring(0, line.length - 3)
          .split(' ')
          .map((String v) => double.parse(v))
          .toList();
    } else if (line.endsWith(' Tj') && m != null) {
      String text = line.substring(0, line.length - 3);
      text = text.substring(1, text.length - 1);
      result.add(_Shown(m, text));
    }
  }
  return result;
}

/// Advance of [text] in Helvetica at [size].
double _width(JsPdf doc, String text, double size) =>
    doc.getStringUnitWidth(text,
        font: doc.getFont('helvetica', 'normal'),
        fontSize: size,
        charSpace: 0,
        doKerning: false) *
    size;

Matcher _near(double value, [double tolerance = 1e-3]) =>
    closeTo(value, tolerance);

void main() {
  group('rotate and coordinate lists', () {
    test('rotate gives every glyph its own text matrix; last value repeats',
        () {
      final JsPdf doc = _doc('<svg width="200" height="100" font-size="10" '
          'font-family="Arial"><text x="10" y="20" rotate="90 30">ABC</text>'
          '</svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.map((_Shown s) => s.text), <String>['A', 'B', 'C']);
      // rotate(90) in a y-down space with jsPDF's glyph flip.
      expect(shown[0].m, <Matcher>[
        _near(0),
        _near(1),
        _near(1),
        _near(0),
        _near(10),
        _near(20)
      ]);
      expect(shown[1].angle, _near(30));
      expect(shown[2].angle, _near(30)); // the last value repeats
      // glyphs advance along x (rotation is about each glyph origin)
      expect(shown[1].x, _near(10 + _width(doc, 'A', 10)));
      expect(shown[2].x, _near(10 + _width(doc, 'AB', 10)));
      expect(shown.every((_Shown s) => s.y == 20), isTrue);
    });

    test('x/y/dx/dy lists address single characters', () {
      final JsPdf doc = _doc('<svg width="200" height="100" font-size="10" '
          'font-family="Arial"><text x="10 30 50" y="20 25" dx="0 0 0 2" '
          'dy="0 0 0 -3">ABCD</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.map((_Shown s) => s.text), <String>['A', 'B', 'C', 'D']);
      expect(<double>[shown[0].x, shown[0].y], <Matcher>[_near(10), _near(20)]);
      expect(<double>[shown[1].x, shown[1].y], <Matcher>[_near(30), _near(25)]);
      expect(<double>[shown[2].x, shown[2].y], <Matcher>[_near(50), _near(25)]);
      expect(<double>[shown[3].x, shown[3].y],
          <Matcher>[_near(50 + _width(doc, 'C', 10) + 2), _near(22)]);
      // unrotated glyphs keep the plain text matrix
      expect(shown[0].m.sublist(0, 4), <double>[1, 0, 0, -1]);
    });

    test('characters without own positions are drawn as one run', () {
      final JsPdf doc = _doc('<svg width="200" height="100" font-size="10" '
          'font-family="Arial"><text x="10 40" y="20">ABCD</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.map((_Shown s) => s.text), <String>['A', 'BCD']);
      expect(shown[1].x, _near(40));
    });

    test('every absolute position starts an anchored chunk', () {
      final JsPdf doc = _doc('<svg width="200" height="100" font-size="10" '
          'font-family="Arial"><text x="100 100" y="20 40" '
          'text-anchor="middle">AB</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown[0].x, _near(100 - _width(doc, 'A', 10) / 2));
      expect(shown[1].x, _near(100 - _width(doc, 'B', 10) / 2));
      expect(shown[1].y, _near(40));
    });

    test('nested tspans: inner lists override, outer rotate resumes', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><text x="10" y="20" rotate="10">AB<tspan '
          'rotate="45" dx="5">CD</tspan>EF</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.map((_Shown s) => s.text).join(), 'ABCDEF');
      expect(shown.map((_Shown s) => s.angle.round()),
          <int>[10, 10, 45, 45, 10, 10]);
      // dx applies to the first character of the tspan only
      expect(shown[2].x, _near(10 + _width(doc, 'AB', 10) + 5));
      expect(shown[3].x, _near(10 + _width(doc, 'ABC', 10) + 5));
    });

    test('letter-spacing and word-spacing', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><text x="10" y="20" letter-spacing="2" '
          'word-spacing="5">ab cd</text></svg>');
      final String content = _content(doc);
      final List<_Shown> shown = _shown(content);
      expect(content, contains('2. Tc'));
      // the run breaks after the space (PDF Tw does not apply to every
      // encoding)
      expect(shown.map((_Shown s) => s.text), <String>['ab ', 'cd']);
      expect(shown[1].x, _near(10 + _width(doc, 'ab ', 10) + 3 * 2 + 5));
    });

    test('textLength with lengthAdjust="spacingAndGlyphs" scales glyphs', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><text x="10" y="20" textLength="100" '
          'lengthAdjust="spacingAndGlyphs">Hello</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      final double scale = 100 / _width(doc, 'Hello', 10);
      expect(shown.single.m[0], _near(scale));
      expect(shown.single.m[3], _near(-1));
    });

    test('textLength spacing applies to individually placed glyphs', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><text x="10" y="20" textLength="100" '
          'rotate="0 0 0 0 5">Hello</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      final double natural = _width(doc, 'Hello', 10);
      final double charSpace = (100 - natural) / 4;
      expect(shown.last.text, 'o');
      expect(shown.last.x, _near(10 + _width(doc, 'Hell', 10) + 4 * charSpace));
      expect(shown.last.x + _width(doc, 'o', 10), _near(110));
    });
  });

  group('textPath', () {
    test('glyphs follow a straight path from startOffset', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><defs><path id="p" d="M 10 50 L 210 50"/>'
          '</defs><text><textPath href="#p" startOffset="20">AB</textPath>'
          '</text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.map((_Shown s) => s.text), <String>['A', 'B']);
      expect(shown[0].m, <Matcher>[
        _near(1),
        _near(0),
        _near(0),
        _near(-1),
        _near(30),
        _near(50)
      ]);
      expect(shown[1].x, _near(30 + _width(doc, 'A', 10)));
    });

    test('glyphs are rotated to the tangent of a sloped path', () {
      final JsPdf doc = _doc('<svg width="300" height="300" font-size="10" '
          'font-family="Arial"><path id="p" d="M 0 0 L 200 200" fill="none"/>'
          '<text><textPath href="#p">AB</textPath></text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown[0].angle, _near(45));
      final double w = _width(doc, 'A', 10);
      expect(shown[1].x, _near(w / math.sqrt2));
      expect(shown[1].y, _near(w / math.sqrt2));
    });

    test('glyph midpoints lie on a circular path, tangent to it', () {
      final JsPdf doc = _doc('<svg width="400" height="400" font-size="12" '
          'font-family="Arial"><path id="c" d="M 100 200 A 100 100 0 1 1 '
          '300 200 A 100 100 0 1 1 100 200" fill="none"/><text><textPath '
          'xlink:href="#c" xmlns:xlink="http://www.w3.org/1999/xlink">'
          'Around the circle</textPath></text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.length, 'Around the circle'.length);
      for (final _Shown s in shown) {
        final double half = _width(doc, s.text, 12) / 2;
        final double mx = s.x + s.m[0] * half;
        final double my = s.y + s.m[1] * half;
        final double radius =
            math.sqrt((mx - 200) * (mx - 200) + (my - 200) * (my - 200));
        expect(radius, closeTo(100, 0.05), reason: '$s');
        // the glyph x axis is perpendicular to the radius
        final double dot = (s.m[0] * (mx - 200) + s.m[1] * (my - 200)) / radius;
        expect(dot, closeTo(0, 0.01), reason: '$s');
      }
    });

    test('startOffset %, text-anchor, dy and the path transform', () {
      final JsPdf doc = _doc('<svg width="300" height="300" font-size="10" '
          'font-family="Arial"><path id="p" d="M 0 0 L 200 0" '
          'transform="translate(50 60) rotate(90)"/><text><textPath href="#p" '
          'startOffset="50%" text-anchor="middle"><tspan dy="4">AB'
          '</tspan></textPath></text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown[0].angle, _near(90));
      final double w = _width(doc, 'AB', 10);
      // along the path (downwards), centered at 100; dy shifts to the
      // glyph's y axis (here: towards negative x)
      expect(shown[0].y, _near(60 + 100 - w / 2));
      expect(shown[0].x, _near(50 - 4));
    });

    test('glyphs off the end of the path are not drawn', () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><path id="p" d="M 10 50 L 40 50"/><text>'
          '<textPath href="#p">ABCDEFGH</textPath></text></svg>');
      final List<_Shown> shown = _shown(_content(doc));
      expect(shown.length, lessThan(8));
      for (final _Shown s in shown) {
        expect(s.x + _width(doc, s.text, 10) / 2, lessThanOrEqualTo(40));
      }
    });

    test('side="right" reverses the path and pathLength scales startOffset',
        () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial"><path id="p" d="M 10 50 L 210 50" '
          'pathLength="100"/><text><textPath href="#p" side="right" '
          'startOffset="10">A</textPath></text></svg>');
      final _Shown a = _shown(_content(doc)).single;
      expect(a.angle.abs(), _near(180));
      expect(a.x, _near(210 - 20));
    });
  });

  group('paint servers on text', () {
    const String defs = '<defs>'
        '<linearGradient id="g"><stop offset="0" stop-color="red"/>'
        '<stop offset="1" stop-color="blue"/></linearGradient>'
        '<linearGradient id="o"><stop offset="0" stop-color="red"/>'
        '<stop offset="1" stop-color="red" stop-opacity="0.2"/>'
        '</linearGradient>'
        '<pattern id="p" width="4" height="4" patternUnits="userSpaceOnUse">'
        '<rect width="2" height="4" fill="green"/></pattern></defs>';

    test('gradient fill clips to the glyphs and uses the text bounding box',
        () {
      final JsPdf doc = _doc('<svg width="300" height="100" font-size="10" '
          'font-family="Arial">$defs<text x="10" y="20" fill="url(#g)">'
          'Hello</text></svg>');
      final String content = _content(doc);
      expect(content, contains('7 Tr'));
      expect(content, contains('W n'));
      expect(content, matches(RegExp(r'/Sh\d+ sh')));
      final RegExpMatch m = RegExp(r'([-\d.]+) 0\. 0\. ([-\d.]+) ([-\d.]+) '
              r'([-\d.]+) cm\n/Sh\d+ sh')
          .firstMatch(content)!;
      final List<double> v = <double>[
        for (int i = 1; i <= 4; i++) double.parse(m.group(i)!)
      ];
      // objectBoundingBox: [x, y - ascent, width, ascent + descent]
      expect(v[0], _near(_width(doc, 'Hello', 10)));
      expect(v[1], _near(10 * (0.905 + 0.212)));
      expect(v[2], _near(10));
      expect(v[3], _near(20 - 9.05));
    });

    test('gradient stroke uses a /Pattern stroking color', () {
      final String content = _content(_doc(
          '<svg width="300" height="100" font-size="10" font-family="Arial">'
          '$defs<text x="10" y="20" fill="none" stroke="url(#g)">Hi</text>'
          '</svg>'));
      expect(content, matches(RegExp(r'/Pattern CS /SvgSP\d+ SCN\nBT')));
      expect(content, contains('1 Tr'));
      expect(content, isNot(contains('7 Tr')));
    });

    test('tiling pattern fill and stroke', () {
      final JsPdf doc = _doc(
          '<svg width="300" height="100" font-size="10" font-family="Arial">'
          '$defs<text x="10" y="20" fill="url(#p)" stroke="url(#p)">Hi'
          '</text></svg>');
      final String content = _content(doc);
      expect(content, contains('7 Tr'));
      expect(content, matches(RegExp(r'/Pattern cs\n/P\d+ scn')));
      expect(content, matches(RegExp(r'/Pattern CS /P\d+ SCN')));
      expect(content, contains('1 Tr'));
      expect(doc.output() as String, contains('/PatternType 1'));
    });

    test('varying stop opacities become a luminosity soft mask', () {
      final JsPdf doc = _doc(
          '<svg width="300" height="100" font-size="10" font-family="Arial">'
          '$defs<text x="10" y="20" fill="url(#o)">Hi</text>'
          '<rect x="10" y="40" width="50" height="20" fill="url(#o)"/></svg>');
      final String out = doc.output() as String;
      expect(out, contains('/S /Luminosity'));
      expect(out, contains('/ColorSpace /DeviceGray'));
      expect(RegExp(r'/SvgGS\d+ gs').allMatches(_content(doc)).length, 2);
    });

    test('rotated glyphs and tspans with a gradient fill', () {
      final String content = _content(_doc(
          '<svg width="300" height="100" font-size="10" font-family="Arial">'
          '$defs<text x="10" y="20">a<tspan fill="url(#g)" rotate="20">bc'
          '</tspan></text></svg>'));
      expect(RegExp('7 Tr').allMatches(content).length, 2);
      expect(RegExp(r'/Sh\d+ sh').allMatches(content).length, 2);
      expect(
          _shown(content).map((_Shown s) => s.text), <String>['a', 'b', 'c']);
    });

    test('inside clipPath the text only contributes to the clip', () {
      final String content = _content(_doc(
          '<svg width="300" height="100" font-size="10" font-family="Arial">'
          '$defs<clipPath id="c"><text x="10" y="20" rotate="10">'
          'Hi</text></clipPath><rect width="100" height="100" '
          'clip-path="url(#c)"/></svg>'));
      expect(RegExp('7 Tr').allMatches(content).length, 2);
    });
  });

  test('bounding box of rotated text covers the rotated glyph cells', () {
    final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
    doc.svgSync('<svg width="300" height="300" font-size="20" '
        'font-family="Arial"><defs><linearGradient id="g">'
        '<stop offset="0" stop-color="red"/><stop offset="1" '
        'stop-color="blue"/></linearGradient></defs><text x="100" y="100" '
        'rotate="90" fill="url(#g)">W</text></svg>');
    final String content = _content(doc);
    final RegExpMatch m =
        RegExp(r'([-\d.]+) 0\. 0\. ([-\d.]+) ([-\d.]+) ([-\d.]+) cm\n/Sh')
            .firstMatch(content)!;
    // rotated by 90°: the cell's height becomes its width
    expect(double.parse(m.group(1)!), _near(20 * (0.905 + 0.212)));
    final PdfFont font = doc.getFont('helvetica', 'normal');
    expect(double.parse(m.group(2)!),
        _near(doc.getStringUnitWidth('W', font: font, fontSize: 20) * 20));
  });
}
