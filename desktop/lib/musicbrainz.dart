import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'beeldmaat.dart' show imageSize;
import 'editions.dart';
import 'organize.dart' show isAansprekingVan, isBeeldFormaat, normKey;
import 'release_format.dart';
import 'paths.dart';
import 'voorrang.dart';
import 'zelfde_plaat.dart' show zelfdePlaatTitel;

/// MusicBrainz + the Cover Art Archive.
///
/// Why this exists next to Discogs rather than instead of it. MusicBrainz answers in ONE request
/// what Discogs needs four for — a release lookup returns the tracklist with millisecond timings,
/// the label, the catalogue number, the country, the barcode and the release group together, and a
/// release-group browse returns every pressing of a record at once instead of one request per
/// pressing. Measured on Adele's *30*: 386 ms against roughly 4,4 s, and 289 ms against 13 s. It
/// needs no token, so it also can't run out of one.
///
/// And the Cover Art Archive states what each scan IS — `Front`, `Back`, `Medium` — where the
/// Discogs path has to work it out from the pixels (see artwork.dart). A stated fact beats a good
/// guess, and the disc animation depends on getting that right.
///
/// Discogs keeps two jobs it is genuinely better at. Its scan collection is far broader: the
/// British CD of *30* has no art in the CAA at all while the Japanese one has twenty-one images,
/// so the fallback is not a formality. And its styles ("Deep House", "Synth-pop") are curated,
/// where MusicBrainz genres are vote counts with a long tail of noise — the release group of *30*
/// carries `trance` and `house` alongside `pop`.

/// One image in the Cover Art Archive, with what the archive says it is.
class MbImage {
  /// The scan as it was uploaded, and a small copy for a list row.
  final String url, thumb;

  /// The copy to actually SHOW: the archive's 1200px rendering, or the upload itself when there
  /// isn't one.
  ///
  /// Not the 500px it used to take — that is visibly soft once a cover fills the now-playing
  /// screen. And not blindly the original either. Measured on Escape: the front's original IS
  /// 1200×1200 (171 KB, in fact smaller than the archive's own 1200 rendering), but the disc's
  /// original is 3008×2980 and **11.8 MB** — seventy times the bytes of the 1200 copy, for detail
  /// no window here can put on screen, cached per album.
  final String full;

  /// `Front`, `Back`, `Medium`, `Booklet`, `Tray`, `Spine`, `Obi`, …
  final List<String> types;

  /// The archive's own flags for the two that matter most; an image can be the front cover without
  /// carrying the `Front` type.
  final bool isFrontFlag, isBackFlag;
  const MbImage(this.url, this.thumb, this.full, this.types, this.isFrontFlag, this.isBackFlag);

  bool get isFront => isFrontFlag || types.contains('Front');
  bool get isBack => isBackFlag || types.contains('Back');

  /// The disc itself. This is the one the Discogs path has to guess at.
  bool get isDisc => types.contains('Medium');

  static MbImage? from(Map<String, dynamic> j) {
    final url = (j['image'] ?? '').toString();
    if (url.isEmpty) return null;
    final th = j['thumbnails'] is Map ? j['thumbnails'] as Map : const {};
    // A 250 is all a 58px row needs, and there are up to seventy-five of them.
    final thumb = (th['250'] ?? th['small'] ?? th['500'] ?? url).toString();
    // Note "large" is only 500px in this archive, despite the name — so it is no use here.
    final full = (th['1200'] ?? url).toString();
    return MbImage(
      url,
      thumb,
      full,
      [for (final t in (j['types'] as List<dynamic>? ?? const [])) t.toString()],
      j['front'] == true,
      j['back'] == true,
    );
  }
}

/// Het kleine plaatje van de voorkant uit een antwoord van het Cover Art Archive, of null.
///
/// Alleen de VOORKANT: een achterkant of een schijf als tegel in een discografie leest als een
/// verkeerde hoes. Het archief zet `front` op het beeld dat het zelf als voorkant ziet.
String? voorkantUitCaa(Map<String, dynamic> body) {
  for (final i in body['images'] as List<dynamic>? ?? const []) {
    if (i is! Map<String, dynamic>) continue;
    final img = MbImage.from(i);
    if (img != null && img.isFront) return img.thumb;
  }
  return null;
}

/// Een scan op zijn vaste adres in het Cover Art Archive: [rol] is `front` of `back`, groot in 1200
/// en als tegel in 250.
///
/// Het archief stuurt door naar het beeld met die rol: de 1200-versie, of het origineel als er geen is.
/// Nagegaan op 12-10-2026: ook een oude scan waarvan de scanlijst geen 1200-versie noemt, komt zo
/// binnen (206, het hele bestand van 48 kB); een rol die er niet is geeft meteen een 404.
ChoiceImage vasteScan(String mbid, String rol) => ChoiceImage(
    'https://coverartarchive.org/release/$mbid/$rol-1200', 'https://coverartarchive.org/release/$mbid/$rol-250');

/// Het Discogs-artiestnummer uit de `url-rels` van een MusicBrainz-artiest, of null.
///
/// De verwijzing ziet eruit als `https://www.discogs.com/artist/140140`, soms met de naam erachter
/// (`/artist/140140-Oasis-2`). Alleen het soort `discogs`: een artiest verwijst ook naar zijn
/// labels, en die staan op dezelfde site.
int? discogsIdUitRelaties(List<dynamic> relaties) => discogsIdsUitRelaties(relaties).firstOrNull;

/// ALLE Discogs-artiestnummers in url-rels, in de volgorde van MusicBrainz. Vaak meer dan één, en de eerste is dan
/// niet de artiest: gemeten 12-11-2026 bij Adele ("Adele Adkins", 0 vinylpersingen, vóór "Adele (3)", 114), Enya
/// ("Eithne Ni Bhraonain" vóór "Enya", 204) en John Lennon (eerst een andere band, dan "John Lennon", 2483). Welke
/// het is, kiest [kiesDiscogsPagina] in discography_service.dart.
List<int> discogsIdsUitRelaties(List<dynamic> relaties) {
  final uit = <int>[];
  for (final r in relaties) {
    if (r is! Map || r['type'] != 'discogs') continue;
    final bron = ((r['url'] as Map?)?['resource'] as String?)?.trim() ?? '';
    final stukken = Uri.tryParse(bron)?.pathSegments ?? const <String>[];
    final i = stukken.indexOf('artist');
    if (i < 0 || i + 1 >= stukken.length) continue;
    final m = RegExp(r'^(\d+)').firstMatch(stukken[i + 1]);
    if (m != null && !uit.contains(int.parse(m.group(1)!))) uit.add(int.parse(m.group(1)!));
  }
  return uit;
}

/// De Deezer-pagina's die MusicBrainz bij een artiest noemt, in zijn volgorde.
List<int> deezerIdsUitRelaties(List<dynamic> relaties) {
  final uit = <int>[];
  for (final r in relaties) {
    final bron = r is Map ? ((r['url'] as Map?)?['resource'] as String?)?.trim() ?? '' : '';
    final id = deezerIdUitAdres(bron);
    if (id != null && !uit.contains(id)) uit.add(id);
  }
  return uit;
}

/// Het artiestnummer in een adres van Deezer ("https://www.deezer.com/artist/8153"), of null.
int? deezerIdUitAdres(String adres) {
  final u = Uri.tryParse(adres);
  if (u == null || !u.host.endsWith('deezer.com')) return null;
  final i = u.pathSegments.indexOf('artist');
  return i < 0 || i + 1 >= u.pathSegments.length ? null : int.tryParse(u.pathSegments[i + 1]);
}

/// Het Wikidata-nummer in de verwijzingen van een artiest, of null.
String? wikidataUitRelaties(List<dynamic> relaties) {
  for (final r in relaties) {
    if (r is! Map || r['type'] != 'wikidata') continue;
    final bron = ((r['url'] as Map?)?['resource'] as String?)?.trim() ?? '';
    // De laatste padstap is de Q. Niet met een reguliere uitdrukking over de hele url: die
    // verandert wel eens van vorm (http/https, /wiki/ of /entity/), en het laatste stuk niet.
    final q = Uri.tryParse(bron)?.pathSegments.lastOrNull ?? '';
    if (q.startsWith('Q') && q.length > 1) return q;
  }
  return null;
}

/// Welke artiesten MusicBrainz aan welke Deezer-pagina hangt, uit een antwoord op `/ws/2/url`. Eén adres gevraagd geeft het
/// adres zelf terug, meer adressen een lijst `urls` met alleen wat hij kent.
///
/// **Soms hangen er twee aan één pagina.** Gemeten op 20-12-2026: de pagina van de Britse rapper Dave (11256100) staat bij hem
/// én bij de Nederlandse chansonnier Dave. Een koppeling is dus een kandidaat, en pas bewijs als er maar één is.
Map<int, List<MbArtist>> deezerKoppelingenUit(Map<String, dynamic>? antwoord) {
  final uit = <int, List<MbArtist>>{};
  if (antwoord == null) return uit;
  for (final u in antwoord['urls'] is List ? antwoord['urls'] as List : [antwoord]) {
    if (u is! Map) continue;
    final id = deezerIdUitAdres('${u['resource'] ?? ''}');
    if (id == null) continue;
    final bij = uit.putIfAbsent(id, () => []);
    for (final r in (u['relations'] as List?) ?? const []) {
      final a = r is Map ? r['artist'] : null;
      if (a is! Map<String, dynamic>) continue;
      final artiest = MbArtist.from(a);
      if (artiest.mbid.isNotEmpty && !bij.any((b) => b.mbid == artiest.mbid)) bij.add(artiest);
    }
  }
  return uit;
}

class MbTrack {
  final String position, title;

  /// Milliseconds, or null when this recording has no timing.
  final int? ms;

  /// 1-based. A double album numbers from 1 again on the second disc, so a position on its own
  /// does not say where a track sits on the record.
  final int disc;

  /// De artiestcredit van DIT nummer, zoals de uitgave hem schrijft: "Beyonce feat. JAY-Z".
  ///
  /// MusicBrainz zet een gastartiest hier en niet in de titel. Zonder dit veld is een bestand dat
  /// hem juist wel in de titel draagt niet te herkennen als hetzelfde nummer. Zie [ChoiceTrack.artist].
  final String artist;

  const MbTrack(this.position, this.title, this.ms, {this.disc = 1, this.artist = ''});

  int? get seconds => ms == null ? null : (ms! / 1000).round();
}

/// One pressing.
class MbRelease {
  final String mbid, title, artist;
  final String? country, date, barcode, label, catno, releaseGroupId, status;

  /// As MusicBrainz spells it: `CD`, `12" Vinyl`, `Digital Media`, `Enhanced CD`.
  final String format;
  final int trackCount;
  final List<MbTrack> tracks;
  final List<String> genres;

  /// When the RECORD came out, as opposed to when this pressing did.
  final int? albumYear;

