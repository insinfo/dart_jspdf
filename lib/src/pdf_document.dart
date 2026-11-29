import 'pdf_security.dart';
import 'pubsub.dart';
import 'modules/filters.dart';
import 'utils.dart';

/// Construtor de objetos e estrutura interna do documento PDF.
///
/// Gerencia a criação de objetos PDF, tabela xref, streams,
/// e a montagem final do documento.
///
/// Portado das funções internas do jspdf.js:
/// newObject, newObjectDeferred, putStream, putPages, buildDocument, etc.

/// Representa uma caixa delimitadora de página PDF.
/// Package version, written as `/Producer (jsPDF <version>)` like jsPDF's
/// `jsPDF.version`.
const String jsPdfVersion = '2.0.0';

class MediaBox {
  double bottomLeftX;
  double bottomLeftY;
  double topRightX;
  double topRightY;

  MediaBox(this.bottomLeftX, this.bottomLeftY, this.topRightX, this.topRightY);

  MediaBox.fromDimensions(double width, double height)
      : bottomLeftX = 0,
        bottomLeftY = 0,
        topRightX = width,
        topRightY = height;

  MediaBox clone() => MediaBox(bottomLeftX, bottomLeftY, topRightX, topRightY);
}

/// Contexto de uma página no documento PDF.
class PageContext {
  /// Número do objeto da página.
  int objId = 0;

  /// Número do objeto de conteúdo da página.
  int contentsObjId = 0;

  /// Caixa de mídia (tamanho da página).
  MediaBox mediaBox;

  /// Caixas opcionais de recorte.
  MediaBox? cropBox;
  MediaBox? bleedBox;
  MediaBox? trimBox;
  MediaBox? artBox;

  /// Unidade do usuário (padrão 1.0).
  double userUnit;

  /// Anotações da página.
  ///
  /// Cada entrada contém a chave `'pdf'`, cujo valor pode ser uma `String`
  /// (dicionário inline ou referência `n 0 R`) ou uma função
  /// `String Function()` avaliada no momento da montagem do documento — útil
  /// quando a anotação referencia números de objetos só conhecidos durante o
  /// build (ex.: destinos de página, widgets de AcroForm).
  List<Map<String, dynamic>> annotations = [];

  /// Último modo de renderização de texto (`Tr`) usado nesta página, ou -1.
  int usedRenderingMode = -1;

  PageContext({required this.mediaBox, this.userUnit = 1.0});
}

/// Estado salvo de um destino de renderização (página do documento, form
/// XObject ou tiling pattern). Usado por [PdfDocumentBuilder.beginRenderTarget]
/// e [PdfDocumentBuilder.endRenderTarget].
class PdfRenderTargetState {
  final List<List<String>> _pages;
  final List<PageContext?> _pagesContext;
  final int _currentPage;
  final List<String> _outputDestination;

  PdfRenderTargetState._(
    this._pages,
    this._pagesContext,
    this._currentPage,
    this._outputDestination,
  );
}

/// Objeto adicional emitido após as páginas (ver
/// [PdfDocumentBuilder.newAdditionalObject]).
class PdfAdditionalObject {
  /// Número do objeto PDF reservado.
  final int objId;

  /// Conteúdo do objeto (sem `N 0 obj`/`endobj`).
  String content = '';

  PdfAdditionalObject({required this.objId});
}

/// Mecanismo de construção de documentos PDF.
///
/// Mantém o estado de objetos, offsets, conteúdo e permite
/// montar o documento completo (header, pages, xref, trailer).
class PdfDocumentBuilder {
  int _objectNumber = 0;
  final List<dynamic> _offsets = []; // int ou Function
  final List<String> _content = [];
  int _contentLength = 0;
  final List<PdfAdditionalObject> _additionalObjects = [];

  List<List<String>> _pages = [[]]; // index 0 unused (1-based)
  List<PageContext?> _pagesContext = [null]; // index 0 unused

