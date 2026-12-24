import 'package:material_ui/material_ui.dart';

import 'zetti_mascot.dart';

/// Zetti standing still, in the hat of the season. For menus and empty pages;
/// the living one is [ZettiMascot].
class ZettiPortrait extends StatelessWidget {
  const ZettiPortrait({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Image.asset(
      zettiSeasonForDate(DateTime.now()) == ZettiSeason.cap
          ? 'assets/branding/zetti-cap.png'
          : 'assets/branding/zetti-beanie.png',
      width: width,
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
      filterQuality: FilterQuality.medium,
      errorBuilder: (BuildContext _, Object _, StackTrace? _) => const SizedBox.shrink(),
    ),
  );
}

/// The violet corner of the menu.
class ZettiCorner extends StatelessWidget {
  const ZettiCorner({super.key, required this.text, required this.color});

  static const double height = 204;

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
    child: ColoredBox(
      color: color,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[
            const Positioned(top: 22, child: ZettiPortrait(width: 252)),
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              height: 24,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontFamily: 'Wix Madefor Display',
                    fontVariations: <FontVariation>[FontVariation('wght', 700)],
                    fontWeight: FontWeight.w700,
                    fontSize: 16.5,
                    letterSpacing: -0.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
