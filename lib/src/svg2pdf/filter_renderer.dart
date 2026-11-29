part of 'svg2pdf.dart';

/// Built-in [SvgFilterRenderer]: evaluates the filter primitive graph on a
/// raster (lib/src/libs/raster) and draws the result as an RGB image with
/// a soft mask (`/SMask`) placed at the filter region.
///
/// * The SourceGraphic is rasterized from the element's node tree (see
///   [_RasterPainter] for the approximations).
/// * Resolution: [resolution] pixels per PDF point in the element's user
///   space, reduced so that one raster has at most [maxPixels] pixels.
/// * When the last primitive is an `feMerge` whose top layer is
///   `SourceGraphic` (or an `feDropShadow` of the SourceGraphic) — the
///   classic drop shadow — only the layers below are rasterized and the
///   element itself is drawn on top as normal vector content (crisp,
///   selectable text). Disable with [vectorSourceGraphic].
///
/// Supported primitives: feGaussianBlur, feOffset, feDropShadow, feFlood,
/// feMerge, feBlend, feComposite, feColorMatrix, feComponentTransfer,
/// feMorphology, feImage, feTile, feTurbulence, feDisplacementMap,
/// feConvolveMatrix, feDiffuseLighting and feSpecularLighting (distant,
/// point and spot lights). Unknown primitives yield transparent black.
/// `BackgroundImage`, `BackgroundAlpha`, `FillPaint` and `StrokePaint`
/// inputs are transparent black.
class RasterSvgFilterRenderer implements SvgFilterRenderer {
  /// Pixels per PDF point.
  final double resolution;

  /// Maximum pixels of one filter raster.
  final int maxPixels;

  /// Whether a final `SourceGraphic` merge layer is drawn as vector content.
  final bool vectorSourceGraphic;

  /// Called with every raster result before it is drawn: the uncropped
  /// image covering [SvgFilterRequest.filterRegion] (sRGB, non-premultiplied)
  /// and its resolution in pixels per user unit. For inspection and tests.
  final void Function(SvgFilterRequest request, raster.RasterImage image,
      double scaleX, double scaleY)? onResult;

  /// Creates the renderer.
  RasterSvgFilterRenderer(
      {this.resolution = 2.5,
      this.maxPixels = 4000000,
      this.vectorSourceGraphic = true,
      this.onResult});

  @override
  bool render(SvgFilterRequest request) {
    final List<double>? region = request.filterRegion;
    // An empty filter region disables rendering of the element.
    if (region == null) return true;
    final Context context = request.context;
    final JsPdf pdf = context.pdf;

    // Pixels per user unit along both user axes.
    final PdfMatrix toPage = _mul(context.transform, context.streamTransform);
    double kx =
        resolution * math.sqrt(toPage.a * toPage.a + toPage.b * toPage.b);
    double ky =
        resolution * math.sqrt(toPage.c * toPage.c + toPage.d * toPage.d);
    if (!(kx > 0) || !(ky > 0) || !kx.isFinite || !ky.isFinite) return false;
    final double area = region[2] * kx * region[3] * ky;
    if (area > maxPixels) {
      final double f = math.sqrt(maxPixels / area);
      kx *= f;
      ky *= f;
    }
    final int width = math.max(1, (region[2] * kx).ceil());
    final int height = math.max(1, (region[3] * ky).ceil());
    // Make the grid cover the region exactly.
    kx = width / region[2];
    ky = height / region[3];
    PdfMatrix elementInverse;
    try {
      elementInverse = context.transform.inversed();
    } on Object {
      return true;
    }
    final _RasterGrid grid = _RasterGrid(
        width, height, region[0], region[1], kx, ky, elementInverse);

    final _RasterPainter painter = _RasterPainter(grid, pdf);
    final _Layer source = painter.newLayer();
    painter.paintElement(request.node, context, source);
    final raster.RasterImage sourceImage = painter._layerToImage(source);

    final SvgFilterDefinition def = request.filter;
    bool vectorOnTop = false;
    SvgFilterDefinition evaluated = def;
    if (vectorSourceGraphic && def.primitives.isNotEmpty) {
      final SvgFilterPrimitive last = def.primitives.last;
      final bool fullRegion = !last.attributes.containsKey('x') &&
          !last.attributes.containsKey('y') &&
          !last.attributes.containsKey('width') &&
          !last.attributes.containsKey('height');
      if (fullRegion &&
          last.type == 'feMerge' &&
          last.children.isNotEmpty &&
          last.children.last.input == 'SourceGraphic') {
        vectorOnTop = true;
        evaluated = _replaceLast(
            def,
            SvgFilterPrimitive(
                last.type,
                last.attributes,
                last.children.sublist(0, last.children.length - 1),
                last.element));
      } else if (fullRegion &&
          last.type == 'feDropShadow' &&
          (last.input == 'SourceGraphic' ||
              (last.input == null && def.primitives.length == 1))) {
        vectorOnTop = true;
        evaluated = _replaceLast(
            def,
            SvgFilterPrimitive(
                '_shadowOnly', last.attributes, last.children, last.element));
      }
    }

    raster.RasterImage? result;
    try {
      result = _FilterEvaluator(evaluated, grid, context, request.boundingBox,
              request.node, painter, sourceImage,
              region: region)
          .evaluate(toSrgb: true)
          .image;
    } on _FilterError {
      // A filter in error disables rendering of the element.
      return true;
    }

    onResult?.call(request, result, kx, ky);
    _drawImage(context, grid, result);
    if (vectorOnTop) {
      // The SourceGraphic layer, clipped to the filter region.
      pdf.saveGraphicsState();
      pdf.setCurrentTransformationMatrix(context.transform);
      pdf.rect(region[0], region[1], region[2], region[3]).clip().discardPath();
      pdf.setCurrentTransformationMatrix(context.transform.inversed());
      request.paintSourceGraphic();
      pdf.restoreGraphicsState();
    }
    return true;
  }

  static SvgFilterDefinition _replaceLast(
      SvgFilterDefinition def, SvgFilterPrimitive last) {
    return SvgFilterDefinition(
      id: def.id,
      element: def.element,
      filterUnits: def.filterUnits,
      primitiveUnits: def.primitiveUnits,
      x: def.x,
      y: def.y,
      width: def.width,
      height: def.height,
      primitives: <SvgFilterPrimitive>[
        ...def.primitives.sublist(0, def.primitives.length - 1),
        last,
      ],
    );
  }

