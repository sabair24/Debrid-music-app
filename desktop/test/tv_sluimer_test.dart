// Een tv die alleen als dienst draait, zonder scherm en zonder muziek, laadt zijn bibliotheek niet (Saber, 18-12-2026:
// "als de app alleen als dienst op de achtergrond draait, mag ze geen volledige bibliotheek of interface laden"). Hij
// blijft gekoppeld, en de wachtrij van de vorige keer staat klaar; de rest komt als er een scherm is of muziek speelt.
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/catalogus_kopie.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/client_session.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/vaste_naam.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('de sessie', () {
    late Directory krab, wortel;
    late LanServer server;
    late LibraryStore pc;
    late PairingStore koppelen;

    setUp(() async {
      krab = Directory.systemTemp.createTempSync('dm_sluimer_');
      setAppDirForTest(krab.path);
      wortel = Directory.systemTemp.createTempSync('dm_sluimer_pc_');
      pc = LibraryStore()
        ..rootPath = wortel.path
        ..configDirOverride = wortel.path;
      for (final (album, titels) in [
        ('Dummy', ['Mysterons', 'Sour Times']),
        ('Third', ['Silence', 'Hunter', 'Nylon Smile']),
      ]) {
        final map = Directory('${wortel.path}/Portishead/$album')..createSync(recursive: true);
        for (final (i, titel) in titels.indexed) {
          final f = File('${map.path}/0${i + 1} $titel.flac')..writeAsBytesSync(List.filled(64, i));
          pc.tracks.add(Track(
              path: f.path, title: titel, artist: 'Portishead', album: album, trackNo: i + 1, isFlac: true, sizeBytes: 64));
        }
      }
      pc.rebuildAlbums();
      koppelen = PairingStore();
      server = LanServer(
        library: pc,
        token: 'sleutel',
        state: LanStateStore(File('${wortel.path}/state.json')),
        pairing: koppelen,
        port: 0,
        settings: AppSettings(),
      );
      expect(await server.start(), isNull);
    });
    tearDown(() async {
      await server.dispose();
      for (final map in [wortel, krab]) {
        try {
          map.deleteSync(recursive: true);
        } on FileSystemException {/* een laat bestand; tijdelijke map */}
      }
    });

    Future<RemoteEndpoint> koppel() => RemoteClient.pair(
        Uri.parse('http://127.0.0.1:${server.boundPort}'), koppelen.start(), deviceName: 'Shield', deviceId: 'shield-1');

    ClientSession sessie(LibraryStore lib, {bool Function()? overbodig}) {
      final s = ClientSession(library: lib, settings: AppSettings(), owner: false, applyMediaResolver: (_) {})
        ..bibliotheekOverbodig = overbodig;
      addTearDown(s.dispose);
      addTearDown(lib.stopHoesHerkansing);
      return s;
    }

    /// Eén keer gewoon verbonden geweest: dan ligt de catalogus op het toestel.
    Future<RemoteEndpoint> metKopie() async {
      final e = await koppel();
      final s = sessie(LibraryStore());
      await s.connect(e);
      for (var i = 0; i < 100 && await const CatalogusKopie().merk() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await const CatalogusKopie().merk(), isNotNull);
      return e;
    }

    test('DE KERN: zonder scherm en zonder muziek blijft de bibliotheek weg, en is hij wel verbonden', () async {
      final e = await metKopie();
      final lib = LibraryStore();
      final s = sessie(lib, overbodig: () => true);
      var herstelOp = -1;
      await s.connect(e, remember: false, zodraErIetsStaat: () async => herstelOp = lib.tracks.length);
      expect(s.sluimert, isTrue);
      expect(lib.tracks, isEmpty);
      expect(lib.albums, isEmpty);
      expect(herstelOp, 0, reason: 'de wachtrij mag hersteld worden, ook zonder bibliotheek');
      expect(s.ready, isTrue);
      expect(lib.remote, isNotNull);
      expect(lib.geenVerbinding, isNull);
      expect(s.lastError, isNull);

      // Een download die klaar is (of de ronde van vijftien seconden) maakt hem niet wakker.
      await s.refreshNow();
      expect(lib.tracks, isEmpty);
    });

    test('zodra er een scherm is of muziek, staat de bibliotheek er, en daarna vers van de pc', () async {
      final e = await metKopie();
      var overbodig = true;
      final lib = LibraryStore();
      final s = sessie(lib, overbodig: () => overbodig);
      await s.connect(e, remember: false);
      overbodig = false;
      await s.bibliotheekNodig();
      expect(s.sluimert, isFalse);
      expect(lib.tracks, hasLength(5));
      for (var i = 0; i < 100 && lib.fromCloudMirror; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(lib.fromCloudMirror, isFalse, reason: 'na de kopie komt de echte catalogus');
      // Nog eens vragen kost niets.
      await s.bibliotheekNodig();
      expect(lib.tracks, hasLength(5));
    });

    test('ook met de pc uit staat hij er meteen, uit de kopie', () async {
      final e = await metKopie();
      await server.dispose();
      final lib = LibraryStore();
      final s = sessie(lib, overbodig: () => true);
      await s.connect(e, remember: false);
      expect(s.sluimert, isTrue);
      expect(lib.tracks, isEmpty, reason: 'een pc die niet antwoordt is geen reden om de kopie te laden');
      await s.bibliotheekNodig();
      expect(lib.tracks, hasLength(5));
    });

    test('ligt er nog geen kopie, dan laadt hij gewoon: anders was er straks niets om op terug te vallen', () async {
      final e = await koppel();
      final lib = LibraryStore();
      final s = sessie(lib, overbodig: () => true);
      await s.connect(e);
      expect(s.sluimert, isFalse);
      expect(lib.tracks, hasLength(5));
    });

    test('een ander toestel dan de tv sluimert nooit', () async {
      final e = await metKopie();
      final lib = LibraryStore();
      final s = sessie(lib);
      await s.connect(e, remember: false);
      expect(s.sluimert, isFalse);
      expect(lib.tracks, hasLength(5));
    });

    test('de wachtrij van de vorige keer: alleen die nummers uit de kopie, met hun naam en hun plaat', () async {
      final e = await metKopie();
      final vol = LibraryStore();
      final vs = sessie(vol);
      await vs.connect(e, remember: false);
      final rij = [for (final t in vol.tracks.where((t) => t.album == 'Third')) t.path];
      expect(rij, hasLength(3));

      final lib = LibraryStore();
      final s = sessie(lib, overbodig: () => true);
      await s.connect(e, remember: false);
      final uit = await const CatalogusKopie().leesNummers({for (final p in rij) pcNummerId(p)!});
      expect(uit.nummers, hasLength(3));
      expect(uit.albums.map((a) => a.title), ['Third']);
      final nummers = lib.nummersVanPc(uit.nummers);
      expect(nummers.keys.toSet(), rij.toSet());
      expect(nummers[rij.first]!.title, 'Silence');
      expect(nummers[rij.first]!.album, 'Third');
      expect(lib.tracks, isEmpty);
    });

    test('een onleesbare of ontbrekende kopie geeft een lege wachtrij, geen fout', () async {
      expect((await const CatalogusKopie().leesNummers({'x'})).nummers, isEmpty);
      appFile('catalogus.json').writeAsStringSync(jsonEncode(['geen catalogus']));
      expect((await const CatalogusKopie().leesNummers({'x'})).nummers, isEmpty);
    });
  });
}
