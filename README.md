# jspdf

[![Dart CI](https://github.com/insinfo/dart_jspdf/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/insinfo/dart_jspdf/actions/workflows/ci.yml)

A pure Dart port of [jsPDF](https://github.com/parallax/jsPDF) and its
ecosystem ([svg2pdf.js](https://github.com/yWorks/svg2pdf.js),
[jsPDF-AutoTable](https://github.com/simonbengtsson/jsPDF-AutoTable),
[html2canvas](https://github.com/niklasvh/html2canvas)) for generating PDF
documents on the **Web** and the **Dart VM** (server, CLI, Flutter).

- No runtime dependencies and no `<script>` tags: compression, image codecs,
  font subsetting, SVG, encryption and BiDi are all implemented in Dart.
- Familiar jsPDF API (`text`, `rect`, `addImage`, `addPage`, `output`,
  `save`, ...) with typed Dart options.
- The same code compiles with `dart compile exe` and `dart compile js`.

## Features

| Area | What you get |
|---|---|
| Text | Standard 14 fonts with metrics and kerning, TrueType embedding with subsetting, alignment, `maxWidth` wrapping, rotation, rendering modes, Arabic shaping and Unicode BiDi |
| Graphics | Lines, rectangles, rounded rectangles, ellipses, paths, clipping, dashes, graphics states (opacity), form XObjects, shading and tiling patterns |
| Images | PNG, JPEG, GIF, WebP (lossy, lossless, alpha), BMP and raw RGBA, with transparency |
| Canvas 2D | `pdf.context2d`: paths, transforms, text, linear/radial gradients, patterns, blend modes, blurred shadows, automatic paging |
| SVG | Vector rendering (svg2pdf.js port) with gradients, patterns, clip paths, masks, markers, `<use>`/`<symbol>`, CSS, text, and SVG filters |
| Tables | `autoTable` (jsPDF-AutoTable port): themes, styles, col/row spans, repeated headers, hooks, HTML tables |
| HTML | `pdf.html(...)`: html2canvas port on the Web, textual renderer on the VM |
| Forms | AcroForm text, password, check box, radio, combo box, list box and push button fields |
| Document | Links, annotations, outlines (bookmarks), metadata, XMP, language, viewer preferences, page numbers, auto print, embedded JavaScript |
| Output | Binary string, `ArrayBuffer`, data URL, Blob / Blob URL and `save()` on the Web |
| Security | Flate compression and PDF Standard Security (RC4) encryption with permissions |

## Install

```yaml
dependencies:
  jspdf: ^2.0.1
```

```dart
import 'package:jspdf/jspdf.dart';
```

## Quick start

```dart
import 'dart:io';
import 'package:jspdf/jspdf.dart';

void main() {
  final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));

  pdf
    ..setFont('helvetica', fontStyle: 'bold')
    ..setFontSize(20)
    ..text('Hello from Dart', 105, 20, align: 'center')
    ..setFont('helvetica', fontStyle: 'normal')
    ..setFontSize(11)
    ..text('Long paragraphs are wrapped with maxWidth.', 20, 35, maxWidth: 170)
    ..setFillColor(220, 230, 255)
    ..rect(20, 45, 80, 30, 'FD');

  final String data = pdf.output() as String; // binary string
  File('hello.pdf').writeAsBytesSync(
      data.codeUnits.map((int c) => c & 0xff).toList());
}
```

On the Web, use `pdf.save('hello.pdf')` to download, or
`pdf.output('bloburl')` / `pdf.output('datauristring')` to show the PDF in an
`<iframe>`.

## Fonts

The 14 standard PDF fonts are always available. TrueType fonts are registered
through the virtual file system and embedded as subsets:

```dart
final Uint8List bytes = ...; // e.g. File('Roboto-Regular.ttf').readAsBytesSync()
pdf
  ..addFileToVFS('Roboto-Regular.ttf', base64.encode(bytes))
  ..addFont('Roboto-Regular.ttf', 'Roboto')
  ..setFont('Roboto')
  ..text('Olá, ünïcödé', 20, 30);
```

To register fonts once for every new document (jsPDF's
`jsPDF.API.events.push(['addFonts', ...])`):

```dart
JsPdf.apiEvents.add(JsPdfApiEvent('addFonts', (JsPdf doc, _) {
  doc
    ..addFileToVFS('Roboto-Regular.ttf', robotoBase64)
    ..addFont('Roboto-Regular.ttf', 'Roboto');
}));
```

Arabic shaping and the BiDi algorithm are enabled by default, as in jsPDF.

## Images

`addImage` accepts bytes (`Uint8List`), data URLs, base64 strings and, on the
Web, image/canvas elements. The format is detected automatically.

```dart
pdf.addImage(pngBytes, 'PNG', 20, 20, 60, 40);
pdf.addImage(webpOrGifBytes, 20, 70, 60, 0); // height from the aspect ratio
pdf.addImage(jpegBytes, 'JPEG', 90, 70, 40, 30, 'photo', 'NONE', 15); // rotated
final PdfImage info = pdf.getImageProperties(pngBytes); // width, height, ...
pdf.addImageFromRGBA(
    RgbaImageData(data: rgbaPixels, width: 64, height: 64), 90, 20, 30, 30);
```

## Canvas 2D

```dart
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
```

## SVG

```dart
const String svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
  <defs>
    <filter id="shadow"><feDropShadow dx="2" dy="2" stdDeviation="2"/></filter>
  </defs>
  <rect x="10" y="10" width="100" height="60" rx="8" fill="#4a90d9" filter="url(#shadow)"/>
  <text x="60" y="47" text-anchor="middle" fill="white" font-size="14">SVG</text>
</svg>''';

// svg2pdf.js API (SVG markup, a parsed document or, on the Web, a DOM element):
await pdf.svg(svg, const Svg2pdfOptions(x: 20, y: 20, width: 120, height: 80));

// Synchronous variant, and jsPDF's addSvgAsImage (fits the SVG into a box):
pdf.svgSync(svg, const Svg2pdfOptions(x: 20, y: 120, width: 60, height: 40));
pdf.addSvgAsImage(svg, 100, 120, 60, 40);
```

The output is vector content. Masks become PDF soft masks; filters are
rendered with a built-in rasterizer (drop shadows keep the shape itself as
vector content).

## Tables (autoTable)

```dart
pdf.autoTable(<String, dynamic>{
  'head': <List<String>>[<String>['#', 'Product', 'Price']],
  'body': <List<Object>>[
    <Object>[1, 'Phone', 75000],
    <Object>[2, 'Laptop', 125000],
  ],
  'startY': 30,
  'theme': 'grid',
});
final double? y = pdf.lastAutoTable?.finalY;
```

Typed options are also available through `AutoTableOptions` and
`AutoTableStyles`.

## HTML

```dart
await pdf.html('<h1>Report</h1><p>Hello &amp; welcome.</p>',
    const HtmlToPdfOptions(margin: <double>[24, 24, 24, 24]));
```

On the Web, DOM elements and HTML strings are painted with the html2canvas
port (backgrounds, borders, fonts, images, gradients, lists). On the VM a
textual renderer is used.

## Forms, links and document settings

```dart
pdf.addField(AcroFormTextField()
  ..fieldName = 'name'
  ..value = 'Type here'
  ..x = 20
  ..y = 40
  ..width = 80
  ..height = 10);

pdf
  ..textWithLink('Open site', 20, 60,
      const LinkOptions(url: 'https://example.com'))
  ..setLanguage('en-US')
  ..setDocumentProperties(<String, String>{'title': 'Report'});
pdf.outline.add(null, 'Cover', options: <String, dynamic>{'pageNumber': 1});
```

## Encryption

```dart
final JsPdf pdf = JsPdf(const JsPdfOptions(
  encryption: PdfEncryptionOptions(
    userPassword: 'user',
    ownerPassword: 'owner',
    userPermissions: <String>['print'],
  ),
));
```

## Migrating from 1.0.0

Version 1.0.0 of this package was a `dart:js` wrapper that required the jsPDF
JavaScript bundle. 2.0.0 is a rewrite in Dart: remove the `<script>` tags
and see the migration table in the [CHANGELOG](CHANGELOG.md).

## Differences from jsPDF

The output matches jsPDF's reference PDFs (its test suite is ported to
`test/upstream/`), except where jsPDF is wrong or lossy:

- BMP, GIF and WebP images are embedded losslessly with their transparency;
  jsPDF re-encodes them as JPEG and drops the alpha channel.
- 16-bit PNGs keep the correct byte order of their samples.
- AcroForm: text fields keep their `/DA`, `/AcroForm` has a default `/DA`
  and the `/DR` fonts, and `/Fields` lists only root fields, as the PDF
  specification requires.
- `comment()` writes a real PDF comment (`%text`), CR bytes in strings are
  escaped, Unicode document properties are written as UTF-16BE, and
  `/CapHeight` and internal link offsets are scaled correctly, and embedded
  font subsets carry the subset tag (`ABCDEF+Name`) the PDF specification
  requires.
- Context2D keeps fractional font sizes, converts `in`/`cm`/`mm`/`pc`, keeps
  exact geometry under skew and rotation, and adds gradients, patterns,
  blurred shadows, alpha and compositing operators that jsPDF ignores.
- SVG is rendered as vectors (svg2pdf.js), not rasterized with canvg.

## Platform notes

- `save()`, `output('blob')` and `output('bloburl')` need a browser; on the VM
  they throw `UnsupportedError`. Use `output()` or `output('arraybuffer')`
  there.
- `pdf.html()` with DOM rendering and loading files by URL are Web features;
  the VM uses a textual HTML renderer and `allowFsRead` for local files.

## License

MIT. This package contains Dart ports of several MIT/BSD licensed projects;
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
