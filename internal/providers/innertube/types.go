package innertube

import (
	"fmt"
	"strings"
)

const (
	DefaultAPIKey      = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
	DefaultVisitorData = "CgtsZG1ySnZiQWtSbyiMjuGSBg%3D%3D"

	DesktopUserAgent      = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
	IOSUserAgent          = "com.google.ios.youtube/20.03.02 (iPhone16,2; U; CPU iOS 18_2_1 like Mac OS X;)"
	AndroidMusicUserAgent = "com.google.android.apps.youtube.music/7.27.52 (Linux; U; Android 11) gzip"
	AndroidVRUserAgent    = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
	TVUserAgent           = "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version"
)

// ClientContext describes a YouTube Innertube client profile.
type ClientContext struct {
	ClientID          int
	ClientName        string
	ClientVersion     string
	Platform          string
	HL                string
	GL                string
	VisitorData       string
	UserAgent         string
	Referer           string
	DeviceMake        string
	DeviceModel       string
	OSName            string
	OSVersion         string
	AndroidSDKVersion int
	AcceptHeader      string
	APIKey            string
	Music             bool
}

func (c ClientContext) withVisitor(v string) ClientContext {
	if v != "" {
		c.VisitorData = v
	}
	if c.VisitorData == "" {
		c.VisitorData = DefaultVisitorData
	}
	if c.HL == "" {
		c.HL = "en"
	}
	if c.GL == "" {
		c.GL = "US"
	}
	return c
}

func (c ClientContext) bodyMap() map[string]any {
	client := map[string]any{
		"clientName":    c.ClientName,
		"clientVersion": c.ClientVersion,
		"hl":            c.HL,
		"gl":            c.GL,
		"visitorData":   c.VisitorData,
		"timeZone":      "UTC",
		"utcOffsetMinutes": 0,
	}
	if c.Platform != "" {
		client["platform"] = c.Platform
	}
	if c.UserAgent != "" {
		client["userAgent"] = c.UserAgent
	}
	if c.DeviceMake != "" {
		client["deviceMake"] = c.DeviceMake
	}
	if c.DeviceModel != "" {
		client["deviceModel"] = c.DeviceModel
	}
	if c.OSName != "" {
		client["osName"] = c.OSName
	}
	if c.OSVersion != "" {
		client["osVersion"] = c.OSVersion
	}
	if c.AndroidSDKVersion > 0 {
		client["androidSdkVersion"] = c.AndroidSDKVersion
	}
	if c.AcceptHeader != "" {
		client["acceptHeader"] = c.AcceptHeader
	}
	return map[string]any{
		"client": client,
		"user":   map[string]any{"lockedSafetyMode": false},
	}
}

func (c ClientContext) idString() string {
	return fmt.Sprintf("%d", c.ClientID)
}

func ContextWebRemix() ClientContext {
	return ClientContext{
		ClientID:      67,
		ClientName:    "WEB_REMIX",
		ClientVersion: "1.20261213.16.00",
		Platform:      "DESKTOP",
		HL:            "en",
		GL:            "US",
		VisitorData:   DefaultVisitorData,
		UserAgent:     DesktopUserAgent,
		Referer:       "https://music.youtube.com/",
		APIKey:        DefaultAPIKey,
		Music:         true,
	}
}

func ContextWebCreator() ClientContext {
	return ClientContext{
		ClientID:      62,
		ClientName:    "WEB_CREATOR",
		ClientVersion: "1.20250923.00.00",
		Platform:      "DESKTOP",
		HL:            "en",
		GL:            "US",
		VisitorData:   DefaultVisitorData,
		UserAgent:     DesktopUserAgent,
		Referer:       "https://www.youtube.com/",
		APIKey:        DefaultAPIKey,
		Music:         false,
	}
}

func ContextIOS() ClientContext {
	return ClientContext{
		ClientID:      5,
		ClientName:    "IOS",
		ClientVersion: "20.03.02",
		HL:            "en",
		GL:            "US",
		VisitorData:   DefaultVisitorData,
		DeviceMake:    "Apple",
		DeviceModel:   "iPhone16,2",
		OSName:        "iPhone",
		OSVersion:     "18.2.1.22C161",
		AcceptHeader:  "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
		UserAgent:     IOSUserAgent,
		APIKey:        "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
		Music:         false,
	}
}

func ContextAndroidVR() ClientContext {
	return ClientContext{
		ClientID:          28,
		ClientName:        "ANDROID_VR",
		ClientVersion:     "1.60.19",
		Platform:          "MOBILE",
		HL:                "en",
		GL:                "US",
		VisitorData:       DefaultVisitorData,
		DeviceMake:        "Oculus",
		DeviceModel:       "Quest 3",
		OSName:            "Android",
		OSVersion:         "12L",
		AndroidSDKVersion: 32,
		UserAgent:         AndroidVRUserAgent,
		APIKey:            DefaultAPIKey,
		Music:             false,
	}
}

func ContextAndroidMusic() ClientContext {
	return ClientContext{
		ClientID:          21,
		ClientName:        "ANDROID_MUSIC",
		ClientVersion:     "7.27.52",
		Platform:          "MOBILE",
		HL:                "en",
		GL:                "US",
		VisitorData:       DefaultVisitorData,
		OSVersion:         "11",
		AndroidSDKVersion: 30,
		UserAgent:         AndroidMusicUserAgent,
		APIKey:            "AIzaSyAOghZGza2MQSZkY_zfZ370N-PUdXEo8AI",
		Music:             true,
	}
}

