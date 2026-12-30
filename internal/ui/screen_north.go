package ui

import (
	"context"
	"fmt"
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

func (u *UI) layoutScreenNorth(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isDesktop bool) layout.Dimensions {
	if u.backNorthBtn.Clicked(gtx) {
		u.cam.goTo(ScreenCenter)
	}
	if u.footerBtns[0].Clicked(gtx) {
		u.app.Player.Shuffle()
	}
	if u.togglePlBtn.Clicked(gtx) {
		u.showNewPl = !u.showNewPl
	}
	if u.clearQueueBtn.Clicked(gtx) {
		// Remove all items after the current track
		for i := len(snap.Queue) - 1; i >= 0; i-- {
			if i != snap.Index {
				u.app.Player.RemoveFromQueue(i)
			}
		}
	}
	if u.newPlBtn.Clicked(gtx) {
		name := u.newPlEd.Text()
		if name != "" && u.app.DB != nil {
			u.newPlEd.SetText("")
			u.showNewPl = false
			go func() {
				_, _ = u.app.DB.Queries.CreatePlaylist(context.Background(), sqlc.CreatePlaylistParams{
					Name: name,
				})
				u.refreshLibrary()
				u.win.Invalidate()
			}()
		}
	}

	u.mu.Lock()
	playlists := append([]string(nil), u.playlistNames...)
	u.mu.Unlock()

	var totalMs int64
	for _, tr := range snap.Queue {
		totalMs += tr.DurationMs
	}
	meta := fmt.Sprintf("%s · %s", pluralRu(len(snap.Queue), "ТРЕК", "ТРЕКА", "ТРЕКОВ"), formatMMSS(time.Duration(totalMs)*time.Millisecond))

	pad := gutterMD
	if isDesktop {
		pad = gutterLG
	}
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
								return metroSectionHeader(gtx, u.th, colors, "очередь", isDesktop)
							}),
							layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								if !isDesktop {
									return layout.Dimensions{}
								}
								lbl := material.Label(u.th, unit.Sp(12), meta)
								lbl.Color = colors.TextSecondary
								return lbl.Layout(gtx)
							}),
						)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.footerBtns[0], btnSz, colors.TileSurface, colors.TileActive, drawIconShuffle, 18, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.togglePlBtn, btnSz, colors.TileSurface, colors.TileActive, drawIconPlaylistAdd, 18, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.clearQueueBtn, btnSz, colors.TileSurface, colors.TileActive, drawIconTrash, 18, colors.TextSecondary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.backNorthBtn, btnSz, colors.Accent, colors.TileActive, drawIconPlay, 20, colors.AccentFg)
							}),
						)
					}),
				)
			}),
			// Inline playlist creation row
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				if !u.showNewPl {
					return layout.Dimensions{}
				}
				return layout.Inset{Top: gutterSM}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return metroInput(gtx, u.th, colors, &u.newPlEd, "Новый плейлист...", isDesktop)
						}),
						layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							return sharpButton(gtx, u.th, &u.newPlBtn, colors.Accent, colors.TileActive, colors.Accent, 0, colors.AccentFg, "+", unit.Dp(18), unit.Dp(12), unit.Sp(16))
						}),
					)
				})
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			// Body
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				if isDesktop {
					return u.layoutNorthDesktopBody(gtx, colors, snap, playlists)
				}
				return u.layoutNorthMobileBody(gtx, colors, snap, playlists, meta)
			}),
		)
	})
}

func (u *UI) layoutNorthDesktopBody(gtx layout.Context, colors ThemeColors, snap player.Snapshot, playlists []string) layout.Dimensions {
	return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
		// Left 34%: Accent Now Playing Hero + Playlists grid
		layout.Flexed(0.34, func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return u.layoutNorthHeroCard(gtx, colors, snap, true)
				}),
				layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return u.layoutNorthPlaylists(gtx, colors, playlists)
				}),
			)
		}),
		layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
		// Right 66%: 2-column scrollable queue grid
		layout.Flexed(0.66, func(gtx layout.Context) layout.Dimensions {
			u.cam.BlockNorthReturn = u.northList.Position.First > 0 || u.northList.Position.Offset > 0
			if len(snap.Queue) == 0 {
				lbl := material.Label(u.th, unit.Sp(14), "Очередь пуста. Перейдите в поиск.")
				lbl.Color = colors.TextSecondary
				return lbl.Layout(gtx)
			}
			rows := (len(snap.Queue) + 1) / 2
			return material.List(u.th, &u.northList).Layout(gtx, rows, func(gtx layout.Context, r int) layout.Dimensions {
				i1 := r * 2
				i2 := i1 + 1
				return layout.Inset{Bottom: gutterSM}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return u.layoutQueueTile(gtx, colors, i1, snap.Queue[i1], i1 == snap.Index, len(snap.Queue))
						}),
						layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							if i2 < len(snap.Queue) {
								return u.layoutQueueTile(gtx, colors, i2, snap.Queue[i2], i2 == snap.Index, len(snap.Queue))
							}
							return layout.Dimensions{}
						}),
					)
				})
			})
		}),
	)
}

