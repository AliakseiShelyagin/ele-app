/// Plain data classes for the server's JSON.
library;

import 'dart:ui' show Offset;

String _s(dynamic v) => v == null ? '' : v.toString();

class Tag {
  Tag({required this.id, required this.kind, required this.name, this.usage = 0});

  factory Tag.fromJson(Map<String, dynamic> j) =>
      Tag(id: j['id'] as int, kind: _s(j['kind']), name: _s(j['name']), usage: (j['usage'] as int?) ?? 0);

  final int id;
  final String kind;
  final String name;
  final int usage;
}

class DocVersion {
  DocVersion(this.id, this.version, this.uploadedAt);

  factory DocVersion.fromJson(Map<String, dynamic> j) => DocVersion(
    j['id'] as int,
    _s(j['version']),
    DateTime.fromMillisecondsSinceEpoch(((j['uploaded_at'] as num) * 1000).round()),
  );

  final int id;
  final String version;
  final DateTime uploadedAt;
}

class MetaField {
  MetaField(this.key, this.label);

  final String key;
  final String label;
}

/// Manifest of one document database (bom, purchase, ...) as served by /api/docs/types.
class DocTypeInfo {
  DocTypeInfo({
    required this.typeId,
    required this.title,
    required this.extensions,
    required this.tagKinds,
    required this.requiredAnyTags,
    this.singleTags = const [],
    required this.versioned,
    required this.hasCreator,
    required this.metaFields,
    required this.columns,
    this.valueFilters = const [],
    this.defaultSort = 'date',
    this.serverSortsDates = false,
  });

  factory DocTypeInfo.fromJson(Map<String, dynamic> j) => DocTypeInfo(
    typeId: _s(j['type_id']),
    title: _s(j['title']),
    extensions: (j['extensions'] as List).map(_s).toList(),
    tagKinds: (j['tag_kinds'] as List).map(_s).toList(),
    requiredAnyTags: (j['required_any_tags'] as List).map(_s).toList(),
    singleTags: ((j['single_tags'] as List?) ?? const []).map(_s).toList(),
    versioned: j['versioned'] == true,
    hasCreator: j['has_creator'] == true,
    metaFields: (j['meta_fields'] as List).map((m) => MetaField(_s((m as Map)['key']), _s(m['label']))).toList(),
    columns: (j['columns'] as List).map(_s).toList(),
    valueFilters: ((j['value_filters'] as List?) ?? const [])
        .map((m) => MetaField(_s((m as Map)['key']), _s(m['label'])))
        .toList(),
    defaultSort: j['default_sort'] == null ? 'date' : _s(j['default_sort']),
    serverSortsDates: j.containsKey('default_sort'),
  );

  final String typeId;
  final String title;
  final List<String> extensions;
  final List<String> tagKinds;
  final List<String> requiredAnyTags;
  final List<String> singleTags;
  final bool versioned;
  final bool hasCreator;
  final List<MetaField> metaFields;
  final List<String> columns;
  final List<MetaField> valueFilters; // browse filters by a plain value (creator, supplier), besides the tags
  final String defaultSort;

  /// The server is new enough (v1.0.4) to sort by the document date and to send normalised dates;
  /// an older one silently sorts by the upload date instead.
  final bool serverSortsDates;
}

class DocSummary {
  DocSummary({
    required this.id,
    required this.docType,
    required this.name,
    required this.version,
    required this.description,
    required this.creator,
    required this.originalFilename,
    required this.uploadedAt,
    required this.meta,
    required this.tags,
    required this.versions,
    this.dates = const {},
  });

  factory DocSummary.fromJson(Map<String, dynamic> j) => DocSummary(
    id: j['id'] as int,
    docType: _s(j['doc_type']),
    name: _s(j['name']),
    version: _s(j['version']),
    description: _s(j['description']),
    creator: _s(j['creator']),
    originalFilename: _s(j['original_filename']),
    uploadedAt: DateTime.fromMillisecondsSinceEpoch(((j['uploaded_at'] as num) * 1000).round()),
    meta: ((j['meta'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), _s(v))),
    tags: ((j['tags'] as List?) ?? []).map((t) => Tag.fromJson(t as Map<String, dynamic>)).toList(),
    versions: ((j['versions'] as List?) ?? []).map((v) => DocVersion.fromJson(v as Map<String, dynamic>)).toList(),
    dates: ((j['dates'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), _s(v))),
  );

  final int id;
  final String docType;
  final String name;
  final String version;
  final String description;
  final String creator;
  final String originalFilename;
  final DateTime uploadedAt;
  final Map<String, String> meta;
  final List<Tag> tags;
  final List<DocVersion> versions;
  final Map<String, String> dates; // *_date meta fields as the server reads them, YYYY-MM-DD

