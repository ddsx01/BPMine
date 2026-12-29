//go:build !android

package pure

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math"
	"time"

	"github.com/tphakala/go-opus/opus"
)

// EBML / Matroska element IDs used by WebM audio streams (YouTube itag 251/250/249).
const (
	ebmlIDHeader      uint64 = 0x1A45DFA3
	ebmlIDSegment     uint64 = 0x18538067
	ebmlIDInfo        uint64 = 0x1549A966
	ebmlIDTimeScale   uint64 = 0x2AD7B1
	ebmlIDDuration    uint64 = 0x4489
	ebmlIDTracks      uint64 = 0x1654AE6B
	ebmlIDTrackEntry  uint64 = 0xAE
	ebmlIDTrackNumber uint64 = 0xD7
	ebmlIDTrackType   uint64 = 0x83
	ebmlIDCodecID     uint64 = 0x86
	ebmlIDAudio       uint64 = 0xE1
	ebmlIDSampleFreq  uint64 = 0xB5
	ebmlIDChannels    uint64 = 0x9F
	ebmlIDCluster     uint64 = 0x1F43B675
	ebmlIDTimecode    uint64 = 0xE7
	ebmlIDSimpleBlock uint64 = 0xA3
	ebmlIDBlockGroup  uint64 = 0xA0
	ebmlIDBlock       uint64 = 0xA1
)

type webmSource struct {
	rs readSeekCloser

	timecodeScale uint64
	duration      time.Duration
	audioTrackNum uint64
	codecID       string
	sampleRate    int
	channels      int

	clustersStart int64
	curTimecode   uint64
	posSamples    int64

	dec    *opus.Decoder
	pcmBuf []int16
	pcmOff int
	frame  []int16
	errEOF bool
}

func openWebMSource(rs readSeekCloser) (*webmSource, error) {
	if _, err := rs.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	w := &webmSource{
		rs:            rs,
		timecodeScale: 1000000, // default 1ms
		sampleRate:    48000,
		channels:      2,
		frame:         make([]int16, 5760*2), // max 120ms @ 48kHz stereo
	}
	if err := w.parseHeaders(); err != nil {
		return nil, err
	}
	if w.audioTrackNum == 0 {
		return nil, errors.New("webm: no audio track found")
	}
	dec, err := opus.NewDecoder(48000, w.channels)
	if err != nil {
		return nil, fmt.Errorf("webm opus decoder: %w", err)
	}
	w.dec = dec
	w.sampleRate = 48000
	return w, nil
}

func (w *webmSource) parseHeaders() error {
	for {
		pos, _ := w.rs.Seek(0, io.SeekCurrent)
		id, size, unknown, err := readEBMLElementHeader(w.rs)
		if err != nil {
			return err
		}
		if id == ebmlIDSegment {
			// Scan children of Segment until first Cluster.
			segEnd := int64(math.MaxInt64)
			if !unknown {
				cur, _ := w.rs.Seek(0, io.SeekCurrent)
				segEnd = cur + int64(size)
			}
			for {
				cpos, _ := w.rs.Seek(0, io.SeekCurrent)
				if cpos >= segEnd {
					return errors.New("webm: unexpected end before cluster")
				}
				cid, csize, cunk, err := readEBMLElementHeader(w.rs)
				if err != nil {
					return err
				}
				switch cid {
				case ebmlIDInfo:
					if err := w.parseInfo(csize); err != nil {
						return err
					}
				case ebmlIDTracks:
					if err := w.parseTracks(csize); err != nil {
						return err
					}
				case ebmlIDCluster:
					w.clustersStart = cpos
					_, err := w.rs.Seek(cpos, io.SeekStart)
					return err
				default:
					if cunk {
						return errors.New("webm: unknown-size element before cluster")
					}
					if _, err := w.rs.Seek(int64(csize), io.SeekCurrent); err != nil {
						return err
					}
				}
			}
		} else {
			if unknown {
				return fmt.Errorf("webm: unexpected unknown-size top element 0x%x at %d", id, pos)
			}
			if _, err := w.rs.Seek(int64(size), io.SeekCurrent); err != nil {
				return err
			}
		}
	}
}

func (w *webmSource) parseInfo(size uint64) error {
	body := make([]byte, size)
	if _, err := io.ReadFull(w.rs, body); err != nil {
		return err
	}
	br := bytes.NewReader(body)
	var durFloat float64
	for br.Len() > 0 {
		id, sz, _, err := readEBMLElementHeader(br)
		if err != nil {
			break
		}
		val := make([]byte, sz)
		if _, err := io.ReadFull(br, val); err != nil {
			break
		}
		switch id {
		case ebmlIDTimeScale:
			w.timecodeScale = readEBMLUint(val)
		case ebmlIDDuration:
			durFloat = readEBMLFloat(val)
		}
	}
	if durFloat > 0 && w.timecodeScale > 0 {
		w.duration = time.Duration(durFloat * float64(w.timecodeScale))
	}
	return nil
}

