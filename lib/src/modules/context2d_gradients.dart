part of 'context2d.dart';

// ============================================================================
// Paints (gradients and patterns) used by Context2D fillStyle/strokeStyle.
//
// The original context2d.js only stored the first color stop of a gradient
// ("not supported by context2d"). This port renders real PDF shading
// patterns (axial ShadingType 2 / radial ShadingType 3) and tiling patterns
// for images, written through `JsPdf.registerResource`.
// ============================================================================

/// One color stop of a [CanvasGradient].
class CanvasColorStop {
  /// Position of the stop along the gradient, in `[0, 1]`.
  final double offset;

  /// CSS color of the stop, as passed to [CanvasGradient.addColorStop].
  final String color;

  /// Parsed RGBA value of [color].
  final RGBAColor rgba;

  /// Creates a color stop at [offset] with the CSS [color].
  CanvasColorStop(this.offset, this.color) : rgba = getRGBA(color);

  CanvasColorStop._withRgba(this.offset, this.color, this.rgba);
}

/// Emulation of the HTML `CanvasGradient` object.
///
/// Created by [Context2D.createLinearGradient] or
/// [Context2D.createRadialGradient]. Coordinates are interpreted in the
/// user space that is active when the gradient is used to paint (as in the
/// HTML canvas), and rendered as a PDF shading pattern.
class CanvasGradient {
  /// `'linear'` or `'radial'`.
  final String type;

  /// Gradient geometry.
  ///
  /// - linear: `[x0, y0, x1, y1]`
  /// - radial: `[x0, y0, r0, x1, y1, r1]`
  final List<double> coords;

  final List<CanvasColorStop> _colorStops = <CanvasColorStop>[];

  /// Creates a gradient of [type] with the given [coords].
  CanvasGradient(this.type, List<double> coords)
      : coords = List<double>.unmodifiable(coords);

  /// Marker kept for parity with the JS implementation.
  bool get isCanvasGradient => true;

  /// The color stops in insertion order.
  List<CanvasColorStop> get colorStops =>
      List<CanvasColorStop>.unmodifiable(_colorStops);

  /// Adds a color stop at [offset] (between 0 and 1) with the CSS [color].
  ///
  /// Throws a [RangeError] when [offset] is outside `[0, 1]`, like the
  /// browser `IndexSizeError`.
  void addColorStop(num offset, String color) {
    final double value = offset.toDouble();
    if (value.isNaN || value < 0 || value > 1) {
      throw RangeError.range(value, 0, 1, 'offset',
          'CanvasGradient.addColorStop offset must be between 0 and 1');
    }
    _colorStops.add(CanvasColorStop(value, color));
  }

  /// Fallback solid color (first stop), as returned by the JS plugin.
  String getColor() =>
      _colorStops.isEmpty ? '#000000' : _colorStops.first.color;

  /// Whether the gradient geometry paints nothing (canvas semantics).
  bool get isDegenerate {
    if (type == 'linear') {
      return coords[0] == coords[2] && coords[1] == coords[3];
    }
    return coords[0] == coords[3] &&
        coords[1] == coords[4] &&
        coords[2] == coords[5];
  }

  /// Stops sorted by offset (stable), padded to cover `[0, 1]`.
  List<CanvasColorStop> normalizedStops() {
    final List<_IndexedStop> indexed = <_IndexedStop>[
      for (int i = 0; i < _colorStops.length; i++)
        _IndexedStop(i, _colorStops[i]),
    ]..sort((_IndexedStop a, _IndexedStop b) {
        final int byOffset = a.stop.offset.compareTo(b.stop.offset);
        return byOffset != 0 ? byOffset : a.index.compareTo(b.index);
      });
    final List<CanvasColorStop> stops = <CanvasColorStop>[
      for (final _IndexedStop entry in indexed) entry.stop,
    ];
    if (stops.isEmpty) return stops;
    if (stops.first.offset > 0) {
      stops.insert(0, CanvasColorStop(0, stops.first.color));
    }
    if (stops.last.offset < 1) {
      stops.add(CanvasColorStop(1, stops.last.color));
    }
    if (stops.length == 1) {
      stops.add(CanvasColorStop(1, stops.first.color));
    }
    return _premultipliedTransparentStops(stops);
  }

