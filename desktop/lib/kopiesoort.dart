/// Welke soort kopie een nummer is: studio, cd of vinyl — en welke soort je zelf koos.
///
/// Saber, 25-10-2026: *"bij zoek in high res, wil ik een paar optie's hebben. download in studio kwaliteit, download in
/// cd kwaliteit, en download in vinyl ... eerst mag de app doen wat hij wil en als ik dan hoor van hmmm, dit hoor ik
/// niet graag in die versie dan kan ik zelf altijd kiezen"*. Zijn antwoorden op de vragen erover:
///
/// * **studio** is elke 24-bit digitale kopie (ook 24/44,1 en 24/48), nooit een vinylrip — en sinds 28-10-2026 alleen
///   als de echtheidsmeter het niet tegenspreekt ([echteSoort]);
/// * **cd** is elke digitale 16/44,1: een cd-rip van Soulseek of een torrent, en TIDAL LOSSLESS — geen naar 16 bit
///   omgezette vinylrip;
/// * **vinyl** is een vinylrip, herkend aan waar hij vandaan kwam ([isVinylRip]): na het opbergen staat dat nergens
///   meer, dus het wordt hier bij het landen onthouden.
///
/// Alleen nieuwe downloads krijgen een soort (geen herkenning achteraf). Koos je zelf een soort voor een nummer
/// ([SoortInfo.gekozen]), dan waardeert de app dat nummer daarna alleen nog op binnen die soort ([magVanzelf]).
///
/// Op de pc staat het in `soorten.json`; een toestel krijgt het per nummer mee met de catalogus ([zetSoortVanPc]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'draaitafel.dart';
import 'echtheid.dart' show Bandbreedte, Echtheidsoordeel, echteHiresUltra, volOpgeschaaldWand, waarom;
import 'paths.dart';
import 'vinyl.dart' show isVinylRip;
import 'vinylspoor.dart' show kGroefruis;

enum Kopiesoort { studio, cd, vinyl }

extension KopiesoortTekst on Kopiesoort {
  /// Het label naast de kwaliteit: "studio", "cd", "vinyl".
  String get naam => switch (this) { Kopiesoort.studio => 'studio', Kopiesoort.cd => 'cd', Kopiesoort.vinyl => 'vinyl' };

  /// In een zin: "studio-kwaliteit", "cd-kwaliteit", "vinyl".
  String get voluit => switch (this) {
        Kopiesoort.studio => 'studio-kwaliteit',
        Kopiesoort.cd => 'cd-kwaliteit',
        Kopiesoort.vinyl => 'vinyl',
      };
}

/// Uit [naam] (of null).
Kopiesoort? kopiesoortUit(Object? naam) => switch (naam) {
      'studio' => Kopiesoort.studio,
      'cd' => Kopiesoort.cd,
      'vinyl' => Kopiesoort.vinyl,
      _ => null,
    };

/// Wat een binnengekomen kopie is. [bronpad]: waar hij vandaan kwam (het pad bij de uploader, in de torrent, of
/// "TIDAL …"); [bits] en [hz] uit zijn kop. Null: geen van de drie — verliesgevend, 16/48, of de kop zegt niets.
///
/// [oordeel]: wat de echtheidsmeter over het bestand zei — de kop alleen maakt nog geen studio ([echteSoort]).
Kopiesoort? kopiesoortVan(
    {required String bronpad,
    required int bits,
    required int hz,
    bool verliesvrij = true,
    Echtheidsoordeel? oordeel}) {
  if (!verliesvrij) return null;
  final Kopiesoort? kop;
  if (isVinylRip(bronpad)) {
    kop = Kopiesoort.vinyl;
  } else if (bits >= 24) {
    kop = Kopiesoort.studio;
  } else if (bits == 16 && hz == 44100) {
    kop = Kopiesoort.cd;
  } else {
    kop = null;
  }
  return echteSoort(kop, oordeel);
}

