// Image data URLs embedded in the upstream jsPDF specs (addimage, png, jpeg,
// gif, webp, bmp, filetypeRecognition, base64, encryption, ...), extracted
// verbatim to test/upstream/fixtures/<name>.txt.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// Reads the data URL (or base64 string) stored in
/// `test/upstream/fixtures/<name>.txt`.
String fixture(String name) =>
    File('test/upstream/fixtures/$name.txt').readAsStringSync();

/// The base64 payload of a data URL (`...;base64,<payload>`).
String base64Payload(String dataUrl) =>
    dataUrl.substring(dataUrl.indexOf(';base64,') + ';base64,'.length);
