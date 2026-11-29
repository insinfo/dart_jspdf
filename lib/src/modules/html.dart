/// Plugin HTML — renderiza HTML para PDF.
///
/// Portado de modules/html.js do jsPDF (~1094 linhas).
///
/// Dois caminhos de renderização:
///
/// * **Web (DOM disponível)**: `html()` recebe um `Element` ou uma string
///   HTML (sanitizada com um `NodeValidator`, no lugar do DOMPurify), clona a
///   origem num container fora da tela (`toContainer`) e a pinta com o porte
///   Dart do html2canvas (`lib/src/html2canvas`) diretamente no
///   `doc.context2d`, com a escala `width / windowWidth` do html.js e
///   `autoPaging`/`margin`/`x`/`y` repassados ao Context2D (`toContext2d`).
/// * **VM / sem DOM (fallback)**: renderização textual em Dart puro — tags
///   de bloco, títulos, listas, quebras de linha e entidades.
///
/// ```dart
/// final doc = JsPdf();
/// await doc.html('<h1>Olá</h1>', const HtmlToPdfOptions(
///   width: 190, windowWidth: 800, margin: <double>[10, 10, 10, 10]));
/// ```
library;

import '../html2canvas/core.dart';
import '../html2canvas/platform/dom.dart' as dom;
import '../jspdf.dart';
import '../libs/font_face.dart';
import 'context2d.dart';
import 'fileloading.dart';

/// Opções de configuração para renderização HTML → PDF.
class HtmlToPdfOptions {
  /// Nome do arquivo PDF.
  final String filename;

  /// Margem [top, right, bottom, left] em unidades do PDF.
  final List<double> margin;

  /// Habilitar extração de links.
  final bool enableLinks;

  /// Posição X inicial.
  final double x;

  /// Posição Y inicial.
  final double y;

  /// Cor de fundo.
  final String backgroundColor;

  /// Tipo de imagem para conversão intermediária.
  final String imageType;

  /// Qualidade da imagem (0.0 – 1.0).
  final double imageQuality;

  /// Auto paginação (false, true/'slice', 'text').
  final dynamic autoPaging;

  /// Largura customizada em pontos.
  final double? width;

  /// Largura da janela virtual para renderização.
  final double? windowWidth;

  /// Callback após renderização.
  final void Function(dynamic pdf)? callback;

  /// Tamanho de fonte base para texto comum.
  final double fontSize;

  /// Fator de altura de linha.
  final double lineHeightFactor;

  /// Opções repassadas ao html2canvas (Web). `null` usa os padrões do
  /// html.js (`allowTaint: true`, fundo `#ffffff`, escala calculada).
  final Html2CanvasOptions? html2canvas;

  /// Font faces CSS disponíveis para o texto renderizado (normalizadas com
  /// [normalizeFontFace]); fontes `truetype` são carregadas e registradas
  /// com `addFont`.
  final List<FontFace>? fontFaces;

  /// Documento de destino (jsPDF `options.jsPDF`); padrão: o `pdf` do worker.
  final dynamic jsPDF;

  /// Rolagem horizontal passada ao html2canvas.
  final double? scrollX;

  /// Rolagem vertical passada ao html2canvas.
  final double? scrollY;

  const HtmlToPdfOptions({
    this.filename = 'file.pdf',
    this.margin = const [0, 0, 0, 0],
    this.enableLinks = true,
    this.x = 0,
    this.y = 0,
    this.backgroundColor = 'transparent',
    this.imageType = 'jpeg',
    this.imageQuality = 0.95,
    this.autoPaging = true,
    this.width,
    this.windowWidth,
    this.callback,
    this.fontSize = 12,
    this.lineHeightFactor = 1.2,
    this.html2canvas,
    this.fontFaces,
    this.jsPDF,
    this.scrollX,
    this.scrollY,
  });

