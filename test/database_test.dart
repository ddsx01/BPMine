import 'package:bpmine/core/backup_service.dart';
import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppDatabase supports upsert, like toggle, playlist, FTS5 search, and delete', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      await db.upsertSong(
        SongsCompanion.insert(
          id: 'song_1',
          title: 'Midnight Telemetry',
          artistsText: const Value('Solaris Echo'),
          durationMs: const Value(258000),
          createdAt: 1700000000000,
        ),
      );

      final all = await db.watchAllSongs().first;
      expect(all.length, 1);
      expect(all.first.title, 'Midnight Telemetry');

      final liked = await db.toggleLiked('song_1');
      expect(liked, isTrue);
      final favs = await db.watchFavorites().first;
      expect(favs.length, 1);

      final plId = await db.createPlaylist('Night Drive');
      expect(plId, greaterThan(0));
      final pls = await db.watchPlaylists().first;
      expect(pls.first.name, 'Night Drive');

      final hits = await db.searchLocalSongsFts('Solaris');
      expect(hits.length, 1);
      expect(hits.first.id, 'song_1');

      await db.deleteSongById('song_1');
      expect(await db.watchAllSongs().first, isEmpty);
    } finally {
      await db.close();
    }
  });

  test('AppDatabase supports playlist songs, queue persistence, and search history', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      const tr = TrackItem(id: 'yt1', title: 'Track One', artists: 'Artist A', durationMs: 180000);
      final plId = await db.createPlaylist('Favorites Mix');
      await db.addTracksToPlaylist(plId, [tr]);

      final plSongs = await db.watchPlaylistSongs(plId).first;
      expect(plSongs.length, 1);
      expect(plSongs.first.title, 'Track One');

      await db.renamePlaylist(plId, 'Night Mix');
      expect((await db.watchPlaylists().first).first.name, 'Night Mix');

      await db.saveQueue([tr], 0, 12345);
      final loaded = await db.loadQueue();
      expect(loaded.queue.length, 1);
      expect(loaded.currentIndex, 0);
      expect(loaded.seekMs, 12345);

      await db.removeSongFromPlaylist(plId, 'yt1');
      expect(await db.watchPlaylistSongs(plId).first, isEmpty);
      await db.deletePlaylist(plId);
      expect(await db.watchPlaylists().first, isEmpty);

      await db.addSearchHistory('synthwave');
      await db.addSearchHistory('phonk');
      final hist = await db.watchSearchHistory().first;
      expect(hist.length, 2);
      expect(hist.first.query, 'phonk');

      await db.removeSearchHistory('phonk');
      expect((await db.watchSearchHistory().first).length, 1);
      await db.clearSearchHistory();
      expect(await db.watchSearchHistory().first, isEmpty);
    } finally {
      await db.close();
    }
  });

  test('AppDatabase.buildFtsQuery sanitizes punctuation and scopes columns', () async {
    expect(
      AppDatabase.buildFtsQuery('lo-fi (chill) & beats', field: LocalSearchField.all),
      '"lo"* "fi"* "chill"* "beats"*',
    );
    expect(
      AppDatabase.buildFtsQuery('Night Drive', field: LocalSearchField.title),
      'title:"Night"* title:"Drive"*',
    );
    expect(
      AppDatabase.buildFtsQuery('Daft Punk', field: LocalSearchField.artist),
      'artists_text:"Daft"* artists_text:"Punk"*',
    );
    expect(AppDatabase.buildFtsQuery('---'), '');

    final db = AppDatabase(NativeDatabase.memory());
    try {
      await db.upsertSong(
        SongsCompanion.insert(
          id: 's1',
          title: 'Echoes of Dawn',
          artistsText: const Value('Solaris'),
          createdAt: 1700000000000,
        ),
      );
      await db.upsertSong(
        SongsCompanion.insert(
          id: 's2',
          title: 'Solaris Theme',
          artistsText: const Value('Kavinsky'),
          createdAt: 1700000000001,
        ),
      );

      final byTitle = await db.searchLocalSongsFts('Solaris', field: LocalSearchField.title);
      expect(byTitle.map((s) => s.id).toList(), ['s2']);

      final byArtist = await db.searchLocalSongsFts('Solaris', field: LocalSearchField.artist);
      expect(byArtist.map((s) => s.id).toList(), ['s1']);
    } finally {
      await db.close();
    }
  });

  test('AppDatabase supports artist subscriptions toggle, lookup, and removal', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      expect(await db.watchSubscribedArtists().first, isEmpty);

      final subbed = await db.toggleArtistSubscription(
        name: 'Daft Punk',
        browseId: 'UC_daft',
        subtitle: '22M monthly listeners',
        thumbnailUrl: 'https://example.com/daft.jpg',
      );
      expect(subbed, isTrue);

      final list = await db.watchSubscribedArtists().first;
      expect(list.length, 1);
      expect(list.first.id, 'UC_daft');
      expect(await db.watchIsSubscribed(browseId: 'UC_daft', name: 'Daft Punk').first, isTrue);
      expect(await db.watchIsSubscribed(name: 'daft punk').first, isTrue);

      final unsubbed = await db.toggleArtistSubscription(name: 'daft punk');
      expect(unsubbed, isFalse);
      expect(await db.watchSubscribedArtists().first, isEmpty);

      await db.toggleArtistSubscription(name: 'Justice', browseId: 'UC_justice');
      await db.removeSubscribedArtist('UC_justice');
      expect(await db.watchSubscribedArtists().first, isEmpty);
    } finally {
      await db.close();
    }
  });

  test('BackupService exports and imports songs, playlists, and subscriptions', () async {
    final src = AppDatabase(NativeDatabase.memory());
    final dst = AppDatabase(NativeDatabase.memory());
    try {
      const tr = TrackItem(id: 'bk1', title: 'Solar Drift', artists: 'Aether', durationMs: 210000);
      final plId = await src.createPlaylist('Roadtrip');
      await src.addTracksToPlaylist(plId, [tr]);
      await src.toggleLiked('bk1');
      await src.toggleArtistSubscription(name: 'Aether', browseId: 'UC_aether');

      final map = await BackupService.buildBackupMap(src, const AppConfig());
      expect(map.containsKey('youtube_cookie_header'), isFalse);

      final res = await BackupService.importFromMap(map, dst);
      expect(res.songs, 1);
      expect(res.playlists, 1);
      expect(res.artists, 1);

      expect((await dst.watchFavorites().first).length, 1);
      expect((await dst.watchSubscribedArtists().first).first.id, 'UC_aether');
      final dstPl = await dst.watchPlaylists().first;
      expect(dstPl.first.name, 'Roadtrip');
      expect((await dst.watchPlaylistSongs(dstPl.first.id).first).first.id, 'bk1');
    } finally {
      await src.close();
      await dst.close();
    }
  });

  test('AppDatabase supports play time, playlist stats, and batch like/delete', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      const t1 = TrackItem(id: 'b1', title: 'Track 1', artists: 'A', thumbnailUrl: 'http://x/1.jpg');
      const t2 = TrackItem(id: 'b2', title: 'Track 2', artists: 'B');
      final plId = await db.createPlaylist('Batch');
      await db.addTracksToPlaylist(plId, [t1, t2]);

      await db.incrementPlayTime('b1', 12000);
      await db.incrementPlayTime('b1', 8000);
      final all = await db.watchAllSongs().first;
      expect(all.firstWhere((s) => s.id == 'b1').totalPlayTimeMs, 20000);

      final stats = await db.watchPlaylistStats().first;
      expect(stats[plId]?.count, 2);
      expect(stats[plId]?.coverUrl, 'http://x/1.jpg');

      await db.likeSongs(['b1', 'b2']);
      expect((await db.watchFavorites().first).length, 2);

      await db.deleteSongsByIds(['b1', 'b2']);
      expect(await db.watchAllSongs().first, isEmpty);
    } finally {
      await db.close();
    }
  });

  test('AppDatabase.upsertSongsBatch, optimizeStorage, and saveQueue preserve likes & play time',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.upsertSongsBatch([
        SongsCompanion.insert(
          id: 'q1',
          title: 'Song Q1',
          artistsText: const Value('Artist Q'),
          likedAt: Value(now),
          totalPlayTimeMs: const Value(42000),
          createdAt: now,
        ),
        SongsCompanion.insert(
          id: 'q2',
          title: 'Song Q2',
          createdAt: now,
        ),
      ]);

      // saveQueue uses insertOrIgnore, so existing likedAt & totalPlayTimeMs must remain intact.
      await db.saveQueue(
        const [
          TrackItem(id: 'q1', title: 'Song Q1', artists: 'Artist Q'),
          TrackItem(id: 'q2', title: 'Song Q2'),
        ],
        0,
        1500,
      );

      final all = await db.watchAllSongs().first;
      final q1 = all.firstWhere((s) => s.id == 'q1');
      expect(q1.likedAt, now);
      expect(q1.totalPlayTimeMs, 42000);

      await db.optimizeStorage();
    } finally {
      await db.close();
    }
  });
}
