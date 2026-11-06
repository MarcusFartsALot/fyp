import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/glasses_capture_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_text_scaler.dart';
import 'glasses_capture_screen.dart';

/// Entry point for Android's camera-only process. No account, database, sync,
/// OCR or note providers are initialized here.
void runGlassesCamera(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  final options = jsonDecode(arguments.single) as Map<String, dynamic>;
  final directory = Directory(options['directory'] as String);
  final dark = options['dark'] == true;
  final factor = (options['textScale'] as num?)?.toDouble() ?? 1.0;
  const host = MethodChannel('jm_notes/glasses_host');
  var finished = false;
  Future<void> finish({
    GlassesCapture? photo,
    bool restart = false,
    bool reconnect = false,
  }) async {
    if (finished) return;
    finished = true;
    try {
      await host.invokeMethod<void>('finish', {
        'path': photo?.path,
        'restart': restart,
        'reconnect': reconnect,
      });
      // The parent process adopts the launch directory after this process dies.
      // Do not dispose an accepted photo here.
    } catch (_) {
      await photo?.dispose();
      // Android still returns cancellation and reaps this process if a valid
      // result could not be handed over. Do not leave an unhandled UI future.
      await SystemNavigator.pop();
    }
  }

  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: AppTextScaler(media.textScaler, factor),
          ),
          child: child!,
        );
      },
      home: GlassesCaptureScreen(
        service: MetaGlassesCaptureSource(
          temporaryDirectory: () async => directory,
        ),
        reconnectOnStart: options['reconnect'] == true,
        onFinished: (photo) => finish(photo: photo),
        onRestart: (reconnect) => finish(restart: true, reconnect: reconnect),
      ),
    ),
  );
}
