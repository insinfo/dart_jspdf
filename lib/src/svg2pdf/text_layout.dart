part of 'svg2pdf.dart';

// ===========================================================================
// Per-character SVG text layout (Dart-only; svg2pdf.js only positions whole
// text chunks). Implements the parts of the SVG 2 text layout algorithm
// that matter for horizontal text: per-character `x`/`y`/`dx`/`dy` lists,
// `rotate`, anchored chunks, `letter-spacing`/`word-spacing`, `textLength`
// with `lengthAdjust` and `<textPath>`.
// ===========================================================================

/// A text piece collected from a `<text>` subtree: the white-space
/// processed content of one text node.
class _TextSpanPiece {
  /// Element that directly contains the text node.
  final SvgXmlElement node;

  /// Context (presentation attributes) of [node].
  final Context context;

  /// Processed text.
  String text;

  /// Enclosing `<textPath>`, if any.
  final _TextPathRef? textPath;

  _TextSpanPiece(this.node, this.context, this.text, this.textPath);
}

/// A `<textPath>` element of the text being laid out.
class _TextPathRef {
  /// The `<textPath>` element.
  final SvgXmlElement element;

  /// Its context.
  final Context context;

  _TextPathRef(this.element, this.context);
}

/// One addressable character of a laid out text.
class _LayoutGlyph {
  /// The character (one Unicode code point).
  final String char;

  /// Piece the character belongs to.
  final _TextSpanPiece piece;

  /// Natural advance width in user units.
  final double advance;

  /// Resolved absolute `x` (or along-path offset), `null` when not set.
  double? absX;

  /// Resolved absolute `y`, `null` when not set.
  double? absY;

  /// Resolved `dx`.
  double dx = 0;

  /// Resolved `dy`.
  double dy = 0;

  /// Resolved `rotate` in degrees.
  double rotate = 0;

  /// Glyph origin in user space (for glyphs on a path: the along-path
  /// offset and the perpendicular offset before [matrix] is computed).
  double x = 0;

  /// See [x].
  double y = 0;

  /// Glyph space → user space, for glyphs that are drawn individually
  /// (rotated, scaled or on a path); `null` for glyphs drawn in runs.
  PdfMatrix? matrix;

  /// Whether the glyph is not rendered (off the ends of its path).
  bool hidden = false;

  _LayoutGlyph(this.char, this.piece, this.advance);

  /// Attribute state of the glyph.
  AttributeState get state => piece.context.attributeState;
}

/// Per-character layout of a `<text>` element.
class _TextLayout {
  /// The characters in logical order.
  final List<_LayoutGlyph> glyphs;

  /// Extra spacing added after every character by `textLength` with
  /// `lengthAdjust="spacing"`.
  final double charSpace;

  /// Horizontal glyph scale from `lengthAdjust="spacingAndGlyphs"`.
  final double horizontalScale;

  _TextLayout._(this.glyphs, this.charSpace, this.horizontalScale);

  /// Spacing added after [g] (letter-, word- and `textLength` spacing).
  double extraSpacing(_LayoutGlyph g) {
    final AttributeState s = g.state;
    return s.letterSpacing + (g.char == ' ' ? s.wordSpacing : 0) + charSpace;
  }

  /// Advance of [g] in the inline direction including spacing.
  double fullAdvance(_LayoutGlyph g) =>
      g.advance * horizontalScale + extraSpacing(g);

