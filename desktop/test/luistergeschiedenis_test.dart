// Sabers luistergeschiedenis van 2017 tot 2023 (Last.fm: 1000 nummers, 50 artiesten) blijft bewaard, ook nu Last.fm dicht is.
// Saber, 23-12-2026: "Zonder Last.fm verder" — en de oude geschiedenis telt volledig mee in zijn smaak.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/luistergeschiedenis.dart';

final _g = Luistergeschiedenis(
  nummers: [
    (artiest: 'Michael Jackson', titel: 'Billie Jean', keer: 20),
    (artiest: 'Michael Jackson feat. Akon', titel: 'Hold My Hand', keer: 4),
    (artiest: 'Toto', titel: 'Africa', keer: 7),
  ],
  artiesten: [(naam: 'Michael Jackson', keer: 424)],
);

void main() {
  late Directory map;
  late File f;
  setUp(() {
    map = Directory.systemTemp.createTempSync('geschiedenis');
    f = File('${map.path}/luistergeschiedenis.json');
  });
  tearDown(() => map.deleteSync(recursive: true));

  test('één keer halen, bewaren, en daarna altijd uit het bestand', () async {
    var gehaald = 0;
    final kast = Geschiedeniskast(bestand: f, bron: () async {
      gehaald++;
      return _g;
    });
    expect((await kast.haal())?.nummers.length, 3);
    await kast.haal();
    expect(gehaald, 1);

    final later = Geschiedeniskast(bestand: f, bron: () async => throw StateError('niet meer vragen'));
    final g = await later.haal();
    expect(g?.nummers.first.keer, 20);
    expect(g?.artiesten.single.naam, 'Michael Jackson');
  });

  test('een leeg antwoord wordt niet bewaard, en een volgende keer opnieuw gevraagd', () async {
    Luistergeschiedenis? antwoord;
    final kast = Geschiedeniskast(bestand: f, bron: () async => antwoord);
    expect(await kast.haal(), isNull);
    antwoord = Luistergeschiedenis();
    expect(await kast.haal(), isNull);
    expect(f.existsSync(), isFalse);
    antwoord = _g;
    expect((await kast.haal())?.nummers.length, 3);
    expect(f.existsSync(), isTrue);
  });

  test('een kapot bestand wordt niet overschreven door niets', () async {
    f.writeAsStringSync('{half');
    final kast = Geschiedeniskast(bestand: f, bron: () async => null);
    expect(await kast.haal(), isNull);
    expect(f.readAsStringSync(), '{half');
  });

  test('twee vragen tegelijk halen maar één keer', () async {
    var gehaald = 0;
    final kast = Geschiedeniskast(bestand: f, bron: () async {
      gehaald++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return _g;
    });
    await Future.wait([kast.haal(), kast.haal()]);
    expect(gehaald, 1);
  });

  test('beurten per artiest: gasten tellen bij de hoofdartiest, en het hoogste van beide lijsten geldt', () {
    final per = _g.perArtiest;
    expect(per['michaeljackson'] ?? per['michael jackson'], 424);
    expect(per.values.where((n) => n == 7).length, 1);
  });
}
