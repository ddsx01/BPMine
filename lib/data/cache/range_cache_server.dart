import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/l10n/app_strings.dart';
import '../../core/log_buffer.dart';
import '../stream/stream_resolver.dart';
import '../stream/webview_ejs_solver.dart';

enum AudioCacheStatus { none, partial, complete }

class CachedTrackInfo {
  final AudioCacheStatus status;
  final StreamQuality? quality;
  final int bitrateBps;
  final int itag;
  final String mimeType;

  const CachedTrackInfo({
    this.status = AudioCacheStatus.none,
    this.quality,
    this.bitrateBps = 0,
    this.itag = 0,
    this.mimeType = '',
  });

  int get audioKbps => StreamResolver.audioBitrateKbps(bitrateBps, itag: itag);

  String get codecLabel {
    final lower = mimeType.toLowerCase();
    if (lower.contains('opus') || lower.contains('webm')) return 'Opus';
    if (lower.contains('mp4') || lower.contains('aac')) return 'AAC';
    return '';
  }

  @override
  bool operator ==(Object other) =>
      other is CachedTrackInfo &&
      other.status == status &&
      other.quality == quality &&
      other.bitrateBps == bitrateBps &&
      other.itag == itag &&
      other.mimeType == mimeType;

  @override
  int get hashCode => Object.hash(status, quality, bitrateBps, itag, mimeType);
}

/// Loopback HTTP Range-caching proxy server (256 KiB disk chunks, LRU eviction).
class RangeCacheServer extends ChangeNotifier {
  RangeCacheServer({
    required this.cacheDir,
    required this.resolver,
    this.maxBytes = 2 * 1024 * 1024 * 1024,
    this.chunkSize = 256 * 1024,
    this.enableReadAhead = true,
    this.logs,
  }) : _token = _randomHexToken(24);

  final String cacheDir;
  final StreamResolver resolver;
  final int chunkSize;
  final bool enableReadAhead;
  final LogBuffer? logs;
  final String _token;

  int maxBytes;
  HttpServer? _server;
  HttpClient? _httpClient;
  EjsRequestHandler? ejsHandler;
  final Map<String, CachedTrackInfo> _cacheInfo = {};
  final Map<String, ({int contentLength, String mimeType, int itag, int bitrate, StreamQuality? quality})>
      _metaCache = {};
  final Map<String, Set<int>> _cachedChunks = {};
  final LinkedHashMap<String, Uint8List> _hotChunks = LinkedHashMap();
  static final int _maxHotChunkBytes =
      (Platform.isAndroid || Platform.isIOS) ? 4 * 1024 * 1024 : 8 * 1024 * 1024;
  int _hotChunkBytes = 0;

  void trimMemory() {
    _hotChunks.clear();
    _hotChunkBytes = 0;
  }
  int _cachedTotalBytes = 0;
  bool _indexReady = false;
  final Map<String, Future<Uint8List?>> _inFlightChunks = {};

  Uint8List? _getHotChunk(String key) {
    final data = _hotChunks.remove(key);
    if (data != null) {
      _hotChunks[key] = data;
    }
    return data;
  }

  void _putHotChunk(String key, Uint8List data) {
    if (data.length > _maxHotChunkBytes) return;
    final old = _hotChunks.remove(key);
    if (old != null) _hotChunkBytes -= old.length;
    while (_hotChunkBytes + data.length > _maxHotChunkBytes && _hotChunks.isNotEmpty) {
      final firstKey = _hotChunks.keys.first;
      final removed = _hotChunks.remove(firstKey);
      if (removed != null) _hotChunkBytes -= removed.length;
    }
    _hotChunks[key] = data;
    _hotChunkBytes += data.length;
  }

