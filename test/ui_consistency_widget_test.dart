import 'support/fake_auth_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/settings/settings_screen.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/common/jm_surface_card.dart';
import 'package:jm_notes/widgets/folders/folder_card.dart';
import 'package:jm_notes/widgets/pages/page_card.dart';

void main() {
  testWidgets('folder and page cards keep their tap and menu callbacks', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 8, 25);
    final folder = Folder(
      id: 'folder-1',
      userId: 'user-1',
      folderName: 'Research',
      createdAt: now,
      updatedAt: now,
    );
    final page = NotePage(
      id: 'page-1',
      userId: 'user-1',
      pageType: PageType.textdoc,
      pageTitle: 'Project outline',
      createdAt: now,
      updatedAt: now,
    );
    var folderOpened = false;
    var folderEdited = false;
    var pageOpened = false;
    var pageRenamed = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SizedBox(
                  width: 180,
                  height: 170,
                  child: FolderCard(
                    folder: folder,
                    onTap: () => folderOpened = true,
                    onEdit: () => folderEdited = true,
                    onDelete: () {},
                  ),
                ),
                const SizedBox(height: 12),
                PageCard(
                  page: page,
                  onTap: () => pageOpened = true,
                  onRename: () => pageRenamed = true,
                  onDelete: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Research'));
    expect(folderOpened, isTrue);
    await tester.tap(find.text('Project outline'));
    expect(pageOpened, isTrue);

    await tester.tap(find.byTooltip('Folder actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(folderEdited, isTrue);

    await tester.tap(find.byTooltip('Page actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(pageRenamed, isTrue);
  });

  testWidgets('shared surface uses the dark theme border and background', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Center(child: JMSurfaceCard(child: Text('Dark card'))),
        ),
      ),
    );

    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(JMSurfaceCard),
        matching: find.byType(Material),
      ),
    );
    final shape = material.shape! as RoundedRectangleBorder;

    expect(material.color, AppColors.surfaceDark);
    expect(shape.side.color, AppColors.borderDark);
    expect(shape.borderRadius, BorderRadius.circular(AppRadii.card));
  });

  testWidgets('settings only shows preferences in the current profile schema', (
    tester,
  ) async {
    final profile = UserProfile(
      id: 'user-1',
      fullName: 'Marcus',
      email: 'marcus@example.com',
      uiTextScale: UiTextScale.medium,
      themeMode: AppThemeMode.light,
      syncEnabled: true,
      createdAt: DateTime.utc(2026, 8, 25),
      updatedAt: DateTime.utc(2026, 8, 25),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountStatusProvider.overrideWith((_) async => null),
          profileProvider.overrideWith((_) async => profile),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Text size'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Sync now'), 200);
    expect(find.text('Automatic sync'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Layout'), findsNothing);
    expect(find.text('High Contrast'), findsNothing);
    expect(find.text('Reduce Motion'), findsNothing);
    expect(find.text('Audio Quality'), findsNothing);
    expect(find.text('Transcription Language'), findsNothing);
  });
}
