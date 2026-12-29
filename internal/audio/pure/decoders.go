//go:build !android

package pure

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"time"

	mp3 "github.com/hajimehoshi/go-mp3"
	"github.com/jfreymuth/oggvorbis"
	"github.com/fzn0x/mixmusic/aac"
	"github.com/mewkiz/flac"
	"github.com/tphakala/go-m4a"
	"github.com/tphakala/go-opus/oggopus"
	"github.com/tphakala/go-opus/opus"
)

type pcmSource interface {
	SampleRate() int
	Channels() int
	Duration() time.Duration
	Position() time.Duration
	ReadPCM(dst []int16) (int, error)
	Seek(pos time.Duration) error
	Close() error
}

func openSource(rs readSeekCloser) (pcmSource, error) {
	if _, err := rs.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	var hdr [16]byte
	n, err := io.ReadFull(rs, hdr[:])
	if err != nil && !errors.Is(err, io.ErrUnexpectedEOF) && !errors.Is(err, io.EOF) {
		return nil, err
	}
	if _, err := rs.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	b := hdr[:n]
	switch {
	case len(b) >= 8 && string(b[4:8]) == "ftyp":
		return openM4ASource(rs)
	case len(b) >= 4 && b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3:
		return openWebMSource(rs)
	case len(b) >= 4 && string(b[0:4]) == "fLaC":
		return openFLACSource(rs)
	case len(b) >= 4 && string(b[0:4]) == "OggS":
		return openOggSource(rs)
	case len(b) >= 12 && string(b[0:4]) == "RIFF" && string(b[8:12]) == "WAVE":
		return openWAVSource(rs)
	default:
		return openMP3Source(rs)
	}
}

// --- M4A / MP4 (AAC-LC & Opus) ---

type m4aSource struct {
	rs   readSeekCloser
	rd   *m4a.Reader
	info m4a.Info

	aacDec  *aac.Decoder
	opusDec *opus.Decoder

	pcmBuf     []int16
	pcmOff     int
	f32Buf     []float32
	opusFrame  []int16
	posSamples int64
	errEOF     bool
}

func openM4ASource(rs readSeekCloser) (*m4aSource, error) {
	rd, err := m4a.NewReader(rs)
	if err != nil {
		return nil, fmt.Errorf("m4a open: %w", err)
	}
	info := rd.Info()
	s := &m4aSource{
		rs:   rs,
		rd:   rd,
		info: info,
	}
	switch info.Codec {
	case m4a.CodecAACLC:
		cfg, err := aac.ParseConfig(info.ASC)
		if err != nil {
			return nil, fmt.Errorf("aac ParseConfig: %w", err)
		}
		dec, err := aac.NewDecoder(cfg)
		if err != nil {
			return nil, fmt.Errorf("aac NewDecoder: %w", err)
		}
		if sr := dec.SampleRate(); sr > 0 {
			s.info.SampleRate = sr
		}
		if dec.PS() {
			s.info.Channels = 2
		}
		s.aacDec = dec
		s.f32Buf = make([]float32, aac.MaxFrameLength*2)
	case m4a.CodecOpus:
		ch := info.Channels
		if ch <= 0 || ch > 2 {
			ch = 2
		}
		dec, err := opus.NewDecoder(48000, ch)
		if err != nil {
			return nil, fmt.Errorf("m4a opus decoder: %w", err)
		}
		s.opusDec = dec
		s.info.SampleRate = 48000
		s.info.Channels = ch
		s.opusFrame = make([]int16, 5760*ch)
	default:
		return nil, fmt.Errorf("unsupported m4a codec: %v", info.Codec)
	}
	return s, nil
}

func (s *m4aSource) SampleRate() int         { return s.info.SampleRate }
func (s *m4aSource) Channels() int           { return s.info.Channels }
func (s *m4aSource) Duration() time.Duration { return s.info.Duration }
func (s *m4aSource) Position() time.Duration {
	if s.info.SampleRate <= 0 {
		return 0
	}
	return time.Duration(s.posSamples) * time.Second / time.Duration(s.info.SampleRate)
}

