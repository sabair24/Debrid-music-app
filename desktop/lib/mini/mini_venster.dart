/// De mini-speler op de pc (Saber, 28-12-2026): een klein los venster met een draaiende cd. Zie
/// docs/superpowers/specs/2026-12-28-mini-speler-pc-design.md.
///
/// **Een widget zoals op de gsm.** Wat er speelt en wat een knop doet, komt van dezelfde brug (`WidgetBrug`); dit is
/// haar andere kant ([WidgetKant]). Is het venstertje dicht, dan staat er voor de brug geen widget en gebeurt er niets.
///
/// **Windows draait de cd, niet deze app.** Hier worden lagen getekend ([miniOpmaak]) en een keer doorgegeven; draaien,
/// omdraaien en inschuiven doet het venster zelf (`windows/runner/mini.h`). Alleen wat veranderde wordt opnieuw
/// getekend: bij een lopend nummer is dat een keer per tel de tijd.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../artwork.dart' show HoesVlek, kleurEnVlekkenBuitenDeTekendraad;
import '../player.dart' show RepeatMode;
import '../widget_brug.dart';
import '../widget_stand.dart';
import 'mini_kleuren.dart';
import 'mini_teken.dart';

/// Zo lang gepauzeerd: dan de laatste platen, zoals op de gsm.
const kMiniLeegNa = Duration(minutes: 30);

/// Lukte het tekenen niet, dan zo lang wachten voor een nieuwe poging.
const kMiniNogEensNa = Duration(seconds: 30);

/// Zo ver steekt de schaduw buiten de vorm.
const kMiniSchaduw = 11.0;

class MiniVenster implements WidgetKant {
  MiniVenster({
    required this.map,
    required this.lees,
    required this.bewaar,
    required this.toonApp,
    this.log,
    this.kanaal = const MethodChannel('debridmusic/mini'),
    this.kleurenVan = kleurEnVlekkenBuitenDeTekendraad,
    this.leegNa = kMiniLeegNa,
    this.nogEensNa = kMiniNogEensNa,
  });

  /// Het venstertje van deze app; null waar het niet bestaat (alles behalve Windows).
  static MiniVenster? actief;

  /// Waar de brug haar beelden bewaart.
  final String map;

  /// Wat er bewaard is: welke vorm, waar het stond, en of het open was.
  final Map<String, Object?> Function() lees;
  final void Function(Map<String, Object?> keuzes) bewaar;
  final Future<void> Function() toonApp;
  final void Function(String regel)? log;
  final MethodChannel kanaal;
  final Future<({int? kleur, List<HoesVlek> vlekken})> Function(Uint8List bytes) kleurenVan;
  final Duration leegNa, nogEensNa;

  final ValueNotifier<bool> open = ValueNotifier(false);

  Future<Object?> Function(String wat, Map<String, Object?> args)? _terug;

  MiniVorm _vorm = MiniVorm.hoes;
  bool _groot = false, _boven = true, _draaien = true;
  int? _x, _y;
  double _schaal = 1;

  // ── De brug ───────────────────────────────────────────────────────────────

  @override
  Future<Map<String, Object?>?> klaar(Future<Object?> Function(String wat, Map<String, Object?> args) terug) async {
    _terug = terug;
    kanaal.setMethodCallHandler(_vanVenster);
    final m = lees();
    _vorm = MiniVorm.van(m['vorm'] as String?);
    _groot = m['groot'] == true;
    _boven = m['boven'] != false;
    _draaien = m['draaien'] != false;
    _x = (m['x'] as num?)?.toInt();
    _y = (m['y'] as num?)?.toInt();
    try {
      await Directory(map).create(recursive: true);
    } catch (e) {
      log?.call('mini: map: $e');
    }
    return _aantal;
  }

  Map<String, Object?> get _aantal => {
    'map': map,
    'aantal': open.value ? 1 : 0,
    'straks': open.value && _vorm == MiniVorm.balk && _groot,
  };

