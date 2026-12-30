package ui

import (
	"context"
	"image"
	"image/color"
	"log/slog"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"bpmine/internal/app"
	"bpmine/internal/authflow"
	"bpmine/internal/config"
	"bpmine/internal/db/sqlc"
	"bpmine/internal/player"
	"bpmine/internal/providers/innertube"

	gioapp "gioui.org/app"
	"gioui.org/f32"
	"gioui.org/io/event"
	"gioui.org/io/key"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/clip"
	"gioui.org/widget"
	"gioui.org/widget/material"
)

// UI implements the Windows 8 / Metro UI 2D spatial compass interface for BPMine.
type UI struct {
	app *app.App
	win *gioapp.Window
	th  *material.Theme
	art *artCache
	cam *compassCamera

	// Theme state
	isDark            bool
	useDynamicAccent  bool
	hasAccentOverride bool
	accentOverride    color.NRGBA
	lastAppliedDark   bool
	hasAppliedTheme   bool

	// Shared data guarded by mu
	mu            sync.Mutex
	library       []sqlc.Song
	favorites     []sqlc.Song
	playlistNames []string
	searchResults []player.Track
	searching     bool

	// Center screen widgets
	prevBtn        widget.Clickable
	playBtn        widget.Clickable
	nextBtn        widget.Clickable
	likeBtn        widget.Clickable
	cueNorthBtn    widget.Clickable
	cueSouthBtn    widget.Clickable
	cueWestBtn     widget.Clickable
	cueEastBtn     widget.Clickable
	desktopNavBtns [5]widget.Clickable
	footerBtns     [4]widget.Clickable
	upNextBtns     [4]widget.Clickable
	libQuickBtns   [2]widget.Clickable
	miniEQBtn      widget.Clickable
	volBarTag      byte
	seekTag        byte
	sliderDragging bool

	// North screen (Queue & Playlists)
	backNorthBtn    widget.Clickable
	northList       widget.List
	queueBtns       []widget.Clickable
	queueDelBtns    []widget.Clickable
	queueDragTags   []byte
	dragQueueIdx    int
	dragQueueStartY float32
	newPlEd         widget.Editor
	newPlBtn        widget.Clickable
	togglePlBtn     widget.Clickable
	clearQueueBtn   widget.Clickable
	showNewPl       bool

	// West screen (Library & Drop-Zones)
	backWestBtn    widget.Clickable
	westList       widget.List
	westTabBtns    [3]widget.Clickable
	westActionBtns [3]widget.Clickable
	livePlayBtn    widget.Clickable
	favPlayBtn     widget.Clickable
	libTab         int
	selectedLibIdx int
	libBtns        []widget.Clickable
	libDragTags    []byte
	libDragging    bool
	libDragIdx     int
	libPressTime   time.Time
	libDragStart   f32.Point
	libDragSong    sqlc.Song
	libDropZone    int

	// East screen (Equalizer & Settings)
	backEastBtn      widget.Clickable
	eastList         widget.List
	volTag           byte
	speedTag         byte
	eqTags           [10]byte
	eqBands          [10]float32
	eqPresetName     string
	eqResetBtn       widget.Clickable
	eqPresetBtns     [4]widget.Clickable
	themeToggleBtn   widget.Clickable
	dynAccentBtn     widget.Clickable
	accentPresetBtns [6]widget.Clickable
	signInBtn        widget.Clickable
	saveSettingsBtn  widget.Clickable
	clearLogsBtn     widget.Clickable
	proxyEd          widget.Editor
	cookieEd         widget.Editor

	// South screen (Search & Explorer)
	backSouthBtn   widget.Clickable
	southList      widget.List
	searchEd       widget.Editor
	searchBtn      widget.Clickable
	searchResBtns  []widget.Clickable
	searchAddBtns  []widget.Clickable
	folderTileBtns []widget.Clickable
	folderEd       widget.Editor
	scanFolderBtn  widget.Clickable

	lastFrameTime time.Time
	keyTag        byte
}

// New creates a new Metro UI bound to app and win.
func New(a *app.App, win *gioapp.Window) *UI {
	th := material.NewTheme()
	u := &UI{
		app:              a,
		win:              win,
		th:               th,
		art:              newArtCache(),
		cam:              newCompassCamera(),
		isDark:           true,
		useDynamicAccent: true,
		dragQueueIdx:     -1,
		libDragIdx:       -1,
		eqPresetName:     "Studio Flat",
		eqBands:          [10]float32{0.62, 0.56, 0.44, 0.36, 0.44, 0.52, 0.62, 0.66, 0.56, 0.46},
	}
	u.northList.Axis = layout.Vertical
	u.westList.Axis = layout.Vertical
	u.eastList.Axis = layout.Vertical
	u.southList.Axis = layout.Vertical
	u.searchEd.SingleLine = true
	u.searchEd.Submit = true
	u.newPlEd.SingleLine = true
	u.proxyEd.SingleLine = true
	u.cookieEd.SingleLine = true
	u.folderEd.SingleLine = true

	if a.Config != nil {
		cfg := a.Config.Get()
		u.proxyEd.SetText(cfg.ProxyURL)
		u.cookieEd.SetText(cfg.YouTubeCookiesPath)
	}
	u.refreshLibrary()
	return u
}

