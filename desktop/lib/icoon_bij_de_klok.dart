/// Het icoontje bij de klok: het kruisje verbergt het venster, en DebridMusic blijft draaien.
///
/// **Waarom.** De pc is de bron van gsm, tv en speakers. Het kruisje sloot tot nu toe ook die bron, en dan vond geen
/// enkel toestel nog muziek. Saber, 20-12-2026: "Hij werkt als soort server dan? Zoals roon dat doet met roon server?"
/// en daarna "Ja doe maar, en dan iets waar ik wel echt alles kan sluiten".
///
/// **Wie wat doet.** Windows tekent het icoontje en het menu ([windows/runner/icoon.h]); hier staat wat een klik betekent.
/// Het kruisje, Alt+F4 en "Venster sluiten" in de taakbalk verbergen. "Helemaal afsluiten" (bij het icoontje en in
/// Instellingen) sluit echt, net als een update, Windows dat afsluit en Taakbeheer.
///
/// **Zonder icoontje geen verbergen**: nam Windows het niet aan, dan zou er geen weg terug zijn en sluit het kruisje
/// zoals vroeger.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// Wat Windows de eerste keer zegt als het venster naar de klok gaat. Hoogstens 255 tekens (NOTIFYICONDATA.szInfo).
const kIcoonTitel = 'DebridMusic blijft aan';
const kIcoonUitleg = 'Je gsm, tv en speakers vinden je muziek nog. Klik op het icoontje bij de klok (soms achter het pijltje ^) '
    'om te openen. Met de rechtermuisknop sluit je helemaal af.';

class IcoonBijDeKlok {
  IcoonBijDeKlok({
    required this.verberg,
    required this.toon,
    required this.sluitAf,
    required this.alUitgelegd,
    required this.onthoudUitleg,
    required this.log,
    this.kanaal = const MethodChannel('debridmusic/icoon'),
  });

  /// Het icoontje van deze app; null waar het niet bestaat (Mac, Linux, gsm, tv, en een pc die zelf geen bron is).
  static IcoonBijDeKlok? actief;

  final MethodChannel kanaal;
  final Future<void> Function() verberg;
  final Future<void> Function() toon;
  final Future<void> Function() sluitAf;
  final bool Function() alUitgelegd;
  final void Function() onthoudUitleg;
  final void Function(String) log;

  /// Ging het venster met het kruisje weg?
  bool verborgen = false;

  /// Zet het icoontje en luister naar wat je erop kiest.
  Future<void> start() async {
    kanaal.setMethodCallHandler((oproep) async {
      switch (oproep.method) {
        case 'openen':
          await toon();
        case 'afsluiten':
          log('icoontje: helemaal afsluiten');
          await sluitAf();
      }
    });
    if (!await _vraag('zet')) log('icoontje: staat nog niet bij de klok; tot dan sluit het kruisje echt');
  }

  /// Iemand wil het venster dicht. Ja: het is verborgen en de app draait door. Nee: sluit echt — er is geen icoontje om
  /// terug te komen, of iets anders dan een klik vroeg erom (een update, Windows dat afsluit).
  Future<bool> naarDeKlok() async {
    if (!await _vraag('magVerbergen')) return false;
    verborgen = true;
    await verberg();
    log('icoontje: venster dicht, DebridMusic blijft draaien');
    if (!alUitgelegd()) {
      onthoudUitleg();
      try {
        await kanaal.invokeMethod<void>('meld', {'titel': kIcoonTitel, 'tekst': kIcoonUitleg});
      } catch (_) {/* een berichtje dat niet komt is geen reden om iets te laten */}
    }
    return true;
  }

  /// Weg bij de klok, vlak voor de app zichzelf herstart: anders staan er twee tot je er met de muis over gaat.
  Future<void> weg() async {
    try {
      await kanaal.invokeMethod<void>('weg');
    } catch (_) {/* dan verdwijnt het zodra de muis erover gaat */}
  }

  /// Vraag Windows terug te nemen wat stilligt; zegt het geheugen ervoor en erna, voor het logboek.
  Future<String?> ruimOp() async {
    try {
      final g = await kanaal.invokeListMethod<int>('ruimOp');
      if (g == null || g.length != 4) return null;
      return 'in gebruik ${g[0]} → ${g[2]} MB, van de app ${g[1]} → ${g[3]} MB';
    } catch (_) {
      return null;
    }
  }

  Future<bool> _vraag(String wat) async {
    try {
      return await kanaal.invokeMethod<bool>(wat) ?? false;
    } catch (_) {
      return false;
    }
  }
}