  /// Normaliza uma margem jsPDF (`num`, `[v, h]` ou `[t, r, b, l]`).
  static List<double> normalizeMargin(dynamic margin) {
    if (margin is num) {
      final double m = margin.toDouble();
      return <double>[m, m, m, m];
    }
    if (margin is List && margin.isNotEmpty) {
      final List<double> v =
          margin.map((dynamic e) => (e as num).toDouble()).toList();
      if (v.length == 1) return <double>[v[0], v[0], v[0], v[0]];
      if (v.length == 2 || v.length == 3) {
        return <double>[v[0], v[1], v[0], v[1]];
      }
      return v.sublist(0, 4);
    }
    return <double>[0, 0, 0, 0];
  }

  /// Cria uma nova instância com margem normalizada.
  HtmlToPdfOptions withNormalizedMargin() {
    final List<double> m =
        margin.length == 3 ? <double>[0, 0, 0, 0] : normalizeMargin(margin);
    return HtmlToPdfOptions(
      filename: filename,
      margin: m,
      enableLinks: enableLinks,
      x: x,
      y: y,
      backgroundColor: backgroundColor,
      imageType: imageType,
      imageQuality: imageQuality,
      autoPaging: autoPaging,
      width: width,
      windowWidth: windowWidth,
      callback: callback,
      fontSize: fontSize,
      lineHeightFactor: lineHeightFactor,
      html2canvas: html2canvas,
      fontFaces: fontFaces,
      jsPDF: jsPDF,
      scrollX: scrollX,
      scrollY: scrollY,
    );
  }

  /// Escala html2canvas: `width / windowWidth` quando ambos são dados.
  double get scale => width != null && windowWidth != null && windowWidth! > 0
      ? width! / windowWidth!
      : 1.0;
}

/// Opções html2canvas padrão usadas pelo html.js em `toContext2d`.
const Html2CanvasOptions jsPdfDefaultHtml2CanvasOptions = Html2CanvasOptions(
  allowTaint: true,
  backgroundColor: '#ffffff',
  hasBackgroundColor: true,
  imageTimeout: 15000,
  removeContainer: true,
  useCORS: false,
);

/// Linha textual extraída do HTML.
class HtmlTextLine {
  final String text;
  final double fontSize;
  final double spacingBefore;
  final double spacingAfter;
  final double indent;

  const HtmlTextLine({
    required this.text,
    required this.fontSize,
    this.spacingBefore = 0,
    this.spacingAfter = 0,
    this.indent = 0,
  });
}

/// Tamanho de página com margens.
class PageSize {
  final double width;
  final double height;
  final double k;
  final PageSizeInner inner;

  const PageSize({
    required this.width,
    required this.height,
    required this.k,
    required this.inner,
  });
}

/// Dimensões internas (sem margem).
class PageSizeInner {
  final double width;
  final double height;
  final double pxWidth;
  final double pxHeight;
  final double ratio;

  const PageSizeInner({
    required this.width,
    required this.height,
    required this.pxWidth,
    required this.pxHeight,
    required this.ratio,
  });
}

/// Calcula o tamanho interno de uma página dados [width], [height],
/// o fator de escala [k] e as [margin] (TRBL).
PageSize calculatePageSize({
  required double width,
  required double height,
  required double k,
  required List<double> margin,
}) {
  final innerW = width - margin[1] - margin[3];
  final innerH = height - margin[0] - margin[2];
  final pxW = (innerW * k / 72 * 96).floor().toDouble();
  final pxH = (innerH * k / 72 * 96).floor().toDouble();

  return PageSize(
    width: width,
    height: height,
    k: k,
    inner: PageSizeInner(
      width: innerW,
      height: innerH,
      pxWidth: pxW,
      pxHeight: pxH,
      ratio: innerH / innerW,
    ),
  );
}

/// Estado do Worker de renderização HTML → PDF.
///
/// Gerencia o pipeline:
/// source (HTML/element) → container → canvas → image → PDF.
class HtmlWorkerState {
  /// Opções de renderização.
  HtmlToPdfOptions options;

  /// Tamanho da página.
  PageSize? pageSize;

  /// Progresso (0.0 – 1.0).
  double progress = 0;

