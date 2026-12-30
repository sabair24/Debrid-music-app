/// Een liedje zoeken bij een artiest (Saber, 30-12-2026): op welk album, welke single en welke eigen verzamelaar staat het?
///
/// De gegevens zijn echt: de officiële uitgaven van Angus & Julia Stone bij MusicBrainz op 30-12-2026 (een deel), met zijn
/// voorbeeld "Paper Aeroplane" erin.
library;

import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/artiest_liedjes.dart';
import 'package:debridmusic/discography.dart';
import 'package:flutter_test/flutter_test.dart';

ArtiestLiedjes echt() {
  final uitgaven = jsonDecode(File('test/data/angus_julia_stone_uitgaven.json').readAsStringSync()) as List;
  return (LiedjesBouwer()..voegToe(uitgaven)).klaar(opgehaald: DateTime(2026, 12, 30), volledig: true);
}

/// Eén uitgave zoals MusicBrainz haar geeft.
Map<String, dynamic> uitgave(
  String id,
  String groep,
  String titel,
  List<String> nummers, {
  String soort = 'Album',
  List<String> tweede = const [],
  String? datum,
  String formaat = 'CD',
  String uitleg = '',
}) => {
  'id': id,
  'title': titel,
  'date': datum ?? '2000',
  'release-group': {
    'id': groep,
    'title': titel,
    'primary-type': soort,
    'secondary-types': tweede,
    'first-release-date': datum ?? '2000',
  },
  'media': [
    {
      'position': 1,
      'format': formaat,
      'tracks': [
        for (final (i, n) in nummers.indexed)
          {
            'position': i + 1,
            'number': formaat.contains('Vinyl') ? 'A${i + 1}' : '${i + 1}',
            'title': n,
            'length': 200000,
            'recording': {'title': n, 'disambiguation': uitleg, 'video': false},
          },
      ],
    },
  ],
};

ArtiestLiedjes van(List<Map<String, dynamic>> uitgaven) =>
    (LiedjesBouwer()..voegToe(uitgaven)).klaar(opgehaald: DateTime(2026, 12, 30), volledig: true);

