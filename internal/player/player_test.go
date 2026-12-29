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
