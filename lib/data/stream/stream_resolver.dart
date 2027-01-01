import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/js_challenge.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/log_buffer.dart';
import '../innertube/auth_config.dart';
import '../innertube/innertube_client.dart';
import 'webview_ejs_solver.dart';

enum StreamQuality {
  auto,
  low,
  medium,
  high,
  max;

  static StreamQuality fromString(String value) => switch (value.toLowerCase()) {
        'low' => StreamQuality.low,
        'medium' => StreamQuality.medium,
        'high' => StreamQuality.high,
        'max' => StreamQuality.max,
        _ => StreamQuality.auto,
      };

  int get targetBitrateBps => switch (this) {
        StreamQuality.low => 56000,
        StreamQuality.medium => 85000,
        StreamQuality.high => 145000,
        StreamQuality.max => 320000,
        StreamQuality.auto => 145000,
      };

  int get level => switch (this) {
        StreamQuality.low => 1,
        StreamQuality.medium => 2,
        StreamQuality.high => 3,
        StreamQuality.max => 4,
        StreamQuality.auto => 0,
      };

  String get label => switch (this) {
        StreamQuality.auto => tr('Auto', 'Авто'),
        StreamQuality.low => tr('Data Saver', 'Экономия'),
        StreamQuality.medium => tr('Medium', 'Среднее'),
        StreamQuality.high => tr('High', 'Высокое'),
        StreamQuality.max => tr('Max', 'Максимум'),
      };

  String get detail => switch (this) {
        StreamQuality.auto => tr('Auto', 'Авто'),
        StreamQuality.low => tr('Data Saver (~56 kbps)', 'Экономия (~56 кбит/с)'),
        StreamQuality.medium => tr('Medium (~85 kbps)', 'Среднее (~85 кбит/с)'),
        StreamQuality.high => tr('High (~145 kbps)', 'Высокое (~145 кбит/с)'),
        StreamQuality.max => tr('Max (up to 256+ kbps)', 'Максимум (до 256+ кбит/с)'),
      };

  String get labelRu => label;

  String get detailRu => detail;
}

class ResolvedStream {
  final String videoId;
  final String url;
  final Map<String, String> headers;
  final int itag;
  final String mimeType;
  final int bitrate;
  final int contentLength;
  final double? loudnessDb;
  final DateTime expiresAt;

  const ResolvedStream({
    required this.videoId,
    required this.url,
    this.headers = const {},
    this.itag = 0,
    this.mimeType = '',
    this.bitrate = 0,
    this.contentLength = 0,
    this.loudnessDb,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 30)));
}

class _AuthYoutubeHttpClient extends YoutubeHttpClient {
  _AuthYoutubeHttpClient(this._authProvider);

  final AuthConfig Function() _authProvider;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final auth = _authProvider();
    if (auth.hasAuth &&
        (request.url.host.endsWith('youtube.com') || request.url.host.endsWith('googlevideo.com'))) {
      request.headers.putIfAbsent('Cookie', () => auth.cookieHeader);
      final origin = 'https://${request.url.host}';
      final authz = auth.authorizationHeader(origin);
      if (authz.isNotEmpty) {
        request.headers.putIfAbsent('Authorization', () => authz);
      }
    }
    return super.send(request);
  }
}

class StreamResolver {
  StreamResolver({
    required this.innertube,
    this.logs,
    this.maxCacheEntries = 32,
    String? cacheDir,
    this.qualityProvider,
    this.autoTierProvider,
    WebViewEjsSolver? jsSolver,
  }) : _jsSolver = jsSolver ??
            ((Platform.isWindows || Platform.isAndroid)
                ? WebViewEjsSolver(logs: logs, cacheDir: cacheDir)
                : null) {
    _yt = _createYoutubeExplode();
  }

  final InnertubeClient innertube;
  final LogBuffer? logs;
  final int maxCacheEntries;
  final StreamQuality Function()? qualityProvider;
  StreamQuality Function()? autoTierProvider;
  final WebViewEjsSolver? _jsSolver;

  final LinkedHashMap<String, ResolvedStream> _cache = LinkedHashMap();
  final Map<String, Future<ResolvedStream>> _inFlight = {};
  final Map<String, Set<int>> _blockedItags = {};
  HttpClient? _probeClient;
  late YoutubeExplode _yt;

  StreamQuality get effectiveQuality {
    final q = qualityProvider?.call() ?? StreamQuality.auto;
    if (q != StreamQuality.auto) return q;
    return autoTierProvider?.call() ?? StreamQuality.high;
  }

