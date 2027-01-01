/// Van losse scans naar de bladzijden van een boekje.
///
/// Het archief bewaart scans in de volgorde van wie ze maakte: de voorkant, dan meestal het opengevouwen boekje, twee
/// bladzijden per scan. Hier worden dat bladzijden zoals ze in je hand liggen: 1 is de voorkant (rechts), 2 en 3 liggen naast
/// elkaar, en de laatste is de achterkant.
library;

import 'dart:math' as math;

enum ScanSoort { voor, boekje, achter, cd, anders }

enum Helft { heel, links, rechts }

/// De hoes van het album zelf, als er bij de scans geen voorkant zit.
const kHoesScan = -1;

/// Een dubbele scan is twee keer zo breed als hoog; het doosje van een cd haalt 1,3.
const _dubbelVan = 1.7, _dubbelTot = 2.4;
const _losVan = .75, _losTot = 1.35;

/// Boven deze gelijkenis is het dezelfde afbeelding. De omslag haalde bij vier persingen .97 tot 1.00, al het andere hoogstens
/// .69; een tweede voorkant mag strenger, want die weglaten kost een bladzijde.
const _omslag = .8, _zelfdeVoorkant = .92;

/// Een dubbele scan die het archief zelf "voorkant" noemt, is al een omslag als rechts wat op de voorkant lijkt: .44 tot .99
/// bij 27 stuks, en links hoogstens .30.
const _omslagMetNaam = .4;

/// Precies tussen twee reeksen mag een slordige scan van de omslag minder lijken: bij "Stripped" .59.
const _omslagOpDeNaad = .5;
const _omslagFijn = .6;

/// Twee spreads zijn dezelfde scan als ook de details gelijk zijn ([lijktFijn]): dan is het .99. Op 24 bij 24 alleen zag
/// "Parade" (tekst op een verloop), "Atomic Kitten" (tekst op strepen) en Rick Astley (tekst in een kader) er hetzelfde uit,
/// .97 tot .99, en viel er telkens een echte bladzijde weg (01-01-2027). Op details halen die hoogstens .80.
const _grof = .9, _precies = .93;

/// Zonder details moet het op 24 bij 24 gelijk zijn.
const _grofAlleen = .995;

/// Een tweede reeks telt minstens zoveel scans.
const _reeks = 5;

class Scan {
  const Scan({
    required this.nr,
    required this.soort,
    required this.w,
    required this.h,
    this.heel = const [],
    this.links = const [],
    this.rechts = const [],
    this.fijn = const [],
    this.net = const [],
  });

  /// De plek in de lijst van het archief.
  final int nr;
  final ScanSoort soort;
  final int w, h;

  /// Grijswaarden van 24 bij 24, van de hele scan en van elke helft.
  final List<int> heel, links, rechts;

  /// Van een dubbele scan: links en rechts nog eens, [kFijn] bij [kFijn].
  final List<List<int>> fijn;

  /// Als [links] en [rechts], of als [heel], maar zonder de rand van de scanner. Die maakte bij "Stripped" alles gelijk.
  final List<List<int>> net;
  List<int> get netLinks => net.length == 2 ? net[0] : links;
  List<int> get netRechts => net.length == 2 ? net[1] : rechts;
  List<int> get netHeel => net.length == 1 ? net[0] : heel;

  double get verhouding => h == 0 ? 0 : w / h;
  bool get dubbel => verhouding > _dubbelVan && verhouding < _dubbelTot;
  bool get los => verhouding > _losVan && verhouding < _losTot;
}

typedef Bladzijde = ({int scan, Helft helft});

class Samenstelling {
  const Samenstelling(this.bladzijden, this.weg, this.gaten);

  /// Altijd een even aantal: twee per blad. Null is een lege bladzijde.
  final List<Bladzijde?> bladzijden;

  /// Wat er niet in hoort, met de reden.
  final Map<int, String> weg;

  /// Hoe vaak er een bladzijde ontbrak.
  final int gaten;

  int get echt => bladzijden.whereType<Bladzijde>().length;
}

