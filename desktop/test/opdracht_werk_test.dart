/// Een begrepen opdracht uitvoeren (opdracht_werk.dart), met nagespeelde diensten.
library;

import 'dart:async';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/nummer_versies.dart';
import 'package:debridmusic/online.dart' show GeenBronOmdat, ZoekUitkomst;
import 'package:debridmusic/opdracht.dart';
import 'package:debridmusic/opdracht_werk.dart';
import 'package:debridmusic/organize.dart' show TrackTags;
import 'package:debridmusic/soulseek.dart';
import 'package:debridmusic/versie_zoeker.dart';
import 'package:flutter_test/flutter_test.dart';

const _gewoon = NummerVersie(artiest: 'Wes', titel: 'Alane', seconden: 219, album: 'Welenga');
const _club = NummerVersie(artiest: 'Wes', titel: 'Alane (Club Mix)', merk: 'Club Mix', seconden: 484, album: 'Alane Remixes');
const _naamloos = NummerVersie(artiest: 'Wes', titel: 'Alane', seconden: 380, naamloos: true);
const _alle = NummerVersies([_gewoon, _club, _naamloos]);

SoulseekFile _f(String naam) =>
    SoulseekFile(username: 'x', filename: naam, size: 1, speed: 1, queueLength: 0, freeSlots: true);

class _Nep {
  VersieVondst Function(OpdrachtItem i) vind = (_) => const VersieVondst(VondstSoort.zeker, versies: _alle, keuze: _gewoon);
  List<CatalogAlbumHit> albums = const [];
  List<CatalogTrack> nummers = const [];
  Set<String> eigen = {};
  List<SoulseekFile> bron = [_f('a.flac')];
  Object? bronFout;
  ZoekUitkomst? uitkomst;

  final gehaald = <({String naam, String key, TrackTags? gezag, List<String> bestanden})>[];
  final redenen = <String>[];
  final gestopt = <String>[];
  int tegelijk = 0, hoogst = 0;
  Completer<void>? wacht;

  Future<List<SoulseekFile>> _zoek() async {
    tegelijk++;
    if (tegelijk > hoogst) hoogst = tegelijk;
    await (wacht?.future ?? Future<void>.delayed(const Duration(milliseconds: 1)));
    tegelijk--;
    if (bronFout != null) throw bronFout!;
    return bron;
  }

  late final diensten = OpdrachtDiensten(
    vind: (i) async => vind(i),
    zoekAlbums: (_) async => albums,
    albumNummers: (id) async => (CatalogAlbum(id, 'Thriller', null, '1982-11-30', nummers.length, 'album'), nummers),
    heb: (a, t, s) => eigen.contains(t),
    zoekBron: (v, alle) => _zoek(),
    zoekAlbumBron: (t, gezag, titels) => _zoek(),
    lossless: (f) => f.filename.endsWith('.flac'),
    // Zoals DownloadManager.zoekEnHaal.
    haal: ({required naam, required key, required zoek, authority}) async {
      var l = const <SoulseekFile>[];
      try {
        l = await zoek();
      } on GeenBronOmdat catch (e) {
        redenen.add(e.reden);
      }
      if (uitkomst != null) return uitkomst!;
      if (l.isEmpty) return ZoekUitkomst.geenBron;
      gehaald.add((naam: naam, key: key, gezag: authority, bestanden: [for (final f in l) f.filename]));
      return ZoekUitkomst.gestart;
    },
    stop: gestopt.add,
  );

  final versies = <String>[];

  OpdrachtWerk werk(List<OpdrachtItem> items, {Future<bool?> Function(NummerVersie v)? speelDirect}) => OpdrachtWerk(
        diensten,
        Opdracht(OpdrachtActie.download, items: items),
        bijVersie: (r, v, {required inHuis}) => versies.add('${v.titel}${inHuis ? ' in huis' : ''}'),
        speelDirect: speelDirect,
      );
}

Future<void> _even() => Future<void>.delayed(const Duration(milliseconds: 20));

const _alane = OpdrachtItem(artiest: 'Wes', titel: 'Alane');