  static StreamQuality tierFromBitrate(int bitrateBps, {int itag = 0}) {
    switch (itag) {
      case 249:
      case 139:
      case 599:
      case 600:
        return StreamQuality.low;
      case 250:
      case 18:
        return StreamQuality.medium;
      case 251:
      case 140:
        return StreamQuality.high;
      case 141:
      case 774:
      case 256:
      case 258:
        return StreamQuality.max;
    }
    if (bitrateBps <= 68000) return StreamQuality.low;
    if (bitrateBps <= 110000) return StreamQuality.medium;
    if (bitrateBps <= 192000) return StreamQuality.high;
    return StreamQuality.max;
  }

  static int audioBitrateKbps(int bitrateBps, {int itag = 0}) {
    if (itag == 18 || bitrateBps <= 0) {
      return switch (itag) {
        249 => 50,
        139 => 48,
        250 => 70,
        18 => 96,
        140 => 128,
        251 => 160,
        141 => 256,
        774 => 256,
        _ => bitrateBps > 0 ? (bitrateBps / 1000).round() : 0,
      };
    }
    return (bitrateBps / 1000).round();
  }

  YoutubeExplode _createYoutubeExplode() {
    final client = _AuthYoutubeHttpClient(() => innertube.auth);
    return YoutubeExplode(httpClient: client, jsSolver: _jsSolver);
  }

  void invalidate(String videoId, {int? failedItag}) {
    _cache.remove(videoId);
    if (failedItag != null && failedItag > 0) {
      _blockedItags.putIfAbsent(videoId, () => <int>{}).add(failedItag);
    }
  }

  void clearCache() {
    _cache.clear();
    _blockedItags.clear();
    _yt.close();
    _yt = _createYoutubeExplode();
  }

  void attachEjsHost(
    String baseUrl,
    void Function(EjsRequestHandler handler) register,
  ) {
    _jsSolver?.attachHttpHost(baseUrl, register);
  }

  void warmup() {
    if (!innertube.auth.hasAuth || _jsSolver == null) return;
    unawaited(
      _jsSolver.warmup().catchError((Object e) {
        logs?.warn('background solver warmup failed: $e');
      }),
    );
  }

  void releaseIdleResources() {
    _jsSolver?.releaseIdleResources();
    _probeClient?.close(force: false);
    _probeClient = null;
  }

  void dispose() {
    _probeClient?.close(force: true);
    _probeClient = null;
    _yt.close();
    _jsSolver?.dispose();
  }

  Future<ResolvedStream> resolve(String videoId) {
    final cached = _cache[videoId];
    if (cached != null && !cached.isExpired) {
      return Future.value(cached);
    }
    final existing = _inFlight[videoId];
    if (existing != null) return existing;
    final future = _resolveUncached(videoId).whenComplete(() {
      _inFlight.remove(videoId);
    });
    _inFlight[videoId] = future;
    return future;
  }

