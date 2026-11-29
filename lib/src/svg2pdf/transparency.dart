part of 'svg2pdf.dart';

/// `<mask>` (Dart-only; svg2pdf.js does not support masks).
///
/// Rendered as a PDF soft mask: the mask content goes into a transparency
/// group form XObject (`/Group << /S /Transparency /CS /DeviceRGB >>`), used
/// as `/G` of an `/SMask << /Type /Mask /S /Luminosity >>` (or `/Alpha` for
/// `mask-type="alpha"`) in an ExtGState that is set right before the masked
/// element (itself captured in a transparency group) is painted.
class MaskNode extends NonRenderedNode {
  /// Creates the node.
  MaskNode(super.element, super.children);

  @override
  void apply(Context context) {}

  /// `luminance` (default) or `alpha` (`mask-type` attribute/property).
  String maskType(Context context) {
    final String? type =
        getAttribute(element, context.styleSheets, 'mask-type');
    return type == 'alpha' ? 'alpha' : 'luminance';
  }

  /// Whether `maskContentUnits="objectBoundingBox"`.
  bool get contentUnitsObjectBoundingBox =>
      (element.attributes['maskContentUnits'] ?? '').toLowerCase() ==
      'objectboundingbox';

  /// The mask region `[x, y, w, h]` in the user space of the masked element
  /// with geometric bounding box [bBox]; `null` when it is empty.
  List<double>? region(List<double>? bBox, Context context) {
    final bool userSpace =
        (element.attributes['maskUnits'] ?? '').toLowerCase() ==
            'userspaceonuse';
    String a(String name, String fallback) {
      final String? v = element.attributes[name];
      return (v == null || v.isEmpty) ? fallback : v;
    }

    double x, y, w, h;
    if (userSpace) {
      final Viewport vp = context.viewport;
      x = parseLength(a('x', '-10%'), percentBase: vp.width);
      y = parseLength(a('y', '-10%'), percentBase: vp.height);
      w = parseLength(a('width', '120%'), percentBase: vp.width);
      h = parseLength(a('height', '120%'), percentBase: vp.height);
    } else {
      if (bBox == null || bBox[2] <= 0 || bBox[3] <= 0) return null;
      double fraction(String value) {
        final double v = jsParseFloat(value);
        return value.trim().endsWith('%') ? v / 100 : v;
      }

      x = bBox[0] + fraction(a('x', '-10%')) * bBox[2];
      y = bBox[1] + fraction(a('y', '-10%')) * bBox[3];
      w = fraction(a('width', '120%')) * bBox[2];
      h = fraction(a('height', '120%')) * bBox[3];
    }
    if (!(w > 0) || !(h > 0) || x.isNaN || y.isNaN) return null;
    return <double>[x, y, w, h];
  }

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);
}

/// Records operators into a separate content stream.
class _Capture {
  final JsPdf _pdf;
  final PdfRenderTargetState _state;

  _Capture._(this._pdf, this._state);

  /// Starts recording; everything drawn on [pdf] goes to the capture until
  /// [end].
  static _Capture begin(JsPdf pdf) {
    final PdfDocumentBuilder doc = pdf.internal;
    final MediaBox box = doc.pagesContext[doc.currentPage]?.mediaBox.clone() ??
        MediaBox.fromDimensions(pdf.getPageWidth() * pdf.scaleFactor,
            pdf.getPageHeight() * pdf.scaleFactor);
    final _Capture capture = _Capture._(pdf, doc.beginRenderTarget(box));
    // A transparency group starts with ca = CA = 1 and no soft mask, so the
    // ExtGState jsPDF believes to be active must be forgotten ("q Q").
    pdf.saveGraphicsState();
    pdf.restoreGraphicsState();
    return capture;
  }

  /// Stops recording and returns the recorded content.
  String end() => _pdf.internal.endRenderTarget(_state).join('\n');
}

