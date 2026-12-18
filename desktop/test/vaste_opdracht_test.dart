/// Korte opdrachten zonder taalmodel (vaste_opdracht.dart).
library;

import 'package:debridmusic/vaste_opdracht.dart';
import 'package:flutter_test/flutter_test.dart';

/// De zones zoals ze op 17-12-2026 bij Saber heetten, gezien vanaf zijn gsm.
final _zones = [
  zoneWoorden('Pc', soort: 'pc'),
  zoneWoorden('Hal', soort: 'speaker'),
  zoneWoorden('Kantoor', soort: 'speaker'),
  zoneWoorden('LS50 Wireless II-1729d', soort: 'speaker'),
  zoneWoorden('macbookprosaber.local', soort: 'mac'),
  zoneWoorden('Sonos Amp', soort: 'speaker'),
  zoneWoorden('Sonos Move', soort: 'speaker'),
  zoneWoorden('Tv in woonkamer', soort: 'tv'),
  zoneWoorden('Saber ultra 26', soort: 'gsm', hier: true),
];

void main() {
  String? lees(String zin) => leesVasteOpdracht(zin, zones: _zones)?.toString();

  test('wat je gewoon zegt, in het Nederlands, Vlaams en Engels', () {
    const goed = {
      'pauze': [
        'pauze', 'Pauzeer de muziek', 'stop', 'stop de muziek', 'zet de muziek af',
        'kan je de muziek even pauzeren alsjeblieft', 'pause', 'stop the music', 'zet op pauze', 'zet de muziek uit',
      ],
      'speel': [
        'speel', 'speel verder', 'play', 'ga verder', 'zet de muziek terug aan', 'hervat', 'resume',
        'speel maar weer verder',
      ],
      'volgende': [
        'volgende', 'volgend nummer', 'volgende liedje aub', 'next', 'next song please', 'skip', 'skip dit nummer',
        'sla dit nummer over', 'een ander liedje', 'iets anders graag', 'speel iets anders',
      ],
      'vorige': ['vorige', 'vorig nummer', 'previous song', 'ga terug', 'go back'],
      'opnieuw': [
        'opnieuw', 'begin opnieuw', 'speel dit nummer opnieuw', 'van voor af aan',
        'speel dit nummer van voren af aan', 'nog eens', 'start over', 'speel dit liedje nog een keer',
      ],
      'zachter': [
        'zachter', 'stiller', 'wat stiller', 'zet de muziek eens een beetje stiller', 'kan het wat stiller',
        'volume omlaag', 'turn it down', 'minder luid', 'een beetje zachter graag',
      ],
      'luider': ['luider', 'harder', 'zet hem wat harder', 'volume omhoog', 'turn it up', 'louder please'],
      'volume 30': [
        'volume 30', 'zet het volume op 30', 'volume op 30%', 'geluid op dertig', 'set the volume to 30 percent',
      ],
      'shuffleAan': ['shuffle', 'shuffle aan', 'zet shuffle aan', 'door elkaar', 'speel door elkaar', 'shuffle on'],
      'shuffleUit': ['shuffle uit', 'shuffle off', 'zet shuffle af', 'speel in volgorde'],
      'herhaalNummer': ['herhaal dit nummer', 'herhaal', 'repeat this song'],
      'herhaalAlles': ['herhaal alles', 'repeat all', 'herhaal de wachtrij'],
      'herhaalUit': ['herhalen uit', 'stop met herhalen', 'niet meer herhalen', 'repeat off'],
      'hart': [
        'vind ik leuk', 'ik vind dit leuk', 'ik vind dit een goed nummer', 'i like this', 'i love this song',
        'duim omhoog',
      ],
      'watSpeelt': [
        'wat speelt er', 'welk nummer is dit', 'wat is dit voor nummer', 'what song is this', "what's playing",
        'wie zingt dit',
      ],
    };
    final mis = [
      for (final e in goed.entries)
        for (final z in e.value)
          if (lees(z) != e.key) '"$z" → ${lees(z)}, en niet ${e.key}'
    ];
    expect(mis, isEmpty);
  });

  test('met een zone erbij, ook bij wat ze is', () {
    const goed = {
      'pauze in de hal': 'pauze @1',
      'zet de living wat stiller': 'zachter @7',
      'kantoor op 30': 'volume 30 @2',
      'volume van de kef op 25': 'volume 25 @3',
      'pauzeer de sonos move': 'pauze @6',
      'stop de tv': 'pauze @7',
      'volgende op mijn mac': 'volgende @4',
      'de move luider': 'luider @6',
      'pauze in de hal en het kantoor': 'pauze @1+2',
      'stop overal': 'pauze overal',
      'zet de tv in de woonkamer zachter': 'zachter @7',
      'pc volgende': 'volgende @0',
      'zet de living een stuk stiller': 'zachter @7 flink',
      'wat speelt er in de hal': 'watSpeelt @1',
      'speel verder in de hal': 'speel @1',
      'speel in het kantoor': 'speel @2',
    };
    goed.forEach((zin, wat) => expect(lees(zin), wat, reason: '"$zin"'));
  });

  test('muziek verplaatsen, en zones samen of los', () {
    const goed = {
      'zet de muziek naar de tv': 'verplaats @7',
      'muziek naar de kef': 'verplaats @3',
      'speel verder op de tv naar de tv': 'verplaats @7',
      'zet de muziek in de hal': 'verplaats @1',
      'verplaats naar het kantoor': 'verplaats @2',
      'verplaats de muziek van de hal naar het kantoor': 'verplaats van 1 @2',
      'van de hal naar het kantoor': 'verplaats van 1 @2',
      'muziek naar de tv van de hal': 'verplaats van 1 @7',
      'zet de muziek van mijn mac naar de hal en het kantoor': 'verplaats van 4 @1+2',
      // Tot 18-12-2026 ging "naar de hal en het kantoor" van de hal naar het kantoor.
      'muziek naar de hal en het kantoor': 'verplaats @1+2',
      'zet de muziek in de hal, het kantoor en op de tv': 'verplaats @1+2+7',
      'muziek van de hal en het kantoor naar de tv': 'null',
      'stuur de hal en het kantoor naar de tv': 'null',
      'verplaats de hal naar het kantoor': 'verplaats van 1 @2',
      'haal de muziek van de hal hierheen': 'verplaats van 1 @8',
      'van hier naar de hal': 'verplaats van 8 @1',
      'verplaats dit naar de tv in de woonkamer': 'verplaats @7',
      'zet dit in de hal en hier': 'verplaats @1+8',
      // "Dit" is wat nu speelt; tot 18-12-2026 werd dat "druk in de hal op play".
      'speel dit in de hal en het kantoor': 'verplaats @1+2',
      'speel dit nummer in de hal': 'verplaats @1',
      'zet dit op in het kantoor': 'verplaats @2',
      'speel dit verder in de hal': 'verplaats @1',
      'play this in the office': 'verplaats @2',
      'speel op dit toestel': 'speel @8',
      'speel dit op dit toestel': 'verplaats @8',
      'speel de muziek verder in de hal en het kantoor': 'speel @1+2',
      'speel dit nummer opnieuw in de hal': 'opnieuw @1',
      'herhaal dit nummer in de hal': 'herhaalNummer @1',
      'volume van de hal op 30': 'volume 30 @1',
      'haal de muziek hierheen': 'verplaats @8',
      'move the music to the kitchen office': 'null',
      'move the music to the office': 'verplaats @2',
      'zet hal en kantoor samen': 'samen @1+2',
      'speel ook in de hal': 'samen @1',
      'groepeer de kef met de sonos move': 'samen @3+6',
      'haal de hal uit de groep': 'los @1',
      'maak kantoor los': 'los @2',
    };
    final mis = [for (final e in goed.entries) if ('${lees(e.key)}' != e.value) '"${e.key}" → ${lees(e.key)}'];
    expect(mis, isEmpty);
  });

  test('een zone die je niet hebt, of die er twee kan zijn: niet gokken', () {
    expect(lees('pauze in de keuken'), isNull);
    expect(lees('sonos stiller'), isNull, reason: 'Amp of Move?');
  });

  test('je hele bibliotheek: meteen, zonder model', () {
    for (final z in [
      // Saber, 17-12-2026, kreeg een radio: "ik vroeg daarnet om men gehele bib te shuffelen".
      'men gehele bib te shuffelen', 'shuffle mijn hele bibliotheek', 'kan je mijn gehele bib shufflen',
      'shuffel mijn bib', 'ik wil mijn hele bibliotheek door elkaar horen', 'speel al mijn muziek door elkaar',
      'hele bibliotheek shuffle', 'alles shufflen', 'speel alles', 'speel alles wat ik heb', 'laat mijn bib horen',
      'shuffle mijn muziek', 'speel iets willekeurigs uit mijn bibliotheek', 'play my whole library on shuffle',
      'shuffle all my songs', 'play everything i have', 'play all', 'Zet mijn bib op shuffle, aub!',
    ]) {
      expect('${lees(z)}', 'bibliotheek', reason: '"$z"');
    }
    expect('${lees('shuffle mijn bib in het kantoor')}', 'bibliotheek @2');
    expect('${lees('speel mijn hele bibliotheek op de kef')}', 'bibliotheek @3');
  });

  test('… maar een deel ervan, een titel of iets anders niet', () {
    for (final z in [
      'shuffle al mijn jazz', 'speel alles van queen', 'shuffle mijn lijst feest', 'speel alle nummers van dit album',
      'zet dit in mijn bibliotheek', 'download mijn bibliotheek', 'een radio van mijn bibliotheek',
      'shuffle mijn bib niet', 'mijn bib shuffle uit', 'shuffle uit voor mijn bib', 'speel all of me',
      'speel alles is liefde', 'speel alles wat ik wil', 'speel my way', 'play all by myself', 'mijn bibliotheek',
      'alles', 'stop alles', 'shuffle mijn bib overal',
    ]) {
      expect('${lees(z)}', isNot(contains('bibliotheek')), reason: '"$z"');
    }
    expect('${lees('herhaal alles')}', 'herhaalAlles');
    expect('${lees('shuffle de muziek')}', 'shuffleAan', reason: 'wat er nu speelt');
    expect('${lees('speel mijn muziek')}', 'speel');
    expect('${lees('shufflen')}', 'shuffleAan');
  });

  test('"te luid" en "zet wat muziek op"', () {
    expect('${lees('de muziek staat te luid')}', 'zachter');
    expect('${lees('het staat veel te hard')}', 'zachter flink');
    expect('${lees('de muziek is te stil')}', 'luider');
    for (final z in ['zet wat muziek op', 'speel wat muziek', 'zet eens een muziekje op', 'play some music']) {
      expect('${lees(z)}', 'speel', reason: '"$z"');
    }
  });

  test('wat op een titel lijkt gaat naar het model', () {
    for (final z in [
      'stiller van novastar', 'speel stop van de spice girls', 'harder better faster stronger',
      'speel next van ariana grande',
      'download volgende', 'speel alane van wes', 'iets rustigs', 'een radio met jaren 90',
      'speel volume 2 van she & him', '1998', 'play',
    ]) {
      expect(lees(z), z == 'play' ? 'speel' : isNull, reason: '"$z"');
    }
    expect(lees(''), isNull);
    expect(lees('zet dit op'), isNull);
    expect(lees('volume 300'), isNull);
  });
}
