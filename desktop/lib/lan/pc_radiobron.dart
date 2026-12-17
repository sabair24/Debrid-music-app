/// De radio van een gekoppeld toestel laat de pc halen.
///
/// De radio zélf draait hier — het plan, de speelrij, hoeveel er vooruit moet staan; zie
/// `radio.dart`. Alleen het werk dat alleen op de pc kan gaat over de draad, en dat is precies de
/// verdeling die deze app overal al aanhoudt: zoeken en downloaden gebeurt daar, kijken en luisteren
/// hier.
///
/// **Waarom halen twee vragen zijn en geen één.** Een haal duurt tot een minuut of vier — drie peers
/// van anderhalve minuut. Een HTTP-verzoek dat zo lang openstaat overleeft geen telefoon die intussen
/// op slot gaat, en dan weet niemand meer of er nog iets gebeurt. Dus: één vraag die het werk START en
/// meteen terugkeert, en daarna om de paar seconden een vraag hoe het ermee staat. Dezelfde reden
/// waarom `enqueueSoulseekBest` een `wachtOpAfloop` heeft.
library;

import 'dart:async';
import 'dart:io' show HttpStatus;

import '../groeistroom.dart' show Groeiend;
import '../library.dart';
import '../models.dart';
import '../radio.dart';
import '../radiovoorraad.dart' show RadioLaterOpnieuw;
import 'client.dart';
import '../soulseek.dart' show SoulseekFile;
import 'vaste_naam.dart' show kPcHost;

/// Hoe vaak er gevraagd wordt hoe het met een haal staat.
const Duration _peilritme = Duration(seconds: 3);

/// Hoe vaak, zolang iemand op geluid wacht (▶) en het nog niet klinkt — zie [PcRadiobron.haal].
const Duration kPeilritmeVoorGeluid = Duration(milliseconds: 500);

/// Wanneer we een haal opgeven ook al zegt de pc niets.
///
/// Ruimer dan wat de pc er zelf over doet (drie peers van anderhalve minuut plus zoeken), zodat het
/// niet dít getal is dat een haal afkapt. Dit is het vangnet voor een pc die halverwege verdwijnt.
const Duration _geduld = Duration(minutes: 8);

/// Hoe vaak de catalogus opnieuw geladen wordt als een net gehaald nummer er nog niet in staat.
const int kCatalogusPogingen = 3;

/// Welk antwoord van de pc een plek voor STRAKS is, en waarom — of null als het een antwoord over
/// dit ene nummer is, en die plek dus mag overslaan.
///
/// Niet bereikt (geen status), een pc die zich even verslikt (5xx), te druk (429) of te traag (408):
/// dat is over een minuut anders, en elke poging brandde zo acht plekken van het plan op. En een
/// koppeling die niet meer geldt (401/403) evenmin een mislukt nummer: dan faalt ELK nummer, en de
/// radio liep stil leeg zonder dat iemand zei waarom (eindbeoordeling van 26-09-2026). Nu pauzeert
/// het ophalen en staat de reden in het radiopaneel; na opnieuw koppelen gaat het vanzelf verder.
String? radioLaterBijStatus(int? status) {
  if (status == null) return 'de pc antwoordde niet';
  if (status == 401 || status == 403) return 'de koppeling met je pc geldt niet meer — koppel opnieuw';
  if (status >= 500 || status == 408 || status == 429) return 'de pc kan het even niet aan';
  return null;
}

/// Een nummer dat op de pc nog binnenkomt en hier al klinkt: via de pc (`/groei/<id>.flac`, zie `_groei` in
/// server.dart), zodra [PcRadiobron.haal] dat meldt.
///
/// Haakt de uploader op de pc af, dan houdt de stroom hier op waar het bestand ophield. De speler vraagt
/// dan [speelbaarVanaf] — de pc wacht tot de volgende uploader zo ver is (`groeiwacht`) — en gaat op
/// dezelfde plek verder (`?vanaf=`), net als op de pc zelf.
class GroeiOpPc implements Groeiend {
  GroeiOpPc(this.clientOf, this.id, {this.ritme = const Duration(seconds: 2)});

  final RemoteClient? Function() clientOf;
  final String id;

  /// Tussen twee vragen na een fout (de pc even weg). Een toets zet het korter.
  final Duration ritme;

  /// De vaste naam: elke keer dat mpv opent, maakt `RemoteClient.authorized` er het adres van nu van.
  String get pad => 'http://$kPcHost/groei/$id.flac';

  @override
  String? geborgen;

