package innertube

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/andybalholm/brotli"
)

const (
	musicHost   = "https://music.youtube.com"
	playerURL   = "https://youtubei.googleapis.com/youtubei/v1/player"
	nonceChars  = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
	defaultSeed = "J7p4bzqLvCw"
)

// Client performs HTTP requests against YouTube Music's Innertube API.
type Client struct {
	BaseURL     string
	PlayerURL   string
	HTTP        *http.Client
	mu          sync.RWMutex
	visitorData string
	auth        AuthConfig
}

// NewClient creates a new Innertube API client.
func NewClient() *Client {
	return &Client{
		BaseURL:     musicHost,
		PlayerURL:   playerURL,
		HTTP:        &http.Client{Timeout: 15 * time.Second},
		visitorData: DefaultVisitorData,
	}
}

// VisitorData returns the current cached visitorData.
func (c *Client) VisitorData() string {
	c.mu.RLock()
	defer c.mu.RUnlock()
	if c.visitorData == "" {
		return DefaultVisitorData
	}
	return c.visitorData
}

// SetAuth configures optional YouTube session cookies and SAPISID.
func (c *Client) SetAuth(auth AuthConfig) {
	c.mu.Lock()
	c.auth = auth
	c.mu.Unlock()
}

// Auth returns the current AuthConfig.
func (c *Client) Auth() AuthConfig {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.auth
}

// SetProxy updates the HTTP client used for Innertube requests.
func (c *Client) SetProxy(proxyURL string) error {
	hc, err := NewHTTPClient(proxyURL, 15*time.Second)
	if err != nil {
		return err
	}
	c.mu.Lock()
	c.HTTP = hc
	c.mu.Unlock()
	return nil
}

// RefreshVisitorData attempts to fetch a fresh visitorData token from YouTube Music.
func (c *Client) RefreshVisitorData(ctx context.Context) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(c.BaseURL, "/")+"/sw.js_data", nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", DesktopUserAgent)
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	body, err := readDecodedBody(resp)
	if err != nil {
		return "", err
	}
	// Response starts with ")]}'\n" followed by nested arrays containing visitorData starting with "Cg".
	s := string(body)
	if idx := strings.Index(s, `"Cg`); idx >= 0 {
		rest := s[idx+1:]
		if end := strings.IndexByte(rest, '"'); end > 10 && end < 120 {
			vd := rest[:end]
			c.mu.Lock()
			c.visitorData = vd
			c.mu.Unlock()
			return vd, nil
		}
	}
	return c.VisitorData(), nil
}

func (c *Client) post(ctx context.Context, endpoint string, cc ClientContext, payload map[string]any, query map[string]string, fieldMask string) ([]byte, error) {
	cc = cc.withVisitor(c.VisitorData())
	if payload == nil {
		payload = map[string]any{}
	}
	payload["context"] = cc.bodyMap()

	raw, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}

	fullURL := endpoint
	if !strings.HasPrefix(endpoint, "http://") && !strings.HasPrefix(endpoint, "https://") {
		fullURL = strings.TrimRight(c.BaseURL, "/") + endpoint
	}
	u, err := url.Parse(fullURL)
	if err != nil {
		return nil, err
	}
	q := u.Query()
	q.Set("prettyPrint", "false")
	apiKey := cc.APIKey
	if apiKey == "" {
		apiKey = DefaultAPIKey
	}
	q.Set("key", apiKey)
	for k, v := range query {
		q.Set(k, v)
	}
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, u.String(), bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept-Encoding", "br, gzip")
	req.Header.Set("X-Goog-Api-Key", apiKey)
	auth := c.Auth()
	if auth.HasAuth() {
		req.Header.Set("Cookie", auth.CookieHeader)
		req.Header.Set("X-Goog-AuthUser", "0")
		req.Header.Set("X-Youtube-Bootstrap-Logged-In", "true")
	} else {
		req.Header.Set("X-Youtube-Bootstrap-Logged-In", "false")
	}
	req.Header.Set("X-YouTube-Client-Name", cc.idString())
	req.Header.Set("X-YouTube-Client-Version", cc.ClientVersion)
	req.Header.Set("X-Goog-Visitor-Id", cc.VisitorData)
	if cc.UserAgent != "" {
		req.Header.Set("User-Agent", cc.UserAgent)
	}
	if cc.Referer != "" {
		req.Header.Set("Referer", cc.Referer)
	}
	if fieldMask != "" {
		req.Header.Set("X-Goog-FieldMask", fieldMask)
	}

	if u.Host != "youtubei.googleapis.com" {
		origin := u.Scheme + "://" + u.Host
		req.Header.Set("Origin", origin)
		req.Header.Set("X-Origin", origin)
		if hdr := auth.AuthorizationHeader(origin, time.Now()); hdr != "" {
			req.Header.Set("Authorization", hdr)
		}
	}

	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	body, err := readDecodedBody(resp)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("innertube %s HTTP %d", endpoint, resp.StatusCode)
	}
	return body, nil
}

