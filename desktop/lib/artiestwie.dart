/// Wie een artiest is: één keer uitgezocht, voor alle bronnen samen.
///
/// **Waarom.** Saber, 20-12-2026, bij Priscilla ("Toujours pas d'amour"): *"dit klopt niet, dit moet de Franstalige zangeres
/// Priscilla zijn"*, en meteen erna: *"Ik wil dat zo iets nooit meer verkeerd loopt"*. Op die ene pagina stonden drie mensen:
///  - de platen van de Braziliaanse PRISCILLA: Deezer gaf op naam wie de meeste fans heeft (737.171 tegen 11.511);
///  - de echte naam van Clara Moroni, een Italiaanse: Discogs gaf op naam de eerste die exact zo heet;
///  - de foto en het logo van de juiste, de Franse.
/// MusicBrainz had het goed geweten, maar antwoordde net niet, en dan koos elke bron zelf op naam. Gemeten over de
/// bibliotheek: meer dan de helft van de namen heeft bij Deezer minstens één naamgenoot.
///
/// **Nu beslist niet de naam, maar wat er vaststaat.** Je eigen nummers zeggen wie het is: bij welke Deezer-artiest met die
/// naam staan ze? Van daaruit verwijst MusicBrainz naar dezelfde persoon bij Discogs, Wikidata en TheAudioDB. Elke bron krijgt
/// dus een NUMMER. Zwijgt een bron en zijn er naamgenoten, dan liever niets van die bron dan iemand anders.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'deezerbaan.dart';
import 'musicbrainz.dart';
import 'organize.dart' show artistKey, isAansprekingVan, kAansprekingWint, normKey;
import 'radiokeuze.dart' show basisTitel;

/// Een nummer dat zeker van deze artiest is: uit je bibliotheek, of waar je op tikte.
typedef WieNummer = ({String titel, String album});

/// De andere pagina's van een artiest volgens MusicBrainz ([MusicBrainzService.verwijzingen]).
typedef WieVerwijzingen = ({List<int> discogs, List<int> deezer, String? wikidata});

/// Zoveel nummers stemmen er hoogstens mee over wie het is. De eerste twee gaan meteen weg, de rest alleen bij twijfel.
const int kWieStemmen = 4;

/// Zoveel naamgenoten worden er hoogstens op hun platen vergeleken.
const int kWieKandidaten = 4;

/// Wie een artiest is, bij elke bron.
class ArtiestWie {
  final String naam;

  /// Zijn nummer bij Deezer, of null als hij daar niet staat (of Deezer niet antwoordde).
  final int? deezer;
  final String? mbid;
  final List<int> discogs;
  final String? wikidata;

  /// Vastgesteld met je eigen nummers, met waar je op tikte, of omdat er maar één zo heet. Anders is het de bekendste.
  final bool bewezen;

  /// Er heten er meer zo. Dan mag geen enkele bron op de naam alleen kiezen ([opNaamMag]).
  final bool naamgenoten;

  /// MusicBrainz antwoordde, ook als hij hem niet kent. Onwaar: hij zweeg, en dan is [mbid] null nog geen "bestaat niet".
  final bool mbKlaar;

  /// Deze persoon is wie de app onder deze naam kent. Onwaar bij een tweede met dezelfde naam (de Britse Dave uit Online
  /// zoeken terwijl je de Nederlandse hebt): die krijgt zijn eigen plek in de buffers ([cacheNaam]).
  final bool thuis;

  const ArtiestWie({
    required this.naam,
    this.deezer,
    this.mbid,
    this.discogs = const [],
    this.wikidata,
    this.bewezen = false,
    this.naamgenoten = true,
    this.mbKlaar = false,
    this.thuis = true,
  });

  /// Mag een bron zonder nummer op de naam zoeken? Alleen als er niemand anders zo heet.
  bool get opNaamMag => !naamgenoten;

  /// De naam waaronder foto's, biografie en platen bewaard worden, en waarmee elke bron weet wie het is: voor een tweede met
  /// dezelfde naam zit zijn nummer erin ([ArtiestWijzer.kaal] haalt het eraf).
  String get cacheNaam => thuis || (deezer ?? mbid) == null ? naam : '$naam ⟦${deezer ?? mbid}⟧';

  @override
  String toString() => '$naam: deezer ${deezer ?? '-'}, mb ${mbid ?? (mbKlaar ? 'kent hem niet' : 'zweeg')}, '
      'discogs ${discogs.isEmpty ? '-' : discogs.join('/')}, ${wikidata ?? 'geen wikidata'}'
      '${bewezen ? '' : ' (op naam)'}${naamgenoten ? ', heeft naamgenoten' : ''}${thuis ? '' : ', niet die van de bibliotheek'}';
}

/// Waar [ArtiestWijzer] het vraagt. Null betekent overal: de bron zweeg. Dat is nooit hetzelfde als "kent hem niet".
abstract interface class WieBronnen {
  /// Eén vraag aan Deezer ("/search/artist?q=…"). Gooit als hij weigert of zwijgt.
  Future<Map<String, dynamic>?> deezer(String pad);

  /// Wie er bij MusicBrainz aan deze Deezer-pagina's hangt.
  Future<Map<int, List<MbArtist>>?> koppelingen(List<int> deezerIds);

  /// Wie er bij MusicBrainz onder deze naam te vinden is.
  Future<List<MbArtist>?> opNaam(String naam);
  Future<WieVerwijzingen?> verwijzingen(String mbid);

  /// De titels van zijn platen bij MusicBrainz.
  Future<List<String>?> platen(String mbid);

  /// Wie de app vroeger op naam koos bij MusicBrainz, om te weten of er iets van een ander in de buffers kan zitten.
  Future<String?> vroegerOpNaam(String naam);
}

class EchteWieBronnen implements WieBronnen {
  EchteWieBronnen(this.mb);
  final MusicBrainzService mb;

