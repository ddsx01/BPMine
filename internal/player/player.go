package player

import (
	"context"
	"log/slog"
	"math/rand"
	"sync"
	"time"

	"bpmine/internal/audio"
	"bpmine/internal/db"
	"bpmine/internal/db/sqlc"
)

// RepeatMode controls playback repetition.
type RepeatMode int

const (
	RepeatOff RepeatMode = iota
	RepeatQueue
	RepeatTrack
)

// Track represents a song in the playback queue.
type Track struct {
	ID           string
	Title        string
	Artists      string
	DurationMs   int64
	ThumbnailURL string
	IsLocal      bool
	LocalPath    string
	Explicit     bool
}

// Snapshot is an immutable view of the player state for UI and OS media adapters.
type Snapshot struct {
	Queue      []Track
	Index      int
	Current    *Track
	Status     audio.Status
	Position   time.Duration
	Duration   time.Duration
	Volume     float64
	Speed      float64
	Repeat     RepeatMode
	ErrMessage string
}

// StreamURLFunc resolves a track into a playable URI (local path or cache proxy URL).
type StreamURLFunc func(ctx context.Context, track Track) (string, error)

// Controller coordinates the playback queue, AudioEngine, repeat/shuffle, sleep timer, and DB persistence.
type Controller struct {
	engine    audio.Engine
	db        *db.DB
	streamURL StreamURLFunc

	mu          sync.RWMutex
	queue       []Track
	index       int
	repeat      RepeatMode
	speed       float64
	errMessage  string
	sleepTimer  *time.Timer
	nextSubID   int
	subscribers map[int]func(Snapshot)
	done        chan struct{}
	closeOnce   sync.Once
}

// NewController creates a Controller attached to engine and optional db.
func NewController(engine audio.Engine, database *db.DB, streamURL StreamURLFunc) *Controller {
	c := &Controller{
		engine:      engine,
		db:          database,
		streamURL:   streamURL,
		index:       -1,
		repeat:      RepeatQueue,
		speed:       1.0,
		subscribers: make(map[int]func(Snapshot)),
		done:        make(chan struct{}),
	}
	go c.eventLoop()
	return c
}

func (c *Controller) eventLoop() {
	for {
		select {
		case <-c.done:
			return
		case ev, ok := <-c.engine.Events():
			if !ok {
				return
			}
			switch ev.Kind {
			case audio.EventTrackEnded:
				_ = c.Next(context.Background())
			case audio.EventError:
				c.mu.Lock()
				if ev.Err != nil {
					c.errMessage = ev.Err.Error()
				}
				c.mu.Unlock()
			}
			c.notify()
		}
	}
}

func (c *Controller) notify() {
	snap := c.Snapshot()
	c.mu.RLock()
	subs := make([]func(Snapshot), 0, len(c.subscribers))
	for _, fn := range c.subscribers {
		subs = append(subs, fn)
	}
	c.mu.RUnlock()
	for _, fn := range subs {
		fn(snap)
	}
}

// Subscribe registers a listener receiving immutable Snapshots.
func (c *Controller) Subscribe(fn func(Snapshot)) func() {
	c.mu.Lock()
	id := c.nextSubID
	c.nextSubID++
	c.subscribers[id] = fn
	c.mu.Unlock()
	return func() {
		c.mu.Lock()
		delete(c.subscribers, id)
		c.mu.Unlock()
	}
}

// Snapshot returns the current immutable player state.
func (c *Controller) Snapshot() Snapshot {
	st := c.engine.State()
	c.mu.RLock()
	defer c.mu.RUnlock()
	q := make([]Track, len(c.queue))
	copy(q, c.queue)
	var cur *Track
	if c.index >= 0 && c.index < len(q) {
		t := q[c.index]
		cur = &t
	}
	return Snapshot{
		Queue:      q,
		Index:      c.index,
		Current:    cur,
		Status:     st.Status,
		Position:   st.Position,
		Duration:   st.Duration,
		Volume:     st.Volume,
		Speed:      c.speed,
		Repeat:     c.repeat,
		ErrMessage: c.errMessage,
	}
}