/// [soort] zoals de echtheidsmeter hem laat staan ([o]): een studiokopie die de meter tegenspreekt ([studioTegengesproken])
/// is geen studio, en een bewezen uit een mp3 omgezette kopie ([Bandbreedte.afgekapt]) is geen studio, cd of vinyl.
/// Zonder oordeel blijft [soort] wat hij is: een meting die niet kon draaien, bewijst niets.
///
/// **Waarom (Saber, 28-10-2026).** Lil' Kim — How Many Licks? kwam als FLAC 24/44,1 van Soulseek, met een muur van 64 dB
/// op 20,85 kHz en een trede op 16 kHz: een mp3 die naar 24 bit was omgezet. De meter zag het ("vermoedelijk"), maar
/// de kop zei 24 bit, dus heette hij studio en bood de app hem aan als studioversie naast je cd. *"Ik wil geen fake
/// enkel echt dus dan moet de app gewoon wegsmijten … liever cd kwaliteit dan fake studio"*. Zonder soort is hij geen
/// versie ([versiebesluit] → gewoon), en beslist de keuring alleen: niet beter, dus weg.
///
/// Een vinylrip waarvan de kop liegt — "24/192" maar opgeschaald uit 44,1, of opgeblazen — is evengoed nep. Saber,
/// 28-10-2026, op de vraag of zo'n vinylrip als vinyl mag blijven: *"Weggooien"*. Een muur rond 20 kHz laat een vinylrip
/// wel staan: dat is vaak de omzetter waarmee hij opgenomen is.
Kopiesoort? echteSoort(Kopiesoort? soort, Echtheidsoordeel? o) {
  if (soort == null || o == null) return soort;
  if (o.band == Bandbreedte.afgekapt) return null;
  if (soort == Kopiesoort.studio && studioTegengesproken(o)) return null;
  if (soort == Kopiesoort.vinyl && o.isNep) return null;
  return soort;
}

/// De soort van je NUMMER ([soort], uit soorten.json, het register of de kop) zoals de meter hem bewijst ([o]) — voor de
/// vraag wat een binnenkomer ernaast is ([versiebesluit]). Strenger dan dat zou je versies kosten, dus alleen het bewezene:
///
/// * een opgeschaalde of opgeblazen "studio" is wat hij draagt, een cd. Een echte cd die binnenkomt is dan dezelfde soort,
///   en de keuring laat de eerlijke winnen ([vergelijkKwaliteit], [Kwaliteit.kopLiegt]) — als "studio" werd die cd een
///   versie naast hem, en bleef de nep het nummer;
/// * een bewezen omgezette kopie ([Bandbreedte.afgekapt]) heeft geen soort: wat er verliesvrij binnenkomt, vervangt hem;
/// * een muur rond 20 kHz ([Bandbreedte.vermoedelijk]) laat de soort staan. Niet bewezen, en als je nummer geen soort
///   meer had, werd een vinylrip die binnenkomt geen versie maar vervangt hij je nummer, of gaat hij weg.
Kopiesoort? ankerSoortGemeten(Kopiesoort? soort, Echtheidsoordeel? o) {
  if (soort == null || o == null) return soort;
  if (o.band == Bandbreedte.afgekapt) return null;
  if (soort == Kopiesoort.studio && o.isNep) return Kopiesoort.cd;
  return soort;
}

/// Spreekt de meter een studiokopie (24 bit, of meer dan 48 kHz) tegen? Opgeblazen (16 bits in gebruik), opgeschaald
/// (boven 24,5 kHz leeg), afgekapt, of een muur rond 20 kHz ([Bandbreedte.vermoedelijk]). Die laatste bewijst op zichzelf
/// niet dat het een mp3 is — het kan ook een filter in de master zijn — maar een studio is dan ook niet bewezen, en
/// Saber wil alleen echt.
bool studioTegengesproken(Echtheidsoordeel o) => o.isNep || o.isVermoedelijk;

/// Spreekt de meter een VINYLkopie tegen? Een loodrechte klif ([Echtheidsoordeel.klif], [lossyKlif]) met daarboven
/// digitale stilte (90 dB of meer onder de muziek): een plaat ruist daar altijd — groef, naald, voorversterker.
///
/// **Waarom (strenge scan, 30-11-2026; Saber 01-12: "doen").** Captain Jack "Soldier Soldier" en Blue "Guilty", beide
/// "vinyl" in 24/48: een klif van 58 dB binnen 1 kHz op 20 kHz, erboven -117 en -109 dB. Zo snijdt een mp3 van
/// 320 kbit/s. De app noemde het "vermoedelijk" — een muur rond 20 kHz kan in een master zitten — maar een plaat is
/// geen master: hij ruist erboven (Cutting Crew, een echte Japanse persing in 32/384: -42 dB op 22-24 kHz).
bool vinylTegengesproken(Echtheidsoordeel o) => (o.klif?.na ?? 0) <= vinylKlifLeeg;

