package ui

import (
	"fmt"
	"image"
	"image/color"
	"strings"

	"bpmine/internal/player"

	"gioui.org/font"
	"gioui.org/io/event"
	"gioui.org/io/pointer"
	"gioui.org/layout"
	"gioui.org/op/clip"
	"gioui.org/unit"
	"gioui.org/widget/material"
)

var (
	eq10Labels = [10]string{"31", "62", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"}
	eq5Labels  = [5]string{"60", "230", "910", "3.6K", "14K"}
	eq5Indices = [5]int{1, 3, 5, 7, 9}

	eqPresets = [4]struct {
		Name   string
		Sub    string
		Values [10]float32
	}{
		{"Deep Bass", "+4.5 dB", [10]float32{0.82, 0.78, 0.68, 0.56, 0.50, 0.50, 0.52, 0.54, 0.56, 0.55}},
		{"Electronic", "V-Curve", [10]float32{0.76, 0.70, 0.56, 0.44, 0.42, 0.48, 0.60, 0.72, 0.78, 0.74}},
		{"Vocal Clear", "+2.0 dB", [10]float32{0.44, 0.46, 0.52, 0.60, 0.70, 0.76, 0.74, 0.66, 0.54, 0.48}},
		{"Late Night", "DRC On", [10]float32{0.40, 0.44, 0.52, 0.58, 0.62, 0.62, 0.58, 0.52, 0.46, 0.42}},
	}
)

func (u *UI) layoutScreenEast(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isDesktop bool) layout.Dimensions {
	if u.backEastBtn.Clicked(gtx) {
		u.cam.goTo(ScreenCenter)
	}
	if u.eqResetBtn.Clicked(gtx) {
		u.eqPresetName = "Studio Flat"
		for i := range u.eqBands {
			u.eqBands[i] = 0.5
		}
	}
	for i := range eqPresets {
		if u.eqPresetBtns[i].Clicked(gtx) {
			u.eqPresetName = eqPresets[i].Name
			u.eqBands = eqPresets[i].Values
		}
	}
	if u.themeToggleBtn.Clicked(gtx) {
		u.isDark = !u.isDark
		u.applySystemBarColors()
		u.win.Invalidate()
	}
	if u.dynAccentBtn.Clicked(gtx) {
		u.useDynamicAccent = !u.useDynamicAccent
		u.win.Invalidate()
	}
	for i := range metroAccentPresets {
		if u.accentPresetBtns[i].Clicked(gtx) {
			u.useDynamicAccent = false
			u.accentOverride = metroAccentPresets[i]
			u.hasAccentOverride = true
			u.win.Invalidate()
		}
	}
	if u.signInBtn.Clicked(gtx) {
		u.startYouTubeSignIn()
	}
	if u.saveSettingsBtn.Clicked(gtx) {
		u.saveSettings()
	}
	if u.clearLogsBtn.Clicked(gtx) && u.app.Logs != nil {
		u.app.Logs.Clear()
	}

	if isDesktop {
		return u.layoutEastDesktop(gtx, colors, snap)
	}
	return u.layoutEastMobile(gtx, colors, snap)
}

func (u *UI) layoutEastMobile(gtx layout.Context, colors ThemeColors, snap player.Snapshot) layout.Dimensions {
	return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
			// Header
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				cgtx := gtx
				cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
				return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return metroSectionHeader(gtx, u.th, colors, "эквалайзер", false)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.backEastBtn, image.Pt(gtx.Dp(40), gtx.Dp(40)), colors.TileSurface, colors.TileActive, drawIconArrowLeft, 20, colors.TextPrimary)
					}),
				)
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				cl := clip.Rect(image.Rect(0, 0, gtx.Constraints.Max.X, gtx.Constraints.Max.Y)).Push(gtx.Ops)
				defer cl.Pop()
				return material.List(u.th, &u.eastList).Layout(gtx, 1, func(gtx layout.Context, _ int) layout.Dimensions {
					return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
						// 5-band EQ Card (matches mobile_3/screen.png)
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							return layout.Stack{}.Layout(gtx,
								layout.Expanded(func(gtx layout.Context) layout.Dimensions {
									fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
									return layout.Dimensions{Size: gtx.Constraints.Min}
								}),
								layout.Stacked(func(gtx layout.Context) layout.Dimensions {
									return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
										return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												cgtx := gtx
												cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
												return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
													layout.Rigid(func(gtx layout.Context) layout.Dimensions {
														lbl := material.Label(u.th, unit.Sp(16), u.eqPresetName)
														lbl.Color = colors.TextPrimary
														lbl.Font.Weight = font.Medium
														return lbl.Layout(gtx)
													}),
													layout.Rigid(func(gtx layout.Context) layout.Dimensions {
														return metroIconTile(gtx, &u.eqResetBtn, image.Pt(gtx.Dp(32), gtx.Dp(32)), colors.TileSurface, colors.TileActive, drawIconRestart, 20, colors.Accent)
													}),
												)
											}),
											layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												h := gtx.Dp(190)
												children := make([]layout.FlexChild, 0, 9)
												for i := range 5 {
													if i > 0 {
														children = append(children, layout.Rigid(layout.Spacer{Width: gutterXS}.Layout))
													}
													bi := eq5Indices[i]
													label := eq5Labels[i]
													children = append(children, layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
														return u.layoutEQBarColumn(gtx, colors, &u.eqTags[bi], h, label, u.eqBands[bi], func(r float32) {
															u.eqBands[bi] = r
														})
													}))
												}
												return layout.Flex{Axis: layout.Horizontal}.Layout(gtx, children...)
											}),
										)
									})
								}),
							)
						}),
						layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
						// 2 square action tiles side-by-side (matches mobile_3/screen.png)
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							h := gtx.Dp(156)
							return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									cgtx := gtx
									cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
									return metroTileButton(cgtx, &u.signInBtn, colors.Accent, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
										return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
											return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													isz := gtx.Dp(24)
													drawIconHeadphones(gtx.Ops, image.Pt(isz, isz), colors.AccentFg)
													return layout.Dimensions{Size: image.Pt(isz, isz)}
												}),
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(16), "YouTube Music")
													lbl.Color = colors.AccentFg
													lbl.Font.Weight = font.Medium
													return lbl.Layout(gtx)
												}),
											)
										})
									})
								}),
								layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									cgtx := gtx
									cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
									return metroTileButton(cgtx, &u.themeToggleBtn, colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
										return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
											return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													isz := gtx.Dp(24)
													drawIconSunMoon(gtx.Ops, image.Pt(isz, isz), colors.Accent)
													return layout.Dimensions{Size: image.Pt(isz, isz)}
												}),
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(16), "Тема")
													lbl.Color = colors.TextPrimary
													lbl.Font.Weight = font.Medium
													return lbl.Layout(gtx)
												}),
											)
										})
									})
								}),
							)
						}),
						layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							return u.layoutSettingsTail(gtx, colors, snap, false)
						}),
					)
				})
			}),
		)
	})
}

