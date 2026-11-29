part of 'svg2pdf.dart';

/// `m1` then `m2` (svg2pdf.js `matrixMult`).
PdfMatrix _mul(PdfMatrix m1, PdfMatrix m2) => m2.multiply(m1);

/// Pixel grid of a filter: the filter region of the filtered element, in
/// its user space, sampled at [scaleX]/[scaleY] pixels per user unit.
class _RasterGrid {
  /// Size in pixels.
  final int width;
  final int height;

  /// User-space position of the grid's top-left corner.
  final double originX;
  final double originY;

  /// Pixels per user unit.
  final double scaleX;
  final double scaleY;

  /// Inverse of the filtered element's transform (user space → CTM).
  final PdfMatrix elementInverse;

  _RasterGrid(this.width, this.height, this.originX, this.originY, this.scaleX,
      this.scaleY, this.elementInverse);

  /// Filtered element's user space → pixels.
  PdfMatrix get userToPixels =>
      PdfMatrix(scaleX, 0, 0, scaleY, -originX * scaleX, -originY * scaleY);

  /// Maps a context transform (user space of some node → CTM) to pixels.
  PdfMatrix toPixels(PdfMatrix transform) =>
      _mul(_mul(transform, elementInverse), userToPixels);

  /// User x of pixel column [px] (centre when `+ 0.5`).
  double userX(double px) => originX + px / scaleX;

  /// User y of pixel row [py].
  double userY(double py) => originY + py / scaleY;

  int get pixelCount => width * height;
}

/// Premultiplied float RGBA canvas (0..1).
typedef _Layer = Float32List;

/// A paint evaluated per pixel.
abstract class _RasterPaint {
  /// Premultiplied colour (r, g, b, a) at pixel ([x], [y]) into [out].
  void sample(int x, int y, Float64List out);
}

class _SolidPaint implements _RasterPaint {
  final double r, g, b, a;

  _SolidPaint(int r, int g, int b, [this.a = 1])
      : r = r / 255,
        g = g / 255,
        b = b / 255;

  @override
  void sample(int x, int y, Float64List out) {
    out[0] = r * a;
    out[1] = g * a;
    out[2] = b * a;
    out[3] = a;
  }
}

/// Linear / radial gradient sampled in gradient space (pad spread).
class _GradientPaint implements _RasterPaint {
  final bool radial;
  final List<double> coords;
  final List<StopData> stops;
  final PdfMatrix pixelToGradient;

  _GradientPaint(this.radial, this.coords, this.stops, this.pixelToGradient);

  double _t(double gx, double gy) {
    if (!radial) {
      final double dx = coords[2] - coords[0];
      final double dy = coords[3] - coords[1];
      final double len2 = dx * dx + dy * dy;
      if (len2 == 0) return 1;
      return ((gx - coords[0]) * dx + (gy - coords[1]) * dy) / len2;
    }
    // Two-point conical gradient with focal point f, circle (c, r):
    // find t with |p - (f + t (c - f))| = t r.
    final double fx = coords[0], fy = coords[1];
    final double cx = coords[3], cy = coords[4], r = coords[5];
    if (r <= 0) return 1;
    final double cdx = cx - fx, cdy = cy - fy;
    final double pdx = gx - fx, pdy = gy - fy;
    final double a = cdx * cdx + cdy * cdy - r * r;
    final double b = pdx * cdx + pdy * cdy;
    final double c = pdx * pdx + pdy * pdy;
    if (a.abs() < 1e-12) return b == 0 ? 0 : c / (2 * b);
    final double disc = b * b - a * c;
    if (disc < 0) return 1;
    final double sq = math.sqrt(disc);
    double t = (b - sq) / a;
    if (!(t >= 0)) t = (b + sq) / a;
    // The focus inside the circle gives a < 0; pick the positive root.
    if (a < 0) t = (b - sq) / a;
    return t.isFinite ? t : 1;
  }

  @override
  void sample(int x, int y, Float64List out) {
    final PdfMatrix m = pixelToGradient;
    final double px = x + 0.5, py = y + 0.5;
    final double gx = m.a * px + m.c * py + m.e;
    final double gy = m.b * px + m.d * py + m.f;
    double t = _t(gx, gy);
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    StopData s0 = stops.first;
    StopData s1 = stops.last;
    for (int i = 0; i < stops.length; i++) {
      if (stops[i].offset >= t) {
        s1 = stops[i];
        s0 = i > 0 ? stops[i - 1] : stops[i];
        break;
      }
      s0 = stops[i];
      s1 = stops[i];
    }
    final double span = s1.offset - s0.offset;
    final double f = span <= 0 ? 0 : (t - s0.offset) / span;
    final double a = s0.opacity + (s1.opacity - s0.opacity) * f;
    for (int c = 0; c < 3; c++) {
      out[c] = (s0.color[c] + (s1.color[c] - s0.color[c]) * f) / 255 * a;
    }
    out[3] = a;
  }
}

