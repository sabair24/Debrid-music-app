// Het scherm "Jouw smaak" (ui/smaak_scherm.dart; Saber, 23-12-2026: "Zien en bijsturen"), op elk scherm.
import 'dart:io';

import 'package:debridmusic/smaak.dart';
import 'package:debridmusic/smaak_overzicht.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/smaak_scherm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

SmaakOverzicht _o({String melding = ''}) => SmaakOverzicht(
      artiesten: [
        (naam: 'Michael Jackson', gewicht: 26, reden: '61 nummers, vaak zelf gekozen, vroeger veel gedraaid', sturing: null),
        for (var i = 1; i < 60; i++) (naam: 'Artiest $i', gewicht: 26 - i / 3, reden: '$i nummers', sturing: null),
        (naam: 'Iemand die ik niet wil', gewicht: 9, reden: '3 nummers', sturing: Sturing.niet),
      ],
      hoeken: [
        for (final (h, d) in [('popsoul', 44), ('dans', 19), ('Frans', 12), ('Raï en Arabisch', 6), ('klassiek', 0)])
          (hoek: h, naam: hoekNaam(h), taal: h == 'Frans', deel: d, sturing: null),
      ],
      jaren: const {1970: 2, 1980: 8, 1990: 26, 2000: 34, 2010: 20, 2020: 10},
      melding: melding,
    );

Future<List<(String, String, Sturing?)>> _bouw(WidgetTester t, Size maat,
    {SmaakOverzicht? o, bool gelukt = true, double tekst = 1}) async {
  t.view.physicalSize = maat;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final gezet = <(String, String, Sturing?)>[];
  await t.pumpWidget(MaterialApp(
    builder: (c, kind) =>
        MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(tekst)), child: kind!),
    home: SmaakPagina(
      laad: () async => o,
      zet: (soort, naam, v) async {
        gezet.add((soort, naam, v));
        return gelukt;
      },
    ),
  ));
  await t.pumpAndSettle();
  return gezet;
}

Finder _knop(String soort, String naam, String v) => find.byKey(ValueKey('smaak-$soort-$naam-$v'));
bool _aan(WidgetTester t, Finder f) => t.widget<IconButton>(f).style?.backgroundColor?.resolve({}) != null;

