import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/data/connectivity_aware_sync_coordinator.dart';

void main() {
  group('ConnectivityAwareSyncCoordinator', () {
    late StreamController<List<ConnectivityResult>> changes;
    late List<ConnectivityResult> currentConnection;

    setUp(() {
      changes = StreamController<List<ConnectivityResult>>.broadcast();
      currentConnection = [ConnectivityResult.none];
    });

    tearDown(() async {
      await changes.close();
    });

    test('does not sync while the device reports no network', () async {
      var syncCalls = 0;
      final coordinator = ConnectivityAwareSyncCoordinator(
        connectivityChanges: changes.stream,
        checkConnectivity: () async => currentConnection,
        syncPending: () async { syncCalls++; },
      );

      coordinator.start();
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 0);
      await coordinator.close();
    });

    test('checks real connectivity again before syncing after a network event',
        () async {
      var syncCalls = 0;
      final coordinator = ConnectivityAwareSyncCoordinator(
        connectivityChanges: changes.stream,
        checkConnectivity: () async => currentConnection,
        syncPending: () async { syncCalls++; },
      );

      coordinator.start();
      await Future<void>.delayed(Duration.zero);
      changes.add([ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      expect(syncCalls, 0);

      currentConnection = [ConnectivityResult.wifi];
      changes.add([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 1);
      await coordinator.close();
    });

    test('coalesces overlapping network events without parallel syncs',
        () async {
      currentConnection = [ConnectivityResult.wifi];
      final firstSync = Completer<void>();
      var syncCalls = 0;
      var activeCalls = 0;
      var maximumActiveCalls = 0;
      final coordinator = ConnectivityAwareSyncCoordinator(
        connectivityChanges: changes.stream,
        checkConnectivity: () async => currentConnection,
        syncPending: () async {
          syncCalls++;
          activeCalls++;
          if (activeCalls > maximumActiveCalls) {
            maximumActiveCalls = activeCalls;
          }
          try {
            if (syncCalls == 1) await firstSync.future;
          } finally {
            activeCalls--;
          }
        },
      );

      coordinator.start();
      await Future<void>.delayed(Duration.zero);
      expect(syncCalls, 1);
      expect(coordinator.isSyncing, isTrue);

      changes
        ..add([ConnectivityResult.mobile])
        ..add([ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      expect(syncCalls, 1);

      firstSync.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 2);
      expect(maximumActiveCalls, 1);
      await coordinator.close();
    });

    test('a failed attempt does not stop later connectivity retries',
        () async {
      currentConnection = [ConnectivityResult.wifi];
      var syncCalls = 0;
      final coordinator = ConnectivityAwareSyncCoordinator(
        connectivityChanges: changes.stream,
        checkConnectivity: () async => currentConnection,
        syncPending: () async {
          syncCalls++;
          if (syncCalls == 1) throw StateError('API temporarily unavailable');
        },
      );

      coordinator.start();
      await Future<void>.delayed(Duration.zero);
      expect(syncCalls, 1);

      changes.add([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 2);
      await coordinator.close();
    });

    test('start is idempotent and close stops future retries', () async {
      currentConnection = [ConnectivityResult.wifi];
      var syncCalls = 0;
      final coordinator = ConnectivityAwareSyncCoordinator(
        connectivityChanges: changes.stream,
        checkConnectivity: () async => currentConnection,
        syncPending: () async { syncCalls++; },
      );

      coordinator
        ..start()
        ..start();
      await Future<void>.delayed(Duration.zero);
      expect(syncCalls, 1);

      await coordinator.close();
      changes.add([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 1);
    });
  });
}
