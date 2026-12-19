import 'dart:io';

import 'package:debridmusic/dit_nummer.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:flutter_test/flutter_test.dart';

const _voodoo = (artiest: 'Nunca', titel: 'Voodoo (Radio Mix)', album: 'Voodoo');

void main() {
  group('Een radio van wat er speelt', () {
    test('DE KERN: Sabers zin van 19-12-2026 is een radio van dit liedje, en geen pop', () {
      const zin = 'Maak een liedje van dit nee maak een radio van dit liedje';
      expect(zinSoort(zin), ZinSoort.radio);
      final d = leesDit(zin, nu: _voodoo)!;
      expect(d.enkelRadio, isTrue);
      expect(d.soort, DitSoort.nummer);
      expect(d.manueel, isFalse);
    });

    test('op andere manieren gezegd', () {
      for (final z in [
        'radio van dit liedje',
        'Maak een radio van dit nummer.',
        'kan je een radio maken van dit nummer aub',
        'start een radio op basis van deze song',
        'een radio van het liedje dat nu speelt',
        'radio van wat er nu speelt',
        'maak een radio van wat ik nu hoor',
        'maak hiervan een radio',
        'radio vanaf hier',
        'ik wil een radio van dit',
        'radio zoals dit',
        'een radio in deze stijl',
        'een radio in dezelfde stijl',
        'speel meer zoals dit',
        'meer van dit',
        'speel nummers zoals deze',
        'speel iets dat lijkt op dit nummer',
        'speel soortgelijke muziek als dit',
        'meer muziek zoals dat',
        'make a radio of this song',
        'start a radio based on this track',
        'play more like this',
        'play something similar to this song',
      ]) {
        expect(vraagtRadioVanDit(z), isTrue, reason: z);
        expect(zinSoort(z), ZinSoort.radio, reason: z);
        expect(leesDit(z)!.soort, isNot(DitSoort.artiest), reason: z);
      }
    });

    test('met de naam erbij: zoals hij het daarna zelf schreef', () {
      const zin = 'een radio te maken van dit liedje, dus Voodoo van pat krimson';
      const nu = (artiest: 'Nunca · Pat Krimson', titel: 'Voodoo (Radio Mix)', album: 'Voodoo');
      expect(leesDit(zin, nu: nu)!.enkelRadio, isTrue);
      expect(leesDit('een radio van dit liedje van Nunca', nu: _voodoo)!.enkelRadio, isTrue);
    });

    test('van de artiest', () {
      for (final z in ['radio van deze artiest', 'maak een radio van deze groep', 'a radio of this band', 'radio van haar']) {
        final d = leesDit(z)!;
        expect((d.enkelRadio, d.soort), (true, DitSoort.artiest), reason: z);
      }
      // Wat je het laatst zei, telt.
      expect(leesDit('een radio van deze artiest, nee van dit liedje')!.soort, DitSoort.nummer);
    });

    test('een manuele radio', () {
      final d = leesDit('maak een manuele radio van dit liedje')!;
      expect((d.enkelRadio, d.manueel), (true, true));
    });
  });

  test('DE TEGENPROEF: dit is geen radio van wat er speelt', () {
    for (final z in [
      'speel dit nummer',
      'speel dit liedje nog eens',
      'zet dit nummer in mijn lijst feest',
      'speel dit in de hal',
      'speel dit in de hal en het kantoor',
      'zet dit nummer op repeat',
      'wat is dit nummer',
      'ik vind dit een leuk nummer',
      'speel meer van deze artiest',
      'speel de radio edit van dit nummer',
      'een radio met muziek van dit jaar',
      'radio met de hits van deze zomer',
      'een radio van dit moment',
      'een radio van Faithless',
      'muziek zoals Daft Punk',
      'een radio in dezelfde stijl als Queen',
      'een lijst met nummers zoals dit',
      'een radio zoals dit maar rustiger',
      'een radio van dit liedje met 200 nummers',
      'download dit liedje',
      'iets anders',
      'rustige jazz',
      '',
    ]) {
      expect(vraagtRadioVanDit(z), isFalse, reason: z);
    }
    for (final z in ['een radio met muziek van dit jaar', 'een radio van dit moment', 'radio met de hits van deze zomer',
        'een radio in dezelfde stijl als Queen', 'een radio van Faithless', 'speel dit in de hal', 'iets anders']) {
      expect(leesDit(z), isNull, reason: z);
    }
    // Hij noemt zelf een ander liedje dan wat er speelt.
    for (final z in ['een radio van dat liedje van Faithless', 'een radio van dit liedje van Faithless']) {
      expect(leesDit(z, nu: _voodoo), isNull, reason: z);
    }
  });

  group('Met een wens erbij krijgt het model de naam', () {
    String vul(String zin, {Set<DitSoort>? enkel}) => leesDit(zin, nu: _voodoo)!.ingevuld(_voodoo, enkel: enkel);

    test('op de plaats van "dit"', () {
      expect(vul('Een radio zoals dit, maar rustiger'), 'Een radio zoals “Voodoo (Radio Mix)” van Nunca, maar rustiger');
      expect(vul('een lijst met 50 nummers zoals dit liedje'),
          'een lijst met 50 nummers zoals “Voodoo (Radio Mix)” van Nunca');
      expect(vul('hiervan een radio met 200 nummers'), 'van “Voodoo (Radio Mix)” van Nunca een radio met 200 nummers');
      expect(vul('muziek in deze stijl uit de jaren 90'),
          'muziek in de stijl van “Voodoo (Radio Mix)” van Nunca uit de jaren 90');
      expect(vul('een radio met deze artiest en 2 Unlimited'), 'een radio met Nunca en 2 Unlimited');
      expect(vul('dit nummer en dit album'), '“Voodoo (Radio Mix)” van Nunca en het album “Voodoo” van Nunca');
    });

    test('bij een opdracht alleen de artiest en het album: "dit nummer" kent de app daar zelf', () {
      const enkel = {DitSoort.artiest, DitSoort.album};
      expect(vul('speel alles van deze artiest', enkel: enkel), 'speel alles van Nunca');
      expect(vul('download dit album', enkel: enkel), 'download het album “Voodoo” van Nunca');
      expect(vul('zet dit nummer in mijn lijst feest', enkel: enkel), 'zet dit nummer in mijn lijst feest');
    });

    test('zonder album blijft het het nummer', () {
      const los = (artiest: 'Nunca', titel: 'Voodoo', album: '');
      expect(leesDit('een radio van dit album', nu: los)!.ingevuld(los), 'een radio van “Voodoo” van Nunca');
    });
  });

  test('het blad gebruikt het: zonder model als je verder niets vraagt', () {
    final m = File('lib/main.dart').readAsStringSync();
    final denk = m.substring(m.indexOf('  Future<void> _denk() async {'));
    final stuk = denk.substring(0, denk.indexOf('\n  }\n'));
    final zelf = stuk.indexOf('return _radioVanDit(');
    expect(zelf, greaterThan(0));
    expect(zelf, lessThan(stuk.indexOf('_vraagRadioplan(')));
    expect(stuk, contains('_vraagRadioplan(context, zin)'));
  });
}
