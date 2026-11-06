import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/services/manual_sync_selection.dart';
import 'package:jm_notes/services/sync_coordinator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'library_features_test.dart' show MemoryLibrary;
import 'support/fake_auth_client.dart';

class _Coordinator extends SyncCoordinator {
  final calls = <(String, bool)>[];
  @override
  Future<ManualSyncResult> synchronizeNow(
    String userId, {
    ManualSyncSelection? selection,
    bool manual = true,
  }) async {
    calls.add((userId, manual));
    return ManualSyncResult.completed;
  }
}

class _Pages extends TextDocRepository {
  _Pages() : super.forTesting(local: MemoryLibrary());
  int loads = 0;
  @override
  Future<void> loadInitial(String userId) async {
    loads++;
  }

  @override
  Stream<List<NotePage>> watchPages() => const Stream.empty();
}

void main() {
  test(
    'offline/refresh events retain local streams; reconnect syncs the account with consent',
    () async {
      final auth = FakeAuthClient()..currentSession = testSession();
      final network = StreamController<bool>.broadcast(sync: true);
      final coordinator = _Coordinator();
      final pages = _Pages();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((_) => auth.events.stream),
          currentUserProvider.overrideWith((ref) {
            ref.watch(authStateProvider);
            return auth.currentUser;
          }),
          isOnlineProvider.overrideWith((_) => network.stream),
          syncEnabledProvider.overrideWith((_) => true),
          syncCoordinatorProvider.overrideWithValue(coordinator),
          textDocRepositoryProvider.overrideWithValue(pages),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await auth.events.close();
        await network.close();
      });
      container.listen(automaticSyncProvider, (_, __) {});
      container.listen(homePagesProvider, (_, __) {});
      await container.pump();
      expect(pages.loads, 1);
      network.add(false);
      auth.events.addError(AuthRetryableFetchException(message: 'offline'));
      await container.pump();
      expect(coordinator.calls, isEmpty);
      expect(pages.loads, 1);

      network.add(true);
      await container.pump();
      expect(coordinator.calls, [('original-user', false)]);
      // Refreshed sessions contain a new User instance with the same account ID.
      auth.currentSession = testSession();
      auth.emit(AuthChangeEvent.tokenRefreshed);
      await container.pump();
      expect(coordinator.calls.length, 2);
      expect(pages.loads, 1, reason: 'Refreshing must not reload the library');

      container.read(syncEnabledProvider.notifier).state = false;
      await container.pump();
      network.add(false);
      await container.pump();
      network.add(true);
      auth.emit(AuthChangeEvent.tokenRefreshed);
      await container.pump();
      expect(coordinator.calls.length, 2);

      container.read(syncEnabledProvider.notifier).state = true;
      await container.pump();
      expect(coordinator.calls.length, 3);
      auth.currentSession = testSession('another-user');
      auth.emit(AuthChangeEvent.signedIn);
      await container.pump();
      expect(coordinator.calls.last, ('another-user', false));
      expect(pages.loads, 2);
      auth.currentSession = null;
      auth.emit(AuthChangeEvent.signedOut);
      await container.pump();
      network.add(false);
      await container.pump();
      network.add(true);
      await container.pump();
      expect(
        coordinator.calls.length,
        4,
        reason: 'No cloud work after sign-out',
      );
    },
  );
}