func ContextTV() ClientContext {
	return ClientContext{
		ClientID:      7,
		ClientName:    "TVHTML5",
		ClientVersion: "7.20241201.18.00",
		Platform:      "TV",
		HL:            "en",
		GL:            "US",
		VisitorData:   DefaultVisitorData,
		UserAgent:     TVUserAgent,
		Referer:       "https://www.youtube.com/",
		APIKey:        DefaultAPIKey,
		Music:         false,
	}
}

// SearchFilter matches ViTune's Innertube search filter params.
type SearchFilter string

const (
	FilterSong              SearchFilter = "EgWKAQIIAWoOEAMQBBAJEAoQBRAQEBU%3D"
	FilterVideo             SearchFilter = "EgWKAQIQAWoOEAMQBBAJEAoQBRAQEBU%3D"
	FilterAlbum             SearchFilter = "EgWKAQIYAWoOEAMQBBAJEAoQBRAQEBU%3D"
	FilterArtist            SearchFilter = "EgWKAQIgAWoOEAMQBBAJEAoQBRAQEBU%3D"
	FilterCommunityPlaylist SearchFilter = "EgeKAQQoAEABag4QAxAEEAkQChAFEBAQFQ%3D%3D"
)

// Domain models returned by Innertube parsers.
type Info struct {
	Name       string
	ID         string // videoId or browseId
	PlaylistID string
}

type SongItem struct {
	ID           string
	Title        string
	Artists      []Info
	Album        *Info
	DurationText string
	DurationMs   int64
	ThumbnailURL string
	Explicit     bool
}

func (s SongItem) ArtistsText() string {
	var names []string
	for _, a := range s.Artists {
		if a.Name != "" {
			names = append(names, a.Name)
		}
	}
	return strings.Join(names, ", ")
}

type AlbumItem struct {
	ID           string
	Title        string
	Authors      []Info
	Year         string
	ThumbnailURL string
}

type ArtistItem struct {
	ID              string
	Name            string
	SubscribersText string
	ThumbnailURL    string
}

type PlaylistItem struct {
	ID           string
	Title        string
	Author       string
	SongCount    int
	ThumbnailURL string
}

type MoodItem struct {
	Title       string
	StripeColor uint32
	BrowseID    string
	Params      string
}

type SearchResult struct {
	Songs        []SongItem
	Albums       []AlbumItem
	Artists      []ArtistItem
	Playlists    []PlaylistItem
	Continuation string
}

type NextPage struct {
	Songs        []SongItem
	PlaylistID   string
	Params       string
	Continuation string
}

type RelatedPage struct {
	Songs     []SongItem
	Albums    []AlbumItem
	Artists   []ArtistItem
	Playlists []PlaylistItem
}

type DiscoverPage struct {
	NewReleaseAlbums []AlbumItem
	Moods            []MoodItem
	TrendingSongs    []SongItem
}

type AlbumPage struct {
	ID           string
	Title        string
	Description  string
	Authors      []Info
	Year         string
	ThumbnailURL string
	Songs        []SongItem
}

type ArtistPage struct {
	ID              string
	Name            string
	Description     string
	ThumbnailURL    string
	SubscribersText string
	Songs           []SongItem
	Albums          []AlbumItem
	Singles         []AlbumItem
}

type PlaylistPage struct {
	ID           string
	Title        string
	Description  string
	Author       string
	ThumbnailURL string
	Songs        []SongItem
	Continuation string
}

type AdaptiveFormat struct {
	ITag            int    `json:"itag"`
	URL             string `json:"url"`
	SignatureCipher string `json:"signatureCipher"`
	Cipher          string `json:"cipher"`
	MimeType        string `json:"mimeType"`
	Bitrate         int    `json:"bitrate"`
	AverageBitrate  int    `json:"averageBitrate"`
	ContentLength   string `json:"contentLength"`
	LastModified    string `json:"lastModified"`
	ApproxDuration  string `json:"approxDurationMs"`
	AudioQuality    string `json:"audioQuality"`
	LoudnessDb      *float64 `json:"loudnessDb"`
}

type PlayerResponse struct {
	PlayabilityStatus struct {
		Status string `json:"status"`
		Reason string `json:"reason"`
	} `json:"playabilityStatus"`
	VideoDetails struct {
		VideoID       string `json:"videoId"`
		Title         string `json:"title"`
		Author        string `json:"author"`
		LengthSeconds string `json:"lengthSeconds"`
	} `json:"videoDetails"`
	StreamingData struct {
		ExpiresInSeconds string           `json:"expiresInSeconds"`
		Formats          []AdaptiveFormat `json:"formats"`
		AdaptiveFormats  []AdaptiveFormat `json:"adaptiveFormats"`
	} `json:"streamingData"`
	PlayerConfig struct {
		AudioConfig struct {
			LoudnessDb           *float64 `json:"loudnessDb"`
			PerceptualLoudnessDb *float64 `json:"perceptualLoudnessDb"`
		} `json:"audioConfig"`
	} `json:"playerConfig"`
	ClientContext ClientContext `json:"-"`
}

// NormalizedLoudnessDb mirrors ViTune's PlayerService calculation.
func (p *PlayerResponse) NormalizedLoudnessDb() *float64 {
	if p == nil {
		return nil
	}
	ac := p.PlayerConfig.AudioConfig
	if ac.LoudnessDb != nil {
		v := *ac.LoudnessDb + 7
		return &v
	}
	if ac.PerceptualLoudnessDb != nil {
		v := *ac.PerceptualLoudnessDb + 14
		return &v
	}
	return nil
}
