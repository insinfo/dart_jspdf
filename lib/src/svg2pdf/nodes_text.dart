part of 'svg2pdf.dart';

class _TrimInfo {
  String prevText;
  Context prevContext;

  _TrimInfo(this.prevText, this.prevContext);
}

class _ChunkEntry {
  final String type; // 'x', 'y' or ''
  final TextChunk chunk;

  _ChunkEntry(this.type, this.chunk);
}

/// `<text>` with `<tspan>` children (svg2pdf.js `TextNode`).
class TextNode extends GraphicsNode {
  /// Creates the node.
  TextNode(super.element, super.children);

  /// Context of the running [renderCore] call (bounding boxes requested by
  /// paint servers while drawing are computed with it and cached).
  Context? _renderContext;
  List<double>? _renderBox;

  bool _processTSpans(
    SvgNode textNode,
    SvgXmlElement node,
    Context context,
    List<_ChunkEntry> textChunks,
    TextChunk currentTextSegment,
    _TrimInfo trimInfo,
  ) {
    final double pdfFontSize = context.pdf.getFontSize();
    final String xmlSpace = context.attributeState.xmlSpace;
    bool firstText = true;
    bool initialSpace = false;
    TextChunk segment = currentTextSegment;

    for (final SvgXmlNode childNode in node.children) {
      final String textContent = childNode is SvgXmlText
          ? childNode.text
          : (childNode as SvgXmlElement).textContent;
      if (textContent.isEmpty) continue;

      if (childNode is SvgXmlText) {
        // CDATA sections are not '#text' nodes in the DOM: ignored here.
        if (childNode.isCData) continue;
        String trimmedText = removeNewlines(textContent);
        trimmedText = replaceTabsBySpace(trimmedText);

        if (xmlSpace == 'default') {
          trimmedText = consolidateSpaces(trimmedText);
          // If first text in tspan and starts with a space
          if (firstText && RegExp(r'^\s').hasMatch(trimmedText)) {
            initialSpace = true;
          }
          // No longer the first text if we've found a letter
          if (RegExp(r'[^\s]').hasMatch(trimmedText)) firstText = false;
          // Consolidate spaces across different children
          if (RegExp(r'\s$').hasMatch(trimInfo.prevText)) {
            trimmedText = trimLeft(trimmedText);
          }
        }

        final String transformedText =
            transformText(node, trimmedText, context);
        segment.add(node, transformedText, context);
        trimInfo.prevText = textContent;
        trimInfo.prevContext = context;
      } else if (childNode is SvgXmlElement && nodeIs(childNode, 'title')) {
        // ignore <title> elements
      } else if (childNode is SvgXmlElement && nodeIs(childNode, 'tspan')) {
        final SvgXmlElement tSpan = childNode;

        final String? tSpanAbsX = tSpan.attributes['x'];
        if (tSpanAbsX != null) {
          final double x = toPixels(_firstListValue(tSpanAbsX), pdfFontSize);
          segment = TextChunk(
              this,
              getAttribute(tSpan, context.styleSheets, 'text-anchor') ??
                  context.attributeState.textAnchor,
              x,
              0);
          textChunks.add(_ChunkEntry('y', segment));
        }

        final String? tSpanAbsY = tSpan.attributes['y'];
        if (tSpanAbsY != null) {
          final double y = toPixels(_firstListValue(tSpanAbsY), pdfFontSize);
          segment = TextChunk(
              this,
              getAttribute(tSpan, context.styleSheets, 'text-anchor') ??
                  context.attributeState.textAnchor,
              0,
              y);
          textChunks.add(_ChunkEntry('x', segment));
        }

        final Context childContext = context.clone();
        parseAttributes(childContext, textNode, tSpan);

        _processTSpans(
            textNode, tSpan, childContext, textChunks, segment, trimInfo);
      }
    }
    return initialSpace;
  }

