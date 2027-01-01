/// What the lockscreen, Control Center and the media keys see.
///
/// libmpv plays the audio; this only tells the system what is playing and hands the buttons back
/// to [PlayerStore]. It is the one thing the SwiftUI app got for free from AVFoundation, and the
/// price of having a single codebase — so it is written once, here, rather than lived without.
///
/// Only where a system asks for it: iOS, macOS and Android. On Windows the app has its own window
/// with its own buttons, and `audio_service` has nothing to talk to there.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'auto_bladeren.dart';
import 'auto_hoezen.dart';
import 'inspraak.dart' show inspraakLuistert;
import 'models.dart';
import 'opdracht_herkomst.dart';
import 'paths.dart';
import 'player.dart';
import 'tv.dart' show isTv;
import 'volgbron.dart' show Afstandsvolume, kVolumeStap;
import 'warm_log.dart';

/// Waar de boom voor Android Auto vandaan komt. Null = geen bladeren; de app is dan zichtbaar in de
/// auto maar leeg — precies de toestand van vóór 11-08-2026.
///
/// Een functie en geen momentopname: een scan of een download verandert de bibliotheek onder de app
/// door, en Auto vraagt telkens opnieuw. Een kopie zou je door de bibliotheek van gisteren laten
/// bladeren.
///
/// Als losse haak in deze module en niet als veld op de handler: die wordt binnen `AudioService.init`
/// gebouwd, dus `main` heeft er nooit een verwijzing naar — en de handler is met opzet alleen voor
/// tests zichtbaar.
AutoBron Function()? autoBladerBron;

/// Voor het beginpunt van "Alles schudden". Zie [autoStartIndex].
final _rnd = Random();

/// De onderbrekingen, in hetzelfde logboek als wat de speler onderweg besluit.
///
/// Naast `AFGEBROKEN` in speler.log, want in de auto horen ze bij elkaar: de vraag is telkens
/// "waarom klonk het anders dan ik verwachtte". Een release-build slikt [debugPrint], dus zonder
/// dit is er van een demping die blijft hangen niets terug te vinden — alleen muziek die zachter
/// staat dan je hem gezet hebt.
final WarmLog? _audioLog = () {
  try {
    return WarmLog('$logDir${Platform.pathSeparator}speler.log');
  } catch (_) {
    return null;
  }
}();

/// Wat er moet gebeuren als iemand in de auto iets aantikt.
///
/// De index hoort erbij en is niet altijd 0: zie [autoStartIndex].
Future<void> Function(List<Track> rij, int start)? autoSpeel;

bool get _wantsSystemControls => Platform.isIOS || Platform.isMacOS || Platform.isAndroid;

