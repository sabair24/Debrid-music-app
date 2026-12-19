/// Wire types shared with the Android/TV client and the Apple apps.
///
/// The field names are copied verbatim from the Kotlin server's
/// `server/src/main/kotlin/com/debridmusic/server/model/Dtos.kt`. That is deliberate: the Android
/// app already deserialises exactly this shape (`app/.../server/ServerDtos.kt`) and turns it into
/// its library (`MusicRepository.syncServerLibrary`), so speaking the same JSON means the phone
/// and the Shield work against this server without being rewritten.
///
/// Fields added here that Kotlin doesn't have (`edition`, `isSingle`, `bitsPerSample`, `ext`,
/// `trackTotal`) are safe: both clients ignore unknown keys.
///
/// The `fromJson` side is used by this same app running as a CLIENT — on the Mac and the iPad it
/// fills its [LibraryStore] from `/api/catalog` instead of from disk. Encoder and decoder sitting
/// in one file is the point: a field added to the wire cannot be forgotten on the way back in.
library;

/// JSON numbers arrive as int, but a hand-written fixture or another client may send a double or
/// a string. Coercing here keeps every call site free of the question.
int _int(Object? v, [int fallback = 0]) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? fallback,
      _ => fallback,
    };

int? _intOrNull(Object? v) => v == null ? null : _int(v);

String _str(Object? v, [String fallback = '']) => v is String ? v : fallback;

class ArtistDto {
  final String id;
  final String name;
  final String? artworkRef;
  final int albumCount;

  /// Portraits and backdrops the user picked by hand, by kind — zie `kArtSoorten` in
  /// `beeldvorm.dart` voor de lijst, en `achtergrondSoorten` voor welke soort bij welke SCHERMVORM
  /// hoort: `backdrop` is liggend, `backdrop_staand` is voor een iPad die je rechtop houdt.
  ///
  /// Carried so a Mac and an iPad show the picture that was chosen rather than going off and
  /// finding their own — which is the app arguing with its owner.
  final Map<String, String> artChoice;

  /// Wat luisteraars de artiest noemen (Last.fm), voor taal en stijl in de bibliotheek — zie `artiest_tags.dart`.
  final List<String> tags;

  const ArtistDto({
    required this.id,
    required this.name,
    this.artworkRef,
    this.albumCount = 0,
    this.artChoice = const {},
    this.tags = const [],
  });

  factory ArtistDto.fromJson(Map<String, dynamic> j) => ArtistDto(
        id: _str(j['id']),
        name: _str(j['name']),
        artworkRef: j['artworkRef'] as String?,
        albumCount: _int(j['albumCount']),
        artChoice: {
          for (final e in (j['artChoice'] as Map? ?? const {}).entries)
            if (e.value is String) '${e.key}': e.value as String,
        },
        tags: [
          for (final x in (j['tags'] as List? ?? const []))
            if (x is String) x,
        ],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'artworkRef': artworkRef,
        'albumCount': albumCount,
        'artChoice': artChoice,
        if (tags.isNotEmpty) 'tags': tags,
      };
}

class AlbumDto {
  final String id;
  final String artistId;
  final String artistName;
  final String title;
  final int? year;
  final String? artworkRef;
  final int trackCount;

  /// Which pressing this is, when the library holds more than one of the same record. Null for
  /// the ordinary case of a single pressing.
  final String? edition;
  final bool isSingle;

  /// Newest file time among its tracks — lets a client sort "recently added" without the tracks.
  final int addedMs;

  /// The exact pressing the user pinned, if they pinned one. Carried because the sleeve looks up
  /// its disc scan by release: without it a Mac or an iPad falls back to searching by artist and
  /// title, which gets the wrong pressing for exactly the records someone pinned one BECAUSE the
  /// automatic guess was wrong.
  final int? discogsRelease;
  final String? mbid;

