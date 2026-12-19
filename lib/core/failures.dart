import 'l10n/app_strings.dart';

enum FailureKind {
  network,
  timeout,
  apiError,
  notFound,
  playbackUnavailable,
  storage,
  validation,
  cancelled,
  unknown,
}

/// A typed failure. [message] is an English note for logs and tests; what the
/// user reads comes from [failureText] in the interface language.
class AppFailure implements Exception {
  const AppFailure(
    this.kind,
    this.message, {
    this.messageKey,
    this.detail,
    this.statusCode,
    this.retryable = false,
  });

  final FailureKind kind;
  final String message;

  /// A key of [AppStrings] for failures with a wording of their own.
  final String? messageKey;
  final String? detail;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() => 'AppFailure($kind, $message${detail == null ? '' : ', $detail'})';
}

/// The user-facing message for any thrown object, in the interface language.
String failureText(AppStrings strings, Object error) {
  if (error is! AppFailure) return strings.errorGeneric;
  final String? own = error.messageKey == null ? null : strings.values[error.messageKey];
  if (own != null) return own;
  return switch (error.kind) {
    FailureKind.network => strings.errorNetwork,
    FailureKind.timeout => strings.errorTimeout,
    FailureKind.apiError => strings.errorCatalog,
    FailureKind.notFound => strings.errorNotFound,
    FailureKind.storage => strings.errorStorage,
    FailureKind.playbackUnavailable => strings.playbackFailed,
    FailureKind.validation || FailureKind.cancelled || FailureKind.unknown => strings.errorGeneric,
  };
}
