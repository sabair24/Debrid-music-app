import 'dart:async';

/// Werk dat één voor één moet: de zoekopdrachten van "Ontbrekende downloaden" (tien tegelijk naar Soulseek is een
/// zoekstorm, en daar wordt een account voor geblokkeerd).
///
/// **Ook als een beurt nooit begint.** [DownloadManager.zoekEnHaal] roept zijn zoekopdracht niet aan als dat nummer al
/// loopt. De beurt kwam vrij in een `finally` binnen die zoekopdracht, dus dan nooit: elk volgend nummer bleef eeuwig op
/// "bron zoeken…" staan (controle 06-12-2026). Hier komt de beurt ook vrij als de taak klaar is zonder te zoeken — maar
/// pas na de vorige beurt, anders liepen er toch twee tegelijk.
class EenVoorEen {
  Future<void> _vorige = Future<void>.value();

  /// Zet [taak] in de rij. Wat [taak] via `inBeurt` doet, wacht op de vorige beurt.
  Future<U> zet<U, R>(Future<U> Function(Future<R> Function(Future<R> Function() werk) inBeurt) taak) {
    final mijnBeurt = _vorige;
    final klaar = Completer<void>();
    _vorige = klaar.future;
    void vrij() {
      if (!klaar.isCompleted) klaar.complete();
    }

    Future<R> inBeurt(Future<R> Function() werk) async {
      await mijnBeurt;
      try {
        return await werk();
      } finally {
        vrij();
      }
    }

    return taak(inBeurt).whenComplete(() => mijnBeurt.then((_) => vrij()));
  }
}
