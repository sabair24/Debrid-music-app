import 'dart:ui';

import 'package:debridmusic/boekje/licht.dart';
import 'package:debridmusic/boekje/vorm.dart';
import 'package:flutter_test/flutter_test.dart';

/// Licht, glans en schaduw op het papier.
void main() {
  final stand = BoekStand([1, 0]);
  final camera = Camera.voor(const Size(1600, 900), breed: 1, stand: stand);
  BladVorm blad(double t, {double open = 1, double wring = .17}) => BladVorm()..bereken(t, open: open, wring: wring);

  ({List<double> licht, List<double> glans}) meet(
    BladVorm b, {
    bool achter = false,
    double open = 1,
    double zij = 0,
    List<BladVorm> boven = const [],
  }) {
    final l = BoekLicht(zij: zij), k = Verf(b.aantal);
    l.belicht(b, k, achter: achter, open: open, camera: camera, schuif: 0, schaduw: l.schaduwVan(boven));
    return (
      licht: [for (final c in k.licht) (c & 0xff) / 255],
      glans: [for (final c in k.glans) ((c >> 24) & 0xff) / 255],
    );
  }

  int op(int j, int k) => j * 41 + k;

  test('een dichte, vlakke bladzijde is gewoon zichzelf', () {
    final m = meet(blad(0, open: 0), open: 0);
    expect(m.licht[op(5, 20)], greaterThan(.97));
    expect(m.glans[op(5, 20)], lessThan(.03));
  });

  test('de vouw is donkerder dan het midden van de bladzijde', () {
    final m = meet(blad(0));
    expect(m.licht[op(5, 0)], lessThan(m.licht[op(5, 22)] - .2));
  });

  test('een blad dat omgaat werpt schaduw op de bladzijde eronder, niet op de verre kant', () {
    final onder = blad(0), links = blad(1), om = blad(.3);
    final zonder = meet(onder), met = meet(onder, boven: [om]);
    var donkerst = 0.0;
    for (var k = 4; k <= 40; k++) {
      donkerst = [donkerst, zonder.licht[op(3, k)] - met.licht[op(3, k)]].reduce((a, b) => a > b ? a : b);
    }
    expect(donkerst, greaterThan(.2));
    expect(
      meet(links, achter: true, boven: [om]).licht[op(5, 36)],
      closeTo(meet(links, achter: true).licht[op(5, 36)], .02),
    );
  });

  test('een blad dat ligt werpt geen schaduw van betekenis', () {
    for (final t in [0.0, 1.0]) {
      final onder = blad(t), zonder = meet(onder, achter: t == 1), met = meet(onder, achter: t == 1, boven: [blad(t)]);
      for (var k = 6; k <= 40; k++) {
        expect(met.licht[op(5, k)], greaterThan(zonder.licht[op(5, k)] - .16), reason: 't=$t k=$k');
      }
    }
  });

  test('de schaduw is zacht: nergens een harde rand', () {
    final m = meet(blad(0), boven: [blad(.35)]);
    for (var j = 0; j <= 10; j++) {
      for (var k = 5; k < 40; k++) {
        expect((m.licht[op(j, k)] - m.licht[op(j, k + 1)]).abs(), lessThan(.06), reason: 'j=$j k=$k');
      }
    }
  });

  test('de schaduw loopt gelijkmatig uit, opzij en naar boven: geen trapjes', () {
    for (final t in [.2, .4, .6]) {
      final s = BoekLicht().schaduwVan([blad(t)]);
      for (final (naam, op) in [('opzij', (double p) => s.op(p, -.3)), ('naar boven', (double p) => s.op(.25, p))]) {
        final rij = [for (var p = -.3; p <= 1.2; p += .01) op(p)];
        final top = rij.reduce((a, b) => a > b ? a : b);
        expect(top, greaterThan(.4), reason: '$naam t=$t');
        var i = rij.lastIndexWhere((d) => d > .85 * top);
        final eind = rij.lastIndexWhere((d) => d > .15 * top), helling = .7 * top / (eind - i);
        expect(eind - i, greaterThan(8), reason: 'een zachte rand, $naam t=$t');
        for (; i + 6 <= eind; i++) {
          expect(rij[i] - rij[i + 6], greaterThan(6 * helling * .3), reason: '$naam t=$t bij $i van $eind');
        }
      }
    }
  });

  test('wit papier blijft wit genoeg om te lezen in de schaduw', () {
    for (final t in [.1, .3, .5]) {
      final m = meet(blad(0), boven: [blad(t)]);
      for (var k = 8; k <= 40; k++) {
        expect(m.licht[op(4, k)], greaterThan(.55), reason: 't=$t k=$k');
      }
    }
  });

  test('papier glimt als het buigt, en de glans schuift mee als je kantelt', () {
    int felst(double zij) {
      final g = meet(blad(0), zij: zij).glans;
      var beste = 0;
      for (var k = 0; k <= 40; k++) {
        if (g[op(5, k)] > g[op(5, beste)]) beste = k;
      }
      expect(g[op(5, beste)], inInclusiveRange(.06, .6));
      return beste;
    }

    expect(felst(-.8), isNot(felst(.8)));
  });

  test('schaduw op de tafel: naast het boekje wel, ver weg niet', () {
    final l = BoekLicht(), s = l.schaduwVan([blad(.6)]);
    expect(l.opTafel(0, -.53, stand: stand, breed: 1, schaduw: s), greaterThan(.15));
    expect(l.opTafel(1.6, .9, stand: stand, breed: 1, schaduw: s), lessThan(.02));
  });

  test('de schaduw groeit geleidelijk als je een hoek optilt', () {
    final onder = blad(0);
    var vorig = meet(onder).licht[op(2, 34)];
    for (var i = 1; i <= 40; i++) {
      final nu = meet(onder, boven: [blad(i / 80)]).licht[op(2, 34)];
      expect((nu - vorig).abs(), lessThan(.1), reason: 't=${i / 80}');
      vorig = nu;
    }
  });

  test('een blad dat ligt gaat sneller, en ziet er precies hetzelfde uit', () {
    // Een haartje opgetild gaat de lange weg, rij voor rij. Het verschil daartussen mag je niet kunnen zien.
    for (final (stil, bijna) in [(0.0, 1e-7), (1.0, 1 - 1e-7)]) {
      for (final boven in [
        <BladVorm>[],
        [blad(.3)],
      ]) {
        final a = blad(stil), b = blad(bijna);
        expect(a.ligt, isTrue);
        expect(b.ligt, isFalse);
        for (var i = 0; i < a.plek.length; i++) {
          expect(a.plek[i], closeTo(b.plek[i], 1e-5), reason: 'plek $i bij $stil');
          expect(a.richting[i], closeTo(b.richting[i], 1e-3), reason: 'richting $i bij $stil');
        }
        final ma = meet(a, achter: stil == 1, boven: boven), mb = meet(b, achter: stil == 1, boven: boven);
        for (var i = 0; i < ma.licht.length; i++) {
          expect(ma.licht[i], closeTo(mb.licht[i], .009), reason: 'licht $i bij $stil');
          expect(ma.glans[i], closeTo(mb.glans[i], .009), reason: 'glans $i bij $stil');
        }
      }
    }
  });
}
