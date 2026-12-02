import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'color.dart';
import 'fonts.dart';

import 'gstate.dart';
import 'matrix.dart';
import 'modules/context2d.dart';
import 'modules/addimage.dart';
import 'modules/jpeg_support.dart';
import 'modules/outline.dart';
import 'modules/png_support.dart';
import 'modules/split_text_to_size.dart';
import 'modules/standard_fonts_metrics.dart';
import 'modules/utf8.dart';
import 'modules/setlanguage.dart';
import 'modules/filters.dart';
import 'modules/rgba_support.dart';
import 'modules/bmp_support.dart';
import 'modules/gif_support.dart';
import 'modules/webp_support.dart';
import 'modules/arabic.dart';
import 'libs/bidi_engine.dart';
import 'modules/canvas.dart';
import 'modules/xmp_metadata.dart';
import 'page_formats.dart';
import 'pattern.dart';
import 'platform/browser_platform.dart' as browser;
import 'platform/file_loading.dart' as file_loading;
import 'pdf_document.dart';
import 'pdf_security.dart';
import 'pubsub.dart';
import 'utils.dart';
import 'libs/ttffont.dart';

/// Opções de configuração do documento JsPdf.
class JsPdfOptions {
  /// Orientação: 'portrait'/'p' ou 'landscape'/'l'.
  final String orientation;

  /// Unidade de medida: 'pt', 'mm', 'cm', 'in', 'px', 'pc', 'em', 'ex'.
  final String unit;

  /// Formato da página: nome (ex: 'a4') ou dimensões [largura, altura].
  final dynamic format;

  /// Compressão (FlateEncode) dos streams.
  final bool compress;

  /// Stream filters applied to every stream (jsPDF `options.filters`, e.g.
  /// `['ASCIIHexEncode']`); defaults to `['FlateEncode']` when [compress]
  /// is `true`, otherwise none.
  final List<String>? filters;

  /// Precisão de posições de elementos.
  final int? precision;

  /// Precisão de floats.
  final dynamic floatPrecision;

  /// Unidade do usuário (não confundir com unit base).
  final double userUnit;

  /// Apenas incluir fontes usadas.
  final bool putOnlyUsedFonts;

  /// Operação de path padrão.
  final String defaultPathOperation;

  /// Tamanho da fonte inicial.
  final double fontSize;

  /// Right-to-left.
  final bool r2l;

  /// Hotfixes habilitados (ex: `'px_scaling'`).
  final List<String> hotfixes;

  /// Configuração opcional de criptografia PDF Standard Security R2.
  final PdfEncryptionOptions? encryption;

  /// Fator de altura de linha inicial (padrão 1.15, como `lineHeight` do
  /// jsPDF).
  final double? lineHeight;

  /// Espaçamento entre caracteres inicial (`charSpace` do jsPDF).
  final double? charSpace;

  /// Initial line width (jsPDF `options.lineWidth`, default 0.200025).
  final double? lineWidth;

  const JsPdfOptions({
    this.orientation = 'portrait',
    this.unit = 'mm',
    this.format = 'a4',
    this.compress = false,
    this.filters,
    this.precision,
    this.floatPrecision = 16,
    this.userUnit = 1.0,
    this.putOnlyUsedFonts = false,
    this.defaultPathOperation = 'S',
    this.fontSize = 16,
    this.r2l = false,
    this.hotfixes = const [],
    this.encryption,
    this.lineHeight,
    this.charSpace,
    this.lineWidth,
  });
}

/// Modo da API (compatível ou avançado).
enum ApiMode { compat, advanced }

/// Dimensões de um texto (ver [JsPdf.getTextDimensions]).
class TextDimensions {
  /// Largura, em unidades do documento.
  final double w;

  /// Altura, em unidades do documento.
  final double h;

  const TextDimensions(this.w, this.h);

  @override
  String toString() => 'TextDimensions(w: $w, h: $h)';
}

/// Informações de uma página (ver [JsPdf.getPageInfo]).
class PageInfo {
  /// Número do objeto PDF da página (válido durante/após a montagem).
  final int objId;

  /// Número da página (1-based).
  final int pageNumber;

  /// Contexto interno da página.
  final PageContext pageContext;

  const PageInfo({
    required this.objId,
    required this.pageNumber,
    required this.pageContext,
  });
}

/// Tamanho da página atual em unidades do documento (`internal.pageSize`
/// do jsPDF; ver [JsPdf.pageSize]).
class PdfPageSize {
  final JsPdf _pdf;

  PdfPageSize._(this._pdf);

  /// Largura da página atual.
  double getWidth() => _pdf.getPageWidth();

  /// Altura da página atual.
  double getHeight() => _pdf.getPageHeight();

  /// Define a largura da página atual.
  void setWidth(double value) =>
      _pdf.setPageWidth(_pdf.internal.currentPage, value);

  /// Define a altura da página atual.
  void setHeight(double value) =>
      _pdf.setPageHeight(_pdf.internal.currentPage, value);

  /// Largura da página atual.
  double get width => getWidth();
  set width(double value) => setWidth(value);

  /// Altura da página atual.
  double get height => getHeight();
  set height(double value) => setHeight(value);
}

/// Geometria de um form XObject (ver [JsPdf.getFormObject]).
class FormObjectInfo {
  /// Origem horizontal da BBox.
  final double x;

  /// Origem vertical da BBox.
  final double y;

  /// Largura da BBox.
  final double width;

  /// Altura da BBox.
  final double height;

  /// Matriz do form XObject.
  final PdfMatrix matrix;

  const FormObjectInfo({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.matrix,
  });
}

/// Form XObject gravado entre `beginFormObject`/`endFormObject`.
class _FormObject {
  final String id;
  final double x;
  final double y;
  final double width;
  final double height;
  final PdfMatrix matrix;
  final List<String> content;
  int objectNumber = -1;

  _FormObject({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.matrix,
    required this.content,
  });
}

/// Quadro da pilha de destinos de renderização (form objects/tiling).
class _RenderTargetFrame {
  final PdfRenderTargetState state;
  final double x;
  final double y;
  final double width;
  final double height;
  final PdfMatrix matrix;

  const _RenderTargetFrame({
    required this.state,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.matrix,
  });
}

/// Par de objetos de um dicionário de recursos adiado (tiling patterns).
class _DeferredResourceDictionary {
  final int resourcesOid;
  final int objectOid;

  const _DeferredResourceDictionary(this.resourcesOid, this.objectOid);
}

/// Gerador de documentos PDF para Dart/Web.
///
/// Porte completo do jsPDF para Dart, compilando na Web e na Dart VM.
/// Oferece API fluente para criação de PDFs no navegador.
///
/// Exemplo de uso:
/// ```dart
/// final pdf = JsPdf();
/// pdf.text('Hello World!', 10, 10);
/// pdf.save('test.pdf');
/// ```
/// A plugin event subscribed by every new [JsPdf] (see [JsPdf.apiEvents]).
class JsPdfApiEvent {
  /// Event topic (e.g. `'addFonts'`, `'addPage'`, `'postPutResources'`).
  final String topic;

  /// Called with the document (jsPDF's `this`) and the event arguments.
  final void Function(JsPdf doc, List<dynamic> args) handler;

  /// Unsubscribe after the first call (jsPDF's `[callback, true]`).
  final bool once;

  const JsPdfApiEvent(this.topic, this.handler, {this.once = false});
}

final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');

class JsPdf {
  /// jsPDF `jsPDF.version`.
  static const String version = jsPdfVersion;

  /// jsPDF `jsPDF.API.events`: events subscribed by every document created
  /// afterwards (the last added is subscribed first, as in jsPDF).
  ///
  /// The `addFonts` event is published while the standard fonts are set
  /// up, so fonts can be registered once for every new document:
  ///
  /// ```dart
  /// JsPdf.apiEvents.add(JsPdfApiEvent('addFonts', (JsPdf doc, _) {
  ///   doc
  ///     ..addFileToVFS('calibri.ttf', calibriBase64)
  ///     ..addFont('calibri.ttf', 'Calibri');
  /// }));
  /// ```
  static final List<JsPdfApiEvent> apiEvents = <JsPdfApiEvent>[];

  /// Mapeamento de nomes de estilos de terminação/junção de linha para os
  /// códigos PDF (`API.CapJoinStyles` do jsPDF).
  static const Map<Object, int> capJoinStyles = <Object, int>{
    0: 0,
    'butt': 0,
    'but': 0,
    'miter': 0,
    1: 1,
    'round': 1,
    'rounded': 1,
    'circle': 1,
    2: 2,
    'projecting': 2,
    'project': 2,
    'square': 2,
    'bevel': 2,
  };

  /// Estilos de path aceitos por [rect], [lines], [ellipse] etc.
  ///
  /// `null` usa a operação padrão (ver [setDefaultPathOperation]); a string
  /// vazia `''` equivale ao `null` do jsPDF (o path é construído mas não é
  /// pintado — útil antes de [clip]).
  static const List<String?> validStyles = <String?>[
    null,
    '',
    'S',
    'D',
    'F',
    'DF',
    'FD',
    'f',
    'f*',
    'B',
    'B*',
    'n',
  ];

  late final PdfDocumentBuilder _doc;
  late final PubSub _events;
  late final Context2D _context2d;
  late final PdfCanvas _canvas;
  late final String Function(num) _hpf;

  // --- State ---
  String _pdfVersion = '1.3';
  ApiMode _apiMode = ApiMode.compat;
  String _defaultPathOperation = 'S';
  int? _precision;
  late double _scaleFactor;
  late double _userUnit;
  late bool _putOnlyUsedFonts;
  late bool _r2l;
  late List<String> _hotfixes;
  String _orientation = 'p';
  List<double> _format = <double>[595.28, 841.89];

  // XMP Metadata
  XmpMetadataConfig? _xmpMetadata;

  // Font state
  final Map<String, PdfFont> _fonts = {};
  final Map<String, Map<String, String>> _fontmap = {};
  final Map<String, String> _vfs = {};
  String _activeFontKey = '';
  double _activeFontSize = 16;

  // Color state
  String _textColor = '0 g';
  String _drawColor = '0 G';
  String _fillColor = '0 g';

  // Graphics state
  double _lineWidth = 0.200025;
  int _lineCapId = 0;
  int _lineJoinId = 0;
  double _lineHeightFactor = 1.15;
  double? _activeCharSpace;

  final Map<String, GState> _gStates = {};
  final Map<String, String> _gStatesMap = {};
  GState? _activeGState;

  // Patterns
  final Map<String, PdfPattern> _patterns = <String, PdfPattern>{};
  final Map<String, String> _patternMap = <String, String>{};

  // Form XObjects / render targets
  final Map<String, _FormObject> _renderTargets = <String, _FormObject>{};
  final Map<String, String> _renderTargetMap = <String, String>{};
  final List<_RenderTargetFrame> _renderTargetStack = <_RenderTargetFrame>[];
  double _pageX = 0;
  double _pageY = 0;
  PdfMatrix _pageMatrix = PdfMatrix();

  // Document properties
  final Map<String, String> _documentProperties = {
    'title': '',
    'subject': '',
    'author': '',
    'keywords': '',
    'creator': '',
  };

  // Display mode
  String? _zoomMode;
  String? _pageMode;
  String? _layoutMode;
  String? _languageCode;

  // Creation date
  late String _creationDate;
  late String _fileId;
  PdfEncryptionOptions? _encryptionOptions;

  // Used fonts tracking
  final Map<String, bool> _usedFonts = {};

  // Graphics state stack
  final List<Map<String, dynamic>> _graphicsStateStack = [];

  // Image resources
  final List<PdfImage> _images = <PdfImage>[];
  final Map<String, PdfImage> _imagesByAlias = <String, PdfImage>{};

  // Extra resources registered by plugins (Pattern, Shading, XObject, ...).
  final Map<String, Map<String, int Function()>> _resourceWriters =
      <String, Map<String, int Function()>>{};
  final Map<String, Map<String, int>> _resourceObjects =
      <String, Map<String, int>>{};

  /// Per-document storage for plugins/modules (replaces the ad-hoc properties
  /// that jsPDF plugins attach to the `jsPDF` instance in JavaScript).
  final Map<String, Object?> pluginData = <String, Object?>{};

  /// Árvore de bookmarks (outline) do documento, emitida como `/Outlines`
  /// no catálogo quando possui itens (equivale a `doc.outline` do jsPDF).
  final PdfOutline outline = PdfOutline();

  /// Gancho opcional de modelagem de texto aplicado antes de medir larguras
  /// em [getStringUnitWidth] (equivale a `API.processArabic` do jsPDF; o
  /// plugin árabe pode atribuí-lo).
  String Function(String text)? processArabic;

  JsPdf([JsPdfOptions? options]) {
    options ??= const JsPdfOptions();

    _userUnit = options.userUnit.abs();
    _putOnlyUsedFonts = options.putOnlyUsedFonts;
    _r2l = options.r2l;
    _hotfixes = List<String>.from(options.hotfixes);
    _encryptionOptions = options.encryption;
    _defaultPathOperation = validStyles.contains(options.defaultPathOperation)
        ? options.defaultPathOperation
        : 'S';
    _precision = options.precision;
    _activeCharSpace = options.charSpace;
    setLineHeightFactor(options.lineHeight);
    // jsPDF: `options.lineWidth || 0.200025`.
    final double? lineWidth = options.lineWidth;
    if (lineWidth != null && lineWidth != 0) _lineWidth = lineWidth;

    final String Function(num) baseHpf = createHpf(options.floatPrecision);
    // Como no jsPDF, `precision` (opções ou setPrecision) tem precedência
    // sobre floatPrecision em roundToPrecision.
    _hpf = (num number) {
      final int? override = _precision;
      if (override != null && override != 0) {
        if (number.isNaN) {
          throw ArgumentError('Invalid argument passed to jsPDF.hpf');
        }
        return roundToPrecision(number, override);
      }
      return baseHpf(number);
    };

    // Configurar unidade e fator de escala
    if (options.unit.toLowerCase() == 'px' && hasHotfix('px_scaling')) {
      _scaleFactor = 72 / 96;
    } else {
      _scaleFactor = getScaleFactor(options.unit);
    }

    // Criar o builder de documento
    _doc = PdfDocumentBuilder(
      pdfVersion: _pdfVersion,
      hpf: _hpf,
      compress: options.compress,
      filters:
          options.filters == null ? null : List<String>.of(options.filters!),
    );
    _events = PubSub();
    _doc.events = _events;
    for (int i = apiEvents.length - 1; i >= 0; i--) {
      final JsPdfApiEvent event = apiEvents[i];
      _events.subscribe(
          event.topic, (List<dynamic> args) => event.handler(this, args),
          once: event.once);
    }
    // Plugins ativos por padrão em todo documento, como no jsPDF.
    installArabicPlugin(this);
    installBidiPlugin(this);
    processArabic = (String text) => ArabicParser.processArabic(text) as String;
    _context2d = Context2D(this);
    _canvas = PdfCanvas()..attachContext(_context2d);

    // Configurar fontes padrão
    _addStandardFonts();
    _activeFontKey = 'F1';
    _activeFontSize = options.fontSize;
    // jsPDF addFonts: plugins (API.events) can add their fonts here.
    _events.publish('addFonts', <dynamic>[
      <String, Object>{'fonts': _fonts, 'dictionary': _fontmap}
    ]);

    // Configurar data e ID
    _creationDate = convertDateToPDFDate(DateTime.now());
    _fileId = normalizeFileId(null);

    _installOutlineHooks();

    // Adicionar primeira página
    _orientation = options.orientation.toLowerCase();
    _addPageInternal(options.format ?? 'a4', null);
    _events.publish('initialized');
  }

  // ==========================================================================
  // PDF Version, modes, helpers
  // ==========================================================================

  String get pdfVersion => _pdfVersion;
  set pdfVersion(String v) {
    _pdfVersion = v;
    _doc.pdfVersion = v;
  }

  /// Contexto Canvas 2D compatível com o plugin `context2d` do jsPDF.
  Context2D get context2d => _context2d;

  /// Alias Dart-style para [context2d].
  Context2D get context2D => _context2d;

  /// Canvas wrapper compatível com o plugin `canvas` do jsPDF.
  ///
  /// Uso: `pdf.canvas.getContext('2d')` retorna o mesmo [Context2D] que
  /// `pdf.context2d`.
  PdfCanvas get canvas => _canvas;

  /// ExtGState ativo na página atual, quando definido por [setGState].
  GState? get activeGState => _activeGState;

  /// Indica se o hotfix [hotfixName] foi habilitado nas opções.
  bool hasHotfix(String hotfixName) => _hotfixes.contains(hotfixName);

  /// Muda para o modo de API "advanced" (coordenadas PDF com matriz de
  /// mudança de base global). Quando [body] é informado, ele é executado e o
  /// modo anterior é restaurado em seguida.
  JsPdf advancedAPI([void Function(JsPdf pdf)? body]) {
    final bool doSwitch = _apiMode == ApiMode.compat;
    if (doSwitch) {
      _switchToAdvancedApi();
    }
    if (body == null) {
      return this;
    }
    body(this);
    if (doSwitch) {
      _switchToCompatApi();
    }
    return this;
  }

