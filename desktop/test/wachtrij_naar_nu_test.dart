// Terug naar wat nu speelt, vanuit de wachtrij (Saber, 11-12-2026: "als ik scroll in de wachtlijst wil ik ook een knop
// waardoor ik naar de nu spelende song direct kan weerkeren, want nu moet ik scrollen en scrol ik er soms over").
import 'dart:io';

import 'package:debridmusic/main.dart' show NaarNuSpeeltKnop, kWachtrijNuHoogte, kWachtrijRegel, nuSpeeltRichting;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Zoals de wachtrij: wat al speelde boven het midden, het spelende nummer als midden, "Hierna" eronder.
Widget _rij(ScrollController rol, {int eerder = 40, int hierna = 300}) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 340,
          height: 700,
          child: Stack(children: [
            Positioned.fill(
              child: CustomScrollView(
                controller: rol,
                center: const ValueKey('nu'),
                slivers: [
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (_, j) => SizedBox(height: kWachtrijRegel, child: Text('eerder $j')),
                      childCount: eerder,
                    ),
                  ),
                  const SliverToBoxAdapter(
                    key: ValueKey('nu'),
                    child: SizedBox(height: kWachtrijNuHoogte, child: Text('NU')),
                  ),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (_, j) => SizedBox(height: kWachtrijRegel, child: Text('hierna $j')),
                      childCount: hierna,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 14, child: Center(child: NaarNuSpeeltKnop(rol: rol))),
          ]),
        ),
      ),
    );

double _zicht(WidgetTester t) =>
    t.widget<AnimatedOpacity>(find.ancestor(of: find.text('Nu speelt'), matching: find.byType(AnimatedOpacity))).opacity;

void main() {
  test('wanneer de knop er is, en welke kant hij op wijst', () {
    expect(nuSpeeltRichting(offset: 0, viewport: 700), isNull, reason: 'het spelende nummer staat bovenaan');
    expect(nuSpeeltRichting(offset: 40, viewport: 700), isNull, reason: 'nog grotendeels in beeld');
    expect(nuSpeeltRichting(offset: 300, viewport: 700), -1, reason: 'je scrolde in "Hierna": het staat erboven');
    expect(nuSpeeltRichting(offset: -300, viewport: 700), isNull, reason: 'een stuk "Eerder gespeeld" erboven: nog in beeld');
    expect(nuSpeeltRichting(offset: -680, viewport: 700), 1, reason: 'ver in "Eerder gespeeld": het staat eronder');
  });

  testWidgets('verschijnt als je in "Hierna" wegscrolt, en brengt je terug', (t) async {
    final rol = ScrollController();
    addTearDown(rol.dispose);
    await t.pumpWidget(_rij(rol));
    expect(_zicht(t), 0, reason: 'bij openen staat wat nu speelt bovenaan: geen knop');
    expect(find.byKey(const ValueKey('wachtrij-naar-nu')).hitTestable(), findsNothing,
        reason: 'onzichtbaar mag hij geen tik opvangen van het nummer eronder');

    await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await t.pumpAndSettle();
    expect(rol.offset, greaterThan(300));
    expect(_zicht(t), 1);
    expect(find.byKey(const ValueKey('wachtrij-naar-nu')).hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(find.text('NU'), findsNothing);

    await t.tap(find.byKey(const ValueKey('wachtrij-naar-nu')));
    await t.pumpAndSettle();
    expect(rol.offset, 0);
    expect(find.text('NU'), findsOneWidget);
    expect(_zicht(t), 0);
  });

  testWidgets('ook vanuit "Eerder gespeeld", met de pijl omlaag', (t) async {
    final rol = ScrollController();
    addTearDown(rol.dispose);
    await t.pumpWidget(_rij(rol));
    rol.jumpTo(-1500);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    expect(_zicht(t), 1);
    await t.tap(find.byKey(const ValueKey('wachtrij-naar-nu')));
    await t.pumpAndSettle();
    expect(rol.offset, 0);
  });

  testWidgets('van honderden nummers ver: springt eerst, glijdt dan het laatste stuk', (t) async {
    final rol = ScrollController();
    addTearDown(rol.dispose);
    await t.pumpWidget(_rij(rol, hierna: 3000));
    rol.jumpTo(kWachtrijRegel * 2000);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('wachtrij-naar-nu')));
    await t.pump();
    expect(rol.offset, lessThanOrEqualTo(kWachtrijRegel * 30), reason: 'meteen dichtbij, geen rit van seconden');
    await t.pumpAndSettle();
    expect(rol.offset, 0);
  });

  test('hangt in de echte wachtrij, niet op de tv', () {
    final bron = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final i = bron.indexOf('child: Center(child: NaarNuSpeeltKnop(rol: _rol)),');
    expect(i, greaterThan(0));
    final voor = bron.substring(i - 700, i);
    expect(voor, contains('? Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, e) => _tvPijl(e), child: lijst)'));
    expect(voor, contains('Positioned.fill(child: lijst),'));
  });
}
