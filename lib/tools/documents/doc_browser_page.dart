import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/labels.dart';
import '../../widgets/tag_input.dart';
import 'doc_download.dart';
import 'doc_upload_page.dart';
import 'doc_view_page.dart';
import '../../widgets/shadow_card.dart';

final Map<String, Future<DocTypeInfo>> _typeCache = {};

Future<DocTypeInfo> docTypeInfo(BuildContext context, String typeId) {
  final api = context.read<AppState>().api;
  return _typeCache[typeId] ??= api.docTypes().then((all) => all.firstWhere((t) => t.typeId == typeId)).catchError((
    Object e,
  ) {
    _typeCache.remove(typeId);
    throw e;
  });
}

const _sorts = {'date': 'Upload date', 'name': 'Name', 'project': 'Project', 'pcb': 'PCB'};

/// List of one document database (BOMs, purchase lists...): newest version per document,
/// search, dropdown filter by project / PCB, sort, download of the original file.
class DocBrowserPage extends StatefulWidget {
  const DocBrowserPage({super.key, required this.typeId, required this.title, required this.icon});

  final String typeId;
  final String title;
  final String icon;

  @override
  State<DocBrowserPage> createState() => _DocBrowserPageState();
}

class _DocBrowserPageState extends State<DocBrowserPage> {
  DocTypeInfo? _type;
  List<DocSummary>? _docs;
  Object? _error;
  bool _searching = false;
  final _search = TextEditingController();
  Timer? _debounce;
  String _sort = 'date';
  String _order = 'desc';
  final Map<String, Set<int>> _filter = {'project': {}, 'pcb': {}};
  final Map<String, List<Tag>> _filterTags = {};

