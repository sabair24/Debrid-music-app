import 'package:debridmusic/album_haal.dart' show HaalStand;
import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/ui/zoek_paneel.dart';
import 'package:debridmusic/zoek_suggesties.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Het glazen paneel: open en dicht, de pijltjes, de Shield, en wat er vliegt.
Track nr(String a, String p, String t) => Track(path: 'D:/m/$a/$p/$t.flac', title: t, artist: a, album: p, trackNo: 1, isFlac: true);
Album plaat(String a, String t, List<String> n) => Album(t, a, [for (final x in n) nr(a, t, x)]);

final bib = [
  plaat('Khaled', 'Sahra', ['Aïcha']),
  plaat('Adele', '21', ['Rolling in the Deep']),
];

class Proef {
  final ctl = TextEditingController();
  final focus = FocusNode();
  final stuur = ZoekPaneelStuur();
  final recent = ZoekRecent();
  late final bron = SuggestieBron(
    albums: () => bib,
    online: (q) async => OnlineTreffers([CatalogArtist(9, 'DJ Khaled', null, 3)], const [], const []),
    eigenPauze: const Duration(milliseconds: 1),
    onlinePauze: const Duration(milliseconds: 1),
  );
  final gekozen = <String>[];
  final gezocht = <String>[];
  final oud = <String>[];
  final gehaald = <String>[];
  final menu = <(String, Offset?)>[];
  var enter = 0;
}

Future<Proef> bouw(WidgetTester t,
    {bool tv = false,
    bool inline = false,
    Size scherm = const Size(390, 800),
    bool rustig = false,
    bool knoppen = false,
    double toetsenbord = 0,
    bool venster = false}) async {
  t.view.physicalSize = scherm;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final p = Proef();
  addTearDown(() {
    p.bron.dispose();
    p.stuur.dispose();
    p.ctl.dispose();
    p.focus.dispose();
  });
  final paneel = ZoekSuggesties(
      controller: p.ctl,
      focus: p.focus,
      bron: p.bron,
      recent: p.recent,
      stuur: p.stuur,
      tv: tv,
      inline: inline,
      klein: true,
      beeld: (_, s, m) => SizedBox(key: ValueKey('beeld:${s.titel}'), width: m, height: m),
      opKies: (s, _, __) => p.gekozen.add(s.titel),
      knop: !knoppen
          ? null
          : (_, s) => SuggestieKnop(
              key: ValueKey('knop:${s.titel}'),
              stand: s.eigen ? HaalStand.klaar : HaalStand.halen,
              opHaal: () => p.gehaald.add(s.titel),
              tv: tv),
      opLang: !knoppen ? null : (s, bij) => p.menu.add((s.titel, bij)),
      opZoek: p.gezocht.add,
      zoekTekst: (x) => 'Zoek online op “$x”',
      opRecent: p.oud.add,
      child: TextField(
        key: const ValueKey('veld'),
        controller: p.ctl,
        focusNode: p.focus,
        groupId: p.stuur.groep,
        onSubmitted: (_) => p.enter++,
      ),
    );
  t.view.viewInsets = FakeViewPadding(bottom: toetsenbord);
  addTearDown(t.view.resetViewInsets);
  await t.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
          size: scherm, disableAnimations: rustig, viewInsets: EdgeInsets.only(bottom: toetsenbord)),
      child: venster
          ? Stack(children: [
              TvZoekVenster(
                kleur: Colors.white,
                acties: [
                  TextButton(onPressed: () {}, child: const Text('Annuleren')),
                  FilledButton(onPressed: () {}, child: const Text('Zoeken!')),
                ],
                child: paneel,
              ),
            ])
          : Scaffold(
              body: Column(children: [
                const SizedBox(height: 40),
                if (inline) Expanded(child: paneel) else paneel,
                const Expanded(child: Center(child: Text('de lijst eronder'))),
              ]),
            ),
    ),
  ));
  return p;
}

