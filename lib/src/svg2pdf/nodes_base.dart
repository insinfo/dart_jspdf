part of 'svg2pdf.dart';

/// Builds the node tree for [node] and registers ids in [idMap] (port of
/// svg2pdf.js `parse`). Children are parsed first, so — as in svg2pdf.js —
/// for duplicate ids the first element in post-order wins.
SvgNode parse(SvgXmlElement node, [Map<String, SvgNode>? idMap]) {
  final List<SvgNode> children = <SvgNode>[
    for (final SvgXmlElement child in _elementChildren(node))
      parse(child, idMap),
  ];

  final SvgNode svgnode;
  switch (node.localName.toLowerCase()) {
    case 'a':
    case 'g':
      svgnode = Group(node, children);
      break;
    case 'switch':
      svgnode = SwitchNode(node, children);
      break;
    case 'circle':
      svgnode = Circle(node, children);
      break;
    case 'clippath':
      svgnode = ClipPath(node, children);
      break;
    case 'ellipse':
      svgnode = Ellipse(node, children);
      break;
    case 'lineargradient':
      svgnode = LinearGradient(node, children);
      break;
    case 'image':
      svgnode = ImageNode(node, children);
      break;
    case 'line':
      svgnode = Line(node, children);
      break;
    case 'marker':
      svgnode = MarkerNode(node, children);
      break;
    case 'mask':
      svgnode = MaskNode(node, children);
      break;
    case 'filter':
      svgnode = FilterNode(node, children);
      break;
    case 'path':
      svgnode = PathNode(node, children);
      break;
    case 'pattern':
      svgnode = Pattern(node, children);
      break;
    case 'polygon':
      svgnode = Polygon(node, children);
      break;
    case 'polyline':
      svgnode = Polyline(node, children);
      break;
    case 'radialgradient':
      svgnode = RadialGradient(node, children);
      break;
    case 'rect':
      svgnode = Rect(node, children);
      break;
    case 'svg':
      svgnode = Svg(node, children);
      break;
    case 'symbol':
      svgnode = SymbolNode(node, children);
      break;
    case 'text':
      svgnode = TextNode(node, children);
      break;
    case 'use':
      svgnode = Use(node, children);
      break;
    default:
      svgnode = VoidNode(node, children);
      break;
  }

  final String? id = node.attributes['id'];
  if (idMap != null && id != null) {
    idMap.putIfAbsent(id, () => svgnode);
  }
  for (final SvgNode c in svgnode.children) {
    c.parent = svgnode;
  }
  return svgnode;
}

/// Base class of all nodes (svg2pdf.js `SvgNode`).
abstract class SvgNode {
  /// The XML element.
  final SvgXmlElement element;

  /// Child nodes (elements only).
  final List<SvgNode> children;

  /// Parent node.
  SvgNode? parent;

  /// Memo of [svgNodeIsVisible] / [svgNodeAndChildrenVisible] for this node:
  /// visibility only depends on the node, the parent's visibility and the
  /// style sheets, which do not change while a document is rendered. Bits
  /// (per function, for parentVisible false/true): computed, result.
  int visibilityMemo = 0;

  /// Style sheets [visibilityMemo] was computed with.
  Object? visibilityMemoSheets;

  /// Creates a node.
  SvgNode(this.element, this.children);

  /// Renders the node.
  void render(Context parentContext);

  /// Whether the node is visible given its parent's visibility.
  bool isVisible(bool parentVisible, Context context);

  /// Bounding box `[x, y, width, height]` in the node's user space
  /// (svg2pdf.js semantics: `display:none` yields zeros).
  List<double> getBoundingBox(Context context) {
    if (getAttribute(element, context.styleSheets, 'display') == 'none') {
      return <double>[0, 0, 0, 0];
    }
    return getBoundingBoxCore(context);
  }

  /// See [getBoundingBox].
  List<double> getBoundingBoxCore(Context context);

  /// Node transform combined with the `transform` attribute.
  PdfMatrix computeNodeTransform(Context context) {
    final PdfMatrix nodeTransform = computeNodeTransformCore(context);
    final String? transformString =
        getAttribute(element, context.styleSheets, 'transform');
    if (transformString == null) return nodeTransform;
    return context.pdf
        .matrixMult(nodeTransform, parseTransform(transformString, context));
  }

  /// Transform established by the node itself (viewBox, x/y, ...).
  PdfMatrix computeNodeTransformCore(Context context);
}

/// Nodes that are only rendered when referenced (svg2pdf.js
/// `NonRenderedNode`).
abstract class NonRenderedNode extends SvgNode {
  /// Creates the node.
  NonRenderedNode(super.element, super.children);