  @override
  void renderCore(Context context) {
    final JsPdf pdf = context.pdf;
    // Inside a clip path the text must not be wrapped in q/Q, otherwise the
    // clip accumulated by text rendering mode 7 would be discarded.
    if (!context.withinClipPath) pdf.saveGraphicsState();
    _renderContext = context;
    _renderBox = null;
    // Dart-only: in a clip path every text object (BT ... ET) in mode 7
    // intersects the clip at its ET, so the pieces/glyphs of one text are
    // merged into a single text object (their union).
    final _Capture? clipCapture =
        context.withinClipPath && context._textSink == null
            ? _Capture.begin(pdf)
            : null;
    try {
      if (_usesPerCharacterLayout(context)) {
        // Dart-only: rotate, coordinate lists, textPath, letter/word
        // spacing and lengthAdjust need the per-character layout.
        final _TextLayout layout = _TextLayout.compute(this, context);
        _renderBox =
            layout.boundingBox(context) ?? defaultBoundingBox(element, context);
        layout.render(this, context);
      } else {
        _renderChunks(context);
      }
    } finally {
      _renderContext = null;
      _renderBox = null;
      if (clipCapture != null) {
        pdf.addRawContent(_mergeTextObjects(clipCapture.end()));
      }
    }
    if (!context.withinClipPath) pdf.restoreGraphicsState();
  }

  /// Operators allowed inside a text object (besides `BT`/`ET`).
  static const Set<String> _textObjectOperators = <String>{
    'Tf', 'TL', 'Tr', 'Tm', 'Tj', 'TJ', 'Tc', 'Tw', 'Tz', 'Ts', 'Td', //
    'TD', 'T*', 'g', 'rg', 'k', 'G', 'RG', 'K', 'cs', 'CS', 'sc', 'scn',
    'SC', 'SCN', 'gs', 'w', 'J', 'j', 'M', 'd', 'ri', 'i',
  };

  /// Joins the consecutive text objects of [content] into one (when only
  /// text-object operators occur between them); otherwise returns
  /// [content] unchanged.
  static String _mergeTextObjects(String content) {
    final List<String> lines = content.split('\n');
    final int first = lines.indexOf('BT');
    final int last = lines.lastIndexOf('ET');
    if (first < 0 || last <= first) return content;
    final List<String> merged = <String>[...lines.sublist(0, first + 1)];
    for (int i = first + 1; i < last; i++) {
      final String line = lines[i].trim();
      if (line == 'BT' || line == 'ET') continue;
      final String op = line.substring(line.lastIndexOf(' ') + 1);
      if (!_textObjectOperators.contains(op)) return content;
      merged.add(lines[i]);
    }
    merged.addAll(lines.sublist(last));
    return merged.join('\n');
  }

  /// Whether the text needs [_TextLayout] (features svg2pdf.js does not
  /// support); other texts are drawn exactly like svg2pdf.js does.
  bool _usesPerCharacterLayout(Context context) {
    final AttributeState state = context.attributeState;
    if (state.letterSpacing != 0 || state.wordSpacing != 0) return true;
    if (element.attributes['lengthAdjust'] == 'spacingAndGlyphs' &&
        jsParseFloat(element.attributes['textLength']) > 0) {
      return true;
    }
    for (final SvgXmlElement e in element.descendantsAndSelf) {
      if (nodeIs(e, 'textpath')) return true;
      if (!nodeIs(e, 'text,tspan')) continue;
      if (parseFloats(e.attributes['rotate']).any((double v) => v != 0)) {
        return true;
      }
      for (final String name in const <String>['x', 'y', 'dx', 'dy']) {
        if (_listCount(e.attributes[name]) > 1) return true;
      }
      if (!identical(e, element) &&
          (getAttribute(e, context.styleSheets, 'letter-spacing') != null ||
              getAttribute(e, context.styleSheets, 'word-spacing') != null)) {
        return true;
      }
    }
    return false;
  }

