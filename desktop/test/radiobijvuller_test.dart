/// Het bijvullen zonder model (plan van 08-10-2026, uitlevering 1).
///
/// De grens die hier vastligt: zonder sfeeroordeel vult de radio alleen uit de toppers van de
/// zaadartiest en van zijn `/related` — nooit uit de artiestenradio van Deezer. Gemeten die dag: in
/// de artiestenradio van Niels Destadsbader zitten K3, Kinderen Voor Kinderen en Katastroof; in
/// `/related` niet.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/radiobijvuller.dart';
import 'package:debridmusic/radiokeuze.dart';
import 'package:debridmusic/radiovoorraad.dart';
import 'package:debridmusic/recommend.dart';
import 'package:flutter_test/flutter_test.dart';

class _Speler implements PlayerStore {
  final rij = <RadioItem>[];
  @override
  Future<List<RadioItem>> Function()? radioExtend;
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  @override
  List<RadioItem> get radioQueue => rij;
  @override
  int get radioIndex => 0;
  @override
  bool get playing => false;
  @override
  bool get radioDroog => false;
  @override
  bool get wilVerder => false;
  @override
  Duration duration = Duration.zero;
  @override
  Duration get positieErgens => Duration.zero;
  @override
  Future<void> playRadio(List<RadioItem> items, {int start = 0}) async => rij
    ..clear()
    ..addAll(items);
  @override
  void voegToeAanRadio(List<RadioItem> meer) => rij.addAll(meer);
  // De radio luistert of hij stil komt te staan (groeistroom); hier gebeurt dat niet.
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bron implements Radiobron {
  @override
  Future<String?> begin() async => null;
  @override
  void einde() {}
  @override
  void staak() {}
  @override
  Future<Track?> haal(Radioplek p) => Completer<Track?>().future;
  @override
  Future<bool> vergeet({required String pad, required String artiest, required String titel}) async => true;
}

/// Een nagespeeld Deezer: de zaadartiest, zijn `/related`, en per artiest [perArtiest] toppers.
class _Deezer {
  _Deezer({this.perArtiest = 25});
  final int perArtiest;
  final bronVragen = <(String, bool)>[];
  final toppersVragen = <(int, int)>[];

  static const zaad = (id: 1, naam: 'Niels Destadsbader');
  static const verwant = [
    (id: 108271532, naam: 'Camille'),
    (id: 2, naam: 'Bazart'),
    (id: 3, naam: 'Natalia'),
    (id: 4, naam: 'Regi'),
  ];

