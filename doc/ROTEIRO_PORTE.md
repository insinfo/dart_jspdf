# Roteiro de Porte: jsPDF → Dart (dart:html)

> **Projeto:** `jspdf` (Dart package)  
> **Origem:** `referencias/jsPDF-master/src/` (JavaScript)  
> **Destino:** `lib/src/` (Dart)  
> **Data:** 2026-04-21

---

não dependa de nada de C:\MyDartProjects\jsPDF\referencias o que precisar compie para o repositorio pois no futuro esta pasta sera removida 

## Regra Bloqueante de Portabilidade

- **Zero dependências externas em runtime**: tudo que o jsPDF precisar deve ser implementado do zero dentro deste repositório, sem depender de packages externos nem da pasta `referencias/`.
- **Compatibilidade dupla obrigatória**: todo código de runtime deve compilar tanto para Web quanto para Dart VM. APIs específicas de navegador devem usar imports/exports condicionais com fallback VM.
- **Dependências de desenvolvimento**: packages em `dev_dependencies` são permitidos apenas para testes, build e validação; não podem ser necessários para usar a biblioteca em runtime.

## Visão Geral da Arquitetura

O jsPDF original é uma classe monolítica (~6180 linhas em `jspdf.js`) com plugins em `modules/` e utilitários em `libs/`.  
O porte Dart será modular, clean e idiomático:

```
lib/
├── jspdf.dart                  ← barrel export
└── src/
    ├── jspdf.dart              ← classe principal JsPdf
    ├── pubsub.dart             ← sistema de eventos interno
    ├── gstate.dart             ← graphics state
    ├── pattern.dart            ← Pattern, ShadingPattern, TilingPattern
    ├── matrix.dart             ← Matrix 2D homogênea
    ├── geometry.dart           ← Point, Rectangle
    ├── page_formats.dart       ← formatos de página (a4, letter, etc.)
    ├── pdf_document.dart       ← builder de documento PDF (objetos, xref, etc.)
    ├── color.dart              ← encode/decode de cores PDF
    ├── fonts.dart              ← gerenciamento de fontes padrão
    ├── pdf_security.dart       ← criptografia PDF (RC4)
    ├── utils.dart              ← utilitários (hpf, padd2, pdfEscape, etc.)
    ├── rgb_color.dart          ← parser de cores CSS/hex
    └── modules/
        ├── split_text_to_size.dart
        ├── annotations.dart
        ├── autoprint.dart
        ├── cell.dart
        ├── total_pages.dart
        ├── utf8.dart
        ├── standard_fonts_metrics.dart
        └── ... (demais módulos)
```

---

## Fases do Porte

### Fase 1 — Core Foundation ✅ CONCLUÍDA
| # | Arquivo Dart | Origem JS | Linhas JS | Status |
|---|---|---|---|---|
| 1.1 | `utils.dart` | jspdf.js (funções utilitárias) | ~50 | ✅ |
| 1.2 | `geometry.dart` | jspdf.js (Point, Rectangle) | ~30 | ✅ |
| 1.3 | `matrix.dart` | jspdf.js (Matrix class) | ~250 | ✅ |
| 1.4 | `pubsub.dart` | jspdf.js (PubSub class) | ~80 | ✅ |
| 1.5 | `gstate.dart` | jspdf.js (GState class) | ~50 | ✅ |
| 1.6 | `pattern.dart` | jspdf.js (Pattern, Shading, Tiling) | ~40 | ✅ |
| 1.7 | `page_formats.dart` | jspdf.js (pageFormats map) | ~50 | ✅ |
| 1.8 | `color.dart` | jspdf.js (encode/decode color) | ~120 | ✅ |
| 1.9 | `rgb_color.dart` | libs/rgbcolor.js | ~150 | ✅ |
| 1.10 | `fonts.dart` | jspdf.js (standard fonts) | ~30 | ✅ |

