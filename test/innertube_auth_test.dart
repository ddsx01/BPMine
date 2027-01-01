import 'package:bpmine/data/innertube/auth_config.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/stream/webview_ejs_solver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseCookieHeader extracts SAPISID and builds SAPISIDHASH', () {
    final auth = AuthConfig.parseCookieHeader('VISITOR_INFO1_LIVE=abc; SAPISID=my_secret_sid; SID=123');
    expect(auth.hasAuth, isTrue);
    expect(auth.sapisid, 'my_secret_sid');

    final header = auth.authorizationHeader(
      'https://music.youtube.com',
      now: DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
    );
    expect(header, startsWith('SAPISIDHASH 1700000000_'));
    expect(header.length, greaterThan('SAPISIDHASH 1700000000_'.length + 10));
  });

  test('parseNetscapeCookies parses youtube domains and skips comments', () {
    const sample = '''
# Netscape HTTP Cookie File
.example.com\tTRUE\t/\tTRUE\t0\tOTHER\tignore
#HttpOnly_.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tsid_val
.youtube.com\tTRUE\t/\tTRUE\t0\t__Secure-3PAPISID\tfallback_sid
''';
    final auth = AuthConfig.parseNetscapeCookies(sample);
    expect(auth.sapisid, 'fallback_sid');
    expect(auth.cookieHeader, contains('SID=sid_val'));
    expect(auth.cookieHeader, isNot(contains('OTHER=ignore')));
  });

  test('extractPlayerHash handles escaped and unescaped iframe_api URLs', () {
    expect(
      WebViewEjsSolver.extractPlayerHash(r'var scriptUrl = "https:\/\/www.youtube.com\/s\/player\/e03ac44d\/www-widgetapi.vflset\/www-widgetapi.js";'),
      'e03ac44d',
    );
    expect(
      WebViewEjsSolver.extractPlayerHash('https://www.youtube.com/s/player/abcdef12/base.js'),
      'abcdef12',
    );
  });

  test('parseUpNextSongs extracts playlistPanelVideoRenderer entries', () {
    final sample = {
      'contents': {
        'tabs': [
          {
            'playlistPanelVideoRenderer': {
              'videoId': 'abc123',
              'title': {
                'runs': [
                  {'text': 'Nightfall'}
                ]
              },
              'shortBylineText': {
                'runs': [
                  {
                    'text': 'Kavinsky',
                    'navigationEndpoint': {
                      'browseEndpoint': {
                        'browseEndpointContextSupportedConfigs': {
                          'browseEndpointContextMusicConfig': {
                            'pageType': 'MUSIC_PAGE_TYPE_ARTIST'
                          }
                        }
                      }
                    }
                  }
                ]
              },
              'lengthText': {
                'runs': [
                  {'text': '3:25'}
                ]
              },
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://example.com/thumb.jpg'}
                ]
              }
            }
          }
        ]
      }
    };
    final tracks = InnertubeClient.parseUpNextSongs(sample);
    expect(tracks.length, 1);
    expect(tracks.first.id, 'abc123');
    expect(tracks.first.title, 'Nightfall');
    expect(tracks.first.artists, 'Kavinsky');
    expect(tracks.first.durationMs, 205000);
    expect(tracks.first.thumbnailUrl, 'https://example.com/thumb.jpg');
  });

  test('parseSearchPage extracts songs and nextContinuationData token', () {
    final sample = {
      'contents': {
        'musicShelfRenderer': {
          'contents': [
            {
              'musicResponsiveListItemRenderer': {
                'playlistItemData': {'videoId': 'vid1'},
                'flexColumns': [
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {'text': 'Solaris'}
                        ]
                      }
                    }
                  },
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {'text': 'Artist A'},
                          {'text': ' • '},
                          {'text': '2:45'},
                        ]
                      }
                    }
                  }
                ],
              }
            }
          ],
          'continuations': [
            {
              'reloadContinuationData': {'continuation': 'should_be_ignored'},
            },
            {
              'nextContinuationData': {'continuation': 'token_page_2'},
            }
          ]
        }
      }
    };
    final page = InnertubeClient.parseSearchPage(sample);
    expect(page.items.length, 1);
    expect(page.items.first.id, 'vid1');
    expect(page.items.first.title, 'Solaris');
    expect(page.continuation, 'token_page_2');
    expect(page.hasMore, isTrue);
  });

  test('extractContinuation handles continuationCommand and ignores reloadContinuationData', () {
    expect(
      InnertubeClient.extractContinuation({
        'reloadContinuationData': {'continuation': 'reload_only'},
      }),
      isNull,
    );
    expect(
      InnertubeClient.extractContinuation({
        'continuationItemRenderer': {
          'continuationEndpoint': {
            'continuationCommand': {'token': 'cmd_token_123'},
          }
        }
      }),
      'cmd_token_123',
    );
    expect(
      InnertubeClient.extractContinuation({
        'nextRadioContinuationData': {'continuation': 'radio_token_456'},
      }),
      'radio_token_456',
    );
  });

  test('parseSearchEntities extracts artist, album, and playlist browse entries', () {
    final sample = {
      'contents': [
        {
          'musicResponsiveListItemRenderer': {
            'navigationEndpoint': {
              'browseEndpoint': {'browseId': 'UC12345'},
            },
            'flexColumns': [
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': 'Daft Punk'}
                    ]
                  }
                }
              },
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': 'Artist'},
                      {'text': ' • 15M monthly audience'},
                    ]
                  }
                }
              },
            ],
            'thumbnail': {
              'musicThumbnailRenderer': {
                'thumbnail': {
                  'thumbnails': [
                    {'url': 'https://example.com/artist.jpg'}
                  ]
                }
              }
            }
          }
        }
      ]
    };
    final items = InnertubeClient.parseSearchEntities(sample, BrowseEntityKind.artist);
    expect(items.length, 1);
    expect(items.first.browseId, 'UC12345');
    expect(items.first.title, 'Daft Punk');
    expect(items.first.subtitle, 'Artist • 15M monthly audience');
    expect(items.first.thumbnailUrl, 'https://example.com/artist.jpg');
    expect(items.first.kind, BrowseEntityKind.artist);
  });

  test('parseSearchSuggestions extracts deduplicated query suggestions', () {
    final sample = {
      'contents': [
        {
          'searchSuggestionsSectionRenderer': {
            'contents': [
              {
                'searchSuggestionRenderer': {
                  'navigationEndpoint': {
                    'searchEndpoint': {'query': 'synthwave mix'}
                  }
                }
              },
              {
                'searchSuggestionRenderer': {
                  'suggestion': {
                    'runs': [
                      {'text': 'Synthwave '},
                      {'text': 'Mix'},
                    ]
                  }
                }
              },
              {
                'searchSuggestionRenderer': {
                  'suggestion': {
                    'runs': [
                      {'text': 'synthwave 80s'},
                    ]
                  }
                }
              }
            ]
          }
        }
      ]
    };
    final suggestions = InnertubeClient.parseSearchSuggestions(sample);
    expect(suggestions, ['synthwave mix', 'synthwave 80s']);
  });

  test('parseBrowseTracks applies header fallback artist and thumbnail', () {
    final sample = {
      'header': {
        'musicResponsiveHeaderRenderer': {
          'straplineTextOne': {
            'runs': [
              {'text': 'Kavinsky'}
            ]
          },
          'thumbnail': {
            'musicThumbnailRenderer': {
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://example.com/album.jpg'}
                ]
              }
            }
          }
        }
      },
      'contents': [
        {
          'musicResponsiveListItemRenderer': {
            'playlistItemData': {'videoId': 'trk1'},
            'flexColumns': [
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': 'Nightcall'}
                    ]
                  }
                }
              },
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': '4:18'}
                    ]
                  }
                }
              }
            ]
          }
        }
      ]
    };
    final page = InnertubeClient.parseBrowseTracks(sample);
    expect(page.items.length, 1);
    expect(page.items.first.id, 'trk1');
    expect(page.items.first.artists, 'Kavinsky');
    expect(page.items.first.thumbnailUrl, 'https://example.com/album.jpg');
    expect(page.items.first.durationMs, 258000);
  });

  test('parseArtistProfile extracts header, songs, albums, and related artists', () {
    final sample = {
      'header': {
        'musicImmersiveHeaderRenderer': {
          'title': {
            'runs': [
              {'text': 'Daft Punk'}
            ]
          },
          'monthlyListenerCount': {
            'runs': [
              {'text': '22M monthly listeners'}
            ]
          },
          'description': {
            'runs': [
              {'text': 'French electronic music duo.'}
            ]
          },
          'thumbnail': {
            'musicThumbnailRenderer': {
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://example.com/daft.jpg'}
                ]
              }
            }
          }
        }
      },
      'contents': {
        'musicShelfRenderer': {
          'bottomEndpoint': {
            'browseEndpoint': {'browseId': 'VLOLAK5uy_songs'},
          },
          'contents': [
            {
              'musicResponsiveListItemRenderer': {
                'playlistItemData': {'videoId': 'v1'},
                'flexColumns': [
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {'text': 'Around the World'}
                        ]
                      }
                    }
                  },
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {
                            'text': 'Daft Punk',
                            'navigationEndpoint': {
                              'browseEndpoint': {
                                'browseId': 'UC_daft',
                                'browseEndpointContextSupportedConfigs': {
                                  'browseEndpointContextMusicConfig': {
                                    'pageType': 'MUSIC_PAGE_TYPE_ARTIST'
                                  }
                                }
                              }
                            }
                          },
                          {'text': ' • 7:09'},
                        ]
                      }
                    }
                  }
                ],
              }
            }
          ],
        },
        'carousel': [
          {
            'musicTwoRowItemRenderer': {
              'navigationEndpoint': {
                'browseEndpoint': {
                  'browseId': 'MPREb_discovery',
                  'browseEndpointContextSupportedConfigs': {
                    'browseEndpointContextMusicConfig': {
                      'pageType': 'MUSIC_PAGE_TYPE_ALBUM'
                    }
                  }
                }
              },
              'title': {
                'runs': [
                  {'text': 'Discovery'}
                ]
              },
              'subtitle': {
                'runs': [
                  {'text': 'Album • 2001'}
                ]
              },
              'thumbnailRenderer': {
                'musicThumbnailRenderer': {
                  'thumbnail': {
                    'thumbnails': [
                      {'url': 'https://example.com/discovery.jpg'}
                    ]
                  }
                }
              }
            }
          },
          {
            'musicTwoRowItemRenderer': {
              'navigationEndpoint': {
                'browseEndpoint': {
                  'browseId': 'UC_justice',
                  'browseEndpointContextSupportedConfigs': {
                    'browseEndpointContextMusicConfig': {
                      'pageType': 'MUSIC_PAGE_TYPE_ARTIST'
                    }
                  }
                }
              },
              'title': {
                'runs': [
                  {'text': 'Justice'}
                ]
              },
              'subtitle': {
                'runs': [
                  {'text': 'Artist'}
                ]
              },
            }
          },
          {
            'musicTwoRowItemRenderer': {
              'navigationEndpoint': {
                'browseEndpoint': {
                  'browseId': 'UC_daft',
                }
              },
              'title': {
                'runs': [
                  {'text': 'Daft Punk'}
                ]
              },
            }
          }
        ]
      }
    };

    final profile = InnertubeClient.parseArtistProfile(sample, browseId: 'UC_daft');
    expect(profile.name, 'Daft Punk');
    expect(profile.subtitle, '22M monthly listeners');
    expect(profile.description, 'French electronic music duo.');
    expect(profile.thumbnailUrl, 'https://example.com/daft.jpg');
    expect(profile.songsBrowseId, 'VLOLAK5uy_songs');
    expect(profile.topSongs.length, 1);
    expect(profile.topSongs.first.artistId, 'UC_daft');
    expect(profile.albums.length, 1);
    expect(profile.albums.first.browseId, 'MPREb_discovery');
    expect(profile.relatedArtists.length, 1);
    expect(profile.relatedArtists.first.browseId, 'UC_justice');
  });
}
