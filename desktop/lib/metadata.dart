import 'dart:async';

import 'package:http/http.dart' as http;

import 'audiodb.dart';
import 'deezerbaan.dart';
import 'discogs.dart';
import 'editions.dart';
import 'enrichment.dart' show zonderEditie, zonderGastTitel;
import 'json_body.dart';
import 'musicbrainz.dart';
import 'organize.dart' show artistKey, normKey, zonderBeeld;
import 'settings.dart';
import 'voorrang.dart';

/// One candidate release/track from a metadata provider — used by the manual
/// "correct metadata" editor to fix a wrong cover/artist/title.
class MetaResult {
  final String title; // track title (single) or album title
  final String artist;
  final String album;
  final String? coverUrl;

  /// The Discogs release this candidate IS, when it came from Discogs. Picking a release in the
  /// editor used to change only the name and the front cover — the app then went off and chose its
  /// own edition for everything else, so the back cover and the disc never followed.
  final int? releaseId;

  /// The MusicBrainz release this candidate IS, when it came from there. Kept separately from
  /// [releaseId] rather than replacing it: an MBID is a string and a Discogs id is a number, and
  /// pins already written to disk as numbers have to keep working.
  final String? mbid;

  /// Het album bij TheAudioDB, als de regel daarvandaan komt. Geen persing: TheAudioDB kent er geen,
  /// dus zet kiezen ook niets vast — wel de naam, en de hoes in hoge resolutie.
  final String? audioDbId;

  /// What this pressing IS, in one line: "CD · Europe · 19439937972 · 2021". Five results reading
  /// "30 — Adele" and nothing else give you nothing to choose between.
  final String? detail;

  /// De scan die BEWAARD wordt als je deze regel kiest, tegenover [coverUrl] die alleen de rij van
  /// 44 punten vult.
  ///
  /// Die twee liepen door elkaar. Het Cover Art Archive werd om `front-500` gevraagd, dat plaatje
  /// vulde de lijst én werd bij het kiezen als hoes van het album weggeschreven. Vijfhonderd pixels
  /// is ruim voor een rij en zichtbaar zacht zodra een hoes een scherm vult — en het is nergens voor
  /// nodig, want hetzelfde archief levert 1200.
  ///
  /// Nu vraagt de lijst 250 (genoeg voor 44 punten, vier keer minder verkeer over vijfentwintig
  /// rijen) en het bewaren 1200. Leeg betekent: dezelfde als [coverUrl].
  final String? coverFullUrl;

  /// Is [coverUrl] in werkelijkheid een MINIATUUR van 150 pixels?
  ///
  /// De persingenlijst van Discogs geeft per rij alleen een `uri150`. Die is prima voor de rij van
  /// 44 punten en rampzalig als hoes: hij zou als `correctedCover` weggeschreven worden — de hoogste
  /// voorrang die er is, bewaard op schijf, en bij elke start weer teruggeladen. Een hoes van 150
  /// pixels op een scherm dat er 1200 vraagt.
  ///
  /// Staat dit aan, dan geeft [bewaarCover] niets terug en haalt de kiezer eerst de volle scan op.
  /// Zie `MetadataSearch.volleHoes`.
  final bool coverIsMiniatuur;

  /// De scan om te bewaren, met [coverUrl] als terugval — maar nooit een miniatuur.
  String? get bewaarCover => coverFullUrl ?? (coverIsMiniatuur ? null : coverUrl);

  const MetaResult({
    required this.title,
    required this.artist,
    required this.album,
    this.coverUrl,
    this.coverFullUrl,
    this.releaseId,
    this.mbid,
    this.audioDbId,
    this.detail,
    this.coverIsMiniatuur = false,
    this.studioalbum = false,
    this.soort = '',
    this.jaar,
  });

  /// Wat voor plaat het is, in een woord ("Studioalbum", "Single", "Live", "Verzamelaar") — zie [soortVan]. Leeg:
  /// onbekend.
  final String soort;

  /// Het jaar van deze persing, als de bron het zegt.
  final int? jaar;

  /// Het studioalbum van de artiest zelf (MusicBrainz: een Album zonder bijsoort) — geen single, live-plaat of
  /// verzamelaar. Zie [studioVoorop].
  final bool studioalbum;
}

/// De studioalbums bovenaan, verder in dezelfde volgorde — voor "Uitgave kiezen…" bij een los nummer.
///
/// **Waarom (radiotest van 23-10-2026).** Bij Bryan Adams — Summer Of '69 stonden bovenaan de 7"-single, Greatest
/// Hits Live en Live at Slane Castle; Reckless moest je zelf zoeken. Saber vroeg of hij de uitgave zelf kan kiezen: dan
/// hoort het oorspronkelijke album vooraan.
///
/// En het oorspronkelijke album vóór een deluxe of remaster ([isEditie]) — Saber, 23-10-2026: "Het oorspronkelijke
/// album".
List<MetaResult> studioVoorop(List<MetaResult> r) => [
      for (final m in r)
        if (m.studioalbum && !isEditie(m.album)) m,
      for (final m in r)
        if (m.studioalbum && isEditie(m.album)) m,
      for (final m in r)
        if (!m.studioalbum) m,
    ];

