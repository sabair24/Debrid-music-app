/// Op de Shield stonden in Nu speelt de vier knoppen met een onderschrift (Wachtrij, Speaker, DSP en Meer) hoger dan
/// shuffle, vorige, afspelen en volgende. Saber, 14-12-2026, met een foto van de tv: "Er zit een hoogte verschil in de
/// iconen op de shield, moeten mooi op dezelfde hoogte verlaag de laatste 4 iconen zodat ze op gelijke hoogte zijn".
///
/// De oorzaak: [TvLabelled] houdt onder zijn knop plaats vrij voor het onderschrift, en een rij zet elk kind in het
/// midden van zijn eigen hoogte. Zo stond het icoon een half onderschrift boven de lijn: 13 punten op de Shield.
library;

import 'dart:io';

import 'package:debridmusic/tv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Het onderschrift op de Shield: de tekst staat daar op 1,35, dus 16 × 1,35 × 1,1 = 23,76 → 24, plus 2.
const _onderschrift = 26.0;

/// Zoals de rij in Nu speelt (main.dart): Focus → Align → FittedBox → Row, met ▶ in een rondje van 56 punten.
Widget _scherm({required bool opEenLijn, required FocusNode wachtrij}) {
  final rij = Focus(
    canRequestFocus: false,
    skipTraversal: true,
    child: Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        key: const ValueKey('rij'),
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.shuffle_rounded, size: 24), iconSize: 24, onPressed: () {}),
          IconButton(icon: const Icon(Icons.skip_previous_rounded, size: 34), iconSize: 34, onPressed: () {}),
          Container(
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: IconButton(icon: const Icon(Icons.pause_rounded, size: 40), iconSize: 40, onPressed: () {}),
          ),
          IconButton(icon: const Icon(Icons.skip_next_rounded, size: 34), iconSize: 34, onPressed: () {}),
          TvLabelled(
            label: 'Wachtrij',
            child: IconButton(
                focusNode: wachtrij, icon: const Icon(Icons.queue_music_rounded, size: 24), onPressed: () {}),
          ),
          TvLabelled(
            label: 'Meer',
            child: IconButton(icon: const Icon(Icons.more_horiz_rounded, size: 24), onPressed: () {}),
          ),
        ]),
      ),
    ),
  );
  return MaterialApp(
    builder: (context, kind) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.35)),
      child: kind!,
    ),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            opEenLijn ? TvEenLijn(child: rij) : rij,
            // Wat in Nu speelt onder de rij kan komen: het volume van een speaker of van een zone.
            const SizedBox(key: ValueKey('eronder'), height: 40),
          ]),
        ),
      ),
    ),
  );
}

const _transport = [Icons.shuffle_rounded, Icons.skip_previous_rounded, Icons.pause_rounded, Icons.skip_next_rounded];
const _metOnderschrift = [Icons.queue_music_rounded, Icons.more_horiz_rounded];

double _midden(WidgetTester t, IconData icoon) => t.getCenter(find.byIcon(icoon)).dy;
double _inDeRij(WidgetTester t, IconData icoon) =>
    _midden(t, icoon) - t.getTopLeft(find.byKey(const ValueKey('rij'))).dy;

