//go:build !windows && !linux

package mpv

import (
	"errors"

	"bpmine/internal/audio"
)

// Available reports false on non-desktop platforms (Android uses ExoPlayer).
func Available() bool { return false }

// NewEngine returns an error on non-desktop platforms.
func NewEngine() (audio.Engine, error) {
	return nil, errors.New("libmpv is only used on Windows and Linux")
}
