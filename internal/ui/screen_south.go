package ui

import (
	"context"
	"fmt"
	"image"
	"path/filepath"
	"strings"

	"bpmine/internal/local"
	"bpmine/internal/player"

	"gioui.org/font"
	"gioui.org/layout"
	"gioui.org/unit"
	"gioui.org/widget"
	"gioui.org/widget/material"
)

func (u *UI) layoutScreenSouth(gtx layout.Context, colors ThemeColors, isDesktop bool) layout.Dimensions {
	if u.backSouthBtn.Clicked(gtx) {
		u.cam.goTo(ScreenCenter)
	}
	if u.searchBtn.Clicked(gtx) {
		u.runSearch(u.searchEd.Text())
	}
	for {
		ev, ok := u.searchEd.Update(gtx)
		if !ok {
			break
		}
		if _, isSubmit := ev.(widget.SubmitEvent); isSubmit {
			u.runSearch(u.searchEd.Text())
		}
	}
	if u.scanFolderBtn.Clicked(gtx) {
		folder := strings.TrimSpace(u.folderEd.Text())
		if folder != "" && u.app.DB != nil {
			go func() {
				_, _ = local.ScanFolders(context.Background(), u.app.DB, []string{folder})
				u.refreshLibrary()
				u.win.Invalidate()
			}()
		}
	}

	u.mu.Lock()
	results := append([]player.Track(nil), u.searchResults...)
	searching := u.searching
	allSongs := u.library
	favCount := len(u.favorites)
	u.mu.Unlock()

	localCount := 0
	for _, s := range allSongs {
		if s.IsLocal != 0 {
			localCount++
		}
	}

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
						return metroSectionHeader(gtx, u.th, colors, "поиск и файлы", isDesktop)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return metroIconTile(gtx, &u.backSouthBtn, btnSz, colors.Accent, colors.TileActive, drawIconPlay, 20, colors.AccentFg)
					}),
				)
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			// Metro search bar
			layout.Rigid(func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return metroInput(gtx, u.th, colors, &u.searchEd, "YouTube Music, исполнитель, трек...", isDesktop)
					}),
					layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						sw := gtx.Dp(56)
						sh := gtx.Dp(52)
						if isDesktop {
							sw = gtx.Dp(68)
							sh = gtx.Dp(56)
						}
						return metroIconTile(gtx, &u.searchBtn, image.Pt(sw, sh), colors.Accent, colors.TileActive, drawIconSearch, 24, colors.AccentFg)
					}),
				)
			}),
			layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
			// Main area
			layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
				if isDesktop {
					return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
						// Left 42%: Folders & sources
						layout.Flexed(0.42, func(gtx layout.Context) layout.Dimensions {
							return u.layoutSouthFolders(gtx, colors, localCount, favCount, isDesktop)
						}),
						layout.Rigid(layout.Spacer{Width: gutterMD}.Layout),
						// Right 58%: Results
						layout.Flexed(0.58, func(gtx layout.Context) layout.Dimensions {
							return u.layoutSouthResults(gtx, colors, results, searching)
						}),
					)
				}
				return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return metroInput(gtx, u.th, colors, &u.folderEd, "Локальная папка...", false)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return sharpButton(gtx, u.th, &u.scanFolderBtn, colors.TileSurface, colors.TileActive, colors.Outline, 1, colors.TextPrimary, "СКАН", unit.Dp(12), unit.Dp(12), unit.Sp(12))
							}),
						)
					}),
					layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
					layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
						return u.layoutSouthResults(gtx, colors, results, searching)
					}),
				)
			}),
		)
	})
}

func (u *UI) layoutSouthFolders(gtx layout.Context, colors ThemeColors, localCount, favCount int, isDesktop bool) layout.Dimensions {
	var folders []string
	if u.app.Config != nil {
		folders = u.app.Config.Get().LocalFolders
	}
	renderFolderTile := func(idx int, name, count string, icon func(*layout.Context)) layout.Dimensions {
		if idx >= len(u.folderTileBtns) {
			for len(u.folderTileBtns) <= idx {
				u.folderTileBtns = append(u.folderTileBtns, widget.Clickable{})
			}
		}
		if u.folderTileBtns[idx].Clicked(gtx) {
			if idx == 0 {
				u.libTab = 2
				u.cam.goTo(ScreenWest)
			} else if idx == 1 {
				u.libTab = 1
				u.cam.goTo(ScreenWest)
			}
		}
		h := gtx.Dp(84)
		cgtx := gtx
		cgtx.Constraints = layout.Exact(image.Pt(gtx.Constraints.Max.X, h))
		return metroTileButton(cgtx, &u.folderTileBtns[idx], colors.TileSurface, colors.TileActive, func(gtx layout.Context) layout.Dimensions {
			return layout.UniformInset(unit.Dp(14)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
				return layout.Flex{Axis: layout.Vertical, Spacing: layout.SpaceBetween}.Layout(gtx,
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						cgtx := gtx
						cgtx.Constraints.Min.X = cgtx.Constraints.Max.X
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle, Spacing: layout.SpaceBetween}.Layout(cgtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								isz := gtx.Dp(20)
								drawIconFolder(gtx.Ops, image.Pt(isz, isz), colors.Accent)
								return layout.Dimensions{Size: image.Pt(isz, isz)}
							}),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								lbl := material.Label(u.th, unit.Sp(11), count)
								lbl.Color = colors.TextSecondary
								return lbl.Layout(gtx)
							}),
						)
					}),
					layout.Rigid(func(gtx layout.Context) layout.Dimensions {
						lbl := material.Label(u.th, unit.Sp(14), name)
						lbl.Color = colors.TextPrimary
						lbl.Font.Weight = font.Medium
						lbl.MaxLines = 1
						return lbl.Layout(gtx)
					}),
				)
			})
		})
	}
	_ = renderFolderTile

	return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Horizontal}.Layout(gtx,
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return renderFolderTile(0, "Локальные треки", fmt.Sprintf("%d", localCount), nil)
				}),
				layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return renderFolderTile(1, "Избранное", fmt.Sprintf("%d", favCount), nil)
				}),
			)
		}),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			if len(folders) == 0 {
				return layout.Dimensions{}
			}
			children := make([]layout.FlexChild, 0, len(folders)*2)
			for i, f := range folders {
				if i >= 4 {
					break
				}
				name := filepath.Base(f)
				slot := i + 2
				children = append(children, layout.Rigid(layout.Spacer{Height: gutterXS}.Layout))
				children = append(children, layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return renderFolderTile(slot, name, "FOLDER", nil)
				}))
			}
			return layout.Flex{Axis: layout.Vertical}.Layout(gtx, children...)
		}),
		layout.Rigid(layout.Spacer{Height: gutterMD}.Layout),
		layout.Rigid(func(gtx layout.Context) layout.Dimensions {
			return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
				layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
					return metroInput(gtx, u.th, colors, &u.folderEd, "Добавить папку с музыкой...", isDesktop)
				}),
				layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
				layout.Rigid(func(gtx layout.Context) layout.Dimensions {
					return sharpButton(gtx, u.th, &u.scanFolderBtn, colors.TileSurface, colors.TileActive, colors.Outline, 1, colors.TextPrimary, "СКАН", unit.Dp(14), unit.Dp(14), unit.Sp(12))
				}),
			)
		}),
	)
}

