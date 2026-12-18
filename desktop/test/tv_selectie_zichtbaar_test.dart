/// Op de tv zie je altijd waar je staat, en links en rechts blijven in de rij.
///
/// Saber, 18-12-2026: alle schermen van de Shield nagelopen met de pijlen. Gevonden op het toestel zelf:
///  * op een albumpagina ging de selectie met omhoog naar een knop ACHTER het zwevende menu, zonder dat de pagina
///    meeschoof; rechts sprong daarna ongemerkt op ▶ van nummer 1;
///  * rechts voorbij de laatste artiest landde op een genre boven beeld, en OK filterde dan zonder dat je het zag;
///  * snel omhoog: de selectie was even buiten beeld, het vangnet hield haar voor kwijt en zette haar in het menu;
///  * na Terug naar Start, en in een venster dat net openging, stond er nergens een selectie.
library;

import 'dart:io';

import 'package:debridmusic/navigatie.dart';
import 'package:debridmusic/tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Zo hoog als het zwevende menu op de Shield.
const _balk = 76.0;

final _inhoud = <FocusNode>[];

/// Zoals de schil: het menu zweeft over de pagina, omhoog en omlaag via [tvPijlStap], links en rechts via [tvOpzij].
Widget _schil(Widget pagina, {FocusScopeNode? scope}) => MaterialApp(
      builder: (_, k) => TvSelectieWacht(
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(requestFocusCallback: tvFocusZonderSprong),
          child: Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, e) => tvOpzij(e), child: k!),
        ),
      ),
      home: Scaffold(
        body: BalkRuimte(
          hoogte: _balk,
          child: FocusScope(
            node: scope,
            onKeyEvent: (_, e) {
              final r = switch (e.logicalKey) {
                LogicalKeyboardKey.arrowDown => TraversalDirection.down,
                LogicalKeyboardKey.arrowUp => TraversalDirection.up,
                _ => null,
              };
              if (r == null || e is! KeyDownEvent) return KeyEventResult.ignored;
              final hier = FocusManager.instance.primaryFocus!;
              return tvPijlStap(hier, r) || tvSchuifVerder(hier, r) ? KeyEventResult.handled : KeyEventResult.ignored;
            },
            child: pagina,
          ),
        ),
      ),
    );

String get _hier => FocusManager.instance.primaryFocus!.debugLabel ?? '?';
Rect get _vak => FocusManager.instance.primaryFocus!.rect;

