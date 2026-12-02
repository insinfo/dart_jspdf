part of 'svg2pdf.dart';

/// Inherited SVG presentation state (port of svg2pdf.js `AttributeState`).
///
/// Values are compared by identity between parent and child contexts to
/// decide which PDF operators must be emitted, exactly like svg2pdf.js.
class AttributeState {
  /// `xml:space` (`default` or `preserve`).
  String xmlSpace = '';

  /// Fill paint, `null` for `none`.
  Fill? fill;

  /// `fill-opacity`.
  double fillOpacity = 1.0;

  /// Resolved font family (a key of the jsPDF font list or of
  /// [svg2pdfFontAliases]).
  String fontFamily = '';

  /// Font size in user units.
  double fontSize = 16;

  /// `font-style`.
  String fontStyle = '';

  /// `font-weight` as written (`bold`, `700`, ...).
  String fontWeight = '';

  /// `opacity` (applied per painted object; groups use transparency groups).
  double opacity = 1.0;

  /// Stroke paint, `null` for `none`.
  Fill? stroke;

  /// `stroke-dasharray`, `null` for solid lines.
  List<double>? strokeDasharray;

  /// `stroke-dashoffset`.
  double strokeDashoffset = 0;

  /// `stroke-linecap`.
  String strokeLinecap = '';

  /// `stroke-linejoin`.
  String strokeLinejoin = '';

  /// `stroke-miterlimit`.
  double strokeMiterlimit = 4.0;

  /// `stroke-opacity`.
  double strokeOpacity = 1.0;

  /// `stroke-width` in user units.
  double strokeWidth = 1.0;

  /// `alignment-baseline` / `vertical-align` / `dominant-baseline`.
  String alignmentBaseline = '';

  /// `text-anchor`.
  String textAnchor = '';

  /// `visibility`.
  String visibility = '';

  /// `color` (the value of `currentColor`).
  RgbColor? color;

  /// `letter-spacing` in user units (`normal` is `0`). Dart-only.
  double letterSpacing = 0;

  /// `word-spacing` in user units (`normal` is `0`). Dart-only.
  double wordSpacing = 0;

  /// Shallow copy (paint objects are shared, as in svg2pdf.js).
  AttributeState clone() {
    return AttributeState()
      ..xmlSpace = xmlSpace
      ..fill = fill
      ..fillOpacity = fillOpacity
      ..fontFamily = fontFamily
      ..fontSize = fontSize
      ..fontStyle = fontStyle
      ..fontWeight = fontWeight
      ..opacity = opacity
      ..stroke = stroke
      ..strokeDasharray = strokeDasharray
      ..strokeDashoffset = strokeDashoffset
      ..strokeLinecap = strokeLinecap
      ..strokeLinejoin = strokeLinejoin
      ..strokeMiterlimit = strokeMiterlimit
      ..strokeOpacity = strokeOpacity
      ..strokeWidth = strokeWidth
      ..textAnchor = textAnchor
      ..alignmentBaseline = alignmentBaseline
      ..visibility = visibility
      ..color = color
      ..letterSpacing = letterSpacing
      ..wordSpacing = wordSpacing;
  }

  /// The SVG initial values (svg2pdf.js `AttributeState.default()`).
  static AttributeState defaultState() {
    return AttributeState()
      ..xmlSpace = 'default'
      ..fill = ColorFill(RgbColor.parse('rgb(0, 0, 0)'))
      ..fillOpacity = 1.0
      ..fontFamily = 'times'
      ..fontSize = 16
      ..fontStyle = 'normal'
      ..fontWeight = 'normal'
      ..opacity = 1.0
      ..stroke = null
      ..strokeDasharray = null
      ..strokeDashoffset = 0
      ..strokeLinecap = 'butt'
      ..strokeLinejoin = 'miter'
      ..strokeMiterlimit = 4.0
      ..strokeOpacity = 1.0
      ..strokeWidth = 1.0
      ..alignmentBaseline = 'baseline'
      ..textAnchor = 'start'
      ..visibility = 'visible'
      ..color = RgbColor.parse('rgb(0, 0, 0)');
  }
}

/// Size of the current SVG viewport in user units.
class Viewport {
  /// Width.
  final double width;

  /// Height.
  final double height;

  /// Creates a viewport.
  const Viewport(this.width, this.height);
}

/// The original [svg2pdf] call parameters.
class Svg2pdfParameters {
  /// The outermost rendered element.
  final SvgXmlElement element;

  /// See [Svg2pdfOptions.x].
  final double? x;

  /// See [Svg2pdfOptions.y].
  final double? y;

  /// See [Svg2pdfOptions.width].
  final double? width;

  /// See [Svg2pdfOptions.height].
  final double? height;

  /// See [Svg2pdfOptions.loadExternalStyleSheets].
  final bool loadExternalStyleSheets;

  /// Creates the parameters.
  const Svg2pdfParameters({
    required this.element,
    this.x,
    this.y,
    this.width,
    this.height,
    this.loadExternalStyleSheets = false,
  });
}

