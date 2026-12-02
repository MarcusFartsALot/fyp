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
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup_services_test.dart' show FakeDrive;

void main() {
  testWidgets(
    'Android backup sheets navigate through status, settings, manual and automatic',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      if (Platform.environment['BACKUP_PREVIEW'] == '1') {
        await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      }
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = BackupController(
        userId: 'owner',
        drive: FakeDrive(),
        builder: LibraryBackupBuilder(download: (_) async => []),
        isCurrentUser: () => true,
        isOnline: () async => false,
      );
      await controller.initialize();
      final previewKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backupControllerProvider.overrideWith((_) => controller)],
          child: RepaintBoundary(
            key: previewKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkTheme,
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: Center(
                        child: TextButton(
                          onPressed: () => showCloudBackupStatus(context),
                          child: const Text('Cloud'),
                        ),
                      ),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Cloud'));
      await tester.pumpAndSettle();
      expect(find.text('Cloud & Backup Status'), findsOneWidget);
      expect(find.textContaining('iCloud'), findsNothing);
      if (Platform.environment['BACKUP_PREVIEW'] == '1') {
        await tester.runAsync(() async {
          final boundary =
              previewKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.5);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/cloud-backup-status.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.text('Cloud & Backup Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Manual Backup Documents'), findsOneWidget);
      expect(find.text('Cloud Sync'), findsNothing);
      await tester.tap(find.text('Manual Backup Documents'));
      await tester.pumpAndSettle();
      expect(find.text('Backup Data'), findsOneWidget);
      expect(find.text('Backup Now'), findsOneWidget);
      await tester.ensureVisible(find.text('Backup Now'));
      await tester.tap(find.text('Backup Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload'));
      await tester.pumpAndSettle();
      expect(find.textContaining('offline'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatic Backup'));
      await tester.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(find.textContaining('two minutes'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Manual Backup Documents'), findsOneWidget);
      await tester.tap(find.text('Automatic Backup'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(CloudBackupSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
