part of 'svg2pdf.dart';

/// Presentation properties that matter for filter primitives; they are
/// resolved through `style`/style sheets into [SvgFilterPrimitive.attributes].
const List<String> _filterPrimitiveProperties = <String>[
  'flood-color',
  'flood-opacity',
  'lighting-color',
  'color-interpolation-filters',
];

/// One filter primitive (`feGaussianBlur`, `feOffset`, `feMerge`, ...) or a
/// primitive child (`feMergeNode`, `feFuncR`, `fePointLight`, ...).
class SvgFilterPrimitive {
  /// Local element name as written (`feGaussianBlur`).
  final String type;

  /// Attributes (with the [_filterPrimitiveProperties] resolved from CSS).
  final Map<String, String> attributes;

  /// Child primitives (merge nodes, transfer functions, light sources).
  final List<SvgFilterPrimitive> children;

  /// The XML element.
  final SvgXmlElement element;

  /// Creates a primitive.
  const SvgFilterPrimitive(
      this.type, this.attributes, this.children, this.element);

  /// `in` (defaults to the previous result / `SourceGraphic`).
  String? get input => attributes['in'];

  /// `in2`.
  String? get input2 => attributes['in2'];

  /// `result`.
  String? get result => attributes['result'];

  @override
  String toString() => '$type$attributes';
}

/// A parsed `<filter>` element.
class SvgFilterDefinition {
  /// The filter id.
  final String id;

  /// The `<filter>` element.
  final SvgXmlElement element;

  /// `filterUnits` (default `objectBoundingBox`).
  final String filterUnits;

  /// `primitiveUnits` (default `userSpaceOnUse`).
  final String primitiveUnits;

  /// Raw `x`, `y`, `width`, `height` (defaults `-10%`, `-10%`, `120%`,
  /// `120%`).
  final String x, y, width, height;

  /// The primitives, in document order.
  final List<SvgFilterPrimitive> primitives;

  /// Creates a definition.
  const SvgFilterDefinition({
    required this.id,
    required this.element,
    required this.filterUnits,
    required this.primitiveUnits,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.primitives,
  });

  /// The filter region `[x, y, w, h]` in the user space of the filtered
  /// element, given its geometric [boundingBox] and [viewport] (for
  /// percentages in `userSpaceOnUse`). `null` when empty.
  List<double>? region(List<double>? boundingBox, Viewport viewport) {
    double rx, ry, rw, rh;
    if (filterUnits.toLowerCase() == 'userspaceonuse') {
      rx = parseLength(x, percentBase: viewport.width);
      ry = parseLength(y, percentBase: viewport.height);
      rw = parseLength(width, percentBase: viewport.width);
      rh = parseLength(height, percentBase: viewport.height);
    } else {
      final List<double>? b = boundingBox;
      if (b == null || b[2] <= 0 || b[3] <= 0) return null;
      double f(String v) =>
          v.trim().endsWith('%') ? jsParseFloat(v) / 100 : jsParseFloat(v);
      rx = b[0] + f(x) * b[2];
      ry = b[1] + f(y) * b[3];
      rw = f(width) * b[2];
      rh = f(height) * b[3];
    }
    if (!(rw > 0) || !(rh > 0)) return null;
    return <double>[rx, ry, rw, rh];
  }
}

/// Everything a [SvgFilterRenderer] needs to draw one filtered element.
class SvgFilterRequest {
  /// The parsed filter.
  final SvgFilterDefinition filter;

  /// The filtered element.
  final SvgXmlElement element;

  /// The node of the filtered element.
  final SvgNode node;

  /// The rendering context of the element (attributes already parsed;
  /// [Context.transform] maps the element's user space to the current CTM).
  final Context context;

  /// Geometric bounding box `[x, y, w, h]` of the element in its user space
  /// (`null` when it has no geometry).
  final List<double>? boundingBox;

  /// Resolved filter region `[x, y, w, h]` in the element's user space
  /// (`null` when empty: the element must not be rendered).
  final List<double>? filterRegion;

  final void Function() _paint;

  /// Creates a request.
  SvgFilterRequest({
    required this.filter,
    required this.element,
    required this.node,
    required this.context,
    required this.boundingBox,
    required this.filterRegion,
    required void Function() paintSourceGraphic,
  }) : _paint = paintSourceGraphic;

  /// The document.
  JsPdf get pdf => context.pdf;

  /// Element user space → current CTM.
  PdfMatrix get transform => context.transform;

  /// Draws the unfiltered element ("SourceGraphic") into the current
  /// content stream.
  void paintSourceGraphic() => _paint();

