import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/config.dart';
import '../widgets/common.dart';
import 'superuser_pages.dart';
import '../widgets/shadow_card.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _url = TextEditingController(text: context.read<AppState>().serverUrl);
  final _key = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _saveServer() async {
    setState(() => _busy = true);
    final state = context.read<AppState>();
    await state.setServer(url: _url.text, clientKey: _key.text.isEmpty ? null : _key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _url.text = state.serverUrl; // shows the completed URL (https:// / http:// added)
    });
    showInfo(
      context,
      state.connection == ConnectionStateX.online ? 'Connected' : 'Not connected: ${state.connectionError}',
    );
  }

  Future<void> _login() async {
    setState(() => _busy = true);
    try {
      await context.read<AppState>().enterSuperuser(_password.text);
      _password.clear();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    Widget section(String title, List<Widget> children) => ShadowCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
    final online = state.connection == ConnectionStateX.online;
    return Scaffold(
      appBar: appBar(context, 'Settings'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              section('Appearance', [
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {state.themeMode},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => state.setTheme(s.first),
                ),
              ]),
              const SizedBox(height: 12),
              section('Server', [
                Row(
                  children: [
                    SvgIcon('server', size: 18, color: online ? scheme.primary : scheme.error),
                    const SizedBox(width: 8),
                    Expanded(child: Text(online ? 'Connected' : 'Offline ${state.connectionError}')),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Server URL',
                    helperText: 'A domain is enough (https:// is added); an IP or host:port gets http://',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _key,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Client key (leave empty to keep the current one)',
                    helperText: state.hasCustomKey
                        ? 'A custom key is stored on this device'
                        : 'Using the key built into the app',
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(onPressed: _busy ? null : _saveServer, child: const Text('Save and connect')),
                ),
              ]),
              const SizedBox(height: 12),
              section('Super user', [
                if (!state.superuser) ...[
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _busy || !online ? null : _login,
                      icon: SvgIcon('lock', size: 18, color: scheme.onPrimary),
                      label: const Text('Enter super user mode'),
                    ),
                  ),
                ] else ...[
                  Text('Active - ends in ${(state.superuserExpiresIn / 60).ceil()} min or when this app disconnects.'),
                  const SizedBox(height: 8),
                  ListTile(
                    leading: const SvgIcon('settings'),
                    title: const Text('Server configuration (config.json)'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ConfigEditorPage())),
                  ),
                  ListTile(
                    leading: const SvgIcon('jobs'),
                    title: const Text('Background computations'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const JobsPage())),
                  ),
                  ListTile(
                    leading: const SvgIcon('logs'),
                    title: const Text('Server logs'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LogsPage())),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: state.leaveSuperuser,
                      icon: const SvgIcon('logout', size: 18),
                      label: const Text('Leave super user mode'),
                    ),
                  ),
                ],
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 8),
                child: Text(
                  appInfo(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
