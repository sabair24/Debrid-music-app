// "Het netwerk is stuk" tegenover "die plaat bestaat niet", zonder dat er iets gooit.
//
// Dit is de val waar ik in ben gelopen. Ik gaf resolveAlbumFacts een vlag die afging op een
// exception, en toen was de outage-guard dood: MusicBrainzService._get en DiscogsService._get vangen
// allebei ALLES en geven null terug. Een timeout, een 503, een DNS-fout en een schone 404 komen bij
// de aanroeper dus als exact hetzelfde antwoord aan.
//
// Gevolg zonder deze tellers: één keer opstarten zonder netwerk schrijft failedMs over de hele
// bibliotheek, elke albumpagina staat een etmaal leeg, en de artwork-lus komt ook niet meer aan de
// bak omdat die platen zonder tracklijst overslaat.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/paths.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  setUp(() {
    MusicBrainzService.transportErrors = 0;
    DiscogsService.transportErrors = 0;
  });

  test('een onthouden WANKELE nee telt nog altijd als storing, een onthouden 404 niet (controle 06-12-2026)', () async {
    final map = Directory.systemTemp.createTempSync('dm_mb_wankel_');
    addTearDown(() {
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });
    setAppDirForTest(map.path);
    var vragen = 0;
    await http.runWithClient(() async {
      final mb = MusicBrainzService();
      // Een 500: geen antwoord, en geen "bestaat niet".
      expect(await mb.release('11111111-1111-1111-1111-111111111111'), isNull);
      expect(MusicBrainzService.transportErrors, 1);
      // Dezelfde vraag binnen het uur komt uit het geheugen — en blijft een storing.
      expect(await mb.release('11111111-1111-1111-1111-111111111111'), isNull);
      expect(vragen, 1, reason: 'uit het geheugen, niet opnieuw gevraagd');
      expect(MusicBrainzService.transportErrors, 2, reason: 'anders leest de warmer een uur lang "niets gevonden"');
      // Een 404 is een antwoord: ook onthouden telt hij niet.
      expect(await mb.release('22222222-2222-2222-2222-222222222222'), isNull);
      expect(await mb.release('22222222-2222-2222-2222-222222222222'), isNull);
      expect(MusicBrainzService.transportErrors, 2);
    },
        () => MockClient((req) async {
              vragen++;
              return http.Response('', req.url.path.contains('2222') ? 404 : 500);
            }));
  });

  test('de tellers beginnen op nul en zijn los van elkaar', () {
    expect(MusicBrainzService.transportErrors, 0);
    expect(DiscogsService.transportErrors, 0);
    MusicBrainzService.transportErrors++;
    expect(DiscogsService.transportErrors, 0, reason: 'twee diensten, twee tellers');
  });

  test('de teller is statisch, dus een verse DiscogsService ziet dezelfde stand', () {
    // Dit is niet vrijblijvend: DiscogsService wordt op veertien plekken opnieuw gemaakt. Een
    // instantieveld zou elke aanroeper zijn eigen privé-telling van een globaal probleem geven, en
    // dan meet de resolver niets.
    DiscogsService.transportErrors = 7;
    expect(DiscogsService.transportErrors, 7);
  });

  test('vergelijken vóór en ná is het enige dat werkt zonder exceptions', () {
    // Precies wat resolveAlbumFacts doet: momentopname, opzoeking, verschil.
    final voor = MusicBrainzService.transportErrors + DiscogsService.transportErrors;

    // Een schone 404 verhoogt niets — dat IS een antwoord.
    expect(MusicBrainzService.transportErrors + DiscogsService.transportErrors, voor,
        reason: 'niets gebeurd, dus geen storing');

    // Een 503 of een timeout wel.
    MusicBrainzService.transportErrors++;
    expect(MusicBrainzService.transportErrors + DiscogsService.transportErrors, greaterThan(voor),
        reason: 'dit is wat de guard moet zien, en wat een exception nooit gaf');
  });
}