  /// Draws the unfiltered element into a separate content stream and
  /// returns its operators (same coordinate system as the current content
  /// stream), e.g. to wrap them into a form XObject or rasterize them.
  String captureSourceGraphic() {
    final _Capture capture = _Capture.begin(context.pdf);
    _paint();
    return capture.end();
  }
}

/// Extension point for `filter="url(#id)"`.
///
/// svg2pdf.js ignores filters. This port renders them with the built-in
/// [RasterSvgFilterRenderer] unless another renderer is configured with
/// [Svg2pdfOptions.filterRenderer] / [SvgFilterRenderer.defaultRenderer],
/// or filters are disabled with [Svg2pdfOptions.renderFilters].
abstract class SvgFilterRenderer {
  /// Renderer used when the options do not specify one (also by
  /// `addSvg`/`addSvgAsImage`). `null` by default, which selects the
  /// built-in [RasterSvgFilterRenderer].
  static SvgFilterRenderer? defaultRenderer;

  /// Draws [request] filtered. Return `false` to fall back to drawing the
  /// element unfiltered.
  bool render(SvgFilterRequest request);
}

/// `<filter>`: not rendered; provides an [SvgFilterDefinition].
class FilterNode extends NonRenderedNode {
  /// Creates the node.
  FilterNode(super.element, super.children);

  @override
  void apply(Context context) {}

  /// Parses the filter (with `href` inheritance of attributes and
  /// primitives from another `<filter>`).
  SvgFilterDefinition definition(Context context) {
    String attr(String name, String fallback) {
      FilterNode? current = this;
      final Set<FilterNode> seen = <FilterNode>{};
      while (current != null && seen.add(current)) {
        final String? v = current.element.attributes[name];
        if (v != null && v.isNotEmpty) return v;
        current = current._referenced(context);
      }
      return fallback;
    }

    List<SvgXmlElement> primitiveElements = _elementChildren(element);
    if (primitiveElements.isEmpty) {
      final FilterNode? ref = _referenced(context);
      if (ref != null) primitiveElements = _elementChildren(ref.element);
    }

    SvgFilterPrimitive primitive(SvgXmlElement e) {
      final Map<String, String> attributes =
          Map<String, String>.of(e.attributes);
      for (final String p in _filterPrimitiveProperties) {
        final String? v = getAttribute(e, context.styleSheets, p);
        if (v != null) attributes[p] = v;
      }
      return SvgFilterPrimitive(e.localName, attributes,
          _elementChildren(e).map(primitive).toList(), e);
    }

    return SvgFilterDefinition(
      id: element.attributes['id'] ?? '',
      element: element,
      filterUnits: attr('filterUnits', 'objectBoundingBox'),
      primitiveUnits: attr('primitiveUnits', 'userSpaceOnUse'),
      x: attr('x', '-10%'),
      y: attr('y', '-10%'),
      width: attr('width', '120%'),
      height: attr('height', '120%'),
      primitives: primitiveElements.map(primitive).toList(),
    );
  }

  FilterNode? _referenced(Context context) {
    final String? href = _href(element);
    if (href == null || !href.startsWith('#')) return null;
    final SvgNode? node = context.refsHandler.get(href.substring(1));
    return (node is FilterNode && !identical(node, this)) ? node : null;
  }

  @override
  bool isVisible(bool parentVisible, Context context) => true;
}

/// Dispatch of filtered elements to the configured [SvgFilterRenderer].
class _FilterSupport {
  static void renderFiltered(
      RenderedNode node, Context context, void Function() paint) {
    final Svg2pdfEngine engine = context.engine;
    final SvgFilterRenderer? renderer = engine.filterRenderer ??
        SvgFilterRenderer.defaultRenderer ??
        (engine.renderFilters ? engine.defaultFilterRenderer : null);
    if (renderer == null || context.withinClipPath) {
      paint();
      return;
    }
    final String? filterAttr =
        getAttribute(node.element, context.styleSheets, 'filter');
    final String? id = iriReferenceId(filterAttr);
    final SvgNode? filterNode = id == null ? null : context.refsHandler.get(id);
    if (filterNode is! FilterNode) {
      paint();
      return;
    }
    final SvgFilterDefinition definition = filterNode.definition(context);
    final List<double>? bBox = _Bounds.of(node, context, context.pdf.unitMatrix,
        visual: false, ownTransform: false);
    final SvgFilterRequest request = SvgFilterRequest(
      filter: definition,
      element: node.element,
      node: node,
      context: context,
      boundingBox: bBox,
      filterRegion: definition.region(bBox, context.viewport),
      paintSourceGraphic: paint,
    );
    if (!renderer.render(request)) paint();
  }
}
