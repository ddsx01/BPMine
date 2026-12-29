//go:build linux && !android

package mpv

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
	"unsafe"

	"bpmine/internal/audio"

	"github.com/ebitengine/purego"
)

const (
	mpvFormatDouble = 5
	mpvEventEndFile = 7
)

type mpvEvent struct {
	eventID int32
	error   int32
	_       uint64
	data    uintptr
}

// Engine plays audio via dynamically loaded libmpv.so.2 using purego (zero CGO).
type Engine struct {
	lib      uintptr
	handle   uintptr
	mu       sync.RWMutex
	state    audio.PlaybackState
	events   chan audio.Event
	stopCh   chan struct{}
	stopOnce sync.Once

	fnCreate           func() uintptr
	fnInitialize       func(ctx uintptr) int32
	fnSetOptionString  func(ctx uintptr, name, data string) int32
	fnSetPropString    func(ctx uintptr, name, data string) int32
	fnSetProp          func(ctx uintptr, name string, format int32, data uintptr) int32
	fnGetProp          func(ctx uintptr, name string, format int32, data uintptr) int32
	fnCommand          func(ctx uintptr, args uintptr) int32
	fnWaitEvent        func(ctx uintptr, timeout float64) uintptr
	fnTerminateDestroy func(ctx uintptr)
}

func findSO() (uintptr, string) {
	candidates := []string{}
	if exe, err := os.Executable(); err == nil {
		candidates = append(candidates, filepath.Join(filepath.Dir(exe), "libmpv.so.2"))
	}
	candidates = append(candidates, "libmpv.so.2", "libmpv.so")
	for _, c := range candidates {
		if h, err := purego.Dlopen(c, purego.RTLD_NOW|purego.RTLD_GLOBAL); err == nil {
			return h, c
		}
	}
	return 0, ""
}

// Available reports whether libmpv.so.2 can be loaded dynamically.
func Available() bool {
	h, _ := findSO()
	if h != 0 {
		_ = purego.Dlclose(h)
		return true
	}
	return false
}

// NewEngine loads libmpv.so.2 and initializes an audio-only mpv instance.
func NewEngine() (*Engine, error) {
	hLib, name := findSO()
	if hLib == 0 {
		return nil, errors.New("libmpv.so.2 not found (install libmpv2)")
	}
	e := &Engine{
		lib:    hLib,
		state:  audio.PlaybackState{Status: audio.StatusIdle, Volume: 1.0, Speed: 1.0},
		events: make(chan audio.Event, 32),
		stopCh: make(chan struct{}),
	}

	purego.RegisterLibFunc(&e.fnCreate, hLib, "mpv_create")
	purego.RegisterLibFunc(&e.fnInitialize, hLib, "mpv_initialize")
	purego.RegisterLibFunc(&e.fnSetOptionString, hLib, "mpv_set_option_string")
	purego.RegisterLibFunc(&e.fnSetPropString, hLib, "mpv_set_property_string")
	purego.RegisterLibFunc(&e.fnSetProp, hLib, "mpv_set_property")
	purego.RegisterLibFunc(&e.fnGetProp, hLib, "mpv_get_property")
	purego.RegisterLibFunc(&e.fnCommand, hLib, "mpv_command")
	purego.RegisterLibFunc(&e.fnWaitEvent, hLib, "mpv_wait_event")
	purego.RegisterLibFunc(&e.fnTerminateDestroy, hLib, "mpv_terminate_destroy")

	h := e.fnCreate()
	if h == 0 {
		return nil, fmt.Errorf("mpv_create failed from %s", name)
	}
	e.handle = h
	_ = e.fnSetOptionString(e.handle, "vid", "no")
	_ = e.fnSetOptionString(e.handle, "audio-display", "no")
	_ = e.fnSetOptionString(e.handle, "terminal", "no")
	_ = e.fnSetOptionString(e.handle, "ytdl", "no")
	if rc := e.fnInitialize(e.handle); rc < 0 {
		e.fnTerminateDestroy(e.handle)
		return nil, fmt.Errorf("mpv_initialize failed: %d", rc)
	}

	go e.eventLoop()
	return e, nil
}

func cstr(s string) []byte {
	b := make([]byte, len(s)+1)
	copy(b, s)
	return b
}

