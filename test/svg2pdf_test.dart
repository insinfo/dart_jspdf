/// Renders a subset of the svg2pdf.js test specs (`test/assets/svg2pdf/`,
/// MIT, © yWorks GmbH) and checks structural properties of the output.
///
/// The svg2pdf.js reference PDFs are not committed; visual comparison
/// against them was done while porting (see the porting notes). The mask
/// test at the end rasterizes the output with `pdftoppm` when available.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

const String _assets = 'test/assets/svg2pdf';

/// Loader resolving the URLs used by the specs (`/base/test/specs/...` and
/// paths relative to the spec directory).
Svg2pdfResourceLoader _loaderFor(String spec) {
  return (String url) async {
    String path;
    if (url.startsWith('/base/test/specs/')) {
      path = '$_assets/${url.substring('/base/test/specs/'.length)}';
    } else if (!url.contains(':') && !url.startsWith('/')) {
      path = '$_assets/$spec/$url';
    } else {
      return null;
    }
    final File file = File(path);
    return file.existsSync()
        ? Uint8List.fromList(file.readAsBytesSync())
        : null;
  };
}

double _px(String? value, double fallback) {
  final RegExpMatch? m = RegExp(r'^\s*([0-9.]+)').firstMatch(value ?? '');
  return m == null ? fallback : double.parse(m.group(1)!);
}

class _Rendered {
  final String output;
  final String content;

  _Rendered(this.output, this.content);
}

/// Renders spec [name] like the svg2pdf.js test runner does.
Future<_Rendered> _renderSpec(String name) async {
  final String svg = File('$_assets/$name/spec.svg').readAsStringSync();
  final SvgXmlElement root = parseSvgXml(svg).root;
  final double w = _px(root.attributes['width'], 500);
  final double h = _px(root.attributes['height'], 500);
  final JsPdf pdf = JsPdf(JsPdfOptions(
      orientation: w > h ? 'l' : 'p', unit: 'pt', format: <double>[w, h]));
  await pdf.svg(
      svg,
      Svg2pdfOptions(
          loadExternalStyleSheets: true, loadResource: _loaderFor(name)));
  final String output = pdf.output() as String;
  final int start = output.indexOf('stream\n');
  final int end = output.indexOf('\nendstream', start);
  return _Rendered(output, output.substring(start + 7, end));
}

int _count(String haystack, Pattern needle) =>
    needle.allMatches(haystack).length;

void _expectBalanced(String content) {
  final List<String> lines =
      content.split('\n').map((String l) => l.trim()).toList();
  expect(lines.where((String l) => l == 'q').length,
      lines.where((String l) => l == 'Q').length,
      reason: 'q/Q must be balanced');
}

