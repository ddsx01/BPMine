import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide RepeatMode;

import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart' as l10n;
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/genres.dart';
import '../theme/metro_theme.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/metro_pager.dart';
import '../widgets/metro_search_panel.dart';
import '../widgets/metro_slider.dart';
import '../widgets/metro_toast.dart';
import '../widgets/playback_animations.dart';
import '../widgets/queue_sheet.dart';

/// Window 1: Top Search bar + Minimalist Wave / Recommendations / Now Playing stage.
/// Swipe UP on the stage (or tap the bottom EQ handle) to open the per-track Equalizer sheet.
class WavePlayerScreen extends StatefulWidget {
  const WavePlayerScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.db,
    required this.innertube,
    required this.allSongs,
    required this.favorites,
    required this.searchFocusNode,
    required this.onToggleLike,
    required this.onAddTrackToPlaylist,
    required this.onStartWave,
    this.showVisualizer = true,
    required this.onOpenArtist,
    required this.toast,
  });

  final MetroColors colors;
  final PlayerController player;
  final AppDatabase db;
  final InnertubeClient innertube;
  final List<Song> allSongs;
  final List<Song> favorites;
  final FocusNode searchFocusNode;
  final Future<void> Function(TrackItem track) onToggleLike;
  final Future<void> Function(TrackItem track) onAddTrackToPlaylist;
  final Future<void> Function(TrackItem? seed) onStartWave;
  final bool showVisualizer;
  final void Function(String artistName, {String artistId, String thumbnailUrl}) onOpenArtist;
  final MetroToastController toast;

  @override
  State<WavePlayerScreen> createState() => _WavePlayerScreenState();
}

enum _WaveLaunchMode { usual, recent, genre }

class _WavePlayerScreenState extends State<WavePlayerScreen> {
  final _searchCtrl = TextEditingController();
  bool _searchOpen = false;
  bool _showWaveLauncher = true;
  _WaveLaunchMode _waveMode = _WaveLaunchMode.usual;
  GenrePreset _selectedGenre = kMusicGenres.first;
  bool _launchingWave = false;
  bool _showMobileVolume = false;
  double _eqDragOffset = 0.0;
  String? _lastTrackId;
  int _lastQueueIdx = -1;
  int _slideDir = 1;
  SearchMode _searchMode = SearchMode.songs;
  bool _showSearchFilters = false;
  bool _hasExtraFilters = false;
  String _searchQuery = '';
  int _searchSubmitToken = 0;
  int _recPage = 0;
  bool _loadingMoreWave = false;
  final _recScrollCtrl = ScrollController();

  MetroColors get colors => widget.colors;
  PlayerController get player => widget.player;

  @override
  void initState() {
    super.initState();
    _lastTrackId = player.state.currentTrack?.id;
    _lastQueueIdx = player.state.currentIndex;
    _showWaveLauncher = !player.state.isPlaying;
    player.addListener(_onPlayerChanged);
    widget.searchFocusNode.addListener(_onSearchFocus);
  }

  void _onPlayerChanged() {
    final st = player.state;
    final id = st.currentTrack?.id;
    if (id != _lastTrackId) {
      _slideDir = st.currentIndex >= _lastQueueIdx ? 1 : -1;
      _lastTrackId = id;
      _lastQueueIdx = st.currentIndex;
    }
    if (st.isPlaying && _showWaveLauncher && mounted) {
      setState(() => _showWaveLauncher = false);
    }
  }

  void _onSearchFocus() {
    if (widget.searchFocusNode.hasFocus && !_searchOpen && mounted) {
      setState(() => _searchOpen = true);
    }
  }

  @override
  void dispose() {
    player.removeListener(_onPlayerChanged);
    widget.searchFocusNode.removeListener(_onSearchFocus);
    _searchCtrl.dispose();
    _recScrollCtrl.dispose();
    super.dispose();
  }

  void _jumpTop(ScrollController ctrl) {
    if (ctrl.hasClients && ctrl.positions.length == 1) {
      ctrl.jumpTo(0);
    }
  }

  void _closeSearch() {
    widget.searchFocusNode.unfocus();
    setState(() {
      _searchOpen = false;
      _searchCtrl.clear();
      _searchQuery = '';
      _showSearchFilters = false;
    });
  }

  void _triggerSearch([String? overrideQuery]) {
    final q = (overrideQuery ?? _searchCtrl.text).trim();
    if (q.isEmpty) return;
    if (overrideQuery != null) {
      _searchCtrl.text = q;
      _searchCtrl.selection = TextSelection.collapsed(offset: q.length);
    }
    setState(() {
      _searchOpen = true;
      _searchQuery = q;
      _searchSubmitToken++;
    });
  }

  TrackItem _songToTrack(Song s) => TrackItem(
        id: s.id,
        title: s.title,
        artists: s.artistsText,
        durationMs: s.durationMs,
        thumbnailUrl: s.thumbnailUrl,
        isLocal: s.isLocal,
        localPath: s.localPath,
        explicit: s.explicit,
      );

  List<TrackItem> _recommendations(PlayerState st) {
    final upcomingStart = (st.currentIndex + 1).clamp(0, st.queue.length);
    final upcoming = st.queue.skip(upcomingStart).toList();
    if (upcoming.isNotEmpty) return upcoming;
    if (widget.favorites.isNotEmpty) {
      return widget.favorites.map(_songToTrack).toList();
    }
    return widget.allSongs.map(_songToTrack).toList();
  }