func (w *webmSource) parseTracks(size uint64) error {
	body := make([]byte, size)
	if _, err := io.ReadFull(w.rs, body); err != nil {
		return err
	}
	br := bytes.NewReader(body)
	for br.Len() > 0 {
		id, sz, _, err := readEBMLElementHeader(br)
		if err != nil {
			break
		}
		val := make([]byte, sz)
		if _, err := io.ReadFull(br, val); err != nil {
			break
		}
		if id != ebmlIDTrackEntry {
			continue
		}
		var trNum, trType uint64
		var codec string
		sr := 48000
		ch := 2
		tr := bytes.NewReader(val)
		for tr.Len() > 0 {
			tid, tsz, _, err := readEBMLElementHeader(tr)
			if err != nil {
				break
			}
			tval := make([]byte, tsz)
			if _, err := io.ReadFull(tr, tval); err != nil {
				break
			}
			switch tid {
			case ebmlIDTrackNumber:
				trNum = readEBMLUint(tval)
			case ebmlIDTrackType:
				trType = readEBMLUint(tval)
			case ebmlIDCodecID:
				codec = string(tval)
			case ebmlIDAudio:
				ar := bytes.NewReader(tval)
				for ar.Len() > 0 {
					aid, asz, _, err := readEBMLElementHeader(ar)
					if err != nil {
						break
					}
					aval := make([]byte, asz)
					if _, err := io.ReadFull(ar, aval); err != nil {
						break
					}
					switch aid {
					case ebmlIDSampleFreq:
						if f := readEBMLFloat(aval); f > 0 {
							sr = int(math.Round(f))
						}
					case ebmlIDChannels:
						if c := readEBMLUint(aval); c > 0 && c <= 2 {
							ch = int(c)
						}
					}
				}
			}
		}
		if trType == 2 && trNum > 0 {
			w.audioTrackNum = trNum
			w.codecID = codec
			w.sampleRate = sr
			w.channels = ch
			return nil
		}
	}
	return nil
}

func (w *webmSource) SampleRate() int         { return w.sampleRate }
func (w *webmSource) Channels() int           { return w.channels }
func (w *webmSource) Duration() time.Duration { return w.duration }
func (w *webmSource) Position() time.Duration {
	if w.sampleRate <= 0 {
		return 0
	}
	return time.Duration(w.posSamples) * time.Second / time.Duration(w.sampleRate)
}

func (w *webmSource) ReadPCM(dst []int16) (int, error) {
	written := 0
	for written < len(dst) {
		if w.pcmOff < len(w.pcmBuf) {
			n := copy(dst[written:], w.pcmBuf[w.pcmOff:])
			w.pcmOff += n
			written += n
			w.posSamples += int64(n / w.channels)
			continue
		}
		if w.errEOF {
			if written > 0 {
				return written, nil
			}
			return 0, io.EOF
		}
		pkt, err := w.nextAudioPacket()
		if err != nil {
			if errors.Is(err, io.EOF) {
				w.errEOF = true
				if written > 0 {
					return written, nil
				}
			}
			return written, err
		}
		n, err := w.dec.Decode(pkt, w.frame)
		if err != nil {
			continue // skip corrupt packet gracefully
		}
		w.pcmBuf = w.frame[:n*w.channels]
		w.pcmOff = 0
	}
	return written, nil
}

func (w *webmSource) nextAudioPacket() ([]byte, error) {
	for {
		id, size, unknown, err := readEBMLElementHeader(w.rs)
		if err != nil {
			return nil, err
		}
		switch id {
		case ebmlIDCluster:
			// Descend into cluster elements.
			continue
		case ebmlIDTimecode:
			val := make([]byte, size)
			if _, err := io.ReadFull(w.rs, val); err != nil {
				return nil, err
			}
			w.curTimecode = readEBMLUint(val)
		case ebmlIDSimpleBlock:
			val := make([]byte, size)
			if _, err := io.ReadFull(w.rs, val); err != nil {
				return nil, err
			}
			trackNum, payload, ok := parseBlock(val)
			if ok && trackNum == w.audioTrackNum {
				return payload, nil
			}
		case ebmlIDBlockGroup:
			val := make([]byte, size)
			if _, err := io.ReadFull(w.rs, val); err != nil {
				return nil, err
			}
			br := bytes.NewReader(val)
			for br.Len() > 0 {
				bid, bsz, _, err := readEBMLElementHeader(br)
				if err != nil {
					break
				}
				bval := make([]byte, bsz)
				if _, err := io.ReadFull(br, bval); err != nil {
					break
				}
				if bid == ebmlIDBlock {
					trackNum, payload, ok := parseBlock(bval)
					if ok && trackNum == w.audioTrackNum {
						return payload, nil
					}
				}
			}
		default:
			if unknown {
				continue
			}
			if _, err := w.rs.Seek(int64(size), io.SeekCurrent); err != nil {
				return nil, err
			}
		}
	}
}

