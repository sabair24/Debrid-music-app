// Speaker & Room DSP: bas/treble/loudness op een ECHTE Sonos (Saber, 07-12-2026: "Ja, en zet terug"). Lezen, één stap
// zetten, teruglezen, en de oude stand terugzetten. Draait alleen met SONOS_LIVE=1: het raakt echte speakers.
import 'dart:io';

import 'package:debridmusic/lan/upnp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lezen, één stap zetten, teruglezen, terugzetten — op elke Sonos', () async {
    if (Platform.environment['SONOS_LIVE'] != '1') {
      markTestSkipped('alleen met SONOS_LIVE=1');
      return;
    }
    final upnp = UpnpControlPoint();
    final sonossen = (await upnp.discover(timeout: const Duration(seconds: 4))).where((r) => r.isSonos).toList();
    expect(sonossen, isNotEmpty, reason: 'geen Sonos gevonden');
    for (final r in sonossen) {
      final was = await upnp.sonosKlank(r);
      expect(was, isNotNull, reason: '${r.name} antwoordt niet');
      final proef = (bas: was!.bas >= 10 ? was.bas - 1 : was.bas + 1, treble: was.treble <= -10 ? was.treble + 1 : was.treble - 1);
      try {
        await upnp.zetSonosKlank(r, bas: proef.bas, treble: proef.treble);
        final gezet = await upnp.sonosKlank(r);
        // ignore: avoid_print
        print('${r.name}: was bas ${was.bas} treble ${was.treble} loudness ${was.loudness} → '
            'gezet bas ${gezet?.bas} treble ${gezet?.treble}');
        expect(gezet?.bas, proef.bas, reason: r.name);
        expect(gezet?.treble, proef.treble, reason: r.name);
      } finally {
        await upnp.zetSonosKlank(r, bas: was.bas, treble: was.treble, loudness: was.loudness);
      }
      final terug = await upnp.sonosKlank(r);
      // ignore: avoid_print
      print('${r.name}: terug bas ${terug?.bas} treble ${terug?.treble} loudness ${terug?.loudness}');
      expect(terug, was, reason: '${r.name} staat weer zoals hij was');
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
