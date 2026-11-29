import 'dart:typed_data';
import '../libs/jpeg_encoder.dart';
import 'addimage.dart';

/// Plugin de suporte a JPEG para PDF.
///
/// Processa dados JPEG e retorna informações necessárias
/// para inserção no documento PDF.
///
/// Portado de modules/jpeg_support.js do jsPDF.

/// Marcadores SOF (Start of Frame) JPEG válidos.
const List<int> _sofMarkers = [
  0xC0,
  0xC1,
  0xC2,
  0xC3,
  0xC4,
  0xC5,
  0xC6,
  0xC7,
];

/// Informações de um JPEG processado para inserção no PDF.
class JpegProcessResult {
  final Uint8List data;
  final int width;
  final int height;
  final String colorSpace;
  final int bitsPerComponent;
  final String filter;
  final int index;
  final String? alias;

  const JpegProcessResult({
    required this.data,
    required this.width,
    required this.height,
    required this.colorSpace,
    this.bitsPerComponent = 8,
    this.filter = 'DCTDecode',
    this.index = 0,
    this.alias,
  });
}

/// Extrai dimensões e número de componentes de dados JPEG brutos.
///
/// Usa o algoritmo de leitura de marcadores SOF para encontrar
/// largura, altura e número de componentes de cor.
JpegInfo? getJpegInfoFromBinary(String binaryData) =>
    _jpegInfo(binaryData.length, binaryData.codeUnitAt);

/// [getJpegInfoFromBinary] on bytes (no binary string conversion).
JpegInfo? getJpegInfoFromBytes(Uint8List bytes) =>
    _jpegInfo(bytes.length, (int i) => bytes[i]);

JpegInfo? _jpegInfo(int len, int Function(int index) at) {
  if (len < 6) return null;

  var blockLength = at(4) * 256 + at(5);

  for (var i = 4; i < len; i += 2) {
    i += blockLength;
    if (i + 9 >= len) break;

    if (_sofMarkers.contains(at(i + 1))) {
      final height = at(i + 5) * 256 + at(i + 6);
      final width = at(i + 7) * 256 + at(i + 8);
      final numComponents = at(i + 9);

      String colorSpace;
      switch (numComponents) {
        case 1:
          colorSpace = ColorSpaces.deviceGray;
          break;
        case 4:
          colorSpace = ColorSpaces.deviceCMYK;
          break;
        case 3:
        default:
          colorSpace = ColorSpaces.deviceRGB;
          break;
      }

      return JpegInfo(
        width: width,
        height: height,
        numComponents: numComponents,
        colorSpace: colorSpace,
      );
    } else {
      if (i + 3 >= len) break;
      blockLength = at(i + 2) * 256 + at(i + 3);
    }
  }

  return null;
}

/// Processa dados JPEG para inserção no PDF.
///
/// [data] pode ser Uint8List (bytes brutos) ou String (binary string).
/// Retorna um [JpegProcessResult] com os dados prontos para o PDF.
JpegProcessResult? processJpeg({
  required dynamic data,
  int index = 0,
  String? alias,
  String? colorSpace,
}) {
  Uint8List bytes;
  if (data is Uint8List) {
    bytes = data;
  } else if (data is String) {
    bytes = binaryStringToUint8Array(data);
  } else {
    return null;
  }

  // Only the header is read: no conversion of the whole image to a string.
  final dims = getJpegInfoFromBytes(bytes);
  if (dims == null) return null;

  // Determina o color space a partir dos dados JPEG
  final resolvedColorSpace = colorSpace ?? dims.colorSpace;

  return JpegProcessResult(
    data: bytes,
    width: dims.width,
    height: dims.height,
    colorSpace: resolvedColorSpace,
    bitsPerComponent: 8,
    filter: DecodeMethod.dctDecode,
    index: index,
    alias: alias,
  );
}

/// Encodes RGBA pixels as a quality-100 JPEG (`new JPEGEncoder(100)`) and
/// processes it with [processJpeg], like jsPDF's BMP, GIF and WebP plugins
/// (`processBMP`, `processGIF89A`, `processWEBP`). The alpha channel is
/// dropped, as in jsPDF.
PdfImage processRgbaAsJpeg(
    Uint8List rgba, int width, int height, int index, String? alias) {
  final Uint8List data =
      JpegEncoder(100).encode(rgba, width, height, quality: 100);
  final JpegProcessResult result =
      processJpeg(data: data, index: index, alias: alias)!;
  return PdfImage(
    data: result.data,
    width: result.width,
    height: result.height,
    colorSpace: result.colorSpace,
    bitsPerComponent: result.bitsPerComponent,
    filter: result.filter,
    alias: alias,
  )..index = index;
}
