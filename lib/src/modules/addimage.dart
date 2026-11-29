import 'dart:typed_data';

import 'rgba_support.dart';

/// Suporte a imagens para o jsPDF portado.
///
/// Fornece detecção de tipo de imagem por magic bytes,
/// e estrutura para inserir imagens JPEG/PNG no PDF.
///
/// Portado de modules/addimage.js do jsPDF.

/// Espaços de cor suportados.
class ColorSpaces {
  static const String deviceRGB = 'DeviceRGB';
  static const String deviceGray = 'DeviceGray';
  static const String deviceCMYK = 'DeviceCMYK';
  static const String indexed = 'Indexed';
}

/// Métodos de decodificação de imagens.
class DecodeMethod {
  static const String dctDecode = 'DCTDecode';
  static const String flateDecode = 'FlateDecode';
  static const String lzwDecode = 'LZWDecode';
  static const String jpxDecode = 'JPXDecode';
}

/// Níveis de compressão.
class ImageCompression {
  static const String none = 'NONE';
  static const String fast = 'FAST';
  static const String medium = 'MEDIUM';
  static const String slow = 'SLOW';
}

/// jsPDF's `addImage` options object (`{imageData, format, x, y, width,
/// height, alias, compression, rotation}`).
class AddImageOptions {
  /// Image bytes, data URL, base64 or binary string (or, on the Web, an
  /// image/canvas element).
  final Object imageData;

  /// Image format (`'PNG'`, `'JPEG'`, ...); detected when omitted.
  final String? format;

  /// Position of the top-left corner.
  final num? x;

  /// Position of the top-left corner.
  final num? y;

  /// Width; `0` keeps the aspect ratio, negative values are DPI.
  final num? width;

  /// Height; `0` keeps the aspect ratio, negative values are DPI.
  final num? height;

  /// Alias used to reuse the image.
  final String? alias;

  /// `'NONE'`, `'FAST'`, `'MEDIUM'` or `'SLOW'`.
  final String? compression;

  /// Rotation in degrees (counter-clockwise).
  final num? rotation;

  const AddImageOptions({
    required this.imageData,
    this.format,
    this.x,
    this.y,
    this.width,
    this.height,
    this.alias,
    this.compression,
    this.rotation,
  });

  /// Reads jsPDF's options object (`w`/`h` and `angle` are accepted too).
  factory AddImageOptions.fromMap(Map<dynamic, dynamic> map) {
    num? n(String key) => map[key] is num ? map[key] as num : null;
    return AddImageOptions(
      imageData: map['imageData'] as Object,
      format: map['format'] as String?,
      x: n('x'),
      y: n('y'),
      width: n('w') ?? n('width'),
      height: n('h') ?? n('height'),
      alias: map['alias'] as String?,
      compression: map['compression'] as String?,
      rotation: n('rotation') ?? n('angle'),
    );
  }
}

/// Dados de uma imagem para inserção no PDF.
class PdfImage {
  /// Dados binários da imagem.
  final Uint8List data;

  /// Largura em pixels.
  final int width;

  /// Altura em pixels.
  final int height;

  /// Espaço de cor (ex: 'DeviceRGB').
  final String colorSpace;

  /// Bits por componente (normalmente 8).
  final int bitsPerComponent;

  /// Filtro de compressão aplicado (ex: 'DCTDecode' para JPEG).
  final String? filter;

  /// Parâmetros de decodificação.
  final String? decodeParameters;

  /// Máscara de transparência.
  final Uint8List? sMask;

  /// Paleta (para imagens indexadas).
  final Uint8List? palette;

  /// Transparência.
  final List<int>? transparency;

  /// Alias para reutilização.
  final String? alias;

  /// Índice da imagem no documento.
  int index = 0;

  /// ID do objeto no PDF.
  int objectId = -1;

  /// ID do objeto SMask, quando há canal alfa separado.
  int sMaskObjectId = -1;

  /// PNG predictor of the Flate-compressed data (`null` when the PNG was not
  /// compressed, written as `/Predictor null` in the SMask like jsPDF).
  int? predictor;

  /// Bits per component of [sMask] (defaults to [bitsPerComponent]).
  int? sMaskBitsPerComponent;

