/// De muziekwidgets op het startscherm van de gsm (Saber, 28-12-2026): wat er speelt naar het toestel, en de knoppen
/// terug. Tekenen en bewaren doet Kotlin (`android/…/widget/`); de cd draait de launcher zelf, zonder deze app.
///
/// **Zuinig.** Staat er geen widget, dan gebeurt er niets: geen beelden, geen bestanden, geen bericht. Staat er wel een,
/// dan gaat alleen een echte wijziging over het kanaal. De lopende tijd telt de widget zelf ([standVeranderd]).
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'player.dart' show NowPlayingSource, RepeatMode;
import 'volgbron.dart' show Afstandsvolume;
import 'widget_stand.dart';

/// De cd-scan en de achterkant van een plaat, voor zover ze er al zijn. [vinyl]: zonder scan een zwarte plaat tekenen.
class WidgetScans {
  const WidgetScans({this.schijf, this.achter, this.vinyl = false});
  final Uint8List? schijf, achter;
  final bool vinyl;
}

/// Zoveel zachter of harder met één tik op − of +, voor een zone. De gsm zelf neemt zijn eigen stap (Kotlin).
const kWidgetVolumeStap = 5;

/// Het antwoord van een knop die alleen met de app in beeld kan: dan opent het toestel de app (Kotlin, `WidgetKnop`).
const kWidgetWilScherm = 'scherm';

class WidgetBrug {
  WidgetBrug({
    required this.bron,
    required this.bezig,
    required this.hoesVan,
    required this.scansVan,
    required this.hart,
    required this.waar,
    required this.straks,
    required this.radio,
    required this.platen,
    required this.opdracht,
    this.log,
    this.rust = const Duration(milliseconds: 200),
    this.wachtOpNummer = const Duration(seconds: 8),
  });

  /// Wat het vergrendelscherm ook volgt: dit toestel, of de gekozen zone.
  final NowPlayingSource bron;

  /// Een wissel tussen twee nummers of een onderbreking: het vergrendelscherm heet dat "speelt", en de cd loopt dan ook
  /// niet uit.
  final bool Function() bezig;
  final Uint8List? Function(Track t) hoesVan;

  /// De scans, zodra er iets is en nog eens als er meer komt. Hoogstens één abonnement: dat van het nummer van nu.
  final Stream<WidgetScans> Function(Track t) scansVan;
  final bool? Function(Track t) hart;
  final String? Function() waar;

  /// Wat er straks komt, met de nummers erbij voor hun hoes. Alleen gevraagd als een widget het toont: voor een zone haalt
  /// dit haar wachtrij op.
  final ({List<StraksRegel> regels, List<Track?> nummers}) Function() straks;
  final bool Function() radio;
  final List<Album> Function() platen;

  /// Een knop die de app zelf moet doen (`hart`, `radio`, `straks`, `plaat`, `schud`). Null, of waarom het niet kon.
  final Future<String?> Function(String knop, Map<String, Object?> args) opdracht;
  final void Function(String regel)? log;
  final Duration rust, wachtOpNummer;

  static const _kanaal = MethodChannel('debridmusic/widget');

  String? _map;
  int _aantal = 0;
  bool _wilStraks = false;

  WidgetStand? _laatst;
  bool _dwing = false;
  Timer? _klok;
  bool _maakt = false, _nogEens = false;
  int _vorigeKeer = 0;

  Track? _nummer;
  String _sleutel = '';
  String? _hoes, _schijf, _achter;
  Uint8List? _hoesVan;
  bool _vinyl = false;
  StreamSubscription<WidgetScans>? _scans;
  List<WidgetPlaat> _platen = const [];
  Set<String> _vorigeBestanden = const {};

  /// Beelden die al in de map staan, per lijst bytes: hetzelfde beeld wordt niet nog eens gerekend of geschreven.
  final Map<Uint8List, String> _geschreven = Map.identity();

  Future<void> start() async {
    _kanaal.setMethodCallHandler(_vanToestel);
    bron.addListener(kijk);
    try {
      _neem(await _kanaal.invokeMapMethod<String, Object?>('klaar'));
    } on MissingPluginException {
      // Het toestel sluit het kanaal nog aan en meldt zich dan zelf ('aantal').
    } catch (e) {
      log?.call('klaar: $e');
    }
  }

