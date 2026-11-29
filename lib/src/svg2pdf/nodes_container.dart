part of 'svg2pdf.dart';

/// `<g>` and `<a>`.
class Group extends ContainerNode {
  /// Creates the node.
  Group(super.element, super.children);

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;
}

/// `<switch>`: renders the first direct child whose conditional attributes
/// evaluate to true (Dart-only; svg2pdf.js ignores `<switch>`).
///
/// `<foreignObject>` children and children with `requiredExtensions` are
/// skipped (they cannot be rendered to PDF), so the usual fallback content
/// of diagram exports is drawn.
class SwitchNode extends ContainerNode {
  /// Creates the node.
  SwitchNode(super.element, super.children);

  SvgNode? _selected(Context context) {
    for (final SvgNode child in children) {
      final SvgXmlElement e = child.element;
      if (nodeIs(e, 'foreignobject')) continue;
      final String? extensions = e.attributes['requiredExtensions'];
      if (extensions != null && extensions.trim().isNotEmpty) continue;
      if (child is VoidNode && !nodeIs(e, 'text')) continue;
      return child;
    }
    return null;
  }

  @override
  void renderCore(Context context) {
    _selected(context)?.render(context);
  }

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;
}

/// `<svg>` (outermost and nested).
class Svg extends ContainerNode {
  /// Creates the node.
  Svg(super.element, super.children);

  double? _width;
  double? _height;
  double? _x;
  double? _y;
  List<double>? _viewBox;
  bool _viewBoxParsed = false;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  @override
  void render(Context parentContext) {
    final Context context = parentContext;
    if (!isVisible(context.attributeState.visibility != 'hidden', context)) {
      return;
    }

    final double x = _getX(context);
    final double y = _getY(context);
    final double width = _getWidth(context);
    final double height = _getHeight(context);

    context.pdf.saveGraphicsState();

    PdfMatrix transform = context.transform;
    final String? transformAttr = element.attributes['transform'];
    if (transformAttr != null) {
      // SVG 2 allows transforms on SVG elements
      // "The transform should be applied as if the ‘svg’ had a parent
      // element with that transform set."
      transform = context.pdf
          .matrixMult(parseTransform(transformAttr, context), transform);
    }

    context.pdf.setCurrentTransformationMatrix(transform);

    if (!context.withinUse &&
        getAttribute(element, context.styleSheets, 'overflow') != 'visible') {
      // establish a new viewport
      context.pdf.rect(x, y, width, height).clip().discardPath();
    }

    super.render(context.clone(
      transform: context.pdf.unitMatrix,
      // Percentages inside resolve against the viewBox (svg2pdf.js uses
      // the viewport size, which only matters for percentages).
      viewport: context.withinUse
          ? context.viewport
          : (_getViewBox() != null
              ? Viewport(_getViewBox()![2], _getViewBox()![3])
              : Viewport(width, height)),
      streamTransform:
          context.pdf.matrixMult(transform, context.streamTransform),
    ));

    context.pdf.restoreGraphicsState();
  }

  @override
  PdfMatrix computeNodeTransform(Context context) =>
      computeNodeTransformCore(context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) {
    if (context.withinUse) return context.pdf.unitMatrix;
    final double x = _getX(context);
    final double y = _getY(context);
    final List<double>? viewBox = _getViewBox();
    if (viewBox != null) {
      final double width = _getWidth(context);
      final double height = _getHeight(context);
      return computeViewBoxTransform(
          element, viewBox, x, y, width, height, context);
    }
    return PdfMatrix(1, 0, 0, 1, x, y);
  }

  double _attrLength(Context context, String name, double percentBase) {
    final String? value = getAttribute(element, context.styleSheets, name);
    return parseLength(value, percentBase: percentBase);
  }

  bool _hasAttr(Context context, String name) {
    final String? value = getAttribute(element, context.styleSheets, name);
    return value != null && value.isNotEmpty && value != 'auto';
  }

