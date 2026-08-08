import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/annotation_model.dart';
import 'package:jm_notes/data/sync_status.dart';

void main() {
  group('Annotation schema mapping', () {
    test('supports every annotation_type allowed by Supabase', () {
      expect(
        AnnotationType.values,
        {
          AnnotationType.highlight,
          AnnotationType.comment,
          AnnotationType.bookmark
        },
      );
    });

    test('keeps deleted_at local-only for pending offline deletes', () {
      final deletedAt = DateTime.utc(2026, 8, 6, 10);
      final annotation = Annotation(
        id: 'annotation-id',
        pageId: 'page-id',
        userId: 'user-id',
        annotationType: AnnotationType.highlight,
        content: 'selected text',
        targetRange: const {'start': 2, 'end': 15},
        deletedAt: deletedAt,
        createdAt: DateTime.utc(2026, 8, 6, 9),
        updatedAt: deletedAt,
        syncStatus: SyncStatus.pendingDelete,
      );

      final localMap = annotation.toLocalMap();
      final remoteMap = annotation.toSupabaseInsertMap();
      final restored = Annotation.fromLocalMap(localMap);

      expect(localMap['deleted_at'], deletedAt.toIso8601String());
      expect(remoteMap.containsKey('deleted_at'), isFalse);
      expect(restored.deletedAt, deletedAt);
      expect(restored.targetRange, {'start': 2, 'end': 15});
      expect(restored.syncStatus, SyncStatus.pendingDelete);
    });

    test('reads JSON target ranges returned by Supabase', () {
      final annotation = Annotation.fromSupabaseMap({
        'id': 'annotation-id',
        'page_id': 'page-id',
        'structured_note_id': null,
        'user_id': 'user-id',
        'annotation_type': AnnotationType.highlight,
        'content': 'hello',
        'target_range': <dynamic, dynamic>{'start': 0, 'end': 5},
        'color_hex': '#FFEB3B',
        'created_at': '2026-08-06T09:00:00.000Z',
        'updated_at': '2026-08-06T09:00:00.000Z',
      });

      expect(annotation.targetRange, {'start': 0, 'end': 5});
      expect(annotation.deletedAt, isNull);
    });
  });
}
