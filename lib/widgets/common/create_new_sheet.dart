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
import '../notebook/notebook_tool_sheets.dart' show NotebookSettingsSheet;
import 'sheet_option_group.dart';

class CreateOption {
  final String value;
  final IconData icon;
  final String label;

  const CreateOption({
    required this.value,
    required this.icon,
    required this.label,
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
    Widget row(CreateOption option) => ListTile(
      leading: Icon(option.icon),
      title: Text(option.label),
      onTap: () => Navigator.pop(context, option.value),
    );

    final folders = options.where((option) => option.value == 'folder');
    final documents = options.where((option) => option.value != 'folder');
    return NotebookSettingsSheet(
      title: title,
      floating: true,
      children: [
        if (folders.isNotEmpty)
          SheetOptionGroup(children: folders.map(row).toList()),
        if (folders.isNotEmpty && documents.isNotEmpty)
          const SizedBox(height: 16),
        if (documents.isNotEmpty)
          SheetOptionGroup(children: documents.map(row).toList()),
      ],
    );
  }
}
