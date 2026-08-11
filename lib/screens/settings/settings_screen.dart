// lib/screens/settings/settings_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/models.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_app_bar.dart';
import '../../widgets/common/jm_logo.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);
    final themeMode = ref.watch(appThemeModeProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const JMAppBar(title: 'Settings'),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (profile) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
          children: [
            // Profile card
            if (profile != null) ...[
              Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFE8EAED)),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor:
                          AppColors.primary.withValues(alpha: 0.15),
                      child: Text(
                        profile.fullName.isNotEmpty
                            ? profile.fullName[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(profile.fullName,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(profile.email,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // Appearance section
            const _SectionHeader(title: 'Appearance'),
            _SettingsTile(
              icon: Icons.palette_outlined,
              title: 'Theme',
              subtitle: themeMode.name.capitalize(),
              onTap: profile == null
                  ? null
                  : () => _showThemePicker(
                        context,
                        ref,
                        profile,
                        themeMode,
                      ),
            ),
            if (profile != null) ...[
              _SettingsTile(
                icon: Icons.text_fields_outlined,
                title: 'UI Text Scale',
                subtitle: profile.uiTextScale.label,
                onTap: () => _showUiTextScalePicker(context, ref, profile),
              ),
              _SettingsTile(
                icon: Icons.view_agenda_outlined,
                title: 'Layout',
                subtitle: profile.layoutPreference.capitalize(),
                onTap: () => _showLayoutPicker(context, ref, profile),
              ),
            ],

            // Accessibility section
            if (profile != null) ...[
              const SizedBox(height: 8),
              const _SectionHeader(title: 'Accessibility'),
              _SettingsSwitchTile(
                icon: Icons.contrast_outlined,
                title: 'High Contrast',
                subtitle: 'Increase color contrast for readability',
                value: profile.highContrast,
                onChanged: (v) async {
                  await ref
                      .read(supabaseServiceProvider)
                      .updateProfile(profile.copyWith(highContrast: v));
                  ref.invalidate(profileProvider);
                },
              ),
              _SettingsSwitchTile(
                icon: Icons.motion_photos_off_outlined,
                title: 'Reduce Motion',
                subtitle: 'Minimize animations throughout the app',
                value: profile.reduceMotion,
                onChanged: (v) async {
                  await ref
                      .read(supabaseServiceProvider)
                      .updateProfile(profile.copyWith(reduceMotion: v));
                  ref.invalidate(profileProvider);
                },
              ),
            ],

            // AI section
            const SizedBox(height: 8),
            const _SectionHeader(title: 'AI & Capture'),
            _SettingsTile(
              icon: Icons.mic_outlined,
              title: 'Audio Quality',
              subtitle: '16kHz – Whisper optimized',
              onTap: () {},
            ),
            _SettingsTile(
              icon: Icons.language_outlined,
              title: 'Transcription Language',
              subtitle: profile?.appLanguage.toUpperCase() ?? 'EN',
              onTap: () {},
            ),

            // About section
            const SizedBox(height: 8),
            const _SectionHeader(title: 'About'),
            _SettingsTile(
              icon: Icons.info_outline,
              title: 'Version',
              subtitle: '1.0.0',
              onTap: () {},
            ),
            _SettingsTile(
              icon: Icons.description_outlined,
              title: 'Licenses',
              onTap: () => showLicensePage(context: context),
            ),

            // Sign out
            const SizedBox(height: 16),
            ListTile(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              tileColor: AppColors.error.withValues(alpha: 0.08),
              leading: const Icon(Icons.logout, color: AppColors.error),
              title: const Text('Sign Out',
                  style: TextStyle(
                      color: AppColors.error, fontWeight: FontWeight.w600)),
              onTap: () async {
                await ref.read(supabaseServiceProvider).signOut();
                if (context.mounted) context.go('/auth/login');
              },
            ),
            const SizedBox(height: 24),

            // Logo watermark
            const Center(child: JMLogoWidget(compact: true)),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'J&M Notes — AI-Powered Smart Notes',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showThemePicker(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
    AppThemeMode current,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Theme',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            RadioGroup<AppThemeMode>(
              groupValue: current,
              onChanged: (value) async {
                if (value == current) return;
                await ref
                    .read(supabaseServiceProvider)
                    .updateProfile(profile.copyWith(themeMode: value));
                ref.invalidate(profileProvider);
                if (context.mounted) Navigator.pop(context);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: AppThemeMode.values
                    .map(
                      (mode) => RadioListTile<AppThemeMode>(
                        title: Text(mode.name.capitalize()),
                        value: mode,
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showUiTextScalePicker(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('UI Text Scale',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            RadioGroup<UiTextScale>(
              groupValue: profile.uiTextScale,
              onChanged: (value) async {
                await ref
                    .read(supabaseServiceProvider)
                    .updateProfile(profile.copyWith(uiTextScale: value));
                ref.invalidate(profileProvider);
                if (context.mounted) Navigator.pop(context);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: UiTextScale.values
                    .map(
                      (scale) => RadioListTile<UiTextScale>(
                        title: Text(scale.label),
                        value: scale,
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLayoutPicker(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) {
    final layouts = ['standard', 'compact', 'comfortable'];
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Layout',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            RadioGroup<String>(
              groupValue: profile.layoutPreference,
              onChanged: (value) async {
                await ref
                    .read(supabaseServiceProvider)
                    .updateProfile(profile.copyWith(layoutPreference: value));
                ref.invalidate(profileProvider);
                if (context.mounted) Navigator.pop(context);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: layouts
                    .map(
                      (layout) => RadioListTile<String>(
                        title: Text(layout.capitalize()),
                        value: layout,
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Settings Widgets ───────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        tileColor: AppColors.surface,
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.primary),
        ),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
        subtitle: subtitle != null
            ? Text(subtitle!,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 12))
            : null,
        trailing:
            const Icon(Icons.chevron_right, color: AppColors.textDisabled),
        onTap: onTap,
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      child: SwitchListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        tileColor: AppColors.surface,
        secondary: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.primary),
        ),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
        subtitle: subtitle != null
            ? Text(subtitle!,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 12))
            : null,
        value: value,
        onChanged: onChanged,
        activeThumbColor: AppColors.primary,
      ),
    );
  }
}

extension StringCapitalize on String {
  String capitalize() =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
