import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/youtube_transfer_controller.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/data/youtube_account/youtube_transfer.dart';

import 'support/leak_check.dart';

/// The whole transfer with a real YouTube account, by the code the app itself
/// uses. A person has to sign in themselves in the window that opens. Only
/// counts are printed: no titles, no names, no addresses.
///
/// It takes two starts of the program. The first signs in and transfers. The
/// second has to find the session and the feed again without anybody signing
/// in, and forgets both at the end. `flutter test` removes the app between
/// starts, so it is built once and started twice; docs/YOUTUBE_TRANSFER.md
/// says how. ZENTRO_DATA_DIR has to be an empty folder.
///
/// Closing the window skips the check; it does not pass it off as done.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  void note(String line) {
    // ignore: avoid_print
    print('CHECK $line');
  }

  testWidgets('a real account', timeout: const Timeout(Duration(minutes: 15)), (WidgetTester tester) async {
    final AppDatabase db = await AppDatabase.open();
    final ProviderContainer app = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
    );
    final YouTubeTransferController transfer = app.read(youTubeTransferProvider.notifier);
    await transfer.ready;
    YouTubeTransferState state() => app.read(youTubeTransferProvider);

    final bool restarted = state().connected;
    if (restarted) {
      note('restarted: ${(await YouTubeTransfer.feed(db)).length} recommendations were kept');
      final DateTime before = state().feedAt!;
      await transfer.refreshFeed(age: Duration.zero);
      expect(state().expired, isFalse, reason: 'the session has to outlive the program');
      expect(state().feedAt!.isAfter(before), isTrue);
    } else {
      note('the sign-in window is open');
      if (!await transfer.connect(title: 'Zentro')) {
        note('closed without signing in');
        app.dispose();
        await db.close();
        markTestSkipped('Nobody signed in, so no personal data was checked.');
        return;
      }
      note('YouTube confirms the sign-in');
    }

    final YouTubeTransferResult r = await transfer.bring();
    final List<Video> feed = await YouTubeTransfer.feed(db);
    note('recommendations: ${r.feed}, with a channel ${feed.where((Video v) => v.channelId.isNotEmpty).length}');
    note(
      'new in Zentro: ${r.library.subscriptions} subscriptions, ${r.library.likes} likes, '
      '${r.library.history} history, ${r.library.playlists} playlists with '
      '${r.library.playlistItems} videos, ${r.library.interests} interests, some unreadable: ${r.partial}',
    );
    expect(feed, isNotEmpty, reason: 'an account with its history on has recommendations');
    if (restarted) expect(r.library.subscriptions, 0, reason: 'nothing arrives twice');

    final ({int files, int values}) leaks = await expectNoCookiesOutside(db);
    expect(leaks.values, greaterThan(0));
    note('no cookie outside the browser view: ${leaks.values} values, ${leaks.files} files, Zentro Code');

    if (restarted) {
      await transfer.disconnect();
      expect(await YouTubeTransfer.feed(db), isEmpty);
      expect(await app.read(youTubeSessionProvider).check(), isFalse, reason: 'YouTube no longer knows anybody');
      expect('${await inYouTubePage('document.cookie')}', isNot(contains('SAPISID')));
      note('disconnected: session and recommendations are gone');
    }
    await app.read(youTubeSessionProvider).rest();
    app.dispose();
    await db.close();
    note(restarted ? 'SECOND START DONE' : 'FIRST START DONE');
  });
}
