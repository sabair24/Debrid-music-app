/// Hoeveel muziek er vóór je moet staan, en wanneer er iets bij gehaald wordt.
///
/// **Het probleem waar dit over gaat.** Een radio die nummers ophaalt terwijl je luistert kan
/// Soulseek niet vertrouwen: dat is peer-to-peer, en een peer die er is als je zoekt kan weg zijn als
/// je aanklopt. Toch mag je nooit een gat horen. De enige manier waarop dat allebei waar kan zijn is
/// de VOLGORDE:
///
/// > Een nummer komt pas in de speelrij als het bestand er werkelijk staat.
///
/// Wat nog opgehaald wordt zit in een voorportaal, niet in de rij. Deze functie beslist wat er uit
/// dat voorportaal de rij in mag en wat er aan haaltjes gestart wordt. Geen IO, geen tijd, geen
/// toeval — alleen tellen, want dit is precies het stuk dat kloppen moet.
library;

import 'radiokeuze.dart' show artiestSleutel, kArtiestAfstand, kArtiestTerug;

/// Wat er met één plek uit het radioplan aan de hand is.
enum Haalstand {
  /// Er is nog niets mee gedaan.
  wacht,

  /// Wordt nu opgehaald.
  onderweg,

  /// Het bestand staat er en je had het AL. Vulling: mag de speelrij in als er anders te weinig
  /// vooruit staat.
  klaar,

  /// Net OPGEHAALD door deze radio, en het bestand staat er.
  ///
  /// **Dit gaat meteen de rij in, en dat is het verschil met [klaar].** Zonder dat onderscheid bleef
  /// een net gehaald nummer in het plan hangen zolang er nog genoeg eigen muziek vooruit stond — en
  /// dat is bijna altijd. Gemeld op 28-08-2026: "de radio downloadt wel maar ze tonen niet op tijd in
  /// de queue, waardoor ik vol zit met gedownloade liedjes die ik niet zag." Precies dat. Je hebt er
  /// schijfruimte voor betaald en erop staan wachten; dan hoort het te klinken, niet in een lijst te
  /// liggen die niemand ziet.
  geland,

  /// Staat al in de speelrij.
  inRij,

  /// Niet te vinden. Slaat over, en telt nergens meer in mee.
  mislukt,

  /// Manuele radio (Saber, 19-11-2026): gekeurd, maar je hebt het niet en niemand koos het nog. Komt als VOORSTEL in
  /// de rij — een plaatshouder met ⬇ Halen en ✕ Weg — telt niet als speelbaar nummer en wordt nooit vanzelf gehaald.
  voorstel,
}

/// Waarom een plek [Haalstand.mislukt] werd — voor het bijvullen, dat per reden iets anders doet.
///
/// [tijdvak] kan een ruimer venster later opnieuw keuren; [nietGevonden] krijgt na een half uur één
/// herkansing; [verdwenen] (het bestand stond er niet meer bij het openen) wordt niet opnieuw gehaald;
/// de rest is een oordeel en blijft staan.
enum Weerreden { sfeer, tijdvak, stijl, nietGevonden, verdwenen, duim, geheugen }

/// Onder hoeveel nummers vooruit de RESERVE meespeelt — eigen nummers in de stijl, die de bijvuller
/// klaarzet voor als er niets anders is (zie `radiobijvuller.dart`).
///
/// Twee, en niet [kMinVooruit]: de gewone vulling met eigen muziek gaat al in bij minder dan zes, en
/// die gebeurt routinematig (doorspringen, een trage Soulseek). Dan zou de reserve gewone mengmuziek
/// worden in plaats van het vangnet waarvoor hij er is (beoordeling van 08-10-2026).
const int kReserveVooruit = 2;

/// Hoeveel reserveplekken er bij nood in één keer de rij in mogen. Ook bij nood niet meer: anders vulde
/// de reserve de rij aan tot [kMinVooruit] — zes eigen nummers op een rij, precies wat de reserve niet
/// mag worden (beoordeling van 08-10-2026).
const int kNoodReserve = 2;

