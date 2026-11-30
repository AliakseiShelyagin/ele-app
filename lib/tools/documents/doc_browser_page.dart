import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/concave.dart';
import '../../widgets/file_select.dart';
import '../../widgets/filter_card.dart';
import '../../widgets/labels.dart';
import '../../widgets/scroll_shadows.dart';
import '../../widgets/shadow_card.dart';
import '../../widgets/tag_input.dart';
import 'doc_download.dart';
import 'doc_upload_page.dart';
import 'doc_view_page.dart';

final Map<String, Future<DocTypeInfo>> _typeCache = {};

/// Manifest of a document type, cached; [fresh] asks the server again (the list page does, so a
/// server update - new tag kinds, filters - shows without restarting the app).
Future<DocTypeInfo> docTypeInfo(BuildContext context, String typeId, {bool fresh = false}) {
  final api = context.read<AppState>().api;
  if (fresh) _typeCache.remove(typeId);
  return _typeCache[typeId] ??= api.docTypes().then((all) => all.firstWhere((t) => t.typeId == typeId)).catchError((
    Object e,
  ) {
    _typeCache.remove(typeId);
    throw e;
  });
}

const _sorts = {
  'date': 'Upload date',
  'document_date': 'Document date',
  'name': 'Name',
  'project': 'Project',
  'pcb': 'PCB',
};
const _dateSorts = {'date', 'document_date'};

/// One filter card: the tags of a kind (project / PCB, chosen by tag id) or the values of one of the
/// type's value filters (person, supplier).
class _FilterKind {
  const _FilterKind(this.key, this.label, {required this.isTag});

  final String key;
  final String label;
  final bool isTag;
}

class _Option {
  const _Option(this.id, this.name);

  final String id; // tag id or the value itself
  final String name;
}

