package ui

import (
	"image"
	"image/color"
	"math"

	"gioui.org/f32"
	"gioui.org/op"
	"gioui.org/op/clip"
	"gioui.org/op/paint"
)

func opPaintFill(ops *op.Ops, col color.NRGBA) {
	paint.ColorOp{Color: col}.Add(ops)
	paint.PaintOp{}.Add(ops)
}

func drawPoly(ops *op.Ops, pts []f32.Point, col color.NRGBA) {
	if len(pts) < 3 {
		return
	}
	var p clip.Path
	p.Begin(ops)
	p.MoveTo(pts[0])
	for _, pt := range pts[1:] {
		p.LineTo(pt)
	}
	p.Close()
	defer clip.Outline{Path: p.End()}.Op().Push(ops).Pop()
	opPaintFill(ops, col)
}

func drawIconPlay(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	// Optically shift triangle slightly toward its point (+4%).
	drawPoly(ops, []f32.Point{
		f32.Pt(w*0.28, h*0.14),
		f32.Pt(w*0.88, h*0.50),
		f32.Pt(w*0.28, h*0.86),
	}, col)
}

func drawIconPause(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := sz.X, sz.Y
	bw := max(2, int(float32(w)*0.22))
	gap := max(2, int(float32(w)*0.16))
	x1 := (w - bw*2 - gap) / 2
	y1 := int(float32(h) * 0.18)
	y2 := int(float32(h) * 0.82)
	fillSolid(ops, image.Rect(x1, y1, x1+bw, y2), col)
	fillSolid(ops, image.Rect(x1+bw+gap, y1, x1+bw*2+gap, y2), col)
}

func drawIconPrev(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bw := max(2, int(w*0.12))
	fillSolid(ops, image.Rect(int(w*0.18), int(h*0.20), int(w*0.18)+bw, int(h*0.80)), col)
	drawPoly(ops, []f32.Point{
		f32.Pt(w*0.82, h*0.20),
		f32.Pt(w*0.34, h*0.50),
		f32.Pt(w*0.82, h*0.80),
	}, col)
}

func drawIconNext(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bw := max(2, int(w*0.12))
	drawPoly(ops, []f32.Point{
		f32.Pt(w*0.18, h*0.20),
		f32.Pt(w*0.66, h*0.50),
		f32.Pt(w*0.18, h*0.80),
	}, col)
	x := int(w*0.82) - bw
	fillSolid(ops, image.Rect(x, int(h*0.20), x+bw, int(h*0.80)), col)
}

func drawStrokePath(ops *op.Ops, pts []f32.Point, strokeW float32, closed bool, col color.NRGBA) {
	if len(pts) < 2 {
		return
	}
	var p clip.Path
	p.Begin(ops)
	p.MoveTo(pts[0])
	for _, pt := range pts[1:] {
		p.LineTo(pt)
	}
	if closed {
		p.Close()
	}
	defer clip.Stroke{Path: p.End(), Width: strokeW}.Op().Push(ops).Pop()
	opPaintFill(ops, col)
}

// dir: 0=left, 1=right, 2=up, 3=down
func drawIconChevron(ops *op.Ops, sz image.Point, dir int, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(2), w*0.12)
	var pts []f32.Point
	switch dir {
	case 0: // left
		pts = []f32.Point{f32.Pt(w*0.66, h*0.20), f32.Pt(w*0.34, h*0.50), f32.Pt(w*0.66, h*0.80)}
	case 1: // right
		pts = []f32.Point{f32.Pt(w*0.34, h*0.20), f32.Pt(w*0.66, h*0.50), f32.Pt(w*0.34, h*0.80)}
	case 2: // up
		pts = []f32.Point{f32.Pt(w*0.20, h*0.65), f32.Pt(w*0.50, h*0.35), f32.Pt(w*0.80, h*0.65)}
	default: // down
		pts = []f32.Point{f32.Pt(w*0.20, h*0.35), f32.Pt(w*0.50, h*0.65), f32.Pt(w*0.80, h*0.35)}
	}
	drawStrokePath(ops, pts, sw, false, col)
}

