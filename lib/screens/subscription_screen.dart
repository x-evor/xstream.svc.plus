import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../../utils/global_config.dart';
import '../../utils/native_bridge.dart';
import '../../utils/app_logger.dart';
import '../../widgets/log_console.dart' show LogLevel;
import '../../services/account_usage_service.dart';
import '../../services/session/session_manager.dart';
import '../../services/vpn_config_service.dart';
import '../l10n/app_localizations.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({
    super.key,
    this.initialVlessUri,
    this.simplifiedPasteOnly,
  });

  final String? initialVlessUri;
  final bool? simplifiedPasteOnly;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  final _vlessUriController = TextEditingController();
  final _nodeNameController = TextEditingController();
  final _domainController = TextEditingController();
  final _portController = TextEditingController(text: '443');
  final _uuidController = TextEditingController();
  String _message = '';
  String? _bundleId; // Start with null and load it asynchronously
  bool _autoFlowRunning = false;
  Timer? _autoParseDebounce;
  String _lastAutoParsedUri = '';
  final AccountUsageService _accountUsageService = AccountUsageService();
  AccountUsageSummary? _usageSummary;
  bool _usageLoading = false;

  bool get _isSimplifiedPasteOnly =>
      widget.simplifiedPasteOnly ?? Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (!_isSimplifiedPasteOnly) {
      _vlessUriController.addListener(_scheduleAutoParse);
    }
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

    if (!_isSimplifiedPasteOnly) {
      _loadUsageSummary();
    }
  }

  @override
  void dispose() {
    _autoParseDebounce?.cancel();
    if (!_isSimplifiedPasteOnly) {
      _vlessUriController.removeListener(_scheduleAutoParse);
    }
    _vlessUriController.dispose();
    _nodeNameController.dispose();
    _domainController.dispose();
    _portController.dispose();
    _uuidController.dispose();
    super.dispose();
  }

  void _scheduleAutoParse() {
    final rawUri = _vlessUriController.text.trim();
    _autoParseDebounce?.cancel();

    if (rawUri.isEmpty) {
      _lastAutoParsedUri = '';
      return;
    }

    if (!rawUri.startsWith('vless://') || rawUri == _lastAutoParsedUri) {
      return;
    }

    _autoParseDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final latestUri = _vlessUriController.text.trim();
      if (latestUri.isEmpty ||
          !latestUri.startsWith('vless://') ||
          latestUri == _lastAutoParsedUri) {
        return;
      }
      _lastAutoParsedUri = latestUri;
      _onParseVlessUri();
    });
  }

  Future<void> _onParseVlessUri() async {
    final rawUri = _vlessUriController.text.trim();
    if (rawUri.isEmpty) {
      setState(() {
        _message = context.l10n.get('vlessUriEmpty');
      });
      return;
    }

    try {
      final parsed = VpnConfig.parseVlessUri(
        rawUri,
        fallbackNodeName: _nodeNameController.text.trim(),
      );
      setState(() {
        _nodeNameController.text = parsed.name;
        _domainController.text = parsed.domain;
        _portController.text = parsed.port;
        _uuidController.text = parsed.uuid;
        _message =
            '${context.l10n.get('vlessUriParsed')}: ${parsed.protocol}/${parsed.network}/${parsed.security}';
      });
      addAppLog(
        '已解析 VLESS 链接: ${parsed.name}, ${parsed.protocol}/${parsed.network}/${parsed.security}',
      );
    } catch (e) {
      setState(() {
        _message = '${context.l10n.get('vlessUriInvalid')}: $e';
      });
      addAppLog('VLESS 链接解析失败: $e', level: LogLevel.error);
    }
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

    if (_isSimplifiedPasteOnly) {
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
      return;
    }

    if (_bundleId == null || _bundleId!.isEmpty) {
      setState(() {
        _message = context.l10n.get('bundleIdMissing');
      });
      addAppLog('缺少 Bundle ID', level: LogLevel.error);
      return;
    }

    if (rawUri.isNotEmpty) {
      await _generateAndSyncFromVless(
        rawUri: rawUri,
        fallbackNodeName: _nodeNameController.text.trim(),
      );
      return;
    }

    if (_nodeNameController.text.trim().isEmpty ||
        _domainController.text.trim().isEmpty ||
        _uuidController.text.trim().isEmpty) {
      setState(() {
        _message = context.l10n.get('requiredFieldsMissing');
      });
      addAppLog('缺少必填项', level: LogLevel.error);
      return;
    }

    var savedName = '';
    final saved = await VpnConfig.generateContent(
      onSaved: (name) => savedName = name,
      nodeName: _nodeNameController.text.trim(),
      domain: _domainController.text.trim(),
      port: _portController.text.trim(),
      uuid: _uuidController.text.trim(),
      password: '',
      bundleId: _bundleId!,
      setMessage: _setSaveMessage,
      logMessage: (msg) {
        addAppLog(msg);
      },
    );
    if (saved) await _syncHomeAfterImport(savedName);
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

  Future<void> _loadUsageSummary() async {
    final sessionToken = SessionManager.instance.sessionToken;
    if (sessionToken == null || sessionToken.trim().isEmpty) {
      return;
    }

    setState(() {
      _usageLoading = true;
    });

    try {
      final summary = await _accountUsageService.fetchUsageSummary(
        baseUrl: SessionManager.instance.baseUrl.value,
        sessionToken: sessionToken,
      );
      if (!mounted) return;
      setState(() {
        _usageSummary = summary;
      });
    } catch (_) {
      if (!mounted) return;
    } finally {
      if (mounted) {
        setState(() {
          _usageLoading = false;
        });
      }
    }
  }

  Widget _buildSimplifiedBody(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.get('importLink'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.get('pasteLink'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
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
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.get('vlessOnlyHint'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopFormBody(BuildContext context) {
    return Column(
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
                  '账户用量',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  _usageLoading
                      ? '正在从 accounts.example.com 同步权威流量统计…'
                      : _usageSummary == null
                          ? '登录后可查看由 accounts.example.com 聚合的权威流量与余额。'
                          : '累计 ${_usageSummary!.totalBytes} B，余额 ${_usageSummary!.currentBalance.toStringAsFixed(2)}，同步延迟约 ${_usageSummary!.syncDelaySeconds} 秒。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'xconnect-vpn 不在本地计算账单，展示数据以服务端分钟桶聚合结果为准。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _vlessUriController,
          decoration: InputDecoration(
            labelText: context.l10n.get('vlessUri'),
          ),
          maxLines: 2,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _nodeNameController,
          decoration: InputDecoration(
            labelText: context.l10n.get('nodeName'),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _domainController,
          decoration: InputDecoration(
            labelText: context.l10n.get('serverDomain'),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _portController,
          decoration: InputDecoration(
            labelText: context.l10n.get('port'),
          ),
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _uuidController,
          decoration: InputDecoration(
            labelText: context.l10n.get('uuid'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final simplified = _isSimplifiedPasteOnly;
    return Scaffold(
      appBar: simplified
          ? AppBar(
              centerTitle: true,
              title: Text(context.l10n.get('pasteLink')),
            )
          : AppBar(
              title: Text(context.l10n.get('addNodeConfig')),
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
                      if (simplified)
                        _buildSimplifiedBody(context)
                      else
                        _buildDesktopFormBody(context),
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
