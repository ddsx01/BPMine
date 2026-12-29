//go:build !android

package pure

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
)

const rangeBufSize = 128 * 1024 // 128 KiB read-ahead buffer

type readSeekCloser interface {
	io.ReadSeeker
	io.Closer
}

func openURI(ctx context.Context, uri string) (readSeekCloser, error) {
	if strings.HasPrefix(uri, "http://") || strings.HasPrefix(uri, "https://") {
		return newHTTPRangeSeeker(ctx, uri)
	}
	if strings.HasPrefix(uri, "file://") {
		u, err := url.Parse(uri)
		if err == nil && u.Path != "" {
			uri = u.Path
		}
	}
	return os.Open(uri)
}

type httpRangeSeeker struct {
	ctx    context.Context
	cancel context.CancelFunc
	uri    string
	client *http.Client

	size   int64
	pos    int64
	buf    []byte
	bufOff int64 // file offset of buf[0]
}

func newHTTPRangeSeeker(ctx context.Context, uri string) (*httpRangeSeeker, error) {
	cctx, cancel := context.WithCancel(ctx)
	hs := &httpRangeSeeker{
		ctx:    cctx,
		cancel: cancel,
		uri:    uri,
		client: &http.Client{Timeout: 60 * time.Second},
	}
	// Probe content length with bytes=0-0.
	req, err := http.NewRequestWithContext(cctx, http.MethodGet, uri, nil)
	if err != nil {
		cancel()
		return nil, err
	}
	req.Header.Set("Range", "bytes=0-0")
	resp, err := hs.client.Do(req)
	if err != nil {
		cancel()
		return nil, err
	}
	_ = resp.Body.Close()
	if resp.StatusCode == http.StatusPartialContent {
		if cr := resp.Header.Get("Content-Range"); cr != "" {
			if idx := strings.LastIndexByte(cr, '/'); idx >= 0 {
				if n, err := strconv.ParseInt(cr[idx+1:], 10, 64); err == nil && n > 0 {
					hs.size = n
					return hs, nil
				}
			}
		}
	} else if resp.StatusCode == http.StatusOK && resp.ContentLength > 0 {
		hs.size = resp.ContentLength
		return hs, nil
	} else if resp.StatusCode >= 400 {
		cancel()
		return nil, fmt.Errorf("http stream status %d", resp.StatusCode)
	}
	cancel()
	return nil, fmt.Errorf("unable to determine stream content length (status %d)", resp.StatusCode)
}

func (h *httpRangeSeeker) Read(p []byte) (int, error) {
	if h.pos >= h.size {
		return 0, io.EOF
	}
	if h.pos < h.bufOff || h.pos >= h.bufOff+int64(len(h.buf)) {
		if err := h.fill(h.pos); err != nil {
			return 0, err
		}
	}
	idx := h.pos - h.bufOff
	n := copy(p, h.buf[idx:])
	h.pos += int64(n)
	return n, nil
}

func (h *httpRangeSeeker) fill(offset int64) error {
	end := offset + rangeBufSize - 1
	if end >= h.size {
		end = h.size - 1
	}
	req, err := http.NewRequestWithContext(h.ctx, http.MethodGet, h.uri, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", offset, end))
	resp, err := h.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusPartialContent && resp.StatusCode != http.StatusOK {
		return fmt.Errorf("http range status %d at offset %d", resp.StatusCode, offset)
	}
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return err
	}
	if len(data) == 0 {
		return io.EOF
	}
	h.buf = data
	h.bufOff = offset
	return nil
}

func (h *httpRangeSeeker) Seek(offset int64, whence int) (int64, error) {
	var next int64
	switch whence {
	case io.SeekStart:
		next = offset
	case io.SeekCurrent:
		next = h.pos + offset
	case io.SeekEnd:
		next = h.size + offset
	default:
		return 0, fmt.Errorf("invalid seek whence: %d", whence)
	}
	if next < 0 {
		return 0, fmt.Errorf("negative seek position: %d", next)
	}
	h.pos = next
	return h.pos, nil
}

func (h *httpRangeSeeker) Close() error {
	h.cancel()
	return nil
}
