import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:path_provider/path_provider.dart';

import 'core/config_store.dart';
import 'core/db/app_database.dart';
import 'core/l10n/app_strings.dart';
import 'core/log_buffer.dart';
import 'data/auth/youtube_auth_service.dart';
import 'data/cache/range_cache_server.dart';
import 'data/innertube/auth_config.dart';
import 'data/innertube/innertube_client.dart';
import 'data/local/local_library_scanner.dart';
import 'data/stream/stream_resolver.dart';
import 'data/sync/lan_sync_service.dart';
import 'player/platform_media_bridge.dart';
import 'player/player_controller.dart';
import 'ui/screens/library_screen.dart';
import 'ui/screens/artist_profile_screen.dart';
import 'ui/screens/settings_screen.dart';
import 'ui/screens/wave_player_screen.dart';
import 'ui/theme/dynamic_accent.dart';
import 'ui/theme/metro_theme.dart';
import 'ui/widgets/bottom_nav_slider.dart';
import 'ui/widgets/equalizer_sheet.dart';
import 'ui/widgets/metro_toast.dart';
import 'ui/widgets/playlist_picker_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final isMobile = Platform.isAndroid || Platform.isIOS;
  PaintingBinding.instance.imageCache
    ..maximumSize = isMobile ? 80 : 150
    ..maximumSizeBytes = (isMobile ? 24 : 48) * 1024 * 1024;
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final cacheDir = await getApplicationCacheDirectory();

  final logs = LogBuffer();
  final configStore = await ConfigStore.open(supportDir.path);
  final db = AppDatabase();
  final innertube = InnertubeClient();
  await _applyNetworkConfig(logs, innertube, configStore.config);

  final resolver = StreamResolver(
    innertube: innertube,
    logs: logs,
    cacheDir: cacheDir.path,
    qualityProvider: () => StreamQuality.fromString(configStore.config.audioQuality),
  );
  final cacheServer = RangeCacheServer(
    cacheDir: cacheDir.path,
    resolver: resolver,
    maxBytes: configStore.config.audioCacheMaxBytes,
    logs: logs,
  );
  resolver.autoTierProvider = () => cacheServer.autoSelectedTier;
  await cacheServer.start();
  resolver.warmup();

  final scanner = LocalLibraryScanner(db: db, logs: logs);
  scanner.watchFolders(configStore.config.localFolders);

  final player = PlayerController(
    db: db,
    cacheServer: cacheServer,
    configStore: configStore,
    logs: logs,
    innertube: innertube,
  );
  if (configStore.config.restoreQueueOnStart) {
    await player.restoreQueue();
  }

  final bridge = PlatformMediaBridge(controller: player, logs: logs);
  await bridge.init();

  final lanSync = LanSyncService(
    db: db,
    configStore: configStore,
    player: player,
    logs: logs,
  );
  await lanSync.ensureIdentity();
  if (configStore.config.lanSyncEnabled) {
    try {
      await lanSync.start();
    } catch (e) {
      logs.warn('LAN sync start failed: $e');
    }
  }

  runApp(
    ProviderScope(
      child: BPMineApp(
        logs: logs,
        configStore: configStore,
        db: db,
        innertube: innertube,
        resolver: resolver,
        cacheServer: cacheServer,
        scanner: scanner,
        player: player,
        authService: YoutubeAuthService(logs: logs),
        lanSync: lanSync,
      ),
    ),
  );
}

Future<void> _applyNetworkConfig(
  LogBuffer logs,
  InnertubeClient innertube,
  AppConfig cfg,
) async {
  if (cfg.youtubeCookiesPath.isNotEmpty) {
    try {
      final auth = await AuthConfig.loadCookiesFile(cfg.youtubeCookiesPath);
      innertube.setAuth(auth);
      logs.info('loaded cookies.txt (hasSAPISID=${auth.sapisid.isNotEmpty})');
    } catch (e) {
      logs.warn('failed to load cookies.txt: $e');
    }
  } else if (cfg.youtubeCookieHeader.isNotEmpty) {
    final auth = AuthConfig.parseCookieHeader(cfg.youtubeCookieHeader);
    innertube.setAuth(auth);
    logs.info('loaded saved cookie header (hasSAPISID=${auth.sapisid.isNotEmpty})');
  } else {
    innertube.setAuth(const AuthConfig());
  }
  innertube.setProxy(cfg.proxyUrl);
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}

