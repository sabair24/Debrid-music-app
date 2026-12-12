/// Wie een radio loslaat, meldt daarna nog wat er staat (12-12-2026, reeks W van de zoneproef).
///
/// Reeks W nam een radio (Usher) van de Mac over naar de pc. De Mac kreeg "verplaatst", liet de radio los en pauzeerde, en
/// meldde dat niet. Buiten de radio meldde een speler zonder bewaarde rij niets (`_saveProgress`: `if (!radioMode)
/// return;`). In de zonelijst stond de Mac als "speelt, radio Usher", en de pc vroeg hem vier keer om te stoppen terwijl hij
/// al stilstond. Klonk er een online radionummer (een adres, geen id op de pc), dan kon zelfs die melding niet in de
/// gedeelde stand.
///
/// Wat hier vastligt:
/// - wie de radio loslaat, houdt het nummer dat klonk als rij van één, en meldt, ook als hij al stilstond;
/// - een speler zonder bewaarde rij meldt ook buiten de radio ([meldingZonderBewaren]);
/// - staat een nummer zonder id stil buiten de radio, dan gaat "speelt niets" naar de eigen zone, niet naar "waar je
///   gebleven bent". Speelt het, of speelt er een radio, dan blijft het zoals het was;
/// - een radiostart die door een nieuwere ingehaald werd, geeft op. De oude, trage overschreef de nieuwe.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/lan/sharing.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/settings.dart';

