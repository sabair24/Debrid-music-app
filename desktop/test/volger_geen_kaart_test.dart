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

  // Saber, 25-12-2026, met een foto van de tv (Sacrifice, op pauze) naast de zones op de gsm ("Speelt niets"): "Hij
  // zegt niets op tv maar er is wel degelijk iets op tv". De keuze: "Staat klaar: …". Maar niet drie keer hetzelfde
  // nummer (12-12-2026, hierboven): staat het al op de kaart van wie speelt, dan blijft het bij "Speelt niets".
  group('staat klaar', () {
    int nu() => DateTime.now().millisecondsSinceEpoch;
    ({String id, String titel, String artiest})? klaar(String id) => klaarOp(zone(id), reg.lijst(), nuMs: nu());

    void tvVolgtGsm(String opDeTv, {required String opDeGsm, bool speelt = true, int plek = 60000}) {
      reg.stroomOpen('tv-1', naam: 'Tv in woonkamer', soort: ZoneSoort.tv);
      reg.stroomOpen('gsm-1', naam: 'Saber ultra 26', soort: ZoneSoort.gsm);
      final gsm = {...melding(opDeGsm, playing: speelt), 'positionMs': plek};
      staat.applyOps([gsm], deviceId: 'gsm-1', deviceName: 'Gsm');
      staat.applyOps([melding(opDeTv, volgt: 'gsm-1', alleenZone: true)], deviceId: 'tv-1', deviceName: 'Tv');
    }

    test('DE KERN: de tv heeft een ander nummer op pauze dan er elders speelt — dat zegt haar kaart', () {
      tvVolgtGsm('sacrifice', opDeGsm: 'elle');
      expect(zone('dev:tv-1').speeltIets, isFalse, reason: 'ze speelt nog altijd niets: geen hoes, geen knoppen');
      expect(klaar('dev:tv-1'), (id: 'sacrifice', titel: 'Titel sacrifice', artiest: 'Artiest'));
      expect(klaar('dev:gsm-1'), isNull, reason: 'wie speelt, staat niet klaar');
    });

    test('hetzelfde nummer als er elders speelt: niet nog eens', () {
      tvVolgtGsm('whole', opDeGsm: 'whole');
      expect(klaar('dev:tv-1'), isNull);
    });

    test('elders begint net een nieuw nummer: de volger krijgt even om bij te komen', () {
      tvVolgtGsm('vorige', opDeGsm: 'nieuw', plek: 2000);
      expect(klaar('dev:tv-1'), isNull, reason: 'anders flitst bij elk nummer het vorige voorbij');
    });

    test('na "Stop" op de gsm staat het nummer op de tv nog klaar, ook als het hetzelfde is', () {
      tvVolgtGsm('whole', opDeGsm: 'whole', speelt: false);
      reg.gestopt('dev:gsm-1');
      expect(klaar('dev:tv-1')?.id, 'whole');
    });

    test('verplaatst naar een speaker (de tv volgt dan niemand): wat er op de tv bleef staan', () {
      reg.stroomOpen('tv-1', naam: 'Tv in woonkamer', soort: ZoneSoort.tv);
      staat.applyOps([melding('sacrifice')], deviceId: 'tv-1', deviceName: 'Tv');
      expect(klaar('dev:tv-1'), isNull, reason: 'net gepauzeerd: haar kaart toont het nummer zelf al');
      reg.verplaatst('dev:tv-1', 'Kantoor');
      expect(klaar('dev:tv-1')?.id, 'sacrifice');
    });

    test('niet bij een toestel dat weg is, dat slaapt, of bij een speaker', () {
      ZoneStaat z({String id = 'dev:x', bool online = true, bool slaapt = false}) => ZoneStaat(
          id: id, soort: ZoneSoort.tv, naam: 'X', online: online, slaapt: slaapt, klaarId: 'a', klaarTitel: 'A');
      expect(klaarOp(z(), const [], nuMs: 1)?.titel, 'A');
      expect(klaarOp(z(online: false), const [], nuMs: 1), isNull);
      expect(klaarOp(z(slaapt: true), const [], nuMs: 1), isNull);
      expect(klaarOp(z(id: 'spk:x'), const [], nuMs: 1), isNull);
    });

    test('het reist mee naar de andere toestellen, en verandert het, dan verandert de zone', () {
      tvVolgtGsm('sacrifice', opDeGsm: 'elle');
      final z = zone('dev:tv-1');
      final daar = ZoneStaat.fromJson(z.toJson());
      expect((daar.klaarId, daar.klaarTitel, daar.klaarArtiest, daar.klaarVan),
          ('sacrifice', 'Titel sacrifice', 'Artiest', 'dev:gsm-1'));
      expect(daar, z);
      expect(ZoneStaat.fromJson({...z.toJson(), 'klaarId': 'ander'}) == z, isFalse,
          reason: 'anders blijft de kaart oud');
      expect(zone('dev:gsm-1').toJson().containsKey('klaarId'), isFalse);
    });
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