func (u *UI) layoutEastDesktop(gtx layout.Context, colors ThemeColors, snap player.Snapshot) layout.Dimensions {
	return layout.UniformInset(gutterLG).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
			// Header
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				cgtx := gtx
				cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
				bsz := image.Pt(gtx.Dp(44), gtx.Dp(44))
				return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Baseline}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroSectionHeader(gtx, u.th, colors, "эквалайзер", true)
							}),
							layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(12), "PURE AUDIO · 48 KHZ")
								lbl.Color = colors.Accent
								return lbl.Layout(gtx)
							}),
						)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.eqResetBtn, bsz, colors.TileSurface, colors.TileActive, drawIconRestart, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.backEastBtn, bsz, colors.Accent, colors.TileActive, drawIconPlay, 20, colors.AccentFg)
							}),
						)
					}),
				)
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			// 2-column main area (58% Left EQ / 42% Right Presets & Settings)
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
					// Left: 10-band EQ panel
					layout.Flexed(0.58, func(gtx layout.Context) layout.Dimensions {
						sz := gtx.Constraints.Max
						fillSolid(gtx.Ops, image.Rect(0, 0, sz.X, sz.Y), colors.TileSurface)
						return layout.UniformInset(gutterLG).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									cgtx := gtx
									cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
									return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
										layout.Rigid(func(gtx layout.Context) layout.Dimensions {
											lbl := material.Label(u.th, unit.Sp(24), u.eqPresetName)
											lbl.Color = colors.TextPrimary
											lbl.Font.Weight = font.Normal
											return lbl.Layout(gtx)
										}),
										layout.Rigid(func(gtx layout.Context) layout.Dimensions {
											lbl := material.Label(u.th, unit.Sp(12), "+0.0 DB PREAMP")
											lbl.Color = colors.Accent
											return lbl.Layout(gtx)
										}),
									)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									barH := min(gtx.Dp(260), max(120, gtx.Constraints.Max.Y-gtx.Dp(90)))
									children := make([]layout.FlexChild, 0, 19)
									for i := range 10 {
										if i > 0 {
											children = append(children, layout.Rigid(layout.Spacer{Width: gutterXS}.Layout))
										}
										bi := i
										children = append(children, layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
											return u.layoutEQBarColumn(gtx, colors, &u.eqTags[bi], barH, eq10Labels[bi], u.eqBands[bi], func(r float32) {
												u.eqBands[bi] = r
											})
										}))
									}
									return layout.Flex{Axis: layout.Horizontal}.Layout(gtx, children...)
								}),
							)
						})
					}),
					layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
					// Right: Output card, 2x2 Presets, Theme/Accent toggles, Settings
					layout.Flexed(0.42, func(gtx layout.Context) layout.Dimensions {
						return material.List(u.th, &u.eastList).Layout(gtx, 1, func(gtx layout.Context, _ int) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
								// Accent Output tile
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									return layout.Stack{}.Layout(gtx,
										layout.Expanded(func(gtx layout.Context) layout.Dimensions {
											fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.Accent)
											return layout.Dimensions{Size: gtx.Constraints.Min}
										}),
										layout.Stacked(func(gtx layout.Context) layout.Dimensions {
											return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
												return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(gtx,
													layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
														return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
															layout.Rigid(func(gtx layout.Context) layout.Dimensions {
																lbl := material.Label(u.th, unit.Sp(11), "ВЫВОД ЗВУКА")
																lbl.Color = colors.AccentFg
																return lbl.Layout(gtx)
															}),
															layout.Rigid(func(gtx layout.Context) layout.Dimensions {
																lbl := material.Label(u.th, unit.Sp(18), fmt.Sprintf("Pure Audio · %.2fx", snap.Speed))
																lbl.Color = colors.AccentFg
																lbl.Font.Weight = font.Medium
																return lbl.Layout(gtx)
															}),
														)
													}),
													layout.Rigid(func(gtx layout.Context) layout.Dimensions {
														isz := gtx.Dp(24)
														drawIconSpeaker(gtx.Ops, image.Pt(isz, isz), colors.AccentFg)
														return layout.Dimensions{Size: image.Pt(isz, isz)}
													}),
												)
											})
										}),
									)
								}),
								layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
								// 2x2 Presets
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									row := func(a, b int) layout.Dimensions {
										return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
											layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
												return u.layoutEQPresetTile(gtx, colors, a)
											}),
											layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
											layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
												return u.layoutEQPresetTile(gtx, colors, b)
											}),
										)
									}
									return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
										layout.Rigid(func(gtx layout.Context) layout.Dimensions { return row(0, 1) }),
										layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
										layout.Rigid(func(gtx layout.Context) layout.Dimensions { return row(2, 3) }),
									)
								}),
								layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
								// Theme & Auto-accent toggle row
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									h := gtx.Dp(52)
									return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
										layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
											cgtx := gtx
											cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
											return metroTileButton(cgtx, &u.themeToggleBtn, colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
												return layout.Inset{Left: gutterMD, Right: gutterMD}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
													return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(gtx,
														layout.Rigid(func(gtx layout.Context) layout.Dimensions {
															lbl := material.Label(u.th, unit.Sp(14), "Тема")
															lbl.Color = colors.TextPrimary
															lbl.Font.Weight = font.Medium
															return lbl.Layout(gtx)
														}),
														layout.Rigid(func(gtx layout.Context) layout.Dimensions {
															isz := gtx.Dp(18)
															drawIconSunMoon(gtx.Ops, image.Pt(isz, isz), colors.Accent)
															return layout.Dimensions{Size: image.Pt(isz, isz)}
														}),
													)
												})
											})
										}),
										layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
										layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
											cgtx := gtx
											cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
											lblTxt := "Автоакцент"
											if !u.useDynamicAccent {
												lblTxt = "Фикс. цвет"
											}
											return metroTileButton(cgtx, &u.dynAccentBtn, colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
												return layout.Inset{Left: gutterMD, Right: gutterMD}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(14), lblTxt)
													lbl.Color = colors.Accent
													lbl.Font.Weight = font.Medium
													return layout.W.Layout(gtx, lbl.Layout)
												})
											})
										}),
									)
								}),
								layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									return u.layoutSettingsTail(gtx, colors, snap, true)
								}),
							)
						})
					}),
				)
			}),
		)
	})
}

