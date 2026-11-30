import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Coloured header of a filter card (parametric search, document filters): title, optional
/// selection count, optional input (e.g. a search field) and a clear cross, enabled when
/// something is set. [strong] uses the primary colour instead of the soft container colour.
class FilterCardHeader extends StatelessWidget {
  const FilterCardHeader({
    super.key,
    required this.title,
    this.trailing,
    this.strong = false,
    this.count = 0,
    this.onClear,
  });

  final String title;
  final Widget? trailing;
  final bool strong;
  final int count;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = strong ? scheme.onPrimary : scheme.onPrimaryContainer;
    return Container(
      color: strong ? scheme.primary : scheme.primaryContainer,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, color: fg),
          ),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: ShapeDecoration(color: strong ? scheme.onPrimary : scheme.primary, shape: const StadiumBorder()),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: strong ? scheme.primary : scheme.onPrimary,
                ),
              ),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 10), Expanded(child: trailing!)] else const Spacer(),
          const SizedBox(width: 4),
          ClearCross(onPressed: onClear, color: fg),
        ],
      ),
    );
  }
}

/// Clear cross of a filter card: a bold cross on a tinted circle while there is something to
/// clear, faint otherwise.
class ClearCross extends StatelessWidget {
  const ClearCross({super.key, required this.onPressed, required this.color});

  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    return IconButton(
      tooltip: 'Clear',
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: on ? color.withValues(alpha: 0.14) : Colors.transparent,
        side: on ? BorderSide(color: color.withValues(alpha: 0.35)) : null,
      ),
      icon: SvgIcon('close', size: 20, color: on ? color : color.withValues(alpha: 0.3)),
    );
  }
}

/// Small text field for a filter card header.
class HeaderField extends StatelessWidget {
  const HeaderField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.error = false,
    this.search = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool error;
  final bool search;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 34,
    child: TextField(
      controller: controller,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: EdgeInsets.fromLTRB(search ? 0 : 10, 8, 10, 8),
        prefixIcon: search ? const Padding(padding: EdgeInsets.all(8), child: SvgIcon('search', size: 16)) : null,
        prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        errorText: error ? '' : null,
        errorStyle: const TextStyle(height: 0, fontSize: 0),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    ),
  );
}
