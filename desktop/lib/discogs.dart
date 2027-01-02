import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'artwork.dart';
import 'beeldmaat.dart' show imageSize;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute, listEquals, visibleForTesting;
import 'package:http/http.dart' as http;

import 'cache_snoei.dart' show gezienMerk;
import 'scans_vooraf.dart' show Voorafstand;
import 'catalog.dart';
import 'cd_uitsnede.dart';
import 'discography.dart';
import 'editions.dart';
// Mutual with enrichment.dart, which delegates its cover search here. Deliberate: TheAudioDB's album
// entry holds the back cover and the disc, CoverEnricher.albumInfo already fetches and CACHES that
// entry for the page's blurb, and reading it here reuses that one request instead of asking the same
// endpoint a second time per album. Dart resolves import cycles between libraries without complaint.
import 'enrichment.dart';
import 'musicbrainz.dart';
import 'organize.dart';
import 'release_format.dart';
import 'release_format.dart' as fmt;
import 'settings.dart';
import 'paths.dart';
import 'vinyl_bestaan.dart' show kVinylPaginas;
import 'voorrang.dart';
import 'radiostijl.dart'
    show
        DiscogsUitgave,
        Zoekregel,
        genoegVoorEenJaar,
        kaleTitel,
        metHetNummer,
        samenUitgaven,
        uitgaveUitZoekregel,
        uitgaveVanArtiest;

/// De eigen single van een nummer uit een zoekuitslag van Discogs ([results], type release, soort single): de oudste
/// die naar het nummer heet en van [artiest] is — zie [DiscogsService.eigenSingle]. Geen onofficiële persing.
({String album, int? jaar})? eigenSingleUit(List<dynamic> results, String artiest, String titel) {
  final wil = normKey(kaleTitel(titel));
  if (wil.isEmpty) return null;
  ({String album, int? jaar})? beste;
  for (final r in results) {
    if (r is! Map) continue;
    final t = '${r['title'] ?? ''}';
    // [uitgaveVanArtiest] kent ook "The Pretenders" voor "Pretenders", en "Pretenders*" of "Pretenders (2)".
    if (!uitgaveVanArtiest(t, artiest)) continue;
    final streep = t.indexOf(' - ');
    final plaat = (streep > 0 ? t.substring(streep + 3) : t).trim();
    if (normKey(kaleTitel(plaat)) != wil) continue;
    final soort = [for (final f in (r['format'] as List? ?? const [])) '$f'.toLowerCase()];
    if (!soort.any((f) => f == 'single' || f == 'maxi-single') || soort.contains('unofficial release')) continue;
    final jaar = int.tryParse('${r['year'] ?? ''}');
    final j = jaar != null && jaar > 1900 ? jaar : null;
    final b = beste;
    if (b == null || (j != null && (b.jaar == null || j < b.jaar!))) beste = (album: plaat, jaar: j);
  }
  return beste;
}

/// De eerste beelden van een Discogs-persing en wat elk is — zie `DiscogsService._discogsBeelden`.
typedef _DiscogsBeelden = ({List<Uint8List?> datas, ({int? front, int? back, int? disc}) guessed});

/// One image a release or an artist offers. Discogs doesn't say what a picture IS beyond
/// primary/secondary — a release's secondaries are the back, the disc and the booklet, an artist's
/// are simply more photos — so the app decides what to use each one for, and so can the user.
class DiscogsImage {
  final String uri, thumb;
  final int width, height;
  final bool primary;
  const DiscogsImage(this.uri, this.thumb, this.width, this.height, this.primary);

  bool get isSquarish => height > 0 && (width / height - 1).abs() < .12;
  bool get isWide => height > 0 && width / height > 1.4;

  static DiscogsImage? from(Map<String, dynamic> j) {
    final uri = j['uri'] as String?;
    if (uri == null || uri.isEmpty) return null;
    return DiscogsImage(
      uri,
      (j['uri150'] as String?) ?? uri,
      (j['width'] as num?)?.toInt() ?? 0,
      (j['height'] as num?)?.toInt() ?? 0,
      (j['type'] as String?) == 'primary',
    );
  }

  Map<String, dynamic> toJson() => {
    'uri': uri,
    'thumb': thumb,
    'width': width,
    'height': height,
    'primary': primary,
  };
  static DiscogsImage fromJson(Map<String, dynamic> j) => DiscogsImage(
    j['uri'] as String? ?? '',
    j['thumb'] as String? ?? '',
    (j['width'] as num?)?.toInt() ?? 0,
    (j['height'] as num?)?.toInt() ?? 0,
    j['primary'] as bool? ?? false,
  );
}

/// De plaats van een medley ("index" bij Discogs): die van zijn eerste deel, want de medley zelf heeft er geen.
///
/// Saber, 01-12-2026, Drake — Take Care op LP (3294598): "Marvins Room / Buried Alive (Interlude)" en "Cameras / Good
/// Ones Go (Interlude)" staan daar als index met twee delen, B2a/B2b en C3a/C3b. Ze vielen weg, en de plaat telde vijftien
/// nummers in plaats van zeventien — op de cd staan ze als gewone nummers.
String _indexPlaats(Map<String, dynamic> t) {
  for (final d in (t['sub_tracks'] as List<dynamic>? ?? const [])) {
    final p = d is Map<String, dynamic> ? (d['position'] as String? ?? '').trim() : '';
    if (p.isNotEmpty) return p.replaceAll(RegExp(r'[a-z.]+$'), '');
  }
  return '';
}

/// De lengte van een medley: zijn delen samen, maar alleen als elk deel er een heeft — anders geen.
String _indexDuur(Map<String, dynamic> t) {
  final delen = [for (final d in (t['sub_tracks'] as List<dynamic>? ?? const [])) if (d is Map<String, dynamic>) d];
  if (delen.isEmpty) return '';
  var som = 0;
  for (final d in delen) {
    final s = DiscogsTrack('', '', d['duration'] as String? ?? '', const []).seconds;
    if (s == null) return '';
    som += s;
  }
  return '${som ~/ 60}:${(som % 60).toString().padLeft(2, '0')}';
}

class DiscogsTrack {
  final String position, title, duration;
  final List<String> artists; // per-track credits, for compilations and features
  const DiscogsTrack(this.position, this.title, this.duration, this.artists);

  /// Seconds, or null when Discogs has no timing for this track.
  int? get seconds {
    final p = duration.split(':').map((s) => int.tryParse(s.trim())).toList();
    if (p.any((n) => n == null) || p.isEmpty || p.length > 3) return null;
    return p.fold<int>(0, (a, n) => a * 60 + n!);
  }

  Map<String, dynamic> toJson() => {
    'position': position,
    'title': title,
    'duration': duration,
    'artists': artists,
  };
  static DiscogsTrack fromJson(Map<String, dynamic> j) => DiscogsTrack(
    j['position'] as String? ?? '',
    j['title'] as String? ?? '',
    j['duration'] as String? ?? '',
    [for (final a in (j['artists'] as List<dynamic>? ?? const [])) a.toString()],
  );
}

/// One pressing of an album, with everything the library page shows about it.
/// Wat één zoeksweep over de masters van een artiest opleverde.
///
/// Twee tabellen en geen rijen: deze sweep VULT bestaande regels aan en voegt er nooit een toe. Dat
/// onderscheid is met opzet — de zoek-endpoint kent ook persingen en heruitgaves die in een
/// discografie niets te zoeken hebben, en een lijst die van vullen naar aanvullen verschuift is niet
/// meer te verantwoorden aan wie hem leest.
class DiscogsSweep {
  /// Discogs-master-id → zijn formaat als tekst, bijvoorbeeld "Vinyl, LP, Album".
  final Map<int, String> formaatPerMaster;

  /// [discoKey] van de titel → hoes. Op sleutel en niet op id, want de regels die een hoes missen
  /// komen van MusicBrainz en dragen geen Discogs-id.
  ///
  /// Sinds 07-09-2026 is dit `cover_image` en niet meer `thumb`. GEMETEN over Sabers hele cache: van
  /// de 14451 hoezen komen er 9022 van Discogs, en die stonden er allemaal als
  /// `.../q:40/h:150/w:150/...` — een miniatuur van 150 punten op kwaliteit 40, in een tegel die tot
  /// 178 punten breed is. Deezer levert 500×500, dus naast elkaar zag je het verschil. Elk
  /// zoekresultaat draagt naast die `thumb` een `cover_image` van 600×601 op kwaliteit 90 (2829
  /// bytes tegen 82925), en die reisde al die tijd gratis mee en werd weggegooid.
  ///
  /// De maat in de URL opschroeven kan niet: `i.discogs.com` ondertekent het hele pad, inclusief
  /// `h:150/w:150`. Zelf gecontroleerd — dat geeft 403. En het onderliggende bestand
  /// (`s3://discogs-database-images/R-…jpeg`) is niet publiek: 403, 404 en 500 op de drie hosts die
  /// het ooit serveerden. De zoek-endpoint is dus de enige weg, en dit is de gratis helft ervan.
  final Map<String, String> hoesPerSleutel;

  /// Discogs-master-id → diezelfde grote hoes.
  ///
  /// Naast de titeltabel omdat titels vaak nét niet matchen: `/artists/{id}/releases` levert
  /// PERSINGEN en de zoek-endpoint MASTERS. GEMETEN op Michael Jackson: op titel matchen 56 van de
  /// 200 regels, op master-id 43, en samen 57. Twee sleutels omdat ze andere regels raken.
  final Map<int, String> hoesPerMaster;

  /// Discogs-master-id → titel, oorspronkelijk jaar en aan wie hij gecrediteerd is.
  ///
  /// **Waarom.** [DiscogsService.artistReleases] leest twee pagina's, nieuwste eerst. Serge Gainsbourg
  /// heeft er daar 5820 (59 pagina's), dus kwam er van Discogs niets van vóór 2001 binnen, en stond
  /// *Aux armes et cætera* op het jaar van zijn heruitgave. Deze zoekopdracht kent er maar 240 masters
  /// van (drie pagina's), allemaal met het jaar van de eerste uitgave — en ze is al gedaan.
  final Map<int, ({String titel, int? jaar, String artiest})> meesters;

  const DiscogsSweep(this.formaatPerMaster, this.hoesPerSleutel,
      [this.hoesPerMaster = const {}, this.meesters = const {}]);

  bool get isLeeg => formaatPerMaster.isEmpty && hoesPerSleutel.isEmpty;
}

/// Een jaartal uit een persing of master, of null. Discogs zet `year: 0` waar niemand het jaar
/// kent, en dat stond als "0 · Rock · Funk / Soul · Pop · UTV Records" boven een album op de gsm
/// (11-10-2026). Ook bij het teruglezen uit de schijfcache, want daar staan die nullen al.
int? discogsJaar(Object? v) {
  final j = DiscogsService.jaarUit(v);
  return j == null || j <= 0 ? null : j;
}

class DiscogsEdition {
  final int releaseId;
  final String format; // File / CD / Vinyl / Cassette …
  final String? label, catno, country, notes;

  /// The barcode printed on the case, from Discogs' identifiers.
  ///
  /// Worth carrying because it names the physical product rather than a database row: it is
  /// the one field that matches this exact pressing against another catalogue without
  /// guessing. booklet.dart uses it to find the same record in MusicBrainz.
  final String? barcode;

  /// When THIS pressing appeared. Not the same thing as when the record did: the digital reissue
  /// of Demon Days is from 2014, the album from 2005.
  final int? year;

  /// When the RECORD came out, from the master. This is the year an album page should lead with —
  /// leading with the pressing's year dated Demon Days to 2014 above a blurb saying 2005.
  final int? albumYear;
  final List<String> genres, styles;
  final List<DiscogsTrack> tracklist;
  final List<DiscogsImage> images;

  /// Zit er naast het geluid ook BEELD in deze uitgave — een dvd of vhs bij de cd?
  ///
  /// Alleen dan mag een positie als "DVD-3" als video gelezen worden. Uit de positie alleen is dat
  /// namelijk niet te zien: een DVD-Audio nummert net zo, en dáár staat wél muziek op. Discogs zegt
  /// het in `formats[].descriptions`, en die stonden tot nu toe niet in dit object — er werd alleen
  /// `formats.first['name']` bewaard.
  final bool beeldErbij;

  /// Hoe Discogs de plaat en de artiest noemt. Leeg bij wat vóór 3.9.866 bewaard is.
  final String titel, artiest;

  const DiscogsEdition({
    required this.releaseId,
    required this.format,
    this.beeldErbij = false,
    this.label,
    this.catno,
    this.country,
    this.notes,
    this.barcode,
    this.year,
    this.albumYear,
    this.genres = const [],
    this.styles = const [],
    this.tracklist = const [],
    this.images = const [],
    this.titel = '',
    this.artiest = '',
  });

  Map<String, dynamic> toJson() => {
    'releaseId': releaseId,
    'titel': titel,
    'artiest': artiest,
    'format': format,
    'label': label,
    'catno': catno,
    'country': country,
    'barcode': barcode,
    'notes': notes,
    'year': year,
    'albumYear': albumYear,
    'genres': genres,
    'styles': styles,
    'tracklist': [for (final t in tracklist) t.toJson()],
    'images': [for (final i in images) i.toJson()],
  };

  static DiscogsEdition fromJson(Map<String, dynamic> j) => DiscogsEdition(
    releaseId: (j['releaseId'] as num?)?.toInt() ?? 0,
    titel: j['titel'] as String? ?? '',
    artiest: j['artiest'] as String? ?? '',
    format: j['format'] as String? ?? '',
    label: j['label'] as String?,
    catno: j['catno'] as String?,
    country: j['country'] as String?,
    notes: j['notes'] as String?,
    barcode: j['barcode'] as String?,
    year: discogsJaar(j['year']),
    albumYear: discogsJaar(j['albumYear']),
    genres: [for (final g in (j['genres'] as List<dynamic>? ?? const [])) g.toString()],
    styles: [for (final s in (j['styles'] as List<dynamic>? ?? const [])) s.toString()],
    tracklist: [
      for (final t in (j['tracklist'] as List<dynamic>? ?? const []))
        if (t is Map<String, dynamic>) DiscogsTrack.fromJson(t),
    ],
    images: [
      for (final i in (j['images'] as List<dynamic>? ?? const []))
        if (i is Map<String, dynamic>) DiscogsImage.fromJson(i),
    ],
  );
}

/// A version as it appears in a master's version list — cheap to get, one line each, and enough
/// to choose between them without fetching all 115 of them.
class DiscogsVersion {
  final int id;
  final String format, major;
  final String? label, catno, country, released;

  /// The front cover, already in the versions listing — so a whole master's worth of pressings can
  /// be shown with their sleeves off ONE request, without a lookup each.
  final String? thumb;
  const DiscogsVersion(
    this.id,
    this.format,
    this.major,
    this.label,
    this.catno,
    this.country,
    this.released, [
    this.thumb,
  ]);

  /// Is this entry actually filled in, or is it a stub someone added and never finished?
  ///
  /// A year of "0" or nothing, no label and no catalogue number means nobody has documented this
  /// pressing. Preferring it over a fully described CD would make the album page emptier, which is
  /// the opposite of the point.
  bool get isDocumented {
    final y = int.tryParse((released ?? '').split('-').first) ?? 0;
    return y > 1900 && ((label ?? '').isNotEmpty || (catno ?? '').isNotEmpty);
  }

  int? get year {
    final y = int.tryParse((released ?? '').split('-').first) ?? 0;
    return y > 1900 ? y : null;
  }
}

/// Waar een ingetypt Discogs-nummer naar wijst: één persing, of een heel master.
///
/// Het verschil is niet academisch. `[r7738290]` is de promo-cd van Te Quiero — één rij. `[m1938390]`
/// is het master waar die persing onder hangt en levert er tientallen. Discogs schrijft ze zelf met
/// die letters ervoor, en de kiezer mag ze allebei aannemen.
enum DiscogsSoort { release, master }

class DiscogsVerwijzing {
  final DiscogsSoort soort;
  final int id;
  const DiscogsVerwijzing(this.soort, this.id);

  bool get isMaster => soort == DiscogsSoort.master;

  /// Wat de gebruiker ook plakt, hier komt een nummer uit — of niets.
  ///
  /// **Waarom dit een eigen functie is en geen `int.tryParse` in de dialoog.** Er zijn zes vormen
  /// waarin ditzelfde nummer op een scherm staat, en ze komen allemaal langs: het kale getal onder
  /// aan de releasepagina, dezelfde regel met `[r…]` eromheen zoals Discogs hem in verwijzingen
  /// schrijft, de gedeelde link, diezelfde link met een taalcode erin (`/fr/release/…`, `/nl/…` —
  /// wat je krijgt als je niet in het Engels bladert), de titel-slug erachter, en de api-vorm met
  /// `releases` in het meervoud. Eén ervan niet aannemen betekent dat iemand die de link deelt te
  /// horen krijgt dat zijn nummer niet bestaat, terwijl het er gewoon staat.
  static DiscogsVerwijzing? ontleed(String invoer) {
    final t = invoer.trim();
    if (t.isEmpty) return null;

    DiscogsVerwijzing? maak(String soort, String cijfers) {
      final id = int.tryParse(cijfers);
      if (id == null || id <= 0) return null;
      final m = soort.toLowerCase().startsWith('m');
      return DiscogsVerwijzing(m ? DiscogsSoort.master : DiscogsSoort.release, id);
    }

    // Een link. `[^\s]*?` vangt de taalcode die Discogs ertussen zet zodra je niet in het Engels
    // bladert; `s?` vangt de api-vorm (releases/masters) die in meervoud staat.
    final link = RegExp(r'discogs\.com/[^\s]*?/?(release|master)s?/(\d+)', caseSensitive: false)
        .firstMatch(t);
    if (link != null) return maak(link.group(1)!, link.group(2)!);

    // Discogs' eigen schrijfwijze, met of zonder haken.
    final code = RegExp(r'^\[?([rm])(\d+)\]?$', caseSensitive: false).firstMatch(t);
    if (code != null) return maak(code.group(1)!, code.group(2)!);

    // Een kaal nummer is een UITGAVE. Dat is het nummer dat op de pagina van één persing staat en
    // dat is waar iemand mee hier komt; een master noem je met de `m` ervoor of met zijn link.
    //
    // Alleen cijfers, en niets erachter. Hier stond dat "7738290-Stromae-Te-Quiero" ook mocht,
    // omdat dat is wat je overhoudt als je de slug uit een link kopieert. Dat is waar, maar
    // "1938390-Stromae-Racine-Carree" komt uit een MASTER-link en ziet er precies hetzelfde uit —
    // en master- en uitgavenummers lopen door elkaar heen in hetzelfde bereik. Die vorm aannemen
    // betekent dat een masterslug een wildvreemde persing ophaalt en die bovenaan zet als "degene
    // die je vroeg". Plak de hele link, dan staat er wél in wat het is.
    final kaal = RegExp(r'^\d+$').firstMatch(t);
    if (kaal != null) return maak('r', kaal.group(0)!);
    return null;
  }

  @override
  String toString() => '${isMaster ? 'm' : 'r'}$id';
}

/// Discogs: the deepest catalogue there is for what a record actually IS — every pressing, its
/// label, its catalogue number, who played on it. Deezer stays the search engine (it is faster and
/// far less noisy for pop, and it is the only one of the two that can recommend anything); this
/// fills in what Deezer doesn't know.
class DiscogsService {
  final AppSettings settings;
  DiscogsService(this.settings);

  static const _ua = 'DebridMusic/1.0 +https://github.com/sabair24/Debrid-music-app';

  bool get available => settings.discogsToken.trim().isNotEmpty;

  // ── Rate limit ────────────────────────────────────────────────────────────
  // Discogs allows 60 requests a minute per token and says how many are left in a header on every
  // response. Going over doesn't just fail the one call — it returns 429s for a while — so requests
  // are spaced out rather than fired in bursts, and the app slows down further when the header says
  // we're running low.
  //
  // STATIC, and that is the whole point. The budget belongs to the token, and there is one token;
  // but this service is constructed fresh at fourteen call sites, so as instance fields these gave
  // every caller its own private idea of the limit. Opening one album page starts three of them at
  // once — the sleeve, the info panel and the credits — each politely spacing ITS requests 1.1 s
  // apart while collectively firing three times the allowance. Sharing the lane is what makes the
  // spacing mean anything.
  static const _minGap = Duration(milliseconds: 1100);
  static final _rij = Wachtrij();
  static int _remaining = 60;

  /// Verstuurd en nog zonder antwoord: het budget in [_remaining] telt ze nog niet mee.
  static int _inVlucht = 0;

  /// Hoe lang na de vorige vraag deze mag vertrekken, met wat er van het budget over is.
  ///
  /// **In een stoot voor wie op een scherm wacht** (Saber, 21-12-2026: *"kan dit echt niet sneller"*). Discogs telt
  /// zestig vragen per minuut over een glijdend venster, en zegt bij elk antwoord hoeveel er nog over zijn
  /// (`x-discogs-ratelimit-remaining`). Elke vraag 1,1 s na de vorige hield dat budget ook bij één artiestpagina aan,
  /// en die kostte zo vijf beurten: gemeten bij Tragedie (21-12-2026) 4,4 s wachten voor vijf antwoorden van 0,3 s.
  ///
  /// De achtergrond houdt de oude afstand, en gaat trager zodra er minder dan dertig over zijn: zo blijft er ruimte
  /// voor een pagina. Het budget hoort bij het adres thuis, dus de gsm en de pc delen het; het antwoord zegt wat er echt
  /// over is.
  @visibleForTesting
  static Duration afstandVoor({required int over, required bool voorrang}) {
    if (voorrang) {
      if (over >= 15) return const Duration(milliseconds: 150);
      return over >= 5 ? _minGap : _minGap * 3;
    }
    return over >= 30 ? _minGap : _minGap * 3;
  }

  /// Somewhere to write what the rate-limit lane is doing. Set once by the warmer.
  ///
  /// The last blind spot in this chain. warm.log could show that a record reached "naar Discogs" in
  /// 142 ms and then produced nothing for ten minutes, and no more: the wait is inside [_get], behind
  /// a queue that nothing reported on. Meanwhile the Discogs cache directory had not gained a file in
  /// over ten minutes, so not one request was completing — but whether that was a long queue, a stuck
  /// chain or no requests at all could not be told apart from the outside.
  static void Function(String)? laneTrace;

  /// How many requests are waiting for a slot right now.
  static int _queued = 0;

  /// Starts every call at least [_minGap] after the last one. Returns null on any failure — a missing
  /// album page is a disappointment, a crashed one is a bug.
  /// Vragen die nu onderweg zijn, op adres. Een tweede vraag naar hetzelfde adres krijgt dezelfde
  /// toekomst in plaats van een eigen plek op de baan. Gemeten op de artiestpagina (18-10-2026): de
  /// zoekvraag naar de artiest ging drie keer tegelijk uit (de discografie, de Discogs-zoektocht en "wie is dit"),
  /// en het eerste echte antwoord kreeg pas na drie plekken op de baan een beurt.
  static final Map<String, Future<Map<String, dynamic>?>> _onderweg = {};

  /// [vers]: niet uit de schijfcache — voor wat verandert (de vinylpersingen van een artiest: er komen heruitgaves
  /// bij). Het antwoord gaat wel weer in de cache.
  Future<Map<String, dynamic>?> _get(String url, {bool vers = false}) {
    if (!available) return Future.value(null);
    final bezig = _onderweg[url];
    if (bezig != null) {
      // Wacht hij nog achteraan en wacht er nu iemand op een scherm op: dan alsnog voor ([Wachtrij.verhoog]).
      if (heeftVoorrang) _rij.verhoog(url);
      return bezig;
    }
    final f = _getEcht(url, vers: vers);
    _onderweg[url] = f;
    f.whenComplete(() {
      _onderweg.remove(url);
    }).ignore();
    return f;
  }

