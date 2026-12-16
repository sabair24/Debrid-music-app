/// Waar het midden van een logo zit, gemeten op wat je ervan ziet ([zichtbaarMidden]). Op het speelscherm zelf staat
/// dat in nu_speelt_foto_groter_test.dart.
library;

import 'dart:typed_data';

import 'package:debridmusic/ui/logo_midden.dart';
import 'package:flutter_test/flutter_test.dart';

/// Een beeld van [breed] × 100, met per rij de dekking die [dekking] geeft.
Uint8List _beeld(int breed, int Function(int x, int y) dekking) {
  final b = Uint8List(breed * 100 * 4);
  for (var y = 0; y < 100; y++) {
    for (var x = 0; x < breed; x++) {
      b[(y * breed + x) * 4 + 3] = dekking(x, y);
    }
  }
  return b;
}

void main() {
  test('lege ruimte bovenin: het midden ligt lager dan de helft', () {
    expect(zichtbaarMidden(_beeld(50, (_, y) => y >= 40 ? 255 : 0), 50, 100), .7);
  });

  test('helemaal gevuld, of evenveel ruimte boven en onder: de helft', () {
    expect(zichtbaarMidden(_beeld(50, (_, __) => 255), 50, 100), .5);
    expect(zichtbaarMidden(_beeld(50, (_, y) => y >= 20 && y < 80 ? 255 : 0), 50, 100), .5);
  });

  test('een zweem (schaduw, gloed) en een los puntje tellen niet mee', () {
    expect(zichtbaarMidden(_beeld(50, (_, y) => y >= 40 ? 255 : 20), 50, 100), .7);
    expect(zichtbaarMidden(_beeld(400, (x, y) => y >= 40 || (y == 3 && x == 7) ? 255 : 0), 400, 100), .7);
  });

  test('niets te zien: geen midden', () {
    expect(zichtbaarMidden(_beeld(50, (_, __) => 0), 50, 100), isNull);
  });

  testWidgets('een bestand dat geen beeld is: het gewone midden, en geen fout', (t) async {
    final kapot = Uint8List.fromList(List.filled(300, 7));
    expect(logoMidden(kapot), isNull);
    expect(await t.runAsync(() => meetLogoMidden(kapot)), .5);
    expect(logoMidden(kapot), .5, reason: 'onthouden: niet bij elk nummer opnieuw');
  });
}
