package logbuf

import (
	"bytes"
	"log/slog"
	"testing"
)

func TestBufferRingOrder(t *testing.T) {
	buf := NewBuffer(3)
	logger := slog.New(NewHandler(buf, nil, slog.LevelDebug))

	logger.Info("one")
	logger.Warn("two", "k", "v")
	logger.Error("three")
	logger.Debug("four")

	entries := buf.Entries()
	if len(entries) != 3 {
		t.Fatalf("expected 3 entries, got %d", len(entries))
	}
	want := []string{"two", "three", "four"}
	for i, w := range want {
		if entries[i].Message != w {
			t.Errorf("entries[%d].Message = %q, want %q", i, entries[i].Message, w)
		}
	}
}

func TestHandlerTeeAndSubscribe(t *testing.T) {
	var out bytes.Buffer
	buf := NewBuffer(10)
	ch, unsub := buf.Subscribe()
	defer unsub()

	logger := slog.New(NewHandler(buf, &out, slog.LevelInfo))
	logger.Info("hello", "n", 42)

	entry := <-ch
	if entry.Message != "hello" || entry.Attrs != "n=42" {
		t.Fatalf("unexpected entry: %+v", entry)
	}
	if out.Len() == 0 {
		t.Fatalf("expected tee writer to receive output")
	}
}
