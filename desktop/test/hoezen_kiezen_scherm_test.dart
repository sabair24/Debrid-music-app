/// Het scherm waarin Saber kiest tussen zijn eigen hoes en een grotere (02-01-2027: "nee laat mij kiezen in een scherm").
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:debridmusic/hoes_keuze.dart';
import 'package:debridmusic/hoes_scherper.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/hoezen_kiezen.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

HoesKeuze keuze(int i, {String? titel}) => HoesKeuze(
    sleutel: 'k$i',
    artiest: 'Artiest $i',
    titel: titel ?? 'Plaat $i',
    merk: 'm$i',
    maat: 600,
    url: 'https://is1-ssl.mzstatic.com/image/thumb/Music/$i.jpg/100x100bb.jpg',
    groot: 3000);

const schermen = {
  'gsm': Size(411, 891),
  'gsm liggend': Size(891, 411),
  'iPad rechtop': Size(834, 1194),
  'iPad': Size(1194, 834),
  'pc': Size(1456, 818),
  'tv': Size(864, 486),
};

void main() {
  final beeld = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
  late List<String> gevraagd, adressen;
  late List<HoesKeuze> pc;
  late HoesKeuzes keuzes;
  Completer<void>? wacht;
  var ok = true;

  setUp(() {
    (gevraagd, adressen, wacht, ok) = ([], [], null, true);
    pc = [keuze(1), keuze(2), keuze(3)];
  });

  Future<void> bouw(WidgetTester t, {String scherm = 'gsm', String? alleen}) async {
    // Hier en niet in setUp: daar hoort zijn rij bij een andere klok dan die van de toets.
    final alle = [...pc];
    keuzes = HoesKeuzes()
      ..vraag = (q) async {
        if (q['op'] != 'lijst') gevraagd.add('${q['op']} ${q['k']}');
        await wacht?.future;
        if (ok && q['op'] == 'terug') pc = [alle.firstWhere((k) => k.sleutel == q['k']), ...pc];
        if (ok && (q['op'] == 'groter' || q['op'] == 'houd')) pc = [for (final k in pc) if (k.sleutel != q['k']) k];
        return {'ok': ok, 'lijst': [for (final k in pc) k.toJson()]};
      };
    final tv = scherm == 'tv';
    setTvModeForTest(tv);
    addTearDown(() => setTvModeForTest(false));
    t.view.physicalSize = schermen[scherm]!;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (c, kind) =>
          MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(tv ? 1.35 : 1)), child: kind!),
      home: HoezenKiezenScherm(
        keuzes: keuzes,
        alleen: alleen,
        eigenHoes: (_) => MemoryImage(beeld),
        beeldVan: (u) {
          adressen.add(u);
          return MemoryImage(beeld);
        },
      ),
    ));
    await t.pumpAndSettle();
  }

  final eigen = find.byKey(const ValueKey('hoeskeuze-eigen')), groter = find.byKey(const ValueKey('hoeskeuze-groter'));
  Future<void> tik(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle(const Duration(milliseconds: 400));
  }

  for (final MapEntry(key: naam, value: maat) in schermen.entries) {
    testWidgets('$naam: allebei helemaal in beeld, even groot, en zo groot als het past', (t) async {
      pc = [keuze(1, titel: 'Een titel die zo lang is dat hij op geen enkel scherm op één regel naast de teller past, echt niet')];
      await bouw(t, scherm: naam);
      expect(t.takeException(), isNull);
      final a = t.getRect(eigen), b = t.getRect(groter);
      expect(a.size, b.size);
      expect(a.overlaps(b), isFalse);
      for (final r in [a, b]) {
        expect(r.left >= 0 && r.top >= 0 && r.right <= maat.width && r.bottom <= maat.height, isTrue, reason: '$r op $maat');
      }
      // Samen minstens een derde van het scherm; op een liggende gsm blijft er naast de balken minder over.
      expect(2 * a.width * a.height / (maat.width * maat.height), greaterThan(naam == 'gsm liggend' ? .25 : .33), reason: '$a');
      expect(find.text('600 × 600').hitTestable(), findsOneWidget);
      expect(find.text('3000 × 3000').hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('hoeskeuze-over')).hitTestable(), findsOneWidget);
      expect(find.text(naam == 'tv' ? 'Kies met OK' : 'Tik op de hoes die je wil').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('tik op de grotere: de pc krijgt het, en de volgende staat er', (t) async {
    await bouw(t);
    expect(find.text('1 van 3'), findsOneWidget);
    await tik(t, groter);
    expect(gevraagd, ['groter k1']);
    expect((find.text('Plaat 2').evaluate().length, find.text('2 van 3').evaluate().length), (1, 1));
  });

  testWidgets('tik op je eigen hoes: die blijft', (t) async {
    await bouw(t);
    await tik(t, eigen);
    expect(gevraagd, ['houd k1']);
  });

  testWidgets('twee snelle tikken beantwoorden niet ook de volgende', (t) async {
    await bouw(t);
    await t.tap(groter);
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(groter, warnIfMissed: false);
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(gevraagd, ['groter k1']);
    expect(find.text('2 van 3'), findsOneWidget);
  });

  testWidgets('een trage pc houdt je niet op', (t) async {
    await bouw(t);
    wacht = Completer();
    await tik(t, groter);
    await tik(t, eigen);
    expect(find.text('3 van 3'), findsOneWidget);
    wacht!.complete();
    await t.pumpAndSettle();
    expect(gevraagd, ['groter k1', 'houd k2']);
  });

  testWidgets('Vorige draait je antwoord terug, en toont je eigen hoes zoals ze was', (t) async {
    await bouw(t);
    await tik(t, groter);
    await tik(t, find.byKey(const ValueKey('hoeskeuze-vorige')));
    expect(gevraagd, ['groter k1', 'terug k1']);
    expect(find.text('Plaat 1'), findsOneWidget);
    await tik(t, eigen);
    expect(gevraagd.last, 'houd k1');
  });

  testWidgets('Overslaan zegt niets tegen de pc, en Vorige daarna ook niet', (t) async {
    await bouw(t);
    await tik(t, find.byKey(const ValueKey('hoeskeuze-over')));
    await tik(t, find.byKey(const ValueKey('hoeskeuze-vorige')));
    expect(gevraagd, isEmpty);
    expect(find.text('1 van 3'), findsOneWidget);
  });

  testWidgets('aan het einde staat wat je koos, en kun je nog terug', (t) async {
    await bouw(t);
    await tik(t, groter);
    await tik(t, eigen);
    await tik(t, find.byKey(const ValueKey('hoeskeuze-over')));
    expect(find.text('1 grotere hoes, 1 keer je eigen hoes, 1 overgeslagen, die blijft klaarliggen'), findsOneWidget);
    await tik(t, find.byKey(const ValueKey('hoeskeuze-vorige')));
    expect(find.text('3 van 3'), findsOneWidget);
  });

  testWidgets('lukt het niet, dan zegt hij dat, en telt het niet mee', (t) async {
    pc = [keuze(1)];
    await bouw(t);
    ok = false;
    await tik(t, groter);
    expect(find.text('Plaat 1: de grotere hoes kwam niet binnen. De vraag blijft staan.'), findsOneWidget);
    expect(find.text('1 overgeslagen, die blijft klaarliggen'), findsOneWidget);
    expect(keuzes.lijst, hasLength(1));
  });

  testWidgets('komt er onderweg een vraag bij, dan verspringt er niets', (t) async {
    await bouw(t);
    pc = [keuze(9), ...pc];
    await keuzes.ververs();
    await t.pumpAndSettle();
    expect(find.text('Plaat 1'), findsOneWidget);
  });

  testWidgets('vanaf de albumpagina: alleen dat album', (t) async {
    await bouw(t, alleen: 'k2');
    expect(find.text('Plaat 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('hoeskeuze-teller')), findsNothing);
  });

  testWidgets('niets te kiezen: dat staat er gewoon', (t) async {
    pc = [];
    await bouw(t);
    expect(find.text('Niets om te kiezen'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('niet meer data dan het scherm kan tonen, en op een scherp scherm de volle maat', (t) async {
    await bouw(t);
    expect(adressen.every((u) => u.contains('/600x600bb')), isTrue, reason: '$adressen');
    adressen.clear();
    t.view.physicalSize = const Size(411 * 3, 891 * 3);
    t.view.devicePixelRatio = 3;
    await t.pumpAndSettle();
    expect(adressen.last, contains('/1500x1500bb'));
  });

  testWidgets('op een tv: OK houdt je eigen hoes, naar rechts en OK neemt de grotere', (t) async {
    await bouw(t, scherm: 'tv');
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(gevraagd, ['houd k1']);
    List<Color?> kleur() => [for (final n in ['Jouw hoes', 'Van Apple']) t.widget<Text>(find.text(n)).style!.color];
    expect(kleur(), [kPaarsOpGlas, kTekst], reason: 'je ziet waar je staat');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(kleur(), [kTekst, kPaarsOpGlas]);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(gevraagd, ['houd k1', 'groter k2']);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(gevraagd.last, 'houd k3', reason: 'na elke keuze staat de selectie weer op je eigen hoes');
    final sluit = t.widget<FilledButton>(find.byKey(const ValueKey('hoeskeuze-sluit')));
    expect(sluit.focusNode!.hasPrimaryFocus, isTrue, reason: 'en na de laatste op Sluiten');
  });
}
