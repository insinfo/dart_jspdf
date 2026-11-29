// Generates `example.pdf` on the Dart VM.
//
// The same API works on the Web: replace the file write with
// `pdf.save('example.pdf')` or `pdf.output('bloburl')`.
import 'dart:io';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';

void main() {
  final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));

  pdf.setDocumentProperties(<String, String>{
    'title': 'jsPDF for Dart',
    'author': 'jspdf example',
  });

  // Text with standard fonts, alignment and automatic wrapping.
  pdf
    ..setFont('helvetica', fontStyle: 'bold')
    ..setFontSize(22)
    ..text('jsPDF for Dart', 105, 20, align: 'center')
    ..setFont('helvetica', fontStyle: 'normal')
    ..setFontSize(11)
    ..text(
      'Pure Dart PDF generation for the Web and the Dart VM. This paragraph '
      'is wrapped automatically with the maxWidth option.',
      20,
      32,
      maxWidth: 170,
    );

  // Vector drawing.
  pdf
    ..setDrawColor(40, 90, 200)
    ..setFillColor(220, 230, 255)
    ..setLineWidth(0.5)
    ..rect(20, 50, 80, 30, 'FD')
    ..circle(140, 65, 15, 'S');

  // Canvas 2D API with a real PDF gradient.
  final Context2D ctx = pdf.context2d;
  final CanvasGradient gradient = ctx.createLinearGradient(20, 95, 190, 95);
  gradient
    ..addColorStop(0, '#ff5f6d')
    ..addColorStop(1, '#ffc371');
  ctx
    ..fillStyle = gradient
    ..fillRect(20, 90, 170, 20);

  // Vector SVG.
  pdf.addSvgAsImage(
    '<svg viewBox="0 0 100 100">'
    '<circle cx="50" cy="50" r="40" fill="orange" stroke="black" stroke-width="4"/>'
    '<path d="M30 55 L45 70 L72 35" fill="none" stroke="white" stroke-width="8"/>'
    '</svg>',
    20,
    120,
    40,
    40,
  );

  // Raw RGBA pixels (with transparency).
  final Uint8List pixels = Uint8List(32 * 32 * 4);
  for (int i = 0; i < 32 * 32; i++) {
    pixels[i * 4] = (i % 32) * 8;
    pixels[i * 4 + 1] = 120;
    pixels[i * 4 + 2] = (i ~/ 32) * 8;
    pixels[i * 4 + 3] = 255;
  }
  pdf.addImageFromRGBA(
      RgbaImageData(data: pixels, width: 32, height: 32), 70, 120, 40, 40);

  // Interactive form field and a link.
  pdf.addField(AcroFormTextField()
    ..fieldName = 'name'
    ..value = 'Type here'
    ..x = 120
    ..y = 125
    ..width = 70
    ..height = 10);
  pdf.textWithLink('Project page', 20, 175,
      LinkOptions(url: 'https://github.com/insinfo/dart_jspdf'));

  // Second page and bookmarks.
  pdf
    ..addPage()
    ..text('Second page', 20, 20);
  pdf.outline.add(null, 'Cover', options: <String, dynamic>{'pageNumber': 1});
  pdf.outline
      .add(null, 'Second page', options: <String, dynamic>{'pageNumber': 2});

  final String data = pdf.output() as String;
  File('example.pdf').writeAsBytesSync(
      data.codeUnits.map((int c) => c & 0xff).toList(growable: false));
  stdout.writeln('Wrote example.pdf (${data.length} bytes).');
}
