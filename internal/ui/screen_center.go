package ui

import (
	"context"
	"database/sql"
	"fmt"
	"image"
	"math"
	"time"

	"bpmine/internal/audio"
	"bpmine/internal/db/sqlc"
	"bpmine/internal/player"

	"gioui.org/font"
	"gioui.org/io/event"
	"gioui.org/io/pointer"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/clip"
	"gioui.org/unit"
	"gioui.org/widget/material"
)

func (u *UI) layoutScreenCenter(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isDesktop bool) layout.Dimensions {
	if u.prevBtn.Clicked(gtx) {
		go u.app.Player.Prev(context.Background())
	}
	if u.playBtn.Clicked(gtx) {
		go u.app.Player.TogglePlayPause()
	}
	if u.nextBtn.Clicked(gtx) {
		go u.app.Player.Next(context.Background())
	}
	if u.likeBtn.Clicked(gtx) && snap.Current != nil {
		u.toggleLikeCurrent(snap.Current.ID)
	}
	if u.cueNorthBtn.Clicked(gtx) {
		u.cam.goTo(ScreenNorth)
	}
	if u.cueSouthBtn.Clicked(gtx) {
		u.cam.goTo(ScreenSouth)
	}
	if u.cueWestBtn.Clicked(gtx) {
		u.cam.goTo(ScreenWest)
	}
	if u.cueEastBtn.Clicked(gtx) {
		u.cam.goTo(ScreenEast)
	}
	if u.miniEQBtn.Clicked(gtx) {
		u.cam.goTo(ScreenEast)
	}
	// Footer & desktop nav buttons
	if u.footerBtns[0].Clicked(gtx) {
		u.app.Player.Shuffle()
	}
	if u.footerBtns[1].Clicked(gtx) {
		nextMode := (snap.Repeat + 1) % 3
		u.app.Player.SetRepeat(nextMode)
	}
	if u.footerBtns[2].Clicked(gtx) {
		u.cam.goTo(ScreenEast)
	}
	if u.footerBtns[3].Clicked(gtx) {
		u.cam.goTo(ScreenSouth)
	}
	if u.desktopNavBtns[0].Clicked(gtx) {
		u.cam.goTo(ScreenNorth)
	}
	if u.desktopNavBtns[1].Clicked(gtx) {
		u.cam.goTo(ScreenWest)
	}
	if u.desktopNavBtns[2].Clicked(gtx) {
		u.cam.goTo(ScreenEast)
	}
	if u.desktopNavBtns[3].Clicked(gtx) {
		u.cam.goTo(ScreenSouth)
	}
	if u.desktopNavBtns[4].Clicked(gtx) {
		u.isDark = !u.isDark
		u.applySystemBarColors()
		u.win.Invalidate()
	}

	isPlaying := snap.Status == audio.StatusPlaying
	if isPlaying {
		gtx.Execute(op.InvalidateCmd{At: gtx.Now.Add(50 * time.Millisecond)})
	}

	if isDesktop {
		return u.layoutCenterDesktop(gtx, colors, snap, isPlaying)
	}
	return u.layoutCenterMobile(gtx, colors, snap, isPlaying)
}

