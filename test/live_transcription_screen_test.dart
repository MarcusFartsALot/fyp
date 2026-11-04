import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/live_transcript.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/providers/transcription_provider.dart';
import 'package:jm_notes/repositories/live_transcript_repository.dart';
import 'package:jm_notes/screens/transcription/live_transcription_screen.dart';
import 'package:jm_notes/services/live_transcription_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'live_transcription_test.dart'
    show FakeInput, FakeConnection, MemoryTranscripts, config;
import 'support/fake_auth_client.dart';

void main() {
  testWidgets(
    'phone workflow fits narrow screen and saves completed text locally',
    (tester) async {
      SharedPreferences.setMockInitialValues({'whisper_url:a': config.url});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final input = FakeInput();
      final connection = FakeConnection();
      final database = MemoryTranscripts();
      final recording = LiveTranscriptionController(
        userId: 'a',
        currentUserId: () => 'a',
        inputFactory: (_) => input,
        connectionFactory: () => connection,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(testUser('a')),
            liveTranscriptionProvider('a').overrideWith((_) => recording),
            liveTranscriptRepositoryProvider.overrideWithValue(
              LiveTranscriptRepository(
                currentUserId: () => 'a',
                database: database,
              ),
            ),
          ],
          child: const MaterialApp(home: LiveTranscriptionScreen(userId: 'a')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Phone Microphone'), findsOneWidget);
      expect(find.text('AI Glasses'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.runAsync(
        () => recording.start(config, AudioSourceType.phone, 'en'),
      );
      await tester.pump();
      connection.messages.add({
        'type': 'partial',
        'text': 'Hello',
        'language': 'en',
      });
      await tester.pump();
      await tester.runAsync(recording.stop);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save Transcript'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save Transcript'));
      await tester.pumpAndSettle();
      expect(database.rows.values.single.text, 'Hello world.');
      expect(database.rows.values.single.userId, 'a');
      expect(find.text('Saved on this phone.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
