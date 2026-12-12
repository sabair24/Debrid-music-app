/// Na een herstart meldt een toestel één keer dat het stil staat.
///
/// 12-12-2026, bij het bijwerken van de Shield: de app werd vervangen en weer gestart, en de zonelijst bleef twee
/// minuten "Tv in woonkamer · Speelt · 5:16 / 3:44" tonen — voorbij het einde van het nummer, terwijl er niets klonk.
/// Een herstarte app zet alleen zijn oude stand terug (gepauzeerd, [Player.resumedPaused]) en meldde dan niets, dus de
/// pc hield zijn laatste "speelt" van vóór de herstart vast. Nu meldt hij die stand één keer, alleen voor de zonelijst.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/zones.dart';

void main() {
  test('DE KERN: de pc hoort "stil" na de herstart — de kaart speelt niet meer, "waar je gebleven bent" blijft', () async {
    final map = Directory.systemTemp.createTempSync('dm_herstart_stil_');
    final staat = LanStateStore(File('${map.path}/state.json'));
    final reg = ZoneRegister(
      state: staat,
      pcId: 'pc-THUIS',
      pcNaam: 'Pc',
      nummer: (id) => (titel: 'Titel $id', artiest: 'Artiest', album: 'Album', duurMs: 224000),
    );
    addTearDown(() async {
      await reg.dispose();
      await staat.dispose();
      map.deleteSync(recursive: true);
    });
    Map<String, dynamic> melding({required bool playing, required int positionMs, bool alleenZone = false}) => {
          'type': 'progress',
          'trackId': 'mj',
          'positionMs': positionMs,
          'queue': ['mj', 'volgende'],
          'index': 0,
          'playing': playing,
          'at': DateTime.now().millisecondsSinceEpoch,
          if (alleenZone) 'alleenZone': true,
        };

    reg.stroomOpen('tv-1', naam: 'Tv in woonkamer', soort: ZoneSoort.tv);
    staat.applyOps([melding(playing: true, positionMs: 142000)], deviceId: 'tv-1', deviceName: 'Tv in woonkamer');
    ZoneStaat tv() => reg.lijst().firstWhere((z) => z.id == 'dev:tv-1');
    expect(tv().playing, isTrue);
    final waar = staat.progress.positionMs;

    // De app herstart (bijwerken), opent zijn lijn weer, en meldt zijn teruggezette stand: gepauzeerd, alleen zone.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    staat.applyOps([melding(playing: false, positionMs: 142000, alleenZone: true)],
        deviceId: 'tv-1', deviceName: 'Tv in woonkamer');
    expect(tv().playing, isFalse, reason: 'niet meer "Speelt" voorbij het einde van het nummer');
    expect(tv().trackId, 'mj', reason: 'wel nog het nummer dat klaarstaat');
    expect(staat.progress.positionMs, waar, reason: 'alleenZone: "waar je gebleven bent" verandert niet');
  });

  test('de app meldt de teruggezette stand één keer, zodra de pc er is', () {
    final m = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(m, contains('        final alleenStil = player.resumedPaused;\n'
        '        if (c == null || (alleenStil && stilGemeld)) return;\n'));
    expect(m, contains('        if (alleenStil) stilGemeld = true;\n'
        '        final m = alleenStil ? (overname: null, alleenZone: true) : verder.meldNu(speelt: playing, inGroep: samenVolger.volgt);\n'));
    expect(m, contains('        if (!stilGemeld && player.resumedPaused && session.ready) player.meldStandNu();\n'));
    expect(m, contains('      player.addListener(meldStilNaHerstart);\n      session.addListener(meldStilNaHerstart);\n'));
    // De pc zelf blijft zwijgen over een teruggezette stand (zijn eigen zone kent hij).
    expect(m, contains('      if (player.resumedPaused) return;\n'));
  });
}