func (u *UI) layoutCenterMobile(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isPlaying bool) layout.Dimensions {
	title := "Нет активного трека"
	artist := "Выберите трек в поиске"
	thumbURL := ""
	formatBadge := "STREAM"
	if snap.Current != nil {
		title = snap.Current.Title
		artist = snap.Current.Artists
		thumbURL = snap.Current.ThumbnailURL
		if snap.Current.IsLocal {
			formatBadge = "LOCAL"
		}
	}
	src, hasArt := u.art.get(thumbURL, u.app.Images, u.win)

	return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
			// Header: "сейчас играет" + 2 quick icon tiles (Library, Equalizer)
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				cgtx := gtx
				cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
				return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return metroSectionHeader(gtx, u.th, colors, "сейчас играет", false)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						btnSz := image.Pt(gtx.Dp(40), gtx.Dp(40))
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.cueWestBtn, btnSz, colors.TileSurface, colors.TileActive, drawIconLibrary, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.cueEastBtn, btnSz, colors.TileSurface, colors.TileActive, drawIconSliders, 20, colors.TextPrimary)
							}),
						)
					}),
				)
			}),
			// Main 4-module centered stack
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				w := gtx.Constraints.Max.X
				gPx := gtx.Dp(gutterXS)
				// Full-width square cover art aligned with track info and transport tiles
				coverH := min(w, max(gtx.Dp(200), gtx.Constraints.Max.Y-gtx.Dp(260)))
				cellW := (w - gPx*3) / 4
				if cellW < 40 {
					cellW = 40
				}

				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					// 4u x 4u Cover
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return drawCoverArt(gtx, colors, image.Pt(w, coverH), src, hasArt)
					}),
					layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
					// 4u x 2u Track info tile
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						cgtx := gtx
						cgtx.Constraints.Min.X = w
						cgtx.Constraints.Max.X = w
						return layout.Stack{}.Layout(cgtx,
							layout.Expanded(func(gtx layout.Context) layout.Dimensions {
								fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
								return layout.Dimensions{Size: gtx.Constraints.Min}
							}),
							layout.Stacked(func(gtx layout.Context) layout.Dimensions {
								return layout.Inset{Left: gutterMD, Right: gutterMD, Top: unit.Dp(12), Bottom: unit.Dp(12)}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
									return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(gtx,
										layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
											return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													return u.layoutMarqueeTitle(gtx, colors, title, unit.Sp(16), isPlaying)
												}),
												layout.Rigid(layout.Spacer{Height: unit.Dp(2)}.Layout),
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(14), artist)
													lbl.Color = colors.TextSecondary
													lbl.MaxLines = 1
													return lbl.Layout(gtx)
												}),
											)
										}),
										layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
										layout.Rigid(func(gtx layout.Context) layout.Dimensions {
											lbl := material.Label(u.th, unit.Sp(12), formatBadge)
											lbl.Color = colors.Accent
											lbl.Font.Weight = font.Medium
											return lbl.Layout(gtx)
										}),
									)
								})
							}),
						)
					}),
					layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
					// Progress bar + left/right mono timecodes
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layoutScrubber(gtx, u.th, colors, &u.seekTag, snap.Position, snap.Duration, colors.Outline, false, func(d time.Duration) {
							_ = u.app.Player.Seek(d)
						})
					}),
					layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
					// 4 square 1u x 1u transport tiles: Prev, Play/Pause (Accent), Next, Queue
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						sz := image.Pt(cellW, cellW)
						return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.prevBtn, image.Pt(gtx.Constraints.Max.X, sz.Y), colors.TileSurface, colors.TileActive, drawIconPrev, 24, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								icon := drawIconPlay
								if isPlaying {
									icon = drawIconPause
								}
								return metroIconTile(gtx, &u.playBtn, image.Pt(gtx.Constraints.Max.X, sz.Y), colors.Accent, colors.TileActive, icon, 28, colors.AccentFg)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.nextBtn, image.Pt(gtx.Constraints.Max.X, sz.Y), colors.TileSurface, colors.TileActive, drawIconNext, 24, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.cueNorthBtn, image.Pt(gtx.Constraints.Max.X, sz.Y), colors.TileSurface, colors.TileActive, drawIconQueue, 24, colors.TextSecondary)
							}),
						)
					}),
				)
			}),
			// Footer: 4 equal 48dp tiles (Shuffle, Repeat, Volume/East, Search/South)
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				h := gtx.Dp(48)
				repCol := colors.TextSecondary
				if snap.Repeat != player.RepeatOff {
					repCol = colors.Accent
				}
				return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.footerBtns[0], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconShuffle, 20, colors.TextSecondary)
					}),
					layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.footerBtns[1], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconRepeat, 20, repCol)
					}),
					layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.footerBtns[2], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconVolume, 20, colors.TextSecondary)
					}),
					layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.footerBtns[3], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconSearch, 20, colors.TextSecondary)
					}),
				)
			}),
		)
	})
}

