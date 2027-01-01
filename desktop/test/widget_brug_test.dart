import 'dart:async';
import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/opdracht_herkomst.dart';
import 'package:debridmusic/player.dart' show NowPlayingSource, RepeatMode;
import 'package:debridmusic/widget_brug.dart';
import 'package:debridmusic/widget_stand.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// De muziekwidget op de gsm (Saber, 28-12-2026): wat er over het kanaal gaat, en wat een knop doet.
Track nr(String titel, {String album = 'Starboy'}) =>
    Track(path: '/m/$album/$titel.flac', title: titel, artist: 'The Weeknd', album: album);

class Bron extends ChangeNotifier implements NowPlayingSource {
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
  void pauzeer() {
    kant = kantNu;
    gedaan.add('pauze');
  }

  Opdrachtkant? kant;
  @override
  Future<void> next() async => gedaan.add('volgende');
  @override
  Future<void> prev() async => gedaan.add('vorige');
  @override
  void seek(Duration d) => gedaan.add('spoel ${d.inMilliseconds}');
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
  String? antwoord, fout;
  var aantal = 1, platenGevraagd = 0;
  late List<Album> platenNu;
  late List<int> gedruktVoor;
  late Completer<void> zone;
  late List<String> logboek;
  Future<void> Function()? vers;

