import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../player/player_controller.dart';
import '../compass/compass_canvas.dart';
import '../theme/metro_theme.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.playlists,
    required this.onCreatePlaylist,
  });

  final MetroColors colors;
  final PlayerController player;
  final List<Playlist> playlists;
  final Future<void> Function(String name) onCreatePlaylist;

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  bool _showNewPlaylist = false;
  final _newPlController = TextEditingController();

  @override
  void dispose() {
    _newPlController.dispose();
    super.dispose();
  }

  Future<void> _submitPlaylist() async {
    final name = _newPlController.text.trim();
    if (name.isEmpty) return;
    _newPlController.clear();
    setState(() => _showNewPlaylist = false);
    await widget.onCreatePlaylist(name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return ListenableBuilder(
      listenable: widget.player,
      builder: (context, _) {
        final st = widget.player.state;
        final totalMs = st.queue.fold<int>(0, (sum, t) => sum + t.durationMs);
        final meta =
            '${pluralRu(st.queue.length, 'ТРЕК', 'ТРЕКА', 'ТРЕКОВ')} · ${formatDuration(Duration(milliseconds: totalMs))}';

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
            final btnSz = isDesktop ? 44.0 : 40.0;

            return Padding(
              padding: EdgeInsets.all(isDesktop ? kGutterLg : kGutterMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: MetroSectionHeader(
                                title: 'очередь',
                                colors: colors,
                                isDesktop: isDesktop,
                              ),
                            ),
                            if (isDesktop) ...[
                              const SizedBox(width: kGutterMd),
                              Text(
                                meta,
                                style: TextStyle(
                                  fontFamily: 'SourceCodePro',
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          MetroTile(
                            width: btnSz,
                            height: btnSz,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: widget.player.shuffle,
                            child: Icon(Icons.shuffle, size: 18, color: colors.onSurface),
                          ),
                          const SizedBox(width: kGutterXs),
                          MetroTile(
                            width: btnSz,
                            height: btnSz,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: () => setState(() => _showNewPlaylist = !_showNewPlaylist),
                            child: Icon(Icons.playlist_add, size: 20, color: colors.onSurface),
                          ),
                          const SizedBox(width: kGutterXs),
                          MetroTile(
                            width: btnSz,
                            height: btnSz,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            onTap: widget.player.clearQueueExceptCurrent,
                            child: Icon(Icons.delete_sweep_outlined, size: 20, color: colors.onSurfaceVariant),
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
                  if (_showNewPlaylist) ...[
                    const SizedBox(height: kGutterSm),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _newPlController,
                            style: TextStyle(color: colors.onSurface),
                            decoration: InputDecoration(
                              hintText: 'Новый плейлист...',
                              hintStyle: TextStyle(color: colors.onSurfaceVariant),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                            onSubmitted: (_) => _submitPlaylist(),
                          ),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: 48,
                          height: 48,
                          color: colors.primary,
                          hoverColor: colors.surfaceHover,
                          onTap: _submitPlaylist,
                          child: Icon(Icons.add, color: colors.onPrimary),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: kGutterMd),
                  Expanded(
                    child: isDesktop
                        ? _buildDesktopBody(colors, st)
                        : _buildMobileBody(colors, st, meta),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDesktopBody(MetroColors colors, PlayerState st) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 34,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heroCard(colors, st, true),
                const SizedBox(height: kGutterSm),
                _playlistsGrid(colors),
              ],
            ),
          ),
        ),
        const SizedBox(width: kGutterMd),
        Expanded(
          flex: 66,
          child: st.queue.isEmpty
              ? Center(
                  child: Text(
                    'Очередь пуста. Перейдите в поиск.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: kGutterSm,
                    mainAxisSpacing: kGutterSm,
                    mainAxisExtent: 64,
                  ),
                  itemCount: st.queue.length,
                  itemBuilder: (_, idx) => _queueTile(colors, st, idx),
                ),
        ),
      ],
    );
  }

  Widget _buildMobileBody(MetroColors colors, PlayerState st, String meta) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heroCard(colors, st, false),
        const SizedBox(height: kGutterSm),
        Text(
          meta,
          style: TextStyle(
            fontFamily: 'SourceCodePro',
            fontSize: 11,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: kGutterXs),
        Expanded(
          child: st.queue.isEmpty
              ? Center(
                  child: Text(
                    'Очередь пуста. Свайпните вниз на поиск.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  itemCount: st.queue.length,
                  separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
                  itemBuilder: (_, idx) => _queueTile(colors, st, idx),
                ),
        ),
        if (widget.playlists.isNotEmpty) ...[
          const SizedBox(height: kGutterSm),
          _playlistsGrid(colors),
        ],
      ],
    );
  }

  Widget _heroCard(MetroColors colors, PlayerState st, bool isDesktop) {
    final tr = st.currentTrack;
    return Container(
      color: colors.primary,
      padding: const EdgeInsets.all(kGutterMd),
      child: isDesktop
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: MetroCoverArt(url: tr?.thumbnailUrl ?? '', colors: colors),
                ),
                const SizedBox(height: kGutterMd),
                Text(
                  'СЕЙЧАС ИГРАЕТ',
                  style: TextStyle(
                    fontFamily: 'SourceCodePro',
                    fontSize: 11,
                    color: colors.onPrimary,
                  ),
                ),
                Text(
                  tr?.title ?? 'Нет активного трека',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    color: colors.onPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        tr?.artists ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: colors.onPrimary),
                      ),
                    ),
                    if (tr != null)
                      Text(
                        formatDuration(Duration(milliseconds: tr.durationMs)),
                        style: TextStyle(
                          fontFamily: 'SourceCodePro',
                          fontSize: 12,
                          color: colors.onPrimary,
                        ),
                      ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                MetroCoverArt(url: tr?.thumbnailUrl ?? '', colors: colors, size: 48),
                const SizedBox(width: kGutterSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'СЕЙЧАС ИГРАЕТ',
                        style: TextStyle(
                          fontFamily: 'SourceCodePro',
                          fontSize: 10,
                          color: colors.onPrimary,
                        ),
                      ),
                      Text(
                        tr?.title ?? 'Нет активного трека',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: colors.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _playlistsGrid(MetroColors colors) {
    if (widget.playlists.isEmpty) return const SizedBox.shrink();
    final shown = widget.playlists.take(2).toList();
    return Row(
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const SizedBox(width: kGutterSm),
          Expanded(
            child: Container(
              color: colors.surfaceVariant,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.queue_music, size: 18, color: colors.primary),
                  const SizedBox(height: kGutterSm),
                  Text(
                    shown[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _queueTile(MetroColors colors, PlayerState st, int idx) {
    final tr = st.queue[idx];
    final active = idx == st.currentIndex;
    final bg = active ? colors.primary : colors.surfaceVariant;
    final fg = active ? colors.onPrimary : colors.onSurface;
    final subFg = active ? colors.onPrimary : colors.onSurfaceVariant;

    return MetroTile(
      height: 64,
      color: bg,
      hoverColor: active ? colors.primary : colors.surfaceHover,
      padding: const EdgeInsets.symmetric(horizontal: kGutterSm),
      onTap: () => widget.player.playQueue(st.queue, idx),
      child: Row(
        children: [
          MetroCoverArt(url: tr.thumbnailUrl, colors: colors, size: 44),
          const SizedBox(width: kGutterSm),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: fg),
                ),
                Text(
                  tr.artists,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: subFg),
                ),
              ],
            ),
          ),
          Text(
            formatDuration(Duration(milliseconds: tr.durationMs)),
            style: TextStyle(fontFamily: 'SourceCodePro', fontSize: 11, color: subFg),
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(Icons.close, size: 16, color: subFg),
            onPressed: () => widget.player.removeFromQueue(idx),
          ),
        ],
      ),
    );
  }
}
