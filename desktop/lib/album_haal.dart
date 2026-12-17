/// Een hele plaat halen met één tik op ⬇ in de zoekbalk.
///
/// Saber koos op 17-12-2026 "Album halen, artiest openen": ⬇ bij een album haalt meteen alles wat je nog niet hebt, met
/// een knop Stop. Het werk zelf is dat van "download het album …" ([OpdrachtWerk]); hier staat alleen welke plaat loopt
/// en hoe ver ze is, zodat de knop in de lijst dat kan tonen.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'opdracht.dart';
import 'opdracht_werk.dart';

/// Hoe het met een ⬇ staat.
enum HaalStand {
  /// Nog niets gevraagd, of gestopt.
  halen,

  /// Onderweg.
  bezig,

  /// Staat in je bibliotheek.
  klaar,

  /// Niet gevonden; de app probeert het later zelf nog eens.
  later,
}

typedef HaalStaat = ({HaalStand stand, double? deel});

/// Wat de status van een download voor de knop betekent. "upgrading" is al klaar: het staat er, er komt nog een betere.
HaalStand haalStandVan(String? status) => switch (status) {
      'queued' || 'waiting' || 'downloading' || 'preparing' => HaalStand.bezig,
      'done' || 'upgrading' => HaalStand.klaar,
      'later' => HaalStand.later,
      _ => HaalStand.halen,
    };

/// Hoe ver een plaat is, over al haar nummers samen. [jobs]: per nummer zijn status en hoeveel er binnen is.
HaalStaat staatVanPlaat(List<({String? status, double deel})> jobs) {
  if (jobs.isEmpty) return (stand: HaalStand.bezig, deel: null);
  var som = 0.0;
  var open = 0, mis = 0;
  for (final j in jobs) {
    switch (haalStandVan(j.status)) {
      case HaalStand.klaar:
        som += 1;
      case HaalStand.bezig:
        open++;
        som += j.deel.clamp(0.0, 1.0);
      case HaalStand.halen when j.status == null:
        // Nog geen taak.
        open++;
      case HaalStand.halen || HaalStand.later:
        mis++;
        som += 1;
    }
  }
  if (open > 0) return (stand: HaalStand.bezig, deel: som / jobs.length);
  return (stand: mis > 0 ? HaalStand.later : HaalStand.klaar, deel: null);
}

class AlbumHalen extends ChangeNotifier {
  final _werk = <int, OpdrachtWerk>{};

  /// Hoe het met deze plaat staat. [jobVan]: de download met deze sleutel.
  HaalStaat staat(int albumId, ({String? status, double deel}) Function(String sleutel) jobVan) {
    final r = _werk[albumId]?.regels.first;
    return switch (r?.stand) {
      RegelStand.zoekt || RegelStand.veel => (stand: HaalStand.bezig, deel: null),
      RegelStand.loopt => staatVanPlaat([for (final s in r!.sleutels) jobVan(s)]),
      RegelStand.alInHuis => (stand: HaalStand.klaar, deel: null),
      _ => (stand: HaalStand.halen, deel: null),
    };
  }

  /// Alles van [h] wat je nog niet hebt. Geeft terug waar het op uitkwam.
  Future<RegelStand> haal(CatalogAlbumHit h, OpdrachtDiensten diensten) async {
    final id = h.album.id;
    _werk.remove(id)?.dispose();
    final werk = _werk[id] = OpdrachtWerk(
        diensten,
        Opdracht(OpdrachtActie.download,
            items: [OpdrachtItem(wat: OpdrachtWat.album, artiest: h.artist, titel: h.album.title)]))
      ..addListener(notifyListeners);
    final r = werk.regels.first;
    await werk.kiesPlaat(r, h);
    // Boven de 25 nummers vraagt "download het album …" het eerst; hier tikte je zelf op de plaat.
    if (r.stand == RegelStand.veel) unawaited(werk.haalPlaat(r));
    return r.stand;
  }

  void stop(int albumId) {
    final w = _werk[albumId];
    if (w != null) w.stop(w.regels.first);
  }
}
