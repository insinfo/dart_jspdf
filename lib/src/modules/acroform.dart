/// Plugin AcroForm: formulários interativos PDF.
///
/// Suporta campos de texto, senha, caixas de lista/combinação, botões
/// (push, radio, checkbox), fluxos de aparência (`/AP`) e o dicionário
/// `/AcroForm` do catálogo (com `/Fields` e, opcionalmente, `/DA` e
/// `/NeedAppearances`).
///
/// Portado de modules/acroform.js do jsPDF.
///
/// Diferenças intencionais em relação ao original JavaScript:
/// - todo o estado é por documento (`JsPdf.pluginData`), nunca global;
/// - `output()` pode ser chamado várias vezes: números de objetos são
///   reatribuídos a cada montagem;
/// - campos de senha mascaram o valor no fluxo de aparência;
/// - opções de rádio criadas por [AcroFormRadioButton.createOption] já
///   nascem com a aparência nomeada pela opção.
library;

import 'dart:math' as math;

import '../color.dart';
import '../fonts.dart';
import '../jspdf.dart';
import '../libs/ttffont.dart';
import '../pdf_document.dart';
import '../utils.dart';
import 'standard_fonts_metrics.dart';

// ===========================================================================
// Helpers
// ===========================================================================

/// Formata um número como o `Number.prototype.toString` do JavaScript
/// (inteiros sem casa decimal, `-0` como `0`).
String _num(num value) {
  if (value.isFinite && value == value.roundToDouble()) {
    return value.round().toString();
  }
  return value.toString();
}

/// Equivalente a `Number.prototype.toFixed`.
String _fixed(num value, int digits) => value.toStringAsFixed(digits);

/// Equivalente a `Number(value.toFixed(digits))` do JavaScript.
double _roundTo(num value, int digits) =>
    double.parse(value.toStringAsFixed(digits));

/// Assinatura de uma função que cifra uma string PDF para um objeto.
typedef AcroFormEncryptor = String Function(String data);

String _identity(String data) => data;

/// Retorna o cifrador (RC4 por objeto) de [objectId] em [doc]; identidade
/// quando o documento não é criptografado ou fora de uma montagem.
AcroFormEncryptor _encryptorFor(JsPdf? doc, int objectId) =>
    doc == null ? _identity : doc.internal.getEncryptor(objectId);

/// Utilitários de baixo nível do AcroForm (`jsPDF.API.__acroform__`).
abstract final class AcroFormUtils {
  /// Liga o bit [bitPosition] (base 0) em [number].
  static int setBit(int number, int bitPosition) => number | (1 << bitPosition);

  /// Desliga o bit [bitPosition] (base 0) em [number].
  static int clearBit(int number, int bitPosition) =>
      number & ~(1 << bitPosition);

  /// Retorna 1 se o bit [bitPosition] (base 0) de [number] estiver ligado.
  static int getBit(int number, int bitPosition) =>
      (number & (1 << bitPosition)) == 0 ? 0 : 1;

  /// Igual a [getBit], mas com posição contada a partir de 1 (como na
  /// especificação PDF).
  static int getBitForPdf(int number, int bitPosition) =>
      getBit(number, bitPosition - 1);

  /// Igual a [setBit], mas com posição contada a partir de 1.
  static int setBitForPdf(int number, int bitPosition) =>
      setBit(number, bitPosition - 1);

  /// Igual a [clearBit], mas com posição contada a partir de 1.
  static int clearBitForPdf(int number, int bitPosition) =>
      clearBit(number, bitPosition - 1);

  /// Escapa um PDF Name Object (delimitadores, espaços e `#` viram `#XX`).
  static String pdfEscapeName(String value) {
    return value.replaceAll('#', '#23').replaceAllMapped(
      RegExp(r'[\s()<>\[\]{}/%]'),
      (Match m) {
        final String hex =
            m.group(0)!.codeUnitAt(0).toRadixString(16).toUpperCase();
        return '#${hex.length == 1 ? '0$hex' : hex}';
      },
    );
  }

  /// Desfaz o escape de strings PDF (`\\`, `\(`, `\)`).
  static String pdfUnescape(String value) => value
      .replaceAll(r'\\', '\\')
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')');

  /// Converte uma lista Dart em um array PDF (PDF 32000-1:2008, 7.3.6).
  ///
  /// Strings iniciadas por `/` viram nomes; as demais viram strings
  /// literais cifradas com [encryptor]. Números são formatados como no JS e
  /// objetos usam `toString()` (ex.: referências `n 0 R`).
  static String arrayToPdfArray(
    List<Object?> array, [
    AcroFormEncryptor encryptor = _identity,
  ]) {
    final List<String> parts = <String>[];
    for (final Object? item in array) {
      if (item == null) {
        parts.add('');
      } else if (item is num) {
        parts.add(_num(item));
      } else if (item is String) {
        if (item.startsWith('/')) {
          parts.add('/${pdfEscapeName(item.substring(1))}');
        } else {
          parts.add('(${pdfEscape(encryptor(item))})');
        }
      } else {
        parts.add(item.toString());
      }
    }
    return '[${parts.join(' ')}]';
  }

  /// Extrai as strings literais de um array PDF (`[(a) (b)]` → `[a, b]`).
  static List<String> pdfArrayToStringArray(String array) {
    return RegExp(r'\((.*?)\)')
        .allMatches(array)
        .map((RegExpMatch m) => m.group(1)!)
        .toList();
  }

  /// Converte uma string em string literal PDF cifrada.
  static String toPdfString(
    String? value, [
    AcroFormEncryptor encryptor = _identity,
  ]) =>
      '(${pdfEscape(encryptor(value ?? ''))})';

  /// Converte `[x, y, w, h]` (unidades do usuário, origem no topo) em
  /// `[llx, lly, urx, ury]` em pontos PDF na página [pageNumber].
  static List<double> calculateCoordinates(
    List<double> rect,
    JsPdf doc, [
    int? pageNumber,
  ]) {
    final double k = doc.scaleFactor;
    final int page = pageNumber ?? doc.internal.currentPage;
    final PageContext? ctx =
        page >= 1 && page < doc.internal.pagesContext.length
            ? doc.internal.pagesContext[page]
            : null;
    final double pageHeight = ctx == null
        ? doc.getPageHeight() * k
        : ctx.mediaBox.topRightY - ctx.mediaBox.bottomLeftY;
    final double x = rect[0];
    final double y = rect[1];
    final double w = rect[2];
    final double h = rect[3];
    return <double>[
      _roundTo(x * k, 2),
      _roundTo(pageHeight - (y + h) * k, 2),
      _roundTo((x + w) * k, 2),
      _roundTo(pageHeight - y * k, 2),
    ];
  }
}

/// Resultado do layout de texto calculado por [AcroFormAppearance.calculateX].
class AcroFormTextLayout {
  /// Operadores de texto (`Td`/`Tj`) prontos para o content stream.
  final String text;

  /// Tamanho de fonte escolhido (auto-ajuste quando `fontSize == 0`).
  final double fontSize;

  /// Cria um resultado de layout.
  const AcroFormTextLayout(this.text, this.fontSize);
}

/// Medidas aproximadas de texto (largura/altura em pontos).
class AcroFormTextMetrics {
  /// Largura do texto.
  final double width;

  /// Altura aproximada (largura de "3" × 1.5).
  final double height;

  /// Cria a métrica.
  const AcroFormTextMetrics(this.width, this.height);
}

// ===========================================================================
// Base objects
// ===========================================================================

/// Objeto PDF genérico do AcroForm (`AcroFormPDFObject`).
///
/// O número do objeto é reservado sob demanda durante a montagem do
/// documento e descartado a cada nova montagem.
abstract class AcroFormPdfObject {
  int? _objId;

  /// Documento ao qual o objeto pertence.
  JsPdf? scope;

  /// Número do objeto PDF (reservado sob demanda no documento [scope]).
  int get objId {
    if (_objId == null) {
      final JsPdf? doc = scope;
      if (doc == null) {
        throw StateError(
            'AcroForm object has no document; call JsPdf.addField first.');
      }
      _objId = doc.internal.newObjectDeferred();
    }
    return _objId!;
  }

  set objId(int? value) => _objId = value;

  /// Indica se já existe número de objeto reservado na montagem atual.
  bool get hasObjId => _objId != null;

  /// Conteúdo do stream (somente XObjects possuem).
  String? get stream => null;

  /// Cifrador das strings deste objeto.
  AcroFormEncryptor get encryptor =>
      scope == null ? _identity : _encryptorFor(scope, objId);

  /// Lista ordenada de pares chave/valor do dicionário do objeto.
  List<Map<String, String>> getKeyValueListForStream();

