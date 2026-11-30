import 'package:material_ui/material_ui.dart';

/// Scroll view with an inner shadow on each side where content is hidden, so a wide table on a
/// phone (horizontal) or a long list (vertical) visibly continues. No shadow when it all fits.
class ScrollShadows extends StatefulWidget {
  const ScrollShadows({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.padding,
    this.shadowWidth = 16,
    this.scrollbar = false,
  });

  final Widget child;
  final Axis axis;
  final EdgeInsetsGeometry? padding;
  final double shadowWidth;
  final bool scrollbar; // an always visible scrollbar too (leave room for it in [padding])

  @override
  State<ScrollShadows> createState() => _ScrollShadowsState();
}

class _ScrollShadowsState extends State<ScrollShadows> {
  final _ctrl = ScrollController();
  bool _start = false;
  bool _end = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(covariant ScrollShadows old) {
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
    final h = widget.axis == Axis.horizontal;
    final (from, to) = h
        ? (start ? (Alignment.centerLeft, Alignment.centerRight) : (Alignment.centerRight, Alignment.centerLeft))
        : (start ? (Alignment.topCenter, Alignment.bottomCenter) : (Alignment.bottomCenter, Alignment.topCenter));
    return Positioned(
      top: h || start ? 0 : null,
      bottom: h || !start ? 0 : null,
      left: !h || start ? 0 : null,
      right: !h || !start ? 0 : null,
      width: h ? widget.shadowWidth : null,
      height: h ? null : widget.shadowWidth,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: from,
              end: to,
              colors: [c, c.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _scrollView() => SingleChildScrollView(
    controller: _ctrl,
    scrollDirection: widget.axis,
    padding: widget.padding,
    child: widget.child,
  );

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            if (widget.scrollbar)
              Scrollbar(controller: _ctrl, thumbVisibility: true, child: _scrollView())
            else
              _scrollView(),
            if (_start) _shadow(true),
            if (_end) _shadow(false),
          ],
        ),
      ),
    );
  }
}