func (u *UI) layoutCenterDesktop(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isPlaying bool) layout.Dimensions {
	title := "Нет активного трека"
	artist := "Выберите трек в поиске или медиатеке"
	thumbURL := ""
	liked := false
	idxTag := "#00 / QUEUE"
	formatBadge := "PURE AUDIO · STREAM"
	if snap.Current != nil {
		title = snap.Current.Title
		artist = snap.Current.Artists
		thumbURL = snap.Current.ThumbnailURL
		liked = u.isLiked(snap.Current.ID)
		idxTag = fmt.Sprintf("#%02d / QUEUE", snap.Index+1)
		if snap.Current.IsLocal {
			formatBadge = "PURE AUDIO · LOCAL"
		}
	}
	src, hasArt := u.art.get(thumbURL, u.app.Images, u.win)

	return layout.UniformInset(gutterLG).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
			// Header
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				cgtx := gtx
				cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
				return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Baseline}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroSectionHeader(gtx, u.th, colors, "сейчас играет", true)
							}),
							layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(12), formatBadge)
								lbl.Color = colors.Accent
								return lbl.Layout(gtx)
							}),
						)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						bsz := image.Pt(gtx.Dp(44), gtx.Dp(44))
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.desktopNavBtns[0], bsz, colors.TileSurface, colors.TileActive, drawIconQueue, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.desktopNavBtns[1], bsz, colors.TileSurface, colors.TileActive, drawIconLibrary, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.desktopNavBtns[2], bsz, colors.TileSurface, colors.TileActive, drawIconSliders, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.desktopNavBtns[3], bsz, colors.TileSurface, colors.TileActive, drawIconSearch, 20, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.desktopNavBtns[4], bsz, colors.TileSurface, colors.TileActive, drawIconSunMoon, 20, colors.TextPrimary)
							}),
						)
					}),
				)
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			// Main 2-column grid (42% Left / 58% Right)
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
					// Left column: cover, track info + like, scrubber, visualizer
					layout.Flexed(0.42, func(gtx layout.Context) layout.Dimensions {
						colW := gtx.Constraints.Max.X
						coverSz := min(colW, gtx.Dp(360))
						return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return drawCoverArt(gtx, colors, image.Pt(colW, coverSz), src, hasArt)
							}),
							layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								cgtx := gtx
								cgtx.Constraints.Min.X = colW
								return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
									layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
										return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												lbl := material.Label(u.th, unit.Sp(11), idxTag)
												lbl.Color = colors.Accent
												return lbl.Layout(gtx)
											}),
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												return u.layoutMarqueeTitle(gtx, colors, title, unit.Sp(24), isPlaying)
											}),
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												lbl := material.Label(u.th, unit.Sp(14), artist)
												lbl.Color = colors.TextSecondary
												lbl.MaxLines = 1
												return lbl.Layout(gtx)
											}),
										)
									}),
									layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										icon := drawIconHeart
										ic := colors.TextPrimary
										if liked {
											icon = drawIconHeartFilled
											ic = colors.Accent
										}
										return metroIconTile(gtx, &u.likeBtn, image.Pt(gtx.Dp(40), gtx.Dp(40)), colors.TileSurface, colors.TileActive, icon, 20, ic)
									}),
								)
							}),
							layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
							// Scrubber card
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return layout.Stack{}.Layout(gtx,
									layout.Expanded(func(gtx layout.Context) layout.Dimensions {
										fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
										return layout.Dimensions{Size: gtx.Constraints.Min}
									}),
									layout.Stacked(func(gtx layout.Context) layout.Dimensions {
										return layout.UniformInset(unit.Dp(12)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
											return layoutScrubber(gtx, u.th, colors, &u.seekTag, snap.Position, snap.Duration, colors.Bg, true, func(d time.Duration) {
												_ = u.app.Player.Seek(d)
											})
										})
									}),
								)
							}),
							layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
							// Output / Spectrum visualizer card
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								sz := gtx.Constraints.Max
								fillSolid(gtx.Ops, image.Rect(0, 0, sz.X, sz.Y), colors.TileSurface)
								return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
									return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
										layout.Rigid(func(gtx layout.Context) layout.Dimensions {
											cgtx := gtx
											cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
											statusText := "PAUSED"
											if isPlaying {
												statusText = "PLAYING"
											}
											return layout.Flex{Axis: layout.Horizontal, Spacing: layout.SpaceBetween}.Layout(cgtx,
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(11), "ВЫХОД: PURE AUDIO")
													lbl.Color = colors.TextSecondary
													return lbl.Layout(gtx)
												}),
												layout.Rigid(func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(11), statusText)
													lbl.Color = colors.Accent
													return lbl.Layout(gtx)
												}),
											)
										}),
										layout.Rigid(func(gtx layout.Context) layout.Dimensions {
											const bars = 14
											maxH := min(gtx.Constraints.Max.Y, gtx.Dp(64))
											if maxH < 20 {
												maxH = 20
											}
											w := gtx.Constraints.Max.X
											gap := gtx.Dp(4)
											bw := (w - gap*(bars-1)) / bars
											if bw < 2 {
												bw = 2
											}
											t := float64(time.Now().UnixMilli()) / 240.0
											for i := range bars {
												frac := 0.18 + 0.15*float64((i*7)%5)/4.0
												if isPlaying {
													frac = 0.20 + 0.72*math.Abs(math.Sin(t+float64(i)*0.55))
												}
												bh := max(3, int(float64(maxH)*frac))
												x := i * (bw + gap)
												fillSolid(gtx.Ops, image.Rect(x, maxH-bh, x+bw, maxH), colors.Accent)
											}
											return layout.Dimensions{Size: image.Pt(w, maxH)}
										}),
									)
								})
							}),
						)
					}),
					layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
					// Right column: Transport row, Up Next 2x2, Library quick covers + Mini EQ
					layout.Flexed(0.58, func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
							// Transport row (84dp)
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								h := gtx.Dp(84)
								halfH := (h - gtx.Dp(4)) / 2
								repCol := colors.TextPrimary
								if snap.Repeat != player.RepeatOff {
									repCol = colors.Accent
								}
								return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
									layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.prevBtn, image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconPrev, 28, colors.TextPrimary)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									layout.Flexed(1.1, func(gtx layout.Context) layout.Dimensions {
										icon := drawIconPlay
										if isPlaying {
											icon = drawIconPause
										}
										return metroIconTile(gtx, &u.playBtn, image.Pt(gtx.Constraints.Max.X, h), colors.Accent, colors.TileActive, icon, 32, colors.AccentFg)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.nextBtn, image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconNext, 28, colors.TextPrimary)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									// Compact right column: Shuffle + Repeat over interactive Volume tile
									layout.Flexed(0.95, func(gtx layout.Context) layout.Dimensions {
										return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
													layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
														return metroIconTile(gtx, &u.footerBtns[0], image.Pt(gtx.Constraints.Max.X, halfH), colors.TileSurface, colors.TileActive, drawIconShuffle, 18, colors.TextPrimary)
													}),
													layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
													layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
														return metroIconTile(gtx, &u.footerBtns[1], image.Pt(gtx.Constraints.Max.X, halfH), colors.TileSurface, colors.TileActive, drawIconRepeat, 18, repCol)
													}),
												)
											}),
											layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
											layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												return u.layoutDesktopVolumeBar(gtx, colors, halfH, snap.Volume)
											}),
										)
									}),
								)
							}),
							layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
							// "Далее в очереди" card (2x2 grid)
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return u.layoutUpNextCard(gtx, colors, snap)
							}),
							layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
							// Bottom row: 2 quick library cover tiles + Mini EQ card
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return u.layoutDesktopBottomRow(gtx, colors)
							}),
						)
					}),
				)
			}),
		)
	})
}

