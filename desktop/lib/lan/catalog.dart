import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import '../audioformaten.dart' show alsFlacVersturen;
import '../beeldvorm.dart';
import '../library.dart';
import '../echtheid_oordelen.dart';
import '../enrichment.dart';
import '../haperlog.dart';
import '../luidheid_winkel.dart' show gepubliceerdeLuidheid, gepubliceerdeStatus, luidheidUitgave;
import '../models.dart';
import '../organize.dart';
import '../vaste_keuze.dart';
import '../twijfel.dart' show twijfelUitgave, twijfelVoor;
import '../kopiesoort.dart' show Kopiesoort, KopiesoortTekst, echteSoort, soortUitgave, soortVoor;
import '../soortjacht.dart' show gezochtVoor, soortvraagUitgave;
import '../versies.dart' show versieMap, versies;
import 'dtos.dart';
import 'ids.dart';

/// One rendering of the library as the other devices see it, plus the lookups a request needs.
class CatalogSnapshot {
  final CatalogDto catalog;
  final Map<String, Track> trackById;
  final Map<String, Album> albumById;
  final Map<String, String> artistNameById;

  /// De ETag, zodat herhaald synchroniseren niets kost: een toestel dat deze versie al heeft stuurt
  /// `If-None-Match` en krijgt een 304 in plaats van megabytes JSON.
  ///
  /// Komt uit de vingerafdruk en NIET uit [json] — daarom is hij er zonder dat er iets gecodeerd is.
  final String etag;

  /// Een vingerafdruk van alleen wat de eigenaar zelf AANWEES: een hoes, een cd of achterkant, een artiestfoto.
  ///
  /// **Waarom (Saber, 27-11-2026).** Een tv die niemand bedient haalt een veranderde catalogus hoogstens om de tien
  /// minuten ([LibraryStore.onbediend], tegen het haperen tijdens een radio). Een cd die je op de Mac aanwees voor het
  /// nummer dat op de Shield speelde, kwam daar zo pas na het nummer aan: *"op de mac veranderde die maar niet op de
  /// shield terwijl die daar speelde?"*. Verandert dit merk, dan haalt ook een onbediende tv de catalogus meteen.
  final String keuzeMerk;

  CatalogSnapshot({
    required this.catalog,
    required this.trackById,
    required this.albumById,
    required this.artistNameById,
    required this.etag,
    this.keuzeMerk = '',
  });

  /// De catalogus als verstuurbare bytes — pas berekend als iemand hem werkelijk opvraagt.
  ///
  /// **Waarom lui, en waarom dat veel uitmaakt.** Dit was een gewoon veld, gevuld in `_build()`. Dat
  /// betekende: elke keer dat de momentopname herbouwd werd, ging de HELE bibliotheek naar JSON —
  /// `catalog.toJson()` bouwt daarvoor eerst nog een tweede volledige boom van elk nummer, en dan
  /// gaan `jsonEncode` en `utf8.encode` daaroverheen. Megabytes, op de tekendraad van de pc.
  ///
  /// En herbouwen gebeurt vaker dan je denkt. De momentopname wordt vuil verklaard bij ELKE melding
  /// van de bibliotheek — honderden keren tijdens het verrijken van hoezen — en herbouwd bij het
  /// eerstvolgende verzoek. Dat verzoek is lang niet altijd `/api/catalog`: ook `/art/` en
  /// `/stream/` vragen de momentopname op, want die hebben de opzoektabellen nodig.
  ///
  /// Eén hoesje dat je iPad opvraagt kon dus een volledige JSON-codering van de hele bibliotheek op
  /// de pc uitlokken. Die twee wegen hebben aan `trackById` en `albumById` genoeg; nu betalen ze ook
  /// alleen daarvoor.
  late final List<int> json = traagMeten('catalogus json', () => utf8.encode(jsonEncode(catalog.toJson())));

