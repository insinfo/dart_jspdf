# Changelog

## 2.0.3

- Fix (performance regression of 2.0.2): fitting a raster image to its
  `preserveAspectRatio` box decoded the whole image (all the pixels of a PNG
  with alpha) on every drawing of it. Its size is now read from the file
  header (new `readImageHeaderSize`: PNG, JPEG, GIF, BMP, WebP).
- New `Svg2pdfOptions.maxImageResolution` (pixels per inch, default `null`:
  off): raster images with more pixels than the drawn size needs at that
  resolution are downsampled (box filter, alpha-weighted), as JPEG when
  opaque (`Svg2pdfOptions.imageQuality`, default `0.92`) and as RGB + soft
  mask otherwise. One copy is made per image and size for the whole
  document, shared by every page and `svg2pdf` call. Images of `<use>`
  targets, markers, patterns and masks, drawn at sizes not known while
  drawing, are not downsampled.
- New `Svg2pdfOptions.useBrowserCodecs` (default `true`): on the Web, the
  asynchronous `svg2pdf`/`svg` downsamples with `createImageBitmap` (resize)
  and encodes JPEG with `OffscreenCanvas.convertToBlob`, and, for documents
  with `compress: true`, deflates image pixels with `CompressionStream`
  instead of the Dart deflate (8-bit RGB/RGBA PNGs are decoded in Dart,
  losslessly, and their pixels deflated by the browser). Images are reserved
  while drawing and encoded after it. Without these APIs (or on the VM, or
  in `svg2pdfSync`) the Dart codecs are used. The browser bindings use
  `dart:js_interop` only (`webDeflate`, `webDecodeImage`, `webEncodeJpeg`,
  also usable with the WebCodecs `ImageDecoder`).
- New `JsPdf.setPreparedImage` (store an already encoded image under an
  alias, or replace a reserved one keeping its index), `hasImageAlias` and
  `compressesStreams`.

## 2.0.2

- Fix: raster images in SVG (`<image>` with a PNG, JPEG, ... href) now honor
  their `preserveAspectRatio` attribute (default `xMidYMid meet`), as
  browsers do: `meet` fits the image in the `x/y/width/height` box, `slice`
  covers the box and clips to it, `none` stretches. Before, the image was
  always stretched over the box (svg2pdf.js behavior), which distorted any
  image whose aspect ratio differed from the box. The new
  `Svg2pdfOptions.preserveImageAspectRatio` (default `true`) can be set to
  `false` to keep the svg2pdf.js stretching. `Svg2pdfOptions.copyWith` also
  takes `renderFilters` and `preserveImageAspectRatio`.
- Repository: `.gitattributes` marks `*.pdf` as binary, so Windows checkouts
  with `core.autocrlf` no longer corrupt the reference PDFs of the tests.

## 2.0.1

- Fix: font subsets of different variants of one family (e.g. regular and
  bold) could get the same subset tag (`ABCDEF+Name`) when they used the same
  glyph ids. The tag is now computed from the embedded subset bytes, so
  different subsets always get different tags (PDF 32000-1 9.6.4).
- Performance (output unchanged byte for byte): PNG images are up to 8x
  faster (table-driven inflate, typed PNG processing), text 3x, TrueType
  text 4x, compression 3x, shapes 2x, JPEG 4x and SVG 1.6x faster with
  dart2js. With `-O4` every benchmarked task is now faster than jsPDF 4.2.1
  in the same browser.

## 2.0.0

