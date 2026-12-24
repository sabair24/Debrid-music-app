/// Verder luisteren op een ander toestel (Saber, 17-10-2026: "ik wil ook als music afspeelt op pc,
/// in ik ga op men mac, gsm, ipad of shield, dat die hervat waar ik zat").
///
/// **Wat hij koos.** Opent hij de app op een ander toestel terwijl er ergens iets speelt, dan staat er
/// een balk: "Speelt op de pc: Be My Lover — La Bouche · Hier verder luisteren". Eén klik (op de tv:
/// OK) en dit toestel speelt verder op dezelfde plek in het nummer, met dezelfde wachtrij, shuffle en
/// herhalen; het toestel waar het vandaan kwam pauzeert. Het werkt van elk toestel naar elk, en ook
/// als het al gepauzeerd staat ("Verder waar je was"), tot een dag oud. Op de pc staat daarnaast
/// "Speel op …" om het naar een ander toestel te sturen.
///
/// **Hoe.** Elk toestel meldt wat het speelt aan de pc (de op `progress` in de gedeelde staat, zie
/// `lan/state_store.dart`). Elk toestel kijkt naar die stand: de pc meteen (hij houdt hem zelf bij),
/// een gsm, iPad, Mac of Shield elke [kVerderKijk]. Neemt een toestel over, dan meldt het zijn eerste
/// stand met `overname` = het toestel waar het vandaan kwam; dat toestel ziet zichzelf genoemd en
/// pauzeert ([moetPauzeren]). Een verzoek van de pc ("Speel op …") is een op `verzoek` met het
/// toestel dat moet overnemen ([verzoekVoorMij]).
///
/// De regels staan los van de app als zuivere functies, zodat een toets ze kan narekenen.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart' show Track;
import 'player.dart' show RepeatMode;

/// Hoe vaak een toestel (niet de pc) naar de stand kijkt.
const kVerderKijk = Duration(seconds: 4);

/// Hoe vaak zolang de lijn met de zones open staat: die brengt elke stand meteen (zie `zone_lijst.dart`),
/// dus kijken is alleen nog een vangnet.
const kVerderKijkMetLijn = Duration(seconds: 30);

/// Een melding van "speelt" die ouder is dan dit, is een toestel dat weg is of slaapt: dan bieden we
/// hem aan als "verder waar je was", niet als "speelt op". Een spelend toestel meldt elke vijf seconden.
const kVerderSpeeltNog = Duration(seconds: 30);

/// Ouder dan een dag biedt niemand meer aan (Saber: "na een dag niet meer").
const kVerderTotEenDag = Duration(hours: 24);

/// Wat een ander toestel speelt of speelde.
@immutable
class VerderAanbod {
  const VerderAanbod({
    required this.toestel,
    required this.toestelNaam,
    required this.rij,
    required this.index,
    required this.positie,
    required this.speelde,
    required this.opMs,
    this.shuffle = false,
    this.herhaal = RepeatMode.off,
    this.radioArtiest,
    this.radioLijst,
    this.radioGehoord = const [],
  });

  /// Speelde er een radio: rond welke artiest. Dan start dit toestel dezelfde radio, met [nummer]
  /// eerst. Null zonder radio.
  final String? radioArtiest;

  /// Speelde er een AI-lijst (ai_lijst.dart): haar id. Dan gaat dit toestel met die lijst verder, en haalt het zelf wat
  /// nog ontbreekt; [rij] is alleen wat er al klaarstond (24-12-2026). Null: geen lijst.
  final String? radioLijst;

  /// Wat van die lijst al klonk vóór [rij] begon (gedeelde id's), in een zone waar ze eerder speelde.
  final List<String> radioGehoord;

  final String toestel;
  final String toestelNaam;
  final List<Track> rij;
  final int index;
  final Duration positie;

  /// Speelde het nog toen het gemeld werd (en is die melding vers)?
  final bool speelde;

  /// Wanneer het gemeld werd, in milliseconden sinds 1970 (klok van de pc).
  final int opMs;
  final bool shuffle;
  final RepeatMode herhaal;

  Track get nummer => rij[index];

  /// Waarmee een weggeklikt aanbod weggeklikt blijft: hetzelfde toestel en hetzelfde nummer.
  String get sleutel => '$toestel|${nummer.path}';
}

