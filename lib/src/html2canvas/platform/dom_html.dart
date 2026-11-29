/// Browser implementation of the html2canvas port (web only, `dart:html`).
///
/// Ports `index.ts` (`renderElement`), `dom/document-cloner.ts`,
/// `dom/node-parser.ts`, the DOM parts of `css/layout/text.ts`,
/// `css/layout/bounds.ts`, `render/font-metrics.ts` and
/// `core/cache-storage.ts`, plus the DOM helpers used by jsPDF's `html()`
/// worker (`createElement`, `cloneNode`, overlay container).
///
/// Differences from upstream:
/// * The document is cloned into an off-screen, fixed-position container of
///   the current document instead of an `<iframe>` (dart:html only exposes
///   cross-frame wrappers for `contentWindow`). Stylesheets therefore apply
///   to the clone directly; media queries see the real viewport.
/// * Images with a `proxy` are not supported (CORS or same-origin only).
/// * The foreignObject renderer is not ported.
library;

import 'dart:async';
import 'dart:html';
import 'dart:js_util' as js_util;
import 'dart:math' as math;

import '../../modules/context2d.dart';
import '../core.dart';
import '../css/counter.dart';
import '../css/declaration.dart';
import '../css/parser.dart';
import '../css/tokenizer.dart';
import '../css/types.dart';
import '../dom/containers.dart';
import '../render/canvas_renderer.dart';
import '../render/font_metrics.dart';

/// Whether a DOM is available (always `true` in this implementation).
bool get isDomAvailable => true;

/// Whether [source] is a DOM element.
bool isDomElement(Object? source) => source is Element;

/// Whether [source] is a `<canvas>` element.
bool isDomCanvas(Object? source) => source is CanvasElement;

/// Whether [source] is an `<img>` element.
bool isDomImage(Object? source) => source is ImageElement;

// ===========================================================================
// Sanitizer (DOMPurify replacement)
// ===========================================================================

class _PermissiveUriPolicy implements UriPolicy {
  @override
  bool allowsUri(String uri) {
    final String lower = uri.trim().toLowerCase();
    return !lower.startsWith('javascript:') && !lower.startsWith('vbscript:');
  }
}

/// Node validator used instead of DOMPurify: HTML5 + inline styles + SVG,
/// any non-script URI, no event handlers or `<script>`.
final NodeValidator htmlSanitizer = NodeValidatorBuilder()
  ..allowHtml5(uriPolicy: _PermissiveUriPolicy())
  ..allowInlineStyles()
  ..allowSvg()
  ..allowImages(_PermissiveUriPolicy())
  ..allowNavigation(_PermissiveUriPolicy())
  ..allowElement('style')
  ..allowElement('img', attributes: <String>[
    'src',
    'srcset',
    'alt',
    'width',
    'height',
    'style',
    'class'
  ])
  ..allowElement('canvas', attributes: <String>['width', 'height'])
  ..allowElement('input',
      attributes: <String>['type', 'value', 'checked', 'placeholder'])
  ..allowElement('ol', attributes: <String>['start', 'reversed', 'type'])
  ..allowElement('li', attributes: <String>['value'])
  ..allowElement('font', attributes: <String>['color', 'face', 'size'])
  ..allowElement('td', attributes: <String>['colspan', 'rowspan'])
  ..allowElement('th', attributes: <String>['colspan', 'rowspan']);

/// Creates a `<div>` whose content is the sanitized [html] (jsPDF's
/// `createElement('div', {innerHTML, dompurify})`).
Element createElementFromHtml(String html) {
  final DivElement div = DivElement();
  div.setInnerHtml(html, validator: htmlSanitizer);
  return div;
}

// ===========================================================================
// jsPDF worker helpers (html.js)
// ===========================================================================

/// Deep-clones [node] preserving canvas content and form values; `<script>`
/// elements are dropped unless [javascriptEnabled] (port of html.js
/// `cloneNode`).
Node workerCloneNode(Node node, {bool javascriptEnabled = false}) {
  final Node clone = node is Text ? Text(node.data ?? '') : node.clone(false);
  for (Node? child = node.firstChild; child != null; child = child.nextNode) {
    if (javascriptEnabled || child is! ScriptElement) {
      clone
          .append(workerCloneNode(child, javascriptEnabled: javascriptEnabled));
    }
  }
  if (node is CanvasElement && clone is CanvasElement) {
    clone.width = node.width;
    clone.height = node.height;
    try {
      clone.context2D.drawImage(node, 0, 0);
    } catch (_) {
      // Tainted canvas: keep it blank.
    }
  } else if (node is TextAreaElement && clone is TextAreaElement) {
    clone.value = node.value;
  } else if (node is SelectElement && clone is SelectElement) {
    clone.value = node.value;
  }
  if (node is Element && clone is Element) {
    clone.addEventListener('load', (Event _) {
      clone.scrollTop = node.scrollTop;
      clone.scrollLeft = node.scrollLeft;
    }, true);
  }
  return clone;
}

