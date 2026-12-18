/// De bibliotheek, bewaard op dit toestel zelf.
///
/// **Waarom dit naast de kopie in de cloud bestaat.** Er was er al één — `CatalogMirror` — en die
/// doet precies waarvoor hij bedoeld is: met de pc uit kun je bladeren en downloads klaarzetten.
/// Maar hij komt van Firestore, en dus vraagt hij internet.
///
/// Dat laat één gat open, en juist het gat waarvoor offline bewaren bestaat: in de auto, in de
/// metro, in een vliegtuig. Daar staat de pc uit én is er geen bereik. De muziek stond dan wel op
/// het toestel — de bytes in `offline/` — maar de LIJST niet, en een lijst die er niet is heeft
/// geen albums om op te tikken. Gemeld op 20-08-2026, na het ophalen van een hele plaat: *"ik vind
/// ze echt nergens"*.
///
/// Wat hier ligt is dezelfde catalogus die de pc serveert, onbewerkt weggeschreven. Hij wordt door
/// dezelfde `LibraryStore.adoptMirror` ingelezen als de cloudkopie, dus de albums, persingen en
/// hoezen komen er identiek uit. Het verschil met de cloudkopie is alleen waar hij vandaan komt en
/// dat hij er ALTIJD is.
///
/// Wat er NIET in staat: muziek. Dit is een inhoudsopgave van een paar megabyte; wat je echt kunt
/// afspelen is wat `OfflineStore` heeft opgehaald.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'lan/dtos.dart';
import 'paths.dart';

/// Hoeft de kopie op het toestel niet opnieuw gelezen en overgenomen te worden? Alleen als het scherm al een kopie
/// toont en het bestand nog precies hetzelfde is ([CatalogusKopie.merk]) als bij de vorige overname.
bool eigenKopieOverslaan({required String? merk, required String? vorigMerk, required bool toontAlEenKopie}) =>
    merk != null && merk == vorigMerk && toontAlEenKopie;

class CatalogusKopie {
  const CatalogusKopie();

  File get _bestand => appFile('catalogus.json');

  /// Ernaast, zodat een half weggeschreven bestand nooit het echte overschrijft.
  File get _tijdelijk => appFile('catalogus.json.tmp');

  /// Leg deze catalogus vast. Gooit nooit: een kopie die niet geschreven kon worden is een
  /// teleurstelling in de auto, geen reden om een werkende bibliotheek te laten struikelen.
  Future<void> bewaar(Map<String, dynamic> json) async {
    try {
      // Schrijven en dan pas op zijn plek zetten. Een app die halverwege het schrijven wordt
      // weggehaald -- en Android doet dat ongevraagd -- zou anders een afgekapt bestand achterlaten
      // dat er precies zo uitziet als een goed bestand, en dat is de ene uitkomst waar niemand iets
      // aan heeft: geen lijst, en ook geen melding dat er iets mis is.
      await _tijdelijk.writeAsString(jsonEncode(json), flush: true);
      await _tijdelijk.rename(_bestand.path);
    } catch (e) {
      debugPrint('Catalogus niet bewaard: $e');
    }
  }

  /// Hetzelfde, maar met de tekst zoals de pc hem stuurde.
  ///
  /// **Dit is de weg die het toestel neemt, en [bewaar] is er nog voor wie alleen de ontlede vorm
  /// heeft.** De kopie ís letterlijk wat er over de lijn kwam; hem uit de ontlede vorm terugcoderen
  /// betekent `jsonEncode` over megabytes op de tekendraad. Dat viel niet op zolang de catalogus
  /// zelden veranderde, maar tijdens een download verandert hij bij élk binnengekomen nummer — en
  /// dan gebeurde het elke vijftien seconden, náást het ontleden van datzelfde antwoord.
  ///
  /// Geen tweede schrijfwijze dus, en ook geen tweede rekensom: de bytes gaan onbewerkt naar schijf.
  Future<void> bewaarBytes(List<int> bytes) async {
    if (bytes.isEmpty) return;
    try {
      await _tijdelijk.writeAsBytes(bytes, flush: true);
      await _tijdelijk.rename(_bestand.path);
    } catch (e) {
      debugPrint('Catalogus niet bewaard: $e');
    }
  }

