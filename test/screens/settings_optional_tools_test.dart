import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xconnect/l10n/app_localizations.dart';
import 'package:xconnect/screens/settings_screen.dart';
import 'package:xconnect/services/experimental/experimental_features.dart';
import 'package:xconnect/utils/app_theme.dart';
import 'package:xconnect/utils/global_config.dart';
import 'package:xconnect/utils/settings_tab_navigation.dart';
import 'package:xconnect/widgets/diagnostics/browser_privacy_section.dart';
import 'package:xconnect/widgets/diagnostics/live_metrics_panel.dart';
import 'package:xconnect/widgets/repair/repair_section.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GlobalState.networkDiagnosisEnabled.value = false;
    GlobalState.privacyCheckEnabled.value = false;
    GlobalState.repairToolsEnabled.value = false;
    GlobalState.usageSummaryEnabled.value = false;
    GlobalState.settingsTabRequest.value = null;
  });

  tearDown(() {
    GlobalState.networkDiagnosisEnabled.value = false;
    GlobalState.privacyCheckEnabled.value = false;
    GlobalState.repairToolsEnabled.value = false;
    GlobalState.usageSummaryEnabled.value = false;
    GlobalState.settingsTabRequest.value = null;
  });

  test('optional non-core tools default to disabled and persist when toggled',
      () async {
    await ExperimentalFeatures.init();
    expect(GlobalState.networkDiagnosisEnabled.value, isFalse);
    expect(GlobalState.privacyCheckEnabled.value, isFalse);
    expect(GlobalState.repairToolsEnabled.value, isFalse);
    expect(GlobalState.usageSummaryEnabled.value, isFalse);

    GlobalState.networkDiagnosisEnabled.value = true;
    GlobalState.privacyCheckEnabled.value = true;
    GlobalState.repairToolsEnabled.value = true;
    GlobalState.usageSummaryEnabled.value = true;
    await pumpEventQueue();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('experimental.networkDiagnosisEnabled'), isTrue);
    expect(prefs.getBool('experimental.privacyCheckEnabled'), isTrue);
    expect(prefs.getBool('experimental.repairToolsEnabled'), isTrue);
    expect(prefs.getBool('experimental.usageSummaryEnabled'), isTrue);

    SharedPreferences.setMockInitialValues({
      'experimental.networkDiagnosisEnabled': true,
      'experimental.privacyCheckEnabled': true,
      'experimental.repairToolsEnabled': true,
      'experimental.usageSummaryEnabled': true,
    });
    await ExperimentalFeatures.init();
    expect(GlobalState.networkDiagnosisEnabled.value, isTrue);
    expect(GlobalState.privacyCheckEnabled.value, isTrue);
    expect(GlobalState.repairToolsEnabled.value, isTrue);
    expect(GlobalState.usageSummaryEnabled.value, isTrue);
  });

  testWidgets(
    'non-core diagnosis, privacy, and repair panels stay off until enabled',
    (tester) async {
      await ExperimentalFeatures.init();
      GlobalState.settingsTabRequest.value =
          const SettingsTabRequest(id: SettingsTabId.system);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('zh'),
          supportedLocales: const [Locale('en'), Locale('zh')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(body: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('实验特性'), findsOneWidget);
      expect(find.text('网络自诊断'), findsOneWidget);
      expect(find.text('应用隐私检查'), findsOneWidget);
      expect(find.text('冲突检测与一键修复'), findsOneWidget);
      expect(find.text('本月用量与额度显示'), findsOneWidget);

      expect(find.byType(LiveDiagnosisSection), findsNothing);
      expect(find.byType(BrowserPrivacySection), findsNothing);
      expect(find.byType(RepairSection), findsNothing);

      GlobalState.networkDiagnosisEnabled.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(LiveDiagnosisSection), findsOneWidget);
      expect(find.byType(BrowserPrivacySection), findsNothing);
      expect(find.byType(RepairSection), findsNothing);

      GlobalState.privacyCheckEnabled.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(BrowserPrivacySection), findsOneWidget);

      GlobalState.repairToolsEnabled.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(RepairSection), findsOneWidget);

      GlobalState.networkDiagnosisEnabled.value = false;
      GlobalState.privacyCheckEnabled.value = false;
      GlobalState.repairToolsEnabled.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(LiveDiagnosisSection), findsNothing);
      expect(find.byType(BrowserPrivacySection), findsNothing);
      expect(find.byType(RepairSection), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 6));
    },
    skip: Platform.isLinux,
  );
}
