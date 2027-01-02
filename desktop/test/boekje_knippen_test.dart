import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart' show kBesteHoogte;
import 'package:debridmusic/boekje/knippen.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/boekje/pdf.dart';
import 'package:debridmusic/ffmpeg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Een scan van [w] bij [h]: links rood, rechts blauw met streepjes, en [bed] punten witte scannerplaat rondom.
Uint8List scan(int w, int h, {int bed = 0, int kleurBed = 250}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(kleurBed, kleurBed, kleurBed));
  for (var y = bed; y < h - bed; y++) {
    for (var x = bed; x < w - bed; x++) {
      final streep = (x ~/ 7 + y ~/ 9).isEven ? 40 : 0;
      im.setPixelRgb(x, y, x < w / 2 ? 170 + streep : 20, 20, x < w / 2 ? 20 : 150 + streep);
    }
  }
  return img.encodeJpg(im, quality: 92);
}

/// Een pdf met een rode en een blauwe bladzijde van 400 bij 300, met onderaan een zwarte balk.
Uint8List kleinePdf() {
  final uit = StringBuffer('%PDF-1.4\n'), plek = <int>[];
  void stuk(String s) {
    plek.add(uit.length);
    uit.write('${plek.length} 0 obj\n$s\nendobj\n');
  }

  stuk('<</Type/Catalog/Pages 2 0 R>>');
  stuk('<</Type/Pages/Count 2/Kids[3 0 R 5 0 R]>>');
  for (final (i, kleur) in const ['1 0 0', '0 0 1'].indexed) {
    final t = '$kleur rg 0 0 400 300 re f 0 0 0 rg 0 0 400 30 re f';
    stuk('<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 300]/Resources<<>>/Contents ${4 + 2 * i} 0 R>>');
    stuk('<</Length ${t.length}>>stream\n$t\nendstream');
  }
  final begin = uit.length;
  uit.write('xref\n0 ${plek.length + 1}\n0000000000 65535 f \n');
  for (final p in plek) {
    uit.write('${'$p'.padLeft(10, '0')} 00000 n \n');
  }
  uit.write('trailer<</Size ${plek.length + 1}/Root 1 0 R>>\nstartxref\n$begin\n%%EOF\n');
  return Uint8List.fromList(uit.toString().codeUnits);
}

({Uint8List grijs, int w, int h}) grijs(Uint8List jpg) {
  final im = img.decodeJpg(jpg)!;
  final uit = Uint8List(im.width * im.height);
  for (final p in im) {
    uit[p.y * im.width + p.x] = p.luminance.round();
  }
  return (grijs: uit, w: im.width, h: im.height);
}

