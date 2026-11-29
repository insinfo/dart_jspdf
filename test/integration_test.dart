import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Testes de integração entre módulos portados e o núcleo `JsPdf`.
void main() {
  String ttfFontKey(JsPdf pdf) => pdf.fontsByKey.values
      .firstWhere((PdfFont f) => f.metadata['ttf'] != null)
      .key;

  test('Context2D resolve fontFaces do html() via CSS font matching', () {
    final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
    pdf.addFileToVFS(
        'Roboto.ttf',
        base64
            .encode(File('test/assets/Roboto-Regular.ttf').readAsBytesSync()));
    pdf.addFont('Roboto.ttf', 'Roboto');
    final Context2D ctx = pdf.context2d;
    ctx.fontFaces = <FontFace>[
      const FontFace(
          family: 'Minha Fonte',
          ref: FontFaceRef(name: 'Roboto', style: 'normal')),
    ];
    ctx.font = '16px "Minha Fonte", serif';
    ctx.fillText('Olá', 10, 20);
    final String out = pdf.output() as String;
    expect(out, contains('/${ttfFontKey(pdf)} '));
  });

  test('addImage despacha GIF para o decoder local', () {
    final Uint8List buffer = Uint8List(1024);
    final GifWriter writer =
        GifWriter(buffer, 2, 2, palette: <int>[0xff0000, 0x00ff00]);
    writer.addFrame(0, 0, 2, 2, <int>[0, 1, 1, 0]);
    final int length = writer.end();
    final Uint8List gif = Uint8List.sublistView(buffer, 0, length);
    final JsPdf pdf = JsPdf()..addImage(gif, 10, 10, 20, 20);
    final String out = pdf.output() as String;
    expect(out, contains('/Subtype /Image'));
    expect(out, contains('/Width 2'));
    expect(out, contains('/I0 Do'));
  });

  test('texto árabe é modelado pelo plugin instalado por padrão', () {
    final JsPdf pdf = JsPdf();
    final List<dynamic> seen = <dynamic>[];
    pdf.events.subscribe('postProcessText', (List<dynamic> args) {
      seen.add((args.first as Map<dynamic, dynamic>)['text']);
    });
    pdf.text('لا', 10, 10); // lam + alef => ligadura
    expect(seen, isNotEmpty);
    expect(seen.first.toString(), isNot(contains('لا')));
  });
}