  /// Zolang de pc "nog bezig" zegt opnieuw vragen (hij wacht hoogstens 25 s per vraag), tot drie minuten:
  /// zo lang wacht de pc ook op een volgende uploader. Een paar mislukte vragen (wifi weg) zijn nog geen
  /// nee.
  @override
  Future<bool> speelbaarVanaf(Duration plek) async {
    final tot = DateTime.now().add(const Duration(minutes: 3));
    var fouten = 0;
    while (DateTime.now().isBefore(tot)) {
      final c = clientOf();
      if (c == null) return false;
      try {
        final a = await c.ask('/api/radio', {'op': 'groeiwacht', 'groei': id, 'vanaf': plek.inMilliseconds});
        if (a['kan'] == true) return true;
        if (a['nogBezig'] != true) return false;
      } catch (_) {
        if (++fouten >= 5) return false;
        await Future<void>.delayed(ritme);
      }
    }
    return false;
  }
}

class PcRadiobron implements Radiobron {
  PcRadiobron({
    required this.library,
    required this.clientOf,
    this.peilritme = _peilritme,
    this.catalogusRitme = const Duration(seconds: 2),
    this.geduld = _geduld,
    this.tik = false,
  });

  /// Voor één aangetikt nummer, niet voor een radio: de pc leent dan zijn Soulseek-aanmelding niet uit, en er valt dus
  /// ook niets te eindigen. "einde" breekt op de pc elke lopende radiohaal af, ook die van een ander toestel — en dat
  /// deed elke tik (17-12-2026).
  final bool tik;

  /// Zie [_geduld]; een toets zet hem korter.
  final Duration geduld;

  final LibraryStore library;
  final RemoteClient? Function() clientOf;

  /// Zie [_peilritme]; een toets zet ze korter.
  final Duration peilritme;

  /// Hoe lang tussen twee pogingen om een net gehaald nummer in de catalogus te vinden.
  final Duration catalogusRitme;

  bool _begonnen = false;

  /// Welke radio er nu loopt. Gaat omhoog bij elke [staak], en elke peiling in [haal] kijkt ernaar.
  ///
  /// Zonder dit blijft een haal die al gestart is nog acht minuten om de drie seconden aan de pc
  /// vragen hoe het ermee staat — terwijl daar allang niets meer gebeurt.
  int _ronde = 0;

  @override
  Future<String?> begin() async {
    final c = clientOf();
    if (c == null) {
      return 'Je bent niet met je pc verbonden. Een radio haalt nummers op, en dat kan alleen je pc.';
    }
    try {
      final a = await c.ask('/api/radio', {'op': 'begin', if (tik) 'tik': true});
      if (a['ok'] == true) {
        _begonnen = !tik;
        return null;
      }
      return (a['reden'] as String?) ?? 'Je pc kan nu geen nummers ophalen.';
    } on RemoteException catch (e) {
      // 404 betekent hier iets heel bepaalds: de pc kent deze weg nog niet, en dat is de enige
      // situatie waarin je precies weet wat je moet doen. "Je pc antwoordde met 404" zegt dat niet.
      if (e.statusCode == HttpStatus.notFound) {
        return 'Op je pc draait een oudere versie van de app, die de radio nog niet kent. '
            'Werk hem eerst bij — dan kan hij nummers voor je ophalen.';
      }
      if (e.isUnauthorized) {
        return 'De koppeling met je pc geldt niet meer. Koppel dit toestel opnieuw, dan kan hij weer '
            'nummers voor je ophalen.';
      }
      return 'Je pc antwoordde niet: ${e.message}';
    } catch (e) {
      return 'Je pc antwoordde niet: $e';
    }
  }

  @override
  void einde() {
    _ronde++;
    if (!_begonnen) return;
    _begonnen = false;
    final c = clientOf();
    // Niet afwachten en niet klagen: dit is opruimen. Blijft het hangen, dan laat de pc de
    // aanmelding vanzelf los — zie `_leenverloop` in `radiohaler.dart`.
    if (c != null) unawaited(c.ask('/api/radio', {'op': 'einde'}).catchError((_) => <String, dynamic>{}));
  }

  @override
  void staak() {
    // Hier eerst, want dit werkt ook als de pc niet antwoordt: de peilingen hieronder houden er
    // meteen mee op, wat er verder ook gebeurt.
    _ronde++;
    final c = clientOf();
    if (c != null) {
      unawaited(c.ask('/api/radio', {'op': 'staak'}).catchError((_) => <String, dynamic>{}));
    }
  }

