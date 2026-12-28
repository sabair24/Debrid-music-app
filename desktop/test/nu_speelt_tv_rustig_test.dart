/// Nu speelt op een tv, rustiger (Saber, 28-12-2026, foto van de Shield): "de naam van artiest op tv landscape op nu
/// spelend staat 2 keer er op dat is overbodig en ook de volume aanpassing (dB) mag daar weg".
///
/// Op het echte speelscherm, op de maat van de Shield.
library;

import 'package:debridmusic/luidheid_keuze.dart';
import 'package:debridmusic/main.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hulp_nu_speelt.dart';

void main() {
  setUpAll(laadLetters);
  setUp(() => zetArtiesten(['Alicia Bridges']));

  final plaat = nummer(titel: 'I Love The Nightlife (Disco Round)', artiest: 'Alicia Bridges');

  testWidgets('de Shield: de artiest staat er één keer, onder de titel met zijn foto', (t) async {
    await toonOp(t, Scherm.shield, kind: const NowPlayingScreen(), track: plaat);
    expect(t.takeException(), isNull);
    expect(find.byType(ArtiestKop), findsNothing, reason: 'niet nog eens groot boven de hoes');
    expect(find.text('Alicia Bridges'), findsOneWidget);
    expect(find.byType(ArtiestRondjes), findsOneWidget);
    expect(t.getTopLeft(find.text('Alicia Bridges')).dy,
        greaterThan(t.getBottomLeft(find.text('I Love The Nightlife (Disco Round)')).dy));
    await ruimSchermOp(t);
  });

  testWidgets('de Shield: geen regel met dB onder de artiest', (t) async {
    await toonOp(t, Scherm.shield, kind: const NowPlayingScreen(), track: plaat);
    expect(find.byType(LuidheidMerk), findsNothing);
    await ruimSchermOp(t);
  });

  testWidgets('de pc houdt allebei: daar vroeg Saber het niet', (t) async {
    await toonOp(t, Scherm.pc, kind: const NowPlayingScreen(), track: plaat);
    expect(find.byType(ArtiestKop), findsOneWidget);
    expect(find.byType(LuidheidMerk), findsOneWidget);
    await ruimSchermOp(t);
  });
}
