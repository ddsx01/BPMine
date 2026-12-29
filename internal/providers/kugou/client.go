package kugou

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
)

// Client queries KuGou's mobile lyrics API.
type Client struct {
	SearchBaseURL string
	LyricsBaseURL string
	HTTP          *http.Client
}

// NewClient creates a KuGou lyrics client.
func NewClient() *Client {
	return &Client{
		SearchBaseURL: "https://mobileservice.kugou.com",
		LyricsBaseURL: "https://krcs.kugou.com",
		HTTP:          &http.Client{Timeout: 10 * time.Second},
	}
}

var (
	featRe = regexp.MustCompile(`(?i)\s*\(?(?:feat|ft)\.?\s+[^)]*\)?`)
	metaRe = regexp.MustCompile(`(?i)^\[(?:ti|ar|al|by|offset|hash|sign|qq|total):`)
)

// NormalizeArtist cleans artist separators for KuGou search.
func NormalizeArtist(artist string) string {
	s := strings.ReplaceAll(artist, ", ", "、")
	s = strings.ReplaceAll(s, " & ", "、")
	return strings.TrimSpace(s)
}

// CleanTitle strips feat./ft. suffixes.
func CleanTitle(title string) string {
	return strings.TrimSpace(featRe.ReplaceAllString(title, ""))
}

// NormalizeLyrics strips KuGou metadata headers and HTML apostrophe entities.
func NormalizeLyrics(raw string) string {
	raw = strings.ReplaceAll(raw, "&apos;", "'")
	var out []string
	for _, line := range strings.Split(raw, "\n") {
		trimmed := strings.TrimSpace(line)
		if trimmed == "" || metaRe.MatchString(trimmed) {
			continue
		}
		if strings.Contains(trimmed, "Written by：") || strings.Contains(trimmed, "作曲 :") {
			continue
		}
		out = append(out, trimmed)
	}
	return strings.Join(out, "\n")
}

// Lyrics searches KuGou for synced LRC lyrics matching artist, title, and durationSec.
func (c *Client) Lyrics(ctx context.Context, artist, title string, durationSec int) (string, error) {
	keyword := strings.TrimSpace(NormalizeArtist(artist) + " - " + CleanTitle(title))
	hash, err := c.searchSongHash(ctx, keyword, durationSec)
	if err != nil {
		return "", err
	}
	if hash == "" {
		return "", nil
	}
	id, accessKey, err := c.searchLyricsCandidate(ctx, hash, "")
	if err != nil || id == "" {
		id, accessKey, err = c.searchLyricsCandidate(ctx, "", keyword)
		if err != nil || id == "" {
			return "", err
		}
	}
	return c.downloadLyrics(ctx, id, accessKey)
}

func (c *Client) searchSongHash(ctx context.Context, keyword string, durationSec int) (string, error) {
	u, err := url.Parse(strings.TrimRight(c.SearchBaseURL, "/") + "/api/v3/search/song")
	if err != nil {
		return "", err
	}
	q := u.Query()
	q.Set("version", "9108")
	q.Set("plat", "0")
	q.Set("pagesize", "8")
	q.Set("showtype", "0")
	q.Set("keyword", keyword)
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return "", err
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("kugou song search status %d", resp.StatusCode)
	}

	var payload struct {
		Data struct {
			Info []struct {
				Hash     string `json:"hash"`
				Duration int    `json:"duration"`
			} `json:"info"`
		} `json:"data"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return "", err
	}
	if len(payload.Data.Info) == 0 {
		return "", nil
	}
	for tol := 0; tol <= 5; tol++ {
		for _, item := range payload.Data.Info {
			diff := item.Duration - durationSec
			if diff < 0 {
				diff = -diff
			}
			if diff <= tol && item.Hash != "" {
				return item.Hash, nil
			}
		}
	}
	return payload.Data.Info[0].Hash, nil
}

func (c *Client) searchLyricsCandidate(ctx context.Context, hash, keyword string) (string, string, error) {
	u, err := url.Parse(strings.TrimRight(c.LyricsBaseURL, "/") + "/search")
	if err != nil {
		return "", "", err
	}
	q := u.Query()
	q.Set("ver", "1")
	q.Set("man", "yes")
	q.Set("client", "mobi")
	if hash != "" {
		q.Set("hash", hash)
	}
	if keyword != "" {
		q.Set("keyword", keyword)
	}
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return "", "", err
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return "", "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", "", fmt.Errorf("kugou lyrics search status %d", resp.StatusCode)
	}

	var payload struct {
		Candidates []struct {
			ID        string `json:"id"`
			AccessKey string `json:"accesskey"`
		} `json:"candidates"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return "", "", err
	}
	if len(payload.Candidates) == 0 {
		return "", "", nil
	}
	return payload.Candidates[0].ID, payload.Candidates[0].AccessKey, nil
}

func (c *Client) downloadLyrics(ctx context.Context, id, accessKey string) (string, error) {
	u, err := url.Parse(strings.TrimRight(c.LyricsBaseURL, "/") + "/download")
	if err != nil {
		return "", err
	}
	q := u.Query()
	q.Set("ver", "1")
	q.Set("client", "pc")
	q.Set("id", id)
	q.Set("accesskey", accessKey)
	q.Set("fmt", "lrc")
	q.Set("charset", "utf8")
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return "", err
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("kugou download status %d", resp.StatusCode)
	}

	var payload struct {
		Content string `json:"content"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return "", err
	}
	decoded, err := base64.StdEncoding.DecodeString(payload.Content)
	if err != nil {
		return "", err
	}
	return NormalizeLyrics(string(decoded)), nil
}