  /// Canvas gradients interpolate in premultiplied alpha, so the color of a
  /// fully transparent stop never shows: towards it, the neighbour's color is
  /// kept while only the opacity fades. PDF shadings interpolate color and
  /// opacity (soft mask) separately, so a transparent stop takes the color of
  /// its neighbours instead (split in two stops when they differ). Without
  /// this, `rgba(255, 0, 0, 0)` or `transparent` would fade through black.
  static List<CanvasColorStop> _premultipliedTransparentStops(
      List<CanvasColorStop> stops) {
    if (!stops.any((CanvasColorStop s) => s.rgba.a == 0) ||
        stops.every((CanvasColorStop s) => s.rgba.a == 0)) {
      return stops;
    }
    RGBAColor? neighbour(int from, int step) {
      for (int i = from; i >= 0 && i < stops.length; i += step) {
        if (stops[i].rgba.a > 0) return stops[i].rgba;
      }
      return null;
    }

    CanvasColorStop clear(double offset, RGBAColor c) =>
        CanvasColorStop._withRgba(offset, 'rgba(${c.r}, ${c.g}, ${c.b}, 0)',
            RGBAColor(c.r, c.g, c.b, 0, 'rgba(${c.r}, ${c.g}, ${c.b}, 0)'));

    final List<CanvasColorStop> result = <CanvasColorStop>[];
    for (int i = 0; i < stops.length; i++) {
      final CanvasColorStop stop = stops[i];
      if (stop.rgba.a > 0) {
        result.add(stop);
        continue;
      }
      final RGBAColor? left = neighbour(i - 1, -1);
      final RGBAColor? right = neighbour(i + 1, 1);
      final RGBAColor first = left ?? right!;
      final RGBAColor second = right ?? left!;
      result.add(clear(stop.offset, first));
      if (first.r != second.r || first.g != second.g || first.b != second.b) {
        result.add(clear(stop.offset, second));
      }
    }
    return result;
  }

  /// A string that changes whenever the rendered result would change.
  String get signature => '$type:${coords.join(',')}:'
      '${_colorStops.map((CanvasColorStop s) => '${s.offset}=${s.color}').join(';')}';
}

class _IndexedStop {
  final int index;
  final CanvasColorStop stop;

  const _IndexedStop(this.index, this.stop);
}

/// Emulation of the HTML `CanvasPattern` object.
///
/// Created by [Context2D.createPattern]; rendered as a PDF tiling pattern
/// (PatternType 1) that draws the image once per cell.
class CanvasPattern {
  /// Image source accepted by `JsPdf.addImage` (bytes, data URL, ...).
  final Object image;

  /// `'repeat'`, `'repeat-x'`, `'repeat-y'` or `'no-repeat'`.
  final String repetition;

  /// Width of one tile in canvas units (natural image width by default).
  final double width;

  /// Height of one tile in canvas units (natural image height by default).
  final double height;

  /// Extra pattern transform (`CanvasPattern.setTransform`).
  PdfMatrix transform = PdfMatrix();

  /// Creates a pattern for [image] with the given tile size.
  CanvasPattern(this.image, this.repetition, this.width, this.height);

  /// Marker kept for parity with the JS implementation.
  bool get isCanvasPattern => true;

  /// Sets the pattern transformation matrix (`a b c d e f`).
  void setTransform(PdfMatrix matrix) => transform = matrix.clone();

  /// Fallback solid color used when patterns cannot be rendered.
  String getColor() => '#000000';
}