/// Eén rij per plaat uit de opnames van een nummer ([found], van MusicBrainz), hoogstens [max]: eerst de studioalbums
/// van [artiest] zelf, het oorspronkelijke vooraan; dan de rest in de volgorde van MusicBrainz.
///
/// One row per RECORD, not per pressing. "Porselein" sits on sixteen releases of which fifteen are compilations, and
/// listing them all buries the one album somebody wanted under a greatest-hits pile.
///
/// **Waarom zo (controle van 23-10-2026, live tegen MusicBrainz).**
/// - Eerst de studioalbums van ALLE opnames: MusicBrainz gaf bij Summer Of '69 eerst een rij live-opnames, en die
///   vulden de twaalf plaatsen voor Reckless aan de beurt kwam.
/// - Het oorspronkelijke album eerst, op het jaar van de plaat zelf ([albumDatum]: titel → eerste uitgave volgens
///   MusicBrainz, uit [MusicBrainzService.studioalbumsVan]). Bij Luka stond de heropname op Close-Up, Volume 2 (2010) boven
///   Solitude Standing (1987), en de app stelde die ook voor. De datum van de opname helpt daar niet: de zoekvraag gaf
///   alleen een geremasterde opname van Solitude Standing terug (eerste datum 2021), en bij Summer Of '69 alleen
///   opnames van 2013 en later.
/// - Van de artiest zelf: "A Piano Strings Tribute to Billy Joel" (van "Billy Joel Tribute Band") is een studioalbum,
///   maar niet het zijne. "Ellie Goulding & Juice WRLD" is wel van haar.
/// - Het jaar: dat van de plaat zelf, anders de vroegste persing met die naam en soort, anders de eerste datum van de
///   opname. Anders stond er "Reckless 2014" en "52nd Street 1998", jaren van een heruitgave.
/// - Dezelfde plaat één keer, ook met andere leestekens ("Of Zo…" en "Of zo...").
List<MetaResult> platenVanOpnames(List<MbRecording> found,
    {String artiest = '', int max = 12, Map<String, String> albumDatum = const {}}) {
  String kaal(String s) => normKey(s).replaceAll(RegExp(r'[^a-z0-9]'), '');
  final wie = artistKey(artiest);
  final samen = RegExp(r' (&|and|feat\.?|featuring|ft\.?|with|x|vs\.?|/|\+) |, ', caseSensitive: false);
  bool zelfde(String naam) {
    final k = artistKey(naam);
    if (k.isEmpty || k == wie || wie.startsWith('$k ')) return true;
    // Langer dan de artiest: alleen als het een samenwerking is ("Ellie Goulding & Juice WRLD"), geen andere naam die
    // zo begint ("Billy Joel Tribute Band").
    return k.startsWith('$wie ') && samen.hasMatch(naam);
  }

  bool eigen(MbRecording rec, MbRecordingRelease rel) =>
      wie.isEmpty || (zelfde(rec.artist) && (rel.artiest.isEmpty || zelfde(rel.artiest)));
  final groep = {for (final e in albumDatum.entries) kaal(e.key): e.value};

  // Officieel: een bootleg ("Hot Night In Charlotte") is geen studioalbum, ook als MusicBrainz hem Album noemt.
  bool studio(MbRecording rec, MbRecordingRelease rel) =>
      rel.isStudioAlbum && (rel.status.isEmpty || rel.status == 'Official') && eigen(rec, rel);
  final vroegst = <String, String>{};
  for (final rec in found) {
    for (final rel in rec.releases) {
      if (rel.date.isEmpty) continue;
      final k = '${rel.primaryType}|${kaal(rel.title)}';
      final d = vroegst[k];
      if (d == null || rel.date.compareTo(d) < 0) vroegst[k] = rel.date;
    }
  }
  String plaatDatum(MbRecording rec, MbRecordingRelease rel) {
    final g = rel.primaryType == 'Album' ? groep[kaal(rel.title)] : null;
    if (g != null && g.isNotEmpty) return g;
    return vroegst['${rel.primaryType}|${kaal(rel.title)}'] ?? (rel.date.isNotEmpty ? rel.date : rec.firstReleaseDate);
  }

  String jaarVan(String d) => d.length >= 4 ? d.substring(0, 4) : '9999';
  var plek = 0;
  final studioParen = [
    for (final rec in found)
      for (final rel in rec.releases)
        if (studio(rec, rel)) (rec: rec, rel: rel, plek: plek++),
  ];
  // Bij een gelijk jaar de volledige datum als beide die kennen (Lights, februari 2010, vóór de heruitgave Bright Lights
  // van november), anders de volgorde van MusicBrainz ([plek]): sort is niet stabiel.
  studioParen.sort((a, b) {
    final da = plaatDatum(a.rec, a.rel), db = plaatDatum(b.rec, b.rel);
    final p = jaarVan(da).compareTo(jaarVan(db));
    if (p != 0) return p;
    if (da.length >= 7 && db.length >= 7 && da != db) return da.compareTo(db);
    return a.plek.compareTo(b.plek);
  });
  final paren = [
    for (final p in studioParen) (rec: p.rec, rel: p.rel, studio: true),
    for (final rec in found)
      for (final rel in rec.releases)
        if (!studio(rec, rel)) (rec: rec, rel: rel, studio: false),
  ];
  final out = <MetaResult>[];
  final gehad = <String>{};
  for (final (:rec, :rel, :studio) in paren) {
    final k = kaal(rel.title);
    if (!gehad.add(k.isNotEmpty ? k : rel.title.toLowerCase())) continue;
    final d = plaatDatum(rec, rel);
    out.add(MetaResult(
      title: rel.title,
      artist: rec.artist,
      album: rel.title,
      coverUrl: 'https://coverartarchive.org/release/${rel.mbid}/front-250',
      coverFullUrl: 'https://coverartarchive.org/release/${rel.mbid}/front-1200',
      mbid: rel.mbid,
      detail: MetadataSearch._because(rec.title, rel.isCompilation ? 'verzamelaar' : null),
      studioalbum: studio,
      soort: soortVan(rel),
      jaar: d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null,
    ));
    // Enough to find the record without turning the dialog into a discography.
    if (out.length >= max) break;
  }
  return out;
}

/// Eén plaat in "Staat ook op…": haar naam, soort en jaar, de MusicBrainz-id's van de plaat ([groep]) en van de persing
/// om op vast te zetten ([uitgave]), en de edities waarin ze óók bestaat ("Special Edition").
class Plaatregel {
  const Plaatregel({
    required this.titel,
    required this.soort,
    this.jaar,
    this.groep = '',
    this.uitgave = '',
    this.edities = const [],
    this.artiest = '',
    this.seconden = const {},
  });

  final String titel, soort, groep, uitgave, artiest;

  /// Hoe lang het nummer op deze plaat duurt, voor zover bekend: soms staan er twee versies op.
  final Set<int> seconden;
  final int? jaar;
  final List<String> edities;

  /// De hoes van de plaat bij het Cover Art Archive. Die van de releasegroep eerst: een losse persing heeft er vaak
  /// geen, en dan laadde er niets (Saber, 23-10-2026).
  String hoes({bool groot = false}) {
    final maat = groot ? 'front-1200' : 'front-250';
    return groep.isNotEmpty
        ? 'https://coverartarchive.org/release-group/$groep/$maat'
        : 'https://coverartarchive.org/release/$uitgave/$maat';
  }

  @override
  String toString() => '$titel ($soort${jaar == null ? '' : ', $jaar'}${edities.isEmpty ? '' : '; ook ${edities.join(', ')}'})';
}

/// Wat [MetadataSearch.staatOokOp] vond, en of MusicBrainz op alles antwoordde.
typedef StaatOokOp = ({List<Plaatregel> platen, bool volledig});

/// De soorten die "Staat ook op…" toont, in deze volgorde — Saber, 23-10-2026: studioalbums, singles en ep's, en
/// verzamelaars; geen live-platen en geen soundtracks.
const kStaatOokOpSoorten = {'Studioalbum': 0, 'EP': 1, 'Single': 2, 'Verzamelaar': 3};