### Fase 2 — PDF Document Builder ✅ CONCLUÍDA
| # | Arquivo Dart | Origem JS | Status |
|---|---|---|---|
| 2.1 | `pdf_document.dart` | jspdf.js (object mgmt, putStream, putPages, buildDocument, xref, trailer) | ✅ |
| 2.2 | `pdf_security.dart` | libs/pdfsecurity.js + libs/rc4.js | ✅ (RC4, MD5, Standard Security R2, encryptor por objeto, integração `/Encrypt`) |

### Fase 3 — Classe Principal JsPdf ✅ CONCLUÍDA
| # | Arquivo Dart | Descrição | Status |
|---|---|---|---|
| 3.1 | `jspdf.dart` | Classe principal unificando core + API pública (text, line, rect, circle, setFont, setFontSize, addPage, output, save) | ✅ |

### Fase 4 — Módulos/Plugins ✅ CONCLUÍDA
| # | Módulo | Origem JS | Status |
|---|---|---|---|
| 4.1 | `split_text_to_size.dart` | modules/split_text_to_size.js | ✅ |
| 4.2 | `standard_fonts_metrics.dart` | modules/standard_fonts_metrics.js | ✅ (14 fontes, compress/uncompress, widths/kerning) |
| 4.3 | `annotations.dart` | modules/annotations.js | ✅ |
| 4.4 | `cell.dart` | modules/cell.js | ✅ (tabelas, alinhamento, padding, altura de linha) |
| 4.5 | `utf8.dart` | modules/utf8.js | ✅ (Identity-H, WinAnsi, pdfEscape16, ToUnicode CMap) |
| 4.6 | `total_pages.dart` | modules/total_pages.js | ✅ |
| 4.7 | `autoprint.dart` | modules/autoprint.js + javascript.js | ✅ (autoprint + addJS) |
| 4.8 | `outline.dart` | modules/outline.js | ✅ (bookmarks/outlines hierárquicos) |
| 4.9 | `viewerpreferences.dart` | modules/viewerpreferences.js | ✅ (17 preferências de visualização) |
| 4.10 | `vFS/addFont TTF` | modules/vfs.js + modules/ttfsupport.js | ✅ (vFS em memória, addFont, TTF base64/binary string, Identity-H) |
| 4.11 | `setlanguage.dart` | modules/setlanguage.js | ✅ (`/Lang` no catálogo, códigos ISO/locale portados) |

### Fase 5 — Suporte a Imagens e Avançado ✅ PARCIALMENTE CONCLUÍDA
| # | Módulo | Origem JS | Status |
|---|---|---|---|
| 5.1 | `addimage.dart` | modules/addimage.js | ✅ (detecção de tipo, JPEG info, base64, conversores, `addImage` PNG/JPEG/BMP e `/XObject`) |
| 5.2 | `jpeg_support.dart` | modules/jpeg_support.js | ✅ (SOF parsing, processJpeg, color space detection) |
| 5.3 | `png_support.dart` | modules/png_support.js + libs/fast-png | ✅ (decode PNG local, PLTE/tRNS, filtros, SMask, Flate/ZLib web) |
| 5.4 | `context2d.dart` | modules/context2d.js | ✅ PARCIAL (Canvas paths, fill/stroke/clip, texto básico, operadores PDF raw, `drawImage` PNG/JPEG; `applyAttribute` adicionado; falta fidelidade de métricas para o editor e crop de imagem) |
| 5.5 | `html.dart` | modules/html.js | ✅ (parser textual HTML em Dart puro, entidades, blocos/listas/títulos, wrapping e paginação) |
| 5.6 | `xmp_metadata.dart` | modules/xmp_metadata.js | ✅ (XMP XML packet em /Metadata, buildXmpContent, escapeXml, addMetadata) |
| 5.7 | `filters.dart` | modules/filters.js | ✅ (ASCII85Encode/Decode, ASCIIHexEncode/Decode, FlateEncode/Decode, processDataByFilters pipeline) |
| 5.8 | `rgba_support.dart` | modules/rgba_support.js | ✅ (processRGBA: RGBA→DeviceRGB + SMask, addImageFromRGBA) |
| 5.9 | `bmp_support.dart` + `libs/bmp_decoder.dart` | modules/bmp_support.js + libs/BMPDecoder.js | ✅ (processBMP, BmpDecoder 1/4/8/15/16/24/32-bit, paleta, top/bottom-up) |
| 5.10 | `canvas.dart` | modules/canvas.js | ✅ (PdfCanvas wrapper, getContext("2d"), width/height, style, childNodes, toDataURL stub) |

