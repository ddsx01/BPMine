package ui

import (
	"context"
	"fmt"
	"image/color"
	"strings"
	"sync"

	"bpmine/internal/app"
	"bpmine/internal/audio"
	"bpmine/internal/authflow"
	"bpmine/internal/config"
	"bpmine/internal/player"
	"bpmine/internal/providers/innertube"

	gioapp "gioui.org/app"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/clip"
	"gioui.org/op/paint"
	"gioui.org/unit"
	"gioui.org/widget"
	"gioui.org/widget/material"
)

type tab int

const (
	tabHome tab = iota
	tabSearch
	tabLibrary
	tabQueue
	tabSettings
	tabLogs
)

// Shell renders the Stage-1 minimalist Gio Material UI for BPMine.
type Shell struct {
	App *app.App
	th  *material.Theme
	win *gioapp.Window

	currentTab tab
	tabBtns    [6]widget.Clickable

	searchEditor widget.Editor
	searchBtn    widget.Clickable

	playPauseBtn widget.Clickable
	prevBtn      widget.Clickable
	nextBtn      widget.Clickable

	cookiesPathEditor widget.Editor
	cookieHdrEditor   widget.Editor
	proxyEditor       widget.Editor
	signInBtn         widget.Clickable
	signOutBtn        widget.Clickable
	saveSettingsBtn   widget.Clickable
	signingIn         bool
	settingsStatus    string

	mu            sync.Mutex
	searchStatus  string
	searchResults []innertube.SongItem
	resultBtns    []widget.Clickable
	list          widget.List
	logsList      widget.List
	queueList     widget.List
	navList       widget.List
	settingsList  widget.List
}


// NewShell creates a new Gio Shell bound to a.
func NewShell(a *app.App) *Shell {
	th := material.NewTheme()
	th.Palette.ContrastBg = color.NRGBA{R: 0x3F, G: 0x6E, B: 0x56, A: 0xFF}
	s := &Shell{
		App: a,
		th:  th,
	}
	s.searchEditor.SingleLine = true
	s.searchEditor.Submit = true
	s.cookiesPathEditor.SingleLine = true
	s.cookieHdrEditor.SingleLine = true
	s.proxyEditor.SingleLine = true
	cfg := a.Config.Get()
	s.cookiesPathEditor.SetText(cfg.YouTubeCookiesPath)
	s.cookieHdrEditor.SetText(cfg.YouTubeCookieHeader)
	s.proxyEditor.SetText(cfg.ProxyURL)
	s.list.List.Axis = layout.Vertical
	s.logsList.List.Axis = layout.Vertical
	s.queueList.List.Axis = layout.Vertical
	s.navList.List.Axis = layout.Horizontal
	s.settingsList.List.Axis = layout.Vertical
	return s
}

// Run runs the Gio window event loop until closed.
func (s *Shell) Run(w *gioapp.Window) error {
	s.win = w
	unsub := s.App.Player.Subscribe(func(player.Snapshot) {
		w.Invalidate()
	})
	defer unsub()

	var ops op.Ops
	for {
		switch e := w.Event().(type) {
		case gioapp.DestroyEvent:
			return e.Err
		case gioapp.FrameEvent:
			gtx := gioapp.NewContext(&ops, e)
			layout.Inset{
				Top:    e.Insets.Top,
				Bottom: e.Insets.Bottom,
				Left:   e.Insets.Left,
				Right:  e.Insets.Right,
			}.Layout(gtx, s.layout)
			e.Frame(gtx.Ops)
		}
	}
}

func (s *Shell) layout(gtx layout.Context) layout.Dimensions {
	labels := [6]string{"Home", "Search", "Library", "Queue", "Settings", "Logs"}
	for i := range s.tabBtns {
		if s.tabBtns[i].Clicked(gtx) {
			s.currentTab = tab(i)
		}
	}
	if s.playPauseBtn.Clicked(gtx) {
		_ = s.App.Player.TogglePlayPause()
	}
	if s.prevBtn.Clicked(gtx) {
		go func() {
			_ = s.App.Player.Prev(context.Background())
		}()
	}
	if s.nextBtn.Clicked(gtx) {
		go func() {
			_ = s.App.Player.Next(context.Background())
		}()
	}

	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return s.layoutNav(gtx, labels)
		}),
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			return layout.UniformInset(unit.Dp(12)).Layout(gtx, s.layoutContent)
		}),
		layout.Rigid(s.layoutPlayerBar),
	)
}