  /// svg2pdf.js text rendering: whole text chunks.
  void _renderChunks(Context context) {
    final JsPdf pdf = context.pdf;

    double xOffset = 0;
    double charSpace = 0;
    // If string starts with \s then for charSpace calculations
    // need to treat it as if it contains one extra character
    int lengthAdjustment = 1;

    final double pdfFontSize = pdf.getFontSize();
    final double textX =
        toPixels(_firstListValue(element.attributes['x']), pdfFontSize);
    final double textY =
        toPixels(_firstListValue(element.attributes['y']), pdfFontSize);
    final double dx =
        toPixels(_firstListValue(element.attributes['dx']), pdfFontSize);
    final double dy =
        toPixels(_firstListValue(element.attributes['dy']), pdfFontSize);

    final double textLength =
        _or(jsParseFloat(element.attributes['textLength'] ?? '0'), () => 0);

    final String visibility = context.attributeState.visibility;
    // when there are no tspans draw the text directly
    final int tSpanCount = element.childElements.length;
    if (tSpanCount == 0) {
      final String textContent = element.textContent;
      final String trimmedText =
          transformXmlSpace(textContent, context.attributeState);
      final String transformedText =
          transformText(element, trimmedText, context);
      xOffset = context.textMeasure
          .getTextOffset(transformedText, context.attributeState);

      if (textLength > 0) {
        final double defaultSize = context.textMeasure
            .measureTextWidth(transformedText, context.attributeState);
        if (context.attributeState.xmlSpace == 'default' &&
            RegExp(r'^\s').hasMatch(textContent)) {
          lengthAdjustment = 0;
        }
        charSpace = _or(
            (textLength - defaultSize) /
                (transformedText.length - lengthAdjustment),
            () => 0);
        if (!charSpace.isFinite) charSpace = 0;
      }

      if (visibility == 'visible') {
        final String alignmentBaseline =
            context.attributeState.alignmentBaseline;
        final String textRenderingMode =
            getTextRenderingMode(context.attributeState);
        _putText(context, context.attributeState, transformedText,
            textX + dx - xOffset, textY + dy,
            baseline: mapAlignmentBaseline(alignmentBaseline),
            transform: context.transform,
            renderingMode: textRenderingMode,
            charSpace: charSpace,
            withinClipPath: context.withinClipPath,
            node: this);
      }
    } else {
      // otherwise loop over tspans and position each relative to the
      // previous one
      final List<_ChunkEntry> textChunks = <_ChunkEntry>[];
      final TextChunk currentTextSegment = TextChunk(
          this, context.attributeState.textAnchor, textX + dx, textY + dy);
      textChunks.add(_ChunkEntry('', currentTextSegment));

      final bool initialSpace = _processTSpans(
        this,
        element,
        context,
        textChunks,
        currentTextSegment,
        // Set prevText to ' ' so any spaces on left of <text> are trimmed
        _TrimInfo(' ', context),
      );

      lengthAdjustment = initialSpace ? 0 : 1;

      // Right trim the chunks (if required)
      bool trimRight = true;
      for (int r = textChunks.length - 1; r >= 0; r--) {
        if (trimRight) trimRight = textChunks[r].chunk.rightTrimText();
      }

      if (textLength > 0) {
        // Calculate the total 'default' width of this text element
        double totalDefaultWidth = 0;
        int totalLength = 0;
        for (final _ChunkEntry entry in textChunks) {
          entry.chunk.measureText(context);
          for (final TextMeasureResult m in entry.chunk.textMeasures) {
            totalDefaultWidth += m.width;
            totalLength += m.length;
          }
        }
        charSpace =
            (textLength - totalDefaultWidth) / (totalLength - lengthAdjustment);
        if (!charSpace.isFinite) charSpace = 0;
      }

      // Put the textchunks
      List<double> lastPositions = <double>[0, 0];
      for (final _ChunkEntry entry in textChunks) {
        if (entry.type == 'x') {
          entry.chunk.setX(lastPositions[0]);
        } else if (entry.type == 'y') {
          entry.chunk.setY(lastPositions[1]);
        }
        lastPositions = entry.chunk.put(context, charSpace);
      }
    }
  }

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeAndChildrenVisible(this, parentVisible, context);