/// Hoe sterk twee afbeeldingen op elkaar lijken: 1 is gelijk, rond 0 is iets anders. Los van licht en contrast.
double lijkt(List<int> a, List<int> b) {
  if (a.isEmpty || a.length != b.length) return 0;
  double midden(List<int> x) => x.fold<int>(0, (p, q) => p + q) / x.length;
  final ma = midden(a), mb = midden(b);
  var s = 0.0, sa = 0.0, sb = 0.0;
  for (var i = 0; i < a.length; i++) {
    final p = a[i] - ma, q = b[i] - mb;
    s += p * q;
    sa += p * p;
    sb += q * q;
  }
  return sa == 0 || sb == 0 ? 0 : s / math.sqrt(sa * sb);
}

/// De zijde van een fijne kopie voor [lijktFijn].
const kFijn = 96;

/// Als [lijkt], maar alleen de details: het papier, een verloop en grote vlakken tellen niet. Een tweede scan ligt vaak een
/// paar punten verschoven, dus het is de beste van alle verschuivingen tot [_schuif].
double lijktFijn(List<int> a, List<int> b) {
  if (a.length != kFijn * kFijn || b.length != a.length) return 0;
  final da = _details(a), db = _details(b);
  const r = _vaag + _schuif, n = kFijn - 2 * r;
  List<int> uit(List<int> d, int dx, int dy) =>
      [for (var y = r + dy; y < r + dy + n; y++) ...d.getRange(y * kFijn + r + dx, y * kFijn + r + dx + n)];
  final midden = uit(da, 0, 0);
  return [
    for (var dy = -_schuif; dy <= _schuif; dy++)
      for (var dx = -_schuif; dx <= _schuif; dx++) lijkt(midden, uit(db, dx, dy)),
  ].reduce(math.max);
}

const _schuif = 4, _vaag = 3;

/// Elk punt min het gemiddelde van de zeven bij zeven eromheen, maal 49. De buitenste [_vaag] punten blijven nul.
List<int> _details(List<int> x) {
  const z = kFijn + 1;
  final som = List<int>.filled(z * z, 0), d = List<int>.filled(kFijn * kFijn, 0);
  for (var y = 0; y < kFijn; y++) {
    var rij = 0;
    for (var k = 0; k < kFijn; k++) {
      rij += x[y * kFijn + k];
      som[(y + 1) * z + k + 1] = som[y * z + k + 1] + rij;
    }
  }
  for (var y = _vaag; y < kFijn - _vaag; y++) {
    for (var k = _vaag; k < kFijn - _vaag; k++) {
      final onder = (y + _vaag + 1) * z, boven = (y - _vaag) * z, l = k - _vaag, r = k + _vaag + 1;
      d[y * kFijn + k] = x[y * kFijn + k] * 49 - (som[onder + r] - som[boven + r] - som[onder + l] + som[boven + l]);
    }
  }
  return d;
}