  Future<Map<String, dynamic>?> _getEcht(String url, {bool vers = false}) async {
    final cached = vers ? null : await _readCache(url);
    if (cached != null) return cached;

    // The lane hands out a START SLOT; it does not hold the request. Sixty a minute is a budget of
    // requests SENT, so spacing the sends is what honours it — waiting for each response before
    // sending the next only made the app slower without asking Discogs for anything less.
    final slot = _rij.beurtMet((v) => afstandVoor(over: _remaining - _inVlucht, voorrang: v), sleutel: url);
    final queuedAt = DateTime.now();
    _queued++;
    // A slot that never arrives has to say so ITSELF — the line below only prints once the wait is
    // over, so a lane that hangs prints nothing at all. MusicBrainz got this first and its silence
    // is what ruled that side out; this side had no such proof.
    var binnen = false;
    unawaited(Future<void>.delayed(const Duration(seconds: 5)).then((_) {
      if (binnen) return;
      laneTrace?.call('  [discogs] WACHT AL 5s op een slot voor ${Uri.parse(url).path} '
          '(nog $_queued in de rij, budget $_remaining)');
    }));
    try {
      await slot;
      binnen = true;
      final wachtte = DateTime.now().difference(queuedAt);
      _queued--;
      // Only when it actually cost something. A lane that hands out slots promptly says nothing.
      if (wachtte.inMilliseconds > 1500) {
        laneTrace?.call('  [discogs] ${wachtte.inSeconds}s in de rij (nog $_queued wachtend, '
            'budget $_remaining) voor ${Uri.parse(url).path}');
      }
      _inVlucht++;
      final http.Response r;
      try {
        r = await http
            .get(
              Uri.parse(url),
              headers: {
                'User-Agent': _ua,
                'Authorization': 'Discogs token=${settings.discogsToken.trim()}',
              },
            )
            .timeout(const Duration(seconds: 12));
      } finally {
        _inVlucht--;
      }
      final left = int.tryParse(r.headers['x-discogs-ratelimit-remaining'] ?? '');
      // Responses can now land out of order, so a stale header must not raise the budget back up:
      // the lowest number seen is the honest one until a request actually reports more room.
      if (left != null && (left < _remaining || left > _remaining + 5)) _remaining = left;
      // Te veel gevraagd: dan is er niets meer over, ook als het antwoord dat niet zegt ([afstandVoor]).
      if (r.statusCode == 429) _remaining = 0;
      if (r.statusCode != 200) {
        // 404 is an answer: Discogs does not have this release. Anything else — 429, 5xx — means we
        // did not get to ask properly, which is a different thing entirely. See [transportErrors].
        if (r.statusCode != 404) transportErrors++;
        return null;
      }
      final body = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      if (body is! Map<String, dynamic>) {
        transportErrors++;
        return null;
      }
      await _writeCache(url, body);
      return body;
    } catch (e) {
      transportErrors++;
      laneTrace?.call('  [discogs] ${Uri.parse(url).path} brak: $e');
      return null;
    }
  }

  /// Requests that came back without a usable answer for a reason other than "this does not exist".
  ///
  /// Same purpose as [MusicBrainzService.transportErrors], and needed for the same reason: [_get]
  /// turns a timeout, a rate-limit refusal and a 5xx into the same `null` that a genuine 404 gives,
  /// so nothing downstream can tell a broken network from an unknown record without this.
  ///
  /// Static because DiscogsService is constructed fresh at fourteen call sites — an instance field
  /// would give every caller its own private count of a problem that is global.
  static int transportErrors = 0;