  double _getWidth(Context context) {
    if (_width != null) return _width!;
    double width;
    final Svg2pdfParameters parameters = context.svg2pdfParameters;
    if (_isOutermostSvg(context)) {
      // special treatment for the outermost SVG element
      if (parameters.width != null) {
        // if there is a user defined width, use it
        width = parameters.width!;
      } else if (_hasAttr(context, 'width')) {
        // otherwise check if the SVG element defines the width itself
        width = _attrLength(context, 'width', context.viewport.width);
      } else {
        // if not, check if we can figure out the aspect ratio from the
        // viewBox attribute
        final List<double>? viewBox = _getViewBox();
        if (viewBox != null &&
            (parameters.height != null || _hasAttr(context, 'height'))) {
          // if there is a viewBox and the height is defined, use the width
          // that matches the height together with the aspect ratio
          final double aspectRatio = viewBox[2] / viewBox[3];
          width = _getHeight(context) * aspectRatio;
        } else {
          // if there is no viewBox use a default of 300 or the largest size
          // that fits into the outer viewport at an aspect ratio of 2:1
          width = math.min(300,
              math.min(context.viewport.width, context.viewport.height * 2));
        }
      }
    } else {
      width = _hasAttr(context, 'width')
          ? _attrLength(context, 'width', context.viewport.width)
          : context.viewport.width;
    }
    return _width = width;
  }

  double _getHeight(Context context) {
    if (_height != null) return _height!;
    double height;
    final Svg2pdfParameters parameters = context.svg2pdfParameters;
    if (_isOutermostSvg(context)) {
      if (parameters.height != null) {
        height = parameters.height!;
      } else if (_hasAttr(context, 'height')) {
        height = _attrLength(context, 'height', context.viewport.height);
      } else {
        final List<double>? viewBox = _getViewBox();
        if (viewBox != null) {
          // if there is a viewBox, use the height that matches the width
          // together with the aspect ratio
          final double aspectRatio = viewBox[2] / viewBox[3];
          height = _getWidth(context) / aspectRatio;
        } else {
          // default of 150 or the largest size that fits into the outer
          // viewport at an aspect ratio of 2:1
          height = math.min(150,
              math.min(context.viewport.width / 2, context.viewport.height));
        }
      }
    } else {
      height = _hasAttr(context, 'height')
          ? _attrLength(context, 'height', context.viewport.height)
          : context.viewport.height;
    }
    return _height = height;
  }

  double _getX(Context context) {
    if (_x != null) return _x!;
    if (_isOutermostSvg(context)) return _x = 0;
    final double x = _attrLength(context, 'x', context.viewport.width);
    return _x = x.isNaN ? 0 : x;
  }

  double _getY(Context context) {
    if (_y != null) return _y!;
    if (_isOutermostSvg(context)) return _y = 0;
    final double y = _attrLength(context, 'y', context.viewport.height);
    return _y = y.isNaN ? 0 : y;
  }

  List<double>? _getViewBox() {
    if (_viewBoxParsed) return _viewBox;
    _viewBoxParsed = true;
    final String? viewBox = element.attributes['viewBox'];
    if (viewBox == null || viewBox.isEmpty) return null;
    final List<double> values = parseFloats(viewBox);
    // Invalid viewBoxes (missing values, non-positive size) are ignored by
    // browsers; svg2pdf.js would produce NaN/∞ transforms.
    if (values.length < 4 || values[2] <= 0 || values[3] <= 0) return null;
    return _viewBox = values;
  }

  bool _isOutermostSvg(Context context) =>
      identical(context.svg2pdfParameters.element, element);
}

/// `<symbol>` (rendered through `<use>`).
class SymbolNode extends NonRenderedNode {
  /// Creates the node.
  SymbolNode(super.element, super.children);

