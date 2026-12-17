import 'dart:convert';

import 'package:debridmusic/ai.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _item(String artiest, String titel,
        {String versie = '', bool genoemd = true, bool zeker = true, String wat = 'nummer'}) =>
    {'wat': wat, 'artiest': artiest, 'genoemd': genoemd, 'titel': titel, 'versie': versie, 'zeker': zeker};

void main() {
  group('Op de woorden, terwijl je typt', () {
    test('een downloadzin zet Opdracht aan', () {
      for (final z in [
        'download voor mij alane van wes', // Saber, 16-12-2026
        'Download alane van wes de todd terry mix',
        'kan je de lange versie van insomnia van faithless downloaden',
        'haal fetles insomnia monster mix',
        'hey kan je voor mij even children downloaden',
        'please download believe by cher',
        'can you get me the extended version of blue monday',
        'zet bohemian rhapsody in mijn bibliotheek',
        'download radio ga ga van queen',
        'download de lijst van schindler',
      ]) {
        expect(zinSoort(z), ZinSoort.opdracht, reason: z);
      }
    });

    test('een radio en een lijst blijven wat ze waren', () {
      for (final z in [
        '',
        'maak me een radio met 300 liedjes van de jaren 90, genre eurodance',
        'rustige jazz',
        'get lucky van daft punk',
        // Deze beginnen met "speel", maar klinken als een radio.
        'speel een radio rond wes',
        'speel nummers van de jaren 80',
        'play 80s hits',
        'speel muziek zoals daft punk',
        'speel 50 liedjes van abba',
        'een radio die niet te veel moet downloaden',
        'haalbare tempo\'s om op te lopen',
      ]) {
        expect(zinSoort(z), ZinSoort.radio, reason: z);
      }
      expect(zinSoort('maak een lijst met 50 kerstliedjes'), ZinSoort.lijst);
      expect(zinSoort('maak een lijst met kerstliedjes om te downloaden'), ZinSoort.lijst);
    });
  });

  test('spelen, de knoppen en je zones zijn een opdracht', () {
    const zones = [
      {'kantoor'},
      {'hal'},
    ];
    for (final z in [
      'speel alane van wes',
      'Speel Alane van Wes, de radio edit',
      'speel alane van wes, de todd terry radio mix',
      'play insomnia by faithless in the office',
      'zet dit in mijn lijst feest',
      'voeg dit toe aan feest',
      'pauze',
      'volgende',
      'zet het volume op 30',
      'kantoor zachter',
      // Het model zegt dan radio, en de app gaat vanzelf verder.
      'speel rustige jazz',
    ]) {
      expect(zinSoort(z, zones: zones), ZinSoort.opdracht, reason: z);
    }
    expect(zinSoort('speel een nieuwe lijst met kerstliedjes', zones: zones), isNot(ZinSoort.opdracht));
  });

  group('Het antwoord van het model', () {
    test('het laatste album: spelen mag zonder titel, downloaden gaat naar zijn pagina', () {
      final speel = leesOpdracht({
        'actie': 'spelen',
        'items': [_item('Stromae', '', wat: 'album')]
      });
      expect(speel.actie, OpdrachtActie.spelen);
      expect(speel.items.single.wat, OpdrachtWat.album);
      final haal = leesOpdracht({
        'actie': 'download',
        'items': [_item('Stromae', '', wat: 'album')]
      });
      expect(haal.items.single.wat, OpdrachtWat.alles);
    });

    test('nummers met hun mix, in jouw woorden', () {
      final o = leesOpdracht({
        'actie': 'download',
        'items': [_item('Wes', 'Alane', versie: 'todd terry mix'), _item('Faithless', 'Insomnia')]
      });
      expect(o.actie, OpdrachtActie.download);
      expect([for (final i in o.items) '$i'], ['nummer: Wes — Alane [todd terry mix]', 'nummer: Faithless — Insomnia']);
    });

    test('een artiest die het model er zelf bij bedacht, is maar een wenk', () {
      final o = leesOpdracht({'actie': 'download', 'items': [_item('Michael Jackson', 'Billie Jean', genoemd: false)]});
      expect(o.items.single.artiest, '');
      expect(o.items.single.gok, 'Michael Jackson');
    });

    test('rommel doet niets', () {
      for (final j in [
        null,
        'geen json',
        {'actie': 'formatteer'},
        {'actie': 'download', 'items': []},
        {'actie': 'download', 'items': [_item('Wes', '')]},
        {'actie': 'download', 'items': [_item('', '', wat: 'alles')]},
      ]) {
        expect(leesOpdracht(j).actie, OpdrachtActie.onbekend, reason: '$j');
      }
      expect(leesOpdracht({'actie': 'verboden', 'items': []}).actie, OpdrachtActie.verboden);
    });

    test('dubbels weg, en hoogstens vijfentwintig', () {
      final o = leesOpdracht({
        'actie': 'download',
        'items': [_item('Wes', 'Alane'), _item('wes', 'alane'), for (var i = 0; i < 40; i++) _item('A', 'Nummer $i')]
      });
      expect(o.items, hasLength(kOpdrachtMaxItems));
      expect(o.items[1].titel, 'Nummer 0');
    });
  });

  group('De vraag', () {
    test('het goedkoopste model, zonder denken', () {
      final b = opdrachtBody(' download alane ');
      expect(b['model'], 'claude-haiku-5-5');
      expect(b['thinking'], {'type': 'disabled'});
      expect((b['output_config'] as Map)['effort'], 'low');
      expect((b['messages'] as List).single['content'], 'download alane');
    });

    test('elk veld staat in required, anders weigert de dienst het schema', () {
      final s = opdrachtSchema();
      expect((s['properties'] as Map).keys.toSet(), (s['required'] as List).toSet());
      final items = ((s['properties'] as Map)['items'] as Map)['items'] as Map;
      expect((items['properties'] as Map).keys.toSet(), (items['required'] as List).toSet());
      // `zone` komt alleen nog van een pc op 3.9.811; het model kiest het niet meer.
      expect(((s['properties'] as Map)['actie'] as Map)['enum'],
          [for (final a in OpdrachtActie.values) if (a != OpdrachtActie.zone) a.name]);
    });

    test('vraagOpdracht geeft het antwoord door zoals het is', () async {
      final ai = AiService(() => 'sleutel', client: MockClient((r) async {
        expect(jsonDecode(r.body)['model'], kOpdrachtModel);
        return http.Response(
            jsonEncode({
              'content': [
                {'type': 'text', 'text': jsonEncode({'actie': 'download', 'items': [_item('Wes', 'Alane')]})}
              ],
              'stop_reason': 'end_turn',
            }),
            200);
      }));
      expect(leesOpdracht(await ai.vraagOpdracht('download alane van wes')).items.single.artiest, 'Wes');
    });

    test('een afgekapt antwoord is een fout en geen halve opdracht', () async {
      final ai = AiService(() => 'sleutel', client: MockClient((r) async => http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': '{"actie":"download","items":[{"wat":"nummer","art'}
            ],
            'stop_reason': 'max_tokens',
          }),
          200)));
      expect(() => ai.vraagOpdracht('x'), throwsA(isA<AiFout>()));
    });
  });
}
