/// Op de tv stonden Wachtrij, Speaker en Zones in de spelerbalk onderaan hoger dan de rest, en zo ook de volumerij van
/// een speaker in Nu speelt: dezelfde fout als de rij in Nu speelt van 14-12-2026 ("moeten mooi op dezelfde hoogte";
/// zie [TvEenLijn] en tv_een_lijn_test.dart). Hier op de echte spelerbalk en het echte speelscherm.
library;

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/knopbewegingen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hulp_nu_speelt.dart';

const _balk = Scaffold(body: Column(children: [Expanded(child: SizedBox()), PlayerBar()]));

Finder _merk(String label) => find.byWidgetPredicate((w) => w is TvLabelled && w.label == label);

/// De markering op de knop met dit onderschrift.
Future<void> _markeer(WidgetTester t, String label) async {
  final knop = find.descendant(of: _merk(label), matching: find.byType(IconButton));
  Focus.of(t.element(find.descendant(of: knop, matching: find.byType(MouseRegion)).last)).requestFocus();
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(milliseconds: 300));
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

    testWidgets('de knoppen blijven binnen de balk, en de tijdbalk staat waar hij stond', (t) async {
      await toonOp(t, Scherm.shield, kind: _balk);
      final balk = t.getRect(find.byType(PlayerBar));
      final speel = t.getRect(find.ancestor(of: find.byType(SpeelPauzeIcoon), matching: find.byType(IconButton)));
      expect(speel.top - balk.top, greaterThanOrEqualTo(4), reason: 'lucht boven ▶');
      // Gemeten op 15-12-2026, voor deze wijziging: de tijdrij van 74 tot 98 punten onder de bovenrand.
      final tijd = t.getRect(find.descendant(of: find.byType(PlayerBar), matching: find.byType(Slider)));
      expect(tijd.center.dy - balk.top, closeTo(86, 1.1));
      await ruimSchermOp(t);
    });

    testWidgets('het onderschrift staat onder zijn knop en raakt de tijdbalk niet', (t) async {
      await toonOp(t, Scherm.shield, kind: _balk);
      final tijd = t.getRect(find.descendant(of: find.byType(PlayerBar), matching: find.byType(Slider)));
      final voor = {for (final l in labels(t)) l: midden(t, l)};
      for (final l in labels(t)) {
        await _markeer(t, l);
        final o = t.getRect(find.text(l));
        final knop = t.getRect(find.descendant(of: _merk(l), matching: find.byType(IconButton)));
        expect(o.top, greaterThanOrEqualTo(knop.bottom - .5), reason: '$l: onder de knop');
        expect(o.bottom, lessThanOrEqualTo(tijd.center.dy - 6 + .5), reason: '$l: boven het bolletje van de tijdbalk');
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