  // ── Cache ─────────────────────────────────────────────────────────────────
  // Discogs data barely changes and the rate limit is the scarce resource, so anything fetched is
  // kept. The whole library can then be browsed offline once it has been enriched.
  String get _dir => '$appDir${Platform.pathSeparator}discogs';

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
    } catch (_) {
      /* a cache that can't be written is not a reason to fail the call */
    }
  }

  String _q(String s) => Uri.encodeQueryComponent(s);

  // ── Albums ────────────────────────────────────────────────────────────────

  /// The master id for an album, or null. A master groups every pressing of one record, which is
  /// what makes "which edition do we describe?" a question we can answer at all.
  Future<int?> masterId(String artist, String album) async =>
      (await masterIds(artist, album)).firstOrNull;

  /// A cover image URL straight out of a release search — the cheapest thing Discogs will give.
  ///
  /// Lives here, and not in the cover enricher that wants it, for the reason the rate-limit comment
  /// at the top of this file spells out: the budget belongs to the token, and there is one token. The
  /// enricher was calling api.discogs.com with a bare `http.get`, so those requests were invisible to
  /// this lane and to this cache — two independent ideas of "sixty a minute" on one allowance, and
  /// nothing remembered between starts. Six albums enriched at once made that a burst.
  ///
  /// One request in the common case, two when the strict query finds nothing, both cached on disk.
  Future<String?> coverFromSearch(String artist, String album, {bool generic = false}) async {
    String? pick(Map<String, dynamic>? body) {
      for (final it in (body?['results'] as List?) ?? const []) {
        if (it is! Map) continue;
        final ci = (it['cover_image'] ?? it['thumb']) as String?;
        // Discogs serves a transparent spacer where a release has no image at all.
        if (ci != null && ci.isNotEmpty && !ci.contains('spacer')) return ci;
      }
      return null;
    }

    final who = cleanArtistName(artist);
    final strict = StringBuffer(
        'https://api.discogs.com/database/search?type=release&release_title=${_q(album)}');
    if (!generic && who.isNotEmpty) strict.write('&artist=${_q(who)}');
    final first = pick(await _get(strict.toString()));
    if (first != null) return first;
    final q = generic || who.isEmpty ? album : '$who $album';
    return pick(await _get('https://api.discogs.com/database/search?type=release&q=${_q(q)}'));
  }

  /// Candidate masters, most album-like first.
  Future<List<int>> masterIds(String artist, String album) async {
    final title = plainTitle(album);
    // A Discogs disambiguation suffix in the library ("Adele (3)") finds nothing on Discogs, and
    // the loose fallback then matched a Quebec country album called "30 ans de succès".
    final who = cleanArtistName(artist);
    final strict = await _get(
      'https://api.discogs.com/database/search?type=master&artist=${_q(who)}&release_title=${_q(title)}',
    );
    final ids = mastersUit(strict, who, album);
    if (ids.isNotEmpty) return ids;
    // Titles disagree about "(Deluxe Edition)", "- EP" and the like far more often than they
    // disagree about the words themselves, so fall back to a loose query.
    // Los zoekt Discogs in ÁLLE velden — credits, nummers, labels. Daarom moet de titel het album
    // hier ook echt noemen; zie [mastersUit].
    return mastersUit(
      los: true,
      await _get("https://api.discogs.com/database/search?type=master&q=${_q("$who $title")}"),
      who,
      album,
    );
  }

  /// Formats that mean "this master is not the album": a 7" promo of the title track carries the
  /// same artist and title as the record it advertises. Searching for Michael Jackson's *Bad*
  /// returns three masters called exactly that, and the first is a promo flexi-disc with three
  /// pressings — taking it described the album as a Belgian promo single.
  /// Public so the artwork extension can apply the same rule; it is one judgement, not two.
  static final notAnAlbum = RegExp(
    r'^(promo|sampler|single|ep|flexi-disc|unofficial release|dvd|blu-ray)$',
    caseSensitive: false,
  );

  /// How well a search hit looks like the ALBUM we asked for. Discogs puts "Album" in the format
  /// list of exactly the masters that are one, which makes this cheap and reliable — no extra
  /// request, the answer is already in the search response.
  static int albumScore(List<String> formats) {
    var score = 0;
    for (final f in formats) {
      final t = f.trim();
      if (t.toLowerCase() == 'album') score += 3;
      if (notAnAlbum.hasMatch(t)) score -= 4;
    }
    return score;
  }

  /// Does a search hit's title actually name the album we asked for?
  ///
  /// Hits come back as "Artist - Title", and searching for *Discovery* returned a Virgin two-disc
  /// bundle scoring well on everything else — it was Human After All. Nothing else caught it,
  /// because a bundle is genuinely an album and genuinely has plausibly many tracks.
  /// An album title with the tags a ripper hung on it stripped off. "Rumours [5.1]" is a folder
  /// name, not a record: Discogs has never heard of it, so nothing matched and the page stayed
  /// blank. What is left is what to search for and what to compare against.
  ///
  /// **Een haakje dat een ANDERE OPNAME noemt blijft staan.** Gemeld op 15-10-2026: Céline Dions
  /// "Bonjour, Pardon, Merci (Bon Entendeur Remix)" werd hier "Bonjour, Pardon, Merci". Daarmee
  /// vonden MusicBrainz en Discogs het origineel, en de albumpagina nam er de looptijd van over:
  /// 3:10 boven een remix van 2:55. De remix zelf stond op Soulseek als 2:51, en die viel buiten de
  /// ±12 s van de bronzeef — "Geen Soulseek-bron gevonden" terwijl een hele rij peers precies dat
  /// bestand aanbood. Daarbij kwamen de vinylpersing, het catalogusnummer en de achterkant van het
  /// origineel.
  /// "(Deluxe Edition)" of "[5.1]" noemt dezelfde plaat en gaat er nog steeds af; zie [opnameMerk].
  static String plainTitle(String album) {
    final m = _staartHaakje.firstMatch(album);
    if (m == null) return album.trim();
    if (_opnameWoord.hasMatch(m.group(1)!)) return album.trim();
    final cut = album.substring(0, m.start).trim();
    return cut.isEmpty ? album.trim() : cut;
  }

  static final _staartHaakje = RegExp(r'\s*[\[(]([^\])]*)[\])]\s*$');

  /// Woorden die een andere OPNAME aanwijzen en geen andere persing van dezelfde.
  ///
  /// Bewust smaller dan de versiewoorden in `organize.dart`: "remaster", "version", "bonus",
  /// "single", "original", "mono" en "stereo" staan daar wel en hier niet. Die beschrijven een uitgave
  /// van dezelfde opnames — "Rumours (2004 Remaster)" is gewoon *Rumours* — en zouden het opzoeken
  /// van zo'n plaat laten mislukken.
  ///
  /// Gemeten op de eigen bibliotheek (15-10-2026): 13 van de 703 albums eindigen op zo'n haakje, van
  /// "Blood On The Dance Floor (HIStory In The Mix)" tot "Trip on This (The Remixes)". Bij elk daarvan
  /// noemt de officiële titel het haakje zelf ook.
  static final _opnameWoord = RegExp(
      r'\b(live|remix(es|ed)?|rmx|edits?|extended|radio|demos?|instrumentals?|ac+ap+ell?a|acoustic|'
      r'reprise|unplugged|mix(es)?|alternate|alt take|sessions?|karaoke|dub|club)\b',
      caseSensitive: false);

  /// Het haakje achteraan dat een andere opname noemt ("bon entendeur remix"), of null.
  static String? opnameMerk(String album) {
    final m = _staartHaakje.firstMatch(album);
    if (m == null || !_opnameWoord.hasMatch(m.group(1)!)) return null;
    final merk = normKey(m.group(1)!);
    return merk.isEmpty ? null : merk;
  }

  /// Beschrijft [gevonden] dezelfde opname als [gezocht]? Alleen een vraag als [gezocht] een
  /// opnamemerk draagt: dan moet de gevonden titel dat merk ook noemen. Zie [plainTitle].
  static bool zelfdeOpname(String gezocht, String gevonden) {
    final merk = opnameMerk(gezocht);
    return merk == null || normKey(gevonden).contains(merk);
  }

  /// Words that dress up a title without changing which record it names.
  static final _editionWord = RegExp(
    r'^(deluxe|super|edition|remaster|remastered|remaster\w*|anniversary|expanded|special|bonus|'
    r'tracks?|track|disc|version|reissue|limited|collectors?|collector|the|and|ep|lp|mix|'
    r'stereo|mono|explicit|clean|\d{4}|\d{1,2}(st|nd|rd|th))$',
  );

  static bool _onlyEditionWords(String tail) {
    final words = tail.split(' ').where((w) => w.isNotEmpty);
    return words.isNotEmpty && words.every(_editionWord.hasMatch);
  }

  /// Een sterretje zet Discogs achter een naam die op deze hoes anders gespeld staat: "janet*" is Janet Jackson.
  static bool _isArtiest(String naam, String artist) {
    final n = normKey(naam), a = normKey(artist);
    return n == a || naam.trimRight().endsWith('*') && a.split(' ').toSet().intersection(n.split(' ').toSet()).any((w) => w.length > 2);
  }

  static int titleScore(String hitTitle, String artist, String album) {
    var t = hitTitle;
    final dash = t.indexOf(' - ');
    if (dash > 0 && _isArtiest(t.substring(0, dash), artist)) t = t.substring(dash + 3);
    // A slash (or a plus) joins two records into one product. That, not length, is what separates
    // "Human After All / Discovery" from "Discovery (Deluxe Edition)" — the second is this record
    // dressed up, the first is this record bundled with another.
    final bundled = t.contains('/') || t.contains('•') || RegExp(r'\s\+\s').hasMatch(t);
    final want = normKey(plainTitle(album)), got = normKey(t);
    if (want.isEmpty || got.isEmpty) return 0;
    if (want == got) return 6;
    if (bundled) return -6;
    // Anything after the title has to be an edition tag, not more title. Adele's *30* matched
    // "30 ans de succès" by a Quebec country group, and the album page became theirs — cover,
    // credits, catalogue number and all. A short title makes that trap wide open.
    if (got.startsWith('$want ') && _onlyEditionWords(got.substring(want.length + 1))) return 4;
    if (got.contains(want)) return -2;
    return -6;
  }

  /// Every plausible master for this album, best first.
  ///
  /// **Met [los] valt wat de titel niet noemt eruit.** De losse zoekvraag (`q=`) zoekt in ÁLLE
  /// velden en geeft dan ook platen terug die met dit album niets te maken hebben. Voor een plaat
  /// die Discogs (nog) niet kent is dat het enige antwoord — en dan werd het ook gebruikt: "The
  /// Sound of Milk" van Camille, die op 18-09-2026 verschijnt, droeg op 11-09-2026 de persing van
  /// Christina Aguilera's *Back To Basics* (RCA, 82876-82639-2). Wat de titel wél noemt blijft
  /// staan, ook met een andere schrijfwijze van de artiest; een strenge zoekvraag filtert Discogs
  /// zelf al op artiest en titel, en daar blijft alles staan.
  static List<int> mastersUit(Map<String, dynamic>? body, String artist, String album,
      {bool los = false}) {
    final results = body?['results'] as List<dynamic>? ?? const [];
    final scored = <(int, int)>[]; // (id, score)
    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      if (r is! Map<String, dynamic>) continue;
      final id = (r['master_id'] as num?)?.toInt() ?? (r['id'] as num?)?.toInt();
      if (id == null || id <= 0) continue;
      final formats = [for (final f in (r['format'] as List<dynamic>? ?? const [])) f.toString()];
      final titel = titleScore(r['title'] as String? ?? '', artist, album);
      // Onder "komt erin voor" (-2) zit alleen nog "een andere plaat" of "gebundeld met een
      // andere" (-6). Uit een losse zoekvraag is dat geen kandidaat maar ruis.
      if (los && titel < -2) continue;
      // Ook uit een strenge vraag niet, als het album een andere opname noemt: Discogs' titelzoeker
      // geeft bij "Bonjour, Pardon, Merci (Bon Entendeur Remix)" het origineel terug. Zie [plainTitle].
      if (titel < -2 && opnameMerk(album) != null) continue;
      final s = titel * 10 + albumScore(formats);
      // Discogs' own relevance order breaks ties: it is a better judge than anything here.
      scored.add((id, s * 100 - i));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final s in scored) s.$1];
  }

  /// Pressings of one master, optionally of one format only.
  ///
  /// The format filter is not an optimisation, it is the only way to see a CD of a famous record.
  /// Thriller has hundreds of pressings; asking for a hundred of them sorted by date returns the
  /// 1982-84 vinyl and nothing else, which is how its page came to describe a Costa Rican LP.
  /// Public wrapper, so the picker extension can list pressings per format.
  Future<List<DiscogsVersion>> versionsOf(
    int master, {
    String? format,
    int maxPaginas = 1,
    void Function(List<DiscogsVersion>)? perPagina,
    bool Function()? stop,
    void Function(int totaal, bool meer)? onEinde,
  }) =>
      _versions(master,
          format: format,
          maxPaginas: maxPaginas,
          perPagina: perPagina,
          stop: stop,
          onEinde: onEinde);

  /// Honderd, het maximum dat Discogs toestaat, en alleen voor wie écht alles wil.
  ///
  /// **Waarom de eerste-pagina-oproepen hun oude adres houden.** Honderd halen kost hetzelfde als
  /// vijftig — het budget is zestig REQUESTS per minuut, niet zestig regels — dus overal honderd
  /// vragen lijkt gratis winst. Dat is het niet: het adres ís de cachesleutel. Elke versielijst die
  /// ooit is opgehaald zou in één klap waardeloos worden, en de achtergrondwarmer haalt er vijf per
  /// album op. Op een bibliotheek van een paar honderd platen zijn dat duizenden requests opnieuw,
  /// op precies de baan waar de warmer albums voor een hele sessie overslaat als hij zijn deadline
  /// niet haalt.
  ///
  /// Dus: wie één pagina vraagt (de warmer, de hoeszoeker, het bepalen van de uitgave — allemaal op
  /// zoek naar de BESTE persing, niet naar alle) krijgt letterlijk het oude adres terug en dus zijn
  /// cache. Alleen de kiezer, die om alles vraagt, gebruikt de gepagineerde vorm.
  static const _perPagina = 100;

  /// Hoeveel pagina's dit antwoord zegt te hebben.
  ///
  /// Ontbreekt het blok — een oude cache, een uitgekleed antwoord — dan is het antwoord één, en
  /// niet nul: nul zou de lus laten denken dat er niets is terwijl er net een pagina binnenkwam.
  static int paginaAantal(Map<String, dynamic>? body) {
    final n = _getal(body, 'pages') ?? 1;
    return n < 1 ? 1 : n;
  }

  /// Hoeveel uitgaves dit master er in totaal heeft, volgens Discogs zelf. Null als het niet staat.
  static int? itemAantal(Map<String, dynamic>? body) => _getal(body, 'items');

  /// Een jaartal uit een zoekresultaat, zonder cast die kan gooien.
  ///
  /// Discogs stuurt dit vandaag als tekst ("2010"), maar `as String?` GOOIT op alles wat geen tekst
  /// is in plaats van null te geven — en die fout valt tot in de dialoog, die er "Discogs was niet
  /// bereikbaar" van maakt boven een lijst die keurig was aangekomen. Zelfde val als bij het
  /// pagineringsblok hierboven, en dezelfde oplossing.
  static int? jaarUit(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim().split('-').first);
    return null;
  }

  /// Een getal uit het pagineringsblok, zonder cast die kan gooien.
  ///
  /// `as num?` gooit op een tekst — het levert geen null op — en deze functies bestaan juist om een
  /// uitgekleed of afwijkend antwoord te overleven. Gooien ze wél, dan valt die fout tot in
  /// `_load`, die er "Discogs was niet bereikbaar" van maakt terwijl er net een pagina met uitgaves
  /// binnenkwam.
  static int? _getal(Map<String, dynamic>? body, String sleutel) {
    final p = body?['pagination'];
    if (p is! Map) return null;
    final v = p[sleutel];
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static List<DiscogsVersion> _lezVersies(Map<String, dynamic>? body) {
    final list = body?['versions'] as List<dynamic>? ?? const [];
    final out = <DiscogsVersion>[];
    for (final v in list) {
      if (v is! Map<String, dynamic>) continue;
      final majors = [
        for (final m in (v['major_formats'] as List<dynamic>? ?? const [])) m.toString(),
      ];
      out.add(
        DiscogsVersion(
          (v['id'] as num?)?.toInt() ?? 0,
          v['format'] as String? ?? '',
          majors.isEmpty ? '' : majors.first,
          (v['label'] as String?)?.trim(),
          (v['catno'] as String?)?.trim(),
          (v['country'] as String?)?.trim(),
          (v['released'] as String?)?.trim(),
          (v['thumb'] as String?)?.trim(),
        ),
      );
    }
    return out;
  }

  /// [maxPaginas] is standaard 1, en dat is met opzet: elke pagina is een request uit een budget
  /// van zestig per minuut. De automatische paden (hoes zoeken, uitgave bepalen) hebben aan de
  /// eerste pagina genoeg — ze zoeken de BESTE pressing, niet alle. Alleen de kiezer, waar de
  /// gebruiker om álles vraagt, zet hem hoger en krijgt elke pagina meteen te zien via [perPagina].
  Future<List<DiscogsVersion>> _versions(
    int master, {
    String? format,
    int maxPaginas = 1,
    void Function(List<DiscogsVersion>)? perPagina,
    bool Function()? stop,
    void Function(int totaal, bool meer)? onEinde,
  }) async {
    final f = format == null ? '' : '&format=${_q(format)}';
    final out = <DiscogsVersion>[];
    var totaal = 0;
    var meer = false;
    for (var pagina = 1; pagina <= maxPaginas; pagina++) {
      // De aanroeper heeft genoeg. Doorgaan zou requests kosten uit een budget van zestig per
      // minuut voor rijen die toch niet meer in de lijst passen.
      if (stop != null && stop()) {
        meer = true;
        break;
      }
      final body = await _get(
        // Letterlijk het oude adres zodra er één pagina gevraagd wordt — zie [_perPagina]. Een
        // andere query is een andere cachesleutel, en die cache is hier het halve verhaal.
        maxPaginas <= 1
            ? 'https://api.discogs.com/masters/$master/versions?per_page=50&sort=released$f'
            : 'https://api.discogs.com/masters/$master/versions'
                '?per_page=$_perPagina&page=$pagina&sort=released$f',
      );
      // Geen antwoord: teruggeven wat er wél is. Een halve lijst is meer dan een lege, en de
      // volgende pagina opvragen na een 429 maakt die 429 alleen maar langer. Wel `meer`, want er
      // ís meer — we konden er alleen niet bij, en dat mag niet als "dit was alles" doorgaan.
      if (body == null) {
        meer = pagina > 1 || out.isNotEmpty;
        break;
      }
      if (pagina == 1) totaal = itemAantal(body) ?? 0;
      final gelezen = _lezVersies(body);
      out.addAll(gelezen);
      if (gelezen.isNotEmpty) perPagina?.call(gelezen);
      if (pagina >= paginaAantal(body)) break;
      // Laatste ronde en er staat nog een pagina open.
      if (pagina == maxPaginas) meer = true;
    }
    onEinde?.call(totaal, meer);
    return out;
  }

  /// Within a format, a documented pressing beats a stub. Discogs is a collectors' database of
  /// physical media and anyone can add an entry: of the 115 versions of *Discovery*, two are
  /// digital and one of those has no year, no label and no catalogue number. Describing a record
  /// with an entry like that makes the page emptier, which is the opposite of the point.
  /// Does a pressing with [got] tracks hold the record the master says is [want] tracks long?
  ///
  /// Both directions matter, and only one was checked at first. Too few means a single or a sampler
  /// filed under the album's master. Too many means a box set or a two-in-one: searching for
  /// *Discovery* landed on a 30-track double CD that turned out to be Homework as well, and *Bad*
  /// on a 32-track anniversary edition. Bonus tracks are normal, a second album is not.
  ///
  /// [want] is the MASTER's own tracklist, never the library's. Measuring against what is owned was
  /// wrong in the ordinary case: four tracks of Demon Days are still Demon Days, and every real
  /// fifteen-track pressing of it got rejected for being too long.
  ///
  /// De formule zelf staat in release_format.dart, waar MusicBrainz hem ook uit leest.
  static bool fitsTrackCount(int got, int want) => fmt.fitsTrackCount(got, want);

  /// CD first, digital last — the shared preference in [releaseFormatOrder]. It lives outside this
  /// class because MusicBrainz ranks the same records by the same rule, and two copies of a rule
  /// this hard-won would eventually disagree.
  static int _formatRank(String major) => releaseFormatRank(major);

  static List<DiscogsVersion> orderByPreference(List<DiscogsVersion> all, {int main = 0}) {
    final out = [...all.where((v) => v.id > 0)];
    out.sort((a, b) {
      // Nooit een Japanse persing vooraan — ook niet als Discogs haar de hoofdpersing noemt ([isJapansePersing]).
      final byJapan = (isJapansePersing(a.country) ? 1 : 0).compareTo(isJapansePersing(b.country) ? 1 : 0);
      if (byJapan != 0) return byJapan;
      // Nooit een promo of sampler vooraan: dezelfde hoes, maar vaak maar een deel van de nummers (Lauryn Hill: 1180247).
      bool promo(DiscogsVersion v) => isPromoFormaat(v.format) || isSamplerFormaat(v.format);
      final byPromo = (promo(a) ? 1 : 0).compareTo(promo(b) ? 1 : 0);
      if (byPromo != 0) return byPromo;
      // The master's own main release, when it happens to be of this format, is the canonical copy.
      if (main > 0 && (a.id == main) != (b.id == main)) return a.id == main ? -1 : 1;
      // Documented entries first WITHIN a format, but never across one: a documented CD must not
      // jump ahead of a documented digital release.
      final byDoc = (a.isDocumented ? 0 : 1).compareTo(b.isDocumented ? 0 : 1);
      final byFormat = _formatRank(a.major).compareTo(_formatRank(b.major));
      if (a.isDocumented != b.isDocumented && byFormat != 0) {
        // Undocumented digital vs documented CD → the CD, which is the whole point of the rule.
        return a.isDocumented ? -1 : 1;
      }
      if (byFormat != 0) return byFormat;
      if (byDoc != 0) return byDoc;
      // Oldest first: the original pressing describes the record, a 2015 repress describes itself.
      return (a.year ?? 9999).compareTo(b.year ?? 9999);
    });
    return out;
  }

  /// The edition to describe an album with, fully loaded.
  ///
  /// [expectedTracks] is what the library says the album holds; a pressing with far fewer tracks is
  /// a single or a sampler that got filed under the same master, and describing the album with it
  /// would be worse than useless.
  /// Which pressing this record is, according to Discogs.
  ///
  /// One question at a time per record, like [DiscogsArtwork.releaseArt] already did. The album page
  /// asks for the edition and for the artwork at the same moment now, and the artwork chain resolves
  /// the edition itself — so without this the page would run that whole search twice at once, and
  /// each run is a handful of requests out of sixty a minute.
  Future<DiscogsEdition?> edition(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
  }) {
    final key = '${normKey(artist)}|${normKey(album)}|$expectedTracks|${pinned ?? 0}';
    final running = _editionInFlight[key];
    if (running != null) {
      // Joining a chain that is ALREADY hung means hanging with it, silently and forever. Worth
      // saying out loud: an abandoned lookup keeps running (a Dart timeout does not cancel), so this
      // table can hand out a future that will never complete.
      laneTrace?.call('  [discogs] sluit aan bij een lopende uitgave-zoektocht voor $key');
      return running;
    }
    // A BLOCK body, and that is the whole bug fixed.
    //
    // `() => _editionInFlight.remove(key)` is an arrow, so it RETURNS what remove() returns — and on
    // a Map<String, Future<…>> that is the removed Future. whenComplete's contract is explicit: if
    // the callback returns a future, the result does not complete until that future does. The value
    // just removed is `work` itself, so work waited for work. Forever.
    //
    // No socket, no CPU, no queue, no log line: exactly the shape of a record that sat in the facts
    // sweep for three-quarters of an hour. Only records MusicBrainz cannot answer ever reach this
    // line, which is why the library looked healthy — and why the Discogs backfill never finished a
    // single record across six rewrites. It was calling this.
    final work = _editionFresh(artist, album, expectedTracks, pinned).whenComplete(() {
      _editionInFlight.remove(key);
    });
    _editionInFlight[key] = work;
    return work;
  }

  static final _editionInFlight = <String, Future<DiscogsEdition?>>{};

  Future<DiscogsEdition?> _editionFresh(
    String artist,
    String album,
    int expectedTracks,
    int? pinned,
  ) async {
    final t0 = DateTime.now();
    void stap(String s) =>
        laneTrace?.call('    [uitgave +${DateTime.now().difference(t0).inMilliseconds}ms] $s');
    stap('begin "$artist" / "$album" (aantal=$expectedTracks pin=${pinned ?? "-"})');

    // A release the user pointed at is not a candidate to be weighed against the others — it is the
    // answer. Everything the page shows is read from it.
    if (pinned != null && pinned > 0) {
      final picked = await release(pinned);
      stap('gepinde uitgave: ${picked == null ? "niets" : "gevonden"}');
      if (picked != null) return picked;
    }
    final masters = await masterIds(artist, album);
    stap('masters: ${masters.length}');
    if (masters.isEmpty) return null;
    DiscogsEdition? fallback;
    for (final master in masters.take(3)) {
      // The master's own tracklist is what a pressing is measured against. One extra request, and
      // it is the difference between describing Demon Days and describing whatever came first.
      final m = await _get('https://api.discogs.com/masters/$master');
      final masterTracks = (m?['tracklist'] as List<dynamic>?)?.length ?? 0;
      final masterYear = discogsJaar(m?['year']);
      // Discogs names one pressing per master as the main one. Among equally documented pressings
      // of the same year that is a far better tiebreak than list order, which put Dangerous on a
      // Taiwanese CD when a US one was sitting right beside it.
      final main = (m?['main_release'] as num?)?.toInt() ?? 0;
      // The record has to be able to hold what the library has of it: owning eleven tracks rules
      // out a master that is a two-track promo, however well it scored on name and format.
      if (expectedTracks > 0 && masterTracks > 0 && masterTracks < expectedTracks - 2) continue;
      // Ask per format, in the order asked for, and stop at the first that delivers. This is what
      // makes "digital, else CD, else vinyl" true for a record with hundreds of pressings.
      //
      // Twee rondes: eerst elk formaat zonder Japanse persingen, en pas als dat niets geeft de Japanse
      // ([isJapansePersing]) — een Japanse cd gaat zo ook niet voor een vinyl uit Europa.
      final perFormaat = <String, List<DiscogsVersion>>{};
      for (final japans in const [false, true]) {
        for (final format in releaseFormatOrder) {
          final alle = perFormaat[format] ??= orderByPreference(await _versions(master, format: format), main: main);
          final ordered = [for (final v in alle) if (isJapansePersing(v.country) == japans) v];
          stap('  master $master, formaat $format${japans ? ' (Japans)' : ''}: ${ordered.length} persingen');
          if (ordered.isEmpty) continue;
          // Only ever fetch a handful in full: each one is a request out of sixty a minute.
          for (final v in ordered.take(3)) {
            final e = await release(v.id, albumYear: masterYear);
            if (e == null) continue;
            fallback ??= e;
            if (masterTracks > 0 && !fitsTrackCount(e.tracklist.length, masterTracks)) continue;
            if (!v.isDocumented && format != releaseFormatOrder.last)
              break; // undocumented → try the next format
            return e;
          }
        }
      }
    }
    // No pressing anywhere matched the track count. Better to describe it with the closest thing
    // found than to leave the page empty.
    return fallback;
  }

  /// De andere cd's van de plaat die [edition] zou nemen, in dezelfde volgorde en zonder [niet].
  ///
  /// Voor de boekjes (boekje/bron.dart): bij de ene persing staan drie foto's, bij de andere het hele boekje.
  Future<List<int>> andereCds(String artist, String album, {int? niet}) async {
    final master = (await masterIds(artist, album)).firstOrNull;
    return master == null ? const [] : andereCdsUit(await _versions(master, format: 'CD'), niet: niet);
  }

  static List<int> andereCdsUit(List<DiscogsVersion> alle, {int? niet}) => [
        for (final v in orderByPreference(alle))
          if (v.id != niet && !isJapansePersing(v.country)) v.id,
      ];

  /// One pressing in full: its images, its tracklist, and who made it.
  Future<DiscogsEdition?> release(int id, {int? albumYear}) async {
    final b = await _get('https://api.discogs.com/releases/$id');
    if (b == null) return null;
    final formats = b['formats'] as List<dynamic>? ?? const [];
    final labels = b['labels'] as List<dynamic>? ?? const [];
    final first = labels.isEmpty ? null : labels.first as Map<String, dynamic>?;
    return DiscogsEdition(
      releaseId: id,
      titel: (b['title'] as String? ?? '').trim(),
      artiest: [
        for (final a in (b['artists'] as List<dynamic>? ?? const []))
          if (a is Map<String, dynamic>) zonderDiscogsNummer(a['name'] as String? ?? ''),
      ].join(' & '),
      format: formats.isEmpty
          ? ''
          : ((formats.first as Map<String, dynamic>)['name'] as String? ?? ''),
      // Elk medium apart bekijken: pas als er zowel geluid als beeld in de doos zit, zegt een
      // positie als "DVD-3" iets. Zie [DiscogsEdition.beeldErbij].
      beeldErbij: () {
        var geluid = false, beeld = false;
        for (final f in formats) {
          if (f is! Map<String, dynamic>) continue;
          final woorden = [
            (f['name'] ?? '').toString(),
            for (final d in (f['descriptions'] as List<dynamic>? ?? const [])) d.toString(),
          ];
          if (woorden.any(isBeeldFormaat)) {
            beeld = true;
          } else {
            geluid = true;
          }
        }
        return geluid && beeld;
      }(),
      label: (first?['name'] as String?)?.trim(),
      catno: (first?['catno'] as String?)?.trim(),
      country: (b['country'] as String?)?.trim(),
      notes: (b['notes'] as String?)?.trim(),
      // Discogs lists the barcode among free-form identifiers, often with spaces or a
      // "scanned"/"text" qualifier. Keep the digits only, so it can be matched elsewhere.
      barcode: () {
        for (final i in (b['identifiers'] as List<dynamic>? ?? const [])) {
          if (i is! Map<String, dynamic>) continue;
          if ((i['type'] as String?)?.toLowerCase() != 'barcode') continue;
          final digits = (i['value'] as String? ?? '').replaceAll(RegExp(r'[^0-9]'), '');
          if (digits.length >= 8) return digits;
        }
        return null;
      }(),
      year: discogsJaar(b['year']),
      albumYear: albumYear,
      genres: [for (final g in (b['genres'] as List<dynamic>? ?? const [])) g.toString()],
      styles: [for (final s in (b['styles'] as List<dynamic>? ?? const [])) s.toString()],
      tracklist: [
        for (final t in (b['tracklist'] as List<dynamic>? ?? const []))
          if (t is Map<String, dynamic> && (t['type_'] == 'track' || t['type_'] == null || t['type_'] == 'index'))
            DiscogsTrack(
              (t['position'] as String? ?? '').trim().isNotEmpty ? t['position'] as String : _indexPlaats(t),
              t['title'] as String? ?? '',
              (t['duration'] as String? ?? '').trim().isNotEmpty ? t['duration'] as String : _indexDuur(t),
              [
                for (final a in (t['artists'] as List<dynamic>? ?? const []))
                  if (a is Map<String, dynamic>) zonderDiscogsNummer(a['name'] as String? ?? ''),
              ]..removeWhere((s) => s.isEmpty),
            ),
      ],
      images: [
        for (final i in (b['images'] as List<dynamic>? ?? const []))
          if (i is Map<String, dynamic>) DiscogsImage.from(i),
      ].whereType<DiscogsImage>().toList(),
    );
  }

  /// Van welke PLAAT deze persing is (de master), en uit welk jaar die plaat komt.
  ///
  /// Voor `deelOpPlaat` (plaat_indeling.dart): Marc Lavoine heeft twee albums die "Marc Lavoine" heten, en de persing
  /// van 1987 (2436536) is van de plaat uit 1985 (master 95856). Het jaar is dus dat van de MASTER en niet van de
  /// persing — de master is één verzoek extra, en zonder kreeg de tegel 1987. Null als het niet te zeggen valt (geen token, geen antwoord, of de
  /// master gaf niets): dan wordt er niet gesplitst, en de volgende sessie vraagt het opnieuw. Een persing zonder master
  /// geeft `master: null` met het jaar van de persing.
  Future<({int? master, int? jaar})?> plaatVan(int release) async {
    final b = await _get('https://api.discogs.com/releases/$release');
    if (b == null) return null;
    final master = (b['master_id'] as num?)?.toInt();
    if (master == null || master <= 0) return (master: null, jaar: discogsJaar(b['year']));
    final m = await _get('https://api.discogs.com/masters/$master');
    if (m == null) return null;
    return (master: master, jaar: discogsJaar(m['year']) ?? discogsJaar(b['year']));
  }

  /// De persing die Discogs zelf de hoofdpersing van dit master noemt (`main_release`); 0 als het master niet te lezen is.
  ///
  /// Voor de albumpagina van een master (Saber, 01-12-2026, Drake — Take Care: *"allemaal nullen"*). Zonder dit koos
  /// [orderByPreference] tussen acht cd's uit 2011 op lijstvolgorde, en dat werd een Indonesische zonder één lengte,
  /// terwijl de hoofdpersing (Canada, 3637391) alle zeventien tijden heeft. [edition] weegt hem al zo; hetzelfde adres,
  /// dus meestal al in de buffer.
  Future<int> hoofdPersing(int master) async {
    if (master <= 0) return 0;
    final m = await _get('https://api.discogs.com/masters/$master');
    return (m?['main_release'] as num?)?.toInt() ?? 0;
  }

  /// Every cover Discogs holds for an album — across all its pressings, not just the one we chose.
  /// This is the pool the user picks their cover from; a Japanese CD often has the best scan.
  Future<List<DiscogsImage>> coverChoices(String artist, String album, {int max = 6}) async {
    final master = await masterId(artist, album);
    if (master == null) return const [];
    final ordered = orderByPreference(await _versions(master));
    final out = <DiscogsImage>[];
    final seen = <String>{};
    for (final v in ordered.take(max)) {
      final e = await release(v.id);
      for (final img in e?.images ?? const <DiscogsImage>[]) {
        if (img.isSquarish && seen.add(img.uri)) out.add(img);
      }
    }
    return out;
  }

  // ── Artists ───────────────────────────────────────────────────────────────

  /// Op welke uitgaven Discogs dit NUMMER vindt: per uitgave jaar, genres en stijlen.
  ///
  /// Voor de radio (zie `radiostijl.dart`): het vroegste jaar zegt uit welk tijdvak het nummer is,
  /// de stijlen wat voor plaat het is. Gemeten op 26-09-2026: "2 Fabiola — Freak Out" gaf acht
  /// uitgaven, allemaal 1997, Electronic, Euro House/Trance. Null als Discogs niet mee kan doen (geen
  /// sleutel of geen antwoord) — dat is iets anders dan "niets gevonden", en dat is een lege lijst.
  ///
  /// **Hoe er gevraagd wordt — gemeten op 26-09-2026.** De titel zonder haakjes en zonder wat na " - "
  /// staat: "It's My Life (2011 Version)" vond niets, "It's My Life" wel. Oudste eerst
  /// (`sort=year`), anders zegt de eerste bladzijde van "Could You Be Loved" 1990 in plaats van 1980.
  /// En vindt het artiestveld niets, dan nog één keer met een vrije zoekvraag: Snap! en Sash! geven
  /// met `artist=` nul treffers en met `q=` duizenden — waarvan dan alleen die OVER deze artiest
  /// tellen (zie [uitgaveVanArtiest]).
  Future<List<DiscogsUitgave>?> nummerUitgaven(String artiest, String titel) async {
    if (!available) return null;
    final kaal = kaleTitel(titel);
    final gezien = <Object?>{};
    List<Zoekregel> vanArtiest(Map<String, dynamic> b) {
      final uit = <Zoekregel>[];
      for (final r in (b['results'] as List<dynamic>? ?? const [])) {
        if (r is! Map<String, dynamic>) continue;
        if (!gezien.add(r['id'] ?? r['title'])) continue;
        if (uitgaveUitZoekregel(r, artiest) case final u?) {
          uit.add((uitgave: u, id: (r['id'] as num?)?.toInt(), plaat: '${r['title'] ?? ''}'.toLowerCase()));
        }
      }
      return uit;
    }

    // De tracklijst van één uitgave, voor [metHetNummer]. Via [release], en dus via de schijf.
    Future<List<String>?> tracks(int id) async =>
        (await release(id))?.tracklist.map((t) => t.title).toList();

    final b = await _get('https://api.discogs.com/database/search?type=release&per_page=10'
        '&sort=year&sort_order=asc&artist=${_q(artiest)}&track=${_q(kaal)}');
    if (b == null) return null;
    final eerst = await metHetNummer(vanArtiest(b), titel, tracks);
    if (eerst == null) return null;
    // Drie officiële uitgaven is genoeg voor een jaar en een meerderheid. Minder, dan ook de vrije
    // zoekvraag erbij: "Touch Me I'm Sick" van Mudhoney gaf op het artiestveld alleen een live-album
    // uit 2018, en het nummer is van 1988.
    if (genoegVoorEenJaar(eerst)) return eerst;
    // De vrije zoekvraag op RELEVANTIE en niet op jaar: op jaar stonden bij "Snap! The Power" tien
    // platen van Steppenwolf en Wings bovenaan, en die van Snap* zelf (1990) vielen erbuiten.
    final opnieuw = await _get('https://api.discogs.com/database/search?type=release&per_page=25'
        '&q=${_q('$artiest $kaal')}');
    // Geen antwoord (429, 5xx, time-out) is iets anders dan niets gevonden: null, en dan onthoudt het
    // stijlboek niets. Met een lege lijst werd een storing voorgoed "Discogs kent dit niet".
    return samenUitgaven(eerst, opnieuw == null ? null : await metHetNummer(vanArtiest(opnieuw), titel, tracks));
  }

  /// De eigen single van een nummer: de oudste officiële single bij Discogs die naar het nummer heet en van deze artiest
  /// is ([eigenSingleUit]). Voor een nummer waarvoor MusicBrainz en Deezer geen plaat kennen: zonder dit bleef het een
  /// los nummer, en een los nummer krijgt geen achterkant en geen cd. Een single als plaat wél — "Summer Nights" kreeg ze
  /// op 23-10-2026 in 47 s via Discogs. Saber, 23-10-2026, met de Lovefool-single (CD, 1997) op Discogs: *"op discogs
  /// zijn er toch singels met voorkant, achterkant en cd afbeelding??"*. Null: niets, of Discogs doet niet mee.
  Future<({String album, int? jaar})?> eigenSingle(String artiest, String titel) async {
    if (!available) return null;
    final b = await _get('https://api.discogs.com/database/search?type=release&format=Single&per_page=25'
        '&sort=year&sort_order=asc&artist=${_q(artiest)}&track=${_q(kaleTitel(titel))}');
    if (b == null) return null;
    final eerst = eigenSingleUit(b['results'] as List<dynamic>? ?? const [], artiest, titel);
    if (eerst != null) return eerst;
    // En vrij, zoals [nummerUitgaven]: op het artiestveld gaf Don't Get Me Wrong één treffer (The Losing, 2003), vrij
    // gezocht 49, met de singles van 1986 bovenaan (23-10-2026).
    final vrij = await _get('https://api.discogs.com/database/search?type=release&format=Single&per_page=50'
        '&q=${_q('$artiest ${kaleTitel(titel)}')}');
    return vrij == null ? null : eigenSingleUit(vrij['results'] as List<dynamic>? ?? const [], artiest, titel);
  }

  /// Op naam, en alleen wie zo heet. Vroeger gaf dit bij geen gelijke naam de allereerste treffer: iemand anders.
  Future<int?> artistId(String name) async {
    final b = await _get('https://api.discogs.com/database/search?type=artist&q=${_q(name)}');
    final k = artistKey(name);
    int? genummerd;
    for (final r in b?['results'] as List<dynamic>? ?? const []) {
      if (r is! Map<String, dynamic>) continue;
      final title = (r['title'] as String? ?? '').trim();
      final id = (r['id'] as num?)?.toInt();
      if (id == null) continue;
      // Exact name first: a search for "Justice" otherwise lands on whoever has the most releases.
      if (artistKey(title) == k) return id;
      // "Adele (3)": Discogs nummert naamgenoten.
      if (artistKey(zonderDiscogsNummer(title)) == k) genummerd ??= id;
    }
    return genummerd;
  }

  /// Wat de zoek-endpoint over de masters van deze artiest zegt: formaat en miniatuurhoes.
  ///
  /// Bestaat omdat `/artists/{id}/releases` voor een `type: master` GEEN `format`-veld levert — alleen
  /// id, titel, `main_release`, jaar en hoes. GEMETEN op Sia: 95 van haar 162 eigen regels zijn zo'n
  /// master, en die belandden allemaal in het blok "Overig" omdat [kindFromDiscogs] een lege string
  /// kreeg. Een vijfde van de discografie ongesorteerd.
  ///
  /// De zoek-endpoint zet het formaat er wél bij, honderd masters per verzoek. Dat is dezelfde
  /// eigenschap waar [albumScore] al op leunt — "Discogs puts 'Album' in the format list of exactly
  /// the masters that are one" — nu voor de hele discografie in plaats van één plaat.
  ///
  /// De prijs is het hele punt. Per regel de hoofdpersing opvragen zou voor Sia 95 verzoeken kosten op
  /// een baan van zestig per minuut; dit kost er twee. GEMETEN: dekking 92 van 95, en op een
  /// steekproef van twaalf gaf het twaalf keer hetzelfde antwoord als het echte formaat van de
  /// hoofdpersing.
  ///
  /// De hoes komt gratis mee en dicht een tweede gat: MusicBrainz levert op releasegroep-niveau nooit
  /// een hoes, en de Cover Art Archive ook niet (gemeten: 0 van 25 Céline-verzamelaars). Voor een
  /// grote catalogus ziet deze sweep bovendien masters die buiten de twee pagina's van
  /// [artistReleases] vallen — daar zitten juist de oude verzamelaars zonder hoes.
  Future<DiscogsSweep> artistSweep(int artistId, {int pages = 3}) async {
    final perMaster = <int, String>{};
    final hoesPerSleutel = <String, String>{};
    final hoesPerMaster = <int, String>{};
    final meesters = <int, ({String titel, int? jaar, String artiest})>{};
    // ALLEEN masters, en dat is een meting die tegenviel. `type=master` levert uitsluitend masters
    // — geprobeerd: 202 masters en nul persingen voor The Police — terwijl de helft van wat
    // `/artists/{id}/releases` teruggeeft persingen zijn. Een tweede ronde op `type=release` erbij
    // leek dus gratis winst, en is gebouwd en gemeten: bij The Police en Sia werd het iets beter,
    // bij Michael Jackson niet, en het verschil kreeg ik in geen enkele volgorde verklaard. Drie
    // extra verzoeken per artiest voor een uitkomst die je niet kunt uitleggen is geen verbetering,
    // dus is hij er weer uit. De reparatie die wél werkte staat hierboven: `cover_image` in plaats
    // van `thumb`.
    {
      for (var p = 1; p <= pages; p++) {
        final b = await _get('https://api.discogs.com/database/search'
            '?artist_id=$artistId&type=master&per_page=100&page=$p');
        final rijen = b?['results'] as List<dynamic>? ?? const [];
        if (rijen.isEmpty) break;
        for (final r in rijen) {
          if (r is! Map<String, dynamic>) continue;
          final id = (r['id'] as num?)?.toInt();
          final formaat = (r['format'] as List<dynamic>? ?? const []).join(', ');
          if (id != null && formaat.isNotEmpty) perMaster[id] = formaat;

          // De zoekopdracht schrijft "Céline Dion - The French Collection II"; alleen de titel is de
          // sleutel waarop de rest van de discografie vergelijkt.
          var titel = (r['title'] as String? ?? '').trim();
          final streep = titel.indexOf(' - ');
          final artiest = streep > 0 ? titel.substring(0, streep).trim() : '';
          if (streep > 0) titel = titel.substring(streep + 3).trim();
          if (id != null && titel.isNotEmpty) {
            meesters[id] = (titel: titel, jaar: discogsJaar(r['year']), artiest: artiest);
          }
          // `cover_image` (600×601, q90) en niet `thumb` (150×150, q40). Zie
          // [DiscogsSweep.hoesPerSleutel] voor de meting; `thumb` blijft als terugval, want een
          // kleine hoes is beter dan geen.
          final hoes = ((r['cover_image'] as String? ?? '').trim().isNotEmpty
                  ? r['cover_image'] as String
                  : (r['thumb'] as String? ?? ''))
              .trim();
          if (hoes.isEmpty || hoes.contains('spacer')) continue;
          if (titel.isNotEmpty) hoesPerSleutel.putIfAbsent(discoKey(titel), () => hoes);
          if (id != null) hoesPerMaster.putIfAbsent(id, () => hoes);
        }
        final totaal = (b?['pagination'] as Map<String, dynamic>?)?['pages'] as num?;
        if (totaal == null || p >= totaal.toInt()) break;
        // De volgende pagina's meteen allemaal vragen, niet een voor een: bij Diana Ross (21-12-2026) kostte elke pagina
        // 1 tot 1,5 s bij Discogs, en de lus wachtte er telkens op. Ze komen zo in de cache, en de lus leest ze daar.
        if (p == 1) {
          for (var q = 2; q <= pages && q <= totaal.toInt(); q++) {
            unawaited(_get('https://api.discogs.com/database/search'
                '?artist_id=$artistId&type=master&per_page=100&page=$q'));
          }
        }
      }
    }
    return DiscogsSweep(perMaster, hoesPerSleutel, hoesPerMaster, meesters);
  }

  /// Alle vinylpersingen van deze artiest (vinyl_bestaan.dart): op zijn nummer, dus zonder naamgenoten, honderd per
  /// pagina, vers. Null als Discogs een pagina niet gaf — een halve lijst zou platen als "niet op vinyl" laten lijken.
  /// [volledig] onwaar: er zijn meer dan [maxPaginas] pagina's (The Beatles), en dan zegt de app nooit nee.
  Future<({List<Map<String, dynamic>> rijen, bool volledig})?> vinylPersingen(int artistId,
      {int maxPaginas = kVinylPaginas}) async {
    if (!available) return null;
    final uit = <Map<String, dynamic>>[];
    var volledig = true;
    for (var p = 1; p <= maxPaginas; p++) {
      final b = await _get(
          'https://api.discogs.com/database/search?artist_id=$artistId&format=Vinyl&type=release&per_page=100&page=$p',
          vers: true);
      if (b == null) return null;
      for (final r in b['results'] as List<dynamic>? ?? const []) {
        if (r is Map<String, dynamic>) uit.add(r);
      }
      final paginas = _getal(b, 'pages');
      if (paginas == null || p >= paginas) break;
      if (p == maxPaginas) volledig = false;
    }
    return (rijen: uit, volledig: volledig);
  }

  /// Hoeveel uitgaven (alle formaten) Discogs op de pagina van artiest [id] heeft, of null.
  Future<int?> aantalUitgaven(int id) async =>
      _getal(await _get('https://api.discogs.com/database/search?artist_id=$id&type=release&per_page=1', vers: true),
          'items');

  /// De naam waaronder Discogs artiest [id] kent ("Adele (3)"), of null. Uit de cache als die er is.
  Future<String?> artiestNaam(int id) async {
    final b = await _get('https://api.discogs.com/artists/$id');
    final n = b?['name'];
    return n is String && n.trim().isNotEmpty ? n.trim() : null;
  }

  /// Een zoekvraag voor de credits (credits.dart): over dezelfde baan, teller en schijfcache als de rest. Die
  /// vroeg tot de controle van 06-12-2026 met een eigen http.get — tot zes vragen per albumpagina die het
  /// gedeelde budget van zestig per minuut niet zagen, en dus ook niet afremden als dat op was.
  Future<List<Map>> zoekUitgaven(String artiest, String album, {bool vrij = false}) async {
    final b = await _get(vrij
        ? 'https://api.discogs.com/database/search?type=release&per_page=3&q=${Uri.encodeComponent('$artiest $album')}'
        : 'https://api.discogs.com/database/search?type=release&per_page=3'
            '&artist=${Uri.encodeComponent(artiest)}&release_title=${Uri.encodeComponent(album)}');
    return [for (final r in (b?['results'] as List?) ?? const []) if (r is Map) r];
  }

  /// Een master of losse persing met zijn tracklijst (vinyl_bestaan.dart). Uit de cache als die er is: een plaat
  /// verandert zijn nummers niet.
  Future<Map<String, dynamic>?> plaatMetNummers({int? master, int? release}) {
    if (master != null) return _get('https://api.discogs.com/masters/$master');
    if (release != null) return _get('https://api.discogs.com/releases/$release');
    return Future.value(null);
  }

  /// Alles wat deze artiest zelf uitbracht, voor de discografie.
  ///
  /// Het enige endpoint dat hier ontbrak. Discogs weet dingen die Deezer noch MusicBrainz weet — het
  /// formaat, en gratis een miniatuurhoes — en die hoes is de goedkoopste die er is: MusicBrainz heeft
  /// er op dit niveau geen, en er per plaat een ophalen kost een verzoek op een baan van 1100 ms.
  ///
  /// `role == 'Main'` is de belangrijkste regel van dit endpoint. Zonder dat filter levert de pagina
  /// van een gevraagde producer of sessiemuzikant honderden platen van anderen op, en dan is het geen
  /// discografie meer maar een cv.
  ///
  /// Hard begrensd op twee pagina's. `pagination.pages` kan tien zijn, elke pagina is één verzoek uit
  /// zestig per minuut, en dat budget wordt gedeeld met de albumpagina, het creditspaneel en de
  /// warmer. Twee pagina's is tweehonderd uitgaves; wie meer heeft, heeft ook geen leesbare lijst meer.
  ///
  /// Loopt door dezelfde [_get] als de rest: baan, cache en foutentelling zitten daar al in.
  static String _releasesUrl(int id, int p) =>
      'https://api.discogs.com/artists/$id/releases?sort=year&sort_order=desc&per_page=100&page=$p';

  /// De eerste pagina van [artistReleases] alvast vragen, naast [artistSweep]: hij hangt er niet van af, alleen wat
  /// ermee gebeurt. Een vraag die al onderweg is of in de cache staat, kost niets ([_get]).
  void releasesVooraf(int id) => unawaited(_get(_releasesUrl(id, 1)));

  Future<List<DiscoRelease>> artistReleases(int id,
      {int pages = 2, DiscogsSweep? sweep_, String? naam}) async {
    // Zonder de sweep draagt elke master hier `RecordKind.other`. De aanroeper mag hem meegeven als
    // hij hem toch al ophaalt; zie [artistSweep] voor waarom niet per regel.
    releasesVooraf(id);
    final sweep = sweep_ ?? await artistSweep(id);
    final uit = <DiscoRelease>[];
    final gezienMasters = <int>{};
    for (var p = 1; p <= pages; p++) {
      final b = await _get(_releasesUrl(id, p));
      // Zie [artistSweep]: de tweede pagina vragen terwijl de eerste verwerkt wordt.
      if (p == 1 && pages > 1) {
        final totaal = (b?['pagination'] as Map<String, dynamic>?)?['pages'] as num?;
        if (totaal != null && totaal > 1) unawaited(_get(_releasesUrl(id, 2)));
      }
      final rijen = b?['releases'] as List<dynamic>? ?? const [];
      if (rijen.isEmpty) break;
      for (final r in rijen) {
        if (r is! Map<String, dynamic>) continue;
        if ((r['role'] as String? ?? '').trim() != 'Main') continue;
        final rid = (r['id'] as num?)?.toInt();
        final titel = (r['title'] as String? ?? '').trim();
        if (rid == null || titel.isEmpty) continue;
        // Een master is de PLAAT, een release één persing ervan. Beide takken bestaan al aan de
        // andere kant, bij het openen van een album.
        final master = (r['type'] as String? ?? '') == 'master';
        if (master) gezienMasters.add(rid);
        // De GROTE hoes uit de sweep gaat vóór de eigen `thumb` van deze regel, en dat is een
        // omkering: eerst was de sweep alleen een noodgreep voor regels zónder hoes. Maar `thumb`
        // is hier altijd 150×150 op kwaliteit 40, en de sweep draagt 600×601 op kwaliteit 90 van
        // precies dezelfde plaat. Zie [DiscogsSweep.hoesPerSleutel].
        //
        // Eerst op master-id en dan op titel: het zijn andere regels die ze raken. Wat geen van
        // beide kent, houdt zijn miniatuur — kleiner is nog altijd beter dan niets.
        // Volgorde is hier alles, en ze is GEMETEN. De hoes van de MASTER gaat voor: die is de
        // canonieke plaat en draagt bijna altijd een `cover_image` van 600. De hoes van één persing
        // komt daarna, want de zoek-endpoint geeft daar vaak alleen een miniatuur van 150 terug —
        // hem vooraan zetten haalde bij Michael Jackson het aantal 150px-hoezen van 38 naar 72.
        var thumb = (master ? sweep.hoesPerMaster[rid] : null) ??
            sweep.hoesPerSleutel[discoKey(titel)] ??
            '';
        if (thumb.isEmpty || thumb.contains('spacer')) {
          thumb = (r['thumb'] as String? ?? '').trim();
        }
        final jaar = (r['year'] as num?)?.toInt() ?? 0;
        // Een master draagt hier geen formaat; de sweep weet het wel. Zonder deze regel valt een
        // vijfde van de discografie in "Overig".
        //
        // BEKEND GAT: Discogs snijdt deze `format`-tekst af op VIJFTIG tekens. De driedubbele box
        // van The Police komt binnen als "CD, Album, RE + CD, Album, RE + CD, Album, RE + Bo", en de
        // staart die eraf viel was `Box Set, Compilation` — dus hij staat tussen de studioalbums.
        // GEMETEN: 99 van 12093 regels raken die grens. De zoek-endpoint geeft wél een volledige
        // lijst, maar alleen voor masters, en dit is een persing; hem alsnog opvragen kost één
        // verzoek per regel op een baan van zestig per minuut.
        final eigen = (r['format'] as String? ?? '').trim();
        final formaat = eigen.isNotEmpty ? eigen : (master ? (sweep.formaatPerMaster[rid] ?? '') : '');
        // Een bootleg is geen plaat van de artiest (Saber, 20-10-2026: "klopt dit wel ??" bij Madonna's
        // albums). Discogs zet het in het formaat ("CD, Album, Unofficial Release"); de kiezer van
        // persingen gebruikt dezelfde vlag al ([noemtOnofficieel]).
        if (noemtOnofficieel(formaat)) continue;
        // Een sampler is geen plaat maar een greep eruit, vaak onder precies de titel van het album.
        if (!master && isSamplerFormaat(formaat)) continue;
        // Aan wie de plaat gecrediteerd is, en dat veld werd weggegooid. Discogs schrijft bij een
        // verzamelplaat "Various …" — voor "Brimstone & Treacle (Original Soundtrack Album)" staat
        // er letterlijk `Various Featuring The Police, Sting, Go.Go's* & Squeeze (2)`. Dat is geen
        // album van deze artiest maar een verzamelplaat waar hij op staat, en zo stond hij tussen
        // Zenyatta Mondatta en Synchronicity.
        //
        // Naar Verzamelaars en niet weg: er staat wél muziek van hem op, en een plaat verbergen is
        // de fout die je nooit merkt. GEMETEN: vier regels in de hele cache.
        final gecrediteerd = (r['artist'] as String? ?? '').trim();
        final vanVelen = RegExp(r'^various\b', caseSensitive: false).hasMatch(gecrediteerd);

        uit.add(DiscoRelease(
          title: titel,
          kind: vanVelen ? RecordKind.compilation : kindFromDiscogs(formaat),
          // Jaar nul betekent hier "onbekend" en niet het jaar nul. Als tekst laten staan zou die
          // regel bij het sorteren op datum onderaan de twintigste eeuw belanden.
          firstDate: jaar > 0 ? '$jaar' : null,
          cover: thumb.isEmpty || thumb.contains('spacer') ? null : thumb,
          sources: const {DiscoSource.discogs},
          refs: {
            DiscoSource.discogs:
                master ? CatalogRef.discogsMaster(rid) : CatalogRef.discogsRelease(rid),
          },
        ));
      }
      final totaal = (b?['pagination'] as Map<String, dynamic>?)?['pages'] as num?;
      if (totaal == null || p >= totaal.toInt()) break;
    }
    // DE MASTERS DIE BUITEN DE TWEE PAGINA'S VIELEN, met hun oorspronkelijke jaar.
    //
    // De pagina's hierboven lopen van nieuw naar oud, en bij een grote catalogus houden ze op in
    // deze eeuw: bij Serge Gainsbourg kwam er niets van vóór 2001 binnen. De sweep kende de masters
    // al — zie [DiscogsSweep.meesters] — en daarmee kost dit geen enkel verzoek. Alleen wat op naam
    // van deze artiest staat: de zoekopdracht op `artist_id` levert ook platen waar hij op meedoet.
    if (naam != null && naam.trim().isNotEmpty) {
      for (final e in sweep.meesters.entries) {
        if (gezienMasters.contains(e.key)) continue;
        final m = e.value;
        if (!doorDezeArtiest(m.artiest, naam)) continue;
        if (noemtOnofficieel(sweep.formaatPerMaster[e.key])) continue;
        final hoes = sweep.hoesPerMaster[e.key] ?? '';
        uit.add(DiscoRelease(
          title: m.titel,
          kind: kindFromDiscogs(sweep.formaatPerMaster[e.key] ?? ''),
          firstDate: m.jaar == null ? null : '${m.jaar}',
          cover: hoes.isEmpty || hoes.contains('spacer') ? null : hoes,
          sources: const {DiscoSource.discogs},
          refs: {DiscoSource.discogs: CatalogRef.discogsMaster(e.key)},
        ));
      }
    }
    return uit;
  }

  /// Staat deze Discogs-credit op naam van [naam]? Alleen of als één van de namen in een duo.
  ///
  /// Discogs nummert naamgenoten ("Oasis (2)") en zet een sterretje bij een andere schrijfwijze; die
  /// tellen niet mee. "Jane Birkin & Serge Gainsbourg" telt voor allebei, "Various" voor niemand.
  static bool doorDezeArtiest(String credit, String naam) {
    String schoon(String s) => artistKey(s.replaceAll('*', '').replaceAll(RegExp(r'\s*\(\d+\)\s*$'), ''));
    final wie = schoon(naam);
    if (wie.isEmpty) return false;
    if (schoon(credit) == wie) return true;
    return credit
        .split(RegExp(r'\s*(?:&|,|\+|/|\b(?:and|et|feat\.?|featuring|with|und|y)\b)\s*', caseSensitive: false))
        .any((deel) => deel.trim().isNotEmpty && schoon(deel) == wie);
  }

  /// What Discogs knows about an act: the write-up, who is in it, and every photo it holds.
  /// [id]: het nummer als de aanroeper het al weet — via MusicBrainz, zie
  /// `DiscographyService.discogsIdVoor`. Op naam zoeken kiest bij naamgenoten de verkeerde.
  Future<DiscogsArtist?> artist(String name, {int? id}) async {
    id ??= await artistId(name);
    if (id == null) return null;
    final b = await _get('https://api.discogs.com/artists/$id');
    if (b == null) return null;
    return DiscogsArtist(
      id: id,
      name: zonderDiscogsNummer((b['name'] as String?)?.trim() ?? name),
      // Discogs marks up its profiles with [a=Name] and [l=Label] links; readable text wins here.
      profile: _plain((b['profile'] as String?)?.trim() ?? ''),
      realname: (b['realname'] as String?)?.trim() ?? '',
      groups: [
        for (final g in (b['groups'] as List<dynamic>? ?? const []))
          if (g is Map<String, dynamic> && (g['name'] as String?) != null) zonderDiscogsNummer(g['name'] as String),
      ],
      members: [
        for (final m in (b['members'] as List<dynamic>? ?? const []))
          if (m is Map<String, dynamic> && (m['name'] as String?) != null) zonderDiscogsNummer(m['name'] as String),
      ],
      aliases: [
        for (final a in (b['aliases'] as List<dynamic>? ?? const []))
          if (a is Map<String, dynamic> && (a['name'] as String?) != null) zonderDiscogsNummer(a['name'] as String),
      ],
      images: [
        for (final i in (b['images'] as List<dynamic>? ?? const []))
          if (i is Map<String, dynamic>) DiscogsImage.from(i),
      ].whereType<DiscogsImage>().toList(),
    );
  }

  /// Discogs profile markup → plain text. `[a=Thomas Bangalter]` is a link to an artist page;
  /// left as-is it reads like a typo in the middle of a biography.
  static String _plain(String s) => s
      .replaceAllMapped(RegExp(r'\[(?:a|l|m|r)(?:=|\d+\])([^\]]*)\]?'), (m) => m.group(1) ?? '')
      .replaceAll(RegExp(r'\[/?[bius]\]'), '')
      .replaceAll(RegExp(r'\[url=([^\]]*)\]'), '')
      .replaceAll('[/url]', '')
      .trim();
}

