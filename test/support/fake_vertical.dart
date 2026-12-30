import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/data/vertical/vertical_source.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/features/vertical/vertical_screen.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/video_source.dart';

import 'scripted_player.dart';

/// Upright videos without a network. Every topic and channel has [pages] pages
/// of five.
class FakeVertical implements VerticalSource {
  int pages = 3;
  bool offline = false;

  /// Videos with comments.
  bool hasComments = true;
  final List<String> asked = <String>[];
  final List<ScriptedPlayer> players = <ScriptedPlayer>[];
  final UprightSource shapes = UprightSource();

  List<Override> get overrides => <Override>[
    verticalSourceProvider.overrideWithValue(this),
    verticalSourcesProvider.overrideWithValue(manager),
    verticalPlayerProvider.overrideWithValue(player),
  ];

  SourceManager manager() => SourceManager(sources: <VideoSource>[shapes], probeUrls: false);

  PlaybackController player(SourceManager _) {
    final WaitingPlayer made = WaitingPlayer();
    players.add(made);
    return made;
  }

  Page<Video> _page(String name, String? token, {String channel = ''}) {
    if (offline) throw Exception('no network');
    asked.add('$name ${token ?? ''}'.trim());
    final int page = int.parse(token ?? '0');
    return Page<Video>(
      items: <Video>[
        for (int i = 0; i < 5; i++)
          Video(id: '$name-$page-$i', title: 'An upright video of $name with a long title, number $page $i', channelId: channel, channelTitle: ''),
      ],
      nextPageToken: page + 1 < pages ? '${page + 1}' : null,
    );
  }

  @override
  Future<Page<Video>> verticalSearch(String text, {required String regionCode, String? pageToken}) async => _page(text, pageToken);

  @override
  Future<Page<Video>> verticalOfChannel(String channelId, {String? pageToken}) async => _page(channelId, pageToken, channel: channelId);

  @override
  Future<Page<Comment>> comments(String videoId, {String? pageToken}) async {
    if (!hasComments) throw Exception('comments are off');
    return Page<Comment>(
      items: <Comment>[
        for (int i = 0; i < 3; i++)
          Comment(id: '$i', text: 'Comment ${pageToken ?? 'first'} $i', author: '@somebody$i', likes: i * 1200, publishedAt: DateTime(2026, 5)),
      ],
      nextPageToken: pageToken == null ? 'second' : null,
    );
  }
}

/// Holds a video loaded with `play: false` paused, as the real player does.
class WaitingPlayer extends ScriptedPlayer {
  @override
  Future<void> load(String videoId, {bool live = false, bool force = false, Duration startAt = Duration.zero, bool? play}) async {
    await super.load(videoId, live: live, force: force, startAt: startAt, play: play);
    if (play == false && status == PlaybackStatus.playing) status = PlaybackStatus.paused;
    duration = const Duration(seconds: 40);
    notifyListeners();
  }
}

/// Says of every video that it is upright, except for those in [wide].
class UprightSource implements VideoSource {
  final Set<String> wide = <String>{};

  @override
  String get id => 'shapes';

  @override
  String get label => 'Shapes';

  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    final bool isWide = wide.contains(videoId);
    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: 'https://example.invalid/$videoId',
      qualities: <PlaybackQuality>[
        PlaybackQuality(
          id: '1',
          label: '1080p',
          width: isWide ? 1920 : 1080,
          height: isWide ? 1080 : 1920,
          url: 'https://example.invalid/$videoId',
          hasAudio: true,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}
