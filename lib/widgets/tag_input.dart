import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'common.dart';
import 'labels.dart';

const tagKindLabels = {'project': 'Project', 'pcb': 'PCB', 'version': 'Version', 'purchase': 'Purchase ID'};

/// Tag field: selected tags as coloured chips with a cross, "Add" opens the picker.
/// With [single], at most one tag: picking another one replaces it ("Change").
class TagInput extends StatelessWidget {
  const TagInput({
    super.key,
    required this.kind,
    required this.values,
    required this.onChanged,
    this.label,
    this.single = false,
  });

  final String kind;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final String? label;
  final bool single;

  Future<void> _add(BuildContext context) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => TagPickerDialog(kind: kind, exclude: values),
    );
    if (picked == null || values.contains(picked)) return;
    onChanged(single ? [picked] : [...values, picked]);
  }

  @override
  Widget build(BuildContext context) {
    final kindLabel = tagKindLabels[kind] ?? kind;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label ?? kindLabel,
        contentPadding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final v in values)
            TagLabel(v, kind: kind, onDelete: () => onChanged(values.where((x) => x != v).toList())),
          ActionChip(
            shape: const StadiumBorder(),
            avatar: SvgIcon(single && values.isNotEmpty ? 'edit' : 'add', size: 16),
            label: Text(values.isEmpty ? 'Add $kindLabel' : (single ? 'Change' : 'Add')),
            onPressed: () => _add(context),
          ),
        ],
      ),
    );
  }
}

/// Search field + list of tags of one kind. "New tag" is always the first entry.
/// Enter: exact match -> select, otherwise first match -> select, no match -> create.
class TagListPanel extends StatefulWidget {
  const TagListPanel({
    super.key,
    required this.kind,
    required this.onSelect,
    this.exclude = const [],
    this.onRename,
    this.onDelete,
    this.autofocus = false,
  });

  final String kind;
  final ValueChanged<Tag> onSelect;
  final List<String> exclude;
  final Future<void> Function(Tag tag)? onRename; // editor: pencil button
  final Future<void> Function(Tag tag)? onDelete; // editor in super-user mode: cross
  final bool autofocus;

  @override
  State<TagListPanel> createState() => _TagListPanelState();
}

class _TagListPanelState extends State<TagListPanel> {
  final _query = TextEditingController();
  List<Tag> _tags = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final tags = await context.read<AppState>().api.tags(widget.kind);
      if (mounted) {
        setState(() {
          _tags = tags;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Tag> get _shown {
    final q = _query.text.trim().toLowerCase();
    return _tags
        .where((t) => !widget.exclude.contains(t.name) && (q.isEmpty || t.name.toLowerCase().contains(q)))
        .toList();
  }

  Future<void> _create() async {
    var name = _query.text.trim();
    if (name.isEmpty) {
      name = (await askText(context, 'New ${tagKindLabels[widget.kind] ?? widget.kind} tag', action: 'Create') ?? '')
          .trim();
      if (name.isEmpty) return;
    }
    if (!mounted) return;
    try {
      final tag = await context.read<AppState>().api.createTag(widget.kind, name);
      _query.clear();
      await reload();
      widget.onSelect(tag);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _submit() {
    final q = _query.text.trim().toLowerCase();
    final exact = _tags.where((t) => t.name.toLowerCase() == q && !widget.exclude.contains(t.name));
    if (q.isNotEmpty && exact.isNotEmpty) return widget.onSelect(exact.first);
    final shown = _shown;
    if (q.isNotEmpty && shown.isNotEmpty) return widget.onSelect(shown.first);
    _create();
  }

  Future<void> _run(Future<void> Function(Tag) action, Tag t) async {
    try {
      await action(t);
      await reload();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final q = _query.text.trim();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        TextField(
          controller: _query,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            hintText: 'Search or type a new tag, Enter to pick',
            prefixIcon: Padding(padding: EdgeInsets.all(10), child: SvgIcon('search', size: 18)),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    ListTile(
                      dense: true,
                      leading: SvgIcon('add', size: 18, color: scheme.primary),
                      title: Text(
                        q.isEmpty ? 'New tag' : 'New tag "$q"',
                        style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
                      ),
                      onTap: _create,
                    ),
                    if (_error != null) ListTile(title: Text(_error!)),
                    for (var i = 0; i < shown.length; i++)
                      ListTile(
                        dense: true,
                        selected: q.isNotEmpty && i == 0, // what Enter would pick
                        title: Align(
                          alignment: Alignment.centerLeft,
                          child: TagLabel(shown[i].name, kind: widget.kind),
                        ),
                        onTap: () => widget.onSelect(shown[i]),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${shown[i].usage}', style: TextStyle(color: scheme.onSurfaceVariant)),
                            if (widget.onRename != null)
                              IconButton(
                                tooltip: 'Rename',
                                icon: const SvgIcon('edit', size: 18),
                                onPressed: () => _run(widget.onRename!, shown[i]),
                              ),
                            if (widget.onDelete != null)
                              IconButton(
                                tooltip: 'Delete',
                                icon: SvgIcon('close', size: 18, color: scheme.error),
                                onPressed: () => _run(widget.onDelete!, shown[i]),
                              ),
                          ],
                        ),
                      ),
                    if (shown.isEmpty && !_loading)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          q.isEmpty ? 'No tags yet' : 'No matching tag - Enter creates it',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Tag selection window: returns the chosen or newly created tag name.
class TagPickerDialog extends StatelessWidget {
  const TagPickerDialog({super.key, required this.kind, this.exclude = const []});

  final String kind;
  final List<String> exclude;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Select ${tagKindLabels[kind] ?? kind}'),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 400,
        height: 440,
        child: TagListPanel(
          kind: kind,
          exclude: exclude,
          autofocus: true,
          onSelect: (t) => Navigator.pop(context, t.name),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

/// Read-only (optionally clickable) coloured tag labels of one kind.
class TagChips extends StatelessWidget {
  const TagChips(this.tags, {super.key, required this.kind, this.onTap, this.linkIcon = false});

  final List<String> tags;
  final String kind;
  final void Function(int index)? onTap;
  final bool linkIcon;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (var i = 0; i < tags.length; i++)
          TagLabel(tags[i], kind: kind, link: linkIcon, onTap: onTap == null ? null : () => onTap!(i)),
      ],
    );
  }
}
