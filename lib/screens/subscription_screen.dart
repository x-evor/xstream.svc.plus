import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../../utils/global_config.dart';
import '../../utils/native_bridge.dart';
import '../../utils/app_logger.dart';
import '../../widgets/log_console.dart' show LogLevel;
import '../../services/vpn_config_service.dart';
import '../l10n/app_localizations.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, this.initialVlessUri});

  final String? initialVlessUri;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  final _vlessUriController = TextEditingController();
  String _message = '';
  String? _bundleId; // Start with null and load it asynchronously
  bool _autoFlowRunning = false;

  @override
  void initState() {
    super.initState();
    // Directly load bundleId when the state is initialized
    GlobalApplicationConfig.getBundleId().then((bundleId) {
      if (!mounted) return;
      setState(() {
        _bundleId = bundleId;
      });
    }).catchError((_) {
      if (!mounted) return;
      setState(() {
        _bundleId = 'plus.svc.xconnect'; // Fallback value if error occurs
      });
    });

    final initialUri = widget.initialVlessUri?.trim() ?? '';
    if (initialUri.isNotEmpty) {
      _vlessUriController.text = initialUri;
    }
  }

  @override
  void dispose() {
    _vlessUriController.dispose();
    super.dispose();
  }

  Future<void> _onCreateConfig() async {
    if (_autoFlowRunning) return;
    setState(() => _autoFlowRunning = true);
    try {
      await _saveConfig();
    } catch (e) {
      if (mounted) {
        setState(() => _message = context.l10n.get('configSaveFailed'));
      }
      addAppLog('配置保存失败: ${e.runtimeType}', level: LogLevel.error);
    } finally {
      if (mounted) setState(() => _autoFlowRunning = false);
    }
  }

  void _setSaveMessage(String message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _saveConfig() async {
    final rawUri = _vlessUriController.text.trim();

    if (rawUri.isEmpty) {
      setState(() => _message = context.l10n.get('vlessUriEmpty'));
      return;
    }
    if (!rawUri.startsWith('vless://')) {
      setState(() => _message = context.l10n.get('vlessUriInvalid'));
      return;
    }

    if (_bundleId == null || _bundleId!.isEmpty) {
      setState(() {
        _message = context.l10n.get('bundleIdMissing');
      });
      addAppLog('缺少 Bundle ID', level: LogLevel.error);
      return;
    }

    await _generateAndSyncFromVless(rawUri: rawUri, fallbackNodeName: '');
  }

  Future<void> _generateAndSyncFromVless({
    required String rawUri,
    required String fallbackNodeName,
  }) async {
    try {
      var savedName = '';
      final saved = await VpnConfig.generateFromVlessUri(
        onSaved: (name) => savedName = name,
        vlessUri: rawUri,
        fallbackNodeName: fallbackNodeName,
        password: '',
        bundleId: _bundleId!,
        setMessage: _setSaveMessage,
        logMessage: (msg) {
          addAppLog(msg);
        },
      );
      if (saved) await _syncHomeAfterImport(savedName);
    } catch (e) {
      if (!mounted) return;
      _setSaveMessage(context.l10n.get('vlessUriInvalid'));
      addAppLog('VLESS 链接创建失败: $e', level: LogLevel.error);
    }
  }

  Future<void> _syncHomeAfterImport(String preferredName) async {
    await VpnConfig.load();
    final targetName = preferredName.trim().isNotEmpty
        ? preferredName.trim()
        : (VpnConfig.nodes.isNotEmpty ? VpnConfig.nodes.last.name : '');
    if (targetName.isEmpty) return;
    GlobalState.lastImportedNodeName.value = targetName;
    GlobalState.nodeListRevision.value++;
    GlobalState.activeNodeName.value = '';
    addAppLog('✅ 导入节点已同步到首页: $targetName');
    if (Platform.isIOS) {
      addAppLog(await NativeBridge.prepareNodeForTunnel(targetName));
    }
    if (!mounted) return;
    final message = context.l10n.get('configSaved');
    setState(() => _message = message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.get('pasteLink')),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        elevation: 0,
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.35),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.l10n.get('importLink'),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                context.l10n.get('pasteLink'),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const Key('vless-link-input'),
                                controller: _vlessUriController,
                                minLines: 5,
                                maxLines: 8,
                                keyboardType: TextInputType.multiline,
                                textAlignVertical: TextAlignVertical.top,
                                decoration: InputDecoration(
                                  hintText: context.l10n.get('vlessUriHint'),
                                  alignLabelWithHint: true,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                context.l10n.get('vlessOnlyHint'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_message.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          _message,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              onPressed: _autoFlowRunning ? null : _onCreateConfig,
              child: Text(context.l10n.get('saveConfig')),
            ),
          ],
        ),
      ),
    );
  }
}
