import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart' as l10n;
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import 'metro_pager.dart';
import 'metro_toast.dart';

enum SearchMode { songs, title, artists, albums, videos, playlists }

extension SearchModeExt on SearchMode {
  String get label => switch (this) {
        SearchMode.songs => l10n.tr('Tracks', 'Треки'),
        SearchMode.title => l10n.tr('Title', 'Название'),
        SearchMode.artists => l10n.tr('Artists', 'Артисты'),
        SearchMode.albums => l10n.tr('Albums', 'Альбомы'),
        SearchMode.videos => l10n.tr('Videos', 'Видео'),
        SearchMode.playlists => l10n.tr('Playlists', 'Плейлисты'),
      };

  String get hint => switch (this) {
        SearchMode.songs => l10n.tr('Search tracks…', 'Поиск треков…'),
        SearchMode.title => l10n.tr('Search by track title…', 'Поиск по названию трека…'),
        SearchMode.artists => l10n.tr('Search by artist…', 'Поиск по артисту…'),
        SearchMode.albums => l10n.tr('Search albums…', 'Поиск альбомов…'),
        SearchMode.videos => l10n.tr('Search videos and remixes…', 'Поиск видео и ремиксов…'),
        SearchMode.playlists => l10n.tr('Search playlists…', 'Поиск плейлистов…'),
      };

  IconData get icon => switch (this) {
        SearchMode.songs => Icons.music_note_outlined,
        SearchMode.title => Icons.title,
        SearchMode.artists => Icons.person_outline,
        SearchMode.albums => Icons.album_outlined,
        SearchMode.videos => Icons.ondemand_video_outlined,
        SearchMode.playlists => Icons.queue_music,
      };

  bool get isEntityMode =>
      this == SearchMode.artists ||
      this == SearchMode.albums ||
      this == SearchMode.playlists;
}

enum SearchSource { all, youtube, library }

enum DurationFilter { any, short, medium, long }

enum SearchSort { relevance, duration, title, artist }

