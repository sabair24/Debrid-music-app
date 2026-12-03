/// Zwaar werk in een lus op de hoofddraad, met af en toe ruimte voor het scherm.
///
/// **Waarom (Saber, 03-12-2026: *"debrid reageert heel traag op pc, bevriest"*).** Twee klussen kort na het opstarten gaan
/// door `_dubbel` (325 FLAC's op een draaiende schijf) en door alle versiegroepen, met per stap synchroon werk: koppen en
/// tags lezen (`readFlacTags`, `readTags`), bestaan er bestanden, en het nummer zoeken in de bibliotheek. Er stonden wel
/// `await`s in die lussen, maar een `await` op iets dat al klaarligt gaat verder als microtaak, en microtaken lopen vóór elke
/// timer, elk beeld en elke aanraking (zie het geheugen "await op klaarliggend resultaat", 11-10-2026). Gemeten in haper.log
/// en hartslag.log:
/// - de versie-terugzetter, 10 minuten na de start: twee tot drie blokken van 3–4 s achter elkaar, elke start opnieuw
///   (acht keer gevonden, telkens 10 min 8 s – 10 min 24 s na de start);
/// - "één per soort", 3 minuten na de start: anderhalve minuut lang blokken van 0,1 tot 0,7 s.
///
/// [adem] geeft de draad echt vrij, met een timer van nul: wat er klaarstaat (een beeld, een tik, een aanraking) komt eerst aan
/// de beurt. Na elke stap, zonder budget: een stap kost in deze lussen milliseconden, zo'n timer microseconden.
library;

class Ademhaling {
  final Stopwatch _sinds = Stopwatch()..start();

  /// Het langste stuk zonder ademen tot nu toe, in ms. Voor het logboek: zo staat er na de volgende start wat één stap nog
  /// kost.
  int langsteMs = 0;

  /// Roep dit aan het begin van elke stap aan.
  Future<void> adem() async {
    final ms = _sinds.elapsedMilliseconds;
    if (ms > langsteMs) langsteMs = ms;
    await Future<void>.delayed(Duration.zero);
    _sinds.reset();
  }
}
