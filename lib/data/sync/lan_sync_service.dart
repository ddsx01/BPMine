import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/backup_service.dart';
import '../../core/config_store.dart';
import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/log_buffer.dart';
import '../../player/player_controller.dart';
import '../innertube/innertube_client.dart';

class LanPeer {
  final String id;
  final String name;
  final String platform;
  final String host;
  final int httpPort;
  final int songsCount;
  final int playlistsCount;
  final int artistsCount;
  final String nowPlaying;
  final DateTime lastSeen;

  const LanPeer({
    required this.id,
    required this.name,
    required this.platform,
    required this.host,
    required this.httpPort,
    this.songsCount = 0,
    this.playlistsCount = 0,
    this.artistsCount = 0,
    this.nowPlaying = '',
    required this.lastSeen,
  });
}

class LanSyncResult {
  final int pulledSongs;
  final int pulledPlaylists;
  final int pulledArtists;
  final int pushedSongs;
  final int pushedPlaylists;
  final int pushedArtists;

  const LanSyncResult({
    required this.pulledSongs,
    required this.pulledPlaylists,
    required this.pulledArtists,
    required this.pushedSongs,
    required this.pushedPlaylists,
    required this.pushedArtists,
  });
}

class LanSyncAuthException implements Exception {
  LanSyncAuthException([String? message])
      : message = message ?? tr('Invalid PIN', 'Неверный PIN');
  final String message;

  @override
  String toString() => message;
}

/// Pure-Dart cross-platform LAN device discovery (UDP broadcast) and
/// PIN-authenticated HTTP two-way library synchronization & playback handoff.
class LanSyncService extends ChangeNotifier {
  LanSyncService({
    required this.db,
    required this.configStore,
    this.player,
    this.logs,
    this.enableUdp = true,
  });

  static const int discoveryPort = 45891;
  static const int preferredHttpPort = 45892;
  static const MethodChannel _multicastChannel = MethodChannel('app.bpmine/lan_multicast');
  static const String _magic = 'bpmine_lan_v1';
  static const String _pinHeader = 'x-bpmine-pin';

  final AppDatabase db;
  final ConfigStore configStore;
  final PlayerController? player;
  final LogBuffer? logs;
  final bool enableUdp;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  HttpClient? _httpClient;
  Timer? _beaconTimer;
  final Map<String, LanPeer> _peers = {};
  final Map<String, DateTime> _lastHttpAnnounce = {};
  List<String> _localIps = const [];
  bool _running = false;
  bool _backgrounded = false;

