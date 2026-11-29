import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import 'component_page.dart';
import 'component_view.dart';
import '../../widgets/shadow_card.dart';

/// Plain list of component cards (e.g. the result of a parametric search). Tap opens the component.
/// Wide screens: list left, component right.
class ComponentListPage extends StatefulWidget {
  const ComponentListPage({super.key, required this.title, required this.items});

  final String title;
  final List<ComponentCard> items;

  @override
  State<ComponentListPage> createState() => _ComponentListPageState();
}

class _ComponentListPageState extends State<ComponentListPage> {
  int? _selected;

  void _open(ComponentCard c) {
    if (isWide(context)) {
      setState(() => _selected = c.id);
    } else {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ComponentPage(componentId: c.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.items.isEmpty
        ? const MessageView('Not found', icon: 'search')
        : ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: widget.items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final c = widget.items[i];
              return ShadowCard(
                color: c.id == _selected ? Theme.of(context).colorScheme.primaryContainer : null,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _open(c),
                  child: Padding(padding: const EdgeInsets.all(10), child: ComponentHeader(c, dense: true)),
                ),
              );
            },
          );
    return Scaffold(
      appBar: appBar(context, '${widget.title} (${widget.items.length})'),
      body: isWide(context)
          ? Row(
              children: [
                SizedBox(width: 400, child: list),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _selected == null
                      ? const MessageView('Select a component', icon: 'chip')
                      : ComponentLoader(key: ValueKey(_selected), componentId: _selected!),
                ),
              ],
            )
          : list,
    );
  }
}