  @override
  Future<Map<String, dynamic>?> deezer(String pad) => DeezerBaan.haal('https://api.deezer.com$pad');

  /// [MusicBrainzService] slikt elke fout en geeft dan "niets"; alleen zijn teller zegt of dat een antwoord was. Telt een
  /// andere vraag intussen een fout, dan heet dit ten onrechte zwijgen: dat kost hooguit een tweede keer vragen.
  Future<T?> _ofZweeg<T>(Future<T> Function() vraag, bool Function(T) leeg) async {
    final voor = MusicBrainzService.transportErrors;
    final uit = await vraag();
    return leeg(uit) && MusicBrainzService.transportErrors > voor ? null : uit;
  }

  @override
  Future<Map<int, List<MbArtist>>?> koppelingen(List<int> deezerIds) =>
      _ofZweeg(() => mb.artiestenBijDeezer(deezerIds), (m) => m.isEmpty);

  @override
  Future<List<MbArtist>?> opNaam(String naam) => _ofZweeg(() => mb.searchArtists(naam), (l) => l.isEmpty);

  @override
  Future<WieVerwijzingen?> verwijzingen(String mbid) => mb.verwijzingen(mbid);

  @override
  Future<List<String>?> platen(String mbid) =>
      _ofZweeg(() async => [for (final g in await mb.discographyOf(mbid)) g.title], (l) => l.isEmpty);

  @override
  Future<String?> vroegerOpNaam(String naam) async => (await mb.resolveArtist(naam))?.mbid;
}

/// Wie de app onder een naam verstaat.
class _Thuis {
  final String naam;

  /// 0: niet op Deezer.
  final int deezer;
  final bool bewezen, naamgenoten;

  /// Er waren eigen nummers om mee te stemmen. Komen die er later pas bij, dan wordt hij opnieuw bekeken.
  final bool metNummers;

  /// De oude keuze op naam was iemand anders: wat er onder deze naam in de buffers stond, moest weg. [fotoAnders]: alleen de
  /// foto van Deezer, want die kwam van de allereerste treffer, hoe die ook heette.
  final bool vroegerAnders, fotoAnders;

  /// Is gekeken of er onder deze naam nog iets van een ander bewaard was ([ArtiestWijzer.kijkNa])? Per toestel.
  final bool nagekeken;
  final int ms;
  const _Thuis(this.naam, this.deezer,
      {required this.bewezen,
      required this.naamgenoten,
      required this.metNummers,
      this.vroegerAnders = false,
      this.fotoAnders = false,
      this.nagekeken = false,
      required this.ms});

  _Thuis met({required bool nagekeken, bool anders = false}) => _Thuis(naam, deezer,
      bewezen: bewezen,
      naamgenoten: naamgenoten,
      metNummers: metNummers,
      vroegerAnders: vroegerAnders || anders,
      fotoAnders: fotoAnders,
      nagekeken: nagekeken,
      ms: ms);

  Map<String, dynamic> toJson() => {
        'n': naam,
        'd': deezer,
        if (bewezen) 'b': 1,
        if (naamgenoten) 'g': 1,
        if (metNummers) 'e': 1,
        if (vroegerAnders) 'x': 1,
        if (fotoAnders) 'f': 1,
        if (nagekeken) 'k': 1,
        'ms': ms,
      };

  static _Thuis? uitJson(Object? j) => j is Map && j['n'] is String && j['d'] is num && j['ms'] is num
      ? _Thuis(j['n'] as String, (j['d'] as num).toInt(),
          bewezen: j['b'] == 1,
          naamgenoten: j['g'] == 1,
          metNummers: j['e'] == 1,
          vroegerAnders: j['x'] == 1,
          fotoAnders: j['f'] == 1,
          nagekeken: j['k'] == 1,
          ms: (j['ms'] as num).toInt())
      : null;
}

/// Wie er bij een Deezer-nummer hoort volgens MusicBrainz. [mbid] leeg: MusicBrainz antwoordde en kent hem niet.
class _Persoon {
  final String mbid;
  final List<int> discogs;
  final String? wikidata;
  final bool naamgenoten;
  final int ms;
  const _Persoon(this.mbid, {this.discogs = const [], this.wikidata, this.naamgenoten = false, required this.ms});

  Map<String, dynamic> toJson() => {
        'm': mbid,
        if (discogs.isNotEmpty) 'dg': discogs,
        if (wikidata != null) 'q': wikidata,
        if (naamgenoten) 'g': 1,
        'ms': ms,
      };

  static _Persoon? uitJson(Object? j) => j is Map && j['m'] is String && j['ms'] is num
      ? _Persoon(j['m'] as String,
          discogs: [for (final d in (j['dg'] as List?) ?? const []) if (d is num) d.toInt()],
          wikidata: j['q'] as String?,
          naamgenoten: j['g'] == 1,
          ms: (j['ms'] as num).toInt())
      : null;
}

/// Iemand die bij Deezer zo heet.
typedef DeezerNaamgenoot = ({int id, String naam, int fans});

/// Wie er in [treffers] (een zoekvraag op artiest bij Deezer) zo heet als [naam], de bekendste eerst. Een aanspreking ervoor
/// telt mee ("Ms. Lauryn Hill", zie [isAansprekingVan]), en gaat alleen voor als hij veel meer fans heeft.
List<DeezerNaamgenoot> deezerNaamgenoten(List<dynamic> treffers, String naam) {
  final k = artistKey(naam);
  final uit = <DeezerNaamgenoot>[];
  for (final t in treffers) {
    if (t is! Map || t['id'] is! num) continue;
    final n = '${t['name'] ?? ''}';
    if (artistKey(n) != k && !isAansprekingVan(n, naam)) continue;
    uit.add((id: (t['id'] as num).toInt(), naam: n, fans: (t['nb_fan'] as num?)?.toInt() ?? 0));
  }
  var exact = 0;
  for (final a in uit) {
    if (artistKey(a.naam) == k && a.fans > exact) exact = a.fans;
  }
  int rang(DeezerNaamgenoot a) => artistKey(a.naam) == k ? 1 : (a.fans >= exact * kAansprekingWint ? 0 : 2);
  uit.sort((a, b) {
    final r = rang(a).compareTo(rang(b));
    return r != 0 ? r : b.fans.compareTo(a.fans);
  });
  return uit;
}

