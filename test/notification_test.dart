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

  setUp(() {
    const channel = MethodChannel('jm_notes/notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'configured': false},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  for (final allow in [false, true]) {
    testWidgets(
      'first bell visit remembers notification choice: $allow',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        const channel = MethodChannel('jm_notes/notifications');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var hasChoice = false;
        var enabled = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'status') {
            return {
              'configured': true,
              'allowed': true,
              'enabled': enabled,
              'hasChoice': hasChoice,
            };
          }
          if (call.method == 'setEnabled') {
            hasChoice = true;
            enabled = (call.arguments as Map)['enabled'] as bool;
            return true;
          }
          fail('Unexpected call');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notificationServiceProvider('a').overrideWith(
                (ref) => NotificationService(
                  'a',
                  watchAnnouncements: () => Stream.value([_announcement]),
                  watchReadIds: () => Stream.value({}),
                  saveReadIds: (_) async {},
                ),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: NotificationBell(userId: 'a')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Notifications'));
        await tester.pumpAndSettle();
        expect(find.text('Get app updates?'), findsOneWidget);
        await tester.tap(find.text(allow ? 'Allow' : 'Not now'));
        await tester.pumpAndSettle();
        expect(enabled, allow);
        expect(hasChoice, isTrue);
        expect(find.byType(NotificationSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(NotificationSheet))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Notifications'));
        await tester.pumpAndSettle();
        expect(find.text('Get app updates?'), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('Android permission block shows the switch off', (tester) async {
    const channel = MethodChannel('jm_notes/notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'configured': true, 'allowed': false, 'enabled': true},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: NotificationSettingsTile())),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
  });

  test('resuming a healthy inbox reuses its connections', () async {
    SharedPreferences.setMockInitialValues({});
    var subscriptions = 0;
    final inbox = NotificationService(
      'a',
      watchAnnouncements: () {
        subscriptions++;
        return Stream.value([_announcement]);
      },
      watchReadIds: () => Stream.value({}),
      saveReadIds: (_) async {},
    );
    await inbox.ready;
    await Future<void>.delayed(Duration.zero);
    await inbox.resume();
    await inbox.resume();
    expect(subscriptions, 1);
    inbox.dispose();
  });

  test('read state is per account and old export history is ignored', () async {
    SharedPreferences.setMockInitialValues({
      'notifications_v1_a': ['{"title":"PDF ready"}'],
    });
    NotificationService inbox(String account) => NotificationService(
      account,
      watchAnnouncements: () => Stream.value([_announcement]),
      watchReadIds: () => Stream.value({}),
      saveReadIds: (_) async {},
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

  testWidgets('opening the inbox keeps updates unread until tapped', (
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
              watchReadIds: () => Stream.value({}),
              saveReadIds: (_) async {},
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
    expect(
      find.byKey(const ValueKey('notification_unread_dot')),
      findsOneWidget,
    );
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notification_announcement-1')));
    await tester.pumpAndSettle();
    expect(find.text('Show less'), findsOneWidget);
    expect(find.text('New'), findsNothing);
    expect(find.byKey(const ValueKey('notification_unread_dot')), findsNothing);
  });

  test(
    'read state restores from the server on a device with no cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final serverReads = <String, Set<String>>{};
      NotificationService inbox(String account) => NotificationService(
        account,
        watchAnnouncements: () => Stream.value([_announcement]),
        watchReadIds: () => Stream.value({...?serverReads[account]}),
        saveReadIds:
            (ids) async =>
                serverReads.putIfAbsent(account, () => {}).addAll(ids),
      );
      final first = inbox('a');
      await first.ready;
      await Future<void>.delayed(Duration.zero);
      await first.markRead([_announcement.id]);
      expect(serverReads['a'], {_announcement.id});
      first.dispose();

      SharedPreferences.setMockInitialValues({});
      final restored = inbox('a');
      final other = inbox('b');
      await Future.wait([restored.ready, other.ready]);
      await Future<void>.delayed(Duration.zero);
      expect(restored.unread, 0);
      expect(other.unread, 1);
      restored.dispose();
      other.dispose();
    },
  );

  test('reading one update keeps other updates unread', () async {
    SharedPreferences.setMockInitialValues({});
    final inbox = NotificationService(
      'a',
      watchAnnouncements:
          () => Stream.value([
            _announcement,
            const AppAnnouncement(
              id: 'second',
              title: 'Another update',
              body: 'More news.',
            ),
          ]),
      watchReadIds: () => Stream.value({}),
      saveReadIds: (_) async {},
    );
    await inbox.ready;
    await Future<void>.delayed(Duration.zero);
    await inbox.markRead([_announcement.id]);
    expect(inbox.isRead(_announcement.id), isTrue);
    expect(inbox.isRead('second'), isFalse);
    expect(inbox.unread, 1);
    inbox.dispose();
  });

  test('read updates made offline retry when the inbox reconnects', () async {
    SharedPreferences.setMockInitialValues({});
    var offline = true;
    final saved = Completer<List<String>>();
    final inbox = NotificationService(
      'a',
      watchAnnouncements: () => Stream.value([_announcement]),
      watchReadIds: () => Stream.value({}),
      saveReadIds: (ids) async {
        if (offline) throw StateError('offline');
        if (!saved.isCompleted) saved.complete(ids);
      },
    );
    await inbox.ready;
    await Future<void>.delayed(Duration.zero);
    await inbox.markRead([_announcement.id]);
    expect(inbox.unread, 0);
    expect(saved.isCompleted, isFalse);
    offline = false;
    await inbox.refresh();
    expect(await saved.future, [_announcement.id]);
    inbox.dispose();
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
      final toggle = find.byType(Switch);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
