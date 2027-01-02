import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/knippen.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Een plaatje dat bij [zaad] hoort: andere zaden lijken er niet op.
Uint8List plaat(int zaad, {int w = 120, int h = 120, int? rechts}) {
  final im = img.Image(width: w, height: h);
  int tint(int z, int x, int y) {
    var v = z * 7919 + (x * 6 ~/ (h)) * 131 + (y * 6 ~/ h) * 977 + 13;
    v = (v * 1103515245 + 12345) & 0x7fffffff;
    return (v >> 16) % 230;
  }

  for (final p in im) {
    final naarRechts = rechts != null && p.x >= w ~/ 2;
    final t = naarRechts ? tint(rechts, p.x - w ~/ 2, p.y) : tint(zaad, p.x, p.y);
    p.setRgb(t, t, t);
  }
  return img.encodeJpg(im, quality: 95);
}

class NepBron implements BoekjeBron {
  NepBron(this.lijst, this.perPersing, this.data);
  List<Persing> lijst;
  final Map<String, List<ScanAdres>> perPersing;
  final Map<String, Uint8List?> data;
  List<ScanAdres> bijDiscogs = const [];
  final Set<String> stuk = {};

  /// Deze scans komen pas binnen als de toets het zegt.
  final traag = <String, Completer<void>>{};
  final gevraagd = <String>[], bekeken = <String>[];
  var tegelijk = 0, hoogst = 0, _vol = 0, hoogstVol = 0;

  @override
  Future<List<Persing>> persingen(BoekjeVraag v) async {
    rondes++;
    if (stuk.contains('persingen')) throw const BoekjeStoring('mb');
    if (!verouderd) return lijst;
    Versheid.nu!.oud = true;
    return Versheid.nu!.vers ? lijst : const [];
  }

  /// Zolang er niet vers gevraagd wordt, komt er een leeg antwoord van lang geleden.
  bool verouderd = false;
  int rondes = 0;
  @override
  Future<List<ScanAdres>> scans(String id) async {
    bekeken.add(id);
    return stuk.contains(id) ? throw BoekjeStoring(id) : perPersing[id] ?? const [];
  }

  @override
  Future<({String id, List<ScanAdres> scans, bool jouw})?> discogs(BoekjeVraag v) async =>
      bijDiscogs.isEmpty ? null : (id: '77', scans: bijDiscogs, jouw: jouwDiscogs);
  bool jouwDiscogs = true;

  /// De andere cd's van dezelfde plaat bij Discogs.
  Map<String, List<ScanAdres>> andereBijDiscogs = {};
  final nietGevraagd = <String?>[];
  @override
  Future<List<String>> discogsAndere(BoekjeVraag v, String? niet) async {
    nietGevraagd.add(niet);
    return [...andereBijDiscogs.keys];
  }

  @override
  Future<List<ScanAdres>> discogsScans(String id) async {
    bekeken.add('discogs:$id');
    return stuk.contains(id) ? throw BoekjeStoring(id) : andereBijDiscogs[id]!;
  }

  List<DigitaalBoekje> digitale = const [];
  int digitaalGevraagd = 0;
  @override
  Future<List<DigitaalBoekje>> digitaal(BoekjeVraag v) async {
    digitaalGevraagd++;
    return stuk.contains('digitaal') ? throw const BoekjeStoring('digitaal') : digitale;
  }

  /// Zo hoog is een scan, aan zijn naam te zien. Wat er niet in staat is scherp genoeg.
  final hoog = <String, int>{};
  @override
  Future<({int w, int h})?> maat(String url) async {
    final h = hoog.entries.where((e) => url.startsWith(e.key)).firstOrNull?.value ?? 2800;
    return h == 0 ? null : (w: h, h: h);
  }

  /// De ingescande cd's op het Internet Archive.
  Map<String, List<ScanAdres>> ingescand = {};
  bool inscanZeker = true;
  int inscansGevraagd = 0;
  @override
  Future<List<Inscan>> inscans(BoekjeVraag v) async {
    inscansGevraagd++;
    if (stuk.contains('inscans')) throw const BoekjeStoring('inscans');
    return [for (final id in ingescand.keys) (id: id, zeker: inscanZeker)];
  }

  @override
  Future<List<ScanAdres>> inscan(String id) async => stuk.contains(id) ? throw BoekjeStoring(id) : ingescand[id]!;

  @override
  Future<Uint8List?> haal(String url) async {
    gevraagd.add(url);
    hoogst = ++tegelijk > hoogst ? tegelijk : hoogst;
    if (url.endsWith('.v')) hoogstVol = ++_vol > hoogstVol ? _vol : hoogstVol;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await traag[url]?.future;
    tegelijk--;
    if (url.endsWith('.v')) _vol--;
    if (stuk.contains(url)) throw BoekjeStoring(url);
    return data[url];
  }
}

