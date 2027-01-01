import 'dart:async';
import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/cache/range_cache_server.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/stream/stream_resolver.dart';
import 'package:bpmine/player/player_controller.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _FakePlayerStream implements PlayerStream {
  final playingCtrl = StreamController<bool>.broadcast();
  final bufferingCtrl = StreamController<bool>.broadcast();
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final completedCtrl = StreamController<bool>.broadcast();
  final errorCtrl = StreamController<String>.broadcast();

  @override
  Stream<bool> get playing => playingCtrl.stream;
  @override
  Stream<bool> get buffering => bufferingCtrl.stream;
  @override
  Stream<Duration> get position => positionCtrl.stream;
  @override
  Stream<Duration> get duration => durationCtrl.stream;
  @override
  Stream<bool> get completed => completedCtrl.stream;
  @override
  Stream<String> get error => errorCtrl.stream;

  Future<void> close() async {
    await playingCtrl.close();
    await bufferingCtrl.close();
    await positionCtrl.close();
    await durationCtrl.close();
    await completedCtrl.close();
    await errorCtrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer implements Player {
  @override
  final _FakePlayerStream stream = _FakePlayerStream();
  @override
  PlatformPlayer? get platform => null;
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> seek(Duration duration) async {}
  @override
  Future<void> dispose() async => stream.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('PlayerController position ticks update positionNotifier without notifyListeners', () async {
    final dir = Directory.systemTemp.createTempSync('bpmine_opt_pos_');
    final db = AppDatabase(NativeDatabase.memory());
    final cfg = ConfigStore(dir.path, const AppConfig());
    final innertube = InnertubeClient();
    final resolver = StreamResolver(innertube: innertube);
    final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);
    final fake = _FakePlayer();
    final player = PlayerController(
      db: db,
      cacheServer: cache,
      configStore: cfg,
      mpvPlayer: fake,
    );

    var changeNotifies = 0;
    var posNotifies = 0;
    player.addListener(() => changeNotifies++);
    player.positionNotifier.addListener(() => posNotifies++);

    fake.stream.positionCtrl.add(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(changeNotifies, 0);
    expect(posNotifies, 1);
    expect(player.positionNotifier.value, const Duration(seconds: 2));

    // When UI is suspended, positionNotifier stops emitting until resumed.
    player.setUiSuspended(true);
    fake.stream.positionCtrl.add(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(changeNotifies, 0);
    expect(posNotifies, 1);
    expect(player.state.position, const Duration(seconds: 5));

    player.setUiSuspended(false);
    expect(player.positionNotifier.value, const Duration(seconds: 5));
    expect(posNotifies, 2);

    // Explicit seek still updates both positionNotifier and ChangeNotifier.
    await player.seek(const Duration(seconds: 10));
    expect(changeNotifies, 1);
    expect(player.positionNotifier.value, const Duration(seconds: 10));

    player.dispose();
    await cache.stop();
    await db.close();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('AppDatabase.getLibraryCounts returns accurate table counts', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.upsertSong(
      SongsCompanion.insert(
        id: 's1',
        title: 'Track 1',
        createdAt: 1000,
      ),
    );
    await db.upsertSong(
      SongsCompanion.insert(
        id: 's2',
        title: 'Track 2',
        artistsText: const Value('Artist'),
        createdAt: 2000,
      ),
    );
    await db.createPlaylist('Mix');
    await db.toggleArtistSubscription(name: 'Artist A', browseId: 'UCA');

    final counts = await db.getLibraryCounts();
    expect(counts.songs, 2);
    expect(counts.playlists, 1);
    expect(counts.artists, 1);

    await db.close();
  });

  test('RangeCacheServer.trimMemory clears hot RAM cache without errors', () async {
    final dir = Directory.systemTemp.createTempSync('bpmine_opt_cache_');
    final innertube = InnertubeClient();
    final resolver = StreamResolver(innertube: innertube);
    final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);

    cache.trimMemory();
    expect(cache.cachedTrackCount, 0);

    await cache.stop();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
}
