/// Dat de Windows-bouw `flutter_windows.dll` lapt, en dat de lap alleen raakt wat hij moet raken.
///
/// **Waarom dit bestaat.** De pc-app viel vanzelf weg: het NVIDIA-stuurprogramma crashte als de IO-draad een
/// hoes via de tweede GL-context flushte terwijl de tekendraad bezig was (vier van de vier dumps, 11-12-2026).
/// De lap staat in tool/motorlap.dart en draait in .github/workflows/windows_build.yml. Valt de stap stil weg,
/// dan merk je het pas aan een app die om de paar dagen verdwijnt.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/motorlap.dart';

/// Een nepmotor: [voor] op [positie] in een verder willekeurig blok.
({Uint8List bytes, Map<String, Lap> motoren}) nep({int positie = 100}) {
  final voor = bekendeMotoren.values.single.voor;
  final bytes = Uint8List(400);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = (i * 31 + 7) & 0xFF;
  }
  bytes.setRange(positie, positie + voor.length, voor);
  final gelapt = Uint8List.fromList(bytes)..setRange(positie, positie + 3, const [0x31, 0xC0, 0xC3]);
  final lap = Lap(
    motor: 'nep',
    positie: positie,
    voor: voor,
    na: const [0x31, 0xC0, 0xC3],
    naSha: sha256.convert(gelapt).toString(),
  );
  return (bytes: bytes, motoren: {sha256.convert(bytes).toString(): lap});
}

void main() {
  test('lapt precies drie bytes, op de plek van de terugroep', () {
    final m = nep();
    final origineel = Uint8List.fromList(m.bytes);
    expect(lapMotor(m.bytes, motoren: m.motoren), Uitslag.gelapt);
    final anders = [for (var i = 0; i < origineel.length; i++) if (origineel[i] != m.bytes[i]) i];
    expect(anders, [100, 101, 102]);
    expect(m.bytes.sublist(100, 103), [0x31, 0xC0, 0xC3]);
  });

  test('een tweede lapronde verandert niets', () {
    final m = nep();
    lapMotor(m.bytes, motoren: m.motoren);
    final na = Uint8List.fromList(m.bytes);
    expect(lapMotor(m.bytes, motoren: m.motoren), Uitslag.alGelapt);
    expect(m.bytes, na);
  });

  test('een onbekende motor laat de bouw falen, in plaats van de lap stil over te slaan', () {
    final m = nep();
    m.bytes[0] ^= 0xFF;
    expect(() => lapMotor(m.bytes, motoren: m.motoren), throwsA(isA<MotorOnbekend>()));
  });

  test('de render-terugroep (slot +18h) wordt nooit voor de resource-terugroep aangezien', () {
    final m = nep();
    final lap = m.motoren.values.single;
    // mov rax,[rax+20h] → [rax+18h]: dat is make_current, en die mag niet uit.
    m.bytes[lap.positie + lap.voor.length - 1] = 0x18;
    final motoren = {sha256.convert(m.bytes).toString(): lap};
    final voor = Uint8List.fromList(m.bytes);
    expect(() => lapMotor(m.bytes, motoren: motoren), throwsStateError);
    expect(m.bytes, voor, reason: 'bij een fout blijft het bestand onaangeroerd');
  });

  test('de echte lap zet xor eax,eax; ret op de resource-terugroep', () {
    final lap = bekendeMotoren.values.single;
    expect(lap.na, [0x31, 0xC0, 0xC3]);
    expect(lap.voor.sublist(lap.voor.length - 4), [0x48, 0x8B, 0x40, 0x20]);
    expect(lap.voor.sublist(0, 4), [0x48, 0x83, 0xEC, 0x28]);
  });

  test('de Windows-bouw lapt na het bouwen en vóór het installatieprogramma', () {
    final wf = File('../.github/workflows/windows_build.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final code = wf.split('\n').where((r) => !r.trimLeft().startsWith('#')).join('\n');
    final bouw = code.indexOf('flutter build windows --release');
    final lap = code.indexOf(r'dart run tool/motorlap.dart build\windows\x64\runner\Release\flutter_windows.dll');
    final installer = code.indexOf('- name: Write installer script');
    expect(bouw, isNonNegative);
    expect(lap, greaterThan(bouw), reason: 'de lap moet na flutter build windows draaien');
    expect(installer, greaterThan(lap), reason: 'het installatieprogramma moet de gelapte dll meenemen');
    expect(code.substring(lap, installer), contains(r'if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }'));
  });

  // Release 3.9.791 bouwde niet: het runner-beeld windows-2022 van 07-12-2026 heeft geen unzip meer, en
  // flutter-action pakt Flutter uit met unzip zodra de cache mist ("unzip: command not found").
  test('unzip staat klaar voor bash vóór flutter-action Flutter uitpakt', () {
    final wf = File('../.github/workflows/windows_build.yml').readAsStringSync().replaceAll('\r\n', '\n');
    final code = wf.split('\n').where((r) => !r.trimLeft().startsWith('#')).join('\n');
    final klaar = code.indexOf('choco install unzip');
    final flutter = code.indexOf('uses: subosito/flutter-action');
    expect(klaar, isNonNegative);
    expect(flutter, greaterThan(klaar), reason: 'unzip moet er zijn voor flutter-action het nodig heeft');
    final stap = code.substring(klaar, flutter);
    expect(stap, contains(r'if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }'));
    expect(stap, contains('bash -c "command -v unzip"'), reason: 'flutter-action zoekt unzip vanuit bash');
  });
}
