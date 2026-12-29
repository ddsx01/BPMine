package audio

import (
	"context"
	"time"
)

// Status represents the playback state of an AudioEngine.
type Status int

const (
	StatusIdle Status = iota
	StatusLoading
	StatusPlaying
	StatusPaused
	StatusStopped
)

func (s Status) String() string {
	switch s {
	case StatusLoading:
		return "loading"
	case StatusPlaying:
		return "playing"
	case StatusPaused:
		return "paused"
	case StatusStopped:
		return "stopped"
	default:
		return "idle"
	}
}

// PlaybackState is an immutable snapshot of the engine state.
type PlaybackState struct {
	Status    Status
	Position  time.Duration
	Duration  time.Duration
	Buffering bool
	Volume    float64
	Speed     float64
}

// EventKind categorizes asynchronous events emitted by an AudioEngine.
type EventKind int

const (
	EventStateChanged EventKind = iota
	EventPosition
	EventTrackEnded
	EventError
)

// Event is emitted by an AudioEngine on state/position/EOF/error changes.
type Event struct {
	Kind  EventKind
	State PlaybackState
	Err   error
}

// Engine abstracts platform audio playback (libmpv on desktop, ExoPlayer on Android, Noop in tests).
type Engine interface {
	Load(ctx context.Context, uri string, startPos time.Duration) error
	Play() error
	Pause() error
	Stop() error
	Seek(pos time.Duration) error
	SetVolume(v float64) error
	SetSpeed(speed float64) error
	State() PlaybackState
	Events() <-chan Event
	Close() error
}
