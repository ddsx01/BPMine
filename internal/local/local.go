package local

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"

	"bpmine/internal/db"
	"bpmine/internal/db/sqlc"

	"github.com/dhowden/tag"
	"github.com/fsnotify/fsnotify"
)

var audioExts = map[string]bool{
	".mp3":  true,
	".flac": true,
	".ogg":  true,
	".opus": true,
	".m4a":  true,
	".wav":  true,
}

// Track represents a discovered local audio file or Android MediaStore item.
type Track struct {
	ID         string
	Title      string
	Artists    string
	DurationMs int64
	Path       string
}

// ScanFolders walks folders for supported audio files, reads tags via dhowden/tag, and upserts them into db.
func ScanFolders(ctx context.Context, database *db.DB, folders []string) (int, error) {
	if database == nil {
		return 0, nil
	}
	now := time.Now().UnixMilli()
	count := 0
	for _, root := range folders {
		if ctx.Err() != nil {
			return count, ctx.Err()
		}
		err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return nil
			}
			ext := strings.ToLower(filepath.Ext(d.Name()))
			if !audioExts[ext] {
				return nil
			}
			abs, err := filepath.Abs(path)
			if err != nil {
				abs = path
			}
			title := strings.TrimSuffix(d.Name(), ext)
			artist := ""
			if f, err := os.Open(abs); err == nil {
				if meta, err := tag.ReadFrom(f); err == nil {
					if t := strings.TrimSpace(meta.Title()); t != "" {
						title = t
					}
					artist = strings.TrimSpace(meta.Artist())
				}
				_ = f.Close()
			}
			sum := sha1.Sum([]byte(abs))
			id := "local:" + hex.EncodeToString(sum[:8])
			_ = database.Queries.UpsertSong(ctx, sqlc.UpsertSongParams{
				ID:          id,
				Title:       title,
				ArtistsText: artist,
				IsLocal:     1,
				LocalPath:   abs,
				CreatedAt:   now,
			})
			count++
			return nil
		})
		if err != nil {
			return count, err
		}
	}
	return count, nil
}

// UpsertAndroidTracks stores tracks pushed from Android's MediaStoreScanner.
func UpsertAndroidTracks(ctx context.Context, database *db.DB, tracks []Track) error {
	if database == nil {
		return nil
	}
	now := time.Now().UnixMilli()
	for _, tr := range tracks {
		id := tr.ID
		if !strings.HasPrefix(id, "local:") {
			id = "local:" + id
		}
		if err := database.Queries.UpsertSong(ctx, sqlc.UpsertSongParams{
			ID:          id,
			Title:       tr.Title,
			ArtistsText: tr.Artists,
			DurationMs:  tr.DurationMs,
			IsLocal:     1,
			LocalPath:   tr.Path,
			CreatedAt:   now,
		}); err != nil {
			return err
		}
	}
	return nil
}

// WatchFolders watches folders via fsnotify and invokes onChange when audio files change.
func WatchFolders(ctx context.Context, folders []string, onChange func()) error {
	w, err := fsnotify.NewWatcher()
	if err != nil {
		return err
	}
	defer w.Close()

	for _, f := range folders {
		_ = w.Add(f)
	}
	for {
		select {
		case <-ctx.Done():
			return nil
		case ev, ok := <-w.Events:
			if !ok {
				return nil
			}
			if audioExts[strings.ToLower(filepath.Ext(ev.Name))] && onChange != nil {
				onChange()
			}
		case _, ok := <-w.Errors:
			if !ok {
				return nil
			}
		}
	}
}