  /// Told to keep its pressings together. The merge/unmerge control reads this, and without it a
  /// client shows the wrong state — offering to merge a record that already is.
  final bool merged;

  /// Per jaar gescheiden (`LibraryStore.scheidPerJaar`). Net als [merged]: zonder dit biedt een toestel de verkeerde knop aan.
  final bool gesplitst;

  /// What this record sounds like, as Discogs describes it. Feeds the Ontdek screen, which is
  /// simply empty on a device that has none.
  final List<String> styles;

  /// Welke hoes de eigenaar voor dit album GEKOZEN heeft, als merkteken.
  ///
  /// **Zonder dit blijft een verkeerde hoes op een telefoon voor altijd staan.** De hoescache daar
  /// heet naar `artiest|titel`, en die naam verandert niet als je een andere afbeelding kiest — dus
  /// het oude bestand ligt er nog, met de goede naam en de foute inhoud. Gemeten op 13-08-2026: op
  /// de pc de juiste hoes, op de telefoon het logo van een verzamelaar, en na elke herstart weer.
  ///
  /// Alleen voor een BEWUSTE keuze (een gecorrigeerde of opgeloste hoes), niet voor de automatische
  /// verrijking. Dat onderscheid is met opzet: de vingerafdruk van de catalogus telt dit veld mee,
  /// en als elke automatisch gevonden hoes hem liet bewegen zou het verrijken van een verse
  /// bibliotheek de hele catalogus honderden keren naar elk toestel duwen. Zie de uitleg boven die
  /// vingerafdruk in catalog.dart, die daar al voor waarschuwde.
  final String? artTag;

  /// De scans die de EIGENAAR heeft aangewezen: 'front', 'back' en/of 'disc' → adres.
  ///
  /// **Waarom dit over de lijn moet.** Deze keuzes stonden in `album_art_roles.json` op het toestel
  /// waar ze gemaakt waren, en nergens anders. Kies je op de iPad de juiste cd-scan, dan wist de pc
  /// daar niets van en de Shield dus ook niet — terwijl een vastgezette persing en een samengevoegde
  /// editie hier al jaren wél in staan. Dat is geen ontwerpkeuze geweest maar een gat.
  ///
  /// Het zijn adressen, geen bytes: klein genoeg om gewoon in de catalogus mee te reizen.
  final Map<String, String> artRoles;

  /// Welke plaat van een gedeelde naam dit is (`Album.plaat`): `master:95856` of `jaar:1991`, en anders null. Een
  /// toestel bewaart de hoezen en scans van zo'n tegel onder die plaat, net als de pc — anders deelden Marc Lavoine
  /// (1985) en (2001) op de gsm één hoes.
  final String? plaat;

  const AlbumDto({
    required this.id,
    required this.artistId,
    required this.artistName,
    required this.title,
    this.year,
    this.artworkRef,
    this.trackCount = 0,
    this.edition,
    this.isSingle = false,
    this.addedMs = 0,
    this.discogsRelease,
    this.mbid,
    this.merged = false,
    this.gesplitst = false,
    this.styles = const [],
    this.artTag,
    this.artRoles = const {},
    this.plaat,
  });

