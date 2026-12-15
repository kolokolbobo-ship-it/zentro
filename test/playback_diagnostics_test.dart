import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/playback/playback_diagnostics.dart';

void main() {
  tearDown(() {
    PlaybackDiagnostics.instance.sink = null;
  });

  test('diagnostics lines carry request id and elapsed, never URLs', () {
    final List<String> lines = <String>[];
    PlaybackDiagnostics.instance.sink = lines.add;

    PlaybackDiagnostics.instance.log(
      7,
      'source_selected',
      sourceId: 'invidious',
      elapsed: const Duration(milliseconds: 842),
      detail: 'kind=ok',
    );

    expect(lines, hasLength(1));
    expect(lines.single, contains('[playback #7] source_selected'));
    expect(lines.single, contains('source=invidious'));
    expect(lines.single, contains('elapsedMs=842'));
    expect(lines.single, isNot(contains('http')));
  });
}
