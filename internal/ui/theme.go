package ui

import (
	"fmt"
	"image"
	"image/color"
	"strings"
	"time"

	"gioui.org/font"
	"gioui.org/io/event"
	"gioui.org/io/pointer"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/clip"
	"gioui.org/unit"
	"gioui.org/widget"
	"gioui.org/widget/material"
)

// ThemeColors holds the active Windows 8 / Metro UI palette from stitch_ui/metro_audio_design_system.md.
// Switching between dark and light takes effect on the next frame.
type ThemeColors struct {
	IsDark        bool
	Bg            color.NRGBA
	TileSurface   color.NRGBA
	TileActive    color.NRGBA
	TextPrimary   color.NRGBA
	TextSecondary color.NRGBA
	Accent        color.NRGBA
	AccentFg      color.NRGBA
	Outline       color.NRGBA
	Error         color.NRGBA
	Success       color.NRGBA
}

var (
	// DarkTheme follows stitch_ui/metro_audio_design_system.md Dark Theme tokens.
	DarkTheme = ThemeColors{
		IsDark:        true,
		Bg:            color.NRGBA{R: 0x00, G: 0x00, B: 0x00, A: 0xFF},
		TileSurface:   color.NRGBA{R: 0x1D, G: 0x1D, B: 0x1D, A: 0xFF},
		TileActive:    color.NRGBA{R: 0x2D, G: 0x2D, B: 0x2D, A: 0xFF},
		TextPrimary:   color.NRGBA{R: 0xFF, G: 0xFF, B: 0xFF, A: 0xFF},
		TextSecondary: color.NRGBA{R: 0xA0, G: 0xA0, B: 0xA0, A: 0xFF},
		Accent:        color.NRGBA{R: 0x1B, G: 0xA1, B: 0xE2, A: 0xFF},
		AccentFg:      color.NRGBA{R: 0x00, G: 0x00, B: 0x00, A: 0xFF},
		Outline:       color.NRGBA{R: 0x33, G: 0x33, B: 0x33, A: 0xFF},
		Error:         color.NRGBA{R: 0xE8, G: 0x11, B: 0x23, A: 0xFF},
		Success:       color.NRGBA{R: 0x10, G: 0x7C, B: 0x10, A: 0xFF},
	}

	// LightTheme follows stitch_ui/metro_audio_design_system.md Light Theme tokens.
	LightTheme = ThemeColors{
		IsDark:        false,
		Bg:            color.NRGBA{R: 0xF3, G: 0xF3, B: 0xF3, A: 0xFF},
		TileSurface:   color.NRGBA{R: 0xE6, G: 0xE6, B: 0xE6, A: 0xFF},
		TileActive:    color.NRGBA{R: 0xD9, G: 0xD9, B: 0xD9, A: 0xFF},
		TextPrimary:   color.NRGBA{R: 0x00, G: 0x00, B: 0x00, A: 0xFF},
		TextSecondary: color.NRGBA{R: 0x59, G: 0x59, B: 0x59, A: 0xFF},
		Accent:        color.NRGBA{R: 0x00, G: 0x78, B: 0xD7, A: 0xFF},
		AccentFg:      color.NRGBA{R: 0xFF, G: 0xFF, B: 0xFF, A: 0xFF},
		Outline:       color.NRGBA{R: 0xCC, G: 0xCC, B: 0xCC, A: 0xFF},
		Error:         color.NRGBA{R: 0xE8, G: 0x11, B: 0x23, A: 0xFF},
		Success:       color.NRGBA{R: 0x10, G: 0x7C, B: 0x10, A: 0xFF},
	}

	// Classic Windows 8 / Metro accent presets.
	metroAccentPresets = []color.NRGBA{
		{R: 0x1B, G: 0xA1, B: 0xE2, A: 0xFF}, // Cyan (default dark)
		{R: 0x00, G: 0x78, B: 0xD7, A: 0xFF}, // Cobalt (default light)
		{R: 0x00, G: 0xAB, B: 0xA9, A: 0xFF}, // Teal
		{R: 0x60, G: 0xA9, B: 0x17, A: 0xFF}, // Green
		{R: 0xFA, G: 0x68, B: 0x00, A: 0xFF}, // Orange
		{R: 0xE8, G: 0x11, B: 0x23, A: 0xFF}, // Danger Red
	}
)

// accentFgFor picks a high-contrast foreground color (white or black) for an arbitrary accent fill.
func accentFgFor(c color.NRGBA) color.NRGBA {
	lum := 0.299*float64(c.R) + 0.587*float64(c.G) + 0.114*float64(c.B)
	if lum > 145 {
		return color.NRGBA{R: 0x00, G: 0x00, B: 0x00, A: 0xFF}
	}
	return color.NRGBA{R: 0xFF, G: 0xFF, B: 0xFF, A: 0xFF}
}