  /// Wat MusicBrainz zelf over de scans van deze persing zegt (`cover-art-archive`): is er een
  /// voorkant, een achterkant, en hoeveel scans zijn het in totaal. Null als het antwoord dat veld
  /// niet droeg.
  ///
  /// **Gemeten op 12-10-2026:** van de 40 persingen van Thriller zei de bladerlijst bij 9 "geen
  /// scans", en alle 9 gaven het archief daarna een 404. De uitgavekiezer vroeg ze toch allemaal na,
  /// elk een beurt op de `caa`-baan en één tot vier seconden wachten op archive.org — dat die dag bij
  /// 7 van de 16 persingen van Monkey Business eerst een 500 gaf, en twee keer na 12 s niets.
  final ({bool voor, bool achter, int aantal})? scanStand;

  /// Of er scans zijn. Null: niet bekend.
  bool? get heeftScans => scanStand == null ? null : scanStand!.aantal > 0;

  /// Of de scanlijst van het archief iets kan toevoegen aan wat [scanStand] al zegt.
  ///
  /// Voor- en achterkant hebben een vast adres (`/front-1200`, `/back-1200`), dus die zijn er zonder
  /// het archief te vragen. Alleen een cd-scan moet uit de lijst komen, en die kan er alleen zijn als
  /// er méér scans zijn dan die twee.
  bool get scanlijstNodig {
    final s = scanStand;
    if (s == null) return true;
    return s.aantal > (s.voor ? 1 : 0) + (s.achter ? 1 : 0);
  }

  const MbRelease({
    required this.mbid,
    required this.title,
    this.artist = '',
    this.country,
    this.date,
    this.barcode,
    this.label,
    this.catno,
    this.releaseGroupId,
    this.status,
    this.format = '',
    this.trackCount = 0,
    this.tracks = const [],
    this.genres = const [],
    this.albumYear,
    this.scanStand,
  });

  String get major => majorFormat(format);

  int? get year {
    final d = date ?? '';
    if (d.length < 4) return null;
    return int.tryParse(d.substring(0, 4));
  }

  /// Is this entry filled in, or a stub nobody has documented? Same question the Discogs path asks,
  /// for the same reason: describing a record with an empty entry makes its page emptier.
  bool get isDocumented =>
      (label ?? '').isNotEmpty || (catno ?? '').isNotEmpty || (country ?? '').isNotEmpty;

  /// "CD · JP · SICP-6425 · 2021"
  String get line => [
        if (format.isNotEmpty) format,
        if ((country ?? '').isNotEmpty) country!,
        if ((catno ?? '').isNotEmpty) catno!,
        if (year != null) '$year',
      ].join(' · ');

  /// De artiestcredit uit een MusicBrainz-object, of null als er geen staat.
  ///
  /// Dezelfde vorm die deze klasse al voor de UITGAVE gebruikt, letterlijk: een lijst van delen met
  /// `name` (of `artist.name`) plus een `joinphrase` die "feat. " of " & " kan zijn. Die verbindings-
  /// woorden horen erbij -- ze maken van "Beyonce" en "JAY-Z" de credit "Beyonce feat. JAY-Z".
  ///
  /// Op een nummer staat dit veld alleen als de aanvraag `inc=artist-credits` meestuurt; dat doet
  /// [tracklistFor] al. Staat het er niet, dan komt er null uit en gedraagt alles zich als voorheen.
  static String? _credit(dynamic j) {
    if (j is! Map) return null;
    final credits = j['artist-credit'];
    if (credits is! List || credits.isEmpty) return null;
    final uit = StringBuffer();
    for (final c in credits) {
      if (c is! Map) continue;
      final naam = (c['name'] ?? (c['artist'] is Map ? c['artist']['name'] : null) ?? '').toString();
      if (naam.isEmpty) continue;
      uit.write(naam);
      uit.write((c['joinphrase'] ?? '').toString());
    }
    final s = uit.toString().trim();
    return s.isEmpty ? null : s;
  }

  static MbRelease from(Map<String, dynamic> j) {
    final media = (j['media'] as List<dynamic>? ?? const []);
    final formats = <String>[];
    var count = 0;
    final tracks = <MbTrack>[];
    // Beeldmedia tellen niet mee als nummers. Een cd+dvd meldde anders "1 van 31 · 30 ontbreken"
    // terwijl de plaat 17 nummers heeft, en dezelfde titels stonden er twee keer in — zie
    // [isBeeldFormaat]. Alleen als er ook een AUDIOmedium is: een uitgave die enkel een dvd is
    // houdt zijn lijst, want anders verdwijnt er informatie in plaats van ruis.
    final heeftAudio = media.any((m) =>
        m is Map && !isBeeldFormaat((m['format'] ?? '').toString()));
    for (final m in media) {
      if (m is! Map) continue;
      final f = (m['format'] ?? '').toString();
      if (heeftAudio && isBeeldFormaat(f)) continue;
      if (f.isNotEmpty) formats.add(f);
      count += ((m['track-count'] as num?) ?? 0).toInt();
      // Which disc this is. MusicBrainz states it, and without carrying it the two discs of a
      // double album both look like tracks 1..n of the same thing.
      final disc = ((m['position'] as num?) ?? (media.indexOf(m) + 1)).toInt();
      for (final t in (m['tracks'] as List<dynamic>? ?? const [])) {
        if (t is! Map) continue;
        tracks.add(MbTrack(
          (t['number'] ?? '').toString(),
          (t['title'] ?? '').toString(),
          (t['length'] as num?)?.toInt(),
          disc: disc < 1 ? 1 : disc,
          artist: _credit(t) ?? _credit(t['recording']) ?? '',
        ));
      }
    }
    // A double LP reports its format twice; one name is enough to rank it by.
    final format = formats.isEmpty ? '' : formats.toSet().join(' + ');

    final credits = (j['artist-credit'] as List<dynamic>? ?? const []);
    final artist = credits.isEmpty
        ? ''
        : credits
            .map((c) => c is Map ? ((c['name'] ?? c['artist']?['name'] ?? '').toString()) : '')
            .join(' ')
            .trim();

    String? label, catno;
    for (final li in (j['label-info'] as List<dynamic>? ?? const [])) {
      if (li is! Map) continue;
      label ??= (li['label'] is Map ? li['label']['name'] : null)?.toString();
      catno ??= li['catalog-number']?.toString();
    }

    final rg = j['release-group'];
    final rgDate = rg is Map ? (rg['first-release-date'] ?? '').toString() : '';
    // Verduisterde scans ("darkened") bestaan wel, maar het archief geeft ze niet: voor de kiezer is
    // dat hetzelfde als geen. Zonder `count` is het aantal onbekend, en dan beslist de scanlijst.
    final caa = j['cover-art-archive'];
    final ({bool voor, bool achter, int aantal})? scanStand;
    if (caa is! Map || caa['artwork'] is! bool) {
      scanStand = null;
    } else if (caa['artwork'] != true || caa['darkened'] == true) {
      scanStand = (voor: false, achter: false, aantal: 0);
    } else {
      scanStand = (
        voor: caa['front'] == true,
        achter: caa['back'] == true,
        aantal: (caa['count'] as num?)?.toInt() ?? 1 << 20,
      );
    }

    return MbRelease(
      mbid: (j['id'] ?? '').toString(),
      title: (j['title'] ?? '').toString(),
      artist: artist,
      country: (j['country'] as String?)?.trim(),
      date: (j['date'] as String?)?.trim(),
      barcode: (j['barcode'] as String?)?.trim(),
      label: (label ?? '').trim().isEmpty ? null : label!.trim(),
      catno: (catno ?? '').trim().isEmpty ? null : catno!.trim(),
      releaseGroupId: rg is Map ? rg['id']?.toString() : null,
      status: (j['status'] as String?)?.trim(),
      format: format,
      // `track-count` at the top level is what search results carry; media is what a lookup carries.
      trackCount: count > 0 ? count : ((j['track-count'] as num?) ?? 0).toInt(),
      tracks: tracks,
      genres: [
        for (final g in (j['genres'] as List<dynamic>? ?? const []))
          if (g is Map && g['name'] != null) g['name'].toString()
      ],
      albumYear: rgDate.length >= 4 ? int.tryParse(rgDate.substring(0, 4)) : null,
      scanStand: scanStand,
    );
  }
}

/// An act, as MusicBrainz knows them.
class MbArtist {
  final String mbid, name;
  final String? type, country, disambiguation, begin, end;
  const MbArtist(this.mbid, this.name,
      {this.type, this.country, this.disambiguation, this.begin, this.end});

  /// "Group · US · 1993–" — enough to tell two acts of the same name apart, which is the whole
  /// reason MusicBrainz carries a disambiguation field at all.
  String get line => [
        if ((disambiguation ?? '').isNotEmpty) disambiguation!,
        if ((type ?? '').isNotEmpty) type!,
        if ((country ?? '').isNotEmpty) country!,
        if ((begin ?? '').length >= 4) '${begin!.substring(0, 4)}–${(end ?? '').length >= 4 ? end!.substring(0, 4) : ''}',
      ].join(' · ');

  static MbArtist from(Map<String, dynamic> j) {
    final span = j['life-span'];
    return MbArtist(
      (j['id'] ?? '').toString(),
      (j['name'] ?? '').toString(),
      type: (j['type'] as String?)?.trim(),
      country: (j['country'] as String?)?.trim(),
      disambiguation: (j['disambiguation'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['disambiguation'] as String).trim(),
      begin: span is Map ? span['begin']?.toString() : null,
      end: span is Map ? span['end']?.toString() : null,
    );
  }
}

/// A RECORD, as opposed to one of its pressings — the level a search result should be at, so
/// twenty pressings of Thriller are one card and not twenty.
class MbReleaseGroup {
  final String mbid, title, artist, artistMbid;

  /// Album / Single / EP / Broadcast / Other.
  final String primaryType;
  final List<String> secondaryTypes;
  final String? firstDate;
  const MbReleaseGroup(this.mbid, this.title, this.artist, this.artistMbid, this.primaryType,
      {this.secondaryTypes = const [], this.firstDate});

  int? get year => (firstDate ?? '').length >= 4 ? int.tryParse(firstDate!.substring(0, 4)) : null;

  /// A live album, a soundtrack and a compilation all say "Album" as their primary type; the
  /// secondary type is the only thing that separates them from a studio record.
  bool get isCompilation => secondaryTypes.any((s) => s.toLowerCase() == 'compilation');