func (u *UI) layoutEQPresetTile(gtx layout.Context, colors ThemeColors, idx int) layout.Dimensions {
	p := eqPresets[idx]
	bg := colors.TileSurface
	fg := colors.TextPrimary
	subFg := colors.TextSecondary
	if u.eqPresetName == p.Name {
		bg = colors.TileActive
	}
	h := gtx.Dp(64)
	cgtx := gtx
	cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
	return metroTileButton(cgtx, &u.eqPresetBtns[idx], bg, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
		return layout.UniformInset(unit.Dp(12)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(u.th, unit.Sp(14), p.Name)
					lbl.Color = fg
					lbl.Font.Weight = font.Medium
					return lbl.Layout(gtx)
				}),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(u.th, unit.Sp(11), p.Sub)
					lbl.Color = subFg
					return lbl.Layout(gtx)
				}),
			)
		})
	})
}

func (u *UI) layoutEQBarColumn(gtx layout.Context, colors ThemeColors, tag event.Tag, barH int, label string, frac float32, onChange func(float32)) layout.Dimensions {
	w := gtx.Constraints.Max.X
	if frac < 0 {
		frac = 0
	}
	if frac > 1 {
		frac = 1
	}
	return layout.Flex{Axis: layout.Vertical, Alignment: layout.Middle}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			cl := clip.Rect(image.Rect(0, 0, w, barH)).Push(gtx.Ops)
			event.Op(gtx.Ops, tag)
			for {
				ev, ok := gtx.Event(pointer.Filter{
					Target: tag,
					Kinds:  pointer.Press | pointer.Drag | pointer.Release | pointer.Cancel,
				})
				if !ok {
					break
				}
				if pe, ok := ev.(pointer.Event); ok && barH > 0 {
					switch pe.Kind {
					case pointer.Press, pointer.Drag:
						u.sliderDragging = true
						r := 1.0 - float32(pe.Position.Y)/float32(barH)
						if r < 0 {
							r = 0
						} else if r > 1 {
							r = 1
						}
						onChange(r)
					case pointer.Release, pointer.Cancel:
						u.sliderDragging = false
					}
				}
			}
			cl.Pop()
			fillSolid(gtx.Ops, image.Rect(0, 0, w, barH), colors.Bg)
			fillH := int(float32(barH) * frac)
			if fillH > 0 {
				fillSolid(gtx.Ops, image.Rect(0, barH-fillH, w, barH), colors.Accent)
			}
			return layout.Dimensions{Size: image.Pt(w, barH)}
		}),
		layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			lbl := material.Label(u.th, unit.Sp(11), label)
			lbl.Color = colors.TextSecondary
			return lbl.Layout(gtx)
		}),
	)
}