/// Zo stil boven de klif ([vinylTegengesproken]): digitale stilte.
const double vinylKlifLeeg = -90;

/// Wat de toets [soortBewijs] zegt: de soort is bewezen, niet bewezen, of er is nog niets gemeten om op te oordelen.
enum Bewijsstand { bewezen, onbewezen, ongemeten }

/// De uitslag van [soortBewijs], met de reden in woorden voor het logboek.
typedef Soortbewijs = ({Bewijsstand stand, String waarom});

/// Is [soort] voor deze kopie BEWEZEN? Eén toets voor elke weg: bij binnenkomst, bij de opruiming bij de start en voor
/// de losse nummers.
///
/// * **cd** is altijd bewezen: een cd blijft staan.
/// * **studio**, de kop boven 48 kHz: echte inhoud boven 24,5 kHz ([Echtheidsoordeel.echteHiresInhoud]).
/// * **studio**, 24 bit tot 48 kHz: daar kan de meter niets bewijzen. Bewezen door een officiële bron ([officieel]:
///   TIDAL, Qobuz of HDtracks) of door de nultoets ([nultoetsBron]: je cd is deze kopie, afgerond).
/// * **vinyl**: het plaatspoor — het stilste halve seconde ([stilste], dB) blijft boven [kGroefruis], en geen klif
///   met digitale stilte erboven ([vinylTegengesproken]). Een MusicBrainz-tag "MEDIA=Vinyl" alleen is geen bewijs. En
///   nooit als Discogs zeker weet dat het nummer niet op vinyl verscheen ([opVinyl] onwaar): dan bewijst ook groefruis
///   niets. Weet Discogs het niet ([opVinyl] null), dan beslist het plaatspoor.
///   Is de draaitafelproef gedaan ([draai], draaitafel.dart), dan beslist die in plaats van het plaatspoor: alleen de golf
///   van een draaitafel bewijst een plaat. "Nergens stil" is geen bewijs — sommige nummers worden ook op cd nergens stil,
///   en zo kwamen Shania Twain, Eminem en Dua Lipa als "vinyl" binnen (Saber, 26-12-2026: *"wees streng"*).
///   Die golf wint ook van Discogs: het geluid komt van een plaat, dus die plaat bestaat. Fever en Moves like Jagger
///   heetten elke ronde eerst vinyl en twee milliseconden later weer studio (26-12-2026).
/// * Nep, kapot of een vermoedelijke muur: nooit bewezen.
///
/// [Bewijsstand.ongemeten]: geen oordeel, een oordeel van vóór de strenge meting, geen stilte gemeten, of de nultoets tegen
/// je cd draaide nog niet ([nultoetsOngemeten]). Een meting die niet draaide, bewijst niets — de aanroeper wacht op de meter.
///
/// **Waarom (Saber, 04-12-2026, na een mp3 die als "studio 24/96" zijn cd verdrongen had).** *"Ja, dit moet voor eens en
/// voor altijd goed gemaakt worden. Ik wil geen nep of fake. Is het fake of nep? CD bijhouden. Enkel als het echt is,
/// studio of vinyl bijhouden. Anders niets. CD blijft wel staan."* Tot dan gold "niet tegengesproken" als studio
/// ([echteSoort]). Gevraagd naar de droge telling (426 kopieën bij de start naar `_dubbel`, waarvan 241 studio's van een
/// andere master zonder nepteken en 103 vinyls zonder stiltemeting): *"Alles onbewezen weg"*. En over vinyl, dezelfde dag:
/// *"Ook als er geen vinyl bestaat bewezen door Discogs of andere bronnen, gewoon niet meer verder zoeken en CD of studio
/// houden"* — gevraagd wat er met groefruis gebeurt als Discogs geen zeker antwoord heeft: *"Houden tot Discogs beslist"*.
Soortbewijs soortBewijs(Kopiesoort soort, Echtheidsoordeel? o,
    {required int kopHz,
    required int kopBits,
    bool officieel = false,
    bool nultoetsBron = false,
    bool nultoetsOngemeten = false,
    double? stilste,
    bool? opVinyl,
    Draai? draai}) {
  if (soort == Kopiesoort.cd) return (stand: Bewijsstand.bewezen, waarom: 'cd');
  if (soort == Kopiesoort.vinyl && opVinyl == false && draai?.soort != Draaisoort.plaat) {
    return (stand: Bewijsstand.onbewezen, waarom: 'bestaat niet op vinyl volgens Discogs');
  }
  if (o == null || o.isOnbekend) return (stand: Bewijsstand.ongemeten, waarom: 'nog niet gemeten');
  if (o.isKapot) return (stand: Bewijsstand.onbewezen, waarom: 'de controlesom klopt niet');
  if (o.isNep) return (stand: Bewijsstand.onbewezen, waarom: waarom(o));
  if (o.isVermoedelijk) return (stand: Bewijsstand.onbewezen, waarom: waarom(o));
  if (soort == Kopiesoort.vinyl) {
    if (vinylTegengesproken(o)) return (stand: Bewijsstand.onbewezen, waarom: vinylKlifZin(o));
    if (draai != null) {
      return (
        stand: draai.soort == Draaisoort.plaat ? Bewijsstand.bewezen : Bewijsstand.onbewezen,
        waarom: draaiZin(draai),
      );
    }
    final s = stilste;
    if (s == null) return (stand: Bewijsstand.ongemeten, waarom: 'de stilte is nog niet gemeten');
    final db = s.toStringAsFixed(0);
    return s > kGroefruis
        ? (stand: Bewijsstand.bewezen, waarom: 'groefruis: nergens stiller dan $db dB')
        : (stand: Bewijsstand.onbewezen, waarom: 'geen plaatspoor: wordt digitaal stil ($db dB)');
  }
  // Studio.
  if (kopHz > 48000) {
    if (!o.streng) return (stand: Bewijsstand.ongemeten, waarom: 'nog niet streng gemeten');
    if (o.echteHiresInhoud) return (stand: Bewijsstand.bewezen, waarom: 'echte inhoud boven 24,5 kHz');
    final rd = o.randDb, um = o.ultraMed;
    final reden = rd != null && rd >= volOpgeschaaldWand
        ? 'een cd-rand rond 22 kHz (${rd.round()} dB)'
        : um != null && um <= echteHiresUltra
            ? 'boven 24,5 kHz nauwelijks iets (${um.round()} dB)'
            : 'geen echte inhoud boven 24,5 kHz gemeten';
    return (stand: Bewijsstand.onbewezen, waarom: 'geen echte hi-res: $reden');
  }
  if (kopBits <= 16) return (stand: Bewijsstand.onbewezen, waarom: '$kopBits bit is geen studio');
  if (officieel) return (stand: Bewijsstand.bewezen, waarom: 'officiële bron');
  if (nultoetsBron) return (stand: Bewijsstand.bewezen, waarom: 'nultoets: je cd is deze kopie, afgerond');
  if (nultoetsOngemeten) return (stand: Bewijsstand.ongemeten, waarom: 'de nultoets tegen je cd draaide nog niet');
  return (
    stand: Bewijsstand.onbewezen,
    waarom: '$kopBits/${(kopHz / 1000).toStringAsFixed(kopHz % 1000 == 0 ? 0 : 1).replaceAll('.', ',')} zonder '
        'officiële bron, en de nultoets zag je cd er niet in'
  );
}

