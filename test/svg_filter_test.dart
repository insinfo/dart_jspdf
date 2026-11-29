// ignore_for_file: prefer_interpolation_to_compose_strings
/// Tests of the built-in raster SVG filter renderer (VM and Web).
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:jspdf/src/svg2pdf/svg2pdf.dart' show SvgNode;
import 'package:test/test.dart';

/// 1×1 opaque red PNG.
const String _redPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVQI12P4z8AAAAMBAQAY3Y2wAAAAAElFTkSuQmCC';

class _Result {
  RasterImage? image;
  double scaleX = 0;
  double scaleY = 0;
  String content = '';
  String output = '';

  /// RGBA of pixel (x, y).
  List<int> at(int x, int y) {
    final RasterImage img = image!;
    final int i = (y * img.width + x) * 4;
    return img.rgba.sublist(i, i + 4);
  }

  int alpha(int x, int y) => at(x, y)[3];
}

/// Renders [body] inside a 100×100 SVG; filters with
/// `filterUnits="userSpaceOnUse" x=0 y=0 width=100 height=100` and
/// resolution 1 give 1 pixel per user unit with pixel = user coordinates.
_Result _render(String body,
    {double resolution = 1, bool vectorSourceGraphic = true}) {
  final _Result result = _Result();
  final JsPdf doc =
      JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 100]));
  doc.svgSync(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">$body</svg>',
      Svg2pdfOptions(
          filterRenderer: RasterSvgFilterRenderer(
              resolution: resolution,
              vectorSourceGraphic: vectorSourceGraphic,
              onResult:
                  (SvgFilterRequest r, RasterImage img, double kx, double ky) {
                result
                  ..image = img
                  ..scaleX = kx
                  ..scaleY = ky;
              })));
  final String out = doc.output() as String;
  final int start = out.indexOf('stream\n');
  final int end = out.indexOf('\nendstream', start);
  result
    ..output = out
    ..content = out.substring(start + 7, end);
  return result;
}

/// A filter covering the whole 100×100 canvas.
String _filter(String primitives, {String attrs = ''}) =>
    '<filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" '
    'height="100" $attrs>$primitives</filter>';

const String _srgb = 'color-interpolation-filters="sRGB"';

Matcher _rgba(int r, int g, int b, int a, {int tolerance = 2}) =>
    predicate<List<int>>(
        (List<int> c) =>
            (c[0] - r).abs() <= tolerance &&
            (c[1] - g).abs() <= tolerance &&
            (c[2] - b).abs() <= tolerance &&
            (c[3] - a).abs() <= tolerance,
        'rgba($r, $g, $b, $a) ± $tolerance');