void main() {
  late _Nep nep;
  setUp(() => nep = _Nep());

  test('zeker: meteen halen, en de andere versies blijven staan', () async {
    final w = nep.werk([_alane]);
    await w.begin();
    await _even();
    final r = w.regels.single;
    expect(r.stand, RegelStand.loopt);
    expect(nep.gehaald.single.naam, 'Alane');
    expect(nep.gehaald.single.gezag!.album, 'Welenga');
    expect(nep.gehaald.single.gezag!.seconds, 219);
    expect([for (final v in r.andere) v.seconden], [484, 380]);
  });

  test('wat je al hebt haalt hij niet, een andere versie wel', () async {
    nep.eigen = {'Alane'};
    final w = nep.werk([_alane]);
    await w.begin();
    await _even();
    expect(w.regels.single.stand, RegelStand.alInHuis);
    expect(nep.gehaald, isEmpty);
    w.kies(w.regels.single, _club);
    await _even();
    expect(nep.gehaald.single.naam, 'Alane (Club Mix)');
    expect([for (final r in w.regels) r.stand], [RegelStand.alInHuis, RegelStand.loopt], reason: 'een eigen regel erbij');
    expect([for (final v in w.regels.first.andere) v.seconden], [380], reason: 'die staat er niet nog eens onder');
    expect(w.regels.last.andere, isEmpty);
  });

  test('een versie zonder naam krijgt zijn lengte, anders is het dezelfde als de gewone', () {
    expect(titelVanVersie(_naamloos), 'Alane (versie 6.20)');
    expect({for (final v in _alle.alle) versieSleutel(v)}, hasLength(3));
  });

  test('bij twijfel: niets halen tot je kiest', () async {
    nep.vind = (_) => const VersieVondst(VondstSoort.kiesVersie, versies: _alle, mogelijk: [_club, _naamloos]);
    final w = nep.werk([_alane]);
    await w.begin();
    await _even();
    expect(w.regels.single.stand, RegelStand.kiezen);
    expect(nep.gehaald, isEmpty);
    w.kies(w.regels.single, _club);
    await _even();
    expect(w.regels.single.stand, RegelStand.loopt, reason: 'het antwoord op de vraag, geen regel erbij');
    expect(nep.gehaald.single.naam, 'Alane (Club Mix)');
  });

  test('"Van wie?": met jouw keuze opnieuw zoeken, en de mix die je noemde blijft', () async {
    final gevraagd = <OpdrachtItem>[];
    nep.vind = (i) {
      gevraagd.add(i);
      return i.artiest.isEmpty
          ? const VersieVondst(VondstSoort.vanWie)
          : const VersieVondst(VondstSoort.zeker, versies: _alle, keuze: _club);
    };
    final w = nep.werk([const OpdrachtItem(titel: 'Alane', versie: 'club mix')]);
    await w.begin();
    await w.kiesNummer(w.regels.single, const CatalogTrackHit('Alane (Radio Edit)', 'Wes', null));
    await _even();
    expect('${gevraagd.last}', 'nummer: Wes — Alane [club mix]');
    expect(nep.gehaald.single.naam, 'Alane (Club Mix)');
  });

  test('tikte je op een mix en noemde je er geen, dan is het die', () async {
    final gevraagd = <OpdrachtItem>[];
    nep.vind = (i) {
      gevraagd.add(i);
      return const VersieVondst(VondstSoort.niets);
    };
    final w = nep.werk([const OpdrachtItem(titel: 'Insomnia')]);
    await w.begin();
    await w.kiesNummer(w.regels.single, const CatalogTrackHit('Insomnia 2.0 (Avicii Remix)', 'Faithless', null));
    expect('${gevraagd.last}', 'nummer: Faithless — Insomnia 2.0 [Avicii Remix]');
  });

  group('Alleen mp3', () {
    test('dan vraagt de app het, en staat de reden bij de download', () async {
      nep.bron = [_f('a.mp3'), _f('b.mp3')];
      final w = nep.werk([_alane]);
      await w.begin();
      await _even();
      final r = w.regels.single;
      expect(r.stand, RegelStand.enkelMp3);
      expect(nep.redenen, ['alleen als mp3 gevonden']);
      expect(nep.gehaald, isEmpty);

      await w.neemMp3(r);
      expect(r.stand, RegelStand.loopt);
      expect(nep.gehaald.single.bestanden, ['a.mp3', 'b.mp3']);
    });

    test('is er ook flac, dan gaan alleen die mee, en blijven de mp3\'s klaar voor als het mislukt', () async {
      nep.bron = [_f('a.mp3'), _f('b.flac')];
      final w = nep.werk([_alane]);
      await w.begin();
      await _even();
      expect(nep.gehaald.single.bestanden, ['b.flac']);
      expect(w.regels.single.mp3, hasLength(1));
    });
  });

  test('geen bron, en een storing met haar eigen reden', () async {
    nep.bron = const [];
    var w = nep.werk([_alane]);
    await w.begin();
    await _even();
    expect(w.regels.single.stand, RegelStand.geenBron);
    expect(w.regels.single.reden, isNull);

    nep.bronFout = 'te vaak ingelogd';
    w = nep.werk([_alane]);
    await w.begin();
    await _even();
    expect(w.regels.single.reden, 'te vaak ingelogd');
    expect(nep.redenen.last, 'te vaak ingelogd');
  });

  test('komt hetzelfde nummer al binnen langs een andere weg, dan staat dat er', () async {
    nep.uitkomst = ZoekUitkomst.loopt;
    final w = nep.werk([_alane]);
    await w.begin();
    await _even();
    expect(w.regels.single.stand, RegelStand.loopt);
    expect(w.regels.single.reden, contains('al gehaald'));
  });

  test('Stop', () async {
    final w = nep.werk([_alane]);
    await w.begin();
    w.stop(w.regels.single);
    expect(nep.gestopt, [versieSleutel(_gewoon)]);
    expect(w.regels.single.stand, RegelStand.gestopt);
  });

  test('een gestopte zoekopdracht blijft gestopt', () async {
    nep.wacht = Completer<void>();
    nep.uitkomst = ZoekUitkomst.geannuleerd;
    final w = nep.werk([_alane]);
    await w.begin();
    w.stop(w.regels.single);
    nep.wacht!.complete();
    await _even();
    expect(w.regels.single.stand, RegelStand.gestopt);
  });

  test('drie nummers: één zoekopdracht tegelijk op Soulseek', () async {
    final w = nep.werk([_alane, _alane, _alane]);
    nep.vind = (_) => const VersieVondst(VondstSoort.zeker, versies: _alle, keuze: _club);
    await w.begin();
    await _even();
    expect(nep.gehaald, hasLength(3));
    expect(nep.hoogst, 1);
  });

  test('het venster dicht: de rest loopt gewoon door', () async {
    final w = nep.werk([_alane, _alane]);
    final klaar = w.begin();
    w.dispose();
    await klaar;
    await _even();
    expect(nep.gehaald, hasLength(2));
  });

  group('"Speel …" wat je niet hebt', () {
    const alane = OpdrachtItem(artiest: 'Wes', titel: 'Alane');

    test('de gewone versie klinkt meteen; er gaat geen tweede download naast', () async {
      final direct = <String>[];
      final w = nep.werk([alane], speelDirect: (v) async {
        direct.add(v.titel);
        return true;
      });
      await w.begin();
      await _even();
      expect(direct, ['Alane']);
      expect(nep.gehaald, isEmpty);
      expect(w.regels.single.stand, RegelStand.speelt);
      expect(nep.versies, ['Alane']);
    });

    test('nergens meteen te spelen: dan zoekt het werk zelf verder', () async {
      final w = nep.werk([alane], speelDirect: (v) async => throw StateError('geen verbinding'));
      await w.begin();
      await _even();
      expect(nep.gehaald, hasLength(1));
      expect(w.regels.single.stand, RegelStand.loopt);
    });

    test('Stop in de strook boven de speler: gestopt, en geen tweede zoektocht', () async {
      final w = nep.werk([alane], speelDirect: (v) async => null);
      await w.begin();
      await _even();
      expect(nep.gehaald, isEmpty);
      expect(w.regels.single.stand, RegelStand.gestopt);
    });

    test('een mix loopt langs de bewuste weg, en een tweede nummer klinkt niet door het eerste heen', () async {
      final direct = <String>[];
      Future<bool> speel(NummerVersie v) async {
        direct.add(v.titel);
        return true;
      }

      nep.vind = (_) => const VersieVondst(VondstSoort.zeker, versies: _alle, keuze: _club);
      await nep.werk([alane], speelDirect: speel).begin();
      await _even();
      expect(direct, isEmpty);
      expect(nep.gehaald.single.naam, contains('Club Mix'));

      nep.vind = (_) => const VersieVondst(VondstSoort.zeker, versies: _alle, keuze: _gewoon);
      nep.gehaald.clear();
      await nep.werk([alane, const OpdrachtItem(artiest: 'Wes', titel: 'Midiwa Bodo')], speelDirect: speel).begin();
      await _even();
      expect(direct, ['Alane']);
      expect(nep.gehaald, hasLength(1));
    });

    test('staat het er al, dan zegt hij dat het in huis is; een versie die je erbij haalt telt niet mee', () async {
      nep.eigen = {'Alane'};
      final w = nep.werk([alane]);
      await w.begin();
      await _even();
      expect(nep.versies, ['Alane in huis']);
      w.kies(w.regels.single, _club);
      await _even();
      expect(nep.gehaald, hasLength(1));
      expect(nep.versies, ['Alane in huis']);
    });
  });

  group('Een hele plaat', () {
    const item = OpdrachtItem(wat: OpdrachtWat.album, artiest: 'Michael Jackson', titel: 'Thriller');
    setUp(() {
      nep.albums = [CatalogAlbumHit(CatalogAlbum(1, 'Thriller', null, null, 3, 'album'), 'Michael Jackson')];
      nep.nummers = [for (var i = 0; i < 3; i++) CatalogTrack(i, 'Nummer $i', 'Michael Jackson', 200, 0)];
    });

    test('alleen wat ontbreekt, op zijn plek op de plaat', () async {
      nep.eigen = {'Nummer 1'};
      final w = nep.werk([item]);
      await w.begin();
      await _even();
      expect(w.regels.single.hadAl, 1);
      expect([for (final g in nep.gehaald) '${g.gezag!.trackNo}/${g.gezag!.trackTotal} ${g.naam} ${g.gezag!.year}'],
          ['1/3 Nummer 0 1982', '3/3 Nummer 2 1982']);
    });

    test('alles al in huis', () async {
      nep.eigen = {'Nummer 0', 'Nummer 1', 'Nummer 2'};
      final w = nep.werk([item]);
      await w.begin();
      expect(w.regels.single.stand, RegelStand.alInHuis);
    });

    test('boven de honderd: eerst vragen', () async {
      nep.nummers = [for (var i = 0; i < 101; i++) CatalogTrack(i, 'Nummer $i', 'X', 200, 0)];
      final w = nep.werk([item]);
      await w.begin();
      await _even();
      expect(w.regels.single.stand, RegelStand.veel);
      expect(nep.gehaald, isEmpty);
      nep.nummers = nep.nummers.take(2).toList();
      w.regels.single.nummers = nep.nummers;
      await w.haalPlaat(w.regels.single);
      expect(nep.gehaald, hasLength(2));
    });

    test('meer uitgaven: kies er een', () async {
      nep.albums = [
        CatalogAlbumHit(CatalogAlbum(2, 'Thriller 25', null, null, 30, 'album'), 'Michael Jackson'),
        CatalogAlbumHit(CatalogAlbum(3, 'Thriller 40', null, null, 34, 'album'), 'Michael Jackson'),
      ];
      final w = nep.werk([item]);
      await w.begin();
      expect(w.regels.single.stand, RegelStand.albumKiezen);
      expect(w.regels.single.albums, hasLength(2));
    });
  });

  test('"alles van" haalt niets', () async {
    final w = nep.werk([const OpdrachtItem(wat: OpdrachtWat.alles, artiest: 'Clouseau')]);
    await w.begin();
    expect(w.regels.single.stand, RegelStand.allesVan);
    expect(nep.gehaald, isEmpty);
  });
}