  @override
  void render(Context parentContext) {}

  @override
  List<double> getBoundingBoxCore(Context context) => <double>[];

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  /// Renders/registers the referenced content.
  void apply(Context context);
}

/// Nodes that render themselves (svg2pdf.js `RenderedNode`): handles
/// visibility, transforms, attributes and `clip-path`, plus (Dart-only)
/// `mask`, group `opacity` and `filter`.
abstract class RenderedNode extends SvgNode {
  /// Creates the node.
  RenderedNode(super.element, super.children);

  /// Whether `opacity` on this node is applied to the composited group
  /// (transparency group) rather than to each painted object.
  bool get usesGroupOpacity => false;

  @override
  void render(Context parentContext) {
    if (!isVisible(
        parentContext.attributeState.visibility != 'hidden', parentContext)) {
      return;
    }

    final Context context = parentContext.clone();
    context.transform = context.pdf
        .matrixMult(computeNodeTransform(context), parentContext.transform);

    parseAttributes(context, this);

    final String? clipPathAttribute =
        getAttribute(element, context.styleSheets, 'clip-path');
    bool hasClipPath = clipPathAttribute != null && clipPathAttribute != 'none';

    if (hasClipPath) {
      final ClipPath? clipNode =
          getClipPathNode(clipPathAttribute, this, context);
      if (clipNode != null) {
        if (clipNode.isVisible(true, context)) {
          context.pdf.saveGraphicsState();
          applyClipPath(this, clipNode, context);
        } else {
          return;
        }
      } else {
        hasClipPath = false;
      }
    }

    _TransparencyGroup.renderMaskedOrGrouped(this, context, () {
      _FilterSupport.renderFiltered(this, context, () {
        if (!context.withinClipPath) context.pdf.saveGraphicsState();
        applyAttributes(context, parentContext, element);
        renderCore(context);
        if (!context.withinClipPath) context.pdf.restoreGraphicsState();
      });
    });

    if (hasClipPath) context.pdf.restoreGraphicsState();
  }

  /// Draws the node content.
  void renderCore(Context context);
}

/// Shapes, text, images and `<use>` (svg2pdf.js `GraphicsNode`).
abstract class GraphicsNode extends RenderedNode {
  /// Creates the node.
  GraphicsNode(super.element, super.children);
}

/// Containers (svg2pdf.js `ContainerNode`).
abstract class ContainerNode extends RenderedNode {
  /// Creates the node.
  ContainerNode(super.element, super.children);

  @override
  bool get usesGroupOpacity => true;

  @override
  void renderCore(Context context) {
    for (final SvgNode child in children) {
      child.render(context);
    }
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      getBoundingBoxByChildren(context, this);
}

/// Elements without rendering (`defs`, `title`, `style`, unknown tags...).
class VoidNode extends SvgNode {
  /// Creates the node.
  VoidNode(super.element, super.children);

  @override
  void render(Context parentContext) {}

  @override
  List<double> getBoundingBoxCore(Context context) => <double>[0, 0, 0, 0];

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);
}

// ===========================================================================
// Clip paths (svg2pdf.js utils/applyclippath.ts)
// ===========================================================================

/// The `<clipPath>` referenced by [clipPathAttr], or `null`.
ClipPath? getClipPathNode(
    String clipPathAttr, SvgNode targetNode, Context context) {
  final String? clipPathId = iriReferenceId(clipPathAttr);
  if (clipPathId == null) return null;
  final SvgNode? clipNode = context.refsHandler.get(clipPathId);
  return clipNode is ClipPath ? clipNode : null;
}

/// Applies [clipPathNode] to the current graphics state.
void applyClipPath(SvgNode targetNode, ClipPath clipPathNode, Context context) {
  final Context clipContext = context.clone();
  final String? units = _attr(clipPathNode.element, 'clipPathUnits');
  if (units != null && units.toLowerCase() == 'objectboundingbox') {
    final List<double> bBox = targetNode.getBoundingBox(context);
    clipContext.transform = context.pdf.matrixMult(
        PdfMatrix(bBox[2], 0, 0, bBox[3], bBox[0], bBox[1]), context.transform);
  }
  clipPathNode.apply(clipContext);
}

// ===========================================================================
// Attributes (svg2pdf.js applyparseattributes.ts)
// ===========================================================================

final RegExp _alignmentBaselineRegex = RegExp(
    r'(baseline|text-bottom|alphabetic|ideographic|middle|central|mathematical|text-top|bottom|center|top|hanging)');

