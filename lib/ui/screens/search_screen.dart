import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../compass/compass_canvas.dart';
import '../theme/metro_theme.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.innertube,
    required this.localFolders,
    required this.localCount,
    required this.favCount,
    required this.onScanFolder,
  });

  final MetroColors colors;
  final PlayerController player;
  final InnertubeClient innertube;
  final List<String> localFolders;
  final int localCount;
  final int favCount;
  final Future<void> Function(String folder) onScanFolder;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _searchCtrl = TextEditingController();
  final _folderCtrl = TextEditingController();
  List<TrackItem> _results = const [];
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _folderCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final items = await widget.innertube.searchSongs(q);
      if (mounted) {
        setState(() {
          _results = items;
          _searching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _searching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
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
                  MetroSectionHeader(
                    title: 'поиск и файлы',
                    colors: colors,
                    isDesktop: isDesktop,
                  ),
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
              const SizedBox(height: kGutterMd),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      style: TextStyle(fontSize: isDesktop ? 18 : 15, color: colors.onSurface),
                      decoration: InputDecoration(
                        hintText: 'YouTube Music, исполнитель, трек...',
                        hintStyle: TextStyle(color: colors.onSurfaceVariant),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                      onSubmitted: (_) => _runSearch(),
                    ),
                  ),
                  const SizedBox(width: kGutterXs),
                  MetroTile(
                    width: isDesktop ? 68 : 56,
                    height: isDesktop ? 56 : 52,
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    onTap: _runSearch,
                    child: Icon(Icons.search, size: 26, color: colors.onPrimary),
                  ),
                ],
              ),
              const SizedBox(height: kGutterMd),
              Expanded(
                child: isDesktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 42, child: _buildFolders(context, colors)),
                          const SizedBox(width: kGutterMd),
                          Expanded(flex: 58, child: _buildResults(context, colors)),
                        ],
                      )
                    : Column(
                        children: [
                          _folderScanRow(colors),
                          const SizedBox(height: kGutterMd),
                          Expanded(child: _buildResults(context, colors)),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFolders(BuildContext context, MetroColors colors) {
    return ListView(
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          crossAxisSpacing: kGutterXs,
          mainAxisSpacing: kGutterXs,
          childAspectRatio: 1.9,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _folderTile(
              colors,
              Icons.folder_outlined,
              'Локальные треки',
              '${widget.localCount}',
              () => context.goToPlane(CompassPlane.west),
            ),
            _folderTile(
              colors,
              Icons.favorite_outline,
              'Избранное',
              '${widget.favCount}',
              () => context.goToPlane(CompassPlane.west),
            ),
            for (final f in widget.localFolders.take(4))
              _folderTile(
                colors,
                Icons.folder_outlined,
                p.basename(f),
                'DIR',
                () => widget.onScanFolder(f),
              ),
          ],
        ),
        const SizedBox(height: kGutterMd),
        _folderScanRow(colors),
      ],
    );
  }

  Widget _folderTile(
    MetroColors colors,
    IconData icon,
    String title,
    String count,
    VoidCallback onTap,
  ) {
    return MetroTile(
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: 20, color: colors.primary),
              Text(
                count,
                style: TextStyle(
                  fontFamily: 'SourceCodePro',
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: colors.onSurface),
          ),
        ],
      ),
    );
  }

  Widget _folderScanRow(MetroColors colors) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _folderCtrl,
            style: TextStyle(fontSize: 14, color: colors.onSurface),
            decoration: InputDecoration(
              hintText: 'Локальная папка...',
              hintStyle: TextStyle(color: colors.onSurfaceVariant),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: kGutterXs),
        MetroTile(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          onTap: () {
            final f = _folderCtrl.text.trim();
            if (f.isNotEmpty) {
              _folderCtrl.clear();
              widget.onScanFolder(f);
            }
          },
          child: Center(
            child: Text(
              'СКАН',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context, MetroColors colors) {
    if (_searching) {
      return Center(
        child: CircularProgressIndicator(color: colors.primary),
      );
    }
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          style: TextStyle(color: colors.danger, fontSize: 13),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          'Введите запрос для поиска в YouTube Music.',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      );
    }
    return ListView.separated(
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
      itemBuilder: (_, idx) {
        final tr = _results[idx];
        return Container(
          color: colors.surfaceVariant,
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              MetroCoverArt(url: tr.thumbnailUrl, colors: colors, size: 52),
              const SizedBox(width: kGutterSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      tr.artists,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: kGutterSm),
              MetroTile(
                width: 40,
                height: 40,
                color: colors.surface,
                hoverColor: colors.surfaceHover,
                onTap: () => widget.player.insertNext(tr),
                child: Icon(Icons.playlist_add, size: 18, color: colors.onSurface),
              ),
              const SizedBox(width: kGutterXs),
              MetroTile(
                width: 40,
                height: 40,
                color: colors.primary,
                hoverColor: colors.surfaceHover,
                onTap: () {
                  widget.player.playQueue(_results, idx);
                  context.goToPlane(CompassPlane.center);
                },
                child: Icon(Icons.play_arrow, size: 20, color: colors.onPrimary),
              ),
            ],
          ),
        );
      },
    );
  }
}
