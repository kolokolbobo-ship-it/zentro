import 'dart:async';

import 'package:dio/dio.dart';

/// A small cancellation primitive that does not leak the HTTP client into
/// feature code. Controllers cancel the previous request when a new query is
/// issued; the transport is cancelled through [Dio]'s token.
class RequestCanceller {
  final DioCancelToken _token = DioCancelToken();

  bool get isCancelled => _token.isCancelled;

  CancelToken get dioToken => _token.token;

  void cancel([Object? reason]) => _token.cancel(reason);
}

class DioCancelToken {
  DioCancelToken() {
    token = CancelToken();
    _subscription = token.whenCancel.then((_) {
      isCancelled = true;
    });
  }

  late final CancelToken token;
  late final Future<void> _subscription;
  bool isCancelled = false;

  void cancel([Object? reason]) {
    if (!token.isCancelled) token.cancel(reason ?? 'cancelled');
    isCancelled = true;
  }

  Future<void> dispose() async {
    if (!token.isCancelled) token.cancel('disposed');
    await _subscription;
  }
}