  /// Escreve o objeto completo (`n 0 obj ... endobj`) em [scope].
  void putStream() {
    final JsPdf doc = scope!;
    doc.internal.newObjectDeferredBegin(objId, doOutput: true);
    doc.internal.putStream(
      data: stream ?? '',
      additionalKeyValues: getKeyValueListForStream(),
      objectId: objId,
      encryptor: _encryptorFor(doc, objId),
    );
    doc.internal.out('endobj');
  }

  /// Referência indireta `n 0 R`.
  @override
  String toString() => '$objId 0 R';
}

void _kv(List<Map<String, String>> list, String key, String? value) {
  if (value != null && value.isNotEmpty) {
    list.add(<String, String>{'key': key, 'value': value});
  }
}

/// Form XObject usado como fluxo de aparência (`AcroFormXObject`).
class AcroFormXObject extends AcroFormPdfObject {
  /// Caixa delimitadora `[llx lly urx ury]` em pontos.
  List<double> bBox = <double>[];

  /// Referência ao dicionário de recursos (padrão: recursos do documento).
  String? resources;

  String? _stream;

  @override
  String? get stream => _stream;

  /// Define o conteúdo (é aparado como no original).
  set stream(String? value) {
    final String? trimmed = value?.trim();
    _stream = trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = <Map<String, String>>[];
    _kv(list, 'Type', '/XObject');
    _kv(list, 'Subtype', '/Form');
    _kv(list, 'FormType', '1');
    if (bBox.isNotEmpty) {
      _kv(list, 'BBox', AcroFormUtils.arrayToPdfArray(bBox));
    }
    _kv(
      list,
      'Resources',
      resources ??
          (scope == null
              ? null
              : '${scope!.internal.resourceDictionaryObjId} 0 R'),
    );
    return list;
  }
}

/// Dicionário `/AcroForm` referenciado pelo catálogo.
class AcroFormDictionary extends AcroFormPdfObject {
  final List<AcroFormField> _fields = <AcroFormField>[];

  /// Todos os campos registrados (incluindo filhos de grupos de rádio).
  List<AcroFormField> get fields => _fields;

  /// Campos com filhos (`Kids` do JS): `null` quando não há campos.
  List<AcroFormField>? get kids => _fields.isEmpty ? null : _fields;

  /// Default appearance (`/DA`). When `null`, `/<helvetica> 0 Tf 0 g` is
  /// used. Use an empty string to omit it.
  String? defaultAppearance;

  /// Valor de `/NeedAppearances`; `null` (padrão) omite a chave.
  bool? needAppearances;

  /// Extra font keys to list in `/DR /Font`.
  final Set<String> extraResourceFonts = <String>{};

  /// String PDF de `/DA` (cifrada), ou `null`.
  String? get pdfDA {
    final String? da = defaultAppearance ?? _defaultDA();
    if (da == null || da.isEmpty) {
      return null;
    }
    return AcroFormUtils.toPdfString(da, encryptor);
  }

  String? _defaultDA() {
    final JsPdf? doc = scope;
    if (doc == null) {
      return null;
    }
    return '/${_resolveFont(doc, 'helvetica', 'normal').key} 0 Tf 0 g';
  }

  /// Fonts (`key → object number`) listed in `/DR`.
  Map<String, int> resourceFonts() {
    final JsPdf? doc = scope;
    final Map<String, int> result = <String, int>{};
    if (doc == null) {
      return result;
    }
    final Set<String> keys = <String>{
      ...extraResourceFonts,
      _resolveFont(doc, 'helvetica', 'normal').key,
      for (final AcroFormField field in _fields) ...field._usedFontKeys(),
    };
    for (final String key in doc.fontsByKey.keys) {
      if (!keys.contains(key)) {
        continue;
      }
      final int number = doc.fontObjectNumber(key);
      if (number > 0) {
        result[key] = number;
      }
    }
    return result;
  }

  /// `/Fields` (root fields only, as required by the PDF specification),
  /// the default `/DA` and the `/DR` fonts.
  ///
  /// jsPDF differs on purpose here: it also lists the radio options (kids)
  /// in `/Fields` and writes neither `/DA` nor `/DR`, which leaves variable
  /// text fields without the default appearance the specification requires.
  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = <Map<String, String>>[];
    final List<AcroFormField> roots = _fields
        .where(
            (AcroFormField f) => f is! AcroFormChildClass || f.parent == null)
        .toList();
    _kv(list, 'Fields', AcroFormUtils.arrayToPdfArray(roots));
    _kv(list, 'DA', pdfDA);
    final Map<String, int> fonts = resourceFonts();
    if (fonts.isNotEmpty) {
      final String entries = fonts.entries
          .map((MapEntry<String, int> e) => '/${e.key} ${e.value} 0 R')
          .join(' ');
      _kv(list, 'DR', '<< /Font << $entries >> >>');
    }
    if (needAppearances != null) {
      _kv(list, 'NeedAppearances', needAppearances.toString());
    }
    return list;
  }
}

// ===========================================================================
// Fields
// ===========================================================================

/// Função que gera um Form XObject de aparência para um campo.
typedef AcroFormAppearanceFactory = AcroFormXObject Function(
    AcroFormField field);

/// Conteúdo de `/AP`: estado (`N`, `D`, `R`) → nome → gerador.
typedef AcroFormAppearanceStreamContent
    = Map<String, Map<String, AcroFormAppearanceFactory>>;

/// Campo de formulário base (`AcroFormField`).
class AcroFormField extends AcroFormPdfObject {
  int _f = 4;
  int _ff = 0;
  final List<double?> _rect = <double?>[null, null, null, null];
  String _ft = '';
  String? _t;
  String _fontName = 'helvetica';
  String _fontStyle = 'normal';
  double _fontSize = 0;
  double? _maxFontSize;
  String _color = 'black';
  String _da = '/F1 0 Tf 0 g';
  String? _dv;
  String? _v;
  bool _hasAppearanceStream = false;
  int? _page;
  int? _q;

  /// Aparência explícita (`/AP`). Quando definida, substitui a aparência
  /// calculada.
  AcroFormAppearanceStreamContent? appearanceStreamContent;

  /// Cria um campo genérico.
  AcroFormField();

  bool get _isButton => false;

  // --- Annotation flags -----------------------------------------------------

  /// Flags da anotação (`/F`, tabela 165). Padrão: 4 (imprimir).
  int get annotationFlags => _f;
  set annotationFlags(int value) => _f = value;

  /// Imprime a anotação junto com a página (bit 3 de `/F`).
  bool get showWhenPrinted => AcroFormUtils.getBitForPdf(_f, 3) == 1;
  set showWhenPrinted(bool value) => _f = value
      ? AcroFormUtils.setBitForPdf(_f, 3)
      : AcroFormUtils.clearBitForPdf(_f, 3);

  /// Flags do campo (`/Ff`).
  int get fieldFlags => _ff;
  set fieldFlags(int value) => _ff = value;

  bool _getFf(int bit) => AcroFormUtils.getBitForPdf(_ff, bit) == 1;

  void _setFf(int bit, bool value) => _ff = value
      ? AcroFormUtils.setBitForPdf(_ff, bit)
      : AcroFormUtils.clearBitForPdf(_ff, bit);

  /// Somente leitura (bit 1).
  bool get readOnly => _getFf(1);
  set readOnly(bool value) => _setFf(1, value);

  /// Obrigatório (bit 2).
  bool get required => _getFf(2);
  set required(bool value) => _setFf(2, value);

  /// Não exportar (bit 3).
  bool get noExport => _getFf(3);
  set noExport(bool value) => _setFf(3, value);

  // --- Geometry ------------------------------------------------------------

  /// Retângulo `[x, y, width, height]` em unidades do usuário, ou `null`.
  List<double>? get rect {
    if (_rect.every((double? v) => v == null)) {
      return null;
    }
    return _rect.map((double? v) => v ?? 0).toList();
  }

  set rect(List<num>? value) {
    for (int i = 0; i < 4; i++) {
      _rect[i] =
          value == null || i >= value.length ? null : value[i].toDouble();
    }
  }

  /// Posição x (unidades do usuário).
  double get x => _rect[0] ?? 0;
  set x(double value) => _rect[0] = value;

  /// Posição y (unidades do usuário, a partir do topo).
  double get y => _rect[1] ?? 0;
  set y(double value) => _rect[1] = value;

  /// Largura (unidades do usuário).
  double get width => _rect[2] ?? 0;
  set width(double value) => _rect[2] = value;

  /// Altura (unidades do usuário).
  double get height => _rect[3] ?? 0;
  set height(double value) => _rect[3] = value;

  // --- Identity --------------------------------------------------------------

