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

/// De schaduw van de bladen die omgaan, als een fijn raster over de tafel.
///
/// Elke lamp werpt het blad op tafel; samen geven ze een halfschaduw. Daarna wordt het raster uitgesmeerd, verder naarmate het
/// blad hoger staat: vlak op het papier is een schaduw scherp, van hoog af niet.
class Schaduw {
  static const _stap = .05, _rijen = 40, _fijn = 3;
  final double _links;
  final int _kolommen;
  final Float64List _veld;

  Schaduw._(this._links, this._kolommen, this._veld);
  Schaduw.geen() : this._(0, 0, Float64List(0));

  factory Schaduw._van(List<List<Float64List>> perLamp, List<double> zwaarte, double breed, double hoog) {
    final kolommen = (3.2 * breed / _stap).ceil(), links = -kolommen * _stap / 2;
    final veld = Float64List(_rijen * kolommen), lamp = Float64List(veld.length), blad = Float64List(veld.length);
    final van = Float64List(_rijen * _fijn), tot = Float64List(_rijen * _fijn);
    const fijn = _stap / _fijn;
    for (final vormen in perLamp) {
      lamp.fillRange(0, lamp.length, 0);
      for (final (nr, p) in vormen.indexed) {
        van.fillRange(0, van.length, double.infinity);
        tot.fillRange(0, tot.length, double.negativeInfinity);
        // Per fijne rij waar het blad begint en eindigt. Ook waar het omkrult en zichzelf bedekt is dat gewoon één stuk.
        for (var i = 0, n = p.length ~/ 2; i < n; i++) {
          final q = i + 1 == n ? 0 : i + 1, x0 = p[2 * i], x1 = p[2 * q];
          final a = (p[2 * i + 1] + 1) / fijn - .5, b = (p[2 * q + 1] + 1) / fijn - .5;
          final eerst = math.max(0, math.min(a, b).ceil()), laatst = math.min(van.length - 1, math.max(a, b).floor());
          for (var r = eerst; r <= laatst; r++) {
            final x = a == b ? x0 : x0 + (r - a) / (b - a) * (x1 - x0);
            if (x < van[r]) van[r] = x;
            if (x > tot[r]) tot[r] = x;
          }
        }
        blad.fillRange(0, blad.length, 0);
        for (var r = 0; r < van.length; r++) {
          if (van[r] >= tot[r]) continue;
          final a = (van[r] - links) / _stap, b = (tot[r] - links) / _stap, o = (r ~/ _fijn) * kolommen;
          for (var k = math.max(0, a.floor()), e = math.min(kolommen - 1, b.floor()); k <= e; k++) {
            blad[o + k] += (math.min(b, k + 1.0) - math.max(a, k.toDouble())) * zwaarte[nr] / _fijn;
          }
        }
        for (var i = 0; i < lamp.length; i++) {
          if (blad[i] > lamp[i]) lamp[i] = blad[i];
        }
      }
      for (var i = 0; i < veld.length; i++) {
        veld[i] += lamp[i] / perLamp.length;
      }
    }
    final wijd = .4 + 1.5 * hoog;
    for (var keer = 0; keer < 2; keer++) {
      for (var r = 0; r < _rijen; r++) {
        _smeer(veld, lamp, r * kolommen, 1, kolommen, wijd);
      }
      for (var k = 0; k < kolommen; k++) {
        _smeer(veld, lamp, k, kolommen, _rijen, wijd);
      }
    }
    return Schaduw._(links, kolommen, veld);
  }

  /// Het gemiddelde over [wijd] vakjes aan elke kant. Een deel van een vakje telt voor dat deel, zodat de schaduw vloeiend
  /// zachter wordt en niet in sprongetjes.
  static void _smeer(Float64List v, Float64List hulp, int begin, int stap, int n, double wijd) {
    final heel = wijd.floor(), deel = wijd - heel;
    double bij(int i) => i < 0 || i >= n ? 0 : v[begin + i * stap];
    var som = 0.0;
    for (var i = -heel; i <= heel; i++) {
      som += bij(i);
    }
    for (var i = 0; i < n; i++) {
      hulp[i] = (som + deel * (bij(i - heel - 1) + bij(i + heel + 1))) / (2 * wijd + 1);
      som += bij(i + heel + 1) - bij(i - heel);
    }
    for (var i = 0; i < n; i++) {
      v[begin + i * stap] = hulp[i];
    }
  }

  bool get leeg => _kolommen == 0;

  /// Hoe donker het hier is: 0 = vol licht, 1 = geen enkele lamp.
  double op(double x, double y) {
    if (_kolommen == 0) return 0;
    final a = (x - _links) / _stap - .5, b = (y + 1) / _stap - .5;
    final k = a.floor(), r = b.floor();
    if (k < 0 || r < 0 || k + 1 >= _kolommen || r + 1 >= _rijen) return 0;
    final u = a - k, w = b - r, o = r * _kolommen + k;
    return (_veld[o] * (1 - u) + _veld[o + 1] * u) * (1 - w) +
        (_veld[o + _kolommen] * (1 - u) + _veld[o + _kolommen + 1] * u) * w;
  }
}

class BoekLicht {
  static const _lampen = 7;

  /// Zoveel van het licht komt van overal. De rest komt van de lampen en valt weg in de schaduw.
  static const _rondom = .6;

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

  /// Een blad dat ligt raakt het papier eronder en werpt niets. Die overgang loopt geleidelijk, anders springt de schaduw aan
  /// zodra je een hoek optilt.
  Schaduw schaduwVan(List<BladVorm> bladen, {double schuif = 0}) {
    final hoog = [for (final b in bladen) math.sin(math.pi * klem(b.om))];
    if (hoog.every((h) => h < 1e-6)) return Schaduw.geen();
    return Schaduw._van(
      [
        for (var i = 0; i < _lampen; i++) [for (final b in bladen) _omtrek(b, _lx[i], _ly[i], schuif)],
      ],
      [for (final h in hoog) zacht(h * 1.8)],
      bladen.first.breed,
      hoog.reduce(math.max),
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
      for (var k = 0; k < w; k++) {
        final i = j * w + k, donker = zonder ? 0.0 : schaduw.op(b.plek[3 * i] + schuif, b.plek[3 * i + 1]);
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
    return tafel(kolom.dicht[0], kolom.wijd[0], rij.dicht, rij.wijd, schaduw?.op(x, y) ?? 0);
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