  /// Dezelfde catalogus, ingepakt — één keer berekend per versie.
  ///
  /// **Waarom dit er niet was.** De server zet `autoCompress = false` met de reden "audio and covers
  /// are already compressed". Dat klopt voor audio en hoezen, maar het zette het óók uit voor dit
  /// antwoord: het enige dat groot én goed samendrukbaar is. Deze catalogus is JSON van megabytes,
  /// en de cloudkopie in dit project meet zelf dat diezelfde tekst ongeveer vijfvoudig comprimeert.
  ///
  /// Vier toestellen die na elke wijziging opnieuw synchroniseren betaalden dat vijfvoudig te veel
  /// over wifi. Dat is de "hij bevriest even" op de iPad en de Shield.
  ///
  /// Lui en gecachet, want dit hangt aan de momentopname en niet aan het verzoek: een tweede toestel
  /// dat dezelfde versie ophaalt betaalt het inpakken geen tweede keer. En de ETag blijft die van de
  /// ONgecomprimeerde inhoud, zodat een 304 hetzelfde blijft betekenen.
  late final List<int> gzipJson = traagMeten('catalogus inpakken', () => gzip.encode(json));
}

/// Turns [LibraryStore] into the wire catalogue, and keeps it fresh.
///
/// Reading straight from the live store is the whole point: the covers you picked, the pressings
/// you pinned and the albums you merged live in those objects, so every device sees the library
/// you actually curated rather than a second scan's opinion of the same files.
///
/// Rebuilt lazily. The store notifies on every enriched cover — hundreds of times during startup —
/// and rebuilding eagerly would spend the whole startup hashing ids nobody asked for yet.
/// Het voorvoegsel van een klaargezette kopie als nummer: `kandidaat-<id van het twijfelgeval>` ([LanCatalog.extraTrack]).
const kKandidaatId = 'kandidaat-';

class LanCatalog {
  LanCatalog(this.library) {
    library.addListener(_markDirty);
    // Een nieuwe publicatie van gelijk volume verandert geen enkel nummer, maar wel de catalogus.
    luidheidUitgave.addListener(_markDirty);
    // Een twijfelgeval verandert geen enkel nummer, maar wel wat een toestel bij het nummer toont.
    twijfelUitgave.addListener(_markDirty);
    // Net zo: studio, cd of vinyl (kopiesoort.dart).
    soortUitgave.addListener(_markDirty);
    // En wat de pc nog zoekt (soortjacht.dart).
    soortvraagUitgave.addListener(_markDirty);
    // En de versies van een nummer, en welke je koos (versies.dart).
    versies.uitgave.addListener(_markDirty);
  }

  final LibraryStore library;

  CatalogSnapshot? _snapshot;
  bool _dirty = true;

  /// path → track id. Survives rebuilds, so a rebuild is map-shuffling rather than re-hashing
  /// tens of thousands of paths.
  final Map<String, String> _trackIdCache = {};

  /// Alleen wat [artwork] nodig heeft: plaat-id → plaat, en artiest-id → naam.
  ///
  /// **Waarom dit los van de momentopname staat.** [artwork] riep [snapshot] aan, en die bouwt bij
  /// de kleinste wijziging in de bibliotheek de HELE catalogus opnieuw: een `AlbumDto` per plaat —
  /// met `pinnedRelease`, `pinnedMbid`, `isMerged`, `stylesOf`, `albumArtRoles` en een hash over de
  /// hoesbytes — plus een `TrackDto` per nummer. Bij vierhonderd platen en duizend nummers is dat
  /// geen opzoeking meer maar werk.
  ///
  /// En `_dirty` gaat aan bij ELKE melding van de bibliotheek: een hoes die binnenkomt, een
  /// download die landt, een verrijking die klaar is. Een telefoon die zijn nu-speelt-scherm opent
  /// vraagt meerdere hoezen kort na elkaar, precies terwijl de pc bezig is — en dan betaalde elke
  /// hoes een volledige herbouw. Dat is wat "de covers laden heel traag in" van buiten is, en het
  /// houdt de pc zo bezig dat het volgende nummer ook later begint.
  ///
  /// Hier staan alleen de twee sleutels die een hoesverzoek beantwoordt, met dezelfde id-berekening
  /// als in [_build] — geen DTO's, geen hashes, geen nummers.
  Map<String, Album>? _platenPerId;
  Map<String, String>? _artiestenPerId;

  void _markDirty() {
    _dirty = true;
    _platenPerId = null;
    _artiestenPerId = null;
  }

