import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/global_config.dart' show GlobalState;

class ExperimentalFeatures {
  static const _tunnelProxyKey = 'tunnelProxyEnabled';
  static const _networkDiagnosisKey = 'experimental.networkDiagnosisEnabled';
  static const _privacyCheckKey = 'experimental.privacyCheckEnabled';
  static const _repairToolsKey = 'experimental.repairToolsEnabled';
  static const _usageSummaryKey = 'experimental.usageSummaryEnabled';
  static bool _listenersBound = false;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_tunnelProxyKey);
    if (enabled == null) {
      GlobalState.setConnectionMode(GlobalState.connectionMode.value);
    } else {
      GlobalState.setTunnelModeEnabled(enabled);
    }

    GlobalState.networkDiagnosisEnabled.value =
        prefs.getBool(_networkDiagnosisKey) ?? false;
    GlobalState.privacyCheckEnabled.value =
        prefs.getBool(_privacyCheckKey) ?? false;
    GlobalState.repairToolsEnabled.value =
        prefs.getBool(_repairToolsKey) ?? false;
    GlobalState.usageSummaryEnabled.value =
        prefs.getBool(_usageSummaryKey) ?? false;

    if (_listenersBound) return;
    _listenersBound = true;

    GlobalState.tunnelProxyEnabled.addListener(() async {
      final currentPrefs = await SharedPreferences.getInstance();
      await currentPrefs.setBool(
        _tunnelProxyKey,
        GlobalState.tunnelProxyEnabled.value,
      );
    });
    GlobalState.networkDiagnosisEnabled.addListener(() async {
      final currentPrefs = await SharedPreferences.getInstance();
      await currentPrefs.setBool(
        _networkDiagnosisKey,
        GlobalState.networkDiagnosisEnabled.value,
      );
    });
    GlobalState.privacyCheckEnabled.addListener(() async {
      final currentPrefs = await SharedPreferences.getInstance();
      await currentPrefs.setBool(
        _privacyCheckKey,
        GlobalState.privacyCheckEnabled.value,
      );
    });
    GlobalState.repairToolsEnabled.addListener(() async {
      final currentPrefs = await SharedPreferences.getInstance();
      await currentPrefs.setBool(
        _repairToolsKey,
        GlobalState.repairToolsEnabled.value,
      );
    });
    GlobalState.usageSummaryEnabled.addListener(() async {
      final currentPrefs = await SharedPreferences.getInstance();
      await currentPrefs.setBool(
        _usageSummaryKey,
        GlobalState.usageSummaryEnabled.value,
      );
    });
  }
}