func (s *Shell) layoutNav(gtx layout.Context, labels [6]string) layout.Dimensions {
	return layout.UniformInset(unit.Dp(8)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return s.navList.List.Layout(gtx, len(labels), func(gtx layout.Context, i int) layout.Dimensions {
			btn := material.Button(s.th, &s.tabBtns[i], labels[i])
			btn.Inset = layout.Inset{Top: unit.Dp(8), Bottom: unit.Dp(8), Left: unit.Dp(10), Right: unit.Dp(10)}
			if tab(i) != s.currentTab {
				btn.Background = color.NRGBA{R: 0x33, G: 0x35, B: 0x2F, A: 0xFF}
			}
			return layout.Inset{Right: unit.Dp(6)}.Layout(gtx, btn.Layout)
		})
	})
}

func (s *Shell) layoutContent(gtx layout.Context) layout.Dimensions {
	switch s.currentTab {
	case tabSearch:
		return s.layoutSearch(gtx)
	case tabQueue:
		return s.layoutQueue(gtx)
	case tabLogs:
		return s.layoutLogs(gtx)
	case tabSettings:
		return s.layoutSettings(gtx)
	case tabLibrary:
		return material.Body1(s.th, "Library (Favorites, Local, Offline, Playlists) — SQLite FTS5 ready.").Layout(gtx)
	default:
		return material.H6(s.th, "BPMine — Cross-Platform Music Player (Go 1.27 + Gio)").Layout(gtx)
	}
}

func (s *Shell) layoutSearch(gtx layout.Context) layout.Dimensions {
	submitted := false
	for {
		ev, ok := s.searchEditor.Update(gtx)
		if !ok {
			break
		}
		if _, isSubmit := ev.(widget.SubmitEvent); isSubmit {
			submitted = true
		}
	}
	if s.searchBtn.Clicked(gtx) || submitted {
		q := strings.TrimSpace(s.searchEditor.Text())
		if q != "" {
			s.startSearch(q)
		}
	}

	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					ed := material.Editor(s.th, &s.searchEditor, "Search YouTube Music...")
					return layout.UniformInset(unit.Dp(6)).Layout(gtx, ed.Layout)
				}),
				layout.Rigid(material.Button(s.th, &s.searchBtn, "Search").Layout),
			)
		}),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			s.mu.Lock()
			st := s.searchStatus
			s.mu.Unlock()
			if st == "" {
				return layout.Dimensions{}
			}
			return layout.Inset{Top: unit.Dp(4), Bottom: unit.Dp(8)}.Layout(gtx, material.Body2(s.th, st).Layout)
		}),
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			s.mu.Lock()
			items := s.searchResults
			btns := s.resultBtns
			s.mu.Unlock()
			return material.List(s.th, &s.list).Layout(gtx, len(items), func(gtx layout.Context, i int) layout.Dimensions {
				it := items[i]
				if btns[i].Clicked(gtx) {
					go func(sel int) {
						queue := make([]player.Track, len(items))
						for j, x := range items {
							queue[j] = player.Track{
								ID:           x.ID,
								Title:        x.Title,
								Artists:      x.ArtistsText(),
								DurationMs:   x.DurationMs,
								ThumbnailURL: x.ThumbnailURL,
							}
						}
						if err := s.App.Player.PlayQueue(context.Background(), queue, sel); err != nil {
							s.App.Logger.Error("PlayQueue failed", "err", err)
						}
					}(i)
				}
				return layout.Inset{Bottom: unit.Dp(6)}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					label := fmt.Sprintf("%s — %s (%s)", it.Title, it.ArtistsText(), it.DurationText)
					return material.Button(s.th, &btns[i], label).Layout(gtx)
				})
			})
		}),
	)
}

func (s *Shell) startSearch(query string) {
	s.mu.Lock()
	s.searchStatus = "Searching..."
	s.mu.Unlock()
	go func() {
		res, err := s.App.Innertube.Search(context.Background(), query, innertube.FilterSong, "")
		s.mu.Lock()
		if err != nil {
			s.searchStatus = "Error: " + err.Error()
			s.searchResults = nil
			s.resultBtns = nil
		} else {
			s.searchResults = res.Songs
			s.resultBtns = make([]widget.Clickable, len(res.Songs))
			s.searchStatus = fmt.Sprintf("Found %d songs", len(res.Songs))
		}
		s.mu.Unlock()
		if s.win != nil {
			s.win.Invalidate()
		}
	}()
}

