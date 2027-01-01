/// De bijgesneden cd ligt naast de scan, en elk scherm krijgt hem (`lib/cd_uitsnede.dart` doet het snijden).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/cd_uitsnede.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List jpg(int n) => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDB, n, n, n, 0xFF, 0xD9]);

void main() {
  late Directory map;
  late DiscogsService dienst;
  final echt = DiscogsArtwork.snijCd;
  final gesneden = <int>[];
  // Foto 9 past al; de rest wordt een andere foto, met het merk.
  Uint8List? snij(Uint8List b) {
    if (isRechteCd(b)) return null;
    gesneden.add(b[4]);
    return b[4] == 9 ? null : metCdMerk(jpg(b[4] + 100));
  }

  setUp(() {
    final d = Directory.systemTemp.createTempSync('dm_cd_');
    setAppDirForTest(d.path);
    addTearDown(() {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    });
    DiscogsArtwork.vergeetGelezenVoorToets();
    DiscogsArtwork.snijCd = (b) async => snij(b);
    DiscogsArtwork.vanDePc = null;
    gesneden.clear();
    dienst = DiscogsService(AppSettings());
    map = dienst.artMap('Gipsy Kings', 'The Essential', 20, null, null, const {});
  });
  tearDown(() {
    DiscogsArtwork.snijCd = echt;
    DiscogsArtwork.vanDePc = null;
  });

  File f(String n) => File('${map.path}${Platform.pathSeparator}$n');
  void leg(Map<String, Uint8List> wat) {
    map.createSync(recursive: true);
    wat.forEach((n, b) => f(n).writeAsBytesSync(b));
  }

  Future<ReleaseArt?> cache({bool snij = false}) =>
      dienst.cachedReleaseArt('Gipsy Kings', 'The Essential', expectedTracks: 20, snij: snij);
  Future<ReleaseArt?> vraag() => dienst.releaseArt('Gipsy Kings', 'The Essential', expectedTracks: 20);

  test('DE KERN: wat er al lag staat er meteen, en daarna bijgesneden; de scan zelf blijft', () async {
    leg({'front': jpg(1), 'back': jpg(2), 'disc': jpg(3), 'done': Uint8List(1)});
    final eerst = (await cache())!;
    expect(eerst.disc, jpg(3), reason: 'wachten op het snijden doet niemand');
    final daarna = (await vraag())!;
    expect(daarna.disc, metCdMerk(jpg(103)));
    expect(daarna.front, same(eerst.front), reason: 'een nieuw object laat de hoes flitsen');
    expect(daarna.back, same(eerst.back));
    expect(f('disc').readAsBytesSync(), jpg(3));
    // En de volgende keer meteen goed, ook na een herstart, zonder opnieuw te snijden.
    expect(await cache(), same(await vraag()));
    expect((await cache())!.front, same(eerst.front));
    DiscogsArtwork.vergeetGelezenVoorToets();
    expect((await cache())!.disc, metCdMerk(jpg(103)));
    expect((await vraag())!.disc, metCdMerk(jpg(103)));
    expect(gesneden, [3]);
  });

  test('een foto die al past, wordt één keer bekeken', () async {
    leg({'front': jpg(1), 'back': jpg(2), 'disc': jpg(9), 'done': Uint8List(1)});
    final a = (await vraag())!;
    expect(a.disc, jpg(9));
    DiscogsArtwork.vergeetGelezenVoorToets();
    expect((await vraag())!.disc, jpg(9));
    expect(gesneden, [9]);
  });

  test('twee schermen tegelijk: één keer snijden', () async {
    leg({'front': jpg(1), 'back': jpg(2), 'disc': jpg(3), 'done': Uint8List(1)});
    final l = await Future.wait([vraag(), vraag(), cache(snij: true)]);
    expect([for (final a in l) a!.disc], everyElement(metCdMerk(jpg(103))));
    expect(gesneden, [3]);
  });

  test('een toestel krijgt hem bijgesneden van de pc en rekent zelf niets', () async {
    DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async =>
        (art: ReleaseArt(front: jpg(1), back: jpg(2), disc: metCdMerk(jpg(103))), klaar: true);
    expect((await vraag())!.disc, metCdMerk(jpg(103)));
    expect(gesneden, isEmpty);
    DiscogsArtwork.vergeetGelezenVoorToets();
    expect((await vraag())!.disc, metCdMerk(jpg(103)));
  });

  test('een pc van voor deze versie: dan doet het toestel het zelf', () async {
    DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async =>
        (art: ReleaseArt(front: jpg(1), back: jpg(2), disc: jpg(3)), klaar: true);
    expect((await vraag())!.disc, metCdMerk(jpg(103)));
  });

  test('een andere scan vervangt ook de bijgesneden; dezelfde terugschrijven niet', () async {
    leg({'front': jpg(1), 'back': jpg(2), 'disc': jpg(3)});
    final a = (await cache(snij: true))!;
    expect(a.disc, metCdMerk(jpg(103)));
    // Wat uit de map kwam, gaat er weer in (de keten vult aan): de scan blijft de scan.
    DiscogsArtwork.vanDePc =
        (artist, album, {bool klein = false, String? plaat}) async => (art: ReleaseArt(back: jpg(5), disc: a.disc), klaar: true);
    await dienst.scansVooraf('Gipsy Kings', 'The Essential', expectedTracks: 20);
    expect(f('back').readAsBytesSync(), jpg(5));
    expect(f('disc').readAsBytesSync(), jpg(3));
    expect((await cache())!.disc, metCdMerk(jpg(103)));
    f('done').deleteSync();
    DiscogsArtwork.vanDePc =
        (artist, album, {bool klein = false, String? plaat}) async => (art: ReleaseArt(back: jpg(5), disc: jpg(4)), klaar: true);
    expect((await vraag())!.disc, metCdMerk(jpg(104)));
    expect(f('disc').readAsBytesSync(), jpg(4));
  });

  test('DE PC ZELF: hij geeft de bijgesneden cd, ook verkleind met het merk erop', () async {
    Uint8List vlak(int n, int kleur) =>
        img.encodeJpg(img.fill(img.Image(width: n, height: n), color: img.ColorRgb8(kleur, 60, 20)));
    final scan = vlak(1200, 200), recht = metCdMerk(vlak(1100, 90));
    DiscogsArtwork.snijCd = (b) async => isRechteCd(b) ? null : recht;
    final d = Directory.systemTemp.createTempSync('dm_cd_server_');
    final library = LibraryStore()
      ..rootPath = d.path
      ..configDirOverride = d.path;
    library.tracks.add(Track(
        path: '${d.path}/The Essential/Bamboleo.flac',
        title: 'Bamboleo',
        artist: 'Gipsy Kings',
        album: 'The Essential',
        trackNo: 1,
        duration: const Duration(seconds: 200),
        isFlac: true,
        sizeBytes: 4096,
        addedMs: 1700000000000));
    library.rebuildAlbums();
    final server = LanServer(
        library: library,
        token: 'geheim',
        port: 0,
        pairing: PairingStore(),
        settings: AppSettings(),
        state: LanStateStore(File('${d.path}/state.json')));
    addTearDown(() async {
      await server.dispose();
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    });
    expect(await server.start(), isNull);
    final client =
        RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'geheim'));
    final mac = LibraryStore()..remote = client;
    await mac.loadRemote();
    final id = mac.uidOf(mac.albums.single);
    map = dienst.artMap('Gipsy Kings', 'The Essential', 1, null, null, const {});
    leg({'front': vlak(300, 10), 'disc': scan, 'done': Uint8List(1)});
    Future<Uint8List> cd({required bool klein}) async =>
        kunstUitBytes((await client.releaseArtBytes(id, klein: klein))!)!.art.disc!;
    expect(await cd(klein: false), recht);
    final klein = await cd(klein: true);
    expect(isRechteCd(klein), isTrue, reason: 'anders rekent elk toestel het nog eens na');
    expect(img.decodeJpg(klein)!.width, lessThan(1100));
  });

  // 3.9.863 sneed Gipsy Kings bij met nog een oranje boogje eraan. Die uitkomst mag niet blijven staan.
  test('wat met een oudere regel gesneden is, wordt opnieuw gedaan en opgeruimd', () async {
    final d = dienst.artMap('Artiest', 'Oud', 1, null, null, const {})..createSync(recursive: true);
    File('${d.path}/disc').writeAsBytesSync(jpg(3));
    File('${d.path}/disc-recht1').writeAsBytesSync(metCdMerk(jpg(50)));
    expect(await DiscogsArtwork.snijAlleCds(pauze: Duration.zero), (bekeken: 1, netter: 1));
    expect(gesneden, [3], reason: 'vanaf de scan zelf, niet vanaf de oude uitsnede');
    expect([for (final f in d.listSync()) f.uri.pathSegments.last]..sort(), ['disc', 'disc-recht3']);
  });

  test('de ronde doet alles wat er al lag, één keer, en slaat over wat stuk is', () async {
    for (final n in [3, 4, 9]) {
      final d = dienst.artMap('Artiest', 'Plaat $n', 1, null, null, const {})..createSync(recursive: true);
      File('${d.path}/disc').writeAsBytesSync(jpg(n));
    }
    dienst.artMap('Artiest', 'Zonder cd', 1, null, null, const {}).createSync(recursive: true);
    expect(await DiscogsArtwork.snijAlleCds(pauze: Duration.zero), (bekeken: 3, netter: 2));
    expect(await DiscogsArtwork.snijAlleCds(pauze: Duration.zero), (bekeken: 0, netter: 0));
    expect(gesneden..sort(), [3, 4, 9]);
    DiscogsArtwork.snijCd = (b) async => throw StateError('stuk');
    final d = dienst.artMap('Artiest', 'Kapot', 1, null, null, const {})..createSync(recursive: true);
    File('${d.path}/disc').writeAsBytesSync(jpg(6));
    expect(await DiscogsArtwork.snijAlleCds(pauze: Duration.zero), (bekeken: 1, netter: 0));
    expect(File('${d.path}/disc').existsSync(), isTrue);
    expect(await DiscogsArtwork.snijAlleCds(pauze: Duration.zero), (bekeken: 0, netter: 0), reason: 'niet elke dag opnieuw');
  });
}