func (e *Engine) setPropDouble(name string, val float64) error {
	v := val
	if rc := e.fnSetProp(e.handle, name, mpvFormatDouble, uintptr(unsafe.Pointer(&v))); rc < 0 {
		return fmt.Errorf("mpv_set_property(%s): %d", name, rc)
	}
	return nil
}

func (e *Engine) getPropDouble(name string) (float64, bool) {
	var v float64
	rc := e.fnGetProp(e.handle, name, mpvFormatDouble, uintptr(unsafe.Pointer(&v)))
	return v, rc >= 0
}

func (e *Engine) command(args ...string) error {
	ptrs := make([]*byte, len(args)+1)
	bufs := make([][]byte, len(args))
	for i, a := range args {
		bufs[i] = cstr(a)
		ptrs[i] = &bufs[i][0]
	}
	if rc := e.fnCommand(e.handle, uintptr(unsafe.Pointer(&ptrs[0]))); rc < 0 {
		return fmt.Errorf("mpv_command(%v): %d", args, rc)
	}
	return nil
}

func (e *Engine) eventLoop() {
	ticker := time.NewTicker(250 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-e.stopCh:
			return
		case <-ticker.C:
			if pos, ok := e.getPropDouble("time-pos"); ok {
				dur, _ := e.getPropDouble("duration")
				e.mu.Lock()
				e.state.Position = time.Duration(pos * float64(time.Second))
				if dur > 0 {
					e.state.Duration = time.Duration(dur * float64(time.Second))
				}
				st := e.state
				e.mu.Unlock()
				e.emit(audio.EventPosition, st, nil)
			}
		default:
			ptr := e.fnWaitEvent(e.handle, 0.05)
			if ptr == 0 {
				continue
			}
			ev := (*mpvEvent)(unsafe.Pointer(ptr))
			if ev.eventID == mpvEventEndFile {
				e.mu.Lock()
				e.state.Status = audio.StatusStopped
				st := e.state
				e.mu.Unlock()
				e.emit(audio.EventTrackEnded, st, nil)
			}
		}
	}
}

func (e *Engine) emit(kind audio.EventKind, st audio.PlaybackState, err error) {
	select {
	case e.events <- audio.Event{Kind: kind, State: st, Err: err}:
	default:
	}
}

func (e *Engine) Load(_ context.Context, uri string, startPos time.Duration) error {
	if err := e.command("loadfile", uri, "replace"); err != nil {
		return err
	}
	_ = e.fnSetPropString(e.handle, "pause", "no")
	if startPos > 0 {
		_ = e.setPropDouble("time-pos", startPos.Seconds())
	}
	e.mu.Lock()
	e.state.Status = audio.StatusPlaying
	e.state.Position = startPos
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Play() error {
	_ = e.fnSetPropString(e.handle, "pause", "no")
	e.mu.Lock()
	e.state.Status = audio.StatusPlaying
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Pause() error {
	_ = e.fnSetPropString(e.handle, "pause", "yes")
	e.mu.Lock()
	e.state.Status = audio.StatusPaused
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Stop() error {
	_ = e.command("stop")
	e.mu.Lock()
	e.state.Status = audio.StatusStopped
	e.state.Position = 0
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Seek(pos time.Duration) error {
	if err := e.setPropDouble("time-pos", pos.Seconds()); err != nil {
		return err
	}
	e.mu.Lock()
	e.state.Position = pos
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventPosition, st, nil)
	return nil
}

func (e *Engine) SetVolume(v float64) error {
	if v < 0 {
		v = 0
	}
	if v > 1 {
		v = 1
	}
	if err := e.setPropDouble("volume", v*100); err != nil {
		return err
	}
	e.mu.Lock()
	e.state.Volume = v
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) SetSpeed(speed float64) error {
	if speed <= 0 {
		speed = 1
	}
	if err := e.setPropDouble("speed", speed); err != nil {
		return err
	}
	e.mu.Lock()
	e.state.Speed = speed
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) State() audio.PlaybackState {
	e.mu.RLock()
	defer e.mu.RUnlock()
	return e.state
}

func (e *Engine) Events() <-chan audio.Event {
	return e.events
}

func (e *Engine) Close() error {
	e.stopOnce.Do(func() {
		close(e.stopCh)
		if e.handle != 0 {
			e.fnTerminateDestroy(e.handle)
			e.handle = 0
		}
		if e.lib != 0 {
			_ = purego.Dlclose(e.lib)
			e.lib = 0
		}
		close(e.events)
	})
	return nil
}