  /// Wat er ligt, met wanneer het geschreven is. Null als er niets is of het onleesbaar is.
  ///
  /// Op een andere draad gelezen en ontleed, zoals het antwoord van de pc (`ontleedCatalogusDto`): op de Shield kostte
  /// dat bij elke start tientallen milliseconden van het beeld.
  Future<({CatalogDto catalogus, DateTime bijgewerkt})?> lees() async {
    try {
      final f = _bestand;
      if (!await f.exists()) return null;
      final pad = f.path;
      final catalogus = await Isolate.run(() => _alles(pad));
      if (catalogus == null) return null;
      return (catalogus: catalogus, bijgewerkt: await f.lastModified());
    } catch (e) {
      // Een onleesbare kopie is een lege kopie. Hij wordt bij de eerstvolgende verbinding met de pc
      // gewoon opnieuw geschreven.
      debugPrint('Catalogus op dit toestel onleesbaar: $e');
      return null;
    }
  }

  /// Alleen de nummers met deze [ids], en hun albums. Voor een tv die als dienst draait: die heeft de wachtrij van de
  /// vorige keer nodig en niet de hele bibliotheek (`ClientSession.sluimert`).
  ///
  /// Op een andere draad gelezen en ontleed: wat daar aan geheugen bij komt kijken, gaat met die draad weer weg.
  Future<({List<TrackDto> nummers, List<AlbumDto> albums})> leesNummers(Set<String> ids) async {
    if (ids.isEmpty) return (nummers: const <TrackDto>[], albums: const <AlbumDto>[]);
    final pad = _bestand.path;
    try {
      return await Isolate.run(() => _alleen(pad, ids));
    } catch (e) {
      debugPrint('Wachtrij uit de catalogus van dit toestel niet gelezen: $e');
      return (nummers: const <TrackDto>[], albums: const <AlbumDto>[]);
    }
  }

  static CatalogDto? _alles(String pad) {
    final json = jsonDecode(File(pad).readAsStringSync());
    return json is Map<String, dynamic> ? CatalogDto.fromJson(json, metMerken: true) : null;
  }

  static ({List<TrackDto> nummers, List<AlbumDto> albums}) _alleen(String pad, Set<String> ids) {
    final json = jsonDecode(File(pad).readAsStringSync()) as Map<String, dynamic>;
    final nummers = [
      for (final t in json['tracks'] as List)
        if (t is Map<String, dynamic> && ids.contains(t['id'])) TrackDto.fromJson(t),
    ];
    final albums = {for (final t in nummers) t.albumId};
    return (
      nummers: nummers,
      albums: [
        for (final a in json['albums'] as List)
          if (a is Map<String, dynamic> && albums.contains(a['id'])) AlbumDto.fromJson(a),
      ],
    );
  }

  /// Een goedkoop merk van wat er ligt (lengte en tijdstip), zonder het te lezen. Null als er niets ligt.
  ///
  /// Zolang de pc onbereikbaar is, viel de sessie elke 15 s terug op deze kopie, en die werd dan telkens helemaal
  /// gelezen en ontleed (megabytes JSON op de hoofddraad) en opnieuw overgenomen, met een melding aan het hele scherm
  /// erbij. Met dit merk ziet de sessie dat het dezelfde kopie is als de vorige keer (controle 06-12-2026).
  Future<String?> merk() async {
    try {
      final s = await _bestand.stat();
      if (s.type == FileSystemEntityType.notFound) return null;
      return '${s.size}|${s.modified.millisecondsSinceEpoch}';
    } catch (_) {
      return null;
    }
  }

  /// Weg ermee. Hoort bij ontkoppelen: wie zegt "vergeet die pc" bedoelt niet "maar hou de
  /// inhoudsopgave van mijn muziek nog even".
  Future<void> wis() async {
    for (final f in [_bestand, _tijdelijk]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {/* niets op te ruimen */}
    }
  }
}
