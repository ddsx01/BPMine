import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import 'playback_animations.dart';

/// Tactile flat Metro bottom navigation slider with a solid draggable thumb
/// synchronized 1:1 with [PageController].
class BottomNavSlider extends StatelessWidget {
  const BottomNavSlider({
    super.key,
    required this.colors,
    required this.pageController,
    required this.currentIndex,
    required this.onSelectPage,
  });

  final MetroColors colors;
  final PageController pageController;
  final int currentIndex;
  final ValueChanged<int> onSelectPage;

  static List<({IconData icon, IconData activeIcon, String label})> get _tabs => [
        (
          icon: Icons.waves_outlined,
          activeIcon: Icons.waves,
          label: tr('Wave & Player', 'Волна и плеер'),
        ),
        (
          icon: Icons.library_music_outlined,
          activeIcon: Icons.library_music,
          label: tr('Library', 'Библиотека'),
        ),
        (
          icon: Icons.settings_outlined,
          activeIcon: Icons.settings,
          label: tr('Settings', 'Настройки'),
        ),
      ];

  void _dragTo(double localX, double trackWidth) {
    if (!pageController.hasClients || pageController.positions.length != 1) return;
    final pos = pageController.position;
    final maxPage = (_tabs.length - 1).toDouble();
    final tabW = trackWidth / _tabs.length;
    final targetPage = ((localX - tabW / 2) / (trackWidth - tabW)).clamp(0.0, 1.0) * maxPage;
    pos.jumpTo(targetPage * pos.viewportDimension);
  }

  void _snapNearest() {
    if (!pageController.hasClients || pageController.positions.length != 1) return;
    final page = (pageController.page ?? currentIndex.toDouble()).round().clamp(0, _tabs.length - 1);
    onSelectPage(page);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: colors.surfaceVariant,
                border: Border.all(
                  color: colors.outline.withValues(alpha: 0.55),
                  width: 1,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final trackW = constraints.maxWidth;
                  final tabW = trackW / _tabs.length;
                  const inset = 3.0;

                  return MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (d) => _dragTo(d.localPosition.dx, trackW),
                      onHorizontalDragUpdate: (d) => _dragTo(d.localPosition.dx, trackW),
                      onHorizontalDragEnd: (_) => _snapNearest(),
                      onHorizontalDragCancel: _snapNearest,
                      child: Stack(
                        children: [
                          // Solid flat sliding Metro thumb
                          AnimatedBuilder(
                            animation: pageController,
                            builder: (context, _) {
                              double page = currentIndex.toDouble();
                              if (pageController.hasClients &&
                                  pageController.positions.length == 1) {
                                page = pageController.page ?? page;
                              }
                              final left = page.clamp(0.0, (_tabs.length - 1).toDouble()) * tabW;
                              return Positioned(
                                left: left + inset,
                                top: inset,
                                bottom: inset,
                                width: tabW - inset * 2,
                                child: Container(color: colors.primary),
                              );
                            },
                          ),
                          // Icons on top (active icon turns colors.onPrimary)
                          AnimatedBuilder(
                            animation: pageController,
                            builder: (context, _) {
                              double page = currentIndex.toDouble();
                              if (pageController.hasClients &&
                                  pageController.positions.length == 1) {
                                page = pageController.page ?? page;
                              }
                              final activeIdx = page.round().clamp(0, _tabs.length - 1);
                              return Row(
                                children: List.generate(_tabs.length, (i) {
                                  final tab = _tabs[i];
                                  final selected = activeIdx == i;
                                  return Expanded(
                                    child: Semantics(
                                      button: true,
                                      selected: selected,
                                      label: tab.label,
                                      child: Tooltip(
                                        message: tab.label,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => onSelectPage(i),
                                          child: Center(
                                            child: AnimatedScale(
                                              scale: (selected &&
                                                      !MediaQuery.disableAnimationsOf(context))
                                                  ? 1.12
                                                  : 1.0,
                                              duration: MediaQuery.disableAnimationsOf(context)
                                                  ? Duration.zero
                                                  : const Duration(milliseconds: 160),
                                              curve: Curves.easeOutCubic,
                                              child: Icon(
                                                selected ? tab.activeIcon : tab.icon,
                                                size: 20,
                                                color: selected
                                                    ? colors.onPrimary
                                                    : colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sleek 52px mini-player strip shown above the bottom slider when outside the player page.
class MetroMiniPlayer extends StatelessWidget {
  const MetroMiniPlayer({
    super.key,
    required this.colors,
    required this.player,
    required this.onOpenPlayer,
    required this.onOpenEq,
    this.visible = true,
  });

  final MetroColors colors;
  final PlayerController player;
  final VoidCallback onOpenPlayer;
  final VoidCallback onOpenEq;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final st = player.state;
        final track = st.currentTrack;
        final show = visible && track != null;

        return AnimatedSize(
          duration: disable ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: show
              ? _buildBar(st, track)
              : const SizedBox(width: double.infinity, height: 0),
        );
      },
    );
  }

  Widget _buildBar(PlayerState st, TrackItem track) {
    final durMs = st.duration.inMilliseconds;

    return GestureDetector(
      onTap: onOpenPlayer,
      child: Container(
        height: 52,
        color: colors.surfaceVariant,
        child: Column(
          children: [
            SizedBox(
              height: 2,
              width: double.infinity,
              child: Stack(
                children: [
                  Container(color: colors.outline.withValues(alpha: 0.4)),
                  ValueListenableBuilder<Duration>(
                    valueListenable: player.positionNotifier,
                    builder: (_, pos, _) {
                      final frac = durMs > 0
                          ? (pos.inMilliseconds / durMs).clamp(0.0, 1.0)
                          : 0.0;
                      return FractionallySizedBox(
                        widthFactor: frac,
                        child: Container(color: colors.primary),
                      );
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    MetroCoverArt(
                      url: track.thumbnailUrl,
                      colors: colors,
                      size: 36,
                      animateTrackChange: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            track.artists,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (st.isPlaying) ...[
                      SizedBox(
                        width: 24,
                        child: MetroSpectrumVisualizer(
                          color: colors.primary,
                          isPlaying: st.isPlaying,
                          trackSeed: track.id,
                          eqBands: st.eqBands,
                          speed: st.speed,
                          barCount: 6,
                          height: 16,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      tooltip: tr('Equalizer', 'Эквалайзер'),
                      icon: Icon(
                        Icons.equalizer,
                        size: 20,
                        color: player.hasCustomEq(track.id)
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      onPressed: onOpenEq,
                    ),
                    IconButton(
                      tooltip: st.isPlaying
                          ? tr('Pause', 'Пауза')
                          : tr('Play', 'Воспроизвести'),
                      icon: MetroIconSwap(
                        icon: st.isPlaying ? Icons.pause : Icons.play_arrow,
                        size: 22,
                        color: colors.onSurface,
                        opticalOffset: st.isPlaying ? Offset.zero : const Offset(1.0, 0),
                      ),
                      onPressed: player.togglePlayPause,
                    ),
                    IconButton(
                      tooltip: tr('Next track', 'Следующий трек'),
                      icon: Icon(Icons.skip_next, size: 22, color: colors.onSurface),
                      onPressed: player.next,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