func (s *m4aSource) ReadPCM(dst []int16) (int, error) {
	ch := s.info.Channels
	if ch <= 0 {
		ch = 2
	}
	written := 0
	for written < len(dst) {
		if s.pcmOff < len(s.pcmBuf) {
			n := copy(dst[written:], s.pcmBuf[s.pcmOff:])
			s.pcmOff += n
			written += n
			s.posSamples += int64(n / ch)
			continue
		}
		if s.errEOF {
			if written > 0 {
				return written, nil
			}
			return 0, io.EOF
		}
		au, err := s.rd.ReadFrame()
		if err != nil {
			if errors.Is(err, io.EOF) {
				s.errEOF = true
				if written > 0 {
					return written, nil
				}
			}
			return written, err
		}
		if s.aacDec != nil {
			nPerCh, err := s.aacDec.Decode(au, s.f32Buf)
			if err != nil {
				continue
			}
			if nPerCh == 0 {
				continue
			}
			if sr := s.aacDec.SampleRate(); sr > 0 && sr != s.info.SampleRate {
				s.info.SampleRate = sr
			}
			if s.aacDec.PS() && s.info.Channels < 2 {
				s.info.Channels = 2
				ch = 2
			}
			total := nPerCh * ch
			if total > len(s.f32Buf) {
				total = len(s.f32Buf)
			}
			if cap(s.pcmBuf) < total {
				s.pcmBuf = make([]int16, total)
			} else {
				s.pcmBuf = s.pcmBuf[:total]
			}
			for i := range total {
				v := s.f32Buf[i]
				if v > 1 {
					v = 1
				} else if v < -1 {
					v = -1
				}
				s.pcmBuf[i] = int16(v * 32767)
			}
			s.pcmOff = 0
		} else if s.opusDec != nil {
			n, err := s.opusDec.Decode(au, s.opusFrame)
			if err != nil {
				continue
			}
			s.pcmBuf = s.opusFrame[:n*ch]
			s.pcmOff = 0
		}
	}
	return written, nil
}

func (s *m4aSource) Seek(pos time.Duration) error {
	if pos < 0 {
		pos = 0
	}
	sample, _, err := s.rd.SeekTime(pos)
	if err != nil {
		return err
	}
	if err := s.rd.SeekSample(sample); err != nil {
		return err
	}
	if s.aacDec != nil {
		s.aacDec.Reset()
	}
	if s.opusDec != nil {
		s.opusDec.Reset()
	}
	s.pcmBuf = nil
	s.pcmOff = 0
	s.errEOF = false
	s.posSamples = int64(pos * time.Duration(s.info.SampleRate) / time.Second)
	return nil
}

func (s *m4aSource) Close() error {
	return s.rs.Close()
}

// --- MP3 ---

type mp3Source struct {
	rs         readSeekCloser
	dec        *mp3.Decoder
	sampleRate int
	posSamples int64
	byteBuf    []byte
}

func openMP3Source(rs readSeekCloser) (*mp3Source, error) {
	dec, err := mp3.NewDecoder(rs)
	if err != nil {
		return nil, fmt.Errorf("mp3 open: %w", err)
	}
	return &mp3Source{
		rs:         rs,
		dec:        dec,
		sampleRate: dec.SampleRate(),
	}, nil
}

func (s *mp3Source) SampleRate() int { return s.sampleRate }
func (s *mp3Source) Channels() int   { return 2 }
func (s *mp3Source) Duration() time.Duration {
	if s.sampleRate <= 0 {
		return 0
	}
	samples := s.dec.Length() / 4 // stereo int16
	return time.Duration(samples) * time.Second / time.Duration(s.sampleRate)
}
func (s *mp3Source) Position() time.Duration {
	if s.sampleRate <= 0 {
		return 0
	}
	return time.Duration(s.posSamples) * time.Second / time.Duration(s.sampleRate)
}

func (s *mp3Source) ReadPCM(dst []int16) (int, error) {
	need := len(dst) * 2
	if len(s.byteBuf) < need {
		s.byteBuf = make([]byte, need)
	}
	n, err := s.dec.Read(s.byteBuf[:need])
	ns := n / 2
	for i := range ns {
		dst[i] = int16(binary.LittleEndian.Uint16(s.byteBuf[i*2 : i*2+2]))
	}
	s.posSamples += int64(ns / 2)
	return ns, err
}

func (s *mp3Source) Seek(pos time.Duration) error {
	if pos < 0 {
		pos = 0
	}
	bytePos := (int64(pos) * int64(s.sampleRate) / int64(time.Second)) * 4
	bytePos -= bytePos % 4
	if _, err := s.dec.Seek(bytePos, io.SeekStart); err != nil {
		return err
	}
	s.posSamples = bytePos / 4
	return nil
}

func (s *mp3Source) Close() error { return s.rs.Close() }

// --- FLAC ---

type flacSource struct {
	rs         readSeekCloser
	st         *flac.Stream
	sampleRate int
	channels   int
	bps        int
	pcmBuf     []int16
	pcmOff     int
	posSamples int64
	errEOF     bool
}

func openFLACSource(rs readSeekCloser) (*flacSource, error) {
	st, err := flac.New(rs)
	if err != nil {
		return nil, fmt.Errorf("flac open: %w", err)
	}
	return &flacSource{
		rs:         rs,
		st:         st,
		sampleRate: int(st.Info.SampleRate),
		channels:   int(st.Info.NChannels),
		bps:        int(st.Info.BitsPerSample),
	}, nil
}

