import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import 'component_list_page.dart';
import 'component_page.dart';
import '../../widgets/shadow_card.dart';

/// Parametric search: a "Type" card (single choice), then one card per parameter of that type
/// (typed value + multiple choice list). Lists update in real time and only offer values that
/// exist together with the other choices. The wide search button at the bottom shows the result.
class ParametricSearchPage extends StatefulWidget {
  const ParametricSearchPage({super.key});

  @override
  State<ParametricSearchPage> createState() => _ParametricSearchPageState();
}

class _ParametricSearchPageState extends State<ParametricSearchPage> {
  ParametricResult? _res;
  Object? _error;
  String _type = '';
  final Map<String, Set<String>> _selected = {};
  final Map<String, TextEditingController> _text = {};
  final _typeQuery = TextEditingController();
  Timer? _debounce;
  int _seq = 0; // drops responses that arrive after a newer request
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _typeQuery.dispose();
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, List<String>> get _selectedBody => {
    for (final e in _selected.entries)
      if (e.value.isNotEmpty) e.key: e.value.toList(),
  };

  Map<String, String> get _textBody => {
    for (final e in _text.entries)
      if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
  };

  Future<void> _refresh() async {
    final seq = ++_seq;
    try {
      final r = await context.read<AppState>().api.parametric(type: _type, selected: _selectedBody, text: _textBody);
      if (!mounted || seq != _seq) return;
      setState(() {
        _res = r;
        _error = null;
      });
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    }
  }

