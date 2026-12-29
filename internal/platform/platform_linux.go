//go:build linux && !android

package platform

import (
	"context"

	"bpmine/internal/audio"
	"bpmine/internal/player"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/prop"
)

const (
	mprisBusName = "org.mpris.MediaPlayer2.bpmine"
	mprisPath    = "/org/mpris/MediaPlayer2"
)

type mprisAdapter struct {
	conn  *dbus.Conn
	ctrl  *player.Controller
	props *prop.Properties
}

// NewDefault returns the Linux MPRIS2 D-Bus media adapter (pure Go, zero CGO).
func NewDefault() Adapter {
	return &mprisAdapter{}
}

func (m *mprisAdapter) Start(_ context.Context, ctrl *player.Controller) error {
	m.ctrl = ctrl
	conn, err := dbus.SessionBus()
	if err != nil {
		return nil // gracefully ignore when no session bus is present
	}
	m.conn = conn
	if err := conn.Export(m, mprisPath, "org.mpris.MediaPlayer2.Player"); err != nil {
		return nil
	}
	reply, err := conn.RequestName(mprisBusName, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		return nil
	}
	propsSpec := map[string]map[string]*prop.Prop{
		"org.mpris.MediaPlayer2.Player": {
			"PlaybackStatus": {Value: "Stopped", Writable: false, Emit: prop.EmitTrue},
			"Metadata":       {Value: map[string]dbus.Variant{}, Writable: false, Emit: prop.EmitTrue},
			"CanGoNext":      {Value: true, Writable: false, Emit: prop.EmitTrue},
			"CanGoPrevious":  {Value: true, Writable: false, Emit: prop.EmitTrue},
			"CanPlay":        {Value: true, Writable: false, Emit: prop.EmitTrue},
			"CanPause":       {Value: true, Writable: false, Emit: prop.EmitTrue},
			"CanControl":     {Value: true, Writable: false, Emit: prop.EmitTrue},
		},
	}
	m.props, _ = prop.Export(conn, mprisPath, propsSpec)
	return nil
}

func (m *mprisAdapter) Update(snap player.Snapshot) {
	if m.props == nil {
		return
	}
	status := "Stopped"
	switch snap.Status {
	case audio.StatusPlaying:
		status = "Playing"
	case audio.StatusPaused:
		status = "Paused"
	}
	m.props.SetMust("org.mpris.MediaPlayer2.Player", "PlaybackStatus", status)
	meta := map[string]dbus.Variant{}
	if snap.Current != nil {
		meta["xesam:title"] = dbus.MakeVariant(snap.Current.Title)
		if snap.Current.Artists != "" {
			meta["xesam:artist"] = dbus.MakeVariant([]string{snap.Current.Artists})
		}
		if snap.Current.ThumbnailURL != "" {
			meta["mpris:artUrl"] = dbus.MakeVariant(snap.Current.ThumbnailURL)
		}
	}
	m.props.SetMust("org.mpris.MediaPlayer2.Player", "Metadata", meta)
}

func (m *mprisAdapter) PlayPause() *dbus.Error {
	if m.ctrl != nil {
		_ = m.ctrl.TogglePlayPause()
	}
	return nil
}

func (m *mprisAdapter) Next() *dbus.Error {
	if m.ctrl != nil {
		_ = m.ctrl.Next(context.Background())
	}
	return nil
}

func (m *mprisAdapter) Previous() *dbus.Error {
	if m.ctrl != nil {
		_ = m.ctrl.Prev(context.Background())
	}
	return nil
}

func (m *mprisAdapter) Close() error {
	if m.conn != nil {
		_, _ = m.conn.ReleaseName(mprisBusName)
		return m.conn.Close()
	}
	return nil
}