  /// Estado atual do pipeline.
  String state = 'idle';

  /// Fonte HTML recebida pelo worker.
  String? sourceHtml;

  /// Linhas extraídas da fonte HTML.
  List<HtmlTextLine> lines = const <HtmlTextLine>[];

  HtmlWorkerState({
    HtmlToPdfOptions? options,
  }) : options = options ?? const HtmlToPdfOptions();

  /// Atualiza o progresso.
  void updateProgress(double val, [String? newState]) {
    progress += val;
    if (newState != null) state = newState;
  }
}

/// Pipeline de renderização HTML → PDF.
///
/// Exemplo de uso:
/// ```dart
/// final worker = HtmlWorker(pdf: myPdf);
/// // Configurar opções
/// worker.state.options = HtmlToPdfOptions(
///   margin: [10, 10, 10, 10],
///   filename: 'output.pdf',
/// );
/// // Calcular page size
/// worker.setPageSize(pageWidth: 595.28, pageHeight: 841.89, k: 1.0);
/// ```
class HtmlWorker {
  /// Referência ao documento PDF.
  final dynamic pdf;

  /// Estado do worker.
  final HtmlWorkerState state;

  /// Elemento DOM de origem (Web).
  Object? _srcElement;

  /// Canvas/imagem de origem (`from(canvas)`/`from(img)`), apenas guardados.
  Object? _canvas;
  Object? _img;

  /// Container fora da tela criado por [toContainer] (Web).
  dom.WorkerContainer? _container;

  /// Documento resultante (após [toPdfAsync]).
  dynamic _resultPdf;

  HtmlWorker({required this.pdf}) : state = HtmlWorkerState();

  /// Documento de destino: `options.jsPDF` ou [pdf].
  dynamic get targetPdf => state.options.jsPDF ?? pdf;

  /// Elemento DOM de origem, se houver.
  Object? get sourceElement => _srcElement;

  /// Canvas de origem, se houver (`from(canvas)`).
  Object? get sourceCanvas => _canvas;

  /// Imagem de origem, se houver (`from(img)`).
  Object? get sourceImage => _img;

  /// Define opções do worker.
  HtmlWorker set(HtmlToPdfOptions options) {
    state.options = options.withNormalizedMargin();
    return this;
  }

  /// Define a margem (`num`, `[v, h]` ou `[t, r, b, l]`) e recalcula o
  /// tamanho da página quando já calculado.
  HtmlWorker setMargin(dynamic margin) {
    final HtmlToPdfOptions o = state.options;
    state.options = HtmlToPdfOptions(
      filename: o.filename,
      margin: HtmlToPdfOptions.normalizeMargin(margin),
      enableLinks: o.enableLinks,
      x: o.x,
      y: o.y,
      backgroundColor: o.backgroundColor,
      imageType: o.imageType,
      imageQuality: o.imageQuality,
      autoPaging: o.autoPaging,
      width: o.width,
      windowWidth: o.windowWidth,
      callback: o.callback,
      fontSize: o.fontSize,
      lineHeightFactor: o.lineHeightFactor,
      html2canvas: o.html2canvas,
      fontFaces: o.fontFaces,
      jsPDF: o.jsPDF,
      scrollX: o.scrollX,
      scrollY: o.scrollY,
    );
    final PageSize? current = state.pageSize;
    if (current != null) {
      setPageSize(
          pageWidth: current.width, pageHeight: current.height, k: current.k);
    }
    return this;
  }