  /// Draws [image] (cropped to its visible pixels) at its user rectangle.
  static void _drawImage(
      Context context, _RasterGrid grid, raster.RasterImage image) {
    final ({int left, int top, int right, int bottom})? b =
        image.opaqueBounds();
    if (b == null) return;
    final int w = b.right - b.left;
    final int h = b.bottom - b.top;
    final raster.RasterImage cropped = raster.RasterImage(w, h);
    for (int y = 0; y < h; y++) {
      final int from = ((b.top + y) * image.width + b.left) * 4;
      cropped.rgba.setRange(y * w * 4, (y + 1) * w * 4, image.rgba, from);
    }
    final JsPdf pdf = context.pdf;
    final String name = _imageResource(context, cropped);
    final double x = grid.originX + b.left / grid.scaleX;
    final double y = grid.originY + b.top / grid.scaleY;
    final double uw = w / grid.scaleX;
    final double uh = h / grid.scaleY;
    pdf.saveGraphicsState();
    pdf.setCurrentTransformationMatrix(context.transform);
    pdf.addRawContent('${_formatNumber(uw)} 0 0 ${_formatNumber(-uh)} '
        '${_formatNumber(x)} ${_formatNumber(y + uh)} cm');
    pdf.addRawContent('/$name Do');
    pdf.restoreGraphicsState();
  }

  /// Registers a Flate-compressed RGB image XObject with an `/SMask`.
  static String _imageResource(Context context, raster.RasterImage image) {
    final JsPdf pdf = context.pdf;
    final String name = context.engine.uniqueName('SvgFx');
    final int pixels = image.width * image.height;
    final Uint8List rgb = Uint8List(pixels * 3);
    final Uint8List alpha = Uint8List(pixels);
    bool opaque = true;
    for (int i = 0; i < pixels; i++) {
      rgb[i * 3] = image.rgba[i * 4];
      rgb[i * 3 + 1] = image.rgba[i * 4 + 1];
      rgb[i * 3 + 2] = image.rgba[i * 4 + 2];
      alpha[i] = image.rgba[i * 4 + 3];
      if (alpha[i] != 255) opaque = false;
    }
    final ZLibCodec codec = ZLibCodec();
    final String rgbData = String.fromCharCodes(codec.encode(rgb));
    final String alphaData = String.fromCharCodes(codec.encode(alpha));
    final int width = image.width, height = image.height;
    pdf.registerResource('XObject', name, () {
      final PdfDocumentBuilder out = pdf.internal;
      List<Map<String, String>> header(String colorSpace) =>
          <Map<String, String>>[
            <String, String>{'key': 'Type', 'value': '/XObject'},
            <String, String>{'key': 'Subtype', 'value': '/Image'},
            <String, String>{'key': 'Width', 'value': '$width'},
            <String, String>{'key': 'Height', 'value': '$height'},
            <String, String>{'key': 'ColorSpace', 'value': colorSpace},
            <String, String>{'key': 'BitsPerComponent', 'value': '8'},
          ];
      int? maskId;
      if (!opaque) {
        maskId = out.newObject();
        out.putStream(
          data: alphaData,
          alreadyAppliedFilters: const <String>['FlateDecode'],
          objectId: maskId,
          additionalKeyValues: header('/DeviceGray'),
        );
        out.out('endobj');
      }
      final int id = out.newObject();
      out.putStream(
        data: rgbData,
        alreadyAppliedFilters: const <String>['FlateDecode'],
        objectId: id,
        additionalKeyValues: <Map<String, String>>[
          ...header('/DeviceRGB'),
          if (maskId != null)
            <String, String>{'key': 'SMask', 'value': '$maskId 0 R'},
        ],
      );
      out.out('endobj');
      return id;
    });
    return name;
  }
}

/// A filter in error (the element is not rendered).
class _FilterError implements Exception {
  final String message;

  _FilterError(this.message);

  @override
  String toString() => 'SVG filter error: $message';
}

/// An intermediate filter result.
class _FilterResult {
  /// Pixels (non-premultiplied).
  final raster.RasterImage image;

  /// Whether the colour channels are linearRGB.
  final bool linear;

  /// Primitive subregion in pixels (left, top, right, bottom).
  final List<int> region;

  _FilterResult(this.image, this.linear, this.region);
}

/// Evaluates the primitive graph of a filter on a [_RasterGrid].
class _FilterEvaluator {
  final SvgFilterDefinition def;
  final _RasterGrid grid;
  final Context context;
  final List<double>? bBox;
  final SvgNode node;
  final _RasterPainter painter;
  final raster.RasterImage source;
  final List<double>? region;
  final Map<String, _FilterResult> _results = <String, _FilterResult>{};
  _FilterResult? _last;

  _FilterEvaluator(this.def, this.grid, this.context, this.bBox, this.node,
      this.painter, this.source,
      {required this.region});

  int get w => grid.width;
  int get h => grid.height;

  bool get _obb => def.primitiveUnits.toLowerCase() == 'objectboundingbox';

  /// Runs all primitives; returns the last result (in sRGB when [toSrgb]).
  _FilterResult evaluate({bool toSrgb = true}) {
    if (def.primitives.isEmpty) {
      // An empty filter disables rendering of the element.
      throw _FilterError('no primitives');
    }
    for (final SvgFilterPrimitive p in def.primitives) {
      final bool linear = _isLinear(p);
      final List<int> sub = _subregion(p);
      raster.RasterImage image = _apply(p, linear, sub);
      image = _clip(image, sub);
      final _FilterResult result = _FilterResult(image, linear, sub);
      _last = result;
      final String? name = p.result;
      if (name != null && name.isNotEmpty) _results[name] = result;
    }
    final _FilterResult last = _last!;
    if (toSrgb && last.linear) {
      return _FilterResult(
          _convert(last.image, toLinear: false), false, last.region);
    }
    return last;
  }

  bool _isLinear(SvgFilterPrimitive p) {
    String? v = p.attributes['color-interpolation-filters'];
    v ??= getAttribute(
        def.element, context.styleSheets, 'color-interpolation-filters');
    return v != 'sRGB';
  }

  // ---------------------------------------------------------------------------
  // Units and subregions
  // ---------------------------------------------------------------------------