// ============================================================================
// Composite operations
// ============================================================================

/// Maps canvas `globalCompositeOperation` values to PDF blend modes.
///
/// Porter-Duff operators (`source-in`, `destination-over`, `xor`, `copy`,
/// `lighter`, ...) have no PDF blend mode; they are emulated with
/// transparency groups and soft masks (see `context2d_compositing.dart`).
const Map<String, String> canvasCompositeToPdfBlendMode = <String, String>{
  'source-over': 'Normal',
  'normal': 'Normal',
  'multiply': 'Multiply',
  'screen': 'Screen',
  'overlay': 'Overlay',
  'darken': 'Darken',
  'lighten': 'Lighten',
  'color-dodge': 'ColorDodge',
  'color-burn': 'ColorBurn',
  'hard-light': 'HardLight',
  'soft-light': 'SoftLight',
  'difference': 'Difference',
  'exclusion': 'Exclusion',
  'hue': 'Hue',
  'saturation': 'Saturation',
  'color': 'Color',
  'luminosity': 'Luminosity',
};

/// Every value accepted by `globalCompositeOperation` in the HTML canvas.
const Set<String> _canvasCompositeOperations = <String>{
  'source-over',
  'source-in',
  'source-out',
  'source-atop',
  'destination-over',
  'destination-in',
  'destination-out',
  'destination-atop',
  'lighter',
  'copy',
  'xor',
  'normal',
  'multiply',
  'screen',
  'overlay',
  'darken',
  'lighten',
  'color-dodge',
  'color-burn',
  'hard-light',
  'soft-light',
  'difference',
  'exclusion',
  'hue',
  'saturation',
  'color',
  'luminosity',
};

// ============================================================================
// PDF serialization helpers
// ============================================================================

/// Formats a number for PDF dictionaries (up to 6 decimals, no `-0`).
String _pdfNum(num value) {
  if (value.abs() < 0.0000005) return '0';
  final String fixed = value.toStringAsFixed(6).replaceAll(RegExp(r'0+$'), '');
  return fixed.endsWith('.') ? fixed.substring(0, fixed.length - 1) : fixed;
}

/// Formats a matrix as `a b c d e f`.
String _pdfMatrix(PdfMatrix m) =>
    <double>[m.a, m.b, m.c, m.d, m.e, m.f].map(_pdfNum).join(' ');

/// Builds the PDF function dictionary that maps `t` in `[0,1]` to the
/// colors (or alpha values when [alpha] is true) of [stops].
///
/// Two stops produce an exponential (type 2) function; more stops are
/// combined by a stitching (type 3) function over type 2 functions.
String _gradientFunction(List<CanvasColorStop> stops, {bool alpha = false}) {
  String components(CanvasColorStop stop) {
    if (alpha) return _pdfNum(stop.rgba.a);
    return <int>[stop.rgba.r, stop.rgba.g, stop.rgba.b]
        .map((int c) => _pdfNum(c / 255))
        .join(' ');
  }

  String exponential(CanvasColorStop from, CanvasColorStop to) =>
      '<< /FunctionType 2 /Domain [0 1] /C0 [${components(from)}] '
      '/C1 [${components(to)}] /N 1 >>';

  if (stops.length == 2) {
    return exponential(stops[0], stops[1]);
  }
  final List<String> functions = <String>[];
  final List<String> bounds = <String>[];
  final List<String> encode = <String>[];
  for (int i = 0; i < stops.length - 1; i++) {
    functions.add(exponential(stops[i], stops[i + 1]));
    encode.add('0 1');
    if (i > 0) bounds.add(_pdfNum(stops[i].offset));
  }
  return '<< /FunctionType 3 /Domain [0 1] /Functions [${functions.join(' ')}] '
      '/Bounds [${bounds.join(' ')}] /Encode [${encode.join(' ')}] >>';
}

