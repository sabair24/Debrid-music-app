// Twee aparte nummers die dezelfde opname zijn, samenvoegen (Saber, 29-12-2026: "kijk ook ondertussen of ik geen
// dubbele
// liedjes heb … ik heb het niet over dubbele (versies)", en "1. ja" op de lijst van 33). Het dubbele bestand gaat naar
// `_dubbel` (30 dagen, dan de prullenbak); een soort die het blijvende nummer nog niet had — de vinyl van Boombastic —
// gaat er als versie bij; en wie het oude nummer nog vraagt (de rij op de tv, een lijst), krijgt het blijvende.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/draaitafel.dart';
import 'package:debridmusic/draaitafel_meter.dart';
import 'package:debridmusic/dubbel_samen.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/ids.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/paths.dart' show setAppDirForTest;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/versies.dart';
import 'package:flutter_test/flutter_test.dart';

/// De kop van een FLAC met tags en een looptijd, genoeg voor een scan.
List<int> _flac(Map<String, String> tags, {int bits = 16, int hz = 44100, int vulling = 0x5A}) {
  final uit = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> lijf, bool laatste) => uit
    ..add([(laatste ? 0x80 : 0) | type, (lijf.length >> 16) & 0xFF, (lijf.length >> 8) & 0xFF, lijf.length & 0xFF])
    ..add(lijf);
  final totaal = hz * 200;
  final si = List<int>.filled(34, 0);
  si[10] = (hz >> 12) & 0xFF;
  si[11] = (hz >> 4) & 0xFF;
  si[12] = ((hz & 0x0F) << 4) | (1 << 1) | (((bits - 1) >> 4) & 1);
  si[13] = (((bits - 1) & 0x0F) << 4) | ((totaal >> 32) & 0x0F);
  si[14] = (totaal >> 24) & 0xFF;
  si[15] = (totaal >> 16) & 0xFF;
  si[16] = (totaal >> 8) & 0xFF;
  si[17] = totaal & 0xFF;
  blok(0, si, false);
  final b = BytesBuilder();
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final ven = utf8.encode('Lavf');
  u32(ven.length);
  b.add(ven);
  u32(tags.length);
  for (final e in tags.entries) {
    final c = utf8.encode('${e.key}=${e.value}');
    u32(c.length);
    b.add(c);
  }
  blok(4, b.toBytes(), true);
  uit.add(List.filled(4096, vulling));
  return uit.toBytes();
}

