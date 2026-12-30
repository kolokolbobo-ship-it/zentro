import 'package:zentro/data/youtube_account/browser_session.dart';
import 'package:zentro/data/youtube_account/youtube_session.dart';

/// Stands in for the signed-in browser view, so that the way from YouTube's
/// answers into Zentro can be checked without anybody's account. It proves
/// nothing about youtube.com: integration_test/youtube_session_test.dart asks
/// the real one.
class FakeYouTube implements YouTubeSession {
  FakeYouTube({this.available = true});

  @override
  bool available;

  /// What the person does on Google's page: true signs in.
  bool signsIn = true;
  bool signedIn = false;

  /// Thrown by everything that needs the network.
  YouTubeSessionException? failure;

  /// Answers by page id or continuation. What is missing is an empty page.
  final Map<String, Object> pages = <String, Object>{};
  final List<String> asked = <String>[];
  int signOuts = 0;

  /// Runs before each answer, for what happens in the middle.
  void Function(String id)? onBrowse;

  @override
  List<SystemBrowser> browsers = const <SystemBrowser>[];

  /// The one the person chose.
  SystemBrowser? chosen;

  @override
  Future<bool> signIn({required String title, SystemBrowser? browser}) async {
    chosen = browser;
    if (failure != null) throw failure!;
    return signedIn = signsIn;
  }

  @override
  Future<bool> check() async {
    if (failure != null) throw failure!;
    return signedIn;
  }

  @override
  Future<Map<String, dynamic>> browse({String? id, String? continuation, required String language}) async {
    final String what = id ?? continuation!;
    asked.add(what);
    onBrowse?.call(what);
    if (failure != null) throw failure!;
    final Object? page = pages[what];
    if (page is YouTubeSessionException) throw page;
    return <String, dynamic>{
      'responseContext': <String, dynamic>{
        'mainAppWebResponseContext': <String, dynamic>{'loggedOut': !signedIn},
      },
      'contents': ?page,
    };
  }

  @override
  Future<void> rest() async {}

  @override
  Future<void> signOut() async {
    signedIn = false;
    signOuts++;
  }
}

String videoId(int i) => 'vid${'$i'.padLeft(8, '0')}';
String channelId(int i) => 'UC${'$i'.padLeft(22, '0')}';

/// The forms youtube.com uses. [old] is the one before 2025.
Map<String, dynamic> videoItem(int i, {int channel = 1, String? title, bool old = false, String length = '12:34'}) => old
    ? <String, dynamic>{
        'videoRenderer': <String, dynamic>{
          'videoId': videoId(i),
          'title': <String, dynamic>{
            'runs': <dynamic>[
              <String, dynamic>{'text': title ?? 'Video $i'},
            ],
          },
          'ownerText': <String, dynamic>{
            'runs': <dynamic>[
              <String, dynamic>{
                'text': 'Channel $channel',
                'navigationEndpoint': <String, dynamic>{
                  'browseEndpoint': <String, dynamic>{'browseId': channelId(channel)},
                },
              },
            ],
          },
          'lengthText': <String, dynamic>{'simpleText': length},
        },
      }
    : lockup('VIDEO', videoId(i), title ?? 'Video $i', channel: channel, length: length);

Map<String, dynamic> lockup(String type, String id, String title, {int channel = 1, String length = ''}) =>
    <String, dynamic>{
      'lockupViewModel': <String, dynamic>{
        'contentId': id,
        'contentType': 'LOCKUP_CONTENT_TYPE_$type',
        'contentImage': <String, dynamic>{
          'thumbnailViewModel': <String, dynamic>{
            'overlays': <dynamic>[
              <String, dynamic>{
                'thumbnailBadgeViewModel': <String, dynamic>{
                  'text': length,
                  'badgeStyle': 'THUMBNAIL_OVERLAY_BADGE_STYLE_DEFAULT',
                },
              },
            ],
          },
        },
        'metadata': <String, dynamic>{
          'lockupMetadataViewModel': <String, dynamic>{
            'title': <String, dynamic>{'content': title},
            'image': <String, dynamic>{
              'browseEndpoint': <String, dynamic>{'browseId': channelId(channel)},
            },
            'metadata': <String, dynamic>{
              'contentMetadataViewModel': <String, dynamic>{
                'metadataRows': <dynamic>[
                  <String, dynamic>{
                    'metadataParts': <dynamic>[
                      <String, dynamic>{
                        'text': <String, dynamic>{'content': 'Channel $channel'},
                      },
                    ],
                  },
                ],
              },
            },
          },
        },
      },
    };

Map<String, dynamic> channelItem(int i) => <String, dynamic>{
  'channelRenderer': <String, dynamic>{
    'channelId': channelId(i),
    'title': <String, dynamic>{'simpleText': 'Channel $i'},
  },
};

Map<String, dynamic> more(String token) => <String, dynamic>{
  'continuationItemRenderer': <String, dynamic>{
    'continuationEndpoint': <String, dynamic>{
      'continuationCommand': <String, dynamic>{'token': token},
    },
  },
};

Map<String, dynamic> section(String? heading, List<dynamic> items) => <String, dynamic>{
  'itemSectionRenderer': <String, dynamic>{
    'contents': items,
    if (heading != null)
      'header': <String, dynamic>{
        'itemSectionHeaderRenderer': <String, dynamic>{
          'title': <String, dynamic>{
            'runs': <dynamic>[
              <String, dynamic>{'text': heading},
            ],
          },
        },
      },
  },
};

/// An account with a bit of everything.
void fillYouTube(FakeYouTube youtube) => youtube.pages.addAll(<String, Object>{
  'FEwhat_to_watch': <dynamic>[
    for (int i = 100; i < 120; i++) videoItem(i, channel: 5, title: 'Recommended $i'),
    <String, dynamic>{
      'adSlotRenderer': <String, dynamic>{'content': videoItem(999)},
    },
    more('home-2'),
  ],
  'home-2': <dynamic>[for (int i = 115; i < 130; i++) videoItem(i, channel: 6, title: 'Recommended $i', old: true)],
  'FEchannels': <dynamic>[for (int i = 1; i <= 3; i++) channelItem(i)],
  'FEhistory': <dynamic>[
    section('Today', <dynamic>[videoItem(1), videoItem(2)]),
    section('Yesterday', <dynamic>[videoItem(3)]),
    more('history-2'),
  ],
  // The day goes on over the page.
  'history-2': <dynamic>[
    section(null, <dynamic>[videoItem(4, old: true)]),
    section('Dec 1, 2025', <dynamic>[videoItem(1)]),
  ],
  'VLLL': <dynamic>[videoItem(2), videoItem(10, channel: 2), more('likes-2')],
  'likes-2': <dynamic>[videoItem(11, channel: 2)],
  'VLWL': <dynamic>[videoItem(12)],
  'FEplaylist_aggregation': <dynamic>[
    lockup('PLAYLIST', 'PLmine', 'My list'),
    lockup('PLAYLIST', 'LL', 'Liked videos'),
    lockup('PLAYLIST', 'RDmix', 'A mix'),
  ],
  'VLPLmine': <dynamic>[videoItem(20), videoItem(21)],
});