  factory AlbumDto.fromJson(Map<String, dynamic> j) => AlbumDto(
        id: _str(j['id']),
        artistId: _str(j['artistId']),
        artistName: _str(j['artistName']),
        title: _str(j['title']),
        year: _intOrNull(j['year']),
        artworkRef: j['artworkRef'] as String?,
        trackCount: _int(j['trackCount']),
        edition: j['edition'] as String?,
        isSingle: j['isSingle'] == true,
        addedMs: _int(j['addedMs']),
        discogsRelease: _intOrNull(j['discogsRelease']),
        mbid: j['mbid'] as String?,
        merged: j['merged'] == true,
        gesplitst: j['gesplitst'] == true,
        styles: [
          for (final v in (j['styles'] as List? ?? const []))
            if (v is String) v,
        ],
        artTag: j['artTag'] as String?,
        artRoles: {
          for (final e in (j['artRoles'] as Map? ?? const {}).entries)
            if (e.value is String) '${e.key}': e.value as String,
        },
        plaat: j['plaat'] is String && (j['plaat'] as String).isNotEmpty ? j['plaat'] as String : null,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'artistId': artistId,
        'artistName': artistName,
        'title': title,
        'year': year,
        'artworkRef': artworkRef,
        'trackCount': trackCount,
        'edition': edition,
        'isSingle': isSingle,
        'addedMs': addedMs,
        'discogsRelease': discogsRelease,
        'mbid': mbid,
        'merged': merged,
        if (gesplitst) 'gesplitst': true,
        'styles': styles,
        'artTag': artTag,
        if (artRoles.isNotEmpty) 'artRoles': artRoles,
        if (plaat != null) 'plaat': plaat,
      };
}

class TrackDto {
  final String id;
  final String albumId;
  final String artistId;
  final String title;
  final String artistName;
  final String albumTitle;
  final int trackNo;

  /// How many tracks the pressing has, as the file's own tag says it. Carried because the track
  /// list shows "3 / 12", and because it is what names an edition ("12 nummers") when the library
  /// holds more than one pressing of a record.
  final int trackTotal;
  final int discNo;
  final int durationMs;
  final int? bitrate;
  final int? sampleRate;
  final int? bitsPerSample;
  final bool lossless;
  final int sizeBytes;
  final int? year;
  final String? genre;
  final String? mime;
  final String streamPath;
  final String? artworkRef;
  final String ext;
  final int addedMs;

  /// Wat de spectrumproef op de PC van dit bestand vond, als hij gemeten is.
  ///
  /// Reist mee zodat een iPad of een gsm hetzelfde ziet als de pc. Daar staan de bestanden niet, dus
  /// meten kan er niet — en zonder dit veld toont de Kwaliteit-lijst op die toestellen "0 nummers"
  /// terwijl er achtentwintig staan. Dat is erger dan leeg: het liegt.
  ///
  /// Null voor alles wat nooit gemeten is, en de vorm is die van [Echtheidsoordeel.toJson] — hier
  /// als kale map, zodat deze laag niets van de meetlogica hoeft te weten.
  final Map<String, dynamic>? echt;

  /// Op welke RIJ van de uitgave dit bestand hoort, als iemand dat zelf heeft aangewezen.
  ///
  /// **Reist mee omdat de keuze op de PC staat en het scherm op een ander toestel.** Een telefoon
  /// leest zijn eigen `corrections.json`, en daar staat niets in: de bibliotheek komt daar uit deze
  /// catalogus. Zonder dit veld kwam een toewijzing die je op de gsm maakte wél bij de pc aan, maar
  /// zag je er nooit iets van terug — de rij bleef leeg en bij de volgende synchronisatie was je
  /// keuze van het scherm verdwenen.
  ///
  /// Null voor alles wat niemand heeft aangewezen, en dat is verreweg het meeste.
  final String? rij;

  /// Een twijfelgeval voor dit nummer (twijfel.dart): {id, bron, score, kwaliteit, ext}. Null voor bijna alles. Geen
  /// pad: de kopie blijft op de pc, een toestel luistert via `/kandidaat/<id>.<ext>`.
  final Map<String, dynamic>? twijfel;

  /// Wat de pc over de luidheid van dit bestand weet (gelijk volume, zie luidheid_winkel.dart):
  /// `{'i': LUFS, 'tp': piek}` bij een meting, `{'mk': kanalen}` bij meerkanaals en `{'f': 1}` bij
  /// definitief mislukt — die twee zonder getallen, zodat geen toestel er een versterking op kan
  /// zetten — of `{'her': 1}` als het na een bewerking opnieuw gemeten wordt. Null = ongemeten.
  ///
  /// De ruwe meting en geen dB: de keuze Uit/Gelijk/Luider is per toestel, dus elk toestel rekent zelf.
  final Map<String, dynamic>? luid;

