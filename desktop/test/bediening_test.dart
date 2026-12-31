/// Opdrachten uitvoeren (bediening.dart): pauze, volume, zones, spelen en lijsten, in een nagebootst huis.
///
/// Saber, 16-12-2026: noem je geen zone, dan daar waar nu muziek speelt; speelt er op meer plaatsen iets, dan vragen;
/// niets wissen; en wat je niet hebt, haalt de app.
library;

import 'dart:io';

import 'package:debridmusic/bediening.dart';
import 'package:debridmusic/catalog.dart' show CatalogTrackHit;
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/opdracht.dart';
import 'package:debridmusic/player.dart' show RepeatMode, Rijbediening, Speelbron;
import 'package:debridmusic/vaste_opdracht.dart';
import 'package:debridmusic/verbeter_naam.dart';
import 'package:flutter_test/flutter_test.dart';

Track _t(String artiest, String titel, {String album = 'Plaat', String? genre, int? jaar, String? verz}) => Track(
    path: '/m/$artiest/$titel.flac', title: titel, artist: artiest, album: album,
    genre: genre, year: jaar, verzameling: verz);

class _Speler implements Speelbron, Rijbediening {
  _Speler(this.naam, this.log);
  final String naam;
  final List<String> log;
  void _zet(String s) => log.add('$naam: $s');

  @override
  Track? current;
  @override
  bool playing = false;
  @override
  bool get speeltErgens => playing;
  @override
  bool hasNext = true;
  @override
  bool hasPrev = true;
  @override
  Track? volgendNummer;
  @override
  Duration position = const Duration(seconds: 1);
  @override
  double volume = 50;
  @override
  String? speelFout;

  @override
  void speelAf() => _zet('speel');
  @override
  void pauzeer() => _zet('pauze');
  @override
  Future<void> next() async => _zet('volgende');
  @override
  Future<void> prev() async => _zet('vorige');
  @override
  void seek(Duration d) {
    position = d;
    _zet('naar ${d.inSeconds}');
  }

  @override
  void setVolume(double v) => _zet('volume ${v.round()}');
  @override
  void zetShuffle(bool aan) => _zet('shuffle $aan');
  @override
  void zetHerhaal(RepeatMode m) => _zet('herhaal ${m.name}');
  @override
  Future<void> playQueue(List<Track> queue, int index, {Object? cover}) async =>
      _zet('rij ${[for (final t in queue) t.title].join(',')}');
  @override
  Future<void> shuffleAll(List<Track> tracks) async => _zet('schud ${([for (final t in tracks) t.title]..sort()).join(',')}');
  @override
  void speelHierna(List<Track> nummers) => _zet('hierna ${[for (final t in nummers) t.title].join(',')}');
  @override
  void zetAchteraan(List<Track> nummers) => _zet('achteraan ${[for (final t in nummers) t.title].join(',')}');
  @override
  Future<void> speelNuMetRest(Track t) async => _zet('nu ${t.title}');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sabers huis, gezien vanaf zijn gsm.
class _Huis {
  final log = <String>[];
  final zones = <ZoneStaat>[];
  final spelers = <String, _Speler>{};
  String gekozen = 'dev:gsm';
  String? weigert;
  bool volumeVast = false, buiten = false;
  ({List<Track> nu, String waarom}) Function(String zone, List<Track> nummers)? speelbaar;

  _Speler speler(String id) => spelers.putIfAbsent(id, () => _Speler(id.split(':').last, log));

  void zone(String id, String naam, ZoneSoort soort,
      {bool speelt = false, bool online = true, int volume = 40, List<ZoneLid> leden = const [], bool kan = true}) {
    zones.add(ZoneStaat(
        id: id,
        naam: naam,
        soort: soort,
        online: online,
        playing: speelt,
        trackId: speelt ? 'x' : '',
        volume: volume,
        leden: leden,
        groep: [for (final l in leden) l.id],
        kanGroeperen: kan));
    speler(id)
      ..current = speelt ? _t('Queen', 'Innuendo', album: 'Innuendo') : null
      ..volgendNummer = speelt ? _t('Queen', 'Headlong') : null
      ..playing = speelt
      ..volume = volume.toDouble();
  }

  late final lijsten = [
    EigenLijst('Favorieten', ook: const ['favorites', 'liked songs'], speel: ({required schud}) async {
      log.add('favorieten');
      return null;
    }, zetIn: (l) async => null),
    EigenLijst('AI-mix', speel: ({required schud}) async {
      log.add('ai in $gekozen');
      return null;
    }, zetIn: (l) async => null),
    for (final n in ['Feest', 'Zomer 2025', 'Zomer 2026', 'Kerstmuziek'])
      EigenLijst(n, speel: ({required schud}) async {
        log.add('lijst $n${schud ? ' schud' : ''} in $gekozen');
        return null;
      }, zetIn: (l) async {
        log.add('in $n: ${[for (final t in l) t.title].join(',')}');
        return null;
      })
  ];

  final nummers = [
    _t('Wes', 'Alane'),
    _t('Wes', 'Alane (Todd Terry Mix)'),
    _t('Faithless', 'Insomnia'),
    _t('Queen', 'Innuendo', album: 'Innuendo'),
    _t('Queen', 'Headlong', album: 'Innuendo'),
    _t('Beyoncé', 'Halo'),
    _t('Depeche Mode', 'Halo'),
  ];

  late List<Album> platen = [Album('Innuendo', 'Queen', [for (final t in nummers) if (t.album == 'Innuendo') t])];

  late final bediening = Bediening(BedieningDiensten(
    buiten: buiten,
    speelbaar: (z, l) => speelbaar?.call(z, l) ?? (nu: l, waarom: ''),
    zones: () => zones,
    hier: () => 'dev:gsm',
    gekozen: () => gekozen,
    kies: (z) {
      gekozen = z;
      log.add('kies $z');
    },
    uitgang: (z) => Uitgang(speler(z ?? 'dev:gsm'),
        volumeBekend: z == null || (zones.firstWhere((x) => x.id == z).volume >= 0), volumeVast: volumeVast),
    rij: () => speler(gekozen),
    stuur: (z, o) async {
      log.add('stuur $z $o');
      return weigert;
    },
    verplaats: (van, naar) async {
      log.add('verplaats $van → $naar');
      return weigert;
    },
    hart: (t) async {
      log.add('hart ${t.title}');
      return '${t.title} staat bij je favorieten.';
    },
    nummers: () => nummers,
    albums: () => platen,
    lijsten: () => lijsten,
    maakLijst: (naam, l) async {
      log.add('maak $naam: ${[for (final t in l) t.title].join(',')}');
      return null;
    },
    wacht: Duration.zero,
    bedoeld: (i) async {
      gevraagd++;
      return bedoeld;
    },
  ));