  static MbReleaseGroup from(Map<String, dynamic> j) {
    final credits = (j['artist-credit'] as List<dynamic>? ?? const []);
    var artist = '', artistMbid = '';
    if (credits.isNotEmpty && credits.first is Map) {
      final c = credits.first as Map;
      artist = (c['name'] ?? c['artist']?['name'] ?? '').toString();
      artistMbid = (c['artist'] is Map ? c['artist']['id'] : null)?.toString() ?? '';
    }
    return MbReleaseGroup(
      (j['id'] ?? '').toString(),
      (j['title'] ?? '').toString(),
      artist,
      artistMbid,
      (j['primary-type'] ?? '').toString(),
      secondaryTypes: [
        for (final s in (j['secondary-types'] as List<dynamic>? ?? const [])) s.toString()
      ],
      firstDate: (j['first-release-date'] as String?)?.trim(),
    );
  }
}

/// One recorded performance. Not a track: the same recording appears as a track on every release
/// that carries it, which is why a search hit names the release it was found on.
/// One release a recording appears on: enough to name it, to pin it, and to rank it.
/// Is [album] een latere editie van een plaat — "Reckless (deluxe edition)", "Rumours (2004 Remaster)", "… (30th
/// Anniversary Edition)"? Dan hoort het origineel ervoor (Saber, 23-10-2026: "Het oorspronkelijke album").
bool isEditie(String album) => _editieWoord.hasMatch(album);
final _editieWoord = RegExp(
    r'\b(deluxe|remaster(ed)?|expanded|anniversary|edition|reissue|bonus|special|collector|legacy|super)\b',
    caseSensitive: false);

class MbRecordingRelease {
  final String mbid, title;

  /// Album / Single / EP / Broadcast / Other, as the release GROUP calls it. Empty when unstated.
  final String primaryType;

  /// Compilation, Live, Soundtrack, Remix… A studio album has none.
  final List<String> secondaryTypes;

  /// Wanneer deze persing uitkwam ("2019-07-17", "2019-07", "2019"), of leeg.
  final String date;

  /// Official, Promotion, Bootleg, Pseudo-Release — of leeg als MusicBrainz het niet zegt.
  final String status;

  /// Van wie deze persing is ("Various Artists" bij een verzamelaar), of leeg.
  final String artiest;

  /// Het id van de plaat (de releasegroep) waar deze persing bij hoort, of leeg. Twee albums kunnen dezelfde naam
  /// hebben — Duran Duran (1981) en Duran Duran (1993) — en dan zegt alleen dit welke het is.
  final String groep;

  const MbRecordingRelease(this.mbid, this.title,
      {this.primaryType = '',
      this.secondaryTypes = const [],
      this.date = '',
      this.status = '',
      this.artiest = '',
      this.groep = ''});

  /// The artist's own record, as opposed to something their song was licensed onto.
  ///
  /// This is the whole difference between a useful answer and a useless one. "Porselein" by Yasmine
  /// is on sixteen releases; fifteen are compilations — *30 kleinkunst klassiekers deel 5*, *Tien om
  /// te zien: Editie 2023* — and exactly one is the album somebody searching for that song wants.
  ///
  /// Niet van "Various Artists": in MusicBrainz staat lang niet elke verzamelaar als Compilation — "SWF 3 Club
  /// Collection Oldies: Die 70er" en "#1 Hits of the '80s" staan er als gewoon album (23-10-2026).
  bool get isStudioAlbum =>
      primaryType == 'Album' && secondaryTypes.isEmpty && !artiest.toLowerCase().contains('various artists');

  bool get isCompilation => secondaryTypes.contains('Compilation');
}

class MbRecording {
  final String mbid, title, artist;
  final int? ms;
  final String? onRelease;

  /// EVERY release this recording appears on, not only the first.
  ///
  /// "Which record is this song on" is a question with more than one answer — a track sits on its
  /// album, on a single, and on three compilations. Keeping only the first made a search by track
  /// title able to name one of them and hide the rest, which for the case this exists for ("I know
  /// the song, find me the album") is the wrong one about as often as it is the right one.
  final List<MbRecordingRelease> releases;

  /// De vroegste datum van deze opname over alle persingen heen, of leeg.
  final String firstReleaseDate;

  /// Het MusicBrainz-id van de eerste genoemde artiest ([artist]), of leeg. Zo hoeft "Staat ook op…" de artiest niet
  /// opnieuw te raden voor zijn albums (`studioalbumsVan`).
  final String artistMbid;

  /// Iedereen die op de opname genoemd staat, [artist] eerst: "The Crusaders feat. Randy Crawford" is van allebei.
  final List<String> artiesten;

  const MbRecording(this.mbid, this.title, this.artist,
      {this.ms,
      this.onRelease,
      this.releases = const [],
      this.firstReleaseDate = '',
      this.artistMbid = '',
      this.artiesten = const []});

  int get seconds => ms == null ? 0 : (ms! / 1000).round();

  static MbRecording from(Map<String, dynamic> j) {
    final credits = (j['artist-credit'] as List<dynamic>? ?? const []);
    final artist = credits.isEmpty || credits.first is! Map
        ? ''
        : ((credits.first as Map)['name'] ?? (credits.first as Map)['artist']?['name'] ?? '')
            .toString();
    final rels = (j['releases'] as List<dynamic>? ?? const []);
    final on = <MbRecordingRelease>[];
    for (final r in rels) {
      if (r is! Map) continue;
      final id = (r['id'] ?? '').toString();
      final title = (r['title'] ?? '').toString();
      if (id.isEmpty || title.isEmpty) continue;
      final group = r['release-group'];
      on.add(MbRecordingRelease(
        id,
        title,
        primaryType: group is Map ? (group['primary-type'] ?? '').toString() : '',
        secondaryTypes: group is Map
            ? [for (final s in (group['secondary-types'] as List? ?? const [])) s.toString()]
            : const [],
        date: (r['date'] ?? '').toString(),
        status: (r['status'] ?? '').toString(),
        artiest: [
          for (final a in (r['artist-credit'] as List? ?? const []))
            if (a is Map) '${a['name'] ?? ''}${a['joinphrase'] ?? ''}',
        ].join(),
        groep: group is Map ? (group['id'] ?? '').toString() : '',
      ));
    }
    // The artist's own records first, then everything else, and a compilation last of all. Order
    // rather than a filter: a song that only ever appeared on a compilation must still be findable.
    on.sort((a, b) {
      int rank(MbRecordingRelease r) => r.isStudioAlbum ? 0 : (r.isCompilation ? 2 : 1);
      return rank(a).compareTo(rank(b));
    });
    return MbRecording(
      (j['id'] ?? '').toString(),
      (j['title'] ?? '').toString(),
      artist,
      ms: (j['length'] as num?)?.toInt(),
      onRelease: on.isEmpty ? null : on.first.title,
      releases: on,
      firstReleaseDate: (j['first-release-date'] ?? '').toString(),
      artistMbid: credits.isEmpty || credits.first is! Map || (credits.first as Map)['artist'] is! Map
          ? ''
          : ((credits.first as Map)['artist']['id'] ?? '').toString(),
      artiesten: [
        for (final c in credits)
          if (c is Map && '${c['name'] ?? ''}'.isNotEmpty) '${c['name']}',
      ],
    );
  }
}

class MusicBrainzService {
  /// MusicBrainz refuses anonymous clients and asks that the agent name a way to reach whoever
  /// wrote it. That is the whole price of admission — there is no token.
  static const _ua = 'DebridMusic/1.0 ( https://github.com/sabair24/Debrid-music-app )';

  static const _root = 'https://musicbrainz.org/ws/2';
  static const _caa = 'https://coverartarchive.org';

  /// Nothing to configure, so this source is always up.
  bool get available => true;

  // ── Rate limit ──────────────────────────────────────────────────────────────
  // MusicBrainz asks for one request a second, averaged, and returns 503 above it. The webservice
  // and the Cover Art Archive are different machines — the archive serves static files from
  // archive.org — so they queue separately; making a gallery of twelve pressings wait twelve
  // seconds for its images would be politeness aimed at the wrong host.
  static const _wsGap = Duration(milliseconds: 1100);
  static const _caaGap = Duration(milliseconds: 250);

  // STATIC, for the same reason discogs.dart says it there: the budget belongs to the SERVER, and
  // there is one server. This service is constructed at five separate places — the provider, the
  // booklet builder, the metadata editor and twice inside DiscogsService — and as instance fields
  // each of those got a private lane. Five lanes spacing their own requests 1.1 s apart is about
  // 4.5 requests a second at musicbrainz.org, well over the one a second it asks for, while every
  // one of them believes it is being polite.
  //
  // Sinds 21-12-2026 een [Wachtrij] per baan (voorrang.dart): wat iemand nu op een scherm wacht, gaat vóór het
  // achtergrondwerk. De afstand blijft.
  static final _rijen = <String, Wachtrij>{};

  /// Wait for a turn on [lane], and ONLY for the turn.
  ///
  /// The request used to sit inside the chained future, so each caller waited out the previous ROUND
  /// TRIP rather than the gap — and a Cover Art Archive lookup takes one to two seconds, not the
  /// 250 ms this lane is spaced for. Eight pressings meant fifteen seconds of standing in line for
  /// work archive.org is happy to take several at a time. Asking the callers in parallel could not
  /// help while the lane held every request from start to finish, which is why that change bought
  /// nothing; this is the part that had to move.
  ///
  /// What the lane still guarantees is exactly what the two services ask for: one request STARTED
  /// per [gap]. Overlapping round trips raise the concurrency, not the rate.
  ///
  /// **Openbaar sinds 10-09-2026, en niet meer alleen voor toetsen.** `wikipedia.dart` gebruikt hem
  /// voor de `wikimedia`-lane. Dat is met opzet geen vierde eigen wachtrij: deze is generiek over
  /// een naam, statisch (dus één rij per host in het hele proces), en hij is de enige die een klok
  /// overleeft die terugloopt — de val die hierboven beschreven staat en die
  /// `CoverEnricher._audioDbSlot` nog altijd heeft. Elke nieuwe kopie is een plek waar iemand die
  /// val opnieuw kan zetten.
  static Future<void> laneSlot(String lane, Duration gap, {Object? sleutel}) async {
    if (lane == 'ws' && doetRustig) await Future<void>.delayed(gap * 2);
    return _rijen.putIfAbsent(lane, () => Wachtrij()).beurt(gap, sleutel: sleutel);
  }

  /// Forget every lane's timing. Tests only — the lanes are static because the budget is.
  @visibleForTesting
  static void resetLanes() {
    _rijen.clear();
  }

  /// Somewhere to write what this lane is doing. Set once by the warmer.
  ///
  /// The Discogs lane got one first, and it settled the question there in a single line. This side
  /// stayed blind, and it cost an evening: "Vlaamse Diva's" sat in the facts sweep for
  /// three-quarters of an hour without one cache file being written and without one socket open to
  /// musicbrainz.org — which could mean a long queue, a stuck chain, or no request at all, and from
  /// the outside those three look identical.
  static void Function(String)? laneTrace;

  /// How many requests are waiting for a slot right now, across all lanes.
  static int _queued = 0;

  /// Hoe vaak een "busy" (503/429) geprobeerd wordt, de eerste keer meegeteld. Zie [_get].
  static const kBusyPogingen = 3;

