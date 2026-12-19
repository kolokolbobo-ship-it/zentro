// A bench for the 3D Zetti: every clip by name plus the interactive companion.
//   flutter run -d windows -t tool/zetti_3d_demo.dart
import 'package:flutter/material.dart';
import 'package:zentro/design/zetti3d/zetti_animation.dart';
import 'package:zentro/design/zetti3d/zetti_animator.dart';
import 'package:zentro/design/zetti3d/zetti_companion.dart';
import 'package:zentro/design/zetti3d/zetti_scene.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ZettiScene.warmUp();
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: ZettiDemo()));
}

class ZettiDemo extends StatefulWidget {
  const ZettiDemo({super.key});

  @override
  State<ZettiDemo> createState() => _ZettiDemoState();
}

class _ZettiDemoState extends State<ZettiDemo> {
  ZettiAnimator? _zetti;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B1E28),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final ZettiAnimation animation in ZettiAnimation.values)
                    FilledButton.tonal(
                      onPressed: () => animation == ZettiAnimation.idle
                          ? _zetti?.rest()
                          : _zetti?.play(animation, force: true),
                      child: Text(animation.clip),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ZettiCompanion(
                size: 220,
                onReady: (ZettiAnimator animator) => _zetti = animator,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