void main() {
  setUp(() => setTvModeForTest(true));
  tearDown(() {
    setTvModeForTest(false);
    for (final n in _inhoud) {
      n.dispose();
    }
    _inhoud.clear();
  });

  FocusNode knoop(String naam) => _inhoud.firstWhere((n) => n.debugLabel == naam, orElse: () {
        final n = FocusNode(debugLabel: naam);
        _inhoud.add(n);
        return n;
      });
  Widget knop(String naam, {double breed = 100, double hoog = 40}) =>
      Focus(focusNode: knoop(naam), child: SizedBox(width: breed, height: hoog));

  Future<void> maat(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
  }

  Future<void> druk(WidgetTester t, LogicalKeyboardKey k, [int n = 1]) async {
    for (var i = 0; i < n; i++) {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }
  }

  group('links en rechts blijven in de rij', () {
    Widget artiesten() => ListView(children: [
          const SizedBox(height: 90),
          Row(children: [for (var i = 0; i < 6; i++) knop('genre $i', breed: 150, hoog: 36)]),
          const SizedBox(height: 40),
          for (var r = 0; r < 4; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Row(children: [for (var i = 0; i < 5; i++) knop('tegel $r.$i', breed: 150, hoog: 180)]),
            ),
        ]);

    testWidgets('DE KERN: rechts voorbij de laatste tegel blijft staan', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(artiesten()));
      knoop('tegel 2.4').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'tegel 2.4', reason: 'op de Shield sprong hij naar een genre boven beeld');
    });

    testWidgets('links voor de eerste tegel blijft staan, en in de rij gaat het gewoon verder', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(artiesten()));
      knoop('tegel 1.1').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowLeft);
      expect(_hier, 'tegel 1.0');
      await druk(t, LogicalKeyboardKey.arrowLeft);
      expect(_hier, 'tegel 1.0');
      await druk(t, LogicalKeyboardKey.arrowRight, 2);
      expect(_hier, 'tegel 1.2');
    });

    testWidgets('DE KERN: van een knop boven de nummers kom je met rechts niet op ▶ van nummer 1', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(ListView(children: [
        const SizedBox(height: 120),
        Row(children: [knop('Bronnen voor album', breed: 200)]),
        const SizedBox(height: 60),
        Row(children: [const SizedBox(width: 500), knop('speel 1', breed: 48, hoog: 48)]),
        const SizedBox(height: 900),
      ])));
      knoop('Bronnen voor album').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'Bronnen voor album');
    });

    testWidgets('een kolom ernaast is wel te bereiken, ook als wat erin staat hoger begint', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(Row(children: [
        SizedBox(width: 300, child: ListView(children: [for (var i = 0; i < 8; i++) knop('links $i', hoog: 60)])),
        SizedBox(width: 600, child: ListView(children: [const SizedBox(height: 10), knop('rechts 0', hoog: 50)])),
      ])));
      knoop('links 5').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'rechts 0');
      await druk(t, LogicalKeyboardKey.arrowLeft);
      expect(_hier, startsWith('links'));
    });

    testWidgets('snel rechts in een rij die nog gebouwd wordt: elke druk telt', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(ListView(children: [
        const SizedBox(height: 100),
        SizedBox(
          height: 200,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: 40,
            itemBuilder: (_, i) => Pressable(
              key: ValueKey('hoes $i'),
              focusNode: knoop('hoes $i'),
              ringOnFocus: false,
              onPressed: () {},
              child: const SizedBox(width: 150, height: 180),
            ),
          ),
        ),
        Row(children: [const SizedBox(width: 800), knop('heel ergens anders')]),
      ])));
      knoop('hoes 0').requestFocus();
      await t.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pumpAndSettle();
      expect(_hier, 'hoes 12');
    });

    testWidgets('DE KERN: wie rechts drukt en dan omlaag, komt niet één verder uit in de volgende rij', (t) async {
      await maat(t);
      Widget rij(int r) => SizedBox(
            height: 200,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: 40,
              itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.all(8), child: knop('rij $r tegel $i', breed: 140, hoog: 160)),
            ),
          );
      await t.pumpWidget(_schil(Column(children: [rij(0), rij(1)])));
      // De laatste tegel van rij 0 die al bestaat.
      final i = _inhoud.where((n) => n.debugLabel!.startsWith('rij 0 ') && n.context != null).length - 1;
      knoop('rij 0 tegel $i').requestFocus();
      await t.pump();
      // De volgende tegel bestaat nog niet: deze druk wacht erop.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      knoop('rij 1 tegel 0').requestFocus();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(_hier, 'rij 1 tegel 0', reason: 'de wachtende stap hoorde bij de rij erboven');
    });

    testWidgets('in een tekstveld verzetten links en rechts gewoon de cursor', (t) async {
      await maat(t);
      final c = TextEditingController(text: 'sade');
      addTearDown(c.dispose);
      await t.pumpWidget(_schil(Column(children: [
        const SizedBox(height: 90),
        Row(children: [SizedBox(width: 300, child: TextField(controller: c, autofocus: true)), knop('Zoek')]),
      ])));
      await t.pumpAndSettle();
      c.selection = const TextSelection.collapsed(offset: 4);
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowLeft);
      expect(c.selection.baseOffset, 3);
    });
  });

  group('wat de selectie heeft, staat nooit achter het menu', () {
    Widget album() => ListView(children: [
          const SizedBox(height: 200),
          Row(children: [knop('Bronnen'), knop('Hart')]),
          const SizedBox(height: 200),
          for (var i = 1; i < 20; i++) knop('nummer $i', breed: 800, hoog: 60),
        ]);

    testWidgets('DE KERN: omhoog naar een knop achter het menu schuift de pagina mee', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(album()));
      knoop('nummer 1').requestFocus();
      await t.pumpAndSettle();
      final pagina = Scrollable.of(knoop('nummer 1').context!).position;
      pagina.jumpTo(210);
      await t.pumpAndSettle();
      expect(knoop('Bronnen').rect.bottom, lessThan(_balk), reason: 'de knop staat nu achter het menu');
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, isIn(['Bronnen', 'Hart']));
      expect(_vak.top, greaterThanOrEqualTo(_balk), reason: 'en is na de stap te zien');
    });

    testWidgets('dicht bij het begin gaat de pagina helemaal naar boven', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(ListView(children: [
        const SizedBox(height: 120),
        knop('Terug'),
        const SizedBox(height: 260),
        for (var i = 1; i < 20; i++) knop('nummer $i', breed: 800, hoog: 60),
      ])));
      knoop('nummer 1').requestFocus();
      await t.pumpAndSettle();
      final pagina = Scrollable.of(knoop('nummer 1').context!).position..jumpTo(150);
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, 'Terug');
      expect(pagina.pixels, 0, reason: 'de titel erboven hoort er dan ook bij te staan');
    });

    test('de stand die erbij hoort: staan blijven, net genoeg schuiven, of helemaal terug', () {
      double doel(double nu, {double boven = 300, double onder = 100, bool terug = true}) => inZichtDoel(
          nu: nu, bovenrand: boven, onderrand: onder, min: 0, max: 900, helemaalTerug: terug, lucht: 16);
      expect(doel(200), 200, reason: 'al te zien');
      expect(doel(50), 100, reason: 'stond onder de onderrand');
      expect(doel(400), 284, reason: 'stond achter het menu, en bovenaan past hij niet meer in beeld');
      expect(doel(400, onder: -20), 0, reason: 'past ook met de pagina helemaal bovenaan');
      expect(doel(400, onder: -20, terug: false), 284);
      expect(doel(50, boven: 200, onder: 500), 200, reason: 'hoger dan het beeld: de bovenkant telt');
    });

    testWidgets('naar het menu: de pagina gaat terug naar haar begin', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(album()));
      knoop('nummer 1').requestFocus();
      await t.pumpAndSettle();
      final pagina = Scrollable.of(knoop('nummer 1').context!).position..jumpTo(140);
      tvNaarBegin(knoop('nummer 1'));
      await t.pumpAndSettle();
      expect(pagina.pixels, 0);
    });

    testWidgets('ook als de selectie er zonder pijl komt (uit het menu, na Terug)', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(album()));
      await t.pumpAndSettle();
      Scrollable.of(knoop('Bronnen').context!).position.jumpTo(170);
      await t.pumpAndSettle();
      knoop('Bronnen').requestFocus();
      await t.pumpAndSettle();
      expect(_vak.top, greaterThanOrEqualTo(_balk));
    });

    testWidgets('wat al te zien is, laat de pagina staan', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(album()));
      knoop('nummer 1').requestFocus();
      await t.pumpAndSettle();
      final pagina = Scrollable.of(knoop('nummer 1').context!).position..jumpTo(250);
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'nummer 2');
      expect(pagina.pixels, 250);
    });
  });

  group('omlaag landt op de regel en niet op een knop erin', () {
    Widget favorieten() => _schil(ListView(children: [
          const SizedBox(height: 90),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [knop('Shuffle alles', breed: 170)]),
          const SizedBox(height: 20),
          for (var i = 1; i < 6; i++)
            Focus(
              focusNode: knoop('nummer $i'),
              child: SizedBox(
                width: 860,
                height: 60,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [knop('hart $i', breed: 48, hoog: 48)]),
              ),
            ),
        ]));

    testWidgets('DE KERN: van "Shuffle alles" op het nummer, niet op het hartje', (t) async {
      await maat(t);
      await t.pumpWidget(favorieten());
      knoop('Shuffle alles').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'nummer 1', reason: 'één OK op het hartje en het is geen favoriet meer');
      await druk(t, LogicalKeyboardKey.arrowDown, 2);
      expect(_hier, 'nummer 3');
    });

    testWidgets('van hartje naar hartje blijf je in je kolom', (t) async {
      await maat(t);
      await t.pumpWidget(favorieten());
      knoop('nummer 2').requestFocus();
      await t.pumpAndSettle();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'hart 2');
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'hart 3');
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, 'hart 2');
    });
  });

  group('de selectie is niet kwijt als de pagina nog naar haar toe schuift', () {
    testWidgets('DE KERN: een rij buiten beeld in de pagina zelf is onderweg', (t) async {
      await maat(t);
      await t.pumpWidget(_schil(ListView(children: [
        const SizedBox(height: 100),
        for (var i = 0; i < 12; i++) knop('rij $i', breed: 800, hoog: 80),
      ])));
      knoop('rij 4').requestFocus();
      await t.pumpAndSettle();
      Scrollable.of(knoop('rij 4').context!).position.jumpTo(440);
      await t.pump();
      FocusNode n = knoop('rij 3');
      expect(n.rect.bottom, lessThan(0), reason: 'boven beeld');
      expect(tvOnderweg(n), isTrue);
      n = FocusNode(debugLabel: 'nergens');
      _inhoud.add(n);
      expect(tvOnderweg(n), isFalse, reason: 'staat in geen enkele pagina');
    });

    testWidgets('een pagina die onder een andere ligt, telt niet', (t) async {
      await maat(t);
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
          navigatorKey: nav,
          home: Scaffold(body: ListView(children: [for (var i = 0; i < 12; i++) knop('onder $i', hoog: 80)]))));
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('erboven'))));
      await t.pumpAndSettle();
      expect(tvOnderweg(knoop('onder 2')), isFalse);
    });
  });

  group('er staat altijd ergens een selectie', () {
    testWidgets('DE KERN: een venster dat opent zonder selectie krijgt er een', (t) async {
      await maat(t);
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        builder: (_, k) => TvSelectieWacht(child: k!),
        home: Scaffold(body: knop('pagina')),
      ));
      knoop('pagina').requestFocus();
      await t.pump();
      nav.currentState!.push(DialogRoute<void>(
          context: nav.currentContext!,
          builder: (_) => Dialog(child: Column(children: [knop('eerste'), knop('tweede')]))));
      await t.pumpAndSettle();
      await t.pump(kTvSelectieNa);
      await t.pump();
      expect(_hier, 'eerste');
    });

    testWidgets('wat zelf al kiest waar de selectie begint, blijft zo', (t) async {
      await maat(t);
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        builder: (_, k) => TvSelectieWacht(child: k!),
        home: const Scaffold(),
      ));
      nav.currentState!.push(DialogRoute<void>(
          context: nav.currentContext!,
          builder: (_) => Dialog(
                  child: Column(children: [
                knop('Weggooien'),
                Focus(focusNode: knoop('Nee'), autofocus: true, child: const SizedBox(width: 90, height: 40)),
              ]))));
      await t.pumpAndSettle();
      await t.pump(kTvSelectieNa);
      await t.pump();
      expect(_hier, 'Nee');
    });
  });

  group('uit een tekstveld raak je altijd weg', () {
    // Shield, 18-12-2026 (3.9.820): in het zoekvenster haalde Terug je uit het veld, en 350 ms later zette de wacht je er
    // weer in, want het veld staat bovenaan. Het toetsenbord ging dicht en open, en het venster sloot nooit.
    Future<(GlobalKey<NavigatorState>, FocusNode)> venster(WidgetTester t, List<Widget> eronder) async {
      await maat(t);
      final nav = GlobalKey<NavigatorState>(), veld = FocusNode(debugLabel: 'veld');
      addTearDown(veld.dispose);
      await t.pumpWidget(TvTextFieldEscape(
        child: MaterialApp(
          navigatorKey: nav,
          builder: (_, k) => TvSelectieWacht(child: k!),
          home: Scaffold(body: knop('pagina')),
        ),
      ));
      nav.currentState!.push(DialogRoute<void>(
          context: nav.currentContext!,
          builder: (_) => Dialog(
              child: Column(
                  mainAxisSize: MainAxisSize.min, children: [TextField(focusNode: veld, autofocus: true), ...eronder]))));
      await t.pumpAndSettle();
      expect(veld.hasFocus, isTrue, reason: 'anders bewijst deze toets niets');
      return (nav, veld);
    }

    Future<void> terug(WidgetTester t) async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.pump(kTvSelectieNa);
      await t.pumpAndSettle();
    }

    testWidgets('DE KERN: Terug gaat naar het eerste dat geen tekstveld is, en nog eens Terug sluit', (t) async {
      final (nav, veld) = await venster(t, [knop('Annuleren'), knop('Zoeken')]);
      await terug(t);
      expect(veld.hasFocus, isFalse, reason: 'anders gaat het toetsenbord weer open');
      expect(_hier, 'Annuleren');
      expect(nav.currentState!.canPop(), isTrue, reason: 'de eerste keer alleen uit het veld: daar staat wat je typte');
      await terug(t);
      expect(nav.currentState!.canPop(), isFalse);
    });

    testWidgets('staat er alleen een tekstveld, dan krijgt niets de selectie en sluit Terug ook', (t) async {
      final (nav, veld) = await venster(t, const []);
      await terug(t);
      expect(veld.hasFocus, isFalse);
      await terug(t);
      expect(nav.currentState!.canPop(), isFalse);
    });
  });

  group('aangesloten in de app', () {
    final main = File('lib/main.dart').readAsStringSync();
    test('de wacht en links/rechts staan om de hele app', () {
      expect(main, contains('onKeyEvent: (_, e) => tvOpzij(e)'));
      expect(main, contains('TvSelectieWacht('));
    });
    test('het vangnet laat een selectie die onderweg is met rust', () {
      final stuk = main.substring(main.indexOf('bool _tvVangnet(KeyEvent e)'));
      expect(stuk.substring(0, 2600), contains('tvOnderweg(hier)'));
    });
    test('wie het menu bereikt, ziet de pagina weer vanaf het begin', () {
      expect(main, contains('if (identical(scope, _tvBalk) && _tvInhoud.hasFocus && hier != null) tvNaarBegin(hier);'));
    });
    test('Verzamelingen pakt de selectie niet af van het menu', () {
      final stuk = main.substring(main.indexOf("key: const ValueKey('verzameling-nieuw')"));
      expect(stuk.substring(0, 200), isNot(contains('autofocus')));
    });
    test('Terug naar Start zet de selectie op Start in het menu', () {
      final stuk = main.substring(main.indexOf('case TerugActie.naarStart:'));
      expect(stuk.substring(0, 500), contains('_tvNaarTabblad()'));
    });
  });
}
