import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/ai_notes.dart';
import '../widgets/pages/ai_notes_flow.dart';
import 'providers.dart';

final aiNotesFlowProvider = Provider<AiNotesFlow>(
  (ref) => AiNotesFlow(
    session: () {
      final user = ref.read(currentUserProvider);
      final session = Supabase.instance.client.auth.currentSession;
      if (user == null || session == null || session.user.id != user.id) {
        return null;
      }
      return AiNotesSession(user.id, session.accessToken);
    },
  ),
);
