import 'dart:async';
import 'dart:html';
import 'dart:js_util' as js_util;
import 'dart:typed_data';

import '../libs/zlib_codec.dart';
import '../modules/addimage.dart'
    show atob, binaryStringToUint8Array, jsUnescape;
import 'file_loading_html.dart' show platformLoadFileSync;

/// Decodes [base64] with the browser's native `atob` (much faster than
/// dart:convert with dart2js). Returns `null` for input `atob` rejects, so
/// the caller falls back to dart:convert (and its error messages).
Uint8List? nativeBase64Decode(String base64) {
  final String binary;
  try {
    binary = window.atob(base64);
  } on Object {
    return null;
  }
  final int n = binary.length;
  final Uint8List bytes = Uint8List(n);
  for (int i = 0; i < n; i++) {
    bytes[i] = binary.codeUnitAt(i);
  }
  return bytes;
}

Uint8List? extractImageBytes(dynamic imageData) {
  // addimage.js getImageDataFromElement: an <img> whose src is a base64
  // data URL is decoded directly (keeping the original encoded bytes);
  // any other src is loaded synchronously like jsPDF's loadFile(src, true).
  if (imageData is ImageElement && imageData.hasAttribute('src')) {
    final String src = imageData.getAttribute('src') ?? '';
    if (src.startsWith('data:image/')) {
      return binaryStringToUint8Array(
          atob(jsUnescape(src).split('base64,').last));
    }
    // Unlike jsPDF, an empty src is not fetched (it would load the page).
    final String? loaded = src.isEmpty ? null : platformLoadFileSync(src);
    if (loaded != null) {
      return binaryStringToUint8Array(loaded);
    }
  }
  if (imageData is CanvasElement &&
      (imageData.width == 0 || imageData.height == 0)) {
    throw ArgumentError('Given canvas must have data. Canvas width: '
        '${imageData.width}, height: ${imageData.height}');
  }

  if (imageData is ImageData) {
    return _rgbaToPng(
      imageData.data,
      imageData.width,
      imageData.height,
    );
  }

  CanvasElement? canvas;
  if (imageData is CanvasElement) {
    canvas = imageData;
  } else if (imageData is ImageElement) {
    final int width = imageData.naturalWidth > 0
        ? imageData.naturalWidth
        : imageData.width ?? 0;
    final int height = imageData.naturalHeight > 0
        ? imageData.naturalHeight
        : imageData.height ?? 0;
    if (width <= 0 || height <= 0) return null;
    canvas = CanvasElement(width: width, height: height);
    canvas.context2D.drawImageScaled(imageData, 0, 0, width, height);
  }

  if (canvas == null || canvas.width == null || canvas.height == null) {
    return null;
  }
  final ImageData imageData2D = canvas.context2D.getImageData(
    0,
    0,
    canvas.width!,
    canvas.height!,
  );
  return _rgbaToPng(imageData2D.data, canvas.width!, canvas.height!);
}

Blob createPdfBlob(ByteBuffer data) => Blob(<Object>[data], 'application/pdf');

String createPdfBlobUrl(ByteBuffer data) =>
    Url.createObjectUrlFromBlob(createPdfBlob(data));

void savePdfBytes(ByteBuffer data, String filename) {
  final Blob blob = createPdfBlob(data);
  final String url = Url.createObjectUrlFromBlob(blob);
  final AnchorElement anchor = AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..style.display = 'none';

  document.body!.append(anchor);
  anchor.click();

  Future<void>.delayed(const Duration(milliseconds: 500), () {
    anchor.remove();
    Url.revokeObjectUrl(url);
  });
}

/// Opens the popup used by the `dataurlnewwindow`, `pdfjsnewwindow` and
/// `pdfobjectnewwindow` outputs (jsPDF `globalObject.open()`). Returns the
/// raw JavaScript window object, or `null` when the popup was blocked.
///
/// Test seam: tests replace it with a function returning a fake window (a JS
/// object with a `document` and, for `pdfobjectnewwindow`, a `PDFObject`),
/// as jsPDF's specs do with `spyOn(global, "open")`.
Object? Function() pdfWindowOpener = _openWindow;

Object? _openWindow() =>
    js_util.callMethod<Object?>(window, 'open', const <Object?>[]);

const String _pdfObjectDefaultUrl =
    'https://cdnjs.cloudflare.com/ajax/libs/pdfobject/2.1.1/pdfobject.min.js';
const String _pdfObjectIntegrity = 'sha512-4ze/a9/4jqu+tX9dfOqJYSvyYd5M6qum/'
    '3HpCLr+/Jqf0whc37VUbkpNGHR7/8pSnCFw47T1fmIpwBV7UySh3g==';

/// jsPDF `initializeNewWindow`: empties the popup's head and body and adds
/// the full-size iframe style. All content is created through DOM APIs, so
/// filenames/URLs are never parsed as HTML.
(HtmlDocument, Element) _initializeNewWindow(Object popup) {
  final HtmlDocument doc =
      js_util.getProperty<Object?>(popup, 'document') as HtmlDocument;
  final Element html = doc.documentElement!;
  Element? head = doc.head;
  Element? body = doc.body;
  if (head == null) {
    head = doc.createElement('head');
    html.append(head);
  }
  if (body == null) {
    body = doc.createElement('body');
    html.append(body);
  }
  head.nodes.clear();
  body.nodes.clear();
  head.append(doc.createElement('style')
    ..text = 'html, body { padding: 0; margin: 0; } '
        'iframe { width: 100%; height: 100%; border: 0;}');
  return (doc, body);
}

