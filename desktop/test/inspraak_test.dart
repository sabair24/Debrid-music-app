// Inspreken bij "Zeg wat je wil horen" (Saber, 16-12-2026): het toestel luistert, na anderhalve seconde stilte gaat hij
// vanzelf verder, en de muziek gaat zachter en komt terug zoals ze stond.
import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:debridmusic/inspraak.dart';
import 'package:debridmusic/now_playing.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _Poort extends InspraakPoort {
  final oor = StreamController<Map<Object?, Object?>>.broadcast(sync: true);
  final gedaan = <String>[];
  String? nee;

  @override
  Stream<Map<Object?, Object?>> get hoort => oor.stream;
  @override
  Future<String?> begin({required List<String> talen, required List<String> woorden, required bool speelt}) async {
    gedaan.add('begin ${talen.first}');
    return nee;
  }

  bool vanBuiten = false;
  void Function()? bij;
  @override
  Future<bool> gevraagd() async {
    final v = vanBuiten;
    vanBuiten = false;
    return v;
  }

  @override
  void bijVraag(void Function()? f) => bij = f;

  @override
  Future<void> stop() async => gedaan.add('stop');
  @override
  Future<void> weg() async => gedaan.add('weg');

  void luistert() => oor.add({'soort': 'luistert'});
  void woorden(String t, {List<String> ook = const [], bool klaar = false}) =>
      oor.add({'soort': 'woorden', 'tekst': t, 'ook': ook, 'klaar': klaar});
  void fout(String code) => oor.add({'soort': 'fout', 'code': code});
}

