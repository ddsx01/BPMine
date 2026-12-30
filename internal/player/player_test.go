package player

import (
	"context"
	"testing"

	"bpmine/internal/audio"
)

func TestQueueNavigationAndShuffle(t *testing.T) {
	eng := audio.NewNoopEngine()
	ctrl := NewController(eng, nil, func(_ context.Context, tr Track) (string, error) {
		return "http://127.0.0.1/" + tr.ID, nil
	})
	defer ctrl.Close()

	tracks := []Track{
		{ID: "1", Title: "One"},
		{ID: "2", Title: "Two"},
		{ID: "3", Title: "Three"},
	}
	if err := ctrl.PlayQueue(context.Background(), tracks, 0); err != nil {
		t.Fatalf("PlayQueue: %v", err)
	}
	if snap := ctrl.Snapshot(); snap.Current == nil || snap.Current.ID != "1" || snap.Status != audio.StatusPlaying {
		t.Fatalf("unexpected snapshot: %+v", snap)
	}

	if err := ctrl.Next(context.Background()); err != nil {
		t.Fatalf("Next: %v", err)
	}
	if snap := ctrl.Snapshot(); snap.Current.ID != "2" {
		t.Fatalf("expected track 2, got %s", snap.Current.ID)
	}

	ctrl.Shuffle()
	if snap := ctrl.Snapshot(); snap.Index != 0 || snap.Current.ID != "2" {
		t.Fatalf("shuffle must keep current track 2 at index 0, got idx=%d id=%s", snap.Index, snap.Current.ID)
	}
}

func TestQueueEditAndSpeed(t *testing.T) {
	eng := audio.NewNoopEngine()
	ctrl := NewController(eng, nil, func(_ context.Context, tr Track) (string, error) {
		return "http://127.0.0.1/" + tr.ID, nil
	})
	defer ctrl.Close()

	tracks := []Track{
		{ID: "a", Title: "A"},
		{ID: "b", Title: "B"},
		{ID: "c", Title: "C"},
	}
	if err := ctrl.PlayQueue(context.Background(), tracks, 0); err != nil {
		t.Fatalf("PlayQueue: %v", err)
	}

	ctrl.InsertNext(Track{ID: "x", Title: "X"})
	snap := ctrl.Snapshot()
	if len(snap.Queue) != 4 || snap.Queue[1].ID != "x" || snap.Index != 0 {
		t.Fatalf("InsertNext unexpected queue: idx=%d len=%d q1=%s", snap.Index, len(snap.Queue), snap.Queue[1].ID)
	}

	// Move current track 'a' from 0 to 2
	ctrl.MoveQueueItem(0, 2)
	snap = ctrl.Snapshot()
	if snap.Index != 2 || snap.Current.ID != "a" || snap.Queue[2].ID != "a" {
		t.Fatalf("MoveQueueItem unexpected state: idx=%d cur=%s", snap.Index, snap.Current.ID)
	}

	// Remove item before current
	ctrl.RemoveFromQueue(0)
	snap = ctrl.Snapshot()
	if len(snap.Queue) != 3 || snap.Index != 1 || snap.Current.ID != "a" {
		t.Fatalf("RemoveFromQueue unexpected state: len=%d idx=%d cur=%s", len(snap.Queue), snap.Index, snap.Current.ID)
	}

	if err := ctrl.SetSpeed(1.5); err != nil {
		t.Fatalf("SetSpeed: %v", err)
	}
	if snap := ctrl.Snapshot(); snap.Speed != 1.5 {
		t.Fatalf("expected speed 1.5, got %v", snap.Speed)
	}
	_ = ctrl.SetSpeed(5.0)
	if snap := ctrl.Snapshot(); snap.Speed != 2.0 {
		t.Fatalf("expected clamped speed 2.0, got %v", snap.Speed)
	}
}