/// Soulseek doet even niet mee: geen aanmelding, of de server antwoordt niet. Dat is geen mislukte
/// plek maar een plek die later opnieuw moet.
///
/// **Waarom dit een eigen uitkomst is.** Gemeten op 26-09-2026: om 11:54 moest de verbinding opnieuw
/// aanmelden en gaf de Soulseek-server vijf keer op rij geen antwoord. Elke radiohaal faalde daarna
/// binnen nul seconden met "Kan niet inloggen", en elke plek werd afgeschreven: de radio verbrandde
/// zijn plan aan een storing die niets met de nummers te maken had. En de uploader kreeg de schuld —
/// die werd voor dat nummer niet meer geprobeerd.
class RadioLaterOpnieuw implements Exception {
  const RadioLaterOpnieuw(this.waarom);
  final String waarom;
  @override
  String toString() => 'Soulseek doet even niet mee: $waarom';
}

/// De keuring weet het nog niet: Discogs of het model antwoordde niet op tijd. Dan wacht de plek,
/// in plaats van ongekeurd door te gaan — zie `RadioBesturing._haal`.
///
/// Gemeten op 27-09-2026, radio vanaf Sade: veertien keer "geen antwoord binnen 15 s" in de eerste
/// minuut (de rij van Discogs is één vraag per 1,1 s, en zestig plekken vragen tegelijk), en elk van
/// die nummers ging ongekeurd door — zo kwam Michael Jackson "Smooth Criminal" in de radio.
class RadioKeuringLater implements Exception {
  const RadioKeuringLater();
}

/// De haal landde op muziek die je AL HAD: het bestand op [pad] is van jou, niet van de radio.
///
/// Een binnengekomen FLAC die je mp3 opvolgde, of een tweede exemplaar van een nummer dat er al lag.
/// Het mag wel klinken — daarvoor werd het gehaald — maar nooit bij het opruimen van de radio weg.
/// Eerst gaf de haal dan niets terug, en bleef er een lege plek in de radio (eindbeoordeling van
/// 26-09-2026).
class RadioAlGehad implements Exception {
  const RadioAlGehad(this.pad);
  final String pad;
  @override
  String toString() => 'al van jou: $pad';
}

/// Hoe lang de radio na zo'n storing niets nieuws start. Eén minuut, net als de blokkade die de
/// Soulseek-kant zelf aanhoudt na een login zonder antwoord.
const Duration kRadioRust = Duration(seconds: 60);

/// Wat er nu te doen valt.
///
/// [starten] en [inRij] zijn indexen in dezelfde lijst standen die erin ging, in planvolgorde.
/// [vooruit] is hoeveel er ná dit besluit vóór je staat — het getal waar het allemaal om draait.
typedef Voorraadbesluit = ({List<int> starten, List<int> inRij, int vooruit});

/// Standaard zes speelbare nummers vooruit.
///
/// Waarom zes en niet twee: een nummer duurt drie tot vier minuten, en een Soulseek-haal die goed
/// gaat duurt een halve tot twee minuten — maar een haal die op een trage peer wacht kan de volle
/// [kMaxWacht] opsouperen zonder iets op te leveren. Zes nummers is twintig minuten muziek, en dat
/// overleeft een handvol mislukte pogingen achter elkaar.
const int kMinVooruit = 6;

/// Hoogstens acht haaltjes tegelijk.
///
/// Niet hoger, want Soulseek doet er twaalf tegelijk (`_slskMaxParallel`) en de radio hoort JOUW
/// eigen downloads niet uit te hongeren. Vier plekken blijven dus vrij, wat er ook loopt.
const int kMaxOnderweg = 8;

/// Hoeveel seconden muziek er nog moet klinken voordat dezelfde artiest vlak achter zichzelf mag —
/// zie [voorraadPlan]. Een minuut: de eerste halen landen na acht tot dertig seconden (gemeten op
/// 26-09-2026), en onder de minuut is een tweede nummer van dezelfde artiest beter dan stilte.
const int kRuimeRest = 60;