  void _neem(Map<String, Object?>? m) {
    if (m == null) return;
    _map = m['map'] as String? ?? _map;
    final voor = _aantal, straksVoor = _wilStraks;
    _aantal = (m['aantal'] as num?)?.toInt() ?? 0;
    _wilStraks = m['straks'] == true;
    if (_aantal == 0) {
      _klok?.cancel();
      _klok = null;
      unawaited(_scans?.cancel());
      _scans = null;
      _nummer = null;
      _sleutel = '';
      _hoesVan = null;
      _laatst = null;
      _platen = const [];
      _geschreven.clear();
    } else if (voor == 0 || straksVoor != _wilStraks) {
      _dwing = true;
      kijk();
    }
  }

  /// Er veranderde iets: bekijk of de widget het moet weten. Meteen als het even stil was, anders na [rust].
  void kijk() {
    if (_aantal == 0 || _map == null || _klok != null) return;
    final nu = DateTime.now().millisecondsSinceEpoch;
    final nog = rust.inMilliseconds - (nu - _vorigeKeer);
    _klok = Timer(Duration(milliseconds: nog.clamp(0, rust.inMilliseconds)), () {
      _klok = null;
      unawaited(_maak());
    });
  }

  Future<void> _maak() async {
    if (_maakt) {
      _nogEens = true;
      return;
    }
    _maakt = true;
    try {
      final s = await _stand();
      if (_aantal == 0 || !(_dwing || standVeranderd(_laatst, s))) return;
      _dwing = false;
      _laatst = s;
      _vorigeKeer = DateTime.now().millisecondsSinceEpoch;
      await _kanaal.invokeMethod<void>('stand', s.toMap());
      await _ruimOp(s);
    } on MissingPluginException {
      _laatst = null;
    } catch (e) {
      log?.call('stand: $e');
    } finally {
      _maakt = false;
      if (_nogEens) {
        _nogEens = false;
        kijk();
      }
    }
  }

  Future<WidgetStand> _stand() async {
    final t = bron.current;
    if (!identical(t, _nummer)) {
      // Een verse catalogus geeft hetzelfde nummer een nieuw object: dan blijven de scans staan.
      final sleutel = t == null ? '' : nummerSleutel(t);
      _nummer = t;
      if (sleutel != _sleutel) await _nieuwNummer(t, sleutel);
    }
    // De hoes kan later komen, of een betere worden.
    final hoes = t == null ? null : hoesVan(t) ?? bron.currentCover;
    if (hoes != null && !identical(hoes, _hoesVan)) {
      _hoesVan = hoes;
      _hoes = await _schrijf(hoes) ?? _hoes;
    }
    var regels = const <StraksRegel>[];
    if (_wilStraks && t != null) {
      final s = straks();
      regels = [
        for (var i = 0; i < s.regels.length; i++)
          StraksRegel(
              plek: s.regels[i].plek,
              titel: s.regels[i].titel,
              artiest: s.regels[i].artiest,
              hoes: i < s.nummers.length && s.nummers[i] != null ? await _schrijf(hoesVan(s.nummers[i]!)) : null),
      ];
    }
    final b = bron;
    return WidgetStand(
      sleutel: _sleutel,
      titel: t?.title ?? '',
      artiest: t?.artist ?? '',
      album: t?.album ?? '',
      speelt: t != null && (bron.speeltErgens || bezig()),
      positieMs: bron.positieErgens.inMilliseconds,
      duurMs: bron.duurErgens.inMilliseconds,
      op: DateTime.now().millisecondsSinceEpoch,
      shuffle: bron.shuffle,
      herhaal: bron.repeat,
      volume: b is Afstandsvolume ? (b as Afstandsvolume).afstandsvolume : null,
      hart: t == null ? null : hart(t),
      waar: waar(),
      radio: radio(),
      vinyl: _vinyl,
      hoes: _hoes,
      schijf: _schijf,
      achter: _achter,
      straks: regels,
      platen: _platen,
    );
  }

  Future<void> _nieuwNummer(Track? t, String sleutel) async {
    _sleutel = sleutel;
    _hoes = _schijf = _achter = null;
    _hoesVan = null;
    _vinyl = false;
    unawaited(_scans?.cancel());
    _scans = null;
    _platen = [
      for (final al in platen())
        WidgetPlaat(
            sleutel: plaatSleutel(al),
            titel: al.title,
            hoes: al.tracks.isEmpty ? null : await _schrijf(hoesVan(al.tracks.first))),
    ];
    if (t == null) return;
    _scans =
        scansVan(t).listen((s) => unawaited(_neemScans(sleutel, s)), onError: (Object e) => log?.call('scans: $e'));
  }