/// Is dit dezelfde bladzijde, maar opnieuw op de scanner gelegd? Dan ligt hij net anders, en zegt [lijktFijn] .57. Daarom zoekt
/// elk van de zestien blokken zijn eigen plek in de andere scan. [lijkt]: hoe goed ze passen. [samen]: hoeveel buren er even ver
/// verschoven zijn. Bij een echte tweede scan bijna allemaal, bij andere tekst op hetzelfde papier gaat elk blok zijn eigen kant op.
///
/// Gemeten op 01-01-2027 op alle 7652 bladzijden uit boekjes op de pc, en met het oog nagekeken. Een spread, aan allebei de
/// kanten: P!nk .68 en .88, Kim Wilde .70 en 1.00, en van de andere kwam hoogstens één van de twee boven de grens (New Order
/// .58 en .21, Duran Duran .67 en .46). Eén losse bladzijde alleen moet beter passen: Duran Duran haalt daar .67 en .77.
({double lijkt, double samen}) opnieuwGescand(List<int> a, List<int> b) {
  const niets = (lijkt: 0.0, samen: 0.0), per = 4, schuif = 8, r = _vaag + schuif, n = (kFijn - 2 * r) ~/ per;
  if (a.length != kFijn * kFijn || b.length != a.length) return niets;
  final da = _details(a), db = _details(b), past = <double>[], plek = <int, (int, int)>{};
  for (var blok = 0; blok < per * per; blok++) {
    final y0 = r + blok ~/ per * n, x0 = r + blok % per * n;
    List<int> stuk(List<int> d, int dx, int dy) =>
        [for (var y = y0 + dy; y < y0 + dy + n; y++) ...d.getRange(y * kFijn + x0 + dx, y * kFijn + x0 + dx + n)];
    final mijn = stuk(da, 0, 0);
    // Op een leeg stuk papier is niets te herkennen.
    if (math.sqrt(mijn.fold(0.0, (s, v) => s + v * v) / mijn.length) < 1.5 * 49) continue;
    var beste = -1.0, waar = (0, 0);
    for (var dy = -schuif; dy <= schuif; dy++) {
      for (var dx = -schuif; dx <= schuif; dx++) {
        final v = lijkt(mijn, stuk(db, dx, dy));
        if (v > beste) (beste, waar) = (v, (dx, dy));
      }
    }
    past.add(beste);
    plek[blok] = waar;
  }
  if (past.length < 6) return niets;
  var buren = 0, samen = 0;
  for (final MapEntry(key: i, value: (x, y)) in plek.entries) {
    for (final j in [if (i % per < per - 1) i + 1, i + per]) {
      final q = plek[j];
      if (q == null) continue;
      buren++;
      if ((q.$1 - x).abs() <= 1 && (q.$2 - y).abs() <= 1) samen++;
    }
  }
  return (lijkt: (past..sort())[past.length ~/ 2], samen: buren == 0 ? 0 : samen / buren);
}

/// Vanaf hier is het dezelfde druk: één bladzijde alleen, en elke kant van een spread.
const _drukLos = .8, _drukSpread = .62, _samen = .7;

/// [grof] en [grof2] zijn dezelfde bladzijden op 24 bij 24. Lijken die al niet, dan hoeft het dure kijken niet.
bool _zelfdeDruk(List<int> grof, List<int> grof2, List<int> fijn, List<int> fijn2, double genoeg) {
  if (lijkt(grof, grof2) < .7) return false;
  final d = opnieuwGescand(fijn, fijn2);
  return d.lijkt >= genoeg && d.samen >= _samen;
}

bool _zelfdeSpread(Scan a, Scan b) =>
    a.fijn.length == 2 &&
    b.fijn.length == 2 &&
    _zelfdeDruk(a.links, b.links, a.fijn[0], b.fijn[0], _drukSpread) &&
    _zelfdeDruk(a.rechts, b.rechts, a.fijn[1], b.fijn[1], _drukSpread);

/// Staat de losse bladzijde [los] op [helft] (0 links, 1 rechts) van [spread]?
bool _opHelft(Scan los, Scan spread, int helft) =>
    los.fijn.length == 1 &&
    spread.fijn.length == 2 &&
    _zelfdeDruk(los.heel, helft == 0 ? spread.links : spread.rechts, los.fijn[0], spread.fijn[helft], _drukLos);

/// Is [s] de opengevouwen omslag bij deze [voor]kant? Dan zit die rechts, en is links de achterkant.
bool isOmslag(Scan s, Scan voor) => s.dubbel && _opHelft(voor, s, 1);

/// Als [lijkt], voor twee voorkanten uit `hoesStukken`. De ene scan is vaak iets krapper dan de andere, en dan vallen de lijnen
/// niet meer op elkaar: "Legend" van Bob Marley leek maar .65 op zichzelf, en met een uitsnede .93 (31-12-2026). Van 86.736
/// paren verschillende hoezen komen er zo 31 boven .75, bijna allemaal egaal.
double lijktHoes(List<List<int>> a, List<List<int>> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  return [lijkt(a[0], b[0]), for (final x in a.skip(1)) lijkt(x, b[0]), for (final x in b.skip(1)) lijkt(a[0], x)].reduce(math.max);
}

