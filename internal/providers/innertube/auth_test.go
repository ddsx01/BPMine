package innertube

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestParseCookieHeaderAndSAPISIDHASH(t *testing.T) {
	auth := ParseCookieHeader("SID=abc; SAPISID=my_secret; HSID=def")
	if !auth.HasAuth() || auth.SAPISID != "my_secret" {
		t.Fatalf("unexpected auth: %+v", auth)
	}
	hdr := auth.AuthorizationHeader("https://music.youtube.com", time.Unix(1700000000, 0))
	if !strings.HasPrefix(hdr, "SAPISIDHASH 1700000000_") || len(hdr) != len("SAPISIDHASH 1700000000_")+40 {
		t.Fatalf("unexpected SAPISIDHASH header: %q", hdr)
	}
}

func TestLoadCookiesFile(t *testing.T) {
	content := strings.Join([]string{
		"# Netscape HTTP Cookie File",
		".example.com\tTRUE\t/\tTRUE\t0\tIGNORE\t1",
		"#HttpOnly_.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tval1",
		".youtube.com\tTRUE\t/\tTRUE\t0\tSAPISID\tsecret123",
	}, "\n")
	p := filepath.Join(t.TempDir(), "cookies.txt")
	if err := os.WriteFile(p, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
	auth, err := LoadCookiesFile(p)
	if err != nil {
		t.Fatalf("LoadCookiesFile: %v", err)
	}
	if !auth.HasAuth() || auth.SAPISID != "secret123" {
		t.Fatalf("unexpected auth: %+v", auth)
	}
	if strings.Contains(auth.CookieHeader, "IGNORE=") || !strings.Contains(auth.CookieHeader, "SID=val1") {
		t.Fatalf("unexpected CookieHeader: %q", auth.CookieHeader)
	}
}

func TestNewHTTPClientProxyValidation(t *testing.T) {
	if _, err := NewHTTPClient("", time.Second); err != nil {
		t.Fatalf("empty proxy: %v", err)
	}
	if _, err := NewHTTPClient("http://127.0.0.1:8080", time.Second); err != nil {
		t.Fatalf("http proxy: %v", err)
	}
	if _, err := NewHTTPClient("socks5://127.0.0.1:1080", time.Second); err != nil {
		t.Fatalf("socks5 proxy: %v", err)
	}
	if _, err := NewHTTPClient("ftp://127.0.0.1:21", time.Second); err == nil {
		t.Fatalf("expected error for unsupported scheme")
	}
}
