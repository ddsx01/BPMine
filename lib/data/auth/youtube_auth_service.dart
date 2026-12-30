import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;

import '../../core/log_buffer.dart';

class YoutubeAuthService {
  YoutubeAuthService({this.logs});

  final LogBuffer? logs;
  bool _signingIn = false;

  /// Launches the appropriate sign-in flow for the current platform and returns a raw Cookie header.
  Future<String?> signIn(BuildContext context, String configDir) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const _YoutubeLoginWebViewScreen(),
        ),
      );
    }
    return _signInDesktopCdp(p.join(configDir, 'browser_profile'));
  }

  Future<String?> _signInDesktopCdp(String profileDir) async {
    if (_signingIn) {
      logs?.warn('YouTube Music sign-in already in progress');
      return null;
    }
    _signingIn = true;
    final browser = _findChromiumBrowser();
    if (browser == null) {
      _signingIn = false;
      logs?.error('Chromium/Chrome/Edge not found for desktop sign-in');
      return null;
    }
    await Directory(profileDir).create(recursive: true);
    final serverSocket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final debugPort = serverSocket.port;
    await serverSocket.close();

    final proc = await Process.start(browser, [
      '--remote-debugging-port=$debugPort',
      '--user-data-dir=$profileDir',
      '--no-first-run',
      '--no-default-browser-check',
      'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F',
    ]);
    // Drain stdout/stderr pipes immediately so Windows never blocks the browser on WriteFile.
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    bool exited = false;
    unawaited(proc.exitCode.then((_) => exited = true));

    logs?.info('opened $browser for YouTube Music sign-in (CDP port $debugPort)');
    final client = HttpClient();
    try {
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      while (!exited && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (exited) break;
        final wsUrl = await _findMusicTargetWs(client, debugPort);
        if (wsUrl == null) continue;
        final header = await _fetchCookieHeaderViaCdp(wsUrl);
        if (header != null &&
            (header.contains('SAPISID=') || header.contains('__Secure-3PAPISID='))) {
          logs?.info('captured YouTube Music session cookies via CDP');
          return header;
        }
      }
      return null;
    } finally {
      _signingIn = false;
      client.close();
      if (!exited) {
        proc.kill();
      }
    }
  }

  Future<String?> _findMusicTargetWs(HttpClient client, int port) async {
    try {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port/json'));
      final resp = await req.close();
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final list = jsonDecode(body) as List;
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final url = (item['url'] as String?) ?? '';
        final ws = item['webSocketDebuggerUrl'] as String?;
        if (url.startsWith('https://music.youtube.com') && ws != null) {
          return ws;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _fetchCookieHeaderViaCdp(String wsUrl) async {
    try {
      final ws = await WebSocket.connect(wsUrl);
      try {
        ws.add(jsonEncode({'id': 1, 'method': 'Network.getAllCookies'}));
        final stream = ws.timeout(const Duration(seconds: 5));
        await for (final msg in stream) {
          final json = jsonDecode(msg as String) as Map<String, dynamic>;
          if (json['id'] != 1) continue;
          final cookies = (json['result']?['cookies'] as List?) ?? const [];
          final pairs = <String>[];
          for (final c in cookies.whereType<Map<String, dynamic>>()) {
            final domain = ((c['domain'] as String?) ?? '').toLowerCase();
            if (domain.contains('youtube.com') || domain.contains('google.com')) {
              pairs.add('${c['name']}=${c['value']}');
            }
          }
          return pairs.isEmpty ? null : pairs.join('; ');
        }
        return null;
      } finally {
        await ws.close();
      }
    } catch (_) {
      return null;
    }
  }

  String? _findChromiumBrowser() {
    if (Platform.isWindows) {
      final candidates = [
        r'C:\Program Files\Google\Chrome\Application\chrome.exe',
        r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
        r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
        r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
        r'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) return path;
      }
    } else if (Platform.isLinux) {
      const candidates = [
        '/usr/bin/google-chrome',
        '/usr/bin/chromium',
        '/usr/bin/chromium-browser',
        '/usr/bin/brave-browser',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) return path;
      }
    }
    return null;
  }
}

class _YoutubeLoginWebViewScreen extends StatefulWidget {
  const _YoutubeLoginWebViewScreen();

  @override
  State<_YoutubeLoginWebViewScreen> createState() => _YoutubeLoginWebViewScreenState();
}

class _YoutubeLoginWebViewScreenState extends State<_YoutubeLoginWebViewScreen> {
  double _progress = 0;
  bool _done = false;

  Future<void> _checkCookies(WebUri? url) async {
    if (_done || url == null) return;
    if (!url.toString().startsWith('https://music.youtube.com')) return;
    final cookies = await CookieManager.instance().getCookies(
      url: WebUri('https://music.youtube.com'),
    );
    final header = cookies.map((c) => '${c.name}=${c.value}').join('; ');
    if (header.contains('SAPISID=') || header.contains('__Secure-3PAPISID=')) {
      _done = true;
      if (mounted) Navigator.of(context).pop(header);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: const Color(0xFF1D1D1D),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'YouTube Music',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w400),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(Icons.close, color: Color(0xFF1BA1E2), size: 24),
                  ),
                ],
              ),
            ),
            if (_progress < 1.0)
              LinearProgressIndicator(
                value: _progress,
                minHeight: 3,
                backgroundColor: const Color(0xFF1D1D1D),
                color: const Color(0xFF1BA1E2),
              ),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(
                  url: WebUri(
                    'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F',
                  ),
                ),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  thirdPartyCookiesEnabled: true,
                ),
                onProgressChanged: (_, p) {
                  setState(() => _progress = p / 100.0);
                },
                onLoadStop: (_, url) => _checkCookies(url),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