### Fase 6 — Exportação Web (dart:html) ✅ CONCLUÍDA
| # | Funcionalidade | Status |
|---|---|---|
| 6.1 | `save()` via Blob + AnchorElement download | ✅ (em jspdf.dart) |
| 6.2 | `output('bloburl')` via Url.createObjectUrlFromBlob | ✅ (em jspdf.dart) |
| 6.3 | `output('dataurlstring')` via base64 | ✅ (em jspdf.dart) |

---

## Convenções de Porte

1. **Dart idiomático**: classes com named parameters, null safety, getters/setters
2. **Sem `var`**: usar `final`, `late`, tipos explícitos
3. **PubSub → callbacks tipados**: manter padrão leve
4. **Web/VM por exports condicionais**: APIs de navegador ficam em `platform/`, com fallback compilável na VM
5. **dart:typed_data**: para ByteBuffer/Uint8List (substituir ArrayBuffer)
6. **dart:convert**: para base64, utf8
7. **dart:math**: para operações matemáticas

---

## Mapeamento de Tipos JS → Dart

| JavaScript | Dart |
|---|---|
| `Array` | `List` |
| `Object` (map) | `Map<String, dynamic>` |
| `ArrayBuffer` | `ByteBuffer` |
| `Uint8Array` | `Uint8List` |
| `Blob` | `Blob` (dart:html) |
| `undefined` | `null` |
| `function` | `Function` / typedef |
| `prototype` | class methods |
| `this` | implicit |
| `arguments` | named/positional params |
| `Math.random()` | `Random().nextDouble()` |
| `parseInt()` | `int.parse()` |
| `parseFloat()` | `double.parse()` |
| `isNaN()` | `.isNaN` |
| `toString(35)` | custom radix converter |
| `String.prototype.charCodeAt()` | `.codeUnitAt()` |

---

## Fases 1–6 avançadas ✅

**Total de arquivos portados:** 40 arquivos Dart
**Testes unitários:** 282 testes ✅ All passed
**`dart analyze`: 0 issues** ✅

### Libs portadas
| Arquivo | Origem JS | Status |
|---|---|---|
| `lib/src/pdfname.dart` | libs/pdfname.js | ✅ (PDF Name Object encoding) |
| `lib/src/pdf_security.dart` | libs/pdfsecurity.js + libs/rc4.js | ✅ (MD5 local, RC4, permissões, dicionário `/Encrypt`, streams/info criptografados) |
| `lib/src/libs/ttffont.dart` | libs/ttffont.js (~1950 linhas) | ✅ (parser TTF robusto: validação de bounds, Directory/head/cmap/name/hhea/maxp/hmtx/post/OS2/loca/glyf, `cmap` format 0/4/6/12, nomes UTF-16BE, métricas escaladas, compound glyph remap, subset, PDFObject) |
| `lib/src/libs/fast_png.dart` | libs/fast-png | ✅ (decode PNG, IHDR/PLTE/tRNS/IDAT/IEND, filtros None/Sub/Up/Average/Paeth, CRC) |
| `lib/src/libs/zlib.dart` + export condicional | libs/fflate.js / ZLibCodec | ✅ (inflate/deflate stored web-safe, wrapper dart:io opcional) |
| `lib/src/platform/browser_platform.dart` + exports condicionais | infraestrutura Web/VM | ✅ (Blob/download no browser, stubs VM compiláveis) |
| `lib/src/modules/setlanguage.dart` | modules/setlanguage.js | ✅ (`setLanguage`, validação de códigos e `/Lang`) |

