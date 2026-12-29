/// Een kopie die binnenkomt: vervangt hij het nummer, of is hij een ANDERE versie ervan (versies.dart)?
///
/// Saber, 26-10-2026: *"Behoud ik alles e, cd, studio, en vinyl"*. Tot nu toe kende de app maar twee uitkomsten: bewezen
/// beter → vervangen (de vorige naar `_dubbel`), anders weggooien. Vandaag vervingen torrents zo minstens zeven cd-kopieën
/// door vinylrips — de cd's staan in `_dubbel`. Nu een derde: dezelfde opname in een andere soort of persing blijft,
/// in zijn eigen map naast het album.
///
/// * **Dezelfde versie** (twee cd-rips, twee vinylrips — welke persing ook): zoals altijd, de bewezen betere wint.
///   Per nummer hoogstens één studio, één cd en één vinyl (Saber, 27-10-2026: "enkel studio, cd of vinyl drie
///   soorten"); wat er al dubbel lag, ruimt [eenPerSoort] op.
/// * **Een andere versie, lager in de volgorde** (studio > cd > vinyl): bewaard als versie; het nummer blijft.
/// * **Een andere versie, hoger in de volgorde** (een echte studiokopie voor je cd): het nummer gaat opzij als versie
///   ("Spice (cd)"), de nieuwe neemt zijn plek in. Alleen als hij ook bewezen beter is — anders wordt hij gewoon een
///   versie, en blijft wat je had.
/// * **Al een versie van die soort**: de bewezen betere van die twee blijft.
///
/// Dat het DEZELFDE OPNAME is, beslist de vingerafdruk bij de aanroeper; hier wordt alleen nog gesorteerd.
library;

import 'dart:io';

import 'adem.dart';
import 'album_facts.dart' show kSidecarName;
import 'audioformaten.dart' show isVerliesvrij, soortVan;
import 'draaitafel.dart';
import 'draaitafel_meter.dart';
import 'echtheid.dart' show Bandbreedte, Echtheidsoordeel, waarom;
import 'echtheid_meter.dart' show leesStreaminfo;
import 'echtheid_oordelen.dart' show bewezenNep, gemeten, onthoudOordeel;
import 'flac_tags.dart' show readFlacRawFields, readFlacTags;
import 'integriteit.dart' show bekendKapot;
import 'keuring.dart' show muurBewezenDoor, muurBewijsZin;
import 'kopiesoort.dart';
import 'nultoets.dart';
import 'nultoets_meter.dart';
import 'organize.dart';
import 'soort_rechtzetting.dart' show Rechtzetting, rechtzetSleutel;
import 'versies.dart';
import 'vinyl.dart' show isVinylRip, officieleBronUitTags, tidalDownloadUitTags, vinylUitTags, youtubeDownloadUitTags;
import 'vinylspoor.dart';

enum Versiebesluit {
  /// Dezelfde versie als het nummer (of iets zonder soort): vervangen of weggooien, zoals altijd.
  gewoon,

  /// Bewaren als nieuwe versie; het nummer blijft.
  nieuweVersie,

  /// Dezelfde versie als een versie die er al is: de bewezen betere van die twee blijft.
  vervangVersie,

  /// Het nummer gaat opzij als versie; de nieuwe wordt het nummer.
  ankerOpzij,
}

/// Wat er met een binnenkomer van [soort] en [persing] gebeurt naast een nummer van [ankerSoort] en [ankerPersing] met
/// [bestaande] versies. Zonder soort aan een van beide kanten (verliesgevend, 16/48): [Versiebesluit.gewoon].
///
/// [ankerSchoonZonderSoort]: het nummer is verliesvrij en gezond, maar zonder soort (16/48, AIFF, WavPack). Een cd die
/// erbij komt en niet bewezen beter is, blijft dan als versie — Saber, 05-11-2026: *"de cd kwaliteit mag zoiezo
/// blijven"*; tot dan ging hij weg ("niet bewezen beter").
({Versiebesluit besluit, Versie? vervangt}) versiebesluit({
  required Kopiesoort? soort,
  required String persing,
  required Kopiesoort? ankerSoort,
  required String ankerPersing,
  List<Versie> bestaande = const [],
  bool ankerSchoonZonderSoort = false,
}) {
  if (soort == Kopiesoort.cd && ankerSoort == null && ankerSchoonZonderSoort) {
    for (final v in bestaande) {
      if (zelfdeVersie(Kopiesoort.cd, persing, v.soort, v.persing)) return (besluit: Versiebesluit.vervangVersie, vervangt: v);
    }
    return (besluit: Versiebesluit.nieuweVersie, vervangt: null);
  }
  if (soort == null || ankerSoort == null) return (besluit: Versiebesluit.gewoon, vervangt: null);
  if (zelfdeVersie(soort, persing, ankerSoort, ankerPersing)) return (besluit: Versiebesluit.gewoon, vervangt: null);
  for (final v in bestaande) {
    if (zelfdeVersie(soort, persing, v.soort, v.persing)) return (besluit: Versiebesluit.vervangVersie, vervangt: v);
  }
  return (
    besluit: soortRang(soort) < soortRang(ankerSoort) ? Versiebesluit.ankerOpzij : Versiebesluit.nieuweVersie,
    vervangt: null,
  );
}

/// Alles wat het opbergen als versie nodig heeft.
class Versieplan {
  const Versieplan({
    required this.besluit,
    required this.anker,
    required this.soort,
    required this.persing,
    required this.bron,
    required this.ankerSoort,
    required this.ankerPersing,
    this.vervangt,
  });

  final Versiebesluit besluit;

  /// Het nummer in de bibliotheek.
  final String anker;

  /// Wat de binnenkomer is.
  final Kopiesoort? soort;
  final String persing;

  /// Waar hij vandaan kwam (het pad bij de uploader, in de torrent, "TIDAL …").
  final String bron;
  final Kopiesoort? ankerSoort;
  final String ankerPersing;

  /// Bij [Versiebesluit.vervangVersie]: de versie die hij misschien vervangt.
  final Versie? vervangt;

  bool get isVersie => besluit != Versiebesluit.gewoon;

  /// Dezelfde soort en persing, maar met een ander besluit (een studiokopie die niet bewezen beter is wordt een versie
  /// in plaats van het nummer).
  Versieplan als(Versiebesluit b) => Versieplan(
      besluit: b,
      anker: anker,
      soort: soort,
      persing: persing,
      bron: bron,
      ankerSoort: ankerSoort,
      ankerPersing: ankerPersing,
      vervangt: vervangt);
}

/// De soort van het bestand op [pad], uit [bronpad] en zijn kop (kopiesoort.dart), zoals de echtheidsmeter hem laat
/// staan ([echteSoort]).
///
/// [metMeter] uit: alleen wat de kop en de tags beweren. Voor het vinylspoor ([merkVinylspoor]): een vinylrip op 44,1
/// kHz draagt de muur van zijn omzetter, en de meter noemt dat "vermoedelijk" — dan bleef er van de studio die hij
/// beweert niets over om op groefruis na te kijken.
Kopiesoort? soortVanBestand(String pad, String bronpad, {bool metMeter = true}) {
  try {
    final f = File(pad);
    final kop = readFlacTags(f);
    var soort = kopiesoortVan(
        bronpad: bronpad,
        bits: kop?.bitsPerSample ?? 0,
        hz: kop?.sampleRate ?? 0,
        verliesvrij: isVerliesvrij(soortVan(pad)));
    final velden = kop == null ? const <String, String>{} : readFlacRawFields(f);
    // Van YouTube gedownload: lossy in een FLAC-jas, geen soort — geen vinyl, geen studio, geen versie
    // ([youtubeDownloadUitTags]; Saber, 03-12-2026: "YouTube = nep"). Ook zonder meter: dan beslist de keuring.
    if (youtubeDownloadUitTags(velden)) return null;
    if (tidalDownloadUitTags(velden)) {
      // Van TIDAL gedownload: nooit vinyl, ook niet als zijn map of MEDIA dat zegt ([tidalDownloadUitTags]).
      if (soort == Kopiesoort.vinyl) soort = digitaleSoort(pad);
    } else if (soort != null && soort != Kopiesoort.vinyl && vinylUitTags(velden)) {
      // Een vinylrip zonder teken in zijn pad: vaak staat het in zijn tags (MEDIA=Vinyl, het element in COMMENT).
      soort = Kopiesoort.vinyl;
    }
    return metMeter ? echteSoort(soort, gemeten(pad)) : soort;
  } catch (_) {
    return null;
  }
}

/// Is [pad] (van [soort]) een tweeling van [ander] (van [anderSoort]): dezelfde rip onder een ander etiket?
///
/// Gemeten 27-10-2026: de blijvende jacht haalde bij floresnico een "studio" 32/384 van Cutting Crew die de vinylrip van
/// Dymokust bleek — zonder zijn COMMENT-tag, en tot op het sample even lang als je vinylversie — en bij valentinchpx een
/// "studio" Voyager die bit voor bit je vinyl LP 2021 was. Allebei werden ze het nummer, en je cd ging opzij.
///
/// Dezelfde bemonstering, kanalen en diepte, tot op het sample dezelfde lengte, en dan nog: dezelfde controlesom van de
/// samples, of een van beide is vinyl. Dat laatste omdat een vinylrip nooit toevallig even lang is als iets anders. Een
/// studiokopie in 24/44,1 en de cd van dezelfde master zijn dat wél (25 paren in de bibliotheek) — maar die verschillen
/// in diepte, en twee digitale kopieën met dezelfde lengte en diepte zijn alleen bij een gelijke controlesom één rip.
bool isTweeling(String pad, Kopiesoort? soort, String ander, Kopiesoort? anderSoort) {
  final a = leesStreaminfo(pad), b = leesStreaminfo(ander);
  if (a == null || b == null || a.totaal <= 0) return false;
  if (a.sr != b.sr || a.kanalen != b.kanalen || a.bps != b.bps || a.totaal != b.totaal) return false;
  const leeg = '00000000000000000000000000000000';
  if (a.md5 != leeg && a.md5 == b.md5) return true;
  return soort == Kopiesoort.vinyl || anderSoort == Kopiesoort.vinyl;
}

/// Is [pad] volgens de nultoets (nultoets.dart) [ander] zelf: bewerkt — verzet in volume, of door iets gehaald — of als
/// gedecodeerde stream? Dan is hij geen eigen soort maar een slechtere kopie van [ander], net als een [isTweeling].
///
/// Gemeten 27-10-2026: Sabers "studio" D'Eux 01 was zijn cd, 0,83 dB verzet; Destin en Le Ballet lagen precies 1024
/// monsters achter zijn cd, Like Glue en Get Busy (Sean Paul) 2112. Allemaal "studio · 24/44.1".
bool isNulTweeling(String pad, String ander) {
  final u = nultoetsUitslag(pad, ander);
  return u == Nuluitkomst.bewerkt || u == Nuluitkomst.lossy;
}