  Future<void> _neemScans(String sleutel, WidgetScans s) async {
    final schijf = await _schrijf(s.schijf), achter = await _schrijf(s.achter);
    if (sleutel != _sleutel) return;
    _schijf = schijf ?? _schijf;
    _achter = achter ?? _achter;
    _vinyl = s.vinyl;
    if (_maakt) {
      _nogEens = true;
    } else {
      kijk();
    }
  }

  /// Een beeld in de map van de widget, genoemd naar zijn inhoud: dezelfde hoes is hetzelfde bestand.
  Future<String?> _schrijf(Uint8List? bytes) async {
    final map = _map;
    if (bytes == null || bytes.length < 100 || map == null) return null;
    final al = _geschreven[bytes];
    if (al != null) return al;
    final naam = md5.convert(bytes).toString().substring(0, 16);
    final f = File('$map/$naam');
    try {
      if (!await f.exists()) {
        final half = File('$map/$naam.half');
        await half.writeAsBytes(bytes, flush: false);
        await half.rename(f.path);
      }
    } catch (e) {
      log?.call('beeld: $e');
      return null;
    }
    _geschreven[bytes] = naam;
    return naam;
  }

  /// Weg wat noch deze stand, noch die ervoor toont: het toestel kan de vorige nog aan het tekenen zijn.
  Future<void> _ruimOp(WidgetStand s) async {
    final nu = {s.hoes, s.schijf, s.achter, for (final r in s.straks) r.hoes, for (final p in s.platen) p.hoes}
        .whereType<String>()
        .toSet();
    final houden = {...nu, ..._vorigeBestanden};
    if (!setEquals(nu, _vorigeBestanden)) {
      _geschreven.removeWhere((_, naam) => !houden.contains(naam));
      try {
        await for (final f in Directory(_map!).list()) {
          if (f is File && !houden.contains(f.uri.pathSegments.last)) await f.delete();
        }
      } catch (e) {
        log?.call('opruimen: $e');
      }
    }
    _vorigeBestanden = nu;
  }

  // ── Terug: de knoppen ──────────────────────────────────────────────────────

  Future<Object?> _vanToestel(MethodCall c) async {
    final args = c.arguments is Map ? Map<String, Object?>.from(c.arguments as Map) : const <String, Object?>{};
    switch (c.method) {
      case 'aantal':
        _neem(args);
        return null;
      case 'knop':
        final knop = '${args['knop']}';
        String? reden;
        try {
          reden = await _knop(knop, args);
        } catch (e) {
          reden = 'Dat lukte niet';
          log?.call('$knop: $e');
        }
        // Altijd de echte stand erachteraan: het toestel toonde misschien al wat het verwachtte.
        _dwing = true;
        kijk();
        return reden;
    }
    throw MissingPluginException();
  }

  Future<String?> _knop(String knop, Map<String, Object?> args) async {
    switch (knop) {
      case 'speel':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        bron.speelAf();
      case 'pauze':
        bron.pauzeer();
      case 'volgende':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        await bron.next();
      case 'vorige':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        await bron.prev();
      case 'shuffle':
        bron.zetShuffle(!bron.shuffle);
      case 'herhaal':
        bron.zetHerhaal(switch (bron.repeat) {
          RepeatMode.off => RepeatMode.all,
          RepeatMode.all => RepeatMode.one,
          RepeatMode.one => RepeatMode.off,
        });
      case 'volume' || 'harder' || 'zachter':
        final b = bron;
        final nu = b is Afstandsvolume ? (b as Afstandsvolume).afstandsvolume : null;
        if (nu == null) return 'Dat regelt de gsm zelf';
        (b as Afstandsvolume).zetAfstandsvolume(switch (knop) {
          'harder' => nu + kWidgetVolumeStap,
          'zachter' => nu - kWidgetVolumeStap,
          _ => volumeNaTik(nu, (args['vakje'] as num?)?.toInt() ?? 0),
        }
            .clamp(0, 100));
      default:
        return opdracht(knop, args);
    }
    return null;
  }

  /// De app start net, door een tik op de widget: de wachtrij van de vorige keer komt nog terug.
  Future<bool> _nummerKlaar() async {
    if (bron.current != null) return true;
    final klaar = Completer<bool>();
    void zie() {
      if (bron.current != null && !klaar.isCompleted) klaar.complete(true);
    }

    bron.addListener(zie);
    final t = Timer(wachtOpNummer, () {
      if (!klaar.isCompleted) klaar.complete(false);
    });
    try {
      return await klaar.future;
    } finally {
      t.cancel();
      bron.removeListener(zie);
    }
  }
}