/// Structural expectations per spec.
final Map<String, void Function(_Rendered r)> _checks =
    <String, void Function(_Rendered r)>{
  'rect': (_Rendered r) {
    expect(_count(r.content, RegExp(r' c\n')), greaterThan(0));
    expect(_count(r.content, '\nf\n'), 6); // rects without size are skipped
  },
  'polyline': (_Rendered r) {
    expect(_count(r.content, RegExp(r' l\n')), greaterThan(4));
  },
  'path-arc-support': (_Rendered r) {
    expect(_count(r.content, RegExp(r' c\n')), greaterThanOrEqualTo(4));
  },
  'transforms-parsing': (_Rendered r) {
    expect(_count(r.content, RegExp(r' cm\n')), greaterThan(5));
  },
  'gradient-units': (_Rendered r) {
    expect(r.output, contains('/ShadingType 2'));
    expect(_count(r.content, RegExp(r'/Sh\d+ sh')), greaterThan(1));
  },
  'gradient-percent-offset': (_Rendered r) {
    expect(r.output, contains('/ShadingType'));
  },
  'gradients-and-patterns-mixed': (_Rendered r) {
    expect(r.output, contains('/PatternType 1'));
    expect(r.output, contains('/ShadingType'));
  },
  'patterns': (_Rendered r) {
    expect(r.output, contains('/PatternType 1'));
    expect(r.content, contains('/Pattern cs'));
    // userSpaceOnUse patterns keep their own step (jsPDF `xStep || ...`).
    expect(r.output, isNot(contains('/XStep 0.')));
  },
  'pattern-units': (_Rendered r) {
    expect(r.content, contains('/Pattern cs'));
  },
  'clippath': (_Rendered r) {
    expect(r.content, contains('\nW\nn\n'));
  },
  'markers': (_Rendered r) {
    expect(r.output, contains('/Subtype /Form'));
    expect(_count(r.content, RegExp(r'/Xo\d+ Do')), greaterThan(10));
  },
  'svg-use': (_Rendered r) {
    expect(_count(r.content, RegExp(r'/Xo\d+ Do')), greaterThan(5));
  },
  'symbols': (_Rendered r) {
    expect(_count(r.content, RegExp(r'/Xo\d+ Do')), greaterThan(5));
  },
  'text-placement': (_Rendered r) {
    expect(_count(r.content, ' Tj'), greaterThan(30));
  },
  'nested-tspans': (_Rendered r) {
    expect(_count(r.content, ' Tj'), greaterThan(20));
  },
  'style-sheets': (_Rendered r) {
    // Every circle of the spec must end up green ("x-wins" semantics).
    expect(r.content, isNot(contains('1. 0. 0. rg')));
    expect(_count(r.content, '0. 0.5 0. rg'), greaterThanOrEqualTo(12));
  },
  'opacity-and-rgba': (_Rendered r) {
    expect(r.content, contains(' gs'));
  },
  'fill-rule': (_Rendered r) {
    expect(_count(r.content, '\nB*\n'), 2);
    expect(_count(r.content, '\nB\n'), 4);
  },
  'image-data-urls-base64-spaces': (_Rendered r) {
    expect(r.output, contains('/Subtype /Image'));
  },
  'image-svg-urls': (_Rendered r) {
    // all three SVG images (base64, URL-encoded, external file) render
    expect(_count(r.content, '1. 0. 0. rg'), greaterThanOrEqualTo(2));
    expect(r.content, contains('/Sh'));
  },
  'complete-flowchart1': (_Rendered r) {
    expect(_count(r.content, ' Tj'), greaterThan(15));
    expect(r.output, contains('/ShadingType'));
  },
  'xml-space': (_Rendered r) {
    expect(_count(r.content, ' Tj'), greaterThan(5));
  },
  'vertical-align': (_Rendered r) {
    expect(_count(r.content, ' Tj'), greaterThan(10));
  },
  'url-references-with-quotes': (_Rendered r) {
    expect(r.content, contains('/Sh'));
  },
  'current-color': (_Rendered r) {
    expect(r.output, contains('/ShadingType'));
  },
  'display-none-and-visibility-inheritance': (_Rendered r) {},
  'text-length': (_Rendered r) {
    expect(r.content, contains(' Tc'));
  },
  'attribute-style-precedence': (_Rendered r) {
    expect(r.content, isNot(contains('1. 0. 0. rg')));
  },
  'fill-and-stroke-rgba': (_Rendered r) {
    expect(r.content, contains(' gs'));
  },
};

