import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants.dart';

/// A file chosen by the user. [cleanUp] removes the temporary copy, if one had
/// to be made; the user's own file is never touched.
class ChosenFile {
  ChosenFile(this.path, {this._isCopy = false});

  final String path;
  final bool _isCopy;

  Future<void> cleanUp() async {
    try {
      if (_isCopy) await File(path).delete();
      if (isAndroid) await FilePicker.clearTemporaryFiles();
    } catch (_) {
      // The system empties its temporary folder by itself.
    }
  }
}

/// System file dialogs, behind one class so tests can replace them.
class TransferFiles {
  const TransferFiles();

  Future<ChosenFile?> pickImage({required String title}) async =>
      _chosen(await FilePicker.pickFile(dialogTitle: title, type: FileType.image), 'image');

  Future<ChosenFile?> _chosen(PlatformFile? file, String extension) async {
    if (file == null) return null;
    final String? path = file.path;
    if (path != null) return ChosenFile(path);

    // Android can hand out a document without a path.
    final Directory temp = await getTemporaryDirectory();
    final File copy = File(
      '${temp.path}/zentro-import-${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    try {
      await file.readAsByteStream().cast<List<int>>().pipe(copy.openWrite());
    } catch (_) {
      if (copy.existsSync()) await copy.delete();
      rethrow;
    }
    return ChosenFile(copy.path, isCopy: true);
  }

}

final Provider<TransferFiles> transferFilesProvider = Provider<TransferFiles>(
  (Ref ref) => const TransferFiles(),
);
