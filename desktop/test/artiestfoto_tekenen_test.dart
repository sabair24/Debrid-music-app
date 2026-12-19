import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/ui/artiest_portret.dart';
import 'package:debridmusic/ui/kopfoto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Uint8List foto(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)));

void main() {
  const a = 'https://voorbeeld.be/a.jpg';
  late Directory map;
  final vroeger = FotoKast.vanWeb;
  setUp(() => map = Directory.systemTemp.createTempSync('dm_haler_'));
  tearDown(() {
    FotoKast.vanWeb = vroeger;
    artiestFotoHaler = ArtiestFotoHaler();
    map.deleteSync(recursive: true);
  });

  group('ophalen', () {
    test('op de pc van de schijf, en de site wordt maar één keer gevraagd', () async {
      var gevraagd = 0;
      FotoKast.vanWeb = (_) async {
        gevraagd++;
        return foto(3000, 2000);
      };
      final kast = FotoKast(() => map.path);
      final h = ArtiestFotoHaler(kast: () => kast);
      final klein = await h.haal(a, lang: kPortretLang);
      expect(img.decodeJpg(klein!)!.width, 512);
      expect(identical(h.inGeheugen(a, lang: kPortretLang), klein), isTrue, reason: 'anders decodeert elk beeld opnieuw');
      expect(h.inGeheugen(a, lang: 1920), isNull);
      await h.haal(a, lang: 1920);
      await ArtiestFotoHaler(kast: () => kast).haal(a, lang: 2560);
      expect(gevraagd, 1);
    });

    test('zonder pc van de site, en een eigen foto nooit', () async {
      final gevraagd = <String>[];
      FotoKast.vanWeb = (u) async {
        gevraagd.add(u);
        return foto(800, 600);
      };
      final h = ArtiestFotoHaler(map: () => map.path);
      expect(await h.haal(a, lang: 512), isNotNull);
      expect(await h.haal(eigenFotoAdres('a' * 40), lang: 512), isNull);
      expect(gevraagd, [a]);
    });

    test('twee vragers tegelijk kosten één keer ophalen', () async {
      var gevraagd = 0;
      FotoKast.vanWeb = (_) async {
        gevraagd++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return foto(800, 600);
      };
      final h = ArtiestFotoHaler();
      final r = await Future.wait([h.haal(a, lang: 512), h.haal(a, lang: 512)]);
      expect(identical(r[0], r[1]), isTrue);
      expect(gevraagd, 1);
    });

    test('alles wat gekozen is naar de pc, en wat er al ligt niet nog eens', () async {
      final gevraagd = <String>[];
      FotoKast.vanWeb = (u) async {
        gevraagd.add(u);
        return u.endsWith('weg.jpg') ? null : foto(900, 900);
      };
      final kast = FotoKast(() => map.path);
      const adressen = [a, 'https://voorbeeld.be/weg.jpg', a];
      expect(await vulFotoKast(kast, adressen, pauze: Duration.zero), (nieuw: 1, weg: 1));
      gevraagd.clear();
      expect(await vulFotoKast(kast, [a, eigenFotoAdres('b' * 40)], pauze: Duration.zero), (nieuw: 0, weg: 0));
      expect(gevraagd, isEmpty);
    });
  });

  test('een weggehaalde foto komt niet terug uit TheAudioDB, en "Geen foto" laat alleen het logo', () {
    final b = Uint8List(3);
    final art = ArtistArt(logo: 'l', logoBytes: b, backdrop: 'x', backdropBytes: b, thumb: 'y', thumbBytes: b, clearart: 'z', clearartBytes: b);
    final zonder = art.zonderFotos({'x'});
    expect(zonder.backdropBytes, isNull);
    expect(zonder.thumbBytes, same(b));
    final niets = art.zonderFotos(const {}, alles: true);
    expect([niets.backdropBytes, niets.thumbBytes, niets.clearartBytes, niets.cutoutBytes], everyElement(isNull));
    expect(niets.logoBytes, same(b));
    expect(identical(art.zonderFotos(const {}), art), isTrue);
  });

  test('een gezicht staat in een rondje in het midden', () {
    const gezicht = Rect.fromLTWH(.70, .10, .12, .18);
    final plek = KopFoto.plekVoor(
        vak: const Size(100, 100),
        maat: const Size(1600, 900),
        blik: const FotoBlik(Brandpunt(.76, .19), Size(1600, 900), gezicht),
        instelling: null,
        smal: true,
        rond: true);
    final midden = Offset(plek.left + gezicht.center.dx * plek.width, plek.top + gezicht.center.dy * plek.height);
    expect(midden.dx, closeTo(50, 12));
    expect(plek.left, lessThanOrEqualTo(0));
    expect(plek.right, greaterThanOrEqualTo(100), reason: 'een rondje is altijd vol');
    expect(plek.top, lessThanOrEqualTo(0));
    expect(plek.bottom, greaterThanOrEqualTo(100));
  });

  testWidgets('het portret toont de gekozen foto, en pas de oude als niemand de gekozen nog heeft', (t) async {
    Future<void> toon(String adres) async {
      await t.pumpWidget(MaterialApp(
          home: Center(child: GekozenPortret(adres: adres, maat: 60, hoek: 30, terugval: (_) => const Text('oud')))));
    }

    await t.runAsync(() async {
      final kast = FotoKast(() => map.path);
      await kast.bewaar(fotoHash(a), foto(900, 900));
      FotoKast.vanWeb = (_) async => null;
      artiestFotoHaler = ArtiestFotoHaler(kast: () => kast);
      await artiestFotoHaler.haal(a, lang: kPortretLang);
    });
    await toon(a);
    expect(find.byType(KopFoto), findsOneWidget, reason: 'hij lag al klaar: geen leeg beeld ertussen');
    expect(find.text('oud'), findsNothing);

    await toon('https://voorbeeld.be/weg.jpg');
    // De schijf antwoordt in een paar stappen, en elke stap komt pas aan bij het volgende beeld.
    for (var i = 0; i < 20 && find.text('oud').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump();
    }
    expect(find.text('oud'), findsOneWidget);
  });

  testWidgets('"Geen foto" is de naam in letters', (t) async {
    expect(ZonderFoto.letters('Pat Krimson'), 'PK');
    expect(ZonderFoto.letters('2 Be 3'), '23');
    expect(ZonderFoto.letters('Sade'), 'S');
    expect(ZonderFoto.letters('  '), '');
    expect(ZonderFoto.letters('Earth, Wind & Fire'), 'EF');
    await t.pumpWidget(const MaterialApp(home: Center(child: ZonderFoto(naam: 'Pat Krimson', maat: 40, hoek: 20))));
    expect(t.getSize(find.byType(ZonderFoto)), const Size(40, 40));
  });

  test('geen enkel scherm haalt een gekozen foto nog zelf van de site', () {
    final m = File('lib/main.dart').readAsStringSync();
    expect(RegExp(r'downloadImage\(url\)').allMatches(m), isEmpty);
    expect(RegExp(r'artiestFotoHaler\.haal\(').allMatches(m).length, greaterThanOrEqualTo(3));
  });
}