/// `output('dataurlnewwindow')`: shows [dataUri] in an iframe of a popup.
Object? openDataUrlNewWindow(String dataUri, String filename) {
  final Object? popup = pdfWindowOpener();
  if (popup != null) {
    final (HtmlDocument doc, Element body) = _initializeNewWindow(popup);
    body.append(doc.createElement('iframe')..setAttribute('src', dataUri));
    doc.title = filename;
  }
  return popup;
}

/// `output('pdfjsnewwindow')`: opens the PDF.js viewer at [pdfJsUrl] in a
/// popup and hands it the PDF's blob URL ([blobUrl]) once it has loaded.
Object? openPdfJsNewWindow(
    String pdfJsUrl, String filename, String Function() blobUrl) {
  final Object? popup = pdfWindowOpener();
  if (popup != null) {
    final (HtmlDocument doc, Element body) = _initializeNewWindow(popup);
    final String queryChar = pdfJsUrl.contains('?') ? '&' : '?';
    final Element viewer = doc.createElement('iframe')
      ..id = 'pdfViewer'
      ..setAttribute('width', '500px')
      ..setAttribute('height', '400px')
      ..setAttribute(
          'src',
          '$pdfJsUrl${queryChar}file=&downloadName='
              '${Uri.encodeComponent(filename)}');
    viewer.onLoad.listen((_) {
      doc.title = filename;
      final Object? contentWindow =
          js_util.getProperty<Object?>(viewer, 'contentWindow');
      final Object? app = contentWindow == null
          ? null
          : js_util.getProperty<Object?>(contentWindow, 'PDFViewerApplication');
      // jsPDF throws a TypeError here when the page is not a PDF.js viewer.
      if (app != null) {
        js_util.callMethod<Object?>(app, 'open', <Object?>[blobUrl()]);
      }
    });
    body.append(viewer);
  }
  return popup;
}

/// `output('pdfobjectnewwindow')`: loads PDFObject in a popup (from
/// `options['pdfObjectUrl']`, or the pinned cdnjs build with Subresource
/// Integrity) and embeds the PDF ([dataUrl]) with [options] once loaded.
Object? openPdfObjectNewWindow(
    Map<String, Object?> options, String Function() dataUrl) {
  final Object? customUrl = options['pdfObjectUrl'];
  final bool useDefaultUrl =
      customUrl == null || customUrl == '' || customUrl == false;
  final Object? popup = pdfWindowOpener();
  if (popup != null) {
    final (HtmlDocument doc, Element body) = _initializeNewWindow(popup);
    final Element script = doc.createElement('script')
      ..setAttribute(
          'src', useDefaultUrl ? _pdfObjectDefaultUrl : customUrl.toString());
    if (useDefaultUrl) {
      script
        ..setAttribute('integrity', _pdfObjectIntegrity)
        ..setAttribute('crossorigin', 'anonymous');
    }
    script.onLoad.listen((_) {
      final Object? pdfObject =
          js_util.getProperty<Object?>(popup, 'PDFObject');
      js_util.callMethod<Object?>(
          pdfObject!, 'embed', <Object?>[dataUrl(), js_util.jsify(options)]);
    });
    body.append(script);
  }
  return popup;
}

Uint8List _rgbaToPng(Uint8ClampedList rgba, int width, int height) {
  final BytesBuilder raw = BytesBuilder(copy: false);
  final int rowLength = width * 4;
  for (int y = 0; y < height; y++) {
    raw.addByte(0);
    raw.add(rgba.sublist(y * rowLength, (y + 1) * rowLength));
  }

  final BytesBuilder png = BytesBuilder(copy: false);
  png.add(const <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  png.add(_pngChunk('IHDR', <int>[
    ..._uint32(width),
    ..._uint32(height),
    8,
    6,
    0,
    0,
    0,
  ]));
  png.add(_pngChunk('IDAT', ZLibCodec().encode(raw.takeBytes())));
  png.add(_pngChunk('IEND', const <int>[]));
  return png.takeBytes();
}

List<int> _pngChunk(String type, List<int> data) {
  final List<int> typeBytes = type.codeUnits;
  return <int>[
    ..._uint32(data.length),
    ...typeBytes,
    ...data,
    ..._uint32(_crc32(typeBytes, data)),
  ];
}

List<int> _uint32(int value) => <int>[
      (value >> 24) & 0xff,
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ];

int _crc32(List<int> type, List<int> data) {
  int crc = 0xffffffff;
  for (final int byte in type) {
    crc = _crc32Byte(crc, byte);
  }
  for (final int byte in data) {
    crc = _crc32Byte(crc, byte);
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

int _crc32Byte(int crc, int byte) {
  int value = (crc ^ byte) & 0xff;
  for (int k = 0; k < 8; k++) {
    if ((value & 1) != 0) {
      value = 0xedb88320 ^ (value >> 1);
    } else {
      value >>= 1;
    }
  }
  return (crc >> 8) ^ value;
}