/// Welke van deze scans er al eens staan, en waarom. Dubbele en losse scans elk apart.
/// [omslag]: links de achterkant en rechts de voorkant, want bij een tweede reeks zit die er ook nog eens tussen.
Map<int, String> nogEens(Iterable<Scan> scans, {Scan? omslag}) {
  double alsOmslag(Scan s) => omslag == null
      ? 0
      : math.min(lijkt(s.netLinks, omslag.netLinks), lijkt(s.netRechts, omslag.netRechts));
  // Ook op details: op elke bladzijde van "Greatest" van Duran Duran staat hetzelfde grote woord.
  bool nogEenOmslag(Scan s) =>
      alsOmslag(s) > _omslag &&
          (s.fijn.length < 2 || omslag!.fijn.length < 2 || [0, 1].every((i) => lijktFijn(s.fijn[i], omslag.fijn[i]) > _omslagFijn)) ||
      omslag != null && _zelfdeSpread(s, omslag);
  final dubbel = scans.where((s) => s.dubbel).toList(), omslagen = {for (final s in dubbel) if (nogEenOmslag(s)) s.nr};
  final weg = {
    for (final nr in omslagen) nr: 'zelfde omslag',
    ..._nogEens(
      dubbel.where((s) => !omslagen.contains(s.nr)).toList(),
      (a, b) => (lijkt(a.netLinks, b.netLinks) + lijkt(a.netRechts, b.netRechts)) / 2,
      naad: (s) => alsOmslag(s) > _omslagOpDeNaad,
    ),
    ..._nogEens(scans.where((s) => s.los).toList(), (a, b) => lijkt(a.netHeel, b.netHeel), naad: (_) => false),
  };
  // Dezelfde bladzijde los en opengeslagen.
  for (final d in dubbel) {
    if (weg.containsKey(d.nr)) continue;
    final los = [
      for (final helft in const [0, 1]) scans.where((s) => s.los && !weg.containsKey(s.nr) && _opHelft(s, d, helft)).firstOrNull,
    ];
    if (los.every((s) => s != null && s.nr < d.nr)) {
      weg[d.nr] = 'staat er al los';
    } else {
      for (final s in los.nonNulls) {
        weg[s.nr] = 'staat ook op een spread';
      }
    }
  }
  return weg;
}

/// Soms scande iemand een boekje twee keer. Zo'n tweede scan lijkt vaak niet sterker op de eerste dan twee tekstbladzijden
/// op elkaar. Maar de hele reeks komt terug, in dezelfde volgorde: dan is het zeker.
Map<int, String> _nogEens(List<Scan> scans, double Function(Scan a, Scan b) lijken, {required bool Function(Scan s) naad}) {
  final n = scans.length, weg = <int, String>{};
  final gelijk = [
    for (final a in scans) [for (final b in scans) identical(a, b) ? -1.0 : lijken(a, b)],
  ];
  for (var o = _reeks; o <= n - _reeks; o++) {
    // De tweede reeks begint waar de eerste ophoudt, en mag aan het einde iets korter zijn.
    final samen = math.min(o, n - o);
    if (samen < o * .7) continue;
    var som = 0.0, raak = 0;
    for (var i = 0; i < samen; i++) {
      som += gelijk[i][i + o];
      // Alleen tegen de tweede helft: binnen één reeks lijken bladzijden op hetzelfde papier soms meer op elkaar.
      if (gelijk[i][i + o] >= gelijk[i].skip(o).take(o).reduce(math.max)) raak++;
    }
    // Dangerous: tien van de elf, gemiddeld .39. Bij toeval is het er een op de elf.
    if (raak < samen * .7 || som / samen < .25) continue;
    for (var i = o; i < o + samen; i++) {
      weg[scans[i].nr] = 'tweede reeks';
    }
    if (samen == o - 1 && naad(scans[o - 1])) weg[scans[o - 1].nr] = 'zelfde omslag';
    // Komen er daarna precies nog eens zoveel, dan is dat een derde keer: "As I Am" van Alicia Keys. Eén meer kan iets nieuws
    // zijn, en dan blijft alles wat erna komt.
    if (n == 3 * o) {
      for (final s in scans.skip(2 * o)) {
        weg[s.nr] = 'derde reeks';
      }
    }
    return weg;
  }
  for (var j = 1; j < n; j++) {
    for (var i = 0; i < j; i++) {
      if (_zelfdeScan(scans[i], scans[j])) weg[scans[j].nr] = 'zelfde spread';
    }
  }
  return weg;
}

