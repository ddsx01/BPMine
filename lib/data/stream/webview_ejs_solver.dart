import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:youtube_explode_dart/js_challenge.dart';

import '../../core/log_buffer.dart';

/// HTTP handler registered on [RangeCacheServer] for `/<token>/ejs/*`.
typedef EjsRequestHandler = Future<void> Function(
  HttpRequest req,
  List<String> subSegments,
);

/// Solves YouTube `signatureCipher` and `n`-parameter challenges using
/// bundled `yt-dlp/ejs` v0.9.0 inside a DOM-less Web Worker hosted over
/// loopback HTTP in `HeadlessInAppWebView`.
class WebViewEjsSolver extends BaseEJSSolver {
  WebViewEjsSolver({
    this.logs,
    this.cacheDir,
    this.idleTimeout = const Duration(seconds: 90),
  });

  final LogBuffer? logs;
  final String? cacheDir;
  final Duration idleTimeout;
  Timer? _idleTimer;

  String? _ejsBaseUrl;
  String? _workerScript;
  HeadlessInAppWebView? _webView;
  InAppWebViewController? _controller;
  Future<void>? _initFuture;
  Future<({String playerUrl, int sts})>? _metaFuture;
  Completer<String>? _workerReady;

  String? _cachedPlayerUrl;
  String? _cachedPlayerBody;
  String? _activePlayerBody;
  int _cachedSts = 0;
  String? _v8LoadedPlayerUrl;

  int _nextId = 1;
  final Map<int, Completer<String>> _pending = {};
  final Map<(String, String, JSChallengeType), String> _localSigCache = {};
  Future<void> _solveLock = Future.value();

  static final _playerHashRe =
      RegExp(r's\\/player\\/([0-9a-fA-F]+)\\/|s/player/([0-9a-fA-F]+)/');

  /// Extracts the player hash from YouTube `iframe_api` (supports escaped `\/` and `/` slashes).
  static String? extractPlayerHash(String iframeApiBody) {
    final m = _playerHashRe.firstMatch(iframeApiBody);
    return m?.group(1) ?? m?.group(2);
  }

  /// Attaches this solver to the loopback HTTP server exposed by `RangeCacheServer`.
  void attachHttpHost(
    String baseUrl,
    void Function(EjsRequestHandler handler) register,
  ) {
    _ejsBaseUrl = baseUrl;
    register(_handleHttpRequest);
  }

  Future<({String playerUrl, int sts})> ensurePlayerMetadata() {
    if (_cachedPlayerUrl != null && _cachedPlayerBody != null && _cachedSts > 0) {
      return Future.value((playerUrl: _cachedPlayerUrl!, sts: _cachedSts));
    }
    return _metaFuture ??= _fetchPlayerMetadata().whenComplete(() => _metaFuture = null);
  }

