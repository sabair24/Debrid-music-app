/// Opgenomen antwoorden van Deezer en iTunes (16-12-2026) voor de toetsen over versies van een nummer.
library;

import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/nummer_versies.dart';
import 'package:debridmusic/recommend.dart';
import 'package:debridmusic/soulseek.dart';

class Opname {
  Opname(this.artiest, this.titel, this.deezer, this.itunes);
  final String artiest, titel;
  final List<({CatalogTrackHit hit, int rang})> deezer;
  final List<RecTrack> itunes;

  late final NummerVersies versies = voegVersiesSamen(deezer, itunes, artiest: artiest, titel: titel);
}

final List<Opname> opnames = [
  for (final x in jsonDecode(File('test/fixtures/nummer_versies.json').readAsStringSync()) as List)
    Opname('${x['a']}', '${x['t']}', [
      for (final r in x['d'] as List)
        (hit: CatalogTrackHit('${r[1]}', '${r[0]}', null, album: '${r[4]}', seconden: r[2] as int), rang: r[3] as int)
    ], [
      for (final r in x['i'] as List)
        RecTrack('${r[0]}', '${r[1]}', null, album: '${r[3]}', seconds: r[2] as int)
    ])
];

Opname opname(String titel) => opnames.firstWhere((o) => o.titel == titel);

/// Wat Soulseek op 17-12-2026 op "wes alane" gaf: pad, lengte, diepte — zonder de namen van wie ze deelt.
final List<SoulseekFile> slskAlane = [
  for (final (i, r) in (jsonDecode(File('test/fixtures/slsk_wes_alane.json').readAsStringSync()) as List).indexed)
    SoulseekFile.fromJson({
      'username': 'p$i',
      'filename': r[0],
      'size': 30000000,
      'speed': 1000000,
      'queueLength': 0,
      'freeSlots': true,
      'bitrate': null,
      if (r[1] != null) 'durationSec': r[1],
      if ((r[2] as int) > 0) 'bitDepth': r[2],
    })!
];
