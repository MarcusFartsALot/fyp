// lib/main.dart
import 'dart:async'; // ── 1. Added for StreamSubscription ──
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/app_config.dart';
import 'data/models.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/app_text_scaler.dart';
import 'providers/providers.dart';
import 'providers/backup_provider.dart';
import 'services/sync_preference_service.dart';
import 'services/secure_auth_storage.dart';
import 'services/auth_link_handler.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  final sessionStorage =
      kIsWeb
          ? null
          : SecureAuthStorage(
            projectRef: Uri.parse(AppConfig.supabaseUrl).host.split('.').first,
          );
  final pkceStorage =
      kIsWeb
          ? null
          : SecurePkceStorage(
            projectRef: Uri.parse(AppConfig.supabaseUrl).host.split('.').first,
          );
  await pkceStorage?.initialize();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
    authOptions: FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
      autoRefreshToken: true,
      detectSessionInUri: false,
      localStorage: sessionStorage,
      pkceAsyncStorage: pkceStorage,
    ),
  );

  final container = ProviderContainer(
    overrides: [authLocalStorageProvider.overrideWithValue(sessionStorage)],
  );
  final links = AuthLinkHandler(container.read(authServiceProvider));
  // Subscribe before exchanging any initial URL to preserve recovery events.

  await SyncPreferenceService.instance.initializeForUser(
    Supabase.instance.client.auth.currentUser?.id,
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: JMNotesApp(onDispose: links.dispose),
    ),
  );
  unawaited(links.start());
}

class JMNotesApp extends ConsumerStatefulWidget {
  const JMNotesApp({super.key, this.onDispose});
  final VoidCallback? onDispose;

  @override
  ConsumerState<JMNotesApp> createState() => _JMNotesAppState();
}

class _JMNotesAppState extends ConsumerState<JMNotesApp>
    with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _authSubscription = ref
        .read(authServiceProvider)
        .auth
        .onAuthStateChange
        .listen(
          (data) {
            unawaited(_applyLocalPreferencesFor(data.session?.user.id));
          },
          onError: (Object _) {
            // AuthService exposes callback errors to the authentication screens.
          },
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Refresh before Settings is opened; the card retains the same account's
      // known status while this request is running or the device is offline.
      ref.invalidate(googleAccountStatusProvider);
    }
  }

  Future<void> _applyLocalPreferencesFor(String? userId) async {
    await SyncPreferenceService.instance.initializeForUser(userId);
    if (!mounted) return;
    ref.invalidate(appThemeModeProvider);
    ref.invalidate(uiTextScaleProvider);
    ref.invalidate(syncEnabledProvider);
    ref.invalidate(profileProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Provision a missing profile after any authenticated entry point,
    // including email verification and browser OAuth callbacks.
    ref.watch(profileProvider);
    ref.watch(googleAccountStatusProvider);
    ref.watch(
      backupControllerProvider.select((controller) => controller?.userId),
    );
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(appThemeModeProvider);
    final uiTextScale = ref.watch(uiTextScaleProvider);

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: switch (themeMode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        final theme = Theme.of(context);
        final dark = theme.brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: theme.scaffoldBackgroundColor,
            systemNavigationBarIconBrightness:
                dark ? Brightness.light : Brightness.dark,
          ),
          child: MediaQuery(
            data: mediaQuery.copyWith(
              textScaler:
                  uiTextScale.factor == 1
                      ? mediaQuery.textScaler
                      : AppTextScaler(
                        mediaQuery.textScaler,
                        uiTextScale.factor,
                      ),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        quill.FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
      routerConfig: router,
    );
  }
}
