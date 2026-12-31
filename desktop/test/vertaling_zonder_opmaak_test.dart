// Het vertaalmodel zet er soms zelf opmaak bij: op de albumpagina van Adele stond "**30** is het vierde studioalbum…"
// (Shield, 31-12-2026). 22 van de 430 bewaarde vertalingen op de pc droegen sterretjes.
import 'dart:io';

import 'package:debridmusic/ai.dart';
import 'package:debridmusic/vertaler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('vet, schuin en kopjes gaan weg; de tekst blijft', () {
    expect(zonderOpmaak('**30** is het vierde album'), '30 is het vierde album');
    expect(zonderOpmaak('Het album *On the 6* en *25*.'), 'Het album On the 6 en 25.');
    expect(zonderOpmaak('# Adele\n\n**Achtergrond**\nTekst'), 'Adele\n\nAchtergrond\nTekst');
  });

  test('sterretjes die bij een naam horen blijven staan', () {
    for (final t in ["F**kin' Perfect en F**k You", 'M*A*S*H', '5 * 3 * 2', '*NSYNC', "*NSYNC won van *NSYNC", 'Nummer #1 blijft']) {
      expect(zonderOpmaak(t), t);
    }
  });

  test('wat al bewaard is en wat nieuw binnenkomt, zonder opmaak', () async {
    final map = Directory.systemTemp.createTempSync('vertaling');
    final v = Vertaler.instantie;
    final (oudeMap, oudeVraag) = (v.map, v.vraag);
    addTearDown(() {
      v.map = oudeMap;
      v.vraag = oudeVraag;
      map.deleteSync(recursive: true);
    });
    v.map = map.path;
    const oud = 'The thirtieth record she made with her band', nieuw = 'The next record she made with her band';
    File('${map.path}/${vertaalSleutel(oud)}.txt').writeAsStringSync('**30** is het album');
    v.vraag = (t) async => 'Het album *25*';
    expect(await v.naarNederlands(oud), '30 is het album');
    expect(v.alKlaar(oud), '30 is het album');
    expect(await v.naarNederlands(nieuw), 'Het album 25');
    expect(File('${map.path}/${vertaalSleutel(nieuw)}.txt').readAsStringSync(), 'Het album 25');
  });

  test('de vraag zelf wil platte tekst', () {
    expect(vertaalBody('x')['system'], contains('zonder opmaak'));
  });
}