void main() {
  group('svg2pdf.js specs', () {
    for (final MapEntry<String, void Function(_Rendered r)> entry
        in _checks.entries) {
      test(entry.key, () async {
        final _Rendered r = await _renderSpec(entry.key);
        _expectBalanced(r.content);
        entry.value(r);
      });
    }

    test('every bundled spec renders without exceptions (sync and async)',
        () async {
      for (final FileSystemEntity dir in Directory(_assets).listSync()) {
        if (dir is! Directory) continue;
        final String name =
            dir.uri.pathSegments[dir.uri.pathSegments.length - 2];
        final String svg = File('${dir.path}/spec.svg').readAsStringSync();
        await JsPdf(const JsPdfOptions(unit: 'pt')).svg(svg);
        JsPdf(const JsPdfOptions(unit: 'pt')).svgSync(svg);
        JsPdf(const JsPdfOptions(unit: 'pt'))
            .addSvgAsImage(svg, 10, 10, 100, 100);
        expect(name, isNotEmpty);
      }
    });
  });

  group('per-character text layout with an embedded font', () {
    JsPdf robotoDoc() {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf.addFileToVFS(
          'Roboto-Regular.ttf',
          latin1.decode(
              File('test/assets/Roboto-Regular.ttf').readAsBytesSync()));
      pdf.addFont('Roboto-Regular.ttf', 'Roboto', fontStyle: 'normal');
      return pdf;
    }

    List<List<String>> shown(String content) {
      final List<List<String>> result = <List<String>>[];
      final List<String> lines = content.split('\n');
      for (int i = 1; i < lines.length; i++) {
        if (lines[i].endsWith(' Tj') && lines[i - 1].endsWith(' Tm')) {
          result.add(<String>[lines[i - 1], lines[i]]);
        }
      }
      return result;
    }

    test('rotate, coordinate lists and textPath use Identity-H glyphs', () {
      final JsPdf pdf = robotoDoc();
      pdf.svgSync('<svg width="300" height="200" font-family="Roboto" '
          'font-size="10"><path id="p" d="M 10 100 L 210 100"/>'
          '<text x="10" y="20" rotate="90">AB</text>'
          '<text x="10 40" y="50">CDE</text>'
          '<text><textPath href="#p" startOffset="5">FG</textPath></text>'
          '</svg>');
      final String output = pdf.output() as String;
      final int start = output.indexOf('stream\n');
      final String content =
          output.substring(start + 7, output.indexOf('\nendstream', start));
      final List<List<String>> ops = shown(content);
      // A, B rotated; C; DE; F, G on the path
      expect(ops.length, 6);
      for (final List<String> op in ops) {
        expect(op[1], matches(RegExp(r'^<[0-9a-f]+> Tj$')));
      }
      expect(ops[0][0], startsWith('0. 1. 1. 0. 10. 20.'));
      expect(ops[2][0], endsWith(' 10. 50. Tm'));
      expect(ops[3][0], endsWith(' 40. 50. Tm'));
      expect(ops[3][1].length, ops[2][1].length + 4); // two glyphs
      expect(ops[4][0], endsWith(' 15. 100. Tm'));
      final PdfFont roboto = pdf.getFont('Roboto', 'normal');
      final double advanceF =
          pdf.getStringUnitWidth('F', font: roboto, fontSize: 10) * 10;
      final double gx = double.parse(ops[5][0].split(' ')[4]);
      expect(gx, closeTo(15 + advanceF, 1e-3));
    });
  });

  group('masks (rasterized with pdftoppm)', () {
    final bool hasPdftoppm = () {
      try {
        return Process.runSync('pdftoppm', <String>['-v']).exitCode == 0;
      } on Object {
        return false;
      }
    }();

    test('luminance and alpha masks, group opacity', () async {
      const String svg = '''
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20" viewBox="0 0 40 20">
  <mask id="lum"><rect width="10" height="20" fill="white"/><rect x="10" width="10" height="20" fill="#808080"/></mask>
  <mask id="alpha" mask-type="alpha"><rect x="20" width="10" height="20" fill="black"/></mask>
  <rect width="20" height="10" fill="red" mask="url(#lum)"/>
  <rect x="20" width="20" height="10" fill="blue" mask="url(#alpha)"/>
  <g opacity="0.5">
    <rect x="0" y="10" width="30" height="10" fill="green"/>
    <rect x="10" y="10" width="30" height="10" fill="green"/>
  </g>
</svg>''';
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          orientation: 'l', unit: 'pt', format: <double>[40, 20]));
      await pdf.svg(svg);
      final Directory tmp = Directory.systemTemp.createTempSync('svg2pdf_mask');
      try {
        final File file = File('${tmp.path}/mask.pdf')
          ..writeAsBytesSync(latin1.encode(pdf.output() as String));
        final ProcessResult result = Process.runSync('pdftoppm', <String>[
          '-r', '72', '-singlefile', file.path, '${tmp.path}/mask', //
        ]);
        expect(result.exitCode, 0);
        final _Ppm image =
            _Ppm.parse(File('${tmp.path}/mask.ppm').readAsBytesSync());
        expect(image.width, 40);
        // luminance: white -> opaque red, gray -> ~50% red over white
        expect(image.at(5, 5), _near(255, 0, 0));
        expect(image.at(15, 5), _near(255, 127, 127, tolerance: 40));
        // alpha: only x 20..30 visible
        expect(image.at(25, 5), _near(0, 0, 255));
        expect(image.at(35, 5), _near(255, 255, 255));
        // group opacity: the overlap is not darker than the rest
        expect(image.at(5, 15), image.at(20, 15));
        expect(image.at(20, 15), _near(127, 191, 127, tolerance: 40));
      } finally {
        tmp.deleteSync(recursive: true);
      }
    }, skip: hasPdftoppm ? false : 'pdftoppm not installed');
  });

  group('filters (rasterized with pdftoppm)', () {
    final bool hasPdftoppm = () {
      try {
        return Process.runSync('pdftoppm', <String>['-v']).exitCode == 0;
      } on Object {
        return false;
      }
    }();

    test('blur, drop shadow, color matrix, morphology, turbulence, lighting',
        () async {
      const String svg = '''
<svg xmlns="http://www.w3.org/2000/svg" width="300" height="200">
  <filter id="blur"><feGaussianBlur stdDeviation="4"/></filter>
  <filter id="shadow" x="-30%" y="-30%" width="160%" height="160%">
    <feGaussianBlur in="SourceAlpha" stdDeviation="1"/>
    <feOffset dx="10" dy="10" result="o"/>
    <feFlood flood-color="black" flood-opacity="0.5"/>
    <feComposite in2="o" operator="in"/>
    <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <filter id="gray" color-interpolation-filters="sRGB"><feColorMatrix type="saturate" values="0"/></filter>
  <filter id="dilate"><feMorphology operator="dilate" radius="4"/></filter>
  <filter id="noise" x="0" y="0" width="100%" height="100%"><feTurbulence baseFrequency="0.1" numOctaves="2"/></filter>
  <filter id="light" x="0" y="0" width="100%" height="100%" color-interpolation-filters="sRGB">
    <feDiffuseLighting lighting-color="#ff0000"><feDistantLight elevation="90"/></feDiffuseLighting>
  </filter>
  <circle cx="40" cy="40" r="25" fill="blue" filter="url(#blur)"/>
  <rect x="100" y="15" width="40" height="40" fill="red" filter="url(#shadow)"/>
  <rect x="180" y="15" width="40" height="40" fill="#ff0000" filter="url(#gray)"/>
  <rect x="30" y="110" width="40" height="40" fill="green" filter="url(#dilate)"/>
  <rect x="110" y="110" width="60" height="60" filter="url(#noise)"/>
  <rect x="200" y="110" width="60" height="60" filter="url(#light)"/>
</svg>''';
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          orientation: 'l', unit: 'pt', format: <double>[300, 200]));
      await pdf.svg(svg);
      final Directory tmp =
          Directory.systemTemp.createTempSync('svg2pdf_filters');
      try {
        final File file = File('${tmp.path}/filters.pdf')
          ..writeAsBytesSync(latin1.encode(pdf.output() as String));
        final ProcessResult result = Process.runSync('pdftoppm', <String>[
          '-r', '72', '-singlefile', file.path, '${tmp.path}/filters', //
        ]);
        expect(result.exitCode, 0);
        final _Ppm image =
            _Ppm.parse(File('${tmp.path}/filters.ppm').readAsBytesSync());
        // blur: solid centre, soft edge
        expect(image.at(40, 40), _near(0, 0, 255, tolerance: 20));
        final List<int> edge = image.at(40, 15);
        expect(edge[2], greaterThan(200));
        expect(edge[0], inInclusiveRange(60, 200));
        // drop shadow: red vector shape, grey shadow offset by (10, 10)
        expect(image.at(120, 35), _near(255, 0, 0));
        expect(image.at(145, 60), _near(127, 127, 127, tolerance: 25));
        expect(image.at(95, 35), _near(255, 255, 255));
        // saturate(0) of red: luminance grey (54)
        expect(image.at(200, 35), _near(54, 54, 54, tolerance: 6));
        // dilate: grows the square by 4
        expect(image.at(28, 130), _near(0, 128, 0, tolerance: 6));
        expect(image.at(24, 130), _near(255, 255, 255));
        // turbulence: varied colours inside the rect
        final Set<int> values = <int>{
          for (int x = 112; x < 168; x += 4) image.at(x, 140)[0],
        };
        expect(values.length, greaterThan(4));
        // diffuse lighting from straight above: lighting colour
        expect(image.at(230, 140), _near(255, 0, 0, tolerance: 6));
      } finally {
        tmp.deleteSync(recursive: true);
      }
    }, skip: hasPdftoppm ? false : 'pdftoppm not installed');
  });
}