  /// Lays out the text of [node] drawn with [context] (the context of the
  /// `<text>` element itself).
  static _TextLayout compute(TextNode node, Context context) {
    final SvgXmlElement element = node.element;
    final List<_TextSpanPiece> pieces = <_TextSpanPiece>[];
    final Map<SvgXmlElement, Context> contexts = <SvgXmlElement, Context>{};
    final bool initialSpace = _collectTextPieces(node, element, context, pieces,
        _TrimInfo(' ', context), contexts, null);
    // Right trim (xml:space="default" only), from the end.
    for (int r = pieces.length - 1; r >= 0; r--) {
      final _TextSpanPiece piece = pieces[r];
      if (piece.context.attributeState.xmlSpace == 'default') {
        piece.text = trimRight(piece.text);
      }
      if (RegExp(r'[^\s]').hasMatch(piece.text)) break;
    }

    // Characters and the character ranges of the elements.
    final List<_LayoutGlyph> glyphs = <_LayoutGlyph>[];
    final Map<SvgXmlElement, List<int>> ranges = <SvgXmlElement, List<int>>{};
    for (final _TextSpanPiece piece in pieces) {
      for (final int rune in piece.text.runes) {
        final String char = String.fromCharCode(rune);
        final int index = glyphs.length;
        glyphs.add(_LayoutGlyph(
            char,
            piece,
            context.textMeasure
                .measureTextWidth(char, piece.context.attributeState)));
        SvgXmlElement? e = piece.node;
        while (e != null) {
          final List<int>? range = ranges[e];
          if (range == null) {
            ranges[e] = <int>[index, index + 1];
          } else {
            range[1] = index + 1;
          }
          if (identical(e, element)) break;
          e = e.parent;
        }
      }
    }

    // Positioning attributes, outermost first (descendants override).
    void resolve(SvgXmlElement e) {
      final List<int>? range = ranges[e];
      if (range == null) return;
      final bool isTextPath = nodeIs(e, 'textpath');
      if (!isTextPath) {
        final Context ctx = contexts[e] ?? context;
        final double fs = ctx.attributeState.fontSize;
        final int start = range[0];
        final int count = range[1] - range[0];
        final List<double> xs =
            _lengthList(e.attributes['x'], fs, ctx.viewport.width);
        final List<double> ys =
            _lengthList(e.attributes['y'], fs, ctx.viewport.height);
        final List<double> dxs =
            _lengthList(e.attributes['dx'], fs, ctx.viewport.width);
        final List<double> dys =
            _lengthList(e.attributes['dy'], fs, ctx.viewport.height);
        for (int k = 0; k < count; k++) {
          final _LayoutGlyph g = glyphs[start + k];
          if (k < xs.length) g.absX = xs[k];
          if (k < ys.length) g.absY = ys[k];
          if (k < dxs.length) g.dx = dxs[k];
          if (k < dys.length) g.dy = dys[k];
        }
        final List<double> rotate = parseFloats(e.attributes['rotate']);
        if (rotate.isNotEmpty) {
          for (int k = 0; k < count; k++) {
            glyphs[start + k].rotate = rotate[math.min(k, rotate.length - 1)];
          }
        }
      }
      for (final SvgXmlElement child in e.childElements) {
        if (nodeIs(child, 'tspan,textpath')) resolve(child);
      }
    }

    resolve(element);

    // textLength / lengthAdjust (applied to the whole text like svg2pdf.js,
    // i.e. the Firefox behavior).
    double charSpace = 0;
    double horizontalScale = 1;
    final double textLength =
        _or(jsParseFloat(element.attributes['textLength'] ?? '0'), () => 0);
    if (textLength > 0 && glyphs.isNotEmpty) {
      double total = 0;
      for (final _LayoutGlyph g in glyphs) {
        total += g.advance +
            g.state.letterSpacing +
            (g.char == ' ' ? g.state.wordSpacing : 0);
      }
      if (element.attributes['lengthAdjust'] == 'spacingAndGlyphs') {
        if (total > 0) horizontalScale = textLength / total;
      } else {
        charSpace =
            (textLength - total) / (glyphs.length - (initialSpace ? 0 : 1));
        if (!charSpace.isFinite) charSpace = 0;
      }
    }

    final _TextLayout layout =
        _TextLayout._(glyphs, charSpace, horizontalScale);
    layout._position(context);
    return layout;
  }

