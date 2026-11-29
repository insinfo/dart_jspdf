part of 'svg2pdf.dart';

/// A fill or stroke paint (svg2pdf.js `Fill`).
abstract class Fill {
  /// Pattern data passed to jsPDF's `fill()` family, or `null` for plain
  /// colors.
  PatternData? getFillData(GraphicsNode forNode, Context context);
}

/// A solid color paint.
class ColorFill implements Fill {
  /// The color.
  final RgbColor color;

  /// Creates the paint.
  ColorFill(this.color);

  @override
  PatternData? getFillData(GraphicsNode forNode, Context context) => null;
}

/// A `linearGradient` / `radialGradient` paint (shading pattern).
class GradientFill implements Fill {
  /// Referenced id.
  final String key;

  /// The gradient node.
  final Gradient gradient;

  /// Creates the paint.
  GradientFill(this.key, this.gradient);

  /// Registers the shading pattern (once) and returns its document key.
  String ensureRendered(Context context) {
    context.refsHandler.getRendered(key, null, (SvgNode node) {
      (node as Gradient).apply(context.fresh());
    });
    return context.refsHandler.resourceKey(key);
  }

  /// Matrix from gradient space to the user space of [forNode].
  PdfMatrix gradientMatrix(GraphicsNode forNode, Context context) {
    // for "userSpaceOnUse" this is the current transformation: tfMatrix
    // for "objectBoundingBox" or default, the gradient gets scaled and
    // transformed to the bounding box
    final String? units = gradient.inheritedAttribute('gradientUnits');
    PdfMatrix gradientUnitsMatrix;
    if (units == null || units.toLowerCase() == 'objectboundingbox') {
      final List<double> bBox = forNode.getBoundingBox(context);
      gradientUnitsMatrix = PdfMatrix(bBox[2], 0, 0, bBox[3], bBox[0], bBox[1]);
    } else {
      gradientUnitsMatrix = context.pdf.unitMatrix;
    }
    // matrix that is applied to the gradient before any other transformations
    final PdfMatrix gradientTransform =
        parseTransform(gradient.gradientTransform(context), context);
    return context.pdf.matrixMult(gradientTransform, gradientUnitsMatrix);
  }

  @override
  PatternData? getFillData(GraphicsNode forNode, Context context) {
    final String patternKey = ensureRendered(context);
    return PatternData(
        key: patternKey, matrix: gradientMatrix(forNode, context));
  }
}

/// A `<pattern>` paint (tiling pattern).
class PatternFill implements Fill {
  /// Referenced id.
  final String key;

  /// The pattern node.
  final Pattern pattern;

  /// Creates the paint.
  PatternFill(this.key, this.pattern);