  void _evictHotChunksForSong(String videoId) {
    final prefix = '$videoId:';
    _hotChunks.removeWhere((k, v) {
      if (k.startsWith(prefix)) {
        _hotChunkBytes -= v.length;
        return true;
      }
      return false;
    });
  }
  final Set<String> _activeReadAhead = {};
  double _ewmaBytesPerSec = 0;
  int _sampleCount = 0;
  int _recentStalls = 0;
  DateTime _lastStallAt = DateTime.fromMillisecondsSinceEpoch(0);
  StreamQuality _autoSelectedTier = StreamQuality.high;
  DateTime _lastThroughputNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _prefetchGen = 0;
  DateTime _lastEvictionCheck = DateTime.fromMillisecondsSinceEpoch(0);

  double get estimatedBytesPerSec => _ewmaBytesPerSec;
  bool get hasNetworkSample => _sampleCount > 0;
  int get recentStalls => _recentStalls;
  StreamQuality get autoSelectedTier => _autoSelectedTier;
  bool get isSlowNetwork =>
      _autoSelectedTier == StreamQuality.low || _autoSelectedTier == StreamQuality.medium;

  String get formattedThroughput {
    if (_ewmaBytesPerSec <= 0) return '—';
    if (_ewmaBytesPerSec < 1024 * 1024) {
      return '${(_ewmaBytesPerSec / 1024).round()} ${tr('KB/s', 'КБ/с')}';
    }
    return '${(_ewmaBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} ${tr('MB/s', 'МБ/с')}';
  }

  @visibleForTesting
  static StreamQuality computeAutoTier(double bytesPerSec, {int recentStalls = 0}) {
    if (recentStalls >= 2) return StreamQuality.low;
    if (bytesPerSec <= 0) {
      return recentStalls == 1 ? StreamQuality.medium : StreamQuality.high;
    }
    StreamQuality base;
    if (bytesPerSec < 45 * 1024) {
      base = StreamQuality.low;
    } else if (bytesPerSec < 120 * 1024) {
      base = StreamQuality.medium;
    } else if (bytesPerSec < 380 * 1024) {
      base = StreamQuality.high;
    } else {
      base = StreamQuality.max;
    }
    if (recentStalls == 1) {
      return switch (base) {
        StreamQuality.max => StreamQuality.high,
        StreamQuality.high => StreamQuality.medium,
        _ => StreamQuality.low,
      };
    }
    return base;
  }

  void _recordThroughput(int bytes, int elapsedMs) {
    if (elapsedMs < 30 || bytes < 4096) return;
    final sample = bytes / (elapsedMs / 1000.0);
    _sampleCount++;
    if (_ewmaBytesPerSec <= 0) {
      _ewmaBytesPerSec = sample;
    } else {
      final alpha = sample < _ewmaBytesPerSec ? 0.45 : 0.25;
      _ewmaBytesPerSec = _ewmaBytesPerSec * (1.0 - alpha) + sample * alpha;
    }
    final now = DateTime.now();
    if (_recentStalls > 0 && now.difference(_lastStallAt).inSeconds >= 45) {
      _recentStalls = 0;
    }
    final nextTier = computeAutoTier(_ewmaBytesPerSec, recentStalls: _recentStalls);
    final tierChanged = nextTier != _autoSelectedTier;
    _autoSelectedTier = nextTier;
    if (tierChanged || now.difference(_lastThroughputNotifyAt).inMilliseconds >= 1500) {
      _lastThroughputNotifyAt = now;
      notifyListeners();
    }
  }

  void _recordStall() {
    _lastStallAt = DateTime.now();
    _recentStalls = min(_recentStalls + 1, 3);
    final nextTier = computeAutoTier(_ewmaBytesPerSec, recentStalls: _recentStalls);
    final changed = nextTier != _autoSelectedTier;
    _autoSelectedTier = nextTier;
    if (changed) {
      _lastThroughputNotifyAt = _lastStallAt;
      notifyListeners();
    }
  }

  CachedTrackInfo infoOf(String videoId) =>
      _cacheInfo[videoId] ?? const CachedTrackInfo();

  AudioCacheStatus statusOf(String videoId) => infoOf(videoId).status;

