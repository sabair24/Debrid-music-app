import 'dart:convert';
import 'dart:typed_data';

import 'package:debridmusic/foto_op_pagina.dart';
import 'package:debridmusic/ui/foto_zoeken.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// "Zoek op Google" in "Foto kiezen" (Saber, 19-12-2026).
Uint8List foto(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h), quality: 40));

String uitslag({String adres = 'https://site.be/a.jpg', int w = 2000, int h = 1500, List<String> groter = const []}) =>
    jsonEncode({'adres': adres, 'w': w, 'h': h, 'groter': groter, 'pagina': 'https://www.google.com/search?q=x'});

void main() {
  test('het antwoord van de pagina, ook als het venster er nog eens aanhalingstekens om zet', () {
    final f = leesFotoOpPagina(uitslag())!;
    expect((f.adres, f.breedte, f.hoogte, f.pagina), ('https://site.be/a.jpg', 2000, 1500, 'https://www.google.com/search?q=x'));
    expect(leesFotoOpPagina(jsonEncode(uitslag())), f);
    for (final leeg in [null, '', '""', 'klein', 'null', '{', 12, '{"adres":"x"}']) {
      expect(leesFotoOpPagina(leeg), isNull, reason: '$leeg');
    }
  });

  test('geen adres op het eigen netwerk, ook niet als een pagina dat zegt', () {
    for (final u in ['http://192.168.0.1/a.jpg', 'http://localhost/a.jpg', 'file:///c:/a.jpg', 'data:image/png;base64,x']) {
      expect(leesFotoOpPagina(uitslag(adres: u)), isNull, reason: u);
    }
  });

  test('een miniatuur is geen foto, en wordt apart herkend', () {
    expect(alleenMiniatuur('klein'), isTrue);
    expect(alleenMiniatuur('"klein"'), isTrue);
    expect(alleenMiniatuur(''), isFalse);
    expect(alleenMiniatuur(uitslag()), isFalse);
  });

  test('Google begint bij grote afbeeldingen, met de woorden erin', () {
    final u = googleAfbeeldingen('Beyoncé & Jay-Z');
    expect(u.host, 'www.google.com');
    expect(u.queryParameters, {'udm': '2', 'tbs': 'isz:l', 'q': 'Beyoncé & Jay-Z'});
  });

  group('de volle foto', () {
    test('DE KERN: de grootste van alle adressen die ervan bekend zijn', () async {
      final gevraagd = <(String, String?)>[];
      final f = leesFotoOpPagina(uitslag(w: 800, h: 600, groter: ['https://site.be/groot.jpg']))!;
      final r = await haalVolleFoto(f, web: (a, van) async {
        gevraagd.add((a, van));
        return a.endsWith('groot.jpg') ? foto(2400, 1800) : foto(800, 600);
      });
      expect(r!.adres, 'https://site.be/groot.jpg');
      expect(gevraagd, [('https://site.be/groot.jpg', 'https://www.google.com/')]);
    });

    test('een "grotere" die kleiner is, wint niet', () async {
      final f = leesFotoOpPagina(uitslag(groter: ['https://site.be/klein.jpg']))!;
      final r = await haalVolleFoto(f, web: (a, _) async => a.endsWith('klein.jpg') ? foto(300, 200) : foto(2000, 1500));
      expect(r!.adres, 'https://site.be/a.jpg');
    });

    test('weigert de site de app, dan geeft de pagina hem; en anders niets', () async {
      final f = leesFotoOpPagina(uitslag())!;
      final b = foto(2000, 1500);
      expect((await haalVolleFoto(f, web: (_, __) async => null, uitPagina: (_) async => b))!.bytes, b);
      expect(await haalVolleFoto(f, web: (_, __) async => null, uitPagina: (_) async => null), isNull);
      final pagina = Uint8List.fromList(utf8.encode('<html>${'nee ' * 100}</html>'));
      expect(await haalVolleFoto(f, web: (_, __) async => pagina), isNull, reason: 'een webpagina is geen foto');
    });

    test('een grotere op het eigen netwerk wordt niet gevraagd', () async {
      final f = leesFotoOpPagina(uitslag(groter: ['http://192.168.0.1/groot.jpg']))!;
      final gevraagd = <String>[];
      await haalVolleFoto(f, web: (a, _) async {
        gevraagd.add(a);
        return foto(2000, 1500);
      });
      expect(gevraagd, ['https://site.be/a.jpg']);
    });
  });

  group('de balk', () {
    Future<void> toon(WidgetTester t, {FotoOpPagina? f, bool mini = false, bool bezig = false, String? fout, VoidCallback? ja, double breed = 360}) async {
      t.view.physicalSize = Size(breed, 400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(children: [
            const Spacer(),
            FotoZoekBalk(foto: f, miniatuur: mini, bezig: bezig, fout: fout, gebruik: ja ?? () {}),
          ]),
        ),
      ));
    }

    bool aan(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('zoek-gebruik'))).onPressed != null;

    testWidgets('altijd de maat en of dat genoeg is', (t) async {
      var keer = 0;
      await toon(t, f: leesFotoOpPagina(uitslag(w: 2357, h: 2560)), ja: () => keer++);
      expect(find.text('2357 × 2560'), findsOneWidget);
      expect(find.text('Haarscherp op al je schermen'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('zoek-gebruik')));
      expect(keer, 1);
      await toon(t, f: leesFotoOpPagina(uitslag(w: 300, h: 400)));
      expect(find.text('Te klein, wordt wazig'), findsOneWidget);
      expect(aan(t), isTrue, reason: 'toch kiezen mag');
    });

    testWidgets('niets open, alleen een miniatuur, bezig, en een fout', (t) async {
      await toon(t);
      expect(find.text('Tik op een foto om hem groot te zien.'), findsOneWidget);
      expect(aan(t), isFalse);
      await toon(t, mini: true);
      expect(find.text('Deze site geeft de foto alleen klein. Kies een andere.'), findsOneWidget);
      expect(aan(t), isFalse);
      await toon(t, f: leesFotoOpPagina(uitslag()), bezig: true);
      expect(aan(t), isFalse);
      await toon(t, f: leesFotoOpPagina(uitslag()), fout: 'Deze site geeft de foto niet aan de app. Kies een andere.', breed: 320);
      expect(find.byKey(const ValueKey('zoek-fout')), findsOneWidget);
      expect(aan(t), isTrue);
      expect(t.takeException(), isNull);
    });
  });
}
