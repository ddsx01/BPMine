package kugou

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestLyricsFlow(t *testing.T) {
	rawLRC := "[ti:Track]\n[ar:Artist]\n[00:01.00]I&apos;m singing\n"
	b64 := base64.StdEncoding.EncodeToString([]byte(rawLRC))

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/v3/search/song":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": map[string]any{
					"info": []map[string]any{
						{"hash": "abc123", "duration": 200},
					},
				},
			})
		case "/search":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"candidates": []map[string]any{
					{"id": "1", "accesskey": "key1"},
				},
			})
		case "/download":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"content": b64,
			})
		}
	}))
	defer srv.Close()

	c := NewClient()
	c.SearchBaseURL = srv.URL
	c.LyricsBaseURL = srv.URL

	got, err := c.Lyrics(context.Background(), "A, B", "Track (feat. C)", 200)
	if err != nil {
		t.Fatalf("Lyrics: %v", err)
	}
	if !strings.Contains(got, "[00:01.00]I'm singing") || strings.Contains(got, "[ti:") {
		t.Fatalf("unexpected cleaned lyrics: %q", got)
	}
}
