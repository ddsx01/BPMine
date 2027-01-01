import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/player/player_controller.dart';
import 'package:bpmine/ui/screens/library_screen.dart';
import 'package:bpmine/ui/theme/metro_theme.dart';
import 'package:bpmine/ui/widgets/bottom_nav_slider.dart';
import 'package:bpmine/ui/widgets/metro_pager.dart';
import 'package:bpmine/ui/widgets/metro_search_panel.dart';
import 'package:bpmine/ui/widgets/metro_slider.dart';
import 'package:bpmine/ui/widgets/playback_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppConfig persists and validates per-track EQ profiles', () {
    final cfg = const AppConfig().copyWith(
      trackEq: {
        'song_a': [0.8, 0.7, 0.6, 0.5, 0.5, 0.5, 0.5, 0.6, 0.7, 0.8],
      },
      seekStepSeconds: 15,
      autoRadio: false,
      restoreQueueOnStart: false,
      animationsEnabled: false,
      showVisualizer: false,
    );
    final json = cfg.toJson();
    final restored = AppConfig.fromJson(json);
    expect(restored.trackEq.containsKey('song_a'), isTrue);
    expect(restored.trackEq['song_a']!.first, closeTo(0.8, 0.001));
    expect(restored.trackEq['song_a']!.length, 10);
    expect(restored.seekStepSeconds, 15);
    expect(restored.autoRadio, isFalse);
    expect(restored.restoreQueueOnStart, isFalse);
    expect(restored.animationsEnabled, isFalse);
    expect(restored.showVisualizer, isFalse);
  });

  testWidgets('BottomNavSlider switches PageView pages on tap and swipe', (tester) async {
    final controller = PageController();
    int current = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: PageView(
                      controller: controller,
                      onPageChanged: (i) => setState(() => current = i),
                      children: const [
                        Center(child: Text('PAGE_WAVE')),
                        Center(child: Text('PAGE_LIBRARY')),
                        Center(child: Text('PAGE_SETTINGS')),
                      ],
                    ),
                  ),
                  BottomNavSlider(
                    colors: MetroColors.dark,
                    pageController: controller,
                    currentIndex: current,
                    onSelectPage: (i) {
                      controller.jumpToPage(i);
                      setState(() => current = i);
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    expect(find.text('PAGE_WAVE'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Библиотека'));
    await tester.pumpAndSettle();
    expect(find.text('PAGE_LIBRARY'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Настройки'));
    await tester.pumpAndSettle();
    expect(find.text('PAGE_SETTINGS'), findsOneWidget);

    controller.dispose();
  });

  testWidgets('MetroSlider increments and decrements with step buttons', (tester) async {
    double val = 0.5;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MetroSlider(
              colors: MetroColors.dark,
              value: val,
              min: 0.0,
              max: 1.0,
              step: 0.1,
              label: '${(val * 100).round()}%',
              onChanged: (v) => setState(() => val = v),
            ),
          ),
        ),
      ),
    );

    expect(find.text('50%'), findsOneWidget);
    await tester.tap(find.byTooltip('Увеличить'));
    await tester.pump();
    expect(find.text('60%'), findsOneWidget);
    await tester.tap(find.byTooltip('Уменьшить'));
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);
  });

  test('PlayerController.buildEqAudioFilter emits only equalizer filters without volume', () {
    const flat = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    expect(PlayerController.buildEqAudioFilter(flat), '');

    const boosted = [0.75, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.25];
    final af = PlayerController.buildEqAudioFilter(boosted);
    expect(af, startsWith('lavfi=['));
    expect(af, contains('equalizer=f=31:width_type=q:w=1.4:g=6.0'));
    expect(af, contains('equalizer=f=16000:width_type=q:w=1.4:g=-6.0'));
    expect(af, isNot(contains('volume=')));
  });

  test('PlayerController.effectiveVolumePercent applies preamp dB cleanly', () {
    expect(PlayerController.effectiveVolumePercent(1.0, 0.0), closeTo(100.0, 0.01));
    expect(PlayerController.effectiveVolumePercent(0.5, 6.0), closeTo(99.76, 0.1));
    expect(PlayerController.effectiveVolumePercent(1.0, -6.0), closeTo(50.12, 0.1));
    expect(PlayerController.effectiveVolumePercent(1.0, 12.0), closeTo(199.53, 0.5));
  });

  testWidgets('MetroPager navigates pages, triggers onLoadMore, and hides when single page',
      (tester) async {
    int page = 0;
    int loadMoreCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MetroPager(
              colors: MetroColors.dark,
              currentPage: page,
              totalPages: 2,
              hasMoreRemote: true,
              onPageChanged: (p) => setState(() => page = p),
              onLoadMore: () => loadMoreCalls++,
            ),
          ),
        ),
      ),
    );

    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('+'), findsOneWidget);

    await tester.tap(find.byTooltip('Следующая страница'));
    await tester.pump();
    expect(page, 1);
    expect(loadMoreCalls, 0);

    await tester.tap(find.byTooltip('Следующая страница'));
    await tester.pump();
    expect(loadMoreCalls, 1);

    await tester.tap(find.byTooltip('Предыдущая страница'));
    await tester.pump();
    expect(page, 0);

    // Hidden when single local page with no remote continuation
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MetroPager(
            colors: MetroColors.dark,
            currentPage: 0,
            totalPages: 1,
            hasMoreRemote: false,
            onPageChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.byTooltip('Следующая страница'), findsNothing);
  });

  test('filterAndSortTracks filters by title, duration, and sorts properly', () {
    const tracks = [
      TrackItem(id: '1', title: 'Alpha Short', artists: 'Zeta', durationMs: 90000),
      TrackItem(id: '2', title: 'Beta Medium', artists: 'Alpha', durationMs: 200000),
      TrackItem(id: '3', title: 'Gamma Long', artists: 'Beta', durationMs: 400000),
      TrackItem(id: '4', title: 'Other Track', artists: 'Beta Artist', durationMs: 180000),
    ];

    final byTitle = filterAndSortTracks(
      tracks,
      mode: SearchMode.title,
      query: 'beta',
      duration: DurationFilter.any,
      sort: SearchSort.relevance,
    );
    expect(byTitle.map((t) => t.id).toList(), ['2']);

    final shortOnly = filterAndSortTracks(
      tracks,
      mode: SearchMode.songs,
      query: '',
      duration: DurationFilter.short,
      sort: SearchSort.relevance,
    );
    expect(shortOnly.map((t) => t.id).toList(), ['1']);

    final mediumSorted = filterAndSortTracks(
      tracks,
      mode: SearchMode.songs,
      query: '',
      duration: DurationFilter.medium,
      sort: SearchSort.duration,
    );
    expect(mediumSorted.map((t) => t.id).toList(), ['4', '2']);

    final longOnly = filterAndSortTracks(
      tracks,
      mode: SearchMode.songs,
      query: '',
      duration: DurationFilter.long,
      sort: SearchSort.relevance,
    );
    expect(longOnly.map((t) => t.id).toList(), ['3']);

    final byArtist = filterAndSortTracks(
      tracks,
      mode: SearchMode.songs,
      query: '',
      duration: DurationFilter.any,
      sort: SearchSort.artist,
    );
    expect(byArtist.first.id, '2');
  });

  testWidgets('MetroIconSwap, MetroStaggerEntrance, and MetroSkeletonList render and dispose cleanly',
      (tester) async {
    bool playing = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                GestureDetector(
                  onTap: () => setState(() => playing = !playing),
                  child: MetroIconSwap(
                    icon: playing ? Icons.pause : Icons.play_arrow,
                    size: 24,
                    color: Colors.white,
                  ),
                ),
                const MetroStaggerEntrance(
                  index: 2,
                  child: Text('STAGGER_ITEM'),
                ),
                const Expanded(
                  child: MetroSkeletonList(colors: MetroColors.dark, count: 3),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.text('STAGGER_ITEM'), findsOneWidget);
  });

  testWidgets('Playback animation widgets render, seek, and dispose cleanly', (tester) async {
    Duration? sought;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const SizedBox(
                width: 140,
                height: 140,
                child: MetroCoverPulseFrame(
                  colors: MetroColors.dark,
                  trackId: 'track_1',
                  thumbnailUrl: '',
                  isPlaying: true,
                  isBuffering: false,
                ),
              ),
              MetroWaveScrubber(
                colors: MetroColors.dark,
                trackSeed: 'track_1',
                position: const Duration(seconds: 30),
                duration: const Duration(seconds: 120),
                isPlaying: true,
                isBuffering: false,
                onSeek: (d) => sought = d,
              ),
              MetroPlayButtonWave(
                colors: MetroColors.dark,
                isPlaying: true,
                isBuffering: false,
                size: 56,
                iconSize: 28,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('00:30'), findsOneWidget);
    expect(find.text('02:00'), findsOneWidget);
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.tap(find.byType(MetroWaveScrubber));
    await tester.pump();
    expect(sought, isNotNull);
  });

  test('LibraryScreen.extractYoutubePlaylistId parses URLs and raw IDs', () {
    expect(
      LibraryScreen.extractYoutubePlaylistId('https://music.youtube.com/playlist?list=PLabc123456'),
      'VLPLabc123456',
    );
    expect(
      LibraryScreen.extractYoutubePlaylistId('https://www.youtube.com/watch?v=xyz&list=OLAK5uy_123'),
      'VLOLAK5uy_123',
    );
    expect(LibraryScreen.extractYoutubePlaylistId('VLPLalready99'), 'VLPLalready99');
    expect(LibraryScreen.extractYoutubePlaylistId('PLrawId12345'), 'VLPLrawId12345');
    expect(LibraryScreen.extractYoutubePlaylistId('not a url'), isNull);
  });
}