void main() {
  final sep = Platform.pathSeparator;
  late Directory wortel;
  late String dubbel;

  setUp(() {
    wortel = Directory.systemTemp.createTempSync('dm_samen_');
    setAppDirForTest(wortel.path);
    dubbel = '${wortel.path}${sep}_dubbel';
    versies.wis();
    resetSoortenVoorToets();
    draaiVan = null;
  });
  tearDown(() {
    versies.wis();
    resetSoortenVoorToets();
    draaiVan = null;
    try {
      wortel.deleteSync(recursive: true);
    } catch (_) {}
  });

  String schrijf(
    String map,
    String titel, {
    int bits = 16,
    int hz = 44100,
    String artiest = 'Shaggy',
    int vulling = 0x5A,
  }) {
    final f = File('${wortel.path}${sep}Albums$sep$artiest$sep$map$sep$titel.flac')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        _flac({'TITLE': titel, 'ARTIST': artiest, 'ALBUM': map}, bits: bits, hz: hz, vulling: vulling),
      );
    return f.path;
  }

  List<String> inDubbel() => [
    if (Directory(dubbel).existsSync())
      for (final f in Directory(dubbel).listSync(recursive: true))
        if (f is File) f.uri.pathSegments.last,
  ]..sort();

  group('de bestanden', () {
    test('het dubbele nummer gaat naar _dubbel, het blijvende verandert niet', () async {
      final houden = schrijf('Boombastic', 'Boombastic (LP version)');
      final weg = schrijf('Best Of', 'Boombastic', vulling: 0x11);
      final was = File(houden).readAsBytesSync();
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path);
      expect(r.klaar, isTrue, reason: r.verslag.join('\n'));
      expect(File(weg).existsSync(), isFalse);
      expect(inDubbel(), ['Boombastic.flac']);
      expect(File(houden).readAsBytesSync(), was);
      expect(Directory(File(weg).parent.path).existsSync(), isFalse, reason: 'geen lege albummap laten staan');
    });

    test('Boombastic: een vinyl die het blijvende nummer nog niet had, gaat er als versie bij', () async {
      final houden = schrijf('Boombastic', 'Boombastic (LP version)');
      final weg = schrijf('Best Of', 'Boombastic', vulling: 0x11);
      final vinyl = schrijf('Best Of (vinyl)', 'Boombastic', hz: 48000, vulling: 0x22);
      versies.voegToe(
        weg,
        Versie(pad: vinyl, soort: Kopiesoort.vinyl, persing: 'LP', bron: 'Vinyl-1648'),
        ankerSoort: Kopiesoort.cd,
      );
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path);
      expect(r.klaar, isTrue, reason: r.verslag.join('\n'));
      final v = versies.versiesVan(houden).single;
      expect(v.soort, Kopiesoort.vinyl);
      expect(v.persing, 'LP');
      expect(v.bron, 'Vinyl-1648');
      expect(File(v.pad).parent.path, '${File(houden).parent.path} (vinyl)');
      expect(File(v.pad).existsSync(), isTrue);
      expect(inDubbel(), ['Boombastic.flac'], reason: 'alleen de cd');
      expect(versies.groep(weg), isNull);
    });

    test('een soort die het blijvende nummer al heeft, gaat mee opzij', () async {
      final houden = schrijf('Timeless', 'Stayin Alive', bits: 24, hz: 192000);
      final cd = schrijf('Timeless (cd)', 'Stayin Alive');
      versies.voegToe(
        houden,
        Versie(pad: cd, soort: Kopiesoort.cd),
        ankerSoort: Kopiesoort.vinyl,
      );
      final weg = schrijf('Los', 'Stayin Alive 2', vulling: 0x11);
      final vinyl = schrijf('Los (vinyl)', 'Stayin Alive 2', bits: 24, hz: 192000, vulling: 0x22);
      versies.voegToe(
        weg,
        Versie(pad: vinyl, soort: Kopiesoort.vinyl),
        ankerSoort: Kopiesoort.cd,
      );
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path);
      expect(r.klaar, isTrue, reason: r.verslag.join('\n'));
      expect([for (final v in versies.versiesVan(houden)) v.pad], [cd]);
      expect(inDubbel(), hasLength(2));
    });

    test('een 16/44,1 zonder bekende soort telt als de cd: er komt geen tweede bij', () async {
      final houden = schrijf('Goodies', '1, 2 Step');
      final weg = schrijf('Goodies 2', 'One, Two Step', vulling: 0x11);
      zetSoort(weg, Kopiesoort.cd);
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path);
      expect(r.klaar, isTrue);
      expect(versies.versiesVan(houden), isEmpty);
      expect(inDubbel(), ['One, Two Step.flac']);
    });

    test('Joe Le Taxi: een kopie zonder soort die van een draaitafel komt, wordt de vinylversie', () async {
      final houden = schrijf('M & J', 'Joe Le taxi', bits: 24, hz: 96000);
      final cd = schrijf('M & J (cd)', 'Joe Le taxi');
      versies.voegToe(
        houden,
        Versie(pad: cd, soort: Kopiesoort.cd),
        ankerSoort: Kopiesoort.studio,
      );
      final weg = schrijf('M & J', 'B1.Joe Le Taxi', bits: 32, hz: 176400, vulling: 0x11);
      final wegCd = schrijf('M & J (cd)', 'B1.Joe Le Taxi', vulling: 0x22);
      versies.voegToe(weg, Versie(pad: wegCd, soort: Kopiesoort.cd));
      final gevraagd = <String>[];
      draaiVan = (digitaal, kandidaat) async {
        gevraagd.add('$digitaal|$kandidaat');
        return (
          soort: Draaisoort.plaat,
          toeren: 33,
          golfUs: 230.0,
          maal: 41.0,
          trilUs: 347.0,
          ppm: -2657.0,
          seconden: 210.0,
        );
      };
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path);
      expect(r.klaar, isTrue, reason: r.verslag.join('\n'));
      expect(gevraagd, ['$cd|$weg'], reason: 'gemeten tegen de cd van het blijvende nummer');
      expect({for (final v in versies.versiesVan(houden)) v.soort}, {Kopiesoort.cd, Kopiesoort.vinyl});
      expect(inDubbel(), ['B1.Joe Le Taxi.flac']);
      expect(File(cd).existsSync(), isTrue);
    });

    test('speelt het nummer, dan gebeurt er niets', () async {
      final houden = schrijf('Goodies', '1, 2 Step');
      final weg = schrijf('Goodies 2', 'One, Two Step');
      final r = await voegDubbelSamen(
        houden: houden,
        weg: weg,
        dubbel: dubbel,
        wortel: wortel.path,
        inGebruik: (p) => p == weg,
      );
      expect(r.klaar, isFalse);
      expect(File(weg).existsSync(), isTrue);
      expect(inDubbel(), isEmpty);
    });

    test('droog: alleen zeggen wat er zou gebeuren', () async {
      final houden = schrijf('Boombastic', 'Boombastic (LP version)');
      final weg = schrijf('Best Of', 'Boombastic');
      final vinyl = schrijf('Best Of (vinyl)', 'Boombastic', hz: 48000);
      versies.voegToe(
        weg,
        Versie(pad: vinyl, soort: Kopiesoort.vinyl),
        ankerSoort: Kopiesoort.cd,
      );
      final r = await voegDubbelSamen(houden: houden, weg: weg, dubbel: dubbel, wortel: wortel.path, droog: true);
      expect(r.klaar, isTrue);
      expect(r.verslag, hasLength(2));
      expect(r.verslag.join('\n'), allOf(contains('vinyl'), contains('_dubbel')));
      expect(File(weg).existsSync(), isTrue);
      expect(File(vinyl).existsSync(), isTrue);
      expect(versies.versiesVan(weg).single.pad, vinyl);
    });

    test('hetzelfde bestand, of een dat er niet is: nee', () async {
      final houden = schrijf('Goodies', '1, 2 Step');
      expect((await voegDubbelSamen(houden: houden, weg: houden, dubbel: dubbel, wortel: wortel.path)).klaar, isFalse);
      expect(
        (await voegDubbelSamen(
          houden: houden,
          weg: '${wortel.path}${sep}weg.flac',
          dubbel: dubbel,
          wortel: wortel.path,
        )).klaar,
        isFalse,
      );
      expect(
        (await voegDubbelSamen(
          houden: '${wortel.path}${sep}weg.flac',
          weg: houden,
          dubbel: dubbel,
          wortel: wortel.path,
        )).klaar,
        isFalse,
      );
      expect(File(houden).existsSync(), isTrue);
    });
  });

  group('de bibliotheek', () {
    LibraryStore winkel(List<(String, String)> nummers) => LibraryStore()
      ..configDirOverride = wortel.path
      ..rootPath = wortel.path
      ..tracks.addAll([for (final (p, t) in nummers) Track(path: p, title: t, artist: 'Stromae', album: 'x')])
      ..rebuildAlbums();

    Future<void> naScan(LibraryStore lib) async {
      for (var i = 0; i < 400 && lib.scanning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }

    test('Alors On Danse: wie het oude nummer nog vraagt, krijgt het blijvende — ook na een herstart', () async {
      final houden = schrijf('Cheese', 'Alors On Danse (Radio Edit)', artiest: 'Stromae');
      final weg = schrijf('Alors On Danse', 'Alors On Danse', artiest: 'Stromae', vulling: 0x11);
      final oudId = trackIdFor(weg, wortel.path), nieuwId = trackIdFor(houden, wortel.path);
      final lib = winkel([(houden, 'Alors On Danse (Radio Edit)'), (weg, 'Alors On Danse')]);
      final r = await lib.voegDubbelsSamen([(houden: houden, weg: weg)], dubbel: dubbel);
      await naScan(lib);
      expect(r.single.klaar, isTrue, reason: r.single.verslag.join('\n'));
      expect(r.single.ids, (oud: oudId, nieuw: nieuwId));
      expect([for (final t in lib.tracks) t.path], [houden]);
      expect(LanCatalog(lib).track(oudId)?.path, houden, reason: 'de rij op de tv vraagt het oude id');
      expect(lib.trackByPath(weg)?.path, houden, reason: 'de rij op de pc kent het oude pad');
      expect(LanCatalog(lib).trackNu(oudId), isNull, reason: 'wie iets weggooit, bedoelt niet het blijvende');

      final opnieuw = winkel([(houden, 'Alors On Danse (Radio Edit)')]);
      await opnieuw.loadHidden();
      expect(LanCatalog(opnieuw).track(oudId)?.path, houden);
    });

    test('via de pc-server: lijst, hartje en telling gaan mee, en een kopie met hetzelfde id kan ook', () async {
      final houden = schrijf('Cheese', 'Alors On Danse (Radio Edit)', artiest: 'Stromae');
      final weg = schrijf('Alors On Danse', 'Alors On Danse', artiest: 'Stromae', vulling: 0x11);
      final onder = '${wortel.path}${sep}DebridMusic Downloads$sep';
      final goed = '${onder}Singles${sep}Snap!${sep}Rhythm.flac';
      File(goed)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(_flac({'TITLE': 'Rhythm', 'ARTIST': 'Snap!'}));
      final kopie = File('${onder}Verzamelingen${sep}Kerst${sep}Singles${sep}Snap!${sep}Rhythm.flac')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(_flac({'TITLE': 'Rhythm', 'ARTIST': 'Snap!'}, vulling: 0x33));
      final oudId = trackIdFor(weg, wortel.path), nieuwId = trackIdFor(houden, wortel.path);
      expect(
        trackIdFor(kopie.path, wortel.path),
        trackIdFor(goed, wortel.path),
        reason: 'daarom op plek en niet op id',
      );
      final lib = winkel([
        (houden, 'Alors On Danse (Radio Edit)'),
        (weg, 'Alors On Danse'),
        (goed, 'Rhythm'),
        (kopie.path, 'Rhythm'),
      ]);
      final staat = LanStateStore(File('${wortel.path}${sep}state.json'));
      staat.applyOps([
        {
          'type': 'playlist.create',
          'id': 'pl1',
          'name': 'Zeven Uur Oudejaarsfeest',
          'trackIds': [oudId],
        },
        {'type': 'favorite', 'id': oudId, 'on': true},
      ]);
      final dm = DownloadManager(
        OnlineService(AppSettings()),
        SoulseekService(AppSettings()),
        wortel.path,
        () async {},
      );
      final server = LanServer(
        library: lib,
        token: 'sleutel',
        state: staat,
        settings: AppSettings(),
        pairing: PairingStore(),
        downloads: dm,
        port: 0,
      );
      expect(await server.start(), isNull);
      final c = RemoteClient(
        RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'),
      );
      try {
        String rel(String p) => relPathOf(p, wortel.path);
        final vraag = {
          'op': 'dubbelSamen',
          'paren': [
            {'houden': rel(houden), 'weg': rel(weg)},
            {'houden': rel(goed), 'weg': rel(kopie.path)},
          ],
        };
        final droog = await c.ask('/api/corrections', {...vraag, 'droog': true});
        expect(droog['paren'], hasLength(2));
        expect(File(weg).existsSync(), isTrue);
        expect(staat.playlists['pl1']!.trackIds, [oudId]);

        final uit = await c.ask('/api/corrections', vraag);
        expect([for (final p in uit['paren'] as List) (p as Map)['klaar']], [true, true]);
        expect(staat.playlists['pl1']!.trackIds, [nieuwId]);
        expect(staat.favoriteTracks, contains(nieuwId));
        expect(File(weg).existsSync(), isFalse);
        expect(kopie.existsSync(), isFalse);
        expect(File(goed).existsSync(), isTrue);
        await expectLater(
          c.ask('/api/corrections', {
            'op': 'dubbelSamen',
            'paren': [
              {'houden': rel(houden), 'weg': 'Albums/bestaat/niet.flac'},
            ],
          }),
          throwsA(anything),
        );
      } finally {
        c.close();
        await server.dispose();
        await naScan(lib);
      }
    });

    test('droog verandert niets aan de bibliotheek', () async {
      final houden = schrijf('Cheese', 'Alors On Danse (Radio Edit)', artiest: 'Stromae');
      final weg = schrijf('Alors On Danse', 'Alors On Danse', artiest: 'Stromae');
      final lib = winkel([(houden, 'Alors On Danse (Radio Edit)'), (weg, 'Alors On Danse')]);
      final r = await lib.voegDubbelsSamen([(houden: houden, weg: weg)], dubbel: dubbel, droog: true);
      expect(r.single.klaar, isTrue);
      expect(lib.tracks, hasLength(2));
      expect(LanCatalog(lib).track(trackIdFor(weg, wortel.path))?.path, weg);
    });
  });
}
