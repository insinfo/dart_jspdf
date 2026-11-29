/// VM/stub implementation of the html2canvas DOM layer.
///
/// No DOM is available outside the browser: [isDomAvailable] is `false`,
/// predicates return `false` and DOM entry points throw
/// [UnsupportedError]. The pure-Dart parts (CSS parsing, containers,
/// renderer) remain usable on the VM.
library;

import '../../modules/context2d.dart';
import '../core.dart';

/// Whether a DOM is available (never on the VM).
bool get isDomAvailable => false;

/// Whether [source] is a DOM element.
bool isDomElement(Object? source) => false;

/// Whether [source] is a `<canvas>` element.
bool isDomCanvas(Object? source) => false;

/// Whether [source] is an `<img>` element.
bool isDomImage(Object? source) => false;

/// Not available outside the browser.
Object createElementFromHtml(String html) =>
    throw UnsupportedError('DOM elements are only available in a browser.');

/// Off-screen container handle (never created on the VM).
class WorkerContainer {
  WorkerContainer._();

  /// Container element (never available on the VM).
  Object get container =>
      throw UnsupportedError('DOM containers require a browser.');

  /// Container height.
  double get height => 0;

  /// Whether the overlay is attached.
  bool get isAttached => false;

  /// Removes the overlay.
  void remove() {}
}

/// Not available outside the browser.
WorkerContainer createWorkerContainer(
  Object source, {
  double? width,
  double? windowWidth,
  String backgroundColor = 'transparent',
  bool javascriptEnabled = false,
}) =>
    throw UnsupportedError('html() DOM rendering requires a browser.');

/// Not available outside the browser.
Future<Context2D> html2canvas(Object element, Context2D context2d,
        [Html2CanvasOptions options = const Html2CanvasOptions()]) =>
    Future<Context2D>.error(
        UnsupportedError('html2canvas requires a browser (dart:html).'));
