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

  test('een deel van je bibliotheek: op genre, jaar of tijdvak', () {
    Track t(String titel, String? genre, int? jaar, {String? verz}) => Track(
        path: 'x/$titel.flac', title: titel, artist: 'A', album: 'B', genre: genre, year: jaar, verzameling: verz);
    final mijn = [
      t('jazz', 'Jazz', 1959),
      t('euro', 'Eurodance', 1994),
      t('pop', 'Pop, Rock', 1999),
      t('dancehall', 'Dancehall', 2003),
      t('rap', 'Rap/Hip Hop', 1990),
      t('rap2', 'Hiphop', 2015),
      t('zonder', null, null),
      t('kerst', 'Jazz', 1995, verz: 'Kerstmuziek'),
      t('stem', 'Vocal', 1956, verz: 'Vocal jazz'),
    ];
    List<String>? zoek(String deel) => zoekEigenDeel(mijn, deel)?.map((t) => t.title).toList();
    expect(zoek(''), ['jazz', 'euro', 'pop', 'dancehall', 'rap', 'rap2', 'zonder'],
        reason: 'zoals "Shuffle alles": geen kerst in de zomer');
    expect(zoek('jazz'), ['jazz', 'stem'], reason: 'de verzameling die zo heet wel, kerst niet');
    expect(zoek('kerstmuziek'), ['kerst']);
    expect(zoek('rock'), ['pop']);
    expect(zoek('dance'), isNull, reason: 'dancehall is geen dance');
    expect(zoek('hip hop'), ['rap', 'rap2']);
    for (final z in ['jaren 90', "90's", '90s', 'jaren negentig', '1990s', 'uit de jaren 90', 'the 90s']) {
      expect(zoek(z), ['euro', 'pop', 'rap'], reason: z);
    }
    expect(zoek('eurodance uit de jaren 90'), ['euro']);
    expect(zoek('2015'), ['rap2']);
    expect(zoek('1990'), ['rap'], reason: 'één jaar, geen tijdvak');
    expect(zoek('jaren 2010'), ['rap2']);
    expect(zoek('jaren 70'), isEmpty);
    expect(zoek('nog nooit gehoord'), isNull, reason: 'dat kan de app niet opzoeken');
    expect(zoek('50 rustige'), isNull);
  });

  test('je nieuwste muziek: de laatst toegevoegde plaat eerst', () {
    Track t(String titel, String genre, {String? verz}) =>
        Track(path: 'x/$titel', title: titel, artist: 'A', album: titel, genre: genre, verzameling: verz);
    final jazz = t('jazz', 'Jazz'), wave = t('wave', 'New Wave'), pop = t('pop', 'Pop');
    final kerst = t('kerst', 'Pop', verz: 'Kerstmuziek');
    final platen = [
      for (final (i, x) in [jazz, wave, pop, kerst].indexed) Album(x.title, 'A', [x])..eerstGezienMs = i + 1
    ];
    List<String>? zoek(String deel, {int max = 50}) =>
        zoekNieuwste([jazz, wave, pop, kerst], platen, deel, max: max)?.map((t) => t.title).toList();
    expect(zoek('nieuwste'), ['pop', 'wave', 'jazz'], reason: 'zonder de kerstverzameling');
    expect(zoek('laatst toegevoegde nummers', max: 2), ['pop', 'wave']);
    expect(zoek('nieuwste jazz'), ['jazz']);
    expect(zoek('new wave'), isNull, reason: 'dat is een genre');
    expect(zoek('jazz'), isNull);
    expect(zoek(''), isNull);
    expect(zoek('nieuwste salsa'), isNull);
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