/// Is [a] hetzelfde nummer als [b] — ook met of zonder gast ("(feat. Selena Gomez)") en editie ("(2009 Remaster)")?
bool zelfdeNummer(String a, String b) {
  Set<String> vormen(String t) {
    final g = zonderGastTitel(t);
    String kaal(String s) => normKey(s).replaceAll(RegExp(r'[^a-z0-9]'), '');
    return {kaal(t), kaal(g), kaal(zonderEditie(t)), kaal(zonderEditie(g))}..remove('');
  }

  return vormen(a).any(vormen(b).contains);
}

/// "Staat ook op…": één regel per plaat waarop [titel] van [artiest] staat, uit de opnames van MusicBrainz ([found]).
/// [groepen]: de studioalbums van de artiest op hun id (naam en eerste datum), voor de naam en het jaar van de plaat zelf.
///
/// **Waarom zo (Saber, 23-10-2026).** Bij "We Don't Talk Anymore (feat. Selena Gomez)" stond er één plaat: de titel werd
/// letterlijk vergeleken, en bij MusicBrainz heet het nummer zonder gast. Zijn keuzes: studioalbums, singles en ep's, en
/// verzamelaars ([kStaatOokOpSoorten]); één regel per plaat, met de edities erachter.
List<Plaatregel> platenVoorStaatOokOp(List<MbRecording> found,
    {required String artiest, required String titel, Map<String, ({String titel, String datum})> groepen = const {}}) {
  String kaal(String s) => normKey(s).replaceAll(RegExp(r'[^a-z0-9]'), '');
  // De naam van een persing zonder editie en zonder gast: "We Don't Talk Anymore (f. Selena Gomez)" en "Nine Track
  // Mind (Special Edition)" zijn "We Don't Talk Anymore" en "Nine Track Mind".
  String kern(String t) => zonderEditie(zonderGastTitel(t)).trim();
  final wie = artistKey(artiest);
  // Eerst per plaat van MusicBrainz (de releasegroep), zodat alle persingen bij elkaar staan.
  final perGroep =
      <String, ({String soort, List<MbRecordingRelease> persingen, String artiest, Set<int> seconden})>{};
  for (final rec in found) {
    if (!zelfdeNummer(rec.title, titel)) continue;
    // De opname van de artiest zelf (ook op een verzamelaar van anderen), geen cover: "Billy Joel Tribute Band".
    // Wel als gast: het bekendste Street Life van Randy Crawford is van The Crusaders (Saber, 01-01-2027).
    final k = artistKey(rec.artist);
    if (wie.isNotEmpty &&
        k != wie &&
        !wie.startsWith('$k ') &&
        !rec.artiesten.any((a) => artistKey(a) == wie)) {
      continue;
    }
    for (final rel in rec.releases) {
      final soort = soortVan(rel);
      if (!kStaatOokOpSoorten.containsKey(soort)) continue;
      final g = perGroep['$soort|${rel.groep.isNotEmpty ? rel.groep : 'r:${rel.mbid}'}'] ??=
          (
        soort: soort,
        persingen: <MbRecordingRelease>[],
        artiest: rel.artiest.isNotEmpty ? rel.artiest : rec.artist,
        seconden: <int>{},
      );
      if (rec.seconds > 0) g.seconden.add(rec.seconds);
      if (g.persingen.every((p) => p.mbid != rel.mbid)) g.persingen.add(rel);
    }
  }
  // Dan samen op naam: MusicBrainz maakt van "Nine Track Mind (Special Edition)" soms een eigen plaat.
  String naamVan(String groep, List<MbRecordingRelease> ps) {
    final g = groepen[groep];
    if (g != null) return kern(g.titel);
    final namen = [for (final p in ps) kern(p.title)]..sort((a, b) => a.length.compareTo(b.length));
    return namen.first;
  }

  final bundels = <String,
      ({String titel, String soort, List<MbRecordingRelease> persingen, String artiest, Set<int> seconden})>{};
  for (final e in perGroep.entries) {
    final groep = e.value.persingen.first.groep;
    final naam = naamVan(groep, e.value.persingen);
    if (naam.isEmpty) continue;
    final b = bundels['${e.value.soort}|${kaal(naam)}'] ??=
        (
      titel: naam,
      soort: e.value.soort,
      persingen: <MbRecordingRelease>[],
      artiest: e.value.artiest,
      seconden: <int>{},
    );
    b.persingen.addAll(e.value.persingen);
    b.seconden.addAll(e.value.seconden);
  }
  final uit = <Plaatregel>[];
  for (final b in bundels.values) {
    String datum(MbRecordingRelease r) => groepen[r.groep]?.datum ?? r.date;
    final op = [...b.persingen]..sort((x, y) {
        final dx = datum(x), dy = datum(y);
        return dx.isEmpty ? 1 : (dy.isEmpty ? -1 : dx.compareTo(dy));
      });
    // Het origineel: een persing die zo heet, zonder editie of gast; de vroegste. Daarop wordt vastgezet, en zijn jaar
    // is dat van de plaat — niet dat van een "Special Edition" die eerder gedateerd is.
    final origineel = op.firstWhere((r) => kaal(zonderGastTitel(r.title)) == kaal(b.titel), orElse: () => op.first);
    final d = datum(origineel).length >= 4
        ? datum(origineel)
        : op.map(datum).firstWhere((x) => x.length >= 4, orElse: () => '');
    final edities = <String>{};
    for (final r in op) {
      final n = zonderGastTitel(r.title).trim();
      if (kaal(n) == kaal(b.titel)) continue;
      var rest = n.toLowerCase().startsWith(b.titel.toLowerCase()) ? n.substring(b.titel.length) : n;
      rest = rest.replaceAll(RegExp(r'^[\s\-–:(\[]+|[\s)\]]+$'), '').trim();
      // Een gast is geen editie: "f. Selena Gomez".
      if (RegExp(r'^(f|ft|feat|featuring|with)\.?\s', caseSensitive: false).hasMatch(rest)) continue;
      if (rest.isNotEmpty && kaal(rest) != kaal(b.titel)) edities.add(rest);
    }
    uit.add(Plaatregel(
      titel: b.titel,
      soort: b.soort,
      jaar: d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null,
      groep: origineel.groep,
      uitgave: origineel.mbid,
      edities: edities.toList(),
      artiest: b.artiest,
      seconden: b.seconden,
    ));
  }
  uit.sort((a, b) {
    final s = kStaatOokOpSoorten[a.soort]!.compareTo(kStaatOokOpSoorten[b.soort]!);
    if (s != 0) return s;
    // Van Street Life zijn er tachtig verzamelaars, en een handvol is van Randy Crawford zelf.
    if (a.soort == 'Verzamelaar') {
      int vreemd(Plaatregel p) => artistKey(p.artiest) == wie ? 0 : 1;
      final v = vreemd(a).compareTo(vreemd(b));
      if (v != 0) return v;
    }
    final j = (a.jaar ?? 9999).compareTo(b.jaar ?? 9999);
    return j != 0 ? j : a.titel.compareTo(b.titel);
  });
  return uit;
}

