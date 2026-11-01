import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/data/app_notification.dart';
import 'package:jm_notes/providers/notification_provider.dart';
import 'package:jm_notes/services/notification_service.dart';
import 'package:jm_notes/widgets/common/notification_bell.dart';
import 'package:jm_notes/screens/settings/notification_settings_tile.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Alerts extends NotificationAlerts {
  bool grant = true;
  int shown = 0, cleared = 0, requested = 0;
  @override
  bool get supported => true;
  @override
  Future<bool> request() async {
    requested++;
    return grant;
  }

  @override
  Future<bool> allowed() async => grant;
  @override
  Future<void> show(AppNotification item) async {
    shown++;
  }

  @override
  Future<void> clear() async {
    cleared++;
  }
}

Future<void> _add(NotificationService service, [String name = 'Notes']) =>
    service.add(
      title: 'PDF ready',
      body: '$name is ready to share',
      kind: NotificationKind.export,
    );

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test(
    'export copy is written without stops and stored text stays unchanged',
    () async {
      final service = NotificationService('copy', alerts: _Alerts());
      await service.pdfExported('Chapter.1');
      expect(service.items.single.title, 'PDF exported');
      expect(service.items.single.body, '“Chapter.1” was saved as a PDF');
      final restored = AppNotification.fromJson({
        ...service.items.single.toJson(),
        'body': 'An existing message.',
      });
      expect(restored.body, 'An existing message.');
      service.dispose();
    },
  );

  test(
    'sync listeners follow accounts and stop collecting after sign out',
    () async {
      final current = StateProvider<User?>(
        (ref) => const User(
          id: 'a',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-11-01',
        ),
      );
      final errors = StreamController<String>.broadcast();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(current)),
          syncErrorProvider.overrideWith((ref) => errors.stream),
          textDocSyncErrorProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      container.listen(notificationEventsProvider, (_, __) {});
      final inbox = container.read(notificationServiceProvider('a'));
      await inbox.ready;
      errors.add('Could not sync');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(inbox.items.single.kind, NotificationKind.sync);
      container.read(current.notifier).state = null;
      container.read(notificationEventsProvider);
      errors.add('After sign out');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(inbox.items.length, 1);
      expect(inbox.active, false);
      await errors.close();
      container.dispose();
    },
  );

  test(
    'inbox persists, marks read, deduplicates, and isolates accounts',
    () async {
      final service = NotificationService('a', alerts: _Alerts());
      await service.ready;
      expect(service.enabled, false);
      await _add(service);
      await _add(service);
      expect(service.unread, 1);
      await service.markAllRead();
      final restored = NotificationService('a', alerts: _Alerts());
      final other = NotificationService('b', alerts: _Alerts());
      await Future.wait([restored.ready, other.ready]);
      expect(restored.items.single.title, 'PDF ready');
      expect(restored.unread, 0);
      expect(other.items, isEmpty);
      await restored.clear();
      expect(restored.items, isEmpty);
      service.dispose();
      restored.dispose();
      other.dispose();
    },
  );

  test(
    'off keeps history; on alerts only outside app, denial keeps off',
    () async {
      final alerts = _Alerts();
      final service = NotificationService('a', alerts: alerts);
      await service.ready;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _add(service);
      expect(alerts.shown, 0);
      expect(await service.setEnabled(true), true);
      await _add(service, 'Second');
      expect(alerts.shown, 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _add(service, 'Third');
      expect(alerts.shown, 1);
      expect(await service.setEnabled(false), true);
      alerts.grant = false;
      expect(await service.setEnabled(true), false);
      expect(service.enabled, false);
      expect(service.items.length, 3);
      expect(alerts.cleared, 1);
      service.active = false;
      await _add(service, 'Previous account export');
      expect(service.items.length, 3);
      service.dispose();
    },
  );

  test(
    'history is bounded and concurrent writes restore newest entries',
    () async {
      final service = NotificationService('a', alerts: _Alerts());
      await Future.wait([for (var i = 0; i < 105; i++) _add(service, '$i')]);
      expect(service.items.length, 100);
      final restored = NotificationService('a', alerts: _Alerts());
      await restored.ready;
      expect(restored.items.first.body, '104 is ready to share');
      expect(restored.items.length, 100);
      service.dispose();
      restored.dispose();
    },
  );

  for (final dark in [false, true]) {
    testWidgets('bell and full width inbox fit small screens, dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = NotificationService('a', alerts: _Alerts());
      await _add(service);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider('a').overrideWith((ref) => service),
          ],
          child: MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
            home: const Scaffold(body: NotificationBell(userId: 'a')),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('notification_unread_dot')),
        findsOneWidget,
      );
      final bellRect = tester.getRect(
        find.byIcon(Icons.notifications_none_rounded),
      );
      final dotRect = tester.getRect(
        find.byKey(const ValueKey('notification_unread_dot')),
      );
      expect(dotRect.center.dx, greaterThan(bellRect.center.dx));
      expect(dotRect.center.dy, lessThan(bellRect.center.dy));
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close notifications'), findsNothing);
      expect(
        find.byWidgetPredicate((widget) => widget is FilledButton),
        findsOneWidget,
      );
      expect(find.text('PDF ready'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification_unread_dot')),
        findsNothing,
      );
      final sheet = tester.getSize(find.byType(NotificationSheet));
      expect(sheet.width, 320);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Clear notifications'));
      await tester.pumpAndSettle();
      expect(find.text('You’re all caught up'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final direction in [-1.0, 1.0]) {
    testWidgets('swipe deletes one notice and persists, direction=$direction', (
      tester,
    ) async {
      final service = NotificationService('swipe', alerts: _Alerts());
      await _add(service, 'First');
      await _add(service, 'Second');
      final firstId = service.items.first.id;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider('swipe').overrideWith((ref) => service),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: NotificationSheet(userId: 'swipe')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('notification_$firstId'));
      if (direction > 0) {
        await tester.drag(row, const Offset(700, 0));
        await tester.pumpAndSettle();
        expect(service.items.length, 2);
        expect(tester.takeException(), isNull);
        return;
      }
      final gesture = await tester.startGesture(tester.getCenter(row));
      await gesture.moveBy(Offset(20 * direction, 0));
      await tester.pump();
      await gesture.moveBy(Offset(70 * direction, 0));
      await tester.pump();
      expect(find.byIcon(Icons.delete_outline_rounded), findsWidgets);
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(service.items.length, 2); // A small drag snaps back.
      await tester.drag(row, Offset(700 * direction, 0));
      await tester.pumpAndSettle();
      expect(service.items.length, 1);
      expect(service.items.single.body, 'First is ready to share');
      final restored = NotificationService('swipe', alerts: _Alerts());
      await restored.ready;
      expect(restored.items.single.id, service.items.single.id);
      restored.dispose();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'settings asks permission on opt-in, keeps history when disabled',
    (tester) async {
      final alerts = _Alerts();
      final service = NotificationService('a', alerts: alerts);
      await _add(service);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider('a').overrideWith((ref) => service),
          ],
          child: const MaterialApp(
            home: Scaffold(body: NotificationSettingsTile(userId: 'a')),
          ),
        ),
      );
      expect(alerts.requested, 0);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(alerts.requested, 1);
      expect(service.enabled, true);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(service.enabled, false);
      expect(service.unread, 1);
    },
  );

  if (Platform.environment['CAPTURE_NOTIFICATIONS'] == '1') {
    testWidgets('capture notification inbox', (tester) async {
      for (final font in ['Inter', 'Roboto']) {
        await (FontLoader(font)
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
      }
      await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = NotificationService('a', alerts: _Alerts());
      await _add(service, 'Lecture notes');
      await service.add(
        title: 'Sync needs attention',
        body:
            'Your notes are saved on this device. Try syncing again when you are online.',
        kind: NotificationKind.sync,
      );
      const key = ValueKey('notification_capture');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider('a').overrideWith((ref) => service),
          ],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(
                body: SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: NotificationBell(userId: 'a'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'build/notification-inbox.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      expect(tester.takeException(), isNull);
    });
  }
}
