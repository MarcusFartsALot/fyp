// lib/widgets/common/create_new_sheet.dart
//
// Generic "create new" bottom sheet: pass a list of CreateOption entries in,
// get the chosen option's `value` back via the sheet's return value.
//
// Used by:
//  - Home screen -> Folder / Quicknote / Notebook / Text Doc
//  - Folder screen -> Quicknote / Notebook / Text Doc only (no "Folder"
//    option in here — folders can't be created inside another folder)

import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class CreateOption {
  final String value;
  final IconData icon;
  final String label;
  final String description;

  const CreateOption({
    required this.value,
    required this.icon,
    required this.label,
    required this.description,
  });
}

class CreateNewSheet extends StatelessWidget {
  final String title;
  final List<CreateOption> options;

  const CreateNewSheet({
    super.key,
    required this.title,
    required this.options,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            ...options.map(
                  (option) => ListTile(
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(option.icon, color: AppColors.primary),
                ),
                title: Text(
                  option.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(option.description),
                onTap: () => Navigator.pop(context, option.value),
              ),
            ),
          ],
        ),
      ),
    );
  }
}