  /// Computes the glyph positions (SVG 2 "resolve glyph positions", "apply
  /// anchoring" and "position on path").
  void _position(Context context) {
    final JsPdf pdf = context.pdf;
    double cx = 0;
    double cy = 0;
    _TextPathRef? currentPath;
    _PathGeometry? geometry;
    List<int> chunk = <int>[];
    double lastShift = 0;

    // Shifts the current chunk according to its text-anchor; on a path the
    // glyphs are then mapped onto it.
    void finishChunk() {
      if (chunk.isEmpty) return;
      double a = double.infinity;
      double b = double.negativeInfinity;
      for (final int k in chunk) {
        final _LayoutGlyph g = glyphs[k];
        final double end = g.x + fullAdvance(g);
        a = math.min(a, math.min(g.x, end));
        b = math.max(b, math.max(g.x, end));
      }
      final _LayoutGlyph first = glyphs[chunk.first];
      double shift = 0;
      switch (first.state.textAnchor) {
        case 'middle':
          shift = first.x - (a + b) / 2;
          break;
        case 'end':
          shift = first.x - b;
          break;
        default:
          shift = first.x - a;
      }
      for (final int k in chunk) {
        glyphs[k].x += shift;
      }
      lastShift = shift;
      if (currentPath != null) {
        for (final int k in chunk) {
          _placeOnPath(glyphs[k], geometry, pdf);
        }
      }
      chunk = <int>[];
    }

    for (int i = 0; i < glyphs.length; i++) {
      final _LayoutGlyph g = glyphs[i];
      final _TextPathRef? path = g.piece.textPath;
      bool newChunk = false;
      if (!identical(path, currentPath)) {
        finishChunk();
        if (currentPath != null) {
          // continue after the end of the path text
          final List<double>? end = geometry?.endPoint(cx + lastShift);
          if (end != null) {
            cx = end[0];
            cy = end[1];
          }
        }
        currentPath = path;
        geometry = path == null ? null : _PathGeometry.resolve(path);
        if (path != null) {
          cx = 0;
          cy = 0;
        }
        newChunk = true;
      }
      if (g.absX != null) {
        cx = g.absX!;
        newChunk = true;
      }
      if (g.absY != null && path == null) {
        cy = g.absY!;
        newChunk = true;
      }
      if (newChunk) finishChunk();
      cx += g.dx;
      cy += g.dy;
      g.x = cx;
      g.y = cy;
      cx += fullAdvance(g);
      chunk.add(i);
    }
    finishChunk();

    // Individually placed (rotated) glyphs off the path.
    for (final _LayoutGlyph g in glyphs) {
      if (g.piece.textPath != null) continue;
      if (g.rotate != 0) {
        g.matrix = _glyphMatrix(pdf, g.rotate, 0, 0, g.x, g.y);
      }
    }
  }

  /// `scale(horizontalScale) · rotate(degrees) · translate(tx, ty) ·
  /// rotate(pathAngle) · translate(px, py)` (applied in that order).
  PdfMatrix _glyphMatrix(
      JsPdf pdf, double degrees, double tx, double ty, double px, double py,
      [double pathAngle = 0]) {
    PdfMatrix m = PdfMatrix(horizontalScale, 0, 0, 1, 0, 0);
    if (degrees != 0) m = pdf.matrixMult(m, _rotation(degrees * math.pi / 180));
    m = pdf.matrixMult(m, PdfMatrix(1, 0, 0, 1, tx, ty));
    if (pathAngle != 0) m = pdf.matrixMult(m, _rotation(pathAngle));
    return pdf.matrixMult(m, PdfMatrix(1, 0, 0, 1, px, py));
  }

  /// Rotation by [radians]; cosine and sine are snapped to 0 / ±1 near
  /// multiples of 90° so that the PDF operators stay exact.
  static PdfMatrix _rotation(double radians) {
    double snap(double v) {
      if (v.abs() < 1e-12) return 0;
      if ((v.abs() - 1).abs() < 1e-12) return v.sign;
      return v;
    }

    final double c = snap(math.cos(radians));
    final double s = snap(math.sin(radians));
    return PdfMatrix(c, s, -s, c);
  }

