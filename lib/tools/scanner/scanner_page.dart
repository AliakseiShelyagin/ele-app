import 'dart:async';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/file_select.dart';
import '../components/component_view.dart';
import 'scan_logic.dart';
import '../../widgets/shadow_card.dart';

enum _Mode { camera, text, drop }

/// TOOL 3 - component scanner. The camera scans continuously (no scan button); frames
/// are decoded on the server, the scan queue and the search loop live here.
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> with WidgetsBindingObserver {
  final cfg = AppConfig.instance;
  _Mode? _mode;
  CameraController? _cam;
  String? _camError;
  bool _loop = false;
  late final ScanQueue _queue = ScanQueue(cfg.get<int>('scanner.queue_max', 15));
  List<SearchHit> _lastHits = [];
  Timer? _idle;
  String _status = '';

  // result window
  bool _showResult = false;
  ComponentFull? _component;
  String? _badge;
  List<SearchHit> _choices = [];
  bool _resultLoading = false;
  final _sheet = DraggableScrollableController();

  // live lookup (plan 8): scanned codes that are not in the index become previews whose
  // details are filled in on the server in the background; "+" adds one to the index
  List<ComponentFull> _live = [];
  int? _liveSelected;
  bool _liveTried = false;
  int _liveSession = 0;
  Timer? _poll;
  bool _polling = false;

  // text search
  final _text = TextEditingController();
  Timer? _debounce;
  List<SearchHit> _textHits = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mode == null) {
      _mode = isWide(context) ? _Mode.drop : _Mode.camera;
      if (_mode == _Mode.camera) WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _loop = false;
    _idle?.cancel();
    _debounce?.cancel();
    _poll?.cancel();
    _cam?.dispose();
    _sheet.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_mode != _Mode.camera) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed && _cam == null) {
      _startCamera();
    }
  }

  // ---- camera ------------------------------------------------------------------------
  ResolutionPreset get _preset => ResolutionPreset.values.firstWhere(
    (p) => p.name == cfg.get('scanner.resolution', 'high'),
    orElse: () => ResolutionPreset.high,
  );

  Future<void> _startCamera() async {
    setState(() => _camError = null);
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'No camera found on this device');
      final cam = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final ctrl = CameraController(cam, _preset, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await ctrl.initialize();
      if (!mounted || _mode != _Mode.camera) {
        await ctrl.dispose();
        return;
      }
      setState(() => _cam = ctrl);
      if (!_showResult) _runLoop();
    } on CameraException catch (e) {
      if (mounted) setState(() => _camError = e.description ?? e.code);
    } catch (e) {
      if (mounted) setState(() => _camError = 'Camera not available: $e');
    }
  }

  Future<void> _stopCamera() async {
    _loop = false;
    final c = _cam;
    _cam = null;
    if (mounted) setState(() {});
    await c?.dispose();
  }

  Future<void> _runLoop() async {
    if (_loop) return;
    _loop = true;
    _queue.clear();
    _lastHits = [];
    final api = context.read<AppState>().api;
    final interval = Duration(milliseconds: cfg.get<int>('scanner.frame_interval_ms', 350));
    final crop = !isWide(context) && cfg.get<bool>('scanner.crop_portrait', true);
    setState(() => _status = 'Point the camera at a component label');
    while (_loop && mounted && _cam != null) {
      final started = DateTime.now();
      try {
        final shot = await _cam!.takePicture();
        final bytes = await shot.readAsBytes();
        if (!_loop || !mounted) break;
        await _onCandidates(await api.decode(bytes, cropPortrait: crop));
      } catch (e) {
        if (mounted) setState(() => _status = e.toString());
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final rest = interval - DateTime.now().difference(started);
      if (rest > Duration.zero) await Future<void>.delayed(rest);
    }
    _loop = false;
  }

  // ---- scan queue -> search --------------------------------------------------------------
  Future<void> _onCandidates(List<String> candidates, {bool single = false}) async {
    final added = _queue.addAll(candidates);
    if (added == 0 && !single) return;
    _idle?.cancel();
    _idle = Timer(Duration(milliseconds: cfg.get<int>('scanner.propose_after_idle_ms', 2500)), () {
      if (_loop && !_queue.isEmpty && !_showResult) _proposeBest();
    });
    final res = await context.read<AppState>().api.search(_queue.items);
    if (!mounted || (_showResult && !single)) return;
    if (res.exact != null) {
      _showComponent(res.exact!, null, fullOpen: true);
      return;
    }
    _lastHits = res.hits;
    if (res.exactIds.length > 1) {
      _showChoices(res.hits.where((h) => res.exactIds.contains(h.component.id)).toList());
      return;
    }
    setState(() => _status = 'Reading label... ${_queue.items.length}/${_queue.max} codes');
    if (_queue.isFull || single) _proposeBest();
  }

  /// Nothing exact in the index: look the scanned codes up first (once per scan),
  /// unless a hit is good enough to count as found (e.g. a distributor number).
  void _proposeBest() {
    final best = _lastHits.isEmpty ? 0.0 : _lastHits.map((h) => h.score).reduce((a, b) => a > b ? a : b);
    if (!_liveTried &&
        cfg.get<bool>('scanner.live_lookup', true) &&
        best < cfg.get<double>('scanner.found_min_score', 90)) {
      _liveLookup();
      return;
    }
    _proposeSimilar();
  }

  void _proposeSimilar() {
    final p = propose(_lastHits);
    if (p == null) {
      setState(() => _status = _queue.isEmpty ? '' : 'No matching component for: ${_queue.items.join(', ')}');
      if (_queue.isFull) {
        _queue.clear(); // start over instead of stalling
        _liveTried = false;
      }
      return;
    }
    if (p.isMultiple) {
      _showChoices(p.choices);
    } else {
      _openHit(p.best!, badge: 'similar', fullOpen: false);
    }
  }

  // ---- live lookup -------------------------------------------------------------------------
  Future<void> _liveLookup() async {
    _liveTried = true;
    _idle?.cancel();
    setState(() => _status = 'Not in the index - checking the codes...');
    var found = <ComponentFull>[];
    try {
      found = await context.read<AppState>().api.lookup([..._queue.items]);
    } catch (e) {
      if (mounted) setState(() => _status = e.toString());
    }
    if (!mounted || _showResult) return;
    if (found.isEmpty) {
      _proposeSimilar();
      return;
    }
    if (found.length == 1 && found.first.card.inIndex) {
      _openComponentId(found.first.card.id, badge: 'similar', fullOpen: true);
      return;
    }
    _loop = false;
    setState(() {
      _live = found;
      _liveSelected = found.length == 1 ? 0 : null; // only one: open the component itself
      _liveSession++;
      _component = null;
      _choices = [];
      _showResult = true;
      _resultLoading = false;
      _fullOpen = found.length == 1;
      _status = '';
    });
    _poll?.cancel();
    _poll = Timer.periodic(Duration(milliseconds: cfg.get<int>('scanner.preview_poll_ms', 1000)), (_) => _pollLive());
  }

  /// Fills in the details of previews that are still being looked up.
  Future<void> _pollLive() async {
    if (_polling) return;
    final pending = [
      for (var i = 0; i < _live.length; i++)
        if (_live[i].card.isPreview && _live[i].card.isIndexing) i,
    ];
    if (pending.isEmpty) {
      _poll?.cancel();
      return;
    }
    _polling = true;
    final session = _liveSession;
    try {
      final api = context.read<AppState>().api;
      for (final i in pending) {
        final fresh = await api.lookupPreview(_live[i].card.previewId);
        if (!mounted || session != _liveSession || i >= _live.length) return;
        if (_live[i].card.isPreview) setState(() => _live[i] = fresh); // not if "+" was pressed meanwhile
      }
    } catch (_) {
      _poll?.cancel(); // expired or offline: keep what we have
    } finally {
      _polling = false;
    }
  }

  Future<void> _addLive(int i) async {
    final c = _live[i];
    final session = _liveSession;
    try {
      final api = context.read<AppState>().api;
      final real = await api.component(await api.lookupAdd(c.card.previewId));
      if (!mounted || session != _liveSession) return;
      setState(() => _live[i] = real);
      showInfo(context, '${real.card.partNumber} added to the index');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- result window ---------------------------------------------------------------------
  void _showComponent(ComponentFull c, String? badge, {required bool fullOpen}) {
    _loop = false;
    _idle?.cancel();
    _poll?.cancel();
    setState(() {
      _live = [];
      _liveSelected = null;
      _component = c;
      _badge = badge;
      _choices = [];
      _showResult = true;
      _resultLoading = false;
    });
    if (_sheet.isAttached) {
      _sheet.animateTo(
        fullOpen ? 1.0 : cfg.get<double>('scanner.sheet_peek_fraction', 0.35),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    _fullOpen = fullOpen;
  }

  bool _fullOpen = true;

  void _showChoices(List<SearchHit> hits) {
    _loop = false;
    _idle?.cancel();
    setState(() {
      _component = null;
      _live = [];
      _liveSelected = null;
      _choices = hits;
      _showResult = true;
      _fullOpen = false;
    });
  }

  Future<void> _openHit(SearchHit h, {String? badge, bool fullOpen = true}) =>
      _openComponentId(h.component.id, badge: badge ?? (h.score >= 95 ? null : 'similar'), fullOpen: fullOpen);

  Future<void> _openComponentId(int id, {String? badge, bool fullOpen = true}) async {
    _loop = false;
    setState(() {
      _showResult = true;
      _resultLoading = true;
    });
    try {
      final c = await context.read<AppState>().api.component(id);
      if (mounted) _showComponent(c, badge, fullOpen: fullOpen);
    } catch (e) {
      if (mounted) {
        setState(() => _resultLoading = false);
        showError(context, e);
      }
    }
  }

  void _closeResult() {
    if (!_showResult) return;
    _poll?.cancel();
    setState(() {
      _showResult = false;
      _component = null;
      _choices = [];
      _live = [];
      _liveSelected = null;
      _liveTried = false;
      _liveSession++;
      _queue.clear();
      _lastHits = [];
    });
    if (_mode == _Mode.camera && _cam != null) _runLoop();
  }

  // ---- modes -------------------------------------------------------------------------------
  Future<void> _setMode(_Mode m) async {
    if (m == _mode) return;
    if (_mode == _Mode.camera) await _stopCamera();
    setState(() {
      _mode = m;
      _status = '';
    });
    if (m == _Mode.camera) await _startCamera();
  }

  void _onText(String value) {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: cfg.get<int>('scanner.search_debounce_ms', 250)), () async {
      final q = value.trim();
      if (q.isEmpty) {
        setState(() => _textHits = []);
        return;
      }
      try {
        final res = await context.read<AppState>().api.search([q]);
        if (!mounted || _text.text.trim() != q) return;
        setState(() => _textHits = res.hits);
        if (res.exact != null) _showComponent(res.exact!, null, fullOpen: true);
      } catch (e) {
        if (mounted) setState(() => _status = e.toString());
      }
    });
  }

  Future<void> _decodeFile(PickedFile f) async {
    setState(() => _status = 'Decoding ${f.name}...');
    try {
      final cands = await context.read<AppState>().api.decode(f.bytes);
      _queue.clear();
      _liveTried = false;
      if (cands.isEmpty) {
        setState(() => _status = 'No barcode found in ${f.name}');
        return;
      }
      _closeResult();
      await _onCandidates(cands, single: true);
    } catch (e) {
      if (mounted) setState(() => _status = e.toString());
    }
  }

  // ---- build -------------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(appBar: appBar(context, 'Component scanner'), body: wide ? _wideLayout() : _mobileLayout());
  }

  static final _bigButton = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(200, 56)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 28, vertical: 16)),
    textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
  );

  Widget _searchToggle() => Material(
    color: Theme.of(context).colorScheme.primary,
    shape: const CircleBorder(),
    elevation: 3,
    child: IconButton(
      iconSize: 26,
      padding: const EdgeInsets.all(12),
      tooltip: _mode == _Mode.text ? 'Back to camera' : 'Search by text',
      icon: SvgIcon(_mode == _Mode.text ? 'camera' : 'search', color: Theme.of(context).colorScheme.onPrimary),
      onPressed: () => _setMode(_mode == _Mode.text ? (isWide(context) ? _Mode.drop : _Mode.camera) : _Mode.text),
    ),
  );

  Widget _cameraView() {
    if (_camError != null) return MessageView(_camError!, icon: 'camera', onRetry: _startCamera);
    final c = _cam;
    if (c == null || !c.value.isInitialized) return const Center(child: CircularProgressIndicator());
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait && !isWide(context);
    final ar = c.value.aspectRatio; // sensor: width / height (landscape)
    final previewSize = portrait ? Size(1000, 1000 * ar) : Size(1000, 1000 / ar);
    final preview = ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(width: previewSize.width, height: previewSize.height, child: CameraPreview(c)),
      ),
    );
    return portrait
        ? Center(
            child: AspectRatio(aspectRatio: 3 / 4, child: preview),
          )
        : preview;
  }

  Widget _statusLine() => _status.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            _status,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        );

  Widget _textSearch({required bool inline}) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 64, 8),
          child: TextField(
            controller: _text,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Part number or supplier number',
              prefixIcon: Padding(padding: EdgeInsets.all(10), child: SvgIcon('search', size: 18)),
            ),
            onChanged: _onText,
          ),
        ),
        Expanded(
          child: _textHits.isEmpty
              ? MessageView(_text.text.isEmpty ? 'Type to search the component index' : 'Nothing found', icon: 'search')
              : _hitList(_textHits),
        ),
      ],
    );
  }

  Widget _hitList(List<SearchHit> hits, {ScrollController? controller, Widget? header}) {
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        ?header,
        for (final h in hits)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ShadowCard(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openHit(h),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: ComponentHeader(h.component, dense: true, badge: '${h.score.round()} · ${h.match}'),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // mobile: camera / text search, result in a sliding sheet
  Widget _mobileLayout() {
    final peek = cfg.get<double>('scanner.sheet_peek_fraction', 0.35);
    final minSize = cfg.get<double>('scanner.sheet_min_fraction', 0.12);
    return Stack(
      children: [
        Positioned.fill(
          child: _mode == _Mode.text
              ? _textSearch(inline: true)
              : Column(
                  children: [
                    Expanded(child: _cameraView()),
                    _statusLine(),
                  ],
                ),
        ),
        Positioned(top: 12, right: 12, child: _searchToggle()),
        if (_showResult)
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (n) {
              if (n.extent <= minSize + 0.01) _closeResult();
              return false;
            },
            child: DraggableScrollableSheet(
              key: ValueKey<Object>(
                _component?.card.id ?? (_live.isNotEmpty ? 'live-$_liveSession-$_liveSelected' : -_choices.length),
              ),
              controller: _sheet,
              initialChildSize: _fullOpen ? 1.0 : peek,
              minChildSize: minSize,
              maxChildSize: 1.0,
              snap: true,
              snapSizes: [peek],
              builder: (ctx, scroll) => Material(
                elevation: 3,
                color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                shape: Theme.of(ctx).bottomSheetTheme.shape,
                clipBehavior: Clip.antiAlias,
                child: _resultContent(scroll, sheet: true),
              ),
            ),
          ),
      ],
    );
  }

  Widget _sheetHandle({required bool sheet, VoidCallback? onBack}) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: sheet && _sheet.isAttached
          ? () => _sheet.animateTo(1.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut)
          : null,
      child: Column(
        children: [
          if (sheet)
            Container(
              margin: const EdgeInsets.only(top: 8, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(2)),
            ),
          Row(
            children: [
              if (onBack != null)
                IconButton(tooltip: 'Back to the list', icon: const SvgIcon('back'), onPressed: onBack),
              const Spacer(),
              IconButton(tooltip: 'Close', icon: const SvgIcon('close'), onPressed: _closeResult),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resultContent(ScrollController? scroll, {required bool sheet}) {
    if (_resultLoading) {
      return ListView(
        controller: scroll,
        children: [
          _sheetHandle(sheet: sheet),
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }
    if (_live.isNotEmpty) {
      final sel = _liveSelected;
      if (sel != null && sel < _live.length) {
        final c = _live[sel];
        return ComponentDetails(
          c,
          controller: scroll,
          badge: c.card.isPreview ? 'not in index' : null,
          header: _sheetHandle(
            sheet: sheet,
            onBack: _live.length > 1 ? () => setState(() => _liveSelected = null) : null,
          ),
          onAdd: c.card.isPreview ? () => _addLive(sel) : null,
        );
      }
      return _liveList(scroll, sheet: sheet);
    }
    if (_choices.isNotEmpty) {
      return _hitList(
        _choices,
        controller: scroll,
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sheetHandle(sheet: sheet),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Several components match equally well - choose one',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
      );
    }
    if (_component != null) {
      return ComponentDetails(
        _component!,
        controller: scroll,
        badge: _badge,
        header: _sheetHandle(sheet: sheet),
      );
    }
    return const MessageView('Scan a label, drop an image or search by text', icon: 'scanner');
  }

  /// Components found by the live lookup ("+" adds a preview), then similar ones from the index.
  Widget _liveList(ScrollController? scroll, {required bool sheet}) {
    final title = Theme.of(context).textTheme.titleSmall;
    final similar = _lastHits.where((h) => !_live.any((l) => l.card.id == h.component.id)).toList();
    Widget card(ComponentCard c, {String? badge, Widget? trailing, required VoidCallback onTap}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ShadowCard(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: ComponentHeader(c, dense: true, badge: badge, trailing: trailing),
          ),
        ),
      ),
    );
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        _sheetHandle(sheet: sheet),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Found by the scan', style: title),
        ),
        for (var i = 0; i < _live.length; i++)
          card(
            _live[i].card,
            badge: _live[i].card.isPreview ? 'not in index' : 'in index',
            trailing: _live[i].card.isPreview ? AddToIndexButton(onPressed: () => _addLive(i)) : null,
            onTap: () => setState(() => _liveSelected = i),
          ),
        if (similar.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: Text('Similar in the index', style: title),
          ),
          for (final h in similar)
            card(h.component, badge: '${h.score.round()} · ${h.match}', onTap: () => _openHit(h)),
        ],
      ],
    );
  }

  // PC: left = input (drop zone / camera / text), right = component window. No sliding.
  Widget _wideLayout() {
    Widget left;
    switch (_mode) {
      case _Mode.camera:
        left = Column(
          children: [
            Expanded(child: _cameraView()),
            _statusLine(),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton(
                style: _bigButton,
                onPressed: () => _setMode(_Mode.drop),
                child: const Text('Stop camera'),
              ),
            ),
          ],
        );
      case _Mode.text:
        left = _textSearch(inline: false);
      default:
        left = FileDropArea(
          onFile: _decodeFile,
          extensions: const ['.jpg', '.jpeg', '.png', '.bmp', '.webp'],
          child: SizedBox.expand(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SvgIcon('scanner', size: 72, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 14),
                Text('Drop a photo of a component label here', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      style: _bigButton,
                      icon: SvgIcon('file', size: 24, color: Theme.of(context).colorScheme.onPrimary),
                      label: const Text('Select file'),
                      onPressed: () async {
                        final f = await pickFile(type: FileType.image);
                        if (f != null) await _decodeFile(f);
                      },
                    ),
                    OutlinedButton.icon(
                      style: _bigButton,
                      icon: const SvgIcon('camera', size: 24),
                      label: const Text('Use camera'),
                      onPressed: () => _setMode(_Mode.camera),
                    ),
                  ],
                ),
                _statusLine(),
              ],
            ),
          ),
        );
    }
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Stack(
            children: [
              Positioned.fill(child: left),
              Positioned(top: 12, right: 12, child: _searchToggle()),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 4,
          child: _showResult
              ? _resultContent(null, sheet: false)
              : const MessageView('Scan a label, drop an image or search by text', icon: 'scanner'),
        ),
      ],
    );
  }
}
