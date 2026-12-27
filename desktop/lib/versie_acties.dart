/// Wat je met een versie doet (versies.dart), op de pc — vanaf zijn eigen scherm of vanaf een toestel (`/api/versie`).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cd_niet_meer.dart' show nietMeerVan;
import 'draaitafel.dart' show Draaisoort, draaiZin;
import 'draaitafel_meter.dart' show bekendeDraai, draaiVan;
import 'kopiesoort.dart' show Kopiesoort, soortVoor;
import 'library.dart';
import 'models.dart';
import 'prullenbak.dart';
import 'versie_opbergen.dart' show digitaleReferentie;
import 'versies.dart';

/// De draaitafelproef (draaitafel.dart) op [pad] — een versie van [anker], of het nummer zelf — en daarna de opruiming
/// ([opruimen]), die er dan naar handelt: een "vinyl" zonder golf gaat naar `_dubbel`, een "studio" met golf wordt vinyl.
/// Alleen op verzoek, kopie per kopie: wat er al lag, kijkt de app niet uit zichzelf na (Saber, 26-12-2026: eerst de
/// lijst zien). Geeft de zin terug.
Future<String> keurVersie(String anker, String pad, {Future<void> Function()? opruimen}) async {
  final proef = draaiVan;
  if (proef == null) return 'Dit toestel kan de draaitafelproef niet doen';
  if (pad != anker && versies.ankerVan(pad) != anker) return 'Dat is geen versie (meer) van dit nummer';
  final cd = digitaleReferentie(anker);
  if (cd == null || cd == pad) return 'Er staat geen cd naast om mee te vergelijken';
  final d = await proef(cd, pad);
  if (d == null) return 'Niet te meten naast je cd — er verandert niets';
  // Een bewezen plaat komt naast de vinyl die er al is, en dan blijft er één: de beste. Is die andere nog niet
  // gemeten, dan kon een digitale "vinyl" op zijn hogere resolutie winnen en ging de echte plaat naar _dubbel (Hotel
  // California, 26-12-2026: zijn "studio" was de plaat, zijn "vinyl" de studio).
  if (d.soort == Draaisoort.plaat) {
    for (final p in [
      if (soortVoor(anker)?.soort == Kopiesoort.vinyl) anker,
      for (final v in versies.versiesVan(anker))
        if (v.soort == Kopiesoort.vinyl) v.pad,
    ]) {
      if (p != pad && bekendeDraai?.call(p) == null) await proef(cd, p);
    }
  }
  if (opruimen != null) unawaited(opruimen());
  return 'Nagekeken: ${draaiZin(d)}';
}

/// Welke versie er voor [anker] speelt: [gekozen] (het pad van een versie, of van het nummer zelf), voor [bereik]. Null
/// als bereik: alleen nu, niets onthouden — dan wist dit een eerdere keuze voor dit nummer niet. Geeft de zin terug.
String kiesVersie(LibraryStore library, Track anker, String gekozen, VersieBereik? bereik) {
  final lijst = library.versiesVan(anker);
  final v = lijst.where((x) => x.track.path == gekozen).firstOrNull;
  if (v == null) return 'Die versie staat er niet meer';
  if (bereik == null) return 'Niet onthouden';
  // Het nummer zelf kiezen voor dit nummer: geen aparte keuze nodig, behalve als de plaat iets anders zegt. Anders
  // bleef wie de vinyl probeerde en terugging, voor altijd op de cd — ook als er later een studio kwam (27-12-2026).
  if (v.anker && bereik == VersieBereik.nummer) versies.kies(anker.path, null, bereik: bereik);
  if (!v.anker || bereik == VersieBereik.plaat || versies.keuzeVoor(anker.path) != null) {
    versies.kies(anker.path, v.sleutel.isEmpty ? null : v.sleutel, bereik: bereik);
  }
  return switch (bereik) {
    VersieBereik.nummer => 'Onthouden voor dit nummer: ${v.label}',
    VersieBereik.plaat => 'Onthouden voor deze plaat: ${v.label}',
  };
}

/// Wie een versie naar de prullenbak brengt; een toets zet er een nep in, zodat hij nooit de echte prullenbak raakt.
@visibleForTesting
Future<Set<String>> Function(List<String> paden) versiePrullenbak = naarPrullenbak;

/// Versie [pad] van [anker] naar de prullenbak (Saber: alles bewaren — maar wat je zelf weggooit, gaat weg). Het nummer
/// zelf gooit dit niet weg: dat doet de gewone weg (Verwijderen). Geeft de zin terug.
///
/// [zelf]: jij gooit hem weg, niet de app. Dan komt die soort voor dit nummer niet vanzelf terug ([nietMeerVan]). Een
/// nep-studio die de app opruimt, onthoudt niets: daar mag een echte voor komen.
Future<String> gooiVersieWeg(LibraryStore library, Track anker, String pad, {bool zelf = false}) async {
  final v = versies.versie(pad);
  final nummer = versies.ankerVan(pad);
  if (v == null || nummer == null) return 'Dat is geen versie (meer) van dit nummer';
  if (!heeftPrullenbak) return 'Op dit systeem is er geen prullenbak — de versie blijft staan';
  final weg = await versiePrullenbak([pad]);
  if (!weg.contains(pad) && File(pad).existsSync()) return 'Naar de prullenbak lukte niet — de versie blijft staan';
  versies.verwijder(pad);
  if (zelf) await nietMeerVan(v.soort).zet([nummer]);
  await library.scan();
  return 'Versie in de prullenbak: ${versieLabel(v.soort, v.persing)}';
}
