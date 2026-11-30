import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/concave.dart';
import '../../widgets/labels.dart';
import '../../widgets/scroll_shadows.dart';
import '../../widgets/tag_input.dart';
import '../components/component_page.dart';
import 'doc_download.dart';
import '../../widgets/shadow_card.dart';

const columnLabels = {
  'part_number': 'Part number',
  'manufacturer_part': 'Manufacturer part',
  'reference_designators': 'Designators',
  'supplier': 'Supplier',
  'supplier_part': 'Supplier part',
  'price': 'Price',
  'description': 'Description',
  'quantity': 'Qty',
};

// Header layout shared by the viewer and the edit dialog, so both show the fields in the same
// order: name, dates, people, description, then the other details (most relevant first).
const _dateKeys = ['document_date', 'order_date', 'delivery_date'];
const _personKeys = ['contact_name'];
const _detailOrder = ['sender', 'invoice_number', 'order_number', 'customer_number', 'receiver', 'currency'];

/// Meta fields of a document type, ordered by relevance (see above). Unknown keys keep their order at the end.
List<MetaField> orderedMeta(DocTypeInfo t, List<String> keys, {bool rest = false}) => [
  for (final k in keys) ...t.metaFields.where((f) => f.key == k),
  if (rest) // fields of a type that are in no group, in the type's own order
    ...t.metaFields.where((f) => !_dateKeys.contains(f.key) && !_personKeys.contains(f.key) && !keys.contains(f.key)),
];

/// Document viewer: editable info header + contents table.
/// Opened from a component, [highlightComponentId] marks its rows and shows them first.
class DocViewPage extends StatefulWidget {
  const DocViewPage({super.key, required this.type, required this.docId, this.highlightComponentId});

  final DocTypeInfo type;
  final int docId;
  final int? highlightComponentId;

  @override
  State<DocViewPage> createState() => _DocViewPageState();
}