/// Off-screen overlay + container created by `Worker.toContainer`.
class WorkerContainer {
  /// Fixed overlay attached to `<body>`.
  final Element overlay;

  /// Container holding the cloned source.
  final Element container;

  /// Creates the holder.
  WorkerContainer(this.overlay, this.container);

  /// `max(clientHeight, scrollHeight, offsetHeight)` of the container.
  double get height => <num>[
        container.clientHeight,
        container.scrollHeight,
        container.offsetHeight,
      ].reduce(math.max).toDouble();

  /// Whether the overlay is attached.
  bool get isAttached => document.body?.contains(overlay) ?? false;

  /// Removes the overlay from the document.
  void remove() => overlay.remove();
}

/// Port of html.js `toContainer`: clones [source] into an off-screen
/// container of width [windowWidth] (or the source width).
WorkerContainer createWorkerContainer(
  Object source, {
  double? width,
  double? windowWidth,
  String backgroundColor = 'transparent',
  bool javascriptEnabled = false,
}) {
  final Element src = source as Element;
  final double containerWidth = width != null && windowWidth != null
      ? windowWidth
      : <num>[src.clientWidth, src.scrollWidth, src.offsetWidth]
          .reduce(math.max)
          .toDouble();

  final Element overlay = DivElement()
    ..className = 'html2pdf__overlay'
    ..style.position = 'fixed'
    ..style.overflow = 'hidden'
    ..style.zIndex = '1000'
    ..style.left = '-100000px'
    ..style.right = '0'
    ..style.bottom = '0'
    ..style.top = '0';
  final Element container = DivElement()
    ..className = 'html2pdf__container'
    ..style.position = 'relative'
    ..style.display = 'inline-block'
    ..style.width = '${containerWidth}px'
    ..style.left = '0'
    ..style.right = '0'
    ..style.top = '0'
    ..style.margin = 'auto'
    ..style.backgroundColor = backgroundColor;

  final Node clone = workerCloneNode(src, javascriptEnabled: javascriptEnabled);
  if (clone is BodyElement) {
    final BodyElement body = document.body!;
    final Element html = document.documentElement!;
    container.style.height = '${<num>[
      body.scrollHeight,
      body.offsetHeight,
      html.clientHeight,
      html.scrollHeight,
      html.offsetHeight,
    ].reduce(math.max)}px';
  }
  container.append(clone);
  if (clone is Element) {
    clone.append(DivElement()
      ..style.clear = 'both'
      ..style.border = '0 none transparent'
      ..style.margin = '0'
      ..style.padding = '0'
      ..style.height = '0');
    clone.style.position = 'relative';
  }
  container.style.float = 'none';
  overlay.append(container);
  document.body!.append(overlay);
  return WorkerContainer(overlay, container);
}

// ===========================================================================
// Resource cache (cache-storage.ts)
// ===========================================================================

final RegExp _inlineBase64 =
    RegExp(r'^data:image/.*;base64,', caseSensitive: false);
final RegExp _inlineImg = RegExp(r'^data:image/.*', caseSensitive: false);

bool _isInlineImage(String src) => _inlineImg.hasMatch(src);
bool _isInlineBase64Image(String src) => _inlineBase64.hasMatch(src);
bool _isBlobImage(String src) => src.startsWith('blob');

/// Image cache backed by `<img>` elements.
class DomResourceCache implements Html2CanvasResourceCache {
  /// Loader options.
  final Html2CanvasResourceOptions options;

  /// Logger.
  final Html2CanvasLogger? logger;

  final Map<String, Future<Html2CanvasImage?>> _cache =
      <String, Future<Html2CanvasImage?>>{};

  /// Creates a cache.
  DomResourceCache(this.options, {this.logger});

  bool _isSameOrigin(String src) {
    try {
      final Uri base = Uri.parse(window.location.href);
      final Uri uri = base.resolve(src);
      return uri.scheme == base.scheme &&
          uri.host == base.host &&
          uri.port == base.port;
    } catch (_) {
      return false;
    }
  }

  @override
  void addImage(String src) {
    _cache.putIfAbsent(src, () => _loadImage(src));
  }

  @override
  Future<Html2CanvasImage?> match(String src) {
    return _cache.putIfAbsent(src, () => _loadImage(src));
  }

