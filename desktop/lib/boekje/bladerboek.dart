/// Een boekje dat je doorbladert: met je vinger, de muis, tikken of de pijltjes.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import 'schilder.dart';
import 'vorm.dart';

/// Van buitenaf bladeren, en weten waar je bent.
class BladerRegelaar extends ChangeNotifier {
  _BladerboekState? _boek;

  /// Zoveel bladen liggen er links: 0 = de voorkant, het aantal bladen = de achterkant.
  int get opening => _boek?._nu ?? 0;

  /// De bladzijde die je leest, geteld vanaf 1. In een open boekje de linker, tenzij er één groot in beeld staat.
  int get bladzijde => _boek?._bladzijde ?? 1;

  void volgende() => _boek?._stap(1);
  void vorige() => _boek?._stap(-1);
  void naar(int opening) => _boek?._naar(opening);

  void _gewisseld() => notifyListeners();
}

class Bladerboek extends StatefulWidget {
  /// Twee per blad: voorkant, achterkant. Null = nog niet geladen.
  final List<ui.Image?> beelden;

  /// Loopt op als er in [beelden] iets bijkomt.
  final int versie;

  /// Breedte van een bladzijde, gedeeld door de hoogte.
  final double breed;
  final int begin;
  final BladerRegelaar? regelaar;

  /// Een andere plek in het boekje, als opening.
  final ValueChanged<int>? opWissel;

  /// Een blad gaat om: 1 = een gewoon blad, minder als er meer tegelijk gaan.
  final ValueChanged<double>? opRitsel;

  /// Eén bladzijde groot. Null = zelf kiezen: ja op een smal, hoog scherm.
  final bool? eenBladzijde;

  /// Het licht van opzij, -1 tot 1, voor een toestel dat kantelt.
  final ValueNotifier<double>? kanteling;

  /// Minder punten, voor een toestel dat het anders niet bijhoudt.
  final bool licht;

  const Bladerboek({
    super.key,
    required this.beelden,
    this.versie = 0,
    this.breed = 1,
    this.begin = 0,
    this.regelaar,
    this.opWissel,
    this.opRitsel,
    this.eenBladzijde,
    this.kanteling,
    this.licht = false,
  });

  @override
  State<Bladerboek> createState() => _BladerboekState();
}

/// Bladeren doe je met één vinger. Met twee knijp je, en dat is voor wie het boekje laat inzoomen.
class _EenVinger extends HorizontalDragGestureRecognizer {
  int _vingers = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _vingers++;
    super.addAllowedPointer(event);
    if (_vingers > 1) resolve(GestureDisposition.rejected);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _vingers = 0;
    super.didStopTrackingLastPointer(pointer);
  }
}

/// Het blad dat je vast hebt, of het schuiven naar de bladzijde ernaast.
class _Greep {
  final int richting;
  final int? blad;
  final double van;
  double t, schuif = 0;
  _Greep({required this.richting, required this.van, this.blad, this.t = 0});
}

class _BladerboekState extends State<Bladerboek> with SingleTickerProviderStateMixin {
  /// De veer van een blad dat omgaat, en die onder je vinger. Kritisch gedempt: nooit voorbij het einde.
  static const _los = 9.0, _vast = 26.0;

  late final Ticker _klok = createTicker(_tik);
  final _beweging = ValueNotifier(0);

  late List<double> _t, _snel, _doel, _wacht;
  int _nu = 0;
  double _kant = 1, _kantNu = 1, _wring = .17, _zij = 0, _zijDoel = 0;
  Duration _vorig = Duration.zero;
  _Greep? _greep;
  Offset _begin = Offset.zero;
  Size _maat = Size.zero;
  bool _een = false, _stil = false;

  int get _n => _t.length;

  int get _bladzijde => _nu == 0 ? 1 : (_nu == _n ? 2 * _n : 2 * _nu + (_een && _kant > 0 ? 1 : 0));

  @override
  void initState() {
    super.initState();
    _leg(widget.begin);
    widget.regelaar?._boek = this;
    widget.kanteling?.addListener(_kantel);
  }

  void _leg(int opening) {
    final n = widget.beelden.length ~/ 2;
    _nu = opening.clamp(0, n);
    _t = [for (var i = 0; i < n; i++) i < _nu ? 1.0 : 0.0];
    _doel = List.of(_t);
    _snel = List.filled(n, 0);
    _wacht = List.filled(n, 0);
    _kant = _kantNu = _nu == n && n > 0 ? -1 : 1;
    _greep = null;
  }

