// De Shield (3 GB) sloot de app telkens af: hij hield 450 tot 836 MB vast (Saber, 18-12-2026). Gemeten met de Dart
// VM-service: 375 MB daarvan waren hoezen — van elk album de jpg, na een warme start twee keer, ook als dienst zonder
// scherm. Op een tv staat een hoes nu op schijf, en alleen wat in beeld is ook in het geheugen.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _maat = 10000;

/// Een nep-pc met [aantal] albums van één nummer, die bijhoudt wat er gevraagd wordt.
class _Pc {
  _Pc(this.aantal);
  final int aantal;

  /// De hoes van album i: elk een andere vulling. Anders na [keuze]: dan heeft de pc een andere gekozen.
  final Map<int, int> keuze = {};
  final Set<int> zonder = {};
  bool weg = false;
  int versie = 1;
  final List<String> hoesvragen = [];
  int volleHoezen = 0;

  Uint8List hoes(int i) => Uint8List.fromList(List.filled(_maat, (i + (keuze[i] ?? 0) * 100) % 251));
  String merk(int i) => CoverEnricher.hoesMerk(hoes(i));

  Map<String, dynamic> catalogus() => {
        'artists': <Object>[],
        'albums': [
          for (var i = 0; i < aantal; i++)
            {
              'id': 'alb$i',
              'artistId': 'art$i',
              'artistName': 'Artiest $i',
              'title': 'Album $i',
              'trackCount': 1,
              'addedMs': 1000 + i,
              if (keuze.containsKey(i)) 'artTag': merk(i),
            },
        ],
        'tracks': [
          for (var i = 0; i < aantal; i++)
            {
              'id': '${'0' * 22}${i.toString().padLeft(2, '0')}',
              'albumId': 'alb$i',
              'artistId': 'art$i',
              'title': 'Nummer $i',
              'artistName': 'Artiest $i',
              'albumTitle': 'Album $i',
              'streamPath': '/stream/${'0' * 22}${i.toString().padLeft(2, '0')}.flac',
              'ext': 'flac',
              'trackNo': 1,
            },
        ],
        'generatedAt': versie,
      };

  late final client = RemoteClient(
    RemoteEndpoint(baseUrl: Uri.parse('http://pc.test:8096'), token: 'sleutel', name: 'pc', serverId: 'pc1'),
    client: MockClient((req) async {
      if (weg) throw const SocketException('pc staat uit');
      if (req.url.path == '/api/catalog') {
        final etag = 'c$versie';
        if (req.headers['If-None-Match']?.replaceAll('"', '') == etag) {
          return http.Response('', 304, headers: {'etag': etag});
        }
        return http.Response.bytes(utf8.encode(jsonEncode(catalogus())), 200, headers: {'etag': etag});
      }
      if (req.url.path.startsWith('/art/')) {
        final ref = req.url.pathSegments.last;
        hoesvragen.add(ref);
        final i = int.parse(ref.substring(3));
        if (zonder.contains(i)) return http.Response('', 404);
        final tag = '${merk(i)}-w1024';
        if (req.headers['If-None-Match']?.replaceAll('"', '') == tag) {
          return http.Response('', 304, headers: {'etag': '"$tag"'});
        }
        volleHoezen++;
        return http.Response.bytes(hoes(i), 200, headers: {'etag': '"$tag"'});
      }
      return http.Response('', 404);
    }),
  );
}

