/// Op de tv stonden Wachtrij, Speaker en Zones in de spelerbalk onderaan hoger dan de rest, en zo ook de volumerij van
/// een speaker in Nu speelt: dezelfde fout als de rij in Nu speelt van 14-12-2026 ("moeten mooi op dezelfde hoogte").
/// Sinds 17-12-2026 neemt het woord bij een knop nergens plaats in (ui/tv_onderschrift.dart). Hier op de echte
/// spelerbalk en het echte speelscherm.
library;

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/knopbewegingen.dart';
import 'package:debridmusic/ui/tv_onderschrift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

const _balk = TvOnderschriftLaag(child: Scaffold(body: Column(children: [Expanded(child: SizedBox()), PlayerBar()])));

Finder _merk(String label) => find.byWidgetPredicate((w) => w is TvLabelled && w.label == label);

/// De markering op de knop met dit onderschrift.
Future<void> _markeer(WidgetTester t, String label) async {
  final knop = find.descendant(of: _merk(label), matching: find.byType(IconButton));
  Focus.of(t.element(find.descendant(of: knop, matching: find.byType(MouseRegion)).last)).requestFocus();
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(laadLetters);
  setUp(() {
    CoverEnricher.vergeetArtiestGelezenVoorToets();
    zetArtiesten(['Live']);
  });

  group('de spelerbalk op de tv', () {
    List<String> labels(WidgetTester t) => [
          for (final w in t.widgetList<TvLabelled>(
              find.descendant(of: find.byType(PlayerBar), matching: find.byType(TvLabelled))))
            w.label,
        ];

    double midden(WidgetTester t, String label) =>
        t.getCenter(find.descendant(of: _merk(label), matching: find.byType(IconButton))).dy;

    testWidgets('DE KERN: alle knoppen op één lijn', (t) async {
      await toonOp(t, Scherm.shield, kind: _balk);
      expect(t.takeException(), isNull, reason: 'niets loopt over de rand');
      final lijn = t.getCenter(find.byType(SpeelPauzeIcoon)).dy;
      for (final i in [find.byType(ShuffleIcoon), find.byType(HerhaalIcoon)]) {
        expect(t.getCenter(i).dy, closeTo(lijn, .5));
      }
      final met = labels(t);
      expect(met, hasLength(3), reason: 'Wachtrij, Speaker en Zones');
      for (final l in met) {
        expect(midden(t, l), closeTo(lijn, .5), reason: l);
      }
      await ruimSchermOp(t);
    });

    testWidgets('de knoppen blijven binnen de balk, en de tijdbalk boven de rand die een tv kan wegsnijden', (t) async {
      await toonOp(t, Scherm.shield, kind: _balk);
      final balk = t.getRect(find.byType(PlayerBar));
      final speel = t.getRect(find.ancestor(of: find.byType(SpeelPauzeIcoon), matching: find.byType(IconButton)));
      expect(speel.top - balk.top, greaterThanOrEqualTo(4), reason: 'lucht boven ▶');
      // Tot 17-12-2026 hing hij 21 punten in die rand, omdat de rij erboven plaats vrijhield voor een woord.
      final tijd = t.getRect(find.descendant(of: find.byType(PlayerBar), matching: find.byType(Slider)));
      expect(tijd.bottom, lessThanOrEqualTo(540 - tvOverscan.bottom + 1.5));
      expect(tijd.top, greaterThanOrEqualTo(speel.bottom - .5), reason: 'niet over de knoppen');
      await ruimSchermOp(t);
    });

    testWidgets('het woord staat boven zijn knop, want eronder ligt de tijdbalk, en duwt niets opzij', (t) async {
      await toonOp(t, Scherm.shield, kind: _balk);
      final voor = {for (final l in labels(t)) l: midden(t, l)};
      for (final l in labels(t)) {
        await _markeer(t, l);
        final o = t.getRect(find.byKey(const ValueKey('tv-onderschrift')));
        expect(find.text(l), findsOneWidget);
        final knop = t.getRect(find.descendant(of: _merk(l), matching: find.byType(IconButton)));
        expect(o.bottom, lessThanOrEqualTo(knop.top + .5), reason: '$l: erboven, niet erover');
        expect(o.center.dx, closeTo(knop.center.dx, 1), reason: '$l: recht boven zijn eigen knop');
        for (final e in voor.entries) {
          expect(midden(t, e.key), closeTo(e.value, .01), reason: '${e.key} blijft staan');
        }
      }
      await ruimSchermOp(t);
    });
  });

  testWidgets('Nu speelt op de tv: Zachter en Harder op de lijn van de volumebalk', (t) async {
    await toonOp(t, Scherm.shield, kind: const NowPlayingScreen(), doel: NepDoel(volumeVan: 30));
    expect(t.takeException(), isNull);
    final balk = t.getCenter(find.byWidgetPredicate((w) => w is Slider && w.max == 100)).dy;
    expect(t.getCenter(find.text('30')).dy, closeTo(balk, .5));
    for (final l in ['Zachter', 'Harder']) {
      final knop = t.getCenter(find.descendant(of: _merk(l), matching: find.byType(IconButton)));
      expect(knop.dy, closeTo(balk, .5), reason: l);
    }
    await ruimSchermOp(t);
  });

  testWidgets('niet op een tv: de spelerbalk blijft zoals hij was', (t) async {
    await toonOp(t, Scherm.pc, kind: _balk);
    expect(t.takeException(), isNull);
    final balk = t.getRect(find.byType(PlayerBar));
    expect(t.getCenter(find.byType(SpeelPauzeIcoon)).dy, greaterThan(balk.top + 20));
    await ruimSchermOp(t);
  });
}
