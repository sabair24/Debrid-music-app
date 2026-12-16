/// TheAudioDB die niet antwoordt, mag geen tweede fout geven die niemand opvangt. `then((_) => klaar = true, onError:
/// …)` maakt een Future van een bool, en dan moet onError een bool teruggeven: deed het dat niet, dan gooide de
/// afhandeling van de fout zelf een fout, buiten elk vangnet (gezien op 15-12-2026 bij het tekenen van Nu speelt).
library;

import 'dart:async';

import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('geen antwoord: geen beeld, en geen losse fout', () async {
    final los = <Object>[];
    var gevraagd = 0;
    await runZonedGuarded(() async {
      await http.runWithClient(() async {
        expect(await CoverEnricher(AppSettings()).artistArt('Iemand die zwijgt', voorrang: true), isNull);
        // De afhandeling van de gedeelde vraag loopt nog een tel na.
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }, () => MockClient((_) async {
        gevraagd++;
        throw http.ClientException('geen verbinding');
      }));
    }, (e, _) => los.add(e));
    expect(gevraagd, greaterThan(0), reason: 'anders zegt deze toets niets');
    expect(los, isEmpty);
  });
}
