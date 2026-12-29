//go:build !android

package pure

import (
	"encoding/binary"
	"errors"
	"io"
	"sync"
)

const outSampleRate = 48000

// pcmStreamReader adapts any pcmSource into 48 kHz stereo signed int16 LE bytes
// for oto/v3, applying linear resampling, mono->stereo upmixing, volume, and speed.
type pcmStreamReader struct {
	mu     sync.Mutex
	src    pcmSource
	volume float64
	speed  float64
	eof    bool
	readErr error
	closed bool

	srcBuf   []int16
	srcPos   int // frame index inside srcBuf
	srcCount int // valid frames inside srcBuf
	frac     float64
	prevL    int16
	prevR    int16
	hasPrev  bool
}

func newPCMStreamReader(src pcmSource, volume, speed float64) *pcmStreamReader {
	if speed <= 0 {
		speed = 1.0
	}
	return &pcmStreamReader{
		src:    src,
		volume: volume,
		speed:  speed,
		srcBuf: make([]int16, 4096*2),
	}
}

func (r *pcmStreamReader) setVolume(v float64) {
	r.mu.Lock()
	r.volume = v
	r.mu.Unlock()
}

func (r *pcmStreamReader) setSpeed(s float64) {
	r.mu.Lock()
	r.speed = s
	r.mu.Unlock()
}

func (r *pcmStreamReader) resetBuffer() {
	r.mu.Lock()
	r.srcPos = 0
	r.srcCount = 0
	r.frac = 0
	r.hasPrev = false
	r.eof = false
	r.readErr = nil
	r.mu.Unlock()
}

func (r *pcmStreamReader) isEOF() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.eof
}

func (r *pcmStreamReader) lastErr() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.readErr
}

func (r *pcmStreamReader) Read(p []byte) (int, error) {
	r.mu.Lock()
	defer r.mu.Unlock()

	if r.closed {
		return 0, io.EOF
	}
	outFrames := len(p) / 4
	if outFrames == 0 {
		return 0, nil
	}

	sr := r.src.SampleRate()
	if sr <= 0 {
		sr = outSampleRate
	}
	ch := r.src.Channels()
	if ch <= 0 {
		ch = 2
	}
	vol := r.volume
	if vol < 0 {
		vol = 0
	} else if vol > 1 {
		vol = 1
	}
	step := (float64(sr) / float64(outSampleRate)) * r.speed

	writtenFrames := 0
	for writtenFrames < outFrames {
		// Ensure we have at least 1 frame available for interpolation.
		for r.srcPos >= r.srcCount {
			if r.eof {
				if writtenFrames > 0 {
					return writtenFrames * 4, nil
				}
				return 0, io.EOF
			}
			n, err := r.src.ReadPCM(r.srcBuf)
			if n > 0 {
				r.srcPos = 0
				r.srcCount = n / ch
			}
			if err != nil {
				if errors.Is(err, io.EOF) {
					r.eof = true
				} else if n == 0 {
					r.readErr = err
					r.eof = true
					if writtenFrames > 0 {
						return writtenFrames * 4, nil
					}
					return 0, err
				}
			}
			if r.srcCount == 0 && r.eof {
				if writtenFrames > 0 {
					return writtenFrames * 4, nil
				}
				return 0, io.EOF
			}
		}

		curL, curR := readStereoFrame(r.srcBuf, r.srcPos, ch)
		if !r.hasPrev {
			r.prevL, r.prevR = curL, curR
			r.hasPrev = true
		}

		t := r.frac
		l := float64(r.prevL)*(1-t) + float64(curL)*t
		rr := float64(r.prevR)*(1-t) + float64(curR)*t
		li := clampInt16(l * vol)
		ri := clampInt16(rr * vol)

		off := writtenFrames * 4
		binary.LittleEndian.PutUint16(p[off:off+2], uint16(li))
		binary.LittleEndian.PutUint16(p[off+2:off+4], uint16(ri))
		writtenFrames++

		r.frac += step
		for r.frac >= 1.0 {
			r.frac -= 1.0
			r.prevL, r.prevR = curL, curR
			r.srcPos++
			if r.srcPos < r.srcCount {
				curL, curR = readStereoFrame(r.srcBuf, r.srcPos, ch)
			} else {
				break
			}
		}
	}
	return writtenFrames * 4, nil
}

func readStereoFrame(buf []int16, frameIdx, ch int) (int16, int16) {
	i := frameIdx * ch
	if i >= len(buf) {
		return 0, 0
	}
	if ch == 1 {
		return buf[i], buf[i]
	}
	if i+1 >= len(buf) {
		return buf[i], buf[i]
	}
	return buf[i], buf[i+1]
}

func clampInt16(v float64) int16 {
	if v > 32767 {
		return 32767
	}
	if v < -32768 {
		return -32768
	}
	return int16(v)
}