Future<void> typ(WidgetTester t, String tekst) async {
  await t.tap(find.byKey(const ValueKey('veld')));
  await t.pump();
  await t.enterText(find.byKey(const ValueKey('veld')), tekst);
  await t.pump(const Duration(milliseconds: 10));
  await t.pump(const Duration(milliseconds: 10));
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('typen opent het paneel met je bibliotheek en Deezer, met onderaan zoek online', (t) async {
    await bouw(t);
    await typ(t, 'khaled');
    expect(find.text('ARTIESTEN'), findsOneWidget);
    expect(find.text('Zoek online op “khaled”'), findsOneWidget);
    expect(find.byKey(const ValueKey('beeld:Khaled')), findsOneWidget);
    expect(find.byKey(const ValueKey('beeld:DJ Khaled')), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsWidgets, reason: 'wat van jou is, heeft een vinkje');
    expect(find.byIcon(Icons.download_rounded), findsWidgets, reason: 'wat online staat, niet');
    expect(t.takeException(), isNull);
  });

  testWidgets('een tik op een rij kiest hem', (t) async {
    final p = await bouw(t);
    await typ(t, 'khaled');
    await t.tap(find.byKey(const ValueKey('beeld:DJ Khaled')));
    await t.pump();
    expect(p.gekozen, ['DJ Khaled']);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('een tik op de zoekrij zoekt op wat er staat', (t) async {
    final p = await bouw(t);
    await typ(t, 'khalid');
    await t.tap(find.text('Zoek online op “khalid”'));
    await t.pump();
    expect(p.gezocht, ['khalid']);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('naast tikken sluit het paneel, en de lijst eronder is er nog', (t) async {
    final p = await bouw(t);
    await typ(t, 'khaled');
    expect(find.text('ARTIESTEN'), findsOneWidget);
    await t.tapAt(const Offset(195, 780));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('ARTIESTEN'), findsNothing);
    expect(find.text('de lijst eronder'), findsOneWidget);
    expect(p.ctl.text, 'khaled', reason: 'wat je typte blijft staan');
  });

  testWidgets('verder typen opent het weer', (t) async {
    final p = await bouw(t);
    await typ(t, 'khaled');
    p.stuur.sluit();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(find.text('ARTIESTEN'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('veld')), 'khaled ');
    await t.enterText(find.byKey(const ValueKey('veld')), 'khaled a');
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Zoek online op “khaled a”'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('pijltjes wijzen aan, Enter kiest; zonder aanwijzen is Enter gewoon van het veld', (t) async {
    final p = await bouw(t);
    await typ(t, 'adele');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 200));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(p.gekozen, ['Adele']);
    expect(p.enter, 0, reason: 'de Enter was van de rij');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump(const Duration(milliseconds: 200));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(p.gekozen, ['Adele'], reason: 'niets aangewezen');
    expect(p.enter, 1);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('Escape sluit eerst het paneel, en is daarna van wie erom heen staat', (t) async {
    final p = await bouw(t);
    await typ(t, 'adele');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(p.stuur.dicht, isTrue);
    expect(find.text('Zoek online op “adele”'), findsNothing);
    expect(p.focus.hasFocus, isTrue);
  });

  testWidgets('leeg veld: je laatste zoekopdrachten, met een kruisje', (t) async {
    final p = await bouw(t);
    p.recent.voegToe('rihanna');
    p.recent.voegToe('sade');
    await t.tap(find.byKey(const ValueKey('veld')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('LAATST GEZOCHT'), findsOneWidget);
    await t.tap(find.text('sade'));
    await t.pump();
    expect(p.oud, ['sade']);
    await t.tap(find.byIcon(Icons.close_rounded).first);
    await t.pump(const Duration(milliseconds: 400));
    expect(p.recent.lijst, ['rihanna']);
    expect(find.text('sade'), findsNothing);
  });

  testWidgets('leeg veld zonder oude zoekopdrachten: geen paneel', (t) async {
    await bouw(t);
    await t.tap(find.byKey(const ValueKey('veld')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('LAATST GEZOCHT'), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('het paneel past op het scherm, ook heel smal en met het toetsenbord erbij', (t) async {
    await bouw(t, scherm: const Size(320, 480));
    await typ(t, 'khaled');
    expect(t.takeException(), isNull);
    final r = t.getRect(find.byType(ListView));
    expect(r.right, lessThanOrEqualTo(320));
    expect(r.left, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(480));
  });

  testWidgets('zonder animaties is het er meteen, zonder fout', (t) async {
    await bouw(t, rustig: true);
    await typ(t, 'khaled');
    expect(find.text('ARTIESTEN'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group('de Shield', () {
    testWidgets('de zoekrij staat vooraan, en naarEerste wijst hem aan', (t) async {
      final p = await bouw(t, tv: true, scherm: const Size(1920, 1080));
      await typ(t, 'khaled');
      final zoek = t.getTopLeft(find.text('Zoek online op “khaled”'));
      final khaled = t.getTopLeft(find.byKey(const ValueKey('beeld:Khaled')));
      expect(zoek.dy, lessThan(khaled.dy), reason: 'OK op het toetsenbord en nog eens OK zoekt gewoon');
      expect(p.stuur.naarEerste(), isTrue);
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(p.focus.hasFocus, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pump();
      expect(p.gezocht, ['khaled']);
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('het paneel blijft open als de focus op een rij staat, en Terug gaat naar het veld', (t) async {
      final p = await bouw(t, tv: true, scherm: const Size(1920, 1080));
      await typ(t, 'khaled');
      p.stuur.naarEerste();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('ARTIESTEN'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(p.stuur.dicht, isTrue);
      expect(p.focus.hasFocus, isTrue);
    });

    testWidgets('pijltje rechts loopt door het raster: drie op een rij', (t) async {
      final p = await bouw(t, tv: true, scherm: const Size(1920, 1080));
      await typ(t, 'khaled');
      p.stuur.naarEerste();
      await t.pump(const Duration(milliseconds: 200));
      final a = t.getTopLeft(find.byKey(const ValueKey('beeld:Khaled')));
      final b = t.getTopLeft(find.byKey(const ValueKey('beeld:DJ Khaled')));
      expect(a.dy, b.dy, reason: 'naast elkaar');
      expect(b.dx - a.dx, greaterThan(400), reason: 'een derde van de breedte');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 100));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(const Duration(milliseconds: 100));
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pump();
      expect(p.gekozen, ['DJ Khaled']);
      await t.pump(const Duration(seconds: 1));
    });

    group('het venster op de Shield', () {
      const shield = Size(960, 540);
      Rect vak(WidgetTester t) => t.getRect(find.byType(Material).first);

      testWidgets('met het toetsenbord open blijft alles in het venster, en de knoppen maken plaats', (t) async {
        final p = await bouw(t, tv: true, inline: true, venster: true, scherm: shield, toetsenbord: 236);
        await typ(t, 'khaled');
        final v = vak(t);
        expect(v.bottom, lessThanOrEqualTo(540 - 236));
        expect(t.getRect(find.byType(ListView)).bottom, lessThanOrEqualTo(v.bottom), reason: 'niets loopt eronder uit');
        expect(find.text('Annuleren'), findsNothing);
        expect(t.getRect(find.byKey(const ValueKey('beeld:Khaled'))).top + 20,
            lessThan(t.getRect(find.byType(ListView)).bottom),
            reason: 'het eerste antwoord is te zien terwijl je typt');
        expect(p.focus.hasFocus, isTrue, reason: 'het veld houdt de selectie als de titel verdwijnt');
        expect(t.takeException(), isNull);
      });

      testWidgets('drie kolommen, en de zoekrij over de volle breedte', (t) async {
        await bouw(t, tv: true, inline: true, venster: true, scherm: shield);
        await typ(t, 'khaled');
        final lijst = t.getRect(find.byType(ListView));
        final a = t.getTopLeft(find.byKey(const ValueKey('beeld:Khaled')));
        final b = t.getTopLeft(find.byKey(const ValueKey('beeld:DJ Khaled')));
        expect(a.dy, b.dy);
        expect((b.dx - a.dx) * 3, lessThanOrEqualTo(lijst.width), reason: 'een derde kolom past ernaast');
        final zoek = t.widget<Text>(find.text('Zoek online op “khaled”'));
        final ruimte = t.getSize(find.ancestor(of: find.byWidget(zoek), matching: find.byType(InkWell)).first);
        expect(ruimte.width, greaterThan(lijst.width - 40));
        expect(find.text('Annuleren').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('gaat het toetsenbord open of dicht, dan blijft het veld zelf staan: met een nieuw veld klapte het '
          'toetsenbord weer dicht', (t) async {
        final hoog = ValueNotifier<double>(0);
        addTearDown(hoog.dispose);
        await t.pumpWidget(MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: hoog,
            builder: (_, h, kind) => MediaQuery(
              data: MediaQueryData(size: shield, viewInsets: EdgeInsets.only(bottom: h)),
              child: const TvZoekVenster(
                  kleur: Colors.white, acties: [Text('Annuleren')], child: TextField(autofocus: true)),
            ),
          ),
        ));
        await t.pump();
        final veld = t.state(find.byType(EditableText));
        expect(find.text('Annuleren'), findsOneWidget);
        hoog.value = 236;
        await t.pump();
        expect(find.text('Zoeken'), findsNothing);
        expect(find.text('Annuleren'), findsNothing);
        expect(t.state(find.byType(EditableText)), same(veld));
        hoog.value = 0;
        await t.pump();
        expect(find.text('Zoeken'), findsOneWidget);
        expect(t.state<EditableTextState>(find.byType(EditableText)).widget.focusNode.hasFocus, isTrue);
      });

      testWidgets('omhoog van een antwoord gaat naar de zoekrij, en pas daarna naar het veld', (t) async {
        final p = await bouw(t, tv: true, inline: true, venster: true, scherm: shield);
        await typ(t, 'khaled');
        p.stuur.naarEerste();
        await t.pump(const Duration(milliseconds: 200));
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump(const Duration(milliseconds: 200));
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pump(const Duration(milliseconds: 200));
        expect(p.focus.hasFocus, isFalse, reason: 'eerst nog "Zoek online op …"');
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pump(const Duration(milliseconds: 200));
        expect(p.focus.hasFocus, isTrue);
      });
    });

    testWidgets('in de dialoog staat het raster gewoon onder het veld', (t) async {
      await bouw(t, tv: true, inline: true, scherm: const Size(1920, 1080));
      await typ(t, 'adele');
      expect(find.text('Zoek online op “adele”'), findsOneWidget);
      expect(t.getTopLeft(find.text('Zoek online op “adele”')).dy, greaterThan(t.getBottomLeft(find.byKey(const ValueKey('veld'))).dy));
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('de terugknop sluit eerst een open paneel, en daarna is hij weer van de app', (t) async {
    final p = await bouw(t);
    await typ(t, 'adele');
    expect(ZoekPaneelStuur.sluitOpenPaneel(), isTrue);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(p.stuur.dicht, isTrue);
    expect(ZoekPaneelStuur.sluitOpenPaneel(), isFalse);
  });

  group('wat er vliegt', () {
    testWidgets('het woord vliegt naar het andere veld en meldt dat het er is', (t) async {
      var klaar = 0;
      late BuildContext c;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (x) {
        c = x;
        return const Scaffold();
      })));
      vliegWoord(c, woord: 'khalid', van: const Rect.fromLTWH(20, 60, 200, 40), naar: () => const Rect.fromLTWH(70, 120, 200, 40), klaar: () => klaar++);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('khalid'), findsOneWidget);
      final begin = t.getTopLeft(find.text('khalid'));
      await t.pump(const Duration(milliseconds: 300));
      final later = t.getTopLeft(find.text('khalid'));
      expect(later.dy, greaterThan(begin.dy));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('khalid'), findsNothing);
      expect(klaar, 1);
    });

    testWidgets('geen doel: er vliegt niets, en het woord verschijnt toch', (t) async {
      var klaar = 0;
      late BuildContext c;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (x) {
        c = x;
        return const Scaffold();
      })));
      vliegWoord(c, woord: 'khalid', van: const Rect.fromLTWH(20, 60, 200, 40), naar: () => null, klaar: () => klaar++);
      await t.pump();
      expect(find.text('khalid'), findsNothing);
      expect(klaar, 1);
    });

    testWidgets('de foto vliegt naar de Hero op de pagina en verdwijnt daarna', (t) async {
      late BuildContext c;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (x) {
        c = x;
        return const Scaffold(body: Center(child: Hero(tag: 'doel', child: SizedBox(width: 200, height: 200))));
      })));
      vliegBeeld(c, van: const Rect.fromLTWH(10, 10, 40, 40), beeld: const ColoredBox(key: ValueKey('vlieger'), color: Colors.red), heroTag: 'doel', zoekIn: c);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('vlieger')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(find.byKey(const ValueKey('vlieger')), findsNothing);
      expect(t.takeException(), isNull);
    });
  });

  group('⬇ in de lijst (Saber, 17-12-2026: "Enkel ⬇ rechts")', () {
    testWidgets('DE KERN: ⬇ haalt, kiest niets, en de lijst en het toetsenbord blijven open', (t) async {
      final p = await bouw(t, knoppen: true);
      await typ(t, 'khaled');
      final knop = find.byKey(const ValueKey('knop:DJ Khaled'));
      expect(t.getSize(knop).width, greaterThanOrEqualTo(48), reason: 'groot genoeg voor een vinger');
      await t.tap(knop);
      await t.pump(const Duration(milliseconds: 400));
      expect(p.gehaald, ['DJ Khaled']);
      expect(p.gekozen, isEmpty);
      expect(p.focus.hasFocus, isTrue);
      expect(find.text('ARTIESTEN'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('beeld:DJ Khaled')));
      await t.pump();
      expect(p.gekozen, ['DJ Khaled'], reason: 'een tik op de rij blijft kiezen');
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('lang drukken of rechts klikken geeft het menu, niet de keuze', (t) async {
      final p = await bouw(t, knoppen: true);
      await typ(t, 'khaled');
      await t.longPress(find.byKey(const ValueKey('beeld:DJ Khaled')));
      await t.pump();
      expect(p.menu, [('DJ Khaled', null)]);
      await t.tap(find.byKey(const ValueKey('beeld:DJ Khaled')), buttons: kSecondaryButton);
      await t.pump();
      expect(p.menu.last.$2, isNotNull, reason: 'het menu komt bij de muis');
      expect(p.gekozen, isEmpty);
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('Shield: pijl rechts komt op ⬇ en OK haalt; OK kiest de rij, vasthouden geeft het menu', (t) async {
      final p = await bouw(t, tv: true, inline: true, scherm: const Size(960, 540), knoppen: true);
      await typ(t, 'khaled');
      expect(p.stuur.naarEerste(), isTrue);
      await t.pump(const Duration(milliseconds: 300));
      // De zoekrij is de eerste; eronder de artiesten: Khaled (van jou), DJ Khaled.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 200));
      var stap = 0;
      bool opDj() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<SuggestieKnop>()?.key ==
          const ValueKey('knop:DJ Khaled');
      while (!opDj() && stap++ < 6) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(opDj(), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(p.gehaald, ['DJ Khaled']);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump(const Duration(milliseconds: 200));
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(p.gekozen, ['DJ Khaled']);
      await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(p.menu, [('DJ Khaled', null)]);
      expect(p.gekozen, hasLength(1), reason: 'vasthouden kiest niet ook nog');
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('ring met Stop zolang het binnenkomt, een vinkje als het er is, een pijltje bij een artiest',
        (t) async {
      var stop = 0;
      Future<void> toon(Widget k) => t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: k))));
      await toon(SuggestieKnop(stand: HaalStand.bezig, deel: .3, opStop: () => stop++));
      expect(t.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, .3);
      await t.tap(find.byType(SuggestieKnop));
      expect(stop, 1);
      await toon(const SuggestieKnop(stand: HaalStand.bezig, tv: true));
      expect(t.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, 0,
          reason: 'geen draaiende ring op een tv');
      await toon(const SuggestieKnop(stand: HaalStand.klaar));
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      await toon(const SuggestieKnop.open());
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    });
  });
}
