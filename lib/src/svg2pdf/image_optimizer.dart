part of 'svg2pdf.dart';

// Raster image optimization (Dart-only extension, see
// Svg2pdfOptions.maxImageResolution and Svg2pdfOptions.useBrowserCodecs).
//
// An image drawn with more pixels than the page needs is replaced by a
// downsampled copy, stored under its own alias. The copies of a document are
// shared by every svg2pdf call on it, so each image is processed once, not
// once per page. In the asynchronous svg2pdf the copy is reserved while
// drawing (a placeholder with the final size: the content stream only
// refers to its index) and its pixels are computed after the drawing, with
// the browser codecs when available.

/// Downsampled copies of the images of one document.
class _DocImages {
  /// Source key (see [_sourceKey]) to its copies.
  final Map<String, List<_ImageCopy>> copies = <String, List<_ImageCopy>>{};

  /// Aliases of images reserved for lossless browser deflating.
  final Set<String> deflated = <String>{};
}

class _ImageCopy {
  final int width;
  final int height;
  final String alias;
  _ImageCopy(this.width, this.height, this.alias);
}

/// Work left for after the drawing (asynchronous [svg2pdf]).
class _PendingImage {
  /// Alias of the reserved image.
  final String alias;

  /// Encoded source image.
  final Uint8List source;

  /// Target size; equal to the source size for a lossless deflate.
  final int width;
  final int height;

  /// Downsample ([width] x [height]) or only deflate the pixels.
  final bool downsample;

  _PendingImage(this.alias, this.source, this.width, this.height,
      {required this.downsample});
}

final Expando<_DocImages> _docImages = Expando<_DocImages>('svg2pdf images');

_DocImages _imagesOf(JsPdf pdf) => _docImages[pdf] ??= _DocImages();

/// Identity of encoded image bytes (jsPDF hashes images the same way).
String _sourceKey(Uint8List data) => '${data.length}_${sHashCode(data)}';

/// A copy is not worth it below this reduction of each side.
const double _minReduction = 0.85;

/// Pixel size to downsample an [iw] x [ih] image drawn at [w] x [h] user
/// units to, or `null` when it has no more pixels than needed.
(int, int)? _downsampleTarget(
    Context context, double w, double h, int iw, int ih) {
  final double? ppi = context.engine.maxImageResolution;
  if (ppi == null ||
      !(ppi > 0) ||
      iw <= 0 ||
      ih <= 0 ||
      !context.streamTransformKnown) {
    return null;
  }
  // user units -> points of the page
  final PdfMatrix m =
      context.pdf.matrixMult(context.transform, context.streamTransform);
  final double ptW = w.abs() * math.sqrt(m.sx * m.sx + m.shy * m.shy);
  final double ptH = h.abs() * math.sqrt(m.shx * m.shx + m.sy * m.sy);
  final double scale = math.max(ptW * ppi / 72 / iw, ptH * ppi / 72 / ih);
  if (!scale.isFinite || scale <= 0 || scale > _minReduction) return null;
  return (
    math.max(1, (iw * scale).ceil()),
    math.max(1, (ih * scale).ceil()),
  );
}

/// The alias to draw [data] (an [iw] x [ih] raster image drawn at [w] x [h]
/// user units) with, when it is replaced by an optimized image; `null` to
/// embed [data] as it is.
String? _optimizedImageAlias(
    Context context, Uint8List data, int iw, int ih, double w, double h) {
  final (int, int)? target = _downsampleTarget(context, w, h, iw, ih);
  if (target == null) return _losslessDeflateAlias(context, data);
  final (int tw, int th) = target;
  final _DocImages docImages = _imagesOf(context.pdf);
  final String key = _sourceKey(data);
  final List<_ImageCopy> copies =
      docImages.copies.putIfAbsent(key, () => <_ImageCopy>[]);
  // the smallest copy that is large enough (another drawing of the image)
  _ImageCopy? best;
  for (final _ImageCopy c in copies) {
    if (c.width >= tw * 0.98 &&
        c.height >= th * 0.98 &&
        (best == null || c.width < best.width)) {
      best = c;
    }
  }
  if (best != null) return best.alias;

  final String alias = 'svg2pdf:$key:${tw}x$th';
  final List<_PendingImage>? pending = context.engine._pendingImages;
  if (pending != null) {
    context.pdf.setPreparedImage(alias, _placeholder(tw, th, alias));
    pending.add(_PendingImage(alias, data, tw, th, downsample: true));
  } else {
    final PdfImage? image = _downsampleWithDart(
        context.pdf, data, tw, th, context.engine.imageQuality);
    if (image == null) return null; // undecodable here: embed as it is
    context.pdf.setPreparedImage(alias, image);
  }
  copies.add(_ImageCopy(tw, th, alias));
  return alias;
}

