/// De muziekwidgets op het startscherm van de gsm (Saber, 28-12-2026): wat er speelt naar het toestel, en de knoppen
/// terug. Tekenen en bewaren doet Kotlin (`android/…/widget/`); de cd draait de launcher zelf, zonder deze app.
///
/// **Zuinig.** Staat er geen widget, dan gebeurt er niets: geen beelden, geen bestanden, geen bericht. Staat er wel
/// een, dan gaat alleen een echte wijziging over het kanaal. De lopende tijd telt de widget zelf ([standVeranderd]).
///
/// De mini-speler op de pc is ook zo'n widget: dan is [WidgetKant] zijn venstertje (mini/mini_venster.dart).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' show min;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'player.dart' show NowPlayingSource, RepeatMode;
import 'opdracht_herkomst.dart';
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

/// De andere kant van de brug: wie de stand toont en de knoppen terugstuurt.
abstract interface class WidgetKant {
  /// Voortaan komt alles van de andere kant bij [terug]: 'aantal' (hoeveel widgets er staan, en waar hun beelden horen)
  /// en 'knop' (geeft null, of waarom het niet kon). Geeft wat er nu staat, of null als dat later komt.
  Future<Map<String, Object?>?> klaar(Future<Object?> Function(String wat, Map<String, Object?> args) terug);
  Future<void> stand(WidgetStand s);
}

/// Het startscherm van de gsm (Kotlin).
class KanaalKant implements WidgetKant {
  const KanaalKant();
  static const _kanaal = MethodChannel('debridmusic/widget');

  @override
  Future<Map<String, Object?>?> klaar(Future<Object?> Function(String wat, Map<String, Object?> args) terug) {
    _kanaal.setMethodCallHandler((c) =>
        terug(c.method, c.arguments is Map ? Map<String, Object?>.from(c.arguments as Map) : const {}));
    return _kanaal.invokeMapMethod<String, Object?>('klaar');
  }

  @override
  Future<void> stand(WidgetStand s) => _kanaal.invokeMethod<void>('stand', s.toMap());
}

class WidgetBrug {
  WidgetBrug({
    required this.bron,
    required this.bezig,
    required this.hoesVan,
    required this.scansVan,
    required this.hart,
    required this.waar,
    required this.fout,
    required this.volume,
    required this.zetVolume,
    required this.druk,
    required this.zoneKlaar,
    required this.straks,
    required this.radio,
    required this.platen,
    required this.opdracht,
    this.vraagVers,
    this.kant = const KanaalKant(),
    this.log,
    this.rust = const Duration(milliseconds: 200),
    this.wachtOpNummer = const Duration(seconds: 8),
    this.wachtOpBeeld = const Duration(seconds: 5),
  });

  /// Wat het vergrendelscherm ook volgt: dit toestel, of de gekozen zone.
  final NowPlayingSource bron;

  /// Een wissel tussen twee nummers of een onderbreking: het vergrendelscherm heet dat "speelt", en de cd loopt dan ook
  /// niet uit. En een zone die speelt terwijl het vergrendelscherm nog wacht (`Volgbron.klinkt`).
  final bool Function() bezig;
  final Uint8List? Function(Track t) hoesVan;

  /// De scans, zodra er iets is en nog eens als er meer komt. Hoogstens één abonnement: dat van het nummer van nu.
  final Stream<WidgetScans> Function(Track t) scansVan;
  final bool? Function(Track t) hart;
  final String? Function() waar, fout;

  /// Het volume van de zone of de speaker die je hoort (0–100), of null: dan regelt de gsm het zelf.
  final int? Function() volume;
  final void Function(int v) zetVolume;

  /// Er werd op een knop gedrukt, nog voor er iets gebeurt (`Volgbron.druk`).
  final void Function() druk;

  /// Klaar zodra vaststaat welke speaker er gekozen is (`GekozenZone.wachtOpKeuze`). Tot dan blijft op de widget
  /// staan wat er stond, en wacht een knop.
  final Future<void> Function() zoneKlaar;
  bool _zoneBekend = false;

  /// Wat er straks komt, met de nummers erbij voor hun hoes. Alleen gevraagd als een widget het toont: voor een zone
  /// haalt dit haar wachtrij op.
  final ({List<StraksRegel> regels, List<Track?> nummers}) Function() straks;
  final bool Function() radio;
  final List<Album> Function() platen;

  /// Een knop die de app zelf moet doen (`hart`, `radio`, `straks`, `plaat`, `schud`). Null, of waarom het niet kon.
  final Future<String?> Function(String knop, Map<String, Object?> args) opdracht;
  final WidgetKant kant;
  final void Function(String regel)? log;
  final Duration rust, wachtOpNummer, wachtOpBeeld;