  void _bouwHoesIndex() {
    final platen = <String, Album>{};
    final artiesten = <String, String>{};
    for (final album in library.albums) {
      // Dezelfde uitsluiting als [_build]: een plaat zonder nummers krijgt daar ook geen id.
      if (album.tracks.isEmpty) continue;
      final aKey = artistKey(album.artist);
      artiesten[artistIdFor(aKey)] = album.artist;
      platen[albumIdFor(aKey, normKey(album.title), album.edition, verzameling: album.verzameling)] = album;
    }
    _platenPerId = platen;
    _artiestenPerId = artiesten;
  }

  void dispose() {
    library.removeListener(_markDirty);
    luidheidUitgave.removeListener(_markDirty);
    twijfelUitgave.removeListener(_markDirty);
    soortUitgave.removeListener(_markDirty);
    soortvraagUitgave.removeListener(_markDirty);
    versies.uitgave.removeListener(_markDirty);
  }

  CatalogSnapshot snapshot() {
    final cached = _snapshot;
    if (!_dirty && cached != null) return cached;
    final built = traagMeten('catalogus bouwen', _build);
    _snapshot = built;
    _dirty = false;
    return built;
  }

  /// Een nummer dat niet in de bibliotheek staat maar wel te spelen is: een klaargezette kopie onder [kKandidaatId]
  /// (tussendoor beluisteren op een speaker, `CastManager.tussendoor`). Gezet door de server.
  Track? Function(String id)? extraTrack;

  /// Het nummer met dit id. Een dubbel nummer dat in een ander opging, is dat andere
  /// ([LibraryStore.samengevoegdNummer]; 29-12-2026).
  Track? track(String id) => trackNu(id) ?? _vanVersiemap(id) ?? library.samengevoegdNummer(id);

  /// [track] zonder de oude adressen ([_vanVersiemap]): voor wie iets weggooit. Een toestel dat een versie noemt die al
  /// weg is, bedoelt niet het nummer zelf.
  Track? trackNu(String id) => snapshot().trackById[id] ?? extraTrack?.call(id);

  /// Een id van toen het nummer nog in een versiemap stond ("Spirit (cd)"; `zetScheveAnkersRecht`): een toestel dat de rij
  /// al had, vraagt het zo. Alleen gerekend als niets anders het id kent, en één keer per catalogus.
  Track? _vanVersiemap(String id) {
    final snap = snapshot();
    if (!identical(snap, _versiemapVan)) {
      _versiemapVan = snap;
      _versiemapIds = {
        for (final t in library.tracks)
          if (t.path.lastIndexOf(RegExp(r'[\\/]')) case final i when i > 0)
            for (final soort in Kopiesoort.values)
              trackIdFor('${versieMap(t.path.substring(0, i), soort)}${t.path.substring(i)}', library.rootPath): t,
      };
    }
    return _versiemapIds[id];
  }

  CatalogSnapshot? _versiemapVan;
  Map<String, Track> _versiemapIds = const {};

  /// Het id waaronder [pad] gespeeld wordt (ook een versie, versies.dart), zoals [_build] het rekent.
  String idVoorPad(String pad) => _trackIdCache.putIfAbsent(pad, () => trackIdFor(pad, library.rootPath));

  Album? album(String id) => snapshot().albumById[id];

  /// Cover bytes for an artwork ref — an album id, or `artist-<id>` for an artist portrait.
  Uint8List? artwork(String ref) {
    // Nadrukkelijk NIET via [snapshot]. Zie [_bouwHoesIndex]: dat is een herbouw van de hele
    // catalogus voor een vraag die maar twee sleutels nodig heeft.
    if (_platenPerId == null) _bouwHoesIndex();
    if (ref.startsWith('artist-')) {
      final name = _artiestenPerId![ref.substring('artist-'.length)];
      return name == null ? null : library.artistImages[name];
    }
    return _platenPerId![ref]?.cover;
  }

