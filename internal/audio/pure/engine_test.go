//go:build !android

package pure

import (
	"bytes"
	"context"
	"encoding/binary"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"
)

type nopReadSeekCloser struct {
	*bytes.Reader
}

func (nopReadSeekCloser) Close() error { return nil }

func makeTestWAV(sampleRate, channels, frames int) []byte {
	dataSize := frames * channels * 2
	var b bytes.Buffer
	b.WriteString("RIFF")
	_ = binary.Write(&b, binary.LittleEndian, uint32(36+dataSize))
	b.WriteString("WAVEfmt ")
	_ = binary.Write(&b, binary.LittleEndian, uint32(16))
	_ = binary.Write(&b, binary.LittleEndian, uint16(1)) // PCM
	_ = binary.Write(&b, binary.LittleEndian, uint16(channels))
	_ = binary.Write(&b, binary.LittleEndian, uint32(sampleRate))
	_ = binary.Write(&b, binary.LittleEndian, uint32(sampleRate*channels*2))
	_ = binary.Write(&b, binary.LittleEndian, uint16(channels*2))
	_ = binary.Write(&b, binary.LittleEndian, uint16(16))
	b.WriteString("data")
	_ = binary.Write(&b, binary.LittleEndian, uint32(dataSize))
	for i := range frames * channels {
		_ = binary.Write(&b, binary.LittleEndian, int16((i%100)*100))
	}
	return b.Bytes()
}

func TestWAVDecodeAndResample(t *testing.T) {
	wav := makeTestWAV(44100, 1, 4410) // 100ms mono @ 44.1 kHz
	src, err := openSource(nopReadSeekCloser{bytes.NewReader(wav)})
	if err != nil {
		t.Fatalf("openSource WAV: %v", err)
	}
	defer src.Close()
	if src.SampleRate() != 44100 || src.Channels() != 1 {
		t.Fatalf("unexpected format: sr=%d ch=%d", src.SampleRate(), src.Channels())
	}

	r := newPCMStreamReader(src, 0.5, 1.0)
	buf := make([]byte, 4800*4) // 100ms @ 48kHz stereo
	total := 0
	for {
		n, err := r.Read(buf)
		total += n
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatalf("resample read: %v", err)
		}
	}
	if total < 4000*4 {
		t.Fatalf("expected ~19200 resampled bytes, got %d", total)
	}
}

func TestHTTPRangeSeeker(t *testing.T) {
	payload := make([]byte, 256*1024)
	for i := range payload {
		payload[i] = byte(i % 251)
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "test.bin", time.Time{}, bytes.NewReader(payload))
	}))
	defer srv.Close()

	rs, err := newHTTPRangeSeeker(context.Background(), srv.URL)
	if err != nil {
		t.Fatalf("newHTTPRangeSeeker: %v", err)
	}
	defer rs.Close()

	if _, err := rs.Seek(150000, io.SeekStart); err != nil {
		t.Fatalf("seek: %v", err)
	}
	var got [64]byte
	if _, err := io.ReadFull(rs, got[:]); err != nil {
		t.Fatalf("read: %v", err)
	}
	for i := range got {
		if got[i] != payload[150000+i] {
			t.Fatalf("mismatch at %d: got %d want %d", i, got[i], payload[150000+i])
		}
	}
}

func TestRealCachedYouTubeMP4(t *testing.T) {
	path := `C:\Users\User\AppData\Local\bpmine\audio\2PMce03c4wY\audio.bin`
	f, err := os.Open(path)
	if err != nil {
		t.Skip("no cached YouTube MP4 found:", err)
	}
	src, err := openSource(f)
	if err != nil {
		_ = f.Close()
		t.Fatalf("openSource real YouTube MP4: %v", err)
	}
	defer src.Close()
	if src.SampleRate() <= 0 || src.Duration() <= 0 {
		t.Fatalf("invalid MP4 info: sr=%d dur=%v", src.SampleRate(), src.Duration())
	}
	pcm := make([]int16, 4096)
	total := 0
	nonZero := 0
	for range 10 {
		n, err := src.ReadPCM(pcm)
		if err != nil {
			t.Fatalf("ReadPCM failed: n=%d err=%v", n, err)
		}
		total += n
		for _, v := range pcm[:n] {
			if v != 0 {
				nonZero++
			}
		}
	}
	if total == 0 || nonZero == 0 {
		t.Fatalf("expected non-zero decoded PCM samples, got total=%d nonZero=%d", total, nonZero)
	}
	t.Logf("decoded real YouTube MP4 (HE-AAC SBR): sr=%d ch=%d dur=%v total=%d nonZero=%d", src.SampleRate(), src.Channels(), src.Duration(), total, nonZero)
}