/// Rasterizes SVG content (the "SourceGraphic" of filters) into a pixel
/// grid, re-implementing the vector rendering semantics on top of the
/// raster library.
///
/// Approximations: tiling-pattern paints are a solid colour (the first
/// fill colour found in the pattern), gradients use `pad` spreading, text
/// in the standard 14 fonts (which have no outlines) is drawn as per-glyph
/// ink boxes, undecodable images as a neutral grey box, and markers are
/// not drawn.
class _RasterPainter {
  final _RasterGrid grid;
  final JsPdf pdf;
  int _depth = 0;

  _RasterPainter(this.grid, this.pdf);

  _Layer newLayer() => Float32List(grid.pixelCount * 4);

  /// Paints the content of the filtered element [node] ([context] is its
  /// prepared rendering context).
  void paintElement(SvgNode node, Context context, _Layer target) =>
      _content(node, context, target);

  /// Paints [node] as a child of [parent] (full rendering semantics).
  void paintChild(SvgNode node, Context parent, _Layer target) {
    if (node is NonRenderedNode || node is VoidNode) return;
    if (!node.isVisible(parent.attributeState.visibility != 'hidden', parent)) {
      return;
    }
    if (_depth > 48) return;
    _depth++;
    try {
      final Context ctx = parent.clone();
      _Layer? clipRect;
      if (node is Svg) {
        PdfMatrix outer = parent.transform;
        final String? t = node.element.attributes['transform'];
        if (t != null) outer = _mul(parseTransform(t, ctx), outer);
        ctx.transform = outer;
        if (!ctx.withinUse &&
            getAttribute(node.element, ctx.styleSheets, 'overflow') !=
                'visible') {
          final raster.RasterPath rect = raster.RasterPath()
            ..addRect(node._getX(ctx), node._getY(ctx), node._getWidth(ctx),
                node._getHeight(ctx));
          clipRect = _coverageLayer(_fillCoverage(rect, outer));
        }
        final List<double>? vb = node._getViewBox();
        ctx.viewport = ctx.withinUse
            ? ctx.viewport
            : (vb != null
                ? Viewport(vb[2], vb[3])
                : Viewport(node._getWidth(ctx), node._getHeight(ctx)));
        ctx.transform = _mul(node.computeNodeTransformCore(ctx), outer);
      } else {
        ctx.transform = _mul(node.computeNodeTransform(ctx), parent.transform);
      }
      parseAttributes(ctx, node);
      if (clipRect == null) {
        _decorated(node, ctx, target);
      } else {
        final _Layer layer = newLayer();
        _decorated(node, ctx, layer);
        _compositeLayer(target, layer, 1, clipRect);
      }
    } finally {
      _depth--;
    }
  }

  /// Applies filter, clip-path, mask and group opacity of [node].
  void _decorated(SvgNode node, Context ctx, _Layer target) {
    final StyleSheets sheets = ctx.styleSheets;
    final SvgXmlElement e = node.element;
    final String? filterId = iriReferenceId(getAttribute(e, sheets, 'filter'));
    final SvgNode? filterNode =
        filterId == null ? null : ctx.refsHandler.get(filterId);
    final String? clipAttr = getAttribute(e, sheets, 'clip-path');
    final ClipPath? clip = (clipAttr == null || clipAttr == 'none')
        ? null
        : getClipPathNode(clipAttr, node, ctx);
    final String? maskId = iriReferenceId(getAttribute(e, sheets, 'mask'));
    final SvgNode? maskNode =
        maskId == null ? null : ctx.refsHandler.get(maskId);
    double groupOpacity = 1;
    if (node is RenderedNode &&
        node.usesGroupOpacity &&
        !ctx.withinUse &&
        getAttribute(e, sheets, 'opacity') != null) {
      groupOpacity = ctx.attributeState.opacity;
      ctx.attributeState.opacity = 1;
    }
    if (filterNode is! FilterNode &&
        clip == null &&
        maskNode is! MaskNode &&
        groupOpacity >= 1) {
      _content(node, ctx, target);
      return;
    }
    _Layer layer = newLayer();
    _content(node, ctx, layer);
    if (filterNode is FilterNode) {
      layer = _nestedFilter(filterNode, node, ctx, layer);
    }
    Uint8List? mask;
    if (clip != null) mask = _clipCoverage(clip, node, ctx);
    if (maskNode is MaskNode) {
      final Uint8List? m = _maskCoverage(maskNode, node, ctx);
      mask = m == null
          ? Uint8List(grid.pixelCount)
          : (mask == null ? m : _multiplyMasks(mask, m));
    }
    _compositeLayer(target, layer, groupOpacity, null, mask);
  }

