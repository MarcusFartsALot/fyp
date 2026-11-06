import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/config/ai_notes_config.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/services/ai_notes_client.dart';
import 'package:jm_notes/services/ai_notes_connection.dart';
import 'package:jm_notes/widgets/pages/ai_notes_flow.dart';
import 'ai_notes_test.dart' show Batch;

class ProbeClient extends AiNotesClient {
  ProbeClient(this.address)
    : super(
        endpoint: address,
        ownerId: 'owner',
        session: () => const AiNotesSession('owner', 'token'),
      );
  final Uri address;
  final health = Completer<void>();
  bool released = false;
  int jobs = 0;
  @override
  Future<void> checkConnection() => health.future;
  @override
  Future<void> close() async {
    released = true;
    if (!health.isCompleted) health.completeError(const AiNotesCancelled());
  }

  @override
  Future<AiNotesResult> summarize({
    required String documentId,
    required String title,
    required List<String> sources,
    required void Function(AiNotesProgress) onProgress,
  }) async {
    jobs++;
    return AiNotesResult(
      jobId: 'job',
      documentId: documentId,
      sourceCount: sources.length,
      markdown: '# Notes',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pc = Uri.parse('https://pc.tail123.ts.net/');
  final laptop = Uri.parse('https://laptop.tail123.ts.net/');

  test(
    'developer endpoints normalize and deduplicate with a small upper limit',
    () {
      expect(AiNotesConfig.parseEndpoints(' $pc, $laptop, $pc '), [pc, laptop]);
      expect(AiNotesConfig.parseEndpoints(''), isEmpty);
      expect(
        () => AiNotesConfig.parseEndpoints('$pc,https://untrusted.example.com'),
        throwsFormatException,
      );
      expect(
        () => AiNotesConfig.parseEndpoints(
          List.generate(4, (i) => 'https://host$i.tail123.ts.net').join(','),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'available laptop wins without waiting for an unreachable desktop',
    () async {
      final clients = <Uri, ProbeClient>{};
      final connection = AiNotesConnection(
        createClient: (uri) => clients[uri] = ProbeClient(uri),
      );
      final pending = connection.connect([pc, laptop]);
      clients[laptop]!.health.complete();
      final chosen = await pending;
      expect(chosen, same(clients[laptop]));
      await Future<void>.delayed(Duration.zero);
      expect(clients[pc]!.released, isTrue);
      expect(clients.values.every((client) => client.jobs == 0), isTrue);
      await chosen.summarize(
        documentId: 'doc',
        title: 'Workshop',
        sources: ['Text'],
        onProgress: (_) {},
      );
      expect(clients[pc]!.jobs, 0);
      expect(clients[laptop]!.jobs, 1);
      expect(await connection.connect([pc, laptop]), same(chosen));
      await connection.close();
    },
  );

  test(
    'offline hosts time out instead of leaving an endless connection',
    () async {
      final clients = <ProbeClient>[];
      final connection = AiNotesConnection(
        probeTimeout: const Duration(milliseconds: 20),
        createClient: (uri) {
          final client = ProbeClient(uri);
          clients.add(client);
          return client;
        },
      );
      await expectLater(
        connection.connect([pc, laptop]),
        throwsA(isA<AiNotesException>()),
      );
      expect(clients.every((client) => client.released), isTrue);
      expect(clients.every((client) => client.jobs == 0), isTrue);
      await connection.close();
    },
  );

  test('cancellation releases probes and rejects late responses', () async {
    final clients = <ProbeClient>[];
    final connection = AiNotesConnection(
      createClient: (uri) {
        final client = ProbeClient(uri);
        clients.add(client);
        return client;
      },
    );
    final pending = connection.connect([pc, laptop]);
    final expectation = expectLater(pending, throwsA(isA<AiNotesCancelled>()));
    await connection.close();
    await expectation;
    expect(
      clients.every((client) => client.released && client.jobs == 0),
      isTrue,
    );
  });

  testWidgets('no connection editor or saved legacy routing in normal app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ai_notes_api_url_v1': 'https://old-host.tail123.ts.net',
    });
    final batch = Batch();
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AiNotesScreen(
          documentId: 'doc',
          userId: 'owner',
          title: 'Workshop',
          batch: batch,
          session: () => const AiNotesSession('owner', 'token'),
          onSave: (_) async {},
          clientFactory: (_) {
            attempts++;
            throw StateError('No endpoint should be selected');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.text('AI connection'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Create study notes'));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.textContaining('unavailable right now'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
