/// Het volume in de brede spelerbalk (Saber, 30-12-2026: "ik wil in de speelbalk ook de volumen kunnen aanpassen, want
/// anders moet ik altij naar de nu spelend screen. zorg dat het mooi past en mooi oogt"). Op de echte balk, met de
/// echte letters, op de maat van elk scherm.
library;

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/ui/balk_volume.dart';
import 'package:debridmusic/ui/knopbewegingen.dart';
import 'package:debridmusic/zone_speler.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'hulp_nu_speelt.dart';

const _balk = Scaffold(body: Column(children: [Expanded(child: SizedBox()), PlayerBar()]));

ZoneStaat _tv({int volume = 51}) => ZoneStaat(
    id: 'dev:tv',
    naam: 'Tv in woonkamer',
    soort: ZoneSoort.tv,
    online: true,
    volume: volume,
    playing: true,
    trackId: 'x',
    titel: 'Vivre Ou Survivre',
    artiest: 'Daniel Balavoine',
    positionMs: 55000,
    durationMs: 214000,
    lengte: 12);

class _Speler extends NepSpeler {
  double _v = 80;
  @override
  double get volume => _v;
  @override
  void setVolume(double v) {
    _v = v;
    notifyListeners();
  }
}

class _Speaker extends NepDoel {
  _Speaker() : super(volumeVan: 40);
  final gezet = <int>[];
  @override
  Future<void> setVolume(int v) async => gezet.add(v);
}

final _volume = find.byKey(const ValueKey('balk-volume'));
final _knop = find.byKey(const ValueKey('balk-volume-knop'));
Finder _schuif(Finder in_) => find.descendant(of: in_, matching: find.byType(Slider));

double _zoneVolume(WidgetTester t) => t.element(find.byType(PlayerBar)).read<GekozenZone>().opAfstand!.volume;

