import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/playback/sources/source_utils.dart';

/// Whoever runs a public instance chooses these addresses.
void main() {
  const String root = 'https://instance.example';

  test('only web pages reach the player', () {
    for (final String url in <String>[
      r'\\evil.example\share\a.mp4', '//evil.example/share/a.mp4', 'file://evil.example/share/a.mp4',
      'file:///C:/Users/me/secret.txt', r'C:\Users\me\a.mp4', '/etc/passwd\n', 'edl://a.mp4;b.mp4', 'av://lavfi:testsrc',
      'smb://evil.example/a', 'http://192.168.1.1/reboot', 'https://', 'https://user@evil.example/a', 'https:/\\evil.example/a',
      'memory://#EXTM3U', 'fd://0', 'a.mp4', '', ' https://a.example/a', //
    ]) {
      expect(webAddress(url, root), isNull, reason: url);
    }
    expect(webAddress(null, root), isNull);
  });

  test('real addresses arrive unchanged', () {
    const String signed = 'https://rr1---sn-4g5e6nze.googlevideo.com/videoplayback?expire=1&sig=AO%2Fq%3D%3d&n=a-B_~';
    expect(webAddress(signed, root), signed);
    expect(webAddress('/vi/x.vtt?lang=en', root), '$root/vi/x.vtt?lang=en');
  });
}
