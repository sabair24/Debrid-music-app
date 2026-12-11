// Nu speelt stottert niet meer door twee klussen op de achtergrond (Saber, 08-12-2026: "app stottert, neem over en meet").
// Gemeten op de pc, met de draaiende cd op Nu speelt:
// - de versie-terugzetter, 10 minuten na de start: 702 bestanden in _dubbel in 11,2 s, en 8 s lang 37–60 beelden per
//   seconde — de tekendraad wachtte per bestand op de draaiende schijf (kop en tags synchroon gelezen);
// - de ronde Nieuwe releases: kiezen over 613 artiesten hield de tekendraad 2 × 0,37 s en 0,48 s vast.
// Beide lopen nu op een eigen draad. Hoe hier gemeten wordt: een timer die elke milliseconde wil tikken; het langste gat
// tussen twee tikken is hoe lang het scherm niets kon doen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/catalog.dart' show CatalogAlbum;
import 'package:debridmusic/fingerprint.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/nieuwe_releases.dart';
import 'package:debridmusic/organize.dart' show readTags;
import 'package:debridmusic/startrijen.dart' show bezitssleutel;
import 'package:debridmusic/versie_terugzetter.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/warm_log.dart';
import 'package:flutter_test/flutter_test.dart';

/// Langer mag het scherm niet stilstaan. Ruimte voor de timer van Windows (tot ~16 ms) en een drukke bouwstraat; op de
/// tekendraad is het gat het hele werk (hieronder telkens 600 ms of meer).
const _grensMs = 150;

void _bezig(int ms) {
  final s = Stopwatch()..start();
  while (s.elapsedMilliseconds < ms) {}
}

/// Het langste gat tussen twee tikken van een timer van 1 ms terwijl [werk] loopt, het stuk tot het einde meegerekend.
Future<int> _langsteGat(Future<void> Function() werk) async {
  final klok = Stopwatch()..start();
  var vorige = 0, langste = 0;
  final t = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final nu = klok.elapsedMilliseconds;
    if (nu - vorige > langste) langste = nu - vorige;
    vorige = nu;
  });
  await werk();
  final nu = klok.elapsedMilliseconds;
  if (nu - vorige > langste) langste = nu - vorige;
  t.cancel();
  return langste;
}

Uint8List _flac({required int hz, required int bits, required Map<String, String> tags}) {
  final out = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> body, bool laatste) {
    out.add([(laatste ? 0x80 : 0) | type, (body.length >> 16) & 0xFF, (body.length >> 8) & 0xFF, body.length & 0xFF]);
    out.add(body);
  }

  final si = Uint8List(34);
  final totaal = hz * 200;
  si[10] = (hz >> 12) & 0xFF;
  si[11] = (hz >> 4) & 0xFF;
  si[12] = ((hz & 0x0F) << 4) | (1 << 1) | (((bits - 1) >> 4) & 1);
  si[13] = (((bits - 1) & 0x0F) << 4) | ((totaal >> 32) & 0x0F);
  si[14] = (totaal >> 24) & 0xFF;
  si[15] = (totaal >> 16) & 0xFF;
  si[16] = (totaal >> 8) & 0xFF;
  si[17] = totaal & 0xFF;
  blok(0, si, false);
  final b = BytesBuilder();
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final ven = utf8.encode('reference libFLAC 1.4.3');
  u32(ven.length);
  b.add(ven);
  u32(tags.length);
  for (final e in tags.entries) {
    final c = utf8.encode('${e.key}=${e.value}');
    u32(c.length);
    b.add(c);
  }
  blok(4, b.toBytes(), false);
  blok(1, List.filled(64, 0), true);
  out.add(List.filled(4096, 0x5A));
  return out.toBytes();
}

