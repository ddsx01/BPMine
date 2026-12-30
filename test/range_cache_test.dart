import 'dart:io';

import 'package:bpmine/data/cache/range_cache_server.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/stream/stream_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubResolver extends StreamResolver {
  _StubResolver(this.upstreamUrl, this.totalBytes)
      : super(innertube: InnertubeClient());

  final String upstreamUrl;
  final int totalBytes;

  @override
  Future<ResolvedStream> resolve(String videoId) async {
    return ResolvedStream(
      videoId: videoId,
      url: upstreamUrl,
      mimeType: 'audio/mp4',
      contentLength: totalBytes,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }
}

void main() {
  test('RangeCacheServer rejects bad token, serves 206 Range, and caches to disk', () async {
    final total = 4096;
    final payload = List<int>.generate(total, (i) => i % 251);
    int upstreamHits = 0;

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((req) async {
      upstreamHits++;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = total - 1;
      if (range != null && range.startsWith('bytes=')) {
        final parts = range.substring(6).split('-');
        start = int.parse(parts[0]);
        if (parts.length > 1 && parts[1].isNotEmpty) {
          end = int.parse(parts[1]);
        }
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      req.response.add(payload.sublist(start, end + 1));
      await req.response.close();
    });

    final tmpDir = await Directory.systemTemp.createTemp('bpmine_cache_test_');
    final resolver = _StubResolver('http://127.0.0.1:${upstream.port}/audio', total);
    final server = RangeCacheServer(
      cacheDir: tmpDir.path,
      resolver: resolver,
      chunkSize: 1024,
    );
    await server.start();

    final client = HttpClient();
    try {
      // 1. Bad token -> 404
      final badReq = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/bad/stream/abc'));
      final badResp = await badReq.close();
      expect(badResp.statusCode, HttpStatus.notFound);
      await badResp.drain<void>();

      // 2. Valid Range request -> 206 Partial Content
      final req1 = await client.getUrl(Uri.parse(server.streamUrl('abc')));
      req1.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final resp1 = await req1.close();
      expect(resp1.statusCode, HttpStatus.partialContent);
      final bytes1 = <int>[];
      await for (final c in resp1) {
        bytes1.addAll(c);
      }
      expect(bytes1, payload.sublist(0, 1024));
      expect(upstreamHits, 1);

      // 3. Repeat same range -> served from disk cache (no extra upstream hit)
      final req2 = await client.getUrl(Uri.parse(server.streamUrl('abc')));
      req2.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final resp2 = await req2.close();
      expect(resp2.statusCode, HttpStatus.partialContent);
      final bytes2 = <int>[];
      await for (final c in resp2) {
        bytes2.addAll(c);
      }
      expect(bytes2, payload.sublist(0, 1024));
      expect(upstreamHits, 1);
    } finally {
      client.close();
      await server.stop();
      await upstream.close(force: true);
      await tmpDir.delete(recursive: true);
    }
  });

  test('RangeCacheServer routes /<token>/ejs/* to registered handler and rejects bad token', () async {
    final tmpDir = await Directory.systemTemp.createTemp('bpmine_ejs_route_test_');
    final resolver = _StubResolver('http://127.0.0.1:1/unused', 0);
    final server = RangeCacheServer(cacheDir: tmpDir.path, resolver: resolver);
    await server.start();
    server.ejsHandler = (req, sub) async {
      req.response.statusCode = HttpStatus.ok;
      req.response.write('ok:${sub.join('/')}');
      await req.response.close();
    };

    final client = HttpClient();
    try {
      final badReq = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/bad/ejs/ping'));
      final badResp = await badReq.close();
      expect(badResp.statusCode, HttpStatus.notFound);
      await badResp.drain<void>();

      final okReq = await client.getUrl(Uri.parse('${server.ejsBaseUrl}/ping'));
      final okResp = await okReq.close();
      expect(okResp.statusCode, HttpStatus.ok);
      final body = await okResp.transform(const SystemEncoding().decoder).join();
      expect(body, 'ok:ping');
    } finally {
      client.close();
      await server.stop();
      await tmpDir.delete(recursive: true);
    }
  });
}
