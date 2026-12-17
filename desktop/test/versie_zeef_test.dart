/// Welk bestand op Soulseek is deze versie? Op de 378 bestandsnamen die "wes alane" op 17-12-2026 gaf.
library;

import 'package:debridmusic/nummer_versies.dart';
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/versie_zeef.dart';
import 'package:flutter_test/flutter_test.dart';

import 'versie_gegevens.dart';

void main() {
  final alle = opname('Alane').versies;
  NummerVersie versie(String etiket) => alle.alle.firstWhere((v) => v.etiket == etiket);
  List<SoulseekFile> zeef(String etiket) => zeefVersieNu(slskAlane, versie(etiket), alle);
  SoulseekFile bestand(String pad, [int? seconden]) => SoulseekFile(
      username: 'x', filename: pad, size: 1, speed: 1, queueLength: 0, freeSlots: true, durationSec: seconden);
  bool klopt(String etiket, String pad, [int? seconden]) =>
      zeefVersieNu([bestand(pad, seconden)], versie(etiket), alle).isNotEmpty;

  test('zeldzame mixen worden gevonden, hoe ze ook heten', () {
    expect(zeef("Todd Terry's Radio Mix").length, greaterThanOrEqualTo(15));
    expect(zeef("Todd Terry's Club Remix Full Version").length, greaterThanOrEqualTo(10));
    expect(zeef("Todd Terry's A Cappella").length, greaterThanOrEqualTo(6));
    expect(zeef('Tony Moran Main Pass Mix'), isNotEmpty);
    expect(zeef('Trouser Enthusiasts Orgasmic Apparition Mix').length, greaterThanOrEqualTo(8));
  });

  test('geen bestand hoort bij twee versies, behalve als niemand het kan weten', () {
    final bij = <String, List<String>>{};
    for (final v in alle.alle) {
      for (final f in zeefVersieNu(slskAlane, v, alle)) {
        (bij['${f.filename} ${f.durationSec}'] ??= []).add(v.etiket);
      }
    }
    final dubbel = {for (final e in bij.entries) if (e.value.length > 1) e.key: e.value};
    expect(dubbel, isEmpty);
  });

  test('"Club Remix" zonder naam: de lengte zegt welke', () {
    const map = r'Wes\Alane (Todd Terry Remixes)\';
    expect(klopt("Todd Terry's Club Remix Full Version", '${map}01 Alane (Club Remix).flac', 484), isTrue);
    expect(klopt("Todd Terry's Club Remix Short Version", '${map}01 Alane (Club Remix).flac', 484), isFalse);
    expect(klopt("Todd Terry's Club Remix Short Version", '${map}02 Alane (Club Remix).flac', 217), isTrue);
  });

  test('de gewone versie krijgt geen mix, en een mix geen gewone', () {
    expect(klopt('Gewone versie', r'Wes\Welenga\02 - Alane.flac', 219), isTrue);
    expect(klopt('Gewone versie', r'Wes\Welenga\02 - Alane (Todd Terry Radio Mix).flac', 220), isFalse);
    expect(klopt("Todd Terry's Radio Mix", r'Wes\Welenga\02 - Alane.flac', 220), isFalse);
  });

  test('met Robin Schulz: alleen als hij genoemd is of de lengte het zegt', () {
    expect(klopt('met Robin Schulz', r'Wes\Alane\01 - Alane.flac'), isFalse);
    expect(klopt('met Robin Schulz', r'hits\Robin Schulz & Wes - Alane.flac'), isTrue);
    expect(klopt('met Robin Schulz', r'hits\Wes - Alane.mp3', 175), isTrue);
    expect(klopt('met Robin Schulz', r'hits\Wes - Alane.mp3', 219), isFalse);
  });

  test('de zoekvraag: eerst met de naam van de remixer, dan gewoon', () {
    expect(zoekvragenVanVersie(versie('Gewone versie')), ['wes alane']);
    expect(zoekvragenVanVersie(versie('Tony Moran Main Pass Mix')), ['wes alane tony moran', 'wes alane']);
    expect(zoekvragenVanVersie(versie('Trouser Enthusiasts - Radio Edit')).last, 'wes alane');
    expect(zoekvragenVanVersie(versie("Todd Terry's A Cappella")), ['wes alane todd', 'wes alane']);
  });

  test('een stuk uit een dj-set nooit', () {
    expect(klopt("Todd Terry's Radio Mix", r'Wes\Alane (Todd Terry Radio Mix) [Mixed].flac', 220), isFalse);
  });
}
