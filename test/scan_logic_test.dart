import 'package:ele_app/core/models.dart';
import 'package:ele_app/tools/scanner/scan_logic.dart';
import 'package:flutter_test/flutter_test.dart';

SearchHit hit(int id, double score, [String query = '']) => SearchHit(
  ComponentCard(
    id: id,
    partNumber: 'P$id',
    manufacturer: '',
    partTypes: const [],
    summary: '',
    status: '',
    hasImage: false,
  ),
  score,
  '',
  query,
);

void main() {
  test('queue keeps unique strings and stops when full', () {
    final q = ScanQueue(3);
    expect(q.addAll(['ABC123', 'abc123', ' ABC123 ', 'X1Y2Z']), 2);
    expect(q.addAll(['QQQQQ', 'RRRRR']), 1);
    expect(q.isFull, isTrue);
    expect(q.items, ['ABC123', 'X1Y2Z', 'QQQQQ']);
    expect(q.addAll(['NEW12']), 0);
  });

  test('proposal: single best is "similar", ties give a list', () {
    expect(propose([]), isNull);
    final single = propose([hit(1, 70), hit(2, 50)])!;
    expect(single.isMultiple, isFalse);
    expect(single.best!.component.id, 1);
    final tie = propose([hit(1, 60), hit(2, 60), hit(3, 10)])!;
    expect(tie.isMultiple, isTrue);
    expect(tie.choices.map((h) => h.component.id), [1, 2]);
  });

  test('scan priority: longer string first, strings without letters last', () {
    final codes = ['12345678901', 'LM317', 'GRM155R71C104KA88D'];
    codes.sort(compareScanPriority);
    expect(codes, ['GRM155R71C104KA88D', 'LM317', '12345678901']);
    // a tie in score is decided by the string that produced the hit
    final p = propose([hit(1, 60, '12345678901'), hit(2, 60, 'GRM155R71C104KA88D'), hit(3, 60, 'LM317')])!;
    expect(p.isMultiple, isFalse);
    expect(p.best!.component.id, 2);
  });

  test('queue: codes a result was found with leave the queue', () {
    final q = ScanQueue(5)..addAll(['AAA111', 'BBB222', 'CCC333']);
    q.removeAll(['bbb222', 'AAA111']);
    expect(q.items, ['CCC333']);
  });

  ComponentCard card(int id, String pn, {String preview = ''}) => ComponentCard(
    id: id,
    partNumber: pn,
    manufacturer: '',
    partTypes: const [],
    summary: '',
    status: '',
    hasImage: false,
    previewId: preview,
    inIndex: preview.isEmpty,
  );

  test('found components: merged by index id or part number (plan 10)', () {
    final list = [Found.card(card(1, 'LM358DR'))];
    expect(mergeFound(list, [Found.card(card(1, 'LM358DR'))]), 0); // the same label read again
    expect(mergeFound(list, [Found.card(card(0, 'lm358dr', preview: 'p1'))]), 0); // its preview
    expect(mergeFound(list, [Found.card(card(0, 'NE555P', preview: 'p2')), Found.card(card(7, 'BC547'))]), 2);
    expect(list.map((f) => f.card.partNumber), ['LM358DR', 'NE555P', 'BC547']);
    // a preview added to the index meanwhile is still the same component
    expect(list[1].sameAs(card(9, 'NE555P')), isTrue);
    expect(list[1].sameAs(card(0, '')), isFalse);
  });
}
