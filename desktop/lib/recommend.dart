import 'dart:math';
import 'aanbevolen.dart'
    show
        Kandidaat,
        kAanbevolenKandidaten,
        kAanbevolenToppers,
        kAanbevolenVoorraad,
        kAanbevolenVoorraadPerArtiest,
        kiesNummers,
        losseZaden,
        rangschikKandidaten,
        verdeelOverZaden;

import 'artiestwie.dart';
import 'deezerbaan.dart';
import 'isrc.dart' as isrc;
import 'radiobuurt.dart';
import 'radiokeuze.dart' show Uitvoering, basisTitel, eigenSleutel, nooitOpRadio, uitvoeringVan, zelfdeArtiest;
import 'radiolijst.dart';
import 'radiosmaak.dart';

import 'models.dart' show Track;
import 'nieuwe_releases.dart' show hoofdartiest;
import 'organize.dart' show artistKey, isAansprekingVan, kAansprekingWint, normKey;

/// De sleutel waarop "heb ik dit al?" beantwoord wordt.
///
/// Versiemarkeringen gaan eruit — "(2012 Remaster)", "[Live]", "- Single Version" — en alles vanaf
/// " feat" ook, zodat een schoon bestand in de bibliotheek matcht met een Deezer-titel die ze wél
/// draagt, en andersom.
///
/// Dat het zo los is, is met opzet. Bezit je een nummer, dan hoef je het niet aanbevolen te krijgen
/// omdat het een andere mix is. De strengere weg bestaat ook — `LibraryStore.ownedTrack` houdt de
/// markeringen juist vast — maar die beantwoordt een andere vraag: "heb ik precies dít bestand?".
String recNorm(String s) {
  var x = ontsensureer(s.toLowerCase());
  x = x.replaceAll(RegExp(r'[\(\[].*?[\)\]]'), ' ');
  final f = x.indexOf(' feat');
  if (f > 0) x = x.substring(0, f);
  // Over [normKey], die een accent omzet naar zijn letter. Hier verdween de letter mee: "María" werd "mara", en dan had je
  // "Maria" niet (Saber, 29-12-2026).
  return normKey(x).replaceAll(' ', '');
}

/// De sleutel van een nummer om te weten of je het al hebt: hoofdartiest en titel, zonder versie, gast, accent of spatie.
/// Ook de artiest zonder spatie: Deezer schrijft "Groove Zone" en "C.M.", in de bibliotheek staan "GrooveZone" en "Cm"
/// (29-12-2026).
String nummerSleutel(String artiest, String titel) => '${_artiestDicht(hoofdartiest(artiest))}|${recNorm(titel)}';

String _artiestDicht(String naam) => artistKey(naam).replaceAll(' ', '');

final _artiestenRij = RegExp(r'\s*,\s*|\s+&\s+|\s+x\s+|\s+and\s+|\s+en\s+', caseSensitive: false);

/// Alle sleutels waaronder dit nummer bekend kan staan: [nummerSleutel], en elke artiest in een rij als "Elton John, Tim
/// Rice, Hans Zimmer" of "Simon & Garfunkel" apart. Aan beide kanten van de vergelijking, want ook het voorstel kan de
/// langere naam dragen: "Tom Petty And The Heartbreakers" tegen "Tom Petty" in de bibliotheek.
Iterable<String> nummerSleutels(String artiest, String titel) sync* {
  yield nummerSleutel(artiest, titel);
  final delen = hoofdartiest(artiest).split(_artiestenRij);
  if (delen.length < 2) return;
  final t = recNorm(titel);
  for (final d in delen) {
    if (d.trim().isNotEmpty) yield '${_artiestDicht(d)}|$t';
  }
}

/// Woorden die vaak met sterretjes geschreven worden, zonder sterretjes ([ontsensureer]).
const kVloekwoorden = [
  'motherfucker', 'motherfuckers', 'fucking', 'fucked', 'fucker', 'fuck', 'shit', 'bitches', 'bitch', 'asshole',
  'ass', 'damn', 'dick', 'pussy', 'niggas', 'nigga', 'cunt', 'bastard', 'whore', 'hoes', 'hoe', 'cock', 'hell',
];

/// Een gecensureerd woord ("b**ch", "f*ck", "sh*t", "n***as") als het woord dat er staat: elk sterretje is één letter,
/// en het moet een woord uit [kVloekwoorden] zijn. Wat daar niet op past, blijft staan (en [recNorm] laat de
/// sterretjes dan weg, zoals vroeger).
///
/// **Waarom (Saber, 28-11-2026).** Ontdek gaf "Britney Spears — Work Bitch", terwijl hij "Work B**ch" al had:
/// [recNorm] maakte er "workbch" en "workbitch" van, en die verschillen.
String ontsensureer(String s) {
  if (!s.contains('*')) return s;
  return s.replaceAllMapped(RegExp(r'[a-z]*\*+[a-z*]*', caseSensitive: false), (m) {
    final w = m[0]!.toLowerCase();
    // Minstens één echte letter: "***" alleen zegt niet welk woord het is.
    if (!w.contains(RegExp('[a-z]'))) return m[0]!;
    final patroon = RegExp('^${w.replaceAll('*', '[a-z]')}\$');
    for (final v in kVloekwoorden) {
      if (patroon.hasMatch(v)) return v;
    }
    return m[0]!;
  });
}

/// De sleutels van alles wat er al staat, om aanbevelingen tegen te houden.
Set<String> bezitSleutels(Iterable<Track> eigen) =>
    {for (final t in eigen) ...nummerSleutels(t.artist, t.title)};

/// De aanbevelingen die nog níét in de bibliotheek staan.
///
/// "Aanbevolen voor jou" hield zijn uitkomst nergens tegen de bibliotheek. De sprong via verwante
/// artiesten nijgt naar onbekend werk, maar verwante artiesten van jouw eigen bibliotheek zijn
/// geregeld je eigen bibliotheek — en dan staat er een rij met muziek die je al hebt.
///
/// Alleen op NUMMERS filteren en niet op artiesten: dat je iemand kent betekent niet dat hij nooit meer
/// langs mag komen.
List<RecTrack> nogNietInBezit(List<RecTrack> recs, Set<String> bezit) =>
    [for (final r in recs) if (!nummerSleutels(r.artist, r.title).any(bezit.contains)) r];