/// Wat voor plaat [r] is, in één woord voor "Staat ook op…": Studioalbum, Single, EP, Live, Verzamelaar, Soundtrack.
String soortVan(MbRecordingRelease r) {
  if (r.secondaryTypes.contains('Live')) return 'Live';
  if (r.isCompilation || r.artiest.toLowerCase().contains('various artists')) return 'Verzamelaar';
  if (r.secondaryTypes.contains('Soundtrack')) return 'Soundtrack';
  return switch (r.primaryType) {
    'Album' => r.status.isNotEmpty && r.status != 'Official' ? 'Bootleg' : 'Studioalbum',
    'Single' => 'Single',
    'EP' => 'EP',
    _ => r.primaryType,
  };
}

/// Searches Deezer / Discogs / MusicBrainz for correct metadata + cover art.
class MetadataSearch {
  final AppSettings settings;
  MetadataSearch(this.settings, {AudioDbService? audiodb}) : _adb = audiodb;

  final AudioDbService? _adb;
  AudioDbService get _audiodb => _adb ?? AudioDbService(settings);

  static const _ua = 'DebridMusic/0.1 ( https://github.com/sabair24/Debrid-music-app )';

  /// Het token gaat als KOP mee, nooit in het adres. Een adres belandt in logboeken, proxy's en
  /// foutmeldingen — een `ClientException` noemt het hele adres, token incluis — en een kop niet.
  /// Tot 05-10-2026 waren de zoeklijst en de liedjesvraag hieronder de enige twee vragen in de app
  /// die het token in de query zetten; `DiscogsService` en de verbindingstoets deden het al zo.
  Map<String, String> get _discogsKoppen => {
        'User-Agent': _ua,
        'Authorization': 'Discogs token=${settings.discogsToken.trim()}',
      };

  /// "Alles" staat vooraan, en dat is de belangrijkste wijziging aan dit venster.
  ///
  /// Eén bron per keer betekende dat je zelf moest weten wélke bron jouw persing kent — en dat is
  /// precies de kennis die je niet hebt als je een correctie zoekt. Discogs kent de persingen,
  /// MusicBrainz kent de uitgaven, Deezer kent de populaire namen; ze samen bevragen kost één
  /// zoekopdracht in plaats van drie, en de lijst is de vereniging van wat ze weten.
  ///
  /// **TheAudioDB erbij op 04-10-2026**, op vraag van Saber: *"waar is the audiodb eigenlijk ?? ik wil
  /// daar ook alles kunnen selecteren"*. Vóór Deezer: TheAudioDB kent ook geen persingen, maar wel
  /// hoezen tot 2160×2160 — scherper dan wat Deezer of Discogs hier leveren.
  static const providers = ['Alles', 'Discogs', 'MusicBrainz', 'TheAudioDB', 'Deezer'];

  /// [track] true searches individual tracks (for a single), false searches albums.
  ///
  /// For an album the query is ALSO tried as a song title, and each hit comes back as the record it
  /// is on. That is the thing Discogs does and this did not: typing "Yasmine porselein" found
  /// nothing, because there is no release by that name — the song is track four of *Prêt-à-porter*.
  /// Knowing a song and wanting the album is at least as common as the other way round.
  ///
  /// Album hits come first and the song-derived ones after, so a query that really is an album title
  /// is not pushed down the list by them. Each of those says which song put it there, because
  /// "Prêt-à-porter" appearing under a search for "porselein" is otherwise a mystery.
  /// [artist] en [album] zijn wat er in de twee velden bovenaan het venster staat, als die er zijn.
  ///
  /// **Waarom die apart meekomen en niet als één zoekregel.** Discogs en MusicBrainz kunnen allebei
  /// op artiest én titel zoeken, en dat is een heel ander soort vraag dan één string over beide
  /// velden gooien: "Michael Jackson Thriller" als vrije tekst haalt documentaires en tributes
  /// binnen, `artist=Michael Jackson&release_title=Thriller` niet. Precies dat verschil is waarom
  /// deze lijst te kort en te scheef was.
  /// De tracklijst van één gevonden persing, opgehaald wanneer je hem openklapt.
  ///
  /// **Gevraagd op 05-09-2026.** Saber, over "Metadata corrigeren": *"moet ik ook op voorhand de
  /// uitgavens kunnen openklappen, zodanig dat ik kan zien of de versies die ik staan heb er ook in
  /// staan om zo fouten te vermijden"*. Het venster toonde per regel alleen formaat, land,
  /// catalogusnummer en jaar — genoeg om persingen uit elkaar te houden, niet genoeg om te zien of
  /// JOUW nummers erop staan. En dat laatste is waarvoor je een persing kiest: *Gorillaz &
  /// G-Sides* heeft persingen met en zonder de B-kanten, en de verkeerde kiezen zet je halve plaat
  /// onder "Niet op deze uitgave".
  ///
  /// Per regel opgehaald en pas bij het openklappen — niet vooraf voor alle regels. Een zoekactie
  /// levert er tientallen, en dat zouden tientallen aanroepen zijn voor iets wat je meestal maar bij
  /// twee of drie wilt weten.
  ///
  /// Leeg betekent: deze bron kent geen tracklijst voor deze regel. Deezer geeft er nooit een, want
  /// die kent geen persingen — dat is dezelfde reden waarom "Alles" de standaardbron is.
  /// **Een MISLUKTE opvraging is geen lege tracklijst**, en dat verschil telt hier zwaarder dan
  /// gewoonlijk. "Deze uitgave heeft geen tracklijst" leest als een eigenschap van de persing en is
  /// een reden om hem NIET te kiezen; "de bron antwoordde niet" is een reden om het opnieuw te
  /// proberen. Bij het uitproberen kwamen allebei voor — MusicBrainz geeft na te snel achter elkaar
  /// vragen een tijdje niets terug — dus gooit dit een fout in plaats van stilletjes leeg te zijn.
  Future<List<ChoiceTrack>> tracklistVan(MetaResult m) async {
    if (m.releaseId != null) {
      final e = await DiscogsService(settings).release(m.releaseId!);
      if (e == null) throw StateError('Discogs gaf deze persing niet terug.');
      final lijst = e.beeldErbij ? zonderBeeld(e.tracklist, (x) => x.position) : e.tracklist;
      return [
        for (final t in lijst)
          if (t.title.trim().isNotEmpty)
            ChoiceTrack(t.position, t.title, t.seconds, artist: t.artists.join(', ')),
      ];
    }
    if (m.audioDbId != null) return _audiodb.nummers(m.audioDbId!);
    if (m.mbid != null) {
      final mb = MusicBrainzService();
      final r = await mb.release(m.mbid!);
      if (r == null) throw StateError('MusicBrainz gaf deze persing niet terug.');
      return mb.tracklistOf(r);
    }
    return const [];
  }

