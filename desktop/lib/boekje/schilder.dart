/// Tekent het boekje: de tafel, de stapels links en rechts, en de bladen die omgaan.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'licht.dart';
import 'vorm.dart';

/// Papier waar nog geen scan voor is.
const kPapier = Color(0xfff3efe7);

/// Welke bladen je ziet, in de volgorde waarin ze getekend worden: eerst de stapels van onder naar boven, dan wat omgaat.
///
/// Onder het bovenste blad steken hoogstens drie randjes uit. Meer tekenen ziet niemand, en een dik boekje mag niet zwaarder
/// zijn dan een dun.
List<int> zichtbareBladen(BoekStand s) {
  const randen = 3;
  final n = s.t.length, links = <int>[], rechts = <int>[], naarLinks = <int>[], naarRechts = <int>[];
  for (var i = 0; i < n; i++) {
    final t = s.t[i];
    (t <= 0 ? rechts : (t >= 1 ? links : (t < .5 ? naarRechts : naarLinks))).add(i);
  }
  return [
    ...links.length > randen + 1 ? links.sublist(links.length - randen - 1) : links,
    ...(rechts.length > randen + 1 ? rechts.sublist(0, randen + 1) : rechts).reversed,
    ...naarRechts.reversed,
    ...naarLinks,
  ];
}

class BoekSchilder extends CustomPainter {
  /// Per blad 0 (rechts) tot 1 (links).
  final List<double> t;

  /// Twee per blad: voorkant, achterkant. Null = nog niet geladen.
  final List<ui.Image?> beelden;

  /// Breedte van een bladzijde, gedeeld door de hoogte.
  final double breed;
  final double wring, zij;

  /// Eén bladzijde groot in beeld: -1 links, 1 rechts. Null = het hele boekje.
  final double? kant;

  /// Loopt op als er een scan bijkomt.
  final int versie;

  /// Minder punten per blad, voor een toestel dat het anders niet bijhoudt.
  final bool licht;

  BoekSchilder({
    required List<double> t,
    required this.beelden,
    this.breed = 1,
    this.wring = .17,
    this.zij = 0,
    this.kant,
    this.versie = 0,
    this.licht = false,
    super.repaint,
  }) : t = List.of(t, growable: false);

  @override
  bool shouldRepaint(BoekSchilder oud) {
    if (oud.wring != wring || oud.zij != zij || oud.kant != kant || oud.versie != versie || oud.breed != breed) {
      return true;
    }
    if (oud.licht != licht || oud.t.length != t.length || !identical(oud.beelden, beelden)) return true;
    for (var i = 0; i < t.length; i++) {
      if (oud.t[i] != t[i]) return true;
    }
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (t.isEmpty || size.isEmpty) return;
    final stand = BoekStand(t, breed: breed), camera = Camera.voor(size, breed: breed, stand: stand, kant: kant);
    final open = .18 + .82 * stand.open, bol = BoekLicht(zij: zij);
    final volgorde = zichtbareBladen(stand);

    // Eerst de vorm van alles, want de bladen die omgaan werpen schaduw op wat eronder ligt.
    final vormen = <int, BladVorm>{};
    final los = <BladVorm>[], valtSchaduw = t.any((x) => x > 0 && x < 1);
    int? bovenLinks, bovenRechts;
    for (final i in volgorde) {
      if (t[i] >= 1) bovenLinks = i;
      if (t[i] <= 0) bovenRechts = i;
    }
    for (final i in volgorde) {
      final beweegt = t[i] > 0 && t[i] < 1, bovenop = i == bovenLinks || i == bovenRechts;
      final v = BladVorm(
        breed: breed,
        nx: !beweegt && !bovenop ? 16 : (licht ? 24 : 40),
        ny: beweegt ? (licht ? 6 : 10) : (bovenop ? (valtSchaduw && !licht ? 20 : 10) : 1),
      );
      v.bereken(t[i], dR: stand.opRechts(i), dL: stand.opLinks(i), open: open, wring: wring);
      vormen[i] = v;
      if (beweegt) los.add(v);
    }
    final schaduw = bol.schaduwVan(los, schuif: stand.schuif);

    _tafel(canvas, stand, camera, bol, schaduw);
    for (final i in volgorde) {
      final v = vormen[i]!, beweegt = t[i] > 0 && t[i] < 1;
      _blad(canvas, i, v, stand, camera, bol, open, beweegt ? null : schaduw, camera.maat);
    }
  }