  int _currentPage = 0;
  bool _hasCustomDestination = false;
  List<String> _outputDestination;

  late int _rootDictionaryObjId;
  late int _resourceDictionaryObjId;

  final String Function(num) _hpf;
  String _pdfVersion;

  /// Versão PDF escrita por [putHeader] (`setPdfVersion` do jsPDF).
  String get pdfVersion => _pdfVersion;
  set pdfVersion(String value) => _pdfVersion = value;

  /// jsPDF's document `filters` (`options.filters`, or `['FlateEncode']`
  /// when `compress` is `true`), applied by [putStream] to every stream
  /// that does not pass its own `filters`.
  List<String> filters;

  /// Barramento de eventos opcional usado para notificar plugins durante a
  /// montagem do documento (`buildDocument`, `putPage`, `postPutPages`,
  /// `putAdditionalObjects`, `postPutAdditionalObjects`, `putCatalog`).
  PubSub? events;

  /// Quando `true`, acrescenta `Q` ao final do conteúdo de cada página
  /// (equilibra o `q` emitido pelo modo de API avançado do jsPDF quando o
  /// usuário não voltou ao modo compatível antes de gerar o documento).
  bool balanceGraphicsStateOnPages = false;

  PdfSecurity? _security;

  /// Segurança ativa durante a montagem atual do documento (ou `null`).
  PdfSecurity? get security => _security;

  /// Retorna a função de criptografia para strings/streams do objeto
  /// [objectId] (identidade quando o documento não é criptografado).
  String Function(String) getEncryptor(int objectId) {
    final PdfSecurity? security = _security;
    if (security == null) {
      return (String data) => data;
    }
    return security.encryptor(objectId, 0);
  }

  PdfDocumentBuilder({
    String pdfVersion = '1.3',
    String Function(num)? hpf,
    bool compress = false,
    List<String>? filters,
  })  : _pdfVersion = pdfVersion,
        _hpf = hpf ?? createHpf(16),
        filters = filters ?? (compress ? <String>['FlateEncode'] : <String>[]),
        _outputDestination = [] {
    _outputDestination = _content;
    _rootDictionaryObjId = newObjectDeferred();
    _resourceDictionaryObjId = newObjectDeferred();
  }

  // --- Object Management ---

  /// Cria um novo objeto PDF e emite seu cabeçalho.
  int newObject() {
    final oid = newObjectDeferred();
    newObjectDeferredBegin(oid, doOutput: true);
    return oid;
  }

  /// Reserva um ID de objeto sem emitir dados.
  int newObjectDeferred() {
    _objectNumber++;
    // Armazena uma função que retorna contentLength no momento do cálculo
    while (_offsets.length <= _objectNumber) {
      _offsets.add(null);
    }
    _offsets[_objectNumber] = () => _contentLength;
    return _objectNumber;
  }

  /// Marca o início de um objeto reservado.
  /// Último objeto aberto com `obj` (alvo padrão da criptografia de streams).
  int _currentObjectId = 0;

  /// Número do objeto atualmente sendo emitido.
  int get currentObjectId => _currentObjectId;

  int newObjectDeferredBegin(int oid, {bool doOutput = false}) {
    while (_offsets.length <= oid) {
      _offsets.add(null);
    }
    _offsets[oid] = _contentLength;
    if (doOutput) {
      _currentObjectId = oid;
      out('$oid 0 obj');
    }
    return oid;
  }

  /// Cria um objeto adicional (emitido após as páginas, em
  /// [putAdditionalObjects]).
  PdfAdditionalObject newAdditionalObject() {
    final int objId = newObjectDeferred();
    final PdfAdditionalObject obj = PdfAdditionalObject(objId: objId);
    _additionalObjects.add(obj);
    return obj;
  }

  // --- Output ---

  /// Adiciona uma string ao destino de saída atual.
  void out(String string) {
    _contentLength += string.length + 1;
    _outputDestination.add(string);
  }

