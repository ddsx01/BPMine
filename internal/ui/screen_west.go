package ui

import (
	"context"
	"database/sql"
	"image"
	"time"

	"bpmine/internal/db/sqlc"
	"bpmine/internal/player"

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

func (u *UI) layoutScreenWest(gtx layout.Context, colors ThemeColors, isDesktop bool) layout.Dimensions {
	if u.backWestBtn.Clicked(gtx) {
		u.cam.goTo(ScreenCenter)
	}
	for i := range 3 {
		if u.westTabBtns[i].Clicked(gtx) {
			u.libTab = i
		}
	}

	u.mu.Lock()
	allSongs := append([]sqlc.Song(nil), u.library...)
	favs := append([]sqlc.Song(nil), u.favorites...)
	u.mu.Unlock()

	var songs []sqlc.Song
	switch u.libTab {
	case 1:
		songs = favs
	case 2:
		for _, s := range allSongs {
			if s.IsLocal != 0 {
				songs = append(songs, s)
			}
		}
	default:
		songs = allSongs
	}

	if u.selectedLibIdx >= len(songs) {
		u.selectedLibIdx = 0
	}
	// Action buttons (header on desktop, bottom bar on mobile)
	if u.westActionBtns[0].Clicked(gtx) && len(songs) > 0 {
		u.app.Player.InsertNext(songToTrack(songs[u.selectedLibIdx]))
	}
	if u.westActionBtns[1].Clicked(gtx) && len(songs) > 0 {
		u.toggleLikeCurrent(songs[u.selectedLibIdx].ID)
	}
	if u.westActionBtns[2].Clicked(gtx) && len(songs) > 0 {
		u.executeDropZone(3, songs[u.selectedLibIdx])
	}

	liveTick := int(time.Now().Unix() / 5)
	if len(songs) > 0 {
		gtx.Execute(op.InvalidateCmd{At: gtx.Now.Add(5 * time.Second)})
	}

	pad := gutterMD
	if isDesktop {
		pad = gutterLG
	}
	return layout.Stack{}.Layout(gtx,
		layout.Expanded(func(gtx layout.Context) layout.Dimensions {
			return layout.UniformInset(pad).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					// Header
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						cgtx := gtx
						cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
						btnSz := image.Pt(gtx.Dp(40), gtx.Dp(40))
						if isDesktop {
							btnSz = image.Pt(gtx.Dp(44), gtx.Dp(44))
						}
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Baseline}.Layout(gtx,
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										return metroSectionHeader(gtx, u.th, colors, "медиатека", isDesktop)
									}),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										if !isDesktop {
											return layout.Dimensions{}
										}
										tabs := [3]string{"все треки", "избранное", "локальные"}
										children := make([]layout.FlexChild, 0, 6)
										for i, label := range tabs {
											idx := i
											txt := label
											children = append(children, layout.Rigid(layout.Spacer{Width: gutterMD}.Layout))
											children = append(children, layout.Rigid(func(gtx layout.Context) layout.Dimensions {
												return u.westTabBtns[idx].Layout(gtx, func(gtx layout.Context) layout.Dimensions {
													lbl := material.Label(u.th, unit.Sp(22), txt)
													lbl.Font.Weight = font.Light
													if u.libTab == idx {
														lbl.Color = colors.Accent
													} else {
														lbl.Color = colors.TextSecondary
													}
													return lbl.Layout(gtx)
												})
											}))
										}
										return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Baseline}.Layout(gtx, children...)
									}),
								)
							}),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								if !isDesktop {
									return metroIconTile(gtx, &u.backWestBtn, btnSz, colors.TileSurface, colors.TileActive, drawIconArrowRight, 20, colors.TextPrimary)
								}
								return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.westActionBtns[0], btnSz, colors.TileSurface, colors.TileActive, drawIconQueueNext, 20, colors.TextPrimary)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.westActionBtns[1], btnSz, colors.TileSurface, colors.TileActive, drawIconPlaylistAdd, 20, colors.TextPrimary)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.westActionBtns[2], btnSz, colors.TileSurface, colors.TileActive, drawIconTrash, 20, colors.Error)
									}),
									layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										return metroIconTile(gtx, &u.backWestBtn, btnSz, colors.Accent, colors.TileActive, drawIconPlay, 20, colors.AccentFg)
									}),
								)
							}),
						)
					}),
					layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
					// Content grid (clipped so scrolling never bleeds over header or bottom bar)
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						cl := clip.Rect(image.Rect(0, 0, gtx.Constraints.Max.X, gtx.Constraints.Max.Y)).Push(gtx.Ops)
						defer cl.Pop()
						cols := 2
						if isDesktop {
							cols = 4
						}
						songRows := (len(songs) + cols - 1) / cols
						totalRows := 1 + songRows
						return material.List(u.th, &u.westList).Layout(gtx, totalRows, func(gtx layout.Context, row int) layout.Dimensions {
							if row == 0 {
								liveTitle := "Моя коллекция"
								if len(songs) > 0 {
									liveTitle = songs[liveTick%len(songs)].ArtistsText
									if liveTitle == "" {
										liveTitle = songs[liveTick%len(songs)].Title
									}
								}
								specs := []TileSpec{
									u.makeAccentLiveTile(colors, 4, 1, pluralRu(len(songs), "ТРЕК", "ТРЕКА", "ТРЕКОВ"), liveTitle, func() {
										u.playSongsFrom(songs, 0)
									}),
								}
								if isDesktop {
									specs[0].SpanH = 2
									specs = append(specs, u.makeSurfaceLiveTile(colors, 4, 2, pluralRu(len(favs), "ТРЕК", "ТРЕКА", "ТРЕКОВ"), "Избранное", func() {
										u.playSongsFrom(favs, 0)
									}))
								}
								return layout.Inset{Bottom: gutterXS}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
									return layoutTileGrid(gtx, gutterXS, specs)
								})
							}
							start := (row - 1) * cols
							gPx := gtx.Dp(gutterXS)
							cellW := (gtx.Constraints.Max.X - gPx*(cols-1)) / cols
							children := make([]layout.FlexChild, 0, cols*2-1)
							for c := range cols {
								if c > 0 {
									children = append(children, layout.Rigid(layout.Spacer{Width: gutterXS}.Layout))
								}
								idx := start + c
								if idx >= len(songs) {
									children = append(children, layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
										return layout.Dimensions{}
									}))
									continue
								}
								if idx >= len(u.libBtns) {
									for len(u.libBtns) <= idx {
										u.libBtns = append(u.libBtns, widget.Clickable{})
										u.libDragTags = append(u.libDragTags, 0)
									}
								}
								song := songs[idx]
								i := idx
								children = append(children, layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									cgtx := gtx
									cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, cellW))
									return u.layoutLibraryTile(cgtx, colors, i, song, songs)
								}))
							}
							return layout.Inset{Bottom: gutterXS}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
								return layout.Flex{Axis: layout.Horizontal}.Layout(gtx, children...)
							})
						})
					}),
					// Mobile bottom 3-action bar (matches mobile_2/screen.png)
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						if isDesktop {
							return layout.Dimensions{}
						}
						h := gtx.Dp(48)
						return layout.Inset{Top: gutterSM}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									return metroIconTile(gtx, &u.westActionBtns[0], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconQueueNext, 22, colors.TextPrimary)
								}),
								layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									return metroIconTile(gtx, &u.westActionBtns[1], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconPlaylistAdd, 22, colors.TextPrimary)
								}),
								layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
								layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
									return metroIconTile(gtx, &u.westActionBtns[2], image.Pt(gtx.Constraints.Max.X, h), colors.TileSurface, colors.TileActive, drawIconTrash, 22, colors.Error)
								}),
							)
						})
					}),
				)
			})
		}),
		// Edge Drop-Zones overlay when dragging a library tile
		layout.Expanded(func(gtx layout.Context) layout.Dimensions {
			if !u.libDragging {
				return layout.Dimensions{}
			}
			return u.layoutDropZonesOverlay(gtx, colors)
		}),
	)
}