  /// Maps a glyph of a `<textPath>` (with its along-path offset in `x` and
  /// its perpendicular offset in `y`) onto the path: the glyph's midpoint is
  /// put on the path and the glyph is rotated to the tangent. Glyphs whose
  /// midpoint is off the path are hidden.
  void _placeOnPath(_LayoutGlyph g, _PathGeometry? geometry, JsPdf pdf) {
    if (geometry == null) {
      g.hidden = true;
      return;
    }
    final double half = g.advance * horizontalScale / 2;
    final double mid = geometry.startOffset + g.x + half;
    final List<double>? p = geometry.sampler.pointAt(mid);
    if (p == null) {
      g.hidden = true;
      return;
    }
    g.matrix = _glyphMatrix(pdf, g.rotate, -half, g.y, p[0], p[1], p[2]);
  }

  /// Union of the glyph cells (advance × font ascent/descent) in user space,
  /// or `null` when nothing is laid out.
  List<double>? boundingBox(Context context) {
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;
    for (final _LayoutGlyph g in glyphs) {
      if (g.hidden) continue;
      final List<double> extents = _fontExtents(context.pdf, g.state);
      final double size = g.state.fontSize;
      final double top = -extents[0] * size;
      final double bottom = extents[1] * size;
      final PdfMatrix m =
          g.matrix ?? PdfMatrix(horizontalScale, 0, 0, 1, g.x, g.y);
      for (final List<double> corner in <List<double>>[
        <double>[0, top],
        <double>[g.advance, top],
        <double>[g.advance, bottom],
        <double>[0, bottom],
      ]) {
        final List<double> p = multVecMatrix(corner, m);
        minX = math.min(minX, p[0]);
        maxX = math.max(maxX, p[0]);
        minY = math.min(minY, p[1]);
        maxY = math.max(maxY, p[1]);
      }
    }
    if (!minX.isFinite) return null;
    return <double>[minX, minY, maxX - minX, maxY - minY];
  }

  /// Draws the glyphs: runs of glyphs that are spaced like the PDF text
  /// operators space them become one `Tj`, the others are drawn with their
  /// own text matrix.
  void render(TextNode node, Context context) {
    int i = 0;
    while (i < glyphs.length) {
      final _LayoutGlyph g = glyphs[i];
      if (g.hidden || g.state.visibility == 'hidden') {
        i++;
        continue;
      }
      if (g.matrix != null) {
        _draw(node, context, g, g.char, 0, 0,
            context.pdf.matrixMult(g.matrix!, context.transform), 0);
        i++;
        continue;
      }
      final StringBuffer text = StringBuffer(g.char);
      int j = i + 1;
      while (j < glyphs.length && _joins(glyphs[j - 1], glyphs[j])) {
        text.write(glyphs[j].char);
        j++;
      }
      final double spacing = g.state.letterSpacing + charSpace;
      if (horizontalScale == 1) {
        _draw(node, context, g, text.toString(), g.x, g.y, context.transform,
            spacing);
      } else {
        // Tc is scaled with the glyphs by the text matrix.
        _draw(
            node,
            context,
            g,
            text.toString(),
            0,
            0,
            context.pdf.matrixMult(
                PdfMatrix(horizontalScale, 0, 0, 1, g.x, g.y),
                context.transform),
            spacing / horizontalScale);
      }
      i = j;
    }
  }

  bool _joins(_LayoutGlyph a, _LayoutGlyph b) {
    if (!identical(a.piece, b.piece) || b.matrix != null || b.hidden) {
      return false;
    }
    // PDF word spacing (Tw) does not apply to multi-byte encodings.
    if (a.char == ' ' && a.state.wordSpacing != 0) return false;
    return (b.y - a.y).abs() < 1e-9 &&
        (b.x - (a.x + fullAdvance(a))).abs() < 1e-9;
  }