/// Bij welke Deezer-artiesten met die naam staat dit nummer? Uit [treffers], een gewone zoekvraag op naam en titel.
Set<int> artiestenVanNummer(List<dynamic> treffers, String naam, String titel) {
  final k = artistKey(naam), t = basisTitel(titel);
  final uit = <int>{};
  if (t.isEmpty) return uit;
  for (final r in treffers) {
    final a = r is Map ? r['artist'] : null;
    if (a is! Map || a['id'] is! num) continue;
    final n = '${a['name'] ?? ''}';
    if (artistKey(n) != k && !isAansprekingVan(n, naam)) continue;
    if (basisTitel('${(r as Map)['title'] ?? ''}') == t) uit.add((a['id'] as num).toInt());
  }
  return uit;
}

/// Welke nummers er mogen stemmen: hoogstens [max], liefst elk van een andere plaat.
List<WieNummer> stemNummers(List<WieNummer> eigen, {int max = kWieStemmen}) {
  final uit = <WieNummer>[], titels = <String>{}, platen = <String>{};
  for (final ronde in const [true, false]) {
    for (final n in eigen) {
      if (uit.length >= max) return uit;
      final t = basisTitel(n.titel);
      if (t.isEmpty || titels.contains(t)) continue;
      final p = normKey(n.album);
      if (ronde && (p.isEmpty || platen.contains(p))) continue;
      titels.add(t);
      platen.add(p);
      uit.add(n);
    }
  }
  return uit;
}

final _haakjes = RegExp(r'\s*[\(\[][^\)\]]*[\)\]]');
final _uitvoering = RegExp(r'\s+[-–]\s+(single|ep)$', caseSensitive: false);

/// Titels die elke artiest kan hebben, en die dus niets bewijzen.
final _algemeen = RegExp(r'^(the )?(very )?(best|best of|greatest hits|hits|number ones|live|live ep|collection|gold|platinum|'
    r'essential|essentials|anthology|remixes|remix|singles|the singles|christmas|unplugged|acoustic|ep|demo|demos|intro|untitled|'
    r'playlist|box set|original album series|original album classics)$');

/// De platen waaraan je iemand herkent, als sleutels: zonder wat er tussen haakjes staat, en zonder titels die elke
/// naamgenoot ook kan hebben (de eigen naam, "Greatest Hits", "Live").
Set<String> herkenbarePlaten(String naam, Iterable<String> titels) {
  final zelf = artistKey(naam);
  final uit = <String>{};
  for (final t in titels) {
    final kaal = normKey(t.replaceAll(_haakjes, ' ').replaceFirst(_uitvoering, ''));
    if (kaal.length < 2 || artistKey(kaal) == zelf) continue;
    final zonderNaam = zelf.isEmpty ? kaal : kaal.replaceAll(RegExp('(^| )${RegExp.escape(zelf)}(?= |\$)'), ' ').trim();
    if (zonderNaam.isEmpty || _algemeen.hasMatch(zonderNaam)) continue;
    uit.add(kaal);
  }
  return uit;
}

/// Zoekt uit wie een artiest is, en onthoudt het. Zie de uitleg bovenaan.
class ArtiestWijzer {
  ArtiestWijzer(this.bronnen,
      {this.eigen, this.bestand, this.vergeetNaam, this.bewaardAnders, this.vraagPc, this.log, DateTime Function()? nu})
      : _nu = nu ?? DateTime.now;

  /// Die van de app. Null in een toets die er geen zet: dan kiezen de bronnen zoals vroeger.
  static ArtiestWijzer? vast;

  /// Wie [naam] is volgens die van de app; null als er geen is.
  static Future<ArtiestWie?> vraag(String naam) async => vast?.wie(naam);

  static final _merk = RegExp(r' ⟦(?:(\d+)|([0-9a-fA-F-]{36}))⟧$');

  /// De gewone naam uit een [ArtiestWie.cacheNaam]: wat een bron of een mens te zien krijgt.
  static String kaal(String naam) => naam.contains('⟦') ? naam.replaceFirst(_merk, '') : naam;

  final WieBronnen bronnen;

  /// De nummers die je van deze artiest hebt.
  final List<WieNummer> Function(String naam)? eigen;
  final File? bestand;

  /// De oude keuze op naam was iemand anders: de buffers onder deze naam moeten leeg. [alles] onwaar: alleen de foto van Deezer.
  final Future<void> Function(String naam, {required bool alles})? vergeetNaam;

  /// Staat er onder die naam nog een beeld van een ander in de buffers? Null: niet te zeggen, de bron zweeg. Zie [kijkNa].
  final Future<bool?> Function(String naam)? bewaardAnders;

  /// Op een toestel: wat de pc over deze artiest weet ([voorToestel]). Die heeft de hele bibliotheek, en zocht het al uit.
  /// Null: geen pc, of geen antwoord.
  final Future<Map<String, dynamic>?> Function(String naam, int? deezerId)? vraagPc;
  final void Function(String regel)? log;
  final DateTime Function() _nu;

  final _thuis = <String, _Thuis>{};
  final _personen = <String, _Persoon>{};
  final _loopt = <String, Future<ArtiestWie>>{};
  final _thuisLoopt = <String, Future<_Thuis?>>{};

  /// Koppelingen die [veeg] met vijftig tegelijk ophaalde, zodat niet elke artiest er apart een vraag voor kost.
  final _koppelVoorraad = <int, List<MbArtist>>{};

  static const _bewezenGoed = Duration(days: 180);
  static const _onbewezenGoed = Duration(days: 14);
  static const _mbNietGoed = Duration(days: 14);

