import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import 'config_store.dart';
import 'db/app_database.dart';
import 'l10n/app_strings.dart';

/// Exports and imports the local BPMine library (songs, likes, playlists,
/// subscribed artists, and non-sensitive settings) as a portable JSON file.
class BackupService {
  static const defaultFileName = 'bpmine_backup.json';

  static String defaultBackupPath(String configDir) {
    return p.join(configDir, 'backups', defaultFileName);
  }

  static Future<Map<String, dynamic>> buildBackupMap(
    AppDatabase db,
    AppConfig cfg,
  ) async {
    final songs = await db.watchAllSongs().first;
    final playlists = await db.watchPlaylists().first;
    final artists = await db.watchSubscribedArtists().first;

    final plJson = <Map<String, dynamic>>[];
    for (final pl in playlists) {
      final plSongs = await db.watchPlaylistSongs(pl.id).first;
      plJson.add({
        'name': pl.name,
        'thumbnail_url': pl.thumbnailUrl,
        'created_at': pl.createdAt,
        'song_ids': plSongs.map((s) => s.id).toList(),
      });
    }

    return {
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'songs': songs
          .map((s) => {
                'id': s.id,
                'title': s.title,
                'artists_text': s.artistsText,
                'duration_ms': s.durationMs,
                'thumbnail_url': s.thumbnailUrl,
                'liked_at': s.likedAt,
                'total_play_time_ms': s.totalPlayTimeMs,
                'explicit': s.explicit,
                'is_local': s.isLocal,
                'local_path': s.localPath,
                'created_at': s.createdAt,
              })
          .toList(),
      'playlists': plJson,
      'subscribed_artists': artists
          .map((a) => {
                'id': a.id,
                'name': a.name,
                'subtitle': a.subtitle,
                'thumbnail_url': a.thumbnailUrl,
                'subscribed_at': a.subscribedAt,
              })
          .toList(),
      'settings': {
        'theme_mode': cfg.themeMode,
        'accent_color': cfg.accentColor,
        'use_dynamic_accent': cfg.useDynamicAccent,
        'audio_cache_max_bytes': cfg.audioCacheMaxBytes,
        'seek_step_seconds': cfg.seekStepSeconds,
        'auto_radio': cfg.autoRadio,
        'restore_queue_on_start': cfg.restoreQueueOnStart,
        'animations_enabled': cfg.animationsEnabled,
        'show_visualizer': cfg.showVisualizer,
      },
    };
  }

  static Future<String> exportToFile({
    required AppDatabase db,
    required ConfigStore configStore,
  }) async {
    final targetPath = defaultBackupPath(configStore.configDir);
    final dir = Directory(p.dirname(targetPath));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final data = await buildBackupMap(db, configStore.config);
    final encoded = const JsonEncoder.withIndent('  ').convert(data);
    final tmp = File('$targetPath.tmp');
    await tmp.writeAsString(encoded);
    final target = File(targetPath);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
    return targetPath;
  }

