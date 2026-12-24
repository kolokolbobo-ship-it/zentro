import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/youtube_account/youtube_pages.dart';
import 'package:zentro/data/youtube_account/youtube_session.dart';
import 'package:zentro/data/youtube_account/youtube_transfer.dart';

import 'support/leak_check.dart';

/// The browser view of the system against the real youtube.com, with nobody
/// signed in. Nothing here is pretended, and nothing personal is read:
///
/// flutter test integration_test/youtube_session_test.dart -d windows
///   --dart-define=ZENTRO_DATA_DIR=C:/some/empty/folder
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final YouTubeSession session = YouTubeSession();

  void note(String line) {
    // ignore: avoid_print
    print('CHECK $line');
  }

  testWidgets('a cookie stays in the view, outlives it, and is gone after signing out', (WidgetTester tester) async {
    await session.signOut();
    // Stands for the one Google leaves after signing in.
    const String value = 'canary-0123456789abcdef';
    await inYouTubePage("document.cookie = 'SAPISID=$value; path=/; secure; max-age=86400'; ''");
    final AppDatabase db = await AppDatabase.open();
    try {
      // YouTube knows no such person, and says so.
      await expectLater(
        YouTubeTransfer(db, session).refreshFeed(language: 'en'),
        throwsA(isA<YouTubeSessionException>()),
      );
      final ({int files, int values}) looked = await expectNoCookiesOutside(db);
      expect(looked.values, greaterThan(0));
      note('no cookie outside the view: ${looked.values} values, ${looked.files} files, Zentro Code');
    } finally {
      await db.close();
    }
    await session.rest();
    expect(await inYouTubePage('document.cookie'), contains(value), reason: 'kept while resting');
    await session.signOut();
    expect(await inYouTubePage('document.cookie'), isNot(contains(value)));
    note('signing out removes the cookies');
  });

  testWidgets('youtube.com answers, and a signed-out person is recognized', (WidgetTester tester) async {
    await session.signOut();
    expect(await session.check(), isFalse);
    for (final String id in <String>['FEwhat_to_watch', 'FEhistory', 'FEchannels', 'FEplaylist_aggregation', 'VLLL']) {
      final YouTubePage page = YouTubePage.read(await session.browse(id: id, language: 'en'));
      expect(page.signedOut, isTrue, reason: id);
      expect(page.videos, isEmpty, reason: id);
    }
    note('signed out is recognized on every page');

    // A public playlist has the same form as a private one.
    const String list = 'VLPLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI';
    final YouTubePage first = YouTubePage.read(await session.browse(id: list, language: 'ru'), list: true);
    expect(first.videos.length, greaterThanOrEqualTo(90));
    expect(first.videos.every((YouTubeEntry e) => e.video.title.isNotEmpty), isTrue);
    final int named = first.videos.where((YouTubeEntry e) => e.video.channelId.isNotEmpty).length;
    final int timed = first.videos.where((YouTubeEntry e) => e.video.duration > Duration.zero).length;
    final YouTubePage second = YouTubePage.read(
      await session.browse(continuation: first.next, language: 'ru'),
      list: true,
    );
    expect(second.videos, isNotEmpty);
    expect(second.videos.first.video.id, isNot(first.videos.first.video.id));
    note('playlist: ${first.videos.length} + ${second.videos.length} videos, $named with a channel, $timed with a length');
    expect(named, greaterThan(80));
    expect(timed, greaterThan(80));
    await session.rest();
    expect(await session.check(), isFalse, reason: 'works again after a rest');
    await session.rest();
  });
}
