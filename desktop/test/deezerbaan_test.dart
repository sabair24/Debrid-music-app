/// De rijbaan naar Deezer, en zijn weigering die als "gelukt" binnenkomt.
///
/// **Waarom dit bestaat.** Gemeten op 02-09-2026: de startpagina vuurt bij een koude start
/// eenenzestig verzoeken af, waar Deezer er ongeveer vijftig per vijf seconden toestaat. Van zestig
/// gelijktijdige verzoeken kwamen er tien terug met status **200** en dit lichaam:
///
///     {"error":{"type":"Exception","message":"Quota limit exceeded","code":4}}
///
/// De oude `_get` keek alleen naar `statusCode != 200`, gaf die map door, en de aanroeper zocht er
/// `data` in dat er niet in stond. "Deezer weigerde" werd zo een lege lijst — niet te onderscheiden
/// van "er is niets gevonden". Dat is de fout die deze toetsen vastzetten.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:debridmusic/deezerbaan.dart';

void main() {
  setUp(DeezerBaan.vergeet);

  test('DE KERN: een quotaweigering met status 200 is een fout, geen lege lijst', () async {
    final klant = MockClient((_) async => http.Response(
        jsonEncode({
          'error': {'type': 'Exception', 'message': 'Quota limit exceeded', 'code': 4}
        }),
        200,
        headers: {'content-type': 'application/json'}));

    await expectLater(
      DeezerBaan.haal('https://api.deezer.com/chart/0/albums', client: klant),
      throwsA(isA<DeezerFout>().having((e) => e.quota, 'quota', isTrue)),
    );
  });

  test('en een gewoon antwoord komt gewoon door', () async {
    final klant = MockClient((_) async => http.Response(
        jsonEncode({
          'data': [
            {'id': 1, 'title': 'Iets'}
          ]
        }),
        200,
        headers: {'content-type': 'application/json'}));

    final j = await DeezerBaan.haal('https://api.deezer.com/chart/0/albums', client: klant);
    expect((j?['data'] as List?), hasLength(1));
  });

  test('een andere fout van Deezer telt niet als budgetfout', () async {
    // Wachten helpt daar niet, en dat mag het scherm niet suggereren.
    final klant = MockClient((_) async => http.Response(
        jsonEncode({
          'error': {'type': 'DataException', 'message': 'no data', 'code': 800}
        }),
        200));

    await expectLater(
      DeezerBaan.haal('https://api.deezer.com/artist/0/related', client: klant),
      throwsA(isA<DeezerFout>().having((e) => e.quota, 'quota', isFalse)),
    );
  });

  test('een echte foutstatus wordt ook een fout', () async {
    final klant = MockClient((_) async => http.Response('', 503));
    await expectLater(
      DeezerBaan.haal('https://api.deezer.com/genre', client: klant),
      throwsA(isA<DeezerFout>()),
    );
  });

  // Controle 06-12-2026: de hoezen moeten "Deezer faalde" van "Deezer kent het niet" kunnen onderscheiden.
  test('elke fout telt mee in DeezerBaan.fouten, een gewoon antwoord niet', () async {
    Future<void> probeer(http.Client klant) async {
      try {
        await DeezerBaan.haal('https://api.deezer.com/search/album?q=x', client: klant);
      } on DeezerFout {/* verwacht */}
    }

    final voor = DeezerBaan.fouten;
    await probeer(MockClient((_) async => throw const SocketException('geen verbinding (toets)')));
    expect(DeezerBaan.fouten, voor + 1, reason: 'geen verbinding');
    await probeer(MockClient((_) async => http.Response('{"error":{"message":"Quota limit exceeded","code":4}}', 200)));
    expect(DeezerBaan.fouten, voor + 2, reason: 'de weigering die als 200 binnenkomt');
    await probeer(MockClient((_) async => http.Response('{"data":[]}', 200)));
    expect(DeezerBaan.fouten, voor + 2, reason: 'niets gevonden is geen fout');
  });

  test('de verzoeken houden afstand van elkaar', () async {
    // Dit is waar de baan voor bestaat: niet sneller dan het budget toestaat. Drie verzoeken
    // moeten dus minstens twee tussenpozen kosten.
    final klant = MockClient((_) async => http.Response('{"data":[]}', 200));
    final begin = DateTime.now();
    await Future.wait([
      for (var i = 0; i < 3; i++) DeezerBaan.haal('https://api.deezer.com/x$i', client: klant),
    ]);
    final duur = DateTime.now().difference(begin);
    expect(duur, greaterThanOrEqualTo(DeezerBaan.minimaleTussenpoos * 2),
        reason: 'zonder afstand houden loopt de startpagina zijn eigen budget omver');
  });

  test('DE GRENS: ook een klok die te vroeg afgaat houdt de afstand', () async {
    // 10-10-2026 op de bouwstraat (Linux): de toets hierboven gaf minder dan 2 × 110 ms. Eén
    // `delayed` en dan door vertrouwt erop dat de klok niet vóór zijn tijd afgaat. Deze klok doet
    // dat expres — 5 ms te vroeg — en de afstand moet er toch zijn.
    DeezerBaan.wacht = (d) {
      final korter = d - const Duration(milliseconds: 5);
      return Future<void>.delayed(korter.isNegative ? Duration.zero : korter);
    };
    addTearDown(() => DeezerBaan.wacht = Future<void>.delayed);
    final klant = MockClient((_) async => http.Response('{"data":[]}', 200));
    final begin = DateTime.now();
    await Future.wait([
      for (var i = 0; i < 3; i++) DeezerBaan.haal('https://api.deezer.com/y$i', client: klant),
    ]);
    expect(DateTime.now().difference(begin), greaterThanOrEqualTo(DeezerBaan.minimaleTussenpoos * 2));
  });

  test('de artiest-id-kaart wordt gedeeld', () {
    // Twee rijen zoeken dezelfde namen op. Delen scheelt niet alleen verzoeken: het dwingt af dat
    // beide dezelfde "Adele" bedoelen.
    expect(DeezerBaan.gekendId('adele'), isNull);
    DeezerBaan.onthoudId('adele', 75798);
    expect(DeezerBaan.gekendId('adele'), 75798);
    DeezerBaan.vergeet();
    expect(DeezerBaan.gekendId('adele'), isNull);
  });

  // Online zoeken duurde op de gsm 3,2 s, Deezer zelf 0,2 s: het spoor moet zeggen waar de rest zat.
  group('het spoor van trage verzoeken', () {
    late List<String> regels;
    setUp(() {
      regels = [];
      DeezerBaan.spoor = regels.add;
    });
    tearDown(() => DeezerBaan.spoor = null);

    test('een traag antwoord meldt het pad en de tijd, nooit de zoektekst', () async {
      final traag = MockClient((_) async {
        await Future<void>.delayed(DeezerBaan.traagVanaf + const Duration(milliseconds: 50));
        return http.Response(jsonEncode({'data': []}), 200);
      });
      await DeezerBaan.haal('https://api.deezer.com/search/album?q=geheime%20vraag&limit=20', client: traag);
      expect(regels, hasLength(1));
      expect(regels.single, startsWith('/search/album: '));
      expect(regels.single, contains('ms bij Deezer'));
      expect(regels.single, isNot(contains('geheime')));
    });

    test('een vlot antwoord zegt niets', () async {
      final vlot = MockClient((_) async => http.Response(jsonEncode({'data': []}), 200));
      await DeezerBaan.haal('https://api.deezer.com/search?q=x', client: vlot);
      expect(regels, isEmpty);
    });
  });
}