/// Reads the presentation attributes of [svgNode] (or [node]) into the
/// attribute state of [context].
void parseAttributes(Context context, SvgNode svgNode, [SvgXmlElement? node]) {
  final SvgXmlElement domNode = node ?? svgNode.element;
  final StyleSheets sheets = context.styleSheets;
  final AttributeState state = context.attributeState;

  // update color first so currentColor becomes available for this node
  final String? color = getAttribute(domNode, sheets, 'color');
  if (color != null) {
    final RgbColor fillColor = parseColor(color, state.color);
    state.color = fillColor.ok ? fillColor : RgbColor.parse('rgb(0,0,0)');
  }

  final String? visibility = getAttribute(domNode, sheets, 'visibility');
  if (visibility != null) state.visibility = visibility;

  // fill mode
  final String? fill = getAttribute(domNode, sheets, 'fill');
  if (fill != null) state.fill = parseFill(fill, context);

  // opacity is realized via a pdf graphics state
  final String? fillOpacity = getAttribute(domNode, sheets, 'fill-opacity');
  if (fillOpacity != null) state.fillOpacity = _opacityValue(fillOpacity);
  final String? strokeOpacity = getAttribute(domNode, sheets, 'stroke-opacity');
  if (strokeOpacity != null) state.strokeOpacity = _opacityValue(strokeOpacity);
  final String? opacity = getAttribute(domNode, sheets, 'opacity');
  if (opacity != null) state.opacity = _opacityValue(opacity);

  // stroke mode
  final String? strokeWidth = getAttribute(domNode, sheets, 'stroke-width');
  if (strokeWidth != null) {
    final double width = parseLength(strokeWidth,
            percentBase: _diagonal(context.viewport), fontSize: state.fontSize)
        .abs();
    if (!width.isNaN) state.strokeWidth = width;
  }

  final String? stroke = getAttribute(domNode, sheets, 'stroke');
  if (stroke != null) {
    if (stroke == 'none') {
      state.stroke = null;
    } else {
      final Fill? paintServer = _parseStrokePaintServer(stroke, context);
      if (paintServer != null) {
        state.stroke = paintServer;
      } else {
        final RgbColor strokeRGB = parseColor(stroke, state.color);
        if (strokeRGB.ok) state.stroke = ColorFill(strokeRGB);
      }
    }
  }

  final String? lineCap = getAttribute(domNode, sheets, 'stroke-linecap');
  if (lineCap != null) state.strokeLinecap = lineCap;
  final String? lineJoin = getAttribute(domNode, sheets, 'stroke-linejoin');
  if (lineJoin != null) state.strokeLinejoin = lineJoin;
  final String? dashArray = getAttribute(domNode, sheets, 'stroke-dasharray');
  if (dashArray != null) {
    final double dashOffset =
        jsParseFloat(getAttribute(domNode, sheets, 'stroke-dashoffset') ?? '0');
    // PDF repeats odd dash arrays exactly like SVG, so no doubling needed.
    state.strokeDasharray = parseFloats(dashArray);
    // svg2pdf.js uses parseInt here
    state.strokeDashoffset =
        dashOffset.isNaN ? 0 : dashOffset.truncateToDouble();
  }
  final String? miterLimit = getAttribute(domNode, sheets, 'stroke-miterlimit');
  if (miterLimit != null) state.strokeMiterlimit = jsParseFloat(miterLimit);

  final String? xmlSpace = domNode.attributes['xml:space'];
  if (xmlSpace != null && xmlSpace.isNotEmpty) state.xmlSpace = xmlSpace;

  final String? fontWeight = getAttribute(domNode, sheets, 'font-weight');
  if (fontWeight != null) state.fontWeight = fontWeight;

  final String? fontStyle = getAttribute(domNode, sheets, 'font-style');
  if (fontStyle != null) state.fontStyle = fontStyle;

  final String? fontFamily = getAttribute(domNode, sheets, 'font-family');
  if (fontFamily != null) {
    final List<String> fontFamilies = parseFontFamily(fontFamily);
    state.fontFamily =
        findFirstAvailableFontFamily(state, fontFamilies, context);
  }

  final String? fontSize = getAttribute(domNode, sheets, 'font-size');
  if (fontSize != null) {
    final double pdfFontSize = context.pdf.getFontSize();
    state.fontSize = toPixels(fontSize, pdfFontSize);
  }

  // Dart-only: letter-spacing / word-spacing (em relative to the element's
  // font size, so parsed after font-size).
  final String? letterSpacing = getAttribute(domNode, sheets, 'letter-spacing');
  if (letterSpacing != null) {
    state.letterSpacing = _spacingValue(letterSpacing, state.fontSize);
  }
  final String? wordSpacing = getAttribute(domNode, sheets, 'word-spacing');
  if (wordSpacing != null) {
    state.wordSpacing = _spacingValue(wordSpacing, state.fontSize);
  }

  final String? alignmentBaseline =
      getAttribute(domNode, sheets, 'vertical-align') ??
          getAttribute(domNode, sheets, 'alignment-baseline') ??
          getAttribute(domNode, sheets, 'dominant-baseline');
  if (alignmentBaseline != null) {
    final RegExpMatch? match =
        _alignmentBaselineRegex.firstMatch(alignmentBaseline);
    if (match != null) state.alignmentBaseline = match.group(0)!;
  }

  final String? textAnchor = getAttribute(domNode, sheets, 'text-anchor');
  if (textAnchor != null) state.textAnchor = textAnchor;
}