/// Hoe ver twee nummers van de zaadartiest in de speelrij uit elkaar staan. Sinds 21-10-2026 net zo ver als
/// voor iedereen ([kArtiestTerug]); de naam blijft, want hij zegt nog altijd hoe ver de speelrij terugkijkt.
///
/// Gemeten op 26-09-2026 (3.9.417, radio vanaf Freak Out): het PLAN hield zich aan één op de tien,
/// maar de eigen nummers van 2 Fabiola waren het eerst klaar, en met de gewone afstand van vier
/// stonden ze op plek 1, 6, 10 en 14 — drie in de eerste tien. Alleen zolang er genoeg klinkt
/// ([kRuimeRest]); anders liever 2 Fabiola dan stilte.
const int kZaadAfstand = kArtiestTerug;

/// Hoe lang een plek zonder bekende lengte meetelt: een gewone single.
const int kOnbekendeLengte = 180;

/// Hoeveel speelbare nummers er hoogstens vooruit staan voor er niets nieuws meer gehaald wordt.
///
/// Twintig, ruim een uur muziek (Saber, 21-11-2026: "ok doe maar zo dan"). Het waren er vijftig sinds 22-10-2026 (radio
/// vanaf Lambda: *"die lijst moet veel langer voorgeladen zijn zeker 50 liedjes al"*), daarvoor twaalf. Gemeten op
/// 21-11-2026, radio vanaf Nancy Wilson: de zoekrem wachtte mediaan vier minuten en tot een halfuur voor nummers die nog
/// lang niet aan de beurt waren, en wat niet speelde belandt bij het afsluiten in het opruimoverzicht. De pc haalt twee à
/// drie nummers per minuut; er speelt er één per drie en een halve minuut — twintig vooruit loopt nooit droog.
const int kMaxVooruit = 20;