func (u *UI) playSongsFrom(songs []sqlc.Song, idx int) {
	if len(songs) == 0 {
		return
	}
	queue := make([]player.Track, len(songs))
	for i, s := range songs {
		queue[i] = songToTrack(s)
	}
	go u.app.Player.PlayQueue(context.Background(), queue, idx)
	u.cam.goTo(ScreenCenter)
}

func (u *UI) makeAccentLiveTile(colors ThemeColors, sw, sh int, count, title string, onPlay func()) TileSpec {
	return TileSpec{
		SpanW: sw, SpanH: sh,
		Widget: func(gtx layout.Context) layout.Dimensions {
			if u.livePlayBtn.Clicked(gtx) {
				onPlay()
			}
			sz := gtx.Constraints.Max
			cgtx := gtx
			cgtx.Constraints = layout.Exact(sz)
			return metroTileButton(cgtx, &u.livePlayBtn, colors.Accent, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
				return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(gtx,
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(11), count)
									lbl.Color = colors.AccentFg
									return lbl.Layout(gtx)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(22), title)
									lbl.Color = colors.AccentFg
									lbl.Font.Weight = font.Normal
									lbl.MaxLines = 1
									return lbl.Layout(gtx)
								}),
							)
						}),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							isz := gtx.Dp(24)
							drawIconPlay(gtx.Ops, image.Pt(isz, isz), colors.AccentFg)
							return layout.Dimensions{Size: image.Pt(isz, isz)}
						}),
					)
				})
			})
		},
	}
}