  _Layer _nestedFilter(
      FilterNode filterNode, SvgNode node, Context ctx, _Layer source) {
    final SvgFilterDefinition def = filterNode.definition(ctx);
    // Evaluate on this grid; the nested element's user space is mapped
    // through its (axis-aligned part of the) transform.
    final PdfMatrix m = grid.toPixels(ctx.transform);
    final double sx = math.sqrt(m.a * m.a + m.b * m.b);
    final double sy = math.sqrt(m.c * m.c + m.d * m.d);
    final PdfMatrix inv = m.inversed();
    final _RasterGrid local = _RasterGrid(
        grid.width, grid.height, inv.e, inv.f, sx, sy, grid.elementInverse);
    final List<double>? bBox = _Bounds.of(node, ctx, ctx.pdf.unitMatrix,
        visual: false, ownTransform: false);
    final _FilterEvaluator evaluator = _FilterEvaluator(
        def, local, ctx, bBox, node, this, _layerToImage(source),
        region: def.region(bBox, ctx.viewport));
    try {
      return evaluator.evaluate().image.toPremultiplied();
    } on _FilterError {
      return newLayer();
    }
  }

  /// Paints the content of [node] without its decorations.
  void _content(SvgNode node, Context ctx, _Layer target) {
    if (node is GeometryNode) {
      _geometry(node, ctx, target);
    } else if (node is TextNode) {
      _text(node, ctx, target);
    } else if (node is ImageNode) {
      _image(node, ctx, target);
    } else if (node is Use) {
      _use(node, ctx, target);
    } else if (node is SwitchNode) {
      final SvgNode? child = node._selected(ctx);
      if (child != null) paintChild(child, ctx, target);
    } else if (node is ContainerNode || node is SymbolNode) {
      for (final SvgNode child in node.children) {
        paintChild(child, ctx, target);
      }
    }
  }

  // -------------------------------------------------------------------------
  // Geometry
  // -------------------------------------------------------------------------

  static raster.RasterPath _toRaster(SvgPath path) {
    final raster.RasterPath out = raster.RasterPath();
    for (final PathSegment s in path.segments) {
      if (s is MoveTo) {
        out.moveTo(s.x, s.y);
      } else if (s is LineTo) {
        out.lineTo(s.x, s.y);
      } else if (s is CurveTo) {
        out.cubicTo(s.x1, s.y1, s.x2, s.y2, s.x, s.y);
      } else {
        out.close();
      }
    }
    return out;
  }

  Uint8List _fillCoverage(raster.RasterPath user, PdfMatrix toCtm,
      {bool evenOdd = false}) {
    final PdfMatrix m = grid.toPixels(toCtm);
    return raster.rasterizeFill(
        user.transformed(m.a, m.b, m.c, m.d, m.e, m.f), grid.width, grid.height,
        evenOdd: evenOdd);
  }

  Uint8List _strokeCoverage(
      raster.RasterPath user, PdfMatrix toCtm, AttributeState state) {
    final PdfMatrix m = grid.toPixels(toCtm);
    final double scale = math.sqrt((m.a * m.d - m.b * m.c).abs());
    final raster.RasterPath outline = raster.strokeToPath(user,
        lineWidth: state.strokeWidth,
        lineCap: state.strokeLinecap,
        lineJoin: state.strokeLinejoin,
        miterLimit: state.strokeMiterlimit.isNaN ? 4 : state.strokeMiterlimit,
        dash: state.strokeDasharray ?? const <double>[],
        dashOffset: state.strokeDashoffset,
        tolerance: scale > 0 ? 0.25 / scale : 0.25);
    return raster.rasterizeFill(
        outline.transformed(m.a, m.b, m.c, m.d, m.e, m.f),
        grid.width,
        grid.height);
  }

  SvgPath? _geometryPath(GeometryNode node, Context ctx) {
    if (node is Line) {
      final Viewport vp = ctx.viewport;
      double l(String name, double base) =>
          _lengthOr0(_attr(node.element, name), percentBase: base);
      return SvgPath()
          .moveTo(l('x1', vp.width), l('y1', vp.height))
          .lineTo(l('x2', vp.width), l('y2', vp.height));
    }
    return node.getPath(ctx);
  }