  int get aantal => _thuis.length;

  /// Hiervan bestaat er geen: daar valt niets uit te zoeken.
  static const _niemand = {'', 'various', 'various artists', 'verschillende artiesten', 'diverse artiesten', 'unknown',
    'unknown artist', 'onbekend', 'onbekende artiest', 'va', 'soundtrack', 'original soundtrack'};

  // ── Vragen ────────────────────────────────────────────────────────────────

  /// Wie de app onder [naam] verstaat, als dat al volledig bekend is. Zonder één vraag.
  ArtiestWie? bekend(String naam) {
    final m = _merk.firstMatch(naam);
    if (m != null) {
      final echt = kaal(naam), id = int.tryParse(m.group(1) ?? '') ?? 0;
      final p = id > 0 ? _personen[_persoonSleutel(echt, id)] : null;
      return p == null || !_persoonVers(p) ? null : _maak(echt, _thuis[artistKey(echt)], id, p, thuis: false);
    }
    final t = _thuis[artistKey(naam)];
    if (t == null || !_vers(t, naam)) return null;
    final p = _personen[_persoonSleutel(naam, t.deezer)];
    return p == null || !_persoonVers(p) ? null : _maak(naam, t, t.deezer, p, thuis: true);
  }

  /// Wie [naam] is. [deezerId] of [mbid]: de plek waar je tikte zei het al (een rij van Deezer of MusicBrainz). [plek]: het
  /// nummer waar je op tikte, voor wie niet in je bibliotheek staat.
  ///
  /// Gooit niet. Wat een bron niet zei, staat er niet in.
  Future<ArtiestWie> wie(String naam, {int? deezerId, String? mbid, WieNummer? plek}) {
    final m = _merk.firstMatch(naam);
    if (m != null) return wie(kaal(naam), deezerId: int.tryParse(m.group(1) ?? ''), mbid: m.group(2));
    if (_niemand.contains(artistKey(naam))) {
      return Future.value(ArtiestWie(naam: naam, naamgenoten: false, mbKlaar: true));
    }
    final sleutel = '${artistKey(naam)}|${deezerId ?? ''}|${mbid ?? ''}|${plek?.titel ?? ''}|${plek?.album ?? ''}';
    final al = _loopt[sleutel];
    if (al != null) return al;
    final f = _zoek(naam, deezerId: deezerId, mbid: mbid, plek: plek);
    _loopt[sleutel] = f;
    // Een blok en geen pijl: die zou op het werk zelf gaan wachten.
    f.whenComplete(() {
      _loopt.remove(sleutel);
    }).ignore();
    return f;
  }

  /// De naam waaronder een pagina alles opvraagt en bewaart ([ArtiestWie.cacheNaam]). Vraagt alleen Deezer, en alleen als het
  /// nodig is: zonder [deezerId], [mbid] of [plek] is het altijd wie je onder deze naam kent.
  ///
  /// Duurt het langer dan [geduld], dan begint de pagina met wat de plek zei: heb je niets van hem, dan op zijn nummer.
  Future<String> sleutelVoor(String naam,
      {int? deezerId, String? mbid, WieNummer? plek, Duration geduld = const Duration(seconds: 3)}) {
    final nummer = (deezerId ?? 0) > 0 ? '$deezerId' : (mbid ?? '').trim();
    String opPlek() => nummer.isEmpty || naam.contains('⟦') || _eigen(naam).isNotEmpty ? naam : '$naam ⟦$nummer⟧';
    return _sleutel(naam, deezerId: deezerId, mbid: mbid, plek: plek).then((k) => k ?? opPlek()).timeout(geduld, onTimeout: opPlek);
  }

  Future<String?> _sleutel(String naam, {int? deezerId, String? mbid, WieNummer? plek}) async {
    if (naam.contains('⟦') || _niemand.contains(artistKey(naam))) return naam;
    if (mbid != null && mbid.trim().isNotEmpty) return (await wie(naam, mbid: mbid)).cacheNaam;
    if ((deezerId ?? 0) <= 0 && plek == null) return naam;
    final t = await _thuisVan(naam, vast: deezerId ?? 0, plek: plek);
    if (t == null) return null;
    final id = await _idVoor(naam, t, deezerId, plek);
    return id == t.deezer || t.deezer == 0 ? naam : '$naam ⟦$id⟧';
  }

  /// Wie er bij deze plek hoort: het nummer van de plek zelf, het nummer waar je op tikte, of wie je kent.
  Future<int> _idVoor(String naam, _Thuis? t, int? deezerId, WieNummer? plek) async {
    final id = t?.deezer ?? 0;
    if (deezerId != null && deezerId > 0) return deezerId;
    if (plek == null || (t != null && !t.naamgenoten)) return id;
    final titel = basisTitel(plek.titel), plaat = normKey(plek.album);
    // Jouw nummer of jouw plaat: dan is het wie je kent.
    if (_eigen(naam).any((n) => titel.isEmpty ? normKey(n.album) == plaat : basisTitel(n.titel) == titel)) return id;
    final van = await _stem(naam, plek);
    return van == null || van.isEmpty || van.contains(id) ? id : van.first;
  }

  /// Alleen het Deezer-nummer, en alleen als je eigen nummers het kunnen zeggen of het al bekend is. Null: kies zoals anders.
  /// Voor plekken die veel namen achter elkaar opzoeken (de radio, "nieuw van jouw artiesten").
  Future<int?> deezerVoor(String naam) async {
    if (_merk.firstMatch(naam)?.group(1) case final id?) return int.tryParse(id);
    if (_niemand.contains(artistKey(naam))) return null;
    final t = _thuis[artistKey(naam)];
    final heeft = _eigen(naam).isNotEmpty;
    if (t != null && _vers(t, naam)) return t.bewezen || heeft ? _ofNiets(t.deezer) : null;
    if (!heeft) return null;
    final nieuw = await _thuisVan(naam);
    return nieuw == null ? null : _ofNiets(nieuw.deezer);
  }