  void _changed({bool now = false}) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(
      Duration(milliseconds: now ? 0 : AppConfig.instance.get<int>('parametric.debounce_ms', 200)),
      _refresh,
    );
  }

  void _setType(String t) {
    _type = t == _type ? '' : t;
    _selected.clear();
    for (final c in _text.values) {
      c.clear();
    }
    _changed(now: true);
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    try {
      final r = await context.read<AppState>().api.parametric(
        type: _type,
        selected: _selectedBody,
        text: _textBody,
        items: true,
      );
      if (!mounted) return;
      if (r.items.length == 1) {
        // only one match: show the component itself, no list to choose from
        await Navigator.push(context, MaterialPageRoute(builder: (_) => ComponentPage(componentId: r.items.first.id)));
        return;
      }
      final label = _res?.types.firstWhere((t) => t.type == _type, orElse: () => TypeCount(_type, _type, 0)).label;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ComponentListPage(title: label ?? 'Components', items: r.items),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _res;
    return Scaffold(
      appBar: appBar(
        context,
        'Parametric search',
        actions: [
          if (_type.isNotEmpty) TextButton(onPressed: () => _setType(_type), child: const Text('Clear')),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: SafeArea(child: _searchButton()),
      body: _error != null && r == null
          ? MessageView(_error.toString(), onRetry: _refresh)
          : r == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, box) {
                final cols = (box.maxWidth / 320).floor().clamp(1, 4);
                final w = (box.maxWidth - 24 - (cols - 1) * 12) / cols;
                return ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    _typeCard(r),
                    if (_type.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      if (r.params.isEmpty)
                        const MessageView('No parameters are known for this type yet')
                      else
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final p in r.params)
                              // a parameter without any value (with the other choices) is hidden unless it is in use
                              if (p.values.isNotEmpty || p.unavailable.isNotEmpty || _isActive(p.key))
                                SizedBox(width: w, child: _paramCard(p)),
                          ],
                        ),
                    ],
                  ],
                );
              },
            ),
    );
  }

  bool _isActive(String key) => (_selected[key]?.isNotEmpty ?? false) || (_text[key]?.text.trim().isNotEmpty ?? false);

  void _clearParam(String key) {
    _selected[key]?.clear();
    _text[key]?.clear();
    _changed(now: true);
  }

  /// Coloured card header: title, optional input, and a clear button (enabled when something is set).
  Widget _header(String title, {Widget? trailing, bool strong = false, VoidCallback? onClear}) {
    final scheme = Theme.of(context).colorScheme;
    final fg = strong ? scheme.onPrimary : scheme.onPrimaryContainer;
    return Container(
      color: strong ? scheme.primary : scheme.primaryContainer,
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
      child: Row(
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w600, color: strong ? scheme.onPrimary : scheme.onPrimaryContainer),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), Expanded(child: trailing)] else const Spacer(),
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Clear',
            visualDensity: VisualDensity.compact,
            onPressed: onClear,
            icon: SvgIcon('close', size: 18, color: onClear == null ? fg.withValues(alpha: 0.35) : fg),
          ),
        ],
      ),
    );
  }

  bool _typeMatches(TypeCount t) {
    final q = _typeQuery.text.trim().toLowerCase();
    return q.isEmpty || t.label.toLowerCase().contains(q) || t.type.replaceAll('_', ' ').contains(q);
  }

  /// Enter in the type field: exact name -> that type, otherwise the first match.
  void _submitType(ParametricResult r) {
    final q = _typeQuery.text.trim().toLowerCase();
    if (q.isEmpty) return;
    final matches = r.types.where(_typeMatches).toList();
    if (matches.isEmpty) return;
    final exact = matches.where((t) => t.label.toLowerCase() == q || t.type == q);
    final pick = exact.isNotEmpty ? exact.first : matches.first;
    if (pick.type != _type) _setType(pick.type);
  }

  Widget _typeCard(ParametricResult r) {
    final types = r.types.where((t) => t.type == _type || _typeMatches(t)).toList();
    return ShadowCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(
            'Type',
            strong: true,
            trailing: SizedBox(
              height: 34,
              child: TextField(
                controller: _typeQuery,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'type name, Enter selects',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submitType(r),
              ),
            ),
            onClear: _type.isEmpty && _typeQuery.text.isEmpty
                ? null
                : () {
                    _typeQuery.clear();
                    if (_type.isNotEmpty) {
                      _setType(_type); // tapping the selected type again clears it
                    } else {
                      setState(() {});
                    }
                  },
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: types.isEmpty
                ? Text(r.types.isEmpty ? 'The component index is empty' : 'No type matches')
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in types)
                        ChoiceChip(
                          shape: const StadiumBorder(),
                          showCheckmark: false,
                          label: Text('${t.label}  ${t.count}'),
                          selected: t.type == _type,
                          onSelected: (_) => _setType(t.type),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _paramCard(ParamFacet p) {
    final scheme = Theme.of(context).colorScheme;
    final ctrl = _text.putIfAbsent(p.key, TextEditingController.new);
    final sel = _selected.putIfAbsent(p.key, () => <String>{});
    final typed = ctrl.text.trim().toLowerCase().replaceAll(' ', '');
    bool matchesTyped(String v) => typed.isEmpty || v.toLowerCase().replaceAll(' ', '').contains(typed);
    final available = {for (final v in p.values) v.value};
    final values = [
      for (final v in p.unavailable)
        if (!available.contains(v)) ParamValue(v, 0),
      ...p.values,
    ];
    return ShadowCard(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(
            p.label,
            onClear: _isActive(p.key) ? () => _clearParam(p.key) : null,
            trailing: SizedBox(
              height: 34,
              child: TextField(
                controller: ctrl,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'value',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  errorText: p.textOk ? null : '',
                  errorStyle: const TextStyle(height: 0, fontSize: 0),
                ),
                onChanged: (_) => _changed(),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: AppConfig.instance.get<double>('parametric.list_max_height', 220)),
            child: values.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('No values', style: TextStyle(color: scheme.onSurfaceVariant)),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      for (final v in values)
                        _valueTile(
                          v,
                          checked: sel.contains(v.value),
                          missing: !available.contains(v.value),
                          dim: !matchesTyped(v.value),
                          onChanged: (on) {
                            on ? sel.add(v.value) : sel.remove(v.value);
                            _changed(now: true);
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _valueTile(
    ParamValue v, {
    required bool checked,
    required bool missing,
    required bool dim,
    required ValueChanged<bool> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = missing ? scheme.error : (dim ? scheme.onSurfaceVariant.withValues(alpha: 0.6) : null);
    return InkWell(
      onTap: () => onChanged(!checked),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Checkbox(value: checked, onChanged: (on) => onChanged(on == true), visualDensity: VisualDensity.compact),
            Expanded(
              child: Text(
                v.value,
                style: TextStyle(color: color, decoration: missing ? TextDecoration.lineThrough : null),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(missing ? '0' : '${v.count}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchButton() {
    final r = _res;
    final count = r?.count ?? 0;
    final ready = r != null && _type.isNotEmpty && _type == r.type;
    final enabled = ready && r.consistent && count > 0 && !_busy;
    final text = !ready
        ? (_type.isEmpty ? 'Choose a type' : 'Search')
        : count == 0
        ? 'Not found'
        : 'Search  ·  $count';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        onPressed: enabled ? _search : null,
        icon: _busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : SvgIcon(
                'search',
                size: 22,
                color: enabled ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).disabledColor,
              ),
        label: Text(text),
      ),
    );
  }
}
