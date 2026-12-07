// De cd en de achterkant meteen: een toestel vraagt ze eerst aan de pc (Saber, 21-10-2026, over Azizam op de
// gsm: "het duurde even voor ik de afbeelding van de cd zag … Ook na updates of koude start of wissel van
// toestel moet die er direct staan").
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';

Uint8List _b(int n, [int lengte = 400]) => Uint8List.fromList(List.filled(lengte, n));

/// De aangewezen voorkant van deze toetsen, zoals een echte scan hem geeft. Sinds 22-11-2026 legt een toestel zijn eigen
/// rollen over het antwoord van de pc, en een rol die niet te halen is telt niet als afgerond (rollen_meteen_test.dart).
Future<T> _metRol<T>(Future<T> Function() f) => http.runWithClient(
    f,
    () => MockClient((req) async =>
        req.url.host == 'voorbeeld.invalid' ? http.Response.bytes(_b(9, 800), 200) : http.Response('', 404)));

void main() {
  group('kunstNaarJson / kunstUitJson', () {
    test('heen en terug, met herkomst en of het af is', () {
      final a = ReleaseArt(front: _b(1), back: _b(2), disc: _b(3), bron: 'dz:1', formaat: 'CD');
      final v = kunstUitJson(kunstNaarJson(a, klaar: true))!;
      expect(v.klaar, isTrue);
      expect(v.art.front, a.front);
      expect(v.art.back, a.back);
      expect(v.art.disc, a.disc);
      expect(v.art.bron, 'dz:1');
      expect(v.art.formaat, 'CD');
      final alleenCd = kunstUitJson(kunstNaarJson(ReleaseArt(disc: _b(3)), klaar: false))!;
      expect(alleenCd.klaar, isFalse);
      expect(alleenCd.art.front, isNull);
      expect(alleenCd.art.disc, _b(3));
    });

    test('leeg of rommel: null', () {
      expect(kunstUitJson(null), isNull);
      expect(kunstUitJson('x'), isNull);
      expect(kunstUitJson({'klaar': true}), isNull);
      expect(kunstUitJson({'disc': '%%% geen base64'}), isNull);
    });
  });

  group('de keten vraagt eerst de pc', () {
    late Directory krab;
    setUp(() {
      krab = Directory.systemTemp.createTempSync('dm_kunstpc_');
      setAppDirForTest(krab.path);
    });
    tearDown(() {
      DiscogsArtwork.vanDePc = null;
      DiscogsArtwork.zuinig = null;
      try {
        krab.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('heeft de pc het af, dan is dat het antwoord: meteen op het scherm en op schijf', () async {
      final vanPc = ReleaseArt(front: _b(1), back: _b(2), disc: _b(3), bron: 'rel:42');
      final gevraagd = <String>[];
      DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async {
        gevraagd.add('$artist|$album');
        return (art: vanPc, klaar: true);
      };
      final tussen = <ReleaseArt>[];
      // Een aangewezen voorkant (rol) houdt de digitale zoektocht en dus het net buiten deze toets.
      const rollen = {'front': 'https://voorbeeld.invalid/voor.jpg'};
      final dienst = DiscogsService(AppSettings());
      final art = await _metRol(
          () => dienst.releaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen, tussenstand: tussen.add));
      expect(gevraagd, ['Ed Sheeran|Azizam']);
      expect(art?.disc, vanPc.disc);
      expect(art?.back, vanPc.back);
      expect(tussen, isNotEmpty, reason: 'de cd staat er meteen, ook als de rest nog loopt');
      // En de volgende keer van schijf, zonder de pc: na een koude start meteen.
      DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async => fail('niet nog eens vragen');
      final opnieuw = await dienst.cachedReleaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen);
      expect(opnieuw?.disc, vanPc.disc);
      expect(await dienst.hasReleaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen), isTrue);
    });

    test('op mobiele data in gsm-formaat, nooit af en zonder keten; op wifi daarna op volle resolutie', () async {
      // Saber, 02-11-2026: elk album haalde ~1,1 MB van de pc over mobiele data. Gekozen: "Kleiner op mobiele data".
      final klein = ReleaseArt(front: _b(1, 50), back: _b(2, 50), disc: _b(3, 50));
      final vol = ReleaseArt(front: _b(1), back: _b(2), disc: _b(3));
      final gevraagd = <bool>[];
      var mobiel = true;
      DiscogsArtwork.zuinig = () => mobiel;
      DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async {
        gevraagd.add(klein);
        return (art: klein ? ReleaseArt(front: _b(1, 50), back: _b(2, 50), disc: _b(3, 50)) : vol, klaar: true);
      };
      const rollen = {'front': 'https://voorbeeld.invalid/voor.jpg'};
      final dienst = DiscogsService(AppSettings());
      final eerst = await _metRol(() => dienst.releaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen));
      expect(gevraagd, [true]);
      expect(eerst?.disc, klein.disc);
      expect(await dienst.hasReleaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen), isFalse,
          reason: 'klein is nooit af: op wifi komen ze op volle resolutie');
      // Nog op mobiele data: van schijf, zonder de pc en zonder de keten.
      final weer = await _metRol(() => dienst.releaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen));
      expect(gevraagd, [true], reason: 'het gsm-formaat ligt er al');
      expect(weer?.disc, klein.disc);
      // Op wifi: de volle scans, en dan is het af.
      mobiel = false;
      final opWifi = await _metRol(() => dienst.releaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen));
      expect(gevraagd, [true, false]);
      expect(opWifi?.disc, vol.disc);
      expect(await dienst.hasReleaseArt('Ed Sheeran', 'Azizam', expectedTracks: 1, roles: rollen), isTrue);
    });

    test('op mobiele data en de pc geeft niets (time-out): geen keten over je databundel (controle 06-12-2026)', () async {
      DiscogsArtwork.zuinig = () => true;
      DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async => throw TimeoutException('pc');
      final naarBuiten = <String>[];
      final dienst = DiscogsService(AppSettings());
      final art = await http.runWithClient(
          // Een zelf aangewezen voorkant: dan zoekt releaseArt de digitale hoes niet apart (Deezer/TADB, "digitaal wint
          // altijd" — ook op mobiele data, en klein). Wat er dan nog naar buiten gaat, is de keten.
          () => dienst.releaseArt('Ed Sheeran', 'Azizam',
              expectedTracks: 1, roles: const {'front': 'https://voorbeeld.invalid/voor.jpg'}),
          () => MockClient((req) async {
                naarBuiten.add(req.url.host);
                return http.Response('', 404);
              }));
      expect(naarBuiten, isEmpty, reason: 'TADB, CAA en Discogs wachten op wifi');
      expect(art, isNull, reason: 'er lag nog niets');
    });
  });

  group('aangesloten', () {
    test('het toestel zet de haak, de pc heeft het eindpunt, en de pc gooit de scans niet meer weg', () {
      String lees(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
      final main = lees('lib/main.dart');
      expect(main, contains('DiscogsArtwork.vanDePc = (artist, album, {bool klein = false, String? plaat}) async {'));
      // Sinds 20-11-2026 buiten de UI-draad ontleed (kunstUitBytes): op de Shield haperde het beeld op 7,7 MB JSON.
      expect(main, contains('      final body = await c.releaseArtBytes(id, klein: klein);\n      return body == null ? null : compute(kunstUitBytes, body);'));
      expect(main, contains('    DiscogsArtwork.zuinig = () => netStore.net == Netsoort.mobiel;\n'));
      final server = lees('lib/lan/server.dart');
      expect(server, contains("case '/api/releaseart':\n        return _releaseArt(req);"));
      expect(server, contains("    '/api/releaseart',\n"), reason: 'ook van buitenaf: het zijn alleen plaatjes');
      final eindpunt = server.substring(server.indexOf('  Future<void> _releaseArt(HttpRequest req) async {'));
      final lijf = eindpunt.substring(0, eindpunt.indexOf('\n  }\n'));
      expect('verkleindeHoes'.allMatches(lijf), hasLength(1),
          reason: 'op volle resolutie (Saber: "worden die nooit op volle resolutie getoond dan ???")');
      expect(lijf, contains("    if (req.uri.queryParameters['klein'] == '1') {\n"),
          reason: 'alleen verkleind als het toestel op mobiele data zit');
      expect(server, contains('return _json(req.response, kunstNaarJson(art, klaar: klaar));'));
      final discogs = lees('lib/discogs.dart');
      expect(discogs, contains('_vanPcOfVers(artist, album, expectedTracks, pinned, pinnedMbid, roles, dir, trace, freeOnly, meld, plaat)'));
      final snoei = lees('lib/cache_snoei.dart');
      expect(snoei, contains("'releaseart': 3 * 1024 * 1024 * 1024,"));
    });
  });
}
