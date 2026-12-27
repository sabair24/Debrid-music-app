/// De oude kopieën in `_dubbel` nakijken, en wat een echt andere versie is terugzetten als versie (versies.dart).
///
/// Saber, 26-10-2026: "_dubbel nakijken en terugzetten" — daar stonden 411 kopieën (22 GB): wat ooit vervangen werd door
/// iets dat beter heette. Vandaag nog vervingen torrents zo minstens zeven cd's door vinylrips. Die cd's horen weer bij je
/// plaat: als versie, en volgens de vaste volgorde (studio > cd > vinyl) zelfs als het nummer — de vinylrip wordt dan de
/// versie.
///
/// Per bestand: zijn tags → het nummer in de bibliotheek → de vingerafdruk (minstens [maybeSameRecordingScore]: dezelfde
/// opname) → het besluit van versie_opbergen.dart. Wat dezelfde versie is als het nummer (twee cd-rips), of verliesgevend,
/// of nep, blijft in `_dubbel`. Niets wordt gewist: ook een kopie die verliest, blijft waar hij was.
///
/// Op de achtergrond, één bestand tegelijk; wat nagekeken is, wordt onthouden (`versies_dubbel.json`), zodat alleen nieuwe
/// kopieën in `_dubbel` een volgende keer aan de beurt komen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'adem.dart';
import 'audioformaten.dart' show isVerliesvrij, soortVan;
import 'draaitafel.dart' show Draaisoort;
import 'draaitafel_meter.dart' show bekendeDraai, draaiVan;
import 'echtheid_oordelen.dart' show gemeten;
import 'fingerprint.dart';
import 'flac_tags.dart' show readFlacTags;
import 'vinyl.dart' show isVinylRip;
import 'kopiesoort.dart' show Bewijsstand, Kopiesoort, soortVoor, zetSoort;
import 'organize.dart' show TrackTags, looptijdInSeconden, parkeerAfgekeurd, parkeerMap, readTags;
import 'twijfel.dart' show cdAlsVersieGoed, kCdMasteringVanaf;
import 'versie_opbergen.dart';
import 'versies.dart' show soortNietMeer, soortRang, versies;
import 'warm_log.dart';

/// Kop en tags van een bestand in `_dubbel`: [cd] = 16 bit / 44,1 kHz volgens de FLAC-kop; [fout] als het lezen mislukte.
typedef DubbelKop = ({bool cd, TrackTags? tags, String? fout});

/// Leest kop en tags van één bestand. Op het hoogste niveau: de toets geeft een eigen lezer mee ([leesDubbelKoppen]).
DubbelKop leesDubbelKop(String pad) {
  final f = File(pad);
  final kop = readFlacTags(f);
  return (cd: kop != null && kop.bitsPerSample == 16 && kop.sampleRate == 44100, tags: readTags(f), fout: null);
}

/// Eén bestand dat niet te lezen is, is één bestand en niet de hele ronde: zijn fout komt in versies.log.
DubbelKop _zonderBreken(DubbelKop Function(String pad) lezer, String pad) {
  try {
    return lezer(pad);
  } catch (e) {
    return (cd: false, tags: null, fout: '$e');
  }
}

/// Kop en tags van [paden], op een eigen draad gelezen.
///
/// **Waarom (Saber, 08-12-2026: *"app stottert"*).** Gemeten op de pc, tien minuten na de start: 702 bestanden in `_dubbel`
/// in 11,2 s, en Nu speelt zakte acht seconden lang naar 37–60 beelden per seconde, terwijl de tekendraad bijna niets
/// rekende (0–31 ms per 200 ms): hij wachtte per bestand op de draaiende schijf D:, ~16 ms, omdat de kop en de tags
/// synchroon gelezen werden. Ademen tussen de bestanden ([Ademhaling], 3.9.780) maakte van bevriezen alleen stotteren:
/// elk wachten op de schijf bleef een beeld te laat. Op een eigen draad wacht alleen die draad.
///
/// Op het hoogste niveau en niet in [VersieTerugzetter]: een closure in een methode neemt `this` mee, en daarmee wat niet
/// over kan (geheugen "isolate-closure neemt this mee"). [lezer] is voor de toets en moet ook op het hoogste niveau staan.
Future<Map<String, DubbelKop>> leesDubbelKoppen(List<String> paden, {DubbelKop Function(String pad) lezer = leesDubbelKop}) =>
    Isolate.run(() => {for (final p in paden) p: _zonderBreken(lezer, p)}, debugName: '_dubbel lezen');