/// [a] en [b] door de nultoets, als de diepte tussen hen zou beslissen: dezelfde klasse, en één van de twee met meer dan
/// 16 bits in gebruik ([Kwaliteit.diep]). Wat al gemeten is, wordt gelezen; anders meet [meetNultoets] (alleen op de pc).
/// Null: niets te meten, of niet te meten.
Future<({String diep, String plat, Nuluitkomst uitkomst})?> nultoetsTussen(String a, String b,
    {void Function(String regel)? log}) async {
  final ka = kwaliteitVan(File(a)), kb = kwaliteitVan(File(b));
  if (ka.diep == kb.diep || ka.klasse != kb.klasse) return null;
  final diep = ka.diep ? a : b, plat = ka.diep ? b : a;
  final al = nultoetsUitslag(diep, plat);
  if (al != null) return (diep: diep, plat: plat, uitkomst: al);
  final meet = meetNultoets;
  if (meet == null) return null;
  final o = await meet(diep, plat);
  if (o == null) return null;
  onthoudNultoets(diep, plat, o.uitkomst);
  log?.call('nultoets "${_naam(diep)}" tegen "${_naam(_map(plat))}": ${nulZin(o)}');
  if (o.uitkomst == Nuluitkomst.lossy) await _bewijs(diep, nulZin(o));
  return (diep: diep, plat: plat, uitkomst: o.uitkomst);
}

/// [pad] is bewezen afgekapt door een andere kopie: zo in het oordeel ([Echtheidsoordeel.bewezenDoor]). Niets als het
/// al nep was of nooit gemeten.
Future<bool> _bewijs(String pad, String bewijs) async {
  final o = gemeten(pad);
  if (o == null || o.isNep) return false;
  await onthoudOordeel(pad, o.bewezenDoor(bewijs));
  return true;
}

/// Hoe een kopie heet in een bewijs: "cd", "studio", "vinyl", of "andere kopie".
String _wieIs(String pad) => soortVoor(pad)?.soort.naam ?? versies.groep(pad)?.soort?.naam ?? 'andere kopie';

/// Het kopiebewijs ([muurBewezenDoor]) tussen [pad] en elk van [anderen], in beide richtingen: bewijst een andere kopie
/// van dezelfde opname dat een muur niet in de master zat, dan wordt die kopie afgekapt genoteerd. Geeft het aantal
/// nieuwe bewijzen.
Future<int> merkKopiebewijs(String pad, Iterable<String> anderen, {void Function(String regel)? log}) async {
  var n = 0;
  for (final ander in anderen) {
    if (ander.toLowerCase() == pad.toLowerCase()) continue;
    for (final (a, b) in [(pad, ander), (ander, pad)]) {
      final oa = gemeten(a), ob = gemeten(b);
      if (oa == null || oa.isNep || !muurBewezenDoor(oa, ob)) continue;
      final zin = muurBewijsZin(ob!, _wieIs(b));
      if (await _bewijs(a, zin)) {
        n++;
        log?.call('kopiebewijs "${_naam(a)}" (${_naam(_map(a))}): ${waarom(gemeten(a)!)}');
      }
    }
  }
  return n;
}

/// Vóór de keuring: [kandidaat] door de nultoets tegen het nummer [anker] en elke versie ervan ([nultoetsTussen]), en
/// het kopiebewijs ([merkKopiebewijs]) in beide richtingen. Zonder dit telt zijn diepte nergens en ziet niets dat een muur
/// bewezen is — de keuring meet zelf niet ([firstIsBetter] is synchroon).
Future<void> bereidNultoets(String kandidaat, String anker, {void Function(String regel)? log}) async {
  final k = kandidaat.toLowerCase();
  final anderen = [
    for (final ander in {anker, for (final v in versies.versiesVan(anker)) v.pad})
      if (ander.toLowerCase() != k && File(ander).existsSync()) ander,
  ];
  for (final ander in anderen) {
    await nultoetsTussen(kandidaat, ander, log: log);
  }
  await merkKopiebewijs(kandidaat, anderen, log: log);
}

/// Wat een kopie is die zich vinyl noemde maar digitaal bleek ([isDigitaleVinyl]): in 24 bit studio, anders cd. Saber,
/// 25-10-2026: *"Studio = alles 24-bit digitaal"*, *"Cd = elke digitale 16/44,1"*. Als cd geteld won zo'n 24/96 op zijn
/// diepte van je cd, en die ging naar _dubbel (Bruno Mars — Locked out of Heaven, 05-11-2026).
Kopiesoort digitaleSoort(String pad) =>
    (readFlacTags(File(pad))?.bitsPerSample ?? 0) >= 24 ? Kopiesoort.studio : Kopiesoort.cd;

/// Het bewijs dat [pad] [soort] is ([soortBewijs]), met wat er over het bestand bekend is: zijn oordeel, zijn kop, een
/// officiële bron ([bron] "TIDAL …", of de tags: [officieleBronUitTags]), de nultoets tegen elk van [cds] (je cd is deze
/// kopie, afgerond) en zijn stilte ([stilte], anders wat de stiltemeter al weet: [bekendeStilte]). Bij vinyl ook of het
/// nummer op vinyl bestaat ([opVinyl], anders wat Discogs al zei: [vinylVolgensDiscogs]).
Soortbewijs soortbewijsVoor(String pad, Kopiesoort soort,
    {String bron = '', Iterable<String> cds = const [], Stilte? stilte, bool? opVinyl}) {
  if (soort == Kopiesoort.cd) return soortBewijs(soort, null, kopHz: 0, kopBits: 0);
  final f = File(pad);
  if (soort == Kopiesoort.vinyl) opVinyl ??= _opVinylVolgensTags(f);
  final kop = readFlacTags(f);
  final o = gemeten(pad);
  var officieel = false, nulBron = false, nulOngemeten = false;
  // Alleen waar het iets uitmaakt: een studio tot 48 kHz, gemeten en zonder twijfel (zie [soortBewijs]).
  if (soort == Kopiesoort.studio && (kop?.sampleRate ?? 0) <= 48000 && o != null && !o.isNep && !o.isVermoedelijk) {
    officieel = bron.startsWith('TIDAL ') || officieleBronUitTags(readFlacRawFields(f));
    if (!officieel) {
      final tegen = [for (final c in cds) if (c.toLowerCase() != pad.toLowerCase()) c];
      nulBron = tegen.any((c) => nultoetsUitslag(pad, c) == Nuluitkomst.bron);
      // Een cd waar de nultoets op had moeten draaien ([nultoetsTussen]: de diepte beslist), zonder uitslag: geen meter,
      // of de meting mislukte. Dat is wachten, geen nee.
      nulOngemeten = !nulBron && tegen.any((c) => nultoetsUitslag(pad, c) == null && _nultoetsBeslist(pad, c));
    }
  }
  return soortBewijs(soort, o,
      kopHz: kop?.sampleRate ?? 0,
      kopBits: kop?.bitsPerSample ?? 0,
      officieel: officieel,
      nultoetsBron: nulBron,
      nultoetsOngemeten: nulOngemeten,
      stilste: (stilte ?? bekendeStilte?.call(pad))?.stilste,
      opVinyl: opVinyl,
      draai: soort == Kopiesoort.vinyl ? bekendeDraai?.call(pad) : null);
}

/// Bestaat het nummer [titel] van [artiest] op vinyl, volgens wat Discogs al zei (vinyl_bestaan.dart)? Zonder te vragen:
/// de opruiming bij de start wacht niet op het net. Gezet door main.dart op de pc; null (een toets, een toestel): niet te
/// zeggen, en dan beslist het plaatspoor alleen ([soortBewijs]).
bool? Function(String artiest, String titel)? vinylVolgensDiscogs;

/// [vinylVolgensDiscogs] voor het bestand [f], met zijn eigen artiest en titel (de tags die het opbergen schreef).
bool? _opVinylVolgensTags(File f) {
  final vraag = vinylVolgensDiscogs;
  if (vraag == null) return null;
  final t = readFlacRawFields(f);
  final artiest = t['artist']?.trim() ?? '', titel = t['title']?.trim() ?? '';
  if (artiest.isEmpty || titel.isEmpty) return null;
  return vraag(artiest, titel);
}

/// Zou de nultoets tussen [diep] en [plat] draaien ([nultoetsTussen])? Dezelfde klasse, en alleen [diep] met meer dan 16
/// bits in gebruik.
bool _nultoetsBeslist(String diep, String plat) {
  final kd = kwaliteitVan(File(diep)), kp = kwaliteitVan(File(plat));
  return kd.diep && !kp.diep && kd.klasse == kp.klasse;
}

/// [claim] (wat de kopie op [pad] zegt te zijn) zoals het bewijs hem laat staan ([soortbewijsVoor]): een bewezen of nog niet
/// gemeten studio of vinyl blijft wat hij is; een onbewezen telt als cd (Saber, 04-12-2026: zonder cd *"blijft hij als
/// cd-kopie staan, zonder het label studio/vinyl"*) — tenzij hij uit een mp3 komt ([Bandbreedte.afgekapt]): die heeft geen
/// soort, net als bij [echteSoort]. Een "vinyl" zonder plaatspoor die digitaal een studio is (24 bit), is studio als dat
/// bewezen is of nog niet gemeten (dan beslist de meter straks); anders cd.
Kopiesoort? bewezenSoortVoor(String pad, Kopiesoort? claim,
    {String bron = '', Iterable<String> cds = const [], Stilte? stilte}) {
  if (claim != Kopiesoort.studio && claim != Kopiesoort.vinyl) return claim;
  final b = soortbewijsVoor(pad, claim!, bron: bron, cds: cds, stilte: stilte);
  if (b.stand != Bewijsstand.onbewezen) return claim;
  if (gemeten(pad)?.band == Bandbreedte.afgekapt) return null;
  if (claim == Kopiesoort.vinyl &&
      digitaleSoort(pad) == Kopiesoort.studio &&
      soortbewijsVoor(pad, Kopiesoort.studio, bron: bron, cds: cds).stand != Bewijsstand.onbewezen) {
    return Kopiesoort.studio;
  }
  return Kopiesoort.cd;
}

/// De schone cd's ([isSchoneCd]) van het nummer [anker] (met [ankerSoort]): het nummer zelf en elke versie. [extra]: een
/// binnenkomer die er nog niet bij hoort.
List<String> schoneCdsVan(String anker, Kopiesoort? ankerSoort, {String? extra}) => [
      if (isSchoneCd(anker, ankerSoort)) anker,
      for (final v in versies.versiesVan(anker))
        if (isSchoneCd(v.pad, v.soort)) v.pad,
      if (extra != null && isSchoneCd(extra, digitaleSoort(extra))) extra,
    ];

