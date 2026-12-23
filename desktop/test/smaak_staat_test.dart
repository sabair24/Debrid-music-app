/// Wat je zelf koos en wat je bijstuurde, in de gedeelde staat (Saber, 23-12-2026).
library;

import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/organize.dart' show artistKey;
import 'package:debridmusic/smaak.dart';
import 'package:debridmusic/speelstanden.dart';

void main() {
  late Directory map;
  late LanStateStore w;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_smaakstaat_');
    w = LanStateStore(File('${map.path}/state.json'));
  });
  tearDown(() async {
    await w.dispose();
    map.deleteSync(recursive: true);
  });

  int n(String wie) => (w.zelfGekozen[artistKey(wie)]?['n'] as int?) ?? 0;

  group('zelf gekozen', () {
    test('telt per artiest; dezelfde keuze van twee toestellen is er één', () {
      const t = 1700000000000;
      w.applyOps([{'type': 'zelf', 'artiest': 'Janet Jackson', 'at': t}], deviceId: 'gsm');
      w.applyOps([{'type': 'zelf', 'artiest': 'Janet Jackson', 'at': t + 900}], deviceId: 'tv');
      expect(n('Janet Jackson'), 1);
      w.applyOps([{'type': 'zelf', 'artiest': 'JANET JACKSON', 'at': t + 60000}]);
      expect(n('Janet Jackson'), 2);
      w.applyOps([{'type': 'zelf', 'artiest': '  '}]);
      expect(w.zelfGekozen, hasLength(1));
    });

    test('OVERSLAAN IS GEEN MIN: het raakt je smaak niet', () {
      w.applyOps([{'type': 'zelf', 'artiest': 'Janet Jackson', 'at': 1}]);
      w.applyOps([for (var i = 0; i < 20; i++) {'type': 'skipped', 'trackId': 'x$i'}]);
      expect(n('Janet Jackson'), 1);
      expect(w.smaakSturing, isEmpty);
    });

    test('de speler meldt een aangetikt nummer, niet "speel alles" van een gemengde lijst', () async {
      final s = Speelstanden()..winkel = w;
      await s.zelfGekozen(['A', 'B'], 0);
      expect(w.zelfGekozen, isEmpty);
      await s.zelfGekozen(['A', 'Sade feat. X'], 1);
      expect(n('Sade'), 1);
    });
  });

  group('bijsturen', () {
    test('zonder pc zegt het scherm dat het niet gelukt is, en met een pc die weigert ook', () async {
      final s = Speelstanden();
      expect(await s.zetSmaak('artiest', 'Khaled', Sturing.niet), isFalse);
      s.duwOps = (_) async => throw Exception('pc weg');
      expect(await s.zetSmaak('artiest', 'Khaled', Sturing.niet), isFalse);
      final gestuurd = <Map<String, dynamic>>[];
      s.duwOps = (ops) async => gestuurd.addAll(ops);
      expect(await s.zetSmaak('artiest', 'Khaled', Sturing.niet), isTrue);
      expect(gestuurd.single, containsPair('v', 'niet'));
    });

    test('de laatste wint: een late wijziging van een toestel dat offline was zet niets terug', () {
      w.applyOps([{'type': 'smaak', 'soort': 'artiest', 'naam': 'Khaled', 'v': 'niet', 'at': 200}]);
      w.applyOps([{'type': 'smaak', 'soort': 'artiest', 'naam': 'khaled', 'v': 'meer', 'at': 100}]);
      expect(w.smaakSturing['artiest:${artistKey('Khaled')}']!['v'], 'niet');
      w.applyOps([{'type': 'smaak', 'soort': 'artiest', 'naam': 'Khaled', 'v': '', 'at': 300}]);
      w.applyOps([{'type': 'smaak', 'soort': 'artiest', 'naam': 'Khaled', 'v': 'niet', 'at': 250}]);
      expect(w.smaakSturing['artiest:${artistKey('Khaled')}']!['v'], '', reason: 'gewoon blijft gewoon');
    });

    test('een hoek apart van een artiest; onzin wordt niet bewaard', () {
      w.applyOps([
        {'type': 'smaak', 'soort': 'hoek', 'naam': 'Frans', 'v': 'meer'},
        {'type': 'smaak', 'soort': 'iets', 'naam': 'X', 'v': 'meer'},
        {'type': 'smaak', 'soort': 'hoek', 'naam': '', 'v': 'meer'},
      ]);
      expect(w.smaakSturing.keys, ['hoek:Frans']);
      w.applyOps([{'type': 'smaak', 'soort': 'hoek', 'naam': 'Frans', 'v': 'kapot', 'at': 9999999999999}]);
      expect(w.smaakSturing['hoek:Frans']!['v'], '');
    });
  });

  test('op schijf en terug, en niet mee in wat elk toestel bij elke wijziging krijgt', () async {
    final nu = DateTime.now().millisecondsSinceEpoch;
    w.applyOps([
      {'type': 'zelf', 'artiest': 'Sade', 'at': nu},
      {'type': 'smaak', 'soort': 'hoek', 'naam': 'Frans', 'v': 'meer', 'at': nu},
      {'type': 'smaak', 'soort': 'hoek', 'naam': 'rock', 'v': '', 'at': 5},
    ]);
    await w.save();
    final terug = LanStateStore(w.file);
    await terug.load();
    expect(terug.zelfGekozen[artistKey('Sade')], {'n': 1, 'at': nu, 'naam': 'Sade'});
    expect(terug.smaakSturing['hoek:Frans']!['v'], 'meer');
    expect(terug.smaakSturing.containsKey('hoek:rock'), isFalse, reason: 'lang geleden weer gewoon gezet: weg');
    expect(w.snapshot().keys, isNot(anyElement(isIn(['zelfGekozen', 'smaakSturing']))));
    await terug.dispose();
  });

  test('een keuze wordt bewaard zonder dat er iets anders verandert', () {
    fakeAsync((fa) {
      final f = File('${map.path}/los.json');
      final los = LanStateStore(f);
      final rev = los.rev;
      los.applyOps([{'type': 'zelf', 'artiest': 'Sade'}]);
      expect(los.rev, rev, reason: 'geen toestel hoeft hiervoor alles opnieuw te halen');
      expect(fa.pendingTimers, isNotEmpty, reason: 'het bewaren staat klaar');
      fa.flushTimers();
    });
  });
}
