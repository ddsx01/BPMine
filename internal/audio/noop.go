package audio

import (
	"context"
	"sync"
	"time"
)

// NoopEngine is a pure-Go simulated Engine used for unit tests and headless fallback.
type NoopEngine struct {
	mu     sync.RWMutex
	state  PlaybackState
	events chan Event
	closed bool
}

// NewNoopEngine creates a NoopEngine with volume=1.0 and speed=1.0.
func NewNoopEngine() *NoopEngine {
	return &NoopEngine{
		state: PlaybackState{
			Status: StatusIdle,
			Volume: 1.0,
			Speed:  1.0,
		},
		events: make(chan Event, 32),
	}
}

func (n *NoopEngine) emit(kind EventKind, err error) {
	st := n.State()
	select {
	case n.events <- Event{Kind: kind, State: st, Err: err}:
	default:
	}
}

func (n *NoopEngine) Load(_ context.Context, _ string, startPos time.Duration) error {
	n.mu.Lock()
	n.state.Status = StatusPlaying
	n.state.Position = startPos
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) Play() error {
	n.mu.Lock()
	n.state.Status = StatusPlaying
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) Pause() error {
	n.mu.Lock()
	n.state.Status = StatusPaused
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) Stop() error {
	n.mu.Lock()
	n.state.Status = StatusStopped
	n.state.Position = 0
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) Seek(pos time.Duration) error {
	n.mu.Lock()
	n.state.Position = pos
	n.mu.Unlock()
	n.emit(EventPosition, nil)
	return nil
}

func (n *NoopEngine) SetVolume(v float64) error {
	if v < 0 {
		v = 0
	}
	if v > 1 {
		v = 1
	}
	n.mu.Lock()
	n.state.Volume = v
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) SetSpeed(speed float64) error {
	if speed <= 0 {
		speed = 1
	}
	n.mu.Lock()
	n.state.Speed = speed
	n.mu.Unlock()
	n.emit(EventStateChanged, nil)
	return nil
}

func (n *NoopEngine) State() PlaybackState {
	n.mu.RLock()
	defer n.mu.RUnlock()
	return n.state
}

func (n *NoopEngine) Events() <-chan Event {
	return n.events
}

func (n *NoopEngine) Close() error {
	n.mu.Lock()
	defer n.mu.Unlock()
	if !n.closed {
		n.closed = true
		close(n.events)
	}
	return nil
}
