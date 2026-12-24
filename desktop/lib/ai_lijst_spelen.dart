/// Wat er van een AI-lijst (ai_lijst.dart) speelt, en in welke volgorde: vanaf het begin, of verder waar een andere zone
/// was.
///
/// **Waarom (Saber, 24-12-2026).** *"Lukt niet, stopt aan Billie Jean van Michael Jackson?? Ik had 116 liedjes ??"* Hij
/// startte de lijst op de iPad en verplaatste haar naar de tv. Er ging alleen de rij mee die klaarstond: de zeven
/// nummers die hij al had. Een lijst gaat nu als lijst mee, en de zone die overneemt haalt zelf wat nog ontbreekt.
library;

import 'ai_lijst.dart';
import 'models.dart';
import 'radio.dart' show Radioplek;

/// De plekken van [v] voor de radio, op de volgorde van de lijst.
///
/// Neemt deze zone over, dan [huidig] eerst (het speelt al), en daarna alles behalve [gehoord]. Dus niet simpel "vanaf
/// de plek van [huidig]": de radio speelt eerst wat er al is, en wat hij daarvoor oversloeg was alleen nog niet binnen.
///
/// Een nummer hoort bij een regel op zijn id ([idVan]), en anders op artiest en titel: een net geland nummer heeft op dit
/// toestel soms nog geen id in de lijst.
List<Radioplek> aiLijstPlan(
  AiLijstVoorstel v, {
  required Track? Function(String id) vanId,
  required Track? Function(String artiest, String titel) eigen,
  required String? Function(Track t) idVan,
  Track? huidig,
  List<Track> gehoord = const [],
}) {
  Radioplek plek(LijstNummer n, {Track? speelt}) => Radioplek(
        artiest: n.artiest,
        titel: n.titel,
        seconden: n.seconden > 0 ? n.seconden : null,
        jaar: n.jaar,
        album: n.album.isEmpty ? null : n.album,
        hoes: n.hoes,
        eigen: speelt ?? (n.eigenId == null ? null : vanId(n.eigenId!)) ?? eigen(n.artiest, n.titel),
        bron: 'ailijst',
      );
  final over = v.actief;
  LijstNummer? regelVan(Track t) {
    final id = idVan(t);
    final s = LijstNummer(artiest: t.artist, titel: t.title).sleutel;
    return (id == null ? null : over.where((n) => n.eigenId == id).firstOrNull) ??
        over.where((n) => n.sleutel == s).firstOrNull;
  }

  final uit = <Radioplek>[];
  if (huidig != null) {
    final n = regelVan(huidig);
    uit.add(n == null
        ? Radioplek(
            artiest: huidig.artist,
            titel: huidig.title,
            seconden: huidig.duration?.inSeconds,
            eigen: huidig,
            bron: 'ailijst')
        : plek(n, speelt: huidig));
    over.remove(n);
  }
  for (final t in gehoord) {
    over.remove(regelVan(t));
  }
  return uit..addAll([for (final n in over) plek(n)]);
}
