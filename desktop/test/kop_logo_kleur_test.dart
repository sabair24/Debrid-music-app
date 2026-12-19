import 'dart:typed_data';

import 'package:debridmusic/ui/kop_logo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Het logo op de artiestpagina krijgt de kleur van de tekst, behalve als je het dan niet meer kan lezen (Saber, 19-12-2026: "Bij
/// artiesten pagina komt logo er niet uit", een zwart blok bij 3 Doors Down).
const int b = 260, h = 96;

/// Een "letter": een blok van 16 breed en 50 hoog, met [rand] eromheen.
void _letters(img.Image beeld, img.Color kleur, {img.Color? rand, int dik = 0}) {
  for (var x = 24; x < b - 30; x += 34) {
    if (rand != null) img.fillRect(beeld, x1: x - dik, y1: 23 - dik, x2: x + 15 + dik, y2: 72 + dik, color: rand);
    img.fillRect(beeld, x1: x, y1: 23, x2: x + 15, y2: 72, color: kleur);
  }
}

img.Image _leeg() => img.Image(width: b, height: h, numChannels: 4);
final _wit = img.ColorRgba8(255, 255, 255, 255), _zwart = img.ColorRgba8(0, 0, 0, 255);
final _oranje = img.ColorRgba8(220, 70, 10, 255);

/// Een dichte plaat met een doorzichtig randje, zoals die van 3 Doors Down.
img.Image _plaat() {
  final i = _leeg();
  img.fillRect(i, x1: 3, y1: 3, x2: b - 4, y2: h - 4, color: _zwart);
  _letters(i, _oranje);
  return i;
}

img.Image _los({img.Color? rand}) {
  final i = _leeg();
  _letters(i, _wit, rand: rand, dik: 3);
  return i;
}

Uint8List _png(img.Image i) => Uint8List.fromList(img.encodePng(i));
bool _meet(img.Image i) => verliestLetters(i.getBytes(order: img.ChannelOrder.rgba), i.width, i.height);

void main() {
  test('DE KERN: een dichte plaat verliest zijn letters, losse letters niet', () {
    expect(_meet(_plaat()), isTrue);
    final eenLetter = _leeg();
    img.fillRect(eenLetter, x1: 3, y1: 3, x2: b - 4, y2: h - 4, color: _zwart);
    img.fillRect(eenLetter, x1: 100, y1: 23, x2: 115, y2: 72, color: _oranje);
    expect(_meet(eenLetter), isTrue, reason: 'ook met weinig erop blijft er van een plaat alleen een blok over');
    // Een ovaal, zoals bij Aqua: dat vult zijn rechthoek niet, en ook daar verdwijnen de letters in.
    final ovaal = _leeg();
    img.fillRect(ovaal, x1: 8, y1: 14, x2: b - 9, y2: h - 15, color: _zwart, radius: 34);
    _letters(ovaal, _oranje);
    expect(_meet(ovaal), isTrue);
    expect(_meet(_los()), isFalse, reason: 'witte letters: precies waarvoor de kleur van de tekst er is');
    expect(_meet(_los(rand: _zwart)), isFalse, reason: 'een lijntje om een letter is geen plaat');
    expect(_meet(_leeg()), isFalse);
    expect(verliestLetters(Uint8List(0), 0, 0), isFalse);
  });

  Future<void> toon(WidgetTester t, Uint8List logo) => t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: KopLogo(logo: logo, kleur: Colors.brown, hoogte: 64, breedte: 300, terugval: const Text('3 DOORS DOWN')),
        ),
      ));
  Image beeld(WidgetTester t) => t.widget<Image>(find.byType(Image));
  double zicht(WidgetTester t) =>
      t.widget<Opacity>(find.descendant(of: find.byType(KopLogo), matching: find.byType(Opacity))).opacity;
  Future<void> rust(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump();
    }
  }

  testWidgets('de plaat houdt zijn kleuren, en flitst niet eerst als een blok', (t) async {
    final plaat = _png(_plaat());
    await toon(t, plaat);
    expect(zicht(t), 0);
    await rust(t);
    expect(zicht(t), 1);
    expect(beeld(t).color, isNull);
    expect(beeld(t).colorBlendMode, isNull);
    expect(logoEigenKleur(plaat), isTrue);
  });

  testWidgets('losse letters krijgen de kleur van de tekst, ook na een andere artiest', (t) async {
    await toon(t, _png(_plaat()));
    await rust(t);
    await toon(t, _png(_los()));
    await rust(t);
    expect(zicht(t), 1);
    expect(beeld(t).color, Colors.brown);
    expect(beeld(t).colorBlendMode, BlendMode.srcIn);
  });

  testWidgets('een kapot bestand: de naam in letters', (t) async {
    await toon(t, Uint8List.fromList(List.filled(200, 7)));
    await rust(t);
    expect(find.text('3 DOORS DOWN'), findsOneWidget);
  });
}
