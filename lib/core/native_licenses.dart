import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native libraries and the font inside Zentro that are not Dart packages, so Flutter's
/// license page does not know them. What they are and how they were built was
/// read from the libraries themselves; see docs/FFMPEG_AUDIT.md.
const String _mpv =
    'mpv (libmpv) and FFmpeg n6.0 play the videos. They are used unchanged, as '
    'built by the media-kit project without their GPL parts, under the GNU '
    'Lesser General Public License, version 3 or later (mpv: 2.1 or later). '
    'They are separate files, libmpv-2.dll on Windows and libmpv.so on '
    'Android, and may be replaced with other builds.\n\n'
    'Sources and build scripts:\n'
    'https://github.com/media-kit/libmpv-win32-video-build (2023-09-24)\n'
    'https://github.com/media-kit/libmpv-android-video-build (v1.1.7)\n'
    'https://github.com/mpv-player/mpv\n'
    'https://github.com/FFmpeg/FFmpeg/tree/n6.0';

void registerNativeLicenses() => LicenseRegistry.addLicense(() async* {
  yield LicenseEntryWithLineBreaks(
    const <String>['FFmpeg', 'mpv'],
    '$_mpv\n\n${await rootBundle.loadString('licenses/LGPL-3.0.txt')}\n\n'
    // The Lesser licence adds to this one.
    '${await rootBundle.loadString('LICENSE')}',
  );
  yield LicenseEntryWithLineBreaks(
    const <String>['NewPipe Extractor'],
    'The YouTube part of Zentro\'s source engine was ported to Rust from NewPipe '
    'Extractor, © Christian Schabesberger and the NewPipe contributors, under the '
    'GNU General Public License, version 3 or later.\n'
    'https://github.com/TeamNewPipe/NewPipeExtractor\n\n${await rootBundle.loadString('LICENSE')}',
  );
  yield LicenseEntryWithLineBreaks(
    const <String>['Rust packages of the source engine'],
    await rootBundle.loadString('licenses/rust-crates.txt'),
  );
  yield LicenseEntryWithLineBreaks(
    const <String>['Microsoft WebView2 SDK'],
    await rootBundle.loadString('licenses/WebView2-BSD-3-Clause.txt'),
  );
  yield LicenseEntryWithLineBreaks(
    const <String>['Wix Madefor'],
    await rootBundle.loadString('licenses/WixMadefor-OFL.txt'),
  );
});
