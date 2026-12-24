import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/providers.dart';
import '../../app/youtube_transfer_controller.dart';
import '../../core/constants.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/settings/app_settings.dart';
import '../../design/logo.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/zetti3d/zetti_3d_view.dart';
import '../../design/zetti3d/zetti_animation.dart';
import '../../design/zetti3d/zetti_animator.dart';
import '../../design/zetti3d/zetti_scene.dart';
import '../../design/zetti_mascot.dart';
import '../../playback/zetti_sounds.dart';
import '../transfer/transfer_widgets.dart';
import 'profile_editor.dart';

/// What Zetti does on this screen goes through here, so that tests can listen.
typedef ZettiCue = void Function(ZettiAnimation animation, ZettiLine? line);
final Provider<ZettiCue?> zettiCueProvider = Provider<ZettiCue?>((Ref ref) => null);

/// The first thing a new person sees: a nickname and a picture for this device.
/// Zetti stands on a violet stage cut along the diagonal of Zentro's Z; the
/// fields are beside him, or below on a phone.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final ProfileDraft _draft = ProfileDraft(ref.read(profileProvider).profile);

  ZettiAnimator? _zetti;
  bool _stageReady = false;
  bool _solid = false;
  String? _line;
  bool _done = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open()));
  }

  Future<void> _open() async {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      unawaited(_entrance.forward());
    }
    // The stage opens while the model is prepared; without a model the flat
    // Zetti takes its place.
    try {
      await Future.wait(<Future<void>>[
        ZettiScene.warmUp().timeout(const Duration(seconds: 8)),
        Future<void>.delayed(const Duration(milliseconds: 450)),
      ]);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _solid = ZettiScene.available;
      _stageReady = true;
    });
  }

  void _zettiReady(ZettiAnimator animator) {
    _zetti = animator;
  }

  /// Runs once the stage with Zetti, 3D or flat, is on the screen.
  void _greet() {
    if (_greeted) return;
    _greeted = true;
    _cue(ZettiAnimation.welcome, ZettiLine.welcome);
  }

  bool _greeted = false;
  bool _spoke = false;

  void _cue(ZettiAnimation animation, [ZettiLine? line]) {
    ref.read(zettiCueProvider)?.call(animation, line);
    _zetti?.play(animation, force: true);
    if (line == null) return;
    setState(() => _line = line.name);
    final AppSettings settings = ref.read(settingsControllerProvider);
    if (!settings.zettiSound) return;
    _spoke = true;
    unawaited(() async {
      await ZettiSounds.instance.setEnabled(true);
      if (mounted) await ZettiSounds.instance.say(line, languageCode: settings.languageCode);
    }());
  }

  @override
  void dispose() {
    if (_spoke) unawaited(ZettiSounds.instance.stopAll());
    _entrance.dispose();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_done) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _done = true;
      _problem = null;
    });
    final ProfileController profile = ref.read(profileProvider.notifier);
    final YouTubeTransferController transfer = ref.read(youTubeTransferProvider.notifier);
    final GoRouter router = GoRouter.of(context);
    try {
      await profile.edit(name: _draft.name.text, avatar: _draft.avatar, photo: _draft.photo);
      if (!mounted) return;
      _cue(ZettiAnimation.welcomeChoice, ZettiLine.welcomeChoice);
      await Future.wait(<Future<void>>[
        Future<void>.delayed(const Duration(milliseconds: 1700)),
        transfer.ready,
      ]);
      if (!mounted) return;
      await profile.leaveWelcome();
    } catch (_) {
      if (mounted) {
        setState(() {
          _done = false;
          _problem = context.strings.errorStorage;
        });
      }
      return;
    }
    if (!transfer.offer) return;
    // Asked once, with the home page behind it.
    router.go('/home');
    unawaited(router.push('/youtube-transfer'));
  }

  // ---- what it looks like ----

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final bool wide = size.width >= 820;
    final bool typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final Widget content = _Content(
      wide: wide,
      // With the keyboard open there is no stage above to keep clear of the clock.
      atTop: wide || typing,
      child: _setup(context),
    );

    // On a phone the form needs the room more than the stage does.
    final double phoneStage = typing
        ? 0
        : math.min(size.height * 0.3, size.width * 1.05);
    return Scaffold(
      backgroundColor: c.bg,
      body: AnimatedBuilder(
        animation: _entrance,
        builder: (BuildContext context, Widget? child) {
          final double open = ZMotion.emphasized.transform((_entrance.value / 0.75).clamp(0, 1));
          final double shown = Curves.easeOut.transform(((_entrance.value - 0.6) / 0.4).clamp(0, 1));
          return wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(flex: 11, child: _stage(wide: true, open: open)),
                    Expanded(flex: 10, child: Opacity(opacity: shown, child: child)),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AnimatedSize(
                      duration: ZMotion.slow,
                      curve: ZMotion.emphasized,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(height: phoneStage, child: _stage(wide: false, open: open)),
                    ),
                    Expanded(child: Opacity(opacity: shown, child: child)),
                  ],
                );
        },
        child: content,
      ),
    );
  }

  Widget _stage({required bool wide, required double open}) {
    final AppStrings strings = context.strings;
    final String? line = switch (_line) {
      'welcome' => strings.welcomeLine,
      'welcomeChoice' => strings.welcomeChoiceLine,
      _ => null,
    };
    return ClipPath(
      clipper: _StageEdge(wide: wide, open: open),
      child: ColoredBox(
        color: ZBrand.violet,
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              if (box.maxHeight < 60) return const SizedBox.shrink();
              final double floor = wide ? box.maxHeight * 0.1 : box.maxWidth * 0.13;
              final double size = wide
                  ? math.min(box.maxHeight * 0.46, box.maxWidth * 0.56)
                  : math.min((box.maxHeight - floor) * 0.6, 260);
              final double textWidth = box.maxWidth * (wide ? 0.74 : 1) - ZSpace.lg * 2;
              return Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  // Zetti's words are the headline of the stage.
                  Positioned(
                    left: wide ? ZSpace.xxl : ZSpace.lg,
                    top: wide ? ZSpace.xxl : ZSpace.md,
                    width: wide ? textWidth - ZSpace.lg : textWidth,
                    height: math.max(0, box.maxHeight - floor - size * 1.12 - (wide ? ZSpace.xxl : ZSpace.md)),
                    child: AnimatedSwitcher(
                      duration: ZMotion.slow,
                      layoutBuilder: (Widget? current, List<Widget> _) => current ?? const SizedBox.shrink(),
                      child: line == null
                          ? const SizedBox.shrink()
                          : Align(
                              key: ValueKey<String>(line),
                              alignment: AlignmentDirectional.topStart,
                              child: Semantics(
                                liveRegion: true,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.topStart,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: textWidth),
                                    child: Text(
                                      line,
                                      style: zText(
                                        size: wide ? 32 : 21,
                                        weight: 700,
                                        height: 1.22,
                                        spacing: -0.4,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  Positioned(
                    left: wide ? box.maxWidth * 0.44 - size / 2 : (box.maxWidth - size) / 2,
                    bottom: floor,
                    child: _stageReady ? _zettiOnStage(size) : SizedBox.square(dimension: size),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _zettiOnStage(double size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _greet();
    });
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: <Widget>[
        // The flat Zetti brings a shadow of his own.
        if (_solid)
        Positioned(
          bottom: -size * 0.03,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.elliptical(size * 0.32, size * 0.06)),
              color: const Color(0x33100A40),
            ),
            child: SizedBox(width: size * 0.64, height: size * 0.12),
          ),
        ),
        RepaintBoundary(
          child: Zetti3dStage(
            size: size,
            onReady: _zettiReady,
            fallback: ZettiMascot(
              mode: _done ? ZettiMode.excited : ZettiMode.idle,
              size: size,
              reducedMotion: MediaQuery.disableAnimationsOf(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _setup(BuildContext context) {
    final AppStrings strings = context.strings;
    final ZScheme c = ZScheme.of(context);
    final TextTheme type = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(header: true, child: Text(strings.welcomeTitle, style: type.headlineLarge)),
        const SizedBox(height: ZSpace.sm),
        Text(strings.welcomeText, style: type.bodyLarge?.copyWith(color: c.textSecondary)),
        const SizedBox(height: ZSpace.lg),
        if (_problem != null) TransferNotice(text: _problem!, danger: true),
        IgnorePointer(ignoring: _done, child: ProfileFields(draft: _draft, onSubmitted: _start)),
        const SizedBox(height: ZSpace.lg),
        FilledButton(
          key: const ValueKey<String>('welcome-start'),
          onPressed: _done ? null : _start,
          child: Text(strings.welcomeStart),
        ),
        const SizedBox(height: ZSpace.xs),
        Text(strings.welcomeLater, style: type.bodySmall?.copyWith(color: c.textMuted)),
      ],
    );
  }
}

/// The right side, or the part below the stage.
class _Content extends StatelessWidget {
  const _Content({required this.wide, required this.atTop, required this.child});

  final bool wide;
  final bool atTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: atTop,
      child: Column(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(ZSpace.lg, wide ? ZSpace.lg : ZSpace.xs, ZSpace.md, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[const ZLogo(size: 20), const _LanguageMenu()],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) => SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? ZSpace.xxl : ZSpace.lg,
                  vertical: wide ? ZSpace.lg : ZSpace.sm,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, box.maxHeight - (wide ? ZSpace.lg : ZSpace.sm) * 2),
                  ),
                  child: Align(
                    alignment: wide ? AlignmentDirectional.centerStart : Alignment.topCenter,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: child),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageMenu extends ConsumerWidget {
  const _LanguageMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String current = ref.watch(settingsControllerProvider).languageCode;
    return PopupMenuButton<String>(
      tooltip: context.strings.language,
      initialValue: current,
      onSelected: (String code) => unawaited(ref.read(settingsControllerProvider.notifier).setLanguage(code)),
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        for (final MapEntry<String, String> e in supportedLanguages.entries)
          PopupMenuItem<String>(value: e.key, child: Text(e.value)),
      ],
      child: Padding(
        padding: const EdgeInsets.all(ZSpace.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.language_rounded, size: 18),
            const SizedBox(width: ZSpace.xxs + 2),
            Text(supportedLanguages[current] ?? current, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}

/// The edge of the stage runs along the diagonal of the Z in Zentro's mark. It
/// slides open from the corner when the screen appears.
class _StageEdge extends CustomClipper<Path> {
  const _StageEdge({required this.wide, required this.open});

  final bool wide;
  final double open;

  @override
  Path getClip(Size size) {
    if (wide) {
      final double slant = size.width * 0.2;
      final double right = size.width * open;
      return Path()
        ..lineTo(right, 0)
        ..lineTo(math.max(0, right - slant), size.height)
        ..lineTo(0, size.height)
        ..close();
    }
    final double slant = math.min(size.width * 0.13, size.height * 0.3);
    final double bottom = (size.height + slant) * open;
    return Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, bottom - slant * 2)
      ..lineTo(0, math.min(bottom, size.height))
      ..close();
  }

  @override
  bool shouldReclip(_StageEdge old) => old.open != open || old.wide != wide;
}
