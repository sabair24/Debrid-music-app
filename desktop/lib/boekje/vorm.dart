/// De vorm van een boekje: hoe een blad papier buigt, en waar dat op het scherm terechtkomt.
///
/// Alles in bladzijdehoogten. De rug ligt op x = 0, rechts is positief; y loopt van -0,5 (onder) tot 0,5 (boven); z wijst
/// naar je toe. Eén getal per blad zegt hoe ver het om is: 0 = rechts, 1 = links.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Eén vel papier. Iets dikker dan echt, anders zie je de stapel niet.
const kDikte = 0.0026;

double klem(double x, [double a = 0, double b = 1]) => x < a ? a : (x > b ? b : x);

/// Rustig op gang en rustig tot stilstand.
double zacht(double x) {
  final k = klem(x);
  return k * k * (3 - 2 * k);
}

typedef Punt3 = ({double x, double y, double z});

/// De stand van alle bladen samen.
class BoekStand {
  /// Per blad 0 (rechts) tot 1 (links).
  final List<double> t;

  /// 0 = dicht, 1 = open.
  final double open;

  /// Zoveel schuift het boekje opzij, zodat de dichte voor- en achterkant in het midden liggen.
  final double schuif;

  BoekStand._(this.t, this.open, this.schuif);

  factory BoekStand(List<double> t, {double breed = 1}) {
    final eerst = t.isEmpty ? 0.0 : zacht(t.first), laatst = t.isEmpty ? 0.0 : zacht(t.last);
    return BoekStand._(t, eerst * (1 - laatst), breed * 0.5 * (laatst - (1 - eerst)));
  }

  /// Hoeveel bladen er rechts op blad [i] liggen. Een blad dat onderweg is telt voor een deel.
  double opRechts(int i) {
    var som = 0.0;
    for (var q = 0; q < i; q++) {
      som += 1 - t[q];
    }
    return som;
  }

  /// Hoeveel bladen er links op blad [i] liggen.
  double opLinks(int i) {
    var som = 0.0;
    for (var q = i + 1; q < t.length; q++) {
      som += t[q];
    }
    return som;
  }
}

/// Eén blad als een net van punten.
///
/// Langs het papier wordt de helling opgeteld in plaats van de plaats berekend: zo blijft elke rij even lang en rekt het
/// papier niet, hoe het ook buigt.
class BladVorm {
  final int nx, ny;
  final double breed;

  /// Drie getallen per punt (x, y, z), rij na rij van onder naar boven, in een rij van de rug naar buiten.
  final Float32List plek, richting;

  /// Hoe ver het om was bij de laatste berekening.
  double om = 0;

  /// Ligt het blad stil, dan zijn alle rijen gelijk. Dat scheelt het meeste rekenwerk, want op één na liggen alle bladen.
  bool get ligt => om <= 0 || om >= 1;

  BladVorm({this.breed = 1, this.nx = 40, this.ny = 10})
    : plek = Float32List((nx + 1) * (ny + 1) * 3),
      richting = Float32List((nx + 1) * (ny + 1) * 3);

  int get aantal => (nx + 1) * (ny + 1);

  Punt3 punt(int j, int k) {
    final o = 3 * (j * (nx + 1) + k);
    return (x: plek[o], y: plek[o + 1], z: plek[o + 2]);
  }

  /// De helling van een blad dat ligt, met [d] bladen erbovenop: bol bij de rug, en de buitenkant een beetje omhoog.
  static double rust(double s, double d, double open) {
    final bult = (s - 0.2) / 0.13;
    return open *
        (0.8 * math.pow(0.9, d) * (math.exp(-s / 0.06) - 0.25 * math.exp(-bult * bult)) +
            0.09 * math.exp(-d * 0.55) * (0.25 + s));
  }

  /// [wring] trekt één hoek voor: positief de onderste, negatief de bovenste.
  void bereken(double t, {double dR = 0, double dL = 0, double open = 1, double wring = 0}) {
    const buig = 1.3;
    om = t;
    final stap = breed / nx, slag = math.sin(math.pi * t), hoog = -(dR * (1 - t) + dL * t) * kDikte * 1.15;
    final a0 = Float64List(nx + 1), a1 = Float64List(nx + 1), rug = Float64List(nx + 1);
    for (var k = 1; k <= nx; k++) {
      final m = (k - 0.5) / nx;
      a0[k] = rust(m, dR, open);
      a1[k] = math.pi - rust(m, dL, open);
      rug[k] = (m - 0.3) * 1.5 + 0.35 * math.exp(-m / 0.09);
    }
    final rijen = ligt ? 0 : ny;
    for (var j = 0; j <= rijen; j++) {
      final v = j / ny,
          tt = klem(t + wring * (0.5 - v) * slag),
          kromte = math.sin(math.pi * tt) * buig * math.cos(math.pi * tt);
      var x = 0.0, z = hoog, o = 3 * j * (nx + 1);
      plek[o] = 0;
      plek[o + 1] = v - 0.5;
      plek[o + 2] = z;
      for (var k = 1; k <= nx; k++) {
        final f = a0[k] + (a1[k] - a0[k]) * tt + kromte * rug[k];
        x += math.cos(f) * stap;
        z += math.sin(f) * stap;
        o += 3;
        plek[o] = x;
        plek[o + 1] = v - 0.5;
        plek[o + 2] = z;
      }
    }
    _richt(rijen);
    if (rijen == ny) return;
    for (var j = 1, w = 3 * (nx + 1); j <= ny; j++) {
      plek.setRange(j * w, (j + 1) * w, plek);
      richting.setRange(j * w, (j + 1) * w, richting);
      final y = j / ny - 0.5;
      for (var o = j * w + 1; o < (j + 1) * w; o += 3) {
        plek[o] = y;
      }
    }
  }