/// Waarom een "vinylrip" geen plaat is ([vinylTegengesproken]), voor het logboek: "geen plaat: een klif van 58 dB op
/// 20,0 kHz, erboven digitale stilte (-117 dB) — zo snijdt een mp3".
String vinylKlifZin(Echtheidsoordeel o) {
  final k = o.klif;
  if (k == null) return 'geen plaat';
  return 'geen plaat: een klif van ${k.db.round()} dB op ${(k.hz / 1000).toStringAsFixed(1).replaceAll('.', ',')} kHz, '
      'erboven digitale stilte (${k.na.round()} dB) — zo snijdt een mp3';
}

/// Mag een studioVERSIE weg die de meter tegenspreekt ([studioTegengesproken])? [nummer]: het oordeel over het nummer
/// ernaast (de cd of de vinylrip), of null als dat niet gemeten is.
///
/// * Bewezen nep (opgeschaald, opgeblazen, afgekapt): altijd.
/// * Een muur rond 20 kHz ([Bandbreedte.vermoedelijk]): als je nummer schoon gemeten is. Dat is dezelfde maat als bij
///   binnenkomst (`DownloadManager.nepStudioZin`): wat vandaag als nep-studio geweigerd wordt, blijft ook niet als versie
///   staan. Heeft je nummer zelf zo'n twijfel, of is het niet gemeten, dan blijft hij: dan ligt er niets aantoonbaar
///   beters naast, en zit de muur misschien in de master (All Saints "Never Ever", Jorja Smith "Burn", 28-10-2026).
///
/// **Waarom (Saber, 26-11-2026, bij Ricky Martin "Maria", 24/48 "studio" met een Opus-muur op 20,0 kHz).** *"Ja maar
/// waarom liet de app die door, ik wil geen nep in de app"* — en 28-10-2026: *"liever cd kwaliteit dan fake studio"*.
bool nepStudioVersieWeg(Echtheidsoordeel versie, Echtheidsoordeel? nummer) {
  if (versie.isNep) return true;
  if (!versie.isVermoedelijk) return false;
  return nummer != null && !nummer.isNep && !nummer.isVermoedelijk && !nummer.isOnbekend;
}

