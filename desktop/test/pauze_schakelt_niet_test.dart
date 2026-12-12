/// Pauzeren is pauzeren, geen omschakelen.
///
/// 12-12-2026, de proefreeks over de zones: na een overdracht naar de pc speelde de tv gewoon door, en tien seconden
/// later nam hij het terug — acht minuten lang, om de tien seconden. Gemeten op de Shield (`dumpsys media_session`):
/// "verplaatst" alleen pauzeerde hem wel; samen met de nieuwe stand (die ook pauzeert, `VerderLuisteren.opStand`) niet.
/// [PlayerStore.pauzeer] deed `if (playing) _player.playOrPause()`, en `playing` komt pas later van libmpv: twee pauzes
/// in dezelfde beurt zagen allebei "speelt" en schakelden twee keer om.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _lijf(String bron, String kop) {
  final begin = bron.indexOf(kop);
  expect(begin, greaterThanOrEqualTo(0), reason: kop);
  final einde = bron.indexOf('\n  }\n', begin);
  return bron.substring(begin, einde + 1);
}

void main() {
  final bron = File('lib/player.dart').readAsStringSync().replaceAll('\r\n', '\n');

  test('DE KERN: pauzeer() vraagt libmpv om te pauzeren, niet om om te schakelen', () {
    final lijf = _lijf(bron, '  void pauzeer() {');
    expect(lijf, contains('    if (playing) unawaited(_player.pause());\n'));
    expect(lijf, isNot(contains('_player.playOrPause()')));
  });

  test('en speelAf() om te spelen', () {
    final lijf = _lijf(bron, '  void speelAf() {');
    expect(lijf, contains('    if (!playing) unawaited(_player.play());\n'));
    expect(lijf, isNot(contains('_player.playOrPause()')));
  });

  test('de knop (playPause) blijft een schakelaar: dat is wat je indrukt', () {
    expect(_lijf(bron, '  void playPause() {'), contains('    _player.playOrPause();\n'));
  });
}
