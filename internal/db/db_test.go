package db

import (
	"context"
	"database/sql"
	"testing"
	"time"

	"bpmine/internal/db/sqlc"
)

func TestOpenMigrateFTSAndPlaylists(t *testing.T) {
	ctx := context.Background()
	d, err := Open(ctx, ":memory:")
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	defer d.Close()

	// Verify re-running migrate is idempotent.
	if err := migrate(ctx, d.SQL); err != nil {
		t.Fatalf("re-migrate: %v", err)
	}

	now := time.Now().UnixMilli()
	err = d.Queries.UpsertSong(ctx, sqlc.UpsertSongParams{
		ID:          "yt1",
		Title:       "Midnight Rain",
		ArtistsText: "Synth Wave",
		DurationMs:  180000,
		CreatedAt:   now,
	})
	if err != nil {
		t.Fatalf("UpsertSong: %v", err)
	}

	// FTS5 search.
	hits, err := d.SearchSongsFTS(ctx, "midnight*", 10)
	if err != nil {
		t.Fatalf("SearchSongsFTS: %v", err)
	}
	if len(hits) != 1 || hits[0].ID != "yt1" {
		t.Fatalf("unexpected FTS hits: %+v", hits)
	}

	// Like toggle.
	if err := d.Queries.SetSongLikedAt(ctx, sqlc.SetSongLikedAtParams{
		LikedAt: sql.NullInt64{Int64: now, Valid: true},
		ID:      "yt1",
	}); err != nil {
		t.Fatalf("SetSongLikedAt: %v", err)
	}
	favs, err := d.Queries.ListFavorites(ctx)
	if err != nil || len(favs) != 1 {
		t.Fatalf("ListFavorites: err=%v len=%d", err, len(favs))
	}

	// Playlist creation & song add.
	pl, err := d.Queries.CreatePlaylist(ctx, sqlc.CreatePlaylistParams{
		Name:      "Chill",
		CreatedAt: now,
	})
	if err != nil {
		t.Fatalf("CreatePlaylist: %v", err)
	}
	if err := d.Queries.AddSongToPlaylist(ctx, sqlc.AddSongToPlaylistParams{
		PlaylistID: pl.ID,
		SongID:     "yt1",
	}); err != nil {
		t.Fatalf("AddSongToPlaylist: %v", err)
	}
	plSongs, err := d.Queries.ListPlaylistSongs(ctx, pl.ID)
	if err != nil || len(plSongs) != 1 {
		t.Fatalf("ListPlaylistSongs: err=%v len=%d", err, len(plSongs))
	}

	// Play events & Quick Picks seed.
	if err := d.Queries.InsertPlayEvent(ctx, sqlc.InsertPlayEventParams{
		SongID:     "yt1",
		PlayedAt:   now,
		PlayTimeMs: 120000,
	}); err != nil {
		t.Fatalf("InsertPlayEvent: %v", err)
	}
	seed, err := d.Queries.GetQuickPicksTrendingSeed(ctx)
	if err != nil || seed.ID != "yt1" {
		t.Fatalf("GetQuickPicksTrendingSeed: err=%v seed=%+v", err, seed)
	}

	// Cascade delete removes FTS entry and play_events.
	if err := d.Queries.DeleteSong(ctx, "yt1"); err != nil {
		t.Fatalf("DeleteSong: %v", err)
	}
	hits, err = d.SearchSongsFTS(ctx, "midnight*", 10)
	if err != nil || len(hits) != 0 {
		t.Fatalf("expected 0 FTS hits after delete, got err=%v len=%d", err, len(hits))
	}
}