/// Losse bladzijden nooit: de voor- en achterkant van "Songs In The Key Of Life" is dezelfde tekening in een andere kleur.
bool _zelfdeScan(Scan a, Scan b) {
  final grof = math.min(lijkt(a.links, b.links), lijkt(a.rechts, b.rechts));
  if (a.fijn.length < 2 || b.fijn.length < 2) return grof > _grofAlleen;
  return grof > _grof && lijktFijn(a.fijn[0], b.fijn[0]) > _precies && lijktFijn(a.fijn[1], b.fijn[1]) > _precies || _zelfdeSpread(a, b);
}

/// De eerste losse bladzijde uit het boekje is de voorkant zelf, als hij er zo sterk op lijkt (`lijktHoes`). Bij tien van de
/// 479 boekjes stond die er zo twee keer in: .874 tot .933. Alleen de eerste: verderop haalt een echte bladzijde ook .90
/// ("Kylie", dezelfde foto zonder naam), en tekst op dezelfde witte bladzijde .84.
const kEersteIsVoorkant = .865;

/// De bladzijde waarvoor [kEersteIsVoorkant] telt.
Scan? eersteLosse(Iterable<Scan> scans) {
  final s = scans.where((s) => s.soort == ScanSoort.boekje && (s.los || s.dubbel)).firstOrNull;
  return s != null && s.los ? s : null;
}

