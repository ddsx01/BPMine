package config

import (
	"path/filepath"
	"testing"
)

func TestOpenUpdateAndReload(t *testing.T) {
	dir := t.TempDir()
	store, err := Open(dir)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if store.Path() != filepath.Join(dir, "config.json") {
		t.Fatalf("unexpected path: %s", store.Path())
	}

	var notified bool
	unsub := store.Subscribe(func(c Config) {
		if c.ThemeMode == ThemeDark && c.Volume == 0.5 {
			notified = true
		}
	})
	defer unsub()

	err = store.Update(func(c *Config) {
		c.ThemeMode = ThemeDark
		c.Volume = 0.5
		c.LocalFolders = append(c.LocalFolders, "/music")
	})
	if err != nil {
		t.Fatalf("Update: %v", err)
	}
	if !notified {
		t.Fatalf("expected subscriber to be notified")
	}

	reloaded, err := Open(dir)
	if err != nil {
		t.Fatalf("reload Open: %v", err)
	}
	got := reloaded.Get()
	if got.ThemeMode != ThemeDark || got.Volume != 0.5 {
		t.Fatalf("unexpected reloaded config: %+v", got)
	}
	if len(got.LocalFolders) != 1 || got.LocalFolders[0] != "/music" {
		t.Fatalf("unexpected local folders: %+v", got.LocalFolders)
	}
}
