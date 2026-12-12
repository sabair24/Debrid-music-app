/// De pc onthoudt de laatste melding van elk toestel ook over een herstart heen (Saber, 12-12-2026: "de app op de gsm
/// moet open staan voor ik kan overnemen op de Mac").
///
/// Gemeten op de gsm (zijn verbinding.log, 12-12-2026, op wifi): gepauzeerd op de achtergrond sluit Android het internet
/// van de app af ("geenInternet"). Hij meldt dan niets meer, ook niet na een herstart van de pc — en die stond tot nu
/// toe alleen in het geheugen. Na elke update van de pc was de gsm weg uit de zonelijst, of stond hij er zonder nummer:
/// geen "Hierheen". Nu staat de laatste melding op schijf (`toestellen.json`), het laatste etmaal.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/zones.dart';

void main() {
  late Directory map;

  setUp(() => map = Directory.systemTemp.createTempSync('dm_toestel_onthouden_'));
  tearDown(() => map.deleteSync(recursive: true));

  LanStateStore winkel() => LanStateStore(File('${map.path}${Platform.pathSeparator}state.json'));

  Map<String, dynamic> melding(String trackId, {required bool playing, List<String>? rij, int index = 0}) => {
        'type': 'progress',
        'trackId': trackId,
        'positionMs': 61000,
        'queue': rij ?? [trackId],
        'index': index,
        'playing': playing,
        'shuffle': true,
        'repeat': 'all',
        'at': DateTime.now().millisecondsSinceEpoch,
      };

  test('DE KERN: de gsm pauzeerde, de pc herstart — de gsm staat er nog, met zijn nummer, en "Hierheen" kan', () async {
    final voor = winkel();
    voor.applyOps([melding('b', playing: false, rij: ['a', 'b', 'c'], index: 1)],
        deviceId: 'gsm-1', deviceName: 'Saber ultra 26');
    expect(voor.toestellenStraks, isTrue, reason: 'elke melding zet het bewaren klaar');
    await voor.dispose();

    final na = winkel();
    await na.load();
    final p = na.perToestel['gsm-1'];
    expect(p, isNotNull);
    expect(p!.trackId, 'b');
    expect(p.queue, ['a', 'b', 'c']);
    expect(p.index, 1);
    expect(p.positionMs, 61000);
    expect(p.shuffle, isTrue);
    expect(p.repeat, 'all');
    expect(p.deviceName, 'Saber ultra 26');

    // Wat een ander toestel van de pc krijgt: de gsm, weg maar met zijn nummer — dus met "Hierheen" (`elders`).
    final reg = ZoneRegister(
      state: na,
      pcId: 'pc-THUIS',
      pcNaam: 'Pc',
      nummer: (id) => (titel: 'Titel $id', artiest: 'Artiest', album: 'Album', duurMs: 200000),
    );
    final z = reg.lijst().firstWhere((x) => x.id == 'dev:gsm-1');
    expect(z.online, isFalse, reason: 'Android sloot zijn internet af');
    expect(z.speeltIets, isTrue);
    expect(z.trackId, 'b');
    expect(reg.standVan('dev:gsm-1')?.queue, ['a', 'b', 'c'], reason: 'wat de Mac ophaalt om over te nemen');
    await reg.dispose();
    await na.dispose();
  });

  test('wat speelde, komt gepauzeerd terug: een toestel dat echt nog speelt, meldt zich binnen vijf seconden zelf', () async {
    final voor = winkel();
    voor.applyOps([melding('x', playing: true)], deviceId: 'ipad-1', deviceName: 'iPad');
    await voor.dispose();
    final na = winkel();
    await na.load();
    expect(na.perToestel['ipad-1']?.trackId, 'x');
    expect(na.perToestel['ipad-1']?.playing, isFalse);
    // Een nieuwe melding van het toestel zelf wint.
    na.applyOps([melding('y', playing: true)], deviceId: 'ipad-1', deviceName: 'iPad');
    expect(na.perToestel['ipad-1']?.trackId, 'y');
    expect(na.perToestel['ipad-1']?.playing, isTrue);
    await na.dispose();
  });

  test('een toestel dat om de paar seconden meldt, komt toch binnen tien seconden op schijf (12-12-2026)', () {
    // Elke melding zette de wachttijd opnieuw op tien seconden: een spelende tv (melding om de vijf seconden) kwam er
    // nooit op. Nu begint de wachttijd bij de eerste melding, en de volgende schuiven hem niet op.
    fakeAsync((fa) {
      final w = winkel();
      for (var s = 0; s < 9; s += 3) {
        w.applyOps([melding('b', playing: true)], deviceId: 'tv-1', deviceName: 'Tv');
        fa.elapse(const Duration(seconds: 3));
      }
      expect(w.toestellenStraks, isTrue, reason: 'na 9 s nog niet');
      w.applyOps([melding('b', playing: true)], deviceId: 'tv-1', deviceName: 'Tv');
      fa.elapse(const Duration(seconds: 1));
      expect(w.toestellenStraks, isFalse, reason: 'na 10 s weggeschreven, ook al bleef de tv melden');
    });
  });

  test('ouder dan een etmaal komt niet terug, en een kapot bestand houdt het opstarten niet tegen', () async {
    final nu = DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic> oud(String t, int geleden) =>
        PlaybackProgress(trackId: t, positionMs: 0, queue: [t], index: 0, playing: false, updatedAt: nu - geleden)
            .toJson();
    File('${map.path}${Platform.pathSeparator}toestellen.json').writeAsStringSync(jsonEncode({
      'gsm-1': oud('a', const Duration(hours: 23).inMilliseconds),
      'ipad-1': oud('b', const Duration(hours: 25).inMilliseconds),
    }));
    final na = winkel();
    await na.load();
    expect(na.perToestel.keys, ['gsm-1']);
    expect(kToestelOnthouden, const Duration(hours: 24));
    expect(kToestelOnthouden, kZoneTotEenDag, reason: 'zo lang als de zonelijst een toestel toont dat weg is');
    await na.dispose();

    File('${map.path}${Platform.pathSeparator}toestellen.json').writeAsStringSync('{"gsm-1": {"trackId": ');
    final kapot = winkel();
    await kapot.load();
    expect(kapot.perToestel, isEmpty);
    await kapot.dispose();
  });
}