/// Een naam zoals Discogs hem geeft, zonder het volgnummer waarmee Discogs naamgenoten uit elkaar
/// houdt: "Nick Carter (2)" wordt "Nick Carter". Dat nummer is geen deel van de naam. Op de artiestpagina
/// stond het in beeld (Shield, 17-10-2026), en een pagina op die naam vond geen foto en geen platen.
String zonderDiscogsNummer(String naam) => naam.replaceFirst(RegExp(r'\s*\(\d+\)$'), '').trim();

class DiscogsArtist {
  final int id;
  final String name, profile;
  final List<String> members, aliases;
  final List<DiscogsImage> images;

  /// De naam achter de artiestennaam: "Michael Joseph Jackson" bij Michael Jackson.
  ///
  /// Leeg als Discogs hem niet kent, en bij een groep vrijwel altijd leeg — een band heeft geen
  /// burgerlijke naam. De aanroeper hoort hem alleen te tonen als hij iets TOEVOEGT: "Adele" met
  /// echte naam "Adele" is ruis.
  final String realname;

  /// De groepen waar deze artiest in speelde: The Jackson 5, The Jacksons, USA For Africa.
  ///
  /// De tegenhanger van [members] — die staat op de band en noemt de personen, deze staat op de
  /// persoon en noemt de banden. Op een artiestpagina is precies één van de twee gevuld, en samen
  /// vormen ze de rij "Ook in".
  final List<String> groups;

  const DiscogsArtist({
    required this.id,
    required this.name,
    this.profile = '',
    this.realname = '',
    this.members = const [],
    this.aliases = const [],
    this.groups = const [],
    this.images = const [],
  });

  /// The photos that could serve as a portrait, best first — squarish ones, primary before the
  /// rest. Discogs doesn't label them, so this is a shape heuristic, not a promise.
  List<DiscogsImage> get portraits => splitsOpVorm(images).staand;

  /// The ones wide enough to sit behind a page.
  List<DiscogsImage> get backdrops => splitsOpVorm(images).liggend;
}

/// Splitst foto's in liggend en staand. **De enige plek waar die grens getrokken wordt.**
///
/// Stond er tot 10-09-2026 twee keer, als losse getters op [DiscogsArtist], en allebei werden ze
/// nergens aangeroepen — de fotokiezer gooide alles op één hoop en toonde elke foto als een
/// vierkant. Je zag dus niet wat je koos, en of een foto liggend of staand was bleek pas als hij op
/// de pagina stond.
///
/// **De liggende worden gesorteerd op hoe dicht ze bij 16:9 zitten**, niet op grootte en niet op
/// `primary`. Dat is wat een banner van 1000×185 achteraan zet: hij is wel degelijk "wide" (5,4) en
/// hij zou vooraan komen te staan zodra iemand op breedte sorteert, maar als achtergrond is hij
/// onbruikbaar. De staande houden de bestaande volgorde: primary eerst, want daar zegt Discogs zelf
/// iets over.
///
/// Twee grensgevallen die bewust zó vallen:
///
/// * Een foto van 4:3 (1,33) is noch [DiscogsImage.isSquarish] noch [DiscogsImage.isWide], en
///   belandt bij STAAND. Dat is de veilige kant: in een staand vak is een 4:3 een nette uitsnede,
///   in een band van 2,5:1 is hij dat niet.
/// * Een regel zonder afmetingen (`height == 0`) belandt ook bij staand, om dezelfde reden. Dat
///   gebeurt echt: de twee TheAudioDB-urls die de kiezer erbij zette kwamen met 0×0 binnen, en
///   `isWide` zei bij allebei nee — ook bij de fanart van 1280×720. Zie `audioDbNominaal`.
({List<DiscogsImage> liggend, List<DiscogsImage> staand}) splitsOpVorm(
    List<DiscogsImage> beelden) {
  const doel = 16 / 9;
  final liggend = beelden.where((i) => i.isWide).toList()
    ..sort((a, b) {
      final va = (a.width / a.height - doel).abs();
      final vb = (b.width / b.height - doel).abs();
      return va.compareTo(vb);
    });
  final staand = beelden.where((i) => !i.isWide).toList()
    ..sort((a, b) => (b.primary ? 1 : 0).compareTo(a.primary ? 1 : 0));
  return (liggend: liggend, staand: staand);
}

/// Where an album's scans live on disk, as one name.
///
/// Both pins are part of it. Without that a new choice would keep answering with the scans fetched
/// for the old one — which is half of why picking a release changed the front cover and left the back
/// and the disc exactly as they were.
///
/// expectedTracks is in it because it CHANGES the answer — it decides which pressings qualify.
/// Leaving it out meant a library album and the same album opened from browse (which knows no track
/// count) shared one entry, and whichever ran first won permanently.
///
/// A hand-assigned role belongs in it for the same reason a pin does: change what the back cover IS
/// and the entry cached under the old answer must not keep being served.
///
/// The version marks a schema change: nothing here expires, so without bumping it every album would
/// keep serving the art it cached first. v2 was when the archive started being consulted; v3 was the
/// move to 1200px scans; v4 is roles becoming part of the question; v5 drops the search terms once a
/// pin makes them irrelevant.
///
/// v6 is what the `done` marker MEANS. Until now it was written whenever anything at all was found,
/// so a record the Cover Art Archive answered with a front cover and nothing else was marked finished
/// — and then nothing ever looked for its back or its disc again. ANTI was exactly that: TheAudioDB
/// has both scans for it, the warmer skipped it as "already warm", and the page kept showing only the
/// sleeve. Every old entry has to be re-derived for that to come loose, which is what a version bump
/// is for.
///
/// With a pin, artist/album/expectedTracks do not reach the answer — the pin does; they are only how
/// a release is FOUND when there is none. Leaving them in meant renaming an album guaranteed a miss,
/// and a miss is a network round trip during which the page keeps showing the previous record's
/// scans. Correcting a name is exactly when someone is looking at the sleeve.
///
/// Shared with [DiscogsService.hasReleaseArt] so the warmer asks the same question the reader does.
/// Two spellings of this key would mean warming one place and reading another.
String artCacheKey(
  String artist,
  String album,
  int expectedTracks,
  int? pinned,
  String? pinnedMbid,
  Map<String, String> roles,
) {
  final pinnedKey = '${pinned ?? 0}|${pinnedMbid ?? ''}';
  final searchKey =
      (pinned == null && pinnedMbid == null) ? '$artist|$album|$expectedTracks' : '';
  final roleKey = (roles.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',');
  // v8 alleen voor een album dat een andere opname noemt: tot 15-10-2026 kwamen daar de scans van
  // het ORIGINEEL in (zie [DiscogsService.plainTitle]), en die liggen nog onder de oude sleutel.
  // Alle andere albums houden hun bewaarde scans.
  final versie = DiscogsService.opnameMerk(album) == null ? 'v7' : 'v8';
  return sha1.convert(utf8.encode('art|$versie|$searchKey|$pinnedKey|$roleKey')).toString();
}

/// The three scans an album page shows: the sleeve, its back, and the disc itself.
class ReleaseArt {
  final Uint8List? front, back, disc;

  /// Van WELKE persing [front] de hoes is — `rel:12345` of `mb:<uuid>`. Null als de voorkant niet
  /// van een aangewezen persing komt.
  ///
  /// **Waarom dit erbij hoort.** Dit veld bestond niet, en daardoor gooide de keten precies weg wat
  /// ze zojuist had uitgezocht. De albumpagina tekende de gevonden hoes, gaf hem door aan de
  /// bibliotheek — maar zónder te kunnen zeggen wáár hij vandaan kwam. En `adoptAlbumCover` heeft
  /// dat nodig: alleen een hoes die bij een aangewezen persing hoort is een feit over de plaat en
  /// gaat vóór wat er in de bestanden zit; een gok op naam blijft eronder.
  ///
  /// Zo kwam het dat je op Start de ene hoes zag en op de albumpagina de andere — en dat de
  /// albumpagina degene was die het goed had. Zie `_kiesHoesBron` en `AlbumArt._load`.
  final String? bron;

  /// Het formaat van die persing zoals de bron het noemt (`CD`, `Vinyl`, `12" Vinyl`…), of null als
  /// het niet bekend is. Bepaalt de getekende schijf als er geen scan van de schijf is: vinyl alleen
  /// als de uitgave vinyl is, anders een cd (Saber, 18-10-2026). Zie `ui/getekende_schijf.dart`.
  final String? formaat;

  const ReleaseArt({this.front, this.back, this.disc, this.bron, this.formaat});
  bool get isEmpty => front == null && back == null && disc == null;
}

/// De langste zijde van de scans in gsm-formaat (`/api/releaseart?klein=1`, op mobiele data): ~50 KB per scan in
/// plaats van ~350 KB. Zie [DiscogsArtwork.zuinig].
const kKleinScan = 500;

/// De scans van een album als JSON, zoals de pc ze aan een toestel geeft (`/api/releaseart`, server.dart).
Map<String, dynamic> kunstNaarJson(ReleaseArt a, {required bool klaar}) => {
      if (a.front != null) 'front': base64Encode(a.front!),
      if (a.back != null) 'back': base64Encode(a.back!),
      if (a.disc != null) 'disc': base64Encode(a.disc!),
      if (a.bron != null) 'bron': a.bron,
      if (a.formaat != null) 'formaat': a.formaat,
      'klaar': klaar,
    };

/// [kunstUitJson] uit het antwoord van de pc zoals het binnenkwam — voor `compute`, buiten de UI-draad.
///
/// Gemeten op de Shield (20-11-2026, radio): een antwoord met scans is tot 7,7 MB JSON met base64-beelden, en dat werd
/// op de UI-draad ontleed — "WACHT OP START" tot 467 ms in fps.log, telkens als Nu speelt de scans van het volgende
/// nummer ophaalde.
({ReleaseArt art, bool klaar})? kunstUitBytes(Uint8List body) {
  try {
    return kunstUitJson(jsonDecode(utf8.decode(body)));
  } catch (_) {
    return null;
  }
}

/// Het omgekeerde van [kunstNaarJson]; null als er geen enkel beeld in zit of het geen geldige JSON is.
({ReleaseArt art, bool klaar})? kunstUitJson(Object? j) {
  if (j is! Map) return null;
  Uint8List? beeld(String k) {
    final v = j[k];
    if (v is! String || v.isEmpty) return null;
    try {
      return base64Decode(v);
    } catch (_) {
      return null;
    }
  }

  final a = ReleaseArt(
      front: beeld('front'),
      back: beeld('back'),
      disc: beeld('disc'),
      bron: j['bron'] is String ? j['bron'] as String : null,
      formaat: j['formaat'] is String ? j['formaat'] as String : null);
  return a.isEmpty ? null : (art: a, klaar: j['klaar'] == true);
}

