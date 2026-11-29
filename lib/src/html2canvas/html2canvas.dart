/// Dart port of html2canvas (https://github.com/niklasvh/html2canvas) that
/// paints into jsPDF's `Context2D` instead of an HTML canvas.
///
/// * Pure Dart (VM + Web): CSS tokenizer/parser and value types, parsed
///   computed style ([CssParsedDeclaration]), element containers, stacking
///   contexts, geometry and the [CanvasRenderer].
/// * Web only (selected by conditional export, stubbed on the VM): DOM
///   cloning, node parsing, text bounds via `Range.getClientRects`, font
///   metrics, image loading and the [html2canvas] entry point.
library;

export 'core.dart';
export 'css/counter.dart';
export 'css/declaration.dart';
export 'css/parser.dart';
export 'css/tokenizer.dart';
export 'css/types.dart';
export 'dom/containers.dart';
export 'platform/dom.dart'
    show
        html2canvas,
        isDomAvailable,
        isDomElement,
        isDomCanvas,
        isDomImage,
        createElementFromHtml,
        createWorkerContainer,
        WorkerContainer;
export 'render/background.dart';
export 'render/canvas_renderer.dart';
export 'render/font_metrics.dart';
export 'render/paths.dart';
export 'render/stacking_context.dart';
