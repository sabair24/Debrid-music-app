/// Met de radio aan paste Nu speelt niet meer op een gsm: twee rijen duimen, "Houden" en "Radio afsluiten" samen waren
/// 300 punten te hoog, en dat blok had geen schuifvangnet. De knoppenrij en "Radio afsluiten" vielen onder de rand.
/// Saber, 16-12-2026, op de vraag of dat op de S26 ook echt zo is: "3.Ja".
///
/// Op het echte speelscherm gemeten: alles staat binnen het scherm, en er is niets weggelaten.
library;

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/ui/duim.dart';
import 'package:debridmusic/ui/knopbewegingen.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

const _langeTitel = 'Someone Saved My Life Tonight (Live at Wembley Stadium, 21 June 1975) [2016 Remaster]';

Rect _hoes(WidgetTester t) => t.getRect(find.byType(AlbumArt));

/// Wat er bij een radio bij hoort, van boven naar onder.
List<(String, Finder)> _alles() => [
      ('de foto', find.byType(ArtiestRondjes)),
      ('de hoes', find.byType(AlbumArt)),
      ('Houden', find.byKey(const ValueKey('np-houden'))),
      ('de afspeelbalk', find.byType(Slider)),
      ('Past in deze radio?', find.text('Past in deze radio?')),
      ('Past niet', find.text('Past niet')),
      ('Past', find.text('Past')),
      ('Houden of weg?', find.text('Houden of weg?')),
      ('Weg, ook van je pc', find.text('Weg, ook van je pc')),
      ('▶', find.byType(SpeelPauzeIcoon)),
      ('Radio afsluiten', find.text('Radio afsluiten')),
    ];