/// `letter-spacing` / `word-spacing` value in user units (`normal` and
/// invalid values are `0`).
double _spacingValue(String value, double fontSize) {
  final String trimmed = value.trim().toLowerCase();
  if (trimmed == 'normal') return 0;
  final double v = parseLength(trimmed, fontSize: fontSize);
  return v.isFinite ? v : 0;
}

/// `parseFloat` for opacities, accepting percentages and clamping to 0–1.
double _opacityValue(String value) {
  final String trimmed = value.trim();
  double v = jsParseFloat(trimmed);
  if (trimmed.endsWith('%')) v /= 100;
  if (v.isNaN) return 1;
  return v < 0 ? 0 : (v > 1 ? 1 : v);
}

double _fillAlpha(AttributeState state) {
  double fillOpacity = 1.0;
  fillOpacity *= state.fillOpacity;
  fillOpacity *= state.opacity;
  final Fill? fill = state.fill;
  if (fill is ColorFill && fill.color.a != null) fillOpacity *= fill.color.a!;
  return fillOpacity;
}

double _strokeAlpha(AttributeState state) {
  double strokeOpacity = 1.0;
  strokeOpacity *= state.strokeOpacity;
  strokeOpacity *= state.opacity;
  final Fill? stroke = state.stroke;
  if (stroke is ColorFill && stroke.color.a != null) {
    strokeOpacity *= stroke.color.a!;
  }
  return strokeOpacity;
}

/// Emits the PDF operators for the attributes that differ between
/// [childContext] and [parentContext] (svg2pdf.js `applyAttributes`).
void applyAttributes(
    Context childContext, Context parentContext, SvgXmlElement node) {
  final AttributeState child = childContext.attributeState;
  final AttributeState parent = parentContext.attributeState;
  final JsPdf pdf = childContext.pdf;

  double fillOpacity = _fillAlpha(child);
  double strokeOpacity = _strokeAlpha(child);

  bool hasFillOpacity = fillOpacity < 1.0;
  bool hasStrokeOpacity = strokeOpacity < 1.0;

  // This is a workaround for symbols that are used multiple times with
  // different fill/stroke attributes. All paths within symbols are both
  // filled and stroked and we set the fill/stroke to transparent if the use
  // element has fill/stroke="none".
  if (nodeIs(node, 'use')) {
    hasFillOpacity = true;
    hasStrokeOpacity = true;
    fillOpacity *= child.fill != null ? 1 : 0;
    strokeOpacity *= child.stroke != null ? 1 : 0;
  } else if (childContext.withinUse) {
    if (!identical(child.fill, parent.fill)) {
      hasFillOpacity = true;
      fillOpacity *= child.fill != null ? 1 : 0;
    } else if (hasFillOpacity && child.fill == null) {
      fillOpacity = 0;
    }
    if (!identical(child.stroke, parent.stroke)) {
      hasStrokeOpacity = true;
      strokeOpacity *= child.stroke != null ? 1 : 0;
    } else if (hasStrokeOpacity && child.stroke == null) {
      strokeOpacity = 0;
    }
  }

  if (hasFillOpacity || hasStrokeOpacity) {
    pdf.setGState(GState(
      opacity: hasFillOpacity ? fillOpacity : null,
      strokeOpacity: hasStrokeOpacity ? strokeOpacity : null,
    ));
  }

  final Fill? fill = child.fill;
  if (fill is ColorFill &&
      !identical(fill, parent.fill) &&
      fill.color.ok &&
      !nodeIs(node, 'text')) {
    // text fill color will be applied through setTextColor()
    pdf.setFillColor(fill.color.r, fill.color.g, fill.color.b);
  }

  if (child.strokeWidth != parent.strokeWidth) {
    pdf.setLineWidth(child.strokeWidth);
  }

  final Fill? stroke = child.stroke;
  if (!identical(stroke, parent.stroke) && stroke is ColorFill) {
    pdf.setDrawColor(stroke.color.r, stroke.color.g, stroke.color.b);
  }

  if (child.strokeLinecap != parent.strokeLinecap) {
    _setLineCap(pdf, child.strokeLinecap);
  }
  if (child.strokeLinejoin != parent.strokeLinejoin) {
    _setLineJoin(pdf, child.strokeLinejoin);
  }

  if ((!identical(child.strokeDasharray, parent.strokeDasharray) ||
          child.strokeDashoffset != parent.strokeDashoffset) &&
      child.strokeDasharray != null) {
    pdf.setLineDashPattern(child.strokeDasharray, child.strokeDashoffset);
  }

  if (child.strokeMiterlimit != parent.strokeMiterlimit) {
    _setMiterLimit(pdf, child.strokeMiterlimit);
  }

  String? font;
  if (child.fontFamily != parent.fontFamily) {
    font = svg2pdfFontAliases[child.fontFamily] ?? child.fontFamily;
  }

  if (fill is ColorFill && !identical(fill, parent.fill) && fill.color.ok) {
    pdf.setTextColor(fill.color.r, fill.color.g, fill.color.b);
  }

  String? fontStyle;
  if (child.fontWeight != parent.fontWeight ||
      child.fontStyle != parent.fontStyle) {
    fontStyle =
        combineFontStyleAndFontWeight(child.fontStyle, child.fontWeight);
  }

  if (font != null || fontStyle != null) {
    font ??= svg2pdfFontAliases[child.fontFamily] ?? child.fontFamily;
    pdf.setFont(font, fontStyle: fontStyle);
  }

  if (child.fontSize != parent.fontSize) {
    // correct for a jsPDF-instance measurement unit that differs from `pt`
    pdf.setFontSize(child.fontSize * pdf.scaleFactor);
  }
}