func (u *UI) layoutSettingsTail(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isDesktop bool) layout.Dimensions {
	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		// Volume & Speed liquid tiles
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			h := gtx.Dp(84)
			return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return u.layoutLiquidTile(gtx, colors, &u.volTag, h, "ГРОМКОСТЬ", fmt.Sprintf("%d%%", int(snap.Volume*100)), float32(snap.Volume), func(r float32) {
						_ = u.app.Player.SetVolume(float64(r))
					})
				}),
				layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					spdNorm := float32((snap.Speed - 0.5) / 1.5)
					return u.layoutLiquidTile(gtx, colors, &u.speedTag, h, "СКОРОСТЬ", fmt.Sprintf("%.2fx", snap.Speed), spdNorm, func(r float32) {
						_ = u.app.Player.SetSpeed(0.5 + float64(r)*1.5)
					})
				}),
			)
		}),
		layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
		// Metro accent swatches
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			children := make([]layout.FlexChild, 0, len(metroAccentPresets)*2-1)
			for i, c := range metroAccentPresets {
				if i > 0 {
					children = append(children, layout.Rigid(layout.Spacer{Width: gutterXS}.Layout))
				}
				sw := c
				idx := i
				children = append(children, layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return u.accentPresetBtns[idx].Layout(gtx, func(gtx layout.Context) layout.Dimensions {
						h := gtx.Dp(28)
						w := gtx.Constraints.Max.X
						fillSolid(gtx.Ops, image.Rect(0, 0, w, h), sw)
						if !u.useDynamicAccent && u.hasAccentOverride && u.accentOverride == sw {
							strokeBorder(gtx.Ops, image.Pt(w, h), max(2, gtx.Dp(2)), colors.TextPrimary)
						}
						return layout.Dimensions{Size: image.Pt(w, h)}
					})
				}))
			}
			return layout.Flex{Axis: layout.Horizontal}.Layout(gtx, children...)
		}),
		layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
		// Proxy & cookies.txt
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			if !isDesktop {
				return layout.Dimensions{}
			}
			return layout.Inset{Bottom: gutterSM}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return sharpFullButton(gtx, u.th, &u.signInBtn, colors.Accent, colors.TileActive, colors.Accent, 0, colors.AccentFg, "ВОЙТИ В YOUTUBE MUSIC", unit.Dp(12), unit.Dp(12), unit.Sp(12))
			})
		}),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return metroInput(gtx, u.th, colors, &u.proxyEd, "Прокси (socks5:// или http://)", false)
		}),
		layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return metroInput(gtx, u.th, colors, &u.cookieEd, "Путь к cookies.txt", false)
		}),
		layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return sharpFullButton(gtx, u.th, &u.saveSettingsBtn, colors.TileSurface, colors.TileActive, colors.Outline, 1, colors.TextPrimary, "СОХРАНИТЬ НАСТРОЙКИ", unit.Dp(12), unit.Dp(12), unit.Sp(12))
		}),
		layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
		// Logs header + clear
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			cgtx := gtx
			cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
			return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(u.th, unit.Sp(14), "Логи")
					lbl.Color = colors.TextPrimary
					lbl.Font.Weight = font.Medium
					return lbl.Layout(gtx)
				}),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return sharpButton(gtx, u.th, &u.clearLogsBtn, colors.TileSurface, colors.TileActive, colors.Outline, 1, colors.TextPrimary, "ОЧИСТИТЬ", unit.Dp(10), unit.Dp(6), unit.Sp(11))
				}),
			)
		}),
		layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			var text string
			if u.app.Logs != nil {
				entries := u.app.Logs.Entries()
				if len(entries) > 20 {
					entries = entries[len(entries)-20:]
				}
				lines := make([]string, len(entries))
				for i, e := range entries {
					lines[i] = e.String()
				}
				text = strings.Join(lines, "\n")
			}
			if text == "" {
				text = "Логов пока нет."
			}
			return layout.Stack{}.Layout(gtx,
				layout.Expanded(func(gtx layout.Context) layout.Dimensions {
					fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
					return layout.Dimensions{Size: gtx.Constraints.Min}
				}),
				layout.Stacked(func(gtx layout.Context) layout.Dimensions {
					return layout.UniformInset(unit.Dp(10)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
						lbl := material.Label(u.th, unit.Sp(11), text)
						lbl.Color = colors.TextSecondary
						return lbl.Layout(gtx)
					})
				}),
			)
		}),
	)
}

