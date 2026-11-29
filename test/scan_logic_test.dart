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
}
