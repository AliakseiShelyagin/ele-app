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

class _ScannerPageState extends State<ScannerPage> with WidgetsBindingObserver, TickerProviderStateMixin {
  final cfg = AppConfig.instance;
  _Mode? _mode;
  CameraController? _cam;
  String? _camError;
  bool _loop = false;
  late final ScanQueue _queue = ScanQueue(cfg.get<int>('scanner.queue_max', 15));
  List<SearchHit> _lastHits = [];
  Timer? _idle;
  String _status = '';

  // result window. Everything the scan found is one list (plan 10): one entry shows its details,
  // more show the list. On a phone the camera keeps scanning while the window is only partly open.
  bool _showResult = false;
  List<Found> _found = [];
  int? _selected;
  List<SearchHit> _choices = [];
  bool _resultLoading = false;
  final _sheet = DraggableScrollableController();
  bool _fullOpen = true;
  bool _sheetMax = false; // the sheet is maximized: scanning is paused
  bool _wide = false;
  int _session = 0; // a new result window; async results of an older one are dropped
  final Set<String> _seen = {}; // codes a result was already shown for (no re-lookups of the same label)

  // live lookup (plan 8): scanned codes that are not in the index become previews whose
  // details are filled in on the server in the background; "+" adds one to the index
  bool _liveTried = false;
  Timer? _poll;
  bool _polling = false;