  SearchResultDto search(String query, {int limit = 50}) {
    final q = searchKey(query);
    if (q.isEmpty) return const SearchResultDto();
    final snap = snapshot();
    bool hit(String s) => searchKey(s).contains(q);
    return SearchResultDto(
      artists: snap.catalog.artists.where((a) => hit(a.name)).take(limit).toList(),
      albums: snap.catalog.albums
          .where((a) => hit(a.title) || hit(a.artistName))
          .take(limit)
          .toList(),
      tracks: snap.catalog.tracks
          .where((t) => hit(t.title) || hit(t.artistName) || hit(t.albumTitle))
          .take(limit)
          .toList(),
    );
  }

  /// De versies van [t] voor [TrackDto.versies] (versies.dart). Elke versie wordt speelbaar onder een eigen id
  /// ([trackById]) — zo speelt een toestel of een speaker hem als elk ander nummer, via `/stream/`.
  Map<String, dynamic>? _versiesVan(Track t, String root, Map<String, Track> trackById) {
    final lijst = library.versiesVan(t);
    if (lijst.isEmpty) return null;
    String? kies;
    final uit = <Map<String, dynamic>>[];
    for (final v in lijst) {
      if (v.anker || v.soort == null) continue;
      final vt = v.track;
      final id = _trackIdCache.putIfAbsent(vt.path, () => trackIdFor(vt.path, root));
      trackById[id] = vt;
      if (v.standaard) kies = id;
      final luid = gepubliceerdeLuidheid(vt);
      uit.add({
        'id': id,
        'stroom': '/stream/$id.${vt.ext}',
        'ext': vt.ext,
        's': v.soort!.naam,
        if (v.persing.isNotEmpty) 'p': v.persing,
        if (vt.bitsPerSample > 0) 'bits': vt.bitsPerSample,
        if (vt.sampleRate > 0) 'hz': vt.sampleRate,
        'grootte': vt.sizeBytes,
        'duur': vt.duration?.inMilliseconds ?? 0,
        't': vt.addedMs,
        if (v.verschuivingMs != null) 'v': v.verschuivingMs,
        if (v.snelheid != 1.0) 'x': v.snelheid,
        if (v.sindsMs > 0) 'sinds': v.sindsMs,
        if (luid != null) 'luid': luid,
        // Haar eigen meting: een nummerregel op een toestel toont die van de versie die speelt, niet die van het nummer.
        if (gemeten(vt.path) case final o?) 'echt': o.toJson(),
      });
    }
    if (uit.isEmpty) return null;
    final anker = lijst.firstWhere((v) => v.anker);
    return {
      if (anker.soort != null) 's': anker.soort!.naam,
      if (anker.persing.isNotEmpty) 'p': anker.persing,
      if (kies != null) 'kies': kies,
      'lijst': uit,
    };
  }

