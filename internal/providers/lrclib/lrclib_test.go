package lrclib

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestParseAndActiveIndex(t *testing.T) {
	raw := `
[offset:500]
[00:01.00]First line
[00:03.50][00:10.00]Repeated line
[00:05.250]Third line
`
	f := Parse(raw)
	if f.OffsetMs != 500 {
		t.Fatalf("OffsetMs = %d, want 500", f.OffsetMs)
	}
	if len(f.Lines) != 4 {
		t.Fatalf("expected 4 lines, got %d", len(f.Lines))
	}
	if got := f.ActiveIndex(2000, 0); got != 0 {
		t.Errorf("ActiveIndex(2000) = %d, want 0", got)
	}
	if got := f.ActiveIndex(3100, 0); got != 1 {
		t.Errorf("ActiveIndex(3100) = %d, want 1 (with +500ms offset)", got)
	}
	if got := f.ActiveIndex(10000, 0); got != 3 {
		t.Errorf("ActiveIndex(10000) = %d, want 3", got)
	}
}

func TestBestLyricsWithFixtureServer(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode([]Track{
			{TrackName: "Song (Live)", Duration: 210, SyncedLyrics: "[00:00.00]live"},
			{TrackName: "Song", Duration: 180, SyncedLyrics: "[00:00.00]studio"},
		})
	}))
	defer srv.Close()

	c := NewClient()
	c.BaseURL = srv.URL

	got, err := c.BestLyrics(context.Background(), "Artist", "Song", 180, "", true)
	if err != nil {
		t.Fatalf("BestLyrics: %v", err)
	}
	if got != "[00:00.00]studio" {
		t.Fatalf("got %q, want studio", got)
	}
}