/// Which of Deezer's artist hits is the artist actually meant.
///
/// Deezer's artist search is not ranked by popularity, and the difference is not subtle: searching
/// "Adele" puts "Adele & The Chandeliers" (41 fans) first and the real Adele (15,429,227) fifth;
/// "Michael Jackson" leads with an 86-fan account. Taking row one — which is what asking for
/// limit=1 did — built the entire radio around a namesake with no catalogue, so /radio answered
/// "no data" and the Radio button came back empty.
///
/// The rule: the name has to be the name that was asked for, and among those, the one people
/// actually listen to. Fan count is the only popularity signal Deezer gives without a key, and it
/// separates fifteen million from forty-one without ambiguity. An exact name always outranks fans,
/// so "Enrique Iglesias & Ana Mena" can never win the query "Enrique Iglesias" — a collaboration
/// is a different act, however popular.
///
/// Names are compared through [artistKey], so "Beyonce" finds "Beyoncé".
///
/// **En de naam moet er wél iets mee te maken hebben.** Fans beslisten hier tussen ALLE treffers,
/// ook die waarvan de naam niets met de vraag te maken had — en Deezers zoekfunctie is losjes. Vraag
/// je een act uit een radioplan op die Deezer niet zo spelt, dan won gewoon de bekendste naam die
/// toevallig in de uitslag stond. Zo belandde er een traag U2-nummer midden in een eurodance-radio:
/// niet omdat het model U2 noemde, maar omdat een naam die erop leek nergens te vinden was en U2
/// vijf miljoen luisteraars heeft. Eén zaadartiest zonder nummers kost niets — er staan er veertig
/// in een plan — maar de complete discografie van een wildvreemde artiest bederft de hele radio.
/// Uit zoektreffers de nummers van artiest [id], populairste eerst. Zie `RecommendService._top`:
/// de terugval voor de dag dat Deezer's `/artist/{id}/top` niets meer teruggaf.
List<Map> topUitZoeken(List<dynamic> treffers, int id) {
  final eigen = [
    for (final t in treffers)
      if (t is Map && (((t['artist'] as Map?)?['id']) as num?)?.toInt() == id) t
  ];
  eigen.sort((a, b) => ((b['rank'] as num?) ?? 0).compareTo((a['rank'] as num?) ?? 0));
  return eigen;
}

