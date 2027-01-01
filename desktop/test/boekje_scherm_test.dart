import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:debridmusic/boekje/bladerboek.dart';
import 'package:debridmusic/boekje/boekje.dart';
import 'package:debridmusic/boekje/dienst.dart';
import 'package:debridmusic/boekje/maker.dart';
import 'package:debridmusic/boekje/paren.dart';
import 'package:debridmusic/boekje/scherm.dart';
import 'package:debridmusic/tv.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Uint8List plaatje(int tint) => img.encodeJpg(img.fill(img.Image(width: 300, height: 300), color: img.ColorRgb8(tint, 90, 60)));

/// Een dienst zonder schijf en zonder net: de toets bepaalt wat er is.
class NepDienst extends BoekjeDienst {
  NepDienst() : super(map: () => Directory('nergens'), maker: _GeenMaker());
  final gevraagd = <int>[];
  final helemaal = <int>[];
  Completer<void>? poort;
  int gezorgd = 0;
  late final notifier = ValueNotifier(const BoekjeStand(bezig: true));

  @override
  ValueNotifier<BoekjeStand> stand(BoekjeVraag v) => notifier;
  @override
  Future<Boekje?> kijk(BoekjeVraag v) async => notifier.value.boekje;
  @override
  Future<void> zorg(BoekjeVraag v, String albumId, {bool openen = false, bool stil = false}) async => gezorgd++;
  @override
  Future<Uint8List?> blad(BoekjeVraag v, String albumId, int nr, {bool? klein}) async {
    gevraagd.add(nr);
    if (klein == false) helemaal.add(nr);
    await poort?.future;
    return plaatje(nr * 10);
  }
}

