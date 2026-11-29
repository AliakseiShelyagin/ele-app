import 'package:material_ui/material_ui.dart';

/// Horizontal scroll view with an inner shadow on each side where content is hidden, so a
/// wide table (or a long tag row) visibly continues on a phone. No shadow when it all fits.
class HScrollShadows extends StatefulWidget {
  const HScrollShadows({super.key, required this.child, this.padding, this.shadowWidth = 16});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double shadowWidth;

  @override
  State<HScrollShadows> createState() => _HScrollShadowsState();
}

class _HScrollShadowsState extends State<HScrollShadows> {
  final _ctrl = ScrollController();
  bool _start = false;
  bool _end = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(covariant HScrollShadows old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _check() {
    if (mounted && _ctrl.hasClients && _ctrl.position.hasContentDimensions) _update(_ctrl.position);
  }

  void _update(ScrollMetrics m) {
    final start = m.pixels > m.minScrollExtent + 0.5;
    final end = m.pixels < m.maxScrollExtent - 0.5;
    if (start != _start || end != _end) {
      setState(() {
        _start = start;
        _end = end;
      });
    }
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth == 0) _update(n.metrics);
    return false;
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0) _update(n.metrics);
    return false;
  }

  Widget _shadow(bool start) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = Theme.of(context).shadowColor.withValues(alpha: dark ? 0.55 : 0.2);
    return Positioned(
      top: 0,
      bottom: 0,
      left: start ? 0 : null,
      right: start ? null : 0,
      width: widget.shadowWidth,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: start ? Alignment.centerLeft : Alignment.centerRight,
              end: start ? Alignment.centerRight : Alignment.centerLeft,
              colors: [c, c.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            SingleChildScrollView(
              controller: _ctrl,
              scrollDirection: Axis.horizontal,
              padding: widget.padding,
              child: widget.child,
            ),
            if (_start) _shadow(true),
            if (_end) _shadow(false),
          ],
        ),
      ),
    );
  }
}