func drawIconEQ(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	heights := [5]float32{0.30, 0.58, 0.88, 0.52, 0.34}
	bw := max(2, int(w*0.11))
	step := w / 5
	for i, hf := range heights {
		cx := int(step*float32(i) + (step-float32(bw))/2)
		bh := int(h * hf)
		y1 := (sz.Y - bh) / 2
		fillSolid(ops, image.Rect(cx, y1, cx+bw, y1+bh), col)
	}
}

func drawIconHeart(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	pts := []f32.Point{
		f32.Pt(w*0.50, h*0.84),
		f32.Pt(w*0.14, h*0.48),
		f32.Pt(w*0.14, h*0.28),
		f32.Pt(w*0.30, h*0.16),
		f32.Pt(w*0.50, h*0.32),
		f32.Pt(w*0.70, h*0.16),
		f32.Pt(w*0.86, h*0.28),
		f32.Pt(w*0.86, h*0.48),
	}
	drawStrokePath(ops, pts, sw, true, col)
}

func drawIconBolt(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	pts := []f32.Point{
		f32.Pt(w*0.58, h*0.10),
		f32.Pt(w*0.24, h*0.54),
		f32.Pt(w*0.50, h*0.54),
		f32.Pt(w*0.42, h*0.90),
		f32.Pt(w*0.76, h*0.46),
		f32.Pt(w*0.50, h*0.46),
	}
	drawStrokePath(ops, pts, sw, true, col)
}

func drawIconAlbum(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	cx, cy := w/2, h/2
	sw := max(float32(1.8), w*0.09)
	drawCircleStroke(ops, cx, cy, w*0.38, sw, col)
	drawCircleStroke(ops, cx, cy, w*0.12, sw, col)
}

func drawCircleStroke(ops *op.Ops, cx, cy, r, sw float32, col color.NRGBA) {
	const segs = 24
	pts := make([]f32.Point, segs)
	for i := range segs {
		a := float64(i) * 2 * math.Pi / segs
		pts[i] = f32.Pt(cx+r*float32(math.Cos(a)), cy+r*float32(math.Sin(a)))
	}
	drawStrokePath(ops, pts, sw, true, col)
}

func drawIconWaves(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	for _, yf := range [3]float32{0.28, 0.50, 0.72} {
		pts := []f32.Point{
			f32.Pt(w*0.10, h*yf),
			f32.Pt(w*0.30, h*(yf-0.08)),
			f32.Pt(w*0.50, h*yf),
			f32.Pt(w*0.70, h*(yf+0.08)),
			f32.Pt(w*0.90, h*yf),
		}
		drawStrokePath(ops, pts, sw, false, col)
	}
}

func drawIconSparkle(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	mainStar := []f32.Point{
		f32.Pt(w*0.44, h*0.14),
		f32.Pt(w*0.54, h*0.40),
		f32.Pt(w*0.80, h*0.50),
		f32.Pt(w*0.54, h*0.60),
		f32.Pt(w*0.44, h*0.86),
		f32.Pt(w*0.34, h*0.60),
		f32.Pt(w*0.08, h*0.50),
		f32.Pt(w*0.34, h*0.40),
	}
	drawStrokePath(ops, mainStar, sw, true, col)
	fillSolid(ops, image.Rect(int(w*0.76), int(h*0.14), int(w*0.84), int(h*0.26)), col)
}

func drawIconDownloadDone(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.22, h*0.46),
		f32.Pt(w*0.42, h*0.66),
		f32.Pt(w*0.78, h*0.26),
	}, sw, false, col)
	fillSolid(ops, image.Rect(int(w*0.20), int(h*0.78), int(w*0.80), int(h*0.78)+max(2, int(sw))), col)
}

func drawIconArrowRight(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.18, h*0.50), f32.Pt(w*0.80, h*0.50)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.56, h*0.24),
		f32.Pt(w*0.82, h*0.50),
		f32.Pt(w*0.56, h*0.76),
	}, sw, false, col)
}