  /// [zoekBeter]: ▶ op dit toestel — de pc zoekt na het landen een betere kopie (de radio niet).
  /// [klinkt]: de pc zegt dat het nummer al te horen is terwijl het nog binnenkomt (groeistroom.dart op de
  /// pc) — met het nummer van die groei, één keer. Dan peilt dit ook vaker: iemand wacht op geluid.
  /// [bijStop]: het handvat om deze haal af te breken (de Soulseek-proef: de pc laat hem los). [alleen]: dit ene bestand.
  /// [proef]: de pc maakt altijd een groeistroom, ook als "al spelen terwijl het binnenkomt" daar uit staat.
  /// [voortgang]: welk deel er op de pc binnen is (0 tot 1), bij elke peiling die het zegt.
  @override
  Future<Track?> haal(Radioplek plek,
      {bool zoekBeter = false,
      void Function(String groeiId)? klinkt,
      void Function(void Function() stop)? bijStop,
      SoulseekFile? alleen,
      bool proef = false,
      void Function(double deel)? voortgang}) async {
    // Geen pc is geen mislukte plek maar een plek voor straks: op de sportschool valt de pc anderhalf
    // tot vijf minuten weg (zie `sportschool-pc-onbereikbaar`), en elke keer werd zo het plan
    // opgebrand — acht plekken per poging. Zie [RadioLaterOpnieuw].
    final c = clientOf();
    if (c == null) throw const RadioLaterOpnieuw('de pc is niet bereikbaar');
    final ronde = _ronde;
    final String id;
    try {
      final a = await c.ask('/api/radio', {
        'op': 'haal',
        'artiest': plek.artiest,
        'titel': plek.titel,
        if (plek.seconden != null) 'seconden': plek.seconden,
        if (plek.jaar != null) 'jaar': plek.jaar,
        // De uitgave waarop je het zag (▶). Een oudere pc negeert het.
        if ((plek.album ?? '').trim().isNotEmpty) 'album': plek.album,
        if (zoekBeter) 'zoekBeter': true,
        if (klinkt != null) 'meeluisteren': true,
        if (alleen != null) 'bestand': alleen.toJson(),
        if (proef) 'proef': true,
      });
      final gekregen = a['id'];
      if (gekregen is! String || gekregen.isEmpty) return null;
      id = gekregen;
    } on RemoteException catch (e) {
      final later = radioLaterBijStatus(e.statusCode);
      if (later == null) return null;
      throw RadioLaterOpnieuw(later);
    } catch (_) {
      throw const RadioLaterOpnieuw('de pc antwoordde niet');
    }

    if (ronde != _ronde) return null;
    var gestopt = false;
    bijStop?.call(() {
      if (gestopt) return;
      gestopt = true;
      unawaited(c.ask('/api/radio', {'op': 'laatvallen', 'id': id}).catchError((_) => <String, dynamic>{}));
    });

    final tot = DateTime.now().add(geduld);
    var gemeld = false;
    while (DateTime.now().isBefore(tot)) {
      // Wacht er iemand op geluid ([klinkt]) en klinkt het nog niet, dan elke halve seconde: de pc laat
      // een vlot nummer na 2 à 4 s klinken, en een peiling om de drie seconden at daar de helft van op.
      await Future<void>.delayed(klinkt != null && !gemeld ? kPeilritmeVoorGeluid : peilritme);
      if (ronde != _ronde || gestopt) return null; // de radio is intussen afgesloten, of de proef is voorbij
      Map<String, dynamic> a;
      try {
        a = await c.ask('/api/radio', {'op': 'stand', 'id': id});
      } on RemoteException catch (e) {
        // Een koppeling die onderweg verloopt is geen gemiste peiling: dan hoort de pc ons niet meer,
        // en bleef deze plek acht minuten bezet (tweede beoordeling van 26-09-2026).
        if (e.isUnauthorized) throw RadioLaterOpnieuw(radioLaterBijStatus(e.statusCode)!);
        continue; // een gemiste peiling is geen mislukte haal
      } catch (_) {
        continue;
      }
      final stand = a['stand'];
      final groei = a['groei'];
      if (a['deel'] case final num deel) voortgang?.call(deel.toDouble().clamp(0, 1));
      if (stand == 'onderweg' && !gemeld && groei is String && groei.isNotEmpty && klinkt != null) {
        gemeld = true;
        klinkt(groei);
      }
      if (stand == 'onderweg') continue;
      // Soulseek op de pc doet even niet mee: geen mislukte plek, straks opnieuw. Een oudere pc kent
      // dit antwoord niet en zegt 'mislukt', en dan is het zoals het altijd was.
      if (stand == 'later') throw const RadioLaterOpnieuw('Soulseek op de pc doet even niet mee');
      // 'eigen': geland op muziek die je al had — zie `RadioAlGehad` aan de kant van de pc. Klinken
      // wel, opruimen nooit: zie [AlVanJou].
      final eigen = stand == 'eigen';
      if (stand != 'klaar' && !eigen) return null;

      // Het bestand staat op de PC, dus komt het hierheen via de catalogus. Stil verversen: dit
      // gebeurt terwijl je luistert, en een scanbalk over het scherm hoort daar niet bij.
      //
      // Opzoeken op het ID dat de pc noemt, en NIET op artiest + titel. Dat laatste deed dit eerst, en
      // het vond dan het eerste nummer met die naam: bij een album-versie die je al had en een single
      // die de radio net ophaalde was dat JOUW album-versie — die dan als "door de radio gehaald"
      // gold, met een duim omlaag en een plek in het opruimoverzicht. Gevonden in de review van
      // 26-09-2026. Een oudere pc noemt geen id; dan blijft het zoals het was.
      final trackId = a['trackId'];
      if (trackId is! String || trackId.isEmpty) {
        try {
          await library.loadRemote(quiet: true, vers: true);
        } catch (_) {
          return null;
        }
        // Een oudere pc noemt geen id, en dan is op naam niet te zeggen of dit het gehaalde bestand
        // is of JOUW exemplaar met dezelfde naam — een oudere pc haalt juist wanneer je een ANDERE
        // lengte hebt (Move On Baby: jouw album van 4:51, de single van 3:40). Dus klinken wel, maar
        // als van jou: nooit een duim die het weggooit, nooit in het opruimoverzicht (derde
        // beoordeling van 26-09-2026 — eerst ging zo je albumversie standaard naar de prullenbak).
        final t = library.ownedTrack(plek.artiest, plek.titel);
        if (t != null) throw AlVanJou(t);
        return null;
      }
      // Een paar keer, en niet één: staat het er nog niet, dan is dat een catalogus die achterloopt,
      // en een plek die dan opgeeft laat een bestand op de pc achter dat nergens meer genoteerd staat
      // — geen duim, geen opruimen (eindbeoordeling van 26-09-2026).
      for (var poging = 0; poging < kCatalogusPogingen; poging++) {
        if (poging > 0) await Future<void>.delayed(catalogusRitme);
        if (ronde != _ronde) return null;
        try {
          await library.loadRemote(quiet: true, vers: true);
        } catch (_) {
          continue;
        }
        for (final t in library.tracks) {
          if (library.gedeeldId(t.path) != trackId) continue;
          // Zijn hoes meteen, en niet pas bij de volgende verandering van de catalogus.
          library.hoesNaLanding(t);
          if (eigen) throw AlVanJou(t);
          return t;
        }
      }
      return null; // het staat er nog steeds niet — liever een gemiste plek dan een verkeerd bestand
    }
    // De tijd is om: zeggen dat het niet meer hoeft. Anders haalde de pc gewoon door en landde het nummer zonder dat een
    // radio het kende — niet op proef, nooit in het opruimoverzicht (21-11-2026: 51 van de 67). Niet afwachten: de radio
    // gaat verder met de volgende plek.
    unawaited(c.ask('/api/radio', {'op': 'laatvallen', 'id': id}).catchError((_) => <String, dynamic>{}));
    return null;
  }

