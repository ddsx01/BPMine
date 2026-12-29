package cache

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"bpmine/internal/providers/innertube"
	"bpmine/internal/providers/stream"
)

// ChunkSize is the 512 KiB HTTP Range chunk size matching ViTune's anti-throttling cache.
const ChunkSize int64 = 512 * 1024

// Span represents a cached half-open byte range [Start, End).
type Span struct {
	Start int64 `json:"start"`
	End   int64 `json:"end"`
}

// Manifest tracks cached byte spans and metadata for a single song.
type Manifest struct {
	SongID        string `json:"song_id"`
	ITag          int    `json:"itag"`
	ContentLength int64  `json:"content_length"`
	MimeType      string `json:"mime_type"`
	Spans         []Span `json:"spans"`
	LastAccess    int64  `json:"last_access"`
}

func (m *Manifest) addSpan(start, end int64) {
	if end <= start {
		return
	}
	m.Spans = append(m.Spans, Span{Start: start, End: end})
	sort.Slice(m.Spans, func(i, j int) bool {
		if m.Spans[i].Start == m.Spans[j].Start {
			return m.Spans[i].End < m.Spans[j].End
		}
		return m.Spans[i].Start < m.Spans[j].Start
	})
	merged := m.Spans[:0]
	for _, s := range m.Spans {
		if len(merged) == 0 || s.Start > merged[len(merged)-1].End {
			merged = append(merged, s)
		} else if s.End > merged[len(merged)-1].End {
			merged[len(merged)-1].End = s.End
		}
	}
	m.Spans = merged
}

func (m *Manifest) coveredFrom(pos int64) int64 {
	for _, s := range m.Spans {
		if pos >= s.Start && pos < s.End {
			return s.End - pos
		}
	}
	return 0
}

func (m *Manifest) cachedBytes() int64 {
	var total int64
	for _, s := range m.Spans {
		total += s.End - s.Start
	}
	return total
}

func (m *Manifest) isComplete() bool {
	return m.ContentLength > 0 && len(m.Spans) == 1 && m.Spans[0].Start == 0 && m.Spans[0].End >= m.ContentLength
}

// DiskCache implements a chunked 512 KiB LRU disk cache and loopback streaming proxy.
type DiskCache struct {
	dir        string
	resolver   stream.Resolver
	httpClient *http.Client

	mu       sync.Mutex
	maxBytes int64 // 0 = unlimited
	paused   bool
	locks    map[string]*sync.Mutex

	proxyMu   sync.Mutex
	server    *http.Server
	proxyBase string
	token     string

	precacheCh chan string
	wg         sync.WaitGroup
	stopOnce   sync.Once
	stopCh     chan struct{}
}

// NewDiskCache creates a DiskCache under dir backed by resolver.
func NewDiskCache(dir string, resolver stream.Resolver, maxBytes int64) (*DiskCache, error) {
	if err := os.MkdirAll(filepath.Join(dir, "audio"), 0o755); err != nil {
		return nil, err
	}
	tokBytes := make([]byte, 12)
	_, _ = rand.Read(tokBytes)

	dc := &DiskCache{
		dir:        filepath.Join(dir, "audio"),
		resolver:   resolver,
		httpClient: &http.Client{Timeout: 30 * time.Second},
		maxBytes:   maxBytes,
		locks:      make(map[string]*sync.Mutex),
		token:      hex.EncodeToString(tokBytes),
		precacheCh: make(chan string, 128),
		stopCh:     make(chan struct{}),
	}
	for range 3 {
		dc.wg.Add(1)
		go dc.precacheWorker()
	}
	return dc, nil
}

func (dc *DiskCache) songLock(id string) *sync.Mutex {
	dc.mu.Lock()
	defer dc.mu.Unlock()
	l, ok := dc.locks[id]
	if !ok {
		l = &sync.Mutex{}
		dc.locks[id] = l
	}
	return l
}

func (dc *DiskCache) songDir(id string) string {
	return filepath.Join(dc.dir, safeName(id))
}

func (dc *DiskCache) manifestPath(id string) string {
	return filepath.Join(dc.songDir(id), "manifest.json")
}

func (dc *DiskCache) dataPath(id string) string {
	return filepath.Join(dc.songDir(id), "audio.bin")
}

func safeName(id string) string {
	r := strings.NewReplacer("/", "_", "\\", "_", ":", "_", "..", "_")
	return r.Replace(id)
}

// SetMaxBytes updates the LRU limit (0 = unlimited) and triggers eviction.
func (dc *DiskCache) SetMaxBytes(n int64) {
	dc.mu.Lock()
	dc.maxBytes = n
	dc.mu.Unlock()
	dc.EvictLRU()
}

