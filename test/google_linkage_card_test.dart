import 'support/fake_auth_client.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/settings/google_linkage_card.dart';
import 'package:jm_notes/services/google_account_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/common/account_action_feedback.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeGoogleAccountService implements GoogleAccountService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  GoogleAccountStatus status = const GoogleAccountStatus(isLinked: false);
  @override
  Future<GoogleAccountStatus> fetchStatus() async => GoogleAccountStatus(
    isLinked: status.isLinked,
    userId: status.userId ?? 'user-1',
    email: status.email,
    emailSignInEmail: status.emailSignInEmail,
  );
  int calls = 0;
  final completion = Completer<GoogleLinkResult>();
  int unlinks = 0;
  Object? unlinkError;
  Completer<void>? unlinkCompletion;
  @override
  Future<void> unlink({
    required String password,
    required String expectedUserId,
  }) async {
    unlinks++;
    expect(password, 'my password');
    expect(expectedUserId, 'user-1');
    if (unlinkError != null) throw unlinkError!;
    if (unlinkCompletion != null) await unlinkCompletion!.future;
    status = const GoogleAccountStatus(isLinked: false, userId: 'user-1');
  }

  @override
  Future<GoogleLinkResult> link() {
    calls++;
    return completion.future;
  }
}

void main() {
  testWidgets('links once, refreshes status and shows the linked email', (
    tester,
  ) async {
    final service = FakeGoogleAccountService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountServiceProvider.overrideWithValue(service),
          googleAccountStatusProvider.overrideWith(
            (_) => service.fetchStatus(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SingleChildScrollView(child: GoogleLinkageCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not linked'), findsOneWidget);
    await tester.tap(find.text('Link Google account'));
    await tester.pump();
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(service.calls, 1);
    service.status = const GoogleAccountStatus(
      isLinked: true,
      email: 'linked@gmail.com',
    );
    service.completion.complete(GoogleLinkResult.linked);
    await tester.pumpAndSettle();
    expect(find.text('Linked with Google'), findsOneWidget);
    expect(find.text('linked@gmail.com'), findsOneWidget);
    expect(find.text('Link Google account'), findsNothing);
    expect(find.text('Google linked'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester
          .widget<AccountActionFeedback>(find.byType(AccountActionFeedback))
          .state,
      AccountFeedbackState.success,
    );
  });

  for (final failure in [false, true]) {
    testWidgets('cancel/error leaves linking available: error=$failure', (
      tester,
    ) async {
      final service = FakeGoogleAccountService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((_) => testUser('user-1')),
            googleAccountServiceProvider.overrideWithValue(service),
            googleAccountStatusProvider.overrideWith(
              (_) => service.fetchStatus(),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: GoogleLinkageCard())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Link Google account'));
      await tester.pump();
      if (failure) {
        service.completion.completeError(
          const AuthException('Conflict', code: 'identity_already_exists'),
        );
      } else {
        service.completion.complete(GoogleLinkResult.cancelled);
      }
      await tester.pumpAndSettle();
      expect(find.text('Not linked'), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNotNull,
      );
      expect(find.text('Google linked'), findsNothing);
    });
  }

  testWidgets('unconfirmed status is unavailable, not unlinked', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountStatusProvider.overrideWith(
            (_) async => throw Exception('offline'),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: GoogleLinkageCard())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Status unavailable'), findsOneWidget);
    expect(find.text('Not linked'), findsNothing);
    expect(find.text('Link Google account'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  Future<void> showLinked(
    WidgetTester tester,
    FakeGoogleAccountService service, {
    bool dark = false,
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountServiceProvider.overrideWithValue(service),
          googleAccountStatusProvider.overrideWith(
            (_) => service.fetchStatus(),
          ),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: const Scaffold(
            body: SingleChildScrollView(child: GoogleLinkageCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const linked = GoogleAccountStatus(
    isLinked: true,
    userId: 'user-1',
    email: 'linked@gmail.com',
    emailSignInEmail: 'me@example.com',
  );

  testWidgets(
    'uncertain result shows neutral feedback, never a failure toast',
    (tester) async {
      final service = FakeGoogleAccountService();
      await showLinked(tester, service);
      await tester.tap(find.text('Link Google account'));
      await tester.pump();
      service.completion.completeError(const GoogleLinkUnconfirmedException());
      await tester.pumpAndSettle();
      expect(find.text('Check Google connection'), findsOneWidget);
      expect(find.text('Could not link Google'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'unlink then relink replaces feedback without stale notifications',
    (tester) async {
      final service = FakeGoogleAccountService()..status = linked;
      await showLinked(tester, service);
      await tester.tap(find.text('Unlink Google'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'my password');
      await tester.tap(find.text('Confirm unlink'));
      await tester.pumpAndSettle();
      expect(find.text('Google unlinked'), findsOneWidget);
      await tester.tap(find.text('Link Google account'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Google unlinked'), findsNothing);
      expect(find.text('Linking Google…'), findsOneWidget);
      expect(find.byKey(const ValueKey('success')), findsNothing);
      service.status = linked;
      service.completion.complete(GoogleLinkResult.linked);
      await tester.pumpAndSettle();
      expect(find.text('Google linked'), findsOneWidget);
      expect(find.text('Google unlinked'), findsNothing);
      expect(find.text('Could not link Google'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'feedback honours reduced motion and announces success with text',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: AccountActionFeedback(
                state: AccountFeedbackState.working,
                title: 'Linking Google…',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Linking Google…'), findsOneWidget);
    },
  );

  testWidgets('Google-only account cannot remove its only sign-in method', (
    tester,
  ) async {
    final service =
        FakeGoogleAccountService()
          ..status = const GoogleAccountStatus(
            isLinked: true,
            userId: 'user-1',
            email: 'me@gmail.com',
          );
    await showLinked(tester, service);
    expect(find.text('Unlink Google'), findsNothing);
    expect(find.textContaining('only sign-in method'), findsOneWidget);
    expect(find.text('Refresh status'), findsNothing);
  });

  testWidgets(
    'unlink validates password, allows retry and preserves sheet on error',
    (tester) async {
      final service =
          FakeGoogleAccountService()
            ..status = linked
            ..unlinkError = const AuthException(
              'Wrong',
              code: 'invalid_credentials',
            );
      await showLinked(tester, service);
      await tester.tap(find.text('Unlink Google'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm unlink'));
      await tester.pumpAndSettle();
      expect(service.unlinks, 0);
      expect(find.text('Enter your current password.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'my password');
      await tester.tap(find.text('Confirm unlink'));
      await tester.pumpAndSettle();
      expect(find.textContaining('That password did not work'), findsOneWidget);
      expect(find.text('Google unlinked'), findsNothing);
      service.unlinkError = null;
      service.unlinkCompletion = Completer<void>();
      await tester.tap(find.text('Confirm unlink'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(service.unlinks, 2);
      service.unlinkCompletion!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Unlink Google?'), findsNothing);
      expect(find.text('Google unlinked'), findsOneWidget);
      expect(find.text('Link Google account'), findsOneWidget);
    },
  );

  testWidgets('cancel unlink does not call auth', (tester) async {
    final service = FakeGoogleAccountService()..status = linked;
    await showLinked(tester, service);
    await tester.tap(find.text('Unlink Google'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep Google linked'));
    await tester.pumpAndSettle();
    expect(service.unlinks, 0);
    expect(find.text('Google unlinked'), findsNothing);
    expect(find.text('Linked with Google'), findsOneWidget);
  });

  testWidgets('background refresh updates status without hiding the card', (
    tester,
  ) async {
    final service = FakeGoogleAccountService();
    await showLinked(tester, service);
    expect(find.text('Not linked'), findsOneWidget);

    service.status = linked;
    ProviderScope.containerOf(
      tester.element(find.byType(GoogleLinkageCard)),
    ).invalidate(googleAccountStatusProvider);
    await tester.pump();
    expect(find.text('Checking status…'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Linked with Google'), findsOneWidget);
    expect(find.text('Refresh status'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'unlink sheet and notice fit small phone, large text, dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final service = FakeGoogleAccountService()..status = linked;
        await showLinked(tester, service, dark: dark, scale: 2);
        await tester.tap(find.text('Unlink Google'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(TextFormField));
        await tester.enterText(find.byType(TextFormField), 'my password');
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Confirm unlink'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm unlink'));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(find.text('Google unlinked'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
