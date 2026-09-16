import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/notebook_model.dart';

class NotebookTemplate {
  const NotebookTemplate({
    required this.id,
    required this.name,
    this.size = 'A4',
    this.orientation = NotebookOrientation.portrait,
    this.paper = PaperTemplate.blank,
  });
  final String id, name, size;
  final NotebookOrientation orientation;
  final PaperTemplate paper;
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'size': size,
    'orientation': orientation.name,
    'paper': paper.value,
  };
  factory NotebookTemplate.fromMap(Map<String, dynamic> map) =>
      NotebookTemplate(
        id: map['id'] as String,
        name: map['name'] as String,
        size:
            ['A4', 'A5', 'Letter'].contains(map['size'])
                ? map['size'] as String
                : 'A4',
        orientation: NotebookOrientationX.fromString(
          map['orientation'] as String?,
        ),
        paper: PaperTemplateX.fromString(map['paper'] as String?),
      );
}

class NotebookTemplates {
  static String _key(String userId) => 'notebook_templates_v1_$userId';
  static Future<List<NotebookTemplate>> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key(userId)) ?? [];
    final templates = <NotebookTemplate>[];
    for (final value in raw) {
      try {
        templates.add(
          NotebookTemplate.fromMap(jsonDecode(value) as Map<String, dynamic>),
        );
      } catch (_) {
        /* Keep valid presets when one stored entry is malformed. */
      }
    }
    return templates;
  }

  static Future<void> save(
    String userId,
    List<NotebookTemplate> templates,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key(userId),
      templates.map((t) => jsonEncode(t.toMap())).toList(),
    );
  }
}
