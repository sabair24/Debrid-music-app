/// Een AI-lijst overleeft het afsluiten van de app — zie lijst_hervatten.dart.
library;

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

    test('de app zegt welke lijst speelt, start haar weer, en meldt haar aan de pc', () {
      expect(m, contains('  player.lijstStand = (al) =>'));
      final h = stuk(m, '  player.hervatLijst = (l, {required volgende}) async {', '\n  };\n');
      expect(h.indexOf('verder.vooraf'), lessThan(h.indexOf('lijstHier(')), reason: 'een tv als dienst laadt eerst zijn bibliotheek');
      expect(m, contains("if (player.klaarLijst case final l?) 'radio': l.melding,"));
    });
  });
}
