// Elke hoes stond na een warme start twee keer in het geheugen, op elk toestel dat zijn bibliotheek van de pc krijgt
// (18-12-2026). Gemeten met de Dart VM-service op een Mac: 378 MB voor de 1448 hoezen van Saber, die samen 190 MB zijn.
//
// Een warme start toont eerst de kopie op het toestel, en even later de verse catalogus van de pc — met nieuwe
// albumobjecten. De hoezenronde op de oude las gewoon door, en de ronde erna las alles nog eens voor de nieuwe.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Een nep-pc met [aantal] albums van één nummer. Elk album heeft er een gekozen hoes, zoals 1367 van Sabers 1448.
class _Pc {
  _Pc(this.aantal);
  final int aantal;

  /// De catalogus verandert (nieuwe albumobjecten op het toestel), zonder dat er iets aan de hoezen verandert.
  int versie = 1;

  /// Van deze albums koos de eigenaar daarna een andere hoes.
  final Set<int> andereKeuze = {};

  /// Deze albums hebben geen gekozen hoes, zoals 81 van Sabers 1448: de catalogus noemt dan geen merkteken.
  final Set<int> zonderKeuze = {};

  /// Zolang dit niet af is, antwoordt de pc niet op een vraag om een hoes.
  Future<void>? hoesWacht;
  int hoesvragen = 0;

  Uint8List hoes(int i) =>
      Uint8List.fromList(List.generate(2000, (k) => (k * (i + 1) + (andereKeuze.contains(i) ? 101 : 0)) % 251));
  String merk(int i) => CoverEnricher.hoesMerk(hoes(i));

  Map<String, dynamic> _catalogus() => {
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
              if (!zonderKeuze.contains(i)) 'artTag': merk(i),
            },
        ],
        'tracks': [
          for (var i = 0; i < aantal; i++)
            {
              'id': i.toString().padLeft(24, '0'),
              'albumId': 'alb$i',
              'artistId': 'art$i',
              'title': 'Nummer $i',
              'artistName': 'Artiest $i',
              'albumTitle': 'Album $i',
              'streamPath': '/stream/${i.toString().padLeft(24, '0')}.flac',
              'ext': 'flac',
              'trackNo': 1,
            },
        ],
        'generatedAt': versie,
      };

  RemoteClient client() => RemoteClient(
        RemoteEndpoint(baseUrl: Uri.parse('http://pc.test:8096'), token: 'sleutel', name: 'pc', serverId: 'pc1'),
        client: MockClient((req) async {
          if (req.url.path == '/api/catalog') {
            return http.Response.bytes(utf8.encode(jsonEncode(_catalogus())), 200, headers: {'etag': 'c$versie'});
          }
          if (!req.url.path.startsWith('/art/')) return http.Response('', 404);
          hoesvragen++;
          await hoesWacht;
          final i = int.parse(req.url.pathSegments.last.substring(3));
          // Met het plafond erachter, zoals de echte pc (server.dart, `_art`).
          final tag = '"${merk(i)}-w1024"';
          if (req.headers['If-None-Match'] == tag) return http.Response('', 304, headers: {'etag': tag});
          return http.Response.bytes(hoes(i), 200, headers: {'etag': tag});
        }),
      );
}

