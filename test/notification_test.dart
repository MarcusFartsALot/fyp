import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/app_notification.dart';
import 'package:jm_notes/providers/notification_provider.dart';
import 'package:jm_notes/screens/settings/notification_settings_tile.dart';
import 'package:jm_notes/services/notification_service.dart';
import 'package:jm_notes/widgets/common/notification_bell.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _announcement = AppAnnouncement(
  id: 'announcement-1',
  title: 'App update',
  body: 'A new version is available.',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('read state is per account and old export history is ignored', () async {
    SharedPreferences.setMockInitialValues({
      'notifications_v1_a': ['{"title":"PDF ready"}'],
    });
    NotificationService inbox(String account) => NotificationService(
      account,
      watchAnnouncements: () => Stream.value([_announcement]),
    );

    final first = inbox('a');
    await first.ready;
    await Future<void>.delayed(Duration.zero);
    expect(first.items.single.title, 'App update');
    expect(first.unread, 1);
    await first.markRead([_announcement.id]);
    first.dispose();

    final restored = inbox('a');
    final other = inbox('b');
    await Future.wait([restored.ready, other.ready]);
    await Future<void>.delayed(Duration.zero);
    expect(restored.unread, 0);
    expect(other.unread, 1);
    restored.dispose();
    other.dispose();
  });

  testWidgets('bell displays only announcement text and marks the feed read', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider('a').overrideWith(
            (ref) => NotificationService(
              'a',
              watchAnnouncements: () => Stream.value([_announcement]),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: NotificationBell(userId: 'a')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification_unread_dot')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    final sheet = find.byType(NotificationSheet);
    expect(
      find.descendant(of: sheet, matching: find.text(_announcement.title)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text(_announcement.body)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('notification_unread_dot')), findsNothing);
  });

  testWidgets(
    'device push setting can be switched on and off',
    (tester) async {
      const channel = MethodChannel('jm_notes/notifications');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var enabled = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') {
          return {'configured': true, 'allowed': true, 'enabled': enabled};
        }
        if (call.method == 'setEnabled') {
          enabled = (call.arguments as Map)['enabled'] as bool;
          return true;
        }
        fail('Unexpected method: ${call.method}');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NotificationSettingsTile())),
      );
      await tester.pumpAndSettle();
      final toggle = find.byType(SwitchListTile);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
