import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/knippen.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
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
  final gevraagd = <String>[], bekeken = <String>[];
  var tegelijk = 0, hoogst = 0;

  @override
  Future<List<Persing>> persingen(BoekjeVraag v) async => stuk.contains('persingen') ? throw const BoekjeStoring('mb') : lijst;
  @override
  Future<List<ScanAdres>> scans(String id) async {
    bekeken.add(id);
    return stuk.contains(id) ? throw BoekjeStoring(id) : perPersing[id] ?? const [];
  }

  @override
  Future<({String id, List<ScanAdres> scans})?> discogs(BoekjeVraag v) async =>
      bijDiscogs.isEmpty ? null : (id: '77', scans: bijDiscogs);
  @override
  Future<Uint8List?> haal(String url) async {
    gevraagd.add(url);
    hoogst = ++tegelijk > hoogst ? tegelijk : hoogst;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    tegelijk--;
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
      (id: 'eigen', eigen: true, aantal: dubbel + 2),
    ], {
      'eigen': [
        scan('voor', ScanSoort.voor),
        scan('omslag', ScanSoort.boekje),
        for (var i = 0; i < dubbel; i++) scan('d$i', ScanSoort.boekje),
      ],
    }, data);
  }

  final vraag = BoekjeVraag(artiest: 'Iemand', album: 'Iets', mbid: 'eigen', hoes: plaat(1));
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
    expect(bron.gevraagd.where((u) => u.endsWith('.g')), ['voor.g'], reason: 'los: de kopie van 1200, dubbel: het origineel');
    expect(bron.gevraagd.where((u) => u.endsWith('.v')).length, 8);
    expect(bron.hoogst, 6);
    expect(standen.first, 0, reason: 'het scherm hoort meteen hoeveel bladzijden er zijn');
    expect(standen.last, 16);
    expect((await Boekje.lees(map))!.er.length, 16);
    expect(map.listSync().where((f) => !f.path.endsWith('.jpg') && !f.path.endsWith('.json')), isEmpty);
  });

  test('wie erop wacht krijgt eerst alles in het klein, dan de originelen', () async {
    final bron = metBoekje();
    final standen = <(int, int)>[];
    final b = await maker(bron).maak(vraag, map, snel: true, opStand: (b) => standen.add((b.er.length, b.scherp.length)));
    expect(bron.gevraagd.where((u) => u.endsWith('.g')).length, 9);
    expect(bron.gevraagd.lastIndexWhere((u) => u.endsWith('.g')), lessThan(bron.gevraagd.indexWhere((u) => u.endsWith('.v'))));
    expect(standen, contains((16, 1)), reason: 'je kunt al bladeren');
    expect((b.er.length, b.scherp.length), (16, 16));
  });

  test('een origineel dat te groot of kapot is: de kopie blijft, en het houdt op', () async {
    final bron = metBoekje()..data['d1.v'] = null;
    final b = await maker(bron).maak(vraag, map, snel: true);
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
      (id: 'eigen', eigen: true, aantal: 2),
      (id: 'anders', eigen: false, aantal: 14),
      (id: 'klein', eigen: false, aantal: 4),
      (id: 'groot', eigen: false, aantal: 7),
    ];
    final b = await maker(bron).maak(vraag, map);
    expect(b.bron, 'mb:groot');
    expect(b.bladen.length, 14);
  });

  test('een klein eigen boekje wint van een even groot van een ander', () async {
    final bron = metBoekje(dubbel: 2);
    bron.perPersing['b'] = bron.perPersing['eigen']!;
    bron.lijst = [(id: 'eigen', eigen: true, aantal: 4), (id: 'b', eigen: false, aantal: 9)];
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
  });

  test('je eigen persing is heel: naar de andere wordt niet gekeken', () async {
    final bron = metBoekje();
    bron.lijst = [...bron.lijst, (id: 'b', eigen: false, aantal: 30)];
    await maker(bron).maak(vraag, map);
    expect(bron.bekeken, ['eigen']);
  });

  test('twee eigen persingen: de volste, ook als die eerst kwam', () async {
    final bron = metBoekje(dubbel: 2);
    bron.perPersing['b'] = bron.perPersing['eigen']!.take(3).toList();
    bron.lijst = [(id: 'eigen', eigen: true, aantal: 4), (id: 'b', eigen: true, aantal: 3)];
    expect((await maker(bron).maak(vraag, map)).bron, 'mb:eigen');
  });

  test('geen boekje: onthouden, en een maand niet opnieuw zoeken', () async {
    final bron = NepBron([(id: 'eigen', eigen: true, aantal: 1)], {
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
    bron.lijst = [(id: 'zwijgt', eigen: true, aantal: 9), (id: 'eigen', eigen: false, aantal: 9)];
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
