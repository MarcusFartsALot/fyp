import 'support/fake_auth_client.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/home/home_screen.dart';
import 'package:jm_notes/screens/settings/settings_screen.dart';
import 'package:jm_notes/services/google_account_service.dart';
import 'package:jm_notes/theme/app_theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final size in [
    const Size(320, 568),
    const Size(360, 640),
    const Size(430, 932),
    const Size(800, 600),
  ]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('home and settings fit $size at text scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final now = DateTime.utc(2026, 9, 9);
        final folder = Folder(
          id: 'folder-1',
          userId: 'user-1',
          folderName: 'A long research folder name that needs two lines',
          createdAt: now,
          updatedAt: now,
        );

        Widget app(Widget screen) => ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((_) => testUser('user-1')),
            libraryAvatarProvider.overrideWith((_) async => null),
            foldersProvider.overrideWith((_) => Stream.value([folder])),
            homePagesProvider.overrideWith((_) => Stream.value([])),
            isOnlineProvider.overrideWith((_) => Stream.value(true)),
            syncErrorProvider.overrideWith((_) => const Stream.empty()),
            googleAccountStatusProvider.overrideWith(
              (_) async => const GoogleAccountStatus(
                isLinked: true,
                userId: 'user-1',
                email: 'a.very.long.google.account.address@example.com',
              ),
            ),
            profileProvider.overrideWith(
              (_) async => UserProfile(
                id: 'user-1',
                fullName: 'A Student With A Long Display Name',
                email: 'a.very.long.registered.email.address@example.com',
                createdAt: now,
                updatedAt: now,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
            home: screen,
          ),
        );

        await tester.pumpWidget(app(const HomeScreen(userId: 'user-1')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Search'), findsOneWidget);
        expect(find.byTooltip('Notifications'), findsOneWidget);
        expect(find.byTooltip('Google profile'), findsOneWidget);
        expect(find.text('Documents'), findsOneWidget);
        expect(find.byTooltip('Cloud & Backup Status'), findsOneWidget);

        await tester.pumpWidget(app(const SettingsScreen()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 8; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -250));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