  /// Hoe er gewacht wordt tussen twee pogingen. Een toets zet hier een kortere klok neer.
  @visibleForTesting
  static Future<void> Function(Duration) busyWacht = Future<void>.delayed;

  /// Vragen die nu onderweg zijn, op adres. Een tweede vraag naar hetzelfde adres krijgt dezelfde
  /// toekomst in plaats van een eigen plek op de baan. Gemeten op de artiestpagina (18-10-2026): de
  /// zoekvraag naar de artiest ging drie keer tegelijk uit (de discografie, Discogs via MusicBrainz en "wie is dit"),
  /// en het eerste echte antwoord kreeg pas na drie plekken op de baan een beurt.
  static final Map<String, Future<Map<String, dynamic>?>> _onderweg = {};

  /// Spaced out per host, disk-cached. Null on any failure: a missing album page is a
  /// disappointment, a crashed one is a bug.
  Future<Map<String, dynamic>?> _get(String url, {required String lane, required Duration gap}) {
    final bezig = _onderweg[url];
    if (bezig != null) {
      // Wacht hij nog achteraan en wacht er nu iemand op een scherm op: dan alsnog voor ([Wachtrij.verhoog]).
      if (heeftVoorrang) _rijen[lane]?.verhoog(url);
      return bezig;
    }
    final f = _getEcht(url, lane: lane, gap: gap);
    _onderweg[url] = f;
    f.whenComplete(() {
      _onderweg.remove(url);
    }).ignore();
    return f;
  }