func (u *UI) makeSurfaceLiveTile(colors ThemeColors, sw, sh int, count, title string, onPlay func()) TileSpec {
	return TileSpec{
		SpanW: sw, SpanH: sh,
		Widget: func(gtx layout.Context) layout.Dimensions {
			if u.favPlayBtn.Clicked(gtx) {
				onPlay()
			}
			sz := gtx.Constraints.Max
			cgtx := gtx
			cgtx.Constraints = layout.Exact(sz)
			return metroTileButton(cgtx, &u.favPlayBtn, colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
				return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(gtx,
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(11), count)
									lbl.Color = colors.Accent
									return lbl.Layout(gtx)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(22), title)
									lbl.Color = colors.TextPrimary
									lbl.Font.Weight = font.Normal
									lbl.MaxLines = 1
									return lbl.Layout(gtx)
								}),
							)
						}),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							isz := gtx.Dp(24)
							drawIconHeartFilled(gtx.Ops, image.Pt(isz, isz), colors.Accent)
							return layout.Dimensions{Size: image.Pt(isz, isz)}
						}),
					)
				})
			})
		},
	}
}

func (u *UI) layoutLibraryTile(gtx layout.Context, colors ThemeColors, idx int, song sqlc.Song, all []sqlc.Song) layout.Dimensions {
	if u.libBtns[idx].Clicked(gtx) {
		u.selectedLibIdx = idx
		u.playSongsFrom(all, idx)
	}

	sz := gtx.Constraints.Max
	src, hasArt := u.art.get(song.ThumbnailUrl, u.app.Images, u.win)

	// PassOp drag tracker for Drop-Zones
	pass := pointer.PassOp{}.Push(gtx.Ops)
	cl := clip.Rect(image.Rect(0, 0, sz.X, sz.Y)).Push(gtx.Ops)
	tag := &u.libDragTags[idx]
	event.Op(gtx.Ops, tag)
	for {
		ev, ok := gtx.Event(pointer.Filter{
			Target: tag,
			Kinds:  pointer.Press | pointer.Drag | pointer.Release | pointer.Cancel,
		})
		if !ok {
			break
		}
		pe, ok := ev.(pointer.Event)
		if !ok {
			continue
		}
		switch pe.Kind {
		case pointer.Press:
			u.libDragStart = pe.Position
			u.libPressTime = gtx.Now
			u.libDragSong = song
			u.libDragIdx = idx
			u.libDropZone = 0
		case pointer.Drag:
			// Require press-and-hold (>300ms) so vertical scrolling never triggers Drop-Zones
			if !u.libDragging && gtx.Now.Sub(u.libPressTime) < 300*time.Millisecond {
				continue
			}
			dx := pe.Position.X - u.libDragStart.X
			dy := pe.Position.Y - u.libDragStart.Y
			if absF32(dx) > 40 || absF32(dy) > 40 {
				u.libDragging = true
				if dy < -50 {
					u.libDropZone = 1 // Top: InsertNext
				} else if dx > 50 {
					u.libDropZone = 2 // Right: Favorite
				} else if dy > 50 {
					u.libDropZone = 3 // Bottom: Delete
				} else {
					u.libDropZone = 0
				}
				gtx.Execute(op.InvalidateCmd{})
			}
		case pointer.Release, pointer.Cancel:
			if u.libDragging && u.libDragIdx == idx {
				u.executeDropZone(u.libDropZone, u.libDragSong)
				u.libDragging = false
				u.libDragIdx = -1
				u.libDropZone = 0
				gtx.Execute(op.InvalidateCmd{})
			}
		}
	}
	cl.Pop()
	pass.Pop()

	return metroTileButton(gtx, &u.libBtns[idx], colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
		drawCoverArt(gtx, colors, sz, src, hasArt)
		stripH := min(sz.Y/2, gtx.Dp(40))
		bg := colors.Bg
		bg.A = 0xD8
		fillSolid(gtx.Ops, image.Rect(0, sz.Y-stripH, sz.X, sz.Y), bg)
		return layout.S.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
			return layout.Inset{Left: gutterSM, Right: gutterSM, Bottom: unit.Dp(6), Top: unit.Dp(4)}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				lbl := material.Label(u.th, unit.Sp(13), song.Title)
				lbl.Color = colors.TextPrimary
				lbl.Font.Weight = font.Medium
				lbl.MaxLines = 1
				return lbl.Layout(gtx)
			})
		})
	})
}