func (s *Shell) layoutQueue(gtx layout.Context) layout.Dimensions {
	snap := s.App.Player.Snapshot()
	if len(snap.Queue) == 0 {
		return material.Body1(s.th, "Queue is empty.").Layout(gtx)
	}
	return material.List(s.th, &s.queueList).Layout(gtx, len(snap.Queue), func(gtx layout.Context, i int) layout.Dimensions {
		tr := snap.Queue[i]
		prefix := "  "
		if i == snap.Index {
			prefix = "▶ "
		}
		return material.Body1(s.th, prefix+tr.Title+" — "+tr.Artists).Layout(gtx)
	})
}

func (s *Shell) layoutLogs(gtx layout.Context) layout.Dimensions {
	entries := s.App.Logs.Entries()
	return material.List(s.th, &s.logsList).Layout(gtx, len(entries), func(gtx layout.Context, i int) layout.Dimensions {
		return material.Caption(s.th, entries[len(entries)-1-i].String()).Layout(gtx)
	})
}

func (s *Shell) layoutSettings(gtx layout.Context) layout.Dimensions {
	if s.signInBtn.Clicked(gtx) && !s.signingIn {
		s.signingIn = true
		s.settingsStatus = "Waiting for sign-in window..."
		profileDir := ""
		if s.App.Config != nil {
			profileDir = strings.TrimSuffix(s.App.Config.Path(), `\config.json`)
			profileDir = strings.TrimSuffix(profileDir, `/config.json`)
		}
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*60*1e9)
			defer cancel()
			cookies, err := authflow.SignIn(ctx, profileDir)
			s.mu.Lock()
			s.signingIn = false
			if err != nil {
				s.settingsStatus = "Sign-in error: " + err.Error()
			} else if err := s.App.Config.Update(func(c *config.Config) {
				c.YouTubeCookiesPath = ""
				c.YouTubeCookieHeader = cookies
			}); err != nil {
				s.settingsStatus = "Save error: " + err.Error()
			} else {
				s.cookieHdrEditor.SetText(cookies)
				s.cookiesPathEditor.SetText("")
				s.settingsStatus = "Signed in to YouTube Music!"
			}
			s.mu.Unlock()
			if s.win != nil {
				s.win.Invalidate()
			}
		}()
	}

	if s.signOutBtn.Clicked(gtx) {
		profileDir := strings.TrimSuffix(s.App.Config.Path(), `\config.json`)
		profileDir = strings.TrimSuffix(profileDir, `/config.json`)
		_ = authflow.SignOut(profileDir)
		_ = s.App.Config.Update(func(c *config.Config) {
			c.YouTubeCookiesPath = ""
			c.YouTubeCookieHeader = ""
		})
		s.cookieHdrEditor.SetText("")
		s.cookiesPathEditor.SetText("")
		s.settingsStatus = "Signed out."
	}

	if s.saveSettingsBtn.Clicked(gtx) {
		cookiesPath := strings.TrimSpace(s.cookiesPathEditor.Text())
		cookieHdr := strings.TrimSpace(s.cookieHdrEditor.Text())
		proxyURL := strings.TrimSpace(s.proxyEditor.Text())
		if err := s.App.Config.Update(func(c *config.Config) {
			c.YouTubeCookiesPath = cookiesPath
			c.YouTubeCookieHeader = cookieHdr
			c.ProxyURL = proxyURL
		}); err != nil {
			s.settingsStatus = "Save error: " + err.Error()
		} else {
			s.settingsStatus = "Saved and applied."
		}
	}

	bytesUsed, count := s.App.Cache.Stats()
	cfg := s.App.Config.Get()
	auth := s.App.Innertube.Auth()
	authStatus := "anonymous"
	if auth.HasAuth() {
		if auth.SAPISID != "" {
			authStatus = "signed in (SAPISID)"
		} else {
			authStatus = "cookies loaded (no SAPISID)"
		}
	}
	proxyStatus := "none"
	if cfg.ProxyURL != "" {
		proxyStatus = cfg.ProxyURL
	}
	summary := fmt.Sprintf("Theme: %s | Auth: %s | Proxy: %s\nCache: %.2f MiB (%d songs) / %.0f MiB",
		cfg.ThemeMode, authStatus, proxyStatus,
		float64(bytesUsed)/(1024*1024), count, float64(cfg.AudioCacheMaxBytes)/(1024*1024))

	s.mu.Lock()
	st := s.settingsStatus
	signingIn := s.signingIn
	s.mu.Unlock()

	signInLabel := "Sign in to YouTube Music"
	if signingIn {
		signInLabel = "Signing in..."
	}

	return material.List(s.th, &s.settingsList).Layout(gtx, 1, func(gtx layout.Context, _ int) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
			layout.Rigid(material.Body1(s.th, summary).Layout),
			layout.Rigid(layout.Spacer{Height: unit.Dp(12)}.Layout),
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
					layout.Rigid(material.Button(s.th, &s.signInBtn, signInLabel).Layout),
					layout.Rigid(layout.Spacer{Width: unit.Dp(8)}.Layout),
					layout.Rigid(material.Button(s.th, &s.signOutBtn, "Sign out").Layout),
				)
			}),
			layout.Rigid(layout.Spacer{Height: unit.Dp(12)}.Layout),
			layout.Rigid(material.Caption(s.th, "Advanced — YouTube cookies.txt path (optional):").Layout),
			layout.Rigid(material.Editor(s.th, &s.cookiesPathEditor, `C:\path\to\cookies.txt`).Layout),
			layout.Rigid(layout.Spacer{Height: unit.Dp(8)}.Layout),
			layout.Rigid(material.Caption(s.th, "YouTube Cookie header (optional, used if path empty):").Layout),
			layout.Rigid(material.Editor(s.th, &s.cookieHdrEditor, "SID=...; SAPISID=...").Layout),
			layout.Rigid(layout.Spacer{Height: unit.Dp(8)}.Layout),
			layout.Rigid(material.Caption(s.th, "Proxy URL (http://, https://, or socks5://):").Layout),
			layout.Rigid(material.Editor(s.th, &s.proxyEditor, "socks5://127.0.0.1:1080").Layout),
			layout.Rigid(layout.Spacer{Height: unit.Dp(10)}.Layout),
			layout.Rigid(material.Button(s.th, &s.saveSettingsBtn, "Save").Layout),
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				if st == "" {
					return layout.Dimensions{}
				}
				return layout.Inset{Top: unit.Dp(6)}.Layout(gtx, material.Body2(s.th, st).Layout)
			}),
		)
	})
}