  /// [onDeel] krijgt bij "Alles" de lijst tot nu toe, telkens als er een bron klaar is — in dezelfde
  /// volgorde als het eindantwoord (Discogs voorop). Gemeten op 12-10-2026 met een lege cache:
  /// TheAudioDB 0,2 s, Deezer 0,3 s, MusicBrainz 1,3 s, Discogs 3,9 tot 5,5 s. Met alleen het
  /// eindantwoord stond er tot die laatste een molen over het hele venster, en als MusicBrainz' zoeken
  /// traag is (12 tot 18 s, zie [MusicBrainzService.editionChoices]) bepaalde dát de wachttijd.
  Future<List<MetaResult>> search(
    String provider,
    String query, {
    bool track = false,
    String artist = '',
    String album = '',
    void Function(List<MetaResult> totNu)? onDeel,
  }) async {
    if (provider == 'Alles') {
      // Alle drie tegelijk, niet na elkaar: ze wachten op verschillende servers en het duurt dus
      // zo lang als de traagste in plaats van zo lang als alle drie bij elkaar.
      //
      // Elk apart afgeschermd. Zonder dat zou één bron die een fout gooit — een verlopen
      // Discogs-token is het gewone geval — de andere twee meesleuren, en dan lijkt "Alles" minder
      // te kunnen dan elke bron los.
      Future<List<MetaResult>> veilig(String p) async {
        try {
          return await search(p, query, track: track, artist: artist, album: album);
        } catch (_) {
          return const [];
        }
      }

      const bronnen = ['Discogs', 'MusicBrainz', 'TheAudioDB', 'Deezer'];
      final alles = List<List<MetaResult>>.filled(bronnen.length, const []);
      // Discogs voorop, want dat is de bron die PERSINGEN kent — cd's, catalogusnummers, landen —
      // en dat is waar in dit venster op gekozen wordt. De andere twee vullen aan wat Discogs niet
      // heeft; dubbele persingen vallen weg in [_merged].
      // TheAudioDB vóór Deezer: zelfde soort regel (een album, geen persing), maar met de scherpere hoes.
      List<MetaResult> samen() => _merged(alles[0], [...alles[1], ...alles[2], ...alles[3]]);
      await Future.wait([
        for (var i = 0; i < bronnen.length; i++)
          veilig(bronnen[i]).then((l) {
            alles[i] = l;
            onDeel?.call(samen());
          }),
      ]);
      return samen();
    }
    if (query.trim().isEmpty && album.trim().isEmpty) return [];
    final direct = switch (provider) {
      'Discogs' => _discogs(query, artist: artist, album: album),
      'MusicBrainz' => _musicbrainz(query, artist: artist, album: album),
      // Een eigen arm. Zonder viel elke nieuwe bron stil in de Deezer-arm hieronder.
      'TheAudioDB' => _audioDb(query, artist: artist, album: album),
      _ => _deezer(query, track),
    };
    if (track) return direct;
    // Op album en op liedje TEGELIJK, niet na elkaar. Gemeten op 05-10-2026: "Alles" voor Oasis
    // stond 7 s te zoeken, en die tijd zat in vragen die op elkaar wachtten zonder dat het moest.
    final viaTrack = switch (provider) {
      'Discogs' => _discogsByTrack(query),
      'MusicBrainz' => _musicbrainzByTrack(query, bekendeArtiest: artist),
      // Zoeken op een liedje kan bij TheAudioDB alleen met de artiest erbij, en de gratis sleutel geeft
      // er één — dat voegt hier niets toe aan de albumtreffers.
      'TheAudioDB' => Future.value(const <MetaResult>[]),
      _ => _deezerByTrack(query),
    };
    try {
      final (op, via) = await (direct, viaTrack).wait;
      return _merged(op, via);
    } on ParallelWaitError<(List<MetaResult>?, List<MetaResult>?), (AsyncError?, AsyncError?)> catch (e) {
      // De fout van de bron zelf, niet die van het wachten: het venster toont hem als "Discogs gaf
      // een fout: …", en een verlopen token moet daar herkenbaar blijven.
      final fout = e.errors.$1 ?? e.errors.$2!;
      Error.throwWithStackTrace(fout.error, fout.stackTrace);
    }
  }

  /// Album hits first, song-derived after, and nothing twice.
  ///
  /// Keyed on the pressing where there is one and on artist+album otherwise: the same record found
  /// both ways is one row, and two different pressings of it stay two.
  static List<MetaResult> _merged(List<MetaResult> first, List<MetaResult> then) {
    final out = <MetaResult>[];
    final seen = <String>{};
    for (final m in [...first, ...then]) {
      final key = m.mbid ??
          m.releaseId?.toString() ??
          (m.audioDbId != null ? 'adb:${m.audioDbId}' : '${m.artist}|${m.album}'.toLowerCase());
      if (seen.add(key)) out.add(m);
    }
    return out;
  }

  /// TheAudioDB vraagt artiest én album, los. Staan die bovenaan het venster, dan zijn ze er; bij een
  /// single is het album leeg en is de zoekregel "Artiest Titel".
  Future<List<MetaResult>> _audioDb(String query, {String artist = '', String album = ''}) async {
    var wie = artist.trim();
    var wat = album.trim();
    final q = query.trim();
    if (wie.isEmpty) {
      final streep = q.indexOf(' - ');
      if (streep > 0) {
        wie = q.substring(0, streep).trim();
        wat = wat.isEmpty ? q.substring(streep + 3).trim() : wat;
      }
    }
    if (wat.isEmpty) {
      wat = wie.isNotEmpty && q.toLowerCase().startsWith(wie.toLowerCase()) ? q.substring(wie.length).trim() : q;
    }
    final albums = await _audiodb.zoek(wie, wat);
    return [for (final a in albums) audioDbRegel(a)];
  }

  /// Een TheAudioDB-album als regel. De bron staat vooraan op de regel, want TheAudioDB levert geen
  /// persing en zo zie je waarom deze regel geen land of catalogusnummer heeft.
  static MetaResult audioDbRegel(AudioDbAlbum a) => MetaResult(
        title: a.titel,
        artist: a.artiest,
        album: a.titel,
        coverUrl: a.besteHoes == null ? null : AudioDbAlbum.klein(a.besteHoes!),
        coverFullUrl: a.besteHoes,
        audioDbId: a.id,
        detail: [
          'TheAudioDB',
          if (a.regel.isNotEmpty) a.regel,
          if (a.hoesHQ != null) 'HQ-hoes',
        ].join(' · '),
      );

  /// De hoes op 1200 — zie [deezerHoes1200].
  static String? _groot(String? u) => u == null ? null : deezerHoes1200(u);