const (
	gutterXS = unit.Dp(4)
	gutterSM = unit.Dp(8)
	gutterMD = unit.Dp(16)
	gutterLG = unit.Dp(24)
	gutterXL = unit.Dp(32)
)

func strokeBorder(ops *op.Ops, size image.Point, w int, col color.NRGBA) {
	strokeSides(ops, size, w, true, true, true, true, col)
}

func strokeSides(ops *op.Ops, size image.Point, w int, top, right, bottom, left bool, col color.NRGBA) {
	if w <= 0 || size.X <= 0 || size.Y <= 0 {
		return
	}
	if top {
		fillSolid(ops, image.Rect(0, 0, size.X, w), col)
	}
	if bottom {
		fillSolid(ops, image.Rect(0, size.Y-w, size.X, size.Y), col)
	}
	if left {
		fillSolid(ops, image.Rect(0, 0, w, size.Y), col)
	}
	if right {
		fillSolid(ops, image.Rect(size.X-w, 0, size.X, size.Y), col)
	}
}

func fillSolid(ops *op.Ops, r image.Rectangle, col color.NRGBA) {
	if r.Dx() <= 0 || r.Dy() <= 0 {
		return
	}
	defer clip.Rect(r).Push(ops).Pop()
	opPaintFill(ops, col)
}

// pluralRu formats n with the correct Russian plural form (e.g. 1 ТРЕК, 2 ТРЕКА, 5 ТРЕКОВ).
func pluralRu(n int, one, few, many string) string {
	abs := n
	if abs < 0 {
		abs = -abs
	}
	mod100 := abs % 100
	mod10 := abs % 10
	form := many
	if mod100 < 11 || mod100 > 14 {
		if mod10 == 1 {
			form = one
		} else if mod10 >= 2 && mod10 <= 4 {
			form = few
		}
	}
	return fmt.Sprintf("%d %s", n, form)
}

// metroSectionHeader renders a lowercase Windows 8 Metro Light section title (48sp desktop / 32sp mobile).
func metroSectionHeader(gtx layout.Context, th *material.Theme, colors ThemeColors, title string, isDesktop bool) layout.Dimensions {
	size := unit.Sp(32)
	if isDesktop {
		size = unit.Sp(48)
	}
	lbl := material.Label(th, size, strings.ToLower(title))
	lbl.Color = colors.TextPrimary
	lbl.Font.Weight = font.Light
	lbl.MaxLines = 1
	return lbl.Layout(gtx)
}

// metroIconTile draws a flat square/rectangular clickable icon tile with 0.96 tilt on press.
func metroIconTile(gtx layout.Context, clk *widget.Clickable, size image.Point, bg, activeBg color.NRGBA, drawIcon func(*op.Ops, image.Point, color.NRGBA), iconDp unit.Dp, iconCol color.NRGBA) layout.Dimensions {
	cgtx := gtx
	cgtx.Constraints = layout.Exact(size)
	return metroTileButton(cgtx, clk, bg, activeBg, func(gtx layout.Context) layout.Dimensions {
		return layout.Center.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
			isz := gtx.Dp(iconDp)
			drawIcon(gtx.Ops, image.Pt(isz, isz), iconCol)
			return layout.Dimensions{Size: image.Pt(isz, isz)}
		})
	})
}

func sharpButton(gtx layout.Context, th *material.Theme, clk *widget.Clickable, bg, hoverBg, borderCol color.NRGBA, borderDp unit.Dp, fg color.NRGBA, label string, padH, padV unit.Dp, textSize unit.Sp) layout.Dimensions {
	return clk.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Stack{}.Layout(gtx,
			layout.Expanded(func(gtx layout.Context) layout.Dimensions {
				c := bg
				if clk.Pressed() {
					c = hoverBg
				}
				fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), c)
				if borderDp > 0 {
					strokeBorder(gtx.Ops, gtx.Constraints.Min, max(1, gtx.Dp(borderDp)), borderCol)
				}
				return layout.Dimensions{Size: gtx.Constraints.Min}
			}),
			layout.Stacked(func(gtx layout.Context) layout.Dimensions {
				return layout.Inset{Left: padH, Right: padH, Top: padV, Bottom: padV}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(th, textSize, strings.ToUpper(label))
					lbl.Color = fg
					lbl.Font.Weight = font.Bold
					lbl.MaxLines = 1
					return layout.Center.Layout(gtx, lbl.Layout)
				})
			}),
		)
	})
}

