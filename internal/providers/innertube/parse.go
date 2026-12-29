package innertube

import (
	"encoding/json"
	"strconv"
	"strings"
)

func parseSearch(body []byte) (*SearchResult, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	res := &SearchResult{}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				res.Songs = append(res.Songs, *s)
				return
			}
			if a := parseResponsiveAlbum(m); a != nil {
				res.Albums = append(res.Albums, *a)
				return
			}
			if ar := parseResponsiveArtist(m); ar != nil {
				res.Artists = append(res.Artists, *ar)
				return
			}
			if p := parseResponsivePlaylist(m); p != nil {
				res.Playlists = append(res.Playlists, *p)
			}
		case "nextContinuationData":
			if res.Continuation == "" {
				res.Continuation = getString(m, "continuation")
			}
		}
	})
	return res, nil
}

func parseSearchSuggestions(body []byte) ([]string, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	var out []string
	walkRenderers(root, func(kind string, m map[string]any) {
		if kind == "searchSuggestionRenderer" {
			if txt := runsText(m, "suggestion", "runs"); txt != "" {
				out = append(out, txt)
			}
		}
	})
	return out, nil
}

func parseNextPage(body []byte) (*NextPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &NextPage{}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "playlistPanelVideoRenderer":
			if s := parsePlaylistPanelVideo(m); s != nil {
				page.Songs = append(page.Songs, *s)
			}
		case "playlistPanelRenderer":
			if page.PlaylistID == "" {
				page.PlaylistID = getString(m, "playlistId")
			}
		case "nextRadioContinuationData", "nextContinuationData":
			if page.Continuation == "" {
				page.Continuation = getString(m, "continuation")
			}
		}
	})
	return page, nil
}

func parseRelatedPage(body []byte) (*RelatedPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &RelatedPage{}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				page.Songs = append(page.Songs, *s)
			}
		case "musicTwoRowItemRenderer":
			bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
			title := runsText(m, "title", "runs")
			thumb := lastThumb(m, "thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails")
			if strings.HasPrefix(bid, "MPRE") {
				page.Albums = append(page.Albums, AlbumItem{ID: bid, Title: title, ThumbnailURL: thumb})
			} else if strings.HasPrefix(bid, "UC") {
				page.Artists = append(page.Artists, ArtistItem{ID: bid, Name: title, ThumbnailURL: thumb})
			} else if strings.HasPrefix(bid, "VL") || strings.HasPrefix(bid, "PL") {
				page.Playlists = append(page.Playlists, PlaylistItem{ID: bid, Title: title, ThumbnailURL: thumb})
			}
		}
	})
	return page, nil
}

func parseDiscoverPage(body []byte) (*DiscoverPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &DiscoverPage{}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicNavigationButtonRenderer":
			title := runsText(m, "buttonText", "runs")
			bid := nestedString(m, "clickCommand", "browseEndpoint", "browseId")
			params := nestedString(m, "clickCommand", "browseEndpoint", "params")
			if title != "" && bid != "" {
				var color uint32
				if v, ok := nestedFloat(m, "solid", "leftStripeColor"); ok {
					color = uint32(v)
				}
				page.Moods = append(page.Moods, MoodItem{
					Title:       title,
					StripeColor: color,
					BrowseID:    bid,
					Params:      params,
				})
			}
		case "musicTwoRowItemRenderer":
			bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
			if strings.HasPrefix(bid, "MPRE") {
				page.NewReleaseAlbums = append(page.NewReleaseAlbums, AlbumItem{
					ID:           bid,
					Title:        runsText(m, "title", "runs"),
					ThumbnailURL: lastThumb(m, "thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
				})
			}
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				page.TrendingSongs = append(page.TrendingSongs, *s)
			}
		}
	})
	return page, nil
}

func parsePlaylistPage(browseID string, body []byte) (*PlaylistPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &PlaylistPage{ID: browseID}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer":
			if page.Title == "" {
				page.Title = runsText(m, "title", "runs")
			}
			if page.Description == "" {
				page.Description = runsText(m, "description", "runs")
			}
			if page.ThumbnailURL == "" {
				page.ThumbnailURL = lastThumb(m, "thumbnail", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails")
			}
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				page.Songs = append(page.Songs, *s)
			}
		case "nextContinuationData":
			if page.Continuation == "" {
				page.Continuation = getString(m, "continuation")
			}
		}
	})
	return page, nil
}

