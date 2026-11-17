import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/app_notification.dart';
import '../services/notification_service.dart';
import 'providers.dart';

final notificationServiceProvider = ChangeNotifierProvider.autoDispose
    .family<NotificationService, String>(
      (ref, userId) => NotificationService(
        userId,
        watchAnnouncements:
            () => Supabase.instance.client
                .from('notification')
                .stream(primaryKey: const ['id'])
                .order('published_at', ascending: false)
                .limit(100)
                .map((rows) => rows.map(AppAnnouncement.fromJson).toList()),
      ),
    );

final announcementFeedProvider = Provider<void>((ref) {
  final id = ref.watch(currentUserProvider.select((user) => user?.id));
  if (id != null) ref.watch(notificationServiceProvider(id).notifier);
});
