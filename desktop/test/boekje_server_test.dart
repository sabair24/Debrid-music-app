import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/editions.dart';
import 'package:debridmusic/album_facts.dart';
import 'package:debridmusic/boekje/aansluiten.dart';
import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/knop.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/dataverbruik.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Uint8List vlak(int n) => img.encodeJpg(img.fill(img.Image(width: n, height: n), color: img.ColorRgb8(120, 60, 20)));
final jpg = vlak(1400);

class NepMaker implements BoekjeMaker {
  @override
  Future<bool> opInscanLijst(BoekjeVraag v) async => false;

  /// Er bestaat niets scherpers.
  @override
  Future<Boekje> kies(BoekjeVraag v) async => Boekje.geen(DateTime.now());

  final gemaakt = <BoekjeVraag>[];
  bool leeg = false, storing = false;
  int bladHoog = 1400, gekeurd = 0;
  Completer<void>? wacht;

  @override
  Future<Boekje?> digitaal(BoekjeVraag v) async {
    gekeurd++;
    await wacht?.future;
    if (storing) throw const BoekjeStoring('archief');
    return null;
  }

  @override
  Future<Boekje> maak(BoekjeVraag v, Directory map, {void Function(Boekje)? opStand, Haast? haast}) async {
    gemaakt.add(v);
    if (storing) throw const BoekjeStoring('archief');
    if (leeg) return Boekje.geen(DateTime.now())..schrijf(map);
    final b = Boekje(
        bladen: [for (var i = 0; i < 4; i++) i == 2 ? null : (vol: 'v$i', gewoon: 'g$i', helft: Helft.heel)],
        breed: 1.02,
        bron: 'mb:geheim',
        klaar: true,
        gekeken: DateTime.now(),
        versie: 42,
        er: const {0, 1, 3},
        scherp: const {0, 1, 3});
    await map.create(recursive: true);
    // Zoals de echte maker: eerst de bladzijden, dan pas dat het af is.
    for (final i in b.er) {
      await Boekje.blad(map, i).writeAsBytes(bladHoog == 1400 ? jpg : vlak(bladHoog));
    }
    await b.schrijf(map);
    opStand?.call(b);
    return b;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Wacht tot [klaar], hoe traag de machine ook is.
Future<void> tot(FutureOr<bool> Function() klaar) async {
  for (var i = 0; i < 400 && !await klaar(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _Instellingen extends AppSettings {
  int bewaard = 0;
  @override
  Future<void> save() async {
    bewaard++;
    notifyListeners();
  }
}

Track nummer(String root, String titel, String album, {int nr = 1, int seconden = 200}) => Track(
    path: '$root/$album/$titel.flac',
    title: titel,
    artist: 'Portishead',
    album: album,
    trackNo: nr,
    trackTotal: 11,
    duration: Duration(seconds: seconden),
    isFlac: true,
    sizeBytes: 4096,
    addedMs: 1700000000000 + nr);

void main() {
  late Directory map;
  late LibraryStore library;
  late NepMaker maker;

  setUp(() {
    map = Directory.systemTemp.createTempSync('boekje_server');
    library = LibraryStore()
      ..rootPath = map.path
      ..configDirOverride = map.path;
    library.tracks.addAll([
      nummer(map.path, 'Mysterons', 'Dummy'),
      nummer(map.path, 'Sour Times', 'Dummy', nr: 2),
      nummer(map.path, 'Teardrop', ''),
    ]);
    library.rebuildAlbums();
    maker = NepMaker();
    BoekjeDienst.vast = BoekjeDienst(map: () => Directory('${map.path}/pc'), maker: maker);
  });
  tearDown(() {
    BoekjeDienst.vast = null;
    try {
      map.deleteSync(recursive: true);
    } on FileSystemException {/* Windows houdt hem even vast */}
  });
  Album dummy() => library.albums.firstWhere((a) => a.title == 'Dummy');

  test('gegevens van een andere plaat wijzen geen boekje aan', () {
    final a = dummy();
    void bewaar(String nummer) => library.facts.put(AlbumFacts(
        uid: library.uidOf(a),
        trackSetHash: library.trackSetHashFor(a),
        source: 'MusicBrainz',
        mbid: 'm',
        tracklist: [ChoiceTrack('1', nummer, 200)]));
    bewaar('Say You Do');
    expect(boekjeVraag(library, a).mbid, isNull);
    bewaar('Mysterons');
    expect(boekjeVraag(library, a).mbid, 'm');
  });

  group('van de pc naar een toestel', () {
    late LanServer server;
    late RemoteClient client;
    late LibraryStore mac;
    setUp(() async {
      // De toetsen van de knop zetten er een nep-client tussen die overal 400 op zegt.
      HttpOverrides.global = null;
      server = LanServer(
          library: library,
          token: 'geheim',
          port: 0,
          pairing: PairingStore(),
          settings: AppSettings(),
          state: LanStateStore(File('${map.path}/state.json')));
      expect(await server.start(), isNull);
      client = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'geheim'));
      mac = LibraryStore()..remote = client;
      await mac.loadRemote();
    });
    tearDown(() => server.dispose());
    Album opMac() => mac.albums.firstWhere((a) => a.title == 'Dummy');

    test('eerst "zoekt", dan het boekje, dan elke bladzijde in twee maten', () async {
      final id = mac.uidOf(opMac());
      expect(await client.boekje(id, openen: true), {'zoekt': true});
      Map<String, dynamic>? j;
      for (var i = 0; i < 100 && j?['bladen'] == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        j = await client.boekje(id, openen: true);
      }
      expect(j!['bladen'], [3, 3, 0, 3]);
      expect((j['versie'], j['klaar']), (42, true));
      expect('$j', isNot(contains('geheim')), reason: 'waar het vandaan komt gaat niet mee');
      expect(maker.gemaakt.length, 1);
      final groot = await client.boekjeBlad(id, 1, klein: false), klein = await client.boekjeBlad(id, 1, klein: true);
      expect(img.decodeJpg(groot!)!.height, 1400);
      expect(img.decodeJpg(klein!)!.height, kKleinBlad);
      expect(await client.boekjeBlad(id, 2, klein: false), isNull, reason: 'die bladzijde is leeg');
      expect(await client.boekjeBlad(id, 99, klein: false), isNull);
    });

    test('een toestel met deze pc: het hele pad, en daarna zonder pc', () async {
      final d = BoekjeDienst(map: () => Directory('${map.path}/gsm'), maker: maker, pc: () => client)
        ..vraagPauze = const Duration(milliseconds: 20);
      final v = boekjeVraag(mac, opMac()), id = mac.uidOf(opMac());
      expect(v.sleutel, boekjeVraag(library, dummy()).sleutel);
      await d.zorg(v, id, openen: true);
      expect(d.stand(v).value.boekje!.er, {0, 1, 3});
      expect(img.decodeJpg((await d.blad(v, id, 3))!)!.height, 1400);
      await server.dispose();
      final later = BoekjeDienst(map: () => Directory('${map.path}/gsm'), maker: maker, pc: () => client);
      expect((await later.kijk(v))!.bestaat, isTrue);
      expect(await later.blad(v, id, 3), isNotNull);
      expect(await later.blad(v, id, 1), isNull);
      expect(maker.gemaakt.length, 1, reason: 'alleen de pc maakte er een');
    });

    test('DE KERN: de pc maakt ze scherper, en een toestel dat het openheeft krijgt ze meteen', () async {
      final poort = Completer<void>(), scherp = Uint8List.fromList([...jpg, 7]);
      var aan = true;
      maker.bladHoog = 300;
      BoekjeDienst.vast = BoekjeDienst(
          map: () => Directory('${map.path}/pc'),
          maker: maker,
          scherpAan: () => aan,
          verscherp: (l) async {
            await poort.future;
            for (final b in l) {
              await b.naar.writeAsBytes(scherp);
            }
            return List.filled(l.length, true);
          });
      final d = BoekjeDienst(map: () => Directory('${map.path}/gsm'), maker: maker, pc: () => client)
        ..vraagPauze = const Duration(milliseconds: 20);
      final v = boekjeVraag(mac, opMac()), id = mac.uidOf(opMac());
      final open = d.zorg(v, id, openen: true);
      for (var i = 0; i < 100 && d.stand(v).value.boekje?.klaar != true; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(img.decodeJpg((await d.blad(v, id, 1))!)!.height, 300);
      poort.complete();
      await open;
      expect(d.stand(v).value.boekje!.helder, {0, 1, 3});
      expect(await d.blad(v, id, 1), scherp);
      aan = false;
      await d.zorg(v, id, openen: true);
      expect(d.stand(v).value.boekje!.helder, isEmpty);
      expect(img.decodeJpg((await d.blad(v, id, 1))!)!.height, 300);
    });

    test('een boekje dat er al lag wordt scherper zodra een toestel het opent', () async {
      maker.bladHoog = 300;
      final id = mac.uidOf(opMac()), pc = BoekjeDienst.vast!;
      await pc.zorg(boekjeVraag(library, dummy()), '');
      BoekjeDienst.vast = BoekjeDienst(
          map: () => Directory('${map.path}/pc'),
          maker: maker,
          verscherp: (l) async {
            for (final b in l) {
              await b.naar.writeAsBytes(jpg);
            }
            return List.filled(l.length, true);
          });
      expect((await client.boekje(id, openen: false))!.keys, isNot(contains('verscherpt')), reason: 'een knop wekt hem niet');
      expect((await client.boekje(id, openen: true))!['verscherpt'], isTrue);
      await BoekjeDienst.vast!.scherpt(boekjeVraag(library, dummy()));
      final j = (await client.boekje(id, openen: true))!;
      expect(j['helder'], [0, 1, 3]);
      expect(j, isNot(contains('verscherpt')));
    });

    test('een boekje van voor de laatste regel: de pc kijkt het na zodra een toestel het opent', () async {
      final id = mac.uidOf(opMac()), v = boekjeVraag(library, dummy());
      await BoekjeDienst.vast!.zorg(v, '');
      final plek = Directory('${map.path}/pc/${v.sleutel}');
      await (await Boekje.lees(plek))!.met(regel: kBoekjeRegel - 1).schrijf(plek);
      BoekjeDienst.vast = BoekjeDienst(map: () => Directory('${map.path}/pc'), maker: maker);
      final wacht = maker.wacht = Completer<void>();
      expect((await client.boekje(id, openen: false))!.keys, isNot(contains('verscherpt')), reason: 'een knop is geen openen');
      expect(maker.gekeurd, 0);
      expect((await client.boekje(id, openen: true))!['verscherpt'], isTrue, reason: 'zo blijft het toestel vragen');
      expect((await client.boekje(id, openen: true))!['bladen'], [3, 3, 0, 3], reason: 'intussen lees je het oude');
      await tot(() => maker.gekeurd > 0);
      expect(maker.gekeurd, 1);
      wacht.complete();
      await BoekjeDienst.vast!.keur(v);
      expect(await client.boekje(id, openen: true), isNot(contains('verscherpt')));
      expect(maker.gekeurd, 1);
    });

    test('zweeg het archief bij dat nakijken, dan vraagt de pc het niet elke paar tellen weer', () async {
      final id = mac.uidOf(opMac()), v = boekjeVraag(library, dummy());
      await BoekjeDienst.vast!.zorg(v, '');
      final plek = Directory('${map.path}/pc/${v.sleutel}');
      await (await Boekje.lees(plek))!.met(regel: kBoekjeRegel - 1).schrijf(plek);
      BoekjeDienst.vast = BoekjeDienst(map: () => Directory('${map.path}/pc'), maker: maker);
      maker.storing = true;
      await client.boekje(id, openen: true);
      await tot(() async => !(await client.boekje(id, openen: false))!.containsKey('verscherpt') && maker.gekeurd > 0);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final j = (await client.boekje(id, openen: true))!;
      expect((j['klaar'], j.containsKey('verscherpt'), maker.gekeurd), (true, false, 1));
    });

    test('het archief zwijgt: de pc zegt dat, en begint pas opnieuw als je het vraagt', () async {
      maker.storing = true;
      final id = mac.uidOf(opMac());
      expect(await client.boekje(id, openen: true, opnieuw: true), {'zoekt': true});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(await client.boekje(id, openen: true), {'storing': true});
      expect(await client.boekje(id, openen: false), {'storing': true});
      expect(maker.gemaakt.length, 1);
      maker.storing = false;
      expect(await client.boekje(id, openen: true, opnieuw: true), {'zoekt': true});
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect((await client.boekje(id, openen: true))!['klaar'], isTrue);
      expect(maker.gemaakt.length, 2);
    });

    test('een onbekend album is geen boekje van iets anders', () async {
      expect(await client.boekje('bestaat-niet', openen: false), isNull);
      expect(await client.boekjeBlad('bestaat-niet', 0, klein: false), isNull);
    });

    test('ook van buitenshuis, en het telt bij de hoezen', () {
      expect(weigerVanBuiten('/api/boekje', 'GET'), isNull);
      expect(weigerVanBuiten('/api/boekje/blad', 'GET'), isNull);
      expect(soortVanPad('/api/boekje/blad', vanDePc: true), Verkeerssoort.hoezen);
    });
  });

  test('een single vraagt niets, en de platen waar je veel van hebt gaan voor', () {
    library.tracks.addAll([for (var i = 1; i <= 6; i++) nummer(map.path, 'Nummer $i', 'Third', nr: i)]);
    library.rebuildAlbums();
    expect([for (final a in boekjesVolgorde(library.albums)) a.title], ['Third', 'Dummy']);
  });

  group('de knop', () {
    Future<void> toon(WidgetTester t, Album? a) => t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryStore>.value(value: library),
          ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
        ],
        child: MaterialApp(
            home: Row(children: [
          BoekjeKnop(album: a, bouw: (c, open) => IconButton(icon: const Icon(Icons.book), tooltip: 'Boekje', onPressed: open)),
        ]))));
    Future<void> laat(WidgetTester t) async {
      await t.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < 25; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    testWidgets('komt er pas als er een boekje is', (t) async {
      await toon(t, dummy());
      expect(find.byTooltip('Boekje'), findsNothing);
      await laat(t);
      expect(find.byTooltip('Boekje'), findsOneWidget);
    });

    testWidgets('de schakelaar voor scherper staat er alleen op een pc die het kan', (t) async {
      final s = _Instellingen();
      Future<void> regel() => t.pumpWidget(ChangeNotifierProvider<AppSettings>.value(
          value: s, child: MaterialApp(home: Material(key: UniqueKey(), child: const BoekjeRegel()))));
      final knop = find.byKey(const ValueKey('instelling-boekje-scherp'));
      await regel();
      expect(knop, findsNothing);
      BoekjeDienst.vast = BoekjeDienst(map: () => map, maker: maker, verscherp: (l) async => null);
      await regel();
      expect(t.widget<SwitchListTile>(knop).value, isTrue, reason: 'aan, tot je het uitzet');
      await t.tap(knop);
      await t.pump();
      expect((s.boekjeScherp, s.bewaard), (false, 1));
      expect(t.widget<SwitchListTile>(knop).value, isFalse);
    });

    testWidgets('blijft weg zonder boekje, zonder album en bij een single', (t) async {
      maker.leeg = true;
      await toon(t, dummy());
      await laat(t);
      expect(maker.gemaakt.length, 1);
      expect(find.byTooltip('Boekje'), findsNothing);
      await toon(t, null);
      await laat(t);
      await toon(t, library.albums.firstWhere((a) => a.isSingle));
      await laat(t);
      expect(maker.gemaakt.length, 1);
      expect(t.getSize(find.byType(BoekjeKnop)), Size.zero);
    });
  });
}
