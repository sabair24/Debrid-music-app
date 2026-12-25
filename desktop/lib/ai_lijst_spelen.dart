/// Wat er van een AI-lijst (ai_lijst.dart) speelt, en in welke volgorde: vanaf het begin, of verder waar een andere zone
/// was.
///
/// **Waarom (Saber, 24-12-2026).** *"Lukt niet, stopt aan Billie Jean van Michael Jackson?? Ik had 116 liedjes ??"* Hij
/// startte de lijst op de iPad en verplaatste haar naar de tv. Er ging alleen de rij mee die klaarstond: de zeven
/// nummers die hij al had. Een lijst gaat nu als lijst mee, en de zone die overneemt haalt zelf wat nog ontbreekt.
library;

import 'ai_lijst.dart';
import 'lan/state_store.dart' show Playlist;
import 'models.dart';
import 'radio.dart' show Radioplek;

/// De plekken van [v] voor de radio, op de volgorde van de lijst.
///
/// Neemt deze zone over, dan [huidig] eerst (het speelt al), en daarna alles wat nog niet klonk. Dus niet simpel "vanaf
/// de plek van [huidig]": de radio speelt eerst wat er al is, en wat hij daarvoor oversloeg was alleen nog niet binnen.
///
/// Wat al klonk ([gehoord], oud naar nieuw) komt als laatste ([Radioplek.eerder]), het langst geleden eerst. Tot 25-12-2026
/// viel het weg: op kerstavond kwamen 19 van de 116 nummers niet aan bod, waaronder Last Christmas.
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
  Radioplek plek(LijstNummer n, {Track? speelt, bool eerder = false}) => Radioplek(
        artiest: n.artiest,
        titel: n.titel,
        seconden: n.seconden > 0 ? n.seconden : null,
        jaar: n.jaar,
        album: n.album.isEmpty ? null : n.album,
        hoes: n.hoes,
        eigen: speelt ?? (n.eigenId == null ? null : vanId(n.eigenId!)) ?? eigen(n.artiest, n.titel),
        bron: 'ailijst',
        eerder: eerder,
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
  // Van achter naar voren: klonk iets twee keer, dan telt de laatste keer.
  final klonk = <LijstNummer>[];
  for (final t in gehoord.reversed) {
    final n = regelVan(t);
    if (n == null) continue;
    over.remove(n);
    klonk.add(n);
  }
  return uit
    ..addAll([for (final n in over) plek(n)])
    ..addAll([for (final n in klonk.reversed) plek(n, eerder: true)]);
}

/// Wanneer een lijst gemaakt is, uit haar id (`Afspeellijsten._nieuwId`: "pl", de tijd, vier tekens toeval). Null als het
/// er niet in staat.
DateTime? _gemaaktOp(String lijstId) {
  if (!lijstId.startsWith('pl') || lijstId.length < 12) return null;
  final ms = int.tryParse(lijstId.substring(2, lijstId.length - 4), radix: 36);
  return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}

/// Wat er voor AI-lijsten met een eigen verzameling binnenkwam, per verzameling (Saber, 24-12-2026: "vermeng de
/// kerstliedjes niet in men bibliotheek") — ook wat er al in staat. Een zone die zo'n lijst speelt laat halen wat
/// ontbreekt, en dat stond tot "Afsluiten" tussen je andere muziek; na een verplaatsing vroeg niemand er nog naar.
///
/// Nooit wat je al had: een regel die toen al van jou was, of een bestand van vóór de lijst (het halen kan op je eigen
/// nummer uitkomen). Is niet te zeggen wanneer de lijst gemaakt is, dan niets.
Map<String, List<Track>> gelandVoorLijsten(Iterable<Playlist> lijsten, {required Track? Function(String id) nummer}) {
  final uit = <String, List<Track>>{};
  for (final p in lijsten) {
    if (p.deleted || p.ai == null) continue;
    final sinds = _gemaaktOp(p.id)?.millisecondsSinceEpoch;
    final v = AiLijstVoorstel.fromJson(p.ai);
    final naam = v?.verzameling;
    if (sinds == null || v == null || naam == null || naam.trim().isEmpty) continue;
    for (final n in v.nummers) {
      if (n.bron == LijstBron.eigen || n.eigenId == null) continue;
      final t = nummer(n.eigenId!);
      if (t != null && t.addedMs >= sinds) (uit[naam] ??= []).add(t);
    }
  }
  return uit;
}
