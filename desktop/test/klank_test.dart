// Namen die een spraakherkenner op hun klank schreef, teruggevonden in je eigen bibliotheek (Saber, 16-12-2026:
// "hij moet duidelijk verstaan welke mixen en zo ook").
import 'package:debridmusic/klank.dart';
import 'package:flutter_test/flutter_test.dart';

const _bib = {
  'Wes': ['Alane', 'I Love Football'],
  'Queen': ["Don't Stop Me Now", 'Radio Ga Ga'],
  'Khaled': ['Didi', 'Aïcha', "C'est la vie"],
  'Shaggy': ['Boombastic', 'Angel (feat. Rayvon)'],
  'Rachid Taha': ['Ya Rayah'],
  'The Weeknd': ['Blinding Lights'],
  'Beyoncé': ['Single Ladies (Put a Ring on It)', 'Halo'],
  'Faithless': ['Insomnia (Monster Mix)', 'God Is a DJ'],
  'Darude': ['Sandstorm'],
  'Coldplay': ['Viva la Vida', 'Yellow'],
  'Babylone': ['Zina'],
  'Robin S.': ['Show Me Love'],
  'Gala': ['Freed from Desire'],
  'Stromae': ['Papaoutai', 'Alors on danse'],
  'Cher': ['Believe'],
  'Live': ['Overcome'],
  'U2': ['One'],
  'Mya': ['Case of the Ex'],
  'The Korgis': ["Everybody's Got to Learn Sometime"],
  'Feist': ['1234'],
  'The Police': ['Roxanne'],
  'The Cars': ['Drive'],
};

void main() {
  test('DE KERN: wat op zijn klank geschreven is, vindt zijn naam', () {
    const gevallen = {
      'speel alles van kwien': 'Queen',
      'speel bom bastic van sjegie': 'Shaggy — Boombastic',
      'speel ja raja van rasjied taha': 'Rachid Taha — Ya Rayah',
      'download voor mij elaine van wes': 'Wes — Alane',
      'download a lane van west': 'Wes — Alane',
      'speel die die van calet': 'Khaled — Didi',
      'speel the wikent': 'The Weeknd',
      'speel bianse single ladies': 'Beyoncé',
      'speel in somnia van feetless': 'Faithless — Insomnia',
      'speel sand storm van da roet de extended': 'Darude — Sandstorm',
      'speel viva la vida van kool plee': 'Coldplay',
      'speel show me love van robin es': 'Robin S.',
      'speel papa oe te van stroom ae': 'Stromae — Papaoutai',
      'zet freed from the sire van gala hierna': 'Gala — Freed from Desire',
    };
    for (final MapEntry(key: zin, value: wil) in gevallen.entries) {
      expect(klinktInBibliotheek(zin, _bib).firstOrNull, wil, reason: zin);
    }
  });

  test('wat er juist staat, krijgt geen hint', () {
    for (final zin in [
      'speel alane van wes',
      'speel queen',
      'speel viva la vida van coldplay in de keuken',
      'zet het volume in het kantoor op dertig',
      'speel rustige jazz',
      'pauze',
      'volgende',
      // Een losse korte naam of een halve gelijkenis is geen hint: die bracht het model in de war.
      'speel mia van gorki',
      'zet dit in mijn lijst feest',
      'speel sabrina boys',
      'speel ik neem je mee van gers pardoel',
      '',
    ]) {
      expect(klinktInBibliotheek(zin, _bib), isEmpty, reason: zin);
    }
  });

  test('hoogstens drie, en een andere medeklinker weegt zwaarder dan een andere klinker', () {
    final veel = {for (var i = 0; i < 20; i++) 'Kwien $i': const <String>[], 'Queen': const <String>[]};
    expect(klinktInBibliotheek('speel kwien', veel).length, lessThanOrEqualTo(3));
    expect(klinktZoals(klank('Queen'), klank('kwaan')), greaterThan(klinktZoals(klank('Queen'), klank('kwies'))));
    expect(klinktZoals(klank('Khaled'), klank('calet')), 1);
    expect(klinktZoals('', 'a'), 0);
  });
}