void main() {
  late Directory krab;
  late AppSettings settings;

  setUp(() {
    krab = Directory.systemTemp.createTempSync('dm_tvgeheugen_');
    setAppDirForTest(krab.path);
    settings = AppSettings();
  });
  tearDown(() => krab.deleteSync(recursive: true));

  /// Een bibliotheek zoals op de tv, of met [tv] uit zoals op elk ander toestel.
  Future<LibraryStore> bibliotheek(_Pc pc, {bool tv = true, bool Function()? scherm, int plafond = 5 * _maat}) async {
    final lib = LibraryStore()..hoesHerkansingen = const [Duration(milliseconds: 300), Duration(milliseconds: 300)];
    addTearDown(lib.dispose);
    if (tv) lib.begrensHoezen(settings, plafond: plafond, scherm: scherm ?? () => true);
    lib.remote = pc.client;
    expect(await lib.loadRemote(), isTrue);
    return lib;
  }

  Album album(LibraryStore lib, int i) => lib.albums.firstWhere((a) => a.title == 'Album $i');

  Future<void> tot(bool Function() klaar) async {
    for (var i = 0; i < 200 && !klaar(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(klaar(), isTrue);
  }

  int inGeheugen(LibraryStore lib) => lib.albums.where((a) => a.cover != null).length;

  test('DE KERN: als dienst, zonder scherm, komt er geen enkele hoes in het geheugen en gaat er niets over de lijn', () async {
    final pc = _Pc(40);
    final lib = await bibliotheek(pc, scherm: () => false);
    await lib.loadRemoteCovers(settings);
    expect(inGeheugen(lib), 0);
    expect(lib.hoezenInGeheugen, 0);
    expect(pc.hoesvragen, isEmpty);
  });

  test('met scherm zet de ronde elke hoes op schijf, en geen enkele in het geheugen', () async {
    final pc = _Pc(40);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    expect(pc.volleHoezen, 40);
    expect(inGeheugen(lib), 0);
    final enr = CoverEnricher(settings);
    for (final a in lib.albums) {
      expect(await enr.ligtOpSchijf(a), isTrue, reason: a.title);
    }
    // Een volgende ronde in dezelfde zitting vraagt niets opnieuw.
    final gevraagd = pc.hoesvragen.length;
    await lib.loadRemoteCovers(settings);
    expect(pc.hoesvragen.length, gevraagd);
  });

  test('na een herstart vraagt de ronde alleen na of wat er ligt nog klopt: geen bytes over de lijn', () async {
    final pc = _Pc(10);
    await (await bibliotheek(pc)).loadRemoteCovers(settings);
    pc.volleHoezen = 0;
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    expect(pc.hoesvragen.length, 20, reason: 'tien keer halen, tien keer navragen');
    expect(pc.volleHoezen, 0);
  });

  test('wat in beeld komt, komt van schijf en staat er dan — zonder de pc', () async {
    final pc = _Pc(10);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    pc.weg = true;
    final a = album(lib, 3);
    var meldingen = 0;
    lib.addListener(() => meldingen++);
    expect(lib.hoesVan(a), isNull);
    await tot(() => a.cover != null);
    expect(a.cover, pc.hoes(3));
    await tot(() => meldingen > 0);
    expect(identical(lib.hoesVan(a), a.cover), isTrue);
    expect(lib.hoezenInGeheugen, _maat);
  });

  test('ligt hij niet op schijf, dan van de pc, ook zonder ronde — en daarna ligt hij er wel', () async {
    final pc = _Pc(10);
    final lib = await bibliotheek(pc, scherm: () => false);
    final a = album(lib, 4);
    lib.coverForTrack(a.tracks.first);
    await tot(() => a.cover != null);
    expect(pc.hoesvragen, ['alb4']);
    expect(await CoverEnricher(settings).ligtOpSchijf(a), isTrue);
  });

  test('bladeren door de hele bibliotheek blijft onder het plafond; terugkijken haalt hem weer van schijf', () async {
    final pc = _Pc(40);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    for (var i = 0; i < 40; i++) {
      final a = album(lib, i);
      lib.hoesVan(a);
      await tot(() => a.cover != null);
    }
    expect(lib.hoezenInGeheugen, 5 * _maat);
    expect(inGeheugen(lib), 5, reason: 'ook de albums zelf moeten ze loslaten');
    expect(album(lib, 0).cover, isNull);
    pc.weg = true;
    lib.hoesVan(album(lib, 0));
    await tot(() => album(lib, 0).cover != null);
  });

  test('een nieuwe catalogus neemt mee wat er in beeld stond: hetzelfde object, niet nog eens gelezen', () async {
    final pc = _Pc(10);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    lib.hoesVan(album(lib, 2));
    await tot(() => album(lib, 2).cover != null);
    final eerst = album(lib, 2).cover;
    pc.versie++;
    expect(await lib.loadRemote(), isTrue);
    expect(identical(album(lib, 2).cover, eerst), isTrue);
    await lib.loadRemoteCovers(settings);
    expect(identical(album(lib, 2).cover, eerst), isTrue);
    expect(lib.hoezenInGeheugen, _maat);
  });

  test('koos de pc een andere hoes, dan komt die er, ook voor wat in beeld staat', () async {
    final pc = _Pc(5);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    lib.hoesVan(album(lib, 1));
    await tot(() => album(lib, 1).cover != null);
    pc
      ..keuze[1] = 1
      ..versie = 2;
    expect(await lib.loadRemote(), isTrue);
    await lib.loadRemoteCovers(settings);
    expect(album(lib, 1).cover, pc.hoes(1));
    // En een die niet in beeld stond, komt er straks meteen goed op.
    pc
      ..keuze[2] = 1
      ..versie = 3;
    expect(await lib.loadRemote(), isTrue);
    lib.hoesVan(album(lib, 2));
    await tot(() => album(lib, 2).cover != null);
    expect(album(lib, 2).cover, pc.hoes(2));
  });

  test('een plaat zonder hoes wordt niet bij elke hertekening opnieuw gevraagd', () async {
    final pc = _Pc(3)..zonder.add(1);
    final lib = await bibliotheek(pc, scherm: () => false);
    for (var i = 0; i < 20; i++) {
      lib.hoesVan(album(lib, 1));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(pc.hoesvragen.length, 1);
    // De pc vond hem intussen: de herkansing haalt hem, zonder dat iemand opnieuw tekent.
    pc.zonder.clear();
    await tot(() => album(lib, 1).cover != null);
  });

  test('vrijgeven (achtergrond, geheugendruk) houdt wat er speelt, en de rest komt terug als het weer in beeld is', () async {
    final pc = _Pc(10);
    final lib = await bibliotheek(pc);
    await lib.loadRemoteCovers(settings);
    for (final i in [0, 1, 2, 3]) {
      lib.hoesVan(album(lib, i));
      await tot(() => album(lib, i).cover != null);
    }
    album(lib, 3).resolvedCover = pc.hoes(9);
    lib.geefHoezenVrij(speelt: album(lib, 0).tracks.first);
    expect(album(lib, 0).cover, isNotNull);
    expect(inGeheugen(lib), 1);
    expect(lib.hoezenInGeheugen, _maat);
    lib.hoesVan(album(lib, 2));
    await tot(() => album(lib, 2).cover != null);
  });

  test('op elk ander toestel blijft het zoals het was: de ronde zet alles neer', () async {
    final pc = _Pc(12);
    final lib = await bibliotheek(pc, tv: false);
    await lib.loadRemoteCovers(settings);
    expect(inGeheugen(lib), 12);
    lib.geefHoezenVrij();
    expect(inGeheugen(lib), 12);
  });
}
