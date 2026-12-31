/// Nu speelt op een tv, rustiger (Saber, 28-12-2026, foto van de Shield): "de naam van artiest op tv landscape op nu
/// spelend staat 2 keer er op dat is overbodig en ook de volume aanpassing (dB) mag daar weg".
///
/// Op het echte speelscherm, op de maat van de Shield.
library;

import 'dart:io';

import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/luidheid_keuze.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/ui/knopbewegingen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

class _GeenMaker implements BoekjeMaker {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

/// Een dienst die voor elk album hetzelfde antwoord heeft.
class _NepDienst extends BoekjeDienst {
  _NepDienst() : super(map: () => Directory('nergens'), maker: _GeenMaker());
  final notifier = ValueNotifier(const BoekjeStand());

  @override
  ValueNotifier<BoekjeStand> stand(BoekjeVraag v) => notifier;
  @override
  Future<Boekje?> kijk(BoekjeVraag v) async => notifier.value.boekje;
  @override
  Future<void> zorg(BoekjeVraag v, String albumId, {bool openen = false, bool stil = false}) async {}
}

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

  // De rij krimpt tot hij past. Met de boekjesknop erbij zakte hij van 66 naar 60 % (simulator, 31-12-2026).
  testWidgets('de Shield: met een boekje worden de knoppen niet kleiner, en niets loopt weg', (t) async {
    final dienst = _NepDienst();
    BoekjeDienst.vast = dienst;
    addTearDown(() => BoekjeDienst.vast = null);
    await toonOp(t, Scherm.shield, kind: const NowPlayingScreen(), track: plaat);
    Rect speel() => t.getRect(find.byType(SpeelPauzeIcoon));
    final zonder = speel();
    expect(find.byKey(const ValueKey('np-boekje-tv')), findsNothing);
    expect(zonder.width, greaterThanOrEqualTo(27), reason: 'was 26 van de 40 punten');
    dienst.notifier.value = BoekjeStand(
        boekje: Boekje(
            bladen: [for (var i = 0; i < 8; i++) (vol: 'v$i', gewoon: 'g$i', helft: Helft.heel)],
            breed: 1,
            bron: 'mb:x',
            klaar: true,
            gekeken: DateTime(2026, 12, 31),
            versie: 1,
            er: {for (var i = 0; i < 8; i++) i}));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('np-boekje-tv')), findsOneWidget);
    expect(speel(), zonder, reason: 'zelfde maat, zelfde plek');
    expect(t.takeException(), isNull);
    await ruimSchermOp(t);
  });

  testWidgets('de pc houdt allebei: daar vroeg Saber het niet', (t) async {
    await toonOp(t, Scherm.pc, kind: const NowPlayingScreen(), track: plaat);
    expect(find.byType(ArtiestKop), findsOneWidget);
    expect(find.byType(LuidheidMerk), findsOneWidget);
    await ruimSchermOp(t);
  });
}
