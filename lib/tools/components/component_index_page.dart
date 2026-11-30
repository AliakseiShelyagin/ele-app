import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/concave.dart';
import 'component_page.dart';
import 'component_view.dart';
import 'parametric_page.dart';
import '../../widgets/shadow_card.dart';

/// Viewer of the whole component database. Wide screens: list left, component right.
class ComponentIndexPage extends StatefulWidget {
  const ComponentIndexPage({super.key});

  @override
  State<ComponentIndexPage> createState() => _ComponentIndexPageState();
}

class _ComponentIndexPageState extends State<ComponentIndexPage> {
  final _items = <ComponentCard>[];
  int _total = 0;
  bool _loading = false;
  Object? _error;
  final _q = TextEditingController();
  Timer? _debounce;
  int? _selected;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _reload();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _more();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _items.clear();
    _total = 0;
    await _more(force: true);
  }

  Future<void> _more({bool force = false}) async {
    if (_loading || (!force && _items.length >= _total)) return;
    setState(() => _loading = true);
    try {
      final (total, items) = await context.read<AppState>().api.components(
        q: _q.text.trim(),
        offset: _items.length,
        limit: AppConfig.instance.get<int>('browser.page_size', 50),
      );
      if (!mounted) return;
      setState(() {
        _total = total;
        _items.addAll(items);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Manual addition: the server creates the entry and the indexer fills in what it can.
  Future<void> _addComponent() async {
    final pn = TextEditingController();
    final mfr = TextEditingController();
    final desc = TextEditingController();
    final fp = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add component'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pn,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Part number *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: mfr,
                decoration: const InputDecoration(labelText: 'Manufacturer'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: fp,
                decoration: const InputDecoration(labelText: 'Package / footprint'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: desc,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Description (e.g. "CAP CER 100nF 50V X7R 0603")'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, pn.text.trim().isNotEmpty), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final (id, created) = await context.read<AppState>().api.addComponent(
        partNumber: pn.text.trim(),
        manufacturer: mfr.text.trim(),
        description: desc.text.trim(),
        footprint: fp.text.trim(),
      );
      if (!mounted) return;
      showInfo(context, created ? 'Added - indexing runs in the background' : 'Already in the index');
      await _reload();
      if (!mounted) return;
      if (isWide(context)) {
        setState(() => _selected = id);
      } else {
        Navigator.push(context, MaterialPageRoute(builder: (_) => ComponentPage(componentId: id)));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _open(ComponentCard c) {
    if (isWide(context)) {
      setState(() => _selected = c.id);
    } else {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ComponentPage(componentId: c.id)));
    }
  }

  Widget _list() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  decoration: InputDecoration(
                    hintText: 'Search part number, value, manufacturer',
                    prefixIcon: const Padding(padding: EdgeInsets.all(10), child: SvgIcon('search', size: 18)),
                    suffixText: '$_total',
                  ),
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 300), _reload);
                  },
                ),
              ),
              const SizedBox(width: 8),
              ConcaveIconButton(
                tooltip: 'Parametric search',
                icon: const SvgIcon('param_tree', size: 22),
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const ParametricSearchPage())),
              ),
            ],
          ),
        ),
        Expanded(
          child: _error != null && _items.isEmpty
              ? MessageView(_error.toString(), onRetry: _reload)
              : _items.isEmpty && !_loading
              ? const MessageView('No components yet. Upload a BOM or a purchase list.', icon: 'component_db')
              : RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView.separated(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: _items.length + (_loading ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      if (i >= _items.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final c = _items[i];
                      final selected = c.id == _selected;
                      return ShadowCard(
                        color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _open(c),
                          child: Padding(padding: const EdgeInsets.all(10), child: ComponentHeader(c, dense: true)),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(
      appBar: appBar(
        context,
        'Component index',
        actions: [
          ConcaveIconButton(
            tooltip: 'Add component',
            color: Theme.of(context).colorScheme.primary,
            icon: SvgIcon('add', color: Theme.of(context).colorScheme.primary),
            onPressed: _addComponent,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: wide
          ? Row(
              children: [
                SizedBox(width: 400, child: _list()),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _selected == null
                      ? const MessageView('Select a component', icon: 'chip')
                      : ComponentLoader(componentId: _selected!),
                ),
              ],
            )
          : _list(),
    );
  }
}