  @override
  Future<void> stand(WidgetStand s) async {
    if (!open.value) return;
    final vorige = _echt;
    if (vorige != null && vorige.sleutel != s.sleutel) {
      _om = false;
      _sleepPlek = null;
    }
    _echt = s;
    _verwacht.removeWhere((wat, v) => v.klopt(s) || (vorige != null && vorige.sleutel != s.sleutel && wat == 'hart'));
    if (s.speelt || s.sleutel.isEmpty) {
      _leegKlok?.cancel();
      _leegKlok = null;
      _teLangStil = false;
    } else if (vorige?.sleutel != s.sleutel || vorige!.speelt) {
      _teLangStil = false;
      _leegKlok?.cancel();
      _leegKlok = Timer(leegNa, () {
        _teLangStil = true;
        _teken();
      });
    }
    _teken();
  }

  void _keuzesBewaren() => bewaar({
    'open': open.value,
    'vorm': _vorm.name,
    'groot': _groot,
    'boven': _boven,
    'draaien': _draaien,
    'x': _x,
    'y': _y,
  });

  // ── Open en dicht ─────────────────────────────────────────────────────────

  /// Stond het open toen de app afsloot, dan komt het terug.
  Future<void> naStart() async {
    if (lees()['open'] == true) await toon();
  }

  Future<void> wissel() => open.value ? sluit() : toon();

  Future<bool> toon() async {
    if (open.value) return true;
    final maat = miniMaat(_vorm, _groot);
    try {
      final s = await kanaal.invokeMethod<double>('open', {
        'x': _x,
        'y': _y,
        'b': maat.width.round(),
        'h': maat.height.round(),
        'boven': _boven,
      });
      if (s == null) {
        log?.call('mini: Windows opent het venstertje niet');
        return false;
      }
      _schaal = s;
    } on MissingPluginException {
      return false;
    }
    _getoond.clear();
    open.value = true;
    _keuzesBewaren();
    await _terug?.call('aantal', _aantal);
    return true;
  }

  Future<void> sluit() async {
    if (!open.value) return;
    _dicht();
    await kanaal.invokeMethod<void>('sluit');
  }

  void _dicht() {
    if (!open.value) return;
    open.value = false;
    _tijdKlok?.cancel();
    _leegKlok?.cancel();
    _meldKlok?.cancel();
    _tijdKlok = _leegKlok = _meldKlok = null;
    _echt = null;
    _melding = null;
    _binnen = _om = _teLangStil = _rust = false;
    _op = _druk = null;
    _sleepPlek = null;
    _verwacht.clear();
    _getoond.clear();
    _beelden.clear();
    _keuzesBewaren();
    unawaited(_terug?.call('aantal', _aantal));
  }

  // ── Wat er te zien is ─────────────────────────────────────────────────────

  /// Het laatste van de brug.
  WidgetStand? _echt;

  /// Wat een knop net vroeg en de speler nog moet doen: meteen te zien, en weg zodra het zover is (of te lang duurt).
  final _verwacht = <String, _Verwacht>{};
  String? _melding;
  Timer? _meldKlok, _leegKlok, _tijdKlok;
  bool _teLangStil = false, _rust = false;

  /// De cd ligt omgedraaid.
  bool _om = false;
  bool _binnen = false;
  MiniKnop? _op, _druk;
  Duration? _sleepPlek;

  WidgetStand? get _stand {
    final s = _echt;
    if (s == null) return null;
    final nu = DateTime.now();
    _verwacht.removeWhere((_, v) => nu.isAfter(v.tot));
    T? van<T>(String wat) => _verwacht[wat]?.waarde as T?;
    return s.met(
      speelt: van<bool>('speelt'),
      shuffle: van<bool>('shuffle'),
      herhaal: van<RepeatMode>('herhaal'),
      volume: van<int>('volume'),
      hart: van<bool>('hart'),
      fout: _melding,
    );
  }