  static Future<({int songs, int playlists, int artists})> importFromMap(
    Map<String, dynamic> data,
    AppDatabase db,
  ) async {
    return db.transaction(() async {
      int songCount = 0;
      int playlistCount = 0;
      int artistCount = 0;

      final existingList = await db.select(db.songs).get();
      final existingById = <String, Song>{
        for (final s in existingList) s.id: s,
      };
      final songById = <String, Song>{};

      final rawSongs = (data['songs'] as List?) ?? const [];
      for (final item in rawSongs.whereType<Map<String, dynamic>>()) {
        final id = (item['id'] as String?) ?? '';
        final title = (item['title'] as String?) ?? '';
        if (id.isEmpty || title.isEmpty) continue;
        final existing = existingById[id];
        final now = DateTime.now().millisecondsSinceEpoch;
        final remoteLikedAt = (item['liked_at'] as num?)?.toInt();
        final mergedLikedAt = existing?.likedAt ?? remoteLikedAt;
        final remotePlayTime = (item['total_play_time_ms'] as num?)?.toInt() ?? 0;
        final mergedPlayTime = math.max(existing?.totalPlayTimeMs ?? 0, remotePlayTime);
        final keepLocal = existing != null && existing.localPath.isNotEmpty;
        final mergedIsLocal =
            keepLocal ? existing.isLocal : ((item['is_local'] as bool?) ?? false);
        final mergedLocalPath =
            keepLocal ? existing.localPath : ((item['local_path'] as String?) ?? '');
        final mergedCreatedAt = existing?.createdAt ?? ((item['created_at'] as num?)?.toInt() ?? now);
        final mergedArtists = (item['artists_text'] as String?)?.isNotEmpty == true
            ? (item['artists_text'] as String)
            : (existing?.artistsText ?? '');
        final mergedDuration = (item['duration_ms'] as num?)?.toInt() ?? 0;
        final finalDuration =
            mergedDuration > 0 ? mergedDuration : (existing?.durationMs ?? 0);
        final remoteThumb = (item['thumbnail_url'] as String?) ?? '';
        final mergedThumb =
            remoteThumb.isNotEmpty ? remoteThumb : (existing?.thumbnailUrl ?? '');
        final mergedExplicit =
            (existing?.explicit ?? false) || ((item['explicit'] as bool?) ?? false);

        final merged = Song(
          id: id,
          title: title,
          artistsText: mergedArtists,
          durationMs: finalDuration,
          thumbnailUrl: mergedThumb,
          likedAt: mergedLikedAt,
          totalPlayTimeMs: mergedPlayTime,
          explicit: mergedExplicit,
          isLocal: mergedIsLocal,
          localPath: mergedLocalPath,
          createdAt: mergedCreatedAt,
        );
        await db.upsertSong(
          SongsCompanion.insert(
            id: merged.id,
            title: merged.title,
            artistsText: Value(merged.artistsText),
            durationMs: Value(merged.durationMs),
            thumbnailUrl: Value(merged.thumbnailUrl),
            likedAt: Value(merged.likedAt),
            totalPlayTimeMs: Value(merged.totalPlayTimeMs),
            explicit: Value(merged.explicit),
            isLocal: Value(merged.isLocal),
            localPath: Value(merged.localPath),
            createdAt: merged.createdAt,
          ),
        );
        songById[id] = merged;
        existingById[id] = merged;
        songCount++;
      }

      final existingPlaylists = await db.watchPlaylists().first;
      final plIdByName = <String, int>{
        for (final pl in existingPlaylists) pl.name.toLowerCase(): pl.id,
      };

      final rawPlaylists = (data['playlists'] as List?) ?? const [];
      for (final item in rawPlaylists.whereType<Map<String, dynamic>>()) {
        final name = ((item['name'] as String?) ?? '').trim();
        if (name.isEmpty) continue;
        final key = name.toLowerCase();
        final plId = plIdByName[key] ?? await db.createPlaylist(name);
        plIdByName[key] = plId;
        final rawIds = (item['song_ids'] as List?) ?? const [];
        for (final sid in rawIds.whereType<String>()) {
          final song = songById[sid] ?? existingById[sid];
          if (song != null) {
            await db.addSongToPlaylist(plId, song);
          }
        }
        playlistCount++;
      }

      final rawArtists = (data['subscribed_artists'] as List?) ?? const [];
      for (final item in rawArtists.whereType<Map<String, dynamic>>()) {
        final id = (item['id'] as String?) ?? '';
        final name = (item['name'] as String?) ?? '';
        if (id.isEmpty || name.isEmpty) continue;
        await db.upsertSubscribedArtist(
          SubscribedArtist(
            id: id,
            name: name,
            subtitle: (item['subtitle'] as String?) ?? '',
            thumbnailUrl: (item['thumbnail_url'] as String?) ?? '',
            subscribedAt:
                (item['subscribed_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
          ),
        );
        artistCount++;
      }

      return (songs: songCount, playlists: playlistCount, artists: artistCount);
    });
  }

  static Future<({int songs, int playlists, int artists})> importFromFile({
    required String path,
    required AppDatabase db,
  }) async {
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException(tr('Backup file not found', 'Файл резервной копии не найден'));
    }
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return importFromMap(decoded, db);
  }
}
