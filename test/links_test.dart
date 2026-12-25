import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/core/share_links.dart';

/// A link can come from any page or app, so its id is not to be trusted.
void main() {
  const List<String> hostile = <String>[
    'zentro://watch/..%2F..%2Fsecret', 'zentro://watch/..%5C..%5Csecret', 'zentro://watch/..', 'zentro://watch/a%2Fb',
    'zentro://watch/%00', 'zentro://watch/a%20b', 'zentro://watch/x%3Fy%3D1', 'zentro:///watch?v=../../x',
    'zentro://share/..%2Fx', 'zentro://channel/..%2Fx', 'zentro://playlist/..%2F..%2Fx', 'https://zentro.com/watch?v=..%2Fx',
    'https://kolokolbobo-ship-it.github.io/zentro/share/..%2F..%2Fx',
  ];

  test('an id from a link cannot lead anywhere else', () {
    for (final String link in hostile) {
      final Uri uri = Uri.parse(link);
      expect(zentroVideoIdFromUri(uri), isNull, reason: link);
      expect(deepLinkTarget(uri), anyOf(isNull, '/home'), reason: link);
    }
    expect(zentroVideoIdFromUri(Uri.parse('zentro://watch/${'a' * 129}')), isNull);
  });

  testWidgets('a link opens its page once, over the page before it', (WidgetTester tester) async {
    final GoRouter router = GoRouter(
      initialLocation: '/home',
      routes: <RouteBase>[
        for (final String path in <String>['/home', '/watch/:id', '/channel/:id'])
          GoRoute(path: path, builder: (_, GoRouterState state) => Text(state.uri.path, textDirection: TextDirection.ltr)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    Future<void> open(String link) async {
      openLink(router, Uri.parse(link));
      await tester.pumpAndSettle();
    }

    await open('zentro://watch/first');
    await open('zentro://watch/first');
    expect(find.text('/watch/first'), findsOneWidget);
    await open('zentro://watch/second');
    expect(find.text('/watch/second'), findsOneWidget);
    await open('zentro://auth?code=x');
    await open('zentro://watch/..%2Fx');
    expect(find.text('/watch/second'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('/home'), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  // Flutter would pass on only the path of a link that starts the app.
  test('Android leaves links to app_links', () {
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains('"flutter_deeplinking_enabled" android:value="false"'));
  });

  test('real links still work', () {
    expect(deepLinkTarget(Uri.parse('zentro://watch/dQw4w9WgXcQ')), '/watch/dQw4w9WgXcQ');
    expect(deepLinkTarget(Uri.parse('zentro://watch/_-w4w9WgXcQ')), '/watch/_-w4w9WgXcQ');
    expect(deepLinkTarget(Uri.parse('zentro://channel/UCuAXFkgsw1L7xaCfnd5JJOw')), '/channel/UCuAXFkgsw1L7xaCfnd5JJOw');
    expect(deepLinkTarget(Uri.parse('zentro://channel/@name')), '/channel/@name');
    expect(deepLinkTarget(Uri.parse('zentro://playlist/PLx-1_2')), '/playlist/PLx-1_2');
    expect(deepLinkTarget(Uri.parse('zentro://auth?code=x')), '/home');
    expect(deepLinkTarget(Uri.parse('/watch/dQw4w9WgXcQ')), isNull);
  });

  test('a video of PeerTube is shared by its own page', () {
    const String id = 'pt-8B5QmoLSS3mWJ4fmZZu3Ye-dmlkZW8uYmxlbmRlci5vcmc';
    expect(isMediaId(id), isTrue);
    expect(zentroVideoLink(id), 'https://video.blender.org/w/8B5QmoLSS3mWJ4fmZZu3Ye');
    expect(zentroVideoLink('aqz-KE-bpKQ'), endsWith('/share/aqz-KE-bpKQ'));
    // An address with more in it than a server: a.org/x, u@a.org, and no base64.
    for (final String bad in <String>['pt-abc-YS5vcmcveA', 'pt-abc-dUBhLm9yZw', 'pt-abcdefgh-%%%']) {
      expect(zentroVideoLink(bad), endsWith('/share/$bad'), reason: bad);
    }
  });
}
