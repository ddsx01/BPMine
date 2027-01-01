import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:watcher/watcher.dart';

import '../../core/db/app_database.dart';
import '../../core/log_buffer.dart';

List<({String path, String title, String artist, int durationMs})> _readBatchMetadata(
  List<String> paths,
) {
  final out = <({String path, String title, String artist, int durationMs})>[];
  for (final filePath in paths) {
    String title = p.basenameWithoutExtension(filePath);
    String artist = 'Unknown Artist';
    int durationMs = 0;
    try {
      final meta = readMetadata(File(filePath), getImage: false);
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
    out.add((path: filePath, title: title, artist: artist, durationMs: durationMs));
  }
  return out;
}

String _localIdForPath(String path) =>
    'local_${sha1.convert(utf8.encode(path)).toString().substring(0, 16)}';

class LocalLibraryScanner {
  LocalLibraryScanner({
    required this.db,
    this.logs,
  });

  static const _supportedExts = {'.mp3', '.flac', '.m4a', '.opus', '.ogg', '.wav'};
  static const _batchSize = 24;

  final AppDatabase db;
  final LogBuffer? logs;
  final List<StreamSubscription<WatchEvent>> _watchers = [];

  Future<int> scanFolders(List<String> folders, {bool forceRescan = false}) async {
    final existingPaths = forceRescan
        ? const <String>{}
        : (await db.watchLocalSongs().first).map((s) => s.localPath).toSet();

    final toIndex = <String>[];
    for (final folder in folders) {
      final dir = Directory(folder.trim());
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!_supportedExts.contains(ext)) continue;
        if (!forceRescan && existingPaths.contains(entity.path)) continue;
        toIndex.add(entity.path);
      }
    }

    int count = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < toIndex.length; i += _batchSize) {
      final end = (i + _batchSize < toIndex.length) ? i + _batchSize : toIndex.length;
      final slice = toIndex.sublist(i, end);
      try {
        final parsed = await Isolate.run(() => _readBatchMetadata(slice));
        final entries = [
          for (final item in parsed)
            SongsCompanion.insert(
              id: _localIdForPath(item.path),
              title: item.title,
              artistsText: Value(item.artist),
              durationMs: Value(item.durationMs),
              isLocal: const Value(true),
              localPath: Value(item.path),
              createdAt: now,
            ),
        ];
        await db.upsertSongsBatch(entries);
        count += entries.length;
      } catch (e) {
        logs?.warn('local scan batch failed: $e');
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
        } else if (event.type == ChangeType.REMOVE) {
          db.deleteSongById(_localIdForPath(event.path)).catchError((_) {});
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
      final parsed = await Isolate.run(() => _readBatchMetadata([file.path]));
      if (parsed.isEmpty) return false;
      final item = parsed.first;
      await db.upsertSong(
        SongsCompanion.insert(
          id: _localIdForPath(item.path),
          title: item.title,
          artistsText: Value(item.artist),
          durationMs: Value(item.durationMs),
          isLocal: const Value(true),
          localPath: Value(item.path),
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