  /// Het Deezer-nummer, ook als het alleen de bekendste met die naam is. Null: hij staat er niet. Gooit als Deezer zweeg.
  Future<int?> opDeezer(String naam) async {
    if (_merk.firstMatch(naam)?.group(1) case final id?) return int.tryParse(id);
    if (naam.contains('⟦')) return (await wie(naam)).deezer;
    if (_niemand.contains(artistKey(naam))) return null;
    final t = await _thuisVan(naam);
    if (t == null) throw const DeezerFout('Deezer antwoordde niet');
    return _ofNiets(t.deezer);
  }

  static int? _ofNiets(int id) => id > 0 ? id : null;

  Future<ArtiestWie> _zoek(String naam, {int? deezerId, String? mbid, WieNummer? plek}) async {
    if (mbid != null && mbid.trim().isNotEmpty) return _opMbid(naam, mbid.trim());
    final t = await _thuisVan(naam, vast: deezerId ?? 0, plek: plek);
    final id = await _idVoor(naam, t, deezerId, plek);
    final thuis = t == null || t.deezer == 0 || id == t.deezer;
    final p = await _persoon(naam, id, [if (thuis) ..._eigen(naam), ?plek]);
    return _maak(naam, t, id, p, thuis: thuis);
  }

  /// Geopend vanuit een rij van MusicBrainz: het nummer staat vast. Alleen nog: is dit wie je onder deze naam kent?
  Future<ArtiestWie> _opMbid(String naam, String mbid) async {
    final v = await bronnen.verwijzingen(mbid);
    final deezer = v?.deezer ?? const <int>[];
    final t = await _thuisVan(naam, vast: deezer.firstOrNull ?? 0);
    var thuis = t == null || deezer.contains(t.deezer);
    if (!thuis) {
      final p = await _persoon(naam, t.deezer, _eigen(naam));
      thuis = p?.mbid.toLowerCase() == mbid.toLowerCase();
    }
    final id = thuis ? _ofNiets(t?.deezer ?? 0) ?? deezer.firstOrNull : deezer.firstOrNull;
    return ArtiestWie(
      naam: naam,
      deezer: id,
      mbid: mbid,
      discogs: v?.discogs ?? const [],
      wikidata: v?.wikidata,
      bewezen: true,
      naamgenoten: t?.naamgenoten ?? true,
      mbKlaar: v != null,
      thuis: thuis,
    );
  }

  ArtiestWie _maak(String naam, _Thuis? t, int id, _Persoon? p, {required bool thuis}) => ArtiestWie(
        naam: naam,
        deezer: _ofNiets(id),
        mbid: p == null || p.mbid.isEmpty ? null : p.mbid,
        discogs: p?.discogs ?? const [],
        wikidata: p?.wikidata,
        bewezen: thuis ? t?.bewezen ?? false : true,
        // Geen antwoord van Deezer: dan weten we niet of er naamgenoten zijn, en is op naam kiezen gokken.
        naamgenoten: t == null || t.naamgenoten || (p?.naamgenoten ?? false) || !thuis,
        mbKlaar: p != null && p.ms > 0,
        thuis: thuis,
      );

  List<WieNummer> _eigen(String naam) => eigen?.call(naam) ?? const [];

  // ── Stap 1: wie is het bij Deezer ─────────────────────────────────────────

  bool _vers(_Thuis t, String naam) {
    final oud = _nu().difference(DateTime.fromMillisecondsSinceEpoch(t.ms));
    if (t.bewezen) return oud < _bewezenGoed;
    if (!t.metNummers && _eigen(naam).isNotEmpty) return false;
    return oud < _onbewezenGoed;
  }

  /// Null: Deezer antwoordde niet en er was nog niets bekend.
  ///
  /// Heb je niets van hem, dan is het wie je opende: [vast] (zijn nummer bij Deezer) of wie [plek] maakte. Kom je later via
  /// een ander met dezelfde naam, dan krijgt die een eigen sleutel ([sleutelVoor]).
  Future<_Thuis?> _thuisVan(String naam, {int vast = 0, WieNummer? plek}) {
    final k = artistKey(naam);
    final al = _thuis[k];
    if (al != null && _vers(al, naam)) return Future.value(al);
    final bezig = _thuisLoopt[k];
    if (bezig != null) return bezig;
    final f = () async {
      final mijn = _eigen(naam);
      final geopend = mijn.isEmpty ? vast : 0;
      if (await _vanPc(naam, null)) {
        final t = _thuis[k];
        if (t != null && _vers(t, naam)) return t;
      }
      try {
        final nieuw = await _kiesDeezer(naam, mijn.isEmpty && plek != null ? [plek] : mijn,
            geopend: geopend, metNummers: mijn.isNotEmpty);
        final anders = nieuw.vroegerAnders || (al != null && al.deezer != nieuw.deezer);
        _thuis[k] = nieuw;
        _gewijzigd();
        if (anders) log?.call('$naam is bij Deezer ${nieuw.deezer}, niet de bekendste met die naam');
        if (anders || nieuw.fotoAnders) await vergeetNaam?.call(naam, alles: anders);
        return nieuw;
      } catch (e) {
        log?.call('$naam: Deezer antwoordde niet ($e)');
        return al;
      }
    }();
    _thuisLoopt[k] = f;
    f.whenComplete(() {
      _thuisLoopt.remove(k);
    }).ignore();
    return f;
  }

