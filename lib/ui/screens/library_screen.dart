import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart' as l10n;
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/genres.dart';
import '../theme/metro_theme.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/metro_pager.dart';
import '../widgets/metro_toast.dart';
import '../widgets/playlist_picker_dialog.dart';

/// Window 2: Rich Metro Library hub with cover-mosaic menu blocks,
/// live Genres & Moods discovery, Recently Played strip, and focused sub-windows.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.db,
    required this.innertube,
    required this.allSongs,
    required this.favorites,
    required this.playlists,
    required this.subscribedArtists,
    required this.onToggleLike,
    required this.onToggleTrackLike,
    required this.onDeleteSong,
    required this.onRestoreSong,
    required this.onAddToPlaylist,
    required this.onAddTrackToPlaylist,
    required this.onCreatePlaylist,
    required this.onStartWave,
    required this.onOpenArtist,
    required this.onOpenPlayer,
    required this.toast,
  });

  final MetroColors colors;
  final PlayerController player;
  final AppDatabase db;
  final InnertubeClient innertube;
  final List<Song> allSongs;
  final List<Song> favorites;
  final List<Playlist> playlists;
  final List<SubscribedArtist> subscribedArtists;
  final Future<void> Function(String songId) onToggleLike;
  final Future<void> Function(TrackItem track) onToggleTrackLike;
  final Future<void> Function(String songId) onDeleteSong;
  final Future<void> Function(Song song) onRestoreSong;
  final Future<void> Function(Song song) onAddToPlaylist;
  final Future<void> Function(TrackItem track) onAddTrackToPlaylist;
  final Future<int> Function(String name) onCreatePlaylist;
  final Future<void> Function(TrackItem track) onStartWave;
  final void Function(String artistName, {String artistId, String thumbnailUrl}) onOpenArtist;
  final VoidCallback onOpenPlayer;
  final MetroToastController toast;

  /// Extracts a YouTube Music playlist browseId (`VL...`) from a URL or raw ID.
  static String? extractYoutubePlaylistId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    String candidate = '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters.containsKey('list')) {
      candidate = (uri.queryParameters['list'] ?? '').trim();
    } else if (RegExp(r'^[A-Za-z0-9_-]{8,}$').hasMatch(trimmed)) {
      candidate = trimmed;
    }
    if (candidate.isEmpty) return null;
    if (candidate.startsWith('VL')) return candidate;
    if (candidate.startsWith('PL') ||
        candidate.startsWith('OLAK') ||
        candidate.startsWith('RDCLAK') ||
        candidate.startsWith('UU')) {
      return 'VL$candidate';
    }
    return null;
  }

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _AlbumEntry {
  final String title;
  final String subtitle;
  final String coverUrl;
  final List<Song> songs;
  final Playlist? playlist;
  final IconData icon;

  const _AlbumEntry({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    required this.songs,
    this.playlist,
    this.icon = Icons.album_outlined,
  });
}

enum _LibraryView { menu, favorites, genres, albums, playlists, artists, all, local }

enum _LibrarySort { recent, mostPlayed, title, artist, duration }

class _GenrePageState {
  final List<List<TrackItem>> pages;
  final String? continuation;
  final int currentPage;

  const _GenrePageState({
    required this.pages,
    this.continuation,
    this.currentPage = 0,
  });

  List<TrackItem> get allTracks => [for (final p in pages) ...p];
  List<TrackItem> get visibleTracks =>
      pages.isEmpty ? const [] : pages[currentPage.clamp(0, pages.length - 1)];
  bool get hasMore => continuation != null && continuation!.isNotEmpty;

  _GenrePageState copyWith({
    List<List<TrackItem>>? pages,
    String? continuation,
    bool clearContinuation = false,
    int? currentPage,
  }) =>
      _GenrePageState(
        pages: pages ?? this.pages,
        continuation: clearContinuation ? null : (continuation ?? this.continuation),
        currentPage: currentPage ?? this.currentPage,
      );
}

