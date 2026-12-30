import 'package:dio/dio.dart';

import 'auth_config.dart';

class TrackItem {
  final String id;
  final String title;
  final String artists;
  final int durationMs;
  final String thumbnailUrl;
  final bool isLocal;
  final String localPath;
  final bool explicit;

  const TrackItem({
    required this.id,
    required this.title,
    this.artists = '',
    this.durationMs = 0,
    this.thumbnailUrl = '',
    this.isLocal = false,
    this.localPath = '',
    this.explicit = false,
  });

  TrackItem copyWith({
    String? id,
    String? title,
    String? artists,
    int? durationMs,
    String? thumbnailUrl,
    bool? isLocal,
    String? localPath,
    bool? explicit,
  }) {
    return TrackItem(
      id: id ?? this.id,
      title: title ?? this.title,
      artists: artists ?? this.artists,
      durationMs: durationMs ?? this.durationMs,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      isLocal: isLocal ?? this.isLocal,
      localPath: localPath ?? this.localPath,
      explicit: explicit ?? this.explicit,
    );
  }
}

class ClientContext {
  final String clientName;
  final String clientVersion;
  final String clientId;
  final String userAgent;
  final String origin;
  final String referer;
  final String baseUrl;
  final String? deviceModel;
  final String? osName;
  final String? osVersion;

  const ClientContext({
    required this.clientName,
    required this.clientVersion,
    required this.clientId,
    required this.userAgent,
    this.origin = 'https://music.youtube.com',
    this.referer = 'https://music.youtube.com/',
    this.baseUrl = 'https://music.youtube.com/youtubei/v1',
    this.deviceModel,
    this.osName,
    this.osVersion,
  });

  Map<String, dynamic> toPayload({String? visitorData, int sts = 0}) {
    final client = <String, dynamic>{
      'clientName': clientName,
      'clientVersion': clientVersion,
      'hl': 'en',
      'gl': 'US',
      if (visitorData != null && visitorData.isNotEmpty) 'visitorData': visitorData,
      if (deviceModel != null) 'deviceModel': deviceModel,
      if (osName != null) 'osName': osName,
      if (osVersion != null) 'osVersion': osVersion,
    };
    return {
      'context': {
        'client': client,
        'user': const {'lockedSafetyMode': false},
      },
      if (sts > 0)
        'playbackContext': {
          'contentPlaybackContext': {'signatureTimestamp': sts},
        },
    };
  }

  static const webRemix = ClientContext(
    clientName: 'WEB_REMIX',
    clientVersion: '1.20250101.01.00',
    clientId: '67',
    userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    origin: 'https://music.youtube.com',
    referer: 'https://music.youtube.com/',
    baseUrl: 'https://music.youtube.com/youtubei/v1',
  );

  static const androidVr = ClientContext(
    clientName: 'ANDROID_VR',
    clientVersion: '1.60.19',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    origin: 'https://www.youtube.com',
    referer: 'https://www.youtube.com/',
    baseUrl: 'https://www.youtube.com/youtubei/v1',
    deviceModel: 'Quest 3',
    osName: 'Android',
    osVersion: '12L',
  );

  static const ios = ClientContext(
    clientName: 'IOS',
    clientVersion: '19.45.4',
    clientId: '5',
    userAgent: 'com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)',
    origin: 'https://www.youtube.com',
    referer: 'https://www.youtube.com/',
    baseUrl: 'https://www.youtube.com/youtubei/v1',
    deviceModel: 'iPhone16,2',
    osName: 'iOS',
    osVersion: '18.1.0.22B83',
  );
}

class AdaptiveFormat {
  final int itag;
  final String url;
  final String signatureCipher;
  final String mimeType;
  final int bitrate;
  final int averageBitrate;
  final int contentLength;

  const AdaptiveFormat({
    required this.itag,
    required this.url,
    required this.signatureCipher,
    required this.mimeType,
    required this.bitrate,
    required this.averageBitrate,
    required this.contentLength,
  });

  factory AdaptiveFormat.fromJson(Map<String, dynamic> j) {
    return AdaptiveFormat(
      itag: (j['itag'] as num?)?.toInt() ?? 0,
      url: (j['url'] as String?) ?? '',
      signatureCipher: (j['signatureCipher'] as String?) ?? (j['cipher'] as String?) ?? '',
      mimeType: (j['mimeType'] as String?) ?? '',
      bitrate: (j['bitrate'] as num?)?.toInt() ?? 0,
      averageBitrate: (j['averageBitrate'] as num?)?.toInt() ?? 0,
      contentLength: int.tryParse((j['contentLength'] ?? '0').toString()) ?? 0,
    );
  }
}

class PlayerResponse {
  final String status;
  final String reason;
  final List<AdaptiveFormat> formats;
  final List<AdaptiveFormat> adaptiveFormats;
  final int expiresInSeconds;
  final double? loudnessDb;

  const PlayerResponse({
    required this.status,
    required this.reason,
    required this.formats,
    required this.adaptiveFormats,
    required this.expiresInSeconds,
    this.loudnessDb,
  });

  bool get isPlayable => status == 'OK';

  factory PlayerResponse.fromJson(Map<String, dynamic> j) {
    final playability = (j['playabilityStatus'] as Map<String, dynamic>?) ?? const {};
    final streaming = (j['streamingData'] as Map<String, dynamic>?) ?? const {};
    final audioCfg =
        ((j['playerConfig'] as Map<String, dynamic>?)?['audioConfig'] as Map<String, dynamic>?) ??
            const {};
    final rawFormats = (streaming['formats'] as List?) ?? const [];
    final rawAdaptive = (streaming['adaptiveFormats'] as List?) ?? const [];

    return PlayerResponse(
      status: (playability['status'] as String?) ?? 'UNKNOWN',
      reason: (playability['reason'] as String?) ?? '',
      formats: rawFormats
          .whereType<Map<String, dynamic>>()
          .map(AdaptiveFormat.fromJson)
          .toList(),
      adaptiveFormats: rawAdaptive
          .whereType<Map<String, dynamic>>()
          .map(AdaptiveFormat.fromJson)
          .toList(),
      expiresInSeconds: int.tryParse((streaming['expiresInSeconds'] ?? '0').toString()) ?? 0,
      loudnessDb: (audioCfg['loudnessDb'] as num?)?.toDouble(),
    );
  }
}

