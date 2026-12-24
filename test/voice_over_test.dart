import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sources/invidious_source.dart';
import 'package:zentro/playback/sources/source_utils.dart';

PlaybackAudioTrack track(String id, {bool original = false, bool descriptive = false, String? language}) =>
    PlaybackAudioTrack(
      id: id,
      label: id,
      url: 'https://x/$id',
      languageCode: language ?? id,
      isDefault: original,
      isOriginal: original,
      isDescriptive: descriptive,
    );

PlaybackSourceResult result(List<PlaybackAudioTrack> tracks) =>
    PlaybackSourceResult(sourceId: 's', sourceLabel: 's', videoUrl: 'https://x/v', audioTracks: tracks);

void main() {
  // The order in which YouTube really gives them: the original comes last.
  final PlaybackSourceResult dubbed = result(<PlaybackAudioTrack>[
    track('ru.2', descriptive: true),
    track('de.3'),
    track('pt-BR.3'),
    track('ru.3'),
    track('zh-Hans.3'),
    track('zh-Hant.3'),
    track('en-US.4', original: true),
  ]);
  String? pick(String language, [PlaybackSourceResult? r]) => (r ?? dubbed).audioTrackFor(language)?.id;

  test('the wanted language, or the original', () {
    expect(pick('original'), 'en-US.4');
    expect(pick('ru'), 'ru.3', reason: 'not the description for the blind');
    expect(pick('pt'), 'pt-BR.3');
    expect(pick('zh-Hant'), 'zh-Hant.3');
    expect(pick('en'), 'en-US.4');
    expect(pick('ja'), 'en-US.4');
    expect(dubbed.isVoiceOver(dubbed.audioTrackFor('ru')!), isTrue);
    expect(dubbed.isVoiceOver(dubbed.audioTrackFor('en')!), isFalse);
  });

  test('videos with one sound, or none, do not notice the setting', () {
    const PlaybackAudioTrack only = PlaybackAudioTrack(id: 'default', label: '', url: 'https://x/a', isDefault: true);
    expect(pick('ru', result(<PlaybackAudioTrack>[only])), 'default');
    expect(pick('ru', result(<PlaybackAudioTrack>[])), isNull);
  });

  test('a choice survives a change of source, by its language', () {
    final PlaybackSourceResult other = result(<PlaybackAudioTrack>[
      track('en-US.original', language: 'en-US', original: true),
      track('ru.dubbed', language: 'ru'),
    ]);
    expect(other.matching(dubbed.audioTrackFor('ru')!)?.id, 'ru.dubbed');
    expect(other.matching(dubbed.audioTrackFor('de')!), isNull);
  });

  test('Invidious: every voice-over once, and never a dub in place of the original', () async {
    final HttpServer server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    Map<String, Object> audio(String tags, int bitrate) => <String, Object>{
      'type': 'audio/mp4; codecs="mp4a.40.2"',
      'container': 'm4a',
      'bitrate': '$bitrate',
      'url': 'https://media.example/videoplayback?b=$bitrate&xtags=${Uri.encodeQueryComponent(tags)}',
    };
    server.listen((HttpRequest r) {
      r.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode(<String, Object>{
            'liveNow': false,
            'formatStreams': <Object>[],
            'adaptiveFormats': <Object>[
              <String, Object>{'type': 'video/mp4', 'resolution': '720p', 'size': '1280x720', 'url': 'https://media.example/v', 'bitrate': '1'},
              audio('acont=original:lang=en-US', 128000),
              audio('acont=dubbed:lang=ru', 48000),
              // The most bits of all.
              audio('acont=dubbed:lang=ru', 160000),
              audio('acont=descriptive:lang=en-US', 90000),
            ],
          }),
        )
        ..close();
    });
    final PlaybackSourceResult r = await InvidiousSource(
      instances: <String>['http://127.0.0.1:${server.port}'],
    ).resolve('0e3GPea1Tyg');
    expect(r.audioTracks, hasLength(3));
    expect(r.audioTrackFor('original')!.language, 'en-us');
    expect(r.audioTrackFor('original')!.isDescriptive, isFalse);
    expect(r.audioTrackFor('ru')!.bitrate, 160000);
  });

  test('the address of a stream tells its language', () {
    expect(audioTags('https://x/videoplayback?itag=140&xtags=acont%3Ddubbed%3Alang%3Dru'), (language: 'ru', kind: 'dubbed'));
    expect(audioTags('https://x/videoplayback?itag=140'), (language: null, kind: null));
    expect(audioTags('not an address ::'), (language: null, kind: null));
  });
}
