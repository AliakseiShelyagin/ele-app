import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/concave.dart';
import '../../widgets/labels.dart';
import '../../widgets/tag_input.dart';
import '../documents/doc_browser_page.dart';
import '../documents/doc_view_page.dart';

/// Header used by component cards, the scanner sheet and the index viewer:
/// type icon, part name, "type + basic info" line.
class ComponentHeader extends StatelessWidget {
  const ComponentHeader(this.card, {super.key, this.badge, this.dense = false, this.trailing});

  final ComponentCard card;
  final String? badge;
  final bool dense;
  final Widget? trailing; // e.g. the "+" button of a scanner preview

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = dense ? 44.0 : 60.0;
    final sub = card.summary.isNotEmpty
        ? card.summary
        : (card.partTypes.isNotEmpty
              ? card.partTypes.join(', ')
              : (card.isIndexing ? 'looking up details...' : 'unknown type'));
    return Row(
      children: [
        Container(
          width: size,
          height: size,
          decoration: concaveDecoration(context, radius: 10),
          clipBehavior: Clip.antiAlias,
          child: Center(child: SvgIcon('comp_${card.icon}', size: size * 0.6, color: scheme.primary)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      card.partNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (dense ? Theme.of(context).textTheme.titleSmall : Theme.of(context).textTheme.titleMedium)
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        border: Border.all(color: scheme.tertiary),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(badge!, style: TextStyle(fontSize: 11, color: scheme.tertiary)),
                    ),
                  ],
                ],
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (!dense && card.manufacturer.isNotEmpty && card.manufacturer != 'Unknown')
                Text(card.manufacturer, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Full component window: header, projects / PCBs (from the documents, then the ones assigned by
/// hand), purchases, all specs.
class ComponentDetails extends StatelessWidget {
  const ComponentDetails(this.c, {super.key, this.badge, this.controller, this.header, this.onAdd});

  final ComponentFull c;
  final String? badge;
  final ScrollController? controller;
  final Widget? header; // e.g. the drag line of the scanner sheet
  final VoidCallback? onAdd; // scanner preview not in the index yet: "+" adds it

  Future<void> _openDoc(BuildContext context, String typeId, int id) async {
    try {
      final info = await docTypeInfo(context, typeId);
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DocViewPage(type: info, docId: id, highlightComponentId: c.card.id),
        ),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _openPcb(BuildContext context, PcbUsage p) async {
    if (p.versions.length == 1) return _openDoc(context, 'bom', p.versions.first['document_id'] as int);
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('PCB ${p.name}'),
        children: [
          for (final v in p.versions)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, v['document_id'] as int),
              child: Text('${v['bom_name']}  ${v['version'] ?? ''}  (qty ${v['quantity'] ?? '?'})'),
            ),
        ],
      ),
    );
    if (picked != null && context.mounted) await _openDoc(context, 'bom', picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = Theme.of(context).textTheme.titleSmall;
    Widget section(String name, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: title?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
    final pcbLabels = [
      for (final p in c.pcbs)
        '${p.name} (${p.versions.map((v) => v['version'] ?? '').where((v) => v.toString().isNotEmpty).join(', ')})',
    ];
    final none = Text('none', style: TextStyle(color: scheme.onSurfaceVariant));
    final preview = c.card.isPreview;
    return SelectionArea(
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ?header,
          ComponentHeader(
            c.card,
            badge: badge,
            trailing: onAdd == null ? null : AddToIndexButton(onPressed: onAdd!),
          ),
          if (c.card.isIndexing) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
          if (c.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(c.description)),
          if (preview)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                c.card.isIndexing
                    ? 'Not in the index. Looking up the details...'
                    : 'Not in the index. Press + to add it.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          if (!preview) ...[
            _TagSections(
              c,
              section: section,
              automatic: {
                'project': [for (final p in c.projects) TagLabel(p, kind: 'project')],
                'pcb': [
                  for (var i = 0; i < pcbLabels.length; i++)
                    TagLabel(pcbLabels[i], kind: 'pcb', link: true, onTap: () => _openPcb(context, c.pcbs[i])),
                ],
              },
            ),
            section(
              'Purchases',
              c.purchases.isEmpty
                  ? none
                  : TagChips(
                      [for (final p in c.purchases) '${p.identifier}${p.sender.isEmpty ? '' : ' · ${p.sender}'}'],
                      linkIcon: true,
                      kind: 'purchase',
                      onTap: (i) => _openDoc(context, 'purchase', c.purchases[i].documentId),
                    ),
            ),
          ],
          section(
            'Specifications',
            Concave(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2), child: _ParamTable(c)),
          ),
          if (c.aliases.isNotEmpty)
            section(
              'Known names',
              Text(
                c.aliases
                    .map((a) => '${a['alias']}${(a['supplier'] ?? '').toString().isEmpty ? '' : ' (${a['supplier']})'}')
                    .join(', '),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Status: ${c.card.status} · sources: ${c.sources.join(', ')}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                ),
                if (!preview)
                  TextButton.icon(
                    style: concaveButtonStyle(context),
                    onPressed: () async {
                      try {
                        await context.read<AppState>().api.reindex(c.card.id);
                        if (context.mounted) showInfo(context, 'Re-indexing queued');
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    icon: const SvgIcon('refresh', size: 16),
                    label: const Text('Re-index'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ParamTable extends StatelessWidget {
  const _ParamTable(this.c);

  final ComponentFull c;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <(String, String, int)>[];
    void walk(Map<String, dynamic> m, int depth) {
      m.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          rows.add((k, '', depth));
          walk(v, depth + 1);
        } else {
          rows.add((k, v is List ? v.join(', ') : v.toString(), depth));
        }
      });
    }

    rows.add(('manufacturer', c.card.manufacturer, 0));
    if (c.card.partTypes.isNotEmpty) rows.add(('type', c.card.partTypes.join(', '), 0));
    walk(c.params, 0);
    if (c.datasheetUrl.isNotEmpty) rows.add(('datasheet', c.datasheetUrl, 0));
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      border: TableBorder(horizontalInside: BorderSide(color: scheme.outlineVariant, width: 0.6)),
      children: [
        for (final (k, v, depth) in rows)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(depth * 12.0, 6, 16, 6),
                child: Text(k.replaceAll('_', ' '), style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(v, style: TextStyle(color: v == 'Unknown' ? scheme.onSurfaceVariant : null)),
              ),
            ],
          ),
      ],
    );
  }
}

/// "+" of a scanner preview: adds the component to the index.
class AddToIndexButton extends StatelessWidget {
  const AddToIndexButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: IconButton.filled(
      tooltip: 'Add to the index',
      onPressed: onPressed,
      icon: SvgIcon('add', color: Theme.of(context).colorScheme.onPrimary),
    ),
  );
}

/// One section per tag kind (components.tag_kinds): `automatic tags | manual tags (+)`. The
/// automatic ones come from the documents the component is in; the manual ones are assigned by
/// hand and have a cross, (+) adds one.
class _TagSections extends StatefulWidget {
  const _TagSections(this.c, {required this.section, required this.automatic});