/// Rendering context (port of svg2pdf.js `Context`).
class Context {
  /// Target document.
  final JsPdf pdf;

  /// Parameters of the [svg2pdf] call.
  final Svg2pdfParameters svg2pdfParameters;

  /// Inherited presentation attributes.
  AttributeState attributeState;

  /// Current viewport.
  Viewport viewport;

  /// Renders referenced elements on demand.
  final ReferencesHandler refsHandler;

  /// CSS rules of the document.
  final StyleSheets styleSheets;

  /// Text measuring.
  final TextMeasure textMeasure;

  /// Transformation from the current user space to the current CTM.
  PdfMatrix transform;

  /// Whether we are collecting clip path geometry.
  bool withinClipPath;

  /// Whether we are rendering the content of a `<use>` element.
  bool withinUse;

  /// CTM (relative to the default space of the current content stream)
  /// that [transform] is relative to. Needed for tiling patterns, whose
  /// matrix is relative to the content stream's default space. Dart-only.
  PdfMatrix streamTransform;

  /// Whether [streamTransform] maps to the page: `false` in the content of
  /// form XObjects drawn at several places or scales (`<use>` targets,
  /// markers, patterns, masks), where the page size of an image is unknown.
  /// Dart-only.
  bool streamTransformKnown;

  /// Text sink replacing jsPDF `text()` (filter rasterization), inherited
  /// by [clone].
  _TextSink? _textSink;

  /// Shared per-call services (resources, transparency groups, filters).
  final Svg2pdfEngine engine;

  /// Creates a context. Without [attributeState] the SVG defaults are used.
  Context(
    this.pdf, {
    required this.svg2pdfParameters,
    required this.viewport,
    required this.refsHandler,
    required this.styleSheets,
    required this.textMeasure,
    required this.engine,
    AttributeState? attributeState,
    PdfMatrix? transform,
    PdfMatrix? streamTransform,
    this.withinClipPath = false,
    this.withinUse = false,
    this.streamTransformKnown = true,
  })  : attributeState = attributeState != null
            ? attributeState.clone()
            : AttributeState.defaultState(),
        transform = transform ?? pdf.unitMatrix,
        streamTransform = streamTransform ?? pdf.unitMatrix;

  /// Copy of this context with some values replaced.
  Context clone({
    Viewport? viewport,
    AttributeState? attributeState,
    PdfMatrix? transform,
    bool? withinClipPath,
    bool? withinUse,
    PdfMatrix? streamTransform,
  }) {
    return Context(
      pdf,
      svg2pdfParameters: svg2pdfParameters,
      attributeState: attributeState ?? this.attributeState,
      viewport: viewport ?? this.viewport,
      refsHandler: refsHandler,
      styleSheets: styleSheets,
      textMeasure: textMeasure,
      engine: engine,
      transform: transform ?? this.transform,
      withinClipPath: withinClipPath ?? this.withinClipPath,
      withinUse: withinUse ?? this.withinUse,
      streamTransform: streamTransform ?? this.streamTransform,
      streamTransformKnown: streamTransformKnown,
    ).._textSink = _textSink;
  }

  /// A fresh context (default attributes, unit transform) sharing the
  /// services of this one — svg2pdf.js `new Context(pdf, {...})`.
  Context fresh({
    Viewport? viewport,
    AttributeState? attributeState,
    bool withinClipPath = false,
    bool withinUse = false,
    PdfMatrix? streamTransform,
    ReferencesHandler? refsHandler,
    StyleSheets? styleSheets,
  }) {
    return Context(
      pdf,
      svg2pdfParameters: svg2pdfParameters,
      attributeState: attributeState,
      viewport: viewport ?? this.viewport,
      refsHandler: refsHandler ?? this.refsHandler,
      styleSheets: styleSheets ?? this.styleSheets,
      textMeasure: textMeasure,
      engine: engine,
      withinClipPath: withinClipPath,
      withinUse: withinUse,
      streamTransform: streamTransform ?? pdf.unitMatrix,
      streamTransformKnown: false,
    );
  }
}

/// Renders referenced nodes (gradients, patterns, markers, `<use>` targets)
/// once per key (port of svg2pdf.js `ReferencesHandler`).
class ReferencesHandler {
  final Map<String, SvgNode> _renderedElements = <String, SvgNode>{};
  final Set<String> _inProgress = <String>{};
  final Map<String, SvgNode> _idMap;

  /// Prefix making keys unique per handler (and thus per [svg2pdf] call).
  final String idPrefix;

  static int _instanceCounter = 0;

  /// Creates a handler for the ids collected by [parse].
  ReferencesHandler(Map<String, SvgNode> idMap)
      : _idMap = idMap,
        idPrefix = 'svg${_instanceCounter++}';

