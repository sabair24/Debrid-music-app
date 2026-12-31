import 'dart:ui' as ui;

import 'package:debridmusic/boekje/bladerboek.dart';
import 'package:debridmusic/boekje/schilder.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Bladeren met de vinger, de muis en de pijltjes.
void main() {
  late BladerRegelaar regelaar;
  late List<int> wissels;
  late int ritsels;

  Widget boek({int bladen = 8, bool stil = false, int begin = 0}) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: stil),
      child: Bladerboek(
        beelden: List<ui.Image?>.filled(bladen * 2, null),
        regelaar: regelaar,
        begin: begin,
        opWissel: wissels.add,
        opRitsel: (_) => ritsels++,
      ),
    ),
  );

  setUp(() {
    regelaar = BladerRegelaar();
    wissels = [];
    ritsels = 0;
  });

  void scherm(WidgetTester t, Size s) {
    t.view.physicalSize = s;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  List<double> stand(WidgetTester t) =>
      (t.widget<CustomPaint>(find.byKey(const ValueKey('boekje'))).painter! as BoekSchilder).t;
  double? kant(WidgetTester t) =>
      (t.widget<CustomPaint>(find.byKey(const ValueKey('boekje'))).painter! as BoekSchilder).kant;

  Future<void> beelden(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('tik rechts is verder, tik links is terug, en daarna staat alles stil', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek());
    await t.tapAt(const Offset(800, 350));
    await t.pumpAndSettle();
    expect(regelaar.opening, 1);
    expect(stand(t), [1, 0, 0, 0, 0, 0, 0, 0]);
    await t.tapAt(const Offset(300, 350));
    await t.pumpAndSettle();
    expect(regelaar.opening, 0);
    expect(stand(t), everyElement(0));
    expect(t.binding.transientCallbackCount, 0, reason: 'een boekje dat stil ligt kost geen stroom');
    expect(wissels, [1, 0]);
    expect(ritsels, 2);
  });

  testWidgets('voor het begin en na het einde gebeurt er niets', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(bladen: 1));
    regelaar.vorige();
    await t.pumpAndSettle();
    expect(regelaar.opening, 0);
    regelaar.volgende();
    regelaar.volgende();
    await t.pumpAndSettle();
    expect(regelaar.opening, 1);
    expect(wissels, [1]);
  });

  testWidgets('het blad volgt de vinger, en valt terug of om bij het loslaten', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(begin: 3));
    final g = await t.startGesture(const Offset(1050, 500));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-90, 0));
    await beelden(t, 20);
    final klein = stand(t)[3];
    expect(klein, inExclusiveRange(.05, .35));
    await g.moveBy(const Offset(-560, 0));
    await beelden(t, 26);
    expect(stand(t)[3], greaterThan(.5));
    await g.moveBy(const Offset(600, 0), timeStamp: const Duration(seconds: 2));
    await beelden(t, 26);
    await g.up(timeStamp: const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(regelaar.opening, 3, reason: 'teruggelegd');
    expect(stand(t), [1, 1, 1, 0, 0, 0, 0, 0]);

    await t.timedDragFrom(const Offset(1050, 500), const Offset(-760, 0), const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(regelaar.opening, 4);
    await t.timedDragFrom(const Offset(200, 200), const Offset(760, 0), const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(regelaar.opening, 3);
  });

  testWidgets('een korte veeg is genoeg, ook als je op de andere helft begint', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(begin: 2));
    await t.flingFrom(const Offset(400, 350), const Offset(-120, 0), 1500);
    await t.pumpAndSettle();
    expect(regelaar.opening, 3);
    await t.flingFrom(const Offset(900, 350), const Offset(120, 0), 1500);
    await t.pumpAndSettle();
    expect(regelaar.opening, 2);
  });

  testWidgets('een afgebroken veeg laat geen blad halverwege hangen', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(begin: 2));
    final g = await t.startGesture(const Offset(1000, 350));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-250, 0));
    await t.pump(const Duration(milliseconds: 16));
    await g.cancel();
    await t.pumpAndSettle();
    expect(stand(t), everyElement(anyOf(0, 1)));
  });

  testWidgets('slepen voor de voorkant en na de achterkant doet niets', (t) async {
    scherm(t, const Size(1200, 700));
    for (final (begin, dx) in [(0, 300.0), (8, -300.0)]) {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(boek(begin: begin));
      await t.timedDragFrom(Offset(600 - dx / 2, 350), Offset(dx, 0), const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(regelaar.opening, begin);
      expect(stand(t), everyElement(begin == 0 ? 0 : 1));
    }
  });

  testWidgets('een tweede vinger tijdens het slepen maakt niets kapot', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(begin: 3));
    final a = await t.startGesture(const Offset(1000, 400), pointer: 5);
    await a.moveBy(const Offset(-200, 0));
    await beelden(t, 5);
    final b = await t.startGesture(const Offset(300, 400), pointer: 6);
    await b.moveBy(const Offset(150, 0));
    await beelden(t, 5);
    await a.up();
    await beelden(t, 5);
    await b.moveBy(const Offset(-40, 0));
    await b.up();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(stand(t), everyElement(anyOf(0, 1)));
  });

  testWidgets('snel tikken telt elke tik, en springen legt alle bladen goed', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek());
    for (var i = 0; i < 5; i++) {
      regelaar.volgende();
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    expect(stand(t), [1, 1, 1, 1, 1, 0, 0, 0]);
    regelaar.naar(8);
    await t.pump(const Duration(milliseconds: 60));
    regelaar.naar(1);
    await t.pumpAndSettle();
    expect(stand(t), [1, 0, 0, 0, 0, 0, 0, 0]);
  });

  testWidgets('een dik boekje helemaal doorbladeren duurt geen seconden', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(bladen: 30));
    regelaar.naar(30);
    await t.pump();
    for (var i = 0; i < 100; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(stand(t), everyElement(greaterThan(.99)));
    await t.pumpAndSettle();
  });

  testWidgets('scherm draaien terwijl een blad omgaat', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(begin: 2));
    regelaar.volgende();
    await t.pump(const Duration(milliseconds: 100));
    t.view.physicalSize = const Size(390, 800);
    await t.pump(const Duration(milliseconds: 16));
    t.view.physicalSize = const Size(20, 3);
    await t.pump(const Duration(milliseconds: 16));
    t.view.physicalSize = const Size(1200, 700);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(stand(t), [1, 1, 1, 0, 0, 0, 0, 0]);
  });

  testWidgets('animaties uit: meteen de volgende bladzijde', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek(stil: true));
    regelaar.volgende();
    await t.pump();
    expect(stand(t)[0], 1);
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('gsm rechtop: elke veeg is één bladzijde', (t) async {
    scherm(t, const Size(390, 760));
    await t.pumpWidget(boek());
    final reeks = <String>[];
    Future<void> veeg(double dx) async {
      await t.flingFrom(Offset(195 - dx / 2, 420), Offset(dx, 0), 1200);
      await t.pumpAndSettle();
      reeks.add('${regelaar.opening}${kant(t)! > 0 ? 'R' : 'L'}');
    }

    for (var i = 0; i < 4; i++) {
      await veeg(-200);
    }
    for (var i = 0; i < 4; i++) {
      await veeg(200);
    }
    expect(reeks, ['1L', '1R', '2L', '2R', '2L', '1R', '1L', '0R']);
    expect(regelaar.bladzijde, 1);
  });

  testWidgets('weg terwijl het beweegt, en een ander boekje op dezelfde plek', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek());
    regelaar.volgende();
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpWidget(boek(bladen: 3));
    await t.pumpAndSettle();
    expect(stand(t).length, 3);
    regelaar.volgende();
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('de muis laat het licht meebewegen', (t) async {
    scherm(t, const Size(1200, 700));
    await t.pumpWidget(boek());
    final m = await t.createGesture(kind: PointerDeviceKind.mouse);
    await m.addPointer(location: const Offset(600, 300));
    await m.moveTo(const Offset(1150, 300));
    await t.pumpAndSettle();
    final zij = (t.widget<CustomPaint>(find.byKey(const ValueKey('boekje'))).painter! as BoekSchilder).zij;
    expect(zij, greaterThan(.3));
    await m.removePointer();
  });

  testWidgets('voorlezen: welke bladzijde je ziet', (t) async {
    scherm(t, const Size(1200, 700));
    final h = t.ensureSemantics();
    await t.pumpWidget(boek(begin: 2));
    expect(t.getSemantics(find.bySemanticsLabel('Boekje')).value, 'Bladzijde 4 en 5 van 16');
    h.dispose();
  });
}