func (s *Shell) layoutPlayerBar(gtx layout.Context) layout.Dimensions {
	snap := s.App.Player.Snapshot()
	barColor := color.NRGBA{R: 0x22, G: 0x24, B: 0x20, A: 0xFF}
	rect := clip.Rect{Max: gtx.Constraints.Max}.Push(gtx.Ops)
	_ = rect
	defer func() {
		rect.Pop()
	}()
	paint.FillShape(gtx.Ops, barColor, clip.Rect{Max: gtx.Constraints.Max}.Op())

	title := "Nothing playing"
	if snap.Current != nil {
		title = snap.Current.Title
		if snap.Current.Artists != "" {
			title += " — " + snap.Current.Artists
		}
	}
	statusLine := fmt.Sprintf("%s  %02d:%02d / %02d:%02d",
		snap.Status.String(),
		int(snap.Position.Minutes()), int(snap.Position.Seconds())%60,
		int(snap.Duration.Minutes()), int(snap.Duration.Seconds())%60,
	)
	if snap.ErrMessage != "" {
		statusLine = "Error: " + snap.ErrMessage
	}
	playLbl := "Play"
	if snap.Status == audio.StatusPlaying {
		playLbl = "Pause"
	}

	return layout.UniformInset(unit.Dp(10)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						lbl := material.Body1(s.th, title)
						lbl.Color = color.NRGBA{R: 0xE9, G: 0xE6, B: 0xDE, A: 0xFF}
						return lbl.Layout(gtx)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						lbl := material.Caption(s.th, statusLine)
						if snap.ErrMessage != "" {
							lbl.Color = color.NRGBA{R: 0xFF, G: 0x77, B: 0x77, A: 0xFF}
						} else {
							lbl.Color = color.NRGBA{R: 0xAA, G: 0xA6, B: 0x9C, A: 0xFF}
						}
						return lbl.Layout(gtx)
					}),
				)
			}),
			layout.Rigid(material.Button(s.th, &s.prevBtn, "|<").Layout),
			layout.Rigid(layout.Spacer{Width: unit.Dp(6)}.Layout),
			layout.Rigid(material.Button(s.th, &s.playPauseBtn, playLbl).Layout),
			layout.Rigid(layout.Spacer{Width: unit.Dp(6)}.Layout),
			layout.Rigid(material.Button(s.th, &s.nextBtn, ">|").Layout),
		)
	})
}