  CatalogSnapshot _build() {
    final root = library.rootPath;
    final artists = <String, ArtistDto>{};
    final artistNameById = <String, String>{};
    final albums = <AlbumDto>[];
    final albumById = <String, Album>{};
    final tracks = <TrackDto>[];
    final trackById = <String, Track>{};
    final albumCounts = <String, int>{};

    for (final album in library.albums) {
      if (album.tracks.isEmpty) continue;

      final aKey = artistKey(album.artist);
      final aId = artistIdFor(aKey);
      artists.putIfAbsent(
        aId,
        () => ArtistDto(
          id: aId,
          name: album.artist,
          artworkRef: library.artistImages.containsKey(album.artist) ? 'artist-$aId' : null,
        ),
      );
      artistNameById[aId] = album.artist;
      albumCounts.update(aId, (n) => n + 1, ifAbsent: () => 1);

      final albId = albumIdFor(aKey, normKey(album.title), album.edition, verzameling: album.verzameling);
      albumById[albId] = album;
      albums.add(AlbumDto(
        id: albId,
        artistId: aId,
        artistName: album.artist,
        title: album.title,
        year: album.year,
        // Always offered: a cover the app has not fetched yet simply 404s, and the client falls
        // back to its placeholder. Withholding the ref would make it fall back forever.
        artworkRef: albId,
        trackCount: album.tracks.length,
        edition: album.edition,
        isSingle: album.isSingle,
        addedMs: album.addedMs,
        discogsRelease: library.pinnedRelease(album),
        mbid: library.pinnedMbid(album),
        merged: library.isMerged(album),
        gesplitst: library.isGesplitst(album),
        styles: library.stylesOf(album),
        // Alleen een BEWUSTE keuze krijgt een merkteken: een hoes die de eigenaar zelf gecorrigeerd
        // heeft, of die bij een geïdentificeerde persing hoort. De automatisch verrijkte hoes
        // (`enriched`) niet — zie de uitleg bij [AlbumDto.artTag] en bij de vingerafdruk hieronder.
        artTag: CoverEnricher.hoesMerk(album.correctedCover ?? album.resolvedCover),
        // De scans die de eigenaar zelf heeft aangewezen. Stonden alleen op het toestel waar ze
        // gemaakt waren; zie [AlbumDto.artRoles].
        artRoles: library.albumArtRoles(album.artist, album.title, plaat: album.plaat),
        plaat: album.plaat,
      ));

      // Wat er per plaat handmatig is aangewezen. Eén keer per album opgevraagd en niet per nummer:
      // dit draait over de hele bibliotheek bij elke verandering.
      final rijen = library.rijToewijzingen(album.tracks);
      for (final t in album.tracks) {
        final tId = _trackIdCache.putIfAbsent(t.path, () => trackIdFor(t.path, root));
        trackById[tId] = t;
        final ext = t.ext;
        tracks.add(TrackDto(
          id: tId,
          albumId: albId,
          artistId: aId,
          title: t.title,
          artistName: t.artist,
          albumTitle: album.title,
          trackNo: t.trackNo,
          trackTotal: t.trackTotal,
          durationMs: t.duration?.inMilliseconds ?? 0,
          bitrate: t.bitrateKbps,
          sampleRate: t.sampleRate > 0 ? t.sampleRate : null,
          bitsPerSample: t.bitsPerSample > 0 ? t.bitsPerSample : null,
          lossless: t.isFlac || ext == 'wav' || ext == 'alac',
          sizeBytes: t.sizeBytes,
          year: t.year,
          genre: t.genre,
          mime: mimeForExt(alsFlacVersturen(ext) ? 'flac' : ext),
          // The real extension is on the path on purpose: AVFoundation on the Apple clients works
          // out the format from it, and refuses an asset it cannot type.
          //
          // Behalve bij een formaat dat niet elke speler leest (AIFF, WAV, WavPack, APE …, [alsFlacVersturen]): dat
          // adres staat op `.flac`, en dan stuurt de pc ook FLAC (`_streamBestand`). De Shield sloeg "Sign Of The Times"
          // (AIFF) over met "Error decoding audio" (27-11-2026). [TrackDto.ext] blijft wat het bestand is.
          streamPath: '/stream/$tId.${alsFlacVersturen(ext) ? 'flac' : ext}',
          artworkRef: albId,
          ext: ext,
          // Waar hij op de pc staat, zodat een gsm zijn kopie op dezelfde plek legt (zie [TrackDto.rel]).
          rel: relPathOf(t.path, root),
          verzameling: t.verzameling,
          addedMs: t.addedMs,
          // De meting gaat mee de lijn over. Alleen hier is `t.path` nog een echt bestandspad; op
          // een iPad heet ditzelfde nummer straks een stream-URL, en dan valt er niets meer te
          // meten of op te zoeken.
          echt: gemeten(t.path)?.toJson(),
          // Zie [TrackDto.rij]: zonder dit ziet een telefoon nooit terug wat ze zelf heeft
          // aangewezen, want daar staat de keuze niet — hij staat hier.
          rij: rijen[t.path],
          // Een twijfelkopie die op jouw keuze wacht (twijfel.dart). Telt mee in de vingerafdruk hieronder.
          twijfel: switch (twijfelVoor(t.path)) {
            final i? => {
                'id': i.id,
                'bron': i.bron,
                'score': i.score,
                'kwaliteit': i.kwaliteit,
                'ext': i.ext,
                if (i.soort != null) 'soort': i.soort,
                if (i.luid != null) 'luid': i.luid,
              },
            null => null,
          },
          // Gelijk volume: wat de pc GEPUBLICEERD heeft, niet de levende meting — anders zou elke
          // herbouw tijdens de veegronde een nieuwe ETag geven, en haalt elk toestel elke 15 s de
          // hele catalogus opnieuw. Zie luidheid_winkel.dart.
          luid: gepubliceerdeLuidheid(t),
          vast: isVasteKeuze(t.path),
          // Studio, cd of vinyl, en of je die zelf koos (kopiesoort.dart). Telt mee in de vingerafdruk hieronder.
          // Zoals de meter hem laat staan: een opgeschaalde of uit een mp3 omgezette "studio" heet geen studio (28-10-2026).
          soort: echteSoort(soortVoor(t.path)?.soort, gemeten(t.path))?.naam,
          soortGekozen: soortVoor(t.path)?.gekozen ?? false,
          zoekt: gezochtVoor(t.path)?.naam,
          versies: _versiesVan(t, root, trackById),
        ));
      }
    }

    // Drop tracks that are hidden or otherwise not on an album — they'd be unreachable anyway.
    final artistList = [
      for (final a in artists.values)
        ArtistDto(
          id: a.id,
          name: a.name,
          artworkRef: a.artworkRef,
          albumCount: albumCounts[a.id] ?? 0,
          // [kArtSoorten] en geen lijst ter plekke. Die stond hier letterlijk, en dat is precies de
          // vorm waarin een soort stil verdwijnt: je voegt er een toe waar hij gekozen wordt en
          // vergeet hem hier. Het toestel maakt de keuze dan wél, stuurt hem naar de pc, die
          // bewaart hem netjes — en bij de volgende catalogusduw is hij weg, want een cliënt leest
          // uit deze map. Dagen later, op een ander apparaat, zonder melding.
          artChoice: {
            for (final kind in kArtSoorten)
              if (library.chosenArtistArt(a.name, kind) case final url?) kind: url,
          },
          tags: library.tagsOf(a.name),
        )
    ]..sort((x, y) => x.name.toLowerCase().compareTo(y.name.toLowerCase()));

    final luidheid = gepubliceerdeStatus;
    final gastKunst = library.artistArtBuiten({for (final a in artistList) artistKey(a.name)});
    final catalog = CatalogDto(
      artists: artistList,
      albums: albums,
      tracks: tracks,
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      luidheid: luidheid?.toJson(),
      gastKunst: gastKunst,
    );

    // Fingerprint the CONTENT, not the moment: `generatedAt` moves on every rebuild, and if that
    // were part of the ETag then enriching one cover — which changes not a byte of this JSON —
    // would push the whole catalogue down to every device again.
    //
    // Folded from a few fields rather than from the encoded body, because the body runs to
    // megabytes and encoding it twice to get a hash would be the most expensive thing here.
    final fingerprint = _Fnv();
    // Alleen de keuzes ([CatalogSnapshot.keuzeMerk]): dezelfde velden als hieronder, zonder wat vanzelf verandert.
    final keuzes = _Fnv();
    for (final a in artistList) {
      fingerprint
        ..add(a.id)
        ..add(a.name)
        ..add('${a.albumCount}')
        // En de tags: anders krijgt een toestel een 304 en hoort het ze nooit.
        ..add(a.tags.join(','));
    }
    // De gekozen artiestfoto's tellen NIET mee in deze twee: die hebben hun eigen deel achteraan ([LibraryStore.fotoMerk]), dat
    // een toestel na een melding over de lijn zelf bijwerkt. Anders haalde elk toestel na elke foto 3,6 MB op.
    final foto = library.fotoMerk;
    for (final a in albums) {
      // Alleen wie er een HEEFT: een nieuwe plaat zonder keuze laat het merk staan (anders haalde een onbediende tv bij elk
      // geland nummer weer de hele catalogus, en dat was het haperen van 21-11-2026).
      if ((a.artTag ?? '').isNotEmpty || a.artRoles.isNotEmpty) {
        keuzes.add('${a.id}:${a.artTag ?? ''}:${a.artRoles.entries.map((e) => '${e.key}=${e.value}').join(',')}');
      }
      fingerprint
        ..add(a.id)
        ..add(a.title)
        ..add('${a.trackCount}')
        ..add(a.edition ?? '')
        // Pinning a pressing changes not a single track, so without this the ETag would not move
        // and no device would ever hear about it.
        ..add('${a.discogsRelease ?? ''}')
        ..add(a.mbid ?? '')
        // Merging, and what a record sounds like, change no track either.
        ..add(a.merged ? 'm' : '')
        ..add(a.gesplitst ? 'j' : '')
        ..add(a.styles.join(','))
        // En de hoes die de eigenaar zelf koos. De waarschuwing hierboven blijft staan — daarom
        // draagt dit veld ALLEEN een bewuste keuze en niet de automatische verrijking. Zonder deze
        // regel beweegt de vingerafdruk niet, krijgt een toestel een 304, en hoort het nooit dat de
        // hoes veranderd is: precies de bug die op 13-08-2026 gemeten werd.
        ..add(a.artTag ?? '')
        // En de scans die de eigenaar aanwees. Zelfde reden als hierboven: een aangewezen cd
        // verandert geen enkel nummer, dus zonder deze regel beweegt de vingerafdruk niet, krijgt
        // elk toestel een 304, en blijft die keuze op één toestel hangen.
        ..add(a.artRoles.entries.map((e) => '${e.key}=${e.value}').join(','));
      // De plaat van een gedeelde naam: alleen als hij er is, zodat de vingerafdruk van elke andere plaat blijft wat hij was.
      if (a.plaat != null) fingerprint.add('P${a.plaat}');
    }
    for (final t in tracks) {
      fingerprint
        ..add(t.id)
        ..add(t.title)
        ..add('${t.trackNo}')
        ..add('${t.sizeBytes}')
        // En op welke rij je dit nummer zelf hebt gelegd. Precies dezelfde reden als bij de hoes en
        // de scans hierboven, en hier gemeten in plaats van beredeneerd: zonder deze regel bleef de
        // ETag gelijk na een toewijzing, kreeg elk toestel een 304, en zag je je eigen keuze nooit
        // terug. Een toewijzing verandert geen enkele titel en geen enkel nummer — dat is nu juist
        // de hele bedoeling ervan.
        ..add(t.rij ?? '');
      if (t.twijfel != null) fingerprint.add('T${t.twijfel!['id']}');
      if (t.soort != null) fingerprint.add('S${t.soort}${t.soortGekozen ? '!' : ''}');
      if (t.zoekt != null) fingerprint.add('Z${t.zoekt}');
      // De verzameling (verzameling.dart): alleen als hij er is, zodat elke andere catalogus blijft wat hij was.
      if (t.verzameling != null) fingerprint.add('C${t.verzameling}');
      // De versies en de keuze ertussen: geen enkel nummer verandert, dus zonder dit hoort geen toestel ervan.
      if (t.versies != null) fingerprint.add('V${jsonEncode(t.versies)}');
      // De luidheid alleen als hij er is: een bibliotheek zonder metingen (of een pc zonder winkel,
      // zoals in de toetsen) houdt dan exact dezelfde ETag als vóór deze functie.
      if (t.luid != null) fingerprint.add('L${jsonEncode(t.luid)}');
    }
    if (luidheid != null) fingerprint.add('luidheid:${luidheid.vingerafdruk}');

    return CatalogSnapshot(
      catalog: catalog,
      trackById: trackById,
      albumById: albumById,
      artistNameById: artistNameById,
      etag: '"${tracks.length}-${fingerprint.value}-$foto"',
      keuzeMerk: '${keuzes.value}-$foto',
    );
  }
}

/// FNV-1a, fed piece by piece. Only has to notice that something changed, so a cryptographic
/// hash would be the wrong tool — this runs over the whole library on every rebuild.
class _Fnv {
  int _h = 0xcbf29ce484222325;

  void add(String s) {
    for (final c in s.codeUnits) {
      _h ^= c & 0xFF;
      _h = (_h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    _h ^= 0x1F; // separator, so "ab"+"c" and "a"+"bc" don't collide
    _h = (_h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }

  /// As unsigned hex. Dart's ints are signed, so printing the accumulator directly yields a
  /// leading '-' — legal inside a quoted ETag, but it reads like a bug every time you see it.
  String get value {
    final high = (_h >> 32) & 0xFFFFFFFF;
    final low = _h & 0xFFFFFFFF;
    return high.toRadixString(16).padLeft(8, '0') + low.toRadixString(16).padLeft(8, '0');
  }
}