  void _draw(TextNode node, Context context, _LayoutGlyph g, String text,
      double x, double y, PdfMatrix transform, double charSpace) {
    final Context pieceContext = g.piece.context;
    final JsPdf pdf = context.pdf;
    if (!context.withinClipPath) pdf.saveGraphicsState();
    applyAttributes(pieceContext, context, g.piece.node);
    // applyAttributes only emits differences to the parent state; the
    // glyphs were measured with this state's font, so make sure it is the
    // active one (e.g. in `<use>` content, which starts from the defaults).
    final AttributeState state = pieceContext.attributeState;
    final PdfFont font = resolvePdfFont(pdf, state);
    if (!identical(pdf.getFont(), font)) {
      pdf.setFont(svg2pdfFontAliases[state.fontFamily] ?? state.fontFamily,
          fontStyle:
              combineFontStyleAndFontWeight(state.fontStyle, state.fontWeight));
    }
    if (pdf.getFontSize() != state.fontSize * pdf.scaleFactor) {
      pdf.setFontSize(state.fontSize * pdf.scaleFactor);
    }
    _putText(context, pieceContext.attributeState, text, x, y,
        baseline:
            mapAlignmentBaseline(pieceContext.attributeState.alignmentBaseline),
        transform: transform,
        renderingMode: getTextRenderingMode(pieceContext.attributeState),
        charSpace: charSpace,
        withinClipPath: context.withinClipPath,
        node: node);
    if (!context.withinClipPath) pdf.restoreGraphicsState();
  }
}

/// Collects the white-space processed text pieces of [node] (the logic of
/// svg2pdf.js `TextNode.processTSpans`, extended to `<textPath>`). Returns
/// whether the first text starts with a (collapsed) space.
bool _collectTextPieces(
    SvgNode textNode,
    SvgXmlElement node,
    Context context,
    List<_TextSpanPiece> pieces,
    _TrimInfo trimInfo,
    Map<SvgXmlElement, Context> contexts,
    _TextPathRef? textPath) {
  contexts[node] = context;
  final String xmlSpace = context.attributeState.xmlSpace;
  bool firstText = true;
  bool initialSpace = false;
  for (final SvgXmlNode childNode in node.children) {
    if (childNode is SvgXmlText) {
      if (childNode.isCData || childNode.text.isEmpty) continue;
      String trimmedText = removeNewlines(childNode.text);
      trimmedText = replaceTabsBySpace(trimmedText);
      if (xmlSpace == 'default') {
        trimmedText = consolidateSpaces(trimmedText);
        if (firstText && RegExp(r'^\s').hasMatch(trimmedText)) {
          initialSpace = true;
        }
        if (RegExp(r'[^\s]').hasMatch(trimmedText)) firstText = false;
        if (RegExp(r'\s$').hasMatch(trimInfo.prevText)) {
          trimmedText = trimLeft(trimmedText);
        }
      }
      pieces.add(_TextSpanPiece(
          node, context, transformText(node, trimmedText, context), textPath));
      trimInfo.prevText = childNode.text;
      trimInfo.prevContext = context;
    } else if (childNode is SvgXmlElement &&
        nodeIs(childNode, 'tspan,textpath')) {
      final bool isTextPath = nodeIs(childNode, 'textpath');
      // nested text paths are not rendered
      if (isTextPath && textPath != null) continue;
      if (childNode.textContent.isEmpty) continue;
      final Context childContext = context.clone();
      parseAttributes(childContext, textNode, childNode);
      _collectTextPieces(
          textNode,
          childNode,
          childContext,
          pieces,
          trimInfo,
          contexts,
          isTextPath ? _TextPathRef(childNode, childContext) : textPath);
    }
  }
  return initialSpace;
}

