import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/app_notification.dart';
import 'package:jm_notes/providers/notification_provider.dart';
import 'package:jm_notes/screens/home/home_shell.dart';
import 'package:jm_notes/screens/settings/notification_settings_tile.dart';
import 'package:jm_notes/services/notification_service.dart';
import 'package:jm_notes/widgets/common/notification_bell.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _announcement = AppAnnouncement(
  id: 'announcement-1',
  title: 'App update',
  body: 'New version available.\nOpen to see changes.',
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
    expect(find.text('Expand'), findsNothing);
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notification_announcement-1')));
    await tester.pumpAndSettle();
    expect(find.text('Show less'), findsNothing);
    expect(find.text('New'), findsNothing);
    expect(find.byKey(const ValueKey('notification_unread_dot')), findsNothing);
  });

  testWidgets('a long update expands, marks itself read, and can collapse', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    const longUpdate = AppAnnouncement(
      id: 'announcement-2',
      title: 'Library changes',
      body:
          'This release improves search results and makes document imports faster.You can now find recently opened documents.\n\n'
          'See https://example.com/ReleaseNotes for v1.4.2.',
    );
    final savedIds = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider('a').overrideWith(
            (ref) => NotificationService(
              'a',
              watchAnnouncements:
                  () => Stream.value([longUpdate, _announcement]),
              watchReadIds: () => Stream.value({}),
              saveReadIds: (ids) async => savedIds.addAll(ids),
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
    final body = find.text(
      'This release improves search results and makes document imports faster. You can now find recently opened documents.\n\n'
      'See https://example.com/ReleaseNotes for v1.4.2.',
    );
    final preview = tester.widget<Text>(body);
    expect(preview.maxLines, 2);
    expect(find.text('New'), findsNWidgets(2));
    await tester.tap(find.text('Expand'));
    await tester.pumpAndSettle();
    final expandedBody = tester.widget<Text>(body);
    final collapse = find.text('Show less');
    expect(expandedBody.maxLines, isNull);
    expect(expandedBody.style?.fontSize, preview.style?.fontSize);
    expect(expandedBody.style?.height, 1.55);
    expect(tester.getTopLeft(collapse).dx, tester.getTopLeft(body).dx);
    expect(savedIds, [longUpdate.id]);
    expect(find.text('New'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification_unread_dot')),
      findsOneWidget,
    );
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(body).maxLines, 2);
    expect(find.text('New'), findsOneWidget);
    expect(savedIds, [longUpdate.id]);
  });

  testWidgets('the inbox covers the tab bar and scrolls to the last card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final rootNavigator = GlobalKey<NavigatorState>();
    final updates = List.generate(
      8,
      (index) => AppAnnouncement(
        id: 'card-$index',
        title: 'Update $index',
        body: 'Small app update.',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider('a').overrideWith(
            (ref) => NotificationService(
              'a',
              watchAnnouncements: () => Stream.value(updates),
              watchReadIds: () => Stream.value({}),
              saveReadIds: (_) async {},
            ),
          ),
        ],
        child: MaterialApp(
          navigatorKey: rootNavigator,
          home: Scaffold(
            extendBody: true,
            bottomNavigationBar: LibraryNavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
            ),
            body: Navigator(
              onGenerateRoute:
                  (_) => MaterialPageRoute<void>(
                    builder:
                        (_) =>
                            const Scaffold(body: NotificationBell(userId: 'a')),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    final sheet = find.byType(NotificationSheet);
    expect(Navigator.of(tester.element(sheet)), rootNavigator.currentState);
    expect(find.byType(LibraryNavigationBar).hitTestable(), findsNothing);

    final list = find.descendant(of: sheet, matching: find.byType(ListView));
    final lastCard = find.byKey(ValueKey('notification_${updates.last.id}'));
    await tester.scrollUntilVisible(lastCard, 300);
    await tester.drag(list, const Offset(0, -160));
    await tester.pumpAndSettle();
    final bottomSafeEdge =
        tester.view.physicalSize.height - tester.view.padding.bottom;
    expect(tester.getBottomRight(lastCard).dy, lessThan(bottomSafeEdge));
    expect(lastCard.hitTestable(), findsOneWidget);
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

  for (final outcome in ['success', 'failure', 'cancel']) {
    testWidgets(
      'Background alerts responds before Firebase finishes ($outcome)',
      (tester) async {
        const channel = MethodChannel('jm_notes/notifications');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final enrollment = Completer<bool>();
        final choices = <bool>[];
        var enabled = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'status':
              return {'configured': true, 'allowed': true, 'enabled': enabled};
            case 'setEnabled':
              enabled = (call.arguments as Map)['enabled'] as bool;
              choices.add(enabled);
              if (!enabled) return true;
              if (await enrollment.future) return true;
              enabled = false;
              throw PlatformException(code: 'push_subscription');
            default:
              fail('Unexpected method: ${call.method}');
          }
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NotificationSettingsTile())),
        );
        await tester.pumpAndSettle();
        final toggle = find.byType(Switch);
        await tester.tap(toggle);
        await tester.pump();

        expect(choices, [true]);
        expect(enrollment.isCompleted, isFalse);
        expect(tester.widget<Switch>(toggle).value, isTrue);
        expect(find.text('Turning on alerts…'), findsOneWidget);

        if (outcome == 'cancel') {
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(choices, [true, false]);
          expect(tester.widget<Switch>(toggle).value, isFalse);
        }

        enrollment.complete(outcome != 'failure');
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, outcome == 'success');
        expect(find.text('Turning on alerts…'), findsNothing);
        expect(
          find.text('Could not turn on background alerts. Try again.'),
          outcome == 'failure' ? findsOneWidget : findsNothing,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