### Suíte de Testes
| Arquivo de Teste | Cobertura | Testes |
|---|---|---|
| `test/utils_test.dart` | utils.dart | 22 |
| `test/matrix_test.dart` | matrix.dart, geometry.dart | 17 |
| `test/pubsub_test.dart` | pubsub.dart | 10 |
| `test/color_test.dart` | color.dart, rgb_color.dart | 22 |
| `test/core_test.dart` | page_formats, fonts, gstate, pattern, pdf_document | 27 |
| `test/addimage_test.dart` | modules/addimage.dart | 22 |
| `test/font_metrics_test.dart` | modules/standard_fonts_metrics.dart | 22 |
| `test/modules_test.dart` | modules/outline, viewerpreferences, cell, setlanguage | 30 |
| `test/jpeg_support_test.dart` | modules/jpeg_support.dart | 5 |
| `test/utf8_test.dart` | pdfname, TtfData, PDFObject, utf8, ToUnicodeCmap | 27 |
| `test/png_support_test.dart` | fast_png.dart, png_support.dart | 6 |
| `test/zlib_test.dart` | zlib.dart web-safe | 2 |
| `test/context2d_test.dart` | modules/context2d.dart, APIs de compatibilidade do editor | 14 |
| `test/html_test.dart` | modules/html.dart | 5 |
| `test/pdf_security_test.dart` | pdf_security.dart | 7 |
| `test/ttffont_integration_test.dart` | TTFFont + vFS/addFont embedding | 9 |
| `test/new_modules_test.dart` | xmp_metadata, filters, rgba_support, bmp_support, bmp_decoder, canvas, context2d.applyAttribute | 37 |
| **Total** | | **282** |

### Fase 7 — Porte completo dos módulos restantes ✅ CONCLUÍDA (2026-11-28)

Todos os módulos de `referencias/jsPDF-master/src` e o núcleo de `referencias/html2canvas-master/src` foram portados. Nada em runtime depende de `referencias/`.

