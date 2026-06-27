// lib/screens/notebooks/create_notebook_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_text_field.dart';

class CreateNotebookScreen extends ConsumerStatefulWidget {
  const CreateNotebookScreen({super.key});

  @override
  ConsumerState<CreateNotebookScreen> createState() =>
      _CreateNotebookScreenState();
}

class _CreateNotebookScreenState
    extends ConsumerState<CreateNotebookScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  Color _selectedColor = const Color(0xFF4F8EF7);
  String _selectedIcon = '📓';
  bool _isLoading = false;

  static const _icons = [
    '📓', '📔', '📒', '📕', '📗', '📘', '📙',
    '🎓', '🔬', '💼', '🏥', '🎨', '💻', '🌍',
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        title: const Text('New Notebook'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Preview card
              _NotebookPreview(
                name: _nameCtrl.text.isEmpty
                    ? 'My Notebook'
                    : _nameCtrl.text,
                color: _selectedColor,
                icon: _selectedIcon,
              ),
              const SizedBox(height: 28),

              // Name field
              JMTextField(
                controller: _nameCtrl,
                label: 'Notebook Name',
                hint: 'e.g. BMCS 3403, Meeting Notes',
                prefixIcon: Icons.book_outlined,
                validator: (v) =>
                (v?.trim().isEmpty ?? true)
                    ? 'Notebook name is required'
                    : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),

              JMTextField(
                controller: _descCtrl,
                label: 'Description (optional)',
                hint: 'What is this notebook for?',
                prefixIcon: Icons.description_outlined,
                maxLines: 2,
              ),
              const SizedBox(height: 24),

              // Color picker
              Text('Color',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: AppColors.notebookColors.map((color) {
                  final isSelected = _selectedColor == color;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedColor = color),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(
                            color: Colors.black.withOpacity(0.3),
                            width: 3)
                            : null,
                        boxShadow: isSelected
                            ? [
                          BoxShadow(
                              color: color.withOpacity(0.5),
                              blurRadius: 8,
                              offset: const Offset(0, 2))
                        ]
                            : null,
                      ),
                      child: isSelected
                          ? const Icon(Icons.check,
                          color: Colors.white, size: 20)
                          : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),

              // Icon picker
              Text('Icon',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _icons.map((icon) {
                  final isSelected = _selectedIcon == icon;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedIcon = icon),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? _selectedColor.withOpacity(0.15)
                            : AppColors.surfaceVariant,
                        borderRadius: BorderRadius.circular(12),
                        border: isSelected
                            ? Border.all(
                            color: _selectedColor, width: 2)
                            : null,
                      ),
                      child: Center(
                          child: Text(icon,
                              style: const TextStyle(fontSize: 24))),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 36),

              JMButton(
                label: 'Create Notebook',
                onPressed: _isLoading ? null : _create,
                isLoading: _isLoading,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final hex =
          '#${_selectedColor.value.toRadixString(16).substring(2).toUpperCase()}';
      final nb = await ref.read(supabaseServiceProvider).createNotebook(
        name: _nameCtrl.text.trim(),
        description: _descCtrl.text.trim().isEmpty
            ? null
            : _descCtrl.text.trim(),
        colorHex: hex,
        icon: _selectedIcon,
      );
      ref.refresh(notebooksProvider);
      if (mounted) {
        context.pushReplacement(
          '/notebooks/${nb.id}'
              '?name=${Uri.encodeComponent(nb.name)}'
              '&color=${Uri.encodeComponent(nb.colorHex)}',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to create notebook: $e'),
              backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}

class _NotebookPreview extends StatelessWidget {
  final String name;
  final Color color;
  final String icon;

  const _NotebookPreview({
    required this.name,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 160,
        height: 140,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.3), width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(icon, style: const TextStyle(fontSize: 36)),
            const SizedBox(height: 10),
            Text(
              name,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: color,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}