  bool isCached(String videoId) => statusOf(videoId) == AudioCacheStatus.complete;

  bool hasCachedData(String videoId) => statusOf(videoId) != AudioCacheStatus.none;

  int get cachedTrackCount =>
      _cacheInfo.values.where((s) => s.status == AudioCacheStatus.complete).length;

  HttpClient get _client => _httpClient ??= (HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30)
    ..maxConnectionsPerHost = 6);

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
    await refreshCacheIndex();
    logs?.info('range cache proxy started on 127.0.0.1:${_server!.port}');
  }

  Future<void> stop() async {
    _httpClient?.close(force: true);
    _httpClient = null;
    await _server?.close(force: true);
    _server = null;
  }

  /// Sums the total size in bytes of all cached audio chunk files on disk (O(1) after index init).
  Future<int> computeCacheBytes() async {
    if (_indexReady) return _cachedTotalBytes;
    final chunksRoot = Directory(p.join(cacheDir, 'chunks'));
    if (!await chunksRoot.exists()) return 0;
    int total = 0;
    try {
      await for (final entity in chunksRoot.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  /// Rebuilds the in-memory cache status index from disk in a single pass.
  Future<void> refreshCacheIndex() async {
    final chunksRoot = Directory(p.join(cacheDir, 'chunks'));
    final nextInfo = <String, CachedTrackInfo>{};
    final nextMeta =
        <String, ({int contentLength, String mimeType, int itag, int bitrate, StreamQuality? quality})>{};
    final nextChunks = <String, Set<int>>{};
    int totalBytes = 0;

    if (await chunksRoot.exists()) {
      try {
        await for (final entity in chunksRoot.list(followLinks: false)) {
          if (entity is Directory) {
            final videoId = p.basename(entity.path);
            final scanned = await _inspectSongCache(entity);
            totalBytes += scanned.bytes;
            if (scanned.meta != null) nextMeta[videoId] = scanned.meta!;
            if (scanned.chunks.isNotEmpty) nextChunks[videoId] = scanned.chunks;
            if (scanned.info.status != AudioCacheStatus.none) {
              nextInfo[videoId] = scanned.info;
            }
          }
        }
      } catch (_) {}
    }
    _cacheInfo
      ..clear()
      ..addAll(nextInfo);
    _metaCache
      ..clear()
      ..addAll(nextMeta);
    _cachedChunks
      ..clear()
      ..addAll(nextChunks);
    _cachedTotalBytes = totalBytes;
    _indexReady = true;
    notifyListeners();
  }

  Future<
      ({
        CachedTrackInfo info,
        ({int contentLength, String mimeType, int itag, int bitrate, StreamQuality? quality})? meta,
        Set<int> chunks,
        int bytes,
      })> _inspectSongCache(Directory songDir, {int totalLength = 0}) async {
    int len = totalLength;
    int itag = 0;
    int bitrate = 0;
    String mimeType = '';
    StreamQuality? quality;
    int dirBytes = 0;
    final metaFile = File(p.join(songDir.path, 'meta.json'));
    ({int contentLength, String mimeType, int itag, int bitrate, StreamQuality? quality})?
        metaRecord;
    if (await metaFile.exists()) {
      try {
        dirBytes += await metaFile.length();
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        if (len <= 0) {
          len = (meta['contentLength'] as num?)?.toInt() ?? 0;
        }
        itag = (meta['itag'] as num?)?.toInt() ?? 0;
        bitrate = (meta['bitrate'] as num?)?.toInt() ?? 0;
        mimeType = (meta['mimeType'] as String?) ?? '';
        final rawQ = meta['quality'] as String?;
        if (rawQ != null && rawQ.isNotEmpty) {
          final parsed = StreamQuality.fromString(rawQ);
          if (parsed != StreamQuality.auto) quality = parsed;
        }
        if (quality == null && (itag > 0 || bitrate > 0)) {
          quality = StreamResolver.tierFromBitrate(bitrate, itag: itag);
        }
        metaRecord = (
          contentLength: len,
          mimeType: mimeType,
          itag: itag,
          bitrate: bitrate,
          quality: quality,
        );
      } catch (_) {}
    }

    final validChunks = <int>{};
    try {
      await for (final entity in songDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.endsWith('.bin')) continue;
        final idxStr = name.substring(0, name.length - 4);
        final idx = int.tryParse(idxStr);
        if (idx == null || idx < 0) continue;
        final actualLen = await entity.length();
        if (actualLen <= 0) continue;
        dirBytes += actualLen;
        if (len > 0) {
          final chunkStart = idx * chunkSize;
          final expectedLen = min(chunkStart + chunkSize, len) - chunkStart;
          if (expectedLen > 0 && actualLen == expectedLen) {
            validChunks.add(idx);
          }
        } else {
          validChunks.add(idx);
        }
      }
    } catch (_) {}
    if (validChunks.isEmpty) {
      return (info: const CachedTrackInfo(), meta: metaRecord, chunks: validChunks, bytes: dirBytes);
    }
    var status = AudioCacheStatus.partial;
    if (len > 0) {
      final expectedChunks = (len + chunkSize - 1) ~/ chunkSize;
      if (validChunks.length >= expectedChunks) {
        status = AudioCacheStatus.complete;
      }
    }
    return (
      info: CachedTrackInfo(
        status: status,
        quality: quality,
        bitrateBps: bitrate,
        itag: itag,
        mimeType: mimeType,
      ),
      meta: metaRecord,
      chunks: validChunks,
      bytes: dirBytes,
    );
  }

  /// Updates the in-memory cache status index in O(1) after writing [chunkIdx].
  void _recordCachedChunk(String videoId, int chunkIdx, int byteLen, int totalLength) {
    final set = _cachedChunks.putIfAbsent(videoId, () => <int>{});
    if (set.add(chunkIdx)) {
      _cachedTotalBytes += byteLen;
    }
    final meta = _metaCache[videoId];
    final len = totalLength > 0 ? totalLength : (meta?.contentLength ?? 0);
    var status = AudioCacheStatus.partial;
    if (len > 0) {
      final expectedChunks = (len + chunkSize - 1) ~/ chunkSize;
      if (set.length >= expectedChunks) {
        status = AudioCacheStatus.complete;
      }
    }
    final next = CachedTrackInfo(
      status: status,
      quality: meta?.quality,
      bitrateBps: meta?.bitrate ?? 0,
      itag: meta?.itag ?? 0,
      mimeType: meta?.mimeType ?? '',
    );
    final prev = _cacheInfo[videoId] ?? const CachedTrackInfo();
    if (next != prev) {
      _cacheInfo[videoId] = next;
      notifyListeners();
    }
  }

  /// Deletes all cached audio chunks from disk and clears the in-memory stream URL cache.
  Future<void> clearAudioCache() async {
    final chunksRoot = Directory(p.join(cacheDir, 'chunks'));
    if (await chunksRoot.exists()) {
      try {
        await chunksRoot.delete(recursive: true);
      } catch (_) {}
    }
    await chunksRoot.create(recursive: true);
    resolver.clearCache();
    _cacheInfo.clear();
    _metaCache.clear();
    _cachedChunks.clear();
    _hotChunks.clear();
    _hotChunkBytes = 0;
    _cachedTotalBytes = 0;
    notifyListeners();
    logs?.info('cleared audio disk cache');
  }

  Future<void> _handleRequest(HttpRequest req) async {
    bool headersSent = false;
    try {
      final segs = req.uri.pathSegments;
      if (segs.length == 3 && segs[0] == _token && segs[1] == 'stream') {
        await _serveStream(req, segs[2], () => headersSent = true);
        return;
      }
      if (segs.length >= 3 && segs[0] == _token && segs[1] == 'ejs' && ejsHandler != null) {
        await ejsHandler!(req, segs.sublist(2));
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      if (headersSent) {
        try {
          await req.response.close();
        } catch (_) {}
        return;
      }
      logs?.error('range cache proxy error: $e');
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveStream(
    HttpRequest req,
    String videoId,
    void Function() onHeadersSent,
  ) async {
    final songDir = Directory(p.join(cacheDir, 'chunks', videoId));
    if (!await songDir.exists()) {
      await songDir.create(recursive: true);
    }
    final metaFile = File(p.join(songDir.path, 'meta.json'));

    int totalLength = 0;
    String mimeType = 'audio/mp4';
    final cachedMeta = _metaCache[videoId];
    if (cachedMeta != null && cachedMeta.contentLength > 0) {
      totalLength = cachedMeta.contentLength;
      if (cachedMeta.mimeType.isNotEmpty) mimeType = cachedMeta.mimeType;
    } else if (await metaFile.exists()) {
      try {
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        totalLength = (meta['contentLength'] as num?)?.toInt() ?? 0;
        mimeType = (meta['mimeType'] as String?) ?? mimeType;
        final itag = (meta['itag'] as num?)?.toInt() ?? 0;
        final bitrate = (meta['bitrate'] as num?)?.toInt() ?? 0;
        final rawQ = meta['quality'] as String?;
        StreamQuality? quality;
        if (rawQ != null && rawQ.isNotEmpty) {
          final parsed = StreamQuality.fromString(rawQ);
          if (parsed != StreamQuality.auto) quality = parsed;
        }
        quality ??= (itag > 0 || bitrate > 0)
            ? StreamResolver.tierFromBitrate(bitrate, itag: itag)
            : null;
        _metaCache[videoId] = (
          contentLength: totalLength,
          mimeType: mimeType,
          itag: itag,
          bitrate: bitrate,
          quality: quality,
        );
      } catch (_) {}
    }

    ResolvedStream? resolved;
    Future<ResolvedStream> ensureResolved() async {
      resolved ??= await resolver.resolve(videoId);
      if (totalLength <= 0 && resolved!.contentLength > 0) {
        totalLength = resolved!.contentLength;
        mimeType = resolved!.mimeType.isNotEmpty ? resolved!.mimeType.split(';').first : mimeType;
        final quality = StreamResolver.tierFromBitrate(resolved!.bitrate, itag: resolved!.itag);
        _metaCache[videoId] = (
          contentLength: totalLength,
          mimeType: mimeType,
          itag: resolved!.itag,
          bitrate: resolved!.bitrate,
          quality: quality,
        );
        await metaFile.writeAsString(
          jsonEncode({
            'contentLength': totalLength,
            'mimeType': mimeType,
            'itag': resolved!.itag,
            'bitrate': resolved!.bitrate,
            'quality': quality.name,
          }),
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
    req.response.bufferOutput = false;
    await req.response.flush();
    onHeadersSent();

    int offset = start;
    while (offset <= end) {
      final chunkIdx = offset ~/ chunkSize;
      final chunkStart = chunkIdx * chunkSize;
      final chunkEnd = min(chunkStart + chunkSize - 1, totalLength - 1);
      final expectedLen = chunkEnd - chunkStart + 1;
      final chunkFile = File(p.join(songDir.path, '$chunkIdx.bin'));
      final sliceStart = offset - chunkStart;
      final sliceEnd = min(expectedLen, end - chunkStart + 1);

      final hotKey = '$videoId:$chunkIdx';
      final hot = _getHotChunk(hotKey);
      if (hot != null && hot.length == expectedLen) {
        if (sliceStart < sliceEnd && sliceEnd <= hot.length) {
          req.response.add(hot.sublist(sliceStart, sliceEnd));
        }
      } else if (await chunkFile.exists() && await chunkFile.length() == expectedLen) {
        final data = await chunkFile.readAsBytes();
        _putHotChunk(hotKey, data);
        if (sliceStart < sliceEnd && sliceEnd <= data.length) {
          req.response.add(data.sublist(sliceStart, sliceEnd));
        }
      } else {
        final key = '$videoId:$chunkIdx';
        final inFlight = _inFlightChunks[key];
        if (inFlight != null) {
          final data = await inFlight;
          if (data != null && sliceStart < sliceEnd && sliceEnd <= data.length) {
            try {
              req.response.add(data.sublist(sliceStart, sliceEnd));
              await req.response.flush();
            } catch (_) {
              return;
            }
          }
        } else {
          final clientDisconnected = await _streamChunkWithRetry(
            videoId: videoId,
            chunkIdx: chunkIdx,
            totalLength: totalLength,
            chunkStart: chunkStart,
            chunkEnd: chunkEnd,
            expectedLen: expectedLen,
            sliceStart: sliceStart,
            sliceEnd: sliceEnd,
            chunkFile: chunkFile,
            response: req.response,
            ensureResolved: ensureResolved,
            onInvalidate: (failedItag) {
              resolved = null;
              resolver.invalidate(videoId, failedItag: failedItag);
            },
          );
          if (clientDisconnected) return;
        }
      }

      if (enableReadAhead) {
        final nextIdx = chunkIdx + 1;
        final totalChunks = (totalLength + chunkSize - 1) ~/ chunkSize;
        if (nextIdx < totalChunks) {
          _scheduleReadAhead(videoId, nextIdx, totalLength, songDir);
        }
      }
      offset = chunkEnd + 1;
    }
    await req.response.close();
  }

  /// Prefetches chunk 0 of [videoId] into disk cache so track switches start instantly.
  Future<void> prefetchTrack(String videoId) async {
    if (videoId.isEmpty || isCached(videoId)) return;
    final myGen = ++_prefetchGen;
    final songDir = Directory(p.join(cacheDir, 'chunks', videoId));
    final chunk0 = File(p.join(songDir.path, '0.bin'));
    final metaFile = File(p.join(songDir.path, 'meta.json'));
    if (await chunk0.exists() && await metaFile.exists()) return;
    try {
      final r = await resolver.resolve(videoId);
      if (myGen != _prefetchGen || r.contentLength <= 0) return;
      if (!await songDir.exists()) await songDir.create(recursive: true);
      final mime = r.mimeType.isNotEmpty ? r.mimeType.split(';').first : 'audio/mp4';
      final quality = StreamResolver.tierFromBitrate(r.bitrate, itag: r.itag);
      _metaCache[videoId] = (
        contentLength: r.contentLength,
        mimeType: mime,
        itag: r.itag,
        bitrate: r.bitrate,
        quality: quality,
      );
      await metaFile.writeAsString(
        jsonEncode({
          'contentLength': r.contentLength,
          'mimeType': mime,
          'itag': r.itag,
          'bitrate': r.bitrate,
          'quality': quality.name,
        }),
      );
      await _downloadChunkToDisk(videoId, 0, r.contentLength, songDir, initialResolved: r);
    } catch (_) {}
  }

  void _scheduleReadAhead(String videoId, int chunkIdx, int totalLength, Directory songDir) {
    final key = '$videoId:$chunkIdx';
    if (_activeReadAhead.contains(videoId) || _inFlightChunks.containsKey(key)) return;
    final chunkFile = File(p.join(songDir.path, '$chunkIdx.bin'));
    if (chunkFile.existsSync()) return;
    _activeReadAhead.add(videoId);
    unawaited(
      _downloadChunkToDisk(videoId, chunkIdx, totalLength, songDir).whenComplete(() {
        _activeReadAhead.remove(videoId);
      }),
    );
  }

  Future<Uint8List?> _downloadChunkToDisk(
    String videoId,
    int chunkIdx,
    int totalLength,
    Directory songDir, {
    ResolvedStream? initialResolved,
  }) {
    final key = '$videoId:$chunkIdx';
    final existing = _inFlightChunks[key];
    if (existing != null) return existing;
    final future = _fetchChunkToDisk(
      videoId,
      chunkIdx,
      totalLength,
      songDir,
      initialResolved: initialResolved,
    ).whenComplete(() {
      _inFlightChunks.remove(key);
    });
    _inFlightChunks[key] = future;
    return future;
  }

  Future<Uint8List?> _fetchChunkToDisk(
    String videoId,
    int chunkIdx,
    int totalLength,
    Directory songDir, {
    ResolvedStream? initialResolved,
  }) async {
    final chunkStart = chunkIdx * chunkSize;
    final chunkEnd = min(chunkStart + chunkSize - 1, totalLength - 1);
    final expectedLen = chunkEnd - chunkStart + 1;
    final chunkFile = File(p.join(songDir.path, '$chunkIdx.bin'));
    ResolvedStream? resolved = initialResolved;

    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final r = resolved ??= await resolver.resolve(videoId);
        final sw = Stopwatch()..start();
        final upReq = await _client.getUrl(Uri.parse(r.url)).timeout(const Duration(seconds: 10));
        r.headers.forEach(upReq.headers.set);
        upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$chunkStart-$chunkEnd');
        final upResp = await upReq.close().timeout(const Duration(seconds: 12));
        if (upResp.statusCode == HttpStatus.forbidden || upResp.statusCode == HttpStatus.gone) {
          await upResp.drain<void>();
          resolver.invalidate(videoId, failedItag: r.itag);
          resolved = null;
          if (attempt < 2) continue;
          return null;
        }
        if (upResp.statusCode != HttpStatus.ok && upResp.statusCode != HttpStatus.partialContent) {
          await upResp.drain<void>();
          return null;
        }
        final builder = BytesBuilder(copy: false);
        await for (final block in upResp.timeout(const Duration(seconds: 15))) {
          builder.add(block);
        }
        sw.stop();
        final full = builder.takeBytes();
        _recordThroughput(full.length, sw.elapsedMilliseconds);
        if (full.length == expectedLen) {
          await _saveChunkAtomic(videoId, chunkIdx, chunkFile, full, totalLength);
          return full;
        }
      } catch (_) {
        _recordStall();
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 250 * (1 << attempt)));
        }
      }
    }
    return null;
  }

  Future<void> _saveChunkAtomic(
    String videoId,
    int chunkIdx,
    File chunkFile,
    Uint8List full,
    int totalLength,
  ) async {
    _putHotChunk('$videoId:$chunkIdx', full);
    final tmpFile = File('${chunkFile.path}.${_randomHexToken(6)}.tmp');
    try {
      await tmpFile.writeAsBytes(full, flush: false);
      await tmpFile.rename(chunkFile.path);
      _recordCachedChunk(videoId, chunkIdx, full.length, totalLength);
      unawaited(_evictIfNeeded(keepVideoId: videoId));
    } catch (_) {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {}
    }
  }

  Future<void> _evictIfNeeded({String? keepVideoId}) async {
    if (maxBytes <= 0) return;
    final now = DateTime.now();
    if (now.difference(_lastEvictionCheck) < const Duration(seconds: 60)) return;
    _lastEvictionCheck = now;
    try {
      final chunksRoot = Directory(p.join(cacheDir, 'chunks'));
      if (!await chunksRoot.exists()) return;
      final dirs = <({Directory dir, String id, int bytes, DateTime mtime})>[];
      int total = 0;
      await for (final entity in chunksRoot.list(followLinks: false)) {
        if (entity is! Directory) continue;
        int size = 0;
        DateTime mtime = DateTime.fromMillisecondsSinceEpoch(0);
        await for (final f in entity.list(followLinks: false)) {
          if (f is! File) continue;
          try {
            final st = await f.stat();
            size += st.size;
            if (st.modified.isAfter(mtime)) mtime = st.modified;
          } catch (_) {}
        }
        total += size;
        dirs.add((dir: entity, id: p.basename(entity.path), bytes: size, mtime: mtime));
      }
      if (total <= maxBytes) return;
      dirs.sort((a, b) => a.mtime.compareTo(b.mtime));
      for (final item in dirs) {
        if (total <= maxBytes) break;
        if (item.id == keepVideoId) continue;
        try {
          await item.dir.delete(recursive: true);
          _cacheInfo.remove(item.id);
          _metaCache.remove(item.id);
          _cachedChunks.remove(item.id);
          _evictHotChunksForSong(item.id);
          total -= item.bytes;
          _cachedTotalBytes = max(0, _cachedTotalBytes - item.bytes);
        } catch (_) {}
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> _streamChunkWithRetry({
    required String videoId,
    required int chunkIdx,
    required int totalLength,
    required int chunkStart,
    required int chunkEnd,
    required int expectedLen,
    required int sliceStart,
    required int sliceEnd,
    required File chunkFile,
    required HttpResponse response,
    required Future<ResolvedStream> Function() ensureResolved,
    required void Function(int? failedItag) onInvalidate,
  }) async {
    final key = '$videoId:$chunkIdx';
    final completer = Completer<Uint8List?>();
    _inFlightChunks[key] = completer.future;
    const backoffsMs = [250, 600, 1400];

    try {
      for (var attempt = 0; attempt < 4; attempt++) {
        bool sentAnyByte = false;
        try {
          final r = await ensureResolved();
          final sw = Stopwatch()..start();
          final upReq = await _client.getUrl(Uri.parse(r.url)).timeout(const Duration(seconds: 10));
          r.headers.forEach(upReq.headers.set);
          upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$chunkStart-$chunkEnd');
          final upResp = await upReq.close().timeout(const Duration(seconds: 12));
          if (upResp.statusCode == HttpStatus.forbidden || upResp.statusCode == HttpStatus.gone) {
            await upResp.drain<void>();
            onInvalidate(r.itag);
            if (attempt < 3) continue;
            throw HttpException('upstream status ${upResp.statusCode}');
          }
          if (upResp.statusCode != HttpStatus.ok && upResp.statusCode != HttpStatus.partialContent) {
            await upResp.drain<void>();
            throw HttpException('upstream status ${upResp.statusCode}');
          }

          final builder = BytesBuilder(copy: false);
          int chunkPos = 0;
          bool disconnected = false;
          await for (final block in upResp.timeout(const Duration(seconds: 15))) {
            builder.add(block);
            if (!disconnected) {
              final blockStart = chunkPos;
              final blockEnd = chunkPos + block.length;
              final outStart = max(sliceStart, blockStart);
              final outEnd = min(sliceEnd, blockEnd);
              if (outStart < outEnd) {
                try {
                  response.add(block.sublist(outStart - blockStart, outEnd - blockStart));
                  await response.flush();
                  sentAnyByte = true;
                } catch (_) {
                  disconnected = true;
                }
              }
            }
            chunkPos += block.length;
          }

          sw.stop();
          final full = builder.takeBytes();
          _recordThroughput(full.length, sw.elapsedMilliseconds);
          if (full.length == expectedLen) {
            await _saveChunkAtomic(videoId, chunkIdx, chunkFile, full, totalLength);
            if (!completer.isCompleted) completer.complete(full);
          } else if (!completer.isCompleted) {
            completer.complete(null);
          }
          return disconnected;
        } catch (e) {
          _recordStall();
          if (sentAnyByte || attempt >= 3) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: backoffsMs[attempt]));
        }
      }
      throw HttpException('failed to fetch chunk $chunkStart-$chunkEnd for $videoId');
    } finally {
      if (!completer.isCompleted) completer.complete(null);
      _inFlightChunks.remove(key);
    }
  }

  static String _randomHexToken(int length) {
    final rng = Random.secure();
    const chars = '0123456789abcdef';
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
