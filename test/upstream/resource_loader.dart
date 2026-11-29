// Synchronous access to the package's test files, on the VM (dart:io) and in
// the browser (synchronous XHR, like jsPDF's compare.js), so the upstream
// specs run with `dart test` and `dart test -p chrome`.
export 'resource_loader_io.dart'
    if (dart.library.html) 'resource_loader_html.dart';
