import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'l10n/app_strings.dart';

class AppConfig {
  final String themeMode; // "dark" | "light"
  final String locale; // "en" | "ru"
  final int accentColor;
  final bool useDynamicAccent;
  final int audioCacheMaxBytes;
  final double volume;
  final double speed;
  final List<double> eqBands;
  final String eqPreset;
  final Map<String, List<double>> trackEq;
  final String youtubeCookiesPath;
  final String youtubeCookieHeader;
  final String proxyUrl;
  final List<String> localFolders;
  final int seekStepSeconds;
  final bool autoRadio;
  final bool restoreQueueOnStart;
  final bool animationsEnabled;
  final bool showVisualizer;
  final bool lanSyncEnabled;
  final String deviceId;
  final String deviceName;
  final String syncPin;
  final String audioQuality; // "auto" | "high" | "low"
  final bool prefetchNextTrack;

  const AppConfig({
    this.themeMode = 'dark',
    this.locale = 'en',
    this.accentColor = 0xFF1BA1E2,
    this.useDynamicAccent = false,
    this.audioCacheMaxBytes = 2 * 1024 * 1024 * 1024, // 2 GiB
    this.volume = 1.0,
    this.speed = 1.0,
    this.eqBands = const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
    this.eqPreset = 'Studio Flat',
    this.trackEq = const {},
    this.youtubeCookiesPath = '',
    this.youtubeCookieHeader = '',
    this.proxyUrl = '',
    this.localFolders = const [],
    this.seekStepSeconds = 5,
    this.autoRadio = true,
    this.restoreQueueOnStart = true,
    this.animationsEnabled = true,
    this.showVisualizer = true,
    this.lanSyncEnabled = true,
    this.deviceId = '',
    this.deviceName = '',
    this.syncPin = '',
    this.audioQuality = 'auto',
    this.prefetchNextTrack = true,
  });

  bool get isDark => themeMode != 'light';

  AppConfig copyWith({
    String? themeMode,
    String? locale,
    int? accentColor,
    bool? useDynamicAccent,
    int? audioCacheMaxBytes,
    double? volume,
    double? speed,
    List<double>? eqBands,
    String? eqPreset,
    Map<String, List<double>>? trackEq,
    String? youtubeCookiesPath,
    String? youtubeCookieHeader,
    String? proxyUrl,
    List<String>? localFolders,
    int? seekStepSeconds,
    bool? autoRadio,
    bool? restoreQueueOnStart,
    bool? animationsEnabled,
    bool? showVisualizer,
    bool? lanSyncEnabled,
    String? deviceId,
    String? deviceName,
    String? syncPin,
    String? audioQuality,
    bool? prefetchNextTrack,
  }) {
    return AppConfig(
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
      accentColor: accentColor ?? this.accentColor,
      useDynamicAccent: useDynamicAccent ?? this.useDynamicAccent,
      audioCacheMaxBytes: audioCacheMaxBytes ?? this.audioCacheMaxBytes,
      volume: volume ?? this.volume,
      speed: speed ?? this.speed,
      eqBands: eqBands ?? List<double>.from(this.eqBands),
      eqPreset: eqPreset ?? this.eqPreset,
      trackEq: trackEq ?? Map<String, List<double>>.from(this.trackEq),
      youtubeCookiesPath: youtubeCookiesPath ?? this.youtubeCookiesPath,
      youtubeCookieHeader: youtubeCookieHeader ?? this.youtubeCookieHeader,
      proxyUrl: proxyUrl ?? this.proxyUrl,
      localFolders: localFolders ?? List<String>.from(this.localFolders),
      seekStepSeconds: seekStepSeconds ?? this.seekStepSeconds,
      autoRadio: autoRadio ?? this.autoRadio,
      restoreQueueOnStart: restoreQueueOnStart ?? this.restoreQueueOnStart,
      animationsEnabled: animationsEnabled ?? this.animationsEnabled,
      showVisualizer: showVisualizer ?? this.showVisualizer,
      lanSyncEnabled: lanSyncEnabled ?? this.lanSyncEnabled,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      syncPin: syncPin ?? this.syncPin,
      audioQuality: audioQuality ?? this.audioQuality,
      prefetchNextTrack: prefetchNextTrack ?? this.prefetchNextTrack,
    );
  }