  /// Define a origem: string HTML, `Element` (Web), `CanvasElement` ou
  /// `ImageElement`. [type] força `string`, `element`, `canvas` ou `img`.
  ///
  /// Na VM apenas strings são aceitas (renderização textual).
  HtmlWorker from(dynamic source, [String? type]) {
    final String resolvedType = type ??
        (source is String
            ? 'string'
            : dom.isDomCanvas(source)
                ? 'canvas'
                : dom.isDomImage(source)
                    ? 'img'
                    : dom.isDomElement(source)
                        ? 'element'
                        : 'unknown');
    switch (resolvedType) {
      case 'string':
        if (source is! String) {
          throw ArgumentError.value(source, 'source', 'Expected a String.');
        }
        state.sourceHtml = source;
        if (dom.isDomAvailable) _srcElement = dom.createElementFromHtml(source);
        break;
      case 'element':
        _srcElement = source as Object;
        break;
      case 'canvas':
        _canvas = source as Object;
        break;
      case 'img':
        _img = source as Object;
        break;
      default:
        throw ArgumentError.value(source, 'source',
            'Unknown source type: expected an HTML string or a DOM element.');
    }
    state.updateProgress(0.2, 'source');
    return this;
  }

  /// Define o tamanho da página.
  void setPageSize({
    required double pageWidth,
    required double pageHeight,
    required double k,
  }) {
    state.pageSize = calculatePageSize(
      width: pageWidth,
      height: pageHeight,
      k: k,
      margin: state.options.margin,
    );
  }

  /// Verifica se há margens configuradas.
  bool get hasMargins {
    final m = state.options.margin;
    return m[0] > 0 || m[1] > 0 || m[2] > 0 || m[3] > 0;
  }

  /// Calcula a escala para a conversão (`width / windowWidth`).
  double calculateScale() => state.options.scale;

  /// Whether the DOM (html2canvas) path is used for the current source.
  bool get usesDomRenderer => dom.isDomAvailable && _srcElement != null;

  /// Converte a origem HTML para linhas textuais renderizáveis.
  List<HtmlTextLine> toTextLines() {
    final source = state.sourceHtml;
    if (source == null) {
      throw StateError('Cannot render HTML before calling from().');
    }
    state.lines =
        parseHtmlTextLines(source, baseFontSize: state.options.fontSize);
    state.updateProgress(0.3, 'text');
    return state.lines;
  }

  /// Renderiza a origem HTML no PDF usando texto e paginação básica
  /// (fallback síncrono, sem DOM) e chama `callback`.
  dynamic toPdf() {
    _renderText();
    state.options.callback?.call(pdf);
    return pdf;
  }

  void _renderText() {
    final lines = state.lines.isEmpty ? toTextLines() : state.lines;
    final options = state.options.withNormalizedMargin();
    state.options = options;

    final double pageWidth =
        _callPdfNumber('getPageWidth', fallback: options.width ?? 595.28);
    final double pageHeight = _callPdfNumber('getPageHeight', fallback: 841.89);
    final PageSize pageSize = state.pageSize ??
        calculatePageSize(
            width: pageWidth, height: pageHeight, k: 1, margin: options.margin);
    state.pageSize = pageSize;

    // In html.js `width` only matters with `windowWidth` (it sets the
    // html2canvas scale); the textual renderer also uses it alone as the
    // text width, which is what the caller asked for.
    final double usableWidth = options.width ?? pageSize.inner.width;
    final double left = options.x + options.margin[3];
    final double top = options.y + options.margin[0];
    final double bottom = pageHeight - options.margin[2];
    double cursorY = top;

    for (final line in lines) {
      cursorY += line.spacingBefore;
      final wrapped = wrapHtmlTextLine(line, usableWidth);
      for (final wrappedLine in wrapped) {
        final double lineHeight =
            wrappedLine.fontSize * options.lineHeightFactor;
        if (options.autoPaging != false && cursorY + lineHeight > bottom) {
          _callPdf('addPage', const <dynamic>[]);
          cursorY = top;
        }
        _callPdf('setFontSize', <dynamic>[wrappedLine.fontSize]);
        _callPdf('text',
            <dynamic>[wrappedLine.text, left + wrappedLine.indent, cursorY]);
        cursorY += lineHeight;
      }
      cursorY += line.spacingAfter;
    }

    state.updateProgress(0.5, 'pdf');
    _resultPdf = pdf;
  }

