package app

import (
	"context"
	"log/slog"
	"os"
	"path/filepath"

	"bpmine/internal/audio"
	"bpmine/internal/cache"
	"bpmine/internal/config"
	"bpmine/internal/db"
	"bpmine/internal/imgcache"
	"bpmine/internal/logbuf"
	"bpmine/internal/platform"
	"bpmine/internal/player"
	"bpmine/internal/providers/innertube"
	"bpmine/internal/providers/kugou"
	"bpmine/internal/providers/lrclib"
	"bpmine/internal/providers/stream"
)

// Options configures directories and engine overrides for App initialization.
type Options struct {
	ConfigDir string
	CacheDir  string
	Engine    audio.Engine
	Platform  platform.Adapter
}

// App wires together all headless BPMine services for desktop and Android shells.
type App struct {
	Logs      *logbuf.Buffer
	Logger    *slog.Logger
	Config    *config.Store
	DB        *db.DB
	Innertube *innertube.Client
	Stream    *stream.YouTubeResolver
	LrcLib    *lrclib.Client
	KuGou     *kugou.Client
	Cache     *cache.DiskCache
	Images    *imgcache.Cache
	Player    *player.Controller
	Platform  platform.Adapter
}

// New initializes a BPMine App instance.
func New(ctx context.Context, opts Options) (*App, error) {
	logs := logbuf.NewBuffer(2000)
	logger := slog.New(logbuf.NewHandler(logs, os.Stderr, slog.LevelInfo))
	slog.SetDefault(logger)

	cfgDir := opts.ConfigDir
	if cfgDir == "" {
		var err error
		cfgDir, err = config.DefaultDir()
		if err != nil {
			return nil, err
		}
	}
	cacheDir := opts.CacheDir
	if cacheDir == "" {
		base, err := os.UserCacheDir()
		if err != nil {
			base = cfgDir
		}
		cacheDir = filepath.Join(base, "bpmine")
	}

	cfgStore, err := config.Open(cfgDir)
	if err != nil {
		return nil, err
	}
	cfg := cfgStore.Get()

	database, err := db.Open(ctx, filepath.Join(cfgDir, "bpmine.db"))
	if err != nil {
		return nil, err
	}

	it := innertube.NewClient()
	resolver := stream.NewYouTubeResolver(it, cacheDir)
	dc, err := cache.NewDiskCache(cacheDir, resolver, cfg.AudioCacheMaxBytes)
	if err != nil {
		_ = database.Close()
		return nil, err
	}
	dc.SetPaused(cfg.PauseCache)

	ic, err := imgcache.New(cacheDir)
	if err != nil {
		_ = dc.Close()
		_ = database.Close()
		return nil, err
	}

	eng := opts.Engine
	if eng == nil {
		eng = audio.NewNoopEngine()
	}

	ctrl := player.NewController(eng, database, func(_ context.Context, tr player.Track) (string, error) {
		return dc.StreamURL(tr.ID)
	})

	plat := opts.Platform
	if plat == nil {
		plat = platform.NewDefault()
	}
	_ = plat.Start(ctx, ctrl)
	ctrl.Subscribe(func(snap player.Snapshot) {
		plat.Update(snap)
	})

	cfgStore.Subscribe(func(c config.Config) {
		dc.SetMaxBytes(c.AudioCacheMaxBytes)
		dc.SetPaused(c.PauseCache)
		applyNetworkConfig(logger, it, resolver, dc, c)
	})
	applyNetworkConfig(logger, it, resolver, dc, cfg)

	logger.Info("BPMine core initialized", "configDir", cfgDir, "cacheDir", cacheDir)

	return &App{
		Logs:      logs,
		Logger:    logger,
		Config:    cfgStore,
		DB:        database,
		Innertube: it,
		Stream:    resolver,
		LrcLib:    lrclib.NewClient(),
		KuGou:     kugou.NewClient(),
		Cache:     dc,
		Images:    ic,
		Player:    ctrl,
		Platform:  plat,
	}, nil
}

// Close shuts down all App resources cleanly.
func (a *App) Close() {
	if a.Platform != nil {
		_ = a.Platform.Close()
	}
	if a.Player != nil {
		_ = a.Player.Close()
	}
	if a.Cache != nil {
		_ = a.Cache.Close()
	}
	if a.DB != nil {
		_ = a.DB.Close()
	}
}

func applyNetworkConfig(logger *slog.Logger, it *innertube.Client, resolver *stream.YouTubeResolver, dc *cache.DiskCache, cfg config.Config) {
	var auth innertube.AuthConfig
	if cfg.YouTubeCookiesPath != "" {
		loaded, err := innertube.LoadCookiesFile(cfg.YouTubeCookiesPath)
		if err != nil {
			logger.Warn("failed to load cookies.txt", "path", cfg.YouTubeCookiesPath, "err", err)
		} else {
			auth = loaded
			logger.Info("loaded YouTube cookies from file", "path", cfg.YouTubeCookiesPath, "hasSAPISID", auth.SAPISID != "")
		}
	} else if cfg.YouTubeCookieHeader != "" {
		auth = innertube.ParseCookieHeader(cfg.YouTubeCookieHeader)
		logger.Info("loaded YouTube cookie header", "hasSAPISID", auth.SAPISID != "")
	}
	it.SetAuth(auth)

	if err := it.SetProxy(cfg.ProxyURL); err != nil {
		logger.Warn("invalid proxy url for innertube", "err", err)
	}
	if err := resolver.SetProxy(cfg.ProxyURL); err != nil {
		logger.Warn("invalid proxy url for stream resolver", "err", err)
	}
	if err := dc.SetProxy(cfg.ProxyURL); err != nil {
		logger.Warn("invalid proxy url for cache", "err", err)
	}
	resolver.ClearCache()
	resolver.Warmup()
}
