part of 'svg2pdf.dart';

/// A gradient stop.
class StopData {
  /// RGB color (0–255).
  final List<int> color;

  /// `stop-opacity`.
  final double opacity;

  /// Offset (0–1).
  final double offset;

  /// Creates a stop.
  StopData(this.color, this.opacity, this.offset);
}

/// Common base of the gradients (svg2pdf.js `Gradient`).
abstract class Gradient extends NonRenderedNode {
  final String _pdfGradientType;
  bool _contextColorResolved = false;
  RgbColor? _contextColor;
  List<StopData>? _stops;

  /// Creates the node; [pdfGradientType] is `axial` or `radial`.
  Gradient(String pdfGradientType, super.element, super.children)
      : _pdfGradientType = pdfGradientType;

  /// Whether the gradient coordinates are relative to the bounding box.
  bool get isObjectBoundingBox {
    final String? units = inheritedAttribute('gradientUnits');
    return units == null || units.toLowerCase() == 'objectboundingbox';
  }

  @override
  void apply(Context context) {
    final String? id = element.attributes['id'];
    if (id == null) return;

    final List<StopData> colors = getStops(context.styleSheets);
    GState? gState;
    // svg2pdf.js uses the mean stop opacity as constant alpha. Dart-only:
    // a uniform stop opacity stays a constant alpha, varying opacities are
    // painted exactly through a soft mask (see [_StopOpacityMask]).
    if (colors.isNotEmpty &&
        !hasVaryingStopOpacity(context.styleSheets) &&
        colors.first.opacity != 1) {
      gState = GState(opacity: colors.first.opacity);
    }

    final ShadingPattern pattern = ShadingPattern(
      gradientType: _pdfGradientType,
      coords: getCoordinates(context),
      colors: <Map<String, dynamic>>[
        for (final StopData s in colors)
          <String, dynamic>{'offset': s.offset, 'color': s.color},
      ],
      gState: gState,
    );
    context.pdf.addShadingPattern(context.refsHandler.resourceKey(id), pattern);
  }

  /// Shading coordinates (`[x1, y1, x2, y2]` or `[fx, fy, 0, cx, cy, r]`).
  List<double> getCoordinates(Context context);

  /// Whether the stops have different opacities (painted through a soft
  /// mask, Dart-only).
  bool hasVaryingStopOpacity(StyleSheets styleSheets) {
    final List<StopData> stops = getStops(styleSheets);
    return stops.any((StopData s) => s.opacity != stops.first.opacity);
  }

  /// Attribute [name] of this gradient or, when absent, of the gradients it
  /// references through `href` (Dart-only: svg2pdf.js ignores `href`).
  String? inheritedAttribute(String name) {
    Gradient? current = this;
    final Set<Gradient> seen = <Gradient>{};
    while (current != null && seen.add(current)) {
      final String? value = current.element.attributes[name];
      if (value != null && value.isNotEmpty) return value;
      current = current._referenced;
    }
    return null;
  }

  /// The `gradientTransform` (or CSS `transform`) of this gradient, with
  /// `href` inheritance.
  String? gradientTransform(Context context) {
    Gradient? current = this;
    final Set<Gradient> seen = <Gradient>{};
    while (current != null && seen.add(current)) {
      final String? value = getAttribute(current.element, context.styleSheets,
          'gradientTransform', 'transform');
      if (value != null) return value;
      current = current._referenced;
    }
    return null;
  }

  Gradient? get _referenced {
    final String? href = _href(element);
    if (href == null || !href.startsWith('#')) return null;
    // Walk to the root and search the parsed tree for the referenced id.
    SvgNode root = this;
    while (root.parent != null) {
      root = root.parent!;
    }
    final String id = href.substring(1);
    Gradient? found;
    void visit(SvgNode node) {
      if (found != null) return;
      if (node is Gradient && node.element.attributes['id'] == id) {
        found = node;
        return;
      }
      node.children.forEach(visit);
    }

    visit(root);
    return identical(found, this) ? null : found;
  }

  /// Coordinate attribute [name] (default [fallback]); percentages are
  /// fractions in objectBoundingBox units and relative to the viewport
  /// otherwise.
  double coordinate(String name, String fallback, Context context,
      {required double percentBase}) {
    final String value = inheritedAttribute(name) ?? fallback;
    if (value.trim().endsWith('%')) {
      final double p = jsParseFloat(value);
      return isObjectBoundingBox ? p / 100 : p * percentBase / 100;
    }
    return parseLength(value);
  }