  void _tafel(Canvas canvas, BoekStand stand, Camera camera, BoekLicht bol, Schaduw schaduw) {
    const nx = 44, ny = 22;
    final bx = breed * 1.5, by = .95, diep = -(t.length + 1) * kDikte * 1.15;
    final plek = Float32List((nx + 1) * (ny + 1) * 2), kleur = Int32List((nx + 1) * (ny + 1));
    final xs = [for (var k = 0; k <= nx; k++) -bx + 2 * bx * k / nx], kolom = BoekLicht.tafelKolommen(xs, stand, breed);
    for (var j = 1; j < ny; j++) {
      final y = -by + 2 * by * j / ny, vast = BoekLicht.tafelRij(y);
      for (var k = 1; k < nx; k++) {
        final donker = BoekLicht.tafel(kolom.dicht[k], kolom.wijd[k], vast.dicht, vast.wijd, schaduw.op(xs[k], y));
        kleur[j * (nx + 1) + k] = (donker * 224).round() << 24 | 0x0a0608;
      }
    }
    camera.vlak(xs, [for (var j = 0; j <= ny; j++) -by + 2 * by * j / ny], diep, plek);
    canvas.drawVertices(
      ui.Vertices.raw(VertexMode.triangles, plek, colors: kleur, indices: _net(nx, ny)),
      BlendMode.dst,
      Paint(),
    );
  }

  static final _netten = <int, Uint16List>{};
  static Uint16List _net(int nx, int ny) => _netten.putIfAbsent(nx * 1000 + ny, () {
    final uit = Uint16List(nx * ny * 6);
    var o = 0;
    for (var j = 0; j < ny; j++) {
      for (var k = 0; k < nx; k++) {
        final a = j * (nx + 1) + k, c = a + nx + 1;
        uit.setAll(o, [a, a + 1, c + 1, a, c + 1, c]);
        o += 6;
      }
    }
    return uit;
  });