/// Niet bewezen stuk: geen afgekapte band (uit een mp3), geen fout in de controlesom, en geen mislukte decodeerproef.
/// Wat niet gemeten is, is gezond — net als bij [bewezenNep].
bool isGezond(String pad) {
  final o = gemeten(pad);
  if (o != null && (o.band == Bandbreedte.afgekapt || o.isKapot)) return false;
  return !bekendKapot(pad);
}

/// Een schone cd: een verliesvrije 16/44,1 die als cd geldt (geen vinylrip die naar 16 bit ging) en gezond is
/// ([isGezond]). Saber, 05-11-2026: *"de cd kwaliteit mag zoiezo blijven, uitgenomen als die wordt afgekapt"*.
bool isSchoneCd(String pad, Kopiesoort? soort) {
  if (soort != Kopiesoort.cd || !File(pad).existsSync() || !isVerliesvrij(soortVan(pad))) return false;
  final kop = readFlacTags(File(pad));
  if (kop != null && (kop.bitsPerSample != 16 || kop.sampleRate != 44100)) return false;
  return isGezond(pad);
}

/// Heeft het nummer [anker] een schone cd ([isSchoneCd]) — het nummer zelf of een van zijn versies? Dan hoeft de cd-jacht
/// er niet voor te zoeken.
bool heeftSchoneCd(String anker) {
  final ruw = soortVoor(anker)?.soort ?? versies.groep(anker)?.soort ?? soortVanBestand(anker, anker, metMeter: false);
  if (isSchoneCd(anker, ruw)) return true;
  for (final v in versies.versiesVan(anker)) {
    if (isSchoneCd(v.pad, v.soort)) return true;
  }
  return false;
}

/// De kopie van [anker] die vaststaat als digitaal — de cd, het nummer zelf of een versie — of null.
String? digitaleReferentie(String anker) {
  final ankerSoort = soortVoor(anker)?.soort ?? versies.groep(anker)?.soort ?? soortVanBestand(anker, anker);
  if (ankerSoort == Kopiesoort.cd) return anker;
  for (final v in versies.versiesVan(anker)) {
    if (v.soort == Kopiesoort.cd && File(v.pad).existsSync()) return v.pad;
  }
  return null;
}

/// De kopieën van [anker] die digitaal heten: eerst de cd ([digitaleReferentie]), dan de studio — het nummer zelf of een
/// versie. Voor de terugregel ([isDigitaleVinyl]): een "vinyl" die net als een van hen digitaal stil wordt en precies
/// even snel draait, is een digitale kopie. Of zo'n kopie echt digitaal is, zegt haar eigen stilte (de terugregel eist
/// dat ze onder [kDigitaalStil] zakt): een plaat die als studio binnenkwam, houdt groefruis.
///
/// Saber, 01-12-2026 (c): tot dan alleen tegen de cd — maar een "vinyl" kan ook je studio zijn (Janet Jackson — "What
/// Have You Done for Me Lately": 0 ppm tegen de studio, en de cd was een andere master).
List<({String pad, Kopiesoort soort})> digitaleReferenties(String anker) {
  final cd = digitaleReferentie(anker);
  final ankerSoort = soortVoor(anker)?.soort ?? versies.groep(anker)?.soort ?? soortVanBestand(anker, anker);
  return [
    if (cd != null) (pad: cd, soort: Kopiesoort.cd),
    if (ankerSoort == Kopiesoort.studio) (pad: anker, soort: Kopiesoort.studio),
    for (final v in versies.versiesVan(anker))
      if (v.soort == Kopiesoort.studio && File(v.pad).existsSync()) (pad: v.pad, soort: Kopiesoort.studio),
  ];
}

/// De draaitafelproef op [kandidaat] ([soort], volgens pad en tags) naast de cd van [anker]: een "vinyl" zonder golf heet
/// voortaan wat hij digitaal is, een "studio" met golf heet vinyl. Waar als de soort zo veranderde, onwaar als de proef
/// hem bevestigde, null als ze niets te zeggen heeft. Niet tegen je studio: die kan zelf van een plaat komen. En een
/// studio van een officiële winkel wordt niet gemeten: die komt van geen plaat.
Future<bool?> _merkDraai(
    String kandidaat, String anker, String bronpad, Kopiesoort? soort, void Function(String regel)? log) async {
  final proef = draaiVan;
  if (proef == null || (soort != Kopiesoort.vinyl && soort != Kopiesoort.studio)) return null;
  final cd = digitaleReferentie(anker);
  if (cd == null || cd.toLowerCase() == kandidaat.toLowerCase()) return null;
  if (soort == Kopiesoort.studio &&
      (bronpad.startsWith('TIDAL ') || officieleBronUitTags(readFlacRawFields(File(kandidaat))))) {
    return null;
  }
  final d = await proef(cd, kandidaat);
  if (d == null) return null;
  if (soort == Kopiesoort.vinyl) {
    if (d.soort == Draaisoort.plaat) {
      log?.call('   vinyl bewezen: ${draaiZin(d)}');
      return false;
    }
    final s = digitaleSoort(kandidaat);
    zetSoort(kandidaat, s);
    log?.call('   noemt zich vinyl, maar is van geen plaat — ${draaiZin(d)}: telt als ${s.naam}');
    return true;
  }
  if (d.soort != Draaisoort.plaat) return null;
  zetSoort(kandidaat, Kopiesoort.vinyl);
  log?.call('   noemt zich studio, maar komt ${draaiZin(d)} — telt als vinyl');
  return true;
}

/// Het vinylspoor bij binnenkomst ([klinktAlsVinyl]): is [kandidaat] studio volgens pad ([bronpad]) en tags, maar houdt
/// hij groefruis waar je cd van [anker] stil wordt, dan wordt hij als vinyl genoteerd — [versieplanVoor] neemt dat over.
/// En andersom ([isDigitaleVinyl]): noemt hij zich vinyl maar is hij digitaal, dan wordt hij als cd genoteerd. Waar als
/// de soort zo veranderde. Zonder meter ([stilteVan], voor vinyl ook [uitlijningVan]) of zonder cd: niets.
///
/// Eerst de draaitafelproef naast je cd ([draaiVan]; Saber, 26-12-2026): alleen de golf van een draaitafel maakt vinyl.
/// Is ze niet te doen (geen cd, een andere mix), dan het vinylspoor zoals voordien.
Future<bool> merkVinylspoor(String kandidaat, String anker, String bronpad, {void Function(String regel)? log}) async {
  final meet = stilteVan;
  if (meet == null) return false;
  final soort = soortVoor(kandidaat)?.soort ?? soortVanBestand(kandidaat, bronpad, metMeter: false);
  if (await _merkDraai(kandidaat, anker, bronpad, soort, log) case final veranderd?) return veranderd;
  final lijn = uitlijningVan;
  if (soort != Kopiesoort.studio && (soort != Kopiesoort.vinyl || lijn == null)) return false;
  if (soort == Kopiesoort.vinyl) {
    // Tegen elke digitale kopie van het nummer: je cd, en sinds 01-12-2026 ook je studio ([digitaleReferenties]).
    final refs = [
      for (final r in digitaleReferenties(anker))
        if (r.pad.toLowerCase() != kandidaat.toLowerCase()) r,
    ];
    // Ook zonder digitale kopie ernaast: zijn stilte is het bewijs dat hij een plaat is ([soortBewijs], 04-12-2026), en
    // [versieplanVoor] leest die straks zonder te meten ([bekendeStilte]).
    final k = await meet(kandidaat);
    if (refs.isEmpty) return false;
    if (k == null || k.stilste >= kDigitaalStil) return false;
    for (final r in refs) {
      final ref = await meet(r.pad);
      if (ref == null || ref.stilste >= kDigitaalStil) continue;
      final u = await lijn!(r.pad, kandidaat);
      if (u == null || !isDigitaleVinyl(k, ref, u)) continue;
      final s = digitaleSoort(kandidaat);
      zetSoort(kandidaat, s);
      log?.call('   noemt zich vinyl, maar is digitaal: precies even snel als je ${r.soort.naam} en stil op '
          '${k.stilste.toStringAsFixed(0)} dB — telt als ${s.naam}');
      return true;
    }
    return false;
  }
  final cd = digitaleReferentie(anker);
  if (cd == null) return false;
  final ref = await meet(cd);
  if (ref == null || ref.stilste >= kDigitaalStil) return false;
  final k = await meet(kandidaat);
  if (k == null) return false;
  if (!klinktAlsVinyl(k, ref)) return false;
  zetSoort(kandidaat, Kopiesoort.vinyl);
  log?.call('   klinkt als vinyl: groefruis op ${k.stilste.toStringAsFixed(0)} dB waar je cd stil wordt '
      '(${ref.stilste.toStringAsFixed(0)} dB) — telt als vinyl');
  return true;
}

