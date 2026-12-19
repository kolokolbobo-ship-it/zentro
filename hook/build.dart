import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

/// Compiles Zetti's shader into `flutter_scene_generated/`.
void main(List<String> args) async {
  await build(args, (BuildInput input, BuildOutputBuilder output) async {
    await buildMaterials(
      buildInput: input,
      buildOutput: output,
      materials: <String>['assets/zetti3d/zetti.fmat'],
    );
  });
}