void main() {
  late FocusNode wachtrij;

  setUp(() {
    setTvModeForTest(true);
    wachtrij = FocusNode(debugLabel: 'wachtrij');
  });

  tearDown(() {
    setTvModeForTest(false);
    wachtrij.dispose();
  });

  /// 960 × 540 punten, zoals de Shield.
  void shield(WidgetTester t) {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  testWidgets('zonder: het onderschrift tilt het icoon een half onderschrift boven de lijn (de foto van 14-12)',
      (t) async {
    // Bewijst dat deze opstelling de fout van de foto naspeelt; anders zegt de toets hieronder niets.
    shield(t);
    await t.pumpWidget(_scherm(opEenLijn: false, wachtrij: wachtrij));
    final lijn = _midden(t, Icons.pause_rounded);
    for (final i in _transport) {
      expect(_midden(t, i), closeTo(lijn, 0.5), reason: '$i');
    }
    for (final i in _metOnderschrift) {
      expect(lijn - _midden(t, i), closeTo(_onderschrift / 2, 0.5), reason: '$i');
    }
  });

  testWidgets('DE KERN: in een rij op één lijn staan alle iconen op dezelfde hoogte', (t) async {
    shield(t);
    await t.pumpWidget(_scherm(opEenLijn: true, wachtrij: wachtrij));
    final lijn = _midden(t, Icons.pause_rounded);
    for (final i in [..._transport, ..._metOnderschrift]) {
      expect(_midden(t, i), closeTo(lijn, 0.5), reason: '$i');
    }
  });

  testWidgets('de vier zakken naar de lijn; vorige, afspelen en volgende blijven waar ze stonden', (t) async {
    // "Verlaag de laatste 4": niet de rest omhoog. In de rij gemeten, want Nu speelt staat midden op het scherm.
    shield(t);
    await t.pumpWidget(_scherm(opEenLijn: false, wachtrij: wachtrij));
    final transportVoor = {for (final i in _transport) i: _inDeRij(t, i)};
    final vierVoor = {for (final i in _metOnderschrift) i: _inDeRij(t, i)};
    await t.pumpWidget(_scherm(opEenLijn: true, wachtrij: wachtrij));
    for (final i in _transport) {
      expect(_inDeRij(t, i), closeTo(transportVoor[i]!, 0.5), reason: '$i blijft staan');
    }
    for (final i in _metOnderschrift) {
      expect(_inDeRij(t, i), closeTo(vierVoor[i]! + _onderschrift / 2, 0.5), reason: '$i zakt');
    }
  });

  testWidgets('het onderschrift staat onder zijn knop, valt niet over wat eronder komt en de rij verspringt niet',
      (t) async {
    shield(t);
    await t.pumpWidget(_scherm(opEenLijn: true, wachtrij: wachtrij));
    final voor = {for (final i in [..._transport, ..._metOnderschrift]) i: _midden(t, i)};
    expect(find.text('Wachtrij'), findsNothing, reason: 'alleen bij de markering');
    wachtrij.requestFocus();
    await t.pump();
    final onderschrift = t.getRect(find.text('Wachtrij'));
    final knop = t.getRect(
        find.ancestor(of: find.byIcon(Icons.queue_music_rounded), matching: find.byType(IconButton)));
    expect(onderschrift.top, greaterThanOrEqualTo(knop.bottom - 0.5), reason: 'onder de knop, niet erover');
    expect(onderschrift.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('eronder'))).top + 0.5),
        reason: 'niet over het volume dat eronder kan staan');
    for (final e in voor.entries) {
      expect(_midden(t, e.key), closeTo(e.value, 0.01), reason: '${e.key}: het onderschrift duwt niets opzij');
    }
  });

  testWidgets('buiten een tv verandert er niets', (t) async {
    setTvModeForTest(false);
    await t.pumpWidget(_scherm(opEenLijn: false, wachtrij: wachtrij));
    final voor = {for (final i in [..._transport, ..._metOnderschrift]) i: t.getCenter(find.byIcon(i))};
    final eronder = t.getRect(find.byKey(const ValueKey('eronder')));
    await t.pumpWidget(_scherm(opEenLijn: true, wachtrij: wachtrij));
    for (final e in voor.entries) {
      expect(t.getCenter(find.byIcon(e.key)), e.value, reason: '${e.key}');
    }
    expect(t.getRect(find.byKey(const ValueKey('eronder'))), eronder);
  });

  test('aangesloten: de knoppenrij van Nu speelt staat op één lijn', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(
        main,
        contains('      TvEenLijn(\n      child: Focus(\n        canRequestFocus: false,\n'
            '        skipTraversal: true,\n        onKeyEvent: (_, e) => _omhoogNaarHoes(e),'));
  });
}