  /// A number in primitive units → user units along x (or y).
  double _userX(double v) => _obb && bBox != null ? v * bBox![2] : v;
  double _userY(double v) => _obb && bBox != null ? v * bBox![3] : v;

  /// Pixel position of user x / y.
  double _px(double ux) => (ux - grid.originX) * grid.scaleX;
  double _py(double uy) => (uy - grid.originY) * grid.scaleY;

  double _coordX(String value) {
    if (_obb && bBox != null) {
      final double f = value.trim().endsWith('%')
          ? jsParseFloat(value) / 100
          : jsParseFloat(value);
      return bBox![0] + f * bBox![2];
    }
    return parseLength(value, percentBase: context.viewport.width);
  }

  double _coordY(String value) {
    if (_obb && bBox != null) {
      final double f = value.trim().endsWith('%')
          ? jsParseFloat(value) / 100
          : jsParseFloat(value);
      return bBox![1] + f * bBox![3];
    }
    return parseLength(value, percentBase: context.viewport.height);
  }

  double _sizeX(String value) {
    if (_obb && bBox != null) {
      final double f = value.trim().endsWith('%')
          ? jsParseFloat(value) / 100
          : jsParseFloat(value);
      return f * bBox![2];
    }
    return parseLength(value, percentBase: context.viewport.width);
  }

  double _sizeY(String value) {
    if (_obb && bBox != null) {
      final double f = value.trim().endsWith('%')
          ? jsParseFloat(value) / 100
          : jsParseFloat(value);
      return f * bBox![3];
    }
    return parseLength(value, percentBase: context.viewport.height);
  }

  /// Input names referenced by [p].
  static List<String?> _inputNames(SvgFilterPrimitive p) {
    switch (p.type) {
      case 'feFlood':
      case 'feImage':
      case 'feTurbulence':
        return const <String?>[];
      case 'feMerge':
        return <String?>[
          for (final SvgFilterPrimitive n in p.children)
            if (n.type == 'feMergeNode') n.input,
        ];
      case 'feBlend':
      case 'feComposite':
      case 'feDisplacementMap':
        return <String?>[p.input, p.input2];
    }
    return <String?>[p.input];
  }

  static const Set<String> _standardInputs = <String>{
    'SourceGraphic',
    'SourceAlpha',
    'BackgroundImage',
    'BackgroundAlpha',
    'FillPaint',
    'StrokePaint',
  };

  /// Default subregion (pixels): the union of the referenced results'
  /// subregions, or the filter region when there are no references, a
  /// standard input is referenced or the primitive is feTile.
  List<int> _defaultSubregion(SvgFilterPrimitive p) {
    final List<int> full = <int>[0, 0, w, h];
    final List<String?> names = _inputNames(p);
    // feTile fills the filter region by default (as in WebKit/Blink).
    if (names.isEmpty || p.type == 'feTile') return full;
    List<int>? union;
    for (final String? name in names) {
      if (name != null && _standardInputs.contains(name)) return full;
      final _FilterResult? r =
          (name != null && _results.containsKey(name)) ? _results[name] : _last;
      if (r == null) return full; // first primitive: SourceGraphic
      union = union == null
          ? List<int>.of(r.region)
          : <int>[
              math.min(union[0], r.region[0]),
              math.min(union[1], r.region[1]),
              math.max(union[2], r.region[2]),
              math.max(union[3], r.region[3]),
            ];
    }
    return union ?? full;
  }

  /// Primitive subregion in pixels (left, top, right, bottom).
  List<int> _subregion(SvgFilterPrimitive p) {
    final Map<String, String> a = p.attributes;
    final List<int> d = _defaultSubregion(p);
    double x = grid.userX(d[0].toDouble());
    double y = grid.userY(d[1].toDouble());
    double rw = (d[2] - d[0]) / grid.scaleX;
    double rh = (d[3] - d[1]) / grid.scaleY;
    if (a['x'] != null) x = _coordX(a['x']!);
    if (a['y'] != null) y = _coordY(a['y']!);
    if (a['width'] != null) rw = _sizeX(a['width']!);
    if (a['height'] != null) rh = _sizeY(a['height']!);
    if (!x.isFinite || !y.isFinite || !(rw > 0) || !(rh > 0)) {
      return <int>[0, 0, 0, 0];
    }
    int clampX(double v) => v.round().clamp(0, w);
    int clampY(double v) => v.round().clamp(0, h);
    return <int>[
      clampX(_px(x)),
      clampY(_py(y)),
      clampX(_px(x + rw)),
      clampY(_py(y + rh)),
    ];
  }

  raster.RasterImage _clip(raster.RasterImage image, List<int> sub) {
    if (sub[0] == 0 && sub[1] == 0 && sub[2] == w && sub[3] == h) return image;
    final raster.RasterImage out = raster.RasterImage(w, h);
    for (int y = sub[1]; y < sub[3]; y++) {
      final int from = (y * w + sub[0]) * 4;
      final int to = (y * w + sub[2]) * 4;
      out.rgba.setRange(from, to, image.rgba, from);
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Inputs and colour spaces
  // ---------------------------------------------------------------------------

  static final Uint8List _toLinearLut = () {
    final Uint8List lut = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      final double c = i / 255;
      final double l = c <= 0.04045
          ? c / 12.92
          : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
      lut[i] = (l * 255 + 0.5).floor();
    }
    return lut;
  }();

  static final Uint8List _toSrgbLut = () {
    final Uint8List lut = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      final double l = i / 255;
      final double c = l <= 0.0031308
          ? l * 12.92
          : 1.055 * math.pow(l, 1 / 2.4).toDouble() - 0.055;
      lut[i] = (c * 255 + 0.5).floor().clamp(0, 255);
    }
    return lut;
  }();

  static raster.RasterImage _convert(raster.RasterImage image,
      {required bool toLinear}) {
    final Uint8List lut = toLinear ? _toLinearLut : _toSrgbLut;
    final raster.RasterImage out = image.clone();
    final Uint8List p = out.rgba;
    for (int i = 0; i < p.length; i += 4) {
      p[i] = lut[p[i]];
      p[i + 1] = lut[p[i + 1]];
      p[i + 2] = lut[p[i + 2]];
    }
    return out;
  }

  /// sRGB colour channel in the primitive's colour space.
  static int _channel(int c, bool linear) => linear ? _toLinearLut[c] : c;

