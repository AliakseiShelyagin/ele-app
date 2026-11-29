import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/labels.dart';
import '../../widgets/scroll_shadows.dart';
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
/// search, filter bar by project / PCB (one scrollable tag row per kind), sort, download of the original file.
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
  bool _filtering = false;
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

  Widget _filterButton() {
    final count = _filter.values.fold<int>(0, (n, s) => n + s.length);
    return IconButton(
      tooltip: _filtering ? 'Hide filter' : 'Filter',
      isSelected: _filtering,
      onPressed: _type == null
          ? null
          : () {
              setState(() => _filtering = !_filtering);
              if (_filtering) _loadFilterTags();
            },
      icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: const SvgIcon('filter')),
    );
  }

  /// Filter bar above the search field: per tag kind one horizontally scrollable row of
  /// tags (tap to select) with its own clear button.
  Widget _filterBar() {
    return ShadowCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [for (final k in _filterKinds) _filterRow(k)]),
      ),
    );
  }

  Widget _filterRow(String kind) {
    final scheme = Theme.of(context).colorScheme;
    final tags = _filterTags[kind];
    final selected = _filter[kind]!;
    final label = tagKindLabels[kind] ?? kind;
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
          Expanded(
            child: tags == null
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : tags.isEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text('No tags yet', style: TextStyle(color: scheme.onSurfaceVariant)),
                  )
                : HScrollShadows(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(
                      children: [
                        for (final t in tags)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TagLabel(
                              t.name,
                              kind: kind,
                              selected: selected.contains(t.id),
                              onTap: () {
                                setState(() => selected.contains(t.id) ? selected.remove(t.id) : selected.add(t.id));
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          IconButton(
            tooltip: 'Clear the $label filter',
            icon: const SvgIcon('close', size: 18),
            onPressed: selected.isEmpty
                ? null
                : () {
                    setState(selected.clear);
                    _load();
                  },
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      autofocus: true,
      decoration: const InputDecoration(
        hintText: 'Search by name or PCB',
        prefixIcon: Padding(padding: EdgeInsets.all(10), child: SvgIcon('search', size: 18)),
      ),
      onChanged: (_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 300), _load);
      },
      onSubmitted: (_) => _load(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar(
        context,
        widget.title,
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
          _filterButton(),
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
      body: Column(
        children: [
          if (_filtering || _searching)
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Column(
                    children: [
                      if (_filtering && _filterKinds.isNotEmpty) _filterBar(),
                      if (_filtering && _filterKinds.isNotEmpty && _searching) const SizedBox(height: 10),
                      if (_searching) _searchField(),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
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
