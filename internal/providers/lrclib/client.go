package lrclib

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"strings"
	"time"
)

const defaultBaseURL = "https://lrclib.net"

// Track represents a lyrics search result returned by LrcLib.
type Track struct {
	ID           int64   `json:"id"`
	TrackName    string  `json:"trackName"`
	ArtistName   string  `json:"artistName"`
	AlbumName    string  `json:"albumName"`
	Duration     float64 `json:"duration"`
	Instrumental bool    `json:"instrumental"`
	PlainLyrics  string  `json:"plainLyrics"`
	SyncedLyrics string  `json:"syncedLyrics"`
}

// Client queries the LrcLib API.
type Client struct {
	BaseURL string
	HTTP    *http.Client
}

// NewClient creates a new LrcLib API client.
func NewClient() *Client {
	return &Client{
		BaseURL: defaultBaseURL,
		HTTP:    &http.Client{Timeout: 10 * time.Second},
	}
}

// Search queries /api/search with track, artist, and optional album name.
func (c *Client) Search(ctx context.Context, track, artist, album string) ([]Track, error) {
	u, err := url.Parse(strings.TrimRight(c.BaseURL, "/") + "/api/search")
	if err != nil {
		return nil, err
	}
	q := u.Query()
	if track != "" {
		q.Set("track_name", track)
	}
	if artist != "" {
		q.Set("artist_name", artist)
	}
	if album != "" {
		q.Set("album_name", album)
	}
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "BPMine/0.1 (cross-platform music player)")

	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("lrclib status %d", resp.StatusCode)
	}

	var tracks []Track
	if err := json.NewDecoder(resp.Body).Decode(&tracks); err != nil {
		return nil, err
	}
	return tracks, nil
}

// BestLyrics mirrors ViTune's matching: exact integer duration first, else closest track name length.
func (c *Client) BestLyrics(ctx context.Context, artist, title string, durationSec float64, album string, synced bool) (string, error) {
	tracks, err := c.Search(ctx, title, artist, album)
	if err != nil {
		return "", err
	}
	if best := pickBest(tracks, title, durationSec, synced); best != "" {
		return best, nil
	}

	// Retry with parenthetical suffix stripped, e.g. "(Official Video)".
	if idx := strings.Index(title, "("); idx > 0 {
		trimmed := strings.TrimSpace(title[:idx])
		if trimmed != "" {
			tracks, err = c.Search(ctx, trimmed, artist, album)
			if err != nil {
				return "", err
			}
			return pickBest(tracks, trimmed, durationSec, synced), nil
		}
	}
	return "", nil
}

func pickBest(tracks []Track, title string, durationSec float64, synced bool) string {
	var candidates []Track
	for _, tr := range tracks {
		if synced && tr.SyncedLyrics == "" {
			continue
		}
		if !synced && tr.PlainLyrics == "" {
			continue
		}
		candidates = append(candidates, tr)
	}
	if len(candidates) == 0 {
		return ""
	}

	wantDur := int(math.Round(durationSec))
	if wantDur > 0 {
		for _, tr := range candidates {
			if int(math.Round(tr.Duration)) == wantDur {
				if synced {
					return tr.SyncedLyrics
				}
				return tr.PlainLyrics
			}
		}
	}

	best := candidates[0]
	bestDiff := math.Abs(float64(len(best.TrackName) - len(title)))
	for _, tr := range candidates[1:] {
		diff := math.Abs(float64(len(tr.TrackName) - len(title)))
		if diff < bestDiff {
			best = tr
			bestDiff = diff
		}
	}
	if synced {
		return best.SyncedLyrics
	}
	return best.PlainLyrics
}
