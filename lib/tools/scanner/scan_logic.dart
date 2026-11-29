import '../../core/models.dart';

/// Queue of unique scanned strings for one scan session (plan 5).
///
/// - strings already in the queue are ignored (no queue pollution)
/// - when the queue is full nothing more is added and scanning stops (no rescans);
///   the best result found so far is proposed to the user.
class ScanQueue {
  ScanQueue(this.max);

  final int max;
  final List<String> _items = [];

  List<String> get items => List.unmodifiable(_items);
  bool get isFull => _items.length >= max;
  bool get isEmpty => _items.isEmpty;

  /// Adds new strings; returns how many were really new.
  int addAll(Iterable<String> values) {
    var added = 0;
    for (final raw in values) {
      final v = raw.trim();
      if (v.isEmpty || isFull) continue;
      if (_items.any((x) => x.toUpperCase() == v.toUpperCase())) continue;
      _items.add(v);
      added++;
    }
    return added;
  }

  /// Removes the given strings (case-insensitive), e.g. the codes a result was found with.
  void removeAll(Iterable<String> values) {
    final drop = {for (final v in values) v.trim().toUpperCase()};
    _items.removeWhere((x) => drop.contains(x.toUpperCase()));
  }

  void clear() => _items.clear();
}

/// One component found by a scan (plan 10): from the index, a live-lookup preview, or only a card
/// (a similar / ambiguous hit whose details are loaded when it is opened).
class Found {
  Found(ComponentFull c, {this.badge}) : full = c, card = c.card;
  Found.card(this.card, {this.badge});

  ComponentFull? full;
  ComponentCard card;
  final String? badge;

  void set(ComponentFull c) {
    full = c;
    card = c.card;
  }

  /// The same component: the same index id, or the same part number (a preview, or a preview that
  /// was added to the index meanwhile).
  bool sameAs(ComponentCard other) {
    if (card.id > 0 && card.id == other.id) return true;
    final a = card.partNumber.trim().toUpperCase();
    return a.isNotEmpty && a == other.partNumber.trim().toUpperCase();
  }
}

/// Appends the entries of [add] that are not in [list] yet; returns how many were new.
int mergeFound(List<Found> list, Iterable<Found> add) {
  var n = 0;
  for (final f in add) {
    if (list.any((x) => x.sameAs(f.card))) continue;
    list.add(f);
    n++;
  }
  return n;
}

/// What to show when no exact match was found.
class Proposal {
  Proposal.single(SearchHit this.best) : choices = const [];
  Proposal.multiple(this.choices) : best = null;

  final SearchHit? best;
  final List<SearchHit> choices;

  bool get isMultiple => choices.isNotEmpty;
}

/// Priority of a scanned string (plan 8): the longer string first, strings without letters last.
/// Smaller is better.
(int, int) scanPriority(String s) => (RegExp('[A-Za-z]').hasMatch(s) ? 0 : 1, -s.length);

int compareScanPriority(String a, String b) {
  final (la, na) = scanPriority(a);
  final (lb, nb) = scanPriority(b);
  return la != lb ? la.compareTo(lb) : na.compareTo(nb);
}

/// Highest score wins ("similar"). A tie at the top is decided by the scan priority of the
/// strings that produced the hits; a tie that remains shows the list to choose from.
Proposal? propose(List<SearchHit> hits) {
  if (hits.isEmpty) return null;
  final top = hits.map((h) => h.score).reduce((a, b) => a > b ? a : b);
  final best = hits.where((h) => (h.score - top).abs() < 1e-6).toList()
    ..sort((a, b) => compareScanPriority(a.query, b.query));
  final first = best.where((h) => compareScanPriority(h.query, best.first.query) == 0).toList();
  return first.length == 1 ? Proposal.single(first.first) : Proposal.multiple(first);
}
