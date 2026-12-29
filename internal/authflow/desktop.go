//go:build (windows || linux) && !android

package authflow

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"golang.org/x/net/websocket"
)

type cdpTarget struct {
	Type                 string `json:"type"`
	URL                  string `json:"url"`
	WebSocketDebuggerURL string `json:"webSocketDebuggerUrl"`
}

// SignIn opens an isolated Edge/Chrome/Brave app popup window for YouTube Music sign-in,
// waits until the browser lands on music.youtube.com with session cookies (including HttpOnly),
// closes the popup, and returns the assembled Cookie header.
func SignIn(ctx context.Context, profileDir string) (string, error) {
	browser := findChromiumBrowser()
	if browser == "" {
		return "", errors.New("no Chromium browser found (install Edge, Chrome, or Brave)")
	}
	if profileDir == "" {
		profileDir = os.TempDir()
	}
	userDataDir := filepath.Join(profileDir, "auth-profile")
	if err := os.MkdirAll(userDataDir, 0o700); err != nil {
		return "", err
	}

	port, err := pickFreePort()
	if err != nil {
		return "", err
	}

	args := []string{
		"--app=" + LoginURL,
		"--user-data-dir=" + userDataDir,
		fmt.Sprintf("--remote-debugging-port=%d", port),
		"--remote-allow-origins=*",
		"--no-first-run",
		"--no-default-browser-check",
		"--window-size=500,720",
	}
	cmd := exec.CommandContext(ctx, browser, args...)
	if err := cmd.Start(); err != nil {
		return "", fmt.Errorf("launch browser: %w", err)
	}
	defer func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		_ = cmd.Wait()
	}()

	exited := make(chan struct{})
	go func() {
		_ = cmd.Wait()
		close(exited)
	}()

	targetsURL := fmt.Sprintf("http://127.0.0.1:%d/json", port)
	httpClient := &http.Client{Timeout: 2 * time.Second}
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-exited:
			return "", errors.New("sign-in window closed before completing login")
		case <-ticker.C:
			target, ok := findMusicTarget(httpClient, targetsURL)
			if !ok || target.WebSocketDebuggerURL == "" {
				continue
			}
			cookies, err := fetchAllCookiesCDP(target.WebSocketDebuggerURL)
			if err != nil {
				slog.Warn("authflow CDP cookie fetch failed", "err", err)
				continue
			}
			header, cookieMap := buildCookieHeader(cookies)
			if strings.HasPrefix(target.URL, "https://music.youtube.com") && hasYouTubeSession(cookieMap) {
				slog.Info("authflow captured YouTube Music session", "cookies", len(cookieMap))
				return header, nil
			}
		}
	}
}

func findMusicTarget(client *http.Client, targetsURL string) (cdpTarget, bool) {
	resp, err := client.Get(targetsURL)
	if err != nil {
		return cdpTarget{}, false
	}
	defer resp.Body.Close()

	var targets []cdpTarget
	if err := json.NewDecoder(resp.Body).Decode(&targets); err != nil {
		return cdpTarget{}, false
	}
	for _, t := range targets {
		if t.Type == "page" && strings.HasPrefix(t.URL, "https://music.youtube.com") && t.WebSocketDebuggerURL != "" {
			return t, true
		}
	}
	for _, t := range targets {
		if t.Type == "page" && t.WebSocketDebuggerURL != "" {
			return t, true
		}
	}
	return cdpTarget{}, false
}

func fetchAllCookiesCDP(wsURL string) ([]cdpCookie, error) {
	ws, err := websocket.Dial(wsURL, "", "http://127.0.0.1/")
	if err != nil {
		return nil, err
	}
	defer ws.Close()
	_ = ws.SetDeadline(time.Now().Add(3 * time.Second))

	req := map[string]any{
		"id":     1,
		"method": "Storage.getCookies",
	}
	if err := websocket.JSON.Send(ws, req); err != nil {
		return nil, err
	}
	for range 10 {
		var resp struct {
			ID     int `json:"id"`
			Result struct {
				Cookies []cdpCookie `json:"cookies"`
			} `json:"result"`
		}
		if err := websocket.JSON.Receive(ws, &resp); err != nil {
			return nil, err
		}
		if resp.ID == 1 {
			return resp.Result.Cookies, nil
		}
	}
	return nil, errors.New("timed out waiting for CDP Storage.getCookies reply")
}

func pickFreePort() (int, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	port := ln.Addr().(*net.TCPAddr).Port
	_ = ln.Close()
	return port, nil
}

func findChromiumBrowser() string {
	if runtime.GOOS == "windows" {
		candidates := []string{
			filepath.Join(os.Getenv("ProgramFiles(x86)"), "Microsoft", "Edge", "Application", "msedge.exe"),
			filepath.Join(os.Getenv("ProgramFiles"), "Microsoft", "Edge", "Application", "msedge.exe"),
			filepath.Join(os.Getenv("ProgramFiles"), "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(os.Getenv("ProgramFiles(x86)"), "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(os.Getenv("LocalAppData"), "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(os.Getenv("ProgramFiles"), "BraveSoftware", "Brave-Browser", "Application", "brave.exe"),
			filepath.Join(os.Getenv("LocalAppData"), "BraveSoftware", "Brave-Browser", "Application", "brave.exe"),
		}
		for _, p := range candidates {
			if p != "" {
				if _, err := os.Stat(p); err == nil {
					return p
				}
			}
		}
		for _, name := range []string{"msedge.exe", "chrome.exe", "brave.exe"} {
			if p, err := exec.LookPath(name); err == nil {
				return p
			}
		}
		return ""
	}
	for _, name := range []string{"chromium", "chromium-browser", "google-chrome", "microsoft-edge", "brave-browser"} {
		if p, err := exec.LookPath(name); err == nil {
			return p
		}
	}
	return ""
}