func drawIconSearch(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	drawCircleStroke(ops, w*0.42, h*0.42, w*0.26, sw, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.62, h*0.62), f32.Pt(w*0.86, h*0.86)}, sw, false, col)
}

func drawIconMenu(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bh := max(2, int(h*0.11))
	x1, x2 := int(w*0.16), int(w*0.84)
	for _, yf := range [3]float32{0.26, 0.50, 0.74} {
		y := int(h*yf) - bh/2
		fillSolid(ops, image.Rect(x1, y, x2, y+bh), col)
	}
}

func drawIconClose(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(2), w*0.10)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.22, h*0.22), f32.Pt(w*0.78, h*0.78)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.78, h*0.22), f32.Pt(w*0.22, h*0.78)}, sw, false, col)
}

func drawIconFolder(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	pts := []f32.Point{
		f32.Pt(w*0.12, h*0.24),
		f32.Pt(w*0.42, h*0.24),
		f32.Pt(w*0.52, h*0.34),
		f32.Pt(w*0.88, h*0.34),
		f32.Pt(w*0.88, h*0.80),
		f32.Pt(w*0.12, h*0.80),
	}
	drawStrokePath(ops, pts, sw, true, col)
}

func drawIconHeartFilled(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	pts := []f32.Point{
		f32.Pt(w*0.50, h*0.86),
		f32.Pt(w*0.12, h*0.48),
		f32.Pt(w*0.12, h*0.26),
		f32.Pt(w*0.30, h*0.14),
		f32.Pt(w*0.50, h*0.30),
		f32.Pt(w*0.70, h*0.14),
		f32.Pt(w*0.88, h*0.26),
		f32.Pt(w*0.88, h*0.48),
	}
	drawPoly(ops, pts, col)
}

func drawIconSliders(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(2, int(h*0.08))
	x1, x2 := int(w*0.14), int(w*0.86)
	knobs := [3]float32{0.35, 0.70, 0.45}
	for i, kf := range knobs {
		y := int(h * (0.25 + float32(i)*0.25))
		fillSolid(ops, image.Rect(x1, y-sw/2, x2, y+sw/2), col)
		kx := int(w * kf)
		kh := max(4, int(h*0.14))
		fillSolid(ops, image.Rect(kx-sw, y-kh/2, kx+sw, y+kh/2), col)
	}
}

func drawIconPlus(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	t := max(2, int(w*0.12))
	cx, cy := sz.X/2, sz.Y/2
	fillSolid(ops, image.Rect(int(w*0.18), cy-t/2, int(w*0.82), cy+t/2), col)
	fillSolid(ops, image.Rect(cx-t/2, int(h*0.18), cx+t/2, int(h*0.82)), col)
}

func drawIconTrash(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.08)
	fillSolid(ops, image.Rect(int(w*0.20), int(h*0.24), int(w*0.80), int(h*0.24)+max(2, int(sw))), col)
	fillSolid(ops, image.Rect(int(w*0.38), int(h*0.14), int(w*0.62), int(h*0.14)+max(2, int(sw))), col)
	pts := []f32.Point{
		f32.Pt(w*0.26, h*0.30),
		f32.Pt(w*0.32, h*0.86),
		f32.Pt(w*0.68, h*0.86),
		f32.Pt(w*0.74, h*0.30),
	}
	drawStrokePath(ops, pts, sw, true, col)
}

func drawIconDragHandle(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bh := max(2, int(h*0.10))
	x1, x2 := int(w*0.18), int(w*0.82)
	for _, yf := range [3]float32{0.32, 0.50, 0.68} {
		y := int(h*yf) - bh/2
		fillSolid(ops, image.Rect(x1, y, x2, y+bh), col)
	}
}

func drawIconSunMoon(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	drawCircleStroke(ops, w*0.50, h*0.50, w*0.32, sw, col)
	drawPoly(ops, []f32.Point{
		f32.Pt(w*0.50, h*0.18),
		f32.Pt(w*0.68, h*0.24),
		f32.Pt(w*0.80, h*0.40),
		f32.Pt(w*0.80, h*0.60),
		f32.Pt(w*0.68, h*0.76),
		f32.Pt(w*0.50, h*0.82),
	}, col)
}

