import 'dart:math' as math;
import 'dart:ui';

import 'package:debridmusic/boekje/vorm.dart';
import 'package:flutter_test/flutter_test.dart';

/// Het papier van het boekje: buigt, maar rekt niet, en springt nooit.
void main() {
  BladVorm blad(double t, {double wring = 0, double open = 1, double breed = 1, double dR = 0, double dL = 0}) =>
      BladVorm(breed: breed)..bereken(t, dR: dR, dL: dL, open: open, wring: wring);

  double lengte(BladVorm b, int j) {
    var som = 0.0;
    for (var k = 1; k <= b.nx; k++) {
      final p = b.punt(j, k), q = b.punt(j, k - 1);
      som += math.sqrt(math.pow(p.x - q.x, 2) + math.pow(p.z - q.z, 2));
    }
    return som;
  }

  test('papier rekt niet: elke rij blijft even lang, hoe ver het blad ook om is', () {
    for (final t in [0.0, .13, .37, .5, .71, 1.0]) {
      final b = blad(t, wring: .2, breed: 1.1);
      for (final j in [0, b.ny ~/ 2, b.ny]) {
        expect(lengte(b, j), closeTo(1.1, 1e-6), reason: 't=$t rij $j');
      }
    }
  });

  test('rust rechts, rust links, en rechtop halverwege', () {
    final r = blad(0), m = blad(.5), l = blad(1);
    expect(r.punt(5, r.nx).x, inInclusiveRange(.9, 1.0));
    expect(l.punt(5, l.nx).x, inInclusiveRange(-1.0, -.9));
    var top = 0.0;
    for (var k = 0; k <= m.nx; k++) {
      top = math.max(top, m.punt(5, k).z);
    }
    expect(top, greaterThan(.6));
  });

  test('de hoek waar je trekt loopt voor', () {
    final b = blad(.4, wring: .2);
    expect(b.punt(0, b.nx).x, lessThan(b.punt(b.ny, b.nx).x - .05));
    final c = blad(.4, wring: -.2);
    expect(c.punt(0, c.nx).x, greaterThan(c.punt(c.ny, c.nx).x + .05));
  });

  test('geen sprongen: een klein stapje verder is een klein stapje van het papier', () {
    var vorig = blad(0, wring: .17);
    for (var i = 1; i <= 200; i++) {
      final nu = blad(i / 200, wring: .17);
      for (var j = 0; j <= nu.ny; j++) {
        for (var k = 0; k <= nu.nx; k++) {
          final p = nu.punt(j, k), q = vorig.punt(j, k);
          expect((p.x - q.x).abs() + (p.z - q.z).abs(), lessThan(.06), reason: 't=${i / 200} j=$j k=$k');
        }
      }
      vorig = nu;
    }
  });

  group('camera', () {
    const schermen = {
      'pc': Size(2400, 1200),
      'tv': Size(960, 460),
      'ipad staand': Size(820, 1050),
      'gsm liggend': Size(850, 300),
      'smal venster': Size(500, 420),
    };
    for (final MapEntry(key: naam, value: maat) in schermen.entries) {
      test('$naam: het open boekje past en vult het beeld', () {
        final s = BoekStand([1, 1, 0, 0]);
        final c = Camera.voor(maat, breed: 1, stand: s);
        final l = c.scherm(-1, 0, 0), r = c.scherm(1, 0, 0), b = c.scherm(0, .5, 0), o = c.scherm(0, -.5, 0);
        expect(l.dx, greaterThanOrEqualTo(0));
        expect(r.dx, lessThanOrEqualTo(maat.width));
        expect(b.dy, greaterThanOrEqualTo(0));
        expect(o.dy, lessThanOrEqualTo(maat.height));
        expect((l.dx + r.dx) / 2, closeTo(maat.width / 2, 1));
        final vul = math.max((r.dx - l.dx) / maat.width, (o.dy - b.dy) / maat.height);
        expect(vul, greaterThan(.72));
      });
    }

    test('gsm rechtop: één bladzijde vult de breedte, links of rechts', () {
      const maat = Size(390, 600);
      final s = BoekStand([1, 0]);
      for (final kant in [1.0, -1.0]) {
        final c = Camera.voor(maat, breed: 1, stand: s, kant: kant);
        final a = c.scherm(0, 0, 0).dx, b = c.scherm(kant, 0, 0).dx;
        expect((a - b).abs(), inInclusiveRange(390 * .88, 390));
        expect((a + b) / 2, closeTo(195, 2));
      }
    });

    test('dicht boekje staat in het midden, voor- en achterkant', () {
      const maat = Size(900, 700);
      final voor = BoekStand([0, 0]), achter = BoekStand([1, 1]);
      final a = Camera.voor(maat, breed: 1, stand: voor), b = Camera.voor(maat, breed: 1, stand: achter);
      expect((a.scherm(voor.schuif, 0, 0).dx + a.scherm(voor.schuif + 1, 0, 0).dx) / 2, closeTo(450, 1));
      expect((b.scherm(achter.schuif, 0, 0).dx + b.scherm(achter.schuif - 1, 0, 0).dx) / 2, closeTo(450, 1));
    });
  });

  test('één blad: open halverwege, dicht aan beide kanten', () {
    expect(BoekStand([0]).open, 0);
    expect(BoekStand([1]).open, 0);
    expect(BoekStand([.5]).open, greaterThan(.2));
  });

  test('hoeveel bladen er op een blad liggen', () {
    final s = BoekStand([1, .5, 0, 0]);
    expect(s.opRechts(3), closeTo(1.5, 1e-9));
    expect(s.opLinks(0), closeTo(.5, 1e-9));
  });
}