/// Uit de gemelde stand [p] (de json van `PlaybackProgress`) het aanbod voor dit toestel, of null.
///
/// Geen aanbod van jezelf, niet als je zelf iets speelt, niet ouder dan een dag, en niet als het
/// weggeklikt is ([afgewezen]). [nummer] vertaalt een id van de pc naar een nummer hier; ids die hier
/// niet bestaan vallen uit de rij, en blijft het nummer zelf onvindbaar dan is er geen aanbod.
VerderAanbod? aanbodUit(
  Map<String, dynamic>? p, {
  required String mijnId,
  required int nuMs,
  required bool ikSpeel,
  required Track? Function(String id) nummer,
  Set<String> afgewezen = const {},
}) {
  if (p == null || ikSpeel) return null;
  final id = (p['trackId'] ?? '') as String;
  final van = (p['deviceId'] ?? '') as String;
  if (id.isEmpty || van.isEmpty || van == mijnId) return null;
  final op = (p['updatedAt'] as num?)?.toInt() ?? 0;
  final oud = nuMs - op;
  if (op <= 0 || oud > kVerderTotEenDag.inMilliseconds) return null;
  final speelde = p['playing'] == true && oud <= kVerderSpeeltNog.inMilliseconds;

  final ids = [for (final x in (p['queue'] as List? ?? const [])) x.toString()];
  final gemeld = (p['index'] as num?)?.toInt() ?? 0;
  final rij = <Track>[];
  var index = -1;
  for (var i = 0; i < ids.length; i++) {
    final t = ids[i].isEmpty ? null : nummer(ids[i]);
    if (t == null) continue;
    if (i == gemeld && ids[i] == id) index = rij.length;
    rij.add(t);
  }
  if (index < 0) {
    // De rij klopte niet met het nummer (of was leeg): dan alleen het nummer zelf.
    final t = nummer(id);
    if (t == null) return null;
    rij
      ..clear()
      ..add(t);
    index = 0;
  }
  final herhaal = switch (p['repeat']) {
    'all' => RepeatMode.all,
    'one' => RepeatMode.one,
    _ => RepeatMode.off,
  };
  final a = VerderAanbod(
    toestel: van,
    toestelNaam: (p['deviceName'] ?? '') as String,
    rij: rij,
    index: index,
    positie: Duration(milliseconds: (p['positionMs'] as num?)?.toInt() ?? 0),
    speelde: speelde,
    opMs: op,
    shuffle: p['shuffle'] == true,
    herhaal: herhaal,
    radioArtiest: switch ((p['radio'] as Map?)?['artiest']) {
      final String r when r.trim().isNotEmpty => r,
      _ => null,
    },
    radioLijst: switch ((p['radio'] as Map?)?['lijst']) {
      final String l when l.isNotEmpty => l,
      _ => null,
    },
    radioGehoord: [for (final x in ((p['radio'] as Map?)?['gehoord'] as List? ?? const [])) '$x'],
  );
  if (afgewezen.contains(a.sleutel)) return null;
  return a;
}

/// Waar het nummer nu is: de gemelde plek, plus de tijd sindsdien als het speelde (hooguit een
/// minuut: wat langer weg is, is niet meer "net").
Duration startPositie(VerderAanbod a, int nuMs) => a.speelde
    ? a.positie + Duration(milliseconds: (nuMs - a.opMs).clamp(0, 60000))
    : a.positie;

/// Moet dit toestel pauzeren? Ja als een ander toestel meldt dat het van DIT toestel overnam, en dat
/// nog niet eerder afgehandeld is ([alGedaanOp] = de `updatedAt` van de vorige keer).
bool moetPauzeren(Map<String, dynamic>? p, {required String mijnId, required bool ikSpeel, int alGedaanOp = 0}) {
  if (p == null || !ikSpeel) return false;
  final op = (p['updatedAt'] as num?)?.toInt() ?? 0;
  return (p['overname'] ?? '') == mijnId && (p['deviceId'] ?? '') != mijnId && op > alGedaanOp;
}

/// Nam een ander toestel de muziek van dit toestel over (de melding draagt `overname` = mijn id), en is dat nieuw? Ook als
/// hier niets meer speelde — anders dan [moetPauzeren]: wie hier daarna op afspelen drukt, hoort niet opnieuw wat daar al
/// klonk (Saber, 06-11-2026; `PlayerStore.markeerOvergenomen`).
bool overgenomenVanMij(Map<String, dynamic>? p, {required String mijnId, int alGedaanOp = 0}) {
  if (p == null || mijnId.isEmpty) return false;
  final op = (p['updatedAt'] as num?)?.toInt() ?? 0;
  return (p['overname'] ?? '') == mijnId && (p['deviceId'] ?? '') != mijnId && op > alGedaanOp;
}

