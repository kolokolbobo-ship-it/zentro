import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_strings.dart';
import '../design/logo.dart';
import '../design/theme.dart';
import '../design/tokens.dart';
import '../design/zetti_portrait.dart';
import '../data/settings/app_settings.dart';
import '../features/library/library_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/video/mini_player.dart';
import 'providers.dart';
import 'router.dart';

/// Where the menu leads. Several places share the library, one tab each.
enum _Place { home, overview, vertical, trip, search, subscriptions, playlists, history, library, settings, about }

@immutable
class _Destination {
  const _Destination(this.place, this.label, this.icon, this.selectedIcon, [this.shortcut]);

  final _Place place;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String? shortcut;
}

_Destination _destination(AppStrings strings, _Place place) => switch (place) {
  _Place.home => _Destination(place, strings.home, Icons.home_outlined, Icons.home_rounded, 'Ctrl+1'),
  _Place.overview => _Destination(place, strings.overview, Icons.explore_outlined, Icons.explore_rounded),
  _Place.vertical => _Destination(place, 'Vertical', Icons.smartphone_outlined, Icons.smartphone_rounded),
  _Place.trip => _Destination(place, strings.trip, Icons.route_outlined, Icons.route_rounded),
  _Place.search => _Destination(place, strings.search, Icons.search_rounded, Icons.search_rounded, 'Ctrl+2'),
  _Place.subscriptions => _Destination(
    place, strings.subscriptions, Icons.subscriptions_outlined, Icons.subscriptions_rounded, //
  ),
  _Place.playlists => _Destination(place, strings.playlists, Icons.playlist_play_rounded, Icons.playlist_play_rounded),
  _Place.history => _Destination(place, strings.history, Icons.history_rounded, Icons.history_rounded),
  _Place.library => _Destination(place, strings.library, Icons.folder_outlined, Icons.folder_rounded, 'Ctrl+3'),
  _Place.settings => _Destination(place, strings.settings, Icons.tune_rounded, Icons.tune_rounded, 'Ctrl+4'),
  _Place.about => _Destination(place, strings.about, Icons.info_outline_rounded, Icons.info_rounded),
};

