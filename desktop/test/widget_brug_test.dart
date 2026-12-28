import 'dart:async';
import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart' show NowPlayingSource, RepeatMode;
import 'package:debridmusic/volgbron.dart' show Afstandsvolume;
import 'package:debridmusic/widget_brug.dart';
import 'package:debridmusic/widget_stand.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// De muziekwidget op de gsm (Saber, 28-12-2026): wat er over het kanaal gaat, en wat een knop doet.
Track nr(String titel, {String album = 'Starboy'}) =>
    Track(path: '/m/$album/$titel.flac', title: titel, artist: 'The Weeknd', album: album);

class Bron extends ChangeNotifier implements NowPlayingSource, Afstandsvolume {
  Track? nu;
  bool speel = false, schud = false;
  RepeatMode her = RepeatMode.off;
  int? vol;
  Duration plek = Duration.zero;
  final gedaan = <String>[];

  void zet(void Function() f) {
    f();
    notifyListeners();
  }

  @override
  Track? get current => nu;
  @override
  bool get playing => speel;
  @override
  bool get speeltErgens => speel;
  @override
  Duration get position => plek;
  @override
  Duration get positieErgens => plek;
  @override
  Duration get duration => const Duration(minutes: 4);
  @override
  Duration get duurErgens => const Duration(minutes: 4);
  @override
  Uint8List? get currentCover => null;
  @override
  void playPause() => gedaan.add('wissel');
  @override
  void speelAf() => gedaan.add('speel');
  @override
  void pauzeer() => gedaan.add('pauze');
  @override
  Future<void> next() async => gedaan.add('volgende');
  @override
  Future<void> prev() async => gedaan.add('vorige');
  @override
  void seek(Duration d) {}
  @override
  bool get shuffle => schud;
  @override
  RepeatMode get repeat => her;
  @override
  void zetShuffle(bool aan) => zet(() => schud = aan);
  @override
  void zetHerhaal(RepeatMode m) => zet(() => her = m);
  @override
  void zetDemping(bool aan) {}
  @override
  int? get afstandsvolume => vol;
  @override
  void zetAfstandsvolume(int v) => zet(() => vol = v);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kanaal = MethodChannel('debridmusic/widget');
  final boodschapper = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory map;
  late Bron bron;
  late List<Map<String, Object?>> standen;
  late Map<String, Uint8List> hoezen;
  late Map<String, StreamController<WidgetScans>> scans;
  late List<String> opdrachten, gevraagd;
  String? antwoord;
  var aantal = 1, platenGevraagd = 0;

  setUp(() {
    map = Directory.systemTemp.createTempSync('widget_brug_');
    bron = Bron();
    standen = [];
    hoezen = {};
    scans = {};
    opdrachten = [];
    gevraagd = [];
    antwoord = null;
    aantal = 1;
    platenGevraagd = 0;
    boodschapper.setMockMethodCallHandler(kanaal, (c) async {
      if (c.method == 'klaar') return {'map': map.path, 'aantal': aantal, 'straks': true};
      if (c.method == 'stand') standen.add(Map<String, Object?>.from(c.arguments as Map));
      return null;
    });
  });
  tearDown(() {
    boodschapper.setMockMethodCallHandler(kanaal, null);
    map.deleteSync(recursive: true);
  });

  Future<void> even([int ms = 30]) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<WidgetBrug> maak({bool Function()? bezig, Duration wacht = const Duration(milliseconds: 200)}) async {
    final b = WidgetBrug(
      bron: bron,
      bezig: bezig ?? () => false,
      hoesVan: (t) => hoezen[t.title],
      scansVan: (t) {
        gevraagd.add(t.title);
        return (scans[t.title] ??= StreamController<WidgetScans>.broadcast()).stream;
      },
      hart: (t) => t.title == 'Mooi',
      waar: () => bron.vol == null ? null : 'Woonkamer',
      straks: () => (regels: const [StraksRegel(plek: 1, titel: 'Straks', artiest: 'X')], nummers: [nr('Straks')]),
      radio: () => false,
      platen: () {
        platenGevraagd++;
        return [Album('Dangerous', 'Michael Jackson', [nr('Jam', album: 'Dangerous')])];
      },
      opdracht: (knop, args) async {
        opdrachten.add('$knop ${args['plek'] ?? args['sleutel'] ?? ''}'.trim());
        return antwoord;
      },
      rust: const Duration(milliseconds: 20),
      wachtOpNummer: wacht,
    );
    await b.start();
    await even();
    return b;
  }