  /// Tipo do campo (`/FT`): `/Btn`, `/Tx`, `/Ch` ou `/Sig`.
  String get fieldType => _ft;
  set fieldType(String value) {
    switch (value) {
      case '/Btn':
      case '/Tx':
      case '/Ch':
      case '/Sig':
        _ft = value;
        break;
      default:
        throw ArgumentError(
            'Invalid value "$value" for attribute FT supplied.');
    }
  }

  /// Nome do campo (`/T`), sem escape.
  String? get fieldName => _t;
  set fieldName(String? value) => _t = value;

  /// `/T` como string PDF; gera `FieldObjectN` quando não definido.
  String? get pdfT {
    if (_t == null || _t!.isEmpty) {
      if (this is AcroFormChildClass) {
        return null;
      }
      final _AcroFormState? state = scope == null ? null : _stateOf(scope!);
      _t = 'FieldObject${state == null ? 0 : state.fieldNum++}';
    }
    return AcroFormUtils.toPdfString(_t, encryptor);
  }

  // --- Font / appearance -------------------------------------------------------

  /// Família da fonte (padrão `helvetica`).
  String get fontName => _fontName;
  set fontName(String value) => _fontName = value;

  /// Estilo da fonte (padrão `normal`).
  String get fontStyle => _fontStyle;
  set fontStyle(String value) => _fontStyle = value;

  /// Tamanho da fonte em pontos; 0 = automático.
  double get fontSize => _fontSize;
  set fontSize(double value) => _fontSize = value;

  /// Tamanho máximo para auto-ajuste (padrão `50 / scaleFactor`).
  double get maxFontSize => _maxFontSize ?? 50 / (scope?.scaleFactor ?? 1);
  set maxFontSize(double? value) => _maxFontSize = value;

  /// Cor do texto (nome CSS, `#rrggbb`, ...).
  String get color => _color;
  set color(String value) => _color = value;

  /// Aparência padrão bruta (`/DA`). É recalculada na montagem a partir de
  /// [fontName], [fontStyle], [fontSize] e [color].
  String get defaultAppearance => _da;
  set defaultAppearance(String value) => _da = value;

  /// `/DA` como string PDF, ou `null` para filhos de rádio.
  ///
  /// Unlike jsPDF, text fields keep their `/DA`: the PDF specification
  /// requires it for variable text fields.
  String? get pdfDA {
    if (_da.isEmpty || this is AcroFormChildClass) {
      return null;
    }
    return AcroFormUtils.toPdfString(_da, encryptor);
  }

  Set<String> _usedFontKeys() {
    final JsPdf? doc = scope;
    if (doc == null) {
      return <String>{};
    }
    return <String>{_resolveFont(doc, fontName, fontStyle).key};
  }

  // --- Values --------------------------------------------------------------------

  String? _parseValue(String value) {
    if (_isButton) {
      return value;
    }
    if (value.startsWith('(')) {
      // Como no jsPDF: `value.substr(1, value.length - 2)`.
      return AcroFormUtils.pdfUnescape(
          value.substring(1, math.max(1, value.length - 1)));
    }
    return AcroFormUtils.pdfUnescape(value);
  }

  String? _pdfValue(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    if (_isButton) {
      return raw;
    }
    return AcroFormUtils.toPdfString(raw, encryptor);
  }

  String _buttonName(String value) {
    final String name = value.startsWith('/') ? value.substring(1) : value;
    return '/${AcroFormUtils.pdfEscapeName(name)}';
  }

  /// `/V` em forma PDF (string literal ou nome para botões), ou `null`.
  String? get pdfV => _pdfValue(_v);

  /// Define `/V` em forma PDF (ex.: `(texto)` ou `/On`).
  set pdfV(String? value) => _v = value == null ? null : _parseValue(value);

  /// `/DV` em forma PDF, ou `null`.
  String? get pdfDV => _pdfValue(_dv);

  /// Define `/DV` em forma PDF.
  set pdfDV(String? value) => _dv = value == null ? null : _parseValue(value);

  /// Valor do campo (para botões: nome do estado, sem `/`).
  String? get value {
    if (_v == null) {
      return null;
    }
    return _isButton ? _v!.substring(1) : _v;
  }

  set value(String? value) {
    if (value == null) {
      _v = null;
    } else {
      _v = _isButton ? _buttonName(value) : value;
    }
  }

  /// Valor padrão do campo (para botões: nome do estado, sem `/`).
  String? get defaultValue {
    if (_dv == null) {
      return null;
    }
    return _isButton ? _dv!.substring(1) : _dv;
  }

  set defaultValue(String? value) {
    if (value == null) {
      _dv = null;
    } else {
      _dv = _isButton ? _buttonName(value) : value;
    }
  }

  // --- Annotation --------------------------------------------------------------

  /// Indica se o campo tem widget (possui [rect]).
  bool get hasAnnotation => rect != null;

  /// `/Annot` quando há widget.
  String? get type => hasAnnotation ? '/Annot' : null;

  /// `/Widget` quando há widget.
  String? get subtype => hasAnnotation ? '/Widget' : null;

  /// Indica se um fluxo de aparência deve ser calculado.
  bool get hasAppearanceStream => _hasAppearanceStream;
  set hasAppearanceStream(bool value) => _hasAppearanceStream = value;

  /// Página (base 1) onde o widget é desenhado.
  int? get page => _page;
  set page(int? value) => _page = value;

  /// Alinhamento (`/Q`): 0 esquerda, 1 centro, 2 direita.
  int? get quadding => _q;
  set quadding(int? value) {
    if (value != null && value != 0 && value != 1 && value != 2) {
      throw ArgumentError('Invalid value "$value" for attribute Q supplied.');
    }
    _q = value;
  }

  /// Alinhamento textual: `left`, `center` ou `right`.
  String get textAlign {
    switch (_q) {
      case 1:
        return 'center';
      case 2:
        return 'right';
      default:
        return 'left';
    }
  }

  ///
  /// Como no jsPDF, também aceita os códigos numéricos 0, 1 e 2.
  set textAlign(Object value) {
    switch (value) {
      case 'right':
      case 2:
        _q = 2;
        break;
      case 'center':
      case 1:
        _q = 1;
        break;
      default:
        _q = 0;
    }
  }

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = <Map<String, String>>[];
    _kv(list, 'F', _f == 0 ? null : _num(_f));
    _kv(list, 'Ff', _ff == 0 ? null : _num(_ff));
    final List<double>? r = rect;
    if (r != null) {
      final List<double> pdfRect = scope == null
          ? r
          : AcroFormUtils.calculateCoordinates(r, scope!, page);
      _kv(list, 'Rect', AcroFormUtils.arrayToPdfArray(pdfRect));
    }
    _kv(list, 'FT', _ft);
    _kv(list, 'T', pdfT);
    _kv(list, 'DA', pdfDA);
    _kv(list, 'DV', pdfDV);
    _kv(list, 'V', pdfV);
    _kv(list, 'Type', type);
    _kv(list, 'Subtype', subtype);
    _kv(list, 'Q', _q == null || _q == 0 ? null : _num(_q!));
    return list;
  }
}

/// Campo de escolha (`/Ch`).
class AcroFormChoiceField extends AcroFormField {
  int _ti = 0;
  List<String> _opt = <String>[];

  /// Cria um campo de escolha.
  AcroFormChoiceField() {
    fieldType = '/Ch';
    pdfV = '()';
    fontName = 'zapfdingbats';
    hasAppearanceStream = false;
  }

  /// Índice da primeira opção visível (`/TI`).
  int get topIndex => _ti;
  set topIndex(int value) => _ti = value;

  /// `/Opt` como array PDF.
  String get pdfOpt => AcroFormUtils.arrayToPdfArray(_opt, encryptor);

  /// Define `/Opt` a partir de um array PDF (`[(a) (b)]`).
  set pdfOpt(String value) => _opt = AcroFormUtils.pdfArrayToStringArray(value);

  /// Opções disponíveis.
  List<String> getOptions() => _opt;

  /// Substitui as opções (ordenando se [sort] estiver ligado).
  void setOptions(List<String> value) {
    _opt = List<String>.of(value);
    if (sort) {
      _opt.sort();
    }
  }

  /// Adiciona uma opção.
  void addOption(String value) {
    _opt.add(value);
    if (sort) {
      _opt.sort();
    }
  }

  /// Remove [value] (todas as ocorrências se [allEntries]).
  void removeOption(String value, {bool allEntries = false}) {
    while (_opt.contains(value)) {
      _opt.remove(value);
      if (!allEntries) {
        break;
      }
    }
  }

  /// Caixa de combinação (bit 18).
  bool get combo => _getFf(18);
  set combo(bool value) => _setFf(18, value);

  /// Editável (bit 19; só tem efeito quando [combo]).
  bool get edit => _getFf(19);
  set edit(bool value) {
    if (combo) {
      _setFf(19, value);
    }
  }