  List<String> get _filterKinds => (_type?.tagKinds ?? const []).where((k) => k == 'project' || k == 'pcb').toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      _type ??= await docTypeInfo(context, widget.typeId);
      if (!mounted) return;
      final docs = await context.read<AppState>().api.browse(
        widget.typeId,
        q: _search.text.trim(),
        project: _filter['project']!.toList(),
        pcb: _filter['pcb']!.toList(),
        sort: _sort,
        order: _order,
      );
      if (mounted) setState(() => _docs = docs);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadFilterTags() async {
    final api = context.read<AppState>().api;
    try {
      for (final k in _filterKinds) {
        _filterTags[k] = await api.tags(k);
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _openUpload() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DocUploadPage(type: _type!, title: widget.title),
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _openDoc(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DocViewPage(type: _type!, docId: id),
      ),
    );
    _load();
  }

  Widget _filterMenu() {
    final count = _filter.values.fold<int>(0, (n, s) => n + s.length);
    return MenuAnchor(
      onOpen: _loadFilterTags,
      menuChildren: [
        for (final k in _filterKinds) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Text(tagKindLabels[k]!, style: Theme.of(context).textTheme.labelLarge),
          ),
          if ((_filterTags[k] ?? const []).isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(14, 4, 14, 8), child: Text('No tags yet')),
          for (final t in _filterTags[k] ?? const <Tag>[])
            CheckboxMenuButton(
              closeOnActivate: false,
              value: _filter[k]!.contains(t.id),
              onChanged: (v) {
                setState(() => v == true ? _filter[k]!.add(t.id) : _filter[k]!.remove(t.id));
                _load();
              },
              child: TagLabel(t.name, kind: k),
            ),
        ],
        const Divider(),
        MenuItemButton(
          leadingIcon: const SvgIcon('close', size: 16),
          onPressed: count == 0
              ? null
              : () {
                  setState(() => _filter.forEach((_, v) => v.clear()));
                  _load();
                },
          child: const Text('Clear filter'),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: 'Filter',
        onPressed: _type == null ? null : () => controller.isOpen ? controller.close() : controller.open(),
        icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: const SvgIcon('filter')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar(
        context,
        widget.title,
        titleWidget: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search by name or PCB',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  filled: false,
                ),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 300), _load);
                },
                onSubmitted: (_) => _load(),
              )
            : null,
        actions: [
          IconButton(
            tooltip: 'Search',
            icon: SvgIcon(_searching ? 'close' : 'search'),
            onPressed: () {
              setState(() => _searching = !_searching);
              if (!_searching && _search.text.isNotEmpty) {
                _search.clear();
                _load();
              }
            },
          ),
          _filterMenu(),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const SvgIcon('sort'),
            onSelected: (v) {
              setState(() {
                if (v == 'order') {
                  _order = _order == 'desc' ? 'asc' : 'desc';
                } else {
                  _sort = v;
                }
              });
              _load();
            },
            itemBuilder: (_) => [
              for (final e in _sorts.entries)
                if (e.key != 'project' || (_type?.tagKinds.contains('project') ?? true))
                  CheckedPopupMenuItem(value: e.key, checked: _sort == e.key, child: Text(e.value)),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'order', child: Text(_order == 'desc' ? 'Descending' : 'Ascending')),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_error != null) return MessageView(_error.toString(), onRetry: _load);
    if (_docs == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _docs!.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => i == 0
                ? _AddRow(label: widget.typeId == 'bom' ? 'Add BOM' : 'Add purchase list', onTap: _openUpload)
                : _DocRow(doc: _docs![i - 1], icon: widget.icon, type: _type!, onOpen: _openDoc),
          ),
        ),
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ShadowCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              SvgIcon('add', size: 26, color: scheme.primary),
              const SizedBox(width: 14),
              Text(
                label,
                style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocRow extends StatefulWidget {
  const _DocRow({required this.doc, required this.icon, required this.type, required this.onOpen});

  final DocSummary doc;
  final String icon;
  final DocTypeInfo type;
  final ValueChanged<int> onOpen;

  @override
  State<_DocRow> createState() => _DocRowState();
}

class _DocRowState extends State<_DocRow> {
  late int _selected = widget.doc.id;

  @override
  void didUpdateWidget(covariant _DocRow old) {
    super.didUpdateWidget(old);
    if (old.doc.id != widget.doc.id) _selected = widget.doc.id;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final scheme = Theme.of(context).colorScheme;
    final versioned = widget.type.versioned;
    final selected = d.versions.firstWhere(
      (v) => v.id == _selected,
      orElse: () => DocVersion(d.id, d.version, d.uploadedAt),
    );
    final ext = d.originalFilename.contains('.') ? '.${d.originalFilename.split('.').last}' : '';
    final filename = selected.id == d.id ? d.originalFilename : '${d.name}_${selected.version}$ext';
    final dates = <(String, String)>[
      if (!versioned) ('Document date', d.meta['document_date'] ?? ''),
      if (!versioned) ('Order date', d.meta['order_date'] ?? ''),
      ('Uploaded', formatDate(selected.uploadedAt)),
    ];
    final sender = versioned ? '' : (d.meta['sender'] ?? '');
    // SelectionArea outside, InkWell inside: a tap opens, long press / drag selects text.
    return ShadowCard(
      clipBehavior: Clip.antiAlias,
      child: SelectionArea(
        child: InkWell(
          onTap: () => widget.onOpen(_selected),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: SvgIcon(widget.icon, size: 30, color: scheme.primary),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.name,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (sender.isNotEmpty) Text(sender, style: TextStyle(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      InfoLine(items: dates),
                      if (d.tags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final kind in const ['project', 'pcb', 'purchase'])
                              for (final t in d.tagsOf(kind)) TagLabel(t.name, kind: kind),
                          ],
                        ),
                      ],
                      if (d.creator.isNotEmpty) ...[const SizedBox(height: 8), PersonChip(d.creator, role: 'Creator')],
                    ],
                  ),
                ),
                if (versioned && d.versions.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 4),
                    child: VersionBlock(
                      value: _selected,
                      versions: d.versions,
                      onChanged: (v) => setState(() => _selected = v),
                    ),
                  ),
                DownloadButton(type: widget.type.typeId, id: _selected, filename: filename),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