| Original JS | Dart | Observações |
|---|---|---|
| `jspdf.js` (API pública) | `jspdf.dart`, `pdf_document.dart`, `pattern.dart` | Paths (`lines`, `curveTo`, `clip*`, `fill*`), páginas (`insertPage`, `movePage`, `deletePage`, `getPageInfo`), Form XObjects, shading/tiling patterns, `advancedAPI`, opções completas de `text()` (align, maxWidth, angle, renderingMode, R2L, `preProcessText`/`postProcessText`), métricas reais (`getStringUnitWidth`, `getTextDimensions`). Eventos de build (`buildDocument`, `putPage`, `putResources`, `postPutResources`, `putCatalog`), `registerResource`, `pluginData`, `markFontUsed`. |
| `modules/annotations.js`, `outline.js`, `viewerpreferences.js`, `total_pages.js`, `cell.js`, `autoprint.js`, `javascript.js` | módulos homônimos | Agora realmente emitidos no PDF (antes dependiam de eventos nunca publicados). Links para página usam o objeto real da página. |
| `modules/acroform.js` | `modules/acroform.dart` | Todos os campos, aparências, `/AcroForm` + `/DR`, flags; estado por documento; criptografado quando há senha. |
| `modules/arabic.js` + `libs/bidiEngine.js` | `modules/arabic.dart`, `libs/bidi_engine.dart` | Instalados por padrão em todo `JsPdf` (como no jsPDF). BiDi idêntico ao JS em 1872 casos de referência. |
| `modules/gif_support.js` + `libs/omggif.js` | `modules/gif_support.dart`, `libs/omggif.dart` | Reader + writer; GIF entra via `addImage` (RGB + `/SMask`, sem perda). |
| `modules/webp_support.js` + `libs/WebPDecoder.js` | `modules/webp_support.dart`, `libs/webp_decoder.dart`, `libs/webp/*` | VP8, VP8L, ALPH, animação (1º quadro); bit-exato com `dwebp` na VM e no Chrome. |
| `libs/JPEGEncoder.js` | `libs/jpeg_encoder.dart` | Baseline JPEG, qualidade 1–100. |
| `modules/svg.js` (canvg) | `modules/svg.dart`, `libs/svg/*` | Renderização **vetorial** própria (XML, CSS, paths/arcos, transforms, gradientes como shading patterns, clipPath, texto). |
| `modules/context2d.js` | `modules/context2d.dart` (+ `context2d_gradients.dart`, `context2d_path.dart`) | Gradientes lineares/radiais reais, `createPattern`, auto paging, baseline/align com métricas reais, composite (blend modes), `isPointInPath`, `fontFaces` via CSS font matching. |
| `modules/fileloading.js` | `modules/fileloading.dart`, `platform/file_loading_*.dart` | VM: leitura de arquivo restrita a `allowFsRead`; Web: XHR síncrono/assíncrono. |
| `libs/fontFace.js` | `libs/font_face.dart` | Algoritmo CSS de font matching completo. |
| `modules/html.js` + html2canvas | `modules/html.dart`, `html2canvas/**` | Web: html2canvas portado pintando direto no `Context2D`; VM: renderizador textual como fallback. |
| `libs/fflate.js` (deflate) | `libs/deflate.dart`, `libs/zlib.dart` | Deflate próprio (LZ77 + Huffman dinâmico); antes a Web só gerava blocos "stored" (sem compressão). Taxa equivalente ao zlib nativo. |

Correções feitas durante a fase:
- Subset TTF: letras acentuadas (glifos compostos) saíam em branco — componentes eram renumerados apesar do `CIDToGIDMap /Identity`.
- Criptografia: streams de fontes, imagens, patterns e form XObjects agora são criptografados (antes saíam em claro).
- `setPage`, `addPage` após `setPage` e saída data-URL (corrompia binário) corrigidos.

### Fase 8 — Ecossistema jsPDF e publicação ✅ CONCLUÍDA (2026-11-28)

| Origem | Dart | Observações |
|---|---|---|
| svg2pdf.js 2.2.3 (yWorks) | `lib/src/svg2pdf/` (`svg2pdf`, `pdf.svg`, `pdf.svgSync`) | Motor SVG único (também usado por `addSvgAsImage`/`addSvg`). Nos 69 specs do svg2pdf.js, render igual ao `reference.pdf` (100% na maioria; ≥97,6% nos de texto). |
| (além do svg2pdf) máscaras SVG | `lib/src/svg2pdf/transparency.dart` | `<mask>` como soft mask PDF (luminance/alpha), opacidade de grupo via transparency groups. |
| (além do svg2pdf) filtros SVG | `lib/src/svg2pdf/filter_renderer.dart`, `filter_raster.dart` | Todos os primitivos (blur, drop shadow, matrix, turbulence, lighting, morphology, ...); 99,3% dos pixels iguais ao Chrome. Drop shadow mantém o elemento vetorial por cima. |
| rasterizador | `lib/src/libs/raster/` | Fill/stroke antialiased, blur gaussiano (W3C), composição, blend, color matrix. |
| Context2D `shadowBlur` | `lib/src/modules/context2d.dart` | Sombras com desfoque real (imagem + SMask), inclusive texto TTF. |
| jsPDF-AutoTable 5.0.9 | `lib/src/modules/autotable*` | `doc.autoTable({...})` com Map (migração do 1.0.0) ou `AutoTableOptions`. |
| Publicação | `pubspec.yaml`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, `CHANGELOG.md`, `README.md`, `example/` | `jspdf` 2.0.0 (substitui o wrapper 1.0.0); `.pubignore` exclui `referencias/`. |

