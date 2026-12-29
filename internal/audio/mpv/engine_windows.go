//go:build windows

package mpv

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"path/filepath"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"bpmine/internal/audio"

	"github.com/ebitengine/purego"
)

const (
	mpvFormatDouble       = 5
	mpvEventLogMessage    = 2
	mpvEventEndFile       = 7
	mpvEventFileLoaded    = 8
	mpvEndFileReasonEOF   = 0
	mpvEndFileReasonStop  = 2
	mpvEndFileReasonQuit  = 3
	mpvEndFileReasonError = 4
)

type mpvEvent struct {
	eventID int32
	error   int32
	_       uint64
	data    uintptr
}

type mpvEventEndFileData struct {
	reason  int32
	errCode int32
}

type mpvEventLogMessageData struct {
	prefix   *byte
	level    *byte
	text     *byte
	logLevel int32
}

// Engine plays audio via dynamically loaded libmpv-2.dll using purego (zero CGO, correct XMM float64 ABI).
type Engine struct {
	dll      *syscall.LazyDLL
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
	fnWaitEvent          func(ctx uintptr, timeout float64) uintptr
	fnRequestLogMessages func(ctx uintptr, minLevel string) int32
	fnTerminateDestroy   func(ctx uintptr)
}

// FindDLL locates libmpv-2.dll near the executable, in .local/bin/, or on PATH.
func FindDLL() string {
	candidates := []string{}
	if exe, err := os.Executable(); err == nil {
		candidates = append(candidates, filepath.Join(filepath.Dir(exe), "libmpv-2.dll"))
	}
	candidates = append(candidates,
		filepath.Join(".local", "bin", "libmpv-2.dll"),
		"libmpv-2.dll",
		"mpv-2.dll",
	)
	for _, c := range candidates {
		if filepath.IsAbs(c) || filepath.Dir(c) != "." {
			if _, err := os.Stat(c); err == nil {
				return c
			}
			continue
		}
		if err := syscall.NewLazyDLL(c).Load(); err == nil {
			return c
		}
	}
	return ""
}

// Available reports whether libmpv-2.dll can be loaded on this system.
func Available() bool {
	return FindDLL() != ""
}

// NewEngine loads libmpv-2.dll and initializes an audio-only mpv instance.
func NewEngine() (*Engine, error) {
	dllPath := FindDLL()
	if dllPath == "" {
		return nil, errors.New("libmpv-2.dll not found (run `just fetch-mpv` to download it)")
	}
	dll := syscall.NewLazyDLL(dllPath)
	if err := dll.Load(); err != nil {
		return nil, fmt.Errorf("load %s: %w", dllPath, err)
	}
	hLib := dll.Handle()

	e := &Engine{
		dll:    dll,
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
	purego.RegisterLibFunc(&e.fnRequestLogMessages, hLib, "mpv_request_log_messages")
	purego.RegisterLibFunc(&e.fnTerminateDestroy, hLib, "mpv_terminate_destroy")

	h := e.fnCreate()
	if h == 0 {
		return nil, errors.New("mpv_create returned NULL")
	}
	e.handle = h

	_ = e.setOptionString("vid", "no")
	_ = e.setOptionString("audio-display", "no")
	_ = e.setOptionString("terminal", "no")
	_ = e.setOptionString("ytdl", "no")

	if rc := e.fnInitialize(e.handle); rc < 0 {
		e.fnTerminateDestroy(e.handle)
		return nil, fmt.Errorf("mpv_initialize failed: %d", rc)
	}
	_ = e.fnRequestLogMessages(e.handle, "warn")

	go e.eventLoop()
	return e, nil
}

func cstr(s string) []byte {
	b := make([]byte, len(s)+1)
	copy(b, s)
	return b
}

func (e *Engine) setOptionString(name, val string) error {
	if rc := e.fnSetOptionString(e.handle, name, val); rc < 0 {
		return fmt.Errorf("mpv_set_option_string(%s): %d", name, rc)
	}
	return nil
}

func (e *Engine) setPropString(name, val string) error {
	if rc := e.fnSetPropString(e.handle, name, val); rc < 0 {
		return fmt.Errorf("mpv_set_property_string(%s): %d", name, rc)
	}
	return nil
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

func goStr(p *byte) string {
	if p == nil {
		return ""
	}
	n := 0
	for *(*byte)(unsafe.Add(unsafe.Pointer(p), n)) != 0 {
		n++
	}
	return string(unsafe.Slice(p, n))
}

func (e *Engine) eventLoop() {
	lastPoll := time.Now()
	for {
		select {
		case <-e.stopCh:
			return
		default:
		}

		ptr := e.fnWaitEvent(e.handle, 0.05)
		if ptr != 0 {
			ev := (*mpvEvent)(unsafe.Pointer(ptr))
			switch ev.eventID {
			case mpvEventLogMessage:
				if ev.data != 0 {
					lm := (*mpvEventLogMessageData)(unsafe.Pointer(ev.data))
					slog.Warn("mpv", "prefix", goStr(lm.prefix), "msg", goStr(lm.text))
				}
			case mpvEventFileLoaded:
				e.mu.Lock()
				e.state.Status = audio.StatusPlaying
				st := e.state
				e.mu.Unlock()
				e.emit(audio.EventStateChanged, st, nil)
			case mpvEventEndFile:
				if ev.data != 0 {
					ef := (*mpvEventEndFileData)(unsafe.Pointer(ev.data))
					switch ef.reason {
					case mpvEndFileReasonEOF:
						e.mu.Lock()
						e.state.Status = audio.StatusStopped
						st := e.state
						e.mu.Unlock()
						e.emit(audio.EventTrackEnded, st, nil)
					case mpvEndFileReasonError:
						err := fmt.Errorf("mpv playback error code %d", ef.errCode)
						slog.Error("mpv playback error", "code", ef.errCode)
						e.mu.Lock()
						e.state.Status = audio.StatusStopped
						st := e.state
						e.mu.Unlock()
						e.emit(audio.EventError, st, err)
					}
				}
			}
		}

		if time.Since(lastPoll) >= 250*time.Millisecond {
			lastPoll = time.Now()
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
	slog.Info("mpv loadfile", "uri", uri)
	if err := e.command("loadfile", uri, "replace"); err != nil {
		return err
	}
	_ = e.setPropString("pause", "no")
	e.mu.RLock()
	vol := e.state.Volume
	e.mu.RUnlock()
	_ = e.setPropDouble("volume", vol*100)
	if startPos > 0 {
		_ = e.setPropDouble("time-pos", startPos.Seconds())
	}
	e.mu.Lock()
	e.state.Status = audio.StatusLoading
	e.state.Position = startPos
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Play() error {
	if err := e.setPropString("pause", "no"); err != nil {
		return err
	}
	e.mu.Lock()
	e.state.Status = audio.StatusPlaying
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Pause() error {
	if err := e.setPropString("pause", "yes"); err != nil {
		return err
	}
	e.mu.Lock()
	e.state.Status = audio.StatusPaused
	st := e.state
	e.mu.Unlock()
	e.emit(audio.EventStateChanged, st, nil)
	return nil
}

func (e *Engine) Stop() error {
	if err := e.command("stop"); err != nil {
		return err
	}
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
		close(e.events)
	})
	return nil
}
