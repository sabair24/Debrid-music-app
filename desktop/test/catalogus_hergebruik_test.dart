// Elke verse catalogus maakte op een toestel alle nummers opnieuw, ook als er maar een veranderde. Op de Shield stond
// het beeld daar 0,2 seconde voor stil (haper.log, 18-12-2026: 682 keer), en twee stille verversingen liepen naast
// elkaar, zodat dat soms twee keer na elkaar gebeurde.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/catalogus_kopie.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/dtos.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/luidheid_winkel.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/organize.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/vaste_keuze.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _id(int i) => i.toString().padLeft(24, '0');

/// Een nummer zoals de pc het stuurt; [extra] komt erbij of gaat erover.
Map<String, dynamic> _nummer(int i, [Map<String, dynamic> extra = const {}]) => {
      'id': _id(i),
      'albumId': 'alb${i ~/ 2}',
      'artistId': 'art${i ~/ 2}',
      'title': 'Nummer $i',
      'artistName': 'Artiest ${i ~/ 2}',
      'albumTitle': 'Album ${i ~/ 2}',
      'streamPath': '/stream/${_id(i)}.flac',
      'ext': 'flac',
      'trackNo': i % 2 + 1,
      'sizeBytes': 1000 + i,
      'addedMs': 5000 + i,
      'luid': {'i': -10.0 - i},
      ...extra,
    };

Map<String, dynamic> _versies(int i, {bool kies = false}) => {
      's': 'cd',
      if (kies) 'kies': 'v$i',
      'lijst': [
        {'id': 'v$i', 's': 'vinyl', 'stroom': '/stream/${_id(900 + i)}.flac', 'ext': 'flac', 'grootte': 77, 't': 88}
      ],
    };

class _Pc {
  _Pc(this.nummers);
  final Map<int, Map<String, dynamic>> nummers;
  int versie = 1;
  final merken = <String?>[];
  Future<void>? wacht;

  Map<String, dynamic> catalogus() => {
        'artists': <Object>[],
        'albums': [
          for (final a in {for (final i in nummers.keys) i ~/ 2})
            {'id': 'alb$a', 'artistId': 'art$a', 'artistName': 'Artiest $a', 'title': 'Album $a', 'addedMs': a}
        ],
        'tracks': [for (final e in nummers.entries) _nummer(e.key, e.value)],
        'generatedAt': versie,
      };

  RemoteClient client({String adres = 'http://pc.test:8096', String id = 'pc1'}) => RemoteClient(
        RemoteEndpoint(baseUrl: Uri.parse(adres), token: 'sleutel', name: 'pc', serverId: id),
        client: MockClient((req) async {
          if (req.url.path != '/api/catalog') return http.Response('', 404);
          merken.add(req.headers['If-None-Match']);
          await wacht;
          if (req.headers['If-None-Match'] == 'c$versie') return http.Response('', 304, headers: {'etag': 'c$versie'});
          return http.Response.bytes(utf8.encode(jsonEncode(catalogus())), 200, headers: {'etag': 'c$versie'});
        }),
      );
}

/// Alles wat een scherm over deze nummers kan vragen.
List<Object?> _stand(LibraryStore lib) => [
      for (final t in [...lib.tracks]..sort((a, b) => a.path.compareTo(b.path)))
        [
          t.path, t.title, t.artist, t.album, t.trackNo, t.year, t.genre, t.sizeBytes, t.addedMs, t.verzameling,
          soortVoor(t.path)?.toString(),
          isVasteKeuze(t.path),
          gemeten(t.path)?.toJson().toString(),
          lib.pcPadVan(t.path),
          lib.speelPadVoor(t.path),
          [for (final v in lib.versiesVan(t)) '${v.track.path} ${v.track.title} ${v.soort} ${v.standaard} ${v.anker}'],
          for (final v in lib.versiesVan(t)) [lib.ankerVoor(v.track.path), soortVoor(v.track.path)?.toString()],
          lib.albumForPath(t.path)?.title,
          identical(lib.trackByPath(t.path), t),
        ].toString()
    ];