/// Uit zoektreffers op naam en titel: het id van de artiest met die naam bij wie dit nummer het vaakst staat (een
/// nummer staat vaak ook op verzamelaars), of null als het bij niemand met die naam staat. Zie
/// `RecommendService.artiestVanNummer`.
int? artiestUitNummers(List<dynamic> treffers, String artiest, String titel) {
  final t = basisTitel(titel);
  final tel = <int, int>{};
  for (final r in treffers) {
    if (r is! Map) continue;
    final a = r['artist'];
    if (a is! Map || a['id'] is! num) continue;
    if (!zelfdeArtiest('${a['name'] ?? ''}', artiest) || basisTitel('${r['title'] ?? ''}') != t) continue;
    final id = (a['id'] as num).toInt();
    tel[id] = (tel[id] ?? 0) + 1;
  }
  if (tel.isEmpty) return null;
  // De meeste treffers; bij gelijkstand de eerste (Deezer zet de beste treffer vooraan — een Map onthoudt de
  // volgorde van toevoegen).
  return tel.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

int? pickArtist(List<dynamic> hits, String wanted) {
  final want = artistKey(wanted);
  final alle = [for (final h in hits) if (h is Map && h['id'] != null) h];
  // Bij een korte naam alleen een exacte treffer. "U96" en "U2" schelen één teken en zijn twee
  // verschillende werelden; bij drie tekens zegt "lijkt erop" niets meer.
  bool verwant(Object? naam) {
    final k = artistKey('${naam ?? ''}');
    if (k == want) return true;
    if (k.length < 4 || want.length < 4) return false;
    return k.contains(want) || want.contains(k);
  }

  final rows = [for (final r in alle) if (verwant(r['name'])) r];
  if (rows.isEmpty) return null;
  int fans(dynamic r) => (r['nb_fan'] as num?)?.toInt() ?? 0;
  var besteExact = 0;
  for (final r in rows) {
    if (artistKey('${r['name'] ?? ''}') == want && fans(r) > besteExact) besteExact = fans(r);
  }
  // Exacte naam eerst, tenzij de echte er een aanspreking voor heeft: zie [isAansprekingVan].
  int rang(dynamic r) {
    final naam = '${r['name'] ?? ''}';
    if (isAansprekingVan(naam, wanted) && fans(r) >= besteExact * kAansprekingWint) return 0;
    return artistKey(naam) == want ? 1 : 2;
  }

  rows.sort((a, b) {
    final s = rang(a).compareTo(rang(b));
    return s != 0 ? s : fans(b).compareTo(fans(a));
  });
  return (rows.first['id'] as num?)?.toInt();
}

/// A recommended track (metadata only) — resolved to a playable source on demand.
/// Hoeveel nummers uit één modellijst er hoogstens aan de tweede catalogus gevraagd worden. Apple staat ongeveer
/// twintig vragen per minuut toe, en een lijst van 36 miste er op 22-10-2026 acht.
const int kEldersPerLijst = 12;

/// Een nummer dat het model noemde, uit [tracks], of null: dezelfde artiest en hetzelfde liedje
/// ([eigenSleutel], dus zonder wat er tussen haakjes staat), het origineel liever dan een bewerking.
///
/// Voor wat Deezer niet kent ([RecommendService.lijstOpDeezer]). De plek krijgt JOUW titel en lengte,
/// zodat het plan er je eigen bestand bij vindt en een bewerking als bewerking telt (hoogstens twee per
/// tien). De index wordt één keer gebouwd; de functie die terugkomt is per nummer een opzoeking.
RecTrack? Function(AiNummer n) eigenVoorModel(Iterable<Track> tracks) {
  final index = <String, List<Track>>{};
  for (final t in tracks) {
    if (nooitOpRadio(t.title)) continue;
    (index[eigenSleutel(t.artist, t.title)] ??= []).add(t);
  }
  int bewerking(Track t) => uitvoeringVan(t.title) == Uitvoering.bewerking ? 1 : 0;
  return (n) {
    final k = [...?index[eigenSleutel(n.artiest, n.titel)]]..sort((a, b) => bewerking(a).compareTo(bewerking(b)));
    if (k.isEmpty) return null;
    final t = k.first;
    return RecTrack(t.artist, t.title, null, album: t.album, seconds: t.duration?.inSeconds ?? 0);
  };
}

class RecTrack {
  final String artist;
  final String title;
  final String? cover;

  /// Which record it is on, and Deezer's id for it. Empty and 0 when the source did not say.
  ///
  /// Both were always in the answer — the cover above is that same album's — and throwing them away
  /// is why a tile under "Aanbevolen voor jou" could only start playing. Every other row on that
  /// screen opens the album; this one now can too.
  final String album;
  final int albumId;

  /// Hoe lang het nummer duurt, in seconden — 0 als de bron het niet zei.
  ///
  /// Stond ook altijd al in het antwoord en werd weggegooid. Het doet er pas toe sinds de radio
  /// nummers ophaalt: zonder looptijd beantwoordt de bibliotheek "die heb je al" op artiest + titel
  /// alleen, en dan wordt een heropname als mindere dubbel van schijf gewist. Zie `TrackTags.seconds`
  /// voor het gemelde Sting-geval.
  final int seconds;

  /// Hoe bekend het nummer is volgens Deezer (`rank`, hoger is bekender) — 0 als de bron het niet
  /// zei. Zie `radiosmaak.dart`: daarop kiest de radio tussen Bekend en Ontdekken.
  final int rank;

  /// Deezers id voor de artiest — 0 als de bron het niet zei. Een naam alleen is niet genoeg: "Camille"
  /// is bij Deezer op naam de Franse (646), en de Vlaamse (108271532) vind je alleen via de buurt.
  final int artistId;

  /// Deezers id voor het nummer zelf — 0 als de bron het niet zei. Stond altijd in `/search` en werd weggegooid; de
  /// AI-lijst (ai_lijst.dart) bewaart het, zodat een regel later precies dit nummer is.
  final int deezerId;

  /// Een fragment van 30 s om te beluisteren zonder iets te downloaden (Deezer `preview`, iTunes `previewUrl`), of
  /// null. Saber, 23-11-2026: "ja van deezer" — de voorproef in de AI-lijst.
  final String? preview;
  const RecTrack(this.artist, this.title, this.cover,
      {this.album = '',
      this.albumId = 0,
      this.seconds = 0,
      this.rank = 0,
      this.artistId = 0,
      this.deezerId = 0,
      this.preview});

  /// True when there is a record to open rather than only a song to play.
  bool get hasAlbum => albumId > 0 && album.trim().isNotEmpty && artist.trim().isNotEmpty;
  String get query => artist.isEmpty ? title : '$artist $title';
}

/// Recommendation engine (Deezer, keyless): artist radio + related artists,
/// for Radio / Smart Shuffle / discovery.
/// Welke buren deze radio meeneemt, uit alles wat het archief aanbiedt.
///
/// **Waarom dit een eigen functie is.** Diezelfde winst staat tien regels verderop al uitgeschreven
/// voor [RecommendService.discover]: *"`related?limit=20` kost exact hetzelfde ene verzoek —
/// nagemeten: Deezer geeft er standaard twintig terug"*. In de radio was hij nooit toegepast; die
/// vroeg er vier en gebruikte altijd diezelfde vier.
///
/// **Gemeten op 12-09-2026.** Radio vanaf Michael Jackson - Billie Jean, twee uur laten lopen. Het
/// plan bestond uit de vijftien eigen toppers, de "similar"-stroom van Deezer, en de toppers van
/// precies VIER buren. Van de eerste zes nummers die klonken waren er vier van Michael Jackson
/// zelf — de vaste vier buren leveren te weinig om daar tegenop te wegen, en bij de volgende radio
/// rond dezelfde artiest zijn het opnieuw diezelfde vier.
///
/// Nul extra verzoeken, en het is wat een tweede radio rond dezelfde artiest pas anders maakt.
List<T> kiesBuren<T>(List<T> alle, int hoeveel, Random? toeval) {
  if (alle.length <= hoeveel) return List<T>.from(alle);
  return ([...alle]..shuffle(toeval)).take(hoeveel).toList();
}

/// Waar de radio zijn extra buren vandaan haalt.
///
/// Een functie en geen `AiService`, zodat `recommend.dart` niets van taalmodellen hoeft te weten en
/// een toets hem kan invullen zonder sleutel. `startRadio` vult hem in; op een gekoppeld toestel
/// staat er geen sleutel en blijft hij leeg.
typedef Buurtbron = Future<List<Buurman>> Function(
    String artiest, String? titel, List<String> deezerBuren);

/// Hoelang een radio op het model wacht voor hij zonder hem begint: NIET.
///
/// **Waarom deze grens weg is.** Hij stond op acht seconden, en dat leek redelijk. Gemeten op
/// 12-09-2026 met een werkende sleutel: het model antwoordde na 25 tot 30 seconden — elke keer
/// ruim ná die grens. Het gevolg was stil en beroerd: `warm.log` meldde keurig "24 namen van het
/// model", en er kwam er géén enkele in de rij, want `mixRadio` was allang doorgelopen met een lege
/// lijst. Een tijdslimiet die altijd afloopt is geen tijdslimiet maar een uitschakelaar.
///
/// Langer wachten is geen oplossing: een radio die na de knop een halve minuut zwijgt is stuk. De
/// radio begint daarom meteen met wat Deezer geeft, en [RecommendService.buurtErbij] schuift de
/// namen van het model erbij zodra ze er zijn — zie [RadioBesturing.voegBij].

/// Hoeveel van de voorgestelde namen er per radio werkelijk opgezocht worden.
///
/// Het model geeft er [kMaxBuren] (24). Elke naam kost bij Deezer twee verzoeken uit hetzelfde
/// budget als de rest van de app — vijftig per vijf seconden, zie `deezerbaan.dart`. Twaalf is de
/// helft van die lijst, en omdat het elke keer een ANDERE twaalf zijn levert dezelfde artiest twee
/// keer achter elkaar een andere radio op.
const int kBurenPerRadio = 12;

/// Deezer telt per vijf seconden (zie `deezerbaan.dart`): wie na een weigering eerder terugkomt,
/// valt nog in hetzelfde venster.
const Duration kDeezerAdem = Duration(seconds: 5);

/// Een heruitgave: een album of een track die zegt dat hij later opnieuw uitkwam. Het jaar daarvan is
/// niet het jaar van het nummer — zie [RecommendService.albumJaar].
final RegExp _heruitgave = RegExp(
    r'\b(remaster(ed)?|anniversary|deluxe|expanded|reissue|re-issue)\b',
    caseSensitive: false);

/// Een live-opname, in de titel of op het album: een andere opname dan die uit de studio — zie
/// [RecommendService.isrcJaar].
final RegExp _liveOpname = RegExp(r'\b(live|broadcasts?|unplugged|in concert)\b', caseSensitive: false);

class RecommendService {
  /// [haal] en [adem] zijn er voor de toetsen; de app gebruikt de rijbaan en vijf seconden.
  RecommendService({Future<Map<String, dynamic>?> Function(String url)? haal, this.adem = kDeezerAdem})
      : _haal = haal ?? DeezerBaan.haal;

  static const _base = 'https://api.deezer.com';

  final Future<Map<String, dynamic>?> Function(String url) _haal;

  /// Hoelang [lijstOpDeezer] wacht voor het de nummers zonder antwoord nog eens vraagt.
  final Duration adem;

  /// Waar de laatste aanroep op stukliep, of leeg. Zie [CatalogService.laatsteFout] — dezelfde
  /// reden: een weigering en een lege oogst zagen er van buiten hetzelfde uit.
  String laatsteFout = '';

  /// Via de gedeelde rijbaan, samen met [CatalogService]. Deze twee vuurden hun verzoeken los van
  /// elkaar af en overschreden zo samen het budget dat elk apart netjes leek te respecteren.
  Future<Map<String, dynamic>?> _get(String url) async {
    try {
      final j = await _haal(url);
      if (j != null) laatsteFout = '';
      return j;
    } on DeezerFout catch (e) {
      laatsteFout = e.uitleg;
      return null;
    } catch (e) {
      laatsteFout = '$e';
      return null;
    }
  }

  Future<int?> _artistId(String name) async {
    final vast = _vast[artistKey(name)];
    if (vast != null) return vast;
    final j = await _get('$_base/search/artist?q=${Uri.encodeComponent(name)}&limit=10');
    final hits = (j?['data'] as List?) ?? const [];
    // Wat je eigen nummers zeggen gaat voor de bekendste met die naam ([ArtiestWijzer]).
    final id = await ArtiestWijzer.vast?.deezerVoor(name) ?? pickArtist(hits, name);
    for (final h in hits) {
      if (h is Map && h['id'] == id && h['nb_fan'] is num) _fans[name] = (h['nb_fan'] as num).toInt();
    }
    return id;
  }

  /// Hoeveel luisteraars Deezer telt bij wie er voor een naam gekozen werd ([_artistId]) — zie [losseZaden].
  final Map<String, int> _fans = {};

  /// Namen die voor deze dienst vastliggen op één Deezer-artiest — zie [zetArtiest].
  final Map<String, int> _vast = {};

  /// Voortaan is [naam] hier artiest [id], en niet de naamgenoot met de meeste fans. Een dienst hoort bij één
  /// radio (`startRadio` maakt er elke keer een), dus het geldt voor die radio.
  void zetArtiest(String naam, int id) => _vast[artistKey(naam)] = id;

  /// Wie [titel] werkelijk maakte: de Deezer-artiest met die naam bij wie dit nummer staat, of null.
  ///
  /// **Waarom.** Op naam wint de naamgenoot met de meeste fans ([pickArtist]). Gemeten op 22-10-2026: een radio
  /// vanaf "Petra — Ik Leef Voor Jou" (Vlaamse schlager, Deezer 303599251, 51 fans) kreeg de Amerikaanse
  /// christelijke rockband Petra (15039, 42.556 fans), met dc Talk en Hillsong als buren. Het nummer zegt wie
  /// het is. Gewoon zoeken op naam en titel, zoals [isrcJaar]: de vorm `artist:"…"` zweeg soms helemaal.
  Future<int?> artiestVanNummer(String artiest, String titel) async {
    final zoek = await _get('$_base/search?q=${Uri.encodeComponent('$artiest $titel')}&limit=25');
    return artiestUitNummers((zoek?['data'] as List?) ?? const [], artiest, titel);
  }

  List<RecTrack> _tracks(Map<String, dynamic>? j) {
    final data = (j?['data'] as List?) ?? const [];
    return data
        .map((t) => RecTrack(
              ((t['artist']?['name']) ?? '') as String,
              (t['title'] ?? '') as String,
              (t['album']?['cover_medium']) as String?,
              album: ((t['album']?['title']) ?? '') as String,
              albumId: ((t['album']?['id']) as num?)?.toInt() ?? 0,
              seconds: (t['duration'] as num?)?.toInt() ?? 0,
              rank: (t['rank'] as num?)?.toInt() ?? 0,
              artistId: ((t['artist']?['id']) as num?)?.toInt() ?? 0,
              deezerId: (t['id'] as num?)?.toInt() ?? 0,
              preview: t['preview'] is String && (t['preview'] as String).startsWith('http') ? t['preview'] as String : null,
            ))
        .where((r) => r.title.isNotEmpty)
        .toList();
  }

  /// De toppers van één artiest.
  ///
  /// De basis van een radio uit een getypte zin: het taalmodel noemt de ARTIESTEN, en hier wordt
  /// opgezocht welke nummers er van hen werkelijk bestaan. Vijfhonderd tracktitels uit het hoofd van
  /// een model zijn voor een deel verzonnen; deze lijst niet.
  /// De nummers die het taalmodel noemde, opgezocht: wat Deezer niet kent valt af.
  ///
  /// Zie `radiolijst.dart`: een model verzint soms een titel, en een verzonnen titel stuurt de radio
  /// naar Soulseek voor iets wat niet bestaat. Per nummer één zoekvraag, zes tegelijk — Deezer staat
  /// vijftig per vijf seconden toe, en dit hoort de radio die al speelt niet te hinderen.
  ///
  /// **Geen antwoord is niet "niet gevonden".** Op 27-09-2026, radio vanaf Zombie, heetten zeven van
  /// de 36 "niet gevonden" — Iris, Lovefool, Closing Time — terwijl Deezer ze alle zeven kent. Het
  /// opzoeken duurde 29 s in plaats van vier, en het hele laatste zestal viel af: Deezer gaf geen
  /// antwoord, en dat telde als "bestaat niet". Nu wordt dat na [adem] nog één keer gevraagd, en
  /// wat dan nog zwijgt staat met de reden in het logboek.
  ///
  /// **Wat Deezer niet kent en jij wél hebt, telt mee** ([vanJou], zie [eigenVoorModel]). Gemeten op
  /// 22-10-2026, radio vanaf Petra — Ik Leef Voor Jou: het model noemde "Plaza — Yo Yo", Sabers eigen
  /// voorbeeld, en die viel af als "niet gevonden" terwijl "Yo-Yo (Dance Version)" in zijn bibliotheek
  /// staat. Deezer heeft hem niet.
  ///
  /// **En wat dan nog ontbreekt, gaat naar een tweede catalogus** ([elders]; op de radio iTunes, zie
  /// `itunes.dart`), hoogstens [kEldersPerLijst] per lijst, twee tegelijk. Saber, 22-10-2026: *"alles wordt zo
  /// gebaseerd op deezer ma baseer ook op andere dingen e"*.
  Future<List<RecTrack>> lijstOpDeezer(List<AiNummer> lijst,
      {void Function(String)? spoor,
      RecTrack? Function(AiNummer n)? vanJou,
      Future<RecTrack?> Function(AiNummer n)? elders,
      String eldersNaam = 'elders',
      String van = 'het model'}) async {
    final antwoord = List<Map<String, dynamic>?>.filled(lijst.length, null);
    final zwijgt = <int, String>{};
    Future<void> zoek(int i) async {
      final n = lijst[i];
      try {
        // Gewoon "artiest titel", en niet `artist:"…" track:"…"`: die vorm gaf op 26-09-2026 voor
        // "Cappella — Move On Baby" nul treffers, de gewone vijf. [besteTreffer] beslist daarna
        // welke het is.
        final j = await _haal('$_base/search?q=${Uri.encodeComponent('${n.artiest} ${n.titel}')}&limit=15');
        if (j == null) {
          zwijgt[i] = 'geen bruikbaar antwoord';
        } else {
          antwoord[i] = j;
          zwijgt.remove(i);
        }
      } on DeezerFout catch (e) {
        zwijgt[i] = e.uitleg;
      } catch (e) {
        zwijgt[i] = '$e';
      }
    }

    for (var i = 0; i < lijst.length; i += 6) {
      await Future.wait([for (var k = i; k < min(i + 6, lijst.length); k++) zoek(k)]);
    }
    if (zwijgt.isNotEmpty) {
      spoor?.call('radio-lijst: ${zwijgt.length} zonder antwoord van Deezer '
          '(${zwijgt.values.toSet().join('; ')}) — over ${adem.inSeconds} s nog eens');
      await Future<void>.delayed(adem);
      await Future.wait([for (final i in zwijgt.keys.toList()) zoek(i)]);
    }
    final uit = <RecTrack>[];
    final weg = <String>[];
    final stil = <String>[];
    final jouw = <String>[];
    final nietGevonden = <AiNummer>[];
    final zonderAntwoord = <AiNummer>[];
    bool eigen(AiNummer n) {
      final t = vanJou?.call(n);
      if (t == null) return false;
      uit.add(t);
      jouw.add('${t.artist} — ${t.title}');
      return true;
    }

    for (var k = 0; k < lijst.length; k++) {
      final n = lijst[k];
      if (zwijgt.containsKey(k)) {
        if (!eigen(n)) zonderAntwoord.add(n);
        continue;
      }
      final treffers = _tracks(antwoord[k]);
      final j = besteTreffer(
          [for (final t in treffers) (artiest: t.artist, titel: t.title, rang: t.rank, seconden: t.seconds)],
          n.artiest,
          n.titel);
      if (j == null) {
        if (!eigen(n)) nietGevonden.add(n);
      } else {
        uit.add(treffers[j]);
      }
    }
    final daar = <String>[];
    if (elders != null) {
      final vragen = [...nietGevonden, ...zonderAntwoord].take(kEldersPerLijst).toList();
      Future<void> vraag(AiNummer n) async {
        RecTrack? t;
        try {
          t = await elders(n);
        } catch (_) {/* een tweede kans, geen oordeel */}
        if (t == null) return;
        uit.add(t);
        daar.add('${t.artist} — ${t.title}');
        nietGevonden.remove(n);
        zonderAntwoord.remove(n);
      }

      for (var i = 0; i < vragen.length; i += 2) {
        await Future.wait([for (final n in vragen.skip(i).take(2)) vraag(n)]);
      }
    }
    weg.addAll([for (final n in nietGevonden) '${n.artiest} — ${n.titel}']);
    stil.addAll([for (final n in zonderAntwoord) '${n.artiest} — ${n.titel}']);
    spoor?.call('radio-lijst: ${uit.length} van ${lijst.length} nummers van $van gevonden'
        '${jouw.isEmpty ? '' : ' | niet op Deezer, wel van jou: ${jouw.join('; ')}'}'
        '${daar.isEmpty ? '' : ' | niet op Deezer, wel op $eldersNaam: ${daar.join('; ')}'}'
        '${weg.isEmpty ? '' : ' | niet gevonden: ${weg.join('; ')}'}'
        '${stil.isEmpty ? '' : ' | geen antwoord: ${stil.join('; ')} (${zwijgt.values.toSet().join('; ')})'}');
    return uit;
  }

  /// De nummers van een AI-lijst (ai_lijst.dart), elk apart nagetrokken: per voorstel de treffer, of null — op dezelfde
  /// plek als in [lijst]. Anders dan [lijstOpDeezer] valt er niets stilletjes weg: de lijst toont wat niemand kent
  /// grijs ("niet gevonden, misschien verzonnen"). Zes tegelijk bij Deezer, wat zwijgt na [adem] nog eens; wat Deezer
  /// niet kent, gaat naar [elders] (iTunes), twee tegelijk en hoogstens [eldersHoogstens]. [voortgang]: hoeveel er klaar
  /// zijn, na elk zestal — de lijst vult zich terwijl je kijkt.
  Future<List<RecTrack?>> trekNa(List<AiNummer> lijst,
      {Future<RecTrack?> Function(AiNummer n)? elders,
      int eldersHoogstens = 60,
      void Function(int klaar, List<RecTrack?> tot)? voortgang}) async {
    final uit = List<RecTrack?>.filled(lijst.length, null);
    final zwijgt = <int>{};
    Future<void> zoek(int i) async {
      final n = lijst[i];
      try {
        final j = await _haal('$_base/search?q=${Uri.encodeComponent('${n.artiest} ${n.titel}')}&limit=15');
        if (j == null) {
          zwijgt.add(i);
          return;
        }
        zwijgt.remove(i);
        final treffers = _tracks(j);
        final k = besteTreffer(
            [for (final t in treffers) (artiest: t.artist, titel: t.title, rang: t.rank, seconden: t.seconds)],
            n.artiest,
            n.titel);
        if (k != null) uit[i] = treffers[k];
      } catch (_) {
        zwijgt.add(i);
      }
    }

    for (var i = 0; i < lijst.length; i += 6) {
      await Future.wait([for (var k = i; k < min(i + 6, lijst.length); k++) zoek(k)]);
      voortgang?.call(min(i + 6, lijst.length), uit);
    }
    if (zwijgt.isNotEmpty) {
      await Future<void>.delayed(adem);
      await Future.wait([for (final i in zwijgt.toList()) zoek(i)]);
    }
    if (elders != null) {
      final vragen = [for (var i = 0; i < lijst.length; i++) if (uit[i] == null) i].take(eldersHoogstens).toList();
      for (var i = 0; i < vragen.length; i += 2) {
        await Future.wait([
          for (final k in vragen.skip(i).take(2))
            elders(lijst[k]).then((t) => uit[k] = t, onError: (Object _) => null),
        ]);
      }
    }
    voortgang?.call(lijst.length, uit);
    return uit;
  }

  /// Het vroegste ISRC-jaar van dit liedje bij Deezer, of null. Alleen `/search` geeft de ISRC mee
  /// (`/artist/{id}/top`, `/radio` en de hitlijst niet, gemeten 19-10-2026). Ook van een heruitgave:
  /// de code hoort bij de opname, niet bij de plaat. Zie `Stijlboek.isrcJaar` voor hoe hij telt.
  Future<int?> isrcJaar(String artiest, String titel) async {
    final zoek = await _get('$_base/search?q=${Uri.encodeComponent('$artiest $titel')}&limit=15');
    if (zoek == null) throw StateError('Deezer gaf geen antwoord');
    final t = basisTitel(titel);
    final zelfLive = _liveOpname.hasMatch(titel);
    int? min;
    for (final r in (zoek['data'] as List? ?? const [])) {
      if (r is! Map) continue;
      final naam = ((r['artist'] as Map?)?['name'] ?? '') as String;
      final rauw = '${r['title'] ?? ''}';
      if (!zelfdeArtiest(naam, artiest) || basisTitel(rauw) != t) continue;
      // Een live-opname is een andere opname, met een eigen code. Gemeten op 23-10-2026: "Luka (Live 1986 Broadcast
      // Remastered)" van een uitzendinglabel draagt GBSMU6079295, en zo werd een radio vanaf Luka (1987) een radio
      // "uit 1960" — basisTitel had "(Live …)" weggehaald.
      if (!zelfLive && (_liveOpname.hasMatch(rauw) || _liveOpname.hasMatch('${(r['album'] as Map?)?['title'] ?? ''}'))) {
        continue;
      }
      final j = isrc.isrcJaar(r['isrc'] as String?);
      if (j != null && (min == null || j < min)) min = j;
    }
    return min;
  }

  /// Het jaar van het Deezer-album met dit nummer, of null. Zie `Stijlboek.deezerJaar` voor
  /// waarom dit de laatste bron is en niet de eerste.
  Future<int?> albumJaar(String artiest, String titel) async {
    final zoek = await _get('$_base/search?q=${Uri.encodeComponent('$artiest $titel')}&limit=15');
    // Geen antwoord is geen jaartal: gooien, dan onthoudt het stijlboek dit niet als "onbekend".
    if (zoek == null) throw StateError('Deezer gaf geen antwoord');
    final treffers = _tracks(zoek);
    final t = basisTitel(titel);
    // Het VROEGSTE jaar over de albums waar het op staat, en niet het eerste album: gemeten op
    // 26-09-2026 gaf "Snap! — The Power" als eerste treffer een heruitgave uit 2020, en dan was het
    // een nummer uit 2020. Kayzo en Sandy Beach staan alleen op albums uit 2026, en die blijven 2026.
    //
    // En nooit een heruitgave: op 27-09-2026 stond "Stupid Girl" van Garbage bij Deezer alleen op de
    // "20th Anniversary Edition" (2015), en toen weerde een radio vanaf Zombie (1993) een nummer uit
    // 1995 als "uit 2015". Staat het alleen op heruitgaven, dan weet Deezer het jaar niet: null.
    final ids = <int>{
      for (final r in treffers)
        if (zelfdeArtiest(r.artist, artiest) &&
            basisTitel(r.title) == t &&
            r.albumId > 0 &&
            !_heruitgave.hasMatch(r.title) &&
            !_heruitgave.hasMatch(r.album))
          r.albumId
    }.take(6).toList();
    final albums = await Future.wait([for (final id in ids) _get('$_base/album/$id')]);
    int? min;
    for (final album in albums) {
      final d = '${album?['release_date'] ?? ''}';
      final j = d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null;
      if (j != null && j > 1900 && (min == null || j < min)) min = j;
    }
    return min;
  }

  Future<List<RecTrack>> topVan(String artiest, {int limit = 15}) async {
    final id = await _artistId(artiest);
    if (id == null) return const [];
    return _tracks(await _top(id, artiest, limit: limit));
  }

  /// De toppers van één artiest — ook als Deezer's eigen lijst zwijgt.
  ///
  /// **Gemeten op 04-10-2026:** `/artist/{id}/top` gaf voor élke artiest `{"data":[],"total":0}` —
  /// Michael Jackson, Stevie Wonder, Daft Punk — terwijl gewoon zoeken, `/related` en `/radio` werkten.
  /// Ontdek bleef daardoor leeg (0 nummers uit drie zaadartiesten), en een radio vanaf een artiest
  /// kreeg geen enkel nummer van die artiest zelf meer. Gevonden doordat `discover_test` omviel, ook op
  /// de commit van vóór die dag.
  ///
  /// Zwijgt de lijst, dan valt dit terug op gewoon zoeken op de naam: alleen wat écht van DEZE
  /// artiest is (zelfde id — een naamgenoot telt niet), op Deezer's eigen populariteit (`rank`). De
  /// geavanceerde vorm `artist:"…"` gaf die dag óók niets, vandaar de kale naam.
  Future<Map<String, dynamic>?> _top(int id, String naam, {required int limit, int index = 0}) async {
    final j = await _get('$_base/artist/$id/top?limit=$limit&index=$index');
    final data = (j?['data'] as List?) ?? const [];
    if (data.isNotEmpty || naam.trim().isEmpty) return j;
    final z = await _get('$_base/search?q=${Uri.encodeComponent(naam)}&limit=100');
    final eigen = topUitZoeken((z?['data'] as List?) ?? const [], id);
    return {'data': eigen.skip(index).take(limit).toList()};
  }

  /// De artiest en zijn `/related`, met ids: de bronnen waaruit een lopende radio bijvult als er geen
  /// model is. Nooit de artiestenradio (`/artist/{id}/radio`): gemeten op 08-10-2026 zitten daar bij
  /// Niels Destadsbader K3, Kinderen Voor Kinderen en Katastroof in, en in `/related` niet.
  Future<({int id, String naam, List<({int id, String naam})> verwant})?> bronArtiesten(String artiest,
      {bool metVerwant = true}) async {
    final id = await _artistId(artiest);
    if (id == null) return null;
    if (!metVerwant) return (id: id, naam: artiest, verwant: const <({int id, String naam})>[]);
    final rel = ((await _get('$_base/artist/$id/related?limit=20'))?['data'] as List?) ?? const [];
    return (
      id: id,
      naam: artiest,
      verwant: [
        for (final a in rel)
          if (a is Map && a['id'] is num && '${a['name'] ?? ''}'.trim().isNotEmpty)
            (id: (a['id'] as num).toInt(), naam: '${a['name']}')
      ],
    );
  }

  /// De toppers van artiest [id], vanaf plek [index]. Via [_top], dus ook op de dag dat Deezers eigen
  /// lijst zwijgt.
  Future<List<RecTrack>> toppers(int id, String naam, {int limit = 25, int index = 0}) async =>
      _tracks(await _top(id, naam, limit: limit, index: index));

  /// Radio (~25 tracks) around an artist — the seed artist mixed with similar ones.
  Future<List<RecTrack>> artistRadio(String artist) async {
    final id = await _artistId(artist);
    if (id == null) return [];
    return _tracks(await _get('$_base/artist/$id/radio'));
  }

  /// Deduped radio built from the seed artist's own top tracks + a "similar" flow
  /// + a few related artists' top tracks. Including the seed's own catalogue is what
  /// lets Smart Shuffle lead with tracks the listener already owns (instant playback);
  /// the similar/related tracks are the discovery layer.
  ///
  /// [smaak] beslist hoe diep er gegraven wordt — zie `radiosmaak.dart`. [Radiosmaak.gemengd] is de
  /// radio zoals hij altijd was.
  Future<List<RecTrack>> mixRadio(String artist, {Radiosmaak smaak = Radiosmaak.gemengd}) async {
    final id = await _artistId(artist);
    if (id == null) return artistRadio(artist);
    final out = <RecTrack>[];
    final seen = <String>{};
    void add(Iterable<RecTrack> ts) {
      for (final t in ts) {
        if (seen.add('${t.artist.toLowerCase()}|${t.title.toLowerCase()}')) out.add(t);
      }
    }

    // Seed's own top tracks + seed "radio" (similar) + related-artist list, concurrently
    // (reusing the one artist id). Deezer's /radio is a similar-artist flow that omits the
    // seed, so /top is needed for the seed's own songs to appear in the queue at all.
    final m = maatVan(smaak);
    final topF = _top(id, artist, limit: m.zaadAantal, index: m.zaadVanaf);
    final radioF = _get('$_base/artist/$id/radio');
    final relF = _get('$_base/artist/$id/related?limit=20');
    add(_tracks(await topF));
    add(radioHelft(_tracks(await radioF), (t) => t.rank, smaak));
    final rel = ((await relF)?['data'] as List?) ?? const [];
    final tops = await Future.wait(kiesBuren(rel, m.buren, _toeval).map((a) => _top(
        ((a as Map)['id'] as num).toInt(), '${a['name'] ?? ''}',
        limit: m.burenAantal, index: m.burenVanaf)));
    for (final t in tops) {
      add(_tracks(t));
    }
    out.shuffle();
    return out;
  }

  /// De namen die het TAALMODEL erbij zoekt, omgezet in echte nummers.
  ///
  /// **Waarom dit los staat van [mixRadio] en niet erin.** Het model doet er 25 tot 30 seconden over
  /// (gemeten 12-09-2026, vierentwintig namen met een reden erbij). De eerste opzet liet [mixRadio]
  /// daarop wachten met acht seconden geduld, en dat liep elke keer af voordat het antwoord er was:
  /// het logboek meldde keurig vierentwintig namen, en er kwam er géén in de rij terecht. Langer
  /// wachten kan niet — een radio die na de knop een halve minuut zwijgt is stuk.
  ///
  /// Dus draait dit apart, ná de start, en schuift het resultaat erbij via
  /// [RadioBesturing.voegBij]. De radio speelt intussen al.
  Future<List<RecTrack>> buurtErbij(String artiest, String? titel, Buurtbron buurt,
      {void Function(String)? spoor, Radiosmaak smaak = Radiosmaak.gemengd}) async {
    final id = await _artistId(artiest);
    if (id == null) return const [];
    final rel = ((await _get('$_base/artist/$id/related?limit=20'))?['data'] as List?) ?? const [];
    final namen = [
      for (final a in rel)
        if (a is Map) '${a['name'] ?? ''}'.trim()
    ]..removeWhere((s) => s.isEmpty);
    List<Buurman> b;
    try {
      b = await buurt(artiest, titel, namen);
    } catch (_) {
      return const [];
    }
    final out = <RecTrack>[];
    final seen = <String>{};
    void add(Iterable<RecTrack> ts) {
      for (final t in ts) {
        if (seen.add('${t.artist.toLowerCase()}|${t.title.toLowerCase()}')) out.add(t);
      }
    }

    await _uitDeBuurt(b, add, spoor, smaak);
    out.shuffle(_toeval);
    return out;
  }

  /// De namen van het model omzetten in echte nummers — en dat is waar ze bewezen worden.
  ///
  /// Elke naam kost twee verzoeken: opzoeken en toppers ophalen. Daarom hoogstens [kBurenPerRadio]
  /// van de vierentwintig die het model noemt, elke radio een andere greep. Een naam die Deezer niet
  /// kent bestaat niet en valt hier stil weg — dat is precies de reden dat het model artiesten mag
  /// noemen en geen liedjes.
  ///
  /// [spoor] schrijft op WELKE namen Deezer kende en hoeveel nummers ze opleverden. Zonder dat is
  /// "het model hielp" niet te onderscheiden van "de namen vielen allemaal weg": op 12-09-2026 gaf
  /// het model voor Billie Jean onder meer Quincy Jones, Rockwell, Shalamar en The Time, en uit het
  /// logboek was niet op te maken of daar iets van geland was.
  Future<void> _uitDeBuurt(List<Buurman> buurt, void Function(Iterable<RecTrack>) add,
      void Function(String)? spoor, Radiosmaak smaak) async {
    if (buurt.isEmpty) return;
    // Bij Gemengd een willekeurige greep, zoals altijd. Anders eerst geschud en dan op volgorde van
    // [modelVolgorde]: Bekend neemt eerst wie je kent, Ontdekken eerst wie nieuw voor je is.
    final gekozen = smaak == Radiosmaak.gemengd
        ? kiesBuren(buurt, kBurenPerRadio, _toeval)
        : modelVolgorde([...buurt]..shuffle(_toeval), (b) => b.bekend, smaak)
            .take(kBurenPerRadio)
            .toList();
    final m = maatVan(smaak);
    final ids = await Future.wait(gekozen.map((b) => _artistId(b.artiest)));
    final gekend = <String>[], onbekend = <String>[];
    for (var i = 0; i < gekozen.length; i++) {
      (ids[i] == null ? onbekend : gekend).add(gekozen[i].artiest);
    }
    final tops = await Future.wait([
      for (var i = 0; i < ids.length; i++)
        if (ids[i] != null)
          _top(ids[i]!, gekozen[i].artiest, limit: m.modelAantal, index: m.modelVanaf)
    ]);
    var erbij = 0;
    for (final t in tops) {
      final lijst = _tracks(t).toList();
      erbij += lijst.length;
      add(lijst);
    }
    spoor?.call('radio-buurt: $erbij nummers uit ${gekend.length} van de ${gekozen.length} gekozen '
        'namen — ${gekend.join(', ')}'
        '${onbekend.isEmpty ? '' : ' | Deezer kende niet: ${onbekend.join(', ')}'}');
  }

  /// "Aanbevolen voor jou" (16-10-2026): zie `aanbevolen.dart` voor het waarom.
  ///
  /// Alle zaden TEGELIJK, dan de verwanten. Sinds 21-11-2026 een voorraad van [max] ([kAanbevolenVoorraad]) uit
  /// [kandidaten] artiesten, evenredig over de zaden ([verdeelOverZaden]). Een zaad waarvan je de verwanten bijna allemaal
  /// al hebt (pop: Michael Jackson, Whitney Houston) leverde haast niets nieuws, en dan vulde één zaad met onbekende
  /// verwanten (Khaled: raï) de hele rij. Zo'n zaad zoekt een stap verder: de verwanten van zijn eerste [verder]
  /// verwanten, ook die je al hebt.
  ///
  /// [binnen]: alleen voor een verzameling — de [artistKey]s van wie erin zit. Dan tellen zaden waarvan Deezer de
  /// verwanten duidelijk verkeerd heeft niet mee ([losseZaden]).
  Future<List<RecTrack>> ontdekVoorJou(List<({String naam, double gewicht})> zaden, Set<String> bezit,
      {int kandidaten = kAanbevolenKandidaten,
      int max = kAanbevolenVoorraad,
      int verder = 4,
      Set<String>? binnen}) async {
    Future<List<({int id, String naam})>> verwantVan(int id) async {
      final rel = ((await _get('$_base/artist/$id/related?limit=20'))?['data'] as List?) ?? const [];
      return [
        for (final a in rel)
          if (a is Map && a['id'] is num) (id: (a['id'] as num).toInt(), naam: '${a['name'] ?? ''}'),
      ];
    }

    final verwant = await Future.wait([
      for (final z in zaden)
        () async {
          final id = await _artistId(z.naam);
          return (z.naam, id == null ? const <({int id, String naam})>[] : await verwantVan(id));
        }(),
    ]);
    final eerste = {for (final (zaad, lijst) in verwant) zaad: lijst};
    if (binnen != null) {
      final los = losseZaden(eerste, fans: _fans, binnen: binnen);
      eerste.removeWhere((zaad, _) => los.contains(zaad));
      zaden = [for (final z in zaden) if (!los.contains(z.naam)) z];
    }
    var rang = rangschikKandidaten(eerste, gewicht: {for (final z in zaden) z.naam: z.gewicht}, bezit: bezit);
    final quotum = zaden.isEmpty ? 0 : (kandidaten / zaden.length).ceil();
    final tekort = [for (final z in zaden) if (rang.where((k) => k.via.contains(z.naam)).length < quotum) z];
    if (tekort.isNotEmpty) {
      final bekend = {for (final k in rang) k.id};
      final zaadSleutels = {for (final z in zaden) artistKey(z.naam)};
      final tweede = await Future.wait([
        for (final z in tekort)
          for (final a in (eerste[z.naam] ?? const <({int id, String naam})>[]).take(verder))
            (() async => (zaad: z, lijst: await verwantVan(a.id)))(),
      ]);
      final extra = <int, Kandidaat>{};
      for (final t in tweede) {
        for (var i = 0; i < t.lijst.length; i++) {
          final a = t.lijst[i];
          final k = artistKey(a.naam);
          if (a.id <= 0 || k.isEmpty || bezit.contains(k) || zaadSleutels.contains(k) || bekend.contains(a.id)) continue;
          final score = t.zaad.gewicht * .5 * (1 - i / 25);
          final was = extra[a.id];
          if (was == null || was.score < score) extra[a.id] = (id: a.id, naam: a.naam, score: score, via: [t.zaad.naam]);
        }
      }
      rang = [...rang, ...extra.values]
        ..sort((a, b) {
          final v = b.score.compareTo(a.score);
          return v != 0 ? v : a.naam.compareTo(b.naam);
        });
    }
    final top = verdeelOverZaden(rang, zaden: [for (final z in zaden) z.naam], aantal: kandidaten);
    final toppers = await Future.wait([for (final k in top) _top(k.id, k.naam, limit: kAanbevolenToppers)]);
    return kiesNummers([for (var i = 0; i < top.length; i++) (kandidaat: top[i], toppers: _tracks(toppers[i]))],
        max: max, perArtiest: kAanbevolenVoorraadPerArtiest);
  }

  /// Ontdek (Saber, 04-11-2026; `ontdek.dart`): de verwanten van alle zaden samen, gerangschikt
  /// ([rangschikKandidaten]: verwant aan meer van jouw artiesten = hoger), met hun toppers — en de tweede graad: de
  /// verwanten van de bovenste [verderVan] kandidaten die geen enkel zaad noemt en die je niet hebt ([eigen], als
  /// [artistKey]s). Dat is "iets verder": één stap buiten wat je artiesten zelf aanwijzen.
  ///
  /// Anders dan [ontdekVoorJou] mogen artiesten die je hebt hier blijven (Saber: "Alleen nummers die ik niet heb");
  /// de zeef op nummers zit in `stelOntdekSamen`. Alle zaden tegelijk, dan alle kandidaten tegelijk: met 14 zaden en
  /// 40 kandidaten zo'n 90 vragen in vier golven, door de rijbaan van `deezerbaan.dart`.
  Future<
      ({
        List<({Kandidaat kandidaat, List<RecTrack> toppers})> dichtbij,
        List<({String via, String naam, List<RecTrack> toppers})> verder,
      })> ontdekVerwanten(List<({String naam, double gewicht})> zaden,
      {Set<String> eigen = const {}, int kandidaten = 60, int verderVan = 10, int perVerder = 2, int toppers = 8}) async {
    final verwant = await Future.wait([
      for (final z in zaden)
        () async {
          final id = await _artistId(z.naam);
          if (id == null) return (z.naam, const <({int id, String naam})>[]);
          final rel = ((await _get('$_base/artist/$id/related?limit=20'))?['data'] as List?) ?? const [];
          return (
            z.naam,
            [
              for (final a in rel)
                if (a is Map && a['id'] is num) (id: (a['id'] as num).toInt(), naam: '${a['name'] ?? ''}'),
            ]
          );
        }(),
    ]);
    final rang = rangschikKandidaten({for (final (zaad, lijst) in verwant) zaad: lijst},
        gewicht: {for (final z in zaden) z.naam: z.gewicht}, bezit: const {});
    final top = rang.take(kandidaten).toList();
    final eersteGraad = {
      for (final (zaad, lijst) in verwant) ...[artistKey(zaad), for (final a in lijst) artistKey(a.naam)],
    };
    final (tops, tweede) = await (
      Future.wait([for (final k in top) _top(k.id, k.naam, limit: toppers)]),
      Future.wait([
        // Van elk zaad zijn beste kandidaat, niet de bovenste acht van allemaal samen: anders kwam "iets verder"
        // telkens uit dezelfde hoek (gemeten 04-11-2026: vier keer "Een stap verder dan Katy Perry").
        for (final k in eenPerZaad(top, verderVan))
          () async {
            final rel = ((await _get('$_base/artist/${k.id}/related?limit=20'))?['data'] as List?) ?? const [];
            return (
              via: k.naam,
              verwant: [
                for (final a in rel)
                  if (a is Map && a['id'] is num)
                    if ('${a['name'] ?? ''}' case final n when n.isNotEmpty)
                      if (!eersteGraad.contains(artistKey(n)) && !eigen.contains(artistKey(n)))
                        (id: (a['id'] as num).toInt(), naam: n),
              ].take(perVerder).toList(),
            );
          }(),
      ]),
    ).wait;
    final gezien = <String>{};
    final verderKandidaten = [
      for (final t in tweede)
        for (final a in t.verwant)
          if (gezien.add(artistKey(a.naam))) (via: t.via, id: a.id, naam: a.naam),
    ];
    final verderTops = await Future.wait([for (final v in verderKandidaten) _top(v.id, v.naam, limit: 5)]);
    return (
      dichtbij: [for (var i = 0; i < top.length; i++) (kandidaat: top[i], toppers: _tracks(tops[i]))],
      verder: [
        for (var i = 0; i < verderKandidaten.length; i++)
          (via: verderKandidaten[i].via, naam: verderKandidaten[i].naam, toppers: _tracks(verderTops[i])),
      ],
    );
  }

  /// Uit [top] (op score) de eerste kandidaat van elk zaad ([Kandidaat.via] eerst genoemd), hoogstens [hoeveel]; is
  /// er dan nog plaats, de volgende op score.
  static List<Kandidaat> eenPerZaad(List<Kandidaat> top, int hoeveel) {
    final uit = <Kandidaat>[];
    final zaden = <String>{};
    for (final k in top) {
      if (uit.length >= hoeveel) break;
      if (zaden.add(k.via.isEmpty ? '' : k.via.first)) uit.add(k);
    }
    for (final k in top) {
      if (uit.length >= hoeveel) break;
      if (!uit.contains(k)) uit.add(k);
    }
    return uit;
  }

  /// Discovery feed: top tracks from artists related to the given library seeds.
  Future<List<RecTrack>> discover(List<String> seeds) async {
    final out = <RecTrack>[];
    final seen = <String>{};
    void add(Iterable<RecTrack> ts) {
      for (final t in ts) {
        if (seen.add('${t.artist.toLowerCase()}|${t.title.toLowerCase()}')) out.add(t);
      }
    }

    // Zes en niet vier. De aanroeper gaf er al zes mee en hier vielen er twee stil weg — en sinds de
    // uitkomst tegen de bibliotheek wordt gehouden, blijft er van een krappe oogst weinig over.
    for (final s in seeds.take(6)) {
      final id = await _artistId(s);
      if (id == null) continue;
      // TWINTIG OPHALEN EN ER VIER UIT TREKKEN, in plaats van er vier op te halen.
      //
      // `related?limit=20` kost exact hetzelfde ene verzoek als `limit=4` — nagemeten: Deezer geeft
      // er standaard twintig terug. De app vroeg er vier en gebruikte altijd diezelfde vier, dus
      // zag je bij Backstreet Boys eeuwig *NSYNC, Westlife, Christina Aguilera en Five, terwijl
      // Spice Girls, Kelly Clarkson, Boyzone, A*Teens en M2M er ook in stonden.
      //
      // Dit is de goedkoopste variatiewinst in het hele scherm: nul extra verzoeken, en het is wat
      // de ververs-knop pas iets laat betekenen — anders komt daar dezelfde lijst terug.
      final rel = ((await _get('$_base/artist/$id/related?limit=20'))?['data'] as List?) ?? const [];
      final pool = [...rel]..shuffle(_toeval);
      final tops = await Future.wait(
          pool.take(4).map((a) => _top((a['id'] as num).toInt(), '${a['name'] ?? ''}', limit: 6)));
      for (final t in tops) {
        add(_tracks(t));
      }
    }
    out.shuffle(_toeval);
    return out;
  }

  /// Waar het schudden zijn toeval vandaan haalt.
  ///
  /// Instelbaar zodat een test een verwachting kan uitschrijven; in de app is het gewoon het
  /// toeval van het systeem.
  Random? _toevalBron;
  Random? get _toeval => _toevalBron;
  set toeval(Random? r) => _toevalBron = r;
}