func (s *flacSource) SampleRate() int { return s.sampleRate }
func (s *flacSource) Channels() int   { return s.channels }
func (s *flacSource) Duration() time.Duration {
	if s.sampleRate <= 0 {
		return 0
	}
	return time.Duration(s.st.Info.NSamples) * time.Second / time.Duration(s.sampleRate)
}
func (s *flacSource) Position() time.Duration {
	if s.sampleRate <= 0 {
		return 0
	}
	return time.Duration(s.posSamples) * time.Second / time.Duration(s.sampleRate)
}

func (s *flacSource) ReadPCM(dst []int16) (int, error) {
	written := 0
	for written < len(dst) {
		if s.pcmOff < len(s.pcmBuf) {
			n := copy(dst[written:], s.pcmBuf[s.pcmOff:])
			s.pcmOff += n
			written += n
			s.posSamples += int64(n / s.channels)
			continue
		}
		if s.errEOF {
			if written > 0 {
				return written, nil
			}
			return 0, io.EOF
		}
		fr, err := s.st.ParseNext()
		if err != nil {
			if errors.Is(err, io.EOF) {
				s.errEOF = true
				if written > 0 {
					return written, nil
				}
			}
			return written, err
		}
		ns := len(fr.Subframes[0].Samples)
		need := ns * s.channels
		if cap(s.pcmBuf) < need {
			s.pcmBuf = make([]int16, need)
		} else {
			s.pcmBuf = s.pcmBuf[:need]
		}
		shift := s.bps - 16
		for i := range ns {
			for ch := range s.channels {
				v := fr.Subframes[ch].Samples[i]
				if shift > 0 {
					v >>= shift
				} else if shift < 0 {
					v <<= -shift
				}
				s.pcmBuf[i*s.channels+ch] = int16(v)
			}
		}
		s.pcmOff = 0
	}
	return written, nil
}

func (s *flacSource) Seek(pos time.Duration) error {
	if pos < 0 {
		pos = 0
	}
	sampleNum := uint64(int64(pos) * int64(s.sampleRate) / int64(time.Second))
	if _, err := s.st.Seek(sampleNum); err != nil {
		return err
	}
	s.pcmBuf = nil
	s.pcmOff = 0
	s.errEOF = false
	s.posSamples = int64(sampleNum)
	return nil
}

func (s *flacSource) Close() error { return s.rs.Close() }

// --- OGG (Opus or Vorbis) ---

func openOggSource(rs readSeekCloser) (pcmSource, error) {
	var sniff [64]byte
	n, _ := io.ReadFull(rs, sniff[:])
	_, _ = rs.Seek(0, io.SeekStart)
	if bytes.Contains(sniff[:n], []byte("OpusHead")) {
		dec, err := oggopus.NewDecoder(rs)
		if err != nil {
			return nil, fmt.Errorf("oggopus open: %w", err)
		}
		return &oggOpusSource{rs: rs, dec: dec, channels: 2}, nil
	}
	dec, err := oggvorbis.NewReader(rs)
	if err != nil {
		return nil, fmt.Errorf("oggvorbis open: %w", err)
	}
	return &oggVorbisSource{rs: rs, dec: dec}, nil
}

type oggOpusSource struct {
	rs         readSeekCloser
	dec        *oggopus.Decoder
	channels   int
	byteBuf    []byte
	posSamples int64
}

func (s *oggOpusSource) SampleRate() int         { return oggopus.OutputSampleRate }
func (s *oggOpusSource) Channels() int           { return s.channels }
func (s *oggOpusSource) Duration() time.Duration { return 0 }
func (s *oggOpusSource) Position() time.Duration {
	return time.Duration(s.posSamples) * time.Second / time.Duration(oggopus.OutputSampleRate)
}
func (s *oggOpusSource) ReadPCM(dst []int16) (int, error) {
	need := len(dst) * 2
	if len(s.byteBuf) < need {
		s.byteBuf = make([]byte, need)
	}
	n, err := s.dec.Read(s.byteBuf[:need])
	ns := n / 2
	for i := range ns {
		dst[i] = int16(binary.LittleEndian.Uint16(s.byteBuf[i*2 : i*2+2]))
	}
	s.posSamples += int64(ns / s.channels)
	return ns, err
}
func (s *oggOpusSource) Seek(pos time.Duration) error { return nil }
func (s *oggOpusSource) Close() error                 { return s.rs.Close() }

type oggVorbisSource struct {
	rs         readSeekCloser
	dec        *oggvorbis.Reader
	fbuf       []float32
	posSamples int64
}