  @override
  Future<bool> vergeet(
      {required String pad, required String artiest, required String titel}) async {
    // Twee dingen, en de eerste kan de telefoon zelf: [LibraryStore.removeTracks] stuurt op een
    // gekoppeld toestel een `removeTracks` naar de pc, met het stream-adres vertaald naar het id dat
    // de pc kent. Het bestand gaat daar van de schijf en de catalogus is meteen bij.
    await library.removeTracks([pad], fromDisk: true, naarPrullenbak: true);
    // De catalogus is na het verzoek opnieuw geladen: staat het er nog, dan kon de pc het niet weg.
    final weg = !library.tracks.any((t) => t.path == pad);
    if (!weg) return false;
    // En dan de verlanglijst, want die staat óók op de pc. Zonder dit haalt `sweepLosslessWants`
    // straks alsnog de FLAC van een nummer dat je zojuist hebt weggegooid. Stil bij een fout: het
    // bestand is dan al weg, en daar hoort geen melding meer bij.
    final c = clientOf();
    if (c == null) return true;
    try {
      await c.ask('/api/radio', {'op': 'vergeetwens', 'artiest': artiest, 'titel': titel});
    } catch (_) {/* een oudere pc kent deze op nog niet; het wissen zelf is al gebeurd */}
    return true;
  }
}