  void _geometry(GeometryNode node, Context ctx, _Layer target) {
    final SvgPath? path = _geometryPath(node, ctx);
    if (path == null || path.segments.isEmpty) return;
    final AttributeState state = ctx.attributeState;
    final raster.RasterPath user = _toRaster(path);
    final Fill? fill = state.fill;
    if (fill != null && node is! Line) {
      final bool evenOdd =
          getAttribute(node.element, ctx.styleSheets, 'fill-rule') == 'evenodd';
      _paintCoverage(
          target,
          _fillCoverage(user, ctx.transform, evenOdd: evenOdd),
          _paintFor(fill, node, ctx),
          _fillAlpha(state));
    }
    final Fill? stroke = state.stroke;
    if (stroke != null && state.strokeWidth > 0) {
      _paintCoverage(target, _strokeCoverage(user, ctx.transform, state),
          _paintFor(stroke, node, ctx), _strokeAlpha(state));
    }
  }

  _RasterPaint _paintFor(Fill fill, GraphicsNode node, Context ctx) {
    if (fill is ColorFill) {
      return _SolidPaint(fill.color.r, fill.color.g, fill.color.b);
    }
    if (fill is GradientFill) {
      final List<StopData> stops = fill.gradient.getStops(ctx.styleSheets);
      if (stops.length >= 2) {
        final PdfMatrix gradientToPixels =
            _mul(fill.gradientMatrix(node, ctx), grid.toPixels(ctx.transform));
        return _GradientPaint(
            fill.gradient is RadialGradient,
            fill.gradient.getCoordinates(ctx),
            stops,
            gradientToPixels.inversed());
      }
    }
    if (fill is PatternFill) {
      for (final SvgXmlElement e in fill.pattern.element.descendantsAndSelf) {
        final String? f = getAttribute(e, ctx.styleSheets, 'fill');
        if (f == null) continue;
        final RgbColor c = parseColor(f, ctx.attributeState.color);
        if (c.ok) return _SolidPaint(c.r, c.g, c.b, c.a ?? 1);
      }
    }
    return _SolidPaint(0, 0, 0);
  }

  /// Source-over of [paint] masked by [coverage] × [alpha] onto [target].
  void _paintCoverage(
      _Layer target, Uint8List coverage, _RasterPaint paint, double alpha) {
    if (!(alpha > 0)) return;
    final Float64List c = Float64List(4);
    final int w = grid.width;
    for (int i = 0; i < coverage.length; i++) {
      final int cov = coverage[i];
      if (cov == 0) continue;
      paint.sample(i % w, i ~/ w, c);
      final double k = cov / 255 * alpha;
      final double sa = c[3] * k;
      if (sa <= 0) continue;
      final int j = i * 4;
      final double inv = 1 - sa;
      target[j] = c[0] * k + target[j] * inv;
      target[j + 1] = c[1] * k + target[j + 1] * inv;
      target[j + 2] = c[2] * k + target[j + 2] * inv;
      target[j + 3] = sa + target[j + 3] * inv;
    }
  }

  /// Source-over of [layer] (× [alpha], × [mask], × [clip] alpha).
  void _compositeLayer(_Layer target, _Layer layer, double alpha,
      [_Layer? clip, Uint8List? mask]) {
    for (int i = 0, p = 0; i < target.length; i += 4, p++) {
      double k = alpha;
      if (mask != null) k *= mask[p] / 255;
      if (clip != null) k *= clip[i + 3];
      if (k <= 0) continue;
      final double sa = layer[i + 3] * k;
      if (sa <= 0) continue;
      final double inv = 1 - sa;
      target[i] = layer[i] * k + target[i] * inv;
      target[i + 1] = layer[i + 1] * k + target[i + 1] * inv;
      target[i + 2] = layer[i + 2] * k + target[i + 2] * inv;
      target[i + 3] = sa + target[i + 3] * inv;
    }
  }

  _Layer _coverageLayer(Uint8List coverage) {
    final _Layer layer = newLayer();
    for (int i = 0; i < coverage.length; i++) {
      final double a = coverage[i] / 255;
      layer[i * 4 + 3] = a;
    }
    return layer;
  }

