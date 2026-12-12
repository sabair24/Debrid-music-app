/// Eerst alles één keer, en overslaan duwt verder weg (Saber, 11-12-2026).
///
/// *"Doet jij echt de shuffle? Herhaalt hij niet te veel liedjes? Bekijk deze eens grondig in de log."* Gemeten in
/// schud.log, 11-11 → 05-12: 2425 nummers geopend maar 1692 verschillende; binnen veertien dagen kwam 34–53 % per week
/// terug, en ~670 van de 2364 kwamen nooit op. Overslaan liet niets na: 45 nummers kwamen 3× of vaker op en werden elke
/// keer overgeslagen. En schud.log stond sinds 05-12 stil: onderweg schudt "Shuffle alles" alleen wat op de gsm staat,
/// 2025 van de ~2400, en dat telde niet als "de hele bibliotheek".
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart'
    show kVerderGeenPc, kVerderMediaknop, kVerderOvergenomen, kVerderZelfGekozen, ordenVoor, rondeOm, schudIdsGewogen, schudLaagVan, telAlsOvergeslagen;
import 'package:debridmusic/schudlog.dart';
import 'package:debridmusic/schudvolgorde.dart';
import 'package:debridmusic/speelstanden.dart';

Track _t(int i) => Track(path: 'n$i.flac', title: 'Nummer $i', artist: 'Artiest ${i % 37}', album: 'Plaat ${i % 53}',
    trackNo: 1, isFlac: true);

String _bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

const _dag = 24 * 3600 * 1000;

