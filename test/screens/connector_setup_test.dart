import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xconnect/l10n/app_localizations.dart';
import 'package:xconnect/screens/login_screen.dart';
import 'package:xconnect/services/session/session_manager.dart';

void main() {
  test(
    'normalizes workspace URLs without accepting invalid auth endpoints',
    () {
      expect(
        SessionManager.normalizeWorkspaceEndpoint(' workspace.example:8443/ '),
        'https://workspace.example:8443',
      );
      expect(
        SessionManager.normalizeWorkspaceEndpoint(
          'http://[::1]:8080/accounts/',
        ),
        'http://[::1]:8080/accounts',
      );
      for (final invalid in [
        '',
        'https://',
        'https:///api/auth/login',
        'https:/accounts.example.com',
        'https://accounts.example.com:',
        'https://accounts.example.com:65536',
        'https://accounts.example.com?foo=bar',
        'https://user:password@accounts.example.com',
        'vless://example.com',
        'https://xconnect.svc.plus/register',
        'https://github.com/ai-workspace-xstream/xconnect-edge-agent',
      ]) {
        expect(
          SessionManager.normalizeWorkspaceEndpoint(invalid),
          isNull,
          reason: invalid,
        );
      }
    },
  );

  test(
    'invalid endpoints leave the current connector and session intact',
    () async {
      SharedPreferences.setMockInitialValues({
        'session.baseUrl': 'https://accounts.example',
        'session.username': 'member@example',
        'session.token': 'existing-session',
      });
      final session = SessionManager.instance;
      session.onSessionReset = null;
      await session.init();

      await expectLater(session.setBaseUrl('https://'), throwsFormatException);
      expect(session.isLoggedIn, isTrue);
      expect(session.sessionToken, 'existing-session');
      expect(session.buildEndpoint('/api/auth/login').host, 'accounts.example');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('session.baseUrl'), 'https://accounts.example');
    },
  );

  test(
    'login responses with raw server text return a safe message key',
    () async {
      SharedPreferences.setMockInitialValues({
        'session.baseUrl': 'https://accounts.example',
      });
      final session = SessionManager.instance;
      session.onSessionReset = null;
      await session.init();

      final result = await http.runWithClient(
        () => session.login(identifier: 'member@example', password: 'password'),
        () => MockClient((request) async {
          expect(request.url.host, 'accounts.example');
          return http.Response('{"message":"internal server details"}', 401);
        }),
      );
      expect(result.success, isFalse);
      expect(result.message, 'connectorLoginCredentialsRejected');
      expect(session.lastError.value, 'connectorLoginCredentialsRejected');
    },
  );

  testWidgets(
    'connector guides self-hosting first and validates before login',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final session = SessionManager.instance;
      session.onSessionReset = null;
      await session.init();
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate],
          locale: Locale('en'),
          home: Scaffold(body: LoginScreen()),
        ),
      );

      await tester.pumpAndSettle();

      final selfHost = find.text('View self-hosting guide');
      final switchToRegister = find.text('Need an XConnect account?');
      expect(
        tester.getTopLeft(selfHost).dy,
        lessThan(tester.getTopLeft(switchToRegister).dy),
      );
      expect(find.textContaining('No account needed.'), findsOneWidget);

      final connect = find.widgetWithText(ElevatedButton, 'Connect Account');
      await tester.ensureVisible(connect);
      await tester.tap(connect);
      await tester.pumpAndSettle();
      expect(find.text('Enter your workspace endpoint.'), findsOneWidget);
      expect(find.text('Enter your account name or email.'), findsOneWidget);
      expect(find.text('Enter your password.'), findsOneWidget);

      final endpoint = find.byType(TextFormField).first;
      await tester.ensureVisible(endpoint);
      await tester.enterText(endpoint, 'https:///api/auth/login');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Enter a valid workspace URL'),
        findsOneWidget,
      );
      expect(session.baseUrl.value, isEmpty);
      expect(session.lastError.value, isNull);

      await tester.ensureVisible(switchToRegister);
      await tester.tap(switchToRegister);
      await tester.pumpAndSettle();
      expect(selfHost, findsOneWidget);
      expect(connect, findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(
        find.widgetWithText(ElevatedButton, 'Create an XConnect account'),
        findsOneWidget,
      );
      expect(
        find.byTooltip('Open XConnect registration in your browser'),
        findsOneWidget,
      );

      final switchToLogin = find.text('Already have an account?');
      await tester.ensureVisible(switchToLogin);
      await tester.tap(switchToLogin);
      await tester.pumpAndSettle();
      expect(connect, findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.text('https:///api/auth/login'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('registration opens the fixed Portal URL in an external browser',
      (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'session.baseUrl': 'https://accounts.example',
    });
    final session = SessionManager.instance;
    session.onSessionReset = null;
    await session.init();

    const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final launches = <MethodCall>[];
    messenger.setMockMethodCallHandler(launcherChannel, (call) async {
      launches.add(call);
      return true;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(launcherChannel, null));

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [AppLocalizations.delegate],
        locale: Locale('en'),
        home: Scaffold(body: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final connectorButtons = find.bySubtype<ButtonStyleButton>();
    final providerAction = find.descendant(
      of: connectorButtons,
      matching: find.textContaining(
        RegExp(r'Google|Apple|GitHub|Microsoft|Facebook|third.party',
            caseSensitive: false),
        findRichText: true,
      ),
    );
    expect(providerAction, findsNothing);
    expect(connectorButtons, findsNWidgets(3));

    final switchToRegister = find.text('Need an XConnect account?');
    await tester.ensureVisible(switchToRegister);
    await tester.tap(switchToRegister);
    await tester.pumpAndSettle();
    expect(launches, isEmpty);
    expect(providerAction, findsNothing);
    expect(connectorButtons, findsNWidgets(3));
    expect(find.widgetWithText(OutlinedButton, 'View self-hosting guide'),
        findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Already have an account?'),
        findsOneWidget);

    final register =
        find.widgetWithText(ElevatedButton, 'Create an XConnect account');
    await tester.ensureVisible(register);
    await tester.tap(register);
    await tester.pumpAndSettle();

    final launch = launches.single;
    expect(launch.method, 'launch');
    expect(
      Uri.parse(launch.arguments['url'] as String),
      Uri.https('xconnect.svc.plus', '/register', {
        'returnTo': '/register/complete',
      }),
    );
    expect(launch.arguments['useSafariVC'], isFalse);
    expect(launch.arguments['useWebView'], isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
