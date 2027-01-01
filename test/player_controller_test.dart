import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/cache/range_cache_server.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/stream/stream_resolver.dart';
import 'package:bpmine/player/player_controller.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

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

  void closeAll() {
    playingCtrl.close();
    bufferingCtrl.close();
    positionCtrl.close();
    durationCtrl.close();
    completedCtrl.close();
    errorCtrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer implements Player {
  @override
  final _FakePlayerStream stream = _FakePlayerStream();

  final List<String> openedUris = [];
  int stopCalls = 0;
  int playOrPauseCalls = 0;

  @override
  PlatformPlayer? get platform => null;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (playable is Media) {
      openedUris.add(playable.uri);
    }
    stream.playingCtrl.add(play);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    stream.playingCtrl.add(false);
  }

  @override
  Future<void> play() async {
    stream.playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    stream.playingCtrl.add(false);
  }

  @override
  Future<void> playOrPause() async {
    playOrPauseCalls++;
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> dispose() async {
    stream.closeAll();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ConfigurableResolver extends StreamResolver {
  _ConfigurableResolver() : super(innertube: InnertubeClient());

  Future<ResolvedStream> Function(String videoId)? handler;
  int resolveCalls = 0;

  @override
  Future<ResolvedStream> resolve(String videoId) async {
    resolveCalls++;
    final fn = handler;
    if (fn != null) return fn(videoId);
    return ResolvedStream(
      videoId: videoId,
      url: 'https://example.com/$videoId',
      mimeType: 'audio/mp4',
      contentLength: 1024,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('PlayerController prevents stale async resolve from overwriting newer track', () async {
    final dir = await Directory.systemTemp.createTemp('bpmine_player_race_');
    final db = AppDatabase(NativeDatabase.memory());
    final cfg = ConfigStore(dir.path, const AppConfig());
    final resolver = _ConfigurableResolver();
    final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);
    await cache.start();
    final fake = _FakePlayer();
    final ctrl = PlayerController(
      db: db,
      cacheServer: cache,
      configStore: cfg,
      mpvPlayer: fake,
    );

    final trackA = const TrackItem(id: 'trk_a', title: 'A', artists: 'Artist');
    final trackB = const TrackItem(id: 'trk_b', title: 'B', artists: 'Artist');

    resolver.handler = (id) async {
      if (id == 'trk_a') {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return ResolvedStream(
        videoId: id,
        url: 'https://example.com/$id',
        mimeType: 'audio/mp4',
        contentLength: 1024,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
    };

    try {
      final fA = ctrl.playQueue([trackA, trackB], 0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final fB = ctrl.playQueue([trackA, trackB], 1);
      await Future.wait([fA, fB]);

      expect(fake.openedUris.length, 1);
      expect(fake.openedUris.single, contains('/stream/trk_b'));
      expect(ctrl.state.isPlaying, isTrue);
    } finally {
      ctrl.dispose();
      await cache.stop();
      await db.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('PlayerController stops old track on resolve error and reloads new track on togglePlayPause',
      () async {
    final dir = await Directory.systemTemp.createTemp('bpmine_player_err_');
    final db = AppDatabase(NativeDatabase.memory());
    final cfg = ConfigStore(dir.path, const AppConfig());
    final resolver = _ConfigurableResolver();
    final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);
    await cache.start();
    final fake = _FakePlayer();
    final ctrl = PlayerController(
      db: db,
      cacheServer: cache,
      configStore: cfg,
      mpvPlayer: fake,
    );

    final trackA = const TrackItem(id: 'trk_a', title: 'A', artists: 'Artist');
    final trackB = const TrackItem(id: 'trk_b', title: 'B', artists: 'Artist');

    bool failB = true;
    resolver.handler = (id) async {
      if (id == 'trk_b' && failB) {
        throw Exception('network error');
      }
      return ResolvedStream(
        videoId: id,
        url: 'https://example.com/$id',
        mimeType: 'audio/mp4',
        contentLength: 1024,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
    };

    try {
      await ctrl.playQueue([trackA, trackB], 0);
      expect(fake.openedUris.last, contains('/stream/trk_a'));
      final stopsBeforeSwitch = fake.stopCalls;

      // Switch to B while resolve fails: A must be stopped
      await ctrl.playQueue([trackA, trackB], 1);
      expect(fake.stopCalls, greaterThan(stopsBeforeSwitch));
      expect(ctrl.state.errorMessage, isNotNull);

      // Now B succeeds; togglePlayPause must load B instead of toggling old A
      failB = false;
      await ctrl.togglePlayPause();
      expect(fake.playOrPauseCalls, 0);
      expect(fake.openedUris.last, contains('/stream/trk_b'));
    } finally {
      ctrl.dispose();
      await cache.stop();
      await db.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('PlayerController skips network resolve for completely cached track', () async {
    final dir = await Directory.systemTemp.createTemp('bpmine_player_cached_');
    final songDir = Directory(p.join(dir.path, 'chunks', 'trk_c'));
    await songDir.create(recursive: true);
    await File(p.join(songDir.path, 'meta.json'))
        .writeAsString(jsonEncode({'contentLength': 1024, 'mimeType': 'audio/mp4'}));
    await File(p.join(songDir.path, '0.bin')).writeAsBytes(List<int>.filled(1024, 1));

    final db = AppDatabase(NativeDatabase.memory());
    final cfg = ConfigStore(dir.path, const AppConfig());
    final resolver = _ConfigurableResolver()
      ..handler = (_) async => throw Exception('should not be called');
    final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);
    await cache.start();
    final fake = _FakePlayer();
    final ctrl = PlayerController(
      db: db,
      cacheServer: cache,
      configStore: cfg,
      mpvPlayer: fake,
    );

    try {
      expect(cache.isCached('trk_c'), isTrue);
      await ctrl.playQueue(
        const [TrackItem(id: 'trk_c', title: 'Cached', artists: 'Artist')],
        0,
      );
      expect(resolver.resolveCalls, 0);
      expect(fake.openedUris.single, contains('/stream/trk_c'));
    } finally {
      ctrl.dispose();
      await cache.stop();
      await db.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });
}
