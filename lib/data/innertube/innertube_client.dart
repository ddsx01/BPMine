import 'package:dio/dio.dart';

import 'auth_config.dart';

class TrackItem {
  final String id;
  final String title;
  final String artists;
  final String artistId;
  final int durationMs;
  final String thumbnailUrl;
  final bool isLocal;
  final String localPath;
  final bool explicit;

  const TrackItem({
    required this.id,
    required this.title,
    this.artists = '',
    this.artistId = '',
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
    String? artistId,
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
      artistId: artistId ?? this.artistId,
      durationMs: durationMs ?? this.durationMs,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      isLocal: isLocal ?? this.isLocal,
      localPath: localPath ?? this.localPath,
      explicit: explicit ?? this.explicit,
    );
  }
}

class TrackPage {
  final List<TrackItem> items;
  final String? continuation;

  const TrackPage({required this.items, this.continuation});

  bool get hasMore => continuation != null && continuation!.isNotEmpty;
}

enum BrowseEntityKind { artist, album, playlist }

class BrowseEntity {
  final String browseId;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final BrowseEntityKind kind;

  const BrowseEntity({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl = '',
    required this.kind,
  });
}

class BrowseEntityPage {
  final List<BrowseEntity> items;
  final String? continuation;

  const BrowseEntityPage({required this.items, this.continuation});

  bool get hasMore => continuation != null && continuation!.isNotEmpty;
}

class ArtistProfile {
  final String browseId;
  final String name;
  final String subtitle;
  final String description;
  final String thumbnailUrl;
  final List<TrackItem> topSongs;
  final String? songsBrowseId;
  final String? songsContinuation;
  final bool usedSearchFallback;
  final List<BrowseEntity> albums;
  final List<BrowseEntity> relatedArtists;