class BPMineApp extends StatefulWidget {
  const BPMineApp({
    super.key,
    required this.logs,
    required this.configStore,
    required this.db,
    required this.innertube,
    required this.resolver,
    required this.cacheServer,
    required this.scanner,
    required this.player,
    required this.authService,
    required this.lanSync,
  });

  final LogBuffer logs;
  final ConfigStore configStore;
  final AppDatabase db;
  final InnertubeClient innertube;
  final StreamResolver resolver;
  final RangeCacheServer cacheServer;
  final LocalLibraryScanner scanner;
  final PlayerController player;
  final YoutubeAuthService authService;
  final LanSyncService lanSync;

  @override
  State<BPMineApp> createState() => _BPMineAppState();
}

class _BPMineAppState extends State<BPMineApp> with WidgetsBindingObserver {
  final _pageController = PageController();
  final _toastController = MetroToastController();
  final _accentExtractor = DynamicAccentExtractor();
  final _navKey = GlobalKey<NavigatorState>();
  final _rootFocus = FocusNode();
  final _searchFocus = FocusNode();

  late final Stream<List<Song>> _allSongsStream;
  late final Stream<List<Song>> _favoritesStream;
  late final Stream<List<Playlist>> _playlistsStream;
  late final Stream<List<SubscribedArtist>> _subscribedArtistsStream;