/// [hoes]: de hoes van het album, 24 bij 24 grijs, voor een persing zonder scan van de voorkant.
/// [eersteIsVoorkant]: zie [kEersteIsVoorkant].
Samenstelling stelSamen(List<Scan> scans, {List<int> hoes = const [], bool eersteIsVoorkant = false}) {
  final weg = <int, String>{};
  final voor = scans.where((s) => s.soort == ScanSoort.voor && (s.dubbel || s.los)).firstOrNull;
  if (voor == null && (hoes.isEmpty || !scans.any((s) => s.soort == ScanSoort.boekje))) {
    return const Samenstelling([], {}, 0);
  }
  // Liever die van het boekje: bij het doosje hoort vaak een foto met het plastic erbij.
  final begin = eersteIsVoorkant ? eersteLosse(scans) : null, ruil = begin != null && (voor == null || voor.los);
  if (ruil && voor != null) weg[voor.nr] = 'voorkant staat in het boekje';
  if (begin != null && !ruil) weg[begin.nr] = 'zelfde voorkant';
  final uit = <Bladzijde?>[
    ruil
        ? (scan: begin.nr, helft: Helft.heel)
        : (scan: voor?.nr ?? kHoesScan, helft: voor != null && voor.dubbel ? Helft.rechts : Helft.heel),
  ];
  final voorkant = voor == null ? hoes : (voor.dubbel ? voor.rechts : voor.heel);
  Bladzijde? achter = voor != null && voor.dubbel ? (scan: voor.nr, helft: Helft.links) : null;
  var gaten = 0;

  void vulTotEven() {
    if (uit.length.isEven) return;
    uit.add(null);
    gaten++;
  }

  // De omslag eerst: staat de achterkant er ook los tussen, dan is dat dezelfde.
  bool metNaam(Scan s) =>
      s.soort == ScanSoort.voor &&
      s.dubbel &&
      lijkt(s.netRechts, voorkant) > math.max(_omslagMetNaam, lijkt(s.netLinks, voorkant));
  final omslag = achter == null
      ? scans.where((s) => s.soort == ScanSoort.boekje && s.dubbel && lijkt(s.rechts, voorkant) > _omslag).firstOrNull ??
          scans.where(metNaam).firstOrNull ??
          (voor == null ? null : scans.where((s) => s.soort == ScanSoort.boekje && isOmslag(s, voor)).firstOrNull)
      : null;
  if (omslag != null) achter = (scan: omslag.nr, helft: Helft.links);
  final achterkant = omslag?.links ?? (achter != null ? voor!.links : const <int>[]);
  weg.addAll(
    nogEens([
      for (final s in scans)
        if (s.soort == ScanSoort.boekje && !identical(s, omslag) && !identical(s, voor) && !identical(s, begin)) s,
    ], omslag: omslag ?? (voor != null && voor.dubbel ? voor : null)),
  );

  for (final s in scans) {
    if (identical(s, voor) || identical(s, omslag) || identical(s, begin) || weg.containsKey(s.nr)) continue;
    if (s.soort != ScanSoort.boekje) {
      weg[s.nr] = s.soort.name;
    } else if (s.dubbel) {
      // Een dubbele scan ligt altijd open op een linkerbladzijde. Komt dat niet uit, dan is er een niet gescand.
      if (uit.length.isEven) {
        uit.add(null);
        gaten++;
      }
      uit
        ..add((scan: s.nr, helft: Helft.links))
        ..add((scan: s.nr, helft: Helft.rechts));
    } else if (s.los) {
      if (lijkt(s.heel, voorkant) > _zelfdeVoorkant) {
        weg[s.nr] = 'zelfde voorkant';
      } else if (lijkt(s.heel, achterkant) > _zelfdeVoorkant) {
        weg[s.nr] = 'zelfde achterkant';
      } else {
        uit.add((scan: s.nr, helft: Helft.heel));
      }
    } else {
      weg[s.nr] = 'vorm ${s.verhouding.toStringAsFixed(2)}';
    }
  }
  if (achter != null) {
    if (uit.length.isEven) {
      uit.add(null);
      gaten++;
    }
    uit.add(achter);
  } else if (uit.length > 1) {
    vulTotEven();
  }
  return Samenstelling(uit, weg, gaten);
}

/// De bladzijden van een digitaal boekje, uit de verhouding (breedte door hoogte) van elke plaat. Dat staat al op volgorde: alleen
/// een plaat van twee bladzijden naast elkaar gaat doormidden. Met [omslag] is de eerste plaat de opengevouwen omslag. Begint het
/// met een andere dubbele, dan komt met [hoes] die van het album ervoor.
List<Bladzijde?> digitaalSamen(List<double> maten, {bool omslag = false, bool hoes = true}) {
  final goed = [for (final (i, m) in maten.indexed) if (m > 0) i];
  if (goed.isEmpty) return const [];
  final smalst = goed.map((i) => maten[i]).reduce(math.min);
  // Een breed scherm is 1,78 en blijft heel.
  bool dubbel(int i) => (maten[i] > 1.9 && maten[i] < 2.2) || (maten[i] / smalst - 2).abs() < .16;
  final uit = <Bladzijde?>[], dicht = omslag && dubbel(goed.first);
  if (dicht) uit.add((scan: goed.first, helft: Helft.rechts));
  for (final i in dicht ? goed.skip(1) : goed) {
    if (!dubbel(i)) {
      uit.add((scan: i, helft: Helft.heel));
      continue;
    }
    // Links begint op een oneven plek: 1 en 2 liggen naast elkaar.
    if (uit.isEmpty) {
      uit.add(hoes ? (scan: kHoesScan, helft: Helft.heel) : null);
    } else if (uit.length.isEven) {
      uit.add(null);
    }
    uit
      ..add((scan: i, helft: Helft.links))
      ..add((scan: i, helft: Helft.rechts));
  }
  if (dicht) {
    if (uit.length.isEven) uit.add(null);
    uit.add((scan: goed.first, helft: Helft.links));
  }
  if (uit.length.isOdd) uit.add(null);
  return uit;
}