void main() {
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('boekje_maak'));
  tearDown(() => map.deleteSync(recursive: true));

  ScanAdres scan(String naam, ScanSoort soort) => (klein: '$naam.k', gewoon: '$naam.g', vol: '$naam.v', soort: soort);

  /// Een persing met een voorkant, een omslag en [dubbel] dubbele scans.
  NepBron metBoekje({int dubbel = 7}) {
    final data = <String, Uint8List?>{};
    void zet(String naam, Uint8List b) => data.addAll({'$naam.k': b, '$naam.g': b, '$naam.v': b});
    zet('voor', plaat(1));
    zet('omslag', plaat(2, w: 240, rechts: 1));
    for (var i = 0; i < dubbel; i++) {
      zet('d$i', plaat(10 + i, w: 240, rechts: 40 + i));
    }
    return NepBron([
      (id: 'eigen', eigen: true, aantal: dubbel + 2, groep: 'g'),
    ], {
      'eigen': [
        scan('voor', ScanSoort.voor),
        scan('omslag', ScanSoort.boekje),
        for (var i = 0; i < dubbel; i++) scan('d$i', ScanSoort.boekje),
      ],
    }, data);
  }

  final vraag = BoekjeVraag(artiest: 'Iemand', album: 'Iets', mbid: 'eigen', hoes: plaat(1));
  Future<void> tot(bool Function() klaar) async {
    for (var i = 0; i < 250 && !klaar(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(klaar(), isTrue, reason: 'zover kwam het niet');
  }

  // "Faithless 2.0": bij de scans zit de voorkant van het doosje, en het boekje begint zelf ook met de voorkant.
  test('begint het boekje met de voorkant, dan staat die er één keer in', () async {
    final doosje = img.copyExpandCanvas(img.decodeJpg(plaat(1))!,
        newWidth: 132, newHeight: 132, backgroundColor: img.ColorRgb8(30, 30, 30));
    final data = <String, Uint8List?>{};
    void zet(String naam, Uint8List b) => data.addAll({'$naam.k': b, '$naam.g': b, '$naam.v': b});
    zet('voor', img.encodeJpg(doosje, quality: 95));
    for (var i = 0; i < 6; i++) {
      zet('b$i', plaat(i == 0 ? 1 : 60 + i));
    }
    final bron = NepBron([
      (id: 'eigen', eigen: true, aantal: 7, groep: 'g'),
    ], {
      'eigen': [scan('voor', ScanSoort.voor), for (var i = 0; i < 6; i++) scan('b$i', ScanSoort.boekje)],
    }, data);
    final b = await BoekjeMaker(bron: bron, knip: knipHier).maak(vraag, Directory('${map.path}/b'));
    expect([for (final x in b.bladen) x?.gewoon], ['b0.g', 'b1.g', 'b2.g', 'b3.g', 'b4.g', 'b5.g']);
  });

  group('een bewaard boekje nakijken', () {
    Future<int> na(List<({Uint8List jpg, Helft helft, String vol})> l) => kijkNa([
          for (final (i, x) in l.indexed)
            (blad: File('${map.path}/$i.jpg')..writeAsBytesSync(x.jpg), helft: x.helft, vol: x.vol),
        ]);
    ({Uint8List jpg, Helft helft, String vol}) los(int zaad) => (jpg: plaat(zaad), helft: Helft.heel, vol: '$zaad');
    List<({Uint8List jpg, Helft helft, String vol})> spread(Uint8List l, Uint8List r, String vol) =>
        [(jpg: l, helft: Helft.links, vol: vol), (jpg: r, helft: Helft.rechts, vol: vol)];

    test('een gewoon boekje: niets aan de hand', () async {
      expect(await na([for (var i = 1; i <= 8; i++) los(i)]), 0);
      expect(await na([los(1), for (var i = 2; i <= 8; i++) ...spread(plaat(i), plaat(30 + i), '$i')]), 0);
    });

    test('dezelfde reeks nog eens, los en dubbel', () async {
      expect(await na([los(1), for (var i = 0; i < 12; i++) los(2 + i % 6)]), 6);
      final twee = await na([
        los(1),
        for (var i = 0; i < 10; i++) ...spread(plaat(2 + i % 5), plaat(30 + i % 5), 's$i'),
      ]);
      expect(twee, 10);
    });

    test('een bladzijde die iemand opnieuw scande, los of opengeslagen, en de omslag tussen de bladzijden', () async {
      /// Een plaat met fijne druk erop, want op egale vlakken is niet te zien of iets verschoven is.
      Uint8List druk(int zaad) {
        final im = img.decodeJpg(plaat(zaad, w: 480, h: 480))!, toeval = math.Random(zaad);
        final inkt = [for (var i = 0; i < 900; i++) toeval.nextBool() ? .4 : 1.0];
        for (final p in im) {
          final v = (p.r * inkt[p.y ~/ 16 * 30 + p.x ~/ 16]).round();
          p.setRgb(v, v, v);
        }
        return img.encodeJpg(im, quality: 95);
      }

      /// [b], opnieuw op de scanner gelegd: een beetje groter en opgeschoven.
      Uint8List weer(Uint8List b) {
        final im = img.copyCrop(img.decodeJpg(b)!, x: 12, y: 8, width: 460, height: 460);
        return img.encodeJpg(img.copyResize(im, width: 480, height: 480, interpolation: img.Interpolation.linear), quality: 95);
      }

      final midden = [for (var i = 2; i <= 4; i++) ...spread(druk(i), druk(30 + i), '$i')];
      final voor = (jpg: druk(1), helft: Helft.heel, vol: '1');
      expect(await na([voor, ...midden, ...spread(druk(40), druk(41), 'x')]), 0);
      expect(await na([voor, ...midden, ...spread(weer(druk(2)), weer(druk(32)), 'x')]), 2);
      expect(await na([voor, ...midden, (jpg: weer(druk(3)), helft: Helft.heel, vol: 'x')]), 1);
      expect(await na([voor, ...spread(druk(40), weer(druk(1)), 'x'), ...midden]), 1, reason: 'de voorkant stond er twee keer');
    });

    test('de voorkant nog eens, alleen meteen erna', () async {
      expect(await na([los(1), los(1), for (var i = 2; i <= 6; i++) los(i)]), 1);
      expect(await na([los(1), for (var i = 2; i <= 6; i++) los(i), los(1)]), 0);
    });
  });

  BoekjeMaker maker(BoekjeBron b, {bool origineel = true}) => BoekjeMaker(bron: b, knip: knipHier, origineel: origineel);

  test('je eigen persing met een heel boekje: elke scan één keer, zes tegelijk', () async {
    final bron = metBoekje();
    final standen = <int>[];
    final b = await maker(bron).maak(vraag, map, opStand: (b) => standen.add(b.er.length));
    expect(b.bladen.length, 16);
    expect(b.er.length, 16);
    expect(b.klaar, isTrue);
    expect(b.bron, 'mb:eigen');
    expect(b.breed, closeTo(1, .02));
    expect(bron.gevraagd.toSet().length, bron.gevraagd.length, reason: 'niets dubbel gehaald');
    expect(bron.gevraagd.where((u) => u.endsWith('.g')), isEmpty, reason: 'altijd het origineel');
    expect(bron.gevraagd.where((u) => u.endsWith('.v')).length, 9);
    expect(bron.hoogst, 6);
    expect(standen.first, 0, reason: 'het scherm hoort meteen hoeveel bladzijden er zijn');
    expect(standen.last, 16);
    expect((await Boekje.lees(map))!.er.length, 16);
    expect(map.listSync().where((f) => !f.path.endsWith('.jpg') && !f.path.endsWith('.json')), isEmpty);
  });

  group('een digitaal boekje', () {
    final hoogtes = <int>[], mappen = <Directory>[];
    List<Uint8List>? boek;
    var kanGroot = true;

    /// Zoals Windows het doet: van elke bladzijde een plaatje in de map.
    Future<List<File>?> lees(Uint8List pdf, Directory naar, int hoog) async {
      expect(pdf, [1, 2, 3]);
      hoogtes.add(hoog);
      mappen.add(naar);
      if (boek == null || (!kanGroot && hoogtes.length.isEven)) return null;
      return [for (final (i, b) in boek!.indexed) File('${naar.path}/$i.png')..writeAsBytesSync(b)];
    }

    late NepBron bron;
    setUp(() {
      hoogtes.clear();
      mappen.clear();
      kanGroot = true;
      boek = [for (var i = 0; i < 7; i++) plaat(70 + i, w: 160)];
      bron = metBoekje()
        ..digitale = const [(id: 'dig', pdf: 'boek.pdf', voor: 'dv')]
        ..data.addAll({'boek.pdf': Uint8List.fromList([1, 2, 3]), 'dv': plaat(1)});
    });
    BoekjeMaker m() => BoekjeMaker(bron: bron, knip: knipHier, pdf: lees);

    // Saber, 01-01-2027: "1. Ja 2. Ja". De kleine letters van "Take Care" waren op de scan vier puntjes hoog.
    test('DE KERN: gaat voor, ook bij een hele scan van de cd', () async {
      final standen = <int>[];
      final b = await m().maak(vraag, map, opStand: (b) => standen.add(b.er.length));
      expect((b.bron, b.klaar, b.bladen.length), ('pdf:dig', true, 8));
      expect(b.digitaal, isTrue);
      expect(b.er, {0, 1, 2, 3, 4, 5, 6});
      expect(b.scherp, b.er);
      expect(b.breed, closeTo(160 / 120, .01));
      expect(b.bladen.last, isNull);
      expect((standen.first, standen.last), (0, 7), reason: 'het scherm hoort meteen hoeveel bladzijden er zijn');
      expect(bron.gevraagd.where((u) => u == 'boek.pdf').length, 1);
      for (var i = 0; i < 7; i++) {
        final p = img.decodeJpg(Boekje.blad(map, i).readAsBytesSync())!;
        expect(lijktHoes(await hoesStukken(img.encodeJpg(p)), await hoesStukken(boek![i])), greaterThan(.95), reason: 'bladzijde $i');
      }
      expect(mappen.where((d) => d.existsSync()), isEmpty, reason: 'niets blijft in de tijdelijke map');
      expect((await Boekje.lees(map))!.digitaal, isTrue);
    });

    // "Thriller": de pdf van de winkel is een blaadje van vier, de cd heeft er vierentwintig (Saber, 02-01-2027).
    test('een blaadje van vier wint niet van het hele boekje van de cd', () async {
      boek = [for (var i = 0; i < 4; i++) plaat(70 + i)];
      final b = await m().maak(vraag, map);
      expect((b.bron, b.bladen.length, b.regel), ('mb:eigen', 16, kBoekjeRegel));
    });

    test('wel als die scan niet te lezen is', () async {
      boek = [for (var i = 0; i < 4; i++) plaat(70 + i)];
      bron.hoog.addAll({'d': 600, 'voor': 600, 'omslag': 600});
      expect((await m().maak(vraag, map)).bron, 'pdf:dig');
    });

    // "Feels Like Home": zeven digitale bladzijden van 1,33 breed zijn samen precies de twaalf van de cd.
    test('een brede bladzijde is een opengevouwen blad, en telt voor twee', () async {
      boek = [for (var i = 0; i < 6; i++) plaat(70 + i, w: 160)];
      expect((await m().maak(vraag, Directory('${map.path}/a'))).bron, 'pdf:dig');
      boek = [for (var i = 0; i < 5; i++) plaat(70 + i, w: 160)];
      expect((await m().maak(vraag, Directory('${map.path}/b'))).bron, 'mb:eigen');
    });

    test('een blad minder dan de cd is geen reden om de scan te nemen', () async {
      boek = [for (var i = 0; i < 14; i++) plaat(70 + i)];
      expect((await m().maak(vraag, map)).bron, 'pdf:dig');
    });

    test('wacht er iemand, dan meteen het digitale, en later nog eens kijken', () async {
      final b = await m().maak(vraag, map, haast: Haast(leest: true));
      expect((b.bron, b.regel), ('pdf:dig', kSamenRegel));
      expect(bron.bekeken, isEmpty);
    });

    test('zwijgt het archief over de scans, dan het digitale, en later nog eens kijken', () async {
      boek = [for (var i = 0; i < 4; i++) plaat(70 + i)];
      bron.stuk.add('persingen');
      final b = await m().maak(vraag, map);
      expect((b.bron, b.regel), ('pdf:dig', kSamenRegel));
    });

    test('blijft groter dan een scan: daar gaat het om', () async {
      bron.lijst = [];
      boek = [for (var i = 0; i < 4; i++) plaat(70 + i, w: 1600, h: 1600)];
      await m().maak(vraag, map);
      expect(hoogtes.last, kBesteHoogte);
      expect(img.decodeJpg(Boekje.blad(map, 2).readAsBytesSync())!.height, 1600);
    });

    test('twee bladzijden naast elkaar worden er twee', () async {
      bron.lijst = [];
      boek = [plaat(1), plaat(81, w: 240, rechts: 82), plaat(83, w: 240, rechts: 84), plaat(85)];
      final b = await m().maak(vraag, map);
      expect([for (final h in b.bladen) h!.helft.name], ['heel', 'links', 'rechts', 'links', 'rechts', 'heel']);
      expect(b.breed, closeTo(1, .02));
      final r = img.decodeJpg(Boekje.blad(map, 4).readAsBytesSync())!;
      expect(lijktHoes(await hoesStukken(img.encodeJpg(r)), await hoesStukken(plaat(84))), greaterThan(.95));
    });

    test('begint het met de omslag, dan staat de voorkant voor en de achterkant achter', () async {
      bron.lijst = [];
      boek = [plaat(90, w: 240, rechts: 1), plaat(81, w: 240, rechts: 82), plaat(83, w: 240, rechts: 84)];
      final b = await m().maak(vraag, map);
      expect([for (final h in b.bladen) h!.helft.name], ['rechts', 'links', 'rechts', 'links', 'rechts', 'links']);
    });

    test('een andere hoes, te weinig bladzijden of niet te lezen: de cd', () async {
      bron.data['dv'] = plaat(5);
      expect((await m().maak(vraag, Directory('${map.path}/a'))).bron, 'mb:eigen');
      bron.data['dv'] = plaat(1);
      boek = [plaat(70, w: 160), plaat(71, w: 160), plaat(72, w: 160)];
      expect((await m().maak(vraag, Directory('${map.path}/b'))).bron, 'mb:eigen');
      boek = null;
      expect((await m().maak(vraag, Directory('${map.path}/c'))).bron, 'mb:eigen');
      bron.data['boek.pdf'] = null;
      expect((await m().maak(vraag, Directory('${map.path}/d'))).bron, 'mb:eigen');
    });

    test('zonder hoes bij de uitgave telt de eerste bladzijde', () async {
      bron.digitale = const [(id: 'dig', pdf: 'boek.pdf', voor: '')];
      expect((await m().maak(vraag, Directory('${map.path}/a'))).bron, 'mb:eigen');
      boek![0] = plaat(1);
      expect((await m().maak(vraag, Directory('${map.path}/b'))).bron, 'pdf:dig');
    });

    test('wie geen pdf kan lezen vraagt er ook niet naar', () async {
      expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
      expect(bron.digitaalGevraagd, 0);
    });

    test('zwijgt het archief erover, dan de cd, en later nog eens kijken', () async {
      bron.stuk.add('digitaal');
      final b = await m().maak(vraag, map);
      expect((b.bron, b.klaar), ('mb:eigen', true));
      expect((await Boekje.lees(map))!.regel, lessThan(kBoekjeRegel));
      bron.perPersing.clear();
      await expectLater(m().maak(vraag, Directory('${map.path}/niets')), throwsA(isA<BoekjeStoring>()),
          reason: 'dat is geen "geen boekje"');
    });

    test('halverwege gestopt gaat de volgende keer verder', () async {
      await m().maak(vraag, map);
      final half = (await Boekje.lees(map))!.met(klaar: false, er: {}, scherp: {});
      for (var i = 0; i < 7; i++) {
        Boekje.blad(map, i).deleteSync();
      }
      await half.schrijf(map);
      final b = await m().maak(vraag, map);
      expect((b.bron, b.klaar, b.er.length), ('pdf:dig', true, 7));
    });

    test('lukt het groot niet, dan is het de volgende keer de cd', () async {
      kanGroot = false;
      final een = m();
      await expectLater(een.maak(vraag, map), throwsA(isA<BoekjeStoring>()));
      expect((await een.maak(vraag, map)).bron, 'mb:eigen');
      expect(bron.gevraagd.where((u) => u == 'boek.pdf').length, 1, reason: 'niet nog eens ophalen');
      expect(mappen.where((d) => d.existsSync()), isEmpty);
    });

    test('een boekje dat er al ligt: opnieuw met wat er gevonden is', () async {
      final oud = await maker(bron).maak(vraag, map), nieuw = Directory('${map.path}/nieuw');
      final een = m(), d = await een.digitaal(vraag);
      expect(d!.bron, 'pdf:dig');
      final b = await een.opnieuw(vraag, nieuw, oud: oud, oudMap: map, met: d);
      expect((b.bron, b.er.length), ('pdf:dig', 7));
      expect(bron.gevraagd.where((u) => u == 'boek.pdf').length, 1);
      bron.digitale = const [];
      expect(await een.digitaal(vraag), isNull);
    });
  });

  test('wie erop wacht krijgt eerst alles in het klein, dan de originelen', () async {
    final bron = metBoekje();
    final standen = <(int, int)>[];
    final b = await maker(bron).maak(vraag, map, haast: Haast(leest: true), opStand: (b) => standen.add((b.er.length, b.scherp.length)));
    expect(bron.gevraagd.where((u) => u.endsWith('.g')).length, 9);
    expect(bron.gevraagd.lastIndexWhere((u) => u.endsWith('.g')), lessThan(bron.gevraagd.indexWhere((u) => u.endsWith('.v'))));
    expect(standen, contains((16, 1)), reason: 'je kunt al bladeren');
    expect((b.er.length, b.scherp.length), (16, 16));
  });

  // Saber, 31-12-2026: "21" van Adele bleef wit. Twee originelen van 23 MB hielden de rustige stand meer dan een minuut bezet,
  // en openen veranderde daar niets aan. De lichte kopie van dezelfde bladzijde was er in 1,7 s.
  test('je opent het terwijl het stil klaargezet wordt: meteen alles in het klein', () async {
    final bron = metBoekje();
    for (var i = 0; i < 7; i++) {
      bron.traag['d$i.v'] = Completer();
    }
    final haast = Haast();
    var stand = 0;
    final klaar = maker(bron).maak(vraag, map, haast: haast, opStand: (b) => stand = b.er.length);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(stand, lessThan(16), reason: 'de originelen hangen');
    haast.leest();
    for (var i = 0; i < 100 && stand < 16; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(stand, 16, reason: 'je kunt bladeren terwijl de originelen nog onderweg zijn');
    for (final c in bron.traag.values) {
      c.complete();
    }
    final b = await klaar;
    expect((b.klaar, b.er.length, b.scherp.length), (true, 16, 16));
  });

  // Twee originelen hangen, het boekje gaat open, en van d3 komen de kopie en het origineel allebei binnen.
  Future<int> hoogteVanD3(NepBron bron, Future<void> Function() tussendoor, {Knipper knip = knipHier}) async {
    bron.data['d3.g'] = plaat(77, w: 120, rechts: 78, h: 60);
    bron.traag['d0.v'] = Completer();
    bron.traag['d1.v'] = Completer();
    final haast = Haast();
    final klaar = BoekjeMaker(bron: bron, knip: knip, origineel: true).maak(vraag, map, haast: haast);
    await tot(() => bron.gevraagd.contains('d0.v') && bron.gevraagd.contains('d1.v'));
    haast.leest();
    await tot(() => bron.gevraagd.contains('d3.g'));
    await tussendoor();
    final b = await klaar;
    final nr = [for (final (i, h) in b.bladen.indexed) if (h!.vol == 'd3.v') i].first;
    return img.decodeJpg(Boekje.blad(map, nr).readAsBytesSync())!.height;
  }

  void verder(NepBron bron) {
    bron.traag['d0.v']!.complete();
    bron.traag['d1.v']!.complete();
  }

  test('een kopie die later binnenkomt dan het origineel gaat er niet meer overheen', () async {
    final bron = metBoekje();
    bron.traag['d3.g'] = Completer();
    final hoog = await hoogteVanD3(bron, () async {
      verder(bron);
      await tot(() => bron.gevraagd.contains('d6.v'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      bron.traag['d3.g']!.complete();
    });
    expect(hoog, greaterThan(100), reason: 'het origineel is 120 hoog, de kopie 60');
  });

  test('een kopie die nog geknipt wordt als het origineel komt, schrijft niet als laatste', () async {
    final bron = metBoekje(), mes = Completer<void>();
    var bezig = false;
    final hoog = await hoogteVanD3(bron, () async {
      await tot(() => bezig);
      verder(bron);
      await tot(() => bron.gevraagd.contains('d6.v'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      mes.complete();
    }, knip: (scan, naar, hoog) async {
      if (identical(scan, bron.data['d3.g'])) {
        bezig = true;
        await mes.future;
      }
      return knipHier(scan, naar, hoog);
    });
    expect(hoog, greaterThan(100), reason: 'het origineel is 120 hoog, de kopie 60');
  });

  test('wie alleen naar de knop kijkt: ook eerst alles in het klein, maar de originelen rustig', () async {
    final bron = metBoekje();
    final standen = <(int, int)>[];
    await maker(bron).maak(vraag, map, haast: Haast(kijkt: true), opStand: (b) => standen.add((b.er.length, b.scherp.length)));
    expect(standen, contains((16, 1)));
    expect(bron.hoogstVol, 2);
  });

  test('een origineel dat te groot of kapot is: de kopie blijft, en het houdt op', () async {
    final bron = metBoekje()..data['d1.v'] = null;
    final b = await maker(bron).maak(vraag, map, haast: Haast(leest: true));
    expect((b.klaar, b.er.length, b.scherp.length), (true, 16, 16));
  });

  test('een toestel haalt alleen de kopieën van 1200', () async {
    final bron = metBoekje();
    await maker(bron, origineel: false).maak(vraag, map);
    expect(bron.gevraagd.where((u) => u.endsWith('.v')), isEmpty);
  });

  test('heeft je persing geen boekje, dan het volledigste met dezelfde hoes', () async {
    final bron = metBoekje();
    bron.perPersing['eigen'] = [scan('voor', ScanSoort.voor), scan('cd', ScanSoort.cd)];
    bron.data['cd.k'] = plaat(99);
    // Deze heeft er meer, maar een andere hoes.
    bron.perPersing['anders'] = [
      scan('vreemd', ScanSoort.voor),
      for (var i = 0; i < 7; i++) scan('d$i', ScanSoort.boekje),
      for (var i = 0; i < 6; i++) scan('los$i', ScanSoort.boekje),
    ];
    bron.data['vreemd.k'] = plaat(5);
    bron.perPersing['klein'] = [scan('voor', ScanSoort.voor), for (var i = 0; i < 3; i++) scan('d$i', ScanSoort.boekje)];
    bron.perPersing['groot'] = [scan('voor', ScanSoort.voor), for (var i = 0; i < 6; i++) scan('d$i', ScanSoort.boekje)];
    for (var i = 0; i < 6; i++) {
      bron.data['los$i.k'] = plaat(200 + i);
    }
    bron.lijst = [
      (id: 'eigen', eigen: true, aantal: 2, groep: 'g'),
      (id: 'anders', eigen: false, aantal: 14, groep: 'g'),
      (id: 'klein', eigen: false, aantal: 4, groep: 'g'),
      (id: 'groot', eigen: false, aantal: 7, groep: 'g'),
    ];
    final b = await maker(bron).maak(vraag, map);
    expect(b.bron, 'mb:groot');
    expect(b.bladen.length, 14);
  });

  // Gemeten op 31-12-2026: van Hélène Ségara leek de voorkant bij je eigen persing niet op je hoes (.42), en die van de persing
  // met het boekje wel (.99). De app keek alleen naar de eerste.
  test('je eigen persing heeft een vreemde voorkant: je hoes telt ook', () async {
    final bron = metBoekje(dubbel: 4);
    bron.data['raar.k'] = plaat(5);
    bron.perPersing['b'] = bron.perPersing['eigen']!;
    bron.perPersing['eigen'] = [scan('raar', ScanSoort.voor)];
    bron.lijst = [(id: 'eigen', eigen: true, aantal: 7, groep: 'g'), (id: 'b', eigen: false, aantal: 8, groep: 'g')];
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:b');
  });

  // "Legend" van Bob Marley, 31-12-2026: dezelfde hoes, iets krapper gescand. Zonder speling leek die maar .65, met .93.
  test('dezelfde hoes met een andere uitsnede telt ook, een andere hoes niet', () async {
    final groot = img.decodeJpg(plaat(1, w: 240, h: 240))!;
    final krap = img.encodeJpg(img.copyCrop(groot, x: 38, y: 2, width: 200, height: 200), quality: 95);
    for (final (voorkant, bladen) in [(krap, 16), (plaat(5), 0)]) {
      final bron = metBoekje();
      bron.data['ander.k'] = bron.data['ander.g'] = bron.data['ander.v'] = voorkant;
      bron.perPersing['b'] = [scan('ander', ScanSoort.voor), ...bron.perPersing['eigen']!.skip(2)];
      bron.lijst = [(id: 'b', eigen: false, aantal: 9, groep: 'g')];
      final b = await maker(bron).maak(vraag, Directory('${map.path}/$bladen')..createSync());
      expect(b.bladen.length, bladen);
    }
  });

  test('is de voorkant een dubbele scan, dan telt de rechterhelft', () async {
    for (final (rechts, bladen) in [(1, 16), (5, 0)]) {
      final bron = metBoekje();
      bron.data['open.k'] = bron.data['open.g'] = bron.data['open.v'] = plaat(2, w: 240, rechts: rechts);
      bron.perPersing['b'] = [scan('open', ScanSoort.voor), ...bron.perPersing['eigen']!.skip(2)];
      bron.lijst = [(id: 'b', eigen: false, aantal: 8, groep: 'g')];
      final b = await maker(bron).maak(vraag, Directory('${map.path}/$bladen')..createSync());
      expect(b.bladen.length, bladen);
    }
  });

  // Gala en HIStory, 31-12-2026: de bewaarde lijst van augustus noemde één scan, ondertussen staan er zeven en dertig.
  test('niets gevonden met een oud antwoord: één keer vers vragen', () async {
    final bron = metBoekje()..verouderd = true;
    final b = await maker(bron).maak(vraag, map);
    expect((b.bron, b.bladen.length), ('mb:eigen', 16));
    expect(bron.rondes, 2);
  });

  test('niets gevonden met een vers antwoord: niet nog eens', () async {
    final bron = metBoekje()..lijst = [];
    expect((await maker(bron).maak(vraag, map)).bestaat, isFalse);
    expect(bron.rondes, 1);
  });

  test('"geen boekje" van vóór deze regels telt niet meer', () async {
    await Boekje.geen(DateTime.now()).schrijf(map);
    final f = File('${map.path}${Platform.pathSeparator}boekje.json');
    expect(await Boekje.lees(map), isNotNull);
    // 2: toen keek de app bij Discogs naar één uitgave. 7: toen telde het boekje bij een andere hoes niet (02-01-2027).
    for (final oud in [null, 2, 7]) {
      f.writeAsStringSync(jsonEncode((jsonDecode(f.readAsStringSync()) as Map)..['regel'] = oud));
      expect(await Boekje.lees(map), isNull);
    }
    // Van na die regel wel: anders zoekt de pc voor honderden albums telkens opnieuw.
    f.writeAsStringSync(jsonEncode((jsonDecode(f.readAsStringSync()) as Map)..['regel'] = kZoekRegel));
    expect((await Boekje.lees(map))!.bestaat, isFalse);
  });

  test('een klein eigen boekje wint van een even groot van een ander', () async {
    final bron = metBoekje(dubbel: 2);
    bron.perPersing['b'] = bron.perPersing['eigen']!;
    bron.lijst = [(id: 'eigen', eigen: true, aantal: 4, groep: 'g'), (id: 'b', eigen: false, aantal: 9, groep: 'g')];
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
  });

  test('je eigen persing is heel: naar de andere wordt niet gekeken', () async {
    final bron = metBoekje();
    bron.lijst = [...bron.lijst, (id: 'b', eigen: false, aantal: 30, groep: 'g')];
    await maker(bron).maak(vraag, map);
    expect(bron.bekeken, ['eigen']);
  });

  test('twee eigen persingen: de volste, ook als die eerst kwam', () async {
    final bron = metBoekje(dubbel: 2);
    bron.perPersing['b'] = bron.perPersing['eigen']!.take(3).toList();
    bron.lijst = [(id: 'eigen', eigen: true, aantal: 4, groep: 'g'), (id: 'b', eigen: true, aantal: 3, groep: 'g')];
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
  });

  test('geen boekje: onthouden, en een maand niet opnieuw zoeken', () async {
    final bron = NepBron([(id: 'eigen', eigen: true, aantal: 1, groep: 'g')], {
      'eigen': [scan('voor', ScanSoort.voor)]
    }, {'voor.k': plaat(1)});
    final b = await maker(bron).maak(vraag, map);
    expect(b.bestaat, isFalse);
    final terug = (await Boekje.lees(map))!;
    expect(terug.bestaat, isFalse);
    expect(terug.verlopen(DateTime.now()), isFalse);
    expect(terug.verlopen(DateTime.now().add(const Duration(days: 31))), isTrue);
  });

  test('een storing is geen "geen boekje"', () async {
    for (final waar in ['persingen', 'eigen', 'voor.k']) {
      final bron = metBoekje()..stuk.add(waar);
      await expectLater(maker(bron).maak(vraag, map), throwsA(isA<BoekjeStoring>()), reason: waar);
      expect(await Boekje.lees(map), isNull, reason: waar);
    }
  });

  test('één persing die niet antwoordt houdt de andere niet tegen', () async {
    final bron = metBoekje();
    bron.lijst = [(id: 'zwijgt', eigen: true, aantal: 9, groep: 'g'), (id: 'eigen', eigen: false, aantal: 9, groep: 'g')];
    bron.stuk.add('zwijgt');
    final b = await maker(bron).maak(vraag, map);
    expect((b.bestaat, b.bron), (true, 'mb:eigen'));
  });

  test('halverwege geen lijn meer: later verder waar het bleef', () async {
    final bron = metBoekje()..stuk.addAll(['d5.v', 'd6.v']);
    await expectLater(maker(bron).maak(vraag, map), throwsA(isA<BoekjeStoring>()));
    final half = (await Boekje.lees(map))!;
    expect(half.klaar, isFalse);
    expect(half.er.length, 12);
    bron
      ..stuk.clear()
      ..gevraagd.clear();
    final b = await maker(bron).maak(vraag, map);
    expect(b.klaar, isTrue);
    expect(b.er.length, 16);
    expect(bron.gevraagd.toSet(), {'d5.v', 'd6.v'}, reason: 'alleen wat ontbrak');
  });

  test('een kapot origineel: dan de kopie van 1200, en anders blijft die bladzijde leeg', () async {
    final bron = metBoekje();
    bron.data['d1.v'] = Uint8List.fromList(List.filled(4000, 37));
    bron.data['d2.v'] = null;
    bron.data['d3.v'] = null;
    bron.data['d3.g'] = null;
    final b = await maker(bron).maak(vraag, map);
    expect(b.klaar, isTrue);
    expect(b.er.length, 14);
    expect(b.bladen.where((x) => x == null).length, 2);
    expect((await Boekje.lees(map))!.bladen.where((x) => x == null).length, 2);
  });

  test('een persing zonder scan van de voorkant krijgt de hoes van je album', () async {
    final bron = metBoekje();
    bron.perPersing['eigen']!.removeAt(0);
    final b = await maker(bron).maak(vraag, map);
    expect(b.er, contains(0));
    expect(b.bladen.length, 16);
  });

  test('Discogs alleen als het archief niets heeft, en dan enkel losse pagina\'s', () async {
    final bron = metBoekje();
    bron.bijDiscogs = [
      scan('voor', ScanSoort.voor),
      for (var i = 0; i < 7; i++) scan('los$i', ScanSoort.boekje),
      scan('d0', ScanSoort.boekje),
    ];
    for (var i = 0; i < 7; i++) {
      for (final s in ['k', 'g', 'v']) {
        bron.data['los$i.$s'] = plaat(300 + i);
      }
    }
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
    map.deleteSync(recursive: true);
    map.createSync();
    bron.lijst = [];
    final b = await maker(bron).maak(vraag, map);
    expect(b.bron, 'discogs:77');
    expect(b.bladen.length, 8);
    expect(b.bladen.every((x) => x!.helft == Helft.heel), isTrue, reason: 'een dubbele van 600 punten is 300 per bladzijde');
  });

  group('Discogs: de andere persingen van dezelfde plaat', () {
    /// [bladen] losse bladzijden met een eigen voorkant.
    List<ScanAdres> losse(NepBron bron, String naam, int bladen, {int voorkant = 1}) {
      void zet(String n, int zaad) {
        for (final s in ['k', 'g', 'v']) {
          bron.data['$n.$s'] = plaat(zaad);
        }
      }

      zet('$naam-voor', voorkant);
      for (var i = 0; i < bladen; i++) {
        zet('$naam-$i', 300 + naam.hashCode % 1000 + i);
      }
      return [
        scan('$naam-voor', ScanSoort.voor),
        for (var i = 0; i < bladen; i++) scan('$naam-$i', ScanSoort.boekje),
      ];
    }

    late NepBron bron;
    setUp(() => bron = metBoekje()..lijst = []);

    // Dave – 20 Ans De Carrière (01-01-2027): de app koos de doos met drie cd's, met vijf bladzijden. Het hele boekje stond
    // bij de losse cd.
    test('DE KERN: te weinig bladzijden bij jouw uitgave, het hele boekje bij een andere', () async {
      bron.bijDiscogs = losse(bron, 'doos', 4);
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 15)};
      final b = await maker(bron).maak(vraag, map);
      expect(b.bron, 'discogs:88');
      expect(b.bladen.length, 16);
      expect(bron.nietGevraagd, ['77'], reason: 'je eigen uitgave niet nog eens');
    });

    test('staat er een andere plaat bij jouw album, dan beslist de hoes', () async {
      bron
        ..jouwDiscogs = false
        ..bijDiscogs = losse(bron, 'doos', 11, voorkant: 9);
      expect((await maker(bron).maak(vraag, map)).bestaat, isFalse);
      map.deleteSync(recursive: true);
      map.createSync();
      bron.bijDiscogs = losse(bron, 'doos', 11);
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:77');
      map.deleteSync(recursive: true);
      map.createSync();
      expect((await maker(bron).maak(const BoekjeVraag(artiest: 'Iemand', album: 'Iets'), map)).bestaat, isFalse, reason: 'geen hoes, geen bewijs');
    });

    test('ook als er bij jouw uitgave niets staat', () async {
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 9)};
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:88');
      expect(bron.nietGevraagd, [null]);
    });

    test('een andere hoes is een andere plaat', () async {
      bron.bijDiscogs = losse(bron, 'doos', 4);
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 15, voorkant: 9)};
      expect((await maker(bron).maak(vraag, map)).bestaat, isFalse);
    });

    test('zonder voorkant is er niets te vergelijken: dan niet', () async {
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 15)..removeAt(0)};
      expect((await maker(bron).maak(vraag, map)).bestaat, isFalse);
    });

    test('het volledigste wint, en jouw uitgave bij gelijk', () async {
      bron.bijDiscogs = losse(bron, 'doos', 6);
      bron.andereBijDiscogs = {'88': losse(bron, 'a', 9), '99': losse(bron, 'b', 15), '66': losse(bron, 'c', 11)};
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:99');
      map.deleteSync(recursive: true);
      map.createSync();
      bron.andereBijDiscogs = {'88': losse(bron, 'a', 6)};
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:77');
    });

    test('jouw uitgave is heel: naar de andere wordt niet gekeken', () async {
      bron.bijDiscogs = losse(bron, 'doos', 11);
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 15)};
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:77');
      expect(bron.nietGevraagd, isEmpty);
    });

    test('hoogstens drie andere: elke vraag telt mee in wat Discogs per minuut toelaat', () async {
      bron.andereBijDiscogs = {for (var i = 0; i < 6; i++) '$i': losse(bron, 'p$i', 2)};
      await maker(bron).maak(vraag, map);
      expect(bron.bekeken, ['discogs:0', 'discogs:1', 'discogs:2']);
    });

    test('antwoordt een andere niet en is er verder niets, dan is het geen "geen boekje"', () async {
      bron.bijDiscogs = losse(bron, 'doos', 4);
      bron.andereBijDiscogs = {'88': losse(bron, 'cd', 15)};
      bron.stuk.add('88');
      await expectLater(maker(bron).maak(vraag, map), throwsA(isA<BoekjeStoring>()));
      bron.bijDiscogs = losse(bron, 'doos', 6);
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:77', reason: 'wat er wel is, telt');
    });
  });

  test('DE KERN: opnieuw samenstellen haalt niet nog eens wat er al ligt', () async {
    final bron = metBoekje();
    for (final s in ['k', 'g', 'v']) {
      bron.data['cd.$s'] = plaat(77, w: 150, h: 150);
    }
    bron.perPersing['eigen']!.insert(3, scan('cd', ScanSoort.boekje));
    final maker = BoekjeMaker(bron: bron, knip: knipHier);
    const v = BoekjeVraag(artiest: 'A', album: 'B');
    final oudMap = Directory('${map.path}/oud'), nieuwMap = Directory('${map.path}/nieuw');
    final oud = await maker.maak(v, oudMap);
    expect(oud.bladen.any((x) => x?.gewoon == 'cd.g'), isTrue);
    // Nu ziet de app dat dit de cd is.
    bron.perPersing['eigen']![3] = scan('cd', ScanSoort.cd);
    bron.gevraagd.clear();
    nieuwMap.createSync();
    File('${nieuwMap.path}/17.jpg').writeAsStringSync('van een vorige poging');
    final nieuw = await maker.opnieuw(v, nieuwMap, oud: oud, oudMap: oudMap);
    expect(nieuw.klaar, isTrue);
    expect(nieuw.bladen.any((x) => x?.gewoon == 'cd.g'), isFalse);
    expect(nieuw.er.length, oud.er.length - 1);
    expect(bron.gevraagd.where((u) => !u.endsWith('.k')), isEmpty);
    for (final i in nieuw.er) {
      final j = oud.bladen.indexOf(nieuw.bladen[i]);
      expect(Boekje.blad(nieuwMap, i).readAsBytesSync(), Boekje.blad(oudMap, j).readAsBytesSync());
    }
    expect((await Boekje.lees(nieuwMap))!.er, nieuw.er);
    expect(File('${nieuwMap.path}/17.jpg').existsSync(), isFalse);
    expect(Boekje.blad(oudMap, 0).existsSync(), isTrue, reason: 'het oude blijft tot het nieuwe er staat');
  });

  // "Can't Take Me Home" van P!nk (Saber, 02-01-2027): het boekje was heel, maar elke bladzijde was 150 punten hoog. Scherper
  // maken gaf strepen in plaats van letters. Op het Internet Archive stond hetzelfde boekje op 5600.
  group('een boekje zo klein als een postzegel', () {
    /// Je eigen persing is heel, maar elke scan is [hoog] punten.
    NepBron klein({int hoog = 150}) {
      final b = metBoekje();
      for (final s in ['voor', 'omslag', 'd']) {
        b.hoog[s] = hoog;
      }
      return b;
    }

    /// Dezelfde plaat ergens anders, met [n] losse bladzijden na de voorkant.
    List<ScanAdres> elders(NepBron b, String naam, int n, {int voor = 1, int hoog = 2800}) {
      b.hoog[naam] = hoog;
      for (final s in ['k', 'g', 'v']) {
        b.data['$naam-voor.$s'] = plaat(voor);
        for (var i = 0; i < n; i++) {
          b.data['$naam-$i.$s'] = plaat(200 + i);
        }
      }
      return [scan('$naam-voor', ScanSoort.voor), for (var i = 0; i < n; i++) scan('$naam-$i', ScanSoort.boekje)];
    }

    test('DE KERN: dan komt het van wie de cd helemaal inscande', () async {
      final bron = klein();
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      final b = await maker(bron).maak(vraag, map);
      expect((b.bron, b.bladen.length, b.er.length), ('ia:Pink', 16, 16));
      expect(b.bladen[1]!.vol, 'ia-0.v', reason: 'ook een losse bladzijde uit het origineel');
    });

    test('is je boekje scherp, dan wordt er niet verder gezocht', () async {
      final bron = metBoekje();
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      final b = await maker(bron).maak(vraag, map);
      expect((b.bron, bron.inscansGevraagd), ('mb:eigen', 0));
    });

    test('van 600 punten is ook nog klein', () async {
      final bron = klein(hoog: 600);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      expect((await maker(bron).maak(vraag, map)).bron, 'ia:Pink');
    });

    test('met een andere hoes is het een andere plaat', () async {
      final bron = klein();
      bron.ingescand = {'fout': elders(bron, 'fout', 15, voor: 9), 'goed': elders(bron, 'goed', 15)};
      expect((await maker(bron).maak(vraag, map)).bron, 'ia:goed');
      bron.ingescand.remove('goed');
      expect((await maker(bron).opnieuw(vraag, Directory('${map.path}/n'), oud: Boekje.geen(DateTime.now()), oudMap: map)).bron, 'mb:eigen');
    });

    test('een half boekje is geen ruil waard, een blad minder wel', () async {
      final bron = klein();
      bron.ingescand = {'half': elders(bron, 'half', 7)};
      expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
      bron.ingescand = {'bijna': elders(bron, 'bijna', 13)};
      expect((await maker(bron).opnieuw(vraag, Directory('${map.path}/n'), oud: Boekje.geen(DateTime.now()), oudMap: map)).bron, 'ia:bijna');
    });

    test('heeft het archief met hoezen niets, dan ook; Discogs hoeft dan niet', () async {
      final bron = klein()..lijst = [];
      bron.ingescand = {'Pink': elders(bron, 'ia', 9)};
      final b = await maker(bron).maak(vraag, map);
      expect((b.bron, b.bladen.length, bron.nietGevraagd.length), ('ia:Pink', 10, 0));
    });

    // Saber, 02-01-2027: MAYHEM van Lady Gaga met de gekleurde hoes. Daarvan is maar één bladzijde gescand; bij de gewone hoes
    // staat het hele boekje, in 2800 punten. De app zei "geen boekje".
    group('jouw hoes heeft geen boekje, een andere hoes van hetzelfde album wel:', () {
      /// Bij jouw hoes alleen de voorkant en [mijn] bladzijden; 'gewoon' heeft een andere voorkant en het hele boekje.
      NepBron mayhem({int mijn = 1, int gewoon = 11, String groep = 'g', int hoogMijn = 2800}) {
        final bron = klein(hoog: hoogMijn);
        bron.perPersing['eigen'] = elders(bron, 'mijn', mijn, hoog: hoogMijn);
        bron.perPersing['gewoon'] = elders(bron, 'gewoon', gewoon, voor: 9);
        bron.lijst = [
          (id: 'eigen', eigen: true, aantal: mijn + 1, groep: 'g'),
          (id: 'gewoon', eigen: false, aantal: gewoon + 1, groep: groep),
        ];
        return bron;
      }

      test('DE KERN: dan krijg je dat boekje, met jouw hoes voorop', () async {
        final b = await maker(mayhem()).maak(vraag, map);
        expect((b.bron, b.bladen.length, b.er.length, b.regel), ('mb:gewoon', 12, 12, kBoekjeRegel));
        expect((b.bladen[0]!.vol, b.bladen[1]!.vol), ('', 'gewoon-0.v'));
        expect(img.decodeJpg(Boekje.blad(map, 0).readAsBytesSync())!.getPixel(10, 10).r,
            closeTo(img.decodeJpg(plaat(1))!.getPixel(10, 10).r, 12));
      });

      test('ook als jouw hoes alleen bij een derde uitgave staat, zonder boekje', () async {
        final bron = mayhem();
        bron.perPersing['kaal'] = elders(bron, 'kaal', 0);
        bron.lijst = [
          (id: 'gewoon', eigen: false, aantal: 12, groep: 'g'),
          (id: 'kaal', eigen: false, aantal: 1, groep: 'g'),
        ];
        expect((await maker(bron).kies(vraag)).bron, 'mb:gewoon');
      });

      test('staat jouw hoes bij geen enkele uitgave, dan is niet bewezen dat het jouw album is', () async {
        final bron = mayhem();
        bron.perPersing['eigen'] = elders(bron, 'vreemd', 1, voor: 8);
        expect((await maker(bron).kies(vraag)).bestaat, isFalse);
      });

      test('een ander album met dezelfde naam telt niet', () async {
        expect((await maker(mayhem(groep: 'ander')).kies(vraag)).bestaat, isFalse);
        expect((await maker(mayhem(groep: '')).kies(vraag)).bestaat, isFalse);
      });

      test('een boekje bij jouw eigen hoes gaat voor zolang je het kunt lezen', () async {
        expect((await maker(mayhem(mijn: 9, gewoon: 15, hoogMijn: 1000)).kies(vraag)).bron, 'mb:eigen');
        expect((await maker(mayhem(mijn: 9, gewoon: 15, hoogMijn: 600)).kies(vraag)).bron, 'mb:gewoon');
      });

      test('een half boekje bij een andere hoes is geen ruil waard', () async {
        expect((await maker(mayhem(gewoon: 5)).kies(vraag)).bestaat, isFalse);
        expect((await maker(mayhem(mijn: 15, gewoon: 9, hoogMijn: 600)).kies(vraag)).bron, 'mb:eigen');
      });

      test('ook in plaats van kleine foto\'s bij Discogs', () async {
        final bron = mayhem();
        bron.bijDiscogs = elders(bron, 'cogs', 11, hoog: 600);
        expect((await maker(bron).kies(vraag)).bron, 'mb:gewoon');
      });

      test('zwijgt het archief bij het nakijken van je hoes, dan is het geen "geen boekje"', () async {
        final bron = mayhem()..stuk.add('mijn-voor.k');
        await expectLater(maker(bron).kies(vraag), throwsA(isA<BoekjeStoring>()));
      });

      test('de pc kijkt elk oud "geen boekje" opnieuw na', () async {
        await Boekje.geen(DateTime.now()).met(regel: 7).schrijf(map);
        expect(await Boekje.lees(map), isNull);
      });
    });

    test('zonder eigen hoes telt alleen precies dezelfde artiest', () async {
      const zonder = BoekjeVraag(artiest: 'Iemand', album: 'Iets', mbid: 'eigen');
      final bron = klein()..inscanZeker = false;
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      expect((await maker(bron).maak(zonder, map)).bron, 'mb:eigen');
      bron.inscanZeker = true;
      expect((await maker(bron).opnieuw(zonder, Directory('${map.path}/n'), oud: Boekje.geen(DateTime.now()), oudMap: map)).bron, 'ia:Pink');
    });

    test('zwijgt het Internet Archive, dan heb je het kleine nog', () async {
      for (final stuk in ['inscans', 'Pink']) {
        final bron = klein()..stuk.add(stuk);
        bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
        final b = await maker(bron).maak(vraag, Directory('${map.path}/$stuk')..createSync());
        expect((b.bron, b.regel), ('mb:eigen', kSamenRegel), reason: 'en de pc kijkt later nog eens');
      }
    });

    test('is MusicBrainz druk, dan hoeft dit daar niet op te wachten', () async {
      final bron = klein()..stuk.addAll(['persingen', 'digitaal']);
      bron.bijDiscogs = elders(bron, 'cogs', 15, hoog: 600);
      await expectLater(maker(bron).maak(vraag, map), throwsA(isA<BoekjeStoring>()), reason: 'Discogs is pas de laatste keuze');
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      final b = await maker(bron).maak(vraag, map);
      expect((b.bron, b.er.length, b.regel), ('ia:Pink', 16, kSamenRegel), reason: 'of er een digitaal is, ziet de pc later');
    });

    test('scande niemand hem in, dan de scherpste andere persing', () async {
      final bron = klein();
      bron.perPersing['groter'] = elders(bron, 'groter', 15, hoog: 600);
      bron.lijst = [...bron.lijst, (id: 'groter', eigen: false, aantal: 16, groep: 'g')];
      expect((await maker(bron).maak(vraag, map)).bron, 'mb:groter');
    });

    test('of Discogs, maar alleen als dat echt scheelt', () async {
      final bron = klein();
      bron.bijDiscogs = elders(bron, 'cogs', 15, hoog: 600);
      expect((await maker(bron).maak(vraag, map)).bron, 'discogs:77');
      for (final n in ['voor', 'omslag', 'd']) {
        bron.hoog[n] = 520;
      }
      expect((await maker(bron).opnieuw(vraag, Directory('${map.path}/n'), oud: Boekje.geen(DateTime.now()), oudMap: map)).bron, 'mb:eigen');
    });

    test('is het bij wie hem inscande amper scherper, dan blijft je eigen persing', () async {
      final bron = klein(hoog: 1400);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15, hoog: 1600)};
      expect((await maker(bron).kies(vraag)).bron, 'mb:eigen');
    });

    test('een andere persing die amper scherper is, of maar half, is geen ruil waard', () async {
      for (final (naam, n, hoog) in [('amper', 15, 1600), ('half', 7, 2800), ('bladMinder', 13, 2800)]) {
        final bron = klein(hoog: 1400);
        bron.perPersing[naam] = elders(bron, naam, n, hoog: hoog);
        bron.lijst = [...bron.lijst, (id: naam, eigen: false, aantal: 16, groep: 'g')];
        expect((await maker(bron).kies(vraag)).bron, 'mb:eigen', reason: naam);
      }
    });

    // Saber, 02-01-2027: "zorg ervoor dat de app altijd de beste kwaliteit kiest die er bestaat".
    test('ook van een goed boekje krijg je het scherpste dat er bestaat', () async {
      final bron = klein(hoog: 1400);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      final b = await maker(bron).maak(vraag, map);
      expect((b.bron, b.regel), ('ia:Pink', kBoekjeRegel));
      bron.ingescand = {};
      bron.perPersing['groter'] = elders(bron, 'groter', 15);
      bron.lijst = [...bron.lijst, (id: 'groter', eigen: false, aantal: 16, groep: 'g')];
      expect((await maker(bron).kies(vraag)).bron, 'mb:groter');
    });

    test('wacht je erop, dan eerst wat er is als je dat kunt lezen; de pc zoekt het scherpste erna', () async {
      final bron = klein(hoog: 1400);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      for (final haast in [Haast(leest: true), Haast(kijkt: true)]) {
        final plek = Directory('${map.path}/${haast.nu}')..createSync();
        final b = await maker(bron).maak(vraag, plek, haast: haast);
        expect((b.bron, b.regel, bron.inscansGevraagd), ('mb:eigen', kSamenRegel, 0));
      }
      for (final n in ['voor', 'omslag', 'd']) {
        bron.hoog[n] = 150;
      }
      final b = await maker(bron).maak(vraag, map, haast: Haast(leest: true));
      expect((b.bron, b.regel), ('ia:Pink', kBoekjeRegel), reason: 'op een postzegel zit niemand te wachten');
    });

    test('een toestel zonder pc neemt genoegen met wat te lezen is', () async {
      final bron = klein(hoog: 1000);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      final b = await maker(bron, origineel: false).maak(vraag, map);
      expect((b.bron, b.bladen[1]!.vol.endsWith('.g')), ('mb:eigen', true));
    });

    test('is de maat niet te zien, dan verandert er niets', () async {
      final bron = klein(hoog: 0);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
      expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
    });

    test('wat in de plaats komt moet bewijzen dat het scherper is; heb je niets, dan hoeft dat niet', () async {
      final bron = klein(hoog: 1400);
      bron.ingescand = {'Pink': elders(bron, 'ia', 15, hoog: 0)};
      bron.perPersing['ander'] = elders(bron, 'ander', 15, hoog: 0);
      bron.lijst = [...bron.lijst, (id: 'ander', eigen: false, aantal: 16, groep: 'g')];
      final b = await maker(bron).kies(vraag);
      expect((b.bron, b.regel), ('mb:eigen', kSamenRegel), reason: 'en later kijkt de pc nog eens');
      bron.lijst = [];
      expect((await maker(bron).kies(vraag)).bron, 'ia:Pink');
    });

    group('en het lag er al:', () {
      late NepBron bron;
      var hoog = 150, hoogNieuw = 2200;
      setUp(() {
        bron = metBoekje();
        (hoog, hoogNieuw) = (150, 2200);
      });
      BoekjeDienst dienst() => BoekjeDienst(
          map: () => map,
          maker: BoekjeMaker(bron: bron, knip: knipHier, pdf: (_, __, ___) async => null),
          hoogteVan: (f) async => f.path.contains('.nieuw') ? hoogNieuw : hoog);
      Directory plek(BoekjeVraag v) => Directory('${map.path}${Platform.pathSeparator}${v.sleutel}');

      /// Van vóór de nieuwe regel: toen keek niemand hoe scherp het was.
      Future<Boekje> eerst(BoekjeVraag v, {NepBron? met}) async {
        final b = (await maker(met ?? bron).maak(v, plek(v))).met(regel: kScanRegel - 1);
        await b.schrijf(plek(v));
        for (final s in ['voor', 'omslag', 'd']) {
          bron.hoog[s] = hoog;
        }
        bron
          ..bekeken.clear()
          ..rondes = 0;
        return b;
      }

      Future<Boekje> na(BoekjeVraag v) async {
        await dienst().keur(v);
        return (await Boekje.lees(plek(v)))!;
      }

      test('DE KERN: de pc wisselt het om', () async {
        await eerst(vraag);
        bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
        expect(await dienst().verdacht(vraag), isTrue, reason: 'en begint ermee');
        final b = await na(vraag);
        expect((b.bron, b.er.length, b.regel, b.klaar), ('ia:Pink', 16, kBoekjeRegel, true));
      });

      test('een scherp boekje blijft, zonder iets te vragen', () async {
        hoog = 2800;
        await eerst(vraag);
        bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
        expect(await dienst().verdacht(vraag), isFalse);
        final b = await na(vraag);
        expect((b.bron, b.regel, bron.rondes, bron.inscansGevraagd), ('mb:eigen', kBoekjeRegel, 0, 0));
      });

      test('bestaat er niets scherpers, dan blijft het staan en wordt er niets opgehaald', () async {
        hoog = 600;
        final was = await eerst(vraag);
        bron.gevraagd.clear();
        expect(await dienst().verdacht(vraag), isFalse);
        final b = await na(vraag);
        expect((b.bron, b.regel, b.versie), ('mb:eigen', kBoekjeRegel, was.versie));
        expect(bron.gevraagd.where((u) => !u.endsWith('.k')), isEmpty);
      });

      test('is dezelfde scan groter dan wat er ligt, dan komt elke bladzijde opnieuw', () async {
        hoog = 1400;
        final was = await eerst(vraag);
        for (final s in ['voor', 'omslag', 'd']) {
          bron.hoog[s] = 2800;
        }
        bron.gevraagd.clear();
        final b = await na(vraag);
        expect((b.bron, b.er.length, b.regel, b.versie == was.versie), ('mb:eigen', was.er.length, kBoekjeRegel, false));
        expect({for (final h in b.bladen.nonNulls) h.vol}.difference({...bron.gevraagd, ''}), isEmpty);
      });

      // Saber, 02-01-2027: bewaar de boekjes op volle grootte. MAYHEM lag er op 2200, de scan is 2824 hoog.
      test('ook een boekje dat op 2200 bewaard werd, komt opnieuw als de scan groter is', () async {
        (hoog, hoogNieuw) = (2200, 2824);
        final was = await eerst(vraag);
        for (final s in ['voor', 'omslag', 'd']) {
          bron.hoog[s] = 2824;
        }
        final b = await na(vraag);
        expect((b.bron, b.regel, b.versie == was.versie), ('mb:eigen', kBoekjeRegel, false));
      });

      test('een goed boekje gaat er geen bladzijde op achteruit voor wat scherpte', () async {
        hoog = 1400;
        await eerst(vraag);
        bron.ingescand = {'Pink': elders(bron, 'ia', 13)};
        expect((await na(vraag)).bron, 'mb:eigen');
      });

      test('is het nieuwe in het echt niet scherper, dan blijft het oude', () async {
        hoogNieuw = 160;
        await eerst(vraag);
        bron.ingescand = {'Pink': elders(bron, 'ia', 17)};
        final b = await na(vraag);
        expect((b.bron, b.regel), ('mb:eigen', kBoekjeRegel));
      });

      test('had je er geen, dan krijg je het nu', () async {
        final leeg = metBoekje()..lijst = [];
        await eerst(vraag, met: leeg);
        bron
          ..lijst = []
          ..ingescand = {'Pink': elders(bron, 'ia', 9)};
        final d = dienst();
        expect(await d.kijk(vraag), isNull, reason: 'dus de ronde zoekt het alsof het er nooit was');
        await d.zorg(vraag, '');
        final b = (await Boekje.lees(plek(vraag)))!;
        expect((b.bron, b.er.length), ('ia:Pink', 10));
      });

      test('is MusicBrainz druk, dan gaat het wisselen toch door', () async {
        await eerst(vraag);
        bron.stuk.addAll(['persingen', 'digitaal']);
        await expectLater(na(vraag), throwsA(isA<BoekjeStoring>()));
        bron.ingescand = {'Pink': elders(bron, 'ia', 15)};
        final b = await na(vraag);
        expect((b.bron, b.er.length, b.regel), ('ia:Pink', 16, kSamenRegel));
      });

      // Jon Secada (Saber, 02-01-2027): 594 punten bij Discogs, 700 in het archief met hoezen, en dat was veel scherper.
      test('een even hoge scan van ergens anders is scherper dan die van Discogs', () async {
        (hoog, hoogNieuw) = (594, 600);
        final discogs = metBoekje()..lijst = [];
        discogs.bijDiscogs = elders(discogs, 'cogs', 15, hoog: 594);
        expect((await eerst(vraag, met: discogs)).bron, 'discogs:77');
        for (final s in ['voor', 'omslag', 'd']) {
          bron.hoog[s] = 600;
        }
        final b = await na(vraag);
        expect((b.bron, b.er.length, b.regel), ('mb:eigen', 16, kBoekjeRegel));
      });

      test('andersom moet Discogs echt groter zijn', () async {
        (hoog, hoogNieuw) = (510, 600);
        await eerst(vraag);
        bron.bijDiscogs = elders(bron, 'cogs', 15, hoog: 600);
        expect((await na(vraag)).bron, 'mb:eigen');
      });

      test('kon niet elke scan bekeken worden, dan later nog eens', () async {
        hoog = 1400;
        await eerst(vraag);
        bron
          ..ingescand = {'Pink': elders(bron, 'ia', 15)}
          ..stuk.add('Pink');
        final b = await na(vraag);
        expect((b.bron, b.regel), ('mb:eigen', kSamenRegel));
      });

      test('zwijgt het Internet Archive, dan komt het later nog eens aan de beurt', () async {
        await eerst(vraag);
        bron.stuk.add('inscans');
        expect(await dienst().verdacht(vraag), isTrue, reason: '150 punten is hoe dan ook te klein');
        final b = await na(vraag);
        expect((b.bron, b.regel == kBoekjeRegel), ('mb:eigen', false));
      });
    });
  });

  // "Thriller" had op 02-01-2027 een boekje van 24 bladzijden. De ronde maakte er het digitale blaadje van vier van.
  group('nakijken: een digitaal blaadje', () {
    late NepBron bron;
    var hoog = 2800, bladen = 4, breed = 120;
    final gelezen = <int>[];
    setUp(() {
      (hoog, bladen, breed) = (2800, 4, 120);
      gelezen.clear();
      bron = metBoekje()
        ..digitale = const [(id: 'dig', pdf: 'boek.pdf', voor: 'dv')]
        ..data.addAll({'boek.pdf': Uint8List.fromList([1, 2, 3]), 'dv': plaat(1)});
    });
    Future<List<File>?> lees(Uint8List pdf, Directory naar, int hoogte) async {
      gelezen.add(hoogte);
      // Met je eigen hoes voorop, zoals bij "Thriller": daaraan zie je dus niets verdachts.
      return [for (var i = 0; i < bladen; i++) File('${naar.path}/$i.png')..writeAsBytesSync(plaat(i == 0 ? 1 : 70 + i, w: breed))];
    }

    BoekjeMaker m() => BoekjeMaker(bron: bron, knip: knipHier, pdf: lees);
    BoekjeDienst dienst() => BoekjeDienst(map: () => map, maker: m(), hoogteVan: (_) async => hoog);
    final plek = '${vraag.sleutel}/';
    Future<Boekje> ligt({bool digitaal = true, int regel = kScanRegel}) async {
      final d = Directory('${map.path}/$plek');
      final een = digitaal ? m() : maker(bron);
      final b = digitaal ? await een.opnieuw(vraag, d, oud: Boekje.geen(DateTime.now()), oudMap: d, met: await een.digitaal(vraag)) : await een.maak(vraag, d);
      final l = b.met(regel: regel);
      await l.schrijf(d);
      bron
        ..gevraagd.clear()
        ..bekeken.clear();
      return l;
    }

    Future<Boekje> na() async {
      await dienst().keur(vraag);
      return (await Boekje.lees(Directory('${map.path}/$plek')))!;
    }

    test('DE KERN: maakt weer plaats voor het hele boekje van de cd', () async {
      expect((await ligt()).bladen.length, 4);
      expect(await dienst().verdacht(vraag), isTrue, reason: 'en de ronde begint ermee');
      final b = await na();
      expect((b.bron, b.er.length, b.regel, b.klaar), ('mb:eigen', 16, kBoekjeRegel, true));
      expect(await dienst().verdacht(vraag), isFalse);
    });

    test('komt er niet voor in de plaats', () async {
      final was = await ligt(digitaal: false, regel: kScanRegel - 1);
      final b = await na();
      expect((b.bron, b.er.length, b.regel, b.versie), ('mb:eigen', 16, kBoekjeRegel, was.versie));
      expect(bron.gevraagd.where((u) => u.startsWith('d')).where((u) => u != 'dv'), isEmpty, reason: 'niets opnieuw gehaald');
    });

    test('wel als de scan die er ligt niet te lezen is', () async {
      await ligt(digitaal: false, regel: kScanRegel - 1);
      hoog = 600;
      bron.hoog.addAll({'d': 600, 'voor': 600, 'omslag': 600});
      expect((await na()).bron, 'pdf:dig');
    });

    test('is het heel, dan blijft het zoals het is', () async {
      (bladen, breed) = (8, 160);
      final was = await ligt();
      gelezen.clear();
      final b = await na();
      expect((b.bron, b.regel, b.versie), ('pdf:dig', kBoekjeRegel, was.versie));
      expect(gelezen, isNot(contains(kBesteHoogte)), reason: 'alleen bekeken, niet nog eens op volle grootte gemaakt');
    });

    test('zwijgt het archief over de scans, dan blijft het, en volgende keer weer', () async {
      final was = await ligt();
      bron.stuk.add('persingen');
      final b = await na();
      expect((b.bron, b.versie, b.bij), ('pdf:dig', was.versie, false));
      bron.stuk.clear();
      expect((await na()).bron, 'mb:eigen');
    });

    test('een boekje van de scans dat al nagekeken was, hoeft niet nog eens', () async {
      final was = await ligt(digitaal: false);
      expect(await dienst().verdacht(vraag), isFalse);
      bron.digitaalGevraagd = 0;
      final b = await na();
      expect((b.versie, b.regel, bron.digitaalGevraagd), (was.versie, kScanRegel, 0));
    });
  });

  group('nakijken: is dit wel het boekje van jouw plaat?', () {
    /// Zo hoog zijn de bladzijden die er liggen.
    var hoog = 2800, hoogNieuw = 2800;
    tearDown(() => hoog = hoogNieuw = 2800);

    late NepBron bron;
    late BoekjeDienst dienst;
    setUp(() {
      bron = metBoekje();
      dienst = BoekjeDienst(map: () => map, maker: maker(bron), hoogteVan: (_) async => hoog);
    });

    /// Het boekje ligt er al, van voor de nieuwe regel.
    Future<Boekje> eerst(BoekjeVraag v) async {
      await dienst.zorg(v, '');
      final plek = Directory('${map.path}${Platform.pathSeparator}${v.sleutel}');
      final b = (await Boekje.lees(plek))!.met(regel: kScanRegel - 1);
      await b.schrijf(plek);
      dienst = BoekjeDienst(map: () => map, maker: maker(bron), hoogteVan: (f) async => f.path.contains('.nieuw') ? hoogNieuw : hoog);
      bron.gevraagd.clear();
      return b;
    }

    Future<Boekje> na(BoekjeVraag v) async {
      await dienst.keur(v);
      return (await Boekje.lees(Directory('${map.path}${Platform.pathSeparator}${v.sleutel}')))!;
    }

    final anders = BoekjeVraag(artiest: 'Iemand', album: 'Iets', mbid: 'eigen', hoes: plaat(9));

    test('een voorkant die op je hoes lijkt: er wordt niets opnieuw gezocht', () async {
      await eerst(vraag);
      bron.bekeken.clear();
      final b = await na(vraag);
      expect((b.bron, b.regel, bron.bekeken.length), ('mb:eigen', kBoekjeRegel, 0));
    });

    test('DE KERN: het boekje van een andere plaat gaat weg', () async {
      await eerst(anders);
      bron.lijst = [(id: 'eigen', eigen: false, aantal: 9, groep: 'g')];
      final b = await na(anders);
      expect((b.bestaat, b.regel), (false, kBoekjeRegel));
      expect(Directory('${map.path}${Platform.pathSeparator}${anders.sleutel}').listSync().length, 1, reason: 'de bladzijden ook');
      expect(dienst.stand(anders).value.bestaat, isFalse);
    });

    test('of maakt plaats voor het juiste, ook als dat dunner is', () async {
      await eerst(anders);
      for (final s in ['k', 'g', 'v']) {
        bron.data['echt.$s'] = plaat(9);
      }
      bron.perPersing['echt'] = [scan('echt', ScanSoort.voor), ...bron.perPersing['eigen']!.skip(2).take(3)];
      bron.lijst = [(id: 'eigen', eigen: false, aantal: 9, groep: 'g'), (id: 'echt', eigen: false, aantal: 4, groep: 'g')];
      final b = await na(anders);
      expect((b.bron, b.klaar), ('mb:echt', true));
    });

    test('is het toch jouw persing, met een andere voorkant, dan blijft het staan', () async {
      final was = await eerst(anders);
      final b = await na(anders);
      expect((b.bron, b.er.length, b.regel), ('mb:eigen', was.er.length, kBoekjeRegel));
    });

    test('staat je eigen hoes voorop, dan zegt dat niets over de rest', () async {
      bron.perPersing['eigen']!.removeAt(0);
      await eerst(vraag);
      bron.lijst = [];
      expect((await na(vraag)).bestaat, isFalse);
    });

    test('open je het, dan wordt het meteen nagekeken, en niet twee keer tegelijk', () async {
      await eerst(anders);
      bron.lijst = [(id: 'eigen', eigen: false, aantal: 9, groep: 'g')];
      await dienst.zorg(anders, '');
      expect(dienst.stand(anders).value.bestaat, isTrue, reason: 'een knop is geen openen');
      bron.rondes = 0;
      final open = dienst.zorg(anders, '', openen: true);
      await tot(() => bron.rondes > 0);
      await dienst.keur(anders);
      await open;
      expect(dienst.stand(anders).value.bestaat, isFalse);
      expect((dienst.stand(anders).value.bezig, bron.rondes), (false, 1));
    });

    test('zwijgt het archief bij het openen, dan blijft het boekje leesbaar', () async {
      await eerst(anders);
      bron.stuk.add('persingen');
      await dienst.zorg(anders, '', openen: true);
      final s = dienst.stand(anders).value;
      expect((s.bestaat, s.storing, s.bezig), (true, false, false));
    });

    test('wordt er net een bladzijde van gelezen, dan blijft het op de lijst staan', () async {
      await eerst(anders);
      bron.lijst = [];
      final plek = Directory('${map.path}${Platform.pathSeparator}${anders.sleutel}');
      // Zo mislukt het verplaatsen op elk systeem, zoals op Windows bij een map waaruit net gelezen wordt.
      File('${plek.path}.oud').writeAsStringSync('');
      final b = await na(anders);
      expect((b.bestaat, b.regel), (true, kScanRegel - 1), reason: 'niet afgevinkt: volgende keer weer');
      expect(plek.existsSync(), isTrue);
      expect(Directory('${plek.path}.nieuw').existsSync(), isFalse);
    });

    test('de ronde begint met de boekjes die niet bij je hoes passen, nog voor wat nieuw is', () async {
      await eerst(anders);
      bron.lijst = [];
      const nieuw = BoekjeVraag(artiest: 'Nog', album: 'Niets');
      final gezegd = <String>[];
      final veeg = BoekjeVeeg(
          dienst: BoekjeDienst(map: () => map, maker: maker(bron), log: gezegd.add, hoogteVan: (_) async => hoog),
          vragen: () => [nieuw, anders],
          mag: () => gezegd.isEmpty,
          adem: Duration.zero);
      await veeg.ronde();
      expect(gezegd.single, contains('hoort er niet bij'));
      expect(veeg.dienst.stand(nieuw).value.boekje, isNull);
    });

    test('zwijgt het archief, dan blijft alles zoals het was', () async {
      final was = await eerst(anders);
      bron.stuk.add('persingen');
      await expectLater(dienst.keur(anders), throwsA(isA<BoekjeStoring>()));
      final b = (await Boekje.lees(Directory('${map.path}${Platform.pathSeparator}${anders.sleutel}')))!;
      expect((b.er.length, b.regel), (was.er.length, kScanRegel - 1));
    });
  });

  test('een foto van de cd tussen de bladzijden doet niet mee', () async {
    final bron = metBoekje();
    final cd = img.Image(width: 150, height: 150);
    for (final p in cd) {
      final r = math.sqrt(math.pow(p.x - 74.5, 2) + math.pow(p.y - 74.5, 2)) / 75;
      final v = r > .96 || (r - .12).abs() < .02 ? 245 : 30;
      p.setRgb(v, v, v);
    }
    for (final s in ['k', 'g', 'v']) {
      bron.data['cd.$s'] = img.encodeJpg(cd);
    }
    bron.perPersing['eigen']!.insert(3, scan('cd', ScanSoort.boekje));
    final b = await maker(bron).maak(vraag, map);
    expect(b.bladen.length, 16);
    expect(b.bladen.any((x) => x!.gewoon == 'cd.g'), isFalse);
  });

  test('een ander vastgezet nummer is een ander boekje; een persing die de app zelf vond niet', () {
    const a = BoekjeVraag(artiest: 'x', album: 'y');
    expect(const BoekjeVraag(artiest: 'x', album: 'y', mbid: 'z', nummers: 9).sleutel, a.sleutel);
    expect(const BoekjeVraag(artiest: 'x', album: 'y', vast: 'mb:z').sleutel, isNot(a.sleutel));
    expect(const BoekjeVraag(artiest: 'x', album: 'y', plaat: '2001').sleutel, isNot(a.sleutel));
  });

  test('wat een toestel krijgt bevat geen adressen, en komt heel terug', () async {
    final b = await maker(metBoekje()).maak(vraag, map);
    final j = b.voorToestel();
    expect(j.toString(), isNot(contains('.v')));
    final terug = Boekje.vanToestel(j)!;
    expect((terug.bladen.length, terug.er.length, terug.scherp.length, terug.versie, terug.klaar), (16, 16, 16, b.versie, true));
    expect(Boekje.vanToestel({'bladen': [1], 'breed': 1}), isNull);
    expect(Boekje.vanToestel({'bladen': 'x'}), isNull);
  });
}