class _DocViewPageState extends State<DocViewPage> {
  DocDetail? _doc;
  Object? _error;
  late int _docId = widget.docId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<AppState>().api.document(widget.type.typeId, _docId);
      if (mounted) {
        setState(() {
          _doc = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save({
    String? name,
    String? description,
    String? creator,
    Map<String, List<String>>? tags,
    Map<String, String>? meta,
  }) async {
    try {
      final d = await context.read<AppState>().api.updateDocument(
        widget.type.typeId,
        _docId,
        name: name,
        description: description,
        creator: creator,
        tags: tags,
        meta: meta,
      );
      if (mounted) setState(() => _doc = d);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Map<String, List<String>> _tagMap(DocSummary s) => {
    for (final k in widget.type.tagKinds.where((k) => k != 'version')) k: s.tagsOf(k).map((t) => t.name).toList(),
  };

  Future<void> _delete() async {
    final s = _doc!.summary;
    final what = widget.type.versioned ? '"${s.name}" version ${s.version}' : '"${s.name}"';
    if (!await confirm(context, 'Delete document', 'Delete $what? This cannot be undone.')) return;
    if (!mounted) return;
    try {
      await context.read<AppState>().api.deleteDocument(widget.type.typeId, _docId);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _editInfo() async {
    final s = _doc!.summary;
    final name = TextEditingController(text: s.name);
    final desc = TextEditingController(text: s.description);
    final creator = TextEditingController(text: s.creator);
    final meta = {for (final f in widget.type.metaFields) f.key: TextEditingController(text: s.meta[f.key] ?? '')};
    Widget field(MetaField f) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: meta[f.key],
        decoration: InputDecoration(labelText: f.label),
      ),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit info'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 10),
                for (final f in orderedMeta(widget.type, _dateKeys)) field(f),
                if (widget.type.hasCreator) ...[
                  TextField(
                    controller: creator,
                    decoration: const InputDecoration(labelText: 'Purchase creator'),
                  ),
                  const SizedBox(height: 10),
                ],
                for (final f in orderedMeta(widget.type, _personKeys)) field(f),
                TextField(
                  controller: desc,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 10),
                for (final f in orderedMeta(widget.type, _detailOrder, rest: true)) field(f),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      await _save(
        name: name.text.trim(),
        description: desc.text.trim(),
        creator: widget.type.hasCreator ? creator.text.trim() : null,
        meta: widget.type.metaFields.isEmpty ? null : meta.map((k, c) => MapEntry(k, c.text.trim())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar(
        context,
        _doc?.summary.name ?? 'Document',
        actions: [
          // download (primary colour), edit (neutral) and delete (red) are told apart at a glance
          if (_doc != null) ...[
            DownloadButton(type: widget.type.typeId, id: _docId, filename: _doc!.summary.originalFilename),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Edit info',
              style: concaveButtonStyle(context),
              icon: const SvgIcon('edit'),
              onPressed: _editInfo,
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Delete',
              style: concaveButtonStyle(context, tint: Theme.of(context).colorScheme.error),
              icon: SvgIcon('delete', color: Theme.of(context).colorScheme.error),
              onPressed: _delete,
            ),
            const SizedBox(width: 12),
          ],
        ],
      ),
      body: _error != null
          ? MessageView(_error.toString(), onRetry: _load)
          : _doc == null
          ? const Center(child: CircularProgressIndicator())
          : SelectionArea(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [_header(), const SizedBox(height: 12), _table()],
              ),
            ),
    );
  }

  Widget _header() {
    final s = _doc!.summary;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final tags = _tagMap(s);
    // dates get their own, prominent line; people get coloured name chips on their own lines
    final dates = <(String, String)>[
      for (final f in orderedMeta(widget.type, _dateKeys)) (f.label, s.date(f.key)),
      ('Uploaded', formatDate(s.uploadedAt)),
    ];
    final people = <(String, String)>[
      if (widget.type.hasCreator && s.creator.isNotEmpty) ('Creator', s.creator),
      for (final f in orderedMeta(widget.type, _personKeys))
        if ((s.meta[f.key] ?? '').isNotEmpty) (f.label, s.meta[f.key]!),
    ];
    final info = <(String, String)>[
      ('File', s.originalFilename),
      for (final f in orderedMeta(widget.type, _detailOrder, rest: true))
        if ((s.meta[f.key] ?? '').isNotEmpty) (f.label, s.meta[f.key]!),
      ('Rows', '${_doc!.rows.length}'),
    ];
    return ShadowCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(s.name, style: Theme.of(context).textTheme.titleLarge)),
                if (widget.type.versioned && s.versions.length > 1)
                  VersionBlock(
                    value: _docId,
                    versions: s.versions,
                    onChanged: (v) {
                      if (v != _docId) {
                        setState(() {
                          _docId = v;
                          _doc = null;
                        });
                        _load();
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 6),
            InfoLine(items: dates),
            for (final (role, name) in people)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: PersonChip(name, role: role),
              ),
            if (s.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(s.description)),
            const SizedBox(height: 10),
            Concave(
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 18,
                  runSpacing: 6,
                  children: [
                    for (final (k, v) in info)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$k: ',
                              style: TextStyle(color: muted),
                            ),
                            TextSpan(text: v),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final kind in tags.keys) ...[
              TagInput(
                kind: kind,
                values: tags[kind]!,
                single: widget.type.singleTags.contains(kind),
                onChanged: (v) {
                  final next = {...tags, kind: v};
                  final req = widget.type.requiredAnyTags;
                  if (req.isNotEmpty && !req.any((k) => (next[k] ?? []).isNotEmpty)) {
                    showError(context, 'At least one ${req.map((k) => tagKindLabels[k]).join(' or ')} tag is required');
                    return;
                  }
                  _save(tags: next);
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  String _columnLabel(String c) {
    final label = columnLabels[c] ?? c;
    final currency = (_doc!.summary.meta['currency'] ?? '').trim();
    return c == 'price' && currency.isNotEmpty ? '$label ($currency)' : label;
  }

  Widget _table() {
    final hl = widget.highlightComponentId;
    // rows of the component this page was opened for come first (view only, nothing is saved)
    final rows = [
      ..._doc!.rows.where((r) => hl != null && r.componentId == hl),
      ..._doc!.rows.where((r) => hl == null || r.componentId != hl),
    ];
    if (rows.isEmpty) return const MessageView('No rows were found in this document');
    final cols = widget.type.columns.where((c) => rows.any((r) => (r.values[c] ?? '').isNotEmpty)).toList();
    final extraCols = <String>{for (final r in rows) ...r.extra.keys}.toList();
    final scheme = Theme.of(context).colorScheme;
    final linkCol = cols.isEmpty ? null : cols.first; // the part number column links to the component
    final highlight = scheme.primaryContainer;
    return ShadowCard(
      clipBehavior: Clip.antiAlias,
      child: ScrollShadows(
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 64,
          columnSpacing: 20,
          columns: [
            for (final c in cols) DataColumn(label: Text(_columnLabel(c)), numeric: c == 'quantity'),
            for (final c in extraCols) DataColumn(label: Text(c)),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                color: hl != null && r.componentId == hl ? WidgetStatePropertyAll(highlight) : null,
                cells: [
                  for (final c in cols)
                    if (c == linkCol && r.componentId != null)
                      DataCell(
                        Tooltip(
                          message: r.componentSummary.isEmpty ? 'Open in the component index' : r.componentSummary,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 300),
                                child: Text(
                                  (r.values[c] ?? '').isEmpty ? 'open' : r.values[c]!,
                                  style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(width: 4),
                              SvgIcon('link', size: 14, color: scheme.primary),
                            ],
                          ),
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ComponentPage(componentId: r.componentId!)),
                        ),
                      )
                    else
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: Text(r.values[c] ?? ''),
                        ),
                      ),
                  for (final c in extraCols) DataCell(Text(r.extra[c] ?? '')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