func (u *UI) layoutNorthMobileBody(gtx layout.Context, colors ThemeColors, snap player.Snapshot, playlists []string, meta string) layout.Dimensions {
	u.cam.BlockNorthReturn = u.northList.Position.First > 0 || u.northList.Position.Offset > 0
	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return u.layoutNorthHeroCard(gtx, colors, snap, false)
		}),
		layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			lbl := material.Label(u.th, unit.Sp(11), meta)
			lbl.Color = colors.TextSecondary
			return lbl.Layout(gtx)
		}),
		layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			if len(snap.Queue) == 0 {
				lbl := material.Label(u.th, unit.Sp(14), "Очередь пуста. Свайпните вниз на поиск.")
				lbl.Color = colors.TextSecondary
				return lbl.Layout(gtx)
			}
			return material.List(u.th, &u.northList).Layout(gtx, len(snap.Queue), func(gtx layout.Context, idx int) layout.Dimensions {
				return layout.Inset{Bottom: gutterXS}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return u.layoutQueueTile(gtx, colors, idx, snap.Queue[idx], idx == snap.Index, len(snap.Queue))
				})
			})
		}),
		layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return u.layoutNorthPlaylists(gtx, colors, playlists)
		}),
	)
}

func (u *UI) layoutNorthHeroCard(gtx layout.Context, colors ThemeColors, snap player.Snapshot, isDesktop bool) layout.Dimensions {
	title := "Нет активного трека"
	artist := ""
	dur := ""
	thumbURL := ""
	if snap.Current != nil {
		title = snap.Current.Title
		artist = snap.Current.Artists
		dur = formatMMSS(time.Duration(snap.Current.DurationMs) * time.Millisecond)
		thumbURL = snap.Current.ThumbnailURL
	}
	src, hasArt := u.art.get(thumbURL, u.app.Images, u.win)

	return layout.Stack{}.Layout(gtx,
		layout.Expanded(func(gtx layout.Context) layout.Dimensions {
			fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.Accent)
			return layout.Dimensions{Size: gtx.Constraints.Min}
		}),
		layout.Stacked(func(gtx layout.Context) layout.Dimensions {
			return layout.UniformInset(gutterMD).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				if !isDesktop {
					return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							return drawCoverArt(gtx, colors, image.Pt(gtx.Dp(48), gtx.Dp(48)), src, hasArt)
						}),
						layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(11), "СЕЙЧАС ИГРАЕТ")
									lbl.Color = colors.AccentFg
									return lbl.Layout(gtx)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(16), title)
									lbl.Color = colors.AccentFg
									lbl.Font.Weight = font.Medium
									lbl.MaxLines = 1
									return lbl.Layout(gtx)
								}),
							)
						}),
					)
				}
				w := gtx.Constraints.Max.X
				coverSz := min(w, gtx.Dp(280))
				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return drawCoverArt(gtx, colors, image.Pt(w, coverSz), src, hasArt)
					}),
					layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						lbl := material.Label(u.th, unit.Sp(11), "СЕЙЧАС ИГРАЕТ")
						lbl.Color = colors.AccentFg
						return lbl.Layout(gtx)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						lbl := material.Label(u.th, unit.Sp(22), title)
						lbl.Color = colors.AccentFg
						lbl.Font.Weight = font.Medium
						lbl.MaxLines = 2
						return lbl.Layout(gtx)
					}),
					layout.Rigid(layout.Spacer{Height: gutterXS}.Layout),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						cgtx := gtx
						cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
						return layout.Flex{Axis: layout.Horizontal, Spacing: layout.SpaceBetween}.Layout(cgtx,
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(13), artist)
								lbl.Color = colors.AccentFg
								lbl.MaxLines = 1
								return lbl.Layout(gtx)
							}),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(12), dur)
								lbl.Color = colors.AccentFg
								return lbl.Layout(gtx)
							}),
						)
					}),
				)
			})
		}),
	)
}

func (u *UI) layoutNorthPlaylists(gtx layout.Context, colors ThemeColors, playlists []string) layout.Dimensions {
	if len(playlists) == 0 {
		return layout.Dimensions{}
	}
	renderCard := func(name string) layout.Dimensions {
		return layout.Stack{}.Layout(gtx,
			layout.Expanded(func(gtx layout.Context) layout.Dimensions {
				fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
				return layout.Dimensions{Size: gtx.Constraints.Min}
			}),
			layout.Stacked(func(gtx layout.Context) layout.Dimensions {
				return layout.UniformInset(unit.Dp(12)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							isz := gtx.Dp(18)
							drawIconQueue(gtx.Ops, image.Pt(isz, isz), colors.Accent)
							return layout.Dimensions{Size: image.Pt(isz, isz)}
						}),
						layout.Rigid(layout.Spacer{Height: gutterSM}.Layout),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							lbl := material.Label(u.th, unit.Sp(14), name)
							lbl.Color = colors.TextPrimary
							lbl.Font.Weight = font.Medium
							lbl.MaxLines = 1
							return lbl.Layout(gtx)
						}),
					)
				})
			}),
		)
	}

	return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			return renderCard(playlists[0])
		}),
		layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			if len(playlists) > 1 {
				return renderCard(playlists[1])
			}
			return layout.Dimensions{}
		}),
	)
}