  List<Tag> tagsOf(String kind) => tags.where((t) => t.kind == kind).toList();

  /// A date meta field for display: the server's YYYY-MM-DD when it could read it (so dates written
  /// in different ways line up), otherwise the text as on the document.
  String date(String key) => dates[key] ?? meta[key] ?? '';
}

class DocRow {
  DocRow(this.values, this.extra, this.componentId, this.componentSummary);

  factory DocRow.fromJson(Map<String, dynamic> j) => DocRow(
    j.map((k, v) => MapEntry(k, _s(v))),
    ((j['extra'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), _s(v))),
    j['component_id'] as int?,
    _s(j['component_summary']),
  );

  final Map<String, String> values;
  final Map<String, String> extra;
  final int? componentId;
  final String componentSummary;
}

class DocDetail {
  DocDetail(this.summary, this.rows);

  factory DocDetail.fromJson(Map<String, dynamic> j) => DocDetail(
    DocSummary.fromJson(j),
    ((j['rows'] as List?) ?? []).map((r) => DocRow.fromJson(r as Map<String, dynamic>)).toList(),
  );

  final DocSummary summary;
  final List<DocRow> rows;
}

class ComponentCard {
  ComponentCard({
    required this.id,
    required this.partNumber,
    required this.manufacturer,
    required this.partTypes,
    required this.summary,
    required this.status,
    this.icon = 'unknown',
    this.previewId = '',
    this.inIndex = true,
    this.query = '',
  });

  factory ComponentCard.fromJson(Map<String, dynamic> j) => ComponentCard(
    id: j['id'] as int,
    partNumber: _s(j['part_number']),
    manufacturer: _s(j['manufacturer']),
    partTypes: ((j['part_types'] as List?) ?? []).map(_s).toList(),
    summary: _s(j['summary']),
    status: _s(j['status']),
    icon: _s(j['icon']).isEmpty ? 'unknown' : _s(j['icon']),
    previewId: _s(j['preview_id']),
    inIndex: j['in_index'] != false,
    query: _s(j['query']),
  );

  final int id;
  final String partNumber;
  final String manufacturer;
  final List<String> partTypes;
  final String summary;
  final String status;
  final String icon; // type icon: assets/icons/comp_<icon>.svg
  // live scanner lookup: a preview that is not (yet) in the index has id 0 and a previewId
  final String previewId;
  final bool inIndex;
  final String query; // the scanned string it came from

  bool get isPreview => previewId.isNotEmpty && !inIndex;
  bool get isIndexing => status == 'pending' || status == 'indexing';
}

class PcbUsage {
  PcbUsage(this.tagId, this.name, this.versions);

  final int tagId;
  final String name;
  final List<Map<String, dynamic>> versions; // document_id, version, bom_name, quantity
}

class PurchaseUsage {
  PurchaseUsage(this.documentId, this.identifier, this.sender, this.date, this.quantity);

  final int documentId;
  final String identifier;
  final String sender;
  final String date;
  final String quantity;
}

Map<String, List<String>> _tagsByKind(dynamic tags) {
  final out = <String, List<String>>{};
  for (final t in (tags as List?) ?? const []) {
    out.putIfAbsent(_s((t as Map)['kind']), () => []).add(_s(t['name']));
  }
  return out;
}

class ComponentFull {
  ComponentFull({
    required this.card,
    required this.description,
    required this.params,
    required this.datasheetUrl,
    required this.sources,
    required this.aliases,
    required this.projects,
    required this.pcbs,
    required this.purchases,
    this.assignedTags = const {},
  });

  factory ComponentFull.fromJson(Map<String, dynamic> j) {
    final usage = (j['usage'] as Map<String, dynamic>?) ?? {};
    return ComponentFull(
      card: ComponentCard.fromJson(j),
      description: _s(j['description']),
      params: (j['params'] as Map<String, dynamic>?) ?? {},
      datasheetUrl: _s(j['datasheet_url']),
      sources: ((j['sources'] as List?) ?? []).map(_s).toList(),
      aliases: ((j['aliases'] as List?) ?? []).map((a) => Map<String, dynamic>.from(a as Map)).toList(),
      projects: ((usage['projects'] as List?) ?? []).map((t) => _s((t as Map)['name'])).toList(),
      pcbs: ((usage['pcbs'] as List?) ?? [])
          .map(
            (p) => PcbUsage(
              (p as Map)['id'] as int,
              _s(p['name']),
              ((p['versions'] as List?) ?? []).map((v) => Map<String, dynamic>.from(v as Map)).toList(),
            ),
          )
          .toList(),
      assignedTags: _tagsByKind(j['tags']),
      purchases: ((usage['purchases'] as List?) ?? [])
          .map(
            (p) => PurchaseUsage(
              (p as Map)['document_id'] as int,
              _s(p['identifier']),
              _s(p['sender']),
              _s(p['date']),
              _s(p['quantity']),
            ),
          )
          .toList(),
    );
  }