func parseAlbumPage(browseID string, body []byte) (*AlbumPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &AlbumPage{ID: browseID}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer":
			if page.Title == "" {
				page.Title = runsText(m, "title", "runs")
			}
			if page.Description == "" {
				page.Description = runsText(m, "description", "runs")
			}
			if page.ThumbnailURL == "" {
				page.ThumbnailURL = lastThumb(m, "thumbnail", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails")
			}
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				page.Songs = append(page.Songs, *s)
			}
		}
	})
	return page, nil
}

func parseArtistPage(browseID string, body []byte) (*ArtistPage, error) {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return nil, err
	}
	page := &ArtistPage{ID: browseID}
	walkRenderers(root, func(kind string, m map[string]any) {
		switch kind {
		case "musicImmersiveHeaderRenderer":
			page.Name = runsText(m, "title", "runs")
			page.Description = runsText(m, "description", "runs")
			page.ThumbnailURL = lastThumb(m, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails")
		case "musicResponsiveListItemRenderer":
			if s := parseResponsiveSong(m); s != nil {
				page.Songs = append(page.Songs, *s)
			}
		case "musicTwoRowItemRenderer":
			bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
			if strings.HasPrefix(bid, "MPRE") {
				page.Albums = append(page.Albums, AlbumItem{
					ID:           bid,
					Title:        runsText(m, "title", "runs"),
					ThumbnailURL: lastThumb(m, "thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
				})
			}
		}
	})
	return page, nil
}

func parseLyrics(body []byte) string {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return ""
	}
	var out string
	walkRenderers(root, func(kind string, m map[string]any) {
		if kind == "musicDescriptionShelfRenderer" && out == "" {
			out = runsText(m, "description", "runs")
		}
	})
	return out
}

func findTabBrowseID(body []byte, prefix string) string {
	var root any
	if err := json.Unmarshal(body, &root); err != nil {
		return ""
	}
	var found string
	walkRenderers(root, func(kind string, m map[string]any) {
		if kind == "tabRenderer" && found == "" {
			bid := nestedString(m, "endpoint", "browseEndpoint", "browseId")
			if strings.HasPrefix(bid, prefix) {
				found = bid
			}
		}
	})
	return found
}

func parsePlaylistPanelVideo(m map[string]any) *SongItem {
	vid := nestedString(m, "navigationEndpoint", "watchEndpoint", "videoId")
	if vid == "" {
		return nil
	}
	title := runsText(m, "title", "runs")
	durText := runsText(m, "lengthText", "runs")
	var artists []Info
	if runs := nestedSlice(m, "shortBylineText", "runs"); len(runs) > 0 {
		for _, r := range runs {
			rm, ok := r.(map[string]any)
			if !ok {
				continue
			}
			txt := getString(rm, "text")
			if txt == "" || txt == " • " || txt == ", " || txt == " & " {
				continue
			}
			id := nestedString(rm, "navigationEndpoint", "browseEndpoint", "browseId")
			artists = append(artists, Info{Name: txt, ID: id})
			if len(artists) == 1 && id == "" {
				break
			}
		}
	}
	return &SongItem{
		ID:           vid,
		Title:        title,
		Artists:      artists,
		DurationText: durText,
		DurationMs:   parseDurationText(durText),
		ThumbnailURL: lastThumb(m, "thumbnail", "thumbnails"),
	}
}

