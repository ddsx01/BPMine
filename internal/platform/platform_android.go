//go:build android

package platform

import (
	"context"
	"sync"

	"bpmine/internal/player"
)

type androidAdapter struct {
	mu       sync.RWMutex
	callback func(player.Snapshot)
}

var defaultAndroid = &androidAdapter{}

// NewDefault returns the Android MediaSession platform adapter.
func NewDefault() Adapter {
	return defaultAndroid
}

// SetCallback registers the Kotlin/JNI metadata forwarder for Android MediaSession.
func SetCallback(fn func(player.Snapshot)) {
	defaultAndroid.mu.Lock()
	defaultAndroid.callback = fn
	defaultAndroid.mu.Unlock()
}

func (a *androidAdapter) Start(context.Context, *player.Controller) error { return nil }

func (a *androidAdapter) Update(snap player.Snapshot) {
	a.mu.RLock()
	fn := a.callback
	a.mu.RUnlock()
	if fn != nil {
		fn(snap)
	}
}

func (a *androidAdapter) Close() error { return nil }
