import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

/// Compiles Zetti's shader into `flutter_scene_generated/`, and the engine of
/// video sources in `rust/` for the system the app is built for.
void main(List<String> args) async {
  await build(args, (BuildInput input, BuildOutputBuilder output) async {
    await buildMaterials(
      buildInput: input,
      buildOutput: output,
      materials: <String>['assets/zetti3d/zetti.fmat'],
    );
    if (input.config.buildCodeAssets) await _buildEngine(input, output);
  });
}

Future<void> _buildEngine(BuildInput input, BuildOutputBuilder output) async {
  final CodeConfig code = input.config.code;
  final String target = switch ((code.targetOS, code.targetArchitecture)) {
    (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
    (OS.android, Architecture.arm64) => 'aarch64-linux-android',
    (OS.android, Architecture.arm) => 'armv7-linux-androideabi',
    (OS.android, Architecture.x64) => 'x86_64-linux-android',
    // Where the tests run on the build server.
    (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
    (final OS os, final Architecture cpu) => throw UnsupportedError('Zentro is not made for $os on $cpu.'),
  };
  final Uri rust = input.packageRoot.resolve('rust/');
  final Map<String, String> environment = <String, String>{};
  // Messages of the libraries name source files. A published app must not tell
  // the folders of the computer that built it.
  final Map<String, String> system = Platform.environment;
  final String? home = system['USERPROFILE'] ?? system['HOME'];
  final List<String> flags = <String>[
    if (home != null) '--remap-path-prefix=$home=~',
    if (system['CARGO_HOME'] case final String cargoHome) '--remap-path-prefix=$cargoHome=cargo',
    '--remap-path-prefix=${rust.toFilePath()}=',
  ];
  if (code.targetOS == OS.android) {
    final CCompilerConfig? tools = code.cCompiler;
    if (tools == null) throw StateError('Building for Android needs the NDK.');
    final String clang = tools.compiler.toFilePath();
    // clang names the 32-bit system differently from Rust.
    final String triple = target.replaceFirst('armv7-', 'armv7a-');
    final String to = '--target=$triple${code.android.targetNdkApi}';
    final String name = target.replaceAll('-', '_');
    environment.addAll(<String, String>{
      'CC_$name': clang,
      'AR_$name': tools.archiver.toFilePath(),
      'CFLAGS_$name': to,
      'CARGO_TARGET_${name.toUpperCase()}_LINKER': clang,
    });
    flags.add('-Clink-arg=$to');
  }
  environment['CARGO_ENCODED_RUSTFLAGS'] = flags.join('\x1f'); // paths may hold spaces
  // Named in full: the usual toolchain of a Windows computer may be the one
  // for GNU, which Flutter's own libraries are not built with.
  final List<String> cargo = Platform.isWindows
      ? <String>['rustup', 'run', 'stable-x86_64-pc-windows-msvc', 'cargo']
      : <String>['cargo'];
  final Uri folder = rust.resolve('target/app/');
  final ProcessResult result = await Process.run(
    cargo.first,
    <String>[
      ...cargo.skip(1),
      'build', '--release', '--locked', '--package', 'zentro_engine', '--target', target,
      '--target-dir', folder.toFilePath(), //
    ],
    workingDirectory: rust.toFilePath(),
    environment: environment,
  );
  if (result.exitCode != 0) {
    throw StateError('The engine in rust/ did not build (rustup target add $target?):\n${result.stderr}');
  }
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'engine/native.dart',
      linkMode: DynamicLoadingBundled(),
      file: folder.resolve('$target/release/${code.targetOS.dylibFileName('zentro_engine')}'),
    ),
  );
  output.dependencies.addAll(<Uri>[
    rust.resolve('Cargo.toml'),
    rust.resolve('Cargo.lock'),
    input.packageRoot.resolve('assets/certs/roots.pem'),
    for (final String crate in <String>['zentro_engine', 'zentro_newpipe_extractor']) ...<Uri>[
      rust.resolve('$crate/Cargo.toml'),
      await for (final FileSystemEntity file in Directory.fromUri(rust.resolve('$crate/src/')).list(recursive: true))
        if (file is File) file.uri,
    ],
  ]);
}
