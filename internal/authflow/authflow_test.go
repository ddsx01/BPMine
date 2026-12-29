package authflow

import (
	"strings"
	"testing"
)

func TestBuildCookieHeaderAndHasSession(t *testing.T) {
	cookies := []cdpCookie{
		{Name: "IGNORE", Value: "x", Domain: ".example.com"},
		{Name: "SID", Value: "sid_val", Domain: ".youtube.com"},
		{Name: "SAPISID", Value: "api_val", Domain: ".google.com"},
	}
	hdr, m := buildCookieHeader(cookies)
	if strings.Contains(hdr, "IGNORE=") {
		t.Fatalf("expected non-google cookie to be filtered out: %q", hdr)
	}
	if hdr != "SAPISID=api_val; SID=sid_val" {
		t.Fatalf("unexpected header: %q", hdr)
	}
	if !hasYouTubeSession(m) {
		t.Fatalf("expected valid YouTube session")
	}
	delete(m, "SAPISID")
	if hasYouTubeSession(m) {
		t.Fatalf("expected invalid session without SAPISID")
	}
}
