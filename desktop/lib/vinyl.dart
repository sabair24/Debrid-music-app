// Een vinyl-rip herkennen aan zijn pad.
//
// Saber, 24-10-2026: vinyl-rips zijn een andere bron dan de cd of de digitale uitgave — vaak 24/96 of 24/192, maar
// met naaldgeluid en een andere lengte ("Mademoiselle chante le blues": 235 s tegen 228 s). In de zoeklijst staat er een
// label "vinyl" bij. Zoeken met "vinyl" erbij vond er veel: Daft Punk — Digital Love 165 hi-res kopieën die de gewone
// zoekopdracht niet had.
//
// Eerst "alleen als ik kies" (24-10-2026). Sinds 25-10-2026 mag de app er ook vanzelf een nemen (Saber: "ik mis wel heel
// veel goede kwaliteit liedjes door vinyl en lp weg te laten oor, laat ze toch maar door"), maar altijd na de
// digitale kopieën ([vinylAchteraan]), en door dezelfde keuring.

// PBTHAL en "LP 24-96" (Saber, 24-10-2026): de Africa die vanzelf binnenkwam, kwam uit "PBTHAL rips [NOT REENCODED]\Toto\
// Toto - IV (TML)", een vinylrip zonder een van de drie tekens. PBTHAL maakt alleen vinylrips; zijn mappen heten
// "(PBTHAL LP 24-96)" of "[Flac 24-96 LP]". GEMETEN op 24.264 zoekresultaten: 62 mappen nieuw herkend, allemaal vinyl;
// van de 3007 bestanden met "(LP Version)" (de albumversie, geen rip) kwam er geen enkele door deze tekens bij.
final _vinyl = RegExp(
    r'vinyl|needle[\s_.-]*drop|\blp[\s_.-]*rip|pbthal'
    r'|\blp[\s_.\-\[\]()]*(24|16)[\s_./-]*(44|48|88|96|176|192)\b|\b(24|16)[\s_./-]*(44|48|88|96|176|192)[\s_.\-\[\]()]*lp\b'
    // Een kaal "[LP]" of "(2LP)" als merkje achter de albumnaam (26-10-2026, bij de versies): een vinylrip. "(LP Version)"
    // niet — daar staat iets achter "LP".
    r'|[\[(][2-4]?\s*lp[\])]'
    // De trackerschrijfwijze "[LP TR24]" (13-11-2026): LP en TR24 ("tracks, 24 bit") samen tussen haakjes. Gwen Stefani —
    // What You Waiting For? kwam uit "Love.Angel.Music.Baby. [LP TR24]" en heette studio, terwijl Hollaback Girl uit
    // dezelfde rip (zelfde recorder in de tags) groefruis had. "[TR24][OF]" (officieel, digitaal) telt niet: geen LP.
    r'|[\[(][2-4]?\s*lp[\s_.-]+tr\s*(16|24|32)\b|[\[(]\s*tr\s*(16|24|32)[\s_.-]+[2-4]?\s*lp[\])]',
    caseSensitive: false);

/// Noemt [pad] (map of bestandsnaam) een vinyl-rip? "1988 - Mademoiselle chante (vinyl rip)", "[Japan Vinyl LP 24-96
/// kHz]", "needle drop", "LP rip", PBTHAL, "LP 24-96". Een gewone "LP" in een albumnaam telt niet, "(LP Version)" evenmin.
bool isVinylRip(String pad) => _vinyl.hasMatch(pad);

/// Wat een ripper in de tags achterlaat bij een vinylrip: "MEDIA=Vinyl (LP,Album)" (Patricia Kaas), het element waarmee hij
/// draaide ("COMMENT=AT150ANV" — een Audio-Technica, Toto IV van PBTHAL), een draaitafel, of gewoon "vinyl". Gezien op
/// 26-10-2026 bij de versies: na het opbergen staat de bron nergens meer, maar die velden blijven.
final _vinylInTags = RegExp(
    r'vinyl|needle[\s_.-]*drop|\blp[\s_.-]*rip|pbthal|turntable|draaitafel|platenspeler|\bphono\b|cartridge'
    r'|\bortofon\b|\bshure\s*(v|m)\d|\bgrado\b|\bnagaoka\b|\bsumiko\b|\bgoldring\b|\bclearaudio\b|\bdl-?103\b'
    r'|audio[\s-]*technica|\bat-?(vm|oc|art)\d+|\bat-?\d{2,3}[a-z]*\b|\btechnics\s*sl-?\d|\bthorens\b|\brega\s*(p|planar)\d',
    caseSensitive: false);

/// De velden waar zo'n spoor in staat — niet de titel of het album (daar kan "Vinyl" gewoon een naam zijn).
const _vinylVelden = [
  'media', 'source', 'sourcemedia', 'comment', 'description', 'encodedby', 'encoded by', 'originator', 'codinghistory', //
  'ripper', 'lineage', 'notes', 'ripping tool', 'encoder settings',
];

/// Zeggen de tags van een bestand ([velden], kleine sleutels — `readFlacRawFields`) dat het een vinylrip is?
bool vinylUitTags(Map<String, String> velden) {
  for (final k in _vinylVelden) {
    final v = velden[k];
    if (v != null && _vinylInTags.hasMatch(v)) return true;
  }
  return false;
}

