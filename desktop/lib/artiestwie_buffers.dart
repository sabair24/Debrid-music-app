/// [ArtiestWijzer] in de app: wat hij van je bibliotheek weet, en opruimen wat er onder de naam van een naamgenoot stond.
library;

import 'dart:io';

import 'artiest_liedjes_dienst.dart';
import 'artiestwie.dart';
import 'cachesleutel.dart';
import 'discography_service.dart';
import 'enrichment.dart';
import 'library.dart';
import 'models.dart' show Track;
import 'musicbrainz.dart';
import 'nieuwe_releases.dart' show hoofdartiest;
import 'organize.dart' show artistKey;
import 'paths.dart';
import 'settings.dart';
import 'vinyl_bestaan.dart';
import 'wikipedia.dart';

/// Je nummers per artiest, voor [ArtiestWijzer.eigen]. Opnieuw opgebouwd als er nummers bij kwamen of weggingen, en hoogstens
/// één keer per seconde: tijdens het inlezen groeit de lijst voortdurend.
class EigenPerArtiest {
  EigenPerArtiest(this._nummers, {DateTime Function()? nu}) : _nu = nu ?? DateTime.now;
  final List<Track> Function() _nummers;
  final DateTime Function() _nu;
  Map<String, List<WieNummer>> _lijst = const {};
  (int, Track?, Track?)? _stand;
  DateTime? _om;

  List<WieNummer> van(String naam) {
    final l = _nummers();
    final stand = (l.length, l.firstOrNull, l.lastOrNull);
    final om = _om;
    if (stand != _stand && (om == null || _nu().difference(om).inMilliseconds.abs() >= 1000)) {
      final uit = <String, List<WieNummer>>{};
      final sleutel = <String, String>{}; // dezelfde schrijfwijze één keer
      for (final t in l) {
        final k = sleutel[t.artist] ??= artistKey(hoofdartiest(t.artist));
        if (k.isNotEmpty) (uit[k] ??= []).add((titel: t.title, album: t.album));
      }
      _lijst = uit;
      _stand = stand;
      _om = _nu();
    }
    return _lijst[artistKey(naam)] ?? const [];
  }
}

/// Zet die van de app klaar, vóór de eerste pagina. Op een toestel vraagt hij het eerst aan de pc.
Future<ArtiestWijzer> zetArtiestWijzer(
    {required LibraryStore library,
    required AppSettings settings,
    required bool owner,
    required void Function(String regel) log}) async {
  final eigen = EigenPerArtiest(() => library.tracks);
  final wijzer = ArtiestWijzer(
    EchteWieBronnen(MusicBrainzService()),
    eigen: eigen.van,
    bestand: appFile('artiestwie.json'),
    bewaardAnders: CoverEnricher(settings).bewaardBeeldIsAnders,
    vergeetNaam: (naam, {required alles}) async {
      await vergeetArtiest(appDir, naam, alles: alles);
      await library.artiestOpnieuw(naam, settings);
    },
    vraagPc: owner ? null : (naam, id) async => library.remote?.artiestWie(naam, deezerId: id),
    log: log,
  );
  await wijzer.laad();
  // Op een toestel ook de discografie eerst aan de pc (Saber, 21-12-2026).
  DiscographyService.vanDePc = owner ? null : (naam) async => library.remote?.discografie(naam);
  // En in welke van zijn platen een liedje staat (Saber, 30-12-2026).
  ArtiestLiedjesDienst.vast = ArtiestLiedjesDienst(
    blad: MusicBrainzService().uitgavenMetNummers,
    wie: (naam) async => (await wijzer.wie(naam)).mbid,
    map: () => appDir,
    vanDePc: owner ? null : (naam, gezien) async => library.remote?.artiestLiedjes(naam, gezien),
  );
  return ArtiestWijzer.vast = wijzer;
}

/// Foto, logo, biografie, feiten, Wikipedia, discografie en vinyl van [naam] uit de buffers in [map]. [alles] onwaar: alleen de
/// foto van Deezer. Wat Saber zelf koos (een foto, een uitsnede) staat ergens anders en blijft.
Future<void> vergeetArtiest(String map, String naam, {required bool alles}) async {
  Future<void> weg(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {/* even op slot: de volgende keer */}
  }

  if (alles) {
    try {
      await ruimAudioDbNaamOp(map, naam);
    } catch (_) {/* idem */}
    await weg(DiscographyService.bestandVoor(naam));
    await weg(WikipediaService.naamBestandVoor(naam));
    await vinylBestaan.vergeet(naam);
  } else {
    final sep = Platform.pathSeparator;
    await weg(File('$map${sep}artists$sep${fnv1a(naam.toLowerCase())}.jpg'));
  }
  CoverEnricher.vergeetInGeheugen(naam);
}
