// CPU profile of one Dart benchmark task (see README.md): runs
// bench.html?impl=dart&only=<task> in headless Chrome through the DevTools
// protocol and prints the self time by function.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final String only = args[0];
  final String base = args.length > 1 ? args[1] : 'http://127.0.0.1:8765';
  final Process chrome = await Process.start(
      Platform.environment['CHROME'] ??
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      <String>[
        '--headless=new',
        '--disable-gpu',
        '--no-first-run',
        '--remote-debugging-port=9333',
        '--user-data-dir=${Directory.systemTemp.createTempSync('prof').path}',
        'about:blank',
      ]);
  try {
    await Future<void>.delayed(const Duration(seconds: 2));
    final HttpClient http = HttpClient();
    final HttpClientRequest req =
        await http.getUrl(Uri.parse('http://127.0.0.1:9333/json/list'));
    final List<dynamic> targets =
        jsonDecode(await (await req.close()).transform(utf8.decoder).join())
            as List<dynamic>;
    final String ws = (targets.firstWhere((dynamic t) => t['type'] == 'page')
        as Map)['webSocketDebuggerUrl'] as String;
    final WebSocket socket = await WebSocket.connect(ws);
    int id = 0;
    final Map<int, Completer<Map<String, dynamic>>> pending =
        <int, Completer<Map<String, dynamic>>>{};
    final Completer<void> done = Completer<void>();
    socket.listen((dynamic data) {
      final Map<String, dynamic> msg =
          jsonDecode(data as String) as Map<String, dynamic>;
      if (msg['id'] != null) {
        pending.remove(msg['id'])?.complete(msg);
      } else if (msg['method'] == 'Runtime.consoleAPICalled') {
        final String text =
            ((msg['params']['args'] as List).first as Map)['value'].toString();
        if (text.startsWith('BENCH')) print(text);
        if (text.startsWith('BENCH_DONE') || text.startsWith('BENCH_ERROR')) {
          if (!done.isCompleted) done.complete();
        }
      }
    });
    Future<Map<String, dynamic>> send(String method,
        [Map<String, dynamic>? params]) {
      final int i = ++id;
      final Completer<Map<String, dynamic>> c =
          Completer<Map<String, dynamic>>();
      pending[i] = c;
      socket.add(jsonEncode(<String, dynamic>{
        'id': i,
        'method': method,
        'params': params ?? <String, dynamic>{}
      }));
      return c.future;
    }

    await send('Runtime.enable');
    await send('Profiler.enable');
    await send(
        'Profiler.setSamplingInterval', <String, dynamic>{'interval': 200});
    await send('Profiler.start');
    await send('Page.navigate',
        <String, dynamic>{'url': '$base/bench.html?impl=dart&only=$only'});
    await done.future.timeout(const Duration(minutes: 5));
    final Map<String, dynamic> res = await send('Profiler.stop');
    final Map<String, dynamic> profile =
        res['result']['profile'] as Map<String, dynamic>;
    final List<dynamic> nodes = profile['nodes'] as List<dynamic>;
    final List<dynamic> samples = profile['samples'] as List<dynamic>;
    final List<dynamic> deltas = profile['timeDeltas'] as List<dynamic>;
    final Map<int, String> nameOf = <int, String>{};
    for (final dynamic n in nodes) {
      final Map<String, dynamic> cf = n['callFrame'] as Map<String, dynamic>;
      final String fn = cf['functionName'] as String;
      final String url = (cf['url'] as String).split('/').last;
      nameOf[n['id'] as int] =
          '${fn.isEmpty ? '(anonymous)' : fn} [$url:${cf['lineNumber']}]';
    }
    final Map<int, int> parent = <int, int>{};
    for (final dynamic n in nodes) {
      for (final dynamic c
          in (n['children'] as List<dynamic>? ?? <dynamic>[])) {
        parent[c as int] = n['id'] as int;
      }
    }
    final Map<String, double> inclusive = <String, double>{};
    final Map<String, double> self = <String, double>{};
    double total = 0;
    for (int i = 0; i < samples.length; i++) {
      final double dt = (deltas[i] as num).toDouble() / 1000;
      final String name = nameOf[samples[i] as int]!;
      self[name] = (self[name] ?? 0) + dt;
      final Set<String> seen = <String>{};
      for (int? nodeId = samples[i] as int;
          nodeId != null;
          nodeId = parent[nodeId]) {
        final String fname = nameOf[nodeId]!;
        if (seen.add(fname)) inclusive[fname] = (inclusive[fname] ?? 0) + dt;
      }
      total += dt;
    }
    final List<MapEntry<String, double>> top = self.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    print('total sampled ${total.toStringAsFixed(0)} ms');
    for (final MapEntry<String, double> e
        in top.take(int.tryParse(Platform.environment['TOP'] ?? '') ?? 30)) {
      print(
          '${e.value.toStringAsFixed(1).padLeft(9)} ms  ${(100 * e.value / total).toStringAsFixed(1).padLeft(5)}%  ${e.key}');
    }
    if (Platform.environment['INCL'] == '1') {
      print('--- inclusive ---');
      final List<MapEntry<String, double>> inc = inclusive.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final MapEntry<String, double> e
          in inc.take(int.tryParse(Platform.environment['TOP'] ?? '') ?? 30)) {
        print(
            '${e.value.toStringAsFixed(1).padLeft(9)} ms  ${(100 * e.value / total).toStringAsFixed(1).padLeft(5)}%  ${e.key}');
      }
    }
    await socket.close();
    http.close(force: true);
  } finally {
    chrome.kill();
  }
}
