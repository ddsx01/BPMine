import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart' as l10n;
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import 'equalizer_sheet.dart';

/// Minimalist flat Metro modal bottom sheet for the active playback queue.
Future<void> showQueueSheet({
  required BuildContext context,
  required MetroColors colors,
  required PlayerController player,
  required Future<void> Function(TrackItem track) onAddToPlaylist,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => _QueueSheet(
      colors: colors,
      player: player,
      onAddToPlaylist: onAddToPlaylist,
    ),
  );
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({
    required this.colors,
    required this.player,
    required this.onAddToPlaylist,
  });

  final MetroColors colors;
  final PlayerController player;
  final Future<void> Function(TrackItem track) onAddToPlaylist;

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.78;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640, maxHeight: maxH),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(top: BorderSide(color: colors.outline, width: 1)),
          ),
          child: SafeArea(
            top: false,
            child: ListenableBuilder(
              listenable: player,
              builder: (context, _) {
                final st = player.state;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(width: 36, height: 3, color: colors.outline),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.queue_music, size: 20, color: colors.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${st.queue.length}',
                              style: monoStyle(fontSize: 13, color: colors.onSurfaceVariant),
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.tr('Shuffle', 'Перемешать'),
                            icon: Icon(Icons.shuffle, size: 20, color: colors.onSurface),
                            onPressed: player.shuffle,
                          ),
                          IconButton(
                            tooltip: l10n.tr('Clear queue', 'Очистить очередь'),
                            icon: Icon(
                              Icons.delete_sweep_outlined,
                              size: 20,
                              color: colors.onSurfaceVariant,
                            ),
                            onPressed: player.clearQueueExceptCurrent,
                          ),
                          IconButton(
                            tooltip: l10n.tr('Close', 'Закрыть'),
                            icon: Icon(Icons.close, size: 20, color: colors.onSurface),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (st.queue.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              l10n.tr('Queue is empty', 'Очередь пуста'),
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                        )
                      else
                        Flexible(
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            buildDefaultDragHandles: false,
                            itemCount: st.queue.length,
                            onReorderItem: (oldIdx, newIdx) =>
                                player.reorderQueue(oldIdx, newIdx > oldIdx ? newIdx + 1 : newIdx),
                            itemBuilder: (ctx, idx) {
                              final tr = st.queue[idx];
                              final active = idx == st.currentIndex;
                              final bg = active ? colors.primary : colors.surfaceVariant;
                              final fg = active ? colors.onPrimary : colors.onSurface;
                              final subFg = active ? colors.onPrimary : colors.onSurfaceVariant;
                              return Padding(
                                key: ValueKey('${tr.id}_$idx'),
                                padding: const EdgeInsets.only(bottom: kGutterXs),
                                child: MetroTile(
                                  height: 58,
                                  color: bg,
                                  hoverColor: active ? colors.primary : colors.surfaceHover,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  onTap: () => player.playQueue(st.queue, idx),
                                  child: Row(
                                    children: [
                                      ReorderableDragStartListener(
                                        index: idx,
                                        child: Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: Icon(Icons.drag_indicator, size: 18, color: subFg),
                                        ),
                                      ),
                                      MetroCoverArt(url: tr.thumbnailUrl, colors: colors, size: 40),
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
                                                color: fg,
                                              ),
                                            ),
                                            Text(
                                              tr.artists,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 11, color: subFg),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(right: 2),
                                        child: MetroLiveCacheBadge(
                                          cacheServer: player.cacheServer,
                                          trackId: tr.id,
                                          isLocal: tr.isLocal,
                                          colors: colors,
                                          onPrimary: active,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: l10n.tr('Track EQ', 'EQ для трека'),
                                        icon: Icon(Icons.equalizer, size: 18, color: subFg),
                                        onPressed: () => showEqualizerSheet(
                                          context: ctx,
                                          colors: colors,
                                          player: player,
                                          targetTrack: tr,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: l10n.tr('Add to playlist', 'В плейлист'),
                                        icon: Icon(Icons.playlist_add, size: 18, color: subFg),
                                        onPressed: () => onAddToPlaylist(tr),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: l10n.tr('Remove', 'Убрать'),
                                        icon: Icon(Icons.close, size: 16, color: subFg),
                                        onPressed: () => player.removeFromQueue(idx),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
