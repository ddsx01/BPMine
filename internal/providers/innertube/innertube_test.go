package innertube

import "testing"

func TestParseSearchAndNextFixtures(t *testing.T) {
	searchJSON := []byte(`{
		"contents": {
			"tabbedSearchResultsRenderer": {
				"tabs": [{
					"tabRenderer": {
						"content": {
							"sectionListRenderer": {
								"contents": [{
									"musicShelfRenderer": {
										"contents": [{
											"musicResponsiveListItemRenderer": {
												"flexColumns": [
													{"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Track A", "navigationEndpoint": {"watchEndpoint": {"videoId": "vid123"}}}]}}},
													{"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Artist A", "navigationEndpoint": {"browseEndpoint": {"browseId": "UC123"}}}, {"text": " • "}, {"text": "3:45"}]}}}
												]
											}
										}]
									}
								}]
							}
						}
					}
				}]
			}
		}
	}`)

	res, err := parseSearch(searchJSON)
	if err != nil {
		t.Fatalf("parseSearch: %v", err)
	}
	if len(res.Songs) != 1 || res.Songs[0].ID != "vid123" || res.Songs[0].Title != "Track A" || res.Songs[0].DurationMs != 225000 {
		t.Fatalf("unexpected search result: %+v", res.Songs)
	}
}

func TestNormalizedLoudnessDb(t *testing.T) {
	v := -5.0
	p := &PlayerResponse{}
	p.PlayerConfig.AudioConfig.LoudnessDb = &v
	got := p.NormalizedLoudnessDb()
	if got == nil || *got != 2.0 {
		t.Fatalf("expected 2.0, got %v", got)
	}
}