class InnertubeClient {
  InnertubeClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                responseType: ResponseType.json,
              ),
            );

  static const filterSong = 'EgWKAQIIAWoOEAMQBBAJEAoQBRAQEBU%3D';

  final Dio _dio;
  AuthConfig _auth = const AuthConfig();

  AuthConfig get auth => _auth;

  void setAuth(AuthConfig auth) {
    _auth = auth;
  }

  void setProxy(String proxyUrl) {
    applyProxyToDio(_dio, proxyUrl);
  }

  Map<String, String> _headersFor(ClientContext cc) {
    final h = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': cc.userAgent,
      'Origin': cc.origin,
      'Referer': cc.referer,
      'X-YouTube-Client-Name': cc.clientId,
      'X-YouTube-Client-Version': cc.clientVersion,
    };
    if (_auth.hasAuth) {
      h['Cookie'] = _auth.cookieHeader;
      final authz = _auth.authorizationHeader(cc.origin);
      if (authz.isNotEmpty) {
        h['Authorization'] = authz;
      }
    }
    return h;
  }

  Future<List<TrackItem>> searchSongs(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    const cc = ClientContext.webRemix;
    final body = cc.toPayload()
      ..['query'] = trimmed
      ..['params'] = filterSong;

    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/search?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const [];
    return parseSearchSongs(data);
  }

  Future<PlayerResponse> player(String videoId, ClientContext cc, {int sts = 0}) async {
    final body = cc.toPayload(sts: sts)
      ..['videoId'] = videoId
      ..['contentCheckOk'] = true
      ..['racyCheckOk'] = true;

    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/player?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    return PlayerResponse.fromJson(resp.data ?? const {});
  }

  /// Parses nested YouTube Music `musicResponsiveListItemRenderer` nodes into [TrackItem]s.
  static List<TrackItem> parseSearchSongs(Map<String, dynamic> root) {
    final out = <TrackItem>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map<String, dynamic>) {
          final parsed = _parseSongRenderer(item);
          if (parsed != null && seen.add(parsed.id)) {
            out.add(parsed);
          }
          return;
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final el in node) {
          walk(el);
        }
      }
    }

    walk(root);
    return out;
  }

  static TrackItem? _parseSongRenderer(Map<String, dynamic> item) {
    final playlistItemData = item['playlistItemData'] as Map<String, dynamic>?;
    String videoId = (playlistItemData?['videoId'] as String?) ?? '';
    if (videoId.isEmpty) {
      final overlay = item['overlay'] as Map<String, dynamic>?;
      final nav = overlay?['musicItemThumbnailOverlayRenderer']?['content']
          ?['musicPlayButtonRenderer']?['playNavigationEndpoint'] as Map<String, dynamic>?;
      videoId = (nav?['watchEndpoint']?['videoId'] as String?) ?? '';
    }
    if (videoId.isEmpty) return null;

    final flexCols = (item['flexColumns'] as List?) ?? const [];
    String title = '';
    final artists = <String>[];
    int durationMs = 0;

    if (flexCols.isNotEmpty) {
      final firstRuns = _columnRuns(flexCols[0]);
      if (firstRuns.isNotEmpty) {
        title = (firstRuns.first['text'] as String?) ?? '';
      }
    }
    if (flexCols.length > 1) {
      final secondRuns = _columnRuns(flexCols[1]);
      for (final run in secondRuns) {
        final txt = ((run['text'] as String?) ?? '').trim();
        if (txt.isEmpty || txt == '•' || txt == '&' || txt == ',') continue;
        final dur = _parseDurationMs(txt);
        if (dur > 0) {
          durationMs = dur;
          continue;
        }
        final nav = run['navigationEndpoint'] as Map<String, dynamic>?;
        final browseType = nav?['browseEndpoint']?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType'] as String?;
        if (browseType == 'MUSIC_PAGE_TYPE_ARTIST' || artists.isEmpty) {
          if (txt != 'Song' && txt != 'Video') {
            artists.add(txt);
          }
        }
      }
    }
    if (title.isEmpty) return null;

    String thumbUrl = '';
    final thumbs =
        item['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List?;
    if (thumbs != null && thumbs.isNotEmpty) {
      final last = thumbs.last as Map<String, dynamic>?;
      thumbUrl = (last?['url'] as String?) ?? '';
    }

    return TrackItem(
      id: videoId,
      title: title,
      artists: artists.join(', '),
      durationMs: durationMs,
      thumbnailUrl: thumbUrl,
    );
  }

  static List<Map<String, dynamic>> _columnRuns(dynamic col) {
    if (col is! Map<String, dynamic>) return const [];
    final runs = col['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'];
    if (runs is! List) return const [];
    return runs.whereType<Map<String, dynamic>>().toList();
  }

  static int _parseDurationMs(String text) {
    final parts = text.split(':');
    if (parts.length < 2 || parts.length > 3) return 0;
    final nums = <int>[];
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null) return 0;
      nums.add(n);
    }
    if (nums.length == 2) {
      return (nums[0] * 60 + nums[1]) * 1000;
    }
    return (nums[0] * 3600 + nums[1] * 60 + nums[2]) * 1000;
  }
}