  // detection feedback on the camera view: highlighted code areas + a white glow around the frame
  late final AnimationController _boxFx = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: cfg.get<int>('scanner.highlight_ms', 900)),
  );
  late final AnimationController _glowFx = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: cfg.get<int>('scanner.glow_ms', 700)),
  );
  List<List<Offset>> _boxes = [];
  double _frameAspect = 3 / 4;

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
      _wide = isWide(context);
      _mode = _wide ? _Mode.drop : _Mode.camera;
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
    _boxFx.dispose();
    _glowFx.dispose();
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

  /// Phone camera mode: a partly open result window does not stop the scanning.
  bool get _scanBehindResult => !_wide && _mode == _Mode.camera;

  /// The camera scans while a result window is open (partly): new components are collected.
  bool get _collecting => _showResult && _scanBehindResult && !_sheetMax;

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
      if (!_showResult || _collecting) _runLoop(keep: _showResult);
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

  /// [keep]: continue a scan behind an open result window (queue and found components stay).
  Future<void> _runLoop({bool keep = false}) async {
    if (_loop) return;
    _loop = true;
    if (!keep) {
      _queue.clear();
      _lastHits = [];
    }
    final api = context.read<AppState>().api;
    final interval = Duration(milliseconds: cfg.get<int>('scanner.frame_interval_ms', 350));
    final crop = !isWide(context) && cfg.get<bool>('scanner.crop_portrait', true);
    setState(
      () => _status = keep ? 'Still scanning - maximize the window to stop' : 'Point the camera at a component label',
    );
    while (_loop && mounted && _cam != null) {
      final started = DateTime.now();
      try {
        final shot = await _cam!.takePicture();
        final bytes = await shot.readAsBytes();
        if (!_loop || !mounted) break;
        final res = await api.decode(bytes, cropPortrait: crop);
        if (!_loop || !mounted) break;
        if (res.boxes.isNotEmpty) {
          setState(() {
            _boxes = res.boxes;
            _frameAspect = res.frameAspect;
          });
          _boxFx.forward(from: 0);
        }
        await _onCandidates(res.candidates);
      } catch (e) {
        if (mounted) setState(() => _status = e.toString());
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final rest = interval - DateTime.now().difference(started);
      if (rest > Duration.zero) await Future<void>.delayed(rest);
    }
    _loop = false;
  }

  /// The sheet was dragged: maximized pauses the scanning, partly open continues it.
  void _onSheetExtent(double extent) {
    final max = extent >= cfg.get<double>('scanner.sheet_max_fraction', 0.97);
    if (max == _sheetMax) return;
    _sheetMax = max;
    if (max) {
      _loop = false;
      _idle?.cancel();
    } else if (_showResult && _scanBehindResult && _cam != null) {
      _runLoop(keep: true);
    }
  }

  // ---- scan queue -> search --------------------------------------------------------------
  Future<void> _onCandidates(List<String> candidates, {bool single = false}) async {
    final fresh = candidates.where((c) => !_seen.contains(c.trim().toUpperCase()));
    final added = _queue.addAll(fresh);
    if (added == 0 && !single) return;
    if (added > 0 && _mode == _Mode.camera) _glowFx.forward(from: 0); // "new code read" feedback
    _idle?.cancel();
    _idle = Timer(Duration(milliseconds: cfg.get<int>('scanner.propose_after_idle_ms', 2500)), () {
      if (_loop && !_queue.isEmpty && (!_showResult || _collecting)) _proposeBest();
    });
    final codes = [..._queue.items];
    final session = _session;
    final res = await context.read<AppState>().api.search(codes);
    if (!mounted || session != _session || _resultLoading || (_showResult && !_collecting && !single)) return;
    if (res.exact != null) {
      _present([Found(res.exact!)], codes, fullOpen: true); // exact in the index: open fully
      return;
    }
    _lastHits = res.hits;
    if (res.exactIds.length > 1) {
      _showChoices(res.hits.where((h) => res.exactIds.contains(h.component.id)).toList(), codes);
      return;
    }
    if (!_showResult) setState(() => _status = 'Reading label... ${_queue.items.length}/${_queue.max} codes');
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
    final codes = [..._queue.items];
    final p = propose(_lastHits);
    if (p == null) {
      if (_collecting) {
        _consume(codes); // nothing for this label: do not look it up again while it stays in view
        return;
      }
      setState(() => _status = _queue.isEmpty ? '' : 'No matching component for: ${_queue.items.join(', ')}');
      if (_queue.isFull) {
        _queue.clear(); // start over instead of stalling
        _liveTried = false;
      }
      return;
    }
    if (p.isMultiple) {
      _showChoices(p.choices, codes);
    } else {
      _openHit(p.best!, badge: 'similar', fullOpen: false, codes: codes);
    }
  }

  /// A result was shown for these codes: they leave the queue and are not looked up again
  /// (the label usually stays in view while the window is partly open).
  void _consume(List<String> codes) {
    _seen.addAll(codes.map((c) => c.trim().toUpperCase()));
    _queue.removeAll(codes);
    _liveTried = false;
  }

  // ---- live lookup -------------------------------------------------------------------------
  Future<void> _liveLookup() async {
    _liveTried = true;
    _idle?.cancel();
    if (!_showResult) setState(() => _status = 'Not in the index - checking the codes...');
    final codes = [..._queue.items];
    final session = _session;
    var found = <ComponentFull>[];
    try {
      found = await context.read<AppState>().api.lookup(codes);
    } catch (e) {
      if (mounted) setState(() => _status = e.toString());
    }
    if (!mounted || session != _session || (_showResult && !_collecting)) return;
    if (_resultLoading) {
      _liveTried = false; // a chosen component is loading: try again with the next codes
      return;
    }
    if (found.isEmpty) {
      _proposeSimilar();
      return;
    }
    if (found.length == 1 && found.first.card.inIndex) {
      _openComponentId(found.first.card.id, badge: 'similar', fullOpen: !_showResult, codes: codes);
      return;
    }
    // not in the index (previews) or several: the window opens partly, the camera keeps scanning
    _present([for (final c in found) Found(c)], codes, fullOpen: false);
  }

  void _startPoll() {
    if (_poll?.isActive ?? false) return;
    _poll = Timer.periodic(Duration(milliseconds: cfg.get<int>('scanner.preview_poll_ms', 1000)), (_) => _pollLive());
  }

  /// Fills in the details of previews that are still being looked up.
  Future<void> _pollLive() async {
    if (_polling) return;
    final pending = [
      for (final f in _found)
        if (f.full != null && f.card.isPreview && f.card.isIndexing) f,
    ];
    if (pending.isEmpty) {
      _poll?.cancel();
      return;
    }
    _polling = true;
    final session = _session;
    try {
      final api = context.read<AppState>().api;
      for (final f in pending) {
        final fresh = await api.lookupPreview(f.card.previewId);
        if (!mounted || session != _session) return;
        if (f.card.isPreview) setState(() => f.set(fresh)); // not if "+" was pressed meanwhile
      }
    } catch (_) {
      _poll?.cancel(); // expired or offline: keep what we have
    } finally {
      _polling = false;
    }
  }

  Future<void> _addLive(Found f) async {
    final session = _session;
    try {
      final api = context.read<AppState>().api;
      final real = await api.component(await api.lookupAdd(f.card.previewId));
      if (!mounted || session != _session) return;
      setState(() => f.set(real));
      showInfo(context, '${real.card.partNumber} added to the index');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- result window ---------------------------------------------------------------------
  /// Shows what was found for [codes]. While the window is partly open and the camera still scans,
  /// new components are added and the window switches to the list of everything found.
  /// [replace]: the user chose this result (from a list): it replaces what is shown.
  void _present(List<Found> items, List<String> codes, {required bool fullOpen, bool replace = false}) {
    if (items.isEmpty) return;
    _idle?.cancel();
    _consume(codes);
    if (_collecting && !replace) {
      if (_choices.isNotEmpty) {
        // the ambiguous matches of the first label stay in the list as well
        _found = [for (final h in _choices) Found.card(h.component, badge: 'similar')];
        _choices = [];
      }
      if (mergeFound(_found, items) == 0) return;
      setState(() => _selected = _found.length == 1 ? 0 : null);
      _startPoll();
      return;
    }
    if (fullOpen || !_scanBehindResult) _loop = false;
    if (!_showResult) _session++;
    setState(() {
      _found = [...items];
      _selected = items.length == 1 ? 0 : null;
      _choices = [];
      _showResult = true;
      _resultLoading = false;
      _fullOpen = fullOpen;
      _sheetMax = fullOpen;
      if (!fullOpen && _scanBehindResult) _status = 'Still scanning - maximize the window to stop';
    });
    _animateSheet(fullOpen);
    _startPoll();
  }

  void _showComponent(ComponentFull c, String? badge, {required bool fullOpen}) =>
      _present([Found(c, badge: badge)], const [], fullOpen: fullOpen);

  void _animateSheet(bool full) {
    if (!_sheet.isAttached) return; // a new sheet starts at its initial size
    _sheet.animateTo(
      full ? 1.0 : cfg.get<double>('scanner.sheet_peek_fraction', 0.35),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void _showChoices(List<SearchHit> hits, List<String> codes) {
    if (_collecting) {
      _present([for (final h in hits) Found.card(h.component, badge: 'similar')], codes, fullOpen: false);
      return;
    }
    _idle?.cancel();
    _consume(codes);
    if (!_scanBehindResult) _loop = false;
    if (!_showResult) _session++;
    setState(() {
      _found = [];
      _selected = null;
      _choices = hits;
      _showResult = true;
      _fullOpen = false;
      _sheetMax = false;
      if (_scanBehindResult) _status = 'Still scanning - maximize the window to stop';
    });
    _animateSheet(false);
  }

  Future<void> _openHit(SearchHit h, {String? badge, bool fullOpen = true, List<String> codes = const []}) =>
      _openComponentId(
        h.component.id,
        badge: badge ?? (h.score >= 95 ? null : 'similar'),
        fullOpen: fullOpen,
        codes: codes,
      );

  Future<void> _openComponentId(int id, {String? badge, bool fullOpen = true, List<String> codes = const []}) async {
    final collect = _collecting && codes.isNotEmpty; // found by the scan behind the window: no loading view
    if (!collect) {
      if (fullOpen || !_scanBehindResult) _loop = false;
      if (!_showResult) _session++;
      setState(() {
        _showResult = true;
        _resultLoading = true;
      });
    }
    final session = _session;
    try {
      final c = await context.read<AppState>().api.component(id);
      if (mounted && session == _session) {
        if (!collect) _resultLoading = false;
        _present(
          [Found(c, badge: badge)],
          codes,
          fullOpen: fullOpen,
          replace: !collect,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _resultLoading = false);
        showError(context, e);
      }
    }
  }

  /// A card in the list of found components: load its details if needed and show them.
  Future<void> _selectFound(int i) async {
    final f = _found[i];
    if (f.full == null) {
      final session = _session;
      try {
        final c = await context.read<AppState>().api.component(f.card.id);
        if (!mounted || session != _session) return;
        f.set(c);
      } catch (e) {
        if (mounted) showError(context, e);
        return;
      }
    }
    setState(() => _selected = i);
  }

  void _closeResult() {
    if (!_showResult) return;
    _poll?.cancel();
    setState(() {
      _showResult = false;
      _found = [];
      _selected = null;
      _choices = [];
      _liveTried = false;
      _session++;
      _sheetMax = false;
      _seen.clear();
      _queue.clear();
      _lastHits = [];
    });
    if (_mode == _Mode.camera && _cam != null) {
      if (_loop) {
        setState(() => _status = 'Point the camera at a component label');
      } else {
        _runLoop();
      }
    }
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
      final cands = (await context.read<AppState>().api.decode(f.bytes)).candidates;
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
    _wide = wide;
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
    final withFx = Stack(
      fit: StackFit.expand,
      children: [
        preview,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: Listenable.merge([_boxFx, _glowFx]),
            builder: (context, _) => CustomPaint(
              painter: ScanFxPainter(
                boxes: _boxes,
                frameAspect: _frameAspect,
                boxT: _boxFx.isAnimating ? _boxFx.value : 1,
                glowT: _glowFx.isAnimating ? _glowFx.value : 1,
                accent: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      ],
    );
    return portrait
        ? Center(
            child: AspectRatio(aspectRatio: 3 / 4, child: withFx),
          )
        : withFx;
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
              if (n.extent <= minSize + 0.01) {
                _closeResult();
              } else {
                _onSheetExtent(n.extent);
              }
              return false;
            },
            child: TweenAnimationBuilder<double>(
              // a new result slides up quickly from the bottom edge
              key: ValueKey<int>(_session),
              tween: Tween(begin: 1, end: 0),
              duration: Duration(milliseconds: cfg.get<int>('scanner.sheet_slide_ms', 240)),
              curve: Curves.easeOutCubic,
              builder: (context, v, child) => FractionalTranslation(translation: Offset(0, v), child: child),
              child: DraggableScrollableSheet(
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
    if (_found.isNotEmpty) {
      final sel = _selected;
      if (sel != null && sel < _found.length && _found[sel].full != null) {
        final f = _found[sel];
        return ComponentDetails(
          f.full!,
          controller: scroll,
          badge: f.card.isPreview ? 'not in index' : f.badge,
          header: _sheetHandle(sheet: sheet, onBack: _found.length > 1 ? () => setState(() => _selected = null) : null),
          onAdd: f.card.isPreview ? () => _addLive(f) : null,
        );
      }
      return _foundList(scroll, sheet: sheet);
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
    return const MessageView('Scan a label, drop an image or search by text', icon: 'scanner');
  }

  /// Everything the scan found ("+" adds a preview to the index), then similar ones from the index.
  Widget _foundList(ScrollController? scroll, {required bool sheet}) {
    final title = Theme.of(context).textTheme.titleSmall;
    final similar = _lastHits.where((h) => !_found.any((f) => f.sameAs(h.component))).toList();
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
        for (var i = 0; i < _found.length; i++)
          card(
            _found[i].card,
            badge: _found[i].card.isPreview ? 'not in index' : (_found[i].badge ?? 'in index'),
            trailing: _found[i].card.isPreview ? AddToIndexButton(onPressed: () => _addLive(_found[i])) : null,
            onTap: () => _selectFound(i),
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

/// Detection feedback on the camera preview: the code areas found in the last frame (fading out)
/// and a white gradient glow around the frame when a new code was read. [boxes] are normalised to
/// the decoded frame, which is mapped onto the preview like BoxFit.cover.
class ScanFxPainter extends CustomPainter {
  ScanFxPainter({
    required this.boxes,
    required this.frameAspect,
    required this.boxT,
    required this.glowT,
    required this.accent,
  });

  final List<List<Offset>> boxes;
  final double frameAspect;
  final double boxT; // 0 = just detected, 1 = gone
  final double glowT;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (boxT < 1 && boxes.isNotEmpty) {
      final a = Curves.easeIn.transform(1 - boxT);
      final s = (size.width / frameAspect) > size.height ? size.width / frameAspect : size.height; // cover
      final w = s * frameAspect;
      final origin = Offset((size.width - w) / 2, (size.height - s) / 2);
      for (final box in boxes) {
        final path = Path()..addPolygon([for (final p in box) origin + Offset(p.dx * w, p.dy * s)], true);
        canvas.drawPath(path, Paint()..color = Colors.white.withValues(alpha: 0.28 * a));
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = accent.withValues(alpha: a),
        );
      }
    }
    if (glowT < 1) {
      final a = 1 - Curves.easeOut.transform(glowT);
      final rect = (Offset.zero & size).deflate(3);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(14));
      Shader gradient(double alpha) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: alpha),
          Colors.white.withValues(alpha: alpha * 0.15),
          Colors.white.withValues(alpha: alpha),
        ],
      ).createShader(rect);
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
          ..shader = gradient(0.6 * a),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..shader = gradient(a),
      );
    }
  }

  @override
  bool shouldRepaint(ScanFxPainter old) =>
      old.boxT != boxT || old.glowT != glowT || old.boxes != boxes || old.frameAspect != frameAspect;
}