void main() {
  late _Poort poort;
  late List<String> geluid;
  late Inspraak oor;
  setUp(() {
    poort = _Poort();
    geluid = [];
    MuziekZachter.vergeet();
    oor = Inspraak(poort: poort, zachter: MuziekZachter(hier: (aan) => geluid.add(aan ? 'zacht' : 'terug')));
  });

  (String? tekst, bool klaar) luister(FakeAsync tijd, void Function() doe) {
    Verstaan? uit;
    var klaar = false;
    oor.luister(InspraakTaal.nl).then((v) {
      uit = v;
      klaar = true;
    });
    tijd.flushMicrotasks();
    doe();
    tijd.flushMicrotasks();
    return (uit?.tekst, klaar);
  }

  test('DE KERN: na anderhalve seconde stilte vanzelf verder, met de beste lezing van het toestel', () {
    fakeAsync((tijd) {
      final uit = luister(tijd, () {
        poort.luistert();
        expect(inspraakLuistert.value, isTrue);
        tijd.elapse(const Duration(seconds: 2)); // even nadenken mag
        poort.woorden('speel a lane');
        expect(oor.tekst, 'speel a lane');
        tijd.elapse(const Duration(milliseconds: 1400));
        poort.woorden('speel a lane van wes'); // een nieuw woord: de stilte begint opnieuw
        tijd.elapse(const Duration(milliseconds: 1400));
        expect(oor.fase, InspraakFase.luistert);
        tijd.elapse(const Duration(milliseconds: 200));
        expect(oor.fase, InspraakFase.rondtAf);
        expect(poort.gedaan, contains('stop'));
        poort.woorden('speel Alane van Wes', ook: ['speel a lane van west'], klaar: true);
      });
      expect(uit, ('speel Alane van Wes', true));
      expect(geluid, ['zacht', 'terug']);
      expect(inspraakLuistert.value, isFalse);
      expect(oor.fase, InspraakFase.stil);
      expect(oor.fout, isNull);
    });
  });

  test('komt de beste lezing niet, dan wat er al stond', () {
    fakeAsync((tijd) {
      expect(
          luister(tijd, () {
            poort.luistert();
            poort.woorden('pauze');
            tijd.elapse(kInspraakStilte + kInspraakAfronden + const Duration(milliseconds: 10));
          }),
          ('pauze', true));
      // Een toestel dat pas na de woorden een fout geeft, gooit ze niet weg.
      expect(
          luister(tijd, () {
            poort.luistert();
            poort.woorden('volgende');
            poort.fout('net');
          }),
          ('volgende', true));
      expect(oor.fout, isNull);
    });
  });

  test('niets gehoord, geen recht, of de app uit beeld: gewone taal, of gewoon stil', () {
    fakeAsync((tijd) {
      expect(luister(tijd, () {
        poort.luistert();
        tijd.elapse(kInspraakEerste + const Duration(milliseconds: 10));
      }), (null, true));
      expect(oor.fout, contains('hoorde niets'));
      poort.nee = 'recht';
      geluid.clear();
      expect(luister(tijd, () {}), (null, true));
      expect(oor.fout, allOf(contains('microfoon niet gebruiken'), contains('instellingen')));
      expect(geluid, isEmpty, reason: 'er is nooit geluisterd');
      // Eén keer nee: Android vraagt het gewoon nog eens (Shield, 18-12-2026).
      poort.nee = 'rechtnogeens';
      expect(luister(tijd, () {}), (null, true));
      expect(oor.fout, allOf(contains('nog eens'), contains('Toestaan'), isNot(contains('instellingen'))));
      poort.nee = null;
      expect(luister(tijd, () {
        poort.luistert();
        poort.fout('weg');
      }), (null, true));
      expect(oor.fout, isNull);
      expect(geluid, ['zacht', 'terug']);
    });
  });

  test('zelf stoppen: met woorden gaat hij verder, zonder is het niets; en een tweede microfoon neemt over', () {
    fakeAsync((tijd) {
      expect(luister(tijd, () {
        poort.luistert();
        poort.woorden('volume dertig');
        oor.klaar();
        poort.woorden('volume 30', klaar: true);
      }), ('volume 30', true));
      Verstaan? eerste;
      var klaar = false;
      oor.luister(InspraakTaal.nl).then((v) {
        eerste = v;
        klaar = true;
      });
      final tweede = Inspraak(poort: poort);
      unawaited(tweede.luister(InspraakTaal.en));
      tijd.flushMicrotasks();
      expect((eerste, klaar), (null, true));
      expect(tweede.bezig, isTrue);
      expect(inspraakLuistert.value, isTrue);
      expect(poort.gedaan.last, 'begin en-US');
      tweede.dispose();
      expect(inspraakLuistert.value, isFalse);
    });
  });

  test('nooit langer dan het toestel kan', () {
    fakeAsync((tijd) {
      expect(luister(tijd, () {
        poort.luistert();
        for (var i = 0; i < 60 && oor.fase != InspraakFase.rondtAf; i++) {
          poort.woorden('woord $i');
          tijd.elapse(const Duration(seconds: 1));
        }
        tijd.elapse(kInspraakAfronden);
      }).$2, isTrue);
      expect(tijd.elapsed, lessThan(const Duration(seconds: 50)));
    });
  });

  group('de muziek', () {
    test('DE KERN: elke speaker zachter, en daarna precies zijn eigen stand terug', () async {
      final gestuurd = <(String, int)>[];
      final z = MuziekZachter(
          hier: (_) {},
          elders: () => [(id: 'a', volume: 30), (id: 'b', volume: 7), (id: 'stil', volume: 3), (id: 'x', volume: -1)],
          stuur: (id, v) async {
            gestuurd.add((id, v));
            return null;
          });
      z.begin();
      expect(MuziekZachter.stond('a'), 30, reason: '"zachter" rekent met wat je hoorde');
      z.terug();
      await z.klaar;
      expect(gestuurd, [('a', 12), ('b', 3), ('a', 30), ('b', 7)]);
      expect(MuziekZachter.stond('a'), 30, reason: 'de speaker meldt zijn stand pas iets later');
      expect(MuziekZachter.stond('stil'), isNull);
    });

    test('twee keer kort na elkaar praten: niet rekenen met de demping', () async {
      var meldt = 30;
      final gestuurd = <int>[];
      MuziekZachter nieuw() => MuziekZachter(
          hier: (_) {},
          elders: () => [(id: 'a', volume: meldt)],
          stuur: (id, v) async {
            gestuurd.add(v);
            return null;
          });
      final een = nieuw()..begin();
      meldt = 12; // de lijst meldt de gedempte stand, en loopt achter
      een.terug();
      await een.klaar;
      final twee = nieuw()..begin();
      twee.terug();
      await twee.klaar;
      expect(gestuurd, [12, 30, 12, 30]);
    });

    test('mislukt het terugzetten, dan nog eens', () {
      fakeAsync((tijd) {
        final gestuurd = <int>[];
        final z = MuziekZachter(
            hier: (_) {},
            elders: () => [(id: 'a', volume: 40)],
            stuur: (id, v) async {
              gestuurd.add(v);
              if (gestuurd.length == 2) throw const SocketException('weg');
              return null;
            });
        z.begin();
        z.terug();
        tijd.elapse(const Duration(seconds: 2));
        expect(gestuurd, [16, 40, 40]);
      });
    });

    test('de herkenner van Android vraagt het geluid: de muziek stopt daar niet voor', () {
      for (final soort in AudioInterruptionType.values) {
        expect(
            bijOnderbreking(begint: true, soort: soort, speelt: true, zelfGepauzeerd: false, inspraak: true),
            Onderbreking.niets);
      }
      expect(
          bijOnderbreking(begint: true, soort: AudioInterruptionType.pause, speelt: true, zelfGepauzeerd: false),
          Onderbreking.pauzeren,
          reason: 'een gesprek wel');
    });
  });

  test('het model krijgt ook de andere lezingen, en weet dat het gesproken is', () {
    expect(const Verstaan('speel a lane', ['speel Alane', 'speel a lane', ' ']).voorModel(),
        'speel a lane\n(ingesproken, ook verstaan als: speel Alane)');
    expect(const Verstaan('pauze').voorModel(), 'pauze\n(ingesproken)');
    expect(const Verstaan('speel kwien').voorModel(['Queen']),
        'speel kwien\n(ingesproken; in de bibliotheek klinkt zo: Queen)');
    // Alleen dan: bij een getypte zin ging het model ervan twijfelen aan namen die juist staan.
    expect(opdrachtBody(const Verstaan('speel kwien').voorModel())['system'], '$kOpdrachtUitleg$kInspraakUitleg');
    expect(opdrachtBody('speel alane van wes (ingesproken versie)')['system'], kOpdrachtUitleg);
    expect(kInspraakUitleg, contains('in de bibliotheek klinkt zo'));
  });

  test('de namen die het toestel moet kennen: kamers en lijsten eerst, en nooit meer dan Apple aanneemt', () {
    final w = inspraakWoorden(
        zones: ['Hal', 'LS50', 'Hal'],
        lijsten: ['Feest', 'x', 'y' * 60],
        artiesten: [for (var i = 0; i < 300; i++) 'Artiest $i']);
    expect(w.take(2), ['Hal', 'LS50']);
    expect(w, containsAllInOrder(['Radio edit', 'Feest', 'Artiest 0']));
    expect(w, hasLength(100));
    expect(w.toSet(), hasLength(100));
  });

  // Saber, 16-12-2026: de microfoon ook "buiten de app".
  test('"Inspreken" op het icoon: één keer open, ook als de app daar pas door begon, en niet meer na het sluiten',
      () async {
    final poort = _Poort()..vanBuiten = true;
    var open = 0;
    final los = volgInspraakVanBuiten(() async => open++, poort);
    await pumpEventQueue();
    expect(open, 1, reason: 'de app begon erdoor');
    poort.bij!();
    await pumpEventQueue();
    expect(open, 1, reason: 'niets gevraagd');
    poort.vanBuiten = true;
    poort.bij!();
    await pumpEventQueue();
    expect(open, 2);
    los();
    expect(poort.bij, isNull);
  });

  group('op het toestel', () {
    String lees(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
    test('de iPad en de Mac draaien hetzelfde, en het staat in beide projecten', () {
      expect(lees('ios/Runner/Inspraak.swift'), lees('macos/Runner/Inspraak.swift'));
      for (final p in ['ios', 'macos']) {
        final x = lees('$p/Runner.xcodeproj/project.pbxproj');
        expect(RegExp(r'Inspraak\.swift').allMatches(x), hasLength(6), reason: p);
        final info = lees('$p/Runner/Info.plist');
        expect(info, contains('<key>NSMicrophoneUsageDescription</key>'), reason: 'zonder valt de app om');
        expect(info, contains('<key>NSSpeechRecognitionUsageDescription</key>'));
      }
      for (final e in ['Release', 'DebugProfile']) {
        expect(lees('macos/Runner/$e.entitlements'), contains('com.apple.security.device.audio-input'));
      }
    });

    test('op de Shield is de kaart op Start zelf de microfoon', () {
      expect(lees('lib/main.dart'),
          contains('onPressed: () => toonRadioUitZin(context, inspreken: isTv && inspraakKan.value),'));
    });

    test('"Inspreken" op het icoon: gsm, iPad en Mac', () {
      final k = lees('android/app/src/main/kotlin/com/debridmusic/app/Inspraak.kt');
      expect(k, contains('.setIntent(Intent(context, MainActivity::class.java).setAction(ACTIE))'));
      final a = lees('android/app/src/main/kotlin/com/debridmusic/app/MainActivity.kt');
      expect(a, matches(RegExp(r'if \(savedInstanceState == null\) \{[^}]*bekijkOpdracht\(intent\)')),
          reason: 'niet weer luisteren als Android een opgeruimd scherm terugzet');
      expect(a, contains('override fun onNewIntent(intent: Intent) {\n        super.onNewIntent(intent)\n'));
      expect(a, contains('FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY'), reason: 'niet weer luisteren uit de recente apps');
      final soort = RegExp(r'static let snelkoppeling = "([^"]+)"').firstMatch(lees('ios/Runner/Inspraak.swift'))!;
      expect(lees('ios/Runner/Info.plist'),
          contains('<key>UIApplicationShortcutItemType</key>\n\t\t\t<string>${soort[1]}</string>'));
      expect('Inspraak.vanBuiten()'.allMatches(lees('ios/Runner/SceneDelegate.swift')), hasLength(2),
          reason: 'uit het niets, en terwijl de app al liep');
      expect(lees('macos/Runner/AppDelegate.swift'), contains('override func applicationDockMenu('));
    });

    test('Android: na één nee nog eens vragen, pas daarna de instellingen', () {
      final k = lees('android/app/src/main/kotlin/com/debridmusic/app/Inspraak.kt');
      expect(k, contains('activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)'));
      expect(k, contains('result.success(if (nogEens) "rechtnogeens" else "recht")'));
      expect(k, contains('zonderAntwoord = uitslag.isEmpty()'));
    });

    test('Android: het recht, en de herkenner zichtbaar', () {
      final m = lees('android/app/src/main/AndroidManifest.xml');
      expect(m, contains('android.permission.RECORD_AUDIO'));
      expect(m, contains('android:name="android.hardware.microphone" android:required="false"'),
          reason: 'de Shield heeft er geen');
      expect(m, contains('android.speech.RecognitionService'));
    });
  });
}