// PlayQueue replaces the queue and starts playback at startIndex.
func (c *Controller) PlayQueue(ctx context.Context, tracks []Track, startIndex int) error {
	if len(tracks) == 0 {
		return nil
	}
	if startIndex < 0 || startIndex >= len(tracks) {
		startIndex = 0
	}
	c.mu.Lock()
	c.queue = make([]Track, len(tracks))
	copy(c.queue, tracks)
	c.index = startIndex
	c.errMessage = ""
	cur := c.queue[c.index]
	c.mu.Unlock()

	return c.loadAndPlay(ctx, cur, 0)
}

func (c *Controller) loadAndPlay(ctx context.Context, track Track, startPos time.Duration) error {
	if c.db != nil {
		_ = c.db.Queries.UpsertSong(ctx, sqlc.UpsertSongParams{
			ID:           track.ID,
			Title:        track.Title,
			ArtistsText:  track.Artists,
			DurationMs:   track.DurationMs,
			ThumbnailUrl: track.ThumbnailURL,
			IsLocal:      boolToInt(track.IsLocal),
			LocalPath:    track.LocalPath,
			CreatedAt:    time.Now().UnixMilli(),
		})
	}
	slog.Info("player loading track", "id", track.ID, "title", track.Title)
	uri := track.LocalPath
	if !track.IsLocal && c.streamURL != nil {
		u, err := c.streamURL(ctx, track)
		if err != nil {
			slog.Error("player streamURL failed", "id", track.ID, "err", err)
			c.mu.Lock()
			c.errMessage = err.Error()
			c.mu.Unlock()
			c.notify()
			return err
		}
		uri = u
	}
	err := c.engine.Load(ctx, uri, startPos)
	if err != nil {
		slog.Error("player engine load failed", "id", track.ID, "uri", uri, "err", err)
		c.mu.Lock()
		c.errMessage = err.Error()
		c.mu.Unlock()
	}
	c.notify()
	return err
}

// TogglePlayPause toggles between playing and paused.
func (c *Controller) TogglePlayPause() error {
	st := c.engine.State()
	var err error
	if st.Status == audio.StatusPlaying {
		err = c.engine.Pause()
	} else {
		err = c.engine.Play()
	}
	c.notify()
	return err
}

// Seek seeks the current track to pos.
func (c *Controller) Seek(pos time.Duration) error {
	err := c.engine.Seek(pos)
	c.notify()
	return err
}

// SetVolume updates playback volume [0..1].
func (c *Controller) SetVolume(v float64) error {
	err := c.engine.SetVolume(v)
	c.notify()
	return err
}

// SetSpeed updates the desired playback speed multiplier [0.5..2.0].
func (c *Controller) SetSpeed(speed float64) error {
	if speed < 0.5 {
		speed = 0.5
	}
	if speed > 2.0 {
		speed = 2.0
	}
	c.mu.Lock()
	c.speed = speed
	c.mu.Unlock()
	c.notify()
	return nil
}

// MoveQueueItem moves the queue item at index from to index to, keeping the current index tracking the same track.
func (c *Controller) MoveQueueItem(from, to int) {
	c.mu.Lock()
	if from < 0 || from >= len(c.queue) || to < 0 || to >= len(c.queue) || from == to {
		c.mu.Unlock()
		return
	}
	item := c.queue[from]
	c.queue = append(c.queue[:from], c.queue[from+1:]...)
	// Insert item at to
	c.queue = append(c.queue[:to], append([]Track{item}, c.queue[to:]...)...)
	// Update current index
	if c.index == from {
		c.index = to
	} else if from < c.index && to >= c.index {
		c.index--
	} else if from > c.index && to <= c.index {
		c.index++
	}
	c.mu.Unlock()
	c.notify()
}

// InsertNext inserts track immediately after the currently playing track (or appends if empty).
func (c *Controller) InsertNext(track Track) {
	c.mu.Lock()
	if len(c.queue) == 0 || c.index < 0 || c.index >= len(c.queue) {
		c.queue = append(c.queue, track)
		if c.index < 0 {
			c.index = 0
		}
		c.mu.Unlock()
		c.notify()
		return
	}
	insertAt := c.index + 1
	c.queue = append(c.queue[:insertAt], append([]Track{track}, c.queue[insertAt:]...)...)
	c.mu.Unlock()
	c.notify()
}