func (u *UI) layoutSouthResults(gtx layout.Context, colors ThemeColors, results []player.Track, searching bool) layout.Dimensions {
	u.cam.BlockSouthReturn = u.southList.Position.First > 0 || u.southList.Position.Offset > 0
	if searching {
		lbl := material.Label(u.th, unit.Sp(14), "Поиск...")
		lbl.Color = colors.TextSecondary
		return lbl.Layout(gtx)
	}
	if len(results) == 0 {
		lbl := material.Label(u.th, unit.Sp(14), "Введите запрос или выберите папку слева.")
		lbl.Color = colors.TextSecondary
		return lbl.Layout(gtx)
	}
	return material.List(u.th, &u.southList).Layout(gtx, len(results), func(gtx layout.Context, idx int) layout.Dimensions {
		if idx >= len(u.searchResBtns) {
			for len(u.searchResBtns) <= idx {
				u.searchResBtns = append(u.searchResBtns, widget.Clickable{})
				u.searchAddBtns = append(u.searchAddBtns, widget.Clickable{})
			}
		}
		tr := results[idx]
		if u.searchResBtns[idx].Clicked(gtx) {
			go u.app.Player.PlayQueue(context.Background(), results, idx)
			u.cam.goTo(ScreenCenter)
		}
		if u.searchAddBtns[idx].Clicked(gtx) {
			u.app.Player.InsertNext(tr)
		}
		src, hasArt := u.art.get(tr.ThumbnailURL, u.app.Images, u.win)
		return layout.Inset{Bottom: gutterXS}.Layout(gtx, func(gtx layout.Context) layout.Dimensions {
			return layout.Stack{}.Layout(gtx,
				layout.Expanded(func(gtx layout.Context) layout.Dimensions {
					fillSolid(gtx.Ops, image.Rect(0, 0, gtx.Constraints.Min.X, gtx.Constraints.Min.Y), colors.TileSurface)
					return layout.Dimensions{Size: gtx.Constraints.Min}
				}),
				layout.Stacked(func(gtx layout.Context) layout.Dimensions {
					return layout.UniformInset(unit.Dp(10)).Layout(gtx, func(gtx layout.Context) layout.Dimensions {
						bsz := image.Pt(gtx.Dp(40), gtx.Dp(40))
						return layout.Flex{Axis: layout.Horizontal, Alignment: layout.Middle}.Layout(gtx,
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return drawCoverArt(gtx, colors, image.Pt(gtx.Dp(52), gtx.Dp(52)), src, hasArt)
							}),
							layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
							layout.Flexed(1, func(gtx layout.Context) layout.Dimensions {
								return layout.Flex{Axis: layout.Vertical}.Layout(gtx,
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										lbl := material.Label(u.th, unit.Sp(15), tr.Title)
										lbl.Color = colors.TextPrimary
										lbl.Font.Weight = font.Medium
										lbl.MaxLines = 1
										return lbl.Layout(gtx)
									}),
									layout.Rigid(func(gtx layout.Context) layout.Dimensions {
										lbl := material.Label(u.th, unit.Sp(13), tr.Artists)
										lbl.Color = colors.TextSecondary
										lbl.MaxLines = 1
										return lbl.Layout(gtx)
									}),
								)
							}),
							layout.Rigid(layout.Spacer{Width: gutterSM}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.searchAddBtns[idx], bsz, colors.Bg, colors.TileActive, drawIconPlaylistAdd, 18, colors.TextPrimary)
							}),
							layout.Rigid(layout.Spacer{Width: gutterXS}.Layout),
							layout.Rigid(func(gtx layout.Context) layout.Dimensions {
								return metroIconTile(gtx, &u.searchResBtns[idx], bsz, colors.Accent, colors.TileActive, drawIconPlay, 18, colors.AccentFg)
							}),
						)
					})
				}),
			)
		})
	})
}