  /// Ordenar opções (bit 20).
  bool get sort => _getFf(20);
  set sort(bool value) {
    _setFf(20, value);
    if (value) {
      _opt.sort();
    }
  }

  /// Seleção múltipla (bit 22).
  bool get multiSelect => _getFf(22);
  set multiSelect(bool value) => _setFf(22, value);

  /// Sem verificação ortográfica (bit 23).
  bool get doNotSpellCheck => _getFf(23);
  set doNotSpellCheck(bool value) => _setFf(23, value);

  /// Confirmar ao mudar seleção (bit 27).
  bool get commitOnSelChange => _getFf(27);
  set commitOnSelChange(bool value) => _setFf(27, value);

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = super.getKeyValueListForStream();
    _kv(list, 'TI', _ti == 0 ? null : _num(_ti));
    _kv(list, 'Opt', pdfOpt);
    return list;
  }
}

/// Caixa de lista.
class AcroFormListBox extends AcroFormChoiceField {
  /// Cria uma caixa de lista.
  AcroFormListBox() {
    fontName = 'helvetica';
    combo = false;
  }
}

/// Caixa de combinação (lista suspensa).
class AcroFormComboBox extends AcroFormListBox {
  /// Cria uma caixa de combinação.
  AcroFormComboBox() {
    combo = true;
  }
}

/// Caixa de combinação editável.
class AcroFormEditBox extends AcroFormComboBox {
  /// Cria uma caixa de combinação editável.
  AcroFormEditBox() {
    edit = true;
  }
}

/// Mixin com `/MK` (caption) e `/AS` (estado de aparência).
mixin _AcroFormMkAs on AcroFormField {
  Map<String, String> _mk = <String, String>{};
  String? _as;

  /// Características de aparência (`/MK`), ex.: `{'CA': '3'}`.
  Map<String, String> get mk => _mk;
  set mk(Map<String, String> value) => _mk = value;

  /// Caption (`/MK /CA`).
  String get caption => _mk['CA'] ?? '';
  set caption(String value) => _mk['CA'] = value;

  bool get _alwaysWriteMk => false;

  /// `/MK` em forma PDF, ou `null`.
  String? get pdfMK {
    if (_mk.isEmpty && !_alwaysWriteMk) {
      return null;
    }
    final AcroFormEncryptor enc = encryptor;
    final List<String> result = <String>['<<'];
    for (final MapEntry<String, String> e in _mk.entries) {
      result.add('/${e.key} (${pdfEscape(enc(e.value))})');
    }
    result.add('>>');
    return result.join('\n');
  }

  /// `/AS` em forma PDF (ex.: `/On`), ou `null`.
  String? get pdfAS => _as;

  /// Define `/AS` (`AS` do jsPDF): um `/` inicial é removido e o nome é
  /// escapado.
  set pdfAS(String? value) => appearanceState = value;

  /// Estado de aparência (sem `/`).
  String? get appearanceState => _as?.substring(1);
  set appearanceState(String? value) {
    String name = value ?? '';
    if (name.startsWith('/')) {
      name = name.substring(1);
    }
    _as = '/${AcroFormUtils.pdfEscapeName(name)}';
  }
}

/// Botão (`/Btn`).
class AcroFormButton extends AcroFormField with _AcroFormMkAs {
  /// Cria um botão genérico.
  AcroFormButton() {
    fieldType = '/Btn';
  }

  @override
  bool get _isButton => true;

  /// Não permitir desligar todos os rádios (bit 15).
  bool get noToggleToOff => _getFf(15);
  set noToggleToOff(bool value) => _setFf(15, value);

  /// Grupo de rádio (bit 16).
  bool get radio => _getFf(16);
  set radio(bool value) => _setFf(16, value);

  /// Botão de ação (bit 17).
  bool get pushButton => _getFf(17);
  set pushButton(bool value) => _setFf(17, value);

  /// Rádios com mesmo valor ligam em uníssono (bit 26).
  bool get radioIsUnison => _getFf(26);
  set radioIsUnison(bool value) => _setFf(26, value);

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = super.getKeyValueListForStream();
    _kv(list, 'MK', pdfMK);
    _kv(list, 'AS', pdfAS);
    return list;
  }
}

/// Botão de ação (push button).
class AcroFormPushButton extends AcroFormButton {
  /// Cria um botão de ação.
  AcroFormPushButton() {
    pushButton = true;
  }
}

/// Grupo de botões de rádio. As opções são criadas com [createOption].
class AcroFormRadioButton extends AcroFormButton {
  List<AcroFormChildClass> _kids = <AcroFormChildClass>[];

  /// Cria um grupo de rádio.
  AcroFormRadioButton() {
    radio = true;
    pushButton = false;
  }

  /// Opções (widgets filhos).
  List<AcroFormChildClass> get kids => _kids;
  set kids(List<AcroFormChildClass>? value) =>
      _kids = value ?? <AcroFormChildClass>[];

  /// Aplica [appearance] a todas as opções.
  void setAppearance(AcroFormAppearanceType appearance) {
    for (final AcroFormChildClass child in _kids) {
      child.appearanceType = appearance;
    }
  }

  /// Cria uma opção chamada [name] e a registra no documento do grupo.
  ///
  /// O grupo precisa ter sido adicionado com `JsPdf.addField` antes.
  AcroFormChildClass createOption(String name) {
    final JsPdf? doc = scope;
    if (doc == null) {
      throw StateError(
          'Add the radio group to a document (addField) before createOption.');
    }
    final AcroFormChildClass child = AcroFormChildClass()
      ..parent = this
      ..optionName = name;
    _kids.add(child);
    doc.addField(child);
    return child;
  }

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = super.getKeyValueListForStream();
    if (_kids.isNotEmpty) {
      _kv(list, 'Kids', AcroFormUtils.arrayToPdfArray(_kids));
    }
    return list;
  }
}

/// Opção (widget filho) de um [AcroFormRadioButton] (`AcroFormChildClass`).
class AcroFormChildClass extends AcroFormField with _AcroFormMkAs {
  AcroFormRadioButton? _parent;
  String? _optionName;
  AcroFormAppearanceType _appearanceType =
      AcroFormAppearance.radioButton.circle;

  /// Cria uma opção avulsa (prefira [AcroFormRadioButton.createOption]).
  AcroFormChildClass() {
    caption = 'l';
    appearanceState = 'Off';
    appearanceStreamContent =
        _appearanceType.createAppearanceStream(_optionName);
  }

  @override
  bool get _alwaysWriteMk => true;

  /// Grupo pai.
  AcroFormRadioButton? get parent => _parent;
  set parent(AcroFormRadioButton? value) => _parent = value;

  /// Nome do estado "ligado" desta opção.
  String? get optionName => _optionName;
  set optionName(String? value) {
    _optionName = value;
    appearanceStreamContent = _appearanceType.createAppearanceStream(value);
  }

  /// Estilo de aparência (círculo, cruz, ...).
  AcroFormAppearanceType get appearanceType => _appearanceType;
  set appearanceType(AcroFormAppearanceType value) {
    _appearanceType = value;
    appearanceStreamContent = value.createAppearanceStream(_optionName);
    caption = value.getCA();
  }

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = super.getKeyValueListForStream();
    _kv(list, 'Parent', _parent?.toString());
    _kv(list, 'MK', pdfMK);
    _kv(list, 'AS', pdfAS);
    return list;
  }
}

/// Estilos de símbolo ZapfDingbats para caixas de seleção.
enum AcroFormCheckBoxStyle {
  /// ✓ (caractere `3`, padrão do jsPDF).
  check('3'),

  /// ● (caractere `l`).
  circle('l'),

  /// ✗ (caractere `8`).
  cross('8'),

  /// ◆ (caractere `u`).
  diamond('u'),

  /// ■ (caractere `n`).
  square('n'),

  /// ★ (caractere `H`).
  star('H');

  /// Caractere ZapfDingbats correspondente.
  final String character;

  const AcroFormCheckBoxStyle(this.character);
}

/// Caixa de seleção (checkbox) desenhada com ZapfDingbats.
class AcroFormCheckBox extends AcroFormButton {
  /// Cria uma caixa de seleção (marcada por padrão, como no jsPDF).
  AcroFormCheckBox() {
    fontName = 'zapfdingbats';
    caption = '3';
    appearanceState = 'On';
    value = 'On';
    textAlign = 'center';
    appearanceStreamContent =
        AcroFormAppearance.checkBox.createAppearanceStream();
  }

  /// Define o símbolo ZapfDingbats exibido quando marcada.
  set style(AcroFormCheckBoxStyle style) => caption = style.character;