/// Wat [nieuw] (net binnen, van [bronpad]) is tegenover het nummer [anker]: zijn soort en persing, die van het nummer
/// (soorten.json, het register, en anders de kop), en het besluit.
Versieplan versieplanVoor(File nieuw, String anker, String bronpad) {
  // Wat er al over hem bekend is (een kopie die in _dubbel belandde, nam zijn soort mee), anders zijn kop en waar hij
  // vandaan kwam — zoals de meter hem laat staan ([echteSoort]).
  var soort = echteSoort(soortVoor(nieuw.path)?.soort ?? soortVanBestand(nieuw.path, bronpad), gemeten(nieuw.path));
  // Een 24-bitkopie is nooit je cd (Saber, 25-10-2026: "Cd = elke digitale 16/44,1"; studio = alles 24 bit digitaal).
  // Bruno Mars — Locked out of Heaven, 05-11-2026: een 24/96 die zich vinyl noemde maar digitaal bleek, werd als cd
  // geteld, won op zijn diepte van je cd — en die ging naar _dubbel.
  if (soort == Kopiesoort.cd && (readFlacTags(nieuw)?.bitsPerSample ?? 0) >= 24) {
    soort = echteSoort(Kopiesoort.studio, gemeten(nieuw.path));
  }
  final g = versies.groep(anker);
  final ruw = soortVoor(anker)?.soort ?? g?.soort ?? soortVanBestand(anker, anker, metMeter: false);
  // Wat hij zegt te zijn, voor [isTweeling]: een vinylrip is nooit toevallig even lang als iets anders.
  final claim = soort;
  // Enkel echt (Saber, 04-12-2026): studio en vinyl alleen als het BEWEZEN is ([soortBewijs]); anders telt hij als cd, en
  // naast een cd beslist dan de keuring — die laat een onbewezen kop verliezen van je cd ([Kwaliteit.onbewezen]).
  soort = bewezenSoortVoor(nieuw.path, soort, bron: bronpad, cds: schoneCdsVan(anker, ruw));
  var persing = soort == null ? '' : persingUit(bronpad, soort: soort);
  // Het nummer evengoed: een onbewezen studio of vinyl is een cd-kopie — en komt er een echte cd binnen, dan beslist de
  // keuring tussen die twee, en wint de cd (nultoets tegen de binnenkomer: [bereidNultoets] liep al).
  final ankerSoort = bewezenSoortVoor(anker, ankerSoortGemeten(ruw, gemeten(anker)),
      cds: schoneCdsVan(anker, ruw, extra: nieuw.path));
  final ankerPersing = g?.persing ?? '';
  final bestaande = versies.versiesVan(anker);
  // Een tweeling van het nummer of van een versie IS die, met haar soort en persing ([isTweeling]): dan beslist de
  // keuring binnen die soort, en verliest hij — want hij is niet beter dan zichzelf. Zo ook wat de nultoets als die
  // kopie zag, bewerkt of gedecodeerd ([isNulTweeling]).
  var tweeling = false;
  if (isTweeling(nieuw.path, claim, anker, ankerSoort) || isNulTweeling(nieuw.path, anker)) {
    soort = ankerSoort;
    persing = ankerPersing;
    tweeling = true;
  } else {
    for (final v in bestaande) {
      if (!isTweeling(nieuw.path, claim, v.pad, v.soort) && !isNulTweeling(nieuw.path, v.pad)) continue;
      soort = v.soort;
      persing = v.persing;
      tweeling = true;
      break;
    }
  }
  final b = versiebesluit(
      soort: soort,
      persing: persing,
      ankerSoort: ankerSoort,
      ankerPersing: ankerPersing,
      bestaande: bestaande,
      ankerSchoonZonderSoort: !tweeling &&
          ruw == null &&
          isVerliesvrij(soortVan(anker)) &&
          isGezond(anker) &&
          !firstIsBetter(nieuw, File(anker)));
  return Versieplan(
      besluit: b.besluit,
      anker: anker,
      soort: soort,
      persing: persing,
      bron: bronpad,
      ankerSoort: ankerSoort,
      ankerPersing: ankerPersing,
      vervangt: b.vervangt);
}

String _naam(String pad) => pad.split(RegExp(r'[\\/]')).last;
String _map(String pad) {
  final i = pad.lastIndexOf(RegExp(r'[\\/]'));
  return i < 0 ? '' : pad.substring(0, i);
}

String _stam(String naam) => naam.contains('.') ? naam.substring(0, naam.lastIndexOf('.')) : naam;
String _ext(String naam) => naam.contains('.') ? naam.substring(naam.lastIndexOf('.')) : '';

/// De albumnaam van een versie: "Spice (vinyl)" — zo is hij in Roon en in de map een eigen album (Saber, 26-10-2026: "een
/// eigen album per versie"), één per soort ([versieMap]). Een single (zonder album) houdt een lege albumtag.
Future<void> _zetVersieAlbum(String pad, String? album, Kopiesoort soort) async {
  try {
    if (album == null || album.trim().isEmpty) return;
    final naam = versieAlbumnaam(album, soort);
    await writeTagFields(File(pad), {'ALBUM': naam});
  } catch (_) {/* het bestand staat goed; alleen de albumnaam bleef die van het nummer */}
}

/// Is [pad] een nummer (geen versie) dat in een versiemap staat ("Spirit (cd)"), onder de map [onder] van de app?
bool staatScheef(String pad, String onder) {
  String gelijk(String p) => p.replaceAll('\\', '/').toLowerCase();
  final map = _map(pad);
  return map != zonderSoortAchtervoegsel(map) && gelijk(pad).startsWith('${gelijk(onder)}/') && !versies.isVersie(pad);
}

/// Een nummer (het anker van een groep) dat in een versiemap terechtkwam, terug naar zijn album: "30 (cd) (cd)\11 - To Be
/// Loved.flac" → "30\11 - To Be Loved.flac", met ALBUM "30" in plaats van "30 (cd)". Alleen als daar nog niets staat en
/// niets het bestand open heeft ([inGebruik]); het register, de soort en de metingen verhuizen mee ([verplaatsZonderKopie]).
/// Saber, 05-11-2026: *"gewoon 30, waarom die cd erachter? hoeft toch niet"*. Een lege versiemap gaat weg. Geeft het
/// aantal.
///
/// **Ook een nummer zonder versies** ([nummers], de bibliotheek; alleen onder [onder], de map van de app). Valt de studio
/// weg, dan wordt de cd het nummer ([Versieregister.ruimOp]) en is er geen groep meer — en dit liep alleen langs groepen.
/// Saber, 26-12-2026, bij Leona Lewis: *"bij sommige zet hij (CD) er bij, dan lijkt het dat ik dit album 2 keer heb ?"*;
/// die dag 29 nummers, 19 albums dubbel.
///
/// **Staat het liedje ook al in zijn album** (Satisfaction, Break Stuff: twee nummers, elk met eigen versies), dan wordt
/// het daar een versie van, met zijn versies erbij — alleen als [zelfdeOpname] het bewijst. Welke kopie van een soort
/// blijft, zegt [eenPerSoort]. Is het een andere opname (een andere mix van Satisfaction), dan staan ze naast elkaar in dat
/// album: "07 - … (2).flac". Valt het niet te zeggen, dan blijft alles staan.
///
/// [verhuisd] hoort van elk nummer waar het nu staat (of welk nummer het nu is): zijn id verandert mee met zijn pad, en
/// daar hangen je correcties, je tellingen en je lijsten aan.
Future<int> zetScheveAnkersRecht(
    {Iterable<String> nummers = const [],
    String? onder,
    Future<bool?> Function(String a, String b)? zelfdeOpname,
    Future<void> Function(String oud, String nieuw)? verhuisd,
    bool Function(String pad)? inGebruik,
    void Function(String regel)? log}) async {
  var n = 0;
  final sep = Platform.pathSeparator;
  // 3 minuten na de start, op de hoofddraad: per groep synchroon `existsSync` op een draaiende schijf (adem.dart).
  final adem = Ademhaling();
  final alle = {
    for (final g in versies.groepen) g.anker,
    if (onder != null)
      for (final p in nummers)
        if (staatScheef(p, onder)) p,
  };
  for (final anker in alle) {
    await adem.adem();
    final map = _map(anker);
    final i = map.lastIndexOf(RegExp(r'[\\/]'));
    if (i < 0) continue;
    final mapNaam = map.substring(i + 1);
    final basis = zonderSoortAchtervoegsel(mapNaam);
    if (basis == mapNaam || basis.trim().isEmpty) continue;
    final f = File(anker);
    if (!f.existsSync() || (inGebruik?.call(anker) ?? false)) continue;
    File inAlbum(String naam) => File('${map.substring(0, i)}$sep$basis$sep$naam');
    var doel = inAlbum(_naam(anker));
    if (doel.existsSync()) {
      final zelfde = versies.isVersie(doel.path) ? null : await zelfdeOpname?.call(doel.path, anker);
      if (zelfde == null) continue;
      if (!zelfde) {
        final vrij = vrijeNamen(_naam(anker)).map(inAlbum).where((v) => !v.existsSync()).firstOrNull;
        if (vrij == null) continue;
        doel = vrij;
      }
    }
    if (doel.existsSync()) {
      final soort = soortVoor(anker)?.soort ?? versies.groep(anker)?.soort ?? soortVanBestand(anker, anker);
      if (soort == null) continue;
      // Zonder uitlijning: die was gemeten naast het andere nummer.
      for (final v in versies.versiesVan(anker)) {
        versies.voegToe(doel.path, Versie(pad: v.pad, soort: v.soort, persing: v.persing, bron: v.bron, sindsMs: v.sindsMs));
      }
      versies.voegToe(doel.path, Versie(pad: anker, soort: soort, bron: 'was een tweede nummer'));
      await verhuisd?.call(anker, doel.path);
      n++;
      log?.call('"${_stam(_naam(anker))}": stond twee keer in je bibliotheek ("$basis" en "$mapNaam") — nu één nummer '
          'met versies');
      continue;
    }
    try {
      await doel.parent.create(recursive: true);
      final naar = await verplaatsZonderKopie(f, doel);
      if (naar == null) continue;
      await verhuisd?.call(anker, naar);
      final album = readTags(File(naar))?.album;
      if (album != null && zonderSoortAchtervoegsel(album) != album) {
        await writeTagFields(File(naar), {'ALBUM': zonderSoortAchtervoegsel(album)});
      }
      // Bleven alleen de albumgegevens van de app achter, dan gaan die mee (of weg, als het album ze al had).
      final zij = File('$map$sep$kSidecarName'), zijDoel = File('${doel.parent.path}$sep$kSidecarName');
      final over = Directory(map).existsSync() ? Directory(map).listSync() : const <FileSystemEntity>[];
      if (over.length == 1 && zij.existsSync() && !zijDoel.existsSync()) await verplaatsZonderKopie(zij, zijDoel);
      await pruneVacated(map, map.substring(0, i));
      n++;
      log?.call('"${_stam(_naam(anker))}": het nummer stond in "$mapNaam" — terug in "$basis"');
    } catch (e) {
      log?.call('"${_stam(_naam(anker))}": terugzetten naar "$basis" lukte niet ($e)');
    }
  }
  return n;
}

/// "Spice" → "Spice (vinyl)" ([_zetVersieAlbum]); "30 (cd)" → "30 (studio)", nooit "30 (cd) (studio)"
/// ([zonderSoortAchtervoegsel]).
String versieAlbumnaam(String album, Kopiesoort soort) => '${zonderSoortAchtervoegsel(album)} (${soort.naam})';

/// De albumnaam van het nummer op [pad], of null.
String? _albumVan(String pad) {
  try {
    final a = readTags(File(pad))?.album;
    return a == null || a.trim().isEmpty ? null : a;
  } catch (_) {
    return null;
  }
}

/// De albumnaam terug zoals die van het nummer (een anker dat opzij ging en terugkwam).
Future<void> _zetAlbumTerug(String pad, String? album) async {
  if (album == null || album.trim().isEmpty) return;
  try {
    await writeTagFields(File(pad), {'ALBUM': album});
  } catch (_) {}
}

/// Een vrije plek in de map van [doel]: "(2)", "(3)" erachter als er al iets staat.
File _vrij(File doel) {
  if (!doel.existsSync()) return doel;
  final map = _map(doel.path), naam = _naam(doel.path);
  for (var n = 2;; n++) {
    final f = File('$map${Platform.pathSeparator}${_stam(naam)} ($n)${_ext(naam)}');
    if (!f.existsSync()) return f;
  }
}