  /// Renders the node [id] with [renderCallback] unless it has already been
  /// rendered for [color]; returns the node.
  SvgNode? getRendered(
      String id, RgbColor? color, void Function(SvgNode node) renderCallback) {
    final String key = generateKey(id, color);
    final SvgNode? existing = _renderedElements[key];
    if (existing != null) return existing;
    final SvgNode? svgNode = get(id);
    if (svgNode == null) return null;
    _renderedElements[key] = svgNode;
    _inProgress.add(key);
    try {
      renderCallback(svgNode);
    } finally {
      _inProgress.remove(key);
    }
    return svgNode;
  }

  /// Whether the node for [id]/[color] is currently being rendered (i.e. a
  /// reference cycle). Dart-only safeguard: svg2pdf.js throws in that case.
  bool isRendering(String id, RgbColor? color) =>
      _inProgress.contains(generateKey(id, color));

  /// The node with [id], or `null`.
  SvgNode? get(String id) => _idMap[id];

  /// Key of the rendered form object for [id] and [color].
  String generateKey(String id, RgbColor? color) =>
      '$idPrefix|$id|${(color ?? RgbColor.parse('rgb(0,0,0)')).toRgba()}';

  /// Key under which the paint server / marker [id] is registered with the
  /// document. svg2pdf.js uses the bare id, which makes several SVGs with the
  /// same ids clash on one document; the prefix avoids that.
  String resourceKey(String id) => '$idPrefix|$id';
}

/// Text measuring with the metrics of the PDF fonts that are used for
/// drawing (svg2pdf.js measures with the browser's fonts).
class TextMeasure {
  /// Document whose fonts are used.
  final JsPdf pdf;

  /// Creates a measurer.
  TextMeasure(this.pdf);

  /// Horizontal offset implied by `text-anchor` for [text].
  double getTextOffset(String text, AttributeState attributeState) {
    final String textAnchor = attributeState.textAnchor;
    if (textAnchor == 'start') return 0;
    final double width = measureTextWidth(text, attributeState);
    switch (textAnchor) {
      case 'end':
        return width;
      case 'middle':
        return width / 2;
    }
    return 0;
  }

  /// Advance width of [text] in user units.
  double measureTextWidth(String text, AttributeState attributeState) {
    if (text.isEmpty) return 0;
    final PdfFont font = resolvePdfFont(pdf, attributeState);
    final double size = attributeState.fontSize;
    return pdf.getStringUnitWidth(text,
            font: font, fontSize: size, charSpace: 0) *
        size;
  }

  /// No-op (svg2pdf.js removes its hidden measuring element).
  void cleanupTextMeasuring() {}
}

/// The jsPDF font svg2pdf.js would select for [attributeState].
PdfFont resolvePdfFont(JsPdf pdf, AttributeState attributeState) {
  final String family = attributeState.fontFamily;
  final String name = svg2pdfFontAliases[family] ?? family;
  final String style = combineFontStyleAndFontWeight(
      attributeState.fontStyle, attributeState.fontWeight);
  return pdf.getFont(name, style);
}

/// Per-call services shared by all contexts of one [svg2pdf] call.
class Svg2pdfEngine {
  /// Target document.
  final JsPdf pdf;

  final _ResourceStore _resources;

  /// Renderer for filtered elements (see [SvgFilterRenderer]).
  final SvgFilterRenderer? filterRenderer;

  /// Whether filters are rendered when no [filterRenderer] is configured.
  final bool renderFilters;

  /// See [Svg2pdfOptions.preserveImageAspectRatio].
  final bool preserveImageAspectRatio;

  /// See [Svg2pdfOptions.maxImageResolution].
  final double? maxImageResolution;

  /// See [Svg2pdfOptions.imageQuality].
  final double imageQuality;

  /// See [Svg2pdfOptions.useBrowserCodecs].
  final bool useBrowserCodecs;

  /// Images reserved while drawing and encoded after it (asynchronous
  /// [svg2pdf] only; `null` in [svg2pdfSync]).
  List<_PendingImage>? _pendingImages;

  /// Built-in raster filter renderer (used when [renderFilters]).
  final RasterSvgFilterRenderer defaultFilterRenderer;

  Svg2pdfEngine._(this.pdf, this._resources, Svg2pdfOptions options)
      : filterRenderer = options.filterRenderer,
        renderFilters = options.renderFilters,
        preserveImageAspectRatio = options.preserveImageAspectRatio,
        maxImageResolution = options.maxImageResolution,
        imageQuality = options.imageQuality,
        useBrowserCodecs = options.useBrowserCodecs,
        defaultFilterRenderer = RasterSvgFilterRenderer(
            resolution: options.filterResolution,
            maxPixels: options.maxFilterPixels);

  // ignore: library_private_types_in_public_api
  _ResourceStore get resources => _resources;

  /// Document-unique resource name with [prefix].
  String uniqueName(String prefix) {
    final int next =
        ((pdf.pluginData['svg2pdf.resourceCounter'] as int?) ?? 0) + 1;
    pdf.pluginData['svg2pdf.resourceCounter'] = next;
    return '$prefix$next';
  }
}