  Future<({String playerUrl, int sts})> _fetchPlayerMetadata() async {
    final ejsDirPath = cacheDir != null ? p.join(cacheDir!, 'ejs') : null;
    String? hash;
    String? playerUrl;

    try {
      final iframeResp = await http
          .get(
            Uri.parse('https://www.youtube.com/iframe_api'),
            headers: const {'User-Agent': 'Mozilla/5.0'},
          )
          .timeout(const Duration(seconds: 10));
      if (iframeResp.statusCode != 200) {
        throw Exception('fetch iframe_api failed: HTTP ${iframeResp.statusCode}');
      }
      hash = extractPlayerHash(iframeResp.body);
      if (hash == null || hash.isEmpty) {
        throw Exception('could not find player hash in iframe_api');
      }
      playerUrl = 'https://www.youtube.com/s/player/$hash/player_es6.vflset/en_US/base.js';
    } catch (e) {
      // Slow/offline fallback: reuse last cached player.js from disk if available.
      if (ejsDirPath != null) {
        try {
          final metaFile = File(p.join(ejsDirPath, 'meta.json'));
          if (await metaFile.exists()) {
            final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
            final cachedHash = (meta['hash'] as String?) ?? '';
            final cachedUrl = (meta['playerUrl'] as String?) ?? '';
            final cachedSts = (meta['sts'] as num?)?.toInt() ?? 0;
            final jsFile = File(p.join(ejsDirPath, '$cachedHash.js'));
            if (cachedHash.isNotEmpty && cachedUrl.isNotEmpty && await jsFile.exists()) {
              final body = await jsFile.readAsString();
              if (body.isNotEmpty) {
                _cachedPlayerUrl = cachedUrl;
                _cachedPlayerBody = body;
                _activePlayerBody = body;
                _cachedSts = cachedSts;
                logs?.warn('iframe_api failed ($e); using cached player.js hash=$cachedHash');
                return (playerUrl: cachedUrl, sts: cachedSts);
              }
            }
          }
        } catch (_) {}
      }
      rethrow;
    }

    // Check disk cache before downloading ~3 MB base.js.
    if (ejsDirPath != null) {
      try {
        final jsFile = File(p.join(ejsDirPath, '$hash.js'));
        if (await jsFile.exists()) {
          final body = await jsFile.readAsString();
          if (body.isNotEmpty) {
            final stsMatch = RegExp(r'signatureTimestamp:(\d+)').firstMatch(body);
            final sts = stsMatch != null ? (int.tryParse(stsMatch.group(1)!) ?? 0) : 0;
            _cachedPlayerUrl = playerUrl;
            _cachedPlayerBody = body;
            _activePlayerBody = body;
            _cachedSts = sts;
            logs?.info('loaded cached YouTube player.js hash=$hash sts=$sts bytes=${body.length}');
            return (playerUrl: playerUrl, sts: sts);
          }
        }
      } catch (_) {}
    }

    final baseResp = await http
        .get(
          Uri.parse(playerUrl),
          headers: const {'User-Agent': 'Mozilla/5.0'},
        )
        .timeout(const Duration(seconds: 25));
    if (baseResp.statusCode != 200) {
      throw Exception('fetch player base.js failed: HTTP ${baseResp.statusCode}');
    }
    final stsMatch = RegExp(r'signatureTimestamp:(\d+)').firstMatch(baseResp.body);
    final sts = stsMatch != null ? (int.tryParse(stsMatch.group(1)!) ?? 0) : 0;

    _cachedPlayerUrl = playerUrl;
    _cachedPlayerBody = baseResp.body;
    _activePlayerBody = baseResp.body;
    _cachedSts = sts;
    logs?.info('fetched YouTube player.js hash=$hash sts=$sts bytes=${baseResp.body.length}');

    if (ejsDirPath != null) {
      try {
        final dir = Directory(ejsDirPath);
        if (!await dir.exists()) await dir.create(recursive: true);
        final jsFile = File(p.join(ejsDirPath, '$hash.js'));
        final tmpJs = File('${jsFile.path}.tmp');
        await tmpJs.writeAsString(baseResp.body, flush: true);
        await tmpJs.rename(jsFile.path);
        final metaFile = File(p.join(ejsDirPath, 'meta.json'));
        await metaFile.writeAsString(
          jsonEncode({'hash': hash, 'playerUrl': playerUrl, 'sts': sts}),
        );
        // Prune older player.js files.
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File && entity.path.endsWith('.js') && p.basename(entity.path) != '$hash.js') {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return (playerUrl: playerUrl, sts: sts);
  }

  Future<void> warmup() async {
    // Only warm lightweight player metadata; launch the headless WebView lazily on first solve.
    await ensurePlayerMetadata();
    if (cacheDir != null) {
      _cachedPlayerBody = null;
      _activePlayerBody = null;
    }
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (idleTimeout <= Duration.zero) return;
    _idleTimer = Timer(idleTimeout, releaseIdleResources);
  }

  void releaseIdleResources() {
    if (_pending.isNotEmpty) {
      _resetIdleTimer();
      return;
    }
    _idleTimer?.cancel();
    _idleTimer = null;
    if (_webView != null || _activePlayerBody != null || _cachedPlayerBody != null || _workerScript != null) {
      _webView?.dispose();
      _webView = null;
      _controller = null;
      _initFuture = null;
      _workerReady = null;
      _v8LoadedPlayerUrl = null;
      _activePlayerBody = null;
      _cachedPlayerBody = null;
      _workerScript = null;
      logs?.info('released idle WebViewEjsSolver');
    }
  }

  Future<String> _readPlayerBodyForUrl(String playerUrl) async {
    final existing = _activePlayerBody ?? _cachedPlayerBody;
    if (_cachedPlayerUrl == playerUrl && existing != null && existing.isNotEmpty) {
      return existing;
    }
    final hash = extractPlayerHash(playerUrl);
    if (cacheDir != null && hash != null && hash.isNotEmpty) {
      try {
        final jsFile = File(p.join(cacheDir!, 'ejs', '$hash.js'));
        if (await jsFile.exists()) {
          final body = await jsFile.readAsString();
          if (body.isNotEmpty) return body;
        }
      } catch (_) {}
    }
    final resp = await http.get(
      Uri.parse(playerUrl),
      headers: const {'User-Agent': 'Mozilla/5.0'},
    );
    if (resp.statusCode != 200) {
      throw Exception('fetch player script failed: HTTP ${resp.statusCode}');
    }
    return resp.body;
  }

  Future<T> _runSerialized<T>(Future<T> Function() fn) {
    final prev = _solveLock;
    final completer = Completer<T>();
    _solveLock = prev.whenComplete(() async {
      try {
        completer.complete(await fn());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _ensureWebView() {
    if (_initFuture != null) return _initFuture!;
    final future = _startWebView();
    _initFuture = future;
    future.catchError((Object e) {
      _initFuture = null;
      _webView?.dispose();
      _webView = null;
      _controller = null;
    });
    return future;
  }

  Future<String> _buildWorkerScript() async {
    if (_workerScript != null) return _workerScript!;
    final libJS = await rootBundle.loadString('assets/ejs/yt.solver.lib.min.js');
    final coreJS = await rootBundle.loadString('assets/ejs/yt.solver.core.min.js');
    _workerScript = '''
if (typeof structuredClone === "undefined") {
  globalThis.structuredClone = function(x) { return JSON.parse(JSON.stringify(x)); };
}
$libJS
globalThis.require = function(m) { return (lib.lib || lib)[m]; };
$coreJS
const __solverJsc = (typeof jsc === "function") ? jsc : (jsc && jsc.default);
let __preproc = null;
let __loadedUrl = null;

self.onmessage = async function(ev) {
  const msg = ev.data || {};
  try {
    if (msg.cmd === "ping") {
      self.postMessage({id: msg.id, json: JSON.stringify({type: "pong", jscType: typeof __solverJsc})});
      return;
    }
    if (msg.cmd === "solve") {
      if (typeof __solverJsc !== "function") {
        throw new Error("jsc is not a function (typeof=" + typeof __solverJsc + ")");
      }
      let res;
      if (!__preproc || __loadedUrl !== msg.playerUrl) {
        const resp = await fetch(msg.playerFetchUrl, {cache: "no-store"});
        if (!resp.ok) {
          throw new Error("fetch player.js failed: HTTP " + resp.status);
        }
        const playerBody = await resp.text();
        res = __solverJsc({
          type: "player",
          player: playerBody,
          requests: msg.requests || [],
          output_preprocessed: true
        });
        if (res && res.preprocessed_player) {
          __preproc = res.preprocessed_player;
          __loadedUrl = msg.playerUrl;
          delete res.preprocessed_player;
        }
      } else {
        res = __solverJsc({
          type: "preprocessed",
          preprocessed_player: __preproc,
          requests: msg.requests || []
        });
      }
      self.postMessage({id: msg.id, json: JSON.stringify(res)});
    }
  } catch (e) {
    self.postMessage({
      id: msg.id,
      json: JSON.stringify({type: "error", error: String(e && e.stack ? e.stack : e)})
    });
  }
};

self.postMessage({id: 0, json: JSON.stringify({type: "worker_ready", jscType: typeof __solverJsc})});
''';
    return _workerScript!;
  }

  Future<void> _startWebView() async {
    final baseUrl = _ejsBaseUrl;
    if (baseUrl == null || baseUrl.isEmpty) {
      throw StateError('WebViewEjsSolver HTTP host is not attached');
    }
    await _buildWorkerScript();

    final loaded = Completer<void>();
    final ready = Completer<String>();
    _workerReady = ready;

    final wv = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri('$baseUrl/host.html')),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        isInspectable: false,
      ),
      onLoadStop: (controller, _) {
        _controller = controller;
        if (!loaded.isCompleted) loaded.complete();
      },
      onReceivedError: (_, _, error) {
        if (!loaded.isCompleted) {
          loaded.completeError(Exception('headless WebView load error: ${error.description}'));
        }
      },
    );
    _webView = wv;
    await wv.run();
    await loaded.future.timeout(const Duration(seconds: 20));
    final jscType = await ready.future.timeout(const Duration(seconds: 20));
    logs?.info('initialized WebViewEjsSolver worker (jsc type=$jscType)');
  }

  Future<void> _handleHttpRequest(HttpRequest req, List<String> sub) async {
    final baseUrl = _ejsBaseUrl ?? '';
    if (sub.isEmpty) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }

    if (req.method == 'GET' && sub.length == 1 && sub[0] == 'host.html') {
      final html = '''
<!doctype html>
<html>
<head><meta charset="utf-8"></head>
<body>
<script>
(function() {
  var base = ${jsonEncode(baseUrl)};
  function postResult(id, jsonStr) {
    try {
      fetch(base + "/result/" + id, {
        method: "POST",
        headers: {"Content-Type": "application/json"},
        body: jsonStr
      }).catch(function() {});
    } catch (_) {}
  }
  window.onerror = function(msg, src, line, col, err) {
    postResult(-1, JSON.stringify({type: "error", error: String((err && err.stack) || msg)}));
  };
  var w = new Worker(base + "/worker.js");
  w.onmessage = function(e) {
    var d = e.data || {};
    postResult(typeof d.id === "number" ? d.id : -1, d.json || JSON.stringify({type: "error", error: "empty worker message"}));
  };
  w.onerror = function(e) {
    var msg = (e && (e.message || (e.error && e.error.stack))) || String(e);
    postResult(-1, JSON.stringify({type: "error", error: "worker error: " + msg}));
  };
  window.__ejsPost = function(msg) { w.postMessage(msg); };
  postResult(0, JSON.stringify({type: "host_loaded"}));
})();
</script>
</body>
</html>
''';
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8');
      req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      req.response.write(html);
      await req.response.close();
      return;
    }

    if (req.method == 'GET' && sub.length == 1 && sub[0] == 'worker.js') {
      final script = await _buildWorkerScript();
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/javascript; charset=utf-8',
      );
      req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      req.response.add(utf8.encode(script));
      await req.response.close();
      _workerScript = null;
      return;
    }

    if (req.method == 'GET' && sub.length == 1 && sub[0] == 'player.js') {
      final body = _activePlayerBody ?? _cachedPlayerBody ?? '';
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/javascript; charset=utf-8',
      );
      req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      req.response.add(utf8.encode(body));
      await req.response.close();
      if (cacheDir != null) {
        _activePlayerBody = null;
        _cachedPlayerBody = null;
      }
      return;
    }

    if (req.method == 'POST' && sub.length == 2 && sub[0] == 'result') {
      final id = int.tryParse(sub[1]) ?? -1;
      final body = await utf8.decoder.bind(req).join();
      req.response.statusCode = HttpStatus.ok;
      await req.response.close();
      _onWorkerResult(id, body);
      return;
    }

    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  void _onWorkerResult(int id, String payload) {
    if (id == 0) {
      try {
        final data = jsonDecode(payload) as Map<String, dynamic>;
        if (data['type'] == 'worker_ready') {
          final jscType = data['jscType']?.toString() ?? 'undefined';
          final ready = _workerReady;
          if (ready != null && !ready.isCompleted) {
            if (jscType == 'function') {
              ready.complete(jscType);
            } else {
              ready.completeError(Exception('EJS worker jsc is not a function (type=$jscType)'));
            }
          }
        }
      } catch (e) {
        final ready = _workerReady;
        if (ready != null && !ready.isCompleted) {
          ready.completeError(e);
        }
      }
      return;
    }

    if (id == -1) {
      logs?.error('WebViewEjsSolver worker error: $payload');
      final err = Exception('WebViewEjsSolver worker error: $payload');
      final ready = _workerReady;
      if (ready != null && !ready.isCompleted) {
        ready.completeError(err);
      }
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(err);
      }
      _pending.clear();
      return;
    }

    final c = _pending.remove(id);
    if (c != null && !c.isCompleted) {
      c.complete(payload);
    }
  }