  Vermoeden bedoeld = const Vermoeden();
  int gevraagd = 0;

  Future<String> zeg(String zin) async {
    final a = bediening.probeer(zin);
    if (a == null) return 'naar het model';
    final b = await a;
    return [b.tekst, for (final k in b.keuzes) '[${k.naam}]'].join(' ');
  }
}

_Huis _huis({Set<String> speelt = const {}}) => _Huis()
  ..zone('dev:gsm', 'Saber ultra 26', ZoneSoort.gsm, speelt: speelt.contains('gsm'))
  ..zone('dev:pc', 'Pc', ZoneSoort.pc, speelt: speelt.contains('pc'))
  ..zone('dev:mac', 'macbookprosaber.local', ZoneSoort.mac, speelt: speelt.contains('mac'))
  ..zone('dev:tv', 'Tv in woonkamer', ZoneSoort.tv, speelt: speelt.contains('tv'))
  ..zone('spk:hal', 'Hal', ZoneSoort.speaker, speelt: speelt.contains('hal'))
  ..zone('spk:kantoor', 'Kantoor', ZoneSoort.speaker, speelt: speelt.contains('kantoor'))
  ..zone('spk:kef', 'LS50 Wireless II-1729d', ZoneSoort.speaker, speelt: speelt.contains('kef'), volume: -1);

OpdrachtItem _nr(String artiest, String titel, {String versie = '', OpdrachtWat wat = OpdrachtWat.nummer}) =>
    OpdrachtItem(wat: wat, artiest: artiest, titel: titel, versie: versie);

void main() {
  group('waar?', () {
    test('zonder zone: waar je naar kijkt als het daar speelt', () async {
      final h = _huis(speelt: {'gsm', 'hal'});
      expect(await h.zeg('pauze'), 'Pauze.');
      expect(h.log, ['gsm: pauze']);
    });

    test('speelt het alleen ergens anders, dan daar — en de app zegt waar', () async {
      final h = _huis(speelt: {'hal'});
      expect(await h.zeg('volgende'), 'Volgende op Hal: Headlong van Queen.');
      expect(h.log, ['hal: volgende']);
      expect(h.gekozen, 'dev:gsm', reason: 'een knop verandert niet waar je naar kijkt');
    });

    test('speelt het op meer plaatsen, dan vragen', () async {
      final h = _huis(speelt: {'hal', 'tv'});
      expect(await h.zeg('zachter'),
          'Er speelt muziek op Tv in woonkamer en Hal. Waar bedoel je? [Tv in woonkamer] [Hal]');
      expect(h.log, isEmpty);
      final a = await h.bediening.probeer('zachter')!;
      expect((await a.keuzes.last.doe()).tekst, 'Volume van Hal: 30.');
      expect(h.log, ['hal: volume 30']);
    });

    test('met een zone erbij: die, ook bij wat ze is', () async {
      final h = _huis(speelt: {'gsm', 'tv', 'hal'});
      expect(await h.zeg('pauze in de living'), 'Pauze op Tv in woonkamer.');
      expect(await h.zeg('stop overal'), 'Pauze op dit toestel.\nPauze op Tv in woonkamer.\nPauze op Hal.');
      expect(h.log, ['tv: pauze', 'gsm: pauze', 'tv: pauze', 'hal: pauze']);
    });

    test('niets speelt, een zone die slaapt, een zone die er niet is', () async {
      final h = _huis();
      expect(await h.zeg('pauze'), 'Er speelt nu niets.');
      expect(await h.zeg('volgende'), 'Er staat niets klaar. Zeg wat je wil horen.');
      expect(await h.zeg('stop overal'), 'Er speelt nergens iets.');
      h.zones.removeWhere((z) => z.id == 'spk:hal');
      h.zone('spk:hal', 'Hal', ZoneSoort.speaker, online: false);
      expect(await h.zeg('pauze in de hal'), 'Hal is nu niet bereikbaar.');
      final a = await h.bediening.voer(const Opdracht(OpdrachtActie.bediening, doe: VasteActie.pauze, waar: ['keuken']));
      expect(a!.tekst, startsWith('Ik ken geen zone “keuken”. Wel: '));
      expect(h.log, isEmpty);
    });
  });

  group('knoppen', () {
    test('vorige is het vorige nummer, ook halverwege', () async {
      final h = _huis(speelt: {'gsm'})..speler('dev:gsm').position = const Duration(minutes: 2);
      await h.zeg('vorige');
      expect(h.log, ['gsm: naar 0', 'gsm: vorige']);
    });

    test('shuffle, herhalen, opnieuw, hartje en wat speelt er', () async {
      final h = _huis(speelt: {'gsm'});
      expect(await h.zeg('shuffle aan'), 'Shuffle staat aan.');
      expect(await h.zeg('herhaal dit nummer'), 'Dit nummer wordt herhaald: Innuendo van Queen.');
      expect(await h.zeg('van voor af aan'), 'Van voren af aan: Innuendo van Queen.');
      expect(await h.zeg('vind ik leuk'), 'Innuendo staat bij je favorieten.');
      expect(await h.zeg('welk nummer is dit'), 'Nu: Innuendo van Queen, van Innuendo.');
      expect(h.log, ['gsm: shuffle true', 'gsm: herhaal one', 'gsm: naar 0', 'hart Innuendo']);
    });

    test('een zone die weigert: haar eigen woorden', () async {
      final h = _huis(speelt: {'hal'})..speler('spk:hal').speelFout = 'Een speaker kan niet schudden';
      expect(await h.zeg('shuffle aan'), 'Een speaker kan niet schudden');
    });

    test('volume: stap, flink, getal, onbekend en vast', () async {
      final h = _huis(speelt: {'gsm'});
      expect(await h.zeg('wat luider'), 'Volume van dit toestel: 50.');
      expect(await h.zeg('een stuk stiller'), 'Volume van dit toestel: 15.');
      expect(await h.zeg('zet de kef op 25'), 'Volume van LS50 Wireless II-1729d: 25.');
      expect(await h.zeg('kef wat zachter'), startsWith('Hoe luid het daar staat, weet ik niet.'));
      h.volumeVast = true;
      expect(await h.zeg('zachter'), startsWith('Het volume staat hier vast op vol'));
      expect(h.log, ['gsm: volume 50', 'gsm: volume 15', 'kef: volume 25']);
    });

    test('in een groep: het volume van dat lid, pauze voor de hele groep', () async {
      final h = _Huis()
        ..zone('spk:hal', 'Hal + Kantoor', ZoneSoort.speaker, speelt: true, leden: const [
          ZoneLid(id: 'spk:hal', naam: 'Hal', soort: ZoneSoort.speaker, volume: 20),
          ZoneLid(id: 'spk:kantoor', naam: 'Kantoor', soort: ZoneSoort.speaker, volume: 35),
        ]);
      expect(await h.zeg('kantoor zachter'), 'Volume van Kantoor: 25.');
      expect(await h.zeg('pauze in het kantoor'), 'Pauze op Hal.');
      expect(h.log, ['stuur spk:kantoor {cmd: volume, waarde: 25}', 'hal: pauze']);
    });
  });

  group('zones', () {
    test('verplaatsen: je blijft de muziek volgen', () async {
      final h = _huis(speelt: {'gsm'});
      expect(await h.zeg('zet de muziek naar de hal'), 'Speelt verder op Hal; Saber ultra 26 stopt.');
      expect(h.log, ['verplaats dev:gsm → spk:hal', 'kies spk:hal']);
    });

    test('van … naar …, en wat niet kan', () async {
      final h = _huis(speelt: {'hal', 'tv'});
      expect(await h.zeg('verplaats de muziek van de hal naar het kantoor'), 'Speelt verder op Kantoor; Hal stopt.');
      expect(await h.zeg('muziek naar het kantoor'), contains('Welke moet naar Kantoor? [Tv in woonkamer] [Hal]'));
      expect(h.log, ['verplaats spk:hal → spk:kantoor']);
      final stil = _huis();
      expect(await stil.zeg('muziek naar de tv'), 'Er speelt nergens iets om te verplaatsen.');
      final fout = _huis(speelt: {'gsm'})..weigert = 'De speaker antwoordt niet';
      expect(await fout.zeg('muziek naar de hal'), 'De speaker antwoordt niet');
      expect(fout.gekozen, 'dev:gsm');
    });

    // Saber, 18-12-2026: "speel dit in de hal en het kantoor".
    test('DE KERN: wat nu speelt, in twee zones tegelijk', () async {
      const samen = 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}';
      final h = _huis(speelt: {'gsm'});
      expect(await h.zeg('speel dit in de hal en het kantoor'),
          'Speelt verder op Hal en Kantoor; Saber ultra 26 stopt.');
      expect(h.log, ['verplaats dev:gsm → spk:hal', 'kies spk:hal', samen]);
      final v = _huis(speelt: {'tv', 'mac'});
      expect(await v.zeg('zet de muziek van de tv naar de hal en het kantoor'),
          'Speelt verder op Hal en Kantoor; Tv in woonkamer stopt.');
      expect(v.log, ['verplaats dev:tv → spk:hal', samen]);
      final m = _huis(speelt: {'tv', 'mac'});
      final a = await m.bediening.voer(const Opdracht(OpdrachtActie.bediening,
          doe: VasteActie.verplaats, van: 'tv', waar: ['hal', 'kantoor']));
      expect((a!.tekst, m.log.length), ('Speelt verder op Hal en Kantoor; Tv in woonkamer stopt.', 2));
    });

    test('speelt het al in een van de twee, dan komt de andere erbij', () async {
      final h = _huis(speelt: {'kantoor'});
      expect(await h.zeg('speel dit in de hal en het kantoor'), 'Speelt verder op Hal en Kantoor.');
      expect(h.log, ['stuur spk:kantoor {cmd: groepeer, leden: [spk:hal]}']);
      // Waar je naar kijkt, is "dit", ook als er elders nog iets speelt.
      final k = _huis(speelt: {'kantoor', 'tv'})..gekozen = 'spk:kantoor';
      await k.zeg('speel dit in de hal en het kantoor');
      expect(k.log, ['stuur spk:kantoor {cmd: groepeer, leden: [spk:hal]}']);
    });

    test('staat het daar op pauze en speelt er niets, dan speelt het daar verder', () async {
      for (final waar in ['de hal', 'de hal en het kantoor']) {
        final h = _huis();
        h.zones[h.zones.indexWhere((z) => z.id == 'spk:hal')] = const ZoneStaat(
            id: 'spk:hal', naam: 'Hal', soort: ZoneSoort.speaker, online: true, trackId: 'x', kanGroeperen: true);
        h.speler('spk:hal').current = _t('Queen', 'Innuendo');
        await h.zeg('speel dit in $waar');
        expect(h.log, ['hal: speel', if (waar.contains('kantoor')) 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}']);
      }
    });

    test('speelt het op twee andere plaatsen, dan vragen welke', () async {
      final h = _huis(speelt: {'tv', 'mac'});
      final a = await h.bediening.probeer('speel dit in de hal en het kantoor')!;
      expect(a.tekst, 'Er speelt muziek op macbookprosaber.local en Tv in woonkamer. Welke moet naar Hal en Kantoor?');
      expect(h.log, isEmpty);
      await a.keuzes.last.doe();
      expect(h.log.first, 'verplaats dev:tv → spk:hal');
    });

    test('verplaatsen naar twee zones waarvan er een niet kan', () async {
      final h = _huis(speelt: {'gsm'})
        ..zones.removeWhere((z) => z.id == 'spk:hal')
        ..zone('spk:hal', 'Hal', ZoneSoort.speaker, online: false);
      expect(await h.zeg('speel dit in de hal en het kantoor'),
          'Speelt verder op Kantoor; Saber ultra 26 stopt.\nHal is nu niet bereikbaar.');
      expect(h.log, ['verplaats dev:gsm → spk:kantoor', 'kies spk:kantoor']);
      final n = _huis();
      expect(await n.zeg('speel dit in de hal en het kantoor'), 'Er speelt nergens iets om te verplaatsen.');
      expect(n.log, isEmpty);
    });

    test('samen: erbij waar het speelt, of onder elkaar', () async {
      final h = _huis(speelt: {'hal'});
      expect(await h.zeg('speel ook in het kantoor'), 'Spelen nu samen: Hal en Kantoor.');
      expect(h.log.single, 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}');
      final g = _huis(speelt: {'gsm'})..gekozen = 'dev:gsm';
      expect(await g.zeg('speel ook op de kef'), startsWith('Spelen nu samen:'));
      expect(g.gekozen, 'spk:kef', reason: 'de speaker leidt, en die volg je');
      final s = _huis();
      expect(await s.zeg('zet hal en kantoor samen'), 'Spelen nu samen: Hal en Kantoor.');
      final t = _huis(speelt: {'tv'});
      expect(await t.zeg('zet hal en kantoor samen'),
          'Op Hal en Kantoor speelt nu niets. Ook de muziek van Tv in woonkamer daar laten spelen? '
          '[Ja, samen met Tv in woonkamer] [Nee, alleen Hal en Kantoor]');
      expect(t.log, isEmpty);
    });

    test('los: een lid eruit, en de leider niet zomaar', () async {
      final h = _Huis()
        ..zone('spk:hal', 'Hal + Kantoor + Move', ZoneSoort.speaker, speelt: true, leden: const [
          ZoneLid(id: 'spk:hal', naam: 'Hal', soort: ZoneSoort.speaker),
          ZoneLid(id: 'spk:kantoor', naam: 'Kantoor', soort: ZoneSoort.speaker),
          ZoneLid(id: 'spk:move', naam: 'Sonos Move', soort: ZoneSoort.speaker),
        ]);
      expect(await h.zeg('haal het kantoor uit de groep'), 'Kantoor speelt niet meer mee.');
      expect(h.log.single, 'stuur spk:hal {cmd: groepeer, leden: [spk:move]}');
      expect(await h.zeg('maak de hal los'), contains('[Groep opheffen]'));
      expect(h.log, hasLength(1));
    });
  });

  group('spelen', () {
    Future<Antwoord> doe(_Huis h, Opdracht o) async => (await h.bediening.voer(o))!;

    test('een eigen nummer speelt nu, en de rij blijft staan', () async {
      final h = _huis(speelt: {'gsm'});
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Wes', 'Alane')]));
      expect(a.tekst, 'Speelt op dit toestel: Alane van Wes.');
      expect(h.log, ['gsm: nu Alane']);
    });

    test('de mix die je noemt, en twee na elkaar', () async {
      final h = _huis();
      await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Wes', 'Alane', versie: 'todd terry mix'), _nr('Faithless', 'Insomnia')]));
      expect(h.log, ['gsm: nu Alane (Todd Terry Mix)', 'gsm: hierna Insomnia']);
    });

    test('in een andere zone: daar kijk je dan naar', () async {
      final h = _huis(speelt: {'gsm'});
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Faithless', 'Insomnia')], waar: ['kef']));
      expect(a.tekst, 'Speelt op LS50 Wireless II-1729d: Insomnia van Faithless.');
      expect(h.log, ['kies spk:kef', 'kef: nu Insomnia']);
    });

    test('een plaat, en alles van een artiest', () async {
      final h = _huis();
      final p = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Queen', 'Innuendo', wat: OpdrachtWat.album)]));
      expect(p.tekst, 'Speelt op dit toestel: Innuendo van Queen.');
      final q = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Queen', '', wat: OpdrachtWat.alles)]));
      expect(q.tekst, 'Speelt op dit toestel: 2 nummers van Queen, door elkaar.');
      expect(h.log, ['gsm: rij Innuendo,Headlong', 'gsm: schud Headlong,Innuendo']);
    });

    test('van wie?', () async {
      final h = _huis();
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('', 'Halo')]));
      expect([for (final k in a.keuzes) k.naam], ['Beyoncé — Halo', 'Depeche Mode — Halo']);
      expect(h.log, isEmpty);
      await a.keuzes.last.doe();
      expect(h.log, ['gsm: nu Halo']);
    });

