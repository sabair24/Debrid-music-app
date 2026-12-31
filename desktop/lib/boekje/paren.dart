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

/// Twee verschillende spreads haalden bij dertien boekjes hoogstens .74, dezelfde scan nog eens 1.00.
const _precies = .97;

/// Een tweede reeks telt minstens zoveel spreads.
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
  });

  /// De plek in de lijst van het archief.
  final int nr;
  final ScanSoort soort;
  final int w, h;

  /// Grijswaarden van 24 bij 24, van de hele scan en van elke helft.
  final List<int> heel, links, rechts;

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

/// Als [lijkt], voor twee voorkanten uit `hoesStukken`. De ene scan is vaak iets krapper dan de andere, en dan vallen de lijnen
/// niet meer op elkaar: "Legend" van Bob Marley leek maar .65 op zichzelf, en met een uitsnede .93 (31-12-2026). Van 86.736
/// paren verschillende hoezen komen er zo 31 boven .75, bijna allemaal egaal.
double lijktHoes(List<List<int>> a, List<List<int>> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  return [lijkt(a[0], b[0]), for (final x in a.skip(1)) lijkt(x, b[0]), for (final x in b.skip(1)) lijkt(a[0], x)].reduce(math.max);
}

/// Welke van deze dubbele scans er al eens staan, en waarom.
///
/// Soms scande iemand een boekje twee keer. Zo'n tweede scan lijkt vaak niet sterker op de eerste dan twee tekstbladzijden
/// op elkaar. Maar de hele reeks komt terug, in dezelfde volgorde: dan is het zeker.
Map<int, String> _nogEens(List<Scan> spreads) {
  final n = spreads.length, weg = <int, String>{};
  final gelijk = [
    for (final a in spreads)
      [for (final b in spreads) identical(a, b) ? -1.0 : (lijkt(a.links, b.links) + lijkt(a.rechts, b.rechts)) / 2],
  ];
  for (var o = _reeks; o <= n - _reeks; o++) {
    final samen = n - o;
    // De tweede reeks begint waar de eerste ophoudt, en mag aan het einde iets korter zijn.
    if (samen > o || samen < o * .7) continue;
    var som = 0.0, raak = 0;
    for (var i = 0; i < samen; i++) {
      som += gelijk[i][i + o];
      // Alleen tegen de tweede helft: binnen één reeks lijken bladzijden op hetzelfde papier soms meer op elkaar.
      if (gelijk[i][i + o] >= gelijk[i].skip(o).reduce(math.max)) raak++;
    }
    // Dangerous: tien van de elf, gemiddeld .39. Bij toeval is het er een op de elf.
    if (raak < samen * .7 || som / samen < .25) continue;
    for (var i = o; i < n; i++) {
      weg[spreads[i].nr] = 'tweede reeks';
    }
    return weg;
  }
  for (var j = 1; j < n; j++) {
    for (var i = 0; i < j; i++) {
      if (lijkt(spreads[i].links, spreads[j].links) > _precies &&
          lijkt(spreads[i].rechts, spreads[j].rechts) > _precies) {
        weg[spreads[j].nr] = 'zelfde spread';
      }
    }
  }
  return weg;
}

/// [hoes]: de hoes van het album, 24 bij 24 grijs, voor een persing zonder scan van de voorkant.
Samenstelling stelSamen(List<Scan> scans, {List<int> hoes = const []}) {
  final weg = <int, String>{};
  final voor = scans.where((s) => s.soort == ScanSoort.voor && (s.dubbel || s.los)).firstOrNull;
  if (voor == null && (hoes.isEmpty || !scans.any((s) => s.soort == ScanSoort.boekje))) {
    return const Samenstelling([], {}, 0);
  }
  final uit = <Bladzijde?>[
    (scan: voor?.nr ?? kHoesScan, helft: voor != null && voor.dubbel ? Helft.rechts : Helft.heel),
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
  final omslag = achter == null
      ? scans.where((s) => s.soort == ScanSoort.boekje && s.dubbel && lijkt(s.rechts, voorkant) > _omslag).firstOrNull
      : null;
  if (omslag != null) achter = (scan: omslag.nr, helft: Helft.links);
  final achterkant = omslag?.links ?? (achter != null ? voor!.links : const <int>[]);
  weg.addAll(
    _nogEens([
      for (final s in scans)
        if (s.soort == ScanSoort.boekje && s.dubbel && !identical(s, omslag) && !identical(s, voor)) s,
    ]),
  );

  for (final s in scans) {
    if (identical(s, voor) || identical(s, omslag) || weg.containsKey(s.nr)) continue;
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