  /// Escreve múltiplos argumentos como uma linha.
  void write(List<String> values) {
    out(values.join(' '));
  }

  /// Define destino de saída customizado.
  void setCustomOutputDestination(List<String> destination) {
    _hasCustomDestination = true;
    _outputDestination = destination;
  }

  /// Define destino de saída (respeitando destino custom).
  void setOutputDestination(List<String> destination) {
    if (!_hasCustomDestination) {
      _outputDestination = destination;
    }
  }

  /// Reseta destino de saída para o content principal.
  void resetCustomOutputDestination() {
    _hasCustomDestination = false;
    _outputDestination = _content;
  }

  // --- Page Management ---

  int get currentPage => _currentPage;
  int get objectNumber => _objectNumber;
  int get rootDictionaryObjId => _rootDictionaryObjId;
  int get resourceDictionaryObjId => _resourceDictionaryObjId;

  List<List<String>> get pages => _pages;
  List<PageContext?> get pagesContext => _pagesContext;

  /// Adiciona uma nova página ao final do documento e a torna ativa.
  void addPage(MediaBox mediaBox, {double userUnit = 1.0}) {
    _pages.add([]);
    _pagesContext.add(PageContext(mediaBox: mediaBox, userUnit: userUnit));
    _currentPage = _pages.length - 1;
    setOutputDestination(_pages[_currentPage]);
  }

  int get numberOfPages => _pages.length - 1; // -1 porque index 0 não é usado

  /// Torna a página [pageNumber] (1-based) ativa e direciona a saída para ela.
  void setPage(int pageNumber) {
    if (pageNumber > 0 && pageNumber <= numberOfPages) {
      _currentPage = pageNumber;
      setOutputDestination(_pages[_currentPage]);
    }
  }

  /// Remove a página [pageNumber] (1-based).
  void deletePage(int pageNumber) {
    if (pageNumber > 0 && pageNumber <= numberOfPages) {
      _pages.removeAt(pageNumber);
      _pagesContext.removeAt(pageNumber);
      if (_currentPage > numberOfPages) {
        _currentPage = numberOfPages;
      }
      setPage(_currentPage);
    }
  }

  /// Move a página [targetPage] para a posição [beforePage] (ambos 1-based)
  /// e torna-a ativa, como `movePage` do jsPDF.
  void movePage(int targetPage, int beforePage) {
    if (targetPage < 1 ||
        targetPage > numberOfPages ||
        beforePage < 1 ||
        beforePage > numberOfPages ||
        targetPage == beforePage) {
      return;
    }
    final List<String> page = _pages.removeAt(targetPage);
    final PageContext? context = _pagesContext.removeAt(targetPage);
    _pages.insert(beforePage, page);
    _pagesContext.insert(beforePage, context);
    setPage(beforePage);
  }

  /// Salva o destino de renderização atual e inicia um novo destino com uma
  /// única página de tamanho [mediaBox] (form XObjects e tiling patterns).
  PdfRenderTargetState beginRenderTarget(MediaBox mediaBox) {
    final PdfRenderTargetState state = PdfRenderTargetState._(
      _pages,
      _pagesContext,
      _currentPage,
      _outputDestination,
    );
    _pages = <List<String>>[<String>[]];
    _pagesContext = <PageContext?>[null];
    _currentPage = 0;
    addPage(mediaBox);
    return state;
  }

  /// Finaliza o destino de renderização iniciado por [beginRenderTarget],
  /// restaura [state] e retorna o conteúdo gravado no destino encerrado.
  List<String> endRenderTarget(PdfRenderTargetState state) {
    final List<String> recorded = _pages.length > 1 ? _pages[1] : <String>[];
    _pages = state._pages;
    _pagesContext = state._pagesContext;
    _currentPage = state._currentPage;
    _outputDestination = state._outputDestination;
    return recorded;
  }