  Future<void> _loadMoreWave(int nextPage) async {
    if (_loadingMoreWave) return;
    setState(() => _loadingMoreWave = true);
    try {
      final added = await player.loadMoreRadio(widget.innertube);
      if (!mounted) return;
      setState(() {
        if (added > 0) _recPage = nextPage;
        _loadingMoreWave = false;
      });
      if (added > 0) {
        _jumpTop(_recScrollCtrl);
      } else {
        widget.toast.show(l10n.tr('No new tracks found for Wave', 'Новых треков для волны не найдено'));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMoreWave = false);
      widget.toast.show(l10n.tr('Wave error: $e', 'Ошибка волны: $e'), isError: true);
    }
  }

  void _openEq(TrackItem? track) {
    showEqualizerSheet(
      context: context,
      colors: colors,
      player: player,
      targetTrack: track,
    );
  }

  void _openQueue() {
    showQueueSheet(
      context: context,
      colors: colors,
      player: player,
      onAddToPlaylist: widget.onAddTrackToPlaylist,
    );
  }

  void _openTrackArtist(TrackItem tr) {
    final names = tr.artists
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (names.isEmpty) return;
    if (names.length == 1) {
      widget.onOpenArtist(names.first, artistId: tr.artistId, thumbnailUrl: tr.thumbnailUrl);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.tr('Artists', 'Артисты'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: colors.onSurface),
              ),
              const SizedBox(height: kGutterSm),
              for (var i = 0; i < names.length; i++) ...[
                MetroTile(
                  height: 44,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    widget.onOpenArtist(
                      names[i],
                      artistId: i == 0 ? tr.artistId : '',
                      thumbnailUrl: tr.thumbnailUrl,
                    );
                  },
                  child: Row(
                    children: [
                      Icon(Icons.person_outline, size: 18, color: colors.primary),
                      const SizedBox(width: kGutterSm),
                      Expanded(
                        child: Text(
                          names[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: colors.onSurface),
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
                    ],
                  ),
                ),
                const SizedBox(height: kGutterXs),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final st = player.state;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                isDesktop ? kGutterLg : kGutterMd,
                isDesktop ? kGutterMd : kGutterSm,
                isDesktop ? kGutterLg : kGutterMd,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopSearchBar(),
                  const SizedBox(height: kGutterSm),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      reverseDuration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeOut,
                      transitionBuilder: (child, anim) {
                        if (MediaQuery.disableAnimationsOf(context)) return child;
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.015),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: _searchOpen
                          ? KeyedSubtree(
                              key: const ValueKey('search'),
                              child: MetroSearchPanel(
                                colors: colors,
                                player: player,
                                db: widget.db,
                                innertube: widget.innertube,
                                favorites: widget.favorites,
                                query: _searchQuery,
                                submitToken: _searchSubmitToken,
                                mode: _searchMode,
                                onModeChanged: (m) => setState(() => _searchMode = m),
                                showFilters: _showSearchFilters,
                                onHasExtraFiltersChanged: (v) {
                                  if (_hasExtraFilters != v) {
                                    setState(() => _hasExtraFilters = v);
                                  }
                                },
                                onQueryPicked: _triggerSearch,
                                onCloseSearch: _closeSearch,
                                onToggleLike: widget.onToggleLike,
                                onAddTrackToPlaylist: widget.onAddTrackToPlaylist,
                                onOpenEq: _openEq,
                                onOpenArtist: widget.onOpenArtist,
                                toast: widget.toast,
                              ),
                            )
                          : KeyedSubtree(
                              key: const ValueKey('stage'),
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: AnimatedContainer(
                                        duration: MediaQuery.disableAnimationsOf(context)
                                            ? Duration.zero
                                            : const Duration(milliseconds: 420),
                                        curve: Curves.easeOut,
                                        decoration: BoxDecoration(
                                          gradient: RadialGradient(
                                            center: isDesktop
                                                ? const Alignment(-0.48, -0.15)
                                                : const Alignment(0, -0.35),
                                            radius: isDesktop ? 0.95 : 1.05,
                                            colors: [
                                              colors.primary.withValues(
                                                alpha: colors.isDark ? 0.06 : 0.04,
                                              ),
                                              Colors.transparent,
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    dragStartBehavior: DragStartBehavior.down,
                                    onVerticalDragUpdate: (d) {
                                      final next =
                                          (_eqDragOffset + d.delta.dy).clamp(-64.0, 0.0);
                                      if (next != _eqDragOffset) {
                                        setState(() => _eqDragOffset = next);
                                      }
                                    },
                                    onVerticalDragEnd: (details) {
                                      final shouldOpen = _eqDragOffset < -36 ||
                                          (details.primaryVelocity ?? 0) < -160;
                                      setState(() => _eqDragOffset = 0.0);
                                      if (shouldOpen) {
                                        _openEq(st.currentTrack);
                                      }
                                    },
                                    onVerticalDragCancel: () =>
                                        setState(() => _eqDragOffset = 0.0),
                                    child: _showWaveLauncher
                                        ? _buildWaveLauncher(st, isDesktop)
                                        : isDesktop
                                            ? _buildDesktopStage(st)
                                            : _buildMobileStage(st),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTopSearchBar() {
    final filterActive = _showSearchFilters || _hasExtraFilters;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: SizedBox(
          height: 46,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: widget.searchFocusNode,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onTap: () {
                    if (!_searchOpen) setState(() => _searchOpen = true);
                  },
                  onSubmitted: (_) => _triggerSearch(),
                  style: TextStyle(fontSize: 15, color: colors.onSurface),
                  decoration: InputDecoration(
                    hintText: _searchMode.hint,
                    hintStyle: TextStyle(color: colors.onSurfaceVariant),
                    prefixIcon: Icon(Icons.search, size: 20, color: colors.onSurfaceVariant),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    suffixIcon: (_searchOpen || _searchCtrl.text.isNotEmpty)
                        ? IconButton(
                            tooltip: l10n.tr('Close search', 'Закрыть поиск'),
                            icon: Icon(Icons.close, size: 18, color: colors.onSurfaceVariant),
                            onPressed: _closeSearch,
                          )
                        : null,
                  ),
                ),
              ),
              if (_searchOpen) ...[
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 46,
                  height: 46,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  border: filterActive
                      ? Border.all(color: colors.primary, width: 1)
                      : null,
                  hoverBorder: Border.all(
                    color: colors.primary.withValues(alpha: 0.65),
                    width: 1,
                  ),
                  tooltip: l10n.tr('Search filters', 'Фильтры поиска'),
                  onTap: () => setState(() => _showSearchFilters = !_showSearchFilters),
                  child: Icon(
                    Icons.tune,
                    size: 20,
                    color: filterActive ? colors.primary : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 46,
                  height: 46,
                  color: colors.primary,
                  hoverColor: colors.surfaceHover,
                  tooltip: l10n.tr('Search', 'Искать'),
                  onTap: () => _triggerSearch(),
                  child: Icon(Icons.arrow_forward, size: 20, color: colors.onPrimary),
                ),
              ] else if (!_showWaveLauncher || player.state.currentTrack != null) ...[
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 46,
                  height: 46,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  hoverBorder: Border.all(
                    color: colors.primary.withValues(alpha: 0.65),
                    width: 1,
                  ),
                  tooltip: _showWaveLauncher
                      ? l10n.tr('Back to player', 'К плееру')
                      : l10n.tr('Open Wave', 'Открыть Волну'),
                  onTap: () => setState(() => _showWaveLauncher = !_showWaveLauncher),
                  child: Center(
                    child: Icon(
                      _showWaveLauncher ? Icons.graphic_eq : Icons.waves,
                      size: 20,
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<TrackItem> _pickUsualSeeds() {
    final remote = widget.allSongs.where((s) => !s.isLocal).toList();
    final source = remote.isNotEmpty ? remote : List<Song>.from(widget.allSongs);
    source.sort((a, b) {
      final scoreA = a.totalPlayTimeMs + (a.likedAt != null ? 180000 : 0);
      final scoreB = b.totalPlayTimeMs + (b.likedAt != null ? 180000 : 0);
      return scoreB.compareTo(scoreA);
    });
    return source.take(5).map(_songToTrack).toList();
  }

  TrackItem? _lastListenedTrack(PlayerState st) {
    if (st.currentTrack != null) return st.currentTrack;
    if (widget.allSongs.isNotEmpty) return _songToTrack(widget.allSongs.first);
    return null;
  }

  Future<void> _launchUsualWave() async {
    if (_launchingWave) return;
    setState(() {
      _waveMode = _WaveLaunchMode.usual;
      _launchingWave = true;
    });
    try {
      final seeds = _pickUsualSeeds();
      if (seeds.isEmpty) {
        final page = await widget.innertube.searchSongsPage('popular music mix');
        if (page.items.isEmpty) {
          widget.toast.show(l10n.tr('Could not pick tracks', 'Не удалось подобрать треки'), isError: true);
          return;
        }
        await player.launchFreshWave(
          page.items,
          radioSeedId: page.items.first.id,
          continuation: page.continuation,
        );
        if (mounted) setState(() => _showWaveLauncher = false);
        return;
      }

      final topCount = math.min(3, seeds.length);
      final seed = seeds[math.Random().nextInt(topCount)];
      if (seed.isLocal) {
        final localQueue = widget.allSongs.map(_songToTrack).toList()..shuffle();
        await player.launchFreshWave(localQueue);
      } else {
        final page = await widget.innertube.getUpNextPage(seed.id);
        final seen = <String>{seed.id};
        final mixed = <TrackItem>[seed];
        for (final tr in page.items) {
          if (seen.add(tr.id)) mixed.add(tr);
        }
        final extras = seeds.where((t) => !t.isLocal && t.id != seed.id).toList()..shuffle();
        for (final tr in extras.take(4)) {
          if (seen.add(tr.id)) mixed.add(tr);
        }
        await player.launchFreshWave(
          mixed,
          radioSeedId: seed.id,
          continuation: page.continuation,
        );
      }
      if (mounted) setState(() => _showWaveLauncher = false);
    } catch (e) {
      widget.toast.show(l10n.tr('Wave error: $e', 'Ошибка волны: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _launchingWave = false);
    }
  }

  Future<void> _launchRecentWave(PlayerState st) async {
    if (_launchingWave) return;
    final last = _lastListenedTrack(st);
    if (last == null) {
      widget.toast.show(l10n.tr('No recently played tracks yet', 'Пока нет прослушанных треков'));
      await _launchUsualWave();
      return;
    }
    setState(() {
      _waveMode = _WaveLaunchMode.recent;
      _launchingWave = true;
    });
    try {
      if (last.isLocal) {
        final list = widget.allSongs.map(_songToTrack).toList();
        final idx = list.indexWhere((t) => t.id == last.id);
        await player.playQueue(list.isEmpty ? [last] : list, idx < 0 ? 0 : idx);
      } else {
        await player.launchWaveFromSeed(last, widget.innertube);
      }
      if (mounted) setState(() => _showWaveLauncher = false);
    } catch (e) {
      widget.toast.show(l10n.tr('Wave error: $e', 'Ошибка волны: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _launchingWave = false);
    }
  }

  Future<void> _launchGenreWave(GenrePreset genre) async {
    if (_launchingWave) return;
    setState(() {
      _selectedGenre = genre;
      _waveMode = _WaveLaunchMode.genre;
      _launchingWave = true;
    });
    try {
      final page = await widget.innertube.searchSongsPage(genre.query);
      if (page.items.isEmpty) {
        widget.toast.show(
          l10n.tr(
            'No tracks found for "${genre.displayName}"',
            'Треки по жанру «${genre.name}» не найдены',
          ),
        );
        return;
      }
      final tracks = List<TrackItem>.from(page.items);
      if (tracks.length > 4) {
        final head = tracks.take(4).toList()..shuffle();
        final tail = tracks.skip(4).toList();
        tracks
          ..clear()
          ..addAll(head)
          ..addAll(tail);
      }
      await player.launchFreshWave(
        tracks,
        radioSeedId: tracks.first.id,
        continuation: page.continuation,
      );
      if (mounted) setState(() => _showWaveLauncher = false);
    } catch (e) {
      widget.toast.show(l10n.tr('Wave error: $e', 'Ошибка волны: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _launchingWave = false);
    }
  }

  void _launchSelectedWave(PlayerState st) {
    switch (_waveMode) {
      case _WaveLaunchMode.usual:
        _launchUsualWave();
      case _WaveLaunchMode.recent:
        _launchRecentWave(st);
      case _WaveLaunchMode.genre:
        _launchGenreWave(_selectedGenre);
    }
  }

  Widget _buildWaveLauncher(PlayerState st, bool isDesktop) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final usualSeeds = _pickUsualSeeds();
    final lastTrack = _lastListenedTrack(st);

    final heroSubtitle = switch (_waveMode) {
      _WaveLaunchMode.usual => usualSeeds.isNotEmpty
          ? '${l10n.tr("Your taste", "По вкусу")} · ${usualSeeds.first.artists.isNotEmpty ? usualSeeds.first.artists : usualSeeds.first.title}'
          : l10n.tr('Based on popular recommendations', 'По популярным рекомендациям'),
      _WaveLaunchMode.recent => lastTrack != null
          ? '${l10n.tr("Recent", "Последнее")} · ${lastTrack.title}'
          : l10n.tr('Based on your last listened track', 'По последнему прослушанному'),
      _WaveLaunchMode.genre => '${l10n.tr("Genre", "Жанр")} · ${_selectedGenre.displayName}',
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24, top: 8),
          children: [
            MetroTile(
              height: isDesktop ? 152 : 128,
              color: colors.primary,
              hoverColor: colors.primary,
              onTap: _launchingWave ? null : () => _launchSelectedWave(st),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MetroWaveBanner(
                    color: colors.onPrimary,
                    isPlaying: _launchingWave,
                  ),
                  Padding(
                    padding: EdgeInsets.all(isDesktop ? kGutterLg : kGutterMd),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.waves, size: isDesktop ? 26 : 22, color: colors.onPrimary),
                                  const SizedBox(width: 8),
                                  Text(
                                    l10n.tr('My Wave', 'Моя волна'),
                                    style: TextStyle(
                                      fontSize: isDesktop ? 28 : 22,
                                      fontWeight: FontWeight.w300,
                                      color: colors.onPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                heroSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.onPrimary.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: kGutterMd),
                        Container(
                          width: 52,
                          height: 52,
                          color: colors.onPrimary.withValues(alpha: 0.16),
                          alignment: Alignment.center,
                          child: _launchingWave
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.onPrimary,
                                  ),
                                )
                              : Icon(Icons.play_arrow, size: 30, color: colors.onPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: kGutterMd),
            SizedBox(
              height: isDesktop ? 88 : 80,
              child: Row(
                children: [
                  Expanded(
                    child: _waveModeTile(
                      icon: Icons.auto_awesome,
                      title: l10n.tr('Your taste', 'По вкусу'),
                      subtitle: usualSeeds.isNotEmpty
                          ? l10n.tr('Most played', 'Часто слушаете')
                          : l10n.tr('Mix', 'Подборка'),
                      active: _waveMode == _WaveLaunchMode.usual,
                      tooltip: l10n.tr(
                        'Wave based on what you usually listen to',
                        l10n.tr(
                        'Wave based on what you usually listen to',
                        'Волна по тому, что вы обычно слушаете',
                      ),
                      ),
                      onTap: _launchingWave ? null : _launchUsualWave,
                    ),
                  ),
                  const SizedBox(width: kGutterSm),
                  Expanded(
                    child: _waveModeTile(
                      icon: Icons.history,
                      title: l10n.tr('Recent', 'Последнее'),
                      subtitle: lastTrack?.title ?? l10n.tr('No history', 'Нет истории'),
                      active: _waveMode == _WaveLaunchMode.recent,
                      tooltip: l10n.tr(
                        'Wave based on your last listened track',
                        l10n.tr(
                        'Wave based on your last listened track',
                        'Волна по последнему прослушанному треку',
                      ),
                      ),
                      onTap: _launchingWave ? null : () => _launchRecentWave(st),
                    ),
                  ),
                  const SizedBox(width: kGutterSm),
                  Expanded(
                    child: _waveModeTile(
                      icon: Icons.graphic_eq,
                      title: l10n.tr('By genre', 'По жанру'),
                      subtitle: _selectedGenre.displayName,
                      active: _waveMode == _WaveLaunchMode.genre,
                      tooltip: l10n.tr('Pick a genre for Wave', 'Выбрать жанр для Волны'),
                      onTap: () => setState(() => _waveMode = _WaveLaunchMode.genre),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _waveMode == _WaveLaunchMode.genre
                  ? Padding(
                      padding: const EdgeInsets.only(top: kGutterSm),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: kMusicGenres.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: isDesktop ? 4 : 2,
                          crossAxisSpacing: kGutterXs,
                          mainAxisSpacing: kGutterXs,
                          childAspectRatio: isDesktop ? 3.2 : 2.8,
                        ),
                        itemBuilder: (_, i) {
                          final g = kMusicGenres[i];
                          final selected = g.id == _selectedGenre.id;
                          return MetroTile(
                            color: selected ? colors.surfaceHover : colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            border: Border(
                              left: BorderSide(color: g.color, width: 3),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            onTap: _launchingWave ? null : () => _launchGenreWave(g),
                            child: Row(
                              children: [
                                Icon(g.icon, size: 16, color: g.color),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    g.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (st.currentTrack != null && !st.isPlaying) ...[
              const SizedBox(height: kGutterMd),
              Container(
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                color: colors.surfaceVariant,
                child: Row(
                  children: [
                    MetroCoverArt(
                      url: st.currentTrack!.thumbnailUrl,
                      colors: colors,
                      size: 36,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            st.currentTrack!.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          if (st.currentTrack!.artists.isNotEmpty)
                            Text(
                              st.currentTrack!.artists,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    MetroTile(
                      width: 36,
                      height: 36,
                      color: colors.primary,
                      hoverColor: colors.primary,
                      tooltip: l10n.tr('Resume', 'Продолжить'),
                      onTap: () {
                        setState(() => _showWaveLauncher = false);
                        player.togglePlayPause();
                      },
                      child: Center(
                        child: Icon(Icons.play_arrow, size: 20, color: colors.onPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _waveModeTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool active,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return MetroTile(
      color: active ? colors.surfaceHover : colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      border: active
          ? Border(bottom: BorderSide(color: colors.primary, width: 2))
          : null,
      padding: const EdgeInsets.all(12),
      tooltip: tooltip,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 20, color: active ? colors.primary : colors.onSurfaceVariant),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurface,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorStrip(PlayerState st) {
    final err = st.errorMessage;
    if (err == null || err.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kGutterSm),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceVariant,
          border: Border.all(color: colors.danger, width: 1),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 16, color: colors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                err,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.onSurface),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l10n.tr('Retry', 'Повторить'),
              icon: Icon(Icons.refresh, size: 18, color: colors.primary),
              onPressed: player.retryCurrent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopStage(PlayerState st) {
    final tr = st.currentTrack;
    final liked = tr != null && widget.favorites.any((s) => s.id == tr.id);
    final recs = _recommendations(st);

    return Column(
      children: [
        _buildErrorStrip(st),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Left: Minimalist Now Playing Hero
                  Expanded(
                    flex: 52,
                    child: Padding(
                      padding: const EdgeInsets.only(right: kGutterLg),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: MetroCoverPulseFrame(
                                  colors: colors,
                                  trackId: tr?.id ?? '',
                                  thumbnailUrl: tr?.thumbnailUrl ?? '',
                                  isPlaying: st.isPlaying,
                                  isBuffering: st.isBuffering,
                                  slideDirection: _slideDir,
                                  eqBands: st.eqBands,
                                  speed: st.speed,
                                  showSpectrum: widget.showVisualizer,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: kGutterMd),
                          Row(
                            children: [
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeOut,
                                  transitionBuilder: (child, anim) {
                                    if (MediaQuery.disableAnimationsOf(context)) return child;
                                    return FadeTransition(
                                      opacity: anim,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: Offset(0.03 * _slideDir, 0),
                                          end: Offset.zero,
                                        ).animate(anim),
                                        child: child,
                                      ),
                                    );
                                  },
                                  layoutBuilder: (current, prev) => Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [...prev, ?current],
                                  ),
                                  child: Column(
                                    key: ValueKey(tr?.id ?? 'empty'),
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      MetroMarqueeText(
                                        text: tr?.title ?? l10n.tr('My Wave', 'Моя волна'),
                                        style: TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w400,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      if (tr != null && tr.artists.isNotEmpty)
                                        MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: GestureDetector(
                                            onTap: () => _openTrackArtist(tr),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    tr.artists,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      color: colors.onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 2),
                                                Icon(
                                                  Icons.chevron_right,
                                                  size: 16,
                                                  color: colors.onSurfaceVariant,
                                                ),
                                                const SizedBox(width: 6),
                                                MetroLiveCacheBadge(
                                                  cacheServer: player.cacheServer,
                                                  trackId: tr.id,
                                                  isLocal: tr.isLocal,
                                                  colors: colors,
                                                  size: 16,
                                                  showBars: true,
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                      else
                                        Text(
                                          l10n.tr('Start Wave or search for a track', 'Запустите волну или найдите трек'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: liked
                                    ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                                    : l10n.tr('Add to favorites', 'В любимое'),
                                icon: MetroIconSwap(
                                  icon: liked ? Icons.favorite : Icons.favorite_border,
                                  size: 22,
                                  color: liked ? colors.primary : colors.onSurfaceVariant,
                                ),
                                onPressed: tr != null ? () => widget.onToggleLike(tr) : null,
                              ),
                              IconButton(
                                tooltip: l10n.tr('Wave from track', 'Волна по треку'),
                                icon: Icon(Icons.waves, color: colors.primary),
                                onPressed: () => widget.onStartWave(tr),
                              ),
                            ],
                          ),
                          const SizedBox(height: kGutterSm),
                          ValueListenableBuilder<Duration>(
                            valueListenable: player.positionNotifier,
                            builder: (context, pos, _) => MetroWaveScrubber(
                              colors: colors,
                              trackSeed: tr?.id ?? '',
                              position: pos,
                              duration: st.duration,
                              isPlaying: st.isPlaying,
                              isBuffering: st.isBuffering,
                              onSeek: player.seek,
                            ),
                          ),
                          const SizedBox(height: kGutterSm),
                          // Icon-only transport row
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: l10n.tr('Shuffle', 'Перемешать'),
                                icon: Icon(Icons.shuffle, size: 20, color: colors.onSurfaceVariant),
                                onPressed: player.shuffle,
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: l10n.tr('Previous', 'Назад'),
                                icon: Icon(Icons.skip_previous, size: 28, color: colors.onSurface),
                                onPressed: player.previous,
                              ),
                              const SizedBox(width: 12),
                              MetroPlayButtonWave(
                                colors: colors,
                                isPlaying: st.isPlaying,
                                isBuffering: st.isBuffering,
                                size: 64,
                                iconSize: 34,
                                onTap: () {
                                  if (tr == null) {
                                    widget.onStartWave(null);
                                  } else {
                                    player.togglePlayPause();
                                  }
                                },
                              ),
                              const SizedBox(width: 12),
                              IconButton(
                                tooltip: l10n.tr('Next', 'Вперёд'),
                                icon: Icon(Icons.skip_next, size: 28, color: colors.onSurface),
                                onPressed: player.next,
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: l10n.tr('Repeat', 'Повтор'),
                                icon: MetroIconSwap(
                                  icon: st.repeatMode == RepeatMode.track
                                      ? Icons.repeat_one
                                      : Icons.repeat,
                                  size: 20,
                                  color: st.repeatMode == RepeatMode.off
                                      ? colors.onSurfaceVariant
                                      : colors.primary,
                                ),
                                onPressed: player.cycleRepeat,
                              ),
                            ],
                          ),
                          const SizedBox(height: kGutterSm),
                          // Minimal secondary icon row + volume
                          Row(
                            children: [
                              IconButton(
                                tooltip: l10n.tr('Queue', 'Очередь'),
                                icon: Icon(Icons.queue_music, size: 20, color: colors.onSurfaceVariant),
                                onPressed: _openQueue,
                              ),
                              IconButton(
                                tooltip: l10n.tr('Add to playlist', 'В плейлист'),
                                icon: Icon(Icons.playlist_add, size: 20, color: colors.onSurfaceVariant),
                                onPressed: tr != null ? () => widget.onAddTrackToPlaylist(tr) : null,
                              ),
                              IconButton(
                                tooltip: l10n.tr('Equalizer (swipe up)', 'Эквалайзер (свайп вверх)'),
                                icon: Icon(
                                  Icons.equalizer,
                                  size: 20,
                                  color: player.hasCustomEq(tr?.id)
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                onPressed: () => _openEq(tr),
                              ),
                              if (player.configStore.config.audioQuality == 'auto')
                                ListenableBuilder(
                                  listenable: player.cacheServer,
                                  builder: (context, _) {
                                    final cache = player.cacheServer;
                                    final tier = cache.autoSelectedTier;
                                    final speed = cache.hasNetworkSample
                                        ? cache.formattedThroughput
                                        : l10n.tr('measuring…', 'оценка сети…');
                                    final tip = '${l10n.tr("Auto", "Авто")}: ${tier.detail} · $speed';
                                    return MetroTile(
                                      height: 36,
                                      color: Colors.transparent,
                                      hoverColor: colors.surfaceHover,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      tooltip: tip,
                                      onTap: () => widget.toast.show(tip),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.auto_mode,
                                            size: 14,
                                            color: colors.primary,
                                          ),
                                          const SizedBox(width: 4),
                                          MetroQualityBars(
                                            colors: colors,
                                            quality: tier,
                                            height: 10,
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              const Spacer(),
                              SizedBox(
                                width: 220,
                                child: MetroSlider(
                                  colors: colors,
                                  icon: st.volume <= 0.01
                                      ? Icons.volume_off_outlined
                                      : Icons.volume_up_outlined,
                                  tooltip: l10n.tr('Mute', 'Без звука'),
                                  onIconTap: player.toggleMute,
                                  value: st.volume,
                                  min: 0.0,
                                  max: 1.0,
                                  step: 0.05,
                                  defaultValue: 1.0,
                                  label: '${(st.volume * 100).round()}%',
                                  onChanged: player.setVolume,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Right: Wave / Recommendations list
                  Expanded(
                    flex: 48,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MetroTile(
                          height: 68,
                          color: colors.primary,
                          hoverColor: colors.surfaceHover,
                          onTap: () => widget.onStartWave(tr),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              MetroWaveBanner(
                                color: colors.onPrimary,
                                isPlaying: st.isPlaying,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  children: [
                                    Icon(Icons.waves, size: 28, color: colors.onPrimary),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        l10n.tr('My Wave', 'Моя волна'),
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w400,
                                          color: colors.onPrimary,
                                        ),
                                      ),
                                    ),
                                    Icon(Icons.play_arrow, size: 26, color: colors.onPrimary),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: kGutterSm),
                        Expanded(
                          child: recs.isEmpty
                              ? Center(
                                  child: Icon(
                                    Icons.waves_outlined,
                                    size: 48,
                                    color: colors.outline,
                                  ),
                                )
                              : Builder(
                                  builder: (context) {
                                    const recPageSize = 12;
                                    final totalPages =
                                        math.max(1, (recs.length / recPageSize).ceil());
                                    final safePage = _recPage.clamp(0, totalPages - 1);
                                    final start = safePage * recPageSize;
                                    final end = math.min(start + recPageSize, recs.length);
                                    final pageItems = recs.sublist(start, end);
                                    final canLoadMoreWave = st.queue.any((t) => !t.isLocal) ||
                                        (tr != null && !tr.isLocal);
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: ListView.separated(
                                            controller: _recScrollCtrl,
                                            itemCount: pageItems.length,
                                            separatorBuilder: (_, _) => Divider(
                                              height: 1,
                                              thickness: 1,
                                              color: colors.outline.withValues(alpha: 0.35),
                                            ),
                                            itemBuilder: (_, idx) {
                                              final item = pageItems[idx];
                                              return _trackRow(
                                                item,
                                                isCurrent: item.id == tr?.id,
                                                onPlay: () =>
                                                    player.playQueue(recs, start + idx),
                                              );
                                            },
                                          ),
                                        ),
                                        MetroPager(
                                          colors: colors,
                                          currentPage: safePage,
                                          totalPages: totalPages,
                                          hasMoreRemote: canLoadMoreWave,
                                          isLoading: _loadingMoreWave,
                                          onPageChanged: (p) {
                                            setState(() => _recPage = p);
                                            _jumpTop(_recScrollCtrl);
                                          },
                                          onLoadMore: () => _loadMoreWave(safePage + 1),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _buildEqHandle(tr),
      ],
    );
  }

  Widget _buildMobileStage(PlayerState st) {
    final tr = st.currentTrack;
    final liked = tr != null && widget.favorites.any((s) => s.id == tr.id);
    final recs = _recommendations(st);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildErrorStrip(st),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: MetroCoverPulseFrame(
                    colors: colors,
                    trackId: tr?.id ?? '',
                    thumbnailUrl: tr?.thumbnailUrl ?? '',
                    isPlaying: st.isPlaying,
                    isBuffering: st.isBuffering,
                    slideDirection: _slideDir,
                    eqBands: st.eqBands,
                    speed: st.speed,
                    showSpectrum: widget.showVisualizer,
                  ),
                ),
              ),
              const SizedBox(height: kGutterMd),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MetroMarqueeText(
                          text: tr?.title ?? l10n.tr('My Wave', 'Моя волна'),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface,
                          ),
                        ),
                        if (tr != null && tr.artists.isNotEmpty)
                          GestureDetector(
                            onTap: () => _openTrackArtist(tr),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    tr.artists,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                                  ),
                                ),
                                Icon(Icons.chevron_right, size: 15, color: colors.onSurfaceVariant),
                                const SizedBox(width: 6),
                                MetroLiveCacheBadge(
                                  cacheServer: player.cacheServer,
                                  trackId: tr.id,
                                  isLocal: tr.isLocal,
                                  colors: colors,
                                  size: 16,
                                  showBars: true,
                                ),
                              ],
                            ),
                          )
                        else
                          Text(
                            l10n.tr('Tap ▸ to start Wave', 'Нажмите ▸ чтобы запустить волну'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: liked
                        ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                        : l10n.tr('Add to favorites', 'В любимое'),
                    icon: MetroIconSwap(
                      icon: liked ? Icons.favorite : Icons.favorite_border,
                      size: 22,
                      color: liked ? colors.primary : colors.onSurfaceVariant,
                    ),
                    onPressed: tr != null ? () => widget.onToggleLike(tr) : null,
                  ),
                  IconButton(
                    tooltip: l10n.tr('Wave', 'Волна'),
                    icon: Icon(Icons.waves, color: colors.primary),
                    onPressed: () => widget.onStartWave(tr),
                  ),
                ],
              ),
              const SizedBox(height: kGutterXs),
              ValueListenableBuilder<Duration>(
                valueListenable: player.positionNotifier,
                builder: (context, pos, _) => MetroWaveScrubber(
                  colors: colors,
                  trackSeed: tr?.id ?? '',
                  position: pos,
                  duration: st.duration,
                  isPlaying: st.isPlaying,
                  isBuffering: st.isBuffering,
                  onSeek: player.seek,
                ),
              ),
              const SizedBox(height: kGutterXs),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: l10n.tr('Shuffle', 'Перемешать'),
                    icon: Icon(Icons.shuffle, size: 20, color: colors.onSurfaceVariant),
                    onPressed: player.shuffle,
                  ),
                  IconButton(
                    tooltip: l10n.tr('Previous', 'Назад'),
                    icon: Icon(Icons.skip_previous, size: 28, color: colors.onSurface),
                    onPressed: player.previous,
                  ),
                  MetroPlayButtonWave(
                    colors: colors,
                    isPlaying: st.isPlaying,
                    isBuffering: st.isBuffering,
                    size: 60,
                    iconSize: 32,
                    onTap: () {
                      if (tr == null) {
                        widget.onStartWave(null);
                      } else {
                        player.togglePlayPause();
                      }
                    },
                  ),
                  IconButton(
                    tooltip: l10n.tr('Next', 'Вперёд'),
                    icon: Icon(Icons.skip_next, size: 28, color: colors.onSurface),
                    onPressed: player.next,
                  ),
                  IconButton(
                    tooltip: l10n.tr('Repeat', 'Повтор'),
                    icon: MetroIconSwap(
                      icon: st.repeatMode == RepeatMode.track ? Icons.repeat_one : Icons.repeat,
                      size: 20,
                      color: st.repeatMode == RepeatMode.off
                          ? colors.onSurfaceVariant
                          : colors.primary,
                    ),
                    onPressed: player.cycleRepeat,
                  ),
                ],
              ),
              if (_showMobileVolume) ...[
                const SizedBox(height: kGutterXs),
                MetroSlider(
                  colors: colors,
                  icon: st.volume <= 0.01
                      ? Icons.volume_off_outlined
                      : Icons.volume_up_outlined,
                  tooltip: l10n.tr('Mute', 'Без звука'),
                  onIconTap: player.toggleMute,
                  value: st.volume,
                  min: 0.0,
                  max: 1.0,
                  step: 0.05,
                  defaultValue: 1.0,
                  label: '${(st.volume * 100).round()}%',
                  onChanged: player.setVolume,
                ),
              ],
              const SizedBox(height: kGutterXs),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: l10n.tr('Queue', 'Очередь'),
                    icon: Icon(Icons.queue_music, size: 20, color: colors.onSurfaceVariant),
                    onPressed: _openQueue,
                  ),
                  IconButton(
                    tooltip: l10n.tr('Add to playlist', 'В плейлист'),
                    icon: Icon(Icons.playlist_add, size: 20, color: colors.onSurfaceVariant),
                    onPressed: tr != null ? () => widget.onAddTrackToPlaylist(tr) : null,
                  ),
                  IconButton(
                    tooltip: l10n.tr('Volume', 'Громкость'),
                    icon: Icon(
                      st.volume <= 0.01 ? Icons.volume_off_outlined : Icons.volume_up_outlined,
                      size: 20,
                      color: _showMobileVolume ? colors.primary : colors.onSurfaceVariant,
                    ),
                    onPressed: () => setState(() => _showMobileVolume = !_showMobileVolume),
                  ),
                  IconButton(
                    tooltip: l10n.tr('Equalizer', 'Эквалайзер'),
                    icon: Icon(
                      Icons.equalizer,
                      size: 20,
                      color: player.hasCustomEq(tr?.id)
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    onPressed: () => _openEq(tr),
                  ),
                ],
              ),
              if (recs.isNotEmpty) ...[
                const SizedBox(height: kGutterSm),
                SizedBox(
                  height: 60,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: recs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
                    itemBuilder: (_, idx) {
                      final r = recs[idx];
                      return MetroTile(
                        width: 60,
                        height: 60,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        tooltip: r.title,
                        onTap: () => player.playQueue(recs, idx),
                        child: MetroCoverArt(url: r.thumbnailUrl, colors: colors, size: 60),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        _buildEqHandle(tr),
      ],
    );
  }

  Widget _buildEqHandle(TrackItem? tr) {
    final pulling = _eqDragOffset < -4;
    return Transform.translate(
      offset: Offset(0, _eqDragOffset * 0.45),
      child: GestureDetector(
        onTap: () => _openEq(tr),
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: pulling ? colors.primary : Colors.transparent,
                width: 1,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 3,
                color: pulling ? colors.primary : colors.outline,
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.keyboard_arrow_up,
                size: 16,
                color: pulling ? colors.primary : colors.onSurfaceVariant,
              ),
              Icon(
                Icons.equalizer,
                size: 14,
                color: (pulling || player.hasCustomEq(tr?.id))
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Container(
                width: 24,
                height: 3,
                color: pulling ? colors.primary : colors.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _trackRow(
    TrackItem tr, {
    required bool isCurrent,
    required VoidCallback onPlay,
  }) {
    return GestureDetector(
      onSecondaryTap: () => _openEq(tr),
      onLongPress: () => _openEq(tr),
      child: MetroTile(
        height: 56,
        color: isCurrent ? colors.surfaceVariant : Colors.transparent,
        hoverColor: colors.surfaceVariant,
        border: isCurrent
            ? Border(left: BorderSide(color: colors.primary, width: 2))
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: onPlay,
        child: Row(
          children: [
            MetroCoverArt(url: tr.thumbnailUrl, colors: colors, size: 42, isActive: isCurrent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: isCurrent ? colors.primary : colors.onSurface,
                    ),
                  ),
                  Text(
                    tr.artists,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: MetroLiveCacheBadge(
                cacheServer: player.cacheServer,
                trackId: tr.id,
                isLocal: tr.isLocal,
                colors: colors,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l10n.tr('Next in queue', 'Далее в очередь'),
              icon: Icon(Icons.queue_play_next, size: 18, color: colors.onSurfaceVariant),
              onPressed: () {
                player.insertNext(tr);
                widget.toast.show(
                  l10n.tr('Queued next: ${tr.title}', 'Добавлено далее: ${tr.title}'),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
