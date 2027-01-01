import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../data/innertube/innertube_client.dart';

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

class SubscribedArtists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get subtitle => text().withDefault(const Constant(''))();
  TextColumn get thumbnailUrl => text().withDefault(const Constant(''))();
  IntColumn get subscribedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Songs,
    Playlists,
    PlaylistSongs,
    AudioFormats,
    QueueItems,
    SearchHistory,
    SubscribedArtists,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'bpmine_db');
  }

  @override
  int get schemaVersion => 2;

  /// Returns lightweight counts for songs, playlists, and subscribed artists
  /// without materializing full table rows.
  Future<({int songs, int playlists, int artists})> getLibraryCounts() async {
    final row = await customSelect(
      '''
      SELECT
        (SELECT COUNT(*) FROM songs) AS songs,
        (SELECT COUNT(*) FROM playlists) AS playlists,
        (SELECT COUNT(*) FROM subscribed_artists) AS artists
      ''',
    ).getSingle();
    return (
      songs: row.read<int>('songs'),
      playlists: row.read<int>('playlists'),
      artists: row.read<int>('artists'),
    );
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(subscribedArtists);
          }
        },
        beforeOpen: (details) async {
          final isMobile = Platform.isAndroid || Platform.isIOS;
          for (final pragma in [
            'PRAGMA foreign_keys = ON;',
            'PRAGMA journal_mode = WAL;',
            'PRAGMA synchronous = NORMAL;',
            'PRAGMA temp_store = MEMORY;',
            isMobile ? 'PRAGMA cache_size = -4000;' : 'PRAGMA cache_size = -8000;',
            isMobile ? 'PRAGMA mmap_size = 16777216;' : 'PRAGMA mmap_size = 33554432;',
          ]) {
            try {
              await customStatement(pragma);
            } catch (_) {}
          }
          for (final idxSql in const [
            'CREATE INDEX IF NOT EXISTS idx_songs_created_at ON songs(created_at DESC);',
            'CREATE INDEX IF NOT EXISTS idx_songs_liked_at ON songs(liked_at DESC) WHERE liked_at IS NOT NULL;',
            'CREATE INDEX IF NOT EXISTS idx_songs_is_local_title ON songs(is_local, title);',
            'CREATE INDEX IF NOT EXISTS idx_playlist_songs_pos ON playlist_songs(playlist_id, position);',
            'CREATE INDEX IF NOT EXISTS idx_search_history_at ON search_history(searched_at DESC);',
          ]) {
            try {
              await customStatement(idxSql);
            } catch (_) {}
          }
        },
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

  Future<void> upsertSongsBatch(List<SongsCompanion> entries) async {
    if (entries.isEmpty) return;
    await batch((b) {
      b.insertAllOnConflictUpdate(songs, entries);
    });
  }

  Future<void> optimizeStorage() async {
    for (final sql in const ['PRAGMA optimize;', 'PRAGMA wal_checkpoint(TRUNCATE);']) {
      try {
        await customStatement(sql);
      } catch (_) {}
    }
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

  Future<void> deleteSongsByIds(List<String> songIds) async {
    if (songIds.isEmpty) return;
    await (delete(songs)..where((t) => t.id.isIn(songIds))).go();
  }

  Future<void> likeSongs(List<String> songIds) async {
    if (songIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (update(songs)..where((t) => t.id.isIn(songIds) & t.likedAt.isNull()))
        .write(SongsCompanion(likedAt: Value(now)));
  }

  Future<void> incrementPlayTime(String songId, int deltaMs) async {
    if (songId.isEmpty || deltaMs <= 0) return;
    await customUpdate(
      'UPDATE songs SET total_play_time_ms = total_play_time_ms + ? WHERE id = ?',
      variables: [Variable.withInt(deltaMs), Variable.withString(songId)],
      updates: {songs},
    );
  }

  Stream<Map<int, ({int count, String coverUrl})>> watchPlaylistStats() {
    final query = select(playlistSongs).join([
      innerJoin(songs, songs.id.equalsExp(playlistSongs.songId)),
    ])
      ..orderBy([OrderingTerm.asc(playlistSongs.position)]);
    return query.watch().map((rows) {
      final out = <int, ({int count, String coverUrl})>{};
      for (final row in rows) {
        final ps = row.readTable(playlistSongs);
        final s = row.readTable(songs);
        final prev = out[ps.playlistId];
        final cover = (prev != null && prev.coverUrl.isNotEmpty)
            ? prev.coverUrl
            : s.thumbnailUrl;
        out[ps.playlistId] = (count: (prev?.count ?? 0) + 1, coverUrl: cover);
      }
      return out;
    });
  }

  Future<int> createPlaylist(String name) async {
    return into(playlists).insert(
      PlaylistsCompanion.insert(
        name: name.trim(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> renamePlaylist(int playlistId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await (update(playlists)..where((t) => t.id.equals(playlistId)))
        .write(PlaylistsCompanion(name: Value(trimmed)));
  }

  Future<void> deletePlaylist(int playlistId) async {
    await (delete(playlists)..where((t) => t.id.equals(playlistId))).go();
  }

  Stream<List<Song>> watchPlaylistSongs(int playlistId) {
    final query = select(songs).join([
      innerJoin(playlistSongs, playlistSongs.songId.equalsExp(songs.id)),
    ])
      ..where(playlistSongs.playlistId.equals(playlistId))
      ..orderBy([OrderingTerm.asc(playlistSongs.position)]);
    return query.watch().map((rows) => rows.map((r) => r.readTable(songs)).toList());
  }

  Future<int> _nextPlaylistPosition(int playlistId) async {
    final row = await (select(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId))
          ..orderBy([(t) => OrderingTerm.desc(t.position)])
          ..limit(1))
        .getSingleOrNull();
    return (row?.position ?? -1) + 1;
  }

  Future<void> addSongToPlaylist(int playlistId, Song song) async {
    await upsertSong(
      SongsCompanion.insert(
        id: song.id,
        title: song.title,
        artistsText: Value(song.artistsText),
        durationMs: Value(song.durationMs),
        thumbnailUrl: Value(song.thumbnailUrl),
        likedAt: Value(song.likedAt),
        totalPlayTimeMs: Value(song.totalPlayTimeMs),
        explicit: Value(song.explicit),
        isLocal: Value(song.isLocal),
        localPath: Value(song.localPath),
        createdAt: song.createdAt,
      ),
    );
    final pos = await _nextPlaylistPosition(playlistId);
    await into(playlistSongs).insert(
      PlaylistSongsCompanion.insert(
        playlistId: playlistId,
        songId: song.id,
        position: pos,
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Future<void> addTracksToPlaylist(int playlistId, List<TrackItem> tracks) async {
    if (tracks.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var pos = await _nextPlaylistPosition(playlistId);
    final songEntries = [
      for (final tr in tracks)
        SongsCompanion.insert(
          id: tr.id,
          title: tr.title,
          artistsText: Value(tr.artists),
          durationMs: Value(tr.durationMs),
          thumbnailUrl: Value(tr.thumbnailUrl),
          explicit: Value(tr.explicit),
          isLocal: Value(tr.isLocal),
          localPath: Value(tr.localPath),
          createdAt: now,
        ),
    ];
    final linkEntries = [
      for (final tr in tracks)
        PlaylistSongsCompanion.insert(
          playlistId: playlistId,
          songId: tr.id,
          position: pos++,
        ),
    ];
    await batch((b) {
      b.insertAll(songs, songEntries, mode: InsertMode.insertOrIgnore);
      b.insertAll(playlistSongs, linkEntries, mode: InsertMode.insertOrIgnore);
    });
  }

  Future<void> removeSongFromPlaylist(int playlistId, String songId) async {
    await (delete(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId) & t.songId.equals(songId)))
        .go();
  }

  Future<void> saveQueue(List<TrackItem> queue, int currentIndex, int seekMs) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final songEntries = [
      for (final tr in queue)
        SongsCompanion.insert(
          id: tr.id,
          title: tr.title,
          artistsText: Value(tr.artists),
          durationMs: Value(tr.durationMs),
          thumbnailUrl: Value(tr.thumbnailUrl),
          explicit: Value(tr.explicit),
          isLocal: Value(tr.isLocal),
          localPath: Value(tr.localPath),
          createdAt: now,
        ),
    ];
    final queueEntries = [
      for (var i = 0; i < queue.length; i++)
        QueueItemsCompanion.insert(
          position: Value(i),
          songId: queue[i].id,
          isCurrent: Value(i == currentIndex),
          seekMs: Value(i == currentIndex ? seekMs : 0),
        ),
    ];
    await transaction(() async {
      await delete(queueItems).go();
      if (queue.isEmpty) return;
      await batch((b) {
        b.insertAll(songs, songEntries, mode: InsertMode.insertOrIgnore);
        b.insertAll(queueItems, queueEntries);
      });
    });
  }

  Future<({List<TrackItem> queue, int currentIndex, int seekMs})> loadQueue() async {
    final rows = await (select(queueItems).join([
      innerJoin(songs, songs.id.equalsExp(queueItems.songId)),
    ])
          ..orderBy([OrderingTerm.asc(queueItems.position)]))
        .get();
    final queue = <TrackItem>[];
    int currentIndex = -1;
    int seekMs = 0;
    for (var i = 0; i < rows.length; i++) {
      final qi = rows[i].readTable(queueItems);
      final s = rows[i].readTable(songs);
      queue.add(TrackItem(
        id: s.id,
        title: s.title,
        artists: s.artistsText,
        durationMs: s.durationMs,
        thumbnailUrl: s.thumbnailUrl,
        isLocal: s.isLocal,
        localPath: s.localPath,
        explicit: s.explicit,
      ));
      if (qi.isCurrent) {
        currentIndex = i;
        seekMs = qi.seekMs;
      }
    }
    if (queue.isNotEmpty && currentIndex < 0) {
      currentIndex = 0;
    }
    return (queue: queue, currentIndex: currentIndex, seekMs: seekMs);
  }

  Stream<List<SearchHistoryData>> watchSearchHistory({int limit = 12}) {
    return (select(searchHistory)
          ..orderBy([(t) => OrderingTerm.desc(t.searchedAt)])
          ..limit(limit))
        .watch();
  }

  Future<void> addSearchHistory(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    await into(searchHistory).insert(
      SearchHistoryCompanion.insert(
        query: clean,
        searchedAt: DateTime.now().millisecondsSinceEpoch,
      ),
      onConflict: DoUpdate(
        (old) => SearchHistoryCompanion(
          searchedAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
        target: [searchHistory.query],
      ),
    );
  }

  Future<void> removeSearchHistory(String query) async {
    await (delete(searchHistory)..where((t) => t.query.equals(query))).go();
  }

  Future<void> clearSearchHistory() async {
    await delete(searchHistory).go();
  }

  /// Builds a safe, column-scoped FTS5 MATCH query from arbitrary user text.
  static String buildFtsQuery(String raw, {LocalSearchField field = LocalSearchField.all}) {
    final matches = RegExp(r'[\p{L}\p{N}_]+', unicode: true).allMatches(raw);
    if (matches.isEmpty) return '';
    final prefix = switch (field) {
      LocalSearchField.all => '',
      LocalSearchField.title => 'title:',
      LocalSearchField.artist => 'artists_text:',
    };
    return matches.map((m) => '$prefix"${m.group(0)}"*').join(' ');
  }

  Future<List<Song>> searchLocalSongsFts(
    String query, {
    int? limit,
    LocalSearchField field = LocalSearchField.all,
  }) async {
    final ftsQuery = buildFtsQuery(query, field: field);
    if (ftsQuery.isEmpty) return const [];
    final sql = StringBuffer('''
      SELECT s.* FROM songs s
      JOIN songs_fts f ON f.rowid = s.rowid
      WHERE songs_fts MATCH ?
      ''');
    final vars = <Variable<Object>>[Variable.withString(ftsQuery)];
    if (limit != null) {
      sql.write('LIMIT ?');
      vars.add(Variable.withInt(limit));
    }
    final rows = await customSelect(
      sql.toString(),
      variables: vars,
      readsFrom: {songs},
    ).get();
    return rows.map((r) => songs.map(r.data)).toList();
  }

  static String artistKey({String browseId = '', required String name}) {
    final bid = browseId.trim();
    if (bid.startsWith('UC')) return bid;
    return 'name:${name.trim().toLowerCase()}';
  }

  Stream<List<SubscribedArtist>> watchSubscribedArtists() {
    return (select(subscribedArtists)
          ..orderBy([(t) => OrderingTerm.desc(t.subscribedAt)]))
        .watch();
  }

  Stream<bool> watchIsSubscribed({String browseId = '', required String name}) {
    final key = artistKey(browseId: browseId, name: name);
    final lowerName = name.trim().toLowerCase();
    return watchSubscribedArtists().map(
      (list) => list.any(
        (a) => a.id == key || (lowerName.isNotEmpty && a.name.trim().toLowerCase() == lowerName),
      ),
    );
  }

  Future<bool> toggleArtistSubscription({
    required String name,
    String browseId = '',
    String subtitle = '',
    String thumbnailUrl = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;
    final key = artistKey(browseId: browseId, name: cleanName);
    final lowerName = cleanName.toLowerCase();

    final all = await select(subscribedArtists).get();
    final matches = all
        .where((a) => a.id == key || a.name.trim().toLowerCase() == lowerName)
        .toList();
    if (matches.isNotEmpty) {
      for (final m in matches) {
        await (delete(subscribedArtists)..where((t) => t.id.equals(m.id))).go();
      }
      return false;
    }

    await into(subscribedArtists).insertOnConflictUpdate(
      SubscribedArtistsCompanion.insert(
        id: key,
        name: cleanName,
        subtitle: Value(subtitle),
        thumbnailUrl: Value(thumbnailUrl),
        subscribedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    return true;
  }

  Future<void> upsertSubscribedArtist(SubscribedArtist artist) async {
    await into(subscribedArtists).insertOnConflictUpdate(
      SubscribedArtistsCompanion.insert(
        id: artist.id,
        name: artist.name,
        subtitle: Value(artist.subtitle),
        thumbnailUrl: Value(artist.thumbnailUrl),
        subscribedAt: artist.subscribedAt,
      ),
    );
  }

  Future<void> removeSubscribedArtist(String id) async {
    await (delete(subscribedArtists)..where((t) => t.id.equals(id))).go();
  }
}

enum LocalSearchField { all, title, artist }
