package ui

import (
	"context"
	"image"
	"image/color"
	"sync"
	"time"

	"bpmine/internal/imgcache"

	gioapp "gioui.org/app"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/paint"
	"gioui.org/widget"
)

type artCache struct {
	mu      sync.Mutex
	ops     map[string]paint.ImageOp
	accents map[string]color.NRGBA
	loading map[string]bool
	failed  map[string]bool
}

func newArtCache() *artCache {
	return &artCache{
		ops:     make(map[string]paint.ImageOp),
		accents: make(map[string]color.NRGBA),
		loading: make(map[string]bool),
		failed:  make(map[string]bool),
	}
}

func (a *artCache) get(rawURL string, ic *imgcache.Cache, win *gioapp.Window) (paint.ImageOp, bool) {
	if rawURL == "" || ic == nil {
		return paint.ImageOp{}, false
	}
	a.mu.Lock()
	if op, ok := a.ops[rawURL]; ok {
		a.mu.Unlock()
		return op, true
	}
	if a.loading[rawURL] || a.failed[rawURL] {
		a.mu.Unlock()
		return paint.ImageOp{}, false
	}
	a.loading[rawURL] = true
	a.mu.Unlock()

	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		img, err := ic.Get(ctx, rawURL)
		a.mu.Lock()
		delete(a.loading, rawURL)
		if err != nil {
			a.failed[rawURL] = true
			a.mu.Unlock()
			return
		}
		a.ops[rawURL] = paint.NewImageOp(img)
		if ac, ok := extractAccent(img); ok {
			a.accents[rawURL] = ac
		}
		a.mu.Unlock()
		if win != nil {
			win.Invalidate()
		}
	}()
	return paint.ImageOp{}, false
}

func (a *artCache) accent(rawURL string) (color.NRGBA, bool) {
	if rawURL == "" {
		return color.NRGBA{}, false
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	c, ok := a.accents[rawURL]
	return c, ok
}

// extractAccent samples an image on a sparse grid and returns the most saturated mid-brightness color.
func extractAccent(img image.Image) (color.NRGBA, bool) {
	if img == nil {
		return color.NRGBA{}, false
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	if w <= 0 || h <= 0 {
		return color.NRGBA{}, false
	}
	stepX := max(1, w/16)
	stepY := max(1, h/16)
	var best color.NRGBA
	bestScore := float64(0)
	for y := b.Min.Y; y < b.Max.Y; y += stepY {
		for x := b.Min.X; x < b.Max.X; x += stepX {
			c := color.NRGBAModel.Convert(img.At(x, y)).(color.NRGBA)
			r, g, bl := float64(c.R), float64(c.G), float64(c.B)
			mx := max(r, max(g, bl))
			mn := min(r, min(g, bl))
			if mx < 45 || mx > 245 {
				continue
			}
			sat := (mx - mn) / mx
			// Prefer vivid, mid-luminance tones.
			lum := 0.299*r + 0.587*g + 0.114*bl
			lumWeight := 1.0 - absF(lum-128.0)/140.0
			if lumWeight < 0.2 {
				continue
			}
			score := sat * lumWeight
			if score > bestScore {
				bestScore = score
				best = color.NRGBA{R: c.R, G: c.G, B: c.B, A: 0xFF}
			}
		}
	}
	if bestScore < 0.15 {
		return color.NRGBA{}, false
	}
	return best, true
}

func absF(v float64) float64 {
	if v < 0 {
		return -v
	}
	return v
}

// drawCoverArt draws cover artwork aspect-fill, or a flat Metro geometric placeholder.
func drawCoverArt(gtx layout.Context, colors ThemeColors, size image.Point, src paint.ImageOp, hasArt bool) layout.Dimensions {
	if size.X <= 0 || size.Y <= 0 {
		return layout.Dimensions{Size: size}
	}
	fillSolid(gtx.Ops, image.Rect(0, 0, size.X, size.Y), colors.TileSurface)
	if hasArt {
		cgtx := gtx
		cgtx.Constraints = layout.Exact(size)
		widget.Image{
			Src: src,
			Fit: widget.Cover,
		}.Layout(cgtx)
	} else {
		// Flat Metro geometric accent placeholder
		fillSolid(gtx.Ops, image.Rect(0, 0, size.X, size.Y), colors.TileSurface)
		accentBar := image.Rect(0, size.Y-max(4, size.Y/10), size.X, size.Y)
		fillSolid(gtx.Ops, accentBar, colors.Accent)
		isz := min(size.X, size.Y) / 3
		ox := (size.X - isz) / 2
		oy := (size.Y - isz) / 2
		trans := op.Offset(image.Pt(ox, oy)).Push(gtx.Ops)
		drawIconAlbum(gtx.Ops, image.Pt(isz, isz), colors.TextSecondary)
		trans.Pop()
	}
	return layout.Dimensions{Size: size}
}