func readDecodedBody(resp *http.Response) ([]byte, error) {
	var r io.Reader = resp.Body
	switch strings.ToLower(resp.Header.Get("Content-Encoding")) {
	case "br":
		r = brotli.NewReader(resp.Body)
	case "gzip":
		gr, err := gzip.NewReader(resp.Body)
		if err != nil {
			return nil, err
		}
		defer gr.Close()
		r = gr
	}
	return io.ReadAll(r)
}

func generateNonce(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	for i := range b {
		b[i] = nonceChars[int(b[i])%len(nonceChars)]
	}
	return string(b)
}

// Player calls /youtubei/v1/player using the provided ClientContext.
func (c *Client) Player(ctx context.Context, videoID string, cc ClientContext) (*PlayerResponse, error) {
	return c.PlayerWithSTS(ctx, videoID, cc, 0)
}

// PlayerWithSTS calls /youtubei/v1/player with an optional signatureTimestamp (sts).
func (c *Client) PlayerWithSTS(ctx context.Context, videoID string, cc ClientContext, sts int) (*PlayerResponse, error) {
	endpoint := c.PlayerURL
	if cc.Music {
		endpoint = "/youtubei/v1/player"
	}
	cpn := generateNonce(16)
	payload := map[string]any{
		"videoId":        videoID,
		"cpn":            cpn,
		"contentCheckOk": true,
		"racyCheckOk":    true,
	}
	if sts > 0 {
		payload["playbackContext"] = map[string]any{
			"contentPlaybackContext": map[string]any{
				"signatureTimestamp": sts,
			},
		}
	}
	query := map[string]string{
		"id": videoID,
		"t":  generateNonce(12),
	}
	body, err := c.post(ctx, endpoint, cc, payload, query, "")
	if err != nil {
		return nil, err
	}
	var pr PlayerResponse
	if err := json.Unmarshal(body, &pr); err != nil {
		return nil, err
	}
	pr.ClientContext = cc
	return &pr, nil
}

// Search queries /youtubei/v1/search with optional filter and continuation token.
func (c *Client) Search(ctx context.Context, query string, filter SearchFilter, continuation string) (*SearchResult, error) {
	payload := map[string]any{}
	q := map[string]string{}
	if continuation != "" {
		q["ctoken"] = continuation
		q["continuation"] = continuation
		q["type"] = "next"
	} else {
		payload["query"] = query
		if filter != "" {
			payload["params"] = string(filter)
		}
	}
	body, err := c.post(ctx, "/youtubei/v1/search", ContextWebRemix(), payload, q, "")
	if err != nil {
		return nil, err
	}
	return parseSearch(body)
}

// SearchSuggestions fetches autocomplete suggestions.
func (c *Client) SearchSuggestions(ctx context.Context, query string) ([]string, error) {
	body, err := c.post(ctx, "/youtubei/v1/music/get_search_suggestions", ContextWebRemix(), map[string]any{
		"input": query,
	}, nil, "")
	if err != nil {
		return nil, err
	}
	return parseSearchSuggestions(body)
}