  _FilterResult _sourceResult() =>
      _FilterResult(source, false, <int>[0, 0, w, h]);

  /// Resolves input [name] converted to the requested colour space.
  _FilterResult _inputResult(String? name) {
    switch (name) {
      case 'SourceGraphic':
        return _sourceResult();
      case 'SourceAlpha':
        return _FilterResult(
            raster.alphaOnly(source), false, <int>[0, 0, w, h]);
      case 'BackgroundImage':
      case 'BackgroundAlpha':
      case 'FillPaint':
      case 'StrokePaint':
        return _FilterResult(
            raster.RasterImage(w, h), false, <int>[0, 0, w, h]);
    }
    if (name != null && _results.containsKey(name)) return _results[name]!;
    return _last ?? _sourceResult();
  }

  raster.RasterImage _input(String? name, bool linear) {
    final _FilterResult r = _inputResult(name);
    if (r.linear == linear) return r.image;
    return _convert(r.image, toLinear: linear);
  }

  // ---------------------------------------------------------------------------
  // Primitives
  // ---------------------------------------------------------------------------

  List<double> _numbers(String? value) => parseFloats(value);

  double _number(String? value, double fallback) {
    if (value == null) return fallback;
    final double v = jsParseFloat(value);
    return v.isNaN ? fallback : v;
  }

  RgbColor _color(SvgFilterPrimitive p, String property, String fallback) {
    final RgbColor c = parseColor(
        p.attributes[property] ?? fallback, context.attributeState.color);
    return c.ok ? c : RgbColor.rgb(0, 0, 0);
  }

  raster.RasterImage _apply(SvgFilterPrimitive p, bool linear, List<int> sub) {
    final Map<String, String> a = p.attributes;
    switch (p.type) {
      case 'feGaussianBlur':
        return _blur(_input(p.input, linear), a['stdDeviation']);
      case 'feOffset':
        return raster.offsetImage(
            _input(p.input, linear),
            _userX(_number(a['dx'], 0)) * grid.scaleX,
            _userY(_number(a['dy'], 0)) * grid.scaleY);
      case 'feFlood':
        final RgbColor c = _color(p, 'flood-color', 'black');
        return raster.floodImage(
            w,
            h,
            _channel(c.r, linear),
            _channel(c.g, linear),
            _channel(c.b, linear),
            _number(a['flood-opacity'], 1).clamp(0.0, 1.0) * (c.a ?? 1));
      case 'feDropShadow':
      case '_shadowOnly':
        final raster.RasterImage input = _input(p.input, linear);
        final raster.RasterImage shadow = _dropShadow(p, input, linear);
        if (p.type == '_shadowOnly') return shadow;
        return raster.mergeImages(<raster.RasterImage>[shadow, input], w, h);
      case 'feMerge':
        return raster.mergeImages(<raster.RasterImage>[
          for (final SvgFilterPrimitive n in p.children)
            if (n.type == 'feMergeNode') _input(n.input, linear),
        ], w, h);
      case 'feBlend':
        String mode = a['mode'] ?? 'normal';
        if (!raster.rasterBlendModes.contains(mode)) mode = 'normal';
        return raster.blendImages(
            _input(p.input, linear), _input(p.input2, linear), mode);
      case 'feComposite':
        String op = a['operator'] ?? 'over';
        if (!const <String>{
          'over',
          'in',
          'out',
          'atop',
          'xor',
          'lighter',
          'arithmetic'
        }.contains(op)) {
          op = 'over';
        }
        return raster.compositeImages(
            _input(p.input, linear), _input(p.input2, linear), op,
            k1: _number(a['k1'], 0),
            k2: _number(a['k2'], 0),
            k3: _number(a['k3'], 0),
            k4: _number(a['k4'], 0));
      case 'feColorMatrix':
        return _colorMatrix(p, _input(p.input, linear));
      case 'feComponentTransfer':
        return _componentTransfer(p, _input(p.input, linear));
      case 'feMorphology':
        final List<double> r = _numbers(a['radius'] ?? '0');
        final double rx = r.isEmpty ? 0 : r[0];
        final double ry = r.length > 1 ? r[1] : rx;
        final raster.RasterImage input = _input(p.input, linear);
        if (rx < 0 || ry < 0) throw _FilterError('negative radius');
        if (rx == 0 || ry == 0) return input;
        return raster.morphology(
            input, _userX(rx) * grid.scaleX, _userY(ry) * grid.scaleY,
            dilate: a['operator'] == 'dilate');
      case 'feTile':
        return _tile(_inputResult(p.input), linear, sub);
      case 'feImage':
        return _image(p, linear, sub);
      case 'feTurbulence':
        return _turbulence(p);
      case 'feDisplacementMap':
        return _displacement(p, linear);
      case 'feConvolveMatrix':
        return _convolve(p, _input(p.input, linear));
      case 'feDiffuseLighting':
      case 'feSpecularLighting':
        return _lighting(p, _input(p.input, linear), linear);
    }
    // Unknown primitive: transparent black.
    return raster.RasterImage(w, h);
  }

  raster.RasterImage _blur(raster.RasterImage input, String? stdDeviation) {
    final List<double> s = _numbers(stdDeviation ?? '0');
    final double sx = s.isEmpty ? 0 : s[0];
    final double sy = s.length > 1 ? s[1] : sx;
    if (sx < 0 || sy < 0) throw _FilterError('negative stdDeviation');
    if (sx == 0 && sy == 0) return input;
    return raster.gaussianBlurImage(
        input, _userX(sx) * grid.scaleX, _userY(sy) * grid.scaleY);
  }

  raster.RasterImage _dropShadow(
      SvgFilterPrimitive p, raster.RasterImage input, bool linear) {
    final Map<String, String> a = p.attributes;
    final raster.RasterImage blurred =
        _blur(raster.alphaOnly(input), a['stdDeviation'] ?? '2');
    final RgbColor c = _color(p, 'flood-color', 'black');
    final double opacity =
        _number(a['flood-opacity'], 1).clamp(0.0, 1.0) * (c.a ?? 1);
    final raster.RasterImage flood = raster.floodImage(
        w,
        h,
        _channel(c.r, linear),
        _channel(c.g, linear),
        _channel(c.b, linear),
        opacity);
    final raster.RasterImage colored =
        raster.compositeImages(flood, blurred, 'in');
    return raster.offsetImage(
        colored,
        _userX(_number(a['dx'], 2)) * grid.scaleX,
        _userY(_number(a['dy'], 2)) * grid.scaleY);
  }

