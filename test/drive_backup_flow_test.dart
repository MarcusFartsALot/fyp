import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/providers/backup_provider.dart';
import 'package:jm_notes/screens/settings/cloud_backup_sheet.dart';
import 'package:jm_notes/services/backup_controller.dart';
import 'package:jm_notes/services/backup_selection.dart';
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup_services_test.dart' show FakeDrive;

void main() {
  testWidgets(
    'connection leads to selectable items, real destination action, formats and upload review',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      if (Platform.environment['DRIVE_PREVIEW'] == '1') {
        await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      }
      SharedPreferences.setMockInitialValues({});
      final drive = FakeDrive();
      final c = BackupController(
        userId: 'owner',
        drive: drive,
        builder: LibraryBackupBuilder(
          download: (_) async => [],
          snapshot:
              (_) async => {
                'folders': [
                  {'id': 'f1', 'user_id': 'owner', 'folder_name': 'Lectures'},
                ],
                'pages': [
                  {
                    'id': 'p1',
                    'user_id': 'owner',
                    'folder_id': 'f1',
                    'page_title': 'Biology',
                    'page_type': 'textdoc',
                  },
                  {
                    'id': 'p2',
                    'user_id': 'owner',
                    'page_title': 'Personal',
                    'page_type': 'notebook',
                  },
                ],
              },
        ),
        isCurrentUser: () => true,
        isOnline: () async => false,
      );
      await c.initialize();
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backupControllerProvider.overrideWith((_) => c)],
          child: RepaintBoundary(
            key: captureKey,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              debugShowCheckedModeBanner: false,
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCloudBackupStatus(context),
                        child: const Text('Cloud'),
                      ),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Cloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect Google Drive'));
      await tester.pumpAndSettle();
      expect(find.text('Backup Data'), findsOneWidget);
      await tester.tap(find.text('Google Drive destination'));
      await tester.pumpAndSettle();
      expect(find.text('Study backups'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<BackupFormat>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ZIP and PDFs').last);
      await tester.pumpAndSettle();
      expect(c.format, BackupFormat.both);
      await tester.tap(find.text('Folders & documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All folders and documents').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(ExpansionTile),
              matching: find.byType(Checkbox),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(ExpansionTile),
              matching: find.byType(Checkbox),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selection'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find
            .descendant(
              of: find.byType(ExpansionTile),
              matching: find.byType(Checkbox),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use selection'));
      await tester.pumpAndSettle();
      expect(c.selection.folderIds, {'f1'});
      expect(c.selection.pageIds, isEmpty);
      if (Platform.environment['DRIVE_PREVIEW'] == '1') {
        await tester.runAsync(() async {
          final boundary =
              captureKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.5);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/drive-backup-selection.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.ensureVisible(find.text('Backup Now'));
      await tester.tap(find.text('Backup Now'));
      await tester.pumpAndSettle();
      expect(find.text('Upload to Google Drive?'), findsOneWidget);
      expect(find.textContaining('Destination: Study backups'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(drive.uploads, 0);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Cloud & Backup Status'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
