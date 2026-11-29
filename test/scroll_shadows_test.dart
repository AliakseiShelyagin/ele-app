import 'package:ele_app/widgets/scroll_shadows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(double contentWidth) => MaterialApp(
  home: Center(
    child: SizedBox(
      width: 200,
      height: 50,
      child: HScrollShadows(child: SizedBox(width: contentWidth, height: 50)),
    ),
  ),
);

int _shadows(WidgetTester t) =>
    find.descendant(of: find.byType(HScrollShadows), matching: find.byType(Positioned)).evaluate().length;

void main() {
  testWidgets('no shadow when the content fits', (t) async {
    await t.pumpWidget(_wrap(150));
    await t.pump();
    expect(_shadows(t), 0);
  });

  testWidgets('shadows follow the hidden sides while scrolling', (t) async {
    await t.pumpWidget(_wrap(600));
    await t.pump();
    expect(_shadows(t), 1); // only the right side has hidden content
    await t.drag(find.byType(SingleChildScrollView), const Offset(-150, 0));
    await t.pumpAndSettle();
    expect(_shadows(t), 2);
    await t.drag(find.byType(SingleChildScrollView), const Offset(-1000, 0));
    await t.pumpAndSettle();
    expect(_shadows(t), 1); // at the end: only the left side
  });
}