/// Wat er nu bij mag en wat er nu gestart mag worden.
///
/// [vooruitNu] is hoeveel speelbare nummers er ná het lopende nummer in de rij staan.
///
/// **Twee soorten "klaar", en dat is de hele rekensom.**
///
/// Een net GELAND nummer gaat er onvoorwaardelijk in. Het is opgehaald omdat jij een radio vroeg, het
/// staat op je schijf, en het hoort te klinken — niet in een lijst te liggen die niemand ziet.
///
/// Een nummer dat je AL HAD is vulling. Dat gaat er alleen in als er anders te weinig vooruit staat,
/// en de lus stopt zodra dat opgelost is. Zou alles wat je al hebt er meteen in gaan, dan krijg je
/// eerst een uur eigen muziek en pas daarna het nieuwe — precies het omgekeerde van de bedoeling.
///
/// **De regel die de stilte weghoudt** zit in die tweede lus: hij stapt over een plek heen die nog
/// niet klaar is in plaats van erop te wachten. Zo schuift eigen muziek naar voren zodra een haal te
/// lang duurt. Een overgeslagen plek blijft staan; landt hij later alsnog, dan komt hij daar in de rij
/// waar de radio op dat moment is. De volgorde van een radio is geen belofte.
///
/// **En de vulling spreidt zich over artiesten.**
///
/// Gemeten op 12-09-2026, radio vanaf Michael Jackson - Billie Jean, twee uur: van de eerste vijf
/// nummers waren er VIER van Michael Jackson zelf. Over de hele rit viel het mee — 6 van de 23, met
/// 16 verschillende artiesten — maar de scheefheid zat helemaal aan het begin, en dat is precies
/// waar je een radio beoordeelt.
///
/// De oorzaak zit hier. Een nummer telt als vulling zodra je het AL HEBT, en van de artiest waar de
/// radio omheen gebouwd is heb je meestal het meest: zeven albums met 71 nummers in dit geval. De
/// lus liep het plan langs en pakte de eerste zes die klaarstonden, en dat waren er dus vijf van
/// hemzelf. De opgehaalde nummers landen pas minuten later en kwamen te laat om dat te verdunnen.
///
/// Nu gaat de vulling in twee rondes: eerst alleen artiesten die nog niet in de rij staan, en pas
/// als het gat daarmee niet dicht is, de rest. Geen [artiesten] meegegeven, dan gedraagt hij zich
/// exact als voorheen — de eerste ronde pakt dan alles.
///
/// **En een net geland nummer wacht even als zijn artiest er vlak voor staat.** [staart] zijn de
/// artiesten achteraan de speelrij, de laatste het laatst. Gemeten op 26-09-2026: twee nummers van
/// 2 Fabiola na elkaar, omdat ze na elkaar LANDDEN — de volgorde van de rij is de volgorde waarin
/// Soulseek levert, en die kiest niemand. Staat dezelfde artiest in de laatste [afstand] − 1, dan
/// blijft het nummer [Haalstand.geland] en gaat het een tik later mee, zodra er iets anders tussen
/// staat. Nooit als er minder dan twee nummers vooruit staan: afwisseling is geen reden voor stilte.
///
/// **Maar "twee nummers" is de verkeerde maat als de TIJD bekend is.** [restSeconden] is hoeveel
/// muziek er nog klinkt voor de rij leeg is — de rest van het huidige nummer plus wat erachter staat
/// — en [seconden] per plek hoe lang die duurt. Zolang er minstens [kRuimeRest] klinkt, komt dezelfde
/// artiest nooit vlak achter zichzelf. Gemeten op 26-09-2026, 17:15, radio vanaf Freak Out: bij de
/// start stond alleen het zaad in de rij — nul nummers vooruit — en dus mocht Flashback van 2 Fabiola
/// er meteen achter, en Let The Music Play erna; vier keer 2 Fabiola in de eerste tien. Terwijl het
/// zaad zelf 3:35 duurde en de eerste haal na acht seconden landde.
///
/// **De reserve** ([reserve], per plek) is eigen muziek die alleen meespeelt als er minder dan
/// [kReserveVooruit] vooruit staat, of bij [nood] — dan hoogstens [kNoodReserve]. [reserveMag] onwaar:
/// geen reserve (het genoemde aantal van een radio uit een zin is er). Geen [reserve] meegegeven: zoals
/// voorheen.
Voorraadbesluit voorraadPlan(
  List<Haalstand> standen, {
  required int vooruitNu,
  List<String> artiesten = const [],
  List<String> staart = const [],
  int afstand = kArtiestAfstand,
  bool rust = false,
  int minVooruit = kMinVooruit,
  int maxOnderweg = kMaxOnderweg,
  int maxVooruit = kMaxVooruit,
  int? restSeconden,
  List<int?> seconden = const [],
  String? zaad,
  List<bool> reserve = const [],
  bool nood = false,
  bool reserveMag = true,
}) {
  bool isReserve(int i) => i < reserve.length && reserve[i];
  final inRij = <int>[];
  var vooruit = vooruitNu;
  var rest = restSeconden;
  // Is er genoeg om op te wachten tot er een andere artiest klaarstaat? Zie hierboven.
  bool ruim() {
    final r = rest;
    return vooruit >= 2 || (r != null && r >= kRuimeRest);
  }
  void erbij(int i) {
    final r = rest;
    if (r != null) rest = r + (i < seconden.length ? seconden[i] ?? kOnbekendeLengte : kOnbekendeLengte);
  }
  String naam(int i) => i < artiesten.length ? artiestSleutel(artiesten[i]) : '';
  final rij = [for (final a in staart) artiestSleutel(a)];
  // De afstand IN DE RIJ, niet alleen in het plan — zie [kZaadAfstand]; sinds 21-10-2026 voor iedereen dezelfde.
  final zaadSleutel = zaad == null ? '' : artiestSleutel(zaad);
  bool vlakErvoor(String a) {
    if (a.isEmpty) return false;
    final d = a == zaadSleutel ? kZaadAfstand : afstand;
    for (var k = rij.length - 1; k >= 0 && k >= rij.length - (d - 1); k--) {
      if (rij[k] == a) return true;
    }
    return false;
  }

  // Eerst alles wat net binnengekomen is, ongeacht hoeveel er al vooruit staat. En een voorstel van een manuele radio
  // meteen: je moet het zien om te kunnen kiezen. Het telt niet mee in [vooruit] en niet in de afstand tussen
  // artiesten — het klinkt pas als je het haalt.
  for (var i = 0; i < standen.length; i++) {
    if (standen[i] == Haalstand.voorstel) {
      inRij.add(i);
      continue;
    }
    if (standen[i] != Haalstand.geland) continue;
    final a = naam(i);
    if (ruim() && vlakErvoor(a)) continue;
    inRij.add(i);
    rij.add(a);
    vooruit++;
    erbij(i);
  }
  // En daarna eigen muziek, maar alleen zoveel als er nodig is om het gat te dichten.
  //
  // Wat er net geland is telt mee: staat die artiest er al, dan hoeft zijn eigen werk er niet
  // meteen achteraan.
  final gezien = <String>{for (final i in inRij) naam(i)}..remove('');
  var reserveErbij = 0;
  for (var ronde = 0; ronde < 2 && vooruit < minVooruit; ronde++) {
    for (var i = 0; i < standen.length && vooruit < minVooruit; i++) {
      if (standen[i] != Haalstand.klaar || inRij.contains(i)) continue;
      // De reserve pas als het echt krap wordt — zie [kReserveVooruit] en [kNoodReserve].
      if (isReserve(i) &&
          (!reserveMag || (nood ? reserveErbij >= kNoodReserve : vooruit >= kReserveVooruit))) {
        continue;
      }
      final a = naam(i);
      if (ronde == 0 && a.isNotEmpty && (vlakErvoor(a) || !gezien.add(a))) continue;
      // Ook in de tweede ronde niet vlak achter zichzelf zolang er al twee vooruit staan. Zonder dit
      // begon een radio vanaf Freak Out met vijf keer 2 Fabiola: bij de start is alleen de eigen
      // muziek van de zaadartiest al gekeurd, en de tweede ronde vulde de rij daarmee op (review van
      // 26-09-2026). Onder de twee gaat hij er alsnog in: een rij die leegloopt stopt de radio.
      if (ronde == 1 && ruim() && vlakErvoor(a)) continue;
      if (isReserve(i)) reserveErbij++;
      inRij.add(i);
      rij.add(a);
      vooruit++;
      erbij(i);
    }
  }

  final onderweg = standen.where((s) => s == Haalstand.onderweg).length;
  final ruimte = maxOnderweg - onderweg;
  final starten = <int>[];
  // [rust]: Soulseek doet even niet mee — zie [RadioLaterOpnieuw]. Wat al geland is gaat hierboven
  // gewoon de rij in; er wordt alleen niets nieuws begonnen.
  if (ruimte > 0 && !rust && vooruit < maxVooruit) {
    for (var i = 0; i < standen.length && starten.length < ruimte; i++) {
      if (standen[i] == Haalstand.wacht) starten.add(i);
    }
  }

  return (starten: starten, inRij: inRij, vooruit: vooruit);
}

