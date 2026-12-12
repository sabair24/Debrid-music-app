/// Een toestel dat een ander volgt, krijgt geen eigen kaart met hetzelfde nummer.
///
/// Saber, 12-12-2026, met een schermafdruk van de zones op de Mac: de Mac, de pc en de tv allemaal met "Whole Again",
/// de Mac en de pc "Gepauzeerd · 0:00 · 1 min geleden" — *"ik zie ze nog 3 maal ??? of is dit omdat ze alledrie actief
/// zijn ??"*. Alleen de tv speelde. De Mac en de pc volgden haar (verder_luisteren.dart, "na een overname volgen") en
/// meldden die gevolgde stand als hun eigen: bij elk nieuw nummer van de tv opnieuw, dus altijd "net gepauzeerd", en dat
/// telt tien minuten als spelend (hoes, knoppen, bovenaan). Nu zegt hun melding `volgt`, en is hun kaart "Speelt niets".
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/zones.dart';

void main() {
  late Directory map;
  late LanStateStore staat;
  late ZoneRegister reg;

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_volger_kaart_');
    staat = LanStateStore(File('${map.path}/state.json'));
    reg = ZoneRegister(
      state: staat,
      pcId: 'pc-THUIS',
      pcNaam: 'Pc',
      nummer: (id) => (titel: 'Titel $id', artiest: 'Artiest', album: 'Album', duurMs: 200000),
    );
  });

  tearDown(() async {
    await reg.dispose();
    await staat.dispose();
    map.deleteSync(recursive: true);
  });

  Map<String, dynamic> melding(String trackId, {bool playing = false, String volgt = '', bool alleenZone = false}) => {
        'type': 'progress',
        'trackId': trackId,
        'positionMs': 0,
        'queue': [trackId],
        'index': 0,
        'playing': playing,
        'at': DateTime.now().millisecondsSinceEpoch,
        if (alleenZone) 'alleenZone': true,
        if (volgt.isNotEmpty) 'volgt': volgt,
      };

  ZoneStaat zone(String id) => reg.lijst().firstWhere((z) => z.id == id);

  test('DE KERN: de tv speelt, de Mac en de pc volgen — één kaart met het nummer, twee met "Speelt niets"', () {
    reg.stroomOpen('tv-1', naam: 'Tv in woonkamer', soort: ZoneSoort.tv);
    reg.stroomOpen('mac-1', naam: 'macbookprosaber.local', soort: ZoneSoort.pc);
    staat.applyOps([melding('whole', playing: true)], deviceId: 'tv-1', deviceName: 'Tv in woonkamer');
    staat.applyOps([melding('whole', volgt: 'tv-1', alleenZone: true)], deviceId: 'mac-1', deviceName: 'Mac');
    staat.applyOps([melding('whole', volgt: 'tv-1', alleenZone: true)], deviceId: 'pc-THUIS', deviceName: 'Pc');

    expect(zone('dev:tv-1').trackId, 'whole');
    expect(zone('dev:tv-1').playing, isTrue);
    for (final id in ['dev:mac-1', 'dev:pc-THUIS']) {
      final z = zone(id);
      expect(z.speeltIets, isFalse, reason: '$id volgt de tv en speelt zelf niets');
      expect(speeltNu(z, nuMs: DateTime.now().millisecondsSinceEpoch), isFalse, reason: id);
    }
    // Gaat de Mac zelf spelen (overnemen), dan is het weer zijn eigen muziek.
    staat.applyOps([melding('whole', playing: true)], deviceId: 'mac-1', deviceName: 'Mac');
    expect(zone('dev:mac-1').trackId, 'whole');
    expect(zone('dev:mac-1').playing, isTrue);
  });

  test('een volger die toch hoorbaar speelt, krijgt wel zijn kaart (12-12-2026, de tv)', () {
    reg.stroomOpen('tv-1', naam: 'Tv in woonkamer', soort: ZoneSoort.tv);
    staat.applyOps([melding('whole', playing: true, volgt: 'pc-THUIS', alleenZone: true)],
        deviceId: 'tv-1', deviceName: 'Tv in woonkamer');
    expect(zone('dev:tv-1').trackId, 'whole');
    expect(zone('dev:tv-1').playing, isTrue, reason: 'wat klinkt, mag niet onzichtbaar zijn');
  });

  test('"volgt" gaat mee in de stand, ook over een herstart van de pc', () {
    final p = PlaybackProgress(trackId: 'a', volgt: 'tv-1');
    expect(PlaybackProgress.fromJson(p.toJson()).volgt, 'tv-1');
    expect(PlaybackProgress(trackId: 'a').toJson().containsKey('volgt'), isFalse, reason: 'een gewone melding zegt niets');
  });

  test('beide toestellen melden het: de pc (reportProgress) en een gekoppeld toestel (ops)', () {
    final hoofd = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(hoofd, contains("          volgt: m.alleenZone ? verder.volgt ?? '' : '');\n"));
    expect(hoofd, contains("              if (m.alleenZone && verder.volgt != null) 'volgt': verder.volgt,\n"));
    final delen = File('lib/lan/sharing.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(delen, contains("      if (volgt.isNotEmpty) 'volgt': volgt,\n"));
    expect(delen, contains('        volgt: volgt);\n'));
  });
}