/// For documents with `compress: true`, in the asynchronous [svg2pdf] with
/// the browser `CompressionStream`: an 8-bit RGB or RGBA PNG is decoded in
/// Dart (losslessly) and its pixels deflated by the browser after the
/// drawing, instead of jsPDF's 'SLOW' Dart deflate while drawing (seconds
/// for a large image). Returns the alias `addImage` uses for [data].
String? _losslessDeflateAlias(Context context, Uint8List data) {
  final JsPdf pdf = context.pdf;
  if (context.engine._pendingImages == null ||
      !webDeflateAvailable ||
      !pdf.compressesStreams ||
      !_isPlainPng(data)) {
    return null;
  }
  // the alias addImage computes for these bytes
  final String alias = '${sHashCode(data)}';
  final _DocImages docImages = _imagesOf(pdf);
  if (docImages.deflated.contains(alias)) return alias;
  if (pdf.hasImageAlias(alias)) return null; // already embedded by addImage
  final ImageHeaderSize size = readImageHeaderSize(data)!;
  final int w = size.width, h = size.height;
  pdf.setPreparedImage(alias, _placeholder(w, h, alias));
  context.engine._pendingImages!
      .add(_PendingImage(alias, data, w, h, downsample: false));
  docImages.deflated.add(alias);
  return alias;
}

/// Non-interlaced 8-bit truecolor PNG, with or without alpha.
bool _isPlainPng(Uint8List b) =>
    b.length > 29 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[12] == 0x49 && // IHDR
    b[24] == 8 && // bit depth
    (b[25] == 2 || b[25] == 6) && // RGB, RGBA
    b[28] == 0; // no interlace

PdfImage _placeholder(int w, int h, String alias) => PdfImage(
      data: Uint8List(0),
      width: w,
      height: h,
      colorSpace: ColorSpaces.deviceRGB,
      bitsPerComponent: 8,
      alias: alias,
    );

/// Encodes the reserved images (asynchronous [svg2pdf], after the drawing).
Future<void> _finishPendingImages(
    JsPdf pdf, List<_PendingImage> pending, double quality) async {
  for (final _PendingImage job in pending) {
    PdfImage? image;
    try {
      image = job.downsample
          ? await _downsampleWithBrowser(
                  pdf, job.source, job.width, job.height, quality) ??
              _downsampleWithDart(
                  pdf, job.source, job.width, job.height, quality)
          : await _deflateWithBrowser(job.source);
    } on Object {
      image = null;
    }
    // undecodable: as the source would have been, or a transparent pixel
    image ??= _sourceImage(pdf, job.source) ?? _transparentPixel();
    pdf.setPreparedImage(job.alias, image);
  }
  pending.clear();
}

PdfImage? _sourceImage(JsPdf pdf, Uint8List data) {
  try {
    return pdf.getImageProperties(data);
  } on Object {
    return null;
  }
}

PdfImage _transparentPixel() =>
    processRGBA(RgbaImageData(data: Uint8List(4), width: 1, height: 1), 0);

/// Downsampling with the browser codecs, or `null` when unavailable.
Future<PdfImage?> _downsampleWithBrowser(
    JsPdf pdf, Uint8List data, int w, int h, double quality) async {
  final WebDecodedImage? decoded = await webDecodeImage(data,
      mimeType: _mimeType(data), width: w, height: h);
  if (decoded == null || decoded.width != w || decoded.height != h) {
    return null;
  }
  return _encodePixels(pdf, decoded.rgba, w, h, quality, browser: true);
}

/// Downsampling in Dart (synchronous), or `null` for undecodable data.
PdfImage? _downsampleWithDart(
    JsPdf pdf, Uint8List data, int w, int h, double quality) {
  final raster.RasterImage? source =
      _decodeRaster(_ImageResource(data, _mimeType(data) ?? ''));
  if (source == null) return null;
  final Uint8List rgba =
      _resampleRgba(source.rgba, source.width, source.height, w, h);
  final Uint8List jpeg = JpegEncoder(_jpegQuality(quality)).encode(rgba, w, h);
  return _isOpaque(rgba)
      ? pdf.getImageProperties(jpeg)
      : processRGBA(RgbaImageData(data: rgba, width: w, height: h), 0);
}

/// Opaque pixels as JPEG, others as RGB + soft mask (deflated by the
/// browser when [browser] and the document compresses its streams).
Future<PdfImage> _encodePixels(
    JsPdf pdf, Uint8List rgba, int w, int h, double quality,
    {required bool browser}) async {
  if (_isOpaque(rgba)) {
    final Uint8List jpeg = (browser
            ? await webEncodeJpeg(rgba, w, h, quality.clamp(0.0, 1.0))
            : null) ??
        JpegEncoder(_jpegQuality(quality)).encode(rgba, w, h);
    return pdf.getImageProperties(jpeg);
  }
  if (browser && pdf.compressesStreams) {
    final PdfImage? deflated = await _deflatedRgba(rgba, w, h);
    if (deflated != null) return deflated;
  }
  return processRGBA(RgbaImageData(data: rgba, width: w, height: h), 0);
}

