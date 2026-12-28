/// Gelijk volume op een gewone speaker — KEF, Sonos, Nest (Saber, 28-12-2026: "Ook KEF en Sonos").
///
/// Die kan zelf niets bijstellen: de pc stuurt een kopie in 24 bit met het volume al goed. Wat hier vastligt: de dB
/// reist als getal in het adres (nooit als filtertekst), de kopie is exact zoveel zachter en verder hetzelfde, wat
/// niets hoeft te veranderen blijft het origineel, en het volgende nummer ligt klaar vóór de speaker erom vraagt.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/dsp.dart' show VolumeStand, speakerSleutel;
import 'package:debridmusic/dsp_winkel.dart';
import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/transcode.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/luidheid.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';

String? _ffmpeg() {
  for (final p in [r'C:\ffmpeg\bin\ffmpeg.exe', r'C:\Program Files\ffmpeg\bin\ffmpeg.exe', '/usr/bin/ffmpeg']) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

/// Een speaker die onthoudt welk adres en welk type hij kreeg.
class _NepUpnp extends UpnpControlPoint {
  final open = <String>[], volgende = <String>[], mimes = <String>[];
  @override
  Future<List<Renderer>> discover({Duration timeout = const Duration(seconds: 3)}) async => const [];
  @override
  Future<void> playUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async {
    open.add(url);
    mimes.add(mime);
  }

  @override
  Future<void> setNextUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async {
    volgende.add(url);
    mimes.add(mime);
  }

  @override
  Future<int?> getVolume(Renderer r) async => 40;
  @override
  Future<List<({String leider, List<String> leden})>?> sonosGroepen(Renderer eender) async => const [];
  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async =>
      (position: const Duration(seconds: 3), duration: const Duration(seconds: 200), trackUri: open.lastOrNull);
  @override
  Future<TransportState?> transportState(Renderer r) async => const TransportState('PLAYING');
}

const _sonos = Renderer(
    id: 'uuid:amp',
    name: 'Sonos Amp',
    host: '192.168.0.20',
    avTransportUrl: 'http://192.168.0.20/av',
    manufacturer: 'Sonos, Inc.',
    udn: 'RINCON_AMP');

void main() {
  group('het getal in het adres', () {
    const url = 'http://pc:47820/stream/x.flac?token=t&cast=1';
    test('heen en terug, op twee cijfers', () {
      expect(metGelijk(url, -4.234), '$url&gv=-4.23');
      expect(gelijkUitVraag('-4.23'), -4.23);
      expect(gelijkUitVraag('2.00'), 2);
    });
    test('DE GRENS: niets te doen, of geen stroom van de pc: het adres blijft zoals het is', () {
      expect(metGelijk(url, null), url);
      expect(metGelijk(url, 0.04), url);
      expect(metGelijk('http://elders/lied.flac', -4), 'http://elders/lied.flac');
    });
    test('DE GRENS: rommel, of een getal dat nooit kan, is geen bijstelling', () {
      for (final s in [null, '', 'abc', 'NaN', 'Infinity', '-41', '10.5', '0', '-4,volume=10']) {
        expect(gelijkUitVraag(s), isNull, reason: '$s');
      }
    });
  });

  group('wat de speaker krijgt', () {
    late Directory map;
    late LanCatalog catalog;
    late _NepUpnp upnp;
    late CastManager cast;
    late List<String> ids;
    late List<String> klaar;
    final gevraagd = <({String titel, int plek, List<String> rij})>[];
    var db = <String, double>{};

    setUp(() {
      map = Directory.systemTemp.createTempSync('dm_gelijk_speaker_');
      final library = LibraryStore()..rootPath = map.path;
      library.tracks.addAll([
        for (final n in ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I'])
          Track(
              path: '${map.path}/A/Album/$n.flac',
              title: n,
              artist: 'A',
              album: 'Album',
              trackNo: 1,
              duration: const Duration(seconds: 200),
              isFlac: true,
              sizeBytes: 1000,
              sampleRate: 44100,
              bitsPerSample: 16),
      ]);
      library.rebuildAlbums();
      catalog = LanCatalog(library);
      ids = [for (final t in catalog.snapshot().catalog.tracks) t.id]
        ..sort((x, y) => catalog.track(x)!.title.compareTo(catalog.track(y)!.title));
      upnp = _NepUpnp();
      gevraagd.clear();
      klaar = [];
      db = {};
      CastManager.gelijkVoor = (t, rij, plek) {
        gevraagd.add((titel: t.title, plek: plek, rij: [for (final x in rij) x.title]));
        return db[t.title] ?? 0;
      };
      CastManager.maakKlaar = klaar.add;
      cast = CastManager(
          catalog: catalog,
          token: 't',
          port: 1,
          upnp: upnp,
          startGrace: Duration.zero,
          adresVoor: (_) async => '192.168.0.2',
          transcoder: Transcoder(ffmpegPath: 'nep'))
        ..kenSpeakersVoorToets([_sonos]);
    });
    tearDown(() {
      CastManager.gelijkVoor = null;
      CastManager.maakKlaar = null;
      DspWinkel.huidige?.dispose();
      DspWinkel.huidige = null;
      cast.dispose();
      catalog.dispose();
      map.deleteSync(recursive: true);
    });

    test('DE KERN: het nummer en het volgende dragen elk hun eigen dB, als FLAC', () async {
      db = {'A': -4.2, 'B': 1.5};
      await cast.play(_sonos.id, ids, 0, alsZone: true);
      expect(upnp.open.single, allOf(contains('.flac?'), contains('cast=1'), endsWith('gv=-4.20')));
      expect(upnp.volgende.last, endsWith('gv=1.50'));
      expect(upnp.mimes, everyElement('audio/flac'));
    });

    test('DE KERN: het volgende nummer ligt klaar vóór de speaker erom vraagt', () async {
      db = {'B': -3};
      await cast.play(_sonos.id, ids, 0, alsZone: true);
      expect(klaar, [upnp.volgende.last]);
    });

    test('DE GRENS: 0 dB is het origineel, zonder omzetting en zonder klaarmaken', () async {
      await cast.play(_sonos.id, ids, 0, alsZone: true);
      expect(upnp.open.single, isNot(contains('gv=')));
      expect(upnp.open.single, isNot(contains('cast=1')));
      expect(klaar, isEmpty);
    });

    test('de rij eromheen gaat mee (voor "album als geheel"), maar niet de hele bibliotheek', () async {
      await cast.play(_sonos.id, ids, 4, alsZone: true);
      final e = gevraagd.firstWhere((g) => g.titel == 'E');
      expect(e.rij, ['B', 'C', 'D', 'E', 'F', 'G', 'H']);
      expect(e.rij[e.plek], 'E');
      final f = gevraagd.firstWhere((g) => g.titel == 'F');
      expect(f.rij[f.plek], 'F');
    });

    test('DE GRENS: een speaker op bit-perfect krijgt het origineel', () async {
      db = {'A': -4.2};
      DspWinkel.huidige = DspWinkel(bestand: File('${map.path}/dsp.json'))
        ..zetStand(speakerSleutel(_sonos.id), VolumeStand.bitPerfect);
      await cast.play(_sonos.id, ids, 0, alsZone: true);
      expect(upnp.open.single, isNot(contains('gv=')));
    });

    test('een andere keuze in Instellingen geldt vanaf het volgende nummer; het lopende loopt door', () async {
      db = {'A': -4.2, 'B': -3};
      await cast.play(_sonos.id, ids, 0, alsZone: true);
      db = {};
      cast.gelijkVeranderd();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(upnp.open.length, 1, reason: 'niets begint opnieuw');
      expect(upnp.volgende.last, isNot(contains('gv=')));
    });
  });

  group('de pc maakt de kopie', () {
    final ffmpeg = _ffmpeg();
    late Directory root;
    late LanServer server;
    late String bron;
    final client = HttpClient();

    setUp(() async {
      root = Directory.systemTemp.createTempSync('dm_gelijk_server_');
      setAppDirForTest(root.path);
      bron = '${root.path}${Platform.pathSeparator}01 Let a Boy Cry.flac';
      if (ffmpeg != null) {
        final r = Process.runSync(ffmpeg, [
          '-hide_banner', '-y', '-f', 'lavfi', '-i', 'aevalsrc=0.9*sin(2*PI*997*t):s=44100:d=1.5', //
          '-c:a', 'flac', '-sample_fmt', 's16', bron,
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      } else {
        File(bron).writeAsBytesSync(List<int>.generate(4096, (i) => i % 256));
      }
      final library = LibraryStore()..rootPath = root.path;
      library.tracks.add(Track(
          path: bron,
          title: 'Let a Boy Cry',
          artist: 'Gala',
          album: 'Come Into My Life',
          trackNo: 1,
          isFlac: true,
          sizeBytes: File(bron).lengthSync(),
          sampleRate: 44100,
          bitsPerSample: 16));
      library.rebuildAlbums();
      server = LanServer(
          library: library,
          token: 'test-token',
          state: LanStateStore(File('${root.path}${Platform.pathSeparator}state.json')),
          pairing: PairingStore(),
          port: 0,
          version: '1');
      expect(await server.start(), isNull);
    });
    tearDown(() async {
      await server.dispose();
      DspWinkel.lusAdres = null;
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException catch (_) {}
    });

    String adres(String extra) => '${DspWinkel.lusAdres!(bron)!}&cast=1$extra';
    Future<String> haal(String url, String naam) async {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      expect(res.statusCode, 200, reason: url);
      final doel = File('${root.path}${Platform.pathSeparator}$naam');
      await res.pipe(doel.openWrite());
      return doel.path;
    }

    String md5Van(String pad, [String? af]) {
      final r = Process.runSync(ffmpeg!,
          ['-v', 'error', '-i', pad, if (af != null) ...['-af', af], '-sample_fmt', 's16', '-f', 'md5', '-']);
      return '${r.stdout}'.trim();
    }

    test('DE KERN: 24 bit, dezelfde frequentie, en teruggezet bit voor bit het origineel', () async {
      if (ffmpeg == null || !server.transcoder.available) {
        markTestSkipped('geen ffmpeg op dit toestel');
        return;
      }
      final uit = await haal(adres('&gv=-6.30'), 'zachter.flac');
      final info = '${Process.runSync(ffmpeg, ['-hide_banner', '-i', uit]).stderr}';
      expect(info, allOf(contains('44100 Hz'), contains('(24 bit)')));
      expect(md5Van(uit), isNot(md5Van(bron)), reason: 'er is iets veranderd');
      expect(
          md5Van(uit,
              'aformat=dbl,volume=volume=6.30dB:precision=double,aresample=out_sample_fmt=s16:dither_method=none'),
          md5Van(bron),
          reason: 'zonder verlies: harder gezet is het weer precies het origineel');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('DE GRENS: zonder gv=, of met rommel erin: het origineel, byte voor byte', () async {
      final origineel = File(bron).readAsBytesSync();
      for (final x in ['', '&gv=kapot', '&gv=0', '&gv=99', '&gv=-4,volume=10']) {
        final pad = await haal(adres(x), 'kaal_${x.hashCode}.flac');
        expect(File(pad).readAsBytesSync(), origineel, reason: x);
      }
    });

    test('klaarmaken zet de kopie in de cache, zodat de speaker niet hoeft te wachten', () async {
      if (ffmpeg == null || !server.transcoder.available) {
        markTestSkipped('geen ffmpeg op dit toestel');
        return;
      }
      final url = Uri.parse(adres('&gv=-3.00')).replace(host: '192.168.0.2').toString();
      await server.maakKlaar(url);
      final cache = Directory('$appDir${Platform.pathSeparator}cast_cache');
      expect(cache.listSync().whereType<File>().where((f) => f.path.endsWith('.flac')), isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
