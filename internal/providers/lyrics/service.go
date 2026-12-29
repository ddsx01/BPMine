package lyrics

import (
	"context"
	"database/sql"

	"bpmine/internal/db"
	"bpmine/internal/db/sqlc"
	"bpmine/internal/providers/innertube"
	"bpmine/internal/providers/kugou"
	"bpmine/internal/providers/lrclib"
)

// Result holds plain and synced lyrics for a track.
type Result struct {
	Plain         string
	Synced        string
	StartOffsetMs int64
}

// Service fetches and caches lyrics matching ViTune's fallback order:
// Plain:  Innertube -> LrcLib
// Synced: LrcLib -> KuGou
type Service struct {
	DB        *db.DB
	Innertube *innertube.Client
	LrcLib    *lrclib.Client
	KuGou     *kugou.Client
}

// Get returns cached lyrics from SQLite if present, otherwise fetches and stores them.
func (s *Service) Get(ctx context.Context, songID, artist, title string, durationMs int64, album string, forceRefresh bool) (Result, error) {
	if s.DB != nil && !forceRefresh {
		if row, err := s.DB.Queries.GetLyrics(ctx, songID); err == nil {
			res := Result{
				Plain:         row.Plain.String,
				Synced:        row.Synced.String,
				StartOffsetMs: row.StartOffsetMs,
			}
			if res.Plain != "" || res.Synced != "" {
				return res, nil
			}
		}
	}

	var res Result
	durSec := float64(durationMs) / 1000.0

	if s.Innertube != nil && songID != "" {
		if plain, err := s.Innertube.Lyrics(ctx, songID); err == nil && plain != "" {
			res.Plain = plain
		}
	}
	if res.Plain == "" && s.LrcLib != nil {
		if plain, err := s.LrcLib.BestLyrics(ctx, artist, title, durSec, album, false); err == nil && plain != "" {
			res.Plain = plain
		}
	}

	if s.LrcLib != nil {
		if synced, err := s.LrcLib.BestLyrics(ctx, artist, title, durSec, album, true); err == nil && synced != "" {
			res.Synced = synced
		}
	}
	if res.Synced == "" && s.KuGou != nil {
		if synced, err := s.KuGou.Lyrics(ctx, artist, title, int(durSec)); err == nil && synced != "" {
			res.Synced = synced
		}
	}

	if s.DB != nil && (res.Plain != "" || res.Synced != "") {
		_ = s.DB.Queries.UpsertLyrics(ctx, sqlc.UpsertLyricsParams{
			SongID:        songID,
			Plain:         sql.NullString{String: res.Plain, Valid: res.Plain != ""},
			Synced:        sql.NullString{String: res.Synced, Valid: res.Synced != ""},
			StartOffsetMs: res.StartOffsetMs,
		})
	}
	return res, nil
}
