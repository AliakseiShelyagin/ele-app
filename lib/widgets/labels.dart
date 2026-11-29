import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'common.dart';

/// Stable colour for a name from a config palette: the same name always gets the same colour.
Color _paletteColor(String key, String name) {
  final palette = AppConfig.instance.get<List<dynamic>>(key, const ['#1E88E5']);
  if (palette.isEmpty) return const Color(0xFF607D8B);
  var h = 0x811c9dc5; // FNV-1a, stable across platforms and runs
  for (final unit in name.trim().toLowerCase().codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hexColor(palette[h % palette.length].toString());
}

/// Colour of one tag, by its name (theme.tag_palette): tags of the same kind are told apart.
/// The palette is small, so two tags may share a colour.
Color tagColor(String name) => _paletteColor('theme.tag_palette', name);

/// Stable colour per person name.
Color personColor(String name) => _paletteColor('theme.person_colors', name);

/// Tinted, fully rounded tag label, coloured by the tag name. Optional delete cross, tap,
/// trailing link icon, and a selected state (filled, with a check mark) for filters.
class TagLabel extends StatelessWidget {
  const TagLabel(
    this.text, {
    super.key,
    required this.kind,
    this.onTap,
    this.onDelete,
    this.link = false,
    this.selected = false,
  });

  final String text;
  final String kind; // project / pcb / purchase: what the tag is (the colour comes from the name)
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final bool link;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tagColor(text);
    final fg = selected ? Colors.white : Color.lerp(base, dark ? Colors.white : Colors.black, 0.3)!;
    final radius = AppConfig.instance.get<double>('theme.chip_radius', 20);
    return Material(
      color: selected ? base.withValues(alpha: 0.9) : base.withValues(alpha: dark ? 0.24 : 0.13),
      shape: StadiumBorder(side: BorderSide(color: selected ? base : base.withValues(alpha: 0.45))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, 4, onDelete == null ? 10 : 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[SvgIcon('check', size: 13, color: fg), const SizedBox(width: 4)],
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
