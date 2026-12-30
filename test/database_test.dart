import 'package:bpmine/core/db/app_database.dart';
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
}