  Future<Map<String, dynamic>?> _getEcht(String url, {required String lane, required Duration gap}) async {
    final cached = await _readCache(url);
    // Een echt antwoord van te lang geleden ([Versheid]). Lukt het nieuwe niet, dan blijft dit staan.
    Map<String, dynamic>? oud;
    if (cached != null) {
      final miss = _missAge(cached);
      if (miss == null) {
        final v = Versheid.nu;
        if (v == null || !await _ouderDan(url, v.grens)) return cached; // a real answer
        v.oud = true;
        if (!v.vers) return cached;
        oud = cached;
      } else
      if (miss <= (_isNotFound(cached) ? _missKeepFound : _missKeepFlaky)) {
        // Een onthouden WANKELE nee (een time-out, een 503) is nog altijd een storing en geen "bestaat niet": tellen,
        // anders lezen de vergelijkingen met [transportErrors] een uur lang "geen fout" en dus "niets gevonden"
        // (controle 06-12-2026).
        if (_isNotFound(cached)) return null;
        // Wie zelf op "Probeer opnieuw" drukt, wil voorbij die onthouden storing ([opnieuwVragen]).
        if (!vraagtOpnieuw) {
          transportErrors++;
          return null;
        }
      }
      // A remembered "no" that has had its chance to change — fall through and ask again.
    }

    try {
      final queuedAt = DateTime.now();
      _queued++;
      // A slot that never arrives has to say so ITSELF. The line below only prints once the wait is
      // over, so a lane that hangs forever prints nothing at all — and "hung lane", "long queue" and
      // "no request made" then look identical from the outside. That ambiguity cost an evening.
      var binnen = false;
      unawaited(Future<void>.delayed(const Duration(seconds: 5)).then((_) {
        if (binnen) return;
        laneTrace?.call('  [$lane] WACHT AL 5s op een slot voor ${Uri.parse(url).path} '
            '(nog $_queued in de rij)');
      }));
      await laneSlot(lane, gap, sleutel: url);
      binnen = true;
      _queued--;
      final wachtte = DateTime.now().difference(queuedAt);
      // Only when it actually cost something. A lane that hands out slots promptly says nothing, and
      // this file must not become the thing that fills warm.log.
      if (wachtte.inMilliseconds > 1500) {
        laneTrace?.call('  [$lane] ${wachtte.inSeconds}s in de rij '
            '(nog $_queued wachtend) voor ${Uri.parse(url).path}');
      }
      // "Busy" is geen antwoord maar een verzoek om het straks nog eens te proberen, en zo staat het
      // er ook: "The MusicBrainz web server is currently busy. Please try again later." Zonder
      // herkansing werd één 503 een uur lang "deze artiest bestaat niet": op 11-10-2026 om 17:54
      // mislukte het opzoeken van Serge Gainsbourg, de artiestpagina kreeg nul MusicBrainz-regels,
      // en dus stond elke plaat op het jaar van zijn digitale heruitgave (Aux armes et cætera 2003
      // in plaats van 1979). Een tweede poging een paar seconden later lukte gewoon.
      //
      // Op de `caa`-baan ook een 500, 502 en 504: daar antwoordt archive.org, en dat zegt onder last
      // gewoon "fout" waar het "straks" bedoelt. Gemeten op 12-10-2026: van 40 scanlijsten van
      // Thriller op het ritme van de kiezer kwamen er 2 terug als 500. Opnieuw gevraagd gaven ze 23
      // en 8 scans, de tweede pas bij de tweede poging (en daarna weer twee keer 500). Zonder
      // herkansing stond zo'n persing een uur lang als "geen scans" in de kiezer.
      bool straks(int s) =>
          s == 503 || s == 429 || (lane == 'caa' && (s == 500 || s == 502 || s == 504));
      var r = await http
          .get(Uri.parse(url), headers: {'User-Agent': _ua, 'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      for (var poging = 1; poging < kBusyPogingen && straks(r.statusCode); poging++) {
        final vraagt = int.tryParse(r.headers['retry-after'] ?? '');
        final wacht = Duration(seconds: (vraagt ?? 2 * poging).clamp(1, 10));
        laneTrace?.call('  [$lane] ${r.statusCode} (straks), poging ${poging + 1} van $kBusyPogingen '
            'over ${wacht.inSeconds}s voor ${Uri.parse(url).path}');
        await busyWacht(wacht);
        await laneSlot(lane, gap);
        r = await http
            .get(Uri.parse(url), headers: {'User-Agent': _ua, 'Accept': 'application/json'})
            .timeout(const Duration(seconds: 12));
      }
      // 404 from the Cover Art Archive means this pressing has no scans. Very common, and not a
      // failure — it is the signal to fall back to Discogs.
      if (r.statusCode != 200) {
        if (r.statusCode != 404) transportErrors++;
        if (oud != null) return oud;
        await _writeMiss(url, notFound: r.statusCode == 404);
        return null;
      }
      final body = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      if (body is! Map<String, dynamic>) {
        transportErrors++;
        if (oud != null) return oud;
        await _writeMiss(url, notFound: false);
        return null;
      }
      await _writeCache(url, body);
      return body;
    } catch (e) {
      laneTrace?.call('  [$lane] geen antwoord (${e.runtimeType}) voor ${Uri.parse(url).path}');
      transportErrors++;
      if (oud != null) return oud;
      await _writeMiss(url, notFound: false);
      return null;
    }
  }

  Future<bool> _ouderDan(String url, Duration grens) async {
    try {
      return DateTime.now().difference(await _cacheFile(url).lastModified()) > grens;
    } on FileSystemException {
      return false;
    }
  }

  /// Requests that came back without a usable answer for a reason other than "this does not exist".
  ///
  /// A timeout, a DNS failure, a 503, a body that is not JSON — every one of those arrives at the
  /// caller as the same `null` a clean 404 produces, because [_get] swallows everything and never
  /// throws. Anything that needs to tell "the network is broken" from "the catalogue has never heard
  /// of this record" has to read this; there is no exception to catch.
  ///
  /// That distinction is not academic. The warmer's outage guard exists so that one offline launch
  /// cannot mark a whole library as "nothing found" for a day, and a guard that reads exceptions
  /// reads something that never happens.
  ///
  /// Static and monotonic: callers snapshot it before a lookup and compare after. A 404 deliberately
  /// does not count — the Cover Art Archive answers 404 for most pressings, and that is an answer.
  static int transportErrors = 0;

  Future<Map<String, dynamic>?> _ws(String url) => _get(url, lane: 'ws', gap: _wsGap);

  /// Een blad van alle officiële uitgaven op naam van [mbid], met hun tracklijst, vanaf nummer [vanaf]; null als
  /// MusicBrainz niet antwoordde. Voor het zoeken van een liedje bij een artiest (artiest_liedjes_dienst.dart).
  ///
  /// Een blad geeft er vaak minder dan 100, omdat MusicBrainz ook op nummers telt: het volgende begint bij wat er kwam.
  /// Niet in de buffer van [_get]: die verloopt nooit, en een blad is tot een halve MB. Het lezen gebeurt op een eigen draad.
  Future<({List<dynamic> uitgaven, int totaal})?> uitgavenMetNummers(String mbid, int vanaf) async {
    final url = '$_root/release?artist=$mbid&inc=recordings+release-groups+media&status=official'
        '&fmt=json&limit=100&offset=$vanaf';
    for (var poging = 1; poging <= kBusyPogingen; poging++) {
      await laneSlot('ws', _wsGap, sleutel: url);
      final http.Response r;
      try {
        r = await http
            .get(Uri.parse(url), headers: {'User-Agent': _ua, 'Accept': 'application/json'})
            .timeout(const Duration(seconds: 30));
      } catch (e) {
        laneTrace?.call('  [ws] geen antwoord (${e.runtimeType}) voor de uitgaven van $mbid vanaf $vanaf');
        return null;
      }
      if (r.statusCode == 200) {
        final j = await _leesOpEigenDraad(r.bodyBytes);
        final uitgaven = j?['releases'];
        return uitgaven is! List ? null : (uitgaven: uitgaven, totaal: (j!['release-count'] as num?)?.toInt() ?? 0);
      }
      if (r.statusCode != 503 && r.statusCode != 429) return null;
      if (poging < kBusyPogingen) {
        final vraagt = int.tryParse(r.headers['retry-after'] ?? '');
        await busyWacht(Duration(seconds: (vraagt ?? 2 * poging).clamp(1, 10)));
      }
    }
    return null;
  }

  // Los van dit object: een functie die naar een andere draad gaat, neemt anders alles mee waar ze in staat.
  static Future<Map<String, dynamic>?> _leesOpEigenDraad(List<int> bytes) => Isolate.run(() {
        try {
          final j = jsonDecode(utf8.decode(bytes, allowMalformed: true));
          return j is Map<String, dynamic> ? j : null;
        } on FormatException {
          return null;
        }
      });

  /// Het Wikidata-nummer van deze artiest, als MusicBrainz er een kent.
  ///
  /// **De weg naar een Wikipedia-artikel loopt hierlangs, en niet over de naam.** Zoeken op naam
  /// levert naamgenoten op — dezelfde val als bij [resolveArtist], waar "Backstreet" niet
  /// "Backstreet Girls" mag worden. Via het nummer is er niets te raden.
  ///
  /// GEMETEN op 10-09-2026: `inc=url-rels` voor Michael Jackson geeft 73 verwijzingen, waaronder
  /// wél een van het soort `wikidata` (Q2831) en géén van het soort `wikipedia`. Wikidata is dus de
  /// enige betrouwbare tussenstap; van daaruit geeft één verzoek de titel in elke taal.
  ///
  /// **Hier en niet in `wikipedia.dart`.** [_get] bezit de `ws`-lane, de User-Agent, de cache in
  /// `<appDir>/musicbrainz` en beide misduren. Dat in een tweede bestand overdoen geeft
  /// musicbrainz.org twee wachtrijen die allebei denken dat ze beleefd zijn — precies de storing
  /// die honderd regels hierboven beschreven staat.
  /// Het nummer waaronder MusicBrainz deze artiest nu kent. Een nummer dat in een ander is opgegaan (samengevoegd), geeft
  /// dat andere. Null als MusicBrainz niet antwoordde of hem niet kent. Dezelfde vraag als [wikidataId], dus uit dezelfde
  /// buffer.
  Future<String?> huidigNummer(String mbid) async {
    final id = mbid.trim();
    if (id.isEmpty) return null;
    final body = await _ws('$_root/artist/$id?inc=url-rels&fmt=json');
    final nu = (body?['id'] as String?)?.trim().toLowerCase();
    return nu == null || nu.isEmpty ? null : nu;
  }

  Future<String?> wikidataId(String mbid) async {
    final id = mbid.trim();
    if (id.isEmpty) return null;
    final body = await _ws('$_root/artist/$id?inc=url-rels&fmt=json');
    return wikidataUitRelaties((body?['relations'] as List?) ?? const []);
  }

  /// Alle andere pagina's van deze artiest die MusicBrainz kent, in één vraag — dezelfde als [wikidataId] en
  /// [discogsArtistIds], dus uit dezelfde buffer. Null als MusicBrainz niet antwoordde.
  Future<({List<int> discogs, List<int> deezer, String? wikidata})?> verwijzingen(String mbid) async {
    final id = mbid.trim();
    if (id.isEmpty) return null;
    final body = await _ws('$_root/artist/$id?inc=url-rels&fmt=json');
    if (body == null) return null;
    final rels = (body['relations'] as List?) ?? const [];
    return (discogs: discogsIdsUitRelaties(rels), deezer: deezerIdsUitRelaties(rels), wikidata: wikidataUitRelaties(rels));
  }

  /// Wie er bij MusicBrainz bij deze Deezer-pagina's hoort ([deezerKoppelingenUit]). Hoogstens vijftig tegelijk: meer past niet
  /// in één adres. Een pagina die hij niet kent ontbreekt in het antwoord.
  Future<Map<int, List<MbArtist>>> artiestenBijDeezer(List<int> ids) async {
    if (ids.isEmpty) return const {};
    final adressen = [
      for (final id in ids.take(50)) 'resource=${Uri.encodeQueryComponent('https://www.deezer.com/artist/$id')}',
    ];
    return deezerKoppelingenUit(await _ws('$_root/url?${adressen.join('&')}&inc=artist-rels&fmt=json'));
  }

  /// Het Discogs-nummer van deze artiest, als MusicBrainz er een kent.
  ///
  /// **Waarom via MusicBrainz en niet op naam.** Discogs nummert naamgenoten: "Oasis" is daar een
  /// Belgisch tranceproject (26794), de band uit Manchester heet "Oasis (2)" (140140). De zoektocht
  /// op naam nam de eerste die EXACT "Oasis" heette — het tranceproject. Gemeten op 25-09-2026: de
  /// artiestpagina van Oasis kreeg zo "Ook in: Tony Varone · Cl. Sacchi · Peter Peyskens", één
  /// Discogs-regel in plaats van honderden, en geen enkele Discogs-hoes. MusicBrainz verwijst
  /// rechtstreeks naar `discogs.com/artist/140140`.
  ///
  /// Dezelfde respons als [wikidataId], dus na het eerste bezoek uit de cache en zonder verzoek.
  Future<int?> discogsArtistId(String mbid) async => (await discogsArtistIds(mbid)).firstOrNull;

  /// Alle Discogs-pagina's die MusicBrainz bij deze artiest noemt ([discogsIdsUitRelaties]).
  Future<List<int>> discogsArtistIds(String mbid) async {
    final id = mbid.trim();
    if (id.isEmpty) return const [];
    final body = await _ws('$_root/artist/$id?inc=url-rels&fmt=json');
    return discogsIdsUitRelaties((body?['relations'] as List?) ?? const []);
  }

  // ── Cache ───────────────────────────────────────────────────────────────────
  // The data barely changes and the request budget is the scarce thing, so everything fetched is
  // kept. Once a library has been browsed it can be browsed again offline.
  String get _dir => '$appDir${Platform.pathSeparator}musicbrainz';

  File _cacheFile(String url) =>
      File('$_dir${Platform.pathSeparator}${sha1.convert(utf8.encode(url))}.json');

  Future<Map<String, dynamic>?> _readCache(String url) async {
    try {
      final f = _cacheFile(url);
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String url, Map<String, dynamic> body) async {
    try {
      await Directory(_dir).create(recursive: true);
      await _cacheFile(url).writeAsString(jsonEncode(body));
    } catch (_) {/* a cache that can't be written is not a reason to fail the call */}
  }

  // ── Remembering a "no" ──────────────────────────────────────────────────────
  // Only answers used to be kept, so a 503 from the rate limiter, a timeout, or one offline moment
  // left nothing behind and the whole six-request chain was paid again at the next album open —
  // forever, because it never got far enough to cache anything. A refusal is information too.
  //
  // Two lifetimes, because two different things are being remembered. "This pressing has no scans"
  // is a fact about the archive and rarely changes; "the server would not talk to me" is about this
  // minute, and holding on to it for a day would leave the app blind long after the outage passed.
  static const _missKey = '_miss';
  static const _notFoundKey = '_notfound';
  static const _missKeepFound = Duration(days: 7);
  static const _missKeepFlaky = Duration(hours: 1);

  /// How long ago this entry recorded a refusal, or null if it is a real answer.
  ///
  /// A marker is exactly `{_miss: ms}` plus an optional flag, so it cannot be confused with a
  /// MusicBrainz document — which is never that small and never carries these keys.
  static Duration? _missAge(Map<String, dynamic> j) {
    final ts = j[_missKey];
    if (ts is! num || j.length > 2) return null;
    return Duration(milliseconds: DateTime.now().millisecondsSinceEpoch - ts.toInt());
  }

  static bool _isNotFound(Map<String, dynamic> j) => j[_notFoundKey] == true;

  Future<void> _writeMiss(String url, {required bool notFound}) => _writeCache(url, {
        _missKey: DateTime.now().millisecondsSinceEpoch,
        if (notFound) _notFoundKey: true,
      });

  /// Lucene needs its own punctuation escaped, or a title with a colon in it — *Interstella 5555:
  /// The Story* — becomes a field query and matches nothing.
  ///
  /// Een los streepje (" - ") gaat eruit: daarmee vindt MusicBrainz niets, ook al is de plaat er. "HIStory - Past, Present
  /// And Future - Book I" gaf er nul, zonder streepjes de echte (gemeten 31-12-2026).
  static String _lucene(String s) => s.replaceAll(RegExp(r'\s+[-–—]\s+'), ' ').replaceAllMapped(
      RegExp(r'([+\-!(){}\[\]^"~*?:\\/]|&&|\|\|)'), (m) => '\\${m[0]}');

  // ── Releases ────────────────────────────────────────────────────────────────

  /// Pressings of a record, best first.
  ///
  /// The search response already carries format, country, track count and date, so ranking costs no
  /// extra request — the thing that makes the Discogs path walk masters and versions one at a time.
  Future<List<MbRelease>> searchReleases(String artist, String album,
      {int expectedTracks = 0, int max = 25}) async {
    if (album.trim().isEmpty) return const [];
    final q = artist.trim().isEmpty
        ? 'release:"${_lucene(album.trim())}"'
        : 'artist:"${_lucene(artist.trim())}" AND release:"${_lucene(album.trim())}"';
    final body = await _ws('$_root/release/?query=${Uri.encodeQueryComponent(q)}&fmt=json&limit=$max');
    final list = body?['releases'] as List<dynamic>? ?? const [];
    final out = <MbRelease>[];
    for (final r in list) {
      if (r is Map<String, dynamic>) out.add(MbRelease.from(r));
    }
    return orderByPreference(out, expectedTracks: expectedTracks);
  }

  /// One pressing, fully loaded: tracklist with timings, label, catalogue number, release group.
  Future<MbRelease?> release(String mbid) async {
    if (mbid.trim().isEmpty) return null;
    final body = await _ws(
        '$_root/release/${mbid.trim()}?fmt=json&inc=recordings+artist-credits+labels+release-groups');
    return body == null ? null : MbRelease.from(body);
  }

  /// The URL for a release-group browse. Built in one place so a test can ask for the same string
  /// this does, instead of being a copy that drifts.
  ///
  /// The parameter ORDER is load-bearing. The disk cache is keyed on sha1 of the whole URL, so
  /// reordering the query string silently throws away every cached browse on every machine.
  @visibleForTesting
  String editionsUrl(String releaseGroupId, {int max = 100, bool tracklists = false}) =>
      '$_root/release?release-group=${releaseGroupId.trim()}'
      '&fmt=json&inc=media+labels+artist-credits${tracklists ? '+recordings' : ''}&limit=$max';

  /// Every pressing of a record, in one request.
  ///
  /// With [tracklists] the browse also asks for `recordings`, and every pressing comes back with
  /// its tracks already in it. That removes four of the six requests an album used to cost: the
  /// browse without it returns `media[].track-count` but no `media[].tracks`, so [tracklistOf] had
  /// to fetch each shortlisted pressing separately at 1.1 s apart. Measured: the bigger browse is
  /// 145 kB against 18 kB and takes 0.33 s against 0.21 s — still faster than ONE of the four
  /// lookups it replaces. [MbRelease.from] parses it unchanged.
  ///
  /// Off by default: the pressing gallery ([editionChoices]) wants the small answer.
  Future<List<MbRelease>> editionsOf(String releaseGroupId,
      {int max = 100, bool tracklists = false}) async {
    if (releaseGroupId.trim().isEmpty) return const [];
    List<MbRelease> parse(Map<String, dynamic>? body) => [
          for (final r in (body?['releases'] as List<dynamic>? ?? const []))
            if (r is Map<String, dynamic>) MbRelease.from(r),
        ];

    if (!tracklists) {
      return orderByPreference(parse(await _ws(editionsUrl(releaseGroupId, max: max))));
    }

    final rich = await _ws(editionsUrl(releaseGroupId, max: max, tracklists: true));
    var out = parse(rich);

    // The server caps a browse at roughly 500 tracks total and truncates SILENTLY — `release-count`
    // keeps reporting the true number. Measured on Thriller: 41 of 85 come back. That matters
    // because the shortlist ranks over ALL pressings, so a truncated roster could pick a different
    // pressing than before. Never split mid-release, though: what does come back is complete.
    final total = (rich?['release-count'] as num?)?.toInt() ?? 0;
    // `rich == null` is its own case and NOT a special one to skip: the big request failed outright
    // — a timeout, a 503, no network — and that is exactly when the smaller one is worth trying.
    // Folding it into the arithmetic below does the opposite of what it looks like: `total` is then
    // 0, `0 < 0` is false, and a failed browse silently returns nothing where the old code would
    // have returned the roster. A machine with no network passed this locally and CI caught it.
    final truncated = rich == null || out.length < (total < max ? total : max);
    if (truncated) {
      // Fetch the plain roster for the full, correctly ordered list, and graft the tracklists we
      // already paid for onto it by mbid. Iterating the PLAIN list is the point: orderByPreference
      // sorts, Dart's sort is not stable, and a record with genuinely tied pressings has its winner
      // decided by input order. Same order in, same pressing out.
      final plain = parse(await _ws(editionsUrl(releaseGroupId, max: max)));
      if (plain.isNotEmpty) {
        final withTracks = {for (final r in out) r.mbid: r};
        out = [for (final r in plain) withTracks[r.mbid] ?? r];
      }
    }
    return orderByPreference(out);
  }

  /// CD first, digital last, documented before stubs — the shared preference in
  /// [releaseFormatOrder], applied to MusicBrainz's own format names.
  ///
  /// [expectedTracks] drops the pressings that are a different record: a single or a sampler filed
  /// under the same release group, or a box set that carries two albums. Both directions matter —
  /// checking only for "too few" let *Discovery* land on a double CD that was also Homework.
  /// Which release group describes this record — the album, or the single of the same name?
  ///
  /// They exist side by side more often than you would think. Daniel Bedingfield has two groups
  /// called "Gotta Get Thru This": a Single from 2001 that is eight versions of one song, and the
  /// Album from 2002 that the song is track 3 of. Taking the first group that is not a compilation
  /// picked the single, so a sixteen-track record was described by a two-track sleeve — and the
  /// album's own cover could not be found either.
  ///
  /// [isCompilation] cannot answer this: it reads the SECONDARY types, and Single is a PRIMARY one.
  ///
  /// Asked from what the library already decided — a record filed as an album wants an Album group,
  /// a loose track wants a Single. Falls back rather than refusing: a record described by the wrong
  /// kind of group is still more use than a record with no tracklist at all.
  ///
  /// [titel]: hoe jouw plaat heet. Die gaat voor op de soort: op "janet." zet MusicBrainz *Janet Jackson* uit 1982 bovenaan
  /// (01-01-2027).
  static MbReleaseGroup? pickReleaseGroup(List<MbReleaseGroup> groups, {required bool single, String? titel}) =>
      rangschikGroepen(groups, single: single, titel: titel).firstOrNull;

  /// Alle platen, de beste kans eerst.
  static List<MbReleaseGroup> rangschikGroepen(List<MbReleaseGroup> groups, {required bool single, String? titel}) {
    final want = single ? 'single' : 'album';
    int soort(MbReleaseGroup g) {
      if (g.isCompilation) return 3;
      if (g.primaryType.toLowerCase() != want) return 2;
      return g.secondaryTypes.isEmpty ? 0 : 1; // live, een film, een remixplaat
    }

    final l = [
      for (final (i, g) in groups.indexed) (g: g, titel: titelRang(g.title, titel), soort: soort(g), i: i),
    ]..sort((a, b) => a.titel != b.titel
        ? a.titel.compareTo(b.titel)
        : a.soort != b.soort
            ? a.soort.compareTo(b.soort)
            : a.i.compareTo(b.i));
    return [for (final x in l) x.g];
  }

  /// 0 voor precies [titel], 1 voor een andere uitgave ervan, 2 voor een andere plaat.
  static int titelRang(String hunne, String? titel) => titel == null || normKey(hunne) == normKey(titel)
      ? 0
      : zelfdePlaatTitel(titel, hunne)
          ? 1
          : 2;

  static List<MbRelease> orderByPreference(List<MbRelease> all, {int expectedTracks = 0}) {
    final out = [
      for (final r in all)
        // Dezelfde formule als Discogs gebruikt, uit release_format.dart. Hier stond een eigen kopie
        // van precies dezelfde ongelijkheden.
        if (r.mbid.isNotEmpty &&
            (expectedTracks <= 0 || r.trackCount == 0 || fitsTrackCount(r.trackCount, expectedTracks)))
          r
    ];
    out.sort((a, b) {
      // Nooit een Japanse persing vooraan, ook niet als het de oudste cd is ([isJapansePersing]).
      final byJapan = (isJapansePersing(a.country) ? 1 : 0).compareTo(isJapansePersing(b.country) ? 1 : 0);
      if (byJapan != 0) return byJapan;
      // Official beats a bootleg or a promo for describing what the record is.
      final byStatus = ((a.status ?? '') == 'Official' ? 0 : 1)
          .compareTo((b.status ?? '') == 'Official' ? 0 : 1);
      final byFormat = releaseFormatRank(a.major).compareTo(releaseFormatRank(b.major));
      // A documented CD must beat an undocumented one, but never let an undocumented digital entry
      // jump a documented CD — the format preference is the stronger of the two.
      if (byFormat != 0) return byFormat;
      if (byStatus != 0) return byStatus;
      final byDoc = (a.isDocumented ? 0 : 1).compareTo(b.isDocumented ? 0 : 1);
      if (byDoc != 0) return byDoc;
      // Oldest first: the original pressing describes the record, a 2015 repress describes itself.
      return (a.year ?? 9999).compareTo(b.year ?? 9999);
    });
    return out;
  }

  // ── Searching ───────────────────────────────────────────────────────────────
  //
  // What MusicBrainz is and is not good at, measured rather than assumed.
  //
  // It has NO popularity signal whatsoever — its scoring is pure Lucene text matching. Searching
  // "thriller" returns Part Chimp, Swoop and Eddie & the Hot Rods before Michael Jackson, and
  // "quit playing games" returns Mar.Ko and The Baseballs before the Backstreet Boys. Used as a
  // bare search box it would make finding a famous record HARDER, not easier.
  //
  // Its strength is the opposite shape: given an artist, it hands over everything. The complete
  // 24-album Backstreet Boys discography comes back in 71 ms, including the regional oddities
  // ("Very Best 2000", "Bubble Tea Jams 2000") that a streaming catalogue has never heard of.
  //
  // So queries are scoped by artist wherever an artist can be found. `artist:"Michael Jackson" AND
  // releasegroup:"Thriller"` puts the right record first at score 100; the same query without the
  // artist does not find it at all.

  /// Artists matching a name. The one search MusicBrainz is unambiguously good at as-is.
  Future<List<MbArtist>> searchArtists(String q, {int max = 12}) async {
    if (q.trim().isEmpty) return const [];
    final body = await _ws(
        '$_root/artist/?query=${Uri.encodeQueryComponent(_lucene(q.trim()))}&fmt=json&limit=$max');
    final list = body?['artists'] as List<dynamic>? ?? const [];
    return [
      for (final a in list)
        if (a is Map<String, dynamic>) MbArtist.from(a)
    ];
  }

  /// The single best artist match for a name, or null.
  Future<MbArtist?> resolveArtist(String name) async {
    final hits = await searchArtists(name, max: 5);
    if (hits.isEmpty) return null;
    // An exact name match beats a higher-scoring near-miss: searching "Backstreet" must not
    // resolve to "Backstreet Girls" because it scored well on a shared word.
    final want = name.trim().toLowerCase();
    MbArtist? exact;
    for (final a in hits) {
      if (a.name.toLowerCase() == want) {
        exact = a;
        break;
      }
    }
    // De echte kan er een aanspreking voor hebben ([isAansprekingVan]). MusicBrainz kent geen fans, maar wel hoeveel platen
    // iemand heeft: "Lauryn Hill" (christelijke zangeres) één, "Ms. Lauryn Hill" veel meer. Twee vragen, alleen in dit geval.
    MbArtist? metAanspreking;
    for (final a in hits) {
      if (isAansprekingVan(a.name, name)) {
        metAanspreking = a;
        break;
      }
    }
    if (metAanspreking == null) return exact ?? hits.first;
    if (exact == null) return metAanspreking;
    final vanExact = await _aantalGroepen(exact.mbid);
    final vanAndere = await _aantalGroepen(metAanspreking.mbid);
    return vanAndere > vanExact ? metAanspreking : exact;
  }

  /// Hoeveel platen MusicBrainz van deze artiest kent, zonder ze op te halen.
  Future<int> _aantalGroepen(String mbid) async {
    final j = await _ws('$_root/release-group/?artist=${Uri.encodeQueryComponent(mbid)}&fmt=json&limit=1');
    return (j?['release-group-count'] as num?)?.toInt() ?? 0;
  }

  /// Records — not pressings — matching a title, optionally scoped to an artist.
  ///
  /// A release group is the RECORD; the releases under it are its pressings. Searching groups is
  /// what makes one card per album possible instead of one per pressing.
  Future<List<MbReleaseGroup>> searchReleaseGroups(String album,
      {String artist = '', int max = 25}) async {
    if (album.trim().isEmpty) return const [];
    final plaat = 'releasegroup:"${_lucene(album.trim())}"', a = _lucene(artist.trim());
    // `artist` is de naam zoals hij op de hoes staat, `artistname` hoe de artiest heet: *janet.* staat op naam van "Janet".
    final q = a.isEmpty ? plaat : '(artist:"$a" OR artistname:"$a") AND $plaat';
    final body =
        await _ws('$_root/release-group/?query=${Uri.encodeQueryComponent(q)}&fmt=json&limit=$max');
    final list = body?['release-groups'] as List<dynamic>? ?? const [];
    return [
      for (final g in list)
        if (g is Map<String, dynamic>) MbReleaseGroup.from(g)
    ];
  }

  /// Everything an artist released, by their id. Complete where a streaming catalogue is partial.
  ///
  /// **Doorbladeren, want honderd was niet alles.** Michael Jackson heeft er 333 en deze functie
  /// haalde er 100. Dat kost niet alleen regels maar vooral ETIKETTEN: MusicBrainz levert op dit
  /// niveau nooit een hoes, dus een groep die niet meesmelt draagt precies één ding bij — zijn
  /// `secondaryTypes`, en dat is wat live, remix en interview uit het blok Albums houdt.
  ///
  /// De EERSTE bladzijde houdt bewust exact dezelfde URL als voorheen. `_get` bewaart per adres en
  /// die bestanden verlopen nooit, dus elke eerder bezochte artiest kost daar nul verzoeken.
  ///
  /// Een halve lijst is beter dan geen lijst: valt een bladzijde weg, dan komt terug wat er al was —
  /// vroeger leverde één mislukt verzoek nul regels op. `_writeMiss` onthoudt een wankel "nee" maar
  /// een uur, dus de staart wordt bij het volgende bezoek gewoon opnieuw geprobeerd.
  ///
  /// **Per soort bij een grote catalogus** (20-10-2026). Elvis Presley heeft er 1212 (967 albums, 46
  /// ep's, 181 singles), en de eerste 500 in MusicBrainz' volgorde misten "Blue Hawaii", "G.I. Blues"
  /// en "King Creole" — met MusicBrainz als enige pad (`volgensMusicBrainz`) bestonden die platen dan
  /// niet. Zegt de eerste bladzijde meer dan [dak], dan opnieuw per soort: albums tot [albumDak], ep's
  /// en singles tot [dak]. Een kleine catalogus blijft bij die ene browse.
  Future<List<MbReleaseGroup>> discographyOf(String artistMbid,
      {int max = 100, int dak = 500, int albumDak = 1500}) async {
    if (artistMbid.trim().isEmpty) return const [];
    final out = <MbReleaseGroup>[];
    final gezien = <String>{};
    final groot = await _bladerGroepen(artistMbid, '', max: max, dak: dak, out: out, gezien: gezien);
    if (groot) {
      for (final (soort, tot) in [('album', albumDak), ('ep', dak), ('single', dak)]) {
        await _bladerGroepen(artistMbid, '&type=$soort', max: max, dak: tot, out: out, gezien: gezien);
      }
    }
    // Albums before singles and compilations, then newest first — the shape a discography reads in.
    out.sort((a, b) {
      final byKind = _kindRank(a.primaryType).compareTo(_kindRank(b.primaryType));
      if (byKind != 0) return byKind;
      return (b.firstDate ?? '').compareTo(a.firstDate ?? '');
    });
    return out;
  }

  /// De studioalbums van een artiest (releasegroepen van soort Album, zonder verzamelaar, live-plaat, soundtrack,
  /// remix, mix of demo), elk met de datum van zijn eerste uitgave: één zoekvraag, bewaard zoals elke vraag. Voor het
  /// oorspronkelijke album van een nummer (`studioalbumUitGroepen` in enrichment.dart) en het jaar in "Staat ook op…"
  /// (`platenVanOpnames` in metadata.dart): de zoekvraag op opnames geeft vooral heruitgaven terug.
  ///
  /// Een zoekvraag en geen browse: de browse op soort Album telt ook alle verzamelaars, en bij Tina Turner viel
  /// Private Dancer buiten de eerste honderd (23-10-2026). Zo zijn het er 13.
  Future<List<MbReleaseGroup>> studioalbumsVan(String artistMbid) async {
    final id = artistMbid.trim();
    if (id.isEmpty) return const [];
    final q = 'arid:$id AND primarytype:album AND NOT secondarytype:compilation AND NOT secondarytype:live '
        'AND NOT secondarytype:soundtrack AND NOT secondarytype:remix AND NOT secondarytype:dj-mix '
        'AND NOT secondarytype:demo';
    final body = await _ws('$_root/release-group/?query=${Uri.encodeQueryComponent(q)}&fmt=json&limit=100');
    final list = body?['release-groups'] as List<dynamic>? ?? const [];
    return [
      for (final g in list)
        if (g is Map<String, dynamic>) MbReleaseGroup.from(g)
    ];
  }

  /// Bladert de releasegroepen van een artiest door ([soort] = "" of "&type=album") tot [dak], in [out].
  /// Geeft terug of MusicBrainz er meer kent dan [dak].
  Future<bool> _bladerGroepen(String artistMbid, String soort,
      {required int max,
      required int dak,
      required List<MbReleaseGroup> out,
      required Set<String> gezien}) async {
    for (var offset = 0; offset < dak; offset += max) {
      // `release-group-status=website-default`: zonder groepen die alleen uit bootlegs bestaan, zoals
      // de website van MusicBrainz ze ook verbergt (20-10-2026, Saber bij Madonna: "klopt dit wel ??").
      // Zonder dit stonden "Australia Sydney Broadcast 1993", "Madonna Tokyo 1987" en "Revolutionary
      // Heart" als Album tussen de studioplaten; MusicBrainz legt "bootleg" per uitgave vast, niet per
      // groep. GEMETEN: bij Madonna 300 groepen, met deze vlag 282. Een nieuwe URL, dus de bewaarde
      // antwoorden van vóór deze vlag tellen niet meer: één nieuwe browse per artiest.
      final body = await _ws('$_root/release-group?artist=${artistMbid.trim()}&fmt=json&limit=$max'
          '&release-group-status=website-default$soort${offset == 0 ? '' : '&offset=$offset'}');
      if (body == null) break;
      final list = body['release-groups'] as List<dynamic>? ?? const [];
      for (final g in list) {
        if (g is! Map<String, dynamic>) continue;
        final rg = MbReleaseGroup.from(g);
        if (gezien.add(rg.mbid)) out.add(rg);
      }
      final totaal = (body['release-group-count'] as num?)?.toInt();
      if (offset == 0 && totaal != null && totaal > dak) {
        if (soort.isEmpty) return true;
      }
      if (list.length < max) break;
      if (totaal != null && offset + max >= totaal) break;
    }
    return false;
  }

  static int _kindRank(String t) {
    switch (t.toLowerCase()) {
      case 'album':
        return 0;
      case 'ep':
        return 1;
      case 'single':
        return 2;
      default:
        return 3;
    }
  }

  /// Recordings matching a title, scoped to an artist where one is known.
  ///
  /// [alleenAlbums]: alleen opnames die op een officieel album staan, geen verzamelaar, live-plaat of dj-mix. Bij een
  /// bekend nummer staan er tientallen live-opnames voor de studio-opname — bij Summer Of '69 kwam Reckless pas zo in
  /// beeld (23-10-2026).
  Future<List<MbRecording>> searchRecordings(String title,
      {String artist = '', int max = 25, bool alleenAlbums = false, void Function()? opStoring}) async {
    if (title.trim().isEmpty) return const [];
    var q = artist.trim().isEmpty
        ? 'recording:"${_lucene(title.trim())}"'
        : 'artist:"${_lucene(artist.trim())}" AND recording:"${_lucene(title.trim())}"';
    // Officieel, en geen verzamelaar, live-plaat of dj-mix: zonder die drie gaf Luka nog vijftien live-opnames en
    // verzamelaars, en met: Solitude Standing (23-10-2026).
    if (alleenAlbums) {
      q = '$q AND primarytype:album AND status:official'
          ' AND NOT secondarytype:compilation AND NOT secondarytype:live AND NOT secondarytype:dj-mix';
    }
    final body =
        await _ws('$_root/recording/?query=${Uri.encodeQueryComponent(q)}&fmt=json&limit=$max');
    // Op een zoekvraag antwoordt MusicBrainz altijd, ook als het niets kent. Geen antwoord is dus een storing.
    if (body == null) opStoring?.call();
    final list = body?['recordings'] as List<dynamic>? ?? const [];
    return [
      for (final r in list)
        if (r is Map<String, dynamic>) MbRecording.from(r)
    ];
  }

  // ── Cover Art Archive ───────────────────────────────────────────────────────

  /// The scans for a pressing, each saying what it is. Empty when the archive has none — which is
  /// common enough that the caller must have somewhere else to go.
  Future<List<MbImage>> art(String mbid) async {
    if (mbid.trim().isEmpty) return const [];
    final body = await _get('$_caa/release/${mbid.trim()}', lane: 'caa', gap: _caaGap);
    final list = body?['images'] as List<dynamic>? ?? const [];
    final out = <MbImage>[];
    for (final i in list) {
      if (i is! Map<String, dynamic>) continue;
      final img = MbImage.from(i);
      if (img != null) out.add(img);
    }
    return out;
  }

  /// De voorkant van een hele plaatgroep, als kleine tegel (250 px), of null.
  ///
  /// **Voor de discografie op de artiestpagina**, waar MusicBrainz-regels nooit een hoes hadden: zijn
  /// bladerlijst noemt alleen groepen, en [art] vraagt per persing. Het archief kent ook een
  /// voorkant per GROEP — het kiest er zelf een persing bij.
  ///
  /// Gemeten op 25-09-2026: van 39 live-opnames van Oasis zonder hoes hadden er 32 er hier wél een.
  /// Dat spreekt de oude aantekening in `vulHoezenAan` tegen ("0 van 25" bij de verzamelaars van
  /// Céline Dion): het hangt sterk af van de artiest, en uitproberen kost per regel één verzoek op
  /// de `caa`-baan, daarna niets meer — een echt antwoord blijft in de cache, een 404 zeven dagen.
  Future<String?> groepHoes(String groepMbid) async {
    final id = groepMbid.trim();
    if (id.isEmpty) return null;
    final body = await _get('$_caa/release-group/$id', lane: 'caa', gap: _caaGap);
    return body == null ? null : voorkantUitCaa(body);
  }

  /// Every pressing of a record, as choices the picker can offer.
  ///
  /// One release-group search plus one browse names every pressing — where the Discogs path needs
  /// a request per pressing before it can say anything at all. Measured on Adele's *30*: 289 ms
  /// for all twelve, against roughly thirteen seconds.
  ///
  /// [detail] caps how many get their scans and tracklist fetched. Those cost a request each and
  /// the browse can return a hundred pressings, so the rest are listed on what the browse already
  /// said and filled in when tapped. Without the cap the dialog would take two minutes.
  /// [onPartial] is called with the list as it fills in: once as soon as the pressings are named,
  /// then again each time a pressing's scans arrive. Same contract as the Discogs side, so the
  /// gallery can treat both sources the same way.
  Future<List<ReleaseChoice>> editionChoices(String artist, String album,
      {int max = 40,
      String? pinnedMbid,
      void Function(List<ReleaseChoice>)? onPartial,
      void Function(List<String> groepen)? onGroepen}) async {
    final out = <ReleaseChoice>[];
    final seen = <String>{};

    // EVERY offered pressing gets its scans looked up — a row saying "no cd-scan" has to mean the
    // archive was asked and had none, never that we stopped looking. That used to be capped at the
    // first eight rows because the tracklist was fetched in the same breath, and a tracklist costs a
    // request on the 1-per-second webservice lane. The scans come from the Cover Art Archive, a
    // different host on its own 250 ms lane, so asking for all of them is cheap. The tracklist is
    // now fetched only when something actually wants it — see [tracklistOf], which the
    // "take this numbering" action already calls on demand.
    /// [known] is whether this pressing's scans have actually been looked up. Without it a row that
    /// is merely still loading claims it HAS no back and no disc, which is a different statement
    /// and a false one — see [ReleaseChoice.detailed].
    ReleaseChoice? rowFor(MbRelease r, List<MbImage> images,
        {bool always = false, bool known = true}) {
      ChoiceImage? front, back, disc;
      // Voor- en achterkant op hun vaste adres, zodra MusicBrainz zegt dat ze er zijn — zonder op de
      // scanlijst te wachten, en ook als het archief die niet geeft. En dan ook ná die lijst hetzelfde
      // adres: een rij waarvan de hoes al klaargezet is, mag niet onder je vinger van adres wisselen.
      final stand = r.scanStand;
      if (stand != null && stand.voor) front = vasteScan(r.mbid, 'front');
      if (stand != null && stand.achter) back = vasteScan(r.mbid, 'back');
      for (final i in images) {
        // The archive states what each scan IS — Front, Back, Medium — so nothing here is inferred
        // from pixels. That matters: the Escape CD is a white disc on a white scanner bed, and no
        // brightness test can tell it from a blank booklet page. A stated fact can.
        front ??= i.isFront ? ChoiceImage(i.full, i.thumb) : null;
        back ??= i.isBack ? ChoiceImage(i.full, i.thumb) : null;
        disc ??= i.isDisc ? ChoiceImage(i.full, i.thumb) : null;
      }
      // A stub nobody has filled in: no format, no country, no catalogue number, no year AND no
      // scans. It would draw as a blank row offering nothing to choose on. The pinned pressing is
      // shown regardless — the user's own choice is never hidden, however thin its entry.
      final blank = r.format.isEmpty &&
          (r.country ?? '').isEmpty &&
          (r.catno ?? '').isEmpty &&
          r.year == null &&
          front == null &&
          back == null &&
          disc == null;
      if (blank && !always) return null;
      return ReleaseChoice(
        source: EditionSource.musicbrainz,
        mbid: r.mbid,
        format: r.format,
        label: r.label,
        catno: r.catno,
        country: r.country,
        barcode: r.barcode,
        year: r.year,
        front: front,
        back: back,
        disc: disc,
        detailed: known,
      );
    }

    // Every pressing worth offering, in the order it should be shown, before a single scan is
    // fetched. Naming them costs nothing beyond the browse that already ran.
    final candidates = <(MbRelease, bool)>[];
    void offer(MbRelease r, {bool always = false}) {
      if (r.mbid.isEmpty || !seen.add(r.mbid)) return;
      candidates.add((r, always));
    }

    // The pressing the user already chose is always offered, whether or not it would have made the
    // cut — their own choice missing from the list of choices is the one unacceptable outcome.
    String? pinnedGroup;
    if (pinnedMbid != null && pinnedMbid.isNotEmpty) {
      final p = await release(pinnedMbid);
      if (p != null) {
        offer(p, always: true);
        // A lookup already asks for `release-groups`, so this costs nothing extra — and it is the
        // answer the search below spends ten to twenty seconds arriving at.
        pinnedGroup = (p.releaseGroupId ?? '').isEmpty ? null : p.releaseGroupId;
      }
    }

    // With a pin there is nothing to search FOR: the user named a pressing, and a pressing belongs
    // to exactly one release group, which the lookup above already told us. That matters because
    // MusicBrainz's `?query=` endpoint is by far the slowest thing in opening this dialog —
    // measured on the same album, four times over: 44 ms, 12.1 s, 15.9 s, 17.9 s, while resolving
    // the group straight from the pinned release took 48–232 ms. Nothing was shown until it
    // answered, so the gallery looked broken for a quarter of a minute at a time.
    final List<MbReleaseGroup> ranked;
    if (pinnedGroup != null) {
      ranked = const [];
    } else {
      final groups = await searchReleaseGroups(album, artist: artist);
      if (groups.isEmpty) return out;
      // A compilation carrying the album's name is not the album. Studio records first.
      ranked = rangschikGroepen(groups, single: false, titel: album);
    }

    // Welke releasegroepen dit album zijn, voor wie er ook mee verder kan: TheAudioDB zoekt erop, en
    // daar doet een andere spelling van de artiestnaam niet mee ("Amir" tegen "Amir Haddad").
    onGroepen?.call([if (pinnedGroup != null) pinnedGroup, for (final g in ranked.take(2)) g.mbid]);

    // The pinned pressing's own group first, then the ranked search results — which is only ever one
    // or the other, but written as one loop so the browse and the row cap behave identically.
    for (final g in [
      if (pinnedGroup != null) MbReleaseGroup(pinnedGroup, album, artist, '', 'Album'),
      ...ranked.take(2),
    ]) {
      if (candidates.length >= max) break;
      // No track-count filter here, deliberately. Every release in a group IS this record, so a
      // count that differs is a different PRESSING — the 16-track European edition of Escape, the
      // 13-track American one — and those are precisely the choices worth offering. Filtering them
      // is what hid the only pressing whose disc had been scanned.
      for (final e in orderByPreference(await editionsOf(g.mbid))) {
        if (candidates.length >= max) break;
        offer(e);
      }
    }

    // Rows first, scans afterwards.
    //
    // Naming the pressings costs nothing beyond the browse that already ran, so the list can be on
    // screen while the archive is still being asked about the artwork. It used to be the other way
    // round — every scan lookup finished before a single row was built — and since a Cover Art
    // Archive lookup takes one to two seconds, that was most of the wait spent on a spinner.
    //
    // A row only ever APPEARS. Before its scans are known a pressing is offered on its own details
    // (format, country, catalogue number, year); one with none of those waits until its scans turn
    // up, because a row that shows itself and then vanishes is worse than one that arrives late.
    final scans = <String, List<MbImage>>{};
    List<ReleaseChoice> build() {
      final rows = <ReleaseChoice>[];
      for (final (r, always) in candidates) {
        if (rows.length >= max) break;
        final asked = scans.containsKey(r.mbid);
        final row = rowFor(r, scans[r.mbid] ?? const [], always: always, known: asked);
        if (row != null) rows.add(row);
      }
      return rows;
    }

    // Wat MusicBrainz zelf al over de scans zegt, hoeft het archief niet te horen: dat is een beurt
    // op de baan en één tot vier seconden wachten op archive.org, als die al antwoordt. Geen scans
    // (bij Thriller 9 van de 40), of alleen een voor- en achterkant: die rij is meteen beantwoord.
    // Zie [MbRelease.scanlijstNodig].
    for (final (r, _) in candidates) {
      if (!r.scanlijstNodig) scans[r.mbid] = const <MbImage>[];
    }
    onPartial?.call(build());
    await Future.wait([
      for (final (r, _) in candidates)
        if (r.scanlijstNodig)
          art(r.mbid).then((imgs) {
            scans[r.mbid] = imgs;
            onPartial?.call(build());
          }).catchError((_) {
            scans[r.mbid] = const <MbImage>[];
          }),
    ]);
    out.addAll(build());
    return out;
  }

  /// The tracklist of a pressing, fetching it only if the caller does not already have it.
  Future<List<ChoiceTrack>> tracklistOf(MbRelease r) async {
    final full = r.tracks.isNotEmpty ? r : await release(r.mbid);
    return [
      for (final t in (full?.tracks ?? const <MbTrack>[]))
        if (t.title.isNotEmpty)
          ChoiceTrack(t.position, t.title, t.seconds, disc: t.disc, artist: t.artist)
    ];
  }

  Future<Uint8List?> fetchImage(String url) async {
    try {
      final r = await http
          .get(Uri.parse(url), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 20));
      return r.statusCode == 200 && r.bodyBytes.length > 500 ? r.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Zo groot mag het origineel van een achterkant zijn — zie [fetchGrootste].
  static const kGrootsteBytes = 8 * 1024 * 1024;

  /// [i] op zijn grootst: de upload zelf als die onder [maxBytes] blijft, anders de 1200 van het archief.
  ///
  /// Voor de achterkant. Saber, 20-10-2026: "achterkant of musicbrainz of discogs hoogste resolutie". De
  /// 1200 blijft de standaard voor de rest ([MbImage.full]): een cd-scan was in het origineel 11,8 MB.
  Future<Uint8List?> fetchGrootste(MbImage i, {int maxBytes = kGrootsteBytes}) async {
    if (i.url.isNotEmpty && i.url != i.full) {
      final b = await _haalTot(i.url, maxBytes);
      if (b != null) return b;
    }
    return fetchImage(i.full);
  }

  /// Een scan voor het boekje. Anders dan bij [fetchImage] is "de bron antwoordt niet" hier iets anders dan "die is er niet":
  /// bij het eerste komt het boekje later nog eens aan de beurt, bij het tweede niet. Eén herkansing: van dertien scans kwam er
  /// ooit een niet aan, en de tweede keer wel.
  Future<({Uint8List? data, bool storing})> haalScan(String url, {int maxBytes = 40 * 1024 * 1024}) async {
    for (var poging = 0; poging < 2; poging++) {
      if (poging > 0) await busyWacht(const Duration(milliseconds: 800));
      final c = http.Client();
      final klok = Stopwatch()..start();
      try {
        final r = await c
            .send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = _ua)
            .timeout(const Duration(seconds: 20));
        if (r.statusCode >= 500 || r.statusCode == 429) continue;
        if (r.statusCode != 200 || (r.contentLength ?? 0) > maxBytes) return (data: null, storing: false);
        final b = BytesBuilder(copy: false);
        await for (final stuk in r.stream.timeout(const Duration(seconds: 20))) {
          b.add(stuk);
          if (klok.elapsed > const Duration(minutes: 2)) throw TimeoutException('te traag');
          if (b.length > maxBytes) return (data: null, storing: false);
        }
        return (data: b.length > 500 ? b.takeBytes() : null, storing: false);
      } catch (_) {
        // Time-out, geen netwerk, halverwege afgebroken: nog één keer.
      } finally {
        c.close();
      }
    }
    return (data: null, storing: true);
  }

  /// Hoe groot een scan is. Dat staat vooraan in het bestand: zodra het er is, hangt de app op. Null als het niet te zien is.
  Future<({int w, int h})?> maatVan(String url) async {
    final c = http.Client();
    try {
      final r = await c
          .send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = _ua)
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      final b = BytesBuilder();
      var kijk = 16 * 1024;
      await for (final stuk in r.stream.timeout(const Duration(seconds: 20))) {
        b.add(stuk);
        if (b.length < kijk) continue;
        final m = imageSize(b.toBytes());
        if (m != null || b.length > 2 * 1024 * 1024) return m;
        kijk = b.length * 2;
      }
      return b.length > 30 ? imageSize(b.toBytes()) : null;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  Future<Uint8List?> _haalTot(String url, int maxBytes) async {
    final c = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(url))..headers['User-Agent'] = _ua;
      final res = await c.send(req).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200 || (res.contentLength ?? 0) > maxBytes) return null;
      final b = BytesBuilder(copy: false);
      await for (final d in res.stream.timeout(const Duration(seconds: 30))) {
        b.add(d);
        if (b.length > maxBytes) return null;
      }
      final bytes = b.takeBytes();
      return bytes.length > 500 ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }
}