/// Transparency groups for masks and group opacity.
class _TransparencyGroup {
  /// Paints [node] (through [paint]) inside a transparency group when it has
  /// a `mask` or (for containers and `<use>`) an `opacity` below 1;
  /// otherwise calls [paint] directly.
  static void renderMaskedOrGrouped(
      RenderedNode node, Context context, void Function() paint) {
    if (context.withinClipPath) {
      paint();
      return;
    }
    final StyleSheets sheets = context.styleSheets;

    MaskNode? mask;
    final String? maskAttr = getAttribute(node.element, sheets, 'mask');
    if (maskAttr != null && maskAttr != 'none') {
      final String? id = iriReferenceId(maskAttr);
      final SvgNode? ref = id == null ? null : context.refsHandler.get(id);
      if (ref is MaskNode) mask = ref;
    }

    double groupOpacity = 1;
    // Inside <use> content svg2pdf.js relies on the fill/stroke alpha
    // inherited from the <use> element (its "symbol workaround"); a
    // transparency group would reset it, so the per-object opacity of
    // svg2pdf.js is kept there.
    if (node.usesGroupOpacity &&
        !context.withinUse &&
        getAttribute(node.element, sheets, 'opacity') != null) {
      groupOpacity = context.attributeState.opacity;
      // The children are composited at full opacity; the group as a whole
      // gets the opacity (svg2pdf.js multiplies it into every child).
      context.attributeState.opacity = 1;
    }

    if (mask == null && groupOpacity >= 1) {
      paint();
      return;
    }
    if (groupOpacity <= 0) return;

    final JsPdf pdf = context.pdf;
    List<double>? regionUser;
    List<double>? bBox;
    if (mask != null) {
      bBox = _Bounds.of(node, context, pdf.unitMatrix,
          visual: false, ownTransform: false);
      regionUser = mask.region(bBox, context);
      // An empty mask region masks everything out.
      if (regionUser == null) return;
    }

    if (context.withinUse) {
      // See above: apply the soft mask directly (no transparency group).
      final List<double> box =
          _Bounds.transformRect(regionUser!, context.transform);
      final String maskContent =
          _renderMaskContent(mask!, node, context, regionUser, bBox);
      final String gsName = _registerExtGState(
          context, box, maskContent, mask.maskType(context), 1);
      pdf.saveGraphicsState();
      pdf.addRawContent('/$gsName gs');
      paint();
      pdf.restoreGraphicsState();
      return;
    }

    // Bounding box of the group in the current CTM space.
    List<double>? groupBox;
    if (regionUser != null) {
      groupBox = _Bounds.transformRect(regionUser, context.transform);
    } else {
      final List<double>? visual = _Bounds.of(node, context, context.transform,
          visual: true, ownTransform: false);
      if (visual == null) {
        // Nothing measurable: fall back to per-object opacity.
        context.attributeState.opacity = groupOpacity;
        paint();
        return;
      }
      groupBox = _Bounds.pad(visual, 0.1);
    }

    final _Capture capture = _Capture.begin(pdf);
    paint();
    final String content = capture.end();

    String? maskContent;
    if (mask != null) {
      maskContent = _renderMaskContent(mask, node, context, regionUser!, bBox);
    }

    final Svg2pdfEngine engine = context.engine;
    final String groupName = engine.uniqueName('SvgTG');
    final List<double> box = groupBox;
    pdf.registerResource('XObject', groupName, () {
      return _writeGroupForm(pdf, content, box);
    });

    final String gsName = _registerExtGState(
        context, box, maskContent, mask?.maskType(context), groupOpacity);

    pdf.saveGraphicsState();
    pdf.addRawContent('/$gsName gs');
    pdf.addRawContent('/$groupName Do');
    pdf.restoreGraphicsState();
  }

  /// Registers an ExtGState with an optional soft mask ([maskContent]
  /// painted as a transparency group with bounding box [box]) and constant
  /// alpha [opacity]; returns its resource name.
  static String _registerExtGState(Context context, List<double> box,
      String? maskContent, String? maskType, double opacity) {
    final JsPdf pdf = context.pdf;
    final String gsName = context.engine.uniqueName('SvgGS');
    pdf.registerResource('ExtGState', gsName, () {
      final StringBuffer dict = StringBuffer('<< /Type /ExtGState');
      if (maskContent != null) {
        final int formId = _writeGroupForm(pdf, maskContent, box);
        dict.write(' /SMask << /Type /Mask /S /'
            '${maskType == 'alpha' ? 'Alpha' : 'Luminosity'} /G $formId 0 R >>');
      }
      if (opacity < 1) {
        dict.write(
            ' /ca ${_formatNumber(opacity)} /CA ${_formatNumber(opacity)}');
      }
      dict.write(' >>');
      final int id = pdf.internal.newObject();
      pdf.internal.out(dict.toString());
      pdf.internal.out('endobj');
      return id;
    });
    return gsName;
  }