func drawIconLibrary(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	// Front square
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.28, h*0.14),
		f32.Pt(w*0.86, h*0.14),
		f32.Pt(w*0.86, h*0.72),
		f32.Pt(w*0.28, h*0.72),
	}, sw, true, col)
	// Back L-frame
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.14, h*0.30),
		f32.Pt(w*0.14, h*0.86),
		f32.Pt(w*0.70, h*0.86),
	}, sw, false, col)
	// Music note bar inside
	bw := max(2, int(w*0.09))
	fillSolid(ops, image.Rect(int(w*0.56), int(h*0.28), int(w*0.56)+bw, int(h*0.58)), col)
	fillSolid(ops, image.Rect(int(w*0.44), int(h*0.50), int(w*0.64), int(h*0.60)), col)
}

func drawIconQueue(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bh := max(2, int(h*0.09))
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.26), int(w*0.64), int(h*0.26)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.48), int(w*0.64), int(h*0.48)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.70), int(w*0.48), int(h*0.70)+bh), col)
	// Small note stem on right
	bw := max(2, int(w*0.08))
	fillSolid(ops, image.Rect(int(w*0.72), int(h*0.34), int(w*0.72)+bw, int(h*0.76)), col)
	fillSolid(ops, image.Rect(int(w*0.72), int(h*0.34), int(w*0.88), int(h*0.34)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.62), int(h*0.66), int(w*0.78), int(h*0.78)), col)
}

func drawIconShuffle(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.16, h*0.30), f32.Pt(w*0.34, h*0.30), f32.Pt(w*0.66, h*0.70), f32.Pt(w*0.84, h*0.70)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.16, h*0.70), f32.Pt(w*0.34, h*0.70), f32.Pt(w*0.66, h*0.30), f32.Pt(w*0.84, h*0.30)}, sw, false, col)
	// Arrow heads
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.74, h*0.20), f32.Pt(w*0.86, h*0.30), f32.Pt(w*0.74, h*0.40)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.74, h*0.60), f32.Pt(w*0.86, h*0.70), f32.Pt(w*0.74, h*0.80)}, sw, false, col)
}

func drawIconRepeat(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.18, h*0.46), f32.Pt(w*0.18, h*0.28), f32.Pt(w*0.82, h*0.28)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.70, h*0.16), f32.Pt(w*0.84, h*0.28), f32.Pt(w*0.70, h*0.40)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.82, h*0.54), f32.Pt(w*0.82, h*0.72), f32.Pt(w*0.18, h*0.72)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.30, h*0.60), f32.Pt(w*0.16, h*0.72), f32.Pt(w*0.30, h*0.84)}, sw, false, col)
}

func drawIconVolume(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawPoly(ops, []f32.Point{
		f32.Pt(w*0.16, h*0.38),
		f32.Pt(w*0.32, h*0.38),
		f32.Pt(w*0.52, h*0.20),
		f32.Pt(w*0.52, h*0.80),
		f32.Pt(w*0.32, h*0.62),
		f32.Pt(w*0.16, h*0.62),
	}, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.64, h*0.36), f32.Pt(w*0.70, h*0.50), f32.Pt(w*0.64, h*0.64)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.76, h*0.24), f32.Pt(w*0.86, h*0.50), f32.Pt(w*0.76, h*0.76)}, sw, false, col)
}

func drawIconRestart(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	const segs = 18
	pts := make([]f32.Point, segs)
	cx, cy, r := w*0.50, h*0.52, w*0.32
	for i := range segs {
		a := -math.Pi*0.75 + float64(i)*(1.55*math.Pi)/float64(segs-1)
		pts[i] = f32.Pt(cx+r*float32(math.Cos(a)), cy+r*float32(math.Sin(a)))
	}
	drawStrokePath(ops, pts, sw, false, col)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.22, h*0.18),
		f32.Pt(w*0.22, h*0.40),
		f32.Pt(w*0.44, h*0.40),
	}, sw, false, col)
}