func (u *UI) layoutDropZonesOverlay(gtx layout.Context, colors ThemeColors) layout.Dimensions {
	w, h := gtx.Constraints.Max.X, gtx.Constraints.Max.Y
	bar := gtx.Dp(56)

	topBg := colors.TileSurface
	if u.libDropZone == 1 {
		topBg = colors.Accent
	}
	fillSolid(gtx.Ops, image.Rect(0, 0, w, bar), topBg)
	u.drawCenteredLabel(gtx, image.Rect(0, 0, w, bar), "▲ ДАЛЕЕ В ОЧЕРЕДЬ")

	botBg := colors.TileSurface
	if u.libDropZone == 3 {
		botBg = colors.Error
	}
	fillSolid(gtx.Ops, image.Rect(0, h-bar, w, h), botBg)
	u.drawCenteredLabel(gtx, image.Rect(0, h-bar, w, h), "▼ УДАЛИТЬ")

	rightBg := colors.TileSurface
	if u.libDropZone == 2 {
		rightBg = colors.Accent
	}
	rw := gtx.Dp(100)
	fillSolid(gtx.Ops, image.Rect(w-rw, bar, w, h-bar), rightBg)
	u.drawCenteredLabel(gtx, image.Rect(w-rw, bar, w, h-bar), "♥ В ИЗБР.")

	return layout.Dimensions{Size: image.Pt(w, h)}
}

func (u *UI) drawCenteredLabel(gtx layout.Context, r image.Rectangle, text string) {
	tr := op.Offset(r.Min).Push(gtx.Ops)
	cgtx := gtx
	cgtx.Constraints = layout.Exact(r.Size())
	lbl := material.Label(u.th, unit.Sp(12), text)
	lbl.Color = u.activeColors().TextPrimary
	lbl.Font.Weight = font.Bold
	layout.Center.Layout(cgtx, lbl.Layout)
	tr.Pop()
}

func (u *UI) executeDropZone(zone int, song sqlc.Song) {
	switch zone {
	case 1:
		u.app.Player.InsertNext(songToTrack(song))
	case 2:
		if u.app.DB != nil {
			go func() {
				_ = u.app.DB.Queries.SetSongLikedAt(context.Background(), sqlc.SetSongLikedAtParams{
					LikedAt: sql.NullInt64{Int64: time.Now().UnixMilli(), Valid: true},
					ID:      song.ID,
				})
				u.refreshLibrary()
				u.win.Invalidate()
			}()
		}
	case 3:
		if u.app.DB != nil {
			go func() {
				_ = u.app.DB.Queries.DeleteSong(context.Background(), song.ID)
				u.refreshLibrary()
				u.win.Invalidate()
			}()
		}
	}
}

func songToTrack(s sqlc.Song) player.Track {
	return player.Track{
		ID:           s.ID,
		Title:        s.Title,
		Artists:      s.ArtistsText,
		DurationMs:   s.DurationMs,
		ThumbnailURL: s.ThumbnailUrl,
		IsLocal:      s.IsLocal != 0,
		LocalPath:    s.LocalPath,
	}
}