  Map<String, dynamic> toJson() => {
        'theme_mode': themeMode,
        'locale': locale,
        'accent_color': accentColor,
        'use_dynamic_accent': useDynamicAccent,
        'audio_cache_max_bytes': audioCacheMaxBytes,
        'volume': volume,
        'speed': speed,
        'eq_bands': eqBands,
        'eq_preset': eqPreset,
        'track_eq': trackEq,
        'youtube_cookies_path': youtubeCookiesPath,
        'youtube_cookie_header': youtubeCookieHeader,
        'proxy_url': proxyUrl,
        'local_folders': localFolders,
        'seek_step_seconds': seekStepSeconds,
        'auto_radio': autoRadio,
        'restore_queue_on_start': restoreQueueOnStart,
        'animations_enabled': animationsEnabled,
        'show_visualizer': showVisualizer,
        'lan_sync_enabled': lanSyncEnabled,
        'device_id': deviceId,
        'device_name': deviceName,
        'sync_pin': syncPin,
        'audio_quality': audioQuality,
        'prefetch_next_track': prefetchNextTrack,
      };

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final rawBands = json['eq_bands'];
    List<double> bands = const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    if (rawBands is List && rawBands.length == 10) {
      bands = rawBands
          .map((e) => (e is num ? e.toDouble() : 0.5).clamp(0.0, 1.0))
          .toList();
    }
    final rawTrackEq = json['track_eq'];
    final trackEq = <String, List<double>>{};
    if (rawTrackEq is Map) {
      rawTrackEq.forEach((k, v) {
        if (k is String && v is List && v.length == 10) {
          trackEq[k] = v
              .map((e) => (e is num ? e.toDouble() : 0.5).clamp(0.0, 1.0))
              .toList();
        }
      });
    }
    final rawFolders = json['local_folders'];
    final folders = rawFolders is List
        ? rawFolders.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return AppConfig(
      themeMode: (json['theme_mode'] as String?) ?? 'dark',
      locale: (json['locale'] as String?) ?? 'en',
      accentColor: (json['accent_color'] as num?)?.toInt() ?? 0xFF1BA1E2,
      useDynamicAccent: (json['use_dynamic_accent'] as bool?) ?? false,
      audioCacheMaxBytes:
          (json['audio_cache_max_bytes'] as num?)?.toInt() ?? 2 * 1024 * 1024 * 1024,
      volume: ((json['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      eqBands: bands,
      eqPreset: (json['eq_preset'] as String?) ?? 'Studio Flat',
      trackEq: trackEq,
      youtubeCookiesPath: (json['youtube_cookies_path'] as String?) ?? '',
      youtubeCookieHeader: (json['youtube_cookie_header'] as String?) ?? '',
      proxyUrl: (json['proxy_url'] as String?) ?? '',
      localFolders: folders,
      seekStepSeconds: ((json['seek_step_seconds'] as num?)?.toInt() ?? 5).clamp(1, 60),
      autoRadio: (json['auto_radio'] as bool?) ?? true,
      restoreQueueOnStart: (json['restore_queue_on_start'] as bool?) ?? true,
      animationsEnabled: (json['animations_enabled'] as bool?) ?? true,
      showVisualizer: (json['show_visualizer'] as bool?) ?? true,
      lanSyncEnabled: (json['lan_sync_enabled'] as bool?) ?? true,
      deviceId: (json['device_id'] as String?) ?? '',
      deviceName: (json['device_name'] as String?) ?? '',
      syncPin: (json['sync_pin'] as String?) ?? '',
      audioQuality: (json['audio_quality'] as String?) ?? 'auto',
      prefetchNextTrack: (json['prefetch_next_track'] as bool?) ?? true,
    );
  }
}

class ConfigStore extends ChangeNotifier {
  ConfigStore(this._configDir, this._config) {
    AppStrings.setLocale(AppLocale.fromCode(_config.locale));
  }

  final String _configDir;
  AppConfig _config;
  bool _saving = false;
  bool _dirty = false;
  Completer<void>? _pendingSave;

  AppConfig get config => _config;
  String get configDir => _configDir;
  String get filePath => p.join(_configDir, 'config.json');

  static Future<ConfigStore> open(String configDir) async {
    final dir = Directory(configDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(configDir, 'config.json'));
    AppConfig cfg = const AppConfig();
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          cfg = AppConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        }
      } catch (_) {
        // Fallback to default config if corrupted.
      }
    }
    return ConfigStore(configDir, cfg);
  }

  Future<void> update(AppConfig Function(AppConfig current) fn) async {
    _config = fn(_config);
    AppStrings.setLocale(AppLocale.fromCode(_config.locale));
    notifyListeners();
    _dirty = true;
    final completer = _pendingSave ??= Completer<void>();
    if (!_saving) {
      _saving = true;
      unawaited(_drainSaves());
    }
    return completer.future;
  }

  Future<void> _drainSaves() async {
    while (_dirty) {
      _dirty = false;
      final snapshot = _config;
      try {
        await _saveAtomic(snapshot);
      } catch (e, st) {
        final c = _pendingSave;
        _pendingSave = null;
        _saving = false;
        c?.completeError(e, st);
        return;
      }
    }
    final c = _pendingSave;
    _pendingSave = null;
    _saving = false;
    c?.complete();
  }

  Future<void> _saveAtomic(AppConfig cfg) async {
    final target = File(filePath);
    final tmp = File('$filePath.tmp');
    final encoded = const JsonEncoder.withIndent('  ').convert(cfg.toJson());
    await tmp.writeAsString(encoded);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }
}