void main() {
  test('JPEG and BMP images inside filtered content are decoded', () {
    final Uint8List rgba = Uint8List(16 * 16 * 4);
    for (int i = 0; i < 16 * 16; i++) {
      rgba[i * 4] = 220;
      rgba[i * 4 + 3] = 255;
    }
    final Uint8List jpeg = JpegEncoder(95).encode(rgba, 16, 16);
    final _Result result =
        _render('${_filter('<feOffset dx="0" dy="0"/>', attrs: _srgb)}'
            '<image x="0" y="0" width="100" height="100" filter="url(#f)" '
            'href="data:image/jpeg;base64,${base64.encode(jpeg)}"/>');
    final RasterImage image = result.image!;
    final int o = ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
    // Red, not the neutral grey placeholder used for undecodable images.
    expect(image.rgba[o], greaterThan(200));
    expect(image.rgba[o + 1], lessThan(30));
    expect(image.rgba[o + 2], lessThan(30));
  });

  group('grid and source graphic', () {
    test('one pixel per user unit at resolution 1', () {
      final _Result r = _render(_filter('<feOffset/>') +
          '<rect x="10" y="20" width="30" height="40" fill="red" filter="url(#f)"/>');
      expect(r.image!.width, 100);
      expect(r.scaleX, 1);
      expect(r.at(10, 20), _rgba(255, 0, 0, 255));
      expect(r.at(39, 59), _rgba(255, 0, 0, 255));
      expect(r.alpha(9, 20), 0);
      expect(r.alpha(40, 20), 0);
      expect(r.alpha(10, 60), 0);
    });

    test('resolution scales the raster', () {
      final _Result r = _render(
          _filter('<feOffset/>') +
              '<rect width="10" height="10" filter="url(#f)"/>',
          resolution: 3);
      expect(r.image!.width, 300);
      expect(r.scaleX, 3);
    });

    test('gradients, strokes, groups and use are rasterized', () {
      final _Result r = _render(_filter('<feOffset/>') +
          '<linearGradient id="g"><stop offset="0" stop-color="#000"/>'
              '<stop offset="1" stop-color="#fff"/></linearGradient>'
              '<rect id="r" width="10" height="10" fill="blue"/>'
              '<g filter="url(#f)">'
              '<rect x="0" y="0" width="100" height="20" fill="url(#g)"/>'
              '<line x1="0" y1="50" x2="100" y2="50" stroke="lime" stroke-width="4"/>'
              '<use href="#r" x="80" y="80"/></g>');
      // gradient: dark on the left, light on the right
      expect(r.at(2, 10)[0], lessThan(20));
      expect(r.at(97, 10)[0], greaterThan(235));
      expect(r.at(50, 10)[0], closeTo(128, 6));
      expect(r.at(50, 49), _rgba(0, 255, 0, 255));
      expect(r.alpha(50, 53), 0);
      expect(r.at(85, 85), _rgba(0, 0, 255, 255));
    });
  });

  group('primitives', () {
    test('feFlood (sRGB and linearRGB round trip)', () {
      final _Result s = _render(_filter(
              '<feFlood flood-color="#ff0000" flood-opacity="0.5"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(s.at(50, 50), _rgba(255, 0, 0, 128));
      final _Result l = _render(_filter('<feFlood flood-color="#808080"/>') +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(l.at(50, 50), _rgba(128, 128, 128, 255, tolerance: 4));
    });

    test('feOffset moves the input', () {
      final _Result r = _render(_filter('<feOffset dx="5" dy="-3"/>') +
          '<rect x="10" y="10" width="10" height="10" fill="red" filter="url(#f)"/>');
      expect(r.alpha(15, 7), 255);
      expect(r.alpha(24, 16), 255);
      expect(r.alpha(12, 12), 0);
      expect(r.alpha(15, 17), 0);
    });

    test('feGaussianBlur spreads alpha, keeps the mass', () {
      final _Result r = _render(_filter('<feGaussianBlur stdDeviation="4"/>') +
          '<rect x="30" y="30" width="40" height="40" filter="url(#f)"/>');
      // At the edge of a large rect the blurred alpha is about 50%.
      expect(r.alpha(30, 50), closeTo(128, 12));
      expect(r.alpha(50, 50), 255);
      expect(r.alpha(20, 50), lessThan(20));
      int sum = 0;
      for (int i = 3; i < r.image!.rgba.length; i += 4) {
        sum += r.image!.rgba[i];
      }
      expect(sum / 255, closeTo(1600, 60));
    });

    test('negative stdDeviation disables rendering of the element', () {
      final _Result r = _render(_filter('<feGaussianBlur stdDeviation="-1"/>') +
          '<rect width="10" height="10" fill="red" filter="url(#f)"/>');
      expect(r.image, isNull);
      expect(r.content, isNot(contains('1. 0. 0. rg')));
    });

    test('feDropShadow', () {
      final _Result r = _render(
          _filter(
                  '<feDropShadow dx="10" dy="10" stdDeviation="0.01" '
                  'flood-color="blue" flood-opacity="0.5"/>',
                  attrs: _srgb) +
              '<rect x="10" y="10" width="20" height="20" fill="red" filter="url(#f)"/>',
          vectorSourceGraphic: false);
      expect(r.at(15, 15), _rgba(255, 0, 0, 255));
      expect(r.at(35, 35), _rgba(0, 0, 255, 128, tolerance: 3));
    });

    test('feMerge stacks bottom to top', () {
      final _Result r = _render(_filter(
              '<feFlood flood-color="red" result="a"/>'
              '<feFlood flood-color="blue" flood-opacity="0.5" result="b"/>'
              '<feMerge><feMergeNode in="a"/><feMergeNode in="b"/></feMerge>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.at(50, 50), _rgba(128, 0, 127, 255));
    });

    test('feBlend multiply and feComposite operators', () {
      String two(String op) => _filter(
          '<feFlood flood-color="#ff8000" result="a"/>'
          '<feFlood flood-color="#80ff00" flood-opacity="0.5" result="b"/>'
          '$op',
          attrs: _srgb);
      final _Result m = _render(
          two('<feBlend in="b" in2="a" mode="multiply"/>') +
              '<rect width="1" height="1" filter="url(#f)"/>');
      // co = cs(1-ab) + cb(1-as) + as·ab·cs·cb with as = .5, ab = 1
      expect(m.at(50, 50), _rgba(191, 128, 0, 255));
      final _Result a = _render(
          two('<feComposite in="a" in2="b" operator="arithmetic" k2="0.5" k3="0.5"/>') +
              '<rect width="1" height="1" filter="url(#f)"/>');
      // premultiplied: .5·(1,.5,0,1) + .5·(.25,.5,0,.5) = (.625,.5,0,.75)
      expect(a.at(50, 50), _rgba(213, 170, 0, 191));
      final _Result i = _render(
          two('<feComposite in="a" in2="b" operator="in"/>') +
              '<rect width="1" height="1" filter="url(#f)"/>');
      expect(i.at(50, 50), _rgba(255, 128, 0, 128));
    });

    test('feColorMatrix types', () {
      String cm(String attrs) => _filter(
          '<feFlood flood-color="red"/>'
          '<feColorMatrix $attrs/>',
          attrs: _srgb);
      final _Result s = _render(cm('type="saturate" values="0"') +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(s.at(50, 50), _rgba(54, 54, 54, 255));
      final _Result l = _render(cm('type="luminanceToAlpha"') +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(l.alpha(50, 50), closeTo(0.2125 * 255, 2));
      final _Result m = _render(
          cm('type="matrix" values="0 0 0 0 0  1 0 0 0 0  0 0 0 0 0  0 0 0 1 0"') +
              '<rect width="1" height="1" filter="url(#f)"/>');
      expect(m.at(50, 50), _rgba(0, 255, 0, 255));
      final _Result h = _render(cm('type="hueRotate" values="0"') +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(h.at(50, 50), _rgba(255, 0, 0, 255));
    });

    test('feComponentTransfer functions', () {
      final _Result r = _render(_filter(
              '<feFlood flood-color="white"/><feComponentTransfer>'
              '<feFuncR type="linear" slope="0.5"/>'
              '<feFuncG type="table" tableValues="1 0"/>'
              '<feFuncB type="gamma" amplitude="0.5" exponent="2" offset="0.1"/>'
              '<feFuncA type="discrete" tableValues="0.25"/>'
              '</feComponentTransfer>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.at(50, 50), _rgba(128, 0, 153, 64));
    });

    test('feMorphology erode and dilate', () {
      String m(String op) =>
          _filter('<feMorphology operator="$op" radius="2"/>') +
          '<rect x="20" y="20" width="20" height="20" filter="url(#f)"/>';
      final _Result e = _render(m('erode'));
      expect(e.alpha(22, 30), 255);
      expect(e.alpha(21, 30), 0);
      expect(e.alpha(37, 30), 255);
      expect(e.alpha(38, 30), 0);
      final _Result d = _render(m('dilate'));
      expect(d.alpha(18, 30), 255);
      expect(d.alpha(17, 30), 0);
      expect(d.alpha(41, 30), 255);
      expect(d.alpha(42, 30), 0);
    });

    test('feTile repeats the input subregion', () {
      final _Result r = _render(_filter(
              '<feFlood flood-color="red" x="0" y="0" width="10" height="10" result="t"/>'
              '<feOffset in="t" dx="5" result="o"/>'
              '<feFlood flood-color="blue" x="0" y="0" width="10" height="10"/>'
              '<feMerge result="m"><feMergeNode/><feMergeNode in="o"/></feMerge>'
              '<feTile in="m"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      for (final int base in <int>[0, 10, 50, 90]) {
        expect(r.at(base + 2, base + 3), _rgba(0, 0, 255, 255));
        expect(r.at(base + 7, base + 3), _rgba(255, 0, 0, 255));
      }
    });

    test('feImage with a data URL fills its subregion', () {
      final _Result r = _render(_filter(
              '<feImage href="data:image/png;base64,$_redPng" x="20" y="20" '
              'width="30" height="10" preserveAspectRatio="none"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.at(25, 25), _rgba(255, 0, 0, 255));
      expect(r.alpha(55, 25), 0);
      expect(r.alpha(25, 35), 0);
    });

    test('feImage referencing an element', () {
      final _Result r = _render(_filter('<feImage href="#c"/>', attrs: _srgb) +
          '<defs><circle id="c" cx="70" cy="70" r="10" fill="lime"/></defs>'
              '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.at(70, 70), _rgba(0, 255, 0, 255));
      expect(r.alpha(50, 50), 0);
    });

    test('feTurbulence is deterministic, seeded and stitchable', () {
      String t(String attrs) =>
          _filter(
              '<feTurbulence baseFrequency="0.05" numOctaves="2" $attrs/>') +
          '<rect width="1" height="1" filter="url(#f)"/>';
      final _Result a = _render(t('seed="1"'));
      final _Result b = _render(t('seed="1"'));
      final _Result c = _render(t('seed="7"'));
      expect(a.image!.rgba, b.image!.rgba);
      expect(a.image!.rgba, isNot(c.image!.rgba));
      // turbulence values are |noise| sums: some variation, all opaque-ish
      final Set<int> reds = <int>{
        for (int x = 0; x < 100; x += 7) a.at(x, 40)[0],
      };
      expect(reds.length, greaterThan(5));
      final _Result f = _render(t('type="fractalNoise" seed="3"'));
      int sum = 0;
      for (int i = 3; i < f.image!.rgba.length; i += 4) {
        sum += f.image!.rgba[i];
      }
      // fractal noise alpha is centred on 50%
      expect(sum / (100 * 100), closeTo(128, 25));
      // stitchTiles: the 25 px tile at frequency 0.08 repeats seamlessly
      final _Result s = _render(_filter(
              '<feTurbulence baseFrequency="0.08" '
              'stitchTiles="stitch" x="0" y="0" width="25" height="25" result="t"/>'
              '<feTile in="t"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      int jump = 0;
      int inner = 0;
      for (int y = 0; y < 25; y++) {
        jump += (s.at(24, y)[0] - s.at(25, y)[0]).abs();
        inner += (s.at(12, y)[0] - s.at(13, y)[0]).abs();
      }
      expect(jump, lessThan(inner * 3 + 200));
    });

    test('feDisplacementMap', () {
      // scale 0: identity
      final _Result id = _render(_filter(
              '<feFlood flood-color="#ff0000" result="map"/>'
              '<feDisplacementMap in="SourceGraphic" in2="map" scale="0"/>',
              attrs: _srgb) +
          '<rect x="10" y="10" width="10" height="10" fill="blue" filter="url(#f)"/>');
      expect(id.at(15, 15), _rgba(0, 0, 255, 255));
      // R = 1 → displacement x = scale·(1 − .5) = +10: P'(x) = P(x + 10)
      final _Result d = _render(_filter(
              '<feFlood flood-color="#ff0000" result="map"/>'
              '<feDisplacementMap in="SourceGraphic" in2="map" scale="20" '
              'xChannelSelector="R" yChannelSelector="B"/>',
              attrs: _srgb) +
          '<rect x="30" y="30" width="10" height="20" fill="blue" filter="url(#f)"/>');
      // B = 0 → y displacement −10.
      expect(d.at(25, 45), _rgba(0, 0, 255, 255));
      expect(d.alpha(35, 25), 0);
      expect(d.alpha(35, 35), 0);
    });

    test('feConvolveMatrix identity and box kernels', () {
      final _Result id = _render(_filter(
              '<feConvolveMatrix kernelMatrix="0 0 0 0 1 0 0 0 0"/>') +
          '<rect x="10" y="10" width="10" height="10" fill="red" filter="url(#f)"/>');
      expect(id.alpha(10, 10), 255);
      expect(id.alpha(9, 10), 0);
      final _Result box = _render(_filter(
              '<feConvolveMatrix order="3" kernelMatrix="1 1 1 1 1 1 1 1 1"/>') +
          '<rect x="10" y="10" width="10" height="10" fill="red" filter="url(#f)"/>');
      // corner pixel: 4 of 9 samples inside
      expect(box.alpha(10, 10), closeTo(4 / 9 * 255, 2));
      expect(box.alpha(9, 9), closeTo(1 / 9 * 255, 2));
      expect(box.alpha(15, 15), 255);
      expect(
          () => _render(_filter('<feConvolveMatrix kernelMatrix="1 2"/>') +
              '<rect width="5" height="5" filter="url(#f)"/>'),
          returnsNormally);
    });

    test('feDiffuseLighting and feSpecularLighting', () {
      // flat surface lit from straight above: N·L = 1
      final _Result d = _render(_filter(
              '<feDiffuseLighting diffuseConstant="0.5" lighting-color="#ff8040">'
              '<feDistantLight azimuth="0" elevation="90"/></feDiffuseLighting>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(d.at(50, 50), _rgba(128, 64, 32, 255));
      // elevation 30°: N·L = sin 30° = .5
      final _Result d30 = _render(_filter(
              '<feDiffuseLighting lighting-color="white">'
              '<feDistantLight azimuth="0" elevation="30"/></feDiffuseLighting>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(d30.at(50, 50), _rgba(128, 128, 128, 255));
      // specular: H = (0,0,1) → ks·Lr, alpha = max channel
      final _Result s = _render(_filter(
              '<feSpecularLighting specularConstant="0.5" specularExponent="10" '
              'lighting-color="white"><feDistantLight elevation="90"/>'
              '</feSpecularLighting>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(s.at(50, 50), _rgba(255, 255, 255, 128));
      // a point light right above a pixel lights it fully (diffuse)
      final _Result p = _render(_filter(
              '<feDiffuseLighting lighting-color="white">'
              '<fePointLight x="30.5" y="40.5" z="10"/></feDiffuseLighting>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(p.at(30, 40)[0], greaterThan(250));
      expect(p.at(90, 90)[0], lessThan(40));
      // spot light: outside the cone is black
      final _Result sp = _render(_filter(
              '<feDiffuseLighting lighting-color="white">'
              '<feSpotLight x="50" y="50" z="20" pointsAtX="50" pointsAtY="50" '
              'pointsAtZ="0" limitingConeAngle="20"/></feDiffuseLighting>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(sp.at(50, 50)[0], greaterThan(250));
      expect(sp.at(80, 50)[0], 0);
    });

    test('unknown primitives yield transparent black', () {
      final _Result r = _render(_filter('<feFancy/>') +
          '<rect width="100" height="100" fill="red" filter="url(#f)"/>');
      expect(r.image!.isTransparent, isTrue);
      expect(r.content, isNot(contains('1. 0. 0. rg')));
      expect(r.content, isNot(contains(' Do')));
    });
  });

  group('graph wiring and units', () {
    test('results are referenced by name; default input is the previous result',
        () {
      final _Result r = _render(_filter(
              '<feFlood flood-color="red" result="red"/>'
              '<feFlood flood-color="blue"/>' // default chain: blue
              '<feOffset dx="0"/>' // input: previous (blue)
              '<feMerge><feMergeNode/><feMergeNode in="red"/></feMerge>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.at(50, 50), _rgba(255, 0, 0, 255));
      final _Result unknown = _render(_filter(
              '<feFlood flood-color="lime"/><feOffset in="nope"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(unknown.at(50, 50), _rgba(0, 255, 0, 255));
      final _Result first = _render(_filter('<feOffset dx="1"/>') +
          '<rect x="10" y="10" width="5" height="5" fill="red" filter="url(#f)"/>');
      expect(first.at(11, 10), _rgba(255, 0, 0, 255)); // SourceGraphic
    });

    test('SourceAlpha is black with the source alpha', () {
      final _Result r = _render(_filter('<feOffset in="SourceAlpha"/>') +
          '<rect x="10" y="10" width="5" height="5" fill="red" '
              'fill-opacity="0.5" filter="url(#f)"/>');
      expect(r.at(12, 12), _rgba(0, 0, 0, 128));
    });

    test('primitive subregions clip results', () {
      final _Result r = _render(_filter(
              '<feFlood flood-color="red" x="10" y="20" width="30" height="40"/>',
              attrs: _srgb) +
          '<rect width="1" height="1" filter="url(#f)"/>');
      expect(r.alpha(10, 20), 255);
      expect(r.alpha(39, 59), 255);
      expect(r.alpha(9, 30), 0);
      expect(r.alpha(40, 30), 0);
      expect(r.alpha(20, 60), 0);
    });

    test('objectBoundingBox filter region and primitiveUnits', () {
      final _Result r = _render(
          '<filter id="f" primitiveUnits="objectBoundingBox" $_srgb>'
          '<feOffset dx="0.1" dy="0.5"/></filter>'
          '<rect x="20" y="20" width="50" height="10" fill="red" filter="url(#f)"/>');
      // filter region: bbox ± 10% → 60 × 12 px starting at (15, 19)
      expect(r.image!.width, 60);
      expect(r.image!.height, 12);
      // dx = 0.1 × 50 = 5, dy = 0.5 × 10 = 5 (clipped by the region)
      expect(r.alpha(5 + 5, 1 + 5), 255);
      expect(r.alpha(5 + 4, 1 + 5), 0);
      expect(r.alpha(10, 5), 0);
    });

    test('an empty filter region hides the element', () {
      final _Result r = _render('<filter id="f" width="0"><feOffset/></filter>'
          '<rect width="10" height="10" fill="red" filter="url(#f)"/>');
      expect(r.content, isNot(contains('1. 0. 0. rg')));
    });

    test('linearRGB (default) vs sRGB interpolation', () {
      String blur(String attrs) =>
          _filter('<feGaussianBlur stdDeviation="3"/>', attrs: attrs) +
          '<rect x="0" y="0" width="50" height="100" fill="white"/>'
              '<g filter="url(#f)"><rect width="50" height="100" fill="#ff0000"/>'
              '<rect x="50" width="50" height="100" fill="#0000ff"/></g>';
      final List<int> lin = _render(blur('')).at(50, 50);
      final List<int> srgb = _render(blur(_srgb)).at(50, 50);
      // half red / half blue: linear interpolation is brighter
      expect(srgb[0], inInclusiveRange(95, 135));
      expect(lin[0], greaterThan(srgb[0] + 30));
    });
  });

  group('PDF output', () {
    test('drop shadow: raster below, SourceGraphic as vector on top', () {
      final _Result r = _render(
          '<filter id="s" x="-20%" y="-20%" width="160%" height="160%">'
          '<feGaussianBlur in="SourceAlpha" stdDeviation="3"/>'
          '<feOffset dx="4" dy="4" result="o"/>'
          '<feFlood flood-color="black" flood-opacity="0.5"/>'
          '<feComposite in2="o" operator="in"/>'
          '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>'
          '</filter>'
          '<rect x="10" y="10" width="40" height="30" fill="red" filter="url(#s)"/>'
          '<text x="10" y="80" fill="blue" filter="url(#s)">Hi</text>');
      final String c = r.content;
      final int image = c.indexOf(RegExp(r'/SvgFx\d+ Do'));
      final int vector = c.indexOf('1. 0. 0. rg');
      expect(image, greaterThan(-1));
      expect(vector, greaterThan(image)); // vector drawn after the shadow
      expect(c, contains('(Hi) Tj'));
      expect(RegExp(r'/SvgFx\d+ Do').allMatches(c).length, 2);
      expect(r.output, contains('/SMask'));
      expect(r.output, contains('/Subtype /Image'));
      // the raster holds only the shadow (no red pixels)
      bool anyRed = false;
      for (int i = 0; i < r.image!.rgba.length; i += 4) {
        if (r.image!.rgba[i] > 128 && r.image!.rgba[i + 3] > 0) anyRed = true;
      }
      expect(anyRed, isFalse);
    });

    test('feDropShadow alone also keeps the vector source', () {
      final _Result r = _render('<filter id="d"><feDropShadow/></filter>'
          '<rect x="10" y="10" width="40" height="30" fill="red" filter="url(#d)"/>');
      expect(r.content, matches(RegExp(r'/SvgFx\d+ Do[\s\S]*1\. 0\. 0\. rg')));
    });

    test('other filters are drawn as a single image', () {
      final _Result r = _render(
          '<filter id="b"><feGaussianBlur stdDeviation="2"/></filter>'
          '<rect x="10" y="10" width="40" height="30" fill="red" filter="url(#b)"/>');
      expect(r.content, contains(' Do'));
      expect(r.content, isNot(contains('1. 0. 0. rg')));
    });

    test('renderFilters: false draws unfiltered vector content', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.svgSync(
          '<svg width="100" height="100"><filter id="b"><feGaussianBlur stdDeviation="2"/></filter>'
          '<rect width="40" height="30" fill="red" filter="url(#b)"/></svg>',
          const Svg2pdfOptions(renderFilters: false));
      final String out = doc.output() as String;
      expect(out, isNot(contains('/SvgFx')));
      expect(out, contains('1. 0. 0. rg'));
    });

    test('filters are rendered by default (addSvgAsImage)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.addSvgAsImage(
          '<svg viewBox="0 0 100 100"><filter id="b"><feGaussianBlur stdDeviation="2"/></filter>'
          '<circle cx="50" cy="50" r="30" fill="red" filter="url(#b)"/></svg>',
          0,
          0,
          200,
          200);
      expect(doc.output() as String, contains('/SvgFx'));
    });

    test('nested filters inside the filtered subtree', () {
      final _Result r = _render(_filter('<feOffset dx="10"/>') +
          '<filter id="inner" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100">'
              '<feOffset dx="5"/></filter>'
              '<g filter="url(#f)"><rect x="10" y="10" width="5" height="5" '
              'fill="red" filter="url(#inner)"/></g>');
      expect(r.alpha(25, 12), 255);
      expect(r.alpha(16, 12), 0);
    });

    test('request exposes the node', () {
      SvgNode? node;
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.svgSync(
          '<svg width="10" height="10"><filter id="b"><feOffset/></filter>'
          '<rect width="4" height="4" filter="url(#b)"/></svg>',
          Svg2pdfOptions(
              filterRenderer: RasterSvgFilterRenderer(
                  onResult:
                      (SvgFilterRequest r, RasterImage i, double x, double y) =>
                          node = r.node)));
      expect(node!.element.localName, 'rect');
      expect(math.max(1, 2), 2);
    });
  });
}