func (u *UI) layoutDesktopVolumeBar(gtx layout.Context, colors ThemeColors, h int, vol float64) layout.Dimensions {
	w := gtx.Constraints.Max.X
	cl := clip.Rect(image.Rect(0, 0, w, h)).Push(gtx.Ops)
	event.Op(gtx.Ops, &u.volBarTag)
	for {
		ev, ok := gtx.Event(pointer.Filter{
			Target: &u.volBarTag,
			Kinds:  pointer.Press | pointer.Drag | pointer.Release | pointer.Cancel,
		})
		if !ok {
			break
		}
		if pe, ok := ev.(pointer.Event); ok && w > 0 {
			switch pe.Kind {
			case pointer.Press, pointer.Drag:
				u.sliderDragging = true
				r := float64(pe.Position.X) / float64(w)
				if r < 0 {
					r = 0
				} else if r > 1 {
					r = 1
				}
				_ = u.app.Player.SetVolume(r)
			case pointer.Release, pointer.Cancel:
				u.sliderDragging = false
			}
		}
	}
	cl.Pop()

	fillSolid(gtx.Ops, image.Rect(0, 0, w, h), colors.TileSurface)
	fillW := int(float64(w) * vol)
	if fillW > 0 {
		fillSolid(gtx.Ops, image.Rect(0, h-3, fillW, h), colors.Accent)
	}
	cgtx := gtx
	cgtx.Constraints = layout.Exact(image.Pt(w, h))
	layout.Center.Layout(cgtx, func(gtx layout.Context) layout.Dimensions {
		return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				isz := gtx.Dp(16)
				drawIconVolume(gtx.Ops, image.Pt(isz, isz), colors.TextPrimary)
				return layout.Dimensions{Size: image.Pt(isz, isz)}
			}),
			layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				lbl := material.Label(u.th, unit.Sp(12), fmt.Sprintf("%d%%", int(vol*100)))
				lbl.Color = colors.TextPrimary
				lbl.Font.Weight = font.Medium
				return lbl.Layout(gtx)
			}),
		)
	})
	return layout.Dimensions{Size: image.Pt(w, h)}
}

