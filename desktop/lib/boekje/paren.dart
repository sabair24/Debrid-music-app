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

/// [hoes]: de hoes van het album, 24 bij 24 grijs, voor een persing zonder scan van de voorkant.
Samenstelling stelSamen(List<Scan> scans, {List<int> hoes = const []}) {
  final weg = <int, String>{};
  final voor = scans.where((s) => s.soort == ScanSoort.voor && (s.dubbel || s.los)).firstOrNull;
  if (voor == null && (hoes.isEmpty || !scans.any((s) => s.soort == ScanSoort.boekje))) {
    return const Samenstelling([], {}, 0);
  }
  final uit = <Bladzijde?>[(scan: voor?.nr ?? kHoesScan, helft: voor != null && voor.dubbel ? Helft.rechts : Helft.heel)];
  final voorkant = voor == null ? hoes : (voor.dubbel ? voor.rechts : voor.heel);
  Bladzijde? achter = voor != null && voor.dubbel ? (scan: voor.nr, helft: Helft.links) : null;
  var gaten = 0;

  void vulTotEven() {
    if (uit.length.isEven) return;
    uit.add(null);
    gaten++;
  }

  for (final s in scans) {
    if (identical(s, voor)) continue;
    if (s.soort != ScanSoort.boekje) {
      weg[s.nr] = s.soort.name;
    } else if (s.dubbel) {
      if (achter == null && lijkt(s.rechts, voorkant) > _omslag) {
        achter = (scan: s.nr, helft: Helft.links);
        continue;
      }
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