  static String _renderMaskContent(MaskNode mask, RenderedNode node,
      Context context, List<double> region, List<double>? bBox) {
    final JsPdf pdf = context.pdf;
    final _Capture capture = _Capture.begin(pdf);
    pdf.saveGraphicsState();
    pdf.setCurrentTransformationMatrix(context.transform);
    pdf.rect(region[0], region[1], region[2], region[3]).clip().discardPath();

    // Mask content does not inherit from the masked element.
    final Context maskContext = context.fresh(
      viewport: context.viewport,
      streamTransform: context.transform,
    );
    if (mask.contentUnitsObjectBoundingBox && bBox != null) {
      maskContext.transform =
          PdfMatrix(bBox[2], 0, 0, bBox[3], bBox[0], bBox[1]);
    }
    parseAttributes(maskContext, mask);
    maskContext.attributeState.opacity = 1;
    applyContext(maskContext);
    final Context childBase = maskContext.clone();
    for (final SvgNode child in mask.children) {
      child.render(childBase);
    }
    pdf.restoreGraphicsState();
    return capture.end();
  }

  static int _writeGroupForm(JsPdf pdf, String content, List<double> box) {
    final PdfDocumentBuilder doc = pdf.internal;
    final int id = doc.newObject();
    doc.putStream(
      data: content,
      objectId: id,
      additionalKeyValues: <Map<String, String>>[
        <String, String>{'key': 'Type', 'value': '/XObject'},
        <String, String>{'key': 'Subtype', 'value': '/Form'},
        <String, String>{
          'key': 'BBox',
          'value':
              '[${_formatNumber(box[0])} ${_formatNumber(box[1])} ${_formatNumber(box[0] + box[2])} ${_formatNumber(box[1] + box[3])}]',
        },
        <String, String>{
          'key': 'Group',
          'value': '<< /Type /Group /S /Transparency /CS /DeviceRGB >>',
        },
        <String, String>{
          'key': 'Resources',
          'value': '${doc.resourceDictionaryObjId} 0 R',
        },
      ],
    );
    doc.out('endobj');
    return id;
  }
}

/// Content bounds used for transparency groups, masks and form BBoxes.
class _Bounds {
  /// Bounds `[x, y, w, h]` of [node] mapped by [matrix] (which maps the
  /// node's *parent* user space, or the node's own user space when
  /// [ownTransform] is false, to the target space). With [visual], stroke
  /// widths, markers and glyph extents are included; otherwise this is the
  /// geometric (object) bounding box. `null` when nothing is rendered.
  static List<double>? of(SvgNode node, Context context, PdfMatrix matrix,
      {required bool visual, bool ownTransform = true, int depth = 0}) {
    if (depth > 32) return null;
    final SvgXmlElement e = node.element;
    if (getAttribute(e, context.styleSheets, 'display') == 'none') return null;

    final Context ctx = context.clone();
    if (ownTransform) parseAttributes(ctx, node);
    PdfMatrix m = matrix;
    if (ownTransform && node is! Svg) {
      m = ctx.pdf.matrixMult(node.computeNodeTransform(ctx), matrix);
    }
    final AttributeState state = ctx.attributeState;

    if (node is GeometryNode) {
      SvgPath? path;
      if (node is Line) {
        final Viewport vp = ctx.viewport;
        double l(String name, double base) =>
            _lengthOr0(_attr(e, name), percentBase: base);
        path = SvgPath()
            .moveTo(l('x1', vp.width), l('y1', vp.height))
            .lineTo(l('x2', vp.width), l('y2', vp.height));
      } else {
        path = node.getPath(ctx);
      }
      if (path == null || path.segments.isEmpty) return null;
      List<double>? box = _pathBounds(path, m);
      if (box == null) return null;
      if (visual) {
        final bool stroked = state.stroke != null && state.strokeWidth > 0;
        double pad = stroked ? state.strokeWidth * 2 : 0;
        final bool hasMarkers = <String>[
          'marker-start',
          'marker-mid',
          'marker-end',
          'marker'
        ].any((String p) => getAttribute(e, ctx.styleSheets, p) != null);
        if (hasMarkers) pad += math.max(state.strokeWidth, 1) * 10;
        box = padAbsolute(box, pad * _scale(m));
      }
      return box;
    }
    if (node is TextNode) {
      final List<double> b = node.getBoundingBoxCore(ctx);
      final List<double> box = transformRect(b, m);
      return visual ? padAbsolute(box, state.fontSize * 0.5 * _scale(m)) : box;
    }
    if (node is ImageNode) {
      return transformRect(defaultBoundingBox(e, ctx), m);
    }
    if (node is Use) {
      final String? url = _href(e);
      if (url == null || !url.startsWith('#')) return null;
      final SvgNode? ref = ctx.refsHandler.get(url.substring(1));
      if (ref == null) return null;
      final double x = _lengthOr0(getAttribute(e, ctx.styleSheets, 'x'));
      final double y = _lengthOr0(getAttribute(e, ctx.styleSheets, 'y'));
      final PdfMatrix t = ctx.pdf.matrixMult(PdfMatrix(1, 0, 0, 1, x, y), m);
      final Context refCtx = ctx.fresh(withinUse: true, viewport: ctx.viewport);
      if (ref is SymbolNode) {
        return _union(ref.children, refCtx, t, visual, depth);
      }
      return of(ref, refCtx, t, visual: visual, depth: depth + 1);
    }
    if (node is Svg && !ownTransform) {
      // [matrix] already contains the viewBox transform (render context).
      return _union(node.children, ctx, m, visual, depth);
    }
    if (node is Svg) {
      final PdfMatrix viewBox = node.computeNodeTransformCore(ctx);
      final String? tAttr = e.attributes['transform'];
      final PdfMatrix outer =
          tAttr == null ? m : ctx.pdf.matrixMult(parseTransform(tAttr, ctx), m);
      final Context inner = ctx.clone(
          viewport: ctx.withinUse
              ? ctx.viewport
              : Viewport(node._getWidth(ctx), node._getHeight(ctx)));
      return _union(node.children, inner, ctx.pdf.matrixMult(viewBox, outer),
          visual, depth);
    }
    if (node is ContainerNode) {
      return _union(node.children, ctx, m, visual, depth);
    }
    return null;
  }

