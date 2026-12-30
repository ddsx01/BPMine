import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

class Songs extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get artistsText => text().withDefault(const Constant(''))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  TextColumn get thumbnailUrl => text().withDefault(const Constant(''))();
  IntColumn get likedAt => integer().nullable()();
  IntColumn get totalPlayTimeMs => integer().withDefault(const Constant(0))();
  BoolColumn get explicit => boolean().withDefault(const Constant(false))();
  BoolColumn get isLocal => boolean().withDefault(const Constant(false))();
  TextColumn get localPath => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get browseId => text().nullable()();
  TextColumn get thumbnailUrl => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
}

class PlaylistSongs extends Table {
  IntColumn get playlistId => integer().references(Playlists, #id, onDelete: KeyAction.cascade)();
  TextColumn get songId => text().references(Songs, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {playlistId, songId};
}

class AudioFormats extends Table {
  TextColumn get songId => text().references(Songs, #id, onDelete: KeyAction.cascade)();
  IntColumn get itag => integer().withDefault(const Constant(0))();
  TextColumn get mimeType => text().withDefault(const Constant(''))();
  IntColumn get bitrate => integer().withDefault(const Constant(0))();
  IntColumn get contentLength => integer().withDefault(const Constant(0))();
  IntColumn get lastModified => integer().withDefault(const Constant(0))();
  RealColumn get loudnessDb => real().nullable()();

  @override
  Set<Column> get primaryKey => {songId};
}

class QueueItems extends Table {
  IntColumn get position => integer()();
  TextColumn get songId => text().references(Songs, #id, onDelete: KeyAction.cascade)();
  BoolColumn get isCurrent => boolean().withDefault(const Constant(false))();
  IntColumn get seekMs => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {position};
}

class SearchHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get query => text().unique()();
  IntColumn get searchedAt => integer()();
}

@DriftDatabase(tables: [Songs, Playlists, PlaylistSongs, AudioFormats, QueueItems, SearchHistory])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'bpmine_db');
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('''
            CREATE VIRTUAL TABLE IF NOT EXISTS songs_fts USING fts5(
              title,
              artists_text,
              content='songs',
              content_rowid='rowid'
            );
          ''');
          await customStatement('''
            CREATE TRIGGER IF NOT EXISTS songs_ai AFTER INSERT ON songs BEGIN
              INSERT INTO songs_fts(rowid, title, artists_text)
              VALUES (new.rowid, new.title, new.artists_text);
            END;
          ''');
          await customStatement('''
            CREATE TRIGGER IF NOT EXISTS songs_ad AFTER DELETE ON songs BEGIN
              INSERT INTO songs_fts(songs_fts, rowid, title, artists_text)
              VALUES ('delete', old.rowid, old.title, old.artists_text);
            END;
          ''');
          await customStatement('''
            CREATE TRIGGER IF NOT EXISTS songs_au AFTER UPDATE ON songs BEGIN
              INSERT INTO songs_fts(songs_fts, rowid, title, artists_text)
              VALUES ('delete', old.rowid, old.title, old.artists_text);
              INSERT INTO songs_fts(rowid, title, artists_text)
              VALUES (new.rowid, new.title, new.artists_text);
            END;
          ''');
        },
      );

  Stream<List<Song>> watchAllSongs() {
    return (select(songs)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch();
  }

  Stream<List<Song>> watchFavorites() {
    return (select(songs)
          ..where((t) => t.likedAt.isNotNull())
          ..orderBy([(t) => OrderingTerm.desc(t.likedAt)]))
        .watch();
  }

  Stream<List<Song>> watchLocalSongs() {
    return (select(songs)
          ..where((t) => t.isLocal.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.title)]))
        .watch();
  }

  Stream<List<Playlist>> watchPlaylists() {
    return (select(playlists)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch();
  }

  Future<void> upsertSong(SongsCompanion entry) async {
    await into(songs).insertOnConflictUpdate(entry);
  }

  Future<bool> toggleLiked(String songId) async {
    final existing = await (select(songs)..where((t) => t.id.equals(songId))).getSingleOrNull();
    if (existing == null) return false;
    final nextLiked = existing.likedAt == null ? DateTime.now().millisecondsSinceEpoch : null;
    await (update(songs)..where((t) => t.id.equals(songId)))
        .write(SongsCompanion(likedAt: Value(nextLiked)));
    return nextLiked != null;
  }

  Future<void> deleteSongById(String songId) async {
    await (delete(songs)..where((t) => t.id.equals(songId))).go();
  }

  Future<int> createPlaylist(String name) async {
    return into(playlists).insert(
      PlaylistsCompanion.insert(
        name: name.trim(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<List<Song>> searchLocalSongsFts(String query) async {
    final clean = query.trim().replaceAll('"', '');
    if (clean.isEmpty) return const [];
    final rows = await customSelect(
      '''
      SELECT s.* FROM songs s
      JOIN songs_fts f ON f.rowid = s.rowid
      WHERE songs_fts MATCH ?
      LIMIT 50
      ''',
      variables: [Variable.withString('$clean*')],
      readsFrom: {songs},
    ).get();
    return rows.map((r) => songs.map(r.data)).toList();
  }
}