/// Een draaiende schijf die per bestand 150 ms nodig heeft, en een kop die "cd" zegt — ook waar het bestand zelf 24 bit
/// is. Zo is aan de ronde te zien dat ze deze lezer gebruikte. Op het hoogste niveau: hij gaat mee naar de eigen draad.
DubbelKop _trageCdLezer(String pad) {
  _bezig(150);
  return (cd: true, tags: readTags(File(pad)), fout: null);
}

DubbelKop _kapotteLezer(String pad) => throw StateError('kapot');

class _GeenVingerafdruk extends Fingerprinter {
  @override
  bool get available => false;
  @override
  Future<Fingerprint?> of(String path, {bool compressed = false, bool heel = false}) async => null;
}

CatalogAlbum _plaat(int id, String titel, String datum, {String soort = 'album'}) =>
    CatalogAlbum(id, titel, null, datum, 10, soort);

void main() {
  group('de versie-terugzetter leest _dubbel op een eigen draad', () {
    late Directory root, config;
    late String sep, anker;
    const tags = {'ARTIST': 'Toto', 'ALBUM': 'Toto IV', 'TITLE': 'Africa', 'TRACKNUMBER': '10'};

    String schrijf(String pad, {int hz = 44100, int bits = 16}) {
      final f = File(pad)..parent.createSync(recursive: true);
      f.writeAsBytesSync(_flac(hz: hz, bits: bits, tags: tags));
      return f.path;
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('dm_stotter_');
      config = Directory.systemTemp.createTempSync('dm_stotter_cfg_');
      sep = Platform.pathSeparator;
      anker = schrijf('${root.path}${sep}Albums${sep}Toto${sep}Toto IV${sep}10 - Africa.flac');
      versies.wis();
      resetSoortenVoorToets();
    });
    tearDown(() {
      versies.wis();
      resetSoortenVoorToets();
      root.deleteSync(recursive: true);
      config.deleteSync(recursive: true);
    });

    test('DE KERN: een trage schijf houdt het scherm niet vast — alleen de eigen draad wacht', () async {
      final gedaan = [
        for (var i = 0; i < 4; i++)
          schrijf('${root.path}$sep${'_dubbel'}${sep}kopie $i${sep}10 - Africa.flac', hz: 96000, bits: 24),
      ];
      final bestand = '${config.path}${sep}versies_dubbel.json';
      File(bestand).writeAsStringSync(jsonEncode(gedaan));
      var gevraagd = 0;
      // Zoals in de app: er loopt een timer, en die gaat niet over naar een andere draad. Neemt de ronde `this` mee naar de
      // eigen draad, dan breekt ze hier ("object is unsendable").
      final timer = Timer(const Duration(hours: 1), () {});
      final terug = VersieTerugzetter(
        wortel: root.path,
        nummerVan: (a, t, {int? seconden}) {
          gevraagd++;
          return anker;
        },
        klaar: () async => timer.cancel(),
        bestand: bestand,
        cdNodig: (_) => false,
        vingerafdruk: _GeenVingerafdruk(),
        log: WarmLog('${config.path}${sep}versies.log'),
        lezer: _trageCdLezer,
      );
      late Terugzetuitslag uit;
      final gat = await _langsteGat(() async => uit = await terug.ronde());
      timer.cancel();
      expect(gevraagd, 4, reason: 'de kop zei "cd" voor alle vier: de ronde gebruikte de lezer (het bestand zelf is 24 bit)');
      expect(uit.bekeken, 0, reason: 'allemaal al nagekeken, en hun nummer heeft een cd');
      expect(gat, lessThan(_grensMs), reason: 'het scherm stond $gat ms stil; 4 × 150 ms lezen hoort op de eigen draad');
    });

    test('een bestand dat niet te lezen is: "fout", en het staat in versies.log', () async {
      final kopie = schrijf('${root.path}$sep${'_dubbel'}${sep}10 - Africa.flac');
      final besluiten = <String, String>{};
      final logPad = '${config.path}${sep}versies.log';
      final terug = VersieTerugzetter(
        wortel: root.path,
        nummerVan: (a, t, {int? seconden}) => anker,
        klaar: () async {},
        bestand: '${config.path}${sep}versies_dubbel.json',
        vingerafdruk: _GeenVingerafdruk(),
        log: WarmLog(logPad),
        bijBesluit: (pad, besluit) => besluiten[pad] = besluit,
        lezer: _kapotteLezer,
      );
      final uit = await terug.ronde();
      expect(besluiten, {kopie: 'fout'});
      expect(uit.bleven, 1);
      expect(File(logPad).readAsStringSync(), contains('_dubbel: $kopie — Bad state: kapot'));
    });

    test('leesDubbelKop: een cd-kop met tags; 24/96 is geen cd', () {
      final cd = leesDubbelKop(schrijf('${root.path}${sep}x${sep}cd.flac'));
      expect(cd.cd, isTrue);
      expect(cd.tags?.title, 'Africa');
      expect(cd.tags?.artist, 'Toto');
      expect(cd.fout, isNull);
      final hires = leesDubbelKop(schrijf('${root.path}${sep}x${sep}hires.flac', hz: 96000, bits: 24));
      expect(hires.cd, isFalse);
      expect(hires.tags?.title, 'Africa');
      expect(leesDubbelKop(schrijf('${root.path}${sep}x${sep}24-44.flac', bits: 24)).cd, isFalse);
      expect(leesDubbelKop(schrijf('${root.path}${sep}x${sep}16-48.flac', hz: 48000)).cd, isFalse);
    });

    test('leesDubbelKoppen geeft per pad zijn kop, ook over een andere draad', () async {
      final a = schrijf('${root.path}${sep}x${sep}a.flac');
      final b = schrijf('${root.path}${sep}x${sep}b.flac', hz: 96000, bits: 24);
      final k = await leesDubbelKoppen([a, b]);
      expect(k.keys, [a, b]);
      expect(k[a]!.cd, isTrue);
      expect(k[b]!.cd, isFalse);
      expect(k[b]!.tags?.album, 'Toto IV');
    });
  });

  group('de ronde Nieuwe releases kiest op een eigen draad', () {
    final nu = DateTime(2026, 12, 8);

    /// Een paar artiesten met van alles: nieuw, oud, een remix, een live-plaat, iets dat al in bezit is.
    List<Aanbod> klein() => [
          Aanbod(artiest: 'Dua Lipa', relevantie: 5, albums: [
            _plaat(1, 'Radical Optimism', '2026-11-20'),
            _plaat(2, 'Training Season', '2026-10-01', soort: 'single'),
            _plaat(3, 'Training Season (Remixes)', '2026-10-15', soort: 'single'),
            _plaat(4, 'Future Nostalgia', '2020-03-27'),
            _plaat(5, 'Houdini', '2026-09-20', soort: 'single'),
          ]),
          Aanbod(artiest: 'Sting', relevantie: 3, albums: [
            _plaat(10, 'Live at the Olympia', '2026-11-01'),
            _plaat(11, 'Fields of Gold', '2026-11-10', soort: 'single'),
            _plaat(12, 'Ten Summoner\'s Tales', '1993-03-09'),
            _plaat(13, 'Nieuwe EP', '2026-12-01', soort: 'ep'),
          ], eerder: const {'fields of gold': 1993}),
          Aanbod(artiest: 'Adele', relevantie: 4, albums: [
            _plaat(20, '30', '2026-11-19'),
            _plaat(21, 'Easy on Me', '2026-10-15', soort: 'single'),
          ]),
        ];

    test('per keuze wat kiesUitgaven geeft; geteld wordt alleen waar telWeg aan staat', () async {
      const albums = (
        soorten: {UitgaveSoort.album, UitgaveSoort.ep},
        terug: kNieuwTerug,
        vooruit: kNieuwVooruit,
        perArtiest: 4,
        max: kNieuwMax,
        telWeg: true
      );
      const singles = (
        soorten: {UitgaveSoort.single},
        terug: kNieuwTerug,
        vooruit: kNieuwVooruit,
        perArtiest: 6,
        max: kNieuwMax,
        telWeg: true
      );
      final inBezit = {bezitssleutel('Adele', '30')};
      final r = await kiesUitgavenApart(klein(), [albums, singles, kOudeLijst], nu: nu, alInBezit: inBezit);
      final weg = <String, int>{};
      List<int> ids(List<NieuweUitgave> l) => [for (final u in l) u.album.id];
      List<int> zo(Uitgavekeuze k, Map<String, int>? w) => ids(kiesUitgaven(klein(),
          nu: nu,
          alInBezit: inBezit,
          terug: k.terug,
          vooruit: k.vooruit,
          perArtiest: k.perArtiest,
          max: k.max,
          soorten: k.soorten,
          weg: w));
      expect(r.lijsten.map(ids).toList(), [zo(albums, weg), zo(singles, weg), zo(kOudeLijst, null)]);
      expect(r.weg, weg);
      expect(r.weg, isNotEmpty, reason: 'er viel iets af (live, al in bezit, oud nummer): anders meet de toets niets');
      expect(ids(r.lijsten[2]), isNotEmpty);
      expect(ids(kiesUitgaven(klein(), nu: nu, alInBezit: inBezit)), ids(r.lijsten[2]),
          reason: 'de oude lijst is kiesUitgaven met zijn eigen standaarden');
      expect(ids(kiesUitgaven(klein(), nu: nu, alInBezit: inBezit, terug: 60, perArtiest: 1, max: 50)),
          zo(kOudeLijstVerwant, null), reason: 'de aanvulling van de oude lijst zoals ze was');
    });

    test('de oude lijst en haar aanvulling kiezen zoals vroeger: 90 en 60 dagen terug, 2 en 1 per artiest, 15 en 50', () async {
      // Twintig artiesten met elk drie nieuwe platen: 20, 50, 75 en 100 dagen oud, en één over 30 dagen.
      final twintig = [
        for (var a = 0; a < 20; a++)
          Aanbod(artiest: 'Artiest $a', relevantie: a.toDouble(), albums: [
            for (final (j, dagen) in [20, 50, 75, 100, -30].indexed)
              _plaat(a * 10 + j, 'Plaat $j van $a',
                  nu.subtract(Duration(days: dagen)).toIso8601String().substring(0, 10)),
          ]),
      ];
      List<int> ids(List<NieuweUitgave> l) => [for (final u in l) u.album.id];
      final r = await kiesUitgavenApart(twintig, [kOudeLijst, kOudeLijstVerwant], nu: nu);
      expect(ids(r.lijsten[0]), ids(kiesUitgaven(twintig, nu: nu)));
      expect(r.lijsten[0], hasLength(15));
      expect(ids(r.lijsten[1]), ids(kiesUitgaven(twintig, nu: nu, terug: 60, perArtiest: 1, max: 50)));
      expect(r.lijsten[1], hasLength(20));
      expect(r.weg, isEmpty, reason: 'de oude lijst telt niet mee in het verslag');
    });

    test('DE KERN: kiezen over veel artiesten houdt het scherm niet vast', () async {
      // Zoals de pc: honderden artiesten met elk hun hele discografie, waarvan het meeste ver buiten het venster valt. De
      // titels zijn zwaarder dan gemiddeld (heruitgave-merken voor de regexen): 150 artiesten kosten hier wat er op de pc
      // 613 kostten.
      List<Aanbod> maak(int n) => [
        for (var a = 0; a < n; a++)
          Aanbod(artiest: 'Artiest $a', relevantie: a % 7 / 1, albums: [
            for (var j = 0; j < 60; j++)
              j < 3
                  ? _plaat(a * 100 + j, 'Nieuw $j van $a', '2026-1${j % 3}-0${1 + j}', soort: j == 0 ? 'single' : 'album')
                  : _plaat(a * 100 + j, 'Plaat $j van $a (Remastered ${1990 + j % 30}) - Deluxe Edition',
                      '${1970 + j % 50}-0${1 + j % 9}-1${j % 9}',
                      soort: j % 3 == 0 ? 'single' : 'album'),
          ]),
      ];
      const keuzes = <Uitgavekeuze>[
        (soorten: {UitgaveSoort.album, UitgaveSoort.ep}, terug: kNieuwTerug, vooruit: kNieuwVooruit, perArtiest: 4,
         max: kNieuwMax, telWeg: true),
        (soorten: {UitgaveSoort.single}, terug: kNieuwTerug, vooruit: kNieuwVooruit, perArtiest: 6, max: kNieuwMax,
         telWeg: true),
        kOudeLijst,
      ];
      // Een snelle bouwserver is geen fout van de app (11-12-2026: twee keer 507 ms, de release van 3.9.793 bleef rood):
      // dan meer artiesten, tot het kiezen op de tekendraad ruim boven de grens zit — anders meet de toets niets.
      var veel = maak(150);
      int meet() {
        final klok = Stopwatch()..start();
        for (final k in keuzes) {
          kiesUitgaven(veel,
              nu: nu, terug: k.terug, vooruit: k.vooruit, perArtiest: k.perArtiest, max: k.max, soorten: k.soorten);
        }
        return klok.elapsedMilliseconds;
      }

      var opDeTekendraad = meet();
      for (var n = 300; opDeTekendraad <= 4 * _grensMs && n <= 1200; n *= 2) {
        veel = maak(n);
        opDeTekendraad = meet();
      }
      expect(opDeTekendraad, greaterThan(4 * _grensMs),
          reason: 'op de tekendraad kost dit $opDeTekendraad ms: ruim boven de grens, anders meet de toets niets');
      late List<List<NieuweUitgave>> lijsten;
      final gat = await _langsteGat(() async => lijsten = (await kiesUitgavenApart(veel, keuzes, nu: nu)).lijsten);
      expect(lijsten[0], isNotEmpty);
      expect(gat, lessThan(_grensMs), reason: 'het scherm stond $gat ms stil; op de tekendraad was dat $opDeTekendraad ms');
    });

    test('de ronde zelf kiest alleen nog via de eigen draad (gelezen uit lib/nieuwe_releases.dart)', () {
      final bron = File('lib/nieuwe_releases.dart').readAsStringSync().replaceAll('\r\n', '\n');
      final begin = bron.indexOf('_zoekAlles(\n    List<EigenArtiest> artiesten, {');
      final ronde = bron.substring(begin, bron.indexOf('static const _bronnenVerwant', begin));
      expect(ronde, isNot(contains('kiesUitgaven(')), reason: 'synchroon kiezen hield de tekendraad tot 0,48 s vast');
      expect(ronde, contains('final r = await kiesUitgavenApart(van, keuzes, nu: nu, alInBezit: alInBezit);'));
      expect(ronde, contains('r.weg.forEach((reden, n) => v.weg[reden] = (v.weg[reden] ?? 0) + n);'));
      expect(ronde, contains('final eigen = await kies(aanbod, [rij(albumSoorten, _ruimPerArtiest), rij(singleSoort, 6), kOudeLijst]);'));
      expect(ronde,
          contains('final verwantGekozen = await kies(verwant, [rij(albumSoorten, _ruimPerArtiest), rij(singleSoort, 6), kOudeLijstVerwant]);'));
      expect(ronde, contains('var oud = eigen[2];'));
      expect(ronde, contains('oud = [...oud, ...omDeBeurt(verwantGekozen[2], (u) => u.lijktOp ?? \'\', aanvullenTot - oud.length)];'));
    });
  });
}
