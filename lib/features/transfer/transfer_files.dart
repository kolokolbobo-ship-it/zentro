import 'dart:io';
import 'dart:typed_data';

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

  Future<ChosenFile?> pick({required String title, required String extension}) async {
    final PlatformFile? file = await FilePicker.pickFile(
      dialogTitle: title,
      type: FileType.custom,
      allowedExtensions: <String>[extension],
    );
    if (file == null) return null;
    final String? path = file.path;
    if (path != null) return ChosenFile(path);

    // Android can hand out a document without a path. A history archive may be
    // far larger than the memory, so it is copied piece by piece.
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

  /// Returns false when the user closed the dialog.
  Future<bool> save({required String title, required String name, required Uint8List bytes}) async {
    final Uri? saved = await FilePicker.saveFile(
      dialogTitle: title,
      fileName: name,
      bytes: bytes,
      mimeType: 'application/octet-stream',
    );
    return saved != null;
  }
}

final Provider<TransferFiles> transferFilesProvider = Provider<TransferFiles>(
  (Ref ref) => const TransferFiles(),
);
