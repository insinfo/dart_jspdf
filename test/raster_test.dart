import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/src/libs/raster/raster.dart';
import 'package:test/test.dart';

/// Total coverage of [mask] in pixels (255 = one pixel).
double _area(Uint8List mask) {
  int sum = 0;
  for (final int v in mask) {
    sum += v;
  }
  return sum / 255;
}

int _at(Uint8List mask, int width, int x, int y) => mask[y * width + x];

RasterPath _rect(double x, double y, double w, double h) =>
    RasterPath()..addRect(x, y, w, h);

/// Hand-built RasterImage from a list of RGBA pixels.
RasterImage _image(List<List<int>> pixels, [int? width]) {
  final int w = width ?? pixels.length;
  final int h = pixels.length ~/ w;
  final Uint8List data = Uint8List(w * h * 4);
  for (int i = 0; i < pixels.length; i++) {
    data.setRange(i * 4, i * 4 + 4, pixels[i]);
  }
  return RasterImage.fromRgba(w, h, data);
}

void main() {
  group('RasterPath', () {
    test('bounds, isEmpty and transformed', () {
      final RasterPath path = RasterPath()..moveTo(1, 2);
      expect(path.isEmpty, isTrue);
      path
        ..lineTo(5, 2)
        ..quadTo(7, 9, 3, 4);
      expect(path.isEmpty, isFalse);
      final ({double left, double top, double right, double bottom}) b =
          path.bounds()!;
      expect(<double>[b.left, b.top, b.right, b.bottom], <double>[1, 2, 7, 9]);
      final ({double left, double top, double right, double bottom}) t =
          path.transformed(2, 0, 0, 3, 10, 20).bounds()!;
      expect(
          <double>[t.left, t.top, t.right, t.bottom], <double>[12, 26, 24, 47]);
      expect(RasterPath().bounds(), isNull);
    });

    test('flatten keeps curves within tolerance', () {
      final RasterPath path = RasterPath()..addEllipse(50, 50, 40, 40);
      final List<RasterPolyline> lines = path.flatten(0.1);
      expect(lines, hasLength(1));
      expect(lines.single.closed, isTrue);
      final Float64List p = lines.single.points;
      for (int i = 0; i < p.length; i += 2) {
        final double r = sqrt(pow(p[i] - 50, 2) + pow(p[i + 1] - 50, 2));
        // Cubic circle approximation error (~0.027%) + flattening.
        expect(r, closeTo(40, 0.05));
      }
    });

    test('lineTo without moveTo starts a subpath', () {
      final RasterPath path = RasterPath()
        ..lineTo(0, 0)
        ..lineTo(10, 0)
        ..lineTo(10, 10);
      final List<RasterPolyline> lines = path.flatten();
      expect(lines.single.length, 3);
    });
  });

  group('rasterizeFill', () {
    test('rectangle coverage equals its area', () {
      final Uint8List mask = rasterizeFill(_rect(10.25, 5.5, 20.5, 15), 50, 30);
      expect(_area(mask), closeTo(20.5 * 15, 0.5));
      expect(_at(mask, 50, 20, 10), 255);
      expect(_at(mask, 50, 5, 10), 0);
    });

    test('pixel aligned edges are crisp', () {
      final Uint8List mask = rasterizeFill(_rect(2, 2, 4, 4), 8, 8);
      expect(_at(mask, 8, 1, 3), 0);
      expect(_at(mask, 8, 2, 3), 255);
      expect(_at(mask, 8, 5, 5), 255);
      expect(_at(mask, 8, 6, 5), 0);
      expect(_area(mask), closeTo(16, 1e-9));
    });

    test('antialiases partially covered edge pixels', () {
      final Uint8List mask = rasterizeFill(_rect(10.5, 0, 10, 10), 30, 10);
      expect(_at(mask, 30, 10, 5), closeTo(128, 1));
      expect(_at(mask, 30, 20, 5), closeTo(128, 1));
      final Uint8List vertical = rasterizeFill(_rect(0, 3.25, 10, 4), 10, 10);
      expect(_at(vertical, 10, 5, 3), closeTo(191, 2));
    });

    test('circle coverage matches pi r^2', () {
      final RasterPath circle = RasterPath()..addEllipse(40.3, 40.7, 25, 25);
      final Uint8List mask = rasterizeFill(circle, 80, 80);
      expect(_area(mask), closeTo(pi * 25 * 25, pi * 25 * 25 * 0.003));
      // Edge pixels are partially covered.
      final int edge = _at(mask, 80, 65, 40);
      expect(edge, inExclusiveRange(0, 255));
    });

    test('evenodd hole vs nonzero', () {
      final RasterPath path = RasterPath()
        ..addRect(0, 0, 20, 20)
        ..addRect(5, 5, 10, 10);
      final Uint8List nonzero = rasterizeFill(path, 20, 20);
      final Uint8List evenOdd = rasterizeFill(path, 20, 20, evenOdd: true);
      expect(_at(nonzero, 20, 10, 10), 255);
      expect(_at(evenOdd, 20, 10, 10), 0);
      expect(_area(evenOdd), closeTo(400 - 100, 1e-9));
    });

    test('nonzero hole with opposite winding', () {
      final RasterPath path = RasterPath()
        ..addRect(0, 0, 20, 20)
        ..moveTo(5, 5)
        ..lineTo(5, 15)
        ..lineTo(15, 15)
        ..lineTo(15, 5)
        ..close();
      final Uint8List mask = rasterizeFill(path, 20, 20);
      expect(_at(mask, 20, 10, 10), 0);
      expect(_at(mask, 20, 2, 2), 255);
    });

    test('clips shapes partially outside the buffer', () {
      final Uint8List mask = rasterizeFill(_rect(-10, -10, 20, 20), 20, 20);
      expect(_area(mask), closeTo(100, 1e-9));
      expect(
          rasterizeFill(_rect(30, 30, 5, 5), 20, 20).every((int v) => v == 0),
          isTrue);
      expect(rasterizeFill(_rect(0, 0, 5, 5), 0, 0), isEmpty);
    });

    test('triangle area', () {
      final RasterPath tri = RasterPath()
        ..moveTo(5, 5)
        ..lineTo(45, 10)
        ..lineTo(20, 40)
        ..close();
      final double expected =
          ((45 - 5) * (40 - 5) - (20 - 5) * (10 - 5)).abs() / 2;
      expect(_area(rasterizeFill(tri, 50, 50)), closeTo(expected, 1));
    });
  });

  group('rasterizeStroke', () {
    RasterPath line() => RasterPath()
      ..moveTo(10, 20)
      ..lineTo(50, 20);

    test('line width and caps', () {
      expect(_area(rasterizeStroke(line(), 70, 40, lineWidth: 4)),
          closeTo(160, 0.5));
      expect(
          _area(
              rasterizeStroke(line(), 70, 40, lineWidth: 4, lineCap: 'square')),
          closeTo(176, 0.5));
      expect(
          _area(
              rasterizeStroke(line(), 70, 40, lineWidth: 4, lineCap: 'round')),
          closeTo(160 + pi * 4, 0.6));
      expect(_area(rasterizeStroke(line(), 70, 40, lineWidth: 0)), 0);
    });

    test('joins: miter, bevel and round', () {
      RasterPath corner() => RasterPath()
        ..moveTo(10, 10)
        ..lineTo(40, 10)
        ..lineTo(40, 40);
      double area(String join) => _area(
          rasterizeStroke(corner(), 60, 60, lineWidth: 6, lineJoin: join));
      expect(area('miter'), closeTo(360, 0.5));
      expect(area('bevel'), closeTo(355.5, 0.5));
      expect(area('round'), closeTo(351 + pi * 9 / 4, 0.6));
    });

    test('miter limit falls back to bevel', () {
      RasterPath spike() => RasterPath()
        ..moveTo(10, 50)
        ..lineTo(50, 45)
        ..lineTo(10, 40);
      final double miter = _area(
          rasterizeStroke(spike(), 120, 100, lineWidth: 4, miterLimit: 100));
      final double limited = _area(
          rasterizeStroke(spike(), 120, 100, lineWidth: 4, miterLimit: 2));
      final double bevel = _area(
          rasterizeStroke(spike(), 120, 100, lineWidth: 4, lineJoin: 'bevel'));
      expect(limited, closeTo(bevel, 1e-6));
      expect(miter, greaterThan(bevel + 5));
    });

    test('closed rectangle stroke has no caps and full corners', () {
      final Uint8List mask = rasterizeStroke(_rect(10, 10, 20, 20), 40, 40,
          lineWidth: 2, lineCap: 'round');
      // Outer 22x22 minus inner 18x18.
      expect(_area(mask), closeTo(22 * 22 - 18 * 18, 0.5));
      expect(_at(mask, 40, 9, 9), 255);
    });

    test('dashes', () {
      final double dashed = _area(
          rasterizeStroke(line(), 70, 40, lineWidth: 2, dash: <double>[5, 5]));
      expect(dashed, closeTo(40, 0.5));
      // Odd dash lists repeat: [5] == [5, 5].
      expect(
          _area(
              rasterizeStroke(line(), 70, 40, lineWidth: 2, dash: <double>[5])),
          closeTo(dashed, 1e-9));
      // Offset 5 starts in the gap: pixel just right of the start is empty.
      final Uint8List shifted = rasterizeStroke(line(), 70, 40,
          lineWidth: 2, dash: <double>[5, 5], dashOffset: 5);
      expect(_at(shifted, 70, 12, 20), 0);
      expect(_at(shifted, 70, 17, 20), 255);
      // Round caps on zero-length dashes draw dots.
      final double dots = _area(rasterizeStroke(line(), 70, 40,
          lineWidth: 2, lineCap: 'round', dash: <double>[0, 10]));
      // Dots at 0, 10, 20 and 30 (the pattern ends in a gap at 40).
      expect(dots, closeTo(4 * pi, 0.6));
    });

    test('strokeToPath can be transformed (non-uniform scale)', () {
      final RasterPath outline = strokeToPath(line(), lineWidth: 2);
      final Uint8List mask =
          rasterizeFill(outline.transformed(1, 0, 0, 3, 0, -20), 70, 60);
      // 40 x (2 * 3).
      expect(_area(mask), closeTo(240, 0.5));
    });
  });

  group('blur', () {
    Uint8List square(int size, int from, int to) {
      final Uint8List m = Uint8List(size * size);
      for (int y = from; y < to; y++) {
        for (int x = from; x < to; x++) {
          m[y * size + x] = 255;
        }
      }
      return m;
    }

    for (final double sigma in <double>[0.8, 1.5, 3, 4, 7.3]) {
      test('preserves energy and symmetry (sigma $sigma)', () {
        const int size = 80;
        final Uint8List mask = square(size, 30, 50);
        final Uint8List blurred = gaussianBlurAlpha(mask, size, size, sigma);
        expect(_area(blurred), closeTo(_area(mask), _area(mask) * 0.01));
        for (int y = 0; y < size; y++) {
          for (int x = 0; x < size; x++) {
            final int v = blurred[y * size + x];
            expect((v - blurred[y * size + (size - 1 - x)]).abs(),
                lessThanOrEqualTo(1));
            expect((v - blurred[x * size + y]).abs(), lessThanOrEqualTo(1));
          }
        }
        expect(blurred[40 * size + 40], lessThanOrEqualTo(255));
        expect(blurred[40 * size + 28], greaterThan(0));
      });
    }

    test('blurs a point into a gaussian with the right spread', () {
      const int size = 101;
      final Uint8List point = Uint8List(size * size)..[50 * size + 50] = 255;
      final Float32List data = Float32List(size * size);
      for (int i = 0; i < data.length; i++) {
        data[i] = point[i].toDouble();
      }
      gaussianBlurChannels(data, size, size, 1, 6, 6);
      double total = 0;
      double variance = 0;
      for (int x = 0; x < size; x++) {
        final double v = data[50 * size + x];
        total += v;
        variance += v * (x - 50) * (x - 50);
      }
      // The W3C three-box approximation (d = 11) has σ ≈ 5.48.
      expect(sqrt(variance / total), closeTo(6, 0.6));
    });

    test('independent x/y sigma and zero sigma', () {
      const int size = 40;
      final Uint8List mask = square(size, 15, 25);
      final Uint8List onlyX = gaussianBlurAlpha(mask, size, size, 3, 0);
      expect(_at(onlyX, size, 20, 14), 0);
      expect(_at(onlyX, size, 13, 20), greaterThan(0));
      expect(gaussianBlurAlpha(mask, size, size, 0), mask);
    });

    test('image blur keeps the color of a uniform shape', () {
      final Uint8List mask = square(30, 10, 20);
      final RasterImage image = colorizeMask(mask, 30, 30, 200, 40, 10, 1);
      final RasterImage blurred = gaussianBlurImage(image, 2);
      final int i = (15 * 30 + 8) * 4;
      expect(blurred.rgba[i + 3], inExclusiveRange(0, 255));
      expect(blurred.rgba[i], closeTo(200, 1));
      expect(blurred.rgba[i + 1], closeTo(40, 1));
      expect(blurred.rgba[i + 2], closeTo(10, 1));
    });
  });

  group('RasterImage / colorizeMask', () {
    test('colorizeMask applies color and alpha', () {
      final RasterImage image = colorizeMask(
          Uint8List.fromList(<int>[0, 255, 128]), 3, 1, 10, 20, 30, 0.5);
      expect(image.rgba, <int>[10, 20, 30, 0, 10, 20, 30, 128, 10, 20, 30, 64]);
    });

    test('premultiplied round trip', () {
      final RasterImage image = _image(<List<int>>[
        <int>[255, 128, 0, 128],
        <int>[10, 20, 30, 255],
        <int>[0, 0, 0, 0],
      ]);
      final RasterImage back =
          RasterImage.fromPremultiplied(3, 1, image.toPremultiplied());
      for (int i = 0; i < 12; i++) {
        expect(back.rgba[i], closeTo(image.rgba[i], 1));
      }
      expect(image.opaqueBounds(), (left: 0, top: 0, right: 2, bottom: 1));
      expect(RasterImage(2, 2).isTransparent, isTrue);
    });
  });

  group('filters', () {
    final RasterImage red = _image(<List<int>>[
      <int>[255, 0, 0, 255]
    ]);
    final RasterImage halfBlue = _image(<List<int>>[
      <int>[0, 0, 255, 128]
    ]);
    final RasterImage clear = _image(<List<int>>[
      <int>[0, 0, 0, 0]
    ]);

    List<int> px(RasterImage image) => image.rgba.toList();

    test('composite operators', () {
      // over: blue 50% over red → (127, 0, 128, 255).
      final List<int> over = px(compositeImages(halfBlue, red, 'over'));
      expect(over[0], closeTo(127, 1));
      expect(over[2], closeTo(128, 1));
      expect(over[3], 255);
      // in: source × αdest.
      expect(px(compositeImages(halfBlue, red, 'in')), <int>[0, 0, 255, 128]);
      expect(px(compositeImages(halfBlue, clear, 'in'))[3], 0);
      // out: source × (1 − αdest).
      expect(px(compositeImages(halfBlue, red, 'out'))[3], 0);
      expect(
          px(compositeImages(halfBlue, clear, 'out')), <int>[0, 0, 255, 128]);
      // atop: alpha of the destination.
      final List<int> atop = px(compositeImages(halfBlue, red, 'atop'));
      expect(atop[3], 255);
      expect(atop[0], closeTo(127, 1));
      // xor of two opaque pixels is transparent.
      expect(px(compositeImages(red, red, 'xor'))[3], 0);
      expect(px(compositeImages(halfBlue, red, 'xor'))[3], closeTo(127, 1));
      // arithmetic k2 = k3 = 0.5 averages premultiplied values.
      final List<int> arith =
          px(compositeImages(red, red, 'arithmetic', k2: 0.5, k3: 0.5));
      expect(arith, <int>[255, 0, 0, 255]);
      final List<int> arith2 =
          px(compositeImages(halfBlue, red, 'arithmetic', k1: 1));
      // k1·S·D: alpha = 0.502·1, color = 0 (no overlapping channels).
      expect(arith2[3], closeTo(128, 1));
      expect(arith2[0], 0);
      expect(arith2[2], 0);
    });

    test('blend modes', () {
      final RasterImage gray = _image(<List<int>>[
        <int>[128, 128, 128, 255]
      ]);
      final RasterImage orange = _image(<List<int>>[
        <int>[255, 128, 0, 255]
      ]);
      expect(px(blendImages(gray, orange, 'multiply')).sublist(0, 3),
          <int>[128, 64, 0]);
      final List<int> screen = px(blendImages(gray, orange, 'screen'));
      expect(screen[0], 255);
      expect(screen[1], closeTo(192, 1));
      expect(screen[2], 128);
      expect(px(blendImages(gray, orange, 'darken')).sublist(0, 3),
          <int>[128, 128, 0]);
      expect(px(blendImages(gray, orange, 'lighten')).sublist(0, 3),
          <int>[255, 128, 128]);
      expect(px(blendImages(gray, orange)), px(gray));
      // Over a transparent backdrop every mode is the source.
      expect(px(blendImages(halfBlue, clear, 'multiply')), px(halfBlue));
    });

    test('color matrix', () {
      final RasterImage image = _image(<List<int>>[
        <int>[200, 100, 50, 255]
      ]);
      final List<double> identity = <double>[
        1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, //
      ];
      expect(px(colorMatrix(image, identity)), px(image));
      final List<int> gray = px(colorMatrix(image, saturateMatrix(0)));
      expect(gray[0], gray[1]);
      expect(gray[1], gray[2]);
      expect(gray[0], closeTo(0.213 * 200 + 0.715 * 100 + 0.072 * 50, 1));
      final List<int> lum = px(colorMatrix(image, luminanceToAlphaMatrix()));
      expect(lum.sublist(0, 3), <int>[0, 0, 0]);
      expect(lum[3], closeTo(0.2125 * 200 + 0.7154 * 100 + 0.0721 * 50, 1));
      final List<int> rotated = px(colorMatrix(image, hueRotateMatrix(0)));
      for (int i = 0; i < 4; i++) {
        expect(rotated[i], closeTo(px(image)[i], 1));
      }
      expect(() => colorMatrix(image, <double>[1]), throwsArgumentError);
    });

    test('component transfer', () {
      final RasterImage image = _image(<List<int>>[
        <int>[255, 128, 0, 255]
      ]);
      final List<int> out = px(componentTransfer(image,
          r: const TransferFunction(type: 'linear', slope: 0.5),
          g: const TransferFunction(type: 'table', tableValues: <double>[1, 0]),
          b: const TransferFunction(type: 'gamma', amplitude: 1, offset: 0.5),
          a: const TransferFunction(
              type: 'discrete', tableValues: <double>[0, 0.5])));
      expect(out[0], 128);
      expect(out[1], closeTo(127, 1));
      expect(out[2], 128);
      expect(out[3], 128);
    });

    test('morphology dilate/erode', () {
      final Uint8List mask = Uint8List(49)..[24] = 255;
      final RasterImage dot = colorizeMask(mask, 7, 7, 0, 0, 0, 1);
      final RasterImage grown = morphology(dot, 1, 2, dilate: true);
      expect(_area(grown.alphaChannel()), closeTo(15, 1e-9));
      expect(_area(morphology(grown, 1, 2, dilate: false).alphaChannel()),
          closeTo(1, 1e-9));
      expect(morphology(dot, 0, 0, dilate: true).rgba, dot.rgba);
    });

    test('offset, flood and merge', () {
      final Uint8List mask = Uint8List(25)..[12] = 255;
      final RasterImage dot = colorizeMask(mask, 5, 5, 255, 0, 0, 1);
      final RasterImage moved = offsetImage(dot, 1, -2);
      expect(moved.rgba[(0 * 5 + 3) * 4 + 3], 255);
      final RasterImage half = offsetImage(dot, 0.5, 0);
      expect(_area(half.alphaChannel()), closeTo(1, 0.01));
      expect(half.rgba[(2 * 5 + 2) * 4 + 3], closeTo(128, 1));
      expect(half.rgba[(2 * 5 + 2) * 4], 255);

      final RasterImage flood = floodImage(5, 5, 0, 0, 255, 0.5);
      expect(flood.rgba.sublist(0, 4), <int>[0, 0, 255, 128]);
      final RasterImage merged = mergeImages(<RasterImage>[flood, dot], 5, 5);
      expect(merged.rgba.sublist(12 * 4, 12 * 4 + 4), <int>[255, 0, 0, 255]);
      expect(merged.rgba.sublist(0, 4), <int>[0, 0, 255, 128]);
      expect(px(alphaOnly(dot)).sublist(48, 52), <int>[0, 0, 0, 255]);
      expect(applyMask(flood, Uint8List(25)).isTransparent, isTrue);
    });
  });

  group('TrueTypeOutlineReader', () {
    test('decodes a simple glyph with on/off curve points', () {
      // One contour: on(0,0), off(100,0)... a square with one quadratic
      // corner: points (0,0) on, (100,0) on, (100,100) off, (0,100) on.
      final List<int> glyph = <int>[
        0, 1, // numberOfContours
        0, 0, 0, 0, 0, 100, 0, 100, // bbox
        0, 3, // endPts[0] = 3
        0, 0, // instruction length
        // flags: on, on, off, on (all with 16-bit coordinates)
        1, 1, 0, 1,
        // x deltas: 0, 100, 0, -100
        0, 0, 0, 100, 0, 0, 0xff, 0x9c,
        // y deltas: 0, 0, 100, 0
        0, 0, 0, 0, 0, 100, 0, 0,
      ];
      final TrueTypeOutlineReader reader = TrueTypeOutlineReader(
        data: glyph,
        glyfOffset: 0,
        locate: (int id) => (offset: 0, length: glyph.length),
      );
      final RasterPath outline = reader.outline(0);
      final ({double left, double top, double right, double bottom}) b =
          outline.bounds()!;
      expect(
          <double>[b.left, b.top, b.right, b.bottom], <double>[0, 0, 100, 100]);
      // Filled area: square minus the region outside the quadratic
      // corner (1/3 of the corner triangle area 5000 is lost → 10000 −
      // 5000 / 3 ... computed on a 1/4 scale raster).
      final Uint8List mask =
          rasterizeFill(outline.transformed(0.25, 0, 0, 0.25, 0, 0), 25, 25);
      expect(_area(mask), closeTo((10000 - 5000 / 3) / 16, 2));
      expect(identical(reader.outline(0), outline), isTrue);
    });
  });
}
