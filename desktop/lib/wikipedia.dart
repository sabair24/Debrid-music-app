/// De biografie van een artiest, uit Wikipedia.
///
/// **Waarom hier een tweede bron bij komt.** De app leest biografieën van TheAudioDB, en die zijn
/// kort. GEMETEN op 10-09-2026 door deze cliënt zelf te laten tellen — inleiding plus alle
/// sectieteksten — heeft de Nederlandse Wikipedia voor Michael Jackson **37.367 tekens in 26
/// secties**, tegen **2.357** uit TheAudioDB. En die 2.357 blijken een oudere KOPIE van precies
/// datzelfde artikel. Waar Wikipedia inmiddels "tussen 400 en 500 miljoen" zegt, staat er bij TheAudioDB nog
/// "tussen 300 en 400 miljoen". Het is dus niet twee bronnen naast elkaar maar dezelfde tekst,
/// afgeknipt en verouderd.
///
/// TheAudioDB blijft de terugval: niet elke act heeft een artikel.
///
/// # De weg naar het juiste artikel
///
/// Naam → MBID → Wikidata → sitelink → titel. Niet zoeken op naam: dat levert naamgenoten, dezelfde
/// val als bij `resolveArtist` ("Backstreet" mag geen "Backstreet Girls" worden). MusicBrainz heeft
/// géén relatie van het soort `wikipedia` maar wél een van het soort `wikidata` — gemeten op
/// dezelfde dag — en Wikidata geeft in één verzoek de titel in elke taal.
///
/// Lukt die weg niet, dan is er een zoekval-terug die alléén een treffer aanneemt waarvan de titel
/// na [normKey] gelijk is aan de naam. Anders: een misteken schrijven en TheAudioDB laten staan.
///
/// # Bronvermelding
///
/// De tekst is CC BY-SA. [WikiArtikel.url] hoort ONVOORWAARDELIJK onder de tekst te staan, met de
/// titel als link — niet verborgen bij ingeklapt, niet weggelaten op een televisie, niet
/// overgeslagen bij een kort artikel. Anders verspreidt de app andermans tekst zonder vermelding.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'artiestwie.dart';
import 'cachesleutel.dart';
import 'json_body.dart';
import 'musicbrainz.dart';
import 'organize.dart' show normKey;
import 'paths.dart';

/// Een bewaarde keuze "naam → artikel" met deze versie is nagekeken: het artikel hoort bij een artiest ([heeftKenmerk]).
/// Zonder (van vóór 3.9.723) kijkt [WikipediaService.titelVoor] hem één keer na.
///
/// 3 (20-12-2026): is het wel déze artiest, en niet een naamgenoot die ook artiest is ([ArtiestWijzer])?
const int kWikiNaamVersie = 3;

/// De Wikidata-kenmerken waaraan een artiest te herkennen is: een nummer bij MusicBrainz (P434), Discogs (P1953) of
/// Spotify (P1902). Op volgorde van hoe vaak ze er staan; het eerste dat er is, beslist.
const kArtiestKenmerken = ['P434', 'P1953', 'P1902'];

/// Staat er in een antwoord van `wbgetclaims` minstens één waarde voor [kenmerk]?
bool heeftKenmerk(Map<String, dynamic> j, String kenmerk) {
  final rijen = ((j['claims'] as Map?)?[kenmerk] as List?) ?? const [];
  return rijen.any((r) => ((((r as Map?)?['mainsnak'] as Map?)?['datavalue'] as Map?)?['value']) is String);
}

/// Het Wikidata-nummer uit een antwoord van `prop=pageprops&ppprop=wikibase_item` (formatversion=2), of null.
String? wikidataNummerUit(Map<String, dynamic> j) {
  final paginas = ((j['query'] as Map?)?['pages'] as List?) ?? const [];
  for (final p in paginas) {
    final q = (((p as Map?)?['pageprops'] as Map?)?['wikibase_item'] as String?)?.trim() ?? '';
    if (q.isNotEmpty) return q;
  }
  return null;
}

