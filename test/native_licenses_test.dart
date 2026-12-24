import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/native_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the license page names the native libraries, with their full terms', () async {
    registerNativeLicenses();
    final Map<String, String> found = <String, String>{};
    await for (final LicenseEntry entry in LicenseRegistry.licenses) {
      for (final String name in entry.packages) {
        found[name] = entry.paragraphs.map((LicenseParagraph p) => p.text).join('\n');
      }
    }
    expect(found['FFmpeg'], contains('GNU LESSER GENERAL PUBLIC LICENSE'));
    expect(found['mpv'], contains('GNU GENERAL PUBLIC LICENSE'));
    expect(found['Microsoft WebView2 SDK'], contains('Microsoft Corporation'));
    expect(found['Wix Madefor'], contains('SIL OPEN FONT LICENSE'));
  });
}
