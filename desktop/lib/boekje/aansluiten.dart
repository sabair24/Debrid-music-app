/// De boekjes van deze app: welk album welke vraag is, en wie ze op de achtergrond klaarzet.
library;

import 'dart:async';
import 'dart:io';

import '../discogs.dart' show DiscogsService, persingUitHerkomst;
import '../ffmpeg.dart';
import '../library.dart';
import '../models.dart';
import '../musicbrainz.dart';
import '../paths.dart';
import '../settings.dart';
import '../zelfde_plaat.dart' show vanAnderePlaat;
import 'boekje.dart';
import 'bron.dart';
import 'dienst.dart';
import 'knippen.dart';
import 'maker.dart';
import 'pdf.dart';
import 'verscherpen.dart';

/// Een single heeft geen boekje, en een album zonder naam valt niet op te zoeken.
bool magBoekje(Album a) => !a.isSingle && a.tracks.isNotEmpty && a.title.trim().isNotEmpty;

BoekjeVraag boekjeVraag(LibraryStore library, Album a) {
  final mbid = library.pinnedMbid(a), release = library.pinnedRelease(a);
  final bewaard = library.facts.get(library.uidOf(a));
  final feiten = vanAnderePlaat(bewaard, a, pinnedMbid: mbid, pinned: release) ? null : bewaard;
  final herkomst = persingUitHerkomst(a.resolvedFrom);
  return BoekjeVraag(
    artiest: a.artist,
    album: a.title,
    plaat: a.plaat,
    nummers: a.tracks.length,
    // Een vastgezette Discogs-uitgave gaat voor op wat de app zelf vond.
    mbid: mbid ?? (release == null ? feiten?.mbid ?? herkomst.mbid : null),
    discogs: release ?? feiten?.discogsRelease ?? herkomst.release,
    vast: (mbid ?? '').isNotEmpty
        ? 'mb:$mbid'
        : release != null
            ? 'rel:$release'
            : '',
    hoes: a.cover,
  );
}

/// Waar je het eerst in bladert: platen waarvan je er veel nummers hebt, en daarbinnen wat er het laatst bij kwam.
List<Album> boekjesVolgorde(List<Album> albums) {
  final uit = [for (final a in albums) if (magBoekje(a)) (a: a, heel: a.tracks.length >= 5)];
  uit.sort((x, y) => x.heel != y.heel ? (x.heel ? -1 : 1) : y.a.addedMs.compareTo(x.a.addedMs));
  return [for (final x in uit) x.a];
}

/// Zet de dienst klaar. [owner]: dit is de pc, en die maakt ze. Een toestel vraagt ze aan de pc.
BoekjeDienst zetBoekjes({
  required LibraryStore library,
  required AppSettings settings,
  required bool owner,
  required bool Function() zuinig,
  required void Function(String) log,
}) {
  final ffmpeg = owner ? Ffmpeg().pad : null;
  final motor = ffmpeg == null ? null : motorPad(File(Platform.resolvedExecutable).parent);
  return BoekjeDienst.vast = BoekjeDienst(
    map: () => Directory('$appDir${Platform.pathSeparator}boekjes'),
    maker: BoekjeMaker(
      bron: ArchiefBron(MusicBrainzService(), () => DiscogsService(settings)),
      knip: ffmpeg == null ? knipHier : knipMetFfmpeg(ffmpeg),
      pdf: owner ? pdfLezer : null,
      // Zonder ffmpeg kost een origineel seconden rekenen per scan.
      origineel: ffmpeg != null,
      log: log,
    ),
    pc: owner ? null : () => library.remote,
    zuinig: zuinig,
    verscherp: motor == null ? null : verscherpMet(ffmpeg: ffmpeg!, motor: motorVan(motor)),
    scherpAan: () => settings.boekjeScherp,
    log: log,
  );
}

/// Op de pc: een kwartier na het opstarten, elke zes uur, en een minuut nadat er iets aan je bibliotheek veranderde. Bleef er
/// iets over, dan een kwartier later verder.
BoekjeVeeg veegBoekjes(LibraryStore library, BoekjeDienst dienst, {required void Function(String) log}) {
  final veeg = BoekjeVeeg(
    dienst: dienst,
    vragen: () => [for (final a in boekjesVolgorde(library.albums)) boekjeVraag(library, a)],
    mag: () => !library.scanning,
    weerNa: const Duration(minutes: 15),
    log: log,
  );
  var begonnen = false;
  Timer? straks;
  var aantal = 0;
  Timer(const Duration(minutes: 15), () {
    begonnen = true;
    aantal = library.albums.length;
    unawaited(veeg.ronde());
  });
  Timer.periodic(const Duration(hours: 6), (_) => unawaited(veeg.ronde()));
  library.addListener(() {
    if (!begonnen || library.scanning || library.albums.length == aantal) return;
    aantal = library.albums.length;
    straks?.cancel();
    straks = Timer(const Duration(minutes: 1), () => unawaited(veeg.ronde()));
  });
  return veeg;
}