  void _blad(
    Canvas canvas,
    int i,
    BladVorm v,
    BoekStand stand,
    Camera camera,
    BoekLicht bol,
    double open,
    Schaduw? schaduw,
    double maat,
  ) {
    final w = v.nx + 1, plek = Float32List(v.aantal * 2);
    camera.schermen(v.plek, stand.schuif, plek);

    // Welke kant van het papier je per vakje ziet. Een blad dat ligt toont er één; een blad dat scheef omgaat allebei tegelijk.
    Uint16List? voor, achter;
    var voorEerst = true;
    final omgekeerd = Uint8List(v.nx * v.ny);
    if (v.ligt) {
      v.om <= 0 ? voor = _net(v.nx, v.ny) : achter = _net(v.nx, v.ny);
      if (v.om > 0) omgekeerd.fillRange(0, omgekeerd.length, 1);
    } else {
      final a6 = Uint16List(v.nx * v.ny * 6), b6 = Uint16List(v.nx * v.ny * 6);
      var na = 0, nb = 0, somVoor = 0, somAchter = 0;
      for (var k = 0; k < v.nx; k++) {
        for (var j = 0; j < v.ny; j++) {
          final a = j * w + k, b = a + 1, c = a + w, d = c + 1;
          final kruis =
              (plek[2 * d] - plek[2 * a]) * (plek[2 * c + 1] - plek[2 * b + 1]) -
              (plek[2 * d + 1] - plek[2 * a + 1]) * (plek[2 * c] - plek[2 * b]);
          final doel = kruis < 0 ? a6 : b6, o = kruis < 0 ? na : nb;
          doel[o] = a;
          doel[o + 1] = b;
          doel[o + 2] = d;
          doel[o + 3] = a;
          doel[o + 4] = d;
          doel[o + 5] = c;
          if (kruis < 0) {
            na += 6;
            somVoor += k;
          } else {
            omgekeerd[j * v.nx + k] = 1;
            nb += 6;
            somAchter += k;
          }
        }
      }
      if (na > 0) voor = Uint16List.sublistView(a6, 0, na);
      if (nb > 0) achter = Uint16List.sublistView(b6, 0, nb);
      // Binnen één blad ligt wat dichter bij de rug zit onder.
      voorEerst = nb == 0 || (na > 0 && somVoor * nb <= somAchter * na);
    }
    // De snijrand: een dun lichtje, dat meteen de kartels van het net wegwerkt. Per kant, zodat de rand van wat onder ligt
    // niet door het papier erboven schijnt.
    void rand(bool isAchter, {required bool boven}) {
      final lijn = Path(), welke = isAchter ? 1 : 0;
      var vorige = -1;
      void stuk(int a, int b) {
        if (a != vorige) lijn.moveTo(plek[2 * a], plek[2 * a + 1]);
        lijn.lineTo(plek[2 * b], plek[2 * b + 1]);
        vorige = b;
      }

      for (var k = 0; k < v.nx; k++) {
        if (omgekeerd[k] == welke) stuk(k, k + 1);
      }
      for (var j = 0; j < v.ny; j++) {
        if (omgekeerd[(j + 1) * v.nx - 1] == welke) stuk(j * w + v.nx, (j + 1) * w + v.nx);
      }
      for (var k = v.nx - 1; k >= 0; k--) {
        if (omgekeerd[(v.ny - 1) * v.nx + k] == welke) stuk(v.ny * w + k + 1, v.ny * w + k);
      }
      final verf = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(.7, maat * .0016)
        ..color = const Color(0x8ce9e4da);
      canvas.drawPath(lijn, verf);
      if (!boven || voor == null || achter == null) return;
      // Waar het papier wegdraait. Alleen de buitenste bocht: wat dichter bij de rug zit, ligt eronder.
      lijn.reset();
      vorige = -1;
      int? bocht;
      for (var j = 0; j < v.ny; j++) {
        var k = v.nx - 1;
        while (k > 0 && omgekeerd[j * v.nx + k] == omgekeerd[j * v.nx + k - 1]) {
          k--;
        }
        if (k == 0) {
          bocht = null;
          continue;
        }
        if (bocht != null && bocht != k) stuk(j * w + bocht, j * w + k);
        stuk(j * w + k, (j + 1) * w + k);
        bocht = k;
      }
      canvas.drawPath(lijn, verf..color = const Color(0x4ce9e4da));
    }

    void kantje(bool isAchter, Uint16List? index, {required bool boven}) {
      if (index == null) return;
      final verf = Verf(v.aantal);
      bol.belicht(v, verf, achter: isAchter, open: open, camera: camera, schuif: stand.schuif, schaduw: schaduw);
      final nr = 2 * i + (isAchter ? 1 : 0), beeld = nr < beelden.length ? beelden[nr] : null;
      final verfje = Paint()..filterQuality = FilterQuality.medium;
      Float32List? opBeeld;
      if (beeld != null) {
        opBeeld = Float32List(v.aantal * 2);
        for (var j = 0, o = 0; j <= v.ny; j++) {
          for (var k = 0; k <= v.nx; k++) {
            final u = k / v.nx;
            opBeeld[o++] = (isAchter ? 1 - u : u) * beeld.width;
            opBeeld[o++] = (1 - j / v.ny) * beeld.height;
          }
        }
        verfje.shader = ui.ImageShader(
          beeld,
          TileMode.clamp,
          TileMode.clamp,
          _recht,
          filterQuality: FilterQuality.medium,
        );
      } else {
        verfje.color = kPapier;
      }
      canvas.drawVertices(
        ui.Vertices.raw(VertexMode.triangles, plek, textureCoordinates: opBeeld, colors: verf.licht, indices: index),
        BlendMode.modulate,
        verfje,
      );
      if (verf.glimt) {
        canvas.drawVertices(
          ui.Vertices.raw(VertexMode.triangles, plek, colors: verf.glans, indices: index),
          BlendMode.dst,
          Paint(),
        );
      }
      rand(isAchter, boven: boven);
    }

    if (voorEerst) {
      kantje(false, voor, boven: false);
      kantje(true, achter, boven: true);
    } else {
      kantje(true, achter, boven: false);
      kantje(false, voor, boven: true);
    }
  }

  static final _recht = Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}
