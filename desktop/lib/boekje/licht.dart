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
    for (var j = 0; j <= b.ny; j++) {
      final rij = schaduw == null || schaduw.leeg ? null : schaduw.rij(b.plek[3 * j * w + 1]);
      for (var k = 0; k < w; k++) {
        final i = j * w + k, o = 3 * i;
        final nx = b.richting[o] * om, ny = b.richting[o + 1] * om, nz = b.richting[o + 2] * om;
        final x = b.plek[o] + schuif, donker = rij == null ? 0.0 : Schaduw.op(rij, x, .06);
        final recht = math.max(0.0, nx * _dx + ny * _dy + nz * _dz) / _dz;
        final h = (_rondom * (.86 + .14 * nz.abs()) + (1 - _rondom) * recht * (1 - donker)) * vouw[k];
        final oog = camera.naarOog(x, b.plek[o + 1], b.plek[o + 2]);
        var g = (_spiegel(nx, nz, oog, _raam, 46) + .45 * _spiegel(nx, nz, oog, _lamp, 60)) * _glans;
        g = g * (1 - .7 * donker) * vouw[k] + (h > 1 ? (h - 1) * .28 : 0);
        final grijs = (klem(h) * 255).round(), a = (klem(g, 0, .6) * 255).round();
        uit.licht[i] = 0xff000000 | grijs << 16 | grijs << 8 | grijs;
        uit.glans[i] = a << 24 | 0xfff8ee;
        if (a > 3) glimt = true;
      }
    }
    uit.glimt = glimt;
  }

  /// De glans van een hoog raam: alleen de kanteling om de rug telt, want een raam loopt van onder tot boven.
  static double _spiegel(double nx, double nz, Punt3 oog, (double, double) lamp, double scherpte) {
    final hx = oog.x + lamp.$1,
        hz = oog.z + lamp.$2,
        l = math.sqrt(hx * hx + hz * hz),
        n = math.sqrt(nx * nx + nz * nz);
    if (l == 0 || n == 0) return 0;
    final c = (nx * hx + nz * hz) / (l * n);
    return c <= 0 ? 0 : math.pow(c, scherpte).toDouble();
  }

  /// Hoe donker de tafel is op [x], [y]: de schaduw van het boekje zelf, en die van de bladen die omgaan.
  double opTafel(
    double x,
    double y, {
    required BoekStand stand,
    required double breed,
    Schaduw? schaduw,
    List<List<double>>? rij,
  }) {
    final links = (stand.t.isEmpty ? 0.0 : zacht(stand.t.first)) * breed,
        rechts = (1 - (stand.t.isEmpty ? 1.0 : zacht(stand.t.last))) * breed;
    // Het licht komt van linksboven, dus de schaduw valt iets naar rechts en naar onderen.
    final px = x - stand.schuif - .022, py = y + .03;
    double rand(double van, double tot, double p, double zachtheid) =>
        zacht((p - van) / zachtheid + .5) * zacht((tot - p) / zachtheid + .5);
    final dicht = rand(-links, rechts, px, .05) * rand(-.5, .5, py, .05);
    final wijd = rand(-links - .03, rechts + .05, px, .26) * rand(-.56, .5, py, .26);
    final om = rij != null
        ? Schaduw.op(rij, x, .12)
        : (schaduw == null || schaduw.leeg ? 0.0 : Schaduw.op(schaduw.rij(y), x, .12));
    return klem(1 - (1 - .5 * dicht) * (1 - .42 * wijd) * (1 - .55 * om));
  }
}
