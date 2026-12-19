import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/fotomaat.dart';
import 'package:debridmusic/ui/kopbewerker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// De voorvertoning na "Gebruik deze" (Saber, 19-12-2026): elk scherm en het rondje, dan één keer Bewaar.
final _foto = Uint8List.fromList(img.encodeJpg(img.Image(width: 240, height: 260)));

typedef Bewaard = List<(Fotoplek, Map<String, String>)>;

Future<Bewaard> open(WidgetTester t,
    {Size scherm = const Size(1400, 1000),
    Map<KopScherm, KopInstelling?> vorige = const {},
    Map<KopScherm, KopInstelling?> huidig = const {},
    KopInstelling? rond,
    Fotoplek plek = Fotoplek.alle,
    KopScherm begin = KopScherm.pc,
    Object? fout,
    bool klaar = true}) async {
  t.view.physicalSize = scherm;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final b = <(Fotoplek, Map<String, String>)>[];
  await t.pumpWidget(MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(
      body: KopBewerker.foto(
        naam: 'Pat Krimson',
        beeld: _foto,
        vorige: vorige,
        huidig: huidig,
        huidigRond: rond,
        plek: plek,
        begin: begin,
        bronMaat: const Size(2357, 2560),
        bewaarFoto: (p, k) async {
          if (fout != null) throw fout;
          b.add((p, k));
        },
      ),
    ),
  ));
  if (klaar) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  }
  await t.pump();
  return b;
}

final _bewaar = find.byKey(const ValueKey('kop-opslaan'));
bool aan(WidgetTester t) => t.widget<FilledButton>(_bewaar).onPressed != null;

void main() {
  testWidgets('alle schermen en het rondje naast elkaar, en meteen te bewaren', (t) async {
    final b = await open(t);
    for (final s in [...KopScherm.values.map((s) => s.name), 'rond']) {
      expect(find.byKey(ValueKey('kop-scherm-$s')), findsOneWidget, reason: s);
    }
    expect(find.textContaining('2357 × 2560', findRichText: true), findsOneWidget);
    expect(find.textContaining('Haarscherp', findRichText: true), findsOneWidget);
    expect(aan(t), isTrue);
    await t.tap(_bewaar);
    await t.pumpAndSettle();
    final (plek, koppen) = b.single;
    expect(plek, Fotoplek.alle);
    expect(koppen, {'kop_pc': '', 'kop_tv': '', 'kop_gsm': '', 'kop_staand': '', 'kop_rond': ''},
        reason: 'niets bijgesteld: de app kiest zelf, op het gezicht');
  });

  testWidgets('wat je bijstelt gaat mee, ook het rondje', (t) async {
    final b = await open(t);
    await t.tap(find.byKey(const ValueKey('kop-scherm-rond')));
    await t.pump();
    expect(find.byKey(const ValueKey('kop-onderrand')), findsNothing, reason: 'een rondje heeft geen eigen hoogte');
    await t.tap(find.byKey(const ValueKey('kop-groter')));
    await t.pump();
    await t.drag(find.byKey(const ValueKey('kop-foto')), const Offset(0, -20));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kop-scherm-gsm')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kop-omhoog')));
    await t.pump();
    await t.tap(_bewaar);
    await t.pumpAndSettle();
    final k = b.single.$2;
    expect(KopInstelling.lees(k['kop_rond'])!.zoom, closeTo(1.1, .001));
    expect(KopInstelling.lees(k['kop_gsm']), isNotNull);
    expect(k['kop_pc'], '');
  });

  testWidgets('voor één plek: alleen die schermen, en alleen die uitsneden', (t) async {
    final b = await open(t);
    await t.tap(find.byKey(const ValueKey('foto-plek-staand')));
    await t.pump();
    expect(find.byKey(const ValueKey('kop-scherm-pc')), findsNothing);
    expect(find.byKey(const ValueKey('kop-kader-gsm')), findsOneWidget);
    await t.tap(_bewaar);
    await t.pumpAndSettle();
    expect(b.single.$1, Fotoplek.staand);
    expect(b.single.$2.keys, ['kop_gsm', 'kop_staand']);
  });

  testWidgets('toonde de kop de naam of was hij hoger, dan blijft dat met de nieuwe foto', (t) async {
    final b = await open(t, vorige: const {
      KopScherm.pc: KopInstelling(fx: .9, fy: .9, zoom: 2, naam: true),
      KopScherm.gsm: KopInstelling(fx: .9, fy: .9, hoogte: 380),
      KopScherm.tv: KopInstelling(fx: .9, fy: .9, zoom: 2),
    });
    await t.tap(_bewaar);
    await t.pumpAndSettle();
    final k = b.single.$2;
    final pc = KopInstelling.lees(k['kop_pc'])!, gsm = KopInstelling.lees(k['kop_gsm'])!;
    expect(pc.naam, isTrue);
    expect(pc.zoom, 1, reason: 'de uitsnede was van de oude foto');
    expect(pc.fx, isNot(closeTo(.9, .01)));
    expect(gsm.hoogte, 380);
    expect(k['kop_tv'], '');
  });

  testWidgets('zolang er nog niet naar het gezicht gekeken is, kan je niet bewaren', (t) async {
    await open(t, klaar: false);
    // Een tweede foto: de eerste kan van een vorige toets al bekend zijn.
    await t.pumpWidget(MaterialApp(
        home: KopBewerker.foto(
            naam: 'x',
            beeld: Uint8List.fromList(img.encodeJpg(img.Image(width: 333, height: 200))),
            bewaarFoto: (_, __) async {})));
    expect(aan(t), isFalse);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await t.pump();
    expect(aan(t), isTrue);
  });

  testWidgets('niet bewaard: het venster blijft open', (t) async {
    await open(t, fout: 'De pc is weg');
    await t.tap(_bewaar);
    await t.pump();
    expect(find.textContaining('De pc is weg'), findsOneWidget);
    expect(aan(t), isTrue);
  });

  for (final (naam, maat) in const [
    ('gsm', Size(411, 890)),
    ('gsm liggend', Size(890, 411)),
    ('kleine gsm liggend', Size(780, 360)),
    ('iPad staand', Size(834, 1194)),
    ('iPad liggend', Size(1194, 834)),
    ('pc', Size(2560, 1350)),
  ]) {
    testWidgets('past op $naam, en Bewaar is te bereiken', (t) async {
      final b = await open(t, scherm: maat, begin: KopScherm.gsm);
      for (final s in ['pc', 'rond', 'gsm']) {
        await t.ensureVisible(find.byKey(ValueKey('kop-scherm-$s')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(ValueKey('kop-scherm-$s')));
        await t.pump();
        final kader = t.getSize(find.byKey(ValueKey('kop-kader-$s')));
        expect(kader.height, greaterThan(130), reason: 'te klein om te schuiven: $s op $naam');
      }
      await t.ensureVisible(_bewaar);
      await t.pumpAndSettle();
      await t.tap(_bewaar);
      await t.pumpAndSettle();
      expect(b, hasLength(1));
      expect(t.takeException(), isNull);
    });
  }

  test('het oordeel telt het scherm waar hij het slechtst uitkomt', () {
    expect(fotoOordeel(2357, 2560), FotoOordeel.haarscherp);
    expect(fotoOordeel(1920, 1080), FotoOordeel.scherp);
    expect(fotoOordeel(1000, 1000), FotoOordeel.zacht);
    expect(fotoOordeel(1280, 720), FotoOordeel.teKlein);
    expect(fotoOordeel(283, 186), FotoOordeel.teKlein);
    expect(fotoOordeel(0, 0), isNull);
  });
}
