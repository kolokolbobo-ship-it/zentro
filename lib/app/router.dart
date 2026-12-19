import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/channel/channel_screen.dart';
import '../features/home/home_screen.dart';
import '../core/l10n/app_strings.dart';
import '../features/library/library_screen.dart';
import '../features/library/local_playlist_screen.dart';
import '../features/library/playlist_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/interests_screen.dart';
import '../features/transfer/takeout_import_screen.dart';
import '../features/transfer/zentro_code_screen.dart';
import '../features/video/video_screen.dart';
import 'shell.dart';

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  final GoRouter router = GoRouter(
    initialLocation: '/home',
    debugLogDiagnostics: kDebugMode,
    redirect: (BuildContext context, GoRouterState state) => deepLinkTarget(state.uri),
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
        path: '/import-youtube',
        builder: (BuildContext context, GoRouterState state) => const TakeoutImportScreen(),
      ),
      GoRoute(
        path: '/zentro-code',
        builder: (BuildContext context, GoRouterState state) => const ZentroCodeScreen(),
      ),
      GoRoute(
        path: '/interests',
        builder: (BuildContext context, GoRouterState state) => const InterestsScreen(),
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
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
  const Set<String> kinds = <String>{'watch', 'channel', 'playlist'};
  // zentro://watch/<id> form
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