#### Fase 9 — Lacunas fechadas (2026-11-28)
- Texto SVG: gradiente/pattern em fill e stroke, listas `x`/`y`/`dx`/`dy`/`rotate` por caractere, `<textPath>`, `letter-/word-spacing`; opacidade variável de stops exata (soft mask).
- Decoder JPEG próprio (`lib/src/libs/jpeg_decoder.dart`): baseline, progressivo, aritmético, CMYK/YCCK; bit a bit igual ao `djpeg`. Usado nos filtros SVG (JPEG/BMP não viram mais caixa cinza).
- `addImage` com as assinaturas do jsPDF (`compression`, `rotation`, objeto de opções, tamanho `0`/negativo = proporção/DPI) e `getImageProperties`.
- Context2D: operadores Porter-Duff (`source-in`, `destination-out`, `xor`, `copy`, ...) emulados em vetor com Form XObjects + soft masks; stops transparentes interpolados como no canvas (pré-multiplicado).

#### Fase 10 — Testes do upstream (2026-11-28)
- Suíte do jsPDF (52 specs) e unitários do html2canvas (12) portados para `test/upstream/`, com os 223 arquivos de referência copiados para `test/upstream/reference/` (fora do pacote via `.pubignore`). Resultado: 631 casos passando e 36 pulados (APIs só de navegador ou `xit` no upstream).
- `comparePdf` (porte de `compare.js`) compara linha a linha. Onde o jsPDF está errado ou piora o resultado, o port mantém o comportamento melhor e o teste compara de outro jeito, com comentário: `lossless_image_compare.dart` (BMP/GIF/WebP sem perda e com alfa), `object_compare.dart` (AcroForm com `/DA`/`/DR` e `/Fields` só com campos raiz), `inflate_compare.dart` (streams Flate do nosso DEFLATE, PNG 16 bits).
- Regra: nunca piorar o port só para bater bytes com o upstream.
- A suíte do upstream roda também no Chrome (`dart test -p chrome ... test/upstream`, no CI): `test/upstream/resource_loader*.dart` lê as referências com `dart:io` na VM e com XHR síncrono no navegador (como o `compare.js`). Os casos só de navegador estão em `test/browser/upstream/` (Blob/bloburl, `*newwindow` com XSS e SRI, `addImage` com canvas e `<img>`, `html()` com DOM, `index.ts` do html2canvas); os 2 do Canvg são verificados com o svg2pdf. Continuam pulados apenas os `xit` do upstream e os 3 testes de `process.permission` (só Node).

#### Lacunas conhecidas (não bloqueantes)
- Porter-Duff: `source-atop`/`destination-atop`/`xor` aproximados quando origem e destino são semitransparentes no mesmo pixel; `lighter` usa Screen. Muitas composições encadeadas sem merge criam aninhamento profundo de forms.
- SVG: `textPath` `method="stretch"`/`spacing` ignorados; texto RTL com `rotate`/`textPath` perde shaping.
- JPEG: lossless/hierárquico não suportados.
- html2canvas: clona em container fora da tela (não iframe); quebra de linha simplificada.
- GIF/WebP animados: apenas o primeiro quadro.

### Última validação

- 2026-11-28: `dart analyze` ✅ 0 issues, `dart format` ✅, `dart test` ✅ 1618 testes (VM, 34 pulados), `dart test -p chrome` ✅ 1558 testes (dart2js; inclui a suíte do upstream e `test/browser/upstream`), `dart compile exe`/`js` ✅, `dart pub publish --dry-run` ✅.

---

## Compatibilidade alvo: `canvas-editor-port` / `canvas-editor-feature-pdf`