void main() {
  final a = Track(path: '/m/a.flac', title: 'A', artist: 'X', album: 'Y');
  final b = Track(path: '/m/b.flac', title: 'B', artist: 'X', album: 'Y');
  final online = Track(path: 'https://bron.example/dl/lose.flac', title: 'Lose My Breath', artist: "Destiny's Child", album: '');

  group('meldingZonderBewaren: wat een speler meldt als zijn rij niet bewaard wordt', () {
    test('buiten de radio de rij zoals ze staat: na de radio is dat het nummer dat klonk', () {
      final naRadio = meldingZonderBewaren(online, radio: false, rij: [online], index: 0);
      expect(naRadio.rij, [online]);
      expect(naRadio.index, 0);
      final rij = meldingZonderBewaren(b, radio: false, rij: [a, b], index: 1);
      expect(rij.rij, [a, b]);
      expect(rij.index, 1);
      final leeg = meldingZonderBewaren(a, radio: false);
      expect(leeg.rij, [a], reason: 'een lege rij: het nummer zelf');
      expect(leeg.index, 0);
    });

    test('in de radio de radiorij, zoals altijd (radioMelding), zonder de voorstellen', () {
      final items = [
        RadioItem(artist: 'X', title: 'A', local: a),
        RadioItem(artist: 'Z', title: 'Voorstel', voorstel: true),
        RadioItem(artist: 'X', title: 'B', local: b),
      ];
      final m = meldingZonderBewaren(b, radio: true, radioRij: items, radioIndex: 2);
      final r = radioMelding(items, 2);
      expect(m.rij, r.rij);
      expect(m.index, r.index);
      expect(m.rij, [a, b]);
      expect(meldingZonderBewaren(b, radio: true).rij, [b], reason: 'een lege radio: het nummer zelf');
    });
  });

  group('een nummer zonder id op de pc (een online radionummer, een los adres)', () {
    late Directory map;
    late LanSharing pc;

    setUp(() {
      map = Directory.systemTemp.createTempSync('dm_radio_verlaten_');
      setAppDirForTest(map.path);
      pc = LanSharing(
          library: LibraryStore()
            ..rootPath = map.path
            ..configDirOverride = map.path,
          settings: AppSettings()..lanEnabled = false);
    });

    tearDown(() => map.deleteSync(recursive: true));

    test('staat het stil buiten de radio, dan "speelt niets" voor de eigen zone', () {
      final op = pc.progressOp(online.path, const Duration(seconds: 30), false, [online.path], 0);
      expect(op, isNotNull, reason: 'tot 12-12-2026 kwam hier niets: de zone bleef "speelt"');
      expect(op!['trackId'], '');
      expect(op['playing'], isFalse);
      expect(op['alleenZone'], isTrue, reason: 'niet "waar je gebleven bent": dat blijft bij wie overnam');
      expect(op['queue'], isEmpty);
    });

    test('speelt het, of speelt er een radio: zoals altijd niets (geen id, en de radio meldt zijn eigen nummers)', () {
      expect(pc.progressOp(online.path, Duration.zero, true, [online.path], 0), isNull);
      expect(pc.progressOp(online.path, Duration.zero, false, [online.path], 0, radio: {'artiest': 'Usher', 'naam': 'Usher'}),
          isNull);
    });

    test('een nummer uit de bibliotheek: zoals altijd', () {
      final pad = '${map.path}${Platform.pathSeparator}a.flac';
      final op = pc.progressOp(pad, Duration.zero, false, [pad], 0)!;
      expect(op['trackId'], isNotEmpty);
      expect(op.containsKey('alleenZone'), isFalse);
    });

    test('de zone staat daarna niet meer als spelend, en "waar je gebleven bent" blijft', () async {
      final staat = LanStateStore(File('${map.path}/state.json'));
      final nu = DateTime.now().millisecondsSinceEpoch;
      final reg = ZoneRegister(
        state: staat,
        pcId: 'pc-THUIS',
        pcNaam: 'THUIS',
        nummer: (id) => (titel: 'Titel $id', artiest: 'Usher', album: 'Album', duurMs: 200000),
        klok: () => nu,
      );
      addTearDown(() async {
        await reg.dispose();
        await staat.dispose();
      });
      reg.stroomOpen('mac-1', naam: 'Mac', soort: ZoneSoort.mac);
      ZoneStaat mac() => reg.lijst().firstWhere((z) => z.id == 'dev:mac-1');
      staat.applyOps([
        {
          'type': 'progress',
          'trackId': 't1',
          'positionMs': 1000,
          'queue': ['t1'],
          'index': 0,
          'playing': true,
          'radio': {'artiest': 'Usher', 'naam': 'Usher'},
          'at': DateTime.now().millisecondsSinceEpoch - 1000,
        }
      ], deviceId: 'mac-1', deviceName: 'Mac');
      expect(mac().playing, isTrue);
      expect(mac().radio, isNotEmpty);
      // De radio ging naar de pc; de Mac staat stil op een online nummer.
      staat.applyOps([pc.progressOp(online.path, const Duration(seconds: 42), false, [online.path], 0)!],
          deviceId: 'mac-1', deviceName: 'Mac');
      expect(mac().playing, isFalse);
      expect(mac().speeltIets, isFalse);
      expect(mac().radio, isEmpty, reason: 'de radio speelt hier niet meer');
      expect(staat.progress.trackId, 't1', reason: '"waar je gebleven bent" blijft staan');
    });
  });

  group('de bedrading (brontekst)', () {
    final speler = File('lib/player.dart').readAsStringSync();
    final app = File('lib/main.dart').readAsStringSync();

    String blok(String bron, String begin) {
      final i = bron.indexOf(begin);
      expect(i, greaterThanOrEqualTo(0), reason: begin);
      return bron.substring(i, bron.indexOf('\n  }\n', i));
    }

    test('wie de radio loslaat, houdt het nummer dat klonk als rij van één, en meldt', () {
      final b = blok(speler, 'Future<void> verlaatRadio() async {');
      expect(b.indexOf('final klonk = current;'), allOf(greaterThan(0), lessThan(b.indexOf('_verlaatRadio();'))));
      expect(b, contains('_order = [klonk];'));
      expect(b, contains('unawaited(_saveProgress(force: true));'));
    });

    test('een speler zonder bewaarde rij meldt ook buiten de radio', () {
      final b = blok(speler, 'Future<void> _saveProgress({bool force = false}) async {');
      expect(b, isNot(contains('if (!radioMode) return;')));
      expect(b, contains('meldingZonderBewaren(t,'));
    });

    test('een toestel meldt "speelt niets" voor een nummer zonder id dat buiten de radio stilstaat', () {
      final i = app.indexOf('final id = library.gedeeldId(track.path);');
      expect(i, greaterThan(0));
      final b = app.substring(i, app.indexOf("'deviceId': ik!.id,", i));
      expect(b, contains('if (id == null && (playing || player.radioMode)) return;'));
      expect(b, contains("'trackId': id ?? '',"));
      expect(b, contains("if (m.alleenZone || id == null) 'alleenZone': true,"));
    });

    test('een radiostart die ingehaald werd, geeft op vóór hij de radio start', () {
      final i = app.indexOf('keuring.elkeLengte = _elkeLengte(zaadNu);');
      expect(i, greaterThan(0));
      final wacht = app.indexOf('if (beurt != _afstemBeurt)', i);
      expect(wacht, greaterThan(i));
      expect(wacht, lessThan(app.indexOf('final reden = await radio.start([', i)));
    });
  });
}
