import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart' as l10n;
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/metro_pager.dart';
import '../widgets/metro_toast.dart';

enum _ArtistTab { tracks, albums, related }

/// Flat Windows 8 / Metro Artist Profile screen with paginated tracks,
/// albums/singles drill-down, similar artists navigation, and optional bio.
class ArtistProfileScreen extends StatefulWidget {
  const ArtistProfileScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.db,
    required this.innertube,
    required this.artistName,
    this.artistId = '',
    this.thumbnailUrl = '',
    required this.onToggleLike,
    required this.onAddTrackToPlaylist,
    required this.onStartWave,
    required this.onOpenArtist,
    required this.toast,
  });

  final MetroColors colors;
  final PlayerController player;
  final AppDatabase db;
  final InnertubeClient innertube;
  final String artistName;
  final String artistId;
  final String thumbnailUrl;
  final Future<void> Function(TrackItem track) onToggleLike;
  final Future<void> Function(TrackItem track) onAddTrackToPlaylist;
  final Future<void> Function(TrackItem? seed) onStartWave;
  final void Function(String artistName, {String artistId, String thumbnailUrl}) onOpenArtist;
  final MetroToastController toast;

  @override
  State<ArtistProfileScreen> createState() => _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends State<ArtistProfileScreen> {
  ArtistProfile? _profile;
  bool _loading = true;
  String? _error;
  bool _showBio = false;
  _ArtistTab _tab = _ArtistTab.tracks;

  List<List<TrackItem>> _trackPages = const [];
  int _trackPageIdx = 0;
  String? _trackContinuation;
  bool _loadingMoreTracks = false;

  int _albumsPage = 0;
  int _relatedPage = 0;

  BrowseEntity? _openedAlbum;
  List<List<TrackItem>> _albumTrackPages = const [];
  int _albumPageIdx = 0;
  String? _albumContinuation;
  bool _albumLoading = false;
  String? _albumError;
  int _albumGen = 0;

  final _scrollCtrl = ScrollController();

  MetroColors get colors => widget.colors;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _jumpTop() {
    if (_scrollCtrl.hasClients && _scrollCtrl.positions.length == 1) {
      _scrollCtrl.jumpTo(0);
    }
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await widget.innertube.fetchArtistProfile(
        browseId: widget.artistId,
        artistName: widget.artistName,
        fallbackThumbnail: widget.thumbnailUrl,
      );
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _trackPages = profile.topSongs.isEmpty ? const [] : [profile.topSongs];
        _trackPageIdx = 0;
        _trackContinuation = profile.songsContinuation;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _toggleSubscribe(
    String name,
    String browseId,
    String subtitle,
    String thumb,
  ) async {
    final subscribed = await widget.db.toggleArtistSubscription(
      name: name,
      browseId: browseId,
      subtitle: subtitle,
      thumbnailUrl: thumb,
    );
    if (browseId.startsWith('UC')) {
      widget.innertube
          .setArtistSubscription(browseId, subscribe: subscribed)
          .catchError((_) => false);
    }
    widget.toast.show(
        subscribed
            ? l10n.tr('Subscribed: $name', 'Подписка: $name')
            : l10n.tr('Unsubscribed: $name', 'Отписка: $name'),
      );
  }

  Future<void> _loadNextTrackPage() async {
    final profile = _profile;
    final token0 = _trackContinuation;
    if (profile == null || _loadingMoreTracks || token0 == null || token0.isEmpty) return;
    setState(() => _loadingMoreTracks = true);
    try {
      final seen = <String>{
        for (final p in _trackPages)
          for (final t in p) t.id,
      };
      String? token = token0;
      var fresh = <TrackItem>[];
      for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
        final page = profile.usedSearchFallback
            ? await widget.innertube.searchSongsPage(profile.name, continuation: token)
            : await widget.innertube.browseCollectionPage(
                profile.songsBrowseId ?? profile.browseId,
                continuation: token,
                fallbackArtist: profile.name,
                fallbackThumbnail: profile.thumbnailUrl,
              );
        fresh = page.items.where((t) => seen.add(t.id)).toList();
        token = page.continuation;
        if (fresh.isNotEmpty) break;
      }
      if (!mounted) return;
      setState(() {
        if (fresh.isNotEmpty) {
          _trackPages = [..._trackPages, fresh];
          _trackPageIdx = _trackPages.length - 1;
          _trackContinuation = token;
        } else {
          _trackContinuation = null;
        }
        _loadingMoreTracks = false;
      });
      _jumpTop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMoreTracks = false);
      widget.toast.show(
        l10n.tr('Page load error: $e', 'Ошибка загрузки страницы: $e'),
        isError: true,
      );
    }
  }

  Future<void> _openAlbum(BrowseEntity album) async {
    final gen = ++_albumGen;
    setState(() {
      _openedAlbum = album;
      _albumTrackPages = const [];
      _albumPageIdx = 0;
      _albumContinuation = null;
      _albumLoading = true;
      _albumError = null;
    });
    try {
      final page = await widget.innertube.browseCollectionPage(
        album.browseId,
        fallbackArtist: _profile?.name ?? widget.artistName,
        fallbackThumbnail: album.thumbnailUrl,
      );
      if (!mounted || gen != _albumGen) return;
      setState(() {
        _albumTrackPages = page.items.isEmpty ? const [] : [page.items];
        _albumContinuation = page.continuation;
        _albumLoading = false;
      });
      _jumpTop();
    } catch (e) {
      if (!mounted || gen != _albumGen) return;
      setState(() {
        _albumError = e.toString();
        _albumLoading = false;
      });
    }
  }

  Future<void> _loadNextAlbumPage() async {
    final album = _openedAlbum;
    final token0 = _albumContinuation;
    if (album == null || _loadingMoreTracks || token0 == null || token0.isEmpty) return;
    final gen = _albumGen;
    setState(() => _loadingMoreTracks = true);
    try {
      final seen = <String>{
        for (final p in _albumTrackPages)
          for (final t in p) t.id,
      };
      String? token = token0;
      var fresh = <TrackItem>[];
      for (var hop = 0; hop < 2 && token != null && token.isNotEmpty; hop++) {
        final page = await widget.innertube.browseCollectionPage(
          album.browseId,
          continuation: token,
          fallbackArtist: _profile?.name ?? widget.artistName,
          fallbackThumbnail: album.thumbnailUrl,
        );
        fresh = page.items.where((t) => seen.add(t.id)).toList();
        token = page.continuation;
        if (fresh.isNotEmpty) break;
      }
      if (!mounted || gen != _albumGen) return;
      setState(() {
        if (fresh.isNotEmpty) {
          _albumTrackPages = [..._albumTrackPages, fresh];
          _albumPageIdx = _albumTrackPages.length - 1;
          _albumContinuation = token;
        } else {
          _albumContinuation = null;
        }
        _loadingMoreTracks = false;
      });
      _jumpTop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMoreTracks = false);
      widget.toast.show(
        l10n.tr('Page load error: $e', 'Ошибка загрузки страницы: $e'),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final displayName = _profile?.name.isNotEmpty == true ? _profile!.name : widget.artistName;
    final displayThumb =
        _profile?.thumbnailUrl.isNotEmpty == true ? _profile!.thumbnailUrl : widget.thumbnailUrl;
    final allTracks = <TrackItem>[for (final p in _trackPages) ...p];

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: StreamBuilder<List<Song>>(
          stream: widget.db.watchFavorites(),
          initialData: const [],
          builder: (context, favSnap) {
            final favorites = favSnap.data ?? const [];
            return ListenableBuilder(
              listenable: widget.player,
              builder: (context, _) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeroHeader(
                      isDesktop: isDesktop,
                      name: displayName,
                      subtitle: _profile?.subtitle ?? '',
                      thumb: displayThumb,
                      hasBio: _profile?.description.isNotEmpty == true,
                      allTracks: allTracks,
                    ),
                    AnimatedSize(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: (_showBio && (_profile?.description.isNotEmpty == true))
                          ? Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 1120),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(kGutterMd),
                                  color: colors.surfaceVariant,
                                  child: Text(
                                    _profile!.description,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.onSurface,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox(width: double.infinity, height: 0),
                    ),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isDesktop ? kGutterLg : kGutterMd,
                              kGutterSm,
                              isDesktop ? kGutterLg : kGutterMd,
                              0,
                            ),
                            child: _loading
                                ? MetroSkeletonList(colors: colors, count: 7)
                                : _error != null
                                    ? _buildErrorBox(_error!, _loadProfile)
                                    : Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          if (_openedAlbum == null) ...[
                                            _buildTabs(),
                                            const SizedBox(height: kGutterSm),
                                          ],
                                          Expanded(
                                            child: _openedAlbum != null
                                                ? _buildAlbumDetail(_openedAlbum!, favorites)
                                                : switch (_tab) {
                                                    _ArtistTab.tracks =>
                                                      _buildTracksTab(favorites),
                                                    _ArtistTab.albums =>
                                                      _buildAlbumsTab(isDesktop),
                                                    _ArtistTab.related =>
                                                      _buildRelatedTab(isDesktop),
                                                  },
                                          ),
                                        ],
                                      ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeroHeader({
    required bool isDesktop,
    required String name,
    required String subtitle,
    required String thumb,
    required bool hasBio,
    required List<TrackItem> allTracks,
  }) {
    final coverSize = isDesktop ? 88.0 : 64.0;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border(bottom: BorderSide(color: colors.outline, width: 1)),
      ),
      child: Stack(
        children: [
          if (thumb.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: 0.22,
                child: Image.network(
                  thumb,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          Positioned.fill(
            child: Container(color: colors.surface.withValues(alpha: 0.78)),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? kGutterLg : kGutterMd,
                  vertical: kGutterMd,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: l10n.tr('Back', 'Назад'),
                      icon: Icon(Icons.arrow_back, color: colors.onSurface),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 6),
                    MetroCoverArt(url: thumb, colors: colors, size: coverSize),
                    const SizedBox(width: kGutterMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isDesktop ? 28 : 20,
                              fontWeight: FontWeight.w300,
                              color: colors.onSurface,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
                            ),
                          ],
                          const SizedBox(height: kGutterSm),
                          Wrap(
                            spacing: kGutterXs,
                            runSpacing: kGutterXs,
                            children: [
                              MetroTile(
                                width: 34,
                                height: 34,
                                color: colors.primary,
                                hoverColor: colors.surfaceHover,
                                tooltip: l10n.tr('Play', 'Играть'),
                                onTap: allTracks.isEmpty
                                    ? null
                                    : () => widget.player.playQueue(allTracks, 0),
                                child: Center(
                                  child: Transform.translate(
                                    offset: const Offset(1, 0),
                                    child: Icon(Icons.play_arrow, size: 18, color: colors.onPrimary),
                                  ),
                                ),
                              ),
                              StreamBuilder<bool>(
                                stream: widget.db.watchIsSubscribed(
                                  browseId: _profile?.browseId ?? widget.artistId,
                                  name: name,
                                ),
                                initialData: false,
                                builder: (context, subSnap) {
                                  final isSub = subSnap.data ?? false;
                                  final activeId = _profile?.browseId ?? widget.artistId;
                                  return MetroTile(
                                    width: 34,
                                    height: 34,
                                    color: isSub ? colors.surfaceVariant : colors.surface,
                                    hoverColor: colors.surfaceHover,
                                    border: Border.all(
                                      color: isSub ? colors.success : colors.primary,
                                      width: 1,
                                    ),
                                    tooltip: isSub
                                        ? l10n.tr('Subscribed (tap to unsubscribe)', 'Вы подписаны (нажмите, чтобы отписаться)')
                                        : l10n.tr('Subscribe', 'Подписаться'),
                                    onTap: () => _toggleSubscribe(name, activeId, subtitle, thumb),
                                    child: Center(
                                      child: MetroIconSwap(
                                        icon: isSub ? Icons.how_to_reg : Icons.person_add_outlined,
                                        size: 16,
                                        color: isSub ? colors.success : colors.primary,
                                      ),
                                    ),
                                  );
                                },
                              ),
                              MetroTile(
                                width: 34,
                                height: 34,
                                color: colors.surface,
                                hoverColor: colors.surfaceHover,
                                border: Border.all(color: colors.outline, width: 1),
                                tooltip: l10n.tr('Shuffle', 'Перемешать'),
                                onTap: allTracks.isEmpty
                                    ? null
                                    : () {
                                        final shuffled = List<TrackItem>.from(allTracks)..shuffle();
                                        widget.player.playQueue(shuffled, 0);
                                      },
                                child: Icon(Icons.shuffle, size: 16, color: colors.onSurface),
                              ),
                              MetroTile(
                                width: 34,
                                height: 34,
                                color: colors.surface,
                                hoverColor: colors.surfaceHover,
                                border: Border.all(color: colors.outline, width: 1),
                                tooltip: l10n.tr('Artist wave', 'Волна по артисту'),
                                onTap: allTracks.isEmpty
                                    ? null
                                    : () => widget.onStartWave(allTracks.first),
                                child: Icon(Icons.waves, size: 16, color: colors.primary),
                              ),
                              if (hasBio)
                                MetroTile(
                                  width: 34,
                                  height: 34,
                                  color: _showBio ? colors.primary : colors.surface,
                                  hoverColor: colors.surfaceHover,
                                  border: Border.all(
                                    color: _showBio ? colors.primary : colors.outline,
                                    width: 1,
                                  ),
                                  tooltip: l10n.tr('About artist', 'Об артисте'),
                                  onTap: () => setState(() => _showBio = !_showBio),
                                  child: Icon(
                                    Icons.info_outline,
                                    size: 16,
                                    color: _showBio ? colors.onPrimary : colors.onSurface,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    final profile = _profile;
    final tabs = <(_ArtistTab, String, IconData)>[
      (_ArtistTab.tracks, l10n.tr('Tracks', 'Треки'), Icons.music_note_outlined),
      if (profile != null && profile.albums.isNotEmpty)
        (_ArtistTab.albums, '${l10n.tr("Albums", "Альбомы")} (${profile.albums.length})', Icons.album_outlined),
      if (profile != null && profile.relatedArtists.isNotEmpty)
        (_ArtistTab.related, '${l10n.tr("Related", "Похожие")} (${profile.relatedArtists.length})', Icons.people_outline),
    ];

    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
        itemBuilder: (_, i) {
          final (tab, label, icon) = tabs[i];
          final active = tab == _tab;
          return MetroTile(
            height: 34,
            color: active ? colors.primary : colors.surfaceVariant,
            hoverColor: active ? colors.primary : colors.surfaceHover,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onTap: () => setState(() => _tab = tab),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: active ? colors.onPrimary : colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  label,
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

  Widget _buildTracksTab(List<Song> favorites) {
    if (_trackPages.isEmpty) {
      return Center(child: Icon(Icons.music_off_outlined, size: 48, color: colors.outline));
    }
    final safePage = _trackPageIdx.clamp(0, _trackPages.length - 1);
    final tracks = _trackPages[safePage];
    final allTracks = <TrackItem>[for (final p in _trackPages) ...p];
    int offset = 0;
    for (var i = 0; i < safePage; i++) {
      offset += _trackPages[i].length;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.separated(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
            itemBuilder: (_, idx) => _trackRow(
              tracks[idx],
              favorites: favorites,
              onPlay: () => widget.player.playQueue(allTracks, offset + idx),
            ),
          ),
        ),
        MetroPager(
          colors: colors,
          currentPage: safePage,
          totalPages: _trackPages.length,
          hasMoreRemote: _trackContinuation != null && _trackContinuation!.isNotEmpty,
          isLoading: _loadingMoreTracks,
          onPageChanged: (p) {
            setState(() => _trackPageIdx = p);
            _jumpTop();
          },
          onLoadMore: _loadNextTrackPage,
        ),
      ],
    );
  }

  Widget _buildAlbumsTab(bool isDesktop) {
    final albums = _profile?.albums ?? const [];
    if (albums.isEmpty) {
      return Center(child: Icon(Icons.album_outlined, size: 48, color: colors.outline));
    }
    const pageSize = 16;
    final totalPages = math.max(1, (albums.length / pageSize).ceil());
    final safePage = _albumsPage.clamp(0, totalPages - 1);
    final start = safePage * pageSize;
    final end = math.min(start + pageSize, albums.length);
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
              childAspectRatio: 0.9,
            ),
            itemCount: pageItems.length,
            itemBuilder: (_, idx) {
              final a = pageItems[idx];
              return MetroTile(
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: () => _openAlbum(a),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: MetroCoverArt(url: a.thumbnailUrl, colors: colors)),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.title,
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
                              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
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
            setState(() => _albumsPage = p);
            _jumpTop();
          },
        ),
      ],
    );
  }

  Widget _buildRelatedTab(bool isDesktop) {
    final related = _profile?.relatedArtists ?? const [];
    if (related.isEmpty) {
      return Center(child: Icon(Icons.people_outline, size: 48, color: colors.outline));
    }
    const pageSize = 16;
    final totalPages = math.max(1, (related.length / pageSize).ceil());
    final safePage = _relatedPage.clamp(0, totalPages - 1);
    final start = safePage * pageSize;
    final end = math.min(start + pageSize, related.length);
    final pageItems = related.sublist(start, end);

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
              childAspectRatio: 0.9,
            ),
            itemCount: pageItems.length,
            itemBuilder: (_, idx) {
              final rel = pageItems[idx];
              return MetroTile(
                color: colors.surfaceVariant,
                hoverColor: colors.surfaceHover,
                onTap: () => widget.onOpenArtist(
                  rel.title,
                  artistId: rel.browseId,
                  thumbnailUrl: rel.thumbnailUrl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: MetroCoverArt(url: rel.thumbnailUrl, colors: colors)),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rel.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          if (rel.subtitle.isNotEmpty)
                            Text(
                              rel.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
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
            setState(() => _relatedPage = p);
            _jumpTop();
          },
        ),
      ],
    );
  }

  Widget _buildAlbumDetail(BrowseEntity album, List<Song> favorites) {
    final hasPages = _albumTrackPages.isNotEmpty;
    final safePage = hasPages ? _albumPageIdx.clamp(0, _albumTrackPages.length - 1) : 0;
    final tracks = hasPages ? _albumTrackPages[safePage] : const <TrackItem>[];
    final allTracks = <TrackItem>[for (final p in _albumTrackPages) ...p];
    int offset = 0;
    for (var i = 0; i < safePage; i++) {
      offset += _albumTrackPages[i].length;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          color: colors.surfaceVariant,
          child: Row(
            children: [
              IconButton(
                tooltip: l10n.tr('Back to albums', 'К альбомам'),
                icon: Icon(Icons.arrow_back, color: colors.onSurface),
                onPressed: () {
                  _albumGen++;
                  setState(() {
                    _openedAlbum = null;
                    _albumTrackPages = const [];
                    _albumPageIdx = 0;
                    _albumContinuation = null;
                    _albumError = null;
                  });
                },
              ),
              MetroCoverArt(url: album.thumbnailUrl, colors: colors, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      album.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    if (album.subtitle.isNotEmpty)
                      Text(
                        album.subtitle,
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
                onPressed: allTracks.isEmpty
                    ? null
                    : () {
                        final shuffled = List<TrackItem>.from(allTracks)..shuffle();
                        widget.player.playQueue(shuffled, 0);
                      },
              ),
              IconButton(
                tooltip: l10n.tr('Play all', 'Играть всё'),
                icon: Icon(Icons.play_arrow, size: 24, color: colors.primary),
                onPressed: allTracks.isEmpty ? null : () => widget.player.playQueue(allTracks, 0),
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterXs),
        Expanded(
          child: _albumLoading
              ? MetroSkeletonList(colors: colors, count: 6)
              : _albumError != null
                  ? _buildErrorBox(_albumError!, () => _openAlbum(album))
                  : tracks.isEmpty
                      ? Center(
                          child: Icon(Icons.music_off_outlined, size: 42, color: colors.outline),
                        )
                      : ListView.separated(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.only(bottom: 12),
                          itemCount: tracks.length,
                          separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
                          itemBuilder: (_, idx) => _trackRow(
                            tracks[idx],
                            favorites: favorites,
                            onPlay: () => widget.player.playQueue(allTracks, offset + idx),
                          ),
                        ),
        ),
        if (hasPages && !_albumLoading && _albumError == null)
          MetroPager(
            colors: colors,
            currentPage: safePage,
            totalPages: _albumTrackPages.length,
            hasMoreRemote: _albumContinuation != null && _albumContinuation!.isNotEmpty,
            isLoading: _loadingMoreTracks,
            onPageChanged: (p) {
              setState(() => _albumPageIdx = p);
              _jumpTop();
            },
            onLoadMore: _loadNextAlbumPage,
          ),
      ],
    );
  }

  Widget _trackRow(
    TrackItem tr, {
    required List<Song> favorites,
    required VoidCallback onPlay,
  }) {
    final isCurrent = tr.id == widget.player.state.currentTrack?.id;
    final liked = favorites.any((s) => s.id == tr.id);
    return MetroTile(
      height: 58,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      border: isCurrent ? Border.all(color: colors.primary, width: 1) : null,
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
              onPressed: () {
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
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: kGutterSm),
                          MetroTile(
                            height: 44,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              showEqualizerSheet(
                                context: context,
                                colors: colors,
                                player: widget.player,
                                targetTrack: tr,
                              );
                            },
                            child: Row(
                              children: [
                                Icon(Icons.equalizer, size: 18, color: colors.onSurface),
                                const SizedBox(width: kGutterSm),
                                Text(
                                  l10n.tr('Track equalizer', 'Эквалайзер трека'),
                                  style: TextStyle(fontSize: 14, color: colors.onSurface),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: kGutterXs),
                          MetroTile(
                            height: 44,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              widget.player.insertNext(tr);
                              widget.toast.show(
                                l10n.tr('Queued next: ${tr.title}', 'Добавлено далее: ${tr.title}'),
                              );
                            },
                            child: Row(
                              children: [
                                Icon(Icons.queue_play_next, size: 18, color: colors.onSurface),
                                const SizedBox(width: kGutterSm),
                                Text(
                                  l10n.tr('Next in queue', 'Далее в очередь'),
                                  style: TextStyle(fontSize: 14, color: colors.onSurface),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: kGutterXs),
                          MetroTile(
                            height: 44,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              widget.onAddTrackToPlaylist(tr);
                            },
                            child: Row(
                              children: [
                                Icon(Icons.playlist_add, size: 18, color: colors.onSurface),
                                const SizedBox(width: kGutterSm),
                                Text(
                                  l10n.tr('Add to playlist', 'В плейлист'),
                                  style: TextStyle(fontSize: 14, color: colors.onSurface),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildErrorBox(String message, VoidCallback onRetry) {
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
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.onSurface),
              ),
            ),
            IconButton(
              tooltip: l10n.tr('Retry', 'Повторить'),
              icon: Icon(Icons.refresh, color: colors.primary),
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