/// Builds the shading dictionary for a gradient snapshot.
String _shadingDictionary(
  String type,
  List<double> coords,
  List<CanvasColorStop> stops, {
  bool alpha = false,
}) {
  final int shadingType = type == 'linear' ? 2 : 3;
  final String colorSpace = alpha ? '/DeviceGray' : '/DeviceRGB';
  return '<< /ShadingType $shadingType /ColorSpace $colorSpace '
      '/Coords [${coords.map(_pdfNum).join(' ')}] '
      '/Function ${_gradientFunction(stops, alpha: alpha)} '
      '/Extend [true true] >>';
}

/// Writes a shading object and returns its object number.
int _writeShadingObject(
  PdfDocumentBuilder out,
  String type,
  List<double> coords,
  List<CanvasColorStop> stops, {
  bool alpha = false,
}) {
  final int id = out.newObject();
  out.out(_shadingDictionary(type, coords, stops, alpha: alpha));
  out.out('endobj');
  return id;
}

/// Writes a shading pattern (PatternType 2) object.
int _writeShadingPatternObject(
    PdfDocumentBuilder out, int shadingId, PdfMatrix matrix) {
  final int id = out.newObject();
  out.out('<< /Type /Pattern /PatternType 2 /Shading $shadingId 0 R '
      '/Matrix [${_pdfMatrix(matrix)}] >>');
  out.out('endobj');
  return id;
}

/// Writes an ExtGState whose luminosity soft mask reproduces the alpha
/// channel of a gradient whose stops have different opacities.
int _writeAlphaMaskGState(
  PdfDocumentBuilder out,
  String type,
  List<double> coords,
  List<CanvasColorStop> stops,
  PdfMatrix matrix,
  double pageWidth,
  double pageHeight,
) {
  final int shadingId =
      _writeShadingObject(out, type, coords, stops, alpha: true);
  final int patternId = _writeShadingPatternObject(out, shadingId, matrix);
  final String bbox = '[0 0 ${_pdfNum(pageWidth)} ${_pdfNum(pageHeight)}]';
  final int formId = out.newObject();
  out.putStream(
    data: '/Pattern cs /P0 scn\n'
        '0 0 ${_pdfNum(pageWidth)} ${_pdfNum(pageHeight)} re\nf',
    additionalKeyValues: <Map<String, String>>[
      <String, String>{'key': 'Type', 'value': '/XObject'},
      <String, String>{'key': 'Subtype', 'value': '/Form'},
      <String, String>{'key': 'BBox', 'value': bbox},
      <String, String>{
        'key': 'Group',
        'value': '<< /Type /Group /S /Transparency /CS /DeviceGray >>',
      },
      <String, String>{
        'key': 'Resources',
        'value': '<< /Pattern << /P0 $patternId 0 R >> >>',
      },
    ],
  );
  out.out('endobj');
  final int gsId = out.newObject();
  out.out('<< /Type /ExtGState /SMask << /Type /Mask /S /Luminosity '
      '/G $formId 0 R >> >>');
  out.out('endobj');
  return gsId;
}

