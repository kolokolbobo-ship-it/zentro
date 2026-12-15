import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/share_links.dart';
import '../../core/l10n/app_strings.dart';
import '../../design/logo.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../features/search/search_screen.dart';
import '../features/video/mini_player.dart';

@immutable
class _Destination {
  const _Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.shortcut,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String shortcut;
}

List<_Destination> _destinationsFor(AppStrings strings) => <_Destination>[
      _Destination(
        label: strings.home,
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        shortcut: 'Ctrl+1',
      ),
      _Destination(
        label: strings.search,
        icon: Icons.search_rounded,
        selectedIcon: Icons.search_rounded,
        shortcut: 'Ctrl+2',
      ),
      _Destination(
        label: strings.library,
        icon: Icons.video_library_outlined,
        selectedIcon: Icons.video_library_rounded,
        shortcut: 'Ctrl+3',
      ),
      _Destination(
        label: strings.settings,
        icon: Icons.tune_outlined,
        selectedIcon: Icons.tune_rounded,
        shortcut: 'Ctrl+4',
      ),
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

  Future<void> _initDeepLinks() async {
    final String? pending = pendingZentroVideoId;
    pendingZentroVideoId = null;
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.push('/watch/$pending');
      });
    }
    try {
      final AppLinks links = AppLinks();
      final Uri? initial = await links.getInitialLink();
      _handleLink(initial);
      _linkSub = links.uriLinkStream.listen(_handleLink);
    } catch (_) {
      // Deep links are best-effort; the app works without them.
    }
  }

  void _handleLink(Uri? uri) {
    if (uri == null || !mounted) return;
    final String? id = zentroVideoIdFromUri(uri);
    if (id == null) return;
    context.push('/watch/$id');
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  void _select(int index) {
    if (index == 1) {
      ref.read(searchFocusRequestProvider.notifier).state++;
    }
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => _select(0),
      const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => _select(1),
      const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => _select(2),
      const SingleActivator(LogicalKeyboardKey.digit4, control: true): () => _select(3),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _select(1),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () => _select(3),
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
                      currentIndex: widget.navigationShell.currentIndex,
                      onSelect: _select,
                    ),
                    VerticalDivider(width: 1, color: c.border),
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
                      currentIndex: widget.navigationShell.currentIndex,
                      onSelect: _select,
                    ),
                    VerticalDivider(width: 1, color: c.border),
                    Expanded(child: body),
                  ],
                ),
              );
            }
            return Scaffold(
              backgroundColor: c.bg,
              body: SafeArea(top: true, bottom: false, child: body),
              bottomNavigationBar: SafeArea(
                top: false,
                child: NavigationBarTheme(
                  data: NavigationBarThemeData(
                    backgroundColor: c.surface,
                    indicatorColor: c.accentSoft,
                    elevation: 0,
                    height: 68,
                    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                    labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
                      (Set<WidgetState> states) => zText(
                        size: 11,
                        weight: states.contains(WidgetState.selected) ? 700 : 500,
                        color: states.contains(WidgetState.selected) ? c.text : c.textMuted,
                      ),
                    ),
                    iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>(
                      (Set<WidgetState> states) => IconThemeData(
                        size: 22,
                        color: states.contains(WidgetState.selected) ? c.accentStrong : c.textMuted,
                      ),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: widget.navigationShell.currentIndex,
                    onDestinationSelected: _select,
                    destinations: <Widget>[
                      for (final _Destination destination in _destinationsFor(context.strings))
                        NavigationDestination(
                          icon: Icon(destination.icon),
                          selectedIcon: Icon(destination.selectedIcon),
                          label: destination.label,
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({required this.currentIndex, required this.onSelect});

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return SizedBox(
      width: ZLayout.sidebarWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(ZSpace.md, ZSpace.lg, ZSpace.md, ZSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: ZSpace.xs),
              child: ZLogo(size: 30),
            ),
            const SizedBox(height: ZSpace.xl),
            for (int index = 0; index < 3; index++)
              _SidebarItem(
                destination: _destinationsFor(context.strings)[index],
                selected: currentIndex == index,
                onTap: () => onSelect(index),
              ),
            const Spacer(),
            Divider(color: c.border),
            _SidebarItem(
              destination: _destinationsFor(context.strings)[3],
              selected: currentIndex == 3,
              onTap: () => onSelect(3),
            ),
            const SizedBox(height: ZSpace.xxs),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
              child: Text(
                'Local-first  ·  v1.0.0',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final bool selected = widget.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: ZSpace.xxs),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: Semantics(
          selected: selected,
          button: true,
          label: widget.destination.label,
          child: GestureDetector(
            onTap: widget.onTap,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: ZMotion.fast,
              curve: ZMotion.enter,
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 11),
              decoration: BoxDecoration(
                color: selected ? c.accentSoft : (_hover ? c.surfaceHover : Colors.transparent),
                borderRadius: BorderRadius.circular(ZRadius.md),
                border: Border.all(
                  color: selected ? c.accent.withValues(alpha: 0.24) : Colors.transparent,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    selected ? widget.destination.selectedIcon : widget.destination.icon,
                    size: 20,
                    color: selected ? c.accentStrong : c.textSecondary,
                  ),
                  const SizedBox(width: ZSpace.sm),
                  Expanded(
                    child: Text(
                      widget.destination.label,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: selected ? c.text : c.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    widget.destination.shortcut,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: c.textMuted.withValues(alpha: selected ? 0.9 : 0.45),
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactRail extends StatelessWidget {
  const _CompactRail({required this.currentIndex, required this.onSelect});

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return SizedBox(
      width: ZLayout.railWidth,
      child: Column(
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: ZSpace.lg, bottom: ZSpace.lg),
            child: ZMark(size: 28),
          ),
          for (int index = 0; index < _destinationsFor(context.strings).length; index++)
            Expanded(
              child: _RailItem(
                destination: _destinationsFor(context.strings)[index],
                selected: currentIndex == index,
                onTap: () => onSelect(index),
              ),
            ),
          Text(
            'v1.0',
            style: TextStyle(fontSize: 10, color: c.textMuted),
          ),
          const SizedBox(height: ZSpace.sm),
        ],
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
    return Tooltip(
      message: '${destination.label}  (${destination.shortcut})',
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AnimatedContainer(
              duration: ZMotion.fast,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: selected ? c.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(ZRadius.pill),
              ),
              child: Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 22,
                color: selected ? c.accentStrong : c.textMuted,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? c.text : c.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