  /// Stops (with `href` inheritance); cached.
  List<StopData> getStops(StyleSheets styleSheets) {
    if (_stops != null) return _stops!;

    // Only need to calculate contextColor once
    if (!_contextColorResolved) {
      _contextColorResolved = true;
      SvgNode? ancestor = this;
      while (ancestor != null) {
        final String? colorAttr =
            getAttribute(ancestor.element, styleSheets, 'color');
        if (colorAttr != null) {
          _contextColor = parseColor(colorAttr, null);
          break;
        }
        ancestor = ancestor.parent;
      }
    }

    final List<StopData> stops = <StopData>[];
    double lastOffset = 0;
    for (final SvgNode stop in children) {
      if (stop.element.localName.toLowerCase() != 'stop') continue;
      final String? colorAttr =
          getAttribute(stop.element, styleSheets, 'color');
      final RgbColor color = parseColor(
          getAttribute(stop.element, styleSheets, 'stop-color') ?? '',
          colorAttr != null ? parseColor(colorAttr, null) : _contextColor);
      double opacity = jsParseFloat(
          getAttribute(stop.element, styleSheets, 'stop-opacity') ?? '1');
      if (opacity.isNaN) opacity = 1;
      if (color.a != null && !color.a!.isNaN) opacity *= color.a!;
      double offset =
          parseGradientOffset(stop.element.attributes['offset'] ?? '0');
      if (offset.isNaN) offset = 0;
      // SVG: offsets are clamped to [0, 1] and never decrease.
      offset = math.max(lastOffset, math.min(1, math.max(0, offset)));
      lastOffset = offset;
      stops.add(StopData(<int>[color.r, color.g, color.b], opacity, offset));
    }
    if (stops.isEmpty) {
      final Gradient? referenced = _referenced;
      if (referenced != null) return _stops = referenced.getStops(styleSheets);
    }
    return _stops = stops;
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      defaultBoundingBox(element, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  /// Converts a percentage offset to a fraction.
  static double parseGradientOffset(String value) {
    final double parsedValue = jsParseFloat(value);
    if (!parsedValue.isNaN && value.contains('%')) return parsedValue / 100;
    return parsedValue;
  }
}

/// `<linearGradient>`.
class LinearGradient extends Gradient {
  /// Creates the node.
  LinearGradient(SvgXmlElement element, List<SvgNode> children)
      : super('axial', element, children);

  @override
  List<double> getCoordinates(Context context) {
    final double w = context.viewport.width;
    final double h = context.viewport.height;
    return <double>[
      coordinate('x1', '0', context, percentBase: w),
      coordinate('y1', '0', context, percentBase: h),
      coordinate('x2', '1', context, percentBase: w),
      coordinate('y2', '0', context, percentBase: h),
    ];
  }
}

/// `<radialGradient>`.
class RadialGradient extends Gradient {
  /// Creates the node.
  RadialGradient(SvgXmlElement element, List<SvgNode> children)
      : super('radial', element, children);

  @override
  List<double> getCoordinates(Context context) {
    final double w = context.viewport.width;
    final double h = context.viewport.height;
    final double d = _diagonal(context.viewport);
    final String cx = inheritedAttribute('cx') ?? '0.5';
    final String cy = inheritedAttribute('cy') ?? '0.5';
    return <double>[
      coordinate('fx', cx, context, percentBase: w),
      coordinate('fy', cy, context, percentBase: h),
      0,
      coordinate('cx', '0.5', context, percentBase: w),
      coordinate('cy', '0.5', context, percentBase: h),
      coordinate('r', '0.5', context, percentBase: d),
    ];
  }
}

/// `<pattern>` (tiling pattern).
class Pattern extends NonRenderedNode {
  /// Creates the node.
  Pattern(super.element, super.children);

  /// The registered tiling pattern (set by [apply]); its content stream is
  /// reused for pattern strokes.
  TilingPattern? renderedPattern;

  @override
  void apply(Context context) {
    final String? id = element.attributes['id'];
    if (id == null) return;

    // the transformations directly at the node are written to the pattern
    // transformation matrix
    final List<double> bBox = getBoundingBox(context);
    final TilingPattern pattern = TilingPattern(
      boundingBox: <double>[
        bBox[0],
        bBox[1],
        bBox[0] + bBox[2],
        bBox[1] + bBox[3]
      ],
      xStep: bBox[2],
      yStep: bBox[3],
    );

    context.pdf.beginTilingPattern(pattern);
    // continue without transformation
    for (final SvgNode child in children) {
      child.render(context.fresh(attributeState: context.attributeState));
    }
    context.pdf.endTilingPattern(context.refsHandler.resourceKey(id), pattern);
    renderedPattern = pattern;
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      defaultBoundingBox(element, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);
}

/// Gradient strokes (Dart-only): a `/PatternType 2` shading pattern set as
/// the stroking color before the path (or text) is painted.
class _GradientStroke {
  /// Sets the stroking color; returns `false` when the gradient has fewer
  /// than two stops.
  static bool apply(GraphicsNode node, GradientFill fill, Context context) {
    final JsPdf pdf = context.pdf;
    final List<StopData> stops = fill.gradient.getStops(context.styleSheets);
    if (stops.length < 2) return false;
    // pattern space -> default space of the content stream
    final PdfMatrix matrix = pdf.matrixMult(
        pdf.matrixMult(fill.gradientMatrix(node, context), context.transform),
        context.streamTransform);
    final String dictionary = _shadingPatternDictionary(
        fill.gradient is RadialGradient,
        fill.gradient.getCoordinates(context),
        stops,
        matrix);
    final Map<String, String> registry =
        (pdf.pluginData['svg2pdf.strokePatterns'] ??= <String, String>{})
            as Map<String, String>;
    String? name = registry[dictionary];
    if (name == null) {
      name = context.engine.uniqueName('SvgSP');
      registry[dictionary] = name;
      pdf.registerResource('Pattern', name, () {
        final int id = pdf.internal.newObject();
        pdf.internal.out(dictionary);
        pdf.internal.out('endobj');
        return id;
      });
    }
    pdf.addRawContent('/Pattern CS /$name SCN');
    // Stop opacities: shading patterns have no alpha, so (like the gradient
    // fills, which use one ExtGState for the whole shading) the mean stop
    // opacity becomes the stroke opacity.
    if (stops.any((StopData s) => s.opacity != 1)) {
      double sum = 0;
      for (final StopData s in stops) {
        sum += s.opacity;
      }
      pdf.setGState(GState(
          strokeOpacity:
              sum / stops.length * _strokeAlpha(context.attributeState)));
    }
    return true;
  }

  static String _shadingPatternDictionary(bool radial, List<double> coords,
      List<StopData> stops, PdfMatrix matrix) {
    final String m =
        matrix.join(' ', formatter: (num v) => _formatNumber(v.toDouble()));
    return '<< /Type /Pattern /PatternType 2 /Matrix [$m] '
        '/Shading ${_shadingDictionary(radial, coords, stops)} >>';
  }
}

/// An axial (`radial == false`) or radial shading dictionary for [stops];
/// with [opacity] a `/DeviceGray` shading of the stop opacities (used as
/// luminosity soft mask).
String _shadingDictionary(
    bool radial, List<double> coords, List<StopData> stops,
    {bool opacity = false}) {
  String n(double v) => _formatNumber(v);
  String value(StopData s) => opacity
      ? n(s.opacity)
      : '${n(s.color[0] / 255)} ${n(s.color[1] / 255)} ${n(s.color[2] / 255)}';
  String type2(StopData a, StopData b) =>
      '<< /FunctionType 2 /Domain [0 1] /C0 [${value(a)}] /C1 [${value(b)}] /N 1 >>';
  final List<StopData> all = <StopData>[
    if (stops.first.offset > 0)
      StopData(stops.first.color, stops.first.opacity, 0),
    ...stops,
    if (stops.last.offset < 1)
      StopData(stops.last.color, stops.last.opacity, 1),
  ];
  final List<String> functions = <String>[];
  final List<String> bounds = <String>[];
  final List<String> encode = <String>[];
  for (int i = 0; i + 1 < all.length; i++) {
    functions.add(type2(all[i], all[i + 1]));
    encode.add('0 1');
    if (i > 0) bounds.add(n(all[i].offset));
  }
  final String function = functions.length == 1
      ? functions.single
      : '<< /FunctionType 3 /Domain [0 1] /Functions [${functions.join(' ')}] '
          '/Bounds [${bounds.join(' ')}] /Encode [${encode.join(' ')}] >>';
  return '<< /ShadingType ${radial ? 3 : 2} '
      '/ColorSpace /${opacity ? 'DeviceGray' : 'DeviceRGB'} '
      '/Coords [${coords.map(n).join(' ')}] /Function $function '
      '/Extend [true true] >>';
}

/// Exact gradient stop opacities (Dart-only; svg2pdf.js uses the mean stop
/// opacity as constant alpha): an ExtGState whose luminosity soft mask
/// paints the stop opacities as a gray shading with the gradient's
/// geometry.
class _StopOpacityMask {
  /// Registers the soft mask for [gradient] painted with [matrix] (gradient
  /// space → current user space) over [box] (`[x, y, w, h]` in the current
  /// user space) and returns the ExtGState resource name.
  static String register(
      Context context, Gradient gradient, PdfMatrix matrix, List<double> box) {
    final JsPdf pdf = context.pdf;
    final String shading = _shadingDictionary(
        gradient is RadialGradient,
        gradient.getCoordinates(context),
        gradient.getStops(context.styleSheets),
        opacity: true);
    final Map<String, String> registry =
        (pdf.pluginData['svg2pdf.opacityShadings'] ??= <String, String>{})
            as Map<String, String>;
    String? name = registry[shading];
    if (name == null) {
      name = context.engine.uniqueName('SvgOSh');
      registry[shading] = name;
      pdf.registerResource('Shading', name, () {
        final int id = pdf.internal.newObject();
        pdf.internal.out(shading);
        pdf.internal.out('endobj');
        return id;
      });
    }
    final String m =
        matrix.join(' ', formatter: (num v) => _formatNumber(v.toDouble()));
    return _TransparencyGroup._registerExtGState(
        context, box, '$m cm\n/$name sh', 'luminosity', 1);
  }

  /// Fills the path drawn by [drawPath] with the gradient [fill] ([data]
  /// from [GradientFill.getFillData]) through the stop-opacity soft mask;
  /// [box] bounds the filled area in the current user space. The soft mask
  /// is set before the path is constructed (no graphics state operators
  /// inside a path object).
  static void fill(Context context, GradientFill fill, PatternData data,
      List<double> box, void Function() drawPath,
      {bool evenOdd = false}) {
    final JsPdf pdf = context.pdf;
    final String gs =
        register(context, fill.gradient, data.matrix ?? pdf.unitMatrix, box);
    pdf.saveGraphicsState();
    pdf.addRawContent('/$gs gs');
    drawPath();
    if (evenOdd) {
      pdf.fillEvenOdd(data);
    } else {
      pdf.fill(data);
    }
    pdf.restoreGraphicsState();
  }
}

/// Tiling pattern strokes (Dart-only): a copy of the `<pattern>`'s tiling
/// pattern with the matrix for the stroked element, set as the stroking
/// color.
class _TilingStroke {
  /// Sets the stroking color; returns `false` when the pattern could not be
  /// rendered.
  static bool apply(GraphicsNode node, PatternFill fill, Context context) {
    final JsPdf pdf = context.pdf;
    final PatternData? data = fill.getFillData(node, context);
    final TilingPattern? source = fill.pattern.renderedPattern;
    if (data == null || source == null) return false;
    // The matrix jsPDF would use for a fill with [data].
    final PdfMatrix matrix = pdf.matrixMult(data.matrix ?? pdf.unitMatrix,
        PdfMatrix(1, 0, 0, -1, 0, pdf.getPageHeight()));
    final List<double> boundingBox = data.boundingBox ?? source.boundingBox;
    final double xStep = data.xStep ?? source.xStep;
    final double yStep = data.yStep ?? source.yStep;
    final String signature = '${data.key}|${matrix.join(' ')}|'
        '${boundingBox.join(' ')}|$xStep|$yStep';
    final Map<String, String> registry =
        (pdf.pluginData['svg2pdf.strokeTilingPatterns'] ??= <String, String>{})
            as Map<String, String>;
    String? id = registry[signature];
    if (id == null) {
      final TilingPattern copy = TilingPattern(
        boundingBox: boundingBox,
        xStep: xStep,
        yStep: yStep,
        gState: source.gState,
        matrix: matrix,
      );
      final String key = context.engine.uniqueName('${data.key}|stroke');
      pdf.beginTilingPattern(copy);
      pdf.addRawContent(source.stream);
      pdf.endTilingPattern(key, copy);
      id = pdf.getPatternId(key);
      if (id == null) return false;
      registry[signature] = id;
    }
    pdf.addRawContent('/Pattern CS /$id SCN');
    return true;
  }
}

/// Compact PDF number formatting (up to 6 decimals, no trailing zeros).
String _formatNumber(double value) {
  if (value.isNaN || value.isInfinite) return '0';
  String s = value.toStringAsFixed(6);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  if (s == '-0') s = '0';
  return s;
}
