// De tv als leunstoel (Saber, 16-10-2026, vier rondes vragen): de selectie op een vaste plek, rijen
// die onthouden waar je stond, tabbladen die vanzelf wisselen na een halve tel, knoppen in glas met
// paarse letters zonder rand, en na twee minuten stilstand Nu speelt.
import 'dart:io';

import 'package:debridmusic/ui/menu.dart' show MenuTint, MenuWoord, menuPilVorm;
import 'package:debridmusic/main.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:debridmusic/ui/kopfeiten.dart';
import 'package:debridmusic/ui/tv_rij.dart';
import 'package:debridmusic/ui/vlak.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Een rij van [n] tegels van 100 breed, elk met een eigen sleutel.
Widget _rij(String naam, {int n = 12, double marge = 24}) => SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: marge),
        itemCount: n,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => Pressable(
          key: ValueKey('$naam$i'),
          onPressed: () {},
          ringOnFocus: false,
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    );

FocusNode _knoop(WidgetTester t, String sleutel) =>
    Focus.of(t.element(find.descendant(of: find.byKey(ValueKey(sleutel)), matching: find.byType(GestureDetector)).first));

bool _heeft(WidgetTester t, String sleutel) => _knoop(t, sleutel).hasPrimaryFocus;

void main() {
  // Zoals op de tv: een afstandsbediening is een toetsenbord, dus de selectie is altijd zichtbaar. In
  // een toets staat Flutter anders op "aanraken" tot er een toets valt, en dan toont niets zijn focus.
  setUp(() {
    setTvModeForTest(true);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    setTvModeForTest(false);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  group('de selectie op een vaste plek', () {
    test('het doel: tegen de voorrand min de marge, binnen de grenzen van de lijst', () {
      expect(vastePlekDoel(onthul: 500, voorrand: 24, min: 0, max: 1000), 476);
      expect(vastePlekDoel(onthul: 10, voorrand: 24, min: 0, max: 1000), 0, reason: 'het begin schuift niet verder');
      expect(vastePlekDoel(onthul: 1200, voorrand: 24, min: 0, max: 1000), 1000, reason: 'het einde ook niet');
    });

    test('DE VAL: een klein stukje schuiven knipt de paginakop doormidden — dan blijft hij bovenaan', () {
      // Start op de Shield: "Zeg wat je wil horen" 120 punten onder het begin, vaste plek 56 → 64
      // verschoven, en "Goedemorgen" hing half onder de balk.
      expect(vastePlekDoel(onthul: 120, voorrand: kTvBovenruimte, min: 0, max: 2000, bovenaanTot: kTvBovenaanTot), 0);
      // Verder in de lijst gewoon de vaste plek.
      expect(vastePlekDoel(onthul: 400, voorrand: kTvBovenruimte, min: 0, max: 2000, bovenaanTot: kTvBovenaanTot),
          400 - kTvBovenruimte);
      expect(kTvBovenaanTot, lessThan(2 * 60 + kTvBovenruimte - kTvBovenruimte),
          reason: 'de derde rij van 60 hoog hoort weer naar de vaste plek te schuiven');
    });

    test('bovenaan blijven, maar niet met de onderkant onder de rand', () {
      // Albums op de Shield (18-10-2026): de eerste rij onder de titel en de kop "#" bleef bovenaan,
      // met de artiestnamen onder de spelerbalk.
      expect(
          vastePlekDoel(
              onthul: 120, voorrand: kTvBovenruimte, min: 0, max: 2000, bovenaanTot: kTvBovenaanTot,
              onthulEinde: 20, eindmarge: 22),
          42,
          reason: 'net zo ver als nodig om hem helemaal te zien');
      expect(
          vastePlekDoel(
              onthul: 120, voorrand: kTvBovenruimte, min: 0, max: 2000, bovenaanTot: kTvBovenaanTot,
              onthulEinde: -50, eindmarge: 22),
          0,
          reason: 'past hij al, dan blijft de kop helemaal staan');
      expect(
          vastePlekDoel(
              onthul: 120, voorrand: kTvBovenruimte, min: 0, max: 2000, bovenaanTot: kTvBovenaanTot,
              onthulEinde: 300, eindmarge: 22),
          120 - kTvBovenruimte,
          reason: 'nooit verder dan de vaste plek');
    });

    testWidgets('een eerste rij onder een paginakop komt helemaal in beeld, met zijn groei', (t) async {
      final c = ScrollController();
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 300,
              child: ListView(controller: c, children: [
                const SizedBox(height: 120), // de paginatitel en de kop van de groep
                Align(
                  alignment: Alignment.topLeft,
                  child: Pressable(
                      key: const ValueKey('eerste'), onPressed: () {}, child: const SizedBox(width: 100, height: 200)),
                ),
                const SizedBox(height: 1000),
              ]),
            ),
          ),
        ),
      ));
      _knoop(t, 'eerste').requestFocus();
      await t.pumpAndSettle();
      final onder = t.getBottomLeft(find.byKey(const ValueKey('eerste'))).dy + 200 * (tileFocusScale - 1) / 2;
      expect(onder, lessThanOrEqualTo(300), reason: 'de onderkant (met de groei) boven de rand van de lijst');
      expect(c.offset, lessThan(120 - kTvBovenruimte), reason: 'en niet verder dan nodig: de kop blijft zoveel mogelijk');
    });

    testWidgets('in een rij staat de gekozen hoes waar de eerste in rust staat', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft, child: _rij('a')))));
      final rust = t.getTopLeft(find.byKey(const ValueKey('a0'))).dx;
      expect(rust, 24);
      _knoop(t, 'a5').requestFocus();
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const ValueKey('a5'))).dx, closeTo(rust, 1),
          reason: 'in het midden dwaalde de selectie over het scherm');
    });

    testWidgets('in een staande lijst staat de selectie vast onder de bovenrand', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            for (var i = 0; i < 30; i++)
              Pressable(key: ValueKey('r$i'), onPressed: () {}, child: const SizedBox(height: 60, width: 300)),
          ]),
        ),
      ));
      _knoop(t, 'r8').requestFocus();
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const ValueKey('r8'))).dy, closeTo(kTvBovenruimte, 1));
      _knoop(t, 'r9').requestFocus();
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const ValueKey('r9'))).dy, closeTo(kTvBovenruimte, 1),
          reason: 'de volgende rij komt op dezelfde plek: de lijst schuift, niet de selectie');
    });

    testWidgets('ook een InkWell-rij (Tracks) krijgt de vaste plek', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            itemCount: 40,
            itemExtent: 76,
            itemBuilder: (_, i) => Builder(
              builder: (rij) => InkWell(
                key: ValueKey('i$i'),
                onTap: () {},
                onFocusChange: tvVolgFocus(rij),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ));
      Focus.of(t.element(find.descendant(of: find.byKey(const ValueKey('i5')), matching: find.byType(SizedBox)).first))
          .requestFocus();
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const ValueKey('i5'))).dy, closeTo(kTvBovenruimte, 1),
          reason: 'hier stond de vierde rij half onder de spelerbalk');
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(main, contains('                onFocusChange: tvVolgFocus(rij),'));
      expect(main, contains('const double kTvAlbumHoes = kTegelHoes;'),
          reason: 'de rijen van Albums op de maat van Start: met 180 lagen de titels onder de spelerbalk');
    });

    testWidgets('wie het uitzet (de bovenbalk), krijgt het midden', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 400,
            child: ListView(children: [
              for (var i = 0; i < 30; i++)
                Pressable(
                    key: ValueKey('m$i'), onPressed: () {}, vastePlek: false, child: const SizedBox(height: 40, width: 300)),
            ]),
          ),
        ),
      ));
      _knoop(t, 'm8').requestFocus();
      await t.pumpAndSettle();
      expect(t.getCenter(find.byKey(const ValueKey('m8'))).dy, closeTo(200, 2));
    });
  });

  group('een rij onthoudt waar je stond', () {
    Widget scherm() => MaterialApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Rechts van het midden, zoals "Bekijken" op de kaart van een nieuw album.
                Padding(
                  padding: const EdgeInsets.only(left: 300),
                  child: Pressable(key: const ValueKey('knop'), onPressed: () {}, child: const SizedBox(width: 120, height: 40)),
                ),
                TvRij(child: _rij('a')),
                TvRij(child: _rij('b')),
              ],
            ),
          ),
        );

    testWidgets('de eerste keer de eerste hoes, ook als er een andere dichterbij staat', (t) async {
      await t.pumpWidget(scherm());
      _knoop(t, 'knop').requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(_heeft(t, 'a0'), isTrue, reason: 'recht onder de knop staat de derde hoes');
    });

    testWidgets('terug in een rij: waar je was', (t) async {
      await t.pumpWidget(scherm());
      _knoop(t, 'a0').requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(_heeft(t, 'a2'), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(_heeft(t, 'b0'), isTrue, reason: 'een rij waar je nog niet was: de eerste');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(_heeft(t, 'a2'), isTrue, reason: 'de rij erboven onthield de derde');
    });

    testWidgets('buiten een tv doet de rij niets', (t) async {
      setTvModeForTest(false);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: TvRij(child: _rij('a')))));
      expect(find.descendant(of: find.byType(TvRij), matching: find.byType(Focus)), findsWidgets);
      expect(t.widget<TvRij>(find.byType(TvRij)).child, isA<SizedBox>());
    });
  });

  group('de bovenbalk', () {
    Future<(List<int>, List<String>, TvBalkKnoppen)> balk(WidgetTester t) async {
      final gekozen = <int>[], anders = <String>[];
      final knoppen = TvBalkKnoppen();
      addTearDown(knoppen.dispose);
      final cfg = AppSettings();
      final d = DownloadManager(OnlineService(cfg), SoulseekService(cfg), Directory.systemTemp.path, () async {});
      t.view.physicalSize = const Size(1920, 400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ChangeNotifierProvider<DownloadManager>.value(
        value: d,
        child: MaterialApp(
          home: Scaffold(
            body: TvTopBar(
              view: 5,
              knoppen: knoppen,
              onPick: gekozen.add,
              onIn: () => anders.add('in'),
              onSearch: () => anders.add('zoeken'),
              onSettings: () {},
            ),
          ),
        ),
      ));
      return (gekozen, anders, knoppen);
    }

    testWidgets('blijf een halve tel op een tabblad, dan wisselt de pagina', (t) async {
      final (gekozen, _, knoppen) = await balk(t);
      knoppen.voor(0).requestFocus(); // Albums
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(gekozen, isEmpty, reason: 'nog geen halve tel');
      await t.pump(const Duration(milliseconds: 150));
      expect(gekozen, [0]);
    });

    testWidgets('snel voorbij schuiven laadt niets', (t) async {
      final (gekozen, _, knoppen) = await balk(t);
      knoppen.voor(0).requestFocus();
      await t.pump(const Duration(milliseconds: 200));
      knoppen.voor(4).requestFocus(); // Tracks
      await t.pump(const Duration(milliseconds: 200));
      knoppen.voor(1).requestFocus(); // Artiesten
      await t.pump(const Duration(milliseconds: 600));
      expect(gekozen, [1], reason: 'alleen waar je bleef staan');
    });

    testWidgets('het tabblad van de pagina waar je bent, wisselt niet', (t) async {
      final (gekozen, _, knoppen) = await balk(t);
      knoppen.voor(5).requestFocus(); // Start: daar ben je al
      await t.pump(const Duration(milliseconds: 700));
      expect(gekozen, isEmpty);
    });

    testWidgets('OK: wisselen en de pagina in', (t) async {
      final (gekozen, anders, knoppen) = await balk(t);
      knoppen.voor(4).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pump();
      expect(gekozen, [4]);
      expect(anders, ['in']);
      await t.pump(const Duration(milliseconds: 700));
      expect(gekozen, [4], reason: 'na OK niet nog eens vanzelf');
    });

    testWidgets('één pil die schuift, zoals in Debrid Media: op de pagina waar je bent, of op de selectie', (t) async {
      // Saber, 16-10-2026: "voor de menu wil ik eigenlijk zelfde effect als men debrid media app op
      // de shield, een pill dat verschuift".
      final (_, _, knoppen) = await balk(t);
      await t.pumpAndSettle();
      final pil = find.byKey(const ValueKey('tv-menu-pil'));
      expect(pil, findsOneWidget, reason: 'één pil, geen pil per tabblad');
      // Het midden van icoon en woord samen: de pil staat om allebei heen.
      double midden(Finder f) => t
          .getCenter(f.evaluate().first.widget is Text
              ? find.ancestor(of: f, matching: find.byType(MenuWoord)).first
              : f)
          .dx;
      Color kleur(String label) => t.widget<DefaultTextStyle>(
              find.ancestor(of: find.text(label), matching: find.byType(DefaultTextStyle)).first)
          .style
          .color!;
      expect(midden(pil), closeTo(midden(find.text('Start')), 2), reason: 'in rust op de pagina waar je bent');
      expect(kleur('Start'), MenuTint.paars.tekst);
      expect(kleur('Albums'), isNot(MenuTint.paars.tekst));

      knoppen.voor(4).requestFocus(); // Tracks
      // Selectie, opbouw, meting na het beeld, en dan pas begint hij te schuiven.
      await t.pump();
      await t.pump();
      await t.pump();
      final start = midden(find.text('Start')), tracks = midden(find.text('Tracks'));
      await t.pump(kTvMenuSchuif * .15);
      final halfweg = midden(pil);
      expect(halfweg, greaterThan(start + 5), reason: 'hij schuift, hij springt niet');
      expect(halfweg, lessThan(tracks - 5));
      await t.pumpAndSettle();
      expect(midden(pil), closeTo(tracks, 2));
      expect(kleur('Tracks'), MenuTint.paars.tekst);
      expect(kleur('Start'), isNot(MenuTint.paars.tekst), reason: 'één woord licht op: dat onder de pil');
      BoxDecoration deco() =>
          t.widget<DecoratedBox>(find.descendant(of: pil, matching: find.byType(DecoratedBox))).decoration as BoxDecoration;
      // Met de selectie in de balk een witte rand om de pil (Shield, 19-10-2026): anders zag je niet
      // of OMHOOG was aangekomen.
      expect((deco().border! as Border).top.width, 2);
      expect((deco().border! as Border).top.color.a, greaterThan(.8));
      expect(deco().gradient, menuPilVorm(MenuTint.paars).gradient, reason: 'verder hetzelfde glas');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      expect(deco(), menuPilVorm(MenuTint.paars),
          reason: 'zonder selectie in de balk: helder glas, alleen de letters paars (Saber, 17-10-2026: "doe enkel de tekst paars")');
    });

    testWidgets('het tabblad van de pagina waar je bent staat in beeld, ook na een wissel', (t) async {
      // Na Terug naar Start stond "Start" buiten de balk als je eerder rechts was geweest.
      final knoppen = TvBalkKnoppen();
      addTearDown(knoppen.dispose);
      final cfg = AppSettings();
      final d = DownloadManager(OnlineService(cfg), SoulseekService(cfg), Directory.systemTemp.path, () async {});
      t.view.physicalSize = const Size(600, 300);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Widget balk(int view) => ChangeNotifierProvider<DownloadManager>.value(
            value: d,
            child: MaterialApp(
              home: Scaffold(
                body: TvTopBar(view: view, knoppen: knoppen, onPick: (_) {}, onSearch: () {}, onSettings: () {}),
              ),
            ),
          );
      bool inBeeld(String label) {
        final r = t.getRect(find.text(label, skipOffstage: false));
        return r.left >= 0 && r.right <= 600;
      }

      await t.pumpWidget(balk(5));
      await t.pumpAndSettle();
      expect(inBeeld('Ontdek'), isFalse, reason: 'anders bewijst deze toets niets');
      await t.pumpWidget(balk(3)); // Ontdek, rechts buiten beeld
      await t.pumpAndSettle();
      expect(inBeeld('Ontdek'), isTrue);
      await t.pumpWidget(balk(5)); // terug naar Start
      await t.pumpAndSettle();
      expect(inBeeld('Start'), isTrue);
    });

    testWidgets('gebouwd zonder scherm, en daarna komt het scherm: het tabblad staat er helemaal', (t) async {
      // De Shield start de app na een update zonder scherm, met een beeld van 0 breed. Het midden van "Start" kwam zo op de
      // linkerrand, en bleef daar toen het echte scherm er was: er stond "tart" (Shield, 18-12-2026, 3.9.820).
      final knoppen = TvBalkKnoppen();
      addTearDown(knoppen.dispose);
      final cfg = AppSettings();
      final d = DownloadManager(OnlineService(cfg), SoulseekService(cfg), Directory.systemTemp.path, () async {});
      t.view.physicalSize = const Size(130, 300);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ChangeNotifierProvider<DownloadManager>.value(
        value: d,
        child: MaterialApp(
          home: Scaffold(body: TvTopBar(view: 5, knoppen: knoppen, onPick: (_) {}, onSearch: () {}, onSettings: () {})),
        ),
      ));
      knoppen.voor(5).requestFocus();
      await t.pumpAndSettle();
      final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(pos.pixels, greaterThan(20), reason: 'anders bewijst deze toets niets');
      t.view.physicalSize = const Size(960, 540);
      await t.pumpAndSettle();
      expect(pos.pixels, 0, reason: 'vooraan in het menu is er plaats genoeg');
    });

    testWidgets('omhoog naar de balk landt op het tabblad van de pagina waar je bent', (t) async {
      // De regel zelf staat in de schil ([_landingsplek]); hier: de balk geeft dat tabblad terug.
      final (_, _, knoppen) = await balk(t);
      expect(knoppen.actief(5), isNotNull);
      expect(knoppen.actief(5)!.context, isNotNull, reason: 'aan de knop van Start gehangen');
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(main, contains('    if (identical(scope, _tvBalk)) {\n      final actief = _tvKnoppen.actief(_view);'));
    });
  });

  group('knoppen: geen rand, paarse letters, glas', () {
    testWidgets('een glasknop krijgt paarse letters als hij de selectie heeft', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: GlasKnop(icoon: Icons.shuffle_rounded, label: 'Shuffle alles', onPressed: () {}))),
      ));
      Color? letters() => t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton)).style!.foregroundColor!.resolve({});
      expect(letters(), Colors.white);
      Focus.of(t.element(find.text('Shuffle alles'))).requestFocus();
      await t.pump();
      expect(letters(), kPaarsOpGlas);
      expect(t.widget<Icon>(find.byIcon(Icons.shuffle_rounded)).color, kPaarsOpGlas);
    });

    test('een pictogramknop met een vaste kleur wordt paars bij selectie, alleen op een tv', () {
      final stijl = tvIcoonStijl(kGedempt);
      expect(stijl.foregroundColor!.resolve({WidgetState.focused}), kPaarsOpGlas);
      expect(stijl.foregroundColor!.resolve({}), kGedempt);
      setTvModeForTest(false);
      expect(stijl.foregroundColor!.resolve({WidgetState.focused}), kGedempt);
    });

    test('aangesloten: thema zonder rand op tv, paars gevuld wordt glas, spelerbalk paars', () {
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(main, contains('!isTv && states.contains(WidgetState.focused) ? BorderSide(color: kTvSelectie, width: 2) : null'));
      expect(main, contains('(states) => isTv && states.contains(WidgetState.focused) ? kPaarsOpGlas : null'));
      expect(main, contains('Color get _knopVulling => isTv ? kTvKnopGlas : _accent;'));
      expect('backgroundColor: _knopVulling'.allMatches(main).length, greaterThanOrEqualTo(30));
      expect(main, isNot(contains('backgroundColor: _accent,')), reason: 'geen paars gevulde knop meer op een tv');
      expect('style: tvIcoonStijl('.allMatches(main).length, greaterThanOrEqualTo(7));
      expect(main, contains("SizedBox(height: hoogteVanTegelrij(context), child: TvRij(child: row)),"));
    });
  });

  test('vanuit de bovenbalk de pagina in: het eerste element links, niet wat onder het tabblad staat', () {
    final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(main, contains('        _landingsplek(scope, richting, vanwaar, links: uitBalk)?.requestFocus();'));
    expect(main, contains('          _landingsplek(scope, TraversalDirection.down, vanwaar, links: true)?.requestFocus();'));
    expect(main, contains('    if (links) {\n      rij.sort((a, b) => a.rect.left.compareTo(b.rect.left));'));
    // Een selectie op iets onzichtbaars telt als "nergens" (lege Favorieten, omhoog vanuit de
    // spelerbalk: daarna deed geen enkele pijl nog iets).
    expect(main, contains('if (_opScherm(hier!)) return false;'));
    expect('if (_heeftZichtbaar(scope)) {'.allMatches(main).length, 2);
  });

  group('spoelen door vast te houden (Saber, 16-10-2026: "door blijven drukken")', () {
    late List<String> gedaan;
    late SpoelPijlen pijlen;
    setUp(() {
      gedaan = [];
      pijlen = SpoelPijlen(
        vorige: () => gedaan.add('vorige'),
        volgende: () => gedaan.add('volgende'),
        spoel: (s) => gedaan.add('spoel $s'),
      );
    });
    tearDown(() => pijlen.vergeet());
    KeyEvent neer(LogicalKeyboardKey k) =>
        KeyDownEvent(physicalKey: PhysicalKeyboardKey.arrowRight, logicalKey: k, timeStamp: Duration.zero);
    KeyEvent herhaal(LogicalKeyboardKey k) =>
        KeyRepeatEvent(physicalKey: PhysicalKeyboardKey.arrowRight, logicalKey: k, timeStamp: Duration.zero);
    KeyEvent los(LogicalKeyboardKey k) =>
        KeyUpEvent(physicalKey: PhysicalKeyboardKey.arrowRight, logicalKey: k, timeStamp: Duration.zero);

    testWidgets('even tikken: het volgende of vorige nummer, bij het loslaten', (t) async {
      const r = LogicalKeyboardKey.arrowRight, l = LogicalKeyboardKey.arrowLeft;
      expect(pijlen.opToets(neer(r)), KeyEventResult.handled);
      expect(gedaan, isEmpty, reason: 'nog niet: het kan vasthouden worden');
      await t.pump(const Duration(milliseconds: 120));
      pijlen.opToets(los(r));
      expect(gedaan, ['volgende']);
      pijlen.opToets(neer(l));
      pijlen.opToets(los(l));
      expect(gedaan, ['volgende', 'vorige']);
      await t.pump(const Duration(seconds: 1));
      expect(gedaan, ['volgende', 'vorige'], reason: 'losgelaten: geen klok meer die spoelt');
    });

    testWidgets('vasthouden spoelt, ook zonder herhalingen van de toets, steeds sneller', (t) async {
      // Via adb (en misschien op sommige afstandsbedieningen) komen er geen herhalingen: alleen neer
      // en los. Op de Shield sprong hij dan naar het volgende nummer in plaats van te spoelen.
      const r = LogicalKeyboardKey.arrowRight;
      pijlen.opToets(neer(r));
      await t.pump(const Duration(seconds: 8));
      pijlen.opToets(los(r));
      expect(gedaan, isNot(contains('volgende')));
      final sprongen = gedaan.map((g) => int.parse(g.split(' ')[1])).toList();
      expect(sprongen.first, 5, reason: 'eerst fijn');
      expect(sprongen.last, 20, reason: 'na vijf seconden snel');
      expect(sprongen.length, inInclusiveRange(28, 32), reason: 'vier sprongen per seconde, niet twintig');
      final na = gedaan.length;
      await t.pump(const Duration(seconds: 2));
      expect(gedaan.length, na, reason: 'losgelaten: stil');
    });

    testWidgets('herhalingen van de toets versnellen niets', (t) async {
      const r = LogicalKeyboardKey.arrowRight;
      pijlen.opToets(neer(r));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
        pijlen.opToets(herhaal(r));
      }
      pijlen.opToets(los(r));
      expect(gedaan.length, lessThanOrEqualTo(4));
    });

    testWidgets('links vasthouden spoelt terug', (t) async {
      const l = LogicalKeyboardKey.arrowLeft;
      pijlen.opToets(neer(l));
      await t.pump(const Duration(seconds: 1));
      pijlen.opToets(los(l));
      expect(gedaan, isNotEmpty);
      expect(gedaan.every((g) => g.startsWith('spoel -')), isTrue);
    });

    testWidgets('komt het loslaten nooit, dan houdt hij na dertig seconden zelf op', (t) async {
      pijlen.opToets(neer(LogicalKeyboardKey.arrowRight));
      await t.pump(const Duration(seconds: 40));
      expect(gedaan.length, lessThanOrEqualTo(kSpoelHoogstens));
      final na = gedaan.length;
      await t.pump(const Duration(seconds: 5));
      expect(gedaan.length, na);
    });

    testWidgets('andere toetsen laat hij door; een vergeten toets wisselt niets bij loslaten', (t) async {
      expect(pijlen.opToets(neer(LogicalKeyboardKey.arrowUp)), KeyEventResult.ignored);
      pijlen.opToets(neer(LogicalKeyboardKey.arrowRight));
      pijlen.vergeet();
      expect(pijlen.opToets(los(LogicalKeyboardKey.arrowRight)), KeyEventResult.ignored);
      await t.pump(const Duration(seconds: 1));
      expect(gedaan, isEmpty);
    });

    test('de ±10-knoppen zijn weg; Nu speelt gebruikt de pijlen; alleen de hoes licht op', () {
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(main, isNot(contains('Icons.replay_10_rounded')));
      expect(main, isNot(contains('Icons.forward_10_rounded')));
      expect(main, contains('    return _spoelPijlen.opToets(e);'));
      // "De cd in de hoes moet niet selecteerbaar zijn, enkel de hoes voor de achterkant te zien bij
      // dubbele tab" (Saber, 16-10-2026).
      expect(main, contains('      scaleOnFocus: !isTv,\n      ringOnFocus: !isTv,'));
      expect(main, contains('                    uitgelicht: isTv && _opHoes,'));
      expect(main, contains('          ? (t == null ? null : () => _okOpHoes(casting ? cast.playPause : p.playPause))'));
      expect(main, contains('      _draai.draai(heeftAchterkant: _achterNu != null);\n      return;'));
    });
  });

  group('na twee minuten stilstand: Nu speelt', () {
    test('alleen als er muziek speelt en er niets over de pagina ligt', () {
      expect(kTvStilstand, const Duration(minutes: 2));
      expect(naarNuSpeeltNaStilstand(stil: const Duration(minutes: 2), speelt: true, bovenaan: true), isTrue);
      expect(naarNuSpeeltNaStilstand(stil: const Duration(seconds: 119), speelt: true, bovenaan: true), isFalse);
      expect(naarNuSpeeltNaStilstand(stil: const Duration(minutes: 5), speelt: false, bovenaan: true), isFalse,
          reason: 'stil scherm zonder muziek: Android TV doet het zelf');
      expect(naarNuSpeeltNaStilstand(stil: const Duration(minutes: 5), speelt: true, bovenaan: false), isFalse,
          reason: 'een menu, een dialoog of Nu speelt zelf');
    });

    test('mediatoetsen doen gewoon hun werk; aangesloten op het vangnet', () {
      expect(kMediatoetsen, contains(LogicalKeyboardKey.mediaPlayPause));
      expect(kMediatoetsen, isNot(contains(LogicalKeyboardKey.select)));
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      expect(main, contains('    if (isTv && mounted && _tvStilWekker(e)) return true;'));
      expect(main, contains("_stilKlok = Timer.periodic(const Duration(seconds: 10), (_) => _kijkStilstand());"));
    });
  });

  test('een lange genrelijst breekt tussen zijn woorden, een kort feit blijft heel', () {
    // Op de Shield: "Compilation Electronic MoS; House; Eurodance; Br|eakbeat".
    expect(kopFeitVast('2 nummers'), '2 nummers');
    expect(kopFeitVast('Variété française'), 'Variété française');
    const lang = 'Compilation Electronic MoS; House; Eurodance; Breakbeat';
    expect(kopFeitVast(lang), lang);
  });

  test('het menu tekent zijn selectie boven de vulling van het glas', () {
    final menu = File('lib/ui/itemmenu.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(menu, contains('child: Material(type: MaterialType.transparency, child: ItemMenuBlad(menu: menu)),'),
        reason: 'de regels zijn InkWells: zonder dit lag hun selectie onder de vulling, onzichtbaar');
  });

  test('kaarten groeien een beetje, met de schaduw van een hoes; tegeltitels twee regels', () {
    expect(kTvKaartGroei, inInclusiveRange(1.02, 1.05));
    final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(main, contains('      focusScale: kTvKaartGroei,\n      ringOnFocus: false,'));
  });
}