  /// Marca/desmarca a caixa (ajusta `/V` e `/AS`).
  bool get checked => appearanceState == 'On';
  set checked(bool value) {
    appearanceState = value ? 'On' : 'Off';
    this.value = value ? 'On' : 'Off';
  }
}

/// Campo de texto (`/Tx`).
class AcroFormTextField extends AcroFormField {
  int? _maxLen;

  /// Cria um campo de texto.
  AcroFormTextField() {
    fieldType = '/Tx';
  }

  /// Multilinha (bit 13).
  bool get multiline => _getFf(13);
  set multiline(bool value) => _setFf(13, value);

  /// Seleção de arquivo (bit 21).
  bool get fileSelect => _getFf(21);
  set fileSelect(bool value) => _setFf(21, value);

  /// Sem verificação ortográfica (bit 23).
  bool get doNotSpellCheck => _getFf(23);
  set doNotSpellCheck(bool value) => _setFf(23, value);

  /// Sem rolagem (bit 24).
  bool get doNotScroll => _getFf(24);
  set doNotScroll(bool value) => _setFf(24, value);

  /// Pente: divide em [maxLength] células (bit 25).
  bool get comb => _getFf(25);
  set comb(bool value) => _setFf(25, value);

  /// Rich text (bit 26).
  bool get richText => _getFf(26);
  set richText(bool value) => _setFf(26, value);

  /// Comprimento máximo (`/MaxLen`).
  int? get maxLength => _maxLen;
  set maxLength(int? value) => _maxLen = value;

  /// Há aparência sempre que existir valor ou valor padrão.
  @override
  bool get hasAppearanceStream =>
      (_v != null && _v!.isNotEmpty) || (_dv != null && _dv!.isNotEmpty);

  /// Texto exibido no fluxo de aparência.
  String get displayText => _v != null && _v!.isNotEmpty ? _v! : (_dv ?? '');

  @override
  List<Map<String, String>> getKeyValueListForStream() {
    final List<Map<String, String>> list = super.getKeyValueListForStream();
    _kv(list, 'MaxLen',
        _maxLen == null || _maxLen == 0 ? null : _num(_maxLen!));
    return list;
  }
}

/// Campo de senha.
class AcroFormPasswordField extends AcroFormTextField {
  /// Cria um campo de senha.
  AcroFormPasswordField() {
    password = true;
  }

  /// Senha (bit 14).
  bool get password => _getFf(14);
  set password(bool value) => _setFf(14, value);

  /// O valor é mascarado com `*` na aparência.
  @override
  String get displayText => '*' * super.displayText.length;
}

// ===========================================================================
// Appearances
// ===========================================================================

/// Tipo de aparência aplicável a botões (`createAppearanceStream` + `getCA`).
abstract class AcroFormAppearanceType {
  /// Construtor const.
  const AcroFormAppearanceType();

  /// Cria o conteúdo `/AP` para o estado ligado [name].
  AcroFormAppearanceStreamContent createAppearanceStream([String? name]);

  /// Caption ZapfDingbats (`/MK /CA`).
  String getCA();
}

String _onName(String? name) =>
    AcroFormUtils.pdfEscapeName(name == null || name.isEmpty ? 'On' : name);

/// Aparência padrão de caixas de seleção.
class AcroFormCheckBoxAppearance extends AcroFormAppearanceType {
  /// Construtor const.
  const AcroFormCheckBoxAppearance();

  @override
  AcroFormAppearanceStreamContent createAppearanceStream([String? name]) {
    final String on = _onName(name);
    return <String, Map<String, AcroFormAppearanceFactory>>{
      'N': <String, AcroFormAppearanceFactory>{on: yesNormal},
      'D': <String, AcroFormAppearanceFactory>{
        on: yesPushDown,
        'Off': offPushDown,
      },
    };
  }

  @override
  String getCA() => '3';

  /// Estado ligado pressionado.
  AcroFormXObject yesPushDown(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    final JsPdf doc = field.scope!;
    final String fontKey =
        _resolveFont(doc, field.fontName, field.fontStyle).key;
    final String encodedColor = _encodeColor(field.color);
    final AcroFormTextLayout calcRes =
        AcroFormAppearance.calculateX(field, _captionOf(field));
    final List<String> stream = <String>[
      '0.749023 g',
      '0 0 ${_fixed(AcroFormAppearance.getWidth(field), 2)} '
          '${_fixed(AcroFormAppearance.getHeight(field), 2)} re',
      'f',
      'BMC',
      'q',
      '0 0 1 rg',
      '/$fontKey ${_fixed(calcRes.fontSize, 2)} Tf $encodedColor',
      'BT',
      calcRes.text,
      'ET',
      'Q',
      'EMC',
    ];
    xobj.stream = stream.join('\n');
    return xobj;
  }

  /// Estado ligado normal.
  AcroFormXObject yesNormal(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    final JsPdf doc = field.scope!;
    final String fontKey =
        _resolveFont(doc, field.fontName, field.fontStyle).key;
    final String encodedColor = _encodeColor(field.color);
    final double height = AcroFormAppearance.getHeight(field);
    final double width = AcroFormAppearance.getWidth(field);
    final AcroFormTextLayout calcRes =
        AcroFormAppearance.calculateX(field, _captionOf(field));
    final List<String> stream = <String>[
      '1 g',
      '0 0 ${_fixed(width, 2)} ${_fixed(height, 2)} re',
      'f',
      'q',
      '0 0 1 rg',
      '0 0 ${_fixed(width - 1, 2)} ${_fixed(height - 1, 2)} re',
      'W',
      'n',
      '0 g',
      'BT',
      '/$fontKey ${_fixed(calcRes.fontSize, 2)} Tf $encodedColor',
      calcRes.text,
      'ET',
      'Q',
    ];
    xobj.stream = stream.join('\n');
    return xobj;
  }

  /// Estado desligado pressionado.
  AcroFormXObject offPushDown(AcroFormField field) =>
      AcroFormAppearance.grayBox(field);
}

/// Aparência circular (vetorial) de botões de rádio.
class AcroFormRadioCircleAppearance extends AcroFormAppearanceType {
  /// Construtor const.
  const AcroFormRadioCircleAppearance();

  @override
  AcroFormAppearanceStreamContent createAppearanceStream([String? name]) {
    final String on = _onName(name);
    return <String, Map<String, AcroFormAppearanceFactory>>{
      'D': <String, AcroFormAppearanceFactory>{
        'Off': offPushDown,
        on: yesPushDown,
      },
      'N': <String, AcroFormAppearanceFactory>{on: yesNormal},
    };
  }

  @override
  String getCA() => 'l';

  static double _dotRadius(AcroFormField field) {
    final double w = AcroFormAppearance.getWidth(field);
    final double h = AcroFormAppearance.getHeight(field);
    final double r = w <= h ? w / 4 : h / 4;
    return _roundTo(r * 0.9, 5);
  }

  static String _translate(AcroFormField field) =>
      '1 0 0 1 ${_fixed(AcroFormAppearance.getWidth(field) / 2, 5)} '
      '${_fixed(AcroFormAppearance.getHeight(field) / 2, 5)} cm';

  static List<String> _circle(double r, double c) {
    final String rs = _num(r);
    final String cs = _num(c);
    return <String>[
      '$rs 0 m',
      '$rs $cs $cs $rs 0 $rs c',
      '-$cs $rs -$rs $cs -$rs 0 c',
      '-$rs -$cs -$cs -$rs 0 -$rs c',
      '$cs -$rs $rs -$cs $rs 0 c',
    ];
  }

  /// Estado ligado normal: ponto preenchido.
  AcroFormXObject yesNormal(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    final double r = _dotRadius(field);
    final double c = _roundTo(r * AcroFormAppearance.bezierC, 5);
    xobj.stream = <String>[
      'q',
      _translate(field),
      ..._circle(r, c),
      'f',
      'Q',
    ].join('\n');
    return xobj;
  }

  /// Estado ligado pressionado.
  AcroFormXObject yesPushDown(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    final double r = _dotRadius(field);
    final double k = _roundTo(r * 2, 5);
    final double kc = _roundTo(k * AcroFormAppearance.bezierC, 5);
    final double dc = _roundTo(r * AcroFormAppearance.bezierC, 5);
    xobj.stream = <String>[
      '0.749023 g',
      'q',
      _translate(field),
      ..._circle(k, kc),
      'f',
      'Q',
      '0 g',
      'q',
      _translate(field),
      ..._circle(r, dc),
      'f',
      'Q',
    ].join('\n');
    return xobj;
  }

