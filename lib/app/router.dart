import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/channel/channel_screen.dart';
import '../features/home/home_screen.dart';
import '../core/l10n/app_strings.dart';
import '../core/share_links.dart';
import '../features/library/library_screen.dart';
import '../features/library/local_playlist_screen.dart';
import '../features/library/playlist_screen.dart';
import '../features/overview/overview_screen.dart';
import '../features/profile/welcome_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/interests_screen.dart';
import '../features/transfer/youtube_transfer_screen.dart';
import '../features/phrases/phrase_widgets.dart';
import '../features/trip/trip_screen.dart';
import '../features/vertical/vertical_screen.dart';
import '../features/video/video_screen.dart';
import 'profile_controller.dart';
import 'shell.dart';

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  final ValueNotifier<bool> gate = ValueNotifier<bool>(false);
  ref.listen<bool>(
    profileProvider.select((ProfileState s) => s.welcome),
    (bool? _, bool next) => gate.value = next,
    fireImmediately: true,
  );
  final GoRouter router = GoRouter(
    initialLocation: '/home',
    debugLogDiagnostics: kDebugMode,
    redirect: (BuildContext context, GoRouterState state) {
      final bool welcome = ref.read(profileProvider).welcome;
      if (welcome != (state.uri.path == '/welcome')) return welcome ? '/welcome' : '/home';
      return deepLinkTarget(state.uri);
    },
    refreshListenable: gate,
    errorBuilder: (BuildContext context, GoRouterState state) => _RouteError(state: state),
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (BuildContext context, GoRouterState state, StatefulNavigationShell shell) {
          return AppShell(navigationShell: shell);
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                builder: (BuildContext context, GoRouterState state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/search',
                builder: (BuildContext context, GoRouterState state) => const SearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/library',
                builder: (BuildContext context, GoRouterState state) => const LibraryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/settings',
                builder: (BuildContext context, GoRouterState state) => const SettingsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/overview',
                builder: (BuildContext context, GoRouterState state) => const OverviewScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/watch/:id',
        builder: (BuildContext context, GoRouterState state) =>
            VideoScreen(
              key: ValueKey<String>('watch-${state.pathParameters['id']}'),
              videoId: state.pathParameters['id'] ?? '',
            ),
      ),
      GoRoute(
        path: '/channel/:id',
        builder: (BuildContext context, GoRouterState state) =>
            ChannelScreen(
              key: ValueKey<String>('channel-${state.pathParameters['id']}'),
              channelId: state.pathParameters['id'] ?? '',
            ),
      ),
      GoRoute(
        path: '/playlist/:id',
        builder: (BuildContext context, GoRouterState state) =>
            RemotePlaylistScreen(
              key: ValueKey<String>('playlist-${state.pathParameters['id']}'),
              playlistId: state.pathParameters['id'] ?? '',
            ),
      ),
      GoRoute(
        path: '/my-playlist/:id',
        builder: (BuildContext context, GoRouterState state) =>
            LocalPlaylistScreen(playlistId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/youtube-transfer',
        builder: (BuildContext context, GoRouterState state) => const YouTubeTransferScreen(),
      ),
      GoRoute(
        path: '/welcome',
        pageBuilder: (BuildContext context, GoRouterState state) =>
            const NoTransitionPage<void>(child: WelcomeScreen()),
      ),
      GoRoute(
        path: '/trip',
        builder: (BuildContext context, GoRouterState state) => const TripScreen(),
      ),
      GoRoute(
        path: '/phrases',
        builder: (BuildContext context, GoRouterState state) => const PhrasesScreen(),
      ),
      GoRoute(
        path: '/vertical',
        builder: (BuildContext context, GoRouterState state) => const VerticalScreen(),
      ),
      GoRoute(
        path: '/interests',
        builder: (BuildContext context, GoRouterState state) => const InterestsScreen(),
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    gate.dispose();
  });

  return router;
});

/// Normalizes external deep links to internal routes.
///
/// go_router hands us the raw URI, so:
/// - `zentro://watch/<id>` arrives with host=`watch`, path=`/<id>`
/// - `https://zentro.com/watch?v=<id>` arrives with path=`/watch`, query `v`
/// Both must become `/watch/<id>` (likewise channel/playlist).
String? deepLinkTarget(Uri uri) {
  final String? target = _linkTarget(uri);
  // A made-up id must not walk into other addresses or folders.
  return target == null || target == '/home' || isMediaId(target.split('/').skip(2).join('/')) ? target : '/home';
}

/// Shows what a link from outside points to, with the page the person was on
/// under it. A video takes the place of the one before it.
void openLink(GoRouter router, Uri uri) {
  final String? target = deepLinkTarget(uri);
  final String now = router.state.uri.path;
  if (target == null || target == '/home' || target == now) return;
  if (target.startsWith('/watch/') && now.startsWith('/watch/')) {
    router.pushReplacement(target);
  } else {
    router.push(target);
  }
}

String? _linkTarget(Uri uri) {
  const Set<String> kinds = <String>{'watch', 'channel', 'playlist'};
  // zentro://watch/<id> form
  // The browser's answer to a sign-in that this process did not start: its
  // secret is gone, so there is nothing to finish.
  if (uri.scheme == 'zentro' && uri.host == 'auth') return '/home';
  if (uri.scheme == 'zentro' && kinds.contains(uri.host)) {
    final List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty) {
      return '/${uri.host}/${segments.first}';
    }
    final String? id = uri.queryParameters['v'];
    if (id != null && id.isNotEmpty) return '/${uri.host}/$id';
    return null;
  }
  // https://<host>/share/<id> site links (optionally under a repo prefix)
  final List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
  final int shareIndex = segments.indexOf('share');
  if (shareIndex >= 0 && shareIndex + 1 < segments.length) {
    return '/watch/${segments[shareIndex + 1]}';
  }
  // https://<host>/watch?v=<id> share-link form
  if (uri.path == '/watch') {
    final String? id = uri.queryParameters['v'];
    if (id != null && id.isNotEmpty) return '/watch/$id';
  }
  // zentro://share/<id> form (used by the site's share page)
  if (uri.scheme == 'zentro' && uri.host == 'share' && segments.isNotEmpty) {
    return '/watch/${segments.first}';
  }
  return null;
}

class _RouteError extends StatelessWidget {
  const _RouteError({required this.state});

  final GoRouterState state;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.explore_off_outlined, size: 36),
                const SizedBox(height: 12),
                Text(context.strings.pageNotFound, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(
                  state.uri.toString(),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => context.go('/home'),
                  child: Text(context.strings.goHome),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