/// Zeggen de tags van een bestand ([velden], kleine sleutels) dat het van TIDAL gedownload is? Dan is het nooit een
/// vinylrip, wat zijn map of MEDIA ook beweren (Saber, 01-12-2026: *"B, c en d"*).
///
/// Janet Jackson — "What Have You Done for Me Lately" stond als vinyl LP 24/96 in de bibliotheek: Picard had hem op de
/// 12"-plaat van 1986 getagd (`MEDIA=12" Vinyl`), maar het blok `TIDAL_DATA` van de downloader en `TIDAL_TRACK_ID`
/// stonden er nog in, en tegen de studio liep hij op 0 ppm. De sporen: dat blok, een TIDAL-tracknummer, of de link
/// naar het nummer bij TIDAL (zo schrijft tidaler het, ook voor de app zelf).
///
/// Niet Amazon of Deezer: bij Lionel Richie — "Stuck On You" stond `AMAZON.COM` als link van de tagger SongKong in een
/// echte plaat (`COMMENT=LP rip PCM 24/96`), en Deezer-nummers zaten bij vijf 24/192-kopieën — Deezer levert geen 24/192,
/// dus dat waren taggers.
bool tidalDownloadUitTags(Map<String, String> velden) =>
    velden.containsKey('tidal_data') ||
    (velden['tidal_track_id']?.trim().isNotEmpty ?? false) ||
    RegExp(r'tidal\.com/(?:browse/)?track/\d', caseSensitive: false).hasMatch(velden['url'] ?? '');

/// Zeggen de tags van een bestand ([velden], kleine sleutels) dat het uit een officiële hi-res winkel komt: TIDAL
/// ([tidalDownloadUitTags]), Qobuz of HDtracks? Dan is een 24-bitkopie tot 48 kHz een echte studio — de meter kan dat daar
/// niet bewijzen (`soortBewijs`, kopiesoort.dart).
///
/// Gemeten op Sabers studio's (04-12-2026): `QOBUZTRACKID`/`QOBUZALBUMID`, `QOBUZ URL`, een `URL` of `PAGE_URL` naar
/// qobuz.com, en `HDTRACKS=www.hdtracks.com`. Een albumtekst die Qobuz in COMMENT zette, telt niet: dat zegt niets over
/// waar het bestand vandaan kwam.
bool officieleBronUitTags(Map<String, String> velden) {
  if (tidalDownloadUitTags(velden)) return true;
  for (final MapEntry(:key, :value) in velden.entries) {
    final k = key.toLowerCase();
    if (k.startsWith('qobuz') || k == 'hdtracks') return true;
    if (k == 'comment' || k == 'description') continue;
    if (_winkelLink.hasMatch(value)) return true;
  }
  return false;
}

final RegExp _winkelLink = RegExp(r'(?:www\.|play\.)?qobuz\.com/|hdtracks\.com', caseSensitive: false);

/// Zeggen de tags van een bestand ([velden], kleine sleutels) dat het van YouTube gedownload is? Dan is het lossy — Opus
/// of AAC in een FLAC-jas —, nooit een plaat of een studio, wat zijn map, MEDIA of kop ook beweren (Saber, 03-12-2026:
/// *"YouTube = nep"*).
///
/// Dua Lipa — "Hotter Than Hell" stond als vinyl LP 24/48 naast de cd: Picard had hem op de plaat getagd (`MEDIA=Vinyl`),
/// maar yt-dlp had `PURL` op de watch-link gezet en `SYNOPSIS` op "Provided to YouTube by Universal Music Group …
/// Auto-generated by YouTube". Tegen de cd liep hij op 0 ppm met een rest van -31 dB (een verliesvrije kopie: -98): de cd
/// door Opus. De meter noemde zijn muur op 20,25 kHz "vermoedelijk" (31 dB binnen 1 kHz, `klifDb` vraagt 33). Zo stonden
/// er 7 op 3845 FLAC's, allemaal met een afkap rond 20 kHz. Kygo — "It Ain't Me" droeg alleen `COMMENT` met de link van
/// music.youtube.com.
///
/// De sporen: een watch-link of youtu.be-link in de velden waar yt-dlp en een tagger ze zetten, of de vaste zin van
/// YouTube Music. Niet in de titel of het album — daar kan "YouTube" een naam zijn.
bool youtubeDownloadUitTags(Map<String, String> velden) {
  for (final k in _youtubeVelden) {
    final v = velden[k];
    if (v != null && _youtubeInTags.hasMatch(v)) return true;
  }
  return false;
}

const _youtubeVelden = ['purl', 'comment', 'url', 'website', 'description', 'synopsis', 'source', 'www'];

final _youtubeInTags = RegExp(
    r'youtube\.com/(?:watch|shorts/)|youtu\.be/|provided to youtube by|auto-generated by youtube',
    caseSensitive: false);

/// [kandidaten] met de vinyl-rips achteraan, verder in dezelfde volgorde ([padVan]: het pad van een kandidaat). Voor wat
/// de app zelf kiest (▶, de radio): een vinyl-rip alleen als er niets anders is — anders bleef ▶ stil terwijl er wel
/// een kopie van het nummer was.
List<T> vinylAchteraan<T>(List<T> kandidaten, String Function(T) padVan) => [
      ...kandidaten.where((k) => !isVinylRip(padVan(k))),
      ...kandidaten.where((k) => isVinylRip(padVan(k))),
    ];