  /// Of je dit bestand zelf koos (`vaste_keuze.dart`). Die keuze staat op de pc, en zonder dit veld
  /// telde Kwaliteit op de gsm andere getallen: daar was niets "zelf gekozen".
  final bool vast;

  /// Studio, cd of vinyl (kopiesoort.dart): "studio", "cd", "vinyl", of null — alleen nieuwe downloads hebben er een.
  /// Waar je hem zelf koos, met [soortGekozen]: dan waardeert de app alleen nog op binnen die soort.
  final String? soort;
  final bool soortGekozen;

  /// Welke soort de pc voor dit nummer nog zoekt (soortjacht.dart): "studio", "cd", "vinyl", of null.
  final String? zoekt;

  /// De andere versies van dit nummer (versies.dart): `{s, p, kies, lijst: [{id, stroom, ext, s, p, bits, hz, grootte,
  /// duur, t, v, x, sinds, luid}]}` — `s`/`p` van het anker zelf, `kies` het id van de versie die standaard speelt (geen:
  /// het anker). Null zonder versies.
  final Map<String, dynamic>? versies;

  /// Waar het bestand op de pc staat, ten opzichte van de bibliotheekmap, met `/` ("Amy Winehouse/Back to
  /// Black/01 - Rehab.flac"). Een gsm of iPad legt zijn kopie op dezelfde plek in Muziek/Debrid Music (Saber,
  /// 28-10-2026: "Zoals op de pc"). Null van een oudere pc.
  final String? rel;

  /// De verzameling waarin dit nummer op de pc staat (verzameling.dart), of null. Alleen als het er is: een catalogus
  /// zonder verzamelingen blijft byte voor byte wat hij was.
  final String? verzameling;

  const TrackDto({
    required this.id,
    required this.albumId,
    required this.artistId,
    required this.title,
    required this.artistName,
    required this.albumTitle,
    required this.streamPath,
    required this.ext,
    this.trackNo = 0,
    this.trackTotal = 0,
    this.discNo = 1,
    this.durationMs = 0,
    this.bitrate,
    this.sampleRate,
    this.bitsPerSample,
    this.lossless = false,
    this.sizeBytes = 0,
    this.year,
    this.genre,
    this.mime,
    this.artworkRef,
    this.addedMs = 0,
    this.echt,
    this.rij,
    this.twijfel,
    this.luid,
    this.vast = false,
    this.soort,
    this.soortGekozen = false,
    this.zoekt,
    this.versies,
    this.rel,
    this.verzameling,
  });

  /// True when the file is beyond what Sonos will accept (it plays FLAC/ALAC up to 24-bit but
  /// only to 48 kHz, and *skips* anything above rather than downsampling it). The cast path uses
  /// this to decide whether a Sonos target needs a converted stream.
  bool get needsSonosDownsample => (sampleRate ?? 0) > 48000;