Matcher _near(int r, int g, int b, {int tolerance = 12}) =>
    predicate<List<int>>(
        (List<int> c) =>
            (c[0] - r).abs() <= tolerance &&
            (c[1] - g).abs() <= tolerance &&
            (c[2] - b).abs() <= tolerance,
        'rgb($r, $g, $b) ± $tolerance');

/// Minimal binary PPM (P6) reader.
class _Ppm {
  final int width;
  final int height;
  final Uint8List data;

  _Ppm(this.width, this.height, this.data);

  static _Ppm parse(Uint8List bytes) {
    int pos = 0;
    String token() {
      while (bytes[pos] == 0x20 ||
          bytes[pos] == 0x0A ||
          bytes[pos] == 0x0D ||
          bytes[pos] == 0x09) {
        pos++;
      }
      final int start = pos;
      while (bytes[pos] != 0x20 &&
          bytes[pos] != 0x0A &&
          bytes[pos] != 0x0D &&
          bytes[pos] != 0x09) {
        pos++;
      }
      return String.fromCharCodes(bytes.sublist(start, pos));
    }

    expect(token(), 'P6');
    final int w = int.parse(token());
    final int h = int.parse(token());
    token(); // max value
    pos++; // single whitespace
    return _Ppm(w, h, Uint8List.sublistView(bytes, pos));
  }

  List<int> at(int x, int y) {
    final int i = (y * width + x) * 3;
    return <int>[data[i], data[i + 1], data[i + 2]];
  }
}
