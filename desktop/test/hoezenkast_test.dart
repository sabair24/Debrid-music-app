// De Shield hield van elk album de hoes in het geheugen (Saber, 18-12-2026: 836 MB, en het systeem sloot de app telkens
// af). Een tv houdt nu alleen wat in beeld is of net was, hoogstens [HoezenKast.plafond].
import 'dart:typed_data';

import 'package:debridmusic/hoezenkast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Uint8List hoes(int lengte) => Uint8List(lengte);

  test('zonder plafond blijft alles liggen: elk toestel behalve een tv', () {
    final k = HoezenKast();
    for (var i = 0; i < 1448; i++) {
      k['$i'] = hoes(1000);
    }
    expect(k.aantal, 1448);
    expect(k.bytes, 1448000);
  });

  test('DE KERN: met een plafond gaat eruit wat het langst niet gevraagd werd, en dat wordt gemeld', () {
    final weg = <String>[];
    final k = HoezenKast(bijWeg: (pad, _) => weg.add(pad))..plafond = 3000;
    k['a'] = hoes(1000);
    k['b'] = hoes(1000);
    k['c'] = hoes(1000);
    k.raak('a'); // nog in beeld
    k['d'] = hoes(1000);
    expect(weg, ['b']);
    expect(k.paden, ['c', 'a', 'd']);
    expect(k.bytes, 3000);
  });

  test('een hoes die groter is dan het plafond blijft staan: hij is net gevraagd', () {
    final k = HoezenKast()..plafond = 500;
    k['a'] = hoes(400);
    k['groot'] = hoes(2000);
    expect(k.paden, ['groot']);
  });

  test('dezelfde plaat nog eens telt niet dubbel', () {
    final k = HoezenKast()..plafond = 10000;
    k['a'] = hoes(1000);
    k['a'] = hoes(1500);
    expect(k.bytes, 1500);
    expect(k.aantal, 1);
  });

  test('krimpen houdt het laatst gevraagde, en wat er speelt', () {
    final weg = <String>[];
    final k = HoezenKast(bijWeg: (pad, _) => weg.add(pad));
    for (final p in ['speelt', 'a', 'b', 'c']) {
      k[p] = hoes(1000);
    }
    k.krimp(2000, behalve: {'speelt'});
    expect(weg, ['a', 'b']);
    expect(k.paden, ['speelt', 'c']);
  });

  test('een plafond zetten geldt meteen voor wat er al lag', () {
    final k = HoezenKast();
    k['a'] = hoes(1000);
    k['b'] = hoes(1000);
    k.plafond = 1000;
    expect(k.paden, ['b']);
  });

  test('herschikken: een ander pad telt niet dubbel, twee op één pad houdt de laatste, en zonder pad gaat hij eruit', () {
    final weg = <String>[];
    final k = HoezenKast(bijWeg: (pad, _) => weg.add(pad));
    for (final p in ['a', 'b', 'c', 'd']) {
      k[p] = hoes(1000);
    }
    final vanA = k['a'];
    k.herschik((pad, _) => switch (pad) { 'a' => 'b', 'b' => 'x', 'c' => null, _ => pad });
    expect(k.paden, ['b', 'x', 'd']);
    expect(identical(k['b'], vanA), isTrue);
    expect(k.bytes, 3000);
    expect(weg, ['c']);
  });
}