// RemoveFromQueue removes the item at idx from the queue and adjusts the current index.
func (c *Controller) RemoveFromQueue(idx int) {
	c.mu.Lock()
	if idx < 0 || idx >= len(c.queue) {
		c.mu.Unlock()
		return
	}
	c.queue = append(c.queue[:idx], c.queue[idx+1:]...)
	if len(c.queue) == 0 {
		c.index = -1
	} else if idx < c.index {
		c.index--
	} else if c.index >= len(c.queue) {
		c.index = len(c.queue) - 1
	}
	c.mu.Unlock()
	c.notify()
}

// SetRepeat updates the repeat mode.
func (c *Controller) SetRepeat(mode RepeatMode) {
	c.mu.Lock()
	c.repeat = mode
	c.mu.Unlock()
	c.notify()
}

// Next advances to the next track according to RepeatMode.
func (c *Controller) Next(ctx context.Context) error {
	c.mu.Lock()
	if len(c.queue) == 0 {
		c.mu.Unlock()
		return nil
	}
	if c.repeat == RepeatTrack && c.index >= 0 {
		cur := c.queue[c.index]
		c.mu.Unlock()
		return c.loadAndPlay(ctx, cur, 0)
	}
	nextIdx := c.index + 1
	if nextIdx >= len(c.queue) {
		if c.repeat == RepeatQueue {
			nextIdx = 0
		} else {
			c.mu.Unlock()
			return c.engine.Stop()
		}
	}
	c.index = nextIdx
	cur := c.queue[c.index]
	c.mu.Unlock()
	return c.loadAndPlay(ctx, cur, 0)
}

// Prev returns to the previous track.
func (c *Controller) Prev(ctx context.Context) error {
	c.mu.Lock()
	if len(c.queue) == 0 {
		c.mu.Unlock()
		return nil
	}
	prevIdx := c.index - 1
	if prevIdx < 0 {
		if c.repeat == RepeatQueue {
			prevIdx = len(c.queue) - 1
		} else {
			prevIdx = 0
		}
	}
	c.index = prevIdx
	cur := c.queue[c.index]
	c.mu.Unlock()
	return c.loadAndPlay(ctx, cur, 0)
}

// Shuffle keeps the currently playing track at index 0 and shuffles the rest.
func (c *Controller) Shuffle() {
	c.mu.Lock()
	if len(c.queue) <= 2 {
		c.mu.Unlock()
		return
	}
	if c.index > 0 && c.index < len(c.queue) {
		c.queue[0], c.queue[c.index] = c.queue[c.index], c.queue[0]
		c.index = 0
	}
	tail := c.queue[1:]
	rand.Shuffle(len(tail), func(i, j int) {
		tail[i], tail[j] = tail[j], tail[i]
	})
	c.mu.Unlock()
	c.notify()
}

// Enqueue appends tracks to the end of the queue.
func (c *Controller) Enqueue(tracks ...Track) {
	c.mu.Lock()
	c.queue = append(c.queue, tracks...)
	c.mu.Unlock()
	c.notify()
}

// SetSleepTimer pauses playback after d (0 cancels).
func (c *Controller) SetSleepTimer(d time.Duration) {
	c.mu.Lock()
	if c.sleepTimer != nil {
		c.sleepTimer.Stop()
		c.sleepTimer = nil
	}
	if d > 0 {
		c.sleepTimer = time.AfterFunc(d, func() {
			_ = c.engine.Pause()
			c.notify()
		})
	}
	c.mu.Unlock()
}

// Close shuts down the controller and underlying engine.
func (c *Controller) Close() error {
	c.closeOnce.Do(func() {
		close(c.done)
	})
	c.mu.Lock()
	if c.sleepTimer != nil {
		c.sleepTimer.Stop()
	}
	c.mu.Unlock()
	return c.engine.Close()
}

func boolToInt(b bool) int64 {
	if b {
		return 1
	}
	return 0
}
