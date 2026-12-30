import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../../core/log_buffer.dart';
import '../stream/stream_resolver.dart';
import '../stream/webview_ejs_solver.dart';

/// Loopback HTTP Range-caching proxy server (512 KiB disk chunks, LRU eviction).
class RangeCacheServer {
  RangeCacheServer({
    required this.cacheDir,
    required this.resolver,
    this.maxBytes = 2 * 1024 * 1024 * 1024,
    this.chunkSize = 512 * 1024,
    this.logs,
  }) : _token = _randomHexToken(24);

  final String cacheDir;
  final StreamResolver resolver;
  final int chunkSize;
  final LogBuffer? logs;
  final String _token;

  int maxBytes;
  HttpServer? _server;
  EjsRequestHandler? ejsHandler;

  int get port => _server?.port ?? 0;
  String get token => _token;
  String get ejsBaseUrl => 'http://127.0.0.1:$port/$_token/ejs';

  String streamUrl(String videoId) {
    return 'http://127.0.0.1:$port/$_token/stream/$videoId';
  }

  Future<void> start() async {
    if (_server != null) return;
    final chunksRoot = Directory(p.join(cacheDir, 'chunks'));
    if (!await chunksRoot.exists()) {
      await chunksRoot.create(recursive: true);
    }
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    resolver.attachEjsHost(ejsBaseUrl, (handler) => ejsHandler = handler);
    _server!.listen(_handleRequest);
    logs?.info('range cache proxy started on 127.0.0.1:${_server!.port}');
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segs = req.uri.pathSegments;
      if (segs.length == 3 && segs[0] == _token && segs[1] == 'stream') {
        await _serveStream(req, segs[2]);
        return;
      }
      if (segs.length >= 3 && segs[0] == _token && segs[1] == 'ejs' && ejsHandler != null) {
        await ejsHandler!(req, segs.sublist(2));
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      logs?.error('range cache proxy error: $e');
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveStream(HttpRequest req, String videoId) async {
    final songDir = Directory(p.join(cacheDir, 'chunks', videoId));
    if (!await songDir.exists()) {
      await songDir.create(recursive: true);
    }
    final metaFile = File(p.join(songDir.path, 'meta.json'));

    int totalLength = 0;
    String mimeType = 'audio/mp4';
    if (await metaFile.exists()) {
      try {
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        totalLength = (meta['contentLength'] as num?)?.toInt() ?? 0;
        mimeType = (meta['mimeType'] as String?) ?? mimeType;
      } catch (_) {}
    }

    ResolvedStream? resolved;
    Future<ResolvedStream> ensureResolved() async {
      resolved ??= await resolver.resolve(videoId);
      if (totalLength <= 0 && resolved!.contentLength > 0) {
        totalLength = resolved!.contentLength;
        mimeType = resolved!.mimeType.isNotEmpty ? resolved!.mimeType.split(';').first : mimeType;
        await metaFile.writeAsString(
          jsonEncode({'contentLength': totalLength, 'mimeType': mimeType}),
        );
      }
      return resolved!;
    }

    if (totalLength <= 0) {
      await ensureResolved();
    }

    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int end = totalLength > 0 ? totalLength - 1 : -1;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final parts = rangeHeader.substring(6).split('-');
      start = int.tryParse(parts[0]) ?? 0;
      if (parts.length > 1 && parts[1].isNotEmpty) {
        end = int.tryParse(parts[1]) ?? end;
      }
    }

    if (totalLength <= 0) {
      // Fallback: proxy upstream response directly when contentLength is unknown.
      final r = await ensureResolved();
      final client = HttpClient();
      final upReq = await client.getUrl(Uri.parse(r.url));
      r.headers.forEach(upReq.headers.set);
      if (rangeHeader != null) upReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
      final upResp = await upReq.close();
      req.response.statusCode = upResp.statusCode;
      req.response.headers.set(HttpHeaders.contentTypeHeader, mimeType);
      await req.response.addStream(upResp);
      await req.response.close();
      client.close();
      return;
    }

    if (end >= totalLength) end = totalLength - 1;
    if (start < 0 || start > end) {
      req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$totalLength');
      await req.response.close();
      return;
    }

    final respLen = end - start + 1;
    req.response.statusCode =
        rangeHeader != null ? HttpStatus.partialContent : HttpStatus.ok;
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    req.response.headers.set(HttpHeaders.contentTypeHeader, mimeType);
    req.response.headers.set(HttpHeaders.contentLengthHeader, respLen);
    if (rangeHeader != null) {
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$totalLength');
    }

    int offset = start;
    while (offset <= end) {
      final chunkIdx = offset ~/ chunkSize;
      final chunkStart = chunkIdx * chunkSize;
      final chunkEnd = min(chunkStart + chunkSize - 1, totalLength - 1);
      final chunkFile = File(p.join(songDir.path, '$chunkIdx.bin'));

      List<int> data;
      if (await chunkFile.exists() && await chunkFile.length() == (chunkEnd - chunkStart + 1)) {
        data = await chunkFile.readAsBytes();
      } else {
        data = await _fetchChunkWithRetry(videoId, chunkStart, chunkEnd, ensureResolved, () {
          resolved = null;
          resolver.invalidate(videoId);
        });
        if (data.length == (chunkEnd - chunkStart + 1)) {
          await chunkFile.writeAsBytes(data, flush: true);
        }
      }

      final sliceStart = offset - chunkStart;
      final sliceEnd = min(data.length, end - chunkStart + 1);
      if (sliceStart < sliceEnd) {
        req.response.add(data.sublist(sliceStart, sliceEnd));
      }
      offset = chunkEnd + 1;
    }
    await req.response.close();
  }

  Future<List<int>> _fetchChunkWithRetry(
    String videoId,
    int start,
    int end,
    Future<ResolvedStream> Function() ensureResolved,
    void Function() onInvalidate,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final r = await ensureResolved();
      final client = HttpClient();
      try {
        final upReq = await client.getUrl(Uri.parse(r.url));
        r.headers.forEach(upReq.headers.set);
        upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
        final upResp = await upReq.close();
        if (upResp.statusCode == HttpStatus.forbidden || upResp.statusCode == HttpStatus.gone) {
          onInvalidate();
          if (attempt == 0) continue;
          throw HttpException('upstream status ${upResp.statusCode}');
        }
        if (upResp.statusCode != HttpStatus.ok && upResp.statusCode != HttpStatus.partialContent) {
          throw HttpException('upstream status ${upResp.statusCode}');
        }
        final bytes = <int>[];
        await for (final chunk in upResp) {
          bytes.addAll(chunk);
        }
        return bytes;
      } finally {
        client.close();
      }
    }
    throw HttpException('failed to fetch chunk $start-$end for $videoId');
  }

  static String _randomHexToken(int length) {
    final rng = Random.secure();
    const chars = '0123456789abcdef';
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
