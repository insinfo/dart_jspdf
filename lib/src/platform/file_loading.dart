/// Platform selection for the `fileloading` module.
///
/// * Dart VM / AOT (`dart.library.io`): reads from the local file system,
///   guarded by the `allowFsRead` list (see `file_loading_io.dart`).
/// * Browser (`dart.library.html`): uses `XMLHttpRequest` (sync or async).
/// * Anything else: loading is not supported and returns `null`.
library;

export 'file_loading_stub.dart'
    if (dart.library.io) 'file_loading_io.dart'
    if (dart.library.html) 'file_loading_html.dart';
