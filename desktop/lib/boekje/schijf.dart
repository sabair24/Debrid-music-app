/// Is een scan een foto van de schijf zelf, en geen bladzijde? De uitgever van een scan zegt dat er niet altijd bij.
library;

import 'dart:math' as math;

import 'package:image/image.dart' as img;

/// De hele cd, of het midden ervan van dichtbij.
bool isSchijf(img.Image im) {
  if ((im.width / im.height - 1).abs() > .08) return false;
  final k = _Rondom(im);
  return k.heleCd() || k.lichteCd() || k.middenVanCd();
}

double _lang(double x, double y) => math.sqrt(x * x + y * y);

/// Een scan klein, om te kijken wat er om een punt heen loopt.
class _Rondom {
  _Rondom(img.Image im) : k = img.copyResize(im, width: n, height: n, interpolation: img.Interpolation.average) {
    l = [for (final p in k) p.luminanceNormalized * 255.0];
  }

  static const n = 128, _hoeken = 48;
  static final _richting = [
    for (var i = 0; i < _hoeken; i++) (math.cos(i * 2 * math.pi / _hoeken), math.sin(i * 2 * math.pi / _hoeken)),
  ];
  final img.Image k;
  late final List<double> l;

  double licht(double x, double y) {
    final x0 = x.floor().clamp(0, n - 2), y0 = y.floor().clamp(0, n - 2), p = y0 * n + x0;
    final fx = (x - x0).clamp(0.0, 1.0), fy = (y - y0).clamp(0.0, 1.0);
    return (l[p] * (1 - fx) + l[p + 1] * fx) * (1 - fy) + (l[p + n] * (1 - fx) + l[p + n + 1] * fx) * fy;
  }

  /// Hoeveel het lichter wordt naar buiten toe, rondom op straal [r].
  Iterable<double> sprongen(double mx, double my, double r) => _richting.map((q) =>
      licht(mx + (r + 1) * q.$1, my + (r + 1) * q.$2) - licht(mx + (r - 1) * q.$1, my + (r - 1) * q.$2));

  /// Het deel van de cirkel met straal [r] waar het beeld dezelfde kant op verspringt.
  double rond(double mx, double my, double r, double sprong) {
    var op = 0, neer = 0;
    for (final d in sprongen(mx, my, r)) {
      if (d > sprong) op++;
      if (d < -sprong) neer++;
    }
    return math.max(op, neer) / _hoeken;
  }

  bool ergens(double mx, double my, int van, int tot, double genoeg, [double sprong = 2.5]) {
    for (var r = van; r <= tot; r++) {
      if (rond(mx, my, r.toDouble(), sprong) >= genoeg) return true;
    }
    return false;
  }

  /// Ligt hier een cd op de scanner? Die heeft een cirkel rond het gat én een aan de rand, en die lopen allebei helemaal rond.
  ///
  /// Gemeten op 01-01-2027 op 1500 bladzijden uit boekjes op de pc: 25 keer ja, 24 echte cd's en één bladzijde die als plaat
  /// getekend is. Van 36 scans die het archief zelf als schijf bewaart 28. `looksLikeDisc` (artwork.dart) zei op dezelfde
  /// bladzijden 47 keer ja, waarvan de helft gewone bladzijden waren, en miste een witte cd op wit.
  bool heleCd() {
    // Zelden ligt een cd precies in het midden van de foto.
    for (var dy = -4; dy <= 4; dy += 2) {
      for (var dx = -4; dx <= 4; dx += 2) {
        final x = (n - 1) / 2 + dx, y = (n - 1) / 2 + dy;
        if (ergens(x, y, 54, 62, .88) && ergens(x, y, 5, 27, .9) && _isGat(x, y)) return true;
      }
    }
    return false;
  }