void main() {
  setUpAll(laadLetters);
  setUp(() {
    CoverEnricher.vergeetArtiestGelezenVoorToets();
    zetArtiesten(['Live']);
  });

  test('de plek: naast de knoppen zodra daar ruimte is, anders als icoon', () {
    expect(balkVolumeBreedte(834), isNull, reason: 'iPad staand');
    expect(balkVolumeBreedte(1194), isNull, reason: 'iPad liggend');
    expect(balkVolumeBreedte(1440), greaterThanOrEqualTo(kBalkVolumeMin));
    expect(balkVolumeBreedte(1512), greaterThanOrEqualTo(kBalkVolumeMin));
    expect(balkVolumeBreedte(2560), kBalkVolumeMax);
    for (var b = 700.0; b <= 2560; b += 1) {
      final v = balkVolumeBreedte(b);
      if (v != null) expect(v, inInclusiveRange(kBalkVolumeMin, kBalkVolumeMax), reason: 'breedte $b');
    }
  });

  for (final s in [Scherm.mac, Scherm.pc, const Scherm('MacBook', Size(1512, 900)), const Scherm('pc klein', Size(1290, 800))]) {
    testWidgets('${s.naam} ${s.maat.width.round()}: een schuif boven het eind van de tijdbalk, niets schuift op', (t) async {
      // Zonder volume (de zone meldt er geen): zo stonden de knoppen er altijd.
      await toonOp(t, s, kind: _balk, opZone: _tv(volume: -1));
      expect(_volume, findsNothing);
      final speelWas = t.getCenter(find.byType(SpeelPauzeIcoon));
      final tijdWas = t.getRect(find.descendant(of: find.byType(PlayerBar), matching: find.byType(Slider)));
      await ruimSchermOp(t);

      await toonOp(t, s, kind: _balk, opZone: _tv());
      expect(t.takeException(), isNull);
      expect(_volume, findsOneWidget);
      expect(t.getCenter(find.byType(SpeelPauzeIcoon)), speelWas, reason: '▶ blijft in het midden');
      final sliders = find.descendant(of: find.byType(PlayerBar), matching: find.byType(Slider));
      expect(sliders, findsNWidgets(2));
      final vak = t.getRect(_volume), schuif = t.getRect(_schuif(_volume));
      final tijd = t.getRect(find.byWidgetPredicate((w) => w is Slider && w.max == 1));
      expect(tijd, tijdWas, reason: 'de tijdbalk blijft waar hij was');
      expect(vak.bottom, lessThanOrEqualTo(tijd.top + 1), reason: 'boven de tijdbalk');
      expect(vak.center.dy, closeTo(speelWas.dy, .5), reason: 'op één lijn met de knoppen');
      final zones = t.getRect(find.byKey(const ValueKey('zone-knop')));
      expect(vak.left, greaterThanOrEqualTo(zones.right), reason: 'niet over de zoneknop');
      expect(schuif.width, greaterThanOrEqualTo(80), reason: 'lang genoeg om te mikken');
      expect(find.descendant(of: _volume, matching: find.text('51')), findsOneWidget);
      await ruimSchermOp(t);
    });
  }

  testWidgets('DE KERN: schuiven in de balk zet het volume van de tv waar het speelt', (t) async {
    await toonOp(t, Scherm.mac, kind: _balk, opZone: _tv());
    final r = t.getRect(_schuif(_volume));
    await t.tapAt(Offset(r.left + r.width * .25, r.center.dy));
    await t.pump();
    expect(_zoneVolume(t), inInclusiveRange(10, 35));
    expect(find.descendant(of: _volume, matching: find.text('${_zoneVolume(t).round()}')), findsOneWidget);
    await ruimSchermOp(t);
  });

  testWidgets('het muiswiel boven de schuif: twee per tik, harder omhoog', (t) async {
    await toonOp(t, Scherm.mac, kind: _balk, opZone: _tv());
    final muis = TestPointer(1, PointerDeviceKind.mouse)..hover(t.getCenter(_volume));
    await t.sendEventToBinding(muis.scroll(const Offset(0, -100)));
    await t.pump();
    expect(_zoneVolume(t), 53);
    await t.sendEventToBinding(muis.scroll(const Offset(0, 100)));
    await t.sendEventToBinding(muis.scroll(const Offset(0, 100)));
    await t.pump();
    expect(_zoneVolume(t), 49);
    await ruimSchermOp(t);
  });

  testWidgets('een druk op het icoon dempt, nog een zet het terug zoals het was', (t) async {
    await toonOp(t, Scherm.mac, kind: _balk, opZone: _tv());
    await t.tap(find.byTooltip('Dempen'));
    await t.pump();
    expect(_zoneVolume(t), 0);
    await t.tap(find.byTooltip('Geluid weer aan'));
    await t.pump();
    expect(_zoneVolume(t), 51);
    await ruimSchermOp(t);
  });

  testWidgets('cast dit toestel naar een speaker, dan gaat het over die speaker, en de laatste stand komt aan', (t) async {
    final d = _Speaker();
    await toonOp(t, Scherm.mac, kind: _balk, doel: d);
    expect(find.descendant(of: _volume, matching: find.text('40')), findsOneWidget);
    final r = t.getRect(_schuif(_volume));
    final g = await t.startGesture(Offset(r.left + r.width * .4, r.center.dy));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(4, 0));
    }
    await t.pump();
    final eind = int.parse(t.widgetList<Text>(find.descendant(of: _volume, matching: find.byType(Text))).last.data!);
    await g.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(d.gezet.last, eind);
    expect(d.gezet.length, lessThan(8), reason: 'niet elke pixel naar de speaker');
    await ruimSchermOp(t);
  });

  testWidgets('speelt het op dit toestel zelf (pc, Mac), dan is het het volume van de app', (t) async {
    final sp = _Speler();
    await toonOp(t, Scherm.pc, kind: _balk, speler: sp);
    expect(find.descendant(of: _volume, matching: find.text('80')), findsOneWidget);
    final r = t.getRect(_schuif(_volume));
    await t.tapAt(Offset(r.center.dx, r.center.dy));
    await t.pump();
    expect(sp.volume, closeTo(50, 6));
    await ruimSchermOp(t);
  });

  for (final s in [Scherm.ipadStaand, Scherm.ipadLiggend, Scherm.gsmLiggend]) {
    testWidgets('${s.naam}: één icoon rechts, dat een schuif opent', (t) async {
      await toonOp(t, s, kind: _balk, opZone: _tv());
      expect(t.takeException(), isNull);
      expect(_volume, findsNothing);
      expect(_knop, findsOneWidget);
      final vak = t.getRect(_knop);
      expect(vak.right, lessThanOrEqualTo(s.maat.width - 10));
      expect(vak.left, greaterThan(t.getRect(find.byKey(const ValueKey('zone-knop'))).right - 1));
      await t.tap(_knop);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final blad = find.byKey(const ValueKey('balk-volume-blad'));
      expect(blad, findsOneWidget);
      expect(find.byType(PlayerBar), findsOneWidget);
      final b = t.getRect(blad);
      expect(b.right, lessThanOrEqualTo(s.maat.width - 18), reason: 'los van de rand');
      expect(b.bottom, lessThanOrEqualTo(t.getRect(find.byType(PlayerBar)).top - 8), reason: 'boven de balk, niet erover');
      final r = t.getRect(_schuif(blad));
      expect(r.width, greaterThanOrEqualTo(150));
      await t.tapAt(Offset(r.left + r.width * .25, r.center.dy));
      await t.pump();
      expect(_zoneVolume(t), inInclusiveRange(15, 35));
      expect(find.descendant(of: blad, matching: find.text('${_zoneVolume(t).round()}')), findsOneWidget,
          reason: 'het getal loopt mee terwijl het open staat');
      await ruimSchermOp(t);
    });
  }

  // Tot 30-12-2026 duwden het hart en "FLAC · 16/44.1" de titel daar helemaal weg, en liep het label over de rand.
  for (final s in [Scherm.ipadStaand, Scherm.gsmLiggend]) {
    testWidgets('${s.naam}: de titel is te lezen', (t) async {
      await toonOp(t, s, kind: _balk);
      expect(t.takeException(), isNull, reason: 'niets loopt over de rand');
      expect(t.getSize(find.text('They Stood Up for Love')).width, greaterThan(75));
      await ruimSchermOp(t);
    });
  }

  testWidgets('op de tv en op een staande gsm verandert er niets', (t) async {
    for (final s in [Scherm.shield, Scherm.gsm]) {
      await toonOp(t, s, kind: _balk, opZone: _tv());
      expect(_volume, findsNothing, reason: s.naam);
      expect(_knop, findsNothing, reason: s.naam);
      await ruimSchermOp(t);
    }
  });
}
