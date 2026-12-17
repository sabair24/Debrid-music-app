// Inspreken op de echte schermen (Saber, 16-12-2026): de microfoon op Nu speelt opent "Zeg wat je wil horen", luistert
// meteen, en doet wat je zei. Op de pc en de tv staat er geen microfoon.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:debridmusic/inspraak.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/ui/inspraak_knop.dart';
import 'package:debridmusic/ui/opdracht_kaart.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

const _codec = StandardMethodCodec();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final gevraagd = <MethodCall>[];
  setUpAll(laadLetters);
  setUp(() => inspraakKan.value = true);
  tearDown(() => inspraakKan.value = false);

  void toestel(WidgetTester t) {
    gevraagd.clear();
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('debridmusic/inspraak'), (c) async {
      gevraagd.add(c);
      return null;
    });
    m.setMockMethodCallHandler(const MethodChannel('debridmusic/inspraak_hoort'), (_) async => null);
  }

  Future<void> hoort(WidgetTester t, Map<String, Object?> wat) async {
    await t.binding.defaultBinaryMessenger
        .handlePlatformMessage('debridmusic/inspraak_hoort', _codec.encodeSuccessEnvelope(wat), (_) {});
    await t.pump(const Duration(milliseconds: 50));
  }

  /// Een beeld om zelf na te kijken: PLAATJES=map flutter test ….
  Future<void> plaatje(WidgetTester t, String naam) async {
    final map = Platform.environment['PLAATJES'];
    if (map == null) return;
    final laag = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    await t.runAsync(() async {
      final b = await laag.toImage(Offset.zero & t.view.physicalSize);
      final png = await b.toByteData(format: ui.ImageByteFormat.png);
      File('$map/$naam.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final s in [Scherm.gsm, Scherm.gsmSmal, Scherm.gsmLiggend, Scherm.ipadStaand, Scherm.ipadLiggend, Scherm.mac]) {
    testWidgets('DE KERN op ${s.naam}: tik, praat, en hij doet het', (t) async {
      toestel(t);
      final speler = NepSpeler();
      await toonOp(t, s, kind: const NowPlayingScreen(), speler: speler);
      expect(t.takeException(), isNull);
      await plaatje(t, '${s.naam} 1 nu speelt');
      final zone = t.getRect(find.byType(ZoneKiesKnop));
      expect(zone.right, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('np-microfoon'))).left));
      // Twee knoppen van 48 rechts, dus zo breed mag hij zijn om in het midden te blijven.
      if (zone.width <= s.maat.width - 2 * 96) {
        expect((zone.center.dx - s.maat.width / 2).abs(), lessThan(1), reason: '"Speelt op" blijft in het midden');
      }
      await t.tap(find.byKey(const ValueKey('np-microfoon')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(gevraagd.where((c) => c.method == 'begin'), hasLength(1), reason: 'hij luistert meteen');
      final begin = gevraagd.firstWhere((c) => c.method == 'begin').arguments as Map;
      expect(begin['talen'], ['nl-BE', 'nl-NL']);
      expect(begin['speelt'], isTrue);
      await hoort(t, {'soort': 'luistert'});
      await hoort(t, {'soort': 'niveau', 'waarde': .7});
      expect(speler.demping, [true], reason: 'zachter terwijl je praat');
      expect(find.text('Ik luister'), findsOneWidget);
      expect(t.getRect(find.text('Zeg gewoon wat je wil.')).bottom, lessThan(s.maat.height),
          reason: 'ook op een liggende gsm in beeld');
      await hoort(t, {'soort': 'woorden', 'tekst': 'volume', 'ook': const <String>[], 'klaar': false});
      await t.pump(const Duration(milliseconds: 200));
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'volume');
      await plaatje(t, '${s.naam} 2 luistert');
      expect(t.takeException(), isNull);
      await hoort(t, {'soort': 'woorden', 'tekst': 'Volume dertig.', 'ook': const <String>[], 'klaar': true});
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(speler.demping, [true, false]);
      expect(find.byType(AntwoordKaart), findsOneWidget);
      final a = t.widget<AntwoordKaart>(find.byType(AntwoordKaart)).antwoord;
      expect((a.gelukt, a.tekst), (true, 'Volume van dit toestel: 30.'));
      expect(t.takeException(), isNull);
      await plaatje(t, '${s.naam} 3 gedaan');
      await ruimSchermOp(t);
    });
  }

  testWidgets('het blad weg terwijl hij luistert: de microfoon uit en de muziek terug', (t) async {
    toestel(t);
    final speler = NepSpeler();
    await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen(), speler: speler);
    await t.tap(find.byKey(const ValueKey('np-microfoon')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await hoort(t, {'soort': 'luistert'});
    Navigator.of(t.element(find.byType(InspraakRij))).pop();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(InspraakRij), findsNothing);
    expect(gevraagd.last.method, 'weg');
    expect(speler.demping, [true, false]);
    expect(inspraakLuistert.value, isFalse);
    await ruimSchermOp(t);
  });

  // Saber, 16-12-2026: de microfoon ook "buiten de app", bij lang drukken op het icoon.
  testWidgets('"Inspreken" op het icoon: het blad open en hij luistert; staat het al open, dan in datzelfde blad',
      (t) async {
    toestel(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await toonOp(t, Scherm.gsm, kind: const NowPlayingScreen());
    final plek = t.element(find.byType(NowPlayingScreen));
    Future<void> kies() async {
      unawaited(inspreekVanBuiten(plek));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    int keer() => gevraagd.where((c) => c.method == 'begin').length;
    await kies();
    expect(find.byType(InspraakRij), findsOneWidget);
    expect(keer(), 1, reason: 'hij luistert meteen');
    await hoort(t, {'soort': 'luistert'});
    await kies();
    expect(find.byType(InspraakRij), findsOneWidget, reason: 'geen tweede blad erop');
    expect(keer(), 1, reason: 'hij luisterde al');
    await hoort(t, {'soort': 'fout', 'waarom': 'niets'});
    await kies();
    expect(find.byType(InspraakRij), findsOneWidget);
    expect(keer(), 2, reason: 'opnieuw, in hetzelfde blad');
    Navigator.of(t.element(find.byType(InspraakRij))).pop();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await kies();
    expect(find.byType(InspraakRij), findsOneWidget, reason: 'het oude blad telt niet meer');
    expect(keer(), 3);
    expect(t.takeException(), isNull);
    await ruimSchermOp(t);
  });

  for (final s in [Scherm.pc, Scherm.shield]) {
    testWidgets('op ${s.naam} geen microfoon', (t) async {
      inspraakKan.value = false;
      await toonOp(t, s, kind: const NowPlayingScreen());
      expect(find.byKey(const ValueKey('np-microfoon')), findsNothing);
      await ruimSchermOp(t);
    });
  }
}