const _kListPageSize = 20;
const _kGridPageSize = 16;

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryView _view = _LibraryView.menu;
  _LibrarySort _sort = _LibrarySort.recent;
  bool _showFilter = false;
  final _filterCtrl = TextEditingController();
  final _customGenreCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  int _page = 0;
  bool _selectMode = false;
  final Set<String> _selectedIds = {};
  bool _mixLoading = false;
  _AlbumEntry? _openedCollection;
  Playlist? _openedPlaylist;
  GenrePreset? _openedGenre;

  final Map<String, _GenrePageState> _genreCache = {};
  bool _genreLoading = false;
  bool _genreLoadingMore = false;
  String? _genreError;

  @override
  void dispose() {
    _filterCtrl.dispose();
    _customGenreCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _resetScroll() {
    if (_scrollCtrl.hasClients && _scrollCtrl.positions.length == 1) {
      _scrollCtrl.jumpTo(0);
    }
  }

  void _clearSelection() {
    _selectMode = false;
    _selectedIds.clear();
  }

  void _goBack() {
    setState(() {
      _page = 0;
      _clearSelection();
      if (_openedGenre != null) {
        _openedGenre = null;
        _genreError = null;
      } else if (_openedPlaylist != null) {
        _openedPlaylist = null;
      } else if (_openedCollection != null) {
        _openedCollection = null;
      } else {
        _view = _LibraryView.menu;
        _showFilter = false;
        _filterCtrl.clear();
      }
    });
    _resetScroll();
  }

  String _viewTitle() => switch (_view) {
        _LibraryView.menu => l10n.tr('Library', 'Библиотека'),
        _LibraryView.favorites => l10n.tr('Favorites', 'Любимое'),
        _LibraryView.genres => l10n.tr('Genres', 'Жанры'),
        _LibraryView.albums => l10n.tr('Albums', 'Альбомы'),
        _LibraryView.playlists => l10n.tr('Playlists', 'Плейлисты'),
        _LibraryView.artists => l10n.tr('Subscriptions', 'Подписки'),
        _LibraryView.all => l10n.tr('All tracks', 'Все треки'),
        _LibraryView.local => l10n.tr('Local', 'Локальные'),
      };

  void _cycleSort() {
    setState(() {
      _page = 0;
      _sort = switch (_sort) {
        _LibrarySort.recent => _LibrarySort.mostPlayed,
        _LibrarySort.mostPlayed => _LibrarySort.title,
        _LibrarySort.title => _LibrarySort.artist,
        _LibrarySort.artist => _LibrarySort.duration,
        _LibrarySort.duration => _LibrarySort.recent,
      };
    });
    _resetScroll();
  }

  List<Song> _sortAndFilter(List<Song> source) {
    final q = _filterCtrl.text.trim().toLowerCase();
    final list = q.isEmpty
        ? List<Song>.from(source)
        : source
            .where((s) =>
                s.title.toLowerCase().contains(q) || s.artistsText.toLowerCase().contains(q))
            .toList();
    switch (_sort) {
      case _LibrarySort.recent:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case _LibrarySort.mostPlayed:
        list.sort((a, b) => b.totalPlayTimeMs.compareTo(a.totalPlayTimeMs));
      case _LibrarySort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _LibrarySort.artist:
        list.sort((a, b) => a.artistsText.toLowerCase().compareTo(b.artistsText.toLowerCase()));
      case _LibrarySort.duration:
        list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
    }
    return list;
  }

  Future<void> _startSubscriptionsMix() async {
    if (_mixLoading) return;
    if (widget.subscribedArtists.isEmpty) {
      widget.toast.show(
        l10n.tr('Subscribe to artists first', 'Сначала подпишитесь на артистов'),
      );
      return;
    }
    setState(() => _mixLoading = true);
    try {
      final picks = widget.subscribedArtists.take(3).toList();
      final seen = <String>{};
      final collected = <TrackItem>[];
      for (final a in picks) {
        final page = await widget.innertube.searchSongsPage(a.name);
        for (final t in page.items) {
          if (seen.add(t.id)) collected.add(t);
        }
      }
      if (!mounted) return;
      if (collected.isEmpty) {
        widget.toast.show(
          l10n.tr('Could not build subscriptions mix', 'Не удалось собрать микс подписок'),
          isError: true,
        );
      } else {
        collected.shuffle();
        widget.player.playQueue(collected, 0);
        widget.onOpenPlayer();
        widget.toast.show(
          l10n.tr(
            'Subscriptions mix: ${collected.length} tracks',
            'Микс подписок: ${collected.length} тр.',
          ),
        );
      }
    } catch (e) {
      if (mounted) widget.toast.show(l10n.tr('Mix error: $e', 'Ошибка микса: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _mixLoading = false);
    }
  }

  Future<void> _importYoutubePlaylistDialog() async {
    final colors = widget.colors;
    final urlCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (ctx) => Dialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: colors.outline, width: 1),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(kGutterMd),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.tr('Import YouTube playlist', 'Импорт плейлиста YouTube'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w400, color: colors.onSurface),
                ),
                const SizedBox(height: kGutterSm),
                TextField(
                  controller: urlCtrl,
                  autofocus: true,
                  style: TextStyle(color: colors.onSurface, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: l10n.tr('Playlist URL or ID (PL… / VL…)', 'Ссылка или ID плейлиста (PL… / VL…)'),
                    hintStyle: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: kGutterXs),
                TextField(
                  controller: nameCtrl,
                  style: TextStyle(color: colors.onSurface, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: l10n.tr('Name (optional)', 'Название (необязательно)'),
                    hintStyle: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: kGutterMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: l10n.tr('Cancel', 'Отмена'),
                      icon: Icon(Icons.close, color: colors.onSurfaceVariant),
                      onPressed: () => Navigator.of(ctx).pop(false),
                    ),
                    const SizedBox(width: 4),
                    MetroTile(
                      height: 38,
                      color: colors.primary,
                      hoverColor: colors.surfaceHover,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      onTap: () => Navigator.of(ctx).pop(true),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.download_outlined, size: 16, color: colors.onPrimary),
                          const SizedBox(width: 6),
                          Text(l10n.tr('Import', 'Импорт'), style: TextStyle(fontSize: 12, color: colors.onPrimary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final rawUrl = urlCtrl.text.trim();
    final rawName = nameCtrl.text.trim();
    urlCtrl.dispose();
    nameCtrl.dispose();
    if (confirmed != true || rawUrl.isEmpty) return;

    final browseId = LibraryScreen.extractYoutubePlaylistId(rawUrl);
    if (browseId == null) {
      widget.toast.show(
        l10n.tr('Invalid playlist URL or ID', 'Неверный URL или ID плейлиста'),
        isError: true,
      );
      return;
    }

    try {
      final seen = <String>{};
      final all = <TrackItem>[];
      String? token;
      for (var hop = 0; hop < 3; hop++) {
        final page = await widget.innertube.browseCollectionPage(
          browseId,
          continuation: token,
        );
        for (final t in page.items) {
          if (seen.add(t.id)) all.add(t);
        }
        token = page.continuation;
        if (token == null || token.isEmpty) break;
      }
      if (all.isEmpty) {
        widget.toast.show(
          l10n.tr('Playlist is empty or unavailable', 'Плейлист пуст или недоступен'),
          isError: true,
        );
        return;
      }
      final title = rawName.isNotEmpty ? rawName : 'YouTube · ${all.first.title}';
      final plId = await widget.onCreatePlaylist(title);
      await widget.db.addTracksToPlaylist(plId, all);
      widget.toast.show(
        l10n.tr(
          'Imported: ${all.length} tracks into "$title"',
          'Импортировано: ${all.length} тр. в «$title»',
        ),
      );
    } catch (e) {
      widget.toast.show(l10n.tr('Import error: $e', 'Ошибка импорта: $e'), isError: true);
    }
  }

  Future<void> _openGenre(GenrePreset genre, {bool forceRefresh = false}) async {
    setState(() {
      _openedGenre = genre;
      _genreError = null;
      _genreLoadingMore = false;
    });
    if (!forceRefresh && _genreCache.containsKey(genre.id)) {
      _resetScroll();
      return;
    }
    setState(() => _genreLoading = true);
    try {
      final page = await widget.innertube.searchSongsPage(genre.query);
      if (!mounted) return;
      setState(() {
        _genreCache[genre.id] = _GenrePageState(
          pages: page.items.isEmpty ? const [] : [page.items],
          continuation: page.continuation,
          currentPage: 0,
        );
        if (_openedGenre?.id == genre.id) _genreLoading = false;
      });
      _resetScroll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_openedGenre?.id == genre.id) {
          _genreError = e.toString();
          _genreLoading = false;
        }
      });
    }
  }

  Future<void> _loadNextGenrePage(GenrePreset genre) async {
    final current = _genreCache[genre.id];
    if (current == null || _genreLoadingMore || !current.hasMore) return;
    setState(() => _genreLoadingMore = true);
    try {
      final seenIds = current.allTracks.map((t) => t.id).toSet();
      String? token = current.continuation;
      var fresh = <TrackItem>[];
      for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
        final page = await widget.innertube.searchSongsPage(genre.query, continuation: token);
        fresh = page.items.where((t) => seenIds.add(t.id)).toList();
        token = page.continuation;
        if (fresh.isNotEmpty) break;
      }
      if (!mounted) return;
      setState(() {
        if (fresh.isNotEmpty) {
          final nextPages = [...current.pages, fresh];
          _genreCache[genre.id] = _GenrePageState(
            pages: nextPages,
            continuation: token,
            currentPage: nextPages.length - 1,
          );
        } else {
          _genreCache[genre.id] = current.copyWith(clearContinuation: true);
        }
        _genreLoadingMore = false;
      });
      _resetScroll();
    } catch (e) {
      if (!mounted) return;
      setState(() => _genreLoadingMore = false);
      widget.toast.show(
        l10n.tr('Page load error: $e', 'Ошибка загрузки страницы: $e'),
        isError: true,
      );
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

  List<_AlbumEntry> _buildArtistAlbums() {
    final byArtist = <String, List<Song>>{};
    for (final s in widget.allSongs) {
      final key = s.artistsText.trim().isEmpty
          ? l10n.tr('No artist', 'Без исполнителя')
          : s.artistsText.split(',').first.trim();
      byArtist.putIfAbsent(key, () => []).add(s);
    }
    final sortedKeys = byArtist.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sortedKeys
        .map((k) => _AlbumEntry(
              title: k,
              subtitle: '${byArtist[k]!.length}',
              coverUrl: byArtist[k]!.first.thumbnailUrl,
              songs: byArtist[k]!,
              icon: Icons.album_outlined,
            ))
        .toList();
  }

  List<_AlbumEntry> _buildPlaylistEntries() {
    return widget.playlists
        .map((pl) => _AlbumEntry(
              title: pl.name,
              subtitle: l10n.tr('Playlist', 'Плейлист'),
              coverUrl: pl.thumbnailUrl,
              songs: const [],
              playlist: pl,
              icon: Icons.queue_music,
            ))
        .toList();
  }

  Future<void> _createPlaylistDialog() async {
    final colors = widget.colors;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (ctx) => Dialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: colors.outline, width: 1),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(kGutterMd),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.tr('New playlist', 'Новый плейлист'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w400, color: colors.onSurface),
                ),
                const SizedBox(height: kGutterSm),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  style: TextStyle(color: colors.onSurface),
                  onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
                ),
                const SizedBox(height: kGutterMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: l10n.tr('Cancel', 'Отмена'),
                      icon: Icon(Icons.close, color: colors.onSurfaceVariant),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                    const SizedBox(width: 4),
                    MetroTile(
                      width: 44,
                      height: 40,
                      color: colors.primary,
                      hoverColor: colors.surfaceHover,
                      tooltip: l10n.tr('Create', 'Создать'),
                      onTap: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                      child: Icon(Icons.check, color: colors.onPrimary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty) {
      await widget.onCreatePlaylist(name);
      widget.toast.show(l10n.tr('Created: "$name"', 'Создано: «$name»'));
    }
  }

  void _openSongMenu(Song song) {
    final colors = widget.colors;
    final liked = widget.favorites.any((f) => f.id == song.id);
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
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: colors.onSurface),
              ),
              Text(
                song.artistsText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: kGutterSm),
              if (song.artistsText.trim().isNotEmpty) ...[
                _sheetAction(ctx, colors, Icons.person_outline, l10n.tr('Artist profile', 'Профиль артиста'), () {
                  widget.onOpenArtist(
                    song.artistsText.split(',').first.trim(),
                    thumbnailUrl: song.thumbnailUrl,
                  );
                }),
                const SizedBox(height: kGutterXs),
              ],
              _sheetAction(ctx, colors, Icons.equalizer, l10n.tr('Track equalizer', 'Эквалайзер трека'), () {
                showEqualizerSheet(
                  context: context,
                  colors: colors,
                  player: widget.player,
                  targetTrack: _toTrack(song),
                );
              }),
              const SizedBox(height: kGutterXs),
              _sheetAction(ctx, colors, Icons.queue_play_next, l10n.tr('Next in queue', 'Далее в очередь'), () {
                widget.player.insertNext(_toTrack(song));
                widget.toast.show(
                  l10n.tr('Queued next: ${song.title}', 'Добавлено далее: ${song.title}'),
                );
              }),
              const SizedBox(height: kGutterXs),
              _sheetAction(ctx, colors, Icons.playlist_add, l10n.tr('Add to playlist', 'В плейлист'), () {
                widget.onAddToPlaylist(song);
              }),
              const SizedBox(height: kGutterXs),
              _sheetAction(
                ctx,
                colors,
                liked ? Icons.favorite : Icons.favorite_border,
                liked
                    ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                    : l10n.tr('Add to favorites', 'В любимое'),
                () => widget.onToggleLike(song.id),
              ),
              if (!song.isLocal) ...[
                const SizedBox(height: kGutterXs),
                _sheetAction(ctx, colors, Icons.waves, l10n.tr('Start Wave', 'Запустить волну'), () {
                  widget.onStartWave(_toTrack(song));
                }),
              ],
              const SizedBox(height: kGutterXs),
              _sheetAction(
                ctx,
                colors,
                Icons.delete_outline,
                l10n.tr('Delete', 'Удалить'),
                () async {
                  await widget.onDeleteSong(song.id);
                  widget.toast.show(
                    l10n.tr('Deleted: ${song.title}', 'Удалено: ${song.title}'),
                    actionLabel: l10n.tr('Undo', 'Отменить'),
                    onAction: () => widget.onRestoreSong(song),
                  );
                },
                color: colors.danger,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetAction(
    BuildContext ctx,
    MetroColors colors,
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
  }) {
    final fg = color ?? colors.onSurface;
    return MetroTile(
      height: 44,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      onTap: () {
        Navigator.of(ctx).pop();
        onTap();
      },
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: kGutterSm),
          Text(label, style: TextStyle(fontSize: 14, color: fg)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
        final isRoot = _view == _LibraryView.menu &&
            _openedGenre == null &&
            _openedPlaylist == null &&
            _openedCollection == null;

        final headerTitle = _openedGenre?.name ??
            _openedPlaylist?.name ??
            _openedCollection?.title ??
            _viewTitle();

        return Padding(
          padding: EdgeInsets.fromLTRB(
            isDesktop ? kGutterLg : kGutterMd,
            isDesktop ? kGutterMd : kGutterSm,
            isDesktop ? kGutterLg : kGutterMd,
            0,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (!isRoot) ...[
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          hoverBorder: Border.all(
                            color: colors.primary.withValues(alpha: 0.7),
                            width: 1,
                          ),
                          tooltip: l10n.tr('Back', 'Назад'),
                          onTap: _goBack,
                          child: Icon(Icons.arrow_back, size: 18, color: colors.onSurface),
                        ),
                        const SizedBox(width: kGutterSm),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              headerTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isDesktop ? 28 : 22,
                                fontWeight: FontWeight.w300,
                                color: colors.onSurface,
                              ),
                            ),
                            if (isRoot)
                              Text(
                                '${widget.allSongs.length} ${l10n.tr("tracks", "треков")} · ${widget.favorites.length} ${l10n.tr("favorites", "любимых")} · ${widget.subscribedArtists.length} ${l10n.tr("subscriptions", "подписок")}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                      if (isRoot) ...[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          tooltip: l10n.tr('Top tracks', 'Топ треков'),
                          icon: Icon(Icons.trending_up, size: 19, color: colors.onSurfaceVariant),
                          onPressed: () => setState(() {
                            _page = 0;
                            _sort = _LibrarySort.mostPlayed;
                            _view = _LibraryView.all;
                          }),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          tooltip: l10n.tr('Random mix', 'Случайный микс'),
                          icon: Icon(
                            Icons.casino_outlined,
                            size: 19,
                            color: widget.allSongs.isEmpty
                                ? colors.outline
                                : colors.onSurfaceVariant,
                          ),
                          onPressed: widget.allSongs.isEmpty
                              ? null
                              : () {
                                  final shuffled = widget.allSongs.map(_toTrack).toList()
                                    ..shuffle();
                                  widget.player.playQueue(shuffled, 0);
                                  widget.onOpenPlayer();
                                },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          tooltip: _mixLoading
                              ? l10n.tr('Building mix…', 'Сбор микса…')
                              : l10n.tr('Subscriptions mix', 'Микс подписок'),
                          icon: _mixLoading
                              ? SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.primary,
                                  ),
                                )
                              : Icon(
                                  Icons.people_outline,
                                  size: 19,
                                  color: colors.onSurfaceVariant,
                                ),
                          onPressed: _mixLoading ? null : _startSubscriptionsMix,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          tooltip: l10n.tr('Import YouTube playlist', 'Импорт YouTube плейлиста'),
                          icon: Icon(Icons.link, size: 19, color: colors.onSurfaceVariant),
                          onPressed: _importYoutubePlaylistDialog,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (!isRoot &&
                          _openedGenre == null &&
                          _openedPlaylist == null &&
                          _openedCollection == null &&
                          _view != _LibraryView.genres) ...[
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: _showFilter ? colors.primary : colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          hoverBorder: Border.all(
                            color: colors.primary.withValues(alpha: 0.7),
                            width: 1,
                          ),
                          tooltip: l10n.tr('Search', 'Поиск'),
                          onTap: () => setState(() {
                            _showFilter = !_showFilter;
                            if (!_showFilter) {
                              _filterCtrl.clear();
                              _page = 0;
                            }
                          }),
                          child: Icon(
                            Icons.search,
                            size: 18,
                            color: _showFilter ? colors.onPrimary : colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: kGutterXs),
                      ],
                      if (_openedGenre != null) ...[
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          hoverBorder: Border.all(
                            color: colors.primary.withValues(alpha: 0.7),
                            width: 1,
                          ),
                          tooltip: l10n.tr('Refresh', 'Обновить'),
                          onTap: () => _openGenre(_openedGenre!, forceRefresh: true),
                          child: Icon(Icons.refresh, size: 18, color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          hoverBorder: Border.all(
                            color: colors.primary.withValues(alpha: 0.7),
                            width: 1,
                          ),
                          tooltip: l10n.tr('Shuffle', 'Перемешать'),
                          onTap: () {
                            final tracks = _genreCache[_openedGenre!.id]?.allTracks;
                            if (tracks != null && tracks.isNotEmpty) {
                              final shuffled = List<TrackItem>.from(tracks)..shuffle();
                              widget.player.playQueue(shuffled, 0);
                              widget.onOpenPlayer();
                            }
                          },
                          child: Icon(Icons.shuffle, size: 18, color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: kGutterXs),
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: colors.primary,
                          hoverColor: colors.surfaceHover,
                          tooltip: l10n.tr('Play all', 'Играть всё'),
                          onTap: () {
                            final tracks = _genreCache[_openedGenre!.id]?.allTracks;
                            if (tracks != null && tracks.isNotEmpty) {
                              widget.player.playQueue(tracks, 0);
                              widget.onOpenPlayer();
                            }
                          },
                          child: Transform.translate(
                            offset: const Offset(1, 0),
                            child: Icon(Icons.play_arrow, size: 20, color: colors.onPrimary),
                          ),
                        ),
                      ] else
                        MetroTile(
                          width: 36,
                          height: 36,
                          color: colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          hoverBorder: Border.all(
                            color: colors.primary.withValues(alpha: 0.7),
                            width: 1,
                          ),
                          tooltip: l10n.tr('New playlist', 'Новый плейлист'),
                          onTap: _createPlaylistDialog,
                          child: Icon(Icons.add, size: 20, color: colors.primary),
                        ),
                    ],
                  ),
                  AnimatedSize(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: (_showFilter && !isRoot)
                        ? Padding(
                            padding: const EdgeInsets.only(top: kGutterXs),
                            child: SizedBox(
                              height: 42,
                              child: TextField(
                                controller: _filterCtrl,
                                autofocus: true,
                                onChanged: (_) => setState(() => _page = 0),
                                style: TextStyle(fontSize: 14, color: colors.onSurface),
                                decoration: InputDecoration(
                                  hintText: l10n.tr('Filter…', 'Фильтр…'),
                                  hintStyle: TextStyle(color: colors.onSurfaceVariant),
                                  prefixIcon: Icon(
                                    Icons.search,
                                    size: 18,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  contentPadding:
                                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  suffixIcon: _filterCtrl.text.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: Icon(
                                            Icons.close,
                                            size: 16,
                                            color: colors.onSurfaceVariant,
                                          ),
                                          onPressed: () => setState(() {
                                            _filterCtrl.clear();
                                            _page = 0;
                                          }),
                                        ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox(width: double.infinity, height: 0),
                  ),
                  const SizedBox(height: kGutterSm),
                  Expanded(
                    child: MetroSubViewTransition(
                      viewKey: _openedGenre?.id ??
                          _openedPlaylist?.id ??
                          _openedCollection?.title ??
                          _view.name,
                      child: _openedGenre != null
                          ? _buildGenreDetail(colors, _openedGenre!)
                          : (_openedPlaylist != null
                              ? _buildPlaylistDetail(colors, _openedPlaylist!)
                              : (_openedCollection != null
                                  ? _buildCollectionDetail(colors, _openedCollection!)
                                  : switch (_view) {
                                      _LibraryView.menu => _buildMenuHub(colors, isDesktop),
                                      _LibraryView.genres => _buildGenresGrid(colors, isDesktop),
                                      _LibraryView.favorites =>
                                        _buildSongList(colors, widget.favorites),
                                      _LibraryView.all => _buildSongList(colors, widget.allSongs),
                                      _LibraryView.local => _buildSongList(
                                          colors,
                                          widget.allSongs.where((s) => s.isLocal).toList(),
                                        ),
                                      _LibraryView.albums =>
                                        _buildAlbumsGrid(colors, isDesktop, _buildArtistAlbums()),
                                      _LibraryView.playlists => _buildAlbumsGrid(
                                          colors,
                                          isDesktop,
                                          _buildPlaylistEntries(),
                                        ),
                                      _LibraryView.artists =>
                                        _buildSubscribedArtistsGrid(colors, isDesktop),
                                    })),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Rich Library Hub: 6 cover-mosaic menu blocks + Quick Genres strip + Recently Played strip.
  Widget _buildMenuHub(MetroColors colors, bool isDesktop) {
    final albumCount = _buildArtistAlbums().length;
    final localCount = widget.allSongs.where((s) => s.isLocal).length;
    final favCovers = widget.favorites
        .map((s) => s.thumbnailUrl)
        .where((u) => u.isNotEmpty)
        .take(4)
        .toList();
    final allCovers = widget.allSongs
        .map((s) => s.thumbnailUrl)
        .where((u) => u.isNotEmpty)
        .take(4)
        .toList();
    final recent = widget.allSongs.take(10).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        GridView.count(
          crossAxisCount: isDesktop ? 3 : 2,
          crossAxisSpacing: kGutterSm,
          mainAxisSpacing: kGutterSm,
          childAspectRatio: isDesktop ? 1.55 : 1.25,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            MetroStaggerEntrance(
              index: 0,
              child: _menuBlock(
                colors: colors,
                bg: colors.primary,
                fg: colors.onPrimary,
                icon: Icons.favorite,
                title: l10n.tr('Favorites', 'Любимое'),
                count: '${widget.favorites.length}',
                covers: favCovers,
                overlayAlpha: 0.72,
                onQuickPlay: widget.favorites.isEmpty
                    ? null
                    : () {
                        widget.player.playQueue(widget.favorites.map(_toTrack).toList(), 0);
                        widget.onOpenPlayer();
                      },
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.favorites;
                }),
              ),
            ),
            MetroStaggerEntrance(
              index: 1,
              child: _menuBlock(
                colors: colors,
                bg: colors.surfaceVariant,
                fg: colors.onSurface,
                icon: Icons.graphic_eq,
                iconColor: colors.primary,
                title: l10n.tr('Genres', 'Жанры'),
                count: '${kMusicGenres.length}',
                leftAccent: colors.primary,
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.genres;
                }),
              ),
            ),
            MetroStaggerEntrance(
              index: 2,
              child: _menuBlock(
                colors: colors,
                bg: colors.surfaceVariant,
                fg: colors.onSurface,
                icon: Icons.album_outlined,
                iconColor: colors.primary,
                title: l10n.tr('Albums', 'Альбомы'),
                count: '$albumCount',
                covers: allCovers.reversed.toList(),
                overlayAlpha: 0.80,
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.albums;
                }),
              ),
            ),
            MetroStaggerEntrance(
              index: 3,
              child: _menuBlock(
                colors: colors,
                bg: colors.surfaceVariant,
                fg: colors.onSurface,
                icon: Icons.queue_music,
                iconColor: colors.primary,
                title: l10n.tr('Playlists', 'Плейлисты'),
                count: '${widget.playlists.length}',
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.playlists;
                }),
              ),
            ),
            MetroStaggerEntrance(
              index: 4,
              child: _menuBlock(
                colors: colors,
                bg: colors.surfaceVariant,
                fg: colors.onSurface,
                icon: Icons.library_music_outlined,
                iconColor: colors.primary,
                title: l10n.tr('All tracks', 'Все треки'),
                count: '${widget.allSongs.length}',
                covers: allCovers,
                overlayAlpha: 0.82,
                onQuickPlay: widget.allSongs.isEmpty
                    ? null
                    : () {
                        final shuffled = widget.allSongs.map(_toTrack).toList()..shuffle();
                        widget.player.playQueue(shuffled, 0);
                        widget.onOpenPlayer();
                      },
                quickIcon: Icons.shuffle,
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.all;
                }),
              ),
            ),
            MetroStaggerEntrance(
              index: 5,
              child: _menuBlock(
                colors: colors,
                bg: colors.surfaceVariant,
                fg: colors.onSurface,
                icon: Icons.folder_outlined,
                iconColor: colors.primary,
                title: l10n.tr('Local', 'Локальные'),
                count: '$localCount',
                onTap: () => setState(() {
                  _page = 0;
                  _view = _LibraryView.local;
                }),
              ),
            ),
          ],
        ),
        if (widget.subscribedArtists.isNotEmpty) ...[
          const SizedBox(height: kGutterMd),
          _sectionHeader(
            colors,
            l10n.tr('SUBSCRIPTIONS', 'ПОДПИСКИ'),
            count: '${widget.subscribedArtists.length}',
            seeAllTooltip: l10n.tr('All subscriptions', 'Все подписки'),
            onSeeAll: () => setState(() {
              _page = 0;
              _view = _LibraryView.artists;
            }),
          ),
          const SizedBox(height: kGutterXs),
          SizedBox(
            height: 122,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.subscribedArtists.length,
              separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
              itemBuilder: (_, i) {
                final a = widget.subscribedArtists[i];
                return SizedBox(
                  width: 122,
                  child: MetroTile(
                    color: colors.surfaceVariant,
                    hoverColor: colors.surfaceHover,
                    onTap: () => widget.onOpenArtist(
                      a.name,
                      artistId: a.id.startsWith('UC') ? a.id : '',
                      thumbnailUrl: a.thumbnailUrl,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MetroCoverArt(url: a.thumbnailUrl, colors: colors),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: double.infinity,
                            color: colors.surface.withValues(alpha: 0.86),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        if (recent.isNotEmpty) ...[
          const SizedBox(height: kGutterMd),
          _sectionHeader(
            colors,
            l10n.tr('RECENT', 'НЕДАВНИЕ'),
            count: '${recent.length}',
            seeAllTooltip: l10n.tr('All tracks', 'Все треки'),
            onSeeAll: () => setState(() {
              _page = 0;
              _view = _LibraryView.all;
            }),
          ),
          const SizedBox(height: kGutterXs),
          SizedBox(
            height: 122,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
              itemBuilder: (_, i) {
                final s = recent[i];
                final isCurrent = s.id == widget.player.state.currentTrack?.id;
                return SizedBox(
                  width: 122,
                  child: GestureDetector(
                    onSecondaryTap: () => _openSongMenu(s),
                    onLongPress: () => _openSongMenu(s),
                    child: MetroTile(
                      color: colors.surfaceVariant,
                      hoverColor: colors.surfaceHover,
                      border: isCurrent ? Border.all(color: colors.primary, width: 2) : null,
                      onTap: () {
                        widget.player.playQueue(recent.map(_toTrack).toList(), i);
                        widget.onOpenPlayer();
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MetroCoverArt(
                            url: s.thumbnailUrl,
                            colors: colors,
                            isActive: isCurrent,
                          ),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: double.infinity,
                              color: colors.surface.withValues(alpha: 0.86),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              child: Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: isCurrent ? colors.primary : colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _sectionHeader(
    MetroColors colors,
    String title, {
    String? count,
    VoidCallback? onSeeAll,
    String? seeAllTooltip,
  }) {
    return Row(
      children: [
        Container(width: 3, height: 14, color: colors.primary),
        const SizedBox(width: 8),
        Text(title, style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant)),
        if (count != null) ...[
          const SizedBox(width: 6),
          Text(count, style: monoStyle(fontSize: 11, color: colors.primary)),
        ],
        const Spacer(),
        if (onSeeAll != null)
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: seeAllTooltip ?? l10n.tr('Show all', 'Показать все'),
            icon: Icon(Icons.arrow_forward, size: 16, color: colors.primary),
            onPressed: onSeeAll,
          ),
      ],
    );
  }

  Widget _menuBlock({
    required MetroColors colors,
    required Color bg,
    required Color fg,
    required IconData icon,
    Color? iconColor,
    required String title,
    required String count,
    List<String> covers = const [],
    double overlayAlpha = 0.86,
    Color? leftAccent,
    VoidCallback? onQuickPlay,
    IconData quickIcon = Icons.play_arrow,
    required VoidCallback onTap,
  }) {
    final isPrimary = bg == colors.primary;
    final badgeBg = isPrimary
        ? colors.onPrimary.withValues(alpha: 0.16)
        : colors.surface.withValues(alpha: 0.72);
    return MetroTile(
      color: bg,
      hoverColor: colors.surfaceHover,
      border: leftAccent != null
          ? Border(left: BorderSide(color: leftAccent, width: 3))
          : null,
      hoverBorder: Border.all(
        color: (isPrimary ? colors.onPrimary : colors.primary).withValues(alpha: 0.7),
        width: 1,
      ),
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (covers.isNotEmpty)
            Opacity(
              opacity: 0.14,
              child: covers.length >= 4
                  ? Column(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: Image.network(
                                  covers[0],
                                  fit: BoxFit.cover,
                                  cacheWidth: 128,
                                  cacheHeight: 128,
                                  filterQuality: FilterQuality.low,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                ),
                              ),
                              Expanded(
                                child: Image.network(
                                  covers[1],
                                  fit: BoxFit.cover,
                                  cacheWidth: 128,
                                  cacheHeight: 128,
                                  filterQuality: FilterQuality.low,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: Image.network(
                                  covers[2],
                                  fit: BoxFit.cover,
                                  cacheWidth: 128,
                                  cacheHeight: 128,
                                  filterQuality: FilterQuality.low,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                ),
                              ),
                              Expanded(
                                child: Image.network(
                                  covers[3],
                                  fit: BoxFit.cover,
                                  cacheWidth: 128,
                                  cacheHeight: 128,
                                  filterQuality: FilterQuality.low,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: covers
                          .take(2)
                          .map(
                            (u) => Expanded(
                              child: Image.network(
                                u,
                                fit: BoxFit.cover,
                                cacheWidth: 128,
                                cacheHeight: 128,
                                filterQuality: FilterQuality.low,
                                height: double.infinity,
                                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
          if (covers.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    bg.withValues(alpha: (overlayAlpha * 0.85).clamp(0.0, 1.0)),
                    bg.withValues(alpha: 0.94),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(kGutterMd),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(icon, size: 22, color: iconColor ?? fg),
                    Text(count, style: monoStyle(fontSize: 16, color: iconColor ?? fg)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w400, color: fg),
                      ),
                    ),
                    if (onQuickPlay != null)
                      MetroTile(
                        width: 32,
                        height: 32,
                        color: badgeBg,
                        hoverColor: colors.surfaceHover,
                        tooltip: quickIcon == Icons.shuffle
                            ? l10n.tr('Shuffle', 'Перемешать')
                            : l10n.tr('Play', 'Играть'),
                        onTap: onQuickPlay,
                        child: Transform.translate(
                          offset: Offset(quickIcon == Icons.play_arrow ? 1 : 0, 0),
                          child: Icon(quickIcon, size: 18, color: iconColor ?? fg),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenresGrid(MetroColors colors, bool isDesktop) {
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: isDesktop ? 4 : 2,
        crossAxisSpacing: kGutterSm,
        mainAxisSpacing: kGutterSm,
        childAspectRatio: isDesktop ? 1.75 : 1.55,
      ),
      itemCount: kMusicGenres.length,
      itemBuilder: (_, idx) {
        final g = kMusicGenres[idx];
        return MetroTile(
          color: colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          border: Border(left: BorderSide(color: g.color, width: 5)),
          padding: const EdgeInsets.all(14),
          onTap: () => _openGenre(g),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(g.icon, size: 24, color: g.color),
                  Icon(Icons.play_arrow, size: 18, color: colors.onSurfaceVariant),
                ],
              ),
              Text(
                g.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGenreDetail(MetroColors colors, GenrePreset genre) {
    if (_genreLoading) {
      return MetroSkeletonList(colors: colors, count: 7);
    }
    if (_genreError != null) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(kGutterMd),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.danger, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.danger),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _genreError!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.onSurface),
                ),
              ),
              IconButton(
                tooltip: l10n.tr('Retry', 'Повторить'),
                icon: Icon(Icons.refresh, color: colors.primary),
                onPressed: () => _openGenre(genre, forceRefresh: true),
              ),
            ],
          ),
        ),
      );
    }

    final state = _genreCache[genre.id];
    if (state == null || state.pages.isEmpty) {
      return Center(child: Icon(genre.icon, size: 48, color: colors.outline));
    }

    final safePage = state.currentPage.clamp(0, state.pages.length - 1);
    final tracks = state.visibleTracks;
    final allTracks = state.allTracks;
    int offset = 0;
    for (var i = 0; i < safePage; i++) {
      offset += state.pages[i].length;
    }

    final curId = widget.player.state.currentTrack?.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.separated(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
            itemBuilder: (_, idx) {
              final tr = tracks[idx];
              final isCurrent = tr.id == curId;
              final liked = widget.favorites.any((f) => f.id == tr.id);
              return MetroTile(
                height: 58,
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                border: isCurrent ? Border.all(color: colors.primary, width: 1) : null,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onTap: () {
                  widget.player.playQueue(allTracks, offset + idx);
                  widget.onOpenPlayer();
                },
                child: Row(
                  children: [
                    MetroCoverArt(
                        url: tr.thumbnailUrl, colors: colors, size: 42, isActive: isCurrent),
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
                          GestureDetector(
                            onTap: tr.artists.trim().isEmpty
                                ? null
                                : () => widget.onOpenArtist(
                                      tr.artists.split(',').first.trim(),
                                      artistId: tr.artistId,
                                      thumbnailUrl: tr.thumbnailUrl,
                                    ),
                            child: Text(
                              tr.artists,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCurrent) ...[
                      MetroPlayingBars(
                        color: colors.primary,
                        isPlaying: widget.player.state.isPlaying,
                        size: 12,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: MetroLiveCacheBadge(
                        cacheServer: widget.player.cacheServer,
                        trackId: tr.id,
                        isLocal: tr.isLocal,
                        colors: colors,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.tr('Track EQ', 'EQ для трека'),
                      icon: Icon(
                        Icons.equalizer,
                        size: 18,
                        color: widget.player.hasCustomEq(tr.id)
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      onPressed: () => showEqualizerSheet(
                        context: context,
                        colors: colors,
                        player: widget.player,
                        targetTrack: tr,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: liked
                    ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                    : l10n.tr('Add to favorites', 'В любимое'),
                      icon: Icon(
                        liked ? Icons.favorite : Icons.favorite_border,
                        size: 18,
                        color: liked ? colors.primary : colors.onSurfaceVariant,
                      ),
                      onPressed: () => widget.onToggleTrackLike(tr),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.tr('Add to playlist', 'В плейлист'),
                      icon: Icon(Icons.playlist_add, size: 18, color: colors.onSurfaceVariant),
                      onPressed: () => widget.onAddTrackToPlaylist(tr),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: state.pages.length,
          hasMoreRemote: state.hasMore,
          isLoading: _genreLoadingMore,
          onPageChanged: (p) {
            setState(() {
              _genreCache[genre.id] = state.copyWith(currentPage: p);
            });
            _resetScroll();
          },
          onLoadMore: () => _loadNextGenrePage(genre),
        ),
      ],
    );
  }

  Widget _buildSongList(MetroColors colors, List<Song> source) {
    final list = _sortAndFilter(source);
    if (list.isEmpty) {
      return Center(
        child: Icon(Icons.music_off_outlined, size: 48, color: colors.outline),
      );
    }

    final totalPages = math.max(1, (list.length / _kListPageSize).ceil());
    final safePage = _page.clamp(0, totalPages - 1);
    final start = safePage * _kListPageSize;
    final end = math.min(start + _kListPageSize, list.length);
    final pageItems = list.sublist(start, end);

    final curId = widget.player.state.currentTrack?.id;
    final totalMs = list.fold<int>(0, (sum, s) => sum + s.durationMs);
    final sortLabel = switch (_sort) {
      _LibrarySort.recent => l10n.tr('Recent', 'Недавние'),
      _LibrarySort.mostPlayed => l10n.tr('Most played', 'Популярные'),
      _LibrarySort.title => l10n.tr('Title', 'Название'),
      _LibrarySort.artist => l10n.tr('Artist', 'Артист'),
      _LibrarySort.duration => l10n.tr('Duration', 'Длительность'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selectMode)
          _buildBatchActionBar(colors, list)
        else
          Padding(
            padding: const EdgeInsets.only(bottom: kGutterXs),
            child: Row(
              children: [
                Text(
                  totalMs > 0
                      ? '${list.length} · ${formatDuration(Duration(milliseconds: totalMs))}'
                      : '${list.length}',
                  style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
                ),
                const Spacer(),
                MetroTile(
                  width: 30,
                  height: 30,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  border: Border.all(color: colors.outline, width: 1),
                  hoverBorder: Border.all(color: colors.primary, width: 1),
                  tooltip: l10n.tr('Select multiple', 'Выбрать несколько'),
                  onTap: () => setState(() {
                    _selectMode = true;
                    _selectedIds.clear();
                  }),
                  child: Icon(Icons.checklist, size: 15, color: colors.onSurface),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 30,
                  height: 30,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  border: Border.all(color: colors.outline, width: 1),
                  hoverBorder: Border.all(color: colors.primary, width: 1),
                  tooltip: '${l10n.tr("Sort", "Сортировка")}: $sortLabel',
                  onTap: _cycleSort,
                  child: Center(
                    child: Icon(Icons.sort, size: 15, color: colors.primary),
                  ),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 30,
                  height: 30,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  border: Border.all(color: colors.outline, width: 1),
                  hoverBorder: Border.all(color: colors.primary, width: 1),
                  tooltip: l10n.tr('Shuffle', 'Перемешать'),
                  onTap: () {
                    final shuffled = list.map(_toTrack).toList()..shuffle();
                    widget.player.playQueue(shuffled, 0);
                    widget.onOpenPlayer();
                  },
                  child: Icon(Icons.shuffle, size: 15, color: colors.onSurface),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  height: 30,
                  color: colors.primary,
                  hoverColor: colors.surfaceHover,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tooltip: l10n.tr('Play all', 'Играть всё'),
                  onTap: () {
                    widget.player.playQueue(list.map(_toTrack).toList(), 0);
                    widget.onOpenPlayer();
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.translate(
                        offset: const Offset(1, 0),
                        child: Icon(Icons.play_arrow, size: 16, color: colors.onPrimary),
                      ),
                      const SizedBox(width: 4),
                      Text(l10n.tr('Play', 'Играть'), style: TextStyle(fontSize: 11, color: colors.onPrimary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.separated(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: pageItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
            itemBuilder: (_, idx) => _songRow(
              colors,
              list,
              start + idx,
              isCurrent: pageItems[idx].id == curId,
            ),
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: totalPages,
          onPageChanged: (p) {
            setState(() => _page = p);
            _resetScroll();
          },
        ),
      ],
    );
  }

  Widget _buildSubscribedArtistsGrid(MetroColors colors, bool isDesktop) {
    final q = _filterCtrl.text.trim().toLowerCase();
    final artists = q.isEmpty
        ? widget.subscribedArtists
        : widget.subscribedArtists.where((a) => a.name.toLowerCase().contains(q)).toList();
    if (artists.isEmpty) {
      return Center(
        child: Icon(Icons.person_outline, size: 48, color: colors.outline),
      );
    }
    final totalPages = math.max(1, (artists.length / _kGridPageSize).ceil());
    final safePage = _page.clamp(0, totalPages - 1);
    final start = safePage * _kGridPageSize;
    final end = math.min(start + _kGridPageSize, artists.length);
    final pageItems = artists.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: GridView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: isDesktop ? 4 : 2,
              crossAxisSpacing: kGutterSm,
              mainAxisSpacing: kGutterSm,
              childAspectRatio: 0.92,
            ),
            itemCount: pageItems.length,
            itemBuilder: (_, idx) {
              final a = pageItems[idx];
              return MetroTile(
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                border: Border.all(color: colors.outline, width: 1),
                hoverBorder: Border.all(color: colors.primary, width: 1),
                onTap: () => widget.onOpenArtist(
                  a.name,
                  artistId: a.id.startsWith('UC') ? a.id : '',
                  thumbnailUrl: a.thumbnailUrl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: MetroCoverArt(url: a.thumbnailUrl, colors: colors),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onSurface,
                                  ),
                                ),
                                if (a.subtitle.isNotEmpty)
                                  Text(
                                    a.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: l10n.tr('Unsubscribe', 'Отписаться'),
                            icon: Icon(
                              Icons.person_remove_outlined,
                              size: 16,
                              color: colors.onSurfaceVariant,
                            ),
                            onPressed: () async {
                              await widget.db.removeSubscribedArtist(a.id);
                              widget.toast.show(
                                l10n.tr('Unsubscribed: ${a.name}', 'Отписка: ${a.name}'),
                                actionLabel: l10n.tr('Undo', 'Отменить'),
                                onAction: () => widget.db.upsertSubscribedArtist(a),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: totalPages,
          onPageChanged: (p) {
            setState(() => _page = p);
            _resetScroll();
          },
        ),
      ],
    );
  }

  Widget _buildAlbumsGrid(MetroColors colors, bool isDesktop, List<_AlbumEntry> source) {
    final q = _filterCtrl.text.trim().toLowerCase();
    final albums = q.isEmpty
        ? source
        : source.where((a) => a.title.toLowerCase().contains(q)).toList();
    if (albums.isEmpty) {
      return Center(
        child: Icon(Icons.album_outlined, size: 48, color: colors.outline),
      );
    }
    final totalPages = math.max(1, (albums.length / _kGridPageSize).ceil());
    final safePage = _page.clamp(0, totalPages - 1);
    final start = safePage * _kGridPageSize;
    final end = math.min(start + _kGridPageSize, albums.length);
    final pageItems = albums.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: GridView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: isDesktop ? 4 : 2,
              crossAxisSpacing: kGutterSm,
              mainAxisSpacing: kGutterSm,
              childAspectRatio: 0.95,
            ),
            itemCount: pageItems.length,
            itemBuilder: (_, idx) {
              final a = pageItems[idx];
              return MetroTile(
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: () => setState(() {
                  _page = 0;
                  if (a.playlist != null) {
                    _openedPlaylist = a.playlist;
                  } else {
                    _openedCollection = a;
                  }
                }),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: a.coverUrl.isNotEmpty
                          ? MetroCoverArt(url: a.coverUrl, colors: colors)
                          : Container(
                              color: colors.surface,
                              child: Center(
                                child: Icon(a.icon, size: 42, color: colors.primary),
                              ),
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              a.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            a.subtitle,
                            style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: totalPages,
          onPageChanged: (p) {
            setState(() => _page = p);
            _resetScroll();
          },
        ),
      ],
    );
  }

  Widget _buildCollectionDetail(MetroColors colors, _AlbumEntry entry) {
    final curId = widget.player.state.currentTrack?.id;
    final totalPages = math.max(1, (entry.songs.length / _kListPageSize).ceil());
    final safePage = _page.clamp(0, totalPages - 1);
    final start = safePage * _kListPageSize;
    final end = math.min(start + _kListPageSize, entry.songs.length);
    final pageItems = entry.songs.isEmpty ? const <Song>[] : entry.songs.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (entry.title.isNotEmpty && entry.title != l10n.tr('No artist', 'Без исполнителя'))
              IconButton(
                tooltip: l10n.tr('Artist profile', 'Профиль артиста'),
                icon: Icon(Icons.person_outline, color: colors.onSurfaceVariant),
                onPressed: () => widget.onOpenArtist(
                  entry.title,
                  thumbnailUrl: entry.coverUrl,
                ),
              ),
            IconButton(
              tooltip: l10n.tr('Shuffle', 'Перемешать'),
              icon: Icon(Icons.shuffle, color: colors.onSurfaceVariant),
              onPressed: entry.songs.isEmpty
                  ? null
                  : () {
                      final shuffled = entry.songs.map(_toTrack).toList()..shuffle();
                      widget.player.playQueue(shuffled, 0);
                      widget.onOpenPlayer();
                    },
            ),
            IconButton(
              tooltip: l10n.tr('Play all', 'Играть всё'),
              icon: Icon(Icons.play_arrow, color: colors.primary),
              onPressed: entry.songs.isEmpty
                  ? null
                  : () {
                      widget.player.playQueue(entry.songs.map(_toTrack).toList(), 0);
                      widget.onOpenPlayer();
                    },
            ),
          ],
        ),
        const SizedBox(height: kGutterXs),
        Expanded(
          child: ListView.separated(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: pageItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
            itemBuilder: (_, idx) => _songRow(
              colors,
              entry.songs,
              start + idx,
              isCurrent: pageItems[idx].id == curId,
            ),
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: totalPages,
          onPageChanged: (p) {
            setState(() => _page = p);
            _resetScroll();
          },
        ),
      ],
    );
  }

  Widget _buildPlaylistDetail(MetroColors colors, Playlist pl) {
    final curId = widget.player.state.currentTrack?.id;
    return StreamBuilder<List<Song>>(
      stream: widget.db.watchPlaylistSongs(pl.id),
      initialData: const [],
      builder: (context, snap) {
        final songs = snap.data ?? const [];
        final totalPages = math.max(1, (songs.length / _kListPageSize).ceil());
        final safePage = _page.clamp(0, totalPages - 1);
        final start = safePage * _kListPageSize;
        final end = math.min(start + _kListPageSize, songs.length);
        final pageItems = songs.isEmpty ? const <Song>[] : songs.sublist(start, end);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: l10n.tr('Delete playlist', 'Удалить плейлист'),
                  icon: Icon(Icons.delete_outline, color: colors.danger, size: 20),
                  onPressed: () async {
                    await widget.db.deletePlaylist(pl.id);
                    if (mounted) setState(() => _openedPlaylist = null);
                    widget.toast.show(l10n.tr('Deleted: "${pl.name}"', 'Удалён: «${pl.name}»'));
                  },
                ),
                IconButton(
                  tooltip: l10n.tr('Shuffle', 'Перемешать'),
                  icon: Icon(Icons.shuffle, color: colors.onSurfaceVariant),
                  onPressed: songs.isEmpty
                      ? null
                      : () {
                          final shuffled = songs.map(_toTrack).toList()..shuffle();
                          widget.player.playQueue(shuffled, 0);
                          widget.onOpenPlayer();
                        },
                ),
                IconButton(
                  tooltip: l10n.tr('Play all', 'Играть всё'),
                  icon: Icon(Icons.play_arrow, color: colors.primary),
                  onPressed: songs.isEmpty
                      ? null
                      : () {
                          widget.player.playQueue(songs.map(_toTrack).toList(), 0);
                          widget.onOpenPlayer();
                        },
                ),
              ],
            ),
            const SizedBox(height: kGutterXs),
            Expanded(
              child: songs.isEmpty
                  ? Center(child: Icon(Icons.queue_music, size: 42, color: colors.outline))
                  : ListView.separated(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: pageItems.length,
                      separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
                      itemBuilder: (_, idx) => _songRow(
                        colors,
                        songs,
                        start + idx,
                        isCurrent: pageItems[idx].id == curId,
                        playlistId: pl.id,
                      ),
                    ),
            ),
            if (songs.isNotEmpty)
              MetroPager(
                colors: colors,
                currentPage: safePage,
                totalPages: totalPages,
                onPageChanged: (p) {
                  setState(() => _page = p);
                  _resetScroll();
                },
              ),
          ],
        );
      },
    );
  }

  Widget _buildBatchActionBar(MetroColors colors, List<Song> visibleList) {
    final selectedSongs = visibleList.where((s) => _selectedIds.contains(s.id)).toList();
    final hasAny = selectedSongs.isNotEmpty;
    final allSelected =
        visibleList.isNotEmpty && selectedSongs.length == visibleList.length;

    return Container(
      margin: const EdgeInsets.only(bottom: kGutterXs),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(color: colors.primary, width: 1),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${l10n.tr("SELECTED", "ВЫБРАНО")}: ${selectedSongs.length}',
            style: monoStyle(fontSize: 11, color: colors.primary),
          ),
          MetroTile(
            height: 28,
            color: colors.surface,
            hoverColor: colors.surfaceHover,
            border: Border.all(color: colors.outline, width: 1),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onTap: () => setState(() {
              if (allSelected) {
                _selectedIds.clear();
              } else {
                _selectedIds
                  ..clear()
                  ..addAll(visibleList.map((s) => s.id));
              }
            }),
            child: Center(
              child: Text(
                allSelected
                    ? l10n.tr('Deselect all', 'Снять все')
                    : l10n.tr('All', 'Все'),
                style: TextStyle(fontSize: 11, color: colors.onSurface),
              ),
            ),
          ),
          if (hasAny) ...[
            MetroTile(
              width: 28,
              height: 28,
              color: colors.primary,
              hoverColor: colors.surfaceHover,
              tooltip: l10n.tr('Play selected', 'Играть выбранные'),
              onTap: () {
                widget.player.playQueue(selectedSongs.map(_toTrack).toList(), 0);
                setState(_clearSelection);
                widget.onOpenPlayer();
              },
              child: Icon(Icons.play_arrow, size: 16, color: colors.onPrimary),
            ),
            MetroTile(
              width: 28,
              height: 28,
              color: colors.surface,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              tooltip: l10n.tr('Add next to queue', 'Добавить далее в очередь'),
              onTap: () {
                widget.player.insertAllNext(selectedSongs.map(_toTrack).toList());
                widget.toast.show(
                  l10n.tr(
                    'Queued: +${selectedSongs.length}',
                    'В очередь: +${selectedSongs.length}',
                  ),
                );
                setState(_clearSelection);
              },
              child: Icon(Icons.queue_play_next, size: 15, color: colors.onSurface),
            ),
            MetroTile(
              width: 28,
              height: 28,
              color: colors.surface,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              tooltip: l10n.tr('Add to playlist', 'В плейлист'),
              onTap: () async {
                final plId = await showMetroPlaylistPicker(
                  context: context,
                  colors: colors,
                  playlists: widget.playlists,
                  onCreatePlaylist: widget.onCreatePlaylist,
                );
                if (plId != null) {
                  await widget.db
                      .addTracksToPlaylist(plId, selectedSongs.map(_toTrack).toList());
                  widget.toast.show(
                    l10n.tr(
                      'Added: ${selectedSongs.length} tracks',
                      'Добавлено: ${selectedSongs.length} тр.',
                    ),
                  );
                  if (mounted) setState(_clearSelection);
                }
              },
              child: Icon(Icons.playlist_add, size: 16, color: colors.onSurface),
            ),
            MetroTile(
              width: 28,
              height: 28,
              color: colors.surface,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              tooltip: l10n.tr('Add to favorites', 'В любимое'),
              onTap: () async {
                await widget.db.likeSongs(selectedSongs.map((s) => s.id).toList());
                widget.toast.show(
                  l10n.tr(
                    'Favorited: ${selectedSongs.length} tracks',
                    'В любимое: ${selectedSongs.length} тр.',
                  ),
                );
                if (mounted) setState(_clearSelection);
              },
              child: Icon(Icons.favorite_border, size: 15, color: colors.primary),
            ),
            MetroTile(
              width: 28,
              height: 28,
              color: colors.surface,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.danger, width: 1),
              tooltip: l10n.tr('Delete selected', 'Удалить выбранные'),
              onTap: () async {
                await widget.db.deleteSongsByIds(selectedSongs.map((s) => s.id).toList());
                widget.toast.show(
                  l10n.tr(
                    'Deleted: ${selectedSongs.length} tracks',
                    'Удалено: ${selectedSongs.length} тр.',
                  ),
                );
                if (mounted) setState(_clearSelection);
              },
              child: Icon(Icons.delete_outline, size: 15, color: colors.danger),
            ),
          ],
          MetroTile(
            width: 28,
            height: 28,
            color: colors.surface,
            hoverColor: colors.surfaceHover,
            border: Border.all(color: colors.outline, width: 1),
            tooltip: l10n.tr('Exit selection', 'Выход из выбора'),
            onTap: () => setState(_clearSelection),
            child: Icon(Icons.close, size: 15, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _songRow(
    MetroColors colors,
    List<Song> songs,
    int idx, {
    required bool isCurrent,
    int? playlistId,
  }) {
    final s = songs[idx];
    final liked = widget.favorites.any((f) => f.id == s.id);
    final selected = _selectMode && _selectedIds.contains(s.id);
    return GestureDetector(
      onSecondaryTap: () => _openSongMenu(s),
      child: MetroTile(
        height: 56,
        color: (isCurrent || selected) ? colors.surfaceVariant : Colors.transparent,
        hoverColor: colors.surfaceVariant,
        border: (isCurrent || selected)
            ? Border(left: BorderSide(color: colors.primary, width: 2))
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: () {
          if (_selectMode) {
            setState(() {
              if (!_selectedIds.remove(s.id)) _selectedIds.add(s.id);
            });
            return;
          }
          widget.player.playQueue(songs.map(_toTrack).toList(), idx);
          widget.onOpenPlayer();
        },
        child: Row(
          children: [
            if (_selectMode) ...[
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: selected ? colors.primary : colors.surface,
                  border: Border.all(
                    color: selected ? colors.primary : colors.outline,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Icon(Icons.check, size: 14, color: colors.onPrimary)
                    : null,
              ),
              const SizedBox(width: 8),
            ],
            MetroCoverArt(url: s.thumbnailUrl, colors: colors, size: 42, isActive: isCurrent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: isCurrent ? colors.primary : colors.onSurface,
                    ),
                  ),
                  Text(
                    s.artistsText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (isCurrent) ...[
              MetroPlayingBars(
                color: colors.primary,
                isPlaying: widget.player.state.isPlaying,
                size: 12,
              ),
              const SizedBox(width: 6),
            ],
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: MetroLiveCacheBadge(
                cacheServer: widget.player.cacheServer,
                trackId: s.id,
                isLocal: s.isLocal,
                colors: colors,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: liked
                    ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                    : l10n.tr('Add to favorites', 'В любимое'),
              icon: Icon(
                liked ? Icons.favorite : Icons.favorite_border,
                size: 18,
                color: liked ? colors.primary : colors.onSurfaceVariant,
              ),
              onPressed: () => widget.onToggleLike(s.id),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: playlistId != null
                  ? l10n.tr('Remove from playlist', 'Убрать из плейлиста')
                  : l10n.tr('Actions', 'Действия'),
              icon: Icon(
                playlistId != null ? Icons.close : Icons.more_horiz,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              onPressed: playlistId != null
                  ? () => widget.db.removeSongFromPlaylist(playlistId, s.id)
                  : () => _openSongMenu(s),
            ),
          ],
        ),
      ),
    );
  }
}