func (s *oggVorbisSource) SampleRate() int { return s.dec.SampleRate() }
func (s *oggVorbisSource) Channels() int   { return s.dec.Channels() }
func (s *oggVorbisSource) Duration() time.Duration {
	sr := s.dec.SampleRate()
	if sr <= 0 {
		return 0
	}
	return time.Duration(s.dec.Length()) * time.Second / time.Duration(sr)
}
func (s *oggVorbisSource) Position() time.Duration {
	sr := s.dec.SampleRate()
	if sr <= 0 {
		return 0
	}
	return time.Duration(s.posSamples) * time.Second / time.Duration(sr)
}
func (s *oggVorbisSource) ReadPCM(dst []int16) (int, error) {
	if len(s.fbuf) < len(dst) {
		s.fbuf = make([]float32, len(dst))
	}
	n, err := s.dec.Read(s.fbuf[:len(dst)])
	for i := range n {
		v := s.fbuf[i]
		if v > 1 {
			v = 1
		} else if v < -1 {
			v = -1
		}
		dst[i] = int16(v * 32767)
	}
	ch := s.dec.Channels()
	if ch > 0 {
		s.posSamples += int64(n / ch)
	}
	return n, err
}
func (s *oggVorbisSource) Seek(pos time.Duration) error {
	if pos < 0 {
		pos = 0
	}
	frame := int64(pos) * int64(s.dec.SampleRate()) / int64(time.Second)
	if err := s.dec.SetPosition(frame); err != nil {
		return err
	}
	s.posSamples = frame
	return nil
}
func (s *oggVorbisSource) Close() error { return s.rs.Close() }

// --- WAV (PCM int16) ---

type wavSource struct {
	rs         readSeekCloser
	sampleRate int
	channels   int
	dataOffset int64
	dataSize   int64
	posBytes   int64
	byteBuf    []byte
}

func openWAVSource(rs readSeekCloser) (*wavSource, error) {
	var hdr [12]byte
	if _, err := io.ReadFull(rs, hdr[:]); err != nil {
		return nil, err
	}
	w := &wavSource{rs: rs, sampleRate: 44100, channels: 2}
	for {
		var ch [8]byte
		if _, err := io.ReadFull(rs, ch[:]); err != nil {
			break
		}
		cid := string(ch[0:4])
		csz := int64(binary.LittleEndian.Uint32(ch[4:8]))
		if cid == "fmt " {
			fmtBuf := make([]byte, csz)
			if _, err := io.ReadFull(rs, fmtBuf); err != nil {
				return nil, err
			}
			if len(fmtBuf) >= 16 {
				w.channels = int(binary.LittleEndian.Uint16(fmtBuf[2:4]))
				w.sampleRate = int(binary.LittleEndian.Uint32(fmtBuf[4:8]))
			}
		} else if cid == "data" {
			off, _ := rs.Seek(0, io.SeekCurrent)
			w.dataOffset = off
			w.dataSize = csz
			break
		} else {
			if _, err := rs.Seek(csz, io.SeekCurrent); err != nil {
				return nil, err
			}
		}
	}
	if w.dataOffset == 0 {
		return nil, errors.New("wav: missing data chunk")
	}
	return w, nil
}

func (s *wavSource) SampleRate() int { return s.sampleRate }
func (s *wavSource) Channels() int   { return s.channels }
func (s *wavSource) Duration() time.Duration {
	bps := int64(s.sampleRate * s.channels * 2)
	if bps <= 0 {
		return 0
	}
	return time.Duration(s.dataSize) * time.Second / time.Duration(bps)
}
func (s *wavSource) Position() time.Duration {
	bps := int64(s.sampleRate * s.channels * 2)
	if bps <= 0 {
		return 0
	}
	return time.Duration(s.posBytes) * time.Second / time.Duration(bps)
}
func (s *wavSource) ReadPCM(dst []int16) (int, error) {
	rem := s.dataSize - s.posBytes
	if rem <= 0 {
		return 0, io.EOF
	}
	need := int64(len(dst) * 2)
	if need > rem {
		need = rem
	}
	if int64(len(s.byteBuf)) < need {
		s.byteBuf = make([]byte, need)
	}
	n, err := s.rs.Read(s.byteBuf[:need])
	s.posBytes += int64(n)
	ns := n / 2
	for i := range ns {
		dst[i] = int16(binary.LittleEndian.Uint16(s.byteBuf[i*2 : i*2+2]))
	}
	return ns, err
}
func (s *wavSource) Seek(pos time.Duration) error {
	if pos < 0 {
		pos = 0
	}
	align := int64(s.channels * 2)
	off := (int64(pos) * int64(s.sampleRate) / int64(time.Second)) * align
	if off > s.dataSize {
		off = s.dataSize
	}
	off -= off % align
	if _, err := s.rs.Seek(s.dataOffset+off, io.SeekStart); err != nil {
		return err
	}
	s.posBytes = off
	return nil
}
func (s *wavSource) Close() error { return s.rs.Close() }