const List<_Place> _phonePlaces = <_Place>[
  _Place.home, _Place.search, _Place.subscriptions, _Place.library, _Place.settings, //
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  StreamSubscription<Uri?>? _linkSub;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
  }

  /// Includes the link that started the app, which waits for the first
  /// listener. A shell that is built again does not get it a second time.
  void _initDeepLinks() {
    _linkSub = AppLinks().uriLinkStream.listen(
      (Uri uri) {
        if (mounted) openLink(GoRouter.of(context), uri);
      },
      // Best effort: the app works without links.
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  /// The place on screen. [phone] has one item for most of the library.
  _Place _current({bool phone = false}) => switch (widget.navigationShell.currentIndex) {
    0 => _Place.home,
    1 => _Place.search,
    2 => switch (ref.watch(libraryTabProvider)) {
      LibraryTab.subscriptions => _Place.subscriptions,
      LibraryTab.playlists when !phone => _Place.playlists,
      LibraryTab.history when !phone => _Place.history,
      _ => _Place.library,
    },
    4 => _Place.overview,
    _ => _Place.settings,
  };

  void _select(_Place place, {bool phone = false}) {
    void branch(int index) => widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
    switch (place) {
      case _Place.home:
        branch(0);
      case _Place.overview:
        branch(4);
      case _Place.vertical:
        context.push('/vertical');
      case _Place.trip:
        context.push('/trip');
      case _Place.search:
        ref.read(searchFocusRequestProvider.notifier).state++;
        branch(1);
      case _Place.subscriptions:
        openLibrary(context, ref, LibraryTab.subscriptions);
      case _Place.playlists:
        openLibrary(context, ref, LibraryTab.playlists);
      case _Place.history:
        openLibrary(context, ref, LibraryTab.history);
      case _Place.library:
        openLibrary(context, ref, phone ? LibraryTab.history : LibraryTab.downloaded);
      case _Place.settings:
        branch(3);
      case _Place.about:
        ref.read(aboutRequestProvider.notifier).state = true;
        branch(3);
    }
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => _select(_Place.home),
      const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => _select(_Place.search),
      const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => _select(_Place.library),
      const SingleActivator(LogicalKeyboardKey.digit4, control: true): () => _select(_Place.settings),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _select(_Place.search),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () => _select(_Place.settings),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return CallbackShortcuts(
      bindings: _shortcuts(),
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;
            final Widget body = Stack(
              fit: StackFit.expand,
              children: <Widget>[
                widget.navigationShell,
                const MiniPlayerOverlay(),
              ],
            );
            if (width >= ZLayout.desktopBreakpoint) {
              return Scaffold(
                backgroundColor: c.bg,
                body: Row(
                  children: <Widget>[
                    _DesktopSidebar(
                      current: _current(),
                      onSelect: _select,
                    ),
                    Expanded(child: body),
                  ],
                ),
              );
            }
            if (width >= ZLayout.tabletBreakpoint) {
              return Scaffold(
                backgroundColor: c.bg,
                body: Row(
                  children: <Widget>[
                    _CompactRail(
                      current: _current(),
                      onSelect: _select,
                    ),
                    Expanded(child: body),
                  ],
                ),
              );
            }
            return Scaffold(
              backgroundColor: c.bg,
              body: SafeArea(top: true, bottom: false, child: body),
              bottomNavigationBar: _PhoneBar(
                current: _current(phone: true),
                onSelect: (_Place place) => _select(place, phone: true),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PhoneBar extends StatelessWidget {
  const _PhoneBar({required this.current, required this.onSelect});

  final _Place current;
  final ValueChanged<_Place> onSelect;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Material(
      color: c.surface,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: <Widget>[
              for (final _Place place in _phonePlaces)
                Expanded(child: _item(c, _destination(context.strings, place), place == current)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(ZScheme c, _Destination destination, bool selected) {
    final Color ink = selected ? c.accentStrong : c.textMuted;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: () => onSelect(destination.place),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(selected ? destination.selectedIcon : destination.icon, size: 23, color: ink),
              const SizedBox(height: 4),
              // Five words share the width: a long one gets smaller, never broken.
              SizedBox(
                height: 18,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    style: zText(size: 11.5, weight: selected ? 600 : 500, color: ink),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopSidebar extends ConsumerWidget {
  const _DesktopSidebar({required this.current, required this.onSelect});

  final _Place current;
  final ValueChanged<_Place> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool vertical = ref.watch(settingsControllerProvider.select((AppSettings s) => s.vertical));
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    Widget item(_Place place) => _SidebarItem(
      destination: _destination(strings, place),
      selected: current == place,
      onTap: () => onSelect(place),
    );
    return SizedBox(
      width: ZLayout.sidebarWidth,
      child: Material(
        color: c.surface,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(ZSpace.sm, 24, ZSpace.sm, ZSpace.sm),
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.fromLTRB(ZSpace.sm, 0, ZSpace.sm, ZSpace.lg),
                      child: Align(alignment: AlignmentDirectional.centerStart, child: ZLogo(size: 19)),
                    ),
                    for (final _Place place in _Place.values.take(9))
                      if (vertical || place != _Place.vertical) item(place),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: ZSpace.xs),
                      child: Divider(height: 1, color: c.border),
                    ),
                    item(_Place.settings),
                    item(_Place.about),
                  ],
                ),
              ),
              // Zetti gives way when the menu itself needs the room.
              if (box.maxHeight >= 700 && MediaQuery.textScalerOf(context).scale(10) <= 12)
                ZettiCorner(text: strings.goodViewing, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({required this.destination, required this.selected, required this.onTap});

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final Color ink = selected ? Colors.white : c.text;
    final Widget row = Semantics(
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Material(
          color: selected ? c.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(ZRadius.md),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(ZRadius.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(selected ? destination.selectedIcon : destination.icon, size: 21, color: ink),
                  const SizedBox(width: ZSpace.sm + 2),
                  Expanded(
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: zText(size: 15, weight: selected ? 600 : 500, height: 1.25, color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (destination.shortcut == null) return row;
    return Tooltip(
      message: destination.shortcut,
      waitDuration: const Duration(milliseconds: 700),
      excludeFromSemantics: true,
      child: row,
    );
  }
}

class _CompactRail extends ConsumerWidget {
  const _CompactRail({required this.current, required this.onSelect});

  final _Place current;
  final ValueChanged<_Place> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool vertical = ref.watch(settingsControllerProvider.select((AppSettings s) => s.vertical));
    final AppStrings strings = context.strings;
    return SizedBox(
      width: ZLayout.railWidth,
      child: Material(
        color: ZScheme.of(context).surface,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: ZSpace.md, horizontal: 6),
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.only(bottom: ZSpace.md),
              child: Center(child: ZMark(size: 34)),
            ),
            for (final _Place place in _Place.values.take(10))
              if (vertical || place != _Place.vertical)
              _RailItem(
                destination: _destination(strings, place),
                selected: current == place,
                onTap: () => onSelect(place),
              ),
          ],
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({required this.destination, required this.selected, required this.onTap});

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final Color ink = selected ? Colors.white : c.textMuted;
    final String? keys = destination.shortcut;
    return Tooltip(
      message: keys == null ? destination.label : '${destination.label} ($keys)',
      child: Semantics(
        selected: selected,
        button: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Material(
            color: selected ? c.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(ZRadius.md),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(ZRadius.md),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                child: Column(
                  children: <Widget>[
                    Icon(selected ? destination.selectedIcon : destination.icon, size: 22, color: ink),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        style: zText(size: 11, weight: selected ? 600 : 500, color: ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