func (u *UI) layoutUpNextCard(gtx layout.Context, colors ThemeColors, snap player.Snapshot) layout.Dimensions {
	start := snap.Index + 1
	if start < 0 {
		start = 0
	}
	var upcoming []player.Track
	var indices []int
	for i := start; i < len(snap.Queue) && len(upcoming) < 4; i++ {
		upcoming = append(upcoming, snap.Queue[i])
		indices = append(indices, i)
	}

	return layout.Stack{}.Layout(gtx,
		layout.Expanded(func(gtx layout.Context) layout.Dimensions {
			fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
			return layout.Dimensions{Size: gtx.Constraints.Min}
		}),
		layout.Stacked(func(gtx layout.Context) layout.Dimensions {
			return layout.UniformInset(unit.Dp(14)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						cgtx := gtx
						cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(16), "Далее в очереди")
								lbl.Color = colors.TextPrimary
								lbl.Font.Weight = font.Medium
								return lbl.Layout(gtx)
							}),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.cueNorthBtn, image.Pt(gtx.Dp(28), gtx.Dp(28)), colors.TileSurface, colors.TileActive, drawIconOpenInNew, 16, colors.Accent)
							}),
						)
					}),
					layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						if len(upcoming) == 0 {
							lbl := material.Label(u.th, unit.Sp(13), "Очередь пуста. Нажмите на поиск, чтобы добавить треки.")
							lbl.Color = colors.TextSecondary
							return lbl.Layout(gtx)
						}
						renderRow := func(a, b int) layout.Dimensions {
							return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									if a < len(upcoming) {
										return u.layoutUpNextTile(gtx, colors, a, indices[a], upcoming[a], snap.Queue)
									}
									return layout.Dimensions{}
								}),
								layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									if b < len(upcoming) {
										return u.layoutUpNextTile(gtx, colors, b, indices[b], upcoming[b], snap.Queue)
									}
									return layout.Dimensions{}
								}),
							)
						}
						return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions { return renderRow(0, 1) }),
							layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions { return renderRow(2, 3) }),
						)
					}),
				)
			})
		}),
	)
}

