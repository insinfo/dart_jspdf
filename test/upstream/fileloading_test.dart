@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

// jsPDF reads ./test/reference/success.txt (Node); the references of the
// Dart port live in test/upstream/reference.
const String successURL = './test/upstream/reference/success.txt';

void main() {
  group('Module: FileLoad', () {
    test('should load a file (sync)', () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>[successURL];
      final String? file = doc.loadFile(successURL);
      expect(file, 'success');
    });

    test('should fail to load a file (sync)', () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>['fail.txt'];
      final String? file = doc.loadFile('fail.txt');
      expect(file, null);
    });

    test('should load a file (async)', () async {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>[successURL];
      final Completer<String?> done = Completer<String?>();
      doc.loadFile(successURL, sync: false, callback: done.complete);
      expect(await done.future, 'success');
    });

    test('should fail to load a file (async)', () async {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>['fail.txt'];
      final Completer<String?> done = Completer<String?>();
      doc.loadFile('fail.txt', sync: false, callback: done.complete);
      expect(await done.future, null);
    });
  });

  group('Module: FileLoad (Node permissions)', () {
    final String absSuccess = File(successURL).absolute.path;

    test(
        'should throw if neither process.permission nor jsPDF.allowFsRead is '
        'set', () {
      // Dart has no process.permission: only allowFsRead applies.
      final JsPdf doc = JsPdf();
      doc.allowFsRead = null;

      expect(
          () => doc.loadFile(absSuccess),
          throwsA(predicate((Object? e) => '$e'.contains(
              RegExp('Trying to read a file from local file system')))));
    });

    test('should allow reading via process.permission for exact absolute path',
        () {},
        skip: 'Node only: Node.js process.permission has no Dart equivalent.');

    test('should deny reading via process.permission when has() returns false',
        () {},
        skip: 'Node only: Node.js process.permission has no Dart equivalent.');

    test(
        'should allow reading via process.permission with wildcard-like '
        'directory prefix',
        () {},
        skip: 'Node only: Node.js process.permission has no Dart equivalent.');

    test(
        'should allow reading via jsPDF.allowFsRead using absolute path (no '
        'wildcard)', () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>[absSuccess];
      final String? data = doc.loadFile(absSuccess);
      expect(data, 'success');
    });

    test(
        'should allow reading via jsPDF.allowFsRead using relative path (no '
        'wildcard)', () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>['./test/upstream/reference/success.txt'];
      final String? data =
          doc.loadFile('./test/upstream/reference/success.txt');
      expect(data, 'success');
    });

    test('should allow reading via jsPDF.allowFsRead using wildcard prefix',
        () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>['./test/upstream/reference/*'];
      final String? data =
          doc.loadFile('./test/upstream/reference/success.txt');
      expect(data, 'success');
    });

    test('should deny reading when jsPDF.allowFsRead pattern does not match',
        () {
      final JsPdf doc = JsPdf();
      doc.allowFsRead = <String>[
        './other/dir/*',
        './test/upstream/reference/deny.txt'
      ];
      expect(
          () => doc.loadFile('./test/upstream/reference/success.txt'),
          throwsA(predicate(
              (Object? e) => '$e'.contains(RegExp('Permission denied')))));
    });
  });
}