func sharpFullButton(gtx layout.Context, th *material.Theme, clk *widget.Clickable, bg, hoverBg, borderCol color.NRGBA, borderDp unit.Dp, fg color.NRGBA, label string, padH, padV unit.Dp, textSize unit.Sp) layout.Dimensions {
	cgtx := gtx
	cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
	return sharpButton(cgtx, th, clk, bg, hoverBg, borderCol, borderDp, fg, label, padH, padV, textSize)
}

func metroInput(gtx layout.Context, th *material.Theme, colors ThemeColors, ed *widget.Editor, hint string, isDesktop bool) layout.Dimensions {
	borderCol := colors.Outline
	if gtx.Focused(ed) {
		borderCol = colors.Accent
	}
	textSize := unit.Sp(15)
	if isDesktop {
		textSize = unit.Sp(18)
	}
	cgtx := gtx
	cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
	return layout.Stack{}.Layout(cgtx,
		layout.Expanded(func(gtx layout.Context) layout.Dimensions {
			fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
			strokeBorder(gtx.Ops, gtx.Constraints.Min, max(2, gtx.Dp(2)), borderCol)
			return layout.Dimensions{Size: gtx.Constraints.Min}
		}),
		layout.Stacked(func(gtx layout.Context) layout.Dimensions {
			return layout.Inset{Top: unit.Dp(12), Bottom: unit.Dp(12), Left: unit.Dp(16), Right: unit.Dp(16)}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				e := material.Editor(th, ed, hint)
				e.Color = colors.TextPrimary
				hc := colors.TextSecondary
				hc.A = 0xB0
				e.HintColor = hc
				e.TextSize = textSize
				return e.Layout(gtx)
			})
		}),
	)
}

func formatMMSS(d time.Duration) string {
	if d < 0 {
		d = 0
	}
	secs := int(d.Seconds())
	return fmt.Sprintf("%02d:%02d", secs/60, secs%60)
}

func layoutScrubber(gtx layout.Context, th *material.Theme, colors ThemeColors, tag event.Tag, pos, dur time.Duration, trackBg color.NRGBA, showRemaining bool, onSeek func(time.Duration)) layout.Dimensions {
	barH := max(3, gtx.Dp(4))
	hitH := gtx.Dp(14)
	frac := float32(0)
	if dur > 0 {
		frac = float32(pos) / float32(dur)
		if frac < 0 {
			frac = 0
		} else if frac > 1 {
			frac = 1
		}
	}

	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			w := gtx.Constraints.Max.X
			area := image.Rect(0, 0, w, hitH)
			clipStack := clip.Rect(area).Push(gtx.Ops)
			event.Op(gtx.Ops, tag)
			for {
				ev, ok := gtx.Event(pointer.Filter{
					Target: tag,
					Kinds:  pointer.Press | pointer.Drag,
				})
				if !ok {
					break
				}
				if pe, ok := ev.(pointer.Event); ok && dur > 0 && w > 0 {
					ratio := float64(pe.Position.X) / float64(w)
					if ratio < 0 {
						ratio = 0
					} else if ratio > 1 {
						ratio = 1
					}
					onSeek(time.Duration(float64(dur) * ratio))
				}
			}
			clipStack.Pop()
			y := (hitH - barH) / 2
			fillSolid(gtx.Ops, image.Rect(0, y, w, y+barH), trackBg)
			fillW := int(float32(w) * frac)
			if fillW > 0 {
				fillSolid(gtx.Ops, image.Rect(0, y, fillW, y+barH), colors.Accent)
			}
			return layout.Dimensions{Size: image.Pt(w, hitH)}
		}),
		layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			cgtx := gtx
			cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
			leftText := formatMMSS(pos)
			rightText := formatMMSS(dur)
			if showRemaining && dur > 0 {
				rem := dur - pos
				if rem < 0 {
					rem = 0
				}
				rightText = "-" + formatMMSS(rem) + " / " + formatMMSS(dur)
			}
			return layout.Flex{Axis: layout.Horizontal, Spacing: layout.SpaceBetween}.Layout(cgtx,
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(th, unit.Sp(12), leftText)
					lbl.Color = colors.TextSecondary
					lbl.Font.Weight = font.Normal
					return lbl.Layout(gtx)
				}),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(th, unit.Sp(12), rightText)
					lbl.Color = colors.TextSecondary
					lbl.Font.Weight = font.Normal
					return lbl.Layout(gtx)
				}),
			)
		}),
	)
}