  /// Detected file type (`'PNG'`, `'JPEG'`, ...), set by
  /// `JsPdf.getImageProperties` as in jsPDF.
  String? fileType;

  PdfImage({
    required this.data,
    required this.width,
    required this.height,
    this.colorSpace = ColorSpaces.deviceRGB,
    this.bitsPerComponent = 8,
    this.filter,
    this.decodeParameters,
    this.sMask,
    this.palette,
    this.transparency,
    this.alias,
  });
}

/// Magic bytes para detecção de tipo de imagem (addimage.js
/// `imageFileTypeHeaders`, same order: the last matching type wins).
const Map<String, List<List<int?>>> _imageFileTypeHeaders = {
  'PNG': [
    [0x89, 0x50, 0x4e, 0x47],
  ],
  'TIFF': [
    [0x4d, 0x4d, 0x00, 0x2a], // Motorola
    [0x49, 0x49, 0x2a, 0x00], // Intel
  ],
  'JPEG': [
    [0xff, 0xd8, 0xff, 0xe0, null, null, 0x4a, 0x46, 0x49, 0x46, 0x00], // JFIF
    [
      0xff,
      0xd8,
      0xff,
      0xe1,
      null,
      null,
      0x45,
      0x78,
      0x69,
      0x66,
      0x00,
      0x00
    ], // Exif
    [0xff, 0xd8, 0xff, 0xdb], // JPEG RAW
    [0xff, 0xd8, 0xff, 0xee], // EXIF RAW
  ],
  'JPEG2000': [
    [0x00, 0x00, 0x00, 0x0c, 0x6a, 0x50, 0x20, 0x20],
  ],
  'GIF87a': [
    [0x47, 0x49, 0x46, 0x38, 0x37, 0x61],
  ],
  'GIF89a': [
    [0x47, 0x49, 0x46, 0x38, 0x39, 0x61],
  ],
  'WEBP': [
    [0x52, 0x49, 0x46, 0x46, null, null, null, null, 0x57, 0x45, 0x42, 0x50],
  ],
  'BMP': [
    [0x42, 0x4d], // BM - Windows 3.1x, 95, NT, ...
    [0x42, 0x41], // BA - OS/2 struct bitmap array
    [0x43, 0x49], // CI - OS/2 struct color icon
    [0x43, 0x50], // CP - OS/2 const color pointer
    [0x49, 0x43], // IC - OS/2 struct icon
    [0x50, 0x54], // PT - OS/2 pointer
  ],
};