  static List<double>? _union(List<SvgNode> children, Context context,
      PdfMatrix m, bool visual, int depth) {
    List<double>? result;
    for (final SvgNode child in children) {
      if (child is NonRenderedNode || child is VoidNode) continue;
      final List<double>? b =
          of(child, context, m, visual: visual, depth: depth + 1);
      if (b == null) continue;
      result = result == null ? b : union(result, b);
    }
    return result;
  }

  static double _scale(PdfMatrix m) => math.sqrt((m.a * m.d - m.b * m.c).abs());

  static List<double>? _pathBounds(SvgPath path, PdfMatrix m) {
    double minX = double.infinity, minY = double.infinity;
    double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    void add(double x, double y) {
      final double tx = m.a * x + m.c * y + m.e;
      final double ty = m.b * x + m.d * y + m.f;
      minX = math.min(minX, tx);
      minY = math.min(minY, ty);
      maxX = math.max(maxX, tx);
      maxY = math.max(maxY, ty);
    }

    for (final PathSegment s in path.segments) {
      if (s is MoveTo) add(s.x, s.y);
      if (s is LineTo) add(s.x, s.y);
      if (s is CurveTo) {
        add(s.x1, s.y1);
        add(s.x2, s.y2);
        add(s.x, s.y);
      }
    }
    if (!minX.isFinite) return null;
    return <double>[minX, minY, maxX - minX, maxY - minY];
  }

  /// Axis-aligned bounds of rectangle [r] mapped by [m].
  static List<double> transformRect(List<double> r, PdfMatrix m) {
    final SvgPath p = SvgPath()
        .moveTo(r[0], r[1])
        .lineTo(r[0] + r[2], r[1])
        .lineTo(r[0] + r[2], r[1] + r[3])
        .lineTo(r[0], r[1] + r[3]);
    return _pathBounds(p, m)!;
  }

  /// Union of two `[x, y, w, h]` boxes.
  static List<double> union(List<double> a, List<double> b) {
    final double x = math.min(a[0], b[0]);
    final double y = math.min(a[1], b[1]);
    return <double>[
      x,
      y,
      math.max(a[0] + a[2], b[0] + b[2]) - x,
      math.max(a[1] + a[3], b[1] + b[3]) - y,
    ];
  }

  /// [box] enlarged by [fraction] of its size (and at least 1 unit) on
  /// every side.
  static List<double> pad(List<double> box, double fraction) {
    final double px = math.max(box[2] * fraction, 1);
    final double py = math.max(box[3] * fraction, 1);
    return <double>[box[0] - px, box[1] - py, box[2] + 2 * px, box[3] + 2 * py];
  }

  /// [box] enlarged by [amount] on every side.
  static List<double> padAbsolute(List<double> box, double amount) => <double>[
        box[0] - amount,
        box[1] - amount,
        box[2] + 2 * amount,
        box[3] + 2 * amount,
      ];
}