  void _verwachtNu(String wat, Object waarde, bool Function(WidgetStand s) klopt) {
    const geduld = Duration(milliseconds: 2500);
    _verwacht[wat] = _Verwacht(waarde, klopt, DateTime.now().add(geduld));
    Timer(geduld + const Duration(milliseconds: 20), _teken);
    _teken();
  }

  void _meld(String zin) {
    _melding = zin;
    _meldKlok?.cancel();
    _meldKlok = Timer(const Duration(milliseconds: 3500), () {
      _melding = null;
      _teken();
    });
    _teken();
  }

  Duration get _plek {
    final sleep = _sleepPlek, s = _echt;
    if (sleep != null || s == null) return sleep ?? Duration.zero;
    final ms = s.positieMs + (s.speelt ? DateTime.now().millisecondsSinceEpoch - s.op : 0);
    return Duration(milliseconds: s.duurMs > 0 ? ms.clamp(0, s.duurMs) : math.max(0, ms));
  }

  /// Wanneer de tijd weer verspringt. Kijkt er niemand, dan nog maar af en toe: elk verzet beeld houdt de videokaart
  /// wakker (gemeten: 22 W in plaats van 11 W, zelfs met een keer per tel).
  void _zetTijdKlok(WidgetStand s) {
    _tijdKlok?.cancel();
    _tijdKlok = null;
    if (!s.speelt || _teLangStil) return;
    final stap = _rust
        ? 20000
        : _draaien || _binnen
        ? 1000
        : 5000;
    _tijdKlok = Timer(Duration(milliseconds: stap - _plek.inMilliseconds % 1000 + 15), _teken);
  }

  /// Het tekenen lukte niet. Zonder dit bleef het venster zo tot er iets anders gebeurde.
  void _straksNogEens() {
    if (!open.value) return;
    _tijdKlok?.cancel();
    _tijdKlok = Timer(nogEensNa, _teken);
  }

  // ── Tekenen ───────────────────────────────────────────────────────────────

  bool _wil = false, _bezig = false;
  int _mislukt = 0;

  /// Wat er nu op het venster staat, per laag.
  final _getoond = <int, _Getoond>{};
  List<MiniKnop> _knoppen = const [];
  Object? _vormToen;
  String _nummerToen = '';

  void _teken() {
    _wil = true;
    if (!_bezig) unawaited(_lus());
  }

  Future<void> _lus() async {
    _bezig = true;
    try {
      while (_wil && open.value) {
        _wil = false;
        await _een();
      }
    } catch (e, spoor) {
      log?.call('mini: tekenen: $e\n${'$spoor'.split('\n').take(6).join('\n')}');
      _straksNogEens();
    } finally {
      _bezig = false;
    }
  }

