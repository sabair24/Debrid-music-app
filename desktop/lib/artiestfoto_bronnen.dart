/// Welke foto's de app zelf van een artiest vindt, voor "Foto kiezen": TheAudioDB, Deezer, Discogs en Wikipedia.
library;

import 'dart:async';

import 'artiestwie.dart';
import 'beeldmaat.dart' show imageSize;
import 'catalog.dart';
import 'discogs.dart';
import 'discography_service.dart';
import 'enrichment.dart';
import 'fotomaat.dart';
import 'musicbrainz.dart';
import 'organize.dart' show normKey;
import 'radiostijl.dart' show kaleTitel;
import 'settings.dart';
import 'wikifotos.dart';
import 'wikipedia.dart' show kWikiVlot;

class FotoKandidaat {
  const FotoKandidaat(this.adres, this.breedte, this.hoogte, {String? voorbeeld, this.voorrang}) : voorbeeld = voorbeeld ?? adres;

  final String adres;

  /// Een kleinere versie voor de tegel (Wikipedia: het origineel is daar tot 3840 breed).
  final String voorbeeld;
  final int breedte, hoogte;

  /// De app zelf neemt de kandidaat met de laagste voorrang als er niets gekozen is; null doet niet mee.
  final int? voorrang;

  bool get maatBekend => breedte > 0 && hoogte > 0;
  FotoOordeel? get oordeel => fotoOordeel(breedte, hoogte);

  FotoKandidaat metMaat(int b, int h) => FotoKandidaat(adres, b, h, voorbeeld: voorbeeld, voorrang: voorrang);
}

typedef FotoBronnen = Stream<List<FotoKandidaat>> Function(String artiest);

/// De scherpste eerst; een onbekende maat achteraan, en verder in de volgorde waarin ze binnenkwamen.
///
/// Haarscherp is haarscherp: nog meer pixels zie je nergens. Anders stond bij 3 Doors Down vier keer een ijshockeystadion van
/// 3840 × 2880 boven de groep zelf op 3840 × 2560 (19-12-2026).
List<FotoKandidaat> scherpsteEerst(Iterable<FotoKandidaat> fotos) {
  final rij = [
    for (final (n, f) in fotos.indexed)
      (n, f.oordeel == FotoOordeel.haarscherp ? 0.0 : slechtsteOprek(f.breedte, f.hoogte) ?? double.infinity, f),
  ];
  rij.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final r in rij) r.$3];
}

/// Eerst de foto's met de naam van de artiest in hun bestandsnaam. Een categorie van Commons bewaart ook de zaal, het kaartje en
/// de rest van de avond.
List<WikiPortret> naamEerst(List<WikiPortret> fotos, String artiest) {
  final naam = normKey(artiest);
  bool noemt(WikiPortret p) => naam.isNotEmpty && normKey(p.bestand).contains(naam);
  return [...fotos.where(noemt), ...fotos.where((p) => !noemt(p))];
}

/// De foto die de app zelf toont als je niets koos, zonder wat je weghaalde. Dezelfde volgorde als de artiestpagina.
FotoKandidaat? keuzeVanDeApp(Iterable<FotoKandidaat> fotos, Set<String> weg) {
  FotoKandidaat? beste;
  for (final f in fotos) {
    final v = f.voorrang;
    if (v == null || weg.contains(f.adres)) continue;
    if (beste == null || v < beste.voorrang!) beste = f;
  }
  return beste;
}