/// Pure client-side filtering & sorting for search track results.
List<TrackItem> filterAndSortTracks(
  List<TrackItem> tracks, {
  required SearchMode mode,
  required String query,
  required DurationFilter duration,
  required SearchSort sort,
}) {
  var list = tracks;

  if (mode == SearchMode.title && query.trim().isNotEmpty) {
    final tokens = RegExp(r'[\p{L}\p{N}_]+', unicode: true)
        .allMatches(query.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (tokens.isNotEmpty) {
      final allMatch = list.where((t) {
        final lt = t.title.toLowerCase();
        return tokens.every(lt.contains);
      }).toList();
      if (allMatch.isNotEmpty) {
        list = allMatch;
      } else {
        list = list.where((t) {
          final lt = t.title.toLowerCase();
          return tokens.any(lt.contains);
        }).toList();
      }
    }
  }

  list = switch (duration) {
    DurationFilter.any => list,
    DurationFilter.short =>
      list.where((t) => t.durationMs > 0 && t.durationMs < 120000).toList(),
    DurationFilter.medium =>
      list.where((t) => t.durationMs >= 120000 && t.durationMs <= 300000).toList(),
    DurationFilter.long => list.where((t) => t.durationMs > 300000).toList(),
  };

  if (sort != SearchSort.relevance) {
    list = List<TrackItem>.from(list);
    switch (sort) {
      case SearchSort.duration:
        list.sort((a, b) {
          final ad = a.durationMs == 0 ? 1 << 30 : a.durationMs;
          final bd = b.durationMs == 0 ? 1 << 30 : b.durationMs;
          return ad.compareTo(bd);
        });
      case SearchSort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case SearchSort.artist:
        list.sort((a, b) => a.artists.toLowerCase().compareTo(b.artists.toLowerCase()));
      case SearchSort.relevance:
        break;
    }
  }
  return list;
}

/// Dedicated flat Metro search overlay with mode tabs, collapsible refinement filters,
/// live autocomplete suggestions, column-scoped FTS5 local search, and Artist/Album/Playlist drill-down.
class MetroSearchPanel extends StatefulWidget {
  const MetroSearchPanel({
    super.key,
    required this.colors,
    required this.player,
    required this.db,
    required this.innertube,
    required this.favorites,
    required this.query,
    required this.submitToken,
    required this.mode,
    required this.onModeChanged,
    required this.showFilters,
    required this.onHasExtraFiltersChanged,
    required this.onQueryPicked,
    required this.onCloseSearch,
    required this.onToggleLike,
    required this.onAddTrackToPlaylist,
    required this.onOpenEq,
    required this.onOpenArtist,
    required this.toast,
  });

  final MetroColors colors;
  final PlayerController player;
  final AppDatabase db;
  final InnertubeClient innertube;
  final List<Song> favorites;
  final String query;
  final int submitToken;
  final SearchMode mode;
  final ValueChanged<SearchMode> onModeChanged;
  final bool showFilters;
  final ValueChanged<bool> onHasExtraFiltersChanged;
  final ValueChanged<String> onQueryPicked;
  final VoidCallback onCloseSearch;
  final Future<void> Function(TrackItem track) onToggleLike;
  final Future<void> Function(TrackItem track) onAddTrackToPlaylist;
  final ValueChanged<TrackItem?> onOpenEq;
  final void Function(String artistName, {String artistId, String thumbnailUrl}) onOpenArtist;
  final MetroToastController toast;

  @override
  State<MetroSearchPanel> createState() => _MetroSearchPanelState();
}

class _MetroSearchPanelState extends State<MetroSearchPanel> {
  SearchSource _source = SearchSource.all;
  DurationFilter _duration = DurationFilter.any;
  SearchSort _sort = SearchSort.relevance;

  bool _searching = false;
  bool _loadingMore = false;
  String? _error;
  String _activeQuery = '';
  int _reqGen = 0;

  List<List<TrackItem>> _trackPages = const [];
  int _trackPageIdx = 0;
  String? _trackContinuation;

  List<List<BrowseEntity>> _entityPages = const [];
  int _entityPageIdx = 0;
  String? _entityContinuation;

  List<Song> _localMatches = const [];
  int _localPage = 0;

  List<String> _suggestions = const [];
  Timer? _suggestTimer;

  BrowseEntity? _openedEntity;
  List<List<TrackItem>> _entityTrackPages = const [];
  int _entityTrackPageIdx = 0;
  String? _entityTrackContinuation;
  bool _entityLoading = false;
  String? _entityError;

  final _scrollCtrl = ScrollController();

  MetroColors get colors => widget.colors;
  bool get _hasExtraFilters =>
      _source != SearchSource.all ||
      _duration != DurationFilter.any ||
      _sort != SearchSort.relevance;

  @override
  void initState() {
    super.initState();
    if (widget.query.trim().length >= 2) {
      _runLocalSearch(widget.query);
      _scheduleSuggestions(widget.query);
    }
    if (widget.submitToken > 0 && widget.query.trim().isNotEmpty) {
      _runRemoteSearch(widget.query);
    }
  }

  @override
  void didUpdateWidget(covariant MetroSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final queryChanged = widget.query != oldWidget.query;
    final modeChanged = widget.mode != oldWidget.mode;
    final submitted = widget.submitToken != oldWidget.submitToken;

    if (queryChanged || modeChanged) {
      _runLocalSearch(widget.query);
    }
    if (queryChanged) {
      _scheduleSuggestions(widget.query);
    }
    if (modeChanged) {
      if (_openedEntity != null) {
        setState(() {
          _openedEntity = null;
          _entityTrackPages = const [];
          _entityTrackPageIdx = 0;
          _entityTrackContinuation = null;
          _entityError = null;
        });
      }
      final q = _activeQuery.isNotEmpty ? _activeQuery : widget.query.trim();
      if (q.isNotEmpty && _source != SearchSource.library) {
        _runRemoteSearch(q);
      }
    } else if (submitted) {
      _runRemoteSearch(widget.query);
    }
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _jumpTop() {
    if (_scrollCtrl.hasClients && _scrollCtrl.positions.length == 1) {
      _scrollCtrl.jumpTo(0);
    }
  }

  void _notifyExtraFilters() {
    widget.onHasExtraFiltersChanged(_hasExtraFilters);
  }

  void _resetExtraFilters() {
    setState(() {
      _source = SearchSource.all;
      _duration = DurationFilter.any;
      _sort = SearchSort.relevance;
    });
    _notifyExtraFilters();
  }

  LocalSearchField _localFieldFor(SearchMode mode) => switch (mode) {
        SearchMode.title => LocalSearchField.title,
        SearchMode.artists => LocalSearchField.artist,
        _ => LocalSearchField.all,
      };

  Future<void> _runLocalSearch(String raw) async {
    if (raw.trim().length < 2) {
      if (_localMatches.isNotEmpty && mounted) {
        setState(() {
          _localMatches = const [];
          _localPage = 0;
        });
      }
      return;
    }
    try {
      final hits = await widget.db.searchLocalSongsFts(
        raw,
        field: _localFieldFor(widget.mode),
      );
      if (mounted && widget.query == raw) {
        setState(() {
          _localMatches = hits;
          _localPage = 0;
        });
      }
    } catch (_) {}
  }

  void _scheduleSuggestions(String raw) {
    _suggestTimer?.cancel();
    final trimmed = raw.trim();
    if (trimmed.length < 2 ||
        trimmed == _activeQuery ||
        _source == SearchSource.library) {
      if (_suggestions.isNotEmpty && mounted) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    _suggestTimer = Timer(const Duration(milliseconds: 280), () async {
      try {
        final items = await widget.innertube.getSearchSuggestions(trimmed);
        if (mounted && widget.query.trim() == trimmed && trimmed != _activeQuery) {
          setState(() => _suggestions = items);
        }
      } catch (_) {}
    });
  }

  String _paramsFor(SearchMode mode) => switch (mode) {
        SearchMode.songs || SearchMode.title => InnertubeClient.filterSong,
        SearchMode.videos => InnertubeClient.filterVideo,
        SearchMode.artists => InnertubeClient.filterArtist,
        SearchMode.albums => InnertubeClient.filterAlbum,
        SearchMode.playlists => InnertubeClient.filterPlaylist,
      };

  BrowseEntityKind _entityKindFor(SearchMode mode) => switch (mode) {
        SearchMode.artists => BrowseEntityKind.artist,
        SearchMode.albums => BrowseEntityKind.album,
        _ => BrowseEntityKind.playlist,
      };

  Future<void> _runRemoteSearch(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    _suggestTimer?.cancel();
    final gen = ++_reqGen;

    setState(() {
      _activeQuery = q;
      _suggestions = const [];
      _openedEntity = null;
      _entityTrackPages = const [];
      _entityTrackPageIdx = 0;
      _entityTrackContinuation = null;
      _entityError = null;
      _error = null;
      _loadingMore = false;
      _trackPages = const [];
      _trackPageIdx = 0;
      _trackContinuation = null;
      _entityPages = const [];
      _entityPageIdx = 0;
      _entityContinuation = null;
      _searching = _source != SearchSource.library;
    });

    widget.db.addSearchHistory(q).catchError((_) {});
    if (_source == SearchSource.library) {
      await _runLocalSearch(q);
      return;
    }

    try {
      if (widget.mode.isEntityMode) {
        final page = await widget.innertube.searchEntitiesPage(
          q,
          params: _paramsFor(widget.mode),
          kind: _entityKindFor(widget.mode),
        );
        if (!mounted || gen != _reqGen) return;
        setState(() {
          _entityPages = page.items.isEmpty ? const [] : [page.items];
          _entityContinuation = page.continuation;
          _searching = false;
        });
      } else {
        final page = await widget.innertube.searchSongsPage(
          q,
          params: _paramsFor(widget.mode),
        );
        if (!mounted || gen != _reqGen) return;
        setState(() {
          _trackPages = page.items.isEmpty ? const [] : [page.items];
          _trackContinuation = page.continuation;
          _searching = false;
        });
      }
      _jumpTop();
    } catch (e) {
      if (!mounted || gen != _reqGen) return;
      setState(() {
        _error = e.toString();
        _searching = false;
      });
    }
  }

  Future<void> _loadNextPage() async {
    if (_loadingMore || _activeQuery.isEmpty) return;
    final gen = _reqGen;
    setState(() => _loadingMore = true);
    try {
      if (widget.mode.isEntityMode) {
        final seen = <String>{
          for (final p in _entityPages)
            for (final e in p) e.browseId,
        };
        String? token = _entityContinuation;
        var fresh = <BrowseEntity>[];
        for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
          final page = await widget.innertube.searchEntitiesPage(
            _activeQuery,
            params: _paramsFor(widget.mode),
            kind: _entityKindFor(widget.mode),
            continuation: token,
          );
          fresh = page.items.where((e) => seen.add(e.browseId)).toList();
          token = page.continuation;
          if (fresh.isNotEmpty) break;
        }
        if (!mounted || gen != _reqGen) return;
        setState(() {
          if (fresh.isNotEmpty) {
            _entityPages = [..._entityPages, fresh];
            _entityPageIdx = _entityPages.length - 1;
            _entityContinuation = token;
          } else {
            _entityContinuation = null;
          }
          _loadingMore = false;
        });
      } else {
        final seen = <String>{
          for (final p in _trackPages)
            for (final t in p) t.id,
        };
        String? token = _trackContinuation;
        var fresh = <TrackItem>[];
        for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
          final page = await widget.innertube.searchSongsPage(
            _activeQuery,
            continuation: token,
          );
          fresh = page.items.where((t) => seen.add(t.id)).toList();
          token = page.continuation;
          if (fresh.isNotEmpty) break;
        }
        if (!mounted || gen != _reqGen) return;
        setState(() {
          if (fresh.isNotEmpty) {
            _trackPages = [..._trackPages, fresh];
            _trackPageIdx = _trackPages.length - 1;
            _trackContinuation = token;
          } else {
            _trackContinuation = null;
          }
          _loadingMore = false;
        });
      }
      _jumpTop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      widget.toast.show(
          l10n.tr('Page load error: $e', 'Ошибка загрузки страницы: $e'),
          isError: true,
        );
    }
  }

  Future<void> _openEntity(BrowseEntity entity) async {
    final gen = ++_reqGen;
    setState(() {
      _openedEntity = entity;
      _entityTrackPages = const [];
      _entityTrackPageIdx = 0;
      _entityTrackContinuation = null;
      _entityLoading = true;
      _entityError = null;
      _loadingMore = false;
    });
    try {
      var page = await widget.innertube.browseCollectionPage(
        entity.browseId,
        fallbackArtist: entity.kind == BrowseEntityKind.artist ? entity.title : '',
        fallbackThumbnail: entity.thumbnailUrl,
      );
      if (entity.kind == BrowseEntityKind.artist && page.items.isEmpty) {
        page = await widget.innertube.searchSongsPage(entity.title);
      }
      if (!mounted || gen != _reqGen) return;
      setState(() {
        _entityTrackPages = page.items.isEmpty ? const [] : [page.items];
        _entityTrackContinuation = page.continuation;
        _entityLoading = false;
      });
      _jumpTop();
    } catch (e) {
      if (!mounted || gen != _reqGen) return;
      setState(() {
        _entityError = e.toString();
        _entityLoading = false;
      });
    }
  }

  Future<void> _loadNextEntityTrackPage() async {
    final entity = _openedEntity;
    final token0 = _entityTrackContinuation;
    if (entity == null || _loadingMore || token0 == null || token0.isEmpty) return;
    final gen = _reqGen;
    setState(() => _loadingMore = true);
    try {
      final seen = <String>{
        for (final p in _entityTrackPages)
          for (final t in p) t.id,
      };
      String? token = token0;
      var fresh = <TrackItem>[];
      for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
        final page = await widget.innertube.browseCollectionPage(
          entity.browseId,
          continuation: token,
          fallbackArtist: entity.kind == BrowseEntityKind.artist ? entity.title : '',
          fallbackThumbnail: entity.thumbnailUrl,
        );
        fresh = page.items.where((t) => seen.add(t.id)).toList();
        token = page.continuation;
        if (fresh.isNotEmpty) break;
      }
      if (!mounted || gen != _reqGen) return;
      setState(() {
        if (fresh.isNotEmpty) {
          _entityTrackPages = [..._entityTrackPages, fresh];
          _entityTrackPageIdx = _entityTrackPages.length - 1;
          _entityTrackContinuation = token;
        } else {
          _entityTrackContinuation = null;
        }
        _loadingMore = false;
      });
      _jumpTop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      widget.toast.show(
          l10n.tr('Page load error: $e', 'Ошибка загрузки страницы: $e'),
          isError: true,
        );
    }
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

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildModeTabs(),
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: widget.showFilters
                  ? Padding(
                      padding: const EdgeInsets.only(top: kGutterXs),
                      child: AnimatedOpacity(
                        opacity: widget.showFilters ? 1.0 : 0.0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: _buildExtraFilters(),
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
            const SizedBox(height: kGutterSm),
            Expanded(
              child: _openedEntity != null
                  ? _buildEntityDrillDown(_openedEntity!)
                  : _buildSearchResults(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeTabs() {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: SearchMode.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
        itemBuilder: (_, i) {
          final m = SearchMode.values[i];
          final active = m == widget.mode;
          return MetroTile(
            height: 34,
            color: active ? colors.primary : colors.surfaceVariant,
            hoverColor: active ? colors.primary : colors.surfaceHover,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onTap: () {
              if (m != widget.mode) widget.onModeChanged(m);
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  m.icon,
                  size: 15,
                  color: active ? colors.onPrimary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  m.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? colors.onPrimary : colors.onSurface,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildExtraFilters() {
    final showDuration = !widget.mode.isEntityMode || _openedEntity != null;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(color: colors.outline, width: 1),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _chipGroup(
            label: l10n.tr('SOURCE', 'ИСТОЧНИК'),
            children: [
              _filterChip(l10n.tr('All', 'Везде'), _source == SearchSource.all, () {
                setState(() => _source = SearchSource.all);
                _notifyExtraFilters();
                if (_activeQuery.isNotEmpty) _runRemoteSearch(_activeQuery);
              }),
              _filterChip('YouTube', _source == SearchSource.youtube, () {
                setState(() => _source = SearchSource.youtube);
                _notifyExtraFilters();
                if (_activeQuery.isNotEmpty) _runRemoteSearch(_activeQuery);
              }),
              _filterChip(l10n.tr('Library', 'Библиотека'), _source == SearchSource.library, () {
                setState(() {
                  _source = SearchSource.library;
                  _suggestions = const [];
                });
                _notifyExtraFilters();
                if (widget.query.trim().isNotEmpty) _runLocalSearch(widget.query);
              }),
            ],
          ),
          if (showDuration)
            _chipGroup(
              label: l10n.tr('DURATION', 'ДЛИТ.'),
              children: [
                _filterChip(l10n.tr('Any', 'Любая'), _duration == DurationFilter.any, () {
                  setState(() => _duration = DurationFilter.any);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('< 2m', '< 2м'), _duration == DurationFilter.short, () {
                  setState(() => _duration = DurationFilter.short);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('2–5m', '2–5м'), _duration == DurationFilter.medium, () {
                  setState(() => _duration = DurationFilter.medium);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('> 5m', '> 5м'), _duration == DurationFilter.long, () {
                  setState(() => _duration = DurationFilter.long);
                  _notifyExtraFilters();
                }),
              ],
            ),
          if (showDuration)
            _chipGroup(
              label: l10n.tr('SORT', 'СОРТ.'),
              children: [
                _filterChip(l10n.tr('Relevance', 'Релевант.'), _sort == SearchSort.relevance, () {
                  setState(() => _sort = SearchSort.relevance);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('Duration', 'Длительн.'), _sort == SearchSort.duration, () {
                  setState(() => _sort = SearchSort.duration);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('Title', 'Название'), _sort == SearchSort.title, () {
                  setState(() => _sort = SearchSort.title);
                  _notifyExtraFilters();
                }),
                _filterChip(l10n.tr('Artist', 'Артист'), _sort == SearchSort.artist, () {
                  setState(() => _sort = SearchSort.artist);
                  _notifyExtraFilters();
                }),
              ],
            ),
          if (_hasExtraFilters)
            MetroTile(
              height: 26,
              color: colors.surface,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              tooltip: l10n.tr('Reset filters', 'Сбросить фильтры'),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onTap: _resetExtraFilters,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.filter_alt_off_outlined, size: 14, color: colors.primary),
                  const SizedBox(width: 4),
                  Text(l10n.tr('Reset', 'Сброс'), style: TextStyle(fontSize: 11, color: colors.primary)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _chipGroup({required String label, required List<Widget> children}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant)),
        const SizedBox(width: 6),
        ...children.expand((w) => [w, const SizedBox(width: 4)]),
      ],
    );
  }

  Widget _filterChip(String label, bool active, VoidCallback onTap) {
    return MetroTile(
      height: 26,
      color: active ? colors.primary : colors.surface,
      hoverColor: active ? colors.primary : colors.surfaceHover,
      border: Border.all(
        color: active ? colors.primary : colors.outline,
        width: 1,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? colors.onPrimary : colors.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    final curId = widget.player.state.currentTrack?.id;
    final showLocal = _source != SearchSource.youtube && _localMatches.isNotEmpty;
    final localTracks = filterAndSortTracks(
      _localMatches.map(_songToTrack).toList(),
      mode: widget.mode,
      query: widget.query,
      duration: _duration,
      sort: _sort,
    );
    const localPageSize = 10;
    final localTotalPages = math.max(1, (localTracks.length / localPageSize).ceil());
    final safeLocalPage = _localPage.clamp(0, localTotalPages - 1);
    final localStart = safeLocalPage * localPageSize;
    final localEnd = math.min(localStart + localPageSize, localTracks.length);
    final visibleLocal =
        localTracks.isEmpty ? const <TrackItem>[] : localTracks.sublist(localStart, localEnd);

    final showRemote = _source != SearchSource.library;
    final isEntity = widget.mode.isEntityMode;
    final hasRemoteTracks = _trackPages.isNotEmpty;
    final hasRemoteEntities = _entityPages.isNotEmpty;
    final hasRemote = isEntity ? hasRemoteEntities : hasRemoteTracks;

    final safeTrackPage = hasRemoteTracks ? _trackPageIdx.clamp(0, _trackPages.length - 1) : 0;
    final rawRemoteTracks = hasRemoteTracks ? _trackPages[safeTrackPage] : const <TrackItem>[];
    final filteredRemoteTracks = filterAndSortTracks(
      rawRemoteTracks,
      mode: widget.mode,
      query: _activeQuery,
      duration: _duration,
      sort: _sort,
    );
    final allRemoteLoaded = filterAndSortTracks(
      [for (final p in _trackPages) ...p],
      mode: widget.mode,
      query: _activeQuery,
      duration: _duration,
      sort: _sort,
    );

    final safeEntityPage =
        hasRemoteEntities ? _entityPageIdx.clamp(0, _entityPages.length - 1) : 0;
    final visibleEntities =
        hasRemoteEntities ? _entityPages[safeEntityPage] : const <BrowseEntity>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            controller: _scrollCtrl,
            children: [
              if (_suggestions.isNotEmpty && _source != SearchSource.library) ...[
                Wrap(
                  spacing: kGutterXs,
                  runSpacing: kGutterXs,
                  children: _suggestions.map((s) {
                    return MetroTile(
                      height: 30,
                      color: colors.surfaceVariant,
                      hoverColor: colors.surfaceHover,
                      border: Border.all(color: colors.outline, width: 1),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      onTap: () => widget.onQueryPicked(s),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search, size: 13, color: colors.onSurfaceVariant),
                          const SizedBox(width: 5),
                          Text(s, style: TextStyle(fontSize: 12, color: colors.onSurface)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: kGutterSm),
              ],
              if (showLocal && localTracks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${l10n.tr("LIBRARY", "БИБЛИОТЕКА")} · ${localTracks.length}',
                    style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
                  ),
                ),
                for (var i = 0; i < visibleLocal.length; i++) ...[
                  _trackRow(
                    visibleLocal[i],
                    isCurrent: visibleLocal[i].id == curId,
                    onPlay: () {
                      widget.player.playQueue(localTracks, localStart + i);
                      widget.onCloseSearch();
                    },
                  ),
                  const SizedBox(height: kGutterXs),
                ],
                if (localTracks.length > localPageSize)
                  MetroPager(
                    colors: colors,
                    currentPage: safeLocalPage,
                    totalPages: localTotalPages,
                    onPageChanged: (p) {
                      setState(() => _localPage = p);
                      _jumpTop();
                    },
                  ),
                const SizedBox(height: kGutterSm),
              ],
              if (showRemote && _searching)
                SizedBox(
                  height: 372,
                  child: MetroSkeletonList(colors: colors, count: 6),
                )
              else if (showRemote && _error != null)
                _errorBox(_error!, () => _runRemoteSearch(_activeQuery))
              else if (showRemote && !hasRemote)
                _buildHistoryOrEmpty()
              else if (showRemote && isEntity) ...[
                for (final e in visibleEntities) ...[
                  _entityRow(e),
                  const SizedBox(height: kGutterXs),
                ],
              ] else if (showRemote) ...[
                if (filteredRemoteTracks.isEmpty && rawRemoteTracks.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surfaceVariant,
                      border: Border.all(color: colors.outline, width: 1),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.filter_alt_off_outlined,
                            size: 18, color: colors.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.tr(
                  'Filters hid all results on this page',
                  'Фильтры скрыли все результаты на этой странице',
                ),
                            style: TextStyle(fontSize: 12, color: colors.onSurface),
                          ),
                        ),
                        MetroTile(
                          height: 30,
                          color: colors.primary,
                          hoverColor: colors.surfaceHover,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          onTap: _resetExtraFilters,
                          child: Center(
                            child: Text(
                              l10n.tr('Reset', 'Сбросить'),
                              style: TextStyle(fontSize: 12, color: colors.onPrimary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  for (var i = 0; i < filteredRemoteTracks.length; i++) ...[
                    _trackRow(
                      filteredRemoteTracks[i],
                      isCurrent: filteredRemoteTracks[i].id == curId,
                      onPlay: () {
                        final idx = allRemoteLoaded
                            .indexWhere((t) => t.id == filteredRemoteTracks[i].id);
                        widget.player.playQueue(
                          allRemoteLoaded,
                          idx >= 0 ? idx : i,
                        );
                        widget.onCloseSearch();
                      },
                    ),
                    const SizedBox(height: kGutterXs),
                  ],
              ],
            ],
          ),
        ),
        if (showRemote && hasRemote && !_searching && _error == null)
          MetroPager(
            colors: colors,
            currentPage: isEntity ? safeEntityPage : safeTrackPage,
            totalPages: isEntity ? _entityPages.length : _trackPages.length,
            hasMoreRemote: isEntity
                ? (_entityContinuation != null && _entityContinuation!.isNotEmpty)
                : (_trackContinuation != null && _trackContinuation!.isNotEmpty),
            isLoading: _loadingMore,
            onPageChanged: (p) {
              setState(() {
                if (isEntity) {
                  _entityPageIdx = p;
                } else {
                  _trackPageIdx = p;
                }
              });
              _jumpTop();
            },
            onLoadMore: _loadNextPage,
          ),
      ],
    );
  }

  Widget _buildHistoryOrEmpty() {
    return StreamBuilder<List<SearchHistoryData>>(
      stream: widget.db.watchSearchHistory(limit: 12),
      initialData: const [],
      builder: (context, snap) {
        final history = snap.data ?? const [];
        if (history.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l10n.tr('HISTORY', 'ИСТОРИЯ'), style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.tr('Clear history', 'Очистить историю'),
                  icon: Icon(Icons.delete_sweep_outlined,
                      size: 16, color: colors.onSurfaceVariant),
                  onPressed: widget.db.clearSearchHistory,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: kGutterXs,
              runSpacing: kGutterXs,
              children: history.map((h) {
                return Container(
                  color: colors.surfaceVariant,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MetroTile(
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        onTap: () => widget.onQueryPicked(h.query),
                        child: Text(
                          h.query,
                          style: TextStyle(fontSize: 13, color: colors.onSurface),
                        ),
                      ),
                      MetroTile(
                        width: 28,
                        height: 32,
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        onTap: () => widget.db.removeSearchHistory(h.query),
                        child: Icon(Icons.close, size: 14, color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEntityDrillDown(BrowseEntity entity) {
    final curId = widget.player.state.currentTrack?.id;
    final hasPages = _entityTrackPages.isNotEmpty;
    final safePage = hasPages ? _entityTrackPageIdx.clamp(0, _entityTrackPages.length - 1) : 0;
    final raw = hasPages ? _entityTrackPages[safePage] : const <TrackItem>[];
    final filtered = filterAndSortTracks(
      raw,
      mode: SearchMode.songs,
      query: '',
      duration: _duration,
      sort: _sort,
    );
    final allLoaded = filterAndSortTracks(
      [for (final p in _entityTrackPages) ...p],
      mode: SearchMode.songs,
      query: '',
      duration: _duration,
      sort: _sort,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          color: colors.surfaceVariant,
          child: Row(
            children: [
              IconButton(
                tooltip: l10n.tr('Back', 'Назад'),
                icon: Icon(Icons.arrow_back, color: colors.onSurface),
                onPressed: () {
                  _reqGen++;
                  setState(() {
                    _openedEntity = null;
                    _entityTrackPages = const [];
                    _entityTrackPageIdx = 0;
                    _entityTrackContinuation = null;
                    _entityError = null;
                  });
                },
              ),
              MetroCoverArt(url: entity.thumbnailUrl, colors: colors, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    if (entity.subtitle.isNotEmpty)
                      Text(
                        entity.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.tr('Shuffle', 'Перемешать'),
                icon: Icon(Icons.shuffle, size: 20, color: colors.onSurfaceVariant),
                onPressed: allLoaded.isEmpty
                    ? null
                    : () {
                        final shuffled = List<TrackItem>.from(allLoaded)..shuffle();
                        widget.player.playQueue(shuffled, 0);
                        widget.onCloseSearch();
                      },
              ),
              IconButton(
                tooltip: l10n.tr('Play all', 'Играть всё'),
                icon: Icon(Icons.play_arrow, size: 24, color: colors.primary),
                onPressed: allLoaded.isEmpty
                    ? null
                    : () {
                        widget.player.playQueue(allLoaded, 0);
                        widget.onCloseSearch();
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterXs),
        Expanded(
          child: _entityLoading
              ? MetroSkeletonList(colors: colors, count: 6)
              : _entityError != null
                  ? _errorBox(_entityError!, () => _openEntity(entity))
                  : filtered.isEmpty
                      ? Center(
                          child: Icon(Icons.music_off_outlined,
                              size: 42, color: colors.outline),
                        )
                      : ListView.separated(
                          controller: _scrollCtrl,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
                          itemBuilder: (_, idx) {
                            final tr = filtered[idx];
                            return _trackRow(
                              tr,
                              isCurrent: tr.id == curId,
                              onPlay: () {
                                final globalIdx =
                                    allLoaded.indexWhere((t) => t.id == tr.id);
                                widget.player.playQueue(
                                  allLoaded,
                                  globalIdx >= 0 ? globalIdx : idx,
                                );
                                widget.onCloseSearch();
                              },
                            );
                          },
                        ),
        ),
        if (hasPages && !_entityLoading && _entityError == null)
          MetroPager(
            colors: colors,
            currentPage: safePage,
            totalPages: _entityTrackPages.length,
            hasMoreRemote: _entityTrackContinuation != null &&
                _entityTrackContinuation!.isNotEmpty,
            isLoading: _loadingMore,
            onPageChanged: (p) {
              setState(() => _entityTrackPageIdx = p);
              _jumpTop();
            },
            onLoadMore: _loadNextEntityTrackPage,
          ),
      ],
    );
  }

  Widget _entityRow(BrowseEntity e) {
    return MetroTile(
      height: 60,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      onTap: () {
        if (e.kind == BrowseEntityKind.artist) {
          widget.onOpenArtist(
            e.title,
            artistId: e.browseId,
            thumbnailUrl: e.thumbnailUrl,
          );
        } else {
          _openEntity(e);
        }
      },
      child: Row(
        children: [
          MetroCoverArt(url: e.thumbnailUrl, colors: colors, size: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurface,
                  ),
                ),
                if (e.subtitle.isNotEmpty)
                  Text(
                    e.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (e.kind == BrowseEntityKind.artist)
            StreamBuilder<bool>(
              stream: widget.db.watchIsSubscribed(browseId: e.browseId, name: e.title),
              initialData: false,
              builder: (context, snap) {
                final isSub = snap.data ?? false;
                return IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: isSub
                      ? l10n.tr('Unsubscribe', 'Отписаться')
                      : l10n.tr('Subscribe', 'Подписаться'),
                  icon: Icon(
                    isSub ? Icons.check_circle_outline : Icons.person_add_outlined,
                    size: 19,
                    color: isSub ? colors.success : colors.primary,
                  ),
                  onPressed: () async {
                    final subscribed = await widget.db.toggleArtistSubscription(
                      name: e.title,
                      browseId: e.browseId,
                      subtitle: e.subtitle,
                      thumbnailUrl: e.thumbnailUrl,
                    );
                    if (e.browseId.startsWith('UC')) {
                      widget.innertube
                          .setArtistSubscription(e.browseId, subscribe: subscribed)
                          .catchError((_) => false);
                    }
                    widget.toast.show(
                      subscribed
                          ? l10n.tr('Subscribed: ${e.title}', 'Подписка: ${e.title}')
                          : l10n.tr('Unsubscribed: ${e.title}', 'Отписка: ${e.title}'),
                    );
                  },
                );
              },
            ),
          Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }

  void _openTrackMenu(TrackItem tr) {
    final liked = widget.favorites.any((s) => s.id == tr.id);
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
                tr.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: colors.onSurface),
              ),
              if (tr.artists.isNotEmpty)
                Text(
                  tr.artists,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              const SizedBox(height: kGutterSm),
              _sheetAction(ctx, Icons.equalizer, l10n.tr('Track equalizer', 'Эквалайзер трека'), () => widget.onOpenEq(tr)),
              const SizedBox(height: kGutterXs),
              _sheetAction(ctx, Icons.queue_play_next, l10n.tr('Next in queue', 'Далее в очередь'), () {
                widget.player.insertNext(tr);
                widget.toast.show(
                  l10n.tr('Queued next: ${tr.title}', 'Добавлено далее: ${tr.title}'),
                );
              }),
              const SizedBox(height: kGutterXs),
              _sheetAction(ctx, Icons.playlist_add, l10n.tr('Add to playlist', 'В плейлист'), () {
                widget.onAddTrackToPlaylist(tr);
              }),
              const SizedBox(height: kGutterXs),
              _sheetAction(
                ctx,
                liked ? Icons.favorite : Icons.favorite_border,
                liked
                  ? l10n.tr('Remove from favorites', 'Убрать из любимого')
                  : l10n.tr('Add to favorites', 'В любимое'),
                () => widget.onToggleLike(tr),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetAction(
    BuildContext ctx,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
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
          Icon(icon, size: 18, color: colors.onSurface),
          const SizedBox(width: kGutterSm),
          Text(label, style: TextStyle(fontSize: 14, color: colors.onSurface)),
        ],
      ),
    );
  }

  Widget _trackRow(
    TrackItem tr, {
    required bool isCurrent,
    required VoidCallback onPlay,
  }) {
    final liked = widget.favorites.any((s) => s.id == tr.id);
    return GestureDetector(
      onSecondaryTap: () => _openTrackMenu(tr),
      onLongPress: () => _openTrackMenu(tr),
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
            MetroCoverArt(
              url: tr.thumbnailUrl,
              colors: colors,
              size: 42,
              isActive: isCurrent,
            ),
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
                cacheServer: widget.player.cacheServer,
                trackId: tr.id,
                isLocal: tr.isLocal,
                colors: colors,
              ),
            ),
            if (tr.durationMs > 0) ...[
              Text(
                formatDuration(Duration(milliseconds: tr.durationMs)),
                style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
            ],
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
              onPressed: () => widget.onToggleLike(tr),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l10n.tr('Actions', 'Действия'),
              icon: Icon(Icons.more_horiz, size: 18, color: colors.onSurfaceVariant),
              onPressed: () => _openTrackMenu(tr),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBox(String message, VoidCallback onRetry) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(color: colors.danger, width: 1),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: colors.danger, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurface),
            ),
          ),
          IconButton(
            tooltip: l10n.tr('Retry', 'Повторить'),
            icon: Icon(Icons.refresh, color: colors.primary, size: 20),
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