/// Wat de ronde deed.
typedef Terugzetuitslag = ({int bekeken, int versies, int nummers, int bleven});

class VersieTerugzetter {
  VersieTerugzetter({
    required this.wortel,
    required this.nummerVan,
    required this.klaar,
    required this.bestand,
    this.log,
    this.droog = false,
    this.bijBesluit,
    this.logboek,
    this.cdNodig,
    Fingerprinter? vingerafdruk,
    this.lezer = leesDubbelKop,
  }) : _fp = vingerafdruk ?? Fingerprinter();

  /// Hoe kop en tags gelezen worden, op een eigen draad ([leesDubbelKoppen]). Alleen een toets geeft een andere.
  final DubbelKop Function(String pad) lezer;

  /// Heeft het nummer op dit pad nog geen schone cd (`heeftSchoneCd`)? Dan komt een cd-kopie in _dubbel die al eens
  /// nagekeken was opnieuw aan de beurt: toen was het nummer misschien zelf nog een cd. Saber, 05-11-2026: "Ja,
  /// terugzetten" — 24 cd's in _dubbel hoorden bij een nummer zonder cd (Bruno Mars, Chris Isaak, Eric Clapton …).
  final bool Function(String anker)? cdNodig;

  /// Alleen kijken: zeggen wat er zou gebeuren, niets verplaatsen en niets onthouden (meten vóór het echt gebeurt).
  final bool droog;

  /// Per bestand wat er (zou) gebeuren.
  final void Function(String pad, String besluit)? bijBesluit;

  /// downloads.log: wat daar nog staat over een torrent die een nummer verving ([vinylUitLogboek]).
  final String? logboek;

  static final _vervangenDoorTorrent = RegExp(r'"(.+?) — (.+?)": vervangen door de kopie uit torrent "(.+)"\s*$');
  static final _diepteInNaam = RegExp(r'\b(16|24|32)[\s/_-]+(44|48|88|96|176|192|352|384)\b');

  /// Vandaag (26-10-2026) vervingen torrents cd's door vinylrips met alleen "[LP]" in hun naam, en dat herkende de app
  /// toen niet als vinyl. Wat [logboek] daarover nog weet, wordt alsnog onthouden — maar alleen als het bestand nog
  /// dezelfde diepte en frequentie heeft (anders werd het sindsdien vervangen), en nooit over een soort die je zelf
  /// koos. Geeft het aantal.
  int vinylUitLogboek() {
    final pad = logboek;
    if (pad == null) return 0;
    var n = 0;
    try {
      final f = File(pad);
      if (!f.existsSync()) return 0;
      for (final regel in f.readAsLinesSync()) {
        final m = _vervangenDoorTorrent.firstMatch(regel);
        if (m == null || !isVinylRip(m.group(3)!)) continue;
        final anker = nummerVan(m.group(1)!, m.group(2)!);
        if (anker == null || !File(anker).existsSync()) continue;
        final nu = soortVoor(anker);
        if (nu?.gekozen == true || nu?.soort == Kopiesoort.vinyl) continue;
        final d = _diepteInNaam.firstMatch(m.group(3)!);
        if (d != null) {
          final kop = readFlacTags(File(anker));
          final hz = int.parse(d.group(2)!);
          final kHz = (kop?.sampleRate ?? 0) ~/ 1000;
          if (kop == null || kop.bitsPerSample != int.parse(d.group(1)!) || kHz != hz) continue;
        }
        if (!droog) zetSoort(anker, Kopiesoort.vinyl);
        n++;
        log?.line('vinyl alsnog herkend uit downloads.log: ${m.group(1)} — ${m.group(2)} (${m.group(3)})');
      }
    } catch (_) {}
    return n;
  }

  /// De muziekmap (waar `_dubbel` in staat).
  final String wortel;

