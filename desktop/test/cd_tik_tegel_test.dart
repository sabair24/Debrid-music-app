// De tegels in Albums en in de discografie op een aanraakscherm: één tik haalt de cd uit de hoes, de tweede opent het album
// (Saber, 02-01-2027: "ja" op "ook bij de tegels in Albums en in de discografie?"). Met een muis komt
// de cd eruit bij het aanwijzen, en op een tv blijft alles zoals het was.
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/disco_tegel.dart';
import 'package:debridmusic/ui/draaihoes.dart';
import 'package:debridmusic/ui/tegel.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _maat = 150.0;
const _albums = 'Albums', _disco = 'discografie';

void main() {
  late List<String> open, omgedraaid, gespeeld, geladen;

  Widget tegel(String soort, String naam, {bool cd = true}) {
    Widget schijf(double m) => SizedBox.square(key: ValueKey('cd-$naam'), dimension: m, child: const ColoredBox(color: Colors.grey));
    Widget vak(double m) => SizedBox.square(key: ValueKey('hoes-$naam'), dimension: m, child: const ColoredBox(color: Colors.teal));
    Future<Uint8List?> laad() async {
      geladen.add(naam);
      return null;
    }

    return SizedBox(
      width: _maat,
      height: _maat * 1.5,
      child: soort == _albums
          ? AlbumTegel(
              hoes: vak,
              titel: naam,
              onTap: () => open.add(naam),
              draaibaar: true,
              achterkant: () async {
                omgedraaid.add(naam);
                return null;
              },
              voorladen: laad,
              schijf: cd ? schijf : null,
              onAfspelen: () => gespeeld.add(naam),
            )
          : DiscoTegel(
              hoes: vak,
              titel: naam,
              onder: '1997',
              onTap: () => open.add(naam),
              voorladen: laad,
              schijf: cd ? schijf : null,
            ),
    );
  }

  Future<void> bouw(WidgetTester t, String soort, {bool cd = true}) async {
    open = [];
    omgedraaid = [];
    gespeeld = [];
    geladen = [];
    t.view.physicalSize = const Size(411, 891);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          Wrap(spacing: 20, children: [tegel(soort, 'A', cd: cd), tegel(soort, 'B', cd: cd)]),
          const SizedBox(height: 2000),
        ]),
      ),
    ));
    await t.pump();
  }

  /// Het midden van de hoes: de tekst eronder is een andere plek.
  Offset hoes(WidgetTester t, String naam) =>
      t.getTopLeft(find.byWidgetPredicate((w) => (w is AlbumTegel && w.titel == naam) || (w is DiscoTegel && w.titel == naam))) +
      const Offset(_maat / 2, _maat / 2);

  bool buiten(WidgetTester t, String naam) {
    final cd = find.byKey(ValueKey('cd-$naam'));
    if (cd.evaluate().isEmpty) return false;
    final zichtbaar = t.widgetList<Visibility>(find.ancestor(of: cd, matching: find.byType(Visibility))).every((v) => v.visible);
    return zichtbaar && t.getCenter(cd).dx > hoes(t, naam).dx + _maat * .08;
  }

  Future<void> tik(WidgetTester t, String naam) async {
    await t.tapAt(hoes(t, naam));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
  }

  for (final soort in [_albums, _disco]) {
    group(soort, () {
      testWidgets('één tik: de cd komt eruit, en het album gaat niet open', (t) async {
        await bouw(t, soort);
        await tik(t, 'A');
        expect(open, isEmpty, reason: 'één tik opende het album');
        expect(buiten(t, 'A'), isTrue);
        expect(buiten(t, 'B'), isFalse);
      });

      testWidgets('twee snelle tikken: het album gaat open, één keer, en de hoes draait niet om', (t) async {
        await bouw(t, soort);
        await t.tapAt(hoes(t, 'A'));
        await t.pump(const Duration(milliseconds: 120));
        await t.tapAt(hoes(t, 'A'));
        await t.pump();
        expect(open, ['A'], reason: 'de tweede tik hoort meteen te openen');
        await t.pumpAndSettle(const Duration(milliseconds: 600));
        expect(open, ['A']);
        expect(omgedraaid, isEmpty);
      });

      testWidgets('een rustige tweede tik opent ook, en daarna zit de cd weer in de hoes', (t) async {
        await bouw(t, soort);
        await tik(t, 'A');
        await t.pump(const Duration(seconds: 3));
        await t.tapAt(hoes(t, 'A'));
        await t.pump();
        expect(open, ['A']);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(buiten(t, 'A'), isFalse);
        await tik(t, 'A');
        expect(open, ['A'], reason: 'na het teruggaan begint het opnieuw');
        expect(buiten(t, 'A'), isTrue);
      });

      testWidgets('een andere plaat aantikken: die cd eruit, de vorige terug', (t) async {
        await bouw(t, soort);
        await tik(t, 'A');
        await tik(t, 'B');
        expect(open, isEmpty);
        expect(buiten(t, 'A'), isFalse);
        expect(buiten(t, 'B'), isTrue);
      });

      testWidgets('schuiven haalt geen cd uit de hoes', (t) async {
        await bouw(t, soort);
        await t.dragFrom(hoes(t, 'A'), const Offset(0, -60));
        await t.pumpAndSettle();
        expect(geladen, isEmpty, reason: 'van elke tegel waar je vinger over schuift de scans lezen kost geheugen');
        expect(buiten(t, 'A'), isFalse);
        expect(open, isEmpty);
      });

      testWidgets('de scans worden gelezen voor de cd uitschuift', (t) async {
        await bouw(t, soort);
        await tik(t, 'A');
        expect(geladen, ['A']);
      });

      testWidgets('zonder cd opent één tik, zoals altijd', (t) async {
        await bouw(t, soort, cd: false);
        await tik(t, 'A');
        expect(open, ['A']);
      });

      testWidgets('met een muis opent één klik', (t) async {
        await bouw(t, soort);
        await t.tapAt(hoes(t, 'A'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle(const Duration(milliseconds: 250));
        expect(open, ['A']);
      });

      testWidgets('een schermlezer opent meteen: die ziet geen cd', (t) async {
        final s = t.ensureSemantics();
        await bouw(t, soort);
        t.semantics.tap(find.semantics.byAction(SemanticsAction.tap).first);
        await t.pump(const Duration(milliseconds: 300));
        expect(open, ['A']);
        await t.pumpAndSettle();
        s.dispose();
      });

      testWidgets('op een tv verandert er niets', (t) async {
        setTvModeForTest(true);
        addTearDown(() => setTvModeForTest(false));
        await bouw(t, soort);
        await tik(t, 'A');
        expect(open, ['A']);
        expect(buiten(t, 'A'), isFalse);
      });
    });
  }

  testWidgets('een vinger krijgt geen afspeelknop onder zijn tweede tik', (t) async {
    await bouw(t, _albums);
    await tik(t, 'A');
    // Rechtsonder op de hoes, waar met een muis de afspeelknop verschijnt.
    final hoek = hoes(t, 'A') + const Offset(_maat * .2, _maat * .28);
    await t.tapAt(hoek);
    await t.pumpAndSettle(const Duration(milliseconds: 600));
    expect(gespeeld, isEmpty);
    expect(open, ['A']);
  });

  for (final soort in [_albums, _disco]) {
    testWidgets('$soort: met een muis komt de cd eruit als je de tegel aanwijst, en gaat hij terug als je weggaat', (t) async {
      await bouw(t, soort);
      final muis = await t.createGesture(kind: PointerDeviceKind.mouse);
      await muis.addPointer(location: const Offset(400, 800));
      addTearDown(muis.removePointer);
      for (final naam in ['A', 'B']) {
        await muis.moveTo(hoes(t, naam));
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle(const Duration(milliseconds: 600));
        expect((buiten(t, 'A'), buiten(t, 'B')), (naam == 'A', naam == 'B'));
      }
      expect(geladen, ['A', 'B'], reason: 'de scans worden gelezen voor de cd uitschuift');
      if (soort == _albums) expect(find.byKey(const ValueKey('tegel-afspelen')).hitTestable(), findsOneWidget);
      await muis.moveTo(const Offset(400, 800));
      await t.pumpAndSettle(const Duration(milliseconds: 600));
      expect((buiten(t, 'A'), buiten(t, 'B')), (false, false));
      expect(open, isEmpty);
    });

    testWidgets('$soort: zonder cd blijft de hoes liggen onder de muis', (t) async {
      await bouw(t, soort, cd: false);
      final muis = await t.createGesture(kind: PointerDeviceKind.mouse);
      await muis.addPointer(location: const Offset(400, 800));
      addTearDown(muis.removePointer);
      final was = t.getCenter(find.byKey(const ValueKey('hoes-A'))).dx;
      await muis.moveTo(hoes(t, 'A'));
      await t.pumpAndSettle(const Duration(milliseconds: 600));
      expect(t.getCenter(find.byKey(const ValueKey('hoes-A'))).dx, closeTo(was, .5));
    });
  }

  testWidgets('zonder cd draaien twee tikken de hoes nog altijd om', (t) async {
    await bouw(t, _albums, cd: false);
    await t.tapAt(hoes(t, 'A'));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(hoes(t, 'A'));
    await t.pumpAndSettle();
    expect(omgedraaid, ['A']);
    expect(open, isEmpty);
    expect(find.byType(DraaiHoes), findsWidgets);
  });
}