  /// Estado desligado pressionado.
  AcroFormXObject offPushDown(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    final double r = _dotRadius(field);
    final double k = _roundTo(r * 2, 5);
    final double kc = _roundTo(k * AcroFormAppearance.bezierC, 5);
    xobj.stream = <String>[
      '0.749023 g',
      'q',
      _translate(field),
      ..._circle(k, kc),
      'f',
      'Q',
    ].join('\n');
    return xobj;
  }
}

/// Aparência em cruz (vetorial) de botões de rádio.
class AcroFormRadioCrossAppearance extends AcroFormAppearanceType {
  /// Construtor const.
  const AcroFormRadioCrossAppearance();

  @override
  AcroFormAppearanceStreamContent createAppearanceStream([String? name]) {
    final String on = _onName(name);
    return <String, Map<String, AcroFormAppearanceFactory>>{
      'D': <String, AcroFormAppearanceFactory>{
        'Off': offPushDown,
        on: yesPushDown,
      },
      'N': <String, AcroFormAppearanceFactory>{on: yesNormal},
    };
  }

  @override
  String getCA() => '8';

  static List<String> _cross(AcroFormField field) {
    final AcroFormCross cross = AcroFormAppearance.calculateCross(field);
    return <String>[
      'q',
      '1 1 ${_fixed(AcroFormAppearance.getWidth(field) - 2, 2)} '
          '${_fixed(AcroFormAppearance.getHeight(field) - 2, 2)} re',
      'W',
      'n',
      '${_fixed(cross.x1.x, 2)} ${_fixed(cross.x1.y, 2)} m',
      '${_fixed(cross.x2.x, 2)} ${_fixed(cross.x2.y, 2)} l',
      '${_fixed(cross.x4.x, 2)} ${_fixed(cross.x4.y, 2)} m',
      '${_fixed(cross.x3.x, 2)} ${_fixed(cross.x3.y, 2)} l',
      's',
      'Q',
    ];
  }

  /// Estado ligado normal.
  AcroFormXObject yesNormal(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    xobj.stream = _cross(field).join('\n');
    return xobj;
  }

  /// Estado ligado pressionado.
  AcroFormXObject yesPushDown(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    xobj.stream = <String>[
      '0.749023 g',
      '0 0 ${_fixed(AcroFormAppearance.getWidth(field), 2)} '
          '${_fixed(AcroFormAppearance.getHeight(field), 2)} re',
      'f',
      ..._cross(field),
    ].join('\n');
    return xobj;
  }

  /// Estado desligado pressionado.
  AcroFormXObject offPushDown(AcroFormField field) =>
      AcroFormAppearance.grayBox(field);
}

/// Aparência de botão de rádio desenhada com um glifo ZapfDingbats
/// (quadrado, estrela, losango, check, ...). Extensão do porte Dart.
class AcroFormZapfDingbatsAppearance extends AcroFormAppearanceType {
  /// Caractere ZapfDingbats desenhado no estado ligado.
  final String character;

  /// Cria a aparência para [character].
  const AcroFormZapfDingbatsAppearance(this.character);

  @override
  AcroFormAppearanceStreamContent createAppearanceStream([String? name]) {
    final String on = _onName(name);
    return <String, Map<String, AcroFormAppearanceFactory>>{
      'D': <String, AcroFormAppearanceFactory>{
        'Off': offPushDown,
        on: yesPushDown,
      },
      'N': <String, AcroFormAppearanceFactory>{on: yesNormal},
    };
  }

  @override
  String getCA() => character;

  List<String> _glyph(AcroFormField field) {
    final JsPdf doc = field.scope!;
    final PdfFont font = _resolveFont(doc, 'zapfdingbats', 'normal');
    final double w = AcroFormAppearance.getWidth(field);
    final double h = AcroFormAppearance.getHeight(field);
    final double fontSize = _roundTo(math.min(w, h) * 0.8, 2);
    final double glyphWidth = _unitWidth(doc, font, character) * fontSize;
    final double tx = (w - glyphWidth) / 2;
    final double ty = (h - fontSize * 0.7) / 2;
    return <String>[
      'q',
      'BT',
      _encodeColor(field.color),
      '/${font.key} ${_fixed(fontSize, 2)} Tf',
      '${_fixed(tx, 2)} ${_fixed(ty, 2)} Td',
      '(${pdfEscape(character)}) Tj',
      'ET',
      'Q',
    ];
  }

  /// Estado ligado normal.
  AcroFormXObject yesNormal(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    xobj.stream = _glyph(field).join('\n');
    return xobj;
  }

  /// Estado ligado pressionado.
  AcroFormXObject yesPushDown(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormAppearance.createFormXObject(field);
    xobj.stream = <String>[
      '0.749023 g',
      '0 0 ${_fixed(AcroFormAppearance.getWidth(field), 2)} '
          '${_fixed(AcroFormAppearance.getHeight(field), 2)} re',
      'f',
      ..._glyph(field),
    ].join('\n');
    return xobj;
  }

  /// Estado desligado pressionado.
  AcroFormXObject offPushDown(AcroFormField field) =>
      AcroFormAppearance.grayBox(field);
}

/// Aparências disponíveis para botões de rádio
/// (`AcroFormAppearance.RadioButton`).
class AcroFormRadioButtonAppearances {
  /// Construtor const.
  const AcroFormRadioButtonAppearances();

  /// Ponto circular (padrão).
  AcroFormRadioCircleAppearance get circle =>
      const AcroFormRadioCircleAppearance();

  /// Cruz (X).
  AcroFormRadioCrossAppearance get cross =>
      const AcroFormRadioCrossAppearance();

  /// Quadrado (ZapfDingbats `n`).
  AcroFormZapfDingbatsAppearance get square =>
      const AcroFormZapfDingbatsAppearance('n');

  /// Estrela (ZapfDingbats `H`).
  AcroFormZapfDingbatsAppearance get star =>
      const AcroFormZapfDingbatsAppearance('H');

  /// Losango (ZapfDingbats `u`).
  AcroFormZapfDingbatsAppearance get diamond =>
      const AcroFormZapfDingbatsAppearance('u');

  /// Check (ZapfDingbats `4`).
  AcroFormZapfDingbatsAppearance get check =>
      const AcroFormZapfDingbatsAppearance('4');
}

/// Pontos do X calculado por [AcroFormAppearance.calculateCross].
class AcroFormCross {
  /// Superior esquerdo.
  final ({double x, double y}) x1;

  /// Inferior direito.
  final ({double x, double y}) x2;

  /// Inferior esquerdo.
  final ({double x, double y}) x3;

  /// Superior direito.
  final ({double x, double y}) x4;

  /// Cria a cruz.
  const AcroFormCross(this.x1, this.x2, this.x3, this.x4);
}

/// Métodos de criação de aparências padrão (`AcroFormAppearance`).
abstract final class AcroFormAppearance {
  /// Aparência de caixas de seleção.
  static const AcroFormCheckBoxAppearance checkBox =
      AcroFormCheckBoxAppearance();

  /// Aparências de botões de rádio.
  static const AcroFormRadioButtonAppearances radioButton =
      AcroFormRadioButtonAppearances();

  /// Constante de aproximação de círculos por Bézier.
  static const double bezierC = 0.551915024494;

  /// Largura do widget em pontos.
  static double getWidth(AcroFormField field) =>
      field.width * (field.scope?.scaleFactor ?? 1);

  /// Altura do widget em pontos.
  static double getHeight(AcroFormField field) =>
      field.height * (field.scope?.scaleFactor ?? 1);

  /// Calcula os pontos de uma cruz centrada no widget.
  static AcroFormCross calculateCross(AcroFormField field) {
    final double width = getWidth(field);
    final double height = getHeight(field);
    final double a = math.min(width, height);
    return AcroFormCross(
      (x: (width - a) / 2, y: (height - a) / 2 + a),
      (x: (width - a) / 2 + a, y: (height - a) / 2),
      (x: (width - a) / 2, y: (height - a) / 2),
      (x: (width - a) / 2 + a, y: (height - a) / 2 + a),
    );
  }

  /// Cria um Form XObject com `/BBox` do tamanho do widget.
  static AcroFormXObject createFormXObject(AcroFormField field) {
    final AcroFormXObject xobj = AcroFormXObject()..scope = field.scope;
    xobj.bBox = <double>[
      0,
      0,
      _roundTo(getWidth(field), 2),
      _roundTo(getHeight(field), 2),
    ];
    return xobj;
  }

  /// Retângulo cinza (estado desligado pressionado).
  static AcroFormXObject grayBox(AcroFormField field) {
    final AcroFormXObject xobj = createFormXObject(field);
    xobj.stream = <String>[
      '0.749023 g',
      '0 0 ${_fixed(getWidth(field), 2)} ${_fixed(getHeight(field), 2)} re',
      'f',
    ].join('\n');
    return xobj;
  }

