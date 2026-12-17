/// Het woord bij een pictogram op de tv (ui/tv_onderschrift.dart).
///
/// Saber, 17-12-2026, met foto's van de tv: "Kijk eens bij ontdek, die iconen trekken op niets, plus tekst dat wordt
/// afgesneden … bij downloaden bij artisten ook de iconen niet mooi op een rij, tekst valt buiten kader." Het woord
/// stond in een vak onder zijn eigen knop: dat tilde elk icoon mét een woord boven de lijn (zie ook 14-12 en
/// 16-12-2026: "moeten mooi op dezelfde hoogte"), en een rij die knipt, knipte het woord mee.
library;

import 'package:debridmusic/main.dart' show DebridApp;
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/nl_woorden.dart';
import 'package:debridmusic/ui/tv_onderschrift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _vlakje = ValueKey('tv-onderschrift');

/// Een regel zoals in Ontdek en bij een online album: knoppen met en zonder woord, in een vak dat knipt.
Widget _scherm(List<FocusNode> knopen, {Alignment plek = Alignment.center}) => MaterialApp(
      builder: (context, kind) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.35)),
        child: TvOnderschriftLaag(child: kind!),
      ),
      home: Scaffold(
        body: Align(
          alignment: plek,
          child: ClipRect(
            child: SizedBox(
              key: const ValueKey('regel'),
              height: 48,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(focusNode: knopen[0], icon: const Icon(Icons.play_arrow_rounded), onPressed: () {}),
                TvLabelled(
                  label: 'Radio',
                  child: IconButton(
                      focusNode: knopen[1],
                      icon: const Icon(Icons.radio_rounded),
                      tooltip: 'Radio hieruit',
                      onPressed: () {}),
                ),
                IconButton(
                    focusNode: knopen[2],
                    icon: const Icon(Icons.hearing_rounded),
                    tooltip: 'Voorproef van 30 s (niets wordt gedownload)',
                    onPressed: () {}),
                TvLabelled(
                  label: '',
                  child: IconButton(
                      focusNode: knopen[3], icon: const Icon(Icons.mic_rounded), tooltip: 'Inspreken', onPressed: () {}),
                ),
              ]),
            ),
          ),
        ),
      ),
    );

const _iconen = [Icons.play_arrow_rounded, Icons.radio_rounded, Icons.hearing_rounded, Icons.mic_rounded];

Future<void> _naar(WidgetTester t, FocusNode n) async {
  n.requestFocus();
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late List<FocusNode> knopen;

  setUp(() {
    setTvModeForTest(true);
    knopen = [for (var i = 0; i < 4; i++) FocusNode(debugLabel: 'knop $i')];
  });

  tearDown(() {
    setTvModeForTest(false);
    for (final n in knopen) {
      n.dispose();
    }
  });

  /// 960 × 540 punten, zoals de Shield.
  void shield(WidgetTester t) {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  testWidgets('DE KERN: knoppen met en zonder woord staan op één lijn, ook als er een woord verschijnt', (t) async {
    shield(t);
    await t.pumpWidget(_scherm(knopen));
    List<Offset> plekken() => [for (final i in _iconen) t.getCenter(find.byIcon(i))];
    final voor = plekken();
    for (final p in voor) {
      expect(p.dy, closeTo(voor.first.dy, .01));
    }
    for (final n in knopen) {
      await _naar(t, n);
      expect(plekken(), voor, reason: '${n.debugLabel}: een woord duwt niets opzij');
    }
  });

  testWidgets('het woord staat onder zijn knop, buiten de regel die knipt, en binnen de rand van de tv', (t) async {
    shield(t);
    for (final plek in [Alignment.center, Alignment.centerRight, Alignment.centerLeft]) {
      await t.pumpWidget(_scherm(knopen, plek: plek));
      await _naar(t, knopen[1]);
      final woord = t.getRect(find.byKey(_vlakje));
      final knop = t.getRect(find.ancestor(of: find.byIcon(Icons.radio_rounded), matching: find.byType(IconButton)));
      expect(woord.top, greaterThanOrEqualTo(knop.bottom - .5));
      expect(woord.left, greaterThanOrEqualTo(tvOverscan.left - .01), reason: '$plek');
      expect(woord.right, lessThanOrEqualTo(960 - tvOverscan.right + .01), reason: '$plek');
      expect(find.ancestor(of: find.byKey(_vlakje), matching: find.byKey(const ValueKey('regel'))), findsNothing);
      // Dezelfde knop: het woord komt pas als hij stilstaat, dus voor de volgende plek eerst ergens anders heen.
      await _naar(t, knopen[0]);
      expect(find.byKey(_vlakje), findsNothing, reason: 'een knop zonder tip heeft geen woord');
    }
  });

  testWidgets('een knop met een tip krijgt zijn woord vanzelf, zonder de uitleg; een leeg label wil geen woord', (t) async {
    shield(t);
    await t.pumpWidget(_scherm(knopen));
    await _naar(t, knopen[2]);
    expect(find.text('Voorproef van 30 s'), findsOneWidget);
    await _naar(t, knopen[1]);
    expect(find.text('Radio'), findsOneWidget, reason: 'TvLabelled gaat voor de tip');
    expect(find.byKey(_vlakje), findsOneWidget, reason: 'nooit twee woorden tegelijk');
    await _naar(t, knopen[3]);
    expect(find.byKey(_vlakje), findsNothing);
  });

  testWidgets('buiten een tv is er geen laag', (t) async {
    setTvModeForTest(false);
    await t.pumpWidget(_scherm(knopen));
    await _naar(t, knopen[1]);
    expect(find.byKey(_vlakje), findsNothing);
  });

  test('kortWoord: de tip zonder wat er tussen haakjes bij staat', () {
    expect(kortWoord('Voorproef van 30 s (niets wordt gedownload)'), 'Voorproef van 30 s');
    expect(kortWoord('  Meer '), 'Meer');
    expect(kortWoord('(alleen uitleg)'), '(alleen uitleg)');
    expect(kortWoord(''), isNull);
  });

  test('de plek: onder de knop; erboven waar eronder de spelerbalk ligt of geen plaats is', () {
    Offset plek(Rect knop) => onderschriftPlek(
        knop: knop, maat: const Size(120, 32), scherm: const Size(960, 540), rand: tvOverscan);
    expect(plek(const Rect.fromLTWH(400, 200, 40, 40)), const Offset(360, 244));
    expect(plek(const Rect.fromLTWH(400, 443, 40, 40)), const Offset(360, 407), reason: 'een knop in de spelerbalk');
    // Een kleiner icoon laag op het scherm: eronder past het net, maar daar ligt de tijdbalk.
    expect(plek(const Rect.fromLTWH(400, 450, 40, 20)), const Offset(360, 414));
    expect(plek(const Rect.fromLTWH(900, 200, 40, 40)).dx, 960 - tvOverscan.right - 120);
    expect(plek(const Rect.fromLTWH(0, 200, 40, 40)).dx, tvOverscan.left);
  });

  testWidgets('"Terug" en niet "Back" onder de pijl', (t) async {
    late MaterialLocalizations w;
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: const [NlWoorden.delegate],
      home: Builder(builder: (c) {
        w = MaterialLocalizations.of(c);
        return const SizedBox();
      }),
    ));
    expect(w.backButtonTooltip, 'Terug');
    expect(w.closeButtonTooltip, 'Sluiten');
    expect(w.pasteButtonLabel, 'Plakken');
    expect(DebridApp, isNotNull);
  });
}