/// List of one document database (BOMs, purchase lists...): newest version per document, search,
/// filter cards (tags and the type's value filters, side by side, scrolling sideways when they do
/// not fit), sort, download of the original file. A file dropped anywhere on the page opens the
/// upload window with it.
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
  String? _sort; // the type's default sort until the user picks one
  String _order = 'desc';
  final Map<String, Set<String>> _filter = {};
  final Map<String, List<_Option>> _options = {};
  final Map<String, TextEditingController> _optionQuery = {};
  int _seq = 0; // drops responses that arrive after a newer request

  /// Project / PCB sorting only where the type has those tags; document date only where it has that field.
  bool _sortAvailable(String key) => switch (key) {
    'project' || 'pcb' => _type?.tagKinds.contains(key) ?? true,
    'document_date' => _hasDocumentDate && _type!.serverSortsDates,
    _ => true,
  };

  bool get _hasDocumentDate => _type?.metaFields.any((m) => m.key == 'document_date') ?? false;

  List<_FilterKind> get _filterKinds => [
    for (final k in _type?.tagKinds ?? const <String>[])
      if (k == 'project' || k == 'pcb') _FilterKind(k, tagKindLabels[k] ?? k, isTag: true),
    for (final f in _type?.valueFilters ?? const <MetaField>[]) _FilterKind(f.key, f.label, isTag: false),
  ];

  Set<String> _selected(String key) => _filter.putIfAbsent(key, () => <String>{});

  int get _filterCount => _filter.values.fold<int>(0, (n, s) => n + s.length);

  @override
  void initState() {
    super.initState();
    _load(freshType: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    for (final c in _optionQuery.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load({bool freshType = false}) async {
    final seq = ++_seq;
    setState(() => _error = null);
    try {
      _type ??= await docTypeInfo(context, widget.typeId, fresh: freshType);
      if (!mounted) return;
      final t = _type!;
      _sort ??= _sortAvailable(t.defaultSort) ? t.defaultSort : 'date';
      List<int> ids(String kind) => _selected(kind).map(int.parse).toList();
      final docs = await context.read<AppState>().api.browse(
        widget.typeId,
        q: _search.text.trim(),
        project: ids('project'),
        pcb: ids('pcb'),
        values: {for (final f in t.valueFilters) f.key: _selected(f.key).toList()},
        sort: _sort!,
        order: _order,
      );
      if (mounted && seq == _seq) setState(() => _docs = docs);
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    }
  }

  Future<void> _loadFilterOptions() async {
    final api = context.read<AppState>().api;
    try {
      final kinds = _filterKinds;
      final values = kinds.any((k) => !k.isTag) ? await api.filterValues(widget.typeId) : const {};
      for (final k in kinds) {
        _options[k.key] = k.isTag
            ? [for (final t in await api.tags(k.key)) _Option('${t.id}', t.name)]
            : [for (final (v, _) in values[k.key] ?? const <(String, int)>[]) _Option(v, v)];
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _openUpload([PickedFile? file]) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DocUploadPage(type: _type!, title: widget.title, initialFile: file),
      ),
    );
    if (ok == true) {
      _load();
      if (_filtering) _loadFilterOptions(); // a new person / supplier
    }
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

  void _setSort(String sort, String order) {
    setState(() {
      _sort = sort;
      _order = order;
    });
    _load();
  }

  String _orderLabel(String order) => _dateSorts.contains(_sort)
      ? (order == 'desc' ? 'Newest first' : 'Oldest first')
      : (order == 'desc' ? 'Z to A' : 'A to Z');

  Widget _filterButton() {
    final count = _filterCount;
    return ConcaveIconButton(
      tooltip: _filtering ? 'Hide filter' : 'Filter',
      selected: _filtering,
      onPressed: _type == null
          ? null
          : () {
              setState(() => _filtering = !_filtering);
              if (_filtering) _loadFilterOptions();
            },
      icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: const SvgIcon('filter')),
    );
  }

  /// Filter cards side by side, sharing the width; when they do not fit at their minimum width
  /// they keep it and the row scrolls sideways (edge shadows and a scrollbar show it).
  Widget _filterPanel() {
    final kinds = _filterKinds;
    final minWidth = AppConfig.instance.get<double>('browser.filter_card_min_width', 220);
    const gap = 12.0;
    const side = 12.0;
    return LayoutBuilder(
      builder: (context, box) {
        final inner = box.maxWidth - 2 * side;
        final fits = kinds.length * minWidth + (kinds.length - 1) * gap <= inner;
        final width = fits ? (inner - (kinds.length - 1) * gap) / kinds.length : minWidth;
        final row = IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < kinds.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                SizedBox(width: width, child: _filterCard(kinds[i])),
              ],
            ],
          ),
        );
        if (fits) return Padding(padding: const EdgeInsets.fromLTRB(side, 12, side, 12), child: row);
        return ScrollShadows(
          scrollbar: true,
          shadowWidth: 20,
          padding: const EdgeInsets.fromLTRB(side, 12, side, 22), // room for the card shadows and the scrollbar
          child: row,
        );
      },
    );
  }

  Widget _filterCard(_FilterKind kind) {
    final scheme = Theme.of(context).colorScheme;
    final options = _options[kind.key];
    final selected = _selected(kind.key);
    final query = _optionQuery.putIfAbsent(kind.key, TextEditingController.new);
    final q = query.text.trim().toLowerCase();
    final shown = options?.where((o) => selected.contains(o.id) || o.name.toLowerCase().contains(q)).toList();
    final maxHeight = AppConfig.instance.get<double>('browser.filter_list_height', 168);
    void toggle(_Option o) {
      setState(() => selected.contains(o.id) ? selected.remove(o.id) : selected.add(o.id));
      _load();
    }

    Widget message(String text) => Padding(
      padding: const EdgeInsets.all(12),
      child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
    );

    return ShadowCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterCardHeader(
            title: kind.label,
            count: selected.length,
            trailing: HeaderField(controller: query, hint: 'search', search: true, onChanged: (_) => setState(() {})),
            onClear: selected.isEmpty && query.text.isEmpty
                ? null
                : () {
                    query.clear();
                    final had = selected.isNotEmpty;
                    setState(selected.clear);
                    if (had) _load();
                  },
          ),
          if (shown == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            )
          else if (options!.isEmpty)
            message(kind.isTag ? 'No tags yet' : 'Nothing yet')
          else if (shown.isEmpty)
            message('No match')
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: ScrollShadows(
                axis: Axis.vertical,
                shadowWidth: 12,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final o in shown)
                      InkWell(
                        onTap: () => toggle(o),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TagLabel(
                              o.name,
                              kind: kind.key,
                              selected: selected.contains(o.id),
                              onTap: () => toggle(o),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: TextField(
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
      ),
    );
  }

  Widget _sortMenu() {
    return PopupMenuButton<String>(
      tooltip: 'Sort',
      style: concaveButtonStyle(context),
      icon: const SvgIcon('sort'),
      onSelected: (v) => v == 'asc' || v == 'desc' ? _setSort(_sort ?? 'date', v) : _setSort(v, _order),
      itemBuilder: (_) => [
        for (final e in _sorts.entries)
          if (_sortAvailable(e.key)) CheckedPopupMenuItem(value: e.key, checked: _sort == e.key, child: Text(e.value)),
        const PopupMenuDivider(),
        for (final o in const ['desc', 'asc'])
          CheckedPopupMenuItem(value: o, checked: _order == o, child: Text(_orderLabel(o))),
      ],
    );
  }

  /// "3 documents ... [Document date, newest first]": the current sort, a tap reverses it.
  Widget _listHeader() {
    final scheme = Theme.of(context).colorScheme;
    final n = _docs!.length;
    final filtered = _filterCount > 0 || _search.text.trim().isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: Text(
            '$n ${n == 1 ? 'document' : 'documents'}${filtered ? ' found' : ''}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
        if (_hasDocumentDate && !_type!.serverSortsDates)
          Tooltip(
            message: 'This server is older than v1.0.4: it sorts only by upload date, name, project or PCB',
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                'Update the server to sort by document date',
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ),
          ),
        Tooltip(
          message: 'Reverse the order',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(concaveRadius()),
              onTap: () => _setSort(_sort ?? 'date', _order == 'desc' ? 'asc' : 'desc'),
              child: Ink(
                decoration: concaveDecoration(context),
                padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgIcon('sort', size: 16, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text(_sorts[_sort] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(', ${_orderLabel(_order).toLowerCase()}', style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 2),
                    RotatedBox(
                      quarterTurns: _order == 'asc' ? 2 : 0,
                      child: SvgIcon('chevron_down', size: 16, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showFilter = _filtering && _filterKinds.isNotEmpty;
    final what = widget.typeId == 'bom' ? 'a BOM' : 'a purchase list';
    return Scaffold(
      appBar: appBar(
        context,
        widget.title,
        actions: [
          ConcaveIconButton(
            tooltip: _searching ? 'Close the search' : 'Search',
            selected: _searching,
            icon: SvgIcon(_searching ? 'close' : 'search'),
            onPressed: () {
              setState(() => _searching = !_searching);
              if (!_searching && _search.text.isNotEmpty) {
                _search.clear();
                _load();
              }
            },
          ),
          const SizedBox(width: 6),
          _filterButton(),
          const SizedBox(width: 6),
          _sortMenu(),
          const SizedBox(width: 12),
        ],
      ),
      body: FileDropArea(
        enabled: _type != null,
        extensions: _type?.extensions,
        hint: 'Drop to add $what',
        onFile: _openUpload,
        child: Column(
          children: [
            Reveal(
              visible: showFilter || _searching,
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: Column(
                        children: [
                          Reveal(visible: showFilter, child: _filterPanel()),
                          Reveal(visible: _searching, child: _searchField()),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                ],
              ),
            ),
            Expanded(child: _body()),
          ],
        ),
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
            itemCount: _docs!.length + 2,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => switch (i) {
              0 => _AddRow(label: widget.typeId == 'bom' ? 'Add BOM' : 'Add purchase list', onTap: _openUpload),
              1 => _listHeader(),
              _ => _DocRow(doc: _docs![i - 2], icon: widget.icon, type: _type!, onOpen: _openDoc),
            },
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
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
              if (dragAndDropSupported)
                Text('or drop a file here', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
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
      if (!versioned) ('Document date', d.date('document_date')),
      if (!versioned) ('Order date', d.date('order_date')),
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
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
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
                    padding: const EdgeInsets.only(top: 6, right: 8),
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