  int _pageIndex = 0;
  bool _isBackgrounded = false;
  Color? _dynamicAccent;
  String? _lastAccentUrl;
  bool? _lastAccentDark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _allSongsStream = widget.db.watchAllSongs();
    _favoritesStream = widget.db.watchFavorites();
    _playlistsStream = widget.db.watchPlaylists();
    _subscribedArtistsStream = widget.db.watchSubscribedArtists();
    widget.player.addListener(_onPlayerChanged);
    widget.player.onSleepTimerExpired = () {
      _toastController.show(tr('Sleep timer: paused', 'Таймер сна: пауза'));
    };
    _updateDynamicAccent();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.player.onSleepTimerExpired = null;
    widget.player.removeListener(_onPlayerChanged);
    widget.lanSync.stop();
    _pageController.dispose();
    _toastController.dispose();
    _rootFocus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bg = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (bg != _isBackgrounded) {
      setState(() => _isBackgrounded = bg);
      widget.player.setUiSuspended(bg);
      unawaited(widget.lanSync.setAppBackgrounded(bg));
      if (bg) {
        widget.cacheServer.trimMemory();
        PaintingBinding.instance.imageCache.clearLiveImages();
        widget.resolver.releaseIdleResources();
      }
    }
  }

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    widget.cacheServer.trimMemory();
    widget.resolver.releaseIdleResources();
    _accentExtractor.clear();
  }

  void _onPlayerChanged() {
    _updateDynamicAccent();
  }

  void _goToPage(int index) {
    final target = index.clamp(0, 2);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    if (_pageIndex != target) {
      setState(() => _pageIndex = target);
    }
  }

  Future<void> _updateDynamicAccent() async {
    final cfg = widget.configStore.config;
    if (!cfg.useDynamicAccent) {
      if (_dynamicAccent != null && mounted) {
        setState(() => _dynamicAccent = null);
      }
      return;
    }
    final url = widget.player.state.currentTrack?.thumbnailUrl ?? '';
    if (url == _lastAccentUrl && cfg.isDark == _lastAccentDark) return;
    _lastAccentUrl = url;
    _lastAccentDark = cfg.isDark;
    if (url.isEmpty) {
      if (_dynamicAccent != null && mounted) {
        setState(() => _dynamicAccent = null);
      }
      return;
    }
    final extracted = await _accentExtractor.extractFromUrl(url, isDark: cfg.isDark);
    if (mounted && _lastAccentUrl == url) {
      setState(() => _dynamicAccent = extracted);
    }
  }

  MetroColors _activeColors() {
    final cfg = widget.configStore.config;
    final base = cfg.isDark ? MetroColors.dark : MetroColors.light;
    if (cfg.useDynamicAccent && _dynamicAccent != null) {
      return base.withAccent(_dynamicAccent!);
    }
    if (!cfg.useDynamicAccent) {
      return base.withAccent(Color(cfg.accentColor));
    }
    return base;
  }

  void _syncSystemBars(MetroColors colors) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness: colors.isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness: colors.isDark ? Brightness.light : Brightness.dark,
      ),
    );
  }

  bool _isTyping() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return false;
    bool typing = false;
    focus.context!.visitAncestorElements((el) {
      if (el.widget is EditableText) {
        typing = true;
        return false;
      }
      return true;
    });
    return focus.context!.widget is EditableText || typing;
  }

  KeyEventResult _handleGlobalKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    if (isCtrl && key == LogicalKeyboardKey.keyF) {
      _goToPage(0);
      Future.microtask(() => _searchFocus.requestFocus());
      return KeyEventResult.handled;
    }

    if (_isTyping()) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.space) {
      widget.player.togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (isShift) {
        widget.player.next();
      } else {
        widget.player.seekRelative(Duration(seconds: widget.configStore.config.seekStepSeconds));
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (isShift) {
        widget.player.previous();
      } else {
        widget.player.seekRelative(Duration(seconds: -widget.configStore.config.seekStepSeconds));
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.player.setVolume((widget.player.state.volume + 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      widget.player.setVolume((widget.player.state.volume - 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      widget.player.toggleMute();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyL) {
      final curId = widget.player.state.currentTrack?.id;
      if (curId != null) widget.db.toggleLiked(curId);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      final navCtx = _navKey.currentContext;
      if (navCtx != null) {
        showEqualizerSheet(
          context: navCtx,
          colors: _activeColors(),
          player: widget.player,
          targetTrack: widget.player.state.currentTrack,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit1) {
      _goToPage(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit2) {
      _goToPage(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit3) {
      _goToPage(2);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pickAndAddTrack(
    MetroColors colors,
    List<Playlist> playlists,
    TrackItem track,
  ) async {
    final navCtx = _navKey.currentContext;
    if (navCtx == null) return;
    final plId = await showMetroPlaylistPicker(
      context: navCtx,
      colors: colors,
      playlists: playlists,
      onCreatePlaylist: widget.db.createPlaylist,
    );
    if (plId != null) {
      await widget.db.addTracksToPlaylist(plId, [track]);
      _toastController.show(tr('Added: ${track.title}', 'Добавлено: ${track.title}'));
    }
  }

  Future<void> _pickAndAddSong(
    MetroColors colors,
    List<Playlist> playlists,
    Song song,
  ) async {
    final navCtx = _navKey.currentContext;
    if (navCtx == null) return;
    final plId = await showMetroPlaylistPicker(
      context: navCtx,
      colors: colors,
      playlists: playlists,
      onCreatePlaylist: widget.db.createPlaylist,
    );
    if (plId != null) {
      await widget.db.addSongToPlaylist(plId, song);
      _toastController.show(tr('Added: ${song.title}', 'Добавлено: ${song.title}'));
    }
  }

  Future<void> _startWave(TrackItem? seed, List<Song> allSongs) async {
    TrackItem? chosen = seed;
    if (chosen == null && allSongs.isNotEmpty) {
      final s = allSongs.first;
      chosen = TrackItem(
        id: s.id,
        title: s.title,
        artists: s.artistsText,
        durationMs: s.durationMs,
        thumbnailUrl: s.thumbnailUrl,
        isLocal: s.isLocal,
        localPath: s.localPath,
      );
    }
    if (chosen == null) {
      _searchFocus.requestFocus();
      return;
    }
    if (chosen.isLocal) {
      final queue = allSongs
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
      await widget.player.playQueue(queue, 0);
      return;
    }
    try {
      final added = await widget.player.startRadio(chosen, widget.innertube);
      if (added > 0) {
        _toastController.show(tr('Wave: +$added', 'Волна: +$added'));
      } else {
        await widget.player.playQueue([chosen], 0);
      }
    } catch (e) {
      _toastController.show(tr('Wave error: $e', 'Ошибка волны: $e'), isError: true);
    }
  }

  void _openArtistProfile(
    MetroColors colors,
    List<Song> allSongs,
    List<Playlist> playlists,
    String artistName, {
    String artistId = '',
    String thumbnailUrl = '',
  }) {
    final clean = artistName.trim();
    if (clean.isEmpty) return;
    final nav = _navKey.currentState;
    if (nav == null) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    nav.push(
      PageRouteBuilder<void>(
        transitionDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
        reverseTransitionDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
        pageBuilder: (_, _, _) => ArtistProfileScreen(
          colors: colors,
          player: widget.player,
          db: widget.db,
          innertube: widget.innertube,
          artistName: clean,
          artistId: artistId,
          thumbnailUrl: thumbnailUrl,
          onToggleLike: (tr) async {
            await widget.db.upsertSong(
              SongsCompanion.insert(
                id: tr.id,
                title: tr.title,
                artistsText: Value(tr.artists),
                durationMs: Value(tr.durationMs),
                thumbnailUrl: Value(tr.thumbnailUrl),
                isLocal: Value(tr.isLocal),
                localPath: Value(tr.localPath),
                createdAt: DateTime.now().millisecondsSinceEpoch,
              ),
            );
            await widget.db.toggleLiked(tr.id);
          },
          onAddTrackToPlaylist: (tr) => _pickAndAddTrack(colors, playlists, tr),
          onStartWave: (seed) => _startWave(seed, allSongs),
          onOpenArtist: (name, {artistId = '', thumbnailUrl = ''}) => _openArtistProfile(
            colors,
            allSongs,
            playlists,
            name,
            artistId: artistId,
            thumbnailUrl: thumbnailUrl,
          ),
          toast: _toastController,
        ),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.03, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _restoreSong(Song s) async {
    await widget.db.upsertSong(
      SongsCompanion.insert(
        id: s.id,
        title: s.title,
        artistsText: Value(s.artistsText),
        durationMs: Value(s.durationMs),
        thumbnailUrl: Value(s.thumbnailUrl),
        likedAt: Value(s.likedAt),
        totalPlayTimeMs: Value(s.totalPlayTimeMs),
        explicit: Value(s.explicit),
        isLocal: Value(s.isLocal),
        localPath: Value(s.localPath),
        createdAt: s.createdAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.configStore,
      builder: (context, _) {
        final colors = _activeColors();
        _syncSystemBars(colors);

        return MaterialApp(
          navigatorKey: _navKey,
          title: 'BPMine',
          locale: Locale(widget.configStore.config.locale),
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _AppScrollBehavior(),
          theme: buildMetroThemeData(colors),
          builder: (ctx, child) {
            final mq = MediaQuery.of(ctx);
            final disable = mq.disableAnimations || !widget.configStore.config.animationsEnabled;
            return MediaQuery(
              data: mq.copyWith(disableAnimations: disable),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: TickerMode(
            enabled: !_isBackgrounded,
            child: Focus(
              focusNode: _rootFocus,
              autofocus: true,
              onKeyEvent: _handleGlobalKey,
              child: MetroToastHost(
                controller: _toastController,
                colors: colors,
                child: Scaffold(
                  backgroundColor: colors.surface,
                  body: StreamBuilder<List<Song>>(
                    stream: _allSongsStream,
                    initialData: const [],
                    builder: (context, songsSnap) {
                      final allSongs = songsSnap.data ?? const [];
                      return StreamBuilder<List<Song>>(
                        stream: _favoritesStream,
                        initialData: const [],
                        builder: (context, favsSnap) {
                          final favs = favsSnap.data ?? const [];
                          return StreamBuilder<List<Playlist>>(
                            stream: _playlistsStream,
                            initialData: const [],
                            builder: (context, plSnap) {
                            final playlists = plSnap.data ?? const [];
                            return StreamBuilder<List<SubscribedArtist>>(
                              stream: _subscribedArtistsStream,
                              initialData: const [],
                              builder: (context, subSnap) {
                                final subscribedArtists = subSnap.data ?? const [];
                                return Column(
                              children: [
                                Expanded(
                                  child: SafeArea(
                                    bottom: false,
                                    child: PageView(
                                      controller: _pageController,
                                      onPageChanged: (idx) => setState(() => _pageIndex = idx),
                                      children: [
                                        WavePlayerScreen(
                                          colors: colors,
                                          player: widget.player,
                                          db: widget.db,
                                          innertube: widget.innertube,
                                          allSongs: allSongs,
                                          favorites: favs,
                                          searchFocusNode: _searchFocus,
                                          onToggleLike: (tr) async {
                                            await widget.db.upsertSong(
                                              SongsCompanion.insert(
                                                id: tr.id,
                                                title: tr.title,
                                                artistsText: Value(tr.artists),
                                                durationMs: Value(tr.durationMs),
                                                thumbnailUrl: Value(tr.thumbnailUrl),
                                                isLocal: Value(tr.isLocal),
                                                localPath: Value(tr.localPath),
                                                createdAt: DateTime.now().millisecondsSinceEpoch,
                                              ),
                                            );
                                            await widget.db.toggleLiked(tr.id);
                                          },
                                          onAddTrackToPlaylist: (tr) =>
                                              _pickAndAddTrack(colors, playlists, tr),
                                          onStartWave: (seed) => _startWave(seed, allSongs),
                                          showVisualizer: widget.configStore.config.showVisualizer,
                                          onOpenArtist: (name, {artistId = '', thumbnailUrl = ''}) =>
                                              _openArtistProfile(
                                            colors,
                                            allSongs,
                                            playlists,
                                            name,
                                            artistId: artistId,
                                            thumbnailUrl: thumbnailUrl,
                                          ),
                                          toast: _toastController,
                                        ),
                                        LibraryScreen(
                                          colors: colors,
                                          player: widget.player,
                                          db: widget.db,
                                          innertube: widget.innertube,
                                          allSongs: allSongs,
                                          favorites: favs,
                                          playlists: playlists,
                                          subscribedArtists: subscribedArtists,
                                          onToggleLike: widget.db.toggleLiked,
                                          onToggleTrackLike: (tr) async {
                                            await widget.db.upsertSong(
                                              SongsCompanion.insert(
                                                id: tr.id,
                                                title: tr.title,
                                                artistsText: Value(tr.artists),
                                                durationMs: Value(tr.durationMs),
                                                thumbnailUrl: Value(tr.thumbnailUrl),
                                                isLocal: Value(tr.isLocal),
                                                localPath: Value(tr.localPath),
                                                createdAt: DateTime.now().millisecondsSinceEpoch,
                                              ),
                                            );
                                            await widget.db.toggleLiked(tr.id);
                                          },
                                          onDeleteSong: widget.db.deleteSongById,
                                          onRestoreSong: _restoreSong,
                                          onAddToPlaylist: (song) =>
                                              _pickAndAddSong(colors, playlists, song),
                                          onAddTrackToPlaylist: (tr) =>
                                              _pickAndAddTrack(colors, playlists, tr),
                                          onCreatePlaylist: widget.db.createPlaylist,
                                          onStartWave: (tr) => _startWave(tr, allSongs),
                                          onOpenArtist: (name,
                                                  {artistId = '', thumbnailUrl = ''}) =>
                                              _openArtistProfile(
                                            colors,
                                            allSongs,
                                            playlists,
                                            name,
                                            artistId: artistId,
                                            thumbnailUrl: thumbnailUrl,
                                          ),
                                          onOpenPlayer: () => _goToPage(0),
                                          toast: _toastController,
                                        ),
                                        SettingsScreen(
                                          colors: colors,
                                          configStore: widget.configStore,
                                          logs: widget.logs,
                                          player: widget.player,
                                          db: widget.db,
                                          innertube: widget.innertube,
                                          lanSync: widget.lanSync,
                                          proxyPort: widget.cacheServer.port,
                                          isAuthenticated: widget.innertube.auth.hasAuth,
                                          onToggleTheme: () {
                                            final next =
                                                widget.configStore.config.isDark ? 'light' : 'dark';
                                            widget.configStore
                                                .update((c) => c.copyWith(themeMode: next));
                                            _lastAccentDark = null;
                                            _updateDynamicAccent();
                                          },
                                          onSelectAccent: (c) {
                                            widget.configStore.update(
                                              (cfg) => cfg.copyWith(
                                                accentColor: c.toARGB32(),
                                                useDynamicAccent: false,
                                              ),
                                            );
                                            setState(() => _dynamicAccent = null);
                                          },
                                          onToggleDynamicAccent: () {
                                            final next =
                                                !widget.configStore.config.useDynamicAccent;
                                            widget.configStore.update(
                                              (cfg) => cfg.copyWith(useDynamicAccent: next),
                                            );
                                            _lastAccentUrl = null;
                                            _updateDynamicAccent();
                                          },
                                          onSignInYouTube: () async {
                                            final navCtx = _navKey.currentContext;
                                            if (navCtx == null) return;
                                            final header = await widget.authService.signIn(
                                              navCtx,
                                              widget.configStore.configDir,
                                            );
                                            if (header != null && header.isNotEmpty) {
                                              await widget.configStore.update(
                                                (cfg) => cfg.copyWith(youtubeCookieHeader: header),
                                              );
                                              await _applyNetworkConfig(
                                                widget.logs,
                                                widget.innertube,
                                                widget.configStore.config,
                                              );
                                              widget.resolver.clearCache();
                                              widget.resolver.warmup();
                                              _toastController.show(tr('Signed in', 'Вход выполнен'));
                                            }
                                          },
                                          onSignOutYouTube: () async {
                                            await widget.configStore.update(
                                              (cfg) => cfg.copyWith(
                                                youtubeCookieHeader: '',
                                                youtubeCookiesPath: '',
                                              ),
                                            );
                                            await _applyNetworkConfig(
                                              widget.logs,
                                              widget.innertube,
                                              widget.configStore.config,
                                            );
                                            widget.resolver.clearCache();
                                            _toastController.show(tr('Signed out', 'Выход выполнен'));
                                          },
                                          onSaveNetworkSettings: (proxy, cookiesPath) async {
                                            await widget.configStore.update(
                                              (cfg) => cfg.copyWith(
                                                proxyUrl: proxy,
                                                youtubeCookiesPath: cookiesPath,
                                              ),
                                            );
                                            await _applyNetworkConfig(
                                              widget.logs,
                                              widget.innertube,
                                              widget.configStore.config,
                                            );
                                            widget.resolver.clearCache();
                                            widget.resolver.warmup();
                                          },
                                          onScanFolder: (folder) async {
                                            final folders = List<String>.from(
                                              widget.configStore.config.localFolders,
                                            );
                                            if (!folders.contains(folder)) {
                                              folders.add(folder);
                                              await widget.configStore.update(
                                                (cfg) => cfg.copyWith(localFolders: folders),
                                              );
                                            }
                                            await widget.scanner.scanFolders([folder]);
                                            widget.scanner.watchFolders(folders);
                                          },
                                          onRemoveFolder: (folder) async {
                                            final folders = List<String>.from(
                                              widget.configStore.config.localFolders,
                                            )..remove(folder);
                                            await widget.configStore.update(
                                              (cfg) => cfg.copyWith(localFolders: folders),
                                            );
                                            widget.scanner.watchFolders(folders);
                                          },
                                          onSetCacheLimit: (bytes) async {
                                            widget.cacheServer.maxBytes = bytes;
                                            await widget.configStore.update(
                                              (cfg) => cfg.copyWith(audioCacheMaxBytes: bytes),
                                            );
                                          },
                                          onResetDefaults: () async {
                                            final keep = widget.configStore.config;
                                            widget.cacheServer.maxBytes = 2 * 1024 * 1024 * 1024;
                                            await widget.configStore.update(
                                              (_) => AppConfig(
                                                locale: keep.locale,
                                                youtubeCookieHeader: keep.youtubeCookieHeader,
                                                youtubeCookiesPath: keep.youtubeCookiesPath,
                                                proxyUrl: keep.proxyUrl,
                                                localFolders: keep.localFolders,
                                              ),
                                            );
                                            await widget.player.resetEq();
                                            await widget.player.setSpeed(1.0);
                                            await widget.player.setPreampDb(0.0);
                                            setState(() => _dynamicAccent = null);
                                          },
                                          computeCacheBytes: widget.cacheServer.computeCacheBytes,
                                          onClearCache: widget.cacheServer.clearAudioCache,
                                          toast: _toastController,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                MetroMiniPlayer(
                                  visible: _pageIndex != 0,
                                  colors: colors,
                                  player: widget.player,
                                  onOpenPlayer: () => _goToPage(0),
                                  onOpenEq: () {
                                    final navCtx = _navKey.currentContext;
                                    if (navCtx != null) {
                                      showEqualizerSheet(
                                        context: navCtx,
                                        colors: colors,
                                        player: widget.player,
                                        targetTrack: widget.player.state.currentTrack,
                                      );
                                    }
                                  },
                                ),
                                BottomNavSlider(
                                  colors: colors,
                                  pageController: _pageController,
                                  currentIndex: _pageIndex,
                                  onSelectPage: _goToPage,
                                ),
                              ],
                            );
                              },
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ),
            ),
          ),
        );
      },
    );
  }
}