  factory TrackDto.fromJson(Map<String, dynamic> j) => TrackDto(
        id: _str(j['id']),
        albumId: _str(j['albumId']),
        artistId: _str(j['artistId']),
        title: _str(j['title']),
        artistName: _str(j['artistName']),
        albumTitle: _str(j['albumTitle']),
        streamPath: _str(j['streamPath']),
        ext: _str(j['ext']),
        trackNo: _int(j['trackNo']),
        trackTotal: _int(j['trackTotal']),
        discNo: _int(j['discNo'], 1),
        durationMs: _int(j['durationMs']),
        bitrate: _intOrNull(j['bitrate']),
        sampleRate: _intOrNull(j['sampleRate']),
        bitsPerSample: _intOrNull(j['bitsPerSample']),
        lossless: j['lossless'] == true,
        sizeBytes: _int(j['sizeBytes']),
        year: _intOrNull(j['year']),
        genre: j['genre'] as String?,
        mime: j['mime'] as String?,
        artworkRef: j['artworkRef'] as String?,
        addedMs: _int(j['addedMs']),
        echt: j['echt'] is Map ? Map<String, dynamic>.from(j['echt'] as Map) : null,
        rij: j['rij'] as String?,
        twijfel: j['twijfel'] is Map ? Map<String, dynamic>.from(j['twijfel'] as Map) : null,
        luid: j['luid'] is Map ? Map<String, dynamic>.from(j['luid'] as Map) : null,
        vast: j['vast'] == true,
        soort: j['soort'] is String ? j['soort'] as String : null,
        soortGekozen: j['soortGekozen'] == true,
        zoekt: j['zoekt'] is String ? j['zoekt'] as String : null,
        versies: j['versies'] is Map ? Map<String, dynamic>.from(j['versies'] as Map) : null,
        rel: j['rel'] is String ? j['rel'] as String : null,
        verzameling: j['verz'] is String && (j['verz'] as String).isNotEmpty ? j['verz'] as String : null,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'albumId': albumId,
        'artistId': artistId,
        'title': title,
        'artistName': artistName,
        'albumTitle': albumTitle,
        'trackNo': trackNo,
        'trackTotal': trackTotal,
        'discNo': discNo,
        'durationMs': durationMs,
        'bitrate': bitrate,
        'sampleRate': sampleRate,
        'bitsPerSample': bitsPerSample,
        'lossless': lossless,
        'sizeBytes': sizeBytes,
        'year': year,
        'genre': genre,
        'mime': mime,
        'streamPath': streamPath,
        'artworkRef': artworkRef,
        'ext': ext,
        'addedMs': addedMs,
        // Alleen als er iets te melden valt. Bij een verse bibliotheek is dit veld voor bijna elk
        // nummer null, en een null per nummer meesturen kost bytes zonder iets te zeggen.
        if (echt != null) 'echt': echt,
        if (rij != null && rij!.isNotEmpty) 'rij': rij,
        if (twijfel != null) 'twijfel': twijfel,
        if (luid != null) 'luid': luid,
        if (vast) 'vast': true,
        if (soort != null) 'soort': soort,
        if (soortGekozen) 'soortGekozen': true,
        if (zoekt != null) 'zoekt': zoekt,
        if (versies != null) 'versies': versies,
        if (rel != null) 'rel': rel,
        if (verzameling != null) 'verz': verzameling,
      };
}

class CatalogDto {
  final List<ArtistDto> artists;
  final List<AlbumDto> albums;
  final List<TrackDto> tracks;
  final int generatedAt;

  /// De stand van gelijk volume op de pc (`LuidheidStatus.toJson`): doet hij mee, meet hij nog, is
  /// hij klaar. Null bij een pc van vóór deze versie — en dan zegt het toestel "werk je pc bij".
  final Map<String, dynamic>? luidheid;

  /// Van elk nummer een merk van alles wat de pc erover zei ([inhoudMerk]), op dezelfde plek als in [tracks]. Is het
  /// gelijk aan dat van de vorige catalogus, dan veranderde er niets aan dat nummer, en houdt het toestel wat het had
  /// (`LibraryStore._adoptCatalog`). Null: niet uitgerekend.
  final List<int>? nummerMerken;

  /// De gekozen foto's van wie geen eigen plaat heeft en dus niet in [artists] staat, per `artistKey`
  /// (`LibraryStore.artistArtBuiten`).
  final Map<String, Map<String, String>> gastKunst;

  const CatalogDto({
    this.artists = const [],
    this.albums = const [],
    this.tracks = const [],
    this.generatedAt = 0,
    this.luidheid,
    this.nummerMerken,
    this.gastKunst = const {},
  });