func (u *UI) layoutUpNextTile(gtx layout.Context, colors ThemeColors, slot, queueIdx int, tr player.Track, queue []player.Track) layout.Dimensions {
	if u.upNextBtns[slot].Clicked(gtx) {
		go u.app.Player.PlayQueue(context.Background(), queue, queueIdx)
	}
	src, hasArt := u.art.get(tr.ThumbnailURL, u.app.Images, u.win)
	h := gtx.Dp(54)
	cgtx := gtx
	cgtx.Constraints.Max.Y = h
	return metroTileButton(cgtx, &u.upNextBtns[slot], colors.Bg, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
		return layout.UniformInset(unit.Dp(6)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return drawCoverArt(gtx, colors, image.Pt(gtx.Dp(40), gtx.Dp(40)), src, hasArt)
				}),
				layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							lbl := material.Label(u.th, unit.Sp(13), tr.Title)
							lbl.Color = colors.TextPrimary
							lbl.Font.Weight = font.Medium
							lbl.MaxLines = 1
							return lbl.Layout(gtx)
						}),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							lbl := material.Label(u.th, unit.Sp(11), tr.Artists)
							lbl.Color = colors.TextSecondary
							lbl.MaxLines = 1
							return lbl.Layout(gtx)
						}),
					)
				}),
				layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(u.th, unit.Sp(11), formatMMSS(time.Duration(tr.DurationMs)*time.Millisecond))
					lbl.Color = colors.TextSecondary
					return lbl.Layout(gtx)
				}),
			)
		})
	})
}

func (u *UI) layoutDesktopBottomRow(gtx layout.Context, colors ThemeColors) layout.Dimensions {
	u.mu.Lock()
	songs := append([]sqlc.Song(nil), u.library...)
	u.mu.Unlock()

	h := min(gtx.Constraints.Max.Y, gtx.Dp(180))
	if h < 100 {
		h = gtx.Constraints.Max.Y
	}
	return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
		// Two square library cover tiles
		layout.Flexed(0.28, func(gtx layout.Context) layout.Dimensions {
			return u.layoutQuickLibCover(gtx, colors, 0, songs, h)
		}),
		layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
		layout.Flexed(0.28, func(gtx layout.Context) layout.Dimensions {
			return u.layoutQuickLibCover(gtx, colors, 1, songs, h)
		}),
		layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
		// Mini EQ card
		layout.Flexed(0.44, func(gtx layout.Context) layout.Dimensions {
			cgtx := gtx
			cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
			return metroTileButton(cgtx, &u.miniEQBtn, colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
				return layout.UniformInset(unit.Dp(14)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							cgtx := gtx
							cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
							return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(14), "EQ: "+u.eqPresetName)
									lbl.Color = colors.TextPrimary
									lbl.Font.Weight = font.Medium
									return lbl.Layout(gtx)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									isz := gtx.Dp(18)
									drawIconSliders(gtx.Ops, image.Pt(isz, isz), colors.Accent)
									return layout.Dimensions{Size: image.Pt(isz, isz)}
								}),
							)
						}),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							barMaxH := min(gtx.Dp(56), max(24, h/2))
							w := gtx.Constraints.Max.X
							gap := gtx.Dp(4)
							bw := (w - gap*4) / 5
							idxs := [5]int{1, 3, 5, 7, 9}
							for i, bi := range idxs {
								bh := max(4, int(float32(barMaxH)*u.eqBands[bi]))
								x := i * (bw + gap)
								fillSolid(gtx.Ops, image.Rect(x, barMaxH-bh, x+bw, barMaxH), colors.Accent)
							}
							return layout.Dimensions{Size: image.Pt(w, barMaxH)}
						}),
					)
				})
			})
		}),
	)
}

