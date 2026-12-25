
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/playback/playback_models.dart';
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

  test('the address of a stream tells its language', () {
    expect(audioTags('https://x/videoplayback?itag=140&xtags=acont%3Ddubbed%3Alang%3Dru'), (language: 'ru', kind: 'dubbed'));
    expect(audioTags('https://x/videoplayback?itag=140'), (language: null, kind: null));
    expect(audioTags('not an address ::'), (language: null, kind: null));
  });
}