Referência analisada: `C:\MyDartProjects\canvas-editor-port\referencias\canvas-editor-feature-pdf` (`jspdf@^2.5.1`).  
Objetivo: deixar este pacote Dart robusto o bastante para substituir o `jsPDF` usado na exportação PDF do editor de texto TypeScript, mantendo a regra de zero dependências externas e compilação Web/VM.

### APIs usadas pela referência do editor

| Origem | API usada | Status no porte Dart | Ação necessária |
|---|---|---|---|
| `new jsPDF({...})` | `orientation: 'p'`, `unit: 'px'`, `format: [width, height]`, `hotfixes: ['px_scaling']`, `compress: true` | 🟡 Parcial | `format: [width, height]` e `compress: true` já funcionam; `px_scaling` ainda precisa teste visual dedicado contra jsPDF. |
| `doc.context2d` | getter/propriedade `context2d` | ✅ Presente | Instância persistente exposta em `JsPdf.context2d` e alias `context2D`. |
| `ctx.save/restore` | pilha de estado | ✅ Presente | Cobrir por testes com estilos, transformações e dash. |
| `ctx.font/fillStyle/strokeStyle/lineWidth/globalAlpha` | estado Canvas | ✅ Presente | Parser CSS cobre tamanho, família com aspas/espaços, `italic/oblique`, `bold/bolder` e pesos numéricos; `globalAlpha` usa ExtGState. |
| `ctx.beginPath/moveTo/lineTo/rect/closePath/stroke/fill/fillRect/clearRect` | desenho vetorial | 🟡 Parcial | Base existe; precisa teste visual/estrutural para separador, tabela, checkbox, highlight, page break. `clearRect` hoje é ignorado por padrão. |
| `ctx.translate/rotate` | transformações | ✅ Presente | Usado por tabela e watermark; manter testes de transformação. |
| `ctx.setLineDash` | linhas tracejadas | ✅ Presente | Já existe no `Context2D`; validar com separador e page break. |
| `ctx.fillText` | texto | 🟡 Parcial | Funciona com seleção de família/peso/estilo; ainda falta fidelidade fina de baseline e alinhamentos avançados do Canvas. |
| `ctx.measureText` / canvas fake | `width`, `actualBoundingBoxAscent`, `actualBoundingBoxDescent` | ✅ Presente | Usa `TTFFont` quando disponível e métricas das fontes padrão como fallback; retorna ascent/descent/font bounding boxes. |
| `ctx.drawImage(value, x, y, w, h)` | imagens do documento | ✅ Presente | Integrado a `JsPdf.addImage` com `/XObject`, cache/alias, PNG/JPEG bytes/data URL, crop de 9 argumentos por clipping e entrada Web para `ImageElement`, `CanvasElement` e `ImageData` via export condicional. |
| `doc.addFont('/canvas-editor-pdf/font/msyh.ttf', 'Yahei', 'normal')` | fonte TTF por caminho | 🟡 Parcial | vFS/addFont funciona, mas depende de preload. Definir API web/VM para registrar bytes/base64 do asset antes do `addFont`, sem carregar de `referencias/`. |
| `doc.setFont('Yahei')` | seleção de fonte | ✅ Presente | Garantir seleção por peso quando `ctx.font` contém `bold`. |
| `doc.addPage([width, height], 'p')` | formato custom por página | ✅ Presente | `JsPdf.addPage` aceita `String` ou `List<num>` e converte dimensões da unidade pública para pontos internos. |
| `doc.setDocumentProperties(...)` | metadata | ✅ Presente | Aceita `Map<String, String>`; validar campos `title/subject/author/keywords/creator`. |
| `doc.output('bloburi')` | URL para abrir PDF no browser | ✅ Presente | Já usa export condicional Web/VM. |
| `doc.textWithLink(...)` | hyperlink | ✅ Presente | Implementado como `text()` + `link()`, com anotação gravada no PDF. |
| `doc.setGState(new GState({ opacity }))` | opacidade para highlight/watermark | ✅ Presente | `addGState`, `setGState`, `/ExtGState` no resource dictionary e operador `/GSn gs` implementados. |
| annotations/link | `/Annots` por página | ✅ Presente | `link()` grava anotações no `PageContext` e `PdfDocumentBuilder.putPage` emite `/Annots`. |

