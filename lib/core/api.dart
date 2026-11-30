import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';
import 'server_url.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => status == 0 ? message : '$message ($status)';
}

/// HTTP client for the ele-toolkit server. The client always initiates; the server
/// never calls back. Authentication: HMAC challenge-response handshake -> bearer token.
class Api {
  Api({required String baseUrl, required this.clientKey, required this.clientId})
    : baseUrl = normalizeServerUrl(baseUrl);

  /// Always with a scheme: a bare domain gets https://, a local address / port http:// (see server_url.dart).
  String baseUrl;
  String clientKey;
  final String clientId;
  String? _token;
  Future<void>? _handshaking;
  final http.Client _http = http.Client();

  Duration get _timeout => Duration(seconds: AppConfig.instance.get<int>('request_timeout_s', 30));

  Uri uri(String path, [Map<String, String>? query]) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$base$path').replace(queryParameters: (query == null || query.isEmpty) ? null : query);
  }

  bool get hasToken => _token != null;

  void reset({String? newBaseUrl, String? newKey}) {
    if (newBaseUrl != null) baseUrl = normalizeServerUrl(newBaseUrl);
    if (newKey != null) clientKey = newKey;
    _token = null;
  }

  Future<void> handshake() {
    return _handshaking ??= _doHandshake().whenComplete(() => _handshaking = null);
  }

  Future<void> _doHandshake() async {
    if (clientKey.isEmpty) {
      throw ApiException(0, 'No client key configured (build with ELE_CLIENT_KEY or set it in Settings)');
    }
    final ch = await _send('GET', '/api/auth/challenge', auth: false);
    final nonce = (ch as Map<String, dynamic>)['nonce'] as String;
    final mac = Hmac(sha256, utf8.encode(clientKey)).convert(utf8.encode('$nonce:$clientId')).toString();
    final res = await _send(
      'POST',
      '/api/auth/handshake',
      body: {'client_id': clientId, 'nonce': nonce, 'mac': mac},
      auth: false,
    );
    _token = (res as Map<String, dynamic>)['token'] as String;
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
  }) async {
    final req = http.Request(method, uri(path, query));
    if (auth && _token != null) req.headers['Authorization'] = 'Bearer $_token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.StreamedResponse streamed;
    try {
      streamed = await _http.send(req).timeout(_timeout);
    } on TimeoutException {
      throw ApiException(0, 'Server did not answer in time');
    } catch (e) {
      throw ApiException(0, 'Cannot reach server: $e');
    }
    final resp = await http.Response.fromStream(streamed);
    return _decode(resp);
  }

  dynamic _decode(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes);
    dynamic data;
    try {
      data = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      data = text;
    }
    if (resp.statusCode >= 400) {
      final detail = data is Map && data['detail'] != null ? data['detail'].toString() : text;
      throw ApiException(resp.statusCode, detail);
    }
    return data;
  }

  /// Authenticated request; re-handshakes once if the session expired.
  Future<dynamic> call(String method, String path, {Map<String, String>? query, Object? body}) async {
    if (_token == null) await handshake();
    try {
      return await _send(method, path, query: query, body: body);
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
      _token = null;
      await handshake();
      return _send(method, path, query: query, body: body);
    }
  }

  Future<dynamic> multipart(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required Uint8List bytes,
  }) async {
    if (_token == null) await handshake();
    Future<dynamic> attempt() async {
      final req = http.MultipartRequest('POST', uri(path));
      req.headers['Authorization'] = 'Bearer $_token';
      req.fields.addAll(fields);
      req.files.add(http.MultipartFile.fromBytes(fileField, bytes, filename: filename));
      final timeout = Duration(seconds: AppConfig.instance.get<int>('upload_timeout_s', 180));
      try {
        final streamed = await _http.send(req).timeout(timeout);
        return _decode(await http.Response.fromStream(streamed));
      } on TimeoutException {
        throw ApiException(0, 'Upload timed out');
      } on ApiException {
        rethrow;
      } catch (e) {
        throw ApiException(0, 'Cannot reach server: $e');
      }
    }

    try {
      return await attempt();
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
      _token = null;
      await handshake();
      return attempt();
    }
  }

  // ---- typed endpoints ---------------------------------------------------------------
  Future<bool> health() async {
    final r = await _send('GET', '/api/health', auth: false);
    return r is Map && r['ok'] == true;
  }

  Future<List<String>> tools() async =>
      ((await call('GET', '/api/tools')) as List).map((t) => (t as Map)['id'].toString()).toList();

  Future<Map<String, dynamic>> ping() async => Map<String, dynamic>.from(await call('POST', '/api/auth/ping') as Map);

  /// The password never leaves the device: sha256 is applied here and only an HMAC proof
  /// over a fresh server nonce is sent (the server stores ELE_SUPERUSER_PASSWORD_HASH).
  Future<void> superuserLogin(String password) async {
    if (_token == null) await handshake();
    final ch = await _send('GET', '/api/auth/challenge', auth: false);
    final nonce = (ch as Map<String, dynamic>)['nonce'] as String;
    final hash = sha256.convert(utf8.encode(password)).toString();
    final proof = Hmac(sha256, utf8.encode(hash)).convert(utf8.encode('$nonce:$clientId')).toString();
    await call('POST', '/api/auth/superuser', body: {'nonce': nonce, 'proof': proof});
  }

  /// Raw bytes of an authenticated GET (original document files).
  Future<Uint8List> download(String path) async {
    if (_token == null) await handshake();
    Future<http.Response> get() => _http
        .get(uri(path), headers: {'Authorization': 'Bearer $_token'})
        .timeout(Duration(seconds: AppConfig.instance.get<int>('upload_timeout_s', 180)));
    var r = await get();
    if (r.statusCode == 401) {
      _token = null;
      await handshake();
      r = await get();
    }
    if (r.statusCode >= 400) _decode(r);
    return r.bodyBytes;
  }

  Future<void> superuserLogout() => call('POST', '/api/auth/superuser/logout');

  Future<List<Tag>> tags(String kind) async => ((await call('GET', '/api/tags', query: {'kind': kind})) as List)
      .map((t) => Tag.fromJson(t as Map<String, dynamic>))
      .toList();

  Future<Tag> createTag(String kind, String name) async =>
      Tag.fromJson(await call('POST', '/api/tags', body: {'kind': kind, 'name': name}) as Map<String, dynamic>);

  Future<void> renameTag(int id, String name) => call('PATCH', '/api/tags/$id', body: {'name': name});

  Future<void> deleteTag(int id) => call('DELETE', '/api/tags/$id');

  Future<List<DocTypeInfo>> docTypes() async => ((await call('GET', '/api/docs/types')) as List)
      .map((t) => DocTypeInfo.fromJson(t as Map<String, dynamic>))
      .toList();

  Future<List<DocSummary>> browse(
    String type, {
    String q = '',
    List<int> project = const [],
    List<int> pcb = const [],
    Map<String, List<String>> values = const {},
    String sort = 'date',
    String order = 'desc',
  }) async {
    final chosen = {
      for (final e in values.entries)
        if (e.value.isNotEmpty) e.key: e.value,
    };
    final res = await call(
      'GET',
      '/api/docs/$type',
      query: {
        if (q.isNotEmpty) 'q': q,
        if (project.isNotEmpty) 'project': project.join(','),
        if (pcb.isNotEmpty) 'pcb': pcb.join(','),
        if (chosen.isNotEmpty) 'values': jsonEncode(chosen),
        'sort': sort,
        'order': order,
      },
    );
    return (res as List).map((d) => DocSummary.fromJson(d as Map<String, dynamic>)).toList();
  }

  /// Options of a type's value filters (creator, supplier...): key -> [(value, count)].
  Future<Map<String, List<(String, int)>>> filterValues(String type) async {
    final res = await call('GET', '/api/docs/$type/filter-values') as Map<String, dynamic>;
    return res.map(
      (k, v) => MapEntry(k, [
        for (final o in v as List) ((o as Map)['value'].toString(), (o['count'] as num?)?.toInt() ?? 0),
      ]),
    );
  }

  Future<DocDetail> document(String type, int id) async =>
      DocDetail.fromJson(await call('GET', '/api/docs/$type/$id') as Map<String, dynamic>);

  Future<Map<String, dynamic>> upload(
    String type, {
    required String filename,
    required Uint8List bytes,
    required Map<String, List<String>> tags,
    String version = '',
    String description = '',
    String creator = '',
    String name = '',
  }) async {
    final r = await multipart(
      '/api/docs/$type',
      fields: {
        'tags': jsonEncode(tags),
        'version': version,
        'description': description,
        'creator': creator,
        'name': name,
      },
      fileField: 'file',
      filename: filename,
      bytes: bytes,
    );
    return Map<String, dynamic>.from(r as Map);
  }

  Future<DocDetail> updateDocument(
    String type,
    int id, {
    String? name,
    String? description,
    String? creator,
    Map<String, List<String>>? tags,
    Map<String, String>? meta,
  }) async {
    final r = await call(
      'PATCH',
      '/api/docs/$type/$id',
      body: {'name': ?name, 'description': ?description, 'creator': ?creator, 'tags': ?tags, 'meta': ?meta},
    );
    return DocDetail.fromJson(r as Map<String, dynamic>);
  }

  Future<void> deleteDocument(String type, int id) => call('DELETE', '/api/docs/$type/$id');

  Future<(int, List<ComponentCard>)> components({String q = '', int offset = 0, int limit = 50}) async {
    final r = await call(
      'GET',
      '/api/components',
      query: {if (q.isNotEmpty) 'q': q, 'offset': '$offset', 'limit': '$limit'},
    ) as Map<String, dynamic>;
    return (
      r['total'] as int,
      (r['items'] as List).map((c) => ComponentCard.fromJson(c as Map<String, dynamic>)).toList(),
    );
  }

  Future<ComponentFull> component(int id) async =>
      ComponentFull.fromJson(await call('GET', '/api/components/$id') as Map<String, dynamic>);

  /// Replaces the hand-assigned tags of the given kinds; returns the updated component.
  Future<ComponentFull> setComponentTags(int id, Map<String, List<String>> tags) async => ComponentFull.fromJson(
    await call('PUT', '/api/components/$id/tags', body: {'tags': tags}) as Map<String, dynamic>,
  );

  Future<void> reindex(int id) => call('POST', '/api/components/$id/reindex');

  /// Manual addition to the component index. Returns (id, created).
  Future<(int, bool)> addComponent({
    required String partNumber,
    String manufacturer = '',
    String description = '',
    String footprint = '',
  }) async {
    final r = await call(
      'POST',
      '/api/components',
      body: {
        'part_number': partNumber,
        'manufacturer': manufacturer,
        'description': description,
        'footprint': footprint,
      },
    ) as Map<String, dynamic>;
    return (r['id'] as int, r['created'] == true);
  }

  /// Parametric search: facets of one type (values valid with the other filters) and, with [items], the result.
  Future<ParametricResult> parametric({
    String type = '',
    Map<String, List<String>> selected = const {},
    Map<String, String> text = const {},
    bool items = false,
  }) async => ParametricResult.fromJson(
    await call(
      'POST',
      '/api/components/parametric',
      body: {'type': type, 'selected': selected, 'text': text, 'items': items},
    ) as Map<String, dynamic>,
  );

  /// Scanner live lookup: scanned strings -> part-number candidates (previews, details follow).
  Future<List<ComponentFull>> lookup(List<String> queries) async {
    final r = await call('POST', '/api/components/lookup', body: {'queries': queries}) as Map<String, dynamic>;
    return ((r['candidates'] as List?) ?? []).map((c) => ComponentFull.fromJson(c as Map<String, dynamic>)).toList();
  }

  Future<ComponentFull> lookupPreview(String previewId) async =>
      ComponentFull.fromJson(await call('GET', '/api/components/lookup/$previewId') as Map<String, dynamic>);

  /// "+": stores a preview in the component index. Returns the component id.
  Future<int> lookupAdd(String previewId) async =>
      ((await call('POST', '/api/components/lookup/$previewId/add')) as Map)['id'] as int;

  Future<Uint8List> documentFile(String type, int id) => download('/api/docs/$type/$id/file');

  Future<SearchResult> search(List<String> queries) async => SearchResult.fromJson(
    await call('POST', '/api/components/search', body: {'queries': queries}) as Map<String, dynamic>,
  );

  Future<DecodeResult> decode(Uint8List jpeg, {bool cropPortrait = false}) async {
    final r = await multipart(
      '/api/scanner/decode',
      fields: {'crop_portrait': cropPortrait ? 'true' : 'false'},
      fileField: 'image',
      filename: 'frame.jpg',
      bytes: jpeg,
    );
    return DecodeResult.fromJson(Map<String, dynamic>.from(r as Map));
  }

  // ---- super user ------------------------------------------------------------------------
  Future<Map<String, dynamic>> adminConfig() async =>
      Map<String, dynamic>.from(await call('GET', '/api/admin/config') as Map);

  Future<void> saveAdminConfig(Map<String, dynamic> cfg) => call('PUT', '/api/admin/config', body: cfg);

  Future<List<String>> adminLogs({int lines = 500}) async =>
      (((await call('GET', '/api/admin/logs', query: {'lines': '$lines'})) as Map)['lines'] as List)
          .map((e) => e.toString())
          .toList();

  Future<Map<String, dynamic>> adminJobs() async =>
      Map<String, dynamic>.from(await call('GET', '/api/admin/jobs') as Map);

  Future<Map<String, dynamic>> adminStatus() async =>
      Map<String, dynamic>.from(await call('GET', '/api/admin/status') as Map);

  Future<void> retryJob(int id) => call('POST', '/api/admin/jobs/$id/retry');
}