/// Is er een verzoek van de pc ("Speel op …") voor dit toestel dat nog niet afgehandeld is?
bool verzoekVoorMij(Map<String, dynamic>? v, {required String mijnId, required int nuMs, int alGedaanOp = 0}) {
  if (v == null) return false;
  final op = (v['at'] as num?)?.toInt() ?? 0;
  // Een verzoek dat een halve minuut blijft liggen (het toestel sliep), voert niemand meer uit.
  return (v['naar'] ?? '') == mijnId && op > alGedaanOp && nuMs - op < 30000;
}

/// Wat de bediening van buiten nodig heeft: de speler en de pc.
abstract class VerderBron {
  /// Wie ben ik, voor de pc.
  String get mijnId;

  /// Speelt er hier iets?
  bool get ikSpeel;

  /// Een id van de pc als nummer hier.
  Track? nummer(String id);

  /// De laatst bekende stand en het laatste verzoek, of null als de pc er niet is.
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal();

  /// Speel [rij] vanaf [index], op [positie]. Met [radioArtiest] een radio rond die artiest, met het
  /// nummer op [index] eerst.
  Future<void> speel(List<Track> rij, int index, Duration positie,
      {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest});

  /// Pauzeer hier.
  void pauzeer();
}

/// De balk "Hier verder luisteren" en wat erachter zit. Eén per app.
class VerderLuisteren extends ChangeNotifier {
  VerderLuisteren(this.bron, {this.klok, this.kijkElke = kVerderKijk});

  final VerderBron bron;

  /// Voor een toets: de tijd. Anders de klok van dit toestel.
  final int Function()? klok;
  final Duration kijkElke;

  int get _nu => klok?.call() ?? DateTime.now().millisecondsSinceEpoch;

  VerderAanbod? _aanbod;

  /// Wat de balk nu aanbiedt, of null.
  VerderAanbod? get aanbod => _aanbod;

  final _afgewezen = <String>{};
  int _gepauzeerdOp = 0;
  int _verzoekOp = 0;
  int _overnameGezienOp = 0;

  /// Een ander toestel nam de muziek van hier over ([overgenomenVanMij], of de pc verplaatste haar: [isVerplaatst]), met
  /// het nummer dat daar verder speelde (null: wat hier klaarstaat). Gezet door main: `PlayerStore.markeerOvergenomen`.
  void Function(String? trackId)? bijOvername;

  /// Het toestel dat de muziek van hier overnam, en dat dit toestel sindsdien volgt: zolang hier niets speelt, staan hier
  /// zijn wachtrij, nummer en plek, gepauzeerd ([_volgNa]). Druk je hier op afspelen, dan neemt dit toestel terug over
  /// en pauzeert het andere ([meldNu]). Nam een derde toestel het daar weer over, dan volgt dit toestel dat.
  ///
  /// **Waarom (Saber, 28-11-2026).** Hij nam op de pc de shuffle van de gsm over en speelde daar verder; daarna stond de
  /// gsm nog op Oxley — Reason of pleasure, 0:11: *"het moet nu hernemen waar de pc het achtergelaten heeft, want
  /// anders moet ik weer alle nummers herspelen die ik al gehoord of gezien heb"*. Hij koos "Altijd waar de pc nu is".
  String? _volgt;

  /// Wie dit toestel volgt ([_volgt]), of null.
  String? get volgt => _volgt;

  /// Welke stand van [_volgt] hier al staat (toestel, nummer, plek in de rij, lengte): dan niet opnieuw laden.
  String _gevolgdSleutel = '';

  /// De laatst gevolgde stand: bij afspelen hier naar waar het andere toestel intussen is ([spelerVeranderd]).
  VerderAanbod? _laatsteGevolgd;
  Duration? _gevolgdePauze;

  /// Om [volgt] te bewaren over een herstart van de app (main.dart: een bestandje). Null: niet bewaren.
  void Function(String? toestel)? bewaarVolgen;

  /// Naar [positie] in [nummer], als dat hier klaarstaat (main.dart: `PlayerStore.seek`).
  void Function(Track nummer, Duration positie)? zetPlek;

