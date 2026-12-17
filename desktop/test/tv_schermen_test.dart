/// De schermen van de tv nagelopen (Saber, 17-12-2026: "Veel nog te bekijken op shield tv interface!!").
///
/// Elk scherm is met de echte bibliotheek op 960 × 540 nagetekend; wat daarbij niet klopte, staat hier vast.
library;

import 'dart:io';

import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/navigatie.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart' show laadLetters;

String _main() => File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');

double _helder(Color c) => c.computeLuminance();

/// Het contrast van twee kleuren (WCAG), met de vulling over de pagina gelegd.
double _contrast(Color letters, Color vulling) {
  final grond = Color.alphaBlend(vulling, kAchtergrond);
  final a = _helder(Color.alphaBlend(letters, grond)), b = _helder(grond);
  return (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
}

void main() {
  setUpAll(laadLetters);
  setUp(() => setTvModeForTest(true));
  tearDown(() {
    setTvModeForTest(false);
    Thema.licht = false;
  });

  group('keuzevakjes', () {
    const standen = <(String, Set<WidgetState>)>[
      ('gewoon', {}),
      ('erop', {WidgetState.focused}),
      ('gekozen', {WidgetState.selected}),
      ('gekozen en erop', {WidgetState.selected, WidgetState.focused}),
    ];
    for (final licht in [false, true]) {
      test('${licht ? 'licht' : 'donker'}: in elke stand leesbaar, en alle vier anders', () {
        Thema.licht = licht;
        final v = tvKeuzevakjes;
        final gezien = <(Color, Color)>{};
        for (final (naam, s) in standen) {
          final letters = WidgetStateProperty.resolveAs(v.labelStyle!.color!, s);
          final vulling = v.color!.resolve(s)!;
          expect(_contrast(letters, vulling), greaterThan(3.4), reason: naam);
          gezien.add((letters, vulling));
        }
        expect(gezien, hasLength(4), reason: 'je moet zien waar je staat en wat gekozen is');
      });
    }

    testWidgets('het gekozen vakje houdt witte letters op paars', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(chipTheme: tvKeuzevakjes),
        home: Scaffold(body: ChoiceChip(label: const Text('Artiesten'), selected: true, onSelected: (_) {})),
      ));
      await t.pumpAndSettle();
      final tekst = t.renderObject<RenderParagraph>(find.text('Artiesten'));
      expect(tekst.text.style!.color, Colors.white);
    });
  });

  group('de poster van een verzameling', () {
    test('een lang woord wordt kleiner in plaats van midden in de letters af te breken', () {
      for (final naam in ['Kerstmuziek', 'Kindermuziek', 'Singer-songwriter', 'AOR & arena rock', 'Hiphop & rap']) {
        for (final vak in [92.0, 118.0, 160.0]) {
          final stijl = posterLetters(naam, vak: vak, hoog: 22);
          for (final woord in naam.split(' ')) {
            final p = TextPainter(
                text: TextSpan(text: woord, style: stijl), textDirection: TextDirection.ltr, maxLines: 1)
              ..layout();
            expect(p.width, lessThanOrEqualTo(vak + .01), reason: '"$woord" op $vak');
            p.dispose();
          }
        }
      }
    });
    test('een kort woord houdt zijn maat', () {
      expect(posterLetters('Pop', vak: 160, hoog: 22).fontSize, 22);
    });
  });

  test('een kleine lijst staat in doorlopende rijen, en niet in een rij per letter', () {
    final platen = [
      for (var i = 0; i < 13; i++) Album('Plaat $i', 'Artiest $i', const []),
    ];
    final rijen = rijenAaneen(platen, breed: 864, goot: 24);
    expect(rijen.first.$2, hasLength(5), reason: 'vijf hoezen naast elkaar op de Shield');
    expect(rijen.map((r) => r.$2.length).reduce((a, b) => a + b), 13);
    expect([for (final r in rijen) ...r.$2.map((a) => a.title)], [for (final a in platen) a.title], reason: 'zelfde volgorde');
    expect(rijen.every((r) => r.$1.isEmpty), isTrue, reason: 'geen kop per rij');
    expect(rijenAaneen(platen, breed: 60, goot: 24), hasLength(13), reason: 'altijd minstens één');
    expect(rijenAaneen(const [], breed: 864, goot: 24), isEmpty);
  });

  test('"1 nummer", "12 nummers"', () {
    expect(telNummers(1), '1 nummer');
    expect(telNummers(0), '0 nummers');
    expect(telNummers(12), '12 nummers');
  });

  testWidgets('een scherm over alles heen blijft op een tv binnen de rand die een toestel wegsnijdt', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Future<Rect> open() async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(key: UniqueKey(), navigatorKey: nav, home: const SizedBox()));
      nav.currentState!.push(volleRoute<void>((_) => const SizedBox.expand(key: ValueKey('scherm'))));
      await t.pumpAndSettle();
      return t.getRect(find.byKey(const ValueKey('scherm')));
    }

    expect(await open(), tvOverscan.deflateRect(const Rect.fromLTWH(0, 0, 960, 540)));
    setTvModeForTest(false);
    expect(await open(), const Rect.fromLTWH(0, 0, 960, 540));
  });

  group('aangesloten', () {
    test('Ontdek en Favorieten: de hele regel gaat naar de vaste plek', () {
      final main = _main();
      expect(main, contains('canRequestFocus: false, skipTraversal: true, onFocusChange: tvVolgFocus(rij), child: regel'));
      final fav = main.indexOf('class _FavorietRij');
      expect(fav, greaterThan(0));
      expect(main.substring(fav, fav + 3000), contains('onFocusChange: tvVolgFocus(context),'));
    });

    test('Ontdek en de stijlen: een rij met een geheugen, dus de eerste keer vooraan', () {
      final main = _main();
      final ontdek = main.indexOf('itemBuilder: (_, i) => _row(zichtbaar[i]),');
      expect(main.substring(ontdek - 400, ontdek), contains('child: TvRij('));
    });

    test('de strook "Mijn muziek | Verzamelingen" niet op een tv: daar staat dat in het menu', () {
      expect(_main(), contains('return _bibSectie && !isTv ? Column('));
    });

    test('de spelerbalk: je komt binnen op speel/pauze, en omlaag blijf je daar', () {
      final main = _main();
      expect(main, contains("key: const ValueKey('balk-speelknop'),"));
      expect(main, contains("?.key == const ValueKey('balk-speelknop')) return n;"));
      expect(main, contains('if (isTv && e is! KeyUpEvent && e.logicalKey == LogicalKeyboardKey.arrowDown) {'));
    });

    test('het getal bij een stijl telt alleen wie hier staat', () {
      final main = _main();
      expect(main, contains('final groepen = _groepen(visible);'));
      expect(main, contains('if (!hier.contains(a)) continue;'));
    });

    test('Klaar om te kiezen, de klank, Berichten en een boekje openen met de rand van de tv', () {
      expect('volleRoute'.allMatches(_main()).length, greaterThanOrEqualTo(3));
      expect(File('lib/dsp_scherm.dart').readAsStringSync(), contains('volleRoute'));
      expect(_main(), isNot(contains('MaterialPageRoute(builder: (_) => DspScherm')));
    });
  });
}