  final ComponentFull c;
  final Widget Function(String title, Widget child) section;
  final Map<String, List<Widget>> automatic;

  @override
  State<_TagSections> createState() => _TagSectionsState();
}

class _TagSectionsState extends State<_TagSections> {
  static const _titles = {'project': 'Project', 'pcb': 'PCBs'};

  late Map<String, List<String>> _tags = widget.c.assignedTags;

  @override
  void didUpdateWidget(covariant _TagSections old) {
    super.didUpdateWidget(old);
    if (old.c != widget.c) _tags = widget.c.assignedTags;
  }

  Future<void> _set(String kind, List<String> names) async {
    final before = _tags;
    setState(() => _tags = {..._tags, kind: names});
    try {
      final c = await context.read<AppState>().api.setComponentTags(widget.c.card.id, {kind: names});
      if (mounted) setState(() => _tags = c.assignedTags);
    } catch (e) {
      if (!mounted) return;
      setState(() => _tags = before);
      showError(context, e);
    }
  }

  Future<void> _add(String kind, List<String> manual) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => TagPickerDialog(kind: kind, exclude: manual),
    );
    if (picked != null && !manual.contains(picked)) await _set(kind, [...manual, picked]);
  }

  Widget _row(String kind) {
    final scheme = Theme.of(context).colorScheme;
    final auto = widget.automatic[kind] ?? const <Widget>[];
    final manual = _tags[kind] ?? const <String>[];
    final label = tagKindLabels[kind] ?? kind;
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...auto,
        if (auto.isNotEmpty && manual.isNotEmpty)
          Container(
            width: 1.5,
            height: 20,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
          ),
        for (final n in manual)
          TagLabel(n, kind: kind, onDelete: () => _set(kind, manual.where((x) => x != n).toList())),
        if (auto.isEmpty && manual.isEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text('none', style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
        IconButton(
          tooltip: 'Add a $label tag by hand',
          style: concaveButtonStyle(context).copyWith(
            shape: const WidgetStatePropertyAll(CircleBorder()),
            minimumSize: const WidgetStatePropertyAll(Size(28, 28)),
            maximumSize: const WidgetStatePropertyAll(Size(28, 28)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: SvgIcon('add', size: 16, color: scheme.primary),
          onPressed: () => _add(kind, manual),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final kinds = AppConfig.instance.get<List<dynamic>>('components.tag_kinds', const ['project', 'pcb']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final k in kinds.map((e) => e.toString())) widget.section(_titles[k] ?? tagKindLabels[k] ?? k, _row(k)),
      ],
    );
  }
}
