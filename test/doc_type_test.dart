import 'package:ele_app/core/config.dart';
import 'package:ele_app/core/models.dart';
import 'package:ele_app/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _manifest([Map<String, dynamic> extra = const {}]) => {
  'type_id': 'purchase',
  'title': 'Purchase lists',
  'extensions': ['.pdf'],
  'tag_kinds': ['project', 'pcb', 'purchase'],
  'required_any_tags': <String>[],
  'versioned': false,
  'has_creator': true,
  'meta_fields': [
    {'key': 'document_date', 'label': 'Document date'},
  ],
  'columns': ['part_number'],
  ...extra,
};

void main() {
  setUpAll(() => AppConfig.instance = AppConfig({}));

  test('value filters and the default sort come from the manifest', () {
    final t = DocTypeInfo.fromJson(
      _manifest({
        'value_filters': [
          {'key': 'creator', 'label': 'Person'},
          {'key': 'supplier', 'label': 'Supplier'},
        ],
        'default_sort': 'document_date',
      }),
    );
    expect(t.valueFilters.map((f) => f.key), ['creator', 'supplier']);
    expect(t.valueFilters.last.label, 'Supplier');
    expect(t.defaultSort, 'document_date');
    expect(t.serverSortsDates, isTrue);
  });

  test('an older server without them: no value filters, upload date sort', () {
    final t = DocTypeInfo.fromJson(_manifest());
    expect(t.valueFilters, isEmpty);
    expect(t.defaultSort, 'date');
    expect(t.serverSortsDates, isFalse);
  });

  test('a document date is shown as the server read it, else as written', () {
    DocSummary doc(Map<String, dynamic> extra) => DocSummary.fromJson({
      'id': 1,
      'doc_type': 'purchase',
      'name': 'x',
      'original_filename': 'x.pdf',
      'uploaded_at': 0,
      'meta': {'document_date': '27-MAR-26', 'order_date': 'soon'},
      ...extra,
    });
    final d = doc({
      'dates': {'document_date': '2026-03-27'},
    });
    expect(d.date('document_date'), '2026-03-27');
    expect(d.date('order_date'), 'soon');
    expect(d.date('delivery_date'), '');
    expect(doc({}).date('document_date'), '27-MAR-26'); // an older server
  });

  test('app info fills in the version', () {
    AppConfig.instance = AppConfig({'app_version': '1.2.3', 'app_info': 'ELE app\nv{version}'});
    expect(appInfo(), 'ELE app\nv1.2.3');
    AppConfig.instance = AppConfig({});
  });

  testWidgets('Reveal slides its child in and out', (t) async {
    Widget app(bool visible) => MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Reveal(visible: visible, child: const SizedBox(height: 100, child: Text('panel'))),
          ],
        ),
      ),
    );
    await t.pumpWidget(app(false));
    expect(find.text('panel'), findsNothing);
    await t.pumpWidget(app(true));
    await t.pump(const Duration(milliseconds: 50));
    final mid = t.getSize(find.byType(Reveal)).height;
    expect(mid, inExclusiveRange(0, 100)); // still opening
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(Reveal)).height, 100);
    await t.pumpWidget(app(false));
    await t.pumpAndSettle();
    expect(find.text('panel'), findsNothing);
  });
}
