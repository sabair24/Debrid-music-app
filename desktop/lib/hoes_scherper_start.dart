/// Zet [HoesScherper] op de pc aan het werk.
library;

import 'dart:async';

import 'artwork.dart' show hoesGelijkenisBuitenDeTekendraad;
import 'enrichment.dart' show CoverEnricher;
import 'hoes_scherper.dart';
import 'itunes.dart';
import 'library.dart';
import 'settings.dart';

/// Twintig minuten na het opstarten, elke zes uur, en twee minuten nadat er iets aan je bibliotheek veranderde. Blijft er iets over,
/// dan een kwartier later verder.
HoesScherper startHoesScherper(LibraryStore library, AppSettings settings, {required void Function(String) log}) {
  final enricher = CoverEnricher(settings), apple = ItunesZoeker();
  final werk = HoesScherper(
    albums: () => library.albums,
    zoek: apple.zoekAlbums,
    haal: enricher.downloadImage,
    gelijk: hoesGelijkenisBuitenDeTekendraad,
    neem: (a, b, bron) => library.neemScherpereHoes(a, b, bron, settings),
    zet: (a, b) => library.setAlbumCover(a, settings, b),
    map: () => library.configDir,
    mag: () => !library.scanning,
    log: log,
  );
  // Meteen: de veger die hoezen in de bestanden schrijft, moet weten welke alleen groter geworden zijn.
  unawaited(werk.lees());
  Timer? straks;
  var begonnen = false, aantal = 0;
  Future<void> ronde() async {
    begonnen = true;
    aantal = library.albums.length;
    straks?.cancel();
    final r = await werk.ronde();
    if (r.over > 0) straks = Timer(const Duration(minutes: 15), () => unawaited(ronde()));
  }

  Timer(const Duration(minutes: 20), () => unawaited(ronde()));
  Timer.periodic(const Duration(hours: 6), (_) => unawaited(ronde()));
  library.addListener(() {
    if (!begonnen || library.scanning || library.albums.length == aantal) return;
    aantal = library.albums.length;
    straks?.cancel();
    straks = Timer(const Duration(minutes: 2), () => unawaited(ronde()));
  });
  return werk;
}
