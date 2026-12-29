package audio

import (
	"context"
	"sync"
	"time"
)

// BridgeCallbacks are implemented by the Android Kotlin ExoPlayer layer.
type BridgeCallbacks struct {
	Load      func(uri string, startMs int64)
	Play      func()
	Pause     func()
	Stop      func()
	Seek      func(posMs int64)
	SetVolume func(v float64)
	SetSpeed  func(speed float64)
}

// BridgeEngine delegates playback commands to an external native player (e.g. Android Media3 ExoPlayer).
type BridgeEngine struct {
	mu     sync.RWMutex
	cb     BridgeCallbacks
	state  PlaybackState
	events chan Event
	closed bool
}

// NewBridgeEngine creates a BridgeEngine with initial callbacks.
func NewBridgeEngine(cb BridgeCallbacks) *BridgeEngine {
	return &BridgeEngine{
		cb:     cb,
		state:  PlaybackState{Status: StatusIdle, Volume: 1.0, Speed: 1.0},
		events: make(chan Event, 32),
	}
}

// SetCallbacks updates the native player callbacks.
func (b *BridgeEngine) SetCallbacks(cb BridgeCallbacks) {
	b.mu.Lock()
	b.cb = cb
	b.mu.Unlock()
}

// OnStateChanged is called from the native layer whenever playback state or position updates.
func (b *BridgeEngine) OnStateChanged(status Status, posMs, durMs int64, buffering bool) {
	b.mu.Lock()
	b.state.Status = status
	b.state.Position = time.Duration(posMs) * time.Millisecond
	if durMs > 0 {
		b.state.Duration = time.Duration(durMs) * time.Millisecond
	}
	b.state.Buffering = buffering
	st := b.state
	closed := b.closed
	b.mu.Unlock()
	if !closed {
		select {
		case b.events <- Event{Kind: EventStateChanged, State: st}:
		default:
		}
	}
}

// OnTrackEnded is called from the native layer when the current item finishes.
func (b *BridgeEngine) OnTrackEnded() {
	b.mu.Lock()
	b.state.Status = StatusStopped
	st := b.state
	closed := b.closed
	b.mu.Unlock()
	if !closed {
		select {
		case b.events <- Event{Kind: EventTrackEnded, State: st}:
		default:
		}
	}
}

// OnError is called from the native layer on playback error.
func (b *BridgeEngine) OnError(err error) {
	b.mu.RLock()
	st := b.state
	closed := b.closed
	b.mu.RUnlock()
	if !closed {
		select {
		case b.events <- Event{Kind: EventError, State: st, Err: err}:
		default:
		}
	}
}

func (b *BridgeEngine) Load(_ context.Context, uri string, startPos time.Duration) error {
	b.mu.Lock()
	b.state.Status = StatusLoading
	b.state.Position = startPos
	fn := b.cb.Load
	b.mu.Unlock()
	if fn != nil {
		fn(uri, startPos.Milliseconds())
	}
	return nil
}

func (b *BridgeEngine) Play() error {
	b.mu.RLock()
	fn := b.cb.Play
	b.mu.RUnlock()
	if fn != nil {
		fn()
	}
	return nil
}

func (b *BridgeEngine) Pause() error {
	b.mu.RLock()
	fn := b.cb.Pause
	b.mu.RUnlock()
	if fn != nil {
		fn()
	}
	return nil
}

func (b *BridgeEngine) Stop() error {
	b.mu.RLock()
	fn := b.cb.Stop
	b.mu.RUnlock()
	if fn != nil {
		fn()
	}
	return nil
}

func (b *BridgeEngine) Seek(pos time.Duration) error {
	b.mu.RLock()
	fn := b.cb.Seek
	b.mu.RUnlock()
	if fn != nil {
		fn(pos.Milliseconds())
	}
	return nil
}

func (b *BridgeEngine) SetVolume(v float64) error {
	b.mu.Lock()
	b.state.Volume = v
	fn := b.cb.SetVolume
	b.mu.Unlock()
	if fn != nil {
		fn(v)
	}
	return nil
}

func (b *BridgeEngine) SetSpeed(speed float64) error {
	b.mu.Lock()
	b.state.Speed = speed
	fn := b.cb.SetSpeed
	b.mu.Unlock()
	if fn != nil {
		fn(speed)
	}
	return nil
}

func (b *BridgeEngine) State() PlaybackState {
	b.mu.RLock()
	defer b.mu.RUnlock()
	return b.state
}

func (b *BridgeEngine) Events() <-chan Event {
	return b.events
}

func (b *BridgeEngine) Close() error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if !b.closed {
		b.closed = true
		close(b.events)
	}
	return nil
}