  Radiodeezer get als => Radiodeezer(
        bronArtiesten: (a, metVerwant) async {
          bronVragen.add((a, metVerwant));
          if (a == zaad.naam) return (id: zaad.id, naam: zaad.naam, verwant: metVerwant ? verwant : const <Bronartiest>[]);
          final i = a.hashCode & 0xffff;
          return (id: 1000 + i, naam: a, verwant: const <Bronartiest>[]);
        },
        toppers: (id, naam, limit, index) async {
          toppersVragen.add((id, index));
          final n = (perArtiest - index).clamp(0, limit);
          return [
            for (var k = 0; k < n; k++)
              RecTrack(naam, '$naam nummer ${index + k + 1}', null, seconds: 200, rank: 1000 - k, artistId: id)
          ];
        },
      );
}

Track _t(String artiest, String titel) => Track(
    path: '${Directory.systemTemp.path}${Platform.pathSeparator}$artiest - $titel.flac',
    title: titel,
    artist: artiest,
    album: '');

List<Radioplek> _plan(List<RecTrack> recs) => [
      for (final i in spreidArtiesten([for (final r in recs) r.artist]))
        Radioplek(
            artiest: recs[i].artist,
            titel: recs[i].title,
            seconden: recs[i].seconds,
            bron: 'buren',
            deezerArtiest: recs[i].artistId)
    ];

const _vraag = (nood: false, verwacht: 5.0, reserveNodig: 0, reserveKlaar: 0);

void main() {
  late Directory wortel;
  setUp(() {
    wortel = Directory.systemTemp.createTempSync('dm_bijvul_');
    setAppDirForTest(wortel.path);
  });
  tearDown(() {
    try {
      wortel.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<RadioBesturing> radio() async {
    final r = RadioBesturing(speler: _Speler(), bron: _Bron());
    await r.start([Radioplek(artiest: 'Niels Destadsbader', titel: 'Vuur en vlam', eigen: _t('Niels Destadsbader', 'Vuur en vlam'), zaad: true)],
        zaadArtiest: 'Niels Destadsbader');
    return r;
  }

  group('de grens: alleen de buurt die we kunnen vertrouwen', () {
    test('DE KERN: geen artiestenradio, en dus geen K3', () async {
      final r = await radio();
      final d = _Deezer();
      final b = Radiobijvuller(radio: r, deezer: d.als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, toeval: Random(1));
      final n = await b(r.sessie, r.bijvulRonde, _vraag);
      expect(n, greaterThan(0));
      final artiesten = {for (final p in r.plan) artiestSleutel(p.artiest)};
      expect(artiesten, isNot(contains(artiestSleutel('K3'))));
      expect(artiesten.difference({for (final a in ['Niels Destadsbader', 'Camille', 'Bazart', 'Natalia', 'Regi']) artiestSleutel(a)}), isEmpty);
      r.stop();
    });

    test('de bijvuller kent geen weg naar de artiestenradio — ook niet in main.dart', () {
      // Zonder commentaar: daar staat juist uitgelegd waaróm niet.
      final bron = File('lib/radiobijvuller.dart')
          .readAsLinesSync()
          .where((r) => !r.trimLeft().startsWith('//'))
          .join('\n');
      expect(bron, isNot(contains('artistRadio')));
      expect(bron, isNot(contains('/radio')));
      final scherm = File('lib/main.dart').readAsStringSync();
      final blokken = RegExp(r'Radiodeezer\(([\s\S]*?)\n\s*\),').allMatches(scherm).map((m) => m.group(1)!).toList();
      expect(blokken, hasLength(2), reason: 'een radio vanaf een artiest en een radio uit een zin');
      for (final blok in blokken) {
        expect(blok, isNot(contains('artistRadio')));
        expect(blok, isNot(contains('mixRadio')));
      }
    });

    test('Camille gaat op het id uit de buurt, nooit op naam', () async {
      final r = await radio();
      final d = _Deezer();
      final b = Radiobijvuller(radio: r, deezer: d.als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, toeval: Random(1));
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(d.bronVragen, [('Niels Destadsbader', true)], reason: 'één naam opgezocht: de zaadartiest');
      expect(d.toppersVragen.map((v) => v.$1), contains(108271532));
      final camille = r.plan.where((p) => p.artiest == 'Camille');
      expect(camille, isNotEmpty);
      expect(camille.every((p) => p.deezerArtiest == 108271532), isTrue);
      r.stop();
    });

    test('DE VAL: de reserve krijgt alleen de zaadartiest en zijn /related', () async {
      final r = await radio();
      Set<String>? gevraagd;
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (a) {
          gevraagd = a;
          return const [];
        },
      );
      await b.vulReserve(r.sessie, 6);
      expect(gevraagd, {for (final a in ['Niels Destadsbader', 'Camille', 'Bazart', 'Natalia', 'Regi']) artiestSleutel(a)});
      r.stop();
    });
  });

  group('de buren', () {
    test('DE KERN: per artiest hoogstens drie, en een volgende ronde gaat verder waar hij was', () async {
      final r = await radio();
      final d = _Deezer();
      final b = Radiobijvuller(radio: r, deezer: d.als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, toeval: Random(1));
      await b(r.sessie, r.bijvulRonde, _vraag);
      final tel = <String, int>{};
      for (final p in r.plan.where((p) => p.bron == 'buren')) {
        tel[p.artiest] = (tel[p.artiest] ?? 0) + 1;
      }
      expect(tel.values.every((n) => n <= kMaxPerArtiest), isTrue, reason: '$tel');
      final eerste = {for (final p in r.plan) p.titel};
      // De eerste lading telt niet meer mee (niet te vinden): dan mag dezelfde artiest weer, met zijn
      // VOLGENDE nummers — niet opnieuw dezelfde.
      for (final p in r.plan.where((p) => p.bron == 'buren')) {
        p.stand = Haalstand.mislukt;
      }
      final voor = r.plan.length;
      await b(r.sessie, r.bijvulRonde, _vraag);
      final tweede = [for (final p in r.plan.sublist(voor)) p.titel];
      expect(tweede, isNotEmpty);
      expect(tweede.where(eerste.contains), isEmpty, reason: 'geen nummer twee keer');
      r.stop();
    });

    test('wat al in de radio staat telt mee en wordt niet nog eens aangeboden', () async {
      final r = await radio();
      r.voegBij(r.sessie, [Radioplek(artiest: 'Bazart', titel: 'Bazart nummer 1')]);
      // Lang genoeg geleden voorbij: Bazart mag weer (één per vijftig, Saber 21-10-2026), maar niet met
      // hetzelfde nummer.
      r.plan.last.voorbijOp = r.voorbijteller - kArtiestTerug;
      final b = Radiobijvuller(radio: r, deezer: _Deezer().als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, toeval: Random(1));
      await b(r.sessie, r.bijvulRonde, _vraag);
      final bazart = [for (final p in r.plan) if (p.artiest == 'Bazart') p.titel];
      expect(bazart, ['Bazart nummer 1', 'Bazart nummer 2'],
          reason: 'één plek onder het plafond, en die gaat naar een nummer dat er nog niet is');
      r.stop();
    });

    test('eigen nummers uit de buurt pas na de keuring', () async {
      final r = await radio();
      final d = _Deezer(perArtiest: 3);
      final gekeurd = <String>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: d.als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        toeval: Random(1),
        maakPlan: (recs) => [
          for (final p in _plan(recs))
            p.artiest == 'Bazart' ? Radioplek(artiest: p.artiest, titel: p.titel, eigen: _t(p.artiest, p.titel)) : p
        ],
        keurEigen: (p) async {
          gekeurd.add(p.titel);
          return false;
        },
      );
      await b(r.sessie, r.bijvulRonde, _vraag);
      await pumpEventQueue();
      expect(gekeurd, ['Bazart nummer 1'], reason: 'één per artiest per vijftig: dit is het enige aanbod');
      final bazart = [for (final p in r.plan) if (p.artiest == 'Bazart') p.titel];
      expect(bazart, isEmpty, reason: 'afgekeurd: niet in de radio');
      r.stop();
    });

    test('een ingehaalde ronde voegt niets toe', () async {
      final r = await radio();
      final b = Radiobijvuller(radio: r, deezer: _Deezer().als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan);
      final voor = r.plan.length;
      expect(await b(r.sessie, r.bijvulRonde + 1, _vraag), 0);
      expect(r.plan.length, voor);
      r.stop();
    });

    test('DE VAL: als de buurt op is herhaalt hij in dezelfde ronde, en de trap gaat dicht', () async {
      final r = await radio();
      // Ook de zaadartiest klonk lang genoeg geleden: anders is de buurt niet op, alleen even dicht —
      // zie de toets hieronder.
      r.plan.first.voorbijOp = r.voorbijteller - kArtiestTerug;
      final log = <String>[];
      final zaad = _t('Niels Destadsbader', 'Pa');
      r.eigenVanZaad = () => [zaad];
      final d = _Deezer(perArtiest: 0);
      final b = Radiobijvuller(
          radio: r,
          deezer: d.als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          spoor: log.add);
      const krap = (nood: false, verwacht: 1.0, reserveNodig: 0, reserveKlaar: 0);
      expect(await b(r.sessie, r.bijvulRonde, krap), greaterThan(0));
      expect(r.plan.last.artiest, 'Niels Destadsbader',
          reason: 'het vangnet, in dezelfde ronde: een nummer van de zaadartiest (zijn eigen, of een herhaling)');
      expect(log.last, contains('de buurt is nu op'));
      expect(r.bijvulStand, isNotNull);
      // De volgende ronde vraagt Deezer niets meer: de buurt is op, en wordt over een half uur opnieuw bekeken.
      final vragen = d.toppersVragen.length;
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(d.toppersVragen.length, vragen);
      expect(log.last, contains('[herhaal]'));
      expect(log.last, contains('opnieuw bekeken om'));
      r.stop();
    });

    test('DE KERN: een zaadartiest die nog moet wachten is geen lege buurt', () async {
      // Sinds 21-10-2026 komt dezelfde artiest pas na vijftig nummers terug, ook de zaadartiest. Hij heeft
      // dan nog nummers: de trap mag niet dichtgaan omdat de anderen niets meer hebben.
      final r = await radio();
      final log = <String>[];
      final d = _Deezer(perArtiest: 0);
      final b = Radiobijvuller(
          radio: r, deezer: d.als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, spoor: log.add);
      const krap = (nood: false, verwacht: 1.0, reserveNodig: 0, reserveKlaar: 0);
      await b(r.sessie, r.bijvulRonde, krap);
      expect(log.join('\n'), isNot(contains('de buurt is nu op')));
      r.stop();
    });

    test('DE KERN: een vol plafond is wachten, geen lege buurt', () async {
      final r = await radio();
      final log = <String>[];
      final d = _Deezer();
      final b = Radiobijvuller(radio: r, deezer: d.als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, spoor: log.add);
      // Elke bronartiest staat al drie keer in wat er nog komt.
      for (final a in ['Niels Destadsbader', 'Camille', 'Bazart', 'Natalia', 'Regi']) {
        r.voegBij(r.sessie, [for (var i = 0; i < 3; i++) Radioplek(artiest: a, titel: '$a al $i')]);
      }
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(log.last, contains('aan hun plafond'));
      expect(log.last, contains('[buren]'), reason: 'niet "op": zodra er iets voorbij is, kan het weer');
      r.stop();
    });

    test('bijvullen gaat achteraan, niet tussen de startlijst', () async {
      final r = await radio();
      r.voegBij(r.sessie, [Radioplek(artiest: 'Model', titel: 'gekeurd 1'), Radioplek(artiest: 'Model', titel: 'gekeurd 2')]);
      final b = Radiobijvuller(radio: r, deezer: _Deezer().als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, toeval: Random(1));
      await b(r.sessie, r.bijvulRonde, _vraag);
      final i1 = r.plan.indexWhere((p) => p.titel == 'gekeurd 1');
      final i2 = r.plan.indexWhere((p) => p.titel == 'gekeurd 2');
      final eersteBuur = r.plan.indexWhere((p) => p.bron == 'buren');
      expect(eersteBuur, greaterThan(i2));
      expect(i2, greaterThan(i1));
      r.stop();
    });

    test('een /related die niet antwoordde wordt de volgende ronde opnieuw gevraagd', () async {
      final r = await radio();
      var keer = 0;
      final deezer = Radiodeezer(
        bronArtiesten: (a, verwant) async {
          keer++;
          return (id: 1, naam: a, verwant: keer == 1 ? const <Bronartiest>[] : const [(id: 2, naam: 'Bazart')]);
        },
        toppers: (id, naam, limit, index) async => index > 0
            ? const <RecTrack>[]
            : [for (var k = 0; k < 3; k++) RecTrack(naam, '$naam $k', null, artistId: id)],
      );
      final b = Radiobijvuller(radio: r, deezer: deezer, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan);
      expect(await b.bronnen(), hasLength(1));
      expect(await b.bronnen(), hasLength(2));
      expect(keer, 2);
      expect(await b.bronnen(), hasLength(2));
      expect(keer, 2, reason: 'eenmaal compleet: niet meer vragen');
      r.stop();
    });

    test('bij nood herhaalt de bijvuller niet nog eens — dat deed de noodvulling al', () async {
      final r = await radio();
      r.eigenVanZaad = () => [_t('Niels Destadsbader', 'Pa')];
      final b = Radiobijvuller(
          radio: r, deezer: _Deezer(perArtiest: 0).als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan);
      const nood = (nood: true, verwacht: 0.0, reserveNodig: 0, reserveKlaar: 0);
      expect(await b(r.sessie, r.bijvulRonde, nood), 0);
      expect(r.plan.where((p) => p.bron == 'vangnet' || p.herhaling), isEmpty);
      r.stop();
    });

    test('"Herhaalt…" verdwijnt als er niets meer te herhalen valt', () async {
      final r = await radio();
      r.eigenVanZaad = () => [_t('Niels Destadsbader', 'Pa')];
      final b = Radiobijvuller(
          radio: r, deezer: _Deezer(perArtiest: 0).als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan);
      const krap = (nood: false, verwacht: 1.0, reserveNodig: 0, reserveKlaar: 0);
      await b(r.sessie, r.bijvulRonde, krap);
      expect(r.bijvulStand, isNotNull, reason: 'het vangnet kwam erin');
      // Het vangnet staat er nu al: er valt niets meer te herhalen.
      await b(r.sessie, r.bijvulRonde, krap);
      expect(r.bijvulStand, isNull, reason: 'dan zoekt hij, en zegt hij niet dat hij herhaalt');
      r.stop();
    });

    test('een radio uit een zin: de genoemde artiesten zelf, zonder /related', () async {
      final r = await radio();
      final d = _Deezer();
      final b = Radiobijvuller(radio: r, deezer: d.als, ankers: const ['2 Unlimited', 'Culture Beat'], metVerwant: false, maakPlan: _plan);
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(d.bronVragen, [('2 Unlimited', false), ('Culture Beat', false)]);
      expect({for (final p in r.plan.where((p) => p.bron == 'buren')) p.artiest}, {'2 Unlimited', 'Culture Beat'});
      r.stop();
    });
  });

  // Saber, 23-10-2026, over eigen nummers op genre met een sfeercheck van het model: "Doe maar".
  group('de reserve: de familielaag', () {
    test('DE KERN: te weinig van de buurt — eigen nummers van dezelfde familie, maar alleen met een ja van het model',
        () async {
      final r = await radio();
      final gevraagd = <List<String>>[];
      final familie = [
        _t('Enya', 'Orinoco Flow'),
        _t('Clouseau', 'Daar gaat ze'),
        _t('Clouseau', 'Domino'),
        _t('Milk Inc.', 'Walk on Water'),
        _t('Kate Ryan', 'Désenchantée'),
        _t('Bazart', 'Goud'), // een buur: die hoort bij de eerste laag
      ];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => const [],
        familieKandidaten: () async => familie,
        sfeerVoorReserve: (plekken) async {
          gevraagd.add([for (final p in plekken) p.artiest]);
          return [for (final p in plekken) if (p.artiest != 'Enya') p];
        },
        keurEigen: (p) async => p.artiest != 'Kate Ryan',
        toeval: Random(4),
      );
      await b.vulReserve(r.sessie, 4);
      expect(gevraagd, hasLength(1));
      expect(gevraagd.single, isNot(contains('Bazart')), reason: 'de buren zijn de eerste laag');
      expect(gevraagd.single.where((a) => a == 'Clouseau'), hasLength(1), reason: 'één per artiest per vraag');
      final reserve = {for (final p in r.plan.where((p) => p.reserve)) p.artiest};
      expect(reserve, {'Clouseau', 'Milk Inc.'}, reason: 'Enya paste niet, Kate Ryan viel bij de keuring');
      expect(r.plan.where((p) => p.reserve).every((p) => p.stand == Haalstand.klaar), isTrue);
      r.stop();
    });

    test('DE VAL: geen oordeel van het model is nee — dan niets uit deze laag', () async {
      final r = await radio();
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => const [],
        familieKandidaten: () async => [_t('Clouseau', 'Daar gaat ze')],
        sfeerVoorReserve: (_) async => null,
      );
      await b.vulReserve(r.sessie, 4);
      expect(r.plan.where((p) => p.reserve), isEmpty);
      r.stop();
    });

    test('hoogstens één vraag per tien minuten, en wat al gevraagd is komt niet terug', () async {
      final r = await radio();
      var nu = DateTime(2026, 10, 23, 9);
      var vragen = 0;
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => const [],
        familieKandidaten: () async => [for (var i = 0; i < 30; i++) _t('Artiest $i', 'Nummer $i')],
        sfeerVoorReserve: (plekken) async {
          vragen++;
          expect(plekken.length, lessThanOrEqualTo(kFamilieVraag));
          return const [];
        },
        klok: () => nu,
      );
      await b.vulReserve(r.sessie, 4);
      await b.vulReserve(r.sessie, 4);
      expect(vragen, 1, reason: 'het budget is twaalf per uur, voor alles samen');
      nu = nu.add(kFamilieRust + const Duration(seconds: 1));
      await b.vulReserve(r.sessie, 4);
      expect(vragen, 2);
      r.stop();
    });

    test('zonder model is de laag er niet', () {
      final m = File('lib/main.dart').readAsStringSync();
      // Sinds 21-11-2026 met de verzameling erbij (een radio vanuit een verzameling vult eruit).
      expect(m, contains('    familieKandidaten: ai == null\n        ? null\n'
          '        : () async => _familieUit(lib, (await keuring.zaadStijl).familie,'));
      expect(m, contains('sfeerVoorReserve: ai == null ? null : keuring.sfeerJa,'));
      expect(m, contains('if (!nooitOpRadio(t.title) && familieVan(t.genre) == familie) t'));
      // Fout = nee: de familielaag vraagt het model zelf, en een fout of een vol budget geeft null.
      final keuring = m.substring(m.indexOf('Future<List<Radioplek>?> sfeerJa('));
      final lijf = keuring.substring(0, keuring.indexOf('\n  }\n'));
      expect(lijf, contains("log.line('radio-reserve (\$laag): geen sfeervraag — \${mag.waarom}');\n        return null;"));
      expect(lijf, endsWith("niets uit deze laag');\n      return null;\n    }"), reason: 'ook bij een fout');
    });
  });

  group('de reserve', () {
    test('DE KERN: hoogstens wat nodig is, gekeurd, achteraan', () async {
      final r = await radio();
      final eigen = [for (var i = 0; i < 20; i++) _t('Artiest ${i % 10}', 'Eigen $i')];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        keurEigen: (p) async => !p.titel.endsWith('3'),
        toeval: Random(2),
      );
      await b.vulReserve(r.sessie, 4);
      final reserve = r.plan.where((p) => p.reserve).toList();
      expect(reserve, hasLength(4));
      expect(reserve.every((p) => p.stand == Haalstand.klaar && p.eigen != null), isTrue);
      expect(r.plan.skip(r.plan.length - 4).every((p) => p.reserve), isTrue);
      expect(reserve.where((p) => p.titel.endsWith('3')), isEmpty);
      r.stop();
    });

    test('DE VAL: wat de keuring weert komt er niet in — ook niet als er te weinig is', () async {
      final r = await radio();
      // Acht kandidaten, allemaal geprobeerd (hoogstens vier keer wat nodig is), en maar twee mogen.
      final eigen = [for (var i = 0; i < 8; i++) _t('Bazart', 'Eigen $i')];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        keurEigen: (p) async => p.titel == 'Eigen 0' || p.titel == 'Eigen 5',
      );
      await b.vulReserve(r.sessie, 4);
      expect({for (final p in r.plan.where((p) => p.reserve)) p.titel}, {'Eigen 0', 'Eigen 5'});
      r.stop();
    });

    test('DE VAL: de zaadartiest hoogstens één keer in de reserve, de rest twee', () async {
      final r = await radio();
      final eigen = [
        for (var i = 0; i < 10; i++) _t('Niels Destadsbader', 'Niels $i'),
        for (var i = 0; i < 10; i++) _t('Bazart', 'Bazart $i'),
      ];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        toeval: Random(3),
      );
      // Het zaad zelf speelt nog: dan geen Niels in de reserve.
      await b.vulReserve(r.sessie, 6);
      var reserve = r.plan.where((p) => p.reserve).toList();
      expect(reserve.where((p) => p.artiest == 'Niels Destadsbader'), isEmpty);
      expect(reserve.where((p) => p.artiest == 'Bazart'), hasLength(2));
      // Lang geleden voorbij: dan één.
      r.plan.first.voorbijOp = -100;
      await b.vulReserve(r.sessie, 6);
      reserve = r.plan.where((p) => p.reserve).toList();
      expect(reserve.where((p) => p.artiest == 'Niels Destadsbader'), hasLength(1));
      expect(reserve, hasLength(3), reason: 'meer dan één Niels en twee Bazart is er niet');
      r.stop();
    });

    test('wat al in de radio staat komt er niet nog eens bij', () async {
      final r = await radio();
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        reserveKandidaten: (_) => [_t('Niels Destadsbader', 'Vuur en vlam')],
      );
      await b.vulReserve(r.sessie, 6);
      expect(r.plan.where((p) => p.reserve), isEmpty);
      r.stop();
    });
  });

  // Saber, 13-12-2026, over zijn kerstradio: "ik had kerst gevraagd en begon met 2 liedjes die totaal niets te maken
  // hadden". Een zin noemt artiesten, geen nummers: bij "kerstmuziek" ook Kylie Minogue en Kelly Clarkson, om hun
  // kerstplaat. De reserve nam van elk een eigen nummer ("In Your Eyes", "Behind These Hazel Eyes"), en bij de start is
  // de rij leeg — dus die klonken eerst. Een zin heeft geen zaadnummer, geen familie en meestal geen jaren: de keuring
  // had niets om nee op te zeggen. Dezelfde ochtend gemeten: het model gooit precies die twee eruit, en laat elk
  // kerstnummer staan — ook "Santa Baby" en "Underneath the Tree" van dezelfde artiesten.
  group('de reserve van een radio uit een zin', () {
    const kerst = {'Santa Baby', 'Underneath the Tree', 'All I Want for Christmas Is You'};
    final eigen = [
      _t('Kylie Minogue', 'In Your Eyes'),
      _t('Kylie Minogue', 'Santa Baby'),
      _t('Kelly Clarkson', 'Behind These Hazel Eyes'),
      _t('Kelly Clarkson', 'Underneath the Tree'),
      _t('Mariah Carey', 'We Belong Together'),
      _t('Mariah Carey', 'All I Want for Christmas Is You'),
    ];
    const ankers = ['Kylie Minogue', 'Kelly Clarkson', 'Mariah Carey'];

    test('DE KERN: de eigen nummers van de genoemde artiesten eerst langs het model — alleen wat past komt erin',
        () async {
      final r = await radio();
      final gevraagd = <List<String>>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: ankers,
        metVerwant: false,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        sfeerVoorReserve: (plekken) async {
          gevraagd.add([for (final p in plekken) p.titel]);
          return [for (final p in plekken) if (kerst.contains(p.titel)) p];
        },
        ankersOpSfeer: true,
        toeval: Random(1),
      );
      await b.vulReserve(r.sessie, 2);
      expect(gevraagd, hasLength(1), reason: 'één vraag');
      expect(gevraagd.single.toSet(), {for (final t in eigen) t.title},
          reason: 'alle nummers van de ankers in die ene vraag, niet één per artiest: anders vindt hij Santa Baby '
              'nooit');
      final reserve = [for (final p in r.plan.where((p) => p.reserve)) p.titel];
      expect(reserve, hasLength(2));
      expect(reserve.every(kerst.contains), isTrue, reason: 'geen In Your Eyes, geen Behind These Hazel Eyes');
      expect(b.sfeerGoedgekeurd(eigen[1].path), isTrue);
      expect(b.sfeerGoedgekeurd(eigen[0].path), isFalse, reason: 'het vangnet neemt alleen wat het model goedkeurde');
      r.stop();
    });

    test('DE VAL: geen oordeel van het model is nee — dan niets van de ankers, en niets gekeurd', () async {
      final r = await radio();
      var gekeurd = 0;
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: ankers,
        metVerwant: false,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        sfeerVoorReserve: (_) async => null,
        keurEigen: (p) async {
          gekeurd++;
          return true;
        },
        ankersOpSfeer: true,
      );
      await b.vulReserve(r.sessie, 2);
      expect(r.plan.where((p) => p.reserve), isEmpty);
      expect(gekeurd, 0);
      expect(b.sfeerGoedgekeurd(eigen[1].path), isFalse);
      r.stop();
    });

    test('wat het model goedkeurde en nog niet nodig was, wacht: de volgende keer zonder nieuwe vraag', () async {
      final r = await radio();
      var vragen = 0;
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: ankers,
        metVerwant: false,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        sfeerVoorReserve: (plekken) async {
          vragen++;
          return [for (final p in plekken) if (kerst.contains(p.titel)) p];
        },
        ankersOpSfeer: true,
        toeval: Random(5),
      );
      await b.vulReserve(r.sessie, 2);
      expect(r.plan.where((p) => p.reserve), hasLength(2));
      // De reserve speelde: de artiesten zijn weer vrij, en er is er één nodig.
      for (final p in r.plan.where((p) => p.reserve)) {
        p.voorbijOp = -100;
      }
      await b.vulReserve(r.sessie, 1);
      expect(vragen, 1, reason: 'het derde kerstnummer lag al klaar');
      expect({for (final p in r.plan.where((p) => p.reserve)) p.titel}, kerst);
      r.stop();
    });

    test('de keuring blijft gelden, ook na een ja van het model', () async {
      final r = await radio();
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: ankers,
        metVerwant: false,
        maakPlan: _plan,
        reserveKandidaten: (_) => eigen,
        sfeerVoorReserve: (plekken) async => [for (final p in plekken) if (kerst.contains(p.titel)) p],
        keurEigen: (p) async => p.titel != 'Santa Baby',
        ankersOpSfeer: true,
      );
      await b.vulReserve(r.sessie, 3);
      expect({for (final p in r.plan.where((p) => p.reserve)) p.titel},
          {'Underneath the Tree', 'All I Want for Christmas Is You'});
      r.stop();
    });

    test('hoogstens één nieuwe vraag per tien minuten', () async {
      final r = await radio();
      var nu = DateTime(2026, 12, 13, 9);
      var vragen = 0;
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: ankers,
        metVerwant: false,
        maakPlan: _plan,
        reserveKandidaten: (_) => [for (var i = 0; i < 30; i++) _t('Artiest $i', 'Nummer $i')],
        sfeerVoorReserve: (plekken) async {
          vragen++;
          expect(plekken.length, lessThanOrEqualTo(kFamilieVraag));
          return const [];
        },
        ankersOpSfeer: true,
        klok: () => nu,
      );
      await b.vulReserve(r.sessie, 2);
      await b.vulReserve(r.sessie, 2);
      expect(vragen, 1, reason: 'het model zei overal nee: niet meteen opnieuw vragen');
      nu = nu.add(kFamilieRust + const Duration(seconds: 1));
      await b.vulReserve(r.sessie, 2);
      expect(vragen, 2, reason: 'na tien minuten de rest');
      r.stop();
    });

    test('aangesloten: de zin-radio vraagt het model, en zijn vangnet neemt alleen wat het goedkeurde', () {
      final m = File('lib/main.dart').readAsStringSync();
      final zin = m.substring(m.indexOf('    log.line(\'radio uit een zin "\${o.naam}": genre'), m.indexOf('    final sessie = gestart;'));
      expect(
          zin,
          contains("      sfeerVoorReserve: ai == null ? null : (plekken) => keuring.sfeerJa(plekken, laag: 'zin'),"
              '\n      ankersOpSfeer: true,\n'));
      expect(zin, contains('if (!nooitOpRadio(t.title) &&\n'
          '                      genoemd.contains(artiestSleutel(t.artist)) &&\n'
          '                      (ai == null || bijvuller.sfeerGoedgekeurd(t.path)))\n'));
    });
  });

  group('Deezer zelf', () {
    test('een topper draagt het id van zijn artiest mee', () async {
      final rec = RecommendService(haal: (url) async {
        if (url.contains('/artist/108271532/top')) {
          return {
            'data': [
              {
                'title': 'Vuurwerk',
                'duration': 190,
                'rank': 500000,
                'artist': {'id': 108271532, 'name': 'Camille'},
                'album': {'id': 9, 'title': 'Vuurwerk'},
              }
            ]
          };
        }
        return null;
      });
      final t = await rec.toppers(108271532, 'Camille', limit: 25);
      expect(t.single.artistId, 108271532);
    });

    test('bronArtiesten: de artiest en zijn /related met ids', () async {
      final rec = RecommendService(haal: (url) async {
        if (url.contains('/search/artist')) {
          return {
            'data': [
              {'id': 1, 'name': 'Niels Destadsbader', 'nb_fan': 10}
            ]
          };
        }
        if (url.contains('/artist/1/related')) {
          return {
            'data': [
              {'id': 108271532, 'name': 'Camille'},
              {'id': 2, 'name': 'Bazart'},
              {'name': 'zonder id'},
            ]
          };
        }
        return null;
      });
      final b = await rec.bronArtiesten('Niels Destadsbader');
      expect(b?.id, 1);
      expect(b?.verwant, [(id: 108271532, naam: 'Camille'), (id: 2, naam: 'Bazart')]);
      final zonder = await rec.bronArtiesten('Niels Destadsbader', metVerwant: false);
      expect(zonder?.verwant, isEmpty);
    });
  });

  // 22-10-2026: een radio vanaf "Petra — Ik Leef Voor Jou" kreeg op naam de christelijke rockband Petra (42.556
  // fans) in plaats van de Vlaamse schlagerzangeres (51 fans). Het nummer zegt wie het is.
  group('naamgenoten', () {
    Map<String, dynamic> nummer(int artiestId, String artiest, String titel) => {
          'title': titel,
          'artist': {'id': artiestId, 'name': artiest},
        };

    test('DE KERN: de artiest bij wie het zaadnummer staat, ook met minder fans', () {
      final treffers = [
        nummer(303599251, 'Petra', 'Ik Leef Voor Jou'),
        nummer(15039, 'Petra', 'Filthy Lucre'),
        nummer(303599251, 'Petra', 'Ik leef voor jou (Live)'),
        nummer(77, 'Petra & De Vrienden', 'Ik Leef Voor Jou'),
      ];
      expect(artiestUitNummers(treffers, 'Petra', 'Ik Leef Voor Jou'), 303599251);
      expect(artiestUitNummers(treffers, 'Petra', 'Vlaanderen Mijn Land'), isNull,
          reason: 'staat het nummer bij niemand met die naam, dan weet de titel het ook niet');
      expect(artiestUitNummers([nummer(9, 'Clouseau', 'Ik Leef Voor Jou')], 'Petra', 'Ik Leef Voor Jou'), isNull,
          reason: 'een andere artiest met dezelfde titel is geen Petra');
    });

    test('vastgezet: de startlijst en de buurt gaan naar die artiest, niet naar de naamgenoot', () async {
      final gevraagd = <String>[];
      final rec = RecommendService(
          adem: Duration.zero,
          haal: (url) async {
            gevraagd.add(url);
            if (url.contains('/search/artist')) {
              return {
                'data': [
                  {'id': 15039, 'name': 'Petra', 'nb_fan': 42556},
                  {'id': 303599251, 'name': 'Petra', 'nb_fan': 51},
                ]
              };
            }
            if (url.contains('/search?')) {
              return {
                'data': [nummer(303599251, 'Petra', 'Ik Leef Voor Jou')]
              };
            }
            return {'data': []};
          });
      expect((await rec.bronArtiesten('Petra', metVerwant: false))?.id, 15039, reason: 'zo ging het: op fans');
      final id = await rec.artiestVanNummer('Petra', 'Ik Leef Voor Jou');
      expect(id, 303599251);
      rec.zetArtiest('Petra', id!);
      expect((await rec.bronArtiesten('Petra'))?.id, 303599251);
      await rec.mixRadio('Petra');
      expect(gevraagd.where((u) => u.contains('/artist/15039/')), isEmpty);
      expect(gevraagd.where((u) => u.contains('/artist/303599251/radio')), hasLength(1));
    });

    test('aangesloten: de start zet de artiest van het zaadnummer vast, en afstemmen neemt die over', () {
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      final start = main.indexOf('final id = await rec.artiestVanNummer(artist, zaadTitel)');
      final mix = main.indexOf('    recs = await rec.mixRadio(buurArtiest, smaak: smaak);');
      expect(start, greaterThan(0));
      expect(start < mix, isTrue, reason: 'vóór de startlijst');
      expect(main.contains('        rec.zetArtiest(artist, id);\n        keuring.deezerArtiest = id;'), isTrue);
      expect(main.contains('  if (keuring?.deezerArtiest case final id?) rec.zetArtiest(artist, id);'), isTrue);
    });
  });

  // Uitlevering 2: met een sleutel zoekt hij verder met het model, binnen het budget (`modelbudget.dart`).
  group('het model', () {
    const krap = (nood: false, verwacht: 1.0, reserveNodig: 0, reserveKlaar: 0);
    final vragen = <({List<String> alGekozen, bool dieper})>[];
    setUp(vragen.clear);
    Radiomodel model({bool mag = true, List<Radioplek> Function()? geeft, Object? fout}) => Radiomodel(
          mag: () => mag ? (mag: true, waarom: null) : (mag: false, waarom: '3 per uur (volgende om 10:42)'),
          lijst: ({required alGekozen, required dieper}) async {
            vragen.add((alGekozen: alGekozen, dieper: dieper));
            if (fout != null) throw fout;
            return geeft?.call() ??
                [
                  Radioplek(artiest: 'Pommelien Thijs', titel: 'Lisa ${vragen.length}', bron: 'model'),
                  Radioplek(artiest: 'Metejoor', titel: '1 Op Een Miljoen ${vragen.length}', bron: 'model'),
                ];
          },
        );

    Future<RadioBesturing> opRadio() async {
      final r = await radio();
      // De zaadartiest klonk lang genoeg geleden: anders is de buurt niet op, alleen even dicht.
      r.plan.first.voorbijOp = r.voorbijteller - kArtiestTerug;
      return r;
    }

    test('DE KERN: de buurt is op → een vervolglijst van het model; vanaf de tweede "dieper"', () async {
      final r = await opRadio();
      final log = <String>[];
      final b = Radiobijvuller(
          radio: r,
          deezer: _Deezer(perArtiest: 0).als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          model: model(),
          spoor: log.add);
      expect(await b(r.sessie, r.bijvulRonde, krap), greaterThan(0));
      expect([for (final p in r.plan) if (p.bron == 'model') p.artiest], ['Pommelien Thijs', 'Metejoor']);
      expect(log.last, contains('[model]'));
      expect(log.last, contains('model: 2 gevonden → 2 te halen'));
      expect(vragen.single.dieper, isFalse);
      expect(vragen.single.alGekozen.last, 'Niels Destadsbader - Vuur en vlam', reason: 'recentste eerst');
      await b(r.sessie, r.bijvulRonde, krap);
      expect(vragen.last.dieper, isTrue);
      expect(vragen.last.alGekozen.first, startsWith('Metejoor - 1 Op Een Miljoen'),
          reason: 'wat het model net gaf, staat er nu bij');
      r.stop();
    });

    test('DE GRENS: geeft de buurt nog iets nieuws, dan wordt het model niet gevraagd', () async {
      final r = await radio();
      final b = Radiobijvuller(
          radio: r, deezer: _Deezer().als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan, model: model());
      expect(await b(r.sessie, r.bijvulRonde, _vraag), greaterThan(0));
      expect(vragen, isEmpty, reason: 'elke vraag kost geld');
      r.stop();
    });

    test('het budget zegt nee: geen vraag, wel herhalen — en het logboek zegt waarom', () async {
      final r = await opRadio();
      r.eigenVanZaad = () => [_t('Niels Destadsbader', 'Pa')];
      final log = <String>[];
      final b = Radiobijvuller(
          radio: r,
          deezer: _Deezer(perArtiest: 0).als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          model: model(mag: false),
          spoor: log.add);
      expect(await b(r.sessie, r.bijvulRonde, krap), greaterThan(0), reason: 'het vangnet, zoals zonder model');
      expect(vragen, isEmpty);
      expect(log.last, contains('model overgeslagen — 3 per uur (volgende om 10:42)'));
      expect(log.last, isNot(contains('[model]')));
      r.stop();
    });

    test('DE VAL: een fout van het model is geen stilte — dan herhaalt hij zoals zonder model', () async {
      final r = await opRadio();
      r.eigenVanZaad = () => [_t('Niels Destadsbader', 'Pa')];
      final log = <String>[];
      final b = Radiobijvuller(
          radio: r,
          deezer: _Deezer(perArtiest: 0).als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          model: model(fout: Exception('429')),
          spoor: log.add);
      expect(await b(r.sessie, r.bijvulRonde, krap), greaterThan(0));
      expect(log.last, contains('het model gaf niets'));
      r.stop();
    });

    test('DE VAL: een radio die intussen stopte krijgt niets meer van een laat antwoord', () async {
      final r = await opRadio();
      final b = Radiobijvuller(
          radio: r,
          deezer: _Deezer(perArtiest: 0).als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          model: model(geeft: () {
            r.stop();
            return [Radioplek(artiest: 'Pommelien Thijs', titel: 'Lisa', bron: 'model')];
          }));
      expect(await b(r.sessie, r.bijvulRonde, krap), 0);
      expect(r.plan.where((p) => p.bron == 'model'), isEmpty);
    });

    test('de buurt op sfeer: per ronde één vraag, met precies wat die ronde voorstelt', () async {
      final r = await radio();
      final gevraagd = <List<String>>[];
      final planBijVraag = <int>[];
      late final RadioBesturing rr;
      final b = Radiobijvuller(
          radio: r,
          deezer: _Deezer().als,
          ankers: const ['Niels Destadsbader'],
          metVerwant: true,
          maakPlan: _plan,
          vraagSfeer: (pl) {
            planBijVraag.add(rr.plan.length);
            gevraagd.add([for (final p in pl) '${p.artiest} — ${p.titel}']);
          });
      rr = r;
      final voor = r.plan.length;
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(gevraagd, hasLength(1));
      expect(gevraagd.single, [for (final p in r.plan.sublist(voor)) '${p.artiest} — ${p.titel}'],
          reason: 'precies de nieuwe plekken');
      expect(planBijVraag, [voor], reason: 'gevraagd vóór ze in het plan kwamen, zodat de keuring erop wacht');
      r.stop();
    });
  });

  // Saber, 22-10-2026: "radio blijft ontdekken". Elke ronde ook nummers van wie verwant is aan een
  // artiest die net speelde — streng op sfeer, en het model pas als ook dat niets nieuws gaf.
  group('verwanten onderweg', () {
    const krap = (nood: false, verwacht: 1.0, reserveNodig: 0, reserveKlaar: 0);

    test('DE KERN: elke ronde de verwanten; eerst vanaf het zaad, dan vanaf wat net speelde, nooit twee keer hetzelfde', () async {
      final r = await radio();
      final gevraagd = <String>[];
      final sfeer = <String>[];
      final log = <String>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        verwantVan: (a, t) async {
          gevraagd.add('$a — $t');
          return [
            Radioplek(artiest: 'X-Session', titel: 'On and On ${gevraagd.length}', bron: 'verwant'),
            Radioplek(artiest: 'T-Spoon', titel: 'Mercedes Benz ${gevraagd.length}', bron: 'verwant'),
          ];
        },
        vraagSfeer: (plekken) => sfeer.addAll([for (final p in plekken) if (p.bron == 'verwant') p.artiest]),
        spoor: log.add,
        toeval: Random(1),
      );
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(gevraagd, ['Niels Destadsbader — Vuur en vlam'], reason: 'nog niets gehoord: het zaad');
      expect([for (final p in r.plan) if (p.bron == 'verwant') p.artiest], ['X-Session', 'T-Spoon']);
      expect(sfeer, ['X-Session', 'T-Spoon'], reason: 'streng op sfeer, zoals de buurt');
      expect(log.last, contains('verwant vanaf "Niels Destadsbader — Vuur en vlam": 2 gevonden → 2 te halen'));
      // Nu speelde X-Session echt: de volgende ronde vertrekt daarvan.
      r.plan.firstWhere((p) => p.artiest == 'X-Session').gehoord = true;
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(gevraagd.last, 'X-Session — On and On 1');
      await b(r.sessie, r.bijvulRonde, _vraag);
      expect(gevraagd.length, 2, reason: 'niets nieuws gehoord: geen vraag');
      expect(log.last, contains('verwant: niets nieuws gehoord om van te vertrekken'));
      r.stop();
    });

    test('gaven de verwanten iets nieuws, dan wordt het model niet gevraagd; gaven ze niets, dan wel', () async {
      final r = await radio();
      r.plan.first.voorbijOp = r.voorbijteller - kArtiestTerug;
      var modelVragen = 0;
      final model = Radiomodel(
        mag: () => (mag: true, waarom: null),
        lijst: ({required alGekozen, required dieper}) async {
          modelVragen++;
          return [Radioplek(artiest: 'Pommelien Thijs', titel: 'Lisa', bron: 'model')];
        },
      );
      var geeft = true;
      final log = <String>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer(perArtiest: 0).als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        model: model,
        verwantVan: (a, t) async => geeft ? [Radioplek(artiest: 'Bazart', titel: 'Goud', bron: 'verwant')] : const [],
        spoor: log.add,
      );
      await b(r.sessie, r.bijvulRonde, krap);
      expect(modelVragen, 0, reason: 'elke modelvraag kost geld');
      expect(log.last, contains('[verwant]'));
      geeft = false;
      r.plan.firstWhere((p) => p.artiest == 'Bazart').gehoord = true;
      await b(r.sessie, r.bijvulRonde, krap);
      expect(modelVragen, 1);
      r.stop();
    });

    test('een fout bij de verwanten is geen stilte: de rest van de ronde gaat door', () async {
      final r = await radio();
      final log = <String>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        verwantVan: (a, t) async => throw Exception('geen net'),
        spoor: log.add,
        toeval: Random(1),
      );
      expect(await b(r.sessie, r.bijvulRonde, _vraag), greaterThan(0), reason: 'de buurt vulde gewoon');
      expect(log.last, contains('verwant gaf niets'));
      expect(kVerwantPerRonde, 8);
      r.stop();
    });
  });

  // Saber, 23-10-2026, op de vraag wat "Past" moet doen: "Meteen meer in die richting" — 3 tot 5 nummers van verwante
  // artiesten die bij de sfeer passen, vooraan; dezelfde artiest pas na 50.
  group('Past: meteen meer in die richting', () {
    test('DE KERN: de verwanten van dat nummer, andere artiesten, één per artiest, hoogstens vijf, op sfeer', () async {
      final r = await radio();
      final gevraagd = <String>[];
      final sfeer = <String>[];
      final log = <String>[];
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        verwantVan: (a, t) async {
          gevraagd.add('$a — $t');
          return [
            Radioplek(artiest: 'Bazart', titel: 'Nog een', bron: 'verwant'),
            Radioplek(artiest: 'X-Session', titel: 'On and On', bron: 'verwant'),
            Radioplek(artiest: 'X-Session', titel: 'Revolution', bron: 'verwant'),
            Radioplek(artiest: 'T-Spoon', titel: 'Mercedes Benz', bron: 'verwant'),
            Radioplek(artiest: 'Regi', titel: 'Kom wat dichterbij', bron: 'verwant'),
            Radioplek(artiest: 'Natalia', titel: 'Gone to Stay', bron: 'verwant'),
            Radioplek(artiest: 'Camille', titel: 'Vleugels', bron: 'verwant'),
            Radioplek(artiest: 'Clouseau', titel: 'Daar gaat ze', bron: 'verwant'),
          ];
        },
        vraagSfeer: (plekken) => sfeer.addAll([for (final p in plekken) p.artiest]),
        spoor: log.add,
        toeval: Random(1),
      );
      final n = await b.groenRonde(r.sessie, 'Bazart', 'Goud');
      expect(gevraagd, ['Bazart — Goud'], reason: 'vanaf het nummer dat je goed vond');
      final erbij = [for (final p in r.plan) if (p.bron == 'verwant') p.artiest];
      expect(erbij, ['X-Session', 'T-Spoon', 'Regi', 'Natalia', 'Camille'],
          reason: 'niet Bazart zelf, één X-Session, en na vijf houdt het op');
      expect(n, kGroenPerRonde);
      expect(sfeer, erbij, reason: 'streng op sfeer, zoals elke verwant-ronde');
      expect(log.last, allOf(contains('radio-past "Bazart — Goud"'), contains('vooraan')));
      // Dit nummer is daarna geen vertrekpunt meer voor een gewone verwant-ronde.
      r.plan.firstWhere((p) => p.zaad).gehoord = false;
      expect(b.verwantZaad()?.titel, isNot('Goud'));
      r.stop();
    });

    test('vooraan: om en om met wat nog moet komen, niet achter de hele rij', () async {
      final r = await radio();
      r.voegBij(r.sessie, [
        for (var i = 0; i < 6; i++) Radioplek(artiest: 'Buur $i', titel: 'Nummer $i', bron: 'deezer'),
      ], achteraan: true);
      final b = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        verwantVan: (a, t) async => [Radioplek(artiest: 'X-Session', titel: 'On and On', bron: 'verwant')],
        toeval: Random(1),
      );
      await b.groenRonde(r.sessie, 'Bazart', 'Goud');
      final i = r.plan.indexWhere((p) => p.artiest == 'X-Session');
      final laatsteBuur = r.plan.lastIndexWhere((p) => p.artiest.startsWith('Buur'));
      expect(i, lessThan(laatsteBuur));
      r.stop();
    });

    test('zonder die trap gebeurt er niets, en een oude radio krijgt niets', () async {
      final r = await radio();
      final zonder = Radiobijvuller(
          radio: r, deezer: _Deezer().als, ankers: const ['Niels Destadsbader'], metVerwant: true, maakPlan: _plan);
      expect(await zonder.groenRonde(r.sessie, 'Bazart', 'Goud'), 0);
      final met = Radiobijvuller(
        radio: r,
        deezer: _Deezer().als,
        ankers: const ['Niels Destadsbader'],
        metVerwant: true,
        maakPlan: _plan,
        verwantVan: (a, t) async => [Radioplek(artiest: 'X-Session', titel: 'On and On', bron: 'verwant')],
      );
      expect(await met.groenRonde(r.sessie - 1, 'Bazart', 'Goud'), 0, reason: 'een tik op een radio die al voorbij is');
      r.stop();
    });

    test('het scherm zegt alleen "zoekt meer" als er een ronde begon', () async {
      final zonder = RadioBesturing(speler: _Speler(), bron: _Bron());
      await zonder.start([Radioplek(artiest: 'Niels Destadsbader', titel: 'Vuur en vlam', eigen: _t('Niels Destadsbader', 'Vuur en vlam'), zaad: true)]);
      expect(zonder.meerZoals(_t('Bazart', 'Goud')), isFalse, reason: 'geen ronde aangesloten');
      zonder.stop();

      final rondes = <String>[];
      final met = RadioBesturing(speler: _Speler(), bron: _Bron());
      await met.start([Radioplek(artiest: 'Niels Destadsbader', titel: 'Vuur en vlam', eigen: _t('Niels Destadsbader', 'Vuur en vlam'), zaad: true)],
          groen: (s, a, t) async {
        rondes.add('$s|$a|$t');
        return 1;
      });
      expect(met.meerZoals(_t('Bazart', 'Goud')), isTrue);
      expect(rondes, ['${met.sessie}|Bazart|Goud']);
      met.stop();
      expect(met.meerZoals(_t('Bazart', 'Goud')), isFalse, reason: 'een gestopte radio zoekt niets meer');

      final m = File('lib/main.dart').readAsStringSync();
      expect(RegExp(r'groen: bijvuller\.groenRonde').allMatches(m).length, 2,
          reason: 'de gewone radio en de radio uit een zin');
      expect(m, contains('return radio.meerZoals(t)'));
    });
  });
}
