package ui

import (
	"image"
	"image/color"

	"gioui.org/f32"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/unit"
	"gioui.org/widget"
)

// TileSpec defines a single tile's span in grid modules (u) and its layout widget.
type TileSpec struct {
	SpanW  int // e.g. 1, 2, 4
	SpanH  int // e.g. 1, 2, 4
	Widget layout.Widget
}

// TilePlacement holds the computed pixel rectangle for a tile in a TileGrid.
type TilePlacement struct {
	Rect image.Rectangle
	Spec TileSpec
}

// TileGridCols returns the adaptive column count for a given container width in dp.
func TileGridCols(widthDp float32) int {
	if widthDp >= 1000 {
		return 8
	}
	if widthDp >= 640 {
		return 6
	}
	return 4
}

// TileGridLayout packs tiles onto an adaptive 2D grid based on module size u.
// Returns the placements and total grid dimensions.
func TileGridLayout(maxWidthPx int, cols int, gutterPx int, specs []TileSpec) ([]TilePlacement, image.Point) {
	if cols <= 0 {
		cols = 4
	}
	if maxWidthPx <= 0 {
		return nil, image.Point{}
	}
	u := (maxWidthPx - gutterPx*(cols-1)) / cols
	if u < 8 {
		u = 8
	}

	var occupied [][]bool
	ensureRows := func(rows int) {
		for len(occupied) < rows {
			occupied = append(occupied, make([]bool, cols))
		}
	}
	canPlace := func(col, row, sw, sh int) bool {
		if col+sw > cols {
			return false
		}
		ensureRows(row + sh)
		for r := row; r < row+sh; r++ {
			for c := col; c < col+sw; c++ {
				if occupied[r][c] {
					return false
				}
			}
		}
		return true
	}
	mark := func(col, row, sw, sh int) {
		ensureRows(row + sh)
		for r := row; r < row+sh; r++ {
			for c := col; c < col+sw; c++ {
				occupied[r][c] = true
			}
		}
	}

	placements := make([]TilePlacement, 0, len(specs))
	maxRow := 0
	for _, s := range specs {
		sw := s.SpanW
		sh := s.SpanH
		if sw < 1 {
			sw = 1
		}
		if sh < 1 {
			sh = 1
		}
		if sw > cols {
			sw = cols
		}
		placed := false
		for row := 0; !placed; row++ {
			for col := 0; col <= cols-sw; col++ {
				if canPlace(col, row, sw, sh) {
					mark(col, row, sw, sh)
					x := col * (u + gutterPx)
					y := row * (u + gutterPx)
					w := sw*u + (sw-1)*gutterPx
					h := sh*u + (sh-1)*gutterPx
					placements = append(placements, TilePlacement{
						Rect: image.Rect(x, y, x+w, y+h),
						Spec: s,
					})
					if row+sh > maxRow {
						maxRow = row + sh
					}
					placed = true
					break
				}
			}
		}
	}
	totalH := 0
	if maxRow > 0 {
		totalH = maxRow*u + (maxRow-1)*gutterPx
	}
	return placements, image.Pt(maxWidthPx, totalH)
}

// layoutTileGrid renders a list of TileSpecs in an adaptive Metro grid.
func layoutTileGrid(gtx layout.Context, gutterDp unit.Dp, specs []TileSpec) layout.Dimensions {
	if len(specs) == 0 {
		return layout.Dimensions{}
	}
	gutterPx := gtx.Dp(gutterDp)
	widthDp := float32(gtx.Constraints.Max.X) / gtx.Metric.PxPerDp
	cols := TileGridCols(widthDp)
	placements, total := TileGridLayout(gtx.Constraints.Max.X, cols, gutterPx, specs)

	for _, p := range placements {
		if p.Spec.Widget == nil {
			continue
		}
		trans := op.Offset(p.Rect.Min).Push(gtx.Ops)
		cgtx := gtx
		cgtx.Constraints = layout.Exact(p.Rect.Size())
		p.Spec.Widget(cgtx)
		trans.Pop()
	}
	return layout.Dimensions{Size: total}
}

// metroTileButton wraps a clickable tile with Windows 8 Tile Tilt (0.96 scale on press).
func metroTileButton(gtx layout.Context, clk *widget.Clickable, bg, activeBg color.NRGBA, w layout.Widget) layout.Dimensions {
	return clk.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		sz := gtx.Constraints.Max
		if sz.X <= 0 || sz.Y <= 0 {
			sz = gtx.Constraints.Min
		}
		c := bg
		scale := float32(1.0)
		if clk.Pressed() {
			c = activeBg
			scale = 0.96
		}
		var tr op.TransformStack
		if scale != 1.0 {
			cx := float32(sz.X) / 2
			cy := float32(sz.Y) / 2
			m := f32.Affine2D{}.Scale(f32.Pt(cx, cy), f32.Pt(scale, scale))
			tr = op.Affine(m).Push(gtx.Ops)
		}
		fillSolid(gtx.Ops, image.Rect(0, 0, sz.X, sz.Y), c)
		cgtx := gtx
		cgtx.Constraints = layout.Exact(sz)
		if w != nil {
			w(cgtx)
		}
		if scale != 1.0 {
			tr.Pop()
		}
		return layout.Dimensions{Size: sz}
	})
}