void main() {
  for (final (naam, maat, tekst) in [
    ('gsm', const Size(360, 780), 1.0),
    ('gsm met grote letters', const Size(360, 780), 1.4),
    ('gsm liggend', const Size(780, 360), 1.0),
    ('iPad staand', const Size(834, 1194), 1.0),
    ('iPad liggend', const Size(1194, 834), 1.0),
    ('pc', const Size(2560, 1440), 1.0),
    ('Shield', const Size(960, 540), 1.35),
  ]) {
    testWidgets('past op $naam: artiesten, genres, talen en jaren, tot onderaan', (t) async {
      await _bouw(t, maat, o: _o(melding: 'Last.fm geeft niets meer zonder betaald account.'), tekst: tekst);
      expect(find.text('Michael Jackson'), findsOneWidget);
      for (final kop in ['Genres', 'Talen', 'Jaren']) {
        await t.scrollUntilVisible(find.text(kop), 120, scrollable: find.byType(Scrollable).first);
      }
      await t.drag(find.byType(Scrollable).first, const Offset(0, -9000));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(smaakJaren(1980), 'jaren 80');
      expect(smaakJaren(2000), '2000–2009');
    });
  }

  testWidgets('DE KERN: meer aantikken bewaart het op de pc en staat aan; nog eens zet het terug', (t) async {
    final gezet = await _bouw(t, const Size(1400, 900), o: _o());
    final meer = _knop('artiest', 'Michael Jackson', 'meer');
    expect(_aan(t, meer), isFalse);
    await t.tap(meer);
    await t.pumpAndSettle();
    expect(_aan(t, meer), isTrue);
    await t.tap(meer);
    await t.pumpAndSettle();
    expect(_aan(t, meer), isFalse);
    await t.tap(_knop('hoek', 'Frans', 'minder'));
    await t.pumpAndSettle();
    expect(gezet, [
      ('artiest', 'Michael Jackson', Sturing.meer),
      ('artiest', 'Michael Jackson', null),
      ('hoek', 'Frans', Sturing.minder),
    ]);
  });

  testWidgets('wie je uitzet blijft staan waar hij staat, en wie al uitstond staat onderaan bij elkaar', (t) async {
    await _bouw(t, const Size(1400, 2400), o: _o());
    expect(find.text('Niet meer voorgesteld'), findsOneWidget);
    final kop = t.getTopLeft(find.text('Niet meer voorgesteld')).dy;
    expect(t.getTopLeft(find.text('Iemand die ik niet wil')).dy, greaterThan(kop));
    final voor = t.getTopLeft(find.text('Artiest 1')).dy;
    await t.tap(_knop('artiest', 'Artiest 1', 'niet'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Artiest 1')).dy, voor, reason: 'de rij verspringt niet onder je vinger');
    expect(_aan(t, _knop('artiest', 'Artiest 1', 'niet')), isTrue);
  });

  testWidgets('de pc neemt het niet aan: terug zoals het was, en de app zegt het', (t) async {
    await _bouw(t, const Size(1400, 900), o: _o(), gelukt: false);
    await t.tap(_knop('artiest', 'Michael Jackson', 'niet'));
    await t.pumpAndSettle();
    expect(_aan(t, _knop('artiest', 'Michael Jackson', 'niet')), isFalse);
    expect(find.textContaining('niet bewaard'), findsOneWidget);
  });

  testWidgets('eerst twintig, en "Toon alle" geeft de rest', (t) async {
    await _bouw(t, const Size(1400, 6000), o: _o());
    expect(find.text('Artiest 19'), findsOneWidget);
    expect(find.text('Artiest 20'), findsNothing);
    await t.tap(find.byKey(const ValueKey('smaak-alle')));
    await t.pumpAndSettle();
    expect(find.text('Artiest 59'), findsOneWidget);
  });

  testWidgets('geen antwoord van de pc: dat staat er, met Opnieuw', (t) async {
    await _bouw(t, const Size(400, 800));
    expect(find.textContaining('Je pc antwoordde niet'), findsOneWidget);
    expect(find.text('Opnieuw'), findsOneWidget);
  });

  testWidgets('op de tv: de selectie begint in de lijst, en omlaag gaat naar de volgende artiest', (t) async {
    setTvModeForTest(true);
    addTearDown(() => setTvModeForTest(false));
    await _bouw(t, const Size(960, 540), o: _o(), tekst: 1.35);
    bool heeft(Finder f) => Focus.of(t.element(find.descendant(of: f, matching: find.byType(Icon)))).hasPrimaryFocus;
    expect(heeft(_knop('artiest', 'Michael Jackson', 'minder')), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(heeft(_knop('artiest', 'Artiest 1', 'minder')), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(heeft(_knop('artiest', 'Artiest 1', 'meer')), isTrue);
  });

  test('het overzicht overleeft de reis naar een toestel', () {
    final o = _o(melding: 'x').metArtiest('Artiest 2', Sturing.meer).metHoek('dans', Sturing.minder);
    final r = SmaakOverzicht.fromJson(o.toJson())!;
    expect(r.artiesten.length, o.artiesten.length);
    expect(r.artiesten[2].sturing, Sturing.meer);
    expect(r.hoeken[1], o.hoeken[1]);
    expect(r.jaren, o.jaren);
    expect(r.melding, 'x');
    expect(SmaakOverzicht.fromJson({'error': 'nee'}), isNull);
  });

  test('de zin voor de AI: alleen voor wat je open laat, met wie je niet wil horen', () {
    final z = smaakZin(_o());
    expect(z, contains('Michael Jackson'));
    expect(z, contains('Pop 44%'));
    expect(z, contains('2000s 34%'));
    expect(z, contains('ALLEEN voor wat de zin openlaat'));
    expect(z.split('Niet voorstellen').last, contains('Iemand die ik niet wil'));
    expect(z.split('Liefste artiesten').last.split('\n').first, isNot(contains('Iemand die ik niet wil')));
    expect(smaakZin(null), isEmpty);
    expect(smaakZin(const SmaakOverzicht()), isEmpty);
  });

  test('aangesloten: in Ontdek en Instellingen, de pc rekent, een toestel vraagt, en ook van buitenshuis', () {
    final m = File('lib/main.dart').readAsStringSync();
    expect(m, contains('onPressed: () => openSmaak(context),'));
    expect(m, contains('onPressed: () => openSmaak(context, bovenop: true),'));
    expect(m, contains('s.smaak = () => _smaakOpPc?.call()'));
    final srv = File('lib/lan/server.dart').readAsStringSync();
    expect(srv, contains("'/api/smaak', '/api/luistergeschiedenis',"));
    expect("smaakZin(".allMatches(m).length, 3, reason: 'radio op de pc, AI-lijst op de pc en voor een toestel');
    expect(srv, contains('smaak: smaakZin(smaak?.call())'));
  });
}
