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
      enableReadAhead: false,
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

      // Give the server a moment to finish atomic rename of the streamed chunk.
      await Future<void>.delayed(const Duration(milliseconds: 50));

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
      await Future<void>.delayed(const Duration(milliseconds: 50));
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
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

  test('RangeCacheServer flushes 206 headers and streams first bytes before chunk finishes', () async {
    const total = 1024;
    final payload = List<int>.generate(total, (i) => i % 251);
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((req) async {
      req.response.bufferOutput = false;
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-1023/1024');
      req.response.headers.set(HttpHeaders.contentLengthHeader, total);
      req.response.add(payload.sublist(0, 512));
      await req.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      req.response.add(payload.sublist(512, 1024));
      await req.response.close();
    });

    final tmpDir = await Directory.systemTemp.createTemp('bpmine_stream_test_');
    final resolver = _StubResolver('http://127.0.0.1:${upstream.port}/slow', total);
    final server = RangeCacheServer(
      cacheDir: tmpDir.path,
      resolver: resolver,
      chunkSize: 1024,
      enableReadAhead: false,
    );
    await server.start();

    final client = HttpClient();
    try {
      final sw = Stopwatch()..start();
      final req = await client.getUrl(Uri.parse(server.streamUrl('slow')));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final resp = await req.close();
      final headersMs = sw.elapsedMilliseconds;
      expect(resp.statusCode, HttpStatus.partialContent);
      expect(headersMs, lessThan(250));

      final received = <int>[];
      int? firstChunkMs;
      await for (final block in resp) {
        firstChunkMs ??= sw.elapsedMilliseconds;
        received.addAll(block);
      }
      expect(firstChunkMs, isNotNull);
      expect(firstChunkMs!, lessThan(250));
      expect(received, payload);
    } finally {
      client.close();
      await server.stop();
      await upstream.close(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('RangeCacheServer tracks partial/complete cache status and persists index', () async {
    const total = 2048;
    final payload = List<int>.generate(total, (i) => i % 251);
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader)!;
      final parts = range.substring(6).split('-');
      final start = int.parse(parts[0]);
      final end = int.parse(parts[1]);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      req.response.add(payload.sublist(start, end + 1));
      await req.response.close();
    });

    final tmpDir = await Directory.systemTemp.createTemp('bpmine_status_test_');
    final resolver = _StubResolver('http://127.0.0.1:${upstream.port}/track', total);
    final server = RangeCacheServer(
      cacheDir: tmpDir.path,
      resolver: resolver,
      chunkSize: 1024,
      enableReadAhead: false,
    );
    await server.start();

    final seen = <AudioCacheStatus>[];
    server.addListener(() => seen.add(server.statusOf('vid1')));

    final client = HttpClient();
    RangeCacheServer? server2;
    try {
      expect(server.statusOf('vid1'), AudioCacheStatus.none);

      // Fetch chunk 0 -> partial
      final r1 = await client.getUrl(Uri.parse(server.streamUrl('vid1')));
      r1.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      await (await r1.close()).drain<void>();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(server.statusOf('vid1'), AudioCacheStatus.partial);
      expect(server.hasCachedData('vid1'), isTrue);
      expect(server.isCached('vid1'), isFalse);

      // Fetch chunk 1 -> complete
      final r2 = await client.getUrl(Uri.parse(server.streamUrl('vid1')));
      r2.headers.set(HttpHeaders.rangeHeader, 'bytes=1024-2047');
      await (await r2.close()).drain<void>();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(server.statusOf('vid1'), AudioCacheStatus.complete);
      expect(server.isCached('vid1'), isTrue);
      expect(server.cachedTrackCount, 1);
      expect(seen, containsAll([AudioCacheStatus.partial, AudioCacheStatus.complete]));

      // Persists across restart via refreshCacheIndex()
      await server.stop();
      server2 = RangeCacheServer(
        cacheDir: tmpDir.path,
        resolver: resolver,
        chunkSize: 1024,
      enableReadAhead: false,
      );
      await server2.start();
      expect(server2.statusOf('vid1'), AudioCacheStatus.complete);

      // Cleared cleanly
      await server2.clearAudioCache();
      expect(server2.statusOf('vid1'), AudioCacheStatus.none);
      expect(server2.cachedTrackCount, 0);
      expect(await server2.computeCacheBytes(), 0);
    } finally {
      client.close();
      await server.stop();
      await server2?.stop();
      await upstream.close(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('StreamResolver.selectFormatCandidates supports 4 tiers and skips blocked itags', () {
    const prog = [
      AdaptiveFormat(
        itag: 18,
        url: 'https://example.com/18',
        signatureCipher: '',
        mimeType: 'video/mp4',
        bitrate: 500000,
        averageBitrate: 450000,
        contentLength: 4000000,
      ),
    ];
    const audio = [
      AdaptiveFormat(
        itag: 249,
        url: 'https://example.com/249',
        signatureCipher: '',
        mimeType: 'audio/webm; codecs="opus"',
        bitrate: 50000,
        averageBitrate: 48000,
        contentLength: 480000,
      ),
      AdaptiveFormat(
        itag: 250,
        url: 'https://example.com/250',
        signatureCipher: '',
        mimeType: 'audio/webm; codecs="opus"',
        bitrate: 82000,
        averageBitrate: 80000,
        contentLength: 800000,
      ),
      AdaptiveFormat(
        itag: 251,
        url: 'https://example.com/251',
        signatureCipher: '',
        mimeType: 'audio/webm; codecs="opus"',
        bitrate: 160000,
        averageBitrate: 150000,
        contentLength: 1500000,
      ),
      AdaptiveFormat(
        itag: 774,
        url: 'https://example.com/774',
        signatureCipher: '',
        mimeType: 'audio/webm; codecs="opus"',
        bitrate: 260000,
        averageBitrate: 256000,
        contentLength: 2560000,
      ),
    ];

    expect(
      StreamResolver.selectFormatCandidates(
        ClientContext.androidVr,
        prog,
        audio,
        targetQuality: StreamQuality.low,
      ).first.itag,
      249,
    );
    expect(
      StreamResolver.selectFormatCandidates(
        ClientContext.androidVr,
        prog,
        audio,
        targetQuality: StreamQuality.medium,
      ).first.itag,
      250,
    );
    expect(
      StreamResolver.selectFormatCandidates(
        ClientContext.androidVr,
        prog,
        audio,
        targetQuality: StreamQuality.high,
      ).first.itag,
      251,
    );
    expect(
      StreamResolver.selectFormatCandidates(
        ClientContext.androidVr,
        prog,
        audio,
        targetQuality: StreamQuality.max,
      ).first.itag,
      774,
    );

    // Blocking all adaptive itags falls back to progressive itag 18.
    final fallback = StreamResolver.selectFormatCandidates(
      ClientContext.androidVr,
      prog,
      audio,
      targetQuality: StreamQuality.low,
      blockedItags: const {249, 250, 251, 774},
    );
    expect(fallback.first.itag, 18);
  });

  test('RangeCacheServer.computeAutoTier maps bandwidth and stalls to quality tiers', () {
    expect(RangeCacheServer.computeAutoTier(0), StreamQuality.high);
    expect(RangeCacheServer.computeAutoTier(30 * 1024), StreamQuality.low);
    expect(RangeCacheServer.computeAutoTier(80 * 1024), StreamQuality.medium);
    expect(RangeCacheServer.computeAutoTier(250 * 1024), StreamQuality.high);
    expect(RangeCacheServer.computeAutoTier(600 * 1024), StreamQuality.max);

    // Single stall steps down one tier; 2+ stalls drop straight to low.
    expect(RangeCacheServer.computeAutoTier(600 * 1024, recentStalls: 1), StreamQuality.high);
    expect(RangeCacheServer.computeAutoTier(250 * 1024, recentStalls: 1), StreamQuality.medium);
    expect(RangeCacheServer.computeAutoTier(600 * 1024, recentStalls: 2), StreamQuality.low);
  });

  test('RangeCacheServer.prefetchTrack caches chunk 0 so playback makes 0 extra upstream hits',
      () async {
    const total = 2048;
    final payload = List<int>.generate(total, (i) => i % 251);
    int chunk0Hits = 0;

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader)!;
      final parts = range.substring(6).split('-');
      final start = int.parse(parts[0]);
      final end = int.parse(parts[1]);
      if (start == 0) chunk0Hits++;
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      req.response.headers.set(HttpHeaders.contentLengthHeader, end - start + 1);
      req.response.add(payload.sublist(start, end + 1));
      await req.response.close();
    });

    final tmpDir = await Directory.systemTemp.createTemp('bpmine_prefetch_test_');
    final resolver = _StubResolver('http://127.0.0.1:${upstream.port}/pref', total);
    final server = RangeCacheServer(
      cacheDir: tmpDir.path,
      resolver: resolver,
      chunkSize: 1024,
      enableReadAhead: false,
    );
    await server.start();

    final client = HttpClient();
    try {
      await server.prefetchTrack('pref1');
      expect(chunk0Hits, 1);

      final req = await client.getUrl(Uri.parse(server.streamUrl('pref1')));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final resp = await req.close();
      final bytes = <int>[];
      await for (final b in resp) {
        bytes.addAll(b);
      }
      expect(bytes, payload.sublist(0, 1024));
      expect(chunk0Hits, 1);
    } finally {
      client.close(force: true);
      await server.stop();
      await upstream.close(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  });
}
