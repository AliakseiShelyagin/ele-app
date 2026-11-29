import 'package:material_ui/material_ui.dart';

import '../core/config.dart';

/// Material (2019) key + ambient shadows for an elevation level (0, 1, 2, 3, 4, 6, 8, 12, 16, 24).
/// Flutter's elevation shadows are hardly visible (above all on web), so cards and bars draw
/// these box shadows themselves. Dark mode multiplies their opacity, or they would vanish.
List<BoxShadow> elevationShadow(BuildContext context, [int? level]) {
  final cfg = AppConfig.instance;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final lvl = level ?? cfg.get<int>('theme.card_shadow_level', 2);
  final base = kElevationToShadow[lvl] ?? kElevationToShadow[2]!;
  final k = cfg.get<double>(dark ? 'theme.shadow_strength_dark' : 'theme.shadow_strength_light', dark ? 3.0 : 1.2);
  return [for (final s in base) s.copyWith(color: Colors.black.withValues(alpha: (s.color.a * k).clamp(0.0, 1.0)))];
}

/// Card with a clearly visible shadow, in the 2019 Google style: no outline, raised surface.
/// Use it instead of [Card] everywhere.
class ShadowCard extends StatelessWidget {
  const ShadowCard({super.key, required this.child, this.color, this.clipBehavior = Clip.none, this.level});

  final Widget child;
  final Color? color;
  final Clip clipBehavior;
  final int? level;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConfig.instance.get<double>('theme.radius', 12));
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: elevationShadow(context, level)),
      child: Card(color: color, clipBehavior: clipBehavior, child: child),
    );
  }
}