  /// Aparência padrão (`/DA`): `/<fonte> <tamanho> Tf <cor>`.
  static String createDefaultAppearanceStream(AcroFormField field) {
    final JsPdf doc = field.scope!;
    final String fontKey =
        _resolveFont(doc, field.fontName, field.fontStyle).key;
    return '/$fontKey ${_num(field.fontSize)} Tf ${_encodeColor(field.color)}';
  }

  /// Calcula o fluxo de aparência de um campo de texto com valor.
  ///
  /// Retorna `null` quando não há texto a exibir.
  static AcroFormXObject? calculateAppearanceStream(AcroFormField field) {
    final String text = field is AcroFormTextField
        ? field.displayText
        : (field.value ?? field.defaultValue ?? '');
    if (text.isEmpty) {
      return null;
    }
    final JsPdf doc = field.scope!;
    final AcroFormTextLayout calcRes = calculateX(field, text);
    final String fontKey =
        _resolveFont(doc, field.fontName, field.fontStyle).key;
    final List<String> stream = <String>[
      '/Tx BMC',
      'q',
      'BT',
      _encodeColor(field.color),
      '/$fontKey ${_fixed(calcRes.fontSize, 2)} Tf',
      '1 0 0 1 0 0 Tm',
      calcRes.text,
      'ET',
      'Q',
      'EMC',
    ];
    final AcroFormXObject xobj = createFormXObject(field);
    xobj.stream = stream.join('\n');
    return xobj;
  }

  /// Mede [text] na fonte do campo com [fontSize] (aproximação do JS).
  static AcroFormTextMetrics calculateFontSpace(
    String text,
    AcroFormField field,
    double fontSize,
  ) {
    final JsPdf doc = field.scope!;
    final PdfFont font = _resolveFont(doc, field.fontName, field.fontStyle);
    final double width = _unitWidth(doc, font, text) * fontSize;
    final double height = _unitWidth(doc, font, '3') * fontSize * 1.5;
    return AcroFormTextMetrics(width, height);
  }

  /// Layout de texto com auto-ajuste do tamanho da fonte (`calculateX`).
  ///
  /// Como no jsPDF, a fonte diminui até que as palavras caibam na largura
  /// (linha única) ou na altura (multilinha); uma palavra isolada nunca força
  /// redução. Se nada couber nem com tamanho 1, gera `(...) Tj` com 12 pt.
  static AcroFormTextLayout calculateX(AcroFormField field, String input) {
    final bool multiline = field is AcroFormTextField && field.multiline;
    final double maxFontSize =
        field.fontSize == 0 ? field.maxFontSize : field.fontSize;
    // O JS remove "(" inicial e ")" final porque às vezes recebia strings
    // PDF; aqui [input] é sempre o texto bruto, então não há remoção.
    final List<List<String>> textSplit = input
        .split(' ')
        .map((String word) => multiline ? word.split('\n') : <String>[word])
        .toList();

    String at(List<String> list, int index) =>
        index >= 0 && index < list.length ? list[index] : '';

    double fontSize = maxFontSize;
    const double lineSpacing = 2;
    const double borderPadding = 2;
    final double height = getHeight(field).abs();
    final double width = getWidth(field).abs();

    bool isSmallerThanWidth(int i, String lastLine, double fs) {
      if (i + 1 < textSplit.length) {
        final String tmp = '$lastLine ${at(textSplit[i + 1], 0)}';
        final double textWidth = calculateFontSpace(tmp, field, fs).width;
        final double fieldWidth = width - 2 * borderPadding;
        return textWidth <= fieldWidth;
      }
      return false;
    }

    String out = '';
    fontSize++;
    fontLoop:
    while (fontSize > 0) {
      out = '';
      fontSize--;
      final double textHeight = calculateFontSpace('3', field, fontSize).height;
      double startY = multiline ? height - fontSize : (height - textHeight) / 2;
      startY += lineSpacing;
      double startX;
      double lastY = startY;
      int firstWordInLine = 0;
      int lastWordInLine = 0;
      double lastLength;
      int currWord = 0;

      if (fontSize <= 0) {
        fontSize = 12;
        out = '(...) Tj\n';
        out += '% Width of Text: '
            '${_num(calculateFontSpace(out, field, fontSize).width)}'
            ', FieldWidth:${_num(width)}\n';
        break;
      }

      String lastLine = '';
      int lineCount = 0;
      lineLoop:
      for (int i = 0; i < textSplit.length; i++) {
        bool isWithNewLine = false;
        if (textSplit[i].length != 1 && currWord != textSplit[i].length - 1) {
          if ((textHeight + lineSpacing) * (lineCount + 2) + lineSpacing >
              height) {
            continue fontLoop;
          }
          lastLine += at(textSplit[i], currWord);
          isWithNewLine = true;
          lastWordInLine = i;
          i--;
        } else {
          lastLine += '${at(textSplit[i], currWord)} ';
          if (lastLine.endsWith(' ')) {
            lastLine = lastLine.substring(0, lastLine.length - 1);
          }
          final int key = i;
          final bool nextLineIsSmaller =
              isSmallerThanWidth(key, lastLine, fontSize);
          final bool isLastWord = i >= textSplit.length - 1;

          if (nextLineIsSmaller && !isLastWord) {
            lastLine += ' ';
            currWord = 0;
            continue lineLoop;
          } else if (!nextLineIsSmaller && !isLastWord) {
            if (!multiline) {
              continue fontLoop;
            }
            if ((textHeight + lineSpacing) * (lineCount + 2) + lineSpacing >
                height) {
              continue fontLoop;
            }
            lastWordInLine = key;
          } else if (isLastWord) {
            lastWordInLine = key;
          }
        }

        String line = '';
        for (int x = firstWordInLine; x <= lastWordInLine; x++) {
          final List<String> currLine = textSplit[x];
          if (multiline) {
            if (x == lastWordInLine) {
              line += '${at(currLine, currWord)} ';
              currWord = (currWord + 1) % currLine.length;
              continue;
            }
            if (x == firstWordInLine) {
              line += '${currLine.last} ';
              continue;
            }
          }
          line += '${at(currLine, 0)} ';
        }
        if (line.endsWith(' ')) {
          line = line.substring(0, line.length - 1);
        }
        lastLength = calculateFontSpace(line, field, fontSize).width;

        switch (field.textAlign) {
          case 'right':
            startX = width - lastLength - borderPadding;
            break;
          case 'center':
            startX = (width - lastLength) / 2;
            break;
          default:
            startX = borderPadding;
        }
        out += '${_fixed(startX, 2)} ${_fixed(lastY, 2)} Td\n';
        out += '(${pdfEscape(line)}) Tj\n';
        out += '${_num(-double.parse(_fixed(startX, 2)))} 0 Td\n';

        lastY = -(fontSize + lineSpacing);
        lastLength = 0;
        firstWordInLine = isWithNewLine ? lastWordInLine : lastWordInLine + 1;
        lineCount++;
        lastLine = '';
      }
      break;
    }
    return AcroFormTextLayout(out, fontSize);
  }
}

String _captionOf(AcroFormField field) =>
    field is _AcroFormMkAs ? field.caption : '';

String _encodeColor(String color) =>
    encodeColorString(ColorOptions(ch1: color));

/// Resolve a fonte [name]/[style] entre as fontes registradas em [doc].
PdfFont _resolveFont(JsPdf doc, String name, String style) {
  final String lname = name.toLowerCase();
  final String lstyle = style.toLowerCase();
  PdfFont? sameFamily;
  for (final PdfFont font in doc.fontsByKey.values) {
    if (font.fontName.toLowerCase() != lname) {
      continue;
    }
    if (font.fontStyle.toLowerCase() == lstyle) {
      return font;
    }
    if (sameFamily == null || font.fontStyle == 'normal') {
      sameFamily = font;
    }
  }
  if (sameFamily != null) {
    return sameFamily;
  }
  for (final PdfFont font in doc.fontsByKey.values) {
    if (font.fontName == 'helvetica' && font.fontStyle == 'normal') {
      return font;
    }
  }
  return doc.fontsByKey.values.first;
}

/// Largura unitária (para tamanho 1) de [text] em [font]
/// (equivalente a `getStringUnitWidth` sem `charSpace`).
double _unitWidth(JsPdf doc, PdfFont font, String text) {
  final Object? ttf = font.metadata['ttf'];
  if (ttf is TTFFont) {
    return ttf.widthOfString(text, 1, 0) / 1000;
  }
  final Map<dynamic, dynamic>? widths = getFontWidths(font.postScriptName);
  if (widths == null) {
    return text.length * 0.6;
  }
  final Map<dynamic, dynamic> kerning =
      getFontKerning(font.postScriptName) ?? const <dynamic, dynamic>{};
  final num widthsFof = (widths['fof'] as num?) ?? 1;
  final num kerningFof = (kerning['fof'] as num?) ?? 1;
  final num defaultWidth = (widths[0] as num?) ?? widthsFof;
  double total = 0;
  int prior = 0;
  for (int i = 0; i < text.length; i++) {
    final int code = text.codeUnitAt(i);
    double kern = 0;
    final Object? kernRow = kerning[code];
    if (kernRow is Map && kernRow[prior] is num) {
      kern = (kernRow[prior] as num) / kerningFof;
    }
    total += ((widths[code] as num?) ?? defaultWidth) / widthsFof + kern;
    prior = code;
  }
  return total;
}