/// A whitespace/comma separated list of lengths (`em` relative to
/// [fontSize], percentages relative to [percentBase]).
List<double> _lengthList(String? value, double fontSize, double percentBase) {
  if (value == null) return const <double>[];
  final String trimmed = value.trim();
  if (trimmed.isEmpty) return const <double>[];
  final List<double> result = <double>[];
  for (final String token in trimmed.split(RegExp(r'[\s,]+'))) {
    final double v =
        parseLength(token, fontSize: fontSize, percentBase: percentBase);
    result.add(v.isFinite ? v : 0);
  }
  return result;
}

/// Number of entries of a coordinate list attribute.
int _listCount(String? value) {
  if (value == null) return 0;
  final String trimmed = value.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'[\s,]+')).length;
}

/// Font ascent and descent (positive, in em) used for text bounding boxes.
/// Embedded fonts use their own metrics; the standard fonts use the metrics
/// of the fonts browsers substitute for them (Arial, Times New Roman,
/// Courier New).
List<double> _fontExtents(JsPdf pdf, AttributeState state) {
  final PdfFont font = resolvePdfFont(pdf, state);
  final Object? ttf = font.metadata['ttf'];
  if (ttf is TTFFont && ttf.ascender != 0) {
    return <double>[ttf.ascender / 1000, ttf.decender.abs() / 1000];
  }
  final String name = font.postScriptName.toLowerCase();
  if (name.startsWith('times')) return const <double>[0.891, 0.216];
  if (name.startsWith('courier')) return const <double>[0.833, 0.300];
  return const <double>[0.905, 0.212];
}

/// The resolved geometry of a `<textPath>`.
class _PathGeometry {
  /// Arc-length sampler of the path (in the text's user space).
  final _PathSampler sampler;

  /// Resolved `startOffset` in user units.
  final double startOffset;

  _PathGeometry(this.sampler, this.startOffset);

  /// The user space point at along-path offset [along] (clamped to the
  /// path), used as current text position after the `<textPath>`.
  List<double>? endPoint(double along) {
    final double s = math.max(0, math.min(sampler.length, startOffset + along));
    final List<double>? p = sampler.pointAt(s);
    return p == null ? null : <double>[p[0], p[1]];
  }

  /// Resolves the path of [ref]: the `path` attribute (SVG 2) or the
  /// element referenced by `href` / `xlink:href` with its `transform`.
  static _PathGeometry? resolve(_TextPathRef ref) {
    final SvgXmlElement el = ref.element;
    final Context context = ref.context;
    SvgPath? path;
    double pathLength = double.nan;
    final String? pathAttr = el.attributes['path'];
    if (pathAttr != null && pathAttr.trim().isNotEmpty) {
      path = SvgPath.fromPathData(pathAttr);
    } else {
      final String? href = _href(el);
      if (href == null || !href.startsWith('#')) return null;
      final SvgNode? target = context.refsHandler.get(href.substring(1));
      if (target is! GeometryNode) return null;
      final SvgPath? targetPath = target._getCachedPath(context);
      if (targetPath == null) return null;
      path = targetPath.copy();
      final String? transform =
          getAttribute(target.element, context.styleSheets, 'transform');
      if (transform != null) {
        path.transform(parseTransform(transform, context));
      }
      pathLength = jsParseFloat(target.element.attributes['pathLength']);
    }
    final bool reverse =
        getAttribute(el, context.styleSheets, 'side')?.trim() == 'right';
    final _PathSampler sampler = _PathSampler(path, reverse: reverse);
    if (sampler.length <= 0) return null;

    double startOffset = 0;
    final String? offsetAttr = el.attributes['startOffset']?.trim();
    if (offsetAttr != null && offsetAttr.isNotEmpty) {
      if (offsetAttr.endsWith('%')) {
        startOffset = jsParseFloat(offsetAttr) / 100 * sampler.length;
      } else {
        startOffset =
            parseLength(offsetAttr, fontSize: context.attributeState.fontSize);
        if (pathLength > 0) startOffset *= sampler.length / pathLength;
      }
      if (!startOffset.isFinite) startOffset = 0;
    }
    return _PathGeometry(sampler, startOffset);
  }
}