func drawIconPlaylistAdd(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	bh := max(2, int(h*0.09))
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.26), int(w*0.66), int(h*0.26)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.48), int(w*0.66), int(h*0.48)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.70), int(w*0.48), int(h*0.70)+bh), col)
	// Plus on bottom right
	fillSolid(ops, image.Rect(int(w*0.58), int(h*0.66), int(w*0.88), int(h*0.66)+bh), col)
	fillSolid(ops, image.Rect(int(w*0.70), int(h*0.52), int(w*0.70)+bh, int(h*0.86)), col)
}

func drawIconQueueNext(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.16, h*0.20),
		f32.Pt(w*0.84, h*0.20),
		f32.Pt(w*0.84, h*0.74),
		f32.Pt(w*0.16, h*0.74),
	}, sw, true, col)
	bh := max(2, int(h*0.08))
	fillSolid(ops, image.Rect(int(w*0.46), int(h*0.32), int(w*0.46)+bh, int(h*0.62)), col)
	fillSolid(ops, image.Rect(int(w*0.32), int(h*0.43), int(w*0.64), int(h*0.43)+bh), col)
}

func drawIconHeadphones(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	const segs = 14
	pts := make([]f32.Point, segs)
	cx, cy, r := w*0.50, h*0.50, w*0.34
	for i := range segs {
		a := math.Pi + float64(i)*math.Pi/float64(segs-1)
		pts[i] = f32.Pt(cx+r*float32(math.Cos(a)), cy+r*float32(math.Sin(a)))
	}
	drawStrokePath(ops, pts, sw, false, col)
	fillSolid(ops, image.Rect(int(w*0.14), int(h*0.50), int(w*0.28), int(h*0.80)), col)
	fillSolid(ops, image.Rect(int(w*0.72), int(h*0.50), int(w*0.86), int(h*0.80)), col)
}

func drawIconSpeaker(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.26, h*0.14),
		f32.Pt(w*0.74, h*0.14),
		f32.Pt(w*0.74, h*0.86),
		f32.Pt(w*0.26, h*0.86),
	}, sw, true, col)
	drawCircleStroke(ops, w*0.50, h*0.32, w*0.06, sw, col)
	drawCircleStroke(ops, w*0.50, h*0.62, w*0.14, sw, col)
}

func drawIconArrowLeft(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.8), w*0.09)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.20, h*0.50), f32.Pt(w*0.82, h*0.50)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.44, h*0.24),
		f32.Pt(w*0.18, h*0.50),
		f32.Pt(w*0.44, h*0.76),
	}, sw, false, col)
}

func drawIconSixDots(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	d := max(2, int(w*0.14))
	cols := [2]float32{0.36, 0.64}
	rows := [3]float32{0.26, 0.50, 0.74}
	for _, xf := range cols {
		for _, yf := range rows {
			cx, cy := int(w*xf)-d/2, int(h*yf)-d/2
			fillSolid(ops, image.Rect(cx, cy, cx+d, cy+d), col)
		}
	}
}

func drawIconOpenInNew(ops *op.Ops, sz image.Point, col color.NRGBA) {
	w, h := float32(sz.X), float32(sz.Y)
	sw := max(float32(1.6), w*0.08)
	drawStrokePath(ops, []f32.Point{
		f32.Pt(w*0.52, h*0.20),
		f32.Pt(w*0.20, h*0.20),
		f32.Pt(w*0.20, h*0.80),
		f32.Pt(w*0.80, h*0.80),
		f32.Pt(w*0.80, h*0.48),
	}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.48, h*0.52), f32.Pt(w*0.82, h*0.18)}, sw, false, col)
	drawStrokePath(ops, []f32.Point{f32.Pt(w*0.60, h*0.18), f32.Pt(w*0.82, h*0.18), f32.Pt(w*0.82, h*0.40)}, sw, false, col)
}
