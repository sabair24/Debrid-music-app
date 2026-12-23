// Last.fm weigert sinds 01-12-2026 alles behalve scrobbelen zonder betaald account: HTTP 403, fout 33 "Pro Required". De app
// gaf dan stil niets, drie weken lang (gemeten 23-12-2026). Nu: niet verder vragen, geven wat er bewaard is, en het zeggen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:debridmusic/lastfm.dart';

http.Response _json(Object j, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(j)), status);

const _tags = {
  'toptags': {
    'tag': [
      {'name': 'french', 'count': 100},
    ],
  },
};
const _pro = {'error': 33, 'message': 'Pro Required'};

void main() {
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('lf_weiger'));
  tearDown(() => map.deleteSync(recursive: true));

  test('na een weigering: het bewaarde antwoord, hoe oud ook, en geen vragen meer', () async {
    var nu = DateTime(2026, 9, 1);
    var open = true;
    var vragen = 0;
    LastfmWeigering? gemeld;
    final z = LastfmZoeker(
      client: MockClient((_) async {
        vragen++;
        return open ? _json(_tags) : _json(_pro, 403);
      }),
      buffer: map.path,
      klok: () => nu,
      tussenpoos: Duration.zero,
    )..bijWeigering = (w) => gemeld = w;
    expect(await z.tags('Stromae', sleutel: 's'), ['french']);
    expect(z.weigering, isNull);

    open = false;
    nu = DateTime(2026, 12, 23);
    expect(await z.tags('Stromae', sleutel: 's'), ['french'], reason: 'ouder dan 30 dagen, maar beter dan niets');
    expect(z.weigering?.code, 33);
    expect(gemeld?.betaald, isTrue);
    expect(vragen, 2);

    expect(await z.tags('Adele', sleutel: 's'), isNull, reason: 'nooit bewaard');
    expect(vragen, 2, reason: 'die dag niet opnieuw vragen');

    nu = nu.add(const Duration(hours: 25));
    await z.tags('Adele', sleutel: 's');
    expect(vragen, 3, reason: 'na een dag één keer opnieuw proberen');
  });

  test('een andere sleutel mag meteen, en een goed antwoord haalt de weigering weg', () async {
    final z = LastfmZoeker(
      client: MockClient((r) async => r.url.queryParameters['api_key'] == 'nieuw' ? _json(_tags) : _json(_pro, 403)),
      buffer: map.path,
      tussenpoos: Duration.zero,
    );
    expect(await z.tags('Stromae', sleutel: 'oud'), isNull);
    expect(z.weigering, isNotNull);
    expect(await z.tags('Stromae', sleutel: 'nieuw'), ['french']);
    expect(z.weigering, isNull);
  });

  test('een storing is geen weigering', () async {
    var vragen = 0;
    final z = LastfmZoeker(
      client: MockClient((_) async {
        vragen++;
        return http.Response('stuk', 500);
      }),
      buffer: map.path,
      tussenpoos: Duration.zero,
    );
    expect(await z.tags('Stromae', sleutel: 's'), isNull);
    expect(await z.tags('Stromae', sleutel: 's'), isNull);
    expect(z.weigering, isNull);
    expect(vragen, 2);
  });
}