/// Van welke persing de getekende hoes is, om aan de bibliotheek door te geven.
///
/// **Waarom dit een eigen functie is en geen regel in de widget.** Dit is de regel die stuk was, en
/// hij is met het oog niet na te kijken: het verschil tussen "hier hoort een persing bij" en "dit is
/// een gok op naam" beslist of de hoes de bestanden mag overrulen — en dus of Start en de
/// albumpagina dezelfde plaat laten zien. Hij stond als een uitdrukking middenin een netwerkaanroep,
/// waar geen toets bij kan.
///
/// [artBron] gaat vóór: dat is de persing waar de hoes werkelijk vandaan komt. De pin is de terugval
/// voor hoezen die uit de cache van vóór deze versie komen, want daar staat nog geen herkomst bij.
String? hoesHerkomst({String? artBron, String? pinnedMbid, int? pinned}) {
  if (artBron != null && artBron.isNotEmpty) return artBron;
  if (pinnedMbid != null && pinnedMbid.isNotEmpty) return 'mb:$pinnedMbid';
  if (pinned != null && pinned > 0) return 'rel:$pinned';
  return null;
}

/// De weg terug: welke persing staat er in deze herkomst?
///
/// **Waarom dit moest, en waarom het hier staat en niet elders.** Elk scherm dat een hoes tekent
/// zocht de persing zelf opnieuw op, en die zoektocht wordt gestuurd door `expectedTracks` — hoeveel
/// nummers de plaat volgens de aanroeper heeft. De albumpagina weet dat van de OFFICIËLE uitgave;
/// het speelscherm kent alleen het aantal bestanden dat jij toevallig hebt.
///
/// Van *Don't Change* van Worlds Apart stond er één nummer in de bibliotheek. De albumpagina vroeg
/// dus naar een plaat van veertien en kreeg de gewone cd; het speelscherm vroeg naar een plaat van
/// één en kreeg een promo-persing — een juwelendoosje met een sticker "NUR FÜR DICH ·
/// FANGESCHENK". Twee schermen, één plaat, twee hoezen. Gemeld op 27-08-2026: *"waarom zit er nu
/// nog altijd een verschil van album hoes, dit moet overal gelijk zijn"*.
///
/// Het antwoord is niet "beter zoeken" maar "niet nog eens zoeken". Zodra er één keer een hoes van
/// een aangewezen persing is gekomen, staat die persing opgeschreven in `Album.resolvedFrom` — en
/// die overleeft ook een herstart. Elk scherm geeft hem vanaf nu mee als speld, en mét een speld
/// komen artiest, album en het aantal nummers helemaal niet meer aan het antwoord toe (zie
/// [artCacheKey]). Eén persing, één hoes, overal — en jouw eigen keuze in "Uitgave kiezen" gaat er
/// nog steeds vóór.
///
/// Onbekende of lege vormen geven niets terug: dan blijft alles zoals het was.
({int? release, String? mbid}) persingUitHerkomst(String? herkomst) {
  final h = (herkomst ?? '').trim();
  if (h.isEmpty) return (release: null, mbid: null);
  if (h.startsWith('mb:')) {
    final id = h.substring(3).trim();
    return (release: null, mbid: id.isEmpty ? null : id);
  }
  // `rel:` schrijft [hoesHerkomst]; `dg:` is de vorm die de uitgavekiezer gebruikt. Allebei lezen,
  // want een sleutel die maar half teruggelezen wordt is stiller kapot dan een die gooit.
  for (final kop in const ['rel:', 'dg:']) {
    if (!h.startsWith(kop)) continue;
    final n = int.tryParse(h.substring(kop.length).trim());
    return (release: n != null && n > 0 ? n : null, mbid: null);
  }
  return (release: null, mbid: null);
}

/// Is deze herkomst een DIGITALE voorkant — Deezer (`dz:`), Apple (`ap:`) of TheAudioDB (`tadb`) — en geen scan van een
/// persing (`rel:`, `mb:`, `dg:`)? Zie `CoverEnricher.digitaleVoorkant`. Saber, 21-10-2026: "digitaal wint
/// altijd" — een scan neemt nooit de plaats van een digitale voorkant in.
bool isDigitaleHerkomst(String? herkomst) {
  final h = (herkomst ?? '').trim();
  return h.startsWith('dz:') || h.startsWith('ap:') || h == 'tadb' || h.startsWith('tadb:');
}

/// Vanaf deze maat (lange kant, in pixels) vraagt de keten Discogs niet meer om een scherpere cd of
/// achterkant dan het archief al gaf. Discogs levert er zelden meer dan 600; zonder deze grens ging elke
/// plaat zonder achterkant van TheAudioDB naar het Discogs-budget, dat met de nummerlijsten gedeeld wordt.
const kScherpGenoeg = 1000;

/// Zo lang wacht de keten op TheAudioDB voor hij Discogs al vraagt. Gemeten in kunst.log op de pc (22-10-2026,
/// 53 vragen): antwoord in mediaan 26 ms, 9 op 10 binnen 0,21 s; de cd zelf stond er (28 keer) in mediaan 0,28 s,
/// de traagste na 2,3 s. Maar 19 keer kende hij het album niet, en bij Anouk — Girl duurde dat "nee" 16,7 s.
/// Antwoordt hij later toch, dan wint zijn cd nog altijd ([said]).
const kTadbGeduld = Duration(milliseconds: 1500);

/// Zo lang wacht een antwoord met een cd uit het archief nog op de cd van Discogs, die voorgaat (Saber,
/// 22-10-2026: TheAudioDB, "dan discogs en dan de rest"). De beelden van Discogs komen gemeten in 4 à 5 s.
const kDiscogsCdGeduld = Duration(seconds: 6);

/// De grootste van twee beelden, in pixels; bij gelijke maat (of onleesbaar) [eerst].
///
/// Voor de achterkant: het archief of Discogs eerst, TheAudioDB daarna — maar "hoogste resolutie" (Saber,
/// 20-10-2026) gaat voor. Live gemeten op ANTI: het archief had 540×475, TheAudioDB meer.
Uint8List? grootsteBeeld(Uint8List? eerst, Uint8List? dan) {
  if (eerst == null) return dan;
  if (dan == null) return eerst;
  final a = imageSize(eerst), b = imageSize(dan);
  final pa = a == null ? 0 : a.w * a.h, pb = b == null ? 0 : b.w * b.h;
  return pb > pa ? dan : eerst;
}

