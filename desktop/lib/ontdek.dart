/// Ontdek: nieuwe muziek die past bij je bibliotheek, elke dag een andere lijst van ~50 nummers.
///
/// **Waarom dit opnieuw moest.** Saber, 04-11-2026, met zeven schermafdrukken van Ontdek op de gsm: *"moet er meer
/// variatie in komen en nog meer afgestemd zijn op men bibliotheek, plus ook geen dingen die ik al heb"*. Gemeten in de
/// oude weg (`RecommendService.discover`):
/// - vier WILLEKEURIGE zaden uit de bibliotheek, en van zijn 573 artiesten hebben er 247 maar één nummer: wat hij draait
///   telde niet;
/// - per zaad vier verwanten met elk zes toppers, dus blokken van één hoek: Ultravox, Visage en Dead Or Alive na
///   elkaar, of Maluma, Camilo en Joey Montana;
/// - geen versiezeef: "You Spin Me Round" stond er zes keer in, "Vienna" uit 2008 én uit 2009.
///
/// Zijn keuzes (memory `ontdek-keuzes-04-11`), en waar ze hier staan:
/// - alleen nummers die hij niet heeft; artiesten die hij heeft mogen terugkomen ([stelOntdekSamen], `heb`);
/// - één nummer per artiest in de hele lijst ([stelOntdekSamen]);
/// - afgestemd op wat hij het meest draait, de laatste weken, zijn duimen en favorieten ([ontdekGewicht]), en
///   gespreid zoals zijn bibliotheek: talen, stijlen en jaren ([verdeelZaden], [kiesOntdekZaden]);
/// - vooral dichtbij, één op vijf iets verder ([kVerderElke]);
/// - Deezer, Last.fm en Claude als bronnen, om de beurt;
/// - ~50 nummers ([kOntdekGetoond]), elke dag vers, en wat hij ophaalt verdwijnt en wordt aangevuld uit de reserve;
/// - wegtikken: dat nummer komt nooit meer, en Ontdek leert ervan ([OntdekWeg]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'aanbevolen.dart' show goedOmTeOntdekken, recTrackNaarJson, recTrackUitJson;
import 'nieuwe_releases.dart' show EigenArtiest, EigenNummer, eigenArtiesten, hoofdartiest, relevantie;
import 'ontdekvraag.dart' show OntdekProfiel;
import 'organize.dart' show artistKey;
import 'recommend.dart' show RecTrack, nummerSleutel, nummerSleutels, recNorm;
import 'smaak.dart' show SmaakGegevens, hoekNaam;

export 'smaak.dart' show hoekVan;

/// Zoveel nummers staan er op het scherm; de rest van de lijst is reserve voor wat je ophaalt of wegtikt. 200 sinds
/// 26-11-2026 (Saber: *"daar moeten ook zeker 200 liedjes"*; was 50).
const int kOntdekGetoond = 200;

/// Zoveel trekt één lijst uit de voorraad ([trekOntdek]): [kOntdekGetoond] plus de reserve.
const int kOntdekTrekking = 250;

/// Zoveel nummers rekent de pc in één keer uit, als VOORRAAD: verversen trekt er meteen een nieuwe lijst uit, en de pc
/// rekent op de achtergrond bij. Tot 26-11-2026 rekende verversen alles opnieuw (35–56 s), en een toestel gaf het na
/// 30 s op — *"de ververs button bij ontdek werkt niet"*: je kreeg de vorige lijst terug.
const int kOntdekLengte = 1200;

/// Zoveel nummers per artiest in de voorraad. Een getrokken lijst neemt er één (Saber, 04-11-2026: één per artiest);
/// de volgende trekking een ander.
const int kOntdekPerArtiestVoorraad = 3;

/// Zoveel verwante artiesten van Deezer (dichtbij), en van zoveel kandidaten de tweede graad ("iets verder").
const int kOntdekKandidaten = 250;
const int kOntdekVerderVan = 40;

/// Elke zoveelste plek is iets verder van je smaak (Saber: "Vooral dichtbij, 1 op 5 iets verder").
const int kVerderElke = 5;

/// Zoveel zaden per berekening, gespreid over de hoeken van de bibliotheek (30 sinds 26-11-2026, was 14).
const int kOntdekZaden = 30;

/// Een hoek met minder dan dit deel van de bibliotheek krijgt geen eigen zaad (tenzij er plaats over is).
const double kHoekDrempel = 0.03;

/// Muziek van vóór dit jaar is "van vroeger", en een artiest van vroeger wordt [kVroegerFactor] keer zo vaak getrokken als zaad.
/// Saber, 23-12-2026: *"ik ben ook wel iemand die nieuwe muziek ondekt zowel van nu als vroeger, zeker van vroeger"*.
const int kVroegerTot = 2000;
const double kVroegerFactor = 1.5;

/// Hoe lang een nummer dat al in een lijst stond (zonder dat er iets mee gebeurde) achteraan gaat.
const Duration kAlGetoond = Duration(days: 14);

/// Twee keer weggetikt van dezelfde artiest: die artiest zolang niet meer.
const Duration kArtiestWeg = Duration(days: 90);

/// Waar een nummer vandaan komt.
enum Ontdekbron { claude, lastfm, deezer }

/// De sleutel van een nummer in Ontdek: hoofdartiest en titel, zonder versie en gast ([nummerSleutel]).
String ontdekSleutel(String artiest, String titel) => nummerSleutel(artiest, titel);

/// Een bewaarde sleutel van vóór 29-12-2026 ("maroon 5|animals") zoals [ontdekSleutel] hem nu schrijft. Zonder dit was
/// Ontdek na de update vergeten wat je wegtikte en wat er al getoond werd.
String _sleutelVanNu(Object? bewaard) => '$bewaard'.replaceAll(' ', '');

/// Wat er al getoond werd (sleutel → ms) uit `ontdek.json`.
Map<String, int> getoondUitJson(Object? j) => {
  if (j is Map)
    for (final e in j.entries)
      if (e.value is num) _sleutelVanNu(e.key): (e.value as num).toInt(),
};

