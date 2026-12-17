// Wat er onder "Zeg wat je wil horen" staat na een opdracht (AntwoordKaart): één zin, en knoppen als er iets te kiezen
// valt. Saber, 16-12-2026: alleen tekst als antwoord.
import 'package:debridmusic/bediening.dart';
import 'package:debridmusic/ui/opdracht_kaart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final gedaan = <String>[];
  Future<void> toon(WidgetTester t, Antwoord a, {bool bezig = false}) async {
    gedaan.clear();
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: AntwoordKaart(
      antwoord: a,
      bezig: bezig,
      kies: (k) => gedaan.add(k.naam),
      radio: (wie) => gedaan.add('radio $wie'),
    )))));
  }

  testWidgets('gedaan', (t) async {
    await toon(t, const Antwoord('Volume op 30 op Hal.'));
    expect(find.text('Volume op 30 op Hal.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('kiezen, ook met lange namen op een smal scherm', (t) async {
    await toon(
        t,
        Antwoord('Er speelt muziek op Hal en LS50 Wireless II-1729d. Waar bedoel je?', keuzes: [
          for (final n in ['Hal', 'LS50 Wireless II-1729d', 'De hele kamer met een heel erg lange naam op de bovenverdieping'])
            Keuze(n, () async => const Antwoord(''))
        ]));
    expect(t.takeException(), isNull);
    await t.tap(find.text('LS50 Wireless II-1729d'));
    expect(gedaan, ['LS50 Wireless II-1729d']);
  });

  testWidgets('niets van die artiest: een radio aanbieden; tijdens het werk geen tweede tik', (t) async {
    const a = Antwoord('Van Madonna heb je nog niets.', gelukt: false, radioVan: 'Madonna');
    await toon(t, a, bezig: true);
    await t.tap(find.text('Radio rond Madonna'));
    expect(gedaan, isEmpty);
    await toon(t, a);
    await t.tap(find.text('Radio rond Madonna'));
    expect(gedaan, ['radio Madonna']);
  });

  testWidgets('lukt het niet, dan geen vinkje; en een leeg antwoord neemt geen plaats in', (t) async {
    await toon(t, const Antwoord.nee('Die zone is er nu niet.'));
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    await toon(t, const Antwoord(''));
    expect(t.getSize(find.byType(AntwoordKaart)).height, 0);
  });
}
