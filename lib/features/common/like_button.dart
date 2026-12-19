import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../design/tokens.dart';

/// Zentro like pill: filled/outlined thumb, public count, a spring
/// pop and a short particle burst when liking. The like itself is a purely
/// local mark stored on this device (see LibraryDao.toggleLike); the count
/// shown is the video's public count plus this device's like when active.
class LikeButton extends ConsumerStatefulWidget {
  const LikeButton({
    super.key,
    required this.videoId,
    required this.likeCount,
    required this.liked,
    required this.onToggle,
  });

  final String videoId;
  final int? likeCount;
  final bool liked;
  final Future<void> Function() onToggle;

  @override
  ConsumerState<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends ConsumerState<LikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _pressedLiked = false;

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    _pressedLiked = !widget.liked;
    HapticFeedback.lightImpact();
    if (_pressedLiked) {
      _burst.forward(from: 0);
    } else {
      _burst.reset();
    }
    await widget.onToggle();
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final int? base = widget.likeCount;
    final int shown = (base ?? 0) + (widget.liked ? 1 : 0);
    return Semantics(
      button: true,
      selected: widget.liked,
      label: widget.liked ? context.strings.liked : context.strings.like,
      child: GestureDetector(
        onTap: _tap,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            AnimatedContainer(
              duration: ZMotion.fast,
              curve: ZMotion.enter,
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.md, vertical: 9),
              decoration: BoxDecoration(
                color: widget.liked ? c.accentSoft : c.surface,
                borderRadius: BorderRadius.circular(ZRadius.pill),
                border: Border.all(
                  color: widget.liked ? c.accent.withValues(alpha: 0.5) : c.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AnimatedBuilder(
                    animation: _burst,
                    builder: (BuildContext context, Widget? child) {
                      final double t = _pressedLiked ? _burst.value : 0;
                      final double scale = 1 + 0.35 * math.sin(math.pi * t);
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: Icon(
                      widget.liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
                      size: 17,
                      color: widget.liked ? c.accentStrong : c.textSecondary,
                    ),
                  ),
                  if (base != null && shown > 0) ...<Widget>[
                    const SizedBox(width: 7),
                    Text(
                      compactCount(shown, locale: context.strings.languageCode),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: widget.liked ? c.accentStrong : c.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _burst,
                  builder: (BuildContext context, Widget? _) {
                    if (!_pressedLiked || _burst.value == 0) {
                      return const SizedBox.shrink();
                    }
                    return CustomPaint(
                      painter: _BurstPainter(
                        _burst.value,
                        widget.liked ? c.accentStrong : c.accent,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small radial particle burst drawn around the pill while liking.
class _BurstPainter extends CustomPainter {
  const _BurstPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    const int particles = 10;
    final Paint paint = Paint()..color = color.withValues(alpha: (1 - t) * 0.9);
    for (int i = 0; i < particles; i++) {
      final double angle = (i / particles) * math.pi * 2 - math.pi / 2;
      final double dist = 14 + 26 * t;
      final Offset at = center + Offset(math.cos(angle) * dist, math.sin(angle) * dist);
      canvas.drawCircle(at, 2.4 * (1 - t) + 0.6, paint);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.color != color;
}