Complete rewrite: `jspdf` is now a pure Dart port of
[jsPDF](https://github.com/parallax/jsPDF) instead of a JavaScript wrapper.
It runs on the Web (dart2js) and on the Dart VM and has no runtime
dependencies.

### Breaking changes (migrating from 1.0.0)
Version 1.0.0 was a `dart:js` wrapper around the jsPDF JavaScript bundle.
2.0.0 does not need any `<script>` tag and its API is idiomatic Dart:

| 1.0.0 (wrapper) | 2.0.0 |
|---|---|
| `JsPDF('l', 'pt', [w, h])` | `JsPdf(JsPdfOptions(orientation: 'l', unit: 'pt', format: [w, h]))` |
| `await jsPdfAddFont(url, 'Roboto', 'normal', ...)` | `pdf.addFileToVFS('roboto.ttf', base64)` + `pdf.addFont('roboto.ttf', 'Roboto')` |
| `doc.setFont('Roboto', 'normal')` | `pdf.setFont('Roboto', fontStyle: 'normal')` |
| `await doc.addSvgVector(element, {...})` | `await pdf.svg(element, Svg2pdfOptions(...))` |
| `doc.output('datauristring')` | unchanged |

### Core
- `JsPdf` with the jsPDF public API: text (alignment, `maxWidth`, angle,
  rendering modes, R2L), lines, rectangles, rounded rectangles, ellipses,
  path construction (`lines`, `moveTo`, `curveTo`, `clip`, `fill*`), pages
  (`addPage`, `insertPage`, `movePage`, `deletePage`, `setPage`), graphics
  states, form XObjects, shading and tiling patterns, advanced API mode.
- Output as binary string, `ArrayBuffer`, data URL, Blob / Blob URL and
  `save()` on the Web.
- Standard 14 fonts with metrics and kerning; TrueType embedding with
  subsetting (Identity-H) through the virtual file system (`addFileToVFS`,
  `addFont`).
- Flate compression with a built-in DEFLATE encoder (also on the Web).
- PDF Standard Security encryption (RC4) with permissions.

### Modules
- Images: PNG, JPEG, GIF, WebP (lossy, lossless, alpha), BMP and raw RGBA,
  with transparency as soft masks. Built-in JPEG encoder and a JPEG decoder
  (baseline, progressive, arithmetic, CMYK/YCCK; bit-exact with libjpeg)
  used where pixels are needed (SVG filters). `addImage` accepts jsPDF's
  signatures (`alias`, `compression`, `rotation`, options object, `0`/negative
  sizes for aspect ratio and DPI) and `getImageProperties` is available.
- `Context2D` (Canvas 2D API): paths, transforms, clipping, text with
  baseline/alignment, linear and radial gradients (transparent stops
  interpolated like the canvas, in premultiplied alpha), image patterns, blend
  modes, Porter-Duff `globalCompositeOperation` operators (`source-in`,
  `destination-out`, `xor`, `copy`, ...) emulated in vector form with
  transparency groups and soft masks (`lighter` approximated with screen),
  automatic paging.
- SVG rendered as vector graphics: port of svg2pdf.js 2.2.3
  (`svg2pdf`, `pdf.svg`, `pdf.svgSync`), also used by `addSvgAsImage`/`addSvg`;
  adds SVG masks (PDF soft masks), group opacity via transparency groups and
  SVG filters: the built-in `RasterSvgFilterRenderer` evaluates the filter
  graph (blur, offset, drop shadow, flood, merge, blend, composite, color
  matrix, component transfer, morphology, image, tile, turbulence,
  displacement map, convolve matrix, diffuse/specular lighting) on a raster
  and embeds the result as an image with soft mask; drop shadows keep the
  element itself as vector content. Options `renderFilters`,
  `filterResolution`, `maxFilterPixels`, `filterRenderer`. SVG text also
  supports per-character `x`/`y`/`dx`/`dy` lists, `rotate`, `<textPath>`
  (`startOffset`, `side`, `path`, text-anchor along the path),
  `letter-spacing`/`word-spacing`, `lengthAdjust="spacingAndGlyphs"`, and
  gradient/pattern fills and strokes; gradient stop opacities are exact
  (luminosity soft mask) on shapes and text.
- HTML rendering: html2canvas port on the Web, textual renderer on the VM.
- AcroForms: text, password, check box, radio button, combo box, list box
  and push button fields with appearance streams.
- Arabic shaping and the Unicode BiDi algorithm (enabled by default).
- Annotations and links, outlines (bookmarks), viewer preferences, total
  pages placeholder, tables (`cell`, `table`), auto print, embedded
  JavaScript, XMP metadata, document language, file loading.

### Compatibility with jsPDF
- The jsPDF test suite (52 spec files) and the html2canvas unit tests are
  ported to `test/upstream/`. Generated PDFs are compared line by line with
  jsPDF's reference PDFs, on the VM and in Chrome (dart2js); the
  browser-only cases (Blob, new-window outputs, canvas/`<img>` images,
  `html()` with the DOM) run in Chrome. Only the cases disabled upstream and
  the Node.js permission tests are skipped.
- New outputs `dataurlnewwindow`, `pdfjsnewwindow` and `pdfobjectnewwindow`
  (popup content built with DOM calls, SRI for the default pdfobject URL),
  `getBlob()`, `JsPdfOptions.lineWidth`.
- Embedded TrueType subsets are named with a deterministic subset tag
  (`ABCDEF+Name`, PDF 32000-1 9.6.4), which jsPDF omits.
- `JsPdf.apiEvents` (jsPDF `jsPDF.API.events`) and the `addFonts` event:
  register fonts or other plugin hooks once for every new document.
- The output now follows jsPDF's object order and formatting (images,
  AcroForm fields, annotations, encryption dictionary, Context2D drawing
  operators, display mode, number formatting), and the jsPDF API gaps found
  by the suite are filled (`setZoomMode`/`setLayoutMode`/`setPageMode`,
  `getDocumentProperty`, `getFilters`, `filters` option, `pageSize`, ...).
- Where jsPDF is wrong or lossy, the port intentionally differs (see
  "Differences from jsPDF" in the README).
