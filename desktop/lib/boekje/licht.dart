/// Licht, glans en schaduw op het papier van een boekje.
///
/// Alles wordt per punt van het net uitgerekend en daartussen loopt het vanzelf over. Dat is genoeg voor zachte schaduwen en
/// scheelt het toestel wazig gemaakte lagen over het hele scherm, juist wat een Shield traag maakt.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'vorm.dart';

/// De kleuren van één blad: [licht] vermenigvuldigt de scan, [glans] is wit eroverheen.
class Verf {
  final Int32List licht, glans;

  /// Of er ergens genoeg glans is om te tekenen.
  bool glimt = false;

  Verf(int punten) : licht = Int32List(punten), glans = Int32List(punten);
}

/// De omtrek van bladen die omgaan, voor elke lamp op het vlak van de tafel geworpen.
class Schaduw {
  final List<List<Float64List>> _perLamp;

  /// Per blad hoe zwaar zijn schaduw telt. Een blad dat ligt raakt het papier eronder en werpt niets; die overgang loopt
  /// geleidelijk, anders springt de schaduw aan zodra je een hoek optilt.
  final List<double> _zwaarte;
  Schaduw._(this._perLamp, this._zwaarte);

  bool get leeg => _zwaarte.every((z) => z == 0);

  /// Waar een rij op hoogte [y] in de schaduw ligt: per lamp telkens begin, eind en zwaarte.
  List<List<double>> rij(double y) {
    final uit = <List<double>>[];
    for (final vormen in _perLamp) {
      final paren = <double>[];
      for (final (b, p) in vormen.indexed) {
        final kruis = <double>[];
        final n = p.length ~/ 2;
        for (var i = 0; i < n; i++) {
          final q = i + 1 == n ? 0 : i + 1, y0 = p[2 * i + 1], y1 = p[2 * q + 1];
          if ((y0 <= y) == (y1 <= y)) continue;
          kruis.add(p[2 * i] + (y - y0) / (y1 - y0) * (p[2 * q] - p[2 * i]));
        }
        kruis.sort();
        for (var i = 0; i + 1 < kruis.length; i += 2) {
          paren.addAll([kruis[i], kruis[i + 1], _zwaarte[b]]);
        }
      }
      uit.add(paren);
    }
    return uit;
  }

  /// Hoe donker het op [x] is in een [rij]: 0 = vol licht, 1 = geen enkele lamp.
  static double op(List<List<double>> rij, double x, double rand) {
    if (rij.isEmpty) return 0;
    var som = 0.0;
    for (final paren in rij) {
      var hier = 0.0;
      for (var i = 0; i < paren.length; i += 3) {
        final d = klem((x - paren[i]) / rand + .5) * klem((paren[i + 1] - x) / rand + .5) * paren[i + 2];
        if (d > hier) hier = d;
      }
      som += hier;
    }
    return som / rij.length;
  }
}

class BoekLicht {
  static const _lampen = 7;

  /// Zoveel van het licht komt van overal. De rest komt van de lampen en valt weg in de schaduw.
  static const _rondom = .46;

  /// Zijdeglans.
  static const _glans = .3;

  final Float64List _lx = Float64List(_lampen), _ly = Float64List(_lampen);
  late final double _dx, _dy, _dz;
  late final (double, double) _raam, _lamp;

  /// [zij] schuift het licht opzij, van -1 tot 1: als je de muis beweegt of het toestel kantelt.
  BoekLicht({double zij = 0}) {
    final bx = -1.2 + zij * .75, by = 1.25, bz = 2.5;
    for (var i = 0; i < _lampen; i++) {
      final h = i * 2.399, r = .62 * math.sqrt((i + .5) / _lampen);
      _lx[i] = (bx + math.cos(h) * r) / bz;
      _ly[i] = (by + math.sin(h) * r) / bz;
    }
    final l = math.sqrt(bx * bx + by * by + bz * bz);
    _dx = bx / l;
    _dy = by / l;
    _dz = bz / l;
    _raam = _norm(-4.4 + zij * 2.6, 3.3);
    _lamp = _norm(4 + zij * 2.6, 2.4);
  }

  static (double, double) _norm(double x, double z) {
    final l = math.sqrt(x * x + z * z);
    return (x / l, z / l);
  }

  Schaduw schaduwVan(List<BladVorm> bladen, {double schuif = 0}) {
    if (bladen.isEmpty) return Schaduw._(const [], const []);
    return Schaduw._(
      [
        for (var i = 0; i < _lampen; i++) [for (final b in bladen) _omtrek(b, _lx[i], _ly[i], schuif)],
      ],
      [for (final b in bladen) zacht(math.sin(math.pi * b.om) * 1.8)],
    );
  }

  static Float64List _omtrek(BladVorm b, double lx, double ly, double schuif) {
    final punten = <double>[];
    void bij(int j, int k) {
      final o = 3 * (j * (b.nx + 1) + k), z = b.plek[o + 2] > 0 ? b.plek[o + 2] : 0.0;
      punten
        ..add(b.plek[o] + schuif - lx * z)
        ..add(b.plek[o + 1] - ly * z);
    }

    for (var k = 0; k <= b.nx; k += 2) {
      bij(0, k);
    }
    for (var j = 1; j < b.ny; j++) {
      bij(j, b.nx);
    }
    for (var k = b.nx; k >= 0; k -= 2) {
      bij(b.ny, k);
    }
    return Float64List.fromList(punten);
  }