  @override
  List<double> getBoundingBoxCore(Context context) {
    // svg2pdf.js uses `defaultBoundingBox`, i.e. a zero-size box at (x, y).
    // Dart-only: the union of the glyph cells (advance × font ascent and
    // descent) like browsers, so that objectBoundingBox units of gradients,
    // patterns, clip paths and masks work on text.
    final Context? rendering = _renderContext;
    if (rendering != null) {
      return _renderBox ??=
          _TextLayout.compute(this, rendering).boundingBox(rendering) ??
              defaultBoundingBox(element, rendering);
    }
    return _TextLayout.compute(this, context).boundingBox(context) ??
        defaultBoundingBox(element, context);
  }

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;
}

/// Receives positioned text pieces instead of jsPDF `text()` (used to
/// rasterize text for filters).
typedef _TextSink = void Function(_TextPiece piece);

/// A positioned text piece (arguments of jsPDF `text()`).
class _TextPiece {
  final String text;
  final double x;
  final double y;
  final AttributeState state;
  final PdfMatrix transform;
  final String baseline;
  final String renderingMode;
  final double charSpace;

  _TextPiece(this.text, this.x, this.y, this.state, this.transform,
      this.baseline, this.renderingMode, this.charSpace);
}

/// Calls jsPDF `text()` with svg2pdf.js' options (or the context's text
/// sink).
///
/// Dart-only: gradient and pattern paints of [state] are honoured when the
/// text [node] is given (svg2pdf.js draws such text with the previous text
/// color). A paint server fill uses the glyphs as clipping path (text
/// rendering mode 7) and paints the shading / tiling pattern over the text
/// area, exactly like shapes are filled; a paint server stroke is set as
/// `/Pattern` stroking color and the glyph outlines are stroked (mode 1).
void _putText(
    Context context, AttributeState state, String text, double x, double y,
    {required String baseline,
    required PdfMatrix transform,
    required String renderingMode,
    required double charSpace,
    bool withinClipPath = false,
    TextNode? node}) {
  if (text.isEmpty) return;
  final _TextSink? sink = context._textSink;
  if (sink != null) {
    sink(_TextPiece(text, x, y, state, transform, baseline,
        withinClipPath ? 'clip' : renderingMode, charSpace));
    return;
  }
  final JsPdf pdf = context.pdf;
  void draw(String mode) {
    pdf.text(text, x, y,
        baseline: baseline,
        angle: transform,
        renderingMode: mode == 'fill' ? null : mode,
        charSpace: charSpace == 0 ? null : charSpace);
  }

  // Dart-only: text inside a clipPath contributes to the clip instead of
  // being painted (svg2pdf.js paints it).
  if (withinClipPath) {
    draw('addToPathForClipping');
    return;
  }
  final Fill? fill = state.fill;
  final Fill? stroke =
      state.stroke != null && state.strokeWidth != 0 ? state.stroke : null;
  final bool fillServer = fill is GradientFill || fill is PatternFill;
  final bool strokeServer = stroke is GradientFill || stroke is PatternFill;
  if (node == null || (!fillServer && !strokeServer)) {
    draw(renderingMode);
    return;
  }

  // the paint of a tspan uses its own attributes (opacity, font size)
  final Context paintContext = context.clone(attributeState: state);
  pdf.saveGraphicsState();
  bool doStroke = stroke != null;
  if (strokeServer) {
    doStroke = _setStrokePaintServer(node, stroke, paintContext);
  }
  if (fillServer) {
    pdf.saveGraphicsState();
    draw('addToPathForClipping');
    _paintTextArea(node, fill!, paintContext);
    pdf.restoreGraphicsState();
    if (doStroke) draw('stroke');
  } else {
    draw(fill != null
        ? (doStroke ? 'fillThenStroke' : 'fill')
        : (doStroke ? 'stroke' : 'invisible'));
  }
  pdf.restoreGraphicsState();
}