func (w *webmSource) Seek(pos time.Duration) error {
	if w.clustersStart == 0 {
		return nil
	}
	if _, err := w.rs.Seek(w.clustersStart, io.SeekStart); err != nil {
		return err
	}
	w.dec.Reset()
	w.pcmBuf = nil
	w.pcmOff = 0
	w.errEOF = false
	w.posSamples = 0
	w.curTimecode = 0
	if pos <= 0 || w.timecodeScale == 0 {
		return nil
	}
	targetTC := uint64(pos) / w.timecodeScale
	// Fast-skip blocks until cluster timecode reaches target.
	for {
		id, size, unknown, err := readEBMLElementHeader(w.rs)
		if err != nil {
			if errors.Is(err, io.EOF) {
				w.errEOF = true
				return nil
			}
			return err
		}
		if id == ebmlIDCluster {
			continue
		}
		if id == ebmlIDTimecode {
			val := make([]byte, size)
			if _, err := io.ReadFull(w.rs, val); err != nil {
				return err
			}
			w.curTimecode = readEBMLUint(val)
			if w.curTimecode >= targetTC {
				w.posSamples = int64(pos * time.Duration(w.sampleRate) / time.Second)
				return nil
			}
			continue
		}
		if !unknown {
			if _, err := w.rs.Seek(int64(size), io.SeekCurrent); err != nil {
				return err
			}
		}
	}
}

func (w *webmSource) Close() error {
	return w.rs.Close()
}

func parseBlock(b []byte) (trackNum uint64, payload []byte, ok bool) {
	if len(b) < 4 {
		return 0, nil, false
	}
	var err error
	var n int
	trackNum, n, err = readVINTBytes(b, true)
	if err != nil || n+3 > len(b) {
		return 0, nil, false
	}
	// Skip 2-byte relative timecode + 1-byte flags.
	return trackNum, b[n+3:], true
}

func readEBMLElementHeader(r io.Reader) (id, size uint64, unknown bool, err error) {
	id, _, err = readVINT(r, false)
	if err != nil {
		return 0, 0, false, err
	}
	var width int
	size, width, err = readVINT(r, true)
	if err != nil {
		return 0, 0, false, err
	}
	allOnes := uint64(1)<<(7*width) - 1
	if size == allOnes {
		unknown = true
	}
	return id, size, unknown, nil
}

func readVINT(r io.Reader, stripMarker bool) (val uint64, width int, err error) {
	var first [1]byte
	if _, err := io.ReadFull(r, first[:]); err != nil {
		return 0, 0, err
	}
	b := first[0]
	if b == 0 {
		return 0, 0, errors.New("ebml: invalid zero VINT byte")
	}
	mask := byte(0x80)
	width = 1
	for b&mask == 0 && width < 8 {
		mask >>= 1
		width++
	}
	if stripMarker {
		val = uint64(b &^ mask)
	} else {
		val = uint64(b)
	}
	for i := 1; i < width; i++ {
		if _, err := io.ReadFull(r, first[:]); err != nil {
			return 0, 0, err
		}
		val = (val << 8) | uint64(first[0])
	}
	return val, width, nil
}

func readVINTBytes(b []byte, stripMarker bool) (val uint64, width int, err error) {
	if len(b) == 0 || b[0] == 0 {
		return 0, 0, errors.New("ebml: invalid zero VINT")
	}
	mask := byte(0x80)
	width = 1
	for b[0]&mask == 0 && width < 8 {
		mask >>= 1
		width++
	}
	if width > len(b) {
		return 0, 0, io.ErrUnexpectedEOF
	}
	if stripMarker {
		val = uint64(b[0] &^ mask)
	} else {
		val = uint64(b[0])
	}
	for i := 1; i < width; i++ {
		val = (val << 8) | uint64(b[i])
	}
	return val, width, nil
}

func readEBMLUint(b []byte) uint64 {
	var v uint64
	for _, x := range b {
		v = (v << 8) | uint64(x)
	}
	return v
}

func readEBMLFloat(b []byte) float64 {
	switch len(b) {
	case 4:
		return float64(math.Float32frombits(binary.BigEndian.Uint32(b)))
	case 8:
		return math.Float64frombits(binary.BigEndian.Uint64(b))
	default:
		return 0
	}
}
