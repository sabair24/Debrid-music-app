/// Shuffle gaat mee naar een speaker en terug.
///
/// 12-12-2026, de proefreeks over de zones: de tv speelde geschud ("shuf"), de muziek ging naar de KEF, de Sonos Move,
/// en terug naar de tv — en daar stond shuffle uit. De rij was nog geschud (dezelfde volgorde), maar de knop stond uit,
/// en wie hem dan aanzette, schudde opnieuw. Een overdracht naar een speaker gaf `geschud` niet mee, en de stand van een
/// speaker zei altijd `shuffle: false`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/zones.dart';

void main() {
  test('DE KERN: de stand van een geschudde speaker zegt shuffle aan; een gewone niet', () {
    const s = (
      id: 'uuid:move',
      naam: 'Sonos Move',
      trackId: 'x',
      index: 54,
      lengte: 2056,
      speelt: true,
      positieMs: 10000,
      duurMs: 200000,
      opMs: 1000,
      volume: 10,
      radio: '',
    );
    expect(speakerAlsStand(s, ['x'], nuMs: 1000, geschud: true)['shuffle'], isTrue);
    expect(speakerAlsStand(s, ['x'], nuMs: 1000)['shuffle'], isFalse);
  });

  test('de overdracht geeft het door: naar een speaker (twee wegen) en van een speaker', () {
    final srv = File('lib/lan/server.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(
        "await cast.play(speaker, ids, plek, alsZone: true, vanafMs: positie, geschud: bron['shuffle'] == true);"
            .allMatches(srv),
        hasLength(2),
        reason: 'de overdracht naar een speaker, en een toestel dat samen met een Sonos gaat spelen');
    expect(srv, contains('bron = speakerAlsStand(stand, rij.rij, nuMs: zones.nu, geschud: cast.isGeschud(id));'));
    final cast = File('lib/lan/cast_manager.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(cast, contains('  bool isGeschud(String id) => _sessies[id]?.geschud ?? false;\n'));
    expect(cast, contains('    session.geschud = geschud;\n'));
  });
}