  @override
  // ignore: avoid_renaming_method_parameters
  void apply(Context parentContext) {
    if (!isVisible(
        parentContext.attributeState.visibility != 'hidden', parentContext)) {
      return;
    }
    final Context context = parentContext.clone();
    context.transform = context.pdf.unitMatrix;

    parseAttributes(context, this);

    final String? clipPathAttribute =
        getAttribute(element, context.styleSheets, 'clip-path');
    final bool hasClipPath =
        clipPathAttribute != null && clipPathAttribute != 'none';
    if (hasClipPath) {
      final ClipPath? clipNode =
          getClipPathNode(clipPathAttribute, this, context);
      if (clipNode != null) {
        if (clipNode.isVisible(true, context)) {
          applyClipPath(this, clipNode, context);
        } else {
          return;
        }
      }
    }

    applyAttributes(context, parentContext, element);
    for (final SvgNode child in children) {
      child.render(context);
    }
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      getBoundingBoxByChildren(context, this);

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) {
    final double x =
        _lengthOr0(getAttribute(element, context.styleSheets, 'x'));
    final double y =
        _lengthOr0(getAttribute(element, context.styleSheets, 'y'));
    final String? viewBox = element.attributes['viewBox'];
    if (viewBox != null && viewBox.isNotEmpty) {
      final List<double> box = parseFloats(viewBox);
      final SvgXmlElement? owner = _ownerSvg(element);
      String? dim(String name, double fallback) =>
          getAttribute(element, context.styleSheets, name) ??
          (owner == null
              ? null
              : getAttribute(owner, context.styleSheets, name)) ??
          _jsNumberString(fallback);
      final double width =
          parseLength(dim('width', box.length > 2 ? box[2] : 0));
      final double height =
          parseLength(dim('height', box.length > 3 ? box[3] : 0));
      return computeViewBoxTransform(
          element, box, x, y, width, height, context);
    }
    return PdfMatrix(1, 0, 0, 1, x, y);
  }
}

/// Nearest `<svg>` ancestor (DOM `ownerSVGElement`).
SvgXmlElement? _ownerSvg(SvgXmlElement element) {
  SvgXmlElement? current = element.parent;
  while (current != null) {
    if (nodeIs(current, 'svg')) return current;
    current = current.parent;
  }
  return null;
}

/// `<use>`: draws the referenced element as a form XObject, so that it is
/// written to the PDF only once (per `currentColor`).
class Use extends GraphicsNode {
  /// Creates the node.
  Use(super.element, super.children);

  @override
  bool get usesGroupOpacity => true;