func parseResponsiveSong(m map[string]any) *SongItem {
	vid := nestedString(m, "overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint", "videoId")
	if vid == "" {
		vid = nestedString(m, "navigationEndpoint", "watchEndpoint", "videoId")
	}
	flex := nestedSlice(m, "flexColumns")
	if len(flex) == 0 {
		return nil
	}
	titleRuns := flexRuns(flex[0])
	if vid == "" {
		for _, r := range titleRuns {
			if rm, ok := r.(map[string]any); ok {
				vid = nestedString(rm, "navigationEndpoint", "watchEndpoint", "videoId")
				if vid != "" {
					break
				}
			}
		}
	}
	if vid == "" {
		return nil
	}
	title := runsListText(titleRuns)
	var artists []Info
	var durText string
	if len(flex) > 1 {
		for _, r := range flexRuns(flex[1]) {
			rm, ok := r.(map[string]any)
			if !ok {
				continue
			}
			txt := getString(rm, "text")
			if txt == "" || txt == " • " || txt == ", " || txt == " & " {
				continue
			}
			if isDurationText(txt) {
				durText = txt
				continue
			}
			bid := nestedString(rm, "navigationEndpoint", "browseEndpoint", "browseId")
			if strings.HasPrefix(bid, "UC") || (bid == "" && len(artists) == 0) {
				artists = append(artists, Info{Name: txt, ID: bid})
			}
		}
	}
	if fixed := nestedSlice(m, "fixedColumns"); len(fixed) > 0 {
		if dt := runsListText(flexRuns(fixed[0])); isDurationText(dt) {
			durText = dt
		}
	}
	return &SongItem{
		ID:           vid,
		Title:        title,
		Artists:      artists,
		DurationText: durText,
		DurationMs:   parseDurationText(durText),
		ThumbnailURL: lastThumb(m, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
	}
}

func parseResponsiveAlbum(m map[string]any) *AlbumItem {
	bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
	if !strings.HasPrefix(bid, "MPRE") {
		return nil
	}
	flex := nestedSlice(m, "flexColumns")
	if len(flex) == 0 {
		return nil
	}
	return &AlbumItem{
		ID:           bid,
		Title:        runsListText(flexRuns(flex[0])),
		ThumbnailURL: lastThumb(m, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
	}
}

func parseResponsiveArtist(m map[string]any) *ArtistItem {
	bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
	if !strings.HasPrefix(bid, "UC") {
		return nil
	}
	flex := nestedSlice(m, "flexColumns")
	if len(flex) == 0 {
		return nil
	}
	return &ArtistItem{
		ID:           bid,
		Name:         runsListText(flexRuns(flex[0])),
		ThumbnailURL: lastThumb(m, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
	}
}

func parseResponsivePlaylist(m map[string]any) *PlaylistItem {
	bid := nestedString(m, "navigationEndpoint", "browseEndpoint", "browseId")
	if !strings.HasPrefix(bid, "VL") && !strings.HasPrefix(bid, "PL") {
		return nil
	}
	flex := nestedSlice(m, "flexColumns")
	if len(flex) == 0 {
		return nil
	}
	return &PlaylistItem{
		ID:           bid,
		Title:        runsListText(flexRuns(flex[0])),
		ThumbnailURL: lastThumb(m, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
	}
}

func walkRenderers(v any, fn func(kind string, m map[string]any)) {
	switch x := v.(type) {
	case map[string]any:
		for k, val := range x {
			if m, ok := val.(map[string]any); ok {
				fn(k, m)
			}
			walkRenderers(val, fn)
		}
	case []any:
		for _, item := range x {
			walkRenderers(item, fn)
		}
	}
}

func flexRuns(col any) []any {
	cm, ok := col.(map[string]any)
	if !ok {
		return nil
	}
	return nestedSlice(cm, "musicResponsiveListItemFlexColumnRenderer", "text", "runs")
}

func runsListText(runs []any) string {
	var b strings.Builder
	for _, r := range runs {
		if rm, ok := r.(map[string]any); ok {
			b.WriteString(getString(rm, "text"))
		}
	}
	return b.String()
}

func runsText(m map[string]any, path ...string) string {
	return runsListText(nestedSlice(m, path...))
}

func getString(m map[string]any, key string) string {
	v, _ := m[key].(string)
	return v
}

func nestedAny(m map[string]any, path ...string) any {
	var cur any = m
	for _, p := range path {
		cm, ok := cur.(map[string]any)
		if !ok {
			return nil
		}
		cur = cm[p]
	}
	return cur
}

func nestedString(m map[string]any, path ...string) string {
	v, _ := nestedAny(m, path...).(string)
	return v
}

func nestedFloat(m map[string]any, path ...string) (float64, bool) {
	v, ok := nestedAny(m, path...).(float64)
	return v, ok
}

func nestedSlice(m map[string]any, path ...string) []any {
	v, _ := nestedAny(m, path...).([]any)
	return v
}

func lastThumb(m map[string]any, path ...string) string {
	thumbs := nestedSlice(m, path...)
	if len(thumbs) == 0 {
		return ""
	}
	last, ok := thumbs[len(thumbs)-1].(map[string]any)
	if !ok {
		return ""
	}
	return getString(last, "url")
}

func isDurationText(s string) bool {
	if s == "" || !strings.Contains(s, ":") {
		return false
	}
	for _, ch := range s {
		if ch != ':' && (ch < '0' || ch > '9') {
			return false
		}
	}
	return true
}

func parseDurationText(s string) int64 {
	if !isDurationText(s) {
		return 0
	}
	parts := strings.Split(s, ":")
	var total int64
	for _, p := range parts {
		n, err := strconv.ParseInt(p, 10, 64)
		if err != nil {
			return 0
		}
		total = total*60 + n
	}
	return total * 1000
}
