import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../services/consensus.dart';
import '../services/image_prep.dart';
import '../services/scan_feedback.dart';
import '../widgets/odometer_view.dart';

/// A kameranézet eredménye: a teljes fotó és (ha keretből készült) a számsor helye.
class CaptureResult {
  final String path;
  final CropFraction? crop;

  /// Az élő olvasásban egyeztetett érték és óra (kézi fotónál null).
  final double? value;
  final int? meterId;
  const CaptureResult(this.path, this.crop, {this.value, this.meterId});
}

/// Egy élő mintavétel szavazata: a beolvasott érték és a hozzá tartozó képkocka.
class _Vote {
  final int meterId;
  final int units;
  final String path;
  final CropFraction crop;
  final bool fast; // a tanult sablonok biztos olvasata
  const _Vote(this.meterId, this.units, this.path, this.crop, {this.fast = false});
}

/// Saját kameranézet fektetett téglalap kerettel. A keret húzható és
/// méretezhető; a fotó után a keret tartalmát vágjuk ki a mérőállás olvasásához.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _controller;
  String? _error;
  bool _busy = false;
  bool _torch = false;
  Size _previewSize = Size.zero;

  // A keret közepe és szélessége a kameranézethez viszonyított törtként.
  late double _cx;
  late double _cy;
  late double _fw;

  late final AnimationController _scan;

  // Élő beolvasás: folyamatos mintavétel, N egyező olvasat után kész.
  bool _live = true;
  bool _liveRunning = false;
  bool _capturing = false; // éppen készül a felvétel (a kamera egyszerre egy képet készít)
  int _inFlight = 0; // a felvétel + feldolgozás alatt álló képkockák (legfeljebb 2 fedhet át)
  int? _autoMeterId; // az utoljára automatikusan azonosított óra (a következő képkockákon nem azonosítjuk újra)
  int _frameNo = 0;
  int _voteSeq = 0;
  String? _controlText; // az ML Kit háttérben futó kontrolljának eredménye
  bool? _controlOk;
  bool _done = false;
  int? _lockedMeterId; // null = automatikus azonosítás
  final List<_Vote> _votes = [];
  double? _detectedSplit; // az automatikusan talált fekete / piros határ
  String _liveText = 'Tartsd stabilan a számsort a keretben';

  // A számlap-nézet: az utolsó felismert olvasat számjegyei, a bizonytalan dobok és a frissesség.
  Meter? _shownMeter;
  String? _shownDigits;
  Set<int> _unsure = {};
  bool _stale = false;

  /// A keret magassága / szélessége (fektetett téglalap).
  static const double _aspect = 0.30;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    final s = context.read<AppState>().settings;
    _cx = s.frameCx;
    _cy = s.frameCy;
    _fw = s.frameW;
    _live = s.liveScan;
    _scan = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
    _initCamera();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Csökkentett mozgás: a pásztázó vonal áll.
    if (MediaQuery.of(context).disableAnimations) {
      _scan.stop();
    } else if (!_scan.isAnimating) {
      _scan.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _live = false;
    _clearVotes();
    WidgetsBinding.instance.removeObserver(this);
    _scan.dispose();
    _controller?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.inactive) {
      if (c != null) {
        setState(() => _controller = null);
        c.dispose();
      }
    } else if (state == AppLifecycleState.resumed && _controller == null && _error == null) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    // a beállításokat még az első várakozás előtt kérjük el a contextből
    final settings = context.read<AppState>().settings;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) setState(() => _error = 'Nem található kamera.');
        return;
      }
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final c = CameraController(
        back,
        _preset(settings.camResolution),
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        // negatív korrekció: sötétebb kép, rövidebb záridő, kevésbé mosódik el a mozgó számjegy
        final ev = settings.exposureEv;
        if (ev != 0) {
          final lo = await c.getMinExposureOffset();
          final hi = await c.getMaxExposureOffset();
          await c.setExposureOffset(ev.clamp(lo, hi).toDouble());
        }
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _controller = c;
        _torch = false;
      });
      if (settings.torchMode == 'on') await _setTorch(true);
      if (_live) unawaited(_liveLoop());
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code == 'CameraAccessDenied'
            ? 'A kamera használata nincs engedélyezve. Engedélyezd az app beállításaiban, '
                'vagy válassz képet a galériából.'
            : 'Kamera hiba: ${e.description ?? e.code}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Kamera hiba: $e');
    }
  }

  Rect _frameRect(Size s) {
    final w = _fw * s.width;
    final h = w * _aspect;
    final cx = (_cx * s.width).clamp(w / 2, s.width - w / 2).toDouble();
    final cy = (_cy * s.height).clamp(h / 2, s.height - h / 2).toDouble();
    return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  }

  void _pan(DragUpdateDetails d, Size s) {
    _clearVotes();
    setState(() {
      _cx += d.delta.dx / s.width;
      _cy += d.delta.dy / s.height;
      final r = _frameRect(s);
      _cx = r.center.dx / s.width;
      _cy = r.center.dy / s.height;
    });
  }

  CropFraction _cropFraction() {
    final size = _previewSize;
    final r = _frameRect(size);
    double clamp01(double v) => v.clamp(0.0, 1.0).toDouble();
    return CropFraction(
      clamp01(r.left / size.width),
      clamp01(r.top / size.height),
      clamp01(r.width / size.width),
      clamp01(r.height / size.height),
    );
  }

  void _saveFrame() {
    final s = context.read<AppState>().settings;
    s.frameCx = _cx;
    s.frameCy = _cy;
    s.frameW = _fw;
    unawaited(s.save());
  }

  void _deleteQuiet(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  void _clearVotes() {
    for (final v in _votes) {
      _deleteQuiet(v.path);
    }
    _votes.clear();
    _controlText = null;
    _controlOk = null;
  }

  /// A keret vagy az óra változásakor a korábbi olvasatok már nem érvényesek.
  void _resetVotes() {
    _clearVotes();
    if (mounted) {
      setState(() {
        _liveText = 'Tartsd stabilan a számsort a keretben';
        _shownDigits = null;
        _unsure = {};
        _stale = false;
      });
    }
  }

  void _setLive(bool v) {
    setState(() => _live = v);
    final s = context.read<AppState>().settings;
    s.liveScan = v;
    unawaited(s.save());
    if (v) {
      unawaited(_liveLoop());
    } else {
      _resetVotes();
    }
  }

  /// Folyamatos mintavétel: a felvételek egymást követik, a feldolgozás átfed a következő
  /// felvétellel (legfeljebb 2 képkocka van folyamatban), így nem kell megvárni az olvasást.
  /// Ha az utolsó néhány olvasatból elég sok megegyezik, a beolvasás kész.
  Future<void> _liveLoop() async {
    if (_liveRunning) return;
    _liveRunning = true;
    try {
      while (mounted && _live && !_done) {
        final c = _controller;
        if (c == null || !c.value.isInitialized || _busy || _previewSize.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        if (_inFlight >= 2) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          continue;
        }
        _inFlight++;
        _capturing = true;
        late XFile shot;
        late CropFraction crop;
        try {
          crop = _cropFraction();
          shot = await c.takePicture();
        } catch (_) {
          // egy elhibázott felvétel nem baj, jön a következő
          _inFlight--;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          continue;
        } finally {
          _capturing = false;
        }
        unawaited(_processShot(c, shot, crop)
            .catchError((Object _) {})
            .whenComplete(() => _inFlight--));
        if (!mounted) break;
        final pause = context.read<AppState>().settings.liveIntervalMs;
        await Future<void>.delayed(Duration(milliseconds: pause));
      }
    } finally {
      _liveRunning = false;
    }
  }

  Future<void> _processShot(CameraController c, XFile shot, CropFraction crop) async {
    final app = context.read<AppState>();
    final need = app.settings.liveAgree;
    LiveSample sample;
    try {
      _frameNo++;
      // az automatikusan azonosított órát nem azonosítjuk újra minden képkockán (lassú), csak minden 6.-on
      final lock = _lockedMeterId ?? ((_autoMeterId != null && _frameNo % 6 != 0) ? _autoMeterId : null);
      sample = await app.sampleFrame(shot.path, crop, lockedMeterId: lock);
    } catch (_) {
      _deleteQuiet(shot.path);
      rethrow;
    }
    // automatikus zseblámpa: sötét képnél be, vakító fénynél ki
    if (app.settings.torchMode == 'auto' && sample.brightness != null && mounted) {
      if (!_torch && sample.brightness! < 70) {
        await _setTorch(true);
      } else if (_torch && sample.brightness! > 215) {
        await _setTorch(false);
      }
    }
    // közben megváltozhatott a keret, az óra vagy a mód: az ilyen minta eldobandó
    final cropNow = _cropFraction();
    final stale = !mounted ||
        !_live ||
        _done ||
        (cropNow.x - crop.x).abs() > 0.002 ||
        (cropNow.y - crop.y).abs() > 0.002 ||
        (cropNow.w - crop.w).abs() > 0.002;
    if (stale) {
      _deleteQuiet(shot.path);
      return;
    }

    if (sample.blurry) {
      _deleteQuiet(shot.path);
      setState(() => _stale = true);
      setState(() => _liveText =
          'Életlen kép (élesség ${sample.sharpness?.round()} / ${app.settings.sharpMin}). '
          'Tartsd mozdulatlanul, vagy menj kicsit távolabb.');
      unawaited(_refocus(c)); // új élességállítás a keret közepére
      return;
    }
    if (sample.meterId == null) {
      _deleteQuiet(shot.path);
      setState(() => _liveText =
          'Nem ismerem fel az órát. Válaszd ki felül, vagy készíts fotót.');
      return;
    }
    final meter = app.meterById(sample.meterId);
    if (sample.value == null || meter == null) {
      _deleteQuiet(shot.path);
      setState(() {
        _stale = true;
        _liveText = sample.unsure
            ? 'LCD: még nem biztos. Dönts kicsit a telefonon, hogy ne tükröződjön a számokon, vagy készíts fotót.'
            : 'Nem látok számot: menj közelebb, vagy javíts a fényen';
      });
      return;
    }

    // más órára váltott a felismerés: a korábbi szavazatok érvénytelenek
    if (_votes.isNotEmpty && _votes.last.meterId != meter.id) _clearVotes();
    if (sample.split != null && mounted) setState(() => _detectedSplit = sample.split);
    final scale = pow(10, meter.decDigits).toInt();
    final units = (sample.value! * scale).round();
    _autoMeterId = meter.id;
    _votes.add(_Vote(meter.id!, units, shot.path, crop, fast: sample.fast));
    final window = max(need * 3, 8);
    while (_votes.length > window) {
      _deleteQuiet(_votes.removeAt(0).path);
    }
    _showVote(meter);
    // az ML Kit csak kontroll: háttérben fut, az eredménye később jelenik meg a számlap alatt
    final seq = ++_voteSeq;
    final ctl = sample.control;
    if (ctl != null) {
      setState(() {
        _controlText = 'ML Kit ellenőrzi…';
        _controlOk = null;
      });
      final expected = units;
      unawaited(ctl.then<void>((v) {
        if (!mounted || seq != _voteSeq || _done) return;
        setState(() {
          if (v == null) {
            _controlText = null;
            _controlOk = null;
          } else if ((v * scale).round() == expected) {
            _controlText = 'ML Kit: egyezik';
            _controlOk = true;
          } else {
            _controlText = 'ML Kit más értéket lát: ${meter.format(v)}';
            _controlOk = false;
          }
        });
      }, onError: (Object _) {}));
    } else if (_controlText != null) {
      setState(() {
        _controlText = null;
        _controlOk = null;
      });
    }
    // a tanult sablonok biztos olvasatát többet ér: eggyel kevesebb egyező olvasat is elég
    final needNow = (sample.fast && need > 2) ? need - 1 : need;
    final outcome = evaluateVotes(
      [for (final v in _votes) v.units],
      need: needNow,
      decDigits: meter.decDigits,
      tolerant: app.settings.liveTolerant,
    );
    setState(() => _liveText =
        '${meter.format(sample.value!)} ${meter.unit}\nEllenőrzés… (${_votes.length} olvasat)');

    if (outcome != null) {
      final chosen = _votes[outcome.indices.last];
      _votes.remove(chosen); // ezt nem töröljük, ez lesz a fotó
      _done = true;
      unawaited(ScanFeedback.success(app.settings));
      _clearVotes();
      _saveFrame();
      if (mounted) {
        Navigator.pop(
            context,
            CaptureResult(chosen.path, chosen.crop,
                value: outcome.units / scale, meterId: chosen.meterId));
      }
    }
  }

  /// Az utolsó olvasat kirajzolása a számlapon; a bizonytalan dobok az előző olvasattól eltérők.
  void _showVote(Meter meter) {
    if (_votes.isEmpty || !mounted) return;
    String digitsOf(int units) {
      final v = units / pow(10, meter.decDigits);
      final d = meter.splitDigits(v.toDouble());
      return d.integer + d.decimal;
    }

    final cur = digitsOf(_votes.last.units);
    final unsure = <int>{};
    if (_votes.length > 1) {
      final prev = digitsOf(_votes[_votes.length - 2].units);
      for (var i = 0; i < cur.length && i < prev.length; i++) {
        if (cur[i] != prev[i]) unsure.add(i);
      }
    }
    setState(() {
      _shownMeter = meter;
      _shownDigits = cur;
      _unsure = unsure;
      _stale = false;
    });
  }

  /// Az éppen látott olvasat elfogadása: a beolvasás azonnal kész, nem vár a többi egyezésre.
  void _acceptNow() {
    if (_done || _votes.isEmpty) return;
    final app = context.read<AppState>();
    final chosen = _votes.last;
    final meter = app.meterById(chosen.meterId);
    if (meter == null) return;
    _votes.removeLast(); // ez a kép lesz a fotó, nem töröljük
    _done = true;
    unawaited(ScanFeedback.success(app.settings));
    _clearVotes();
    _saveFrame();
    Navigator.pop(
        context,
        CaptureResult(chosen.path, chosen.crop,
            value: chosen.units / pow(10, meter.decDigits), meterId: chosen.meterId));
  }

  /// Az az óra, amelynek a számlapját már az olvasás előtt mutatjuk: a rögzített óra, vagy az
  /// egyetlen óra, vagy az utoljára leolvasott.
  Meter? _assumedMeter(AppState app) {
    if (_shownMeter != null) return _shownMeter;
    if (_lockedMeterId != null) return app.meterById(_lockedMeterId);
    final list = app.meters.where((x) => x.id != null).toList();
    if (list.length == 1) return list.first;
    Reading? latest;
    for (final r in app.readings) {
      if (latest == null || r.takenAt.isAfter(latest.takenAt)) latest = r;
    }
    return latest == null ? null : app.meterById(latest.meterId);
  }

  /// A számlap panel: azonnal látszik, az olvasás előtt a feltételezett kezdőszámjegyekkel
  /// (a fix előtag, a bizonytalan farok `–`), olvasás közben a felismert számjegyekkel.
  /// Az Elfogadom gomb élő olvasáskor jelenik meg.
  Widget _livePanel() {
    final app = context.read<AppState>();
    final m = _assumedMeter(app);
    if (m == null) return const SizedBox.shrink();
    final assumed = _shownDigits == null ? app.assumedDial(m) : null;
    final can = _votes.isNotEmpty && _shownDigits != null && !_done;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
        Expanded(
          child: OdometerView(
            intDigits: m.intDigits,
            decDigits: m.decDigits,
            digits: _shownDigits ?? assumed!.digits,
            unsure: _unsure,
            // csak tipp (nincs tartomány) vagy nem friss olvasat: halványan
            stale: _shownDigits == null ? !assumed!.exact : _stale,
          ),
        ),
        if (_live) ...[
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: can ? _acceptNow : null,
            icon: const Icon(Icons.check),
            label: const Text('Elfogadom'),
          ),
        ],
        ]),
        if (_controlText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _controlText!,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: _controlOk == true
                      ? theme.colorScheme.primary
                      : _controlOk == false
                          ? Colors.amber.shade800
                          : theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ]),
    );
  }

  static ResolutionPreset _preset(String s) => switch (s) {
        'medium' => ResolutionPreset.medium,
        'high' => ResolutionPreset.high,
        'veryHigh' => ResolutionPreset.veryHigh,
        'max' => ResolutionPreset.max,
        _ => ResolutionPreset.ultraHigh,
      };

  Future<void> _setTorch(bool on) async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torch = on);
    } catch (_) {}
  }

  /// Zseblámpa-mód váltása: ki -> automatikus -> be. A választás megmarad.
  Future<void> _cycleTorch() async {
    final s = context.read<AppState>().settings;
    s.torchMode = switch (s.torchMode) {
      'off' => 'auto',
      'auto' => 'on',
      _ => 'off',
    };
    unawaited(s.save());
    setState(() {});
    await _setTorch(s.torchMode == 'on');
  }

  DateTime _lastRefocus = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _refocus(CameraController c) async {
    final now = DateTime.now();
    if (now.difference(_lastRefocus).inMilliseconds < 1500) return;
    _lastRefocus = now;
    try {
      await c.setFocusMode(FocusMode.auto);
      await c.setFocusPoint(Offset(_cx.clamp(0.0, 1.0).toDouble(), _cy.clamp(0.0, 1.0).toDouble()));
    } catch (_) {}
  }

  Future<void> _shoot() async {
    final c = _controller;
    final size = _previewSize;
    if (c == null || _busy || size.isEmpty) return;
    setState(() => _busy = true);
    try {
      // egy éppen futó élő mintavételt megvárunk, mert a kamera egyszerre egy képet készít
      var waited = 0;
      while (_capturing && waited < 6000) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        waited += 50;
      }
      HapticFeedback.mediumImpact();
      final file = await c.takePicture();
      final crop = _cropFraction();
      if (!mounted) return;
      _done = true;
      _clearVotes();
      _saveFrame();
      Navigator.pop(context, CaptureResult(file.path, crop));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Nem sikerült a fénykép: $e')));
      }
    }
  }

  Future<void> _gallery() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x != null && mounted) Navigator.pop(context, CaptureResult(x.path, null));
  }

  /// Függőleges jelzés a kereten belül: a fekete egész és a piros tizedes számjegyek határa.
  /// Automatikus módban az épp észlelt helyet mutatja, kézi módban húzással a tizedesvesszőre állítható.
  List<Widget> _splitMarker(BuildContext ctx, Rect rect, Size size) {
    final app = context.read<AppState>();
    final t = app.settings.ocrTuning;
    if (!t.splitOn) return const [];
    final manual = t.splitMode == 'manual';
    final frac = (manual ? t.splitFrac : (_detectedSplit ?? t.splitFrac)).clamp(0.02, 0.98).toDouble();
    final x = rect.left + rect.width * frac;
    return [
      Positioned(
        left: x - 18,
        top: rect.top - 6,
        width: 36,
        height: rect.height + 12,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: manual
              ? (d) {
                  _clearVotes();
                  final nf = ((x + d.delta.dx - rect.left) / rect.width).clamp(0.05, 0.95).toDouble();
                  setState(() {
                    app.settings.ocrTuning = t.copyWith(splitFrac: nf);
                  });
                }
              : null,
          onHorizontalDragEnd: manual ? (_) => app.saveSettings() : null,
          child: Center(
            child: Container(
              width: manual ? 4 : 2,
              decoration: BoxDecoration(
                color: manual ? Colors.amberAccent : Colors.amberAccent.withValues(alpha: 0.8),
                boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black87)],
              ),
            ),
          ),
        ),
      ),
    ];
  }

  Widget _preview(CameraController c) {
    return AspectRatio(
      aspectRatio: 1 / c.value.aspectRatio,
      child: LayoutBuilder(
        builder: (ctx, cons) {
          final size = Size(cons.maxWidth, cons.maxHeight);
          _previewSize = size;
          final rect = _frameRect(size);
          return Stack(
            fit: StackFit.expand,
            children: [
              CameraPreview(c),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanUpdate: (d) => _pan(d, size),
                child: CustomPaint(
                  painter: FramePainter(
                    rect: rect,
                    color: Theme.of(ctx).colorScheme.primary,
                    anim: _scan,
                  ),
                ),
              ),
              ..._splitMarker(ctx, rect, size),
              Positioned(
                left: 0,
                right: 0,
                top: (rect.bottom + 10).clamp(0.0, size.height - 24).toDouble(),
                child: Text(
                  _live ? _liveText : 'Illeszd a számsort a keretbe, majd fotózz',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _errorView() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.no_photography, color: Colors.white70, size: 48),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _gallery,
            icon: const Icon(Icons.photo_library),
            label: const Text('Kép a galériából'),
          ),
        ],
      ),
    );
  }

  Widget _shutter() {
    return Semantics(
      button: true,
      label: 'Fénykép készítése',
      child: GestureDetector(
        onTap: _shoot,
        child: Container(
          width: 76,
          height: 76,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _busy ? Colors.white54 : Colors.white,
            ),
            child: _busy
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Vissza',
                    color: Colors.white,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const Expanded(
                    child: Text(
                      'Számsor beolvasása',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Melyik órát olvassam?',
                    icon: Icon(_lockedMeterId == null ? Icons.auto_awesome : Icons.speed,
                        color: Colors.white),
                    onSelected: (v) {
                      setState(() => _lockedMeterId = v == 0 ? null : v);
                      _clearVotes();
                    },
                    itemBuilder: (ctx) {
                      final ms = context.read<AppState>().meters;
                      return [
                        const PopupMenuItem(value: 0, child: Text('Automatikus felismerés')),
                        for (final m in ms)
                          PopupMenuItem(value: m.id!, child: Text(m.name)),
                      ];
                    },
                  ),
                  IconButton(
                    tooltip: switch (context.read<AppState>().settings.torchMode) {
                      'auto' => 'Zseblámpa: automatikus (sötétben bekapcsol)',
                      'on' => 'Zseblámpa: be',
                      _ => 'Zseblámpa: ki',
                    },
                    color: Colors.white,
                    icon: Icon(switch (context.read<AppState>().settings.torchMode) {
                      'auto' => Icons.flash_auto,
                      'on' => Icons.flash_on,
                      _ => Icons.flash_off,
                    }),
                    onPressed: c == null ? null : _cycleTorch,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: c != null && c.value.isInitialized
                    ? _preview(c)
                    : (_error != null
                        ? _errorView()
                        : const CircularProgressIndicator(color: Colors.white)),
              ),
            ),
            _livePanel(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: Row(
                children: [
                  const Icon(Icons.crop_landscape, color: Colors.white70, size: 20),
                  Expanded(
                    child: Slider(
                      value: _fw.clamp(0.5, 0.96).toDouble(),
                      min: 0.5,
                      max: 0.96,
                      onChanged: (v) {
                        _clearVotes();
                        setState(() => _fw = v);
                      },
                    ),
                  ),
                  const Icon(Icons.crop_free, color: Colors.white70, size: 20),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Kép a galériából',
                    iconSize: 28,
                    icon: const Icon(Icons.photo_library),
                    onPressed: _gallery,
                  ),
                  _shutter(),
                  IconButton.filledTonal(
                    tooltip: _live ? 'Automatikus beolvasás ki' : 'Automatikus beolvasás be',
                    iconSize: 28,
                    isSelected: _live,
                    icon: const Icon(Icons.motion_photos_off),
                    selectedIcon: const Icon(Icons.motion_photos_on),
                    onPressed: () => _setLive(!_live),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sötétített háttér, a fektetett keret sarokjelekkel és a pásztázó vonal.
class FramePainter extends CustomPainter {
  final Rect rect;
  final Color color;
  final Animation<double> anim;

  FramePainter({required this.rect, required this.color, required this.anim})
      : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));

    final dim = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: 0.55));

    // vékony keret
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.7),
    );

    // sarokjelek
    final corner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    const len = 26.0;
    void c(Offset o, double dx, double dy) {
      canvas.drawLine(o, o.translate(dx * len, 0), corner);
      canvas.drawLine(o, o.translate(0, dy * len), corner);
    }

    c(rect.topLeft, 1, 1);
    c(rect.topRight, -1, 1);
    c(rect.bottomLeft, 1, -1);
    c(rect.bottomRight, -1, -1);

    // pásztázó vonal: izzó csík, mögötte elhalványuló fénnyel
    final y = rect.top + 6 + (rect.height - 12) * Curves.easeInOut.transform(anim.value);
    final down = anim.status != AnimationStatus.reverse;
    canvas.save();
    canvas.clipRRect(rrect);
    final tail = Rect.fromLTRB(rect.left, down ? y - 34 : y, rect.right, down ? y : y + 34);
    canvas.drawRect(
      tail,
      Paint()
        ..shader = LinearGradient(
          begin: down ? Alignment.bottomCenter : Alignment.topCenter,
          end: down ? Alignment.topCenter : Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.38), color.withValues(alpha: 0)],
        ).createShader(tail),
    );
    final from = Offset(rect.left + 10, y), to = Offset(rect.right - 10, y);
    canvas.drawLine(
      from,
      to,
      Paint()
        ..strokeWidth = 8
        ..color = color.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawLine(
      from,
      to,
      Paint()
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(FramePainter old) => old.rect != rect || old.color != color;
}