  void _startBeaconTimer() {
    _beaconTimer?.cancel();
    _beaconTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _pruneStalePeers();
      if (enableUdp && _udpSocket != null) {
        _broadcastAnnounce(type: 'announce');
      }
    });
  }

  Future<void> setAppBackgrounded(bool backgrounded) async {
    if (!_running || _backgrounded == backgrounded) return;
    _backgrounded = backgrounded;
    if (backgrounded) {
      _beaconTimer?.cancel();
      _beaconTimer = null;
      if (Platform.isAndroid) {
        try {
          await _multicastChannel.invokeMethod('release');
        } catch (_) {}
      }
    } else {
      if (Platform.isAndroid && enableUdp) {
        try {
          await _multicastChannel.invokeMethod('acquire');
        } catch (_) {}
      }
      _startBeaconTimer();
      await scanNow();
    }
  }

  bool get isRunning => _running;
  int get httpPort => _httpServer?.port ?? 0;
  List<String> get localIps => List.unmodifiable(_localIps);
  List<LanPeer> get peers {
    final list = _peers.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  String get deviceId => configStore.config.deviceId;
  String get deviceName => configStore.config.deviceName;
  String get syncPin => configStore.config.syncPin;

  HttpClient get _client => _httpClient ??= (HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 15)
    ..findProxy = (_) => 'DIRECT');

  Future<void> ensureIdentity() async {
    final cfg = configStore.config;
    final rng = Random.secure();
    String id = cfg.deviceId.trim();
    String name = cfg.deviceName.trim();
    String pin = cfg.syncPin.trim();
    bool changed = false;

    if (id.isEmpty) {
      id = List.generate(16, (_) => rng.nextInt(16).toRadixString(16)).join();
      changed = true;
    }
    if (name.isEmpty) {
      try {
        final host = Platform.localHostname.trim();
        name = host.isNotEmpty ? host : 'BPMine ${Platform.operatingSystem}';
      } catch (_) {
        name = 'BPMine ${Platform.operatingSystem}';
      }
      changed = true;
    }
    if (pin.length != 4) {
      pin = (1000 + rng.nextInt(9000)).toString();
      changed = true;
    }
    if (changed) {
      await configStore.update(
        (c) => c.copyWith(deviceId: id, deviceName: name, syncPin: pin),
      );
    }
  }

  Future<void> regeneratePin() async {
    final rng = Random.secure();
    final pin = (1000 + rng.nextInt(9000)).toString();
    await configStore.update((c) => c.copyWith(syncPin: pin));
    notifyListeners();
  }

  Future<void> renameDevice(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    await configStore.update((c) => c.copyWith(deviceName: clean));
    if (_running && enableUdp) {
      _broadcastAnnounce();
    }
    notifyListeners();
  }

  Future<void> start() async {
    if (_running) return;
    await ensureIdentity();
    await _refreshLocalIps();

    try {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, preferredHttpPort);
    } catch (_) {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _httpServer!.listen(_handleHttp);
    logs?.info('LAN sync HTTP server on port ${_httpServer!.port}');

    if (Platform.isAndroid && enableUdp) {
      try {
        await _multicastChannel.invokeMethod('acquire');
      } catch (e) {
        logs?.warn('LAN multicast lock acquire failed: $e');
      }
    }

    if (enableUdp) {
      try {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
      } catch (_) {
        try {
          _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        } catch (e) {
          logs?.warn('LAN UDP discovery unavailable: $e');
        }
      }
      final sock = _udpSocket;
      if (sock != null) {
        sock.broadcastEnabled = true;
        sock.listen((event) {
          if (event == RawSocketEvent.read) {
            final dg = sock.receive();
            if (dg != null) _handleDatagram(dg);
          }
        });
        _broadcastAnnounce(type: 'discover');
      }
    }

    _startBeaconTimer();

    _running = true;
    notifyListeners();
  }

  Future<void> stop() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    if (Platform.isAndroid) {
      try {
        await _multicastChannel.invokeMethod('release');
      } catch (_) {}
    }
    _httpClient?.close(force: true);
    _httpClient = null;
    await _httpServer?.close(force: true);
    _httpServer = null;
    _peers.clear();
    _lastHttpAnnounce.clear();
    _running = false;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> scanNow() async {
    await _refreshLocalIps();
    if (_running && enableUdp && _udpSocket != null) {
      _broadcastAnnounce(type: 'discover');
    }
    notifyListeners();
  }

  Future<void> _refreshLocalIps() async {
    final entries = <({String name, String ip})>[];
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) {
            entries.add((name: iface.name, ip: addr.address));
          }
        }
      }
    } catch (_) {}
    _localIps = rankLocalIps(entries);
  }

  /// Ranks IPv4 interface candidates so physical LAN interfaces (Ethernet / Wi-Fi)
  /// appear before virtual adapters and VPN tunnels.
  @visibleForTesting
  static List<String> rankLocalIps(List<({String name, String ip})> entries) {
    final scored = <({int score, String ip})>[];
    final seen = <String>{};
    for (final e in entries) {
      if (!seen.add(e.ip)) continue;
      scored.add((score: _scoreInterface(e.name, e.ip), ip: e.ip));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.ip).toList();
  }

  static int _scoreInterface(String name, String ip) {
    var score = 0;
    final lower = name.toLowerCase();
    const virtualKeywords = [
      'vethernet',
      'vmware',
      'vmnet',
      'virtualbox',
      'vbox',
      'radmin',
      'wireguard',
      'wg',
      'awg',
      'tun',
      'tap',
      'tailscale',
      'zerotier',
      'vpn',
      'docker',
      'wsl',
      'hyper-v',
      'bluetooth',
      'openvpn',
      'loopback',
    ];
    for (final kw in virtualKeywords) {
      if (lower.contains(kw)) {
        score -= 100;
        break;
      }
    }

    if (lower.contains('wi-fi') || lower.contains('wifi') || lower.contains('wlan') || lower == 'en0') {
      score += 40;
    } else if (lower.contains('ethernet') || lower.startsWith('eth')) {
      score += 30;
    }

    if (ip.startsWith('192.168.56.') ||
        ip.startsWith('192.168.64.') ||
        ip.startsWith('192.168.153.') ||
        ip.startsWith('172.18.') ||
        ip.startsWith('26.') ||
        ip.startsWith('10.8.') ||
        ip.startsWith('100.64.')) {
      score -= 80;
    } else if (ip.startsWith('192.168.0.') || ip.startsWith('192.168.1.')) {
      score += 50;
    } else if (ip.startsWith('192.168.')) {
      score += 35;
    } else if (ip.startsWith('10.')) {
      score += 20;
    } else if (RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) {
      score += 15;
    }

    return score;
  }

  Future<Map<String, dynamic>> _buildInfoPayload() async {
    final counts = await db.getLibraryCounts();
    final cur = player?.state.currentTrack;
    return {
      'magic': _magic,
      'type': 'announce',
      'id': deviceId,
      'name': deviceName,
      'platform': Platform.operatingSystem,
      'httpPort': httpPort,
      'songs': counts.songs,
      'playlists': counts.playlists,
      'artists': counts.artists,
      'nowPlaying': cur == null ? '' : '${cur.title} — ${cur.artists}',
      'requiresPin': true,
    };
  }

  Future<void> _broadcastAnnounce({
    String type = 'announce',
    InternetAddress? unicastTarget,
    int? unicastPort,
  }) async {
    final sock = _udpSocket;
    if (sock == null || _httpServer == null) return;
    try {
      final payload = await _buildInfoPayload();
      payload['type'] = type;
      final bytes = utf8.encode(jsonEncode(payload));

      if (unicastTarget != null) {
        try {
          sock.send(bytes, unicastTarget, discoveryPort);
        } catch (_) {}
        if (unicastPort != null && unicastPort != discoveryPort) {
          try {
            sock.send(bytes, unicastTarget, unicastPort);
          } catch (_) {}
        }
        return;
      }

      final targets = <String>{'255.255.255.255'};
      for (final ip in _localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
      for (final target in targets) {
        try {
          sock.send(bytes, InternetAddress(target), discoveryPort);
        } catch (_) {}
      }

      // Per-interface broadcast to force delivery over physical LAN NICs even when a VPN holds a lower metric.
      final perIfaceIps = _localIps.take(4).toList();
      for (final ip in perIfaceIps) {
        RawDatagramSocket? ifaceSock;
        try {
          ifaceSock = await RawDatagramSocket.bind(InternetAddress(ip), 0);
          ifaceSock.broadcastEnabled = true;
          final parts = ip.split('.');
          if (parts.length == 4) {
            final subnetBcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
            try {
              ifaceSock.send(bytes, InternetAddress(subnetBcast), discoveryPort);
            } catch (_) {}
          }
          try {
            ifaceSock.send(bytes, InternetAddress('255.255.255.255'), discoveryPort);
          } catch (_) {}
        } catch (_) {
        } finally {
          ifaceSock?.close();
        }
      }

      // Unicast keep-alive to already known peers.
      for (final peer in _peers.values.toList()) {
        try {
          sock.send(bytes, InternetAddress(peer.host), discoveryPort);
        } catch (_) {}
      }
    } catch (_) {}
  }

  void _handleDatagram(Datagram dg) {
    final peer = parseDiscoveryPacket(dg.data, dg.address.address, deviceId);
    if (peer == null) return;
    final isNew = !_peers.containsKey(peer.id);
    _peers[peer.id] = peer;
    if (isNew) {
      logs?.info('LAN peer discovered: ${peer.name} (${peer.host}:${peer.httpPort})');
    }
    notifyListeners();

    bool isDiscover = false;
    try {
      final raw = jsonDecode(utf8.decode(dg.data));
      if (raw is Map<String, dynamic> && raw['type'] == 'discover') {
        isDiscover = true;
      }
    } catch (_) {}

    if (isDiscover || isNew) {
      _broadcastAnnounce(
        type: 'announce',
        unicastTarget: dg.address,
        unicastPort: dg.port,
      );
    }

    _sendHttpAnnounce(peer);
  }

  Future<void> _sendHttpAnnounce(LanPeer peer) async {
    final now = DateTime.now();
    final last = _lastHttpAnnounce[peer.id];
    if (last != null && now.difference(last).inSeconds < 8) return;
    _lastHttpAnnounce[peer.id] = now;
    try {
      final payload = await _buildInfoPayload();
      final bytes = utf8.encode(jsonEncode(payload));
      final req = await _client.postUrl(
        Uri.parse('http://${peer.host}:${peer.httpPort}/announce'),
      );
      req.headers.contentType = ContentType.json;
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final resp = await req.close().timeout(const Duration(seconds: 4));
      await resp.drain<void>();
    } catch (e) {
      logs?.warn('LAN HTTP announce to ${peer.host}:${peer.httpPort} failed: $e');
    }
  }

  void _pruneStalePeers() {
    final now = DateTime.now();
    final before = _peers.length;
    _peers.removeWhere((_, p) => now.difference(p.lastSeen).inSeconds > 65);
    if (_peers.length != before) {
      notifyListeners();
    }
  }

  /// Parses a UDP discovery JSON packet into a [LanPeer], ignoring self or invalid data.
  static LanPeer? parseDiscoveryPacket(
    List<int> data,
    String senderIp,
    String selfId,
  ) {
    try {
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['magic'] != _magic) return null;
      final id = (decoded['id'] as String?) ?? '';
      final port = (decoded['httpPort'] as num?)?.toInt() ?? 0;
      if (id.isEmpty || id == selfId || port <= 0) return null;
      return LanPeer(
        id: id,
        name: (decoded['name'] as String?) ?? 'BPMine',
        platform: (decoded['platform'] as String?) ?? 'unknown',
        host: senderIp,
        httpPort: port,
        songsCount: (decoded['songs'] as num?)?.toInt() ?? 0,
        playlistsCount: (decoded['playlists'] as num?)?.toInt() ?? 0,
        artistsCount: (decoded['artists'] as num?)?.toInt() ?? 0,
        nowPlaying: (decoded['nowPlaying'] as String?) ?? '',
        lastSeen: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleHttp(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/info') {
        final info = await _buildInfoPayload();
        _sendJson(req, 200, info);
        return;
      }

      if (req.method == 'POST' && path == '/announce') {
        final bodyStr = await utf8.decoder.bind(req).join();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        var remoteIp = req.connectionInfo?.remoteAddress.address ?? '';
        if (remoteIp.startsWith('::ffff:')) {
          remoteIp = remoteIp.substring(7);
        }
        final peer = parseDiscoveryPacket(utf8.encode(jsonEncode(data)), remoteIp, deviceId);
        if (peer != null) {
          final isNew = !_peers.containsKey(peer.id);
          _peers[peer.id] = peer;
          if (isNew) {
            logs?.info('LAN peer announced via HTTP: ${peer.name} (${peer.host}:${peer.httpPort})');
          }
          notifyListeners();
        }
        final info = await _buildInfoPayload();
        _sendJson(req, 200, info);
        return;
      }

      if (path.startsWith('/sync/')) {
        final providedPin = (req.headers.value(_pinHeader) ?? '').trim();
        if (providedPin != syncPin) {
          _sendJson(req, 403, {'error': tr('Invalid PIN', 'Неверный PIN')});
          return;
        }
      }

      if (req.method == 'GET' && path == '/sync/export') {
        final map = await BackupService.buildBackupMap(db, configStore.config);
        final pl = player;
        if (pl != null && pl.state.currentTrack != null) {
          map['playback'] = {
            'queue': pl.state.queue
                .map((t) => {
                      'id': t.id,
                      'title': t.title,
                      'artists': t.artists,
                      'artistId': t.artistId,
                      'durationMs': t.durationMs,
                      'thumbnailUrl': t.thumbnailUrl,
                      'isLocal': t.isLocal,
                      'localPath': t.localPath,
                      'explicit': t.explicit,
                    })
                .toList(),
            'currentIndex': pl.state.currentIndex,
            'positionMs': pl.state.position.inMilliseconds,
          };
        }
        _sendJson(req, 200, map);
        return;
      }

      if (req.method == 'POST' && path == '/sync/import') {
        final bodyStr = await utf8.decoder.bind(req).join();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final res = await BackupService.importFromMap(data, db);
        _sendJson(req, 200, {
          'ok': true,
          'songs': res.songs,
          'playlists': res.playlists,
          'artists': res.artists,
        });
        return;
      }

      if (req.method == 'POST' && path == '/sync/handoff') {
        final bodyStr = await utf8.decoder.bind(req).join();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final ok = await _applyPlaybackSnapshot(data);
        _sendJson(req, 200, {'ok': ok});
        return;
      }

      _sendJson(req, 404, {'error': 'Not found'});
    } catch (e) {
      logs?.warn('LAN sync server error: $e');
      try {
        _sendJson(req, 500, {'error': e.toString()});
      } catch (_) {}
    }
  }

  Future<bool> _applyPlaybackSnapshot(Map<String, dynamic> data) async {
    final pl = player;
    if (pl == null) return false;
    final rawQueue = (data['queue'] as List?) ?? const [];
    final tracks = rawQueue
        .whereType<Map<String, dynamic>>()
        .map((m) => TrackItem(
              id: (m['id'] as String?) ?? '',
              title: (m['title'] as String?) ?? '',
              artists: (m['artists'] as String?) ?? '',
              artistId: (m['artistId'] as String?) ?? '',
              durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
              thumbnailUrl: (m['thumbnailUrl'] as String?) ?? '',
              isLocal: (m['isLocal'] as bool?) ?? false,
              localPath: (m['localPath'] as String?) ?? '',
              explicit: (m['explicit'] as bool?) ?? false,
            ))
        .where((t) => t.id.isNotEmpty)
        .toList();
    if (tracks.isEmpty) return false;
    final idx = ((data['currentIndex'] as num?)?.toInt() ?? 0).clamp(0, tracks.length - 1);
    final posMs = (data['positionMs'] as num?)?.toInt() ?? 0;
    await pl.playQueue(tracks, idx);
    if (posMs > 0) {
      await pl.seek(Duration(milliseconds: posMs));
    }
    return true;
  }

  void _sendJson(HttpRequest req, int status, Map<String, dynamic> body) {
    final bytes = utf8.encode(jsonEncode(body));
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.headers.contentLength = bytes.length;
    req.response.add(bytes);
    req.response.close();
  }

  /// Directly probes a peer by IP and HTTP port (works even if UDP broadcast is blocked).
  Future<LanPeer> probePeer(String host, int port) async {
    final cleanHost = host.trim();
    final req = await _client.getUrl(Uri.parse('http://$cleanHost:$port/info'));
    final resp = await req.close().timeout(const Duration(seconds: 5));
    final body = await utf8.decoder.bind(resp).join();
    if (resp.statusCode != 200) {
      throw HttpException('HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(body) as Map<String, dynamic>;
    if (data['magic'] != _magic) {
      throw FormatException(
        tr('Device is not BPMine', 'Устройство не является BPMine'),
      );
    }
    final peer = LanPeer(
      id: (data['id'] as String?) ?? '$cleanHost:$port',
      name: (data['name'] as String?) ?? 'BPMine',
      platform: (data['platform'] as String?) ?? 'unknown',
      host: cleanHost,
      httpPort: (data['httpPort'] as num?)?.toInt() ?? port,
      songsCount: (data['songs'] as num?)?.toInt() ?? 0,
      playlistsCount: (data['playlists'] as num?)?.toInt() ?? 0,
      artistsCount: (data['artists'] as num?)?.toInt() ?? 0,
      nowPlaying: (data['nowPlaying'] as String?) ?? '',
      lastSeen: DateTime.now(),
    );
    _peers[peer.id] = peer;
    notifyListeners();
    return peer;
  }

  /// Two-way PIN-authenticated library synchronization with [peer].
  Future<LanSyncResult> syncWithPeer(LanPeer peer, {required String pin}) async {
    final cleanPin = pin.trim();
    // 1. Pull remote snapshot
    final getReq = await _client.getUrl(
      Uri.parse('http://${peer.host}:${peer.httpPort}/sync/export'),
    );
    getReq.headers.set(_pinHeader, cleanPin);
    final getResp = await getReq.close().timeout(const Duration(seconds: 45));
    final getBody = await utf8.decoder.bind(getResp).join();
    if (getResp.statusCode == 403) throw LanSyncAuthException();
    if (getResp.statusCode != 200) throw HttpException('Pull HTTP ${getResp.statusCode}');
    final remoteMap = jsonDecode(getBody) as Map<String, dynamic>;
    final pulled = await BackupService.importFromMap(remoteMap, db);

    // 2. Push merged local snapshot back
    final localMap = await BackupService.buildBackupMap(db, configStore.config);
    final postBytes = utf8.encode(jsonEncode(localMap));
    final postReq = await _client.postUrl(
      Uri.parse('http://${peer.host}:${peer.httpPort}/sync/import'),
    );
    postReq.headers.contentType = ContentType.json;
    postReq.headers.contentLength = postBytes.length;
    postReq.headers.set(_pinHeader, cleanPin);
    postReq.add(postBytes);
    final postResp = await postReq.close().timeout(const Duration(seconds: 45));
    final postBody = await utf8.decoder.bind(postResp).join();
    if (postResp.statusCode == 403) throw LanSyncAuthException();
    if (postResp.statusCode != 200) throw HttpException('Push HTTP ${postResp.statusCode}');
    final pushed = jsonDecode(postBody) as Map<String, dynamic>;

    if (enableUdp) {
      _broadcastAnnounce(type: 'announce');
    }

    return LanSyncResult(
      pulledSongs: pulled.songs,
      pulledPlaylists: pulled.playlists,
      pulledArtists: pulled.artists,
      pushedSongs: (pushed['songs'] as num?)?.toInt() ?? 0,
      pushedPlaylists: (pushed['playlists'] as num?)?.toInt() ?? 0,
      pushedArtists: (pushed['artists'] as num?)?.toInt() ?? 0,
    );
  }

  /// Hands off the currently playing queue and timestamp to [peer].
  Future<void> sendPlaybackToPeer(LanPeer peer, {required String pin}) async {
    final pl = player;
    if (pl == null || pl.state.currentTrack == null) return;
    final postBytes = utf8.encode(jsonEncode({
      'queue': pl.state.queue
          .map((t) => {
                'id': t.id,
                'title': t.title,
                'artists': t.artists,
                'artistId': t.artistId,
                'durationMs': t.durationMs,
                'thumbnailUrl': t.thumbnailUrl,
                'isLocal': t.isLocal,
                'localPath': t.localPath,
                'explicit': t.explicit,
              })
          .toList(),
      'currentIndex': pl.state.currentIndex,
      'positionMs': pl.state.position.inMilliseconds,
    }));
    final postReq = await _client.postUrl(
      Uri.parse('http://${peer.host}:${peer.httpPort}/sync/handoff'),
    );
    postReq.headers.contentType = ContentType.json;
    postReq.headers.contentLength = postBytes.length;
    postReq.headers.set(_pinHeader, pin.trim());
    postReq.add(postBytes);
    final resp = await postReq.close().timeout(const Duration(seconds: 10));
    await resp.drain<void>();
    if (resp.statusCode == 403) throw LanSyncAuthException();
    if (resp.statusCode != 200) throw HttpException('Handoff HTTP ${resp.statusCode}');
  }

  /// Pulls the currently playing queue and timestamp from [peer].
  Future<bool> pullPlaybackFromPeer(LanPeer peer, {required String pin}) async {
    final getReq = await _client.getUrl(
      Uri.parse('http://${peer.host}:${peer.httpPort}/sync/export'),
    );
    getReq.headers.set(_pinHeader, pin.trim());
    final resp = await getReq.close().timeout(const Duration(seconds: 15));
    final body = await utf8.decoder.bind(resp).join();
    if (resp.statusCode == 403) throw LanSyncAuthException();
    if (resp.statusCode != 200) throw HttpException('Pull playback HTTP ${resp.statusCode}');
    final data = jsonDecode(body) as Map<String, dynamic>;
    final playback = data['playback'];
    if (playback is! Map<String, dynamic>) return false;
    return _applyPlaybackSnapshot(playback);
  }
}
