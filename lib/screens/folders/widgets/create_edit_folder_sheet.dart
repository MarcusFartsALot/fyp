// lib/screens/folders/widgets/create_edit_folder_sheet.dart
import 'package:flutter/material.dart';
import '../../../data/folder_model.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/jm_text_field.dart';
import '../../../widgets/common/jm_button.dart';

class FolderFormResult {
  final String name;
  final String icon;
  final String color;

  const FolderFormResult({
    required this.name,
    required this.icon,
    required this.color,
  });
}

/// Shared bottom sheet for both creating a new folder and editing an
/// existing one. Pass [existing] to pre-fill the form for edit mode.
class CreateEditFolderSheet extends StatefulWidget {
  final Folder? existing;

  const CreateEditFolderSheet({super.key, this.existing});

  @override
  State<CreateEditFolderSheet> createState() => _CreateEditFolderSheetState();
}

class _CreateEditFolderSheetState extends State<CreateEditFolderSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late String _selectedIcon;
  late String _selectedColor;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.folderName ?? '');
    _selectedIcon = widget.existing?.icon ?? kFolderIcons.keys.first;
    _selectedColor = widget.existing?.color ?? kFolderColors.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      FolderFormResult(
        name: _nameCtrl.text.trim(),
        icon: _selectedIcon,
        color: _selectedColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderOf(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _isEditing ? 'Edit Folder' : 'New Folder',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            JMTextField(
              autovalidateMode: AutovalidateMode.onUserInteraction,
              controller: _nameCtrl,
              label: 'Folder Name',
              hint: 'e.g. Biology 101',
              prefixIcon: Icons.folder_outlined,
              textCapitalization: TextCapitalization.words,
              validator:
                  (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Folder name is required'
                          : null,
            ),
            const SizedBox(height: 20),
            Text('Color', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children:
                  kFolderColors.map((hex) {
                    final selected = hex == _selectedColor;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedColor = hex),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: hexToColor(hex),
                          shape: BoxShape.circle,
                          border:
                              selected
                                  ? Border.all(
                                    color:
                                        Theme.of(context).colorScheme.onSurface,
                                    width: 2.5,
                                  )
                                  : Border.all(
                                    color: AppColors.borderOf(context),
                                  ),
                        ),
                        child:
                            selected
                                ? const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 18,
                                )
                                : null,
                      ),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 20),
            Text('Icon', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children:
                  kFolderIcons.entries.map((entry) {
                    final selected = entry.key == _selectedIcon;
                    final activeColor = hexToColor(_selectedColor);
                    return GestureDetector(
                      onTap: () => setState(() => _selectedIcon = entry.key),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color:
                              selected
                                  ? activeColor.withValues(alpha: 0.14)
                                  : AppColors.subtleSurfaceOf(context),
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          border:
                              selected
                                  ? Border.all(color: activeColor, width: 2)
                                  : Border.all(
                                    color: AppColors.borderOf(context),
                                  ),
                        ),
                        child: Icon(
                          entry.value,
                          color:
                              selected ? activeColor : AppColors.textSecondary,
                        ),
                      ),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 28),
            JMButton(
              label: _isEditing ? 'Save Changes' : 'Create Folder',
              onPressed: _submit,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