### Prioridade de implementação para atender o editor

1. **Bloqueadores diretos de execução**
    - ✅ `JsPdf.context2d` persistente.
    - ✅ `Context2D.drawImage` integrado a `addImage`/XObject para PNG/JPEG sem crop.
    - ✅ `JsPdf.addPage([width, height], 'p')`.
    - ✅ `JsPdf.textWithLink` e escrita real de `/Annots`.
    - ✅ `JsPdf.setGState`/`GState` real para `highlight` e `watermark`.

2. **Fidelidade visual do editor**
    - ✅ `Context2D.measureText` com `width`, `actualBoundingBoxAscent` e `actualBoundingBoxDescent` usando métricas reais de TTF e fontes padrão.
    - ✅ Parser de `ctx.font` para `italic`, `bold`, tamanho e família; seleção correta de `Yahei normal/bold` quando as variantes foram registradas.
    - Testes de renderização dos casos do editor: texto, tabela, separador tracejado, checkbox, hyperlink, superscript/subscript, header, page number, watermark e highlight.
    - Definir comportamento de `clearRect` para páginas do editor; se continuar como no jsPDF, documentar/parametrizar `ignoreClearRect`.

3. **Imagens e assets**
    - ✅ `JsPdf.addImage` público com PNG/JPEG, data URL, `Uint8List`, cache por alias e escrita de `/XObject` no resource dictionary.
    - ✅ Implementar crop de imagem (`drawImage` com 9 argumentos) e entradas de browser (`HTMLImageElement`, `CanvasElement`, `ImageData`) por camada condicional Web/VM.
    - Manter suporte PNG/JPEG já portado e adicionar fallback/erro claro para formatos ainda ausentes.
    - Planejar assets do editor: fontes `msyh.ttf` e `msyh-bold.ttf` devem ser copiadas/registradas no projeto Dart consumidor via bytes/base64, nunca carregadas de `referencias/`.

4. **Robustez de PDF gerado**
    - ✅ Compressão Flate para streams gerais quando `JsPdfOptions.compress == true`, usando a implementação local de zlib compatível com Web/VM.
    - Integrar `/ExtGState`, `/XObject` e `/Annots` no `PdfDocumentBuilder` sem globais estáticos que vazem entre documentos.
    - Adicionar testes de compilação Web/VM para o cenário mínimo do editor.

5. **Módulos que permanecem secundários para este editor**
    - `xmp_metadata`, `svg`, `acroform`, `bmp/gif/webp_support`, `rgba_support` continuam pendentes, mas não aparecem como dependência direta da referência PDF analisada. SVG e formatos extras podem subir de prioridade se imagens/LaTeX do editor exigirem esses formatos.

### Critério de pronto para o porte do editor

- Um exemplo Dart mínimo deve criar `JsPdf(JsPdfOptions(unit: 'px', format: [width, height], compress: true))`, registrar as fontes Yahei via vFS, usar `pdf.context2d` para texto/tabela/checkbox/separador/imagem/watermark, adicionar nova página customizada, criar hyperlink e retornar `output('bloburi')` no Web.
- O mesmo exemplo deve compilar na Dart VM, retornando fallback seguro para APIs de Blob/URL quando executado fora do browser.
- Validação obrigatória antes de considerar a etapa concluída: `dart analyze`, `dart test`, `dart compile exe tool/vm_compile.dart -o .dart_tool/vm_compile.exe` e `dart compile js tool/vm_compile.dart -o .dart_tool/web_compile.js`.