/// Detecta o tipo de imagem pelos magic bytes (jsPDF
/// `getImageFileTypeByImageData`).
///
/// [imageData] is a binary string, a [Uint8List] or RGBA data. Returns the
/// type (`'JPEG'`, `'PNG'`, `'GIF89a'`, `'RGBA'`, ...), else
/// [fallbackFormat] (default `'UNKNOWN'`).
String getImageFileTypeByImageData(
  dynamic imageData, [
  String? fallbackFormat,
]) {
  final String fallback = fallbackFormat == null || fallbackFormat.isEmpty
      ? 'UNKNOWN'
      : fallbackFormat;
  if (fallback == 'RGBA' || isRgbaImageData(imageData)) {
    return 'RGBA';
  }

  List<int> bytes;
  if (imageData is Uint8List) {
    bytes = imageData;
  } else if (imageData is String) {
    bytes = imageData.codeUnits.take(20).toList();
  } else {
    return fallback;
  }

  String result = 'UNKNOWN';
  for (final entry in _imageFileTypeHeaders.entries) {
    for (final schema in entry.value) {
      if (bytes.length < schema.length) continue;

      var matches = true;
      for (var j = 0; j < schema.length; j++) {
        if (schema[j] == null) continue; // wildcard
        if (schema[j] != bytes[j]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        result = entry.key;
        break;
      }
    }
  }

  return result == 'UNKNOWN' ? fallback : result;
}

/// Whether [imageData] is jsPDF RGBA data: a [RgbaImageData] or a `Map`
/// with `data` (bytes), `width` and `height` (jsPDF's `{data, width,
/// height}` object, e.g. from `getImageData`).
bool isRgbaImageData(dynamic imageData) {
  if (imageData is RgbaImageData) {
    return true;
  }
  return imageData is Map &&
      imageData['data'] is List<int> &&
      imageData['width'] is num &&
      imageData['height'] is num;
}

/// Converts jsPDF RGBA data ([RgbaImageData] or `{data, width, height}`)
/// to [RgbaImageData]; `null` when [imageData] is not RGBA data.
RgbaImageData? toRgbaImageData(dynamic imageData) {
  if (imageData is RgbaImageData) {
    return imageData;
  }
  if (!isRgbaImageData(imageData)) {
    return null;
  }
  final Map<dynamic, dynamic> map = imageData as Map<dynamic, dynamic>;
  final List<int> data = map['data'] as List<int>;
  return RgbaImageData(
    data: data is Uint8List ? data : Uint8List.fromList(data),
    width: (map['width'] as num).toInt(),
    height: (map['height'] as num).toInt(),
  );
}

/// JavaScript `atob` (forgiving-base64 decode, as browsers and Node do):
/// ASCII whitespace is ignored, padding is optional, and a
/// [FormatException] is thrown for invalid input. Returns a binary string.
String atob(String data) {
  String s = data.replaceAll(RegExp('[\t\n\f\r ]'), '');
  if (s.length % 4 == 0) {
    if (s.endsWith('==')) {
      s = s.substring(0, s.length - 2);
    } else if (s.endsWith('=')) {
      s = s.substring(0, s.length - 1);
    }
  }
  if (s.length % 4 == 1 || RegExp('[^A-Za-z0-9+/]').hasMatch(s)) {
    throw const FormatException(
        'The string to be decoded is not correctly encoded.');
  }
  const String alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  final StringBuffer out = StringBuffer();
  int buffer = 0;
  int bits = 0;
  for (int i = 0; i < s.length; i++) {
    buffer = ((buffer << 6) | alphabet.indexOf(s[i])) & 0xffffff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.writeCharCode((buffer >> bits) & 0xff);
    }
  }
  return out.toString();
}

/// jsPDF `convertBase64ToBinaryString`: decodes a data URL or a base64
/// string to a binary string.
///
/// On invalid input it throws when [throwError] is `true` (default), as in
/// jsPDF, otherwise it returns `''`. Non-`bool` values of [throwError] count
/// as `true` (jsPDF's `typeof throwError === "boolean"`).
String convertBase64ToBinaryString(String? stringData,
    [Object? throwError = true]) {
  final bool shouldThrow = throwError is bool ? throwError : true;
  if (stringData == null) {
    return '';
  }
  final String rawData = extractImageFromDataUrl(stringData) ?? stringData;
  try {
    return atob(rawData);
  } on FormatException catch (e) {
    if (shouldThrow) {
      if (!validateStringAsBase64(rawData)) {
        throw ArgumentError('Supplied Data is not a valid base64-String '
            'jsPDF.convertBase64ToBinaryString ');
      }
      throw ArgumentError(
          'atob-Error in jsPDF.convertBase64ToBinaryString ${e.message}');
    }
  }
  return '';
}

