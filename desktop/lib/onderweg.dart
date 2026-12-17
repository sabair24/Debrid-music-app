/// Een aangetikt nummer dat je nog niet hebt: wat ermee gebeurt zodra het kan klinken, en wat de strook boven de speler
/// erover zegt. Zonder scherm en zonder speler, zodat het te toetsen is.
///
/// **Waarom dit bestaat (Saber, 17-12-2026).** *"als ik een liedje zoek kan ik klikken en die zou beginnen spelen
/// zogezegd, maar merk dat dit vaak niet werkt of heel lang moet wachten"*. Zijn keuzes diezelfde dag:
///   * een tik speelt meteen, zodra de eerste seconden binnen zijn; de rest van je wachtrij blijft staan en komt erna;
///   * is het na [kTikGeduld] nog niet zover, dan onderbreekt het de muziek niet meer en komt het als volgende;
///   * zolang je wacht staat er een strook boven de speler, met Stop.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// Wat een tik op een nummer doet als er al een wachtrij is — zie `speelGetikt` in main.dart en `AppSettings.tikKeuze`.
enum TikKeuze { vragen, vervang, nu, hierna, achteraan }

/// Zo lang na de tik mag een nummer de muziek nog onderbreken (Saber, 17-12-2026: "niet binnen 15 seconden klaar, dan
/// onderbreekt het de muziek niet meer en komt het als volgende liedje").
const Duration kTikGeduld = Duration(seconds: 15);

/// Waar een gehaald nummer terechtkomt.
enum Landing {
  /// Het klinkt meteen.
  nu,

  /// Na wat er nu speelt.
  hierna,
  achteraan,

  /// Alleen in je bibliotheek: je tikte intussen iets anders aan, of koos zelf andere muziek.
  bibliotheek,
}

/// Hoe het er staat waar het nummer moet klinken — dit toestel of de gekozen zone.
typedef Speelstand = ({
  /// Klinkt er nu muziek?
  bool speelt,

  /// Was de wachtrij uitgespeeld? Dan valt er niets meer te onderbreken.
  bool uitgespeeld,

  /// Hoe vaak er bewust iets is gaan spelen (`PlayerStore.keuzes`).
  int keuzes,
});

/// Is een rij uitgespeeld? Aan het einde stopt de speler op het einde van het laatste nummer; een zone meldt dan soms
/// helemaal geen nummer meer ([heeftNummer]).
bool rijUitgespeeld(
        {required bool heeftNummer,
        required bool speelt,
        required bool heeftVolgend,
        required Duration plek,
        required Duration duur}) =>
    !heeftNummer ||
    (!speelt && !heeftVolgend && duur > Duration.zero && duur - plek <= const Duration(seconds: 3));

/// Waar komt het terecht als het nu kan klinken?
///
/// [magNog]: dit is de laatste tik, en je koos intussen zelf niets anders (Saber, 20-10-2026: de laatste tik wint).
/// [speelde]: klonk er muziek toen je tikte? Zette je die intussen op pauze, dan begint het nummer na [kTikGeduld] niet
/// uit zichzelf: wie op pauze drukt, wil stilte.
Landing landingVan(TikKeuze keuze,
    {required Duration sinds,
    required bool magNog,
    required bool speelde,
    required bool speelt,
    required bool uitgespeeld}) {
  switch (keuze) {
    case TikKeuze.hierna:
      return Landing.hierna;
    case TikKeuze.achteraan:
      return Landing.achteraan;
    case TikKeuze.vervang:
    case TikKeuze.vragen:
      return magNog ? Landing.nu : Landing.bibliotheek;
    case TikKeuze.nu:
      if (!magNog) return Landing.bibliotheek;
      if (!speelt && (!speelde || uitgespeeld)) return Landing.nu;
      return sinds <= kTikGeduld ? Landing.nu : Landing.hierna;
  }
}

/// Wat de strook over een nummer zegt, achter de titel.
String onderwegTekst(Landing l) => switch (l) {
      Landing.nu => 'komt eraan',
      Landing.hierna => 'komt als volgende',
      Landing.achteraan => 'komt achteraan',
      Landing.bibliotheek => 'komt in je bibliotheek',
    };

/// Eén nummer dat onderweg is.
class OnderwegNummer {
  OnderwegNummer._(this._van, {required this.titel, required this.artiest, required this.stand, this.hoesUrl, this.zoneNaam});

  final Onderweg _van;
  final String titel, artiest;

  /// De hoes van de plek waar je tikte, voor in de strook.
  final String? hoesUrl;

  /// De naam van de zone waar het gaat klinken, of null: op dit toestel.
  final String? Function()? zoneNaam;
  String? get zone => zoneNaam?.call();

  /// Hoe het er nu staat waar het moet klinken.
  final Speelstand Function() stand;