  /// Hier staat nu de stand van een ander toestel: wat hier "al gespeeld" gemarkeerd stond (main.dart:
  /// `PlayerStore.vergeetOvergenomen`), geldt niet meer — de plek komt nu van daar.
  void Function()? bijGevolgd;

  /// Volg [toestel], of niemand (null of leeg). Ook om het na een herstart terug te zetten.
  void volg(String? toestel) {
    final t = toestel == null || toestel.isEmpty || toestel == bron.mijnId ? null : toestel;
    if (t == _volgt) return;
    _volgt = t;
    _gevolgdSleutel = '';
    if (t == null) _gevolgdePauze = null;
    bewaarVolgen?.call(t);
  }

  static String _sleutelVan(Map<String, dynamic> s) => '${s['deviceId']}|${s['trackId']}|${s['index']}|'
      '${(s['queue'] as List?)?.length ?? s['queueMerk'] ?? ''}';

  /// Volgt dit toestel [stand]? Dan die stand hier, gepauzeerd: bij een ander nummer de hele wachtrij opnieuw, bij een
  /// pauze daar alleen de plek. Niet als hier iets speelt, en niet bij een radio (die zou hier gaan spelen; daarvoor
  /// blijft de balk). True als er gevolgd is (dan geen balk voor hetzelfde).
  Future<bool> _volgNa(Map<String, dynamic>? stand, int nu) async {
    final x = _volgt;
    if (x == null || stand == null || (stand['deviceId'] ?? '') != x || bron.ikSpeel) return false;
    final a = aanbodUit(stand, mijnId: bron.mijnId, nuMs: nu, ikSpeel: false, nummer: bron.nummer);
    if (a == null || a.radioArtiest != null || a.radioLijst != null) return false;
    _laatsteGevolgd = a;
    final sleutel = _sleutelVan(stand);
    if (sleutel != _gevolgdSleutel) {
      _gevolgdSleutel = sleutel;
      _laadtGevolgd++;
      try {
        await bron.speel(a.rij, a.index, startPositie(a, nu), spelen: false, shuffle: a.shuffle, herhaal: a.herhaal);
      } finally {
        _laadtGevolgd--;
      }
      // Nam dit toestel intussen zelf over ([neemOver]), dan is dit klaarzetten voorbij (12-12-2026, de tv).
      if (_volgt != x) return false;
      bijGevolgd?.call();
    } else if (!a.speelde && _gevolgdePauze != a.positie) {
      zetPlek?.call(a.nummer, a.positie);
      bijGevolgd?.call();
    }
    _gevolgdePauze = a.speelde ? null : a.positie;
    return true;
  }

  /// Zet [_volgNa] nu de stand van wie gevolgd wordt klaar? Wat de speler intussen meldt, is dat klaarzetten en geen
  /// druk op afspelen: geen overname terug ([meldNu]).
  ///
  /// **Waarom (Saber, 03-12-2026).** *"begonnen van ipad naar shield tv, ging niet, hapering en stopte, dan speelt hij
  /// zogezegd op shield maar komt op mac"*. De Mac volgde de Shield nog; het klaarzetten opende het nummer even spelend
  /// en meldde dat, en die melding telde als overname: de pc stopte de Shield, die ging de Mac volgen, en zo zes minuten
  /// rond in een kring van drie (zones.log, om de 10,6 s "de bron stopt").
  int _laadtGevolgd = 0;

  /// Het toestel waarvan zojuist overgenomen werd: gaat één keer mee in de volgende melding.
  String? _overnameVan;

  /// Na pauzeren door een overname even niets melden: anders overschrijft "gepauzeerd op de pc" de
  /// stand van het toestel dat net overnam.
  int _stilTot = 0;

  /// Op mobiele data niet zelf kijken (Saber, 02-11-2026: "Helemaal stil"): zonder de lijn met de zones was dat om de
  /// [kijkElke] een vraag aan de pc. Gezet door main; null: altijd kijken.
  bool Function()? stil;

  Timer? _kijk;
  bool _bezig = false;
  bool _zelfKijken = false;
  bool _lijnOpen = false;

  /// Begin met kijken (op een toestel elke [kijkElke]; de pc roept [opStand] zelf aan).
  void start({bool zelfKijken = true}) {
    _zelfKijken = zelfKijken;
    _zetKlok();
    unawaited(kijkNu());
  }

  void _zetKlok() {
    _kijk?.cancel();
    _kijk = null;
    if (_zelfKijken) _kijk = Timer.periodic(_lijnOpen ? kVerderKijkMetLijn : kijkElke, (_) => kijkNu());
  }