  const ArtistProfile({
    required this.browseId,
    required this.name,
    this.subtitle = '',
    this.description = '',
    this.thumbnailUrl = '',
    this.topSongs = const [],
    this.songsBrowseId,
    this.songsContinuation,
    this.usedSearchFallback = false,
    this.albums = const [],
    this.relatedArtists = const [],
  });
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
  static const filterVideo = 'EgWKAQIQAWoOEAMQBBAJEAoQBRAQEBU%3D';
  static const filterAlbum = 'EgWKAQIYAWoOEAMQBBAJEAoQBRAQEBU%3D';
  static const filterArtist = 'EgWKAQIgAWoOEAMQBBAJEAoQBRAQEBU%3D';
  static const filterPlaylist = 'EgeKAQQoAEABag4QAxAEEAkQChAFEBAQFQ%3D%3D';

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
    return (await searchSongsPage(query)).items;
  }

  /// Searches YouTube Music songs/videos with optional remote [continuation] paging.
  Future<TrackPage> searchSongsPage(
    String query, {
    String? continuation,
    String params = filterSong,
  }) async {
    const cc = ClientContext.webRemix;
    if (continuation != null && continuation.isNotEmpty) {
      final enc = Uri.encodeQueryComponent(continuation);
      final body = cc.toPayload()..['continuation'] = continuation;
      final resp = await _dio.post<Map<String, dynamic>>(
        '${cc.baseUrl}/search?prettyPrint=false&ctoken=$enc&continuation=$enc&type=next',
        data: body,
        options: Options(headers: _headersFor(cc)),
      );
      final data = resp.data;
      if (data == null) return const TrackPage(items: []);
      return parseSearchPage(data);
    }

    final trimmed = query.trim();
    if (trimmed.isEmpty) return const TrackPage(items: []);
    final body = cc.toPayload()
      ..['query'] = trimmed
      ..['params'] = params;

    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/search?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const TrackPage(items: []);
    return parseSearchPage(data);
  }

  /// Searches YouTube Music artists, albums, or playlists with optional [continuation].
  Future<BrowseEntityPage> searchEntitiesPage(
    String query, {
    required String params,
    required BrowseEntityKind kind,
    String? continuation,
  }) async {
    const cc = ClientContext.webRemix;
    if (continuation != null && continuation.isNotEmpty) {
      final enc = Uri.encodeQueryComponent(continuation);
      final body = cc.toPayload()..['continuation'] = continuation;
      final resp = await _dio.post<Map<String, dynamic>>(
        '${cc.baseUrl}/search?prettyPrint=false&ctoken=$enc&continuation=$enc&type=next',
        data: body,
        options: Options(headers: _headersFor(cc)),
      );
      final data = resp.data;
      if (data == null) return const BrowseEntityPage(items: []);
      return BrowseEntityPage(
        items: parseSearchEntities(data, kind),
        continuation: extractContinuation(data),
      );
    }

    final trimmed = query.trim();
    if (trimmed.isEmpty) return const BrowseEntityPage(items: []);
    final body = cc.toPayload()
      ..['query'] = trimmed
      ..['params'] = params;

    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/search?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const BrowseEntityPage(items: []);
    return BrowseEntityPage(
      items: parseSearchEntities(data, kind),
      continuation: extractContinuation(data),
    );
  }

  /// Parses nested `musicResponsiveListItemRenderer` nodes into [BrowseEntity] items.
  static List<BrowseEntity> parseSearchEntities(
    Map<String, dynamic> root,
    BrowseEntityKind kind,
  ) {
    final out = <BrowseEntity>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map<String, dynamic>) {
          final nav = item['navigationEndpoint'] as Map<String, dynamic>?;
          final browseId = (nav?['browseEndpoint']?['browseId'] as String?) ?? '';
          if (browseId.isNotEmpty && seen.add(browseId)) {
            final flexCols = (item['flexColumns'] as List?) ?? const [];
            final title = flexCols.isNotEmpty
                ? _columnRuns(flexCols[0])
                    .map((r) => (r['text'] as String?) ?? '')
                    .join()
                    .trim()
                : '';
            final subtitle = flexCols.length > 1
                ? _columnRuns(flexCols[1])
                    .map((r) => (r['text'] as String?) ?? '')
                    .join()
                    .trim()
                : '';
            String thumbUrl = '';
            final thumbs = item['thumbnail']?['musicThumbnailRenderer']
                ?['thumbnail']?['thumbnails'] as List?;
            if (thumbs != null && thumbs.isNotEmpty) {
              final last = thumbs.last as Map<String, dynamic>?;
              thumbUrl = (last?['url'] as String?) ?? '';
            }
            if (title.isNotEmpty) {
              out.add(BrowseEntity(
                browseId: browseId,
                title: title,
                subtitle: subtitle,
                thumbnailUrl: thumbUrl,
                kind: kind,
              ));
            }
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

  /// Fetches live autocomplete suggestions from YouTube Music.
  Future<List<String>> getSearchSuggestions(String input) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return const [];
    const cc = ClientContext.webRemix;
    final body = cc.toPayload()..['input'] = trimmed;
    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/music/get_search_suggestions?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const [];
    return parseSearchSuggestions(data);
  }

  static List<String> parseSearchSuggestions(Map<String, dynamic> root) {
    final out = <String>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (out.length >= 8) return;
      if (node is Map<String, dynamic>) {
        final s = node['searchSuggestionRenderer'];
        if (s is Map<String, dynamic>) {
          final navQ = (s['navigationEndpoint']?['searchEndpoint']?['query'] as String?)?.trim();
          String text = navQ ?? '';
          if (text.isEmpty) {
            final runs = (s['suggestion']?['runs'] as List?)
                    ?.whereType<Map<String, dynamic>>() ??
                const [];
            text = runs.map((r) => (r['text'] as String?) ?? '').join().trim();
          }
          if (text.isNotEmpty && seen.add(text.toLowerCase())) {
            out.add(text);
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

  /// Browses an artist, album, or playlist collection and returns a page of tracks.
  Future<TrackPage> browseCollectionPage(
    String browseId, {
    String? continuation,
    String fallbackArtist = '',
    String fallbackThumbnail = '',
  }) async {
    const cc = ClientContext.webRemix;
    if (continuation != null && continuation.isNotEmpty) {
      final enc = Uri.encodeQueryComponent(continuation);
      final body = cc.toPayload()..['continuation'] = continuation;
      final resp = await _dio.post<Map<String, dynamic>>(
        '${cc.baseUrl}/browse?prettyPrint=false&ctoken=$enc&continuation=$enc&type=next',
        data: body,
        options: Options(headers: _headersFor(cc)),
      );
      final data = resp.data;
      if (data == null) return const TrackPage(items: []);
      return parseBrowseTracks(
        data,
        fallbackArtist: fallbackArtist,
        fallbackThumbnail: fallbackThumbnail,
      );
    }

    final id = browseId.trim();
    if (id.isEmpty) return const TrackPage(items: []);
    final body = cc.toPayload()..['browseId'] = id;
    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/browse?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const TrackPage(items: []);

    if (id.startsWith('UC')) {
      final songsBrowseId = _extractArtistSongsBrowseId(data);
      if (songsBrowseId != null && songsBrowseId.isNotEmpty) {
        final songsResp = await _dio.post<Map<String, dynamic>>(
          '${cc.baseUrl}/browse?prettyPrint=false',
          data: cc.toPayload()..['browseId'] = songsBrowseId,
          options: Options(headers: _headersFor(cc)),
        );
        final songsData = songsResp.data;
        if (songsData != null) {
          final songsPage = parseBrowseTracks(
            songsData,
            fallbackArtist: fallbackArtist,
            fallbackThumbnail: fallbackThumbnail,
          );
          if (songsPage.items.isNotEmpty) return songsPage;
        }
      }
    }

    return parseBrowseTracks(
      data,
      fallbackArtist: fallbackArtist,
      fallbackThumbnail: fallbackThumbnail,
    );
  }

  static String? _extractArtistSongsBrowseId(Map<String, dynamic> root) {
    String? walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final shelf = node['musicShelfRenderer'];
        if (shelf is Map<String, dynamic>) {
          final bid = shelf['bottomEndpoint']?['browseEndpoint']?['browseId'];
          if (bid is String && (bid.startsWith('VL') || bid.startsWith('MPAD'))) {
            return bid;
          }
        }
        for (final v in node.values) {
          final found = walk(v);
          if (found != null) return found;
        }
      } else if (node is List) {
        for (final el in node) {
          final found = walk(el);
          if (found != null) return found;
        }
      }
      return null;
    }

    return walk(root);
  }

  /// Fetches and parses a YouTube Music artist profile by [browseId] or [artistName].
  Future<ArtistProfile> fetchArtistProfile({
    String? browseId,
    required String artistName,
    String fallbackThumbnail = '',
  }) async {
    final primaryName = artistName.split(',').first.trim().isNotEmpty
        ? artistName.split(',').first.trim()
        : artistName.trim();
    String id = (browseId ?? '').trim();
    if (!id.startsWith('UC')) {
      id = '';
      if (primaryName.isNotEmpty) {
        final search = await searchEntitiesPage(
          primaryName,
          params: filterArtist,
          kind: BrowseEntityKind.artist,
        );
        if (search.items.isNotEmpty) {
          final lower = primaryName.toLowerCase();
          final exact = search.items.where((e) => e.title.toLowerCase() == lower).firstOrNull;
          id = (exact ?? search.items.first).browseId;
        }
      }
    }

    if (id.isEmpty) {
      final page = await searchSongsPage(primaryName);
      return ArtistProfile(
        browseId: '',
        name: primaryName,
        thumbnailUrl: fallbackThumbnail,
        topSongs: page.items,
        songsContinuation: page.continuation,
        usedSearchFallback: true,
      );
    }

    const cc = ClientContext.webRemix;
    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/browse?prettyPrint=false',
      data: cc.toPayload()..['browseId'] = id,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) {
      return ArtistProfile(
        browseId: id,
        name: primaryName,
        thumbnailUrl: fallbackThumbnail,
      );
    }

    final parsed = parseArtistProfile(
      data,
      browseId: id,
      fallbackName: primaryName,
      fallbackThumbnail: fallbackThumbnail,
    );

    if (parsed.songsBrowseId != null && parsed.songsBrowseId!.isNotEmpty) {
      try {
        final songsPage = await browseCollectionPage(
          parsed.songsBrowseId!,
          fallbackArtist: parsed.name,
          fallbackThumbnail: parsed.thumbnailUrl,
        );
        if (songsPage.items.isNotEmpty) {
          return ArtistProfile(
            browseId: parsed.browseId,
            name: parsed.name,
            subtitle: parsed.subtitle,
            description: parsed.description,
            thumbnailUrl: parsed.thumbnailUrl,
            topSongs: songsPage.items,
            songsBrowseId: parsed.songsBrowseId,
            songsContinuation: songsPage.continuation,
            usedSearchFallback: false,
            albums: parsed.albums,
            relatedArtists: parsed.relatedArtists,
          );
        }
      } catch (_) {}
    }

    if (parsed.topSongs.isEmpty && parsed.name.isNotEmpty) {
      final fallbackPage = await searchSongsPage(parsed.name);
      return ArtistProfile(
        browseId: parsed.browseId,
        name: parsed.name,
        subtitle: parsed.subtitle,
        description: parsed.description,
        thumbnailUrl: parsed.thumbnailUrl,
        topSongs: fallbackPage.items,
        songsContinuation: fallbackPage.continuation,
        usedSearchFallback: true,
        albums: parsed.albums,
        relatedArtists: parsed.relatedArtists,
      );
    }

    return parsed;
  }

  static ArtistProfile parseArtistProfile(
    Map<String, dynamic> root, {
    required String browseId,
    String fallbackName = '',
    String fallbackThumbnail = '',
  }) {
    String name = '';
    String subtitle = '';
    String description = '';
    String thumb = '';

    void walkHeader(dynamic node) {
      if (node is Map<String, dynamic>) {
        for (final key in const [
          'musicImmersiveHeaderRenderer',
          'musicVisualHeaderRenderer',
          'musicResponsiveHeaderRenderer',
        ]) {
          final h = node[key];
          if (h is Map<String, dynamic>) {
            if (name.isEmpty) {
              final runs =
                  (h['title']?['runs'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
              name = runs.map((r) => (r['text'] as String?) ?? '').join().trim();
            }
            if (description.isEmpty) {
              final runs = (h['description']?['runs'] as List?)
                      ?.whereType<Map<String, dynamic>>() ??
                  const [];
              description = runs.map((r) => (r['text'] as String?) ?? '').join().trim();
            }
            if (subtitle.isEmpty) {
              final mlRuns = (h['monthlyListenerCount']?['runs'] as List?)
                  ?.whereType<Map<String, dynamic>>();
              if (mlRuns != null && mlRuns.isNotEmpty) {
                subtitle = mlRuns.map((r) => (r['text'] as String?) ?? '').join().trim();
              } else {
                final subBtn = h['subscriptionButton']?['subscribeButtonRenderer'];
                final longRuns = (subBtn?['longSubscriberCountText']?['runs'] as List?)
                    ?.whereType<Map<String, dynamic>>();
                final shortRuns = (subBtn?['subscriberCountText']?['runs'] as List?)
                    ?.whereType<Map<String, dynamic>>();
                final picked = (longRuns != null && longRuns.isNotEmpty) ? longRuns : shortRuns;
                if (picked != null && picked.isNotEmpty) {
                  subtitle = picked.map((r) => (r['text'] as String?) ?? '').join().trim();
                }
              }
            }
            if (thumb.isEmpty) {
              final thumbs = h['thumbnail']?['musicThumbnailRenderer']
                  ?['thumbnail']?['thumbnails'] as List?;
              if (thumbs != null && thumbs.isNotEmpty) {
                final last = thumbs.last as Map<String, dynamic>?;
                thumb = (last?['url'] as String?) ?? '';
              }
            }
          }
        }
        for (final v in node.values) {
          walkHeader(v);
        }
      } else if (node is List) {
        for (final el in node) {
          walkHeader(el);
        }
      }
    }

    walkHeader(root);
    final resolvedName = name.isNotEmpty ? name : fallbackName;
    final resolvedThumb = thumb.isNotEmpty ? thumb : fallbackThumbnail;

    final topSongs = parseSearchSongs(root)
        .map((t) => t.artists.isEmpty ? t.copyWith(artists: resolvedName) : t)
        .toList();
    final songsBrowseId = _extractArtistSongsBrowseId(root);

    final albums = <BrowseEntity>[];
    final related = <BrowseEntity>[];
    final seenAlbums = <String>{};
    final seenRelated = <String>{};

    void walkTwoRow(dynamic node) {
      if (node is Map<String, dynamic>) {
        final item = node['musicTwoRowItemRenderer'];
        if (item is Map<String, dynamic>) {
          final ep = item['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
          final bid = (ep?['browseId'] as String?) ?? '';
          final pageType = ep?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType'] as String?;
          final titleRuns =
              (item['title']?['runs'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
          final subRuns =
              (item['subtitle']?['runs'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
          final itemTitle = titleRuns.map((r) => (r['text'] as String?) ?? '').join().trim();
          final itemSub = subRuns.map((r) => (r['text'] as String?) ?? '').join().trim();
          String itemThumb = '';
          final thumbs = item['thumbnailRenderer']?['musicThumbnailRenderer']
              ?['thumbnail']?['thumbnails'] as List?;
          if (thumbs != null && thumbs.isNotEmpty) {
            final last = thumbs.last as Map<String, dynamic>?;
            itemThumb = (last?['url'] as String?) ?? '';
          }

          if (bid.isNotEmpty && itemTitle.isNotEmpty) {
            if (bid.startsWith('MPREb_') || pageType == 'MUSIC_PAGE_TYPE_ALBUM') {
              if (seenAlbums.add(bid)) {
                albums.add(BrowseEntity(
                  browseId: bid,
                  title: itemTitle,
                  subtitle: itemSub,
                  thumbnailUrl: itemThumb,
                  kind: BrowseEntityKind.album,
                ));
              }
            } else if ((bid.startsWith('UC') || pageType == 'MUSIC_PAGE_TYPE_ARTIST') &&
                bid != browseId) {
              if (seenRelated.add(bid)) {
                related.add(BrowseEntity(
                  browseId: bid,
                  title: itemTitle,
                  subtitle: itemSub,
                  thumbnailUrl: itemThumb,
                  kind: BrowseEntityKind.artist,
                ));
              }
            }
          }
          return;
        }
        for (final v in node.values) {
          walkTwoRow(v);
        }
      } else if (node is List) {
        for (final el in node) {
          walkTwoRow(el);
        }
      }
    }

    walkTwoRow(root);

    return ArtistProfile(
      browseId: browseId,
      name: resolvedName,
      subtitle: subtitle,
      description: description,
      thumbnailUrl: resolvedThumb,
      topSongs: topSongs,
      songsBrowseId: songsBrowseId,
      albums: albums,
      relatedArtists: related,
    );
  }

  static TrackPage parseBrowseTracks(
    Map<String, dynamic> root, {
    String fallbackArtist = '',
    String fallbackThumbnail = '',
  }) {
    String headerArtist = fallbackArtist;
    String headerThumb = fallbackThumbnail;

    void walkHeader(dynamic node) {
      if (headerArtist.isNotEmpty && headerThumb.isNotEmpty) return;
      if (node is Map<String, dynamic>) {
        for (final key in const ['musicResponsiveHeaderRenderer', 'musicDetailHeaderRenderer']) {
          final h = node[key];
          if (h is Map<String, dynamic>) {
            if (headerThumb.isEmpty) {
              final thumbs = h['thumbnail']?['musicThumbnailRenderer']
                      ?['thumbnail']?['thumbnails'] as List? ??
                  h['thumbnail']?['croppedSquareThumbnailRenderer']
                      ?['thumbnail']?['thumbnails'] as List?;
              if (thumbs != null && thumbs.isNotEmpty) {
                final last = thumbs.last as Map<String, dynamic>?;
                headerThumb = (last?['url'] as String?) ?? '';
              }
            }
            if (headerArtist.isEmpty) {
              final runs = (h['straplineTextOne']?['runs'] as List?)
                      ?.whereType<Map<String, dynamic>>() ??
                  const [];
              headerArtist = runs.map((r) => (r['text'] as String?) ?? '').join().trim();
            }
          }
        }
        for (final v in node.values) {
          walkHeader(v);
        }
      } else if (node is List) {
        for (final el in node) {
          walkHeader(el);
        }
      }
    }

    walkHeader(root);
    final raw = parseSearchSongs(root);
    final filled = raw
        .map((t) => t.copyWith(
              artists: t.artists.isEmpty ? headerArtist : t.artists,
              thumbnailUrl: t.thumbnailUrl.isEmpty ? headerThumb : t.thumbnailUrl,
            ))
        .toList();
    return TrackPage(items: filled, continuation: extractContinuation(root));
  }

  /// Extracts the next-page continuation token from a YouTube Music response.
  /// Explicitly ignores `reloadContinuationData` to avoid infinite reload loops.
  static String? extractContinuation(Map<String, dynamic> root) {
    String? walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        for (final key in const ['nextContinuationData', 'nextRadioContinuationData']) {
          final contData = node[key];
          if (contData is Map<String, dynamic>) {
            final token = contData['continuation'];
            if (token is String && token.isNotEmpty) return token;
          }
        }
        final itemRenderer = node['continuationItemRenderer'];
        if (itemRenderer is Map<String, dynamic>) {
          final endpoint = itemRenderer['continuationEndpoint'];
          if (endpoint is Map<String, dynamic>) {
            final cmd = endpoint['continuationCommand'];
            if (cmd is Map<String, dynamic>) {
              final token = cmd['token'];
              if (token is String && token.isNotEmpty) return token;
            }
          }
        }
        final endpoint = node['continuationEndpoint'];
        if (endpoint is Map<String, dynamic>) {
          final cmd = endpoint['continuationCommand'];
          if (cmd is Map<String, dynamic>) {
            final token = cmd['token'];
            if (token is String && token.isNotEmpty) return token;
          }
        }
        for (final entry in node.entries) {
          if (entry.key == 'reloadContinuationData') continue;
          final found = walk(entry.value);
          if (found != null) return found;
        }
      } else if (node is List) {
        for (final el in node) {
          final found = walk(el);
          if (found != null) return found;
        }
      }
      return null;
    }

    return walk(root);
  }

  static TrackPage parseSearchPage(Map<String, dynamic> root) {
    return TrackPage(
      items: parseSearchSongs(root),
      continuation: extractContinuation(root),
    );
  }

  static TrackPage parseUpNextPage(Map<String, dynamic> root) {
    return TrackPage(
      items: parseUpNextSongs(root),
      continuation: extractContinuation(root),
    );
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

  /// Best-effort YouTube Music channel subscribe/unsubscribe sync when authenticated.
  Future<bool> setArtistSubscription(
    String channelId, {
    required bool subscribe,
  }) async {
    final id = channelId.trim();
    if (!_auth.hasAuth || !id.startsWith('UC')) return false;
    const cc = ClientContext.webRemix;
    final action = subscribe ? 'subscribe' : 'unsubscribe';
    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/subscription/$action?prettyPrint=false',
      data: cc.toPayload()..['channelIds'] = [id],
      options: Options(headers: _headersFor(cc)),
    );
    return resp.statusCode == 200;
  }

  /// Fetches radio / Up Next queue tracks for a given YouTube Music [videoId].
  Future<List<TrackItem>> getUpNext(String videoId) async {
    return (await getUpNextPage(videoId)).items;
  }

  /// Fetches radio / Up Next queue tracks with optional remote [continuation] paging.
  Future<TrackPage> getUpNextPage(String videoId, {String? continuation}) async {
    const cc = ClientContext.webRemix;
    if (continuation != null && continuation.isNotEmpty) {
      final enc = Uri.encodeQueryComponent(continuation);
      final body = cc.toPayload()
        ..['continuation'] = continuation
        ..['isAudioOnly'] = true;
      final resp = await _dio.post<Map<String, dynamic>>(
        '${cc.baseUrl}/next?prettyPrint=false&ctoken=$enc&continuation=$enc&type=next',
        data: body,
        options: Options(headers: _headersFor(cc)),
      );
      final data = resp.data;
      if (data == null) return const TrackPage(items: []);
      return parseUpNextPage(data);
    }

    final id = videoId.trim();
    if (id.isEmpty) return const TrackPage(items: []);
    final body = cc.toPayload()
      ..['videoId'] = id
      ..['playlistId'] = 'RDAMVM$id'
      ..['isAudioOnly'] = true;

    final resp = await _dio.post<Map<String, dynamic>>(
      '${cc.baseUrl}/next?prettyPrint=false',
      data: body,
      options: Options(headers: _headersFor(cc)),
    );
    final data = resp.data;
    if (data == null) return const TrackPage(items: []);
    return parseUpNextPage(data);
  }

  /// Parses nested YouTube Music `playlistPanelVideoRenderer` nodes into [TrackItem]s.
  static List<TrackItem> parseUpNextSongs(Map<String, dynamic> root) {
    final out = <TrackItem>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final item = node['playlistPanelVideoRenderer'];
        if (item is Map<String, dynamic>) {
          final parsed = _parsePanelVideoRenderer(item);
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

  static TrackItem? _parsePanelVideoRenderer(Map<String, dynamic> item) {
    final videoId = (item['videoId'] as String?) ?? '';
    if (videoId.isEmpty) return null;

    final titleRuns = (item['title']?['runs'] as List?)?.whereType<Map<String, dynamic>>();
    final title = (titleRuns?.firstOrNull?['text'] as String?) ?? '';
    if (title.isEmpty) return null;

    final artists = <String>[];
    String artistId = '';
    final byline = (item['shortBylineText']?['runs'] as List?) ??
        (item['longBylineText']?['runs'] as List?) ??
        const [];
    for (final run in byline.whereType<Map<String, dynamic>>()) {
      final txt = ((run['text'] as String?) ?? '').trim();
      if (txt.isEmpty || txt == '•' || txt == '&' || txt == ',') continue;
      if (_parseDurationMs(txt) > 0) continue;
      final nav = run['navigationEndpoint'] as Map<String, dynamic>?;
      final browseType = nav?['browseEndpoint']?['browseEndpointContextSupportedConfigs']
          ?['browseEndpointContextMusicConfig']?['pageType'] as String?;
      if (browseType == 'MUSIC_PAGE_TYPE_ARTIST' || artists.isEmpty) {
        if (browseType == 'MUSIC_PAGE_TYPE_ARTIST' && artistId.isEmpty) {
          artistId = (nav?['browseEndpoint']?['browseId'] as String?) ?? '';
        }
        artists.add(txt);
      }
    }

    final lenRuns = (item['lengthText']?['runs'] as List?)?.whereType<Map<String, dynamic>>();
    final lenText = (lenRuns?.firstOrNull?['text'] as String?) ?? '';
    final durationMs = _parseDurationMs(lenText);

    String thumbUrl = '';
    final thumbs = item['thumbnail']?['thumbnails'] as List?;
    if (thumbs != null && thumbs.isNotEmpty) {
      final last = thumbs.last as Map<String, dynamic>?;
      thumbUrl = (last?['url'] as String?) ?? '';
    }

    return TrackItem(
      id: videoId,
      title: title,
      artists: artists.join(', '),
      artistId: artistId,
      durationMs: durationMs,
      thumbnailUrl: thumbUrl,
    );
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
    String artistId = '';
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
            if (browseType == 'MUSIC_PAGE_TYPE_ARTIST' && artistId.isEmpty) {
              artistId = (nav?['browseEndpoint']?['browseId'] as String?) ?? '';
            }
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
      artistId: artistId,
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
