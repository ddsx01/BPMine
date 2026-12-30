package ui

import (
	"testing"
)

func TestTileGridNoOverlap(t *testing.T) {
	specs := []TileSpec{
		{SpanW: 4, SpanH: 4},
		{SpanW: 4, SpanH: 2},
		{SpanW: 1, SpanH: 1},
		{SpanW: 1, SpanH: 1},
		{SpanW: 1, SpanH: 1},
		{SpanW: 1, SpanH: 1},
	}

	for _, tc := range []struct {
		name  string
		width int
		cols  int
	}{
		{"mobile_390", 390, 4},
		{"desktop_1280", 1280, 8},
	} {
		placements, total := TileGridLayout(tc.width, tc.cols, 6, specs)
		if len(placements) != len(specs) {
			t.Fatalf("%s: expected %d placements, got %d", tc.name, len(specs), len(placements))
		}
		if total.Y <= 0 {
			t.Fatalf("%s: expected positive height, got %d", tc.name, total.Y)
		}
		for i := 0; i < len(placements); i++ {
			for j := i + 1; j < len(placements); j++ {
				if placements[i].Rect.Overlaps(placements[j].Rect) {
					t.Fatalf("%s: tiles %d (%v) and %d (%v) overlap",
						tc.name, i, placements[i].Rect, j, placements[j].Rect)
				}
			}
		}
	}
}