/// De sleutel van een artiest in Ontdek.
String ontdekArtiest(String artiest) => artistKey(hoofdartiest(artiest));

/// Het LIED achter een titel, over artiesten heen, of null: alleen bij drie woorden of meer. Gemeten op 04-11-2026:
/// "The Rhythm of the Night" stond er twee keer, van twee coverartiesten (Neptunica, Sean Finn) — en een cover van
/// een lied dat je al hebt, hoort er ook niet in. Een korte titel ("Drive", "Love", "Kiss") zegt niets over het lied.
String? ontdekLied(String titel) {
  final kaal = titel.replaceAll(RegExp(r'[\(\[].*?[\)\]]'), ' ').trim();
  if (kaal.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length < 3) return null;
  final k = recNorm(kaal);
  return k.isEmpty ? null : '♪|$k';
}

/// Staat dit in [bezit] ([bezitSleutelsVan]): hetzelfde nummer van dezelfde artiest, of hetzelfde lange lied.
bool inBezit(Set<String> bezit, String artiest, String titel) {
  if (nummerSleutels(artiest, titel).any(bezit.contains)) return true;
  final l = ontdekLied(titel);
  return l != null && bezit.contains(l);
}

/// Eén nummer in de lijst, met waar het vandaan komt en waarom het erin staat.
class OntdekNummer {
  const OntdekNummer(this.nummer, {required this.bron, this.waarom = '', this.verder = false, this.via = ''});

  final RecTrack nummer;
  final Ontdekbron bron;

  /// Eén korte regel onder de artiest: "Lijkt op Sade en Seal", of de reden van Claude.
  final String waarom;

  /// Een stap buiten je gewone smaak ([kVerderElke]).
  final bool verder;

  /// De artiest van jou waaruit dit kwam, of leeg. Wegtikken weegt die hoek daarna minder ([OntdekWeg]).
  final String via;

  String get sleutel => ontdekSleutel(nummer.artist, nummer.title);

  Map<String, dynamic> toJson() => {
    ...recTrackNaarJson(nummer),
    'bron': bron.name,
    if (waarom.isNotEmpty) 'waarom': waarom,
    if (verder) 'verder': true,
    if (via.isNotEmpty) 'via': via,
  };

  static OntdekNummer? fromJson(Object? j) {
    final t = recTrackUitJson(j);
    if (t == null || j is! Map) return null;
    final b = Ontdekbron.values.where((x) => x.name == j['bron']).firstOrNull ?? Ontdekbron.deezer;
    return OntdekNummer(
      t,
      bron: b,
      waarom: (j['waarom'] as String?) ?? '',
      verder: j['verder'] == true,
      via: (j['via'] as String?) ?? '',
    );
  }
}

/// De lijst zoals de pc hem bewaart en doorgeeft.
class OntdekLijst {
  const OntdekLijst(this.berekendMs, this.nummers);
  final int berekendMs;
  final List<OntdekNummer> nummers;

  static const versie = 1;

  Map<String, dynamic> toJson() => {
    'versie': versie,
    'berekendMs': berekendMs,
    'nummers': [for (final n in nummers) n.toJson()],
  };

  static OntdekLijst? fromJson(Object? j) {
    if (j is! Map || j['versie'] != versie) return null;
    final ms = (j['berekendMs'] as num?)?.toInt();
    if (ms == null) return null;
    return OntdekLijst(ms, [for (final n in (j['nummers'] as List? ?? const [])) ?OntdekNummer.fromJson(n)]);
  }
}

// ── Zaden ──────────────────────────────────────────────────────────────────

/// Eén artiest van jou zoals Ontdek hem ziet.
class OntdekArtiest {
  const OntdekArtiest({
    required this.naam,
    required this.gewicht,
    required this.hoek,
    this.nummers = 0,
    this.zaadNummers = const [],
    this.jaar,
    this.hoekFactor = 1,
  });

  final String naam;

  /// Het middelste jaar van wat je van hem hebt, of null.
  final int? jaar;

  /// Wat je op "Jouw smaak" over zijn hoek zei (`Sturing.factor`): die hoek krijgt meer of minder zaden.
  final double hoekFactor;

  /// Hoe zwaar hij meetelt bij het trekken van de zaden: van vroeger wat vaker ([kVroegerFactor]).
  double get trekGewicht => gewicht * ((jaar ?? kVroegerTot) < kVroegerTot ? kVroegerFactor : 1);

  /// Hoe zwaar hij meetelt ([ontdekGewicht]).
  final double gewicht;

  /// In welke hoek van de bibliotheek hij staat ([hoekVan]): een taal, een stijl, of een familie.
  final String hoek;

  /// Hoeveel nummers je van hem hebt: daarop wordt de verdeling over de hoeken geteld.
  final int nummers;

  /// Zijn nummers om bij Last.fm "wat lijkt hierop?" te vragen, de beste eerst (groen, veel en recent gedraaid).
  final List<String> zaadNummers;
}

/// Hoe zwaar een artiest weegt in Ontdek: [relevantie], min wat er via hem met "niet voor mij" weggetikt werd (hoogstens drie).
double ontdekGewicht(EigenArtiest a, {int wegVia = 0}) => math.max(0, relevantie(a) - math.min(3, wegVia));