/// Eén sectie uit een artikel: een kop, zijn niveau, en de tekst eronder.
class WikiAfdeling {
  final int niveau;
  final String kop, tekst;
  const WikiAfdeling({required this.niveau, required this.kop, required this.tekst});

  Map<String, dynamic> toJson() => {'n': niveau, 'k': kop, 't': tekst};

  static WikiAfdeling? fromJson(Object? j) {
    if (j is! Map) return null;
    final kop = (j['k'] as String?)?.trim() ?? '';
    final tekst = (j['t'] as String?)?.trim() ?? '';
    if (kop.isEmpty || tekst.isEmpty) return null;
    return WikiAfdeling(niveau: (j['n'] as num?)?.toInt() ?? 2, kop: kop, tekst: tekst);
  }
}

/// Wat er van één Wikipedia-pagina bewaard wordt.
class WikiArtikel {
  final String taal, titel, intro;
  final List<WikiAfdeling> afdelingen;

  /// Het hoofdbeeld van de pagina, als er een is.
  ///
  /// **Let op: dit is lang niet altijd een foto.** GEMETEN over vier artiesten uit deze
  /// bibliotheek: Adele 1725×2096 (foto) · Michael Jackson 2291×3046 (foto) · Stromae 470×574
  /// (foto, kleiner dan TheAudioDB's fanart) · The Police 459×225 (`The_Police-logo.png`) · Daft
  /// Punk 381×260 (`Daft_Punk_logo.svg`). **Twee van de vier zijn een woordmerk.** Wie dit als
  /// achtergrond wil gebruiken heeft dus een logowacht nodig, niet alleen een vormtoets — een logo
  /// van 459×225 heeft verhouding 2,04 en haalt elke "is dit liggend"-poort.
  final String? beeldUrl;
  final int beeldBreedte, beeldHoogte;

  /// Wanneer dit opgehaald is, zodat een oude kopie meteen getoond kan worden terwijl er een verse
  /// achter binnenkomt.
  final int haaldMs;

  const WikiArtikel({
    required this.taal,
    required this.titel,
    required this.intro,
    this.afdelingen = const [],
    this.beeldUrl,
    this.beeldBreedte = 0,
    this.beeldHoogte = 0,
    this.haaldMs = 0,
  });

  /// De pagina zelf, voor de bronvermelding.
  String get url =>
      'https://$taal.wikipedia.org/wiki/${Uri.encodeComponent(titel.replaceAll(' ', '_'))}';

  /// Het merk staat ZOWEL in de bestandsnaam als hierin.
  ///
  /// `AlbumInfo` leerde de eerste les (een veld toevoegen aan een cache zonder de naam te wijzigen
  /// doet voor bestaande regels niets) en `ArtistArt` de tweede (een `v`-veld dat bij mismatch null
  /// teruggeeft). Een gloednieuw bestand mag ze gratis allebei hebben.
  static const schema = 1;

  bool get isEmpty => intro.trim().isEmpty && afdelingen.isEmpty;

  Map<String, dynamic> toJson() => {
        'v': schema,
        'taal': taal,
        'titel': titel,
        'intro': intro,
        'afdelingen': [for (final a in afdelingen) a.toJson()],
        if (beeldUrl != null) 'beeld': beeldUrl,
        if (beeldBreedte > 0) 'bb': beeldBreedte,
        if (beeldHoogte > 0) 'bh': beeldHoogte,
        'haald': haaldMs,
      };