  Future<void> _een() async {
    if (_stand == null) return;
    await _haalBeelden(_echt!);
    // Intussen kan er alweer iets anders zijn; dan komt er zo nog een ronde.
    final s = _stand;
    if (s == null || !open.value) return;
    final leeg = s.sleutel.isEmpty || _teLangStil;
    final vorm = _vorm, groot = _groot, schaal = _schaal, om = _om && !leeg, binnen = _binnen;
    final o = miniOpmaak(
      MiniInhoud(
        vorm: vorm,
        groot: groot,
        stand: s,
        kleuren: _kleuren,
        hoes: _beeldVan(s.hoes),
        schijf: _beeldVan(s.schijf),
        achter: _beeldVan(s.achter),
        klein: {
          for (final n in [for (final r in s.straks) r.hoes, for (final p in s.platen) p.hoes])
            if (n != null) n: ?_beeldVan(n),
        },
        plek: _plek,
        om: om,
        boven: _boven,
        leeg: leeg,
      ),
    );
    final kop = miniKop(vorm, groot);
    final knoppen = [if (binnen) ...kop.knoppen, ...o.knoppen];
    final lagen = [...o.lagen, ?_licht(knoppen)];

    final uit = <Map<String, Object?>>[];
    final na = <int, _Getoond>{};
    final wisselWeg = <int>[], wisselKomt = <int>[];
    final nieuweVorm = _vormToen != (vorm, groot, leeg);
    for (final l in lagen) {
      final zicht = l.z == kLaagKop ? binnen : l.zicht;
      final vak = _punten(l, schaal);
      final toen = _getoond[l.z];
      final nu = _Getoond(l.sleutel, vak, zicht, l.vak.left, l.klem);
      na[l.z] = nu;
      final beeld = toen == null || toen.sleutel != l.sleutel || toen.vak.size != vak.size;
      if (toen != null && !nieuweVorm && toen.zicht != zicht && l.z != kLaagKop) {
        (zicht ? wisselKomt : wisselWeg).add(l.z);
      }
      // De cd komt uit de hoes, en gaat er bij pauze weer in; een nieuwe cd komt er opnieuw uit.
      var dx = 0.0, dy = 0.0;
      if (const [kLaagSchaduw, kLaagSchijf, kLaagGlans].contains(l.z) && zicht && !leeg) {
        final nieuwNummer = _nummerToen != s.sleutel;
        if (vorm == MiniVorm.hoes && s.speelt && (nieuwNummer || nieuweVorm)) {
          dx = groot ? -84 : -52;
        } else if (vorm == MiniVorm.hoes && toen != null && !nieuweVorm) {
          dx = toen.links - l.vak.left;
        } else if (vorm == MiniVorm.opkomst && (nieuwNummer || nieuweVorm)) {
          groot ? dy = 150 : dx = 120;
        }
      }
      final klem = l.klem;
      if (!beeld && toen.vak == vak && toen.zicht == zicht && toen.klem == klem && dx == 0 && dy == 0) continue;
      uit.add({
        'z': l.z,
        'x': vak.left.toInt(),
        'y': vak.top.toInt(),
        'b': vak.width.toInt(),
        'h': vak.height.toInt(),
        'zicht': zicht,
        if (beeld) 'punten': await _maakLaag(l, vak, schaal),
        if (klem != null) 'klem': _vlakken([klem], schaal),
        if (dx != 0 || dy != 0) ...{
          'schuifMs': 650,
          'schuifX': (dx * schaal).round(),
          'schuifY': (dy * schaal).round(),
        },
      });
    }
    if (!open.value) return;
    final maat = o.maat;
    final cdLigt = na[kLaagSchijf]?.zicht ?? false;
    final goed = await kanaal.invokeMethod<bool>('teken', {
      'b': maat.width.round(),
      'h': maat.height.round(),
      'weg': Int32List.fromList([
        for (final z in _getoond.keys)
          if (!na.containsKey(z)) z,
      ]),
      'lagen': uit,
      if (wisselWeg.isNotEmpty && wisselKomt.isNotEmpty) ...{
        'wisselWeg': Int32List.fromList(wisselWeg),
        'wisselKomt': Int32List.fromList(wisselKomt),
        'wisselMs': 420,
      },
      // Iets ruimer dan de vorm: Windows knipt hard af, en dan rafelt de rand en is de schaduw weg.
      'vorm': _vlakken([
        for (final v in [...o.vorm, if (binnen) kop.vlak]) v.inflate(kMiniSchaduw),
      ], schaal),
      'knoppen': _vlakken([for (final k in knoppen) RRect.fromRectAndRadius(k.vak, Radius.zero)], schaal),
      'draaier': kLaagSchijf,
      'draai': _draaien && s.speelt && cdLigt,
    });
    _knoppen = knoppen;
    if (goed ?? true) {
      _mislukt = 0;
      _getoond
        ..clear()
        ..addAll(na);
      _vormToen = (vorm, groot, leeg);
      _nummerToen = s.sleutel;
      _zetTijdKlok(s);
    } else {
      // De videokaart begon opnieuw: elke laag nog eens.
      _getoond.clear();
      if (++_mislukt <= 3) {
        _wil = true;
      } else {
        log?.call('mini: Windows neemt het beeld niet aan');
        _mislukt = 0;
        _straksNogEens();
      }
    }
  }

