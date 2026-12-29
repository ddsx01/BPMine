package authflow

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// LoginURL opens Google Sign-In and redirects back to YouTube Music once authenticated.
const LoginURL = "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F"

type cdpCookie struct {
	Name   string `json:"name"`
	Value  string `json:"value"`
	Domain string `json:"domain"`
}

// isYouTubeAuthDomain reports whether a cookie domain belongs to YouTube or Google auth.
func isYouTubeAuthDomain(domain string) bool {
	d := strings.ToLower(strings.TrimSpace(domain))
	return d == ".youtube.com" ||
		d == "youtube.com" ||
		strings.HasSuffix(d, ".youtube.com") ||
		d == ".google.com" ||
		d == "google.com"
}

// buildCookieHeader filters cookies for YouTube/Google domains and formats a Cookie header.
func buildCookieHeader(cookies []cdpCookie) (string, map[string]string) {
	vals := make(map[string]string)
	for _, c := range cookies {
		if c.Name == "" || !isYouTubeAuthDomain(c.Domain) {
			continue
		}
		vals[c.Name] = c.Value
	}
	if len(vals) == 0 {
		return "", vals
	}
	names := make([]string, 0, len(vals))
	for k := range vals {
		names = append(names, k)
	}
	sort.Strings(names)
	parts := make([]string, len(names))
	for i, k := range names {
		parts[i] = k + "=" + vals[k]
	}
	return strings.Join(parts, "; "), vals
}

// hasYouTubeSession returns true when the cookie map contains a valid signed-in YouTube session.
func hasYouTubeSession(cookies map[string]string) bool {
	hasAPI := cookies["SAPISID"] != "" || cookies["__Secure-3PAPISID"] != "" || cookies["__Secure-1PAPISID"] != ""
	hasSID := cookies["SID"] != "" || cookies["__Secure-3PSID"] != "" || cookies["__Secure-1PSID"] != ""
	return hasAPI && hasSID
}

// SignOut removes the saved in-app browser auth profile directory.
func SignOut(profileDir string) error {
	if profileDir == "" {
		return nil
	}
	return os.RemoveAll(filepath.Join(profileDir, "auth-profile"))
}