  @override
  void renderCore(Context context) {
    final String? url = _href(element);
    // just in case someone has the idea to use empty use-tags, wtf???
    if (url == null || !url.startsWith('#')) return;

    // get the size of the referenced form object (to apply the correct
    // scaling)
    final String id = url.substring(1);
    final SvgNode? refNode = context.refsHandler.get(id);
    if (refNode == null) return;
    final RgbColor? color = context.attributeState.color;
    if (context.refsHandler.isRendering(id, color)) return; // cycle
    final bool refNodeOpensViewport = nodeIs(refNode.element, 'symbol,svg') &&
        (refNode.element.attributes['viewBox'] ?? '').isNotEmpty;

    final Viewport vp = context.viewport;
    String? a(SvgXmlElement e, String name) =>
        getAttribute(e, context.styleSheets, name);
    // scale and position it right
    double x = _lengthOr0(a(element, 'x'), percentBase: vp.width);
    double y = _lengthOr0(a(element, 'y'), percentBase: vp.height);

    // calculate the transformation matrix
    double? width;
    double? height;
    PdfMatrix t;
    if (refNodeOpensViewport) {
      // <use> inherits width/height only to svg/symbol
      // if there is no viewBox attribute, width/height don't have an effect
      // (the default is 100%, which svg2pdf.js does not support)
      width = parseLength(
          _orStr(a(element, 'width'), () => a(refNode.element, 'width')) ??
              '100%',
          percentBase: vp.width);
      height = parseLength(
          _orStr(a(element, 'height'), () => a(refNode.element, 'height')) ??
              '100%',
          percentBase: vp.height);
      // accumulate x/y to calculate the viewBox transform
      x += _lengthOr0(a(refNode.element, 'x'), percentBase: vp.width);
      y += _lengthOr0(a(refNode.element, 'y'), percentBase: vp.height);

      final List<double> viewBox =
          parseFloats(refNode.element.attributes['viewBox']);
      t = computeViewBoxTransform(
          refNode.element, viewBox, x, y, width, height, context);
    } else {
      t = PdfMatrix(1, 0, 0, 1, x, y);
    }

    final Context refContext = context.fresh(
      withinUse: true,
      viewport:
          refNodeOpensViewport ? Viewport(width!, height!) : context.viewport,
    );
    context.refsHandler.getRendered(id, color, (SvgNode node) {
      _renderReferencedNode(node, id, color, refContext);
    });

    context.pdf.saveGraphicsState();
    context.pdf.setCurrentTransformationMatrix(context.transform);

    // apply the bbox (i.e. clip) if needed
    if (refNodeOpensViewport &&
        getAttribute(refNode.element, context.styleSheets, 'overflow') !=
            'visible') {
      context.pdf.rect(x, y, width!, height!);
      context.pdf.clip().discardPath();
    }

    context.pdf.doFormObject(context.refsHandler.generateKey(id, color), t);
    context.pdf.restoreGraphicsState();
  }

  static void _renderReferencedNode(
      SvgNode node, String id, RgbColor? color, Context refContext) {
    List<double> bBox = node.getBoundingBox(refContext);
    if (bBox.length < 4) bBox = <double>[0, 0, 0, 0];

    // The content of a PDF form object is implicitly clipped at its /BBox
    // property. SVG, however, applies its clip rect at the <use> attribute,
    // which may modify it. So, make the bBox a lot larger than it needs to
    // be and hope any thick strokes are still within.
    bBox = <double>[
      bBox[0] - 0.5 * bBox[2],
      bBox[1] - 0.5 * bBox[3],
      bBox[2] * 2,
      bBox[3] * 2,
    ];
    // Dart-only: also include the transformed, stroke-padded content
    // bounds (svg2pdf.js ignores child transforms and text extents).
    final List<double>? visual =
        _Bounds.of(node, refContext, refContext.pdf.unitMatrix, visual: true);
    if (visual != null) bBox = _Bounds.union(bBox, _Bounds.pad(visual, 0.1));

    // set the color to use for the referenced node
    refContext.attributeState.color = color;
    refContext.pdf.beginFormObject(
        bBox[0], bBox[1], bBox[2], bBox[3], refContext.pdf.unitMatrix);
    if (node is SymbolNode) {
      node.apply(refContext);
    } else {
      node.render(refContext);
    }
    refContext.pdf.endFormObject(refContext.refsHandler.generateKey(id, color));
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      defaultBoundingBox(element, context);

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;
}

/// `<clipPath>`.
class ClipPath extends NonRenderedNode {
  /// Creates the node.
  ClipPath(super.element, super.children);