/// Writes a tiling pattern (PatternType 1) that paints [imageName] once per
/// cell of [width] x [height] pattern units.
int _writeTilingPatternObject(
  PdfDocumentBuilder out, {
  required String imageName,
  required double width,
  required double height,
  required String repetition,
  required PdfMatrix matrix,
  required String resources,
}) {
  const double noRepeatStep = 100000;
  final bool repeatX = repetition == 'repeat' || repetition == 'repeat-x';
  final bool repeatY = repetition == 'repeat' || repetition == 'repeat-y';
  final double xStep = repeatX ? width : max(width, noRepeatStep);
  final double yStep = repeatY ? height : max(height, noRepeatStep);
  final int id = out.newObject();
  out.putStream(
    data: 'q ${_pdfNum(width)} 0 0 ${_pdfNum(-height)} 0 ${_pdfNum(height)} cm '
        '/$imageName Do Q',
    additionalKeyValues: <Map<String, String>>[
      <String, String>{'key': 'Type', 'value': '/Pattern'},
      <String, String>{'key': 'PatternType', 'value': '1'},
      <String, String>{'key': 'PaintType', 'value': '1'},
      <String, String>{'key': 'TilingType', 'value': '1'},
      <String, String>{
        'key': 'BBox',
        'value': '[0 0 ${_pdfNum(width)} ${_pdfNum(height)}]',
      },
      <String, String>{'key': 'XStep', 'value': _pdfNum(xStep)},
      <String, String>{'key': 'YStep', 'value': _pdfNum(yStep)},
      <String, String>{'key': 'Resources', 'value': resources},
      <String, String>{'key': 'Matrix', 'value': '[${_pdfMatrix(matrix)}]'},
    ],
  );
  out.out('endobj');
  return id;
}

/// Writes an ExtGState that only sets the blend mode [blendMode].
int _writeBlendModeGState(PdfDocumentBuilder out, String blendMode) {
  final int id = out.newObject();
  out.out('<< /Type /ExtGState /BM /$blendMode >>');
  out.out('endobj');
  return id;
}

// ============================================================================
// RGBA color helper
// ============================================================================

/// Resultado de parsing de cor CSS.
class RGBAColor {
  /// Red channel (0-255).
  final int r;

  /// Green channel (0-255).
  final int g;

  /// Blue channel (0-255).
  final int b;

  /// Alpha channel (0-1).
  final double a;

  /// Normalized style string (hex or the original rgb()/rgba() value).
  final String style;

  /// Creates a parsed color.
  const RGBAColor(this.r, this.g, this.b, this.a, this.style);
}

/// Faz parsing de uma cor CSS (hex, rgb, rgba, named) ou de um
/// [CanvasGradient]/[CanvasPattern] (usa a cor de fallback, como no JS).
RGBAColor getRGBA(Object? style) {
  if (style is CanvasGradient) style = style.getColor();
  if (style is CanvasPattern) style = style.getColor();
  if (style is! String || style.isEmpty) {
    return const RGBAColor(0, 0, 0, 0, '');
  }

  final RegExp rxRgb = RegExp(r'rgb\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)');
  final RegExp rxRgba =
      RegExp(r'rgba\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([\d.]+)\s*\)');
  final RegExp rxTransparent = RegExp(
      r'transparent|rgba\s*\(\s*\d+\s*,\s*\d+\s*,\s*\d+\s*,\s*0+(\.0*)?\s*\)');

  if (rxTransparent.hasMatch(style)) {
    return RGBAColor(0, 0, 0, 0, style);
  }

  RegExpMatch? match = rxRgb.firstMatch(style);
  if (match != null) {
    return RGBAColor(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      1,
      style,
    );
  }

  match = rxRgba.firstMatch(style);
  if (match != null) {
    return RGBAColor(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      double.parse(match.group(4)!).clamp(0.0, 1.0),
      style,
    );
  }

  // Hex ou named color
  String hex = style.trim();
  if (!hex.startsWith('#')) {
    final RGBColor rgb = RGBColor(hex);
    hex = rgb.ok ? rgb.toHex() : '#000000';
  }
  if (!RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(hex)) {
    hex = '#000000';
  }
  int r;
  int g;
  int b;
  if (hex.length == 4) {
    r = int.parse('${hex[1]}${hex[1]}', radix: 16);
    g = int.parse('${hex[2]}${hex[2]}', radix: 16);
    b = int.parse('${hex[3]}${hex[3]}', radix: 16);
  } else {
    r = int.parse(hex.substring(1, 3), radix: 16);
    g = int.parse(hex.substring(3, 5), radix: 16);
    b = int.parse(hex.substring(5, 7), radix: 16);
  }
  return RGBAColor(r, g, b, 1, hex);
}