/// RGB + soft mask (when not opaque) deflated by the browser.
Future<PdfImage?> _deflatedRgba(Uint8List rgba, int w, int h) async {
  final int n = w * h;
  final Uint8List rgb = Uint8List(n * 3);
  final Uint8List alpha = Uint8List(n);
  bool opaque = true;
  for (int i = 0, j = 0; i < n; i++, j += 3) {
    final int o = i * 4;
    rgb[j] = rgba[o];
    rgb[j + 1] = rgba[o + 1];
    rgb[j + 2] = rgba[o + 2];
    final int a = rgba[o + 3];
    alpha[i] = a;
    if (a != 255) opaque = false;
  }
  final Uint8List? rgbZ = await webDeflate(rgb);
  final Uint8List? alphaZ = opaque ? null : await webDeflate(alpha);
  if (rgbZ == null || (!opaque && alphaZ == null)) return null;
  return PdfImage(
    data: rgbZ,
    width: w,
    height: h,
    colorSpace: ColorSpaces.deviceRGB,
    bitsPerComponent: 8,
    filter: 'FlateDecode',
    sMask: alphaZ,
  )..predictor = 1;
}

/// Lossless: the PNG pixels decoded in Dart, deflated by the browser.
Future<PdfImage?> _deflateWithBrowser(Uint8List data) async {
  final DecodedPng png = decodePng(data);
  if (png.depth != 8 || (png.colorType != 2 && png.colorType != 6)) {
    return null;
  }
  final int w = png.width, h = png.height;
  if (png.colorType == 2) {
    final Uint8List? z = await webDeflate(png.data);
    if (z == null) return null;
    return PdfImage(
      data: z,
      width: w,
      height: h,
      colorSpace: ColorSpaces.deviceRGB,
      bitsPerComponent: 8,
      filter: 'FlateDecode',
    )..predictor = 1;
  }
  return _deflatedRgba(png.data, w, h);
}

int _jpegQuality(double quality) => (quality * 100).round().clamp(1, 100);

bool _isOpaque(Uint8List rgba) {
  for (int i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) return false;
  }
  return true;
}

String? _mimeType(Uint8List data) {
  switch (getImageFileTypeByImageData(data).toUpperCase()) {
    case 'PNG':
      return 'image/png';
    case 'JPEG':
    case 'JPG':
      return 'image/jpeg';
    case 'GIF87A':
    case 'GIF89A':
    case 'GIF':
      return 'image/gif';
    case 'WEBP':
      return 'image/webp';
    case 'BMP':
      return 'image/bmp';
  }
  return null;
}

/// Area-average (box filter) downsampling of non-premultiplied RGBA, with
/// colors weighted by alpha so transparent pixels do not darken the edges.
Uint8List _resampleRgba(Uint8List src, int sw, int sh, int dw, int dh) {
  final Uint8List out = Uint8List(dw * dh * 4);
  // source column range and weights of each destination column
  final Int32List x0 = Int32List(dw);
  final Int32List x1 = Int32List(dw);
  final Float64List xw0 = Float64List(dw); // weight of the first column
  final Float64List xw1 = Float64List(dw); // weight of the last column
  final double fx = sw / dw;
  for (int x = 0; x < dw; x++) {
    final double a = x * fx, b = (x + 1) * fx;
    x0[x] = a.floor();
    x1[x] = math.min(sw - 1, (b - 1e-9).floor());
    xw0[x] = x0[x] == x1[x] ? b - a : x0[x] + 1 - a;
    xw1[x] = x0[x] == x1[x] ? 0 : b - x1[x];
  }
  final Float64List acc = Float64List(dw * 4);
  final double fy = sh / dh;
  final double area = fx * fy;
  for (int y = 0; y < dh; y++) {
    acc.fillRange(0, acc.length, 0);
    final double a = y * fy, b = (y + 1) * fy;
    final int y0 = a.floor();
    final int y1 = math.min(sh - 1, (b - 1e-9).floor());
    for (int sy = y0; sy <= y1; sy++) {
      final double wy = y0 == y1
          ? b - a
          : sy == y0
              ? y0 + 1 - a
              : sy == y1
                  ? b - y1
                  : 1.0;
      final int row = sy * sw * 4;
      for (int x = 0; x < dw; x++) {
        final int first = x0[x], last = x1[x];
        final int ao = x * 4;
        for (int sx = first; sx <= last; sx++) {
          final double wx = sx == first
              ? xw0[x]
              : sx == last
                  ? xw1[x]
                  : 1.0;
          final int o = row + sx * 4;
          final double wa = wx * wy * src[o + 3];
          acc[ao] += src[o] * wa;
          acc[ao + 1] += src[o + 1] * wa;
          acc[ao + 2] += src[o + 2] * wa;
          acc[ao + 3] += wa;
        }
      }
    }
    for (int x = 0; x < dw; x++) {
      final int ao = x * 4, o = (y * dw + x) * 4;
      final double sumA = acc[ao + 3];
      if (sumA > 0) {
        out[o] = (acc[ao] / sumA).round().clamp(0, 255);
        out[o + 1] = (acc[ao + 1] / sumA).round().clamp(0, 255);
        out[o + 2] = (acc[ao + 2] / sumA).round().clamp(0, 255);
        out[o + 3] = (sumA / area).round().clamp(0, 255);
      }
    }
  }
  return out;
}