  static Uint8List _multiplyMasks(Uint8List a, Uint8List b) {
    final Uint8List out = Uint8List(a.length);
    for (int i = 0; i < a.length; i++) {
      out[i] = (a[i] * b[i] + 127) ~/ 255;
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Clip paths and masks
  // -------------------------------------------------------------------------

  Uint8List _clipCoverage(ClipPath clip, SvgNode target, Context ctx) {
    PdfMatrix base = ctx.transform;
    final String? units = _attr(clip.element, 'clipPathUnits');
    if (units != null && units.toLowerCase() == 'objectboundingbox') {
      final List<double> b = target.getBoundingBox(ctx);
      base = _mul(PdfMatrix(b[2], 0, 0, b[3], b[0], b[1]), base);
    }
    final PdfMatrix clipMatrix = _mul(clip.computeNodeTransform(ctx), base);
    final Uint8List out = Uint8List(grid.pixelCount);
    for (final SvgNode child in clip.children) {
      final Context fresh = ctx.fresh(withinClipPath: true)
        ..viewport = ctx.viewport;
      if (!child.isVisible(true, fresh)) continue;
      fresh.transform = _mul(child.computeNodeTransform(fresh), clipMatrix);
      parseAttributes(fresh, child);
      Uint8List? cov;
      if (child is GeometryNode) {
        final SvgPath? path = _geometryPath(child, fresh);
        if (path == null || path.segments.isEmpty) continue;
        final String? rule =
            getAttribute(child.element, ctx.styleSheets, 'clip-rule') ??
                getAttribute(clip.element, ctx.styleSheets, 'clip-rule');
        cov = _fillCoverage(_toRaster(path), fresh.transform,
            evenOdd: rule == 'evenodd');
      } else if (child is TextNode) {
        final raster.RasterPath glyphs = raster.RasterPath();
        _collectText(child, fresh, (_TextPiece piece) {
          glyphs.addPath(_textOutline(piece));
        });
        cov = raster.rasterizeFill(glyphs, grid.width, grid.height);
      }
      if (cov == null) continue;
      for (int i = 0; i < out.length; i++) {
        if (cov[i] > out[i]) out[i] = cov[i];
      }
    }
    return out;
  }

  Uint8List? _maskCoverage(MaskNode mask, SvgNode node, Context ctx) {
    final List<double>? bBox = _Bounds.of(node, ctx, ctx.pdf.unitMatrix,
        visual: false, ownTransform: false);
    final List<double>? region = mask.region(bBox, ctx);
    if (region == null) return null;
    final Context maskContext = ctx.fresh(viewport: ctx.viewport);
    maskContext.transform = ctx.transform;
    if (mask.contentUnitsObjectBoundingBox && bBox != null) {
      maskContext.transform = _mul(
          PdfMatrix(bBox[2], 0, 0, bBox[3], bBox[0], bBox[1]), ctx.transform);
    }
    parseAttributes(maskContext, mask);
    maskContext.attributeState.opacity = 1;
    final _Layer layer = newLayer();
    for (final SvgNode child in mask.children) {
      paintChild(child, maskContext, layer);
    }
    final Uint8List regionCov = _fillCoverage(
        raster.RasterPath()
          ..addRect(region[0], region[1], region[2], region[3]),
        ctx.transform);
    final bool alpha = mask.maskType(ctx) == 'alpha';
    final Uint8List out = Uint8List(grid.pixelCount);
    for (int p = 0, i = 0; p < out.length; p++, i += 4) {
      final double v = alpha
          ? layer[i + 3]
          : 0.3 * layer[i] + 0.59 * layer[i + 1] + 0.11 * layer[i + 2];
      out[p] = (v.clamp(0.0, 1.0) * regionCov[p] + 0.5).floor();
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Text
  // -------------------------------------------------------------------------

  /// Runs the vector text layout of [node] with a sink instead of jsPDF
  /// `text()`; the PDF operators produced meanwhile are discarded.
  void _collectText(TextNode node, Context ctx, _TextSink sink) {
    final _Capture capture = _Capture.begin(ctx.pdf);
    final _TextSink? previous = ctx._textSink;
    ctx._textSink = sink;
    try {
      node.renderCore(ctx);
    } finally {
      ctx._textSink = previous;
      capture.end();
    }
  }

  void _text(TextNode node, Context ctx, _Layer target) {
    _collectText(node, ctx, (_TextPiece piece) {
      final AttributeState state = piece.state;
      if (piece.renderingMode == 'invisible' || piece.renderingMode == 'clip') {
        return;
      }
      final raster.RasterPath user = _textOutline(piece, inUserSpace: true);
      final bool hasOutlines = _hasOutlines(piece);
      final Fill? fill = state.fill;
      if (fill != null && piece.renderingMode != 'stroke') {
        final PdfMatrix m = grid.toPixels(piece.transform);
        final Uint8List cov = raster.rasterizeFill(
            user.transformed(m.a, m.b, m.c, m.d, m.e, m.f),
            grid.width,
            grid.height);
        _paintCoverage(target, cov, _paintFor(fill, node, ctx),
            _fillAlpha(state) * (hasOutlines ? 1 : 0.55));
      }
      final Fill? stroke = state.stroke;
      if (stroke != null &&
          state.strokeWidth > 0 &&
          hasOutlines &&
          piece.renderingMode != 'fill') {
        _paintCoverage(target, _strokeCoverage(user, piece.transform, state),
            _paintFor(stroke, node, ctx), _strokeAlpha(state));
      }
    });
  }

  static final Expando<raster.TrueTypeOutlineReader> _readers =
      Expando<raster.TrueTypeOutlineReader>();

  raster.TrueTypeOutlineReader? _reader(TTFFont font) {
    if (!font.glyf.exists) return null;
    return _readers[font] ??= raster.TrueTypeOutlineReader(
      data: font.rawData,
      glyfOffset: font.glyf.offset,
      locate: (int glyph) =>
          (offset: font.loca.indexOf(glyph), length: font.loca.lengthOf(glyph)),
    );
  }

  bool _hasOutlines(_TextPiece piece) {
    final Object? ttf = resolvePdfFont(pdf, piece.state).metadata['ttf'];
    return ttf is TTFFont && ttf.glyf.exists;
  }

  /// Glyph outlines of [piece] in its user space (or in pixels).
  raster.RasterPath _textOutline(_TextPiece piece, {bool inUserSpace = false}) {
    final AttributeState state = piece.state;
    final double size = state.fontSize;
    final PdfFont font = resolvePdfFont(pdf, state);
    // Baseline shift of jsPDF text() (advanced API).
    final double height = size / pdf.scaleFactor;
    final double descent = height * (pdf.getLineHeightFactor() - 1);
    double y = piece.y;
    switch (piece.baseline) {
      case 'bottom':
        y -= descent;
        break;
      case 'top':
        y += height - descent;
        break;
      case 'hanging':
        y += height - 2 * descent;
        break;
      case 'middle':
        y += height / 2 - descent;
        break;
    }
    final raster.RasterPath user = raster.RasterPath();
    final Object? metadata = font.metadata['ttf'];
    final raster.TrueTypeOutlineReader? reader =
        metadata is TTFFont ? _reader(metadata) : null;
    double pen = piece.x;
    if (reader != null) {
      final TTFFont ttf = metadata as TTFFont;
      final double unitScale = size / ttf.head.unitsPerEm;
      for (final int rune in piece.text.runes) {
        final int glyph = ttf.characterToGlyph(rune);
        user.addPath(
            reader.outline(glyph), unitScale, 0, 0, -unitScale, pen, y);
        pen += ttf.widthOfGlyph(glyph) / 1000 * size + piece.charSpace;
      }
    } else {
      // Standard fonts have no outlines: approximate glyph ink boxes.
      final List<double> widths = pdf.getCharWidthsArray(piece.text,
          font: font, fontSize: size, charSpace: 0);
      for (int i = 0; i < piece.text.length; i++) {
        final String ch = piece.text[i];
        final double w = (i < widths.length ? widths[i] : 0.5) * size;
        if (ch.trim().isNotEmpty) {
          double top = 0.7;
          double bottom = 0;
          if (RegExp(r'[a-z]').hasMatch(ch) && !'bdfhiklt'.contains(ch)) {
            top = 0.5;
          }
          if ('gjpqy'.contains(ch)) bottom = 0.2;
          user.addRect(
              pen + w * 0.1, y - top * size, w * 0.8, (top + bottom) * size);
        }
        pen += w + piece.charSpace;
      }
    }
    if (inUserSpace) return user;
    final PdfMatrix m = grid.toPixels(piece.transform);
    return user.transformed(m.a, m.b, m.c, m.d, m.e, m.f);
  }

  // -------------------------------------------------------------------------
  // Use and images
  // -------------------------------------------------------------------------

  void _use(Use node, Context ctx, _Layer target) {
    final String? url = _href(node.element);
    if (url == null || !url.startsWith('#')) return;
    final SvgNode? refNode = ctx.refsHandler.get(url.substring(1));
    if (refNode == null) return;
    final Viewport vp = ctx.viewport;
    String? a(SvgXmlElement e, String name) =>
        getAttribute(e, ctx.styleSheets, name);
    double x = _lengthOr0(a(node.element, 'x'), percentBase: vp.width);
    double y = _lengthOr0(a(node.element, 'y'), percentBase: vp.height);
    final bool opensViewport = nodeIs(refNode.element, 'symbol,svg') &&
        (refNode.element.attributes['viewBox'] ?? '').isNotEmpty;
    final Context child = ctx.clone(withinUse: true);
    if (opensViewport) {
      final double width = parseLength(
          _orStr(a(node.element, 'width'), () => a(refNode.element, 'width')) ??
              '100%',
          percentBase: vp.width);
      final double height = parseLength(
          _orStr(a(node.element, 'height'),
                  () => a(refNode.element, 'height')) ??
              '100%',
          percentBase: vp.height);
      x += _lengthOr0(a(refNode.element, 'x'), percentBase: vp.width);
      y += _lengthOr0(a(refNode.element, 'y'), percentBase: vp.height);
      final PdfMatrix t = computeViewBoxTransform(
          refNode.element,
          parseFloats(refNode.element.attributes['viewBox']),
          x,
          y,
          width,
          height,
          ctx);
      child
        ..viewport = Viewport(width, height)
        ..transform = _mul(t, ctx.transform);
      final _Layer layer = newLayer();
      if (refNode is SymbolNode) {
        parseAttributes(child, refNode);
        _content(refNode, child, layer);
      } else {
        // <svg> referenced by <use>: its x/y/viewBox are applied above.
        final Context svgCtx = child.clone();
        parseAttributes(svgCtx, refNode);
        for (final SvgNode c in refNode.children) {
          paintChild(c, svgCtx, layer);
        }
      }
      _Layer? clip;
      if (getAttribute(refNode.element, ctx.styleSheets, 'overflow') !=
          'visible') {
        clip = _coverageLayer(_fillCoverage(
            raster.RasterPath()..addRect(x, y, width, height), ctx.transform));
      }
      _compositeLayer(target, layer, 1, clip);
      return;
    }
    child.transform = _mul(PdfMatrix(1, 0, 0, 1, x, y), ctx.transform);
    if (refNode is SymbolNode) {
      parseAttributes(child, refNode);
      _content(refNode, child, target);
    } else {
      paintChild(refNode, child, target);
    }
  }

  void _image(ImageNode node, Context ctx, _Layer target) {
    final String? url = node._imageUrl;
    if (url == null || url.isEmpty) return;
    final Viewport vp = ctx.viewport;
    String? a(String name) => getAttribute(node.element, ctx.styleSheets, name);
    final double width = _lengthOr0(a('width'), percentBase: vp.width);
    final double height = _lengthOr0(a('height'), percentBase: vp.height);
    final double x = _lengthOr0(a('x'), percentBase: vp.width);
    final double y = _lengthOr0(a('y'), percentBase: vp.height);
    if (!(width > 0) || !(height > 0)) return;
    final _ImageResource? resource = ctx.engine.resources.get(url);
    if (resource == null) return;
    if (resource.isSvg) {
      _svgImage(resource, ctx, x, y, width, height,
          node.element.attributes['preserveAspectRatio'], target);
      return;
    }
    drawRasterImage(
        _decodeRaster(resource), ctx.transform, x, y, width, height, target);
  }

  /// Renders an SVG image resource into the rectangle (x, y, w, h).
  void _svgImage(_ImageResource resource, Context ctx, double x, double y,
      double width, double height, String? preserveAspectRatio, _Layer target) {
    final SvgXmlElement? svgElement = _parseSvgImage(resource);
    if (svgElement == null) return;
    if (preserveAspectRatio == null ||
        !preserveAspectRatio.contains('defer') ||
        (svgElement.attributes['preserveAspectRatio'] ?? '').isEmpty) {
      svgElement.attributes['preserveAspectRatio'] = preserveAspectRatio ?? '';
    }
    svgElement.attributes['x'] = _jsNumberString(x);
    svgElement.attributes['y'] = _jsNumberString(y);
    svgElement.attributes['width'] = _jsNumberString(width);
    svgElement.attributes['height'] = _jsNumberString(height);
    final Map<String, SvgNode> idMap = <String, SvgNode>{};
    final SvgNode svgnode = parse(svgElement, idMap);
    final StyleSheets sheets = StyleSheets(svgElement, false)
      ..loadSync((String _) => null);
    final Context nested = ctx.fresh(
      refsHandler: ReferencesHandler(idMap),
      styleSheets: sheets,
      viewport: Viewport(width, height),
    )..transform = ctx.transform;
    paintChild(svgnode, nested, target);
  }

  /// Draws [image] (null: grey placeholder) stretched onto the user
  /// rectangle (x, y, w, h) of the space [toCtm].
  void drawRasterImage(raster.RasterImage? image, PdfMatrix toCtm, double x,
      double y, double w, double h, _Layer target) {
    final PdfMatrix userToPixels = grid.toPixels(toCtm);
    final PdfMatrix imageToPixels = _mul(
        PdfMatrix(
            w / (image?.width ?? 1), 0, 0, h / (image?.height ?? 1), x, y),
        userToPixels);
    final PdfMatrix inv = imageToPixels.inversed();
    final Uint8List cov =
        _fillCoverage(raster.RasterPath()..addRect(x, y, w, h), toCtm);
    final _RasterPaint paint =
        image == null ? _SolidPaint(160, 160, 160) : _ImagePaint(image, inv);
    _paintCoverage(target, cov, paint, 1);
  }

  /// Converts a premultiplied layer to an image.
  raster.RasterImage _layerToImage(_Layer layer) =>
      raster.RasterImage.fromPremultiplied(grid.width, grid.height, layer);
}

/// Nearest-neighbour image sampling.
class _ImagePaint implements _RasterPaint {
  final raster.RasterImage image;
  final PdfMatrix pixelToImage;

  _ImagePaint(this.image, this.pixelToImage);

  @override
  void sample(int x, int y, Float64List out) {
    final PdfMatrix m = pixelToImage;
    final double px = x + 0.5, py = y + 0.5;
    int ix = (m.a * px + m.c * py + m.e).floor();
    int iy = (m.b * px + m.d * py + m.f).floor();
    if (ix < 0) ix = 0;
    if (iy < 0) iy = 0;
    if (ix >= image.width) ix = image.width - 1;
    if (iy >= image.height) iy = image.height - 1;
    final int i = (iy * image.width + ix) * 4;
    final double a = image.rgba[i + 3] / 255;
    out[0] = image.rgba[i] / 255 * a;
    out[1] = image.rgba[i + 1] / 255 * a;
    out[2] = image.rgba[i + 2] / 255 * a;
    out[3] = a;
  }
}

/// Decodes PNG, JPEG, GIF, WebP and BMP images to RGBA; `null` for other
/// formats or corrupt data.
raster.RasterImage? _decodeRaster(_ImageResource resource) {
  final Uint8List b = resource.data;
  try {
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E) {
      return _pngToImage(decodePng(b));
    }
    if (b.length > 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
      final GifReader reader = GifReader(b);
      final Uint8List rgba = Uint8List(reader.width * reader.height * 4);
      reader.decodeAndBlitFrameRGBA(0, rgba);
      return raster.RasterImage.fromRgba(reader.width, reader.height, rgba);
    }
    if (JpegDecoder.isJpeg(b)) {
      final JpegDecoder decoder = JpegDecoder(b);
      return raster.RasterImage.fromRgba(
          decoder.width, decoder.height, decoder.getRgba());
    }
    if (b.length > 2 && b[0] == 0x42 && b[1] == 0x4D) {
      final BmpDecoder decoder = BmpDecoder(b);
      return raster.RasterImage.fromRgba(
          decoder.width, decoder.height, Uint8List.fromList(decoder.getData()));
    }
    if (WebPDecoder.isWebP(b)) {
      final WebPDecoder decoder = WebPDecoder(b);
      return raster.RasterImage.fromRgba(
          decoder.width, decoder.height, Uint8List.fromList(decoder.getData()));
    }
  } on Object {
    return null;
  }
  return null;
}

raster.RasterImage _pngToImage(DecodedPng png) {
  final int w = png.width, h = png.height, depth = png.depth;
  final Uint8List src = png.data;
  final raster.RasterImage image = raster.RasterImage(w, h);
  final Uint8List out = image.rgba;
  final int channels = png.channels;
  final int rowBytes = (w * channels * depth + 7) ~/ 8;
  int sampleAt(int row, int index) {
    // index-th sample of the row
    if (depth == 8) return src[row * rowBytes + index];
    if (depth == 16) return src[row * rowBytes + index * 2];
    final int bitPos = index * depth;
    final int byte = src[row * rowBytes + (bitPos >> 3)];
    final int shift = 8 - depth - (bitPos & 7);
    return (byte >> shift) & ((1 << depth) - 1);
  }

  int scale(int v) => depth >= 8 ? v : (v * 255) ~/ ((1 << depth) - 1);
  final List<int>? trns = png.transparentColor;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int o = (y * w + x) * 4;
      switch (png.colorType) {
        case 3:
          final int idx = sampleAt(y, x);
          final List<int> entry =
              (png.palette != null && idx < png.palette!.length)
                  ? png.palette![idx]
                  : const <int>[0, 0, 0];
          out[o] = entry[0];
          out[o + 1] = entry[1];
          out[o + 2] = entry[2];
          out[o + 3] = entry.length > 3
              ? entry[3]
              : (trns != null && idx < trns.length ? trns[idx] : 255);
          break;
        case 0:
        case 4:
          final int raw = sampleAt(y, x * channels);
          final int g = scale(raw);
          out[o] = g;
          out[o + 1] = g;
          out[o + 2] = g;
          out[o + 3] = channels == 2
              ? scale(sampleAt(y, x * channels + 1))
              : (trns != null && trns.isNotEmpty && trns[0] == raw ? 0 : 255);
          break;
        default: // 2, 6
          for (int c = 0; c < 3; c++) {
            out[o + c] = scale(sampleAt(y, x * channels + c));
          }
          out[o + 3] =
              channels == 4 ? scale(sampleAt(y, x * channels + 3)) : 255;
      }
    }
  }
  return image;
}
