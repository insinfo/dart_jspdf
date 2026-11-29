import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Keeps the README snippets compiling and running.
void main() {
  test('README snippets run', () async {
    final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));
    pdf
      ..setFont('helvetica', fontStyle: 'bold')
      ..setFontSize(20)
      ..text('Hello from Dart', 105, 20, align: 'center')
      ..setFont('helvetica', fontStyle: 'normal')
      ..setFontSize(11)
      ..text('Long paragraphs are wrapped with maxWidth.', 20, 35,
          maxWidth: 170)
      ..setFillColor(220, 230, 255)
      ..rect(20, 45, 80, 30, 'FD');

    final Uint8List bytes =
        File('test/assets/Roboto-Regular.ttf').readAsBytesSync();
    pdf
      ..addFileToVFS('Roboto-Regular.ttf', base64.encode(bytes))
      ..addFont('Roboto-Regular.ttf', 'Roboto')
      ..setFont('Roboto')
      ..text('Olá, ünïcödé', 20, 30);

    final Uint8List rgbaPixels = Uint8List(64 * 64 * 4);
    pdf.addImageFromRGBA(
        RgbaImageData(data: rgbaPixels, width: 64, height: 64), 90, 20, 30, 30);

    final Context2D ctx = pdf.context2d;
    final CanvasGradient g = ctx.createLinearGradient(20, 0, 180, 0);
    g
      ..addColorStop(0, '#ff5f6d')
      ..addColorStop(1, '#ffc371');
    ctx
      ..fillStyle = g
      ..shadowColor = 'rgba(0, 0, 0, 0.4)'
      ..shadowBlur = 8
      ..shadowOffsetY = 4
      ..fillRect(20, 20, 160, 40)
      ..font = 'bold 16px Helvetica'
      ..fillStyle = '#222'
      ..fillText('Canvas text', 24, 90);

    const String svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
  <defs>
    <filter id="shadow"><feDropShadow dx="2" dy="2" stdDeviation="2"/></filter>
  </defs>
  <rect x="10" y="10" width="100" height="60" rx="8" fill="#4a90d9" filter="url(#shadow)"/>
  <text x="60" y="47" text-anchor="middle" fill="white" font-size="14">SVG</text>
</svg>''';
    await pdf.svg(
        svg, const Svg2pdfOptions(x: 20, y: 20, width: 120, height: 80));
    pdf.svgSync(
        svg, const Svg2pdfOptions(x: 20, y: 120, width: 60, height: 40));
    pdf.addSvgAsImage(svg, 100, 120, 60, 40);

    pdf.autoTable(<String, dynamic>{
      'head': <List<String>>[
        <String>['#', 'Product', 'Price']
      ],
      'body': <List<Object>>[
        <Object>[1, 'Phone', 75000],
        <Object>[2, 'Laptop', 125000],
      ],
      'startY': 30,
      'theme': 'grid',
    });
    expect(pdf.lastAutoTable?.finalY, isNotNull);

    await pdf.html('<h1>Report</h1><p>Hello &amp; welcome.</p>',
        const HtmlToPdfOptions(margin: <double>[24, 24, 24, 24]));

    pdf.addField(AcroFormTextField()
      ..fieldName = 'name'
      ..value = 'Type here'
      ..x = 20
      ..y = 40
      ..width = 80
      ..height = 10);
    pdf
      ..textWithLink(
          'Open site', 20, 60, const LinkOptions(url: 'https://example.com'))
      ..setLanguage('en-US')
      ..setDocumentProperties(<String, String>{'title': 'Report'});
    pdf.outline.add(null, 'Cover', options: <String, dynamic>{'pageNumber': 1});

    final String out = pdf.output() as String;
    expect(out, startsWith('%PDF-'));

    final JsPdf secured = JsPdf(const JsPdfOptions(
      encryption: PdfEncryptionOptions(
        userPassword: 'user',
        ownerPassword: 'owner',
        userPermissions: <String>['print'],
      ),
    ));
    expect(secured.output() as String, contains('/Encrypt'));
  });
}
