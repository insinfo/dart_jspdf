/// Browser implementation of the `fileloading` module (port of
/// `browserRequest` from jsPDF's `modules/fileloading.js`).
///
/// Uses `XMLHttpRequest` with the `x-user-defined` charset trick so that the
/// response text maps 1:1 to bytes. All errors are swallowed and reported as
/// `null`, like jsPDF.
library;

import 'dart:html';

/// Whether synchronous loading is supported on this runtime.
bool get supportsSyncFileLoading => true;

/// Name of the active implementation (for diagnostics/tests).
String get fileLoadingPlatform => 'html';

const String _binaryMimeType = 'text/plain; charset=x-user-defined';

String _sanitizeUnicode(String data) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < data.length; i++) {
    buffer.writeCharCode(data.codeUnitAt(i) & 0xff);
  }
  return buffer.toString();
}

/// Synchronously loads [url] (sync XHR). [allowFsRead] is ignored in the
/// browser (it only guards local file system access on the VM).
String? platformLoadFileSync(String url, {List<String>? allowFsRead}) {
  try {
    final HttpRequest request = HttpRequest();
    request.open('GET', url, async: false);
    request.overrideMimeType(_binaryMimeType);
    request.send();
    if (request.status == 200) {
      return _sanitizeUnicode(request.responseText ?? '');
    }
  } catch (_) {
    // jsPDF ignores request errors and returns undefined.
  }
  return null;
}

/// Asynchronously loads [url] (async XHR).
Future<String?> platformLoadFileAsync(String url,
    {List<String>? allowFsRead}) async {
  try {
    final HttpRequest request =
        await HttpRequest.request(url, mimeType: _binaryMimeType);
    if (request.status == 200) {
      return _sanitizeUnicode(request.responseText ?? '');
    }
  } catch (_) {
    // Network/HTTP errors resolve to null, like jsPDF's callback(undefined).
  }
  return null;
}
