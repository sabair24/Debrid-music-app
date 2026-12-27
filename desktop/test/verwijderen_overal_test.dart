// Zelf een nummer verwijderen (Saber, 27-12-2026): "muziek die ik manueel verwijder moet ook effectief verwijderd
// worden, gelijk van welk toestel, nu doe ik dat vanaf de mac, en toch blijft het liedje spelen … het moet stoppen en
// naar het volgende gaan, is er geen volgende moet het stoppen" en "als ik manueel een liedje verwijder moet alles weg,
// dit is teken dat ik dit liedje niet wil in men BIBliotheek".
//
// Gemeten die ochtend met DJ Khaled — "Brother": de Mac wiste het terwijl de tv het speelde. De pc wiste de cd-kopie,
// en 19 s later stond de studioversie als nummer op dezelfde plek; de tv hoorde van niets en speelde door tot 09:13.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:debridmusic/cd_niet_meer.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/kef.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/organize.dart' show TrackTags;
import 'package:debridmusic/paths.dart' show setAppDirForTest;
import 'package:debridmusic/player.dart' show Rijbediening, Speelbron;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/twijfel.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/verwijderen.dart';
import 'package:debridmusic/zone_opdracht.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

/// Een stuk van [bron] vanaf [begin].
String _stuk(String bron, String begin, int lengte) {
  final i = bron.indexOf(begin);
  expect(i, greaterThanOrEqualTo(0), reason: '"$begin" staat er niet');
  return bron.substring(i, min(bron.length, i + lengte));
}

/// De kop van een FLAC met tags, genoeg voor een scan.
List<int> _flac(Map<String, String> tags) {
  final uit = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> lijf, bool laatste) => uit
    ..add([(laatste ? 0x80 : 0) | type, (lijf.length >> 16) & 0xFF, (lijf.length >> 8) & 0xFF, lijf.length & 0xFF])
    ..add(lijf);
  const hz = 44100, bits = 16, totaal = hz * 200;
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
  uit.add(List.filled(4096, 0x5A));
  return uit.toBytes();
}