/// Arc-length parametrization of a path flattened to line segments.
class _PathSampler {
  final List<double> _x0 = <double>[];
  final List<double> _y0 = <double>[];
  final List<double> _x1 = <double>[];
  final List<double> _y1 = <double>[];
  final List<double> _start = <double>[];
  final List<double> _length = <double>[];

  /// Total length.
  double length = 0;

  /// Flattens [path]; with [reverse] the path direction is reversed
  /// (`side="right"`).
  _PathSampler(SvgPath path, {bool reverse = false}) {
    final List<List<double>> segments = <List<double>>[];
    void line(double x0, double y0, double x1, double y1) {
      if ((x1 - x0).abs() < 1e-12 && (y1 - y0).abs() < 1e-12) return;
      segments.add(<double>[x0, y0, x1, y1]);
    }

    double cx = 0, cy = 0, sx = 0, sy = 0;
    for (final PathSegment seg in path.segments) {
      if (seg is MoveTo) {
        cx = sx = seg.x;
        cy = sy = seg.y;
      } else if (seg is LineTo) {
        line(cx, cy, seg.x, seg.y);
        cx = seg.x;
        cy = seg.y;
      } else if (seg is CurveTo) {
        final double polygon = _dist(cx, cy, seg.x1, seg.y1) +
            _dist(seg.x1, seg.y1, seg.x2, seg.y2) +
            _dist(seg.x2, seg.y2, seg.x, seg.y);
        final int n = math.max(16, math.min(1024, (polygon / 0.5).ceil()));
        double px = cx, py = cy;
        for (int k = 1; k <= n; k++) {
          final double t = k / n;
          final double mt = 1 - t;
          final double a = mt * mt * mt;
          final double b = 3 * mt * mt * t;
          final double c = 3 * mt * t * t;
          final double d = t * t * t;
          final double qx = a * cx + b * seg.x1 + c * seg.x2 + d * seg.x;
          final double qy = a * cy + b * seg.y1 + c * seg.y2 + d * seg.y;
          line(px, py, qx, qy);
          px = qx;
          py = qy;
        }
        cx = seg.x;
        cy = seg.y;
      } else if (seg is Close) {
        line(cx, cy, sx, sy);
        cx = sx;
        cy = sy;
      }
    }
    final Iterable<List<double>> ordered = reverse
        ? segments.reversed
            .map((List<double> s) => <double>[s[2], s[3], s[0], s[1]])
        : segments;
    for (final List<double> s in ordered) {
      final double len = _dist(s[0], s[1], s[2], s[3]);
      _x0.add(s[0]);
      _y0.add(s[1]);
      _x1.add(s[2]);
      _y1.add(s[3]);
      _start.add(length);
      _length.add(len);
      length += len;
    }
  }

  static double _dist(double x0, double y0, double x1, double y1) {
    final double dx = x1 - x0;
    final double dy = y1 - y0;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// `[x, y, tangentAngle]` at arc length [s], or `null` when [s] is off
  /// the path.
  List<double>? pointAt(double s) {
    if (_start.isEmpty || s < 0 || s > length) return null;
    int lo = 0;
    int hi = _start.length - 1;
    while (lo < hi) {
      final int mid = (lo + hi + 1) ~/ 2;
      if (_start[mid] <= s) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    final double len = _length[lo];
    final double t = len == 0 ? 0 : math.min(1, (s - _start[lo]) / len);
    final double dx = _x1[lo] - _x0[lo];
    final double dy = _y1[lo] - _y0[lo];
    return <double>[_x0[lo] + dx * t, _y0[lo] + dy * t, math.atan2(dy, dx)];
  }
}