// SetPaused toggles whether newly streamed chunks are written to disk.
func (dc *DiskCache) SetPaused(paused bool) {
	dc.mu.Lock()
	dc.paused = paused
	dc.mu.Unlock()
}

// SetProxy updates the HTTP client used for upstream audio chunk downloads.
func (dc *DiskCache) SetProxy(proxyURL string) error {
	hc, err := innertube.NewHTTPClient(proxyURL, 30*time.Second)
	if err != nil {
		return err
	}
	dc.mu.Lock()
	dc.httpClient = hc
	dc.mu.Unlock()
	return nil
}

// IsOffline returns true iff the entire audio file is cached on disk.
func (dc *DiskCache) IsOffline(songID string) bool {
	m, err := dc.loadManifest(songID)
	if err != nil {
		return false
	}
	return m.isComplete()
}

// Stats returns (totalCachedBytes, cachedSongCount).
func (dc *DiskCache) Stats() (int64, int) {
	entries, err := os.ReadDir(dc.dir)
	if err != nil {
		return 0, 0
	}
	var total int64
	var count int
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		data, err := os.ReadFile(filepath.Join(dc.dir, e.Name(), "manifest.json"))
		if err != nil {
			continue
		}
		var m Manifest
		if json.Unmarshal(data, &m) == nil {
			total += m.cachedBytes()
			count++
		}
	}
	return total, count
}

// EnqueuePrecache schedules a song for background full-file caching.
func (dc *DiskCache) EnqueuePrecache(songID string) {
	if dc.IsOffline(songID) {
		return
	}
	select {
	case dc.precacheCh <- songID:
	default:
	}
}

func (dc *DiskCache) precacheWorker() {
	defer dc.wg.Done()
	for {
		select {
		case <-dc.stopCh:
			return
		case id := <-dc.precacheCh:
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
			_ = dc.PrecacheSong(ctx, id)
			cancel()
		}
	}
}

// PrecacheSong downloads all missing 512 KiB chunks for songID into disk cache.
func (dc *DiskCache) PrecacheSong(ctx context.Context, songID string) error {
	m, err := dc.ensureMetadata(ctx, songID)
	if err != nil {
		return err
	}
	if m.ContentLength <= 0 {
		return errors.New("unknown content length")
	}
	var pos int64
	for pos < m.ContentLength {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if covered := m.coveredFrom(pos); covered > 0 {
			pos += covered
			continue
		}
		end := pos + ChunkSize - 1
		if end >= m.ContentLength {
			end = m.ContentLength - 1
		}
		if _, err := dc.fetchAndStoreChunk(ctx, songID, pos, end); err != nil {
			return err
		}
		m, err = dc.loadManifest(songID)
		if err != nil {
			return err
		}
		pos = end + 1
	}
	dc.EvictLRU()
	return nil
}

// StartProxy starts the loopback HTTP streaming proxy on 127.0.0.1:0.
func (dc *DiskCache) StartProxy() (string, error) {
	dc.proxyMu.Lock()
	defer dc.proxyMu.Unlock()
	if dc.server != nil {
		return dc.proxyBase, nil
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", err
	}
	mux := http.NewServeMux()
	prefix := "/" + dc.token + "/stream/"
	mux.HandleFunc(prefix, dc.handleStream)

	dc.server = &http.Server{Handler: mux}
	dc.proxyBase = "http://" + ln.Addr().String() + prefix
	go func() {
		_ = dc.server.Serve(ln)
	}()
	return dc.proxyBase, nil
}

// StreamURL returns the local proxy URL for songID.
func (dc *DiskCache) StreamURL(songID string) (string, error) {
	base, err := dc.StartProxy()
	if err != nil {
		return "", err
	}
	return base + songID, nil
}

