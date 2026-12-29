package config

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
)

const (
	ThemeSystem = "system"
	ThemeLight  = "light"
	ThemeDark   = "dark"

	QuickPicksTrending        = "trending"
	QuickPicksLastInteraction = "last_interaction"

	DefaultAudioCacheMaxBytes = int64(2) << 30 // 2 GiB
	DefaultImageCacheMaxBytes = int64(128) << 20
	DefaultTopListLength      = 50
)

// Config holds user-configurable BPMine settings persisted in config.json.
type Config struct {
	ThemeMode           string          `json:"theme_mode"`
	VisibleTabs         map[string]bool `json:"visible_tabs"`
	AudioCacheMaxBytes  int64           `json:"audio_cache_max_bytes"`
	ImageCacheMaxBytes  int64           `json:"image_cache_max_bytes"`
	PauseCache          bool            `json:"pause_cache"`
	PersistentQueue     bool            `json:"persistent_queue"`
	QueueLoop           bool            `json:"queue_loop"`
	TrackLoop           bool            `json:"track_loop"`
	SkipOnError         bool            `json:"skip_on_error"`
	HideExplicit        bool            `json:"hide_explicit"`
	LocalFolders        []string        `json:"local_folders"`
	TopListLength       int             `json:"top_list_length"`
	QuickPicksSource    string          `json:"quick_picks_source"`
	PausedPlayTime      bool            `json:"paused_play_time"`
	PausedSearchHistory bool            `json:"paused_search_history"`
	Volume              float64         `json:"volume"`
	YouTubeCookiesPath  string          `json:"youtube_cookies_path"`
	YouTubeCookieHeader string          `json:"youtube_cookie_header"`
	ProxyURL            string          `json:"proxy_url"`
}

// Default returns a Config initialized with sensible defaults.
func Default() Config {
	return Config{
		ThemeMode: ThemeSystem,
		VisibleTabs: map[string]bool{
			"home":      true,
			"discover":  true,
			"songs":     true,
			"playlists": true,
			"artists":   true,
			"albums":    true,
			"local":     true,
		},
		AudioCacheMaxBytes: DefaultAudioCacheMaxBytes,
		ImageCacheMaxBytes: DefaultImageCacheMaxBytes,
		PauseCache:         false,
		PersistentQueue:    true,
		QueueLoop:          true,
		TrackLoop:          false,
		SkipOnError:        false,
		HideExplicit:       false,
		LocalFolders:       []string{},
		TopListLength:      DefaultTopListLength,
		QuickPicksSource:   QuickPicksTrending,
		Volume:             1.0,
	}
}

func (c Config) clone() Config {
	out := c
	if c.VisibleTabs != nil {
		out.VisibleTabs = make(map[string]bool, len(c.VisibleTabs))
		for k, v := range c.VisibleTabs {
			out.VisibleTabs[k] = v
		}
	}
	if c.LocalFolders != nil {
		out.LocalFolders = make([]string, len(c.LocalFolders))
		copy(out.LocalFolders, c.LocalFolders)
	}
	return out
}

// DefaultDir returns the OS user config directory for BPMine.
func DefaultDir() (string, error) {
	base, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(base, "bpmine"), nil
}

// Store manages atomic persistence and reactive subscriptions for Config.
type Store struct {
	mu          sync.RWMutex
	path        string
	cfg         Config
	nextSubID   int
	subscribers map[int]func(Config)
}

// Open loads config.json from dir, creating defaults if it does not yet exist.
func Open(dir string) (*Store, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	path := filepath.Join(dir, "config.json")
	cfg := Default()

	data, err := os.ReadFile(path)
	if err != nil {
		if !errors.Is(err, os.ErrNotExist) {
			return nil, err
		}
	} else if len(data) > 0 {
		if err := json.Unmarshal(data, &cfg); err != nil {
			return nil, err
		}
		if cfg.VisibleTabs == nil {
			cfg.VisibleTabs = Default().VisibleTabs
		}
		if cfg.LocalFolders == nil {
			cfg.LocalFolders = []string{}
		}
		if cfg.TopListLength <= 0 {
			cfg.TopListLength = DefaultTopListLength
		}
		if cfg.Volume < 0 || cfg.Volume > 1 {
			cfg.Volume = 1.0
		}
	}

	return &Store{
		path:        path,
		cfg:         cfg,
		subscribers: make(map[int]func(Config)),
	}, nil
}

// Path returns the path to config.json.
func (s *Store) Path() string {
	return s.path
}

// Get returns a snapshot copy of the current configuration.
func (s *Store) Get() Config {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.cfg.clone()
}

// Update mutates the config via fn, persists it atomically, and notifies subscribers.
func (s *Store) Update(fn func(*Config)) error {
	s.mu.Lock()
	next := s.cfg.clone()
	fn(&next)
	if err := writeAtomic(s.path, next); err != nil {
		s.mu.Unlock()
		return err
	}
	s.cfg = next
	subs := make([]func(Config), 0, len(s.subscribers))
	for _, cb := range s.subscribers {
		subs = append(subs, cb)
	}
	s.mu.Unlock()

	for _, cb := range subs {
		cb(next.clone())
	}
	return nil
}

// Subscribe registers a callback invoked after every successful Update.
func (s *Store) Subscribe(fn func(Config)) func() {
	s.mu.Lock()
	id := s.nextSubID
	s.nextSubID++
	s.subscribers[id] = fn
	s.mu.Unlock()

	return func() {
		s.mu.Lock()
		delete(s.subscribers, id)
		s.mu.Unlock()
	}
}

func writeAtomic(path string, cfg Config) error {
	data, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
