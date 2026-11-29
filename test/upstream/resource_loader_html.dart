import 'dart:html';
import 'dart:typed_data';

/// Bytes of [path] (relative to the package root, served by the test
/// runner), or `null` if missing. Uses a synchronous XHR with the
/// `x-user-defined` charset, as jsPDF's test/utils/compare.js does.
Uint8List? readPackageFile(String path) {
  final HttpRequest request = HttpRequest()
    ..open('GET', packageFileUrl(path), async: false)
    ..overrideMimeType('text/plain; charset=x-user-defined');
  try {
    request.send();
  } on Object {
    return null;
  }
  if (request.status != 200) return null;
  final String text = request.responseText ?? '';
  final Uint8List out = Uint8List(text.length);
  for (int i = 0; i < text.length; i++) {
    out[i] = text.codeUnitAt(i) & 0xff;
  }
  return out;
}

/// Environment variable [name] (`null` in the browser).
String? environmentVariable(String name) => null;

/// No-op in the browser.
void writeActualOutput(String name, List<int> bytes) {}

/// URL of the package file [path] on the test server (for `doc.loadFile`,
/// which uses XHR in the browser): the test pages live under
/// `<server root>/test/...`.
String packageFileUrl(String path) {
  final String base = Uri.base.path;
  final int test = base.indexOf('/test/');
  final String root = test < 0 ? '' : base.substring(0, test);
  return '$root/$path';
}
