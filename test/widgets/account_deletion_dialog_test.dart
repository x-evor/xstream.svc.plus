import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xconnect/l10n/app_localizations.dart';
import 'package:xconnect/services/account_deletion_service.dart';
import 'package:xconnect/services/session/session_manager.dart';
import 'package:xconnect/widgets/account_deletion_dialog.dart';

void main() {
  testWidgets(
    'offers explicit confirmation, email mode and cancel',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'session.baseUrl': 'https://accounts.svc.plus',
        'session.username': 'member',
        'session.token': 'session',
      });
      final manager = SessionManager.instance;
      await manager.init();
      final session = AccountDeletionSession.capture(manager)!;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => AccountDeletionDialog(session: session),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final submit =
          find.widgetWithText(FilledButton, 'Submit deletion request');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(find.byType(TextField).first, 'password');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Send email code'), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          isEmpty);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountDeletionDialog), findsNothing);
      expect(manager.sessionToken, 'session');
    },
    skip: !const bool.fromEnvironment('XCONNECT_ACCOUNT_DELETION_ENABLED'),
  );
}
