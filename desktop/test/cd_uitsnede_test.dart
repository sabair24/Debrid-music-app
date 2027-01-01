import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/cd_uitsnede.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

typedef Kleur = (int, int, int);
const wit = (252, 252, 252), zwart = (8, 8, 8), oranje = (222, 128, 48), grijs = (172, 182, 190), blauw = (30, 60, 170);

/// Het randje plastic dat elke cd krijgt, en waar de druk daarvoor ophoudt: zoals bij TheAudioDB.
const plastic = (168, 169, 171), drukTot = .978;

/// Een foto van een cd, zacht aan de randen. Maten in beeldpunten; [naafX]/[naafY] schuift alleen het gat.
Uint8List foto({
  int w = 600,
  int h = 600,
  double mx = 300,
  double my = 300,
  double straal = 285,
  Kleur grond = wit,
  Kleur cd = blauw,
  Kleur? gat,
  Kleur? naaf,
  double naafMaat = .17,
  double naafX = 0,
  double naafY = 0,
  void Function(img.Image)? erop,
}) {
  final im = img.Image(width: w, height: h);
  void schijf(double x, double y, double r, Kleur k) {
    for (var j = math.max(0, (y - r - 2).floor()); j < math.min(h, y + r + 2); j++) {
      for (var i = math.max(0, (x - r - 2).floor()); i < math.min(w, x + r + 2); i++) {
        final deel = (r + .5 - math.sqrt(math.pow(i - x, 2) + math.pow(j - y, 2))).clamp(0.0, 1.0);
        if (deel <= 0) continue;
        final p = im.getPixel(i, j);
        int m(num oud, int nieuw) => (oud + (nieuw - oud) * deel).round();
        im.setPixelRgb(i, j, m(p.r, k.$1), m(p.g, k.$2), m(p.b, k.$3));
      }
    }
  }

  img.fill(im, color: img.ColorRgb8(grond.$1, grond.$2, grond.$3));
  schijf(mx, my, straal, cd);
  // Wat opdruk, zodat het geen egaal vlak is.
  for (var n = 0; n < 9; n++) {
    img.fillRect(im,
        x1: (mx - straal * .45).round(),
        y1: (my + straal * (.3 + n * .05)).round(),
        x2: (mx + straal * (.1 + (n % 3) * .12)).round(),
        y2: (my + straal * (.3 + n * .05) + 4).round(),
        color: img.ColorRgb8(235, 225, 90));
  }
  schijf(mx + naafX, my + naafY, straal * naafMaat, naaf ?? (210, 210, 214));
  schijf(mx + naafX, my + naafY, straal * .125, gat ?? grond);
  erop?.call(im);
  return img.encodeJpg(im, quality: 92);
}

/// Wat het oog ziet: het midden van het beeld, rond, met een gat van 15 op 120 (`_DiscClipper` in main.dart).
List<(double, Kleur)> zichtbaar(Uint8List b) {
  final im = img.decodeImage(b)!;
  final m = math.min(im.width, im.height) / 2;
  return [
    for (var r = .13; r < .995; r += .01)
      for (var a = 0; a < 90; a++)
        () {
          final p = im.getPixel((im.width / 2 - .5 + r * m * math.cos(a * math.pi / 45)).round().clamp(0, im.width - 1),
              (im.height / 2 - .5 + r * m * math.sin(a * math.pi / 45)).round().clamp(0, im.height - 1));
          return (r, (p.r.toInt(), p.g.toInt(), p.b.toInt()));
        }(),
  ];
}

double deel(Uint8List b, Kleur k, {double van = 0, double tot = 1, int speling = 40}) {
  final z = [for (final p in zichtbaar(b)) if (p.$1 >= van && p.$1 <= tot) p.$2];
  return z
          .where((p) =>
              (p.$1 - k.$1).abs() < speling && (p.$2 - k.$2).abs() < speling && (p.$3 - k.$3).abs() < speling)
          .length /
      z.length;
}