  TikKeuze _keuze = TikKeuze.nu;
  DateTime _sinds = DateTime(0);
  bool _speelde = false;
  int _keuzes = 0;
  int _tik = 0;
  Timer? _geduld;
  VoidCallback? _stop;

  TikKeuze get keuze => _keuze;

  /// Hoeveel er binnen is, van 0 tot 1. Null: nog aan het zoeken, of niet bekend.
  double? get deel => _deel;
  double? _deel;

  /// Klinkt het al, terwijl het nog binnenkomt?
  bool get klinkt => _klinkt;
  bool _klinkt = false;

  bool get gestopt => _gestopt;
  bool _gestopt = false;

  /// Waar komt het terecht als het nu kan klinken?
  Landing get landing {
    final s = stand();
    return landingVan(_keuze,
        sinds: _van.nu().difference(_sinds),
        magNog: _tik == _van._tikken && s.keuzes == _keuzes,
        speelde: _speelde,
        speelt: s.speelt,
        uitgespeeld: s.uitgespeeld);
  }
}

/// Alles wat er op dit toestel onderweg is.
class Onderweg extends ChangeNotifier {
  Onderweg({this.nu = DateTime.now});

  /// De klok; een toets zet hem zelf.
  final DateTime Function() nu;

  final _lijst = <OnderwegNummer>[];

  /// Elke tik telt; alleen de laatste mag de speler nog overnemen. Hierna en achteraan nemen niets over en tellen niet:
  /// anders stopt een nummer dat hierna komt de vorige tik.
  int _tikken = 0;

  /// Waar je nog op wacht, het laatst aangetikte eerst: wat al klinkt staat in de speler, niet in de strook.
  List<OnderwegNummer> get wachtend => [
        for (final n in _lijst.reversed)
          if (!n._klinkt && !n._gestopt) n,
      ];

  OnderwegNummer begin(
      {required String titel,
      required String artiest,
      required TikKeuze keuze,
      required Speelstand Function() stand,
      String? hoesUrl,
      String? Function()? zoneNaam}) {
    final n = OnderwegNummer._(this,
        titel: titel, artiest: artiest, stand: stand, hoesUrl: hoesUrl, zoneNaam: zoneNaam);
    _lijst.add(n);
    _tik(n, keuze);
    return n;
  }

  /// Nog eens aangetikt terwijl het gehaald wordt: de nieuwste keuze telt, en het geduld begint opnieuw.
  void opnieuw(OnderwegNummer n, TikKeuze keuze) {
    if (n._klinkt || n._gestopt || !_lijst.contains(n)) return;
    _lijst
      ..remove(n)
      ..add(n);
    _tik(n, keuze);
  }

  void _tik(OnderwegNummer n, TikKeuze keuze) {
    final zetInRij = keuze == TikKeuze.hierna || keuze == TikKeuze.achteraan;
    final s = n.stand();
    n
      .._keuze = keuze
      .._sinds = nu()
      .._speelde = s.speelt
      .._keuzes = s.keuzes
      .._tik = zetInRij ? _tikken : ++_tikken
      .._geduld?.cancel()
      // Dan zegt de strook "komt als volgende" in plaats van "komt eraan".
      .._geduld = keuze == TikKeuze.nu
          ? Timer(kTikGeduld + const Duration(milliseconds: 50), () {
              if (_lijst.contains(n)) notifyListeners();
            })
          : null;
    notifyListeners();
  }

  /// Er is [deel] (0 tot 1) van binnen.
  void zetDeel(OnderwegNummer n, double deel) {
    final d = deel.clamp(0.0, 1.0);
    // Per procent: de strook hoeft niet vaker te tekenen.
    if (n._deel != null && (n._deel! * 100).floor() == (d * 100).floor()) return;
    n._deel = d;
    if (!n._klinkt) notifyListeners();
  }

  /// Het begon te klinken, en dat was deze tik zelf: geen "je koos iets anders".
  void klinkt(OnderwegNummer n) {
    n
      .._klinkt = true
      .._keuzes = n.stand().keuzes
      .._geduld?.cancel();
    notifyListeners();
  }

  /// Het handvat om het halen af te breken. Was er al op Stop gedrukt, dan meteen.
  void zetStop(OnderwegNummer n, VoidCallback stop) {
    if (n._gestopt) return stop();
    n._stop = stop;
  }

  /// Stop in de strook.
  void stop(OnderwegNummer n) {
    if (n._gestopt) return;
    n._gestopt = true;
    n._geduld?.cancel();
    final s = n._stop;
    n._stop = null;
    s?.call();
    notifyListeners();
  }

  /// Klaar, geland of mislukt.
  void weg(OnderwegNummer n) {
    n._geduld?.cancel();
    n._stop = null;
    if (_lijst.remove(n)) notifyListeners();
  }
}
