import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xconnect/screens/about_screen.dart';
import 'package:xconnect/utils/global_config.dart';

void main() {
  testWidgets(
      'about screen shows version with short commit id and libXray only',
      (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'XConnect',
      packageName: 'plus.svc.xconnect',
      version: '1.1.1',
      buildNumber: '14',
      buildSignature: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AboutScreen(
            buildVersionOverride: formatBuildVersion(
              buildId: 'b15c585614ae5c9e',
              buildDate: '2026-12-03',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('v1.1.1+14'), findsOneWidget);
    expect(find.text('b15c585-2026-12-03'), findsOneWidget);
    expect(find.textContaining('Core uses libXray.'), findsOneWidget);
    expect(
      find.textContaining('libXray (MIT): https://github.com/XTLS/libXray'),
      findsOneWidget,
    );
    expect(find.textContaining('Xray-core'), findsNothing);
  });
}
