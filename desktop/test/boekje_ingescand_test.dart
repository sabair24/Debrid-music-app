import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/ingescand.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory map;
  late List<String> gevraagd;
  late DateTime nu;
  late Map<String, Uint8List?> web;
  var stil = false;

  setUp(() {
    map = Directory.systemTemp.createTempSync('inscans');
    gevraagd = [];
    nu = DateTime(2027, 1, 2);
    web = {};
    stil = false;
  });
  tearDown(() => map.deleteSync(recursive: true));

  Inscans inscans() => Inscans(
        haal: (u) async {
          gevraagd.add(u);
          if (stil) throw const BoekjeStoring('nep');
          return web[u];
        },
        plek: () => File('${map.path}/lijst.json'),
        nu: () => nu,
      );

  void lijst(Map<String, String> items) => web[Inscans.lijstAdres] = utf8.encode(jsonEncode({
        'items': [for (final e in items.entries) {'identifier': e.key, 'title': e.value}]
      }));

  Future<List<String>> zoek(String artiest, String album) async => [for (final i in await inscans().zoek(artiest, album)) i.id];

  test('DE KERN: P!nk – Can\'t Take Me Home staat erop, hoe je het ook schrijft', () async {
    lijst({
      'pink': "P!NK – Can't Take Me Home (CD, Album, Canada)",
      'pink2': 'P!NK – M!ssundaztood (CD, Album, Canada)',
      'ander': "Een Ander – Can't Take Me Home (CD, Album, US)",
    });
    expect(await zoek('P!nk', 'Can’t Take Me Home'), ['pink']);
    expect(await zoek('P!nk', "Can't Take Me Home (Deluxe Edition)"), ['pink']);
    expect(await zoek('P!nk', 'Funhouse'), isEmpty);
  });

  test('een ander deel van een reeks is een andere plaat', () async {
    lijst({'a': 'Queen – Greatest Hits II (CD, Compilation, US)', 'b': 'Queen – Greatest Hits 2 (CD, Compilation, US)'});
    expect(await zoek('Queen', 'Greatest Hits 1'), isEmpty);
  });

  test('geen single, geen lp, en Japans alleen als er niets anders is', () async {
    lijst({
      'single': 'George Michael – Faith (CD, Single, UK)',
      'japan': 'George Michael – Faith (CD, Album, Japan)',
      'canada': 'George Michael – Faith (CD, Album, Reissue, Canada)',
      'lp': 'George Michael – Faith (LP, Album, US)',
      'alleen': 'Toto – IV (CD, Album, Japan)',
    });
    expect(await zoek('George Michael', 'Faith'), ['canada']);
    expect(await zoek('Toto', 'IV'), isEmpty, reason: 'een Japans boekje kun je niet lezen');
  });

  test('dezelfde artiest gaat voor; van "Various" of een andere naam moet de hoes het bewijzen', () async {
    lijst({
      'divers': 'Various – Dirty Dancing (CD, Album, US)',
      'zelf': 'Nirvana (2) – Dirty Dancing (CD, Album, US)',
      'deels': 'Nirvana & Friends – Dirty Dancing (CD, Album, US)',
    });
    final l = await inscans().zoek('Nirvana', 'Dirty Dancing');
    expect([for (final i in l) (i.id, i.zeker)], [('zelf', true), ('divers', false), ('deels', false)]);
  });

  test('de lijst wordt één keer gehaald, en een maand bewaard', () async {
    lijst({'pink': "P!NK – Can't Take Me Home (CD, Album, Canada)"});
    final i = inscans();
    await Future.wait([i.zoek('P!nk', "Can't Take Me Home"), i.zoek('P!nk', 'Funhouse')]);
    expect(gevraagd.length, 1);
    expect(await zoek('P!nk', "Can't Take Me Home"), ['pink']);
    expect(gevraagd.length, 1, reason: 'na een herstart van schijf');
    nu = nu.add(const Duration(days: 31));
    File('${map.path}/lijst.json').setLastModifiedSync(DateTime(2027, 1, 2));
    lijst({'nieuw': "P!NK – Can't Take Me Home (CD, Album, US)"});
    expect(await zoek('P!nk', "Can't Take Me Home"), ['nieuw']);
  });

  test('zwijgt het archief, dan blijft de oude lijst gelden; zonder lijst is het een storing', () async {
    stil = true;
    await expectLater(zoek('P!nk', 'x'), throwsA(isA<BoekjeStoring>()));
    stil = false;
    lijst({'pink': "P!NK – Can't Take Me Home (CD, Album, Canada)"});
    await zoek('P!nk', 'x');
    nu = nu.add(const Duration(days: 31));
    File('${map.path}/lijst.json').setLastModifiedSync(DateTime(2027, 1, 2));
    stil = true;
    expect(await zoek('P!nk', "Can't Take Me Home"), ['pink']);
    stil = false;
    web[Inscans.lijstAdres] = utf8.encode('<html>even geduld</html>');
    expect(await zoek('P!nk', "Can't Take Me Home"), ['pink'], reason: 'een foutpagina is geen lijst');
    expect(File('${map.path}/lijst.json').readAsStringSync(), contains('pink'));
  });

  test('na een storing vraagt hij niet bij elk album opnieuw', () async {
    stil = true;
    final i = inscans();
    for (var n = 0; n < 3; n++) {
      await expectLater(i.zoek('a', 'b'), throwsA(isA<BoekjeStoring>()));
    }
    expect(gevraagd.length, 1);
    nu = nu.add(const Duration(minutes: 11));
    await expectLater(i.zoek('a', 'b'), throwsA(isA<BoekjeStoring>()));
    expect(gevraagd.length, 2);
  });

  void bestanden(String id, List<String> namen) => web['https://archive.org/metadata/$id/files'] = utf8.encode(jsonEncode({
        'result': [
          for (final n in namen) {'name': n, 'source': n.contains('thumb') ? 'derivative' : 'original'},
          {'name': '${id}_files.xml', 'source': 'original'},
        ]
      }));

  test('de bladzijden staan op volgorde, en wat geen bladzijde is heet ook zo', () async {
    bestanden('Pink', [
      '10-back 1.jpg', '5-booklet 11.jpg', '5-booklet 02.jpg', '1-booklet 01.jpg', '2-back 2.jpg', '3-cd.jpg', '4-matrix.jpg',
      '5-booklet 03.jpg', '5-booklet 02_thumb.jpg', '6-postera1.jpg', '__ia_thumb.jpg', //
    ]);
    final l = await inscans().scans('Pink');
    expect([for (final s in l) s.soort], [
      ScanSoort.voor, ScanSoort.achter, ScanSoort.cd, ScanSoort.cd, ScanSoort.boekje, ScanSoort.boekje, ScanSoort.boekje,
      ScanSoort.anders, ScanSoort.achter, //
    ]);
    expect(l.first.klein, 'https://iiif.archive.org/image/iiif/3/Pink%2F1-booklet%2001.jpg/full/!500,500/0/default.jpg');
    expect(l.first.gewoon, contains('/full/!1400,1400/'));
    expect(l.first.vol, contains('/full/!6000,3000/'), reason: 'twee bladzijden naast elkaar, allebei even scherp');
    expect(l[4].klein, contains('5-booklet%2002.jpg'));
  });

  test('ligt er een aparte voorkant bij, dan is het eerste blad gewoon een blad', () async {
    bestanden('x', ['1-front.jpg', '2-booklet 01.jpg', '2-booklet 02.jpg']);
    expect([for (final s in await inscans().scans('x')) s.soort], [ScanSoort.voor, ScanSoort.boekje, ScanSoort.boekje]);
  });

  test('hoe groot een scan is, zegt de beeldserver', () async {
    const plek = 'https://iiif.archive.org/image/iiif/3/Pink%2F1-booklet%2001.jpg';
    web['$plek/info.json'] = utf8.encode('{"width": 5593, "height": 5635}');
    expect(await inscans().maat('$plek/full/!4400,2200/0/default.jpg'), (w: 5593, h: 5635));
    expect(await inscans().maat('https://ergens.anders/full/x.jpg'), isNull);
    web['$plek/info.json'] = utf8.encode('<html>');
    expect(await inscans().maat('$plek/full/!4400,2200/0/default.jpg'), isNull);
  });

  test('een map die er niet meer is, heeft geen scans', () async {
    expect(await inscans().scans('weg'), isEmpty);
    web['https://archive.org/metadata/leeg/files'] = utf8.encode('{}');
    expect(await inscans().scans('leeg'), isEmpty);
  });

  group('hoe groot is een scan?', () {
    late HttpServer server;
    late int verstuurd;
    Uint8List plaatje = Uint8List(0);
    setUp(() async {
      HttpOverrides.global = null;
      verstuurd = 0;
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((r) async {
        if (r.uri.path == '/weg') {
          r.response.statusCode = 404;
          return r.response.close();
        }
        r.response.bufferOutput = false;
        try {
          for (var i = 0; i < plaatje.length; i += 16384) {
            r.response.add(plaatje.sublist(i, i + 16384 > plaatje.length ? plaatje.length : i + 16384));
            await r.response.flush();
            verstuurd = i;
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          await r.response.close();
        } catch (_) {
          // De app hing op zodra hij genoeg wist.
        }
      });
    });
    tearDown(() => server.close(force: true));
    final mb = MusicBrainzService();
    Future<({int w, int h})?> maat(String pad) => mb.maatVan('http://127.0.0.1:${server.port}$pad');

    test('dat staat vooraan in het bestand, en de rest wordt niet gehaald', () async {
      final klein = img.encodeJpg(img.Image(width: 300, height: 148));
      plaatje = Uint8List.fromList([...klein, ...List.filled(20 * 1024 * 1024, 0)]);
      expect(await maat('/a'), (w: 300, h: 148));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(verstuurd, lessThan(10 * 1024 * 1024));
    });

    test('ook achter een groot kleurprofiel', () async {
      final klein = img.encodeJpg(img.Image(width: 2400, height: 1200));
      final blok = [0xFF, 0xE2, 0xFF, 0xFF, ...List.filled(65533, 7)];
      plaatje = Uint8List.fromList([0xFF, 0xD8, for (var i = 0; i < 4; i++) ...blok, ...klein.skip(2)]);
      expect(await maat('/a'), (w: 2400, h: 1200));
    });

    test('niet te zien is geen maat', () async {
      plaatje = Uint8List.fromList(List.filled(5000, 65));
      expect(await maat('/a'), isNull);
      expect(await maat('/weg'), isNull);
    });
  });
}