  /// Een lichte cd op wit papier: van de buitenrand valt dan soms een kwart weg. Die mag vager zijn als de rest klopt: een cirkel
  /// rond een leeg gat, en het meeste eromheen loopt mee rond.
  ///
  /// Gemeten op 01-01-2027 op alle 7652 bladzijden uit boekjes op de pc: dertien cd's erbij, geen enkele gewone bladzijde.
  bool lichteCd() {
    for (var dy = -4; dy <= 4; dy += 2) {
      for (var dx = -4; dx <= 4; dx += 2) {
        final x = (n - 1) / 2 + dx, y = (n - 1) / 2 + dy;
        if (ergens(x, y, 54, 62, .7) &&
            ergens(x, y, 5, 27, .85) &&
            _spreiding((px, py) => _lang(px - x, py - y) < 5).licht <= 4.5 &&
            _omHetMidden(x, y, 28) >= .5) {
          return true;
        }
      }
    }
    return false;
  }

  /// Door het gat kijk je op iets egaals. Ligt de cd in zijn doosje, dan zie je daar de pin; die is net zo rond als de cd.
  bool _isGat(double mx, double my) =>
      _spreiding((x, y) => _lang(x - mx, y - my) < 5).licht <= 12 || _omHetMidden(mx, my, 28) >= .75;

  /// Het midden van de onderkant, van dichtbij op de code gefotografeerd: de buitenrand valt dan buiten beeld. Door het gat kijk
  /// je op iets egaals, daaromheen loopt minstens één cirkel helemaal rond, en zo goed als alles in beeld verloopt om dat ene punt.
  ///
  /// Gemeten op 01-01-2027 op alle 5867 bladzijden uit boekjes op de pc: 70 van de 71 zulke foto's, en geen enkele gewone
  /// bladzijde. Wat in beeld om het midden verloopt: 69 tot 98 % bij die foto's. Het gat: hoogstens 5 verschil, en bij ronde
  /// tekeningen op een bladzijde minstens 7,6.
  bool middenVanCd() {
    if (_spreiding((x, y) => _lang(x - (n - 1) / 2, y - (n - 1) / 2) > 46).licht < 15) return false;
    for (var dy = -8; dy <= 8; dy += 2) {
      for (var dx = -8; dx <= 8; dx += 2) {
        final x = (n - 1) / 2 + dx, y = (n - 1) / 2 + dy, rest = 62 - math.max<int>(dx.abs(), dy.abs());
        final gat = _spreiding((px, py) => _lang(px - x, py - y) < 7);
        if (gat.licht > 5 || gat.bont > 20) continue;
        if (ergens(x, y, 8, math.min(50, rest), .9, 4) && _omHetMidden(x, y, rest) >= .63) return true;
      }
    }
    return false;
  }

  /// Welk deel van de sprongen naar buiten toe er over de hele cirkel hetzelfde is.
  double _omHetMidden(double mx, double my, int tot) {
    var samen = 0.0, alles = 0.0;
    for (var r = 4; r <= tot; r++) {
      var som = 0.0, los = 0.0;
      for (final d in sprongen(mx, my, r.toDouble())) {
        som += d;
        los += d.abs();
      }
      samen += som.abs();
      alles += los;
    }
    return alles == 0 ? 0 : samen / alles;
  }

  /// Hoeveel het licht verschilt in een deel van het beeld (standaardafwijking), en hoe bont het daar gemiddeld is.
  ({double licht, double bont}) _spreiding(bool Function(int x, int y) waar) {
    var m = 0, som = 0.0, kwadraat = 0.0, r = 0.0, g = 0.0, b = 0.0;
    for (final p in k) {
      if (!waar(p.x, p.y)) continue;
      final v = l[p.y * n + p.x];
      m++;
      som += v;
      kwadraat += v * v;
      r += p.rNormalized;
      g += p.gNormalized;
      b += p.bNormalized;
    }
    return (
      licht: math.sqrt(math.max(0, kwadraat / m - som * som / m / m)),
      bont: (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b))) / m * 255,
    );
  }
}
