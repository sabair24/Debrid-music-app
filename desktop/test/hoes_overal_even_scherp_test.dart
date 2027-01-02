/// Een scherpere hoes komt overal: op de pc, in Nu speelt van elk toestel, en niet onnodig in je muziekbestanden.
///
/// Saber, 02-01-2027: "ik wil altijd de beste". MAYHEM stond op de pc op 3000 punten, maar een toestel kreeg er 1024, en legde in
/// Nu speelt de hoes van Deezer over de hoes die Saber gekozen had.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/hoes_scherper.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show AlbumArt;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Uint8List beeld(int zaad, [int maat = 40]) =>
    img.encodeJpg(img.fill(img.Image(width: maat, height: maat), color: img.ColorRgb8(zaad, 255 - zaad, 90)));

void main() {
  late Directory map;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_overal_');
    setAppDirForTest(map.path);
    DiscogsArtwork.vergeetGelezenVoorToets();
    HoesScherper.vergeetVoorToets();
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  LibraryStore pc({List<(String, String)> albums = const [('Lady Gaga', 'MAYHEM')]}) {
    final lib = LibraryStore()
      ..rootPath = map.path
      ..configDirOverride = map.path;
    for (final (i, (artiest, titel)) in albums.indexed) {
      lib.tracks.add(Track(path: '${map.path}/$i.flac', title: 'Nummer $i', artist: artiest, album: titel, isFlac: true, sizeBytes: 4));
    }
    lib.rebuildAlbums();
    return lib;
  }

  final s = AppSettings();

  group('op de pc', () {
    test('een hoes die de app vond, wordt dezelfde maar groter, en blijft dat', () async {
      final lib = pc(), klein = beeld(10), groot = beeld(10, 200);
      lib.adoptAlbumCover('Lady Gaga', 'MAYHEM', klein, from: 'dz:1', settings: s);
      await lib.neemScherpereHoes(lib.albums.single, groot, 'ap:9', s);
      expect((lib.albums.single.cover, lib.albums.single.resolvedFrom), (groot, 'ap:9'));
      expect((await CoverEnricher(s).resolvedCover(lib.albums.single))?.$2, 'ap:9', reason: 'ook na een herstart');
      expect((await CoverEnricher(s).digitaleVoorkant('Lady Gaga', 'MAYHEM', netwerk: false))?.bytes, groot,
          reason: 'Nu speelt en de albumpagina tonen deze');
    });

    // Onder last rood (02-01-2027): de schrijfbeurt van Deezer was nog bezig toen de grotere al op schijf stond.
    for (final (naam, bewaar, lees) in [
      (
        'een gevonden hoes',
        (CoverEnricher c, Album a, Uint8List b, String bron) => c.saveResolvedCover(a, b, bron),
        (CoverEnricher c, Album a) async => (await c.resolvedCover(a))?.$1
      ),
      (
        'een gekozen hoes',
        (CoverEnricher c, Album a, Uint8List b, String _) => c.saveFixedCover(a, b),
        (CoverEnricher c, Album a) => c.fixedCover(a)
      ),
    ]) {
      test('$naam: een trage eerdere schrijfbeurt zet de oude niet over de nieuwe', () async {
        final a = pc().albums.single, c = CoverEnricher(s), nieuw = beeld(10, 200);
        for (var i = 0; i < 15; i++) {
          final traag = bewaar(c, a, Uint8List(12000000), 'dz:1');
          await bewaar(CoverEnricher(s), a, nieuw, 'ap:9');
          await traag;
          expect(await lees(c, a), nieuw, reason: 'beurt $i');
          if (naam == 'een gevonden hoes') expect((await c.resolvedCover(a))?.$2, 'ap:9', reason: 'beurt $i');
        }
      });
    }

    test('mislukt een schrijfbeurt, dan hoor je dat, en lukt de volgende gewoon', () async {
      final a = pc().albums.single, c = CoverEnricher(s), nieuw = beeld(10, 200);
      // Een map op de plek van de hoes: schrijven kan dan niet.
      final plek = Directory('${c.fixDir.path}/${c.keyFor(a)}.jpg')..createSync(recursive: true);
      final mis = expectLater(c.saveFixedCover(a, beeld(11)), throwsA(isA<FileSystemException>()));
      final ook = expectLater(c.saveFixedCover(a, beeld(12)), throwsA(isA<FileSystemException>()));
      await (mis, ook).wait;
      plek.deleteSync();
      await c.saveFixedCover(a, nieuw);
      expect(await c.fixedCover(a), nieuw);
    });

    test('Deezer zet zijn kleinere niet meer terug', () async {
      final lib = pc(), groot = beeld(10, 200);
      lib.adoptAlbumCover('Lady Gaga', 'MAYHEM', beeld(10), from: 'dz:1', settings: s);
      await lib.neemScherpereHoes(lib.albums.single, groot, 'ap:9', s);
      expect(lib.adoptAlbumCover('Lady Gaga', 'MAYHEM', beeld(11), from: 'dz:1', settings: s), isFalse);
      expect(lib.albums.single.cover, groot);
    });

    test('jouw eigen keuze blijft jouw keuze, alleen groter', () async {
      final lib = pc(), groot = beeld(20, 200);
      await lib.setAlbumCover(lib.albums.single, s, beeld(20));
      await lib.neemScherpereHoes(lib.albums.single, groot, 'ap:9', s);
      expect((lib.albums.single.correctedCover, lib.albums.single.resolvedFrom), (groot, null));
      expect(await CoverEnricher(s).fixedCover(lib.albums.single), groot);
    });

    test('koos je intussen een andere hoes, dan blijft die', () async {
      final lib = pc(), van = Album('MAYHEM', 'Lady Gaga', [])..resolvedCover = beeld(10);
      await lib.setAlbumCover(lib.albums.single, s, beeld(99));
      await lib.neemScherpereHoes(van, beeld(10, 200), 'ap:9', s);
      expect(lib.albums.single.cover, beeld(99));
    });
  });

  group('op een toestel', () {
    late LibraryStore thuis, toestel;
    late List<String> gevraagd;
    var weg = false;

    Future<void> verbind() async {
      final catalogus = LanCatalog(thuis);
      gevraagd = [];
      weg = false;
      final mock = MockClient((req) async {
        if (weg) throw const SocketException('pc uit');
        if (req.url.path == '/api/catalog') {
          final snap = catalogus.snapshot();
          return http.Response.bytes(snap.json, 200, headers: {'etag': snap.etag});
        }
        if (!req.url.path.startsWith('/art/')) return http.Response('', 404);
        final b = thuis.albums.single.cover!, w = req.url.queryParameters['w'], etag = '"${CoverEnricher.hoesMerk(b)}-w$w"';
        // Zoals de echte pc: ook "zelfde" als het toestel een eerdere versie van dit beeld heeft die groot genoeg was.
        final heeft = (req.headers['If-None-Match'] ?? '').replaceAll('"', '');
        final zelfde = '"$heeft"' == etag ||
            heeft.endsWith('-w$w') &&
                (HoesScherper.maatVan(CoverEnricher.hoesMerk(b), heeft.split('-').first) ?? 0) >= int.parse(w!);
        gevraagd.add('$w${zelfde ? ' zelfde' : ''}');
        if (zelfde) return http.Response('', 304, headers: {'etag': etag});
        return http.Response.bytes(w == '2048' ? b : beeld(1), 200, headers: {'etag': etag});
      });
      toestel = LibraryStore()
        ..remote = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://192.168.0.216:47820'), token: 'geheim'), client: mock);
      addTearDown(toestel.stopHoesHerkansing);
      expect(await toestel.loadRemote(), isTrue);
      await toestel.loadRemoteCovers(s);
      gevraagd.clear();
    }

    setUp(() async {
      thuis = pc();
      await thuis.setAlbumCover(thuis.albums.single, s, beeld(20, 300));
      await verbind();
    });

    // Khaled, 02-01-2027: na een bezoek aan de albumpagina stond op de tegel de donkere hoes van Deezer, tot de app herstartte.
    test('wat dit toestel zelf vindt, komt niet op de tegel in de plaats van jouw keuze op de pc', () async {
      final tegel = toestel.albums.single.cover;
      for (final van in ['dz:1', 'rel:5', null]) {
        expect(toestel.adoptAlbumCover('Lady Gaga', 'MAYHEM', beeld(77), from: van, settings: s), isFalse, reason: '$van');
        expect(toestel.albums.single.cover, tegel, reason: '$van');
      }
    });

    test('heeft de pc geen vaste hoes, dan mag een gevonden hoes wel op de tegel', () async {
      thuis = pc()..albums.single.embeddedCover = beeld(30);
      await verbind();
      expect(toestel.pcKoosHoes('Lady Gaga', 'MAYHEM'), isFalse);
      expect(toestel.adoptAlbumCover('Lady Gaga', 'MAYHEM', beeld(77), from: 'dz:1', settings: s), isTrue);
      expect(toestel.albums.single.cover, beeld(77));
    });

    test('DE KERN: de grote hoes is die van de pc, en hij wordt één keer gehaald', () async {
      expect(toestel.pcKoosHoes('Lady Gaga', 'MAYHEM'), isTrue);
      final een = await toestel.groteHoes('Lady Gaga', 'MAYHEM');
      expect(een, beeld(20, 300));
      expect(identical(await toestel.groteHoes('Lady Gaga', 'MAYHEM'), een), isTrue, reason: 'een ander object flitst');
      expect(identical(toestel.groteHoesInGeheugen('Lady Gaga', 'MAYHEM'), een), isTrue);
      expect(gevraagd, ['2048']);
    });

    test('zonder pc, of op mobiele data: wat hier al ligt', () async {
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM', net: false), isNull);
      expect(gevraagd, isEmpty);
      await toestel.groteHoes('Lady Gaga', 'MAYHEM');
      await verbind();
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM', net: false), beeld(20, 300));
      weg = true;
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM'), beeld(20, 300));
    });

    test('na een herstart vraagt hij één keer of het nog klopt', () async {
      await toestel.groteHoes('Lady Gaga', 'MAYHEM');
      await verbind();
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM'), beeld(20, 300));
      await toestel.groteHoes('Lady Gaga', 'MAYHEM');
      expect(gevraagd, ['2048 zelfde']);
    });

    for (final tv in [false, true]) {
      test('wordt de hoes op de pc scherper, dan haalt ${tv ? 'de tv' : 'een toestel'} de tegel niet opnieuw', () async {
        final nieuw = beeld(20, 900), was = thuis.albums.single.cover!;
        if (tv) {
          toestel.begrensHoezen(s, scherm: () => true);
          await toestel.loadRemoteCovers(s);
        }
        final tegel = await CoverEnricher(s).cached(toestel.albums.single);
        expect(tegel, isNotNull);
        HoesScherper.onthoud(CoverEnricher.hoesMerk(nieuw), CoverEnricher.hoesMerk(was), 1200);
        await thuis.neemScherpereHoes(thuis.albums.single, nieuw, 'ap:9', s);
        gevraagd.clear();
        expect(await toestel.loadRemote(), isTrue);
        await toestel.loadRemoteCovers(s);
        expect(gevraagd, ['1024 zelfde']);
        expect(await CoverEnricher(s).cached(toestel.albums.single), tegel);
        expect(await CoverEnricher(s).bewaardMerk(toestel.albums.single), '${CoverEnricher.hoesMerk(nieuw)}-w1024');
        if (!tv) expect(toestel.albums.single.cover, tegel, reason: 'de tegel staat er gewoon');
        // Nu speelt krijgt wel de scherpere.
        expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM'), nieuw);
      });
    }

    test('kies je op de pc een andere, dan is de oude hier achterhaald', () async {
      await toestel.groteHoes('Lady Gaga', 'MAYHEM');
      await thuis.setAlbumCover(thuis.albums.single, s, beeld(70, 300));
      expect(await toestel.loadRemote(), isTrue);
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM', net: false), isNull, reason: 'nooit de vorige keuze');
      expect(await toestel.groteHoes('Lady Gaga', 'MAYHEM'), beeld(70, 300));
    });

    test('op de pc zelf, of voor een album dat je niet hebt: niets', () async {
      expect(await thuis.groteHoes('Lady Gaga', 'MAYHEM'), isNull);
      expect(await toestel.groteHoes('Iemand', 'Anders'), isNull);
      expect((thuis.pcKoosHoes('Lady Gaga', 'MAYHEM'), toestel.pcKoosHoes('Iemand', 'Anders')), (false, false));
    });
  });

  group('in Nu speelt van een toestel', () {
    Widget scherm(LibraryStore bib, {double maat = 400, Map<String, String> rollen = const {}}) => MultiProvider(
          providers: [ChangeNotifierProvider.value(value: AppSettings()), ChangeNotifierProvider<LibraryStore>.value(value: bib)],
          child: MaterialApp(
              home: Center(child: AlbumArt(artist: 'Lady Gaga', album: 'MAYHEM', size: maat, fallback: beeld(1), roles: rollen))),
        );

    Uint8List voorop(WidgetTester t) {
      final p = t.widgetList<Image>(find.byType(Image)).last.image;
      return ((p is ResizeImage ? p.imageProvider : p) as MemoryImage).bytes;
    }

    testWidgets('DE KERN: eerst jouw hoes van de tegel, dan dezelfde groot; nooit die van Deezer', (t) async {
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final bib = NepBib(groot: beeld(20, 300), koos: true);
      await t.pumpWidget(scherm(bib));
      expect(voorop(t), beeld(1));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      expect(voorop(t), beeld(20, 300));
      expect(bib.gevraagd, 1);
    });

    testWidgets('wat dit toestel zelf vond (Deezer) komt nooit over jouw keuze, ook niet zolang de grote er niet is', (t) async {
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        final a = Album('MAYHEM', 'Lady Gaga', [])..resolvedCover = beeld(5);
        await CoverEnricher(s).zetDigitaal(a, beeld(5), beeld(5), 'dz:1');
      });
      final bib = NepBib(groot: null, koos: true);
      await t.pumpWidget(scherm(bib));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await t.pump();
      expect(voorop(t), beeld(1));
      // Koos de pc niets, dan is die van Deezer de beste die er is.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(scherm(NepBib(groot: beeld(20, 300), koos: false)));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await t.pump();
      expect(voorop(t), beeld(5), reason: 'wat in het bestand zit, verdringt de digitale hoes niet');
      // De zoektocht naar scans loopt nog: haar klok uitlaten.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 5));
    });

    testWidgets('voor een klein hoesje wordt niets groots gehaald', (t) async {
      final bib = NepBib(groot: beeld(20, 300), koos: true);
      await t.pumpWidget(scherm(bib, maat: 90));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      expect(bib.gevraagd, 0);
      expect(voorop(t), beeld(1));
    });

    testWidgets('een voorkant die je in dit scherm zelf aanwees, gaat voor', (t) async {
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final bib = NepBib(groot: beeld(20, 300), koos: true);
      await t.pumpWidget(scherm(bib, rollen: const {'front': 'https://scan.invalid/voor.jpg'}));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      expect(bib.gevraagd, 0);
    });
  });
}

class NepBib extends LibraryStore {
  NepBib({required this.groot, required this.koos});
  final Uint8List? groot;
  final bool koos;
  var gevraagd = 0;
  @override
  bool get isRemote => true;
  @override
  bool pcKoosHoes(String artist, String title, {String? plaat}) => koos;
  @override
  Future<Uint8List?> groteHoes(String artist, String title, {String? plaat, bool net = true}) async {
    gevraagd++;
    return groot;
  }
}
