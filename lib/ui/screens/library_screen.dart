import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../compass/compass_canvas.dart';
import '../theme/metro_theme.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.allSongs,
    required this.favorites,
    required this.onToggleLike,
    required this.onDeleteSong,
  });

  final MetroColors colors;
  final PlayerController player;
  final List<Song> allSongs;
  final List<Song> favorites;
  final Future<void> Function(String songId) onToggleLike;
  final Future<void> Function(String songId) onDeleteSong;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _tab = 0; // 0 = все треки, 1 = избранное, 2 = локальные
  int _selectedIdx = 0;
  int _liveTick = 0;
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    _liveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() => _liveTick++);
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  List<Song> _currentList() {
    switch (_tab) {
      case 1:
        return widget.favorites;
      case 2:
        return widget.allSongs.where((s) => s.isLocal).toList();
      default:
        return widget.allSongs;
    }
  }

  TrackItem _toTrack(Song s) => TrackItem(
        id: s.id,
        title: s.title,
        artists: s.artistsText,
        durationMs: s.durationMs,
        thumbnailUrl: s.thumbnailUrl,
        isLocal: s.isLocal,
        localPath: s.localPath,
        explicit: s.explicit,
      );

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final songs = _currentList();
    if (_selectedIdx >= songs.length) _selectedIdx = 0;
    final selected = songs.isNotEmpty ? songs[_selectedIdx] : null;
    final liveArtist = songs.isNotEmpty
        ? (songs[_liveTick % songs.length].artistsText.isNotEmpty
            ? songs[_liveTick % songs.length].artistsText
            : songs[_liveTick % songs.length].title)
        : 'Моя коллекция';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
        final btnSz = isDesktop ? 44.0 : 40.0;
        final cols = isDesktop ? 4 : 2;

        return Padding(
          padding: EdgeInsets.all(isDesktop ? kGutterLg : kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        MetroSectionHeader(
                          title: 'медиатека',
                          colors: colors,
                          isDesktop: isDesktop,
                        ),
                        if (isDesktop) ...[
                          const SizedBox(width: kGutterMd),
                          _tabButton('все треки', 0, colors),
                          const SizedBox(width: kGutterMd),
                          _tabButton('избранное', 1, colors),
                          const SizedBox(width: kGutterMd),
                          _tabButton('локальные', 2, colors),
                        ],
                      ],
                    ),
                  ),
                  if (!isDesktop)
                    MetroTile(
                      width: btnSz,
                      height: btnSz,
                      color: colors.surfaceVariant,
                      hoverColor: colors.surfaceHover,
                      onTap: () => context.goToPlane(CompassPlane.center),
                      child: Icon(Icons.east, size: 20, color: colors.onSurface),
                    )
                  else
                    Row(
                      children: [
                        MetroTile(
                          width: btnSz,
                          height: btnSz,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          onTap: selected != null
                              ? () => widget.player.insertNext(_toTrack(selected))
                              : null,
                          child: Icon(Icons.queue_play_next, size: 20, color: colors.onSurface),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: btnSz,
                          height: btnSz,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          onTap: selected != null ? () => widget.onToggleLike(selected.id) : null,
                          child: Icon(Icons.favorite_border, size: 20, color: colors.onSurface),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: btnSz,
                          height: btnSz,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          onTap: selected != null ? () => widget.onDeleteSong(selected.id) : null,
                          child: Icon(Icons.delete_outline, size: 20, color: colors.danger),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: btnSz,
                          height: btnSz,
                          color: colors.primary,
                          hoverColor: colors.surfaceHover,
                          onTap: () => context.goToPlane(CompassPlane.center),
                          child: Icon(Icons.play_arrow, size: 22, color: colors.onPrimary),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: kGutterMd),
              // Scrollable Live Tile + Cover Grid
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: kGutterXs),
                        child: isDesktop
                            ? Row(
                                children: [
                                  Expanded(
                                    child: _liveTile(
                                      colors: colors,
                                      bg: colors.primary,
                                      fg: colors.onPrimary,
                                      count: pluralRu(songs.length, 'ТРЕК', 'ТРЕКА', 'ТРЕКОВ'),
                                      title: liveArtist,
                                      icon: Icons.play_arrow,
                                      onTap: () {
                                        if (songs.isNotEmpty) {
                                          widget.player.playQueue(songs.map(_toTrack).toList(), 0);
                                          context.goToPlane(CompassPlane.center);
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: kGutterXs),
                                  Expanded(
                                    child: _liveTile(
                                      colors: colors,
                                      bg: colors.surfaceVariant,
                                      fg: colors.onSurface,
                                      count: pluralRu(
                                        widget.favorites.length,
                                        'ТРЕК',
                                        'ТРЕКА',
                                        'ТРЕКОВ',
                                      ),
                                      title: 'Избранное',
                                      icon: Icons.favorite,
                                      iconColor: colors.primary,
                                      onTap: () {
                                        if (widget.favorites.isNotEmpty) {
                                          widget.player.playQueue(
                                            widget.favorites.map(_toTrack).toList(),
                                            0,
                                          );
                                          context.goToPlane(CompassPlane.center);
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              )
                            : _liveTile(
                                colors: colors,
                                bg: colors.primary,
                                fg: colors.onPrimary,
                                count: pluralRu(songs.length, 'ТРЕК', 'ТРЕКА', 'ТРЕКОВ'),
                                title: liveArtist,
                                icon: Icons.play_arrow,
                                onTap: () {
                                  if (songs.isNotEmpty) {
                                    widget.player.playQueue(songs.map(_toTrack).toList(), 0);
                                    context.goToPlane(CompassPlane.center);
                                  }
                                },
                              ),
                      ),
                    ),
                    SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: kGutterXs,
                        mainAxisSpacing: kGutterXs,
                        childAspectRatio: 1,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, idx) {
                          final song = songs[idx];
                          return MetroTile(
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: () {
                              setState(() => _selectedIdx = idx);
                              widget.player.playQueue(songs.map(_toTrack).toList(), idx);
                              context.goToPlane(CompassPlane.center);
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                MetroCoverArt(url: song.thumbnailUrl, colors: colors),
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    width: double.infinity,
                                    color: colors.surface.withValues(alpha: 0.85),
                                    padding: const EdgeInsets.all(8),
                                    child: Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        childCount: songs.length,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isDesktop) ...[
                const SizedBox(height: kGutterSm),
                Row(
                  children: [
                    Expanded(
                      child: MetroTile(
                        height: 48,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        onTap: selected != null
                            ? () => widget.player.insertNext(_toTrack(selected))
                            : null,
                        child: Icon(Icons.queue_play_next, color: colors.onSurface),
                      ),
                    ),
                    const SizedBox(width: kGutterXs),
                    Expanded(
                      child: MetroTile(
                        height: 48,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        onTap: selected != null ? () => widget.onToggleLike(selected.id) : null,
                        child: Icon(Icons.playlist_add, color: colors.onSurface),
                      ),
                    ),
                    const SizedBox(width: kGutterXs),
                    Expanded(
                      child: MetroTile(
                        height: 48,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        onTap: selected != null ? () => widget.onDeleteSong(selected.id) : null,
                        child: Icon(Icons.delete_outline, color: colors.danger),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _tabButton(String label, int index, MetroColors colors) {
    final active = _tab == index;
    return GestureDetector(
      onTap: () => setState(() => _tab = index),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w300,
          color: active ? colors.primary : colors.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _liveTile({
    required MetroColors colors,
    required Color bg,
    required Color fg,
    required String count,
    required String title,
    required IconData icon,
    Color? iconColor,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      height: 82,
      color: bg,
      hoverColor: colors.surfaceHover,
      padding: const EdgeInsets.all(kGutterMd),
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  count,
                  style: TextStyle(
                    fontFamily: 'SourceCodePro',
                    fontSize: 11,
                    color: iconColor ?? fg,
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w400, color: fg),
                ),
              ],
            ),
          ),
          Icon(icon, size: 26, color: iconColor ?? fg),
        ],
      ),
    );
  }
}