/// [src] als versie van [soort] aan het nummer [anker] hangen: in de map van zijn soort naast het album, onder de naam van
/// het nummer, en in het register. Alleen door hernoemen: zit [src] vast, dan null, en staat alles zoals het stond. Voor
/// een dubbel nummer dat een soort had die het blijvende nog niet had (dubbel_samen.dart).
Future<String?> hangVersieAan(File src, String anker, Kopiesoort soort,
    {String persing = '', String bron = '', Kopiesoort? ankerSoort, DateTime Function()? nu}) async {
  final map = versieMap(_map(anker), soort);
  final doel = _vrij(File('$map${Platform.pathSeparator}${_stam(_naam(anker))}${_ext(_naam(src.path))}'));
  await Directory(map).create(recursive: true);
  final at = await verplaatsZonderKopie(src, doel);
  if (at == null) {
    _ruimLegeMapOp(map);
    return null;
  }
  await _zetVersieAlbum(at, _albumVan(anker), soort);
  versies.voegToe(
      anker,
      Versie(
          pad: at,
          soort: soort,
          persing: persing,
          bron: bron,
          sindsMs: (nu ?? DateTime.now)().millisecondsSinceEpoch),
      ankerSoort: ankerSoort);
  zetSoort(at, soort);
  return at;
}

/// Wat het opbergen als versie deed: het pad waar hij staat, of het nummer werd ([werdAnker]), en of hij verloor van een
/// betere versie die er al was ([verloor]: dan is hij weg).
typedef Versieuitslag = ({String pad, bool werdAnker, bool verloor});

/// [src] opbergen volgens [plan] (niet [Versiebesluit.gewoon]). [tags]: het gezag van de download (titel, nummer,
/// album), zoals [placeFileDetailed] het krijgt. Null: het lukte niet — dan staat alles zoals het stond en [src] er nog.
///
/// [nu]: voor de toets. [dwing]: bij [Versiebesluit.vervangVersie] zonder keuring — jij koos deze kopie (een twijfel die je
/// bewaarde, terwijl er al een van zijn soort was).
Future<Versieuitslag?> bergOpAlsVersie(File src, Versieplan plan,
    {required String root,
    TrackTags? tags,
    DateTime Function()? nu,
    bool laatVerliezerStaan = false,
    bool dwing = false}) async {
  final soort = plan.soort;
  if (soort == null || !plan.isVersie) return null;
  final sinds = (nu ?? DateTime.now)().millisecondsSinceEpoch;
  switch (plan.besluit) {
    case Versiebesluit.gewoon:
      return null;

    case Versiebesluit.nieuweVersie:
      final map = versieMap(_map(plan.anker), soort);
      final doel = _vrij(File('$map${Platform.pathSeparator}${_stam(_naam(plan.anker))}${_ext(_naam(src.path))}'));
      await Directory(map).create(recursive: true);
      final at = await moveWithRetry(src, doel);
      if (tags != null) await stampTags(File(at), tags);
      await _zetVersieAlbum(at, _albumVan(plan.anker), soort);
      versies.voegToe(
          plan.anker, Versie(pad: at, soort: soort, persing: plan.persing, bron: plan.bron, sindsMs: sinds),
          ankerSoort: plan.ankerSoort, ankerPersing: plan.ankerPersing);
      zetSoort(at, soort);
      return (pad: at, werdAnker: false, verloor: false);

    case Versiebesluit.vervangVersie:
      final oud = plan.vervangt;
      if (oud == null) return null;
      if (!File(oud.pad).existsSync()) {
        // De versie staat er niet meer: deze komt in haar plaats.
        versies.verwijder(oud.pad);
        return bergOpAlsVersie(src, plan.als(Versiebesluit.nieuweVersie),
            root: root, tags: tags, nu: nu, laatVerliezerStaan: laatVerliezerStaan);
      }
      if (!dwing && !firstIsBetter(src, File(oud.pad))) {
        // [laatVerliezerStaan]: een oude kopie uit _dubbel die terug zou komen — die is van jou, en blijft waar hij was.
        if (!laatVerliezerStaan) {
          try {
            await src.delete();
          } catch (_) {}
        }
        return (pad: oud.pad, werdAnker: false, verloor: true);
      }
      // Bewezen beter dan de versie die er was: die gaat naar _dubbel (zoals bij een gewone vervanging), deze komt op
      // haar plek — en blijft een versie.
      final uit = await placeFileDetailed(src, root,
          tags: tags, staatAl: (artist, title, {int? seconds}) => oud.pad, parkeerAltijd: true, vervangAltijd: dwing);
      if (uit.how != Placement.moved) return (pad: oud.pad, werdAnker: false, verloor: true);
      await _zetVersieAlbum(uit.path, _albumVan(plan.anker), soort);
      versies.voegToe(
          plan.anker,
          Versie(
              pad: uit.path,
              soort: soort,
              persing: _zonderAndereKopie(plan.persing.isEmpty ? oud.persing : plan.persing),
              bron: plan.bron,
              sindsMs: sinds),
          ankerSoort: plan.ankerSoort,
          ankerPersing: plan.ankerPersing);
      zetSoort(uit.path, soort);
      return (pad: uit.path, werdAnker: false, verloor: false);

    case Versiebesluit.ankerOpzij:
      final ankerSoort = plan.ankerSoort;
      final anker = File(plan.anker);
      if (ankerSoort == null || !anker.existsSync()) return null;
      final album = readTags(anker)?.album;
      final map = versieMap(_map(plan.anker), ankerSoort);
      final doel = _vrij(File('$map${Platform.pathSeparator}${_naam(plan.anker)}'));
      await Directory(map).create(recursive: true);
      // Het nummer opzij, en alleen door hernoemen: houdt een speler het open, dan liever niets dan een kopie naast een
      // origineel dat blijft staan. Het verplaatsen neemt de groep in het register mee (het anker verhuist).
      final opzij = await verplaatsZonderKopie(anker, doel);
      if (opzij == null) return null;
      final uit = await placeFileDetailed(src, root,
          tags: tags, staatAl: (artist, title, {int? seconds}) => plan.anker, parkeerAltijd: true);
      if (uit.how != Placement.moved) {
        // De nieuwe landde niet op de plek van het nummer: het nummer terug.
        try {
          await moveWithRetry(File(opzij), File(plan.anker));
        } catch (_) {/* dan staat het in zijn versiemap; de volgende scan maakt het weer het nummer */}
        return null;
      }
      await _zetVersieAlbum(opzij, album, ankerSoort);
      versies.verhuisAnker(opzij, uit.path, soort: soort, persing: plan.persing);
      versies.voegToe(
          uit.path,
          Versie(
              pad: opzij,
              soort: ankerSoort,
              persing: plan.ankerPersing,
              bron: 'was het nummer',
              sindsMs: sinds),
          ankerSoort: soort,
          ankerPersing: plan.persing);
      zetSoort(uit.path, soort);
      zetSoort(opzij, ankerSoort);
      // De albumnaam van het nummer blijft die van het album (de buren); [placeFileDetailed] nam hem over.
      if (album != null && readTags(File(uit.path))?.album != album) await _zetAlbumTerug(uit.path, album);
      return (pad: uit.path, werdAnker: true, verloor: false);
  }
}

/// "andere kopie" uit een persing: met één kopie per soort is er geen andere meer.
String _zonderAndereKopie(String persing) =>
    persing.replaceAll(RegExp(r'\s*andere kopie\s*', caseSensitive: false), ' ').trim();

/// [persing] voor een kopie van [soort]: wat alleen een plaat heeft ("LP 1978", "2LP", '12"', "Maxi", met het jaar erbij)
/// gaat weg als hij geen vinyl is. Gezien 01-11-2026: de nep-vinyl van The Jacksons "Destiny" won als cd de keuring en heette
/// daarna "CD · LP 1978".
String persingVoorSoort(Kopiesoort soort, String persing) => soort == Kopiesoort.vinyl
    ? persing
    : persing
        .replaceFirst(RegExp(r'^(?:\d*LP|\d+"|Maxi)(?=\s|$)\s*(?:\d{4}(?=\s|$))?\s*', caseSensitive: false), '')
        .trim();

/// Een map die leeg achterbleef (een versie verhuisde naar de map van zijn soort).
void _ruimLegeMapOp(String map) {
  try {
    final d = Directory(map);
    if (d.existsSync() && d.listSync().isEmpty) d.deleteSync();
  } catch (_) {/* dan blijft er een lege map staan */}
}

/// Wat [eenPerSoort] deed: kopieën naar `_dubbel`, tweelingen die het nummer waren, versies naar de map van hun soort,
/// versies waarvan alleen de albumnaam nog een persing droeg, en nummers die bleven omdat er iets speelde.
typedef Soortopruiming = ({
  int naarDubbel,
  int tweelingen,
  int vinylspoor,
  int verhuisd,
  int albumnaam,
  int overgeslagen,
  int nultoets,
  int kopiebewijs,
  int nep,
  int nepVinyl,
  int bronVinyl,
  int tidalVinyl,
  int rechtgezet,
  int onbewezen,
});

/// De losse nummers: een studio of vinyl uit soorten.json zonder versie ernaast (geen cd om tegen te wegen). Onbewezen
/// telt hij als cd-kopie, of zonder soort als hij uit een mp3 komt ([bewezenSoortVoor]; Saber, 04-12-2026: *"Enkel als
/// het echt is, studio of vinyl bijhouden"*). Wat met versies in een groep staat, doet [eenPerSoort]. Geeft het aantal.
///
/// [stilte]: de stiltemeter (anders [stilteVan]) — een vinyl zonder stiltemeting wordt eerst gemeten.
Future<int> herkeurLosseSoorten(
    {Future<Stilte?> Function(String pad)? stilte,
    bool Function(String pad)? inGebruik,
    void Function(String regel)? log}) async {
  final meet = stilte ?? stilteVan;
  final adem = Ademhaling();
  var n = 0;
  for (final MapEntry(key: sleutel, value: info) in alleSoorten().entries) {
    await adem.adem();
    final s = info.soort;
    if (s != Kopiesoort.studio && s != Kopiesoort.vinyl) continue;
    if (versies.isVersie(sleutel) || versies.versiesVan(sleutel).any((v) => File(v.pad).existsSync())) continue;
    if (!File(sleutel).existsSync()) continue;
    final pad = _echtPad(sleutel);
    if (inGebruik?.call(pad) ?? false) continue;
    final st = s == Kopiesoort.vinyl && meet != null ? await meet(pad) : null;
    final b = soortbewijsVoor(pad, s, stilte: st);
    if (b.stand != Bewijsstand.onbewezen) continue;
    final nieuw = bewezenSoortVoor(pad, s, stilte: st);
    if (nieuw == s) continue;
    zetSoort(pad, nieuw);
    if (versies.groep(pad) != null) versies.verhuisAnker(pad, pad, soort: nieuw, persing: '');
    n++;
    log?.call('"${_stam(_naam(pad))}": geen bewezen ${s.naam} (${b.waarom}) — '
        '${nieuw == null ? 'zonder soort' : 'telt als ${nieuw.naam}'} (enkel echt)');
  }
  return n;
}