void main() {
  test('DE KERN (Gipsy Kings): een cd in een oranje doosje wordt alleen de cd, zonder oranje rand of ring', () {
    final b = foto(w: 595, h: 600, mx: 290, my: 294, straal: 280, grond: oranje, cd: grijs, gat: oranje, naaf: oranje);
    expect(deel(b, oranje), greaterThan(.03), reason: 'zo stond hij er');
    final n = rechteCd(b)!;
    expect(deel(n, oranje), 0);
    expect(deel(n, grijs, van: .9), greaterThan(.98), reason: 'tot aan de rand de cd');
    expect(deel(n, grijs, tot: .2), greaterThan(.98), reason: 'tot aan het gat de cd');
    final hoek = img.decodeImage(n)!.getPixel(3, 3);
    expect(hoek.b, greaterThan(hoek.r), reason: 'voorbij de rand de kleur van de cd, voor het zachte randje van het scherm');
  });

  // Zijn eigen foto, op de echte pc bekeken: de cd was recht, maar door het plastic buiten de druk scheen de tafel.
  group('de doorzichtige rand buiten de druk', () {
    Uint8List metRand({Kleur grond = oranje, Kleur cd = grijs, Kleur erdoor = (196, 122, 70), Kleur anders = (150, 152, 150),
            double druk = .96, double deel = .5, void Function(img.Pixel p, double d, double hoek)? ook}) =>
        foto(
            mx: 292,
            my: 296,
            straal: 282,
            grond: grond,
            cd: cd,
            gat: grond,
            naaf: grond,
            erop: (im) {
              for (final p in im) {
                final x = p.x - 292, y = p.y - 296, d = math.sqrt(x * x + y * y) / 282;
                final hoek = (math.atan2(y, x) / (2 * math.pi) + 1) % 1;
                ook?.call(p, d, hoek);
                if (d <= druk || d >= .998) continue;
                final k = hoek < deel ? erdoor : anders;
                p.setRgb(k.$1, k.$2, k.$3);
              }
            });

    test('DE KERN: schijnt er een gekleurde tafel doorheen, dan houdt de cd op waar de druk ophoudt', () {
      for (final aan in [.5, .2, 1.0]) {
        final n = rechteCd(metRand(deel: aan))!;
        expect(deel(n, (196, 122, 70), speling: 45), 0, reason: 'over $aan van de rand');
        expect(deel(n, grijs, van: .93), greaterThan(.98));
      }
    });

    test('een grijze of zwarte tafel: ook dan houdt de cd op waar de druk ophoudt', () {
      final n = img.decodeImage(rechteCd(metRand(grond: zwart, erdoor: (60, 60, 62)))!)!;
      expect(n.width * drukTot, closeTo(.96 * 564, 7));
    });

    test('ook als de kleur van de tafel in de druk zit', () {
      final n = img.decodeImage(rechteCd(metRand(cd: (205, 140, 80)))!)!;
      expect(n.width * drukTot, closeTo(.96 * 564, 7));
    });

    test('ook als hij er maar deels in zit', () {
      final n = img.decodeImage(rechteCd(metRand(ook: (p, d, hoek) {
        if (d > .7 && d <= .96 && hoek > .6 && hoek < .9) p.setRgb(205, 130, 70);
      }))!)!;
      expect(n.width * drukTot, closeTo(.96 * 564, 7));
    });

    test('een zilveren randje op een oranje tafel: daar komt het gewone randje', () {
      final n = img.decodeImage(rechteCd(metRand(cd: (60, 70, 90), erdoor: (196, 190, 184), anders: (196, 190, 184)))!)!;
      expect(n.width * drukTot, closeTo(.96 * 564, 7));
    });

    test('op roomkleurig papier is een oranje rand van de druk', () {
      final n = img.decodeImage(rechteCd(metRand(grond: (250, 242, 232), deel: 1))!)!;
      expect(n.width * drukTot, closeTo(564, 8));
    });

    test('een lijntje in de druk vlak binnen de rand gaat niet mee weg', () {
      final n = img.decodeImage(rechteCd(metRand(druk: .972, ook: (p, d, hoek) {
        if (d > .938 && d < .948) p.setRgb(20, 20, 24);
      }))!)!;
      expect(n.width * drukTot, closeTo(.972 * 564, 7));
    });

    test('een brede band hoort bij de druk', () {
      final n = img.decodeImage(rechteCd(metRand(druk: .9, deel: 1))!)!;
      expect(n.width * drukTot, closeTo(564, 8));
    });
  });

  // Saber, 01-01-2027: bij Jesse McCartney zat er rechtsonder een bruine rand, en linksboven niets. De druk van een cd loopt nooit
  // tot op de rand, dus er hoort een randje plastic omheen. Overal even breed en egaal: "de cd afbeeldingen van de audioDB zijn
  // altijd perfect afgelijnd".
  group('het randje plastic om de druk', () {
    const bruin = (104, 74, 52), nacht = (14, 14, 16), rood = (205, 40, 45), creme = (222, 222, 214);

    /// De druk ligt om het gat, de scanner zag het plastic aan één kant. Maten in delen van de buitenrand.
    Uint8List scan({
      double druk = .965,
      double scheef = .022,
      Kleur cd = creme,
      Kleur grond = nacht,
      double mx = 300,
      double my = 300,
      double straal = 276,
      void Function(img.Pixel p, double d, double hoek)? ook,
    }) =>
        foto(
            mx: mx,
            my: my,
            straal: straal,
            grond: grond,
            cd: cd,
            naafX: -scheef * straal,
            naafY: -scheef * straal,
            erop: (im) {
              for (final p in im) {
                final d = math.sqrt(math.pow(p.x - mx, 2) + math.pow(p.y - my, 2)) / straal;
                final x = p.x - mx + scheef * straal, y = p.y - my + scheef * straal, r = math.sqrt(x * x + y * y) / straal;
                final hoek = (math.atan2(y, x) / (2 * math.pi) + 1) % 1;
                if (d < 1.002 && r > druk) {
                  p.setRgb(bruin.$1, bruin.$2, bruin.$3);
                }
                if (d < 1.002) ook?.call(p, r, hoek);
              }
            });

    /// Waar de druk ophoudt, per richting, in delen van het rondje.
    List<double> drukrand(Uint8List b, bool Function(Kleur k) druk) {
      final im = img.decodeImage(b)!, m = im.width / 2;
      return [
        for (var a = 0; a < 72; a++)
          () {
            for (var r = .998; r > .8; r -= .002) {
              final p = im.getPixel((m - .5 + r * m * math.cos(a * math.pi / 36)).round().clamp(0, im.width - 1),
                  (m - .5 + r * m * math.sin(a * math.pi / 36)).round().clamp(0, im.height - 1));
              if (druk((p.r.toInt(), p.g.toInt(), p.b.toInt()))) return r;
            }
            return .8;
          }(),
      ]..sort();
    }

    bool licht(Kleur k) => k.$1 > 180 && k.$2 > 180;
    (Uint8List, img.Image)? open;
    Kleur op(Uint8List b, double r, double hoek) {
      if (!identical(open?.$1, b)) open = (b, img.decodeImage(b)!);
      final im = open!.$2, m = im.width / 2, a = hoek * 2 * math.pi;
      final p = im.getPixel((m - .5 + r * m * math.cos(a)).round(), (m - .5 + r * m * math.sin(a)).round());
      return (p.r.toInt(), p.g.toInt(), p.b.toInt());
    }

    test('DE KERN (Jesse McCartney): overal even breed, en de druk blijft heel', () {
      final n = rechteCd(scan())!, r = drukrand(n, licht);
      expect(r.last - r.first, lessThan(.01), reason: 'eerst .00 aan de ene kant en .065 aan de andere');
      expect(r[36], closeTo(drukTot, .005));
      expect(deel(n, plastic, van: .985, speling: 20), 1, reason: 'overal hetzelfde grijs');
      expect(deel(n, bruin, van: .5, speling: 30), 0, reason: 'niets van het plastic op de scan');
      expect(deel(n, nacht, van: .5), 0, reason: 'niets van de tafel');
    });

    test('het gat blijft in het midden', () {
      final n = rechteCd(scan())!, naaf = img.decodeImage(n)!;
      final m = naaf.width / 2, maten = <double>[];
      for (var a = 0; a < 24; a++) {
        for (var r = .25; r > .1; r -= .002) {
          final h = a * math.pi / 12;
          final p = naaf.getPixel((m - .5 + r * m * math.cos(h)).round(), (m - .5 + r * m * math.sin(h)).round());
          if (p.b.toInt() <= p.g.toInt() + 1) continue;
          maten.add(r);
          break;
        }
      }
      maten.sort();
      expect(maten, hasLength(24));
      expect(maten.last - maten.first, lessThan(.012));
    });

    test('ook als er op de foto geen plastic te zien is, zoals op een wit deksel', () {
      final n = rechteCd(foto(straal: 270, mx: 310, my: 290))!, r = drukrand(n, (k) => k.$3 > 150 && k.$1 < 90);
      expect(r.first, closeTo(drukTot, .005));
      expect(r.last, closeTo(drukTot, .005));
      expect(deel(n, plastic, van: .985, speling: 20), 1);
    });

    test('voorbij het rondje ook: daar mengt het scherm zijn zachte randje mee', () {
      final im = img.decodeImage(rechteCd(scan())!)!, p = im.getPixel(4, 4);
      expect((p.r - plastic.$1).abs() + (p.g - plastic.$2).abs() + (p.b - plastic.$3).abs(), lessThan(12));
    });

    test('letters vlak binnen de rand blijven heel', () {
      bool letter(double h) => (h * 180).floor().isEven;
      final n = rechteCd(scan(ook: (p, r, h) {
        if (r > .925 && r < .95 && letter(h)) p.setRgb(20, 20, 20);
      }))!;
      for (final r in [.928, .937, .946]) {
        final z = [for (var i = 0; i < 180; i++) op(n, r / (.965 * .996) * drukTot, (i + .5) / 180)];
        expect(z.where((k) => k.$1 < 110).length, inInclusiveRange(80, 100), reason: 'op $r');
      }
    });

    test('letters buiten een ring: dan is die ring van de druk', () {
      final n = rechteCd(scan(druk: .985, scheef: .004, ook: (p, r, h) {
            if (r > .953 && r < .958) p.setRgb(20, 20, 20);
            if (r > .962 && r < .978 && (h * 150).floor().isEven) p.setRgb(20, 20, 20);
          })) ??
          scan();
      final z = [for (var i = 0; i < 150; i++) op(n, .968, (i + .5) / 150)];
      expect(z.where((k) => k.$1 < 110).length, greaterThan(50), reason: 'de letters staan er nog');
      expect(z.where(licht).length, greaterThan(50), reason: 'en er zit druk tussen');
    });

    test('een ring in kleur hoort bij de druk (Motown, Polydor)', () {
      final n = rechteCd(scan(druk: .975, scheef: .014, ook: (p, r, h) {
        if (r > .952 && r <= .975) p.setRgb(rood.$1, rood.$2, rood.$3);
      }))!;
      for (var i = 0; i < 90; i++) {
        final k = op(n, .97, i / 90), binnen = op(n, .945, i / 90);
        expect(k.$1 - k.$2, greaterThan(100), reason: 'de ring op $i');
        expect(licht(binnen), isTrue, reason: 'en hij is overal even breed: $i');
      }
    });

    test('ook een fletse ring, met plastic eromheen (Simple Minds)', () {
      const flets = (108, 134, 166);
      final n = rechteCd(scan(druk: .978, scheef: .004, ook: (p, r, h) {
        if (r > .958 && r <= .978) p.setRgb(flets.$1, flets.$2, flets.$3);
        if (r > .978) p.setRgb(182, 182, 184);
      }))!;
      for (var i = 0; i < 90; i++) {
        final k = op(n, .9745, i / 90);
        expect(k.$3 - k.$1, greaterThan(35), reason: 'de ring op $i');
      }
    });

    test('een dunne rode ring om een zwarte cd blijft rondom staan (Daft Punk)', () {
      for (final breed in [.018, .025]) {
        final n = rechteCd(scan(druk: .964 + breed, scheef: .006, cd: (30, 28, 30), ook: (p, r, h) {
          if (r > .964 && r <= .964 + breed) p.setRgb(rood.$1, rood.$2, rood.$3);
          if (r > .964 + breed) p.setRgb(226, 226, 228);
        }))!;
        for (var i = 0; i < 90; i++) {
          final k = op(n, drukTot - breed / 2, i / 90);
          expect(k.$1 - k.$2, greaterThan(80), reason: '$breed breed, op $i');
        }
      }
    });

    test('een cd in één kleur is geen ring, ook niet als het plastic er deels op lijkt', () {
      final n = rechteCd(scan(cd: rood, ook: (p, r, h) {
        if (r > .952 && r < .956) p.setRgb(150, 26, 32);
        if (r > .965 && h > .2 && h < .45) p.setRgb(168, 66, 72);
      }))!;
      expect(deel(n, bruin, van: .9, speling: 30), 0);
      expect(deel(n, (168, 66, 72), van: .9, speling: 24), lessThan(.01));
    });

    test('een haarlijntje om de druk is de schaduw van de rand, en gaat weg', () {
      const lijn = (30, 80, 96);
      final n = rechteCd(scan(druk: .970, scheef: .004, ook: (p, r, h) {
        if (r > .970 && r <= .979) p.setRgb(lijn.$1, lijn.$2, lijn.$3);
        if (r > .979) p.setRgb(150, 150, 152);
      }))!;
      expect(deel(n, lijn, van: .93, speling: 90), 0);
      expect(drukrand(n, licht).first, closeTo(drukTot, .006));
    });

    test('dieper dan een twintigste van de straal is altijd druk', () {
      const band = (92, 92, 94);
      final n = rechteCd(scan(druk: .93, scheef: .004, ook: (p, r, h) {
        if (r > .93) p.setRgb(band.$1, band.$2, band.$3);
      }))!;
      expect(deel(n, band, van: .945, tot: .965), greaterThan(.9), reason: 'die brede grijze band is van de cd');
    });

    test('een boog in de druk, niet helemaal rond, is geen rand', () {
      final n = rechteCd(scan(druk: .985, scheef: .004, ook: (p, r, h) {
        if (r > .957 && r <= .985 && h < .72) p.setRgb(60, 60, 64);
      }))!;
      expect(op(n, .965, .3).$1, lessThan(110));
      expect(op(n, .965, .85).$1, greaterThan(180));
    });

    test('een lijntje in de druk, met dezelfde kleur aan allebei de kanten, is geen rand', () {
      final n = rechteCd(scan(druk: .985, scheef: .004, ook: (p, r, h) {
        if (r > .957 && r <= .964) p.setRgb(60, 60, 64);
      }))!;
      expect([for (var r = .945; r < .962; r += .002) op(n, r, .3).$1].reduce(math.min), lessThan(120));
      expect(drukrand(n, licht).first, closeTo(drukTot, .006));
    });

    test('een zachte overgang in de druk ook niet', () {
      final n = rechteCd(scan(druk: .985, scheef: .004, ook: (p, r, h) {
        if (r > .958 && r <= .985) p.setRgb(201, 201, 193);
      }))!;
      expect([for (var i = 0; i < 90; i++) op(n, .968, i / 90).$1].every((v) => v > 190 && v < 212), isTrue);
    });

    test('ontbreekt er een stukje aan de rand, op een schuine foto (Gipsy Kings), dan ook geen boogje plastic', () {
      final n = rechteCd(scan(ook: (p, r, h) {
        if (r > .965 && h > .30 && h < .39) p.setRgb(creme.$1, creme.$2, creme.$3);
        // En hier is ook de buitenkant van de cd niet te zien.
        if (r > .965 && h > .08 && h < .17) p.setRgb(nacht.$1, nacht.$2, nacht.$3);
      }))!;
      expect(deel(n, bruin, van: .9, speling: 40), 0);
      expect([for (var i = 0; i < 90; i++) if (i < 26 || i > 36) op(n, .965, i / 90)].every(licht), isTrue);
    });

    test('en past de druk aan één kant niet op de ring, dan blijft daar geen streepje plastic staan (Gipsy Kings)', () {
      final n = rechteCd(scan(ook: (p, r, h) {
        if (r > .965 && h > .30 && h < .39) p.setRgb(creme.$1, creme.$2, creme.$3);
        if (r > .965 && h > .08 && h < .17) p.setRgb(nacht.$1, nacht.$2, nacht.$3);
        final deuk = h > .62 && h < .74 ? .017 * math.sin((h - .62) / .12 * math.pi) : 0;
        if (deuk > 0 && r > .965 - deuk) p.setRgb(bruin.$1, bruin.$2, bruin.$3);
      }))!;
      for (var i = 54; i < 72; i++) {
        expect(op(n, .973, i / 90).$1, greaterThan(150), reason: 'op $i');
      }
    });

    test('een plaatje in de druk dat tot aan de rand loopt, trekt de ring niet naar binnen', () {
      final n = rechteCd(scan(ook: (p, r, h) {
        if (r > .965 && h > .30 && h < .39) p.setRgb(creme.$1, creme.$2, creme.$3);
        if (r > .965 && h > .08 && h < .17) p.setRgb(nacht.$1, nacht.$2, nacht.$3);
        if (r > .5 && r < .965 && h > .6 && h < .66) p.setRgb(60, 90, 160);
        if (r > .935 && r < .945) p.setRgb(blauw.$1, blauw.$2, blauw.$3);
      }))!;
      for (final h in [.2, .5, .75, .9]) {
        final streep = [for (var q = .93; q < .97; q += .002) op(n, q, h)].where((k) => k.$3 > k.$1 + 20);
        expect(streep, isNotEmpty, reason: 'op $h');
      }
    });

    test('en trekt een schaduw de ring daar naar buiten, dan telt de druk zelf', () {
      final n = rechteCd(scan(scheef: .016, ook: (p, r, h) {
        if (r > .965 && h > .30 && h < .39) p.setRgb(creme.$1, creme.$2, creme.$3);
        if (r > .965 && h > .08 && h < .17) p.setRgb(nacht.$1, nacht.$2, nacht.$3);
        if (r > .965 && r < .983 && (h > .9 || h < .08)) p.setRgb(168, 164, 158);
        if (r > .983 && (h > .9 || h < .08)) p.setRgb(nacht.$1, nacht.$2, nacht.$3);
      }))!;
      expect(deel(n, (168, 164, 158), van: .93, tot: .975, speling: 24), 0);
    });

    test('kleine letters tot vlak tegen de rand worden niet doorgesneden (Roch Voisine)', () {
      final n = rechteCd(scan(druk: .978, scheef: .006, ook: (p, r, h) {
        if (r > .955 && r < .974 && (h * 360) % 2 < 1) p.setRgb(40, 40, 44);
        if (r > .978) p.setRgb(120, 118, 112);
      }))!;
      for (final q in [.962, .968, .973]) {
        final rond = [for (var i = 0; i < 360; i++) op(n, q, (i + .5) / 360).$1];
        expect(rond.where((k) => k < 110).length, inInclusiveRange(110, 240), reason: 'op $q');
      }
    });

    test('schijnt de tafel ook door de naaf, dan blijft daar niets van over', () {
      final n = rechteCd(foto(
          grond: oranje,
          cd: grijs,
          naaf: oranje,
          naafMaat: .21,
          gat: oranje,
          erop: (im) {
            for (final p in im) {
              final d = math.sqrt(math.pow(p.x - 300, 2) + math.pow(p.y - 300, 2)) / 285;
              if (d > .955 && d < .998) p.setRgb(196, 122, 70);
            }
          }))!;
      expect(deel(n, oranje), 0);
      expect(deel(n, (196, 122, 70)), 0);
      for (var i = 0; i < 90; i++) {
        final k = op(n, .2145, i / 90);
        expect(k.$1 - k.$3, lessThan(30), reason: 'vlak buiten de naaf, op $i');
      }
    });

    test('een foto die al past, krijgt hetzelfde randje', () {
      const tafel = (122, 88, 62);
      for (final n in [
        rechteCd(foto(straal: 299.5))!,
        rechteCd(scan(straal: 298.5, scheef: .0075, druk: .972, cd: blauw, grond: tafel))!,
      ]) {
        final r = drukrand(n, (k) => k.$3 > 150 && k.$1 < 90);
        expect(r.first, closeTo(drukTot, .006));
        expect(r.last, closeTo(drukTot, .006));
        expect(deel(n, plastic, van: .985, speling: 20), 1);
      }
    });
  });

  // 38 gewone cd's op de pc werden niet herkend, en hielden hun scheve rand (Jordy, Phil Collins, Lara Fabian).
  group('ook herkend', () {
    test('een cd die alle vier de kanten van de foto raakt: zijn rand valt daar net buiten beeld', () {
      final n = rechteCd(foto(straal: 301.6));
      expect(n, isNotNull);
      expect(deel(n!, plastic, van: .985, speling: 20), 1);
      expect(deel(n, wit, van: .2), 0);
    });

    test('een witte naaf op een wit deksel: dan telt waar de spiegel begint', () {
      expect(rechteCd(foto(gat: wit, naaf: wit, naafMaat: .37)), isNotNull);
    });

    test('een grote plaat met een gat zo groot als van een single niet: dat is geen cd', () {
      expect(rechteCd(foto(gat: wit, naaf: wit, naafMaat: .46)), isNull);
    });

    test('een cd die een beetje schuin lag, met het gat uit het midden', () {
      final n = rechteCd(foto(naafX: .055 * 285));
      expect(n, isNotNull);
      final im = img.decodeImage(n!)!, m = im.width / 2;
      for (final x in [-.16, .16]) {
        final p = im.getPixel((m - .5 + x * m).round(), (m - .5).round());
        expect((p.r - 210).abs() + (p.g - 210).abs() + (p.b - 214).abs(), lessThan(40), reason: 'de naaf ligt nu om het midden');
      }
    });

    test('maar een foto die al goed ging, kiest daardoor geen verdere rand (Painted Lady)', () {
      final n = rechteCd(foto(
          straal: 280,
          erop: (im) {
            for (final p in im) {
              final d = math.sqrt(math.pow(p.x - 300, 2) + math.pow(p.y - 300, 2));
              if (d > 281 && d < 301.5) p.setRgb(40, 90, 50);
            }
          }))!;
      expect(img.decodeImage(n)!.width * drukTot, closeTo(560, 8));
    });

    test('verder uit het midden is het een rondje in de druk', () => expect(rechteCd(foto(naafX: .078 * 285)), isNull));
  });

  test('een gekleurde band aan de buitenkant hoort bij de cd', () {
    final b = foto(
        straal: 250,
        cd: grijs,
        erop: (im) {
          for (final p in im) {
            final d = math.sqrt(math.pow(p.x - 300, 2) + math.pow(p.y - 300, 2));
            if (d > 234 && d < 250) p.setRgb(20, 40, 160);
          }
        });
    final n = img.decodeImage(rechteCd(b)!)!;
    expect(n.width, closeTo(500, 10));
  });

  test('het doosje heeft zelf ook een ronde rand, net buiten de cd', () {
    final b = foto(
        w: 620,
        h: 620,
        mx: 310,
        my: 310,
        straal: 285,
        grond: oranje,
        cd: grijs,
        erop: (im) {
          for (final p in im) {
            final d = math.sqrt(math.pow(p.x - 310, 2) + math.pow(p.y - 310, 2));
            if (d > 299 && d < 303) p.setRgb(120, 60, 10);
          }
        });
    final n = rechteCd(b)!;
    expect(deel(n, oranje, van: .2), 0);
    expect(deel(n, grijs, van: .9), greaterThan(.98));
  });

  // Op de echte pc: bij Gipsy Kings boog "THE ESSENTIAL" mee, omdat de hele cd naar het gat toe getrokken werd. Saber: "zonder
  // natuurlijk iets te veranderen aan het origineel".
  group('wat recht op de cd staat, blijft recht', () {
    /// Een zwarte streep op de cd, op [ver] van het midden (in delen van de straal), onder een hoek van [graden].
    void Function(img.Image) streep(double mx, double my, double straal, {double ver = .33, double graden = 0}) => (im) {
          final c = math.cos(graden * math.pi / 180), s = math.sin(graden * math.pi / 180);
          for (final p in im) {
            final x = (p.x - mx) * c + (p.y - my) * s, y = (p.y - my) * c - (p.x - mx) * s;
            if (x.abs() < .62 * straal && (y + ver * straal).abs() < 2.5) p.setRgb(0, 0, 0);
          }
        };

    /// Hoe ver de streep hoogstens van een rechte lijn afwijkt, in delen van de straal.
    double bocht(Uint8List b) {
      final im = img.decodeImage(b)!, xs = <double>[], ys = <double>[];
      for (var x = 0; x < im.width; x++) {
        var som = 0.0, n = 0;
        for (var y = 0; y < im.height; y++) {
          final ver = math.sqrt(math.pow(x - im.width / 2, 2) + math.pow(y - im.height / 2, 2)) / (im.width / 2);
          if (ver < .26 || ver > .9 || im.getPixel(x, y).luminanceNormalized > .2) continue;
          som += y;
          n++;
        }
        if (n < 2) continue;
        xs.add(x.toDouble());
        ys.add(som / n);
      }
      expect(xs.length, greaterThan(im.width * .3), reason: 'de streep is te zien');
      // Aan de uiteinden van een schuine streep ligt er maar een hoekje in de kolom.
      for (final l in [xs, ys]) {
        l
          ..removeRange(0, 8)
          ..length -= 8;
      }
      double midden(List<double> l) => l.reduce((a, b) => a + b) / l.length;
      final mx = midden(xs), my = midden(ys);
      var teller = 0.0, noemer = 0.0;
      for (final (i, x) in xs.indexed) {
        teller += (x - mx) * (ys[i] - my);
        noemer += (x - mx) * (x - mx);
      }
      final helling = teller / noemer;
      return [for (final (i, x) in xs.indexed) (ys[i] - my - helling * (x - mx)).abs()].reduce(math.max) / (im.width / 2);
    }

    test('DE KERN: ook als de tafel door de naaf schijnt', () {
      final n = rechteCd(foto(
          mx: 290, my: 294, straal: 280, grond: oranje, cd: grijs, gat: oranje, naaf: oranje, erop: streep(290, 294, 280)))!;
      expect(deel(n, oranje), 0);
      expect(deel(n, grijs, tot: .2), greaterThan(.98), reason: 'tot aan het gat de cd');
      expect(bocht(n), lessThan(.006));
    });

    test('en op een schuine foto', () {
      final n = rechteCd(foto(straal: 270, cd: grijs, naafX: 9, naafY: -6, erop: streep(300, 300, 270)))!;
      expect(bocht(n), lessThan(.006));
      expect(deel(n, wit, van: .3), 0, reason: 'de rand blijft liggen');
    });

    test('en als de cd er ovaal op staat', () {
      final rond = img.decodeJpg(foto(straal: 270, cd: grijs, erop: streep(300, 300, 270, graden: 40)))!;
      final plat = img.encodeJpg(
          img.copyResize(rond, width: 600, height: 572, interpolation: img.Interpolation.cubic),
          quality: 95);
      final n = rechteCd(plat)!;
      expect(deel(n, wit, van: .2), 0);
      expect(bocht(n), lessThan(.006));
    });

    test('en overhoeks ovaal', () {
      final rond = img.decodeJpg(foto(straal: 270, cd: grijs, erop: streep(300, 300, 270)))!;
      final plat = img.Image(width: 600, height: 600);
      for (final p in plat) {
        // Langs de ene diagonaal 3 % langer, langs de andere 3 % korter.
        final x = p.x - 300, y = p.y - 300;
        final q = rond.getPixelInterpolate((300 + x - .031 * y).clamp(0, 599), (300 + y - .031 * x).clamp(0, 599));
        p.setRgb(q.r, q.g, q.b);
      }
      final n = rechteCd(img.encodeJpg(plat, quality: 95))!;
      expect(deel(n, wit, van: .2), 0);
      expect(bocht(n), lessThan(.006));
    });
  });

  group('de tafel schijnt door de naaf', () {
    Uint8List metNaaf(void Function(img.Image im) erop) =>
        foto(mx: 290, my: 294, straal: 280, grond: oranje, cd: grijs, gat: oranje, naaf: oranje, erop: erop);

    test('ook van een naaf die er ovaal op staat blijft geen streepje over', () {
      final n = rechteCd(metNaaf((im) {
        for (final p in im) {
          final x = (p.x - 290) / (.172 * 280), y = (p.y - 294) / (.19 * 280);
          if (x * x + y * y < 1) p.setRgb(oranje.$1, oranje.$2, oranje.$3);
        }
      }))!;
      expect(deel(n, oranje), 0);
      expect(deel(n, grijs, tot: .2), greaterThan(.98));
    });

    test('en daar ligt een egale kleur, geen straaltjes', () {
      // Een cd met korrel, zoals elke foto.
      final toeval = math.Random(1);
      final n = rechteCd(metNaaf((im) {
        for (final p in im) {
          if (p.b < p.r) continue;
          final k = toeval.nextInt(60) - 30;
          p.setRgb((p.r + k).clamp(0, 255), (p.g + k).clamp(0, 255), (p.b + k).clamp(0, 255));
        }
      }))!;
      final ring = [for (final p in zichtbaar(n)) if (p.$1 > .145 && p.$1 < .155) p.$2.$2];
      expect(ring.reduce(math.max) - ring.reduce(math.min), lessThan(12));
    });

    test('en die kleur is die van dezelfde kant', () {
      const donker = (112, 122, 130);
      final n = img.decodeImage(rechteCd(metNaaf((im) {
        for (final p in im) {
          if (p.x < 290 && p.b > p.r && math.sqrt(math.pow(p.x - 290, 2) + math.pow(p.y - 294, 2)) < 276) {
            p.setRgb(donker.$1, donker.$2, donker.$3);
          }
        }
      }))!)!;
      num op(double graden) => n
          .getPixel((n.width * (.5 + .075 * math.cos(graden * math.pi / 180))).round(),
              (n.height * (.5 + .075 * math.sin(graden * math.pi / 180))).round())
          .g;
      for (final g in [120.0, 180.0, 240.0]) {
        expect(op(g), closeTo(donker.$2, 12), reason: 'links, $g graden');
        expect(op(g + 180), closeTo(grijs.$2, 12), reason: 'rechts, ${g + 180} graden');
      }
    });

    test('en letters vlak bij het gat komen er niet in spiegelbeeld naast', () {
      final n = rechteCd(metNaaf((im) =>
          img.fillRect(im, x1: 255, y1: 294 + 60, x2: 325, y2: 294 + 70, color: img.ColorRgb8(0, 0, 0))))!;
      expect(deel(n, zwart, tot: .3), greaterThan(0), reason: 'de letters zelf staan er');
      expect(deel(n, grijs, tot: .2), greaterThan(.98));
    });
  });

  test('een cd die klein en scheef in de foto ligt, vult daarna het hele rondje', () {
    final b = foto(w: 700, h: 560, mx: 395, my: 268, straal: 215);
    final n = rechteCd(b)!, im = img.decodeImage(n)!;
    expect(deel(n, wit, van: .2), 0);
    expect(im.width, im.height);
    expect(im.width * drukTot, closeTo(430, 8), reason: 'op de maat waarop hij gefotografeerd is');
  });

  test('zwart doek rond een witte cd', () {
    final n = rechteCd(foto(straal: 262, mx: 306, grond: zwart, cd: (240, 240, 236)))!;
    expect(deel(n, zwart, van: .2), 0);
  });

  test('schuin gefotografeerd: het gat komt in het midden, anders slingert het als hij draait', () {
    final b = foto(straal: 270, grond: wit, gat: zwart, naafX: 9, naafY: -6);
    final n = rechteCd(b)!, im = img.decodeImage(n)!;
    double zwaartepunt(num Function(img.Pixel) van) {
      var som = 0.0, aantal = 0;
      for (final p in im) {
        if (p.luminanceNormalized > .2) continue;
        if ((p.x - im.width / 2).abs() > im.width * .1 || (p.y - im.height / 2).abs() > im.width * .1) continue;
        som += van(p);
        aantal++;
      }
      return som / aantal - (im.width / 2 - .5);
    }

    expect(zwaartepunt((p) => p.x).abs(), lessThan(1.5));
    expect(zwaartepunt((p) => p.y).abs(), lessThan(1.5));
  });

  test('een rand of ring in de druk is niet de rand van de cd', () {
    final b = foto(
        straal: 282,
        erop: (im) => img.drawCircle(im, x: 300, y: 300, radius: 225, color: img.ColorRgb8(240, 240, 240), antialias: true));
    final n = rechteCd(b)!, im = img.decodeImage(n)!;
    expect(im.width, greaterThan(545), reason: 'de hele cd, niet wat binnen de ring ligt');
  });

  group('blijft zoals hij is', () {
    test('een hoes', () {
      final im = img.Image(width: 600, height: 600);
      final toeval = math.Random(3);
      img.fill(im, color: img.ColorRgb8(200, 180, 40));
      for (var i = 0; i < 60; i++) {
        final x = toeval.nextInt(560), y = toeval.nextInt(560);
        img.fillRect(im,
            x1: x,
            y1: y,
            x2: x + 20 + toeval.nextInt(120),
            y2: y + 8 + toeval.nextInt(60),
            color: img.ColorRgb8(toeval.nextInt(255), toeval.nextInt(255), toeval.nextInt(255)));
      }
      expect(rechteCd(img.encodeJpg(im)), isNull);
    });

    test('een label dat groter is dan de foto, met een ring in de druk (Prestige)', () {
      final b = foto(
          straal: 440,
          grond: oranje,
          cd: oranje,
          naaf: oranje,
          gat: zwart,
          naafMaat: .1,
          erop: (im) {
            for (var r = 227; r < 232; r++) {
              img.drawCircle(im, x: 300, y: 300, radius: r, color: img.ColorRgb8(10, 10, 10), antialias: true);
            }
          });
      expect(rechteCd(b), isNull);
    });

    test('een groef ver binnen de rand van een gekleurde plaat: aan allebei de kanten dezelfde kleur, met spikkels', () {
      final b = foto(
          straal: 440,
          grond: (20, 110, 60),
          cd: (20, 110, 60),
          erop: (im) {
            final toeval = math.Random(5);
            // Binnen de groef iets donkerder, en erbuiten om de twintig graden een streep.
            for (final p in im) {
              final d = math.sqrt(math.pow(p.x - 300, 2) + math.pow(p.y - 300, 2));
              if (d > 90 && d < 212 && toeval.nextDouble() < .8) p.setRgb(8, 62, 34);
              if (d >= 212 && d < 218) p.setRgb(0, 20, 8);
              if (d >= 218 && toeval.nextDouble() < .3) p.setRgb(8, 62, 34);
            }
          });
      expect(rechteCd(b), isNull);
    });

    test('geen gat te vinden: dan is het misschien geen cd', () {
      expect(rechteCd(foto(straal: 250, naaf: blauw, gat: blauw)), isNull);
    });

    test('al uitgeknipt, met doorzichtige hoeken (TheAudioDB)', () {
      final im = img.decodeImage(foto(straal: 250))!.convert(numChannels: 4);
      expect(rechteCd(img.encodePng(im)), isNotNull, reason: 'een png zonder doorzicht is gewoon een foto');
      for (final p in im) {
        if (math.sqrt(math.pow(p.x - 300, 2) + math.pow(p.y - 300, 2)) > 250) p.a = 0;
      }
      expect(rechteCd(img.encodePng(im)), isNull);
    });

    test('geen beeld', () => expect(rechteCd(Uint8List.fromList([1, 2, 3])), isNull));
  });

  test('wat bijgesneden is, draagt een merk en wordt nooit nog eens bijgesneden', () {
    final b = foto(straal: 250), n = rechteCd(b)!;
    expect(isRechteCd(b), isFalse);
    expect(isRechteCd(n), isTrue);
    expect(rechteCd(metCdMerk(b)), isNull, reason: 'het merk beslist, niet wat er nog te vinden zou zijn');
    // Verkleind voor mobiele data is het een nieuw bestand: dan gaat het merk er opnieuw op.
    final klein = img.encodeJpg(img.copyResize(img.decodeImage(n)!, width: 200));
    expect(isRechteCd(klein), isFalse);
    expect(isRechteCd(metCdMerk(klein)), isTrue);
    expect(img.decodeImage(metCdMerk(klein))!.width, 200);
    expect(metCdMerk(n), same(n), reason: 'één merk is genoeg');
    expect(metCdMerk(Uint8List.fromList([1, 2])), [1, 2], reason: 'geen jpg: laten zoals het is');
  });

  test('een gedraaide foto (exif) wordt bekeken zoals je hem ziet', () {
    final im = img.decodeImage(foto(w: 700, h: 560, mx: 395, my: 268, straal: 215))!;
    im.exif.imageIfd.orientation = 6;
    final n = img.decodeImage(rechteCd(img.encodeJpg(im))!)!;
    expect(n.width * drukTot, closeTo(430, 8));
    // De gele druk stond onder het gat. Een kwartslag met de klok mee, en hij staat er links van.
    bool geel(double x, double y) {
      final p = n.getPixel((n.width * x).round(), (n.height * y).round());
      return p.r > 150 && p.g > 140 && p.b < 150;
    }

    int tel(double Function(double) x, double Function(double) y) =>
        [for (var t = .1; t < .9; t += .005) if (geel(x(t), y(t))) 1].length;
    expect(tel((t) => t / 2, (_) => .45), greaterThan(10));
    expect(tel((_) => .45, (t) => .5 + t / 2), 0);
  });
}
