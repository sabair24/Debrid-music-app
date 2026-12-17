/// Wat je bedoelt in je eigen bibliotheek (eigen_zoeken.dart).
library;

import 'package:debridmusic/eigen_zoeken.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:flutter_test/flutter_test.dart';

Track _t(String artiest, String titel, {String album = 'Plaat', int bits = 16, int hz = 44100}) => Track(
    path: r'D:\M\' '$artiest - $titel $album.flac', title: titel, artist: artiest, album: album, bitsPerSample: bits, sampleRate: hz);

OpdrachtItem _v(String titel, {String artiest = '', String versie = '', String gok = ''}) =>
    OpdrachtItem(titel: titel, artiest: artiest, versie: versie, gok: gok);

void main() {
  final bib = [
    _t('Wes', 'Alane'),
    _t('Wes', "Alane (Todd Terry's Tee's Club Mix)"),
    _t('Wes', 'Alane (Live)'),
    _t('Faithless', 'Insomnia (Radio Edit)'),
    _t('Faithless', 'Insomnia (Monster Mix)'),
    _t('Robert Miles', 'Children (Dream Version)'),
    _t('Beyoncé', 'Halo', bits: 16),
    _t('Beyoncé', 'Halo', album: 'I Am', bits: 24, hz: 96000),
    _t('Depeche Mode', 'Halo'),
    _t('Eurythmics', 'Sweet Dreams (Are Made of This)'),
    _t('Beyoncé & Jay-Z', 'Crazy in Love'),
    _t('Nirvana', 'The Man Who Sold the World', album: 'MTV Unplugged in New York'),
    _t('Nirvana', 'Lithium (Live)', album: 'Live at Reading'),
    _t('SDP', 'Ich will nur dass du weißt (Alane Mashup Remix)'),
  ];
  String? zoek(OpdrachtItem i) => zoekEigenNummer(bib, i).keuze?.title;

  test('de gewone als je geen mix noemt, en nooit een remix of live in haar plaats', () {
    expect(zoek(_v('Alane', artiest: 'Wes')), 'Alane');
    expect(zoek(_v('Alane', artiest: 'Wes', versie: 'de originele versie')), 'Alane');
    expect(zoek(_v('Insomnia', artiest: 'Faithless')), 'Insomnia (Radio Edit)', reason: 'de gewone singleversie');
    expect(zoek(_v('Lithium', artiest: 'Nirvana')), isNull, reason: 'enkel live: dat is een andere uitvoering');
  });

  test('de mix die je noemt, en anders niets', () {
    expect(zoek(_v('Alane', artiest: 'Wes', versie: 'todd terry mix')), contains('Todd Terry'));
    expect(zoek(_v('Alane', artiest: 'Wes', versie: 'live')), 'Alane (Live)');
    expect(zoek(_v('Insomnia', artiest: 'Faithless', versie: 'monster mix')), 'Insomnia (Monster Mix)');
    expect(zoek(_v('Alane', artiest: 'Wes', versie: 'trouser enthusiasts')), isNull);
    expect(zoek(_v('The Man Who Sold the World', artiest: 'Nirvana', versie: 'unplugged')), isNull,
        reason: 'de titel zegt het niet; dan zoekt de app verder');
    expect(zoek(_v('Lithium', artiest: 'Nirvana', versie: 'live')), 'Lithium (Live)');
  });

  test('tikfouten, ondertitels en duo', () {
    expect(zoek(_v('Insomia', artiest: 'Fatihless')), 'Insomnia (Radio Edit)');
    expect(zoek(_v('Sweet Dreams', artiest: 'Eurythmics')), 'Sweet Dreams (Are Made of This)');
    expect(zoek(_v('Crazy in Love', artiest: 'Beyonce')), 'Crazy in Love');
  });

  test('van wie? als je het niet zegt', () {
    final v = zoekEigenNummer(bib, _v('Halo'));
    expect(v.keuze, isNull);
    expect([for (final t in v.mogelijk) t.artist], ['Beyoncé', 'Depeche Mode']);
    expect(zoekEigenNummer(bib, _v('Halo', gok: 'Beyoncé')).keuze?.bitsPerSample, 24, reason: 'het beste bestand');
    expect(zoekEigenNummer(bib, _v('Alane', gok: 'Wes')).keuze?.artist, 'Wes');
    expect(zoekEigenNummer(bib, _v('Alane', gok: 'Iemand anders')).mogelijk, hasLength(1), reason: 'twijfel: vragen');
  });

  test('een plaat en een artiest', () {
    final platen = [
      Album('Thriller', 'Michael Jackson', [for (var i = 0; i < 9; i++) _t('Michael Jackson', 'n$i')]),
      Album('Thriller (25th Anniversary)', 'Michael Jackson', [for (var i = 0; i < 16; i++) _t('Michael Jackson', 'm$i')]),
      Album('Thriller', 'Tribute Band', [_t('Tribute Band', 'x')]),
    ];
    expect(zoekEigenPlaat(platen, _v('Thriller', artiest: 'Michael Jackson')), hasLength(16));
    expect(zoekEigenPlaat(platen, _v('Thriler', gok: 'Michael Jackson')), hasLength(16));
    expect(zoekEigenPlaat(platen, _v('Bad', artiest: 'Michael Jackson')), isEmpty);
    expect(zoekEigenArtiest(bib, 'beyonce'), hasLength(2));
    expect(zoekEigenArtiest(bib, 'Jay-Z'), hasLength(1));
  });

  test('een lijst bij haar naam', () {
    const namen = ['Feest', 'Kerstmuziek', 'Zomer 2025', 'Zomer 2026', 'Vocal jazz'];
    expect(zoekLijst('mijn lijst feest', namen), [0]);
    expect(zoekLijst('kerst muziek', namen), [1]);
    expect(zoekLijst('zomer', namen), [2, 3]);
    expect(zoekLijst('jazz', namen), [4]);
    expect(zoekLijst('sport', namen), isEmpty);
  });
}