/// Emits the complete attribute state (svg2pdf.js `applyContext`, used for
/// markers and masks whose content does not inherit from the referencing
/// element).
void applyContext(Context context) {
  final AttributeState attributeState = context.attributeState;
  final JsPdf pdf = context.pdf;

  pdf.setGState(GState(
      opacity: _fillAlpha(attributeState),
      strokeOpacity: _strokeAlpha(attributeState)));

  final Fill? fill = attributeState.fill;
  if (fill is ColorFill && fill.color.ok) {
    pdf.setFillColor(fill.color.r, fill.color.g, fill.color.b);
  } else {
    pdf.setFillColor(0, 0, 0);
  }

  pdf.setLineWidth(attributeState.strokeWidth);

  final Fill? stroke = attributeState.stroke;
  if (stroke is ColorFill) {
    pdf.setDrawColor(stroke.color.r, stroke.color.g, stroke.color.b);
  } else {
    pdf.setDrawColor(0, 0, 0);
  }

  _setLineCap(pdf, attributeState.strokeLinecap);
  _setLineJoin(pdf, attributeState.strokeLinejoin);

  if (attributeState.strokeDasharray != null) {
    pdf.setLineDashPattern(
        attributeState.strokeDasharray, attributeState.strokeDashoffset);
  } else {
    pdf.setLineDashPattern(<num>[], 0);
  }

  _setMiterLimit(pdf, attributeState.strokeMiterlimit);

  final String font = svg2pdfFontAliases[attributeState.fontFamily] ??
      attributeState.fontFamily;

  if (fill is ColorFill && fill.color.ok) {
    pdf.setTextColor(fill.color.r, fill.color.g, fill.color.b);
  } else {
    pdf.setTextColor(0, 0, 0);
  }

  String fontStyle = '';
  if (attributeState.fontWeight == 'bold') fontStyle = 'bold';
  if (attributeState.fontStyle == 'italic') fontStyle += 'italic';
  if (fontStyle.isEmpty) fontStyle = 'normal';

  pdf.setFont(font, fontStyle: fontStyle);

  // correct for a jsPDF-instance measurement unit that differs from `pt`
  pdf.setFontSize(attributeState.fontSize * pdf.scaleFactor);
}

/// jsPDF throws for unknown cap/join names; SVG ignores invalid values.
void _setLineCap(JsPdf pdf, String value) {
  if (JsPdf.capJoinStyles.containsKey(value)) pdf.setLineCap(value);
}

void _setLineJoin(JsPdf pdf, String value) {
  if (JsPdf.capJoinStyles.containsKey(value)) pdf.setLineJoin(value);
}

void _setMiterLimit(JsPdf pdf, double value) {
  if (!value.isNaN) pdf.setLineMiterLimit(value);
}