  /// Port of `Worker.toContainer`: clones the source element into an
  /// off-screen overlay of width `windowWidth` (Web only).
  Future<HtmlWorker> toContainer() async {
    final Object? src = _srcElement;
    if (src == null || !dom.isDomAvailable) {
      throw StateError('Cannot duplicate - no source HTML.');
    }
    if (state.pageSize == null) _setPageSizeFromPdf();
    final HtmlToPdfOptions options = state.options;
    _container = dom.createWorkerContainer(
      src,
      width: options.width,
      windowWidth: options.windowWidth,
      backgroundColor: options.backgroundColor,
    );
    state.updateProgress(0.1, 'container');
    return this;
  }

  /// Port of `Worker.toContext2d`: renders the container with html2canvas
  /// into `pdf.context2d` (Web only).
  Future<HtmlWorker> toContext2d() async {
    if (_container == null || !_container!.isAttached) await toContainer();
    final dom.WorkerContainer container = _container!;
    final HtmlToPdfOptions options = state.options;
    final dynamic doc = targetPdf;
    final Context2D ctx = doc.context2d as Context2D;

    final Html2CanvasOptions h2c =
        html2canvasOptions(containerHeight: container.height);

    ctx.autoPaging = options.autoPaging ?? true;
    ctx.posX = options.x;
    ctx.posY = options.y;
    ctx.margin = options.margin;
    final List<NormalizedFontFace>? fontFaces =
        options.fontFaces?.map(normalizeFontFace).toList();
    ctx.fontFaces = fontFaces;
    if (fontFaces != null) await _registerFontFaces(doc, fontFaces);

    ctx.save(true);
    try {
      await dom.html2canvas(container.container, ctx, h2c);
    } finally {
      ctx.restore(true);
      h2c.onrendered?.call(null);
      container.remove();
    }
    state.updateProgress(0.5, 'context2d');
    _resultPdf = doc;
    return this;
  }

  /// Options passed to html2canvas by [toContext2d] (html.js
  /// `Object.assign({scale, scrollX, scrollY, ...}, opt.html2canvas)`): the
  /// user-provided `html2canvas` values win, so `width`/`windowWidth` never
  /// overwrite an explicit `html2canvas.scale`.
  Html2CanvasOptions html2canvasOptions({double? containerHeight}) {
    final HtmlToPdfOptions options = state.options;
    final Html2CanvasOptions base =
        options.html2canvas ?? jsPdfDefaultHtml2CanvasOptions;
    final double? windowHeight =
        base.windowHeight == null || base.windowHeight == 0
            ? containerHeight
            : base.windowHeight;
    return base.copyWith(
      scale: base.scale ?? options.scale,
      scrollX: base.scrollX ?? options.scrollX ?? 0,
      scrollY: base.scrollY ?? options.scrollY ?? 0,
      windowHeight: windowHeight,
    );
  }

  Future<void> _registerFontFaces(
      dynamic doc, List<NormalizedFontFace> fontFaces) async {
    for (final NormalizedFontFace font in fontFaces) {
      FontFaceSrc? src;
      for (final FontFaceSrc candidate in font.src) {
        if (candidate.format == 'truetype') {
          src = candidate;
          break;
        }
      }
      if (src == null) continue;
      try {
        bool exists = false;
        try {
          exists = doc.existsFileInVFS(src.url) as bool;
        } catch (_) {
          exists = false;
        }
        if (!exists) {
          final String? data =
              await pdfLoadFileAsync(src.url, allowFsRead: allowFsReadOf(doc));
          if (data == null) continue;
          doc.addFileToVFS(src.url, data);
        }
        doc.addFont(src.url, font.fontRef.name, fontStyle: font.fontRef.style);
      } catch (_) {
        // Font could not be loaded/registered: rendering falls back.
      }
    }
  }

  void _setPageSizeFromPdf() {
    final double width = _callPdfNumber('getPageWidth', fallback: 595.28);
    final double height = _callPdfNumber('getPageHeight', fallback: 841.89);
    double k = 1;
    try {
      final dynamic factor = targetPdf.scaleFactor;
      if (factor is num) k = factor.toDouble();
    } catch (_) {
      k = 1;
    }
    setPageSize(pageWidth: width, pageHeight: height, k: k);
  }

