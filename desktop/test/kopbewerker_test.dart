/// "Kop aanpassen" op pc, Mac en iPad: rechtstreeks op de foto, per scherm apart (Saber, 17-10-2026).
library;

import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/ui/kopbewerker.dart';
import 'package:debridmusic/ui/kopfoto.dart';

/// Een staande foto zoals die van *NSYNC (599 × 688), klein gehouden.
final _foto = Uint8List.fromList(img.encodePng(img.Image(width: 120, height: 138)));

class _Bewaard {
  final lijst = <(KopScherm, KopInstelling?)>[];
}

Future<_Bewaard> _open(WidgetTester t, {Map<KopScherm, KopInstelling?> huidig = const {}, KopScherm begin = KopScherm.pc}) async {
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final b = _Bewaard();
  await t.pumpWidget(MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(
      body: KopBewerker(
        naam: '*NSYNC',
        beeld: _foto,
        huidig: huidig,
        begin: begin,
        bronMaat: const Size(120, 138),
        bewaar: (s, i) async => b.lijst.add((s, i)),
      ),
    ),
  ));
  await t.pump();
  return b;
}

bool _opslaanAan(WidgetTester t) => t.widget<FilledButton>(find.byKey(const ValueKey('kop-opslaan'))).onPressed != null;

void main() {
  testWidgets('drie schermen om uit te kiezen, en het kader heeft de vorm van dat scherm', (t) async {
    await _open(t);
    for (final s in KopScherm.values) {
      expect(find.byKey(ValueKey('kop-scherm-${s.name}')), findsOneWidget);
    }
    Size kader(KopScherm s) => t.getSize(find.byKey(ValueKey('kop-kader-${s.name}')));
    final pc = kader(KopScherm.pc);
    // Het scherm waar je op zit: het echte venster (1400 breed, en de kop 40 % daarvan), niet een vaste maat.
    expect(pc.width / (pc.height - 24), closeTo(1400 / 560, .02));
    await t.tap(find.byKey(const ValueKey('kop-scherm-tv')));
    await t.pump();
    final tv = kader(KopScherm.tv);
    expect(tv.width / (tv.height - 24), closeTo(960 / 435, .02));
    await t.tap(find.byKey(const ValueKey('kop-scherm-gsm')));
    await t.pump();
    final gsm = kader(KopScherm.gsm);
    // Alleen de foto met de naam erop (sinds 27-10-2026): de feiten en de knoppen staan eronder.
    expect(gsm.width / (gsm.height - 24), closeTo(411 / 477, .02), reason: '440 foto, en 37 achter de statusbalk');
    // Een iPad rechtop: een eigen, bijna vierkant kader (Saber, 17-10-2026).
    await t.tap(find.byKey(const ValueKey('kop-scherm-staand')));
    await t.pump();
    final staand = kader(KopScherm.staand);
    expect(staand.width / (staand.height - 24), closeTo(834 / 431, .02), reason: 'gemeten op de echte kop');
    expect(find.text('iPad rechtop'), findsOneWidget);
  });

  testWidgets('slepen verschuift de foto, en Opslaan bewaart alleen dat scherm', (t) async {
    final b = await _open(t);
    await t.tap(find.byKey(const ValueKey('kop-scherm-tv')));
    await t.pump();
    expect(_opslaanAan(t), isFalse, reason: 'nog niets veranderd');
    // Op een tv zet de app de foto kleiner dan vullend, en dat staat er ook: anders versprong het getal bij de eerste klik.
    expect(find.text('53 %'), findsOneWidget);
    // Omhoog slepen: de foto schuift omhoog, dus er komt een lager stuk in beeld.
    await t.drag(find.byKey(const ValueKey('kop-foto')), const Offset(0, -60));
    await t.pump();
    expect(_opslaanAan(t), isTrue);
    await t.tap(find.byKey(const ValueKey('kop-opslaan')));
    await t.pump();
    expect(b.lijst, hasLength(1));
    expect(b.lijst.single.$1, KopScherm.tv);
    final i = b.lijst.single.$2!;
    // Waar de app zelf begon (de foto is in een toets nog niet bekeken, dus op de maat uit de kop):
    const vak = Size(960, 435);
    Rect plek(KopInstelling? i) => KopFoto.plekVoor(
        vak: vak, maat: const Size(120, 138), blik: null, instelling: i, smal: false, bovenRand: 75, tv: true);
    final schaal = t.getSize(find.byKey(const ValueKey('kop-foto'))).width / vak.width;
    final voor = plek(null), na = plek(i);
    expect(voor.width, lessThan(vak.width), reason: 'op een tv staat de foto naast de tekst, niet eronder');
    expect(na.top, closeTo(voor.top - 60 / schaal, 2), reason: '60 punten omhoog slepen is 60 punten omhoog');
    expect(na.left, closeTo(voor.left, 2), reason: 'opzij gebeurt er niets');
    expect(na.width, closeTo(voor.width, 2), reason: 'de foto wordt niet groter bij de eerste aanraking');
  });

  testWidgets('scrollen zoomt in', (t) async {
    final b = await _open(t);
    final midden = t.getCenter(find.byKey(const ValueKey('kop-foto')));
    final muis = TestPointer(1, PointerDeviceKind.mouse);
    await t.sendEventToBinding(muis.hover(midden));
    await t.sendEventToBinding(muis.scroll(const Offset(0, -300)));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kop-opslaan')));
    await t.pump();
    expect(b.lijst.single.$2!.zoom, greaterThan(1.4));
  });

  testWidgets('de onderrand slepen maakt de kop hoger', (t) async {
    final b = await _open(t, begin: KopScherm.tv);
    await t.drag(find.byKey(const ValueKey('kop-onderrand')), const Offset(0, 40));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kop-opslaan')));
    await t.pump();
    expect(b.lijst.single.$2!.hoogte, greaterThan(360), reason: 'de gewone tv-kop is 360 onder de balk');
  });

  testWidgets('Herstel geeft het scherm terug aan de app, en de andere schermen blijven staan', (t) async {
    const tv = KopInstelling(fx: .6, fy: .2, zoom: 1.3);
    const gsm = KopInstelling(fx: .5, fy: .25);
    final b = await _open(t, huidig: {KopScherm.tv: tv, KopScherm.gsm: gsm}, begin: KopScherm.tv);
    expect(find.text('Zelf ingesteld'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('kop-herstel')));
    await t.pump();
    expect(find.text('De app kiest zelf, op de gezichten'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('kop-opslaan')));
    await t.pump();
    expect(b.lijst, [(KopScherm.tv, null)]);
  });

  test('de kadermaten zijn die van de echte koppen', () {
    // Zie `kTvKopZicht` (360) en de tv-balk (75): een kader dat niet de echte maat heeft,
    // laat je iets instellen wat je daarna niet ziet.
    expect(kTvKopZicht, 360);
    expect(kopKader(KopScherm.tv).maat, const Size(960, 435));
    expect(kopKader(KopScherm.tv).balk, 75);
    expect(kopKader(KopScherm.gsm).smal, isTrue);
  });

  testWidgets('draai je de iPad terwijl het openstaat, dan blijft het kader dat van het scherm waarmee je begon', (t) async {
    await _open(t);
    double vorm() {
      final k = t.getSize(find.byKey(const ValueKey('kop-foto')));
      return k.width / k.height;
    }

    final eerst = vorm();
    t.view.physicalSize = const Size(1000, 1400);
    await t.pump();
    expect(vorm(), closeTo(eerst, .01));
  });

  testWidgets('op de pc gaat bij een nieuwe hoogte de breedte van het venster mee, op de tv niet', (t) async {
    for (final (s, breed) in [(KopScherm.pc, 1400.0), (KopScherm.tv, null)]) {
      final b = await _open(t, begin: s);
      await t.drag(find.byKey(const ValueKey('kop-onderrand')), const Offset(0, 30));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kop-opslaan')));
      await t.pump();
      expect(b.lijst.single.$2!.breedte, breed, reason: s.name);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('de onderrand volgt de kop die je ziet, ook als er meer in staat dan je ooit instelde', (t) async {
    // 180 ingesteld, maar de naam en de knoppen maken er 300 van: 40 omlaag slepen is dan niet 220.
    final b = await _open(t, huidig: {KopScherm.pc: const KopInstelling(fx: .5, fy: .3, hoogte: 180)});
    final schaal = t.getSize(find.byKey(const ValueKey('kop-foto'))).width / 1400;
    await t.drag(find.byKey(const ValueKey('kop-onderrand')), const Offset(0, 40));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kop-opslaan')));
    await t.pump();
    expect(b.lijst.single.$2!.hoogte, greaterThan(300 + 10 / schaal));
  });
}