  // --- Stream ---

  /// Emite um stream PDF com dados e filtros.
  void putStream({
    String data = '',
    List<String>? filters,
    List<String>? alreadyAppliedFilters,
    bool addLength1 = false,
    int? objectId,
    List<Map<String, String>>? additionalKeyValues,
    String Function(String)? encryptor,
  }) {
    // Como no jsPDF, streams são criptografados com a chave do objeto que os
    // contém quando o documento é protegido, mesmo que o chamador não passe
    // um encryptor explícito (fontes, patterns, form XObjects de plugins).
    final String Function(String) effectiveEncryptor =
        encryptor ?? getEncryptor(objectId ?? _currentObjectId);
    final keyValues = <Map<String, String>>[
      ...?additionalKeyValues,
    ];

    // jsPDF: `alreadyAppliedFilters` are written as `/Name` after the
    // reverse chain of the document filters.
    final List<String> applied = <String>[
      for (final String f in alreadyAppliedFilters ?? const <String>[])
        f.startsWith('/') ? f : '/$f',
    ];
    List<String> chain = filters ?? this.filters;
    if (applied.contains('/FlateDecode')) {
      // Data that is already deflated is not deflated again (jsPDF's
      // putImage removes FlateEncode from the filters for images).
      chain = <String>[
        for (final String f in chain)
          if (f != 'FlateEncode' && f != '/FlateEncode') f,
      ];
    }
    final FilterResult processed = processDataByFilters(data, chain);
    final String processedData = processed.data;

    final valueOfLength1 = data.length;

    if (processedData.isNotEmpty) {
      keyValues
          .add({'key': 'Length', 'value': processedData.length.toString()});
      if (addLength1) {
        keyValues.add({'key': 'Length1', 'value': valueOfLength1.toString()});
      }
    }

    // jsPDF concatenates the reverse chain and the applied filters without
    // a separator (`/ASCIIHexDecode/FlateDecode`).
    final String filterAsString = processed.reverseChain + applied.join(' ');

    if (filterAsString.isNotEmpty) {
      final slashCount = '/'.allMatches(filterAsString).length;
      if (slashCount == 1) {
        keyValues.add({'key': 'Filter', 'value': filterAsString});
      } else {
        keyValues.add({'key': 'Filter', 'value': '[$filterAsString]'});
        // One `null` DecodeParms entry per filter of the reverse chain.
        final int chainLength = '/'.allMatches(processed.reverseChain).length;
        for (int j = 0; j < keyValues.length; j++) {
          if (keyValues[j]['key'] == 'DecodeParms') {
            keyValues[j] = <String, String>{
              'key': 'DecodeParms',
              'value': '[${<String>[
                for (int i = 0; i < chainLength; i++) 'null',
                keyValues[j]['value']!,
              ].join(' ')}]',
            };
          }
        }
      }
    }

    out('<<');
    for (final kv in keyValues) {
      out('/${kv['key']} ${kv['value']}');
    }
    out('>>');
    if (processedData.isNotEmpty) {
      out('stream');
      out(effectiveEncryptor(processedData));
      out('endstream');
    }
  }

  // --- Build Document ---

  /// Emite uma única página no documento.
  int putPage(int pageNumber, {PdfSecurity? security}) {
    final ctx = _pagesContext[pageNumber]!;
    final data = _pages[pageNumber];

    newObjectDeferredBegin(ctx.objId, doOutput: true);
    out('<</Type /Page');
    out('/Parent $_rootDictionaryObjId 0 R');
    out('/Resources $_resourceDictionaryObjId 0 R');
    out(
      '/MediaBox [${_parseFloat(_hpf(ctx.mediaBox.bottomLeftX))} '
      '${_parseFloat(_hpf(ctx.mediaBox.bottomLeftY))} '
      '${_hpf(ctx.mediaBox.topRightX)} '
      '${_hpf(ctx.mediaBox.topRightY)}]',
    );

    if (ctx.cropBox != null) {
      out(
        '/CropBox [${_hpf(ctx.cropBox!.bottomLeftX)} '
        '${_hpf(ctx.cropBox!.bottomLeftY)} '
        '${_hpf(ctx.cropBox!.topRightX)} '
        '${_hpf(ctx.cropBox!.topRightY)}]',
      );
    }
    if (ctx.bleedBox != null) {
      out(
        '/BleedBox [${_hpf(ctx.bleedBox!.bottomLeftX)} '
        '${_hpf(ctx.bleedBox!.bottomLeftY)} '
        '${_hpf(ctx.bleedBox!.topRightX)} '
        '${_hpf(ctx.bleedBox!.topRightY)}]',
      );
    }
    if (ctx.trimBox != null) {
      out(
        '/TrimBox [${_hpf(ctx.trimBox!.bottomLeftX)} '
        '${_hpf(ctx.trimBox!.bottomLeftY)} '
        '${_hpf(ctx.trimBox!.topRightX)} '
        '${_hpf(ctx.trimBox!.topRightY)}]',
      );
    }
    if (ctx.artBox != null) {
      out(
        '/ArtBox [${_hpf(ctx.artBox!.bottomLeftX)} '
        '${_hpf(ctx.artBox!.bottomLeftY)} '
        '${_hpf(ctx.artBox!.topRightX)} '
        '${_hpf(ctx.artBox!.topRightY)}]',
      );
    }

    if (ctx.userUnit != 1.0) {
      out('/UserUnit ${ctx.userUnit}');
    }

    if (ctx.annotations.isNotEmpty) {
      // Como o annotations.js do jsPDF: `/Annots [`, uma entrada por linha
      // e `]`.
      final List<String> annotationObjects = ctx.annotations
          .map((Map<String, dynamic> annotation) {
            final Object? pdf = annotation['pdf'];
            if (pdf is String Function()) {
              return pdf();
            }
            return pdf?.toString() ?? '';
          })
          .where((String value) => value.isNotEmpty)
          .toList();
      if (annotationObjects.isNotEmpty) {
        out('/Annots [');
        annotationObjects.forEach(out);
        out(']');
      }
    }

    out('/Contents ${ctx.contentsObjId} 0 R');
    events?.publish('putPageDictionary', <dynamic>[pageNumber, ctx]);
    out('>>');
    out('endobj');
    events?.publish('putPage', <dynamic>[pageNumber, ctx]);

    // Conteúdo da página
    String pageContent = data.join('\n');
    if (balanceGraphicsStateOnPages) {
      pageContent += '\nQ';
    }

    newObjectDeferredBegin(ctx.contentsObjId, doOutput: true);
    putStream(
      data: pageContent,
      objectId: ctx.contentsObjId,
      encryptor: security?.encryptor(ctx.contentsObjId, 0),
    );
    out('endobj');

    return ctx.objId;
  }

  /// Emite todas as páginas.
  List<int> putPages({PdfSecurity? security}) {
    final pageObjectNumbers = <int>[];

    // Reserva IDs
    for (var n = 1; n <= numberOfPages; n++) {
      _pagesContext[n]!.objId = newObjectDeferred();
      _pagesContext[n]!.contentsObjId = newObjectDeferred();
    }

    // Emite cada página
    for (var n = 1; n <= numberOfPages; n++) {
      pageObjectNumbers.add(putPage(n, security: security));
    }

    // Emite dicionário de páginas raiz
    newObjectDeferredBegin(_rootDictionaryObjId, doOutput: true);
    out('<</Type /Pages');
    final kids = '/Kids [${pageObjectNumbers.map((id) => '$id 0 R ').join()}]';
    out(kids);
    out('/Count $numberOfPages');
    out('>>');
    out('endobj');
    events?.publish('postPutPages', <dynamic>[pageObjectNumbers]);

    return pageObjectNumbers;
  }

  /// Emite objetos adicionais.
  void putAdditionalObjects() {
    events?.publish('putAdditionalObjects');
    for (final obj in _additionalObjects) {
      newObjectDeferredBegin(obj.objId, doOutput: true);
      out(obj.content);
      out('endobj');
    }
    events?.publish('postPutAdditionalObjects');
  }

  /// Emite o cabeçalho PDF.
  void putHeader() {
    out('%PDF-$_pdfVersion');
    out('%\xBA\xDF\xAC\xE0');
  }

  /// Emite o Info dictionary.
  void putEncryption(PdfSecurity security) {
    newObject();
    out(security.encryptionDictionary(objectNumber));
    out('endobj');
  }

  void putInfo({
    Map<String, String>? documentProperties,
    required String creationDate,
    PdfSecurity? security,
  }) {
    final int infoObjectId = newObject();
    final enc = security?.encryptor(infoObjectId, 0) ?? (String d) => d;
    out('<<');
    out('/Producer (${pdfEscape(enc('jsPDF $jsPdfVersion'))})');
    if (documentProperties != null) {
      for (final entry in documentProperties.entries) {
        if (entry.value.isNotEmpty) {
          final key = entry.key[0].toUpperCase() + entry.key.substring(1);
          // Text strings outside Latin-1 become UTF-16BE with a BOM
          // (jsPDF's pdfEscape → to8bitStream), converted before the
          // encryption so encrypted documents keep them intact.
          out('/$key (${pdfEscape(enc(to8bitStream(entry.value)))})');
        }
      }
    }
    out('/CreationDate (${pdfEscape(enc(creationDate))})');
    out('>>');
    out('endobj');
  }

  /// Emite o catálogo PDF.
  void putCatalog({
    String? zoomMode,
    String? layoutMode,
    String? pageMode,
    String? languageCode,
    int? metadataObjectNumber,
  }) {
    newObject();
    out('<<');
    out('/Type /Catalog');
    out('/Pages $_rootDictionaryObjId 0 R');

    // Zoom
    final zoom = zoomMode ?? 'fullwidth';
    switch (zoom) {
      case 'fullwidth':
        out('/OpenAction [3 0 R /FitH null]');
        break;
      case 'fullheight':
        out('/OpenAction [3 0 R /FitV null]');
        break;
      case 'fullpage':
        out('/OpenAction [3 0 R /Fit]');
        break;
      case 'original':
        out('/OpenAction [3 0 R /XYZ null null 1]');
        break;
      default:
        var pcn = zoom;
        if (pcn.endsWith('%')) {
          // jsPDF: parseInt(zoomMode) / 100 (integer part only).
          final zoomNum =
              int.parse(RegExp(r'^\d*').stringMatch(pcn)!.padLeft(1, '0')) /
                  100;
          out('/OpenAction [3 0 R /XYZ null null ${f2(zoomNum)}]');
        } else {
          final zoomNum = double.tryParse(pcn);
          if (zoomNum != null) {
            out('/OpenAction [3 0 R /XYZ null null ${f2(zoomNum)}]');
          }
        }
    }

    // Layout
    final layout = layoutMode ?? 'continuous';
    switch (layout) {
      case 'continuous':
        out('/PageLayout /OneColumn');
        break;
      case 'single':
        out('/PageLayout /SinglePage');
        break;
      case 'two':
      case 'twoleft':
        out('/PageLayout /TwoColumnLeft');
        break;
      case 'tworight':
        out('/PageLayout /TwoColumnRight');
        break;
    }

    // Page mode
    if (pageMode != null) {
      out('/PageMode /$pageMode');
    }

    if (languageCode != null) {
      out('/Lang (${pdfEscape(languageCode)})');
    }

    if (metadataObjectNumber != null && metadataObjectNumber > 0) {
      out('/Metadata $metadataObjectNumber 0 R');
    }

    events?.publish('putCatalog');
    out('>>');
    out('endobj');
  }

  /// Emite a tabela xref.
  void putXRef() {
    const p = '0000000000';

    out('xref');
    out('0 ${_objectNumber + 1}');
    out('0000000000 65535 f ');

    for (var i = 1; i <= _objectNumber; i++) {
      if (i < _offsets.length && _offsets[i] != null) {
        int offset;
        if (_offsets[i] is Function) {
          offset = (_offsets[i] as Function)() as int;
        } else {
          offset = _offsets[i] as int;
        }
        out('${(p + offset.toString()).substring((p + offset.toString()).length - 10)} 00000 n ');
      } else {
        out('0000000000 00000 n ');
      }
    }
  }

  /// Emite o trailer.
  void putTrailer({required String fileId, int? encryptionOid}) {
    out('trailer');
    out('<<');
    out('/Size ${_objectNumber + 1}');
    out('/Root $_objectNumber 0 R');
    out('/Info ${_objectNumber - 1} 0 R');
    if (encryptionOid != null) {
      out('/Encrypt $encryptionOid 0 R');
    }
    out('/ID [ <$fileId> <$fileId> ]');
    out('>>');
  }

  /// Reconstrói o documento completamente (reset + build).
  void resetDocument() {
    _objectNumber = 0;
    _contentLength = 0;
    _content.clear();
    _offsets.clear();
    _additionalObjects.clear();
    _rootDictionaryObjId = newObjectDeferred();
    _resourceDictionaryObjId = newObjectDeferred();
  }

  /// Monta e retorna o documento PDF completo como string.
  String buildDocument({
    required String fileId,
    required String creationDate,
    Map<String, String>? documentProperties,
    String? zoomMode,
    String? layoutMode,
    String? pageMode,
    String? languageCode,
    void Function()? putResourcesCallback,
    PdfSecurity? security,

    /// Optional XMP metadata content string (already built by [buildXmpContent]).
    String? xmpMetadataContent,
  }) {
    resetDocument();
    _security = security;
    setOutputDestination(_content);
    events?.publish('buildDocument');

    putHeader();
    putPages(security: security);
    putAdditionalObjects();

    // Recursos (fontes, images, etc.) — delegado via callback
    putResourcesCallback?.call();

    int? encryptionOid;
    if (security != null) {
      putEncryption(security);
      encryptionOid = objectNumber;
    }

    // XMP Metadata stream (emitted before Info/Catalog so object numbers are known)
    int? metadataObjectNumber;
    if (xmpMetadataContent != null && xmpMetadataContent.isNotEmpty) {
      metadataObjectNumber = newObject();
      out('<< /Type /Metadata /Subtype /XML /Length ${xmpMetadataContent.length} >>');
      out('stream');
      out(xmpMetadataContent);
      out('endstream');
      out('endobj');
    }

    putInfo(
      documentProperties: documentProperties,
      creationDate: creationDate,
      security: security,
    );
    putCatalog(
      zoomMode: zoomMode,
      layoutMode: layoutMode,
      pageMode: pageMode,
      languageCode: languageCode,
      metadataObjectNumber: metadataObjectNumber,
    );

    final offsetOfXRef = _contentLength;
    putXRef();
    putTrailer(fileId: fileId, encryptionOid: encryptionOid);
    out('startxref');
    out('$offsetOfXRef');
    out('%%EOF');

    if (_currentPage > 0 && _currentPage < _pages.length) {
      setOutputDestination(_pages[_currentPage]);
    }
    _security = null;

    return _content.join('\n');
  }

  /// `parseFloat(hpf(x))` stringified as JavaScript does (`0`, not `0.0`).
  String _parseFloat(String value) {
    final double v = double.parse(value);
    if (v == v.truncateToDouble() && v.abs() < 1e21) {
      return v.toInt().toString();
    }
    return v.toString();
  }
}
