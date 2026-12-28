import 'dart:async';
import 'dart:io';

import 'package:debridmusic/artwork.dart' show HoesVlek;
import 'package:debridmusic/mini/mini_teken.dart';
import 'package:debridmusic/mini/mini_venster.dart';
import 'package:debridmusic/player.dart' show RepeatMode;
import 'package:debridmusic/widget_brug.dart' show kWidgetWilScherm;
import 'package:debridmusic/widget_stand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// De mini-speler op de pc: wat er naar Windows gaat, en wat een klik doet. Het venster zelf is nep.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kanaal = MethodChannel('debridmusic/mini');
  final boodschapper = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory map;
  late Map<String, Object?> bewaard;
  late List<(String, Map<Object?, Object?>)> venster;
  late List<Map<String, Object?>> knoppen, aantallen;
  late MiniVenster mini;
  late int appOpen;
  double? schaal;
  Object? antwoord;
  var neemtAan = true;

  WidgetStand stand({
    String sleutel = 'a',
    String titel = 'Zomeravond',
    bool speelt = true,
    int? volume = 60,
    int positie = 1000,
    String? hoes,
    bool? hart = false,
    bool shuffle = false,
  }) => WidgetStand(
    sleutel: sleutel,
    titel: titel,
    artiest: 'Debrid Music',
    album: 'Zomeravond',
    speelt: speelt, //
    positieMs: positie,
    duurMs: 200000,
    op: DateTime.now().millisecondsSinceEpoch,
    volume: volume,
    hart: hart,
    hoes: hoes,
    shuffle: shuffle,
    platen: const [WidgetPlaat(sleutel: 'p1', titel: 'Plaat')],
  );

  Future<void> even([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));
  List<Map<Object?, Object?>> beelden() => [
    for (final (w, m) in venster)
      if (w == 'teken') m,
  ];
  List<int> getekend(Map<Object?, Object?> m) => [
    for (final l in m['lagen'] as List)
      if ((l as Map)['punten'] != null) l['z'] as int,
  ];
  Map<Object?, Object?>? laag(Map<Object?, Object?> m, int z) => [
    for (final l in m['lagen'] as List)
      if ((l as Map)['z'] == z) l,
  ].firstOrNull;

  Future<void> gebeurt(String wat, {Offset plek = Offset.zero, int getal = 0, double? op}) async {
    await boodschapper.handlePlatformMessage(
      kanaal.name,
      kanaal.codec.encodeMethodCall(
        MethodCall(wat, {
          'x': (plek.dx * (op ?? schaal ?? 1)).round(),
          'y': (plek.dy * (op ?? schaal ?? 1)).round(),
          'getal': getal,
          'schaal': op ?? schaal ?? 1.0,
        }),
      ),
      (_) {},
    );
    await even();
  }

  /// Waar een knop zit, in de vorm van nu.
  Offset plekVan(String id, {MiniVorm vorm = MiniVorm.hoes, bool groot = false, WidgetStand? st, bool leeg = false}) =>
      miniOpmaak(
        MiniInhoud(vorm: vorm, groot: groot, stand: st ?? stand(), leeg: leeg),
      ).knoppen.firstWhere((k) => k.id == id).vak.center;

  Future<void> klik(Offset plek) async {
    await gebeurt('druk', plek: plek);
    await gebeurt('tik', plek: plek);
  }

  Future<void> maak({
    Duration leegNa = kMiniLeegNa,
    Duration kleurNa = Duration.zero,
    Duration nogEensNa = kMiniNogEensNa,
  }) async {
    mini = MiniVenster(
      map: '${map.path}/mini',
      lees: () => bewaard,
      bewaar: (m) => bewaard = m,
      toonApp: () async => appOpen++,
      kleurenVan: (_) async {
        await Future<void>.delayed(kleurNa);
        return (kleur: 0x804020, vlekken: const [HoesVlek(.5, .5, 0x804020, 1)]);
      },
      leegNa: leegNa,
      nogEensNa: nogEensNa,
    );
    await mini.klaar((wat, args) async {
      if (wat == 'aantal') aantallen.add(args);
      if (wat == 'knop') knoppen.add(args);
      return wat == 'knop' ? antwoord : null;
    });
  }

  setUp(() {
    map = Directory.systemTemp.createTempSync('mini_');
    bewaard = {};
    venster = [];
    knoppen = [];
    aantallen = [];
    appOpen = 0;
    schaal = 1;
    antwoord = null;
    neemtAan = true;
    boodschapper.setMockMethodCallHandler(kanaal, (c) async {
      venster.add((c.method, c.arguments is Map ? c.arguments as Map : const {}));
      return switch (c.method) {
        'open' => schaal,
        'teken' => neemtAan,
        _ => null,
      };
    });
  });
  tearDown(() async {
    await mini.sluit();
    boodschapper.setMockMethodCallHandler(kanaal, null);
    map.deleteSync(recursive: true);
  });

  test('dicht is er geen widget; open wel, en de keuze blijft bewaard', () async {
    await maak();
    expect(mini.open.value, isFalse);
    await mini.stand(stand());
    await even();
    expect(venster, isEmpty);
    expect(await mini.toon(), isTrue);
    expect(aantallen.last['aantal'], 1);
    expect(bewaard['open'], isTrue);
    await mini.sluit();
    expect(aantallen.last['aantal'], 0);
    expect(bewaard['open'], isFalse);
    expect(venster.last.$1, 'sluit');
  });

  test('stond het open bij het afsluiten, dan komt het terug op dezelfde plek en in dezelfde vorm', () async {
    bewaard = {'open': true, 'vorm': 'balk', 'groot': true, 'boven': false, 'x': 300, 'y': 40};
    await maak();
    await mini.naStart();
    final (wat, m) = venster.first;
    expect(wat, 'open');
    expect((m['x'], m['y'], m['boven']), (300, 40, false));
    expect((m['b'], m['h']), (372, 416));
    expect(aantallen.last['straks'], isTrue, reason: 'alleen de grote balk toont wat er straks komt');
  });

  test('stond het dicht, dan blijft het dicht', () async {
    bewaard = {'open': false, 'vorm': 'balk'};
    await maak();
    await mini.naStart();
    expect(venster, isEmpty);
  });

  test('Windows opent het niet: dan is het ook niet open', () async {
    await maak();
    schaal = null;
    expect(await mini.toon(), isFalse);
    expect(mini.open.value, isFalse);
    expect(bewaard, isEmpty);
  });

  test('het eerste beeld heeft alles, en de cd draait en schuift uit de hoes', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final m = beelden().first;
    expect(getekend(m), containsAll([kLaagOnder, kLaagSchijf, kLaagGlans, kLaagKaart, kLaagBoven]));
    expect(m['draai'], isTrue);
    expect(m['draaier'], kLaagSchijf);
    expect(laag(m, kLaagSchijf)!['schuifX'], lessThan(-20));
    final l = laag(m, kLaagSchijf)!;
    expect((l['punten'] as Uint8List).length, (l['b'] as int) * (l['h'] as int) * 4);
    expect((l['b'] as int).isEven && l['b'] == l['h'], isTrue, reason: 'anders waggelt hij om zijn midden');
  });

  test('een lopend nummer tekent per tel alleen de tijd', () async {
    bewaard = {'vorm': 'hoes', 'groot': true};
    await maak();
    await mini.toon();
    await mini.stand(stand(positie: 900));
    await even(200);
    final voor = beelden().length;
    await even(1300);
    final erbij = beelden().skip(voor).toList();
    expect(erbij, isNotEmpty);
    expect(erbij.length, lessThanOrEqualTo(2));
    for (final m in erbij) {
      expect(getekend(m), [kLaagTijd]);
    }
  });

  test('gepauzeerd: niets meer te tekenen, en de cd staat stil', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand(speelt: false));
    await even(200);
    expect(beelden().last['draai'], isFalse);
    final voor = beelden().length;
    await even(1300);
    expect(beelden().length, voor);
  });

  test('niemand aan de pc: de tijd verspringt niet meer elke tel', () async {
    bewaard = {'groot': true};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await gebeurt('rust', getal: 1);
    await even(200);
    final voor = beelden().length;
    await even(2300);
    expect(beelden().length, voor);
    await gebeurt('rust');
    await even(1300);
    expect(beelden().length, greaterThan(voor));
  });

  test('de cd staat stil van jou: dan verspringt de tijd alleen elke tel met de muis erop', () async {
    bewaard = {'groot': true, 'draaien': false};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final voor = beelden().length;
    await even(2300);
    expect(beelden().length, voor);
    await gebeurt('binnen', plek: const Offset(100, 100));
    final daarna = beelden().length;
    await even(2300);
    expect(beelden().length, greaterThanOrEqualTo(daarna + 2));
  });

  test('bij pauze schuift de cd weer in de hoes', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final voor = beelden().length;
    await mini.stand(stand(speelt: false));
    await even(200);
    final cd = [for (final m in beelden().skip(voor)) ?laag(m, kLaagSchijf)];
    expect(cd.first['schuifX'], greaterThan(20), reason: 'hij begint waar hij lag');
  });

  test('Opkomst: elke nieuwe cd komt op', () async {
    for (final (groot, kant) in [(false, 'schuifX'), (true, 'schuifY')]) {
      bewaard = {'vorm': 'opkomst', 'groot': groot};
      venster.clear();
      await maak();
      await mini.toon();
      await mini.stand(stand());
      await even(200);
      final voor = beelden().length;
      await mini.stand(stand(sleutel: 'b', titel: 'Neon'));
      await even(200);
      final cd = [for (final m in beelden().skip(voor)) ?laag(m, kLaagSchijf)];
      expect(cd.first[kant], greaterThan(60));
      await mini.sluit();
    }
  });

  test('de kleuren van de hoes komen later: dan komt er nog een beeld', () async {
    await maak(kleurNa: const Duration(milliseconds: 600));
    File('${map.path}/mini/h').writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
    await mini.toon();
    await mini.stand(stand(hoes: 'h', speelt: false));
    await even(450);
    final voor = beelden().length;
    expect(voor, greaterThan(0));
    await even(500);
    expect([for (final m in beelden().skip(voor)) ...getekend(m)], contains(kLaagOnder));
  });

  test('de speler weigert: de knop springt meteen terug', () async {
    antwoord = 'Pc niet bereikbaar';
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('speel'));
    await even();
    expect(beelden().last['draai'], isTrue);
  });

  test('pauze is meteen te zien, nog voor de speler het zegt', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('speel'));
    expect(knoppen.single['knop'], 'pauze');
    expect(beelden().last['draai'], isFalse);
    // De brug zegt eerst nog "speelt": dat mag de knop niet laten terugspringen.
    await mini.stand(stand());
    await even();
    expect(beelden().last['draai'], isFalse);
    await mini.stand(stand(speelt: false));
    await even();
    expect(beelden().last['draai'], isFalse);
  });

  test('naast de knop loslaten doet niets', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await gebeurt('druk', plek: plekVan('speel'));
    await gebeurt('tik', plek: plekVan('volgende'));
    expect(knoppen, isEmpty);
  });

  test('klik op de cd: hij draait zich om, met glans en schaduw, en nog eens terug', () async {
    bewaard = {'vorm': 'zwevend'};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final cd = plekVan('omdraaien', vorm: MiniVorm.zwevend) + const Offset(0, -50);
    await klik(cd);
    var m = beelden().lastWhere((m) => m['wisselWeg'] != null);
    expect(m['wisselWeg'], unorderedEquals([kLaagSchaduw, kLaagSchijf, kLaagGlans]));
    expect(m['wisselKomt'], [kLaagAchter]);
    expect(m['draai'], isFalse, reason: 'wat je niet ziet hoeft niet te draaien');
    expect(knoppen, isEmpty);
    await klik(cd);
    m = beelden().lastWhere((m) => m['wisselWeg'] != null);
    expect(m['wisselWeg'], [kLaagAchter]);
  });

  test('een nieuw nummer ligt weer met de cd naar boven', () async {
    bewaard = {'vorm': 'zwevend'};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('omdraaien', vorm: MiniVorm.zwevend) + const Offset(0, -50));
    await mini.stand(stand(sleutel: 'b', titel: 'Neon'));
    await even(200);
    expect(beelden().last['draai'], isTrue);
  });

  test('de volumeschuif: meteen op het scherm, en naar de speler alleen de laatste stand', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final k = miniOpmaak(
      MiniInhoud(vorm: MiniVorm.hoes, groot: false, stand: stand()),
    ).knoppen.firstWhere((k) => k.id == 'volume');
    await gebeurt('druk', plek: k.vak.centerLeft);
    for (var i = 1; i <= 10; i++) {
      unawaited(gebeurt('sleep', plek: Offset.lerp(k.vak.centerLeft, k.vak.centerRight, i / 10)!));
    }
    await gebeurt('tik', plek: k.vak.centerRight);
    await even(300);
    expect(knoppen.map((k) => k['knop']).toSet(), {'volume'});
    expect(knoppen.last['op'], 100);
    expect(knoppen.length, lessThan(8));
  });

  test('het wiel: vijf per klik, en nooit voorbij het einde', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand(volume: 97));
    await even(200);
    await gebeurt('wiel', getal: -120);
    expect(knoppen.last['op'], 92);
    await mini.stand(stand(volume: 97));
    await gebeurt('wiel', getal: 240);
    await even();
    expect(knoppen.last['op'], 100);
  });

  test('een speaker zonder volume: het wiel doet niets', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand(volume: null));
    await even(200);
    await gebeurt('wiel', getal: 120);
    expect(knoppen, isEmpty);
  });

  test('spoelen gebeurt bij het loslaten, niet bij elke stap', () async {
    bewaard = {'groot': true};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final k = miniOpmaak(
      MiniInhoud(vorm: MiniVorm.hoes, groot: true, stand: stand()),
    ).knoppen.firstWhere((k) => k.id == 'spoel');
    await gebeurt('druk', plek: k.vak.centerLeft + const Offset(10, 0));
    await gebeurt('sleep', plek: k.vak.center);
    expect(knoppen, isEmpty);
    await gebeurt('tik', plek: k.vak.center);
    expect(knoppen.single['knop'], 'spoel');
    expect(knoppen.single['ms'], closeTo(100000, 1500));
    // Daarna telt weer wat de speler zegt.
    await even(800);
    final voor = beelden().length;
    await even(2100);
    expect([for (final m in beelden().skip(voor)) ...getekend(m)], contains(kLaagTijd));
  });

  test('waarom het niet kon staat even op de plek van de titel', () async {
    antwoord = 'Pc niet bereikbaar';
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final voor = beelden().length;
    await klik(plekVan('volgende'));
    expect([for (final m in beelden().skip(voor)) ...getekend(m)], contains(kLaagBoven));
  });

  test('kiezen op welke speaker: dat blad staat in de app, dus die komt naar voren', () async {
    bewaard = {'groot': true};
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('zones', groot: true));
    expect(appOpen, 1);
    expect(knoppen.single, {'knop': 'zones', 'open': true});
  });

  test('de radio heeft de app nodig: open haar en vraag het nog eens', () async {
    bewaard = {'groot': true};
    antwoord = kWidgetWilScherm;
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('radio', groot: true));
    expect(appOpen, 1);
    expect(knoppen.last['open'], isTrue);
  });

  test('rechtsklik: vorm, maat, bovenop, draaien', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await gebeurt('menu', plek: const Offset(50, 60));
    final m = venster.lastWhere((v) => v.$1 == 'menu').$2;
    final keuzes = [for (final k in m['keuzes'] as List) (k as Map)['tekst']];
    expect(keuzes, containsAll(['Uit de hoes', 'Zwevende cd', 'Opkomst', 'Balk', 'Discman', 'Klein', 'Groot']));
    await gebeurt('keuze', getal: 5);
    await gebeurt('keuze', getal: 7);
    await even(200);
    expect((bewaard['vorm'], bewaard['groot']), ('discman', true));
    expect(beelden().last['h'], 416);
    await gebeurt('keuze', getal: 8);
    expect(venster.lastWhere((v) => v.$1 == 'boven').$2['aan'], isFalse);
    await gebeurt('keuze', getal: 9);
    expect(beelden().last['draai'], isFalse);
    expect(bewaard['draaien'], isFalse);
  });

  test('een andere vorm laat geen lagen van de vorige staan', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await mini.kies(vorm: MiniVorm.discman);
    await even(200);
    expect([for (final m in beelden()) ...(m['weg'] as List)], containsAll([kLaagKaart, kLaagSchaduw]));
  });

  test('het speldje en het kruisje zijn er met de muis erbij', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final zonder = (beelden().last['vorm'] as List).length;
    await gebeurt('binnen', plek: const Offset(100, 100));
    expect((beelden().last['vorm'] as List).length, greaterThan(zonder));
    final kop = miniKop(MiniVorm.hoes, false).knoppen;
    await klik(kop.first.vak.center);
    expect(bewaard['boven'], isFalse);
    await klik(kop.last.vak.center);
    expect(mini.open.value, isFalse);
  });

  test('de rand is niet afgeknipt: het venster is iets ruimer dan de vorm, en nooit ruimer dan zichzelf', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    final m = beelden().last, v = m['vorm'] as List;
    expect(v[0], lessThan(kMiniRand.toInt() - 7));
    for (var i = 0; i + 4 < v.length; i += 5) {
      expect(v[i] >= 0 && v[i + 1] >= 0, isTrue);
      expect((v[i] as int) + (v[i + 2] as int), lessThanOrEqualTo(m['b'] as int));
      expect((v[i + 1] as int) + (v[i + 3] as int), lessThanOrEqualTo(m['h'] as int));
    }
  });

  test('de videokaart begon opnieuw: elke laag nog eens, maar niet eindeloos', () async {
    await maak();
    await mini.toon();
    neemtAan = false;
    await mini.stand(stand(speelt: false));
    await even(500);
    expect(beelden().length, 4);
    neemtAan = true;
    await mini.stand(stand(speelt: false, titel: 'Neon'));
    await even(200);
    expect(getekend(beelden().last), containsAll([kLaagOnder, kLaagSchijf, kLaagBoven]));
  });

  test('de videokaart begon opnieuw terwijl er niets veranderde: Windows zegt het, en alles komt terug', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand(speelt: false));
    await even(200);
    final eerst = getekend(beelden().first);
    final voor = beelden().length;
    await gebeurt('opnieuw');
    await even(200);
    expect(getekend(beelden()[voor]), unorderedEquals(eerst));
  });

  test('neemt Windows het beeld een tijd niet aan, dan later nog eens', () async {
    await maak(nogEensNa: const Duration(milliseconds: 400));
    neemtAan = false;
    await mini.toon();
    await mini.stand(stand(speelt: false));
    await even(300);
    final voor = beelden().length;
    neemtAan = true;
    await even(500);
    expect(beelden().length, voor + 1);
    expect(getekend(beelden().last), contains(kLaagOnder));
  });

  test('op een scherm met een andere schaal wordt alles opnieuw getekend', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand(speelt: false));
    await even(200);
    await gebeurt('plek', plek: const Offset(10, 20), op: 1.5);
    await even(200);
    final m = beelden().last;
    expect(getekend(m), containsAll([kLaagOnder, kLaagSchijf]));
    expect(laag(m, kLaagOnder)!['b'], (372 * 1.5).round());
    expect((bewaard['x'], bewaard['y']), (15, 30));
  });

  test('niets klaar: de laatste platen, en een klik speelt die', () async {
    final leeg = stand(sleutel: '', speelt: false);
    await maak();
    await mini.toon();
    await mini.stand(leeg);
    await even(200);
    expect(getekend(beedenLaatst(beelden())), isNot(contains(kLaagSchijf)));
    await klik(plekVan('plaat', st: leeg, leeg: true));
    expect(knoppen.single, {'knop': 'plaat', 'sleutel': 'p1'});
    await klik(plekVan('schud', st: leeg, leeg: true));
    expect(knoppen.last['knop'], 'schud');
  });

  test('te lang gepauzeerd: ook de laatste platen, met "verder"', () async {
    await maak(leegNa: const Duration(milliseconds: 250));
    await mini.toon();
    await mini.stand(stand(speelt: false));
    await even(500);
    await klik(plekVan('verder', leeg: true));
    expect(knoppen.single['knop'], 'speel');
  });

  test('de hoes komt van schijf, met haar kleuren', () async {
    await maak();
    final plaatje = img.Image(width: 300, height: 300);
    img.fill(plaatje, color: img.ColorRgb8(200, 30, 30));
    File('${map.path}/mini/hoes1').writeAsBytesSync(img.encodeJpg(plaatje));
    await mini.toon();
    await mini.stand(stand(hoes: 'hoes1'));
    await even(500);
    final m = beelden().firstWhere((m) => laag(m, kLaagKaart)?['punten'] != null);
    final l = laag(m, kLaagKaart)!, p = l['punten'] as Uint8List, b = l['b'] as int, h = l['h'] as int;
    final midden = (h ~/ 2 * b + b ~/ 2) * 4;
    expect(p[midden], greaterThan(170));
    expect(p[midden + 1], lessThan(60));
  });

  test('Windows sloot het venster zelf', () async {
    await maak();
    await mini.toon();
    await gebeurt('dicht');
    expect(mini.open.value, isFalse);
    expect(aantallen.last['aantal'], 0);
  });

  test('herhalen gaat de drie standen rond', () async {
    await maak();
    await mini.toon();
    await mini.stand(stand());
    await even(200);
    await klik(plekVan('herhaal'));
    expect(knoppen.single['knop'], 'herhaal');
    expect(RepeatMode.values, hasLength(3));
  });
}

Map<Object?, Object?> beedenLaatst(List<Map<Object?, Object?>> l) => l.last;
