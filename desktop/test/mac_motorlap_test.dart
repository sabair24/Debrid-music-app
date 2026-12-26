/// Dat de Mac-bouw de tekenmotor lapt, en dat de lap alleen raakt wat hij moet raken.
///
/// **Waarom dit bestaat.** Sabers Mac-app viel op 26-12-2026 weg terwijl er hoezen ingelezen werden (Flutter-fout
/// 198113). De lap staat in tool/motorlap_mac.dart en draait in .github/workflows/apple_build.yml. Valt de stap stil
/// weg, dan merk je het pas aan een app die af en toe verdwijnt.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../tool/motorlap.dart' show Uitslag;
import '../tool/motorlap_mac.dart';

final _echt = bekendeMacMotoren.entries.single;

/// Een nepmotor: een Mach-O-kop met het kenmerk [uuid], en op elke plek van de echte lap wat er hoort te staan.
/// [vet] zet er een Intel-helft voor, zoals in de echte bundel.
({Uint8List bytes, int helft}) nep({String? uuid, bool vet = true}) {
  final helft = vet ? 0x4000 : 0;
  final eind = _echt.value.plekken.map((p) => p.positie + p.voor.length * 4).reduce((a, b) => a > b ? a : b);
  final bytes = Uint8List(helft + eind + 64);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = (i * 31 + 7) & 0xFF;
  }
  final d = ByteData.sublistView(bytes);
  if (vet) {
    d.setUint32(0, 0xCAFEBABE);
    d.setUint32(4, 2);
    for (final (i, (soort, plek)) in [(0x01000007, 0x1000), (0x0100000C, helft)].indexed) {
      d.setUint32(8 + i * 20, soort);
      d.setUint32(8 + i * 20 + 8, plek);
      d.setUint32(8 + i * 20 + 12, 0x1000);
    }
  }
  d.setUint32(helft, 0xFEEDFACF, Endian.little);
  d.setUint32(helft + 4, 0x0100000C, Endian.little);
  d.setUint32(helft + 16, 2, Endian.little);
  // Eerst een ander commando, dan pas het kenmerk.
  d.setUint32(helft + 32, 0x19, Endian.little);
  d.setUint32(helft + 36, 72, Endian.little);
  d.setUint32(helft + 104, 0x1B, Endian.little);
  d.setUint32(helft + 108, 24, Endian.little);
  final hex = (uuid ?? _echt.key).replaceAll('-', '');
  for (var i = 0; i < 16; i++) {
    bytes[helft + 112 + i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  for (final p in _echt.value.plekken) {
    for (final (i, w) in p.voor.indexed) {
      d.setUint32(helft + p.positie + i * 4, w, Endian.little);
    }
  }
  return (bytes: bytes, helft: helft);
}

void main() {
  test('DE KERN: lapt precies drie instructies, in de Apple-helft', () {
    for (final vet in [true, false]) {
      final m = nep(vet: vet);
      final voor = Uint8List.fromList(m.bytes);
      expect(lapMacMotor(m.bytes), Uitslag.gelapt);
      final anders = {for (var i = 0; i < voor.length; i++) if (voor[i] != m.bytes[i]) (i - m.helft) & ~3};
      expect(anders, {0x94C350, 0x94C354, 0x9464F8});
    }
  });

  test('een tweede lapronde verandert niets', () {
    final m = nep();
    lapMacMotor(m.bytes);
    final na = Uint8List.fromList(m.bytes);
    expect(lapMacMotor(m.bytes), Uitslag.alGelapt);
    expect(m.bytes, na);
  });

  test('een onbekende motor laat de bouw falen, in plaats van de lap stil over te slaan', () {
    final m = nep(uuid: '4C4C448B-5555-3144-A1CC-E842B9163F6F');
    expect(() => lapMacMotor(m.bytes), throwsA(isA<MacMotorOnbekend>()));
    expect(() => lapMacMotor(Uint8List(200)), throwsStateError);
  });

  test('klopt er één instructie niet, dan blijft het hele bestand onaangeroerd', () {
    for (final p in _echt.value.plekken) {
      for (var i = 0; i < p.voor.length; i++) {
        final m = nep();
        m.bytes[m.helft + p.positie + i * 4] ^= 1;
        final voor = Uint8List.fromList(m.bytes);
        expect(() => lapMacMotor(m.bytes), throwsStateError, reason: '${p.positie} + $i');
        expect(m.bytes, voor);
      }
    }
  });

  test('een halve lap (één plek al gedaan) is geen bekende toestand', () {
    final m = nep();
    final p = _echt.value.plekken.first;
    ByteData.sublistView(m.bytes).setUint32(m.helft + p.positie, p.na.first, Endian.little);
    expect(() => lapMacMotor(m.bytes), throwsStateError);
    // Ook "al gelapt" geldt enkel als de rest van het blok nog klopt.
    final g = nep();
    lapMacMotor(g.bytes);
    g.bytes[g.helft + p.positie + p.voor.length * 4 - 4] ^= 1;
    expect(() => lapMacMotor(g.bytes), throwsStateError);
  });

  test('de sprongen komen uit vlak na het stuk dat ze overslaan', () {
    // b <verschil>: 000101 + 26 bits, in instructies.
    int doel(int plek, int w) {
      expect(w >> 26, 5, reason: 'een onvoorwaardelijke sprong');
      return plek + (w & 0x3FFFFFF) * 4;
    }

    final [breed, blits] = _echt.value.plekken;
    // Breed kleurbereik: "ja" in w23, en dan naar waar ook "nee" uitkomt (de laatste sprong van het blok).
    expect(breed.na.first, 0x52800037, reason: 'mov w23, #1');
    expect(doel(breed.positie + 4, breed.na[1]), doel(breed.positie + 36, breed.voor.last));
    // Verkleinen op de kaart: meteen door, alsof het antwoord "ja" was.
    expect(doel(blits.positie, blits.na.single), blits.positie + blits.voor.length * 4);
  });

  test('de Mac-bouw lapt na het bouwen, tekent opnieuw, en pakt pas dan in', () {
    final wf = File('../.github/workflows/apple_build.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final code = wf.split('\n').where((r) => !r.trimLeft().startsWith('#')).join('\n');
    final bouw = code.indexOf('flutter build macos --release');
    final lap = code.indexOf('dart run tool/motorlap_mac.dart "\$fw/Versions/A/FlutterMacOS"');
    final teken = code.indexOf('codesign --force --sign - "\$fw"');
    final bundel = code.indexOf('codesign --force --sign - --preserve-metadata=entitlements "\$app"');
    final nakijken = code.indexOf('codesign --verify --deep --strict "\$app"');
    final inpakken = code.indexOf('- name: Package the Mac app');
    expect(bouw, isNonNegative);
    final volgorde = [bouw, lap, teken, bundel, nakijken, inpakken];
    expect(volgorde, [...volgorde]..sort(), reason: 'bouwen, lappen, motor tekenen, app tekenen, nakijken, inpakken');
    expect(code.substring(code.lastIndexOf('- name:', lap), lap), contains('set -euo pipefail'));
  });
}