  /// Het nummer in de bibliotheek voor deze tags, of null (`LibraryStore.fileOfRecording`).
  final String? Function(String artiest, String titel, {int? seconden}) nummerVan;

  /// Na een ronde met iets teruggezet: de bibliotheek opnieuw inlezen.
  final Future<void> Function() klaar;

  /// Waar onthouden wordt wat er al nagekeken is: pad|grootte.
  final String bestand;
  final WarmLog? log;
  final Fingerprinter _fp;

  bool _bezig = false;

  Future<Set<String>> _gedaan() async {
    try {
      final f = File(bestand);
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is List ? {for (final x in j) '$x'} : {};
    } catch (_) {
      return {};
    }
  }

  /// Op naam én grootte: "01 - Hotel California.flac" stond al vijf keer in `_dubbel`, telkens een ander bestand, en op
  /// naam alleen werd zo'n nieuw nooit bekeken (26-12-2026).
  Future<String> _sleutel(File f) async {
    try {
      return '${f.path}|${await f.length()}';
    } catch (_) {
      return f.path; // net verdwenen: [_kijk] zegt wel wat er is
    }
  }

  Future<void> _bewaar(Set<String> gedaan) async {
    try {
      final f = File(bestand);
      await f.parent.create(recursive: true);
      await File('$bestand.tmp').writeAsString(jsonEncode(gedaan.toList()));
      await File('$bestand.tmp').rename(bestand);
    } catch (_) {}
  }

  /// Eén ronde over `_dubbel` (ook `_dubbel/binnengekomen`, niet `_dubbel/afgekeurd`: kapot is kapot).
  Future<Terugzetuitslag> ronde() async {
    if (_bezig) return (bekeken: 0, versies: 0, nummers: 0, bleven: 0);
    _bezig = true;
    var bekeken = 0, alsVersie = 0, alsNummer = 0, bleven = 0;
    try {
      final sep = Platform.pathSeparator;
      final dubbel = Directory('$wortel$sep$parkeerMap');
      if (!await dubbel.exists()) return (bekeken: 0, versies: 0, nummers: 0, bleven: 0);
      vinylUitLogboek();
      final gedaan = await _gedaan();
      final kapot = '$sep$parkeerAfgekeurd$sep'.toLowerCase();
      final klok = Stopwatch()..start();
      // Eerst alleen de lijst. De kop van een al nagekeken bestand ([_isCdKop]) werd hier in de lijstopbouw gelezen,
      // synchroon en voor elk bestand in één adem; nu per bestand in de lus, met [adem] ertussen.
      final bestanden = <File>[
        await for (final e in dubbel.list(recursive: true, followLinks: false))
          if (e is File && isVerliesvrij(soortVan(e.path)) && !e.path.toLowerCase().contains(kapot)) e,
      ];
      // Kop en tags van een draaiende schijf: op een eigen draad ([leesDubbelKoppen]; Saber, 08-12-2026: "app stottert").
      final koppen = await leesDubbelKoppen([for (final f in bestanden) f.path], lezer: lezer);
      // Wat hier per bestand overblijft (het nummer zoeken in de bibliotheek), zonder echte `await` ertussen voor een al
      // nagekeken bestand: zonder ademen werd dit 10 minuten na elke start één blok van 7–10 s (Saber, 03-12-2026:
      // "bevriest"). Zie adem.dart.
      final adem = Ademhaling();
      for (final f in bestanden) {
        await adem.adem();
        final kop = koppen[f.path] ?? (cd: false, tags: null, fout: 'niet gelezen');
        final sleutel = await _sleutel(f);
        // Wat een oudere versie noteerde (enkel het pad), geldt voor het bestand dat er nu staat.
        if (!droog && gedaan.remove(f.path)) gedaan.add(sleutel);
        final herkans = gedaan.contains(sleutel) || gedaan.contains(f.path);
        // Een cd krijgt zijn tweede kans bij elke start ([cdNodig]), een bewezen plaat of studio één keer — en van wat
        // niet bewezen is, wordt het nummer niet eens gezocht.
        Kopiesoort? bewezen;
        if (herkans && kop.cd && cdNodig == null) continue;
        if (herkans && !kop.cd) {
          if (gedaan.contains('$sleutel|2')) continue;
          if (!droog) gedaan.add('$sleutel|2');
          bewezen = _bewezenSoort(f.path);
          if (bewezen == null) continue;
        }
        final uit = await _kijk(f, kop, herkans: herkans, bewezen: bewezen);
        if (uit == 'al nagekeken') continue;
        bekeken++;
        bijBesluit?.call(f.path, uit);
        if (droog) {
          if (!uit.startsWith('zou ')) {
            bleven++;
          } else if (uit.startsWith('zou het nummer')) {
            alsNummer++;
          } else {
            alsVersie++;
          }
          continue;
        }
        gedaan.add(sleutel);
        switch (uit) {
          case 'versie':
            alsVersie++;
          case 'nummer':
            alsNummer++;
          default:
            bleven++;
        }
        if (bekeken % 20 == 0) await _bewaar(gedaan);
      }
      if (!droog) await _bewaar(gedaan);
      if (!droog && alsVersie + alsNummer > 0) await klaar();
      log?.line('_dubbel nagekeken: $bekeken bekeken, $alsVersie als versie terug, $alsNummer weer het nummer, '
          '$bleven bleven staan — ${bestanden.length} bestanden in ${(klok.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
          'langste stuk zonder ademen ${adem.langsteMs} ms');
      return (bekeken: bekeken, versies: alsVersie, nummers: alsNummer, bleven: bleven);
    } finally {
      _bezig = false;
    }
  }