  /// Waar een laag ligt, in hele beeldpunten. De cd precies rond zijn midden: anders waggelt hij bij het draaien.
  Rect _punten(MiniLaag l, double schaal) {
    final v = l.vak;
    if (const [kLaagSchaduw, kLaagSchijf, kLaagGlans].contains(l.z)) {
      final half = (v.width * schaal / 2).ceil() + 1;
      return Rect.fromLTWH(
        (v.center.dx * schaal).roundToDouble() - half,
        (v.center.dy * schaal).roundToDouble() - half,
        half * 2,
        half * 2,
      );
    }
    return Rect.fromLTRB(
      (v.left * schaal).floorToDouble(),
      (v.top * schaal).floorToDouble(),
      (v.right * schaal).ceilToDouble(),
      (v.bottom * schaal).ceilToDouble(),
    );
  }

  Future<Uint8List> _maakLaag(MiniLaag l, Rect vak, double schaal) async {
    final band = ui.PictureRecorder();
    final c = Canvas(band);
    if (const [kLaagSchaduw, kLaagSchijf, kLaagGlans].contains(l.z)) {
      c.translate(vak.width / 2 - l.vak.center.dx * schaal, vak.height / 2 - l.vak.center.dy * schaal);
    } else {
      c.translate(-vak.left, -vak.top);
    }
    c.scale(schaal);
    l.teken(c);
    final foto = band.endRecording();
    final beeld = await foto.toImage(vak.width.toInt(), vak.height.toInt());
    foto.dispose();
    try {
      final b = await beeld.toByteData();
      return b!.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
    } finally {
      beeld.dispose();
    }
  }

  static Int32List _vlakken(Iterable<RRect> vlakken, double s) => Int32List.fromList([
    for (final r in vlakken) ...[
      (r.left * s).round(),
      (r.top * s).round(),
      (r.right * s).round() - (r.left * s).round(),
      (r.bottom * s).round() - (r.top * s).round(),
      (r.tlRadiusX * s).round(),
    ],
  ]);

  /// Het licht op de knop onder de muis.
  MiniLaag? _licht(List<MiniKnop> knoppen) {
    final op = _druk ?? _op;
    if (op == null || !op.rond || op.id == 'speld' || op.id == 'sluit') return null;
    final k = knoppen.where((k) => k.id == op.id && k.vak.overlaps(op.vak)).firstOrNull;
    if (k == null) return null;
    final maat = math.min(k.vak.width, k.vak.height),
        vak = Rect.fromCenter(center: k.vak.center, width: maat, height: maat);
    // Op wit en op zilver donker, anders zie je het niet.
    final donker = _vorm == MiniVorm.discman && !_teLangStil || k.id == 'speel';
    final kleur = (donker ? const Color(0xFF000000) : const Color(0xFFFFFFFF)).withValues(
      alpha: _druk != null ? .24 : .13,
    );
    return MiniLaag(kLaagDruk, vak, (
      'licht',
      maat,
      kleur,
    ), (c) => c.drawCircle(vak.center, maat / 2, Paint()..color = kleur));
  }

  // ── Beelden en kleuren ────────────────────────────────────────────────────

  final _beelden = <String, ({int maat, ui.Image beeld})>{};
  MiniKleuren _kleuren = MiniKleuren.geen;
  String? _kleurenVan;
  final _kleurenAl = <String, MiniKleuren>{};

  ui.Image? _beeldVan(String? naam) => naam == null ? null : _beelden[naam]?.beeld;