/// Een lijst die van een andere zone overgenomen werd: wat daar al klonk ([eerder], per plek) komt pas aan de beurt als de
/// rest geweest is (Saber, 25-12-2026: op kerstavond kwam Last Christmas niet meer langs, want het klonk al vóór het feest).
///
/// Is de rest nog niet binnen, dan mag er toch iets mee vóór het stil valt: tot er [kReserveVooruit] vooruit staan, en pas
/// als er minder dan [kRuimeRest] klinkt (of als dat niet bekend is). Geeft [standen] terug met wat nog moet wachten als
/// [Haalstand.mislukt], zodat [voorraadPlan] er niets mee begint; de echte stand blijft.
List<Haalstand> eerderAchteraan(List<Haalstand> standen,
    {required List<bool> eerder, required int vooruit, required int? restSeconden}) {
  bool isEerder(int i) => i < eerder.length && eerder[i];
  var staatKlaar = false, komtNog = false;
  for (var i = 0; i < standen.length; i++) {
    if (isEerder(i)) continue;
    if (standen[i] == Haalstand.klaar || standen[i] == Haalstand.geland) staatKlaar = true;
    if (standen[i] == Haalstand.wacht || standen[i] == Haalstand.onderweg) komtNog = true;
  }
  if (!staatKlaar && !komtNog) return standen;
  final krap = !staatKlaar && (restSeconden == null || restSeconden < kRuimeRest);
  var mag = krap ? kReserveVooruit - vooruit : 0;
  final uit = List.of(standen);
  for (var i = 0; i < uit.length; i++) {
    if (!isEerder(i)) continue;
    if (uit[i] == Haalstand.klaar && mag > 0) {
      mag--;
    } else if (uit[i] == Haalstand.klaar || uit[i] == Haalstand.wacht) {
      uit[i] = Haalstand.mislukt;
    }
  }
  return uit;
}