void main() {
  final sep = Platform.pathSeparator;
  late Directory wortel;

  setUp(() {
    wortel = Directory.systemTemp.createTempSync('dm_overal_weg_');
    setAppDirForTest(wortel.path);
    versies.wis();
    nummerNietMeer.wis();
  });
  tearDown(() async {
    versies.wis();
    nummerNietMeer.wis();
    await cdNietMeer.haalWeg(cdNietMeer.alle.toList());
    await vinylNietMeer.haalWeg(vinylNietMeer.alle.toList());
    try {
      wortel.deleteSync(recursive: true);
    } catch (_) {}
  });

  String schrijf(String map, String titel) {
    final f = File('${wortel.path}${sep}DJ Khaled$sep$map${sep}01 - $titel.flac')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(_flac({'TITLE': titel, 'ARTIST': 'DJ Khaled', 'ALBUM': map, 'TRACKNUMBER': '1'}));
    return f.path;
  }

  Track nummer(String pad, String titel) => Track(path: pad, title: titel, artist: 'DJ Khaled', album: titel);

  Future<void> wachtOpScan(LibraryStore lib) async {
    for (var i = 0; i < 400 && lib.scanning; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  group('alles van het nummer', () {
    late String cd, studio, vinyl;
    late LibraryStore lib;
    setUp(() {
      cd = schrijf('Brother', 'Brother');
      studio = schrijf('Brother (studio)', 'Brother');
      vinyl = schrijf('Brother (vinyl)', 'Brother');
      versies.voegToe(cd, Versie(pad: studio, soort: Kopiesoort.studio), ankerSoort: Kopiesoort.cd);
      versies.voegToe(cd, Versie(pad: vinyl, soort: Kopiesoort.vinyl), ankerSoort: Kopiesoort.cd);
      lib = LibraryStore()
        ..configDirOverride = wortel.path
        ..rootPath = wortel.path
        ..tracks.add(nummer(cd, 'Brother'))
        ..rebuildAlbums();
    });

    test('DE KERN: "Brother" weg = ook zijn studio- en vinylversie weg, en niets neemt zijn plaats in', () async {
      final gemeld = <String>[];
      lib.speelNietMeer = (p) async => gemeld.addAll(p);
      final uit = await lib.verwijderNummers([cd], fromDisk: true);
      await wachtOpScan(lib);
      expect([cd, studio, vinyl].where((p) => File(p).existsSync()), isEmpty);
      expect(uit, (weg: 3, bleven: 0));
      expect(lib.tracks, isEmpty, reason: 'op 27-12 stond de studioversie 19 s later als nummer terug');
      expect(gemeld, containsAll([cd, studio, vinyl]), reason: 'de spelers laten elke versie los');
      expect(cdNietMeer.bevat(cd), isFalse, reason: 'er is geen nummer meer om over te onthouden');
      expect(vinylNietMeer.bevat(cd), isFalse);
    });

    test('alleen uit de bibliotheek: de bestanden blijven, maar geen versie duikt op bij de volgende scan', () async {
      final uit = await lib.verwijderNummers([cd], fromDisk: false);
      expect(uit, (weg: 0, bleven: 0));
      expect([cd, studio, vinyl].every((p) => File(p).existsSync()), isTrue);
      await lib.scan();
      await wachtOpScan(lib);
      expect(lib.tracks.map((t) => t.path), isEmpty);
    });

    test('één versie of een nep nummer opruimen blijft zoals het was: de beste versie wordt het nummer', () async {
      await lib.removeTracks([cd], fromDisk: true);
      expect(File(studio).existsSync(), isTrue);
      await wachtOpScan(lib);
      expect(lib.tracks.map((t) => t.path), hasLength(1));
    });

    test('de rest van de app hoort welk nummer je niet meer wil', () async {
      final gehoord = <Weggegooid>[];
      lib.nietMeerGewild = (n) async => gehoord.addAll(n);
      await lib.verwijderNummers([cd], fromDisk: true);
      expect(gehoord, hasLength(1));
      expect((gehoord.single.artiest, gehoord.single.titel), ('DJ Khaled', 'Brother'));
      expect(gehoord.single.paden, containsAll([cd, studio, vinyl]));
      expect(gehoord.single.ids, hasLength(3), reason: 'waaronder de toestellen het kennen');
      gehoord.clear();
      await lib.removeTracks([vinyl], fromDisk: true);
      expect(gehoord, isEmpty, reason: 'opruimen door de app is geen "ik wil dit niet"');
    });

    test('een bestand dat even vastzit: nog eens proberen, en eerlijk zijn als het niet lukt', () async {
      var keer = 0;
      lib.wisBestand = (f) async {
        if (f.path == cd && ++keer < 3) throw FileSystemException('in gebruik', f.path);
        if (f.path == vinyl) throw FileSystemException('in gebruik', f.path);
        await f.delete();
      };
      final uit = await lib.verwijderNummers([cd], fromDisk: true);
      expect(File(cd).existsSync(), isFalse, reason: 'de derde keer lukte het');
      expect(File(vinyl).existsSync(), isTrue);
      expect(uit, (weg: 2, bleven: 1));
    });

    test('wat niet gewist kon worden, verdwijnt niet stil uit de bibliotheek', () async {
      final los = schrijf('Los', 'Los');
      lib.tracks.add(nummer(los, 'Los'));
      lib.wisBestand = (f) async => throw FileSystemException('in gebruik', f.path);
      expect(await lib.verwijderNummers([los], fromDisk: true), (weg: 0, bleven: 1));
      expect(lib.tracks.map((t) => t.path), contains(los), reason: 'anders komt het bij de volgende scan terug');
    });
  });

  group('elk toestel hoort het', () {
    late LanServer server;
    late LibraryStore lib;
    late RemoteClient c;
    late String brother, volgend, studio;

    setUp(() async {
      brother = schrijf('Brother', 'Brother');
      studio = schrijf('Brother (studio)', 'Brother');
      volgend = schrijf('I Did It', 'I Did It');
      versies.voegToe(brother, Versie(pad: studio, soort: Kopiesoort.studio), ankerSoort: Kopiesoort.cd);
      lib = LibraryStore()
        ..configDirOverride = wortel.path
        ..rootPath = wortel.path
        ..tracks.addAll([nummer(brother, 'Brother'), nummer(volgend, 'I Did It')]);
      lib.rebuildAlbums();
      server = LanServer(
        library: lib,
        token: 'sleutel',
        state: LanStateStore(File('${wortel.path}${sep}state.json')),
        settings: AppSettings(),
        pairing: PairingStore(),
        port: 0,
      )..vergeetNakijken = const Duration(milliseconds: 60);
      lib.speelNietMeer = (paden) => server.vergeetOveral([for (final p in paden) ?lib.gedeeldId(p)]);
      lib.nietMeerGewild = nummerNietMeer.zet;
      expect(await server.start(), isNull);
      c = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'));
    });
    tearDown(() async {
      c.close();
      await server.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    Future<({List<Map<String, dynamic>> cmds, StreamSubscription<void> sub})> lijn(String toestel,
        {bool tv = false}) async {
      final cmds = <Map<String, dynamic>>[];
      final sub = c.zoneStroom(toestel: toestel, naam: toestel, tv: tv).listen((e) {
        if (e.event == 'cmd') cmds.add((jsonDecode(e.data) as Map).cast<String, dynamic>());
      }, onError: (Object _) {/* de pc gaat dicht aan het eind van de toets */});
      for (var i = 0; i < 100 && !server.zones.bereikbareToestellen().any((t) => t.id == toestel); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return (cmds: cmds, sub: sub);
    }

    Future<void> meld(String toestel, String id, {bool speelt = true}) => c.ask('/api/state/ops', {
          'ops': [
            {
              'type': 'progress',
              'trackId': id,
              'positionMs': 61000,
              'queue': [id],
              'index': 0,
              'playing': speelt,
              'at': DateTime.now().millisecondsSinceEpoch,
            }
          ],
          'deviceId': toestel,
          'deviceName': toestel,
        });

    Future<void> tot(bool Function() klaar) async {
      for (var i = 0; i < 150 && !klaar(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('DE KERN: gewist vanaf de Mac — de tv krijgt meteen "vergeet", met het nummer en zijn versies', () async {
      final tv = await lijn('tv-1', tv: true);
      final id = lib.gedeeldId(brother)!, versie = lib.gedeeldId(studio)!;
      final antwoord = await c.editMetAntwoord(
          {'op': 'removeTracks', 'trackIds': [id], 'fromDisk': true, 'heelNummer': true});
      await tot(() => tv.cmds.any((o) => o['cmd'] == 'vergeet'));
      final op = tv.cmds.firstWhere((o) => o['cmd'] == 'vergeet');
      expect(op['ids'], containsAll([id, versie]));
      expect('${op['id']}', isNotEmpty);
      expect(antwoord['gewist'], 2, reason: 'wat de pc werkelijk wiste, niet wat er gevraagd was');
      expect(antwoord['bleven'], 0);
      expect(File(brother).existsSync() || File(studio).existsSync(), isFalse);
      await tv.sub.cancel();
    });

    test('DE KERN: een ouder toestel (zonder "heelNummer") verwijdert ook het hele nummer, en de pc onthoudt het',
        () async {
      // Vóór 3.9.849 stuurde enkel "Verwijderen" een opdracht zonder prullenbak. De pc wiste dan alleen de cd, de
      // studio werd het nummer, en de cd-jacht haalde de cd opnieuw: "Brother (cd)" kwam telkens terug (27-12-2026).
      final tv = await lijn('tv-1', tv: true);
      final antwoord =
          await c.editMetAntwoord({'op': 'removeTracks', 'trackIds': [lib.gedeeldId(brother)], 'fromDisk': true});
      await tot(() => tv.cmds.any((o) => o['cmd'] == 'vergeet'));
      expect(tv.cmds.where((o) => o['cmd'] == 'vergeet'), hasLength(1));
      expect(antwoord['gewist'], 2);
      expect(File(brother).existsSync() || File(studio).existsSync(), isFalse);
      expect(nummerNietMeer.bevat('DJ Khaled', 'Brother'), isTrue);
      await tv.sub.cancel();
    });

    test('wat een toestel zelf opruimt (een radio) blijft opruimen: alleen dat bestand, en niets onthouden', () async {
      // Nooit de echte prullenbak van deze machine.
      lib
        ..heeftPrullenbak = true
        ..prullenbak = (paden) async {
          for (final p in paden) {
            File(p).deleteSync();
          }
          return paden.toSet();
        };
      await c.editMetAntwoord({
        'op': 'removeTracks',
        'trackIds': [lib.gedeeldId(brother)],
        'fromDisk': true,
        'naarPrullenbak': true,
      });
      expect(File(studio).existsSync(), isTrue);
      expect(nummerNietMeer.bevat('DJ Khaled', 'Brother'), isFalse);
    });

    test('was het het laatste nummer, dan zegt de kaart "Speelt niets" — niet nog altijd "Brother"', () async {
      final tv = await lijn('tv-1', tv: true);
      final id = lib.gedeeldId(brother)!;
      await meld('tv-1', id);
      ZoneStaat kaart() => server.zones.lijst().firstWhere((z) => z.id == 'dev:tv-1');
      expect(kaart().trackId, id);
      await lib.verwijderNummers([brother], fromDisk: true);
      // De tv stopte: er is niets meer om te melden.
      await tot(() => kaart().verplaatstOp > 0);
      expect((kaart().verplaatstOp > 0, kaart().verplaatstNaar), (true, ''),
          reason: 'gestopt, en nergens heen: de kaart zegt "Speelt niets"');
      await tv.sub.cancel();
    });

    test('ook de speakers horen het, en de pc zelf niet nog eens via zijn eigen lijn', () async {
      final v = _stuk(_bron('lib/lan/server.dart'), 'Future<void> vergeetOveral(', 1900);
      expect(v, contains('await cast.vergeet(weg).timeout('));
      final opDePc = <String>[];
      server.bijZoneOpdracht = (op) async {
        opDePc.add('${op['cmd']}');
        return null;
      };
      final pc = await lijn(server.zones.pcId);
      final tv = await lijn('tv-1', tv: true);
      await lib.verwijderNummers([brother], fromDisk: true);
      await tot(() => tv.cmds.any((o) => o['cmd'] == 'vergeet'));
      expect(tv.cmds.where((o) => o['cmd'] == 'vergeet'), hasLength(1));
      expect([...opDePc, for (final o in pc.cmds) '${o['cmd']}'], isNot(contains('vergeet')));
      await pc.sub.cancel();
      await tv.sub.cancel();
    });

    test('en ging hij door naar het volgende, dan staat dat er gewoon', () async {
      final tv = await lijn('tv-1', tv: true);
      await meld('tv-1', lib.gedeeldId(brother)!);
      await lib.verwijderNummers([brother], fromDisk: true);
      await meld('tv-1', lib.gedeeldId(volgend)!);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final kaart = server.zones.lijst().firstWhere((z) => z.id == 'dev:tv-1');
      expect(kaart.titel, 'I Did It');
      expect(kaart.verplaatstOp, 0);
      await tv.sub.cancel();
    });

    test('een gsm die weg was, hoort het als hij terugkomt — maar niet als je het nummer opnieuw haalde', () async {
      final id = lib.gedeeldId(brother)!;
      await lib.verwijderNummers([brother], fromDisk: true);
      final gsm = await lijn('gsm-1');
      await tot(() => gsm.cmds.any((o) => o['cmd'] == 'vergeet'));
      expect(gsm.cmds.firstWhere((o) => o['cmd'] == 'vergeet')['ids'], contains(id),
          reason: 'zijn eigen kopie ("Op dit toestel") moet ook weg');
      await gsm.sub.cancel();
      // Je haalt het zelf opnieuw: hetzelfde bestand, dus hetzelfde id.
      schrijf('Brother', 'Brother');
      lib.tracks.add(nummer(brother, 'Brother'));
      lib.rebuildAlbums();
      lib.notifyListeners();
      final ipad = await lijn('ipad-1');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final ids = [for (final o in ipad.cmds) if (o['cmd'] == 'vergeet') ...(o['ids'] as List)];
      expect(ids, isNot(contains(id)), reason: 'nu wil je het weer');
      await ipad.sub.cancel();
    });
  });

  group('wat een toestel ermee doet', () {
    test('de opdracht geeft de ids door, één keer', () async {
      final gehoord = <Set<String>>[];
      final u = ZoneUitvoerder(
          speler: _GeenSpeler(), rij: _GeenSpeler(), nummer: (_) => null, vergeet: (ids) async => gehoord.add(ids));
      expect(await u.voerUit({'id': 'v1', 'cmd': 'vergeet', 'ids': ['a', 'b']}), isNull);
      expect(await u.voerUit({'id': 'v1', 'cmd': 'vergeet', 'ids': ['a', 'b']}), isNull);
      expect(gehoord, [
        {'a', 'b'}
      ]);
    });

    test('welke nummers van dit toestel het zijn: op hun eigen id, ook als de catalogus ze al niet meer kent', () {
      Track t(String id) => Track(path: 'http://pc.invalid/stream/$id.flac', title: id, artist: 'X', album: 'A');
      final paden = padenVanIds([t('a'), t('b'), t('a'), t('c')], {'a', 'c', 'z'}, (t) => t.title);
      expect(paden, {t('a').path, t('c').path});
    });

    test('main sluit het aan: spelen, de eigen kopieën, de radio, en niet dubbel bij een speaker of een groep', () {
      final main = _bron('lib/main.dart');
      final v = _stuk(main, 'Future<void> vergeetHier(Set<String> ids', 1900);
      expect(v, contains('padenVanIds('));
      expect(v, contains('player.vergeetPaden('));
      expect(v, contains('samenVolger.volgt'), reason: 'wie een groep volgt, volgt het nieuwe nummer van de leider');
      expect(v, contains('offline.remove('));
      expect(v, contains('vooruit.remove('));
      expect(main, contains('vergeet: vergeetHier,'));
      expect(main, contains('library.nietMeerGewild ='));
      final haak = _stuk(main, 'library.speelNietMeer = (paden) async', 700);
      expect(haak.indexOf('gedeeldId'), lessThan(haak.indexOf('player.vergeetPaden')));
      expect(haak, contains('vergeetOveral('));
    });

    test('stond hij op pauze, dan begint het volgende niet vanzelf te spelen', () {
      final v = _stuk(_bron('lib/player.dart'), 'Future<void> vergeetPaden(', 3400);
      expect(v, contains('final speelde = playing;'));
      expect(v, contains('await _openCurrent(spelen: speelde)'));
      expect(v, contains('await _openRadioCurrent(spelen: speelde)'));
      expect(v, contains('_radioDroog = speelde;'), reason: 'anders begint een radio op pauze bij de volgende landing');
    });
  });

  group('op een speaker', () {
    late LanCatalog catalog;
    late List<String> ids;
    setUp(() {
      final lib = LibraryStore()..rootPath = wortel.path;
      const namen = ['Een', 'Twee', 'Drie', 'Vier'];
      lib.tracks.addAll([
        for (final n in namen)
          Track(
              path: '${wortel.path}/A/Album/$n.flac',
              title: n,
              artist: 'A',
              album: 'Album',
              duration: Duration(seconds: n == 'Vier' ? 150 : 200),
              isFlac: true,
              sizeBytes: 1000,
              sampleRate: 44100,
              bitsPerSample: 16),
      ]);
      lib.rebuildAlbums();
      catalog = LanCatalog(lib);
      ids = [for (final t in catalog.snapshot().catalog.tracks) t.id]
        ..sort((a, b) => namen.indexOf(catalog.track(a)!.title) - namen.indexOf(catalog.track(b)!.title));
    });
    tearDown(() => catalog.dispose());

    void metKef(void Function(FakeAsync fa, CastManager cast, _Kef kef) doe,
        {int vanaf = 0, String? radio, String herhaal = 'off', int hoeveel = 3}) {
      fakeAsync((fa) {
        int nu() => 1760000000000000 + fa.elapsed.inMicroseconds;
        final kef = _Kef(nu);
        final cast = CastManager(
          catalog: catalog,
          token: 't',
          port: 47820,
          upnp: UpnpControlPoint(),
          kef: kef,
          startGrace: Duration.zero,
          klokUs: nu,
          adresVoor: (_) async => '192.168.0.117',
          toeval: Random(1),
        )..kenSpeakersVoorToets([_ls50]);
        unawaited(cast.play(_ls50.id, ids.sublist(0, hoeveel), vanaf, alsZone: true, radio: radio, herhaal: herhaal));
        fa.elapse(const Duration(seconds: 30));
        expect(kef.geopend, hasLength(1));
        doe(fa, cast, kef);
        cast.dispose();
        fa.flushTimers(flushPeriodicTimers: false);
      });
    }

    /// De rij van de speaker, met het eerste nummer als het spelende.
    void rijIs(CastManager cast, List<String> rij) {
      expect(cast.rijVan(_ls50.id)!.rij, rij);
      expect(cast.rijVan(_ls50.id)!.index, 0);
    }

    test('DE KERN: het nummer dat speelt weg = meteen het volgende', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend, hasLength(2));
        expect(kef.geopend.last, contains(ids[1]));
        rijIs(cast, [ids[1], ids[2]]);
        expect(kef.stand, 'playing');
      });
    });

    test('ook het volgende gaat weg (een heel album): daar overheen, niet via elk nummer', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[0], ids[1]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend, hasLength(2));
        expect(kef.geopend.last, contains(ids[2]));
      });
    });

    test('er is geen volgende: de speaker stopt, en zijn kaart is leeg', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[2]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.stand, 'stopped');
        expect(cast.laatsteStanden.where((s) => s.id == _ls50.id), isEmpty);
      }, vanaf: 2);
    });

    test('met alles herhalen is het eerste het volgende', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[2]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend.last, contains(ids[0]));
        rijIs(cast, [ids[0], ids[1]]);
      }, vanaf: 2, herhaal: 'all');
    });

    test('een nummer verderop of eerder weg: wat speelt gaat gewoon door', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[0], ids[2]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend, hasLength(1), reason: 'niets opnieuw geopend');
        rijIs(cast, [ids[1]]);
        expect(cast.laatsteStanden.single.trackId, ids[1]);
        // En het gewiste nummer komt daarna niet alsnog: na Twee is het uit.
        fa.elapse(const Duration(seconds: 200));
        expect(kef.geopend, hasLength(1));
      }, vanaf: 1);
    });

    test('op pauze: het volgende staat klaar, maar begint niet vanzelf', () {
      metKef((fa, cast, kef) {
        unawaited(cast.control(_ls50.id, 'pause'));
        fa.elapse(const Duration(seconds: 10));
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 30));
        expect(kef.geopend, hasLength(1), reason: 'niets begint te spelen');
        final kaart = cast.laatsteStanden.single;
        expect((kaart.trackId, kaart.speelt, kaart.positieMs), (ids[1], false, 0));
        unawaited(cast.control(_ls50.id, 'play'));
        fa.elapse(const Duration(seconds: 3));
        expect(kef.geopend.last, contains(ids[1]));
        expect(kef.stand, 'playing');
      });
    });

    test('wat ervóór stond gaat mee weg: hij opent het juiste volgende, en daarna loopt de rij gewoon door', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[0], ids[1]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend.last, contains(ids[2]));
        rijIs(cast, [ids[2], ids[3]]);
        fa.elapse(const Duration(seconds: 210));
        expect(kef.geopend, hasLength(3), reason: 'Een keer Drie, en dan Vier');
        expect(kef.geopend.last, contains(ids[3]));
      }, vanaf: 1, hoeveel: 4);
    });

    test('eerder weg: het spelende nummer begint niet opnieuw, en daarna komt het juiste', () {
      metKef((fa, cast, kef) {
        final begonnen = <String>[];
        cast.bijGeopend = (_, id) => begonnen.add(id);
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 20));
        expect(begonnen, isEmpty);
        fa.elapse(const Duration(seconds: 190));
        expect(kef.geopend, hasLength(2));
        expect(kef.geopend.last, contains(ids[2]));
      }, vanaf: 1);
    });

    test('wat de speaker al klaar had voor straks, wisselt mee', () {
      metKef((fa, cast, kef) {
        expect(kef.klaar, contains(ids[1]));
        unawaited(cast.vergeet({ids[1]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.klaar, contains(ids[2]), reason: 'een Sonos gaat er anders vanzelf naartoe');
        unawaited(cast.vergeet({ids[2]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.klaar, isNull);
        expect(kef.geopend, hasLength(1));
      });
    });

    test('een radio op pauze: wat er daarna landt begint niet vanzelf, "verder" speelt het', () {
      metKef((fa, cast, kef) {
        unawaited(cast.control(_ls50.id, 'pause'));
        fa.elapse(const Duration(seconds: 10));
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 10));
        unawaited(cast.voegToe(_ls50.id, [ids[3]], hierna: false));
        fa.elapse(const Duration(seconds: 30));
        expect(kef.geopend, hasLength(1), reason: 'je had op pauze gezet');
        final kaart = cast.laatsteStanden.single;
        expect((kaart.trackId, kaart.duurMs), (ids[3], 150000), reason: 'niet de lengte van het gewiste nummer');
        unawaited(cast.control(_ls50.id, 'play'));
        fa.elapse(const Duration(seconds: 3));
        expect(kef.geopend.last, contains(ids[3]));
        expect(kef.stand, 'playing');
      }, radio: 'radio A', hoeveel: 1);
    });

    test('een radio op pauze, en "verder" voor er iets geland is: hij vraagt erom, en speelt het zodra het er is', () {
      metKef((fa, cast, kef) {
        unawaited(cast.control(_ls50.id, 'pause'));
        fa.elapse(const Duration(seconds: 10));
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 10));
        final gevraagd = <bool>[];
        final sub = cast.radioGebeurtenis.listen((g) => gevraagd.add(g.wilVerder));
        unawaited(cast.control(_ls50.id, 'play'));
        fa.elapse(const Duration(seconds: 2));
        expect(gevraagd, contains(true));
        unawaited(cast.voegToe(_ls50.id, [ids[3]], hierna: false));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend.last, contains(ids[3]));
        expect(kef.stand, 'playing');
        unawaited(sub.cancel());
      }, radio: 'radio A', hoeveel: 1);
    });

    test('een radio: na het laatste nummer wacht hij op nieuwe, en speelt dan meteen verder', () {
      metKef((fa, cast, kef) {
        unawaited(cast.vergeet({ids[0]}));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.stand, 'stopped');
        expect(cast.isDroog(_ls50.id), isTrue, reason: 'de radio is niet weg: hij vult aan');
        unawaited(cast.voegToe(_ls50.id, [ids[3]], hierna: false));
        fa.elapse(const Duration(seconds: 2));
        expect(kef.geopend.last, contains(ids[3]));
        expect(kef.stand, 'playing');
      }, radio: 'radio A', hoeveel: 1);
    });

    test('een speaker die dit nummer niet speelt, merkt er niets van', () {
      metKef((fa, cast, kef) {
        final gemeld = <bool>[];
        cast.bijStand = () => gemeld.add(true);
        unawaited(cast.vergeet({ids[3], 'iets-anders'}));
        fa.flushMicrotasks();
        expect(kef.geopend, hasLength(1));
        expect(gemeld, isEmpty);
      });
    });
  });

  group('geen zoektocht haalt het terug', () {
    DownloadManager dm() => DownloadManager(
        OnlineService(AppSettings()), SoulseekService(AppSettings()), wortel.path, () async {})
      ..twijfel = Twijfellijst('${wortel.path}${sep}twijfel.json');

    test('de lijst: op artiest en titel, bewaard en terug, en weg zodra je het zelf weer haalt', () async {
      final f = File('${wortel.path}${sep}nummer_niet_meer.json');
      final l = NummerNietMeer(bestand: f);
      await l.zet([(artiest: 'DJ Khaled', titel: 'Brother', paden: const [], ids: const ['x1'])]);
      final terug = NummerNietMeer(bestand: f);
      await terug.laad();
      expect(terug.bevat('dj khaled', 'BROTHER'), isTrue);
      expect(terug.bevat('DJ Khaled', 'I Did It'), isFalse);
      expect(terug.bevat('', 'Brother'), isFalse);
      expect(terug.ids, ['x1']);
      await terug.haalWeg('DJ Khaled', 'Brother');
      expect(terug.bevat('DJ Khaled', 'Brother'), isFalse);
      // Kwam het langs een andere weg terug (een download, een map erbij), dan ziet de scan het.
      await l.ruimOp(heb: (a, t) => false, kent: (id) => false);
      expect((l.bevat('DJ Khaled', 'Brother'), l.ids.length), (true, 1));
      await l.ruimOp(heb: (a, t) => t == 'Brother', kent: (id) => id == 'x1');
      expect((l.bevat('DJ Khaled', 'Brother'), l.ids.length), (false, 0));
    });

    test('een lopende download van dat nummer stopt, en zijn kopie gaat uit "Klaar om te kiezen"', () async {
      final d = dm();
      final brother = DownloadJob('Brother')
        ..status = 'upgrading'
        ..authority = const TrackTags(title: 'Brother', artist: 'DJ Khaled', album: 'Brother', trackNo: 1);
      final ander = DownloadJob('I Did It')
        ..status = 'upgrading'
        ..authority = const TrackTags(title: 'I Did It', artist: 'DJ Khaled', album: 'Brother', trackNo: 2);
      d.jobs.addAll([brother, ander]);
      final pad = '${wortel.path}${sep}Brother.flac';
      d.twijfel!.zet(Twijfelgeval(
          id: 't1', pad: pad, kandidaat: '$pad.nieuw', bron: 'x', score: .8, kwaliteit: '16/44,1', ms: 0, grootte: 1));
      await d.vergeetNummers([(artiest: 'DJ Khaled', titel: 'Brother', paden: [pad], ids: const [])]);
      expect(brother.cancelled, isTrue);
      expect(ander.cancelled, isFalse);
      expect(d.twijfel!.van(pad), isNull);
    });

    test('de radio slaat over wat je weggooide; zelf op ▶ tikken mag altijd', () async {
      final gevraagd = <String>[];
      final d = DownloadManager(OnlineService(AppSettings()), _Zoeker(gevraagd), wortel.path, () async {});
      await nummerNietMeer.zet([(artiest: 'DJ Khaled', titel: 'Brother', paden: const [], ids: const [])]);
      expect(await d.haalVoorRadio(artiest: 'DJ Khaled', titel: 'Brother'), isNull);
      expect(gevraagd, isEmpty, reason: 'er wordt niet eens gezocht');
      try {
        await d.haalEnLaatHoren(artiest: 'DJ Khaled', titel: 'Brother', losVanDeRadio: true);
      } catch (_) {/* er is hier geen echte bron */}
      expect(gevraagd, isNotEmpty);
    });

    test('haal je het zelf opnieuw, dan wil je het weer: de betere kopie erna wordt niet weggegooid', () async {
      final d = DownloadManager(OnlineService(AppSettings()), _Zoeker([]), wortel.path, () async {});
      Future<void> haal(TrackTags t) => d.zoekEnHaal(
          naam: t.title, key: 'k-${t.title}', authority: t, zoek: () async => const <SoulseekFile>[]);
      await nummerNietMeer.zet([(artiest: 'DJ Khaled', titel: 'Brother', paden: const [], ids: const [])]);
      await haal(const TrackTags(title: 'I Did It', artist: 'DJ Khaled', album: 'Brother', trackNo: 2));
      expect(nummerNietMeer.bevat('DJ Khaled', 'Brother'), isTrue, reason: 'een ander nummer');
      await haal(const TrackTags(title: 'Brother', artist: 'DJ Khaled', album: 'Brother', trackNo: 1));
      expect(nummerNietMeer.bevat('DJ Khaled', 'Brother'), isFalse);
      // De drie plekken waar jij een download start: van een bron, met een zoektocht, en een heel album.
      final online = File('lib/online.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect('_weerGewild(job.authority);'.allMatches(online), hasLength(3));
    });

    test('een betere kopie die nog onderweg was, landt niet meer als nieuw nummer', () {
      final online = File('lib/online.dart').readAsStringSync().replaceAll('\r\n', '\n');
      final wens = _stuk(online, 'Future<_Wenskeuring> _keurVoorWens(', 5200);
      expect(wens, contains('if (_zelfWeggegooid(bestaand, w.artist, w.title))'));
      final beter = _stuk(online, "je nummer is er niet meer — weggegooid", 900);
      expect(beter, contains('_zelfWeggegooid(bestaand, job.authority?.artist, job.authority?.title)'));
    });
  });

  group('het venster', () {
    test('het zegt wat er weggaat, ook de versies, en gebruikt "alles van het nummer"', () {
      final v = _stuk(_bron('lib/main.dart'), 'Future<void> _confirmDelete(', 4200);
      expect(v, contains('lib.verwijderNummers(paths, fromDisk: fromDisk)'));
      expect(v, contains('verwijderUitleg('));
      expect(v, contains('verwijderMelding('));
    });

    test('de zinnen', () {
      expect(verwijderUitleg(1, 0), startsWith('Dit gaat over 1 nummer.'));
      expect(verwijderUitleg(1, 2), startsWith('Dit gaat over 1 nummer, met alle versies ervan (3 bestanden).'));
      expect(verwijderUitleg(12, 0), startsWith('Dit gaat over 12 nummers.'));
      expect(verwijderUitleg(1, 0), contains('stopt overal met spelen'));
      expect(verwijderMelding('“Brother”', vanSchijf: true, weg: 2, bleven: 0),
          '“Brother” verwijderd — 2 bestanden van je pc gewist.');
      expect(verwijderMelding('“Brother”', vanSchijf: true, weg: 1, bleven: 0),
          '“Brother” verwijderd — 1 bestand van je pc gewist.');
      expect(verwijderMelding('“Brother”', vanSchijf: true, weg: 1, bleven: 1),
          contains('1 bestand kon niet weg'));
      expect(verwijderMelding('“Brother”', vanSchijf: false, weg: 0, bleven: 0),
          '“Brother” uit je bibliotheek gehaald (bestanden staan er nog).');
    });
  });
}