/// Kan een kandidaat uit een zoeklijst [gevraagd] zijn? Waar als zijn pad en zijn opgave het zeggen, onwaar als ze
/// het tegenspreken, null als de uploader de diepte niet meldt ([bits] 0) — dan zegt pas het bestand het.
bool? kanSoortZijn(Kopiesoort gevraagd, {required String bronpad, int bits = 0, int hz = 0}) {
  final vinyl = isVinylRip(bronpad);
  if (gevraagd == Kopiesoort.vinyl) return vinyl;
  if (vinyl) return false;
  if (bits <= 0) return null;
  return kopiesoortVan(bronpad: bronpad, bits: bits, hz: hz) == gevraagd;
}

/// De soort van een nummer, en of je die zelf koos.
typedef SoortInfo = ({Kopiesoort soort, bool gekozen});

/// In kleine letters: op Windows en macOS zijn Foo.flac en foo.flac hetzelfde bestand. Behalve op Linux (de bouwstraat),
/// waar het twee bestanden zijn — anders vindt de opruiming ([alleSoorten]) daar het bestand niet terug. Een toestel
/// (Android) houdt de kleine letters: het krijgt zijn soorten van de pc ([zetSoortVanPc]).
String _sleutel(String pad) {
  final p = pad.replaceAll('/', Platform.pathSeparator).replaceAll('\\', Platform.pathSeparator);
  return Platform.isLinux ? p : p.toLowerCase();
}

final Map<String, SoortInfo> _soorten = {};

/// Wat de pc zegt, op een toestel waar de bestanden niet staan. Alleen voor deze sessie, zoals `zetVasteKeuzeVanPc`.
final Map<String, SoortInfo> _vanPc = {};

/// Gaat omhoog bij elke wijziging: de catalogus en de labels luisteren ernaar.
final ValueNotifier<int> soortUitgave = ValueNotifier<int>(0);

/// In een toets: dit bestand in plaats van dat in de appmap. **Zonder: in een toets niets naar schijf** — de appmap is in
/// een toets die van de echte app (APPDATA), en elke toets die een download laat landen, zet een soort.
@visibleForTesting
String? soortenBestandVoorToets;

File? get _bestand {
  if (soortenBestandVoorToets case final p?) return File(p);
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  return File('$appDir${Platform.pathSeparator}soorten.json');
}