  raster.RasterImage _colorMatrix(
      SvgFilterPrimitive p, raster.RasterImage input) {
    final String type = p.attributes['type'] ?? 'matrix';
    final String? values = p.attributes['values'];
    List<double> m;
    switch (type) {
      case 'saturate':
        m = raster.saturateMatrix(values == null ? 1 : _number(values, 1));
        break;
      case 'hueRotate':
        m = raster.hueRotateMatrix(values == null ? 0 : _number(values, 0));
        break;
      case 'luminanceToAlpha':
        m = raster.luminanceToAlphaMatrix();
        break;
      default:
        final List<double> v = _numbers(values);
        if (v.length != 20) return input; // identity
        m = v;
    }
    return raster.colorMatrix(input, m);
  }

  raster.RasterImage _componentTransfer(
      SvgFilterPrimitive p, raster.RasterImage input) {
    raster.TransferFunction fn(String type) {
      for (final SvgFilterPrimitive f in p.children.reversed) {
        if (f.type != type) continue;
        final Map<String, String> a = f.attributes;
        final String kind = a['type'] ?? 'identity';
        return raster.TransferFunction(
          type: kind,
          tableValues: _numbers(a['tableValues']),
          slope: _number(a['slope'], 1),
          intercept: _number(a['intercept'], 0),
          amplitude: _number(a['amplitude'], 1),
          exponent: _number(a['exponent'], 1),
          offset: _number(a['offset'], 0),
        );
      }
      return raster.TransferFunction.identity;
    }

    return raster.componentTransfer(input,
        r: fn('feFuncR'), g: fn('feFuncG'), b: fn('feFuncB'), a: fn('feFuncA'));
  }

  raster.RasterImage _tile(_FilterResult input, bool linear, List<int> sub) {
    final raster.RasterImage src = input.linear == linear
        ? input.image
        : _convert(input.image, toLinear: linear);
    final List<int> r = input.region;
    final int tw = r[2] - r[0], th = r[3] - r[1];
    final raster.RasterImage out = raster.RasterImage(w, h);
    if (tw <= 0 || th <= 0) return out;
    for (int y = sub[1]; y < sub[3]; y++) {
      final int sy = r[1] + ((y - r[1]) % th + th) % th;
      for (int x = sub[0]; x < sub[2]; x++) {
        final int sx = r[0] + ((x - r[0]) % tw + tw) % tw;
        final int si = (sy * w + sx) * 4;
        final int di = (y * w + x) * 4;
        out.rgba.setRange(di, di + 4, src.rgba, si);
      }
    }
    return out;
  }

  raster.RasterImage _image(SvgFilterPrimitive p, bool linear, List<int> sub) {
    final String? href = _href(p.element);
    final _Layer layer = painter.newLayer();
    if (href == null || href.isEmpty) return raster.RasterImage(w, h);
    if (href.startsWith('#')) {
      // Rendered like <use> in the user space of the filtered element.
      final SvgNode? ref = context.refsHandler.get(href.substring(1));
      if (ref == null) return raster.RasterImage(w, h);
      final Context ctx = context.fresh(viewport: context.viewport)
        ..transform = context.transform;
      painter.paintChild(ref, ctx, layer);
    } else {
      final _ImageResource? resource = context.engine.resources.get(href);
      if (resource == null) return raster.RasterImage(w, h);
      final double x = grid.userX(sub[0].toDouble());
      final double y = grid.userY(sub[1].toDouble());
      final double rw = (sub[2] - sub[0]) / grid.scaleX;
      final double rh = (sub[3] - sub[1]) / grid.scaleY;
      if (!(rw > 0) || !(rh > 0)) return raster.RasterImage(w, h);
      final String? par = p.attributes['preserveAspectRatio'];
      if (resource.isSvg) {
        painter._svgImage(resource, context, x, y, rw, rh, par, layer);
      } else {
        final raster.RasterImage? img = _decodeRaster(resource);
        if (img == null) return raster.RasterImage(w, h);
        // preserveAspectRatio (default xMidYMid meet) inside the subregion.
        final PdfMatrix fit = computeViewBoxTransform(
            p.element,
            <double>[0, 0, img.width.toDouble(), img.height.toDouble()],
            x,
            y,
            rw,
            rh,
            context);
        final double dw = img.width * fit.a, dh = img.height * fit.d;
        painter.drawRasterImage(
            img, context.transform, fit.e, fit.f, dw, dh, layer);
      }
    }
    final raster.RasterImage image = painter._layerToImage(layer);
    return linear ? _convert(image, toLinear: true) : image;
  }

  // ---------------------------------------------------------------------------
  // feTurbulence (reference implementation of the Filter Effects spec)
  // ---------------------------------------------------------------------------

