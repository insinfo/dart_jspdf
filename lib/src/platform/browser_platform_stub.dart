import 'dart:typed_data';

Uint8List? extractImageBytes(dynamic imageData) => null;

Object createPdfBlob(ByteBuffer data) {
  throw UnsupportedError(
      'PDF Blob output is only available in a browser runtime.');
}

String createPdfBlobUrl(ByteBuffer data) {
  throw UnsupportedError(
      'PDF blob URL output is only available in a browser runtime.');
}

void savePdfBytes(ByteBuffer data, String filename) {
  throw UnsupportedError(
      'PDF download is only available in a browser runtime.');
}

/// Popup opener used by the `*newwindow` outputs (see the browser
/// implementation). Never called outside a browser.
Object? Function() pdfWindowOpener = () => null;

Object? openDataUrlNewWindow(String dataUri, String filename) {
  throw UnsupportedError(
      'The option dataurlnewwindow just works in a browser-environment.');
}

Object? openPdfJsNewWindow(
    String pdfJsUrl, String filename, String Function() blobUrl) {
  throw UnsupportedError(
      'The option pdfjsnewwindow just works in a browser-environment.');
}

Object? openPdfObjectNewWindow(
    Map<String, Object?> options, String Function() dataUrl) {
  throw UnsupportedError(
      'The option pdfobjectnewwindow just works in a browser-environment.');
}
