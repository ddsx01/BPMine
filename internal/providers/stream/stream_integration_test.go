//go:build integration

package stream

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"bpmine/internal/providers/innertube"
)

func TestLiveYouTubeResolveAndStream(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	r := NewYouTubeResolver(nil, t.TempDir())
	rs, err := r.Resolve(ctx, "dQw4w9WgXcQ")
	if err != nil {
		t.Fatalf("Resolve: %v", err)
	}
	t.Logf("Resolved itag=%d mime=%s bitrate=%d len=%d", rs.ITag, rs.MimeType, rs.Bitrate, rs.ContentLength)

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rs.URL, nil)
	if err != nil {
		t.Fatalf("NewRequest: %v", err)
	}
	for k, v := range rs.Headers {
		req.Header.Set(k, v)
	}
	req.Header.Set("Range", "bytes=0-1023")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET range: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusPartialContent && resp.StatusCode != http.StatusOK {
		t.Fatalf("unexpected HTTP status %d", resp.StatusCode)
	}
}

func TestLiveAuthenticatedWebRemixWithEJS(t *testing.T) {
	cfgDir, err := os.UserConfigDir()
	if err != nil {
		t.Skip("no user config dir")
	}
	data, err := os.ReadFile(filepath.Join(cfgDir, "bpmine", "config.json"))
	if err != nil {
		t.Skip("no bpmine config.json")
	}
	var cfg struct {
		Cookie string `json:"youtube_cookie_header"`
	}
	if err := json.Unmarshal(data, &cfg); err != nil || cfg.Cookie == "" {
		t.Skip("no saved YouTube cookie header")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()

	cacheDir := t.TempDir()
	if uc, err := os.UserCacheDir(); err == nil {
		if _, err := os.Stat(filepath.Join(uc, "bpmine", "playerjs")); err == nil {
			cacheDir = filepath.Join(uc, "bpmine")
		}
	}
	it := innertube.NewClient()
	it.SetAuth(innertube.ParseCookieHeader(cfg.Cookie))
	r := NewYouTubeResolver(it, cacheDir)

	for _, vid := range []string{"2PMce03c4wY", "l7rLw6JJhu8"} {
		rs, err := r.Resolve(ctx, vid)
		if err != nil {
			t.Fatalf("Resolve(%s): %v", vid, err)
		}
		t.Logf("[%s] Resolved itag=%d mime=%s bitrate=%d len=%d", vid, rs.ITag, rs.MimeType, rs.Bitrate, rs.ContentLength)

		ranges := []string{"bytes=0-1023"}
		if rs.ContentLength > 1600000 {
			ranges = append(ranges, "bytes=1572864-1573887")
		}
		if rs.ContentLength > 2048 {
			ranges = append(ranges, "bytes="+itoa64(rs.ContentLength-1024)+"-"+itoa64(rs.ContentLength-1))
		}
		for _, rng := range ranges {
			req, err := http.NewRequestWithContext(ctx, http.MethodGet, rs.URL, nil)
			if err != nil {
				t.Fatalf("NewRequest: %v", err)
			}
			for k, v := range rs.Headers {
				req.Header.Set(k, v)
			}
			req.Header.Set("Range", rng)
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				t.Fatalf("GET %s range %s: %v", vid, rng, err)
			}
			_ = resp.Body.Close()
			if resp.StatusCode != http.StatusPartialContent && resp.StatusCode != http.StatusOK {
				t.Fatalf("[%s] range %s returned HTTP %d", vid, rng, resp.StatusCode)
			}
			t.Logf("[%s] range %s -> HTTP %d", vid, rng, resp.StatusCode)
		}
	}
}

func itoa64(n int64) string {
	if n == 0 {
		return "0"
	}
	var b [20]byte
	i := len(b)
	for n > 0 {
		i--
		b[i] = byte('0' + n%10)
		n /= 10
	}
	return string(b[i:])
}
