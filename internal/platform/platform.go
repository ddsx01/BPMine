package platform

import (
	"context"

	"bpmine/internal/player"
)

// Adapter integrates playback metadata and media controls with the host OS.
type Adapter interface {
	Start(ctx context.Context, ctrl *player.Controller) error
	Update(snap player.Snapshot)
	Close() error
}

// NoopAdapter is used when no OS media integration is active.
type NoopAdapter struct{}

func (NoopAdapter) Start(context.Context, *player.Controller) error { return nil }
func (NoopAdapter) Update(player.Snapshot)                          {}
func (NoopAdapter) Close() error                                    { return nil }