  void belicht(
    BladVorm b,
    Verf uit, {
    required bool achter,
    required double open,
    required Camera camera,
    required double schuif,
    Schaduw? schaduw,
  }) {
    final om = achter ? -1.0 : 1.0, w = b.nx + 1;
    final vouw = Float64List(w);
    for (var k = 0; k < w; k++) {
      final s = k / b.nx;
      vouw[k] = 1 - open * .5 * math.exp(-s / .045) - open * .1 * math.exp(-s / .2);
    }
    var glimt = false;
    // Van een liggend blad zijn alle rijen gelijk: dan is één rij genoeg, en verschilt alleen de schaduw.
    final van0 = Float64List(w), recht0 = Float64List(w), glans0 = Float64List(w);
    void rij0(int j) {
      for (var k = 0; k < w; k++) {
        final o = 3 * (j * w + k);
        final nx = b.richting[o] * om, ny = b.richting[o + 1] * om, nz = b.richting[o + 2] * om;
        final recht = nx * _dx + ny * _dy + nz * _dz, oog = camera.naarOog(b.plek[o] + schuif, b.plek[o + 2]);
        van0[k] = _rondom * (.86 + .14 * nz.abs()) * vouw[k];
        recht0[k] = recht <= 0 ? 0 : (1 - _rondom) * recht / _dz * vouw[k];
        glans0[k] = _spiegel(nx, nz, oog) * _glans * vouw[k];
      }
    }

    if (b.ligt) rij0(0);
    final zonder = schaduw == null || schaduw.leeg;
    for (var j = 0; j <= b.ny; j++) {
      if (b.ligt && zonder && j > 0) {
        uit.licht.setRange(j * w, (j + 1) * w, uit.licht);
        uit.glans.setRange(j * w, (j + 1) * w, uit.glans);
        continue;
      }
      if (!b.ligt) rij0(j);
      final rij = zonder ? null : schaduw.rij(b.plek[3 * j * w + 1]);
      for (var k = 0; k < w; k++) {
        final i = j * w + k, donker = rij == null ? 0.0 : Schaduw.op(rij, b.plek[3 * i] + schuif, .06);
        final h = van0[k] + recht0[k] * (1 - donker);
        final g = glans0[k] * (1 - .7 * donker) + (h > 1 ? (h - 1) * .28 : 0);
        final grijs = (klem(h) * 255).round(), a = (klem(g, 0, .6) * 255).round();
        uit.licht[i] = 0xff000000 | grijs << 16 | grijs << 8 | grijs;
        uit.glans[i] = a << 24 | 0xfff8ee;
        if (a > 3) glimt = true;
      }
    }
    uit.glimt = glimt;
  }

  /// De glans van een hoog raam links en een lamp rechts. Alleen de kanteling om de rug telt, want ze lopen van onder tot
  /// boven.
  double _spiegel(double nx, double nz, (double, double) oog) {
    final n = math.sqrt(nx * nx + nz * nz);
    if (n == 0) return 0;
    double fel((double, double) lamp) {
      final hx = oog.$1 + lamp.$1, hz = oog.$2 + lamp.$2, l = math.sqrt(hx * hx + hz * hz);
      return l == 0 ? 0 : math.max(0, (nx * hx + nz * hz) / (l * n));
    }

    // Machten door keer op keer te kwadrateren: vele malen sneller dan `pow`, en dit gebeurt duizenden keren per beeld.
    double kwadraten(double x, int keer) {
      for (var i = 0; i < keer; i++) {
        x *= x;
      }
      return x;
    }

    final a = fel(_raam), b = fel(_lamp);
    return kwadraten(a * a * a, 4) + .45 * kwadraten(b, 6);
  }

  /// Hoe donker de tafel is op [x], [y]: de schaduw van het boekje zelf, en die van de bladen die omgaan.
  double opTafel(double x, double y, {required BoekStand stand, required double breed, Schaduw? schaduw}) {
    final kolom = tafelKolommen([x], stand, breed), rij = tafelRij(y);
    final om = schaduw == null || schaduw.leeg ? 0.0 : Schaduw.op(schaduw.rij(y), x, .12);
    return tafel(kolom.dicht[0], kolom.wijd[0], rij.dicht, rij.wijd, om);
  }

  static double _rand(double van, double tot, double p, double zachtheid) =>
      zacht((p - van) / zachtheid + .5) * zacht((tot - p) / zachtheid + .5);

  /// Het deel van [opTafel] dat alleen van opzij afhangt; per kolom één keer. Het licht komt van linksboven, dus de schaduw
  /// valt iets naar rechts en naar onderen.
  static ({Float64List dicht, Float64List wijd}) tafelKolommen(List<double> xs, BoekStand stand, double breed) {
    final links = (stand.t.isEmpty ? 0.0 : zacht(stand.t.first)) * breed;
    final rechts = (1 - (stand.t.isEmpty ? 1.0 : zacht(stand.t.last))) * breed, schuif = stand.schuif + .022;
    return (
      dicht: Float64List.fromList([for (final x in xs) _rand(-links, rechts, x - schuif, .05)]),
      wijd: Float64List.fromList([for (final x in xs) _rand(-links - .03, rechts + .05, x - schuif, .26)]),
    );
  }

  static ({double dicht, double wijd}) tafelRij(double y) =>
      (dicht: _rand(-.5, .5, y + .03, .05), wijd: _rand(-.56, .5, y + .03, .26));

  static double tafel(double dichtX, double wijdX, double dichtY, double wijdY, double om) =>
      klem(1 - (1 - .5 * dichtX * dichtY) * (1 - .42 * wijdX * wijdY) * (1 - .55 * om));
}
