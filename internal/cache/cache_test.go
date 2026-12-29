package cache

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"bpmine/internal/providers/stream"
)

type fakeResolver struct {
	url    string
	length int64
}

func (f *fakeResolver) Resolve(_ context.Context, id string) (*stream.ResolvedStream, error) {
	return &stream.ResolvedStream{
		VideoID:       id,
		URL:           f.url,
		MimeType:      "audio/webm",
		ContentLength: f.length,
		ExpiresAt:     time.Now().Add(time.Hour),
	}, nil
}

func (f *fakeResolver) Invalidate(string) {}

func TestDiskCacheProxyAndPrecache(t *testing.T) {
	payload := bytes.Repeat([]byte("BPMINE-AUDIO-CHUNK-"), 40000) // ~760 KiB (> 1 chunk)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "audio.webm", time.Now(), bytes.NewReader(payload))
	}))
	defer srv.Close()

	res := &fakeResolver{url: srv.URL, length: int64(len(payload))}
	dc, err := NewDiskCache(t.TempDir(), res, 10<<20)
	if err != nil {
		t.Fatalf("NewDiskCache: %v", err)
	}
	defer dc.Close()

	proxyURL, err := dc.StreamURL("song1")
	if err != nil {
		t.Fatalf("StreamURL: %v", err)
	}

	// Range read across middle of file.
	req, _ := http.NewRequest(http.MethodGet, proxyURL, nil)
	req.Header.Set("Range", "bytes=600000-600099")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET range: %v", err)
	}
	got, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusPartialContent || !bytes.Equal(got, payload[600000:600100]) {
		t.Fatalf("unexpected range response: status=%d len=%d", resp.StatusCode, len(got))
	}

	if dc.IsOffline("song1") {
		t.Fatalf("expected song1 not yet offline before precache")
	}
	if err := dc.PrecacheSong(context.Background(), "song1"); err != nil {
		t.Fatalf("PrecacheSong: %v", err)
	}
	if !dc.IsOffline("song1") {
		t.Fatalf("expected song1 to be offline after precache")
	}
}

type switchableResolver struct {
	itag   int
	url    string
	length int64
}

func (s *switchableResolver) Resolve(_ context.Context, id string) (*stream.ResolvedStream, error) {
	return &stream.ResolvedStream{
		VideoID:       id,
		URL:           s.url,
		ITag:          s.itag,
		MimeType:      "audio/mp4",
		ContentLength: s.length,
		ExpiresAt:     time.Now().Add(time.Hour),
	}, nil
}

func (s *switchableResolver) Invalidate(string) {}

func TestDiskCacheInvalidatesPartialCacheOnITagChange(t *testing.T) {
	payloadA := bytes.Repeat([]byte("A"), 1048576)
	payloadB := bytes.Repeat([]byte("B"), 900000)

	srvA := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "a.webm", time.Now(), bytes.NewReader(payloadA))
	}))
	defer srvA.Close()

	srvB := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "b.mp4", time.Now(), bytes.NewReader(payloadB))
	}))
	defer srvB.Close()

	res := &switchableResolver{itag: 251, url: srvA.URL, length: int64(len(payloadA))}
	dc, err := NewDiskCache(t.TempDir(), res, 10<<20)
	if err != nil {
		t.Fatalf("NewDiskCache: %v", err)
	}
	defer dc.Close()

	proxyURL, err := dc.StreamURL("trackX")
	if err != nil {
		t.Fatalf("StreamURL: %v", err)
	}
	// Cache partial chunk 0 with itag=251.
	req, _ := http.NewRequest(http.MethodGet, proxyURL, nil)
	req.Header.Set("Range", "bytes=0-100")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET initial: %v", err)
	}
	_ = resp.Body.Close()

	// Switch resolver to itag=18 (different format and shorter length).
	res.itag = 18
	res.url = srvB.URL
	res.length = int64(len(payloadB))

	resp2, err := http.DefaultClient.Get(proxyURL)
	if err != nil {
		t.Fatalf("GET after switch: %v", err)
	}
	got, _ := io.ReadAll(resp2.Body)
	_ = resp2.Body.Close()
	if resp2.StatusCode != http.StatusOK || !bytes.Equal(got, payloadB) {
		t.Fatalf("expected clean payloadB (%d bytes), got status=%d len=%d", len(payloadB), resp2.StatusCode, len(got))
	}
}