  raster.RasterImage _turbulence(SvgFilterPrimitive p) {
    final Map<String, String> a = p.attributes;
    final List<double> freq = _numbers(a['baseFrequency'] ?? '0');
    final double fx = freq.isEmpty ? 0 : freq[0];
    final double fy = freq.length > 1 ? freq[1] : fx;
    if (fx < 0 || fy < 0) throw _FilterError('negative baseFrequency');
    final int octaves = _number(a['numOctaves'], 1).floor();
    final double seed = _number(a['seed'], 0);
    final bool fractal = a['type'] == 'fractalNoise';
    final bool stitch = a['stitchTiles'] == 'stitch';
    final _Turbulence noise = _Turbulence(seed);
    final raster.RasterImage out = raster.RasterImage(w, h);
    final List<int> sub = _subregion(p);
    final double tileX = grid.userX(sub[0].toDouble());
    final double tileY = grid.userY(sub[1].toDouble());
    final double tileW = (sub[2] - sub[0]) / grid.scaleX;
    final double tileH = (sub[3] - sub[1]) / grid.scaleY;
    final Float64List point = Float64List(2);
    for (int y = sub[1]; y < sub[3]; y++) {
      for (int x = sub[0]; x < sub[2]; x++) {
        point[0] = grid.userX(x + 0.5);
        point[1] = grid.userY(y + 0.5);
        final int o = (y * w + x) * 4;
        for (int c = 0; c < 4; c++) {
          double v = noise.turbulence(c, point, fx, fy, octaves, fractal,
              stitch, tileX, tileY, tileW, tileH);
          v = fractal ? (v * 255 + 255) / 2 : v * 255;
          out.rgba[o + c] = v.round().clamp(0, 255);
        }
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // feDisplacementMap
  // ---------------------------------------------------------------------------

  raster.RasterImage _displacement(SvgFilterPrimitive p, bool linear) {
    final Map<String, String> a = p.attributes;
    final _FilterResult inResult = _inputResult(p.input);
    final raster.RasterImage input = inResult.image;
    final raster.RasterImage map = _input(p.input2, linear);
    final double scale = _number(a['scale'], 0);
    final double sx = _userX(scale) * grid.scaleX;
    final double sy = _userY(scale) * grid.scaleY;
    int channel(String? name) {
      switch (name) {
        case 'R':
          return 0;
        case 'G':
          return 1;
        case 'B':
          return 2;
      }
      return 3;
    }

    final int cx = channel(a['xChannelSelector']);
    final int cy = channel(a['yChannelSelector']);
    final raster.RasterImage out = raster.RasterImage(w, h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = (y * w + x) * 4;
        final double dx = sx * (map.rgba[i + cx] / 255 - 0.5);
        final double dy = sy * (map.rgba[i + cy] / 255 - 0.5);
        final int srcX = (x + 0.5 + dx).floor();
        final int srcY = (y + 0.5 + dy).floor();
        if (srcX < 0 || srcY < 0 || srcX >= w || srcY >= h) continue;
        final int s = (srcY * w + srcX) * 4;
        out.rgba.setRange(i, i + 4, input.rgba, s);
      }
    }
    // The displaced image keeps the colour space of `in`.
    return inResult.linear == linear ? out : _convert(out, toLinear: linear);
  }

  // ---------------------------------------------------------------------------
  // feConvolveMatrix
  // ---------------------------------------------------------------------------

  /// Kernel step in pixels: one user unit (or kernelUnitLength).
  int _stepX(String? kernelUnitLength) {
    final List<double> k = _numbers(kernelUnitLength);
    final double unit = k.isEmpty ? 1 : k[0];
    return math.max(1, (_userX(unit) * grid.scaleX).round());
  }

  int _stepY(String? kernelUnitLength) {
    final List<double> k = _numbers(kernelUnitLength);
    final double unit = k.isEmpty ? 1 : (k.length > 1 ? k[1] : k[0]);
    return math.max(1, (_userY(unit) * grid.scaleY).round());
  }

  raster.RasterImage _convolve(SvgFilterPrimitive p, raster.RasterImage input) {
    final Map<String, String> a = p.attributes;
    final List<double> order = _numbers(a['order'] ?? '3');
    final int ox = order.isEmpty ? 3 : order[0].round();
    final int oy = order.length > 1 ? order[1].round() : ox;
    final List<double> kernel = _numbers(a['kernelMatrix']);
    if (ox < 1 || oy < 1 || kernel.length != ox * oy) {
      throw _FilterError('invalid kernelMatrix');
    }
    double divisor = _number(a['divisor'], 0);
    if (divisor == 0) {
      divisor = kernel.fold(0.0, (double s, double v) => s + v);
      if (divisor == 0) divisor = 1;
    }
    final double bias = _number(a['bias'], 0);
    final int tx =
        a['targetX'] == null ? ox ~/ 2 : _number(a['targetX'], 0).floor();
    final int ty =
        a['targetY'] == null ? oy ~/ 2 : _number(a['targetY'], 0).floor();
    if (tx < 0 || tx >= ox || ty < 0 || ty >= oy) {
      throw _FilterError('invalid target');
    }
    final String edge = a['edgeMode'] ?? 'duplicate';
    final bool preserveAlpha = a['preserveAlpha'] == 'true';
    final int stepX = _stepX(a['kernelUnitLength']);
    final int stepY = _stepY(a['kernelUnitLength']);
    final Float32List src = input.toPremultiplied();
    final Float32List dst = Float32List(src.length);
    final Float64List acc = Float64List(4);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        acc.fillRange(0, 4, 0);
        for (int j = 0; j < oy; j++) {
          for (int i = 0; i < ox; i++) {
            int sx = x + (i - tx) * stepX;
            int sy = y + (j - ty) * stepY;
            if (sx < 0 || sx >= w || sy < 0 || sy >= h) {
              if (edge == 'none') continue;
              if (edge == 'wrap') {
                sx = (sx % w + w) % w;
                sy = (sy % h + h) % h;
              } else {
                sx = sx.clamp(0, w - 1);
                sy = sy.clamp(0, h - 1);
              }
            }
            // The kernel is applied rotated by 180°.
            final double k = kernel[(oy - 1 - j) * ox + (ox - 1 - i)];
            final int s = (sy * w + sx) * 4;
            final double sa = src[s + 3];
            for (int c = 0; c < 3; c++) {
              acc[c] += k *
                  (preserveAlpha ? (sa > 0 ? src[s + c] / sa : 0) : src[s + c]);
            }
            acc[3] += k * sa;
          }
        }
        final int o = (y * w + x) * 4;
        final double alpha = preserveAlpha
            ? src[o + 3]
            : (acc[3] / divisor + bias).clamp(0.0, 1.0);
        dst[o + 3] = alpha;
        for (int c = 0; c < 3; c++) {
          double v = acc[c] / divisor + bias * (preserveAlpha ? 1 : alpha);
          if (preserveAlpha) {
            v = v.clamp(0.0, 1.0) * alpha;
          } else {
            v = v.clamp(0.0, alpha);
          }
          dst[o + c] = v;
        }
      }
    }
    return raster.RasterImage.fromPremultiplied(w, h, dst);
  }

  // ---------------------------------------------------------------------------
  // Lighting
  // ---------------------------------------------------------------------------