func (dc *DiskCache) handleStream(w http.ResponseWriter, r *http.Request) {
	prefix := "/" + dc.token + "/stream/"
	songID := strings.TrimPrefix(r.URL.Path, prefix)
	if songID == "" {
		http.Error(w, "missing song id", http.StatusBadRequest)
		return
	}

	m, err := dc.ensureMetadata(r.Context(), songID)
	if err != nil {
		slog.Error("cache stream metadata error", "songID", songID, "err", err)
		http.Error(w, err.Error(), http.StatusBadGateway)
		return
	}
	if m.ContentLength <= 0 {
		slog.Error("cache stream unknown content length", "songID", songID)
		http.Error(w, "unknown stream content length", http.StatusBadGateway)
		return
	}

	start := int64(0)
	end := m.ContentLength - 1
	status := http.StatusOK
	if rng := r.Header.Get("Range"); strings.HasPrefix(rng, "bytes=") {
		s, e, ok := parseRange(rng, m.ContentLength)
		if !ok {
			w.Header().Set("Content-Range", fmt.Sprintf("bytes */%d", m.ContentLength))
			http.Error(w, "range not satisfiable", http.StatusRequestedRangeNotSatisfiable)
			return
		}
		start, end = s, e
		status = http.StatusPartialContent
	}

	if m.MimeType != "" {
		w.Header().Set("Content-Type", m.MimeType)
	} else {
		w.Header().Set("Content-Type", "audio/webm")
	}
	w.Header().Set("Accept-Ranges", "bytes")
	w.Header().Set("Content-Length", strconv.FormatInt(end-start+1, 10))
	if status == http.StatusPartialContent {
		w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", start, end, m.ContentLength))
	}
	w.WriteHeader(status)

	if r.Method == http.MethodHead {
		return
	}

	pos := start
	for pos <= end {
		chunkEnd := pos + ChunkSize - 1
		if chunkEnd > end {
			chunkEnd = end
		}
		buf, err := dc.readChunk(r.Context(), songID, pos, chunkEnd)
		if err != nil {
			slog.Error("cache chunk fetch error", "songID", songID, "start", pos, "end", chunkEnd, "err", err)
			return
		}
		if _, err := w.Write(buf); err != nil {
			return
		}
		pos += int64(len(buf))
		if len(buf) == 0 {
			return
		}
	}
}

func (dc *DiskCache) readChunk(ctx context.Context, songID string, start, end int64) ([]byte, error) {
	m, err := dc.loadManifest(songID)
	if err == nil && m.coveredFrom(start) >= (end-start+1) {
		f, err := os.Open(dc.dataPath(songID))
		if err == nil {
			defer f.Close()
			buf := make([]byte, end-start+1)
			if _, err := f.ReadAt(buf, start); err == nil {
				m.LastAccess = time.Now().UnixMilli()
				_ = dc.saveManifest(m)
				return buf, nil
			}
		}
	}
	return dc.fetchAndStoreChunk(ctx, songID, start, end)
}

func (dc *DiskCache) ensureMetadata(ctx context.Context, songID string) (*Manifest, error) {
	existing, existingErr := dc.loadManifest(songID)
	if existingErr == nil && existing.isComplete() {
		return existing, nil
	}
	rs, err := dc.resolver.Resolve(ctx, songID)
	if err != nil {
		return nil, err
	}
	contentLen := rs.ContentLength
	if contentLen <= 0 {
		req, err := http.NewRequestWithContext(ctx, http.MethodHead, rs.URL, nil)
		if err == nil {
			for k, v := range rs.Headers {
				req.Header.Set(k, v)
			}
			if resp, err := dc.httpClient.Do(req); err == nil {
				_ = resp.Body.Close()
				contentLen = resp.ContentLength
			}
		}
	}

	// Invalidate partial cache if format (itag) or content length changed (prevents mixing WebM + MP4).
	if existingErr == nil && (existing.ITag != rs.ITag || existing.ContentLength != contentLen) {
		lock := dc.songLock(songID)
		lock.Lock()
		_ = os.RemoveAll(dc.songDir(songID))
		lock.Unlock()
	} else if existingErr == nil && existing.ITag == rs.ITag && existing.ContentLength == contentLen {
		return existing, nil
	}

	m := &Manifest{
		SongID:        songID,
		ITag:          rs.ITag,
		ContentLength: contentLen,
		MimeType:      rs.MimeType,
		LastAccess:    time.Now().UnixMilli(),
	}
	dc.mu.Lock()
	paused := dc.paused
	dc.mu.Unlock()
	if !paused {
		_ = dc.saveManifest(m)
	}
	return m, nil
}

func (dc *DiskCache) fetchAndStoreChunk(ctx context.Context, songID string, start, end int64) ([]byte, error) {
	var lastErr error
	for attempt := range 2 {
		rs, err := dc.resolver.Resolve(ctx, songID)
		if err != nil {
			return nil, err
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, rs.URL, nil)
		if err != nil {
			return nil, err
		}
		for k, v := range rs.Headers {
			req.Header.Set(k, v)
		}
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end))

		resp, err := dc.httpClient.Do(req)
		if err != nil {
			lastErr = err
			dc.resolver.Invalidate(songID)
			continue
		}
		if resp.StatusCode == http.StatusRequestedRangeNotSatisfiable || resp.StatusCode == http.StatusForbidden {
			_ = resp.Body.Close()
			lastErr = fmt.Errorf("upstream status %d", resp.StatusCode)
			dc.resolver.Invalidate(songID)
			if attempt == 0 {
				continue
			}
			return nil, lastErr
		}
		if resp.StatusCode != http.StatusPartialContent && resp.StatusCode != http.StatusOK {
			_ = resp.Body.Close()
			return nil, fmt.Errorf("upstream status %d", resp.StatusCode)
		}
		data, err := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		if err != nil {
			return nil, err
		}

		dc.mu.Lock()
		paused := dc.paused
		dc.mu.Unlock()
		if !paused && len(data) > 0 {
			dc.storeChunk(songID, rs.ITag, rs.MimeType, rs.ContentLength, start, data)
		}
		return data, nil
	}
	return nil, lastErr
}

