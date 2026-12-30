import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;

import '../../core/db/app_database.dart';
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../compass/compass_canvas.dart';
import '../theme/metro_theme.dart';

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.songs,
    required this.isLiked,
    required this.onToggleLike,
    required this.onToggleTheme,
  });

  final MetroColors colors;
  final PlayerController player;
  final List<Song> songs;
  final bool isLiked;
  final VoidCallback onToggleLike;
  final VoidCallback onToggleTheme;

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
              padding: EdgeInsets.all(isDesktop ? kGutterLg : kGutterMd),
              child: isDesktop
                  ? _buildDesktop(context, st)
                  : _buildMobile(context, st),
            );
          },
        );
      },
    );
  }

  Widget _buildMobile(BuildContext context, PlayerState st) {
    final tr = st.currentTrack;
    final badge = tr == null ? 'STREAM' : (tr.isLocal ? 'LOCAL' : 'STREAM');

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: MetroSectionHeader(
                title: 'сейчас играет',
                colors: colors,
                isDesktop: false,
              ),
            ),
            Row(
              children: [
                MetroTile(
                  width: 40,
                  height: 40,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  onTap: () => context.goToPlane(CompassPlane.west),
                  child: Icon(Icons.library_music_outlined, size: 20, color: colors.onSurface),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 40,
                  height: 40,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  onTap: () => context.goToPlane(CompassPlane.east),
                  child: Icon(Icons.tune, size: 20, color: colors.onSurface),
                ),
              ],
            ),
          ],
        ),
        // Central 4-module stack
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: MetroCoverArt(url: tr?.thumbnailUrl ?? '', colors: colors),
                  ),
                  const SizedBox(height: kGutterXs),
                  Container(
                    width: double.infinity,
                    color: colors.surfaceVariant,
                    padding: const EdgeInsets.all(kGutterMd),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr?.title ?? 'Нет активного трека',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tr?.artists ?? 'Выберите трек в поиске',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: kGutterSm),
                        Text(
                          badge,
                          style: TextStyle(
                            fontFamily: 'SourceCodePro',
                            fontSize: 12,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kGutterSm),
                  _buildScrubber(context, st, showRemaining: false),
                  const SizedBox(height: kGutterSm),
                  // 4 square transport tiles
                  Row(
                    children: [
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: MetroTile(
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: player.previous,
                            child: Icon(Icons.skip_previous, size: 28, color: colors.onSurface),
                          ),
                        ),
                      ),
                      const SizedBox(width: kGutterXs),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: MetroTile(
                            color: colors.primary,
                            hoverColor: colors.surfaceHover,
                            onTap: player.togglePlayPause,
                            child: Icon(
                              st.isPlaying ? Icons.pause : Icons.play_arrow,
                              size: 32,
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: kGutterXs),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: MetroTile(
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: player.next,
                            child: Icon(Icons.skip_next, size: 28, color: colors.onSurface),
                          ),
                        ),
                      ),
                      const SizedBox(width: kGutterXs),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: MetroTile(
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: () => context.goToPlane(CompassPlane.north),
                            child: Icon(Icons.queue_music, size: 26, color: colors.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: kGutterSm),
        // Bottom 4-tile footer
        Row(
          children: [
            Expanded(
              child: MetroTile(
                height: 48,
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: player.shuffle,
                child: Icon(Icons.shuffle, size: 20, color: colors.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: kGutterXs),
            Expanded(
              child: MetroTile(
                height: 48,
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: player.cycleRepeat,
                child: Icon(
                  st.repeatMode == RepeatMode.track ? Icons.repeat_one : Icons.repeat,
                  size: 20,
                  color: st.repeatMode == RepeatMode.off ? colors.onSurfaceVariant : colors.primary,
                ),
              ),
            ),
            const SizedBox(width: kGutterXs),
            Expanded(
              child: MetroTile(
                height: 48,
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: () => context.goToPlane(CompassPlane.east),
                child: Icon(Icons.volume_up_outlined, size: 20, color: colors.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: kGutterXs),
            Expanded(
              child: MetroTile(
                height: 48,
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: () => context.goToPlane(CompassPlane.south),
                child: Icon(Icons.search, size: 20, color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesktop(BuildContext context, PlayerState st) {
    final tr = st.currentTrack;
    final badge = tr == null ? 'LIBMPV · STREAM' : (tr.isLocal ? 'LIBMPV · LOCAL' : 'LIBMPV · STREAM');
    final upcomingStart = (st.currentIndex + 1).clamp(0, st.queue.length);
    final upcoming = st.queue.skip(upcomingStart).take(4).toList();

    return Column(
      children: [
        // Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                MetroSectionHeader(title: 'сейчас играет', colors: colors, isDesktop: true),
                const SizedBox(width: kGutterMd),
                Text(
                  badge,
                  style: TextStyle(fontFamily: 'SourceCodePro', fontSize: 12, color: colors.primary),
                ),
              ],
            ),
            Row(
              children: [
                _navTile(Icons.queue_music, () => context.goToPlane(CompassPlane.north)),
                const SizedBox(width: kGutterXs),
                _navTile(Icons.library_music_outlined, () => context.goToPlane(CompassPlane.west)),
                const SizedBox(width: kGutterXs),
                _navTile(Icons.tune, () => context.goToPlane(CompassPlane.east)),
                const SizedBox(width: kGutterXs),
                _navTile(Icons.search, () => context.goToPlane(CompassPlane.south)),
                const SizedBox(width: kGutterXs),
                _navTile(Icons.contrast, onToggleTheme),
              ],
            ),
          ],
        ),
        const SizedBox(height: kGutterMd),
        // 2-column main area
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left 42%
              Expanded(
                flex: 42,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: MetroCoverArt(url: tr?.thumbnailUrl ?? '', colors: colors),
                    ),
                    const SizedBox(height: kGutterSm),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '#${(st.currentIndex + 1).toString().padLeft(2, '0')} / QUEUE',
                                style: TextStyle(
                                  fontFamily: 'SourceCodePro',
                                  fontSize: 11,
                                  color: colors.primary,
                                ),
                              ),
                              Text(
                                tr?.title ?? 'Нет активного трека',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w400,
                                  color: colors.onSurface,
                                ),
                              ),
                              Text(
                                tr?.artists ?? 'Выберите трек в поиске или медиатеке',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: kGutterSm),
                        MetroTile(
                          width: 44,
                          height: 44,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          onTap: tr != null ? onToggleLike : null,
                          child: Icon(
                            isLiked ? Icons.favorite : Icons.favorite_border,
                            color: isLiked ? colors.primary : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: kGutterSm),
                    Container(
                      color: colors.surfaceVariant,
                      padding: const EdgeInsets.all(12),
                      child: _buildScrubber(context, st, showRemaining: true, trackColor: colors.surface),
                    ),
                    const SizedBox(height: kGutterSm),
                    Expanded(
                      flex: 2,
                      child: Container(
                        color: colors.surfaceVariant,
                        padding: const EdgeInsets.all(kGutterMd),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'ВЫХОД: LIBMPV',
                                  style: TextStyle(
                                    fontFamily: 'SourceCodePro',
                                    fontSize: 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  st.isPlaying ? 'PLAYING' : 'PAUSED',
                                  style: TextStyle(
                                    fontFamily: 'SourceCodePro',
                                    fontSize: 11,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: List.generate(14, (i) {
                                    final phase = (st.position.inMilliseconds / 180.0) + i * 0.55;
                                    final hFrac = st.isPlaying
                                        ? 0.2 + 0.72 * math.sin(phase).abs()
                                        : 0.18 + 0.15 * ((i * 7) % 5) / 4.0;
                                    return Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 2),
                                        child: FractionallySizedBox(
                                          heightFactor: hFrac,
                                          alignment: Alignment.bottomCenter,
                                          child: Container(color: colors.primary),
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: kGutterMd),
              // Right 58%
              Expanded(
                flex: 58,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Transport row
                    SizedBox(
                      height: 84,
                      child: Row(
                        children: [
                          Expanded(
                            child: MetroTile(
                              color: colors.surfaceVariant,
                              hoverColor: colors.surfaceHover,
                              onTap: player.previous,
                              child: Icon(Icons.skip_previous, size: 30, color: colors.onSurface),
                            ),
                          ),
                          const SizedBox(width: kGutterXs),
                          Expanded(
                            flex: 11,
                            child: MetroTile(
                              color: colors.primary,
                              hoverColor: colors.surfaceHover,
                              onTap: player.togglePlayPause,
                              child: Icon(
                                st.isPlaying ? Icons.pause : Icons.play_arrow,
                                size: 36,
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: kGutterXs),
                          Expanded(
                            child: MetroTile(
                              color: colors.surfaceVariant,
                              hoverColor: colors.surfaceHover,
                              onTap: player.next,
                              child: Icon(Icons.skip_next, size: 30, color: colors.onSurface),
                            ),
                          ),
                          const SizedBox(width: kGutterXs),
                          Expanded(
                            flex: 10,
                            child: Column(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: MetroTile(
                                          color: colors.surfaceVariant,
                                          hoverColor: colors.surfaceHover,
                                          onTap: player.shuffle,
                                          child: Icon(Icons.shuffle, size: 18, color: colors.onSurface),
                                        ),
                                      ),
                                      const SizedBox(width: kGutterXs),
                                      Expanded(
                                        child: MetroTile(
                                          color: colors.surfaceVariant,
                                          hoverColor: colors.surfaceHover,
                                          onTap: player.cycleRepeat,
                                          child: Icon(
                                            st.repeatMode == RepeatMode.track
                                                ? Icons.repeat_one
                                                : Icons.repeat,
                                            size: 18,
                                            color: st.repeatMode == RepeatMode.off
                                                ? colors.onSurface
                                                : colors.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: kGutterXs),
                                Expanded(child: _buildDesktopVolumeTile(context, st.volume)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: kGutterSm),
                    // Up Next 2x2 card
                    Container(
                      color: colors.surfaceVariant,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Далее в очереди',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              MetroTile(
                                width: 28,
                                height: 28,
                                color: colors.surfaceVariant,
                                hoverColor: colors.surfaceHover,
                                onTap: () => context.goToPlane(CompassPlane.north),
                                child: Icon(Icons.open_in_new, size: 16, color: colors.primary),
                              ),
                            ],
                          ),
                          const SizedBox(height: kGutterSm),
                          if (upcoming.isEmpty)
                            Text(
                              'Очередь пуста. Откройте поиск, чтобы добавить треки.',
                              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                            )
                          else
                            GridView.count(
                              crossAxisCount: 2,
                              shrinkWrap: true,
                              crossAxisSpacing: kGutterXs,
                              mainAxisSpacing: kGutterXs,
                              childAspectRatio: 4.5,
                              physics: const NeverScrollableScrollPhysics(),
                              children: List.generate(upcoming.length, (i) {
                                final u = upcoming[i];
                                final qIdx = upcomingStart + i;
                                return MetroTile(
                                  color: colors.surface,
                                  hoverColor: colors.surfaceHover,
                                  padding: const EdgeInsets.all(6),
                                  onTap: () => player.playQueue(st.queue, qIdx),
                                  child: Row(
                                    children: [
                                      MetroCoverArt(url: u.thumbnailUrl, colors: colors, size: 40),
                                      const SizedBox(width: kGutterSm),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              u.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: colors.onSurface),
                                            ),
                                            Text(
                                              u.artists,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        formatDuration(Duration(milliseconds: u.durationMs)),
                                        style: TextStyle(fontFamily: 'SourceCodePro', fontSize: 11, color: colors.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: kGutterSm),
                    // Bottom row: 2 quick library covers + Mini EQ
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(flex: 28, child: _quickCover(0)),
                          const SizedBox(width: kGutterSm),
                          Expanded(flex: 28, child: _quickCover(1)),
                          const SizedBox(width: kGutterSm),
                          Expanded(
                            flex: 44,
                            child: MetroTile(
                              color: colors.surfaceVariant,
                              hoverColor: colors.surfaceHover,
                              padding: const EdgeInsets.all(14),
                              onTap: () => context.goToPlane(CompassPlane.east),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'EQ: ${st.eqPresetName}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                      Icon(Icons.tune, size: 18, color: colors.primary),
                                    ],
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: kEq5Indices.map((bi) {
                                          return Expanded(
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 2),
                                              child: FractionallySizedBox(
                                                heightFactor: st.eqBands[bi].clamp(0.08, 1.0),
                                                alignment: Alignment.bottomCenter,
                                                child: Container(color: colors.primary),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _navTile(IconData icon, VoidCallback onTap) {
    return MetroTile(
      width: 44,
      height: 44,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      onTap: onTap,
      child: Icon(icon, size: 20, color: colors.onSurface),
    );
  }

  Widget _quickCover(int index) {
    if (index >= songs.length) {
      return Container(color: colors.surfaceVariant);
    }
    final song = songs[index];
    return MetroTile(
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      onTap: () {
        final queue = songs
            .map((s) => TrackItem(
                  id: s.id,
                  title: s.title,
                  artists: s.artistsText,
                  durationMs: s.durationMs,
                  thumbnailUrl: s.thumbnailUrl,
                  isLocal: s.isLocal,
                  localPath: s.localPath,
                ))
            .toList();
        player.playQueue(queue, index);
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
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.onSurface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopVolumeTile(BuildContext context, double volume) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.max(1.0, constraints.maxWidth);
        void update(Offset local) {
          player.setVolume((local.dx / w).clamp(0.0, 1.0));
        }

        return GestureDetector(
          onHorizontalDragStart: (d) {
            context.setCanvasLocked(true);
            update(d.localPosition);
          },
          onHorizontalDragUpdate: (d) => update(d.localPosition),
          onHorizontalDragEnd: (_) => context.setCanvasLocked(false),
          onHorizontalDragCancel: () => context.setCanvasLocked(false),
          onTapDown: (d) => update(d.localPosition),
          child: Container(
            color: colors.surfaceVariant,
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.bottomLeft,
                  child: FractionallySizedBox(
                    widthFactor: volume.clamp(0.0, 1.0),
                    child: Container(height: 3, color: colors.primary),
                  ),
                ),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.volume_up_outlined, size: 16, color: colors.onSurface),
                      const SizedBox(width: 4),
                      Text(
                        '${(volume * 100).round()}%',
                        style: TextStyle(
                          fontFamily: 'SourceCodePro',
                          fontSize: 12,
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildScrubber(
    BuildContext context,
    PlayerState st, {
    required bool showRemaining,
    Color? trackColor,
  }) {
    final durMs = st.duration.inMilliseconds;
    final posMs = st.position.inMilliseconds.clamp(0, math.max(1, durMs));
    final frac = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
    final rightText = (showRemaining && durMs > 0)
        ? '-${formatDuration(st.duration - st.position)} / ${formatDuration(st.duration)}'
        : formatDuration(st.duration);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.max(1.0, constraints.maxWidth);
        void seekAt(Offset local) {
          if (durMs <= 0) return;
          final r = (local.dx / w).clamp(0.0, 1.0);
          player.seek(Duration(milliseconds: (durMs * r).round()));
        }

        return Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) {
                context.setCanvasLocked(true);
                seekAt(d.localPosition);
              },
              onHorizontalDragUpdate: (d) => seekAt(d.localPosition),
              onHorizontalDragEnd: (_) => context.setCanvasLocked(false),
              onHorizontalDragCancel: () => context.setCanvasLocked(false),
              onTapDown: (d) => seekAt(d.localPosition),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Container(
                  height: 4,
                  width: double.infinity,
                  color: trackColor ?? colors.outline,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: frac,
                    child: Container(height: 4, color: colors.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(height: kGutterXs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatDuration(st.position),
                  style: TextStyle(
                    fontFamily: 'SourceCodePro',
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  rightText,
                  style: TextStyle(
                    fontFamily: 'SourceCodePro',
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