  /// Null bij een ander schema — dan haalt de aanroeper hem opnieuw op.
  static WikiArtikel? fromJson(Map<String, dynamic> j) {
    if ((j['v'] as num?)?.toInt() != schema) return null;
    final taal = (j['taal'] as String?)?.trim() ?? '';
    final titel = (j['titel'] as String?)?.trim() ?? '';
    if (taal.isEmpty || titel.isEmpty) return null;
    return WikiArtikel(
      taal: taal,
      titel: titel,
      intro: (j['intro'] as String?) ?? '',
      afdelingen: [
        for (final a in (j['afdelingen'] as List?) ?? const [])
          if (WikiAfdeling.fromJson(a) case final w?) w,
      ],
      beeldUrl: j['beeld'] as String?,
      beeldBreedte: (j['bb'] as num?)?.toInt() ?? 0,
      beeldHoogte: (j['bh'] as num?)?.toInt() ?? 0,
      haaldMs: (j['haald'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Koppen die niets zeggen zodra de tabel eronder wegvalt.
///
/// `explaintext` rendert tabellen en lijsten met verwijzingen als NIETS, dus deze komen terug als
/// een kop boven een leegte. Een kopje dat opengeklapt niets toont is erger dan geen kopje.
const _staartKoppen = <String>[
  'zie ook',
  'externe links',
  'externe link',
  'literatuur',
  'bronnen noten en of referenties',
  'referenties',
  'noten',
  'voetnoten',
  'bibliografie',
  'see also',
  'external links',
  'references',
  'notes',
  'further reading',
  'bibliography',
  'citations',
];

/// Knipt een `explaintext`-uittreksel in een inleiding en losse secties.
///
/// **`exsectionformat=wiki` en niet `raw`.** GEMETEN op 10-09-2026: `raw` levert zijn
/// scheidingstekens als **U+FFFD** (`EF BF BD`) — het vervangingsteken, oftewel precies het teken
/// dat al "deze tekst is stuk" betekent. In een repo die `mojibake.dart` heeft omdat dat teken ook
/// om ándere redenen opduikt, is dat het slechtst denkbare scheidingsteken. `wiki` geeft schoon
/// `== Kop ==`.
///
/// **De terugverwijzing `\1` alléén is niet genoeg**, en dat bleek pas uit de toets. Met
/// `(.+?)` mag de luie groep het overtollige teken gewoon opslokken: in `== Scheef ===` wordt de kop
/// dan "Scheef =" en matcht `\1` de laatste twee. Vandaar `(.*?[^=\s])` — de kop mag niet op een `=`
/// eindigen, en dan is er geen manier meer om de tekens ongelijk te krijgen.
///
/// Puur en op topniveau, zodat `test/wikipedia_afdelingen_test.dart` er geen netwerk voor nodig
/// heeft.
({String intro, List<WikiAfdeling> afdelingen}) ontleedAfdelingen(String uittreksel) {
  final kopjes = RegExp(r'^(={2,6})[ \t]*(.*?[^=\s])[ \t]*\1[ \t]*$', multiLine: true);
  final treffers = kopjes.allMatches(uittreksel).toList();
  if (treffers.isEmpty) {
    return (intro: uittreksel.trim(), afdelingen: const <WikiAfdeling>[]);
  }

  final intro = uittreksel.substring(0, treffers.first.start).trim();
  final uit = <WikiAfdeling>[];
  for (var i = 0; i < treffers.length; i++) {
    final t = treffers[i];
    final eind = i + 1 < treffers.length ? treffers[i + 1].start : uittreksel.length;
    final kop = (t.group(2) ?? '').trim();
    final tekst = uittreksel.substring(t.end, eind).trim();
    // Leeg? Weglaten. Zie [_staartKoppen] — dit vangt er meer dan alleen de staart, want ook
    // "Discografie" en "Prijzen" zijn bij deze artiesten enkel een tabel.
    if (kop.isEmpty || tekst.isEmpty) continue;
    if (_staartKoppen.contains(normKey(kop))) continue;
    uit.add(WikiAfdeling(niveau: (t.group(1) ?? '==').length, kop: kop, tekst: tekst));
  }
  return (intro: intro, afdelingen: uit);
}

/// Haalt en bewaart artikelen. Eén per artiest, met een misteken als er geen is.
/// De tijd tussen twee vragen aan Wikipedia als er iemand op wacht: "Foto kiezen" stelt er elf na elkaar, en met een seconde
/// ertussen stonden de foto's er pas na tien seconden (gemeten 19-12-2026; de antwoorden zelf kostten samen 1,7).
const kWikiVlot = Duration(milliseconds: 150);

class WikipediaService {
  WikipediaService({Duration tussenpoos = const Duration(seconds: 1)}) : _gap = tussenpoos;

  /// Wikimedia vraagt om een agent die zichzelf noemt en zegt hoe je de schrijver bereikt.
  ///
  /// De derde kopie van deze tekst (`enrichment.dart` en `musicbrainz.dart` hebben er elk een).
  /// Samenvoegen is een aparte, mechanische opruiming en hoort niet in deze verbouwing thuis.
  static const _ua = 'DebridMusic/1.0 ( https://github.com/sabair24/Debrid-music-app )';

  /// Eén verzoek per seconde, via de lane die MusicBrainz al heeft.
  ///
  /// Die is statisch, generiek over een naam, `@visibleForTesting`, en hij overleeft een klok die
  /// terugloopt — dat laatste doet `CoverEnricher._audioDbSlot` niet. Een vierde eigen wachtrij
  /// bouwen zou de vierde plek zijn waar iemand die val opnieuw kan zetten.
  static const _lane = 'wikimedia';

  /// Een seconde, want dit loopt ook op de achtergrond voor honderden artiesten. Wie op het antwoord zit te kijken, vraagt
  /// [kWikiVlot].
  final Duration _gap;

  /// Hoe lang een artikel vers genoeg is. Erna wordt de oude kopie nog wél meteen getoond en
  /// ververst hij erachter — naar het model van de artiestpagina, die ook eerst tekent en dan
  /// overschrijft.
  static const _versGenoeg = Duration(days: 30);

  /// "Deze act heeft geen artikel" mag lang blijven staan; "het lukte even niet" niet.
  static const _misGevonden = Duration(days: 7);
  static const _misHaperend = Duration(hours: 1);

  Directory get _dir => Directory('$appDir${Platform.pathSeparator}wikipedia');

  File _naamFile(String naam) => naamBestandVoor(naam);

  /// Waar bewaard staat welk artikel bij [naam] hoort.
  static File naamBestandVoor(String naam) {
    final sep = Platform.pathSeparator;
    return File('$appDir${sep}wikipedia$sep${fnv1a('a1|${naam.toLowerCase()}')}.json');
  }
  File _artikelFile(String taal, String titel) =>
      File('${_dir.path}${Platform.pathSeparator}${fnv1a('t1|$taal|$titel')}.json');

  // ── Mistekens ─────────────────────────────────────────────────────────────
  // Dezelfde vorm als `musicbrainz.dart`: een gewoon JSON-bestand met alleen `_miss`, herkenbaar
  // aan zijn grootte. Zo hoeft er geen tweede soort bestand te bestaan naast de echte antwoorden.

  Map<String, dynamic> _misteken({required bool nietGevonden}) =>
      {'_miss': DateTime.now().millisecondsSinceEpoch, if (nietGevonden) '_notfound': true};

  bool _isMis(Map<String, dynamic> j) => j['_miss'] is num && j.length <= 2;

  /// Geldt dit misteken nog? Zo ja: niet opnieuw vragen.
  bool _misGeldt(Map<String, dynamic> j) {
    final toen = DateTime.fromMillisecondsSinceEpoch((j['_miss'] as num).toInt());
    final duur = j['_notfound'] == true ? _misGevonden : _misHaperend;
    return DateTime.now().difference(toen) <= duur;
  }

  Future<Map<String, dynamic>?> _lees(File f) async {
    try {
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _schrijf(File f, Map<String, dynamic> j) async {
    try {
      await _dir.create(recursive: true);
      await f.writeAsString(jsonEncode(j));
    } catch (_) {/* een cache die niet geschreven kan worden kost één herhaald verzoek */}
  }

  /// Ging een vraag mis (geen verbinding, geen 200)? Dan is "niets gevonden" niet te geloven, en
  /// wordt het maar een uur onthouden in plaats van een week ([_misHaperend]). Hiervoor werd elke
  /// hapering zeven dagen lang als "deze act heeft geen artikel" bewaard.
  bool _haperde = false;

  Future<Map<String, dynamic>?> _haal(Uri url) async {
    try {
      await MusicBrainzService.laneSlot(_lane, _gap);
      final r = await http
          .get(url, headers: {'User-Agent': _ua, 'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) {
        _haperde = true;
        return null;
      }
      final j = jsonBody(r);
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      _haperde = true;
      return null;
    }
  }

  // ── Naam naar titel ───────────────────────────────────────────────────────

  /// Welke pagina bij deze artiest hoort, en in welke taal.
  ///
  /// Apart bewaard van het artikel zelf: dit kost twee verzoeken en verandert vrijwel nooit,
  /// terwijl het artikel wél ververst wordt.
  Future<({String taal, String titel})?> titelVoor(String naam, {String? mbid}) async {
    final f = _naamFile(naam);
    final bewaard = await _lees(f);
    if (bewaard != null) {
      if (_isMis(bewaard)) {
        if (_misGeldt(bewaard)) return null;
      } else {
        final taal = (bewaard['taal'] as String?) ?? '';
        final titel = (bewaard['titel'] as String?) ?? '';
        if (taal.isNotEmpty && titel.isNotEmpty) {
          final q = (bewaard['q'] as String?)?.trim() ?? '';
          final al = ArtiestWijzer.vast?.bekend(naam);
          final moet = al?.wikidata;
          // Uit versie 2 is al bekend dat het een artiest is. Heet niemand anders zo, dan is dat genoeg.
          final goed = bewaard['v'] == kWikiNaamVersie || (bewaard['v'] == 2 && al != null && !al.naamgenoten);
          if (goed && (moet == null || q.isEmpty || q == moet)) return (taal: taal, titel: titel);
          // Van vóór 3.9.723: toen kon een naamgenoot erin komen (Milow de gemeente). Eén keer nakijken.
          final w = await ArtiestWijzer.vraag(naam);
          final klopt = q.isNotEmpty ? await _past(q, w) : await _artikelIsArtiest(taal, titel, w);
          if (klopt == null) return (taal: taal, titel: titel); // Wikidata zweeg: voorlopig houden, later nakijken
          if (klopt) {
            await _schrijf(f, {...bewaard, 'v': kWikiNaamVersie});
            return (taal: taal, titel: titel);
          }
          // Geen artiest: opnieuw zoeken, hieronder. Hem nog eens tegenkomen kost niets ([_oordeel]).
        }
      }
    }

    _haperde = false;
    final gevonden = await _zoekTitel(naam, mbid: mbid);
    if (gevonden == null) {
      await _schrijf(f, _misteken(nietGevonden: !_haperde));
      return null;
    }
    await _schrijf(f, {'taal': gevonden.taal, 'titel': gevonden.titel, 'q': gevonden.q, 'v': kWikiNaamVersie});
    return (taal: gevonden.taal, titel: gevonden.titel);
  }

  Future<({String taal, String titel, String? q})?> _zoekTitel(String naam, {String? mbid}) async {
    final w = await ArtiestWijzer.vraag(naam);
    final echt = ArtiestWijzer.kaal(naam);
    // 1. Over Wikidata, als MusicBrainz de artiest kent. Dit is de weg zonder gokwerk.
    var q = w?.wikidata ?? (mbid == null ? null : await MusicBrainzService().wikidataId(mbid));
    final zeker = q != null;
    // Heten er meer zo en zweeg MusicBrainz, dan niet gokken: straks opnieuw.
    if (!zeker && w != null && !w.opNaamMag && !w.mbKlaar) {
      _haperde = true;
      return null;
    }
    q ??= await _wikidataViaNaam(echt, w);
    if (q != null) {
      final sitelink = await _sitelink(q);
      if (sitelink != null) return (taal: sitelink.taal, titel: sitelink.titel, q: q);
      // Dit is hem, en hij heeft geen artikel in het Nederlands of het Engels. Op naam verder zoeken vindt dan een ander.
      if (zeker && w != null && !w.opNaamMag) return null;
    }
    // 2. Zoeken op naam, en ALLEEN een titel aannemen die na normKey gelijk is. Zonder die tucht
    //    wordt "Air" het scheikundige artikel en "Bush" een president. En alleen het artikel van een artiest: een gelijke
    //    titel alleen is niet genoeg ([_artikelIsArtiest]).
    for (final taal in ['nl', 'en']) {
      final j = await _haal(Uri.parse('https://$taal.wikipedia.org/w/api.php'
          '?action=query&list=search&srsearch=${Uri.encodeQueryComponent(echt)}'
          '&srlimit=3&format=json&formatversion=2'));
      final rijen = ((j?['query'] as Map?)?['search'] as List?) ?? const [];
      for (final rij in rijen) {
        final titel = ((rij as Map?)?['title'] as String?)?.trim() ?? '';
        if (titel.isNotEmpty && normKey(titel) == normKey(echt) && await _artikelIsArtiest(taal, titel, w) == true) {
          return (taal: taal, titel: titel, q: null);
        }
      }
    }
    return null;
  }

  /// Is item [q] deze artiest? Zonder [w], of als niemand anders zo heet: is het een artiest ([_isArtiest])? Heten er meer zo,
  /// dan moet het item zijn nummer bij MusicBrainz (P434) of Deezer (P2722) dragen. Null: Wikidata zweeg.
  Future<bool?> _past(String q, ArtiestWie? w) async {
    if (w == null || (w.opNaamMag && w.wikidata == null)) return _isArtiest(q);
    if (w.wikidata != null) return q == w.wikidata;
    for (final (kenmerk, nummer) in [('P434', w.mbid?.toLowerCase()), ('P2722', w.deezer?.toString())]) {
      if (nummer == null) continue;
      final waarden = await _waarden(q, kenmerk);
      if (waarden == null) return null;
      if (waarden.contains(nummer)) return true;
    }
    return false;
  }

  /// De waarden van [kenmerk] bij item [q], in kleine letters. Null als Wikidata niet antwoordde.
  Future<List<String>?> _waarden(String q, String kenmerk) async {
    final j = await _haal(Uri.parse('https://www.wikidata.org/w/api.php'
        '?action=wbgetclaims&entity=${Uri.encodeQueryComponent(q)}&property=$kenmerk&format=json'));
    if (j == null) return null;
    return [
      for (final r in ((j['claims'] as Map?)?[kenmerk] as List?) ?? const [])
        if ((((r as Map?)?['mainsnak'] as Map?)?['datavalue'] as Map?)?['value'] case final String v) v.trim().toLowerCase(),
    ];
  }

  /// Is dit Wikidata-item een artiest? Ja als het een nummer heeft bij MusicBrainz, Discogs of Spotify
  /// ([kArtiestKenmerken]) — een gemeente, een rivier of een scheikundig element heeft dat nooit. Null: Wikidata
  /// antwoordde niet, dan weten we het niet.
  ///
  /// **Waarom.** Saber, 11-11-2026, schermafdruk van de artiestpagina van Milow: onder "Over Milow · Wikipedia" stond
  /// *"Milow is een gemeente in de Duitse deelstaat Mecklenburg-Voor-Pommeren"*. Wikidata geeft bij "Milow" eerst de
  /// gemeente (Q674445), dan pas de zanger (Q784453), en [_wikidataViaNaam] nam de eerste met dezelfde naam.
  Future<bool?> _isArtiest(String q) async {
    final al = _oordeel[q];
    if (al != null) return al;
    for (final kenmerk in kArtiestKenmerken) {
      final j = await _haal(Uri.parse('https://www.wikidata.org/w/api.php'
          '?action=wbgetclaims&entity=${Uri.encodeQueryComponent(q)}&property=$kenmerk&format=json'));
      if (j == null) return null;
      if (heeftKenmerk(j, kenmerk)) return _oordeel[q] = true;
    }
    return _oordeel[q] = false;
  }

  /// Wat [_isArtiest] binnen deze zoektocht al wist: de gemeente Milow komt via Wikidata én via de zoekval in nl en en
  /// voorbij, en elke keer drie verzoeken op een rij van één per seconde.
  final _oordeel = <String, bool>{};

  /// De MusicBrainz-nummers (P434) van een Wikidata-item, klein geschreven. Leeg als het er geen heeft; null als Wikidata
  /// niet antwoordde.
  Future<List<String>?> musicBrainzNummers(String q) => _waarden(q, 'P434');

  /// Wie Wikipedia onder [naam] verstaat, als MusicBrainz-nummers: het Wikidata-item van het artikel (zoals [titelVoor] het
  /// koos). Leeg als er geen artikel is; null als Wikimedia niet antwoordde.
  Future<List<String>?> musicBrainzNummersVoor(String naam) async {
    var q = await wikidataVoor(naam);
    if (q == null) {
      final t = await titelVoor(naam);
      if (t == null) return _haperde ? null : const [];
      q = await wikidataVoor(naam);
    }
    if (q == null) return const [];
    return musicBrainzNummers(q);
  }

  /// [_isArtiest] voor een artikel: via het Wikidata-nummer dat bij de pagina hoort.
  Future<bool?> _artikelIsArtiest(String taal, String titel, [ArtiestWie? w]) async {
    final j = await _haal(Uri.parse('https://$taal.wikipedia.org/w/api.php'
        '?action=query&prop=pageprops&ppprop=wikibase_item&titles=${Uri.encodeQueryComponent(titel)}'
        '&format=json&formatversion=2'));
    if (j == null) return null;
    final q = wikidataNummerUit(j);
    return q == null ? false : _past(q, w);
  }

  /// Wikidata's eigen zoekfunctie, als er geen MBID is.
  Future<String?> _wikidataViaNaam(String naam, [ArtiestWie? w]) async {
    final j = await _haal(Uri.parse('https://www.wikidata.org/w/api.php'
        '?action=wbsearchentities&search=${Uri.encodeQueryComponent(naam)}'
        '&language=nl&uselang=nl&type=item&limit=${w == null || w.opNaamMag ? 3 : 10}&format=json'));
    for (final rij in (j?['search'] as List?) ?? const []) {
      if (rij is! Map) continue;
      final label = (rij['label'] as String?)?.trim() ?? '';
      final id = rij['id'] as String?;
      // Niet de eerste met dezelfde naam, maar de eerste ARTIEST met dezelfde naam ([_isArtiest]).
      if (id == null || normKey(label) != normKey(naam)) continue;
      if (await _past(id, w) == true) return id;
    }
    return null;
  }

  /// Het Wikidata-nummer van deze artiest, zoals [titelVoor] het bewaarde — alleen van schijf, zonder
  /// verzoek. Voor `wikifotos.dart`: de foto's komen uit het Engelse artikel, en dat vind je via dit
  /// nummer, ook als de biografie zelf Nederlands is.
  ///
  /// Alleen een nagekeken keuze ([kWikiNaamVersie]); een oudere laat [titelVoor] eerst nakijken.
  Future<String?> wikidataVoor(String naam) async {
    if (ArtiestWijzer.vast?.bekend(naam)?.wikidata case final q?) return q;
    final j = await _lees(_naamFile(naam));
    if (j == null || _isMis(j) || j['v'] != kWikiNaamVersie) return null;
    final q = (j['q'] as String?)?.trim() ?? '';
    return q.isEmpty ? null : q;
  }

  /// De artikeltitel bij een Wikidata-nummer, Nederlands vóór Engels.
  Future<({String taal, String titel})?> _sitelink(String q) async {
    final j = await _haal(Uri.parse('https://www.wikidata.org/w/api.php'
        '?action=wbgetentities&ids=$q&props=sitelinks&sitefilter=nlwiki%7Cenwiki&format=json'));
    final links = (((j?['entities'] as Map?)?[q] as Map?)?['sitelinks'] as Map?) ?? const {};
    for (final (sleutel, taal) in [('nlwiki', 'nl'), ('enwiki', 'en')]) {
      final titel = ((links[sleutel] as Map?)?['title'] as String?)?.trim() ?? '';
      if (titel.isNotEmpty) return (taal: taal, titel: titel);
    }
    return null;
  }

  // ── Het artikel ───────────────────────────────────────────────────────────

  /// De biografie van deze artiest, of null als Wikipedia hem niet heeft.
  ///
  /// [fetch] op false leest alleen van schijf en doet géén enkel verzoek — dezelfde stand die
  /// `CoverEnricher.albumInfo` heeft, zodat een scherm meteen kan tekenen met wat er al ligt.
  Future<WikiArtikel?> artikel(String naam, {String? mbid, bool fetch = true}) async {
    final waar = await (fetch
        ? titelVoor(naam, mbid: mbid)
        : _lees(_naamFile(naam)).then((j) {
            if (j == null || _isMis(j)) return null;
            final taal = (j['taal'] as String?) ?? '';
            final titel = (j['titel'] as String?) ?? '';
            return taal.isEmpty || titel.isEmpty ? null : (taal: taal, titel: titel);
          }));
    if (waar == null) return null;

    final f = _artikelFile(waar.taal, waar.titel);
    final bewaard = await _lees(f);
    WikiArtikel? oud;
    if (bewaard != null && !_isMis(bewaard)) oud = WikiArtikel.fromJson(bewaard);
    if (!fetch) return oud;

    final vers = oud != null &&
        DateTime.now()
                .difference(DateTime.fromMillisecondsSinceEpoch(oud.haaldMs))
                .compareTo(_versGenoeg) <=
            0;
    if (vers) return oud;

    final nieuw = await _haalArtikel(waar.taal, waar.titel);
    if (nieuw == null) return oud; // niets nieuws? dan blijft de oude kopie staan
    await _schrijf(f, nieuw.toJson());
    return nieuw;
  }

  Future<WikiArtikel?> _haalArtikel(String taal, String titel) async {
    // Eén verzoek voor alle drie: de tekst, het hoofdbeeld en het Wikidata-nummer.
    final j = await _haal(Uri.parse('https://$taal.wikipedia.org/w/api.php'
        '?action=query&prop=extracts%7Cpageimages%7Cpageprops'
        '&explaintext=1&exsectionformat=wiki'
        '&piprop=original%7Cthumbnail&pithumbsize=2560'
        '&titles=${Uri.encodeQueryComponent(titel)}&format=json&formatversion=2'));
    final paginas = ((j?['query'] as Map?)?['pages'] as List?) ?? const [];
    if (paginas.isEmpty) return null;
    final p = paginas.first as Map<String, dynamic>;
    final uittreksel = (p['extract'] as String?)?.trim() ?? '';
    if (uittreksel.isEmpty) return null;

    final stukken = ontleedAfdelingen(uittreksel);
    // De MINIATUUR bewaren en niet het origineel: Wikimedia schaalt server-side naar
    // `pithumbsize`, dus het bestand komt al op het plafond binnen zonder dat wij één pixel
    // decoderen. De opgegeven maat van het ORIGINEEL blijft wel staan, want daarop wordt gescoord.
    final mini = p['thumbnail'] as Map?;
    final orig = p['original'] as Map?;
    return WikiArtikel(
      taal: taal,
      titel: (p['title'] as String?)?.trim() ?? titel,
      intro: stukken.intro,
      afdelingen: stukken.afdelingen,
      beeldUrl: _zonderVolgsleutels((mini?['source'] ?? orig?['source']) as String?),
      beeldBreedte: (orig?['width'] as num?)?.toInt() ?? 0,
      beeldHoogte: (orig?['height'] as num?)?.toInt() ?? 0,
      haaldMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Wikimedia plakt sinds kort `?utm_source=…&utm_campaign=api` achter beeld-urls.
  ///
  /// Die staart hoort niet bij de identiteit van het bestand en hij verandert. Bewaar je hem mee,
  /// dan is dezelfde foto morgen een andere sleutel, en dan haalt de app hem opnieuw op en zet hij
  /// een tweede kopie op schijf.
  static String? _zonderVolgsleutels(String? url) {
    if (url == null || url.isEmpty) return null;
    final i = url.indexOf('?');
    return i < 0 ? url : url.substring(0, i);
  }
}
