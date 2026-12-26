// "Claude deelt in" brak af: "Het antwoord van het taalmodel was te lang en werd afgebroken" (Saber, 26-12-2026). De
// grens was 24.000 tokens voor denken en antwoorden samen, en hoe meer hoeken je al hebt, hoe langer hij zoekt (8.039,
// 12.875 en 15.089 bij de eerste drie keren). Een ruimere grens duurt langer dan een stille verbinding openblijft: het
// antwoord stroomt daarom binnen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/ai.dart';
import 'package:debridmusic/verzamelvoorstellen.dart';
import 'package:debridmusic/verzamelvraag.dart' show kVerzamelWacht;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _stuk(Map<String, dynamic> d) => 'event: ${d['type']}\ndata: ${jsonEncode(d)}\n\n';

String _stroom(String tekst, {String stop = 'end_turn', bool slot = true}) => [
      _stuk({
        'type': 'message_start',
        'message': {
          'content': [],
          'stop_reason': null,
          'usage': {'input_tokens': 54000, 'output_tokens': 1}
        }
      }),
      _stuk({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking', 'thinking': ''}}),
      _stuk({'type': 'ping'}),
      _stuk({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'thinking_delta', 'thinking': '{"nee":'}}),
      _stuk({'type': 'content_block_stop', 'index': 0}),
      _stuk({'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'text', 'text': ''}}),
      for (var i = 0; i < tekst.length; i += 7)
        _stuk({
          'type': 'content_block_delta',
          'index': 1,
          'delta': {'type': 'text_delta', 'text': tekst.substring(i, i + 7 > tekst.length ? tekst.length : i + 7)}
        }),
      _stuk({'type': 'content_block_stop', 'index': 1}),
      _stuk({'type': 'message_delta', 'delta': {'stop_reason': stop}, 'usage': {'output_tokens': 31000}}),
      if (slot) _stuk({'type': 'message_stop'}),
    ].join();

void main() {
  late Map<String, dynamic> gevraagd;
  AiService dienst(Stream<List<int>> Function() antwoord, {int status = 200, Duration? stil}) => AiService(() => 'sk-ant-x',
      stilHoogstens: stil ?? const Duration(seconds: 5),
      client: MockClient.streaming((r, lijf) async {
        gevraagd = jsonDecode(await lijf.bytesToString()) as Map<String, dynamic>;
        return http.StreamedResponse(antwoord(), status);
      }));

  /// Kapot gesneden waar het niet uitkomt: midden in een regel en midden in een letter met een accent.
  Stream<List<int>> snippers(String s) async* {
    final b = utf8.encode(s);
    for (var i = 0; i < b.length; i += 5) {
      yield b.sublist(i, i + 5 > b.length ? b.length : i + 5);
    }
  }

  test('DE KERN: het antwoord stroomt binnen, met ruimte om na te denken, en het verbruik klopt', () async {
    const json = '{"verzamelingen":[{"naam":"Raï"}],"correcties":[]}';
    final ai = dienst(() => snippers(_stroom(json)));
    (String, int, int)? verbruik;
    ai.bijGebruik = (soort, i, u) => verbruik = (soort, i, u);
    expect(await ai.vraagVerzamelvoorstel('deel in'), jsonDecode(json), reason: 'zonder wat hij dacht');
    expect(gevraagd['stream'], isTrue);
    expect(gevraagd['max_tokens'], 64000);
    expect(verbruik, ('verzamelvoorstel', 54000, 31000));
  });

  test('toch te lang: hij zegt eerlijk dat meteen opnieuw proberen niet helpt', () async {
    final ai = dienst(() => snippers(_stroom('{"verzamel', stop: 'max_tokens')));
    await expectLater(ai.vraagVerzamelvoorstel('x'),
        throwsA(isA<AiFout>().having((f) => '$f', 'zin', allOf(contains('te lang'), contains('helpt')))));
  });

  test('een fout midden in de stroom, een stroom die ophoudt en een stroom die stilvalt: nooit een half antwoord', () async {
    final druk = _stuk({'type': 'error', 'error': {'type': 'overloaded_error', 'message': 'Overloaded'}});
    await expectLater(dienst(() => snippers(druk)).vraagVerzamelvoorstel('x'),
        throwsA(isA<AiFout>().having((f) => '$f', 'zin', contains('druk'))));
    await expectLater(dienst(() => snippers(_stroom('{}', slot: false))).vraagVerzamelvoorstel('x'), throwsA(isA<AiFout>()));
    final hangt = StreamController<List<int>>()..add(utf8.encode(_stuk({'type': 'ping'})));
    await expectLater(
        dienst(() => hangt.stream, stil: const Duration(milliseconds: 50)).vraagVerzamelvoorstel('x').timeout(
            const Duration(seconds: 3)),
        throwsA(isA<AiFout>()));
  });

  test('een geweigerde sleutel leest zoals altijd', () async {
    await expectLater(dienst(() => snippers('{"error":{"message":"invalid"}}'), status: 401).vraagVerzamelvoorstel('x'),
        throwsA(isA<AiFout>().having((f) => '$f', 'zin', contains('niet geaccepteerd'))));
  });

  test('een toestel wacht even lang als de pc mag nadenken, en blijft daarna niet draaien', () async {
    expect(kVerzamelWacht, greaterThanOrEqualTo(const Duration(minutes: 20)));
    final gsm = Verzamelvoorstellen()..viaPc = () => (body) async => {'ok': true, 'bezig': 'bezig'};
    await gsm.vraag(elke: const Duration(milliseconds: 1), hoogstens: const Duration(milliseconds: 20));
    expect(gsm.bezig, isNull);
    expect(gsm.fout, isNotNull);
  });

  test('wat het kostte staat ook in het logboek als je het op de pc zelf vraagt', () {
    final main = File('lib/main.dart').readAsStringSync();
    final i = main.indexOf('Future<void> vraagVerzamelvoorstellen(BuildContext context)');
    expect(main.substring(i, main.indexOf('\n}\n', i)), contains('spoor:'));
  });

  test('de knop is te lezen op het lichte thema: wit op groen, niet zwart', () {
    final main = File('lib/main.dart').readAsStringSync();
    final i = main.indexOf('ColorScheme.light(');
    expect(main.substring(i, main.indexOf('ColorScheme.dark(', i)), contains('onSecondary: Colors.white'));
  });
}