func (u *UI) layoutQuickLibCover(gtx layout.Context, colors ThemeColors, slot int, songs []sqlc.Song, h int) layout.Dimensions {
	if u.libQuickBtns[slot].Clicked(gtx) && slot < len(songs) {
		queue := make([]player.Track, len(songs))
		for i, s := range songs {
			queue[i] = songToTrack(s)
		}
		go u.app.Player.PlayQueue(context.Background(), queue, slot)
	}
	w := gtx.Constraints.Max.X
	thumbURL := ""
	label := ""
	if slot < len(songs) {
		thumbURL = songs[slot].ThumbnailUrl
		label = songs[slot].Title
	}
	imgOp, hasArt := u.art.get(thumbURL, u.app.Images, u.win)
	cgtx := gtx
	cgtx.Constraints = layout.Exact(image.Pt(w, h))
	return metroTileButton(cgtx, &u.libQuickBtns[slot], colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
		drawCoverArt(gtx, colors, image.Pt(w, h), imgOp, hasArt)
		if label != "" {
			stripH := gtx.Dp(28)
			bg := colors.Bg
			bg.A = 0xCC
			fillSolid(gtx.Ops, image.Rect(0, h-stripH, w, h), bg)
			return layout.S.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return layout.Inset{Left: gutterSM, Right: gutterSM, Bottom: unit.Dp(6), Top: unit.Dp(4)}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					lbl := material.Label(u.th, unit.Sp(11), label)
					lbl.Color = colors.TextPrimary
					lbl.MaxLines = 1
					return lbl.Layout(gtx)
				})
			})
		}
		return layout.Dimensions{Size: image.Pt(w, h)}
	})
}

func (u *UI) layoutMarqueeTitle(gtx layout.Context, colors ThemeColors, title string, sp unit.Sp, animate bool) layout.Dimensions {
	lbl := material.Label(u.th, sp, title)
	lbl.Color = colors.TextPrimary
	lbl.Font.Weight = font.Medium
	lbl.MaxLines = 1

	mgtx := gtx
	mgtx.Constraints.Min.X = 0
	mgtx.Constraints.Max.X = 10000
	macro := op.Record(gtx.Ops)
	dims := lbl.Layout(mgtx)
	call := macro.Stop()

	maxW := gtx.Constraints.Max.X
	if dims.Size.X <= maxW || !animate {
		call.Add(gtx.Ops)
		return layout.Dimensions{Size: image.Pt(min(dims.Size.X, maxW), dims.Size.Y)}
	}

	overflow := float64(dims.Size.X - maxW + gtx.Dp(24))
	t := float64(time.Now().UnixMilli()%10000) / 10000.0
	var offset float64
	if t < 0.2 {
		offset = 0
	} else if t < 0.8 {
		offset = overflow * ((t - 0.2) / 0.6)
	} else {
		offset = overflow * (1.0 - (t-0.8)/0.2)
	}

	cl := clip.Rect(image.Rect(0, 0, maxW, dims.Size.Y)).Push(gtx.Ops)
	tr := op.Offset(image.Pt(-int(offset), 0)).Push(gtx.Ops)
	call.Add(gtx.Ops)
	tr.Pop()
	cl.Pop()
	return layout.Dimensions{Size: image.Pt(maxW, dims.Size.Y)}
}

func (u *UI) isLiked(songID string) bool {
	u.mu.Lock()
	defer u.mu.Unlock()
	for _, s := range u.favorites {
		if s.ID == songID {
			return true
		}
	}
	return false
}

func (u *UI) toggleLikeCurrent(songID string) {
	if u.app.DB == nil {
		return
	}
	liked := u.isLiked(songID)
	go func() {
		var ts sql.NullInt64
		if !liked {
			ts = sql.NullInt64{Int64: time.Now().UnixMilli(), Valid: true}
		}
		_ = u.app.DB.Queries.SetSongLikedAt(context.Background(), sqlc.SetSongLikedAtParams{
			LikedAt: ts,
			ID:      songID,
		})
		u.refreshLibrary()
		u.win.Invalidate()
	}()
}