func (dc *DiskCache) storeChunk(songID string, itag int, mimeType string, contentLen, start int64, data []byte) {
	lock := dc.songLock(songID)
	lock.Lock()
	defer lock.Unlock()

	m, err := dc.loadManifest(songID)
	if err != nil || m.ITag != itag || (contentLen > 0 && m.ContentLength > 0 && m.ContentLength != contentLen) {
		_ = os.RemoveAll(dc.songDir(songID))
		m = &Manifest{
			SongID:        songID,
			ITag:          itag,
			ContentLength: contentLen,
			MimeType:      mimeType,
		}
	}
	if err := os.MkdirAll(dc.songDir(songID), 0o755); err != nil {
		return
	}
	f, err := os.OpenFile(dc.dataPath(songID), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return
	}
	_, _ = f.WriteAt(data, start)
	_ = f.Close()

	if m.ContentLength <= 0 && contentLen > 0 {
		m.ContentLength = contentLen
	}
	m.addSpan(start, start+int64(len(data)))
	m.LastAccess = time.Now().UnixMilli()
	_ = dc.saveManifest(m)
}

func (dc *DiskCache) loadManifest(songID string) (*Manifest, error) {
	data, err := os.ReadFile(dc.manifestPath(songID))
	if err != nil {
		return nil, err
	}
	var m Manifest
	if err := json.Unmarshal(data, &m); err != nil {
		return nil, err
	}
	return &m, nil
}

func (dc *DiskCache) saveManifest(m *Manifest) error {
	if err := os.MkdirAll(dc.songDir(m.SongID), 0o755); err != nil {
		return err
	}
	data, err := json.Marshal(m)
	if err != nil {
		return err
	}
	return os.WriteFile(dc.manifestPath(m.SongID), data, 0o644)
}

// EvictLRU deletes least-recently-used cached songs until total bytes <= maxBytes.
func (dc *DiskCache) EvictLRU() {
	dc.mu.Lock()
	maxBytes := dc.maxBytes
	dc.mu.Unlock()
	if maxBytes <= 0 {
		return
	}
	entries, err := os.ReadDir(dc.dir)
	if err != nil {
		return
	}
	type item struct {
		dir        string
		lastAccess int64
		size       int64
	}
	var items []item
	var total int64
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		dir := filepath.Join(dc.dir, e.Name())
		data, err := os.ReadFile(filepath.Join(dir, "manifest.json"))
		if err != nil {
			continue
		}
		var m Manifest
		if json.Unmarshal(data, &m) != nil {
			continue
		}
		sz := m.cachedBytes()
		items = append(items, item{dir: dir, lastAccess: m.LastAccess, size: sz})
		total += sz
	}
	if total <= maxBytes {
		return
	}
	sort.Slice(items, func(i, j int) bool { return items[i].lastAccess < items[j].lastAccess })
	for _, it := range items {
		if total <= maxBytes {
			break
		}
		_ = os.RemoveAll(it.dir)
		total -= it.size
	}
}

// Close shuts down the proxy server and precache workers.
func (dc *DiskCache) Close() error {
	dc.stopOnce.Do(func() {
		close(dc.stopCh)
	})
	dc.wg.Wait()
	dc.proxyMu.Lock()
	srv := dc.server
	dc.server = nil
	dc.proxyMu.Unlock()
	if srv != nil {
		return srv.Close()
	}
	return nil
}

func parseRange(header string, total int64) (int64, int64, bool) {
	spec := strings.TrimPrefix(header, "bytes=")
	parts := strings.SplitN(spec, "-", 2)
	if len(parts) != 2 || total <= 0 {
		return 0, 0, false
	}
	start, err := strconv.ParseInt(parts[0], 10, 64)
	if err != nil || start < 0 || start >= total {
		return 0, 0, false
	}
	if parts[1] == "" {
		return start, total - 1, true
	}
	end, err := strconv.ParseInt(parts[1], 10, 64)
	if err != nil || end < start {
		return 0, 0, false
	}
	if end >= total {
		end = total - 1
	}
	return start, end, true
}
