// Controle van 06-12-2026, ronde 3b (middel en laag): de reparaties geborgd op gedrag waar dat kan
// (eigenKopieOverslaan, CatalogusKopie.merk, de credits over de Discogs-baan, de reden uit writeTagFields) en op
// hun regel waar het scherm, de radio of de downloadrace nodig zou zijn.
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/catalogus_kopie.dart';
import 'package:debridmusic/credits.dart';
import 'package:debridmusic/discogs.dart';
import 'package:debridmusic/organize.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _lees(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

/// Het stuk van [bron] vanaf [kop] tot [sluit] (standaard: de volgende klasse op het hoogste niveau).
String _stuk(String bron, String kop, {String sluit = '\nclass '}) {
  final begin = bron.indexOf(kop);
  expect(begin, isNonNegative, reason: 'niet gevonden: $kop');
  final eind = bron.indexOf(sluit, begin + kop.length);
  return bron.substring(begin, eind < 0 ? bron.length : eind);
}

Directory _map(String naam) {
  final d = Directory.systemTemp.createTempSync(naam);
  addTearDown(() {
    try {
      d.deleteSync(recursive: true);
    } catch (_) {}
  });
  return d;
}

void main() {
  group('#15 de eigen kopie van de catalogus wordt niet bij elke herverbinding opnieuw ingelezen', () {
    test('DE KERN: hetzelfde merk en de kopie staat al op het scherm: overslaan', () {
      expect(eigenKopieOverslaan(merk: '10|5', vorigMerk: '10|5', toontAlEenKopie: true), isTrue);
    });

    test('een ander merk, geen merk of niets op het scherm: wel inlezen', () {
      expect(eigenKopieOverslaan(merk: '11|6', vorigMerk: '10|5', toontAlEenKopie: true), isFalse);
      expect(eigenKopieOverslaan(merk: null, vorigMerk: null, toontAlEenKopie: true), isFalse,
          reason: 'geen bestand is geen "hetzelfde bestand"');
      expect(eigenKopieOverslaan(merk: '10|5', vorigMerk: '10|5', toontAlEenKopie: false), isFalse,
          reason: 'staat er iets anders op het scherm, dan moet de kopie er weer op');
    });

    test('het merk volgt het bestand: geen bestand → null, bewaard → een merk, gewist → weer null', () async {
      setAppDirForTest(_map('dm_kopie_merk_').path);
      const kopie = CatalogusKopie();
      expect(await kopie.merk(), isNull);
      await kopie.bewaar({'tracks': <dynamic>[]});
      final eerste = await kopie.merk();
      expect(eerste, isNotNull);
      expect(await kopie.merk(), eerste, reason: 'niets veranderd, hetzelfde merk');
      await kopie.wis();
      expect(await kopie.merk(), isNull);
    });

    test('aangesloten: _toonEigenKopie vraagt het merk en vergeet het na wissen', () {
      final b = _lees('lib/lan/client_session.dart');
      expect(b, contains('eigenKopieOverslaan('));
      expect(b, contains('_eigenKopieMerk = merk;'));
      final wis = b.indexOf('await kopie.wis();');
      expect(wis, isNonNegative);
      expect(b.indexOf('_eigenKopieMerk = null;', wis), isNonNegative);
    });
  });

  group('#16 de credits vragen Discogs over de gedeelde baan', () {
    test('DE KERN: een storing telt mee en wordt niet als "geen credits" onthouden', () async {
      setAppDirForTest(_map('dm_credits_baan_').path);
      DiscogsService.transportErrors = 0;
      final s = AppSettings()..discogsToken = 'proef';
      var vragen = 0;
      var stuk = true;
      await http.runWithClient(() async {
        final c = CreditsService(s);
        expect(await c.forAlbum('Sia', 'Titans'), isEmpty);
        expect(DiscogsService.transportErrors, greaterThan(0),
            reason: 'alleen de baan van DiscogsService telt storingen — een eigen http.get niet');
        final naEerste = vragen;
        stuk = false;
        final terug = await c.forAlbum('Sia', 'Titans');
        expect(vragen, greaterThan(naEerste), reason: 'de lege uitslag na een storing was onthouden');
        expect(terug.map((x) => '${x.role}: ${x.name}'), ['Producer: Greg Kurstin']);
      },
          () => MockClient((req) async {
                vragen++;
                if (stuk) return http.Response('', 503);
                if (req.url.path.contains('/database/search')) {
                  return http.Response(jsonEncode({
                    'results': [
                      {'id': 77}
                    ]
                  }), 200);
                }
                return http.Response(
                    jsonEncode({
                      'tracklist': [{}],
                      'extraartists': [
                        {'role': 'Producer', 'name': 'Greg Kurstin'}
                      ],
                    }),
                    200);
              }));
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('aangesloten: geen eigen http.get meer in forAlbum', () {
      final lijf = _stuk(_lees('lib/credits.dart'), 'Future<List<Credit>> forAlbum(', sluit: '\n  static int _rank(');
      expect(lijf, isNot(contains('http.get(')));
      expect(lijf, contains('discogs.zoekUitgaven('));
      expect(lijf, contains('discogs.plaatMetNummers(release: id)'));
    });
  });

  group('#3 tags rechtzetten schrijft op een isolate, met de echte reden', () {
    test('DE KERN: een weigering zegt waarom, niet "herkende de tag niet"', () async {
      final d = _map('dm_schrijfreden_');
      final mp3 = File('${d.path}${Platform.pathSeparator}kaal.mp3')..writeAsBytesSync(List.filled(64, 0));
      String? reden;
      expect(await writeTagFields(mp3, {'TITLE': 'x'}, waarom: (w) => reden = w), isFalse);
      expect(reden, 'geen ID3v2-kop');

      final flac = File('${d.path}${Platform.pathSeparator}kort.flac')..writeAsBytesSync([1, 2, 3]);
      reden = null;
      expect(await writeTagFields(flac, {'TITLE': 'x'}, waarom: (w) => reden = w), isFalse);
      expect(reden, 'het bestand is te klein om een FLAC te zijn');
    });

    test('aangesloten: applyRecognised en pasTitelsAan schrijven niet meer op de draad van het scherm', () {
      final b = _lees('lib/library.dart');
      for (final kop in [
        'Future<({int written, List<String> failed})> applyRecognised(',
        'Future<({int written, List<String> failed})> pasTitelsAan(',
      ]) {
        final lijf = _stuk(b, kop, sluit: '\n  }\n');
        expect(lijf, contains('await writeTagFields(File(t.path), velden, waarom: redenen.add)'), reason: kop);
        expect(lijf, isNot(contains('writeFlacFields(')), reason: kop);
        expect(lijf, isNot(contains('writeMp3Fields(')), reason: kop);
      }
    });
  });

  group('schermen', () {
    final m = _lees('lib/main.dart');

    test('#4 een eigen artiestfoto die niet bewaard wordt, laat de knop niet draaien', () {
      final lijf = _stuk(m, 'Future<void> _voegToe(', sluit: '\n  }\n');
      // Alleen de catch rond setArtistArt telt: _haalt = false staat ook op het pad van een onleesbare foto.
      final begin = lijf.indexOf('} catch (e) {', lijf.indexOf('await lib.setArtistArt('));
      expect(begin, isNonNegative);
      final vang = lijf.substring(begin, lijf.indexOf('return;', begin));
      expect(vang, contains("_melding = 'Niet bewaard: \$e'"));
      expect(vang, contains('_haalt = false;'));
    });

    test('#5 een hernummering die mislukt, zegt dat en geeft de knop terug', () {
      final lijf = _stuk(_stuk(m, 'class _RenumberDialogState'), 'Future<void> _go(', sluit: '\n  }\n');
      expect(lijf, contains("'Nummering niet overgenomen: \$e'"));
      expect(lijf, contains('setState(() => _busy = false);'));
    });

    test('#41 Klaar om te kiezen herbouwt niet op elke tik van de afspeelpositie', () {
      final k = _stuk(m, 'class _KlaarOmTeKiezenSchermState');
      expect(k, contains('context.select<PlayerStore, int>((p) => p.staatVersie);'));
      expect(k, isNot(contains('context.watch<PlayerStore>()')));
    });

    test('#43 en #44 Kwaliteit: lijsten alleen opnieuw bij een andere stand, en één open rij op sleutel', () {
      final k = _stuk(m, 'class _KwaliteitViewState');
      expect(k, contains('_lijstenVan != lib.standVersie'));
      expect(k, isNot(contains('context.watch<DownloadManager>()')));
      expect(k, contains('String? _open;'));
      expect(k, contains("ValueKey('kwaliteit|\$sleutel')"));
    });
  });

  group('radio', () {
    final r = _lees('lib/radio.dart');

    test('#30 een bestand dat niet weg kon, wordt niet elke ronde opnieuw geprobeerd', () {
      expect(r, contains('bezig: _opruimMislukt'));
      expect(r, contains('_opruimMislukt.add(pad);'));
      final schoon = r.indexOf('_opruimMislukt.clear();');
      expect(schoon, isNonNegative);
      expect(r.lastIndexOf('_doorRadio.clear();', schoon), isNonNegative,
          reason: 'bij een nieuwe start begint de lijst opnieuw');
    });

    test('#31 de start werkt met het plan ZONDER wat niet past', () {
      final i = r.indexOf("_plan = _zonderPastNiet(_plan, 'de start');");
      expect(i, isNonNegative);
      expect(r.indexOf('final plan = _plan;', i), greaterThan(i));
    });
  });

  group('downloaden', () {
    final o = _lees('lib/online.dart');

    test('#28 wint TIDAL, dan bakt de verliezer niets meer en ruimt zijn bestand op', () {
      expect(o, contains('if (viaTidal || job.cancelled) return null;'));
      expect(o, contains('await _discardStaged(laat.path);'));
    });

    test('#29 de vinyljacht kijkt pas naar de schijf voor een kandidaat die beter is', () {
      expect(o, contains('if (!beter || !File(v.pad).existsSync()) continue;'));
    });
  });

  test('#34 de volle warmronde wijkt voor feiten die wachten', () {
    final f = _lees('lib/facts_warmer.dart');
    expect(f, contains('bool _feitenWachten = false;'));
    expect(f, contains('|| _feitenWachten'));
    expect(f, contains('if (!_feitenWachten && _todo().isNotEmpty) _feitenWachten = true;'),
        reason: 'de art-veeg die wijkt, zet de vlag');
    // Op de inspringing van _sweep, niet de declaratie ("bool _feitenWachten = false;").
    final reset = f.indexOf('\n    _feitenWachten = false;\n');
    expect(reset, isNonNegative);
    expect(f.indexOf('final todo = _todo();', reset), greaterThan(reset));
  });
}