  final ComponentCard card;
  final String description;
  final Map<String, dynamic> params;
  final String datasheetUrl;
  final List<String> sources;
  final List<Map<String, dynamic>> aliases;
  final List<String> projects;
  final List<PcbUsage> pcbs;
  final List<PurchaseUsage> purchases;
  final Map<String, List<String>> assignedTags; // tags assigned by hand (kind -> names)
}

class SearchHit {
  SearchHit(this.component, this.score, this.match, this.query);

  factory SearchHit.fromJson(Map<String, dynamic> j) => SearchHit(
    ComponentCard.fromJson(j['component'] as Map<String, dynamic>),
    (j['score'] as num).toDouble(),
    _s(j['match']),
    _s(j['query']),
  );

  final ComponentCard component;
  final double score;
  final String match;
  final String query;
}

class SearchResult {
  SearchResult(this.exact, this.exactIds, this.hits);

  factory SearchResult.fromJson(Map<String, dynamic> j) => SearchResult(
    j['exact'] == null ? null : ComponentFull.fromJson(j['exact'] as Map<String, dynamic>),
    ((j['exact_ids'] as List?) ?? []).map((e) => e as int).toList(),
    ((j['results'] as List?) ?? []).map((r) => SearchHit.fromJson(r as Map<String, dynamic>)).toList(),
  );

  final ComponentFull? exact;
  final List<int> exactIds;
  final List<SearchHit> hits;
}

// ---- parametric search --------------------------------------------------------------------
class TypeCount {
  TypeCount(this.type, this.label, this.count);

  final String type;
  final String label;
  final int count;
}

class ParamValue {
  ParamValue(this.value, this.count);

  final String value;
  final int count;
}

class ParamFacet {
  ParamFacet({
    required this.key,
    required this.label,
    required this.values,
    required this.unavailable,
    required this.textOk,
  });

  factory ParamFacet.fromJson(Map<String, dynamic> j) => ParamFacet(
    key: _s(j['key']),
    label: _s(j['label']),
    values: ((j['values'] as List?) ?? [])
        .map((v) => ParamValue(_s((v as Map)['value']), (v['count'] as num?)?.toInt() ?? 0))
        .toList(),
    unavailable: ((j['unavailable'] as List?) ?? []).map(_s).toList(),
    textOk: j['text_ok'] != false,
  );

  final String key;
  final String label;
  final List<ParamValue> values; // only values that exist with the other filters applied
  final List<String> unavailable; // ticked values that no longer exist with the other filters
  final bool textOk;
}

class ParametricResult {
  ParametricResult({
    required this.types,
    required this.type,
    required this.params,
    required this.count,
    required this.consistent,
    required this.items,
  });

  factory ParametricResult.fromJson(Map<String, dynamic> j) => ParametricResult(
    types: ((j['types'] as List?) ?? [])
        .map((t) => TypeCount(_s((t as Map)['type']), _s(t['label']), (t['count'] as num?)?.toInt() ?? 0))
        .toList(),
    type: _s(j['type']),
    params: ((j['params'] as List?) ?? []).map((p) => ParamFacet.fromJson(p as Map<String, dynamic>)).toList(),
    count: (j['count'] as num?)?.toInt() ?? 0,
    consistent: j['consistent'] != false,
    items: ((j['items'] as List?) ?? []).map((c) => ComponentCard.fromJson(c as Map<String, dynamic>)).toList(),
  );

  final List<TypeCount> types;
  final String type;
  final List<ParamFacet> params;
  final int count;
  final bool consistent;
  final List<ComponentCard> items;
}

// ---- scanner ------------------------------------------------------------------------------
/// One frame decoded on the server: the useful strings, and where the codes are in the frame
/// (corner points normalised to 0..1) so they can be highlighted on the camera preview.
class DecodeResult {
  DecodeResult(this.candidates, this.boxes, this.frameAspect);

  factory DecodeResult.fromJson(Map<String, dynamic> j) {
    final size = ((j['size'] as List?) ?? const [1, 1]).map((v) => (v as num).toDouble()).toList();
    return DecodeResult(((j['candidates'] as List?) ?? []).map(_s).toList(), [
      for (final c in (j['codes'] as List?) ?? [])
        if ((c as Map)['points'] is List)
          [for (final p in c['points'] as List) Offset(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
    ], size.length == 2 && size[1] > 0 ? size[0] / size[1] : 1);
  }

  final List<String> candidates;
  final List<List<Offset>> boxes; // 4 corners per code, normalised
  final double frameAspect; // width / height of the decoded frame
}
