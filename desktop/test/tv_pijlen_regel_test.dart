/// Met de pijlen op de tv slaat niets over, en aan elke knop kom je.
///
/// Saber, 17-12-2026: "Als ik neerwaarts navigeer bij albums pakt hij nooit de eerste album maar de derde of soms vierde"
/// en "veel nog te bekijken op shield tv interface!!". Bij het nalopen van alle schermen:
///  * in een verzameling sprong omlaag over de stijlen ("Alles", "Frans 15") heen;
///  * bij een online album kwam je met rechts niet aan voorproef, speel en download, want die staan ín de regel;
///  * bij de DSP zette elke omlaag de preamp 0,2 dB lager, en je kwam er niet meer uit.
library;

import 'dart:io';

import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/tv_rij.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pijlen zoals in de schil: omhoog en omlaag via [tvPijlStap], rechts via [tvRegelIn], de rest via Flutter.
Widget _schil(Widget kind) => MaterialApp(
      builder: (context, k) =>
          Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, e) => tvRegelIn(e), child: k!),
      home: Scaffold(
        body: FocusScope(
          onKeyEvent: (_, e) {
            final r = e.logicalKey == LogicalKeyboardKey.arrowDown
                ? TraversalDirection.down
                : e.logicalKey == LogicalKeyboardKey.arrowUp
                    ? TraversalDirection.up
                    : null;
            if (r == null || e is! KeyDownEvent) return KeyEventResult.ignored;
            return tvPijlStap(FocusManager.instance.primaryFocus!, r) ? KeyEventResult.handled : KeyEventResult.ignored;
          },
          child: kind,
        ),
      ),
    );

String get _hier => FocusManager.instance.primaryFocus!.debugLabel ?? '?';

