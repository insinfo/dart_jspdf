/// Pure Dart software rasterizer (VM and dart2js).
///
/// - [RasterPath]: vector paths in device pixels (lines, quadratic and
///   cubic beziers), affine transforms, flattening.
/// - [rasterizeFill] / [rasterizeStroke] / [strokeToPath]: antialiased
///   coverage masks (nonzero/evenodd; caps, joins, miter limit, dashes).
/// - [gaussianBlurAlpha] / [gaussianBlurImage]: Gaussian blur as browsers
///   implement it (canvas `shadowBlur` → σ = blur / 2; SVG `stdDeviation`
///   = σ).
/// - [RasterImage] + [colorizeMask] and the filter primitives in
///   `raster_filters.dart` (offset, flood, color matrix, component
///   transfer, Porter-Duff composite, blend modes, merge, morphology).
/// - [TrueTypeOutlineReader]: glyph outlines from a TrueType `glyf` table.
library;

export 'blur.dart';
export 'glyph_outline.dart';
export 'raster_filters.dart';
export 'raster_image.dart';
export 'raster_path.dart';
export 'rasterizer.dart';
export 'stroker.dart';