  Future<ResolvedStream> _resolveUncached(String videoId) async {
    final targetTier = effectiveQuality;
    final blocked = _blockedItags[videoId] ?? const <int>{};

    String? playerUrl;
    int sts = 0;
    if (innertube.auth.hasAuth && _jsSolver != null) {
      try {
        final meta = await _jsSolver.ensurePlayerMetadata();
        playerUrl = meta.playerUrl;
        sts = meta.sts;
      } catch (e) {
        logs?.warn('ensurePlayerMetadata failed: $e');
      }
    }

    final clients = innertube.auth.hasAuth
        ? const [ClientContext.webRemix, ClientContext.androidVr, ClientContext.ios]
        : const [ClientContext.androidVr, ClientContext.ios, ClientContext.webRemix];

    String? lastError;
    for (final cc in clients) {
      try {
        final pr = await innertube.player(
          videoId,
          cc,
          sts: cc.clientName == 'WEB_REMIX' ? sts : 0,
        );
        if (!pr.isPlayable) {
          lastError = '${cc.clientName}: ${pr.status} ${pr.reason}';
          logs?.warn('innertube $lastError');
          continue;
        }
        final candidates = selectFormatCandidates(
          cc,
          pr.formats,
          pr.adaptiveFormats,
          targetQuality: targetTier,
          blockedItags: blocked,
        );
        if (candidates.isEmpty) {
          lastError = '${cc.clientName}: no audio formats';
          logs?.warn('innertube $lastError');
          continue;
        }
        final headers = <String, String>{
          'User-Agent': cc.userAgent,
          'Referer': cc.referer,
        };
        for (final format in candidates) {
          try {
            final streamUrl = await _resolveFormatUrl(format, cc, playerUrl);
            var contentLen = format.contentLength;
            if (contentLen <= 0) {
              contentLen = await _probeContentLength(streamUrl, headers);
            }
            final resolved = ResolvedStream(
              videoId: videoId,
              url: streamUrl,
              headers: headers,
              itag: format.itag,
              mimeType: format.mimeType,
              bitrate: format.averageBitrate > 0 ? format.averageBitrate : format.bitrate,
              contentLength: contentLen,
              loudnessDb: pr.loudnessDb,
              expiresAt: _parseExpiry(streamUrl, pr.expiresInSeconds),
            );
            _putCache(resolved);
            logs?.info(
              'stream resolved: $videoId client=${cc.clientName} itag=${format.itag} len=$contentLen',
            );
            return resolved;
          } catch (e) {
            lastError = '${cc.clientName} itag=${format.itag}: $e';
            logs?.warn('resolve format failed: $lastError');
          }
        }
      } catch (e) {
        lastError = '${cc.clientName}: $e';
        logs?.warn('innertube error: $lastError');
      }
    }

    // Fallback to authenticated youtube_explode_dart with our WebViewEjsSolver.
    try {
      final manifest = await _yt.videos.streamsClient.getManifest(videoId);
      StreamInfo? chosen;
      if (manifest.audioOnly.isNotEmpty) {
        final sorted = manifest.audioOnly.toList()
          ..sort((a, b) => switch (targetTier) {
                StreamQuality.low => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond),
                StreamQuality.max => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
                _ => (a.bitrate.bitsPerSecond - targetTier.targetBitrateBps)
                    .abs()
                    .compareTo((b.bitrate.bitsPerSecond - targetTier.targetBitrateBps).abs()),
              });
        chosen = sorted.first;
      } else if (manifest.muxed.isNotEmpty) {
        chosen = manifest.muxed.withHighestBitrate();
      }
      if (chosen != null) {
        final urlStr = chosen.url.toString();
        final resolved = ResolvedStream(
          videoId: videoId,
          url: urlStr,
          headers: const {'User-Agent': 'Mozilla/5.0'},
          itag: chosen.tag,
          mimeType: chosen.codec.mimeType,
          bitrate: chosen.bitrate.bitsPerSecond,
          contentLength: chosen.size.totalBytes,
          expiresAt: _parseExpiry(urlStr, 18000),
        );
        _putCache(resolved);
        logs?.info('stream resolved via youtube_explode_dart: $videoId itag=${chosen.tag}');
        return resolved;
      }
    } catch (e) {
      lastError = 'youtube_explode_dart: $e';
    }