/// Paints the paint server [fill] over the area of the text [node] (the
/// glyphs are the current clipping path).
void _paintTextArea(TextNode node, Fill fill, Context context) {
  final JsPdf pdf = context.pdf;
  final PatternData? data = fill.getFillData(node, context);
  if (data == null) return;
  final List<double> box = node.getBoundingBox(context);
  // The text clip does the shaping; the rectangle only has to contain the
  // glyphs (baseline shifts, strokes and rounding included).
  final double margin =
      2 * context.attributeState.fontSize + math.max(box[2], box[3]) * 0.1;
  final double x0 = box[0] - margin;
  final double y0 = box[1] - margin;
  final double x1 = box[0] + box[2] + margin;
  final double y1 = box[1] + box[3] + margin;
  pdf.setCurrentTransformationMatrix(context.transform);
  void drawArea() {
    pdf.moveTo(x0, y0);
    pdf.lineTo(x1, y0);
    pdf.lineTo(x1, y1);
    pdf.lineTo(x0, y1);
    pdf.close();
  }

  if (fill is GradientFill &&
      fill.gradient.hasVaryingStopOpacity(context.styleSheets)) {
    _StopOpacityMask.fill(
        context, fill, data, <double>[x0, y0, x1 - x0, y1 - y0], drawArea);
  } else {
    drawArea();
    pdf.fill(data);
  }
}

/// Sets the gradient / tiling pattern [stroke] as `/Pattern` stroking
/// color for [node]; returns whether a stroke color was set.
bool _setStrokePaintServer(GraphicsNode node, Fill? stroke, Context context) {
  if (stroke is GradientFill) {
    return _GradientStroke.apply(node, stroke, context);
  }
  if (stroke is PatternFill) return _TilingStroke.apply(node, stroke, context);
  return false;
}

/// Width and character count of a text piece.
class TextMeasureResult {
  /// Advance width in user units.
  final double width;

  /// Number of characters.
  final int length;

  /// Creates a result.
  TextMeasureResult(this.width, this.length);
}

/// A run of text pieces positioned together (svg2pdf.js `TextChunk`).
class TextChunk {
  final List<String> _texts = <String>[];
  final List<SvgXmlElement> _textNodes = <SvgXmlElement>[];
  final List<Context> _contexts = <Context>[];
  final String _textAnchor;
  double _originX;
  double _originY;

  /// Measured widths/lengths (filled by [measureText]).
  final List<TextMeasureResult> textMeasures = <TextMeasureResult>[];

  final TextNode _parent;

  /// Creates a chunk.
  TextChunk(TextNode parent, String textAnchor, double originX, double originY)
      : _parent = parent,
        _textAnchor = textAnchor,
        _originX = originX,
        _originY = originY;

  /// Sets the x origin.
  void setX(double originX) => _originX = originX;

  /// Sets the y origin.
  void setY(double originY) => _originY = originY;

  /// Adds [text] of element [tSpan] drawn with [context].
  void add(SvgXmlElement tSpan, String text, Context context) {
    _texts.add(text);
    _textNodes.add(tSpan);
    _contexts.add(context);
  }

  /// Right-trims the texts; returns `true` when only whitespace remained.
  bool rightTrimText() {
    for (int r = _texts.length - 1; r >= 0; r--) {
      if (_contexts[r].attributeState.xmlSpace == 'default') {
        _texts[r] = trimRight(_texts[r]);
      }
      // If find a letter, stop right-trimming
      if (RegExp(r'[^\s]').hasMatch(_texts[r])) return false;
    }
    return true;
  }

  /// Measures every piece.
  void measureText(Context context) {
    for (int i = 0; i < _texts.length; i++) {
      textMeasures.add(TextMeasureResult(
          context.textMeasure
              .measureTextWidth(_texts[i], _contexts[i].attributeState),
          _texts[i].length));
    }
  }