    // Saber, 31-12-2026: "oh ja steek er jimmy summerfield tussen, never leave me this way" — "dan moet de app me kunnen
    // corrigeren".
    group('een naam die niet klopt', () {
      final fout = Opdracht(OpdrachtActie.spelen, items: [_nr('Jimmy Summerfield', 'Never Leave Me This Way')]);
      const zin = 'oh ja steek er jimmy summerfield tussen, never leave me this way';
      const hit = CatalogTrackHit("Don't Leave Me This Way (with Sarah Jane Morris)", 'The Communards', null);
      final mijn = _t('Communards* With Sarah Jane Morris', "Don't Leave Me This Way");

      test('je hebt het: hierna, en de app zegt wat ze verbeterde', () async {
        final h = _huis(speelt: {'gsm'})..nummers.add(mijn);
        h.bedoeld = const Vermoeden(zeker: [hit]);
        final a = (await h.bediening.voer(fout, zin: zin))!;
        expect(h.log, ["gsm: hierna Don't Leave Me This Way"], reason: 'wat nu speelt, speelt uit');
        expect(a.halen, isNull);
        expect(
            a.tekst,
            "Hierna op dit toestel: Don't Leave Me This Way van The Communards.\n"
            'Je vroeg “Never Leave Me This Way” van Jimmy Summerfield; ik denk dat je dit bedoelt.');
      });

      test('je hebt het niet: vragen of je dat bedoelt, en dan halen', () async {
        final h = _huis(speelt: {'gsm'});
        h.bedoeld = const Vermoeden(zeker: [hit]);
        final a = (await h.bediening.voer(fout, zin: zin))!;
        expect(h.log, isEmpty);
        expect(a.halen!.doel, HaalDoel.hierna);
        expect(
            a.tekst,
            '“Never Leave Me This Way” van Jimmy Summerfield vind ik niet. Bedoel je een van deze? '
            'Dat nummer komt dan hierna op dit toestel.');
      });

      test('geen vermoeden: zoals het was', () async {
        final h = _huis(speelt: {'gsm'})..nummers.add(mijn);
        final a = (await h.bediening.voer(fout, zin: zin))!;
        expect(a.halen!.items.single.artiest, 'Jimmy Summerfield');
        expect(a.tekst, startsWith('Dat nummer heb je nog niet'));
      });

      test('de zanger klopt, maar hij zong het bij zijn groep: eerst vragen', () async {
        final h = _huis(speelt: {'gsm'})..nummers.add(mijn);
        h.bedoeld = const Vermoeden(misschien: [hit]);
        final a = await doe(h, Opdracht(OpdrachtActie.hierna, items: [_nr('Jimmy Somerville', "Don't Leave Me This Way")]));
        expect(h.log, isEmpty);
        expect(a.tekst,
            'De gewone “Don\'t Leave Me This Way” vind ik niet bij Jimmy Somerville. Bedoel je die van The Communards? Die heb je.');
        expect([for (final k in a.keuzes) k.naam], ['Ja, die van The Communards', 'Nee, zoek bij Jimmy Somerville']);
        final nee = await a.keuzes.last.doe();
        expect(nee.halen!.items.single.artiest, 'Jimmy Somerville');
        await a.keuzes.first.doe();
        expect(h.log, ["gsm: hierna Don't Leave Me This Way"]);
      });

      test('wat je hebt en juist noemt, vraagt nergens iets', () async {
        final h = _huis(speelt: {'gsm'});
        h.bedoeld = const Vermoeden(zeker: [hit]);
        await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Wes', 'Alane')]));
        expect(h.gevraagd, 0);
      });
    });