    throw Exception(
      tr(
        'Could not resolve audio stream for $videoId (${lastError ?? "unknown error"})',
        'Не удалось получить аудиопоток для $videoId (${lastError ?? "unknown error"})',
      ),
    );
  }

  @visibleForTesting
  static List<AdaptiveFormat> selectFormatCandidates(
    ClientContext cc,
    List<AdaptiveFormat> progressive,
    List<AdaptiveFormat> adaptive, {
    StreamQuality targetQuality = StreamQuality.high,
    Set<int> blockedItags = const {},
  }) {
    bool hasSource(AdaptiveFormat f) => f.url.isNotEmpty || f.signatureCipher.isNotEmpty;
    final tier = targetQuality == StreamQuality.auto ? StreamQuality.high : targetQuality;

    final allProg = progressive.where(hasSource).toList();
    final filteredProg = blockedItags.isEmpty
        ? allProg
        : allProg.where((f) => !blockedItags.contains(f.itag)).toList();

    final allAudio = adaptive
        .where((f) => hasSource(f) && f.mimeType.toLowerCase().startsWith('audio/'))
        .toList();
    final filteredAudio = blockedItags.isEmpty
        ? allAudio
        : allAudio.where((f) => !blockedItags.contains(f.itag)).toList();

    final useFallback = filteredProg.isEmpty && filteredAudio.isEmpty;
    final prog = (useFallback ? allProg : filteredProg)
      ..sort((a, b) => (a.itag == 18 ? 0 : 1).compareTo(b.itag == 18 ? 0 : 1));
    final audio = (useFallback ? allAudio : filteredAudio)
      ..sort((a, b) {
        final ab = a.averageBitrate > 0 ? a.averageBitrate : a.bitrate;
        final bb = b.averageBitrate > 0 ? b.averageBitrate : b.bitrate;
        final aOpus = a.mimeType.toLowerCase().contains('opus') ? 0 : 1;
        final bOpus = b.mimeType.toLowerCase().contains('opus') ? 0 : 1;
        if (tier == StreamQuality.low) {
          final cmp = ab.compareTo(bb);
          return cmp != 0 ? cmp : aOpus.compareTo(bOpus);
        }
        if (tier == StreamQuality.max) {
          if (aOpus != bOpus) return aOpus.compareTo(bOpus);
          return bb.compareTo(ab);
        }
        final target = tier.targetBitrateBps;
        final ad = (ab - target).abs();
        final bd = (bb - target).abs();
        final cmp = ad.compareTo(bd);
        return cmp != 0 ? cmp : aOpus.compareTo(bOpus);
      });

    if (tier == StreamQuality.low || tier == StreamQuality.medium || tier == StreamQuality.max) {
      return [...audio, ...prog];
    }
    if (cc.clientName == 'WEB_REMIX') {
      // Avoid PO Token 403 cutoff past ~1 MB on web adaptive formats for default high tier.
      return [...prog, if (audio.isNotEmpty) audio.first];
    }
    return [if (audio.isNotEmpty) audio.first, ...prog];
  }

  Future<String> _resolveFormatUrl(
    AdaptiveFormat f,
    ClientContext cc,
    String? playerUrl,
  ) async {
    if (f.url.isNotEmpty) {
      if (_jsSolver != null && playerUrl != null && cc.clientName == 'WEB_REMIX') {
        final uri = Uri.tryParse(f.url);
        final nParam = uri?.queryParameters['n'];
        if (uri != null && nParam != null && nParam.isNotEmpty) {
          final solved = await _jsSolver.solveBulk(playerUrl, {
            JSChallengeType.n: [nParam],
          });
          final decodedN = solved[nParam];
          if (decodedN != null && decodedN.isNotEmpty) {
            final qp = Map<String, String>.from(uri.queryParameters)..['n'] = decodedN;
            return uri.replace(queryParameters: qp).toString();
          }
        }
      }
      return f.url;
    }

    if (f.signatureCipher.isEmpty) {
      throw Exception('format has neither url nor signatureCipher');
    }
    if (_jsSolver == null || playerUrl == null) {
      throw Exception('signatureCipher requires WebViewEjsSolver');
    }

    final cipherParams = Uri.splitQueryString(f.signatureCipher);
    final rawUrl = cipherParams['url'];
    final sig = cipherParams['s'];
    final sp = cipherParams['sp'] ?? 'sig';
    if (rawUrl == null || rawUrl.isEmpty || sig == null || sig.isEmpty) {
      throw Exception('invalid signatureCipher payload');
    }

    final uri = Uri.parse(rawUrl);
    final nParam = uri.queryParameters['n'];
    final requests = <JSChallengeType, List<String>>{
      JSChallengeType.sig: [sig],
      if (nParam != null && nParam.isNotEmpty) JSChallengeType.n: [nParam],
    };
    final solved = await _jsSolver.solveBulk(playerUrl, requests);
    final solvedSig = solved[sig];
    if (solvedSig == null || solvedSig.isEmpty) {
      throw Exception('failed to decipher signature');
    }

    final qp = Map<String, String>.from(uri.queryParameters)..[sp] = solvedSig;
    if (nParam != null && nParam.isNotEmpty) {
      final solvedN = solved[nParam];
      if (solvedN != null && solvedN.isNotEmpty) {
        qp['n'] = solvedN;
      }
    }
    return uri.replace(queryParameters: qp).toString();
  }

  Future<int> _probeContentLength(String streamUrl, Map<String, String> headers) async {
    final client = _probeClient ??= (HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 30));
    try {
      final req = await client.getUrl(Uri.parse(streamUrl)).timeout(const Duration(seconds: 6));
      headers.forEach(req.headers.set);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final resp = await req.close().timeout(const Duration(seconds: 6));
      await resp.drain<void>();
      final cr = resp.headers.value(HttpHeaders.contentRangeHeader);
      if (cr != null) {
        final slash = cr.lastIndexOf('/');
        if (slash >= 0) {
          return int.tryParse(cr.substring(slash + 1)) ?? 0;
        }
      }
    } catch (_) {}
    return 0;
  }

  void _putCache(ResolvedStream item) {
    _cache.remove(item.videoId);
    if (_cache.length >= maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[item.videoId] = item;
  }

  DateTime _parseExpiry(String rawUrl, int expiresInSeconds) {
    final uri = Uri.tryParse(rawUrl);
    final exp = uri?.queryParameters['expire'];
    if (exp != null) {
      final unix = int.tryParse(exp);
      if (unix != null && unix > 0) {
        return DateTime.fromMillisecondsSinceEpoch(unix * 1000);
      }
    }
    if (expiresInSeconds > 0) {
      return DateTime.now().add(Duration(seconds: expiresInSeconds));
    }
    return DateTime.now().add(const Duration(hours: 5));
  }
}
