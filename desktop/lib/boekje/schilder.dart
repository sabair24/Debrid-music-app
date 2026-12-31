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
    if (oud.wring != wring || oud.zij != zij || oud.kant != kant || oud.versie != versie || oud.breed != breed)
      return true;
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
    final los = <BladVorm>[];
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
        ny: beweegt ? (licht ? 6 : 10) : (bovenop ? 10 : 1),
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
    for (var j = 0; j <= ny; j++) {
      final y = -by + 2 * by * j / ny, rij = schaduw.leeg ? const <List<double>>[] : schaduw.rij(y);
      for (var k = 0; k <= nx; k++) {
        final x = -bx + 2 * bx * k / nx, i = j * (nx + 1) + k, p = camera.scherm(x, y, diep);
        plek[2 * i] = p.dx;
        plek[2 * i + 1] = p.dy;
        final rand = j == 0 || j == ny || k == 0 || k == nx;
        kleur[i] = rand ? 0 : (bol.opTafel(x, y, stand: stand, breed: breed, rij: rij) * 224).round() << 24 | 0x0a0608;
      }
    }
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

    // Welke kant van het papier je per vakje ziet. Een blad dat scheef omgaat toont ze allebei tegelijk.
    final voor = <int>[], achter = <int>[];
    var somVoor = 0, somAchter = 0;
    for (var k = 0; k < v.nx; k++) {
      for (var j = 0; j < v.ny; j++) {
        final a = j * w + k, b = a + 1, c = a + w, d = c + 1;
        final kruis =
            (plek[2 * d] - plek[2 * a]) * (plek[2 * c + 1] - plek[2 * b + 1]) -
            (plek[2 * d + 1] - plek[2 * a + 1]) * (plek[2 * c] - plek[2 * b]);
        if (kruis < 0) {
          voor.addAll([a, b, d, a, d, c]);
          somVoor += k;
        } else {
          achter.addAll([a, b, d, a, d, c]);
          somAchter += k;
        }
      }
    }
    void kantje(bool isAchter, List<int> vakjes) {
      if (vakjes.isEmpty) return;
      final verf = Verf(v.aantal), index = Uint16List.fromList(vakjes);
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
    }

    // Binnen één blad ligt wat dichter bij de rug zit onder.
    final voorEerst = achter.isEmpty || (voor.isNotEmpty && somVoor * achter.length <= somAchter * voor.length);
    if (voorEerst) {
      kantje(false, voor);
      kantje(true, achter);
    } else {
      kantje(true, achter);
      kantje(false, voor);
    }

    // De snijrand: een dun lichtje, dat meteen de kartels van het net wegwerkt.
    final rand = Path();
    void naar(int p) => rand.lineTo(plek[2 * p], plek[2 * p + 1]);
    rand.moveTo(plek[0], plek[1]);
    for (var k = 1; k <= v.nx; k++) {
      naar(k);
    }
    for (var j = 1; j <= v.ny; j++) {
      naar(j * w + v.nx);
    }
    for (var k = v.nx - 1; k >= 0; k--) {
      naar(v.ny * w + k);
    }
    canvas.drawPath(
      rand,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(.7, maat * .0016)
        ..color = const Color(0x8ce9e4da),
    );
  }

  static final _recht = Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}
