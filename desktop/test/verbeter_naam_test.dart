/// Een naam of titel die niet klopt, verbeterd met wat er wél bestaat (verbeter_naam.dart).
library;

import 'package:debridmusic/catalog.dart' show CatalogTrackHit;
import 'package:debridmusic/eigen_zoeken.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:debridmusic/verbeter_naam.dart';
import 'package:debridmusic/versie_zoeker.dart';
import 'package:flutter_test/flutter_test.dart';

CatalogTrackHit _h(String artiest, String titel) => CatalogTrackHit(titel, artiest, null);
List<String> _uit(OpdrachtItem i, List<CatalogTrackHit> l) => [for (final h in bedoeldeNummers(i, l)) '${h.artist} — ${h.title}'];

/// Wat de winkels op 31-12-2026 echt gaven op "Jimmy Summerfield Never Leave Me This Way".
final _winkel = [
  _h('The Communards', "Don't Leave Me This Way (with Sarah Jane Morris)"),
  _h('Jimmy Somerville', "Don't Leave Me This Way (Live)"),
  _h('Jimmy Somerville', 'You Make Me Feel (Mighty Real)'),
  _h('Oliver Sim', 'Hideous (feat. Jimmy Somerville)'),
];

void main() {
  test('Saber, 31-12-2026: "jimmy summerfield, never leave me this way"', () {
    expect(_uit(const OpdrachtItem(artiest: 'Jimmy Summerfield', titel: 'Never Leave Me This Way'), _winkel),
        ["The Communards — Don't Leave Me This Way (with Sarah Jane Morris)", "Jimmy Somerville — Don't Leave Me This Way (Live)"]);
  });

  test('zelfde titel van iemand die er niet op lijkt: geen verbetering', () {
    expect(_uit(const OpdrachtItem(artiest: 'Pat Krimson', titel: 'Voodoo'), [_h('Martin Garrix', 'Voodoo'), _h('Godsmack', 'Voodoo')]),
        isEmpty);
  });

  test('de artiest klopt en de titel lijkt er niet op: geen verbetering', () {
    expect(_uit(const OpdrachtItem(artiest: 'Jimmy Somerville', titel: 'Never Can Say Goodbye'), _winkel), isEmpty);
    expect(_uit(const OpdrachtItem(artiest: 'Queen', titel: 'Bicycle'), [_h('Queen', 'Radio Ga Ga')]), isEmpty);
  });

  test('zonder artiest is het "van wie?", geen verbetering', () {
    expect(_uit(const OpdrachtItem(titel: 'Never Leave Me This Way'), _winkel), isEmpty);
  });

  group('wat het antwoord van de winkels doet vermoeden', () {
    Vermoeden na(String artiest, String titel, List<CatalogTrackHit> l) =>
        vermoedenUit(OpdrachtItem(artiest: artiest, titel: titel), VersieVondst(VondstSoort.bedoelJe, lijkt: l));

    test('een tikfout in de artiest alleen is ook een verbetering', () {
      final v = na('Jimmy Summerville', "Don't Leave Me This Way", _winkel);
      expect(v.zeker.first.artist, 'The Communards');
    });

    test('een ander heeft dat nummer: hoogstens vragen (Freddie Mercury → Queen, Pat Krimson → Godsmack)', () {
      final q = na('Freddie Mercury', 'Another One Bites the Dust', [_h('Queen', 'Another One Bites The Dust')]);
      expect((q.zeker.length, q.misschien.single.artist), (0, 'Queen'));
      final v = na('Pat Krimson', 'Voodoo', [_h('Godsmack', 'Voodoo'), _h('Godsmack', 'Bad Religion')]);
      expect((v.zeker.length, v.misschien.single.title), (0, 'Voodoo'));
    });

    test('precies wat je zei: niets te verbeteren', () {
      final v = na('Wes', 'Alane', [_h('Wes', 'Alane')]);
      expect((v.zeker.length, v.misschien.length), (0, 0));
    });
  });

  group('ertussen', () {
    Opdracht o(OpdrachtActie a, String titel, {OpdrachtWat wat = OpdrachtWat.nummer}) =>
        Opdracht(a, items: [OpdrachtItem(wat: wat, artiest: 'X', titel: titel)]);
    OpdrachtActie na(String zin, Opdracht o) => metErtussen(o, zin).actie;

    test('steek er … tussen: na wat nu speelt', () {
      for (final z in [
        'oh ja steek er jimmy summerfield tussen, never leave me this way',
        'steek er nog insomnia van faithless tussen',
        'doe er dancing queen van abba nog tussen',
        'speel tussendoor insomnia van faithless',
      ]) {
        expect(na(z, o(OpdrachtActie.spelen, 'Insomnia')), OpdrachtActie.hierna, reason: z);
      }
    });

    test('een titel met "tussen", en al het andere, blijft wat het was', () {
      expect(na('speel tussen de regels van X', o(OpdrachtActie.spelen, 'Tussen de regels')), OpdrachtActie.spelen);
      expect(na('speel insomnia', o(OpdrachtActie.spelen, 'Insomnia')), OpdrachtActie.spelen);
      expect(na('download het tussendoor', o(OpdrachtActie.download, 'Insomnia')), OpdrachtActie.download);
      expect(na('zet mijn lijst feest ertussen', const Opdracht(OpdrachtActie.spelen, lijst: 'Feest')), OpdrachtActie.spelen);
      expect(na('steek er mijn hele bib tussen', o(OpdrachtActie.spelen, '', wat: OpdrachtWat.bibliotheek)), OpdrachtActie.spelen);
    });
  });

  group('wat je al hebt, ook onder een rare naam', () {
    Track t(String a, String n, int s) =>
        Track(path: '$a-$n', title: n, artist: a, album: 'P', duration: Duration(seconds: s));
    final bib = [
      t('Communards* With Sarah Jane Morris feat. Sarah Jane Morris', "Don't Leave Me This Way", 273),
      t('Wes', 'Alane', 219),
      t('Wes', 'Alane (Todd Terry Mix)', 221),
    ];
    Track? heb(String a, String n, int s) => eigenVersie(bib, a, n, seconden: s);

    test('The Communards (with …) is het nummer dat je hebt', () {
      expect(heb('The Communards', "Don't Leave Me This Way (with Sarah Jane Morris)", 271), bib.first);
    });
    test('een andere lengte, artiest of mix niet', () {
      expect(heb('The Communards', "Don't Leave Me This Way (Gotham City Mix)", 1360), isNull);
      expect(heb('The Communards', "Don't Leave Me This Way (with Sarah Jane Morris)", 400), isNull);
      expect(heb('Thelma Houston', "Don't Leave Me This Way", 272), isNull);
      expect(heb('Wes', 'Alane (Todd Terry Mix)', 221), bib.last);
      expect(heb('Wes', 'Alane', 219), bib[1]);
      expect(heb('Wes', 'Alane (Trouser Mix)', 220), isNull);
    });
  });
}