  @override
  void didUpdateWidget(Bladerboek oud) {
    super.didUpdateWidget(oud);
    if (oud.regelaar != widget.regelaar) {
      if (oud.regelaar?._boek == this) oud.regelaar?._boek = null;
      widget.regelaar?._boek = this;
    }
    if (oud.kanteling != widget.kanteling) {
      oud.kanteling?.removeListener(_kantel);
      widget.kanteling?.addListener(_kantel);
    }
    if (oud.beelden.length != widget.beelden.length) _leg(_nu);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stil = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    if (widget.regelaar?._boek == this) widget.regelaar?._boek = null;
    widget.kanteling?.removeListener(_kantel);
    _klok.dispose();
    _beweging.dispose();
    super.dispose();
  }

  // ── Bewegen ──────────────────────────────────────────────────────

  void _start() {
    if (_klok.isActive) return;
    _vorig = Duration.zero;
    _klok.start();
  }

  void _tik(Duration tijd) {
    // Een beeld dat te laat komt laat het papier niet springen, maar even langzamer gaan.
    final dt = math.min(.05, (tijd - _vorig).inMicroseconds / 1e6);
    _vorig = tijd;
    var bezig = _greep != null;
    for (var i = 0; i < _n; i++) {
      if (_wacht[i] > 0) {
        _wacht[i] -= dt;
        bezig = true;
        continue;
      }
      final vast = _greep?.blad == i, doel = vast ? _greep!.t : _doel[i], k = vast ? _vast : _los;
      // Exact uitgerekend in plaats van stap voor stap: ook bij weinig beelden per seconde slaat de veer niet door.
      final weg = _t[i] - doel, c = _snel[i] + k * weg, e = math.exp(-k * dt);
      _t[i] = klem(doel + (weg + c * dt) * e);
      _snel[i] = (c - k * (weg + c * dt)) * e;
      if ((_t[i] - doel).abs() > .0006 || _snel[i].abs() > .004) {
        bezig = true;
      } else if (!vast) {
        _t[i] = doel;
        _snel[i] = 0;
      }
    }
    final kant = _greep == null || _greep!.blad != null ? _kant : klem(_kant + _greep!.schuif, -1, 1);
    _kantNu += (kant - _kantNu) * (1 - math.exp(-dt * (_greep == null ? 7.5 : 24)));
    (kant - _kantNu).abs() > .002 ? bezig = true : _kantNu = kant;
    _zij += (_zijDoel - _zij) * (1 - math.exp(-dt * 5));
    (_zijDoel - _zij).abs() > .004 ? bezig = true : _zij = _zijDoel;
    if (!bezig) _klok.stop();
    _beweging.value++;
  }

  void _naar(int opening, [double? kant]) {
    final p = opening.clamp(0, _n), om = p > _nu ? 1 : -1, anders = p != _nu;
    final gaan = [
      for (var i = 0; i < _n; i++)
        if (_doel[i] != (i < p ? 1 : 0)) i,
    ];
    final tussen = gaan.length < 2 ? 0.0 : math.min(.07, .4 / gaan.length);
    for (final (w, i) in (om > 0 ? gaan : gaan.reversed).indexed) {
      _doel[i] = i < p ? 1 : 0;
      _wacht[i] = w * tussen;
    }
    if (_greep == null && gaan.isNotEmpty) _wring = om * .17;
    _nu = p;
    _kant = p == 0 ? 1 : (p == _n ? -1 : (kant ?? _kant));
    if (_stil) {
      for (var i = 0; i < _n; i++) {
        _t[i] = _doel[i];
        _snel[i] = _wacht[i] = 0;
      }
      _kantNu = _kant;
      _beweging.value++;
    } else {
      _start();
    }
    if (gaan.isNotEmpty) widget.opRitsel?.call(1 / math.sqrt(gaan.length));
    if (anders) {
      widget.opWissel?.call(p);
      if (mounted) setState(() {});
    }
    widget.regelaar?._gewisseld();
  }

  /// Eén stap. Met één bladzijde in beeld is dat om de beurt het blad omslaan en opzij schuiven naar de bladzijde ernaast.
  void _stap(int richting) {
    if (!_een) return _naar(_nu + richting);
    if (richting > 0) {
      _kant > 0 ? _naar(_nu + 1, -1) : _naar(_nu, 1);
    } else {
      _kant < 0 ? _naar(_nu - 1, 1) : _naar(_nu, -1);
    }
  }

  // ── Vinger en muis ───────────────────────────────────────────────

  ({double rug, double breed}) _plek() {
    final s = BoekStand(_t, breed: widget.breed);
    final c = Camera.voor(_maat, breed: widget.breed, stand: s, kant: _een ? _kantNu : null);
    final a = c.scherm(s.schuif, 0, 0).dx;
    return (rug: a, breed: math.max(1, c.scherm(s.schuif + widget.breed, 0, 0).dx - a));
  }