/// Hoeveel zaden elke hoek krijgt: naar zijn aandeel in de bibliotheek (in nummers), met de grootste-rest-methode.
/// Een hoek onder [kHoekDrempel] krijgt alleen iets als er na de rest nog plaats is; elke hoek erboven minstens één,
/// zolang er plaatsen zijn.
Map<String, int> verdeelZaden(Map<String, int> nummersPerHoek, int aantal, {double drempel = kHoekDrempel}) {
  final totaal = nummersPerHoek.values.fold<int>(0, (s, n) => s + n);
  if (totaal == 0 || aantal <= 0) return {};
  final hoeken = nummersPerHoek.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
  final uit = <String, int>{};
  // Eerst één voor elke hoek boven de drempel, de grootste eerst.
  var over = aantal;
  for (final e in hoeken) {
    if (over == 0) break;
    if (e.value / totaal >= drempel) {
      uit[e.key] = 1;
      over--;
    }
  }
  if (over == 0) return uit;
  // De rest naar het aandeel, bovenop die eerste.
  // Niet onder nul: een hoek die met zijn eerste al boven zijn aandeel zit, krijgt geen rest (een negatieve breuk
  // leek anders de grootste rest).
  final wil = {for (final e in hoeken) e.key: math.max(0.0, e.value / totaal * aantal - (uit[e.key] ?? 0))};
  final heel = {for (final e in wil.entries) e.key: math.max(0, e.value.floor())};
  var gegeven = heel.values.fold<int>(0, (s, n) => s + n);
  if (gegeven > over) {
    // Kan alleen door afronden bovenop de eerste: neem van de kleinste.
    for (final e in hoeken.reversed) {
      while (gegeven > over && (heel[e.key] ?? 0) > 0) {
        heel[e.key] = heel[e.key]! - 1;
        gegeven--;
      }
    }
  }
  heel.forEach((k, n) {
    if (n > 0) uit[k] = (uit[k] ?? 0) + n;
  });
  over -= gegeven;
  final rest = wil.entries.toList()
    ..sort((a, b) {
      final ra = a.value - a.value.floorToDouble(), rb = b.value - b.value.floorToDouble();
      return rb != ra ? rb.compareTo(ra) : a.key.compareTo(b.key);
    });
  for (final e in rest) {
    if (over == 0) break;
    uit[e.key] = (uit[e.key] ?? 0) + 1;
    over--;
  }
  return uit;
}

