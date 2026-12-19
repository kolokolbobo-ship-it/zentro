import 'dart:async';

/// Lets the UI stop a long import. Database writes happen in one transaction,
/// so stopping before the end leaves the existing profile exactly as it was.
class ImportCancelToken {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const ImportCancelled();
  }
}

class ImportCancelled implements Exception {
  const ImportCancelled();

  @override
  String toString() => 'ImportCancelled';
}