/// Start publishing. Safe to call anywhere: it does nothing where there is nothing to publish to,
/// and a failure to register is never a reason for the app not to start.
///
/// [lokaal]: de speler van dit toestel, als [player] iets anders is (de `Volgbron` van de zones). De
/// audiofocus — een telefoontje, een navigatiestem — gaat altijd over wat HIER klinkt.
Future<void> initNowPlaying(NowPlayingSource player, {Uint8List? Function(Track)? cover, NowPlayingSource? lokaal}) async {
  if (!_wantsSystemControls) return;
  try {
    await AudioService.init(
      builder: () => NowPlayingHandler(player, cover),
      config: const AudioServiceConfig(
        // debridmusic, not debridmedia — this named a different app entirely. Harmless while
        // Android was switched off; the moment it is on, this string is the notification channel
        // the user sees in Android's own settings.
        androidNotificationChannelId: 'com.debridmusic.app.playback',
        androidNotificationChannelName: 'Afspelen',
        androidNotificationOngoing: true,
        // The adaptive launcher icon is the default here, and as a status-bar glyph it renders as a
        // white blob. The monochrome layer of that same icon is what the shape was drawn for.
        androidNotificationIcon: 'drawable/ic_launcher_monochrome',
        // Artwork goes to the system as a decoded Bitmap over Binder. An embedded FLAC cover is
        // routinely 1500x1500, which is about 9 MB as ARGB_8888 — parcelled on every track change.
        // That is how you get a TransactionTooLargeException and a now-playing card that vanishes.
        // Both dimensions are required together; audio_service asserts on it.
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
    await _claimAudioFocus(lokaal ?? player);
  } catch (e) {
    // A missing platform implementation, or a second init during a hot restart. The app plays
    // either way; only the lockscreen goes quiet.
    debugPrint('Now Playing unavailable: $e');
  }
}

/// Tell Android that this app is the one making sound, and listen for being told otherwise.
///
/// Nothing in this app asked for audio focus before. media_kit plays through libmpv's OpenSL ES
/// output, which never requests it, and `audio_service` does not either — it publishes what is
/// playing, it does not arbitrate who may play. On a phone that is merely impolite. On a television
/// it is wrong in a way you notice every day: start Netflix from the Android TV home screen while a
/// record is on and both come out of the same HDMI cable at once, and nothing pauses for the
/// Assistant either.
///
/// `becomingNoisy` is the other half — on a TV that is the AVR being switched off or the input
/// changing, which should stop the music rather than leave it playing to nobody.
/// Wat er met de muziek moet gebeuren als iets anders geluid wil maken.
enum Onderbreking { niets, pauzeren, hervatten, dempen, ontdempen }

/// De regel, als pure functie zodat er een toets op past zonder auto, telefoon of speler.
///
/// **Wat er hiervoor stond: pauzeren bij álles, en nooit meer hervatten.** In een auto is dat
/// precies de ergernis die je elke rit hebt: Waze zegt "sla rechtsaf", de muziek valt stil en komt
/// niet terug. Terwijl het systeem het onderscheid gewoon meestuurt en niemand ernaar keek.
///
/// De drie soorten betekenen elk iets anders:
///
/// * [AudioInterruptionType.duck] — iets korts praat er even doorheen. Zachter zetten is beleefd;
///   pauzeren is te veel, want het duurt twee seconden.
/// * [AudioInterruptionType.pause] — een gesprek of een andere speler. Pauzeren, en achteraf weer
///   verder waar je was.
/// * [AudioInterruptionType.unknown] — we weten niet waaróm het stopte. Dan achteraf uit zichzelf
///   weer beginnen is erger dan stil blijven: dat is muziek die opeens aangaat in een stille auto.
///   Op dit bericht komt ook nooit een eind; wat er daarna wél mag, staat bij [StilteWacht].
///
/// [zelfGepauzeerd] is de tweede helft van dezelfde voorzichtigheid: alleen hervatten wat wíj hebben
/// stilgezet. Wie zelf op pauze drukte terwijl er een gesprek binnenkwam, wil niet dat het daarna
/// alsnog begint te spelen.
Onderbreking bijOnderbreking({
  required bool begint,
  required AudioInterruptionType soort,
  required bool speelt,
  required bool zelfGepauzeerd,
  bool inspraak = false,
}) {
  if (begint) {
    // Je spreekt iets in: het toestel vraagt het geluid voor zijn eigen spraakherkenning. De muziek staat dan al
    // zachter (Saber, 16-12-2026: "zachter", niet stil).
    if (!speelt || inspraak) return Onderbreking.niets;
    return soort == AudioInterruptionType.duck ? Onderbreking.dempen : Onderbreking.pauzeren;
  }
  return switch (soort) {
    AudioInterruptionType.duck => Onderbreking.ontdempen,
    AudioInterruptionType.pause =>
      zelfGepauzeerd ? Onderbreking.hervatten : Onderbreking.niets,
    AudioInterruptionType.unknown => Onderbreking.niets,
  };
}

/// Wat er na een blijvend focusverlies moet gebeuren, per meting.
enum NaVerlies { wachten, hervatten, opgeven }

/// Of de muziek stilstaat omdat een andere app geluid maakt, en we van plan zijn terug te komen: na
/// een blijvend verlies tot het stil is ([StilteWacht]), na een tijdelijk verlies tot het
/// eindbericht komt.
///
/// Zolang dit aan staat meldt [NowPlayingHandler] aan het systeem "bezig" (bufferen) in plaats van
/// "gepauzeerd". Dat is geen cosmetica. Bij "gepauzeerd" verlaat de mediadienst de voorgrond, en een
/// app op de achtergrond zonder voorgronddienst krijgt van Android 16 geen audiofocus meer — en mag
/// die dienst ook niet opnieuw starten. Gemeten op 22-09-2026 bij de eerste hervatting van 3.9.406:
///
///     AudioHardening focus request for req 1 ignored for com.debridmusic.app, level: partial
///     startForegroundService() not allowed due to mAllowStartForeground false
///
/// De muziek speelde daarna zonder focus: TikTok vroeg hem op, YouTube verloor hem, en DebridMusic
/// speelde dwars door de video heen. En na een TIJDELIJK verlies hetzelfde, nagemeten op 3.9.407:
/// TikTok pauzeerde de muziek netjes en gaf hem terug, maar de mediadienst was intussen van de
/// voorgrond af, mocht niet terug ("Background started FGS: Disallowed", twee keer), en de muziek
/// speelde daarna zonder dienst verder.
///
/// Alleen zolang er een onderbreking loopt — hoogstens [StilteWacht.venster] of een half uur — en
/// niet bij elke pauze:
/// een dienst die bij élke pauze op de voorgrond blijft, houdt ook zijn wakelock vast
/// (`exitForegroundState` in audio_service laat dat pas los), en dan slaapt de telefoon niet meer.
bool _onderbroken = false;

/// Of het vergrendelscherm nu "speelt" toont: ook tijdens een wissel of een onderbreking ([NowPlayingHandler]). Voor de
/// muziekwidget (widget_brug.dart), die dan ook moet blijven draaien.
final ValueNotifier<bool> toontSpelend = ValueNotifier(false);

/// Laat de handler opnieuw publiceren als [_onderbroken] wisselt. Gezet door [NowPlayingHandler].
void Function()? _herpubliceer;

/// Stopt het wachten vanuit de handler: een druk op pauze of stop terwijl we wachten.
void Function(String reden)? _stopWachtVanBuiten;

/// Alleen voor toetsen: de wachtstand zetten zonder platformkanaal.
@visibleForTesting
void zetOnderbrokenVoorToets(bool aan) {
  _onderbroken = aan;
  _herpubliceer?.call();
}

/// Wacht na een blijvend focusverlies tot niemand anders nog geluid maakt, en zegt dan: hervat.
///
/// **Waarom dit er is.** Op [AudioInterruptionType.unknown] stuurt Android geen eindbericht, dus
/// [bijOnderbreking] laat het daarna stil. Geteld op 22-09-2026 in speler.log van de telefoon: 129
/// blijvende verliezen tijdens het spelen, over 30 dagen. Daarvan vielen er 28 samen met een
/// uitgangswissel — de auto: Android Auto en de Renault — en **101 met niets**. Nagespeeld met de
/// buds in: YouTube Shorts vraagt de focus blijvend (`req=1`) en geeft hem na het verlaten van de
/// app niet terug. `dumpsys audio` toonde YouTube bovenaan de focusstapel zonder één speler; de
/// muziek wachtte op een bericht dat nooit komt. Instagram Reels en TikTok vragen hem tijdelijk
/// en werkten al: die sturen wél een eindbericht.
///
/// **Alleen als er sindsdien niets aan de uitgangen veranderde**, en daarom blijft de zorg van
/// [bijOnderbreking] over een stille auto gewoon gelden: daar komt of gaat altijd een uitgang. Dat
/// bewaakt de aanroeper — die stopt deze wacht bij elke uitgangswissel en bij `becomingNoisy`.
///
/// **[stilteNodig] aaneen, en niet de eerste stille meting.** Tussen twee Shorts valt het geluid
/// korter dan een seconde weg, en een app die de focus vraagt begint pas daarna te spelen. Pakte de
/// muziek de focus in zo'n gat terug, dan pauzeert de video die jij aan het kijken bent.
///
/// **[venster]:** speelt er na tien minuten nog steeds iets anders, dan ben je overgestapt, en dan
/// komt de muziek niet meer uit zichzelf terug.
class StilteWacht {
  StilteWacht({
    this.stilteNodig = const Duration(seconds: 6),
    this.venster = const Duration(minutes: 10),
    this.rustVooraf = const Duration(seconds: 15),
  });

  final Duration stilteNodig;
  final Duration venster;

  /// Zo lang moeten de uitgangen vóór het verlies stil gelegen hebben. In de auto komt de wissel
  /// soms net ervóór: op 22-09-2026 kwam de Renault om 16:39:13 en 16:39:18 erbij, en viel de focus
  /// om 16:39:24 weg.
  final Duration rustVooraf;
  DateTime? _sinds;
  DateTime? _stilSinds;

  /// Waarom de laatste wacht ophield, voor het logboek.
  String waarom = '';

  bool get wacht => _sinds != null;

  /// Begint te wachten, tenzij er vlak ervoor een uitgang bij of af kwam — dan is het de auto of de
  /// buds, en blijft het stil zoals altijd. Geeft terug of er gewacht wordt.
  bool begin(DateTime nu, {DateTime? laatsteUitgangswissel}) {
    _stilSinds = null;
    if (laatsteUitgangswissel != null && nu.difference(laatsteUitgangswissel) < rustVooraf) {
      _sinds = null;
      waarom = 'uitgang veranderde ${nu.difference(laatsteUitgangswissel).inSeconds}s ervoor';
      return false;
    }
    _sinds = nu;
    waarom = '';
    return true;
  }

  void stop(String reden) {
    if (_sinds != null) waarom = reden;
    _sinds = null;
    _stilSinds = null;
  }

  /// Eén meting: [andereSpeelt] is `AudioManager.isMusicActive()` — terwijl wij stil staan telt
  /// alleen wat een ándere app afspeelt — en [wijSpelen] is de eigen speler.
  NaVerlies tik(DateTime nu, {required bool andereSpeelt, required bool wijSpelen}) {
    final sinds = _sinds;
    if (sinds == null) return NaVerlies.opgeven;
    if (wijSpelen) {
      stop('je speelde zelf weer');
      return NaVerlies.opgeven;
    }
    if (nu.difference(sinds) > venster) {
      stop('na ${venster.inMinutes} min nog steeds bezet');
      return NaVerlies.opgeven;
    }
    if (andereSpeelt) {
      _stilSinds = null;
      return NaVerlies.wachten;
    }
    final stil = _stilSinds ??= nu;
    if (nu.difference(stil) < stilteNodig) return NaVerlies.wachten;
    stop('hervat');
    return NaVerlies.hervatten;
  }
}

/// Hoe het vragen om focus afliep. [gestopt]: de muziek stond intussen stil, of er kwam een nieuwere
/// aanvraag — die vraagt dan zelf.
enum FocusUitkomst { gekregen, geweigerd, gestopt }

/// De wachttijden voor een nieuwe poging na een geweigerde focusaanvraag, samen 44 seconden: lang
/// genoeg voor een dienst die net op de voorgrond komt of een auto die net verbonden is, kort
/// genoeg om niet de hele rit te blijven aandringen.
const focusHerkansingen = [
  Duration(seconds: 1),
  Duration(seconds: 3),
  Duration(seconds: 10),
  Duration(seconds: 30),
];

/// Vraagt de audiofocus, en vraagt hem na een "nee" opnieuw — en dan ook ECHT opnieuw.
///
/// **Wat er op 02-12-2026 misging, in de auto.** Om 15:17:05 weigerde Android de focus één keer
/// (`FOCUS GEWEIGERD bij afspelen` in speler.log; het enige "nee" in een maand logboek). Daarna
/// speelde de app twee uur zonder focus: in Android Auto liep het nummer door zonder geluid, met
/// de buds was het gewoon te horen. Pauzeren en weer spelen hielp niet, en `dumpsys audio` liet
/// zien waarom: tussen 16:41 en 17:18 vroeg com.debridmusic.app de focus **geen enkele keer** aan,
/// terwijl Android Auto (`gearhead`, req=1) en daarna de Tidal-app hem wél vroegen en kregen. Geen
/// enkele `ONDERBREKING`-regel meer na 15:04 — je kunt niet verliezen wat je niet hebt.
///
/// **De oorzaak zit in audio_session 0.2.4**, `AndroidAudioManager.kt` `requestAudioFocus`: die
/// bewaart de aanvraag in `audioFocusRequest` vóórdat Android antwoordt, en laat hem bij een "nee"
/// staan. Elke volgende aanvraag ziet dan `audioFocusRequest != null` en antwoordt meteen `true`,
/// zonder Android iets te vragen. Pas `abandonAudioFocus` maakt hem weer leeg; dat gebeurde die dag
/// om 17:18:14. Daarom laat [laatLos] (`setActive(false)`) na elk "nee" die aanvraag los — een
/// focus loslaten die je nooit kreeg doet bij Android niets.
///
/// **Daarna een herkansing**, behalve als [opnieuw] uit staat: een weigering komt doorgaans doordat
/// de app op dat moment op de achtergrond stond zonder voorgronddienst (Androids `AudioHardening`,
/// zie [_onderbroken]), en dat is een tel later voorbij. Alleen zolang [speelt] waar is: wie
/// intussen pauzeert, vraagt bij de volgende druk op spelen gewoon zelf opnieuw.
Future<FocusUitkomst> vraagFocusMetHerkansing({
  required Future<bool> Function() vraag,
  required Future<void> Function() laatLos,
  required bool Function() speelt,
  List<Duration> herkansingen = focusHerkansingen,
  bool opnieuw = true,
  String erbij = '',
  void Function(String regel)? log,
  Future<void> Function(Duration)? wacht,
}) async {
  final slaap = wacht ?? (Duration d) => Future<void>.delayed(d);
  for (var poging = 1;; poging++) {
    if (await vraag()) {
      if (poging > 1) log?.call('FOCUS bij poging $poging: gekregen');
      return FocusUitkomst.gekregen;
    }
    await laatLos();
    final volgende = opnieuw && poging <= herkansingen.length ? herkansingen[poging - 1] : null;
    log?.call('FOCUS GEWEIGERD bij afspelen$erbij (poging $poging)'
        '${volgende == null ? '' : ' — opnieuw over ${volgende.inSeconds}s'}');
    if (volgende == null) return FocusUitkomst.geweigerd;
    if (!speelt()) return FocusUitkomst.gestopt;
    await slaap(volgende);
    if (!speelt()) return FocusUitkomst.gestopt;
  }
}

Future<void> _claimAudioFocus(NowPlayingSource player) async {
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    var zelfGepauzeerd = false;

    /// Vangnet voor een demping die nooit meer opgeheven wordt.
    ///
    /// Het dempen hangt aan twee berichten: één als er iets doorheen komt praten, en één als het
    /// klaar is. Blijft dat tweede bericht weg — de oordopjes vallen weg terwijl de navigatiestem
    /// praat, de andere app wordt afgeschoten — dan blijft de muziek op een kwart staan tot de app
    /// opnieuw start. Dat is precies het beeld van "het volume verandert soms vanzelf", en er is
    /// niets op het scherm dat het verklaart.
    ///
    /// 45 seconden: een navigatie-instructie duurt seconden, dus wie hier aankomt is een bericht
    /// kwijt. Erger dan te vroeg ontdempen (iemand praat even door je muziek heen) is te laat: een
    /// hele rit op een kwart volume.
    Timer? dempingVangnet;

    // Na een blijvend verlies: elke seconde kijken of er nog iemand anders speelt. Zie [StilteWacht].
    // Alleen op een Android-telefoon: `isMusicActive` bestaat alleen daar, en op een tv is het
    // hervatten na een film in de woonkamer een andere vraag dan na een filmpje in je oortjes.
    final stilte = StilteWacht();
    Timer? stilteKlok;
    DateTime? laatsteUitgangswissel;

    /// Of de volgende focusaanvraag die van een hervatting uit zichzelf is. Zie [vraagFocus].
    var hervatUitWacht = false;

    void zetWacht(bool aan) {
      if (_onderbroken == aan) return;
      _onderbroken = aan;
      _herpubliceer?.call();
    }

    // Het wachten opgeven: vanaf hier is het een gewone pauze, en mag de dienst van de voorgrond af.
    void stopWacht(String reden) {
      stilteKlok?.cancel();
      stilteKlok = null;
      zetWacht(false);
      if (!stilte.wacht) return;
      stilte.stop(reden);
      _audioLog?.line('HERVATTEN OPGEGEVEN — $reden');
    }

    // Van buitenaf is het altijd jouw eigen druk op pauze of stop, en dan hoort er ook na het
    // eindbericht van een gesprek niets meer vanzelf te beginnen — dat belooft [bijOnderbreking].
    _stopWachtVanBuiten = (reden) {
      zelfGepauzeerd = false;
      stopWacht(reden);
    };

    // Moet vóór het pauzeren lopen: de handler publiceert bij die pauze, en ziet hij de wachtstand
    // dan nog niet, dan meldt hij "gepauzeerd" en verlaat de dienst alsnog de voorgrond.
    void startWacht() {
      if (!Platform.isAndroid || isTv) return;
      stilteKlok?.cancel();
      stilteKlok = null;
      final verloren = DateTime.now();
      if (!stilte.begin(verloren, laatsteUitgangswissel: laatsteUitgangswissel)) {
        _audioLog?.line('NIET WACHTEN — ${stilte.waarom}');
        return;
      }
      zetWacht(true);
      _audioLog?.line('WACHT OP STILTE na blijvend verlies');
      var meet = false;
      stilteKlok = Timer.periodic(const Duration(seconds: 1), (klok) async {
        if (meet) return;
        meet = true;
        try {
          final ander = await AndroidAudioManager().isMusicActive();
          if (klok != stilteKlok) return; // intussen gestopt of opnieuw begonnen
          switch (stilte.tik(DateTime.now(), andereSpeelt: ander, wijSpelen: player.playing)) {
            case NaVerlies.wachten:
              break;
            case NaVerlies.hervatten:
              klok.cancel();
              stilteKlok = null;
              _audioLog?.line('HERVAT — niemand speelt meer,'
                  ' ${DateTime.now().difference(verloren).inSeconds}s na het verlies');
              if (zelfGepauzeerd && !player.playing) {
                zelfGepauzeerd = false;
                hervatUitWacht = true;
                // De wachtstand blijft aan tot de speler écht speelt — de luisteraar hieronder
                // zet hem uit. Ging hij hier al uit, dan meldt de handler één tel "gepauzeerd" en
                // is de voorgrond alsnog weg. Komt de speler niet op gang, dan na tien seconden.
                player.playPause();
                Timer(const Duration(seconds: 10), () {
                  if (_onderbroken && !player.playing) {
                    hervatUitWacht = false;
                    zetWacht(false);
                    _audioLog?.line('HERVATTEN LUKTE NIET — de speler kwam niet op gang');
                  }
                });
              } else {
                zetWacht(false);
              }
            case NaVerlies.opgeven:
              klok.cancel();
              stilteKlok = null;
              zetWacht(false);
              _audioLog?.line('HERVATTEN OPGEGEVEN — ${stilte.waarom}');
          }
        } catch (e) {
          // Kan het systeem het niet zeggen, dan het oude gedrag: stil blijven.
          stopWacht('isMusicActive faalde: $e');
        } finally {
          meet = false;
        }
      });
    }

    // Een TIJDELIJK verlies — TikTok, Reels, een gesprek. Het eindbericht komt vanzelf, maar tot dan
    // moet de dienst op de voorgrond blijven, anders mag het hervatten daarna niet (zie
    // [_onderbroken]). Een half uur als vangnet voor een eindbericht dat onderweg zoekraakt.
    Timer? onderbrekingKlok;
    void startOnderbreking() {
      if (!Platform.isAndroid) return;
      zetWacht(true);
      onderbrekingKlok?.cancel();
      onderbrekingKlok = Timer(const Duration(minutes: 30), () {
        if (_onderbroken && !player.playing && !stilte.wacht) {
          zetWacht(false);
          _audioLog?.line('ONDERBREKING duurde een half uur zonder eindbericht — gewone pauze');
        }
      });
    }

    // Nam de herkenner het geluid over terwijl er muziek speelde? Zie onder [vraagFocus].
    var focusNaInspraak = false;

    session.interruptionEventStream.listen((event) {
      final besluit = bijOnderbreking(
        begint: event.begin,
        soort: event.type,
        speelt: player.playing,
        zelfGepauzeerd: zelfGepauzeerd,
        inspraak: inspraakLuistert.value,
      );
      if (event.begin && inspraakLuistert.value && player.playing) focusNaInspraak = true;
      // Elke onderbreking op een regel. Zonder dit is "het volume verandert soms" niet te scheiden
      // van "de oordopjes doen iets": beide zie je alleen aan het resultaat. Zie speler.log.
      _audioLog?.line('ONDERBREKING ${event.begin ? "begint" : "eindigt"}'
          ' soort=${event.type.name} speelt=${player.playing}'
          ' zelfGepauzeerd=$zelfGepauzeerd → ${besluit.name}');
      switch (besluit) {
        case Onderbreking.pauzeren:
          zelfGepauzeerd = true;
          if (event.type == AudioInterruptionType.unknown) startWacht();
          if (event.type == AudioInterruptionType.pause) startOnderbreking();
          player.playPause();
        case Onderbreking.hervatten:
          zelfGepauzeerd = false;
          player.playPause();
        case Onderbreking.dempen:
          player.zetDemping(true);
          dempingVangnet?.cancel();
          dempingVangnet = Timer(const Duration(seconds: 45), () {
            _audioLog?.line('DEMPING stond 45s aan zonder eindbericht — zelf opgeheven');
            player.zetDemping(false);
          });
        case Onderbreking.ontdempen:
          dempingVangnet?.cancel();
          dempingVangnet = null;
          player.zetDemping(false);
        case Onderbreking.niets:
          break;
      }
    });
    session.becomingNoisyEventStream.listen((_) {
      // De koptelefoon of de bluetoothspeaker viel weg. Niet hervatten als hij terugkomt: dan
      // begint de muziek uit de telefoonluidspreker in een stille kamer.
      _audioLog?.line('UITGANG VALT WEG (becomingNoisy) speelt=${player.playing}');
      stopWacht('uitgang viel weg');
      zelfGepauzeerd = false;
      if (player.playing) player.playPause();
    });

    // **Welke uitgang er kwam of ging, op dezelfde tijdlijn als de onderbrekingen.**
    //
    // Zonder deze regel is `speler.log` de helft van een verhaal. Geteld op 13-09-2026 over een
    // volle dag luisteren: 145 onderbrekingen van soort `unknown` — definitief focusverlies — en
    // daar komt per definitie nooit een eindbericht achteraan, dus de muziek bleef 96 keer stil.
    // Ongeveer dertien per luisteruur, de hele dag door en niet in een piek bij het verbinden.
    //
    // Wat er NIET in stond is waardoor. Definitief verlies krijg je als een andere speler de focus
    // permanent opvraagt (`req=1` in `dumpsys audio`, en dat doen ze allemaal: Tidal, Android Auto,
    // Instagram) — maar óók bij een routewissel. En de Galaxy Buds3 Pro wisselen: bij het verbinden
    // staat er eerst klassiek A2DP en één seconde later LE Audio als actieve uitgang.
    //
    // Die twee zijn van buitenaf niet te onderscheiden. Met deze regel wel: staat er vlak voor een
    // `unknown` een uitgangswissel, dan is het de bluetoothroute; staat er niets, dan heeft een
    // andere app hem overgenomen en klopt het gedrag gewoon. Androids eigen focusgeschiedenis is
    // hiervoor te kort — die bewaart eenenveertig regels, geen luistersessie.
    session.devicesChangedEventStream.listen((e) {
      String noem(Set<AudioDevice> s) => s.isEmpty
          ? '-'
          : s.where((d) => d.isOutput).map((d) => '${d.name}(${d.type.name})').join(' + ');
      final erbij = noem(e.devicesAdded);
      final eraf = noem(e.devicesRemoved);
      // Alleen uitgangen: een microfoon die komt en gaat zegt hier niets en verstopt de rest.
      if (erbij == '-' && eraf == '-') return;
      _audioLog?.line('UITGANG erbij=[$erbij] eraf=[$eraf] speelt=${player.playing}');
      // Een uitgang erbij of eraf na een blijvend verlies: dan is het de auto of de buds, en niet
      // een app die de focus vasthoudt. Dan niet uit zichzelf hervatten — zie [StilteWacht].
      laatsteUitgangswissel = DateTime.now();
      // Alleen het wachten op STILTE: tijdens een gesprek wisselen de buds zelf van uitgang
      // (`bluetoothSco` erbij en eraf), en dat hoort het eindbericht van dat gesprek niet te kosten.
      if (stilte.wacht) stopWacht('uitgang veranderde');
    });

    // DE FOCUS OPVRAGEN OP HET MOMENT DAT ER IETS GAAT SPELEN, en niet één keer bij het opstarten.
    //
    // Dat laatste stond er, en het werkte niet: `setActive(true)` liep vóór er ooit een noot klonk.
    // Gemeten op 13-08-2026 met muziek aan: `dumpsys audio` toonde een LEGE focusstapel, en Samsung
    // zette er zelf een waarschuwing bij:
    //
    //   AudioHardening background playback would be muted for com.debridmusic.app, level: full
    //
    // Twee gevolgen. Andere apps weten niet dat ze moeten wijken. En wij krijgen nooit een
    // onderbreking, want je kunt niet verliezen wat je niet hebt -- de hele afhandeling hierboven
    // kwam dus nooit aan bod.
    //
    // De uitkomst wordt gelogd en niet weggegooid: focus kán geweigerd worden, en dan wil je dat
    // ergens kunnen zien in plaats van te moeten raden.
    var speeldeAl = false;
    // Eén aanvraag tegelijk: een "nee" laat de aanvraag los (zie [vraagFocusMetHerkansing]), en
    // liep er intussen een tweede, dan liet dat loslaten díe focus vallen. De ronde laat een
    // oudere aanvraag ophouden zodra er een nieuwere wacht.
    var focusKetting = Future<void>.value();
    var focusRonde = 0;
    Future<void> vraagFocus() {
      final uitWacht = hervatUitWacht;
      hervatUitWacht = false;
      final ronde = ++focusRonde;
      return focusKetting = focusKetting.then((_) async {
        if (ronde != focusRonde) return; // een nieuwere aanvraag staat al klaar
        try {
          final uitkomst = await vraagFocusMetHerkansing(
            vraag: () => session.setActive(true),
            laatLos: () => session.setActive(false),
            speelt: () => player.playing && ronde == focusRonde,
            // Wat we uit onszelf hervatten, krijgt geen herkansing: zie hieronder.
            opnieuw: !uitWacht,
            erbij: uitWacht ? ' na hervatten' : '',
            log: (regel) => _audioLog?.line(regel),
          );
          if (uitkomst == FocusUitkomst.gekregen) {
            if (uitWacht) _audioLog?.line('FOCUS na hervatten: gekregen');
            return;
          }
          if (uitkomst != FocusUitkomst.geweigerd) return;
          debugPrint('Audiofocus geweigerd; muziek speelt zonder voorrang.');
          // Wat we uit onszelf hervatten, speelt nooit zonder focus door: dan hoort geen enkele
          // andere app ons nog, en klinkt de volgende video dwars door de muziek heen — zie
          // [_onderbroken].
          if (uitWacht && player.playing) {
            player.pauzeer();
            _audioLog?.line('HERVAT TERUGGEDRAAID — zonder focus niet doorspelen');
          }
        } catch (e) {
          // Nooit een reden om niet te spelen, en de ketting mag niet blijven hangen op een fout.
          _audioLog?.line('FOCUS-AANVRAAG FAALDE: $e');
        }
      });
    }

    // Nam de herkenner het geluid helemaal over, dan komt er geen eindbericht. Vraag het zelf terug, anders speelt er
    // straks een filmpje dwars door de muziek heen. Langs dezelfde weg als bij afspelen: na een "nee" moet de aanvraag
    // los en opnieuw (zie [vraagFocusMetHerkansing]).
    inspraakLuistert.addListener(() {
      if (inspraakLuistert.value || !focusNaInspraak) return;
      focusNaInspraak = false;
      if (player.playing) unawaited(vraagFocus());
    });

    player.addListener(() {
      if (player.playing && !speeldeAl) {
        speeldeAl = true;
        unawaited(vraagFocus());
      } else if (!player.playing) {
        // Bij pauze houden we de focus vast. Hem teruggeven zou de auto laten denken dat er niets
        // meer speelt, en dan komt er na een gesprek geen weg terug.
        speeldeAl = false;
      }
      // Speelt hij weer — hervat, of jij drukte zelf op spelen — dan is het wachten voorbij. Pas
      // hier en niet eerder: zie [_onderbroken].
      if (player.playing && _onderbroken) _onderbroken = false;
    });
    if (player.playing) await vraagFocus();
  } catch (e) {
    // Never a reason not to play. Without focus the old behaviour is what you get back.
    debugPrint('Audio focus unavailable: $e');
  }
}

/// Public only so it can be tested without a platform channel: [AudioService.init] needs one, the
/// handler itself does not.
@visibleForTesting
class NowPlayingHandler extends BaseAudioHandler with SeekHandler {
  NowPlayingHandler(this.player, this.coverFor) {
    player.addListener(_onChanged);
    _herpubliceer = () {
      if (player.current != null) _publishState();
    };
    _onChanged();
  }

  /// Of we op stilte wachten terwijl er niets klinkt. Zie [_onderbroken].
  bool get _wacht => _onderbroken && !player.speeltErgens;

  /// Tussen twee nummers: het ene is AFGELOPEN en het volgende opent nog.
  ///
  /// **Gemeten op de Shield, 15-10-2026 17:03:24.** Saber keek in de instellingen van de Shield, dus
  /// speelde de app op de achtergrond. Aan het eind van "What Goes Around" meldde deze handler 0,2 s
  /// lang "gepauzeerd" (positie 449050 van 449050). audio_service haalt de dienst bij "gepauzeerd"
  /// van de voorgrond, de app zakte naar oom_adj 700, het systeem kwam geheugen tekort
  /// (`am_low_memory`) en schoot hem 0,4 s later af (`am_proc_died … com.debridmusic.app,700`). De
  /// muziek hield op, en bij terugkeer stond er "Niets aan het spelen".
  ///
  /// Daarom heet zo'n wissel "bezig", net als het wachten op stilte hierboven: dan blijft de dienst
  /// op de voorgrond. Een pauze midden in een nummer is gewoon een pauze, en komt er binnen
  /// [overgangDuur] geen volgend nummer (de wachtrij is op), dan alsnog.
  bool get _inOvergang => !player.speeltErgens && _overgangTot != null && DateTime.now().isBefore(_overgangTot!);
  DateTime? _overgangTot;
  Timer? _overgangKlok;

  /// Hoe lang een wissel "bezig" mag heten. Ruim boven de 0,4 s die het openen op de Shield kostte.
  @visibleForTesting
  static Duration overgangDuur = const Duration(seconds: 6);

  /// Stond het nummer aan zijn eind? Met een marge van 2 s: libmpv meldt het einde soms net ervoor.
  bool _aanHetEind(Duration positie, Duration duur) =>
      duur > Duration.zero && duur - positie <= const Duration(seconds: 2);

  void _beginOvergang() {
    _overgangTot = DateTime.now().add(overgangDuur);
    _overgangKlok?.cancel();
    // De wissel loopt vanzelf af op [_overgangTot]; de klok zorgt alleen dat de sessie het dan ook hoort.
    _overgangKlok = Timer(overgangDuur, () {
      if (player.current != null) _publishState();
    });
  }

  void _stopOvergang() {
    _overgangTot = null;
    _overgangKlok?.cancel();
    _overgangKlok = null;
  }

  final NowPlayingSource player;
  final Uint8List? Function(Track)? coverFor;


  /// What was last published, so the artwork is only written to disk when something the lockscreen
  /// SHOWS has changed — this listener fires on every position tick.
  ///
  /// The path alone is not enough. Correcting the artist of the track that is playing changes no
  /// path, so this used to suppress the republish and Control Center kept the old name until the
  /// next song. The signature covers exactly the four fields [_publishItem] puts on screen.
  String? _publishedSig;
  bool _lastPlaying = false;
  Duration _lastPosition = Duration.zero;
  Duration _lastDuur = Duration.zero;

  /// Ook shuffle en herhalen, anders loopt de auto achter op de app.
  ///
  /// De poort hieronder publiceert alleen bij een sprong in de positie of bij play/pauze — dat is
  /// met opzet, want deze luisteraar vuurt bij elke tik. Maar wie in de app op shuffle drukt
  /// verandert geen van beide, en dan blijft de knop in de auto in de oude stand staan.
  bool _lastShuffle = false;
  RepeatMode _lastRepeat = RepeatMode.off;

  /// Joined on a NUL, which cannot occur in any of the four. A printable separator would let a
  /// title that ends where an artist begins produce the signature of a different pair.
  static String _sigOf(Track t) => [t.path, t.title, t.artist, t.album].join('\u0000');

  /// Het volume dat de volumeknoppen nu regelen: null = het toestel zelf (zie [Afstandsvolume]).
  int? _gepubliceerdVolume;
  bool _volumeOoitGezet = false;

  /// Toont het vergrendelscherm een zone op afstand, dan regelen de volumeknoppen van de gsm HAAR volume
  /// (Saber, 21-10-2026). Android doet dat met "remote playback": de sessie zegt welk volume er is, en
  /// stuurt een druk op de knop naar [androidSetRemoteVolume] / [androidAdjustRemoteVolume].
  void _volgVolume() {
    final av = player is Afstandsvolume ? (player as Afstandsvolume).afstandsvolume : null;
    if (_volumeOoitGezet && av == _gepubliceerdVolume) return;
    _volumeOoitGezet = true;
    _gepubliceerdVolume = av;
    androidPlaybackInfo.add(av == null
        ? LocalAndroidPlaybackInfo()
        : RemoteAndroidPlaybackInfo(
            volumeControlType: AndroidVolumeControlType.absolute, maxVolume: 100, volume: av));
  }

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    final p = player;
    if (p is Afstandsvolume) (p as Afstandsvolume).zetAfstandsvolume(volumeIndex);
  }

  @override
  Future<void> androidAdjustRemoteVolume(AndroidVolumeDirection direction) async {
    final p = player;
    if (p is! Afstandsvolume) return;
    final a = p as Afstandsvolume;
    final nu = a.afstandsvolume;
    if (nu == null) return;
    a.zetAfstandsvolume(nu + direction.index * kVolumeStap);
  }

  void _onChanged() {
    _volgVolume();
    final track = player.current;
    if (track == null) {
      if (_publishedSig != null) {
        _publishedSig = null;
        mediaItem.add(null);
        playbackState.add(PlaybackState(processingState: AudioProcessingState.idle));
        toontSpelend.value = false;
      }
      return;
    }

    final sig = _sigOf(track);
    if (sig != _publishedSig) {
      _publishedSig = sig;
      unawaited(_publishItem(track));
    }

    // Position moves constantly; the system only needs it when it jumps or when play/pause flips.
    // Publishing every tick makes the lockscreen scrubber stutter and wakes the OS needlessly.
    //
    // Wat er KLINKT, niet wat libmpv doet -- anders staat deze poort tijdens het casten op slot.
    // Beide waarden stonden dan stil (stil, en op nul), dus er werd na de overdracht niets meer
    // gepubliceerd. Gemeten op de Shield: één druk op play/pauze pauzeerde de Sonos keurig, en
    // daarna deed geen enkele druk meer iets -- het systeem geloofde nog steeds dat er gespeeld
    // werd en stuurde dus telkens opnieuw "pauzeer", op een speaker die al stil was.
    final drift = (player.positieErgens - _lastPosition).inMilliseconds.abs();
    if (player.speeltErgens != _lastPlaying ||
        drift > 1200 ||
        player.shuffle != _lastShuffle ||
        player.repeat != _lastRepeat) {
      // Stil geworden aan het eind van het nummer: een wissel, geen pauze. Zie [_inOvergang]. De
      // vorige positie telt ook, want bij de melding kan het volgende nummer al op 0 staan.
      if (_lastPlaying && !player.speeltErgens) {
        final eind = _aanHetEind(player.positieErgens, player.duurErgens) ||
            _aanHetEind(_lastPosition, _lastDuur);
        if (eind) _beginOvergang();
      } else if (player.speeltErgens) {
        _stopOvergang();
      }
      _lastPlaying = player.speeltErgens;
      _lastPosition = player.positieErgens;
      _lastDuur = player.duurErgens;
      _lastShuffle = player.shuffle;
      _lastRepeat = player.repeat;
      _publishState();
    }
  }

  void _publishState() {
    toontSpelend.value = player.speeltErgens || _wacht || _inOvergang;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (player.speeltErgens) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        _shuffleKnop(),
        _herhaalKnop(),
      ],
      // setShuffleMode/setRepeatMode zeggen dat deze sessie de STANDEN kent. Dat is wat een
      // Automotive-hoofdunit (het scherm dat in de auto zelf zit) gebruikt om zijn eigen knoppen te
      // tekenen.
      //
      // Het is NIET wat Android Auto op een telefoon doet. Daar bleven de knoppen weg, gemeten in
      // de DHU: alleen vorige/play/volgende. Auto tekent op dat scherm custom actions — precies wat
      // Tidal op deze telefoon doet, te zien in `dumpsys media_session`: zijn sessie draagt
      // "Shuffle in-/uitschakelen" en "Beginnen met alle nummers herhalen" als custom action.
      // Vandaar allebei: de standen hierboven én de twee knoppen in [controls].
      systemActions: const {
        MediaAction.seek,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
      },
      androidCompactActionIndices: const [0, 1, 2],
      // Tijdens het wachten op stilte "bezig" en niet "gepauzeerd": dan blijft de mediadienst op de
      // voorgrond, en mag de app straks weer focus vragen. De knop zegt intussen gewoon "speel",
      // want er klinkt niets. Zie [_onderbroken].
      processingState: _wacht || _inOvergang ? AudioProcessingState.buffering : AudioProcessingState.ready,
      playing: toontSpelend.value,
      updatePosition: player.positieErgens,
      bufferedPosition: player.duurErgens,
      speed: player.speeltErgens ? 1.0 : 0.0,
      queueIndex: null,
      shuffleMode: player.shuffle
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: switch (player.repeat) {
        RepeatMode.one => AudioServiceRepeatMode.one,
        RepeatMode.all => AudioServiceRepeatMode.all,
        RepeatMode.off => AudioServiceRepeatMode.none,
      },
    ));
  }

  /// De namen waaronder de twee knoppen terugkomen in [customAction].
  static const knopShuffle = 'debridmusic.shuffle';
  static const knopHerhaal = 'debridmusic.herhaal';

  /// De shuffleknop, met de huidige stand in de tekening.
  ///
  /// Aan het pictogram te zien, want Auto tekent bij een custom action geen aan/uit-toestand: druk
  /// je erop zonder dat het plaatje verandert, dan weet je achter het stuur niet of je hem net aan
  /// of uit gezet hebt.
  MediaControl _shuffleKnop() => MediaControl.custom(
        androidIcon:
            player.shuffle ? 'drawable/ic_auto_shuffle_aan' : 'drawable/ic_auto_shuffle',
        label: player.shuffle ? 'Shuffle uit' : 'Shuffle aan',
        name: knopShuffle,
      );

  MediaControl _herhaalKnop() => MediaControl.custom(
        androidIcon: switch (player.repeat) {
          RepeatMode.one => 'drawable/ic_auto_herhaal_een',
          RepeatMode.all => 'drawable/ic_auto_herhaal_alles',
          RepeatMode.off => 'drawable/ic_auto_herhaal',
        },
        label: switch (player.repeat) {
          RepeatMode.one => 'Herhalen: dit nummer',
          RepeatMode.all => 'Herhalen: alles',
          RepeatMode.off => 'Herhalen uit',
        },
        name: knopHerhaal,
      );

  /// Een tik op een van die twee knoppen in de auto.
  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case knopShuffle:
        player.zetShuffle(!player.shuffle);
      case knopHerhaal:
        // Dezelfde ronde als de knop in de app: uit → alles → één → uit.
        player.zetHerhaal(switch (player.repeat) {
          RepeatMode.off => RepeatMode.all,
          RepeatMode.all => RepeatMode.one,
          RepeatMode.one => RepeatMode.off,
        });
      default:
        return super.customAction(name, extras);
    }
    // Meteen opnieuw publiceren, anders blijft het pictogram in de auto in de oude stand staan tot
    // er toevallig iets anders verandert.
    _publishState();
  }

  /// Shuffle vanuit de auto.
  ///
  /// Een stand en geen omschakeling: zie [NowPlayingSource.zetShuffle] voor waarom dat verschil
  /// hier telt. `group` bestaat in de norm maar niet in deze app — alles wat niet "geen" is, is
  /// gewoon schudden.
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    player.zetShuffle(shuffleMode != AudioServiceShuffleMode.none);
    _publishState();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    player.zetHerhaal(switch (repeatMode) {
      AudioServiceRepeatMode.none => RepeatMode.off,
      AudioServiceRepeatMode.one => RepeatMode.one,
      // `group` hoort bij wachtrijen die deze app niet kent; hetzelfde als "alles".
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => RepeatMode.all,
    });
    _publishState();
  }

  Future<void> _publishItem(Track track) async {
    Uri? art;
    try {
      final bytes = coverFor?.call(track) ?? player.currentCover;
      if (bytes != null && bytes.length > 100) {
        // Op Android via de eigen provider, en niet als `file:`-pad. Dit is geen voorkeur maar een
        // eis van `audio_service`: zijn `setMetadata` laadt de hoes alléén als de URI met `content:`
        // begint (of als er een `artCacheFile` meekomt) — in élk ander geval zet hij `artBitmap` op
        // null en gaat er geen plaatje mee de mediasessie in.
        //
        // Gevolg zolang dit een file:-URI was: een grijs vlak op het nu-speelt-scherm in Android
        // Auto, en om precies dezelfde reden ook geen hoes op het vergrendelscherm. Het viel niet op
        // omdat de app in zijn eigen schermen wél een hoes toont — die leest de bytes rechtstreeks.
        art = autoHoesUri(bytes) ?? await _artFile(bytes);
      }
    } catch (_) {
      // No cover is a cosmetic loss; the title still shows.
    }
    mediaItem.add(MediaItem(
      id: track.path,
      title: track.title,
      artist: track.artist,
      album: track.album.isEmpty ? null : track.album,
      duration: track.duration ?? player.duration,
      artUri: art,
    ));
    _publishState();
  }

  /// The system wants a URL for the artwork, not bytes — so the cover goes to a file named after
  /// its own contents. Same cover, same file: an album played twice writes nothing the second
  /// time, and the folder cannot grow past one file per distinct cover.
  Future<Uri?> _artFile(Uint8List bytes) async {
    final dir = appSubdir('nowplaying');
    final file = File('${dir.path}${Platform.pathSeparator}'
        '${md5.convert(bytes).toString().substring(0, 16)}.jpg');
    if (!await file.exists()) await file.writeAsBytes(bytes);
    return Uri.file(file.path);
  }

  // The store has one toggle, the system sends two distinct commands. Checking the state first is
  // not a nicety: a "play" arriving while already playing would otherwise pause the music, which
  // is exactly what happens when a headset reconnects and asks for playback.
  @override
  Future<void> play() async => vanKant(Opdrachtkant.mediaknop, player.speelAf);

  @override
  Future<void> pause() async {
    // Pauze tijdens een wissel: dan wil je stilte, en meldt de sessie dat ook meteen.
    if (_inOvergang) {
      _stopOvergang();
      _publishState();
    }
    // Pauze terwijl we op stilte wachten: dan wil je het ook zo laten, en wordt het een gewone pauze.
    if (_wacht) {
      _stopWachtVanBuiten?.call('je drukte zelf op pauze');
      _onderbroken = false;
      _publishState();
      return;
    }
    vanKant(Opdrachtkant.mediaknop, player.pauzeer);
  }

  /// Een tik op de knop van de oordopjes.
  ///
  /// Terwijl we op stilte wachten denkt het systeem dat er gespeeld wordt (zie [_publishState]) en
  /// maakt het van die tik "pauze". Maar wat je dan hoort is stilte, en wie in stilte op de knop
  /// drukt, wil muziek.
  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    if (button == MediaButton.media && _wacht) return play();
    return super.click(button);
  }

  /// Van buiten de app (koptelefoon, auto, vergrendelscherm, melding): zo staat het in schud.log ([kVerderMediaknop]).
  @override
  Future<void> skipToNext() {
    // Alleen de speler van dit toestel: volgt het een ander toestel (Volgbron), dan gaat de knop daarheen.
    if (player case final PlayerStore p) p.verderOmdat(kVerderMediaknop);
    return vanKant(Opdrachtkant.mediaknop, player.next);
  }

  @override
  Future<void> skipToPrevious() => vanKant(Opdrachtkant.mediaknop, player.prev);

  @override
  Future<void> seek(Duration position) async => vanKant(Opdrachtkant.mediaknop, () => player.seek(position));

  @override
  Future<void> stop() async {
    if (_onderbroken) {
      _stopWachtVanBuiten?.call('gestopt');
      _onderbroken = false;
    }
    vanKant(Opdrachtkant.mediaknop, player.pauzeer);
    await super.stop();
  }

  // ── Android Auto ───────────────────────────────────────────────────────────
  //
  // Auto praat met de MediaBrowserService die audio_service al draait, en vraagt maar twee dingen:
  // "wat zit er onder deze knoop" en "speel dit id". De boom zelf staat in auto_bladeren.dart, als
  // pure functie, zodat hij te toetsen is zonder auto, telefoon of speler. Hier alleen de aansluiting.
  //
  // Zonder [autoBron] gebeurt er niets bijzonders: dan is de app in de auto zichtbaar maar leeg, en
  // dat is precies de toestand van vóór vandaag.

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    final bron = autoBladerBron?.call();
    if (bron == null) return const [];
    return autoKinderenMetLeegmelding(parentMediaId, bron);
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    final bron = autoBladerBron?.call();
    if (bron == null) return null;
    // Het item zelf komt uit de lijst waar het in staat; Auto vraagt hier bijvoorbeeld naar om een
    // hoes te tonen bij wat er speelt.
    for (final knoop in [AutoId.verder, AutoId.recent, AutoId.favorieten, AutoId.albums]) {
      for (final i in autoKinderen(knoop, bron)) {
        if (i.id == mediaId) return i;
      }
    }
    return null;
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    final bron = autoBladerBron?.call();
    if (bron == null) return;
    final rij = autoSpeellijstVoor(mediaId, bron);
    // Leeg betekent "hier valt niets te spelen". Dan hoort er NIETS te gebeuren — de vorige wachtrij
    // laten doorlopen leest achter het stuur als "hij speelt iets anders dan ik koos".
    if (rij.isEmpty) return;
    // "Alles schudden" is hetzelfde nummerlijstje met shuffle aan. Vóór het spelen, zodat de
    // wachtrij meteen geschud opgebouwd wordt in plaats van eerst op alfabet te beginnen.
    if (mediaId == AutoId.schudAlles) player.zetShuffle(true);
    await autoSpeel?.call(rij, autoStartIndex(mediaId, rij.length, _rnd.nextInt));
  }
}