  Future<String> _postToWorker(Map<String, dynamic> msg) async {
    final controller = _controller;
    if (controller == null) {
      throw StateError('WebViewEjsSolver controller is not ready');
    }
    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;

    final payload = Map<String, dynamic>.from(msg)..['id'] = id;
    final encoded = jsonEncode(payload);
    await controller.evaluateJavascript(source: 'window.__ejsPost($encoded);');

    return completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('WebViewEjsSolver worker timed out');
      },
    );
  }

  Future<Map<String, dynamic>> _solveInternal(
    String playerUrl,
    List<Map<String, dynamic>> encodedRequests,
  ) async {
    final baseUrl = _ejsBaseUrl;
    if (baseUrl == null || baseUrl.isEmpty) {
      throw StateError('WebViewEjsSolver HTTP host is not attached');
    }
    await _ensureWebView();

    if (_v8LoadedPlayerUrl != playerUrl) {
      _activePlayerBody = await _readPlayerBodyForUrl(playerUrl);
    }

    final resultJson = await _postToWorker({
      'cmd': 'solve',
      'playerUrl': playerUrl,
      'playerFetchUrl': '$baseUrl/player.js',
      'requests': encodedRequests,
    });
    final data = jsonDecode(resultJson) as Map<String, dynamic>;
    if (data['type'] != 'result') {
      throw Exception('EJS solver error: ${data['error'] ?? data['type']}');
    }
    _v8LoadedPlayerUrl = playerUrl;
    if (cacheDir != null) {
      _activePlayerBody = null;
      _cachedPlayerBody = null;
    }
    return data;
  }

  @override
  Future<Map<String, String?>> solveBulk(
    String playerUrl,
    Map<JSChallengeType, List<String>> requests,
  ) async {
    final cachedResults = <String, String?>{};
    final uncached = <JSChallengeType, List<String>>{};

    for (final entry in requests.entries) {
      final miss = <String>[];
      for (final ch in entry.value) {
        final key = (playerUrl, ch, entry.key);
        final hit = _localSigCache[key];
        if (hit != null) {
          cachedResults[ch] = hit;
        } else {
          miss.add(ch);
        }
      }
      if (miss.isNotEmpty) {
        uncached[entry.key] = miss;
      }
    }
    if (uncached.isEmpty) return cachedResults;

    final encodedRequests = [
      for (final entry in uncached.entries)
        {'type': entry.key.name, 'challenges': entry.value},
    ];

    final data = await _runSerialized(() => _solveInternal(playerUrl, encodedRequests));
    final responses = (data['responses'] as List?) ?? const [];
    for (final response in responses) {
      if (response is! Map<String, dynamic> || response['type'] != 'result') continue;
      final responseData = (response['data'] as Map<String, dynamic>?) ?? const {};
      for (final entry in responseData.entries) {
        final ch = entry.key;
        final decoded = entry.value as String?;
        for (final typeEntry in uncached.entries) {
          if (typeEntry.value.contains(ch) && decoded != null) {
            if (_localSigCache.length >= 256) {
              _localSigCache.remove(_localSigCache.keys.first);
            }
            _localSigCache[(playerUrl, ch, typeEntry.key)] = decoded;
          }
        }
        cachedResults[ch] = decoded;
      }
    }
    _resetIdleTimer();
    logs?.info('WebViewEjsSolver solved ${cachedResults.length} challenge(s)');
    return cachedResults;
  }

  @override
  Future<String> executeJavaScript(String jsCode) {
    throw UnsupportedError('Use solveBulk with WebViewEjsSolver worker');
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _idleTimer = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(Exception('WebViewEjsSolver disposed'));
      }
    }
    _pending.clear();
    _webView?.dispose();
    _webView = null;
    _controller = null;
    _initFuture = null;
    _workerReady = null;
    _v8LoadedPlayerUrl = null;
    super.dispose();
  }
}
