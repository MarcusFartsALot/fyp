import 'support/fake_auth_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/settings/settings_screen.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sync off opens selective page type and folder picker', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.utc(2026, 8, 26);
    final profile = UserProfile(
      id: 'user-1',
      fullName: 'Marcus',
      email: 'marcus@example.com',
      syncEnabled: false,
      createdAt: now,
      updatedAt: now,
    );
    final folder = Folder(
      id: 'folder-1',
      userId: profile.id,
      folderName: 'Research',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountStatusProvider.overrideWith((_) async => null),
          profileProvider.overrideWith((_) async => profile),
          syncEnabledProvider.overrideWith((_) => false),
          foldersProvider.overrideWith((_) => Stream.value([folder])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Sync now'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync now'));
    await tester.pumpAndSettle();

    expect(find.text('Choose data to sync'), findsOneWidget);
    expect(find.byKey(const ValueKey('manual_sync_quicknote')), findsOneWidget);
    expect(find.byKey(const ValueKey('manual_sync_textdoc')), findsOneWidget);
    expect(find.byKey(const ValueKey('manual_sync_notebook')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('manual_sync_home')),
      140,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('manual_sync_home')), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('manual_sync_folder_folder-1')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('manual_sync_submit')), findsOneWidget);
  });
}
