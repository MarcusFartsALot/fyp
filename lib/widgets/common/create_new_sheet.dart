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
import 'jm_surface_card.dart';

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
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            ...options.map(
              (option) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: JMSurfaceCard(
                  onTap: () => Navigator.pop(context, option.value),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      JMIconBadge(icon: option.icon, size: 44, iconSize: 21),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              option.label,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              option.description,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppColors.secondaryTextOf(context),
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: AppColors.disabledTextOf(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