void main() {
  late Directory krab;
  late AppSettings settings;

  setUp(() {
    krab = Directory.systemTemp.createTempSync('dm_nietdubbel_');
    setAppDirForTest(krab.path);
    settings = AppSettings();
  });
  tearDown(() => krab.deleteSync(recursive: true));

  Future<LibraryStore> toestel(_Pc pc) async {
    final lib = LibraryStore()..remote = pc.client();
    addTearDown(lib.stopHoesHerkansing);
    expect(await lib.loadRemote(), isTrue);
    return lib;
  }

  /// Alle hoezen al op de schijf van dit toestel, zoals na elke vorige keer dat de app draaide.
  Future<void> eersteKeer(_Pc pc) async {
    final lib = await toestel(pc);
    await lib.loadRemoteCovers(settings);
    expect(lib.albums.where((a) => a.cover == null), isEmpty);
    pc.hoesvragen = 0;
  }

  Map<String, Album> opTitel(LibraryStore lib) => {for (final a in lib.albums) a.title: a};

  test('DE KERN: komt de verse catalogus midden in de hoezenronde, dan staat elke hoes één keer in het geheugen', () async {
    final pc = _Pc(200);
    await eersteKeer(pc);

    final lib = await toestel(pc);
    final oud = opTitel(lib);
    final ronde = lib.loadRemoteCovers(settings);
    pc.versie++;
    expect(await lib.loadRemote(), isTrue);
    expect(oud.values.where((a) => a.cover == null), isNotEmpty, reason: 'de ronde was nog bezig');
    unawaited(lib.loadRemoteCovers(settings));
    await ronde;

    final nieuw = opTitel(lib);
    expect(identical(nieuw['Album 0'], oud['Album 0']), isFalse, reason: 'nieuwe objecten');
    expect(nieuw.values.where((a) => a.cover == null), isEmpty, reason: 'en alle hoezen staan er');
    final dubbel = [
      for (final e in nieuw.entries)
        if (oud[e.key]!.cover != null && !identical(oud[e.key]!.cover, e.value.cover)) e.key,
    ];
    // Hoogstens de zes die op dat moment net gelezen werden.
    expect(dubbel.length, lessThanOrEqualTo(6),
        reason: 'de oude objecten blijven nog lang in gebruik (scans_vooraf.dart loopt er uren over)');
  });

  test('en vraagt niemand daarna om een nieuwe ronde, dan krijgen de nieuwe albums hun hoezen toch', () async {
    final pc = _Pc(200);
    await eersteKeer(pc);
    final lib = await toestel(pc);
    final ronde = lib.loadRemoteCovers(settings);
    pc.versie++;
    expect(await lib.loadRemote(), isTrue);
    await ronde;
    expect(lib.albums.where((a) => a.cover == null), isEmpty);
  });

  test('DE KERN: een gekozen hoes die hier ligt staat er al terwijl de pc nog moet antwoorden', () async {
    // Het merk op schijf draagt het plafond ("f660aba6-w1024"), dat in de catalogus niet ("f660aba6"). Zo gold elke gekozen
    // hoes bij het lezen als achterhaald, en wachtte hij op de pc.
    final pc = _Pc(20);
    await eersteKeer(pc);
    final stil = Completer<void>();
    pc.hoesWacht = stil.future;
    final lib = await toestel(pc);
    final ronde = lib.loadRemoteCovers(settings);
    for (var i = 0; i < 400 && pc.hoesvragen < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(pc.hoesvragen, 6, reason: 'de navraag loopt, en de pc zwijgt');
    final zonder = lib.albums.where((a) => a.cover == null).length;
    stil.complete();
    await ronde;
    expect(zonder, 0, reason: 'wat hier ligt en klopt, wacht niet op de pc');
  });

  test('DE GRENS: koos je intussen op de pc een andere hoes, dan komt die er', () async {
    final pc = _Pc(60);
    await eersteKeer(pc);
    final lib = await toestel(pc);
    final ronde = lib.loadRemoteCovers(settings);
    pc.andereKeuze.addAll([0, 30, 59]);
    pc.versie++;
    expect(await lib.loadRemote(), isTrue);
    unawaited(lib.loadRemoteCovers(settings));
    await ronde;
    final nieuw = opTitel(lib);
    for (var i = 0; i < pc.aantal; i++) {
      expect(nieuw['Album $i']!.cover, pc.hoes(i), reason: 'Album $i');
    }
  });

  test('DE KERN: ook een hoes zonder merkteken wordt nog nagevraagd als een nieuwe catalogus de ronde afbrak', () async {
    // De catalogus zegt voor zo'n plaat niet of haar hoes veranderde; alleen de navraag merkt het. Brak een nieuwe catalogus
    // de ronde af, dan had de plaat haar hoes al van schijf, en sloeg de volgende ronde haar over: een warme start begint
    // altijd zo, dus het toestel hield de oude hoes voorgoed.
    final pc = _Pc(200)..zonderKeuze.addAll([for (var i = 150; i < 200; i++) i]);
    await eersteKeer(pc);
    pc.andereKeuze.addAll(pc.zonderKeuze);
    final lib = await toestel(pc);
    final oud = opTitel(lib);
    final ronde = lib.loadRemoteCovers(settings);
    for (var i = 0; i < 400 && oud.values.where((a) => a.cover != null).length < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(oud.values.where((a) => a.cover != null).length, lessThan(200), reason: 'de ronde was nog bezig');
    pc.versie++;
    expect(await lib.loadRemote(), isTrue);
    unawaited(lib.loadRemoteCovers(settings));
    await ronde;
    final nieuw = opTitel(lib);
    final fout = [for (var i = 0; i < pc.aantal; i++) if (!listEquals(nieuw['Album $i']!.cover, pc.hoes(i))) i];
    expect(fout, isEmpty, reason: 'deze platen houden hun oude hoes');
  });
}
