import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/tag_input.dart';
import '../documents/doc_browser_page.dart';
import '../documents/doc_view_page.dart';

/// Header used by component cards, the scanner sheet and the index viewer:
/// icon/photo, part name, "type + basic info" line.
class ComponentHeader extends StatelessWidget {
  const ComponentHeader(this.card, {super.key, this.badge, this.dense = false, this.trailing});

  final ComponentCard card;
  final String? badge;
  final bool dense;
  final Widget? trailing; // e.g. the "+" button of a scanner preview

  @override
  Widget build(BuildContext context) {
    final api = context.read<AppState>().api;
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
          decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
          clipBehavior: Clip.antiAlias,
          child: card.hasImage
              ? Image.network(
                  api.authedUrl('/api/components/${card.id}/image'),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Center(child: SvgIcon('comp_${card.icon}', color: scheme.primary)),
                )
              : Center(
                  child: SvgIcon('comp_${card.icon}', size: size * 0.6, color: scheme.primary),
                ),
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

/// Full component window: header, related projects / PCBs / purchases, all specs.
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
            section(tagKindLabels['project']!, c.projects.isEmpty ? none : TagChips(c.projects, kind: 'project')),
            section(
              'PCBs',
              pcbLabels.isEmpty
                  ? none
                  : TagChips(pcbLabels, kind: 'pcb', linkIcon: true, onTap: (i) => _openPcb(context, c.pcbs[i])),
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
            section('Assigned tags', _AssignedTags(c)),
          ],
          section('Specifications', _ParamTable(c)),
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

/// Tags assigned to a component by hand (component index / component window), per kind.
class _AssignedTags extends StatefulWidget {
  const _AssignedTags(this.c);

  final ComponentFull c;

  @override
  State<_AssignedTags> createState() => _AssignedTagsState();
}

class _AssignedTagsState extends State<_AssignedTags> {
  late Map<String, List<String>> _tags = widget.c.assignedTags;

  @override
  void didUpdateWidget(covariant _AssignedTags old) {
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

  @override
  Widget build(BuildContext context) {
    final kinds = AppConfig.instance.get<List<dynamic>>('components.tag_kinds', const ['project', 'pcb']);
    return Column(
      children: [
        for (final k in kinds.map((e) => e.toString())) ...[
          TagInput(kind: k, values: _tags[k] ?? const [], onChanged: (v) => _set(k, v)),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