func (u *UI) layoutLiquidTile(gtx layout.Context, colors ThemeColors, tag event.Tag, h int, label, value string, frac float32, onChange func(float32)) layout.Dimensions {
	w := gtx.Constraints.Max.X
	if frac < 0 {
		frac = 0
	}
	if frac > 1 {
		frac = 1
	}

	cl := clip.Rect(image.Rect(0, 0, w, h)).Push(gtx.Ops)
	event.Op(gtx.Ops, tag)
	for {
		ev, ok := gtx.Event(pointer.Filter{
			Target: tag,
			Kinds:  pointer.Press | pointer.Drag | pointer.Release | pointer.Cancel,
		})
		if !ok {
			break
		}
		if pe, ok := ev.(pointer.Event); ok && h > 0 {
			switch pe.Kind {
			case pointer.Press, pointer.Drag:
				u.sliderDragging = true
				r := 1.0 - float32(pe.Position.Y)/float32(h)
				if r < 0 {
					r = 0
				} else if r > 1 {
					r = 1
				}
				onChange(r)
			case pointer.Release, pointer.Cancel:
				u.sliderDragging = false
			}
		}
	}
	cl.Pop()

	fillSolid(gtx.Ops, image.Rect(0, 0, w, h), colors.TileSurface)
	fillH := int(float32(h) * frac)
	if fillH > 0 {
		fillSolid(gtx.Ops, image.Rect(0, h-fillH, w, h), colors.Accent)
	}

	var topFg color.NRGBA = colors.TextPrimary
	if frac > 0.72 {
		topFg = colors.AccentFg
	}
	var botFg color.NRGBA = colors.TextPrimary
	if frac > 0.30 {
		botFg = colors.AccentFg
	}

	cgtx := gtx
	cgtx.Constraints = layout.Exact(image.Pt(w, h))
	layout.UniformInset(unit.Dp(8)).Layout(cgtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				lbl := material.Label(u.th, unit.Sp(11), label)
				lbl.Color = topFg
				lbl.Font.Weight = font.Bold
				lbl.MaxLines = 1
				return lbl.Layout(gtx)
			}),
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				lbl := material.Label(u.th, unit.Sp(18), value)
				lbl.Color = botFg
				lbl.Font.Weight = font.Light
				lbl.MaxLines = 1
				return lbl.Layout(gtx)
			}),
		)
	})
	return layout.Dimensions{Size: image.Pt(w, h)}
}