  Future<Object?> knop(String naam, [Map<String, Object?> args = const {}]) async {
    final uit = Completer<ByteData?>();
    await boodschapper.handlePlatformMessage(
        kanaal.name, kanaal.codec.encodeMethodCall(MethodCall('knop', {'knop': naam, ...args})), uit.complete);
    return kanaal.codec.decodeEnvelope((await uit.future)!);
  }

  test('zonder widget op je startscherm gebeurt er niets', () async {
    aantal = 0;
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    expect(standen, isEmpty);
    expect(platenGevraagd, 0);
    expect(scans, isEmpty);
    expect(map.listSync(), isEmpty);
  });

  test('zet je er een neer, dan krijgt hij meteen de stand', () async {
    aantal = 0;
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    await boodschapper.handlePlatformMessage(
        kanaal.name,
        kanaal.codec.encodeMethodCall(MethodCall('aantal', {'map': map.path, 'aantal': 1, 'straks': false})),
        (_) {});
    await even();
    expect(standen.single['titel'], 'A');
    expect(standen.single['straks'], isEmpty, reason: 'geen widget die ze toont');
  });

  test('de tijd die doorloopt gaat niet over het kanaal, een ander nummer wel', () async {
    await maak();
    bron.zet(() => (bron.nu = nr('A'), bron.speel = true));
    await even();
    final na = standen.length;
    for (var i = 1; i < 10; i++) {
      bron.zet(() => bron.plek = Duration(milliseconds: 30 * i));
      await even(30);
    }
    expect(standen.length, na);
    bron.zet(() => bron.nu = nr('B'));
    await even();
    expect(standen.last['titel'], 'B');
  });

  test('bezig (een wissel, een onderbreking) telt als spelen', () async {
    var bezig = true;
    await maak(bezig: () => bezig);
    bron.zet(() => bron.nu = nr('A'));
    await even();
    expect(standen.last['speelt'], isTrue);
    bezig = false;
    bron.zet(() {});
    await even();
    expect(standen.last['speelt'], isFalse);
  });

  test('hoes en scans staan als bestand in de map van de widget; een nagekomen scan van het vorige nummer niet', () async {
    hoezen['A'] = Uint8List.fromList(List.filled(200, 1));
    hoezen['B'] = Uint8List.fromList(List.filled(200, 2));
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    final hoesA = standen.last['hoes'] as String;
    expect(File('${map.path}/$hoesA').readAsBytesSync(), hoezen['A']);
    bron.zet(() => bron.nu = nr('B'));
    await even();
    expect(standen.last['hoes'], isNot(hoesA));
    expect(standen.last['schijf'], isNull);
    scans['A']!.add(WidgetScans(schijf: Uint8List.fromList(List.filled(200, 9))));
    await even();
    expect(standen.last['schijf'], isNull, reason: 'de cd van A hoort niet bij B');
    scans['B']!.add(WidgetScans(
        schijf: Uint8List.fromList(List.filled(200, 7)), achter: Uint8List.fromList(List.filled(200, 8)), vinyl: true));
    await even();
    expect(File('${map.path}/${standen.last['schijf']}').readAsBytesSync().first, 7);
    expect(File('${map.path}/${standen.last['achter']}').readAsBytesSync().first, 8);
    expect(standen.last['vinyl'], isTrue);
  });

  test('een hoes die er pas later is, komt er alsnog bij', () async {
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    expect(standen.last['hoes'], isNull);
    hoezen['A'] = Uint8List.fromList(List.filled(200, 1));
    bron.zet(() {});
    await even();
    expect(standen.last['hoes'], isNotNull);
  });

  test('een verse catalogus (hetzelfde nummer, een nieuw object) haalt de cd niet weg', () async {
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    scans['A']!.add(WidgetScans(schijf: Uint8List.fromList(List.filled(200, 7))));
    await even();
    final na = standen.length;
    expect(standen.last['schijf'], isNotNull);
    bron.zet(() => bron.nu = nr('A'));
    await even();
    expect(standen.length, na);
    expect(gevraagd, ['A'], reason: 'de scans waren er al');
  });

