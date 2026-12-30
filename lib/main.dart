import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:path_provider/path_provider.dart';

import 'core/config_store.dart';
import 'core/db/app_database.dart';
import 'core/log_buffer.dart';
import 'data/auth/youtube_auth_service.dart';
import 'data/cache/range_cache_server.dart';
import 'data/innertube/auth_config.dart';
import 'data/innertube/innertube_client.dart';
import 'data/local/local_library_scanner.dart';
import 'data/stream/stream_resolver.dart';
import 'player/platform_media_bridge.dart';
import 'player/player_controller.dart';
import 'ui/compass/compass_canvas.dart';
import 'ui/screens/equalizer_screen.dart';
import 'ui/screens/library_screen.dart';
import 'ui/screens/now_playing_screen.dart';
import 'ui/screens/queue_screen.dart';
import 'ui/screens/search_screen.dart';
import 'ui/theme/metro_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final cacheDir = await getApplicationCacheDirectory();

  final logs = LogBuffer();
  final configStore = await ConfigStore.open(supportDir.path);
  final db = AppDatabase();
  final innertube = InnertubeClient();
  await _applyNetworkConfig(logs, innertube, configStore.config);

  final resolver = StreamResolver(innertube: innertube, logs: logs);
  final cacheServer = RangeCacheServer(
    cacheDir: cacheDir.path,
    resolver: resolver,
    maxBytes: configStore.config.audioCacheMaxBytes,
    logs: logs,
  );
  await cacheServer.start();
  resolver.warmup();

  final scanner = LocalLibraryScanner(db: db, logs: logs);
  scanner.watchFolders(configStore.config.localFolders);

  final player = PlayerController(
    db: db,
    cacheServer: cacheServer,
    configStore: configStore,
    logs: logs,
  );

  final bridge = PlatformMediaBridge(controller: player, logs: logs);
  await bridge.init();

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

  @override
  State<BPMineApp> createState() => _BPMineAppState();
}

class _BPMineAppState extends State<BPMineApp> {
  final _canvasController = CompassCanvasController();
  final _navKey = GlobalKey<NavigatorState>();

  MetroColors _activeColors() {
    final cfg = widget.configStore.config;
    final base = cfg.isDark ? MetroColors.dark : MetroColors.light;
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
          debugShowCheckedModeBanner: false,
          theme: buildMetroThemeData(colors),
          home: Scaffold(
            backgroundColor: colors.surface,
            body: StreamBuilder<List<Song>>(
              stream: widget.db.watchAllSongs(),
              initialData: const [],
              builder: (context, songsSnap) {
                final allSongs = songsSnap.data ?? const [];
                return StreamBuilder<List<Song>>(
                  stream: widget.db.watchFavorites(),
                  initialData: const [],
                  builder: (context, favsSnap) {
                    final favs = favsSnap.data ?? const [];
                    return StreamBuilder<List<Playlist>>(
                      stream: widget.db.watchPlaylists(),
                      initialData: const [],
                      builder: (context, plSnap) {
                        final playlists = plSnap.data ?? const [];
                        final curId = widget.player.state.currentTrack?.id;
                        final curLiked = curId != null && favs.any((s) => s.id == curId);
                        final localCount = allSongs.where((s) => s.isLocal).length;

                        return CompassCanvas(
                          controller: _canvasController,
                          backgroundColor: colors.surface,
                          center: NowPlayingScreen(
                            colors: colors,
                            player: widget.player,
                            songs: allSongs,
                            isLiked: curLiked,
                            onToggleLike: () {
                              if (curId != null) widget.db.toggleLiked(curId);
                            },
                            onToggleTheme: () {
                              final next = widget.configStore.config.isDark ? 'light' : 'dark';
                              widget.configStore.update((c) => c.copyWith(themeMode: next));
                            },
                          ),
                          north: QueueScreen(
                            colors: colors,
                            player: widget.player,
                            playlists: playlists,
                            onCreatePlaylist: (name) async {
                              await widget.db.createPlaylist(name);
                            },
                          ),
                          west: LibraryScreen(
                            colors: colors,
                            player: widget.player,
                            allSongs: allSongs,
                            favorites: favs,
                            onToggleLike: (id) async {
                              await widget.db.toggleLiked(id);
                            },
                            onDeleteSong: (id) async {
                              await widget.db.deleteSongById(id);
                            },
                          ),
                          east: EqualizerScreen(
                            colors: colors,
                            player: widget.player,
                            configStore: widget.configStore,
                            logs: widget.logs,
                            onToggleTheme: () {
                              final next = widget.configStore.config.isDark ? 'light' : 'dark';
                              widget.configStore.update((c) => c.copyWith(themeMode: next));
                            },
                            onSelectAccent: (c) {
                              widget.configStore.update(
                                (cfg) => cfg.copyWith(
                                  accentColor: c.toARGB32(),
                                  useDynamicAccent: false,
                                ),
                              );
                            },
                            onToggleDynamicAccent: () {
                              widget.configStore.update(
                                (cfg) => cfg.copyWith(useDynamicAccent: !cfg.useDynamicAccent),
                              );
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
                              }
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
                          ),
                          south: SearchScreen(
                            colors: colors,
                            player: widget.player,
                            innertube: widget.innertube,
                            localFolders: widget.configStore.config.localFolders,
                            localCount: localCount,
                            favCount: favs.length,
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
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}