  /// Muda para o modo de API "compat" (padrão). Ver [advancedAPI].
  JsPdf compatAPI([void Function(JsPdf pdf)? body]) {
    final bool doSwitch = _apiMode == ApiMode.advanced;
    if (doSwitch) {
      _switchToCompatApi();
    }
    if (body == null) {
      return this;
    }
    body(this);
    if (doSwitch) {
      _switchToAdvancedApi();
    }
    return this;
  }

  /// `true` quando o modo de API atual é "advanced".
  bool isAdvancedAPI() => _apiMode == ApiMode.advanced;

  /// Modo de API atual.
  ApiMode get apiMode => _apiMode;

  void _switchToAdvancedApi() {
    saveGraphicsState();
    _doc.out(
      '${_matrixString(PdfMatrix(_scaleFactor, 0, 0, -_scaleFactor, 0, getPageHeight() * _scaleFactor))} cm',
    );
    setFontSize(getFontSize() / _scaleFactor);
    _defaultPathOperation = 'n';
    _apiMode = ApiMode.advanced;
  }

  void _switchToCompatApi() {
    restoreGraphicsState();
    _defaultPathOperation = 'S';
    _apiMode = ApiMode.compat;
  }

  void _advancedApiModeTrap(String methodName) {
    if (_apiMode != ApiMode.advanced) {
      throw StateError(
        "$methodName is only available in 'advanced' API mode. "
        'You need to call advancedAPI() first.',
      );
    }
  }

  /// Formata [number] com a precisão de floats do documento.
  String hpf(num number) => _hpf(number);

  /// Converte [number] para pontos PDF (multiplica pelo fator de escala no
  /// modo compatível; identidade no modo avançado).
  double scale(num number) {
    if (number.isNaN) {
      throw ArgumentError('Invalid argument passed to jsPDF.scale');
    }
    return _apiMode == ApiMode.compat
        ? number * _scaleFactor
        : number.toDouble();
  }

  /// Define a precisão de posições (`setPrecision` do jsPDF).
  JsPdf setPrecision(int value) {
    _precision = value;
    return this;
  }

  /// Precisão de posições definida por [setPrecision] ou nas opções.
  int? get precision => _precision;

  /// Define se o texto deve ser invertido (right-to-left) por padrão.
  JsPdf setR2L(bool value) {
    _r2l = value;
    return this;
  }

  /// Retorna se o texto é invertido (right-to-left) por padrão.
  bool getR2L() => _r2l;

  // ==========================================================================
  // File ID / creation date
  // ==========================================================================

  /// Define o identificador do arquivo (32 dígitos hexadecimais). Um valor
  /// inválido ou ausente gera um identificador aleatório.
  JsPdf setFileId([String? value]) {
    _fileId = normalizeFileId(value);
    return this;
  }

  /// Retorna o identificador do arquivo.
  String getFileId() => _fileId;

  /// Define a data de criação: [date] pode ser `DateTime`, uma data PDF
  /// (`D:YYYYMMDDHHmmSS+HH'mm'`) ou `null` (agora).
  JsPdf setCreationDate([Object? date]) {
    final RegExp regexPdfCreationDate = RegExp(
      r"^D:(20[0-2][0-9]|203[0-7]|19[7-9][0-9])(0[0-9]|1[0-2])([0-2][0-9]|3[0-1])(0[0-9]|1[0-9]|2[0-3])(0[0-9]|[1-5][0-9])(0[0-9]|[1-5][0-9])(\+0[0-9]|\+1[0-4]|-0[0-9]|-1[0-1])'(0[0-9]|[1-5][0-9])'?$",
    );
    if (date == null) {
      _creationDate = convertDateToPDFDate(DateTime.now());
    } else if (date is DateTime) {
      _creationDate = convertDateToPDFDate(date);
    } else if (date is String && regexPdfCreationDate.hasMatch(date)) {
      _creationDate = date;
    } else {
      throw ArgumentError('Invalid argument passed to jsPDF.setCreationDate');
    }
    return this;
  }

  /// Retorna a data de criação como string PDF; com [type] `'jsDate'`
  /// retorna um `DateTime`.
  Object getCreationDate([String? type]) {
    if (type == 'jsDate') {
      return convertPDFDateToDate(_creationDate);
    }
    return _creationDate;
  }

  // ==========================================================================
  // Font Management
  // ==========================================================================

  void _addStandardFonts() {
    int keyIndex = 1;
    for (final StandardFont sf in standardFonts) {
      final String key = 'F$keyIndex';
      final PdfFont font = PdfFont(
        key: key,
        fontName: sf.fontName,
        fontStyle: sf.fontStyle,
        encoding: sf.encoding,
        postScriptName: sf.postScriptName,
      );
      _fonts[key] = font;

      _fontmap.putIfAbsent(sf.fontName, () => {});
      _fontmap[sf.fontName]![sf.fontStyle] = key;
      // Aliases matching the PostScript capitalization (jsPDF addFonts).
      final List<String> parts = sf.postScriptName.split('-');
      _fontmap.putIfAbsent(parts[0], () => <String, String>{});
      _fontmap[parts[0]]![parts.length > 1 ? parts[1] : ''] = key;

      keyIndex++;
    }
  }

  /// Resolve a chave de fonte para [fontName]/[fontStyle] (padrões: fonte e
  /// estilo ativos). Sem correspondência, usa Times (como o jsPDF), a menos
  /// que [noFallback] seja `true` (retorna `null`).
  String? getFontKey(
      [String? fontName, String? fontStyle, bool noFallback = false]) {
    final PdfFont active = _fonts[_activeFontKey]!;
    final String name = fontName ?? active.fontName;
    final String style = (fontStyle ?? active.fontStyle).toLowerCase();
    final String nameLower = name.toLowerCase();
    String? key = _fontmap[nameLower]?[style] ?? _fontmap[name]?[style];
    if (key == null && !noFallback) {
      key = _fontmap['times']?[style] ?? _fontmap['times']?['normal'] ?? 'F1';
    }
    return key;
  }

  /// Define a fonte ativa.
  ///
  /// [fontName] `null` mantém a família atual; [fontStyle] `null` mantém o
  /// estilo atual. [fontWeight] (ex: `700`, `'bold'`) é combinado com o
  /// estilo como em `combineFontStyleAndFontWeight`.
  JsPdf setFont(String? fontName, {String? fontStyle, dynamic fontWeight}) {
    String? style = fontStyle;
    if (fontWeight != null) {
      style = combineFontStyleAndFontWeight(style ?? 'normal', fontWeight);
    }
    _activeFontKey = getFontKey(fontName, style)!;
    return this;
  }

  /// Retorna a fonte ativa ou, quando informados, a fonte correspondente a
  /// [fontName]/[fontStyle].
  PdfFont getFont([String? fontName, String? fontStyle]) {
    if (fontName == null && fontStyle == null) {
      return _fonts[_activeFontKey]!;
    }
    return _fonts[getFontKey(fontName, fontStyle)]!;
  }

  /// Define o tamanho da fonte em pontos.
  JsPdf setFontSize(double size) {
    if (_apiMode == ApiMode.advanced) {
      _activeFontSize = size / _scaleFactor;
    } else {
      _activeFontSize = size;
    }
    return this;
  }

  /// Retorna o tamanho da fonte atual.
  double getFontSize() {
    if (_apiMode == ApiMode.compat) {
      return _activeFontSize;
    } else {
      return _activeFontSize * _scaleFactor;
    }
  }

  /// Retorna lista de fontes disponíveis.
  Map<String, List<String>> getFontList() {
    final Map<String, List<String>> result = <String, List<String>>{};
    for (final MapEntry<String, Map<String, String>> entry
        in _fontmap.entries) {
      result[entry.key] = entry.value.keys.toList();
    }
    return result;
  }

  /// Define a linguagem do documento PDF, emitida como `/Lang` no catálogo.
  JsPdf setLanguage(String languageCode) {
    if (isValidPdfLanguageCode(languageCode)) {
      _languageCode = languageCode;
    }
    return this;
  }

  /// Adiciona metadados XMP ao documento PDF.
  ///
  /// [metadata] — conteúdo XMP (XML ou valor simples).
  /// [namespaceUriOrRawXml]:
  ///   - `String` → URI do namespace para empacotar o valor como XMP simples.
  ///   - `true` → [metadata] é XML completo e será incluído verbatim.
  ///   - `false` / `null` → [metadata] é escapado e empacotado com
  ///     namespace padrão.
  ///
  /// Chamadas repetidas sobrescrevem os metadados anteriores.
  JsPdf addMetadata(String metadata, [dynamic namespaceUriOrRawXml]) {
    bool rawXml = false;
    String namespaceUri = 'http://jspdf.default.namespaceuri/';

    if (namespaceUriOrRawXml is String) {
      namespaceUri = namespaceUriOrRawXml;
    } else if (namespaceUriOrRawXml is bool) {
      rawXml = namespaceUriOrRawXml;
    }

    _xmpMetadata = XmpMetadataConfig(
      metadata: metadata,
      namespaceUri: namespaceUri,
      rawXml: rawXml,
    );
    return this;
  }

  /// Processa [data] através de uma cadeia de filtros PDF.
  ///
  /// Delega para [processDataByFilters] do módulo `filters.dart`.
  FilterResult applyFilters(String data, List<String> filterChain) {
    return processDataByFilters(data, filterChain);
  }

  /// Adiciona um arquivo ao Virtual File System interno.
  JsPdf addFileToVFS(String filename, String filecontent) {
    _vfs[filename] = filecontent;
    return this;
  }

  /// Retorna um arquivo do Virtual File System interno, ou null.
  String? getFileFromVFS(String filename) => _vfs[filename];

  /// Verifica se um arquivo existe no Virtual File System interno.
  bool existsFileInVFS(String filename) => _vfs.containsKey(filename);

  /// Registra uma fonte TrueType armazenada na vFS.
  JsPdf addFont(
    String postScriptName,
    String fontName, {
    String fontStyle = 'normal',
    String encoding = 'Identity-H',
    dynamic fontWeight,
  }) {
    // jsPDF API.addFont: a fontWeight is combined into the style.
    if (fontWeight != null && fontWeight != 0 && fontWeight != '') {
      fontStyle = combineFontStyleAndFontWeight(fontStyle, fontWeight);
    }
    // jsPDF ttfsupport: a font missing from the vFS is loaded with
    // loadFile(postScriptName) (guarded by allowFsRead on the VM).
    final Object? allowFsRead = pluginData['allowFsRead'];
    final String? file = existsFileInVFS(postScriptName)
        ? getFileFromVFS(postScriptName)
        : file_loading.platformLoadFileSync(postScriptName,
            allowFsRead: allowFsRead is List
                ? allowFsRead.map((Object? e) => '$e').toList()
                : null);
    if (file == null) {
      throw ArgumentError(
        "Font is not stored as string-data in vFS, import fonts or remove declaration doc.addFont('$postScriptName').",
      );
    }

    final List<int> bytes = _decodeFontFile(file);
    final TTFFont ttfFont = TTFFont.open(bytes);
    ttfFont.glyIdsUsed
      ..clear()
      ..add(0);

    // jsPDF keeps the font name as given (getFont() also tries the
    // lower-cased name); it is written as /FontName and /BaseFont.
    final String normalizedName = fontName;
    final String key = 'F${_fonts.length + 1}';
    final PdfFont font = PdfFont(
      key: key,
      fontName: normalizedName,
      fontStyle: fontStyle.toLowerCase(),
      encoding: encoding,
      postScriptName: postScriptName,
    )..metadata['ttf'] = ttfFont;

    _fonts[key] = font;
    _fontmap.putIfAbsent(normalizedName, () => <String, String>{});
    _fontmap[normalizedName]![fontStyle.toLowerCase()] = key;
    _events.publish('addFont', <dynamic>[font]);
    return this;
  }

  // ==========================================================================
  // Text metrics
  // ==========================================================================

  /// Larguras de cada caractere de [text], em frações do tamanho da fonte
  /// (`getCharWidthsArray` do jsPDF).
  ///
  /// Usa as métricas reais das 14 fontes padrão (com kerning) ou as
  /// métricas da fonte TrueType embarcada.
  List<double> getCharWidthsArray(
    String text, {
    PdfFont? font,
    double? fontSize,
    double? charSpace,
    Map<dynamic, dynamic>? widths,
    Map<dynamic, dynamic>? kerning,
    bool doKerning = true,
  }) {
    final PdfFont activeFont = font ?? getFont();
    final double size = fontSize ?? getFontSize();
    final double space = charSpace ?? getCharSpace();
    final TTFFont? ttf = activeFont.metadata['ttf'] as TTFFont?;
    final List<double> output = <double>[];

    if (ttf != null && widths == null) {
      for (int i = 0; i < text.length; i++) {
        final double width =
            ttf.widthOfGlyph(ttf.characterToGlyph(text.codeUnitAt(i))) +
                space * (1000 / size);
        output.add((width.isNaN ? 0 : width) / 1000);
      }
      return output;
    }

    final Map<dynamic, dynamic> w = widths ??
        getFontWidths(activeFont.postScriptName) ??
        const <dynamic, dynamic>{0: 1};
    final Map<dynamic, dynamic> kern = kerning ??
        getFontKerning(activeFont.postScriptName) ??
        const <dynamic, dynamic>{};
    final num widthsFractionOf = (w['fof'] as num?) ?? 1;
    final num kerningFractionOf = (kern['fof'] as num?) ?? 1;
    final num defaultCharWidth = (w[0] as num?) ?? widthsFractionOf;

    int priorCharCode = 0;
    for (int i = 0; i < text.length; i++) {
      final int charCode = text.codeUnitAt(i);
      double kerningValue = 0;
      if (doKerning) {
        final Object? pairs = kern[charCode];
        if (pairs is Map && pairs[priorCharCode] is num) {
          kerningValue = (pairs[priorCharCode] as num) / kerningFractionOf;
        }
      }
      final num charWidth = (w[charCode] as num?) ?? defaultCharWidth;
      output.add(charWidth / widthsFractionOf + kerningValue);
      priorCharCode = charCode;
    }
    return output;
  }

  /// Largura de [text] em frações do tamanho da fonte
  /// (`getStringUnitWidth` do jsPDF). Multiplique pelo tamanho da fonte e
  /// divida por [scaleFactor] para obter unidades do documento.
  double getStringUnitWidth(
    String text, {
    PdfFont? font,
    double? fontSize,
    double? charSpace,
    bool doKerning = true,
  }) {
    final double size = fontSize ?? getFontSize();
    final PdfFont activeFont = font ?? getFont();
    final double space = charSpace ?? getCharSpace();
    final String shaped = processArabic != null ? processArabic!(text) : text;
    final TTFFont? ttf = activeFont.metadata['ttf'] as TTFFont?;
    if (ttf != null) {
      return ttf.widthOfString(shaped, size, space) / size;
    }
    return getCharWidthsArray(
      shaped,
      font: activeFont,
      fontSize: size,
      charSpace: space,
      doKerning: doKerning,
    ).fold<double>(0, (double sum, double value) => sum + value);
  }

  /// Largura de [text] em unidades do documento, com a fonte e o tamanho
  /// atuais (`getTextWidth` do jsPDF).
  double getTextWidth(String text) {
    final double fontSize = getFontSize();
    return getStringUnitWidth(text) * fontSize / _scaleFactor;
  }

  /// Dimensões de [text] (String, número ou lista de linhas) em unidades do
  /// documento (`getTextDimensions` do jsPDF).
  TextDimensions getTextDimensions(
    dynamic text, {
    double? fontSize,
    PdfFont? font,
    double? scaleFactor,
    double? maxWidth,
  }) {
    final double size = fontSize ?? getFontSize();
    final PdfFont activeFont = font ?? getFont();
    final double k = scaleFactor ?? _scaleFactor;
    List<String> lines;
    if (text is num) {
      lines = <String>[text.toString()];
    } else if (text is String) {
      lines = <String>[text];
    } else if (text is List) {
      lines = text.map((dynamic e) => e.toString()).toList();
    } else {
      throw ArgumentError(
        'getTextDimensions expects text-parameter to be of type String or '
        'type Number or an Array of Strings.',
      );
    }
    if (maxWidth != null && maxWidth > 0) {
      lines = <String>[
        for (final String line in lines) ...splitTextToSize(line, maxWidth),
      ];
    }

    double width = 0;
    for (final String line in lines) {
      final double tempWidth =
          getStringUnitWidth(line, font: activeFont) * size;
      if (width < tempWidth) {
        width = tempWidth;
      }
    }
    final int amountOfLines = width != 0 ? lines.length : 0;
    final double height = math.max(
      (amountOfLines * size * _lineHeightFactor -
              size * (_lineHeightFactor - 1)) /
          k,
      0,
    );
    return TextDimensions(width / k, height);
  }