  /// De lijn met de zones ging open of dicht. Open: die brengt elke stand meteen via [opStand], dus
  /// zelf kijken nog maar om de [kVerderKijkMetLijn]. Dicht: weer om de [kijkElke].
  void lijn(bool open) {
    if (open == _lijnOpen) return;
    _lijnOpen = open;
    if (_kijk != null) _zetKlok();
  }

  /// "Hier verder luisteren" vanaf een gekozen zone: [stand] is de volledige melding van die zone (met
  /// de wachtrij, zie `/api/zones/stand`). Ook als hier iets speelt: wie een zone kiest, wil die. False
  /// als er niets over te nemen viel.
  Future<bool> neemOverUit(Map<String, dynamic>? stand) async {
    final a = aanbodUit(stand, mijnId: bron.mijnId, nuMs: _nu, ikSpeel: false, nummer: bron.nummer);
    if (a == null) return false;
    await neemOver(a);
    return true;
  }

  void stop() {
    _zelfKijken = false;
    _kijk?.cancel();
    _kijk = null;
  }

  /// Nu meteen kijken (bij het openen van de app, of als de pc weer bereikbaar is).
  Future<void> kijkNu() async {
    if (_bezig || stil?.call() == true) return;
    _bezig = true;
    try {
      final r = await bron.haal();
      if (r != null) await opStand(r.stand, verzoek: r.verzoek);
    } catch (_) {
      // Geen pc: de balk blijft wat hij was.
    } finally {
      _bezig = false;
    }
  }

  /// Vóór een verzoek dat hier muziek laat beginnen: op een tv die alleen als dienst draait, staat de bibliotheek dan nog
  /// op schijf, en kent [VerderBron.nummer] geen enkel nummer (`ClientSession.bibliotheekNodig`).
  Future<void> Function()? vooraf;

  /// Een nieuwe stand van de pc.
  Future<void> opStand(Map<String, dynamic>? stand, {Map<String, dynamic>? verzoek}) async {
    final nu = _nu;
    if (moetPauzeren(stand, mijnId: bron.mijnId, ikSpeel: bron.ikSpeel, alGedaanOp: _gepauzeerdOp)) {
      _gepauzeerdOp = (stand!['updatedAt'] as num?)?.toInt() ?? nu;
      _stilTot = nu + 6000;
      bron.pauzeer();
    }
    if (overgenomenVanMij(stand, mijnId: bron.mijnId, alGedaanOp: _overnameGezienOp)) {
      _overnameGezienOp = (stand!['updatedAt'] as num?)?.toInt() ?? nu;
      bijOvername?.call('${stand['trackId'] ?? ''}');
      volg('${stand['deviceId'] ?? ''}');
      _gevolgdSleutel = _sleutelVan(stand);
    } else if (_volgt != null && stand != null && (stand['overname'] ?? '') == _volgt &&
        (stand['deviceId'] ?? '') != bron.mijnId) {
      // Een derde toestel nam het over van wie hier gevolgd werd: nu dat toestel volgen.
      volg('${stand['deviceId']}');
    }
    if (verzoekVoorMij(verzoek, mijnId: bron.mijnId, nuMs: nu, alGedaanOp: _verzoekOp)) {
      _verzoekOp = (verzoek!['at'] as num?)?.toInt() ?? nu;
      if (vooraf case final f?) await f();
      final a = aanbodUit({...verzoek, 'updatedAt': _verzoekOp},
          mijnId: bron.mijnId, nuMs: nu, ikSpeel: false, nummer: bron.nummer);
      if (a != null) {
        await neemOver(a);
        return;
      }
    }
    if (await _volgNa(stand, nu)) {
      if (_aanbod != null) {
        _aanbod = null;
        notifyListeners();
      }
      return;
    }
    final nieuw = aanbodUit(stand,
        mijnId: bron.mijnId, nuMs: nu, ikSpeel: bron.ikSpeel, nummer: bron.nummer, afgewezen: _afgewezen);
    if (!_zelfde(nieuw, _aanbod)) {
      _aanbod = nieuw;
      notifyListeners();
    }
  }

  static bool _zelfde(VerderAanbod? a, VerderAanbod? b) =>
      a?.sleutel == b?.sleutel && a?.speelde == b?.speelde && a?.positie == b?.positie && a?.opMs == b?.opMs;

