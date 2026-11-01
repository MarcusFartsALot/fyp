import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/app_notification.dart';
import '../services/notification_service.dart';
import 'providers.dart';

final notificationServiceProvider =
    ChangeNotifierProvider.family<NotificationService, String>(
      (ref, userId) => NotificationService(userId),
    );

/// Keep event collection alive across library, settings and editor routes.
final notificationEventsProvider = Provider<void>((ref) {
  final id = ref.watch(currentUserProvider.select((user) => user?.id));
  if (id == null) return;
  final service = ref.read(notificationServiceProvider(id));
  service.active = true;
  ref.onDispose(() {
    service.active = false;
    unawaited(service.alerts.clear());
  });
  void onSync(AsyncValue<String> next) {
    final message = next.valueOrNull;
    if (message != null) {
      unawaited(
        service.add(
          title: 'Sync needs attention',
          body: message,
          kind: NotificationKind.sync,
        ),
      );
    }
  }

  ref.listen(syncErrorProvider, (_, next) => onSync(next));
  ref.listen(textDocSyncErrorProvider, (_, next) => onSync(next));
});
