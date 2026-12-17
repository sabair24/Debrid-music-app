// De microfoon op het scherm (Saber, 16-12-2026): past op elk scherm, zet je woorden in het veld, en staat er niet waar
// je niet kan inspreken (de pc, de tv).
import 'dart:async';

import 'package:debridmusic/inspraak.dart';
import 'package:debridmusic/ui/inspraak_knop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Poort extends InspraakPoort {
  final oor = StreamController<Map<Object?, Object?>>.broadcast(sync: true);
  @override
  Stream<Map<Object?, Object?>> get hoort => oor.stream;
  @override
  Future<String?> begin({required List<String> talen, required List<String> woorden, required bool speelt}) async {
    oor.add({'soort': 'luistert'});
    return null;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> weg() async {}
}

void main() {
  setUp(() => inspraakKan.value = true);
  tearDown(() => inspraakKan.value = false);

  Future<void> toon(WidgetTester t, Widget w, {double breed = 320}) async {
    t.view.physicalSize = Size(breed, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(24), child: w))));
  }

  testWidgets('de rij past op het smalste scherm, ook terwijl hij luistert en met grote letters', (t) async {
    final poort = _Poort();
    final oor = Inspraak(poort: poort);
    addTearDown(oor.dispose);
    for (final schaal in [1.0, 1.6]) {
      var taal = InspraakTaal.nl;
      await toon(
          t,
          MediaQuery(
              data: MediaQueryData(size: const Size(320, 700), textScaler: TextScaler.linear(schaal)),
              child: StatefulBuilder(
                  builder: (_, zet) =>
                      InspraakRij(oor: oor, taal: taal, kiesTaal: (x) => zet(() => taal = x), op: () {}))));
      expect(t.takeException(), isNull);
      expect(find.text('Tik en praat'), findsOneWidget);
      final hoog = t.getSize(find.byType(MicBol));
      await t.tap(find.text('NL'));
      await t.pump();
      expect(taal, InspraakTaal.en);
      unawaited(oor.luister(taal));
      await t.pump();
      poort.oor.add({'soort': 'niveau', 'waarde': 1.0});
      await t.pump(const Duration(milliseconds: 200));
      expect(t.takeException(), isNull);
      expect(find.text('Ik luister'), findsOneWidget);
      expect(t.getSize(find.byType(MicBol)), hoog, reason: 'er verspringt niets');
      await t.tap(find.text('EN'));
      await t.pump();
      expect(taal, InspraakTaal.en, reason: 'niet midden in een zin');
      oor.weg();
      await t.pump();
    }
  });

  testWidgets('in een zoekveld: je woorden lopen mee, en daarna zoekt hij, zonder punt', (t) async {
    final poort = _Poort();
    final ctl = TextEditingController();
    addTearDown(ctl.dispose);
    final gezocht = <String>[], gezegd = <String>[];
    await toon(
        t,
        TextField(
            controller: ctl,
            decoration: InputDecoration(
                suffixIcon: MicInZoekveld(
                    ctl: ctl,
                    maak: () => Inspraak(poort: poort),
                    taal: () => InspraakTaal.nl,
                    woorden: () => const [],
                    klaar: gezocht.add,
                    zeg: gezegd.add))));
    await t.tap(find.byIcon(Icons.mic_rounded));
    await t.pump();
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    poort.oor.add({'soort': 'woorden', 'tekst': 'michael', 'klaar': false});
    await t.pump();
    expect(ctl.text, 'michael');
    expect(gezocht, isEmpty);
    poort.oor.add({'soort': 'woorden', 'tekst': 'Michael Jackson.', 'klaar': true});
    await t.pump();
    expect(ctl.text, 'Michael Jackson');
    expect(gezocht, ['Michael Jackson']);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    // Niets gehoord: dat staat er, en het veld blijft zoals het was.
    await t.tap(find.byIcon(Icons.mic_rounded));
    await t.pump();
    await t.pump(kInspraakEerste + const Duration(milliseconds: 50));
    expect(gezegd.single, contains('hoorde niets'));
    expect(ctl.text, 'Michael Jackson');
    // Weg van het scherm terwijl hij luistert: de microfoon gaat uit.
    await t.tap(find.byIcon(Icons.mic_rounded));
    await t.pump();
    expect(inspraakLuistert.value, isTrue);
    await t.pumpWidget(const SizedBox());
    expect(inspraakLuistert.value, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('kan het hier niet, dan staat er niets', (t) async {
    inspraakKan.value = false;
    await toon(t, AlsInspraakKan(bouw: (_) => const Text('mic'), anders: const Text('pijl')));
    expect(find.text('mic'), findsNothing);
    expect(find.text('pijl'), findsOneWidget);
  });
}