func (u *UI) activeColors() ThemeColors {
	c := DarkTheme
	if !u.isDark {
		c = LightTheme
	}
	if u.useDynamicAccent && u.app.Player != nil {
		snap := u.app.Player.Snapshot()
		if snap.Current != nil {
			if ac, ok := u.art.accent(snap.Current.ThumbnailURL); ok {
				c.Accent = ac
				c.AccentFg = accentFgFor(ac)
				return c
			}
		}
	}
	if u.hasAccentOverride {
		c.Accent = u.accentOverride
		c.AccentFg = accentFgFor(c.Accent)
	}
	return c
}

func (u *UI) applySystemBarColors() {
	if u.win == nil {
		return
	}
	c := u.activeColors()
	u.win.Option(gioapp.StatusColor(c.Bg), gioapp.NavigationColor(c.Bg))
	u.lastAppliedDark = u.isDark
	u.hasAppliedTheme = true
}

// Shell wraps UI with the window event loop expected by cmd/desktop and cmd/android.
type Shell struct {
	app *app.App
	ui  *UI
}

// NewShell creates a Shell for the given App.
func NewShell(a *app.App) *Shell {
	return &Shell{app: a}
}

// Run executes the Gio event loop on win until destroyed.
func (s *Shell) Run(win *gioapp.Window) error {
	s.ui = New(s.app, win)
	unsub := s.app.Player.Subscribe(func(player.Snapshot) {
		win.Invalidate()
	})
	defer unsub()

	var ops op.Ops
	for {
		switch e := win.Event().(type) {
		case gioapp.DestroyEvent:
			return e.Err
		case gioapp.FrameEvent:
			ops.Reset()
			gtx := layout.Context{
				Ops:         &ops,
				Now:         e.Now,
				Source:      e.Source,
				Metric:      e.Metric,
				Constraints: layout.Exact(e.Size),
			}
			safeInset := layout.Inset{
				Top:    e.Insets.Top,
				Bottom: e.Insets.Bottom,
				Left:   e.Insets.Left,
				Right:  e.Insets.Right,
			}
			s.ui.Frame(gtx, safeInset)
			e.Frame(gtx.Ops)
		}
	}
}

// Layout renders one immediate-mode frame with zero insets.
func (u *UI) Layout(gtx layout.Context) layout.Dimensions {
	return u.Frame(gtx, layout.Inset{})
}

// Frame draws one immediate-mode frame of the 2D spatial compass UI.
func (u *UI) Frame(gtx layout.Context, insets layout.Inset) layout.Dimensions {
	if !u.hasAppliedTheme || u.lastAppliedDark != u.isDark {
		u.applySystemBarColors()
	}

	colors := u.activeColors()
	fullSize := gtx.Constraints.Max
	fillSolid(gtx.Ops, image.Rect(0, 0, fullSize.X, fullSize.Y), colors.Bg)

	isDesktop := float32(fullSize.X)/gtx.Metric.PxPerDp >= 860

	// Handle desktop keyboard shortcuts (Escape -> Center, Space -> Play/Pause)
	u.handleKeys(gtx)

	// Step spring camera
	var dt float32 = 0.016
	if !u.lastFrameTime.IsZero() {
		dt = float32(gtx.Now.Sub(u.lastFrameTime).Seconds())
	}
	u.lastFrameTime = gtx.Now
	if u.cam.step(dt) {
		gtx.Execute(op.InvalidateCmd{})
	}

	snap := u.app.Player.Snapshot()
	// Render only visible screens offset by camera position
	for _, s := range u.cam.visibleScreens() {
		sx, sy := s.Coords()
		ox := int((sx - u.cam.posX) * float32(fullSize.X))
		oy := int((sy - u.cam.posY) * float32(fullSize.Y))
		tr := op.Offset(image.Pt(ox, oy)).Push(gtx.Ops)
		cl := clip.Rect(image.Rect(0, 0, fullSize.X, fullSize.Y)).Push(gtx.Ops)
		cgtx := gtx
		cgtx.Constraints = layout.Exact(fullSize)
		insets.Layout(cgtx, func(gtx layout.Context) layout.Dimensions {
			switch s {
			case ScreenCenter:
				return u.layoutScreenCenter(gtx, colors, snap, isDesktop)
			case ScreenNorth:
				return u.layoutScreenNorth(gtx, colors, snap, isDesktop)
			case ScreenWest:
				return u.layoutScreenWest(gtx, colors, isDesktop)
			case ScreenEast:
				return u.layoutScreenEast(gtx, colors, snap, isDesktop)
			case ScreenSouth:
				return u.layoutScreenSouth(gtx, colors, isDesktop)
			}
			return layout.Dimensions{}
		})
		cl.Pop()
		tr.Pop()
	}

	// Topmost PassOp compass drag gesture tracker (disabled while dragging a library tile, reordering queue, or adjusting sliders)
	u.cam.updateGesture(gtx, image.Rect(0, 0, fullSize.X, fullSize.Y), u.libDragging || u.dragQueueIdx >= 0 || u.sliderDragging)

	return layout.Dimensions{Size: fullSize}
}