  /// [metMerken]: ook [nummerMerken]. Dat loopt over de hele tekst, dus alleen buiten de tekendraad.
  factory CatalogDto.fromJson(Map<String, dynamic> j, {bool metMerken = false}) => CatalogDto(
        artists: _list(j['artists'], ArtistDto.fromJson),
        albums: _list(j['albums'], AlbumDto.fromJson),
        tracks: _list(j['tracks'], TrackDto.fromJson),
        generatedAt: _int(j['generatedAt']),
        luidheid: j['luidheid'] is Map ? Map<String, dynamic>.from(j['luidheid'] as Map) : null,
        nummerMerken: metMerken ? _list(j['tracks'], inhoudMerk) : null,
        gastKunst: {
          for (final e in (j['gastKunst'] as Map? ?? const {}).entries)
            if (e.value case final Map vak)
              '${e.key}': {
                for (final f in vak.entries)
                  if (f.value is String) '${f.key}': f.value as String,
              },
        },
      );

  Map<String, dynamic> toJson() => {
        'artists': [for (final a in artists) a.toJson()],
        'albums': [for (final a in albums) a.toJson()],
        'tracks': [for (final t in tracks) t.toJson()],
        'generatedAt': generatedAt,
        if (luidheid != null) 'luidheid': luidheid,
        if (gastKunst.isNotEmpty) 'gastKunst': gastKunst,
      };
}

/// Een merk (64 bits, FNV-1a) van een stuk JSON: dezelfde inhoud geeft hetzelfde merk, op elk toestel en na elke start.
/// [Object.hash] kan dat niet: die begint per proces anders.
int inhoudMerk(Object? v) => _merk(v, 0xcbf29ce484222325);

int _merk(Object? v, int h) {
  const p = 0x100000001b3;
  switch (v) {
    case null:
      return (h ^ 1) * p;
    case bool():
      return (h ^ (v ? 2 : 3)) * p;
    case Map():
      h = (((h ^ 4) * p) ^ v.length) * p;
      v.forEach((k, w) => h = _merk(w, _merk(k, h)));
      return h;
    case List():
      h = (((h ^ 5) * p) ^ v.length) * p;
      for (final w in v) {
        h = _merk(w, h);
      }
      return h;
    case String():
      h = (((h ^ 6) * p) ^ v.length) * p;
      for (var i = 0; i < v.length; i++) {
        h = (h ^ v.codeUnitAt(i)) * p;
      }
      return h;
    case int():
      return (((((h ^ 7) * p) ^ (v & 0xffffffff)) * p) ^ (v >>> 32)) * p;
    default:
      return _merk('$v', (h ^ 8) * p);
  }
}

/// Decode a JSON array, skipping anything that isn't an object. A single malformed entry must not
/// cost the whole library — on a client that means an empty screen, with no way to tell why.
List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) from) {
  if (v is! List) return const [];
  return [
    for (final e in v)
      if (e is Map<String, dynamic>) from(e),
  ];
}

class SearchResultDto {
  final List<ArtistDto> artists;
  final List<AlbumDto> albums;
  final List<TrackDto> tracks;

  const SearchResultDto({
    this.artists = const [],
    this.albums = const [],
    this.tracks = const [],
  });

  Map<String, dynamic> toJson() => {
        'artists': [for (final a in artists) a.toJson()],
        'albums': [for (final a in albums) a.toJson()],
        'tracks': [for (final t in tracks) t.toJson()],
      };
}

/// MIME type per extension. Handed to the speaker in the UPnP metadata and set on `/stream`,
/// where it matters more than it looks: AVFoundation on the Apple clients refuses an asset whose
/// type it cannot work out, and a UPnP renderer refuses a `protocolInfo` it doesn't recognise.
const Map<String, String> audioMimeTypes = {
  'flac': 'audio/flac',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'alac': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'opus': 'audio/opus',
  'wma': 'audio/x-ms-wma',
};

String mimeForExt(String ext) => audioMimeTypes[ext.toLowerCase()] ?? 'application/octet-stream';
