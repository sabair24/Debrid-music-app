// "Heb ik dit al?" bij dezelfde titel maar een andere lengte: luisteren in plaats van raden.
//
// Saber, 29-12-2026: "maria van ricky martin bestaat in het engels en spaans e, hoe onderscheiden we dit ?" — en "2.
// ja" op
// "de app bij dezelfde titel maar een andere lengte ook naar de klank laten luisteren". Deezer kent twee opnames die
// allebei "María" heten: 4:30 en 4:23. Zoeken en de albumpagina keken alleen naar artiest en titel, en noemden ze
// allebei
// "heb je al".
import 'dart:io';

import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/ids.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show AndereVersieRegel;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart' show setAppDirForTest;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/zelfde_opname.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  late Directory map;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_opname_');
    setAppDirForTest(map.path);
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  Track nummer(String titel, int sec, {String pad = '', String artiest = 'Ricky Martin'}) => Track(
    path: pad.isEmpty ? '${map.path}${Platform.pathSeparator}$titel $sec.flac' : pad,
    title: titel,
    artist: artiest,
    album: 'Maria',
    duration: Duration(seconds: sec),
  );

  LibraryStore winkel(List<Track> nummers) => LibraryStore()
    ..tracks.addAll(nummers)
    ..rebuildAlbums();

  group('het oordeel', () {
    test('uit de overeenkomst: onder 0,80 een andere opname, zonder meting geen oordeel', () {
      expect(opnameOordeelUit(0.62), OpnameOordeel.anders);
      expect(opnameOordeelUit(0.7999), OpnameOordeel.anders);
      expect(opnameOordeelUit(0.80), OpnameOordeel.zelfde, reason: 'twijfel telt als "heb je al", zoals het was');
      expect(opnameOordeelUit(0.97), OpnameOordeel.zelfde);
      expect(opnameOordeelUit(null), isNull);
    });

    test('elke vraag één keer, één tegelijk, en onthouden over een herstart', () async {
      final vragen = <String>[];
      var tegelijk = 0, meest = 0;
      Future<OpnameOordeel?> luister(Track eigen, String a, String t, int s) async {
        vragen.add('$t $s');
        meest = ++tegelijk > meest ? tegelijk : meest;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        tegelijk--;
        return s == 263 ? OpnameOordeel.anders : OpnameOordeel.zelfde;
      }

      final bestand = '${map.path}${Platform.pathSeparator}zelfde_opname.json';
      final v = Opnamevergelijker(luister: luister, bestand: bestand);
      var gemeld = 0;
      v.addListener(() => gemeld++);
      final eigen = nummer('Maria', 269);
      expect(v.oordeel(eigen, 'Ricky Martin', 'María', 263), isNull, reason: 'nog niet geluisterd');
      expect(v.oordeel(eigen, 'Ricky Martin', 'María', 263), isNull);
      expect(v.oordeel(eigen, 'Ricky Martin', 'María', 300), isNull);
      await v.klaar();
      expect(vragen, ['María 263', 'María 300']);
      expect(meest, 1);
      expect(gemeld, 2);
      expect(v.oordeel(eigen, 'Ricky Martin', 'María', 263), OpnameOordeel.anders);
      expect(v.oordeel(eigen, 'Ricky Martin', 'María', 300), OpnameOordeel.zelfde);

      final opnieuw = Opnamevergelijker(luister: luister, bestand: bestand);
      await opnieuw.laad();
      expect(opnieuw.oordeel(eigen, 'RICKY MARTIN', 'Maria', 263), OpnameOordeel.anders);
      expect(vragen, hasLength(2));
    });

    test('lukte het luisteren niet, dan geen oordeel, en niet bij elke herbouw opnieuw', () async {
      var n = 0;
      final v = Opnamevergelijker(
        luister: (_, _, _, _) async {
          n++;
          throw const SocketException('geen net');
        },
      );
      final eigen = nummer('Maria', 269);
      for (var i = 0; i < 5; i++) {
        expect(v.oordeel(eigen, 'Ricky Martin', 'María', 263), isNull);
        await v.klaar();
      }
      expect(n, 1);
    });
  });

  group('de bibliotheek', () {
    test('María: 4:30 is de jouwe, 4:23 pas niet meer als geluisterd is dat het een andere is', () async {
      final eigen = nummer('Maria', 269);
      final lib = winkel([eigen]);
      final v = Opnamevergelijker(luister: (_, _, _, s) async => OpnameOordeel.anders);
      lib.opnames = v;
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 270), same(eigen));
      expect(v.bezig, isFalse, reason: 'bij dezelfde lengte valt er niets te luisteren');
      expect(
        lib.eigenOpname('Ricky Martin', 'María', seconden: 263),
        same(eigen),
        reason: 'tot het bewezen is: heb je al',
      );
      var gemeld = 0;
      lib.addListener(() => gemeld++);
      await v.klaar();
      expect(gemeld, greaterThan(0), reason: 'de knop op het scherm moet mee veranderen');
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 263), isNull);
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 270), same(eigen));
    });

    test('een andere lengte van dezelfde opname blijft "heb je al"', () async {
      final eigen = nummer('Hot Stuff', 227, artiest: 'Donna Summer');
      final lib = winkel([eigen])..opnames = Opnamevergelijker(luister: (_, _, _, _) async => OpnameOordeel.zelfde);
      lib.eigenOpname('Donna Summer', 'Hot Stuff', seconden: 315);
      await lib.opnames!.klaar();
      expect(lib.eigenOpname('Donna Summer', 'Hot Stuff', seconden: 315), same(eigen));
    });

    test('heb je ze allebei, dan is elk zijn eigen lengte', () {
      final es = nummer('María', 263), mix = nummer('Maria', 269);
      final lib = winkel([mix, es])..opnames = Opnamevergelijker(luister: (_, _, _, _) async => null);
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 263), same(es));
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 270), same(mix));
    });

    test('zonder lengte, of zonder luisteraar: zoals het was', () {
      final eigen = nummer('Maria', 269);
      final lib = winkel([eigen]);
      expect(lib.eigenOpname('Ricky Martin', 'María'), same(eigen));
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 0), same(eigen));
      expect(lib.eigenOpname('Ricky Martin', 'María', seconden: 263), same(eigen));
      expect(lib.eigenOpname('Ricky Martin', 'Livin la vida loca', seconden: 263), isNull);
    });

    test('ook op een albumpagina, met de tracklijst', () async {
      final lib = winkel([nummer('Maria', 269)])
        ..opnames = Opnamevergelijker(luister: (_, _, _, _) async => OpnameOordeel.anders);
      Track? op() => lib.ownedOpPlaat('Ricky Martin', 'María', albumTitels: ['Fuego de noche', 'María'], seconden: 263);
      expect(op(), isNotNull);
      await lib.opnames!.klaar();
      expect(op(), isNull);
    });
  });

  // Saber, 01-01-2027, bij Street Life op een andere plaat (3:48 tegen zijn 4:17): "dit zijn 2 verschillende versies, de
  // app moet herkennen dat ik die versie niet heb, want kan die dan niet downloaden, kijk naar de speeltijd ook".
  group('een andere lengte is een andere versie', () {
    late LibraryStore lib;
    late Track eigen;
    var geluisterd = 0;
    OpnameOordeel? zegt;
    setUp(() {
      geluisterd = 0;
      zegt = null;
      eigen = nummer('Street Life', 257, artiest: 'Randy Crawford');
      lib = winkel([eigen])
        ..opnames = Opnamevergelijker(luister: (_, _, _, _) async {
          geluisterd++;
          return zegt;
        });
    });
    Track? versie(int? s) => lib.eigenVersie('Randy Crawford', 'Street Life', seconden: s);
    Track? opPlaat(int? s) =>
        lib.ownedOpPlaat('Randy Crawford', 'Street Life', albumTitels: ['Street Life', 'Imagine'], seconden: s);

    test('DE KERN: 3:48 heb je niet, ook niet op een albumpagina; 4:17 wel', () {
      expect(versie(228), isNull);
      expect(opPlaat(228), isNull);
      for (final s in [257, 254, 262, null, 0]) {
        expect(versie(s), same(eigen), reason: '$s');
        expect(opPlaat(s), same(eigen), reason: '$s');
      }
      expect(geluisterd, 0, reason: 'de speeltijd zegt genoeg');
    });

    test('ook als het dezelfde opname is, korter geknipt', () async {
      zegt = OpnameOordeel.zelfde;
      lib.eigenOpname('Randy Crawford', 'Street Life', seconden: 228);
      await lib.opnames!.klaar();
      expect(lib.eigenOpname('Randy Crawford', 'Street Life', seconden: 228), same(eigen));
      expect(versie(228), isNull);
      expect(opPlaat(228), isNull);
    });

    test('tot en met twaalf seconden kan het ook de uitloop zijn: luisteren, en tot dan heb je hem', () async {
      zegt = OpnameOordeel.anders;
      expect(versie(269), same(eigen));
      expect(versie(270), isNull);
      await lib.opnames!.klaar();
      expect(geluisterd, 1);
      expect(versie(269), isNull);
    });

    test('kon er niet geluisterd worden, dan beslist de speeltijd ook elders', () {
      expect(lib.eigenOpname('Randy Crawford', 'Street Life', seconden: 228), isNull);
      expect(lib.eigenOpname('Randy Crawford', 'Street Life', seconden: 263), same(eigen));
    });

    test('heb je ze allebei, dan is 3:48 die van 3:48', () {
      final kort = nummer('Street Life', 229, artiest: 'Randy Crawford');
      lib
        ..tracks.add(kort)
        ..rebuildAlbums();
      expect(versie(228), same(kort));
      expect(versie(257), same(eigen));
    });

    test('en de rij zegt welke versie je wel hebt', () {
      expect(lib.andereVersie('Randy Crawford', 'Street Life', 228), same(eigen));
      expect(lib.andereVersie('Randy Crawford', 'Street Life', 257), isNull);
      expect(lib.andereVersie('Randy Crawford', 'Street Life', 0), isNull);
      expect(lib.andereVersie('Randy Crawford', 'Imagine', 228), isNull);
      // Van twee de dichtste.
      for (final s in [671, 327]) {
        lib.tracks.insert(0, nummer('Street Life', s, artiest: 'Randy Crawford'));
      }
      lib.rebuildAlbums();
      expect(lib.andereVersie('Randy Crawford', 'Street Life', 228), same(eigen));
      expect(lib.andereVersie('Randy Crawford', 'Street Life', 600)!.duration!.inSeconds, 671);
    });

    testWidgets('op het scherm, smal en breed', (t) async {
      Future<void> toon(int s, double breed) => t.pumpWidget(ChangeNotifierProvider<LibraryStore>.value(
          value: lib,
          child: MaterialApp(
              home: Center(
                  child: SizedBox(
                      width: breed,
                      child: AndereVersieRegel(artiest: 'Randy Crawford', titel: 'Street Life', seconden: s))))));
      for (final breed in [90.0, 600.0]) {
        await toon(228, breed);
        expect(find.text('Jij hebt een andere versie (4:17)'), findsOneWidget);
        expect(t.takeException(), isNull);
        await toon(257, breed);
        expect(find.byType(Text), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    });
  });

  test('een vinylkopie wordt niet beluisterd: een plaat klinkt te anders voor een oordeel', () async {
    final gevraagd = <String>[];
    Future<double?> score(String pad, {required String artiest, required String titel, int? seconden}) async {
      gevraagd.add(pad);
      return 0.6;
    }

    expect(await luisterNaarOpname(const [], score, 'a', 't', 200), isNull);
    expect(await luisterNaarOpname(const [(pad: 'lp.flac', vinyl: true)], score, 'a', 't', 200), isNull);
    expect(gevraagd, isEmpty);
    expect(
      await luisterNaarOpname(
        const [(pad: 'lp.flac', vinyl: true), (pad: 'cd.flac', vinyl: false)],
        score,
        'a',
        't',
        200,
      ),
      OpnameOordeel.anders,
    );
    expect(gevraagd, ['cd.flac']);
  });

  test('een toestel vraagt het de pc, ook van buitenshuis', () async {
    // De schermtoets hierboven zet er een client tussen die overal 400 op zegt.
    HttpOverrides.global = null;
    expect(weigerVanBuiten('/api/zelfdeopname', 'GET'), isNull);
    final eigen = nummer('Maria', 269);
    final lib = winkel([eigen])
      ..rootPath = map.path
      ..opnames = Opnamevergelijker(
        luister: (_, _, _, s) async => s == 263 ? OpnameOordeel.anders : OpnameOordeel.zelfde,
      );
    final server = LanServer(
      library: lib,
      token: 'sleutel',
      state: LanStateStore(File('${map.path}${Platform.pathSeparator}state.json')),
      settings: AppSettings(),
      pairing: PairingStore(),
      port: 0,
    );
    expect(await server.start(), isNull);
    final c = RemoteClient(
      RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'),
    );
    try {
      final id = trackIdFor(eigen.path, map.path);
      expect(await c.zelfdeOpname(id, 'Ricky Martin', 'María', 263), OpnameOordeel.anders);
      expect(await c.zelfdeOpname(id, 'Ricky Martin', 'María', 300), OpnameOordeel.zelfde);
      expect(await c.zelfdeOpname('bestaatniet', 'Ricky Martin', 'María', 263), isNull);
    } finally {
      c.close();
      await server.dispose();
    }
  });

  test('overal waar "heb je al" staat, telt de lengte mee', () {
    final m = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(
      m,
      contains('lib.eigenVersie(t.artist, t.title, seconden: t.seconden) != null ? HaalStand.klaar'),
      reason: 'de knop bij een suggestie',
    );
    expect(RegExp(r'ownedTrack\(t\.artist, t\.title\)').hasMatch(m), isFalse);
  });
}