  /// Verder met de AI-lijst van een ander toestel ([VerderAanbod.radioLijst]), met het nummer dat speelde op [plek]. Gezet
  /// door main. False als dat hier niet kan: dan speelt wat er klaarstond.
  Future<bool> Function(VerderAanbod a, Duration plek)? speelLijst;

  /// "Hier verder luisteren".
  Future<void> neemOver([VerderAanbod? welk]) async {
    final a = welk ?? _aanbod;
    if (a == null) return;
    _aanbod = null;
    notifyListeners();
    // Wie zelf overneemt, volgt niemand meer: anders meldde [meldNu] de overname van wie hier gevolgd werd, en niet van
    // [a.toestel] — dan stopte het verkeerde toestel en speelde het op twee plaatsen (03-12-2026).
    volg(null);
    _overnameVan = a.toestel;
    if (a.radioLijst != null && await speelLijst?.call(a, startPositie(a, _nu)) == true) return;
    await bron.speel(a.rij, a.index, startPositie(a, _nu),
        spelen: true, shuffle: a.shuffle, herhaal: a.herhaal, radioArtiest: a.radioArtiest);
  }

  /// Het kruisje: dit nummer van dit toestel niet meer aanbieden.
  void wijsAf() {
    final a = _aanbod;
    if (a == null) return;
    _afgewezen.add(a.sleutel);
    _aanbod = null;
    notifyListeners();
  }

  /// Hoort er bij de volgende melding van dit toestel een `overname` (één keer), en mag die melding "waar je gebleven
  /// bent" worden? Binnen het stilvenster na een overname ([_stilTot]) alleen voor de eigen zone ([alleenZone]): de
  /// pauze hoort in de zonelijst, maar mag de stand van wie overnam niet overschrijven. Tot 23-10-2026 werd die melding
  /// helemaal ingeslikt, en dan stond dit toestel in de lijst nog als spelend, met een klok die doorliep.
  ///
  /// Volgt dit toestel een ander ([volgt]), dan blijft een stille melding van hier alleen voor de zonelijst (de stand van
  /// wie gevolgd wordt, blijft "waar je bent"), en is de eerste spelende melding een overname: het andere toestel
  /// pauzeert, en het volgen is voorbij. Niet tijdens het klaarzetten zelf ([_laadtGevolgd]).
  ///
  /// Speelt dit toestel in een groep mee ([inGroep], samen.dart), dan is dat geen overname: het speelt met de leider
  /// mee, en volgen na een overname is dan voorbij. 12-12-2026: de Mac volgde de tv, kwam in een groep met de tv, en
  /// meldde bij het meespelen een overname van de tv — de tv pauzeerde, en de Mac speelde alleen.
  ({String? overname, bool alleenZone}) meldNu({bool speelt = false, bool inGroep = false}) {
    if (_nu < _stilTot) return (overname: null, alleenZone: true);
    if (inGroep) {
      volg(null);
      _overnameVan = null;
      return (overname: null, alleenZone: false);
    }
    final x = _volgt;
    if (x != null) {
      if (!speelt || _laadtGevolgd > 0) return (overname: null, alleenZone: true);
      volg(null);
      _overnameVan = null;
      return (overname: x, alleenZone: false);
    }
    final van = _overnameVan;
    _overnameVan = null;
    return (overname: van, alleenZone: false);
  }

  /// De muziek van dit toestel speelt nu op een andere zone (de pc zegt het: opdracht 'verplaatst'). Stop hier, zoals
  /// bij een overname die dit toestel zelf zag ([opStand]): pauzeren, met het stilvenster erbij.
  /// [_gepauzeerdOp] blijft staan: dat is een tijd op de klok van de pc, niet op die van dit toestel.
  void isVerplaatst() {
    _stilTot = _nu + 6000;
    bron.pauzeer();
    bijOvername?.call(null);
  }

  /// Speelt er nu hier iets, dan is er niets aan te bieden.
  void spelerVeranderd() {
    if (_aanbod != null && bron.ikSpeel) {
      _aanbod = null;
      notifyListeners();
    }
    // Hier op afspelen gedrukt na volgen: speelde het andere toestel door, dan naar waar het nu is (één keer).
    final a = _laatsteGevolgd;
    if (a != null && bron.ikSpeel && _laadtGevolgd == 0) {
      _laatsteGevolgd = null;
      if (a.speelde) zetPlek?.call(a.nummer, startPositie(a, _nu));
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
