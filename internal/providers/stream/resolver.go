package stream

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"bpmine/internal/providers/innertube"
)

// ResolvedStream contains the playable audio URL and metadata for a YouTube videoID.
type ResolvedStream struct {
	VideoID       string
	URL           string
	Headers       map[string]string
	ITag          int
	MimeType      string
	Bitrate       int
	ContentLength int64
	LoudnessDB    *float64
	ExpiresAt     time.Time
}

// Resolver resolves a YouTube videoID into a playable audio stream URL.
type Resolver interface {
	Resolve(ctx context.Context, videoID string) (*ResolvedStream, error)
	Invalidate(videoID string)
}

// POTokenProvider is an optional hook for supplying BotGuard Proof-of-Origin tokens.
type POTokenProvider interface {
	GetPOToken(ctx context.Context, videoID, visitorData string) (string, error)
}

// UriCache is a thread-safe TTL cache of resolved stream URLs.
type UriCache struct {
	mu      sync.Mutex
	maxSize int
	order   []string
	items   map[string]*ResolvedStream
}

// NewUriCache creates a cache holding up to maxSize entries.
func NewUriCache(maxSize int) *UriCache {
	if maxSize <= 0 {
		maxSize = 32
	}
	return &UriCache{
		maxSize: maxSize,
		items:   make(map[string]*ResolvedStream, maxSize),
	}
}

func (c *UriCache) Get(videoID string) (*ResolvedStream, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	item, ok := c.items[videoID]
	if !ok {
		return nil, false
	}
	if !item.ExpiresAt.IsZero() && time.Now().After(item.ExpiresAt.Add(-30*time.Second)) {
		delete(c.items, videoID)
		return nil, false
	}
	return item, true
}