func (u *UI) layoutQueueTile(gtx layout.Context, colors ThemeColors, idx int, tr player.Track, active bool, total int) layout.Dimensions {
	if idx >= len(u.queueBtns) {
		for len(u.queueBtns) <= idx {
			u.queueBtns = append(u.queueBtns, widget.Clickable{})
			u.queueDelBtns = append(u.queueDelBtns, widget.Clickable{})
			u.queueDragTags = append(u.queueDragTags, 0)
		}
	}
	if u.queueBtns[idx].Clicked(gtx) {
		snap := u.app.Player.Snapshot()
		go u.app.Player.PlayQueue(context.Background(), snap.Queue, idx)
	}
	if u.queueDelBtns[idx].Clicked(gtx) {
		u.app.Player.RemoveFromQueue(idx)
	}

	bg := colors.TileSurface
	fg := colors.TextPrimary
	subFg := colors.TextSecondary
	if active {
		bg = colors.Accent
		fg = colors.AccentFg
		subFg = colors.AccentFg
	}
	src, hasArt := u.art.get(tr.ThumbnailURL, u.app.Images, u.win)
	h := gtx.Dp(64)
	sz := image.Pt(gtx.Constraints.Max.X, h)
	fillSolid(gtx.Ops, image.Rect(0, 0, sz.X, sz.Y), bg)

	cgtx := gtx
	cgtx.Constraints = layout.Exact(sz)
	return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(cgtx,
		// Track cover + text (tap to play)
		layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
			return u.queueBtns[idx].Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return layout.Inset{Left: gutterSM, Top: gutterXS, Bottom: gutterXS, Right: gutterXS}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
					return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							return drawCoverArt(gtx, colors, image.Pt(gtx.Dp(44), gtx.Dp(44)), src, hasArt)
						}),
						layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
						layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
							return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(14), tr.Title)
									lbl.Color = fg
									lbl.Font.Weight = font.Medium
									lbl.MaxLines = 1
									return lbl.Layout(gtx)
								}),
								layout.Rigid(func(gtx layout.Context) layout.Dimensions {
									lbl := material.Label(u.th, unit.Sp(12), tr.Artists)
									lbl.Color = subFg
									lbl.MaxLines = 1
									return lbl.Layout(gtx)
								}),
							)
						}),
						layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
						layout.Rigid(func(gtx layout.Context) layout.Dimensions {
							lbl := material.Label(u.th, unit.Sp(11), formatMMSS(time.Duration(tr.DurationMs)*time.Millisecond))
							lbl.Color = subFg
							return lbl.Layout(gtx)
						}),
					)
				})
			})
		}),
		// Six-dots drag handle for reordering
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			hw := gtx.Dp(36)
			area := image.Rect(0, 0, hw, h)
			cl := clip.Rect(area).Push(gtx.Ops)
			tag := &u.queueDragTags[idx]
			event.Op(gtx.Ops, tag)
			for {
				ev, ok := gtx.Event(pointer.Filter{
					Target: tag,
					Kinds:  pointer.Press | pointer.Drag | pointer.Release,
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
					u.dragQueueIdx = idx
					u.dragQueueStartY = pe.Position.Y
				case pointer.Drag:
					if u.dragQueueIdx == idx {
						dy := pe.Position.Y - u.dragQueueStartY
						if dy > float32(h) && idx+1 < total {
							u.app.Player.MoveQueueItem(idx, idx+1)
							u.dragQueueIdx = idx + 1
							u.dragQueueStartY = pe.Position.Y
						} else if dy < -float32(h) && idx > 0 {
							u.app.Player.MoveQueueItem(idx, idx-1)
							u.dragQueueIdx = idx - 1
							u.dragQueueStartY = pe.Position.Y
						}
					}
				case pointer.Release:
					u.dragQueueIdx = -1
				}
			}
			cl.Pop()
			isz := gtx.Dp(18)
			tr := op.Offset(image.Pt((hw-isz)/2, (h-isz)/2)).Push(gtx.Ops)
			drawIconSixDots(gtx.Ops, image.Pt(isz, isz), subFg)
			tr.Pop()
			return layout.Dimensions{Size: image.Pt(hw, h)}
		}),
	)
}