  /// Vraag de pc wat de gekozen speaker nu speelt. Zie [_ververs].
  final Future<void> Function()? vraagVers;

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
  List<Album> _gekozen = const [];
  List<WidgetPlaat> _platen = const [];
  Set<String> _vorigeBestanden = const {};

  /// Beelden die al in de map staan, per lijst bytes: hetzelfde beeld wordt niet nog eens gerekend of geschreven.
  final Map<Uint8List, String> _geschreven = Map.identity();

  Future<void> start() async {
    bron.addListener(kijk);
    try {
      _neem(await kant.klaar(_vanToestel));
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
      _gekozen = const [];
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
      // Speelt dit toestel zelf, dan gaat het sowieso daarover.
      if (!_zoneBekend && !bron.speeltErgens && !bezig()) await zoneKlaar();
      _zoneBekend = true;
      final s = await _stand();
      if (_aantal == 0 || !(_dwing || standVeranderd(_laatst, s))) return;
      _dwing = false;
      _laatst = s;
      _vorigeKeer = DateTime.now().millisecondsSinceEpoch;
      await kant.stand(s);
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
    await _verversPlaten(speeltNiets: t == null);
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
    final f = _foutVan(sleutel: _sleutel);
    return WidgetStand(
      sleutel: _sleutel,
      titel: t?.title ?? '',
      artiest: t?.artist ?? '',
      album: t?.album ?? '',
      // Een speaker die een opdracht weigert, speelt gewoon verder; de gsm met een fout geeft geen geluid.
      speelt: t != null && (bron.speeltErgens || bezig()) && (f == null || waar() != null),
      positieMs: bron.positieErgens.inMilliseconds,
      duurMs: bron.duurErgens.inMilliseconds,
      op: DateTime.now().millisecondsSinceEpoch,
      shuffle: bron.shuffle,
      herhaal: bron.repeat,
      volume: volume(),
      hart: t == null ? null : hart(t),
      waar: waar(),
      fout: f,
      radio: radio(),
      vinyl: _vinyl,
      hoes: _hoes,
      schijf: _schijf,
      achter: _achter,
      straks: regels,
      platen: _platen,
    );
  }

  String? _fout;
  String _foutBij = '';
  int _foutPlek = 0;

  /// De fout van nu. Bij elke nieuwe poging wist de speler de zijne even; hier blijft ze staan tot de muziek echt
  /// loopt, anders gaat de cd bij elke poging draaien en weer stil.
  String? _foutVan({required String sleutel}) {
    final nu = korteFout(fout()), plek = bron.positieErgens.inMilliseconds;
    if (nu == null && _fout != null && _foutBij == sleutel && waar() == null) {
      // Een nieuwe poging begint weer vooraan.
      _foutPlek = min(_foutPlek, plek);
      if (bron.speeltErgens && plek - _foutPlek < 500) return _fout;
    }
    _fout = nu;
    _foutBij = sleutel;
    _foutPlek = plek;
    return nu;
  }

  Future<void> _nieuwNummer(Track? t, String sleutel) async {
    _sleutel = sleutel;
    _hoes = _schijf = _achter = null;
    _hoesVan = null;
    _vinyl = false;
    unawaited(_scans?.cancel());
    _scans = null;
    _gekozen = const [];
    if (t == null) return;
    _scans =
        scansVan(t).listen((s) => unawaited(_neemScans(sleutel, s)), onError: (Object e) => log?.call('scans: $e'));
  }

  /// De laatste platen, voor als er niets speelt. Opnieuw gekozen bij elk nummer en zolang er niets speelt: na een
  /// verse start is de bibliotheek er later dan de widget. Speelt er iets, dan alleen nog de hoezen die er niet waren.
  Future<void> _verversPlaten({required bool speeltNiets}) async {
    if (speeltNiets || _gekozen.isEmpty) {
      _gekozen = platen();
    } else if (_platen.every((p) => p.hoes != null)) {
      return;
    }
    _platen = [
      for (final al in _gekozen)
        WidgetPlaat(
            sleutel: plaatSleutel(al),
            titel: al.title,
            hoes: al.tracks.isEmpty ? null : await _schrijf(hoesVan(al.tracks.first))),
    ];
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
    _vers.add(naam);
    final klaar = await (_schrijft[naam] ??= _naarSchijf('$map/$naam', bytes).whenComplete(() {
      // Geen pijl: `remove` geeft deze zelfde future terug, en dan wacht hij op zichzelf.
      _schrijft.remove(naam);
    }));
    if (!klaar) return null;
    _geschreven[bytes] = naam;
    return naam;
  }

  /// Wat nu geschreven wordt: hetzelfde beeld komt soms van twee kanten tegelijk.
  final _schrijft = <String, Future<bool>>{};

  /// Wat er kwam sinds het vorige opruimen: dat staat nog in geen stand, en mag dus niet als oud weg.
  var _vers = <String>{};

  Future<bool> _naarSchijf(String pad, Uint8List bytes) async {
    try {
      if (!await File(pad).exists()) {
        final half = File('$pad.half');
        await half.writeAsBytes(bytes, flush: false);
        await half.rename(pad);
      }
      return true;
    } catch (e) {
      log?.call('beeld: $e');
      return false;
    }
  }

  /// Weg wat noch deze stand, noch die ervoor toont: het toestel kan de vorige nog aan het tekenen zijn.
  Future<void> _ruimOp(WidgetStand s) async {
    final nu = {s.hoes, s.schijf, s.achter, for (final r in s.straks) r.hoes, for (final p in s.platen) p.hoes}
        .whereType<String>()
        .toSet();
    if (!setEquals(nu, _vorigeBestanden)) {
      final houden = {...nu, ..._vorigeBestanden, ..._vers};
      _vers = {};
      bool blijft(String naam) => houden.contains(naam) || _vers.contains(naam);
      _geschreven.removeWhere((_, naam) => !blijft(naam));
      try {
        await for (final f in Directory(_map!).list()) {
          if (f is File && !blijft(f.uri.pathSegments.last.split('.').first)) await f.delete();
        }
      } catch (e) {
        log?.call('opruimen: $e');
      }
    }
    _vorigeBestanden = nu;
  }

  // ── Terug: de knoppen ──────────────────────────────────────────────────────

  Future<Object?> _vanToestel(String wat, Map<String, Object?> args) async {
    switch (wat) {
      case 'aantal':
        _neem(args);
        return null;
      case 'knop':
        final knop = '${args['knop']}';
        if (knop == 'ververs') {
          await _ververs();
          return null;
        }
        String? reden;
        try {
          await zoneKlaar();
          druk();
          reden = await vanKant(Opdrachtkant.widget, () => _knop(knop, args));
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

  /// De widget vraagt of het nog klopt. Speelt de muziek op een speaker en staat de app niet open, dan bevriest
  /// Android haar, en hoort ze niets meer. Eerst de pc, dan de stand, en pas antwoorden als die bij het toestel is:
  /// daarna staat de app weer stil. Geen druk van jou, en geen pc is geen melding.
  Future<void> _ververs() async {
    final was = _sleutel;
    try {
      await zoneKlaar();
      await vraagVers?.call();
    } catch (e) {
      log?.call('ververs: $e');
    }
    kijk();
    final tot = Stopwatch()..start();
    // De beelden van een nieuw nummer komen even later; bij hetzelfde nummer waren ze er al.
    bool nog() => _klok != null || _maakt || _sleutel != was && _nummer != null && (_hoes == null || _schijf == null);
    while (_aantal > 0 && nog() && tot.elapsed < wachtOpBeeld) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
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
      // Ook deze wachten: de rij van de vorige keer brengt haar eigen shuffle en herhalen mee.
      case 'shuffle':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        bron.zetShuffle(!bron.shuffle);
      case 'herhaal':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        bron.zetHerhaal(switch (bron.repeat) {
          RepeatMode.off => RepeatMode.all,
          RepeatMode.all => RepeatMode.one,
          RepeatMode.one => RepeatMode.off,
        });
      case 'spoel':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        bron.seek(Duration(milliseconds: (args['ms'] as num).toInt()));
      case 'volume' || 'harder' || 'zachter':
        final nu = volume();
        if (nu == null) return 'Dat regelt de gsm zelf';
        // Een schuif zegt precies hoe hard; een vakje op de widget niet ([volumeNaTik]).
        final op = args['op'] as num?;
        zetVolume(switch (knop) {
          'volume' when op != null => op.round(),
          'harder' => nu + kWidgetVolumeStap,
          'zachter' => nu - kWidgetVolumeStap,
          _ => volumeNaTik(nu, (args['vakje'] as num?)?.toInt() ?? 0),
        }
            .clamp(0, 100));
      case 'hart' || 'straks':
        if (!await _nummerKlaar()) return 'Er staat niets klaar';
        return opdracht(knop, args);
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