// NextPage fetches the playback queue / radio continuation.
func (c *Client) NextPage(ctx context.Context, videoID, playlistID, params, continuation string) (*NextPage, error) {
	payload := map[string]any{}
	q := map[string]string{}
	if continuation != "" {
		q["ctoken"] = continuation
		q["continuation"] = continuation
		q["type"] = "next"
	} else {
		if videoID != "" {
			payload["videoId"] = videoID
		}
		if playlistID != "" {
			payload["playlistId"] = playlistID
		}
		if params != "" {
			payload["params"] = params
		}
	}
	body, err := c.post(ctx, "/youtubei/v1/next", ContextWebRemix(), payload, q, "")
	if err != nil {
		return nil, err
	}
	return parseNextPage(body)
}

// RelatedPage fetches Quick Picks related songs/albums/artists/playlists for a seed videoID.
func (c *Client) RelatedPage(ctx context.Context, videoID string) (*RelatedPage, error) {
	if videoID == "" {
		videoID = defaultSeed
	}
	nextBody, err := c.post(ctx, "/youtubei/v1/next", ContextWebRemix(), map[string]any{
		"videoId": videoID,
	}, nil, "")
	if err != nil {
		return nil, err
	}
	browseID := findTabBrowseID(nextBody, "MPTRt")
	if browseID == "" {
		return &RelatedPage{}, nil
	}
	browseBody, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), map[string]any{
		"browseId": browseID,
	}, nil, "")
	if err != nil {
		return nil, err
	}
	return parseRelatedPage(browseBody)
}

// DiscoverPage fetches FEmusic_explore (moods, new releases, trending).
func (c *Client) DiscoverPage(ctx context.Context) (*DiscoverPage, error) {
	body, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), map[string]any{
		"browseId": "FEmusic_explore",
	}, nil, "")
	if err != nil {
		return nil, err
	}
	return parseDiscoverPage(body)
}

// PlaylistPage fetches a YouTube Music playlist page.
func (c *Client) PlaylistPage(ctx context.Context, browseID, continuation string) (*PlaylistPage, error) {
	payload := map[string]any{}
	q := map[string]string{}
	if continuation != "" {
		q["ctoken"] = continuation
		q["continuation"] = continuation
		q["type"] = "next"
	} else {
		if !strings.HasPrefix(browseID, "VL") && strings.HasPrefix(browseID, "PL") {
			browseID = "VL" + browseID
		}
		payload["browseId"] = browseID
	}
	body, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), payload, q, "")
	if err != nil {
		return nil, err
	}
	return parsePlaylistPage(browseID, body)
}

// AlbumPage fetches an album page by browseId.
func (c *Client) AlbumPage(ctx context.Context, browseID string) (*AlbumPage, error) {
	body, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), map[string]any{
		"browseId": browseID,
	}, nil, "")
	if err != nil {
		return nil, err
	}
	return parseAlbumPage(browseID, body)
}

// ArtistPage fetches an artist page by browseId.
func (c *Client) ArtistPage(ctx context.Context, browseID string) (*ArtistPage, error) {
	body, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), map[string]any{
		"browseId": browseID,
	}, nil, "")
	if err != nil {
		return nil, err
	}
	return parseArtistPage(browseID, body)
}

// Lyrics fetches plain lyrics from YouTube Music's Lyrics tab.
func (c *Client) Lyrics(ctx context.Context, videoID string) (string, error) {
	nextBody, err := c.post(ctx, "/youtubei/v1/next", ContextWebRemix(), map[string]any{
		"videoId": videoID,
	}, nil, "")
	if err != nil {
		return "", err
	}
	browseID := findTabBrowseID(nextBody, "MPLYt")
	if browseID == "" {
		return "", nil
	}
	browseBody, err := c.post(ctx, "/youtubei/v1/browse", ContextWebRemix(), map[string]any{
		"browseId": browseID,
	}, nil, "")
	if err != nil {
		return "", err
	}
	return parseLyrics(browseBody), nil
}

// SongByID looks up a single song via /youtubei/v1/music/get_queue.
func (c *Client) SongByID(ctx context.Context, videoID string) (*SongItem, error) {
	body, err := c.post(ctx, "/youtubei/v1/music/get_queue", ContextWebRemix(), map[string]any{
		"videoIds": []string{videoID},
	}, nil, "")
	if err != nil {
		return nil, err
	}
	np, err := parseNextPage(body)
	if err != nil || len(np.Songs) == 0 {
		return nil, err
	}
	return &np.Songs[0], nil
}