  Future<_Thuis> _kiesDeezer(String naam, List<WieNummer> mijn, {int geopend = 0, required bool metNummers}) async {
    final stemmers = geopend > 0 ? const <WieNummer>[] : (metNummers ? stemNummers(mijn) : mijn);
    final eerst = await Future.wait<Object?>([
      bronnen.deezer('/search/artist?q=${Uri.encodeQueryComponent(naam)}&limit=25'),
      for (final n in stemmers.take(2)) _stemOfGooi(naam, n),
    ]);
    final treffers = ((eerst.first as Map?)?['data'] as List?) ?? const [];
    final zelfde = deezerNaamgenoten(treffers, naam);
    final stemmen = [for (final s in eerst.skip(1)) s as Set<int>];

    // Eén duidelijke uitslag, of nog twee nummers erbij.
    (List<int>, bool) uitslag() {
      final tel = <int, int>{};
      for (final s in stemmen) {
        for (final id in s) {
          tel[id] = (tel[id] ?? 0) + 1;
        }
      }
      if (tel.isEmpty) return (const [], false);
      final meeste = tel.values.reduce((a, b) => a > b ? a : b);
      final top = [for (final e in tel.entries) if (e.value == meeste) e.key];
      return (top, top.length == 1 && meeste * 2 > stemmen.length);
    }

    var (top, duidelijk) = uitslag();
    if (!duidelijk && stemmers.length > 2 && (zelfde.length > 1 || top.isEmpty)) {
      stemmen.addAll(await Future.wait([for (final n in stemmers.skip(2)) _stemOfGooi(naam, n)]));
      (top, duidelijk) = uitslag();
    }

    var id = geopend > 0 ? geopend : (top.length == 1 ? top.first : 0);
    var bewezen = id > 0 && geopend == 0;
    if (id == 0 && top.isNotEmpty) {
      // Meer dan één heeft jouw nummer. Dan wie jouw ALBUM heeft, en anders de bekendste: naast de echte Jon Secada (84.227
      // fans) staat bij Deezer een dubbele met 26 fans en een losse single "Just Another Day" (gemeten 20-12-2026).
      final bekendst = await _opFans(top, zelfde);
      id = await _deezerOpPlaten(naam, bekendst.take(kWieKandidaten),
              [for (final n in mijn) if (normKey(n.album) != normKey(n.titel)) (titel: '', album: n.album)]) ??
          bekendst.first;
      bewezen = true;
    } else if (id == 0 && mijn.isNotEmpty) {
      // Geen van je nummers staat bij Deezer: dan de platen naast elkaar.
      final opPlaat = await _deezerOpPlaten(naam, [for (final a in zelfde.take(kWieKandidaten)) a.id], mijn);
      if (opPlaat != null) (id, bewezen) = (opPlaat, true);
    }
    if (id == 0 && zelfde.isNotEmpty) {
      id = zelfde.first.id;
      bewezen = zelfde.length == 1 && mijn.isEmpty;
    }

    final eersteTreffer = treffers.whereType<Map>().firstOrNull?['id'];
    return _Thuis(naam, id,
        bewezen: bewezen,
        naamgenoten: zelfde.length > 1 || zelfde.any((a) => a.id != id),
        metNummers: metNummers,
        vroegerAnders: id > 0 && zelfde.isNotEmpty && zelfde.first.id != id,
        fotoAnders: eersteTreffer is num && eersteTreffer.toInt() != id,
        ms: _nu().millisecondsSinceEpoch);
  }

  /// [ids], de bekendste eerst. Wie niet bij de [zelfde] van de zoekvraag zat, kost één vraag.
  Future<List<int>> _opFans(List<int> ids, List<DeezerNaamgenoot> zelfde) async {
    final fans = {for (final a in zelfde) a.id: a.fans};
    for (final id in ids) {
      fans[id] ??= ((await bronnen.deezer('/artist/$id'))?['nb_fan'] as num?)?.toInt() ?? 0;
    }
    return [...ids]..sort((a, b) => fans[b]!.compareTo(fans[a]!));
  }

  /// Van wie dit nummer is. Zonder titel: van wie de plaat is (je tikte op een album).
  Future<Set<int>> _stemOfGooi(String naam, WieNummer n) async {
    final plaat = n.titel.isEmpty, titel = plaat ? n.album : n.titel;
    final j = await bronnen.deezer('/search${plaat ? '/album' : ''}?q=${Uri.encodeQueryComponent('$naam $titel')}&limit=25');
    return artiestenVanNummer((j?['data'] as List?) ?? const [], naam, titel);
  }