void main() {
  late Directory krab;
  setUp(() {
    krab = Directory.systemTemp.createTempSync('dm_hergebruik_');
    setAppDirForTest(krab.path);
    resetSoortenVoorToets();
    resetLuidheidVoorTest();
  });
  tearDown(() => krab.deleteSync(recursive: true));

  LibraryStore toestel(_Pc pc) {
    final lib = LibraryStore()..remote = pc.client();
    addTearDown(lib.stopHoesHerkansing);
    return lib;
  }

  Map<String, Track> opPad(LibraryStore lib) => {for (final t in lib.tracks) t.path: t};

  group('een nummer dat niet veranderde', () {
    test('DE KERN: blijft hetzelfde, en alleen het veranderde wordt nieuw', () async {
      final pc = _Pc({for (var i = 0; i < 20; i++) i: {}});
      final lib = toestel(pc);
      expect(await lib.loadRemote(), isTrue);
      final voor = opPad(lib);
      pc.nummers[7] = {'title': 'Nummer 7 (2026 Remaster)'};
      pc.versie++;
      expect(await lib.loadRemote(), isTrue);
      final na = opPad(lib);
      final nieuw = [for (final p in na.keys) if (!identical(na[p], voor[p])) na[p]!.title];
      expect(nieuw, ['Nummer 7 (2026 Remaster)']);
    });

    test('de kopie op het toestel telt mee: bij een start komt niet alles twee keer', () async {
      final pc = _Pc({for (var i = 0; i < 20; i++) i: {}});
      const kopie = CatalogusKopie();
      await kopie.bewaarBytes(utf8.encode(jsonEncode(pc.catalogus())));
      final lib = toestel(pc);
      final eigen = (await kopie.lees())!;
      expect(lib.neemKopieOver(eigen.catalogus, vanToestel: true), isTrue);
      final voor = opPad(lib);
      expect(voor, hasLength(20));
      expect(await lib.loadRemote(), isTrue);
      final na = opPad(lib);
      expect([for (final p in na.keys) if (!identical(na[p], voor[p])) p], isEmpty);
    });

    test('van een andere pc: niets hergebruiken', () async {
      final pc = _Pc({for (var i = 0; i < 4; i++) i: {}});
      final lib = toestel(pc);
      await lib.loadRemote();
      final voor = opPad(lib);
      lib.remote = pc.client(adres: 'http://ander.test:8096', id: 'pc2');
      await lib.loadRemote();
      final na = opPad(lib);
      expect([for (final p in na.keys) if (identical(na[p], voor[p])) p], isEmpty);
    });
  });

  test('DE KERN: na een reeks wijzigingen staat er precies hetzelfde als op een toestel dat vers begint', () async {
    // Elke stap verandert iets anders: een soort, een versie erbij en weer weg, de gekozen versie, een vaste keuze, een
    // rij, een verzameling, het album, een nummer weg en terug.
    final stappen = <void Function(Map<int, Map<String, dynamic>>)>[
      (n) => n[0] = {'soort': 'cd', 'rel': 'a/0.flac'},
      (n) => n[1] = {'versies': _versies(1)},
      (n) => n[1] = {'versies': _versies(1, kies: true)},
      (n) => n[2] = {'vast': true, 'rij': '3'},
      (n) => n[1] = {},
      (n) => n[3] = {'verz': 'Kerstmuziek', 'genre': 'Christmas'},
      (n) => n.remove(4),
      (n) => n[2] = {},
      (n) => n[5] = {'albumId': 'alb0', 'albumTitle': 'Album 0', 'trackNo': 9},
      (n) => n[4] = {'soort': 'vinyl', 'soortGekozen': true},
      (n) => n[0] = {'soort': 'studio', 'rel': 'a/0.flac'},
      (n) => n[4] = {'year': 1999},
    ];
    final pc = _Pc({for (var i = 0; i < 8; i++) i: {}});
    final lib = toestel(pc);
    await lib.loadRemote();
    for (var s = 0; s < stappen.length; s++) {
      stappen[s](pc.nummers);
      pc.versie++;
      expect(await lib.loadRemote(), isTrue, reason: 'stap $s');
      final stand = _stand(lib);
      // Hetzelfde, maar vanaf nul.
      resetSoortenVoorToets();
      for (final t in lib.tracks) {
        zetVasteKeuzeVanPc(t.path, false);
      }
      final vers = toestel(pc);
      await vers.loadRemote();
      expect(stand, _stand(vers), reason: 'stap $s');
    }
  });

  test('een tv zonder scherm las intussen een nieuwere versie van een nummer: dan telt het oude niet meer', () async {
    final pc = _Pc({0: {}, 1: {}});
    final lib = toestel(pc);
    await lib.loadRemote();
    lib.nummersVanPc([TrackDto.fromJson(_nummer(0, {'soort': 'vinyl'}))]);
    pc.versie++;
    await lib.loadRemote();
    expect(soortVoor(opPad(lib).values.firstWhere((t) => t.title == 'Nummer 0').path), isNull);
  });

  group('twee verversingen tegelijk', () {
    test('DE KERN: de tweede wacht op de eerste, en krijgt dan "niets veranderd"', () async {
      final pc = _Pc({0: {}, 1: {}});
      final lib = toestel(pc);
      await lib.loadRemote();
      pc.versie++;
      pc.merken.clear();
      final uit = await Future.wait([lib.loadRemote(quiet: true), lib.loadRemote(quiet: true, vers: true)]);
      expect(pc.merken, ['c1', 'c2'], reason: 'de tweede vraagt met het merkteken van de eerste');
      expect(uit, [true, false]);
    });

    test('drie tegelijk lopen ook na elkaar, en niemand blijft hangen', () async {
      final pc = _Pc({0: {}, 1: {}});
      final lib = toestel(pc);
      await lib.loadRemote();
      pc.versie++;
      pc.merken.clear();
      await Future.wait([for (var i = 0; i < 3; i++) lib.loadRemote(quiet: true)]);
      expect(pc.merken, ['c1', 'c2', 'c2']);
    });

    test('hangt de eerste op een adres dat weg is, dan houdt ze het nieuwe adres niet op', () async {
      final weg = _Pc({0: {}})..wacht = Completer<void>().future;
      final lib = toestel(weg);
      unawaited(lib.loadRemote(quiet: true));
      final pc = _Pc({0: {}, 1: {}});
      lib.remote = pc.client(adres: 'http://nieuw.test:8096');
      expect(await lib.loadRemote(quiet: true).timeout(const Duration(seconds: 1)), isTrue);
      expect(lib.tracks, hasLength(2));
    });

    test('hangt de eerste op hetzelfde adres, dan wacht de tweede niet eindeloos', () async {
      final pc = _Pc({0: {}, 1: {}})..wacht = Completer<void>().future;
      final lib = toestel(pc);
      unawaited(lib.loadRemote(quiet: true));
      await Future<void>.delayed(Duration.zero);
      pc.wacht = null;
      expect(await lib.loadRemote(quiet: true, vers: true).timeout(kVerversWacht * 2), isTrue);
    });
  });

  group('namen uitpluizen gebeurt een keer per naam', () {
    test('wie de gasten aanpast, raakt het onthouden antwoord niet', () {
      // Het eerste antwoord is vers, het tweede komt uit het geheugen.
      splitFeatured('Usher feat. Alicia Keys', 'My Boo').featured.add('Iemand');
      splitFeatured('Usher feat. Alicia Keys', 'My Boo').featured.add('Nog iemand');
      expect(splitFeatured('Usher feat. Alicia Keys', 'My Boo').featured, ['Alicia Keys']);
      expect(splitFeatured('Usher feat. Alicia Keys', 'My Boo').main, 'Usher');
    });

    test('artiest en titel lopen niet in elkaar over', () {
      expect(splitFeatured('A', 'B feat. C').main, 'A');
      expect(splitFeatured('A feat. C', 'B').main, 'A');
      expect(splitFeatured('A B', 'feat. C').main, 'A B');
      expect(zonderFeat('Halo (feat. X)'), 'Halo');
      expect(zonderFeat('Halo (feat. X)'), 'Halo');
    });
  });

  test('het merk van een nummer hangt aan alles wat erin staat', () {
    final basis = _nummer(1, {'versies': _versies(1)});
    final merk = inhoudMerk(basis);
    expect(inhoudMerk(jsonDecode(jsonEncode(basis))), merk);
    for (final ander in [
      {...basis, 'title': 'Nummer 2'},
      {...basis, 'trackNo': 9},
      {...basis, 'vast': true},
      {...basis, 'year': null},
      {...basis, 'luid': {'i': -10.5}},
      {...basis, 'versies': _versies(1, kies: true)},
      {...basis}..remove('sizeBytes'),
    ]) {
      expect(inhoudMerk(ander), isNot(merk), reason: '$ander');
    }
    expect(inhoudMerk(['ab', 'c']), isNot(inhoudMerk(['a', 'bc'])));
    expect(inhoudMerk(1), isNot(inhoudMerk('1')));
  });
}
