import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Retries explicitly queued work when a network becomes available.
///
/// Connectivity is only a hint: every attempt still calls the sync function,
/// which must verify HTTPS/API reachability and preserve failed work. This
/// coordinator never decides what work is eligible; the authenticated app
/// supplies a role-scoped callback.
class ConnectivityAwareSyncCoordinator {
  ConnectivityAwareSyncCoordinator({
    required Stream<List<ConnectivityResult>> connectivityChanges,
    required Future<List<ConnectivityResult>> Function() checkConnectivity,
    required Future<void> Function() syncPending,
  })  : _connectivityChanges = connectivityChanges,
        _checkConnectivity = checkConnectivity,
        _syncPending = syncPending;

  final Stream<List<ConnectivityResult>> _connectivityChanges;
  final Future<List<ConnectivityResult>> Function() _checkConnectivity;
  final Future<void> Function() _syncPending;

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _syncing = false;
  bool _retryAfterCurrent = false;
  bool _closed = false;

  bool get isSyncing => _syncing;

  /// Starts monitoring and checks the current connection once.
  ///
  /// Calling [start] more than once does not create duplicate subscriptions.
  void start() {
    if (_closed || _subscription != null) return;
    _subscription = _connectivityChanges.listen(
      (results) {
        if (_hasNetworkInterface(results)) {
          unawaited(retryNow());
        }
      },
      onError: (_) {
        // Network-status reporting is advisory and must not crash the app.
      },
    );
    unawaited(retryNow());
  }

  /// Retries after sign-in or when the app returns to the foreground.
  Future<void> retryNow() async {
    if (_closed) return;
    if (_syncing) {
      _retryAfterCurrent = true;
      return;
    }

    _syncing = true;
    try {
      final results = await _checkConnectivity();
      if (_closed || !_hasNetworkInterface(results)) return;
      await _syncPending();
    } catch (_) {
      // The sync implementation preserves pending records on every failure.
      // A later connectivity event or app resume will trigger another try.
    } finally {
      _syncing = false;
      if (!_closed && _retryAfterCurrent) {
        _retryAfterCurrent = false;
        unawaited(retryNow());
      }
    }
  }

  Future<void> close() async {
    _closed = true;
    _retryAfterCurrent = false;
    await _subscription?.cancel();
    _subscription = null;
  }

  bool _hasNetworkInterface(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