  raster.RasterImage _lighting(
      SvgFilterPrimitive p, raster.RasterImage input, bool linear) {
    final Map<String, String> a = p.attributes;
    final bool specular = p.type == 'feSpecularLighting';
    final double surfaceScale = _number(a['surfaceScale'], 1);
    final double kd = _number(a['diffuseConstant'], 1);
    final double ks = _number(a['specularConstant'], 1);
    final double specExp = _number(a['specularExponent'], 1);
    if (!specular && kd < 0) throw _FilterError('negative diffuseConstant');
    if (specular && ks < 0) throw _FilterError('negative specularConstant');
    final RgbColor color = _color(p, 'lighting-color', 'white');
    final double lr = _channel(color.r, linear) / 255;
    final double lg = _channel(color.g, linear) / 255;
    final double lb = _channel(color.b, linear) / 255;

    SvgFilterPrimitive? light;
    for (final SvgFilterPrimitive c in p.children) {
      if (c.type == 'feDistantLight' ||
          c.type == 'fePointLight' ||
          c.type == 'feSpotLight') {
        light = c;
      }
    }
    final raster.RasterImage out = raster.RasterImage(w, h);
    if (light == null) return out;
    final Map<String, String> la = light.attributes;
    // Light geometry in user space (primitiveUnits for positions).
    double lx = 0, ly = 0, lz = 0, px = 0, py = 0, pz = 0;
    double dlx = 0, dly = 0, dlz = 0; // distant light direction
    if (light.type == 'feDistantLight') {
      final double az = _number(la['azimuth'], 0) * math.pi / 180;
      final double el = _number(la['elevation'], 0) * math.pi / 180;
      dlx = math.cos(az) * math.cos(el);
      dly = math.sin(az) * math.cos(el);
      dlz = math.sin(el);
    } else {
      double posX(String? v) => _obb && bBox != null
          ? bBox![0] + _number(v, 0) * bBox![2]
          : _number(v, 0);
      double posY(String? v) => _obb && bBox != null
          ? bBox![1] + _number(v, 0) * bBox![3]
          : _number(v, 0);
      double posZ(String? v) => _obb && bBox != null
          ? _number(v, 0) *
              math.sqrt((bBox![2] * bBox![2] + bBox![3] * bBox![3]) / 2)
          : _number(v, 0);
      lx = posX(la['x']);
      ly = posY(la['y']);
      lz = posZ(la['z']);
      px = posX(la['pointsAtX']);
      py = posY(la['pointsAtY']);
      pz = posZ(la['pointsAtZ']);
    }
    final bool spot = light.type == 'feSpotLight';
    final double spotExp = _number(la['specularExponent'], 1);
    final String? cone = la['limitingConeAngle'];
    final double cosCone =
        cone == null ? -2 : math.cos(_number(cone, 90).abs() * math.pi / 180);
    double sdx = px - lx, sdy = py - ly, sdz = pz - lz;
    final double sLen = math.sqrt(sdx * sdx + sdy * sdy + sdz * sdz);
    if (sLen > 0) {
      sdx /= sLen;
      sdy /= sLen;
      sdz /= sLen;
    }

    // Surface: alpha × surfaceScale, sampled one kernel unit apart.
    final int stepX = _stepX(a['kernelUnitLength']);
    final int stepY = _stepY(a['kernelUnitLength']);
    double alphaAt(int x, int y) {
      final int cx = x.clamp(0, w - 1);
      final int cy = y.clamp(0, h - 1);
      return input.rgba[(cy * w + cx) * 4 + 3] / 255;
    }

    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        // Sobel normal (interior kernel; clamped samples at the edges).
        final double tl = alphaAt(x - stepX, y - stepY);
        final double t = alphaAt(x, y - stepY);
        final double tr = alphaAt(x + stepX, y - stepY);
        final double l = alphaAt(x - stepX, y);
        final double r = alphaAt(x + stepX, y);
        final double bl = alphaAt(x - stepX, y + stepY);
        final double b = alphaAt(x, y + stepY);
        final double br = alphaAt(x + stepX, y + stepY);
        final double nx =
            -surfaceScale / 4 * ((tr + 2 * r + br) - (tl + 2 * l + bl));
        final double ny =
            -surfaceScale / 4 * ((bl + 2 * b + br) - (tl + 2 * t + tr));
        final double nLen = math.sqrt(nx * nx + ny * ny + 1);
        final double nnx = nx / nLen, nny = ny / nLen, nnz = 1 / nLen;

        double vx, vy, vz;
        double cr = lr, cg = lg, cb = lb;
        if (light.type == 'feDistantLight') {
          vx = dlx;
          vy = dly;
          vz = dlz;
        } else {
          final double ux = grid.userX(x + 0.5);
          final double uy = grid.userY(y + 0.5);
          final double z = surfaceScale * alphaAt(x, y);
          vx = lx - ux;
          vy = ly - uy;
          vz = lz - z;
          final double len = math.sqrt(vx * vx + vy * vy + vz * vz);
          if (len > 0) {
            vx /= len;
            vy /= len;
            vz /= len;
          }
          if (spot) {
            final double minusLDotS = -(vx * sdx + vy * sdy + vz * sdz);
            if (minusLDotS <= 0 || minusLDotS < cosCone) {
              cr = cg = cb = 0;
            } else {
              final double f = math.pow(minusLDotS, spotExp).toDouble();
              cr *= f;
              cg *= f;
              cb *= f;
            }
          }
        }
        final int o = (y * w + x) * 4;
        if (!specular) {
          final double nDotL = nnx * vx + nny * vy + nnz * vz;
          final double f = kd * nDotL;
          out.rgba[o] = (f * cr * 255).round().clamp(0, 255);
          out.rgba[o + 1] = (f * cg * 255).round().clamp(0, 255);
          out.rgba[o + 2] = (f * cb * 255).round().clamp(0, 255);
          out.rgba[o + 3] = 255;
        } else {
          double hx = vx, hy = vy, hz = vz + 1;
          final double hLen = math.sqrt(hx * hx + hy * hy + hz * hz);
          if (hLen > 0) {
            hx /= hLen;
            hy /= hLen;
            hz /= hLen;
          }
          final double nDotH = nnx * hx + nny * hy + nnz * hz;
          final double f =
              nDotH <= 0 ? 0 : ks * math.pow(nDotH, specExp).toDouble();
          final double sr = (f * cr).clamp(0.0, 1.0);
          final double sg = (f * cg).clamp(0.0, 1.0);
          final double sb = (f * cb).clamp(0.0, 1.0);
          final double sa = math.max(sr, math.max(sg, sb));
          if (sa <= 0) continue;
          // The result is premultiplied (alpha = max channel).
          out.rgba[o] = (sr / sa * 255).round().clamp(0, 255);
          out.rgba[o + 1] = (sg / sa * 255).round().clamp(0, 255);
          out.rgba[o + 2] = (sb / sa * 255).round().clamp(0, 255);
          out.rgba[o + 3] = (sa * 255).round().clamp(0, 255);
        }
      }
    }
    return out;
  }
}

