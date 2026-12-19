/// Op een tv staat de artiest NAAST de tekst, nooit eronder.
///
/// Saber, 19-12-2026, bij de voorbeelden voor de waas op de tv: "die tekst gaat toch niet over de artiesten lopen? Want dat is
/// niet mooi". Tot dan vulde de foto de hele kop, en stond een groep over de hele breedte onder de naam en de feiten.
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/ui/kopfoto.dart';

const _vak = Size(960, 435);

Rect _plek(Size maat, Rect? gezichten, {KopInstelling? i}) => KopFoto.plekVoor(
      vak: _vak,
      maat: maat,
      blik: FotoBlik(
          gezichten == null ? Brandpunt.midden : Brandpunt(gezichten.center.dx, gezichten.center.dy), maat, gezichten),
      instelling: i,
      smal: false,
      bovenRand: 75,
      tv: true,
    );

/// Hoe dekkend de foto is op [x].
double _dekking(Rect plek, double x) {
  if (x <= plek.left || x >= plek.right) return 0;
  final r = kopRanden(plek, _vak, tv: true);
  final u = (x - plek.left) / plek.width;
  if (u <= r.linksVanaf) return 0;
  return r.links <= 0 ? 1 : math.min(1, (u - r.linksVanaf) / r.links);
}

void main() {
  // De vormen van zijn foto's: liggend, breedbeeld, vierkant en staand.
  const maten = [Size(480, 270), Size(480, 200), Size(480, 320), Size(480, 394), Size(480, 480), Size(339, 510), Size(320, 480)];

  test('geen gezicht onder de tekst, hoe de foto ook is', () {
    var n = 0;
    for (final maat in maten) {
      for (var l = 0.0; l < .9; l += .1) {
        for (var r = l + .05; r <= 1.0; r += .1) {
          for (final (boven, hoog) in const [(.05, .1), (.1, .35), (.3, .2), (.1, .7)]) {
            final g = Rect.fromLTRB(l, boven, r, boven + hoog);
            final p = _plek(maat, g);
            final wat = '$maat, gezichten $g, foto $p';
            expect(p.left + g.left * p.width, greaterThanOrEqualTo(_vak.width * kTvArtiestVanaf - .01), reason: wat);
            expect(p.left + g.right * p.width, lessThanOrEqualTo(_vak.width * .98 + .01), reason: wat);
            expect(p.bottom, greaterThanOrEqualTo(_vak.height - .01), reason: 'geen gat onderaan: $wat');
            n++;
          }
        }
      }
    }
    expect(n, greaterThan(1000));
  });

  test('zonder gevonden gezichten, of met alleen kleine, staat bijna de hele foto ernaast', () {
    // Bij Pretenders vond de herkenning er 2 van de 4, bij Backstreet Boys 1 van de 5: de rest stond onder de tekst.
    for (final maat in maten) {
      for (final g in const [null, Rect.fromLTRB(.527, .067, .881, .308), Rect.fromLTRB(.55, .262, .618, .363)]) {
        if (g != null && g.height >= kTvKleinGezicht) continue;
        final p = _plek(maat, g);
        expect(p.left + .08 * p.width, greaterThanOrEqualTo(_vak.width * kTvArtiestVanaf - .01), reason: '$maat, $g, $p');
        expect(p.left + .90 * p.width, lessThanOrEqualTo(_vak.width + .01), reason: '$maat, $g, $p');
      }
    }
  });

  test('een close-up mag wel groot: daar is het ene gezicht de hele artiest', () {
    final p = _plek(const Size(480, 270), const Rect.fromLTRB(.35, .15, .60, .75));
    expect(p.height, closeTo(_vak.height, .01));
  });

  test('onder de letters is er hoogstens een zweem van de foto, ook met een uitsnede die jij zelf maakte', () {
    for (final maat in maten) {
      for (final i in const [
        null,
        KopInstelling(fx: .612, fy: .336), // Backstreet Boys, zoals Saber hem had
        KopInstelling(fx: .68, fy: .195, zoom: .826), // 3 Doors Down
        KopInstelling(fx: .9, fy: .3, zoom: 2.5),
      ]) {
        final p = _plek(maat, const Rect.fromLTRB(.2, .1, .85, .5), i: i);
        expect(_dekking(p, _vak.width * kTvTekstTot), lessThan(.3), reason: '$maat, $i, $p');
        expect(_dekking(p, _vak.width * .41), 0, reason: 'waar de meeste regels eindigen: $maat, $i, $p');
      }
    }
  });

  test('de andere schermen houden hun plaatsing en hun randen', () {
    const vak = Size(1440, 560);
    Rect plek(bool tv) => KopFoto.plekVoor(
        vak: vak, maat: const Size(480, 270), blik: null, instelling: null, smal: false, bovenRand: 64, tv: tv);
    expect(plek(false).width, greaterThanOrEqualTo(vak.width));
    expect(plek(true).width, lessThan(vak.width));
    final p = plek(false);
    final zelf = randenVan(p, vak), kop = kopRanden(p, vak, tv: false);
    expect((kop.links, kop.linksVanaf, kop.rechts, kop.boven, kop.onder), (zelf.links, 0.0, zelf.rechts, zelf.boven, zelf.onder));
  });
}