  /// Draws the chunk; returns the end position.
  List<double> put(Context context, double charSpace) {
    final List<SvgXmlElement> alreadySeen = <SvgXmlElement>[];
    final List<double> xs = <double>[];
    final List<double> ys = <double>[];
    double currentTextX = _originX;
    double currentTextY = _originY;
    double minX = currentTextX;
    double maxX = currentTextX;
    for (int i = 0; i < _textNodes.length; i++) {
      final SvgXmlElement textNode = _textNodes[i];
      final Context textNodeContext = _contexts[i];
      final TextMeasureResult textMeasure = i < textMeasures.length
          ? textMeasures[i]
          : TextMeasureResult(
              context.textMeasure
                  .measureTextWidth(_texts[i], _contexts[i].attributeState),
              _texts[i].length);

      double x = currentTextX;
      double y = currentTextY;
      if (!alreadySeen.any((SvgXmlElement e) => identical(e, textNode))) {
        alreadySeen.add(textNode);
        final String? tSpanDx =
            _resolveRelativePositionAttribute(textNode, 'dx');
        if (tSpanDx != null) {
          x += toPixels(_firstListValue(tSpanDx),
              textNodeContext.attributeState.fontSize);
        }
        final String? tSpanDy =
            _resolveRelativePositionAttribute(textNode, 'dy');
        if (tSpanDy != null) {
          y += toPixels(_firstListValue(tSpanDy),
              textNodeContext.attributeState.fontSize);
        }
      }

      xs.add(x);
      ys.add(y);
      currentTextX = x + textMeasure.width + textMeasure.length * charSpace;
      currentTextY = y;
      minX = math.min(minX, x);
      maxX = math.max(maxX, currentTextX);
    }

    double textOffset = 0;
    switch (_textAnchor) {
      case 'start':
        textOffset = 0;
        break;
      case 'middle':
        textOffset = (maxX - minX) / 2;
        break;
      case 'end':
        textOffset = maxX - minX;
        break;
    }

    for (int i = 0; i < _textNodes.length; i++) {
      final SvgXmlElement textNode = _textNodes[i];
      final Context textNodeContext = _contexts[i];
      if (textNodeContext.attributeState.visibility == 'hidden') continue;

      if (!context.withinClipPath) context.pdf.saveGraphicsState();
      applyAttributes(textNodeContext, context, textNode);

      final String alignmentBaseline =
          textNodeContext.attributeState.alignmentBaseline;
      final String textRenderingMode =
          getTextRenderingMode(textNodeContext.attributeState);
      _putText(context, textNodeContext.attributeState, _texts[i],
          xs[i] - textOffset, ys[i],
          baseline: mapAlignmentBaseline(alignmentBaseline),
          transform: context.transform,
          renderingMode: textRenderingMode,
          charSpace: charSpace,
          withinClipPath: context.withinClipPath,
          node: _parent);
      if (!context.withinClipPath) context.pdf.restoreGraphicsState();
    }

    return <double>[currentTextX, currentTextY];
  }

  /// Resolves a positional attribute (dx, dy) on a given tSpan, possibly
  /// inheriting it from the nearest ancestor. Positional attributes are only
  /// inherited from a parent to its first child.
  static String? _resolveRelativePositionAttribute(
      SvgXmlElement element, String attributeName) {
    SvgXmlElement? currentElement = element;
    while (currentElement != null && nodeIs(currentElement, 'tspan')) {
      final String? value = currentElement.attributes[attributeName];
      if (value != null) return value;
      final SvgXmlElement? parent = element.parent;
      if (!(parent != null &&
          parent.children.isNotEmpty &&
          identical(parent.children.first, element))) {
        // positional attributes are only inherited from a parent to its
        // first child
        break;
      }
      currentElement = currentElement.parent;
    }
    return null;
  }
}
