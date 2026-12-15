enum FailureKind {
  network,
  timeout,
  missingApiKey,
  invalidApiKey,
  quotaExceeded,
  apiError,
  notFound,
  playbackUnavailable,
  storage,
  validation,
  cancelled,
  unknown,
}

/// A typed, user-presentable failure. Raw API messages stay in [detail] and
/// must never be shown as the primary message.
class AppFailure implements Exception {
  const AppFailure(
    this.kind,
    this.message, {
    this.detail,
    this.statusCode,
    this.retryable = false,
  });

  final FailureKind kind;
  final String message;
  final String? detail;
  final int? statusCode;
  final bool retryable;

  bool get needsApiKey =>
      kind == FailureKind.missingApiKey || kind == FailureKind.invalidApiKey;

  @override
  String toString() => 'AppFailure($kind, $message${detail == null ? '' : ', $detail'})';
}

AppFailure failureFromDio(Object error) {
  // Kept in the data layer to avoid importing dio into every feature.
  return AppFailure(FailureKind.unknown, 'Something went wrong.', detail: '$error');
}

/// The user-facing message for any thrown object. Raw details are never shown
/// as the primary message.
String userFailureMessage(Object error) {
  if (error is AppFailure) return error.message;
  return 'Something went wrong. Please try again.';
}