  void _pak(DragStartDetails d) {
    _begin = d.localPosition;
    _greep = null;
  }

  void _sleep(DragUpdateDetails d) {
    if (_n == 0) return;
    final breed = _plek().breed, dx = (d.localPosition.dx - _begin.dx) / breed;
    var g = _greep;
    if (g == null) {
      if (dx == 0) return;
      final verder = dx < 0;
      final slaatOm = !_een || (verder ? _kant > 0 : _kant < 0);
      if (slaatOm && (verder ? _nu >= _n : _nu <= 0)) return;
      final blad = slaatOm ? (verder ? _nu : _nu - 1) : null;
      g = _greep = _Greep(richting: verder ? 1 : -1, van: _begin.dx, blad: blad, t: verder ? 0 : 1);
      // Waar je het papier vastpakt loopt voor: onderaan de onderhoek, bovenaan de bovenhoek.
      final h = klem((_begin.dy / math.max(1, _maat.height) - .5) * 2.4, -1, 1);
      _wring = g.richting * (h >= 0 ? .1 + h * .16 : -.1 + h * .16);
    }
    if (g.blad == null) {
      g.schuif = -2 * dx;
    } else {
      g.t = math.acos(klem(g.richting > 0 ? 1 + dx : -1 + dx, -1, 1)) / math.pi;
      _wacht[g.blad!] = 0;
    }
    _start();
  }

  void _laatLos(double snelheid) {
    final g = _greep;
    if (g == null) return;
    final geveegd = snelheid.abs() > 320, mee = snelheid < 0 == g.richting > 0;
    final ver = g.blad == null ? g.schuif.abs() > .5 : (g.richting > 0 ? g.t : 1 - g.t) > (_een ? .24 : .4);
    if (geveegd ? mee : ver) _stap(g.richting);
    _greep = null;
    _start();
  }

  void _tikOp(TapUpDetails d) {
    if (_n == 0) return;
    final midden = _een || _nu == 0 || _nu == _n ? _maat.width / 2 : _plek().rug;
    if (_nu == 0 && !_een) return _stap(1);
    if (_nu == _n && !_een) return _stap(-1);
    _stap(d.localPosition.dx >= midden ? 1 : -1);
  }

  void _kantel() {
    _zijDoel = klem(widget.kanteling!.value, -1, 1);
    if ((_zijDoel - _zij).abs() > .01) _stil ? _zijDoel = _zij : _start();
  }

  String get _label => _nu == 0
      ? 'Voorkant van het boekje'
      : _nu == _n
      ? 'Achterkant van het boekje'
      : _een
      ? 'Bladzijde $_bladzijde van ${2 * _n}'
      : 'Bladzijde ${2 * _nu} en ${2 * _nu + 1} van ${2 * _n}';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, ruimte) {
      _maat = ruimte.biggest;
      _een = widget.eenBladzijde ?? (_maat.width < 560 && _maat.height > _maat.width);
      final drempel = MediaQuery.maybeGestureSettingsOf(context);
      return Semantics(
        label: 'Boekje',
        value: _label,
        increasedValue: 'Volgende bladzijde',
        decreasedValue: 'Vorige bladzijde',
        onIncrease: () => _stap(1),
        onDecrease: () => _stap(-1),
        child: MouseRegion(
          onHover: (e) {
            if (_stil || _greep != null || _maat.width <= 0) return;
            _zijDoel = klem((e.localPosition.dx / _maat.width - .5) * 1.4, -1, 1);
            if ((_zijDoel - _zij).abs() > .02) _start();
          },
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: {
              TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r
                  ..gestureSettings = drempel
                  ..onTapUp = _tikOp,
              ),
              _EenVinger: GestureRecognizerFactoryWithHandlers<_EenVinger>(
                _EenVinger.new,
                (r) => r
                  // Zonder de drempel van het toestel is het inzoomen eromheen eerder, en gaat elke veeg daarheen.
                  ..gestureSettings = drempel
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = _pak
                  ..onUpdate = _sleep
                  ..onEnd = (d) {
                    _laatLos(d.primaryVelocity ?? 0);
                  },
              ),
            },
            child: ValueListenableBuilder(
              valueListenable: _beweging,
              builder: (_, _, _) => CustomPaint(
                key: const ValueKey('boekje'),
                size: Size.infinite,
                painter: BoekSchilder(
                  t: _t,
                  beelden: widget.beelden,
                  breed: widget.breed,
                  wring: _wring,
                  zij: _zij,
                  kant: _een ? _kantNu : null,
                  versie: widget.versie,
                  licht: widget.licht,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
