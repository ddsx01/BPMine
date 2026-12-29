package imgcache

import (
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"

	_ "golang.org/x/image/webp"
)

// Cache is a two-level (RAM + disk) image cache supporting JPEG, PNG, and WebP.
type Cache struct {
	dir  string
	http *http.Client

	mu       sync.Mutex
	maxItems int
	order    []string
	ram      map[string]image.Image
}

// New creates an image Cache under dir.
func New(dir string) (*Cache, error) {
	imgDir := filepath.Join(dir, "images")
	if err := os.MkdirAll(imgDir, 0o755); err != nil {
		return nil, err
	}
	return &Cache{
		dir:      imgDir,
		http:     &http.Client{Timeout: 10 * time.Second},
		maxItems: 128,
		ram:      make(map[string]image.Image, 128),
	}, nil
}

// Get fetches and decodes the image at rawURL, returning cached versions when available.
func (c *Cache) Get(ctx context.Context, rawURL string) (image.Image, error) {
	if rawURL == "" {
		return nil, os.ErrInvalid
	}
	key := hashKey(rawURL)

	c.mu.Lock()
	if img, ok := c.ram[key]; ok {
		c.mu.Unlock()
		return img, nil
	}
	c.mu.Unlock()

	diskPath := filepath.Join(c.dir, key)
	if data, err := os.ReadFile(diskPath); err == nil {
		if img, _, err := image.Decode(bytes.NewReader(data)); err == nil {
			c.putRAM(key, img)
			return img, nil
		}
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, err
	}
	_ = os.WriteFile(diskPath, data, 0o644)
	c.putRAM(key, img)
	return img, nil
}

// Clear removes all cached images from RAM and disk.
func (c *Cache) Clear() error {
	c.mu.Lock()
	c.order = nil
	c.ram = make(map[string]image.Image, c.maxItems)
	c.mu.Unlock()

	entries, err := os.ReadDir(c.dir)
	if err != nil {
		return err
	}
	for _, e := range entries {
		_ = os.RemoveAll(filepath.Join(c.dir, e.Name()))
	}
	return nil
}

func (c *Cache) putRAM(key string, img image.Image) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if _, exists := c.ram[key]; !exists {
		if len(c.order) >= c.maxItems {
			oldest := c.order[0]
			c.order = c.order[1:]
			delete(c.ram, oldest)
		}
		c.order = append(c.order, key)
	}
	c.ram[key] = img
}

func hashKey(s string) string {
	sum := sha1.Sum([]byte(s))
	return hex.EncodeToString(sum[:])
}
