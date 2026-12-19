import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The folder for the database and downloads. A test build made with
/// `--dart-define=ZENTRO_DATA_DIR=...` keeps its data elsewhere, so checking
/// the app never touches a real profile.
Future<Directory> appDataFolder() async {
  const String custom = String.fromEnvironment('ZENTRO_DATA_DIR');
  if (custom.isEmpty) return getApplicationSupportDirectory();
  return Directory(custom).create(recursive: true);
}
