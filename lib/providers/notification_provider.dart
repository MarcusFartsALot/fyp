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
        watchReadIds:
            () => Supabase.instance.client
                .from('notification_recipients')
                .stream(primaryKey: const ['notification_id', 'profile_id'])
                .eq('profile_id', userId)
                .map(
                  (rows) =>
                      rows
                          .where((row) => row['read_at'] != null)
                          .map((row) => row['notification_id'] as String)
                          .toSet(),
                ),
        saveReadIds: (ids) async {
          final client = Supabase.instance.client;
          if (client.auth.currentUser?.id != userId) {
            throw StateError('The notification account changed');
          }
          await client
              .from('notification_recipients')
              .update({'read_at': DateTime.now().toUtc().toIso8601String()})
              .eq('profile_id', userId)
              .inFilter('notification_id', ids)
              .isFilter('read_at', null);
        },
      ),
    );

final announcementFeedProvider = Provider<void>((ref) {
  final id = ref.watch(currentUserProvider.select((user) => user?.id));
  if (id != null) ref.watch(notificationServiceProvider(id).notifier);
});