  @override
  PatternData? getFillData(GraphicsNode forNode, Context context) {
    context.refsHandler.getRendered(key, null, (SvgNode node) {
      (node as Pattern).apply(context.fresh());
    });
    final JsPdf pdf = context.pdf;

    List<double>? boundingBox;
    double xStep = 0;
    double yStep = 0;

    List<double>? bBox;
    PdfMatrix patternUnitsMatrix = pdf.unitMatrix;
    final String? patternUnits = _attr(pattern.element, 'patternUnits');
    if (patternUnits == null ||
        patternUnits.toLowerCase() == 'objectboundingbox') {
      bBox = forNode.getBoundingBox(context);
      patternUnitsMatrix = PdfMatrix(1, 0, 0, 1, bBox[0], bBox[1]);

      final List<double> fillBBox = pattern.getBoundingBox(context);
      final double x = _or(fillBBox[0] * bBox[0], () => 0);
      final double y = _or(fillBBox[1] * bBox[1], () => 0);
      final double width = _or(fillBBox[2] * bBox[2], () => 0);
      final double height = _or(fillBBox[3] * bBox[3], () => 0);
      boundingBox = <double>[x, y, x + width, y + height];
      xStep = width;
      yStep = height;
    }

    PdfMatrix patternContentUnitsMatrix = pdf.unitMatrix;
    final String? contentUnits = _attr(pattern.element, 'patternContentUnits');
    if (contentUnits != null &&
        contentUnits.toLowerCase() == 'objectboundingbox') {
      bBox ??= forNode.getBoundingBox(context);
      patternContentUnitsMatrix = PdfMatrix(bBox[2], 0, 0, bBox[3], 0, 0);

      final List<double> fillBBox =
          boundingBox ?? pattern.getBoundingBox(context);
      final double x = _or(fillBBox[0] / bBox[0], () => 0);
      final double y = _or(fillBBox[1] / bBox[1], () => 0);
      final double width = _or(fillBBox[2] / bBox[2], () => 0);
      final double height = _or(fillBBox[3] / bBox[3], () => 0);
      boundingBox = <double>[x, y, x + width, y + height];
      xStep = width;
      yStep = height;
    }

    PdfMatrix patternTransformMatrix = pdf.unitMatrix;
    final String? patternTransform = getAttribute(
        pattern.element, context.styleSheets, 'patternTransform', 'transform');
    if (patternTransform != null) {
      patternTransformMatrix = parseTransform(patternTransform, context);
    }

    PdfMatrix matrix = patternContentUnitsMatrix;
    matrix = pdf.matrixMult(matrix, patternUnitsMatrix); // translate by
    matrix = pdf.matrixMult(matrix, patternTransformMatrix);
    matrix = pdf.matrixMult(matrix, context.transform);

    // jsPDF maps the matrix with its fixed advanced-API flip
    // (1 0 0 -1 0 pageHeight), which is only right at the top level of a
    // pt document without offset. Pre-compensate with the actual CTM of the
    // content stream so that patterns also work with x/y offsets, other
    // units, nested viewports and inside form XObjects.
    final PdfMatrix desired = pdf.matrixMult(matrix, context.streamTransform);
    final PdfMatrix flip = PdfMatrix(1, 0, 0, -1, 0, pdf.getPageHeight());
    return PatternData(
      key: context.refsHandler.resourceKey(key),
      boundingBox: boundingBox,
      // jsPDF clones the pattern with `xStep || pattern.xStep`: 0 means
      // "keep the pattern's own step".
      xStep: _truthy(xStep) ? xStep : null,
      yStep: _truthy(yStep) ? yStep : null,
      matrix: pdf.matrixMult(desired, flip),
    );
  }
}

/// Parses a `fill` value (svg2pdf.js `parseFill`).
Fill? parseFill(String fill, Context context) {
  final String? fillUrl = iriReferenceId(fill);
  if (fillUrl != null) {
    final SvgNode? fillNode = context.refsHandler.get(fillUrl);
    if (fillNode is Gradient) {
      return _getGradientFill(fillUrl, fillNode, context);
    } else if (fillNode is Pattern) {
      return PatternFill(fillUrl, fillNode);
    }
    // Unsupported fill argument: svg2pdf.js fills black. Browsers use the
    // fallback color after the reference, if any.
    final String fallback = fill.replaceFirst(_iriReference, '').trim();
    if (fallback.isNotEmpty) {
      if (fallback == 'none') return null;
      final RgbColor color = parseColor(fallback, context.attributeState.color);
      if (color.ok) return ColorFill(color);
    }
    return ColorFill(RgbColor.parse('rgb(0, 0, 0)'));
  }
  // plain color
  final RgbColor fillColor = parseColor(fill, context.attributeState.color);
  if (fillColor.ok) return ColorFill(fillColor);
  return null;
}

/// Parses a `stroke` paint server reference (Dart-only: svg2pdf.js ignores
/// gradient and pattern strokes). Returns `null` when [stroke] is not a
/// gradient or pattern reference.
Fill? _parseStrokePaintServer(String stroke, Context context) {
  final String? id = iriReferenceId(stroke);
  if (id == null) return null;
  final SvgNode? node = context.refsHandler.get(id);
  if (node is Gradient) {
    final Fill? fill = _getGradientFill(id, node, context);
    return fill ?? ColorFill(RgbColor.rgb(0, 0, 0, 0));
  }
  if (node is Pattern) return PatternFill(id, node);
  return null;
}

Fill? _getGradientFill(String fillUrl, Gradient gradient, Context context) {
  // "It is necessary that at least two stops are defined to have a gradient
  // effect. If no stops are defined, then painting shall occur as if 'none'
  // were specified as the paint style. If one stop is defined, then paint
  // with the solid color fill using the color defined for that gradient
  // stop."
  final List<StopData> stops = gradient.getStops(context.styleSheets);
  if (stops.isEmpty) return null;
  if (stops.length == 1) {
    final StopData stop = stops[0];
    return ColorFill(RgbColor.rgb(
        stop.color[0], stop.color[1], stop.color[2], stop.opacity));
  }
  return GradientFill(fillUrl, gradient);
}