void main() {
  group('de trekking: eerst wat nog niet aan de beurt was', () {
    test('laag 0 helemaal vóór laag 1, ook als laag 0 bijna niets weegt — en elk nummer één keer', () {
      final alles = [for (var i = 0; i < 300; i++) _t(i)];
      bool al(Track t) => int.parse(t.path.substring(1, t.path.indexOf('.'))) % 3 != 0; // 100 nog niet, 200 al
      for (var zaad = 0; zaad < 40; zaad++) {
        final uit = gewogenVolgorde(alles,
            gewicht: (t) => al(t) ? 1 : .001, toeval: Random(zaad), laag: (t) => laagVoor(al(t)));
        expect(uit.length, 300);
        expect(uit.map((t) => t.path).toSet().length, 300);
        expect(uit.take(100).every((t) => !al(t)), isTrue, reason: 'zaad $zaad: de eerste 100 zijn de 100 die nog niet aan de beurt waren');
        expect(uit.skip(100).every(al), isTrue);
      }
    });

    test('alles al aan de beurt: dan telt alleen de weging, precies zoals zonder ronde', () {
      final alles = [for (var i = 0; i < 120; i++) _t(i)];
      double w(Track t) => t.path.hashCode % 5 == 0 ? .1 : 1;
      final zonder = gewogenVolgorde(alles, gewicht: w, toeval: Random(7));
      final met = gewogenVolgorde(alles, gewicht: w, toeval: Random(7), laag: (_) => 1);
      expect([for (final t in met) t.path], [for (final t in zonder) t.path]);
      final nogNiets = gewogenVolgorde(alles, gewicht: w, toeval: Random(7), laag: (_) => 0);
      expect([for (final t in nogNiets) t.path], [for (final t in zonder) t.path]);
    });

    test('ordenVoor en de speakers: de laag ook zonder weging, en wat al klonk blijft vooraan', () {
      final alles = [for (var i = 0; i < 60; i++) _t(i)];
      final nog = {for (var i = 0; i < 10; i++) 'n${i * 6}.flac'};
      final uit = ordenVoor(alles, null, shuffle: true, laag: (t) => laagVoor(!nog.contains(t.path)), toeval: Random(3));
      expect(uit.order.take(10).map((t) => t.path).toSet(), nog);
      final prefix = [alles[1], alles[2]];
      final verder = ordenVoor(alles, alles[3],
          shuffle: true, reedsGespeeld: prefix, laag: (t) => laagVoor(!nog.contains(t.path)), toeval: Random(4));
      expect(verder.order.take(3), [alles[1], alles[2], alles[3]]);
      expect(verder.order.skip(3).take(10).map((t) => t.path).toSet(), nog);

      final perId = {for (var i = 0; i < 60; i++) 'id$i': alles[i]};
      final ids = schudIdsGewogen(perId.keys.toList(),
          nummer: (id) => perId[id], laag: (t) => laagVoor(!nog.contains(t.path)), toeval: Random(5));
      expect(ids.take(10).map((id) => perId[id]!.path).toSet(), nog);
    });
  });

  group('de speler: de laag, en wanneer de ronde om is', () {
    test('onbekend is nog niet aan de beurt; zonder ronde geen laag', () {
      expect(laagVoor(true), 1);
      expect(laagVoor(false), 0);
      expect(laagVoor(null), 0, reason: 'een nummer zonder gedeeld id komt gewoon mee, niet achteraan');
      expect(schudLaagVan(null), isNull);
      final laag = schudLaagVan((t) => t.path == 'n1.flac' ? true : (t.path == 'n2.flac' ? false : null))!;
      expect([laag(_t(1)), laag(_t(2)), laag(_t(3))], [1, 0, 0]);
    });

    test('de ronde is om als alles in de lijst al aan de beurt was — niet bij één onbekende, niet zonder ronde', () {
      final lijst = [for (var i = 0; i < 5; i++) _t(i)];
      expect(rondeOm(lijst, (_) => true), isTrue);
      expect(rondeOm(lijst, (t) => t.path != 'n4.flac'), isFalse, reason: 'het laatste nummer nog niet');
      expect(rondeOm(lijst, (t) => t.path == 'n0.flac' ? null : true), isFalse);
      expect(rondeOm(lijst, null), isFalse);
      expect(rondeOm(const [], (_) => true), isFalse);
    });
  });

  group('overslaan duwt verder weg, en dat ebt weg', () {
    test('de factor: nooit nul, elke keer minder; na tien dagen half, na een maand een achtste', () {
      expect(overslaanFactor(0), 1);
      expect(overslaanFactor(1), closeTo(1 / 3, 1e-9));
      expect(overslaanFactor(3), closeTo(1 / 7, 1e-9));
      expect(overslaanFactor(100), greaterThan(0));
      expect(overslaanDrukNa(1, 10), closeTo(.5, 1e-9));
      expect(overslaanDrukNa(1, 30), closeTo(.125, 1e-9));
      expect(overslaanDrukNa(2, -5), 2, reason: 'een klok die achterloopt maakt het niet zwaarder');
      expect(overslaanCijfer(1), 2);
      expect(overslaanCijfer(.125), 0, reason: 'één keer, een maand geleden: weg');
      expect(overslaanCijfer(10), 9);
      expect(drukUitCijfer(overslaanCijfer(1.5)), 1.5);
    });

    test('wat telt als overslaan: alleen in een shuffle, als het klonk, niet beluisterd, en door jou', () {
      const kort = Duration(seconds: 20), duur = Duration(minutes: 4);
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur), isTrue, reason: 'een tik in de app');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, waarom: kVerderMediaknop), isTrue,
          reason: 'de koptelefoon of de auto is ook jij');
      expect(telAlsOvergeslagen(inSchud: false, geluisterd: kort, duur: duur), isFalse, reason: 'een album, de radio');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: Duration.zero, duur: duur), isFalse,
          reason: 'klaargezet na een herstart en verlaten voor iets anders');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: const Duration(minutes: 2), duur: duur), isFalse,
          reason: 'beluisterd');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, waarom: kVerderGeenPc), isFalse);
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, terug: true), isFalse,
          reason: '"vorige": je wou het vorige nog eens');
      expect(
          telAlsOvergeslagen(
              inSchud: true, geluisterd: kort, duur: duur, waarom: 'het nummer hield op bij 0:20 van 4:00 — na 3 pogingen opgegeven'),
          isFalse);
    });

    test('zelf gekozen is geen overslaan — niet het nummer dat je onderbrak, niet het nummer dat je koos', () {
      const kort = Duration(seconds: 25), duur = Duration(minutes: 4);
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, waarom: kVerderZelfGekozen), isFalse,
          reason: 'je tikte een ander nummer aan terwijl dit speelde');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, zelfGekozen: true), isFalse,
          reason: 'een nummer dat je zelf koos en daarna wegdrukte');
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, waarom: kVerderMediaknop, zelfGekozen: true),
          isFalse);
      expect(telAlsOvergeslagen(inSchud: true, geluisterd: kort, duur: duur, waarom: kVerderOvergenomen), isFalse,
          reason: 'samen spelen: de leider meldt zijn eigen overslaan');
    });
  });

  group('de gedeelde staat op de pc', () {
    late Directory map;
    setUp(() => map = Directory.systemTemp.createTempSync('dm_ronde_'));
    tearDown(() {
      try {
        map.deleteSync(recursive: true);
      } catch (_) {}
    });
    LanStateStore winkel() => LanStateStore(File('${map.path}${Platform.pathSeparator}state.json'));

    test('overslaan telt op en ebt weg, zonder nieuwe rev, en blijft na een herstart', () async {
      final w = winkel();
      final nu = DateTime.now().millisecondsSinceEpoch;
      final rev = w.rev;
      w.applyOps([
        {'type': 'skipped', 'trackId': 'abcdef0123456789', 'at': nu - 10 * _dag},
        {'type': 'skipped', 'trackId': 'abcdef0123456789', 'at': nu},
      ]);
      expect(w.rev, rev, reason: 'de volgende "opened" brengt het mee');
      expect(w.overslaanDruk('abcdef0123456789', nuMs: nu), closeTo(1.5, 1e-3));
      expect((w.snapshot()['overgeslagen'] as Map)['abcdef01'], 3);
      // Een late melding van een toestel zonder pc: telt voor zover ze nog telt, en zet de tijd niet terug.
      w.applyOps([
        {'type': 'skipped', 'trackId': 'abcdef0123456789', 'at': nu - 10 * _dag},
      ]);
      expect(w.overslaanDruk('abcdef0123456789', nuMs: nu), closeTo(2.0, 1e-3));
      expect(w.overgeslagen['abcdef0123456789']?['at'], nu);
      await w.save();
      final terug = winkel();
      await terug.load();
      expect(terug.overslaanDruk('abcdef0123456789', nuMs: nu), closeTo(2.0, 1e-3));
    });

    test('een keer overslaan van zes weken geleden valt eruit bij het inlezen; het antwoord heeft dan een lege lijst', () async {
      final nu = DateTime.now().millisecondsSinceEpoch;
      File('${map.path}${Platform.pathSeparator}state.json')
          .writeAsStringSync('{"rev":1,"overgeslagen":{"oud":{"d":1,"at":${nu - 42 * _dag}},"vers":{"d":1,"at":$nu}}}');
      final w = winkel();
      await w.load();
      expect(w.overgeslagen.keys, ['vers']);
      w.applyOps([
        {'type': 'skipped', 'trackId': 'x', 'at': nu - 60 * _dag}
      ]);
      expect(w.overgeslagen.containsKey('x'), isFalse);
      final leeg = winkel();
      expect(leeg.snapshot()['overgeslagen'], isEmpty);
    });

    test('de ronde: zonder bewaarde ronde drie weken terug; een nieuwe alleen vooruit, niet in de toekomst', () async {
      final w = winkel();
      final nu = DateTime.now().millisecondsSinceEpoch;
      expect(w.rondeBegin, closeTo(nu - kRondeEersteKeer.inMilliseconds, 5000));
      final rev = w.rev;
      w.applyOps([
        {'type': 'ronde', 'begin': nu - 30 * _dag}
      ]);
      expect(w.rondeBegin, closeTo(nu - 21 * _dag, 5000), reason: 'ouder: genegeerd');
      w.applyOps([
        {'type': 'ronde', 'begin': nu + _dag}
      ]);
      expect(w.rondeBegin, closeTo(nu - 21 * _dag, 5000), reason: 'een klok in de toekomst');
      w.applyOps([
        {'type': 'ronde', 'begin': nu}
      ]);
      expect(w.rondeBegin, nu);
      expect(w.rev, rev + 1, reason: 'elk toestel moet de nieuwe ronde kennen');
      await w.save();
      final terug = winkel();
      await terug.load();
      expect(terug.rondeBegin, nu);
    });

    test('geopend blijft zolang de ronde loopt; naar de toestellen alleen drie dagen, en de ronde in korte ids', () async {
      final w = winkel();
      final nu = DateTime.now().millisecondsSinceEpoch;
      w.applyOps([
        {'type': 'ronde', 'begin': nu - 10 * _dag}
      ]);
      w.applyOps([
        {'type': 'opened', 'trackId': 'aaaaaaaa11112222', 'at': nu - 12 * _dag}, // vóór de ronde en ouder dan 3 d: weg
        {'type': 'opened', 'trackId': 'bbbbbbbb11112222', 'at': nu - 5 * _dag}, // in de ronde: blijft
        {'type': 'opened', 'trackId': 'cccccccc11112222', 'at': nu - _dag},
      ]);
      expect(w.geopend.keys.toSet(), {'bbbbbbbb11112222', 'cccccccc11112222'});
      expect(w.alAanDeBeurt('bbbbbbbb11112222'), isTrue);
      expect(w.alAanDeBeurt('dddddddd11112222'), isFalse);
      w.applyOps([
        {'type': 'played', 'trackId': 'dddddddd11112222', 'at': nu - 2 * _dag}
      ]);
      expect(w.alAanDeBeurt('dddddddd11112222'), isTrue, reason: 'beluisterd sinds het begin telt ook');
      final snap = w.snapshot();
      expect((snap['geopend'] as Map).keys, ['cccccccc11112222']);
      expect((snap['ronde'] as Map)['begin'], nu - 10 * _dag);
      expect(((snap['ronde'] as Map)['al'] as List).toSet(), {'bbbbbbbb', 'cccccccc'});
      // Een nieuwe ronde: wat ouder is dan drie dagen gaat eruit.
      w.applyOps([
        {'type': 'ronde', 'begin': nu}
      ]);
      expect(w.geopend.keys, ['cccccccc11112222']);
      expect(w.alAanDeBeurt('cccccccc11112222'), isFalse);
      expect((w.snapshot()['ronde'] as Map)['al'], isEmpty);
    });
  });

  group('een toestel', () {
    Speelstanden toestel(List<Map<String, dynamic>> verstuurd) => Speelstanden()
      ..idVanPad = ((p) => 'id${p.replaceAll('.flac', '')}0000000000')
      ..duwOps = (ops) async => verstuurd.addAll(ops);

    test('neemt de ronde van de pc over: al aan de beurt via de pc, via hier, of via beluisterd', () async {
      final verstuurd = <Map<String, dynamic>>[];
      final s = toestel(verstuurd);
      expect(s.alAanDeBeurt(_t(1)), isNull, reason: 'geen ronde bekend: schudden zoals vroeger');
      final nu = DateTime.now().millisecondsSinceEpoch;
      final begin = nu - 5 * _dag;
      s.vanServer({
        'idn40000000000': {'count': 1, 'lastPlayedMs': nu - _dag},
        'idn50000000000': {'count': 3, 'lastPlayedMs': nu - 9 * _dag},
      });
      s.vanServerRonde({'begin': begin, 'al': ['idn10000']}, {'idn20000': 4});
      expect(s.alAanDeBeurt(_t(1)), isTrue, reason: 'in de lijst van de pc');
      expect(s.alAanDeBeurt(_t(3)), isFalse);
      expect(s.alAanDeBeurt(_t(4)), isTrue, reason: 'beluisterd sinds het begin');
      expect(s.alAanDeBeurt(_t(5)), isFalse, reason: 'beluisterd vóór de ronde');
      await s.geopend(_t(3));
      expect(s.alAanDeBeurt(_t(3)), isTrue, reason: 'net hier geopend');
      s.elders('idn60000000000', nu);
      expect(s.alAanDeBeurt(_t(6)), isTrue, reason: 'net elders geopend (de zonelijn)');
      // Een volgend antwoord van de pc dat dit nog niet had, gooit het niet weg.
      s.vanServerRonde({'begin': begin, 'al': ['idn10000']}, null);
      expect(s.alAanDeBeurt(_t(3)), isTrue);
      expect(s.alAanDeBeurt(_t(6)), isTrue);

      expect(s.overslaanFactorVan(_t(2)), closeTo(1 / 5, 1e-9), reason: 'cijfer 4 = twee keer overgeslagen');
      expect(s.overslaanFactorVan(_t(3)), 1);
      await s.overgeslagen(_t(3));
      expect(verstuurd.last['type'], 'skipped');
      expect(verstuurd.last['trackId'], 'idn30000000000');
      expect(s.overslaanFactorVan(_t(3)), closeTo(1 / 3, 1e-9), reason: 'meteen hier, niet pas na de pc');
      s.vanServerRonde(null, {'idn30000': 2});
      expect(s.overslaanFactorVan(_t(2)), 1, reason: 'de pc zegt dat het weggeëbd is');
    });

    test('een nieuwe ronde: naar de pc, en hier meteen; kreeg de pc hem niet, dan nog eens', () async {
      final verstuurd = <Map<String, dynamic>>[];
      final s = toestel(verstuurd);
      final nu = DateTime.now().millisecondsSinceEpoch;
      s.vanServerRonde({'begin': nu - 20 * _dag, 'al': ['idn10000', 'idn20000']}, const {});
      await s.nieuweRonde();
      expect(verstuurd.last['type'], 'ronde');
      final begin = verstuurd.last['begin'] as int;
      expect(begin, closeTo(nu, 5000));
      expect(s.alAanDeBeurt(_t(1)), isFalse, reason: 'de nieuwe ronde begint leeg');
      verstuurd.clear();
      // De pc antwoordt nog met de oude ronde (de op kwam niet aan): hier blijft de nieuwe, en hij gaat nog eens.
      s.vanServerRonde({'begin': nu - 20 * _dag, 'al': ['idn10000']}, const {});
      await Future<void>.delayed(Duration.zero);
      expect(s.alAanDeBeurt(_t(1)), isFalse);
      expect(verstuurd.single, {'type': 'ronde', 'begin': begin});
    });

    test('een melding van vóór de ronde telt niet als al aan de beurt', () async {
      final s = toestel([]);
      final nu = DateTime.now().millisecondsSinceEpoch;
      s.vanServerRonde({'begin': nu - _dag, 'al': const []}, const {});
      s.elders('idn10000000000', nu - 2 * _dag);
      s.vanServerGeopend({
        'idn20000000000': {'at': nu - 3 * _dag, 'dev': 'tv'},
      });
      expect(s.alAanDeBeurt(_t(1)), isFalse, reason: 'opende vóór het begin van de ronde');
      expect(s.alAanDeBeurt(_t(2)), isFalse);
      s.elders('idn30000000000', nu);
      expect(s.alAanDeBeurt(_t(3)), isTrue);
    });

    test('zonder pc bewaard: de ronde en het overslaan komen terug na een herstart', () async {
      final map = Directory.systemTemp.createTempSync('dm_ronde_hier_');
      addTearDown(() {
        try {
          map.deleteSync(recursive: true);
        } catch (_) {}
      });
      final pad = '${map.path}${Platform.pathSeparator}speelstanden_hier.json';
      final nu = DateTime.now().millisecondsSinceEpoch;
      final s = toestel([])
        ..bestand = pad
        ..bewaarNa = Duration.zero;
      s.vanServerRonde({'begin': nu - 3 * _dag, 'al': ['idn10000']}, {'idn20000': 2});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final terug = toestel([])..bestand = pad;
      await terug.laad();
      expect(terug.alAanDeBeurt(_t(1)), isTrue);
      expect(terug.alAanDeBeurt(_t(9)), isFalse);
      expect(terug.overslaanFactorVan(_t(2)), closeTo(1 / 3, 1e-9));
    });

    test('wat hier opende voor de pc de ronde kende, blijft aan de beurt — ook als "geopend" na drie dagen wegvalt', () async {
      final map = Directory.systemTemp.createTempSync('dm_ronde_hier_');
      addTearDown(() {
        try {
          map.deleteSync(recursive: true);
        } catch (_) {}
      });
      final pad = '${map.path}${Platform.pathSeparator}speelstanden_hier.json';
      final nu = DateTime.now().millisecondsSinceEpoch;
      final s = toestel([])
        ..bestand = pad
        ..bewaarNa = Duration.zero;
      // Nog geen ronde bekend (eerste keer, of de op kwam nooit aan): alleen "geopend" weet ervan.
      s.elders('idn10000000000', nu - 5 * _dag);
      // De pc kent het niet (zijn "al" is leeg): het antwoord mag het niet uitwissen.
      s.vanServerRonde({'begin': nu - 10 * _dag, 'al': const []}, const {});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final terug = toestel([])..bestand = pad;
      await terug.laad();
      expect(terug.alAanDeBeurt(_t(1)), isTrue,
          reason: 'bewaard "geopend" houdt maar drie dagen; de ronde moet het zelf onthouden');
    });

    test('op de pc leest hij de winkel', () {
      final map = Directory.systemTemp.createTempSync('dm_ronde_pc_');
      addTearDown(() {
        try {
          map.deleteSync(recursive: true);
        } catch (_) {}
      });
      final w = LanStateStore(File('${map.path}${Platform.pathSeparator}state.json'));
      final nu = DateTime.now().millisecondsSinceEpoch;
      w.applyOps([
        {'type': 'opened', 'trackId': 'idn10000000000', 'at': nu},
        {'type': 'skipped', 'trackId': 'idn10000000000', 'at': nu},
      ]);
      final s = Speelstanden()
        ..idVanPad = ((p) => 'id${p.replaceAll('.flac', '')}0000000000')
        ..winkel = w;
      expect(s.alAanDeBeurt(_t(1)), isTrue);
      expect(s.alAanDeBeurt(_t(2)), isFalse);
      expect(s.overslaanFactorVan(_t(1)), closeTo(1 / 3, 1e-3));
    });
  });

  group('het schudlogboek', () {
    test('alles: de bibliotheek, of alles wat op dit toestel staat — niet een gsm met drie albums', () {
      expect(isAlles(2025, bibliotheek: 2400), isFalse, reason: 'zo zweeg schud.log sinds 05-12');
      expect(isAlles(2025, bibliotheek: 2400, hier: 2025), isTrue);
      expect(isAlles(2200, bibliotheek: 2400), isTrue);
      expect(isAlles(40, bibliotheek: 2400, hier: 40), isFalse);
      expect(isAlles(500, bibliotheek: 2400, hier: 2025), isFalse, reason: 'een afspeellijst');
    });

    test('een shuffle van alles op de gsm komt erin, met de ronde en het overslaan in de kop', () {
      final regels = <String>[];
      final alles = [for (var i = 0; i < 2025; i++) _t(i)];
      final log = SchudLogboek(
        schrijf: regels.addAll,
        bibliotheek: () => 2400,
        hierStaat: () => 2025,
        alAanDeBeurt: (t) => int.parse(t.path.substring(1, t.path.indexOf('.'))) >= 300,
        overslaan: (t) => t.path == 'n1500.flac' ? .2 : 1, // al aan de beurt: dus niet vooraan
      );
      final volgorde = gewogenVolgorde(alles,
          gewicht: (_) => 1,
          toeval: Random(1),
          laag: (t) => laagVoor(int.parse(t.path.substring(1, t.path.indexOf('.'))) >= 300));
      log.geschud(volgorde, hoe: 'Shuffle alles', generatie: 1);
      final kop = regels.firstWhere((r) => r.startsWith('SCHUD '));
      expect(kop, contains('2025 van 2400 nummers in de bibliotheek (alles wat op dit toestel staat)'));
      expect(kop, contains('ronde: 300 nog niet aan de beurt (in de eerste 100: 100)'));
      expect(kop, contains('overgeslagen en daarom later: 1 (in de eerste 100: 0)'));
      log.voorbij(volgorde.first,
          plek: 0, lengte: 2025, shuffle: true, generatie: 1, geluisterd: const Duration(seconds: 9), duur: const Duration(minutes: 3));
      expect(regels.last, contains('1/2025'));
      expect(regels.last, contains('overgeslagen na 0:09'));
    });

    test('ook een vervolg van alles op de gsm (na een herstart, of overgenomen) komt erin', () {
      final regels = <String>[];
      final alles = [for (var i = 0; i < 2025; i++) _t(i)];
      final log = SchudLogboek(schrijf: regels.addAll, bibliotheek: () => 2400, hierStaat: () => 2025);
      log.hervat(alles, hoe: 'na een herstart', vanaf: 720, generatie: 3);
      log.voorbij(alles[720],
          plek: 720, lengte: 2025, shuffle: true, generatie: 3, geluisterd: const Duration(minutes: 3), duur: const Duration(minutes: 3));
      expect(regels.first, contains('(na een herstart): 2025 van 2400 nummers in de bibliotheek (alles wat op dit toestel staat)'));
      expect(regels.first, contains('verder vanaf plek 721'));
      expect(regels.last, contains('721/2025'));
    });

    test('in de kop: een onbekend nummer was nog niet aan de beurt, en niets overgeslagen zegt niets', () {
      final regels = <String>[];
      final log = SchudLogboek(
        schrijf: regels.addAll,
        bibliotheek: () => 200,
        alAanDeBeurt: (t) => t.path == 'n0.flac' ? null : true,
        overslaan: (_) => 1,
      );
      log.geschud([for (var i = 0; i < 200; i++) _t(i)], hoe: 'Shuffle alles', generatie: 1);
      final kop = regels.firstWhere((r) => r.startsWith('SCHUD '));
      expect(kop, contains('ronde: 1 nog niet aan de beurt (in de eerste 100: 1)'));
      expect(kop, isNot(contains('overgeslagen en daarom')));
    });

    test('zonder ronde of overslaan: de kop zoals vroeger', () {
      final regels = <String>[];
      final log = SchudLogboek(schrijf: regels.addAll, bibliotheek: () => 200, alAanDeBeurt: (_) => null);
      log.geschud([for (var i = 0; i < 200; i++) _t(i)], hoe: 'Shuffle alles', generatie: 1);
      expect(regels.firstWhere((r) => r.startsWith('SCHUD ')), isNot(contains('ronde:')));
      expect(regels.firstWhere((r) => r.startsWith('SCHUD ')), isNot(contains('overgeslagen en daarom')));
    });

    test('een zelfgekozen nummer staat zo in het logboek, met waarom het vorige wegging', () {
      final regels = <String>[];
      final alles = [for (var i = 0; i < 200; i++) _t(i)];
      final log = SchudLogboek(schrijf: regels.addAll, bibliotheek: () => 200);
      log.geschud(alles, hoe: 'Shuffle alles', generatie: 1);
      const kort = Duration(seconds: 22), duur = Duration(minutes: 3);
      log.voorbij(alles[0], plek: 0, lengte: 200, shuffle: true, generatie: 1, geluisterd: kort, duur: duur,
          waarom: kVerderZelfGekozen);
      log.voorbij(_t(500), plek: 1, lengte: 201, shuffle: true, generatie: 1, geluisterd: kort, duur: duur, zelf: true);
      expect(regels[regels.length - 2], endsWith('overgeslagen na 0:22 van 3:00 — je koos zelf iets anders'));
      expect(regels.last, contains('2/201 Artiest 19 — Nummer 500 (zelf gekozen): overgeslagen na 0:22'));
    });
  });

  test('ingehangen: de speler, de speakers, het antwoord van de pc en het logboek', () {
    final speler = _bron('lib/player.dart');
    expect(speler, contains('    final shuffled = ordenVoor(tracks, null, shuffle: true, gewicht: _gewichtVanNummer, laag: schudLaag).order;\n'
        '    // Was deze hele lijst deze ronde al aan de beurt, dan begint er een nieuwe ([bijRondeOm]).\n'
        '    _rondeOmIn(tracks);\n'));
    expect(speler, contains('        shuffle: shuffle, reedsGespeeld: prefix, gewicht: _gewichtVanNummer, laag: schudLaag);\n'));
    expect(speler, contains('        _order = ordenVoor(_original, null, shuffle: true, gewicht: _gewichtVanNummer, laag: schudLaag).order;\n'));
    expect(speler, contains('      final terug = _telLengte == _order.length && _index >= 0 && _index < _telPlek;\n'
        '      if (telAlsOvergeslagen(\n'
        '          inSchud: _telInSchud,\n'
        '          geluisterd: _geluisterd,\n'
        '          duur: _telDuur,\n'
        '          waarom: waarom,\n'
        '          terug: terug,\n'
        '          zelfGekozen: _telZelf)) {\n'
        '        bijOvergeslagen?.call(vorig);\n'));
    expect(speler, contains('    _telNummer = t;\n    _telZelf = t != null && _zelfGekozen.remove(t.path);\n'));
    expect(speler, contains('          waarom: waarom,\n          zelf: _telZelf);\n'));
    // Een eigen keuze (een lijst, "Shuffle alles", een tik in de wachtrij) en een overname zijn geen overslaan.
    expect(speler, contains('    if (await _handedToSpeaker(tracks, index, cover)) return;\n    verderOmdat(kVerderZelfGekozen);\n'));
    expect(speler, contains('      return;\n    }\n    verderOmdat(kVerderZelfGekozen);\n    _zelfGekozen.clear();\n    _verlaatRadio();\n'));
    expect(speler, contains('    verderOmdat(kVerderZelfGekozen);\n    _zelfGekozen.add(_order[plek].path);\n    _index = plek;\n'));
    expect(speler, contains('    verderOmdat(kVerderOvergenomen);\n    _zelfGekozen.clear();\n'));
    expect(speler, contains('    _zelfGekozen.add(t.path);\n    _pas(voegInWachtrijVerplaatsend(_nu, [t], hierna: true));\n'));
    expect(speler, contains('    _zelfGekozen.addAll(nieuw.map((t) => t.path));\n'));
    expect(speler, contains('      bijGeopend?.call(t);\n'));
    expect(speler, contains('      if (shuffle && !radioMode) _rondeOmIn(_order);\n'));
    expect(speler, contains('      if (overslaan != null) basis *= overslaan(t);\n'));
    final hoofd = _bron('lib/main.dart');
    expect(hoofd, contains('  player.alAanDeBeurt = speelstanden.alAanDeBeurt;\n'));
    expect(hoofd, contains('  player.overslaanVan = speelstanden.overslaanFactorVan;\n'));
    expect(hoofd, contains('  player.bijOvergeslagen = (t) => unawaited(speelstanden.overgeslagen(t));\n'));
    // Tegen de mix: "Shuffle alles" schudt zonder de verzamelingen (12-12-2026: 2074 nummers, het logboek zweeg).
    expect(hoofd, contains('        bibliotheek: () => library.mixTracks.length,\n'));
    expect(hoofd, isNot(contains('        bibliotheek: () => library.tracks.length,\n')));
    expect(hoofd, contains('    if (isAlles(lijst.length, bibliotheek: library.mixTracks.length, hier: offline.aantal)) {\n'
        '      unawaited(speelstanden.nieuweRonde());\n'));
    expect(hoofd, contains("          speelstanden.vanServerRonde(s['ronde'], s['overgeslagen']);\n"));
    expect(hoofd, contains('schudIdsGewogen(ids, nummer: verder.bron.nummer, gewicht: player.schudGewicht, laag: player.schudLaag);\n'));
    expect(hoofd, contains('        hierStaat: () => offline.aantal,\n'));
    expect(hoofd, contains('        alAanDeBeurt: (t) => player.alAanDeBeurt?.call(t),\n'));
  });
}
