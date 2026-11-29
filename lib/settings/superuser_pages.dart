import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/config.dart';
import '../widgets/common.dart';
import '../widgets/shadow_card.dart';

/// Pops the page when super-user mode ends (timeout / disconnect).
mixin _RequiresSuperuser<T extends StatefulWidget> on State<T> {
  void watchSuperuser() {
    final su = context.watch<AppState>().superuser;
    if (!su) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      });
    }
  }
}

/// TextEditingController that colours JSON: keys, strings, numbers, true/false/null, punctuation.
class JsonHighlightController extends TextEditingController {
  static final _token = RegExp(
    r'("(?:[^"\\]|\\.)*")(\s*:)?|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|\b(true|false|null)\b|([{}\[\],])',
  );

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final keyStyle = TextStyle(color: dark ? const Color(0xFF82B1FF) : const Color(0xFF1A5FB4));
    final strStyle = TextStyle(color: dark ? const Color(0xFFA5D6A7) : const Color(0xFF2E7D32));
    final numStyle = TextStyle(color: dark ? const Color(0xFFFFCC80) : const Color(0xFFB45309));
    final litStyle = TextStyle(
      color: dark ? const Color(0xFFCE93D8) : const Color(0xFF8E24AA),
      fontWeight: FontWeight.w600,
    );
    final punctStyle = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _token.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1), style: m.group(2) != null ? keyStyle : strStyle));
        if (m.group(2) != null) spans.add(TextSpan(text: m.group(2), style: punctStyle));
      } else if (m.group(3) != null) {
        spans.add(TextSpan(text: m.group(3), style: numStyle));
      } else if (m.group(4) != null) {
        spans.add(TextSpan(text: m.group(4), style: litStyle));
      } else {
        spans.add(TextSpan(text: m.group(5), style: punctStyle));
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}

class ConfigEditorPage extends StatefulWidget {
  const ConfigEditorPage({super.key});

  @override
  State<ConfigEditorPage> createState() => _ConfigEditorPageState();
}

class _ConfigEditorPageState extends State<ConfigEditorPage> with _RequiresSuperuser {
  final _text = JsonHighlightController();
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final cfg = await context.read<AppState>().api.adminConfig();
      _text.text = const JsonEncoder.withIndent('  ').convert(cfg);
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    Map<String, dynamic> parsed;
    try {
      parsed = jsonDecode(_text.text) as Map<String, dynamic>;
    } catch (e) {
      setState(() => _error = 'Invalid JSON: $e');
      return;
    }
    if (!await confirm(context, 'Save configuration', 'Write config.json on the server?', action: 'Save')) return;
    if (!mounted) return;
    try {
      await context.read<AppState>().api.saveAdminConfig(parsed);
      if (mounted) {
        setState(() => _error = null);
        showInfo(context, 'Saved. server.* and paths.* changes need a server restart.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    watchSuperuser();
    return Scaffold(
      appBar: appBar(
        context,
        'config.json',
        actions: [
          IconButton(tooltip: 'Reload', icon: const SvgIcon('refresh'), onPressed: _load),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton.icon(
              onPressed: _save,
              icon: SvgIcon('save', size: 18, color: Theme.of(context).colorScheme.onPrimary),
              label: const Text('Save'),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _text,
                      expands: true,
                      maxLines: null,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                      decoration: const InputDecoration(alignLabelWithHint: true),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> with _RequiresSuperuser {
  List<String>? _lines;
  Object? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await context.read<AppState>().api.adminLogs();
      if (!mounted) return;
      setState(() {
        _lines = l;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    watchSuperuser();
    return Scaffold(
      appBar: appBar(
        context,
        'Server logs',
        actions: [IconButton(tooltip: 'Refresh', icon: const SvgIcon('refresh'), onPressed: _load)],
      ),
      body: _error != null
          ? MessageView(_error.toString(), onRetry: _load)
          : _lines == null
          ? const Center(child: CircularProgressIndicator())
          : SelectionArea(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: _lines!.length,
                itemBuilder: (_, i) {
                  final l = _lines![i];
                  final scheme = Theme.of(context).colorScheme;
                  final color = l.contains(' ERROR ')
                      ? scheme.error
                      : (l.contains(' WARNING ') ? scheme.tertiary : null);
                  return Text(
                    l,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: color),
                  );
                },
              ),
            ),
    );
  }
}

class JobsPage extends StatefulWidget {
  const JobsPage({super.key});

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> with _RequiresSuperuser {
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _status;
  Object? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(Duration(seconds: AppConfig.instance.get<int>('jobs_refresh_s', 3)), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = context.read<AppState>().api;
      final d = await api.adminJobs();
      final s = await api.adminStatus();
      if (mounted) {
        setState(() {
          _data = d;
          _status = s;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _ts(dynamic v) =>
      v == null ? '-' : formatDate(DateTime.fromMillisecondsSinceEpoch(((v as num) * 1000).round()));

  @override
  Widget build(BuildContext context) {
    watchSuperuser();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: appBar(
        context,
        'Background computations',
        actions: [IconButton(tooltip: 'Refresh', icon: const SvgIcon('refresh'), onPressed: _load)],
      ),
      body: _error != null
          ? MessageView(_error.toString(), onRetry: _load)
          : _data == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                ShadowCard(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 24,
                      runSpacing: 8,
                      children: [
                        Text('Clients: ${_status?['active_clients']}'),
                        Text('Jobs: ${_data!['stats']}'),
                        Text('Components: ${_status?['components']}'),
                        Text('Documents: ${_status?['documents']}'),
                        Text('Agents: ${_status?['agents_available'] == true ? 'on' : 'off'}'),
                        Text('Sources: ${_status?['sources']}'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final j in (_data!['jobs'] as List).cast<Map<String, dynamic>>())
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ShadowCard(
                      child: ListTile(
                        leading: SvgIcon(
                          j['status'] == 'failed' ? 'close' : (j['status'] == 'done' ? 'check' : 'jobs'),
                          color: j['status'] == 'failed' ? scheme.error : scheme.primary,
                        ),
                        title: Text('#${j['id']} ${j['kind']} ${j['payload']}'),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${j['status']} · created ${_ts(j['created_at'])} · finished ${_ts(j['finished_at'])}',
                            ),
                            if (j['status'] == 'running')
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: LinearProgressIndicator(value: (j['progress'] as num).toDouble()),
                              ),
                            if ((j['error'] ?? '').toString().isNotEmpty)
                              Text(j['error'].toString(), style: TextStyle(color: scheme.error)),
                            if ((j['result'] as Map).isNotEmpty) Text('${j['result']}'),
                          ],
                        ),
                        trailing: j['status'] == 'failed'
                            ? IconButton(
                                tooltip: 'Retry',
                                icon: const SvgIcon('refresh'),
                                onPressed: () =>
                                    context.read<AppState>().api.retryJob(j['id'] as int).then((_) => _load()),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
