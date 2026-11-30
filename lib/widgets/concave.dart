import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/theme.dart';

/// "Concavity": the look of a block that must be recognisable on top of a card - a darker,
/// uncoloured fill, an outline and rounded edges (theme.*_concave in config.json).
/// For outlined text blocks, plain info blocks that need to read better, and icons / buttons
/// standing "in the air". Not for everything: used everywhere it would distract.
/// Text fields and segmented buttons get it from the theme (core/theme.dart).
({Color fill, Color outline}) concaveColors(BuildContext context) => concavePalette(Theme.of(context).brightness);

double concaveRadius() => AppConfig.instance.get<double>('theme.radius', 12) * 0.66;

BoxDecoration concaveDecoration(BuildContext context, {Color? outline, double? radius}) {
  final c = concaveColors(context);
  return BoxDecoration(
    color: c.fill,
    borderRadius: BorderRadius.circular(radius ?? concaveRadius()),
    border: Border.all(color: outline ?? c.outline, width: AppConfig.instance.get<double>('theme.line_width', 1)),
  );
}

/// Button style of the concavity; [tint] colours the outline (e.g. red for delete).
ButtonStyle concaveButtonStyle(BuildContext context, {Color? tint}) {
  final c = concaveColors(context);
  return ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(c.fill),
    side: WidgetStatePropertyAll(
      BorderSide(
        color: tint?.withValues(alpha: 0.55) ?? c.outline,
        width: AppConfig.instance.get<double>('theme.line_width', 1),
      ),
    ),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(concaveRadius()))),
  );
}

/// Icon button in the concavity style, e.g. the search / filter / sort actions of an app bar.
/// [selected] (a panel it opens is shown) tints it with the primary colour; [color] tints icon and outline.
class ConcaveIconButton extends StatelessWidget {
  const ConcaveIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.selected = false,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = color ?? (selected ? scheme.primary : null);
    var style = concaveButtonStyle(context, tint: tint);
    if (selected) style = style.copyWith(backgroundColor: WidgetStatePropertyAll(scheme.primaryContainer));
    return IconButton(tooltip: tooltip, style: style, onPressed: onPressed, icon: icon);
  }
}

/// A block in the concavity style.
class Concave extends StatelessWidget {
  const Concave({super.key, required this.child, this.padding = const EdgeInsets.all(10), this.clip = Clip.none});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Clip clip;

  @override
  Widget build(BuildContext context) =>
      Container(decoration: concaveDecoration(context), padding: padding, clipBehavior: clip, child: child);
}
