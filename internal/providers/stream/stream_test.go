package stream

import (
	"context"
	"testing"
	"time"

	"bpmine/internal/providers/innertube"
)

func TestUriCachePutGetExpireAndInvalidate(t *testing.T) {
	c := NewUriCache(2)
	c.Put(&ResolvedStream{VideoID: "a", URL: "https://example.com/a", ExpiresAt: time.Now().Add(time.Hour)})
	c.Put(&ResolvedStream{VideoID: "b", URL: "https://example.com/b", ExpiresAt: time.Now().Add(time.Hour)})
	c.Put(&ResolvedStream{VideoID: "c", URL: "https://example.com/c", ExpiresAt: time.Now().Add(time.Hour)})

	if _, ok := c.Get("a"); ok {
		t.Fatalf("expected 'a' to be evicted")
	}
	if got, ok := c.Get("b"); !ok || got.URL != "https://example.com/b" {
		t.Fatalf("expected 'b', got %+v ok=%v", got, ok)
	}
	c.Invalidate("b")
	if _, ok := c.Get("b"); ok {
		t.Fatalf("expected 'b' to be invalidated")
	}
}

func TestEvalJSWithQuickJSNG(t *testing.T) {
	got, err := EvalJS(context.Background(), `(() => {
		const arr = ["c", "b", "a"];
		return arr.reverse().join("-");
	})()`)
	if err != nil {
		t.Fatalf("EvalJS: %v", err)
	}
	if got != "a-b-c" {
		t.Fatalf("got %q, want %q", got, "a-b-c")
	}
}

func TestSelectFormatCandidates(t *testing.T) {
	formats := []innertube.AdaptiveFormat{
		{ITag: 22, URL: "https://example.com/22", MimeType: "video/mp4"},
		{ITag: 18, URL: "https://example.com/18", MimeType: "video/mp4"},
	}
	adaptiveFormats := []innertube.AdaptiveFormat{
		{ITag: 251, URL: "https://example.com/251", MimeType: "audio/webm; codecs=\"opus\"", Bitrate: 128000},
	}

	got := selectFormatCandidates(innertube.ContextWebRemix(), false, formats, adaptiveFormats)
	if len(got) == 0 || got[0].ITag != 18 {
		t.Fatalf("WEB_REMIX without PO token: want first itag=18, got %+v", got)
	}

	got = selectFormatCandidates(innertube.ContextWebRemix(), true, formats, adaptiveFormats)
	if len(got) == 0 || got[0].ITag != 251 {
		t.Fatalf("WEB_REMIX with PO token: want first itag=251, got %+v", got)
	}

	got = selectFormatCandidates(innertube.ContextAndroidVR(), false, formats, adaptiveFormats)
	if len(got) == 0 || got[0].ITag != 251 {
		t.Fatalf("ANDROID_VR: want first itag=251, got %+v", got)
	}
}
