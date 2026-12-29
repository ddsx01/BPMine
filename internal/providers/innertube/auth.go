package innertube

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"golang.org/x/net/proxy"
)

// AuthConfig holds optional YouTube Music session cookies and SAPISID for SAPISIDHASH.
type AuthConfig struct {
	CookieHeader string
	SAPISID      string
}

// HasAuth reports whether session cookies are configured.
func (a AuthConfig) HasAuth() bool {
	return strings.TrimSpace(a.CookieHeader) != ""
}

// AuthorizationHeader builds a YouTube SAPISIDHASH header for origin at timestamp now.
func (a AuthConfig) AuthorizationHeader(origin string, now time.Time) string {
	if a.SAPISID == "" || origin == "" {
		return ""
	}
	ts := now.Unix()
	sum := sha1.Sum([]byte(fmt.Sprintf("%d %s %s", ts, a.SAPISID, origin)))
	return fmt.Sprintf("SAPISIDHASH %d_%s", ts, hex.EncodeToString(sum[:]))
}

// ParseCookieHeader extracts SAPISID (or __Secure-3PAPISID) from a raw HTTP Cookie header string.
func ParseCookieHeader(raw string) AuthConfig {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return AuthConfig{}
	}
	var sapisid, fallback string
	for _, part := range strings.Split(raw, ";") {
		k, v, ok := strings.Cut(strings.TrimSpace(part), "=")
		if !ok {
			continue
		}
		k = strings.TrimSpace(k)
		v = strings.TrimSpace(v)
		switch k {
		case "SAPISID":
			sapisid = v
		case "__Secure-3PAPISID", "__Secure-1PAPISID":
			if fallback == "" {
				fallback = v
			}
		}
	}
	if sapisid == "" {
		sapisid = fallback
	}
	return AuthConfig{
		CookieHeader: raw,
		SAPISID:      sapisid,
	}
}

// LoadCookiesFile parses a Netscape cookies.txt file and returns YouTube/Google cookies as AuthConfig.
func LoadCookiesFile(path string) (AuthConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return AuthConfig{}, err
	}
	var pairs []string
	seen := make(map[string]int)
	var sapisid, fallback string

	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "#HttpOnly_") {
			line = strings.TrimPrefix(line, "#HttpOnly_")
		} else if strings.HasPrefix(line, "#") {
			continue
		}
		fields := strings.Split(line, "\t")
		if len(fields) < 7 {
			continue
		}
		domain := strings.ToLower(strings.TrimSpace(fields[0]))
		if !isYouTubeDomain(domain) {
			continue
		}
		name := strings.TrimSpace(fields[5])
		val := strings.TrimSpace(fields[6])
		if name == "" {
			continue
		}
		switch name {
		case "SAPISID":
			sapisid = val
		case "__Secure-3PAPISID":
			fallback = val
		}
		if idx, ok := seen[name]; ok {
			pairs[idx] = name + "=" + val
		} else {
			seen[name] = len(pairs)
			pairs = append(pairs, name+"="+val)
		}
	}
	if sapisid == "" {
		sapisid = fallback
	}
	return AuthConfig{
		CookieHeader: strings.Join(pairs, "; "),
		SAPISID:      sapisid,
	}, nil
}

func isYouTubeDomain(domain string) bool {
	return domain == ".youtube.com" ||
		domain == "youtube.com" ||
		strings.HasSuffix(domain, ".youtube.com") ||
		domain == ".google.com" ||
		domain == "google.com"
}

// NewHTTPClient creates an *http.Client configured with an optional HTTP/HTTPS or SOCKS5 proxy.
func NewHTTPClient(proxyURL string, timeout time.Duration) (*http.Client, error) {
	proxyURL = strings.TrimSpace(proxyURL)
	if proxyURL == "" {
		return &http.Client{Timeout: timeout}, nil
	}
	u, err := url.Parse(proxyURL)
	if err != nil {
		return nil, fmt.Errorf("invalid proxy url: %w", err)
	}
	tr := http.DefaultTransport.(*http.Transport).Clone()
	switch strings.ToLower(u.Scheme) {
	case "http", "https":
		tr.Proxy = http.ProxyURL(u)
	case "socks5", "socks5h":
		dialer, err := proxy.FromURL(u, proxy.Direct)
		if err != nil {
			return nil, fmt.Errorf("invalid socks5 proxy: %w", err)
		}
		tr.DialContext = func(ctx context.Context, network, addr string) (net.Conn, error) {
			if cd, ok := dialer.(proxy.ContextDialer); ok {
				return cd.DialContext(ctx, network, addr)
			}
			return dialer.Dial(network, addr)
		}
	default:
		return nil, fmt.Errorf("unsupported proxy scheme %q (use http://, https://, or socks5://)", u.Scheme)
	}
	return &http.Client{
		Timeout:   timeout,
		Transport: tr,
	}, nil
}