extension DiscogsArtwork on DiscogsService {
  /// Fetch and identify the front, back and disc scans for an album, cached on disk.
  ///
  /// Only the first handful of scans are downloaded. Dangerous has 31 — a booklet page by page —
  /// and the three that matter are always near the top, so pulling the lot would cost megabytes
  /// to answer a question already settled.
  Future<ReleaseArt?> releaseArt(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles = const {},
    /// Only the sources that cost nothing: the Cover Art Archive and TheAudioDB. Never Discogs.
    ///
    /// For the background warmer, which has 79 records to get through. Measured from inside the chain
    /// on the real library: the archive answers in 2.5 seconds and TheAudioDB in another 0.2, and then
    /// `edition` — up to three masters × three formats × three pressings, about thirty-six requests,
    /// spaced a second apart and three seconds once the budget dips — did not return within
    /// eighty-seven. Per record. Warming a library that way finishes some time next week.
    ///
    /// The page keeps the full chain: that is one record, on demand, with someone watching it.
    bool freeOnly = false,
    // Where the seconds actually go, when a caller cares. The warmer passes its log here.
    //
    // Earned by three wrong guesses in a row: "it is the images", "it is the Discogs budget", "it is
    // the two loops competing". Each was ruled out by measurement and none of them was it — with the
    // facts sweep fully deferred and the whole budget free, one record still ran past ninety seconds.
    // Guessing at a chain with five stages from the outside does not work.
    void Function(String)? trace,
    /// Wat er al is terwijl de keten verder zoekt: de cd en de achterkant van TheAudioDB, na een paar tienden
    /// van een seconde — het archief doet er 7 tot 10 s over (gemeten 20-10-2026). Ook voor wie meelift op
    /// een keten die al loopt. Saber: de hoezen "lopen nu achter".
    void Function(ReleaseArt tussen)? tussenstand,
    /// De nummers van dit album, voor de digitale voorkant van een verzamelrip — zie
    /// `CoverEnricher.digitaleVoorkant`.
    List<String> titels = const [],
    /// Welke plaat van een naam die over meer platen verdeeld is (`Album.plaat`), met het jaar ervan: dan komt de
    /// digitale voorkant van DIE plaat, en vraagt een toestel de scans van díe tegel aan de pc. Null: zoals altijd.
    String? plaat,
    int? jaar,
  }) async {
    // Both pins are part of the cache key. Without that a new choice would keep answering with the
    // scans fetched for the old one — which is half of why picking a release changed the front
    // cover and left the back and the disc exactly as they were.
    // expectedTracks is in the key because it CHANGES the answer — it decides which pressings
    // qualify. Leaving it out meant a library album and the same album opened from browse (which
    // knows no track count) shared one entry, and whichever ran first won permanently.
    //
    // A hand-assigned role belongs in the key for the same reason a pin does: change what the back
    // cover IS and the entry cached under the old answer must not keep being served.
    //
    // The version marks a schema change: nothing here expires, so without bumping it every album
    // would keep serving the art it cached first. v2 was when the archive started being consulted;
    // v3 was the move to 1200px scans; v4 is roles becoming part of the question; v5 drops the
    // search terms once a pin makes them irrelevant.
    //
    // v7 is [ReleaseArt.bron]: de herkomst van de voorkant. Een map die daarvóór geschreven is
    // draagt hem niet, en een AFGERONDE map wordt hierboven meteen teruggegeven — dus zonder deze
    // ophoging zou elk album dat al eens open is geweest voor altijd zonder herkomst blijven
    // antwoorden, en dat is precies het album waar de klacht over ging. De prijs is dat de scans één
    // keer per plaat opnieuw opgehaald worden; dat is dezelfde prijs als bij v2 tot en met v6.
    //
    // With a pin, artist/album/expectedTracks do not reach the answer — the pin does; they are only
    // how a release is FOUND when there is none. Leaving them in meant renaming an album guaranteed
    // a miss, and a miss is a network round trip during which the page keeps showing the previous
    // record's scans. Correcting a name is exactly when someone is looking at the sleeve.
    final key = artCacheKey(artist, album, expectedTracks, pinned, pinnedMbid, roles);
    final dir = artMap(artist, album, expectedTracks, pinned, pinnedMbid, roles);
    // Only a FINISHED entry short-circuits. The warmer may have left images here from the free
    // sources without the marker; those are worth having on screen but they are not the last word, and
    // serving them as the answer would mean the back and the disc never get looked for.
    // De VOORKANT is de digitale hoes (Saber, 21-10-2026: "digitaal wint altijd", "Deezer 1200 eerst"):
    // apart gezocht, meteen en naast de hele keten, en over elk antwoord heen gelegd — ook over een
    // afgerond antwoord uit de cache, waar nog een scan als voorkant in staat. Alleen een voorkant die je
    // zelf aanwees gaat voor. Gemeten op 21-10-2026 (KATSEYE — BEAUTIFUL CHAOS op de gsm): de digitale
    // hoes werd na 27 s vervangen door een scheve Discogs-foto van de fysieke hoes.
    final digitaalF = (roles['front'] ?? '').isEmpty && artist.isNotEmpty && album.isNotEmpty
        ? CoverEnricher(settings)
            .digitaleVoorkant(artist, album, voorrang: !freeOnly, titels: titels, plaat: plaat, jaar: jaar)
            .catchError((Object _) => null)
        : null;
    final cached = await _readArt(dir);
    if (cached != null && await _afgerond(dir, cached) && await _rollenNagekeken(dir, roles)) {
      // Getoond: zo blijft hij op een toestel staan als er gesnoeid wordt (cache_snoei.dart, kReleaseartToestel).
      unawaited(gezienMerk(dir, artist, album));
      return _metDigitaal(await _metRechteCd(dir, cached), await digitaalF);
    }

    // One chain per album, however many widgets ask.
    //
    // Opening an album page starts two of these at the same moment with IDENTICAL arguments — the
    // sleeve widget wants all three scans, the info panel wants the back cover — and on a cold cache
    // they both missed above and both ran the whole thing: two searches, two rounds of scan lookups,
    // two sets of image downloads, and two writes into the same directory. The disk cache only helps
    // the SECOND opening; nothing was stopping the first from doing everything twice.
    //
    // Static, like the rate-limit lane and for the same reason: DiscogsService is constructed fresh
    // at fourteen call sites, so an instance field would give each caller its own idea of what is
    // already running.
    // The lane key carries freeOnly, and the cache key deliberately does not.
    //
    // On disk they are the same entry — the same three pictures of the same record — so the cache key
    // must not split. But two chains for one record are NOT interchangeable while they run: the free
    // one stops before Discogs. Sharing this table meant the backfill could join a free-only chain
    // already in progress and get its answer, so the metered pass it exists to perform never
    // happened. And they do overlap: warm.log shows the free sweep re-arming at 16:03:02 while the
    // backfill was working on a record from 16:02:53.
    // En de plaat: twee tegels van een gedeelde naam zonder pin delen anders één keten, en dan ook één digitale voorkant.
    final lane = '$key|${freeOnly ? 'vrij' : 'vol'}${plaat == null ? '' : '|$plaat'}';
    if (tussenstand != null) (_artTussen[lane] ??= []).add(tussenstand);
    final running = _artInFlight[lane];
    if (running != null) {
      trace?.call('  [kunst] al onderweg voor dezelfde sleutel — meegelift');
      return running;
    }
    void meld(ReleaseArt t) {
      for (final cb in List.of(_artTussen[lane] ?? const <void Function(ReleaseArt)>[])) {
        try {
          cb(t);
        } catch (_) {/* een scherm dat intussen weg is */}
      }
    }

    final work =
        _vanPcOfVers(artist, album, expectedTracks, pinned, pinnedMbid, roles, dir, trace, freeOnly, meld, plaat)
            .then((a) async {
      unawaited(gezienMerk(dir, artist, album));
      return _metDigitaal(await _metRechteCd(dir, a), await digitaalF);
    }).whenComplete(() {
      _artInFlight.remove(lane);
      _artTussen.remove(lane);
      trace?.call('  [kunst] whenComplete — uit de in-flight tabel');
    });
    _artInFlight[lane] = work;
    // De digitale voorkant meteen naar wie wacht: Deezer antwoordt in tienden van een seconde, de keten
    // doet er seconden over.
    if (digitaalF != null) {
      unawaited(digitaalF.then((d) {
        trace?.call('  [kunst] digitale voorkant: ${d == null ? "niets" : d.bron}');
        if (d != null && identical(_artInFlight[lane], work)) meld(ReleaseArt(front: d.bytes, bron: d.bron));
      }));
    }
    trace?.call('  [kunst] work aangemaakt en teruggegeven aan de aanroeper');
    return work;
  }

  static final _artInFlight = <String, Future<ReleaseArt?>>{};

  /// Op een toestel: de scans van dit album zoals de pc ze al heeft — zie [kunstUitJson] en
  /// `/api/releaseart`. Null (de pc zelf, een toets): niet vragen.
  ///
  /// **Waarom (Saber, 21-10-2026, over Azizam op de gsm).** *"het duurde even voor ik de afbeelding van de cd
  /// zag … waardoor ik altijd denk van oei die heeft nog geen afbeelding terwijl die wel heeft. Ook na updates
  /// of koude start of wissel van toestel moet die er direct staan."* Een toestel zocht de cd zelf, langs de
  /// hele keten (TheAudioDB met drie seconden tussen de vragen, het archief, Discogs), ook als de pc hem al
  /// lang had: onder een andere sleutel (de gsm kende de uitgave van het album nog niet, want die feiten komen
  /// pas als je de albumpagina opent), of op een toestel dat hem nog nooit gezien had. De pc zoekt het album
  /// op zijn id op, met zijn eigen feiten en keuzes — dus altijd de juiste map.
  ///
  /// [plaat]: bij een naam die over meer platen verdeeld is welke tegel (`Album.plaat`) — op artiest en titel alleen
  /// vond een toestel de eerste van de twee, en kreeg Marc Lavoine (1985) de scans van (2001).
  static Future<({ReleaseArt art, bool klaar})?> Function(String artist, String album, {bool klein, String? plaat})?
      vanDePc;

  /// Op mobiele data? Dan vraagt een toestel de scans in gsm-formaat ([kKleinScan]) en laat het de keten liggen;
  /// op wifi komen ze daarna op volle resolutie. Saber, 02-11-2026: elk album dat op het scherm kwam, haalde
  /// ~1,1 MB van de pc over mobiele data — gekozen: "Kleiner op mobiele data". Null (de pc, een toets): nooit.
  static bool Function()? zuinig;

  /// Eerst de pc ([vanDePc]), dan pas de keten. Wat de pc gaf staat meteen op het scherm ([meld]) en op schijf;
  /// heet het daar af, dan is dat het antwoord.
  Future<ReleaseArt?> _vanPcOfVers(
      String artist,
      String album,
      int expectedTracks,
      int? pinned,
      String? pinnedMbid,
      Map<String, String> roles,
      Directory dir,
      void Function(String)? trace,
      bool freeOnly,
      void Function(ReleaseArt) meld,
      [String? plaat]) async {
    final pc = vanDePc;
    if (pc != null && !freeOnly) {
      // Op mobiele data: wat er al in gsm-formaat ligt, volstaat — geen net.
      final klein = zuinig?.call() == true;
      if (klein && await File('${dir.path}${Platform.pathSeparator}klein').exists()) {
        final al = await _readArt(dir);
        if (al != null && (al.back != null || al.disc != null)) {
          trace?.call('  [kunst] in gsm-formaat van schijf — op wifi volle resolutie');
          meld(al);
          return al;
        }
      }
      ({ReleaseArt art, bool klaar})? v;
      try {
        v = await pc(artist, album, klein: klein, plaat: plaat).timeout(const Duration(seconds: 10));
      } catch (_) {/* dan de keten, zoals altijd */}
      final vanPc = v?.art;
      if (v != null && vanPc != null && (vanPc.back != null || vanPc.disc != null)) {
        // De rollen die DIT toestel vraagt, zelf over het antwoord van de pc ([_metEigenRollen]).
        final r = roles.isEmpty ? (art: vanPc, af: true) : await _metEigenRollen(vanPc, roles);
        final a = r.art;
        trace?.call('  [kunst] van de pc:${a.front != null ? " voorkant" : ""}${a.back != null ? " achterkant" : ""}'
            '${a.disc != null ? " cd" : ""}${roles.isEmpty ? "" : r.af ? " — met de rollen van hier" : " — een rol niet te halen"}'
            '${klein ? " — gsm-formaat" : v.klaar ? " — af" : " — de keten vult aan"}');
        meld(a);
        // Klein is nooit af (op wifi opnieuw), en op mobiele data geen keten over je databundel. Een rol die niet te halen
        // was, ook niet: dan de volgende keer opnieuw.
        await _writeArt(dir, a, done: v.klaar && !klein && r.af, klein: klein);
        if (roles.isNotEmpty && r.af) await _merkRollen(dir);
        // Een rol die niet te halen was: toch dit antwoord (de keten haalt hem langs dezelfde weg ook niet), maar niet
        // afgerond — zie hierboven.
        if (v.klaar || klein) return a;
      }
    }
    // Op mobiele data geen keten over je databundel, ook niet als de pc niets bruikbaars gaf (een time-out, geen
    // achterkant) of als alleen vrije bronnen gevraagd werden: dan wat er al ligt, en op wifi de rest. Tot de controle
    // van 06-12-2026 haalde de gsm dan alsnog TADB, CAA en Discogs in volle resolutie over 4G.
    if (pc != null && zuinig?.call() == true) {
      trace?.call('  [kunst] mobiele data en niets bruikbaars van de pc — de keten wacht op wifi');
      return _readArt(dir);
    }
    final vers = await _releaseArtFresh(artist, album, expectedTracks, pinned, pinnedMbid, roles, dir, trace, freeOnly, meld);
    // De keten zelf legt de rollen eroverheen ("What the user SAID an image is outranks everything below").
    if (pc != null && roles.isNotEmpty && vers != null) await _merkRollen(dir);
    return vers;
  }

  /// [vanPc] met de scans die [roles] aanwijzen eroverheen, zelf opgehaald op dit toestel. Af als elke rol er is.
  ///
  /// **Waarom.** Op een toestel komt een rol eerst HIER te staan en pas daarna bij de pc. Het scherm laadt meteen opnieuw,
  /// onder de nieuwe sleutel (de rollen horen bij [artCacheKey]), vraagt de pc — en die kende de rol nog niet. Zijn
  /// antwoord ("af", met de oude cd) werd dan als afgerond bewaard onder de sleutel van de NIEUWE keuze, en daarna vroeg
  /// het toestel niets meer. Saber, 22-11-2026, de cd van Nicoletta — *Visage* op de Mac: *"wou niet direct aanpassen …
  /// dat moet echt voor goed eens opgelost worden"*. Wat je aanwees, haalt het toestel nu zelf: dan maakt het niet uit wat
  /// de pc op dat moment weet, of welke versie hij draait.
  Future<({ReleaseArt art, bool af})> _metEigenRollen(ReleaseArt vanPc, Map<String, String> roles) async {
    const volgorde = ['front', 'back', 'disc'];
    final got = await Future.wait([
      for (final r in volgorde)
        (roles[r] ?? '').isEmpty
            ? Future<Uint8List?>.value(null)
            : _rolPlaatje(roles[r]!).catchError((Object _) => null as Uint8List?),
    ]);
    var af = true;
    for (var i = 0; i < volgorde.length; i++) {
      if ((roles[volgorde[i]] ?? '').isNotEmpty && got[i] == null) af = false;
    }
    return (
      art: ReleaseArt(
          front: got[0] ?? vanPc.front,
          back: got[1] ?? vanPc.back,
          disc: got[2] ?? vanPc.disc,
          bron: vanPc.bron,
          formaat: vanPc.formaat),
      af: af,
    );
  }

  /// Het briefje "de rollen van dit toestel liggen hierin" ([_metEigenRollen]). Een map met rollen op een toestel zonder
  /// dit briefje is van vóór 22-11-2026 en kan het antwoord van een pc bevatten die de rol nog niet kende: die wordt één
  /// keer opnieuw gevuld ([_rollenNagekeken]).
  Future<void> _merkRollen(Directory dir) async {
    try {
      await File('${dir.path}${Platform.pathSeparator}rollen').writeAsString('1');
    } catch (_) {/* dan de volgende keer nog eens */}
  }

  /// Mag een afgeronde map met [roles] als antwoord dienen? Op de pc altijd (die past zijn eigen rollen toe); op een
  /// toestel alleen met het briefje van [_merkRollen].
  Future<bool> _rollenNagekeken(Directory dir, Map<String, String> roles) async {
    if (vanDePc == null || roles.isEmpty) return true;
    return File('${dir.path}${Platform.pathSeparator}rollen').exists();
  }

  /// [art] met de digitale voorkant [d] erin — en elke keer HETZELFDE object voor dezelfde twee, zie
  /// [_gelezen]: een nieuw object laat Nu speelt flitsen.
  static ReleaseArt? _metDigitaal(ReleaseArt? art, ({Uint8List bytes, String bron})? d) {
    if (d == null) return art;
    if (art == null) return _alleenDigitaal[d.bytes] ??= ReleaseArt(front: d.bytes, bron: d.bron);
    if (identical(art.front, d.bytes)) return art;
    final al = _digitaalOp[art];
    if (al != null && identical(al.front, d.bytes)) return al;
    return _digitaalOp[art] =
        ReleaseArt(front: d.bytes, back: art.back, disc: art.disc, bron: d.bron, formaat: art.formaat);
  }

  static final _digitaalOp = Expando<ReleaseArt>('met digitale voorkant');
  static final _alleenDigitaal = Expando<ReleaseArt>('alleen de digitale voorkant');

  /// Wie per lopende keten een tussenstand wil — zie [releaseArt].
  static final _artTussen = <String, List<void Function(ReleaseArt)>>{};

  /// The artwork chain itself. Only reached on a cache miss, and only once per album at a time —
  /// see [releaseArt], which owns the cache key and the in-flight table.
  Future<ReleaseArt?> _releaseArtFresh(
    String artist,
    String album,
    int expectedTracks,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles,
    Directory dir,
    void Function(String)? trace,
    bool freeOnly, [
    void Function(ReleaseArt tussen)? tussen,
  ]) async {
    final t0 = DateTime.now();
    void step(String what) =>
        trace?.call('  [kunst] +${DateTime.now().difference(t0).inMilliseconds}ms $what');
    step('begin');
    // What the user SAID an image is outranks everything below — the archive's own labels included.
    // Fetched first and kept aside; the automatic answers fill only the roles left unassigned.
    Uint8List? saidFront, saidBack, saidDisc;
    if (roles.isNotEmpty) {
      final wanted = ['front', 'back', 'disc'];
      final got = await Future.wait(
          [for (final r in wanted) (roles[r] ?? '').isEmpty ? Future.value(null) : _rolPlaatje(roles[r]!)]);
      saidFront = got[0];
      saidBack = got[1];
      saidDisc = got[2];
      // Every role answered by hand: nothing left to look up.
      if (saidFront != null && saidBack != null && saidDisc != null) {
        final art = ReleaseArt(front: saidFront, back: saidBack, disc: saidDisc);
        await _writeArt(dir, art);
        return art;
      }
    }

    // TheAudioDB, keyless and unmetered, and asked alongside the archive instead of after it. Its disc
    // (strAlbumCDart, 1000×1000, transparent) goes before any other — Saber, 20-10-2026: "voor de cd
    // afbeelding meestal the audiodb ook 1000x1000". Its back (~700) is only the fallback: "achterkant of
    // musicbrainz of discogs hoogste resolutie". So a TheAudioDB back never stops the search below.
    final tadbF = (saidDisc == null || saidBack == null) && artist.isNotEmpty && album.isNotEmpty
        ? _tadbBeelden(artist, album, step, voorrang: !freeOnly)
        : Future.value((back: null, disc: null));
    ({Uint8List? back, Uint8List? disc})? tadb;

    // De cd van Discogs, zodra die er is (zie [discogsBeeldenF] hieronder).
    Uint8List? discogsCd;

    // Anything found below fills only the roles the user did NOT assign.
    ReleaseArt said(ReleaseArt found) => ReleaseArt(
          front: saidFront ?? found.front,
          // TheAudioDB eerst, ook voor de achterkant (Saber, 21-10-2026: "over het algemeen wil ik theaudioDB
          // voor de hoezen, voorkant, cd en achterkant"); [found] is het vangnet — de scherpste van het
          // archief en Discogs, zie hieronder.
          back: saidBack ?? tadb?.back ?? found.back,
          // De cd: TheAudioDB, dan Discogs, dan de rest (Saber, 22-10-2026: "ik zou eerder the audiodb nemen
          // voor de afbeelding van cd, die staat er direct, en is meestal de mooiste en hoogste res, dan discogs
          // en dan de rest"). Niet meer de scherpste van het archief en Discogs: daarvoor moest elke cd op het
          // archief wachten, en dat deed er bij Anouk — Girl 35 tot 77 s over.
          disc: saidDisc ?? tadb?.disc ?? discogsCd ?? found.disc,
          // Heeft de gebruiker de voorkant zélf aangewezen, dan is die niet van deze persing en
          // hoort er geen persing bij te staan. De hoes is dan een keuze, geen vondst.
          bron: saidFront != null ? null : found.bron,
          formaat: saidFront != null ? null : found.formaat,
        );

    /// Enough to stop looking, without paying Discogs for the rest.
    ///
    /// The back and the disc are what the free sources can actually supply and what the page is
    /// missing; the FRONT the library almost always already has, embedded in the files, and the album
    /// page falls back to it. Requiring all three before stopping is what kept sending every record
    /// on to Discogs: measured on the real library, each one then ran past ninety seconds and
    /// finished nothing at all in five minutes, because the sixty-a-minute budget is shared with the
    /// tracklist sweep and its spacing triples when the budget runs low.
    ///
    /// Sinds 21-10-2026: wat TheAudioDB (of jijzelf) gaf is het antwoord. Voor wat daar ontbreekt is het
    /// vangnet "de scherpste van MusicBrainz of Discogs" (Saber) — en dat kan pas als beide gevraagd zijn.
    /// Behalve als het archief al een scan van [kScherpGenoeg] pixels gaf: dan wint Discogs het zelden, en
    /// dat budget is schaars.
    bool scherp(Uint8List? b) {
      final m = b == null ? null : imageSize(b);
      return m != null && (m.w > m.h ? m.w : m.h) >= kScherpGenoeg;
    }

    bool enough(ReleaseArt found) =>
        (saidBack != null || tadb?.back != null || scherp(found.back)) &&
        (saidDisc != null || tadb?.disc != null || discogsCd != null || scherp(found.disc));

    // A pinned MusicBrainz pressing is an exact answer: take its scans and no one else's.
    ReleaseArt? partial;
    final exactF = pinnedMbid != null && pinnedMbid.isNotEmpty ? _artFromCaa(pinnedMbid) : Future<ReleaseArt?>.value();
    // Even op TheAudioDB wachten, maar niet lang: meestal antwoordt hij in tienden van een seconde, maar gemeten op
    // de pc (22-10-2026, Anouk — Girl) bleef hij 16,7 s hangen en gaf dan niets — en zo lang wachtte Discogs, de
    // volgende voor de cd. Zwijgt hij na anderhalve seconde, dan begint Discogs hieronder al.
    tadb = await Future.any([
      tadbF.then<({Uint8List? back, Uint8List? disc})?>((v) => v),
      Future<({Uint8List? back, Uint8List? disc})?>.delayed(kTadbGeduld, () => null),
    ]);
    final tadbVlot = tadb != null;
    if (!tadbVlot) step('theaudiodb na ${kTadbGeduld.inMilliseconds} ms nog stil — Discogs begint al');
    // Wat TheAudioDB gaf, meteen naar wie wacht: het archief hieronder duurt seconden.
    void tadbTussen() {
      final t = tadb;
      if (tussen == null || t == null || (t.disc == null && t.back == null)) return;
      step('tussenstand: achter=${t.back != null} cd=${t.disc != null}');
      tussen(said(const ReleaseArt()));
    }

    tadbTussen();
    // Discogs alvast zoeken, naast het archief, als TheAudioDB geen cd heeft. De cd komt dan bijna altijd
    // van Discogs, en die stap kwam pas aan de beurt nadat het archief over de andere persingen klaar was:
    // gemeten 4,1–4,6 s (live, sombr — back to friends, 21-10-2026), en op de gsm kwam de echte cd 20 tot
    // 30 s na de tik. Het zijn de twee verzoeken die de keten hieronder toch doet — alleen voor wie de hele
    // keten loopt (de opwarmer vraagt Discogs niets), en niet als je zelf een Discogs-persing aanwees: dan
    // beslist [edition].
    final discogsVoorafF = !freeOnly && pinned == null && !enough(const ReleaseArt())
        ? _quickRelease(artist, album).catchError((Object _) => null)
        : null;
    // En de beelden ervan meteen, als tussenstand: het archief hieronder kan veel langer duren dan Discogs. Gemeten op
    // de pc (22-10-2026, Anouk — Girl): Discogs had 4 beelden klaar, maar het archief over de andere persingen deed
    // er 35 tot 77 s over, en zo lang bleef de cd leeg. Saber: "man wat duurde het weer lang eer die afbeelding van
    // de cd laade". Eén keer gehaald: de Discogs-stap hieronder gebruikt dezelfde beelden. Zijn cd is ook het
    // antwoord ([discogsCd], vóór het archief).
    final discogsBeeldenF = discogsVoorafF
        ?.then<_DiscogsBeelden?>((e) async => e == null || e.images.isEmpty ? null : await _discogsBeelden(e));
    if (discogsBeeldenF != null) {
      unawaited(discogsBeeldenF.then((b) {
        if (b == null) return;
        Uint8List? at(int? i) => (i == null || i >= b.datas.length) ? null : b.datas[i];
        final back = at(b.guessed.back), disc = at(b.guessed.disc);
        discogsCd = disc;
        if (tussen == null || (back == null && disc == null)) return;
        step('tussenstand van Discogs, vóór het archief: achter=${back != null} cd=${disc != null}');
        tussen(said(ReleaseArt(back: back, disc: disc)));
      }, onError: (Object _) {}));
    }
    if (!tadbVlot) {
      tadb = await tadbF;
      tadbTussen();
    }
    // Een antwoord zonder cd van TheAudioDB wacht even op die van Discogs: die gaat voor het archief.
    Future<void> wachtOpDiscogsCd() async {
      if (discogsBeeldenF == null || saidDisc != null || tadb?.disc != null || discogsCd != null) return;
      try {
        await discogsBeeldenF.timeout(kDiscogsCdGeduld);
      } catch (_) {/* dan wat het archief had */}
    }

    if (pinnedMbid != null && pinnedMbid.isNotEmpty) {
      final exact = await exactF;
      step('archief voor de gepinde persing: '
          '${exact == null ? "niets" : "voor=${exact.front != null} achter=${exact.back != null} cd=${exact.disc != null}"}');
      if (exact != null) {
        if (enough(exact)) {
          await wachtOpDiscogsCd();
          final art = said(exact);
          await _writeArt(dir, art);
          return art;
        }
        partial = exact;
      }
    }

    // TheAudioDB, before anything metered. It keeps a back cover and a disc scan per album
    // (strAlbumBack, strAlbumCDart), it is keyless and unmetered, and the album page fetches this
    // very response for the blurb already — the two fields were simply never read.
    //
    // This sits here on purpose. Below is Discogs, whose sixty requests a minute are the scarcest
    // thing in this app: measured on the real library with two loops running, ONE album's artwork
    // spent over two minutes waiting for a slot. Anything free that can answer first should.
    // (TheAudioDB was asked above, alongside the archive: see [tadb]. Its disc and back fill [said].)
    if (enough(partial ?? const ReleaseArt())) {
      await wachtOpDiscogsCd();
      final art = said(partial ?? const ReleaseArt());
      await _writeArt(dir, art);
      return art;
    }

    // The archive again, now across the record's OTHER pressings.
    //
    // This used to be skipped entirely whenever anything was pinned. For a Discogs pin that is right:
    // the user answered "which pressing is this", and describing it with someone else's scans is the
    // disregard that made pinning feel broken. But for a MusicBrainz pin it was throwing away the
    // cheapest source there is. Traced on ANTI: the pinned pressing gives `voor=true achter=false
    // cd=false`, and one pressing having no back cover says nothing about the record — a sibling
    // pressing in the same free archive very often has one. The front still comes from the pinned
    // pressing; only the roles it cannot fill are looked for elsewhere.
    ReleaseArt? caa = partial;
    final needMore = !enough(partial ?? const ReleaseArt());
    if (pinned == null && needMore && !await breedGezocht(dir)) {
      final wider = await _artFromMusicBrainz(artist, album, expectedTracks);
      step('archief over andere persingen: ${wider == null ? "niets" : "voor=${wider.front != null} "
          "achter=${wider.back != null} cd=${wider.disc != null}"}');
      if (wider == null) await onthoudBreedGezocht(dir);
      if (wider != null) {
        caa = ReleaseArt(
          front: partial?.front ?? wider.front,
          back: partial?.back ?? wider.back,
          disc: partial?.disc ?? wider.disc,
          // Wie de voorkant leverde, levert ook de herkomst. Had `partial` er al een, dan blijft
          // die staan — de bredere zoektocht vulde dan alleen de rollen die nog open stonden.
          bron: partial?.front != null ? partial?.bron : wider.bron,
          formaat: partial?.front != null ? partial?.formaat : wider.formaat,
        );
        if (enough(caa)) {
          await wachtOpDiscogsCd();
          final art = said(caa);
          await _writeArt(dir, art);
          return art;
        }
      }
      // A partial answer is kept, not discarded. Requiring a front threw away a back cover and a
      // disc scan that were already downloaded whenever the front was the one image missing.
    }
    partial = caa;

    // The warmer stops here. What the free sources found is written, but WITHOUT the done marker
    // unless it is complete enough — so the page still knows to run the full chain when someone
    // actually opens this record, and the sleeve it does have shows up immediately meanwhile.
    if (freeOnly) {
      final art = said(partial ?? const ReleaseArt());
      final klaar = enough(partial ?? const ReleaseArt());
      step('gratis bronnen klaar — geen Discogs (warmen): '
          'voor=${art.front != null} achter=${art.back != null} cd=${art.disc != null}');
      if (!art.isEmpty) {
        await _writeArt(dir, art, done: klaar);
        step('weggeschreven (done=$klaar) — keten klaar');
        return art;
      }
      step('niets gevonden — keten klaar');
      return null;
    }

    step('naar Discogs — de gemeterde weg');
    // One search plus one release, before the pressing hunt.
    //
    // [edition] answers "WHICH pressing is this record", and it earns its cost on the album page,
    // where the pressing line and the scans have to describe the same object. Here we only want
    // pictures, and it was charging about thirty-six requests for them: measured in warm.log, "Tout
    // Un Jour" and "Per ongeluk" each ran past two full minutes and wrote nothing at all.
    //
    // Asked by hand against the same API, one search and one release fetch reach the images in two
    // requests — and the material is there: three, seven and eighty images for the three records I
    // tried. Borrowing pictures from a sibling pressing is already how this file works; the disc has
    // been fetched that way for a long time (see [_discFromAnotherPressing]).
    //
    // Not when the user pinned a release. Then they answered the question themselves and the answer
    // is that pressing's own scans.
    DiscogsEdition? e;
    if (pinned == null) {
      e = await (discogsVoorafF ?? _quickRelease(artist, album));
      step('Discogs snelzoek${discogsVoorafF != null ? " (vooraf, naast het archief)" : ""}: '
          '${e == null ? "niets" : "${e.images.length} afbeeldingen"}');
    }
    e ??= await edition(artist, album, expectedTracks: expectedTracks, pinned: pinned);
    step('Discogs-persing: ${e == null ? "niets" : "${e.images.length} afbeeldingen"}');
    if (e == null || e.images.isEmpty) {
      // Discogs has nothing to add, but the archive may still have given us something.
      final art = said(caa ?? const ReleaseArt());
      if (!art.isEmpty) {
        await _writeArt(dir, art);
        return art;
      }
      return null;
    }
    // Al gehaald voor de tussenstand als dit de snelzoek van vooraf is ([discogsBeeldenF]); anders nu.
    final vooraf = discogsBeeldenF != null && identical(e, await discogsVoorafF) ? await discogsBeeldenF : null;
    final beelden = vooraf ?? await _discogsBeelden(e);
    final datas = beelden.datas;
    final guessed = beelden.guessed;
    Uint8List? at(int? i) => (i == null || i >= datas.length) ? null : datas[i];
    var disc = at(guessed.disc);
    // Not every pressing has its disc photographed, and a missing scan is a missing animation —
    // for a record the library demonstrably holds. So borrow one from another pressing of the SAME
    // master: it is the same disc art, just someone else's scanner.
    // Alleen als er nergens een cd is: dat kost Discogs nog twee verzoeken.
    if (disc == null && caa?.disc == null && tadb.disc == null && saidDisc == null) {
      disc = await _discFromAnotherPressing(artist, album, e.releaseId);
    }
    // Per rol de SCHERPSTE van het archief en Discogs — het vangnet voor wat TheAudioDB niet had (Saber,
    // 21-10-2026: "ofwel musicbrainz of wel discogs te zien wie de beste hoogste resolutie heeft"). Bij
    // gelijke maat het archief: dat zegt zelf wat een beeld is, hier is het afgeleid uit vorm en pixels.
    // Behalve de cd: Discogs vóór het archief (zie [said]). [said] legt er daarna TheAudioDB en wat je zelf
    // aanwees overheen.
    final voor = grootsteBeeld(caa?.front, at(guessed.front));
    final voorVanArchief = voor != null && identical(voor, caa?.front);
    final art = said(ReleaseArt(
      front: voor,
      back: grootsteBeeld(caa?.back, at(guessed.back)),
      disc: disc ?? caa?.disc,
      // Van welke persing de voorkant is. De bibliotheek zet een scan boven de hoes in de bestanden, maar
      // nooit boven een digitale voorkant — zie `LibraryStore.adoptAlbumCover`.
      bron: voorVanArchief
          ? caa?.bron
          : (voor != null && e.releaseId > 0 ? 'rel:${e.releaseId}' : null),
      formaat: voorVanArchief ? caa?.formaat : (e.format.isEmpty ? null : e.format),
    ));
    if (art.isEmpty) return null; // nothing found — don't cache a blank as the answer
    await _writeArt(dir, art);
    return art;
  }

  /// De eerste zes beelden van [e] en welke de voorkant, de achterkant en de cd is.
  Future<_DiscogsBeelden> _discogsBeelden(DiscogsEdition e) async {
    const look = 6;
    final take = e.images.length < look ? e.images.length : look;
    // Together, not one after another. These are plain image GETs to Discogs' CDN and do NOT go
    // through the rate-limited _get above, so waiting for each in turn bought nothing but delay.
    final datas = await Future.wait([for (var i = 0; i < take; i++) fetchImage(e.images[i].uri)]);
    final guessed = await rollenBuitenDeTekendraad(
      [for (var i = 0; i < take; i++) e.images[i].primary],
      [
        for (var i = 0; i < take; i++)
          e.images[i].height == 0 ? 1.0 : e.images[i].width / e.images[i].height,
      ],
      datas,
    );
    return (datas: datas, guessed: guessed);
  }

  /// The three scans from the Cover Art Archive, which says outright what each image is.
  ///
  /// The whole reason to ask here first: `Front`, `Back` and `Medium` are stated, where the Discogs
  /// path below has to infer them from shape and pixels. Nothing is guessed and nothing is
  /// downloaded to find out.
  ///
  /// Walks a few pressings, not one. The Japanese CD of *30* carries twenty-one scans and the
  /// British one carries none, so stopping at the best-ranked pressing would report "no back cover"
  /// for a record that plainly has one. A borrowed disc scan is the same disc art either way.
  Future<ReleaseArt?> _artFromMusicBrainz(String artist, String album, int expectedTracks) async {
    try {
      final mb = MusicBrainzService();
      final hits = await mb.searchReleases(
        artist,
        DiscogsService.plainTitle(album),
        expectedTracks: expectedTracks,
        max: 25,
      );
      if (hits.isEmpty) return null;

      // In waves, and the wave is the point. This walked up to twenty-five pressings ONE AT A TIME,
      // and the cap of four counted only pressings that turned out to have scans — so a record whose
      // first twenty entries are bare (common: catalogue stubs rank as high as documented pressings)
      // paid for twenty round trips in single file before it reached the fourth useful one. At one to
      // two seconds each that is half a minute, and it is the reason an album page could sit there
      // with no back cover and no disc for far longer than it had any right to.
      //
      // Four at a time, at most three waves. Asking four when one would have done costs three cached
      // lookups; asking them in turn cost seconds each. Order is still respected: the front comes
      // from the FIRST pressing that has one, because that is the sleeve this record is known by, so
      // the results are walked in hit order regardless of which answer arrived first.
      // Four at a time, and now it keeps going while a role is still missing.
      //
      // It used to stop after four pressings that had ANY scans, which is what a request budget buys
      // you — except the Cover Art Archive does not have one. Their own API documentation says it
      // plainly: "There are currently no rate limiting rules in place at coverartarchive.org."
      // Stopping at four while the back cover and the disc were still empty was caution paid to a
      // toll booth that is not there, and it is a large part of why so many records ended up with a
      // front and nothing else. The front is usually settled by the first pressing; the back and the
      // disc are the rare ones, so those are what the extra waves are for.
      //
      // Still bounded — this is somebody's charity server and each wave is four image lookups.
      const perWave = 4;
      const maxLooked = 12;
      Uint8List? front, back, disc;
      // Wélke persing de voorkant leverde. De lus loopt er tot twaalf langs en pakt van elk wat er
      // nog ontbreekt, dus "de eerste treffer" is niet hetzelfde als "de persing waar de hoes van
      // is" — en dat laatste is precies wat `ReleaseArt.bron` moet zeggen.
      String? frontVan, frontFormaat;
      var looked = 0;
      for (var w = 0; w * perWave < hits.length && w < 5; w++) {
        if (looked >= maxLooked || (front != null && back != null && disc != null)) break;
        final wave = hits.skip(w * perWave).take(perWave).toList();
        final scans = await Future.wait([for (final r in wave) mb.art(r.mbid)]);
        for (var s = 0; s < scans.length; s++) {
          final images = scans[s];
          if (images.isEmpty) continue;
          if (looked >= maxLooked) break;
          looked++;
          // The three downloads together: they are separate GETs to archive.org and waiting for one
          // before starting the next added a second per role for nothing.
          final want = <String, MbImage>{};
          for (final i in images) {
            if (front == null && i.isFront) want.putIfAbsent('front', () => i);
            if (back == null && i.isBack) want.putIfAbsent('back', () => i);
            if (disc == null && i.isDisc) want.putIfAbsent('disc', () => i);
          }
          if (want.isEmpty) continue;
          final keys = want.keys.toList();
          // De achterkant op zijn grootst ([MusicBrainzService.fetchGrootste]); de rest op de 1200.
          final bytes = await Future.wait(
              [for (final k in keys) k == 'back' ? mb.fetchGrootste(want[k]!) : mb.fetchImage(want[k]!.full)]);
          for (var n = 0; n < keys.length; n++) {
            switch (keys[n]) {
              case 'front':
                if (front == null && bytes[n] != null) {
                  front = bytes[n];
                  frontVan = wave[s].mbid;
                  frontFormaat = wave[s].format.isEmpty ? null : wave[s].format;
                }
              case 'back':
                back ??= bytes[n];
              case 'disc':
                disc ??= bytes[n];
            }
          }
        }
      }
      if (front == null && back == null && disc == null) return null;
      return ReleaseArt(
          front: front,
          back: back,
          disc: disc,
          bron: frontVan == null ? null : 'mb:$frontVan',
          formaat: frontVan == null ? null : frontFormaat);
    } catch (_) {
      return null; // no art from here is not an error — the Discogs path takes over
    }
  }

  /// The first release Discogs offers for this record, in two requests.
  ///
  /// Deliberately not [edition]: no master walk, no per-format version lists, no track-count fitting.
  /// Those exist to pick the RIGHT pressing, and that question costs about thirty-six requests out of
  /// sixty a minute. For artwork any pressing of the record will do — the pictures are of the same
  /// record either way — so this asks the search for a release and fetches it. Two requests.
  ///
  /// Returns null on anything doubtful, and the caller then falls back to the full chain: a wrong
  /// record's sleeve is worse than a slow one.
  Future<DiscogsEdition?> _quickRelease(String artist, String album) async {
    final who = cleanArtistName(artist);
    final title = DiscogsService.plainTitle(album);
    final body = await _get(
      'https://api.discogs.com/database/search?type=release&per_page=5'
      '&artist=${_q(who)}&release_title=${_q(title)}',
    );
    final results = body?['results'] as List<dynamic>? ?? const [];
    for (final r in results.take(3)) {
      if (r is! Map<String, dynamic>) continue;
      final id = (r['id'] as num?)?.toInt() ?? 0;
      if (id <= 0) continue;
      // The search states the formats; a promo single carrying the album's name is not the album.
      final formats = [for (final f in (r['format'] as List<dynamic>? ?? const [])) f.toString()];
      if (formats.any(DiscogsService.notAnAlbum.hasMatch)) continue;
      final e = await release(id);
      if (e != null && e.images.isNotEmpty) return e;
    }
    return null;
  }

  /// The scans of ONE pressing, because the user named it. No borrowing from anywhere else.
  Future<ReleaseArt?> _artFromCaa(String mbid) async {
    try {
      final mb = MusicBrainzService();
      final images = await mb.art(mbid);
      if (images.isEmpty) return null;
      Uint8List? front, back, disc;
      for (final i in images) {
        if (front == null && i.isFront) front = await mb.fetchImage(i.full);
        if (back == null && i.isBack) back = await mb.fetchGrootste(i);
        if (disc == null && i.isDisc) disc = await mb.fetchImage(i.full);
      }
      if (front == null && back == null && disc == null) return null;
      // De persing die dit antwoordde staat erbij, maar alleen als er werkelijk een VOORKANT uit
      // kwam: `bron` zegt waar [ReleaseArt.front] vandaan komt, en een achterkant zonder voorkant
      // zegt niets over de hoes die straks op Start staat.
      return ReleaseArt(front: front, back: back, disc: disc, bron: front == null ? null : 'mb:$mbid');
    } catch (_) {
      return null;
    }
  }

  /// A disc scan from any other pressing of this record, or null.
  ///
  /// Bounded hard: two extra releases, three images each. The disc is nearly always among the
  /// first few scans, and this runs on the sixty-a-minute budget shared with everything else.
  Future<Uint8List?> _discFromAnotherPressing(String artist, String album, int skip) async {
    try {
      final masters = await masterIds(artist, album);
      if (masters.isEmpty) return null;
      final versions = DiscogsService.orderByPreference(
        await _versions(masters.first, format: 'CD'),
      );
      var tried = 0;
      for (final v in versions) {
        if (v.id == skip || tried >= 2) continue;
        tried++;
        final other = await release(v.id);
        // De drie tegelijk ophalen en in ÉÉN oversteek laten beoordelen. Los per scan waren dit
        // drie keer een isolate erbij, en de volgorde beslist toch al — zie [eersteSchijf].
        final drie = (other?.images ?? const <DiscogsImage>[]).take(3).toList();
        final bytes = await Future.wait([for (final img in drie) fetchImage(img.uri)]);
        final k = await eersteSchijfBuitenDeTekendraad(bytes);
        if (k != null) return bytes[k];
      }
    } catch (_) {
      /* no disc is not an error, just no animation */
    }
    return null;
  }

  String get artDir => '$appDir${Platform.pathSeparator}releaseart';

  /// De scans van dit album van de pc naar dit toestel, op volle grootte en zonder de keten: "vooraf op dit toestel"
  /// (scans_vooraf.dart). Wat er al af ligt, kost niets; gsm-formaat is nooit af ([_vanPcOfVers]), dat komt opnieuw.
  Future<Voorafstand> scansVooraf(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles = const {},
    String? plaat,
  }) async {
    final dir = artMap(artist, album, expectedTracks, pinned, pinnedMbid, roles);
    final al = await _readArt(dir);
    if (al != null && await _afgerond(dir, al)) return Voorafstand.al;
    final pc = vanDePc;
    if (pc == null) return Voorafstand.geenPc;
    final ({ReleaseArt art, bool klaar})? v;
    try {
      v = await pc(artist, album, plaat: plaat).timeout(const Duration(seconds: 30));
    } catch (_) {
      return Voorafstand.geenPc;
    }
    final a = v?.art;
    if (v == null || a == null || (a.back == null && a.disc == null)) return Voorafstand.nietOpPc;
    await _writeArt(dir, a, done: v.klaar);
    return Voorafstand.gehaald;
  }

  /// Are this record's scans already on disk?
  ///
  /// Answers from the `done` marker rather than from the images, because a release that genuinely
  /// has only a front cover is finished too — see [DiscogsArtwork._writeArt]. Exists so the warmer
  /// can tell an album that still needs its artwork from one that already has it, without going near
  /// the network.
  Future<bool> hasReleaseArt(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles = const {},
  }) async {
    final key = artCacheKey(artist, album, expectedTracks, pinned, pinnedMbid, roles);
    try {
      return await File('$artDir${Platform.pathSeparator}$key${Platform.pathSeparator}done').exists();
    } catch (_) {
      return false;
    }
  }

  /// De scans die al op schijf staan, zonder één netwerkverzoek.
  ///
  /// **Waarom dit naast [hasReleaseArt] moet bestaan.** Die laatste beantwoordt "is hier al eens
  /// gekeken" met een blik op één markeerbestand, en dat was genoeg zolang de verwarmer alleen
  /// hoefde te weten of hij een plaat mocht overslaan. Sinds hij de gevonden hoes ook aan de
  /// bibliotheek geeft is dat te weinig: overslaan betekent dan dat elke plaat die in een vórige
  /// sessie gewarmd is voor altijd zonder hoes blijft, want die komt hier nooit meer langs.
  ///
  /// Dezelfde sleutel als [DiscogsArtwork.releaseArt], want het gaat om precies dezelfde map — een
  /// eigen berekening hier zou vroeg of laat uit elkaar lopen met die daar, en dan leest dit
  /// bestendig de verkeerde map uit zonder dat iets het zegt. Daarom loopt hij via [artMap].
  ///
  /// **Tweede reden, erbij op 12-09-2026.** Saber over de cd op "nu speelt": "ik krijg altijd eerst
  /// dit als cd afbeelding, dan duurt het gemiddeld 10 sec eer de echte afbeelding er op komt, en
  /// dit op alle platformen" — en daarna: "eens het album al zijn covers heeft, automatisch of door
  /// mij gekozen, dan is dat toch maar rechtstreeks laden van het geheugen, dat moet instant zijn".
  /// [DiscogsArtwork.releaseArt] geeft de cache alleen meteen terug als de map AFGEROND heet;
  /// ontbreekt er nog een rol — een achterkant die deze plaat gewoon niet heeft — dan liep eerst de
  /// hele zoektocht, en tot die klaar was zag je de hoes als plaatje op de cd staan terwijl het
  /// echte cd-beeld al op schijf lag. Wie dit eerst aanroept, tekent wat er is.
  Future<ReleaseArt?> cachedReleaseArt(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles = const {},
    String? plaat,
    int? jaar,
    /// Wachten tot de cd is bijgesneden ([snijCdBij]). Voor wie hem doorgeeft; wie tekent, toont liever meteen wat er is.
    bool snij = false,
  }) async {
    final dir = artMap(artist, album, expectedTracks, pinned, pinnedMbid, roles);
    var art = await _readArt(dir);
    if (snij) art = await _metRechteCd(dir, art);
    if ((roles['front'] ?? '').isNotEmpty || artist.isEmpty || album.isEmpty) return art;
    // De digitale voorkant als hij al op schijf ligt — zie [releaseArt]. Geen netwerk: wie dit vraagt,
    // wil meteen tekenen. Met [plaat] die van díe plaat (zie [releaseArt]).
    return _metDigitaal(
        art,
        await CoverEnricher(settings)
            .digitaleVoorkant(artist, album, netwerk: false, plaat: plaat, jaar: jaar));
  }

  /// Wat er al eens van schijf gelezen is, per map — en dan HETZELFDE object terug.
  ///
  /// **Waarom hetzelfde object, en niet alleen dezelfde bytes.** Saber op 10-10-2026, op Nu speelt:
  /// *"bij het laden van de hoes en cd zie je een lichte verspringing als je naar het volgende liedje
  /// gaat. de app moet altijd de hoezen herladen heb ik de indruk."* Dat klopte: elke vraag las
  /// front, back en disc opnieuw van schijf, en bij een nummerwissel gebeurde dat twee keer
  /// (`cachedReleaseArt` en daarna `releaseArt`). Een `Image.memory` herkent een beeld aan zijn
  /// bytes-OBJECT, niet aan de inhoud — dus elke lezing was voor Flutter een nieuw beeld, dat opnieuw
  /// gedecodeerd werd terwijl er even niets stond. Met hetzelfde object vindt Flutter het in zijn
  /// eigen beeldcache en staat het er meteen.
  ///
  /// Zestien albums: ruim genoeg voor een wachtrij en heen en weer bladeren; een scan is een paar
  /// honderd KB. [_writeArt] vergeet een map zodra er nieuwe scans in komen.
  static final Map<String, ReleaseArt> _gelezen = <String, ReleaseArt>{};
  static const int kGelezenMax = 16;

  static ReleaseArt? _uitGeheugen(String pad) {
    final a = _gelezen.remove(pad);
    if (a != null) _gelezen[pad] = a; // weer achteraan: het laatst gebruikt gaat het laatst weg
    return a;
  }

  static void _onthoud(String pad, ReleaseArt art) {
    _gelezen.remove(pad);
    _gelezen[pad] = art;
    while (_gelezen.length > kGelezenMax) {
      _gelezen.remove(_gelezen.keys.first);
    }
  }

  /// De scans van dit album als ze al in het geheugen liggen — zonder schijf en zonder net, dus
  /// meteen. Voor het eerste beeld na een albumwissel; zie `AlbumArt.didUpdateWidget`.
  ReleaseArt? artInGeheugen(
    String artist,
    String album, {
    int expectedTracks = 0,
    int? pinned,
    String? pinnedMbid,
    Map<String, String> roles = const {},
  }) =>
      _uitGeheugen(artMap(artist, album, expectedTracks, pinned, pinnedMbid, roles).path);

  /// Alles vergeten. Voor toetsen.
  static void vergeetGelezenVoorToets() => _gelezen.clear();

  /// Laat de gelezen scans los: op een tv zonder scherm kijkt niemand ernaar (main.dart, `geefGeheugenVrij`). Ze staan
  /// op schijf.
  static void geefVrij() => _gelezen.clear();

  Future<ReleaseArt?> _readArt(Directory dir) async {
    final al = _uitGeheugen(dir.path);
    if (al != null) return al;
    try {
      if (!await dir.exists()) return null;
      Future<Uint8List?> one(String n) async {
        final f = File('${dir.path}${Platform.pathSeparator}$n');
        return await f.exists() ? await f.readAsBytes() : null;
      }

      final bronBestand = File('${dir.path}${Platform.pathSeparator}bron');
      String? gelezenBron;
      if (await bronBestand.exists()) {
        final s = (await bronBestand.readAsString()).trim();
        // Een leeg bestand is geen herkomst. Zonder deze regel zou `bron: ''` doorgegeven worden, en
        // dat is in `adoptAlbumCover` niet-null — een lege persing die de hoes tóch boven de
        // bestanden zet, op grond van niets.
        if (s.isNotEmpty) gelezenBron = s;
      }
      final formaatBestand = File('${dir.path}${Platform.pathSeparator}formaat');
      final gelezenFormaat = await formaatBestand.exists() ? (await formaatBestand.readAsString()).trim() : '';
      final art = ReleaseArt(
        front: await one('front'),
        back: await one('back'),
        disc: await one(_kCdRecht).then((b) => b == null || b.isEmpty ? one('disc') : b),
        // Ontbreekt dit bestand, dan is dit een map van vóór deze versie. Dat is geen fout: het
        // betekent alleen dat er geen persing bij staat, en dan gedraagt alles zich als voorheen.
        bron: gelezenBron,
        // Ook dit kan ontbreken (van vóór 18-10-2026): dan een cd, zoals altijd.
        formaat: gelezenFormaat.isEmpty ? null : gelezenFormaat,
      );
      // Een map zonder één enkele afbeelding is GEEN antwoord.
      //
      // Hij gaf hier `ReleaseArt(null, null, null)` terug, en dat is niet hetzelfde als "niets
      // gevonden" — het telt bovenaan als een cachetreffer en in de widget als `art != null`, dus het
      // OVERSCHRIJFT wat er al op het scherm stond. Zo werd een leeggeruimd mapje een album zonder
      // hoes en zonder cd, en werd er nooit meer gezocht.
      if (art.front == null && art.back == null && art.disc == null) return null;
      _onthoud(dir.path, art);
      return art;
    } catch (_) {
      return null;
    }
  }

  /// De bijgesneden cd ([rechteCd]) naast de scan `disc`. Leeg: bekeken, en er viel niets bij te snijden. Het cijfer hoort
  /// bij de regel: gaat die vooruit, dan wordt alles één keer opnieuw bekeken.
  static const _kCdRecht = 'disc-recht3', _kCdOud = ['disc-recht1', 'disc-recht2'];

  /// Hoe er gesneden wordt. Buiten de tekendraad: een grote scan kost op een gsm een seconde of meer.
  static Future<Uint8List?> Function(Uint8List) snijCd = (b) => compute(rechteCd, b);

  static final _snijdt = <String, Future<bool>>{};

  /// Snijdt de cd in [dir] bij als dat nog niet gebeurd is. Ja als hij er netter op werd.
  static Future<bool> snijCdBij(Directory dir) => _snijdt[dir.path] ??= _snijCdBij(dir).whenComplete(() {
        _snijdt.remove(dir.path);
      });

  static Future<bool> _snijCdBij(Directory dir) async {
    try {
      final recht = File('${dir.path}${Platform.pathSeparator}$_kCdRecht');
      final scan = File('${dir.path}${Platform.pathSeparator}disc');
      if (await recht.exists() || !await scan.exists()) return false;
      final b = await scan.readAsBytes();
      Uint8List? n;
      try {
        n = await snijCd(b);
      } catch (_) {/* niet te lezen: dan blijft hij zoals hij is */}
      // Intussen een andere scan gekozen: dan is dit het antwoord op een oude vraag.
      if (!listEquals(await scan.readAsBytes(), b)) return false;
      final tijdelijk = File('${recht.path}.nieuw');
      await tijdelijk.writeAsBytes(n ?? const []);
      await tijdelijk.rename(recht.path);
      for (final naam in _kCdOud) {
        final oud = File('${dir.path}${Platform.pathSeparator}$naam');
        if (await oud.exists()) await oud.delete();
      }
      final al = _gelezen[dir.path];
      // De hoes en de achterkant houden hun eigen object ([_gelezen]): anders flitsen ze.
      if (n != null && al != null) {
        _gelezen[dir.path] = ReleaseArt(front: al.front, back: al.back, disc: n, bron: al.bron, formaat: al.formaat);
      }
      return n != null;
    } catch (_) {
      return false;
    }
  }

  /// [art] met de bijgesneden cd uit [dir].
  Future<ReleaseArt?> _metRechteCd(Directory dir, ReleaseArt? art) async {
    final cd = art?.disc;
    if (art == null || cd == null || isRechteCd(cd)) return art;
    await snijCdBij(dir);
    final nu = await _readArt(dir);
    final recht = nu?.disc;
    if (nu == null || recht == null || !isRechteCd(recht)) return art;
    try {
      if (!listEquals(await File('${dir.path}${Platform.pathSeparator}disc').readAsBytes(), cd)) return art;
    } catch (_) {
      return art;
    }
    if (identical(nu.front, art.front) && identical(nu.back, art.back)) return nu;
    return ReleaseArt(front: art.front, back: art.back, disc: recht, bron: art.bron, formaat: art.formaat);
  }

  /// Alle cd-foto's die er al lagen, één voor één met een rustpauze ertussen. Wat al bekeken is, kost niets.
  static Future<({int bekeken, int netter})> snijAlleCds(
      {Duration pauze = const Duration(milliseconds: 400), bool Function()? mag}) async {
    var bekeken = 0, netter = 0;
    try {
      await for (final d in Directory('$appDir${Platform.pathSeparator}releaseart').list()) {
        if (d is! Directory) continue;
        if (!await File('${d.path}${Platform.pathSeparator}disc').exists()) continue;
        if (await File('${d.path}${Platform.pathSeparator}$_kCdRecht').exists()) continue;
        while (mag?.call() == false) {
          await Future<void>.delayed(const Duration(seconds: 20));
        }
        bekeken++;
        if (await snijCdBij(d)) netter++;
        await Future<void>.delayed(pauze);
      }
    } catch (_) {/* de map is er nog niet, of verdween onderweg: de volgende keer verder */}
    return (bekeken: bekeken, netter: netter);
  }

  /// De map waarin de scans van deze plaat liggen. Zelfde sleutel voor iedereen die ernaar vraagt.
  Directory artMap(String artist, String album, int expectedTracks, int? pinned, String? pinnedMbid,
          Map<String, String> roles) =>
      Directory('$artDir${Platform.pathSeparator}'
          '${artCacheKey(artist, album, expectedTracks, pinned, pinnedMbid, roles)}');

  /// Een door de gebruiker AANGEWEZEN scan ophalen, bij de juiste balie.
  ///
  /// Elk archief bedient zijn eigen afbeeldingen, en Discogs wil zijn sleutel op het verzoek. Die
  /// splitsing maakt de app elders al — zie het opslaan van een gekozen hoes in `main.dart` en
  /// `booklet.dart`, waar letterlijk staat: *"Discogs images need the app's token; the Cover Art
  /// Archive is open"*. Alleen hier niet, en juist hier deed het pijn.
  ///
  /// Wijs je een cd aan in de MusicBrainz-kolom van de galerij, dan is dat een `coverartarchive.org`-
  /// adres. Dat werd met een `Authorization: Discogs token=…` opgehaald — een sleutel voor een heel
  /// ander huis, en bij een leeg token zelfs een lege sleutel. Mislukte die GET, dan bleef `saidDisc`
  /// leeg, ging de app **zelf gokken** welke scan de schijf was, en werd die gok gecached. Precies de
  /// klacht: "de cd is er niet altijd terwijl ik die wel heb aangeduid."
  Future<Uint8List?> _rolPlaatje(String url) =>
      url.contains('coverartarchive.org') ? MusicBrainzService().fetchImage(url) : fetchImage(url);

  /// Hoe lang een ONVOLLEDIG antwoord meegaat.
  ///
  /// Sommige platen hebben werkelijk geen scan van de achterkant of de schijf, en die elke keer
  /// opnieuw gaan zoeken is precies waar het merkteken `done` voor gemaakt is. Maar "nu niet
  /// gevonden" is niet hetzelfde als "bestaat niet": scans worden bij het Cover Art Archive dagelijks
  /// bijgeladen, en een Discogs-token dat later ingevuld wordt opent een bron die er eerst niet was.
  ///
  /// Een VOLLEDIG antwoord — hoes, achterkant én cd — vervalt nooit; daar valt niets aan te
  /// verbeteren. Alleen een onvolledig antwoord krijgt een houdbaarheidsdatum, zodat het hooguit
  /// eens per twee weken één zoekronde kost in plaats van bij elk bezoek.
  static const _onvolledigGeldig = Duration(days: 14);

  /// Is dit een afgerond antwoord waar niets meer aan te halen valt?
  Future<bool> _afgerond(Directory dir, ReleaseArt art) async {
    final merk = File('${dir.path}${Platform.pathSeparator}done');
    if (!await merk.exists()) return false;
    if (art.front != null && art.back != null && art.disc != null) return true;
    try {
      return DateTime.now().difference((await merk.stat()).modified) < _onvolledigGeldig;
    } catch (_) {
      return true; // een tijd die niet te lezen is, is geen reden om alles opnieuw te doen
    }
  }

  /// Het briefje "het bredere archief is hier al doorzocht en gaf niets".
  ///
  /// **Waarom.** De zoektocht over ANDERE persingen is de duurste stap van de keten: een zoekvraag
  /// bij MusicBrainz (één per seconde) plus golven van archiefverzoeken. Gemeten op 12-09-2026 in
  /// `warm.log`: veertig keer "archief over andere persingen: niets" in één veeg, elk tot negentien
  /// seconden — en de volgende veeg begon er weer aan. Veertien dagen, net als [_onvolledigGeldig]
  /// en om dezelfde reden: er komen scans bij, maar niet van uur tot uur.
  Future<bool> breedGezocht(Directory dir) async {
    try {
      final f = File('${dir.path}${Platform.pathSeparator}breed-gezocht');
      if (!await f.exists()) return false;
      if (DateTime.now().difference((await f.stat()).modified) < _onvolledigGeldig) return true;
      await f.delete().catchError((_) => f);
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> onthoudBreedGezocht(Directory dir) async {
    try {
      await dir.create(recursive: true);
      await File('${dir.path}${Platform.pathSeparator}breed-gezocht').writeAsString('1');
    } catch (_) {/* zonder briefje kost het één herhaalde zoektocht */}
  }

  Future<void> _writeArt(Directory dir, ReleaseArt art, {bool done = true, bool klein = false}) async {
    // Nieuwe scans: wat er van deze map in het geheugen lag, klopt niet meer. Ook ná het schrijven
    // (zie `finally`), want een lezing tussendoor zou een half geschreven map onthouden.
    _gelezen.remove(dir.path);
    try {
      await dir.create(recursive: true);
      Future<void> one(String n, Uint8List? b) async {
        if (b != null) await File('${dir.path}${Platform.pathSeparator}$n').writeAsBytes(b);
      }

      await one('front', art.front);
      await one('back', art.back);
      // Kwam de bijgesneden cd uit deze map en gaat hij er weer in, dan blijft de scan de scan. Een andere scan: opnieuw
      // bekijken.
      final cd = art.disc, recht = File('${dir.path}${Platform.pathSeparator}$_kCdRecht');
      if (cd != null && !(await recht.exists() && listEquals(await recht.readAsBytes(), cd))) {
        final scan = File('${dir.path}${Platform.pathSeparator}disc');
        if (!(await scan.exists() && listEquals(await scan.readAsBytes(), cd))) {
          await scan.writeAsBytes(cd);
          if (await recht.exists()) await recht.delete();
        }
      }
      // De herkomst hoort bij de plaatjes en niet alleen bij dit ene antwoord. Zonder dit regeltje
      // weet de tweede keer dat je een album opent niet meer van welke persing de hoes is — en dan
      // valt hij in de bibliotheek terug op "gok op naam" en verliest hij weer van de hoes in de
      // bestanden. Precies het gedrag dat we hier aan het repareren zijn, één dag later.
      if (art.bron != null) {
        await File('${dir.path}${Platform.pathSeparator}bron').writeAsString(art.bron!);
      }
      // En het formaat van die persing, om dezelfde reden: de tweede keer is het anders een cd.
      if (art.formaat != null) {
        await File('${dir.path}${Platform.pathSeparator}formaat').writeAsString(art.formaat!);
      }
      // A marker, so a release that genuinely has only a front cover isn't refetched every visit.
      //
      // Withheld when the background warmer wrote a partial answer from the free sources only. The
      // images are worth keeping — the sleeve shows at once — but the record has not been fully looked
      // up, and marking it done would mean the page never goes on to find the back and the disc.
      // In gsm-formaat (op mobiele data, zie [_vanPcOfVers]): het briefje "klein", zodat wifi ze op volle resolutie
      // haalt. Volle scans erover halen het weg.
      final kleinMerk = File('${dir.path}${Platform.pathSeparator}klein');
      if (klein) {
        await kleinMerk.writeAsString('1');
      } else if (await kleinMerk.exists()) {
        await kleinMerk.delete();
      }
      if (!done) return;
      await File('${dir.path}${Platform.pathSeparator}done').writeAsString('1');
    } catch (_) {
      /* a cache that can't be written is not worth failing over */
    } finally {
      _gelezen.remove(dir.path);
    }
  }

  /// Discogs serves images from its own CDN and wants the same User-Agent as the API.
  /// [fetchImage] for a url that may not be there. Saves the caller a null dance per image.
  Future<Uint8List?> _fetchIf(String? url) async =>
      (url == null || url.isEmpty) ? null : fetchImage(url);

  /// De achterkant en de cd van TheAudioDB, tegelijk opgehaald. Zie [releaseArt].
  Future<({Uint8List? back, Uint8List? disc})> _tadbBeelden(
      String artist, String album, void Function(String) step, {bool voorrang = false}) async {
    // Met voorrang voor wie de hele keten loopt (Nu speelt, de albumpagina): iemand kijkt naar de grijze
    // cd. De opwarmer (freeOnly) blijft achter in de rij.
    final info = await CoverEnricher(settings).albumInfo(artist, album, voorrang: voorrang);
    step('theaudiodb: ${info == null ? "GEEN ANTWOORD" : "achter=${info.backUrl != null} cd=${info.discUrl != null}"}');
    final r = await Future.wait([_fetchIf(info?.backUrl), _fetchIf(info?.discUrl)]);
    step('theaudiodb-afbeeldingen: achter=${r[0] != null} cd=${r[1] != null}');
    return (back: r[0], disc: r[1]);
  }

  /// De kopregels om [url] op te halen: het token alleen naar Discogs zelf. Ook voor een plaatje dat het
  /// scherm rechtstreeks laadt (`Image.network(headers:)`), zoals een artiestenfoto in Online zoeken.
  Map<String, String> beeldKoppen(String url) => {
        'User-Agent': DiscogsService._ua,
        if (scanBronVan(url) == ScanBron.discogs) 'Authorization': 'Discogs token=${settings.discogsToken.trim()}',
      };

  Future<Uint8List?> fetchImage(String url) async {
    try {
      // Het token alleen naar Discogs zelf. Deze ophaler kreeg ook adressen van elders aangereikt —
      // zie `scanBronVan` — en zette het token dan in de kopregel naar die andere dienst.
      final r = await http.get(Uri.parse(url), headers: beeldKoppen(url)).timeout(const Duration(seconds: 20));
      return r.statusCode == 200 && r.bodyBytes.length > 500 ? r.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }
}

/// Hoeveel treffers één zoekpagina geeft. Ook de maat waaraan [DiscogsChoices.losseReleases]
/// afmeet of die pagina hélemaal bruikbaar was, dus die twee mogen niet uit elkaar lopen.
const _zoekPagina = 100;

extension DiscogsChoices on DiscogsService {
  /// Every pressing Discogs lists, offered at once, with the scans filled in as they are found.
  ///
  /// Escape has SEVENTY-FIVE pressings, and the picker used to show two dozen after half a minute
  /// of waiting. The reason was the shape of the work: it fetched each release in full — one
  /// request apiece, a second apart — before showing anything at all.
  ///
  /// But a master's versions listing already carries — a hundred pressings per request — everything
  /// a row needs to be worth reading: format, label, catalogue number, country, year and the front
  /// cover. Measured on Escape, all seventy-five come back in 655 ms. So the list is built from that
  /// and handed over immediately, page by page.
  ///
  /// The per-release lookups — the only way to learn whether a pressing has a back or a disc, since
  /// Discogs never says what an image is — are NOT done here. Running them for forty rows up front,
  /// a request apiece on a lane that allows sixty a minute, spent most of a minute on rows the user
  /// never scrolled to. They belong to whoever puts a row on screen: see [DiscogsService.detailOf].
  ///
  /// Walks SEVERAL masters, not just the best-scoring one. Discogs has twenty-two masters titled
  /// "Michael Jackson - Thriller", and the top-scoring one is a vinyl-only entry with two versions
  /// — so the gallery showed vinyl and swore there were no CDs, while the site plainly has them.
  ///
  /// [pinned] is prepended unconditionally: the pressing the user already chose must never be
  /// missing from the list of choices.
  Future<List<ReleaseChoice>> releaseChoices(
    String artist,
    String album, {
    int max = 400,
    int maxPaginas = 6,
    int? pinned,
    void Function(List<ReleaseChoice>)? onPartial,
    void Function(int totaal, bool meer, int andereMasters)? onEinde,
    bool Function()? gestopt,
  }) async {
    final rows = <ReleaseChoice>[];
    final seen = <int>{};

    var vol = false;
    void addVersion(DiscogsVersion v) {
      if (v.id <= 0) return;
      // A tape scan is not what anyone is choosing to describe their FLACs with.
      //
      // VOOR `seen`, en dat is geen detail: kwam het id hier in de lijst van geziene, dan gold de
      // vastgezette uitgave hieronder als "staat er al" en werd hij niet opgehaald. Iemand met een
      // cassette als vaste keuze zag zijn eigen keuze dan nergens meer staan.
      if (v.major.toLowerCase().contains('cassette')) return;
      // KIJKEN of hij al gezien is, nog niet BIJSCHRIJVEN. Die volgorde draagt twee dingen die
      // allebei fout gingen toen ze door elkaar liepen:
      //
      //  - Een dubbele mag geen "de lijst is afgekapt" opleveren; er gaat niets verloren.
      //  - Maar een persing die wegvalt OMDAT de lijst vol is, mag niet als gezien te boek staan.
      //    De vastgezette uitgave hieronder wordt namelijk alleen apart opgehaald als hij níet in
      //    deze verzameling zit — en dan verdwijnt precies de uitgave die de gebruiker zelf koos
      //    uit de lijst met keuzes, zonder een woord.
      if (seen.contains(v.id)) return;
      if (rows.length >= max) {
        // De lijst zit vol MIDDEN in een pagina. `stop` kijkt alleen tussen pagina's door, dus
        // zonder deze regel vielen die laatste vijftig persingen weg terwijl de lus daarna netjes
        // meldde dat alles binnen was.
        vol = true;
        return;
      }
      seen.add(v.id);
      rows.add(rijVanVersie(v));
    }

    // ── De lijst, pagina voor pagina ─────────────────────────────────────────
    //
    // Er stond één request per master en dat was één PAGINA per master: vijftig persingen, en van
    // een plaat met meer was de rest onzichtbaar. Er was geen melding, geen "en nog 90" — de lijst
    // hield gewoon op, en wie de cd zocht die er wél is kreeg hem nooit te zien.
    //
    // Elke pagina wordt doorgegeven zodra hij binnen is. Dat is wat het snel houdt: de eerste
    // honderd staan er na één request, de rest schuift er in stilte achteraan.
    //
    // De voorkeursvolgorde geldt BINNEN een pagina en niet over het geheel, en dat is een keuze.
    // Over het geheel sorteren kan pas als alles binnen is — dan zou de lijst pas ná de laatste
    // pagina mogen verschijnen, of hij zou bij elke pagina onder je vinger door schudden. Discogs
    // levert op datum, dus de oorspronkelijke persing staat sowieso op pagina één; wie iets
    // specifieks zoekt heeft de formaatknoppen en het nummerveld.
    var totaal = 0;
    var meer = false;
    final masters = await masterIds(artist, album);
    final teLopen = masters.take(3).toList();
    for (final master in teLopen) {
      if (gestopt?.call() ?? false) break;
      if (rows.length >= max) {
        // Hier stond alleen `break`. Dan bleven master twee en drie ONGELEZEN terwijl de lijst
        // rapporteerde dat alles binnen was — en het master met de cd die iemand zoekt kan er
        // precies één van zijn.
        meer = true;
        break;
      }
      // No format filter: one unfiltered call returns every pressing, where asking per format cost
      // a request each and still capped what came back.
      await versionsOf(
        master,
        maxPaginas: maxPaginas,
        // Twee redenen om te stoppen: de lijst is vol, of er kijkt niemand meer. Dat tweede is de
        // dialoog die dichtgegaan is — doorgaan zou minuten aan een baan van zestig per minuut
        // kosten voor een venster dat er niet meer is.
        stop: () => rows.length >= max || (gestopt?.call() ?? false),
        // Het GROOTSTE aantal, niet de som. Optellen over masters levert een getal dat niets
        // beschrijft: dezelfde persing hangt onder meerdere masters, cassettes tellen mee terwijl
        // ze hier wegvallen, en de masters die we niet gelopen hebben ontbreken erin. Het grootste
        // is wél een echte ondergrens — dát master heeft er zoveel — en zo wordt het ook gezegd.
        onEinde: (n, m) {
          if (n > totaal) totaal = n;
          meer = meer || m;
        },
        perPagina: (pagina) {
          for (final v in DiscogsService.orderByPreference(pagina)) {
            addVersion(v);
          }
          onPartial?.call([...rows]);
        },
      );
    }
    // Bewust NIET `masters.length > 3`. Dat leek eerlijk, maar [_masters] geeft élke treffer terug
    // die het zoeken opleverde, ook de promo-singles en de gelijknamige platen van iemand anders die
    // het juist wegscoorde. Voor een doorsnee album zijn dat er meer dan drie, dus die waarschuwing
    // zou bijna altijd aan staan — en een waarschuwing die altijd aan staat leest niemand meer,
    // precies wanneer de lijst wél echt afgekapt is.
    // En wat onder geen enkel gelopen master hing — zie [losseReleases]. Ná de masters, want die
    // leveren de volledige en best beschreven lijst; dit is de aanvulling erop.
    if (rows.length < max && !(gestopt?.call() ?? false)) {
      final losse = await losseReleases(artist, album, max: max);
      meer = meer || losse.meer;
      for (final r in losse.rijen) {
        if (r.releaseId <= 0 || seen.contains(r.releaseId)) continue;
        if (rows.length >= max) {
          vol = true;
          break;
        }
        seen.add(r.releaseId);
        rows.add(r);
      }
      onPartial?.call([...rows]);
    }
    meer = meer || vol;
    if (pinned != null && pinned > 0 && !seen.contains(pinned)) {
      final rij = await keuzeVanRelease(pinned);
      if (rij != null) {
        rows.insert(0, rij);
        seen.add(pinned);
        // Ook doorgeven. De aanroeper leest de lijst via [onPartial] — deze regel als enige alleen
        // via de retourwaarde geven is hoe de vastgezette uitgave uit de kiezer verdween.
        onPartial?.call([...rows]);
      }
    }
    // Hoeveel kandidaat-masters er ONGELEZEN bleven. Niet als waarschuwing — zie hierboven waarom
    // die bijna altijd zou afgaan — maar als mededeling, want dit is wél het plafond waarachter een
    // gezochte persing zich het makkelijkst verstopt: het zoeken kiest op naam, en de promo hangt
    // net onder de vierde gelijknamige plaat.
    onEinde?.call(totaal, meer, masters.length - teLopen.length);
    return rows;
  }

  /// Uitgaves die onder GEEN van de gelopen masters hangen.
  ///
  /// **Waarom dit er los naast staat.** De kiezer werkt van master naar persingen: zoek het album,
  /// pak de drie best scorende, en haal daar alle versies van op. Dat vindt alles wat netjes onder
  /// een master hangt — en niets anders. Op Discogs mag een uitgave ook helemaal los bestaan: een
  /// promo die niemand aan een master heeft geknoopt, een heruitgave die onder een vierde master
  /// zit, een persing die als los item is ingevoerd. Die stonden nergens, en er was geen manier om
  /// erachter te komen dat ze bestonden.
  ///
  /// Eén request, dezelfde zoekmachine die het master vond. Losser dan een master, dus dezelfde
  /// titelscore beslist die ook een master zou hebben afgewezen — anders komt hier de gelijknamige
  /// plaat van iemand anders bij.
  Future<({List<ReleaseChoice> rijen, bool meer})> losseReleases(String artist, String album,
      {int max = 100}) async {
    final who = cleanArtistName(artist);
    final titel = DiscogsService.plainTitle(album);
    final body = await _get(
      'https://api.discogs.com/database/search?type=release&per_page=$_zoekPagina'
      '${who.isEmpty ? '' : '&artist=${_q(who)}'}&release_title=${_q(titel)}',
    );
    final out = <ReleaseChoice>[];
    for (final it in (body?['results'] as List<dynamic>? ?? const [])) {
      if (out.length >= max) break;
      if (it is! Map<String, dynamic>) continue;
      final id = (it['id'] as num?)?.toInt() ?? 0;
      if (id <= 0) continue;
      if (DiscogsService.titleScore(it['title'] as String? ?? '', artist, album) < 4) continue;
      final formats = [for (final f in (it['format'] as List<dynamic>? ?? const [])) f.toString()];
      if (formats.any((f) => f.toLowerCase().contains('cassette'))) continue;
      final labels = [for (final l in (it['label'] as List<dynamic>? ?? const [])) l.toString()];
      // Discogs serveert een doorzichtige stip waar een uitgave geen afbeelding heeft; die als hoes
      // tonen is erger dan een leeg vak, want dan lijkt de rij een hoes te hebben.
      final thumb = (it['thumb'] as String?)?.trim() ?? '';
      out.add(ReleaseChoice(
        source: EditionSource.discogs,
        releaseId: id,
        format: formats.isEmpty ? '' : formats.first,
        label: labels.isEmpty ? null : labels.first,
        catno: (it['catno'] as String?)?.trim(),
        country: (it['country'] as String?)?.trim(),
        year: DiscogsService.jaarUit(it['year']),
        front: thumb.isEmpty || thumb.contains('spacer')
            ? null
            : ChoiceImage(thumb, thumb, alleenMiniatuur: true),
        detailed: false,
      ));
    }
    // Eén zoekpagina, en verder pagineren doet dit bewust niet: dit is de AANVULLING op de masters,
    // niet de hoofdlijst, en elke pagina is een request uit een budget van zestig per minuut.
    //
    // "Er zijn meer pagina's" is hier GEEN reden tot waarschuwen, en dat is de val waar dit bijna
    // in liep. Het zoeken op releases telt rauwe treffers — vóór de titelscore hieronder en vóór
    // het ontdubbelen. Een plaat met honderdtwintig persingen die de masters allang compleet hebben
    // opgehaald levert twee pagina's zoekresultaten op, en een korte titel als "30" duizenden die
    // hier stuk voor stuk afvallen. Op "meer pagina's" alarm slaan zet de oranje regel dus
    // permanent aan — precies waarom `masters.length > 3` er eerder uit is gehaald, en het zou de
    // grijze "alles opgehaald" op de andere tak voorgoed het zwijgen opleggen.
    //
    // Wat hier wél iets zegt: deze pagina was HELEMAAL bruikbaar. Viel geen enkele treffer af, dan
    // is de kans reëel dat de volgende er ook nog van dit album heeft. Dat is zeldzaam, en dat is
    // precies wat een waarschuwing hoort te zijn.
    final helePaginaBruikbaar = out.length >= _zoekPagina;
    return (rijen: out, meer: helePaginaBruikbaar && DiscogsService.paginaAantal(body) > 1);
  }

  /// Eén regel uit de versielijst, als rij voor de kiezer.
  ReleaseChoice rijVanVersie(DiscogsVersion v) => ReleaseChoice(
        source: EditionSource.discogs,
        releaseId: v.id,
        format: v.major.isEmpty ? v.format : v.major,
        // Uit de VOLLE formaatstring, want daar staat het in. De regel hierboven neemt liever
        // `major_formats` ("CD"), en juist daar valt "Unofficial Release" af.
        onofficieel: noemtOnofficieel(v.format),
        label: v.label,
        catno: v.catno,
        country: v.country,
        year: v.year,
        // The sleeve, straight from the listing — no lookup needed to show it.
        front: (v.thumb ?? '').isEmpty ? null : ChoiceImage(v.thumb!, v.thumb!, alleenMiniatuur: true),
        detailed: false,
      );

  /// Eén uitgave, op nummer opgezocht.
  ///
  /// Voor het veld waar de gebruiker een Discogs-nummer intypt. `detailed: false`, zodat de kiezer
  /// de scans langs zijn gewone weg ophaalt zodra de rij op het scherm staat — één weg naar die
  /// lookup en niet twee. De hoes komt wel meteen mee: het antwoord ligt er toch al, en een rij die
  /// een tel lang leeg is leest als "deze uitgave heeft niets".
  Future<ReleaseChoice?> keuzeVanRelease(int releaseId) async {
    if (releaseId <= 0) return null;
    final e = await release(releaseId);
    if (e == null) return null;
    DiscogsImage? hoes;
    for (final i in e.images) {
      if (i.primary) {
        hoes = i;
        break;
      }
    }
    hoes ??= e.images.isEmpty ? null : e.images.first;
    return ReleaseChoice(
      source: EditionSource.discogs,
      releaseId: e.releaseId,
      format: e.format,
      label: e.label,
      catno: e.catno,
      country: e.country,
      barcode: e.barcode,
      year: e.year,
      front: hoes == null ? null : ChoiceImage(hoes.uri, hoes.thumb, breedte: hoes.width, hoogte: hoes.height),
      detailed: false,
    );
  }

  /// Elke persing onder één master, op nummer opgezocht.
  ///
  /// Voor hetzelfde veld: plak je de link van een master, dan is dat de vraag "laat mij ALLE
  /// uitgaves van dít master zien" — en dat is meteen de uitweg als het zoeken op naam op het
  /// verkeerde master uitkwam, wat bij een plaat met een titel die vaker voorkomt gewoon gebeurt.
  ///
  /// Anders dan [releaseChoices] laat dit ook cassettes staan. Daar worden ze weggelaten omdat
  /// niemand zijn FLAC-map met een bandje beschrijft; hier is er expliciet om dít master gevraagd,
  /// en dan is "alles" ook alles.
  Future<List<ReleaseChoice>> keuzesVanMaster(
    int master, {
    int max = 400,
    int maxPaginas = 6,
    void Function(List<ReleaseChoice>)? onPartial,
    void Function(int totaal, bool meer)? onEinde,
    bool Function()? gestopt,
  }) async {
    if (master <= 0) return const [];
    final rows = <ReleaseChoice>[];
    final seen = <int>{};
    var vol = false;
    await versionsOf(
      master,
      maxPaginas: maxPaginas,
      stop: () => rows.length >= max || (gestopt?.call() ?? false),
      onEinde: (totaal, meer) => onEinde?.call(totaal, meer || vol),
      perPagina: (pagina) {
        for (final v in DiscogsService.orderByPreference(pagina)) {
          if (v.id <= 0 || !seen.add(v.id)) continue;
          if (rows.length >= max) {
            vol = true;
            continue;
          }
          rows.add(rijVanVersie(v));
        }
        onPartial?.call([...rows]);
      },
    );
    return rows;
  }

  /// EVERY scan of one pressing, unlabelled and in the order Discogs lists them.
  ///
  /// The picker shows three; a release can carry thirty. When the roles come out wrong — and on a
  /// catalogue that never says what an image shows, they sometimes will — the user needs to see the
  /// rest to point at the right one.
  Future<List<ChoiceImage>> allImages(int releaseId) async {
    final e = await release(releaseId);
    return [
      for (final i in e?.images ?? const <DiscogsImage>[])
        ChoiceImage(i.uri, i.thumb, breedte: i.width, hoogte: i.height)
    ];
  }

  /// One pressing's scans, worked out and labelled. Public so the picker can ask for a row as it
  /// scrolls into view.
  ///
  /// This used to run for the first forty rows the moment the dialog opened, one after another, at
  /// a request each on a lane that allows sixty a minute — the better part of a minute of work for
  /// rows nobody had looked at yet. The listing already carries a sleeve for every row, so the list
  /// is usable immediately and this fills in what you actually put on screen.
  Future<ReleaseChoice?> detailOf(ReleaseChoice row) => _detail(row);

  /// Look up one pressing's scans and work out which is the front, the back and the disc.
  ///
  /// Only images that could BE a disc are downloaded. Discogs gives every image's dimensions, so the
  /// front (its one "primary") and the back (a rear inlay wraps the spine, so it is wider than tall)
  /// are settled without fetching anything. That leaves the squarish secondaries, and it stops at
  /// the first one that reads as a disc — typically one or two small thumbnails instead of twelve.
  Future<ReleaseChoice?> _detail(ReleaseChoice row) async {
    final e = await release(row.releaseId);
    if (e == null) return null;
    final imgs = e.images;
    ChoiceImage of(DiscogsImage i) => ChoiceImage(i.uri, i.thumb, breedte: i.width, hoogte: i.height);

    DiscogsImage? front, back, disc;
    for (final i in imgs) {
      if (front == null && i.primary) front = i;
    }
    // Geen "primary": dan is het eerste beeld de hoes — en dat staat vast vóór de achterkant gekozen
    // wordt. Dit stond onderaan, en dan was het eerste beeld nog vrij voor de achterkant. Op het scherm
    // gezien op 12-10-2026 bij "1, 2, 3 Soleils": een Italiaanse uitgave met één beeld (16907574) had
    // "✓ achterkant" met de hoes erin, en Ukraine (11728335, vier beelden, geen primary) had beeld 1
    // als hoes én als achterkant. Zelfde regel als [assignRoles].
    front ??= imgs.isEmpty ? null : imgs.first;
    // Eerst de cd, dan pas de achterkant — zoals [assignRoles] het per beeld doet. Andersom kon een cd
    // die in zijn doosje gefotografeerd is (vorm 1,1 tot 1,5; Discogs 36004678 is 600×525) als
    // achterinlay gekozen worden vóór er naar cd's gekeken werd, en dan kwam hij als cd niet meer aan
    // bod.
    //
    // The disc candidates, tested together. Still "the first one that reads as a disc wins" — the
    // order below decides, not whichever download happens to finish first — but the thumbnails are
    // 150px and off the rate-limited path, so fetching a handful at once costs less than waiting
    // for each in turn. Capped, because a release can carry thirty scans.
    final maybeDisc = [
      for (final i in imgs)
        if (!identical(i, front) && !i.isWide) i
    ].take(6).toList();
    final discBytes = await Future.wait([for (final i in maybeDisc) fetchImage(i.thumb)]);
    // Buiten de tekendraad, en dat is hier geen detail maar het verschil tussen een venster dat
    // reageert en eentje die stilstaat: dit draait voor élke rij die in de uitgavekiezer in beeld
    // komt, en `looksLikeDisc` ontcijfert per scan een plaatje in pure Dart. Zie
    // [eersteSchijfBuitenDeTekendraad].
    final k = await eersteSchijfBuitenDeTekendraad(discBytes);
    if (k != null) disc = maybeDisc[k];
    // De achterkant op vorm: een achterinlay, gemeten tegen de hoes — dezelfde regel als de albumpagina
    // ([kanAchterinlayZijn]). Hier stond "breder dan 1,4", en dat haalt een inlay van 1,2 tot 1,3
    // vrijwel nooit; zie daar wat er dan als achterkant verscheen.
    final hoesVorm = front != null && front.height > 0 ? front.width / front.height : 1.0;
    for (final i in imgs) {
      if (identical(i, front) || identical(i, disc)) continue;
      if (back == null && i.height > 0 && kanAchterinlayZijn(i.width / i.height, hoesVorm)) back = i;
    }
    // No inlay-shaped scan: fall back to the convention that the first spare secondary is the back.
    if (back == null) {
      for (final i in imgs) {
        if (identical(i, front) || identical(i, disc)) continue;
        back = i;
        break;
      }
    }
    return row.withArt(
      front: front == null ? row.front : of(front),
      back: back == null ? null : of(back),
      disc: disc == null ? null : of(disc),
      // The same answer carries the tracklist. Kept rather than discarded: it costs nothing, and
      // without it "take this pressing's numbering" had nothing to take.
      // De credit per nummer gaat MEE. Hij werd hier weggegooid terwijl `DiscogsTrack.artists` hem
      // al binnenhaalde — en dat is het veld waarmee de albumpagina twee gelijknamige rijen uit
      // elkaar houdt ("Dip It Low" tegen "Dip It Low" met Fabolous) en waarmee `matchAlbumTracks`
      // een bestand op de juiste rij legt. Gemeten over deze bibliotheek: 319 van de 450 platen met
      // een tracklijst dragen zo'n credit.
      tracks: e.tracklist.isEmpty
          ? null
          : [
              // Alleen wanneer de uitgave zelf zegt dat er beeld bij zit — zie
              // [DiscogsEdition.beeldErbij].
              for (final t in (e.beeldErbij
                  ? zonderBeeld(e.tracklist, (x) => x.position)
                  : e.tracklist))
                ChoiceTrack(t.position, t.title, t.seconds, artist: t.artists.join(', ')),
            ],
    );
  }
}

extension DiscogsSearch on DiscogsService {
  /// Album hits from Discogs, as the browse list already understands them.
  ///
  /// Deezer catalogues what streams; Discogs catalogues what was pressed, which is where the
  /// editions, the promos and the regional issues live. The id is the NEGATED release id so the
  /// album page can tell where a hit came from — Deezer ids are positive, and asking Deezer about
  /// a Discogs release would simply fail.
  Future<List<CatalogAlbumHit>> searchAlbums(String query, {int max = 12}) async {
    if (!available || query.trim().isEmpty) return const [];
    final b = await _get(
      'https://api.discogs.com/database/search'
      '?type=release&q=${_q(query.trim())}&per_page=${max * 2}',
    );
    final results = b?['results'] as List<dynamic>? ?? const [];
    final out = <CatalogAlbumHit>[];
    final seen = <String>{};
    for (final r in results) {
      if (r is! Map<String, dynamic>) continue;
      final id = (r['id'] as num?)?.toInt();
      final title = (r['title'] as String?)?.trim() ?? '';
      if (id == null || id <= 0 || title.isEmpty) continue;
      // Hits read "Artist - Title"; without the split every card would repeat the artist.
      var artist = '', album = title;
      final dash = title.indexOf(' - ');
      if (dash > 0) {
        artist = cleanArtistName(title.substring(0, dash));
        album = title.substring(dash + 3).trim();
      }
      // Cassettes and videos are not what anyone is looking for here.
      final formats = [
        for (final f in (r['format'] as List<dynamic>? ?? const [])) f.toString().toLowerCase(),
      ];
      if (formats.any((f) => f.contains('cassette') || f.contains('dvd') || f.contains('blu-ray')))
        continue;
      // One card per record, not one per pressing: twenty Thriller CDs is not twenty results.
      if (!seen.add('${artistKey(artist)}|${normKey(album)}')) continue;
      final cover = (r['cover_image'] ?? r['thumb']) as String?;
      final year = (r['year'] as String?)?.trim();
      out.add(
        CatalogAlbumHit(
          CatalogAlbum(
            -id,
            album,
            (cover != null && cover.isNotEmpty && !cover.contains('spacer')) ? cover : null,
            (year != null && year.length >= 4) ? year : null,
            0,
            'album',
            origin: CatalogRef.discogsRelease(id),
          ),
          artist,
        ),
      );
      if (out.length >= max) break;
    }
    return out;
  }
}

extension DiscogsStyles on DiscogsService {
  /// Albums in a given style — the one search Deezer cannot do at all.
  ///
  /// Deezer knows a handful of genres; Discogs has thousands of styles and will filter on them
  /// directly, which is what makes "more like this" mean something narrower than "more pop".
  /// [deep] trades the front of the list for further down it. Sorting by fewest owners would
  /// surface unfinished entries rather than obscure records, so the well-known sort is kept and the
  /// page is moved instead: the same quality of entry, just past the ones everybody knows.
  Future<List<CatalogAlbumHit>> searchByStyle(
    String style, {
    int max = 24,
    bool deep = false,
  }) async {
    if (!available || style.trim().isEmpty) return const [];
    final b = await _get(
      'https://api.discogs.com/database/search'
      '?type=master&style=${_q(style.trim())}&sort=have&sort_order=desc'
      '&per_page=${max * 2}&page=${deep ? 4 : 1}',
    );
    return stijlTreffers(b, max: max);
  }

  /// Wat een stijlzoekopdracht oplevert, als albums die de albumpagina kan openen.
  ///
  /// Los van het verzoek, zodat de vertaling — en vooral het etiket MASTER op elk album — zonder
  /// net en zonder token na te rekenen is. Zie `test/discogs_zoektreffers_test.dart`.
  static List<CatalogAlbumHit> stijlTreffers(Map<String, dynamic>? b, {int max = 24}) {
    final results = b?['results'] as List<dynamic>? ?? const [];
    final out = <CatalogAlbumHit>[];
    final seen = <String>{};
    for (final r in results) {
      if (r is! Map<String, dynamic>) continue;
      final id = (r['master_id'] as num?)?.toInt() ?? (r['id'] as num?)?.toInt();
      final title = (r['title'] as String?)?.trim() ?? '';
      if (id == null || id <= 0 || title.isEmpty) continue;
      var artist = '', album = title;
      final dash = title.indexOf(' - ');
      if (dash > 0) {
        artist = cleanArtistName(title.substring(0, dash));
        album = title.substring(dash + 3).trim();
      }
      if (artist.isEmpty) continue;
      if (!seen.add('${artistKey(artist)}|${normKey(album)}')) continue;
      final cover = (r['cover_image'] ?? r['thumb']) as String?;
      final year = (r['year'] as String?)?.trim();
      out.add(
        CatalogAlbumHit(
          CatalogAlbum(
            -id,
            album,
            (cover != null && cover.isNotEmpty && !cover.contains('spacer')) ? cover : null,
            (year != null && year.length >= 4) ? year : null,
            0,
            'album',
            // Een MASTER, geen persing: de zoekvraag hierboven vraagt `type=master`. Zonder dit
            // etiket las de albumpagina het negatieve id als RELEASE — en release 13814 is Billy
            // Nasty's technomix, waar master 13814 Nevermind is. Zo stond Nevermind vanaf
            // Alternative Rock met zesentwintig technonummers (11-09-2026).
            origin: CatalogRef.discogsMaster(id),
          ),
          artist,
        ),
      );
      if (out.length >= max) break;
    }
    return out;
  }
}