// ===========================================================================
// Per-document state and build hooks
// ===========================================================================

const String _stateKey = 'acroform';
const String _annotationType = 'acroformWidget';

class _AcroFormState {
  final AcroFormDictionary root = AcroFormDictionary();
  final List<AcroFormXObject> xForms = <AcroFormXObject>[];
  int fieldNum = 0;
}

_AcroFormState? _stateOf(JsPdf doc) {
  final Object? state = doc.pluginData[_stateKey];
  return state is _AcroFormState ? state : null;
}

_AcroFormState _initialize(JsPdf doc) {
  final _AcroFormState? existing = _stateOf(doc);
  if (existing != null) {
    return existing;
  }
  final _AcroFormState state = _AcroFormState();
  state.root.scope = doc;
  doc.pluginData[_stateKey] = state;

  doc.events.subscribe('buildDocument', (List<dynamic> _) {
    _onBuildDocument(doc, state);
  });
  // Como no jsPDF, os campos são escritos logo após as páginas.
  doc.events.subscribe('postPutPages', (List<dynamic> _) {
    _writeFields(doc, state);
  });
  doc.events.subscribe('postPutResources', (List<dynamic> _) {
    if (state.root.hasObjId) {
      state.root.putStream();
    }
  });
  doc.events.subscribe('putCatalog', (List<dynamic> _) {
    doc.internal.out('/AcroForm ${state.root.objId} 0 R');
  });
  return state;
}

/// Reinicia números de objeto e (re)cria as referências de widgets nas
/// páginas. Também marca as fontes dos campos como usadas.
void _onBuildDocument(JsPdf doc, _AcroFormState state) {
  state.root.objId = null;
  state.xForms.clear();
  final List<PageContext?> pages = doc.internal.pagesContext;
  for (final PageContext? ctx in pages) {
    ctx?.annotations
        .removeWhere((Map<String, dynamic> a) => a['type'] == _annotationType);
  }

  final Set<PdfFont> fonts = <PdfFont>{
    _resolveFont(doc, 'helvetica', 'normal'),
  };
  for (final AcroFormField field in state.root.fields) {
    field.objId = null;
    fonts.add(_resolveFont(doc, field.fontName, field.fontStyle));
    if (field.appearanceStreamContent != null &&
        field.appearanceStreamContent!.values
            .any((Map<String, AcroFormAppearanceFactory> m) => m.isNotEmpty)) {
      fonts.add(_resolveFont(doc, 'zapfdingbats', 'normal'));
    }
    if (!field.hasAnnotation) {
      continue;
    }
    final int pageNumber = field.page ?? 1;
    if (pageNumber < 1 || pageNumber >= pages.length) {
      continue;
    }
    pages[pageNumber]!.annotations.add(<String, dynamic>{
      'type': _annotationType,
      'object': field,
      // annotations.js: `" " + anno.object.objId + " 0 R "`.
      'pdf': () => field.hasAnnotation ? ' ${field.objId} 0 R ' : '',
    });
  }

  // Garante que as fontes entrem em /Resources mesmo com putOnlyUsedFonts.
  final PdfFont active = doc.getFont();
  for (final PdfFont font in fonts) {
    doc.setFont(font.fontName, fontStyle: font.fontStyle);
  }
  doc.setFont(active.fontName, fontStyle: active.fontStyle);
}

/// Escreve `/AcroForm`, os campos e os XObjects de aparência.
void _writeFields(JsPdf doc, _AcroFormState state) {
  final PdfDocumentBuilder internal = doc.internal;
  // The /AcroForm object number is reserved here, where jsPDF writes it, so
  // the object numbering matches jsPDF; its content is written after the
  // resources (see _initialize) because /DR needs the font object numbers.
  // Writing /Fields reserves the field numbers in list order, as in jsPDF.
  state.root.objId;
  for (final AcroFormField field in state.root.fields) {
    field.objId;
  }

  for (final AcroFormField field in state.root.fields) {
    field.defaultAppearance =
        AcroFormAppearance.createDefaultAppearanceStream(field);
    internal.newObjectDeferredBegin(field.objId, doOutput: true);
    final List<Map<String, String>> keyValues =
        field.getKeyValueListForStream();

    final AcroFormAppearanceStreamContent? content =
        field.appearanceStreamContent;
    if (content == null && field.hasAppearanceStream) {
      final AcroFormXObject? appearance =
          AcroFormAppearance.calculateAppearanceStream(field);
      if (appearance != null) {
        keyValues.add(<String, String>{
          'key': 'AP',
          'value': '<</N $appearance>>',
        });
        state.xForms.add(appearance);
      }
    }

    if (content != null && field.hasAnnotation) {
      final StringBuffer ap = StringBuffer();
      for (final MapEntry<String, Map<String, AcroFormAppearanceFactory>> state0
          in content.entries) {
        ap.write('/${state0.key} <<');
        for (final MapEntry<String, AcroFormAppearanceFactory> entry
            in state0.value.entries) {
          final AcroFormXObject xobj = entry.value(field);
          xobj.scope ??= doc;
          ap.write('/${entry.key} $xobj ');
          if (!state.xForms.contains(xobj)) {
            state.xForms.add(xobj);
          }
        }
        ap.write('>>');
      }
      keyValues.add(<String, String>{
        'key': 'AP',
        'value': '<<\n$ap>>',
      });
    }

    internal.putStream(
      data: '',
      additionalKeyValues: keyValues,
      objectId: field.objId,
    );
    internal.out('endobj');
  }

  for (final AcroFormXObject xobj in state.xForms) {
    xobj.putStream();
  }
  state.xForms.clear();
}

// ===========================================================================
// Public API
// ===========================================================================

/// Acesso estilo namespace às classes do AcroForm (`jsPDF.AcroForm`).
///
/// Exemplo: `final AcroFormTextField f = AcroForm.textField();`
abstract final class AcroForm {
  /// Construtor de [AcroFormChoiceField].
  static const AcroFormChoiceField Function() choiceField =
      AcroFormChoiceField.new;

  /// Construtor de [AcroFormListBox].
  static const AcroFormListBox Function() listBox = AcroFormListBox.new;

  /// Construtor de [AcroFormComboBox].
  static const AcroFormComboBox Function() comboBox = AcroFormComboBox.new;

  /// Construtor de [AcroFormEditBox].
  static const AcroFormEditBox Function() editBox = AcroFormEditBox.new;

  /// Construtor de [AcroFormButton].
  static const AcroFormButton Function() button = AcroFormButton.new;

  /// Construtor de [AcroFormPushButton].
  static const AcroFormPushButton Function() pushButton =
      AcroFormPushButton.new;

  /// Construtor de [AcroFormRadioButton].
  static const AcroFormRadioButton Function() radioButton =
      AcroFormRadioButton.new;

  /// Construtor de [AcroFormCheckBox].
  static const AcroFormCheckBox Function() checkBox = AcroFormCheckBox.new;

  /// Construtor de [AcroFormTextField].
  static const AcroFormTextField Function() textField = AcroFormTextField.new;

  /// Construtor de [AcroFormPasswordField].
  static const AcroFormPasswordField Function() passwordField =
      AcroFormPasswordField.new;
}

/// Extensão do JsPdf para formulários AcroForm.
extension JsPdfAcroForm on JsPdf {
  /// Adiciona [field] à página atual do documento.
  ///
  /// Um campo só pode pertencer a um documento.
  JsPdf addField(AcroFormField field) {
    if (field.scope != null && !identical(field.scope, this)) {
      throw ArgumentError('Field already belongs to another document.');
    }
    final _AcroFormState state = _initialize(this);
    field.scope = this;
    if (!state.root.fields.contains(field)) {
      state.root.fields.add(field);
    }
    field.page = internal.currentPage;
    return this;
  }

  /// Dicionário `/AcroForm` do documento (criado sob demanda).
  AcroFormDictionary get acroFormDictionary => _initialize(this).root;

  /// Campos adicionados ao documento.
  List<AcroFormField> get acroFormFields => List<AcroFormField>.unmodifiable(
      _stateOf(this)?.root.fields ?? const <AcroFormField>[]);
}