  /// Retorna métricas Canvas-like para o texto no contexto 2D.
  Map<String, double> measureTextMetrics(
    String text,
    String fontName,
    String fontStyle,
    double fontSize,
  ) {
    final PdfFont font = _resolveFont(fontName, fontStyle);
    final TTFFont? ttfFont = font.metadata['ttf'] as TTFFont?;
    final double width =
        getStringUnitWidth(text, font: font, fontSize: fontSize) * fontSize;
    double ascent;
    double descent;

    if (ttfFont != null) {
      ascent = ttfFont.ascender / 1000 * fontSize;
      descent = ttfFont.decender.abs() / 1000 * fontSize;
    } else {
      ascent = fontSize * 0.8;
      descent = fontSize * 0.2;
    }

    return <String, double>{
      'width': width / _scaleFactor,
      'actualBoundingBoxAscent': ascent / _scaleFactor,
      'actualBoundingBoxDescent': descent / _scaleFactor,
      'fontBoundingBoxAscent': ascent / _scaleFactor,
      'fontBoundingBoxDescent': descent / _scaleFactor,
    };
  }

  PdfFont _resolveFont(String fontName, String fontStyle) {
    final String nameLower = fontName.toLowerCase();
    final String styleLower = fontStyle.toLowerCase();
    final String? key = _fontmap[nameLower]?[styleLower] ??
        _fontmap[nameLower]?['normal'] ??
        _fontmap[fontName]?[styleLower] ??
        _fontmap[fontName]?['normal'];
    return _fonts[key ?? _activeFontKey] ?? getFont();
  }

  // ==========================================================================
  // Colors
  // ==========================================================================

  /// Define a cor do texto (cinza, RGB, CMYK ou string de cor).
  JsPdf setTextColor(dynamic ch1, [dynamic ch2, dynamic ch3, dynamic ch4]) {
    _textColor = encodeColorString(
      ColorOptions(
        ch1: ch1,
        ch2: ch2,
        ch3: ch3,
        ch4: ch4,
        pdfColorType: 'text',
        precision: 3,
      ),
    );
    return this;
  }

  /// Retorna a cor do texto como `#rrggbb`.
  String getTextColor() => decodeColorString(_textColor);

  /// Define a cor do traçado (cinza, RGB, CMYK ou string de cor).
  JsPdf setDrawColor(dynamic ch1, [dynamic ch2, dynamic ch3, dynamic ch4]) {
    _drawColor = encodeColorString(
      ColorOptions(
        ch1: ch1,
        ch2: ch2,
        ch3: ch3,
        ch4: ch4,
        pdfColorType: 'draw',
        precision: 2,
      ),
    );
    _doc.out(_drawColor);
    return this;
  }

  /// Retorna a cor de traçado como `#rrggbb`.
  String getDrawColor() => decodeColorString(_drawColor);

  /// Alias de [setDrawColor] (`setStrokeColor` interno do jsPDF).
  JsPdf setStrokeColor(dynamic ch1, [dynamic ch2, dynamic ch3, dynamic ch4]) =>
      setDrawColor(ch1, ch2, ch3, ch4);

  /// Alias de [getDrawColor] (`getStrokeColor` interno do jsPDF).
  String getStrokeColor() => getDrawColor();

  /// Define a cor de preenchimento (cinza, RGB, CMYK ou string de cor).
  JsPdf setFillColor(dynamic ch1, [dynamic ch2, dynamic ch3, dynamic ch4]) {
    _fillColor = encodeColorString(
      ColorOptions(
        ch1: ch1,
        ch2: ch2,
        ch3: ch3,
        ch4: ch4,
        pdfColorType: 'fill',
        precision: 2,
      ),
    );
    _doc.out(_fillColor);
    return this;
  }

  /// Retorna a cor de preenchimento como `#rrggbb`.
  String getFillColor() => decodeColorString(_fillColor);

  // ==========================================================================
  // Line Style
  // ==========================================================================

  /// Define a largura da linha.
  JsPdf setLineWidth(double width) {
    _lineWidth = width;
    _doc.out('${_hpf(scale(width))} w');
    return this;
  }

  /// Retorna a largura de linha atual (unidades do documento).
  double getLineWidth() => _lineWidth;

  /// Define o padrão de traço (dash). Lista vazia restaura a linha sólida.
  JsPdf setLineDash([List<num>? dashArray, num? dashPhase]) {
    final List<num> array = dashArray ?? const <num>[];
    final num phase = dashPhase ?? 0;
    if (phase.isNaN) {
      throw ArgumentError('Invalid arguments passed to jsPDF.setLineDash');
    }
    final String scaled = array.map((num d) => _hpf(scale(d))).join(' ');
    _doc.out('[$scaled] ${_hpf(scale(phase))} d');
    return this;
  }

  /// Alias de [setLineDash] (`setLineDashPattern` do jsPDF).
  JsPdf setLineDashPattern([List<num>? dashArray, num? dashPhase]) =>
      setLineDash(dashArray, dashPhase);

  int _capJoinId(dynamic style, String kind) {
    final int? id = capJoinStyles[style];
    if (id == null) {
      throw ArgumentError(
        "Line $kind style of '$style' is not recognized. "
        'See or extend .CapJoinStyles property for valid styles',
      );
    }
    return id;
  }

  /// Define o estilo de junção de linhas (ver [capJoinStyles]).
  JsPdf setLineJoin(dynamic style) {
    _lineJoinId = _capJoinId(style, 'join');
    _doc.out('$_lineJoinId j');
    return this;
  }

  /// Define o estilo de terminação de linha (ver [capJoinStyles]).
  JsPdf setLineCap(dynamic style) {
    _lineCapId = _capJoinId(style, 'cap');
    _doc.out('$_lineCapId J');
    return this;
  }

  /// Define o limite de esquadria (`M`) das junções de linha.
  JsPdf setLineMiterLimit(num length) {
    if (length.isNaN) {
      throw ArgumentError('Invalid argument passed to jsPDF.setLineMiterLimit');
    }
    _doc.out('${_hpf(scale(length))} M');
    return this;
  }

  /// Alias de [setLineMiterLimit].
  JsPdf setMiterLimit(num length) => setLineMiterLimit(length);

  /// Retorna a altura de linha atual em pontos (tamanho × fator).
  double getLineHeight() => _activeFontSize * _lineHeightFactor;

  /// Define o fator de altura de linha (padrão 1.15 quando `null`/0).
  JsPdf setLineHeightFactor([double? value]) {
    _lineHeightFactor = (value == null || value == 0) ? 1.15 : value;
    return this;
  }

  /// Retorna o fator de altura de linha.
  double getLineHeightFactor() => _lineHeightFactor;

  /// Define o espaçamento entre caracteres (unidades do documento).
  JsPdf setCharSpace(double charSpace) {
    if (charSpace.isNaN) {
      throw ArgumentError('Invalid argument passed to jsPDF.setCharSpace');
    }
    _activeCharSpace = charSpace;
    return this;
  }

  /// Retorna o espaçamento entre caracteres.
  double getCharSpace() => _activeCharSpace ?? 0;

  // ==========================================================================
  // Coordinates
  // ==========================================================================

  /// Coordenada horizontal em pontos PDF.
  double getHorizontalCoordinate(num value) => scale(value);

  /// Coordenada vertical em pontos PDF (origem no canto inferior no modo
  /// compatível).
  double getVerticalCoordinate(num value) {
    if (_apiMode == ApiMode.advanced) {
      return value.toDouble();
    }
    final MediaBox box = _doc.pagesContext[_doc.currentPage]!.mediaBox;
    return (box.topRightY - box.bottomLeftY) - scale(value);
  }

  /// [getHorizontalCoordinate] formatada com a precisão do documento.
  String getHorizontalCoordinateString(num value) =>
      _hpf(getHorizontalCoordinate(value));

  /// [getVerticalCoordinate] formatada com a precisão do documento.
  String getVerticalCoordinateString(num value) =>
      _hpf(getVerticalCoordinate(value));

  // ==========================================================================
  // Matrices
  // ==========================================================================

  /// Matriz identidade (`unitMatrix` do jsPDF).
  PdfMatrix get unitMatrix => PdfMatrix(1, 0, 0, 1, 0, 0);

  /// Matriz identidade (`identityMatrix` do jsPDF).
  PdfMatrix get identityMatrix => PdfMatrix(1, 0, 0, 1, 0, 0);

  /// Multiplica duas matrizes (`matrixMult(m1, m2)` = `m2.multiply(m1)`).
  PdfMatrix matrixMult(PdfMatrix m1, PdfMatrix m2) => m2.multiply(m1);

  String _matrixString(PdfMatrix matrix) => matrix.join(' ', formatter: _hpf);

  /// Concatena [matrix] à matriz de transformação atual (`cm`).
  JsPdf setCurrentTransformationMatrix(PdfMatrix matrix) {
    _doc.out('${_matrixString(matrix)} cm');
    return this;
  }

  /// Inserts a comment into the current page content (jsPDF `comment`).
  ///
  /// jsPDF writes `#text`, which is not a PDF comment: `#` is invalid in a
  /// content stream and strict readers report a syntax error. The port
  /// writes a real PDF comment (`%text`).
  JsPdf comment(String text) {
    _doc.out('%$text');
    return this;
  }

  // ==========================================================================
  // Path construction & painting
  // ==========================================================================

  /// Indica se [style] é um estilo de path válido (ver [validStyles]).
  bool isValidStyle(String? style) => _validStyleSet.contains(style);

  static final Set<String?> _validStyleSet = validStyles.toSet();

  /// Define a operação de pintura usada quando nenhum estilo é informado.
  JsPdf setDefaultPathOperation(String operator) {
    if (isValidStyle(operator)) {
      _defaultPathOperation = operator;
    }
    return this;
  }

  /// Converte um estilo jsPDF (`'S'`, `'F'`, `'FD'`, ...) no operador PDF.
  String getStyle(String? style) {
    switch (style) {
      case 'D':
      case 'S':
        return 'S';
      case 'F':
        return 'f';
      case 'FD':
      case 'DF':
        return 'B';
      case 'f':
      case 'f*':
      case 'B':
      case 'B*':
        return style!;
      default:
        return _defaultPathOperation;
    }
  }

  void _putStyle(String? style) {
    if (style == '' || (_apiMode == ApiMode.advanced && style == null)) {
      return;
    }
    _doc.out(getStyle(style));
  }

  void _checkStyle(String? style, String method) {
    if (!isValidStyle(style)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.$method');
    }
  }

  double _transformScaleY(num y) {
    final double ty =
        _apiMode == ApiMode.compat ? getPageHeight() - y : y.toDouble();
    return scale(ty);
  }

  /// Usa o path atual como região de recorte (`W`, ou `W*` com
  /// [rule] `'evenodd'`). Chame após um primitivo com estilo `''`.
  JsPdf clip([String? rule]) {
    _doc.out(rule == 'evenodd' ? 'W*' : 'W');
    return this;
  }

  /// Recorte com a regra par-ímpar (`W*`).
  JsPdf clipEvenOdd() => clip('evenodd');

  /// Descarta o path atual sem pintá-lo (`n`).
  JsPdf discardPath() {
    _doc.out('n');
    return this;
  }

  /// Fecha o subpath atual (`h`).
  JsPdf close() {
    _doc.out('h');
    return this;
  }

  /// Traça o path atual (`S`).
  JsPdf stroke() {
    _doc.out('S');
    return this;
  }

  /// Preenche o path atual (regra não-zero), opcionalmente com [pattern].
  JsPdf fill([PatternData? pattern]) {
    _fillWithOptionalPattern('f', pattern);
    return this;
  }

  /// Preenche o path atual com a regra par-ímpar.
  JsPdf fillEvenOdd([PatternData? pattern]) {
    _fillWithOptionalPattern('f*', pattern);
    return this;
  }

  /// Preenche e traça o path atual (regra não-zero).
  JsPdf fillStroke([PatternData? pattern]) {
    _fillWithOptionalPattern('B', pattern);
    return this;
  }

  /// Preenche (par-ímpar) e traça o path atual.
  JsPdf fillStrokeEvenOdd([PatternData? pattern]) {
    _fillWithOptionalPattern('B*', pattern);
    return this;
  }

  void _fillWithOptionalPattern(String style, PatternData? pattern) {
    if (pattern != null) {
      _fillWithPattern(pattern, style);
    } else {
      _doc.out(style);
    }
  }

  void _fillWithPattern(PatternData patternData, String style) {
    String? patternId = _patternMap[patternData.key];
    final PdfPattern? pattern = patternId == null ? null : _patterns[patternId];
    if (pattern == null) {
      throw ArgumentError('Unknown pattern key: ${patternData.key}');
    }

    if (pattern is ShadingPattern) {
      _doc.out('q');
      _doc.out(_clipRuleFromStyle(style));
      if (pattern.gState != null) {
        setGState(pattern.gState!);
      }
      _doc.out('${_matrixString(patternData.matrix ?? identityMatrix)} cm');
      _doc.out('/$patternId sh');
      _doc.out('Q');
    } else if (pattern is TilingPattern) {
      PdfMatrix matrix = PdfMatrix(1, 0, 0, -1, 0, getPageHeight());
      if (patternData.matrix != null) {
        matrix = matrix.multiply(patternData.matrix!);
        patternId = _cloneTilingPattern(
          pattern,
          patternData.key,
          patternData.boundingBox,
          patternData.xStep,
          patternData.yStep,
          matrix,
        ).id;
      }
      _doc.out('q');
      _doc.out('/Pattern cs');
      _doc.out('/$patternId scn');
      if (pattern.gState != null) {
        setGState(pattern.gState!);
      }
      _doc.out(style);
      _doc.out('Q');
    }
  }

  String _clipRuleFromStyle(String style) {
    switch (style) {
      case 'f':
      case 'F':
        return 'W n';
      case 'f*':
        return 'W* n';
      case 'B':
        return 'W S';
      case 'B*':
        return 'W* S';
      case 'S':
        return 'W S';
      case 'n':
        return 'W n';
    }
    return 'W n';
  }

  /// Inicia um novo subpath em ([x], [y]).
  JsPdf moveTo(double x, double y) {
    _doc.out('${_hpf(scale(x))} ${_hpf(_transformScaleY(y))} m');
    return this;
  }

  /// Adiciona um segmento de reta até ([x], [y]).
  JsPdf lineTo(double x, double y) {
    _doc.out('${_hpf(scale(x))} ${_hpf(_transformScaleY(y))} l');
    return this;
  }