class _GeenMaker implements BoekjeMaker {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

Boekje boekje({int n = 16, Set<int>? er, int versie = 1, Set<int> leeg = const {}}) => Boekje(
    bladen: [for (var i = 0; i < n; i++) leeg.contains(i) ? null : (vol: 'v$i', gewoon: 'g$i', helft: Helft.heel)],
    breed: 1,
    bron: 'mb:x',
    klaar: er == null,
    gekeken: DateTime(2026, 12, 31),
    versie: versie,
    er: er ?? {for (var i = 0; i < n; i++) if (!leeg.contains(i)) i},
    scherp: er ?? {for (var i = 0; i < n; i++) if (!leeg.contains(i)) i});

void main() {
  late NepDienst dienst;
  setUp(() => dienst = NepDienst());
  tearDown(() => setTvModeForTest(false));

  Future<void> toon(WidgetTester t, Size maat, {double dpr = 1, Stream<Offset>? zwaarte}) async {
    t.view.physicalSize = maat * dpr;
    t.view.devicePixelRatio = dpr;
    // Zoals Android het doorgeeft; zonder dit wint in een toets een ander gebaar dan op je gsm.
    t.view.gestureSettings = ui.GestureSettings(physicalTouchSlop: 8 * dpr);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () => Navigator.of(c).push(BoekjeScherm.route(BoekjeScherm(
                    vraag: const BoekjeVraag(artiest: 'A', album: 'Een heel lange titel van een plaat die nergens past'),
                    albumId: 'id',
                    dienst: dienst,
                    hoes: plaatje(200),
                    zwaartekracht: zwaarte))),
                child: const Text('open')))));
    await t.tap(find.text('open'));
    await laat(t);
  }

  BoekjeSchermState st(WidgetTester t) => t.state(find.byType(BoekjeScherm));
  Bladerboek boek(WidgetTester t) => t.widget(find.byType(Bladerboek));
  String waar(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('boekje-waar'))).data!;

  const maten = {
    'gsm rechtop': Size(412, 915),
    'kleine gsm': Size(320, 568),
    'gsm liggend': Size(915, 412),
    'iPad rechtop': Size(820, 1180),
    'iPad liggend': Size(1180, 820),
    'pc': Size(1920, 1080),
  };
  for (final MapEntry(key: naam, value: maat) in maten.entries) {
    testWidgets('$naam: de hoes staat er meteen, dan het boekje, en alles past', (t) async {
      await toon(t, maat);
      expect(boek(t).beelden.first, isNotNull, reason: 'de hoes');
      expect(waar(t), 'Boekje zoeken…');
      dienst.notifier.value = BoekjeStand(boekje: boekje());
      await laat(t);
      expect(boek(t).beelden.whereType<Object>().length, 16);
      expect(waar(t), 'Voorkant');
      await t.tapAt(Offset(maat.width * .8, maat.height * .6));
      await laat(t);
      expect(st(t).regelaar.opening, 1);
      expect(waar(t), naam.contains('gsm') && !naam.contains('liggend') ? 'Bladzijde 2 van 16' : 'Bladzijde 2 en 3 van 16');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('de open bladzijden eerst, en wat er nog niet is pas als het er is', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje(er: {0, 1, 2, 9}), bezig: true);
    await toon(t, const Size(1180, 820));
    expect(dienst.gevraagd.first, 0);
    expect(dienst.gevraagd.toSet(), {0, 1, 2, 9});
    expect(waar(t), 'Voorkant, nog 12 onderweg');
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await laat(t);
    expect(boek(t).beelden.whereType<Object>().length, 16);
    expect(waar(t), 'Voorkant');
  });

  testWidgets('een kopie die scherper wordt, komt opnieuw', (t) async {
    final b = boekje();
    dienst.notifier.value = BoekjeStand(boekje: b.met(scherp: {}), bezig: true);
    await toon(t, const Size(1180, 820));
    final voor = dienst.gevraagd.where((x) => x == 0).length;
    dienst.notifier.value = BoekjeStand(boekje: b);
    await laat(t);
    expect(dienst.gevraagd.where((x) => x == 0).length, voor + 1);
  });

  testWidgets('DE KERN: een scan die scherper werd komt opnieuw, zonder dat er iets wegvalt', (t) async {
    final b = boekje();
    dienst.notifier.value = BoekjeStand(boekje: b);
    await toon(t, const Size(1180, 820));
    dienst.gevraagd.clear();
    final wacht = dienst.poort = Completer<void>();
    dienst.notifier.value = BoekjeStand(boekje: b.met(helder: {0, 9}));
    await t.pump();
    expect(boek(t).beelden.whereType<Object>().length, 16, reason: 'de scan blijft staan tot de scherpere er is');
    wacht.complete();
    await laat(t);
    expect(dienst.gevraagd, [0], reason: 'bladzijde 9 ligt ver weg en is er klein al');
  });

  // Saber, 01-01-2027, buiten op mobiele data: "Op gsm is niet echt leesbaar?" Daar komt een bladzijde van 900 punten.
  testWidgets('wie inzoomt krijgt de hele bladzijde, ook op mobiele data, en alleen die openligt', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(915, 412), dpr: 2.6);
    st(t).regelaar.naar(1);
    await laat(t);
    expect(dienst.helemaal, isEmpty);
    st(t).zoom();
    await laat(t);
    expect(dienst.helemaal.toSet(), {1, 2});
    expect(dienst.helemaal.length, 2, reason: 'één keer');
  });

  testWidgets('komt een bladzijde ernaast pas binnen als je al ingezoomd bent, dan niet helemaal', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje(er: {0, 1, 2}), bezig: true);
    await toon(t, const Size(915, 412), dpr: 2.6);
    st(t).regelaar.naar(1);
    await laat(t);
    st(t).zoom();
    await laat(t);
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await laat(t);
    expect(dienst.gevraagd, containsAll([3, 4]));
    expect(dienst.helemaal.toSet(), {1, 2});
  });

  testWidgets('bij een breed boekje wordt de hoes niet uitgerekt zolang de voorkant onderweg is', (t) async {
    dienst.poort = Completer<void>();
    final b = boekje();
    dienst.notifier.value = BoekjeStand(boekje: b.met(breed: 4 / 3));
    await toon(t, const Size(1180, 820));
    final h = boek(t).beelden.first!;
    expect(h.width / h.height, closeTo(4 / 3, .02));
    final p = (await t.runAsync(() => h.toByteData()))!;
    int rood(double x) => p.getUint8((h.height ~/ 2 * h.width + (h.width * x).round()) * 4);
    expect(rood(.5), closeTo(200, 8), reason: 'de hoes in het midden');
    expect((rood(.03) - 200).abs(), greaterThan(40), reason: 'ernaast niet');
    dienst.poort!.complete();
    await laat(t);
  });

  testWidgets('een ontbrekende bladzijde blijft wit papier en wordt niet gevraagd', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje(leeg: {3}));
    await toon(t, const Size(1180, 820));
    expect(dienst.gevraagd, isNot(contains(3)));
    expect(boek(t).beelden[3], isNull);
    expect(waar(t), 'Voorkant');
  });

  testWidgets('knijpen zoomt in zonder een blad om te slaan, en terug sluit eerst de zoom', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(412, 915));
    final a = await t.startGesture(const Offset(180, 450), pointer: 7);
    final b = await t.startGesture(const Offset(230, 450), pointer: 8);
    for (var i = 1; i <= 12; i++) {
      await a.moveBy(const Offset(-8, 0));
      await b.moveBy(const Offset(8, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await laat(t);
    expect(st(t).kijker.value.getMaxScaleOnAxis(), greaterThan(1.5));
    expect(st(t).regelaar.opening, 0);
    expect(find.byTooltip('Hele boekje'), findsOneWidget);
    // Nu schuift één vinger over de bladzijde, en slaat hij niets om.
    final stond = st(t).kijker.value.getTranslation().x;
    await veeg(t);
    expect(st(t).regelaar.opening, 0);
    expect(st(t).kijker.value.getTranslation().x, lessThan(stond - 50));
    await t.binding.handlePopRoute();
    await laat(t);
    expect(st(t).kijker.value.getMaxScaleOnAxis(), closeTo(1, .001));
    await t.binding.handlePopRoute();
    await laat(t);
    expect(find.byType(BoekjeScherm), findsNothing);
  });

  testWidgets('knijpen met een duim die stilstaat zoomt ook, en slaat niets om', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(412, 915));
    final duim = await t.startGesture(const Offset(300, 520), pointer: 7);
    final wijs = await t.startGesture(const Offset(240, 450), pointer: 8);
    for (var i = 0; i < 30; i++) {
      await wijs.moveBy(const Offset(-6, -3));
      await t.pump(const Duration(milliseconds: 8));
    }
    await wijs.up();
    await duim.up();
    await laat(t);
    expect(st(t).regelaar.opening, 0);
    expect(st(t).kijker.value.getMaxScaleOnAxis(), greaterThan(1.5));
  });

  testWidgets('één vinger slaat om', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(412, 915));
    await t.fling(find.byType(Bladerboek), const Offset(-250, 0), 1500);
    await laat(t);
    expect(st(t).regelaar.opening, 1);
  });

  // Op de simulator gemeten: Android geeft een kleinere drempel dan een toets. Het inzoomen nam die over en het omslaan niet,
  // zodat elke veeg naar het zoomen ging en er niets gebeurde.
  testWidgets('vegen slaat ook om met de drempel van een echt toestel', (t) async {
    await toon(t, const Size(412, 915));
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await laat(t);
    await veeg(t);
    expect(waar(t), 'Bladzijde 2 van 16');
  });

  testWidgets('de klok en de batterij zijn leesbaar op de donkere achtergrond', (t) async {
    await toon(t, const Size(412, 915));
    final stijl = t.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.descendant(of: find.byType(BoekjeScherm), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)));
    expect((stijl.value.statusBarIconBrightness, stijl.value.statusBarBrightness), (Brightness.light, Brightness.dark));
  });

  // Op tabletformaat stak het opstaande blad boven zijn vak uit en werd het onder de titel recht afgesneden (31-12-2026).
  testWidgets('een opstaand blad wordt niet afgesneden, een ingezoomde bladzijde wel', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(1180, 820));
    Clip knip() => t.widget<InteractiveViewer>(find.byType(InteractiveViewer)).clipBehavior;
    expect(knip(), Clip.none);
    st(t).zoom();
    await laat(t);
    expect(knip(), Clip.hardEdge);
  });

  // Grote bladzijden ver weg worden opgeruimd. Het tekenen kreeg daar niets van te horen: bij de achterkant van Dangerous brak
  // het af op een opgeruimde bladzijde, en bleef alleen de schaduw over (simulator, 31-12-2026).
  for (final tv in [true, false]) {
    testWidgets('helemaal tot achteraan en terug: nooit een opgeruimde bladzijde, ${tv ? 'tv' : 'pc'}', (t) async {
      setTvModeForTest(tv);
      dienst.notifier.value = BoekjeStand(boekje: boekje(n: 24));
      await toon(t, const Size(960, 540));
      for (final k in [
        for (var i = 0; i < 12; i++) LogicalKeyboardKey.arrowRight,
        for (var i = 0; i < 12; i++) LogicalKeyboardKey.arrowLeft,
      ]) {
        await t.sendKeyEvent(k);
        await laat(t);
        expect(t.takeException(), isNull, reason: waar(t));
        final weg = [for (final (i, b) in boek(t).beelden.indexed) if (b == null || b.debugDisposed) i];
        expect(weg, isEmpty, reason: waar(t));
      }
    });
  }

  // Op de tv staan alle letters op 1,35: "Bladzijde 6 en 7" viel onder zijn balk (simulator, 31-12-2026). Het toetslettertype is
  // lager dan het echte, dus hier een grotere maat.
  for (final tv in [true, false]) {
    testWidgets('grote letters passen in de balk, ${tv ? 'tv' : 'gsm'}', (t) async {
      setTvModeForTest(tv);
      t.platformDispatcher.textScaleFactorTestValue = 2.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      dienst.notifier.value = BoekjeStand(boekje: boekje());
      await toon(t, tv ? const Size(960, 540) : const Size(412, 915));
      expect(t.takeException(), isNull);
      final regel = t.getRect(find.byKey(const ValueKey('boekje-waar')));
      expect(regel.bottom, lessThanOrEqualTo(t.getRect(find.byType(InteractiveViewer)).top));
    });
  }

  testWidgets('het wiel zoomt op de pc', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(1920, 1080));
    final muis = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(700, 500));
    await t.sendEventToBinding(muis.scroll(const Offset(0, -200)));
    await laat(t);
    expect(st(t).kijker.value.getMaxScaleOnAxis(), greaterThan(1.1));
  });

  testWidgets('de tv: links en rechts bladert, OK zoomt, pijlen schuiven, terug gaat stap voor stap', (t) async {
    setTvModeForTest(true);
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(960, 540), dpr: 2);
    expect(find.byType(IconButton), findsNothing, reason: 'niets dat de markering kan pakken');
    expect(boek(t).licht, isTrue);
    for (final k in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft]) {
      await t.sendKeyEvent(k);
      await laat(t);
    }
    expect(st(t).regelaar.opening, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await laat(t);
    final voor = st(t).kijker.value.getTranslation().x;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await laat(t);
    expect(st(t).kijker.value.getTranslation().x, lessThan(voor));
    expect(st(t).regelaar.opening, 1);
    await t.binding.handlePopRoute();
    await laat(t);
    expect(st(t).kijker.value.getMaxScaleOnAxis(), closeTo(1, .001));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await laat(t);
    expect(st(t).regelaar.opening, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('geen boekje of een archief dat zwijgt: dat staat er, met een tweede kans', (t) async {
    dienst.notifier.value = const BoekjeStand(storing: true);
    await toon(t, const Size(412, 915));
    expect(find.text('Het archief met boekjes antwoordt niet.'), findsOneWidget);
    final n = dienst.gezorgd;
    await t.tap(find.text('Probeer opnieuw'));
    expect(dienst.gezorgd, n + 1);
    dienst.notifier.value = BoekjeStand(boekje: Boekje.geen(DateTime(2026)));
    await laat(t);
    expect(find.text('Van dit album is geen boekje gevonden.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('kantelen verschuift het licht, hoe je het toestel ook vasthoudt', (t) async {
    final c = StreamController<Offset>();
    addTearDown(c.close);
    dienst.notifier.value = BoekjeStand(boekje: boekje());
    await toon(t, const Size(412, 915), zwaarte: c.stream);
    c.add(const Offset(.4, 0));
    await laat(t);
    expect(boek(t).kanteling!.value, 0, reason: 'scheef liggen is geen beweging');
    c.add(const Offset(.6, 0));
    await laat(t);
    expect(boek(t).kanteling!.value, greaterThan(.3));
  });

  testWidgets('ver bladeren houdt niet alles groot in het geheugen, en toont nooit een lege bladzijde', (t) async {
    dienst.notifier.value = BoekjeStand(boekje: boekje(n: 40));
    await toon(t, const Size(1180, 820));
    for (var i = 1; i <= 12; i++) {
      st(t).regelaar.naar(i);
      await laat(t);
    }
    final l = boek(t).beelden;
    expect(l.every((b) => b != null), isTrue);
    expect(l.where((b) => b!.height > 240).length, lessThan(16));
    expect(l[24]!.height, 300);
  });
}

/// Een veeg naar links zoals een vinger die maakt: in kleine stapjes.
Future<void> veeg(WidgetTester t) async {
  final g = await t.startGesture(const Offset(340, 450));
  for (var i = 0; i < 40; i++) {
    await g.moveBy(const Offset(-6, 0));
    await t.pump(const Duration(milliseconds: 8));
  }
  await g.up();
  await laat(t);
}

/// Beelden inlezen gebeurt echt, dus buiten de nagespeelde tijd.
Future<void> laat(WidgetTester t) async {
  for (var i = 0; i < 14; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
    await t.pump(const Duration(milliseconds: 90));
  }
}