void main() {
  group('"Paper Aeroplane" van Angus & Julia Stone', () {
    final lijst = echt();
    final keuzes = zoekLiedjes(lijst, 'paper aeroplane');

    test('is één liedje, op zeven platen van henzelf', () {
      expect(keuzes, hasLength(1));
      expect(keuzes.single.titel, 'Paper Aeroplane');
      expect(
        {for (final p in keuzes.single.platen) p.plaat.titel},
        {
          'Chocolates and Cigarettes',
          'Heart Full of Wine / Chocolates & Cigarettes',
          'A Book Like This',
          'iTunes Live: London Sessions',
          'Down the Way',
          'Memories of an Old Friend',
          'For You',
        },
      );
      expect(keuzes.single.eersteJaar, 2006);
    });

    test('de ep: nummer 4, 3:45, op elke uitgave', () {
      final ep = keuzes.single.platen.firstWhere((p) => p.plaat.titel.startsWith('Chocolates'));
      expect(ep.plaat.soort, RecordKind.ep);
      expect((ep.lied.nummer, ep.lied.schijf, ep.lied.seconden), (4, 0, 225));
      expect(ep.overal, isTrue);
    });

    test('het album: niet op de gewone cd, dus de uitgave waar het wel op staat', () {
      final album = keuzes.single.platen.firstWhere((p) => p.plaat.titel == 'A Book Like This');
      expect(album.overal, isFalse, reason: 'de Australische en Britse cd hebben het niet');
      expect(album.lied.nummer, 9);
      final u =
          (jsonDecode(File('test/data/angus_julia_stone_uitgaven.json').readAsStringSync()) as List).firstWhere(
                (r) => r['id'] == album.lied.uitgave,
              )
              as Map;
      expect(jsonEncode(u['media']), contains('Paper Aeroplane'));
      expect((u['media'] as List).first['format'], 'CD', reason: 'liever de Canadese cd dan de digitale');
    });

    test('de bonus-cd staat erbij', () {
      final down = keuzes.single.platen.firstWhere((p) => p.plaat.titel == 'Down the Way');
      expect((down.lied.schijf, down.lied.nummer), (2, 3));
    });

    test('live staat apart, de rest in blokken', () {
      final v = verdeelPlaten(keuzes.single);
      expect([for (final p in v.anders) p.plaat.titel], ['iTunes Live: London Sessions']);
      expect([for (final b in v.blokken) b.soort], [RecordKind.album, RecordKind.ep, RecordKind.compilation]);
      expect(
        {for (final p in v.blokken.last.platen) p.plaat.titel},
        {'Heart Full of Wine / Chocolates & Cigarettes', 'Memories of an Old Friend', 'For You'},
      );
    });

    test('ook terwijl je typt, zonder hoofdletters en met één letter fout', () {
      for (final q in ['pap', 'paper aer', 'PAPER AEROPLANE', 'paper aeroplne', 'aeroplane']) {
        expect(zoekLiedjes(lijst, q).map((k) => k.titel), contains('Paper Aeroplane'), reason: q);
      }
      expect(zoekLiedjes(lijst, 'zzz'), isEmpty);
      expect(zoekLiedjes(lijst, '  '), isEmpty);
    });

    test('bewaard en teruggelezen is hetzelfde', () {
      final terug = ArtiestLiedjes.uitJson(jsonDecode(jsonEncode(lijst.naarJson())) as Map<String, dynamic>)!;
      expect(jsonEncode(terug.naarJson()), jsonEncode(lijst.naarJson()));
      expect(zoekLiedjes(terug, 'paper aeroplane').single.platen, hasLength(7));
      expect(terug.volledig, isTrue);
    });
  });

  test('"&" is "and", accenten en apostrofs tellen niet', () {
    final l = van([
      uitgave('u1', 'g1', 'Plaat', ['Crash & Burn', 'Déjà Vu', "Don't Stop 'Til You Get Enough"]),
    ]);
    expect(zoekLiedjes(l, 'crash and burn').single.titel, 'Crash & Burn');
    expect(zoekLiedjes(l, 'deja vu').single.titel, 'Déjà Vu');
    expect(zoekLiedjes(l, 'dont stop til').single.titel, "Don't Stop 'Til You Get Enough");
  });

  test('een LP zegt "A1"; is er een cd, dan telt die, ook als ze later kwam', () {
    final l = van([
      uitgave('lp', 'g1', 'Thriller', ['Wanna Be', 'Baby', 'Billie Jean'], formaat: '12" Vinyl', datum: '1982'),
      uitgave('cd', 'g1', 'Thriller', [
        'Wanna Be',
        'Baby',
        'Girl',
        'Thriller',
        'Beat It',
        'Billie Jean',
      ], datum: '1984'),
    ]);
    final p = zoekLiedjes(l, 'billie jean').single.platen.single;
    expect((p.lied.nummer, p.lied.uitgave, p.overal), (6, 'cd', true));
    final alleenLp = van([
      uitgave('lp', 'g1', 'Thriller', ['Billie Jean'], formaat: '12" Vinyl'),
    ]);
    expect(zoekLiedjes(alleenLp, 'billie jean').single.platen.single.lied.nummer, 1);
  });

  test('een remix is hetzelfde liedje, maar staat bij de remixen; staat het gewone er ook op, dan niet', () {
    final l = van([
      uitgave('a', 'g1', 'Thriller', ['Billie Jean']),
      uitgave('b', 'g2', 'Thriller 25', ['Billie Jean (Kanye West mix)'], datum: '2008'),
      uitgave('c', 'g3', 'Billie Jean', ['Billie Jean', 'Billie Jean (instrumental)'], soort: 'Single'),
    ]);
    final k = zoekLiedjes(l, 'billie jean');
    expect(k, hasLength(1), reason: 'één liedje, geen drie');
    final v = verdeelPlaten(k.single);
    expect([for (final p in v.anders) p.plaat.titel], ['Thriller 25']);
    expect(v.anders.single.lied.titel, 'Billie Jean (Kanye West mix)');
    expect(
      [
        for (final b in v.blokken)
          for (final p in b.platen) p.plaat.titel,
      ],
      ['Thriller', 'Billie Jean'],
    );
    expect(v.blokken.last.platen.single.lied.titel, 'Billie Jean', reason: 'niet de instrumentale');
  });

  test('een live-opname op een gewone plaat herken je aan de uitleg van MusicBrainz', () {
    final l = van([
      uitgave('a', 'g1', 'Mango Tree', ['Paper Aeroplane'], soort: 'Single', uitleg: 'live: Triple J, Australia'),
    ]);
    expect(verdeelPlaten(zoekLiedjes(l, 'paper').single).anders, hasLength(1));
  });

  test('het beste past eerst, daarna wat op de meeste platen staat', () {
    final l = van([
      uitgave('a', 'g1', 'Een', ['Blue Moon', 'Blue', 'Kind of Blue']),
      uitgave('b', 'g2', 'Twee', ['Blue Moon', 'Blue Sky']),
    ]);
    expect([for (final k in zoekLiedjes(l, 'blue')) k.titel], ['Blue', 'Blue Moon', 'Blue Sky', 'Kind of Blue']);
  });

  test('een clip telt niet als plaat met het liedje', () {
    final u = uitgave('a', 'g1', 'Down the Way', ['Hold On', 'Big Jet Plane']);
    ((u['media'] as List).first['tracks'] as List)[1]['recording']['video'] = true;
    expect(zoekLiedjes(van([u]), 'big jet'), isEmpty);
  });

  test('de zinnen: waar het op staat, en waar op de plaat', () {
    final k = zoekLiedjes(echt(), 'paper aeroplane').single;
    expect(liedZin(k), 'Staat op 7 platen · eerst in 2006 · 3:45');
    LiedTreffer op(String t) => k.platen.firstWhere((p) => p.plaat.titel == t);
    expect(tegelRegels(k, op('Down the Way')), ('2010 · 3:43', 'Cd 2, nummer 3'));
    expect(tegelRegels(k, op('Chocolates and Cigarettes')), ('2006 · 3:45', 'Nummer 4'));
    expect(tegelRegels(k, op('iTunes Live: London Sessions')), ('2008 · 4:44', 'Live, nummer 4'));
    final l = van([
      uitgave('b', 'g2', 'Thriller 25', ['Billie Jean (Kanye West mix)'], datum: '2008'),
    ]);
    final b = zoekLiedjes(l, 'billie').single;
    expect(liedZin(b), 'Staat op 1 plaat · 2008 · 3:20');
    expect(tegelRegels(b, b.platen.single), ('2008 · 3:20', 'Kanye West mix, nummer 1'));
  });

  test('gewoon downloaden: een album waar het op elke uitgave staat, anders een ep of single', () {
    // Op beide albums van Angus & Julia Stone staat het alleen op een speciale uitgave.
    expect(hoofdplaat(zoekLiedjes(echt(), 'paper aeroplane').single).plaat.titel, 'Chocolates and Cigarettes');
    expect(hoofdplaat(zoekLiedjes(echt(), 'hold on').first).plaat.titel, 'Down the Way');
    final l = van([
      uitgave('b', 'g2', 'Remixen', ['Billie Jean (club mix)'], tweede: ['Remix']),
    ]);
    expect(hoofdplaat(zoekLiedjes(l, 'billie').single).plaat.titel, 'Remixen');
  });

  test('blokken naast elkaar zolang ze passen, in dezelfde volgorde', () {
    List<List<int>> r(List<int> l, int k) => blokRijen(l, (n) => n, k);
    expect(r([2, 1, 3], 8), [
      [2, 1, 3],
    ]);
    expect(r([2, 1, 3], 4), [
      [2, 1],
      [3],
    ]);
    expect(r([2, 1, 3], 2), [
      [2],
      [1],
      [3],
    ]);
    expect(r([9, 1], 8), [
      [9],
      [1],
    ], reason: 'naast een blok van meer dan één rij staat niets');
    expect(r(const [], 8), isEmpty);
  });

  group('je eigen platen erbij', () {
    final eigen = [
      (titel: 'Eigen plaat', jaar: 1999, single: false, nummers: [(titel: 'Zeldzaam', nummer: 5, seconden: 61)]),
      (titel: 'Down the Way', jaar: 2010, single: false, nummers: [(titel: 'Hold On', nummer: 1, seconden: 263)]),
    ];
    test('wat MusicBrainz niet kent, vind je toch', () {
      final k = zoekLiedjes(metEigen(echt(), eigen), 'zeldzaam').single;
      expect((k.titel, k.platen.single.plaat.titel, k.platen.single.plaat.eigen), ('Zeldzaam', 'Eigen plaat', true));
      expect(k.platen.single.overal, isTrue);
    });
    test('wat MusicBrainz wel kent, komt er niet dubbel bij', () {
      final l = metEigen(echt(), eigen);
      expect(zoekLiedjes(l, 'hold on').first.platen.where((p) => p.plaat.titel == 'Down the Way'), hasLength(1));
    });
    test('ook zonder MusicBrainz', () {
      expect(zoekLiedjes(metEigen(null, eigen), 'hold').single.platen.single.plaat.titel, 'Down the Way');
    });
  });

  test('halve en rare antwoorden breken niets', () {
    final l = van([
      {'id': 'x'},
      {
        'id': 'y',
        'title': 'T',
        'release-group': {'id': 'g'},
        'media': null,
      },
      {
        'id': 'z',
        'title': 'T',
        'release-group': {'id': 'g2', 'title': 'T'},
        'media': [
          {
            'tracks': [
              {'title': 'Nummer'},
            ],
          },
        ],
      },
    ]);
    expect(zoekLiedjes(l, 'nummer').single.platen.single.lied.seconden, 0);
    expect(ArtiestLiedjes.uitJson(const {'platen': 'nee'}), isNull);
  });
}
