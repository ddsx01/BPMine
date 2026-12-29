package logbuf

import (
	"context"
	"fmt"
	"io"
	"log/slog"
	"strings"
	"sync"
	"time"
)

// Entry represents a single formatted log entry stored in the ring buffer.
type Entry struct {
	Time    time.Time
	Level   slog.Level
	Message string
	Attrs   string
}

// String formats the entry for display in the Logs UI.
func (e Entry) String() string {
	ts := e.Time.Format("15:04:05.000")
	if e.Attrs != "" {
		return fmt.Sprintf("%s [%s] %s %s", ts, e.Level.String(), e.Message, e.Attrs)
	}
	return fmt.Sprintf("%s [%s] %s", ts, e.Level.String(), e.Message)
}

// Buffer is a thread-safe ring buffer of log entries with live subscription support.
type Buffer struct {
	mu          sync.RWMutex
	entries     []Entry
	cap         int
	head        int
	count       int
	nextSubID   int
	subscribers map[int]chan Entry
}

// NewBuffer creates a ring buffer retaining up to capacity entries.
func NewBuffer(capacity int) *Buffer {
	if capacity <= 0 {
		capacity = 2000
	}
	return &Buffer{
		entries:     make([]Entry, capacity),
		cap:         capacity,
		subscribers: make(map[int]chan Entry),
	}
}

// Add appends an entry to the ring buffer and notifies subscribers without blocking.
func (b *Buffer) Add(e Entry) {
	b.mu.Lock()
	b.entries[b.head] = e
	b.head = (b.head + 1) % b.cap
	if b.count < b.cap {
		b.count++
	}
	subs := make([]chan Entry, 0, len(b.subscribers))
	for _, ch := range b.subscribers {
		subs = append(subs, ch)
	}
	b.mu.Unlock()

	for _, ch := range subs {
		select {
		case ch <- e:
		default:
		}
	}
}

// Entries returns a chronological copy of all retained log entries.
func (b *Buffer) Entries() []Entry {
	b.mu.RLock()
	defer b.mu.RUnlock()

	out := make([]Entry, b.count)
	start := (b.head - b.count + b.cap) % b.cap
	for i := range b.count {
		out[i] = b.entries[(start+i)%b.cap]
	}
	return out
}

// Clear removes all entries from the buffer.
func (b *Buffer) Clear() {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.head = 0
	b.count = 0
}

// Subscribe returns a channel receiving new log entries and an unsubscribe function.
func (b *Buffer) Subscribe() (<-chan Entry, func()) {
	ch := make(chan Entry, 64)
	b.mu.Lock()
	id := b.nextSubID
	b.nextSubID++
	b.subscribers[id] = ch
	b.mu.Unlock()

	unsub := func() {
		b.mu.Lock()
		if existing, ok := b.subscribers[id]; ok {
			delete(b.subscribers, id)
			close(existing)
		}
		b.mu.Unlock()
	}
	return ch, unsub
}

// Handler is a slog.Handler that records entries into a Buffer and optionally tees to an io.Writer handler.
type Handler struct {
	buf    *Buffer
	tee    slog.Handler
	level  slog.Leveler
	attrs  []slog.Attr
	groups []string
}

// NewHandler creates a Handler writing to buf and teeing text logs to w (if non-nil).
func NewHandler(buf *Buffer, w io.Writer, level slog.Leveler) *Handler {
	if level == nil {
		level = slog.LevelInfo
	}
	var tee slog.Handler
	if w != nil {
		tee = slog.NewTextHandler(w, &slog.HandlerOptions{Level: level})
	}
	return &Handler{
		buf:   buf,
		tee:   tee,
		level: level,
	}
}

func (h *Handler) Enabled(ctx context.Context, level slog.Level) bool {
	return level >= h.level.Level()
}

func (h *Handler) Handle(ctx context.Context, r slog.Record) error {
	var parts []string
	prefix := ""
	if len(h.groups) > 0 {
		prefix = strings.Join(h.groups, ".") + "."
	}
	for _, a := range h.attrs {
		parts = append(parts, formatAttr(prefix, a))
	}
	r.Attrs(func(a slog.Attr) bool {
		parts = append(parts, formatAttr(prefix, a))
		return true
	})

	t := r.Time
	if t.IsZero() {
		t = time.Now()
	}
	h.buf.Add(Entry{
		Time:    t,
		Level:   r.Level,
		Message: r.Message,
		Attrs:   strings.Join(parts, " "),
	})

	if h.tee != nil {
		return h.tee.Handle(ctx, r)
	}
	return nil
}

func (h *Handler) WithAttrs(attrs []slog.Attr) slog.Handler {
	nextAttrs := make([]slog.Attr, len(h.attrs)+len(attrs))
	copy(nextAttrs, h.attrs)
	copy(nextAttrs[len(h.attrs):], attrs)
	var nextTee slog.Handler
	if h.tee != nil {
		nextTee = h.tee.WithAttrs(attrs)
	}
	return &Handler{
		buf:    h.buf,
		tee:    nextTee,
		level:  h.level,
		attrs:  nextAttrs,
		groups: h.groups,
	}
}

func (h *Handler) WithGroup(name string) slog.Handler {
	if name == "" {
		return h
	}
	nextGroups := make([]string, len(h.groups)+1)
	copy(nextGroups, h.groups)
	nextGroups[len(h.groups)] = name
	var nextTee slog.Handler
	if h.tee != nil {
		nextTee = h.tee.WithGroup(name)
	}
	return &Handler{
		buf:    h.buf,
		tee:    nextTee,
		level:  h.level,
		attrs:  h.attrs,
		groups: nextGroups,
	}
}

func formatAttr(prefix string, a slog.Attr) string {
	a.Value = a.Value.Resolve()
	return fmt.Sprintf("%s%s=%v", prefix, a.Key, a.Value.Any())
}