    test('wat je niet hebt komt terug als te halen; van een artiest een radio', () async {
      final h = _huis();
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Gala', 'Freed from Desire')]));
      expect(a.halen!.doel, HaalDoel.nu);
      expect(a.halen!.items.single.titel, 'Freed from Desire');
      final b = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Faithless', 'Insomnia'), _nr('Gala', 'Freed from Desire')]));
      expect(b.tekst, startsWith('Speelt op dit toestel: Insomnia van Faithless.\nDat nummer heb je nog niet'));
      expect(b.halen!.doel, HaalDoel.hierna, reason: 'wat je hebt speelt al');
      final c = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Madonna', '', wat: OpdrachtWat.alles)]));
      expect(c.radioVan, 'Madonna');
    });

    test('een plaat die je niet hebt: eerst vragen, dat zijn twaalf downloads', () async {
      final h = _huis();
      final plaat = _nr('Wes', 'Welenga', wat: OpdrachtWat.album);
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [plaat]));
      expect(a.halen, isNull);
      expect(a.tekst, '“Welenga” van Wes heb je niet. Zal ik die plaat halen?');
      final ja = await a.keuzes.single.doe();
      expect((ja.halen!.doel, ja.halen!.items.single.titel), (HaalDoel.bewaar, 'Welenga'));
      expect(ja.halen!.opProef, isFalse, reason: 'je zei zelf ja');
      expect(h.log, isEmpty, reason: 'wat er speelde, speelt door');
      // Samen met iets wat je wel hebt: dat speelt, en de plaat blijft een vraag.
      final b = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Faithless', 'Insomnia'), plaat]));
      expect(b.tekst, 'Speelt op dit toestel: Insomnia van Faithless.\n“Welenga” van Wes heb je niet.');
      expect(b.keuzes.single.naam, 'Haal “Welenga”');
      expect(b.halen, isNull);
    });

    test('"het laatste album van Queen"', () async {
      final h = _huis();
      await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Queen', '', wat: OpdrachtWat.album)]));
      expect(h.log.last, 'gsm: rij Innuendo,Headlong');
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Stromae', '', wat: OpdrachtWat.album)]));
      expect(a.tekst, 'De nieuwste plaat van Stromae heb je niet.');
      expect(a.keuzes, isEmpty);
    });

    test('wat gehaald wordt, gaat naar de zone die je noemde, en staat op proef', () async {
      final h = _huis();
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Gala', 'Freed from Desire')], waar: const ['hal']));
      expect((a.halen!.zone, a.halen!.opProef), ('spk:hal', true));
      expect(a.tekst, contains('op proef'));
    });

    test('op mobiele data speelt alleen wat op de gsm staat', () async {
      final h = _huis(speelt: {'hal'})
        ..buiten = true
        ..speelbaar = (z, l) => (nu: const [], waarom: 'Staat niet op dit toestel.');
      final a = await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('Faithless', 'Insomnia')]));
      expect(a.tekst, 'Staat niet op dit toestel.');
      expect(a.gelukt, isFalse);
      expect(h.log, isEmpty, reason: 'thuis speelt er iets, maar dat bedoel je buiten niet');
    });

    test('hierna en achteraan', () async {
      final h = _huis(speelt: {'hal'});
      final a = await doe(h, Opdracht(OpdrachtActie.hierna, items: [_nr('Wes', 'Alane')]));
      expect(a.tekst, 'Hierna op Hal: Alane van Wes.');
      await doe(h, Opdracht(OpdrachtActie.achteraan, items: [_nr('Queen', 'Innuendo', wat: OpdrachtWat.album)]));
      expect(h.log, ['kies spk:hal', 'hal: hierna Alane', 'hal: achteraan Innuendo,Headlong']);
    });
  });

  // Saber, 18-12-2026: "speel dit in de hal en het kantoor" speelde alleen in het kantoor.
  group('spelen in meer zones tegelijk', () {
    Future<Antwoord> doe(_Huis h, Opdracht o) async => (await h.bediening.voer(o))!;
    Opdracht speel(List<String> waar,
            {OpdrachtItem? wat, OpdrachtActie actie = OpdrachtActie.spelen, String van = '', String lijst = ''}) =>
        Opdracht(actie,
            items: lijst.isEmpty ? [wat ?? _nr('Faithless', 'Insomnia')] : const [], waar: waar, van: van, lijst: lijst);

    test('DE KERN: het speelt in de ene, en de andere komt erbij', () async {
      final h = _huis();
      final a = await doe(h, speel(['hal', 'kantoor']));
      expect(h.log, ['kies spk:hal', 'hal: nu Insomnia', 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}']);
      expect(a.tekst, 'Speelt op Hal en Kantoor: Insomnia van Faithless.');
      expect(a.gelukt, isTrue);
    });

    test('drie zones, en een toestel met een speaker: de speaker begint, want die leidt', () async {
      final h = _huis();
      final a = await doe(h, speel(['mac', 'hal', 'kantoor']));
      expect(h.log, ['kies spk:hal', 'hal: nu Insomnia', 'stuur spk:hal {cmd: groepeer, leden: [dev:mac, spk:kantoor]}']);
      expect(a.tekst, 'Speelt op macbookprosaber.local, Hal en Kantoor: Insomnia van Faithless.');
    });

    test('hier en nog een toestel', () async {
      final h = _huis();
      final a = await doe(h, speel(['gsm', 'pc']));
      expect(h.log, ['gsm: nu Insomnia', 'stuur dev:gsm {cmd: groepeer, leden: [dev:pc]}']);
      expect(a.tekst, 'Speelt op dit toestel en Pc: Insomnia van Faithless.');
    });

    test('je hele bibliotheek, een plaat en een lijst ook', () async {
      const samen = 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}';
      final h = _huis();
      expect(await h.zeg('shuffle mijn bibliotheek in de hal en het kantoor'),
          'Speelt op Hal en Kantoor: je hele bibliotheek, door elkaar.');
      expect((h.log.first, h.log.last, h.log.length), ('kies spk:hal', samen, 3));
      final p = _huis();
      await doe(p, speel(['hal', 'kantoor'], wat: _nr('Queen', 'Innuendo', wat: OpdrachtWat.album)));
      expect(p.log, ['kies spk:hal', 'hal: rij Innuendo,Headlong', samen]);
      final l = _huis();
      expect((await doe(l, speel(['hal', 'kantoor'], lijst: 'feest'))).tekst, 'Speelt op Hal en Kantoor: Feest.');
      expect(l.log, ['kies spk:hal', 'lijst Feest in spk:hal', samen]);
      // "Speel kerstmuziek": geen nummer van jou, wel een lijst.
      final k = _huis();
      await doe(k, speel(['hal', 'kantoor'], wat: _nr('', 'Kerstmuziek')));
      expect(k.log, ['kies spk:hal', 'lijst Kerstmuziek in spk:hal', samen]);
    });

    test('ook een AI-lijst, sinds ze als lijst naar een zone kan (24-12-2026)', () async {
      final h = _huis();
      await doe(h, speel(['hal', 'kantoor'], lijst: 'ai-mix'));
      expect(h.log, ['kies spk:hal', 'ai in spk:hal', 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}']);
    });

    test('ze spelen al samen: gewoon spelen', () async {
      final h = _Huis()
        ..zone('dev:gsm', 'Saber ultra 26', ZoneSoort.gsm)
        ..zone('spk:hal', 'Hal + Kantoor', ZoneSoort.speaker, leden: const [
          ZoneLid(id: 'spk:hal', naam: 'Hal', soort: ZoneSoort.speaker),
          ZoneLid(id: 'spk:kantoor', naam: 'Kantoor', soort: ZoneSoort.speaker),
        ]);
      final a = await doe(h, speel(['kantoor', 'hal']));
      expect(h.log, ['kies spk:hal', 'hal: nu Insomnia']);
      expect(a.tekst, 'Speelt op Kantoor en Hal: Insomnia van Faithless.');
    });

    test('wie al bij de ene speelt, blijft erbij en wordt genoemd', () async {
      final h = _Huis()
        ..zone('dev:gsm', 'Saber ultra 26', ZoneSoort.gsm)
        ..zone('spk:hal', 'Hal + Sonos Move', ZoneSoort.speaker, leden: const [
          ZoneLid(id: 'spk:hal', naam: 'Hal', soort: ZoneSoort.speaker),
          ZoneLid(id: 'spk:move', naam: 'Sonos Move', soort: ZoneSoort.speaker),
        ])
        ..zone('spk:kantoor', 'Kantoor', ZoneSoort.speaker);
      final a = await doe(h, speel(['hal', 'kantoor']));
      expect(h.log.last, 'stuur spk:hal {cmd: groepeer, leden: [spk:move, spk:kantoor]}');
      expect(a.tekst, 'Speelt op Hal, Kantoor en Sonos Move: Insomnia van Faithless.');
    });

    test('een zone die er niet is of niet mee kan: de rest speelt, en dat zegt hij', () async {
      final h = _huis()
        ..zones.removeWhere((z) => z.id == 'spk:hal')
        ..zone('spk:hal', 'Hal', ZoneSoort.speaker, online: false);
      final a = await doe(h, speel(['hal', 'kantoor']));
      expect(h.log, ['kies spk:kantoor', 'kantoor: nu Insomnia']);
      expect(a.tekst, 'Speelt op Kantoor: Insomnia van Faithless.\nHal is nu niet bereikbaar.');

      final k = _huis()
        ..zones.removeWhere((z) => z.id == 'spk:hal')
        ..zone('spk:hal', 'Hal', ZoneSoort.speaker, kan: false);
      final b = await doe(k, speel(['hal', 'kantoor']));
      expect(k.log, ['kies spk:kantoor', 'kantoor: nu Insomnia']);
      expect(b.tekst,
          'Speelt op Kantoor: Insomnia van Faithless.\nHal kan niet samen spelen met een andere zone.');

      final w = _huis()..weigert = 'Kantoor antwoordt niet';
      final c = await doe(w, speel(['hal', 'kantoor']));
      expect(c.tekst, 'Speelt op Hal: Insomnia van Faithless.\nSamen met Kantoor lukte niet: Kantoor antwoordt niet');

      final n = _huis()
        ..zones.removeWhere((z) => z.soort == ZoneSoort.speaker)
        ..zone('spk:hal', 'Hal', ZoneSoort.speaker, online: false)
        ..zone('spk:kantoor', 'Kantoor', ZoneSoort.speaker, online: false);
      final d = await doe(n, speel(['hal', 'kantoor']));
      expect((d.gelukt, d.tekst), (false, 'Hal en Kantoor zijn nu niet bereikbaar.'));
      expect(n.log, isEmpty);
    });

    test('DE GRENS: speelt er niets, dan ook niets samen zetten', () async {
      final h = _huis(speelt: {'kantoor'});
      final a = await doe(h, speel(['hal', 'kantoor'], wat: _nr('', 'Halo')));
      expect([for (final k in a.keuzes) k.naam], ['Beyoncé — Halo', 'Depeche Mode — Halo']);
      await doe(h, speel(['hal', 'kantoor'], wat: _nr('Madonna', '', wat: OpdrachtWat.alles)));
      expect(h.log, isEmpty, reason: 'in het kantoor speelt het door');
      final na = await a.keuzes.first.doe();
      expect(h.log, ['kies spk:hal', 'hal: nu Halo', 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}']);
      expect(na.tekst, startsWith('Speelt op Hal en Kantoor'));
    });

    test('wat nog gehaald moet worden: pas samen als het speelt', () async {
      final h = _huis();
      final a = await doe(h, speel(['hal', 'kantoor'], wat: _nr('Gala', 'Freed from Desire')));
      expect(h.log, ['kies spk:hal']);
      expect(a.tekst, contains('Het speelt op Hal en Kantoor zodra het er is'));
      expect(a.halen!.zone, 'spk:hal');
      expect(await a.halen!.daarna!(), isNull);
      expect(h.log.last, 'stuur spk:hal {cmd: groepeer, leden: [spk:kantoor]}');
      h.weigert = 'Kantoor antwoordt niet';
      expect(await a.halen!.daarna!(), contains('Kantoor antwoordt niet'));
      // In één zone is er niets om samen te zetten.
      expect((await doe(h, speel(['hal'], wat: _nr('Gala', 'Freed from Desire')))).halen!.daarna, isNull);
    });

    test('bedrading: wat binnenkomt speelt eerst, en dan pas komen de andere zones erbij', () {
      final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
      final werk = main.substring(main.indexOf('OpdrachtWerk _haalWerk('), main.indexOf('OpdrachtWerk _downloadWerk('));
      expect(werk, contains('if (await h.daarna?.call() case final mis?) zeg(mis);'));
      expect(werk, contains('await rij.speelNuMetRest(t);\n      await samen();'));
      // Wat al klinkt terwijl het binnenkomt, gaat niet langs [dan].
      expect(werk, contains('trackIdentity(t.artist, t.title)) unawaited(samen());'));
    });

    test('DE VAL: "van de tv naar de hal" speelt niet ook op de tv', () async {
      final h = _huis(speelt: {'tv'});
      final a = await doe(h, speel(['hal'], van: 'tv'));
      expect(h.log, ['kies spk:hal', 'hal: nu Insomnia']);
      expect(a.tekst, 'Speelt op Hal: Insomnia van Faithless.');
    });

    test('hierna en achteraan: elk heeft zijn eigen rij, dus vragen welke', () async {
      final h = _huis(speelt: {'hal', 'kantoor'});
      final a = await doe(h, speel(['hal', 'kantoor'], actie: OpdrachtActie.achteraan));
      expect(a.tekst, 'Hal en Kantoor hebben elk hun eigen rij. Bij welke moet het?');
      expect([for (final k in a.keuzes) k.naam], ['Hal', 'Kantoor']);
      expect(h.log, isEmpty);
      await a.keuzes.last.doe();
      expect(h.log, ['kies spk:kantoor', 'kantoor: achteraan Insomnia']);
    });
  });

  group('je bibliotheek', () {
    Opdracht bib(
            {String deel = '', OpdrachtActie actie = OpdrachtActie.spelen, String lijst = '', bool schud = false}) =>
        Opdracht(actie, items: [_nr('', deel, wat: OpdrachtWat.bibliotheek)], lijst: lijst, schud: schud);
    _Huis huis({Set<String> speelt = const {}}) => _huis(speelt: speelt)
      ..nummers.clear()
      ..nummers.addAll([
        _t('Miles Davis', 'So What', genre: 'Jazz', jaar: 1959),
        _t('2 Unlimited', 'No Limit', genre: 'Eurodance', jaar: 1993),
        _t('Queen', 'Innuendo', genre: 'Rock', jaar: 1991),
        _t('Mariah Carey', 'Kerst', genre: 'Pop', jaar: 1994, verz: 'Kerstmuziek'),
      ]);

    test('DE KERN: "men gehele bib te shuffelen" speelt, en is geen radio', () async {
      final h = huis();
      expect(await h.zeg('men gehele bib te shuffelen'), 'Speelt op dit toestel: je hele bibliotheek, door elkaar.');
      expect(h.log, ['gsm: schud Innuendo,No Limit,So What'], reason: 'zoals "Shuffle alles": zonder je verzamelingen');
    });

    test('in de zone die je noemt, of waar het nu speelt', () async {
      final h = huis(speelt: {'hal'});
      expect(await h.zeg('shuffle mijn bib op kantoor'), 'Speelt op Kantoor: je hele bibliotheek, door elkaar.');
      expect(await h.zeg('shuffle alles'), contains('Speelt op Hal'));
      const rij = 'schud Innuendo,No Limit,So What';
      expect(h.log, ['kies spk:kantoor', 'kantoor: $rij', 'kies spk:hal', 'hal: $rij']);
    });

    test('een deel ervan; wat de app niet kan opzoeken wordt een radio', () async {
      final h = huis();
      expect((await h.bediening.voer(bib(deel: 'jaren 90')))!.tekst,
          'Speelt op dit toestel: 2 nummers jaren 90 uit je bibliotheek, door elkaar.');
      expect((await h.bediening.voer(bib(deel: 'jazz')))!.tekst,
          'Speelt op dit toestel: 1 nummer jazz uit je bibliotheek.');
      expect(h.log, ['gsm: schud Innuendo,No Limit', 'gsm: nu So What']);
      final a = (await h.bediening.voer(bib(deel: 'nog nooit gehoord')))!;
      expect((a.gelukt, a.alsRadio), (false, true));
      expect(a.tekst, startsWith('Bij “nog nooit gehoord” vind ik niets'));
      expect(h.log, hasLength(2));
    });

    test('je nieuwste: op volgorde, tenzij je shuffelt', () async {
      final h = huis();
      h.platen = [for (final t in h.nummers) Album(t.title, t.artist, [t])..eerstGezienMs = t.year];
      expect((await h.bediening.voer(bib(deel: 'nieuwste')))!.tekst, 'Speelt op dit toestel: je 3 nieuwste nummers.');
      expect((await h.bediening.voer(bib(deel: 'nieuwste', schud: true)))!.tekst, endsWith('nummers, door elkaar.'));
      expect(h.log, ['gsm: rij No Limit,Innuendo,So What', 'gsm: schud Innuendo,No Limit,So What']);
    });

    test('op mobiele data: wat er op de gsm staat, en dat zegt hij', () async {
      final h = huis()..speelbaar = (z, l) => (nu: l.take(2).toList(), waarom: 'Dat staat niet op je gsm.');
      expect(await h.zeg('shuffle mijn bib'), 'Speelt op dit toestel: 2 nummers uit je bibliotheek, door elkaar.');
      h.speelbaar = (z, l) => (nu: const [], waarom: 'Dat staat niet op je gsm.');
      expect(await h.zeg('shuffle mijn bib'), 'Dat staat niet op je gsm.');
    });

    test('een lege bibliotheek, en de hele niet in een lijst', () async {
      final h = huis();
      expect((await h.bediening.voer(bib(actie: OpdrachtActie.lijst, lijst: 'feest')))!.tekst,
          'Je hele bibliotheek in een lijst zetten doe ik niet.');
      expect((await h.bediening.voer(bib(deel: 'jazz', actie: OpdrachtActie.lijst, lijst: 'feest')))!.tekst,
          'So What van Miles Davis staat nu in Feest.');
      expect(h.log, ['in Feest: So What']);
      h.nummers.clear();
      expect(await h.zeg('shuffle mijn bib'), 'Er staat nog niets in je bibliotheek.');
    });

    test('niets klaar om te spelen: dan je bibliotheek aanbieden', () async {
      final h = huis();
      expect(await h.zeg('speel wat muziek'),
          'Er staat niets klaar. Zeg wat je wil horen. [Shuffle mijn bibliotheek]');
      final a = await h.bediening.probeer('shuffle in de hal')!;
      expect((await a.keuzes.single.doe()).tekst, 'Speelt op Hal: je hele bibliotheek, door elkaar.');
      expect(h.log, ['kies spk:hal', 'hal: schud Innuendo,No Limit,So What']);
    });

    test('enkel een naam: je eigen nummers of een radio? Dat vraagt hij', () async {
      final h = _huis();
      final queen = Opdracht(OpdrachtActie.spelen, items: [_nr('Queen', '', wat: OpdrachtWat.alles)]);
      final a = (await h.bediening.voer(queen, zin: 'queen'))!;
      expect((a.tekst, a.radioVan), ('Wat wil je van Queen horen?', 'Queen'));
      expect(a.keuzes.single.naam, 'De 2 nummers die ik heb');
      expect(h.log, isEmpty);
      expect((await a.keuzes.single.doe()).tekst, 'Speelt op dit toestel: 2 nummers van Queen, door elkaar.');
      expect((await h.bediening.voer(queen, zin: 'laat queen horen'))!.tekst, startsWith('Speelt op dit toestel'));
      final geen = Opdracht(OpdrachtActie.spelen, items: [_nr('Usher', '', wat: OpdrachtWat.alles)]);
      expect((await h.bediening.voer(geen, zin: 'usher'))!.tekst,
          'Van Usher heb je nog niets. Wil je een radio rond Usher?');
    });
  });

  group('lijsten', () {
    Future<Antwoord> doe(_Huis h, Opdracht o) async => (await h.bediening.voer(o))!;

    test('afspelen, kiezen als er twee passen, en ook zonder het woord lijst', () async {
      final h = _huis();
      expect((await doe(h, const Opdracht(OpdrachtActie.spelen, lijst: 'feest', schud: true))).tekst,
          'Speelt op dit toestel: Feest, door elkaar.');
      final a = await doe(h, const Opdracht(OpdrachtActie.spelen, lijst: 'zomer'));
      expect([for (final k in a.keuzes) k.naam], ['Zomer 2025', 'Zomer 2026']);
      await doe(h, Opdracht(OpdrachtActie.spelen, items: [_nr('', 'kerstmuziek')]));
      expect(h.log, ['lijst Feest schud in dev:gsm', 'lijst Kerstmuziek in dev:gsm']);
    });

    test('je favorieten, ook in het Engels; een AI-lijst speelt waar je kijkt, zoals elke lijst (24-12-2026)', () async {
      final h = _huis(speelt: {'hal'});
      await doe(h, const Opdracht(OpdrachtActie.spelen, lijst: 'mijn favorieten'));
      await doe(h, const Opdracht(OpdrachtActie.spelen, lijst: 'liked songs'));
      final a = await doe(h, const Opdracht(OpdrachtActie.spelen, lijst: 'ai-mix', waar: ['kef']));
      expect(a.tekst, 'Speelt op LS50 Wireless II-1729d: AI-mix.');
      expect(h.log.where((r) => !r.startsWith('kies')), ['favorieten', 'favorieten', 'ai in spk:kef']);
    });

    test('dit nummer erin, ook als het elders speelt', () async {
      final h = _huis(speelt: {'hal'});
      final a = await doe(h, const Opdracht(OpdrachtActie.lijst, items: [OpdrachtItem(wat: OpdrachtWat.dit)], lijst: 'feest'));
      expect(a.tekst, 'Innuendo van Queen staat nu in Feest.');
      expect(h.log, ['in Feest: Innuendo']);
    });

    test('een lijst die er niet is: aanbieden ze te maken', () async {
      final h = _huis();
      final a = await doe(h, Opdracht(OpdrachtActie.lijst, items: [_nr('Wes', 'Alane')], lijst: 'sport'));
      expect(a.tekst, 'Je hebt geen lijst of verzameling “sport”.');
      expect(h.log, isEmpty);
      expect((await a.keuzes.single.doe()).tekst, 'Gemaakt: sport, met Alane van Wes.');
      expect(h.log, ['maak sport: Alane']);
    });
  });

  test('een download of een radio is geen werk voor hier', () async {
    final h = _huis();
    expect(await h.bediening.voer(Opdracht(OpdrachtActie.download, items: [_nr('Wes', 'Alane')])), isNull);
    expect(await h.bediening.voer(const Opdracht(OpdrachtActie.radio)), isNull);
    expect(await h.zeg('speel alane van wes'), 'naar het model');
  });
}