class _GeenSpeler implements Speelbron, Rijbediening {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Een Soulseek die alleen opschrijft wat er gevraagd werd.
class _Zoeker extends SoulseekService {
  _Zoeker(this.gevraagd) : super(AppSettings());
  final List<String> gevraagd;

  @override
  bool get available => true;

  @override
  Future<List<SoulseekFile>> search(String query,
      {void Function(List<SoulseekFile>)? onPartial,
      void Function(String)? gebruikteVraag,
      bool achtergrond = false,
      List<String> extra = const [],
      bool terugval = true,
      bool telling = false,
      bool Function()? nogNodig,
      Zoekrem? eigenRem}) async {
    gevraagd.add(query);
    return const [];
  }
}

/// Een KEF zoals in cast.log: speelt na de opdracht, staat aan het eind van een nummer op "stopped" en kent geen
/// volgend nummer (zie kef_kaart_na_wissel_test.dart).
class _Kef extends KefBediening {
  _Kef(this.nu);
  final int Function() nu;
  int duurUs = 200000000;
  String stand = 'stopped';
  String? uri;
  int beginUs = 0;
  int? stilPlekUs, gepauzeerdOp;
  final geopend = <String>[];

  /// Wat hij al klaar heeft voor na dit nummer ([setNextUrl]).
  String? klaar;

