/// Een grotere hoes die niet precies dezelfde is: daar kiest Saber zelf (02-01-2027: "nee laat mij kiezen in een scherm").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/hoes_keuze.dart';
import 'package:debridmusic/hoes_scherper.dart';
import 'package:debridmusic/lan/server.dart' show weigerVanBuiten;
import 'package:debridmusic/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Bij elk [zaad] een ander beeld. [rood] kleurt het, zoals een eigen scan naast de hoes van Apple.
Uint8List hoes(int zaad, int maat, {int rood = 0}) {
  final im = img.Image(width: maat, height: maat);
  for (final p in im) {
    final x = p.x * 8 ~/ maat, y = p.y * 8 ~/ maat, v = (x * 37 + y * 91 + zaad * 53 + x * y * zaad * 17) % 200;
    p.setRgb((v + rood).clamp(0, 255), (v * 3 + zaad * 40) % 220, (v * 7 + zaad * 90) % 240);
  }
  return img.encodeJpg(im, quality: 90);
}

Album album(String artiest, String titel, Uint8List h) => Album(titel, artiest, [])..correctedCover = h;

void main() {
  late Directory map;
  late Map<String, Uint8List> net;
  late List<AppleAlbum> antwoord;
  late List<Album> albums;
  late DateTime nu;
  late List<String> gevraagd, regels;
  setUp(() {
    map = Directory.systemTemp.createTempSync('keuze');
    (net, antwoord, albums, gevraagd, regels) = ({}, [], [], [], []);
    nu = DateTime(2027, 1, 2);
    HoesScherper.vergeetVoorToets();
  });
  tearDown(() => map.deleteSync(recursive: true));

  void bijApple(int id, String artiest, String titel, int zaad, int groot, {int rood = 0}) {
    final a = (
      id: id,
      artiest: artiest,
      titel: titel,
      hoes: 'https://is1-ssl.mzstatic.com/image/thumb/Music/$id.jpg/100x100bb.jpg',
    );
    antwoord.add(a);
    net[appleHoes(a.hoes, 300)] = hoes(zaad, 300, rood: rood);
    net[appleHoes(a.hoes, kHoesTot)] = hoes(zaad, groot, rood: rood);
  }

  HoesScherper werk() => HoesScherper(
        albums: () => albums,
        zoek: (v) async {
          gevraagd.add(v);
          return antwoord;
        },
        haal: (u) async => net[u],
        neem: (a, b, _) async => a.correctedCover = b,
        zet: (a, b) async => a.correctedCover = b,
        map: () => map.path,
        adem: Duration.zero,
        klok: () => nu,
        log: regels.add,
      );

  Future<HoesScherper> khaled() async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(9, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    final w = werk();
    await w.ronde();
    return w;
  }

  test('DE KERN: dezelfde hoes in andere kleuren wordt niet gewisseld maar voorgelegd', () async {
    final w = await khaled();
    expect(albums.single.cover, hoes(3, 600), reason: 'nooit vanzelf');
    final k = w.keuzes().single;
    expect((k.artiest, k.titel, k.maat, k.groot), ('Khaled', 'Khaled', 600, 1500));
    expect(appleHoes(k.url, 300), appleHoes(antwoord.single.hoes, 300));
  });

  test('precies dezelfde hoes: die komt er vanzelf, zonder vraag', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(8, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    bijApple(9, 'Khaled', 'Khaled', 3, 1200);
    final w = werk();
    expect((await w.ronde()).beter, 1);
    expect(w.keuzes(), isEmpty);
  });

  test('een heel andere hoes wordt ook niet voorgelegd', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(9, 'Khaled', 'Khaled', 5, 3000);
    final w = werk();
    await w.ronde();
    expect(w.keuzes(), isEmpty);
  });

  test('amper groter: niets om te kiezen', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(9, 'Khaled', 'Khaled', 3, 640, rood: 50);
    final w = werk();
    await w.ronde();
    expect(w.keuzes(), isEmpty);
  });

  test('de grens: vanaf .80 hetzelfde ontwerp, eronder een andere hoes', () {
    HoesGelijkenis g(double t) => (tekening: t, kleur: 40, ergste: 90);
    expect([for (final t in [.79, .80, 1.0]) lijktErop(g(t))], [false, true, true]);
    expect(lijktErop(null), isFalse);
  });

  test('komt de grote hoes tijdens de ronde niet binnen, dan kijkt hij later opnieuw', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(9, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    final groot = net.remove(appleHoes(antwoord.single.hoes, kHoesTot))!;
    final w = werk();
    await w.ronde();
    expect(w.keuzes(), isEmpty);
    net[appleHoes(antwoord.single.hoes, kHoesTot)] = groot;
    await w.ronde();
    expect(w.keuzes(), hasLength(1));
  });

  test('van twee die erop lijken: die er het meest op lijkt', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(8, 'Khaled', 'Khaled', 3, 3000, rood: 110);
    bijApple(9, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    final w = werk();
    await w.ronde();
    expect(w.keuzes().single.url, contains('/9.jpg/'));
  });

  test('de grotere nemen: ze staat er meteen, en de vraag komt niet terug', () async {
    final w = await khaled();
    expect(await w.antwoord({'op': 'groter', 'k': w.keuzes().single.sleutel}), {'ok': true, 'lijst': []});
    expect(albums.single.cover, hoes(3, 1500, rood: 50));
    nu = nu.add(const Duration(days: 365));
    final na = werk();
    await na.ronde();
    expect(na.keuzes(), isEmpty, reason: 'ook na een herstart en een jaar');
    expect(albums.single.cover, hoes(3, 1500, rood: 50));
  });

  test('je eigen houden: die blijft, en de vraag komt niet terug', () async {
    final w = await khaled();
    expect(await w.antwoord({'op': 'houd', 'k': w.keuzes().single.sleutel}), {'ok': true, 'lijst': []});
    expect(albums.single.cover, hoes(3, 600));
    nu = nu.add(const Duration(days: 365));
    final na = werk();
    await na.ronde();
    expect(na.keuzes(), isEmpty, reason: 'ook na een herstart en een jaar');
  });

  for (final op in ['groter', 'houd']) {
    test('terug na "$op": je eigen hoes staat er, en de vraag ligt er weer', () async {
      final w = await khaled();
      final k = w.keuzes().single;
      await w.antwoord({'op': op, 'k': k.sleutel});
      final r = await w.antwoord({'op': 'terug', 'k': k.sleutel});
      expect(r['ok'], isTrue);
      expect(albums.single.cover, hoes(3, 600));
      expect(w.keuzes().single.url, k.url);
      await w.antwoord({'op': 'groter', 'k': k.sleutel});
      expect(albums.single.cover, hoes(3, 1500, rood: 50), reason: 'en opnieuw kiezen kan');
    });
  }

  test('koos je intussen ergens anders een hoes, dan vervalt de vraag', () async {
    final w = await khaled();
    final k = w.keuzes().single;
    albums.single.correctedCover = hoes(7, 800);
    expect(w.keuzes(), isEmpty);
    expect((await w.antwoord({'op': 'groter', 'k': k.sleutel}))['ok'], isFalse);
    expect(albums.single.cover, hoes(7, 800), reason: 'je laatste keuze wint');
  });

  test('komt de grote hoes niet binnen, dan blijft de vraag staan', () async {
    final w = await khaled();
    net.clear();
    expect((await w.antwoord({'op': 'groter', 'k': w.keuzes().single.sleutel}))['ok'], isFalse);
    expect(w.keuzes(), hasLength(1));
    expect(albums.single.cover, hoes(3, 600));
  });

  test('een vraag die er niet is, doet niets', () async {
    expect(await werk().antwoord({'op': 'groter', 'k': 'bestaat niet'}), {'ok': false, 'lijst': []});
    expect((await werk().antwoord({'op': 'lijst'}))['ok'], isTrue);
  });

  test('na een herstart liggen de vragen er nog, de kleinste hoes eerst', () async {
    albums = [album('Korgis', 'Dumb Waiters', hoes(4, 700)), album('Khaled', 'Khaled', hoes(3, 500))];
    bijApple(1, 'Korgis', 'Dumb Waiters', 4, 1500, rood: 50);
    bijApple(2, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    await werk().ronde();
    final na = werk();
    await na.lees();
    expect([for (final k in na.keuzes()) k.titel], ['Khaled', 'Dumb Waiters']);
  });

  test('vlak na het opstarten gevraagd, terwijl hij nog leest: toch de hele lijst', () async {
    await khaled();
    final na = werk();
    unawaited(na.lees());
    expect((await na.antwoord({'op': 'lijst'}))['lijst'], hasLength(1));
  });

  test('kiezen terwijl er een ronde loopt: allebei bewaard', () async {
    await khaled();
    albums = [...albums, for (var i = 0; i < 6; i++) album('Queen', 'Jazz $i', hoes(i + 20, 600))];
    final w = werk();
    await w.lees();
    final k = w.keuzes().single;
    await Future.wait([w.ronde(), for (final op in ['houd', 'terug', 'houd', 'terug', 'houd']) w.antwoord({'op': op, 'k': k.sleutel})]);
    expect(regels.where((r) => r.contains('niet bewaard')), isEmpty);
    final j = jsonDecode(File('${map.path}/hoes_scherper.json').readAsStringSync()) as Map;
    expect((j['gezien'] as Map).length, 7);
    expect(j['nee'], hasLength(1));
    expect(map.listSync().whereType<File>().map((f) => f.uri.pathSegments.last), ['hoes_scherper.json']);
  });

  // 3.9.870 keek al rond zonder zulke hoezen te onthouden, en vroeg daarna een half jaar niets meer.
  test('wat een oudere versie nakeek zonder te wisselen, wordt opnieuw bekeken; wat je terugzette niet', () async {
    final was = hoesMerkVan(hoes(3, 600)), terug = hoesMerkVan(hoes(4, 600));
    File('${map.path}/hoes_scherper.json').writeAsStringSync(jsonEncode({
      'gezien': {
        'khaled|khaled': [was, nu.millisecondsSinceEpoch],
        'queen|jazz': ['groter', nu.millisecondsSinceEpoch, terug],
      },
      'eerder': <String, Object>{},
    }));
    albums = [album('Khaled', 'Khaled', hoes(3, 600)), album('Queen', 'Jazz', hoes(4, 600))];
    bijApple(9, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    final w = werk();
    expect((await w.ronde()).gezien, 1);
    expect(w.keuzes(), hasLength(1));
    expect(gevraagd.single, contains('Khaled'));
    expect((await werk().ronde()).gezien, 0, reason: 'één keer opnieuw, niet elke ronde');
  });

  // Van elke bekende hoes moet het merk nagerekend: bij Saber ~1700, samen zo'n seconde. In één ruk stond het scherm al die tijd stil.
  test('de aanloop van een ronde laat het scherm tussendoor tekenen', () async {
    final h = hoes(3, 600);
    albums = [
      for (var i = 0; i < 150; i++) album('Queen', 'Jazz $i', Uint8List(900000)..setRange(0, h.length, h)..[899999] = i),
    ];
    File('${map.path}/hoes_scherper.json').writeAsStringSync(jsonEncode({
      'regel': 2,
      'gezien': {for (final a in albums) HoesScherper.sleutelVan(a): ['x', 0]},
      'eerder': <String, Object>{},
    }));
    final w = HoesScherper(
        albums: () => albums,
        zoek: (_) async => null,
        haal: (_) async => null,
        neem: (_, __, ___) async {},
        zet: (_, __) async {},
        map: () => map.path,
        mag: () => false);
    await w.lees();
    var beelden = 0;
    final tik = Timer.periodic(Duration.zero, (_) => beelden++);
    final klok = Stopwatch()..start();
    expect((await w.ronde()).over, 150);
    tik.cancel();
    expect(beelden, greaterThan(4), reason: '${klok.elapsedMilliseconds} ms zonder beeld');
  });

  test('lukt het wisselen zelf niet, dan blijft de vraag staan', () async {
    albums = [album('Khaled', 'Khaled', hoes(3, 600))];
    bijApple(9, 'Khaled', 'Khaled', 3, 1500, rood: 50);
    final w = HoesScherper(
        albums: () => albums,
        zoek: (_) async => antwoord,
        haal: (u) async => net[u],
        neem: (_, __, ___) async {},
        zet: (_, __) async => throw const FileSystemException('schijf vol'),
        map: () => map.path,
        adem: Duration.zero);
    await w.ronde();
    await expectLater(w.antwoord({'op': 'groter', 'k': w.keuzes().single.sleutel}), throwsA(isA<FileSystemException>()));
    expect(w.keuzes(), hasLength(1));
  });

  group('op elk toestel', () {
    test('ook van buitenshuis', () => expect(weigerVanBuiten('/api/hoezenkeuze', 'POST'), isNull));

    test('de lijst gaat heen en weer zonder iets te verliezen', () async {
      final w = await khaled();
      final keuzes = HoesKeuzes()..vraag = (q) async => jsonDecode(jsonEncode(await w.antwoord(q))) as Map<String, dynamic>;
      await keuzes.ververs();
      expect(keuzes.lijst.single.toJson(), w.keuzes().single.toJson());
    });

    test('kiezen: meteen weg uit de lijst, en op de pc gewisseld', () async {
      final w = await khaled();
      final keuzes = HoesKeuzes()..vraag = w.antwoord;
      await keuzes.ververs();
      final klaar = keuzes.kies(keuzes.lijst.single, groter: true);
      expect(keuzes.lijst, isEmpty, reason: 'niet wachten op het ophalen');
      expect(await klaar, isTrue);
      expect(albums.single.cover, hoes(3, 1500, rood: 50));
    });

    test('lukt het niet, dan ligt de vraag er weer', () async {
      final w = await khaled();
      final keuzes = HoesKeuzes()..vraag = w.antwoord;
      await keuzes.ververs();
      final k = keuzes.lijst.single;
      keuzes.vraag = (_) async => throw const SocketException('pc weg');
      expect(await keuzes.kies(k, groter: true), isFalse);
      expect(keuzes.lijst.single.sleutel, k.sleutel);
    });

    test('snel na elkaar kiezen: in die volgorde, en een lijst van onderweg zet niets terug', () async {
      albums = [for (var i = 0; i < 3; i++) album('Queen', 'Jazz $i', hoes(i + 3, 400 + i * 50))];
      for (var i = 0; i < 3; i++) {
        bijApple(i + 1, 'Queen', 'Jazz $i', i + 3, 1500, rood: 50);
      }
      final w = werk();
      await w.ronde();
      final keuzes = HoesKeuzes()..vraag = w.antwoord;
      await keuzes.ververs();
      expect(keuzes.lijst, hasLength(3));
      final gezien = <int>[];
      keuzes.addListener(() => gezien.add(keuzes.lijst.length));
      final alle = [for (final k in [...keuzes.lijst]) keuzes.kies(k, groter: k.titel != 'Jazz 1')];
      expect(await Future.wait(alle), [true, true, true]);
      expect(gezien, isNot(contains(3)));
      for (var i = 1; i < gezien.length; i++) {
        expect(gezien[i], lessThanOrEqualTo(gezien[i - 1]), reason: '$gezien: een vraag die al beantwoord was, kwam terug');
      }
      expect([for (final a in albums) a.cover!.length], [hoes(3, 1500, rood: 50).length, hoes(4, 450).length, hoes(5, 1500, rood: 50).length]);
    });

    // Zo ging het op een gsm (02-01): de eerste vraag gaat de deur uit voor de pc gevonden is, en daarna vroeg hij vijf minuten niets.
    test('de pc is er bij de eerste vraag nog niet: zodra hij er is, komt de lijst', () async {
      final w = await khaled();
      final keuzes = HoesKeuzes()..vraag = (_) async => throw const SocketException('nog niet verbonden');
      await keuzes.ververs(minstens: const Duration(minutes: 5));
      keuzes.vraag = w.antwoord;
      await keuzes.ververs(minstens: const Duration(minutes: 5));
      expect(keuzes.lijst, hasLength(1));
    });

    test('en ook als de eerste vraag dan nog hangt', () async {
      final w = await khaled();
      final hangt = Completer<Map<String, dynamic>>();
      final keuzes = HoesKeuzes()..vraag = (_) => hangt.future;
      final eerste = keuzes.ververs(minstens: const Duration(minutes: 5));
      keuzes.vraag = w.antwoord;
      final tweede = keuzes.ververs(minstens: const Duration(minutes: 5));
      hangt.completeError(const SocketException('te laat'));
      await Future.wait([eerste, tweede]);
      expect(keuzes.lijst, hasLength(1));
    });

    test('lukte het, dan hoogstens eens per vijf minuten', () async {
      var keer = 0;
      final keuzes = HoesKeuzes()..vraag = (_) async => {'ok': true, 'lijst': [], 'keer': ++keer};
      for (var i = 0; i < 20; i++) {
        unawaited(keuzes.ververs(minstens: const Duration(minutes: 5)));
      }
      await keuzes.ververs(minstens: const Duration(minutes: 5));
      expect(keer, 1);
    });

    test('een pc die dit nog niet kent: een lege lijst, geen fout', () async {
      final keuzes = HoesKeuzes()..vraag = (_) async => throw const FormatException('404');
      await keuzes.ververs();
      expect(keuzes.lijst, isEmpty);
    });
  });
}