  /// Port of `Worker.toPdf`: DOM rendering on the Web (html2canvas into
  /// `context2d`), textual fallback otherwise. Does not call `callback`.
  Future<dynamic> toPdfAsync() async {
    if (usesDomRenderer) {
      await toContext2d();
    } else {
      _renderText();
    }
    return _resultPdf ?? targetPdf;
  }

  /// Port of `Worker.toCanvas` — not available: the html2canvas port paints
  /// into the PDF `Context2D`, not into an HTML canvas.
  Future<HtmlWorker> toCanvas() => Future<HtmlWorker>.error(UnsupportedError(
      'toCanvas is not supported: html() renders into doc.context2d.'));

  /// Port of `Worker.toImg` — not available (see [toCanvas]).
  Future<HtmlWorker> toImg() => Future<HtmlWorker>.error(UnsupportedError(
      'toImg is not supported: html() renders into doc.context2d.'));

  /// Port of `Worker.to(target)`.
  Future<dynamic> to(String target) {
    switch (target) {
      case 'container':
        return toContainer();
      case 'canvas':
        return toCanvas();
      case 'img':
        return toImg();
      case 'pdf':
        return toPdfAsync();
    }
    return Future<dynamic>.error(ArgumentError.value(target, 'target'));
  }

  /// Port of `Worker.doCallback`: renders (if needed) and calls `callback`.
  Future<dynamic> doCallback() async {
    final dynamic result = _resultPdf ?? await toPdfAsync();
    state.options.callback?.call(result);
    return result;
  }

  /// Port of `Worker.outputPdf`: renders (if needed) and returns
  /// `pdf.output(type)`.
  Future<dynamic> outputPdf([String? type]) async {
    final dynamic result = _resultPdf ?? await toPdfAsync();
    return Function.apply(result.output, <dynamic>[if (type != null) type]);
  }

  /// Port of `Worker.save`: renders (if needed) and saves the PDF.
  Future<dynamic> saveAsync([String? filename]) async {
    final dynamic result = _resultPdf ?? await toPdfAsync();
    return Function.apply(
        result.save, <dynamic>[filename ?? state.options.filename]);
  }

  /// Executa o fluxo completo: from() deve ter sido chamado antes.
  dynamic save() {
    toPdf();
    return _callPdf('save', <dynamic>[state.options.filename]);
  }