  /// Vinyl als [pad] gemeten van een plaat komt, studio als hij gemeten echte hi-res is, anders null.
  Kopiesoort? _bewezenSoort(String pad) => bekendeDraai?.call(pad)?.soort == Draaisoort.plaat
      ? Kopiesoort.vinyl
      : soortbewijsVoor(pad, Kopiesoort.studio).stand == Bewijsstand.bewezen
          ? Kopiesoort.studio
          : null;

  /// Heeft het nummer [anker] geen kopie (meer) van [soort]?
  bool _mistSoort(String anker, Kopiesoort? soort) =>
      soort != null &&
      (soortVoor(anker)?.soort ?? versies.groep(anker)?.soort) != soort &&
      !versies.versiesVan(anker).any((v) => v.soort == soort);

  /// Een plaat en een studiokopie lopen niet even snel, en dan haalt dezelfde opname de 0,90 niet: Hotel California
  /// 0,85, In The Closet 0,88 (26-12-2026). De draaitafelproef legt de kopie minutenlang op je cd; lukt dat, dan is het
  /// dezelfde opname — een andere is niet te meten.
  Future<bool> _zelfdeVolgensProef(String anker, String pad, double score) async {
    final proef = draaiVan, cd = digitaleReferentie(anker);
    return score >= kCdMasteringVanaf && proef != null && cd != null && await proef(cd, pad) != null;
  }

