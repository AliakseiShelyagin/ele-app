import 'package:material_ui/material_ui.dart';

import 'documents/doc_browser_page.dart';
import 'scanner/scanner_page.dart';

/// A tool shown as a card on the main page.
///
/// Adding a tool: implement its page, add a ToolDef here with the same id as the
/// server tool (server/app/tools.py) and place the id in assets/config.json -> home_layout.
class ToolDef {
  const ToolDef({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.builder,
  });

  final String id;
  final String title;
  final String subtitle;
  final String icon; // assets/icons/<icon>.svg
  final WidgetBuilder builder;
}

final Map<String, ToolDef> tools = {
  for (final t in [
    ToolDef(
      id: 'component_scanner',
      title: 'Component scanner',
      subtitle: 'Scan a label or search a part: projects, PCBs, purchases, specs',
      icon: 'scanner',
      builder: (_) => const ScannerPage(),
    ),
    ToolDef(
      id: 'bom_storage',
      title: 'BOMs',
      subtitle: 'BOM storage',
      icon: 'bom',
      builder: (_) => const DocBrowserPage(typeId: 'bom', title: 'BOM storage', icon: 'bom'),
    ),
    ToolDef(
      id: 'purchase_lists',
      title: 'Purchase',
      subtitle: 'Purchase lists',
      icon: 'purchase',
      builder: (_) => const DocBrowserPage(typeId: 'purchase', title: 'Purchase lists', icon: 'purchase'),
    ),
  ])
    t.id: t,
};
