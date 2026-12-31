import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter heeft een nieuwe manier om op Android te tekenen (HCPP, via SurfaceControl). Op de Shield komt het beeld dan kapot
/// binnen: overal blokjes, zelfs een gewoon vlak met tekst (gemeten op 31-12-2026). In de stabiele Flutter staat hij nu uit,
/// in de ontwikkelversie aan. Wat in het manifest staat gaat voor, dus daar leggen we het vast.
void main() {
  test('de tekenmanier die de Shield niet aankan staat uitdrukkelijk uit', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final regel = RegExp(
      r'<meta-data\s+android:name="io\.flutter\.embedding\.android\.EnableHcpp"\s+android:value="(\w+)"\s*/>',
    ).allMatches(manifest).toList();
    expect(regel.length, 1);
    expect(regel.single.group(1), 'false');
  });
}
