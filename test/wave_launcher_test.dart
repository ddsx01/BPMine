import 'dart:async';
import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/cache/range_cache_server.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/stream/stream_resolver.dart';
import 'package:bpmine/player/player_controller.dart';
import 'package:bpmine/ui/screens/wave_player_screen.dart';
import 'package:bpmine/ui/theme/metro_theme.dart';
import 'package:bpmine/ui/widgets/metro_toast.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _DummyStream implements PlayerStream {
  final _b = StreamController<bool>.broadcast();
  final _d = StreamController<Duration>.broadcast();
  final _s = StreamController<String>.broadcast();
  @override
  Stream<bool> get playing => _b.stream;
  @override
  Stream<bool> get buffering => _b.stream;
  @override
  Stream<Duration> get position => _d.stream;
  @override
  Stream<Duration> get duration => _d.stream;
  @override
  Stream<bool> get completed => _b.stream;
  @override
  Stream<String> get error => _s.stream;
  void close() {
    _b.close();
    _d.close();
    _s.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DummyPlayer implements Player {
  @override
  final _DummyStream stream = _DummyStream();
  @override
  PlatformPlayer? get platform => null;
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> dispose() async => stream.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'WavePlayerScreen shows Wave Launcher with usual, recent, and genre modes on desktop and mobile',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('bpmine_wave_ui_');
      final db = AppDatabase(NativeDatabase.memory());
      final cfg = ConfigStore(dir.path, const AppConfig());
      final innertube = InnertubeClient();
      final resolver = StreamResolver(innertube: innertube);
      final cache = RangeCacheServer(cacheDir: dir.path, resolver: resolver, chunkSize: 1024);
      final player = PlayerController(
        db: db,
        cacheServer: cache,
        configStore: cfg,
        mpvPlayer: _DummyPlayer(),
      );
      final searchFocus = FocusNode();
      final toast = MetroToastController();

      Widget buildApp() => MaterialApp(
            theme: buildMetroThemeData(MetroColors.dark),
            home: Scaffold(
              body: WavePlayerScreen(
                colors: MetroColors.dark,
                player: player,
                db: db,
                innertube: innertube,
                allSongs: const [],
                favorites: const [],
                searchFocusNode: searchFocus,
                onToggleLike: (_) async {},
                onAddTrackToPlaylist: (_) async {},
                onStartWave: (_) async {},
                onOpenArtist: (_, {artistId = '', thumbnailUrl = ''}) {},
                toast: toast,
              ),
            ),
          );

      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        searchFocus.dispose();
        await tester.runAsync(() async {
          player.dispose();
          await cache.stop();
          await db.close();
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {}
        });
      });

      // Desktop viewport
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(buildApp());
      await tester.pump();

      expect(find.text('Моя волна'), findsOneWidget);
      expect(find.text('По вкусу'), findsOneWidget);
      expect(find.text('Последнее'), findsOneWidget);
      expect(find.text('По жанру'), findsOneWidget);

      // Expand genre grid
      await tester.tap(find.text('По жанру'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Synthwave'), findsOneWidget);
      expect(find.text('Lo-Fi'), findsOneWidget);

      // Mobile viewport
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Моя волна'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
