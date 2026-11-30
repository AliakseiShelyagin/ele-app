import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'core/config.dart';
import 'settings/settings_page.dart';
import 'settings/tag_editor_page.dart';
import 'tools/components/component_index_page.dart';
import 'tools/registry.dart';
import 'widgets/common.dart';
import 'widgets/shadow_card.dart';

/// Wide layout (PC, desktop app or a wide browser window) in landscape: the info bar is a vertical
/// side bar on the left. Narrow or portrait windows (phones, a desktop window made taller than wide):
/// it is a bottom bar. Follows the window size live.
bool sideBar(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return (isDesktopApp || isWide(context)) && size.width > size.height;
}

/// Main page: only tool cards, plus the info bar. On phones the bar uses the Scaffold's
/// bottom slot, so notifications (floating snack bars) appear above it instead of on it.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    if (sideBar(context)) {
      return const Scaffold(
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SideInfoBar(),
              Expanded(child: _ToolCards()),
            ],
          ),
        ),
      );
    }
    return const Scaffold(
      bottomNavigationBar: SafeArea(child: InfoBar()),
      body: SafeArea(child: _ToolCards()),
    );
  }
}

typedef _BarItem = (String icon, String label, WidgetBuilder page);

const List<_BarItem> _barItems = [
  ('component_db', 'Component index', _componentPage),
  ('flag', 'Tag editor', _tagPage),
  ('settings', 'Settings', _settingsPage),
];
Widget _componentPage(BuildContext _) => const ComponentIndexPage();
Widget _tagPage(BuildContext _) => const TagEditorPage();
Widget _settingsPage(BuildContext _) => const SettingsPage();

(Color, String) _status(BuildContext context, AppState state) {
  final scheme = Theme.of(context).colorScheme;
  return switch (state.connection) {
    ConnectionStateX.online => (scheme.primary, state.superuser ? 'online · super user' : 'online'),
    ConnectionStateX.connecting => (scheme.tertiary, 'connecting'),
    _ => (scheme.error, 'offline'),
  };
}

class _ToolCards extends StatelessWidget {
  const _ToolCards();

  @override
  Widget build(BuildContext context) {
    final enabled = context.watch<AppState>().enabledTools;
    final rows = AppConfig.instance.homeLayout
        .map((row) => row.where((id) => tools.containsKey(id) && (enabled == null || enabled.contains(id))).toList())
        .where((row) => row.isNotEmpty)
        .toList();
    // The rows share the screen height (first row 3 parts, the others 2) while they fit;
    // with more tools each row keeps a minimum height and the page scrolls.
    const gap = 16.0;
    final minRow = AppConfig.instance.get<double>('home_min_row_height_px', 150);
    return LayoutBuilder(
      builder: (context, box) {
        final flex = [for (var i = 0; i < rows.length; i++) i == 0 ? 3.0 : 2.0];
        final flexSum = flex.fold<double>(0, (a, b) => a + b);
        final free = box.maxHeight - 2 * gap - gap * (rows.length - 1);
        double height(int i) {
          final min = rows[i].length == 1 ? minRow * 1.3 : minRow;
          return box.maxHeight.isFinite ? (free * flex[i] / flexSum).clamp(min, double.infinity) : min;
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(gap),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const SizedBox(height: gap),
                    SizedBox(
                      height: height(i),
                      child: Row(
                        children: [
                          for (var j = 0; j < rows[i].length; j++) ...[
                            if (j > 0) const SizedBox(width: gap),
                            Expanded(child: _ToolCard(tools[rows[i][j]]!, large: rows[i].length == 1)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard(this.tool, {required this.large});

  final ToolDef tool;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ShadowCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: tool.builder)),
        child: LayoutBuilder(
          builder: (context, box) {
            final iconSize = (box.maxHeight * (large ? 0.32 : 0.36)).clamp(28.0, 96.0);
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgIcon(tool.icon, size: iconSize, color: scheme.primary),
                  SizedBox(height: box.maxHeight > 140 ? 12 : 4),
                  Text(
                    tool.title,
                    textAlign: TextAlign.center,
                    style: (large ? Theme.of(context).textTheme.titleLarge : Theme.of(context).textTheme.titleMedium)
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (large && box.maxHeight > 180)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        tool.subtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Left side bar (wide layout): "icon Name" lines on top, the server status at the bottom.
class SideInfoBar extends StatelessWidget {
  const SideInfoBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final cfg = AppConfig.instance;
    final border = BorderSide(color: scheme.outline, width: cfg.get<double>('theme.line_width', 1));
    final radius = BorderRadius.circular(cfg.get<double>('theme.radius', 12));
    final label = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500);
    final (dotColor, dotText) = _status(context, state);
    return Container(
      width: cfg.get<double>('side_bar_width_px', 240),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(right: border),
        boxShadow: elevationShadow(context, AppConfig.instance.get<int>('theme.bar_shadow_level', 4)),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, text, page) in _barItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                borderRadius: radius,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: page)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(
                    children: [
                      SvgIcon(icon, size: 26),
                      const SizedBox(width: 14),
                      Expanded(child: Text(text, style: label)),
                    ],
                  ),
                ),
              ),
            ),
          const Spacer(),
          Tooltip(
            message: state.connectionError.isEmpty ? state.serverUrl : state.connectionError,
            child: InkWell(
              borderRadius: radius,
              onTap: state.connect,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(dotText, style: Theme.of(context).textTheme.titleSmall)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom bar (phones): component index | tag editor | settings, plus the connection state.
class InfoBar extends StatelessWidget {
  const InfoBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final border = BorderSide(color: scheme.outline, width: AppConfig.instance.get<double>('theme.line_width', 1));
    Widget item(String icon, String label, WidgetBuilder page) => Expanded(
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: page)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgIcon(icon, size: 22),
              const SizedBox(height: 2),
              Text(label, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
    final (dotColor, dotText) = _status(context, state);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: border),
        boxShadow: [
          for (final b in elevationShadow(context, AppConfig.instance.get<int>('theme.bar_shadow_level', 4)))
            b.copyWith(offset: Offset(b.offset.dx, -b.offset.dy)),
        ],
      ),
      child: Row(
        children: [
          for (final (icon, text, page) in _barItems) item(icon, text, page),
          Tooltip(
            message: state.connectionError.isEmpty ? state.serverUrl : state.connectionError,
            child: InkWell(
              onTap: state.connect,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                    if (MediaQuery.sizeOf(context).width > 480) ...[
                      const SizedBox(width: 6),
                      Text(dotText, style: Theme.of(context).textTheme.labelMedium),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
