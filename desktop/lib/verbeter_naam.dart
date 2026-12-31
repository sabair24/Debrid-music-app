/// Een naam of titel die niet klopt, verbeterd met wat er wél bestaat.
///
/// **Saber, 31-12-2026**, midden in het feest: *"oh ja steek er jimmy summerfield tussen, never leave me this way" die
/// heb ik ondertussen wel al … dan moet de app me kunnen corrigeren.* Bedoeld was "Don't Leave Me This Way" van The
/// Communards, met Jimmy Somerville. Het goedkope model nam beide namen letterlijk over en was er zeker van (drie van de
/// drie keer), maar Deezer en iTunes zetten het goede nummer op die verkeerde woorden vooraan. Dus verbetert dat, en
/// niet een duurder model.
library;

import 'catalog.dart' show CatalogTrackHit;
import 'eigen_zoeken.dart' show isGenoemdeArtiest;
import 'opdracht.dart';
import 'organize.dart' show artistKey, normKey;
import 'radiokeuze.dart' show zelfdeArtiest;
import 'versie_woorden.dart' show bijnaZelfdeWoord;
import 'versie_zeef.dart' show basisTekst, sleutelWoorden, titelLijkt;
import 'versie_zoeker.dart' show VersieVondst, VondstSoort;

/// Wat je waarschijnlijk bedoelde.
class Vermoeden {
  const Vermoeden({this.zeker = const [], this.misschien = const []});

  /// Wat je zei bestaat niet, en dit lijkt erop: heb je het, dan is dat het.
  final List<CatalogTrackHit> zeker;

  /// Een ander heeft dit nummer, en van wie jij noemde bestaat het niet, of alleen live: vragen.
  final List<CatalogTrackHit> misschien;
}

bool _artiestLijkt(String genoemd, String echt) {
  if (isGenoemdeArtiest(echt, genoemd)) return true;
  final x = sleutelWoorden(artistKey(genoemd)), y = sleutelWoorden(artistKey(echt));
  return x.any((w) => w.length >= 4 && y.any((v) => bijnaZelfdeWoord(w, v)));
}

/// Uit [lijkt] (wat de winkels op jouw woorden gaven) de nummers die je bedoeld kunt hebben.
///
/// De titel moet erop lijken, en **iemand** met dat nummer moet op de genoemde artiest lijken: "Jimmy Summerfield" lijkt
/// niet op The Communards, wel op Jimmy Somerville, die hetzelfde nummer live heeft. Zonder dat bewijs zou "Voodoo van
/// Pat Krimson" de Voodoo van Godsmack worden.
List<CatalogTrackHit> bedoeldeNummers(OpdrachtItem item, List<CatalogTrackHit> lijkt) {
  if (item.artiest.trim().isEmpty) return const [];
  final perTitel = <String, List<CatalogTrackHit>>{};
  for (final h in lijkt) {
    if (titelLijkt(item.titel, h.title)) (perTitel[normKey(basisTekst(h.title))] ??= []).add(h);
  }
  return [
    for (final l in perTitel.values)
      if (l.any((h) => _artiestLijkt(item.artiest, h.artist))) ...l
  ];
}

/// Wat [v], het antwoord van de winkels op [item], doet vermoeden.
Vermoeden vermoedenUit(OpdrachtItem item, VersieVondst v) {
  switch (v.soort) {
    case VondstSoort.bedoelJe:
      final l = bedoeldeNummers(item, v.lijkt);
      // Precies wat je zei, alleen twijfelde het model aan de naam: dan valt er niets te verbeteren.
      final zelfde = l.any((h) =>
          (artistKey(h.artist) == artistKey(item.artiest) || zelfdeArtiest(h.artist, item.artiest)) &&
          normKey(basisTekst(h.title)) == normKey(basisTekst(item.titel)));
      if (zelfde || item.artiest.trim().isEmpty) return const Vermoeden();
      // "Another One Bites the Dust van Freddie Mercury": niets wijst naar Queen, dus hoogstens vragen.
      return l.isNotEmpty
          ? Vermoeden(zeker: l)
          : Vermoeden(misschien: [for (final h in v.lijkt) if (titelLijkt(item.titel, h.title)) h]);
    case VondstSoort.kiesVersie when item.versie.isEmpty && !v.versies.alle.any((x) => x.gewoon):
      return Vermoeden(misschien: [
        for (final h in v.lijkt)
          if (titelLijkt(item.titel, h.title) && !isGenoemdeArtiest(h.artist, item.artiest)) h
      ]);
    default:
      return const Vermoeden();
  }
}

final _ertussen = RegExp(r'\b(?:er)?tussen(?:door|in)?\b', caseSensitive: false);

/// "Steek er … tussen": na wat er nu speelt, niet in de plaats ervan. Het goedkope model leest dat als "speel nu" (vijf
/// van de vijf keer op 31-12-2026), en dan breekt het liedje af waar je net op danst.
Opdracht metErtussen(Opdracht o, String zin) {
  if (o.actie != OpdrachtActie.spelen || o.items.isEmpty || !_ertussen.hasMatch(zin)) return o;
  if (o.items.any((i) => i.wat == OpdrachtWat.bibliotheek || _ertussen.hasMatch('${i.titel} ${i.artiest}'))) return o;
  return Opdracht(OpdrachtActie.hierna,
      items: o.items, waar: o.waar, van: o.van, lijst: o.lijst, schud: o.schud, doe: o.doe, getal: o.getal);
}
