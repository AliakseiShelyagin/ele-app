import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'common.dart';

/// Colour of a tag kind (project / pcb / version / purchase) from config.
Color tagColor(String kind) {
  final hex = AppConfig.instance.get<Map<String, dynamic>>('theme.tag_colors', const {})[kind];
  return hex is String ? hexColor(hex) : const Color(0xFF607D8B);
}

/// Stable colour per person name: the same name always gets the same colour.
Color personColor(String name) {
  final palette = AppConfig.instance.get<List<dynamic>>('theme.person_colors', const ['#1E88E5']);
  var h = 0x811c9dc5; // FNV-1a, stable across platforms and runs
  for (final unit in name.trim().toLowerCase().codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hexColor(palette[h % palette.length].toString());
}

/// Tinted, fully rounded tag label. Optional delete cross, tap and trailing link icon.
class TagLabel extends StatelessWidget {
  const TagLabel(this.text, {super.key, required this.kind, this.onTap, this.onDelete, this.link = false});

  final String text;
  final String kind;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final bool link;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tagColor(kind);
    final fg = Color.lerp(base, dark ? Colors.white : Colors.black, 0.3)!;
    final radius = AppConfig.instance.get<double>('theme.chip_radius', 20);
    return Material(
      color: base.withValues(alpha: dark ? 0.24 : 0.13),
      shape: StadiumBorder(side: BorderSide(color: base.withValues(alpha: 0.45))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, 4, onDelete == null ? 10 : 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: fg),
              ),
              if (link) ...[const SizedBox(width: 4), SvgIcon('link', size: 13, color: fg)],
              if (onDelete != null) ...[
                const SizedBox(width: 2),
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onDelete,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: SvgIcon('close', size: 14, color: fg),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A person's name: saturated colour by name, on its own line.
class PersonChip extends StatelessWidget {
  const PersonChip(this.name, {super.key, this.role});

  final String name;
  final String? role;

  @override
  Widget build(BuildContext context) {
    final color = personColor(name);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (role != null) ...[Text('$role ', style: TextStyle(color: muted)), const SizedBox(width: 4)],
        Container(
          padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
          decoration: ShapeDecoration(
            color: color.withValues(alpha: 0.85),
            shape: StadiumBorder(side: BorderSide(color: color)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SvgIcon('person', size: 15, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                name,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Prominent one-line info such as dates: icon + bold value (+ muted label).
class InfoLine extends StatelessWidget {
  const InfoLine({super.key, required this.items, this.icon = 'calendar'});

  final List<(String label, String value)> items;
  final String icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = items.where((e) => e.$2.isNotEmpty).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        SvgIcon(icon, size: 18, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            spacing: 18,
            runSpacing: 2,
            children: [
              for (final (label, value) in shown)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$label ',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      TextSpan(
                        text: value,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Version selector as a neutral, outlined block (deliberately not tag-coloured).
/// Shown only when a document has more than one version.
class VersionBlock extends StatelessWidget {
  const VersionBlock({super.key, required this.value, required this.versions, required this.onChanged});

  final int value;
  final List<DocVersion> versions;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cfg = AppConfig.instance;
    return Container(
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(cfg.get<double>('theme.radius', 12) * 0.66),
        border: Border.all(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
          width: cfg.get<double>('theme.line_width', 1),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          isDense: true,
          icon: const Padding(padding: EdgeInsets.only(left: 4), child: SvgIcon('chevron_down', size: 16)),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          items: [
            for (final v in versions)
              DropdownMenuItem(value: v.id, child: Text(v.version.isEmpty ? '#${v.id}' : v.version)),
          ],
          onChanged: (v) => v == null ? null : onChanged(v),
        ),
      ),
    );
  }
}