/// Inlezen bij het opstarten (op de pc). Een kapotte lijst begint leeg: dan staan er alleen geen labels.
Future<void> laadSoorten() async {
  try {
    final f = _bestand;
    if (f == null || !await f.exists()) return;
    final j = jsonDecode(await f.readAsString());
    if (j is! Map) return;
    for (final e in j.entries) {
      final v = e.value;
      final s = kopiesoortUit(v is Map ? v['s'] : null);
      if (s == null) continue;
      _soorten['${e.key}'] = (soort: s, gekozen: v is Map && v['g'] == true);
    }
    soortUitgave.value++;
  } catch (e) {
    debugPrint('soorten.json onleesbaar: $e');
  }
}

Timer? _bewaarKlok;

/// Bewaren, gebundeld: een album dat binnenkomt zijn twaalf landingen achter elkaar.
void _bewaarStraks() {
  if (_bestand == null) return;
  _bewaarKlok?.cancel();
  _bewaarKlok = Timer(const Duration(seconds: 2), () => unawaited(bewaarSoortenNu()));
}

@visibleForTesting
Future<void> bewaarSoortenNu() async {
  _bewaarKlok?.cancel();
  _bewaarKlok = null;
  try {
    final f = _bestand;
    if (f == null) return;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      for (final e in _soorten.entries) e.key: {'s': e.value.soort.naam, if (e.value.gekozen) 'g': true},
    }));
    await tmp.rename(f.path);
  } catch (e) {
    debugPrint('soorten.json niet te bewaren: $e');
  }
}

/// De soort van het nummer op [pad], of null (een ouder nummer, of geen van de drie).
SoortInfo? soortVoor(String pad) {
  final k = _sleutel(pad);
  return _soorten[k] ?? _vanPc[k];
}

/// Alles wat soorten.json weet, als kopie: pad (in kleine letters, behalve op Linux: [_sleutel]) → soort.
Map<String, SoortInfo> alleSoorten() => Map.of(_soorten);

/// Wat er net op [pad] landde. [soort] null wist: een nieuwe kopie zonder soort erft die van de vorige niet.
/// [gekozen]: je koos deze soort zelf. Een automatische landing van dezelfde soort laat een eigen keuze staan.
void zetSoort(String pad, Kopiesoort? soort, {bool gekozen = false}) {
  final k = _sleutel(pad);
  final oud = _soorten[k];
  if (soort == null) {
    if (_soorten.remove(k) == null) return;
  } else {
    final nieuw = (soort: soort, gekozen: gekozen || (oud?.gekozen == true && oud?.soort == soort));
    if (oud == nieuw) return;
    _soorten[k] = nieuw;
  }
  soortUitgave.value++;
  _bewaarStraks();
}

/// Het bestand is verplaatst: de soort verhuist mee (zoals [herNoemVasteKeuze]).
void herNoemSoort(String van, String naar) {
  final s = _soorten.remove(_sleutel(van));
  if (s == null) return;
  _soorten[_sleutel(naar)] = s;
  soortUitgave.value++;
  _bewaarStraks();
}

/// Uit de catalogus van de pc. Null wist.
void zetSoortVanPc(String pad, SoortInfo? info) {
  final k = _sleutel(pad);
  final oud = _vanPc[k];
  if (info == null) {
    if (_vanPc.remove(k) != null) soortUitgave.value++;
    return;
  }
  if (oud == info) return;
  _vanPc[k] = info;
  soortUitgave.value++;
}

/// Mag een automatische opwaardering van [pad] naar een kopie van soort [nieuw]? Ja, tenzij je zelf een soort koos:
/// dan alleen binnen die soort (Saber, 25-10-2026: koos cd → een betere cd mag, nooit vanzelf vinyl).
bool magVanzelf(String pad, Kopiesoort? nieuw) {
  final i = soortVoor(pad);
  if (i == null || !i.gekozen) return true;
  return nieuw == i.soort;
}

/// De soort die je zelf koos voor [pad], of null.
Kopiesoort? gekozenSoort(String pad) {
  final i = soortVoor(pad);
  return i != null && i.gekozen ? i.soort : null;
}

@visibleForTesting
void resetSoortenVoorToets() {
  _bewaarKlok?.cancel();
  _bewaarKlok = null;
  _soorten.clear();
  _vanPc.clear();
}
