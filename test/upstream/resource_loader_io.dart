import 'dart:io';
import 'dart:typed_data';

/// Bytes of [path] (relative to the package root), or `null` if missing.
Uint8List? readPackageFile(String path) {
  final File file = File(path);
  return file.existsSync() ? file.readAsBytesSync() : null;
}

/// Environment variable [name] (`null` in the browser).
String? environmentVariable(String name) => Platform.environment[name];

/// Writes [bytes] to `<temp>/jspdf_actual/<name>` (VM only).
void writeActualOutput(String name, List<int> bytes) {
  File('${Directory.systemTemp.path}/jspdf_actual/$name')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}

/// Path or URL for `doc.loadFile` of the package file [path]: a path
/// relative to the package root on the VM.
String packageFileUrl(String path) => './$path';