  Future<Set<int>?> _stem(String naam, WieNummer n) async {
    try {
      return await _stemOfGooi(naam, n);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> _deezerPlaten(int id) async {
    final j = await bronnen.deezer('/artist/$id/albums?limit=100');
    return [for (final a in (j?['data'] as List?) ?? const []) if (a is Map) '${a['title'] ?? ''}'];
  }

  /// Wie van [kandidaten] jouw platen of singles uitbracht, als dat er precies één is.
  Future<int?> _deezerOpPlaten(String naam, Iterable<int> kandidaten, List<WieNummer> mijn) async {
    final van = herkenbarePlaten(naam, [for (final n in mijn) ...[n.album, n.titel]]);
    if (van.isEmpty) return null;
    return _meesteDelen({
      for (final id in kandidaten) id: herkenbarePlaten(naam, await _deezerPlaten(id)).intersection(van).length,
    });
  }

  /// De sleutel met de hoogste telling, als er maar één die heeft en hij boven nul ligt.
  static K? _meesteDelen<K>(Map<K, int> telling) {
    K? beste;
    var hoogste = 0, gelijk = false;
    for (final e in telling.entries) {
      if (e.value > hoogste) {
        (beste, hoogste, gelijk) = (e.key, e.value, false);
      } else if (e.value == hoogste) {
        gelijk = true;
      }
    }
    return hoogste == 0 || gelijk ? null : beste;
  }

  // ── Stap 2: dezelfde persoon bij de andere bronnen ─────────────────────────

  static String _persoonSleutel(String naam, int deezer) => deezer > 0 ? 'dz$deezer' : 'naam:${artistKey(naam)}';

  bool _persoonVers(_Persoon p) =>
      _nu().difference(DateTime.fromMillisecondsSinceEpoch(p.ms)) < (p.mbid.isEmpty ? _mbNietGoed : _bewezenGoed);

  /// Null: MusicBrainz zweeg, en er was nog niets bekend. Dat wordt niet onthouden. Een [_Persoon] met `ms` 0 is half: het
  /// nummer staat vast, maar zijn verwijzingen kwamen niet.
  Future<_Persoon?> _persoon(String naam, int deezer, List<WieNummer> mijn) async {
    final sleutel = _persoonSleutel(naam, deezer);
    var al = _personen[sleutel];
    if (al != null && _persoonVers(al)) return al;
    if (await _vanPc(naam, deezer > 0 ? deezer : null)) {
      al = _personen[sleutel];
      if (al != null && _persoonVers(al)) return al;
    }

    var kandidaten = const <MbArtist>[];
    if (deezer > 0) {
      final uitVoorraad = _koppelVoorraad[deezer];
      final k = uitVoorraad != null ? {deezer: uitVoorraad} : await bronnen.koppelingen([deezer]);
      if (k == null) return al;
      kandidaten = k[deezer] ?? const [];
    }
    MbArtist? gekozen;
    var meer = kandidaten.length > 1;
    if (kandidaten.length == 1) {
      gekozen = kandidaten.first;
    } else {
      if (kandidaten.isEmpty) {
        final l = await bronnen.opNaam(naam);
        if (l == null) return al;
        final k = artistKey(naam);
        kandidaten = [for (final a in l) if (artistKey(a.name) == k || isAansprekingVan(a.name, naam)) a];
        meer = kandidaten.length > 1;
      }
      final Map<MbArtist, int> telling;
      try {
        final van = herkenbarePlaten(naam, [
          for (final n in mijn) n.album,
          for (final n in mijn) n.titel,
          if (deezer > 0 && kandidaten.isNotEmpty) ...await _deezerPlaten(deezer),
        ]);
        telling = {};
        for (final a in kandidaten.take(kWieKandidaten)) {
          final platen = await bronnen.platen(a.mbid);
          if (platen == null) return al;
          telling[a] = herkenbarePlaten(naam, platen).intersection(van).length;
        }
      } catch (_) {
        return al; // Deezer zweeg
      }
      gekozen = _meesteDelen(telling);
    }

    if (gekozen == null) {
      final p = _Persoon('', naamgenoten: meer, ms: _nu().millisecondsSinceEpoch);
      _personen[sleutel] = p;
      _gewijzigd();
      return p;
    }
    final v = await bronnen.verwijzingen(gekozen.mbid);
    if (v == null) return _Persoon(gekozen.mbid, naamgenoten: meer, ms: 0);
    final p = _Persoon(gekozen.mbid,
        discogs: v.discogs, wikidata: v.wikidata, naamgenoten: meer, ms: _nu().millisecondsSinceEpoch);
    _personen[sleutel] = p;
    _gewijzigd();
    return p;
  }

  // ── De hele bibliotheek, op de achtergrond ─────────────────────────────────

  bool _moetNagekeken(String naam) {
    final t = _thuis[artistKey(naam)];
    return t != null && !t.nagekeken && (t.naamgenoten || (bekend(naam)?.naamgenoten ?? false));
  }

  final _kijkt = <String>{};

  /// Eén keer per artiest met naamgenoten: koos MusicBrainz of TheAudioDB vroeger op naam iemand anders, dan staat daar ook
  /// iets van in de buffers, en dat gaat weg. Een pagina vraagt dit bij het openen, [veeg] voor de hele bibliotheek.
  Future<void> kijkNa(String naam) async {
    final k = artistKey(naam);
    if (naam.contains('⟦') || _niemand.contains(k) || !_kijkt.add(k)) return;
    try {
      final w = await wie(naam);
      final t = _thuis[k];
      if (t == null || t.nagekeken || !w.mbKlaar) return;
      var anders = false;
      if (w.naamgenoten && !t.vroegerAnders) {
        final toen = w.mbid == null ? null : await bronnen.vroegerOpNaam(naam);
        final beeld = bewaardAnders == null ? false : await bewaardAnders!(naam);
        if (beeld == null) return; // straks opnieuw
        anders = beeld || (toen != null && toen.toLowerCase() != w.mbid!.toLowerCase());
      }
      _thuis[k] = (_thuis[k] ?? t).met(nagekeken: true, anders: anders);
      _gewijzigd();
      if (!anders) return;
      log?.call('$naam: onder die naam stond nog iets van een ander');
      await vergeetNaam?.call(naam, alles: true);
    } catch (e) {
      log?.call('$naam: nakijken mislukte ($e)');
    } finally {
      _kijkt.remove(k);
    }
  }

  bool _veegt = false;

  /// Zoekt voor alle [namen] uit wie het is, rustig na elkaar. Op de pc; de toestellen krijgen de lijst daarvan ([naarJson]).
  /// Eerst iedereen bij Deezer, dan met vijftig tegelijk naar MusicBrainz, dan wat er overblijft.
  Future<({int klaar, int anders, int zweeg})> veeg(Iterable<String> namen,
      {Duration adem = const Duration(milliseconds: 700), bool Function()? stop}) async {
    var klaar = 0, anders = 0, zweeg = 0;
    if (_veegt) return (klaar: 0, anders: 0, zweeg: 0);
    _veegt = true;
    bool weg() => stop?.call() ?? false;
    try {
      final te = [
        for (final n in namen)
          if (!_niemand.contains(artistKey(n)) && (bekend(n) == null || _moetNagekeken(n))) n,
      ];
      for (final n in te) {
        if (weg()) break;
        final t = _thuis[artistKey(n)];
        if (t != null && _vers(t, n)) continue;
        if (await _thuisVan(n) == null) zweeg++;
        await Future<void>.delayed(adem);
      }
      final ids = {
        for (final n in te)
          if (_thuis[artistKey(n)] case final t? when t.deezer > 0 && _personen['dz${t.deezer}'] == null) t.deezer,
      }.toList();
      for (var i = 0; i < ids.length && !weg(); i += 50) {
        final stuk = ids.skip(i).take(50).toList();
        final k = await bronnen.koppelingen(stuk);
        if (k == null) continue;
        for (final id in stuk) {
          _koppelVoorraad[id] = k[id] ?? const [];
        }
      }
      for (final n in te) {
        if (weg()) break;
        final w = await wie(n);
        if (!w.mbKlaar) {
          zweeg++;
          continue;
        }
        klaar++;
        await kijkNa(n);
        if (_thuis[artistKey(n)]?.vroegerAnders ?? false) anders++;
      }
      return (klaar: klaar, anders: anders, zweeg: zweeg);
    } finally {
      _veegt = false;
      _koppelVoorraad.clear();
      await bewaar();
    }
  }

  // ── Bewaren en delen ──────────────────────────────────────────────────────

  Timer? _straks;

  void _gewijzigd() {
    if (bestand == null) return;
    _straks ??= Timer(const Duration(seconds: 2), () {
      _straks = null;
      unawaited(bewaar());
    });
  }

  Map<String, dynamic> naarJson() => _json(_thuis.keys, _personen.keys);

  Map<String, dynamic> _json(Iterable<String> thuis, Iterable<String> personen) => {
        'v': 1,
        'thuis': {
          for (final k in thuis)
            if (_thuis[k] case final t?) k: t.toJson(),
        },
        'personen': {
          for (final k in personen)
            if (_personen[k] case final p?) k: p.toJson(),
        },
      };

  /// Het antwoord van de pc aan een toestel dat naar [naam] vraagt ([vraagPc]).
  ///
  /// Hoogstens [geduld]: weet deze pc het dan nog niet helemaal, dan krijgt het toestel wat er al is. De rest komt een vraag later.
  Future<Map<String, dynamic>> voorToestel(String naam,
      {int? deezerId, Duration geduld = const Duration(milliseconds: 1500)}) async {
    final echt = kaal(naam);
    final w = await wie(echt, deezerId: deezerId).then<ArtiestWie?>((w) => w).timeout(geduld, onTimeout: () => null);
    final k = artistKey(echt);
    return _json([k], {_persoonSleutel(echt, _thuis[k]?.deezer ?? 0), _persoonSleutel(echt, w?.deezer ?? deezerId ?? 0)});
  }

  /// Wie er vroeger op naam verkeerd gekozen werd: een toestel gooit daarvan weg wat het bewaarde ([neemOver]).
  Map<String, dynamic> vroegerVerkeerd() {
    final fout = {for (final e in _thuis.entries) if (e.value.vroegerAnders || e.value.fotoAnders) e.key: e.value};
    return _json(fout.keys, [for (final e in fout.entries) _persoonSleutel(e.value.naam, e.value.deezer)]);
  }

  /// Vraagt het de pc, en neemt over wat die zegt. Waar als er iets kwam.
  Future<bool> _vanPc(String naam, int? deezerId) async {
    final vraag = vraagPc;
    if (vraag == null) return false;
    try {
      final j = await vraag(naam, deezerId);
      if (j == null) return false;
      await neemOver(j);
      return true;
    } catch (_) {
      return false; // de pc antwoordt niet: dan zoekt dit toestel het zelf uit
    }
  }

  Future<void> _schrijfRij = Future.value();

  Future<void> bewaar() {
    _straks?.cancel();
    _straks = null;
    final f = bestand;
    if (f == null) return Future.value();
    return _schrijfRij = _schrijfRij.then((_) async {
      try {
        final tijdelijk = File('${f.path}.tmp');
        await tijdelijk.writeAsString(jsonEncode(naarJson()));
        await tijdelijk.rename(f.path);
      } catch (e) {
        log?.call('niet te bewaren: $e');
      }
    });
  }

  Future<void> laad() async {
    final f = bestand;
    if (f == null) return;
    try {
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map || j['v'] != 1) return;
      for (final e in ((j['thuis'] as Map?) ?? const {}).entries) {
        if (_Thuis.uitJson(e.value) case final t?) _thuis['${e.key}'] = t;
      }
      for (final e in ((j['personen'] as Map?) ?? const {}).entries) {
        if (_Persoon.uitJson(e.value) case final p?) _personen['${e.key}'] = p;
      }
    } catch (e) {
      log?.call('niet te lezen: $e');
    }
  }

  /// Neemt over wat de pc uitzocht ([voorToestel], [vroegerVerkeerd]). Wat de pc bewees, gaat voor wat dit toestel zelf koos.
  /// Geeft terug hoeveel artiesten hier iemand anders werden; daarvan gaat weg wat onder die naam bewaard was.
  Future<int> neemOver(Map<String, dynamic> van) async {
    if (van['v'] != 1) return 0;
    for (final e in ((van['personen'] as Map?) ?? const {}).entries) {
      final p = _Persoon.uitJson(e.value);
      final al = _personen['${e.key}'];
      if (p != null && (al == null || p.ms > al.ms)) _personen['${e.key}'] = p;
    }
    var anders = 0;
    for (final e in ((van['thuis'] as Map?) ?? const {}).entries) {
      final t = _Thuis.uitJson(e.value);
      final al = _thuis['${e.key}'];
      if (t == null || (al != null && al.bewezen && !t.bewezen)) continue;
      // Nagekeken is per toestel: elk heeft zijn eigen buffers.
      _thuis['${e.key}'] = t.met(nagekeken: (al?.nagekeken ?? false) && al!.deezer == t.deezer);
      // Nieuw hier en vroeger verkeerd gekozen, of hier iemand anders dan de pc bewees.
      final alles = al == null ? t.vroegerAnders : al.deezer != t.deezer || (t.vroegerAnders && !al.vroegerAnders);
      if (alles) anders++;
      if (alles || (t.fotoAnders && !(al?.fotoAnders ?? false))) await vergeetNaam?.call(t.naam, alles: alles);
    }
    _gewijzigd();
    return anders;
  }
}