  dynamic _callPdf(String method, List<dynamic> positional) {
    try {
      switch (method) {
        case 'addPage':
          return Function.apply(pdf.addPage, positional);
        case 'setFontSize':
          return Function.apply(pdf.setFontSize, positional);
        case 'text':
          return Function.apply(pdf.text, positional);
        case 'save':
          return Function.apply(pdf.save, positional);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  double _callPdfNumber(String method, {required double fallback}) {
    try {
      dynamic result;
      switch (method) {
        case 'getPageWidth':
          result = Function.apply(pdf.getPageWidth, const <dynamic>[]);
          break;
        case 'getPageHeight':
          result = Function.apply(pdf.getPageHeight, const <dynamic>[]);
          break;
      }
      if (result is num) return result.toDouble();
    } catch (_) {
      return fallback;
    }
    return fallback;
  }
}

/// API direta semelhante ao plugin JS: renderiza [source] no [pdf] com o
/// renderizador textual (síncrono; funciona na VM e na Web).
dynamic html(dynamic pdf, String source,
    {HtmlToPdfOptions options = const HtmlToPdfOptions()}) {
  return HtmlWorker(pdf: pdf).set(options).from(source).toPdf();
}

/// Port of `jsPDF.html(src, options)`: renders [source] (HTML string or DOM
/// element) into [pdf] and completes after `options.callback` ran.
///
/// On the Web the html2canvas port paints into `pdf.context2d`; without a
/// DOM (VM) strings fall back to the textual renderer.
Future<dynamic> htmlAsync(dynamic pdf, Object source,
    {HtmlToPdfOptions options = const HtmlToPdfOptions()}) {
  return HtmlWorker(pdf: pdf).set(options).from(source).doCallback();
}

/// Creates a worker for promise-style use (jsPDF `options.worker: true`).
HtmlWorker htmlWorker(dynamic pdf,
        {HtmlToPdfOptions options = const HtmlToPdfOptions()}) =>
    HtmlWorker(pdf: pdf).set(options);

/// `html()` available directly on [JsPdf] (jsPDF API).
extension JsPdfHtml on JsPdf {
  /// Renders [source] (HTML string or, on the Web, a DOM element) into this
  /// document. See [htmlAsync].
  Future<JsPdf> html(Object source,
      [HtmlToPdfOptions options = const HtmlToPdfOptions()]) async {
    await htmlAsync(this, source, options: options);
    return this;
  }

  /// Returns an [HtmlWorker] bound to this document.
  HtmlWorker htmlWorker(
          [HtmlToPdfOptions options = const HtmlToPdfOptions()]) =>
      HtmlWorker(pdf: this).set(options);
}

/// Extrai linhas textuais de um HTML simples sem usar DOM.
List<HtmlTextLine> parseHtmlTextLines(String html, {double baseFontSize = 12}) {
  final String sanitized = html
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
      .replaceAll(
          RegExp(r'<script\b[^>]*>.*?</script>',
              caseSensitive: false, dotAll: true),
          '')
      .replaceAll(
          RegExp(r'<style\b[^>]*>.*?</style>',
              caseSensitive: false, dotAll: true),
          '');

  final List<HtmlTextLine> lines = <HtmlTextLine>[];
  final StringBuffer buffer = StringBuffer();
  final List<_ListContext> lists = <_ListContext>[];
  double currentFontSize = baseFontSize;
  double spacingBefore = 0;
  double spacingAfter = 0;
  double currentIndent = 0;

  void flush() {
    final text = _normalizeWhitespace(buffer.toString());
    buffer.clear();
    if (text.isEmpty) return;
    lines.add(HtmlTextLine(
      text: text,
      fontSize: currentFontSize,
      spacingBefore: spacingBefore,
      spacingAfter: spacingAfter,
      indent: currentIndent,
    ));
    currentFontSize = baseFontSize;
    spacingBefore = 0;
    spacingAfter = 0;
    currentIndent = lists.length * 12.0;
  }

  final tokenRegex = RegExp(r'<[^>]+>|[^<]+', dotAll: true);
  for (final match in tokenRegex.allMatches(sanitized)) {
    final token = match.group(0)!;
    if (token.startsWith('<')) {
      final tag = _tagName(token);
      final closing = RegExp(r'^\s*</').hasMatch(token);
      final selfClosing = token.endsWith('/>');

      if (!closing) {
        if (_blockTags.contains(tag)) {
          flush();
          currentFontSize = _fontSizeForTag(tag, baseFontSize);
          spacingBefore = _spacingBeforeForTag(tag, baseFontSize);
          spacingAfter = _spacingAfterForTag(tag, baseFontSize);
        } else if (tag == 'br') {
          flush();
        } else if (tag == 'ul') {
          flush();
          lists.add(_ListContext(ordered: false));
          currentIndent = lists.length * 12.0;
        } else if (tag == 'ol') {
          flush();
          lists.add(_ListContext(ordered: true));
          currentIndent = lists.length * 12.0;
        } else if (tag == 'li') {
          flush();
          final list =
              lists.isNotEmpty ? lists.last : _ListContext(ordered: false);
          final prefix = list.ordered ? '${++list.index}. ' : '- ';
          buffer.write(prefix);
          currentIndent = lists.length * 12.0;
        }
        if (selfClosing && _blockTags.contains(tag)) flush();
      } else {
        if (_blockTags.contains(tag) || tag == 'li') {
          flush();
        } else if ((tag == 'ul' || tag == 'ol') && lists.isNotEmpty) {
          flush();
          lists.removeLast();
          currentIndent = lists.length * 12.0;
        }
      }
      continue;
    }

    final text = decodeHtmlEntities(token);
    if (text.trim().isEmpty) {
      if (buffer.isNotEmpty) buffer.write(' ');
    } else {
      buffer.write(text);
    }
  }
  flush();
  return lines;
}

/// Quebra uma linha extraída do HTML em linhas menores usando largura estimada.
List<HtmlTextLine> wrapHtmlTextLine(HtmlTextLine line, double maxWidth) {
  final double avgCharWidth = line.fontSize * 0.5;
  final int maxChars = (maxWidth / avgCharWidth).floor().clamp(1, 1000000);
  if (line.text.length <= maxChars) return <HtmlTextLine>[line];

  final List<HtmlTextLine> wrapped = <HtmlTextLine>[];
  final words = line.text.split(RegExp(r'\s+'));
  final StringBuffer current = StringBuffer();
  for (final word in words) {
    final nextLength =
        current.isEmpty ? word.length : current.length + 1 + word.length;
    if (nextLength > maxChars && current.isNotEmpty) {
      wrapped.add(HtmlTextLine(
          text: current.toString(),
          fontSize: line.fontSize,
          indent: line.indent));
      current.clear();
    }
    if (current.isNotEmpty) current.write(' ');
    current.write(word);
  }
  if (current.isNotEmpty) {
    wrapped.add(HtmlTextLine(
        text: current.toString(),
        fontSize: line.fontSize,
        indent: line.indent));
  }
  if (wrapped.isNotEmpty) {
    wrapped[0] = HtmlTextLine(
      text: wrapped[0].text,
      fontSize: wrapped[0].fontSize,
      spacingBefore: line.spacingBefore,
      indent: wrapped[0].indent,
    );
    final last = wrapped.length - 1;
    wrapped[last] = HtmlTextLine(
      text: wrapped[last].text,
      fontSize: wrapped[last].fontSize,
      spacingAfter: line.spacingAfter,
      indent: wrapped[last].indent,
    );
  }
  return wrapped;
}

String decodeHtmlEntities(String value) {
  return value.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
      (match) {
    final entity = match.group(1)!;
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      return String.fromCharCode(int.parse(entity.substring(2), radix: 16));
    }
    if (entity.startsWith('#')) {
      return String.fromCharCode(int.parse(entity.substring(1)));
    }
    return _namedEntities[entity] ?? match.group(0)!;
  });
}

const Set<String> _blockTags = <String>{
  'address',
  'article',
  'aside',
  'blockquote',
  'div',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'main',
  'p',
  'pre',
  'section',
  'table',
  'tr',
};

const Map<String, String> _namedEntities = <String, String>{
  'amp': '&',
  'apos': "'",
  'gt': '>',
  'lt': '<',
  'nbsp': ' ',
  'quot': '"',
};

String _tagName(String tag) {
  final match = RegExp(r'^\s*</?\s*([a-zA-Z0-9]+)').firstMatch(tag);
  return match?.group(1)?.toLowerCase() ?? '';
}

String _normalizeWhitespace(String value) =>
    value.replaceAll(RegExp(r'\s+'), ' ').trim();

double _fontSizeForTag(String tag, double base) {
  switch (tag) {
    case 'h1':
      return base * 2.0;
    case 'h2':
      return base * 1.5;
    case 'h3':
      return base * 1.25;
    case 'h4':
      return base * 1.1;
    case 'h5':
      return base;
    case 'h6':
      return base * 0.9;
    default:
      return base;
  }
}

double _spacingBeforeForTag(String tag, double base) =>
    tag.startsWith('h') ? base * 0.4 : 0;

double _spacingAfterForTag(String tag, double base) {
  if (tag.startsWith('h')) return base * 0.3;
  if (tag == 'p' || tag == 'blockquote') return base * 0.4;
  return 0;
}

class _ListContext {
  final bool ordered;
  int index = 0;

  _ListContext({required this.ordered});
}