/// [pad] zoals het op schijf staat, met zijn hoofdletters: soorten.json bewaart kleine letters, en wie vraagt of een nummer
/// speelt, vergelijkt het pad letterlijk. Alleen als het verder hetzelfde pad is (geen koppeling naar een andere map).
String _echtPad(String pad) {
  try {
    final echt = File(pad).resolveSymbolicLinksSync();
    if (echt.toLowerCase() == pad.toLowerCase()) return echt;
  } catch (_) {/* dan zoals het is */}
  return pad;
}

/// Per nummer hoogstens één kopie van elke soort: studio, cd en vinyl (Saber, 27-10-2026, bij Discovery met negen
/// versies: *"Das teveel, enkel studio, cd of vinyl drie soorten"*). Wat er nieuw binnenkomt, houdt zich daar al aan
/// ([zelfdeVersie]); dit ruimt op wat er al lag. Bij de start op de pc.
///
/// * **Het nummer is een tweeling van een versie** ([isTweeling]; 27-10-2026: Cutting Crew, Voyager): het is dezelfde rip
///   als die versie, onder een ander etiket. Het nummer gaat naar `_dubbel`; de versie met de beste soort komt op zijn
///   plek — de cd die er voor de tweeling stond.
/// * **Twee van dezelfde soort**: de bewezen betere blijft ([firstIsBetter]). Bij gelijkspel blijft wat er al zat: het
///   nummer, dan de versie die je koos, dan de oudste. De rest gaat naar `_dubbel` (na 30 dagen de prullenbak).
/// * **Een kopie die de nultoets als je cd zag** ([isNulTweeling]; 27-10-2026: D'Eux 01 0,83 dB verzet, Destin een
///   gedecodeerde stream): geen eigen soort, maar die cd. Was het het nummer, dan gaat het naar `_dubbel` en wordt de cd
///   weer het nummer; was het een versie, dan wint de cd binnen zijn soort.
/// * **Een studio die als vinyl klinkt** ([klinktAlsVinyl], [stilte]; 27-10-2026: zes op Discovery): hij telt als vinyl
///   — en heb je er al een, dan blijft de bewezen betere.
/// * **Een versie in een map met een persing** ("Discovery (vinyl LP 2001)"): naar de map van haar soort
///   ("Discovery (vinyl)"), met die albumnaam; "andere kopie" valt weg uit het label.
///
/// * **Een rechtzetting van buitenaf** ([rechtzettingen], soort_rechtzetting.dart): dat bestand heeft die soort, als door
///   jou gekozen; met `voorrang` zit het binnen zijn soort als eerste. [rechtgezet] hoort elk pad dat toegepast is of niet
///   meer klopt (een ander bestand op dat pad), zodat het uit de lijst kan.
/// * **Een "vinyl" van TIDAL** ([tidalDownloadUitTags]; 01-12-2026): telt als studio of cd.
/// * **Een YouTube-download** ([youtubeDownloadUitTags]; 03-12-2026): afgekapt (`youtubeBewijs`), dus nep — naast een
///   gezonde kopie naar `_dubbel`, en is het het nummer, dan komt de gezonde op zijn plek, ook zonder soort.
/// * **Enkel echt** ([soortbewijsVoor]; Saber, 04-12-2026): een studio of vinyl zonder bewijs telt als cd. Naast een echte cd
///   verliest hij altijd en gaat hij naar `_dubbel` — is hij het nummer, dan komt de cd op zijn plek; zonder cd blijft hij
///   als cd-kopie. Wat nog niet gemeten is, wacht; een vinyl zonder stiltemeting wordt eerst gemeten. [Soortopruiming]
///   telt ze als `onbewezen`.
///
/// [dubbel]: de map `_dubbel`. [inGebruik]: speelt of leest iets dit bestand — dan blijft dat nummer tot de volgende
/// start. [log]: één regel per ingreep.
Future<Soortopruiming> eenPerSoort(
    {required String dubbel,
    bool Function(String pad)? inGebruik,
    void Function(String regel)? log,
    Future<Stilte?> Function(String pad)? stilte,
    Future<Uitlijning?> Function(String digitaal, String kandidaat)? uitlijning,
    Map<String, Rechtzetting> rechtzettingen = const {},
    void Function(String pad)? rechtgezet}) async {
  var naarDubbel = 0, tweelingen = 0, vinylspoor = 0, verhuisd = 0, albumnaam = 0, overgeslagen = 0, nultoets = 0;
  var kopiebewijzen = 0, nep = 0, nepVinyl = 0, bronVinyl = 0, tidalVinyl = 0, rechtgezetTeller = 0, onbewezenTeller = 0;
  // Elk pad een keer gemeten: de vinylcontrole hieronder en het bewijs (enkel echt) vragen het allebei.
  final meetBron = stilte ?? stilteVan;
  final stiltes = <String, Future<Stilte?>>{};
  final Future<Stilte?> Function(String pad)? meet =
      meetBron == null ? null : (p) => stiltes.putIfAbsent(p.toLowerCase(), () => meetBron(p));
  final lijn = uitlijning ?? uitlijningVan;
  final sep = Platform.pathSeparator;
  // 3 minuten na de start, op de hoofddraad: per groep koppen en tags lezen en bestanden zoeken op een draaiende schijf, en
  // de `await`s hieronder liggen vaak al klaar (een bewaarde stilte). Zonder ademen anderhalve minuut lang blokken tot 0,7 s
  // (Saber, 03-12-2026: "reageert heel traag"). Zie adem.dart.
  final adem = Ademhaling();
  for (final g in versies.groepen.toList()) {
    await adem.adem();
    final anker = g.anker;
    final lijst = [for (final v in versies.versiesVan(anker)) if (File(v.pad).existsSync()) v];
    if (lijst.isEmpty || !File(anker).existsSync()) continue;
    if (inGebruik != null && (inGebruik(anker) || lijst.any((v) => inGebruik(v.pad)))) {
      overgeslagen++;
      continue;
    }
    final naam = _stam(_naam(anker));
    final geregistreerd = soortVoor(anker)?.soort ?? g.soort ?? soortVanBestand(anker, anker);
    var ankerSoort = geregistreerd;
    // Wat elke versie werkelijk is: twee versies die tweelingen zijn, zijn één soort — vinyl als een van beide vinyl is
    // (dat is wat [isTweeling] dan vroeg), anders die van de oudste.
    final soortVan = <String, Kopiesoort>{for (final v in lijst) v.pad: v.soort};
    // Wat hieronder vaststaat — een rechtzetting, of een "vinyl" die van TIDAL kwam — zetten de regels daarna niet terug.
    final vast = <String>{};
    final voorrang = <String>{};
    String wie(String p) => p == anker
        ? 'het nummer'
        : 'je ${lijst.where((v) => v.pad == p).map((v) => versieLabel(v.soort, v.persing)).firstOrNull ?? 'versie'}';
    // Een rechtzetting van buitenaf (soort_rechtzetting.dart): alleen voor hetzelfde bestand (de MD5 uit zijn STREAMINFO).
    if (rechtzettingen.isNotEmpty) {
      for (final p in [anker, for (final v in lijst) v.pad]) {
        final r = rechtzettingen[rechtzetSleutel(p)];
        if (r == null) continue;
        rechtgezet?.call(p);
        if (r.md5.isNotEmpty && leesStreaminfo(p)?.md5.toLowerCase() != r.md5) {
          log?.call('"$naam": rechtzetting naar ${r.soort.naam} overgeslagen — er staat een ander bestand');
          continue;
        }
        log?.call('"$naam": ${wie(p)} is ${r.soort.naam}${r.waarom.isEmpty ? '' : ' — ${r.waarom}'}');
        if (p == anker) {
          ankerSoort = r.soort;
        } else {
          soortVan[p] = r.soort;
        }
        zetSoort(p, r.soort, gekozen: true);
        vast.add(p);
        if (r.voorrang) voorrang.add(p);
        rechtgezetTeller++;
      }
    }
    // Een studio-versie waarvan de bron een vinylrip noemt ([isVinylRip]), is vinyl — zoals een binnenkomer met dat pad
    // nu zou heten. Wat de app bij het binnenkomen nog niet herkende ("[LP TR24]", 13-11-2026), telt zo alsnog. Niet als
    // je de soort zelf koos, en niet als hij van TIDAL kwam ([tidalDownloadUitTags]).
    for (final v in lijst) {
      if (v.soort != Kopiesoort.studio || v.bron.isEmpty || !isVinylRip(v.bron)) continue;
      if (vast.contains(v.pad) || soortVoor(v.pad)?.gekozen == true) continue;
      if (tidalDownloadUitTags(readFlacRawFields(File(v.pad)))) continue;
      // Gemeten en geen draaitafel: wat de map zegt, telt niet meer (A Whiter Shade of Pale, 26-12-2026).
      if (bekendeDraai?.call(v.pad) case final d? when d.soort != Draaisoort.plaat) continue;
      soortVan[v.pad] = Kopiesoort.vinyl;
      bronVinyl++;
      final delen = v.bron.split(RegExp(r'[\\/]'));
      log?.call('"$naam": je studio-versie komt uit een vinylrip ("${delen.length > 1 ? delen[delen.length - 2] : delen.last}") '
          '— nu vinyl');
    }
    // Een "vinyl" die van TIDAL kwam, is geen plaat ([tidalDownloadUitTags]; Saber, 01-12-2026: Janet Jackson — "What Have
    // You Done for Me Lately", door Picard op de 12"-plaat getagd). Niet als je de soort zelf koos.
    for (final p in [
      if (ankerSoort == Kopiesoort.vinyl) anker,
      for (final v in lijst)
        if (soortVan[v.pad] == Kopiesoort.vinyl) v.pad,
    ]) {
      if (soortVoor(p)?.gekozen == true) continue;
      if (!tidalDownloadUitTags(readFlacRawFields(File(p)))) continue;
      final s = digitaleSoort(p);
      log?.call('"$naam": ${wie(p)} is van TIDAL gedownload (de downloader staat nog in de tags) — geen plaat: '
          'telt als ${s.naam}');
      if (p == anker) {
        ankerSoort = s;
      } else {
        soortVan[p] = s;
      }
      // Ook in het register: wat verliest, gaat met zijn echte soort naar _dubbel, en de terugzetter ziet dat.
      zetSoort(p, s);
      vast.add(p);
      tidalVinyl++;
    }
    for (var i = 0; i < lijst.length; i++) {
      for (var j = i + 1; j < lijst.length; j++) {
        final a = lijst[i], b = lijst[j];
        if (vast.contains(a.pad) || vast.contains(b.pad)) continue;
        if (soortVan[a.pad] == soortVan[b.pad] || !isTweeling(a.pad, a.soort, b.pad, b.soort)) continue;
        final s = a.soort == Kopiesoort.vinyl || b.soort == Kopiesoort.vinyl
            ? Kopiesoort.vinyl
            : (a.sindsMs <= b.sindsMs ? a.soort : b.soort);
        soortVan[a.pad] = s;
        soortVan[b.pad] = s;
      }
    }
    // Een studio die bij het nakijken van een plaat bleek te komen ([bekendeDraai], draaitafel.dart). Hier wordt niets
    // gemeten: alleen wat al bekend is.
    for (final p in [anker, for (final v in lijst) v.pad]) {
      if ((p == anker ? ankerSoort : soortVan[p]) != Kopiesoort.studio) continue;
      if (vast.contains(p) || soortVoor(p)?.gekozen == true) continue;
      final d = bekendeDraai?.call(p);
      if (d == null || d.soort != Draaisoort.plaat) continue;
      if (p == anker) {
        ankerSoort = Kopiesoort.vinyl;
      } else {
        soortVan[p] = Kopiesoort.vinyl;
      }
      vinylspoor++;
      log?.call('"$naam": ${wie(p)} komt ${draaiZin(d)} — nu vinyl');
    }
    // Het vinylspoor: een studio met groefruis waar je cd stil wordt, is vinyl ([klinktAlsVinyl]).
    final cd = ankerSoort == Kopiesoort.cd
        ? anker
        : lijst.where((v) => soortVan[v.pad] == Kopiesoort.cd).firstOrNull?.pad;
    final ref = meet == null || cd == null ? null : await meet(cd);
    if (meet != null && ref != null && ref.stilste < kDigitaalStil) {
      final studio = [
        if (ankerSoort == Kopiesoort.studio) anker,
        for (final v in lijst)
          if (soortVan[v.pad] == Kopiesoort.studio) v.pad,
      ];
      for (final p in studio) {
        if (vast.contains(p)) continue;
        // De draaitafelproef besliste hierboven al: zonder golf is de ruis geen groef (Upgrade U, 26-12-2026).
        if (bekendeDraai?.call(p) != null) continue;
        final k = await meet(p);
        if (k == null || !klinktAlsVinyl(k, ref)) continue;
        // Wat van TIDAL komt, is geen plaat: anders heet het de ene ronde vinyl en de volgende weer studio (Snowman).
        if (tidalDownloadUitTags(readFlacRawFields(File(p)))) continue;
        if (p == anker) {
          ankerSoort = Kopiesoort.vinyl;
        } else {
          soortVan[p] = Kopiesoort.vinyl;
        }
        vinylspoor++;
        log?.call('"$naam": ${p == anker ? 'het nummer' : 'je studio-versie'} klinkt als vinyl — groefruis op '
            '${k.stilste.toStringAsFixed(0)} dB waar je cd stil wordt (${ref.stilste.toStringAsFixed(0)} dB): nu vinyl');
      }
    }
    // Andersom: een "vinyl" die digitaal stil wordt en precies even snel draait als een digitale kopie van hetzelfde nummer
    // die ook stil wordt, is een digitale kopie ([isDigitaleVinyl]; Trip on This, 01-11-2026). Dan telt hij als cd of
    // studio, en beslist de keuring binnen die soort. Tegen je cd, en sinds 01-12-2026 ook tegen je studio (Saber: c).
    if (meet != null && lijn != null) {
      final vinyls = [
        if (ankerSoort == Kopiesoort.vinyl) anker,
        for (final v in lijst)
          if (soortVan[v.pad] == Kopiesoort.vinyl) v.pad,
      ];
      // De digitale kopieën die zelf stil worden — pas gemeten als er een stille "vinyl" is (meestal houdt een plaat
      // groefruis, en dan hoeft er niets naast).
      List<({String pad, Kopiesoort soort, Stilte stilte})>? refs;
      Future<List<({String pad, Kopiesoort soort, Stilte stilte})>> stilleDigitale() async {
        final uit = <({String pad, Kopiesoort soort, Stilte stilte})>[];
        for (final (p, s) in [
          if (cd != null) (cd, Kopiesoort.cd),
          if (ankerSoort == Kopiesoort.studio) (anker, Kopiesoort.studio),
          for (final v in lijst)
            if (soortVan[v.pad] == Kopiesoort.studio) (v.pad, Kopiesoort.studio),
        ]) {
          final st = p == cd ? ref : await meet(p);
          if (st != null && st.stilste < kDigitaalStil) uit.add((pad: p, soort: s, stilte: st));
        }
        return uit;
      }

      for (final p in vinyls) {
        if (vast.contains(p) || soortVoor(p)?.gekozen == true) continue;
        // De golf van een draaitafel gaat voor: loopt je "studio" dan even snel, dan is díe de vinylrip (Happy Xmas,
        // 26-12-2026).
        if (bekendeDraai?.call(p)?.soort == Draaisoort.plaat) continue;
        // Wat de uitlijner al mat (versies.json) en niet 1 is, is een plaat: niet elke start opnieuw meten.
        final al = lijst.where((v) => v.pad == p).firstOrNull?.snelheid;
        if (al != null && (al - 1).abs() > kSnelheidGelijk) continue;
        final k = await meet(p);
        if (k == null || k.stilste >= kDigitaalStil) continue;
        for (final r in refs ??= await stilleDigitale()) {
          final u = await lijn(r.pad, p);
          if (u == null || !isDigitaleVinyl(k, r.stilte, u)) continue;
          final digitaal = digitaleSoort(p);
          if (p == anker) {
            ankerSoort = digitaal;
          } else {
            soortVan[p] = digitaal;
          }
          // Ook in het register: wat verliest, gaat met zijn echte soort naar _dubbel.
          zetSoort(p, digitaal);
          nepVinyl++;
          log?.call('"$naam": ${p == anker ? 'het nummer' : 'je vinyl-versie'} noemt zich vinyl, maar is digitaal — '
              'precies even snel als je ${r.soort.naam} en stil op ${k.stilste.toStringAsFixed(0)} dB: '
              'telt als ${digitaal.naam}');
          break;
        }
      }
    }
    // De nultoets (nultoets.dart): waar de diepte tussen het nummer en een versie, of tussen twee versies, zou beslissen.
    // Wat als die andere kopie bleek (bewerkt of gedecodeerd), is die kopie: het nummer gaat weg zoals een tweeling, een
    // versie krijgt haar soort.
    Versie? nulVan;
    Nuluitkomst? nulHoe;
    final alle = [anker, for (final v in lijst) v.pad];
    for (var i = 0; i < alle.length; i++) {
      for (var j = i + 1; j < alle.length; j++) {
        final n = await nultoetsTussen(alle[i], alle[j], log: (z) => log?.call('"$naam": $z'));
        if (n == null || (n.uitkomst != Nuluitkomst.bewerkt && n.uitkomst != Nuluitkomst.lossy)) continue;
        nultoets++;
        if (n.diep == anker) {
          nulVan ??= lijst.firstWhere((v) => v.pad == n.plat);
          nulHoe ??= n.uitkomst;
        } else {
          soortVan[n.diep] = n.plat == anker ? (ankerSoort ?? soortVan[n.diep]!) : soortVan[n.plat]!;
        }
      }
    }
    // Het kopiebewijs ([merkKopiebewijs]): een muur die een andere kopie van dezelfde opname weerlegt.
    for (var i = 0; i < alle.length; i++) {
      kopiebewijzen += await merkKopiebewijs(alle[i], alle.skip(i + 1), log: (z) => log?.call('"$naam": $z'));
    }
    // Enkel echt (Saber, 04-12-2026): een studio of vinyl zonder bewijs ([soortbewijsVoor]) telt als cd. Naast een echte cd
    // verliest hij die soort dan altijd (hieronder, per soort) en gaat hij naar _dubbel; is hij het nummer, dan komt de cd
    // op zijn plek. Zonder cd blijft hij staan, als cd-kopie. Wat bewezen nep is, regelt het stuk daarna; wat van buitenaf
    // rechtgezet is ([vast]), blijft wat het is; wat nog niet gemeten is, wacht op de meter.
    final cds = [
      if (isSchoneCd(anker, ankerSoort)) anker,
      for (final v in lijst)
        if (isSchoneCd(v.pad, soortVan[v.pad])) v.pad,
    ];
    final onbewezen = <String, ({Kopiesoort was, String waarom})>{};
    for (final p in alle) {
      final s = p == anker ? ankerSoort : soortVan[p];
      if ((s != Kopiesoort.studio && s != Kopiesoort.vinyl) || vast.contains(p) || bewezenNep(p)) continue;
      final st = s == Kopiesoort.vinyl && meet != null ? await meet(p) : null;
      final bron = p == anker ? '' : lijst.firstWhere((v) => v.pad == p).bron;
      final b = soortbewijsVoor(p, s!, bron: bron, cds: cds, stilte: st);
      if (b.stand != Bewijsstand.onbewezen) continue;
      final nieuw = bewezenSoortVoor(p, s, bron: bron, cds: cds, stilte: st) ?? Kopiesoort.cd;
      if (nieuw == s) continue;
      onbewezen[p] = (was: s, waarom: b.waarom);
      if (p == anker) {
        ankerSoort = nieuw;
      } else {
        soortVan[p] = nieuw;
      }
      onbewezenTeller++;
      log?.call('"$naam": ${wie(p)} is geen bewezen ${s.naam} (${b.waarom}) — telt als ${nieuw.naam}'
          '${nieuw == Kopiesoort.cd && cds.isNotEmpty ? '; je cd staat ernaast' : ''}');
    }
    // Wat bewezen nep is (afgekapt — ook door een andere kopie —, opgeblazen, leeg boven) terwijl er een gezonde kopie van
    // dezelfde opname naast staat, voegt niets toe: naar _dubbel, en is het het nummer, dan komt de gezonde op zijn plek.
    // Saber, 27-10-2026: "zorg er eens voor dat dit goed werkt" — hier stonden zes D'Eux-"studio's" van mp3 naast zijn cd.
    bool gezond(String p) => gemeten(p) != null && !bewezenNep(p);
    final nepVersies = [
      for (final v in lijst)
        if (bewezenNep(v.pad) && (gezond(anker) || lijst.any((w) => w != v && gezond(w.pad)))) v,
    ];
    Versie? nepAnkerOpvolger;
    String? nepAnkerWaarom;
    if (bewezenNep(anker)) {
      final kandidaten = [for (final v in lijst) if (gezond(v.pad)) v]
        ..sort((a, b) => soortRang(soortVan[a.pad]!).compareTo(soortRang(soortVan[b.pad]!)));
      nepAnkerOpvolger = kandidaten.firstOrNull;
      nepAnkerWaarom = waarom(gemeten(anker)!);
    }
    // Een nep-nummer zonder soort — een YouTube-download heeft er geen ([soortVanBestand]) — maakt ook plaats voor de
    // gezonde versie. Tot 03-12-2026 alleen met een soort: Dip It Low, SexyBack en It Ain't Me bleven zo het nummer naast
    // hun cd.
    final tweelingVan = ankerSoort == null
        ? nepAnkerOpvolger
        : lijst.where((v) => isTweeling(anker, ankerSoort, v.pad, v.soort)).firstOrNull ?? nulVan ?? nepAnkerOpvolger;
    final keuze = versies.speelVersie(anker, ankerSoort: ankerSoort);

    // Per soort de kopieën; het nummer telt mee, behalve als het een tweeling is (dan gaat het hoe dan ook weg).
    final perSoort = <Kopiesoort, List<({String pad, Versie? v})>>{
      if (ankerSoort != null && tweelingVan == null) ankerSoort: [(pad: anker, v: null)],
    };
    for (final v in lijst) {
      if (nepVersies.contains(v)) continue;
      perSoort.putIfAbsent(soortVan[v.pad]!, () => []).add((pad: v.pad, v: v));
    }
    // Een rechtzetting met voorrang zit als eerste, zoals het nummer ([rechtzettingen]).
    int zittend(({String pad, Versie? v}) x) =>
        voorrang.contains(x.pad) ? -1 : (x.v == null ? 0 : (identical(x.v, keuze) ? 1 : 2));
    var ankerWeg = tweelingVan != null;
    Versie? opvolger;
    final blijven = <Versie>[], verliezers = <Versie>[];
    for (final MapEntry(key: soort, value: kopieen) in perSoort.entries) {
      kopieen.sort((a, b) {
        final r = zittend(a).compareTo(zittend(b));
        return r != 0 ? r : (a.v?.sindsMs ?? 0).compareTo(b.v?.sindsMs ?? 0);
      });
      var best = kopieen.first;
      for (final x in kopieen.skip(1)) {
        // Een onbewezen kopie ([onbewezen]) verliest altijd van een echte: je cd blijft (Saber, 04-12-2026). Anders de keuring.
        final beter = onbewezen.containsKey(x.pad) != onbewezen.containsKey(best.pad)
            ? onbewezen.containsKey(best.pad)
            : firstIsBetter(File(x.pad), File(best.pad));
        final verliezer = beter ? best : x;
        if (beter) best = x;
        if (verliezer.v == null) {
          ankerWeg = true;
        } else {
          verliezers.add(verliezer.v!);
        }
      }
      final b = best.v;
      if (b == null) continue;
      blijven.add(b);
      if (soort == ankerSoort && ankerWeg && tweelingVan == null) opvolger = b;
    }
    if (tweelingVan != null) {
      blijven.sort((a, b) => soortRang(soortVan[a.pad]!).compareTo(soortRang(soortVan[b.pad]!)));
      opvolger = blijven.firstOrNull;
    }

    // 1. Wat het aflegt naar _dubbel (het verplaatsen haalt het uit het register: versies.herNoem). Eerst het nep.
    for (final v in nepVersies) {
      final wat = waarom(gemeten(v.pad)!);
      try {
        await parkeer(File(v.pad), dubbel);
        _ruimLegeMapOp(_map(v.pad));
        naarDubbel++;
        nep++;
        log?.call('"$naam": ${versieLabel(v.soort, v.persing)} naar _dubbel — $wat; er staat een echte kopie naast');
      } catch (e) {
        log?.call('"$naam": ${versieLabel(v.soort, v.persing)} naar _dubbel lukte niet — $e');
      }
    }
    for (final v in verliezers) {
      try {
        await parkeer(File(v.pad), dubbel);
        _ruimLegeMapOp(_map(v.pad));
        naarDubbel++;
        final ob = onbewezen[v.pad];
        log?.call(ob != null
            ? '"$naam": ${versieLabel(v.soort, v.persing)} naar _dubbel — geen bewezen ${ob.was.naam} (${ob.waarom}); '
                'je cd blijft (enkel echt)'
            : '"$naam": ${versieLabel(v.soort, v.persing)} naar _dubbel — er is al een '
                '${soortVan[v.pad]!.naam}-kopie die minstens zo goed is (één per soort)');
      } catch (e) {
        log?.call('"$naam": ${versieLabel(v.soort, v.persing)} naar _dubbel lukte niet — $e');
      }
    }

    // 2. Het nummer: weg als het een tweeling was of verloor van zijn soortgenoot; de opvolger op zijn plek.
    var nu = anker;
    final album = _albumVan(anker);
    final o = opvolger;
    if (ankerWeg && o != null && File(o.pad).existsSync()) {
      final soort = soortVan[o.pad]!;
      final doel = File('${_map(anker)}$sep$naam${_ext(_naam(o.pad))}');
      String? opzij;
      try {
        opzij = await parkeer(File(anker), dubbel);
        final at = await moveWithRetry(File(o.pad), doel);
        // Zijn versiemap bleef leeg achter ("Cutting Crew (cd)", 27-10-2026).
        _ruimLegeMapOp(_map(o.pad));
        versies.verhuisAnker(anker, at, soort: soort, persing: persingVoorSoort(soort, _zonderAndereKopie(o.persing)));
        zetSoort(at, soort);
        if (album != null) await _zetAlbumTerug(at, album);
        nu = at;
        naarDubbel++;
        if (tweelingVan != null && identical(tweelingVan, nepAnkerOpvolger) && !identical(tweelingVan, nulVan)) {
          nep++;
          log?.call('"$naam": het nummer is $nepAnkerWaarom — naar _dubbel; '
              '${versieLabel(soort, o.persing)} is weer het nummer');
        } else if (tweelingVan != null && identical(tweelingVan, nulVan)) {
          log?.call('"$naam": het nummer was je ${versieLabel(tweelingVan.soort, tweelingVan.persing)}, '
              '${nulHoe == Nuluitkomst.lossy ? 'als gedecodeerde stream' : 'bewerkt'} (nultoets) — naar _dubbel; '
              '${versieLabel(soort, o.persing)} is weer het nummer');
        } else if (tweelingVan != null) {
          tweelingen++;
          log?.call('"$naam": het nummer was dezelfde rip als je ${versieLabel(tweelingVan.soort, tweelingVan.persing)} '
              'onder een ander etiket — naar _dubbel; ${versieLabel(soort, o.persing)} is weer het nummer');
        } else if (onbewezen[anker] case final ob?) {
          log?.call('"$naam": het nummer is geen bewezen ${ob.was.naam} (${ob.waarom}) — naar _dubbel; '
              '${versieLabel(soort, o.persing)} is weer het nummer (enkel echt)');
        } else {
          log?.call('"$naam": je ${versieLabel(soort, o.persing)} is bewezen beter dan het nummer van dezelfde soort — '
              'nu het nummer, het vorige naar _dubbel');
        }
      } catch (e) {
        // Het nummer terug, als het al opzij stond: liever twee kopieën van één soort dan een gat in het album.
        if (opzij != null && !File(anker).existsSync()) {
          try {
            await moveWithRetry(File(opzij), File(anker));
          } catch (_) {/* staat in _dubbel; niets is weg */}
        }
        log?.call('"$naam": het nummer vervangen lukte niet — $e');
        continue;
      }
    }

    // Het nummer bleef, maar is vinyl (het vinylspoor): zo in het register en in soorten.json.
    if (nu == anker && ankerSoort != null && ankerSoort != geregistreerd && File(anker).existsSync()) {
      versies.verhuisAnker(anker, anker, soort: ankerSoort, persing: '');
      zetSoort(anker, ankerSoort);
    }

    // 3. Wat blijft naar de map van zijn soort, zonder "andere kopie" in het label.
    for (final v in versies.versiesVan(nu)) {
      if (!File(v.pad).existsSync()) continue;
      final soort = soortVan[v.pad] ?? v.soort;
      final persing = persingVoorSoort(soort, _zonderAndereKopie(v.persing));
      final map = versieMap(_map(nu), soort);
      var pad = v.pad;
      if (_map(v.pad).toLowerCase() != map.toLowerCase()) {
        final oudeMap = _map(v.pad);
        try {
          await Directory(map).create(recursive: true);
          pad = await moveWithRetry(File(v.pad), _vrij(File('$map$sep${_stam(_naam(nu))}${_ext(_naam(v.pad))}')));
          await _zetVersieAlbum(pad, album, soort);
          _ruimLegeMapOp(oudeMap);
          verhuisd++;
        } catch (e) {
          log?.call('"$naam": ${versieLabel(soort, persing)} naar "${_naam(map)}" lukte niet — $e');
          continue;
        }
      } else if (album != null && _albumVan(pad) != versieAlbumnaam(album, soort)) {
        // Al in de map van zijn soort, maar met de albumnaam van zijn persing: Voyager stond in "Discovery (vinyl)" als
        // "Discovery (vinyl LP 2022)" — in Roon een album van één nummer naast "Discovery (vinyl)" (27-10-2026).
        await _zetVersieAlbum(pad, album, soort);
        albumnaam++;
      }
      if (soort != v.soort || persing != v.persing) {
        versies.voegToe(
            nu,
            Versie(
                pad: pad,
                soort: soort,
                persing: persing,
                bron: v.bron,
                sindsMs: v.sindsMs,
                verschuivingMs: v.verschuivingMs,
                snelheid: v.snelheid));
        zetSoort(pad, soort);
      }
    }
  }
  return (
    naarDubbel: naarDubbel,
    tweelingen: tweelingen,
    vinylspoor: vinylspoor,
    verhuisd: verhuisd,
    albumnaam: albumnaam,
    overgeslagen: overgeslagen,
    nultoets: nultoets,
    kopiebewijs: kopiebewijzen,
    nep: nep,
    nepVinyl: nepVinyl,
    bronVinyl: bronVinyl,
    tidalVinyl: tidalVinyl,
    rechtgezet: rechtgezetTeller,
    onbewezen: onbewezenTeller,
  );
}
