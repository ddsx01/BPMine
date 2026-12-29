package lrclib

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

// Line represents a single timestamped lyric line in milliseconds.
type Line struct {
	TimeMs int64
	Text   string
}

// File represents a parsed LRC file.
type File struct {
	Lines    []Line
	OffsetMs int64
}

var (
	timestampRe = regexp.MustCompile(`\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]`)
	offsetRe    = regexp.MustCompile(`(?i)\[offset:([+-]?\d+)\]`)
)

// Parse parses LRC content into sorted timestamped lines and global offset.
func Parse(raw string) *File {
	f := &File{}
	for _, rawLine := range strings.Split(raw, "\n") {
		line := strings.TrimSpace(rawLine)
		if line == "" {
			continue
		}
		if m := offsetRe.FindStringSubmatch(line); len(m) == 2 {
			if v, err := strconv.ParseInt(m[1], 10, 64); err == nil {
				f.OffsetMs = v
			}
			continue
		}

		matches := timestampRe.FindAllStringSubmatchIndex(line, -1)
		if len(matches) == 0 {
			continue
		}

		lastEnd := matches[len(matches)-1][1]
		text := strings.TrimSpace(line[lastEnd:])

		for _, idx := range matches {
			minStr := line[idx[2]:idx[3]]
			secStr := line[idx[4]:idx[5]]
			mins, _ := strconv.ParseInt(minStr, 10, 64)
			secs, _ := strconv.ParseInt(secStr, 10, 64)
			var ms int64
			if idx[6] != -1 && idx[7] != -1 {
				frac := line[idx[6]:idx[7]]
				val, _ := strconv.ParseInt(frac, 10, 64)
				switch len(frac) {
				case 1:
					ms = val * 100
				case 2:
					ms = val * 10
				default:
					ms = val
				}
			}
			f.Lines = append(f.Lines, Line{
				TimeMs: (mins*60+secs)*1000 + ms,
				Text:   text,
			})
		}
	}

	sort.SliceStable(f.Lines, func(i, j int) bool {
		return f.Lines[i].TimeMs < f.Lines[j].TimeMs
	})
	return f
}

// ActiveIndex returns the index of the active line for posMs (adjusted by OffsetMs and extraOffsetMs),
// or -1 if before the first line.
func (f *File) ActiveIndex(posMs, extraOffsetMs int64) int {
	if f == nil || len(f.Lines) == 0 {
		return -1
	}
	target := posMs + f.OffsetMs + extraOffsetMs
	idx := sort.Search(len(f.Lines), func(i int) bool {
		return f.Lines[i].TimeMs > target
	})
	return idx - 1
}

// FormatTimestamp formats milliseconds as [mm:ss.xx].
func FormatTimestamp(ms int64) string {
	if ms < 0 {
		ms = 0
	}
	mins := ms / 60000
	secs := (ms % 60000) / 1000
	centis := (ms % 1000) / 10
	return fmt.Sprintf("[%02d:%02d.%02d]", mins, secs, centis)
}