  Future<Html2CanvasImage?> _loadImage(String key) async {
    final bool isSameOrigin = _isSameOrigin(key);
    final bool useCORS =
        !_isInlineImage(key) && options.useCORS && !isSameOrigin;
    if (!isSameOrigin &&
        !options.allowTaint &&
        !_isInlineImage(key) &&
        !_isBlobImage(key) &&
        !useCORS) {
      return null;
    }
    logger?.debug('Added image ${key.substring(0, math.min(256, key.length))}');
    final ImageElement img = ImageElement();
    final Completer<Html2CanvasImage?> completer =
        Completer<Html2CanvasImage?>();
    void resolve() {
      if (!completer.isCompleted) {
        final int w =
            img.naturalWidth > 0 ? img.naturalWidth : (img.width ?? 0);
        final int h =
            img.naturalHeight > 0 ? img.naturalHeight : (img.height ?? 0);
        completer.complete(Html2CanvasImage(img, w.toDouble(), h.toDouble()));
      }
    }

    img.onLoad.first.then((_) => resolve());
    img.onError.first.then((_) {
      if (!completer.isCompleted) completer.complete(null);
    });
    if (_isInlineBase64Image(key) || useCORS) img.crossOrigin = 'anonymous';
    img.src = key;
    if (img.complete == true && img.naturalWidth > 0) {
      Timer(const Duration(milliseconds: 500), resolve);
    }
    if (options.imageTimeout > 0) {
      Timer(Duration(milliseconds: options.imageTimeout), () {
        if (!completer.isCompleted) {
          logger?.error('Timed out (${options.imageTimeout}ms) loading image');
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }
}

// ===========================================================================
// Font metrics (font-metrics.ts)
// ===========================================================================

const String _smallImage =
    'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';
const String _sampleText = 'Hidden Text';

/// Measures baseline/middle offsets with hidden DOM elements.
class DomFontMetrics implements FontMetricsProvider {
  final Document _document;
  final Map<String, FontMetric> _data = <String, FontMetric>{};

  /// Creates a metrics provider for [document].
  DomFontMetrics(this._document);

  FontMetric _parseMetrics(String fontFamily, String fontSize) {
    final DivElement container = DivElement();
    final ImageElement img = ImageElement();
    final SpanElement span = SpanElement();
    final Element body = _document.querySelector('body')!;

    container.style
      ..visibility = 'hidden'
      ..fontFamily = fontFamily
      ..fontSize = fontSize
      ..margin = '0'
      ..padding = '0'
      ..whiteSpace = 'nowrap';
    body.append(container);

    img
      ..src = _smallImage
      ..width = 1
      ..height = 1;
    img.style
      ..margin = '0'
      ..padding = '0'
      ..verticalAlign = 'baseline';
    span.style
      ..fontFamily = fontFamily
      ..fontSize = fontSize
      ..margin = '0'
      ..padding = '0';
    span.append(Text(_sampleText));
    container
      ..append(span)
      ..append(img);
    final double baseline = (img.offsetTop - span.offsetTop + 2).toDouble();

    span.remove();
    container.append(Text(_sampleText));
    container.style.lineHeight = 'normal';
    img.style.verticalAlign = 'super';
    final double middle = (img.offsetTop - container.offsetTop + 2).toDouble();
    container.remove();
    return FontMetric(baseline: baseline, middle: middle);
  }

  @override
  FontMetric getMetrics(String fontFamily, String fontSize) =>
      _data.putIfAbsent(
          '$fontFamily $fontSize', () => _parseMetrics(fontFamily, fontSize));
}

// ===========================================================================
// Document cloner (document-cloner.ts)
// ===========================================================================

const String _ignoreAttribute = 'data-html2canvas-ignore';
const String _pseudoHideClassBefore = '___html2canvas___pseudoelement_before';
const String _pseudoHideClassAfter = '___html2canvas___pseudoelement_after';
const String _pseudoHideStyle =
    '{ content: "" !important; display: none !important; }';
const List<String> _ignoredStyleProperties = <String>['all', 'd', 'content'];

CssStyleGetter _getter(CssStyleDeclaration style) =>
    (String property) => style.getPropertyValue(property);

/// Copies every computed property of [style] onto [target]'s inline style.
void copyCssStyles(CssStyleDeclaration style, Element target) {
  for (int i = style.length - 1; i >= 0; i--) {
    final String property = style.item(i);
    if (!_ignoredStyleProperties.contains(property)) {
      target.style.setProperty(property, style.getPropertyValue(property));
    }
  }
}

bool _isCustomElement(Element node) => node.tagName.indexOf('-') > 0;

/// Clones the reference element (and its subtree) for rendering.
class DocumentCloner {
  final Html2CanvasContext _context;
  final Element _referenceElement;
  final Html2CanvasOptions _options;
  final CounterState _counters = CounterState();
  final List<List<Object>> _scrolledElements = <List<Object>>[];
  int _quoteDepth = 0;

  /// Clone of the reference element.
  Element? clonedReferenceElement;

  /// Off-screen container holding the clone.
  late final Element container;

  /// Clones [element].
  DocumentCloner(this._context, this._referenceElement, this._options);

  /// Attaches the clone to an off-screen container of [windowBounds] size,
  /// waits for fonts and images and runs `onclone`.
  Future<Element> toContainer(Bounds windowBounds) async {
    final Node cloned = _cloneNode(_referenceElement, false);
    container = DivElement()
      ..className = 'html2canvas-container'
      ..setAttribute(_ignoreAttribute, 'true');
    container.style
      ..position = 'fixed'
      ..left = '-100000px'
      ..top = '0px'
      ..border = '0'
      ..margin = '0'
      ..padding = '0'
      ..width = '${windowBounds.width}px'
      ..height = '${windowBounds.height}px'
      ..overflow = 'hidden';
    final StyleElement hide = StyleElement()
      ..text = '.$_pseudoHideClassBefore::before$_pseudoHideStyle\n'
          '.$_pseudoHideClassAfter::after$_pseudoHideStyle';
    container
      ..append(hide)
      ..append(cloned);
    document.body!.append(container);

    for (final List<Object> scrolled in _scrolledElements) {
      final Element element = scrolled[0] as Element;
      element.scrollLeft = scrolled[1] as int;
      element.scrollTop = scrolled[2] as int;
    }

    await _fontsReady();
    await _imagesReady(container);

    final Element? reference = clonedReferenceElement;
    if (reference == null) {
      throw StateError(
          'Error finding the ${_referenceElement.nodeName} in the cloned document');
    }
    _options.onclone?.call(document, reference);
    return container;
  }

  /// Removes the off-screen container.
  bool destroy() {
    if (container.parent != null) {
      container.remove();
      return true;
    }
    return false;
  }

  Future<void> _fontsReady() async {
    try {
      final Object? fonts = js_util.getProperty<Object?>(document, 'fonts');
      if (fonts == null) return;
      final Object? ready = js_util.getProperty<Object?>(fonts, 'ready');
      if (ready == null) return;
      await js_util
          .promiseToFuture<Object?>(ready)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // FontFaceSet not supported.
    }
  }

  Future<void> _imagesReady(Element root) async {
    final List<Future<void>> pending = <Future<void>>[];
    for (final Element element in root.querySelectorAll('img')) {
      final ImageElement img = element as ImageElement;
      if (img.complete == true || (img.src ?? '').isEmpty) continue;
      pending.add(Future.any(<Future<void>>[
        img.onLoad.first,
        img.onError.first,
      ]).timeout(
          Duration(
              milliseconds:
                  _options.imageTimeout > 0 ? _options.imageTimeout : 15000),
          onTimeout: () {}));
    }
    await Future.wait(pending);
  }

  Element _createElementClone(Element node) {
    if (node is CanvasElement) return _createCanvasClone(node);
    if (node is VideoElement) return _createVideoClone(node);
    if (node is StyleElement) return _createStyleClone(node);

    final Element clone = node.clone(false) as Element;
    if (clone is ImageElement && node is ImageElement) {
      final String? currentSrc = node.currentSrc;
      if (currentSrc != null &&
          currentSrc.isNotEmpty &&
          currentSrc != node.src) {
        clone.src = currentSrc;
        clone.srcset = '';
      }
      if (clone.getAttribute('loading') == 'lazy') {
        clone.setAttribute('loading', 'eager');
      }
    }
    if (_isCustomElement(clone)) {
      final Element custom = Element.tag('html2canvascustomelement');
      copyCssStyles(node.style, custom);
      return custom;
    }
    return clone;
  }

  StyleElement _createStyleClone(StyleElement node) {
    try {
      final StyleSheet? sheet = node.sheet;
      if (sheet is CssStyleSheet) {
        final StringBuffer css = StringBuffer();
        for (final CssRule rule in sheet.cssRules) {
          css.write(rule.cssText ?? '');
        }
        return (node.clone(false) as StyleElement)..text = css.toString();
      }
    } catch (e) {
      _context.logger.error('Unable to access cssRules property: $e');
    }
    return node.clone(false) as StyleElement;
  }

  CanvasElement _createCanvasClone(CanvasElement canvas) {
    final CanvasElement clonedCanvas = canvas.clone(false) as CanvasElement;
    try {
      clonedCanvas.width = canvas.width;
      clonedCanvas.height = canvas.height;
      clonedCanvas.context2D.drawImage(canvas, 0, 0);
    } catch (e) {
      _context.logger.info('Unable to clone canvas as it is tainted');
    }
    return clonedCanvas;
  }

  CanvasElement _createVideoClone(VideoElement video) {
    final CanvasElement canvas =
        CanvasElement(width: video.offsetWidth, height: video.offsetHeight);
    try {
      canvas.context2D
          .drawImageScaled(video, 0, 0, video.offsetWidth, video.offsetHeight);
    } catch (e) {
      _context.logger.info('Unable to clone video as it is tainted');
    }
    return canvas;
  }

  void _appendChildNode(Element clone, Node child, bool copyStyles) {
    if (child is Element &&
        (child is ScriptElement ||
            child.attributes.containsKey(_ignoreAttribute) ||
            (_options.ignoreElements?.call(child) ?? false))) {
      return;
    }
    clone.append(_cloneNode(child, copyStyles));
  }

  void _cloneChildNodes(Element node, Element clone, bool copyStyles) {
    final Node? start = node.shadowRoot?.firstChild ?? node.firstChild;
    for (Node? child = start; child != null; child = child.nextNode) {
      if (child is SlotElement) {
        final List<Node> assigned = child.assignedNodes();
        if (assigned.isNotEmpty) {
          for (final Node assignedNode in assigned) {
            _appendChildNode(clone, assignedNode, copyStyles);
          }
          continue;
        }
      }
      _appendChildNode(clone, child, copyStyles);
    }
  }

  Node _cloneNode(Node node, bool copyStyles) {
    if (node is Text) return Text(node.data ?? '');
    if (node is! Element) return node.clone(false);

    final Element clone = _createElementClone(node);
    clone.style.setProperty('transition-property', 'none');

    final CssStyleDeclaration style = node.getComputedStyle();
    final CssStyleDeclaration styleBefore = node.getComputedStyle('::before');
    final CssStyleDeclaration styleAfter = node.getComputedStyle('::after');

    if (identical(_referenceElement, node)) clonedReferenceElement = clone;

    final List<String> counters = _counters.parse(
        counterIncrement:
            CssParsedCounterDeclaration(_getter(style)).counterIncrement,
        counterReset: CssParsedCounterDeclaration(_getter(style)).counterReset);
    final Element? before =
        _resolvePseudoContent(node, clone, styleBefore, true);

    bool copy = copyStyles;
    if (_isCustomElement(node)) copy = true;
    if (node is! VideoElement) _cloneChildNodes(node, clone, copy);

    if (before != null) clone.insertBefore(before, clone.firstChild);
    final Element? after =
        _resolvePseudoContent(node, clone, styleAfter, false);
    if (after != null) clone.append(after);

    _counters.pop(counters);

    if ((_isSvgElementNode(node) && node is! IFrameElement) || copy) {
      copyCssStyles(style, clone);
    }
    if (node.scrollTop != 0 || node.scrollLeft != 0) {
      _scrolledElements.add(<Object>[clone, node.scrollLeft, node.scrollTop]);
    }
    if (node is TextAreaElement && clone is TextAreaElement) {
      clone.value = node.value;
    } else if (node is SelectElement && clone is SelectElement) {
      clone.value = node.value;
    }
    return clone;
  }

  Element? _resolvePseudoContent(
      Element node, Element clone, CssStyleDeclaration style, bool isBefore) {
    final String value = style.getPropertyValue('content');
    if (value.isEmpty ||
        value == 'none' ||
        value == '-moz-alt-content' ||
        style.getPropertyValue('display') == 'none') {
      return null;
    }
    final CssParsedCounterDeclaration counterDecl =
        CssParsedCounterDeclaration(_getter(style));
    _counters.parse(
        counterIncrement: counterDecl.counterIncrement,
        counterReset: counterDecl.counterReset);
    final CssParsedPseudoDeclaration declaration =
        CssParsedPseudoDeclaration(_getter(style));

    final Element anonymous = Element.tag('html2canvaspseudoelement');
    copyCssStyles(style, anonymous);

    for (final CssValue token in declaration.content) {
      if (token is StringValueToken && token.type == TokenType.stringToken) {
        anonymous.append(Text(token.value));
      } else if (token is StringValueToken &&
          token.type == TokenType.urlToken) {
        final ImageElement img = ImageElement()..src = token.value;
        img.style.opacity = '1';
        anonymous.append(img);
      } else if (token is CssFunction) {
        if (token.name == 'attr') {
          final List<CssValue> attr = token.values.where(isIdentToken).toList();
          if (attr.isNotEmpty) {
            anonymous.append(Text(
                node.getAttribute((attr.first as StringValueToken).value) ??
                    ''));
          }
        } else if (token.name == 'counter') {
          final List<CssValue> args =
              token.values.where(nonFunctionArgSeparator).toList();
          if (args.isNotEmpty && isIdentToken(args[0])) {
            final int counterState =
                _counters.getCounterValue((args[0] as StringValueToken).value);
            final ListStyleType counterType =
                args.length > 1 && isIdentToken(args[1])
                    ? ListStyleType.parse((args[1] as StringValueToken).value)
                    : ListStyleType.decimal;
            anonymous.append(
                Text(createCounterText(counterState, counterType, false)));
          }
        } else if (token.name == 'counters') {
          final List<CssValue> args =
              token.values.where(nonFunctionArgSeparator).toList();
          if (args.isNotEmpty && isIdentToken(args[0])) {
            final List<int> counterStates =
                _counters.getCounterValues((args[0] as StringValueToken).value);
            final ListStyleType counterType =
                args.length > 2 && isIdentToken(args[2])
                    ? ListStyleType.parse((args[2] as StringValueToken).value)
                    : ListStyleType.decimal;
            final String separator = args.length > 1 && isStringToken(args[1])
                ? (args[1] as StringValueToken).value
                : '';
            anonymous.append(Text(counterStates
                .map((int v) => createCounterText(v, counterType, false))
                .join(separator)));
          }
        }
      } else if (isIdentToken(token)) {
        switch ((token as StringValueToken).value) {
          case 'open-quote':
            anonymous.append(
                Text(getQuote(declaration.quotes, _quoteDepth++, true)));
            break;
          case 'close-quote':
            anonymous.append(
                Text(getQuote(declaration.quotes, --_quoteDepth, false)));
            break;
          default:
            anonymous.append(Text(token.value));
        }
      }
    }

    anonymous.className = '$_pseudoHideClassBefore $_pseudoHideClassAfter';
    clone.classes
        .add(isBefore ? _pseudoHideClassBefore : _pseudoHideClassAfter);
    return anonymous;
  }
}

// ===========================================================================
// Node parser (node-parser.ts) + text bounds (layout/text.ts)
// ===========================================================================

const List<String> _listOwners = <String>['OL', 'UL', 'MENU'];
const String _svgNamespace = 'http://www.w3.org/2000/svg';

bool _isSvgElementNode(Element element) =>
    element.namespaceUri == _svgNamespace;

Bounds _parseBounds(Html2CanvasContext context, Element node) {
  final Rectangle<num> rect = node.getBoundingClientRect();
  return Bounds.fromClientRect(context.windowBounds, rect.left.toDouble(),
      rect.top.toDouble(), rect.width.toDouble(), rect.height.toDouble());
}

Bounds _fromRectList(Html2CanvasContext context, List<Rectangle<num>> rects) {
  for (final Rectangle<num> rect in rects) {
    if (rect.width != 0) {
      return Bounds(
          rect.left + context.windowBounds.left,
          rect.top + context.windowBounds.top,
          rect.width.toDouble(),
          rect.height.toDouble());
    }
  }
  return Bounds.empty;
}

List<Rectangle<num>> _rangeRects(Text node, int offset, int length) {
  final Range range = document.createRange();
  range.setStart(node, offset);
  range.setEnd(node, offset + length);
  return range.getClientRects();
}

List<TextBounds> _parseTextBounds(Html2CanvasContext context, String value,
    CssParsedDeclaration styles, Text node) {
  final List<String> textList = breakText(value, styles);
  final List<TextBounds> textBounds = <TextBounds>[];
  final int dataLength = (node.data ?? '').length;
  int offset = 0;
  for (final String text in textList) {
    if (offset + text.length > dataLength) break;
    // Upstream maps `none` to BLINK, which would make every whitespace
    // fragment "decorated"; only real decorations keep blank fragments.
    final bool decorated = styles.textDecorationLine
        .any((TextDecorationLine line) => line != TextDecorationLine.blink);
    if (decorated || text.trim().isNotEmpty) {
      final List<Rectangle<num>> clientRects =
          _rangeRects(node, offset, text.length);
      if (clientRects.length > 1) {
        int subOffset = 0;
        for (final String subSegment in segmentGraphemes(text)) {
          textBounds.add(TextBounds(
              subSegment,
              _fromRectList(context,
                  _rangeRects(node, subOffset + offset, subSegment.length))));
          subOffset += subSegment.length;
        }
      } else {
        textBounds.add(TextBounds(text, _fromRectList(context, clientRects)));
      }
    }
    offset += text.length;
  }
  return textBounds;
}

CssParsedDeclaration _computedStyles(
        Html2CanvasContext context, Element element) =>
    CssParsedDeclaration(_getter(element.getComputedStyle()), context);

ElementContainer _createContainer(Html2CanvasContext context, Element element) {
  final CssParsedDeclaration styles = _computedStyles(context, element);
  if (element is HtmlElement || _isSvgElementNode(element)) {
    if (!_isSvgElementNode(element)) {
      if (styles.animationDuration.any((double d) => d > 0)) {
        element.style.animationDuration = '0s';
      }
      if (styles.transform != null) {
        // getBoundingClientRect takes transforms into account.
        element.style.transform = 'none';
      }
    }
  }
  final Bounds bounds = _parseBounds(context, element);

  if (element is ImageElement) {
    final String? current = element.currentSrc;
    final String src =
        current != null && current.isNotEmpty ? current : (element.src ?? '');
    context.cache.addImage(src);
    return ImageElementContainer(styles, bounds,
        src: src,
        intrinsicWidth: element.naturalWidth.toDouble(),
        intrinsicHeight: element.naturalHeight.toDouble());
  }
  if (element is CanvasElement) {
    return CanvasElementContainer(styles, bounds,
        canvas: element,
        intrinsicWidth: (element.width ?? 0).toDouble(),
        intrinsicHeight: (element.height ?? 0).toDouble());
  }
  if (_isSvgElementNode(element) && element.tagName.toLowerCase() == 'svg') {
    element.setAttribute('width', '${bounds.width}px');
    element.setAttribute('height', '${bounds.height}px');
    final String markup = _serializeSvg(element);
    final String svg = 'data:image/svg+xml,${Uri.encodeComponent(markup)}';
    context.cache.addImage(svg);
    return SvgElementContainer(styles, bounds,
        svg: svg, intrinsicWidth: bounds.width, intrinsicHeight: bounds.height);
  }
  if (element is LIElement) {
    return LiElementContainer(styles, bounds, value: element.value);
  }
  if (element is OListElement) {
    return OlElementContainer(styles, bounds,
        start: element.start, reversed: element.reversed ?? false);
  }
  if (element is InputElement) {
    final String type = (element.type ?? 'text').toLowerCase();
    return InputElementContainer(styles, bounds,
        type: type,
        checked: element.checked ?? false,
        value: inputDisplayValue(
            type: type,
            value: element.value ?? '',
            placeholder: element.placeholder));
  }
  if (element is SelectElement) {
    final List<OptionElement> options = element.options;
    final int index = element.selectedIndex ?? 0;
    final String value =
        options.isNotEmpty && index >= 0 && index < options.length
            ? options[index].text ?? ''
            : '';
    return SelectElementContainer(styles, bounds, value: value);
  }
  if (element is TextAreaElement) {
    return TextareaElementContainer(styles, bounds, value: element.value ?? '');
  }
  return ElementContainer(styles, bounds, tagName: element.tagName);
}

String _serializeSvg(Element element) {
  try {
    final Object serializer = js_util.callConstructor<Object>(
        js_util.getProperty<Object>(window, 'XMLSerializer'),
        const <Object?>[]);
    return js_util.callMethod<String>(
        serializer, 'serializeToString', <Object?>[element]);
  } catch (_) {
    return element.outerHtml ?? '';
  }
}

bool _createsRealStackingContext(
    Element node, ElementContainer container, ElementContainer root) {
  return container.styles.isPositionedWithZIndex() ||
      container.styles.opacity < 1 ||
      container.styles.isTransformed() ||
      (node is BodyElement && root.styles.isTransparent());
}

bool _createsStackingContext(CssParsedDeclaration styles) =>
    styles.isPositioned() || styles.isFloating();

void _parseNodeTree(Html2CanvasContext context, Node node,
    ElementContainer parent, ElementContainer root) {
  for (Node? childNode = node.firstChild; childNode != null;) {
    final Node? nextNode = childNode.nextNode;
    if (childNode is Text) {
      final String data = childNode.data ?? '';
      if (data.trim().isNotEmpty) {
        final String text =
            applyTextTransform(data, parent.styles.textTransform);
        parent.textNodes.add(TextContainer(
            text, _parseTextBounds(context, text, parent.styles, childNode)));
      }
    } else if (childNode is Element) {
      if (childNode is SlotElement) {
        for (final Node assigned in childNode.assignedNodes()) {
          final DivElement wrapper = DivElement();
          wrapper.append(assigned.clone(true));
          _parseNodeTree(context, wrapper, parent, root);
        }
      } else if (childNode is! StyleElement &&
          childNode is! ScriptElement &&
          !childNode.attributes.containsKey(_ignoreAttribute)) {
        final ElementContainer container = _createContainer(context, childNode);
        if (container.styles.isVisible()) {
          if (_createsRealStackingContext(childNode, container, root)) {
            container.flags |= ContainerFlags.createsRealStackingContext;
          } else if (_createsStackingContext(container.styles)) {
            container.flags |= ContainerFlags.createsStackingContext;
          }
          if (_listOwners.contains(childNode.tagName.toUpperCase())) {
            container.flags |= ContainerFlags.isListOwner;
          }
          parent.elements.add(container);
          final ShadowRoot? shadowRoot = childNode.shadowRoot;
          if (shadowRoot != null) {
            _parseNodeTree(context, shadowRoot, container, root);
          } else if (childNode is! TextAreaElement &&
              !(_isSvgElementNode(childNode)) &&
              childNode is! SelectElement) {
            _parseNodeTree(context, childNode, container, root);
          }
        }
      }
    }
    childNode = nextNode;
  }
}

/// Parses the DOM subtree of [element] into containers (port of
/// `parseTree`).
ElementContainer parseTree(Html2CanvasContext context, Element element) {
  final ElementContainer container = _createContainer(context, element);
  container.flags |= ContainerFlags.createsRealStackingContext;
  _parseNodeTree(context, element, container, container);
  return container;
}

// ===========================================================================
// Entry point (index.ts)
// ===========================================================================

Bounds _parseDocumentSize(Document document) {
  final Element body = document.querySelector('body')!;
  final Element html = document.documentElement!;
  final double width = <num>[
    math.max(body.scrollWidth, html.scrollWidth),
    math.max(body.offsetWidth, html.offsetWidth),
    math.max(body.clientWidth, html.clientWidth),
  ].reduce(math.max).toDouble();
  final double height = <num>[
    math.max(body.scrollHeight, html.scrollHeight),
    math.max(body.offsetHeight, html.offsetHeight),
    math.max(body.clientHeight, html.clientHeight),
  ].reduce(math.max).toDouble();
  return Bounds(0, 0, width, height);
}

Color _parseBackgroundColor(Html2CanvasOptions options) {
  final String? override = options.backgroundColor;
  if (override == null) return transparentColor;
  try {
    return parseColor(override);
  } catch (_) {
    return 0xffffffff;
  }
}

/// Renders [element] onto [context2d] (port of `html2canvas(element,
/// options)`); returns the context once painting is finished.
Future<Context2D> html2canvas(Object element, Context2D context2d,
    [Html2CanvasOptions options = const Html2CanvasOptions()]) async {
  if (element is! Element) {
    throw ArgumentError.value(
        element, 'element', 'Invalid element provided as first argument');
  }
  final Html2CanvasResourceOptions resourceOptions = Html2CanvasResourceOptions(
    allowTaint: options.allowTaint,
    imageTimeout: options.imageTimeout,
    proxy: options.proxy,
    useCORS: options.useCORS,
  );
  final Bounds windowBounds = Bounds(
    options.scrollX ?? window.pageXOffset.toDouble(),
    options.scrollY ?? window.pageYOffset.toDouble(),
    options.windowWidth ?? (window.innerWidth ?? 0).toDouble(),
    options.windowHeight ?? (window.innerHeight ?? 0).toDouble(),
  );

  final Html2CanvasContext context = Html2CanvasContext(
    cache: DomResourceCache(resourceOptions),
    windowBounds: windowBounds,
    logging: options.logging,
    logSink: options.logSink,
  );
  context.logger.debug('Starting document clone with size '
      '${windowBounds.width}x${windowBounds.height} scrolled to '
      '${-windowBounds.left},${-windowBounds.top}');

  final DocumentCloner cloner = DocumentCloner(context, element, options);
  // The clone is fixed-positioned: viewport scroll does not move it.
  context.windowBounds = Bounds(0, 0, windowBounds.width, windowBounds.height);
  await cloner.toContainer(windowBounds);
  try {
    final Element clonedElement = cloner.clonedReferenceElement!;
    final Bounds bounds =
        clonedElement is BodyElement || clonedElement is HtmlHtmlElement
            ? _parseDocumentSize(clonedElement.ownerDocument as Document)
            : _parseBounds(context, clonedElement);

    final Color backgroundColor = _parseBackgroundColor(options);
    final RenderConfigurations renderOptions = RenderConfigurations(
      backgroundColor: backgroundColor,
      scale: options.scale ?? window.devicePixelRatio.toDouble(),
      x: (options.x ?? 0) + bounds.left,
      y: (options.y ?? 0) + bounds.top,
      width: options.width ?? bounds.width.ceilToDouble(),
      height: options.height ?? bounds.height.ceilToDouble(),
    );

    context.logger.debug('Starting DOM parsing');
    final ElementContainer root = parseTree(context, clonedElement);
    if (backgroundColor == root.styles.backgroundColor) {
      root.styles.backgroundColor = transparentColor;
    }
    context.logger.debug('Starting renderer for element at '
        '${renderOptions.x},${renderOptions.y} with size '
        '${renderOptions.width}x${renderOptions.height}');
    final CanvasRenderer renderer = CanvasRenderer(
        context, renderOptions, context2d,
        fontMetrics: DomFontMetrics(document));
    await renderer.render(root);
  } finally {
    if (options.removeContainer && !cloner.destroy()) {
      context.logger.error(
          'Cannot detach cloned container as it is not in the DOM anymore');
    }
  }
  context.logger.debug('Finished rendering');
  return context2d;
}