func (u *UI) handleKeys(gtx layout.Context) {
	event.Op(gtx.Ops, &u.keyTag)
	for {
		ev, ok := gtx.Event(
			key.Filter{Name: key.NameEscape},
			key.Filter{Name: key.NameSpace},
		)
		if !ok {
			break
		}
		ke, ok := ev.(key.Event)
		if !ok || ke.State != key.Press {
			continue
		}
		switch ke.Name {
		case key.NameEscape:
			u.cam.goTo(ScreenCenter)
		case key.NameSpace:
			_ = u.app.Player.TogglePlayPause()
		}
	}
}

func (u *UI) refreshLibrary() {
	if u.app.DB == nil {
		return
	}
	go func() {
		ctx := context.Background()
		remote, _ := u.app.DB.Queries.ListRemoteSongsByDateDesc(ctx)
		localSongs, _ := u.app.DB.Queries.ListLocalSongs(ctx)
		favs, _ := u.app.DB.Queries.ListFavorites(ctx)
		pls, _ := u.app.DB.Queries.ListPlaylists(ctx)

		all := make([]sqlc.Song, 0, len(remote)+len(localSongs))
		all = append(all, remote...)
		all = append(all, localSongs...)
		names := make([]string, 0, len(pls))
		for _, p := range pls {
			names = append(names, p.Name)
		}

		u.mu.Lock()
		u.library = all
		u.favorites = favs
		u.playlistNames = names
		u.mu.Unlock()
		if u.win != nil {
			u.win.Invalidate()
		}
	}()
}

func (u *UI) runSearch(q string) {
	q = strings.TrimSpace(q)
	if q == "" || u.app.Innertube == nil {
		return
	}
	u.mu.Lock()
	u.searching = true
	u.mu.Unlock()
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		res, err := u.app.Innertube.Search(ctx, q, innertube.FilterSong, "")
		tracks := make([]player.Track, 0)
		if err != nil {
			slog.Warn("search error", "q", q, "err", err)
		} else if res != nil {
			for _, it := range res.Songs {
				names := make([]string, 0, len(it.Artists))
				for _, a := range it.Artists {
					if a.Name != "" {
						names = append(names, a.Name)
					}
				}
				tracks = append(tracks, player.Track{
					ID:           it.ID,
					Title:        it.Title,
					Artists:      strings.Join(names, ", "),
					DurationMs:   it.DurationMs,
					ThumbnailURL: it.ThumbnailURL,
					Explicit:     it.Explicit,
				})
			}
		}
		u.mu.Lock()
		u.searchResults = tracks
		u.searching = false
		u.mu.Unlock()
		if u.win != nil {
			u.win.Invalidate()
		}
	}()
}

func (u *UI) startYouTubeSignIn() {
	if u.app.Config == nil {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
		defer cancel()
		profileDir := filepath.Join(filepath.Dir(u.app.Config.Path()), "browser_profile")
		header, err := authflow.SignIn(ctx, profileDir)
		if err != nil {
			slog.Error("YouTube sign-in failed", "err", err)
			return
		}
		_ = u.app.Config.Update(func(c *config.Config) {
			c.YouTubeCookieHeader = header
		})
		if u.win != nil {
			u.win.Invalidate()
		}
	}()
}

func (u *UI) saveSettings() {
	if u.app.Config == nil {
		return
	}
	proxy := strings.TrimSpace(u.proxyEd.Text())
	cookiePath := strings.TrimSpace(u.cookieEd.Text())
	_ = u.app.Config.Update(func(c *config.Config) {
		c.ProxyURL = proxy
		c.YouTubeCookiesPath = cookiePath
	})
}