/// Alles wat de app vindt, telkens de hele lijst tot nu toe: wie traag antwoordt, houdt de rest niet op.
Stream<List<FotoKandidaat>> appFotos(String artiest, AppSettings settings) {
  final uit = StreamController<List<FotoKandidaat>>();
  final al = <String, FotoKandidaat>{};
  void erbij(Iterable<FotoKandidaat> nieuw) {
    for (final f in nieuw) {
      // Twee bronnen kunnen dezelfde foto geven: dan telt die met een voorrang, want daarmee weet het venster wat de app toont.
      if (f.adres.isNotEmpty) al.update(f.adres, (oud) => oud.voorrang == null && f.voorrang != null ? f : oud, ifAbsent: () => f);
    }
    if (!uit.isClosed) uit.add([...al.values]);
  }

  Future<void> bron(Future<Iterable<FotoKandidaat>> Function() haal) async {
    try {
      erbij(await haal());
    } catch (_) {/* deze bron antwoordt niet: de andere staan er gewoon */}
  }

  final enr = CoverEnricher(settings);
  unawaited(Future.wait([
    bron(() async {
      // Geen logo: dat is geen foto, en staat al in de kop.
      final a = await enr.artistArt(artiest);
      return [
        for (final (url, soort, bytes, voorrang) in [
          (a?.backdrop, 'backdrop', a?.backdropBytes, 0),
          (a?.thumb, 'thumb', a?.thumbBytes, null),
          (a?.clearart, 'clearart', a?.clearartBytes, null),
          (a?.cutout, 'cutout', a?.cutoutBytes, null),
        ])
          if (url != null)
            () {
              // De echte maat waar hij al op schijf staat: een fanart is soms 1920 × 1080 in plaats van 1280 × 720.
              final echt = bytes == null ? null : imageSize(bytes);
              final maat = CoverEnricher.audioDbNominaal(soort);
              return FotoKandidaat(url, echt?.w ?? maat.breedte, echt?.h ?? maat.hoogte, voorrang: voorrang);
            }(),
      ];
    }),
    bron(() async => [
          for (final f in await CoverEnricher.audioDbMeerFotos(artiest))
            () {
              final maat = CoverEnricher.audioDbNominaal(f.soort);
              return FotoKandidaat(f.url, maat.breedte, maat.hoogte);
            }(),
        ]),
    bron(() async {
      final d = await enr.deezerFotoAdres(artiest);
      return [if (d != null) FotoKandidaat(d.url, d.maat, d.maat, voorrang: 1)];
    }),
    bron(() async {
      final discogs = DiscogsService(settings);
      if (!discogs.available) return const [];
      final id = await DiscographyService(CatalogService(), MusicBrainzService(), discogs).discogsIdVoor(artiest);
      final a = id == null ? null : await discogs.artist(artiest, id: id);
      return [for (final i in a?.images ?? const <DiscogsImage>[]) FotoKandidaat(i.uri, i.width, i.height)];
    }),
    bron(() async => [
          for (final p in naamEerst(await WikiFotoService(tussenpoos: kWikiVlot).portretten(artiest), ArtiestWijzer.kaal(artiest)))
            FotoKandidaat(p.url, p.breedte, p.hoogte, voorbeeld: p.voorbeeld),
        ]),
  ]).whenComplete(() {
    unawaited(uit.close());
  }));
  return uit.stream;
}

/// Waarmee Google begint: de naam, en bij een naam van één woord (Wes, Gala, Sade) een liedje erbij.
///
/// Gemeten op 19-12-2026 bij Google Afbeeldingen: "Wes music artist" gaf Wes Parker, Wes Nelson en Wes Scantlin; "Wes Alane
/// singer" gaf elf keer op elf de juiste. Je kan de woorden in het venster altijd zelf veranderen.
String zoekwoorden(String artiest, {String? liedje}) {
  final naam = artiest.trim();
  if (naam.contains(RegExp(r'\s'))) return naam;
  final l = liedje?.trim() ?? '';
  return l.isEmpty || l.toLowerCase() == naam.toLowerCase() ? '$naam music artist' : '$naam $l singer';
}

/// Het liedje waarmee je [artiest] het best vindt: wat het vaakst in je bibliotheek staat, want een hit staat op elke verzamelaar.
String? bekendsteLiedje(String artiest, Iterable<({String artiest, String titel})> nummers) {
  final wie = artiest.trim().toLowerCase();
  final keer = <String, int>{};
  for (final n in nummers) {
    if (n.artiest.trim().toLowerCase() != wie) continue;
    final t = kaleTitel(n.titel);
    if (t.isNotEmpty) keer[t] = (keer[t] ?? 0) + 1;
  }
  String? beste;
  for (final t in keer.keys) {
    if (beste == null || keer[t]! > keer[beste]!) beste = t;
  }
  return beste;
}