/// JavaScript `unescape`: decodes `%XX` and `%uXXXX` escapes.
String jsUnescape(String value) {
  if (!value.contains('%')) {
    return value;
  }
  final StringBuffer out = StringBuffer();
  final RegExp hex = RegExp(r'^[0-9A-Fa-f]+$');
  int i = 0;
  while (i < value.length) {
    final String c = value[i];
    if (c == '%') {
      if (i + 6 <= value.length &&
          value[i + 1] == 'u' &&
          hex.hasMatch(value.substring(i + 2, i + 6))) {
        out.writeCharCode(int.parse(value.substring(i + 2, i + 6), radix: 16));
        i += 6;
        continue;
      }
      if (i + 3 <= value.length &&
          hex.hasMatch(value.substring(i + 1, i + 3))) {
        out.writeCharCode(int.parse(value.substring(i + 1, i + 3), radix: 16));
        i += 3;
        continue;
      }
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

/// jsPDF `sHashCode`: Java-style string hash as a signed 32-bit integer
/// (`0` for `null`). For typed arrays, as in jsPDF, only the first
/// `byteLength / 2` elements are hashed.
int sHashCode([dynamic data]) {
  var hash = 0;
  if (data is String) {
    for (var i = 0; i < data.length; i++) {
      hash = ((hash << 5) - hash + data.codeUnitAt(i)).toSigned(32);
    }
  } else if (data is Uint8List) {
    // `i < byteLength / 2` in JavaScript (rounds up for odd lengths).
    final len = (data.length + 1) ~/ 2;
    for (var i = 0; i < len; i++) {
      hash = ((hash << 5) - hash + data[i]).toSigned(32);
    }
  }
  return hash;
}

/// Valida se uma string é Base64 válido.
///
/// Port of jsPDF `validateStringAsBase64` (`null` is `false`; as in jsPDF
/// the string is not trimmed).
bool validateStringAsBase64([String? possibleBase64]) {
  final s = possibleBase64 ?? '';
  if (s.isEmpty) return false;
  if (s.length % 4 != 0) return false;
  if (!RegExp(r'^[A-Za-z0-9+/]+$').hasMatch(s.substring(0, s.length - 2))) {
    return false;
  }
  if (!RegExp(r'^[A-Za-z0-9/][A-Za-z0-9+/]|[A-Za-z0-9+/]=|==$')
      .hasMatch(s.substring(s.length - 2))) {
    return false;
  }
  return true;
}

/// Extrai dados de imagem de uma data URL.
///
/// Retorna a string base64 ou null se inválida.
String? extractImageFromDataUrl(String? dataUrl) {
  if (dataUrl == null) return null;
  final trimmed = dataUrl.trim();
  if (!trimmed.startsWith('data:')) return null;

  final commaIndex = trimmed.indexOf(',');
  if (commaIndex < 0) return null;

  final scheme = trimmed.substring(0, commaIndex).trim();
  if (!scheme.endsWith('base64')) return null;

  return trimmed.substring(commaIndex + 1);
}

/// Converte binary string para Uint8List.
Uint8List binaryStringToUint8Array(String binaryString) {
  final bytes = Uint8List(binaryString.length);
  for (var i = 0; i < binaryString.length; i++) {
    bytes[i] = binaryString.codeUnitAt(i) & 0xFF;
  }
  return bytes;
}

/// Converte Uint8List para binary string.
String uint8ArrayToBinaryString(Uint8List buffer) =>
    // dart2js converts typed byte lists in chunks with
    // String.fromCharCode.apply (like jsPDF's arrayBufferToBinaryString).
    String.fromCharCodes(buffer);

/// Informações extraídas de um JPEG.
class JpegInfo {
  final int width;
  final int height;
  final int numComponents;
  final String colorSpace;

  const JpegInfo({
    required this.width,
    required this.height,
    required this.numComponents,
    required this.colorSpace,
  });
}

/// Extrai informações básicas de um JPEG a partir dos seus bytes.
///
/// Lê os markers SOF para obter dimensões e número de componentes.
JpegInfo? extractJpegInfo(Uint8List data) {
  if (data.length < 4) return null;
  if (data[0] != 0xFF || data[1] != 0xD8) return null; // SOI marker

  var offset = 2;
  while (offset < data.length - 1) {
    if (data[offset] != 0xFF) break;

    final marker = data[offset + 1];

    // SOF markers (Start of Frame)
    if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xCC) {
      if (offset + 9 >= data.length) break;
      final height = (data[offset + 5] << 8) | data[offset + 6];
      final width = (data[offset + 7] << 8) | data[offset + 8];
      final numComponents = data[offset + 9];

      String colorSpace;
      switch (numComponents) {
        case 1:
          colorSpace = ColorSpaces.deviceGray;
          break;
        case 3:
          colorSpace = ColorSpaces.deviceRGB;
          break;
        case 4:
          colorSpace = ColorSpaces.deviceCMYK;
          break;
        default:
          colorSpace = ColorSpaces.deviceRGB;
      }

      return JpegInfo(
        width: width,
        height: height,
        numComponents: numComponents,
        colorSpace: colorSpace,
      );
    }

    // Skip marker segment
    if (offset + 3 >= data.length) break;
    final segmentLength = (data[offset + 2] << 8) | data[offset + 3];
    offset += segmentLength + 2;
  }

  return null;
}
