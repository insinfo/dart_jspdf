/// Plugin fileloading — `loadFile`, `loadImageFile` e `allowFsRead`.
///
/// Portado de `modules/fileloading.js` do jsPDF.
///
/// * Web: usa `XMLHttpRequest` síncrono/assíncrono (charset
///   `x-user-defined`), devolvendo uma string binária (1 char = 1 byte).
/// * Dart VM: lê do sistema de arquivos **somente** se o caminho for
///   permitido por [JsPdfFileLoading.allowFsRead] (equivalente ao
///   `jsPDF.allowFsRead` do Node). Sem a lista, a leitura lança
///   `FileSystemException`.
///
/// ```dart
/// final doc = JsPdf();
/// doc.allowFsRead = <String>['./fonts/*', './images/logo.png'];
/// final String? ttf = doc.loadFile('./fonts/MyFont.ttf');
/// final String? png = await doc.loadFileAsync('./images/logo.png');
/// ```
library;

import '../jspdf.dart';
import '../platform/file_loading.dart';

/// Key used in [JsPdf.pluginData] to store the `allowFsRead` list.
const String allowFsReadPluginKey = 'allowFsRead';

/// Whether the current runtime supports synchronous loading.
bool get fileLoadingSupportsSync => supportsSyncFileLoading;

/// Name of the active implementation: `io`, `html` or `stub`.
String get fileLoadingImplementation => fileLoadingPlatform;

/// Loads [url] with jsPDF `loadFile` semantics, without a document.
///
/// When [sync] is `true` (default) the content is returned directly and
/// [callback] is not invoked. When [sync] is `false` the function returns
/// `null` immediately and [callback] receives the content (or `null`) later.
String? pdfLoadFile(
  String url, {
  bool sync = true,
  void Function(String? data)? callback,
  List<String>? allowFsRead,
}) {
  if (sync) {
    return platformLoadFileSync(url, allowFsRead: allowFsRead);
  }
  platformLoadFileAsync(url, allowFsRead: allowFsRead).then(
    (String? data) => callback?.call(data),
    onError: (Object _) => callback?.call(null),
  );
  return null;
}

/// Future-based variant of [pdfLoadFile].
Future<String?> pdfLoadFileAsync(String url, {List<String>? allowFsRead}) =>
    platformLoadFileAsync(url, allowFsRead: allowFsRead);

/// Reads the `allowFsRead` list stored on any document-like object exposing
/// `pluginData` (a [JsPdf] or a test double). Returns `null` otherwise.
List<String>? allowFsReadOf(dynamic doc) {
  try {
    final Object? value =
        (doc.pluginData as Map<String, Object?>)[allowFsReadPluginKey];
    if (value is List) return value.map((Object? e) => '$e').toList();
  } catch (_) {
    return null;
  }
  return null;
}

/// API `fileloading` do jsPDF disponível em [JsPdf].
extension JsPdfFileLoading on JsPdf {
  /// Lista de caminhos locais que podem ser lidos na Dart VM.
  ///
  /// Cada entrada é um caminho exato (absoluto ou relativo ao diretório
  /// atual) ou um prefixo terminado em `*` (ex.: `'./assets/*'`). `null`
  /// (padrão) desabilita a leitura do sistema de arquivos. Ignorado na Web.
  List<String>? get allowFsRead => allowFsReadOf(this);

  /// Define [allowFsRead].
  set allowFsRead(List<String>? value) {
    if (value == null) {
      pluginData.remove(allowFsReadPluginKey);
    } else {
      pluginData[allowFsReadPluginKey] = List<String>.unmodifiable(value);
    }
  }

  /// Carrega [url] como string binária (latin1).
  ///
  /// Com [sync] `true` (padrão) retorna o conteúdo (ou `null` em caso de
  /// falha). Com [sync] `false` retorna `null` e chama [callback] depois.
  /// Na VM lança `FileSystemException` se [allowFsRead] não permitir o
  /// caminho.
  String? loadFile(String url,
          {bool sync = true, void Function(String? data)? callback}) =>
      pdfLoadFile(url,
          sync: sync, callback: callback, allowFsRead: allowFsRead);

  /// Variante assíncrona (Future) de [loadFile].
  Future<String?> loadFileAsync(String url) =>
      pdfLoadFileAsync(url, allowFsRead: allowFsRead);

  /// Alias de [loadFile] (jsPDF `loadImageFile`).
  String? loadImageFile(String path,
          {bool sync = true, void Function(String? data)? callback}) =>
      loadFile(path, sync: sync, callback: callback);

  /// Alias de [loadFileAsync] para imagens.
  Future<String?> loadImageFileAsync(String path) => loadFileAsync(path);
}