  /// Adiciona uma curva de Bézier cúbica.
  JsPdf curveTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _doc.out('${_hpf(scale(x1))} ${_hpf(_transformScaleY(y1))} '
        '${_hpf(scale(x2))} ${_hpf(_transformScaleY(y2))} '
        '${_hpf(scale(x3))} ${_hpf(_transformScaleY(y3))} c');
    return this;
  }

  /// Desenha uma linha de (x1,y1) a (x2,y2).
  JsPdf line(double x1, double y1, double x2, double y2, [String? style]) {
    if (x1.isNaN || y1.isNaN || x2.isNaN || y2.isNaN || !isValidStyle(style)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.line');
    }
    final List<List<num>> segment = <List<num>>[
      <num>[x2 - x1, y2 - y1],
    ];
    if (_apiMode == ApiMode.compat) {
      return lines(segment, x1, y1, const <num>[1, 1],
          (style == null || style.isEmpty) ? 'S' : style);
    }
    return lines(segment, x1, y1, const <num>[1, 1]).stroke();
  }

  /// Desenha uma série de segmentos relativos (retas com 2 valores, curvas
  /// de Bézier com 6 valores) a partir de ([x], [y]).
  ///
  /// [scale] multiplica os vetores; [closed] fecha o path antes de pintar.
  JsPdf lines(
    List<List<num>> lines,
    double x,
    double y, [
    List<num>? scale,
    String? style,
    bool closed = false,
  ]) {
    final List<num> factors = scale ?? const <num>[1, 1];
    if (x.isNaN || y.isNaN || factors.length < 2 || !isValidStyle(style)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.lines');
    }

    moveTo(x, y);
    final double scaleX = factors[0].toDouble();
    final double scaleY = factors[1].toDouble();
    double x4 = x;
    double y4 = y;
    for (final List<num> leg in lines) {
      if (leg.length == 2) {
        x4 = leg[0] * scaleX + x4;
        y4 = leg[1] * scaleY + y4;
        lineTo(x4, y4);
      } else if (leg.length >= 6) {
        final double x2 = leg[0] * scaleX + x4;
        final double y2 = leg[1] * scaleY + y4;
        final double x3 = leg[2] * scaleX + x4;
        final double y3 = leg[3] * scaleY + y4;
        x4 = leg[4] * scaleX + x4;
        y4 = leg[5] * scaleY + y4;
        curveTo(x2, y2, x3, y3, x4, y4);
      } else {
        throw ArgumentError('Invalid arguments passed to jsPDF.lines');
      }
    }

    if (closed) {
      close();
    }
    _putStyle(style);
    return this;
  }

  /// Constrói um path a partir de operações `{'op': 'm'|'l'|'c'|'h',
  /// 'c': [coordenadas]}` (`path` do jsPDF). Não pinta o path.
  JsPdf path(List<Map<String, dynamic>> lines) {
    for (final Map<String, dynamic> leg in lines) {
      final List<double> coords = ((leg['c'] as List<dynamic>?) ?? <dynamic>[])
          .map((dynamic v) => (v as num).toDouble())
          .toList();
      switch (leg['op']) {
        case 'm':
          moveTo(coords[0], coords[1]);
          break;
        case 'l':
          lineTo(coords[0], coords[1]);
          break;
        case 'c':
          curveTo(
              coords[0], coords[1], coords[2], coords[3], coords[4], coords[5]);
          break;
        case 'h':
          close();
          break;
      }
    }
    return this;
  }

  /// Desenha um retângulo.
  JsPdf rect(double x, double y, double w, double h, [String? style]) {
    if (x.isNaN || y.isNaN || w.isNaN || h.isNaN || !isValidStyle(style)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.rect');
    }
    final double height = _apiMode == ApiMode.compat ? -h : h;
    _doc.out('${_hpf(scale(x))} ${_hpf(_transformScaleY(y))} '
        '${_hpf(scale(w))} ${_hpf(scale(height))} re');
    _putStyle(style);
    return this;
  }

  /// Desenha um triângulo.
  JsPdf triangle(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3, [
    String? style,
  ]) {
    if (<double>[x1, y1, x2, y2, x3, y3].any((double v) => v.isNaN)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.triangle');
    }
    _checkStyle(style, 'triangle');
    return lines(
      <List<num>>[
        <num>[x2 - x1, y2 - y1],
        <num>[x3 - x2, y3 - y2],
        <num>[x1 - x3, y1 - y3],
      ],
      x1,
      y1,
      const <num>[1, 1],
      style,
      true,
    );
  }

  /// Desenha um retângulo arredondado.
  JsPdf roundedRect(
    double x,
    double y,
    double w,
    double h,
    double rx,
    double ry, [
    String? style,
  ]) {
    if (<double>[x, y, w, h, rx, ry].any((double v) => v.isNaN)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.roundedRect');
    }
    _checkStyle(style, 'roundedRect');
    final double myArc = 4 / 3 * (math.sqrt2 - 1);
    final double rX = math.min(rx, w * 0.5);
    final double rY = math.min(ry, h * 0.5);
    return lines(
      <List<num>>[
        <num>[w - 2 * rX, 0],
        <num>[rX * myArc, 0, rX, rY - rY * myArc, rX, rY],
        <num>[0, h - 2 * rY],
        <num>[0, rY * myArc, -(rX * myArc), rY, -rX, rY],
        <num>[-w + 2 * rX, 0],
        <num>[-(rX * myArc), 0, -rX, -(rY * myArc), -rX, -rY],
        <num>[0, -h + 2 * rY],
        <num>[0, -(rY * myArc), rX * myArc, -rY, rX, -rY],
      ],
      x + rX,
      y,
      const <num>[1, 1],
      style,
      true,
    );
  }

  /// Desenha uma elipse.
  JsPdf ellipse(double x, double y, double rx, double ry, [String? style]) {
    if (x.isNaN || y.isNaN || rx.isNaN || ry.isNaN || !isValidStyle(style)) {
      throw ArgumentError('Invalid arguments passed to jsPDF.ellipse');
    }
    final double lx = 4 / 3 * (math.sqrt2 - 1) * rx;
    final double ly = 4 / 3 * (math.sqrt2 - 1) * ry;

    moveTo(x + rx, y);
    curveTo(x + rx, y - ly, x + lx, y - ry, x, y - ry);
    curveTo(x - lx, y - ry, x - rx, y - ly, x - rx, y);
    curveTo(x - rx, y + ly, x - lx, y + ry, x, y + ry);
    curveTo(x + lx, y + ry, x + rx, y + ly, x + rx, y);
    _putStyle(style);
    return this;
  }

  /// Desenha um círculo.
  JsPdf circle(double x, double y, double r, [String? style]) {
    if (x.isNaN || y.isNaN || r.isNaN) {
      throw ArgumentError('Invalid arguments passed to jsPDF.circle');
    }
    _checkStyle(style, 'circle');
    return ellipse(x, y, r, r, style);
  }

  // ==========================================================================
  // Images
  // ==========================================================================

  /// Adds an image to the current page (port of jsPDF `addImage`).
  ///
  /// Accepted forms (as in jsPDF):
  /// - `addImage(data, x, y, width, height[, alias, compression, rotation])`
  /// - `addImage(data, format, x, y, width, height[, alias, compression,
  ///   rotation])`
  /// - `addImage(AddImageOptions(imageData: data, x: 10, y: 10, ...))` or a
  ///   `Map` with an `imageData` key (jsPDF's options object).
  ///
  /// `width`/`height` of `0` keep the aspect ratio, negative values are DPI
  /// (`-96` = 96 dpi), and both omitted/`0` draws the image at 96 dpi.
  /// `compression` is `'NONE'`, `'FAST'`, `'MEDIUM'` or `'SLOW'` (PNG and
  /// other Flate-encoded images); `rotation` is in degrees, counter-clockwise
  /// around the bottom-left corner of the image.
  ///
  /// Dart extension: `addImage(data, [format,] x, y, width, height, alias,
  /// sx, sy, swidth, sheight)` crops the source image.
  JsPdf addImage(
    dynamic imageData, [
    dynamic formatOrX,
    dynamic xOrY,
    dynamic yOrWidth,
    dynamic widthOrHeight,
    dynamic heightOrAlias,
    dynamic alias,
    dynamic compressionOrSourceX,
    dynamic rotationOrSourceY,
    dynamic sourceWidthArg,
    dynamic sourceHeightArg,
  ]) {
    String? format;
    num? x;
    num? y;
    num? width;
    num? height;
    String? imageAlias;
    String? compression;
    num? rotation;
    final List<num?> crop = <num?>[];

    num? asNum(dynamic v) => v is num ? v : null;

    if (formatOrX is String || formatOrX == null) {
      // addImage(data, format, x, y, w, h, alias, compression, rotation)
      format = formatOrX as String?;
      x = asNum(xOrY);
      y = asNum(yOrWidth);
      width = asNum(widthOrHeight);
      height = asNum(heightOrAlias);
      if (alias is String) {
        imageAlias = alias;
      }
      if (compressionOrSourceX is String) {
        compression = compressionOrSourceX;
        rotation = asNum(rotationOrSourceY);
      } else if (compressionOrSourceX is num) {
        crop.addAll(<num?>[
          compressionOrSourceX,
          asNum(rotationOrSourceY),
          asNum(sourceWidthArg),
          asNum(sourceHeightArg),
        ]);
      } else {
        // addImage(data, format, x, y, w, h, undefined, undefined, 45)
        rotation = asNum(rotationOrSourceY);
      }
    } else {
      // addImage(data, x, y, w, h, alias, compression, rotation)
      x = asNum(formatOrX);
      y = asNum(xOrY);
      width = asNum(yOrWidth);
      height = asNum(widthOrHeight);
      if (heightOrAlias is String) {
        imageAlias = heightOrAlias;
      }
      if (alias is String) {
        if (_isImageCompressionName(alias)) {
          compression = alias;
          rotation = asNum(compressionOrSourceX);
        } else {
          imageAlias = alias;
        }
      } else if (alias is num) {
        // Dart extension: addImage(data, x, y, w, h, sx, sy, sw, sh).
        crop.addAll(<num?>[
          alias,
          asNum(compressionOrSourceX),
          asNum(rotationOrSourceY),
          asNum(sourceWidthArg),
        ]);
      } else {
        // addImage(data, x, y, w, h, undefined, undefined, 45)
        rotation = asNum(compressionOrSourceX);
      }
    }

    final AddImageOptions? options = imageData is AddImageOptions
        ? imageData
        : imageData is Map && imageData.containsKey('imageData')
            ? AddImageOptions.fromMap(imageData)
            : null;
    if (options != null) {
      imageData = options.imageData;
      format = options.format ?? format;
      x = options.x ?? x ?? 0;
      y = options.y ?? y ?? 0;
      width = options.width ?? width;
      height = options.height ?? height;
      imageAlias = options.alias ?? imageAlias;
      compression = options.compression ?? compression;
      rotation = options.rotation ?? rotation;
    }

    if (x == null || y == null || x.isNaN || y.isNaN) {
      throw ArgumentError('Invalid coordinates passed to jsPDF.addImage');
    }

    final PdfImage image = _processImage(imageData,
        format: format, alias: imageAlias, compression: compression);
    final List<double> size = _determineImageSize(width, height, image);
    final bool hasCrop = crop.length == 4 && !crop.contains(null);
    _drawImage(
      image,
      x.toDouble(),
      y.toDouble(),
      size[0],
      size[1],
      sourceX: hasCrop ? crop[0]!.toDouble() : null,
      sourceY: hasCrop ? crop[1]!.toDouble() : null,
      sourceWidth: hasCrop ? crop[2]!.toDouble() : null,
      sourceHeight: hasCrop ? crop[3]!.toDouble() : null,
      rotation: rotation?.toDouble() ?? 0,
    );
    return this;
  }

  /// Port of jsPDF `getImageProperties`: decodes [imageData] (bytes, data
  /// URL, base64 or binary string) without adding it to the document.
  ///
  /// The result carries `width`, `height`, `colorSpace`,
  /// `bitsPerComponent`, `filter` and `fileType` (`'PNG'`, `'JPEG'`, ...).
  PdfImage getImageProperties(dynamic imageData) {
    final RgbaImageData? rgba = toRgbaImageData(imageData);
    if (rgba != null) {
      return processRGBA(rgba, 0)..fileType = 'RGBA';
    }
    final Uint8List bytes = _normalizeImageBytes(imageData);
    // jsPDF keeps the case of the detected type (`'GIF89a'`).
    final String fileType = getImageFileTypeByImageData(bytes);
    return _decodeImage(
        bytes, fileType.toUpperCase(), 0, '', PngCompression.none)
      ..fileType = fileType;
  }

  /// Whether image (and other) streams are deflated on output
  /// (`compress: true` or a `FlateEncode` document filter). Dart extension.
  bool get compressesStreams => _doc.filters.contains('FlateEncode');

  /// Stores an already encoded [image] (e.g. a JPEG or deflated pixels made
  /// outside of jsPDF) as the image of [alias], without drawing it, and
  /// returns it. Draw it with `addImage(data, x, y, w, h, alias)`: with a
  /// known alias the data is not decoded again. Dart extension.
  ///
  /// If [alias] already names an image, [image] takes its place and its
  /// index, so content already drawn with that alias shows [image]: an image
  /// can be reserved with a placeholder (with the final width and height),
  /// drawn, and filled in later, before the document is written.
  PdfImage setPreparedImage(String alias, PdfImage image) {
    final PdfImage? previous = _imagesByAlias[alias];
    if (previous != null) {
      final int position = _images.indexOf(previous);
      image.index = previous.index;
      if (position >= 0) {
        _images[position] = image;
      } else {
        _images.add(image);
      }
    } else {
      image.index = _images.length;
      _images.add(image);
    }
    _imagesByAlias[alias] = image;
    return image;
  }

  /// Whether an image is stored under [alias] (see [setPreparedImage]).
  /// Dart extension.
  bool hasImageAlias(String alias) => _imagesByAlias.containsKey(alias);

  static bool _isImageCompressionName(String value) => const <String>{
        'NONE',
        'FAST',
        'MEDIUM',
        'SLOW'
      }.contains(value.toUpperCase());

  /// Port of addimage.js `determineWidthAndHeight`.
  List<double> _determineImageSize(num? width, num? height, PdfImage image) {
    double w = width?.toDouble() ?? 0;
    double h = height?.toDouble() ?? 0;
    if (w == 0 && h == 0) {
      w = -96;
      h = -96;
    }
    if (w < 0) {
      w = (-1 * image.width * 72) / w / _scaleFactor;
    }
    if (h < 0) {
      h = (-1 * image.height * 72) / h / _scaleFactor;
    }
    if (w == 0) {
      w = (h * image.width) / image.height;
    }
    if (h == 0) {
      h = (w * image.height) / image.width;
    }
    return <double>[w, h];
  }

  /// Adiciona e desenha uma imagem a partir de dados RGBA crus.
  ///
  /// [imageData] — pixels RGBA (4 bytes por pixel).
  /// [x], [y] — posição no documento.
  /// [width], [height] — tamanho no documento.
  /// [alias] — alias opcional para cache.
  JsPdf addImageFromRGBA(
    RgbaImageData imageData,
    double x,
    double y,
    double width,
    double height, [
    String? alias,
  ]) {
    final String imageAlias =
        alias ?? sHashCode(imageData.data).toRadixString(16);
    PdfImage? image = _imagesByAlias[imageAlias];
    if (image == null) {
      image = processRGBA(imageData, _images.length, imageAlias);
      _images.add(image);
      _imagesByAlias[imageAlias] = image;
    }
    _drawImage(image, x, y, width, height);
    return this;
  }

  // ==========================================================================
  // Text
  // ==========================================================================

  /// Insere texto no PDF (`text` do jsPDF).
  ///
  /// [text] pode ser uma string (quebras de linha geram várias linhas) ou
  /// uma lista de strings. [x], [y] são a posição em unidades do documento.
  ///
  /// Opções (equivalentes às do jsPDF): [align] (`left`, `center`, `right`,
  /// `justify`), [baseline] (`alphabetic`, `ideographic`, `bottom`, `top`,
  /// `middle`, `hanging`), [angle] (graus ou [PdfMatrix]),
  /// [rotationDirection] (0 = horário, 1 = anti-horário), [charSpace],
  /// [horizontalScale], [lineHeightFactor], [maxWidth] (quebra automática
  /// via `splitTextToSize`), [renderingMode] (`fill`, `stroke`,
  /// `fillThenStroke`, `invisible`, `fillAndAddForClipping`,
  /// `strokeAndAddPathForClipping`,
  /// `fillThenStrokeAndAddToPathForClipping`, `addToPathForClipping` ou
  /// 0–7), [r2l] e as opções do BidiEngine ([isInputVisual],
  /// [isOutputVisual], [isInputRtl], [isOutputRtl], [isSymmetricSwapping]),
  /// repassadas aos plugins pelo evento `preProcessText`.
  ///
  /// [options] permite passar o mapa de opções no formato do jsPDF; os
  /// parâmetros nomeados têm precedência. [transform] aplica uma matriz
  /// arbitrária (somente no modo de API avançado).
  ///
  /// Eventos: `preProcessText` e `postProcessText` recebem um único argumento
  /// `Map<String, dynamic>` mutável com as chaves `text`, `x`, `y`,
  /// `options` e `mutex` (`pdfEscape`, `activeFontKey`, `fonts`,
  /// `activeFontSize`, `isHex`), como no jsPDF.
  JsPdf text(
    dynamic text,
    double x,
    double y, {
    dynamic angle,
    String? align,
    double? maxWidth,
    double? lineHeightFactor,
    String? baseline,
    int? rotationDirection,
    double? charSpace,
    double? horizontalScale,
    dynamic renderingMode,
    bool? stroke,
    bool? r2l,
    bool? isInputVisual,
    bool? isOutputVisual,
    bool? isInputRtl,
    bool? isOutputRtl,
    bool? isSymmetricSwapping,
    Map<String, dynamic>? flags,
    int? tabLen,
    String? lang,
    Map<String, dynamic>? options,
    PdfMatrix? transform,
  }) {
    Map<String, dynamic> opts = <String, dynamic>{...?options};
    void put(String key, Object? value) {
      if (value != null) {
        opts[key] = value;
      }
    }

    put('angle', angle);
    put('align', align);
    put('maxWidth', maxWidth);
    put('lineHeightFactor', lineHeightFactor);
    put('baseline', baseline);
    put('rotationDirection', rotationDirection);
    put('charSpace', charSpace);
    put('horizontalScale', horizontalScale);
    put('renderingMode', renderingMode);
    put('stroke', stroke);
    put('R2L', r2l);
    put('isInputVisual', isInputVisual);
    put('isOutputVisual', isOutputVisual);
    put('isInputRtl', isInputRtl);
    put('isOutputRtl', isOutputRtl);
    put('isSymmetricSwapping', isSymmetricSwapping);
    put('flags', flags);
    put('TabLen', tabLen);
    put('lang', lang);

    PdfMatrix? transformationMatrix;
    if (transform != null) {
      _advancedApiModeTrap(
          'The transform parameter of text() with a Matrix value');
      transformationMatrix = transform;
    }

    if (x.isNaN || y.isNaN || text == null) {
      throw ArgumentError('Invalid arguments passed to jsPDF.text');
    }

    List<dynamic> lines;
    if (text is String) {
      if (text.isEmpty) {
        return this;
      }
      lines = text.contains('\n') || text.contains('\r')
          ? text.split(_lineBreak)
          : <dynamic>[text];
    } else if (text is List) {
      if (text.isEmpty) {
        return this;
      }
      for (final dynamic entry in text) {
        if (entry is! String &&
            !(entry is List && entry.isNotEmpty && entry[0] is String)) {
          throw ArgumentError(
              'Type of text must be string or Array. "$text" is not recognized.');
        }
      }
      lines = List<dynamic>.from(text);
    } else {
      throw ArgumentError(
          'Type of text must be string or Array. "$text" is not recognized.');
    }

    final double lineHeight = opts['lineHeightFactor'] is num
        ? (opts['lineHeightFactor'] as num).toDouble()
        : _lineHeightFactor;

    // baseline
    final double height = _activeFontSize / _scaleFactor;
    final double descent = height * (lineHeight - 1);
    switch (opts['baseline']) {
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

    // multiline via maxWidth
    final double splitWidth =
        opts['maxWidth'] is num ? (opts['maxWidth'] as num).toDouble() : 0;
    if (splitWidth > 0) {
      lines = <dynamic>[
        for (final dynamic line in lines)
          ...splitTextToSize(
              line is List ? line[0] as String : line as String, splitWidth),
      ];
    }

    Map<String, dynamic> payload = <String, dynamic>{
      'text': lines,
      'x': x,
      'y': y,
      'options': opts,
      'mutex': _textMutex(),
    };
    _events.publish('preProcessText', <dynamic>[payload]);
    lines = _asTextList(payload['text']);
    opts = (payload['options'] as Map<String, dynamic>?) ?? opts;

    // angle
    final Object? angleOption = opts['angle'];
    if (transformationMatrix == null &&
        angleOption is num &&
        angleOption != 0) {
      double radians = angleOption * math.pi / 180;
      if (opts['rotationDirection'] == 0) {
        radians = -radians;
      }
      if (_apiMode == ApiMode.advanced) {
        radians = -radians;
      }
      final double c = math.cos(radians);
      final double s = math.sin(radians);
      transformationMatrix = PdfMatrix(c, s, -s, c, 0, 0);
    } else if (angleOption is PdfMatrix) {
      transformationMatrix = angleOption;
    }
    if (_apiMode == ApiMode.advanced && transformationMatrix == null) {
      transformationMatrix = identityMatrix;
    }

    final StringBuffer xtra = StringBuffer();

    // charSpace
    final num? optionCharSpace = opts['charSpace'] as num?;
    final double? effectiveCharSpace =
        (optionCharSpace != null && optionCharSpace != 0)
            ? optionCharSpace.toDouble()
            : _activeCharSpace;
    if (effectiveCharSpace != null) {
      xtra.write('${_hpf(scale(effectiveCharSpace))} Tc\n');
      _activeCharSpace ??= 0;
    }

    final Object? hScale = opts['horizontalScale'];
    if (hScale is num) {
      xtra.write('${_hpf(hScale * 100)} Tz\n');
    }

    // renderingMode
    final int renderMode =
        _renderingModeCode(opts['renderingMode'] ?? opts['stroke']);
    final PageContext pageContext = _doc.pagesContext[_doc.currentPage]!;
    if (renderMode != -1) {
      xtra.write('$renderMode Tr\n');
      pageContext.usedRenderingMode = renderMode;
    } else if (pageContext.usedRenderingMode != -1) {
      xtra.write('0 Tr\n');
    }

    // align
    final String alignment = (opts['align'] as String?) ?? 'left';
    final double leading = _activeFontSize * lineHeight;
    final double pageWidth = getPageWidth();
    final PdfFont activeFont = _fonts[_activeFontKey]!;
    final double widthCharSpace = effectiveCharSpace ?? 0;
    double justifyWidth = splitWidth;

    double findWidth(String value) =>
        getStringUnitWidth(
          value,
          font: activeFont,
          charSpace: widthCharSpace,
          fontSize: _activeFontSize,
          doKerning: false,
        ) *
        _activeFontSize /
        _scaleFactor;

    final List<String> wordSpacingPerLine = <String>[];
    List<dynamic> da = _transformTextToSpecialArray(lines);
    List<double> lineWidths = <double>[];
    if (alignment != 'left') {
      lineWidths = da
          .map((dynamic v) =>
              findWidth(v is List ? v[0] as String : v as String))
          .toList();
    }
    double prevWidth = 0;
    if (alignment == 'right') {
      x -= lineWidths[0];
      lines = <dynamic>[];
      for (int i = 0; i < da.length; i++) {
        final double newX = i == 0
            ? getHorizontalCoordinate(x)
            : scale(prevWidth - lineWidths[i]);
        final double newY = i == 0 ? getVerticalCoordinate(y) : -leading;
        lines.add(<dynamic>[_lineText(da[i]), newX, newY]);
        prevWidth = lineWidths[i];
      }
    } else if (alignment == 'center') {
      x -= lineWidths[0] / 2;
      lines = <dynamic>[];
      for (int i = 0; i < da.length; i++) {
        final double newX = i == 0
            ? getHorizontalCoordinate(x)
            : scale((prevWidth - lineWidths[i]) / 2);
        final double newY = i == 0 ? getVerticalCoordinate(y) : -leading;
        lines.add(<dynamic>[_lineText(da[i]), newX, newY]);
        prevWidth = lineWidths[i];
      }
    } else if (alignment == 'left') {
      lines = List<dynamic>.from(da);
    } else if (alignment == 'justify' && activeFont.encoding == 'Identity-H') {
      lines = <dynamic>[];
      justifyWidth = justifyWidth != 0 ? justifyWidth : pageWidth;
      double backToStartX = 0;
      for (int l = 0; l < da.length; l++) {
        final String lineText = _lineText(da[l]);
        final double newY = l == 0 ? getVerticalCoordinate(y) : -leading;
        final double newX = l == 0 ? getHorizontalCoordinate(x) : backToStartX;
        if (l < da.length - 1) {
          final List<String> words = lineText.split(' ');
          final double spacing = words.length > 1
              ? scale((justifyWidth - lineWidths[l]) / (words.length - 1))
              : 0;
          lines.add(<dynamic>['${words[0]} ', newX, newY]);
          backToStartX = 0;
          for (int i = 1; i < words.length; i++) {
            final double shiftAmount =
                (findWidth('${words[i - 1]} ${words[i]}') -
                            findWidth(words[i])) *
                        _scaleFactor +
                    spacing;
            lines.add(<dynamic>[
              i == words.length - 1 ? words[i] : '${words[i]} ',
              shiftAmount,
              0,
            ]);
            backToStartX -= shiftAmount;
          }
        } else {
          lines.add(<dynamic>[lineText, newX, newY]);
        }
      }
      lines.add(<dynamic>['', backToStartX, 0]);
    } else if (alignment == 'justify') {
      lines = <dynamic>[];
      justifyWidth = justifyWidth != 0 ? justifyWidth : pageWidth;
      for (int l = 0; l < da.length; l++) {
        final String lineText = _lineText(da[l]);
        final double newY = l == 0 ? getVerticalCoordinate(y) : -leading;
        final double newX = l == 0 ? getHorizontalCoordinate(x) : 0;
        final int numSpaces = lineText.split(' ').length - 1;
        final double spacing =
            numSpaces > 0 ? (justifyWidth - lineWidths[l]) / numSpaces : 0;
        wordSpacingPerLine.add(l < da.length - 1 ? _hpf(scale(spacing)) : '0');
        lines.add(<dynamic>[lineText, newX, newY]);
      }
    } else {
      throw ArgumentError(
        'Unrecognized alignment option, use "left", "center", "right" or "justify".',
      );
    }

    // R2L
    final bool doReversing = opts['R2L'] is bool ? opts['R2L'] as bool : _r2l;
    if (doReversing) {
      lines = _processTextByFunction(
        lines,
        (String value) => value.split('').reversed.join(),
      );
    }

    payload = <String, dynamic>{
      'text': lines,
      'x': x,
      'y': y,
      'options': opts,
      'mutex': _textMutex(),
    };
    _events.publish('postProcessText', <dynamic>[payload]);
    lines = _asTextList(payload['text']);
    final Map<String, dynamic> mutex =
        (payload['mutex'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    bool isHex = mutex['isHex'] == true;

    // Encoding / escaping
    final TTFFont? ttfFont = activeFont.metadata['ttf'] as TTFFont?;
    if (!isHex && ttfFont != null && activeFont.encoding == 'Identity-H') {
      lines = _processTextByFunction(
        lines,
        (String value) => pdfEscape16(value, ttfFont),
      );
      isHex = true;
    } else if (!isHex) {
      final int tabWidth = (opts['TabLen'] as int?) ?? 9;
      final String tabReplacement = ' ' * (tabWidth - 1);
      // jsPDF: flags = {autoencode: true, noBOM: true, ...options.flags};
      // ESC(s) = pdfEscape(to8bitStream(s, flags)). Only the 12 Latin
      // standard fonts carry the WinAnsi `encodingBlock`.
      final Map<String, dynamic> textFlags = <String, dynamic>{
        'autoencode': true,
        'noBOM': true,
        ...?(opts['flags'] as Map<String, dynamic>?),
      };
      final Map<dynamic, dynamic>? encoding = ttfFont == null &&
              activeFont.encoding == 'WinAnsiEncoding' &&
              getFontWidths(activeFont.postScriptName) != null &&
              activeFont.postScriptName != 'Symbol' &&
              activeFont.postScriptName != 'ZapfDingbats'
          ? encodingBlock
          : null;
      lines = _processTextByFunction(
        lines,
        (String value) => pdfEscape(to8bitStream(
            value.split('\t').join(tabReplacement),
            flags: textFlags,
            encoding: encoding)),
      );
    }

    da = _transformTextToSpecialArray(lines);
    final bool arrayVariant = da.isNotEmpty && da[0] is List;

    String generatePosition(double posX, double posY, PdfMatrix? matrix) {
      if (matrix != null) {
        PdfMatrix m;
        if (opts['angle'] is num) {
          m = matrixMult(matrix, PdfMatrix(1, 0, 0, 1, posX, posY));
        } else {
          m = matrixMult(PdfMatrix(1, 0, 0, 1, posX, posY), matrix);
        }
        if (_apiMode == ApiMode.advanced) {
          m = matrixMult(PdfMatrix(1, 0, 0, -1, 0, 0), m);
        }
        return '${_matrixString(m)} Tm\n';
      }
      return '${_hpf(posX)} ${_hpf(posY)} Td\n';
    }

    final List<String> rendered = <String>[];
    for (int lineIndex = 0; lineIndex < da.length; lineIndex++) {
      final dynamic entry = da[lineIndex];
      String content;
      double posX;
      double posY;
      if (arrayVariant) {
        final List<dynamic> parts = entry as List<dynamic>;
        content = isHex ? '<${parts[0]}>' : '(${parts[0]})';
        posX = (parts[1] as num).toDouble();
        posY = (parts[2] as num).toDouble();
      } else {
        content = isHex ? '<$entry>' : '($entry)';
        posX = getHorizontalCoordinate(x);
        posY = getVerticalCoordinate(y);
      }
      final String wordSpacing = lineIndex < wordSpacingPerLine.length
          ? '${wordSpacingPerLine[lineIndex]} Tw\n'
          : '';
      if (lineIndex == 0 || arrayVariant) {
        rendered.add(
          wordSpacing +
              generatePosition(posX, posY, transformationMatrix) +
              content,
        );
      } else {
        rendered.add(wordSpacing + content);
      }
    }

    final String body =
        '${arrayVariant ? rendered.join(' Tj\n') : rendered.join(' Tj\nT* ')} Tj\n';

    final StringBuffer result = StringBuffer()
      ..write('BT\n/')
      ..write('$_activeFontKey ${_jsNumber(_activeFontSize)} Tf\n')
      ..write('${_hpf(_activeFontSize * lineHeight)} TL\n')
      ..write('$_textColor\n')
      ..write(xtra.toString())
      ..write(body)
      ..write('ET');

    _doc.out(result.toString());
    _usedFonts[_activeFontKey] = true;
    return this;
  }

  /// Marca a fonte [fontKey] como usada, para que seja emitida mesmo com
  /// `putOnlyUsedFonts` ativo (usado por plugins que escrevem texto via
  /// operadores brutos, como SVG e AcroForm).
  void markFontUsed(String fontKey) {
    if (_fonts.containsKey(fontKey)) {
      _usedFonts[fontKey] = true;
    }
  }

  Map<String, dynamic> _textMutex() => <String, dynamic>{
        'pdfEscape': pdfEscape,
        'activeFontKey': _activeFontKey,
        'fonts': _fonts,
        'activeFontSize': _activeFontSize,
        'isHex': false,
      };

  List<dynamic> _asTextList(Object? value) {
    if (value is String) {
      return <dynamic>[value];
    }
    if (value is List) {
      return List<dynamic>.from(value);
    }
    return <dynamic>[];
  }

  String _lineText(dynamic entry) =>
      entry is List ? entry[0] as String : entry as String;

  List<dynamic> _transformTextToSpecialArray(List<dynamic> text) {
    final List<dynamic> result = <dynamic>[];
    for (final dynamic current in text) {
      if (current is String) {
        result.add(current);
      } else if (current is List) {
        if (current.length == 1 ||
            (current.length >= 3 && current[1] == null && current[2] == null)) {
          result.add(current[0]);
        } else {
          result.add(<dynamic>[current[0], current[1], current[2]]);
        }
      }
    }
    return result;
  }

  List<dynamic> _processTextByFunction(
    List<dynamic> text,
    String Function(String value) processingFunction,
  ) {
    return text.map((dynamic current) {
      if (current is String) {
        return processingFunction(current);
      }
      if (current is List && current.isNotEmpty && current[0] is String) {
        return <dynamic>[
          processingFunction(current[0] as String),
          current.length > 1 ? current[1] : null,
          current.length > 2 ? current[2] : null,
        ];
      }
      return current;
    }).toList();
  }

  int _renderingModeCode(Object? mode) {
    switch (mode) {
      case 0:
      case false:
      case 'fill':
        return 0;
      case 1:
      case true:
      case 'stroke':
        return 1;
      case 2:
      case 'fillThenStroke':
        return 2;
      case 3:
      case 'invisible':
        return 3;
      case 4:
      case 'fillAndAddForClipping':
        return 4;
      case 5:
      case 'strokeAndAddPathForClipping':
        return 5;
      case 6:
      case 'fillThenStrokeAndAddToPathForClipping':
        return 6;
      case 7:
      case 'addToPathForClipping':
        return 7;
    }
    return -1;
  }

  /// Formata um número como o `toString` do JavaScript (sem `.0`).
  String _jsNumber(double value) {
    if (value == value.truncateToDouble() && value.abs() < 1e15) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  // ==========================================================================
  // Page Management
  // ==========================================================================

  void _addPageInternal(dynamic format, String? orientation) {
    if (orientation != null && orientation.isNotEmpty) {
      _orientation = orientation.toLowerCase();
    }

    double? width;
    double? height;
    if (format is String) {
      final List<double>? dimensions = getPageFormat(format.toLowerCase());
      if (dimensions == null) {
        throw ArgumentError('Invalid format: $format');
      }
      width = dimensions[0];
      height = dimensions[1];
    } else if (format is List && format.length >= 2) {
      width = (format[0] as num).toDouble() * _scaleFactor;
      height = (format[1] as num).toDouble() * _scaleFactor;
    } else if (format != null) {
      throw ArgumentError.value(
          format, 'format', 'Expected page format name or [width, height].');
    }
    width ??= _format[0];
    height ??= _format[1];

    if (width > 14400 || height > 14400) {
      width = math.min(14400, width);
      height = math.min(14400, height);
    }

    _format = <double>[width, height];
    if (_orientation.startsWith('l')) {
      if (height > width) {
        _format = <double>[height, width];
      }
    } else if (_orientation.startsWith('p')) {
      if (width > height) {
        _format = <double>[height, width];
      }
    }

    _doc.addPage(
      MediaBox.fromDimensions(_format[0], _format[1]),
      userUnit: _userUnit,
    );

    setLineWidth(_lineWidth);
    _doc.out(_drawColor);
    if (_lineCapId != 0) {
      _doc.out('$_lineCapId J');
    }
    if (_lineJoinId != 0) {
      _doc.out('$_lineJoinId j');
    }
    _events.publish('addPage', <dynamic>[_doc.currentPage]);
  }

  /// Adiciona uma nova página ao documento e a torna ativa.
  ///
  /// [format] pode ser um nome (`'a4'`, `'letter'`, ...) ou `[largura,
  /// altura]` em unidades do documento; sem formato, usa o da página
  /// anterior. [orientation] (`'p'`/`'l'`) também é herdada.
  JsPdf addPage([dynamic format, String? orientation]) {
    _addPageInternal(format, orientation);
    return this;
  }

  /// Insere uma nova página antes da página [beforePage].
  JsPdf insertPage(int beforePage) {
    addPage();
    movePage(_doc.currentPage, beforePage);
    return this;
  }

  /// Move a página [targetPage] para a posição [beforePage].
  JsPdf movePage(int targetPage, int beforePage) {
    _doc.movePage(targetPage, beforePage);
    return this;
  }

  /// Remove a página [targetPage].
  JsPdf deletePage(int targetPage) {
    _doc.deletePage(targetPage);
    return this;
  }

  /// Define a página ativa por número (1-based).
  JsPdf setPage(int pageNumber) {
    _doc.setPage(pageNumber);
    return this;
  }

  /// Retorna o número de páginas.
  int getNumberOfPages() => _doc.numberOfPages;

  /// Informações da página [pageNumber] (1-based).
  PageInfo getPageInfo(int pageNumber) {
    if (pageNumber < 1 || pageNumber > _doc.numberOfPages) {
      throw ArgumentError('Invalid argument passed to jsPDF.getPageInfo');
    }
    final PageContext context = _doc.pagesContext[pageNumber]!;
    return PageInfo(
      objId: context.objId,
      pageNumber: pageNumber,
      pageContext: context,
    );
  }

  /// Informações da página cujo objeto PDF é [objId] (após a montagem).
  PageInfo getPageInfoByObjId(int objId) {
    for (int n = 1; n <= _doc.numberOfPages; n++) {
      if (_doc.pagesContext[n]!.objId == objId) {
        return getPageInfo(n);
      }
    }
    throw ArgumentError('Invalid argument passed to jsPDF.getPageInfoByObjId');
  }

  /// Informações da página ativa.
  PageInfo getCurrentPageInfo() {
    final PageContext context = _doc.pagesContext[_doc.currentPage]!;
    return PageInfo(
      objId: context.objId,
      pageNumber: _doc.currentPage,
      pageContext: context,
    );
  }

  /// Retorna largura da página (em unidades do documento).
  double getPageWidth([int? pageNumber]) {
    // jsPDF: `pageNumber || currentPage` (0 means the current page).
    final int page =
        (pageNumber == null || pageNumber == 0) ? _doc.currentPage : pageNumber;
    final PageContext ctx = _doc.pagesContext[page]!;
    return (ctx.mediaBox.topRightX - ctx.mediaBox.bottomLeftX) / _scaleFactor;
  }

  /// Retorna altura da página (em unidades do documento).
  double getPageHeight([int? pageNumber]) {
    final int page =
        (pageNumber == null || pageNumber == 0) ? _doc.currentPage : pageNumber;
    final PageContext ctx = _doc.pagesContext[page]!;
    return (ctx.mediaBox.topRightY - ctx.mediaBox.bottomLeftY) / _scaleFactor;
  }

  /// Define a largura da página [pageNumber] (unidades do documento).
  JsPdf setPageWidth(int pageNumber, double value) {
    final MediaBox box = _doc.pagesContext[pageNumber]!.mediaBox;
    box.topRightX = value * _scaleFactor + box.bottomLeftX;
    return this;
  }

  /// Define a altura da página [pageNumber] (unidades do documento).
  JsPdf setPageHeight(int pageNumber, double value) {
    final MediaBox box = _doc.pagesContext[pageNumber]!.mediaBox;
    box.topRightY = value * _scaleFactor + box.bottomLeftY;
    return this;
  }

  // ==========================================================================
  // Document Properties
  // ==========================================================================

  /// Define propriedades do documento.
  JsPdf setDocumentProperties(Map<String, String> properties) {
    for (final MapEntry<String, String> entry in properties.entries) {
      if (_documentProperties.containsKey(entry.key)) {
        _documentProperties[entry.key] = entry.value;
      }
    }
    return this;
  }

  /// Alias para setDocumentProperties.
  JsPdf setProperties(Map<String, String> properties) =>
      setDocumentProperties(properties);

  /// Retorna uma cópia das propriedades do documento.
  Map<String, String> getDocumentProperties() =>
      Map<String, String>.from(_documentProperties);

  /// Retorna a propriedade [key] do documento (`title`, `subject`,
  /// `author`, `keywords` ou `creator`), como `getDocumentProperty` do
  /// jsPDF.
  String getDocumentProperty(String key) {
    final String? value = _documentProperties[key];
    if (value == null) {
      throw ArgumentError(
          'Invalid argument passed to jsPDF.getDocumentProperty');
    }
    return value;
  }

  /// Define a propriedade [key] do documento (ver [getDocumentProperty]).
  JsPdf setDocumentProperty(String key, String value) {
    if (!_documentProperties.containsKey(key)) {
      throw ArgumentError(
          'Invalid arguments passed to jsPDF.setDocumentProperty');
    }
    _documentProperties[key] = value;
    return this;
  }

  /// Define o zoom inicial (`setZoomMode` do jsPDF): inteiro (`2`),
  /// porcentagem (`'300%'`), `'fullwidth'`, `'fullheight'`, `'fullpage'`,
  /// `'original'` ou `null`. Mantém layout e page mode atuais.
  JsPdf setZoomMode(dynamic zoom) =>
      setDisplayMode(zoom, _layoutMode, _pageMode);

  /// Zoom inicial definido por [setZoomMode]/[setDisplayMode]: um `int`
  /// para zooms numéricos (como o `parseInt` do jsPDF), senão a string.
  Object? getZoomMode() {
    final String? zoom = _zoomMode;
    return zoom == null ? null : (int.tryParse(zoom) ?? zoom);
  }

  /// Define o layout de páginas (`setLayoutMode` do jsPDF).
  JsPdf setLayoutMode(String? layout) =>
      setDisplayMode(getZoomMode(), layout, _pageMode);

  /// Layout de páginas atual (ver [setLayoutMode]).
  String? getLayoutMode() => _layoutMode;

  /// Define o page mode (`setPageMode` do jsPDF).
  JsPdf setPageMode(String? pmode) =>
      setDisplayMode(getZoomMode(), _layoutMode, pmode);

  /// Page mode atual (ver [setPageMode]).
  String? getPageMode() => _pageMode;

  /// Define zoom e layout de exibição.
  ///
  /// Como no jsPDF, cada chamada redefine os três valores (`null` volta ao
  /// padrão) e valores inválidos lançam erro.
  JsPdf setDisplayMode(dynamic zoom, [String? layout, String? pmode]) {
    // setZoomMode
    const List<String> validZoomModes = <String>[
      'fullwidth',
      'fullheight',
      'fullpage',
      'original',
    ];
    final num? zoomNumber = zoom is num
        ? zoom
        : (zoom is String ? num.tryParse(zoom.trim()) : null);
    if (zoom is String &&
        RegExp(r'^(?:\d+\.\d*|\d*\.\d+|\d+)%$').hasMatch(zoom)) {
      _zoomMode = zoom;
    } else if (zoom == null) {
      // jsPDF: parseInt(null) is NaN, which falls back to fullwidth.
      _zoomMode = null;
    } else if (zoomNumber != null && zoomNumber.isFinite) {
      _zoomMode = zoomNumber.truncate().toString();
    } else if (validZoomModes.contains(zoom)) {
      _zoomMode = zoom as String;
    } else {
      throw ArgumentError(
          'zoom must be Integer (e.g. 2), a percentage Value (e.g. 300%) or '
          'fullwidth, fullheight, fullpage, original. "$zoom" is not '
          'recognized.');
    }
    // setLayoutMode
    const List<String?> validLayoutModes = <String?>[
      null,
      'continuous',
      'single',
      'twoleft',
      'tworight',
      'two',
    ];
    if (!validLayoutModes.contains(layout)) {
      throw ArgumentError('Layout mode must be one of continuous, single, '
          'twoleft, tworight. "$layout" is not recognized.');
    }
    _layoutMode = layout;
    // setPageMode
    const List<String?> validPageModes = <String?>[
      null,
      'UseNone',
      'UseOutlines',
      'UseThumbs',
      'FullScreen',
    ];
    if (!validPageModes.contains(pmode)) {
      throw ArgumentError('Page mode must be one of UseNone, UseOutlines, '
          'UseThumbs, or FullScreen. "$pmode" is not recognized.');
    }
    _pageMode = pmode;
    return this;
  }

  // ==========================================================================
  // Graphics State
  // ==========================================================================

  /// Salva o estado gráfico atual.
  JsPdf saveGraphicsState() {
    _doc.out('q');
    _graphicsStateStack.add(<String, dynamic>{
      'textColor': _textColor,
      'drawColor': _drawColor,
      'fillColor': _fillColor,
      'lineWidth': _lineWidth,
      'activeFontKey': _activeFontKey,
      'activeFontSize': _activeFontSize,
    });
    return this;
  }

  /// Restaura o estado gráfico anterior.
  JsPdf restoreGraphicsState() {
    _doc.out('Q');
    if (_graphicsStateStack.isNotEmpty) {
      final Map<String, dynamic> state = _graphicsStateStack.removeLast();
      _textColor = state['textColor'] as String;
      _drawColor = state['drawColor'] as String;
      _fillColor = state['fillColor'] as String;
      _lineWidth = state['lineWidth'] as double;
      _activeFontKey = state['activeFontKey'] as String;
      _activeFontSize = state['activeFontSize'] as double;
    }
    _activeGState = null;
    return this;
  }

  /// Registra um ExtGState PDF e retorna seu identificador de recurso
  /// (`GS1`, `GS2`, ...). [key] é um apelido opcional usado por
  /// [setGState] com uma string. Estados iguais são reutilizados.
  String addGState(GState gState, [String? key]) {
    if (key != null && _gStatesMap.containsKey(key)) {
      return _gStatesMap[key]!;
    }
    GState? registered;
    for (final GState existing in _gStates.values) {
      if (existing.equals(gState)) {
        registered = existing;
        break;
      }
    }
    if (registered == null) {
      final String id = 'GS${_gStates.length + 1}';
      gState.id = id;
      _gStates[id] = gState;
      registered = gState;
    }
    if (key != null) {
      _gStatesMap[key] = registered.id;
    }
    _events.publish('addGState', <dynamic>[registered]);
    return registered.id;
  }

  /// Ativa um ExtGState ([GState] ou apelido registrado por [addGState]).
  JsPdf setGState(dynamic gState) {
    GState? state;
    if (gState is String) {
      final String? id =
          _gStatesMap[gState] ?? (_gStates.containsKey(gState) ? gState : null);
      state = id == null ? null : _gStates[id];
      if (state == null) {
        throw ArgumentError('Unknown GState key: $gState');
      }
    } else if (gState is GState) {
      state = _gStates[addGState(gState)];
    } else {
      throw ArgumentError.value(gState, 'gState', 'Expected GState or key.');
    }
    if (!state!.equals(_activeGState)) {
      _doc.out('/${state.id} gs');
      _activeGState = state;
    }
    return this;
  }

  // ==========================================================================
  // Patterns
  // ==========================================================================

  void _addPattern(String key, PdfPattern pattern) {
    if (_patternMap.containsKey(key)) {
      return;
    }
    final String prefix = pattern is ShadingPattern ? 'Sh' : 'P';
    final String patternKey = '$prefix${_patterns.length + 1}';
    pattern.id = patternKey;
    _patternMap[key] = patternKey;
    _patterns[patternKey] = pattern;
    _events.publish('addPattern', <dynamic>[pattern]);
  }

  TilingPattern _cloneTilingPattern(
    TilingPattern pattern,
    String patternKey,
    List<double>? boundingBox,
    double? xStep,
    double? yStep,
    PdfMatrix? matrix,
  ) {
    final TilingPattern clone = TilingPattern(
      boundingBox: boundingBox ?? pattern.boundingBox,
      xStep: xStep ?? pattern.xStep,
      yStep: yStep ?? pattern.yStep,
      gState: pattern.gState,
      matrix: matrix ?? pattern.matrix,
    )..stream = pattern.stream;
    final String key = '$patternKey\$\$${pattern.cloneIndex++}\$\$';
    _addPattern(key, clone);
    return clone;
  }

  /// Registra um [ShadingPattern] sob [key] (somente no modo avançado).
  JsPdf addShadingPattern(String key, ShadingPattern pattern) {
    _advancedApiModeTrap('addShadingPattern()');
    _addPattern(key, pattern);
    return this;
  }

  /// Inicia a gravação de um [TilingPattern]: os desenhos seguintes vão
  /// para o padrão até [endTilingPattern] (somente no modo avançado).
  JsPdf beginTilingPattern(TilingPattern pattern) {
    _advancedApiModeTrap('beginTilingPattern()');
    final List<double> box = pattern.boundingBox;
    _beginNewRenderTarget(
      box[0],
      box[1],
      box[2] - box[0],
      box[3] - box[1],
      pattern.matrix,
    );
    return this;
  }

  /// Finaliza o tiling pattern iniciado por [beginTilingPattern] e o
  /// registra sob [key].
  JsPdf endTilingPattern(String key, TilingPattern pattern) {
    _advancedApiModeTrap('endTilingPattern()');
    if (_renderTargetStack.isEmpty) {
      throw StateError('endTilingPattern() without beginTilingPattern()');
    }
    final _RenderTargetFrame frame = _renderTargetStack.removeLast();
    pattern.stream = _doc.endRenderTarget(frame.state).join('\n');
    _restoreRenderTarget(frame);
    _addPattern(key, pattern);
    _events.publish('endTilingPattern', <dynamic>[pattern]);
    return this;
  }

  /// Identificador de recurso (`Sh1`, `P2`, ...) do padrão [key], ou `null`.
  String? getPatternId(String key) => _patternMap[key];

  // ==========================================================================
  // Form XObjects
  // ==========================================================================

  void _beginNewRenderTarget(
    double x,
    double y,
    double width,
    double height,
    PdfMatrix? matrix,
  ) {
    final _RenderTargetFrame frame = _RenderTargetFrame(
      state: _doc.beginRenderTarget(MediaBox.fromDimensions(width, height)),
      x: _pageX,
      y: _pageY,
      width: width,
      height: height,
      matrix: _pageMatrix,
    );
    _renderTargetStack.add(frame);
    _pageX = x;
    _pageY = y;
    _pageMatrix = matrix ?? identityMatrix;
  }

  void _restoreRenderTarget(_RenderTargetFrame frame) {
    _pageX = frame.x;
    _pageY = frame.y;
    _pageMatrix = frame.matrix;
  }

  /// Inicia um form XObject: os desenhos seguintes são gravados nele até
  /// [endFormObject]. [matrix] é a matriz do XObject.
  JsPdf beginFormObject(
    double x,
    double y,
    double width,
    double height, [
    PdfMatrix? matrix,
  ]) {
    _beginNewRenderTarget(x, y, width, height, matrix);
    return this;
  }

  /// Finaliza o form XObject atual e o registra sob [key] (chaves repetidas
  /// descartam o conteúdo gravado).
  JsPdf endFormObject(String key) {
    if (_renderTargetStack.isEmpty) {
      throw StateError('endFormObject() without beginFormObject()');
    }
    final _RenderTargetFrame frame = _renderTargetStack.removeLast();
    final double x = _pageX;
    final double y = _pageY;
    final PdfMatrix matrix = _pageMatrix;
    final List<String> content = _doc.endRenderTarget(frame.state);
    _restoreRenderTarget(frame);
    if (_renderTargetMap.containsKey(key)) {
      return this;
    }
    final String id = 'Xo${_renderTargets.length + 1}';
    final _FormObject formObject = _FormObject(
      id: id,
      x: x,
      y: y,
      width: frame.width,
      height: frame.height,
      matrix: matrix,
      content: content,
    );
    _renderTargetMap[key] = id;
    _renderTargets[id] = formObject;
    _events.publish('addFormObject', <dynamic>[id]);
    return this;
  }

  /// Desenha o form XObject [key] com a transformação [matrix].
  JsPdf doFormObject(String key, [PdfMatrix? matrix]) {
    final _FormObject? formObject = _renderTargets[_renderTargetMap[key]];
    if (formObject == null) {
      throw ArgumentError('Unknown form object: $key');
    }
    _doc.out('q');
    _doc.out('${_matrixString(matrix ?? identityMatrix)} cm');
    _doc.out('/${formObject.id} Do');
    _doc.out('Q');
    return this;
  }

  /// Geometria do form XObject [key].
  FormObjectInfo getFormObject(String key) {
    final _FormObject? formObject = _renderTargets[_renderTargetMap[key]];
    if (formObject == null) {
      throw ArgumentError('Unknown form object: $key');
    }
    return FormObjectInfo(
      x: formObject.x,
      y: formObject.y,
      width: formObject.width,
      height: formObject.height,
      matrix: formObject.matrix,
    );
  }

  // ==========================================================================
  // Output & Save
  // ==========================================================================

  /// Monta e retorna o documento PDF.
  ///
  /// [type] pode ser:
  /// - null/undefined: retorna raw string
  /// - 'arraybuffer': retorna ByteBuffer
  /// - 'blob': retorna Blob
  /// - 'bloburl'/'bloburi': retorna URL do blob
  /// - 'dataurlstring'/'datauristring': retorna data URI
  /// - 'dataurlnewwindow', 'pdfjsnewwindow' (opção `pdfJsUrl`),
  ///   'pdfobjectnewwindow' (opção `pdfObjectUrl`): abre uma janela (só no
  ///   browser) e retorna o objeto `window` (ou `null` se bloqueada)
  ///
  /// [options] pode ser o nome do arquivo (`String`) ou um mapa com
  /// `filename` (padrão `generated.pdf`), como no jsPDF.
  dynamic output([String? type, Object? options]) {
    final String filename = options is String
        ? options
        : (options is Map ? options['filename'] as String? : null) ??
            'generated.pdf';
    final pdfString = _buildDocument();

    switch (type) {
      case null:
        return pdfString;
      case 'arraybuffer':
        return _getArrayBuffer(pdfString);
      case 'blob':
        return _getBlob(pdfString);
      case 'bloburl':
      case 'bloburi':
        return browser.createPdfBlobUrl(_getArrayBuffer(pdfString));
      case 'dataurlnewwindow':
        return browser.openDataUrlNewWindow(
            output('datauristring', options) as String, filename);
      case 'pdfjsnewwindow':
        final Object? pdfJsUrl = options is Map ? options['pdfJsUrl'] : null;
        return browser.openPdfJsNewWindow(
            pdfJsUrl is String && pdfJsUrl.isNotEmpty
                ? pdfJsUrl
                : 'examples/PDF.js/web/viewer.html',
            filename,
            () => output('bloburl') as String);
      case 'pdfobjectnewwindow':
        return browser.openPdfObjectNewWindow(<String, Object?>{
          if (options is Map)
            for (final MapEntry<Object?, Object?> e in options.entries)
              '${e.key}': e.value,
          'filename': filename,
        }, () => output('dataurlstring') as String);
      case 'datauristring':
      case 'dataurlstring':
        final String encoded =
            base64.encode(Uint8List.view(_getArrayBuffer(pdfString)));
        return 'data:application/pdf;filename='
            '${Uri.encodeComponent(filename)};base64,$encoded';
      default:
        // jsPDF returns null for unknown output types.
        return null;
    }
  }

  /// Salva o PDF fazendo download no browser.
  void save([String filename = 'generated.pdf']) {
    browser.savePdfBytes(_getArrayBuffer(_buildDocument()), filename);
  }

  // ==========================================================================
  // Internal Helpers
  // ==========================================================================

  String _buildDocument() {
    final PdfSecurity? security = _encryptionOptions == null
        ? null
        : PdfSecurity(
            permissions: _encryptionOptions!.userPermissions,
            userPassword: _encryptionOptions!.userPassword,
            ownerPassword: _encryptionOptions!.ownerPassword,
            fileId: _fileId,
          );

    final String? xmpContent =
        _xmpMetadata != null ? buildXmpContent(_xmpMetadata!) : null;

    _doc.balanceGraphicsStateOnPages = _apiMode == ApiMode.advanced;
    return _doc.buildDocument(
      fileId: _fileId,
      creationDate: _creationDate,
      documentProperties: _documentProperties,
      zoomMode: _zoomMode,
      layoutMode: _layoutMode,
      pageMode: _pageMode,
      languageCode: _languageCode,
      putResourcesCallback: _putResources,
      security: security,
      xmpMetadataContent: xmpContent,
    );
  }

  void _putResources() {
    final List<_DeferredResourceDictionary> deferred =
        <_DeferredResourceDictionary>[];
    _putFonts();
    _putGStates();
    _putXObjects();
    _putPatterns(deferred);
    // jsPDF's addimage plugin writes the images on the `putResources` event.
    _putImages();
    _events.publish('putResources');
    _putRegisteredResources();
    for (final _DeferredResourceDictionary dictionary in deferred) {
      _putResourceDictionary(dictionary.resourcesOid, dictionary.objectOid);
    }
    _putResourceDictionary(_doc.resourceDictionaryObjId, 9007199254740991);
    _events.publish('postPutResources');
  }

  void _putRegisteredResources() {
    _resourceObjects.clear();
    for (final MapEntry<String, Map<String, int Function()>> category
        in _resourceWriters.entries) {
      final Map<String, int> objects =
          _resourceObjects.putIfAbsent(category.key, () => <String, int>{});
      for (final MapEntry<String, int Function()> entry
          in category.value.entries) {
        objects[entry.key] = entry.value();
      }
    }
  }

  /// Registra um recurso nomeado no dicionário `/Resources` compartilhado.
  ///
  /// [category] é a chave do dicionário de recursos (`Pattern`, `Shading`,
  /// `XObject`, `ExtGState`, `ColorSpace`, `Properties`, `Font`).
  /// [writer] é chamado durante cada montagem do documento, deve emitir o
  /// objeto (via [internal]) e retornar o número do objeto criado.
  void registerResource(String category, String name, int Function() writer) {
    _resourceWriters.putIfAbsent(
        category, () => <String, int Function()>{})[name] = writer;
  }

  /// Remove um recurso registrado com [registerResource].
  void unregisterResource(String category, String name) {
    _resourceWriters[category]?.remove(name);
  }

  /// Indica se existe um recurso registrado com [name] em [category].
  bool hasResource(String category, String name) =>
      _resourceWriters[category]?.containsKey(name) ?? false;

  /// Número do objeto de uma fonte já emitida (válido durante/após o build).
  int fontObjectNumber(String fontKey) => _fonts[fontKey]?.objectNumber ?? -1;

  /// Fontes registradas, indexadas pela chave de recurso (`F1`, `F2`, ...).
  Map<String, PdfFont> get fontsByKey =>
      Map<String, PdfFont>.unmodifiable(_fonts);

  void _putXObjects() {
    for (final _FormObject formObject in _renderTargets.values) {
      formObject.objectNumber = _doc.newObject();
      _doc.putStream(
        data: formObject.content.join('\n'),
        objectId: formObject.objectNumber,
        encryptor: _doc.getEncryptor(formObject.objectNumber),
        additionalKeyValues: <Map<String, String>>[
          <String, String>{'key': 'Type', 'value': '/XObject'},
          <String, String>{'key': 'Subtype', 'value': '/Form'},
          <String, String>{
            'key': 'BBox',
            'value': '[${<double>[
              formObject.x,
              formObject.y,
              formObject.x + formObject.width,
              formObject.y + formObject.height,
            ].map(_hpf).join(' ')}]',
          },
          <String, String>{
            'key': 'Matrix',
            'value': '[${_matrixString(formObject.matrix)}]',
          },
        ],
      );
      _doc.out('endobj');
    }
  }

  String _interpolateAndEncodeRgbStream(
    List<Map<String, dynamic>> colors,
    int numberSamples,
  ) {
    final List<Map<String, dynamic>> stops = List<Map<String, dynamic>>.from(
      colors,
    );
    if (stops.isEmpty) {
      stops.add(<String, dynamic>{
        'offset': 0.0,
        'color': <num>[0, 0, 0],
      });
    }
    if ((stops.first['offset'] as num) != 0) {
      stops.insert(0, <String, dynamic>{
        'offset': 0.0,
        'color': stops.first['color'],
      });
    }
    if ((stops.last['offset'] as num) != 1) {
      stops.add(<String, dynamic>{
        'offset': 1.0,
        'color': stops.last['color'],
      });
    }

    final List<double> tValues = <double>[];
    final double dT = 1.0 / (numberSamples - 1);
    for (double t = 0.0; t < 1.0; t += dT) {
      tValues.add(t);
    }
    tValues.add(1.0);

    final StringBuffer out = StringBuffer();
    int index = 0;
    for (final double t in tValues) {
      while (
          index < stops.length - 2 && t > (stops[index + 1]['offset'] as num)) {
        index++;
      }
      final double a = (stops[index]['offset'] as num).toDouble();
      final double b = (stops[index + 1]['offset'] as num).toDouble();
      final double d = b == a ? 0 : (t - a) / (b - a);
      final List<dynamic> aColor = stops[index]['color'] as List<dynamic>;
      final List<dynamic> bColor = stops[index + 1]['color'] as List<dynamic>;
      for (int c = 0; c < 3; c++) {
        final int value =
            ((1 - d) * (aColor[c] as num) + d * (bColor[c] as num)).round();
        out.write(padd2Hex(value.toRadixString(16)));
      }
    }
    return out.toString().trim();
  }

  void _putShadingPattern(ShadingPattern pattern, [int numberSamples = 21]) {
    final int funcObjectNumber = _doc.newObject();
    final String stream =
        _interpolateAndEncodeRgbStream(pattern.colors, numberSamples);
    _doc.putStream(
      data: stream,
      objectId: funcObjectNumber,
      alreadyAppliedFilters: <String>['ASCIIHexDecode'],
      encryptor: _doc.getEncryptor(funcObjectNumber),
      additionalKeyValues: <Map<String, String>>[
        <String, String>{'key': 'FunctionType', 'value': '0'},
        <String, String>{'key': 'Domain', 'value': '[0.0 1.0]'},
        <String, String>{'key': 'Size', 'value': '[$numberSamples]'},
        <String, String>{'key': 'BitsPerSample', 'value': '8'},
        <String, String>{'key': 'Range', 'value': '[0.0 1.0 0.0 1.0 0.0 1.0]'},
        <String, String>{
          'key': 'Decode',
          'value': '[0.0 1.0 0.0 1.0 0.0 1.0]',
        },
      ],
    );
    _doc.out('endobj');

    pattern.objectNumber = _doc.newObject();
    _doc.out('<< /ShadingType ${pattern.type}');
    _doc.out('/ColorSpace /DeviceRGB');
    final List<double> c = pattern.coords;
    final String coords = pattern.type == 2
        ? '/Coords [${_hpf(c[0])} ${_hpf(c[1])} ${_hpf(c[2])} ${_hpf(c[3])}]'
        : '/Coords [${_hpf(c[0])} ${_hpf(c[1])} ${_hpf(c[2])} ${_hpf(c[3])} '
            '${_hpf(c[4])} ${_hpf(c[5])}]';
    _doc.out(coords);
    if (pattern.matrix != null) {
      _doc.out('/Matrix [${_matrixString(pattern.matrix!)}]');
    }
    _doc.out('/Function $funcObjectNumber 0 R');
    _doc.out('/Extend [true true]');
    _doc.out('>>');
    _doc.out('endobj');
  }

  void _putTilingPattern(
    TilingPattern pattern,
    List<_DeferredResourceDictionary> deferred,
  ) {
    final int resourcesObjectId = _doc.newObjectDeferred();
    final int patternObjectId = _doc.newObject();
    deferred.add(
      _DeferredResourceDictionary(resourcesObjectId, patternObjectId),
    );
    pattern.objectNumber = patternObjectId;
    _doc.putStream(
      data: pattern.stream,
      objectId: patternObjectId,
      encryptor: _doc.getEncryptor(patternObjectId),
      additionalKeyValues: <Map<String, String>>[
        <String, String>{'key': 'Type', 'value': '/Pattern'},
        <String, String>{'key': 'PatternType', 'value': '1'},
        <String, String>{'key': 'PaintType', 'value': '1'},
        <String, String>{'key': 'TilingType', 'value': '1'},
        <String, String>{
          'key': 'BBox',
          'value': '[${pattern.boundingBox.map(_hpf).join(' ')}]',
        },
        <String, String>{'key': 'XStep', 'value': _hpf(pattern.xStep)},
        <String, String>{'key': 'YStep', 'value': _hpf(pattern.yStep)},
        <String, String>{
          'key': 'Resources',
          'value': '$resourcesObjectId 0 R',
        },
        if (pattern.matrix != null)
          <String, String>{
            'key': 'Matrix',
            'value': '[${_matrixString(pattern.matrix!)}]',
          },
      ],
    );
    _doc.out('endobj');
  }

  void _putPatterns(List<_DeferredResourceDictionary> deferred) {
    for (final PdfPattern pattern in _patterns.values) {
      if (pattern is ShadingPattern) {
        _putShadingPattern(pattern);
      } else if (pattern is TilingPattern) {
        _putTilingPattern(pattern, deferred);
      }
    }
  }

  void _installOutlineHooks() {
    _events.subscribe('postPutResources', (List<dynamic> _) {
      pluginData.remove('outlineNamesOid');
      if (outline.root.children.isNotEmpty) {
        final String rendered = outline.render(
          objectIdAssigner: _doc.newObjectDeferred,
          pageObjIdLookup: (int pageNumber) =>
              _doc.pagesContext[pageNumber]?.objId ?? 0,
          pageHeight: _doc.pagesContext[_doc.currentPage]!.mediaBox.topRightY,
          destinationTop: (int pageNumber) {
            final PageContext? context = _doc.pagesContext[pageNumber];
            final MediaBox box =
                (context ?? _doc.pagesContext[_doc.currentPage]!).mediaBox;
            return _hpf(box.topRightY - box.bottomLeftY);
          },
          stringEncryptor: (String value, int objectId) =>
              _doc.getEncryptor(objectId)(value),
        );
        final RegExp objectHeader = RegExp(r'^(\d+) 0 obj$');
        for (final String line in rendered.split('\n')) {
          final RegExpMatch? match = objectHeader.firstMatch(line);
          if (match != null) {
            _doc.newObjectDeferredBegin(int.parse(match.group(1)!));
          }
          _doc.out(line);
        }
      }

      if (outline.createNamedDestinations) {
        final List<int> destinations = <int>[];
        for (int i = 1; i <= _doc.numberOfPages; i++) {
          destinations.add(_doc.newObject());
          _doc.out(
            '<< /D[${_doc.pagesContext[i]!.objId} 0 R /XYZ null null null]>> endobj',
          );
        }
        final int names2Oid = _doc.newObject();
        final StringBuffer names = StringBuffer('<< /Names [ ');
        for (int i = 0; i < destinations.length; i++) {
          names.write('(page_${i + 1})${destinations[i]} 0 R');
        }
        names.write(' ] >>');
        _doc.out(names.toString());
        _doc.out('endobj');
        final int namesOid = _doc.newObject();
        _doc.out('<< /Dests $names2Oid 0 R');
        _doc.out('>>');
        _doc.out('endobj');
        pluginData['outlineNamesOid'] = namesOid;
      }
    });

    _events.subscribe('putCatalog', (List<dynamic> _) {
      if (outline.root.children.isNotEmpty) {
        _doc.out('/Outlines ${outline.root.id} 0 R');
        final Object? namesOid = pluginData['outlineNamesOid'];
        if (outline.createNamedDestinations && namesOid != null) {
          _doc.out('/Names $namesOid 0 R');
        }
        // jsPDF leaves "/PageMode /UseOutlines" commented out here.
      }
    });
  }

  void _putGStates() {
    for (final GState gState in _gStates.values) {
      gState.objectNumber = _doc.newObject();
      _doc.out('<<');
      _doc.out('/Type /ExtGState');
      if (gState.opacity != null) {
        _doc.out('/ca ${f2(gState.opacity!)}');
      }
      if (gState.strokeOpacity != null) {
        _doc.out('/CA ${f2(gState.strokeOpacity!)}');
      }
      _doc.out('>>');
      _doc.out('endobj');
    }
  }

  void _putImages() {
    for (final PdfImage image in _images) {
      _putImage(image);
    }
  }

  /// Port of addimage.js `putImage`: the image XObject, then its soft mask
  /// and its palette as separate objects.
  void _putImage(PdfImage image) {
    image.objectId = _doc.newObject();
    final bool hasSMask = image.sMask != null;
    final List<Map<String, String>> keyValues = <Map<String, String>>[
      <String, String>{'key': 'Type', 'value': '/XObject'},
      <String, String>{'key': 'Subtype', 'value': '/Image'},
      <String, String>{'key': 'Width', 'value': '${image.width}'},
      <String, String>{'key': 'Height', 'value': '${image.height}'},
    ];
    if (image.colorSpace == ColorSpaces.indexed && image.palette != null) {
      // The palette is written right after the image (and its SMask).
      final int paletteId = image.objectId + (hasSMask ? 2 : 1);
      keyValues.add(<String, String>{
        'key': 'ColorSpace',
        'value': '[/Indexed /DeviceRGB ${image.palette!.length ~/ 3 - 1} '
            '$paletteId 0 R]',
      });
    } else {
      keyValues.add(<String, String>{
        'key': 'ColorSpace',
        'value': '/${image.colorSpace}',
      });
      if (image.colorSpace == ColorSpaces.deviceCMYK) {
        keyValues.add(<String, String>{
          'key': 'Decode',
          'value': '[1 0 1 0 1 0 1 0]',
        });
      }
    }
    keyValues.add(<String, String>{
      'key': 'BitsPerComponent',
      'value': '${image.bitsPerComponent}',
    });
    if (image.decodeParameters != null) {
      keyValues.add(<String, String>{
        'key': 'DecodeParms',
        'value': '<<${image.decodeParameters}>>',
      });
    }
    if (image.transparency != null && image.transparency!.isNotEmpty) {
      keyValues.add(<String, String>{
        'key': 'Mask',
        'value': '[${image.transparency!.map((int t) => '$t $t ').join()}]',
      });
    }
    if (hasSMask) {
      image.sMaskObjectId = image.objectId + 1;
      keyValues.add(<String, String>{
        'key': 'SMask',
        'value': '${image.objectId + 1} 0 R',
      });
    }
    _doc.putStream(
      data: uint8ArrayToBinaryString(image.data),
      additionalKeyValues: keyValues,
      alreadyAppliedFilters:
          image.filter == null ? null : <String>['/${image.filter}'],
      objectId: image.objectId,
    );
    _doc.out('endobj');

    if (hasSMask) {
      final int sMaskBitsPerComponent =
          image.sMaskBitsPerComponent ?? image.bitsPerComponent;
      // jsPDF writes the DecodeParms of the soft mask whenever the image has
      // a `filter` key, which PNG images always have (even uncompressed:
      // `/Predictor null`).
      final bool withDecodeParms =
          image.filter != null || image.fileType == 'PNG';
      _putImage(PdfImage(
        data: image.sMask!,
        width: image.width,
        height: image.height,
        colorSpace: ColorSpaces.deviceGray,
        bitsPerComponent: sMaskBitsPerComponent,
        filter: image.filter,
        decodeParameters: withDecodeParms
            ? '/Predictor ${image.predictor} /Colors 1 /BitsPerComponent '
                '$sMaskBitsPerComponent /Columns ${image.width}'
            : null,
      ));
    }

    if (image.colorSpace == ColorSpaces.indexed && image.palette != null) {
      final int paletteId = _doc.newObject();
      _doc.putStream(
        data: uint8ArrayToBinaryString(image.palette!),
        objectId: paletteId,
      );
      _doc.out('endobj');
    }
  }

  void _putFonts() {
    for (final font in _fonts.values) {
      if (_putOnlyUsedFonts && !_usedFonts.containsKey(font.key)) {
        continue;
      }
      final TTFFont? ttfFont = font.metadata['ttf'] as TTFFont?;
      if (ttfFont != null) {
        final FontPutData fontData = FontPutData(
          metadata: ttfFont,
          fontName: font.fontName,
          encoding: font.encoding ?? 'Identity-H',
        );
        if (fontData.encoding == 'Identity-H') {
          writeIdentityHFont(
            font: fontData,
            out: _doc.out,
            newObject: _doc.newObject,
            putStream: ({
              required String data,
              bool addLength1 = false,
              required int objectId,
            }) =>
                _doc.putStream(
              data: data,
              addLength1: addLength1,
              objectId: objectId,
            ),
          );
        } else {
          writeWinAnsiFFont(
            font: fontData,
            out: _doc.out,
            newObject: _doc.newObject,
            putStream: ({
              required String data,
              bool addLength1 = false,
              required int objectId,
            }) =>
                _doc.putStream(
              data: data,
              addLength1: addLength1,
              objectId: objectId,
            ),
          );
        }
        font.objectNumber = fontData.objectNumber ?? -1;
        continue;
      }
      font.objectNumber = _doc.newObject();
      _doc.out('<<');
      _doc.out('/Type /Font');
      _doc.out('/BaseFont /${font.postScriptName}');
      _doc.out('/Subtype /Type1');
      if (font.encoding != null) {
        _doc.out('/Encoding /${font.encoding}');
      }
      _doc.out('/FirstChar 32');
      _doc.out('/LastChar 255');
      _doc.out('>>');
      _doc.out('endobj');
    }
  }

  /// Port of addimage.js `processImageData`.
  PdfImage _processImage(dynamic imageData,
      {String? format, String? alias, String? compression}) {
    // jsPDF: the detected file type wins over the given format, which is
    // only the fallback (`getImageFileTypeByImageData(imageData, format)`).
    final RgbaImageData? rgba = toRgbaImageData(imageData);
    final Uint8List? bytes =
        rgba == null ? _normalizeImageBytes(imageData) : null;
    final String imageType = rgba != null
        ? 'RGBA'
        : getImageFileTypeByImageData(bytes!, format).toUpperCase();

    // jsPDF hashes the binary string of string input, and the typed array
    // otherwise.
    final String imageAlias = alias != null && alias.isNotEmpty
        ? alias
        : '${rgba != null ? sHashCode(rgba.data) : imageData is String ? sHashCode(uint8ArrayToBinaryString(bytes!)) : sHashCode(bytes)}';
    final PdfImage? cached = _imagesByAlias[imageAlias];
    if (cached != null) {
      return cached;
    }

    final PdfImage image = rgba != null
        ? processRGBA(rgba, _images.length, imageAlias)
        : _decodeImage(bytes!, imageType, _images.length, imageAlias,
            _resolveImageCompression(compression));
    _images.add(image);
    _imagesByAlias[imageAlias] = image;
    return image;
  }

  /// jsPDF `addImage` + `checkCompressValue`: without an explicit value,
  /// `'SLOW'` when the document filters include `FlateEncode` (`compress:
  /// true`), else `'NONE'`; unknown values are `'NONE'`.
  PngCompression _resolveImageCompression(String? compression) {
    final String value = compression == null
        ? (_doc.filters.contains('FlateEncode') ? 'SLOW' : 'NONE')
        : compression.toUpperCase();
    switch (value) {
      case 'FAST':
        return PngCompression.fast;
      case 'MEDIUM':
        return PngCompression.medium;
      case 'SLOW':
        return PngCompression.slow;
    }
    return PngCompression.none;
  }

  PdfImage _decodeImage(Uint8List bytes, String imageType, int index,
      String imageAlias, PngCompression compression) {
    if (imageType == 'JPEG' || imageType == 'JPG') {
      final JpegProcessResult? result = processJpeg(
        data: bytes,
        index: index,
        alias: imageAlias,
      );
      if (result == null) {
        throw const FormatException('Invalid JPEG image data.');
      }
      return PdfImage(
        data: result.data,
        width: result.width,
        height: result.height,
        colorSpace: result.colorSpace,
        bitsPerComponent: result.bitsPerComponent,
        filter: result.filter,
        alias: imageAlias,
      )..index = result.index;
    } else if (imageType == 'PNG') {
      final PngProcessResult result = processPNG(
        bytes,
        index: index,
        alias: imageAlias,
        compression: compression,
      );
      return PdfImage(
        data: result.data,
        width: result.width,
        height: result.height,
        colorSpace: result.colorSpace,
        bitsPerComponent: result.bitsPerComponent,
        filter: result.filter,
        decodeParameters: result.decodeParameters,
        sMask: result.sMask,
        palette:
            result.palette == null ? null : Uint8List.fromList(result.palette!),
        transparency: result.mask,
        alias: imageAlias,
      )
        ..index = result.index
        ..predictor = result.predictor
        ..sMaskBitsPerComponent = result.sMaskBitsPerComponent
        ..fileType = 'PNG';
    } else if (imageType == 'BMP') {
      return processBMP(bytes, index, imageAlias);
    } else if (imageType == 'GIF89A' ||
        imageType == 'GIF87A' ||
        imageType == 'GIF') {
      return processGIF89A(bytes, index, imageAlias);
    } else if (imageType == 'WEBP') {
      return processWEBP(bytes, index, imageAlias);
    }
    throw UnsupportedError("addImage does not support files of type "
        "'$imageType', please ensure that a plugin for '$imageType' "
        'support is added.');
  }

  Uint8List _normalizeImageBytes(dynamic imageData) {
    final Uint8List? browserBytes = browser.extractImageBytes(imageData);
    if (browserBytes != null) {
      return browserBytes;
    }
    if (imageData is Uint8List) {
      return imageData;
    }
    if (imageData is ByteBuffer) {
      return Uint8List.view(imageData);
    }
    if (imageData is String) {
      // addimage.js processImageData: a binary string of a known type is
      // used as is; otherwise the (unescaped) string is decoded as a data
      // URL / base64 with atob.
      if (getImageFileTypeByImageData(imageData) != 'UNKNOWN') {
        return binaryStringToUint8Array(imageData);
      }
      final String unescaped = jsUnescape(imageData);
      final String binary = convertBase64ToBinaryString(unescaped, false);
      if (binary.isNotEmpty) {
        return binaryStringToUint8Array(binary);
      }
      // jsPDF would then try loadFile(imageData) (an URL); the Dart port
      // keeps the data as a binary string.
      return binaryStringToUint8Array(unescaped);
    }
    throw ArgumentError.value(imageData, 'imageData',
        'Expected Uint8List, ByteBuffer, data URL, base64, or binary string.');
  }

  void _drawImage(
    PdfImage image,
    double x,
    double y,
    double width,
    double height, {
    double? sourceX,
    double? sourceY,
    double? sourceWidth,
    double? sourceHeight,
    double rotation = 0,
  }) {
    // jsPDF writes the rotation matrix with 4 decimals.
    String rotationMatrix() {
      final double r = rotation * math.pi / 180;
      final double c = math.cos(r);
      final double s = math.sin(r);
      return '${c.toStringAsFixed(4)} ${s.toStringAsFixed(4)} '
          '${(-s).toStringAsFixed(4)} ${c.toStringAsFixed(4)} 0 0 cm';
    }

    if (_apiMode == ApiMode.advanced) {
      // As in jsPDF's addImage: in "advanced" mode coordinates are user
      // space (y down, already scaled by the base-change matrix), and the
      // image is drawn bottom up.
      _doc.out('q');
      if (rotation != 0) {
        _doc.out('1 0 0 1 ${_hpf(x)} ${_hpf(y + height)} cm');
        _doc.out(rotationMatrix());
        _doc.out('${_hpf(width)} 0 0 ${_hpf(height)} 0 0 cm');
      } else {
        _doc.out(
            '${_hpf(width)} 0 0 ${_hpf(height)} ${_hpf(x)} ${_hpf(y + height)} cm');
      }
      _doc.out('1 0 0 -1 0 0 cm');
      _doc.out('/I${image.index} Do');
      _doc.out('Q');
      return;
    }
    double originX = x * _scaleFactor;
    double originY = (getPageHeight() - y - height) * _scaleFactor;
    final double scaledWidth = width * _scaleFactor;
    final double scaledHeight = height * _scaleFactor;

    final bool crop = sourceX != null &&
        sourceY != null &&
        sourceWidth != null &&
        sourceHeight != null &&
        sourceWidth > 0 &&
        sourceHeight > 0;

    _doc.out('q');
    if (rotation != 0) {
      // Translate to the bottom-left corner, rotate, then draw at the
      // origin of the rotated space.
      _doc.out('1 0 0 1 ${_hpf(originX)} ${_hpf(originY)} cm');
      _doc.out(rotationMatrix());
      originX = 0;
      originY = 0;
    }
    if (crop) {
      _doc.out(
          '${_hpf(originX)} ${_hpf(originY)} ${_hpf(scaledWidth)} ${_hpf(scaledHeight)} re W n');
      final double cropScaleX = width / sourceWidth;
      final double cropScaleY = height / sourceHeight;
      final double croppedWidth = image.width * cropScaleX * _scaleFactor;
      final double croppedHeight = image.height * cropScaleY * _scaleFactor;
      final double cropX = originX - sourceX * cropScaleX * _scaleFactor;
      final double cropY = originY + sourceY * cropScaleY * _scaleFactor;
      _doc.out(
          '${_hpf(croppedWidth)} 0 0 ${_hpf(croppedHeight)} ${_hpf(cropX)} ${_hpf(cropY)} cm');
    } else if (rotation != 0) {
      // jsPDF writes the scale of a rotated image with a literal "0 0".
      _doc.out('${_hpf(scaledWidth)} 0 0 ${_hpf(scaledHeight)} 0 0 cm');
    } else {
      _doc.out(
          '${_hpf(scaledWidth)} 0 0 ${_hpf(scaledHeight)} ${_hpf(originX)} ${_hpf(originY)} cm');
    }
    _doc.out('/I${image.index} Do');
    _doc.out('Q');
  }

  Object _getBlob(String data) => browser.createPdfBlob(_getArrayBuffer(data));

  /// Wraps a binary string (one byte per character) in an `application/pdf`
  /// `Blob` (`getBlob` interno do jsPDF). Browser only: throws
  /// [UnsupportedError] elsewhere.
  Object getBlob(String data) => _getBlob(data);

  /// Converte uma string binária (um byte por caractere) em `ByteBuffer`
  /// (`getArrayBuffer` interno do jsPDF).
  ByteBuffer getArrayBuffer(String data) => _getArrayBuffer(data);

  List<int> _decodeFontFile(String file) {
    if (file.length >= 4 &&
        file.codeUnitAt(0) == 0x00 &&
        file.codeUnitAt(1) == 0x01 &&
        file.codeUnitAt(2) == 0x00 &&
        file.codeUnitAt(3) == 0x00) {
      return file.codeUnits.map((int codeUnit) => codeUnit & 0xff).toList();
    }
    final bool hasWhitespace = file.contains(' ') ||
        file.contains('\n') ||
        file.contains('\r') ||
        file.contains('\t');
    final String compact =
        hasWhitespace ? file.replaceAll(RegExp(r'\s+'), '') : file;
    // The browser's atob is much faster than dart:convert with dart2js.
    return browser.nativeBase64Decode(compact) ?? base64.decode(compact);
  }

  ByteBuffer _getArrayBuffer(String data) {
    final len = data.length;
    final ab = Uint8List(len);
    for (var i = 0; i < len; i++) {
      ab[i] = data.codeUnitAt(i) & 0xFF;
    }
    return ab.buffer;
  }

  void _putResourceDictionary(int resourcesOid, int objectOid) {
    _doc.newObjectDeferredBegin(resourcesOid, doOutput: true);
    _doc.out('<<');
    _doc.out('/ProcSet [/PDF /Text /ImageB /ImageC /ImageI]');

    // Fonts
    _doc.out('/Font <<');
    for (final PdfFont font in _fonts.values) {
      if (_putOnlyUsedFonts && !_usedFonts.containsKey(font.key)) {
        continue;
      }
      _doc.out('/${font.key} ${font.objectNumber} 0 R');
    }
    for (final MapEntry<String, int> entry
        in (_resourceObjects['Font'] ?? const <String, int>{}).entries) {
      _doc.out('/${entry.key} ${entry.value} 0 R');
    }
    _doc.out('>>');

    // Shading patterns
    final Map<String, int> extraShadings =
        _resourceObjects['Shading'] ?? const <String, int>{};
    if (_patterns.isNotEmpty || extraShadings.isNotEmpty) {
      _doc.out('/Shading <<');
      for (final MapEntry<String, PdfPattern> entry in _patterns.entries) {
        if (entry.value is ShadingPattern && entry.value.objectNumber >= 0) {
          _doc.out('/${entry.key} ${entry.value.objectNumber} 0 R');
        }
      }
      for (final MapEntry<String, int> entry in extraShadings.entries) {
        _doc.out('/${entry.key} ${entry.value} 0 R');
      }
      _events.publish('putShadingPatternDict');
      _doc.out('>>');
    }

    // Tiling patterns (only objects defined before [objectOid])
    final Map<String, int> extraPatterns =
        _resourceObjects['Pattern'] ?? const <String, int>{};
    if (_patterns.isNotEmpty || extraPatterns.isNotEmpty) {
      _doc.out('/Pattern <<');
      for (final MapEntry<String, PdfPattern> entry in _patterns.entries) {
        if (entry.value is TilingPattern &&
            entry.value.objectNumber >= 0 &&
            entry.value.objectNumber < objectOid) {
          _doc.out('/${entry.key} ${entry.value.objectNumber} 0 R');
        }
      }
      for (final MapEntry<String, int> entry in extraPatterns.entries) {
        if (entry.value < objectOid) {
          _doc.out('/${entry.key} ${entry.value} 0 R');
        }
      }
      _events.publish('putTilingPatternDict');
      _doc.out('>>');
    }

    // ExtGState
    final Map<String, int> extraGStates =
        _resourceObjects['ExtGState'] ?? const <String, int>{};
    if (_gStates.isNotEmpty || extraGStates.isNotEmpty) {
      _doc.out('/ExtGState <<');
      for (final MapEntry<String, GState> entry in _gStates.entries) {
        if (entry.value.objectNumber >= 0) {
          _doc.out('/${entry.key} ${entry.value.objectNumber} 0 R');
        }
      }
      for (final MapEntry<String, int> entry in extraGStates.entries) {
        _doc.out('/${entry.key} ${entry.value} 0 R');
      }
      _events.publish('putGStateDict');
      _doc.out('>>');
    }

    // XObjects (form objects, imagens, ...)
    _doc.out('/XObject <<');
    for (final _FormObject formObject in _renderTargets.values) {
      if (formObject.objectNumber >= 0) {
        _doc.out('/${formObject.id} ${formObject.objectNumber} 0 R');
      }
    }
    for (final PdfImage image in _images) {
      _doc.out('/I${image.index} ${image.objectId} 0 R');
    }
    for (final MapEntry<String, int> entry
        in (_resourceObjects['XObject'] ?? const <String, int>{}).entries) {
      _doc.out('/${entry.key} ${entry.value} 0 R');
    }
    _events.publish('putXobjectDict');
    _doc.out('>>');

    const Set<String> handledCategories = <String>{
      'Font',
      'Shading',
      'Pattern',
      'ExtGState',
      'XObject',
    };
    for (final MapEntry<String, Map<String, int>> category
        in _resourceObjects.entries) {
      if (handledCategories.contains(category.key) || category.value.isEmpty) {
        continue;
      }
      _doc.out('/${category.key} <<');
      for (final MapEntry<String, int> entry in category.value.entries) {
        _doc.out('/${entry.key} ${entry.value} 0 R');
      }
      _doc.out('>>');
    }
    _events.publish('putResourceDictionary');
    _doc.out('>>');
    _doc.out('endobj');
  }

  // ==========================================================================
  // Internal API (para uso dos módulos/plugins)
  // ==========================================================================

  /// Acesso interno para os módulos.
  PdfDocumentBuilder get internal => _doc;

  /// Filtros aplicados aos streams (`getFilters` do jsPDF): as opções
  /// `filters`, ou `['FlateEncode']` com `compress: true`.
  List<String> getFilters() => _doc.filters;

  /// Tamanho da página atual (`internal.pageSize` do jsPDF).
  PdfPageSize get pageSize => PdfPageSize._(this);

  /// Barramento de eventos do documento.
  PubSub get events => _events;

  /// Fator de escala (pontos por unidade do documento).
  double get scaleFactor => _scaleFactor;

  /// Espaçamento entre caracteres atual (ver [getCharSpace]).
  double get charSpace => getCharSpace();

  /// Cor de texto atual como operador PDF (ex: `0 g`).
  String get textColor => _textColor;

  /// Fator de altura de linha atual.
  double get lineHeightFactor => _lineHeightFactor;

  /// Emite operadores PDF brutos na página atual.
  ///
  /// Usado por módulos portados que já produzem operadores PDF válidos.
  JsPdf addRawContent(String content) {
    _doc.out(content);
    return this;
  }
}