  Future<void> _haalBeelden(WidgetStand s) async {
    final groot =
        ((_vorm == MiniVorm.opkomst && _groot
                    ? 430
                    : _groot
                    ? 264
                    : 252) *
                _schaal)
            .ceil();
    final wil = <String, int>{
      for (final n in [for (final r in s.straks) r.hoes, for (final p in s.platen) p.hoes])
        if (n != null) n: (112 * _schaal).ceil(),
      ?s.hoes: groot,
      ?s.schijf: groot,
      ?s.achter: groot,
    };
    // Pas hier en niet bij het tekenen: rondes lopen nooit door elkaar.
    _beelden.removeWhere((n, b) {
      if (wil.containsKey(n)) return false;
      b.beeld.dispose();
      return true;
    });
    await Future.wait([
      for (final e in wil.entries)
        if ((_beelden[e.key]?.maat ?? 0) < e.value)
          () async {
            final b = await _decodeer(e.key, e.value);
            if (b != null) _beelden[e.key] = (maat: e.value, beeld: b);
          }(),
    ]);
    final hoes = s.hoes;
    if (hoes == _kleurenVan) return;
    if (hoes == null) {
      // De hoes van een nieuw nummer kan er een tel later zijn: niet intussen naar andere kleuren.
      if (s.sleutel != _nummerToen) _kleuren = MiniKleuren.geen;
      _kleurenVan = null;
      return;
    }
    _kleurenVan = hoes;
    final al = _kleurenAl[hoes];
    if (al != null) {
      _kleuren = al;
      return;
    }
    final klaar = () async {
      final k = await kleurenVan(await File('$map/$hoes').readAsBytes());
      final rij = [...k.vlekken]..sort((a, b) => b.gewicht.compareTo(a.gewicht));
      final kl = MiniKleuren.uit([
        for (final v in rij) Color(v.kleur | 0xFF000000),
      ], grijs: k.kleur == null ? null : Color(k.kleur! | 0xFF000000));
      if (_kleurenAl.length > 20) _kleurenAl.clear();
      _kleurenAl[hoes] = kl;
      if (_kleurenVan == hoes) _kleuren = kl;
    }();
    // Meestal een paar honderdste; duurt het langer, dan komt de kleur er een ronde later bij.
    var telaat = false;
    unawaited(
      klaar.then((_) {
        if (telaat) _teken();
      }, onError: (Object e) => log?.call('mini: kleuren: $e')),
    );
    await klaar.timeout(const Duration(milliseconds: 350)).catchError((Object _) {
      telaat = true;
    });
  }