  /// Wat er met [f] gebeurde: 'versie', 'nummer', of waarom hij bleef. [kop]: zijn kop en tags, vooraf gelezen
  /// ([leesDubbelKoppen]). [herkans]: al eens nagekeken; alleen opnieuw als het nummer nog een cd nodig heeft
  /// ([cdNodig]) of de [bewezen] soort van deze kopie mist ([_mistSoort]), anders 'al nagekeken'.
  Future<String> _kijk(File f, DubbelKop kop, {bool herkans = false, Kopiesoort? bewezen}) async {
    try {
      // Nep (opgeschaald, uit een mp3) komt niet terug.
      if (gemeten(f.path)?.isNep ?? false) return herkans ? 'al nagekeken' : 'nep';
      if (kop.fout case final fout?) {
        log?.line('_dubbel: ${f.path} — $fout');
        return 'fout';
      }
      final tags = kop.tags;
      if (tags == null || tags.title.trim().isEmpty) return herkans ? 'al nagekeken' : 'geen tags';
      final anker = nummerVan(tags.artist, tags.title, seconden: tags.seconds) ??
          nummerVan(tags.artist, tags.title);
      if (anker == null || !File(anker).existsSync()) return herkans ? 'al nagekeken' : 'geen nummer';
      if (herkans && !(kop.cd ? cdNodig?.call(anker) ?? false : _mistSoort(anker, bewezen))) return 'al nagekeken';
      final a = await _fp.of(anker), b = await _fp.of(f.path);
      if (a == null || b == null || a.raw.isEmpty || b.raw.isEmpty) return 'geen vingerafdruk';
      final score = similarity(a.raw, b.raw, maxOffset: 120);
      // Een cd voor een nummer dat nog geen cd heeft, mag ook een andere mastering zijn als hij even lang is
      // ([cdAlsVersieGoed]; Saber, 05-11-2026: "Bewaren vanaf 0,80, lengte ±3 s").
      final goed = kop.cd && (cdNodig?.call(anker) ?? false)
          ? cdAlsVersieGoed(score, lengte: looptijdInSeconden(f), seconden: looptijdInSeconden(File(anker)))
          : score >= maybeSameRecordingScore;
      if (!goed && !await _zelfdeVolgensProef(anker, f.path, score)) {
        return 'andere opname (${score.toStringAsFixed(2)})';
      }
      // Alleen de bestandsnaam als bron: de mappen erboven ("D:\Flac music 2024\…\_dubbel") zeggen niets over de persing.
      // Wat de nultoets als je cd zag (bewerkt, of gedecodeerd), komt niet terug als eigen soort ([isNulTweeling]).
      await bereidNultoets(f.path, anker);
      await merkVinylspoor(f.path, anker, f.uri.pathSegments.last);
      var plan = versieplanVoor(f, anker, f.uri.pathSegments.last);
      if (!plan.isVersie) return 'dezelfde versie';
      if (soortNietMeer(anker, plan.soort)) return 'je gooide deze versie weg';
      // Wie hoger staat dan het nummer en tóch in _dubbel belandde, verloor met een reden — een "studiokopie" die van een
      // cd verloor, was opgeschaald (gemeten 26-10-2026: 18 van zulke in _dubbel). Die komt niet terug. Behalve tegenover
      // een vinylrip: die won alleen op zijn 24 bit, en de vaste volgorde is studio > cd > vinyl. Een cd mag dan weer het
      // nummer worden; een studiokopie alleen als de meting zegt dat hij echt is.
      final soort = plan.soort, ankerSoort = plan.ankerSoort;
      if (soort != null && ankerSoort != null && soortRang(soort) < soortRang(ankerSoort)) {
        final echt = gemeten(f.path) != null && !gemeten(f.path)!.isNep;
        final mag = ankerSoort == Kopiesoort.vinyl && (soort == Kopiesoort.cd || echt);
        if (!mag) return 'verloor eerder (${soort.name} tegen ${ankerSoort.name})';
      }
      plan = Versieplan(
          besluit: plan.besluit,
          anker: plan.anker,
          soort: plan.soort,
          persing: plan.persing,
          bron: '_dubbel',
          ankerSoort: plan.ankerSoort,
          ankerPersing: plan.ankerPersing,
          vervangt: plan.vervangt);
      if (droog) {
        return 'zou ${plan.besluit == Versiebesluit.ankerOpzij ? 'het nummer worden' : plan.besluit == Versiebesluit.vervangVersie ? 'een versie vervangen' : 'een versie worden'}: '
            '${plan.soort?.name} ${plan.persing} naast ${plan.ankerSoort?.name} (vingerafdruk ${score.toStringAsFixed(2)}) — $anker';
      }
      final uit = await bergOpAlsVersie(f, plan,
          root: wortel, tags: TrackTags(title: tags.title, artist: tags.artist, album: tags.album, trackNo: tags.trackNo),
          laatVerliezerStaan: true);
      if (uit == null || uit.verloor) return 'niet beter dan de versie die er al is';
      log?.line('_dubbel: ${tags.artist} — ${tags.title}: ${uit.werdAnker ? 'weer het nummer' : 'als versie terug'} '
          '(${plan.soort?.name}${plan.persing.isEmpty ? '' : ' ${plan.persing}'}, vingerafdruk ${score.toStringAsFixed(2)})');
      return uit.werdAnker ? 'nummer' : 'versie';
    } catch (e) {
      log?.line('_dubbel: ${f.path} — $e');
      return 'fout';
    }
  }
}
