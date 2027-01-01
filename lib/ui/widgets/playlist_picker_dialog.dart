import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart';
import '../theme/metro_theme.dart';

/// Flat sharp-cornered Metro dialog to choose an existing playlist or create a new one.
Future<int?> showMetroPlaylistPicker({
  required BuildContext context,
  required MetroColors colors,
  required List<Playlist> playlists,
  required Future<int> Function(String name) onCreatePlaylist,
  String? title,
}) {
  final effectiveTitle = title ?? tr('Add to playlist', 'Добавить в плейлист');
  return showDialog<int>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => _PlaylistPickerDialog(
      colors: colors,
      playlists: playlists,
      onCreatePlaylist: onCreatePlaylist,
      title: effectiveTitle,
    ),
  );
}

class _PlaylistPickerDialog extends StatefulWidget {
  const _PlaylistPickerDialog({
    required this.colors,
    required this.playlists,
    required this.onCreatePlaylist,
    required this.title,
  });

  final MetroColors colors;
  final List<Playlist> playlists;
  final Future<int> Function(String name) onCreatePlaylist;
  final String title;

  @override
  State<_PlaylistPickerDialog> createState() => _PlaylistPickerDialogState();
}

class _PlaylistPickerDialogState extends State<_PlaylistPickerDialog> {
  final _nameCtrl = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final id = await widget.onCreatePlaylist(name);
      if (mounted) Navigator.of(context).pop(id);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: colors.outline, width: 2),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w300,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  MetroTile(
                    width: 36,
                    height: 36,
                    color: colors.surfaceVariant,
                    hoverColor: colors.surfaceHover,
                    semanticLabel: tr('Close', 'Закрыть'),
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(Icons.close, size: 18, color: colors.onSurface),
                  ),
                ],
              ),
              const SizedBox(height: kGutterMd),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      autofocus: widget.playlists.isEmpty,
                      style: TextStyle(fontSize: 14, color: colors.onSurface),
                      decoration: InputDecoration(
                        hintText: tr('New playlist…', 'Новый плейлист…'),
                        hintStyle: TextStyle(color: colors.onSurfaceVariant),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: (_) => _create(),
                    ),
                  ),
                  const SizedBox(width: kGutterXs),
                  MetroTile(
                    width: 48,
                    height: 46,
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    semanticLabel: tr('Create playlist', 'Создать плейлист'),
                    onTap: _create,
                    child: Icon(Icons.add, color: colors.onPrimary),
                  ),
                ],
              ),
              const SizedBox(height: kGutterMd),
              if (widget.playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: kGutterMd),
                  child: Text(
                    tr(
                          'No playlists yet. Create your first one above.',
                          tr(
                      'No playlists yet. Create your first one above.',
                      'Плейлистов пока нет. Создайте первый выше.',
                    ),
                        ),
                    style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: widget.playlists.length,
                    separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
                    itemBuilder: (_, idx) {
                      final pl = widget.playlists[idx];
                      return MetroTile(
                        height: 48,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onTap: () => Navigator.of(context).pop(pl.id),
                        child: Row(
                          children: [
                            Icon(Icons.queue_music, size: 18, color: colors.primary),
                            const SizedBox(width: kGutterSm),
                            Expanded(
                              child: Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                            Icon(Icons.add, size: 18, color: colors.onSurfaceVariant),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