void main() {
  setUp(() => setTvModeForTest(true));
  tearDown(() => setTvModeForTest(false));

  final knopen = <FocusNode>[];
  FocusNode maak(String naam) {
    final n = FocusNode(debugLabel: naam);
    knopen.add(n);
    return n;
  }

  tearDown(() {
    for (final n in knopen) {
      n.dispose();
    }
    knopen.clear();
  });

  Future<void> druk(WidgetTester t, LogicalKeyboardKey k, [int n = 1]) async {
    for (var i = 0; i < n; i++) {
      await t.sendKeyEvent(k);
      await t.pump();
    }
  }

  Widget knop(String naam, {double breed = 100, double hoog = 40}) => Focus(
      focusNode: knopen.firstWhere((n) => n.debugLabel == naam, orElse: () => maak(naam)),
      child: SizedBox(width: breed, height: hoog));

  group('een raster tegels onder een knop (Verzamelingen, 17-12-2026)', () {
    /// "Nieuwe verzameling" boven de derde kolom, en vier kolommen tegels.
    Widget raster() {
      final lijst = CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(padding: const EdgeInsets.only(left: 430), child: knop('nieuw')))),
        SliverGrid.count(
          crossAxisCount: 4,
          mainAxisSpacing: 20,
          crossAxisSpacing: 20,
          children: [for (var i = 0; i < 12; i++) knop('tegel $i')],
        ),
        SliverToBoxAdapter(child: knop('slot', breed: 800)),
      ]);
      return _schil(lijst);
    }

    Future<void> begin(WidgetTester t) async {
      await t.pumpWidget(raster());
      knopen.firstWhere((n) => n.debugLabel == 'nieuw').requestFocus();
      await t.pump();
    }

    testWidgets('DE KERN: omlaag van de knop in het midden landt op de eerste tegel', (t) async {
      await begin(t);
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'tegel 0');
    });

    testWidgets('binnen het raster blijf je in je kolom', (t) async {
      await begin(t);
      await druk(t, LogicalKeyboardKey.arrowDown);
      await druk(t, LogicalKeyboardKey.arrowRight, 2);
      expect(_hier, 'tegel 2');
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'tegel 6');
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, 'tegel 2');
    });

    testWidgets('eruit en er weer in: waar je het laatst stond (Saber, 16-10-2026)', (t) async {
      await begin(t);
      await druk(t, LogicalKeyboardKey.arrowDown);
      await druk(t, LogicalKeyboardKey.arrowRight);
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, 'nieuw');
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'tegel 1');
    });
  });

  group('omlaag en omhoog slaan geen rij over', () {
    /// Zoals een verzameling: rechts "Artiesten", daaronder links de stijlen, daaronder de tegels.
    Widget verzameling() => _schil(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(left: 330), child: knop('Artiesten')),
          const SizedBox(height: 10),
          TvRij(child: Row(children: [knop('Alles', breed: 60), const SizedBox(width: 8), knop('Frans', breed: 90)])),
          const SizedBox(height: 10),
          Row(children: [for (var i = 1; i <= 5; i++) knop('artiest $i', breed: 150, hoog: 150)]),
        ]));

    testWidgets('DE KERN: van "Artiesten" omlaag op de eerste stijl, en weer terug', (t) async {
      await t.pumpWidget(verzameling());
      knopen.firstWhere((n) => n.debugLabel == 'Artiesten').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'Alles');
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'artiest 1');
      await druk(t, LogicalKeyboardKey.arrowUp, 2);
      expect(_hier, 'Artiesten');
    });

    testWidgets('ook omhoog van een tegel ver rechts', (t) async {
      await t.pumpWidget(verzameling());
      knopen.firstWhere((n) => n.debugLabel == 'artiest 3').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, isIn(['Alles', 'Frans']));
    });

    testWidgets('een rij die al opzij geschoven staat: op de eerste hoes in beeld, niet op een die links klaarligt',
        (t) async {
      final schuif = ScrollController(initialScrollOffset: 330);
      addTearDown(schuif.dispose);
      await t.pumpWidget(_schil(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        knop('kop'),
        TvRij(
          child: SizedBox(
            height: 120,
            child: ListView(
                controller: schuif,
                scrollDirection: Axis.horizontal,
                children: [for (var i = 0; i < 12; i++) knop('hoes $i', breed: 110, hoog: 120)]),
          ),
        ),
      ])));
      knopen.firstWhere((n) => n.debugLabel == 'kop').requestFocus();
      await t.pump();
      expect(knopen.any((n) => n.debugLabel == 'hoes 1' && n.context != null), isTrue, reason: 'die ligt er links klaar');
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'hoes 3');
    });

    testWidgets('een rij die weg is, doet niet meer mee', (t) async {
      await t.pumpWidget(verzameling());
      expect(tvRijen, hasLength(1));
      await t.pumpWidget(const SizedBox());
      expect(tvRijen, isEmpty);
    });
  });

  group('een regel met knoppen erin', () {
    Widget regel(int i, {bool metKnoppen = true}) => Focus(
          focusNode: knopen.firstWhere((n) => n.debugLabel == 'regel $i', orElse: () => maak('regel $i')),
          child: SizedBox(
            width: 800,
            height: 52,
            child: Row(children: [
              const Spacer(),
              if (metKnoppen) for (final k in ['proef', 'speel', 'haal']) knop('$k $i', breed: 48),
            ]),
          ),
        );
    Widget lijst() => _schil(Column(children: [regel(1), regel(2), regel(3, metKnoppen: false), regel(4)]));

    testWidgets('DE KERN: rechts gaat van de regel naar zijn knoppen, links weer terug', (t) async {
      await t.pumpWidget(lijst());
      knopen.firstWhere((n) => n.debugLabel == 'regel 1').requestFocus();
      await t.pump();
      final weg = <String>[];
      for (var i = 0; i < 4; i++) {
        await druk(t, LogicalKeyboardKey.arrowRight);
        weg.add(_hier);
      }
      expect(weg, ['proef 1', 'speel 1', 'haal 1', 'haal 1']);
      await druk(t, LogicalKeyboardKey.arrowLeft, 3);
      expect(_hier, 'regel 1');
    });

    testWidgets('omlaag en omhoog blijven op dezelfde knop', (t) async {
      await t.pumpWidget(lijst());
      knopen.firstWhere((n) => n.debugLabel == 'haal 1').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'haal 2');
      await druk(t, LogicalKeyboardKey.arrowUp);
      expect(_hier, 'haal 1');
      await druk(t, LogicalKeyboardKey.arrowDown, 2);
      expect(_hier, 'regel 3', reason: 'een nummer dat je al hebt, heeft die knoppen niet');
    });

    testWidgets('van regel naar regel blijf je op de regel', (t) async {
      await t.pumpWidget(lijst());
      knopen.firstWhere((n) => n.debugLabel == 'regel 1').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowDown);
      expect(_hier, 'regel 2');
    });

    testWidgets('een tegel met een knop erop is geen regel, en buiten een tv verandert er niets', (t) async {
      Widget tegel() => _schil(Row(children: [
            Focus(
                focusNode: knopen.firstWhere((n) => n.debugLabel == 'tegel', orElse: () => maak('tegel')),
                child: SizedBox(width: 150, height: 150, child: Align(child: knop('oortje', breed: 30)))),
          ]));
      await t.pumpWidget(tegel());
      knopen.firstWhere((n) => n.debugLabel == 'tegel').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'tegel');

      setTvModeForTest(false);
      await t.pumpWidget(lijst());
      knopen.firstWhere((n) => n.debugLabel == 'regel 1').requestFocus();
      await t.pump();
      await druk(t, LogicalKeyboardKey.arrowRight);
      expect(_hier, 'regel 1');
    });
  });

  testWidgets('een schuif: links en rechts verzetten hem, omhoog en omlaag gaan verder', (t) async {
    var v = 50.0;
    await t.pumpWidget(_schil(StatefulBuilder(
      builder: (context, zet) => Column(children: [
        knop('boven'),
        schuifOpTv(context, Slider(value: v, max: 100, divisions: 100, onChanged: (x) => zet(() => v = x))),
        knop('onder'),
      ]),
    )));
    knopen.firstWhere((n) => n.debugLabel == 'boven').requestFocus();
    await t.pump();
    await druk(t, LogicalKeyboardKey.arrowDown);
    await druk(t, LogicalKeyboardKey.arrowRight);
    expect(v, greaterThan(50));
    final na = v;
    await druk(t, LogicalKeyboardKey.arrowDown);
    expect(_hier, 'onder');
    expect(v, na, reason: 'omlaag verzet niets');
  });

  test('aangesloten: elke schuif die je op een tv kunt kiezen, gaat door schuifOpTv', () {
    for (final pad in ['lib/main.dart', 'lib/dsp_scherm.dart', 'lib/ui/ai_lijst_scherm.dart']) {
      final regels = File(pad).readAsStringSync().replaceAll('\r\n', '\n').split('\n');
      for (var i = 0; i < regels.length; i++) {
        if (!RegExp(r'(^|[^A-Za-z_])Slider\($|(^|[^A-Za-z_])Slider\(v').hasMatch(regels[i])) continue;
        final om = regels.sublist(i < 3 ? 0 : i - 3, i + 1).join('\n');
        final goed = om.contains('schuifOpTv(') || om.contains('_maybeFocusable(') || om.contains('final schuif = Slider(');
        // Het volume van een speaker heeft op een tv knoppen in plaats van een schuif.
        final geenTv = om.contains('thumbColor: kFel,') && regels[i].contains('onChanged: _naar');
        expect(goed || geenTv, isTrue, reason: '$pad:${i + 1} ${regels[i].trim()}');
      }
    }
    expect(File('lib/main.dart').readAsStringSync(), contains('onKeyEvent: (_, e) => tvRegelIn(e)'));
  });
}
