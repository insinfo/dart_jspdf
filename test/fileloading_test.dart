@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/modules/fileloading.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late File binary;
  late File other;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('jspdf_fileloading_');
    Directory('${tmp.path}/fonts').createSync();
    binary = File('${tmp.path}/fonts/data.bin')
      ..writeAsBytesSync(<int>[0x00, 0x01, 0x7f, 0x80, 0xff, 0x41]);
    other = File('${tmp.path}/secret.txt')..writeAsStringSync('secret');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('uses the io implementation on the VM', () {
    expect(fileLoadingImplementation, 'io');
    expect(fileLoadingSupportsSync, isTrue);
  });

  test('reading is disabled without allowFsRead', () {
    final JsPdf doc = JsPdf();
    expect(doc.allowFsRead, isNull);
    expect(
        () => doc.loadFile(binary.path), throwsA(isA<FileSystemException>()));
  });

  test('allowFsRead is stored in pluginData', () {
    final JsPdf doc = JsPdf();
    doc.allowFsRead = <String>['${tmp.path}/fonts/*'];
    expect(doc.pluginData[allowFsReadPluginKey], isA<List<String>>());
    expect(doc.allowFsRead, <String>['${tmp.path}/fonts/*']);
    doc.allowFsRead = null;
    expect(doc.pluginData.containsKey(allowFsReadPluginKey), isFalse);
  });

  test('reads an allowed file synchronously as a binary string', () {
    final JsPdf doc = JsPdf()..allowFsRead = <String>['${tmp.path}/fonts/*'];
    final String? data = doc.loadFile(binary.path);
    expect(data, isNotNull);
    expect(data!.codeUnits, <int>[0x00, 0x01, 0x7f, 0x80, 0xff, 0x41]);
    expect(doc.loadImageFile(binary.path)!.length, 6);
  });

  test('exact path entries and relative paths are resolved', () {
    final JsPdf doc = JsPdf()..allowFsRead = <String>[other.path];
    expect(doc.loadFile(other.path), 'secret');
    final String relative = '${tmp.path}/fonts/../secret.txt';
    expect(doc.loadFile(relative), 'secret');
  });

  test('denies paths outside allowFsRead', () {
    final JsPdf doc = JsPdf()..allowFsRead = <String>['${tmp.path}/fonts/*'];
    expect(() => doc.loadFile(other.path), throwsA(isA<FileSystemException>()));
    // Path traversal is resolved before matching.
    expect(() => doc.loadFile('${tmp.path}/fonts/../secret.txt'),
        throwsA(isA<FileSystemException>()));
  });

  test('missing files return null', () {
    final JsPdf doc = JsPdf()..allowFsRead = <String>['${tmp.path}/*'];
    expect(doc.loadFile('${tmp.path}/missing.ttf'), isNull);
  });

  test('async variants', () async {
    final JsPdf doc = JsPdf()..allowFsRead = <String>['${tmp.path}/fonts/*'];
    expect((await doc.loadFileAsync(binary.path))!.length, 6);

    final Completer<String?> completer = Completer<String?>();
    final String? immediate =
        doc.loadFile(binary.path, sync: false, callback: completer.complete);
    expect(immediate, isNull);
    expect((await completer.future)!.codeUnitAt(4), 0xff);

    final Completer<String?> denied = Completer<String?>();
    doc.loadFile(other.path, sync: false, callback: denied.complete);
    expect(await denied.future, isNull);
  });

  test('pdfLoadFile works without a document', () {
    expect(
        pdfLoadFile(other.path, allowFsRead: <String>[other.path]), 'secret');
  });
}
