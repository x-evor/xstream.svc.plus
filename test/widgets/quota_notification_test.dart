import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xconnect/l10n/app_localizations.dart';
import 'package:xconnect/services/notifications/quota_notifications.dart';
import 'package:xconnect/widgets/quota_notification_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('bell shows the shared snackbar and clears the badge',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = QuotaNotifications.instance;
    await store.selectAccount('widget-account');
    await store.setReminders(true);
    await store.update('quotaLow');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: Scaffold(
          appBar: AppBar(actions: const [QuotaNotificationButton()]),
          body: const QuotaStatusBanner()),
    ));
    await tester.pumpAndSettle();
    expect(store.hasUnread, isTrue);
    await tester.tap(find.byIcon(Icons.notifications_outlined));
    await tester.pumpAndSettle();
    expect(store.hasUnread, isFalse);
    expect(find.textContaining('Less than 10%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