  test('wat geen widget meer toont, blijft niet liggen', () async {
    for (final t in ['A', 'B', 'C', 'D', 'E']) {
      hoezen[t] = Uint8List.fromList(List.filled(200, t.codeUnitAt(0)));
    }
    await maak();
    for (final t in ['A', 'B', 'C', 'D', 'E']) {
      bron.zet(() => bron.nu = nr(t));
      await even();
    }
    expect(map.listSync().length, lessThanOrEqualTo(2), reason: 'die van nu, en die van net ervoor');
    expect(File('${map.path}/${standen.last['hoes']}').existsSync(), isTrue);
  });

  test('vijf keer snel op volgende: de laatste wint', () async {
    await maak();
    for (final t in ['A', 'B', 'C', 'D', 'E']) {
      hoezen[t] = Uint8List.fromList(List.filled(200, t.codeUnitAt(0)));
      bron.zet(() => bron.nu = nr(t));
    }
    await even(80);
    expect(standen.last['titel'], 'E');
    expect(File('${map.path}/${standen.last['hoes']}').readAsBytesSync().first, 'E'.codeUnitAt(0));
    expect(standen.length, lessThanOrEqualTo(3));
  });

  test('een tweede melding in dezelfde rust gaat niet verloren', () async {
    await maak();
    bron.zet(() => (bron.nu = nr('A'), bron.vol = 10));
    await even(5);
    bron.zet(() => bron.vol = 20);
    bron.zet(() => bron.vol = 30);
    await even(80);
    expect(standen.last['volume'], 30);
  });

  group('knoppen', () {
    setUp(() => bron.nu = nr('Mooi'));

    test('afspelen, pauze, vorige, volgende', () async {
      await maak();
      for (final k in ['speel', 'pauze', 'volgende', 'vorige']) {
        expect(await knop(k), isNull);
      }
      expect(bron.gedaan, ['speel', 'pauze', 'volgende', 'vorige']);
    });

    test('shuffle en de ronde van herhalen, zoals op het vergrendelscherm', () async {
      await maak();
      await knop('shuffle');
      expect(bron.schud, isTrue);
      final ronde = <RepeatMode>[];
      for (var i = 0; i < 3; i++) {
        await knop('herhaal');
        ronde.add(bron.her);
      }
      expect(ronde, [RepeatMode.all, RepeatMode.one, RepeatMode.off]);
    });

    test('volume gaat naar de zone, met hoogstens 20 punten harder per tik', () async {
      bron.vol = 30;
      await maak();
      await knop('volume', {'vakje': 10});
      expect(bron.vol, 50);
      await knop('harder');
      expect(bron.vol, 55);
      await knop('zachter');
      expect(bron.vol, 50);
    });

    test('volume zonder zone doet hier niets: dat is de gsm zelf', () async {
      await maak();
      expect(await knop('volume', {'vakje': 5}), isNotNull);
      expect(bron.vol, isNull);
    });

    test('hartje, radio, straks, een plaat en alles schudden gaan naar de app, met hun gegevens', () async {
      await maak();
      await knop('hart');
      await knop('radio');
      await knop('straks', {'plek': 4});
      await knop('plaat', {'sleutel': 'abc'});
      await knop('schud');
      expect(opdrachten, ['hart', 'radio', 'straks 4', 'plaat abc', 'schud']);
    });

    test('een reden waarom het niet kon, komt terug', () async {
      antwoord = 'Je pc is nu niet bereikbaar';
      await maak();
      expect(await knop('schud'), 'Je pc is nu niet bereikbaar');
    });

    test('na een knop krijgt de widget altijd de echte stand, ook als er niets veranderde', () async {
      await maak();
      final na = standen.length;
      await knop('speel');
      await even();
      expect(standen.length, greaterThan(na));
    });
  });

  group('de app was dicht', () {
    test('▶ wacht tot de wachtrij terug is', () async {
      await maak(wacht: const Duration(seconds: 2));
      final f = knop('speel');
      await even();
      expect(bron.gedaan, isEmpty);
      bron.zet(() => bron.nu = nr('A'));
      expect(await f, isNull);
      expect(bron.gedaan, ['speel']);
    });

    test('komt er geen, dan zegt hij dat', () async {
      await maak();
      expect(await knop('speel'), isNotNull);
      expect(bron.gedaan, isEmpty);
    });
  });
}