/// Perlin turbulence, ported from the reference code of the Filter Effects
/// specification (feTurbulence).
class _Turbulence {
  static const int _bSize = 0x100;
  static const int _bm = 0xff;
  static const int _perlinN = 0x1000;
  static const int _randM = 2147483647;
  static const int _randA = 16807;
  static const int _randQ = 127773;
  static const int _randR = 2836;

  final List<int> _lattice = List<int>.filled(_bSize + _bSize + 2, 0);
  final List<List<List<double>>> _gradient = List<List<List<double>>>.generate(
      4,
      (_) => List<List<double>>.generate(
          _bSize + _bSize + 2, (_) => <double>[0, 0]));

  _Turbulence(double seedValue) {
    int seed = seedValue.round();
    if (seed <= 0) seed = -(seed % (_randM - 1)) + 1;
    if (seed > _randM - 1) seed = _randM - 1;
    int random() {
      seed = _randA * (seed % _randQ) - _randR * (seed ~/ _randQ);
      if (seed <= 0) seed += _randM;
      return seed;
    }

    for (int k = 0; k < 4; k++) {
      for (int i = 0; i < _bSize; i++) {
        _lattice[i] = i;
        for (int j = 0; j < 2; j++) {
          _gradient[k][i][j] =
              ((random() % (_bSize + _bSize)) - _bSize) / _bSize;
        }
        final List<double> g = _gradient[k][i];
        final double s = math.sqrt(g[0] * g[0] + g[1] * g[1]);
        if (s > 0) {
          g[0] /= s;
          g[1] /= s;
        }
      }
    }
    for (int i = _bSize - 1; i > 0; i--) {
      final int k = _lattice[i];
      final int j = random() % _bSize;
      _lattice[i] = _lattice[j];
      _lattice[j] = k;
    }
    for (int i = 0; i < _bSize + 2; i++) {
      _lattice[_bSize + i] = _lattice[i];
      for (int k = 0; k < 4; k++) {
        _gradient[k][_bSize + i] = <double>[
          _gradient[k][i][0],
          _gradient[k][i][1],
        ];
      }
    }
  }

  static double _sCurve(double t) => t * t * (3 - 2 * t);
  static double _lerp(double t, double a, double b) => a + t * (b - a);

  double _noise2(int channel, double vx, double vy, _Stitch? stitch) {
    double t = vx + _perlinN;
    int bx0 = t.truncate();
    int bx1 = bx0 + 1;
    final double rx0 = t - t.truncate();
    final double rx1 = rx0 - 1;
    t = vy + _perlinN;
    int by0 = t.truncate();
    int by1 = by0 + 1;
    final double ry0 = t - t.truncate();
    final double ry1 = ry0 - 1;
    // If stitching, adjust lattice points accordingly.
    if (stitch != null) {
      if (bx0 >= stitch.wrapX) bx0 -= stitch.width;
      if (bx1 >= stitch.wrapX) bx1 -= stitch.width;
      if (by0 >= stitch.wrapY) by0 -= stitch.height;
      if (by1 >= stitch.wrapY) by1 -= stitch.height;
    }
    bx0 &= _bm;
    bx1 &= _bm;
    by0 &= _bm;
    by1 &= _bm;
    final int i = _lattice[bx0];
    final int j = _lattice[bx1];
    final int b00 = _lattice[i + by0];
    final int b10 = _lattice[j + by0];
    final int b01 = _lattice[i + by1];
    final int b11 = _lattice[j + by1];
    final double sx = _sCurve(rx0);
    final double sy = _sCurve(ry0);
    final List<List<double>> g = _gradient[channel];
    double u = rx0 * g[b00][0] + ry0 * g[b00][1];
    double v = rx1 * g[b10][0] + ry0 * g[b10][1];
    final double a = _lerp(sx, u, v);
    u = rx0 * g[b01][0] + ry1 * g[b01][1];
    v = rx1 * g[b11][0] + ry1 * g[b11][1];
    final double b = _lerp(sx, u, v);
    return _lerp(sy, a, b);
  }

  /// Turbulence value of [channel] at [point] (user space).
  double turbulence(
      int channel,
      Float64List point,
      double baseFreqX,
      double baseFreqY,
      int numOctaves,
      bool fractalSum,
      bool doStitching,
      double tileX,
      double tileY,
      double tileWidth,
      double tileHeight) {
    _Stitch? stitch;
    double fx = baseFreqX, fy = baseFreqY;
    if (doStitching) {
      // adjust the base frequencies so that the tile size is an integer
      // number of periods
      if (fx != 0) {
        final double lo = (tileWidth * fx).floor() / tileWidth;
        final double hi = (tileWidth * fx).ceil() / tileWidth;
        fx = (fx / lo < hi / fx) ? lo : hi;
      }
      if (fy != 0) {
        final double lo = (tileHeight * fy).floor() / tileHeight;
        final double hi = (tileHeight * fy).ceil() / tileHeight;
        fy = (fy / lo < hi / fy) ? lo : hi;
      }
      final int sw = (tileWidth * fx + 0.5).floor();
      final int sh = (tileHeight * fy + 0.5).floor();
      stitch = _Stitch(sw, sh, (tileX * fx + _perlinN + sw).floor(),
          (tileY * fy + _perlinN + sh).floor());
    }
    double sum = 0;
    double vx = point[0] * fx;
    double vy = point[1] * fy;
    double ratio = 1;
    for (int n = 0; n < numOctaves; n++) {
      final double v = _noise2(channel, vx, vy, stitch);
      sum += fractalSum ? v / ratio : v.abs() / ratio;
      vx *= 2;
      vy *= 2;
      ratio *= 2;
      if (stitch != null) {
        // update stitch values: subtracting PerlinN before the
        // multiplication and adding it afterwards simplifies to
        // subtracting it once
        stitch = _Stitch(2 * stitch.width, 2 * stitch.height,
            2 * stitch.wrapX - _perlinN, 2 * stitch.wrapY - _perlinN);
      }
    }
    return sum;
  }
}

class _Stitch {
  final int width, height, wrapX, wrapY;

  _Stitch(this.width, this.height, this.wrapX, this.wrapY);
}