  void _bij() {
    if (stand == 'paused' && gepauzeerdOp != null && nu() - gepauzeerdOp! >= 4000000) {
      stand = 'stopped';
      uri = null;
      stilPlekUs = 0;
    }
    if (stand == 'playing' && nu() - beginUs >= duurUs) {
      stand = 'stopped';
      stilPlekUs = duurUs;
    }
  }

  int _plekUs() {
    _bij();
    return stand == 'playing' ? nu() - beginUs : (stilPlekUs ?? 0);
  }

  @override
  Future<void> playUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async {
    geopend.add(url);
    uri = url;
    stand = 'playing';
    beginUs = nu();
    duurUs = duration?.inMicroseconds ?? 200000000;
  }

  @override
  Future<void> wisVolgende(Renderer renderer) async => klaar = null;

  @override
  Future<void> setNextUrl(Renderer renderer, String url,
      {required String title,
      required String artist,
      required String album,
      required String mime,
      String? artUrl,
      Duration? duration}) async =>
      klaar = url;

  @override
  Future<void> pause(Renderer r) async {
    _bij();
    if (stand != 'playing') return;
    stilPlekUs = nu() - beginUs;
    stand = 'paused';
    gepauzeerdOp = nu();
  }

  @override
  Future<void> play(Renderer r) async {
    _bij();
    if (stand != 'paused') return;
    beginUs = nu() - stilPlekUs!;
    stand = 'playing';
  }

  @override
  Future<void> seek(Renderer r, Duration to) async {
    _bij();
    if (stand == 'playing') {
      beginUs = nu() - to.inMicroseconds;
    } else {
      stilPlekUs = to.inMicroseconds;
    }
  }

  @override
  Future<void> stop(Renderer r) async {
    stand = 'stopped';
    uri = null;
  }

  @override
  Future<int?> getVolume(Renderer r) async => 21;

  @override
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async =>
      (position: Duration(microseconds: _plekUs()), duration: Duration(microseconds: duurUs), trackUri: uri);

  @override
  Future<TransportState?> transportState(Renderer r) async {
    _bij();
    return TransportState(switch (stand) { 'playing' => 'PLAYING', 'paused' => 'PAUSED_PLAYBACK', _ => 'STOPPED' });
  }
}

final _ls50 = kefRenderer(host: '192.168.0.100', naam: 'LS50 Wireless II-1729d5', model: 'SP4025');