  /// Welke kant elk punt op kijkt (de voorkant van het blad).
  void _richt(int rijen) {
    final p = plek, w = nx + 1;
    for (var j = 0; j <= rijen; j++) {
      for (var k = 0; k <= nx; k++) {
        final a = 3 * (j * w + (k == 0 ? 0 : k - 1)), c = 3 * (j * w + (k == nx ? nx : k + 1));
        final d = 3 * ((j == 0 ? 0 : j - 1) * w + k), e = 3 * ((j == ny ? ny : j + 1) * w + k), o = 3 * (j * w + k);
        final ux = p[c] - p[a], uy = p[c + 1] - p[a + 1], uz = p[c + 2] - p[a + 2];
        // Een liggend blad heeft maar één rij: overdwars loopt het dan recht naar boven.
        final een = rijen == 0;
        final vx = een ? 0.0 : p[e] - p[d], vy = een ? 1.0 : p[e + 1] - p[d + 1], vz = een ? 0.0 : p[e + 2] - p[d + 2];
        final x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx;
        final l = math.sqrt(x * x + y * y + z * z), f = l == 0 ? 0.0 : 1 / l;
        richting[o] = x * f;
        richting[o + 1] = y * f;
        richting[o + 2] = z * f;
      }
    }
  }
}

/// Waar je staat te kijken: recht voor het boekje, een tikje van onderen.
class Camera {
  final double _cx, _cy, _cz, _uy, _uz, _fy, _fz, _schaal;
  final Offset _midden;

  /// Zoveel beeldpunten is één bladzijdehoogte, op de plek waar het papier ligt.
  final double maat;

  Camera._(this._cx, this._cy, this._cz, this._uy, this._uz, this._fy, this._fz, this._schaal, this._midden, this.maat);

  /// [kant] zet één bladzijde groot in beeld: -1 de linker, 1 de rechter, ertussen onderweg. Zonder [kant] het hele boekje.
  factory Camera.voor(Size beeld, {required double breed, required BoekStand stand, double? kant}) {
    const hoek = 31 * math.pi / 360; // halve openingshoek
    final tan = math.tan(hoek), a = beeld.width / math.max(1.0, beeld.height);
    final nodigBreed = kant != null ? breed * 1.07 : breed * (1.12 + 0.98 * stand.open);
    final nodigHoog = kant != null ? 1.12 : 1.26;
    final ver = math.max(nodigHoog, nodigBreed / a) / (2 * tan);
    // De blik is een graad of vier gekanteld; dat geeft diepte zonder dat het boekje scheef lijkt.
    const helling = 0.0735;
    final fy = math.sin(helling), fz = -math.cos(helling);
    final x = kant == null ? 0.0 : breed * 0.5 * kant + stand.schuif;
    final schaal = beeld.height / 2 / tan;
    return Camera._(
      x,
      -fy * ver,
      -fz * ver,
      math.cos(helling),
      math.sin(helling),
      fy,
      fz,
      schaal,
      beeld.center(Offset.zero),
      schaal / ver,
    );
  }

  Offset scherm(double x, double y, double z) {
    final dx = x - _cx, dy = y - _cy, dz = z - _cz;
    final f = _schaal / math.max(0.05, dy * _fy + dz * _fz);
    return Offset(_midden.dx + dx * f, _midden.dy - (dy * _uy + dz * _uz) * f);
  }

  /// Een plat net op hoogte [z]: elke kolom in [xs] bij elke rij in [ys].
  void vlak(List<double> xs, List<double> ys, double z, Float32List uit) {
    var o = 0;
    for (final y in ys) {
      final dy = y - _cy, dz = z - _cz, f = _schaal / math.max(0.05, dy * _fy + dz * _fz);
      final sy = _midden.dy - (dy * _uy + dz * _uz) * f;
      for (final x in xs) {
        uit[o++] = _midden.dx + (x - _cx) * f;
        uit[o++] = sy;
      }
    }
  }

  /// Hetzelfde voor een heel net tegelijk: [bron] x, y, z per punt, [uit] x, y per punt.
  void schermen(Float32List bron, double schuif, Float32List uit) {
    for (var i = 0, o = 0; i < bron.length; i += 3, o += 2) {
      final dx = bron[i] + schuif - _cx, dy = bron[i + 1] - _cy, dz = bron[i + 2] - _cz;
      final f = _schaal / math.max(0.05, dy * _fy + dz * _fz);
      uit[o] = _midden.dx + dx * f;
      uit[o + 1] = _midden.dy - (dy * _uy + dz * _uz) * f;
    }
  }

  /// Van een plek op het papier naar jouw oog, opzij en naar voren: meer telt niet voor de glans.
  (double, double) naarOog(double x, double z) {
    final dx = _cx - x, dz = _cz - z, l = math.sqrt(dx * dx + dz * dz);
    return (dx / l, dz / l);
  }
}
