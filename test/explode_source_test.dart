import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http_parser/http_parser.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sources/explode_source.dart';

/// The answers of YouTube are made up: nothing here uses the network.
void main() {
  final StreamManifest manifest = StreamManifest(<StreamInfo>[
    MuxedStreamInfo(
      VideoId('dQw4w9WgXcQ'), 18, Uri.parse('https://example.invalid/18'), StreamContainer.mp4, const FileSize(10),
      const Bitrate(10), 'mp4a.40.2', 'avc1.42001E', '360p', VideoQuality.medium360, const VideoResolution(640, 360),
      const Framerate(30), MediaType('video', 'mp4'), //
    ),
  ]);
  String name(YoutubeApiClient client) => client.payload['context']['client']['clientName'] as String;

  test('does not leave the choice of the client to the package', () {
    expect(kYoutubeClients.map(name), <String>['VISIONOS', 'ANDROID']);
  });

  test('the next client is asked when one gets no streams', () async {
    final List<String> asked = <String>[];
    final PlaybackSourceResult result = await ExplodeSource(
      load: (_, _, _, YoutubeApiClient client) async {
        asked.add(name(client));
        return asked.length == 1 ? throw YoutubeExplodeException('returned 403') : manifest;
      },
    ).resolve('dQw4w9WgXcQ');
    expect(asked, <String>['VISIONOS', 'ANDROID']);
    expect(result.videoUrl, 'https://example.invalid/18');
  });

  test('the first failure is told, not that of the way out', () async {
    int calls = 0;
    final ExplodeSource source = ExplodeSource(
      load: (_, _, _, _) async => throw (calls++ == 0 ? YoutubeExplodeException('returned 403') : ArgumentError('No host specified in URI')),
    );
    await expectLater(
      source.resolve('dQw4w9WgXcQ'),
      throwsA(isA<PlaybackSourceException>().having((PlaybackSourceException e) => e.message, 'message', contains('403'))),
    );
  });

  test('the best stream of a broadcast is taken, without its subtitles', () {
    const String playlist = '#EXTM3U\n#EXT-X-MEDIA:URI="https://example.invalid/vtt",TYPE=SUBTITLES,GROUP-ID="vtt"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=100,SUBTITLES="vtt"\nhttps://example.invalid/small\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900,SUBTITLES="vtt"\nhttps://example.invalid/large\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=950\nfile:///c:/secret\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=500\nhttps://example.invalid/middle\n';
    expect(bestVariant(playlist), 'https://example.invalid/large');
    expect(bestVariant(playlist.replaceAll('SUBTITLES="vtt"', 'AUDIO="a"')), isNull);
    expect(bestVariant('#EXTM3U'), isNull);
  });

  test('a broadcast plays from its playlist, though the package cannot read it', () async {
    ExplodeSource answering(String url) => ExplodeSource(
      load: (_, PlayerAnswers http, _, _) async {
        http.remember('{"streamingData":{"hlsManifestUrl":"$url"}}');
        throw TypeError();
      },
    );
    final PlaybackSourceResult result = await answering('https://example.invalid/live.m3u8').resolve('dQw4w9WgXcQ', live: true);
    expect((result.videoUrl, result.isLive, result.isHls), ('https://example.invalid/live.m3u8', true, true));
    await expectLater(answering('file:///c:/secret').resolve('dQw4w9WgXcQ', live: true), throwsA(isA<PlaybackSourceException>()));
  });
}
