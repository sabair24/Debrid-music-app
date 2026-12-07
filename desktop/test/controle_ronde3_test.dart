// Controle van 06-12-2026, ronde 3a: de reparaties die zonder toestel, netwerk of pc niet na te spelen zijn, geborgd op
// hun regel (brontoetsen) en waar het kan op gedrag (VensterSluiter, discogsVervangtMb).
import 'dart:io';

import 'package:debridmusic/album_facts_resolver.dart';
import 'package:debridmusic/updater.dart';
import 'package:flutter_test/flutter_test.dart';

String _lees(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

/// Het lijf van de functie die begint met [kop], tot de eerste regel die op dezelfde inspringing sluit.
String _lijf(String bron, String kop, {String sluit = '\n  }\n'}) {
  final begin = bron.indexOf(kop);
  expect(begin, isNonNegative, reason: 'niet gevonden: $kop');
  final eind = bron.indexOf(sluit, begin);
  return bron.substring(begin, eind < 0 ? bron.length : eind);
}

void main() {
  group('#7 het voortgangsvenster van het bijwerken gaat hoogstens één keer dicht', () {
    test('DE KERN: twee keer sluiten popt één keer', () {
      final s = VensterSluiter();
      var pops = 0;
      s.sluit(() => pops++);
      s.sluit(() => pops++);
      expect(pops, 1, reason: 'de tweede pop haalde de pagina eronder weg');
      expect(s.open, isFalse);
    });

    test('ging het venster zelf dicht (terugknop, Annuleren), dan popt niemand nog', () {
      final s = VensterSluiter();
      var pops = 0;
      s.dicht();
      s.sluit(() => pops++);
      expect(pops, 0);
    });

    test('aangesloten: de terugknop doet wat Annuleren doet, en elke pop gaat langs de sluiter', () {
      final b = _lees('lib/updater.dart');
      final lijf = _lijf(b, 'Future<void> _haalEnInstalleer(', sluit: '\n}\n');
      expect(lijf, contains('canPop: false,'));
      expect(lijf, contains('.then((_) => sluiter.dicht())'));
      expect(lijf, contains('sluiter.sluit(() => Navigator.pop(d));'));
      expect(RegExp(r'sluiter\.sluit\(\(\) => navigator\.pop\(\)\);').allMatches(lijf), hasLength(2));
      expect(lijf, isNot(contains('    navigator.pop();')), reason: 'geen kale pop meer');
    });
  });

  group('#14 een vastgezette Discogs-persing', () {
    test('DE KERN: een terugval op een andere persing gooit een MusicBrainz-antwoord niet weg', () {
      expect(discogsVervangtMb(discogsGevraagd: true, mbHad: true, gekregen: 222, pinned: 111), isFalse);
    });

    test('de vastgezette persing zelf neemt het over, ook van MusicBrainz', () {
      expect(discogsVervangtMb(discogsGevraagd: true, mbHad: true, gekregen: 111, pinned: 111), isTrue);
    });

    test('had MusicBrainz niets, dan is elke Discogs-persing beter dan niets', () {
      expect(discogsVervangtMb(discogsGevraagd: true, mbHad: false, gekregen: 222, pinned: 111), isTrue);
      expect(discogsVervangtMb(discogsGevraagd: false, mbHad: false, gekregen: 222, pinned: null), isTrue);
    });

    test('neemt Discogs het over van MusicBrainz, dan gaan mbid, extra\'s en passing mee weg', () {
      final b = _lees('lib/album_facts_resolver.dart');
      final tak = b.substring(b.indexOf('final mbHad = out.isNotEmpty;'), b.indexOf('final pinGehaald ='));
      expect(tak, contains('discogsVervangtMb(discogsGevraagd: discogsGevraagd, mbHad: mbHad, gekregen: e.releaseId, pinned: pinned)'));
      final naOvername = tak.substring(tak.indexOf('if (mbHad) {'));
      expect(naOvername, contains('mbid = null;'), reason: 'anders komt de hoes van de MusicBrainz-persing');
      expect(naOvername, contains('bonus = const <BonusTrack>[];'));
      expect(naOvername, contains('bestFit = matchAlbumTracks(out, album.tracks, album.artist, album: album.title).namesEverything;'));
    });
  });

  group('#6 titel rechtzetten: een fout laat de knop niet draaien', () {
    test('beide dialogen vangen de fout en tonen hem', () {
      final m = _lees('lib/main.dart');
      var van = 0;
      for (var i = 0; i < 2; i++) {
        final aanroep = m.indexOf('await lib.pasTitelsAan(', van);
        expect(aanroep, isNonNegative, reason: 'aanroep ${i + 1}');
        final voor = m.substring(aanroep - 40, aanroep);
        expect(voor, contains('try {'), reason: 'aanroep ${i + 1} staat in een try');
        final na = m.substring(aanroep, aanroep + 400);
        expect(na, contains('} catch (e) {'));
        expect(na, contains('_busy = false;'));
        expect(na, contains("_mislukt = ['\$e'];"));
        van = aanroep + 1;
      }
    });
  });

  group('#8 de warmtemeter zwijgt onderweg', () {
    test('geen verzoek naar de eigen deur, die weigert het toch: de regels blijven op het toestel', () {
      final m = _lees('lib/main.dart');
      final stuur = m.substring(m.indexOf('stuur: _meldMeting = (regels) async {'));
      final wacht = stuur.indexOf("if (netStore.onderweg) throw StateError(");
      expect(wacht, isNonNegative);
      expect(wacht, lessThan(stuur.indexOf('final c = RemoteClient(e, timeout: const Duration(seconds: 10));')),
          reason: 'vóór er een client (en een verbinding) komt');
    });
  });

  group('#27 de radio vraagt TorBox, nooit de lokale motor', () {
    test('resolveRadio sluit de lokale aria2-torrent uit, en weet wat er klaarstaat', () {
      final o = _lees('lib/online.dart');
      final radio = _lijf(o, 'Future<String?> resolveRadio(');
      expect(radio, contains('resolveForDownload(r, null, alleenTorbox: true, klaarBijTorbox: isCached(r))'));
      final halen = _lijf(o, 'Future<(TbTorrent, List<TbFile>)> resolveForDownload(');
      expect(halen, contains('if (!alleenTorbox && lokaalVoor(r)) {'));
      expect(halen, contains('patient: !(klaarBijTorbox ?? r.cached)'));
    });
  });
}