  Future<ui.Image?> _decodeer(String naam, int maat) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath('$map/$naam');
      final codec = await PaintingBinding.instance.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (b, h) {
          final k = maat / math.min(b, h);
          return k >= 1
              ? const ui.TargetImageSize()
              : ui.TargetImageSize(width: (b * k).ceil(), height: (h * k).ceil());
        },
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (e) {
      log?.call('mini: beeld $naam: $e');
      return null;
    }
  }

  // ── De muis ───────────────────────────────────────────────────────────────

  Future<Object?> _vanVenster(MethodCall c) async {
    final m = c.arguments is Map ? c.arguments as Map : const <Object?, Object?>{};
    final x = (m['x'] as num?)?.toInt() ?? 0, y = (m['y'] as num?)?.toInt() ?? 0;
    final getal = (m['getal'] as num?)?.toInt() ?? 0;
    if (c.method == 'dicht') {
      _dicht();
      return null;
    }
    if (!open.value) return null;
    final schaal = (m['schaal'] as num?)?.toDouble() ?? _schaal;
    if (schaal != _schaal) {
      _schaal = schaal;
      _getoond.clear();
      _teken();
    }
    // Op plek en niet op nummer: de rij knoppen kan net veranderd zijn terwijl Windows nog de vorige kende.
    final plek = Offset(x / _schaal, y / _schaal);
    final onder = _knoppen.where((k) => k.vak.contains(plek)).firstOrNull;
    switch (c.method) {
      case 'binnen':
        _binnen = true;
        _teken();
      case 'buiten':
        _binnen = false;
        _op = null;
        _teken();
      case 'op':
        _op = getal < 0 ? null : onder;
        _teken();
      case 'druk':
        _druk = onder;
        _sleep(plek);
        _teken();
      case 'sleep':
        _sleep(plek);
      case 'tik':
        final k = _druk;
        _druk = null;
        _op = onder;
        if (k != null && k.waarde != null) {
          _sleep(plek, van: k);
          if (k.id == 'spoel') _spoel();
        } else if (k != null && onder?.id == k.id && '${onder?.args}' == '${k.args}') {
          unawaited(_doe(k));
        }
        _teken();
      case 'los':
        _druk = null;
        _sleepPlek = null;
        _teken();
      case 'wiel':
        final v = _stand?.volume;
        if (v == null) return null;
        _wielrest += getal / 120 * kWidgetVolumeStap;
        final stap = _wielrest.truncate();
        _wielrest -= stap;
        if (stap != 0) _zetVolume(v + stap);
      case 'menu':
        await _menu(x, y);
      case 'keuze':
        await _keuze(getal);
      case 'plek':
        _x = x;
        _y = y;
        _keuzesBewaren();
      case 'rust':
        _rust = getal == 1;
        _teken();
      case 'opnieuw':
        // De videokaart begon opnieuw: Windows heeft geen enkele laag meer.
        _getoond.clear();
        _teken();
    }
    return null;
  }

  double _wielrest = 0;

  void _sleep(Offset plek, {MiniKnop? van}) {
    final k = van ?? _druk, w = k?.waarde;
    if (k == null || w == null) return;
    if (k.id == 'volume') {
      _zetVolume((w(plek) * 100).round());
    } else if (k.id == 'spoel') {
      _sleepPlek = Duration(milliseconds: (w(plek) * (_echt?.duurMs ?? 0)).round());
      _teken();
    }
  }

  void _spoel() {
    final naar = _sleepPlek;
    if (naar == null) return;
    unawaited(_knop('spoel', {'ms': naar.inMilliseconds}));
    // Tot de speler er is, blijft de plek staan waar je losliet.
    Timer(const Duration(milliseconds: 700), () {
      if (_druk == null && _sleepPlek == naar) {
        _sleepPlek = null;
        _teken();
      }
    });
  }

  int? _volumeStraks;
  bool _volumeOnderweg = false;

  /// Meteen te zien; naar de speler gaat steeds alleen de laatste stand.
  void _zetVolume(int v) {
    final doel = v.clamp(0, 100);
    if (doel == _stand?.volume) return;
    _verwachtNu('volume', doel, (s) => s.volume == doel);
    _volumeStraks = doel;
    if (_volumeOnderweg) return;
    _volumeOnderweg = true;
    unawaited(() async {
      try {
        while (_volumeStraks != null) {
          final nu = _volumeStraks!;
          _volumeStraks = null;
          await _knop('volume', {'op': nu});
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      } finally {
        _volumeOnderweg = false;
      }
    }());
  }

  Future<void> _knop(String knop, [Map<String, Object?> args = const {}]) async {
    final reden = await _terug?.call('knop', {'knop': knop, ...args});
    if (reden is! String || !open.value) return;
    if (reden == kWidgetWilScherm) {
      await toonApp();
      await _terug?.call('knop', {'knop': knop, ...args, 'open': true});
    } else {
      _verwacht.clear();
      _meld(reden);
    }
  }

  Future<void> _doe(MiniKnop k) async {
    final s = _stand;
    if (s == null) return;
    switch (k.id) {
      case 'sluit':
        await sluit();
      case 'speld':
        await _zetBoven(!_boven);
      case 'open':
        await toonApp();
      case 'omdraaien':
        _om = !_om;
        _teken();
      case 'speel':
        final doel = !s.speelt;
        _verwachtNu('speelt', doel, (n) => n.speelt == doel);
        await _knop(doel ? 'speel' : 'pauze');
      case 'verder':
        await _knop('speel');
      case 'shuffle':
        final doel = !s.shuffle;
        _verwachtNu('shuffle', doel, (n) => n.shuffle == doel);
        await _knop('shuffle');
      case 'herhaal':
        final doel = switch (s.herhaal) {
          RepeatMode.off => RepeatMode.all,
          RepeatMode.all => RepeatMode.one,
          RepeatMode.one => RepeatMode.off,
        };
        _verwachtNu('herhaal', doel, (n) => n.herhaal == doel);
        await _knop('herhaal');
      case 'hart':
        final doel = !(s.hart ?? false);
        _verwachtNu('hart', doel, (n) => n.hart == doel);
        await _knop('hart');
      case 'zachter' || 'harder':
        _zetVolume((s.volume ?? 0) + (k.id == 'harder' ? kWidgetVolumeStap : -kWidgetVolumeStap));
      case 'zones':
        // Het zoneblad staat in de app.
        await toonApp();
        await _knop('zones', {'open': true});
      default:
        await _knop(k.id, k.args);
    }
  }

  Future<void> _zetBoven(bool aan) async {
    _boven = aan;
    _keuzesBewaren();
    await kanaal.invokeMethod<void>('boven', {'aan': aan});
    _teken();
  }

  // ── Het menu ──────────────────────────────────────────────────────────────

  static const _klein = 6, _grootId = 7, _bovenId = 8, _draaiId = 9, _openId = 10, _sluitId = 11;

  Future<void> _menu(int x, int y) => kanaal.invokeMethod<void>('menu', {
    'x': x,
    'y': y,
    'keuzes': [
      for (final v in MiniVorm.values) {'id': v.index + 1, 'tekst': v.naam, 'aan': v == _vorm},
      {'id': 0},
      {'id': _klein, 'tekst': 'Klein', 'aan': !_groot},
      {'id': _grootId, 'tekst': 'Groot', 'aan': _groot},
      {'id': 0},
      {'id': _bovenId, 'tekst': 'Altijd bovenop', 'aan': _boven},
      {'id': _draaiId, 'tekst': 'Cd laten draaien', 'aan': _draaien},
      {'id': 0},
      {'id': _openId, 'tekst': 'DebridMusic openen'},
      {'id': _sluitId, 'tekst': 'Mini-speler sluiten'},
    ],
  });

  Future<void> _keuze(int id) async {
    switch (id) {
      case >= 1 && <= 5:
        await kies(vorm: MiniVorm.values[id - 1]);
      case _klein || _grootId:
        await kies(groot: id == _grootId);
      case _bovenId:
        await _zetBoven(!_boven);
      case _draaiId:
        _draaien = !_draaien;
        _keuzesBewaren();
        _teken();
      case _openId:
        await toonApp();
      case _sluitId:
        await sluit();
    }
  }

  Future<void> kies({MiniVorm? vorm, bool? groot}) async {
    _vorm = vorm ?? _vorm;
    _groot = groot ?? _groot;
    _om = false;
    _op = _druk = null;
    _keuzesBewaren();
    _teken();
    // De grote balk toont wat er straks komt; daar vraagt de brug anders niet naar.
    await _terug?.call('aantal', _aantal);
  }
}

class _Verwacht {
  const _Verwacht(this.waarde, this.klopt, this.tot);
  final Object waarde;
  final bool Function(WidgetStand s) klopt;
  final DateTime tot;
}

class _Getoond {
  const _Getoond(this.sleutel, this.vak, this.zicht, this.links, this.klem);
  final Object sleutel;
  final Rect vak;
  final bool zicht;
  final double links;
  final RRect? klem;
}