  Future<List<MetaResult>> _deezer(String query, bool track) async {
    final path = track ? 'search' : 'search/album';
    try {
      // Via de gedeelde rijbaan: hierbuiten telde dit niet mee in het budget dat de radio ook
      // gebruikt — zie `deezerbaan.dart`.
      final j = await DeezerBaan.haal('https://api.deezer.com/$path?q=${Uri.encodeComponent(query)}&limit=12');
      final data = (j?['data'] as List?) ?? const [];
      final out = <MetaResult>[];
      for (final e in data) {
        if (track) {
          final al = e['album'] as Map<String, dynamic>?;
          out.add(MetaResult(
            title: (e['title'] ?? '') as String,
            artist: (e['artist']?['name'] ?? '') as String,
            album: (al?['title'] ?? '') as String,
            coverUrl: _groot((al?['cover_xl'] ?? al?['cover_big']) as String?),
          ));
        } else {
          out.add(MetaResult(
            title: (e['title'] ?? '') as String,
            artist: (e['artist']?['name'] ?? '') as String,
            album: (e['title'] ?? '') as String,
            coverUrl: _groot((e['cover_xl'] ?? e['cover_big']) as String?),
          ));
        }
      }
      return out.where((m) => m.title.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  /// Elke persing die Discogs van deze plaat kent — niet de eerste twaalf zoekresultaten.
  ///
  /// **Waarom dit venster zo weinig cd's liet zien.** Het vroeg `database/search?q=...&per_page=12`.
  /// Dat is de zoeklijst, en die is op RELEVANTIE gesorteerd: voor *Thriller* levert dat vinyl,
  /// vinyl, een laserdisc en een vhs-documentaire — terwijl Discogs honderden persingen van die
  /// plaat heeft, cd's incluis. Twaalf van de honderden, en niet de twaalf waar je iets aan hebt.
  ///
  /// De uitgavekiezer had dit al opgelost, en de reden staat daar met zoveel woorden bij: Discogs
  /// heeft tweeëntwintig masters die "Michael Jackson - Thriller" heten, en de best scorende is een
  /// vinyl-only ingang met twee versies. Wie daar stopt, ziet vinyl en concludeert dat er geen cd's
  /// bestaan. [DiscogsService.releaseChoices] loopt daarom méér masters af en haalt van elk de
  /// persingen op. Dat is precies dezelfde vraag als hier, en het antwoord hoort ook hetzelfde te
  /// zijn — twee lijsten van dezelfde plaat die elkaar tegenspreken is hoe dit venster aanvoelde.
  ///
  /// Zonder artiest valt hij terug op de oude zoeklijst: `releaseChoices` heeft een artiest nodig om
  /// de masters te vinden, en een lege lijst zou hier slechter zijn dan een korte.
  Future<List<MetaResult>> _discogs(String query, {String artist = '', String album = ''}) async {
    if (settings.discogsToken.isEmpty) return [];
    final wie = artist.trim(), wat = album.trim();
    if (wie.isEmpty || wat.isEmpty) return _discogsZoeklijst(query);
    // Meteen gevraagd, terwijl de persingen nog binnenkomen, en niet erna: hij loopt niet over de
    // baan van DiscogsService en vangt zijn eigen fouten af, dus hij kan er gewoon naast.
    final zoeklijst = _discogsZoeklijst(query);
    try {
      // Eén pagina per master. `maxPaginas <= 1` vraagt er vijftig tegelijk op — genoeg om alle
      // formaten te zien — en het scheelt de reeks vervolgverzoeken die dit venster niet kan
      // betalen: er staat iemand te wachten met een draaiend wieltje.
      final keuzes = await DiscogsService(settings)
          .releaseChoices(wie, wat, max: 60, maxPaginas: 1);
      if (keuzes.isEmpty) return await zoeklijst;
      final persingen = [
        for (final k in keuzes)
          MetaResult(
            title: wat,
            artist: wie,
            album: wat,
            coverUrl: k.front?.thumb ?? k.front?.uri,
            // De volle scan alleen als hij er echt een IS. Zie [MetaResult.coverIsMiniatuur]: de
            // persingenlijst geeft 150 pixels, en die als hoes wegschrijven is de val die deze app
            // al eens ingelopen is.
            coverFullUrl: (k.front != null && !k.front!.alleenMiniatuur) ? k.front!.uri : null,
            coverIsMiniatuur: k.front?.alleenMiniatuur ?? false,
            releaseId: k.releaseId > 0 ? k.releaseId : null,
            mbid: k.mbid,
            detail: persingRegel(k),
          )
      ];
      // De persingen vóórop, want dat is waar in dit venster op gekozen wordt. De zoeklijst
      // erachteraan, en niet in plaats daarvan: die is de enige van de twee die TITELS meebrengt.
      //
      // Een persing van deze plaat weet niet hoe de plaat heet — hij is er een persing ván, en de
      // titel komt uit het veld hierboven. Alleen persingen tonen zou dus stilletjes de helft van
      // dit venster uitzetten: het heet "metadata corrigeren", en een naam corrigeren hoort daar
      // net zo goed bij als de juiste cd aanwijzen. Dubbele vallen weg in [_merged], en die houdt
      // de eerste — dus een persing blijft een persing.
      return _merged(persingen, await zoeklijst);
    } catch (_) {
      // Een fout hier hoort niet het hele venster leeg te laten: de zoeklijst is minder, maar hij
      // is er wel.
      return zoeklijst;
    }
  }

  /// De oude, ondiepe zoeklijst. Terugval voor wanneer er geen artiest bekend is.
  Future<List<MetaResult>> _discogsZoeklijst(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      final r = await http.get(
        Uri.parse('https://api.discogs.com/database/search?type=release&q=${Uri.encodeComponent(query)}&per_page=25'),
        headers: _discogsKoppen,
      ).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return [];
      return _discogsRows(jsonBody(r));
    } catch (_) {
      return [];
    }
  }

  /// De volle scan van een Discogs-persing, voor een rij die alleen een miniatuur meebracht.
  ///
  /// Eén verzoek, en alleen op het moment dat iemand een rij aantikt. Dit voor alle zestig rijen
  /// vooraf doen zou zestig verzoeken kosten uit een budget van zestig per minuut — voor rijen waar
  /// niemand naar kijkt.
  Future<String?> volleHoes(MetaResult m) async {
    final id = m.releaseId;
    if (id == null || id <= 0) return null;
    try {
      final vol = await DiscogsService(settings)
          .detailOf(ReleaseChoice(source: EditionSource.discogs, releaseId: id));
      final f = vol?.front;
      if (f == null || f.alleenMiniatuur) return null;
      return f.uri;
    } catch (_) {
      return null;
    }
  }

  /// "CD · Netherlands · 9902241 · 1995" — waar een rij op te kiezen valt.
  static String? persingRegel(ReleaseChoice k) {
    final bits = <String>[
      // VOORAAN, want een regel wordt afgekapt aan het eind en dit is het enige woord dat je van
      // gedachten kan doen veranderen. Zie [ReleaseChoice.onofficieel] voor het gemelde geval.
      if (k.onofficieel) 'Onofficieel',
      if (k.format.isNotEmpty) k.format,
      if ((k.country ?? '').isNotEmpty) k.country!,
      if ((k.catno ?? '').isNotEmpty) k.catno!,
      if (k.year != null) '${k.year}',
    ];
    return bits.isEmpty ? null : bits.join(' · ');
  }

  /// Discogs search results as rows. Shared, because searching by title and searching by track
  /// answer in exactly the same shape — only the question differs.
  ///
  /// [because] names the song that brought these in, for the search that asked by track.
  static List<MetaResult> _discogsRows(dynamic body, {String? because}) {
    final results = (body is Map ? body['results'] as List? : null) ?? const [];
    final out = <MetaResult>[];
    for (final e in results) {
      if (e is! Map) continue;
      final ttl = (e['title'] ?? '') as String; // usually "Artist - Album"
      var artist = '', album = ttl;
      final dash = ttl.indexOf(' - ');
      if (dash > 0) {
        artist = ttl.substring(0, dash).trim();
        album = ttl.substring(dash + 3).trim();
      }
      final cover = (e['cover_image'] ?? e['thumb']) as String?;
      // Format first, because it is the thing worth choosing on: a CD carries a catalogue number
      // and a country, a digital entry usually carries neither.
      final formats = [for (final f in (e['format'] as List? ?? const [])) f.toString()];
      final bits = <String>[
        // Vóór het formaat. `formats.first` is "CD" en de rest werd weggegooid — precies waar
        // "Unofficial Release" in staat. Zie [ReleaseChoice.onofficieel]: Saber's *Gorillaz* stond
        // op een bootleg met het catalogusnummer van de echte Parlophone-cd, en niets zei het.
        if (noemtOnofficieel(formats)) 'Onofficieel',
        if (formats.isNotEmpty) formats.first,
        if ((e['country'] as String?)?.isNotEmpty ?? false) e['country'] as String,
        if ((e['catno'] as String?)?.isNotEmpty ?? false) e['catno'] as String,
        if ((e['year'] as String?)?.isNotEmpty ?? false) e['year'] as String,
      ];
      final line = bits.isEmpty ? null : bits.join(' · ');
      out.add(MetaResult(
        title: album,
        artist: artist,
        album: album,
        coverUrl: (cover != null && cover.isNotEmpty && !cover.contains('spacer')) ? cover : null,
        releaseId: (e['id'] as num?)?.toInt(),
        detail: because == null ? line : _because(because, line),
      ));
    }
    return out;
  }

  /// Every pressing MusicBrainz knows, CD first, each saying what it is.
  ///
  /// This used to return bare titles: five rows reading "30 — Adele" with nothing to choose
  /// between, and picking one changed the album's name and nothing else. The pressing is now
  /// described the same way a Discogs row is, and its MBID travels with it so the choice can
  /// actually be pinned.
  Future<List<MetaResult>> _musicbrainz(String query, {String artist = '', String album = ''}) async {
    try {
      final mb = MusicBrainzService();
      // Staan de twee velden bovenaan het venster ingevuld, dan is de vraag al gesteld en hoeft er
      // niets uit een zoekregel afgeleid te worden. Dat scheelt niet alleen raadwerk maar ook
      // verzoeken: het uitpluizen hieronder doet er één per poging om de artiest te herkennen.
      if (artist.trim().isNotEmpty && album.trim().isNotEmpty) {
        return _mbRijen(await mb.searchReleases(artist.trim(), album.trim(), max: 25));
      }
      // The query MUST be scoped to an artist. Unscoped, MusicBrainz matches the whole string as
      // one phrase against the release title, so "Daft Punk Discovery" finds two SM64-soundfont
      // parodies and nothing else — it has no popularity signal to rescue a bad match. Split on
      // "Artist - Album" first, then fall back to resolving the leading words as an artist.
      artist = '';
      album = query.trim();
      final dash = query.indexOf(' - ');
      if (dash > 0) {
        artist = query.substring(0, dash).trim();
        album = query.substring(dash + 3).trim();
      } else {
        final words = query.trim().split(RegExp(r'\s+'));
        // Try the longest leading run of words that names a real artist, shortest search first.
        for (var take = words.length - 1; take >= 1; take--) {
          final cand = words.take(take).join(' ');
          final a = await mb.resolveArtist(cand);
          if (a != null && a.name.toLowerCase() == cand.toLowerCase()) {
            artist = a.name;
            album = words.skip(take).join(' ');
            break;
          }
        }
      }
      return _mbRijen(await mb.searchReleases(artist, album.isEmpty ? query.trim() : album, max: 25));
    } catch (_) {
      return [];
    }
  }

  /// MusicBrainz-uitgaven als rijen. Gedeeld, want de twee wegen hierboven — met en zonder ingevulde
  /// velden — leveren precies dezelfde soort treffers op.
  static List<MetaResult> _mbRijen(List<MbRelease> hits) => [
        for (final r in hits)
          if (r.title.isNotEmpty)
            MetaResult(
              title: r.title,
              artist: r.artist,
              album: r.title,
              // The archive answers 404 for a pressing with no scans, which the image widget shows
              // as an empty box — honest, and the row is still choosable on its edition line.
              coverUrl: 'https://coverartarchive.org/release/${r.mbid}/front-250',
              coverFullUrl: 'https://coverartarchive.org/release/${r.mbid}/front-1200',
              mbid: r.mbid,
              detail: r.line.isEmpty ? null : r.line,
            )
      ];

  // ── The same question, asked as a song ──────────────────────────────────────

  /// One line saying which song brought this record into the list.
  static String _because(String song, String? existing) {
    final via = 'bevat “$song”';
    return existing == null || existing.isEmpty ? via : '$existing · $via';
  }

  /// Deezer already answers this: a track hit names the album it is on.
  Future<List<MetaResult>> _deezerByTrack(String query) async {
    final tracks = await _deezer(query, true);
    return [
      for (final t in tracks)
        if (t.album.isNotEmpty)
          MetaResult(
            // The row is a RECORD now, so its title is the album's — the song is why it is here.
            title: t.album,
            artist: t.artist,
            album: t.album,
            coverUrl: t.coverUrl,
            coverFullUrl: t.coverFullUrl,
            detail: _because(t.title, t.detail),
          )
    ];
  }

  /// Discogs searches tracklists directly — `track=` is a field of its release search.
  Future<List<MetaResult>> _discogsByTrack(String query) async {
    if (settings.discogsToken.isEmpty) return [];
    try {
      final r = await http.get(
        Uri.parse('https://api.discogs.com/database/search?type=release'
            '&track=${Uri.encodeComponent(query)}&per_page=12'),
        headers: _discogsKoppen,
      ).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return [];
      return _discogsRows(jsonBody(r), because: query);
    } catch (_) {
      return [];
    }
  }

  /// A song title, then the records it was recorded onto.
  ///
  /// Two steps and one request: the recording search already answers with the releases each hit
  /// appears on, so no per-recording lookup is needed — which matters on a service that asks for
  /// one request a second.
  ///
  /// [bekendeArtiest] is wat in het veld "Artiest" van het venster staat. Begint de zoekregel daar
  /// mee, dan is de rest het liedje en hoeft er niets geraden te worden. **Gemeten op 05-10-2026:**
  /// zonder dat probeerde deze tak voor "Oasis (What's The Story) Morning Glory?" elk begin van de
  /// zoekregel als artiestnaam — "Oasis (What's The Story) Morning", "Oasis (What's The Story)", …
  /// tot "Oasis" — één vraag per seconde, en "Alles" stond 7 s te wachten op een artiest die er al
  /// stond.
  /// Op welke platen [titel] van [artiest] staat — voor "Staat ook op…" in het menu van een nummer (Saber,
  /// 23-10-2026): één regel per plaat ([platenVoorStaatOokOp]). Gezocht zonder gast en zonder editie: MusicBrainz kent
  /// "We Don't Talk Anymore", niet "We Don't Talk Anymore (feat. Selena Gomez)".
  ///
  /// [StaatOokOp.volledig] is nee als MusicBrainz op een van de vragen niet antwoordde: dan is een lege lijst geen "kent
  /// geen plaat". Iemand wacht erop, dus met voorrang, en voorbij een storing die nog onthouden was.
  Future<StaatOokOp> staatOokOp(String artiest, String titel) =>
      metVoorrang(() => opnieuwVragen(() => _staatOokOp(artiest, titel)));

  Future<StaatOokOp> _staatOokOp(String artiest, String titel) async {
    final zoek = zonderEditie(zonderGastTitel(titel)).trim();
    if (zoek.isEmpty || artiest.trim().isEmpty) return (platen: const <Plaatregel>[], volledig: true);
    final mb = MusicBrainzService();
    var volledig = true;
    void storing() => volledig = false;
    final (gewoon, albums) = await (
      mb.searchRecordings(zoek, artist: artiest, max: 100, opStoring: storing),
      mb.searchRecordings(zoek, artist: artiest, max: 25, alleenAlbums: true, opStoring: storing),
    ).wait;
    final gezien = <String>{};
    final found = [
      for (final r in [...albums, ...gewoon])
        if (gezien.add(r.mbid)) r,
    ];
    // De naam en het jaar van de platen zelf — zie [MusicBrainzService.studioalbumsVan]; het id van de artiest staat
    // al in zijn opnames.
    final id = [
      for (final r in found)
        if (r.artistMbid.isNotEmpty && artistKey(r.artist) == artistKey(artiest)) r.artistMbid,
    ].firstOrNull;
    final groepen = <String, ({String titel, String datum})>{};
    if (id != null) {
      try {
        for (final g in await mb.studioalbumsVan(id)) {
          final d = g.firstDate ?? '';
          if (d.isNotEmpty) groepen[g.mbid] = (titel: g.title, datum: d);
        }
      } catch (_) {/* dan de namen en jaren van de persingen */}
    }
    return (platen: platenVoorStaatOokOp(found, artiest: artiest, titel: titel, groepen: groepen), volledig: volledig);
  }

  /// [precies]: alleen opnames die precies zo heten (op hoofdletters en leestekens na) — geen "Summer of 69
  /// (clicktrack)" of karaokeversie bij "Staat ook op…".
  Future<List<MetaResult>> _musicbrainzByTrack(String query,
      {String bekendeArtiest = '', int max = 12, bool precies = false}) async {
    try {
      final mb = MusicBrainzService();
      // Scoped the same way the album search is: "Yasmine porselein" is an artist and a song, and
      // unscoped it matches the whole string as one phrase against the title.
      var artist = '', song = query.trim();
      final dash = query.indexOf(' - ');
      final bekend = bekendeArtiest.trim();
      if (dash > 0) {
        artist = query.substring(0, dash).trim();
        song = query.substring(dash + 3).trim();
      } else if (bekend.isNotEmpty &&
          song.length > bekend.length &&
          song[bekend.length] == ' ' &&
          song.substring(0, bekend.length).toLowerCase() == bekend.toLowerCase()) {
        artist = bekend;
        song = song.substring(bekend.length).trim();
      } else {
        final words = query.trim().split(RegExp(r'\s+'));
        for (var take = words.length - 1; take >= 1; take--) {
          final cand = words.take(take).join(' ');
          final a = await mb.resolveArtist(cand);
          if (a != null && a.name.toLowerCase() == cand.toLowerCase()) {
            artist = a.name;
            song = words.skip(take).join(' ');
            break;
          }
        }
      }
      if (song.isEmpty) return [];
      // Ook alleen op albums: zonder die tweede vraag stond bij Summer Of '69 Reckless er niet tussen (23-10-2026).
      final (gewoon, albums) = await (
        mb.searchRecordings(song, artist: artist, max: 25),
        mb.searchRecordings(song, artist: artist, max: 25, alleenAlbums: true),
      ).wait;
      final gezien = <String>{};
      String kaal(String s) => normKey(s).replaceAll(RegExp(r'[^a-z0-9]'), '');
      final wil = kaal(song);
      final found = [
        for (final r in [...albums, ...gewoon])
          if (gezien.add(r.mbid) && (!precies || kaal(r.title) == wil)) r,
      ];
      // De albums van de artiest zelf, voor het jaar van elke plaat — zie [platenVanOpnames]. Zijn id staat al in de
      // opnames: de artiest opnieuw raden kost een vraag per seconde (metadata_vlot_test).
      final wie = artist.isNotEmpty ? artist : bekend;
      final datums = <String, String>{};
      final id = [
        for (final r in found)
          if (r.artistMbid.isNotEmpty && artistKey(r.artist) == artistKey(wie)) r.artistMbid,
      ].firstOrNull;
      if (id != null) {
        try {
          for (final g in await mb.studioalbumsVan(id)) {
            final d = g.firstDate ?? '';
            final al = datums[g.title];
            if (d.isNotEmpty && (al == null || d.compareTo(al) < 0)) datums[g.title] = d;
          }
        } catch (_) {/* dan zonder: de jaren van de persingen */}
      }
      return platenVanOpnames(found, artiest: wie, max: max, albumDatum: datums);
    } catch (_) {
      return [];
    }
  }
}