void main() {
  setUpAll(laadLetters);
  setUp(() {
    CoverEnricher.vergeetArtiestGelezenVoorToets();
    zetArtiesten(['Live']);
  });

  for (final s in [Scherm.gsm, Scherm.gsmSmal, Scherm.ipadStaand]) {
    group('${s.naam}, met de radio aan', () {
      for (final (geval, titel) in [
        ('een gewone titel', 'They Stood Up for Love'),
        // Op de kleinste gsm past dat niet: daar schuif je (hieronder).
        if (s.naam != 'smalle gsm') ('een titel van twee regels', 'Where Fishes Go (Live at the Paradiso)'),
      ]) {
        testWidgets('$geval: alles staat op het scherm', (t) async {
          await toonOp(t, s,
              kind: const NowPlayingScreen(),
              track: nummer(titel: titel),
              radio: NepRadio(aan: true));
          expect(t.takeException(), isNull, reason: 'niets loopt over de rand');
          for (final (naam, f) in _alles()) {
            expect(f, findsWidgets, reason: '$naam is er nog');
            for (var i = 0; i < f.evaluate().length; i++) {
              final r = t.getRect(f.at(i));
              expect(r.bottom, lessThanOrEqualTo(s.onderrand + .5), reason: '$naam valt onder de rand');
              expect(r.top, greaterThanOrEqualTo(s.boven), reason: '$naam valt boven de rand');
            }
          }
          expect(find.byType(Duim), findsNWidgets(4));
          await ruimSchermOp(t);
        });
      }

      testWidgets('niets ligt over elkaar', (t) async {
        await toonOp(t, s, kind: const NowPlayingScreen(), radio: NepRadio(aan: true));
        final titel = t.getRect(find.text('They Stood Up for Love'));
        final kwaliteit = t.getRect(find.byKey(const ValueKey('np-kwaliteitsregel')));
        final houden = t.getRect(find.text('Houden').first);
        final balk = t.getRect(find.byType(Slider));
        final past = t.getRect(find.text('Past in deze radio?'));
        final speel = t.getRect(find.byType(SpeelPauzeIcoon));
        final af = t.getRect(find.text('Radio afsluiten'));
        expect(_hoes(t).bottom, lessThanOrEqualTo(titel.top), reason: 'hoes en titel');
        expect(titel.bottom, lessThanOrEqualTo(kwaliteit.top), reason: 'titel en kwaliteit');
        expect(kwaliteit.bottom, lessThanOrEqualTo(houden.top), reason: 'kwaliteit en Houden');
        expect(houden.bottom, lessThanOrEqualTo(balk.center.dy - 7), reason: 'Houden en de afspeelbalk');
        expect(balk.center.dy + 7, lessThanOrEqualTo(past.top), reason: 'de afspeelbalk en de duimen');
        for (final woord in ['Past', 'Past niet', 'Weg, ook van je pc']) {
          expect(t.getRect(find.text(woord)).bottom, lessThanOrEqualTo(speel.top - 8), reason: '$woord en ▶');
        }
        expect(speel.bottom, lessThanOrEqualTo(af.top), reason: '▶ en Radio afsluiten');
        await ruimSchermOp(t);
      });

      testWidgets('de hoes verspringt niet tussen een opgehaald nummer en een eigen nummer', (t) async {
        await toonOp(t, s, kind: const NowPlayingScreen(), radio: NepRadio(aan: true));
        final gehaald = _hoes(t).size;
        await ruimSchermOp(t);
        await toonOp(t, s, kind: const NowPlayingScreen(), radio: NepRadio(aan: true, haalde: false));
        expect(t.takeException(), isNull);
        expect(find.text('Houden of weg?'), findsNothing, reason: 'dit bewijst dat het een eigen nummer is');
        expect(_hoes(t).height, closeTo(gehaald.height, .5));
        await ruimSchermOp(t);
      });

      testWidgets('een titel die nergens in past: schuiven, en niets valt weg', (t) async {
        await toonOp(t, s,
            kind: const NowPlayingScreen(),
            track: nummer(titel: '$_langeTitel $_langeTitel'),
            radio: NepRadio(aan: true));
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Radio afsluiten'));
        await t.pump(const Duration(milliseconds: 400));
        expect(t.getRect(find.text('Radio afsluiten')).bottom, lessThanOrEqualTo(s.onderrand + .5));
        await ruimSchermOp(t);
      });
    });
  }

  group('op een gsm, met de radio op een speaker', () {
    Future<void> allesPast(WidgetTester t) async {
      expect(t.takeException(), isNull);
      for (final f in [
        find.text('Past in deze radio?'),
        find.text('Houden of weg?'),
        find.byType(SpeelPauzeIcoon),
        find.text('Radio afsluiten'),
      ]) {
        expect(f, findsOneWidget);
        expect(t.getRect(f).bottom, lessThanOrEqualTo(Scherm.gsm.onderrand + .5), reason: '$f');
      }
      expect(_hoes(t).height, greaterThanOrEqualTo(100));
      await ruimSchermOp(t);
    }

    testWidgets('deze gsm stuurt de speaker: ook "Speelt op" en het volume passen erbij', (t) async {
      await toonOp(t, Scherm.gsm,
          kind: const NowPlayingScreen(), radio: NepRadio(aan: true), doel: NepDoel(volumeVan: 30));
      expect(find.text('Speelt op Keuken'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      await allesPast(t);
    });

    testWidgets('de radio van de pc op een speaker, vanaf de gsm bediend', (t) async {
      await toonOp(t, Scherm.gsm,
          kind: const NowPlayingScreen(),
          opZone: ZoneStaat(
              id: 'spk:192.0.2.7',
              soort: ZoneSoort.speaker,
              naam: 'Keuken',
              online: true,
              playing: true,
              trackId: 'a',
              titel: 'They Stood Up for Love',
              artiest: 'Live',
              positionMs: 9000,
              durationMs: 275000,
              opMs: DateTime.now().millisecondsSinceEpoch,
              volume: 30,
              radio: 'Live',
              radioGehaald: true));
      await allesPast(t);
    });
  });

  // Op de tv staat alles op één vast scherm: schuiven kan daar niet.
  group('op de Shield, met de radio aan', () {
    for (final (geval, titel, artiest) in [
      ('een titel van twee regels', 'They Stood Up for Love', 'Live'),
      ('een lange bandnaam', 'Where Fishes Go (Live at the Paradiso)', 'Nick Cave & The Bad Seeds and Friends'),
      ('één gast', 'Where Fishes Go (Live at the Paradiso)', 'Live feat. Christina Aguilera'),
      ('twee gasten', 'Where Fishes Go (Live at the Paradiso)', 'Live feat. Christina Aguilera & Adam Duritz'),
    ]) {
      testWidgets('$geval: niets loopt over de rand, en de namen staan er heel', (t) async {
        zetArtiesten(['Live']);
        await toonOp(t, Scherm.shield,
            kind: const NowPlayingScreen(),
            radio: NepRadio(aan: true),
            track: nummer(titel: titel, artiest: artiest));
        expect(t.takeException(), isNull);
        final knop = t.getRect(find.widgetWithText(TextButton, 'Radio afsluiten'));
        expect(knop.bottom, lessThanOrEqualTo(540 - 27), reason: 'een tv toont de buitenste rand niet altijd');
        // Geen naam afgekapt door de foto's of de kwaliteit ernaast.
        for (final e in t.widgetList<RichText>(
            find.descendant(of: find.byType(ArtistNames), matching: find.byType(RichText)))) {
          final tekst = e.text.toPlainText();
          if (artiest.startsWith(tekst) && tekst.length > 30) continue; // breder dan de hele kolom
          final p = t.renderObject<RenderParagraph>(find.byWidget(e));
          expect(p.didExceedMaxLines, isFalse, reason: tekst);
        }
        // Het antwoord na "Houden" staat links onder de knop, en boven de afspeelbalk.
        final antwoord = t.getRect(find.text('Staat nu in je bibliotheek'));
        expect(antwoord.left, closeTo(t.getRect(find.byKey(const ValueKey('np-houden'))).left, 1));
        expect(antwoord.bottom, lessThanOrEqualTo(t.getRect(find.byType(Slider)).center.dy - 7));
        await ruimSchermOp(t);
      });
    }
  });

  testWidgets('op een iPad staand is er plaats genoeg: de hoes wordt er niet kleiner van', (t) async {
    await toonOp(t, Scherm.ipadStaand, kind: const NowPlayingScreen(), radio: NepRadio(aan: true));
    expect(_hoes(t).height, closeTo(490.1, 1));
    await ruimSchermOp(t);
  });

  testWidgets('"Houden" getikt: het antwoord staat tussen de knop en de afspeelbalk', (t) async {
    await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen(), radio: NepRadio(aan: true));
    final antwoord = t.getRect(find.text('Staat nu in je bibliotheek'));
    expect(antwoord.top, greaterThanOrEqualTo(t.getRect(find.text('Houden').first).bottom));
    expect(antwoord.bottom, lessThanOrEqualTo(t.getRect(find.byType(Slider)).center.dy - 7));
    await ruimSchermOp(t);
  });

  testWidgets('de hoes op een gsm is precies wat er overblijft: niet verkleind, en geen lege strook', (t) async {
    await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen(), radio: NepRadio(aan: true));
    // Als [kRadioErbijGsm] te klein werd (er kwam iets bij), werd de hoes hier verkleind; werd hij te groot, dan bleef
    // er ruimte over.
    expect(_hoes(t).height, closeTo(t.getSize(find.byType(AlbumArt)).height, .5));
    final over = Scherm.gsm.onderrand - t.getRect(find.widgetWithText(TextButton, 'Radio afsluiten')).bottom;
    expect(over, inInclusiveRange(0, 12));
    await ruimSchermOp(t);
  });

  group('zonder radio verandert er niets', () {
    for (final s in [Scherm.gsm, Scherm.gsmSmal, Scherm.ipadStaand]) {
      testWidgets('${s.naam}: de hoes even groot, en de vrije ruimte zoals ze was', (t) async {
        await toonOp(t, s, kind: const NowPlayingScreen());
        expect(t.takeException(), isNull);
        // Wat het scherm op 15-12-2026 deed: 34 % van de hoogte op een gsm, 46 % op een iPad, of de breedte.
        final hoes = _hoes(t);
        expect(hoes.height, closeTo(switch (s.naam) { 'gsm' => 264.6, 'smalle gsm' => 246.2, _ => 490.1 }, 1));
        // Boven de kop een vijfde (gsm) of een derde (iPad) van wat er over is, de rest onder de knoppen.
        final boven = t.getRect(find.byKey(const ValueKey('np-kop-met-foto'))).top - s.boven - 48;
        final onder = s.onderrand - t.getRect(find.byType(SpeelPauzeIcoon)).bottom - 8;
        expect(onder / boven, closeTo(s.naam == 'iPad staand' ? 2 : 4, .35));
        await ruimSchermOp(t);
      });
    }

    testWidgets('naar beneden vegen sluit het scherm nog', (t) async {
      await toonOp(t, Scherm.gsm, kind: const _Eronder());
      await t.tap(find.text('open'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      await t.fling(find.text('They Stood Up for Love'), const Offset(0, 300), 1500);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(NowPlayingScreen), findsNothing);
      await ruimSchermOp(t);
    });
  });
}

class _Eronder extends StatelessWidget {
  const _Eronder();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NowPlayingScreen())),
          child: const Text('open'),
        ),
      );
}
