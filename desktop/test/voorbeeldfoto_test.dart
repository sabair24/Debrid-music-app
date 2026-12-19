import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto_bronnen.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/voorbeeldfoto.dart';
import 'package:debridmusic/wikifotos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// De tegels van "Foto kiezen", en welke foto's erin staan (Saber, 19-12-2026, 3 Doors Down: een leeg vak, "zoeken heeft niet
/// alle resultaten").
void main() {
  final vroeger = FotoKast.vanWeb;
  late Directory map;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_voorbeeld_');
    setAppDirForTest(map.path);
    CoverEnricher.vergeetAudioDbZoeken();
  });
  tearDown(() {
    FotoKast.vanWeb = vroeger;
    try {
      map.deleteSync(recursive: true);
    } catch (_) {/* Windows houdt soms nog iets vast */}
  });

  group('de rij', () {
    test('DE KERN: hoogstens vier tegelijk, en elke foto komt er', () async {
      final open = <String, Completer<Uint8List?>>{};
      var meeste = 0, klaar = 0;
      FotoKast.vanWeb = (u) {
        final c = open[u] = Completer();
        if (open.length - klaar > meeste) meeste = open.length - klaar;
        return c.future;
      };
      final rij = VoorbeeldRij();
      final alles = [for (var i = 0; i < 11; i++) rij.haal('https://a.be/$i')];
      while (klaar < 11) {
        await pumpEventQueue();
        final nu = open.entries.where((e) => !e.value.isCompleted).first;
        klaar++;
        nu.value.complete(Uint8List.fromList([klaar]));
      }
      expect((await Future.wait(alles)).whereType<Uint8List>(), hasLength(11));
      expect(meeste, 4);
    });

    test('één keer per foto, maar een mislukte nog eens', () async {
      final gevraagd = <String>[];
      FotoKast.vanWeb = (u) async {
        gevraagd.add(u);
        return u == 'goed' || gevraagd.length > 2 ? Uint8List(3) : null;
      };
      final rij = VoorbeeldRij();
      expect(await rij.haal('goed'), isNotNull);
      expect(await rij.haal('goed'), isNotNull);
      expect(await rij.haal('druk'), isNull);
      expect(await rij.haal('druk'), isNotNull);
      expect(gevraagd, ['goed', 'druk', 'druk']);
    });

    test('is het venster dicht, dan wordt er niets meer gehaald', () async {
      final gevraagd = <String>[];
      final eerste = Completer<Uint8List?>();
      FotoKast.vanWeb = (u) {
        gevraagd.add(u);
        return eerste.future;
      };
      final rij = VoorbeeldRij(tegelijk: 1);
      final a = rij.haal('a'), b = rij.haal('b');
      await pumpEventQueue();
      rij.sluit();
      eerste.complete(null);
      expect(await a, isNull);
      expect(await b, isNull);
      expect(gevraagd, ['a']);
    });
  });

  group('welke foto\'s', () {
    Map<String, dynamic> foto(String titel) => {
          'title': titel,
          'imageinfo': [
            {
              'mime': 'image/jpeg',
              'width': 3000,
              'height': 2000,
              'size': 900000,
              'url': 'https://upload.wikimedia.org/wikipedia/commons/a/ab/${titel.substring(5)}',
            }
          ],
        };

    /// Een categorie van [hoeveel] foto's. [weigerVanaf]: de zoveelste vraag naar maten krijgt geen antwoord.
    MockClient commons(int hoeveel, {int weigerVanaf = 99, List<int>? vragen}) {
      var maten = 0;
      return MockClient((r) async {
        final q = r.url.queryParameters;
        if (q['action'] == 'wbgetentities') {
          return http.Response(
              jsonEncode({
                'entities': {
                  'Q1': {
                    'claims': {
                      'P373': [
                        {
                          'mainsnak': {
                            'datavalue': {'value': 'Band'}
                          }
                        }
                      ]
                    }
                  }
                }
              }),
              200);
        }
        if (q['list'] == 'categorymembers') {
          final n = int.parse(q['cmlimit']!);
          return http.Response(
              jsonEncode({
                'query': {
                  'categorymembers': [
                    for (var i = 0; i < hoeveel && i < n; i++) {'title': 'File:Band $i.jpg'}
                  ]
                }
              }),
              200);
        }
        if (q['prop'] == 'imageinfo') {
          final titels = q['titles']!.split('|');
          vragen?.add(titels.length);
          if (++maten >= weigerVanaf) return http.Response('', 503);
          return http.Response(
              jsonEncode({
                'query': {
                  'pages': [for (final t in titels) foto(t)]
                }
              }),
              200);
        }
        return http.Response('{}', 404);
      });
    }

    // Eén nagespeeld internet voor de hele vraag: `runWithClient` maakt er anders een per verzoek, en dan telt het niet door.
    Future<List<WikiPortret>> haal(http.Client net) =>
        http.runWithClient(() => WikiFotoService().portrettenVoor('Q1'), () => net);

    test('DE KERN: de hele categorie van Commons, vijftig per vraag', () async {
      final vragen = <int>[];
      final uit = await haal(commons(67, vragen: vragen));
      expect(uit, hasLength(67), reason: 'het waren er 30');
      expect(vragen, [50, 17]);
      final weer = await haal(MockClient((_) async => throw const SocketException('stil')));
      expect(weer, hasLength(67), reason: 'bewaard');
    });

    test('een halve lijst zie je wel, maar ze wordt niet onthouden', () async {
      final half = await haal(commons(67, weigerVanaf: 2));
      expect(half, hasLength(50));
      final heel = await haal(commons(67));
      expect(heel, hasLength(67));
    });

    test('alle foto\'s van TheAudioDB, en de app weet nog welke ze zelf toont', () async {
      const basis = 'https://r2.theaudiodb.com/images/media/artist';
      final net = MockClient((r) async => r.url.path.endsWith('search.php')
          ? http.Response(
              jsonEncode({
                'artists': [
                  {
                    'idArtist': '111',
                    'strArtist': '3 Doors Down',
                    // Zonder gewone fanart is de brede foto wat de app toont, en dan geven twee bronnen hetzelfde adres.
                    'strArtistWideThumb': '$basis/widethumb/w.jpg',
                    'strArtistFanart2': '$basis/fanart/2.jpg',
                    'strArtistFanart3': '$basis/fanart/3.jpg',
                    'strArtistFanart4': 'null',
                  }
                ]
              }),
              200)
          : http.Response('', 404));
      final uit = await http.runWithClient(() => appFotos('3 Doors Down', AppSettings()).last, () => net);
      expect(uit.map((f) => f.adres), containsAll(['$basis/widethumb/w.jpg', '$basis/fanart/2.jpg', '$basis/fanart/3.jpg']));
      expect(uit.where((f) => f.adres == '$basis/widethumb/w.jpg'), hasLength(1));
      expect(keuzeVanDeApp(uit, const {})?.adres, '$basis/widethumb/w.jpg');
      expect(uit.any((f) => f.adres.contains('null')), isFalse);
    });
  });
}