  @override
  void apply(Context context) {
    if (!isVisible(true, context)) return;

    // here, browsers show different results for a "transform" attribute on
    // the clipPath element itself: IE/Edge considers it, Chrome and Firefox
    // ignore it. However, the specification lists "transform" as a valid
    // attribute for clipPath elements, although not explicitly explaining
    // its behavior. This implementation follows IE/Edge and considers the
    // "transform" attribute as additional transformation within the
    // coordinate system established by the "clipPathUnits" attribute.
    final PdfMatrix clipPathMatrix = context.pdf
        .matrixMult(computeNodeTransform(context), context.transform);

    context.pdf.setCurrentTransformationMatrix(clipPathMatrix);

    bool allEvenOdd = children.isNotEmpty;
    for (final SvgNode child in children) {
      child.render(context.fresh(withinClipPath: true));
      final String? rule =
          getAttribute(child.element, context.styleSheets, 'clip-rule') ??
              getAttribute(element, context.styleSheets, 'clip-rule');
      if (rule != 'evenodd') allEvenOdd = false;
    }
    // Dart-only: honour clip-rule="evenodd" (svg2pdf.js always uses W).
    // Text children clip through text rendering mode 7 at their ET, so a
    // clip path made of text only has no path to apply here.
    if (children.any((SvgNode c) => c is! TextNode)) {
      context.pdf.clip(allEvenOdd ? 'evenodd' : null).discardPath();
    }

    // as we cannot use restoreGraphicsState() to reset the transform (this
    // would reset the clipping path, as well), we must append the inverse
    // instead
    context.pdf.setCurrentTransformationMatrix(clipPathMatrix.inversed());
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      getBoundingBoxByChildren(context, this);

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);
}

/// `<marker>`.
class MarkerNode extends NonRenderedNode {
  /// Creates the node.
  MarkerNode(super.element, super.children);

  @override
  void apply(Context context) {
    final Context parentContext = context;
    // the transformations directly at the node are written to the pdf form
    // object transformation matrix
    final PdfMatrix tfMatrix = computeNodeTransform(parentContext);
    final List<double> bBox = getBoundingBox(parentContext);

    parentContext.pdf
        .beginFormObject(bBox[0], bBox[1], bBox[2], bBox[3], tfMatrix);

    final Context childContext = parentContext.fresh();

    // "Properties do not inherit from the element referencing the 'marker'
    // into the contents of the marker. However, by using the context-stroke
    // value for the fill or stroke on elements in its definition, a single
    // marker can be designed to match the style of the element referencing
    // the marker."
    // -> we need to reset all attributes
    applyContext(childContext);

    for (final SvgNode child in children) {
      child.render(childContext);
    }
    parentContext.pdf.endFormObject(
        parentContext.refsHandler.resourceKey(element.attributes['id'] ?? ''));
  }

  double _markerSize(String name) {
    final double v = parseLength(_orStr(_attr(element, name), () => '3'));
    return v.isNaN ? 3 : v;
  }

  @override
  List<double> getBoundingBoxCore(Context context) {
    final String? viewBox = element.attributes['viewBox'];
    List<double>? vb;
    if (viewBox != null && viewBox.isNotEmpty) vb = parseFloats(viewBox);
    double at(int i) => (vb != null && vb.length > i) ? vb[i] : 0;
    return <double>[
      at(0),
      at(1),
      _or(at(2), () => _markerSize('markerWidth')),
      _or(at(3), () => _markerSize('markerHeight')),
    ];
  }

  @override
  PdfMatrix computeNodeTransformCore(Context context) {
    final double refX = _lengthOr0(_attr(element, 'refX'));
    final double refY = _lengthOr0(_attr(element, 'refY'));
    final String? viewBox = element.attributes['viewBox'];
    if (viewBox != null && viewBox.isNotEmpty) {
      final List<double> bounds = parseFloats(viewBox);
      // "Markers are drawn such that their reference point (i.e., attributes
      // ‘refX’ and ‘refY’) is positioned at the given vertex." - The
      // "translate" part of the viewBox transform is ignored.
      final PdfMatrix nodeTransform = computeViewBoxTransform(
          element,
          bounds,
          0,
          0,
          _markerSize('markerWidth'),
          _markerSize('markerHeight'),
          context,
          true);
      return context.pdf
          .matrixMult(PdfMatrix(1, 0, 0, 1, -refX, -refY), nodeTransform);
    }
    return PdfMatrix(1, 0, 0, 1, -refX, -refY);
  }

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);
}