/// De zaden van één berekening: per hoek zoveel als [verdeelZaden] zegt, binnen de hoek gewogen getrokken uit zijn
/// zwaarste artiesten (de zwaarste vaker, maar niet altijd dezelfde: verversen geeft andere). Heeft een hoek te weinig
/// artiesten met gewicht, dan vult de rest aan met de zwaarsten van de hele bibliotheek.
List<OntdekArtiest> kiesOntdekZaden(List<OntdekArtiest> alle, {int aantal = kOntdekZaden, math.Random? toeval}) {
  final r = toeval ?? math.Random();
  final perHoek = <String, List<OntdekArtiest>>{};
  final aandeel = <String, double>{};
  for (final a in alle) {
    (perHoek[a.hoek] ??= []).add(a);
    aandeel[a.hoek] = (aandeel[a.hoek] ?? 0) + math.max(1, a.nummers) * a.hoekFactor;
  }
  final nummers = {for (final e in aandeel.entries) e.key: e.value.round()};
  // Wie er mag meedoen gaat op het gewicht alleen: met [OntdekArtiest.trekGewicht] vulde vroeger alle plaatsen en viel de
  // muziek van nu helemaal weg.
  int zwaar(OntdekArtiest a, OntdekArtiest b) {
    final v = b.gewicht.compareTo(a.gewicht);
    return v != 0 ? v : a.naam.compareTo(b.naam);
  }

  final quota = verdeelZaden(nummers, aantal);
  final uit = <OntdekArtiest>[];
  final gekozen = <String>{};
  for (final e in (quota.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
    final kandidaten = [
      for (final a in (perHoek[e.key]!..sort(zwaar)).take(math.max(6, e.value * 3)))
        if (a.gewicht > 0) a,
    ];
    for (final a in _trek(kandidaten, e.value, r)) {
      if (gekozen.add(artistKey(a.naam))) uit.add(a);
    }
  }
  if (uit.length < aantal) {
    for (final a in [...alle]..sort(zwaar)) {
      if (uit.length >= aantal) break;
      if (a.gewicht > 0 && gekozen.add(artistKey(a.naam))) uit.add(a);
    }
  }
  return uit;
}

List<OntdekArtiest> _trek(List<OntdekArtiest> uit, int hoeveel, math.Random r) {
  if (uit.length <= hoeveel) return uit;
  final rest = [...uit];
  final getrokken = <OntdekArtiest>[];
  while (getrokken.length < hoeveel && rest.isNotEmpty) {
    final totaal = rest.fold<double>(0, (s, a) => s + a.trekGewicht);
    var trek = r.nextDouble() * totaal;
    var i = 0;
    for (; i < rest.length - 1; i++) {
      trek -= rest[i].trekGewicht;
      if (trek <= 0) break;
    }
    getrokken.add(rest.removeAt(i));
  }
  return getrokken;
}

/// Eén nummer van jou, met wat Ontdek erover moet weten. [favoriet] is ook waar als het album een hartje heeft.
typedef OntdekEigen = ({
  String artiest,
  String album,
  String titel,
  String? genre,
  int? jaar,
  int beurten,
  int laatstMs,
  bool groen,
  bool favoriet,
});

/// De sleutels waaronder een nummer van jou "al in bezit" telt: [nummerSleutels] (de hoofdartiest, en elke artiest in een
/// rij apart), en bij een lange titel het lied zelf. Zonder die rij kwam "Circle Of Life" van Elton John terug terwijl het
/// al op de Lion King-plaat staat.
Iterable<String> bezitSleutelsVan(String artiest, String titel) sync* {
  yield* nummerSleutels(artiest, titel);
  if (ontdekLied(titel) case final l?) yield l;
}

/// Je artiesten zoals Ontdek ze weegt ([ontdekGewicht]), met hun hoek ([hoekVan]) en hun beste nummers om bij
/// Last.fm mee te vragen (groen of hartje eerst, dan het meest gedraaid).
List<OntdekArtiest> ontdekArtiesten(
  List<OntdekEigen> nummers, {
  required SmaakGegevens smaak,
  OntdekWeg? weg,
  bool Function(String artiest)? overslaan,
}) {
  final eigen = eigenArtiesten([
    for (final n in nummers)
      EigenNummer(
        artiest: n.artiest,
        album: n.album,
        titel: n.titel,
        beurten: n.beurten,
        laatstMs: n.laatstMs,
        genre: n.genre,
        geliefd: n.groen || n.favoriet,
      ),
  ], overslaan: overslaan, smaak: smaak);
  final per = <String, List<OntdekEigen>>{};
  for (final n in nummers) {
    (per[ontdekArtiest(n.artiest)] ??= []).add(n);
  }
  int beste(OntdekEigen a, OntdekEigen b) {
    final la = (a.groen || a.favoriet) ? 1 : 0, lb = (b.groen || b.favoriet) ? 1 : 0;
    if (la != lb) return lb - la;
    if (a.beurten != b.beurten) return b.beurten - a.beurten;
    return b.laatstMs.compareTo(a.laatstMs);
  }

  return [
    for (final a in eigen)
      if (per[artistKey(a.naam)] case final ns?)
        OntdekArtiest(
          naam: a.naam,
          gewicht: ontdekGewicht(a, wegVia: weg?.via(a.naam) ?? 0),
          hoek: a.hoek,
          hoekFactor: smaak.hoekFactor(a.hoek),
          jaar: _middelsteJaar(ns),
          nummers: ns.length,
          zaadNummers: [
            for (final n in ([...ns]..sort(beste)).take(3)) n.titel,
          ],
        ),
  ];
}

/// Het smaakprofiel voor de vraag aan Claude, uit dezelfde gegevens.
OntdekProfiel ontdekProfiel(
  List<OntdekEigen> nummers,
  List<OntdekArtiest> artiesten, {
  Map<String, int> zelf = const {},
  List<String> weggetikt = const [],
  List<String> alGetoond = const [],
}) {
  final zwaar = [for (final a in artiesten) if (a.gewicht > 0) a]..sort((a, b) => b.gewicht.compareTo(a.gewicht));
  final koos = [for (final a in zwaar) if ((zelf[artistKey(a.naam)] ?? 0) > 0) a]
    ..sort((a, b) => zelf[artistKey(b.naam)]!.compareTo(zelf[artistKey(a.naam)]!));
  final groen = [
    for (final n in nummers)
      if (n.groen || n.favoriet) n,
  ]..sort((a, b) => b.laatstMs.compareTo(a.laatstMs));
  Map<K, int> procent<K>(Map<K, int> tel) {
    final totaal = tel.values.fold<int>(0, (s, n) => s + n);
    return totaal == 0 ? {} : {for (final e in tel.entries) e.key: (e.value * 100 / totaal).round()};
  }

  final hoeken = <String, int>{};
  for (final a in artiesten) {
    final n = (math.max(1, a.nummers) * a.hoekFactor).round();
    if (a.gewicht > 0 && n > 0) hoeken[hoekNaam(a.hoek)] = (hoeken[hoekNaam(a.hoek)] ?? 0) + n;
  }
  final decennia = <int, int>{};
  for (final n in nummers) {
    final j = n.jaar;
    if (j != null && j > 1900) decennia[j ~/ 10 * 10] = (decennia[j ~/ 10 * 10] ?? 0) + 1;
  }
  String regel(OntdekEigen n) => '${n.artiest} — ${n.titel}';
  return OntdekProfiel(
    zwaarst: [for (final a in zwaar.take(30)) a.naam],
    zelf: [for (final a in koos.take(15)) a.naam],
    groen: [for (final n in groen) regel(n)].take(15).toList(),
    hoeken: procent(hoeken),
    decennia: procent(decennia),
    weggetikt: weggetikt.take(15).toList(),
    alGetoond: alGetoond.take(60).toList(),
  );
}

// ── Samenstellen ───────────────────────────────────────────────────────────

/// De lijst uit wat de bronnen gaven.
///
/// - Weg: geen nummer om mee kennis te maken ([goedOmTeOntdekken]: remix, live, edit, karaoke, intro, te kort, kerst
///   buiten het seizoen); wat je al hebt ([heb]); wat je wegtikte ([weg]); artiesten die je twee keer wegtikte
///   ([wegArtiesten]).
/// - **Eén per artiest**, over de hele lijst.
/// - Om de beurt uit de bronnen, in de volgorde van [Ontdekbron] (Claude, Last.fm, Deezer: wat er is), en elke
///   [kVerderElke]e plek iets verder. Nooit twee na elkaar uit hetzelfde zaad als er een ander klaarstaat.
/// - Wat de laatste [kAlGetoond] al in een lijst stond ([getoondOp], sleutel → ms), gaat achteraan.
List<OntdekNummer> stelOntdekSamen(
  Map<Ontdekbron, List<OntdekNummer>> perBron, {
  required bool Function(String artiest, String titel) heb,
  Set<String> weg = const {},
  Set<String> wegArtiesten = const {},
  Map<String, int> getoondOp = const {},
  required int nuMs,
  int max = kOntdekLengte,
  int verderElke = kVerderElke,
  int perArtiest = 1,
  DateTime? nu,
}) {
  final dag = nu ?? DateTime.fromMillisecondsSinceEpoch(nuMs);
  bool recent(OntdekNummer n) {
    final op = getoondOp[n.sleutel];
    return op != null && nuMs - op < kAlGetoond.inMilliseconds;
  }

  bool bruikbaar(OntdekNummer n) =>
      n.nummer.artist.trim().isNotEmpty &&
      goedOmTeOntdekken(n.nummer, nu: dag) &&
      !weg.contains(n.sleutel) &&
      !wegArtiesten.contains(ontdekArtiest(n.nummer.artist)) &&
      !heb(n.nummer.artist, n.nummer.title);

  // Per bron twee rijen: dichtbij en verder, wat al getoond werd achteraan (in dezelfde volgorde).
  List<OntdekNummer> rij(Iterable<OntdekNummer> ns) {
    final l = ns.where(bruikbaar).toList();
    return [...l.where((n) => !recent(n)), ...l.where(recent)];
  }

  final bronnen = [
    for (final b in Ontdekbron.values)
      if ((perBron[b] ?? const []).isNotEmpty) b,
  ];
  final dichtbij = {for (final b in bronnen) b: rij(perBron[b]!.where((n) => !n.verder))};
  final verder = {for (final b in bronnen) b: rij(perBron[b]!.where((n) => n.verder))};

  final uit = <OntdekNummer>[];
  // Hoeveel er per artiest al in staan: in een lijst één, in de voorraad [kOntdekPerArtiestVoorraad].
  final artiesten = <String, int>{};
  // En één per lied ([ontdekLied]): geen twee covers van "The Rhythm of the Night".
  final liederen = <String>{};
  final sleutels = <String>{};
  bool alGehad(OntdekNummer n) {
    if ((artiesten[ontdekArtiest(n.nummer.artist)] ?? 0) >= perArtiest) return true;
    if (sleutels.contains(n.sleutel)) return true;
    final l = ontdekLied(n.nummer.title);
    return l != null && liederen.contains(l);
  }

  var beurtDicht = 0, beurtVer = 0;

  // De eerste bruikbare uit [rijen] (om de beurt vanaf [beurt]), liefst niet uit hetzelfde zaad als de vorige.
  OntdekNummer? neem(Map<Ontdekbron, List<OntdekNummer>> rijen, int beurt) {
    final vorigeVia = uit.isEmpty ? '' : uit.last.via;
    for (final streng in [true, false]) {
      for (var k = 0; k < bronnen.length; k++) {
        final b = bronnen[(beurt + k) % bronnen.length];
        final l = rijen[b]!;
        l.removeWhere(alGehad);
        // Een paar plaatsen vooruitkijken voor een ander zaad; anders de eerste.
        for (var i = 0; i < l.length && i < 4; i++) {
          final n = l[i];
          if (streng && vorigeVia.isNotEmpty && n.via == vorigeVia) continue;
          return l.removeAt(i);
        }
      }
    }
    return null;
  }

  while (uit.length < max) {
    final plek = uit.length + 1;
    final wilVerder = verderElke > 0 && plek % verderElke == 0;
    OntdekNummer? n;
    if (wilVerder) {
      n = neem(verder, beurtVer++);
      n ??= neem(dichtbij, beurtDicht++);
    } else {
      n = neem(dichtbij, beurtDicht++);
      n ??= neem(verder, beurtVer++);
    }
    if (n == null) break;
    final a = ontdekArtiest(n.nummer.artist);
    artiesten[a] = (artiesten[a] ?? 0) + 1;
    sleutels.add(n.sleutel);
    if (ontdekLied(n.nummer.title) case final l?) liederen.add(l);
    uit.add(n);
  }
  return uit;
}

/// Een lijst van [aantal] uit de voorraad ([kOntdekLengte]): één per artiest en één per lied, in de volgorde van de
/// voorraad (die wisselt al van bron, zaad en "iets verder"). Eerst wat de laatste [kAlGetoond] niet in een lijst stond;
/// is dat te weinig, dan aangevuld met wat het langst geleden getoond werd. [bruikbaar]: wat nu nog mag (je haalde het
/// intussen op, of tikte het weg).
List<OntdekNummer> trekOntdek(List<OntdekNummer> voorraad, Map<String, int> getoondOp,
    {required int aantal, required int nuMs, bool Function(OntdekNummer n)? bruikbaar}) {
  bool vers(OntdekNummer n) {
    final ms = getoondOp[n.sleutel];
    return ms == null || nuMs - ms > kAlGetoond.inMilliseconds;
  }

  final uit = <OntdekNummer>[];
  final artiesten = <String>{}, liederen = <String>{};
  void neem(OntdekNummer n) {
    if (bruikbaar != null && !bruikbaar(n)) return;
    final l = ontdekLied(n.nummer.title);
    if (artiesten.contains(ontdekArtiest(n.nummer.artist)) || (l != null && liederen.contains(l))) return;
    artiesten.add(ontdekArtiest(n.nummer.artist));
    if (l != null) liederen.add(l);
    uit.add(n);
  }

  for (final n in voorraad) {
    if (uit.length >= aantal) break;
    if (vers(n)) neem(n);
  }
  if (uit.length < aantal) {
    final oud = [for (final n in voorraad) if (!vers(n)) n]
      ..sort((a, b) => (getoondOp[a.sleutel] ?? 0).compareTo(getoondOp[b.sleutel] ?? 0));
    for (final n in oud) {
      if (uit.length >= aantal) break;
      neem(n);
    }
  }
  return uit;
}

// ── Wegtikken ──────────────────────────────────────────────────────────────

/// Wat er weggetikt is (Saber: "dat nummer komt nooit meer"), met wat Ontdek eruit leert: twee van dezelfde artiest
/// in [kArtiestWeg] → die artiest zolang niet, en elk weggetikt nummer weegt het zaad waaruit het kwam één minder
/// ([ontdekGewicht], hoogstens drie).
class OntdekWeg {
  OntdekWeg([Map<String, ({int ms, String artiest, String via, String naam})>? begin]) : _weg = {...?begin};

  final Map<String, ({int ms, String artiest, String via, String naam})> _weg;

  Set<String> get nummers => _weg.keys.toSet();
  int get aantal => _weg.length;

  void zet(String artiest, String titel, {String via = '', required int nuMs}) => _weg[ontdekSleutel(artiest, titel)] =
      (ms: nuMs, artiest: ontdekArtiest(artiest), via: artistKey(via), naam: '$artiest — $titel');

  bool terug(String artiest, String titel) => _weg.remove(ontdekSleutel(artiest, titel)) != null;

  /// De artiesten met twee of meer weggetikte nummers in [kArtiestWeg].
  Set<String> artiesten({required int nuMs}) {
    final tel = <String, int>{};
    for (final w in _weg.values) {
      if (nuMs - w.ms < kArtiestWeg.inMilliseconds) tel[w.artiest] = (tel[w.artiest] ?? 0) + 1;
    }
    return {
      for (final e in tel.entries)
        if (e.value >= 2) e.key,
    };
  }

  /// Wat er weggetikt is, als "artiest — titel", het laatste eerst: voor de vraag aan Claude.
  List<String> namen() => [
    for (final w in (_weg.values.toList()..sort((a, b) => b.ms.compareTo(a.ms))))
      if (w.naam.isNotEmpty) w.naam,
  ];

  /// Hoeveel er weggetikt is dat uit het zaad [artiest] kwam.
  int via(String artiest) {
    final k = artistKey(artiest);
    return _weg.values.where((w) => w.via.isNotEmpty && w.via == k).length;
  }

  Map<String, dynamic> toJson() => {
    'versie': 1,
    'weg': {
      for (final e in _weg.entries)
        e.key: {
          'ms': e.value.ms,
          'a': e.value.artiest,
          if (e.value.via.isNotEmpty) 'v': e.value.via,
          if (e.value.naam.isNotEmpty) 'n': e.value.naam,
        },
    },
  };

  static OntdekWeg fromJson(Object? j) {
    final w = j is Map ? j['weg'] : null;
    if (w is! Map) return OntdekWeg();
    return OntdekWeg({
      for (final e in w.entries)
        if (e.value is Map && (e.value as Map)['ms'] is num)
          _sleutelVanNu(e.key): (
            ms: ((e.value as Map)['ms'] as num).toInt(),
            artiest: '${(e.value as Map)['a'] ?? ''}',
            via: '${(e.value as Map)['v'] ?? ''}',
            naam: '${(e.value as Map)['n'] ?? ''}',
          ),
    });
  }
}

// ── De dienst op de pc ─────────────────────────────────────────────────────

int? _middelsteJaar(List<OntdekEigen> ns) {
  final j = [for (final n in ns) if ((n.jaar ?? 0) > 1900) n.jaar!]..sort();
  return j.isEmpty ? null : j[j.length ~/ 2];
}

/// Eén bron: geeft voor deze zaden zijn nummers, met waar ze vandaan komen.
typedef OntdekBronFn = Future<List<OntdekNummer>> Function(List<OntdekArtiest> zaden);

/// De dienst op de pc: rekent één keer per dag (en op de ververs-knop), bewaart, en geeft meteen wat er ligt. Een
/// toestel krijgt het via `/api/ontdek` en tikt weg via `/api/ontdek/weg`.
class OntdekVoorJou {
  OntdekVoorJou({
    required this.artiesten,
    required this.heb,
    required this.bestand,
    required this.wegBestand,
    required this.deezer,
    this.niet,
    this.lastfm,
    this.claude,
    this.log,
    DateTime Function()? klok,
    math.Random? toeval,
  }) : klok = klok ?? DateTime.now,
       _toeval = toeval ?? math.Random();

  /// De dienst van deze pc, als die er is (`server.dart`, het scherm Ontdek).
  static OntdekVoorJou? pc;

  /// Je artiesten, met hun gewicht en hoek. Krijgt [OntdekWeg] mee zodat het gewicht kan zakken.
  final List<OntdekArtiest> Function(OntdekWeg weg) artiesten;
  final bool Function(String artiest, String titel) heb;
  final File bestand;
  final File wegBestand;
  final OntdekBronFn deezer;
  final OntdekBronFn? lastfm;

  /// Artiesten die je op "Jouw smaak" op "niet gebruiken" zette (`SmaakGegevens.niet`): ook weg uit wat er al ligt.
  final Set<String> Function()? niet;

  /// De artiesten die er nu niet in mogen: twee keer weggetikt, of [niet].
  Set<String> _wegArtiesten(int nuMs) => {..._weg.artiesten(nuMs: nuMs), ...?niet?.call()};

  /// Claude: duur, dus hoogstens [kClaudePerDag] keer per dag; wat hij gaf blijft die dag liggen ([_pool]).
  final OntdekBronFn? claude;
  final void Function(String regel)? log;
  final DateTime Function() klok;
  final math.Random _toeval;

  ///
  /// Tien (Saber, 21-11-2026: *"limiet op 10 keer per dag, want dat kost tokens zeker ?"* — over Ontdek, waar de
  /// Anthropic-sleutel op zit). Een vraag kost zoveel als een radiolijst; elke keer dat je met de hand ververst, mag hij
  /// opnieuw ([OntdekVoorJou.ververs] met `handmatig`). Daarboven ververst Ontdek met Deezer en Last.fm.
  static const int kClaudePerDag = 10;

  /// Minder ongetoonde nummers van Claude dan dit, en een ververs mag hem (de tweede keer die dag) opnieuw vragen.
  static const int kPoolVers = 10;

  OntdekLijst? _lijst;
  OntdekLijst? get lijst => _lijst;
  OntdekWeg _weg = OntdekWeg();
  OntdekWeg get weg => _weg;

  /// De lijst zonder wat er weggetikt is (ook de artiesten die twee keer weg gingen): wat een scherm te zien krijgt.
  /// Wat je intussen ophaalde, zeeft het scherm zelf weg, tegen zijn eigen bibliotheek.
  List<OntdekNummer> get zichtbaar {
    final l = _lijst;
    if (l == null) return const [];
    final weg = _weg.nummers, artiesten = _wegArtiesten(klok().millisecondsSinceEpoch);
    return [
      for (final n in l.nummers)
        if (!weg.contains(n.sleutel) &&
            !artiesten.contains(ontdekArtiest(n.nummer.artist)) &&
            // Wat je intussen hebt (gedownload, of nu pas herkend: "Work B**ch" is "Work Bitch"), meteen weg —
            // niet pas bij de volgende trekking (28-11-2026).
            !heb(n.nummer.artist, n.nummer.title))
          n,
    ];
  }

  /// Wat er nu in de lijst staat (artiest — titel): Claude krijgt het mee, zodat verversen iets anders oplevert
  /// (21-11-2026).
  List<String> alGetoond() => [
        for (final n in _lijst?.nummers ?? const <OntdekNummer>[]) '${n.nummer.artist} — ${n.nummer.title}',
      ];

  /// Wat Claude vandaag gaf, en hoe vaak hij vandaag gevraagd is.
  List<OntdekNummer> _pool = const [];
  String _poolDag = '';
  int _claudeVandaag = 0;

  /// Sleutel → wanneer hij voor het eerst in een lijst stond.
  final Map<String, int> _getoond = {};

  /// De voorraad van de laatste berekening ([kOntdekLengte]); een lijst wordt eruit getrokken ([trekOntdek]).
  List<OntdekNummer> _voorraad = const [];

  /// Mag nu nog: niet in bezit, niet weggetikt (ook niet de artiest).
  bool _bruikbaar(OntdekNummer n, int nuMs) =>
      !heb(n.nummer.artist, n.nummer.title) &&
      !_weg.nummers.contains(n.sleutel) &&
      !_wegArtiesten(nuMs).contains(ontdekArtiest(n.nummer.artist));

  /// Hoeveel artiesten in de voorraad nog een nummer hebben dat je de laatste [kAlGetoond] niet zag: zoveel kan een
  /// volgende trekking nog nieuw geven.
  int get nogVers {
    final nuMs = klok().millisecondsSinceEpoch;
    final weg = _wegArtiesten(nuMs);
    return {
      for (final n in _voorraad)
        if (!weg.contains(ontdekArtiest(n.nummer.artist)) &&
            !_weg.nummers.contains(n.sleutel) &&
            (_getoond[n.sleutel] == null || nuMs - _getoond[n.sleutel]! > kAlGetoond.inMilliseconds))
          ontdekArtiest(n.nummer.artist),
    }.length;
  }

  Future<OntdekLijst?>? _bezig;
  bool get bezig => _bezig != null;
  Timer? _klokje;

  static String _dag(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Van gisteren (of ouder): dan rekent hij opnieuw.
  bool get verouderd {
    final l = _lijst;
    if (l == null) return true;
    return _dag(DateTime.fromMillisecondsSinceEpoch(l.berekendMs)) != _dag(klok());
  }

  Future<void> laad() async {
    try {
      if (await bestand.exists()) {
        final j = jsonDecode(await bestand.readAsString());
        _lijst = OntdekLijst.fromJson(j);
        if (j is Map) {
          _poolDag = (j['poolDag'] as String?) ?? '';
          _claudeVandaag = (j['claudeVandaag'] as num?)?.toInt() ?? 0;
          _pool = [for (final n in (j['pool'] as List? ?? const [])) ?OntdekNummer.fromJson(n)];
          _voorraad = [for (final n in (j['voorraad'] as List? ?? const [])) ?OntdekNummer.fromJson(n)];
          _getoond.addAll(getoondUitJson(j['getoond']));
        }
      }
    } catch (_) {
      /* kapot of oud: dan rekenen we opnieuw */
    }
    try {
      if (await wegBestand.exists()) _weg = OntdekWeg.fromJson(jsonDecode(await wegBestand.readAsString()));
    } catch (_) {}
  }

  /// Een minuut na de start als de lijst van gisteren is, daarna elk uur kijken of er een nieuwe dag is.
  void start({Duration eerst = const Duration(seconds: 60)}) {
    _klokje?.cancel();
    Timer(eerst, () {
      if (verouderd) {
        unawaited(ververs());
      } else if (_voorraad.isEmpty) {
        // Nog geen voorraad (een lijst van vóór 26-11-2026): meteen een, zodat de eerste ververs niet hoeft te wachten.
        unawaited(ververs(bijvullen: true));
      }
    });
    _klokje = Timer.periodic(const Duration(hours: 1), (_) {
      if (verouderd) unawaited(ververs());
    });
  }

  void stop() => _klokje?.cancel();

  /// Rekent opnieuw; loopt er al een berekening, dan wacht deze daarop.
  ///
  /// [handmatig]: je drukte zelf op verversen. Dan vraagt hij Claude opnieuw om nieuwe nummers (zolang het vandaag
  /// minder dan [kClaudePerDag] keer was), niet alleen als de pool van vandaag op is.
  ///
  /// [bijvullen]: alleen de voorraad aanvullen (na [volgende]); de lijst die je net kreeg, blijft staan.
  Future<OntdekLijst?> ververs({bool handmatig = false, bool bijvullen = false}) {
    final lopend = _bezig;
    if (lopend != null) return lopend;
    final werk = _reken(handmatig: handmatig, bijvullen: bijvullen);
    _bezig = werk;
    return werk.whenComplete(() => _bezig = null);
  }

  /// Verversen met de hand: meteen een nieuwe lijst uit de voorraad ([trekOntdek]), met wat je de laatste [kAlGetoond]
  /// nog niet zag. Raakt de voorraad op (minder dan [kOntdekTrekking] artiesten met iets nieuws), dan rekent de pc op de
  /// achtergrond een nieuwe — en daar mag Claude opnieuw bij (hoogstens [kClaudePerDag] keer per dag). Nog geen
  /// voorraad: dan wel wachten op een berekening.
  Future<OntdekLijst?> volgende() async {
    if (_voorraad.isEmpty) return ververs(handmatig: true);
    final t0 = DateTime.now();
    await _trek(klok());
    final vers = nogVers;
    if (vers < kOntdekTrekking && _bezig == null) unawaited(ververs(handmatig: true, bijvullen: true));
    log?.call('ontdek: ververst — ${_lijst?.nummers.length ?? 0} uit de voorraad (${_voorraad.length}), nog $vers '
        'artiesten met iets nieuws${vers < kOntdekTrekking ? ' — de pc rekent bij' : ''} — in '
        '${DateTime.now().difference(t0).inMilliseconds} ms');
    return _lijst;
  }

  /// Een nieuwe lijst uit de voorraad, en bewaren. Wat erin komt (de eerste [kOntdekGetoond]) telt als getoond.
  Future<void> _trek(DateTime nu) async {
    final nuMs = nu.millisecondsSinceEpoch;
    _getoond.removeWhere((_, ms) => nuMs - ms > kAlGetoond.inMilliseconds);
    final nummers = trekOntdek(_voorraad, _getoond,
        aantal: kOntdekTrekking, nuMs: nuMs, bruikbaar: (n) => _bruikbaar(n, nuMs));
    for (final n in nummers.take(kOntdekGetoond)) {
      _getoond.putIfAbsent(n.sleutel, () => nuMs);
    }
    _lijst = OntdekLijst(nuMs, nummers);
    await _bewaar();
  }

  Future<void> _bewaar() async {
    final l = _lijst;
    if (l == null) return;
    try {
      await bestand.writeAsString(
        jsonEncode({
          ...l.toJson(),
          'poolDag': _poolDag,
          'claudeVandaag': _claudeVandaag,
          'pool': [for (final n in _pool) n.toJson()],
          'voorraad': [for (final n in _voorraad) n.toJson()],
          'getoond': _getoond,
        }),
      );
    } catch (_) {}
  }

  /// Wegtikken (of met [terug] ongedaan maken), en bewaren.
  Future<void> zetWeg(String artiest, String titel, {String via = '', bool terug = false}) async {
    if (terug) {
      _weg.terug(artiest, titel);
    } else {
      _weg.zet(artiest, titel, via: via, nuMs: klok().millisecondsSinceEpoch);
    }
    log?.call('ontdek: ${terug ? 'terug' : 'weg'} — $artiest — $titel${via.isEmpty ? '' : ' (via $via)'}');
    try {
      await wegBestand.writeAsString(jsonEncode(_weg.toJson()));
    } catch (_) {}
  }

  Future<OntdekLijst?> _reken({bool handmatig = false, bool bijvullen = false}) async {
    final t0 = DateTime.now();
    final nu = klok();
    final nuMs = nu.millisecondsSinceEpoch;
    final alle = artiesten(_weg);
    if (alle.isEmpty) {
      log?.call('ontdek: nog geen bibliotheek — over twee minuten opnieuw');
      Timer(const Duration(minutes: 2), () => unawaited(ververs()));
      return _lijst;
    }
    final zaden = kiesOntdekZaden(alle, toeval: _toeval);
    final vandaag = _dag(nu);
    if (_poolDag != vandaag) {
      _poolDag = vandaag;
      _claudeVandaag = 0;
      _pool = const [];
    }
    // Claude één keer per dag, en nog één keer als verversen de pool van vandaag opmaakte (minder dan [kPoolVers] die
    // nog niet getoond zijn).
    final poolVers = _pool
        .where(
          (n) =>
              !heb(n.nummer.artist, n.nummer.title) &&
              !_weg.nummers.contains(n.sleutel) &&
              !_getoond.containsKey(n.sleutel),
        )
        .length;
    final vraagClaude = claude != null && _claudeVandaag < kClaudePerDag && (handmatig || poolVers < kPoolVers);
    Future<List<OntdekNummer>> veilig(OntdekBronFn? f, String naam) async {
      if (f == null) return const [];
      try {
        return await f(zaden);
      } catch (e) {
        log?.call('ontdek: $naam mislukt — $e');
        return const [];
      }
    }

    final (dz, lf, cl) = await (
      veilig(deezer, 'deezer'),
      veilig(lastfm, 'last.fm'),
      vraagClaude ? veilig(claude, 'claude') : Future.value(const <OntdekNummer>[]),
    ).wait;
    if (vraagClaude) {
      _claudeVandaag++;
      if (cl.isNotEmpty) _pool = cl;
    }
    final perBron = {
      Ontdekbron.claude: [..._pool]..shuffle(_toeval),
      Ontdekbron.lastfm: lf,
      Ontdekbron.deezer: dz,
    };
    // Vergeet wat al lang niet meer getoond werd: het mag weer vooraan.
    _getoond.removeWhere((_, ms) => nuMs - ms > kAlGetoond.inMilliseconds);
    // De voorraad: tot [kOntdekPerArtiestVoorraad] per artiest; een lijst trekt er één per artiest uit ([_trek]).
    final voorraad = stelOntdekSamen(
      perBron,
      heb: heb,
      weg: _weg.nummers,
      wegArtiesten: _wegArtiesten(nuMs),
      getoondOp: _getoond,
      nuMs: nuMs,
      perArtiest: kOntdekPerArtiestVoorraad,
    );
    if (voorraad.isEmpty && _lijst != null) {
      log?.call('ontdek: niets gevonden — de vorige lijst blijft');
      return _lijst;
    }
    _voorraad = voorraad;
    if (bijvullen && _lijst != null) {
      await _bewaar();
    } else {
      await _trek(nu);
    }
    final nummers = _lijst!.nummers;
    final l = _lijst!;
    final hoeken = <String, int>{};
    for (final z in zaden) {
      hoeken[z.hoek] = (hoeken[z.hoek] ?? 0) + 1;
    }
    int van(Ontdekbron b) => nummers.where((n) => n.bron == b).length;
    log?.call(
      'ontdek: ${math.min(nummers.length, kOntdekGetoond)} + '
      '${math.max(0, nummers.length - kOntdekGetoond)} reserve (voorraad ${voorraad.length}, nog $nogVers artiesten '
      'met iets nieuws) uit ${zaden.length} zaden '
      '(${hoeken.entries.map((e) => '${e.key} ${e.value}').join(', ')}) — '
      'claude ${van(Ontdekbron.claude)}${vraagClaude ? ' (gevraagd: ${cl.length})' : ''}, '
      'last.fm ${van(Ontdekbron.lastfm)} (van ${lf.length}), deezer ${van(Ontdekbron.deezer)} (van ${dz.length}), '
      '${nummers.where((n) => n.verder).length} verder — ${_weg.aantal} weggetikt — '
      'in ${(DateTime.now().difference(t0).inMilliseconds / 1000).toStringAsFixed(1)} s',
    );
    return l;
  }
}
