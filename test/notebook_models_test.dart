import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/sync_status.dart';

void main() {
  final createdAt = DateTime.utc(2026, 8, 7, 1);
  final updatedAt = DateTime.utc(2026, 8, 7, 2);

  test('paper templates serialize to the Supabase enum values', () {
    expect(PaperTemplate.blank.value, 'blank');
    expect(PaperTemplate.dotted.value, 'dotted_paper');
    expect(PaperTemplate.squared.value, 'squared_paper');
    expect(PaperTemplate.ruledNarrow.value, 'ruled_narrow');
    expect(PaperTemplate.ruledWide.value, 'ruled_wide');
  });

  test('paper templates still read legacy and canonical enum values', () {
    expect(
      PaperTemplateX.fromString('dotted_paper'),
      PaperTemplate.dotted,
    );
    expect(PaperTemplateX.fromString('dotted'), PaperTemplate.dotted);
    expect(
      PaperTemplateX.fromString('squared_paper'),
      PaperTemplate.squared,
    );
    expect(PaperTemplateX.fromString('squared'), PaperTemplate.squared);
    expect(
      PaperTemplateX.fromString('ruled_narrow'),
      PaperTemplate.ruledNarrow,
    );
    expect(
      PaperTemplateX.fromString('ruled_wide'),
      PaperTemplate.ruledWide,
    );
    expect(PaperTemplateX.fromString('future_template'), PaperTemplate.blank);
  });

  test('legacy local and remote rows are normalized when written again', () {
    final remoteNotebook = Notebook.fromSupabaseMap({
      'page_id': 'legacy-notebook',
      'cover_type': null,
      'size': 'A4',
      'default_paper_template': 'dotted',
      'orientation': 'portrait',
      'imported_pdf_path': null,
      'imported_pdf_page_count': null,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    });
    expect(remoteNotebook.defaultPaperTemplate, PaperTemplate.dotted);
    expect(
      remoteNotebook.toSupabaseUpsertMap()['default_paper_template'],
      'dotted_paper',
    );

    final legacyLocalPage = NotebookPage.fromLocalMap({
      ...NotebookPage.paper(
        id: 'legacy-page',
        notebookId: 'legacy-notebook',
        pageNumber: 1,
        paperTemplate: PaperTemplate.blank,
        now: createdAt,
      ).toLocalMap(),
      'paper_template': 'squared',
    });
    expect(legacyLocalPage.paperTemplate, PaperTemplate.squared);
    expect(
      legacyLocalPage.toLocalMap()['paper_template'],
      'squared_paper',
    );
  });

  test('notebook Supabase payload excludes the device PDF cache path', () {
    final notebook = Notebook(
      pageId: 'notebook-1',
      size: 'A4',
      defaultPaperTemplate: PaperTemplate.dotted,
      importedPdfPath: 'user/notebook-1/original.pdf',
      importedPdfPageCount: 2,
      localPdfPath: r'C:\private\original.pdf',
      createdAt: createdAt,
      updatedAt: updatedAt,
      syncStatus: SyncStatus.pendingUpdate,
    );

    expect(notebook.toSupabaseUpsertMap().keys, {
      'page_id',
      'cover_type',
      'size',
      'default_paper_template',
      'orientation',
      'imported_pdf_path',
      'imported_pdf_page_count',
      'created_at',
      'updated_at',
    });
    expect(notebook.toSupabaseUpsertMap(), isNot(contains('local_pdf_path')));
  });

  test('stroke points remain normalized through JSON serialization', () {
    const stroke = StrokeElement(
      id: 'stroke-1',
      tool: NotebookTool.highlighter,
      color: '#FFEB3B',
      width: 18,
      opacity: .35,
      zIndex: 2,
      points: [
        NotebookPoint(x: .15, y: .4),
        NotebookPoint(x: .7, y: .4, pressure: .8),
      ],
    );

    final restored = NotebookElement.fromJson(stroke.toJson());
    expect(restored, isA<StrokeElement>());
    final points = (restored as StrokeElement).points;
    expect(points.first.x, .15);
    expect(points.last.x, .7);
    expect(points.last.pressure, .8);
  });

  test('unknown future element types do not break notebook decoding', () {
    final element = NotebookElement.fromJson({
      'id': 'future-1',
      'type': 'audio_waveform',
      'zIndex': 9,
      'data': [1, 2, 3],
    });

    expect(element, isA<UnknownNotebookElement>());
    expect(element.toJson()['data'], [1, 2, 3]);
  });

  test('notebook page keeps local image path locally but not in JSONB', () {
    final page = NotebookPage(
      id: 'page-1',
      notebookId: 'notebook-1',
      pageNumber: 1,
      paperTemplate: PaperTemplate.squared,
      elements: const [
        ImageElement(
          id: 'image-1',
          assetId: 'asset-1',
          storagePath: 'user/notebook-1/images/asset-1.png',
          localPath: r'C:\private\asset-1.png',
          x: .1,
          y: .2,
          width: .5,
          height: .3,
          zIndex: 3,
        ),
      ],
      createdAt: createdAt,
      updatedAt: updatedAt,
      syncStatus: SyncStatus.pendingCreate,
    );

    final local = NotebookPage.fromLocalMap(page.toLocalMap());
    expect((local.elements.single as ImageElement).localPath, isNotNull);

    final remoteElement =
        page.toSupabaseUpsertMap()['elements'] as List<dynamic>;
    expect(remoteElement.single, isNot(contains('localPath')));
    expect(remoteElement.single['storagePath'],
        'user/notebook-1/images/asset-1.png');
  });

  test('PDF notebook page payload uses independent overlay elements', () {
    final page = NotebookPage.pdf(
      id: 'pdf-page-1',
      notebookId: 'notebook-1',
      pageNumber: 3,
      pdfPageNumber: 1,
      canvasWidth: 595,
      canvasHeight: 842,
      now: createdAt,
    );

    final payload = page.toSupabaseUpsertMap();
    expect(payload['background_type'], 'pdf');
    expect(payload['pdf_page_number'], 1);
    expect(payload['paper_template'], isNull);
    expect(payload['elements'], isEmpty);
  });
}