  setUp(() {
    logboek = [];
    vers = null;
    map = Directory.systemTemp.createTempSync('widget_brug_');
    bron = Bron();
    standen = [];
    hoezen = {};
    scans = {};
    opdrachten = [];
    gevraagd = [];
    antwoord = null;
    fout = null;
    aantal = 1;
    platenGevraagd = 0;
    platenNu = [Album('Dangerous', 'Michael Jackson', [nr('Jam', album: 'Dangerous')])];
    gedruktVoor = [];
    zone = Completer<void>()..complete();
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

  Future<WidgetBrug> maak(
      {bool Function()? bezig, Duration wacht = const Duration(milliseconds: 200), WidgetKant? kant}) async {
    final b = WidgetBrug(
      kant: kant ?? const KanaalKant(),
      bron: bron,
      bezig: bezig ?? () => false,
      hoesVan: (t) => hoezen[t.title],
      scansVan: (t) {
        gevraagd.add(t.title);
        return (scans[t.title] ??= StreamController<WidgetScans>.broadcast()).stream;
      },
      hart: (t) => t.title == 'Mooi',
      waar: () => bron.vol == null ? null : 'Woonkamer',
      volume: () => bron.vol,
      zetVolume: (v) => bron.zet(() => bron.vol = v),
      druk: () => gedruktVoor.add(bron.gedaan.length),
      zoneKlaar: () => zone.future,
      vraagVers: () async => vers?.call(),
      wachtOpBeeld: const Duration(milliseconds: 150),
      fout: () => fout,
      straks: () => (regels: const [StraksRegel(plek: 1, titel: 'Straks', artiest: 'X')], nummers: [nr('Straks')]),
      radio: () => false,
      platen: () {
        platenGevraagd++;
        return platenNu;
      },
      opdracht: (knop, args) async {
        opdrachten.add('$knop ${args['plek'] ?? args['sleutel'] ?? ''}'.trim());
        return antwoord;
      },
      rust: const Duration(milliseconds: 20),
      wachtOpNummer: wacht,
      log: logboek.add,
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

  test('net gestart door een tik: hartje, shuffle, herhalen en straks wachten op de rij van de vorige keer', () async {
    for (final k in ['hart', 'shuffle', 'herhaal', 'straks']) {
      bron = Bron();
      opdrachten.clear();
      await maak();
      final uit = knop(k);
      await even();
      expect(opdrachten, isEmpty, reason: k);
      expect((bron.schud, bron.her), (false, RepeatMode.off), reason: k);
      // De rij komt terug, met shuffle uit en herhalen op alles.
      bron.zet(() => bron
        ..her = RepeatMode.all
        ..nu = nr('A'));
      expect(await uit, isNull, reason: k);
      if (k == 'shuffle') {
        expect(bron.schud, isTrue);
      } else if (k == 'herhaal') {
        expect(bron.her, RepeatMode.one);
      } else {
        expect(opdrachten.single.split(' ').first, k);
      }
    }
  });

  // Speelt de muziek op een speaker en staat de app niet open, dan bevriest Android haar: de widget bleef op een oud
  // nummer staan (Saber, 28-12-2026: "nu speelt er iets anders dan wat de widget toont").
  group('de widget vraagt zelf of het nog klopt', () {
    setUp(() => bron
      ..nu = nr('A')
      ..speel = true
      ..vol = 40);

    test('DE KERN: eerst de pc, dan de stand, en dan pas klaar', () async {
      await maak();
      expect(standen.last['titel'], 'A');
      vers = () async {
        await even(20);
        hoezen['B'] = Uint8List.fromList(List.filled(300, 7));
        bron.zet(() => bron.nu = nr('B'));
      };
      expect(await knop('ververs'), isNull);
      expect(standen.last['titel'], 'B');
      expect(standen.last['hoes'], isNotNull);
      expect(gedruktVoor, isEmpty, reason: 'dit is geen druk van jou: de mediadienst mag er niet op starten');
      expect(bron.gedaan, isEmpty);
    });

    test('klopt het nog, dan gaat er niets naar het toestel', () async {
      await maak();
      final eerst = standen.length;
      expect(await knop('ververs'), isNull);
      expect(standen.length, eerst);
    });

    test('wacht even op de hoes van een nieuw nummer: daarna staat de app weer stil', () async {
      await maak();
      vers = () async {
        bron.zet(() => bron.nu = nr('B'));
        unawaited(even(70).then((_) {
          hoezen['B'] = Uint8List.fromList(List.filled(300, 8));
          bron.zet(() {});
        }));
      };
      await knop('ververs');
      expect(standen.last['hoes'], isNotNull);
    });

    test('DE GRENS: geen pc is geen melding op de widget', () async {
      await maak();
      vers = () async => throw const SocketException('weg');
      expect(await knop('ververs'), isNull);
      expect(standen.last['titel'], 'A');
    });
  });

  test('komt er geen rij terug, dan zeggen hartje en straks dat', () async {
    await maak(wacht: const Duration(milliseconds: 40));
    expect(await knop('hart'), 'Er staat niets klaar');
    expect(await knop('straks'), 'Er staat niets klaar');
    expect(opdrachten, isEmpty);
  });

  test('hetzelfde beeld tweemaal tegelijk: één keer geschreven, en geen fout', () async {
    await maak();
    bron.zet(() => bron.nu = nr('A'));
    await even();
    Uint8List beeld() => Uint8List.fromList(List.filled(200000, 5));
    for (var i = 0; i < 12; i++) {
      scans['A']!.add(WidgetScans(schijf: beeld()));
    }
    await even(200);
    expect(logboek, isEmpty);
    expect(File('${map.path}/${standen.last['schijf']}').existsSync(), isTrue);
  });

  test('het opruimen haalt niets weg wat er net bij kwam', () async {
    await maak();
    for (var i = 0; i < 40; i++) {
      hoezen['N$i'] = Uint8List.fromList(List.filled(20000, i + 1));
      bron.zet(() => bron.nu = nr('N$i'));
      await even(i % 8);
      (scans['N$i'] ??= StreamController<WidgetScans>.broadcast()).add(WidgetScans(
          schijf: Uint8List.fromList(List.filled(20000, i + 101)),
          achter: Uint8List.fromList([...List.filled(20000, i + 101), 3])));
      await even(60);
      final s = standen.last;
      for (final k in ['hoes', 'schijf', 'achter']) {
        if (s[k] != null) expect(File('${map.path}/${s[k]}').existsSync(), isTrue, reason: 'nummer $i: $k');
      }
    }
    expect(logboek, isEmpty);
    expect(map.listSync().length, lessThan(12), reason: 'oude beelden gaan weg');
  });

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

  test('hoes en scans staan als bestand in de map van de widget; een late scan van het vorige nummer niet', () async {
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

  test('speelt er niets, dan komen de laatste platen met de bibliotheek, en hun hoezen zodra die er zijn', () async {
    platenNu = const [];
    final b = await maak();
    expect(standen.last['platen'], isEmpty);
    platenNu = [Album('Dangerous', 'Michael Jackson', [nr('Jam', album: 'Dangerous')])];
    b.kijk();
    await even(60);
    expect([for (final p in standen.last['platen'] as List) (p as Map)['titel']], ['Dangerous']);
    expect(((standen.last['platen'] as List).single as Map)['hoes'], isNull);
    hoezen['Jam'] = Uint8List.fromList(List.filled(200, 7));
    b.kijk();
    await even(60);
    expect(((standen.last['platen'] as List).single as Map)['hoes'], isNotNull);
  });

  test('stond er al een nummer klaar voor de bibliotheek er was, dan komen de laatste platen er toch', () async {
    platenNu = const [];
    bron.nu = nr('Reminder');
    final b = await maak();
    expect(standen.last['platen'], isEmpty);
    platenNu = [Album('Dangerous', 'Michael Jackson', [nr('Jam', album: 'Dangerous')])];
    b.kijk();
    await even(60);
    hoezen['Jam'] = Uint8List.fromList(List.filled(200, 7));
    b.kijk();
    await even(60);
    expect(((standen.last['platen'] as List).single as Map)['hoes'], isNotNull);
    // Compleet: dan kost een volgende melding de bibliotheek niets meer.
    final gevraagdTot = platenGevraagd;
    bron.zet(() => bron.schud = true);
    await even(60);
    expect(platenGevraagd, gevraagdTot);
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

    test('een opdracht van de widget zegt dat ook (voor zones.log op de pc)', () async {
      await maak();
      await knop('pauze');
      expect(bron.kant, Opdrachtkant.widget);
    });

    test('elke knop telt als een druk van hier, voor hij iets doet', () async {
      await maak();
      bron.zet(() => bron.nu = nr('A'));
      await knop('pauze');
      await knop('hart');
      expect(bron.gedaan, ['pauze']);
      expect(gedruktVoor, [0, 1], reason: 'de eerste keer was er nog niets gedaan');
    });

    test('net gestart: eerst weten welke speaker gekozen is, dan pas doen en tonen', () async {
      zone = Completer<void>();
      await maak();
      bron.zet(() => bron.nu = nr('Van de gsm'));
      final k = knop('pauze');
      await even(60);
      expect(standen, isEmpty, reason: 'de widget toont nog wat er op de speaker speelt');
      expect(bron.gedaan, isEmpty);
      bron.zet(() => bron.nu = nr('Van de speaker'));
      zone.complete();
      await k;
      await even(60);
      expect(bron.gedaan, ['pauze']);
      expect(standen.map((s) => s['titel']).toSet(), {'Van de speaker'});
    });

    test('speelt de gsm zelf al, dan wacht de widget daar niet op', () async {
      zone = Completer<void>();
      await maak(bezig: () => true);
      bron.zet(() => bron.nu = nr('Van de gsm'));
      await even(60);
      expect(standen.last['titel'], 'Van de gsm');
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

    test('een speaker die niet luistert, zegt dat op de widget: een melding in de app ziet niemand', () async {
      await maak();
      bron.zet(() => bron.nu = nr('A'));
      await even();
      expect(standen.last['fout'], isNull);
      fout = 'Woonkamer is niet bereikbaar';
      bron.zet(() {});
      await even();
      expect(standen.last['fout'], 'Woonkamer is niet bereikbaar');
    });

    test('de gsm krijgt geen geluid: de cd staat stil, ook tussen twee pogingen, tot er weer muziek is', () async {
      await maak();
      bron.zet(() => bron
        ..nu = nr('A')
        ..speel = true
        ..plek = const Duration(seconds: 10));
      await even();
      expect(standen.last['speelt'], isTrue);
      fout = 'Er komt geen geluid — staat de pc aan?';
      bron.zet(() {});
      await even();
      expect(standen.last['speelt'], isFalse);
      expect(standen.last['fout'], 'Er komt geen geluid');
      fout = null; // hij probeert het nog eens, en dan wist de speler de fout
      bron.zet(() => bron.plek = Duration.zero);
      await even();
      expect(standen.last['speelt'], isFalse, reason: 'er klinkt nog niets');
      expect(standen.last['fout'], 'Er komt geen geluid');
      bron.zet(() => bron.plek = const Duration(milliseconds: 900));
      await even();
      expect(standen.last['speelt'], isTrue);
      expect(standen.last['fout'], isNull);
    });

    test('een ander nummer na een fout begint schoon', () async {
      await maak();
      fout = 'Je pc is niet te bereiken';
      bron.zet(() => bron
        ..nu = nr('A')
        ..speel = true);
      await even();
      expect(standen.last['speelt'], isFalse);
      fout = null;
      bron.zet(() => bron.nu = nr('B'));
      await even();
      expect(standen.last['speelt'], isTrue);
      expect(standen.last['fout'], isNull);
    });

    test('een speaker die een opdracht weigert, speelt gewoon verder', () async {
      await maak();
      fout = 'De gsm slaapt';
      bron.zet(() => bron
        ..nu = nr('A')
        ..speel = true
        ..vol = 40);
      await even();
      expect(standen.last['speelt'], isTrue);
      expect(standen.last['fout'], 'De gsm slaapt');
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

  group('het venstertje op de pc is ook een toestel (Saber, 28-12-2026)', () {
    late Kant kant;
    Future<WidgetBrug> metKant() async {
      kant = Kant(map.path);
      return maak(kant: kant);
    }

    test('de stand gaat naar het venstertje, niet over het kanaal van de gsm', () async {
      bron.zet(() => bron.nu = nr('Mooi'));
      await metKant();
      await even(60);
      expect(kant.standen.last.titel, 'Mooi');
      expect(standen, isEmpty);
    });

    test('dicht: geen stand meer; weer open: meteen een verse', () async {
      bron.zet(() => bron.nu = nr('Mooi'));
      await metKant();
      await even(60);
      await kant.terug('aantal', {'aantal': 0});
      final toen = kant.standen.length;
      bron.zet(() => bron.nu = nr('Ander'));
      await even(260);
      expect(kant.standen, hasLength(toen));
      await kant.terug('aantal', {'aantal': 1});
      await even(260);
      expect(kant.standen.last.titel, 'Ander');
    });

    test('een schuif zegt precies hoe hard', () async {
      bron.zet(() {
        bron.nu = nr('Mooi');
        bron.vol = 40;
      });
      await metKant();
      expect(await kant.terug('knop', {'knop': 'volume', 'op': 63}), isNull);
      expect(bron.vol, 63);
      await kant.terug('knop', {'knop': 'volume', 'op': 140});
      expect(bron.vol, 100);
    });

    test('spoelen op de tijdbalk', () async {
      bron.zet(() => bron.nu = nr('Mooi'));
      await metKant();
      expect(await kant.terug('knop', {'knop': 'spoel', 'ms': 61000}), isNull);
      expect(bron.gedaan, ['spoel 61000']);
    });
  });
}

class Kant implements WidgetKant {
  Kant(this.map);
  final String map;
  final standen = <WidgetStand>[];
  late Future<Object?> Function(String wat, Map<String, Object?> args) terug;

  @override
  Future<Map<String, Object?>?> klaar(Future<Object?> Function(String wat, Map<String, Object?> args) terug) async {
    this.terug = terug;
    return {'map': map, 'aantal': 1, 'straks': false};
  }

  @override
  Future<void> stand(WidgetStand s) async => standen.add(s);
}
