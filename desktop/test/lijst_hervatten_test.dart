/// Een AI-lijst overleeft het afsluiten van de app — zie lijst_hervatten.dart.
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/lijst_hervatten.dart';
import 'package:debridmusic/player.dart' show bewaardeWachtrijPaden;
import 'package:flutter_test/flutter_test.dart';

const _l = BewaardeLijst(
    lijst: 'plmy1cd81qll4r',
    naam: 'Kerstavond & Feest',
    pad: 'http://pc/stream/abc',
    titel: 'Cassé',
    artiest: 'Nour',
    album: 'Best of',
    plek: Duration(milliseconds: 36500),
    gehoord: ['a', 'b']);

void main() {
  late Directory map;
  late File f;
  late LijstBewaarder b;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_lijst_hervatten_');
    f = File('${map.path}/DebridMusic/resume_lijst.json');
    b = LijstBewaarder(() => f);
  });
  tearDown(() => map.deleteSync(recursive: true));

  test('DE KERN: wat bewaard is komt er zo weer uit, ook voor een nieuwe start van de app', () async {
    await b.bewaar(_l);
    final terug = await LijstBewaarder(() => f).lees();
    expect(terug?.toJson(), _l.toJson());
    expect(terug?.melding, {
      'artiest': '',
      'naam': 'Kerstavond & Feest',
      'lijst': 'plmy1cd81qll4r',
      'gehoord': ['a', 'b']
    });
  });

  test('speelt er iets anders, dan is hij weg — ook als er net nog een bewaring liep', () async {
    final eerst = b.bewaar(_l);
    final dan = b.wis();
    await Future.wait([eerst, dan]);
    expect(f.existsSync(), isFalse);
    expect(await b.lees(), isNull);
    expect(map.listSync(recursive: true).whereType<File>(), isEmpty, reason: 'ook geen half bestand ernaast');
  });

  test('na het wissen kan er weer een lijst bewaard worden, en weer gewist', () async {
    await b.wis();
    await b.bewaar(_l);
    expect(f.existsSync(), isTrue);
    await b.wis();
    expect(f.existsSync(), isFalse);
  });

  test('geen bestand, een kapot bestand of een bestand zonder lijst: geen lijst, en geen fout', () async {
    expect(await b.lees(), isNull);
    f.parent.createSync(recursive: true);
    for (final inhoud in ['', '{"lijst":"pl1","tit', '[]', '{}', '{"lijst":"pl1"}', '{"titel":"x"}']) {
      f.writeAsStringSync(inhoud);
      expect(await b.lees(), isNull, reason: inhoud);
    }
    f.writeAsStringSync('{"lijst":"pl1","titel":"x","positionMs":"nee","gehoord":[1,"a"]}');
    final l = await b.lees();
    expect(l?.plek, Duration.zero);
    expect(l?.gehoord, ['a']);
  });

  test('een tv die alleen als dienst draait, leest ook het nummer van de lijst uit zijn kopie', () async {
    File('${map.path}/resume_queue.json').writeAsStringSync('{"order":["a"],"shuffle":true}');
    await LijstBewaarder(() => File('${map.path}/resume_lijst.json')).bewaar(_l);
    expect(await bewaardeWachtrijPaden(map.path), {'a', 'http://pc/stream/abc'});
  });

  // Gevonden op 25-12-2026 bij het naspelen op een emulator: herstart zonder verbinding, afspelen gedrukt, en toen de pc er
  // weer was speelde alleen dat ene nummer. De lijst was alsnog weg.
  group('verder met de lijst', () {
    late List<({int plekMs, bool volgende})> gestart;
    late int nummerGespeeld;
    late List<Completer<LijstStart>> antwoorden;
    late List<bool Function()> gewenst;
    late LijstHervatter h;

    setUp(() {
      gestart = [];
      nummerGespeeld = 0;
      antwoorden = [];
      gewenst = [];
      h = LijstHervatter(
          start: (l, {required volgende, required nogGewenst}) {
            gestart.add((plekMs: l.plek.inMilliseconds, volgende: volgende));
            gewenst.add(nogGewenst);
            antwoorden.add(Completer());
            return antwoorden.last.future;
          },
          speelNummer: () => nummerGespeeld++,
          geduld: const Duration(milliseconds: 80));
      h.zet(_l);
    });
    // Een poging die nog hangt, zou anders in een latere toets haar geduld verliezen en daar meetellen.
    tearDown(() => h.laatMaar());

    Future<void> antwoord(LijstStart s) async {
      antwoorden.last.complete(s);
      await pumpEventQueue();
    }

    test('afspelen start de lijst op de plek waar het nummer staat, en daarna is ze niet meer klaarstaand', () async {
      expect(h.hervat(plek: const Duration(seconds: 40)), isTrue);
      await antwoord(LijstStart.speelt);
      expect(gestart, [(plekMs: 40000, volgende: false)]);
      expect(h.lijst, isNull);
      expect(nummerGespeeld, 0);
      expect(h.hervat(), isFalse, reason: 'de volgende druk is een gewone');
    });

    test('is het nummer nog niet open, dan telt de bewaarde plek', () async {
      h.hervat();
      expect(gestart.single.plekMs, 36500);
    });

    test('een tweede druk terwijl ze start doet er niets bij', () async {
      h.hervat();
      expect(h.hervat(), isTrue);
      expect(gestart, hasLength(1));
    });

    test('DE KERN: de pc is er niet — het nummer speelt alvast, en erna gaat de lijst verder', () async {
      h.hervat();
      await antwoord(LijstStart.later);
      expect(nummerGespeeld, 1);
      expect(h.lijst, isNotNull);
      expect(h.hervat(volgende: true), isTrue, reason: 'het nummer is uit, of er wordt op volgende gedrukt');
      await antwoord(LijstStart.speelt);
      expect(gestart.last.volgende, isTrue);
      expect(h.lijst, isNull);
    });

    test('DE KERN: de pc is terug en er klinkt niets: de lijst start vanzelf, want er was op afspelen gedrukt', () async {
      h.hervat();
      await antwoord(LijstStart.later);
      expect(h.pcTerug(klinkt: false, plek: const Duration(seconds: 37)), isTrue);
      expect(gestart.last, (plekMs: 37000, volgende: false));
    });

    test('de pc is terug maar het nummer klinkt al: niet midden in het nummer overnieuw beginnen', () async {
      h.hervat();
      await antwoord(LijstStart.later);
      expect(h.pcTerug(klinkt: true, plek: Duration.zero), isFalse);
      expect(gestart, hasLength(1));
    });

    test('er is nog niet op afspelen gedrukt: de pc die terugkomt start niets', () {
      expect(h.pcTerug(klinkt: false, plek: Duration.zero), isFalse);
      expect(gestart, isEmpty);
    });

    test('volgende zonder pc: niets klinkt, en met de pc terug komt het volgende', () async {
      h.hervat(volgende: true);
      await antwoord(LijstStart.later);
      expect(nummerGespeeld, 0, reason: 'dat nummer wilde je net niet meer');
      expect(h.pcTerug(klinkt: false, plek: Duration.zero), isTrue);
      expect(gestart.last.volgende, isTrue);
    });

    test('intussen op pauze gedrukt: de pc die terugkomt start niets, maar de lijst staat nog klaar', () async {
      h.hervat();
      await antwoord(LijstStart.later);
      h.laatMaar();
      expect(h.pcTerug(klinkt: false, plek: Duration.zero), isFalse);
      expect(h.lijst, isNotNull);
      expect(h.hervat(), isTrue);
    });

    test('op pauze gedrukt terwijl ze nog startte: het nummer begint daarna niet alsnog', () async {
      h.hervat();
      h.laatMaar();
      expect(gewenst.single(), isFalse);
      await antwoord(LijstStart.later);
      expect(nummerGespeeld, 0);
    });

    test('de lijst bestaat niet meer: het nummer speelt, en ze staat niet langer klaar', () async {
      h.hervat();
      await antwoord(LijstStart.weg);
      expect(nummerGespeeld, 1);
      expect(h.lijst, isNull);
    });

    test('geen antwoord: na het geduld speelt het nummer, en een start die dan nog komt is niet meer gewenst', () async {
      h.hervat();
      expect(gewenst.single(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(nummerGespeeld, 1);
      expect(gewenst.single(), isFalse);
      expect(h.lijst, isNotNull);
      expect(h.hervat(), isTrue, reason: 'de knop is niet bezet gebleven');
    });

    test('een fout bij het starten is hetzelfde als geen pc', () async {
      h.hervat();
      antwoorden.last.completeError('stuk');
      await pumpEventQueue();
      expect(nummerGespeeld, 1);
      expect(h.lijst, isNotNull);
    });

    test('staat er niets klaar, dan is afspelen gewoon afspelen', () {
      h.zet(null);
      expect(h.hervat(), isFalse);
      expect(h.pcTerug(klinkt: false, plek: Duration.zero), isFalse);
    });
  });

  // De speler zelf heeft libmpv nodig en draait niet in een toets: hier alleen dat hij overal aangesloten is.
  group('aangesloten', () {
    String lees(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');
    String stuk(String s, String van, String tot) {
      final i = s.indexOf(van);
      expect(i, greaterThanOrEqualTo(0), reason: van);
      return s.substring(i, s.indexOf(tot, i + van.length));
    }

    final p = lees('lib/player.dart');
    final m = lees('lib/main.dart');

    test('de speler bewaart een lijst, en wist haar zodra er iets anders speelt', () {
      final bewaar = stuk(p, '  Future<void> _saveProgress({', '  /// On startup, reopen');
      expect(bewaar, contains('await _bewaarLijst(t, m);'));
      expect(bewaar, contains('    unawaited(_lijsten.wis());\n'), reason: 'een gewone wachtrij');
      expect(stuk(p, '  void _verlaatRadio() {', '\n  }\n'), contains('unawaited(_lijsten.wis());'));
    });

    test('bij het opstarten gaat de lijst vóór de oude wachtrij', () {
      final r = stuk(p, '  Future<void> restore(', '  @override\n  void dispose()');
      expect(r.indexOf('if (await _zetLijstKlaar('), greaterThan(0));
      expect(r.indexOf('if (await _zetLijstKlaar('), lessThan(r.indexOf('_resumable = true;')));
    });

    test('elke weg naar afspelen gaat met de lijst verder', () {
      for (final van in ['  void playPause() {', '  void speelAf() {']) {
        expect(stuk(p, van, '\n  }\n'), contains('if (!playing && _hervatDeLijst()) return;'), reason: van);
      }
      expect(stuk(p, '  Future<void> next() async {', '\n  }\n'), contains('if (_hervatDeLijst(volgende: true)) return;'));
    });

    test('pauze zegt de lijst af, en de pc die terugkomt gaat er eerst mee verder', () {
      expect(stuk(p, '  void playPause() {', '\n  }\n'), contains('_hervatter.laatMaar();'));
      expect(stuk(p, '  void pauzeer() {', '\n  }\n'), contains('_hervatter.laatMaar();'));
      final terug = stuk(p, '  void pcWeerBereikbaar() {', '\n  }\n');
      expect(terug, contains('_hervatter.pcTerug('));
      expect(terug.indexOf('_hervatter.pcTerug('), lessThan(terug.indexOf('heropenNaVerbinding(')));
    });

    test('een andere rij, of nummers erbij: dan staat de lijst niet meer klaar', () {
      final g = stuk(p, '  BewaardeLijst? get klaarLijst', ';\n');
      expect(g, contains('identical(_original, _lijstRij)'));
      expect(g, contains('_order.length != 1'));
    });

    test('zonder de pc zegt de app niet dat de lijst weg is', () {
      final h = stuk(m, '  player.hervatLijst = (l, {', '\n  };\n');
      expect(h, contains('lijsten.isClient && !lijsten.gehoord'));
      expect(h.indexOf('if (!nogGewenst())'), lessThan(h.indexOf('lijstHier(')));
    });

    test('de app zegt welke lijst speelt, start haar weer, en meldt haar aan de pc', () {
      expect(m, contains('  player.lijstStand = (al) =>'));
      final h = stuk(m, '  player.hervatLijst = (l, {', '\n  };\n');
      expect(h.indexOf('verder.vooraf'), lessThan(h.indexOf('lijstHier(')), reason: 'een tv als dienst laadt eerst zijn bibliotheek');
      expect(m, contains("if (player.klaarLijst case final l?) 'radio': l.melding,"));
    });
  });
}
