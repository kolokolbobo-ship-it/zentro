/// Lets the UI stop a long import. Database writes happen in one transaction,
/// so stopping before the end leaves the existing profile exactly as it was.
class ImportCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (isCancelled) throw const ImportCancelled();
  }
}

class ImportCancelled implements Exception {
  const ImportCancelled();

  @override
  String toString() => 'ImportCancelled';
}
