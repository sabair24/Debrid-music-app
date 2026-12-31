/// Een nummer houdt wat eraan hangt als zijn bestand vervangen of hernoemd wordt.
///
/// Het id van een nummer hangt aan de plek van het bestand, met de extensie erbij: een mp3 die een flac wordt, is voor
/// lijsten, hartjes, tellingen en de rij op een toestel dus een ander nummer. Gezien op 31-12-2026: "Jij bent de mooiste"
/// van Laura Lynn (mp3) werd om 16:26 vervangen door de cd van TIDAL, en de lijst voor die avond wees naar niets.
/// Nageteld in de bibliotheek: 17 nummers waren zo kwijt hoe vaak ze gespeeld waren.
library;

import 'lan/state_store.dart';
import 'library.dart';
import 'versies.dart';

/// Laat [versies] (elke vervanging en elke verhuizing gaat erlangs) het aan [library] en [staat] doorgeven. Alleen op de
/// pc, waar de bestanden staan.
void volgVervangen(Versieregister versies, LibraryStore library, LanStateStore staat) {
  versies.bijVervangen = (van, naar) {
    final ids = library.vervangenDoor(van, naar);
    if (ids != null) staat.nummersVerhuisd({ids.oud: ids.nieuw});
  };
}
