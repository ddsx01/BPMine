//go:build !android

package pure

import (
	"context"
	"sync"
	"time"

	"bpmine/internal/audio"

	"github.com/ebitengine/oto/v3"
)

var (
	otoOnce sync.Once
	otoCtx  *oto.Context
	otoErr  error
)

func getOtoContext() (*oto.Context, error) {
	otoOnce.Do(func() {
		ctx, ready, err := oto.NewContext(&oto.NewContextOptions{
			SampleRate:   outSampleRate,
			ChannelCount: 2,
			Format:       oto.FormatSignedInt16LE,
		})
		if err != nil {
			otoErr = err
			return
		}
		<-ready
		otoCtx = ctx
		otoErr = ctx.Err()
	})
	return otoCtx, otoErr
}

// Engine is a zero-CGO, zero-DLL pure-Go audio engine powered by oto/v3 and pure-Go decoders.
type Engine struct {
	mu      sync.Mutex
	state   audio.PlaybackState
	events  chan audio.Event
	src     pcmSource
	reader  *pcmStreamReader
	player  *oto.Player
	loadSeq uint64
	cancel  context.CancelFunc
	closed  bool
	stopCh  chan struct{}
}

// NewEngine creates a new pure-Go desktop AudioEngine.
func NewEngine() (*Engine, error) {
	if _, err := getOtoContext(); err != nil {
		return nil, err
	}
	e := &Engine{
		state: audio.PlaybackState{
			Status: audio.StatusIdle,
			Volume: 1.0,
			Speed:  1.0,
		},
		events: make(chan audio.Event, 32),
		stopCh: make(chan struct{}),
	}
	go e.monitorLoop()
	return e, nil
}

func (e *Engine) emit(ev audio.Event) {
	select {
	case e.events <- ev:
	default:
	}
}

func (e *Engine) monitorLoop() {
	tk := time.NewTicker(250 * time.Millisecond)
	defer tk.Stop()
	for {
		select {
		case <-e.stopCh:
			return
		case <-tk.C:
			e.mu.Lock()
			if e.closed || e.state.Status != audio.StatusPlaying || e.player == nil || e.src == nil {
				e.mu.Unlock()
				continue
			}
			e.state.Position = e.src.Position()
			if !e.player.IsPlaying() && e.reader != nil && e.reader.isEOF() {
				readErr := e.reader.lastErr()
				e.state.Status = audio.StatusStopped
				st := e.state
				e.mu.Unlock()
				if readErr != nil {
					e.emit(audio.Event{Kind: audio.EventError, State: st, Err: readErr})
				} else {
					e.emit(audio.Event{Kind: audio.EventTrackEnded, State: st})
				}
				continue
			}
			st := e.state
			e.mu.Unlock()
			e.emit(audio.Event{Kind: audio.EventPosition, State: st})
		}
	}
}

func (e *Engine) stopLocked() {
	if e.cancel != nil {
		e.cancel()
		e.cancel = nil
	}
	if e.player != nil {
		e.player.Pause()
		e.player = nil
	}
	if e.reader != nil {
		e.reader.mu.Lock()
		e.reader.closed = true
		e.reader.mu.Unlock()
		e.reader = nil
	}
	if e.src != nil {
		_ = e.src.Close()
		e.src = nil
	}
}

func (e *Engine) Load(ctx context.Context, uri string, startPos time.Duration) error {
	e.mu.Lock()
	e.stopLocked()
	e.loadSeq++
	seq := e.loadSeq
	lctx, cancel := context.WithCancel(ctx)
	e.cancel = cancel
	e.state.Status = audio.StatusLoading
	e.state.Position = startPos
	e.state.Duration = 0
	vol := e.state.Volume
	spd := e.state.Speed
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventStateChanged, State: st})

	go func() {
		rs, err := openURI(lctx, uri)
		if err != nil {
			e.failLoad(seq, err)
			return
		}
		src, err := openSource(rs)
		if err != nil {
			_ = rs.Close()
			e.failLoad(seq, err)
			return
		}
		if startPos > 0 {
			_ = src.Seek(startPos)
		}
		octx, err := getOtoContext()
		if err != nil {
			_ = src.Close()
			e.failLoad(seq, err)
			return
		}

		e.mu.Lock()
		if e.closed || seq != e.loadSeq {
			e.mu.Unlock()
			_ = src.Close()
			return
		}
		r := newPCMStreamReader(src, vol, spd)
		pl := octx.NewPlayer(r)
		e.src = src
		e.reader = r
		e.player = pl
		e.state.Status = audio.StatusPlaying
		e.state.Duration = src.Duration()
		e.state.Position = src.Position()
		st := e.state
		e.mu.Unlock()

		pl.Play()
		e.emit(audio.Event{Kind: audio.EventStateChanged, State: st})
	}()
	return nil
}

func (e *Engine) failLoad(seq uint64, err error) {
	e.mu.Lock()
	if e.closed || seq != e.loadSeq {
		e.mu.Unlock()
		return
	}
	e.state.Status = audio.StatusStopped
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventError, State: st, Err: err})
}

func (e *Engine) Play() error {
	e.mu.Lock()
	if e.player != nil {
		e.player.Play()
		e.state.Status = audio.StatusPlaying
	}
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventStateChanged, State: st})
	return nil
}

func (e *Engine) Pause() error {
	e.mu.Lock()
	if e.player != nil {
		e.player.Pause()
		e.state.Status = audio.StatusPaused
	}
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventStateChanged, State: st})
	return nil
}

func (e *Engine) Stop() error {
	e.mu.Lock()
	e.stopLocked()
	e.state.Status = audio.StatusStopped
	e.state.Position = 0
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventStateChanged, State: st})
	return nil
}

func (e *Engine) Seek(pos time.Duration) error {
	e.mu.Lock()
	if e.src == nil || e.reader == nil {
		e.mu.Unlock()
		return nil
	}
	err := e.src.Seek(pos)
	if err == nil {
		e.reader.resetBuffer()
		e.state.Position = e.src.Position()
	}
	st := e.state
	e.mu.Unlock()
	e.emit(audio.Event{Kind: audio.EventPosition, State: st})
	return err
}

func (e *Engine) SetVolume(v float64) error {
	if v < 0 {
		v = 0
	} else if v > 1 {
		v = 1
	}
	e.mu.Lock()
	e.state.Volume = v
	if e.reader != nil {
		e.reader.setVolume(v)
	}
	e.mu.Unlock()
	return nil
}

func (e *Engine) SetSpeed(speed float64) error {
	if speed < 0.5 {
		speed = 0.5
	} else if speed > 2.0 {
		speed = 2.0
	}
	e.mu.Lock()
	e.state.Speed = speed
	if e.reader != nil {
		e.reader.setSpeed(speed)
	}
	e.mu.Unlock()
	return nil
}

func (e *Engine) State() audio.PlaybackState {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.state
}

func (e *Engine) Events() <-chan audio.Event {
	return e.events
}

func (e *Engine) Close() error {
	e.mu.Lock()
	if e.closed {
		e.mu.Unlock()
		return nil
	}
	e.closed = true
	e.stopLocked()
	close(e.stopCh)
	e.mu.Unlock()
	return nil
}
