import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:debridmusic/boekje/schilder.dart';
import 'package:debridmusic/boekje/vorm.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wat er echt op het scherm komt, afgelezen in beeldpunten.
void main() {
  const maat = ui.Size(1000, 560);

  Future<ui.Image> effen(ui.Color links, [ui.Color? rechts]) {
    final r = ui.PictureRecorder(), c = ui.Canvas(r);
    c.drawRect(const ui.Rect.fromLTWH(0, 0, 64, 64), ui.Paint()..color = links);
    if (rechts != null) c.drawRect(const ui.Rect.fromLTWH(32, 0, 32, 64), ui.Paint()..color = rechts);
    return r.endRecording().toImage(64, 64);
  }

  const rood = ui.Color(0xffd02020),
      groen = ui.Color(0xff20c020),
      blauw = ui.Color(0xff2040d0),
      geel = ui.Color(0xffd0c020);

  late List<ui.Image?> bladen;
  setUpAll(() async => bladen = [await effen(rood), await effen(groen), await effen(blauw), await effen(geel)]);

  Future<({int r, int g, int b, int a}) Function(double, double)> teken(
    List<double> t, {
    List<ui.Image?>? met,
    double? kant,
  }) async {
    final r = ui.PictureRecorder(), c = ui.Canvas(r);
    BoekSchilder(t: t, beelden: met ?? bladen, wring: 0, kant: kant).paint(c, maat);
    final beeld = await r.endRecording().toImage(maat.width.toInt(), maat.height.toInt());
    final ByteData d = (await beeld.toByteData())!;
    return (double x, double y) {
      final o = 4 * (y.toInt() * maat.width.toInt() + x.toInt());
      return (r: d.getUint8(o), g: d.getUint8(o + 1), b: d.getUint8(o + 2), a: d.getUint8(o + 3));
    };
  }

  String kleur(({int r, int g, int b, int a}) p) {
    if (p.a < 200) return 'tafel';
    if (p.r > 1.6 * p.b && p.g > 1.6 * p.b) return 'geel';
    if (p.r > p.g && p.r > p.b) return p.r - p.g < 26 && p.r - p.b < 40 ? 'papier' : 'rood';
    if (p.g > p.r && p.g > p.b) return 'groen';
    return p.b - p.r < 26 ? 'papier' : 'blauw';
  }

  test('dicht: alleen de voorkant, in het midden', () async {
    final p = await teken([0, 0]);
    expect(kleur(p(500, 280)), 'rood');
    expect(kleur(p(60, 280)), 'tafel');
  });

  test('open: links de achterkant van het eerste blad, rechts de voorkant van het tweede', () async {
    final p = await teken([1, 0]);
    expect(kleur(p(300, 280)), 'groen');
    expect(kleur(p(700, 280)), 'blauw');
  });

  test('achterkant: alleen het laatste vel, in het midden', () async {
    final p = await teken([1, 1]);
    expect(kleur(p(500, 280)), 'geel');
    expect(kleur(p(940, 280)), 'tafel');
  });

  test('onderweg: het blad dat omgaat ligt boven, en eronder komt de volgende bladzijde', () async {
    final begin = await teken([1, .22]), eind = await teken([1, .8]);
    expect(kleur(begin(560, 280)), 'blauw');
    expect(kleur(eind(420, 280)), 'geel');
    final eerste = await teken([.25, 0]);
    expect(kleur(eerste(700, 280)), 'blauw');
  });

  test('een bladzijde staat niet in spiegelbeeld, ook de achterkant niet', () async {
    final half = await effen(rood, blauw);
    final p = await teken([1, 0], met: [half, half, half, half]);
    expect(kleur(p(170, 280)), 'rood');
    expect(kleur(p(420, 280)), 'blauw');
    expect(kleur(p(600, 280)), 'rood');
    expect(kleur(p(840, 280)), 'blauw');
  });

  test('nog geen beeld: papier, geen fout', () async {
    final p = await teken([1, .4], met: [null, null, null, null]);
    expect(kleur(p(250, 280)), 'papier');
    final een = await teken([0], met: [null, null]);
    expect(kleur(een(500, 280)), 'papier');
  });

  test('één bladzijde groot: de andere valt buiten beeld', () async {
    const staand = ui.Size(390, 560);
    final r = ui.PictureRecorder(), c = ui.Canvas(r);
    BoekSchilder(t: const [1, 0], beelden: bladen, wring: 0, kant: 1).paint(c, staand);
    final d = (await (await r.endRecording().toImage(390, 560)).toByteData())!;
    for (final x in [40, 195, 350]) {
      final o = 4 * (280 * 390 + x);
      expect(d.getUint8(o + 2), greaterThan(d.getUint8(o)), reason: 'x=$x hoort blauw te zijn');
    }
  });

  test('tekent opnieuw als er iets verandert, en anders niet', () {
    BoekSchilder s(List<double> t, {double zij = 0, int versie = 0}) =>
        BoekSchilder(t: t, beelden: bladen, wring: 0, zij: zij, versie: versie);
    expect(s([1, 0]).shouldRepaint(s([1, 0])), isFalse);
    expect(s([1, 0]).shouldRepaint(s([1, .1])), isTrue);
    expect(s([1, 0]).shouldRepaint(s([1, 0], zij: .2)), isTrue);
    expect(s([1, 0]).shouldRepaint(s([1, 0], versie: 1)), isTrue);
  });

  test('zichtbareBladen: niet meer dan nodig, ook in een dik boekje', () {
    final t = [for (var i = 0; i < 30; i++) i < 14 ? 1.0 : (i == 14 ? .5 : 0.0)];
    final z = zichtbareBladen(BoekStand(t));
    expect(z.length, lessThanOrEqualTo(9));
    expect(z, containsAll([13, 14, 15]));
    expect(z.last, 14);
  });

  group('waar het blad omkrult', () {
    // Donker papier aan twee kanten: elke lichte lijn valt op.
    Future<({int lichtst, bool dekkend})> langs(double t, List<ui.Offset> punten) async {
      final donker = await effen(const ui.Color(0xff102040));
      final r = ui.PictureRecorder(), c = ui.Canvas(r);
      BoekSchilder(
        t: [1, t, 0],
        beelden: List.filled(6, donker),
        wring: .22,
        kant: 1,
      ).paint(c, const ui.Size(780, 1400));
      final d = (await (await r.endRecording().toImage(780, 1400)).toByteData())!;
      var lichtst = 0, dekkend = true;
      for (final p in punten) {
        final o = 4 * (p.dy.toInt() * 780 + p.dx.toInt());
        if (d.getUint8(o) > lichtst) lichtst = d.getUint8(o);
        if (d.getUint8(o + 3) < 250) dekkend = false;
      }
      return (lichtst: lichtst, dekkend: dekkend);
    }

    test('schijnt de rand van de onderkant niet door de bovenkant heen', () async {
      final m = await langs(.48, [for (var y = 215.0; y < 330; y++) ui.Offset(94, y)]);
      expect(m.dekkend, isTrue, reason: 'we kijken op het papier');
      expect(m.lichtst, lessThan(40));
      final onder = await langs(.3, [for (var y = 1060.0; y < 1112; y++) ui.Offset(103, y)]);
      expect(onder.dekkend, isTrue);
      expect(onder.lichtst, lessThan(40));
    });

    test('blijft een bocht die eronder zit onzichtbaar', () async {
      final m = await langs(.36, [for (var x = 10.0; x < 30; x++) ui.Offset(x, 1030)]);
      expect(m.dekkend, isTrue);
      expect(m.lichtst, lessThan(40));
    });
  });
}
