/// Welke versies bestaan er, en welke bedoel je? Op wat Deezer en iTunes op 16-12-2026 echt gaven.
library;

import 'package:debridmusic/nummer_versies.dart';
import 'package:flutter_test/flutter_test.dart';

import 'versie_gegevens.dart';

void main() {
  VersieKeuze kies(String titel, String mix) => kiesVersie(opname(titel).versies, mix);

  void zeker(String titel, String mix, String etiket, int seconden) {
    final k = kies(titel, mix);
    expect(k.oordeel, VersieOordeel.zeker, reason: '$titel "$mix": ${[for (final m in k.mogelijk) m.etiket]}');
    expect(k.keuze!.etiket, etiket, reason: '$titel "$mix"');
    expect(k.keuze!.seconden, seconden, reason: '$titel "$mix"');
  }

  group('Alane van Wes', () {
    test('geen mix genoemd: de gewone, van zijn eigen plaat', () {
      zeker('Alane', '', 'Gewone versie', 219);
      expect(kies('Alane', '').keuze!.album, 'Welenga');
      expect(opname('Alane').versies.alle.length, greaterThan(15));
    });

    test('één seconde verschil met de gewone, en toch een andere', () {
      zeker('Alane', 'todd terry radio mix', "Todd Terry's Radio Mix", 220);
    });

    test('een tikfout in een lange naam mag', () {
      expect(kies('Alane', 'trowser enthusiast radio edit').keuze!.seconden, 249);
    });

    test('een naam met vijf mixen: kies zelf', () {
      final k = kies('Alane', 'todd terry mix');
      expect(k.oordeel, VersieOordeel.meer);
      expect(k.mogelijk.every((v) => v.merk.startsWith('Todd Terry')), isTrue);
      expect(k.mogelijk.length, greaterThanOrEqualTo(5));
    });

    test('"de lange versie" en "extended" zijn hetzelfde', () {
      final lang = kies('Alane', 'de lange versie'), ext = kies('Alane', 'extended');
      expect(lang.oordeel, VersieOordeel.meer);
      expect([for (final v in lang.mogelijk) v.titel], [for (final v in ext.mogelijk) v.titel]);
    });

    test('een mix die niet bestaat: alle andere om uit te kiezen', () {
      final k = kies('Alane', 'tiesto remix');
      expect(k.oordeel, VersieOordeel.onbekend);
      expect(k.mogelijk, opname('Alane').versies.alle);
    });
  });

  test('de gewone, bij elk opgenomen nummer', () {
    // Insomnia: 8:46 is de opname van de plaat (Reverence); de 3:35 van de radio heet bij de catalogus "Radio Edit".
    expect({for (final o in opnames) o.titel: kiesVersie(o.versies, '').keuze?.seconden}, {
      'Alane': 219,
      'Show Me Love': 269,
      'Insomnia': 526,
      'Easy On Me': 224,
      'Believe': 241,
      'Missing': 247,
      'Alors on danse': 214,
      'Blue (Da Ba Dee)': 220,
      'Sandstorm': 225,
    });
  });

  test('Insomnia: de Monster Mix, en "extended" alleen van Avicii, dus vragen', () {
    zeker('Insomnia', 'monster mix', 'Monster Mix', 522);
    expect(kies('Insomnia', 'extended').oordeel, VersieOordeel.meer);
  });

  test('Blue (Da Ba Dee): geen regel zonder naam, dan de bekendste die zich een radio- of video-uitvoering noemt', () {
    zeker('Blue (Da Ba Dee)', '', 'Video Edit', 220);
    final o = opname('Blue (Da Ba Dee)');
    expect([for (final v in o.versies.alle) v.etiket], contains('Glamour Jump Cut'), reason: 'zonder de ondertitel');
    // Zonder die ene verzamelaar van iTunes (218 s): nog steeds niet de knipversie.
    final zonder = voegVersiesSamen(o.deezer, [for (final t in o.itunes) if (t.seconds != 218) t],
        artiest: 'Eiffel 65', titel: 'Blue (Da Ba Dee)');
    expect(kiesVersie(zonder, '').keuze!.etiket, 'Video Edit');
    // Ook als je de ondertitel niet zegt.
    final kort = voegVersiesSamen(o.deezer, o.itunes, artiest: 'Eiffel 65', titel: 'Blue');
    expect(kiesVersie(kort, '').keuze!.etiket, 'Video Edit');
  });

  test('Sandstorm: de lange heeft geen naam, en "uk mix" wel', () {
    final k = kies('Sandstorm', 'extended');
    expect(k.oordeel, VersieOordeel.onbekend);
    expect(k.mogelijk.first.seconden, 446);
    expect(k.mogelijk.first.naamloos, isTrue);
    expect([for (final v in opname('Sandstorm').versies.alle) v.etiket], contains('uk mix'));
    expect(kies('Sandstorm', 'uk mix').keuze!.seconden, 401);
  });

  test('een gast is een eigen versie, en geen remix', () {
    // Er zijn er twee met hem: op de plaat, en de remix.
    final k = kies('Alors on danse', 'met kanye west');
    expect([for (final v in k.mogelijk) v.etiket], ['met Kanye West', 'Remix · met Kanye West']);
    zeker('Missing', 'todd terry club mix', 'Todd Terry Club Mix', 296);
  });

  test('geen versie staat er twee keer in', () {
    for (final o in opnames) {
      final gezien = <String>{};
      for (final v in o.versies.alle) {
        expect(gezien.add('${v.etiket}|${v.seconden}|${v.artiest}'), isTrue, reason: '${o.titel}: ${v.etiket} ${v.seconden}');
      }
    }
  });

  test('van wie is het? de bekendste eerst', () {
    final o = opname('Insomnia');
    expect(wieZingt(o.deezer, o.itunes, 'insomnia').first.artiest, 'Faithless');
  });

  test('een andere artiest met dezelfde titel telt niet mee', () {
    final o = opname('Show Me Love');
    expect(voegVersiesSamen(o.deezer, o.itunes, artiest: 'Robin Miles', titel: 'Show Me Love').alle, isEmpty);
  });
}
