import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

class AppConfig {
  final String themeMode; // "dark" | "light"
  final int accentColor;
  final bool useDynamicAccent;
  final int audioCacheMaxBytes;
  final double volume;
  final double speed;
  final List<double> eqBands;
  final String eqPreset;
  final String youtubeCookiesPath;
  final String youtubeCookieHeader;
  final String proxyUrl;
  final List<String> localFolders;

  const AppConfig({
    this.themeMode = 'dark',
    this.accentColor = 0xFF1BA1E2,
    this.useDynamicAccent = false,
    this.audioCacheMaxBytes = 2 * 1024 * 1024 * 1024, // 2 GiB
    this.volume = 1.0,
    this.speed = 1.0,
    this.eqBands = const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
    this.eqPreset = 'Studio Flat',
    this.youtubeCookiesPath = '',
    this.youtubeCookieHeader = '',
    this.proxyUrl = '',
    this.localFolders = const [],
  });

  bool get isDark => themeMode != 'light';

  AppConfig copyWith({
    String? themeMode,
    int? accentColor,
    bool? useDynamicAccent,
    int? audioCacheMaxBytes,
    double? volume,
    double? speed,
    List<double>? eqBands,
    String? eqPreset,
    String? youtubeCookiesPath,
    String? youtubeCookieHeader,
    String? proxyUrl,
    List<String>? localFolders,
  }) {
    return AppConfig(
      themeMode: themeMode ?? this.themeMode,
      accentColor: accentColor ?? this.accentColor,
      useDynamicAccent: useDynamicAccent ?? this.useDynamicAccent,
      audioCacheMaxBytes: audioCacheMaxBytes ?? this.audioCacheMaxBytes,
      volume: volume ?? this.volume,
      speed: speed ?? this.speed,
      eqBands: eqBands ?? List<double>.from(this.eqBands),
      eqPreset: eqPreset ?? this.eqPreset,
      youtubeCookiesPath: youtubeCookiesPath ?? this.youtubeCookiesPath,
      youtubeCookieHeader: youtubeCookieHeader ?? this.youtubeCookieHeader,
      proxyUrl: proxyUrl ?? this.proxyUrl,
      localFolders: localFolders ?? List<String>.from(this.localFolders),
    );
  }

  Map<String, dynamic> toJson() => {
        'theme_mode': themeMode,
        'accent_color': accentColor,
        'use_dynamic_accent': useDynamicAccent,
        'audio_cache_max_bytes': audioCacheMaxBytes,
        'volume': volume,
        'speed': speed,
        'eq_bands': eqBands,
        'eq_preset': eqPreset,
        'youtube_cookies_path': youtubeCookiesPath,
        'youtube_cookie_header': youtubeCookieHeader,
        'proxy_url': proxyUrl,
        'local_folders': localFolders,
      };

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final rawBands = json['eq_bands'];
    List<double> bands = const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    if (rawBands is List && rawBands.length == 10) {
      bands = rawBands
          .map((e) => (e is num ? e.toDouble() : 0.5).clamp(0.0, 1.0))
          .toList();
    }
    final rawFolders = json['local_folders'];
    final folders = rawFolders is List
        ? rawFolders.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return AppConfig(
      themeMode: (json['theme_mode'] as String?) ?? 'dark',
      accentColor: (json['accent_color'] as num?)?.toInt() ?? 0xFF1BA1E2,
      useDynamicAccent: (json['use_dynamic_accent'] as bool?) ?? false,
      audioCacheMaxBytes:
          (json['audio_cache_max_bytes'] as num?)?.toInt() ?? 2 * 1024 * 1024 * 1024,
      volume: ((json['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      eqBands: bands,
      eqPreset: (json['eq_preset'] as String?) ?? 'Studio Flat',
      youtubeCookiesPath: (json['youtube_cookies_path'] as String?) ?? '',
      youtubeCookieHeader: (json['youtube_cookie_header'] as String?) ?? '',
      proxyUrl: (json['proxy_url'] as String?) ?? '',
      localFolders: folders,
    );
  }
}

class ConfigStore extends ChangeNotifier {
  ConfigStore(this._configDir, this._config);

  final String _configDir;
  AppConfig _config;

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
    notifyListeners();
    await _saveAtomic(_config);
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