void main() {
  test('hoe hoog een bewaarde bladzijde is', () async {
    final m = Directory.systemTemp.createTempSync('hoogte');
    addTearDown(() => m.deleteSync(recursive: true));
    final f = File('${m.path}/00.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 148, height: 150)));
    expect(await hoogteVan(f), 150);
    expect(await hoogteVan(File('${m.path}/weg.jpg')), isNull);
    expect(await hoogteVan(f..writeAsStringSync('geen plaatje')), isNull);
  });

  group('een pdf lezen op Windows', skip: Platform.isWindows ? null : 'alleen daar', () {
    late Directory map;
    setUp(() => map = Directory.systemTemp.createTempSync("boekje_pdf d'é"));
    tearDown(() => map.deleteSync(recursive: true));

    test('elke bladzijde op de gevraagde hoogte, op volgorde', () async {
      final l = (await leesPdf(kleinePdf(), map, 900))!;
      expect(l.length, 2);
      final een = img.decodePng(l[0].readAsBytesSync())!, twee = img.decodePng(l[1].readAsBytesSync())!;
      expect((een.width, een.height), (1200, 900));
      expect((een.getPixel(600, 100).r, een.getPixel(600, 100).b), (255, 0));
      expect((twee.getPixel(600, 100).r, twee.getPixel(600, 100).b), (0, 255));
      expect(een.getPixel(600, 890).r, 0, reason: 'de balk zit onderaan');
    });

    test('wat geen pdf is geeft niets', () async {
      expect(await leesPdf(Uint8List.fromList('geen pdf'.codeUnits), map, 900), isNull);
    });
  });

  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('boekje_knip'));
  tearDown(() => map.deleteSync(recursive: true));

  group('randen van de scannerplaat', () {
    test('witte rand rondom gaat eraf', () {
      final g = grijs(scan(600, 300, bed: 9));
      final r = randen(g.grijs, g.w, g.h);
      expect(r.links, closeTo(9 / 600, .005));
      expect(r.rechts, closeTo(9 / 600, .005));
      expect(r.boven, closeTo(9 / 300, .01));
      expect(r.onder, closeTo(9 / 300, .01));
    });

    test('zwarte rand ook', () {
      final g = grijs(scan(600, 300, bed: 6, kleurBed: 3));
      expect(randen(g.grijs, g.w, g.h).links, closeTo(6 / 600, .005));
    });

    test('een scan zonder rand blijft heel', () {
      final g = grijs(scan(600, 300));
      expect(randen(g.grijs, g.w, g.h), geenRanden);
    });

    test('een witte bladzijde met tekst houdt zijn marge', () {
      final im = img.Image(width: 600, height: 300);
      img.fill(im, color: img.ColorRgb8(252, 252, 252));
      for (var y = 14; y < 290; y += 8) {
        for (var x = 20; x < 580; x++) {
          if (x % 5 != 0) im.setPixelRgb(x, y, 20, 20, 20);
        }
      }
      final g = grijs(img.encodeJpg(im, quality: 95));
      expect(randen(g.grijs, g.w, g.h), geenRanden);
    });

    test('een brede witte rand is geen scannerplaat maar het ontwerp', () {
      final g = grijs(scan(600, 300, bed: 60));
      expect(randen(g.grijs, g.w, g.h).links, 0);
    });
  });

  void zelfdeVoorElk(String naam, Knipper knip, {Object? skip}) {
    group(naam, () {
      test('een dubbele scan wordt twee bladzijden, zonder de rand', () async {
        final l = File('${map.path}/01.jpg'), r = File('${map.path}/02.jpg');
        final maten = await knip(scan(1600, 800, bed: 20), {Helft.links: l, Helft.rechts: r}, 500);
        expect(maten, isNotNull);
        final li = img.decodeJpg(l.readAsBytesSync())!, re = img.decodeJpg(r.readAsBytesSync())!;
        expect(li.height, 500);
        expect(li.width, closeTo(513, 12));
        expect((maten![Helft.links]!.w, maten[Helft.links]!.h), (li.width, li.height));
        expect(li.getPixel(3, 250).r, greaterThan(120));
        expect(li.getPixel(li.width - 4, 250).r, greaterThan(120));
        expect(re.getPixel(4, 250).b, greaterThan(110));
        expect(re.getPixel(4, 250).r, lessThan(80));
      });

      test('links blijft links en boven blijft boven', () async {
        final im = img.fill(img.Image(width: 400, height: 200), color: img.ColorRgb8(128, 128, 128));
        img.fillRect(im, x1: 0, y1: 0, x2: 99, y2: 99, color: img.ColorRgb8(255, 0, 0));
        img.fillRect(im, x1: 300, y1: 100, x2: 399, y2: 199, color: img.ColorRgb8(0, 0, 255));
        final l = File('${map.path}/l.jpg'), r = File('${map.path}/r.jpg');
        await knip(img.encodeJpg(im, quality: 95), {Helft.links: l, Helft.rechts: r}, 200);
        final li = img.decodeJpg(l.readAsBytesSync())!, re = img.decodeJpg(r.readAsBytesSync())!;
        expect(li.getPixel(li.width ~/ 4, li.height ~/ 4).r, greaterThan(200));
        expect(li.getPixel(li.width * 3 ~/ 4, li.height * 3 ~/ 4).r, closeTo(128, 12));
        expect(re.getPixel(re.width * 3 ~/ 4, re.height * 3 ~/ 4).b, greaterThan(200));
        expect(re.getPixel(re.width ~/ 4, re.height ~/ 4).b, closeTo(128, 12));
      });

      // MAYHEM, 02-01-2027: de scan is 2824 punten hoog en werd bewaard op 2200, hard samengeperst.
      test('een scan van een hele cd blijft op volle grootte, met zijn kleur en zijn fijne lijnen', () async {
        final im = img.Image(width: 2850, height: 2824);
        for (final p in im) {
          // Om de punt een andere kleur: dat is het eerste wat samenpersen uitveegt.
          p.x.isEven ? p.setRgb(200, 60, 60) : p.setRgb(60, 60, 200);
        }
        final f = File('${map.path}/vol.jpg');
        final maat = await knip(img.encodePng(im), {Helft.heel: f}, kBesteHoogte);
        expect(maat![Helft.heel], (w: 2850, h: 2824));
        final li = img.decodeJpg(f.readAsBytesSync())!;
        expect(li.getPixel(1000, 1000).r - li.getPixel(1001, 1000).r, greaterThan(90));
        expect(li.getPixel(1001, 1000).b - li.getPixel(1000, 1000).b, greaterThan(90));
      });

      test('nooit groter dan de scan zelf', () async {
        final f = File('${map.path}/heel.jpg');
        await knip(scan(300, 300), {Helft.heel: f}, 1400);
        final im = img.decodeJpg(f.readAsBytesSync())!;
        expect((im.width, im.height), (300, 300));
      });

      test('iets dat geen beeld is geeft null en laat niets achter', () async {
        final f = File('${map.path}/fout.jpg');
        expect(await knip(Uint8List.fromList('%PDF-1.4 geen beeld'.codeUnits), {Helft.heel: f}, 1400), isNull);
        expect(map.listSync(), isEmpty);
      });
    }, skip: skip);
  }

  zelfdeVoorElk('hier', knipHier);
  final ff = Ffmpeg().pad;
  zelfdeVoorElk('met ffmpeg', knipMetFfmpeg(ff ?? 'ffmpeg'), skip: ff == null ? 'geen ffmpeg op deze machine' : null);

  group('een foto van de cd is geen bladzijde', () {
    /// Een schijf van [vlak] op [achter], met cirkels op de [ringen] (deel van de halve breedte).
    Uint8List schijf(int achter, int vlak, Map<double, int> ringen, {int naast = 0, int breed = 150}) {
      final im = img.Image(width: breed, height: breed);
      for (final p in im) {
        final x = p.x - breed / 2 + .5 - naast, y = p.y - breed / 2 + .5;
        final r = math.sqrt(x * x + y * y) / (breed / 2);
        var v = r > .96 ? achter : vlak;
        for (final e in ringen.entries) {
          if ((r - e.key).abs() < .02) v = e.value;
        }
        p.setRgb(v, v, v);
      }
      return img.encodeJpg(im, quality: 85);
    }

    Future<bool> cd(Uint8List b) async => (await bekijkScans([b])).single!.cd;

    // De cd van "20 Ans De Carrière" (Dave) is wit en ligt op wit: alleen dunne grijze cirkels verraden hem.
    test('wit op wit, zwart op wit, en een paar punten naast het midden', () async {
      expect(await cd(schijf(252, 248, {.12: 225, .32: 220, .95: 215})), isTrue);
      expect(await cd(schijf(250, 25, {.12: 240, .3: 200})), isTrue);
      expect(await cd(schijf(250, 25, {.12: 240, .3: 200}, naast: 3)), isTrue);
    });

    // "Partir un jour" van 2 Be 3, en twaalf andere boekjes op de pc: de rand valt hier en daar weg tegen het witte papier.
    test('een lichte cd waarvan de rand niet overal te zien is', () async {
      Uint8List licht({double rand = .8, bool gat = true, bool ringen = true}) {
        final im = img.Image(width: 150, height: 150);
        for (final p in im) {
          final x = p.x - 74.5, y = p.y - 74.5, r = math.sqrt(x * x + y * y) / 75, h = (math.atan2(y, x) / (2 * math.pi) + 1) % 1;
          var v = 250;
          if ((r - .94).abs() < .02 && h < rand) v = 190;
          if (ringen && ((r - .12).abs() < .02 || (r - .3).abs() < .02)) v = 190;
          if (!gat && r < .1 && p.y.isEven) v = 120;
          if (r > .4 && r < .8 && p.y % 12 < 3 && (x * .12).floor().isEven) v = 150;
          p.setRgb(v, v, v);
        }
        return img.encodeJpg(im, quality: 90);
      }

      expect(await cd(licht()), isTrue);
      expect(await cd(licht(rand: .6)), isFalse, reason: 'een halve boog is een tekening');
      expect(await cd(licht(gat: false)), isFalse, reason: 'door een gat kijk je op iets egaals');
      expect(await cd(licht(ringen: false)), isFalse, reason: 'zonder gat is het een bord');
    });

    /// De onderkant van een cd van dichtbij: [naaf], de zwarte ring met de code, en het zilver dat over de hoek verkleurt.
    Uint8List onderkant({int naaf = 235, double tot = .5, int naast = 0, int bont = 0, bool vlek = false, bool vlak = false}) {
      final im = img.Image(width: 150, height: 150);
      for (final p in im) {
        final x = p.x - 74.5 - naast, y = p.y - 74.5, r = math.sqrt(x * x + y * y) / 75, h = math.atan2(y, x);
        var v = r < tot
            ? naaf
            : r < tot + .3
                ? 25
                : (vlak ? 170 : 150 + (45 * math.cos(2 * h)).round());
        if (r > tot + .18 && r < tot + .24 && (h * 40).floor().isEven && h > 0) v = 200;
        if (vlek && r < .1 && x > 0) v = 90;
        p.setRgb(v, v, r < tot ? v - bont : v);
      }
      return img.encodeJpg(im, quality: 88);
    }

    // In het boekje van "The Marshall Mathers LP2" was bladzijde 2 zo'n foto. Er zaten er 71 in 466 boekjes op de pc.
    test('de onderkant van dichtbij, met de code rond het gat', () async {
      expect(await cd(onderkant()), isTrue);
      expect(await cd(onderkant(naaf: 30, tot: .3)), isTrue, reason: 'een zwart deksel van de scanner achter het gat');
      expect(await cd(onderkant(naaf: 120, tot: .6, naast: 5)), isTrue);
    });

    test('een cd in zijn doosje: door het gat zie je de pin', () async {
      expect(await cd(schijf(250, 60, {.02: 240, .06: 30, .12: 240, .3: 200})), isTrue);
    });

    test('maar geen bladzijde met iets ronds in het midden', () async {
      expect(await cd(onderkant(vlek: true)), isFalse, reason: 'door een gat kijk je op iets egaals');
      expect(await cd(onderkant(bont: 60)), isFalse, reason: 'een gele zon is geen gat');
      expect(await cd(schijf(200, 200, {.3: 40, .7: 90})), isFalse, reason: 'cirkels op verder leeg papier');
    });

    // De hoes van Balavoine (een man in het zwart voor een rode schietschijf) en een bladzijde met ronde tekst gingen zo weg.
    test('een schietschijf achter iemand, of tekst in het rond: dat blijft een bladzijde', () async {
      Uint8List rond(int Function(double r, double h, double x, double y) kleur) {
        final im = img.Image(width: 150, height: 150);
        for (final p in im) {
          final x = p.x - 74.5, y = p.y - 74.5, v = kleur(math.sqrt(x * x + y * y) / 75, math.atan2(y, x), x, y);
          p.setRgb(v, v, v);
        }
        return img.encodeJpg(im, quality: 88);
      }

      final man = rond((r, h, x, y) => r > .84 ? 235 : x.abs() < 22 + y / 4 && y > -40 ? 20 : (r * 8).floor().isEven ? 110 : 170);
      expect(await cd(man), isFalse);
      final tekst = rond((r, h, x, y) => r > .96
          ? 15
          : r < .12
              ? (x > 0 ? 20 : 120)
              : r > .2 && ((r * 14).floor() + (h * 9).floor()).isEven
                  ? 30
                  : 215);
      expect(await cd(tekst), isFalse);
      final bol = rond((r, h, x, y) => r < .5 ? 235 : ((x + 80) ~/ 9 + (y + 80) ~/ 9).isEven ? 20 : 120);
      expect(await cd(bol), isFalse, reason: 'een wit rondje op een foto: eromheen loopt niets mee');
    });

    test('alleen een cirkel in het midden, of alleen een grote: dat is een ontwerp', () async {
      expect(await cd(schijf(200, 200, {.12: 40, .3: 90})), isFalse);
      expect(await cd(schijf(250, 90, const {})), isFalse);
    });

    test('ook op een bladzijde die al bewaard is', () async {
      final a = File('${map.path}/00.jpg')..writeAsBytesSync(schijf(250, 25, {.12: 240, .3: 200}));
      final b = File('${map.path}/01.jpg')..writeAsBytesSync(scan(300, 300));
      final c = File('${map.path}/02.jpg')..writeAsStringSync('geen beeld');
      BewaardBlad blad(File f) => (blad: f, helft: Helft.heel, vol: f.path);
      expect(await kijkNa([blad(b), blad(a), blad(c), blad(File('${map.path}/weg.jpg'))]), 1);
      expect(await kijkNa([blad(b), blad(c)]), 0);
      expect(await kijkNa([blad(a), blad(b)]), 0, reason: 'de voorkant zelf gaat nooit weg');
    });

    test('een gewone bladzijde', () async {
      expect(await cd(scan(150, 150)), isFalse);
      expect(await cd(scan(150, 150, bed: 6)), isFalse);
      expect(await cd(scan(300, 150)), isFalse);
      final tekst = img.Image(width: 150, height: 150);
      for (final p in tekst) {
        final v = p.y % 8 < 4 && p.x > 14 && p.x < 136 && (p.x * 7 + p.y ~/ 8 * 13) % 11 < 7 ? 60 : 245;
        p.setRgb(v, v, v);
      }
      expect(await cd(img.encodeJpg(tekst)), isFalse);
    });
  });

  test('kijken geeft maat en grijswaarden, en null bij een kapotte', () async {
    final uit = await bekijkScans([scan(250, 125), null, Uint8List.fromList(List.filled(900, 7))]);
    expect((uit[0]!.w, uit[0]!.h), (250, 125));
    expect(uit[0]!.heel.length, 576);
    expect(uit[0]!.links.length, 576);
    expect(lijkt(uit[0]!.links, uit[0]!.heel), isNot(1));
    expect(uit[1], isNull);
    expect(uit[2], isNull);
  });
}
