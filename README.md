# J&M Notes

J&M Notes is an Android note-taking app for Text Docs, Notebooks, and Quick Notes. It supports handwriting, offline editing, image-to-text with Google ML Kit, audio transcription, study-note generation, and capture from compatible Meta smart glasses.

## Run the Android app

Use the Flutter SDK version compatible with the pinned dependencies in `pubspec.lock`, an Android SDK, and JDK 17. The app requires Android 10 (API 29) or later. Use a physical device for phone and glasses capture.

```sh
flutter doctor
flutter pub get
flutter devices
flutter run
```

Android Studio can also run `lib/main.dart`. Check the [authentication guide](docs/authentication.md) if sign-in fails and the [glasses guide](docs/glasses-capture.md) before connecting glasses.

### Android release signing

Team debug builds use the shared debug key. For a release, create `android/key.properties` with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` for a private release keystore. Use an absolute path or a path relative to the Android directory for `storeFile`. Keep both files private. Register the release certificate fingerprint with the project's sign-in integrations before testing a release. Switching from a debug installation to a release signed with a different key requires a fresh installation, so back up test data first. [Android app signing](https://developer.android.com/studio/publish/app-signing)

## Connect the AI models

1. Extract and set up the separate **JM Notes AI** bundle using its `START_HERE.md`. Start Qwen for study notes, Whisper for new transcripts, and BART for AI Comparison.
2. Connect the model host and the phone to the private Tailscale network. Set up the private routes described in the [AI demo setup](docs/ai-demo-setup.md).
3. Copy `config/ai-notes.example.json` to `config/ai-notes.json`, fill in the approved host addresses, then build and reinstall the app.
4. In a document, open **Summarize Notes → Generate Study Notes** and pick images, recordings, or both. The numbered badges show the order sent to Qwen.

The local endpoint file and optional Android Firebase setup file are Git-ignored. Keep server credentials with their respective services. See the [notifications guide](docs/notifications.md) for Firebase setup.

## Verify changes

```sh
flutter analyze --no-pub
flutter test --no-pub
```

See the [project guide](docs/README.md) for architecture, editor workflows, AI hosting, storage, and troubleshooting.
