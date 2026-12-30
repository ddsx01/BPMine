import 'dart:async';
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:watcher/watcher.dart';
import 'dart:convert';

import '../../core/db/app_database.dart';
import '../../core/log_buffer.dart';

class LocalLibraryScanner {
  LocalLibraryScanner({
    required this.db,
    this.logs,
  });

  static const _supportedExts = {'.mp3', '.flac', '.m4a', '.opus', '.ogg', '.wav'};

  final AppDatabase db;
  final LogBuffer? logs;
  final List<StreamSubscription<WatchEvent>> _watchers = [];

  Future<int> scanFolders(List<String> folders) async {
    int count = 0;
    for (final folder in folders) {
      final dir = Directory(folder.trim());
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!_supportedExts.contains(ext)) continue;
        if (await _indexFile(entity)) {
          count++;
        }
      }
    }
    logs?.info('local scan indexed $count tracks');
    return count;
  }

  void watchFolders(List<String> folders) {
    disposeWatchers();
    for (final folder in folders) {
      final dir = Directory(folder.trim());
      if (!dir.existsSync()) continue;
      final watcher = DirectoryWatcher(dir.path);
      final sub = watcher.events.listen((event) {
        final ext = p.extension(event.path).toLowerCase();
        if (!_supportedExts.contains(ext)) return;
        if (event.type == ChangeType.ADD || event.type == ChangeType.MODIFY) {
          _indexFile(File(event.path));
        }
      });
      _watchers.add(sub);
    }
  }

  void disposeWatchers() {
    for (final sub in _watchers) {
      sub.cancel();
    }
    _watchers.clear();
  }

  Future<bool> _indexFile(File file) async {
    try {
      String title = p.basenameWithoutExtension(file.path);
      String artist = 'Unknown Artist';
      int durationMs = 0;

      try {
        final meta = readMetadata(file, getImage: false);
        if (meta.title != null && meta.title!.trim().isNotEmpty) {
          title = meta.title!.trim();
        }
        if (meta.artist != null && meta.artist!.trim().isNotEmpty) {
          artist = meta.artist!.trim();
        }
        if (meta.duration != null) {
          durationMs = meta.duration!.inMilliseconds;
        }
      } catch (_) {}

      final id = 'local_${sha1.convert(utf8.encode(file.path)).toString().substring(0, 16)}';
      await db.upsertSong(
        SongsCompanion.insert(
          id: id,
          title: title,
          artistsText: Value(artist),
          durationMs: Value(durationMs),
          isLocal: const Value(true),
          localPath: Value(file.path),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return true;
    } catch (e) {
      logs?.warn('failed to index ${file.path}: $e');
      return false;
    }
  }
}