func (c *UriCache) Put(item *ResolvedStream) {
	if item == nil || item.VideoID == "" {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if _, exists := c.items[item.VideoID]; !exists {
		if len(c.order) >= c.maxSize {
			oldest := c.order[0]
			c.order = c.order[1:]
			delete(c.items, oldest)
		}
		c.order = append(c.order, item.VideoID)
	}
	c.items[item.VideoID] = item
}

func (c *UriCache) Invalidate(videoID string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	delete(c.items, videoID)
}

// YouTubeResolver resolves YouTube audio streams using Innertube + pure-Go QuickJS-NG WASM.
type YouTubeResolver struct {
	Innertube *innertube.Client
	Cipher    *CipherSolver
	Cache     *UriCache
	POToken   POTokenProvider
	HTTP      *http.Client
}

// NewYouTubeResolver constructs a YouTubeResolver with default Innertube client, QuickJS-NG solver, and UriCache.
func NewYouTubeResolver(it *innertube.Client, cacheDir string) *YouTubeResolver {
	if it == nil {
		it = innertube.NewClient()
	}
	return &YouTubeResolver{
		Innertube: it,
		Cipher:    NewCipherSolver(cacheDir),
		Cache:     NewUriCache(32),
		HTTP:      &http.Client{Timeout: 10 * time.Second},
	}
}

func (r *YouTubeResolver) Invalidate(videoID string) {
	if r.Cache != nil {
		r.Cache.Invalidate(videoID)
	}
}

// ClearCache removes all cached stream URLs.
func (r *YouTubeResolver) ClearCache() {
	if r.Cache != nil {
		r.Cache.mu.Lock()
		r.Cache.order = nil
		r.Cache.items = make(map[string]*ResolvedStream, r.Cache.maxSize)
		r.Cache.mu.Unlock()
	}
}

// Warmup asynchronously downloads and preprocesses YouTube player.js if auth is configured.
func (r *YouTubeResolver) Warmup() {
	if r.Cipher == nil || r.Innertube == nil || !r.Innertube.Auth().HasAuth() {
		return
	}
	go func() {
		if _, err := r.Cipher.EnsurePlayer(context.Background()); err != nil {
			slog.Warn("background player.js warmup failed", "err", err)
		}
	}()
}

// SetProxy updates the HTTP client used by the resolver and cipher solver.
func (r *YouTubeResolver) SetProxy(proxyURL string) error {
	hc, err := innertube.NewHTTPClient(proxyURL, 10*time.Second)
	if err != nil {
		return err
	}
	r.HTTP = hc
	if r.Cipher != nil {
		_ = r.Cipher.SetProxy(proxyURL)
	}
	return nil
}

func (r *YouTubeResolver) Resolve(ctx context.Context, videoID string) (*ResolvedStream, error) {
	if cached, ok := r.Cache.Get(videoID); ok {
		return cached, nil
	}

	var clients []innertube.ClientContext
	sts := 0
	if r.Innertube.Auth().HasAuth() {
		// Authenticated web session: WEB_REMIX accepts Cookie + SAPISIDHASH + real STS,
		// and CipherSolver deciphers signatureCipher + n via QuickJS-NG WASM (yt-dlp/ejs).
		if r.Cipher != nil {
			if s, err := r.Cipher.EnsurePlayer(ctx); err == nil {
				sts = s
			} else {
				slog.Warn("ensure player.js failed", "err", err)
			}
		}
		clients = []innertube.ClientContext{
			innertube.ContextWebRemix(),
			innertube.ContextWebCreator(),
			innertube.ContextAndroidVR(),
			innertube.ContextIOS(),
			innertube.ContextTV(),
		}
	} else {
		clients = []innertube.ClientContext{
			innertube.ContextAndroidVR(),
			innertube.ContextIOS(),
			innertube.ContextTV(),
			innertube.ContextWebRemix(),
		}
	}

	var lastErr error
	var loginErr error
	for _, cc := range clients {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		pr, err := r.Innertube.PlayerWithSTS(ctx, videoID, cc, sts)
		if err != nil {
			lastErr = err
			continue
		}
		if pr.PlayabilityStatus.Status != "OK" {
			err := fmt.Errorf("client %s playability %s: %s", cc.ClientName, pr.PlayabilityStatus.Status, pr.PlayabilityStatus.Reason)
			if pr.PlayabilityStatus.Status == "LOGIN_REQUIRED" && loginErr == nil {
				loginErr = fmt.Errorf("YouTube requires sign-in (%s) — set cookies.txt or proxy in Settings", pr.PlayabilityStatus.Reason)
			}
			lastErr = err
			continue
		}
		candidates := selectFormatCandidates(cc, r.POToken != nil, pr.StreamingData.Formats, pr.StreamingData.AdaptiveFormats)
		if len(candidates) == 0 {
			lastErr = fmt.Errorf("client %s returned no audio formats", cc.ClientName)
			continue
		}

		headers := map[string]string{}
		if cc.UserAgent != "" {
			headers["User-Agent"] = cc.UserAgent
		}
		if cc.Referer != "" {
			headers["Referer"] = cc.Referer
		}

		for i := range candidates {
			format := &candidates[i]
			streamURL, err := r.resolveFormatURL(ctx, format, cc)
			if err != nil {
				slog.Warn("resolve format URL failed", "client", cc.ClientName, "itag", format.ITag, "err", err)
				lastErr = err
				continue
			}
			contentLen, _ := strconv.ParseInt(format.ContentLength, 10, 64)
			if contentLen <= 0 {
				contentLen = r.probeContentLength(ctx, streamURL, headers)
			}
			slog.Info("stream resolved", "videoID", videoID, "client", cc.ClientName, "itag", format.ITag, "len", contentLen)
			expiresAt := parseExpiry(streamURL, pr.StreamingData.ExpiresInSeconds)
			resolved := &ResolvedStream{
				VideoID:       videoID,
				URL:           streamURL,
				Headers:       headers,
				ITag:          format.ITag,
				MimeType:      format.MimeType,
				Bitrate:       format.Bitrate,
				ContentLength: contentLen,
				LoudnessDB:    pr.NormalizedLoudnessDb(),
				ExpiresAt:     expiresAt,
			}
			r.Cache.Put(resolved)
			return resolved, nil
		}
	}

	if loginErr != nil {
		return nil, loginErr
	}
	if lastErr == nil {
		lastErr = errors.New("no playable stream found")
	}
	return nil, lastErr
}

func (r *YouTubeResolver) probeContentLength(ctx context.Context, streamURL string, headers map[string]string) int64 {
	hc := r.HTTP
	if hc == nil {
		hc = &http.Client{Timeout: 10 * time.Second}
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
	if err != nil {
		return 0
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	req.Header.Set("Range", "bytes=0-0")
	resp, err := hc.Do(req)
	if err != nil {
		return 0
	}
	_ = resp.Body.Close()
	if cr := resp.Header.Get("Content-Range"); cr != "" {
		if idx := strings.LastIndexByte(cr, '/'); idx >= 0 {
			if n, err := strconv.ParseInt(cr[idx+1:], 10, 64); err == nil {
				return n
			}
		}
	}
	return 0
}

func selectFormatCandidates(cc innertube.ClientContext, hasPOToken bool, formats, adaptiveFormats []innertube.AdaptiveFormat) []innertube.AdaptiveFormat {
	var progressive []innertube.AdaptiveFormat
	for _, f := range formats {
		if f.URL != "" || f.SignatureCipher != "" || f.Cipher != "" {
			progressive = append(progressive, f)
		}
	}
	sort.SliceStable(progressive, func(i, j int) bool {
		return (progressive[i].ITag == 18) && (progressive[j].ITag != 18)
	})

	isWebClient := cc.ClientName == "WEB_REMIX" || cc.ClientName == "WEB_CREATOR"
	var candidates []innertube.AdaptiveFormat
	if isWebClient && !hasPOToken {
		// Web adaptive streams (itag=251/140) are gated by PO Token past ~1 MB with HTTP 403.
		// Prefer progressive itag=18 which plays 100% of the track without PO Token.
		candidates = append(candidates, progressive...)
		if f := pickBestAudioFormat(adaptiveFormats); f != nil {
			candidates = append(candidates, *f)
		}
		return candidates
	}
	if f := pickBestAudioFormat(adaptiveFormats); f != nil {
		candidates = append(candidates, *f)
	}
	candidates = append(candidates, progressive...)
	return candidates
}

func (r *YouTubeResolver) resolveFormatURL(ctx context.Context, f *innertube.AdaptiveFormat, cc innertube.ClientContext) (string, error) {
	if f.URL != "" {
		if r.Cipher != nil && (cc.ClientName == "WEB_REMIX" || cc.ClientName == "TVHTML5") {
			if transformed, err := r.Cipher.TransformURLNParam(ctx, f.URL); err == nil {
				return transformed, nil
			}
		}
		return f.URL, nil
	}
	cipherStr := f.SignatureCipher
	if cipherStr == "" {
		cipherStr = f.Cipher
	}
	if cipherStr == "" {
		return "", errors.New("format has neither url nor signatureCipher")
	}
	if r.Cipher == nil {
		return "", errors.New("signatureCipher requires CipherSolver")
	}
	return r.Cipher.Decipher(ctx, cipherStr)
}

func pickBestAudioFormat(formats []innertube.AdaptiveFormat) *innertube.AdaptiveFormat {
	var audio []innertube.AdaptiveFormat
	for _, f := range formats {
		if strings.HasPrefix(strings.ToLower(f.MimeType), "audio/") &&
			(f.URL != "" || f.SignatureCipher != "" || f.Cipher != "") {
			audio = append(audio, f)
		}
	}
	if len(audio) == 0 {
		return nil
	}
	sort.Slice(audio, func(i, j int) bool {
		// Prefer opus (webm) then higher bitrate.
		iOpus := strings.Contains(strings.ToLower(audio[i].MimeType), "opus")
		jOpus := strings.Contains(strings.ToLower(audio[j].MimeType), "opus")
		if iOpus != jOpus {
			return iOpus
		}
		bi := audio[i].AverageBitrate
		if bi == 0 {
			bi = audio[i].Bitrate
		}
		bj := audio[j].AverageBitrate
		if bj == 0 {
			bj = audio[j].Bitrate
		}
		return bi > bj
	})
	best := audio[0]
	return &best
}

func parseExpiry(rawURL, expiresInSec string) time.Time {
	if u, err := url.Parse(rawURL); err == nil {
		if expStr := u.Query().Get("expire"); expStr != "" {
			if unix, err := strconv.ParseInt(expStr, 10, 64); err == nil && unix > 0 {
				return time.Unix(unix, 0)
			}
		}
	}
	if sec, err := strconv.ParseInt(expiresInSec, 10, 64); err == nil && sec > 0 {
		return time.Now().Add(time.Duration(sec) * time.Second)
	}
	return time.Now().Add(5 * time.Hour)
}
