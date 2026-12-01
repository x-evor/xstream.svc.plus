import 'package:material_ui/material_ui.dart';
import '../utils/log_store.dart';
import '../l10n/app_localizations.dart';
import '../utils/app_theme.dart';

enum LogLevel { info, warning, error }

class LogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final String message;

  LogEntry(this.level, this.message) : timestamp = DateTime.now();

  String get formatted =>
      "[${_levelString(level)}] ${timestamp.toIso8601String()}: $message";

  static String _levelString(LogLevel level) {
    switch (level) {
      case LogLevel.info:
        return "INFO";
      case LogLevel.warning:
        return "WARN";
      case LogLevel.error:
        return "ERROR";
    }
  }
}

class LogConsole extends StatefulWidget {
  const LogConsole({super.key});

  @override
  LogConsoleState createState() => LogConsoleState();
}

class LogConsoleState extends State<LogConsole> {
  final List<LogEntry> _logs = [];

  @override
  void initState() {
    super.initState();
    _logs.addAll(LogStore.getAll());
  }

  void addLog(String message, {LogLevel level = LogLevel.info}) {
    final entry = LogEntry(level, message);
    setState(() {
      _logs.add(entry);
      // Bounded like LogStore: the console is a live view, not the archive.
      // The full record is on disk, so keeping every line here would just grow
      // a second unbounded copy for the lifetime of the connection.
      final overflow = _logs.length - LogStore.maxEntries;
      if (overflow > 0) {
        _logs.removeRange(0, overflow);
      }
    });
    LogStore.add(entry); // ⬅️ 同步写入共享全局日志
  }

  void clearLogs() {
    setState(() {
      _logs.clear();
    });
    LogStore.clear(); // ⬅️ 清空全局日志
  }

  void exportLogs() {
    final logText = _logs.map((e) => e.formatted).join('\n');
    debugPrint(logText);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.get('logExported'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return MediaQuery(
      data: mediaQuery.copyWith(
        textScaler: mediaQuery.textScaler.clamp(
          minScaleFactor: 1.0,
          maxScaleFactor: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton(
                onPressed: clearLogs,
                child: Text(
                  context.l10n.get('clearLogs'),
                  textScaler: TextScaler.noScaling,
                ),
              ),
              OutlinedButton(
                onPressed: exportLogs,
                child: Text(
                  context.l10n.get('exportLogs'),
                  textScaler: TextScaler.noScaling,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.xColors.consoleBackground,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: ListView.separated(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                itemCount: _logs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final log = _logs[index];
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SelectableText(
                      log.formatted,
                      textScaler: TextScaler.noScaling,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: _getColor(context, log.level),
                            fontFamily: 'monospace',
                            height: 1.35,
                          ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _getColor(BuildContext context, LogLevel level) {
    final xc = context.xColors;
    switch (level) {
      case LogLevel.info:
        return xc.consoleText;
      case LogLevel.warning:
        return xc.consoleWarning;
      case LogLevel.error:
        return xc.consoleError;
    }
  }
}