/// Hoeveel voorstellen een manuele radio minstens vóór je laat zien — zie [manueelBegrensd].
const int kManueelVoorstellen = 4;

/// Manuele radio (19-11-2026): wat er nu gekeurd mag worden om een voorstel te worden.
///
/// Een plek die niemand koos wordt in een manuele radio niet gehaald maar alleen gekeurd, en komt dan als voorstel in
/// de rij. Niet alles tegelijk: evenveel voorstellen vóór je als er speelbare nummers staan, en minstens
/// [kManueelVoorstellen]. Zo wisselen ze elkaar af in de rij, en keurt de radio niet zijn hele plan voor niets — een
/// keuring vraagt Discogs en het model (Saber: *"alles moet vlot gaan"*).
///
/// [gekozen] per plek: zelf gekozen (⬇ Halen) of het zaad — die worden gewoon gehaald en tellen hier niet.
/// [voorstellenVooruit]: hoeveel voorstellen er al vóór je in de rij op jouw keuze wachten. Geeft [standen] terug met
/// wat nu niet mag als [Haalstand.mislukt], zodat [voorraadPlan] er niets mee begint; de echte stand blijft wacht.
List<Haalstand> manueelBegrensd(List<Haalstand> standen,
    {required List<bool> gekozen, required int voorstellenVooruit, required int speelbaar}) {
  bool vrij(int i) => i >= gekozen.length || !gekozen[i];
  var al = voorstellenVooruit;
  for (var i = 0; i < standen.length; i++) {
    if (vrij(i) && (standen[i] == Haalstand.onderweg || standen[i] == Haalstand.voorstel)) al++;
  }
  var ruimte = (speelbaar > kManueelVoorstellen ? speelbaar : kManueelVoorstellen) - al;
  final uit = List.of(standen);
  for (var i = 0; i < uit.length; i++) {
    if (uit[i] != Haalstand.wacht || !vrij(i)) continue;
    if (ruimte > 0) {
      ruimte--;
    } else {
      uit[i] = Haalstand.mislukt;
    }
  }
  return uit;
}

/// Hoe lang een radiohaal hoogstens op één peer wacht.
///
/// **Waarom dit veel korter is dan elders in de app.** Een wens uit de verlanglijst mag een half uur
/// in de rij van een uploader blijven staan: er zit niemand op te wachten en de plek in die rij is
/// waardevol. Bij een radio is dat omgekeerd — je luistert NU, en een haal die er twintig minuten
/// over doet levert een nummer op waar de radio al lang voorbij is. Erger nog: hij houdt al die tijd
/// een van de twaalf Soulseek-plekken bezet, dus hij vertraagt ook alles daarachter.
///
/// Anderhalve minuut is ruim voor een peer die bedient en kort genoeg om er acht per kwartier te
/// kunnen proberen.
const Duration kMaxWacht = Duration(seconds: 90);
