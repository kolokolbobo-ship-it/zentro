import 'package:flutter/foundation.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'zetti_animation.dart';
import 'zetti_animator.dart';

const String zettiModelAsset = 'assets/zetti3d/zetti.glb';
const String _zettiMaterialAsset = 'assets/zetti3d/zetti.fmat';

/// The one loaded 3D Zetti. Compiling the engine's shaders blocks the UI for
/// about a second on Windows, so the scene is built once, early, and lent to
/// whichever view shows him; everyone else keeps the 2D mascot.
class ZettiScene implements ZettiRig {
  ZettiScene._(this.scene, this._clips, this._durations, this._ball, this._core, this._coreSource);

  static const bool _enabled = bool.fromEnvironment('ZETTI_3D', defaultValue: true);

  static ZettiScene? _ready;
  static Future<void>? _loading;
  static bool _lent = false;

  final Scene scene;
  final Map<ZettiAnimation, AnimationClip> _clips;
  final Map<ZettiAnimation, double> _durations;
  final Node _ball;
  final PreprocessedMaterial _core;
  final PhysicallyBasedMaterial _coreSource;

  /// World units are a tenth of the Blender model's: Zetti is 0.89 tall.
  static final PerspectiveCamera camera = PerspectiveCamera(
    fovRadiansY: 0.383,
    position: Vector3(0, 0.77, -4),
    target: Vector3(0, 0.695, 0),
  );

  static bool get available => _ready != null && !_lent;

  /// Loads the model and compiles its pipelines. Never throws: without a
  /// working GPU backend [available] simply stays false.
  static Future<void> warmUp() => _loading ??= _enabled ? _load() : Future<void>.value();

  static ZettiScene? borrow() {
    if (!available) return null;
    _lent = true;
    return _ready;
  }

  static void giveBack() => _lent = false;

  static Future<void> _load() async {
    try {
      await Scene.initializeStaticResources();
      final Node model = await Node.fromGlbAsset(zettiModelAsset);
      final Map<String, Animation> byName = <String, Animation>{
        for (final Animation animation in model.parsedAnimations) animation.name: animation,
      };
      final Map<ZettiAnimation, AnimationClip> clips = <ZettiAnimation, AnimationClip>{
        for (final ZettiAnimation animation in ZettiAnimation.values)
          animation: model.createAnimationClip(byName[animation.clip]!)..weight = 0,
      };
      final Map<PhysicallyBasedMaterial, Material> materials = <PhysicallyBasedMaterial, Material>{};
      await _relight(model, materials);
      final PhysicallyBasedMaterial core = materials.keys.firstWhere(
        (PhysicallyBasedMaterial material) => material.name == 'Zetti_Core',
      );
      final Scene scene = Scene()
        ..environment = EnvironmentMap.empty()
        ..add(model);
      await scene.warmUp(
        <RenderView>[RenderView(camera: camera)],
        sliceBudget: const Duration(milliseconds: 4),
      );
      _ready = ZettiScene._(
        scene,
        clips,
        <ZettiAnimation, double>{
          for (final ZettiAnimation animation in ZettiAnimation.values)
            animation: byName[animation.clip]!.endTime,
        },
        model.getChildByName('Zetti_Ball')!..visible = false,
        materials[core]! as PreprocessedMaterial,
        core,
      );
    } catch (error) {
      debugPrint('Zetti 3D is unavailable, keeping the 2D mascot: $error');
    }
  }

  /// Swaps the engine's PBR shader for Zetti's own much lighter one.
  static Future<void> _relight(
    Node node,
    Map<PhysicallyBasedMaterial, Material> done,
  ) async {
    for (final MeshPrimitive primitive in node.mesh?.primitives ?? const <MeshPrimitive>[]) {
      final Material material = primitive.material;
      if (material is PhysicallyBasedMaterial) {
        primitive.material = done[material] ??= await _toy(material);
      }
    }
    for (final Node child in node.children) {
      await _relight(child, done);
    }
  }

  static Future<Material> _toy(PhysicallyBasedMaterial source) async {
    final TextureSource? texture = source.baseColorTexture;
    if (source.name == 'Zetti_Halo') {
      return UnlitMaterial(colorTexture: texture)
        ..baseColorFactor = source.emissiveFactor.clone()
        ..alphaMode = AlphaMode.blend
        ..doubleSided = true;
    }
    final PreprocessedMaterial toy = await loadFmatMaterial(_zettiMaterialAsset);
    toy.parameters
      ..setVec4('base_color', source.baseColorFactor)
      ..setFloat('metallic', source.metallicFactor)
      ..setFloat('roughness', source.roughnessFactor)
      ..setVec3('emissive', source.emissiveFactor.xyz);
    final gpuTexture = texture?.sampledTexture;
    if (gpuTexture != null) {
      toy.parameters.setTexture(
        'base_color_texture',
        gpuTexture,
        sampler: texture!.sampledSampler,
      );
    }
    return toy;
  }

  @override
  double durationOf(ZettiAnimation animation) => _durations[animation]!;

  @override
  void pose(ZettiAnimation animation, double time, double weight) {
    _clips[animation]!
      ..weight = weight
      ..seek(time);
    // The engine multiplies scales while blending, which would let the shrunken
    // ball flash up between any two clips.
    if (animation == ZettiAnimation.football) _ball.visible = weight > 0.9;
  }

  /// Clears the blend before a new borrower starts.
  void reset() {
    for (final AnimationClip clip in _clips.values) {
      clip.weight = 0;
    }
    _ball.visible = false;
  }

  /// Clips animate the glow of the original material; pass it on.
  void syncGlow() => _core.parameters.setVec3(
    'emissive',
    _coreSource.emissiveFactor.xyz * _coreSource.emissiveStrength,
  );
}
