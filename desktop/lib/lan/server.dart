import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';

import '../boekje/aansluiten.dart' show boekjeVraag, magBoekje;
import '../boekje/boekje.dart' show Boekje;
import '../boekje/dienst.dart' show BoekjeDienst;
import '../dsp.dart';
import '../ai.dart';
import '../ai_lijst_vraag.dart' show AiLijstTaken;
import '../artiest_liedjes_dienst.dart' show ArtiestLiedjesDienst;
import '../artiestwie.dart' show ArtiestWijzer;
import '../catalog.dart' show CatalogService;
import '../cd_uitsnede.dart' show metCdMerk;
import '../discography_service.dart' show DiscographyService;
import '../audioformaten.dart' show alsFlacVersturen;
import '../beeldvorm.dart' show KopInstelling, KopScherm, kopSoort;
import '../album_facts.dart';
import '../cloud/device_identity.dart';
import '../downloadbron.dart';
import '../dsp_winkel.dart';
import '../echtheid_oordelen.dart' show toonBitsVoor;
import '../hoes_keuze.dart' show HoesKeuzes;
import '../quality.dart' show depthRateLabel;
import '../album_facts_resolver.dart';
import '../enrichment.dart';
import '../haperlog.dart';
import '../kapot_bestand.dart';
import '../flac_tags.dart' show readFlacTags;
import '../opdracht_herkomst.dart';
import '../versie_acties.dart';
import '../versies.dart' show VersieBereik, versies;
import '../hoes_scherper.dart' show HoesScherper;
import '../library.dart';
import '../models.dart';
import '../musicbrainz.dart';
import '../nieuwe_releases.dart' show NieuweReleases, ReleasesLijst;
import '../kandidatenzeef.dart' show zeefKandidaten;
import '../online.dart';
import '../tidaler.dart' show Tidaler, haalVanTidal, tidalDoel, tidalHulpFoutZin, tidalHulpUitvoer;
import '../opdracht.dart' show leesOpdracht, zonderBibliotheek;
import '../organize.dart';
import '../paths.dart';
import '../wekker.dart' show wachtTot, wektToestel;
import '../pc_model.dart' show Modelvragen;
import '../prullenbak.dart' show heeftPrullenbak;
import '../schudlog.dart' show kSchudLogBytes, kSchudPerZending;
import '../kopiesoort.dart' show kopiesoortUit;
import '../uploaderberichten.dart' show antwoordVoorUploader, uploaderberichten, verstuurAntwoord;
import '../warm_log.dart';
import '../settings.dart';
import '../soulseek.dart';
import '../torbox.dart';
import 'cast_manager.dart';
import 'radiohaler.dart';
import '../verzameling.dart' show verzamelMapnaam;
import '../verzamelvoorstellen.dart' show Verzamelvoorstellen;
import 'remming.dart';
import 'accountkoppeling.dart';
import 'catalog.dart';
import 'certificaat.dart';
import 'dtos.dart';
import 'ids.dart' show relPathOf;
import 'lezers.dart';
import 'net.dart';
import 'pairing.dart';
import 'pc_bijwerker.dart';
import 'range.dart';
import 'state_store.dart';
import 'tls_ingang.dart';
import 'verzendteller.dart';
import 'zones.dart';
import 'deur.dart' show buitenAdressen;
import 'poorten.dart';
export 'poorten.dart';
import 'quota.dart';
import 'tokens.dart';
import 'transcode.dart';
import 'upnp.dart';
import '../artiestfoto.dart';
import '../artiestfoto_kast.dart' show FotoKast, fotoAdresMag, kFotoHoogstensBytes;
import '../artwork.dart';
import '../dataverbruik.dart' show Verkeerssoort, soortVanPad;
import '../discogs.dart' show DiscogsArtwork, DiscogsService, ReleaseArt, kKleinScan, kunstNaarJson, persingUitHerkomst;
import '../aanbevolen.dart';
import '../luidheid.dart' show gelijkKeten, gelijkUitVraag;
import '../luistergeschiedenis.dart' show Luistergeschiedenis;
import '../ontdek.dart' show OntdekLijst, OntdekVoorJou;
import '../smaak_overzicht.dart' show SmaakOverzicht, smaakZin;
import '../twijfel.dart' show GenoegStand;
import '../vertaler.dart';
import '../verwijderen.dart' show nummerNietMeer;

/// The port the other devices look for. Fixed on purpose — an ephemeral port would mean every
/// restart hands out a different address, and anything a client saved would go stale.
const int kLanPort = 47820;

/// Langs welke ingang een verzoek binnenkwam. Het beleid volgt uit de socket die de verbinding aannam,
/// nooit uit het bronadres: dat beslist alleen nog of het op een thuisingang mag.
enum Ingang {
  /// 47820: HTTP, zoals altijd. Alleen HTTP-sleutels, alleen privé-adressen.
  http,

  /// 47822: TLS, alle rechten, alleen privé-adressen (thuis, Tailscale). Alleen TLS-sleutels.
  tlsThuis,

  /// 47821: TLS, wat via de modem binnenkomt. Alleen TLS-sleutels, en alleen wat op [weigerVanBuiten] mag.
  tlsBuiten,
}

/// Waarom iets van buiten (47821) niet mag, of null als het mag. Alleen op pad en methode; wat van het
/// lijf afhangt (bijwerken, speakers) staat bij die routes zelf.
///
/// **Een witte lijst, geen zwarte.** Wat hier niet staat, kan van buiten niet — ook een route die er
/// morgen bij komt. Niet van buiten: koppelen, de hele bibliotheek doorzoeken of uitlijsten, de
/// gebeurtenissenstroom, muziek op een speaker thuis starten, RuTracker aanmelden en de warmtemeting.
/// De zones wél, ook hun stroom (Saber, 21-10-2026: van buitenshuis "Ja, alles").
@visibleForTesting
String? weigerVanBuiten(String pad, String methode) {
  const exact = {
    '/health', '/api/catalog', '/api/album/facts', '/api/state', '/api/state/ops', '/api/uitwijk',
    '/api/config', '/api/radio', '/api/jobs', '/api/kwaliteit', '/api/nieuw', '/api/corrections', '/api/move/plan',
    '/api/move/apply',
    '/api/update', '/api/cast/devices', '/api/cast/control', '/api/cast/status', '/api/releases',
    '/api/zones', '/api/zones/events', '/api/zones/stand', '/api/zone/cmd', '/api/zone/transfer', '/api/tijd',
    '/api/twijfel',
    '/api/soort/vraag',
    // De voorstellen voor verzamelingen (verzamelvoorstellen.dart): lezen, Claude laten vragen, en zeggen wat je deed.
    // Er verdwijnt niets mee; het verhuizen en rechtzetten gaat langs /api/edit.
    '/api/verzamelvoorstel',
    // AI-afspeellijsten (ai_lijst_vraag.dart): een toestel vraagt een lijst of een bijsturing, de pc vraagt het de AI.
    '/api/ailijst',
    // Het schudlogboek van een toestel (schudlog.dart): onderweg schudt Saber ook (26-10-2026: "Ik heb vandaag op de gsm
    // verschillende keer gesnuffeld" — en niets kwam aan). schud.log heeft een plafond ([kSchudLogBytes]).
    '/api/diag/schud',
    // Wat de gsm zelf aan data telde (dataverbruik.dart), ook onderweg: daar is het mobiele data (Saber, 02-11-2026: "heel
    // nauwkeurig men mobile data in de gaten houden"). Begrensd tot 200 regels van 600 tekens per keer ([_verbruik]).
    '/api/diag/verbruik',
    // Een versie kiezen of weggooien (versies.dart): onderweg wissel je ook van cd naar vinyl.
    '/api/versie',
    '/api/soort/stop',
    '/api/releaseart',
    // Het boekje van een album (boekje/dienst.dart): alleen plaatjes. Onderweg blader je er ook in (Saber, 31-12-2026).
    '/api/boekje', '/api/boekje/blad',
    // Wat een radio op proef haalde (alleen id's): onderweg komt er ook vanzelf op je gsm wat de pc binnenhaalt
    // (nieuw_op_toestel.dart; Saber, 02-11-2026: "ook buitenshuis").
    '/api/radio/opproef',
    // En wat de pc nog keurt of verbetert (alleen id's): daar wacht de gsm mee.
    '/api/toestel/nogbezig',
    // Ontdek (ontdek.dart; Saber, 04-11-2026): de lijst (klein, zonder hoezen) en een weggetikt nummer.
    '/api/ontdek', '/api/ontdek/weg',
    // "Jouw smaak" (smaak_overzicht.dart; Saber, 23-12-2026): namen en percentages. En wat je vóór deze app draaide, één keer.
    '/api/smaak', '/api/luistergeschiedenis',
    // "Aanbevolen voor jou" (aanbevolen.dart): de lijst, zoals Ontdek. Stond er niet, en onderweg bleef de gsm daardoor
    // op de 14 nummers van vóór 21-11 staan (Saber, 26-11-2026: "Aanbevolen nog niet goed ?? Op gsm?").
    '/api/aanbevolen',
    // "Genoeg" voor een plaat of artiest (twijfel.dart; Saber, 28-11-2026), ook onderweg.
    '/api/genoeg',
    // Kiezen tussen je eigen hoes en een grotere (hoes_keuze.dart; Saber, 02-01-2027): een lijst en een antwoord, geen beelden.
    '/api/hoezenkeuze',
    // Hoe groot je gekozen artiestfoto's echt zijn (artiestfoto_kast.dart): alleen getallen.
    '/api/artiestfotomaten',
    // Wie een artiest is (artiestwie.dart): nummers bij Deezer, MusicBrainz en Discogs. Ook onderweg, anders koos de gsm daar
    // weer op de naam (Saber, 20-12-2026, Priscilla: "Ik wil dat zo iets nooit meer verkeerd loopt").
    '/api/artiestwie',
    // Is dit dezelfde opname als die van jou (zelfde_opname.dart)? Eén woord terug.
    '/api/zelfdeopname',
    // De bewaarde discografie van een artiest (discography_service.dart): kleiner dan hem bij drie bronnen halen, ook onderweg.
    '/api/discografie',
    // Op welke platen van een artiest een liedje staat (artiest_liedjes_dienst.dart; Saber, 30-12-2026), ook onderweg.
    '/api/artiestliedjes',
  };
  // TIDAL ook (Saber, 23-10-2026: "ik moet ook buitenshuis kunnen zoeken en downloaden"); ophalen telt mee in het
  // quotum voor downloads, zoals Soulseek.
  const voorvoegsels = [
    '/stream/', '/groei/', '/kandidaat/', '/art/', '/waarom/', '/api/online/', '/api/soulseek/', '/api/jobs/', '/api/tidal/', '/api/artiestfoto/',
  ];
  if (exact.contains(pad) || voorvoegsels.any(pad.startsWith)) return null;
  if (pad == '/api/rutracker/sessie') return 'Kan alleen met je gsm thuis op wifi.';
  return 'Dit kan alleen thuis of via Tailscale.';
}

/// Mag dit adres in een bewerking die van buiten (47821) komt? Leeg mag (dat wist een keuze). Verder
/// alleen `https` naar een naam of adres op het internet: de pc haalt zo'n adres later zelf op, en een
/// adres op het eigen netwerk (de modem, een speaker, `pc.invalid`) of een bestand op de pc hoort daar
/// niet via de deur naar buiten in te komen.
@visibleForTesting
bool adresVanBuitenMag(String url) {
  if (url.isEmpty) return true;
  final u = Uri.tryParse(url);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty) return false;
  final host = u.host.toLowerCase();
  final ip = InternetAddress.tryParse(host);
  if (ip != null) {
    if (ip.isMulticast || toestelWeg(ip) != 'buiten') return false;
    final eerste = int.tryParse(host.split('.').first);
    return ip.type == InternetAddressType.IPv6 || (eerste != null && eerste != 0 && eerste < 224);
  }
  if (!host.contains('.') || host == 'localhost') return false;
  const binnen = ['.localhost', '.local', '.lan', '.home', '.internal', '.localdomain', '.home.arpa', '.invalid', '.test'];
  return !binnen.any(host.endsWith);
}

/// Of dit bronadres op een thuisingang (47820, 47822) mag: deze pc zelf, het eigen netwerk en Tailscale.
/// Zie [toestelWeg]: alles wat daar `buiten` heet, niet.
bool magOpThuisingang(InternetAddress bron) => toestelWeg(bron) != 'buiten';

/// Serves this machine's library to the Mac, the iPad and the Shield.
///
/// It runs inside the app rather than as a separate service, and reads straight from the live
/// [LibraryStore]. That is the whole design: the covers you picked, the pressings you pinned and
/// the albums you merged are in those objects, so there is no second scan that could disagree
/// with what you see on screen here.
/// Wat de pc een bron stuurt bij poging [poging] (1–4) om haar te laten stoppen ([LanServer._stopBron]): een toestel
/// 'verplaatst'; een speaker om en om 'stop' en 'pause' (lukte het ene niet, dan misschien het andere).
@visibleForTesting
String bronStopOpdracht({required bool speaker, required int poging}) =>
    speaker ? (poging.isOdd ? 'stop' : 'pause') : 'verplaatst';

/// Wat "Stop" op een speakerzone voor de speaker wordt. Een overdracht stopt hem echt: de muziek speelt al ergens anders
/// (Saber, 23-10-2026: "A stopt helemaal"). Wie zelf op Stop tikt, pauzeert hem, zoals een toestel (zone_opdracht.dart):
/// de zone telt als "Speelt niets" ([ZoneRegister.gestopt]), en later verder spelen kan nog, op dezelfde plek.
///
/// 12-12-2026, de proef op 3.9.798: "Stop" op de KEF en daarna "Verder" deed niets, en de kaart was het nummer kwijt. De
/// pc sloot de sessie: wachtrij en plek waren weg. De Move begon na "Verder" op 0:05. De knop zegt nochtans "Stoppen —
/// later verder spelen kan nog".
@visibleForTesting
String speakerStopOpdracht({required String van}) => van == 'overdracht' ? 'stop' : 'pause';

/// Is de bron na een poging stil? Ze moet het zelf melden ([meldtStil]). Een speaker staat na 'stop' altijd als stil
/// in de lijst — de pc sluit zijn sessie vóór hij het vraagt — dus daar telt ook of hij het aannam ([aangekomen]).
@visibleForTesting
bool bronIsStil({required bool speaker, required bool aangekomen, required bool meldtStil}) =>
    meldtStil && (aangekomen || !speaker);

class LanServer {
  LanServer({
    required this.library,
    required this.token,
    required this.state,
    required this.pairing,
    this.port = kLanPort,
    this.version = '',
    this.online,
    this.soulseek,
    this.downloads,
    this.settings,
    this.musicbrainz,
    this.cloudUid,
    this.uidVanSleutel,
    this.firebaseProject,
    this.certificaat,
    this.tlsPoort = kTlsPoort,
    this.publiekPoort,
    this.buitenAdres,
    ValueNotifier<String?>? rodeMelding,
    GrantStore? grants,
  })  : grants = grants ?? GrantStore(),
        rodeMelding = rodeMelding ?? ValueNotifier(null),
        catalog = LanCatalog(library) {
    final dir = library.configDir;
    cast = CastManager(
      catalog: catalog,
      token: token,
      port: port,
      logPath: dir.isEmpty ? null : '$dir${Platform.pathSeparator}cast.log',
      // Wat de speakers spelen, ook na een herstart van de app (zie [CastManager.herstelSessies]).
      sessiePad: dir.isEmpty ? null : '$dir${Platform.pathSeparator}cast_sessies.json',
    );
    zones = ZoneRegister(
      state: state,
      // Zoals [LanSharing.mijnId]: onder dat id meldt de pc zijn eigen stand.
      pcId: 'pc-${deviceName()}',
      // "Pc", niet de naam van de computer (Saber, 23-10-2026: "'Pc' in plaats van 'Saber'").
      pcNaam: 'Pc',
      nummer: (id) {
        final t = catalog.track(id);
        if (t == null) return null;
        return (titel: t.title, artiest: t.artist, album: t.album, duurMs: t.duration?.inMilliseconds ?? 0);
      },
      // De kwaliteit op de zonekaart (zones, stap 3).
      bestandVan: (id) {
        final t = catalog.track(id);
        // De diepte zoals het bestand echt is ([toonBitsVoor]): "FLAC 24/384", niet "32/384" bij een 24-bit opname.
        return t == null ? null : (ext: t.ext, rate: t.sampleRate, bits: toonBitsVoor(t.path, t.bitsPerSample));
      },
    );
    // Een klaargezette kopie als nummer (`kandidaat-<id>`): zo speelt een speaker hem tussendoor
    // ([CastManager.tussendoor]), langs dezelfde /stream/ als elk ander nummer.
    catalog.extraTrack = _kandidaatAlsNummer;
    // De versies van een nummer (versies.dart): een speaker speelt de versie die je koos, en wisselt op hetzelfde moment in
    // de muziek.
    cast.speelVersie = (id) {
      final t = catalog.track(id);
      if (t == null) return id;
      final pad = library.speelPadVoor(t.path);
      return pad == t.path ? id : catalog.idVoorPad(pad);
    };
    // Speaker & Room DSP: de pc speelt een nummer met profiel via zichzelf (zie [DspWinkel.lusAdres]).
    DspWinkel.lusAdres = (pad) {
      final id = catalog.idVoorPad(pad);
      if (catalog.track(id) == null) return null;
      // De poort waar hij echt luistert ([boundPort]), niet die van de instelling.
      return 'http://127.0.0.1:$boundPort/stream/$id.flac?token=$token';
    };
    CastManager.maakKlaar = (url) => unawaited(maakKlaar(url));
    cast.versiePlek = (van, naar, ms) {
      final a = catalog.track(van), b = catalog.track(naar);
      return a == null || b == null ? ms : versies.plekTussen(a.path, b.path, ms);
    };
    cast.bijStand = () =>
        zones.zetSpeakers(cast.laatsteStanden, bekend: cast.bekendeSpeakers, groepen: cast.speakerGroepen);
    zones.speakerRij = cast.rijVan;
    zones.speakerGeschud = cast.isGeschud;
    zones.speakerHerhaal = cast.herhaalVan;
    zones.versieOpSpeaker = cast.versieVan;
    // Zet de pc voor deze speaker om (een Sonos neemt tot 48 kHz)? Dezelfde som als bij het sturen ([castGrenzen]).
    zones.omzettingOpSpeaker = (speaker, trackId) {
      final t = catalog.track(trackId);
      final p = cast.plafondVan(speaker);
      if (t == null || p == null) return '';
      final g = castGrenzen(sampleRate: t.sampleRate, bits: t.bitsPerSample, maxSampleRate: p.rate, maxBitDepth: p.bits);
      return g.omzetten && g.rate > 0 && g.bits > 0 ? depthRateLabel(sampleRate: g.rate, bitsPerSample: g.bits) : '';
    };
    // Samen spelen (stap 3.2): elke melding van een leider gaat als anker naar zijn volgers.
    _ankerSub = state.zoneChanges.listen((toestel) {
      if (zones.toestelGroepen.containsKey(toestel)) _stuurAnkers(toestel);
    });
    // Een overzicht in de brievenbus: dat toestel een seintje — zie [_seinOverzicht].
    _overzichtSub = state.changes.listen(_seinOverzicht);
    // Een andere artiestfoto: meteen naar elk toestel met een open lijn, en het origineel hier bewaren.
    _fotoSub = library.artiestFotoWissels.listen((w) {
      for (final u in gekozenFotos(w.vak)) {
        unawaited(library.fotoKast().haal(u));
      }
      final bericht = {'sleutel': w.sleutel, 'vak': w.vak, 'van': w.van, 'naar': w.naar};
      for (final lijnen in _zoneLijnen.values.toList()) {
        for (final l in List.of(lijnen)) {
          l('artiestfoto', bericht);
        }
      }
    });
    // Een nummer opende ergens: elk toestel met een lijn hoort het meteen, zodat zijn shuffle het naar achteren schuift
    // (Saber, 31-10-2026: "alle shuffle sessies … met elkaar rekening houden"). Het toestel zelf herkent zijn eigen
    // melding aan `dev`. Een oudere app kent de gebeurtenis niet en laat haar liggen.
    _geopendSub = state.geopendNu.listen((g) {
      for (final lijnen in _zoneLijnen.values.toList()) {
        for (final l in List.of(lijnen)) {
          l('geopend', {'trackId': g.trackId, 'dev': g.dev, 'at': g.at});
        }
      }
    });
    // Een toestel nam over ("Hier verder", "Speel daar"): de bron hoort het van de pc zelf — zie [_bronVerplaatst].
    _overnameSub = state.overnames.listen((o) => unawaited(
        _bronVerplaatst(o.van.startsWith('spk:') ? o.van : 'dev:${o.van}', 'dev:${o.naar}', o.trackId)));
    // En met een speaker (stap 3.3): de speakerklok meldt waar hij is, op de ms.
    zones.speakerAnker = cast.ankerVan;
    // De groepen over een herstart van de pc heen ([ZoneRegister.bijGroepen]): terugzetten, en de klok van een speaker
    // die leidt meteen aan, zodat zijn volgers bij het verbinden weer een anker krijgen.
    if (dir.isNotEmpty) {
      final groepenBestand = File('$dir${Platform.pathSeparator}zone_groepen.json');
      try {
        if (groepenBestand.existsSync()) {
          final j = jsonDecode(groepenBestand.readAsStringSync());
          if (j is Map) {
            zones.laadGroepen({for (final e in j.entries) '${e.key}': [for (final v in (e.value as List? ?? const [])) '$v']});
            for (final leider in zones.toestelGroepen.keys) {
              if (leider.startsWith('spk:')) cast.volgKlok(leider.substring(4), true);
            }
            if (zones.toestelGroepen.isNotEmpty) _zoneLog.line('groepen terug na het opstarten: ${zones.toestelGroepen}');
          }
        }
      } catch (_) {/* een kapot bestand: zonder groepen beginnen, zoals vroeger */}
      zones.bijGroepen = (g) {
        try {
          groepenBestand.writeAsStringSync(jsonEncode(g));
        } catch (_) {/* niet kunnen bewaren: dan alleen tot de volgende herstart */}
      };
    }
    zones.speakerVertraging.addAll(settings?.samenSpeakerMs ?? const {});
    // De schuif van een speaker die via de pc met een andere meespeelt (speaker_volger.dart).
    cast.volgVertraging = (id) => zones.speakerVertraging[id] ?? 0;
    cast.bijAnker = (id) {
      if (zones.toestelGroepen.containsKey('spk:$id')) _stuurAnkers('spk:$id');
    };
    // NIET afhankelijk van `configDir`, en dat is een reparatie.
    //
    // Stond die map leeg op het moment dat de server werd opgezet — en dat kan, want `applySettings`
    // loopt naast het inlezen van de bibliotheek — dan was `_koppelLog` null en werd er de hele
    // sessie GEEN ENKELE weigering opgeschreven. Gemeten op 30-08-2026: elk toestel kreeg 401, ook
    // met de goede gedeelde sleutel, en in `koppeling.log` stond niets van die dag. Dan is er niets
    // te onderzoeken; er is alleen een telefoon die niet meer binnenkomt.
    //
    // `logDir` bestaat altijd (zie paths.dart), dus dit logboek nu ook.
    _koppelLog = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}koppeling.log');
    _stroomLog = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}stroom.log');
    _warmteLog = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}warmte.log');
    _zinnenLog = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}zinnen.log');
    _schudLog = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}schud.log', maxBytes: kSchudLogBytes);
    final verbruik = WarmLog('${dir.isEmpty ? logDir : dir}${Platform.pathSeparator}verbruik.log', maxBytes: 1 << 20);
    _verbruikLog = verbruik;
    _verzonden = Verzendteller(log: verbruik.line, publiek: () => buitenAdres?.call()?.host);
  }

  /// Met welk account deze pc zelf is ingelogd, of leeg als hij dat niet is.
  ///
  /// Een functie en geen waarde: er wordt op de pc in- en uitgelogd terwijl de server draait, en een
  /// account dat bij het opstarten werd vastgelegd zou daarna blijven staan.
  final String Function()? cloudUid;

  /// Van welk account is deze inlogsleutel? Zie `CloudAuth.uidVanIdToken`.
  ///
  /// Meegegeven en niet hier opgebouwd, zodat een toets deze deur kan uitproberen zonder Google —
  /// en dat is precies de deur die je wél wil kunnen uitproberen.
  final Future<String> Function(String idToken)? uidVanSleutel;

  /// Het Firebase-project van deze build, voor de eerste blik op een inlogsleutel
  /// (`inlogsleutelFout`). Null of leeg: die blik wordt overgeslagen en beslist Google alleen.
  final String Function()? firebaseProject;

  /// Het eigen certificaat (`certificaat.dart`). Null: geen versleutelde ingangen, alleen 47820.
  final PcCertificaat? certificaat;

  /// De versleutelde poort voor thuis. 0 in toetsen.
  final int tlsPoort;

  /// De poort voor buiten, of null zolang de deur naar buiten niet aan staat (stap 7). 0 in toetsen.
  final int? publiekPoort;

  /// Het adres van de eigen deur naar buiten (`https://<publiek>:<poort>`), of null zolang die niet open
  /// is. Gaat mee in `/api/uitwijk`, zodat een toestel het al kent voor het de deur uit gaat.
  final Uri? Function()? buitenAdres;

  /// Een rode melding voor op de pc: iets wat op misbruik van een sleutel wijst. Zie [_ruil] en de
  /// TLS-sleutel die op 47820 aankwam.
  final ValueNotifier<String?> rodeMelding;

  /// Zie `remming.dart`.
  final Remming remming = Remming();

  /// Hoeveel duur werk een sleutel van buiten mag laten doen. Zie `quota.dart`.
  final Quota quota = Quota();

  /// Langs welke ingang elk verzoek binnenkwam, voor de routes die het zelf moeten weten (quota, de
  /// regels voor bewerkingen van buiten) zonder dat elke route een extra argument krijgt.
  final Expando<Ingang> _ingangVan = Expando('ingang');

  /// Kan deze pc iets naar een prullenbak sturen? Van buiten gaat verwijderen alleen zo.
  @visibleForTesting
  bool Function() prullenbakAanwezig = () => heeftPrullenbak;
  final KoppelBudget koppelBudget = KoppelBudget();

  /// Eén regel bij het opzetten: waarmee deze server dénkt te mogen werken.
  ///
  /// **Waarom dit erbij moet.** Een weigering vertelt wat er geboden werd, maar niet of de server
  /// überhaupt iets had om mee te vergelijken. Op 30-08-2026 weigerde hij álles — ook zijn eigen
  /// gedeelde sleutel uit `settings.json` — en er viel van buiten niet vast te stellen of hij nul
  /// koppelingen had, een lege sleutel, of allebei. Deze regel maakt dat één blik.
  void _meldStand() {
    _koppelLog?.line('SERVER OP  poort $port'
        '  gedeelde sleutel: ${token.isEmpty ? "LEEG" : "${token.substring(0, 4)}… (${token.length})"}'
        '  koppelingen in geheugen: ${grants.all.length}'
        '  bibliotheekmap: ${library.configDir.isEmpty ? "(nog leeg)" : library.configDir}');
  }

  /// Waarom een verzoek geweigerd werd. Alleen bij een WEIGERING, nooit bij een geslaagd verzoek.
  ///
  /// **Waarom dit er moest komen.** Gemeten op 11-08-2026: met de app onafgebroken draaiend gaf
  /// `/api/catalog` opeens 401 voor ALLE 19 koppelingen uit `grants.json` én voor de gedeelde sleutel
  /// — op localhost, op het LAN-adres en via Tailscale. Na de app te herstarten werkte dezelfde
  /// sleutel meteen weer. Op de telefoon las dat als "je pc staat uit", want die kant kent alleen
  /// "het lukte niet".
  ///
  /// Van buitenaf is een 401 één symptoom voor drie heel verschillende oorzaken: het geheugen is
  /// leeggelopen, de gedeelde sleutel is opnieuw verzonnen, of dit toestel is echt nooit gekoppeld.
  /// Zonder deze regel zijn die niet te scheiden en blijft het gissen.
  ///
  /// Van de aangeboden sleutel gaan alleen de eerste vier tekens mee — genoeg om te zien of het
  /// telkens hetzelfde toestel is, te weinig om er iets mee te kunnen.
  WarmLog? _koppelLog;

  /// Wat er met elk gestart nummer gebeurde: origineel, uit de cache, of nieuw omgezet — en hoe lang
  /// dat duurde. **Waarom dit er is.** Saber op 06-10-2026: het omzetten naar cd-kwaliteit voor 5G "is
  /// nog traag en niet altijd juist of doet hij het niet". Op de pc stond daar niets van: geen
  /// aanvraag, geen duur, niet of de cache raak was. Zonder regel valt "het hapert op 5G" niet uit
  /// elkaar te halen in "de pc zette te lang om", "er werd niet omgezet" en "er kwam niets aan".
  WarmLog? _stroomLog;

  /// Wat elk toestel tekent en hoe warm het is — zie `warmtemeter.dart`. Een iPad hangt niet aan
  /// een kabel; dit is de enige plek waar zijn metingen te lezen zijn.
  WarmLog? _warmteLog;

  /// Het schudlogboek van alle toestellen (schudlog.dart): elke shuffle van de hele bibliotheek, en wat er daarna mee
  /// gebeurde.
  WarmLog? _schudLog;

  /// Welke zin een toestel liet begrijpen, en wat eruit kwam ("Zeg wat je wil horen").
  WarmLog? _zinnenLog;

  /// Eén regel per gestart nummer: zonder Range of vanaf byte 0. De vervolgstukken die een speler
  /// opvraagt zouden het logboek anders vullen met hetzelfde nummer.
  void _stroomRegel(HttpRequest req, Track track, String wat) {
    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (range != null && !range.trim().startsWith('bytes=0-')) return;
    final van = req.connectionInfo?.remoteAddress.address ?? '?';
    final bron = '${track.bitsPerSample > 0 ? track.bitsPerSample : '?'}/${track.sampleRate > 0 ? track.sampleRate : '?'} ${track.ext}';
    _stroomLog?.line('van $van  "${track.artist} – ${track.title}"  $bron  →  $wat');
  }

  static String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
  int _geweigerd = 0;
  DateTime _laatsteWeigerRegel = DateTime.fromMillisecondsSinceEpoch(0);

  final LibraryStore library;
  final LanCatalog catalog;

  /// Searching and downloading, done HERE on behalf of a Mac or an iPad.
  ///
  /// Nullable because the server is also constructed in tests that care only about the library,
  /// and because a PC with no TorBox key still shares its music perfectly well. The routes answer
  /// 503 rather than crashing when they are absent — a client can then say so.
  final OnlineService? online;
  final SoulseekService? soulseek;
  final DownloadManager? downloads;

  /// Needed by [LibraryStore.applyCorrection] — a hand-picked cover is written into the cover
  /// cache, and that lives where the settings say.
  final AppSettings? settings;

  /// So this machine can work out an album's pressing on a client's behalf. Nullable for the tests
  /// that only care about the library; without it `/api/album/facts` answers only what is already
  /// known, which is a slower client rather than a broken one.
  final MusicBrainzService? musicbrainz;

  /// Which devices may fetch anything, one token each. See `tokens.dart` — it deliberately knows
  /// nothing about who signed in, so this server keeps working with the internet unplugged.
  final GrantStore grants;
  final LanStateStore state;
  final PairingStore pairing;

  /// Sending music to a speaker or the TV. Lives on the PC so the audio goes straight from here
  /// to the speaker, and so every device gets the same destination list.
  late final CastManager cast;

  /// Alle zones: wat elk toestel en elke speaker speelt, en wie er bereikbaar is. Zie `zones.dart`.
  late final ZoneRegister zones;
  StreamSubscription<String>? _ankerSub;
  StreamSubscription<Map<String, dynamic>>? _overzichtSub;
  StreamSubscription<ArtiestFotoWissel>? _fotoSub;
  StreamSubscription<({String trackId, String dev, int at})>? _geopendSub;
  StreamSubscription<({String van, String naar, String trackId})>? _overnameSub;

  /// Een overzicht "Radio afsluiten" kwam in de brievenbus van een toestel (`radio.overzicht`): dat toestel krijgt een
  /// seintje over zijn zonelijn, zodat het meteen kijkt. Is de app daar dicht, dan kijkt hij bij het volgende openen
  /// (Saber, 23-10-2026). Voor `gsm`: elke gsm die zich ooit meldde. De pc zelf luistert rechtstreeks naar de staat.
  void _seinOverzicht(Map<String, dynamic> e) {
    final voor = e['overzichtVoor'];
    if (voor is! List) return;
    for (final v in voor) {
      final doel = '$v';
      final toestellen = doel == 'gsm'
          ? zones.toestellenVanSoort(ZoneSoort.gsm)
          : doel.startsWith('dev:')
              ? [doel.substring(4)]
              : const <String>[];
      for (final t in toestellen) {
        if (t == zones.pcId) continue;
        for (final l in List.of(_zoneLijnen[t] ?? const <void Function(String, Map<String, dynamic>)>[])) {
          l('cmd', {'cmd': 'radioOverzicht', 'id': 'ovz-$t-${zones.nu}'});
        }
      }
    }
  }

  /// Het anker van [leider] naar al zijn volgers (zie `samen.dart`), of alleen naar [enkel].
  void _stuurAnkers(String leider, {String? enkel}) {
    final anker = zones.ankerVan(leider);
    if (anker == null) return;
    for (final v in [...?zones.toestelGroepen[leider]]) {
      if (enkel != null && v != enkel) continue;
      unawaited(_naarToestel(v, {'cmd': 'samen', 'anker': anker, 'id': 'anker-${anker['pcMs']}-$v'}));
    }
  }

  /// Hoe lang een toestel krijgt om na [vergeetOveral] te melden wat het nu speelt.
  Duration vergeetNakijken = const Duration(seconds: 2);
  int _vergeten = 0;

  /// Deze nummers zijn weg: elk toestel en elke speaker laat ze los en gaat naar het volgende, en is er geen, dan stopt
  /// het (Saber, 27-12-2026: op de Mac gewist, en de tv speelde "Brother" gewoon uit). Het toestel waarop je wiste en
  /// de pc zelf doen hetzelfde met hun eigen speler (main.dart, `vergeetHier`).
  Future<void> vergeetOveral(Iterable<String> ids) async {
    final weg = {for (final id in ids) if (id.isNotEmpty) id};
    if (weg.isEmpty) return;
    final toestellen = [for (final t in _zoneLijnen.keys) if (t != zones.pcId) t];
    _zoneLog.line('vergeet ${weg.length} id(s) → ${toestellen.isEmpty ? 'geen toestel' : toestellen.join(', ')}');
    final op = {'cmd': 'vergeet', 'ids': [...weg], 'id': 'vergeet-${zones.nu}-${_vergeten++}'};
    for (final t in toestellen) {
      unawaited(_naarToestel(t, op));
    }
    // Een toestel zonder volgend nummer meldt niets meer: zijn kaart bleef dan op het gewiste nummer staan. Speelt het
    // toch nog (een oudere app), dan haalt zijn eigen melding dit weer weg.
    Timer(vergeetNakijken, () {
      var geraakt = false;
      for (final e in state.perToestel.entries) {
        if (!weg.contains(e.value.trackId)) continue;
        zones.gestopt('dev:${e.key}');
        geraakt = true;
      }
      if (geraakt) zones.herzie();
    });
    // Een speaker die niet antwoordt, mag het wissen niet ophouden.
    try {
      await cast.vergeet(weg).timeout(const Duration(seconds: 4));
    } catch (e) {
      _zoneLog.line('vergeet op de speakers: $e');
    }
  }

  /// Een opdracht naar een toestel zelf (de pc of over zijn lijn), zonder antwoord af te wachten.
  Future<void> _naarToestel(String toestel, Map<String, dynamic> op) async {
    if (toestel == zones.pcId) {
      await bijZoneOpdracht?.call(opdrachtMetAfzender(op, 'samen'));
      return;
    }
    for (final l in [...?_zoneLijnen[toestel]]) {
      l('cmd', opdrachtMetAfzender(op, 'samen'));
    }
  }

  /// Wat de pc doet met een opdracht voor zijn EIGEN zone (zie `zone_opdracht.dart`). Gezet door main;
  /// null = de pc kan zijn eigen zone (nog) niet laten bedienen.
  Future<String?> Function(Map<String, dynamic> opdracht)? bijZoneOpdracht;

  /// Een radio op een speaker (Saber, 22-10-2026: "pc draait, speaker speelt"): de pc start hem, met
  /// [speaker] als uitgang (`speaker_radio.dart`). Gezet door main; geeft null of de reden waarom niet.
  Future<String?> Function(String speaker, Map<String, dynamic> opdracht)? bijSpeakerRadio;

  /// De paden die een radio op de pc ophaalde en nog niet nagekeken is (radio.dart, `opProef`): die gaan niet vanzelf naar
  /// een toestel (nieuw_op_toestel.dart; Saber, 02-11-2026: geen radionummers). Gezet door main.
  List<String> Function()? radioOpProef;

  /// "Shuffle alles" naar een speaker: dezelfde gewogen trekking als op elk toestel (`ordenVoor`: wat je veel hoorde en
  /// wat de laatste drie dagen ergens opende achteraan). Gezet door main; null = gewoon door elkaar.
  ///
  /// Hier stond alleen `ids.shuffle()`: een shuffle naar de Sonos keek naar niets — niet naar wat je al hoorde, niet naar
  /// wat er net op de gsm speelde (Saber, 31-10-2026).
  List<String> Function(List<String> ids)? schudIds;

  /// De radio van de pc op [speaker] bedienen vanaf een toestel (speakerradio v2, 23-10-2026): `radioStop` sluit hem
  /// af, `radioOordeel` met `wat` (past, pastNiet, houden, weg) en `trackId` zegt iets over het spelende nummer.
  /// Gezet door main; geeft null of de reden waarom niet.
  Future<String?> Function(String speaker, String cmd, Map<String, dynamic> opdracht)? bijSpeakerRadioOpdracht;

  /// Speelt de radio van de pc op [speaker]: rond welke artiest, anders leeg. Gezet door de app — zie [zoneOverdracht].
  String Function(String speaker)? radioArtiestOpSpeaker;

  /// Speelt die radio een AI-lijst: wat hij erover meldt (`RadioBesturing.melding`), anders null. Gezet door de app — zie
  /// [zoneOverdracht].
  Map<String, dynamic>? Function(String speaker)? radioLijstOpSpeaker;

  /// De modelvragen van toestellen (`pc_model.dart`), met het budget van de pc. Gezet door main.
  Modelvragen? modelvragen;

  /// De ids van de laatste zone-opdrachten ([zoneOpdracht]), om er een die twee keer komt maar één keer uit te voeren.
  final List<String> _zoneOpdrachtIds = [];

  /// Per toestel de open lijnen (`/api/zones/events`) waarover een opdracht naar dat toestel kan.
  final Map<String, List<void Function(String event, Map<String, dynamic> data)>> _zoneLijnen = {};

  /// Een opdracht voor een zone (`{zone, cmd, …}`), van [van] (een naam, voor het logboek). Geeft
  /// `(status, antwoord)` terug: 200 als ze onderweg is, 409 als de zone er niet is, 400 als het geen
  /// opdracht is.
  ///
  /// - De pc zelf: [bijZoneOpdracht].
  /// - Een toestel: over zijn open lijn(en). Zonder lijn (de app is dicht, of het toestel slaapt) kan het
  ///   niet: dan 409 met de reden.
  /// - Een speaker: de pc stuurt hem zelf ([CastManager.control] / [CastManager.play]).
  Future<({int status, Map<String, dynamic> antwoord})> zoneOpdracht(Map<String, dynamic> op,
      {required String van}) async {
    // Dezelfde opdracht (hetzelfde id) twee keer: een toestel stuurt haar opnieuw als het antwoord uitbleef
    // ([stuurMetHerkansing]). Kwam de eerste toch aan, dan niet nog eens: anders slaat "volgende" er twee over.
    final id = '${op['id'] ?? ''}';
    if (id.isNotEmpty) {
      if (_zoneOpdrachtIds.contains(id)) return (status: 200, antwoord: <String, dynamic>{'bezorgd': 1, 'dubbel': true});
      _zoneOpdrachtIds.add(id);
      if (_zoneOpdrachtIds.length > 200) _zoneOpdrachtIds.removeAt(0);
    }
    final r = await _zoneOpdracht(op, van: van);
    // Lukte ze niet, dan mag hetzelfde id het opnieuw proberen.
    if (r.status != 200 && id.isNotEmpty) _zoneOpdrachtIds.remove(id);
    if (r.status == 200) {
      final zone = '${op['zone'] ?? ''}';
      final cmd = '${op['cmd'] ?? ''}';
      // "Stop" telt meteen als "Speelt niets" (niet pas bij de volgende melding); iets nieuws om te spelen haalt dat
      // weg. Het stoppen na een overdracht zet zelf "Verplaatst naar …" ([_bronVerplaatst]).
      if (cmd == 'stop' && van != 'overdracht') {
        zones.gestopt(zone);
      } else if (const {'play', 'speel', 'nu', 'neemOver', 'radio', 'jump'}.contains(cmd)) {
        zones.speeltWeer(zone);
      }
    }
    return r;
  }

  Future<({int status, Map<String, dynamic> antwoord})> _zoneOpdracht(Map<String, dynamic> op,
      {required String van}) async {
    final zone = '${op['zone'] ?? ''}';
    final cmd = '${op['cmd'] ?? ''}';
    if (zone.isEmpty || cmd.isEmpty) return (status: 400, antwoord: {'error': 'Geen zone of geen opdracht.'});
    final metVan = opdrachtMetAfzender(op, van);
    String naam() => zones.lijst().where((z) => z.id == zone).map((z) => z.naam).firstOrNull ?? 'Die zone';
    _zoneLog.line(
        'opdracht $cmd${cmd == 'volume' ? ' ${op['waarde']}' : ''} → $zone  (van $van${hoeVoorLog(op['hoe'])})');
    final groepSpeakers = [
      for (final x in (op['leden'] as List? ?? const []))
        if ('$x'.startsWith('spk:') && '$x' != zone) '$x'.substring(4),
    ];
    final groepToestellen = [
      for (final x in (op['leden'] as List? ?? const []))
        if ('$x'.startsWith('dev:') && '$x' != zone) '$x'.substring(4),
    ];
    if (cmd == 'groepeer' && zone.startsWith('dev:') && groepSpeakers.isNotEmpty) {
      // Een toestel met een Sonos (stap 3.3, Saber 21-10-2026: "pc + Sonos ongeveer, met een schuif"): de
      // Sonos kan niet bijsturen, dus wordt hij de leider. Hij neemt de muziek van het toestel over, op
      // dezelfde plek; het toestel speelt door en volgt hem.
      // Meer speakers, van verschillende merken: de minst precieze leidt (speaker_volger.dart), de rest volgt hem.
      final String speaker;
      try {
        speaker = await cast.besteLeiderVan(groepSpeakers);
      } catch (e) {
        return (status: 409, antwoord: {'error': 'De speaker antwoordt niet: $e'});
      }
      final bron = zones.standVan(zone)?.toJson();
      final tid = '${bron?['trackId'] ?? ''}';
      if (bron != null && tid.isNotEmpty) {
        final ids = [for (final x in (bron['queue'] as List? ?? const [])) '$x'];
        if (ids.isEmpty) ids.add(tid);
        final plek = ((bron['index'] as num?)?.toInt() ?? 0).clamp(0, ids.length - 1);
        var positie = (bron['positionMs'] as num?)?.toInt() ?? 0;
        if (bron['playing'] == true) positie += zones.nu - ((bron['updatedAt'] as num?)?.toInt() ?? zones.nu);
        try {
          // Geschud blijft geschud (12-12-2026: van de tv naar de Sonos en terug, en daarna stond shuffle uit).
          // En herhalen ook (12-12-2026, reeks X: van de pc met "alles herhalen" naar de KEF, en daar stond het uit).
          await cast.play(speaker, ids, plek,
              alsZone: true, vanafMs: positie, geschud: bron['shuffle'] == true, herhaal: '${bron['repeat'] ?? 'off'}');
        } catch (e) {
          return (status: 409, antwoord: {'error': 'De speaker nam het niet aan: $e'});
        }
      }
      return _groepeerSpeaker(
          speaker, groepSpeakers.where((x) => x != speaker).toList(), [zone.substring(4), ...groepToestellen],
          vertragingMs: (op['vertragingMs'] as num?)?.toInt());
    }
    final metToestellen = groepToestellen.isNotEmpty || zones.toestelGroepen.containsKey(zone);
    if (cmd == 'groepeer' && zone.startsWith('spk:') && metToestellen) {
      final gekozen = zone.substring(4);
      final String leider;
      try {
        leider = await cast.leiderVoor(gekozen, groepSpeakers);
      } catch (e) {
        return (status: 409, antwoord: {'error': '${naam()} antwoordt niet: $e'});
      }
      return _groepeerSpeaker(leider, [gekozen, ...groepSpeakers].where((x) => x != leider).toList(), groepToestellen,
          vertragingMs: (op['vertragingMs'] as num?)?.toInt());
    }
    if (cmd == 'samenVertraging' && zone.startsWith('spk:')) {
      // Met `lid`: de schuif van een speaker die via de pc meespeelt (speaker_volger.dart); anders die van de leider,
      // voor de toestellen die hem volgen.
      final lid = '${op['lid'] ?? ''}';
      final wie = lid.startsWith('spk:') ? lid.substring(4) : zone.substring(4);
      _zetSpeakerVertraging(wie, (op['ms'] as num?)?.toInt() ?? 0);
      if (lid.startsWith('spk:')) cast.herijkVolger(wie);
      return (status: 200, antwoord: {'bezorgd': 1});
    }
    if (cmd == 'groepeer' && zone.startsWith('dev:')) {
      // Toestellen samen (stap 3.2): de pc houdt de groep bij en stuurt de volgers.
      final leider = zone.substring(4);
      final volgers = groepToestellen;
      // Volgde de nieuwe leider zelf een groep: dan houdt hij daarmee op, en speelt hij gewoon door.
      final wasVolger = volgers.isNotEmpty && zones.leiderVan(leider) != null;
      final weg = zones.zetToestelGroep(leider, volgers);
      if (wasVolger) {
        unawaited(_naarToestel(leider, {'cmd': 'samenStop', 'houdSpelen': true, 'id': 'stop-${zones.nu}-$leider'}));
      }
      for (final w in weg) {
        unawaited(_naarToestel(w, {'cmd': 'samenStop', 'id': 'stop-${zones.nu}-$w'}));
      }
      _stuurAnkers(leider);
      return (status: 200, antwoord: {'bezorgd': 1});
    }
    if (zone == 'dev:${zones.pcId}') {
      final f = bijZoneOpdracht;
      if (f == null) return (status: 409, antwoord: {'error': 'De pc kan dat nu niet.'});
      final fout = await f(metVan);
      if (fout != null) return (status: 409, antwoord: {'error': fout});
      return (status: 200, antwoord: {'bezorgd': 1});
    }
    if (zone.startsWith('dev:')) {
      final t = zone.substring(4);
      var lijnen = List.of(_zoneLijnen[t] ?? const <void Function(String, Map<String, dynamic>)>[]);
      // De reserve (Saber, 31-10-2026): een tv die niet antwoordt terwijl er muziek naartoe moet — wekken en Debrid
      // Music starten via netwerk-adb, en wachten tot zijn lijn terug is. Normaal houdt de dienst op de tv hem bereikbaar
      // (Ontvanger.kt); dit is voor als de app toch dicht is.
      final reserve = wekViaAdb;
      // Alleen tv's krijgen een adres ([_onthoudAdres]), dus een adres is genoeg — ook na een herstart van de pc, als die
      // het toestel nog niet zag.
      final adres = reserve != null && wektToestel(cmd) ? _adresVoor(t) : null;
      var dood = lijnen.isEmpty;
      // Een lijn kan nog open lijken terwijl de app er niet meer is: geforceerd gestopt, en de slapende Shield sluit de
      // verbinding pas later (gemeten 31-10-2026: "bezorgd: 1" aan een dode lijn, en er gebeurde niets). Dan de ontvanger
      // zelf vragen; die draait in dezelfde app en antwoordt ook in de slaap (Ontvanger.kt).
      if (!dood && adres != null && !await leeftOp(adres)) {
        _zoneLog.line('reserve: ${naam()} heeft nog een lijn, maar de app op $adres antwoordt niet');
        dood = true;
      }
      if (dood && reserve != null && adres != null) {
        final oud = Set.of(lijnen);
        bool nieuw() => (_zoneLijnen[t] ?? const []).any((l) => !oud.contains(l));
        final klok = Stopwatch()..start();
        _zoneLog.line('reserve: ${naam()} antwoordt niet — wekken via adb op $adres');
        final terug = await reserve(t, adres) && await wachtTot(nieuw, geduld: const Duration(seconds: 25));
        _zoneLog.line('reserve: ${naam()} ${terug ? 'terug na ${(klok.elapsedMilliseconds / 1000).toStringAsFixed(1)} s' : 'niet terug'}');
        // Even de tijd voor de app om zijn bibliotheek te lezen: de lijn komt soms eerder dan de catalogus, en dan
        // zou "speel" de nummers nog niet kennen.
        if (terug) await Future<void>.delayed(kNaReserve);
        // Alleen de nieuwe lijnen: de oude liep naar een app die er niet meer is.
        lijnen = [for (final l in _zoneLijnen[t] ?? const <void Function(String, Map<String, dynamic>)>[]) if (!oud.contains(l)) l];
      } else if (dood) {
        lijnen = const [];
      }
      if (lijnen.isEmpty) {
        return (status: 409, antwoord: {'error': '${naam()} is niet bereikbaar (de app is dicht, of het toestel slaapt).'});
      }
      for (final l in lijnen) {
        l('cmd', metVan);
      }
      return (status: 200, antwoord: {'bezorgd': lijnen.length});
    }
    if (zone.startsWith('spk:')) {
      final speaker = zone.substring(4);
      try {
        switch (cmd) {
          case 'play' || 'pause' || 'next' || 'previous':
            await cast.control(speaker, cmd);
          case 'stop':
            await cast.control(speaker, speakerStopOpdracht(van: van));
          case 'seek':
            await cast.control(speaker, 'seek', value: ((op['ms'] as num?)?.toInt() ?? 0) ~/ 1000);
          case 'volume':
            await cast.control(speaker, 'volume', value: (op['waarde'] as num?)?.toInt() ?? 50);
          // Herhalen op een speaker (Saber, 12-12-2026): tot dan "Dat kan nog niet op een speaker".
          case 'repeat':
            await cast.zetHerhaal(speaker, '${op['stand'] ?? 'off'}');
          case 'speel':
            final ids = [for (final x in (op['ids'] as List? ?? const [])) '$x'];
            if (ids.isEmpty) return (status: 400, antwoord: {'error': 'Geen nummers.'});
            final geschud = op['shuffle'] == true;
            if (geschud) {
              final f = schudIds;
              if (f != null) {
                final uit = f(ids);
                ids
                  ..clear()
                  ..addAll(uit);
              } else {
                ids.shuffle();
              }
            }
            await cast.play(speaker, ids, (op['plek'] as num?)?.toInt() ?? 0, alsZone: true, geschud: geschud);
          case 'hierna' || 'achteraan':
            final ids = [for (final x in (op['ids'] as List? ?? const [])) '$x'];
            await cast.voegToe(speaker, ids, hierna: cmd == 'hierna');
          case 'nu':
            await cast.speelNu(speaker, '${op['trackId'] ?? ''}');
          case 'radio':
            final f = bijSpeakerRadio;
            if (f == null) return (status: 409, antwoord: {'error': 'De pc kan nu geen radio starten.'});
            final fout = await f(speaker, metVan);
            if (fout != null) return (status: 409, antwoord: {'error': fout});
          case 'radioStop' || 'radioOordeel':
            final f = bijSpeakerRadioOpdracht;
            if (f == null) return (status: 409, antwoord: {'error': 'Deze pc kent dat nog niet — werk hem bij.'});
            final fout = await f(speaker, cmd, metVan);
            if (fout != null) return (status: 409, antwoord: {'error': fout});
          case 'groepeer':
            final leden = [
              for (final x in (op['leden'] as List? ?? const []))
                if ('$x'.startsWith('spk:')) '$x'.substring(4),
            ];
            // Van verschillende merken: de minst precieze leidt (en neemt de muziek over), de rest volgt.
            final leider = await cast.leiderVoor(speaker, leden);
            await cast.groepeer(leider, [speaker, ...leden].where((x) => x != leider).toList());
          // Tussendoor beluisteren uit "Klaar om te kiezen" (Saber, 26-10-2026: "als ik luister op de kef op de kef").
          case 'tussendoor':
            final tid = '${op['trackId'] ?? ''}';
            final t = catalog.track(tid);
            final g = t == null ? null : downloads?.twijfel?.van(t.path);
            if (t == null || g == null) {
              return (status: 409, antwoord: {'error': 'Er wacht geen kopie meer voor dit nummer.'});
            }
            await cast.tussendoor(speaker, a: tid, b: '$kKandidaatId${g.id}');
          case 'tussendoorAB':
            await cast.tussendoorAB(speaker);
          case 'tussendoorKlaar':
            await cast.tussendoorKlaar(speaker, hervat: op['hervat'] != false);
          // Een andere versie van het spelende nummer (versies.dart): {trackId, versieId}.
          case 'versie':
            final vid = '${op['versieId'] ?? ''}';
            if (catalog.track(vid) == null) return (status: 409, antwoord: {'error': 'Die versie kent de pc niet.'});
            await cast.wisselVersie(speaker, vid, nummer: '${op['trackId'] ?? ''}');
          case 'jump':
            await cast.springNaar(speaker, (op['plek'] as num?)?.toInt() ?? 0, trackId: '${op['trackId'] ?? ''}');
          case 'remove':
            await cast.haalUit(speaker, (op['plek'] as num?)?.toInt() ?? -1, trackId: '${op['trackId'] ?? ''}');
          case 'move':
            await cast.verplaats(
                speaker, plekGetal(op['vanPlek']) ?? plekGetal(op['van']) ?? -1, plekGetal(op['naar']) ?? -1,
                trackId: '${op['trackId'] ?? ''}');
          default:
            return (status: 409, antwoord: {'error': 'Dat kan nog niet op een speaker.'});
        }
      } catch (e) {
        // Een StateError zegt zelf wat er is (bv. dat een lid van de groep weg is): dan niet "<deze> antwoordt niet".
        return (
          status: 409,
          antwoord: {'error': e is StateError ? '${naam()}: ${e.message}' : '${naam()} antwoordt niet: $e'},
        );
      }
      return (status: 200, antwoord: {'bezorgd': 1});
    }
    return (status: 409, antwoord: {'error': 'Onbekende zone.'});
  }

  /// Toestellen [toestellen] spelen met speaker [speaker] mee (stap 3.3), en Sonossen [sonos] in zijn groep
  /// (stap 3.1). Een toestel volgt hoogstens één leider: wie elders volgde, komt daar weg; wie hier niet
  /// meer bij hoort, stopt.
  Future<({int status, Map<String, dynamic> antwoord})> _groepeerSpeaker(
      String speaker, List<String> sonos, List<String> toestellen,
      {int? vertragingMs}) async {
    final sleutel = 'spk:$speaker';
    try {
      if (sonos.isNotEmpty || cast.speakerGroepen.any((g) => g.leider == speaker)) {
        await cast.groepeer(speaker, sonos);
      }
    } catch (e) {
      final naam = zones.lijst().where((z) => z.id == sleutel).map((z) => z.naam).firstOrNull ?? 'Die speaker';
      return (status: 409, antwoord: {'error': '$naam antwoordt niet: $e'});
    }
    final weg = zones.zetToestelGroep(sleutel, toestellen);
    for (final w in weg) {
      unawaited(_naarToestel(w, {'cmd': 'samenStop', 'id': 'stop-${zones.nu}-$w'}));
    }
    if (vertragingMs != null) _zetSpeakerVertraging(speaker, vertragingMs);
    cast.volgKlok(speaker, zones.toestelGroepen.containsKey(sleutel));
    _zoneLog.line('samen met $sleutel: ${toestellen.isEmpty ? '(niemand)' : toestellen.join(', ')}');
    _stuurAnkers(sleutel);
    return (status: 200, antwoord: {'bezorgd': 1, 'leider': sleutel});
  }

  /// De schuif "Sonos gelijkzetten" (stap 3.3): onthouden, en wie meespeelt meteen laten bijschuiven.
  void _zetSpeakerVertraging(String speaker, int ms) {
    final waarde = ms.clamp(-2000, 2000);
    zones.zetSpeakerVertraging(speaker, waarde);
    final st = settings;
    if (st != null) {
      st.samenSpeakerMs = {...zones.speakerVertraging};
      unawaited(st.save());
    }
    _stuurAnkers('spk:$speaker');
  }

  /// De muziek van zone [van] naar zone [naar] verplaatsen (Saber, 21-10-2026: "overdragen naar elke
  /// zone, de oude zone pauzeert"): de wachtrij, de plek in het nummer, shuffle en herhalen, of de radio.
  ///
  /// - Naar een toestel (ook de pc): dat neemt over zoals bij "Hier verder" (`neemOver`); een toestel dat
  ///   de bron was, ziet zichzelf in de melding en pauzeert vanzelf.
  /// - Naar een speaker: de pc start hem op hetzelfde nummer en spoelt naar de plek.
  /// - Een speaker of een toestel dat een speaker de muziek gaf, pauzeert de pc zelf zodra het doel
  ///   speelt (hoogstens tien seconden wachten). Lukt het doel niet, dan blijft de bron spelen.
  Future<({int status, Map<String, dynamic> antwoord})> zoneOverdracht(String van, String naar,
      {required String wie}) async {
    if (van.isEmpty || naar.isEmpty || van == naar) {
      return (status: 400, antwoord: {'error': 'Kies twee verschillende zones.'});
    }
    Map<String, dynamic>? bron;
    if (van.startsWith('spk:')) {
      final id = van.substring(4);
      final stand = cast.laatsteStanden.where((s) => s.id == id).firstOrNull;
      final rij = cast.rijVan(id);
      if (stand != null && rij != null) {
        bron = speakerAlsStand(stand, rij.rij,
            nuMs: zones.nu, geschud: cast.isGeschud(id), herhaal: cast.herhaalVan(id));
      }
    } else {
      bron = zones.standVan(van)?.toJson();
      // De plek zoals hij NU is, niet bij de laatste melding: een toestel meldt hoogstens om de vijf seconden (24-10-2026:
      // de radio begon op de Amp op 20 s, de Shield was al op 33). Met `updatedAt` op nu, zodat een toestel dat
      // overneemt de tijd sindsdien niet nog eens optelt.
      if (bron != null && bron['playing'] == true) {
        final sinds = zones.nu - ((bron['updatedAt'] as num?)?.toInt() ?? zones.nu);
        bron['positionMs'] = ((bron['positionMs'] as num?)?.toInt() ?? 0) + sinds.clamp(0, 60000);
        bron['updatedAt'] = zones.nu;
      }
    }
    final trackId = '${bron?['trackId'] ?? ''}';
    if (bron == null || trackId.isEmpty) return (status: 409, antwoord: {'error': 'Op die zone speelt niets.'});
    // Een radio gaat als radio mee (Saber, 24-10-2026: "ook radio functie, doorgeven naar zones"). Tot nu toe ging
    // alleen de rij mee: bij een radio op een toestel is dat het spelende nummer, en daarna was het stil; bij een
    // radio op een speaker de paar nummers die al klaarstonden.
    //
    // En een AI-lijst als lijst (Saber, 24-12-2026: "stopt aan Billie Jean, ik had 116 liedjes"): ze speelt als radio
    // zonder artiest, dus ging alleen de rij mee die klaarstond — de zeven nummers die hij al had.
    var radioArtiest = '';
    var radioLijst = '';
    if (van.startsWith('spk:')) {
      radioArtiest = radioArtiestOpSpeaker?.call(van.substring(4)) ?? '';
      if (radioArtiest.isNotEmpty) bron['radio'] = {'artiest': radioArtiest, 'naam': radioArtiest};
      if (radioLijstOpSpeaker?.call(van.substring(4)) case final m?) bron['radio'] = m;
    } else {
      radioArtiest = '${(bron['radio'] as Map?)?['artiest'] ?? ''}'.trim();
    }
    radioLijst = '${(bron['radio'] as Map?)?['lijst'] ?? ''}';
    _zoneLog.line('overdracht $van → $naar  (van $wie)${radioArtiest.isEmpty ? '' : '  — radio rond $radioArtiest'}'
        '${radioLijst.isEmpty ? '' : '  — AI-lijst $radioLijst'}');

    if (naar.startsWith('spk:')) {
      final speaker = naar.substring(4);
      final ids = [for (final x in (bron['queue'] as List? ?? const [])) '$x'];
      if (ids.isEmpty) ids.add(trackId);
      final plek = ((bron['index'] as num?)?.toInt() ?? 0).clamp(0, ids.length - 1);
      final positie = (bron['positionMs'] as num?)?.toInt() ?? 0;
      final radioOpPc = bijSpeakerRadio;
      try {
        if ((radioArtiest.isNotEmpty || radioLijst.isNotEmpty) && radioOpPc != null) {
          // De radio op de pc, met het spelende nummer als zaad: dat speelt eerst, en dan spoelen naar de plek.
          final fout = await (radioLijst.isEmpty
              ? radioOpPc(speaker, {'artiest': radioArtiest, 'zaad': trackId})
              : radioOpPc(speaker, {
                  'artiest': '',
                  'lijst': radioLijst,
                  'zaad': trackId,
                  // Wat al klonk, komt niet terug — ook niet wat vóór een eerdere verplaatsing klonk.
                  'gehoord': [
                    for (final x in ((bron['radio'] as Map?)?['gehoord'] as List? ?? const [])) '$x',
                    ...ids.sublist(0, plek),
                  ],
                }));
          if (fout != null) {
            _zoneLog.line('overdracht $van → $naar: de radio startte niet — $fout');
            return (status: 409, antwoord: {'error': fout});
          }
          if (positie > 3000) unawaited(_spoelZodraHetSpeelt(speaker, trackId, positie));
        } else {
          // Spoelt pas als de speaker het nummer heeft (een Sonos negeert een Seek tijdens het laden).
          // Geschud blijft geschud (12-12-2026: van de tv naar de Sonos en terug, en daarna stond shuffle uit).
          // En herhalen ook (12-12-2026, reeks X: van de pc met "alles herhalen" naar de KEF, en daar stond het uit).
          await cast.play(speaker, ids, plek,
              alsZone: true, vanafMs: positie, geschud: bron['shuffle'] == true, herhaal: '${bron['repeat'] ?? 'off'}');
        }
      } catch (e) {
        // Ook in het logboek: op het scherm staat het maar even (Saber, 22-10-2026: "een HTTP fout of zoiets ? ik kon
        // het niet lezen").
        _zoneLog.line('overdracht $van → $naar: de speaker nam het niet aan — $e');
        return (status: 409, antwoord: {'error': 'De speaker nam het niet aan: $e'});
      }
    } else {
      // Eerst los uit een groep, en blijven spelen; dan pas overnemen ([_uitGroep]).
      await _uitGroep(naar.substring(4));
      final r = await zoneOpdracht({'zone': naar, 'cmd': 'neemOver', 'stand': bron, 'id': 'over-${zones.nu}'},
          van: wie);
      if (r.status != 200) return r;
    }
    // De bron stopt zodra het doel speelt — ook een toestel dat het zelf had kunnen zien: dat signaal kon het
    // missen ([_bronVerplaatst]).
    unawaited(_bronVerplaatst(van, naar, trackId));
    return (status: 200, antwoord: {'bezorgd': 1});
  }

  /// Een toestel dat de muziek overneemt, speelt niet meer mee in de groep waarin het volgde: het hoort `samenStop` en
  /// speelt door, en de groep gaat verder zonder hem. Volgt het niemand, dan gebeurt er niets.
  ///
  /// **Waarom (12-12-2026, de proef op 3.9.798).** De pc speelde mee met de Move ("Sonos Move + Pc"), en de muziek ging
  /// van de Move naar de pc: er gebeurde niets. Een volger meldt geen overname (`VerderLuisteren.meldNu`, inGroep) en
  /// staat niet apart in de lijst, dus [_bronVerplaatst] zag het doel nooit spelen en de Move speelde door, met de pc
  /// erbij. Op de pc staat "Hierheen" op precies die kaart. Eerst los, dan pas de overname: anders telt die niet.
  Future<void> _uitGroep(String toestel) async {
    final leider = zones.leiderVan(toestel);
    if (leider == null) return;
    zones.zetToestelGroep(leider, [...?zones.toestelGroepen[leider]]..remove(toestel));
    if (leider.startsWith('spk:')) cast.volgKlok(leider.substring(4), zones.toestelGroepen.containsKey(leider));
    _zoneLog.line('dev:$toestel neemt over: speelt niet meer mee met $leider');
    await _naarToestel(toestel, {'cmd': 'samenStop', 'houdSpelen': true, 'id': 'los-${zones.nu}-$toestel'});
  }

  /// Een radio die net op [speaker] begon met [trackId]: naar [positieMs] zodra hij het speelt (hoogstens 15 s wachten).
  Future<void> _spoelZodraHetSpeelt(String speaker, String trackId, int positieMs) async {
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final z = zones.lijst().where((z) => z.id == 'spk:$speaker').firstOrNull;
      if (z != null && z.playing && z.trackId == trackId) {
        try {
          await cast.control(speaker, 'seek', value: positieMs ~/ 1000);
          _zoneLog.line('overdracht naar spk:$speaker: radio gespoeld naar ${positieMs ~/ 1000} s');
        } catch (e) {
          _zoneLog.line('overdracht naar spk:$speaker: spoelen lukte niet — $e');
        }
        return;
      }
    }
  }

  /// De muziek van [van] ging naar [naar]: zodra [naar] dit nummer ([trackId]) speelt (hoogstens tien seconden
  /// wachten), stopt de bron — een speaker met 'stop', een toestel met de opdracht 'verplaatst' over zijn zonelijn —
  /// en staat ze in de lijst als "Verplaatst naar …" ([ZoneRegister.verplaatst]).
  ///
  /// **Waarom (Saber, 23-10-2026).** *"als ik ze verplaats blijft op de andere ook, om den duur weet ik niet meer welke
  /// speelt"* — en op de vraag wat er met de oude zone moet gebeuren: *"A stopt helemaal"*. Tot nu toe pauzeerde een
  /// toestel als bron vanzelf, als het zichzelf in de gedeelde stand zag; maar dat signaal kon het missen, en zijn
  /// pauze werd door het stilvenster van zes seconden niet gemeld. Dan bleef het in de lijst spelen, met een klok die
  /// doorliep.
  Future<void> _bronVerplaatst(String van, String naar, String trackId) async {
    if (van == naar || van.isEmpty || naar.isEmpty) return;
    for (var i = 0; i < 20; i++) {
      // Ging het doel intussen met een andere zone samen, dan staat het niet meer apart in de lijst maar in die groep
      // ("zet dit in de hal en het kantoor"). Tot 18-12-2026 speelde de bron dan door.
      final doel =
          zones.lijst().where((z) => z.id == naar || (z.id != van && z.groep.contains(naar))).firstOrNull;
      if (doel != null && doel.playing && (trackId.isEmpty || doel.trackId == trackId)) {
        // Twee wegen komen hier (de overdracht zelf, en de melding van wie overnam): maar één keer stoppen.
        if (zones.netVerplaatst(van)) return;
        zones.verplaatst(van, doel.naam);
        _zoneLog.line('overdracht $van → $naar: de bron stopt');
        await _stopBron(van, doel.naam);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    _zoneLog.line('overdracht $van → $naar: het doel speelt na 10 s niet — de bron blijft spelen');
  }

  /// Hoe lang de pc wacht tot een bron meldt dat ze stil is, voor hij het opnieuw vraagt ([_stopBron]).
  @visibleForTesting
  Duration bronStilWacht = const Duration(seconds: 6);

  /// Laat [van] stoppen, en kijk na dat ze ook ECHT stil is (Saber, 23-10-2026: *"let er ook op als er naar een andere
  /// zone wordt verstuurd, dat de zone die niet meer actief is, ook daadwerkelijk stopt met muziek spelen"*).
  ///
  /// - Een toestel krijgt 'verplaatst'; het pauzeert en meldt dat meteen. Komt de opdracht niet aan (de lijn was even
  ///   weg), of meldt het na [bronStilWacht] nog altijd "speelt", dan nog eens: hoogstens vier keer.
  /// - Een speaker krijgt 'stop'. Lukt dat niet, dan 'pause', en zo om en om. (Na 'stop' staat hij meteen als stil in
  ///   de lijst: de pc sluit zijn sessie; alleen een fout zegt dat hij het niet deed.)
  /// - Lukt het niet, dan staat dat in `zones.log`. Een toestel pauzeert dan nog altijd zelf zodra het de stand
  ///   ziet (`VerderLuisteren.opStand`, de overname in de gedeelde stand).
  Future<void> _stopBron(String van, String naarNaam) async {
    final speaker = van.startsWith('spk:');
    for (var poging = 1; poging <= 4; poging++) {
      final cmd = bronStopOpdracht(speaker: speaker, poging: poging);
      final r = await zoneOpdracht({
        'zone': van,
        'cmd': cmd,
        if (!speaker) 'naar': naarNaam,
        'id': 'over-$cmd-${zones.nu}',
      }, van: 'overdracht');
      if (bronIsStil(speaker: speaker, aangekomen: r.status == 200, meldtStil: await _bronStil(van))) {
        if (poging > 1) _zoneLog.line('overdracht: $van is stil na $poging pogingen');
        return;
      }
      _zoneLog.line(r.status == 200
          ? 'overdracht: $van meldt na $cmd nog altijd "speelt" (poging $poging)'
          : 'overdracht: $cmd kwam niet aan bij $van — ${r.antwoord['error'] ?? r.status} (poging $poging)');
    }
    _zoneLog.line('overdracht: $van bleef spelen na 4 pogingen');
  }

  /// Meldt [zone] binnen [bronStilWacht] dat ze niet (meer) speelt?
  Future<bool> _bronStil(String zone) async {
    final tot = DateTime.now().add(bronStilWacht);
    while (true) {
      final z = zones.lijst().where((x) => x.id == zone).firstOrNull;
      if (z == null || !z.playing) return true;
      if (DateTime.now().isAfter(tot)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<void> _zoneOver(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final nee = _quotum(req, kQuotumBediening);
    if (nee != null) return _teVeel(req, nee);
    final body = await _body(req);
    if (body == null) return;
    final kop = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final sleutel = kop.startsWith('Bearer ') ? kop.substring(7).trim() : '';
    final wie = grants.grantFor(sleutel)?.deviceName ?? 'een toestel';
    final r = await zoneOverdracht('${body['van'] ?? ''}', '${body['naar'] ?? ''}', wie: wie);
    return _json(req.response, r.antwoord, status: r.status);
  }

  Future<void> _zoneCmd(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final nee = _quotum(req, kQuotumBediening);
    if (nee != null) return _teVeel(req, nee);
    final body = await _body(req);
    if (body == null) return;
    final kop = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final sleutel = kop.startsWith('Bearer ') ? kop.substring(7).trim() : '';
    final wie = grants.grantFor(sleutel)?.deviceName ?? 'een toestel';
    final buiten = _ingangVan[req] == Ingang.tlsBuiten ? ' (van buiten)' : '';
    final r = await zoneOpdracht(body, van: '$wie$buiten');
    return _json(req.response, r.antwoord, status: r.status);
  }

  late final WarmLog _zoneLog =
      WarmLog('${library.configDir.isEmpty ? logDir : library.configDir}${Platform.pathSeparator}zones.log');

  /// Leeft de app op dit adres (zijn ontvanger, 8124)? Voor de reserve: een open lijn bewijst dat niet. Een veld zodat een
  /// toets het kan zetten.
  @visibleForTesting
  Future<bool> Function(String adres) leeftOp = (adres) async => await probeShield(adres) != null;

  /// Na de reserve, als de lijn terug is: zoveel wachten voor de opdracht gaat. Een veld zodat een toets niet hoeft te
  /// wachten.
  @visibleForTesting
  Duration kNaReserve = const Duration(seconds: 3);

  /// De reserve voor een tv zonder lijn ([zoneOpdracht]): wek [adres] via netwerk-adb en start Debrid Music
  /// (`adb_wekker.dart`). Gezet door main op de pc als adb er staat; null = geen reserve, zoals voorheen.
  Future<bool> Function(String toestel, String adres)? wekViaAdb;

  /// Per toestel het laatste adres waarvan zijn zonelijn kwam: daar woont het toestel voor de reserve. Op schijf, want de
  /// reserve is juist nodig als het toestel er na een herstart van de pc nog niet was.
  final Map<String, String> _tvAdres = {};
  bool _adressenGelezen = false;
  File get _adresBestand =>
      File('${library.configDir.isEmpty ? appDir : library.configDir}${Platform.pathSeparator}toestel_adressen.json');

  String? _adresVoor(String toestel) {
    if (!_adressenGelezen) {
      _adressenGelezen = true;
      try {
        final m = jsonDecode(_adresBestand.readAsStringSync());
        if (m is Map) {
          for (final e in m.entries) {
            _tvAdres.putIfAbsent('${e.key}', () => '${e.value}');
          }
        }
      } catch (_) {/* nog geen bestand */}
    }
    return _tvAdres[toestel];
  }

  /// Voor een toets: een lijn van 127.0.0.1 onthoudt geen adres (geen echte tv).
  @visibleForTesting
  void onthoudAdresVoorToets(String toestel, String adres) => _onthoudAdres(toestel, adres);

  void _onthoudAdres(String toestel, String adres) {
    _adresVoor(toestel);
    if (_tvAdres[toestel] == adres) return;
    _tvAdres[toestel] = adres;
    unawaited(_adresBestand.writeAsString(jsonEncode(_tvAdres)).then((_) {}, onError: (Object _) {}));
  }
  final Transcoder transcoder = Transcoder();

  /// Zichzelf bijwerken op verzoek van een gekoppeld toestel. Zie `pc_bijwerker.dart`.
  final PcBijwerker bijwerker = PcBijwerker();

  /// De voorstellen van de AI voor verzamelingen en correcties (`verzamelvoorstellen.dart`), en hoe Claude te vragen —
  /// gezet door de app.
  Verzamelvoorstellen? verzamelvoorstellen;
  Future<void> Function()? vraagVerzamelvoorstellen;

  Future<void> _verzamelvoorstel(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final v = verzamelvoorstellen;
    if (v == null) return _unavailable(req, 'Deze pc heeft geen voorstellen.');
    return _json(req.response, await v.beantwoord(body, opPc: vraagVerzamelvoorstellen));
  }

  /// AI-afspeellijsten voor een toestel (ai_lijst_vraag.dart): gezet door de app als er een AI-sleutel is.
  AiLijstTaken? aiLijsten;

  /// "Jouw smaak" voor een toestel (`smaak_overzicht.dart`), en wat je vóór deze app draaide.
  SmaakOverzicht Function()? smaak;
  Future<Luistergeschiedenis?> Function()? geschiedenis;

  Future<void> _aiLijst(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final t = aiLijsten;
    if (t == null) return _unavailable(req, 'Deze pc kan geen AI-lijsten maken (geen AI-sleutel).');
    return _json(req.response, t.beantwoord(body));
  }

  /// Nummers ophalen voor de radio van een gekoppeld toestel. Zie `radiohaler.dart`.
  late final Radiohaler radiohaler = Radiohaler(downloads, soulseek, library, settings)
    ..opProef = ((id) => state.radioOpProefIds.contains(id))
    ..bijWees = _radioWees;

  /// Een radiohaal die het toestel losliet maar die toch landde: op proef onder [kRadioWees], zodat hij niet vanzelf naar
  /// een toestel gaat en een volgende radio die hem vraagt hem als radionummer krijgt ([Radiohaler.opProef]).
  void _radioWees(String trackId) {
    final al = [for (final x in (state.radioOpProef[kRadioWees]?['ids'] as List? ?? const [])) '$x'];
    if (al.contains(trackId)) return;
    state.applyOps([
      {'type': 'radioOpProef', 'ids': [...al, trackId]},
    ], deviceId: kRadioWees);
  }
  final int port;
  final String version;
  String token;

  HttpServer? _http;
  HttpServer? _tls;
  HttpServer? _publiek;
  TlsIngang? _tlsIngang;
  TlsIngang? _publiekIngang;

  bool get running => _http != null;

  /// De poorten waar de versleutelde ingangen echt op luisteren, of null.
  int? get tlsBoundPort => _tls?.port;
  int? get publiekBoundPort => _publiek?.port;

  /// The port actually listening. Equals [port] in the app; differs only when [port] is 0, which
  /// tests use to let the OS pick something free rather than fight the running app for 47820.
  int get boundPort => _http?.port ?? port;

  /// Starts listening. Returns null on success, or a message to show the user.
  Future<String?> start() async {
    if (_http != null) return null;
    try {
      // anyIPv4, not `anyIPv4Loopback` and not the default: binding the default address gives an
      // IPv6 socket, and on a network where the other devices only speak IPv4 every connection
      // then fails without a single log line. The Android receiver in the media app was bitten by
      // exactly this — see the note in that project's cast receiver.
      _http = await HttpServer.bind(InternetAddress.anyIPv4, port);
      grants.alleenLezen = false;
    } on SocketException catch (e) {
      // Deze kopie luistert niet. Dan mag ze ook geen koppelingen meer wegschrijven: zie
      // [GrantStore.alleenLezen]. Een tweede kopie zette anders haar eigen, oudere beeld over de
      // lijst heen, en dan moet elk toestel opnieuw koppelen.
      grants.alleenLezen = true;
      return e.osError?.errorCode == 10048 || e.osError?.errorCode == 48
          ? 'Poort $port is al in gebruik door een ander programma.'
          : 'Kon niet starten op poort $port: ${e.osError?.message ?? e.message}';
    }
    _http!.autoCompress = false; // audio and covers are already compressed
    _meldStand();
    unawaited(_serve(_http!));
    // Pas nu: een speaker die na de herstart verder speelt, haalt zijn volgende nummer weer hier.
    unawaited(cast.herstelSessies());
    await _startTls();
    return null;
  }

  /// De versleutelde ingangen. Lukt dat niet (poort bezet), dan draait 47820 gewoon door: zonder
  /// versleutelde weg vallen de toestellen terug op wat ze vandaag doen.
  Future<void> _startTls() async {
    final c = certificaat;
    if (c == null) return;
    Future<(HttpServer, TlsIngang)?> open(int poort, Ingang ingang) async {
      try {
        final i = await TlsIngang.bind(InternetAddress.anyIPv4, poort, c.context());
        final h = HttpServer.listenOn(i)..autoCompress = false;
        unawaited(_serve(h, ingang));
        return (h, i);
      } catch (e) {
        _koppelLog?.line('VERSLEUTELDE POORT $poort niet geopend: $e');
        return null;
      }
    }

    final thuis = await open(tlsPoort, Ingang.tlsThuis);
    _tls = thuis?.$1;
    _tlsIngang = thuis?.$2;
    final p = publiekPoort;
    if (p != null) {
      final buiten = await open(p, Ingang.tlsBuiten);
      _publiek = buiten?.$1;
      _publiekIngang = buiten?.$2;
    }
    _koppelLog?.line('VERSLEUTELD  thuis ${_tls?.port ?? '-'}  buiten ${_publiek?.port ?? '-'}  pin ${c.pin.substring(0, 12)}…');
  }

  Future<void> stop() async {
    _verzonden?.kwartier();
    _verzonden?.stop();
    final http = _http;
    _http = null;
    await http?.close(force: true);
    final tls = _tls;
    final publiek = _publiek;
    final tlsIngang = _tlsIngang;
    final publiekIngang = _publiekIngang;
    _tls = null;
    _publiek = null;
    _tlsIngang = null;
    _publiekIngang = null;
    await tls?.close(force: true);
    await publiek?.close(force: true);
    // **Ook de ingangen zelf.** Een HttpServer uit `listenOn` sluit de socket die hij kreeg NIET
    // (dart:io, `_closeServer = false`): zonder deze twee regels bleef 47822 luisteren en handdrukken
    // aannemen na het stoppen, en mislukte de volgende start met "poort in gebruik". Gevonden met de
    // toets voor de noodrem (sharing_grants_test).
    await tlsIngang?.close();
    await publiekIngang?.close();
  }

  /// Stop for good. Separate from [stop] so switching sharing off and on again doesn't leave the
  /// catalogue detached from the library and quietly serving a frozen snapshot.
  Future<void> dispose() async {
    await stop();
    cast.dispose();
    await _ankerSub?.cancel();
    await _overzichtSub?.cancel();
    await _fotoSub?.cancel();
    await _geopendSub?.cancel();
    await _overnameSub?.cancel();
    await zones.dispose();
    catalog.dispose();
    // Een opslagbeurt die een verzoek net startte (`touch`), nog afmaken: anders gaat hij verloren,
    // of schrijft hij in een map die intussen weg is.
    await grants.wachtOpOpslaan();
  }

  Future<void> _serve(HttpServer server, [Ingang ingang = Ingang.http]) async {
    await for (final request in server) {
      final klok = Stopwatch()..start();
      final pad = request.uri.path;
      // One bad request must never take the server — and with it the whole app — down.
      unawaited(_handle(request, ingang).catchError((Object e, StackTrace s) {
        debugPrint('LAN request failed (${request.uri.path}): $e');
        try {
          request.response.statusCode = HttpStatus.internalServerError;
          request.response.close();
        } catch (_) {/* already closed or hung up */}
      }).whenComplete(() {
        _meldTraagVerzoek(pad, klok.elapsedMilliseconds);
      }));
    }
  }

  /// Een verzoek dat lang duurde, in haper.log — met alleen het pad, nooit de vraag erachter (daar kan een sleutel in
  /// staan). Haperde de pc op een vast ritme zonder één logregel (28-10-2026: om de 20,8 s ~150 ms), dan is dit waar te
  /// zien welk toestel wat vroeg. Muziek en stromen (die lopen minuten) vallen erbuiten.
  static void _meldTraagVerzoek(String pad, int ms) {
    if (ms < 100 || ms >= 5000 || pad.startsWith('/stream/')) return;
    haperVerzoek(pad, ms);
  }

  Future<void> _handle(HttpRequest req, [Ingang ingang = Ingang.http]) async {
    final res = req.response;
    _ingangVan[req] = ingang;
    // Een thuisingang neemt alleen het eigen netwerk, Tailscale en deze pc zelf aan — in code, niet
    // alleen via de firewall: die laat DebridMusic.exe op 'Openbaar' op elke poort binnen (gemeten
    // 14-10-2026), en een toewijzing in de modem naar 47820 zou dan alles openzetten.
    final bron = req.connectionInfo?.remoteAddress;
    if (ingang != Ingang.tlsBuiten && bron != null && !(_bronMagThuis ?? magOpThuisingang)(bron)) {
      _koppelLog?.line('VAN BUITEN op een thuisingang ($ingang) geweigerd: ${bron.address}');
      return _rauw(req, 403, 'Forbidden', {'error': 'Dit kan alleen thuis of via Tailscale.'});
    }
    // CORS alleen op 47820: een browser hoort niet bij de versleutelde ingangen.
    if (ingang == Ingang.http) {
    res.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Headers', 'Authorization, Content-Type, Range, If-None-Match')
      ..set('Access-Control-Allow-Methods', 'GET, POST, HEAD, OPTIONS')
      // Without this a browser client can't read the range headers it just asked for.
      ..set('Access-Control-Expose-Headers', 'Content-Range, Accept-Ranges, Content-Length, ETag');
    }

    if (req.method == 'OPTIONS') {
      res.statusCode = HttpStatus.noContent;
      await res.close();
      return;
    }

    final path = req.uri.path;
    _padVan[res] = path;
    // Het adres nu al: na het sluiten van een antwoord is `connectionInfo` weg, en een stroom telt pas daarna (in
    // verbruik.log stond de muziek dan als "?" en "buiten", 27-10-2026).
    _adresVan[res] = req.connectionInfo?.remoteAddress.address;
    if ((req.headers.value(HttpHeaders.acceptEncodingHeader) ?? '').toLowerCase().contains('gzip')) _magInpakken[res] = true;

    // Unauthenticated on purpose: this is how a device confirms it found the right machine, and
    // how the app itself checks whether a second copy is already running.
    if (path == '/health') {
      // Van buiten alleen dat het deze pc is: geen naam, geen versie, geen aantallen.
      if (ingang == Ingang.tlsBuiten) {
        return _json(res, {
          'status': 'ok',
          if ((settings?.serverId ?? '').isNotEmpty) 'serverId': settings!.serverId,
        });
      }
      return _json(res, {
        'status': 'ok',
        'name': 'debridmusic-desktop',
        'version': version,
        'deviceName': deviceName(),
        'trackCount': library.tracks.length,
        'albumCount': library.albums.length,
        // Deze pc kent `/api/zones` (stap 2.1 van de zones, 21-10-2026).
        'zones': 1,
        // Welke pc dit is, zodat een toestel dat tussen adressen kiest weet dat het de zijne is.
        if ((settings?.serverId ?? '').isNotEmpty) 'serverId': settings!.serverId,
      });
    }

    // Koppelen en ruilen kan niet van buiten (koppelen van overal komt pas met uitlevering C).
    if (ingang == Ingang.tlsBuiten && (path == '/pair' || path == '/pair-cloud' || path == '/api/sleutel/ruil')) {
      return _rauw(req, 403, 'Forbidden', {'error': 'Dit kan alleen thuis of via Tailscale.'});
    }
    // De ruil: alleen op 47822, met de huidige HTTP-sleutel van een echt toestel. Zie [GrantStore.ruil].
    if (path == '/api/sleutel/ruil' && ingang == Ingang.tlsThuis) return _ruil(req);

    // Also unauthenticated, necessarily — this is how a device that has no token gets one.
    // Over 47822 komt er meteen een TLS-sleutel bij.
    if (path == '/pair') return _pair(req, metTls: ingang == Ingang.tlsThuis);

    // Dezelfde soort deur, maar met je account in plaats van zes cijfers. Zie
    // `accountkoppeling.dart` voor waarom die er moest komen: zonder deze weg sloot één haperende
    // Firestore je buiten je eigen muziek, ook met de pc op dezelfde wifi.
    // Koppelen via het account alleen nog versleuteld (47822): een inlogsleutel gaat nooit meer
    // onversleuteld over de lijn. Een app van vóór uitlevering B hoort dat in gewone taal.
    if (path == '/pair-cloud' && ingang == Ingang.http) {
      _koppelLog?.line('PAIR-CLOUD  over 47820 geweigerd (410): een oude app, die moet bijgewerkt worden');
      return _rauw(req, 410, 'Gone', {
        'error': 'Werk de app op dit toestel bij: koppelen via je account gaat nu versleuteld.',
      });
    }
    if (path == '/pair-cloud') return _pairCloud(req, metTls: ingang == Ingang.tlsThuis);

    final van = req.connectionInfo?.remoteAddress.address ?? '?';
    if (!await _authorizedOfHerstel(req, ingang)) {
      // Per adres steeds later, en NOOIT bij een geldige sleutel (die komt hier niet). Zie `remming.dart`.
      final wacht = remming.naMislukt(van);
      if (wacht > Duration.zero) await Future<void>.delayed(wacht);
      // Met een lijf dat nog moet komen: niet via close(), want die wacht op dat lijf (zie [_teGroot]).
      if (req.contentLength > 0 || req.headers.chunkedTransferEncoding) {
        return _rauw(req, 401, 'Unauthorized', const {});
      }
      res.statusCode = HttpStatus.unauthorized;
      return res.close();
    }
    remming.gelukt(van);
    // Een geldig verzoek: deze verbinding telt niet meer mee voor het plafond van de TLS-ingang.
    if (ingang == Ingang.tlsThuis) _tlsIngang?.geldig(req.connectionInfo);
    if (ingang == Ingang.tlsBuiten) {
      _publiekIngang?.geldig(req.connectionInfo);
      final nee = weigerVanBuiten(path, req.method);
      if (nee != null) return _weigerVanBuiten(req, nee);
    }

    switch (path) {
      case '/api/catalog':
        return _catalog(req);
      case '/api/library/artists':
        return _json(res, [for (final a in catalog.snapshot().catalog.artists) a.toJson()]);
      case '/api/library/albums':
        return _json(res, [for (final a in catalog.snapshot().catalog.albums) a.toJson()]);
      case '/api/library/tracks':
        return _tracks(req);
      case '/api/album/facts':
        return _albumFacts(req);
      case '/api/search':
        return _json(res, catalog.search(req.uri.queryParameters['q'] ?? '').toJson());
      case '/api/state':
        return _state(req);
      case '/api/state/ops':
        return _stateOps(req);
      case '/api/events':
        return _events(req);
      case '/api/zones':
        return _json(res, zones.snapshot());
      case '/api/radio/opproef':
        // Wat een radio op proef haalde, als gedeelde id's (nieuw_op_toestel.dart): die van de pc, én die van een radio op
        // een ander toestel die de pc voor hem haalde (20-11-2026, [LanStateStore.radioOpProef]).
        return _json(res, {
          'ids': {
            for (final p in radioOpProef?.call() ?? const <String>[]) catalog.idVoorPad(p),
            ...state.radioOpProefIds,
          }.toList(),
        });
      case '/api/toestel/nogbezig':
        // Wat de pc nog keurt of verbetert ([DownloadManager.inBehandeling]): een toestel haalt het pas daarna
        // (nieuw_op_toestel.dart; Saber, 02-11-2026: "Wachten tot de keuring af is").
        return _json(res, {
          'ids': [for (final p in downloads?.inBehandeling ?? const <String>{}) catalog.idVoorPad(p)],
        });
      case '/api/tijd':
        // De klok van de pc, voor samen spelen (samen.dart `KlokIjk`). Zo kort mogelijk: elke ms telt.
        return _json(res, {'nu': DateTime.now().microsecondsSinceEpoch});
      case '/api/zones/events':
        return _zoneEvents(req);
      case '/api/zones/stand':
        return _zoneStand(req);
      case '/api/zone/cmd':
        return _zoneCmd(req);
      case '/api/zone/transfer':
        return _zoneOver(req);
      case '/api/cast/devices':
        return _json(res, await cast.devices());
      case '/api/cast/play':
        return _castPlay(req);
      case '/api/cast/requeue':
        return _castRequeue(req);
      case '/api/cast/control':
        return _castControl(req, ingang);
      case '/api/cast/status':
        // GET with the id in the query: a phone polls this while a progress bar is on screen, and
        // a body on every poll is needless ceremony.
        return _json(
            res,
            await cast.status(req.uri.queryParameters['deviceId'] ?? '',
                withVolume: req.uri.queryParameters['volume'] == '1'));
      case '/api/online/search':
        return _onlineSearch(req);
      case '/api/online/bestanden':
        return _onlineBestanden(req);
      case '/api/releases':
        return _releases(req);
      case '/api/nieuw':
        return _releases(req, v2: true);
      case '/api/vertaal':
        return _vertaal(req);
      case '/api/aanbevolen':
        return _aanbevolen(req);
      case '/api/ontdek':
        return _ontdek(req);
      case '/api/ontdek/weg':
        return _ontdekWeg(req);
      case '/api/smaak':
        final s = smaak?.call();
        return s == null ? _unavailable(req, 'Deze pc kent je smaak nog niet.') : _json(res, s.toJson());
      case '/api/luistergeschiedenis':
        final g = await geschiedenis?.call();
        return g == null ? _unavailable(req, 'Er is geen geschiedenis.') : _json(res, g.toJson());
      case '/api/online/tracklist':
        return _onlineTracklist(req);
      case '/api/online/download':
        return _onlineDownload(req);
      case '/api/soulseek/search':
        return _soulseekSearch(req);
      case '/api/soulseek/download':
        return _soulseekDownload(req);
      case '/api/soulseek/download-album':
        return _soulseekDownloadAlbum(req);
      case '/api/soulseek/zoek-beter':
        return _soulseekZoekBeter(req);
      case '/api/genoeg':
        return _genoeg(req);
      case '/api/hoezenkeuze':
        return _hoezenKeuze(req);
      case '/api/twijfel':
        return _twijfel(req);
      case '/api/soulseek/berichten':
        return _berichten(req);
      case '/api/soulseek/bericht':
        return _berichtSturen(req);
      case '/api/soulseek/berichten-staat':
        return _berichtenStaat(req);
      case '/api/soort/vraag':
        return _soortVraag(req);
      case '/api/soort/stop':
        return _soortStop(req);
      case '/api/versie':
        return _versie(req);
      case '/api/tidal/zoek':
        return _tidal(req, 'zoek');
      case '/api/tidal/album':
        return _tidal(req, 'album');
      case '/api/tidal/artiest':
        return _tidal(req, 'artiest');
      case '/api/tidal/haal':
        return _tidal(req, 'haal');
      case '/api/releaseart':
        return _releaseArt(req);
      case '/api/boekje':
        return _boekje(req);
      case '/api/boekje/blad':
        return _boekjeBlad(req);
      case '/api/jobs':
        return _json(res, {'jobs': jobsSnapshot()});
      case '/api/jobs/cancel':
        return _jobCancel(req);
      case '/api/jobs/clear':
        return _jobsClear(req);
      case '/api/jobs/stopwens':
        return _jobStopWens(req);
      case '/api/kwaliteit':
        return _kwaliteit(req);
      case '/api/rutracker/sessie':
        return _rutrackerSessie(req);
      case '/api/config':
        return _config(req);
      case '/api/uitwijk':
        return _uitwijk(req);
      case '/api/corrections':
        return _corrections(req);
      case '/api/move/plan':
        return _movePlan(req);
      case '/api/move/apply':
        return _moveApply(req);
      case '/api/update':
        return _update(req, ingang);
      case '/api/radio':
        return _radio(req);
      case '/api/verzamelvoorstel':
        return _verzamelvoorstel(req);
      case '/api/ailijst':
        return _aiLijst(req);
      case '/api/diag/warmte':
        return _warmte(req);
      case '/api/diag/verbruik':
        return _verbruik(req);
      case '/api/diag/schud':
        return _schud(req);
    }

    if (path.startsWith('/stream/')) return _stream(req);
    if (path.startsWith('/groei/')) return _groei(req);
    if (path.startsWith('/kandidaat/')) return _kandidaat(req);
    if (path.startsWith('/art/')) return _art(req);
    if (path.startsWith('/api/artiestfoto/')) return _artiestFoto(req);
    if (path == '/api/artiestfotomaten') {
      return _json(res, {
        for (final MapEntry(key: hash, value: (w, h)) in (await library.fotoMaten()).entries) hash: [w, h],
      });
    }
    if (path == '/api/artiestwie') {
      final wijzer = ArtiestWijzer.vast;
      final naam = req.uri.queryParameters['naam'] ?? '';
      if (wijzer == null || naam.length > 300) {
        res.statusCode = HttpStatus.notFound;
        return res.close();
      }
      return _json(
          res,
          naam.trim().isEmpty
              ? wijzer.vroegerVerkeerd()
              : await wijzer.voorToestel(naam, deezerId: int.tryParse(req.uri.queryParameters['id'] ?? '')));
    }
    if (path == '/api/zelfdeopname') {
      final q = req.uri.queryParameters;
      final t = catalog.trackNu(q['id'] ?? ''), sec = int.tryParse(q['sec'] ?? '') ?? 0;
      final artiest = q['artiest'] ?? '', titel = q['titel'] ?? '';
      final o = library.opnames;
      if (o == null || t == null || sec <= 0 || titel.isEmpty || artiest.length > 300 || titel.length > 300) {
        res.statusCode = HttpStatus.notFound;
        return res.close();
      }
      return _json(res, {'oordeel': (await o.wacht(t, artiest, titel, sec))?.name});
    }
    if (path == '/api/discografie') {
      // Wat deze pc al heeft, van een bezoek of van zijn veeg (Saber, 21-12-2026: "kan dit echt niet sneller").
      final naam = req.uri.queryParameters['naam'] ?? '';
      final j = naam.trim().isEmpty || naam.length > 300
          ? null
          : await DiscographyService(CatalogService(), MusicBrainzService(), DiscogsService(settings ?? AppSettings()))
              .voorToestel(naam);
      if (j == null) {
        res.statusCode = HttpStatus.notFound;
        return res.close();
      }
      return _json(res, j);
    }
    if (path == '/api/artiestliedjes') {
      final naam = req.uri.queryParameters['naam'] ?? '';
      final dienst = ArtiestLiedjesDienst.vast;
      if (dienst == null || naam.trim().isEmpty || naam.length > 300) {
        res.statusCode = HttpStatus.notFound;
        return res.close();
      }
      return _json(res, await dienst.voorToestel(naam, int.tryParse(req.uri.queryParameters['gezien'] ?? '') ?? 0));
    }
    if (path.startsWith('/waarom/')) return _waarom(req);

    res.statusCode = HttpStatus.notFound;
    return res.close();
  }

  /// Eén keer per sessie: misschien staan de koppelingen wél op schijf en niet in het geheugen.
  ///
  /// **Waarom dit bestaat.** Op 30-08-2026 weigerde deze server élk verzoek — ook met de gedeelde
  /// sleutel die gewoon in `settings.json` stond — en `koppeling.log` bevatte die hele dag geen
  /// regel. Van buiten viel niet vast te stellen of hij nul koppelingen had, een lege sleutel, of
  /// allebei; van binnen was er niemand die het nakeek. Een telefoon die er zo uit ligt komt er uit
  /// zichzelf nooit meer in: het inlezen gebeurt één keer, bij het opstarten.
  ///
  /// Dit leest hetzelfde bestand dat hij bij het opstarten had moeten lezen. Er komt dus geen enkele
  /// koppeling bij die er niet al was — het is een herstelpoging, geen achterdeur.
  bool _koppelingenHerladen = false;

  Future<bool> _herlaadKoppelingen() async {
    if (_koppelingenHerladen) return false;
    _koppelingenHerladen = true;
    final voor = grants.all.length;
    try {
      await grants.load();
    } catch (e) {
      _koppelLog?.line('KOPPELINGEN HERLADEN mislukt: $e');
      return false;
    }
    final na = grants.all.length;
    _koppelLog?.line('KOPPELINGEN HERLADEN na een weigering: $voor -> $na');
    return na > voor;
  }

  Future<bool> _authorizedOfHerstel(HttpRequest req, [Ingang ingang = Ingang.http]) async {
    if (_authorized(req, stil: true, ingang: ingang)) return true;
    // Nog één kans, en alleen de eerste keer: opnieuw inlezen en het aanbod nog eens toetsen.
    if (await _herlaadKoppelingen() && _authorized(req, stil: true, ingang: ingang)) return true;
    _authorized(req, ingang: ingang); // nu mét de regel in het logboek
    return false;
  }

  /// Voor de toetsen: welk bronadres op een thuisingang mag. Null = [magOpThuisingang].
  @visibleForTesting
  bool Function(InternetAddress bron)? bronMagThuisVoorToets;
  bool Function(InternetAddress bron)? get _bronMagThuis => bronMagThuisVoorToets;

  /// Een quotum van buiten boeken. Null = mag (en is geboekt); anders de zin voor het toestel. Thuis
  /// en via Tailscale altijd null: daar telt niets.
  String? _quotum(HttpRequest req, Quotumsoort soort, [int aantal = 1]) {
    if (_ingangVan[req] != Ingang.tlsBuiten) return null;
    final kop = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final sleutel = kop.startsWith('Bearer ') ? kop.substring(7).trim() : '';
    final nee = quota.boek(sleutel, soort, aantal);
    if (nee != null) {
      _koppelLog?.line('QUOTUM ${soort.naam} geraakt  "${grants.grantFor(sleutel)?.deviceName ?? '?'}"  ($aantal gevraagd)');
    }
    return nee;
  }

  /// 429 met de zin uit het quotum: wat, en tot wanneer.
  Future<void> _teVeel(HttpRequest req, String zin) =>
      _json(req.response, {'error': zin}, status: HttpStatus.tooManyRequests);

  Future<void> _weigerVanBuiten(HttpRequest req, String waarom) {
    if (req.contentLength > 0 || req.headers.chunkedTransferEncoding) {
      return _rauw(req, 403, 'Forbidden', {'error': waarom});
    }
    return _json(req.response, {'error': waarom}, status: HttpStatus.forbidden);
  }

  bool _authorized(HttpRequest req, {bool stil = false, Ingang ingang = Ingang.http}) {
    final header = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final bearer = header.startsWith('Bearer ') ? header.substring(7).trim() : '';
    final adres = req.connectionInfo?.remoteAddress;
    // Versleuteld: alleen een TLS-sleutel, en alleen in de kop. Nooit de gedeelde sleutel, nooit
    // `?token=` (een adres met een sleutel erin belandt in logboeken en geschiedenis).
    if (ingang != Ingang.http) {
      if (bearer.isNotEmpty && grants.acceptsTls(bearer)) {
        final via = ingang == Ingang.tlsBuiten ? 'buiten' : (adres == null ? null : toestelWeg(adres));
        if (grants.touch(bearer, via: via)) unawaited(grants.save());
        return true;
      }
      if (!stil) _noteerWeigering(req, bearer);
      return false;
    }
    // The query form is not laziness: a UPnP renderer and an <audio> tag both fetch the URL
    // themselves and have nowhere to put a header.
    final query = req.uri.queryParameters['token'] ?? '';
    final offered = bearer.isNotEmpty ? bearer : query;
    if (offered.isEmpty) return false;

    // Een TLS-sleutel hoort hier nooit: hij reisde nu onversleuteld. Weigeren, intrekken en melden.
    if (grants.isTlsSleutel(offered)) {
      if (!stil) {
        final g = grants.grantFor(offered);
        grants.trekSleutelIn(offered);
        unawaited(grants.save());
        _koppelLog?.line('TLS-SLEUTEL OP 47820  "${g?.deviceName ?? '?'}"  van ${adres?.address ?? '?'} — ingetrokken');
        rodeMelding.value = 'De versleutelde sleutel van "${g?.deviceName ?? 'een toestel'}" kwam onversleuteld '
            'binnen en is ingetrokken. Het toestel koppelt vanzelf opnieuw.';
      }
      return false;
    }

    // A per-device grant, or the one shared token this used to have. The legacy check stays and is
    // NOT rotated on upgrade: a device paired yesterday must keep working the moment this ships,
    // and unpairing everything at once is exactly what the old design was stuck with.
    if (grants.accepts(offered)) {
      if (grants.touch(offered, via: adres == null ? null : toestelWeg(adres))) unawaited(grants.save());
      if (grants.grantFor(offered)?.legacy ?? false) _gedeeldGebruikt(req);
      return true;
    }
    // De gedeelde sleutel, en bij twijfel die uit de instellingen.
    //
    // Dit veld wordt gezet door `applySettings`. Loopt dat mis of te laat, dan staat hier een lege
    // tekst en weigert de server ook de sleutel die gewoon in `settings.json` staat — zonder dat er
    // iets te zien is. Wat er op schijf staat is de waarheid; dit is dezelfde sleutel, niet een
    // tweede.
    final gedeeld = token.isNotEmpty ? token : (settings?.lanToken ?? '');
    if (gedeeld.isNotEmpty && _constantTimeEquals(offered, gedeeld)) {
      _gedeeldGebruikt(req);
      return true;
    }
    if (!stil) _noteerWeigering(req, offered);
    return false;
  }

  /// Waarvoor de gedeelde sleutel nog gebruikt wordt, en van waar. Eén regel per pad en adres per uur.
  ///
  /// **Waarom.** Sinds 14-10-2026 krijgt elk toestel een sleutel van zichzelf, maar de gedeelde blijft
  /// geldig: de pc zet hem zelf in elke cast-URL naar Sonos en KEF, en een toestel dat nog niet opnieuw
  /// koppelde gebruikt hem misschien ook. Het plan beperkt hem later tot wat hij werkelijk nodig
  /// heeft — en dat wordt eerst een week gemeten, hier, in plaats van geraden.
  void _gedeeldGebruikt(HttpRequest req) {
    final delen = req.uri.pathSegments;
    final soort = delen.isEmpty ? '/' : '/${delen.take(delen.length > 1 && delen[0] == 'api' ? 2 : 1).join('/')}';
    final van = req.connectionInfo?.remoteAddress.address ?? '?';
    final sleutel = '$soort $van';
    final nu = DateTime.now();
    final vorige = _gedeeldGezien[sleutel];
    if (vorige != null && nu.difference(vorige) < const Duration(hours: 1)) return;
    if (_gedeeldGezien.length > 500) _gedeeldGezien.clear();
    _gedeeldGezien[sleutel] = nu;
    _koppelLog?.line('GEDEELDE SLEUTEL  ${req.method} $soort  van $van'
        '${req.connectionInfo?.remoteAddress.isLoopback ?? false ? ' (deze pc)' : ''}');
  }

  final _gedeeldGezien = <String, DateTime>{};

  /// Eén regel per weigering, hoogstens één per tien seconden — een client die blijft pollen mag geen
  /// logboek van megabytes maken, en WarmLog schrijft synchroon met een flush per regel.
  void _noteerWeigering(HttpRequest req, String offered) {
    _geweigerd++;
    final nu = DateTime.now();
    if (nu.difference(_laatsteWeigerRegel).inSeconds < 10) return;
    _laatsteWeigerRegel = nu;
    _koppelLog?.line('GEWEIGERD ${req.uri.path}  van ${req.connectionInfo?.remoteAddress.address}'
        '  sleutel ${offered.length < 8 ? "(kort)" : "${offered.substring(0, 4)}…"}'
        '  koppelingen in geheugen: ${grants.all.length}'
        '  gedeelde sleutel: ${token.isEmpty ? "LEEG" : "${token.substring(0, 4)}… (${token.length})"}'
        '  totaal geweigerd deze sessie: $_geweigerd');
  }

  /// Not `==`. Comparing a secret with an early-exit comparison leaks, through timing, how much of
  /// a guess was right — which is the one thing a guesser needs.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _catalog(HttpRequest req) async {
    final snap = catalog.snapshot();
    final res = req.response;
    // A client that already has this version gets 304 and no body. With a library of tens of
    // thousands of tracks that is the difference between a sync costing megabytes and costing
    // nothing, which matters when four devices re-check every time they wake up.
    // Het merk van alleen je keuzes ([CatalogSnapshot.keuzeMerk]) bij elk antwoord: een onbediende tv die alleen het
    // merkteken vraagt, haalt de catalogus dan toch meteen als je een hoes of cd aanwees.
    res.headers.set('X-Keuze-Merk', snap.keuzeMerk);
    if (req.headers.value(HttpHeaders.ifNoneMatchHeader) == snap.etag) {
      res.statusCode = HttpStatus.notModified;
      res.headers.set(HttpHeaders.etagHeader, snap.etag);
      return res.close();
    }
    // Alleen het merkteken (een toestel onderweg, dataverbruik 27-10-2026): de catalogus verandert soms elke 45 s door
    // een achtergrondronde, en dan ging hij telkens helemaal mee. Het toestel haalt hem zelf als het tijd is.
    if (req.uri.queryParameters['alleenMerk'] == '1') {
      res.statusCode = HttpStatus.ok;
      res.headers
        ..set(HttpHeaders.etagHeader, snap.etag)
        ..set('X-Alleen-Merk', '1');
      res.headers.contentLength = 0;
      return res.close();
    }
    res.statusCode = HttpStatus.ok;
    res.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8')
      ..set(HttpHeaders.etagHeader, snap.etag);
    // Ingepakt als de client dat aankan.
    //
    // `autoCompress` staat serverbreed uit, en met reden: audio en hoezen zijn al gecomprimeerd en
    // die nog eens door gzip halen kost alleen rekentijd. Maar dat zette het óók uit voor dit
    // antwoord — het enige dat groot én goed samendrukbaar is. Deze JSON is megabytes, en de
    // cloudkopie in dit project meet zelf dat diezelfde tekst ongeveer vijfvoudig comprimeert. Vier
    // toestellen betaalden dat na elke wijziging vijfvoudig te veel over wifi.
    //
    // Dus hier expliciet, alleen voor de catalogus. De ETag blijft die van de ONgecomprimeerde
    // inhoud, zodat een 304 precies hetzelfde blijft betekenen; `Vary` staat erbij zodat niets
    // onderweg een ingepakt antwoord aan een client geeft die er niet om vroeg.
    final magInpakken =
        (req.headers.value(HttpHeaders.acceptEncodingHeader) ?? '').toLowerCase().contains('gzip');
    final lijf = magInpakken ? snap.gzipJson : snap.json;
    if (magInpakken) res.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
    res.headers.set(HttpHeaders.varyHeader, HttpHeaders.acceptEncodingHeader);
    res.headers.contentLength = lijf.length;
    res.add(lijf);
    _telVerzonden(res, Verkeerssoort.catalogus, lijf.length);
    return res.close();
  }

  /// What this record IS — its pressing, the label's tracklist, what is missing.
  ///
  /// The PC answers this so that no other device ever has to. Before, every device ran its own
  /// MusicBrainz search on every album open: four devices browsing meant four independent
  /// six-request chains against the same anonymous one-per-second budget, each with its own cache,
  /// none of them helping the others. Now the answer is worked out once, here, and handed out.
  ///
  /// Resolved on demand when it is not yet known, rather than 404ing. Otherwise a client could only
  /// see facts for albums somebody had already opened ON the PC, which is not a rule anyone could
  /// predict from the outside.
  Future<void> _albumFacts(HttpRequest req) async {
    final res = req.response;
    final id = req.uri.queryParameters['albumId'] ?? '';
    final album = catalog.album(id);
    if (album == null) return _json(res, {'error': 'unknown album'}, status: HttpStatus.notFound);

    final uid = library.uidOf(album);
    final hash = library.trackSetHashFor(album);
    var facts = library.facts.get(uid);

    if (needsResolve(facts,
        trackSetHash: hash,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        pinnedMbid: library.pinnedMbid(album),
        pinned: library.pinnedRelease(album),
        // Null on a client, which has no files to fingerprint anyway.
        canHear: settings != null && canHear(settings!),
        force: req.uri.queryParameters['force'] == '1')) {
      final mb = musicbrainz;
      final s = settings;
      if (mb != null && s != null && uid.isNotEmpty) {
        // Nooit langer dan vier seconden laten wachten. Een toestel krijgt dan wat er al bekend is
        // — of niets, en dan toont het zijn eigen nummers — terwijl de zoektocht hier doorloopt en
        // bewaard wordt. Gemeten op 12-09-2026: mediaan 84 ms, langste 1,9 s. Dit knipt alleen de
        // staart eraf, en die staart stond op het scherm van een telefoon.
        final zoek = resolveAlbumFacts(album,
                uid: uid,
                trackSetHash: hash,
                mb: mb,
                settings: s,
                pinnedMbid: library.pinnedMbid(album),
                pinned: library.pinnedRelease(album))
            .then<AlbumFacts?>((verse) {
              library.facts.put(verse, folder: library.sidecarFolderFor(album));
              return verse;
            })
            .catchError((_) => null);
        facts = await zoek.timeout(const Duration(seconds: 4), onTimeout: () => facts);
      }
    }

    // Nothing known and nothing able to find out — say so at once. A client that gets this shows
    // the tracks it has, which is what it showed before any of this existed.
    if (facts == null) return _json(res, {'error': 'no facts'}, status: HttpStatus.notFound);

    // Cheap to revalidate: the body is a tracklist, and it changes about as often as the record
    // does. A client that already has this version pays a few bytes.
    final etag = '"$uid-${facts.updatedMs}"';
    if (req.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
      res.statusCode = HttpStatus.notModified;
      res.headers.set(HttpHeaders.etagHeader, etag);
      return res.close();
    }
    res.headers.set(HttpHeaders.etagHeader, etag);
    return _json(res, facts.toJson());
  }

  Future<void> _tracks(HttpRequest req) async {
    final all = catalog.snapshot().catalog.tracks;
    final albumId = req.uri.queryParameters['albumId'];
    final artistId = req.uri.queryParameters['artistId'];
    final filtered = all.where((t) =>
        (albumId == null || t.albumId == albumId) && (artistId == null || t.artistId == artistId));
    return _json(req.response, [for (final t in filtered) t.toJson()]);
  }

  /// Trade a six-digit code for a token of this device's own.
  ///
  /// Answers exactly the same way for a wrong code and for pairing not being open at all, so
  /// nothing on the network can work out whether a code is currently on screen.
  ///
  /// **Sinds 14-10-2026 een eigen sleutel, niet de gedeelde.** Hier ging de gedeelde sleutel de deur
  /// uit — dezelfde die in elke cast-URL naar Sonos en KEF staat, en die niet per toestel in te
  /// trekken is. Nu krijgt elk toestel een rij en een sleutel van zichzelf. Een toestel van vóór deze
  /// versie stuurt geen id mee; dan maakt de pc er een (zelfde vorm als `device_identity.dart`).
  Future<void> _pair(HttpRequest req, {bool metTls = false}) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final body = await _leesLijf(req, lijfZonderSleutel);
    if (body == null) return;
    final decoded = jsonDecode(body.isEmpty ? '{}' : body);
    final map = decoded is Map ? decoded.cast<String, dynamic>() : <String, dynamic>{};
    final opgegeven = map['deviceId'];
    if (opgegeven != null && (opgegeven is! String || !geldigToestelId(opgegeven))) {
      return _json(req.response, {'error': 'Dit toestel stuurde een ongeldig id mee.'},
          status: HttpStatus.badRequest);
    }
    if (!pairing.redeem((map['code'] ?? '').toString())) {
      req.response.statusCode = HttpStatus.forbidden;
      return req.response.close();
    }
    final id = (opgegeven as String?) ?? generateDeviceToken();
    final naam = schoneToestelnaam(map['deviceName']);
    final grant = grants.nieuweSleutel(
      deviceId: id,
      deviceName: naam,
      platform: schoneToestelnaam(map['platform'], leeg: ''),
      metTls: metTls,
    );
    await grants.save();
    _meldNieuweSleutel(req, grant, via: 'code');
    if (metTls) _tlsIngang?.geldig(req.connectionInfo);
    return _json(req.response, {
      'token': grant.token,
      if (grant.tlsToken != null) 'tlsToken': grant.tlsToken,
      'deviceId': id,
      'name': deviceName(),
      'trackCount': library.tracks.length,
    });
  }

  /// De eenmalige ruil (alleen op 47822): de huidige HTTP-sleutel van dit toestel in het lijf, een
  /// TLS-sleutel terug. Zie [GrantStore.ruil] voor wie mag.
  ///
  /// **Een 409 is een alarm.** Het echte toestel ruilt hoogstens één keer. Heeft het toestel al een
  /// TLS-sleutel en vraagt iemand opnieuw met zijn HTTP-sleutel, dan had iemand anders die HTTP-sleutel
  /// (afgeluisterd op het netwerk thuis) — of het toestel zelf zijn TLS-sleutel kwijt. Hoe dan ook:
  /// rood op de pc, met wat te doen.
  Future<void> _ruil(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final van = req.connectionInfo?.remoteAddress.address ?? '?';
    final body = await _leesLijf(req, lijfZonderSleutel);
    if (body == null) return;
    Map<String, dynamic> map;
    try {
      final d = jsonDecode(body.isEmpty ? '{}' : body);
      map = d is Map ? d.cast<String, dynamic>() : <String, dynamic>{};
    } on FormatException {
      map = <String, dynamic>{};
    }
    final http = (map['sleutel'] ?? '').toString();
    final gedeeld = token.isNotEmpty ? token : (settings?.lanToken ?? '');
    if (http.isNotEmpty && gedeeld.isNotEmpty && _constantTimeEquals(http, gedeeld)) {
      _koppelLog?.line('RUIL  geweigerd: de gedeelde sleutel, van $van');
      return _json(req.response, {'error': 'De gedeelde sleutel kan niet omgeruild worden.'}, status: HttpStatus.forbidden);
    }
    final r = grants.ruil(http);
    switch (r.status) {
      case 200:
        remming.gelukt(van);
        // Eerst naar schijf, dan pas teruggeven: een pc die daarna omvalt, mag geen toestel achterlaten
        // met een sleutel die hij nooit gekend heeft.
        await grants.save();
        _tlsIngang?.geldig(req.connectionInfo);
        _koppelLog?.line('RUIL  "${r.grant!.deviceName}" gebruikt nu een versleutelde verbinding (van $van)');
        // Een nieuwe sleutel is een melding op de pc, ook deze — met [Intrekken] voor die ene sleutel.
        grants.nieuweSleutelMelding.value = SleutelMelding(
          deviceId: r.grant!.deviceId,
          deviceName: r.grant!.deviceName,
          bestaand: true,
          via: 'ruil',
          van: van,
          sleutel: r.tls!,
        );
        return _json(req.response, {'tlsToken': r.tls});
      case 409:
        _koppelLog?.line('RUIL  NOG EENS voor "${r.grant?.deviceName ?? '?'}" (van $van) — geweigerd, rood gemeld');
        rodeMelding.value = 'De sleutel van "${r.grant?.deviceName ?? 'een toestel'}" werd al door een ander toestel '
            'omgeruild. Trek die sleutel in bij Instellingen → Delen → Toestellen.';
        return _json(req.response, {
          'error': 'De sleutel van dit toestel werd al door een ander toestel omgeruild. Trek die sleutel in op je pc.'
        }, status: HttpStatus.conflict);
      default:
        final wacht = remming.naMislukt(van);
        if (wacht > Duration.zero) await Future<void>.delayed(wacht);
        _koppelLog?.line('RUIL  geweigerd (${r.status}) van $van');
        return _json(req.response, {'error': 'Deze sleutel kan niet omgeruild worden.'}, status: r.status);
    }
  }

  /// Elke nieuwe sleutel: één regel in `koppeling.log` en een melding op de pc. Zie [SleutelMelding].
  void _meldNieuweSleutel(HttpRequest req, DeviceGrant grant, {required String via}) {
    final van = req.connectionInfo?.remoteAddress.address ?? '?';
    final bestaand = grant.oudereTokens.isNotEmpty;
    _koppelLog?.line('${bestaand ? 'NIEUWE SLEUTEL' : 'NIEUW TOESTEL'}  "${grant.deviceName}"'
        '  via $via  van $van  (${grant.oudereTokens.length} eerdere sleutel(s) blijven geldig)');
    grants.nieuweSleutelMelding.value = SleutelMelding(
      deviceId: grant.deviceId,
      deviceName: grant.deviceName,
      bestaand: bestaand,
      via: via,
      van: van,
      sleutel: grant.token,
    );
  }

  /// Toegang op grond van het ACCOUNT, over het lokale netwerk, zonder Firestore.
  ///
  /// Het toestel stuurt zijn verse inlogsleutel; deze pc vraagt bij Google van wie die is en
  /// vergelijkt dat met zijn eigen account. Zie `accountkoppeling.dart` voor de beslissing zelf en
  /// waarom die apart staat.
  ///
  /// **Elke weigering wordt opgeschreven.** Dit is een deur naar je hele bibliotheek; als er ooit
  /// iets vreemds langskomt hoort dat in `koppeling.log` te staan en niet alleen in een 403 die
  /// niemand ziet.
  Future<void> _pairCloud(HttpRequest req, {bool metTls = false}) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final opzoeker = uidVanSleutel;
    final mijn = (cloudUid?.call() ?? '').trim();
    if (opzoeker == null) {
      // Deze bouw kent geen Firebase. Dan is de code de enige weg, en dat is een antwoord.
      _koppelLog?.line('PAIR-CLOUD  geweigerd: deze pc kent geen account-inlog');
      return _json(req.response, {'error': koppelweigering(uidVanSleutel: '', uidVanPc: '')},
          status: HttpStatus.forbidden);
    }

    final body = await _leesLijf(req, lijfZonderSleutel);
    if (body == null) return;
    final decoded = jsonDecode(body.isEmpty ? '{}' : body);
    final map = decoded is Map ? decoded.cast<String, dynamic>() : <String, dynamic>{};
    final sleutel = (map['idToken'] ?? '').toString();

    // Het eigen id van het toestel, en alleen een geldig: één rij per toestel, zodat intrekken werkt.
    // Hier stond `deviceId ?? naam` — een toestel zonder id kreeg zijn NAAM als id, en twee gsm's met
    // dezelfde naam deelden dan één sleutel. En nooit `legacy`: die rij is de gedeelde sleutel.
    // Vóór Google: een verzoek dat toch geweigerd wordt, kost geen opzoeking.
    final id = map['deviceId'];
    if (id is! String || !geldigToestelId(id)) {
      _koppelLog?.line('PAIR-CLOUD  geweigerd: geen geldig toestel-id meegestuurd');
      return _json(req.response, {'error': 'Dit toestel stuurde geen geldig id mee. Werk de app bij.'},
          status: HttpStatus.badRequest);
    }

    // De eerste blik: rommel krijgt meteen nee, zonder Google en zonder het budget te raken.
    final project = (firebaseProject?.call() ?? '').trim();
    if (project.isNotEmpty) {
      final waarom = inlogsleutelFout(sleutel, project: project);
      if (waarom != null) {
        _koppelLog?.line('PAIR-CLOUD  geweigerd vóór Google: $waarom');
        return _json(req.response,
            {'error': 'Je inlogsleutel klopt niet ($waarom). Log opnieuw in en probeer het nog eens.'},
            status: HttpStatus.forbidden);
      }
    }
    final weerOm = koppelBudget.neem();
    if (weerOm != null) {
      final om = '${weerOm.hour.toString().padLeft(2, '0')}:${weerOm.minute.toString().padLeft(2, '0')}';
      _koppelLog?.line('PAIR-CLOUD  geremd: te veel pogingen, weer vanaf $om');
      return _json(
          req.response,
          {
            'error': 'Er wordt nu te vaak geprobeerd te koppelen via je account. '
                'Probeer het om $om opnieuw, of koppel met de zes cijfers op de pc.'
          },
          status: HttpStatus.tooManyRequests);
    }

    String vanWie;
    try {
      vanWie = await opzoeker(sleutel);
    } catch (e) {
      // Google onbereikbaar. Dat is geen weigering maar een "nu niet", en het verschil hoort op het
      // scherm van het toestel te staan -- anders ga je een wachtwoord zoeken dat prima was.
      _koppelLog?.line('PAIR-CLOUD  niet na te kijken: $e');
      return _json(
        req.response,
        {'error': 'Je pc kon je inlog niet nakijken bij Google. Probeer het zo nog eens.'},
        status: HttpStatus.serviceUnavailable,
      );
    }

    if (!magKoppelenOpAccount(uidVanSleutel: vanWie, uidVanPc: mijn)) {
      _koppelLog?.line('PAIR-CLOUD  geweigerd'
          '  sleutel van: ${vanWie.isEmpty ? "(onbekend)" : "…${vanWie.substring(vanWie.length > 6 ? vanWie.length - 6 : 0)}"}'
          '  deze pc: ${mijn.isEmpty ? "(niet ingelogd)" : "…${mijn.substring(mijn.length > 6 ? mijn.length - 6 : 0)}"}');
      return _json(req.response,
          {'error': koppelweigering(uidVanSleutel: vanWie, uidVanPc: mijn)},
          status: HttpStatus.forbidden);
    }

    final naam = schoneToestelnaam(map['deviceName']);
    final grant = grants.nieuweSleutel(
      deviceId: id,
      deviceName: naam,
      platform: schoneToestelnaam(map['platform'], leeg: ''),
      metTls: metTls,
    );
    // Eerst naar schijf, dan pas teruggeven. Andersom zou een pc die daarna omvalt een toestel
    // achterlaten met een sleutel waar hij nooit meer van gehoord heeft.
    await grants.save();
    _meldNieuweSleutel(req, grant, via: 'account');
    if (metTls) _tlsIngang?.geldig(req.connectionInfo);
    return _json(req.response, {
      'token': grant.token,
      if (grant.tlsToken != null) 'tlsToken': grant.tlsToken,
      'name': deviceName(),
      'trackCount': library.tracks.length,
    });
  }

  Future<void> _castPlay(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final map = await _body(req);
    if (map == null) return;
    try {
      await cast.play(
        (map['deviceId'] ?? '') as String,
        [for (final id in (map['trackIds'] as List? ?? const [])) id.toString()],
        (map['index'] as int?) ?? 0,
      );
      return await _json(req.response, {'ok': true});
    } catch (e) {
      // A speaker that has gone off the network, or a track that isn't there any more. The
      // client shows this, so it must read like something a person can act on.
      return _json(req.response, {'error': '$e'}, status: HttpStatus.badRequest);
    }
  }

  /// Dezelfde nummers in een andere volgorde, terwijl het lopende nummer doorspeelt.
  Future<void> _castRequeue(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final map = await _body(req);
    if (map == null) return;
    try {
      await cast.requeue(
        (map['deviceId'] ?? '') as String,
        [for (final id in (map['trackIds'] as List? ?? const [])) id.toString()],
        (map['index'] as int?) ?? 0,
      );
      return await _json(req.response, {'ok': true});
    } catch (e) {
      return _json(req.response, {'error': '$e'}, status: HttpStatus.badRequest);
    }
  }

  Future<void> _castControl(HttpRequest req, [Ingang ingang = Ingang.http]) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final map = await _body(req);
    if (map == null) return;
    // Van buiten: wat al speelt pauzeren, stoppen of zachter zetten — niet thuis iets laten afspelen.
    if (ingang == Ingang.tlsBuiten && !const {'pause', 'stop', 'volume'}.contains(map['action'])) {
      return _json(req.response, {'error': 'Op een speaker thuis iets afspelen kan alleen thuis of via Tailscale.'},
          status: HttpStatus.forbidden);
    }
    try {
      await cast.control(
        (map['deviceId'] ?? '') as String,
        (map['action'] ?? '') as String,
        value: map['value'] as int?,
      );
      return await _json(req.response, {'ok': true});
    } catch (e) {
      return _json(req.response, {'error': '$e'}, status: HttpStatus.badRequest);
    }
  }

  /// Hoeveel een verzoek ZONDER sleutel mag meesturen (`/pair`, `/pair-cloud`): zes cijfers of een
  /// inlogsleutel van ongeveer een kilobyte, met ruimte.
  static const kLijfZonderSleutel = 4 * 1024;

  /// En met een geldige sleutel. Ruim, want een catalogusbewerking of een rij favorieten kan groot
  /// zijn: dit is een grens tegen een lijf dat het geheugen volloopt, geen quotum.
  static const kLijfMetSleutel = 8 * 1024 * 1024;

  /// Voor de toetsen, die de grens niet met acht megabyte willen bewijzen.
  @visibleForTesting
  int lijfZonderSleutel = kLijfZonderSleutel;
  @visibleForTesting
  int lijfMetSleutel = kLijfMetSleutel;

  /// Het lijf van een verzoek, hoogstens [max] bytes. Daarboven null, en dan is er al 413 gestuurd.
  ///
  /// **Waarom dit er moest komen.** Elke route las het lijf met `utf8.decoder.bind(req).join()`:
  /// onbegrensd, in het geheugen. Ook `/pair` en `/pair-cloud`, die zonder sleutel open staan — wie
  /// het netwerk op kon, kon de pc zo een gigabyte laten bufferen. Een lijf dat zijn lengte vooraf
  /// opgeeft wordt meteen geweigerd, zonder één byte te lezen; een lijf zonder lengte wordt tijdens
  /// het lezen afgebroken zodra het over de grens gaat.
  Future<String?> _leesLijf(HttpRequest req, int max) async {
    if (req.contentLength > max) {
      await _teGroot(req, max);
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    var teGroot = false;
    await for (final stuk in req) {
      bytes.add(stuk);
      if (bytes.length > max) {
        teGroot = true;
        break;
      }
    }
    if (teGroot) {
      await _teGroot(req, max);
      return null;
    }
    try {
      return utf8.decode(bytes.takeBytes());
    } on FormatException {
      await _json(req.response, {'error': 'Dat verzoek is geen geldige tekst.'},
          status: HttpStatus.badRequest);
      return null;
    }
  }

  /// 413, rechtstreeks op de verbinding, en dan de verbinding dicht.
  ///
  /// **Niet via `response.close()`.** Gemeten op 14-10-2026 (`scratchpad/meet_413`): Dart houdt een
  /// antwoord vast tot het aangekondigde lijf helemaal binnen is. Een verzoek dat "10 MB" aankondigt
  /// en niets stuurt, kreeg na drie seconden nog geen antwoord — en hield de verbinding zo lang open
  /// als de afzender wou. Via `detachSocket` kwam de 413 na 2 ms aan.
  Future<void> _teGroot(HttpRequest req, int max) => _rauw(req, 413, 'Request Entity Too Large',
      {'error': 'Dat verzoek is te groot (meer dan ${max ~/ 1024} KB).'});

  /// Een antwoord rechtstreeks op de verbinding, en dan de verbinding dicht. Voor als het lijf van
  /// het verzoek niet gelezen wordt: dan houdt `response.close()` het antwoord vast (zie [_teGroot]).
  Future<void> _rauw(HttpRequest req, int status, String woord, Map<String, dynamic> body) async {
    final lijf = utf8.encode(jsonEncode(body));
    final sok = await req.response.detachSocket(writeHeaders: false);
    try {
      sok.add(utf8.encode('HTTP/1.1 $status $woord\r\n'
          'Content-Type: application/json; charset=utf-8\r\n'
          'Content-Length: ${lijf.length}\r\n'
          'Connection: close\r\n\r\n'));
      sok.add(lijf);
      await sok.flush().timeout(const Duration(seconds: 5));
    } catch (_) {/* de afzender is al weg */} finally {
      sok.destroy();
    }
  }

  /// Null als het lijf te groot of geen tekst was; dan is het antwoord al verstuurd.
  Future<Map<String, dynamic>?> _body(HttpRequest req) async {
    final text = await _leesLijf(req, lijfMetSleutel);
    if (text == null) return null;
    final decoded = jsonDecode(text.isEmpty ? '{}' : text);
    return decoded is Map ? decoded.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// Wie er net nog keek: toestel-id → naam en wanneer. Voor "Speel op …" op de pc (Saber, 17-10-2026):
  /// alleen een toestel waarop de app open staat, kan overnemen. Zie verder_luisteren.dart.
  final Map<String, ({String naam, int op})> aanwezig = {};

  /// De toestellen die de laatste [binnen] naar de stand keken.
  List<({String id, String naam})> aanwezigeToestellen({Duration binnen = const Duration(seconds: 15)}) {
    final grens = DateTime.now().millisecondsSinceEpoch - binnen.inMilliseconds;
    return [
      for (final e in aanwezig.entries)
        if (e.value.op >= grens) (id: e.key, naam: e.value.naam),
    ];
  }

  Future<void> _state(HttpRequest req) async {
    final since = int.tryParse(req.uri.queryParameters['since'] ?? '');
    final toestel = req.uri.queryParameters['toestel'] ?? '';
    if (toestel.isNotEmpty) {
      aanwezig[toestel] = (
        naam: req.uri.queryParameters['naam'] ?? toestel,
        op: DateTime.now().millisecondsSinceEpoch,
      );
      zones.gezien(toestel, naam: req.uri.queryParameters['naam']);
    }
    // Nothing durable has changed since the client last looked. The position may well have, so
    // it rides along — it is a handful of bytes and saves a second round trip.
    // De rij alleen als die anders is dan wat het toestel al heeft ([rijMerk], dataverbruik 27-10-2026).
    final heeftAl = req.uri.queryParameters['rijMerk'];
    if (since != null && since == state.rev) {
      return _json(req.response, {
        'rev': state.rev,
        'progressRev': state.progressRev,
        'unchanged': true,
        'progress': standVoor(state.progress, heeftAl: heeftAl),
        if (state.verzoek != null) 'verzoek': state.verzoek,
      });
    }
    final snap = state.snapshot();
    if (heeftAl != null) snap['progress'] = standVoor(state.progress, heeftAl: heeftAl);
    return _json(req.response, snap);
  }

  Future<void> _stateOps(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final body = await _leesLijf(req, lijfMetSleutel);
    if (body == null) return;
    final decoded = jsonDecode(body.isEmpty ? '{}' : body);
    final map = decoded is Map ? decoded.cast<String, dynamic>() : <String, dynamic>{};
    final result = state.applyOps(
      (map['ops'] as List?) ?? const [],
      deviceId: (map['deviceId'] ?? '') as String,
      deviceName: (map['deviceName'] ?? '') as String,
    );
    return _json(req.response, result);
  }

  /// Server-sent events: the PC tells every device the moment something changes, instead of four
  /// devices asking every few seconds whether anything did.
  Future<void> _events(HttpRequest req) async {
    final res = req.response;
    res.statusCode = HttpStatus.ok;
    res.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set(HttpHeaders.connectionHeader, 'keep-alive')
      // Nginx and friends buffer by default, which turns an event stream into silence.
      ..set('X-Accel-Buffering', 'no');
    res.bufferOutput = false;

    void send(Map<String, dynamic> data) {
      try {
        res.write('data: ${jsonEncode(data)}\n\n');
      } catch (_) {/* client gone; the done-handler below cleans up */}
    }

    send({'rev': state.rev, 'progressRev': state.progressRev, 'progress': state.progress.toJson()});

    final sub = state.changes.listen(send);
    // A silent connection is indistinguishable from a dead one, and home routers drop idle TCP.
    final beat = Timer.periodic(const Duration(seconds: 20), (_) {
      try {
        res.write(': ping\n\n');
      } catch (_) {}
    });

    // Held open until the client hangs up.
    await res.done.catchError((Object _) {});
    await sub.cancel();
    beat.cancel();
  }

  /// De zones als stroom (zie `zones.dart`): meteen de hele lijst, daarna bij elke wijziging opnieuw.
  ///
  /// Drie soorten berichten:
  /// - `zones`: de lijst (`{nu, zones}`), bij het openen en bij elke wijziging;
  /// - `stand`: de laatste melding van wie dan ook en het laatste "Speel op …" (`{progress, verzoek}`),
  ///   zoals `/api/state` die geeft — daar draait "Hier verder luisteren" op, en nu zonder vier seconden
  ///   wachten;
  /// - `: ping` om de vijftien seconden, zodat een thuisrouter de stille verbinding niet dichtgooit en
  ///   het toestel ziet dat de lijn er nog is.
  ///
  /// Wie hier een stroom open heeft, is bereikbaar. Welk toestel het is: het id dat het toestel zelf
  /// opgeeft (`?toestel=`, zie [zoneToestelVoor]), en alleen zonder dat het id uit de sleutel.
  Future<void> _zoneEvents(HttpRequest req) async {
    final res = req.response;
    final q = req.uri.queryParameters;
    final kop = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final sleutel = kop.startsWith('Bearer ') ? kop.substring(7).trim() : '';
    final grant = grants.grantFor(sleutel);
    final echt = grant != null && !grant.legacy;
    final toestel = zoneToestelVoor(gevraagd: q['toestel'], uitSleutel: echt ? grant.deviceId : null);
    final naam = (q['naam'] ?? '').isNotEmpty ? q['naam']! : (grant?.deviceName ?? toestel);
    final soort = zoneSoortVoor(
      platform: (q['platform'] ?? '').isNotEmpty ? q['platform']! : (grant?.platform ?? ''),
      naam: naam,
      tv: q['tv'] == '1',
    );

    res.statusCode = HttpStatus.ok;
    res.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set(HttpHeaders.connectionHeader, 'keep-alive')
      ..set('X-Accel-Buffering', 'no');
    res.bufferOutput = false;

    var dicht = false;
    void send(String event, Map<String, dynamic> data) {
      if (dicht) return;
      try {
        final regel = 'event: $event\ndata: ${jsonEncode(data)}\n\n';
        res.write(regel);
        // De wachtrij zit in elke "stand": op een toestel dat onderweg meeluistert telt dat (dataverbruik).
        _telVerzonden(res, Verkeerssoort.zones, regel.length);
      } catch (_) {
        dicht = true;
      }
    }

    // Een toestel dat `rijApart` meegaf, krijgt de rij alleen als die veranderde sinds de vorige stand op deze lijn
    // ([standVoor]; dataverbruik 27-10-2026: 48 KB elke vijf seconden).
    final rijApart = req.uri.queryParameters['rijApart'] == '1';
    String? rijOpLijn;
    Map<String, dynamic> stand() {
      final p = standVoor(state.progress, heeftAl: rijApart ? rijOpLijn : null);
      rijOpLijn = p['rijMerk'] as String?;
      return {
        'progress': p,
        if (state.verzoek != null) 'verzoek': state.verzoek,
      };
    }

    if (toestel.isNotEmpty) {
      zones.stroomOpen(toestel, naam: naam, soort: soort);
      _zoneLijnen.putIfAbsent(toestel, () => []).add(send);
      // Waar een tv woont, voor de reserve als hij later niet meer antwoordt (adb_wekker.dart).
      final adres = req.connectionInfo?.remoteAddress;
      if (soort == ZoneSoort.tv && adres != null && !adres.isLoopback) _onthoudAdres(toestel, adres.address);
      // Een volger die (opnieuw) verbindt: meteen weten waar de groep is.
      final leider = zones.leiderVan(toestel);
      if (leider != null) scheduleMicrotask(() => _stuurAnkers(leider, enkel: toestel));
    }
    send('zones', zones.snapshot());
    send('stand', stand());
    // Wat er verwijderd is terwijl dit toestel weg was (een gsm in je zak): ook zijn eigen kopie moet weg. Niet wat je
    // intussen zelf opnieuw haalde, en niet zolang de pc zijn bibliotheek nog leest.
    if (toestel.isNotEmpty && toestel != zones.pcId && library.tracks.isNotEmpty) {
      final weg = [for (final id in nummerNietMeer.ids) if (catalog.trackNu(id) == null) id];
      if (weg.isNotEmpty) send('cmd', {'cmd': 'vergeet', 'ids': weg, 'id': 'vergeet-${weg.length}-${weg.last}'});
    }

    final subZones = zones.veranderd.listen((_) => send('zones', zones.snapshot()));
    final subStand = state.changes.listen((e) {
      if (e.containsKey('progress')) send('stand', stand());
    });
    final beat = Timer.periodic(const Duration(seconds: 15), (_) {
      if (dicht) return;
      try {
        res.write(': ping\n\n');
      } catch (_) {
        dicht = true;
      }
    });

    await res.done.catchError((Object _) {});
    dicht = true;
    beat.cancel();
    await subZones.cancel();
    await subStand.cancel();
    if (toestel.isNotEmpty) {
      final l = _zoneLijnen[toestel];
      l?.remove(send);
      if (l != null && l.isEmpty) _zoneLijnen.remove(toestel);
      zones.stroomDicht(toestel);
    }
  }

  /// De volledige melding van één zone, mét de wachtrij: wat "Hier verder luisteren" vanaf die zone
  /// nodig heeft. 404 als die zone niets meldde.
  Future<void> _zoneStand(HttpRequest req) async {
    // Met `venster`: alleen een stuk van de wachtrij rond het spelende nummer (het wachtrijpaneel).
    if (req.uri.queryParameters['venster'] == '1') {
      // `na`: hoeveel ná het spelende nummer. Wie naar het einde scrolt, vraagt er meer (Saber, 25-10-2026: "shuffle
      // heel men bibliotheek, hierna 400 ????" — de wachtrij had er 1769, het venster liet er 400 zien).
      final na = int.tryParse(req.uri.queryParameters['na'] ?? '')?.clamp(1, kZoneRijHoogstens) ?? kZoneRijNa;
      final v = zones.rijVenster(req.uri.queryParameters['zone'] ?? '', na: na);
      if (v == null) {
        req.response.statusCode = HttpStatus.notFound;
        return req.response.close();
      }
      return _json(req.response, v);
    }
    final p = zones.standVan(req.uri.queryParameters['zone'] ?? '');
    if (p == null) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    return _json(req.response, p.toJson());
  }

  /// Waarom een nummer niet open te krijgen is — gevraagd door een toestel dat het NIET zelf kan
  /// zien.
  ///
  /// **Waarom dit bestaat.** [waaromNietTeOpenen] kijkt naar de bytes van een bestand, en dat kan
  /// alleen de machine waar dat bestand op staat. Een telefoon die van de pc streamt heeft geen pad
  /// maar een adres; daar viel niets te kijken, en dus bleef mpv's eigen zin staan. Op 14-09-2026
  /// stond er om 19:15 en nog eens om 20:08 in `speler.log` van de telefoon "Error decoding audio"
  /// bij Sommeil — een bestand waarvan hier op schijf te zien is dat er 0,13 % van het geluid in
  /// staat. De pc wist het, en werd niet gevraagd.
  ///
  /// Geeft 204 als er niets bijzonders te melden valt, en dat is verreweg het meest voorkomende
  /// antwoord: de meeste mislukte openingen liggen aan de verbinding en niet aan het bestand. Dan
  /// is mpv's eigen woord nog altijd beter dan een verzonnen verklaring.
  Future<void> _waarom(HttpRequest req) async {
    final res = req.response;
    // Zelfde vorm als `/stream/<id>`: de extensie mag erbij staan en hoort er niet bij het zoeken.
    final rauw = Uri.decodeComponent(req.uri.pathSegments.last);
    final punt = rauw.lastIndexOf('.');
    final id = punt > 0 ? rauw.substring(0, punt) : rauw;

    final track = catalog.track(id);
    if (track == null) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    RandomAccessFile? raf;
    try {
      final f = File(track.path);
      if (!f.existsSync()) return await _json(res, {'reden': 'het bestand staat er niet meer'});
      final grootte = f.lengthSync();
      var kop = const <int>[];
      // Vierenzestig, net als in `player.dart`: de STREAMINFO van een FLAC loopt tot byte 42.
      if (grootte > 0) {
        raf = f.openSync();
        kop = raf.readSync(64);
        // Meteen dicht, vóór het antwoord: met `return await` hieronder liep het `finally` pas als
        // het antwoord helemaal weg was, en dan hield de pc het bestand nog open terwijl de
        // aanvrager al verder ging (op Windows: niet te verplaatsen of te wissen).
        raf.closeSync();
        raf = null;
      }
      final reden = waaromNietTeOpenen(naam: track.path, bytes: grootte, kop: kop);
      if (reden == null) {
        res.statusCode = HttpStatus.noContent;
        return await res.close();
      }
      return await _json(res, {'reden': reden});
    } catch (_) {
      // Niet kunnen kijken is geen uitspraak.
      res.statusCode = HttpStatus.noContent;
      return res.close();
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  /// Een nummer dat op deze pc nog binnenkomt, voor het toestel dat erom vroeg ([Radiohaler.groeiVoor]).
  ///
  /// De groeistroom zelf luistert alleen op 127.0.0.1 (groeistroom.dart); dit geeft hem door, met de
  /// Range en `?vanaf=` van het verzoek en precies zijn antwoorden — ook de breuk als een uploader
  /// afhaakt en het lege einde daarna. Daaraan ziet de speler op het toestel dat hij op dezelfde plek
  /// verder moet (zie `Radiohaler`/`PcRadiobron`). Zelf pompen en niet `pipe`: breekt de bovenkant, dan
  /// moet deze kant ook breken, en minder bytes dan beloofd sluiten breekt de verbinding.
  /// Een twijfelkopie beluisteren vanaf een toestel (twijfel.dart). Op id, nooit op een pad uit het verzoek.
  Future<void> _kandidaat(HttpRequest req) async {
    final res = req.response;
    if (req.method != 'GET' && req.method != 'HEAD') {
      res.statusCode = HttpStatus.methodNotAllowed;
      return res.close();
    }
    final naam = req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.last;
    final id = naam.contains('.') ? naam.substring(0, naam.indexOf('.')) : naam;
    final g = downloads?.twijfel?.metId(id);
    if (g == null || !File(g.kandidaat).existsSync()) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    return serveFile(req, File(g.kandidaat), contentType: mimeForExt(g.ext));
  }

  /// Een klaargezette kopie als nummer ([kKandidaatId]): het bestand, met de titel van het nummer waar hij voor
  /// klaarstaat en zijn eigen frequentie en diepte (een Sonos neemt tot 48 kHz: dan zet de stroom om).
  Track? _kandidaatAlsNummer(String id) {
    if (!id.startsWith(kKandidaatId)) return null;
    final g = downloads?.twijfel?.metId(id.substring(kKandidaatId.length));
    if (g == null) return null;
    final f = File(g.kandidaat);
    if (!f.existsSync()) return null;
    final eigen = library.trackByPath(g.pad);
    final kop = g.ext == 'flac' ? readFlacTags(f) : null;
    return Track(
      path: g.kandidaat,
      title: eigen?.title ?? 'Klaargezette kopie',
      artist: eigen?.artist ?? '',
      album: eigen?.album ?? '',
      duration: kop?.duration ?? eigen?.duration,
      isFlac: g.ext == 'flac',
      sampleRate: kop?.sampleRate ?? 0,
      bitsPerSample: kop?.bitsPerSample ?? 0,
    );
  }

  /// Vervangen of Weggooien uit het twijfelmenu van een toestel: {trackId, actie: vervang | weg}. Antwoord: {zin}.
  Future<void> _twijfel(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final id = body['trackId'];
    final t = id is String ? catalog.track(id) : null;
    if (t == null) return _json(req.response, {'error': 'Dit nummer kent de pc niet.'}, status: HttpStatus.notFound);
    final zin = switch (body['actie']) {
      // Wie vraagt, luisterde vaak net zelf (A/B): wat dát toestel leest of speelt, houdt het houden niet tegen.
      'vervang' => await manager.vervangDoorTwijfel(t.path,
          behalveLezer: req.connectionInfo?.remoteAddress.address, behalveZone: body['toestel'] as String?),
      // Bewaren als versie (versies.dart): het nummer blijft, de kopie komt erbij — of meteen als standaard.
      'bewaar' => await manager.vervangDoorTwijfel(t.path, alsVersie: true),
      'bewaarStandaard' => await manager.vervangDoorTwijfel(t.path,
          alsVersie: true,
          standaard: true,
          behalveLezer: req.connectionInfo?.remoteAddress.address,
          behalveZone: body['toestel'] as String?),
      'weg' => await manager.gooiTwijfelWeg(t.path),
      _ => null,
    };
    if (zin == null) return _json(req.response, {'error': 'Onbekende keuze.'}, status: HttpStatus.badRequest);
    return _json(req.response, {'zin': zin});
  }

  /// "Genoeg" (twijfel.dart; Saber, 28-11-2026): GET geeft voor welke platen en artiesten Kiezen niets meer vraagt;
  /// POST {artiest, album?, aan} zet het aan of uit. Antwoord: {genoeg, weg} (weg: hoeveel twijfelgevallen weggingen).
  Future<void> _genoeg(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    if (req.method == 'GET') return _json(req.response, (manager.twijfel?.genoeg ?? const GenoegStand()).toJson());
    final body = await _jsonBody(req);
    if (body == null) return;
    final artiest = '${body['artiest'] ?? ''}'.trim();
    if (artiest.isEmpty) return _json(req.response, {'error': 'Geen artiest.'}, status: HttpStatus.badRequest);
    final album = '${body['album'] ?? ''}'.trim();
    final uit = await manager.zetGenoeg(artiest: artiest, album: album.isEmpty ? null : album, aan: body['aan'] == true);
    return _json(req.response, {'genoeg': uit.stand.toJson(), 'weg': uit.weg});
  }

  /// Wat er te kiezen valt tussen je eigen hoes en een grotere, en wat je koos ([HoesScherper.antwoord]).
  Future<void> _hoezenKeuze(HttpRequest req) async {
    final vraag = HoesKeuzes.nu.vraag;
    if (vraag == null) return _unavailable(req, 'Deze pc zoekt geen grotere hoezen.');
    final body = await _jsonBody(req);
    if (body == null) return;
    return _json(req.response, await vraag(body));
  }

  /// "Download in studio-kwaliteit / cd-kwaliteit / vinyl" vanaf een toestel: {trackIds, soort, album?}. De pc zoekt
  /// ([DownloadManager.vraagSoort]) en zet klaar; niets wordt vervangen voor je kiest. Antwoord: {zin}.
  Future<void> _soortVraag(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final soort = kopiesoortUit(body['soort']);
    if (soort == null) return _json(req.response, {'error': 'Onbekende soort.'}, status: HttpStatus.badRequest);
    final nummers = <Track>[
      for (final id in (body['trackIds'] as List? ?? const []))
        if (id is String)
          if (catalog.track(id) case final t?) t,
    ];
    if (nummers.isEmpty) return _json(req.response, {'zin': 'Deze nummers kent de pc niet.'});
    final teVeel = _quotum(req, kQuotumDownloads);
    if (teVeel != null) return _teVeel(req, teVeel);
    final album = body['album'] is String ? body['album'] as String : null;
    final zin = await manager.vraagSoort(nummers, soort, album: album, gezag: library.tagsVoorVervanger);
    return _json(req.response, {'zin': zin});
  }

  /// Een versie kiezen of weggooien vanaf een toestel (versies.dart): {trackId (het nummer), actie: kies | weg, versieId,
  /// bereik: nummer | plaat | geen}. Kiezen met het id van het nummer zelf zet het nummer terug. Antwoord: {zin}.
  Future<void> _versie(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final anker = catalog.track('${body['trackId'] ?? ''}');
    final v = catalog.track('${body['versieId'] ?? ''}');
    if (anker == null || v == null) {
      return _json(req.response, {'error': 'Dit nummer of deze versie kent de pc niet.'}, status: HttpStatus.notFound);
    }
    final zin = switch (body['actie']) {
      'kies' => kiesVersie(library, anker, v.path, switch (body['bereik']) {
          'plaat' => VersieBereik.plaat,
          'nummer' => VersieBereik.nummer,
          _ => null,
        }),
      'weg' => await gooiVersieWeg(library, anker, v.path, zelf: true),
      'keur' => await keurVersie(anker.path, v.path, opruimen: downloads?.naVinylNee),
      _ => null,
    };
    if (zin == null) return _json(req.response, {'error': 'Onbekende keuze.'}, status: HttpStatus.badRequest);
    return _json(req.response, {'zin': zin});
  }

  /// "Stop met zoeken naar …" vanaf een toestel: {trackId}. Een kopie die al klaarstaat, blijft. Antwoord: {zin}.
  /// De berichten van uploaders voor een toestel (uploaderberichten.dart). Noemt het toestel de versie die het al
  /// heeft, dan alleen de versie terug: dit wordt om de vijftien seconden gevraagd.
  Future<void> _berichten(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final v = body['versie'];
    return _json(req.response, uploaderberichten.voorToestel(v is int ? v : null));
  }

  /// Wat je op een toestel las of weggooide ({gelezen: {uploader: ms}, weg: {uploader: ms}}): de pc neemt het over en
  /// geeft het met de volgende lading door aan je andere toestellen. Antwoord: {versie}.
  Future<void> _berichtenStaat(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    uploaderberichten.neemStaatOver(gelezen: body['gelezen'], weg: body['weg']);
    return _json(req.response, {'versie': uploaderberichten.versie});
  }

  /// Jouw antwoord aan een uploader, getypt op een toestel: de pc verstuurt het en zet het in het gesprek.
  Future<void> _berichtSturen(HttpRequest req) async {
    final service = soulseek;
    if (service == null || !service.available) return _unavailable(req, 'Op deze pc is Soulseek niet ingesteld.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final aan = body['aan'], tekst = body['tekst'];
    if (aan is! String || tekst is! String || antwoordVoorUploader(tekst) == null || aan.trim().isEmpty) {
      return _json(req.response, {'error': 'Aan wie, en wat?'}, status: HttpStatus.badRequest);
    }
    try {
      final b = await verstuurAntwoord(service.stuurBericht, aan, tekst);
      if (b == null) return await _unavailable(req, 'Soulseek nam het bericht niet aan — de pc is nu niet ingelogd.');
      return await _json(req.response, {'bericht': b.toJson(), 'versie': uploaderberichten.versie});
    } catch (e) {
      return _unavailable(req, 'Versturen lukte niet: $e');
    }
  }

  Future<void> _soortStop(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final id = body['trackId'];
    final t = id is String ? catalog.track(id) : null;
    if (t == null) return _json(req.response, {'error': 'Dit nummer kent de pc niet.'}, status: HttpStatus.notFound);
    return _json(req.response, {'zin': await manager.trekSoortvraagIn(t.path)});
  }

  Future<void> _groei(HttpRequest req) async {
    final res = req.response;
    final naam = req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.last;
    final g = radiohaler.groeiVoor(naam.endsWith('.flac') ? naam.substring(0, naam.length - 5) : naam);
    if (g == null || (req.method != 'GET' && req.method != 'HEAD')) {
      res.statusCode = g == null ? HttpStatus.notFound : HttpStatus.methodNotAllowed;
      return res.close();
    }
    g.opToestel();
    final client = HttpClient();
    try {
      // De sleutel (`?token=`, op de gewone poort) blijft hier: alleen `?vanaf=` hoort bij de groeistroom.
      final vanaf = req.uri.queryParameters['vanaf'];
      final boven = await client.openUrl(
          req.method, Uri.parse(g.adres).replace(queryParameters: vanaf == null ? null : {'vanaf': vanaf}));
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null) boven.headers.set(HttpHeaders.rangeHeader, range);
      final r = await boven.close();
      res.statusCode = r.statusCode;
      for (final k in const [
        HttpHeaders.contentTypeHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
      ]) {
        final v = r.headers.value(k);
        if (v != null) res.headers.set(k, v);
      }
      if (r.contentLength >= 0) res.contentLength = r.contentLength;
      // Zonder dit houdt de server tot 8 KB vast tot er meer komt — en bij een uploader die hapert, komt er
      // even niets: gemeten in de toets, 192 van 200 KB kwam door.
      res.bufferOutput = false;
      await for (final stuk in r) {
        res.add(stuk);
        await res.flush();
      }
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _stream(HttpRequest req) async {
    // `/stream/<id>` and `/stream/<id>.flac` are the same track. The extension is there for the
    // Apple clients: AVFoundation types an asset by its path, and refuses one it can't place.
    final raw = Uri.decodeComponent(req.uri.pathSegments.last);
    final dot = raw.lastIndexOf('.');
    final id = dot > 0 ? raw.substring(0, dot) : raw;

    final track = catalog.track(id);
    if (track == null) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    final file = File(track.path);
    if (!await file.exists()) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    // Zolang dit loopt (en [kNaLezen] erna) laten de vegers en de TIDAL-ronde dit bestand met rust — zie
    // [inGebruikBijToestel].
    // Per lezer (het adres van het toestel): wie zelf om Deze houden vraagt, telt niet mee — zie [_twijfel].
    final wie = req.connectionInfo?.remoteAddress.address ?? '';
    lezers.begin(track.path, wie: wie);
    try {
      await _streamBestand(req, track, file);
    } finally {
      lezers.einde(track.path, wie: wie);
    }
  }

  /// Wat toestellen en speakers nu van deze pc lezen ([_stream]).
  final Lezers lezers = Lezers();

  /// Staat [pad] nu in gebruik bij een toestel of speaker: leest iemand het ([lezers], tot [kNaLezen] erna), of is het
  /// het huidige nummer van een zone? Dan mag het niet herschreven of vervangen worden — een speler die het half
  /// gelezen heeft, raakt de draad kwijt (zie lan/lezers.dart: de Mac en "Mademoiselle chante le blues", 24-10-2026).
  ///
  /// [behalveLezer] (een adres) en [behalveZone] (het id van een toestel): wat dát toestel leest of speelt, telt niet —
  /// het toestel dat zelf om Deze houden vraagt ([_twijfel]).
  bool inGebruikBijToestel(String pad, {String? behalveLezer, String? behalveZone}) =>
      lezers.leest(pad, behalve: behalveLezer) || Lezers.eenVan(pad, _zonePaden(behalve: behalveZone));

  /// Alle paden die [inGebruikBijToestel] noemt, in één keer: voor wie er duizenden naloopt (de TIDAL-ronde).
  List<String> padenInGebruikBijToestel() => [...lezers.inGebruik, ..._zonePaden()];

  /// Zonder de pc zelf: wat hij speelt, weet hij uit zijn eigen speler, en die laat het bestand los voor Deze houden
  /// ([PlayerStore.laatBestandLos]). Met de pc erbij bleef het nummer "in gebruik" nadat de speler het had losgelaten,
  /// en gaf houden het na vijf seconden op met "Het nummer speelt nu" (Saber, 25-10-2026, Rockin': "ik wil hier de
  /// studio houden maar lukt niet ???").
  List<String> _zonePaden({String? behalve}) => [
        for (final z in zones.lijst())
          if (z.id != 'dev:${zones.pcId}' && (behalve == null || z.id != 'dev:$behalve') && z.trackId.isNotEmpty)
            if (catalog.track(z.trackId) case final t?) t.path,
      ];

  Future<void> _streamBestand(HttpRequest req, Track track, File file) async {
    // `?maxRate=` is how a speaker with a ceiling gets a version it can actually play — Sonos
    // stops at 48 kHz and skips anything above rather than downsampling it. Only the cast path
    // ever asks for this; every other client gets the file untouched.
    final maxRate = int.tryParse(req.uri.queryParameters['maxRate'] ?? '');
    // `?maxBits=` is de tweede as, en die ontbrak. Een KEF LS50 Wireless II neemt 384 kHz zonder
    // morren maar houdt op bij 24 bit; een bestand van 32 bit bleef daar stil, precies zoals een
    // hi-res plaat op een Sonos stil blijft. Zelfde soort mislukking, andere grens.
    final maxBits = int.tryParse(req.uri.queryParameters['maxBits'] ?? '');
    // Dezelfde regel als aan de andere kant, en letterlijk dezelfde functie: wat niet overschreden
    // wordt blijft staan, en een onbekende diepte is geen te grote diepte. Hier stond een tweede
    // kopie van dat rekensommetje; twee kopieën van een regel lopen uiteen zodra er één bijgesteld
    // wordt, en deze is degene die nagemeten is (`test/castgrenzen_test.dart`).
    final vanSpeaker = req.uri.queryParameters['cast'] == '1';
    // Een toestel (geen speaker) dat om een plafond vraagt. Dat doet het ook als de catalogus de maat
    // NIET weet — zie `metStand` — en dan meet de pc het bestand hier zelf na in plaats van op een
    // nul te beslissen. Een speaker blijft precies zoals hij was.
    final toestelVraagt = !vanSpeaker && (maxRate != null || maxBits != null);
    // Een adres op `.flac` voor een bestand dat niet elke speler leest (AIFF, WAV, WavPack, APE …): dan FLAC sturen,
    // verliesvrij en op dezelfde maat. De catalogus en de speakers vragen het zo ([alsFlacVersturen]); Saber, 27-11-2026:
    // "Sign Of The Times" (AIFF 24/44,1) ging als origineel naar de Sonos Move en de Shield, en beide sprongen door.
    final alsFlac = Uri.decodeComponent(req.uri.pathSegments.last).toLowerCase().endsWith('.flac') &&
        alsFlacVersturen(track.ext);
    var rate = track.sampleRate;
    var bits = track.bitsPerSample;
    // Zie hieronder bij Speaker & Room DSP.
    if ((toestelVraagt || alsFlac) && (rate <= 0 || bits <= 0)) {
      final maat = await transcoder.meet(file);
      if (rate <= 0) rate = maat?.rate ?? 0;
      if (bits <= 0) bits = maat?.bits ?? 0;
    }
    var grens = castGrenzen(
      sampleRate: rate,
      bits: bits,
      maxSampleRate: maxRate ?? 0,
      maxBitDepth: maxBits ?? 0,
      // Ook na het nameten onbekend: dan het plafond. Een te grote stroom over 5G merk je pas als
      // je bundel op is; een onnodige omzetting kost een halve seconde.
      onbekendIsTeVeel: toestelVraagt,
    );
    // Wie om een plafond vraagt kreeg van `metStand` een adres op `.flac`. Dan moet er ook FLAC
    // uitkomen, ook als de maat al binnen het plafond zit: een AIFF achter een `.flac`-adres weigert
    // AVFoundation, en ongecomprimeerd is het over 5G bovendien bijna het dubbele.
    if (toestelVraagt && !grens.omzetten && track.ext.toLowerCase() != 'flac') {
      grens = (omzetten: true, rate: grens.rate, bits: grens.bits);
    }
    // Op dezelfde maat, maar hoogstens 24 bit: zo diep gaat FLAC bij ffmpeg, en een WavPack van 32 bit (zwevend) verliest
    // daar niets hoorbaars bij. Zonder gemeten frequentie niet: dan het origineel, zoals altijd.
    if (alsFlac && !grens.omzetten && grens.rate > 0) {
      grens = (omzetten: true, rate: grens.rate, bits: grens.bits > 24 ? 24 : grens.bits);
    }
    // Speaker & Room DSP (Saber, 07-12-2026): een profielcode van een toestel, of van de pc zelf voor een speaker of zijn
    // eigen uitgang. De pc bouwt de keten zelf uit de getallen ([profielUitCode], [lavfiKeten]); er komt nooit
    // filtertekst van buiten bij ffmpeg. De mpv van media_kit kan dit niet zelf: die mist de filters (gemeten).
    final eqProfiel = profielUitCode(req.uri.queryParameters['eq']);
    final eqKeten = eqProfiel == null ? null : lavfiKeten(eqProfiel);
    // Gelijk volume voor een speaker die zelf niets kan bijstellen (Saber, 28-12-2026: "ook KEF en Sonos"): ook alleen
    // een getal ([gelijkUitVraag]). Altijd in 24 bit, ook uit een bron van 16: teruggezet is het bit voor bit het
    // origineel.
    final gelijk = gelijkUitVraag(req.uri.queryParameters['gv']);
    if ((eqKeten != null || gelijk != null) && transcoder.available) {
      if (rate <= 0 || bits <= 0) {
        final maat = await transcoder.meet(file);
        if (rate <= 0) rate = maat?.rate ?? 0;
        if (bits <= 0) bits = maat?.bits ?? 0;
      }
      final r = grens.omzetten ? grens.rate : rate;
      final b = grens.omzetten ? grens.bits : bits;
      if (r > 0) {
        // Zelfde frequentie (of het plafond dat gevraagd werd). 16 bit blijft 16 bit, met dither NA de EQ; al het andere
        // 24 bit, zo diep als FLAC gaat — de afrondingsruis ligt dan rond −144 dB.
        final keten = [eqKeten ?? 'aformat=sample_fmts=dbl', if (gelijk != null) gelijkKeten(gelijk)].join(',');
        final smal = maxBits != null && maxBits <= 16;
        return _streamResampled(req, file, r, (gelijk == null || smal) && b > 0 && b <= 16 ? 16 : 24,
            // Snel voor een speaker en voor de pc zelf (de lus); klein voor een toestel, dat over wifi of je bundel gaat.
            recept: (vanSpeaker || (req.connectionInfo?.remoteAddress.isLoopback ?? false) ? receptCast : receptStroom)
                .metEq(keten),
            track: track);
      }
    }
    if (grens.omzetten) {
      // Een gekoppeld toestel vraagt om KLEIN (het gaat over iemands databundel), een speaker om
      // SNEL (de kopie wordt na het spelen weggegooid). Zie [Omzetrecept].
      return _streamResampled(req, file, grens.rate, grens.bits <= 0 ? 24 : grens.bits,
          recept: vanSpeaker ? receptCast : receptStroom, track: track);
    }
    _stroomRegel(req, track,
        'origineel${maxRate == null ? '' : ' (vraag $maxRate/${maxBits ?? '-'}, valt eronder)'}  ${_mb(track.sizeBytes)}');
    return serveFile(req, file,
        contentType: mimeForExt(track.ext), verstuurd: (n) => _telStroom(req, track, n, 'origineel', track.sizeBytes));
  }

  void _telStroom(HttpRequest req, Track? track, int bytes, String hoe, int totaal) => _telVerzonden(
      req.response, Verkeerssoort.muziek, bytes,
      wat: track == null ? null : '${track.artist} – ${track.title}',
      totaal: totaal,
      vraag: [
        if (req.headers.value(HttpHeaders.rangeHeader) case final r?) r,
        hoe,
      ].join(', '));

  /// De kopie achter [url] (een stroomadres dat een speaker straks opent) alvast maken, zodat hij er niet op wacht. Een
  /// KEF kent geen "volgende klaarzetten" (kef.dart): die vraagt pas aan het eind, en stond dan 0,3 tot 1 s stil.
  ///
  /// Via de eigen deur, met HEAD: precies dezelfde beslissing en dezelfde kopie als straks, zonder iets te versturen.
  Future<void> maakKlaar(String url) async {
    final client = HttpClient();
    try {
      final hier = Uri.parse(url).replace(scheme: 'http', host: '127.0.0.1', port: boundPort);
      final res = await (await client.openUrl('HEAD', hier)).close().timeout(const Duration(seconds: 60));
      await res.drain<void>();
    } catch (_) {
      // Dan maakt hij hem als de speaker erom vraagt, zoals altijd.
    } finally {
      client.close(force: true);
    }
  }

  /// De omgezette versie serveren — als BESTAND, nooit als pijp.
  ///
  /// Nagemeten tegen de Sonos Amp: een omzetting die al coderend doorgestuurd wordt gaat zonder
  /// Content-Length de deur uit, en de FLAC erin heeft een onbekend aantal monsters. De speaker
  /// neemt de URL aan, zegt PLAYING, laat zijn lengte oplopen en komt nooit van 0:00:00 — hij leest
  /// het als een eindeloze radiostroom. Een bestand heeft een lengte, een echte kop en Range, en
  /// speelt gewoon. Daarom loopt dit via [serveFile]: het spoelen komt er gratis bij.
  ///
  /// **De pijp die hier als terugval onder hing is weg.** Hij was de oude weg, hij kon niet spoelen
  /// en hij kon niet zeggen hoe lang iets was — en zolang hij bleef staan was "eerst omzetten, dan
  /// sturen" een keuze in plaats van een eigenschap. Lukt het omzetten niet, dan gaat het origineel
  /// de deur uit: dat is bij een gekoppeld toestel gewoon de oude situatie, en bij een speaker met
  /// een plafond een nummer dat overgeslagen wordt — precies wat er zonder ffmpeg ook al gebeurde.
  Future<void> _streamResampled(HttpRequest req, File file, int maxRate, int maxBits,
      {Omzetrecept recept = receptCast, Track? track}) async {
    final map = recept.basis == receptCast.naam ? 'cast_cache' : 'stream_cache';
    final cache = Directory('$appDir${Platform.pathSeparator}$map');
    // Van buiten telt alleen NIEUW werk, en een geraakt plafond weigert niets: dan het origineel. Dat
    // is groter, maar het speelt — omzetten voor 5G mag nooit de reden zijn dat een nummer stilvalt.
    if (_ingangVan[req] == Ingang.tlsBuiten &&
        !transcoder.alOmgezet(file, maxSampleRate: maxRate, maxBits: maxBits, recept: recept, cacheDir: cache) &&
        _quotum(req, kQuotumOmzetten) != null) {
      if (track != null) _stroomRegel(req, track, 'quotum omzetten geraakt — origineel  ${_mb(track.sizeBytes)}');
      return serveFile(req, file,
          contentType: mimeForExt(track?.ext ?? 'flac'),
          verstuurd: (n) => _telStroom(req, track, n, 'origineel (quotum)', track?.sizeBytes ?? 0));
    }
    final klok = Stopwatch()..start();
    final klaar = await transcoder.resampleToFile(file,
        maxSampleRate: maxRate,
        maxBits: maxBits,
        recept: recept,
        cacheDir: cache);
    if (track != null) {
      final ms = klok.elapsedMilliseconds;
      _stroomRegel(
          req,
          track,
          klaar == null
              ? 'omzetten naar $maxBits/$maxRate MISLUKT na $ms ms — origineel  ${_mb(track.sizeBytes)}'
              : '${ms < 40 ? 'uit de cache' : 'omgezet'} naar $maxBits/$maxRate in $ms ms'
                  '${transcoder.soxr ? ' (soxr)' : ''}  ${_mb(klaar.lengthSync())}'
                  '${recept.basis == receptCast.naam ? '  [speaker]' : ''}');
    }
    // Het merkteken van een omzetting is bron plus recept: de naam in de cache (`_sleutel`).
    final naam = klaar?.uri.pathSegments.last ?? '';
    final grootte = (klaar ?? file).lengthSync();
    return serveFile(req, klaar ?? file,
        contentType: 'audio/flac',
        merk: naam.endsWith('.flac') ? naam.substring(0, naam.length - 5) : null,
        verstuurd: (n) => _telStroom(req, track, n, klaar == null ? 'origineel' : 'omgezet $maxBits/$maxRate', grootte));
  }


  // ── Searching and downloading, on behalf of another device ─────────────────
  //
  // The Mac and the iPad have no TorBox key, no Soulseek login and, on an iPad, nowhere to put a
  // music library anyway. So they ask this PC to do it: the search runs here, the download lands
  // here, and the finished album comes back to everyone through the catalogue that already syncs.
  // That also means one set of credentials, on the machine that already had them.

  /// What the job list looks like to another device. Only the fields a progress row shows — the
  /// live peer sockets and the fallback candidates are this machine's business.
  List<Map<String, dynamic>> jobsSnapshot() => [
        for (final j in downloads?.jobs ?? const <DownloadJob>[])
          {
            'name': j.name,
            'key': j.key,
            'progress': j.progress,
            'status': j.status,
            'detail': j.detail,
            'queuePlace': j.queuePlace,
            'canCancel': j.canCancel,
            // Zonder dit staat op de telefoon "Mislukt" in het rood boven een download die de
            // gebruiker zelf net heeft gestopt. Hier is dat onderscheid er wel — 'failed' plus
            // [DownloadJob.cancelled] — en het is het verschil tussen "er ging iets mis" en "ik
            // heb hem afgezet". Gemeten op 17-08 door hem op de telefoon te stoppen.
            'cancelled': j.cancelled,
            'trackKey': j.trackKey,
          },
      ];

  Future<Map<String, dynamic>?> _jsonBody(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      await req.response.close();
      return null;
    }
    final text = await _leesLijf(req, lijfMetSleutel);
    if (text == null) return null;
    final decoded = jsonDecode(text.isEmpty ? '{}' : text);
    return decoded is Map ? decoded.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// De metingen van een toestel in `warmte.log`. Zie `warmtemeter.dart`.
  ///
  /// Begrensd: hoogstens 60 regels van 800 tekens per keer, want dit is een logboek en geen opslag.
  /// Het toestel staat ervoor, en zijn adres, zodat de iPad en de telefoon uit elkaar te houden zijn.
  Future<void> _warmte(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    String kort(Object? s, int n) {
      final t = (s is String ? s : '').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
      return t.length > n ? t.substring(0, n) : t;
    }

    final toestel = kort(body['toestel'], 80);
    final adres = req.connectionInfo?.remoteAddress.address ?? '?';
    final regels = body['regels'];
    var n = 0;
    if (regels is List) {
      for (final r in regels.take(60)) {
        _warmteLog?.line('[${toestel.isEmpty ? '?' : toestel} $adres] ${kort(r, 800)}');
        n++;
      }
    }
    return _json(req.response, {'ok': true, 'regels': n});
  }

  /// Het dataverbruik (Saber, 27-10-2026: "data verbruik buitenshuis … ik wil een volledige analyse"): wat de pc naar
  /// elk adres stuurde ([Verzendteller]), en de regels die de toestellen zelf tellen (`/api/diag/verbruik`).
  WarmLog? _verbruikLog;
  Verzendteller? _verzonden;

  /// Het pad van de aanvraag achter een antwoord, zodat [_json] weet wat hij telt.
  final Expando<String> _padVan = Expando('pad');

  /// Van welk adres de aanvraag achter dit antwoord kwam ([_telVerzonden]).
  final Expando<String> _adresVan = Expando('adres');

  /// Vroeg de aanvraag achter dit antwoord om gzip? Dan pakt [_json] een groot antwoord in.
  final Expando<bool> _magInpakken = Expando('gzip');

  /// Vanaf deze grootte gaat een JSON-antwoord ingepakt, als de vrager dat aankan. De gedeelde staat was 179 KB (waarvan
  /// 130 KB aan speeltellingen) en ging bij elke gespeelde track opnieuw naar elk toestel; JSON drukt ongeveer
  /// vijfvoudig samen. Daaronder is de moeite niet de rekentijd waard.
  static const int _inpakkenVanaf = 8 * 1024;

  /// Telt [bytes] van [soort] naar wie [res] vroeg. De klok van de samenvatting start bij het eerste antwoord.
  void _telVerzonden(HttpResponse res, Verkeerssoort soort, int bytes, {String? wat, int? totaal, String? vraag}) {
    final t = _verzonden;
    if (t == null || bytes <= 0) return;
    t.start();
    t.tel(_adresVan[res] ?? res.connectionInfo?.remoteAddress.address ?? '?', soort, bytes,
        wat: wat, totaal: totaal, vraag: vraag, pad: _padVan[res]);
  }

  /// Wat een toestel zelf telde (dataverbruik.dart), in `verbruik.log` met het toestel ervoor. Begrensd zoals [_warmte].
  Future<void> _verbruik(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    String kort(Object? s, int n) {
      final t = (s is String ? s : '').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
      return t.length > n ? t.substring(0, n) : t;
    }

    final toestel = kort(body['toestel'], 80);
    final adres = req.connectionInfo?.remoteAddress.address ?? '?';
    final regels = body['regels'];
    var n = 0;
    if (regels is List) {
      for (final r in regels.take(200)) {
        _verbruikLog?.line('[${toestel.isEmpty ? '?' : toestel} $adres] ${kort(r, 600)}');
        n++;
      }
    }
    return _json(req.response, {'ok': true, 'regels': n});
  }

  /// De regels van het schudlogboek van een toestel (schudlog.dart, `SchudZender`), in schud.log met het toestel ervoor —
  /// zo staan de shuffles van de gsm, de iPad, de Mac en de Shield op één plek bij die van de pc.
  Future<void> _schud(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    String kort(Object? s, int n) {
      final t = (s is String ? s : '').replaceAll(RegExp(r'[\r\n]+'), ' ');
      return t.length > n ? t.substring(0, n) : t;
    }

    final toestel = kort(body['toestel'], 80).trim();
    final regels = body['regels'];
    var n = 0;
    if (regels is List) {
      for (final r in regels.take(kSchudPerZending)) {
        _schudLog?.line('[${toestel.isEmpty ? '?' : toestel}] ${kort(r, 4000)}');
        n++;
      }
    }
    return _json(req.response, {'ok': true, 'regels': n});
  }

  /// 503 with a sentence a person can read, not a bare status code: on the iPad this is the
  /// difference between "the pc can't do that" and a spinner that never stops.
  Future<void> _unavailable(HttpRequest req, String why) =>
      _json(req.response, {'error': why}, status: HttpStatus.serviceUnavailable);

  /// De balk "Nieuwe release" (`nieuwe_releases.dart`): wat er ligt, meteen. Is het verouderd, dan
  /// rekent de pc op de achtergrond opnieuw en krijgt het toestel de volgende keer de nieuwe lijst.
  /// Alleen als er nog niets ligt — of het toestel op Ververs drukte — wacht deze vraag erop, en dan
  /// hoogstens twintig seconden: de telefoon geeft het na dertig op.
  ///
  /// [v2]: de twee rijen (nummers, albums & EP's) via `/api/nieuw`. `/api/releases` blijft versie 1, want
  /// een oudere app leest alleen die en zou anders een lege balk tonen.
  Future<void> _releases(HttpRequest req, {bool v2 = false}) async {
    final d = NieuweReleases.pc;
    if (d == null) return _unavailable(req, 'Deze pc rekent geen nieuwe releases uit.');
    var l = d.lijst;
    if (l == null || req.uri.queryParameters['ververs'] == '1') {
      l = await d.ververs().timeout(const Duration(seconds: 20), onTimeout: () => d.lijst);
    } else if (d.verouderd) {
      unawaited(d.ververs());
    }
    final lijst = l ?? const ReleasesLijst(0, []);
    return _json(req.response, {
      ...(v2 ? lijst.toJson() : lijst.toJsonV1()),
      'bezig': d.bezig,
    });
  }

  /// "Aanbevolen voor jou" voor een toestel: wat de pc berekend en bewaard heeft, meteen. Alleen bij
  /// `ververs=1` of als er nog niets ligt wordt er gewacht (hoogstens 20 s) op een nieuwe berekening.
  Future<void> _aanbevolen(HttpRequest req) async {
    final d = AanbevolenVoorJou.pc;
    if (d == null) return _unavailable(req, 'Deze pc rekent geen aanbevelingen uit.');
    var l = d.lijst;
    if (req.uri.queryParameters['ververs'] == '1') {
      // Verversen: meteen een nieuwe trekking uit de voorraad (21-11-2026, [AanbevolenVoorJou.volgende]).
      l = await d.volgende().timeout(const Duration(seconds: 45), onTimeout: () => d.lijst);
    } else if (l == null) {
      l = await d.ververs().timeout(const Duration(seconds: 45), onTimeout: () => d.lijst);
    } else if (d.verouderd) {
      unawaited(d.ververs());
    }
    return _json(req.response, {...(l ?? const AanbevolenLijst(0, [])).toJson(), 'bezig': d.bezig});
  }

  /// Ontdek voor een toestel (`ontdek.dart`): de lijst van vandaag, of met `ververs=1` meteen een nieuwe trekking
  /// (hoogstens 45 s wachten; anders de vorige, met `bezig`).
  Future<void> _ontdek(HttpRequest req) async {
    final d = OntdekVoorJou.pc;
    if (d == null) return _unavailable(req, 'Deze pc rekent Ontdek niet uit.');
    var l = d.lijst;
    if (req.uri.queryParameters['ververs'] == '1') {
      // Meteen een nieuwe lijst uit de voorraad (26-11-2026, [OntdekVoorJou.volgende]); rekenen gebeurt op de achtergrond.
      l = await d.volgende().timeout(const Duration(seconds: 25), onTimeout: () => d.lijst);
    } else if (l == null) {
      l = await d.ververs().timeout(const Duration(seconds: 25), onTimeout: () => d.lijst);
    } else if (d.verouderd) {
      unawaited(d.ververs());
    }
    // Zonder wat er intussen weggetikt is: dat hoort ook op een ander toestel meteen weg te zijn.
    return _json(req.response, {...OntdekLijst(l?.berekendMs ?? 0, d.zichtbaar).toJson(), 'bezig': d.bezig});
  }

  /// Een nummer uit Ontdek wegtikken ("niet voor mij"), of met `terug` ongedaan maken.
  Future<void> _ontdekWeg(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final d = OntdekVoorJou.pc;
    if (d == null) return _unavailable(req, 'Deze pc rekent Ontdek niet uit.');
    final map = await _body(req);
    if (map == null) return;
    final artiest = '${map['artiest'] ?? ''}'.trim(), titel = '${map['titel'] ?? ''}'.trim();
    if (artiest.isEmpty || titel.isEmpty || artiest.length > 300 || titel.length > 300) {
      return _json(req.response, {'error': 'Artiest en titel nodig.'}, status: HttpStatus.badRequest);
    }
    await d.zetWeg(artiest, titel, via: '${map['via'] ?? ''}', terug: map['terug'] == true);
    return _json(req.response, {'ok': true});
  }

  /// Een beschrijving in het Nederlands, voor een toestel (16-10-2026). De AI-sleutel blijft op de pc;
  /// de vertaling wordt hier bewaard, dus elk toestel krijgt dezelfde en de tweede vraag kost niets.
  Future<void> _vertaal(HttpRequest req) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final map = await _body(req);
    if (map == null) return;
    final tekst = ((map['tekst'] ?? '') as String).trim();
    if (tekst.isEmpty) return _json(req.response, {'nl': ''});
    if (tekst.length > 12000) return _json(req.response, {'error': 'Te lang om te vertalen.'}, status: HttpStatus.badRequest);
    final nl = await Vertaler.instantie.naarNederlands(tekst);
    if (nl == null) return _unavailable(req, 'Vertalen lukte niet.');
    return _json(req.response, {'nl': nl});
  }

  /// Wat er in de gecachte torrents zit, voor de lijst onder een nummer op een toestel. Hoogstens
  /// veertig hashes per vraag, zoals het zoeken zelf ook de bovenste veertig bij TorBox navraagt.
  Future<void> _onlineBestanden(HttpRequest req) async {
    final service = online;
    if (service == null) return _unavailable(req, 'Deze pc kan niet online zoeken.');
    final hashes = (req.uri.queryParameters['h'] ?? '')
        .split(',')
        .map((h) => h.trim().toLowerCase())
        .where((h) => RegExp(r'^[0-9a-f]{40}$').hasMatch(h))
        .take(40)
        .toList();
    final bestanden = await service.bestandenVanGecacht(hashes);
    return _json(req.response, {'bestanden': bestanden});
  }

  Future<void> _onlineSearch(HttpRequest req) async {
    final service = online;
    if (service == null) return _unavailable(req, 'Deze pc kan niet online zoeken.');
    final q = req.uri.queryParameters['q'] ?? '';
    if (q.trim().isEmpty) return _json(req.response, {'results': []});
    try {
      final results = await service.search(q);
      // **De stand van RuTracker reist mee.** Zonder dit stond op de telefoon "RuTracker: niet
      // bevraagd", en dat kló*pte* — maar het ging over de RuTracker van de telefoon, terwijl het
      // zoeken hier op de pc gebeurt. Alles wat de pc wist over waarom er niets binnenkwam bleef op
      // de pc. Zie ook `remote_services.dart`.
      final rt = service.rutracker;
      return await _json(req.response, {
        'results': [for (final r in results) r.toJson()],
        'rutracker': {
          'fout': rt.lastError,
          'aantal': rt.laatsteAantal,
          'doorZeef': rt.laatsteDoorZeef,
          'vraag': rt.laatsteVraag,
          'ruimer': rt.laatsteRuimer,
          'geprobeerd': rt.laatstGeprobeerd,
        },
        // En hoe elke bron het deed. Zonder dit staat op de telefoon één getal en is niet te zien
        // welke tracker eraan meebetaald heeft — precies waarom "volgens mij is die bron down" hier
        // niet te bevestigen én niet te weerleggen was.
        'bronnen': {
          for (final e in service.aggregator.standen.entries)
            e.key: {'aantal': e.value.aantal, 'fout': e.value.fout},
        },
      });
    } catch (e) {
      return _unavailable(req, 'Zoeken mislukte op de pc: $e');
    }
  }

  Future<void> _onlineTracklist(HttpRequest req) async {
    final service = online;
    if (service == null) return _unavailable(req, 'Deze pc kan niet online zoeken.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final fout = downloadBronFout(body);
    if (fout != null) return _json(req.response, {'error': fout}, status: HttpStatus.badRequest);
    try {
      final (torrent, files) = await service.tracklist(SearchResult.fromJson(body));
      return await _json(req.response, {
        'torrentId': torrent.id,
        'files': [
          for (final f in files)
            {'id': f.id, 'name': f.name, 'shortName': f.shortName, 'size': f.size, 'mimeType': f.mimeType},
        ],
      });
    } catch (e) {
      return _unavailable(req, 'De tracklijst ophalen mislukte: $e');
    }
  }

  Future<void> _onlineDownload(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final teVeel = _quotum(req, kQuotumDownloads);
    if (teVeel != null) return _teVeel(req, teVeel);
    final fout = startTorrentDownload(body);
    if (fout != null) return _json(req.response, {'error': fout}, status: HttpStatus.badRequest);
    return _json(req.response, {'ok': true});
  }

  /// Zo lang wacht een toestel op `/api/soulseek/search` (90 s in `_Rpc.getBytes`), min een marge: wat daarna pas uit
  /// zou gaan, zoekt voor niemand.
  static const kToestelZoekGeduld = Duration(seconds: 80);

  Future<void> _soulseekSearch(HttpRequest req) async {
    final service = soulseek;
    if (service == null || !service.available) {
      return _unavailable(req, 'Op deze pc is Soulseek niet ingesteld.');
    }
    final q = req.uri.queryParameters['q'] ?? '';
    if (q.trim().isEmpty) return _json(req.response, {'files': []});
    // ⬇ op een toestel (`RemoteSoulseekService.zoekVroeg`): zoeken met dezelfde zeef als het toestel, en
    // antwoorden zodra er genoeg zekere kopieën zijn — zoals ⬇ op de pc zelf. Dan alleen wat door de zeef
    // kwam; het toestel zeeft het daarna nog eens.
    final vp = req.uri.queryParameters;
    final titel = vp['vroegTitel'] ?? '';
    final seconden = int.tryParse(vp['seconden'] ?? '');
    // De extra woorden van de jacht op beter ([kHiresZoekwoorden]), van een toestel. Alleen woorden, en hoogstens drie:
    // elk woord is een vraag meer bij Soulseek.
    final extra = [
      for (final w in (vp['extra'] ?? '').split(','))
        if (RegExp(r'^[A-Za-z0-9-]{2,12}$').hasMatch(w.trim())) w.trim(),
    ].take(3).toList();
    // Achtergrond, telling en terugval zoals het toestel vroeg (`zoekvraagVoorPc`). Tot 3.9.723 bleven ze daar liggen, en
    // telde de telling per nummer van een albumpagina op de gsm hier als jouw eigen vragen — zie `kZoekTellingMarge`.
    // Wacht een vraag langer in de zoekrem dan het toestel op antwoord wacht, dan gaat hij niet meer uit: niemand wacht erop.
    final geduld = Stopwatch()..start();
    try {
      final files = titel.isEmpty
          ? await service.search(q,
              extra: extra,
              achtergrond: vp['achtergrond'] == '1',
              telling: vp['telling'] == '1',
              terugval: vp['terugval'] != '0',
              nogNodig: () => geduld.elapsed < kToestelZoekGeduld)
          : await service.zoekVroeg(q,
              extra: extra,
              seconden: seconden,
              zeef: (l) => zeefKandidaten(l,
                  titel: titel, seconden: seconden, artiest: vp['vroegArtiest'] ?? '', album: vp['vroegAlbum']));
      return await _json(req.response, {'files': [for (final f in files) f.toJson()]});
    } catch (e) {
      return _unavailable(req, 'Soulseek zoeken mislukte: $e');
    }
  }

  // ── Starting a download from a request body ────────────────────────────────
  //
  // Public because the queue worker replays exactly these bodies when the PC comes back online
  // after a device asked for something while it was off. Sharing the parsing is the point: a
  // download that was queued must land the same way as one asked for live, including the
  // authority tags — and two copies of this parsing would eventually disagree about that.

  /// The body of `POST /api/online/download`. Null when it started; otherwise why it did not —
  /// a `torrentUrl` that is not RuTracker's or Redacted's own, or something that is not a magnet
  /// (see `downloadbron.dart`). The cloud queue comes through here too, so it gets the same check.
  String? startTorrentDownload(Map<String, dynamic> body) {
    final manager = downloads;
    if (manager == null) return 'Deze pc kan niet downloaden.';
    final fout = downloadBronFout(body);
    if (fout != null) {
      debugPrint('download geweigerd: $fout');
      return fout;
    }
    final fileId = (body['fileId'] as num?)?.toInt();
    // Het gekozen bestand zoals de lijst op het toestel het toonde. Met alleen het nummer koos de
    // pc bij een torrent die via TorBox binnenkomt een ánder liedje — zie `zelfdeBestandIn`. Een
    // toestel van vóór deze versie stuurt dit niet mee; dan zoekt de pc het nummer zelf op.
    final naam = body['fileName'];
    final bestand = fileId != null && naam is String && naam.isNotEmpty
        ? TbFile(fileId, naam, body['fileShortName'] as String?, (body['fileSize'] as num?)?.toInt() ?? 0, null)
        : null;
    // Deliberately not awaited: enqueue starts the work and returns, and the caller watches
    // /api/jobs. Holding a request open for a download would time out long before it finished.
    manager.enqueue(SearchResult.fromJson(body), fileId: fileId, bestand: bestand);
    return null;
  }

  /// The body of `POST /api/soulseek/download`. False when nothing usable was in it.
  Future<bool> startSoulseekDownload(Map<String, dynamic> body) async {
    final manager = downloads;
    if (manager == null) return false;
    final candidates = <SoulseekFile>[];
    for (final c in (body['candidates'] as List? ?? const [])) {
      if (c is! Map<String, dynamic>) continue;
      final f = SoulseekFile.fromJson(c);
      if (f != null) candidates.add(f);
    }
    if (candidates.isEmpty) return false;
    // De handmatige keuze van een Mac of iPad hoort hier net zo hard te gelden als op de pc zelf.
    final gekozen = body['exact'];
    // Niet wachten op de afloop: dit antwoord gaat naar een gsm of iPad, en die stond anders per
    // nummer minuten op een open HTTP-verzoek te wachten. Gemeten: zeven nummers achter elkaar
    // aangevraagd startten twintig tot veertig seconden na elkaar in plaats van tegelijk. De taak
    // staat meteen in `/api/jobs`, dus de aanvrager kan gewoon kijken hoe het loopt.
    return manager.enqueueSoulseekBest(candidates,
        key: body['key'] as String?,
        authority: _authorityOf(body),
        exact: gekozen is Map<String, dynamic> ? SoulseekFile.fromJson(gekozen) : null,
        jouwKeuze: body['jouwKeuze'] == true,
        ruim: body['ruim'] == true,
        wachtOpAfloop: false);
  }

  /// The body of `POST /api/soulseek/download-album`. How many tracks were started.
  Future<int> startSoulseekAlbumDownload(Map<String, dynamic> body) async {
    final manager = downloads;
    if (manager == null) return 0;
    final tracks = <List<SoulseekFile>>[];
    for (final t in (body['tracks'] as List? ?? const [])) {
      if (t is! List) continue;
      final files = <SoulseekFile>[];
      for (final c in t) {
        if (c is! Map<String, dynamic>) continue;
        final f = SoulseekFile.fromJson(c);
        if (f != null) files.add(f);
      }
      tracks.add(files);
    }
    if (tracks.isEmpty) return 0;
    // Index-aligned with `tracks`, so a missing entry is a null rather than a shift — a shift
    // would file every remaining track under the previous one's identity.
    final wire = body['authorities'] as List? ?? const [];
    final authorities = <TrackTags?>[
      for (var i = 0; i < tracks.length; i++)
        if (i < wire.length && wire[i] is Map<String, dynamic>)
          TrackTags.fromJson(wire[i] as Map<String, dynamic>)
        else
          null
    ];
    return manager.enqueueSoulseekAlbum(tracks, authorities: authorities);
  }

  /// What the device says this track IS, when it says anything.
  ///
  /// Optional on purpose: a client from before this existed sends no authority, and must keep
  /// working exactly as it did. Soulseek supplies the audio; whoever asked for it supplies the
  /// identity — and if nobody does, placeFileDetailed falls back to the peer's own tags as before.
  static TrackTags? _authorityOf(Map<String, dynamic> body) {
    final a = body['authority'];
    return a is Map<String, dynamic> ? TrackTags.fromJson(a) : null;
  }

  Future<void> _soulseekDownload(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final teVeel = _quotum(req, kQuotumDownloads);
    if (teVeel != null) return _teVeel(req, teVeel);
    try {
      final started = await startSoulseekDownload(body);
      return await _json(req.response, {'ok': started});
    } catch (e) {
      return _unavailable(req, '$e');
    }
  }

  /// "Zoek hi-res" op een albumpagina, of 👍 op een radionummer, vanaf een toestel: dezelfde jacht als op de
  /// pc ([DownloadManager.zoekBeterVoor] — vervangen alleen als het bewezen beter is). Saber, 21-10-2026:
  /// "Kan het dat de functie hi res zoeken, niet op de andere platformen staan?" — de knop stond alleen
  /// waar het toestel zelf haalt.
  ///
  /// `trackIds` zijn de nummer-ids van de catalogus; `album` (optioneel) laat één zoekopdracht voor het hele
  /// album gaan. Antwoord: `begonnen` = voor hoeveel nummers er een jacht begon, -1 als het zoeken langer
  /// duurt dan het toestel wacht (dan loopt het gewoon door).
  Future<void> _soulseekZoekBeter(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final nummers = <Track>[
      for (final id in (body['trackIds'] as List? ?? const []))
        if (id is String)
          if (catalog.track(id) case final t?) t,
    ];
    if (nummers.isEmpty) return _json(req.response, {'begonnen': 0, 'reason': 'niets gevonden'});
    final teVeel = _quotum(req, kQuotumDownloads);
    if (teVeel != null) return _teVeel(req, teVeel);
    final album = body['album'] is String ? body['album'] as String : null;
    final n = await manager
        .zoekBeterVoor(nummers, album: album, gezag: library.tagsVoorVervanger)
        .timeout(const Duration(seconds: 25), onTimeout: () => -1);
    return _json(req.response, {'begonnen': n});
  }

  /// TIDAL via tidaler op deze pc, voor een toestel (de gsm, de iPad, de Mac, de Shield). Saber, 22-10-2026: *"ok en
  /// ondertussen maak het ook mogelijk vanaf men gsm, mac ipad en shield !"* — tidaler en zijn inlog staan alleen hier.
  ///
  /// Zoeken, een plaat en een artiest geven de uitvoer van het zoekhulpje ongewijzigd door (`{"uitvoer": …}`); het
  /// toestel leest die met dezelfde `tidalCatalogusUit` als de pc, dus met dezelfde labels en volgorde. Ophalen
  /// gebeurt hier, op de achtergrond, in een keuringsmap en door de keuring — zoals "Ophalen van Tidal…" op de pc; het
  /// nummer verschijnt daarna in de bibliotheek van elk toestel.
  Future<void> _tidal(HttpRequest req, String wat) async {
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    final body = await _jsonBody(req);
    if (body == null) return;
    if (!Tidaler.beschikbaar || Tidaler.python == null) {
      return _unavailable(req, 'tidaler staat niet op de pc.');
    }
    String veld(String k) => '${body[k] ?? ''}'.trim();
    if (wat == 'haal') {
      final manager = downloads;
      if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
      final doel = tidalDoel(veld('doel'));
      if (doel == null) return _json(req.response, {'error': 'Geen bruikbaar TIDAL-doel.'}, status: 400);
      final teVeel = _quotum(req, kQuotumDownloads);
      if (teVeel != null) return _teVeel(req, teVeel);
      unawaited(_tidalHaalHier(manager, doel));
      return _json(req.response, {'gestart': true});
    }
    final argumenten = switch (wat) {
      'album' => ['--album', veld('id')],
      'artiest' => ['--artiest', veld('id')],
      _ => [veld('q'), '20', 'alles'],
    };
    if (argumenten.first.isEmpty || argumenten.last.isEmpty) return _json(req.response, {'uitvoer': ''});
    final uit = await tidalHulpUitvoer(argumenten);
    if (uit == null) {
      return _unavailable(req, tidalHulpFoutZin());
    }
    return _json(req.response, {'uitvoer': uit});
  }

  /// Wat een toestel liet ophalen: halen met tidaler, keuren, opbergen. Zie [_tidal].
  Future<void> _tidalHaalHier(DownloadManager manager, String doel) async {
    final keuring = manager.keuringsmapVoor('TIDAL ${doel.replaceAll('/', ' ')}');
    final uitslag = await haalVanTidal(doel: doel, map: keuring.path);
    // Ook na een fout keuren: wat er wél binnenkwam hoort niet onzichtbaar in de keuringsmap te blijven.
    final r = await manager.keurBinnengekomen(keuring, 'TIDAL $doel', zichtbaar: manager.tidalRest);
    _zoneLog.line('TIDAL $doel voor een toestel: '
        '${uitslag.fout == null ? 'binnen${uitslag.kwaliteit == null ? '' : ' (${uitslag.kwaliteit})'}' : 'mislukt — ${uitslag.fout!.split('\n').first}'}'
        '${r == null || r.keuringZin.isEmpty ? '' : ' · ${r.keuringZin}'}');
  }

  /// Hoe het boekje van een album eruitziet. Weet de pc het nog niet, dan begint hij te zoeken en zegt hij dat.
  Future<void> _boekje(HttpRequest req) async {
    final dienst = BoekjeDienst.vast;
    final al = catalog.album(req.uri.queryParameters['albumId'] ?? '');
    if (dienst == null || al == null) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    if (!magBoekje(al)) return _json(req.response, Boekje.geen(DateTime.now()).voorToestel());
    final v = boekjeVraag(library, al);
    final b = await dienst.kijk(v);
    final q = req.uri.queryParameters;
    // Een toestel dat wacht vraagt dit elke paar tellen. Zweeg het archief, dan begint alleen "Probeer opnieuw" opnieuw.
    final zweeg = (b == null || !b.klaar) && q['opnieuw'] != '1' && dienst.zweeg(v);
    if ((b == null || !b.klaar) && !zweeg) unawaited(dienst.zorg(v, '', openen: q['open'] == '1'));
    // Wie het openheeft ziet het nagekeken en de kleine bladzijden scherper worden, en vraagt door tot dat klaar is.
    if (b != null && q['open'] == '1') {
      dienst.keurNu(v);
      if (!dienst.keurt(v)) await dienst.scherper(v, kijkt: true);
    }
    return _json(req.response, {
      ...?b?.voorToestel(scherper: dienst.scherpAan()),
      if (dienst.keurt(v) || dienst.scherpt(v) != null) 'verscherpt': true,
      if (zweeg) 'storing': true else if (b == null) 'zoekt': true,
    });
  }

  Future<void> _boekjeBlad(HttpRequest req) async {
    final q = req.uri.queryParameters, res = req.response;
    final dienst = BoekjeDienst.vast;
    final al = catalog.album(q['albumId'] ?? '');
    final bytes = dienst == null || al == null
        ? null
        : await dienst.blad(boekjeVraag(library, al), '', int.tryParse(q['nr'] ?? '') ?? -1, klein: q['klein'] == '1');
    if (bytes == null) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    res.headers
      ..contentType = ContentType('image', 'jpeg')
      ..contentLength = bytes.length;
    if (req.method != 'HEAD') {
      res.add(bytes);
      _telVerzonden(res, Verkeerssoort.hoezen, bytes.length);
    }
    return res.close();
  }

  /// De scans van een album zoals deze pc ze al heeft — voor een toestel, zodat de cd en de achterkant er
  /// meteen staan in plaats van na de hele keten (zie `DiscogsArtwork.vanDePc`). Op het id van het album: de
  /// pc kent zijn feiten (de uitgave), zijn vaste persing en de rollen, en zoekt dus in de juiste map — onder
  /// de sleutel van de warmer en de albumpagina, en anders onder die van Nu speelt. Altijd op volle
  /// resolutie. 404 als er niets ligt.
  Future<void> _releaseArt(HttpRequest req) async {
    final config = settings;
    final al = catalog.album(req.uri.queryParameters['albumId'] ?? '');
    if (config == null || al == null) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    final dienst = DiscogsService(config);
    final feiten = library.facts.get(library.uidOf(al));
    final persing = persingUitHerkomst(al.resolvedFrom);
    final rollen = library.albumArtRoles(al.artist, al.title, plaat: al.plaat);
    final pins = library.pinnedRelease(al);
    final mbid = library.pinnedMbid(al);
    final sleutels = <({int tracks, int? pinned, String? mbid})>{
      (tracks: feiten?.tracklist.length ?? al.tracks.length, pinned: pins, mbid: mbid ?? feiten?.mbid),
      (tracks: al.tracks.length, pinned: pins ?? persing.release, mbid: mbid ?? persing.mbid ?? feiten?.mbid),
      (tracks: al.tracks.length, pinned: pins, mbid: mbid),
    };
    ReleaseArt? art;
    var klaar = false;
    for (final s in sleutels) {
      final a = await dienst.cachedReleaseArt(al.artist, al.title,
          expectedTracks: s.tracks,
          pinned: s.pinned,
          pinnedMbid: s.mbid,
          roles: rollen,
          plaat: al.plaat,
          jaar: al.year,
          snij: true);
      if (a == null || (a.back == null && a.disc == null)) continue;
      art = a;
      klaar = await dienst.hasReleaseArt(al.artist, al.title,
          expectedTracks: s.tracks, pinned: s.pinned, pinnedMbid: s.mbid, roles: rollen);
      break;
    }
    if (art == null) {
      req.response.statusCode = HttpStatus.notFound;
      return req.response.close();
    }
    // Op volle resolutie, zoals de pc ze bewaart — niet verkleind (Saber, 21-10-2026: "worden die nooit op
    // volle resolutie getoond dan ??? Da wil ik wel"). Het is één keer per album; daarna staan ze op het
    // toestel. Behalve op mobiele data (`klein=1`, Saber, 02-11-2026: "Kleiner op mobiele data"): dan in
    // gsm-formaat, ~150 KB in plaats van ~1,1 MB per album, en op wifi haalt het toestel ze opnieuw.
    if (req.uri.queryParameters['klein'] == '1') {
      Future<Uint8List?> klein(Uint8List? b) async =>
          b == null ? null : (await verkleindeHoesBuitenDeTekendraad(b, kKleinScan)) ?? b;
      art = ReleaseArt(
          front: await klein(art.front),
          back: await klein(art.back),
          disc: await klein(art.disc),
          bron: art.bron,
          formaat: art.formaat);
    }
    // De pc heeft de cd bekeken en bijgesneden waar dat nodig was; met het merk erop rekent een toestel dat niet nog eens
    // na. Verkleinen maakt een nieuw bestand, dus pas hier.
    final cd = art.disc;
    if (cd != null) {
      art = ReleaseArt(front: art.front, back: art.back, disc: metCdMerk(cd), bron: art.bron, formaat: art.formaat);
    }
    return _json(req.response, kunstNaarJson(art, klaar: klaar));
  }

  /// A whole album at once, asked for by a paired device.
  ///
  /// `tracks` is one list of candidate copies per track, `authorities` runs alongside it by index —
  /// the same shape the local call takes, so the PC does here exactly what it does for itself.
  Future<void> _soulseekDownloadAlbum(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final teVeel = _quotum(req, kQuotumDownloads, (body['tracks'] as List?)?.length ?? 1);
    if (teVeel != null) return _teVeel(req, teVeel);
    try {
      final started = await startSoulseekAlbumDownload(body);
      return await _json(req.response, {'started': started});
    } catch (e) {
      return _unavailable(req, '$e');
    }
  }

  Future<void> _jobCancel(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final key = body['key'] as String?;
    final name = body['name'] as String?;
    // By key when there is one, otherwise by name: a loose search hit has no track identity, and
    // its row still needs a stop button that works.
    final job = key != null
        ? manager.jobByKey(key)
        : manager.jobs.cast<DownloadJob?>().firstWhere((j) => j?.name == name, orElse: () => null);
    if (job != null) manager.cancelJob(job);
    return _json(req.response, {'ok': job != null});
  }

  /// "Niet meer proberen" vanaf een ander toestel.
  ///
  /// Moet hier terechtkomen en niet op de telefoon blijven hangen: de wenslijst staat op DEZE pc, en
  /// een knop die alleen de rij op je telefoon weghaalt terwijl de pc doorzoekt is een knop die
  /// liegt. Zelfde manier van aanwijzen als [_jobCancel] — op sleutel als die er is, anders op naam.
  Future<void> _jobStopWens(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final key = body['key'] as String?;
    final name = body['name'] as String?;
    final job = key != null
        ? manager.jobByKey(key)
        : manager.jobs.cast<DownloadJob?>().firstWhere((j) => j?.name == name, orElse: () => null);
    if (job != null) await manager.stopWens(job);
    return _json(req.response, {'ok': job != null});
  }

  /// Kwaliteit op een ander toestel: de stand van de vervangjacht, en wensen op de verlanglijst van
  /// de pc (Saber, 18-10-2026: "gsm toont de pc").
  ///
  /// Hier, want de verlanglijst, de jacht en je eigen keuzes staan op de pc. Op de gsm liep een eigen,
  /// lege verlanglijst: de strook verscheen daar nooit, en "Laat de app zoeken" zette wensen op een
  /// lijst waar niemand naar zocht.
  ///
  /// GET: `{jacht, cd}` (cd: de stand van de cd-jacht, [CdjachtStand]). POST `{ids, vrijgeven}`: die nummers op de verlanglijst; met `vrijgeven` eerst de
  /// bescherming van je eigen keuzes eraf. Antwoord `{vrij, nieuw, gevonden, jacht}`.
  Future<void> _kwaliteit(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    if (req.method != 'POST') {
      await manager.ververJachtStand();
      return _json(req.response, {'jacht': manager.jacht.value.toJson(), 'cd': manager.cdjachtStand.value.toJson()});
    }
    final body = await _jsonBody(req);
    if (body == null) return;
    final nummers = [
      for (final id in (body['ids'] as List? ?? const []))
        if (id is String)
          if (catalog.track(id) case final t?) t,
    ];
    final vrij = body['vrijgeven'] == true ? await library.geefEigenKeuzeVrij(nummers) : 0;
    final nieuw = await manager.wensEchteVersies(nummers, gezag: library.tagsVoorVervanger);
    await manager.ververJachtStand();
    return _json(req.response, {
      'vrij': vrij,
      'nieuw': nieuw,
      'gevonden': nummers.length,
      'jacht': manager.jacht.value.toJson(),
    });
  }

  /// De RuTracker-aanmelding van een toestel overnemen op de pc.
  ///
  /// **Waarom dit moet bestaan.** Het aanmeldvenster staat op het toestel waar je het opent — meestal
  /// je telefoon. Het zoeken en het downloaden gebeuren op de pc. Die twee zaten niet aan elkaar
  /// vast: je meldde je op je telefoon aan, en de pc had nog steeds geen sessie, dus vroeg hij
  /// RuTracker niet eens. Op het scherm was dat niet te onderscheiden van "RuTracker heeft niets".
  ///
  /// Het koekje reist over je eigen netwerk, naar je eigen pc, op jouw verzoek. Het wordt hier
  /// meteen beproefd met [RuTrackerService.verify]: een sessie bewaren zonder hem te proberen is
  /// precies hoe je er pas bij de volgende zoekopdracht achter komt dat hij niets deed.
  ///
  /// **Let op de User-Agent.** Die hoort onlosmakelijk bij het koekje: `cf_clearance` zit vast aan
  /// het kenmerk van de browser die hem gekregen heeft. Zonder dat kenmerk mee te sturen is het
  /// koekje op slag waardeloos.
  Future<void> _rutrackerSessie(HttpRequest req) async {
    final service = online;
    if (service == null) return _unavailable(req, 'Deze pc kan niet online zoeken.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final cookie = (body['cookie'] as String?)?.trim() ?? '';
    final ua = (body['ua'] as String?)?.trim() ?? '';
    if (!cookie.contains('bb_session=')) {
      return _json(req.response, {
        'ok': false,
        'reden': 'Daar zat geen bb_session in — dat is het koekje dat zegt dat je ingelogd bent.',
      });
    }
    final settings = service.settings;
    final vorigeCookie = settings.rutrackerCookie;
    final vorigeUa = settings.rutrackerUa;
    settings.rutrackerCookie = cookie;
    if (ua.isNotEmpty) settings.rutrackerUa = ua;
    if (await service.rutracker.verify()) {
      await settings.save();
      return _json(req.response, {'ok': true, 'reden': 'De pc is aangemeld bij RuTracker.'});
    }
    // Niet bewaren wat aantoonbaar niet werkt: dan staat er een dode instelling op de pc die elke
    // zoekopdracht stil laat mislukken.
    settings.rutrackerCookie = vorigeCookie;
    settings.rutrackerUa = vorigeUa;
    return _json(req.response, {
      'ok': false,
      'reden': 'De pc kreeg het koekje wel, maar RuTracker herkende de sessie daar niet. '
          'Cloudflare bindt de doorgang aan het IP-adres, en dat van je pc is een ander dan dat van '
          'je telefoon. Meld je op de pc zelf aan bij Instellingen → RuTracker.',
    });
  }

  Future<void> _jobsClear(HttpRequest req) async {
    final manager = downloads;
    if (manager == null) return _unavailable(req, 'Deze pc kan niet downloaden.');
    if (req.method != 'POST') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      return req.response.close();
    }
    manager.clearFinished();
    return _json(req.response, {'ok': true});
  }

  /// Metadata edited on another device, applied HERE.
  ///
  /// The album is named by the id this PC issued, so there is no guessing about which "Millennium"
  /// was meant when the library holds two pressings of it. The change lands in the same
  /// [LibraryStore] the PC itself edits, which means it reaches every device the ordinary way:
  /// the catalogue fingerprint changes and the next poll picks it up.
  /// The read-only API keys a paired device needs to look things up for itself.
  ///
  /// Only these two, and that is the whole rule: a Discogs token and a Last.fm key read public
  /// databases and are revoked in one click. Passwords are NOT here — the Soulseek and RuTracker
  /// logins sign into accounts, and the calls that need them already run on this machine anyway.
  ///
  /// Sent on every connect rather than once at pairing, so changing a token here reaches the
  /// devices by itself instead of leaving them on a key that stopped working.
  bool _vanThuis(HttpRequest req) {
    final bron = req.connectionInfo?.remoteAddress;
    return bron != null && bronIsThuis(bron, buitenAdres?.call()?.host);
  }

  Future<void> _config(HttpRequest req) async {
    final config = settings;
    if (config == null) return _json(req.response, const {});
    return _json(req.response, {
      'discogsToken': config.discogsToken,
      'lastfmKey': config.lastfmKey,
      // Zodat ook de telefoon bij TheAudioDB de volle tracklijst krijgt — "Uitgave kiezen" en
      // "Metadata corrigeren" vragen daar zelf.
      'audiodbKey': config.audiodbKey,
      // Zit dit toestel thuis, ook als het via de eigen deur binnenkomt? Voor de streamkwaliteit — zie
      // [bronIsThuis] en `ClientSession.wegVoorStroom`.
      'opHetThuisnet': _vanThuis(req) ? 'ja' : 'nee',
      // Kan de pc het taalmodel vragen voor een radio op dit toestel (`pc_model.dart`)? Een oudere pc zegt
      // niets, en dan vraagt het toestel het ook niet.
      'radioModel': modelvragen != null && config.anthropicKey.trim().isNotEmpty ? 'ja' : 'nee',
    });
  }

  /// Op welke adressen is deze pc te bereiken als je NIET op dit netwerk zit?
  ///
  /// In de praktijk: Tailscale. `isRemoteReachable` in `net.dart` weet welke adressen de voordeur
  /// overleven; hier worden ze doorgegeven aan een toestel dat al binnen is, zodat het ze heeft
  /// vóórdat het ze nodig heeft. Zie `uitwijk.dart` voor waarom dat het verschil maakt.
  ///
  /// **Achter de sleutel en niet bij `/health`.** Dit is het adres van deze machine op een privé
  /// netwerk. `/health` is met opzet open — zo stelt een toestel vast dat het de juiste machine te
  /// pakken heeft — en wie op een vreemde wifi poorten afgaat hoort daar niet het tailnet-adres van
  /// deze pc te vinden. Een toestel dat al een geldige sleutel heeft, mag het weten.
  ///
  /// Vers opgevraagd bij elke aanvraag, en dat is goedkoop: het is één opsomming van de
  /// netwerkkaarten. Bewaren zou betekenen dat Tailscale aanzetten pas na een herstart aankomt.
  Future<void> _uitwijk(HttpRequest req) async {
    List<String> overal = const [];
    List<String> thuis = const [];
    try {
      final a = await addressesByReach();
      overal = a.overal;
      thuis = a.thuis;
    } catch (e) {
      // Geen netwerkkaarten kunnen opsommen is geen reden om het verzoek te laten mislukken; dan
      // weten we alleen niets, en een lege lijst zegt dat precies.
      debugPrint('Uitwijkadressen niet op te maken: $e');
    }
    final c = certificaat;
    return _json(req.response, {
      'urls': [for (final ip in overal) 'http://$ip:$port'],
      // Ook de adressen op het eigen netwerk, apart (een oudere app leest alleen `urls`). Zonder deze
      // kende een toestel dat via Tailscale koppelde zijn pc thuis alleen via Tailscale: gemeten
      // 14-10-2026, op wifi won telkens 100.97.101.113 en deed 192.168.0.117 niet eens mee.
      'thuis': [for (final ip in thuis) 'http://$ip:$port'],
      // De pin is geen geheim: hij zegt alleen welk certificaat bij deze pc hoort. Een toestel leert
      // hem hier, thuis of via Tailscale, en vertrouwt daarna alleen dat certificaat.
      if (c != null) 'pin': c.pin,
      // De eigen deur naar buiten: alleen versleuteld, alleen met de pin. Zie `deur.dart`. Ook op 443, voor een netwerk
      // dat alleen webverkeer doorlaat ([kWebPoort]); een oudere app probeert elk adres in deze lijst al.
      if (buitenAdres?.call() case final b?) 'buiten': [for (final u in buitenAdressen(b)) '$u'],
      if (c != null && _tls != null) 'tlsPoort': _tls!.port,
    });
  }

  /// Deze pc bijwerken omdat een gekoppeld toestel erom vraagt. Zie `pc_bijwerker.dart`.
  ///
  /// **Waarom dit een eigen weg is en niet een bewerking bij [_corrections].** Die weg gaat over de
  /// bibliotheek: hij zoekt een album op, hij faalt met "dat album staat hier niet (meer)", en alles
  /// eraan is geschreven vanuit "verander iets aan de muziek". Dit verandert de app zelf. Een pc die
  /// deze weg nog niet kent antwoordt 404, en dat leest de telefoon als "kan het niet" — precies wat
  /// er dan ook aan de hand is.
  Future<void> _update(HttpRequest req, [Ingang ingang = Ingang.http]) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final op = (body['op'] ?? 'status') as String;
    if (ingang == Ingang.tlsBuiten && op == 'start') {
      return _json(req.response, {'error': 'Je pc bijwerken kan alleen thuis of via Tailscale.'}, status: HttpStatus.forbidden);
    }
    // Alleen de versienaam, zonder het buildnummer erachter: `version` is hier `3.9.236+11471` en
    // dat is niet wat er straks naast een knop hoort te staan.
    final hier = version.split('+').first;
    return _json(req.response,
        op == 'start' ? await bijwerker.start(hier) : await bijwerker.stand(hier));
  }

  /// De radio van een gekoppeld toestel, in vier vragen op één weg.
  ///
  /// Vier `op`-waarden en geen vier routes, precies zoals `/api/update` het al doet: het gaat om één
  /// voorziening, en vier ingangen zouden vier keer dezelfde bewaking en dezelfde foutafhandeling
  /// nodig hebben.
  ///
  /// * `begin` — mag deze pc ophalen? Neemt bij ja meteen de ene Soulseek-aanmelding vast.
  /// * `einde` — die aanmelding weer los.
  /// * `haal` — ga dit nummer halen. Keert METEEN terug met een nummer om naar te vragen.
  /// * `stand` — hoe staat het met dat nummer?
  Future<void> _radio(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final op = (body['op'] ?? '') as String;
    switch (op) {
      case 'begin':
        // Een tik vraagt alleen of het kan, en leent niets (17-12-2026). Een ouder toestel stuurt dit niet.
        final tegen = radiohaler.begin(tik: body['tik'] == true);
        return _json(req.response, {'ok': tegen == null, if (tegen != null) 'reden': tegen});
      // Het taalmodel van de pc voor een radio op een toestel — zie `pc_model.dart`.
      case 'modelvraag':
        final mv = modelvragen;
        if (mv == null) return _unavailable(req, 'Deze pc kan het taalmodel niet vragen.');
        final kop = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
        final sleutel = kop.startsWith('Bearer ') ? kop.substring(7).trim() : '';
        final wie = grants.grantFor(sleutel)?.deviceName ?? 'een toestel';
        return _json(req.response, mv.begin(body, toestel: wie));
      case 'modelstand':
        final mv = modelvragen;
        if (mv == null) return _unavailable(req, 'Deze pc kan het taalmodel niet vragen.');
        return _json(req.response, mv.stand('${body['id'] ?? ''}'));
      case 'einde':
        radiohaler.einde();
        return _json(req.response, {'ok': true});
      case 'staak':
        // Ophouden met halen, maar de aanmelding vasthouden: dit komt langs als er op het toestel
        // een NIEUWE radio begint, en die heeft die aanmelding meteen weer nodig.
        radiohaler.staak();
        return _json(req.response, {'ok': true});
      case 'haal':
        final artiest = (body['artiest'] ?? '') as String;
        final titel = (body['titel'] ?? '') as String;
        if (titel.trim().isEmpty) return _unavailable(req, 'Zonder titel valt er niets te halen.');
        final teVeelHaal = _quotum(req, kQuotumDownloads);
        if (teVeelHaal != null) return _teVeel(req, teVeelHaal);
        final h = radiohaler.haal(
          artiest: artiest,
          titel: titel,
          seconden: (body['seconden'] as num?)?.toInt(),
          jaar: (body['jaar'] as num?)?.toInt(),
          album: body['album'] is String ? body['album'] as String : null,
          // ▶ op het toestel: na het landen op jacht naar beter. Een ouder toestel stuurt dit niet.
          zoekBeter: body['zoekBeter'] == true,
          luistertMee: body['meeluisteren'] == true,
          // De Soulseek-proef (Saber, 23-11-2026): één gekozen bestand, en altijd een groeistroom.
          alleen: body['bestand'] is Map ? SoulseekFile.fromJson(Map<String, dynamic>.from(body['bestand'] as Map)) : null,
          proef: body['proef'] == true,
        );
        return _json(req.response, {'id': h.id});
      case 'stand':
        return _json(req.response, radiohaler.stand((body['id'] ?? '') as String));
      case 'laatvallen':
        // Het toestel wacht niet meer op deze haal (21-11-2026): ook hier afbreken, en de vraag in de zoekrem laten
        // vervallen. Een ouder toestel stuurt dit niet; dan blijft het zoals het was.
        return _json(req.response, {'ok': radiohaler.laatVallen('${body['id'] ?? ''}')});
      case 'groeiwacht':
        // Het toestel speelde een nummer dat nog binnenkwam, en de uploader haakte af: wacht tot het bij
        // de volgende vanaf [vanaf] (ms) zonder haperen kan klinken — zoals `_hervatGroei` op de pc.
        // Hoogstens 25 s per vraag; het toestel vraagt dan opnieuw.
        final g = radiohaler.groeiVoor((body['groei'] ?? '') as String);
        if (g == null) return _json(req.response, {'kan': false, 'weg': true});
        g.opToestel();
        var nogBezig = false;
        final kan = await g
            .speelbaarVanaf(Duration(milliseconds: ((body['vanaf'] as num?) ?? 0).toInt()))
            .timeout(const Duration(seconds: 25), onTimeout: () {
          nogBezig = true;
          return false;
        });
        return _json(req.response, {'kan': kan, if (nogBezig) 'nogBezig': true});
      case 'vergeetwens':
        // Het WISSEN van het bestand loopt over `/api/library/edit` — dat kan de telefoon al. Wat ze
        // niet zelf kan is de verlanglijst hier opschonen, en zonder dat haalt `sweepLosslessWants`
        // twintig minuten later alsnog de FLAC van een nummer dat je net met rood hebt weggedaan.
        await downloads?.vergeetWens(
          (body['artiest'] ?? '') as String,
          (body['titel'] ?? '') as String,
        );
        return _json(req.response, {'ok': true});
      case 'plan':
        // De AI-sleutel blijft op de pc, precies zoals de TorBox-sleutel dat doet. Een telefoon hoeft
        // hem dan niet te kennen, en er is één plek waar hij staat.
        final config = settings;
        if (config == null) return _unavailable(req, 'Deze pc kan geen radioplan maken.');
        final teVeelPlan = _quotum(req, kQuotumRadioplan);
        if (teVeelPlan != null) return _teVeel(req, teVeelPlan);
        try {
          final zin = (body['zin'] ?? '') as String;
          _zinnenLog?.line('van een toestel “${zin.trim()}”: radio');
          final o = await AiService(() => config.anthropicKey,
                  werkruimteVan: () => config.anthropicWorkspace)
              .maakRadioplan(zin, smaak: smaakZin(smaak?.call()));
          return await _json(req.response, {
            'genre': o.genre,
            'aantal': o.aantal,
            'aantalGenoemd': o.aantalGenoemd,
            'zaadArtiesten': o.zaadArtiesten,
            if (o.jaarVan != null) 'jaarVan': o.jaarVan,
            if (o.jaarTot != null) 'jaarTot': o.jaarTot,
            'stemming': o.stemming,
          });
        } on AiFout catch (e) {
          return _unavailable(req, e.uitleg);
        } catch (e) {
          return _unavailable(req, '$e');
        }
      case 'opdracht':
        // Een zin als opdracht (opdracht.dart): het model hier, want de sleutel staat hier; het lezen en doen op het
        // toestel.
        final config = settings;
        if (config == null) return _unavailable(req, 'Deze pc kan geen opdracht begrijpen.');
        final teVeelOpdracht = _quotum(req, kQuotumOpdracht);
        if (teVeelOpdracht != null) return _teVeel(req, teVeelOpdracht);
        try {
          final zin = (body['zin'] ?? '') as String;
          final uit = await AiService(() => config.anthropicKey, werkruimteVan: () => config.anthropicWorkspace)
              .vraagOpdracht(zin);
          _zinnenLog?.line('van een toestel “${zin.split('\n').first.trim()}”: ${leesOpdracht(uit)}');
          final kent = body['kent'];
          return await _json(req.response,
              {'opdracht': kent is List && kent.contains('bibliotheek') ? uit : zonderBibliotheek(uit)});
        } on AiFout catch (e) {
          return _unavailable(req, e.uitleg);
        } catch (e) {
          return _unavailable(req, '$e');
        }
    }
    return _unavailable(req, 'Onbekende radio-opdracht.');
  }

  Future<void> _corrections(HttpRequest req) async {
    final config = settings;
    if (config == null) return _unavailable(req, 'Deze pc kan geen wijzigingen aannemen.');
    final body = await _jsonBody(req);
    if (body == null) return;

    final op = (body['op'] ?? '') as String;
    final vanBuiten = _ingangVan[req] == Ingang.tlsBuiten;
    // Van buiten: een adres dat de pc later zelf ophaalt, alleen naar het internet. Zie [adresVanBuitenMag].
    // Ook elk adres in een lijst van rollen (`albumArtRoles`, 22-11-2026).
    final rolAdressen = body['rollen'] is Map ? [for (final v in (body['rollen'] as Map).values) '$v'] : const <String>[];
    if (vanBuiten &&
        ((body['url'] is String && !adresVanBuitenMag(body['url'] as String)) ||
            rolAdressen.any((a) => a.isNotEmpty && !adresVanBuitenMag(a)))) {
      _koppelLog?.line('BEWERKING VAN BUITEN geweigerd: $op met een adres dat niet naar het internet wijst');
      return _json(req.response, {'error': 'Van buitenaf kan alleen een https-adres op het internet.'},
          status: HttpStatus.forbidden);
    }
    final album = body['albumId'] is String ? catalog.album(body['albumId'] as String) : null;
    // Twee bewerkingen gaan niet OVER een album: nummers weghalen noemt losse nummers, en een
    // artiestfoto hoort bij de artiest. Zonder deze uitzondering kreeg de telefoon hier "Dat album
    // staat hier niet (meer)" terug op iets waar ze nooit een album bij gestuurd heeft.
    // `albumArtRole` hoort ook in deze uitzondering: rollen hangen aan artiest|titel en niet aan een
    // album-id, net als een artiestportret. Zonder deze uitzondering kreeg elke rolwijziging van een
    // client een 404 op een album dat de client niet meestuurt.
    if (op != 'removeTracks' &&
        op != 'naarVerzameling' &&
        op != 'dubbelSamen' &&
        op != 'artistArt' &&
        op != 'artistKop' &&
        op != 'artiestVak' &&
        op != 'albumArtRole' &&
        op != 'albumArtRoles' &&
        op != 'renumber' &&
        op != 'assignRows' &&
        // Een correctie uit een voorstel hangt aan nummers; een toestel stuurt er geen album bij (controle 06-12-2026).
        op != 'gegevens' &&
        // Titels rechtzetten hangt ook aan losse nummers (controle 06-12-2026).
        op != 'trackTitles' &&
        album == null) {
      // The client is looking at a catalogue this PC has moved on from — say so, rather than
      // silently editing the wrong record.
      return _json(req.response, {'error': 'Dat album staat hier niet (meer).'},
          status: HttpStatus.notFound);
    }

    try {
      switch (op) {
        case 'correction':
          final coverB64 = body['cover'] as String?;
          await library.applyCorrection(
            album!,
            config,
            artist: body['artist'] as String?,
            albumTitle: body['albumTitle'] as String?,
            title: body['title'] as String?,
            coverBytes: coverB64 == null || coverB64.isEmpty ? null : base64Decode(coverB64),
            discogsRelease: (body['discogsRelease'] as num?)?.toInt(),
            mbid: body['mbid'] as String?,
          );
        case 'correctionTracks':
          // Eén nummer uit een album op zijn eigen plaat zetten — zie [LibraryStore.applyCorrection].
          //
          // Een eigen naam en niet `correction` met een veld erbij: een pc die dit nog niet kent zou
          // dat veld negeren en de correctie op ALLE nummers toepassen. Nu belandt hij in de
          // `default` hieronder en zegt hij eerlijk dat hij het niet kan.
          final teDoen = _tracksFor(body['trackIds']);
          if (teDoen.isEmpty) {
            return await _json(req.response, {'error': 'Geen nummers opgegeven.'},
                status: HttpStatus.badRequest);
          }
          final hoesB64Nummer = body['cover'] as String?;
          await library.applyCorrection(
            album!,
            config,
            artist: body['artist'] as String?,
            albumTitle: body['albumTitle'] as String?,
            title: body['title'] as String?,
            coverBytes: hoesB64Nummer == null || hoesB64Nummer.isEmpty
                ? null
                : base64Decode(hoesB64Nummer),
            discogsRelease: (body['discogsRelease'] as num?)?.toInt(),
            mbid: body['mbid'] as String?,
            alleen: teDoen,
          );
        case 'merge':
          await library.mergeEditions(album!);
        case 'unmerge':
          await library.unmergeEditions(album!);
        case 'splitYear':
          await library.scheidPerJaar(album!);
        case 'unsplitYear':
          await library.herenigJaren(album!);
        case 'artistArt':
          final artist = (body['artist'] ?? '') as String;
          if (artist.isEmpty) {
            return await _json(req.response, {'error': 'Geen artiest opgegeven.'},
                status: HttpStatus.badRequest);
          }
          await library.setArtistArt(
              artist, (body['kind'] ?? 'portrait') as String, (body['url'] ?? '') as String);
        case 'artiestVak':
          // Alles van één artiest in één keer ("Foto kiezen", artiestfoto.dart): de foto's, de uitsneden, en wat nooit meer mag.
          final artist = (body['artist'] ?? '') as String;
          final ruw = body['vak'];
          if (artist.isEmpty || ruw is! Map) {
            return await _json(req.response, {'error': 'Geen artiest of foto opgegeven.'}, status: HttpStatus.badRequest);
          }
          final vak = schoonVak(ruw, mag: (u) {
            if (vanBuiten) return adresVanBuitenMag(u);
            final uri = Uri.tryParse(u);
            return uri != null && fotoAdresMag(uri);
          });
          // Een adres dat niet mag, is geen lege keuze: zeg het, anders lijkt de foto bewaard.
          if (gekozenFotos({for (final e in ruw.entries) '${e.key}': '${e.value}'}).difference(gekozenFotos(vak)).isNotEmpty &&
              !heeftGeenFoto(vak)) {
            return await _json(req.response, {'error': 'Dat adres mag de pc niet gebruiken voor een foto.'},
                status: vanBuiten ? HttpStatus.forbidden : HttpStatus.badRequest);
          }
          final van = library.fotoMerk;
          await library.zetArtiestVak(artist, vak);
          return await _json(req.response, {'ok': true, 'vak': vak, 'van': van, 'naar': library.fotoMerk});
        case 'artistKop':
          // Hoe de kop van een artiest is uitgesneden, voor één soort scherm (pc, tv of gsm) — ingesteld
          // op een Mac of iPad en hier bewaard naast de gekozen foto's, zodat elk toestel hem krijgt.
          // Een eigen bewerking en niet `artistArt` met de getallen in 'url': die gaat van buiten door
          // [adresVanBuitenMag], en vier getallen zijn geen adres. Hier gaat hij door [KopInstelling.lees]:
          // wat daar niet doorheen komt, wordt niet bewaard.
          final artist = (body['artist'] ?? '') as String;
          final scherm = KopScherm.values.where((s) => s.name == body['scherm']).firstOrNull;
          final waarde = (body['waarde'] ?? '') as String;
          final instelling = KopInstelling.lees(waarde);
          if (artist.isEmpty || scherm == null || (waarde.isNotEmpty && instelling == null)) {
            return await _json(req.response, {'error': 'Ongeldige kopinstelling.'}, status: HttpStatus.badRequest);
          }
          await library.setArtistArt(artist, kopSoort(scherm), instelling?.schrijf() ?? '');
        case 'renumber':
          // Hernummeren namens een ander toestel. Kon hier niet aankomen: op een client schreef dit
          // alleen `corrections.json` op dát toestel, terwijl de bibliotheek daar uit de catalogus
          // van deze pc komt. De nummering veranderde even op het scherm en was bij de volgende
          // synchronisatie weer weg.
          //
          // Op NUMMER-ids en niet op een album, want dat is wat hernummeren raakt — vandaar ook de
          // uitzondering op de albumcontrole hierboven, net als bij `removeTracks`.
          final totaal = (body['total'] as num?)?.toInt() ?? 0;
          final stappen = <({String path, int no, String? title})>[];
          for (final rauw in (body['steps'] as List? ?? const [])) {
            if (rauw is! Map) continue;
            final t = catalog.track('${rauw['trackId']}');
            final no = (rauw['no'] as num?)?.toInt();
            if (t == null || no == null) continue;
            stappen.add((path: t.path, no: no, title: rauw['title'] as String?));
          }
          if (stappen.isEmpty) {
            return await _json(req.response, {'error': 'Geen nummers gevonden om te hernummeren.'},
                status: HttpStatus.badRequest);
          }
          await library.hernummer(stappen, totaal);
        case 'albumCover':
          // Een hoes die op een ander toestel gekozen is. Kwam hier nooit aan: `setAlbumCover`
          // schreef alleen naar het geheugen en de cache van dát toestel. Corrigeerde je de hoes op
          // de Mac, dan bleef de telefoon de oude tonen — die haalt hem immers hier vandaan.
          //
          // BYTES en geen adres, want een gekozen hoes komt niet altijd van het web: hij kan uit een
          // bestand of uit de tags komen. Zodra hij hier staat beweegt `artTag`, dus de ETag, en
          // halen de andere toestellen hem vanzelf op.
          final hoesB64 = (body['cover'] ?? '') as String;
          if (hoesB64.isEmpty) {
            return await _json(req.response, {'error': 'Geen hoes meegestuurd.'},
                status: HttpStatus.badRequest);
          }
          await library.setAlbumCover(album!, config, base64Decode(hoesB64));
        case 'albumArtRole':
          // Een scan die de eigenaar op een ander toestel aanwees. Kwam hier nooit aan: dit stond
          // alleen in `album_art_roles.json` op dát toestel, zodat een cd die je op de iPad koos
          // voor de pc en de tv niet bestond.
          //
          // Op artiest en titel, want zo zijn rollen gesleuteld — [LibraryStore.albumArtKey]. De
          // client leest die twee uit dezelfde catalogus die deze pc gestuurd heeft, dus ze komen
          // altijd op dezelfde sleutel uit.
          final rolArtiest = (body['artist'] ?? '') as String;
          final rolAlbum = (body['album'] ?? '') as String;
          if (rolArtiest.isEmpty || rolAlbum.isEmpty) {
            return await _json(req.response, {'error': 'Geen album opgegeven.'},
                status: HttpStatus.badRequest);
          }
          // Bij een naam die over meer platen verdeeld is, zegt `plaat` welke tegel ([Album.plaat]); een oudere gsm
          // stuurt hem niet, en dan op de naam zoals altijd.
          final rolPlaat = body['plaat'] is String && (body['plaat'] as String).isNotEmpty ? body['plaat'] as String : null;
          if (body['clear'] == true) {
            await library.clearAlbumArtRoles(rolArtiest, rolAlbum, plaat: rolPlaat);
          } else {
            await library.setAlbumArtRole(rolArtiest, rolAlbum, (body['role'] ?? '') as String,
                (body['url'] ?? '') as String, plaat: rolPlaat);
          }
        case 'albumArtRoles':
          // Alle rollen van een plaat in één keer ([LibraryStore.zetAlbumArtRoles], 22-11-2026): één bewerking en één
          // herlading op het toestel, in plaats van wissen en dan elke rol apart.
          final artiest = (body['artist'] ?? '') as String;
          final titel = (body['album'] ?? '') as String;
          if (artiest.isEmpty || titel.isEmpty || body['rollen'] is! Map) {
            return await _json(req.response, {'error': 'Geen album of rollen opgegeven.'},
                status: HttpStatus.badRequest);
          }
          final plaat = body['plaat'] is String && (body['plaat'] as String).isNotEmpty ? body['plaat'] as String : null;
          await library.zetAlbumArtRoles(
              artiest,
              titel,
              {
                for (final e in (body['rollen'] as Map).entries)
                  if (const {'front', 'back', 'disc'}.contains('${e.key}') && '${e.value}'.isNotEmpty) '${e.key}': '${e.value}',
              },
              plaat: plaat);
        case 'assignRows':
          // "Nummers toewijzen" namens een ander toestel.
          //
          // **Dit ontbrak, en daardoor werkte dat venster alleen op de pc.** De client stuurde al
          // een bewerking, maar er was niets dat hem aannam: hij belandde in de `default` hieronder
          // en kreeg "Onbekende bewerking" terug. Op de gsm sleepte je een nummer naar een rij en
          // er gebeurde niets. Gemeld op 06-09-2026.
          //
          // Op NUMMER-ids, net als `renumber` en `removeTracks` — vandaar ook de uitzondering op de
          // albumcontrole hierboven: een toewijzing hangt aan bestanden, niet aan een album-id.
          final keuzes = <String, String?>{};
          for (final rauw in (body['rows'] as List? ?? const [])) {
            if (rauw is! Map) continue;
            final t = catalog.track('${rauw['trackId']}');
            if (t == null) continue;
            // Een lege rij is een geldige keuze: dat is "geef de beslissing terug aan de app".
            final rij = rauw['row'] as String?;
            keuzes[t.path] = (rij == null || rij.isEmpty) ? null : rij;
          }
          if (keuzes.isEmpty) {
            return await _json(req.response, {'error': 'Geen nummers gevonden om toe te wijzen.'},
                status: HttpStatus.badRequest);
          }
          await library.wijsRijenToe(keuzes);
        case 'naarVerzameling':
          // Nummers naar een verzameling (verzameling.dart), of zonder naam terug naar de bibliotheek. Verhuizen, nooit
          // wissen: dit mag ook van buiten.
          final paden = <String>[];
          for (final id in (body['trackIds'] as List? ?? const [])) {
            final t = id is String ? catalog.track(id) : null;
            if (t != null) paden.add(t.path);
          }
          if (paden.isEmpty) return await _json(req.response, {'ok': false, 'reason': 'niets gevonden'});
          final naam = body['naam'] is String ? (body['naam'] as String).trim() : '';
          if (naam.isNotEmpty) state.applyOps([{'type': 'verzameling.maak', 'naam': verzamelMapnaam(naam)}]);
          final r = await library.naarVerzameling(paden, naam.isEmpty ? null : naam);
          return await _json(req.response, {'ok': true, 'verhuisd': r.verhuisd, 'bezet': r.bezet});
        case 'dubbelSamen':
          // Dubbele nummers samenvoegen (dubbel_samen.dart), op hun plek onder de muziekmap en niet op id: een kopie in een
          // verzameling draagt hetzelfde id als het nummer zelf. Verhuist bestanden, dus alleen thuis.
          final dm = downloads;
          if (vanBuiten || dm == null) {
            return await _json(req.response, {'error': 'Dubbele nummers samenvoegen kan alleen thuis.'},
                status: HttpStatus.forbidden);
          }
          final opPlek = {for (final t in library.tracks) relPathOf(t.path, library.rootPath): t.path};
          final paren = <({String houden, String weg})>[];
          for (final p in (body['paren'] as List? ?? const [])) {
            final houden = p is Map ? opPlek['${p['houden']}'] : null, weg = p is Map ? opPlek['${p['weg']}'] : null;
            if (houden == null || weg == null) {
              return await _json(req.response, {'error': 'Dat nummer staat hier niet (meer): $p'},
                  status: HttpStatus.notFound);
            }
            paren.add((houden: houden, weg: weg));
          }
          final r = await library.voegDubbelsSamen(paren,
              dubbel: '${dm.downloadsRoot}${Platform.pathSeparator}$parkeerMap',
              inGebruik: dm.speeltNu,
              droog: body['droog'] == true);
          if (body['droog'] != true) {
            // Hartjes, tellingen en lijsten van het dubbele nummer hangen voortaan aan het nummer dat bleef.
            state.nummersVerhuisd({
              for (final x in r)
                if (x.klaar && x.ids.oud != x.ids.nieuw) x.ids.oud: x.ids.nieuw,
            });
            for (final (i, x) in r.indexed) {
              dm.logRegel('dubbel samengevoegd: ${paren[i].weg} → ${paren[i].houden}: '
                  '${x.klaar ? 'klaar' : 'NIET'} (${x.verslag.join('; ')})');
            }
          }
          return await _json(req.response, {
            'ok': true,
            'paren': [
              for (final x in r) {'klaar': x.klaar, 'verslag': x.verslag, 'oud': x.ids.oud, 'nieuw': x.ids.nieuw},
            ],
          });
        case 'gegevens':
          // Een correctie uit een voorstel (verzamelvoorstellen.dart): genre, jaar of artiest in de bestanden, mét de
          // weg terug ("Tags terugzetten").
          final paden = <String>[];
          for (final id in (body['trackIds'] as List? ?? const [])) {
            final t = id is String ? catalog.track(id) : null;
            if (t != null) paden.add(t.path);
          }
          final veld = '${body['veld'] ?? ''}';
          if (paden.isEmpty || !const {'genre', 'jaar', 'artiest'}.contains(veld)) {
            return await _json(req.response, {'ok': false, 'reason': 'niets gevonden'});
          }
          final r = await library.zetGegevens(paden, veld, '${body['naar'] ?? ''}');
          return await _json(req.response, {'ok': true, 'geschreven': r.geschreven, 'mislukt': r.mislukt});
        case 'trackTitles':
          // Titel (en desgewenst artiest) rechtzetten vanaf een toestel ([LibraryStore.pasTitelsAan]). Tot de controle van
          // 06-12-2026 kende de pc deze naam niet: elke poging van een gsm of Mac eindigde in "Onbekende bewerking".
          final stappen = <TitelStap>[];
          for (final it in (body['items'] as List? ?? const [])) {
            if (it is! Map) continue;
            final t = it['trackId'] is String ? catalog.track(it['trackId'] as String) : null;
            final titel = '${it['title'] ?? ''}'.trim();
            if (t == null || titel.isEmpty) continue;
            stappen.add(TitelStap(t, titel, artiest: it['artist'] is String ? it['artist'] as String : null));
          }
          if (stappen.isEmpty) {
            return await _json(req.response, {'error': 'Dat nummer staat hier niet (meer).'},
                status: HttpStatus.notFound);
          }
          final r = await library.pasTitelsAan(stappen);
          if (r.failed.isNotEmpty) {
            // Een fout status, zodat het toestel het toont in plaats van "naar de pc gestuurd".
            return await _json(req.response, {'error': 'Niet gelukt: ${r.failed.join('; ')}'},
                status: HttpStatus.unprocessableEntity);
          }
          return await _json(req.response, {'ok': true, 'geschreven': r.written});
        case 'removeTracks':
          final paths = <String>[];
          for (final id in (body['trackIds'] as List? ?? const [])) {
            final t = id is String ? catalog.trackNu(id) : null;
            if (t != null) paths.add(t.path);
          }
          if (paths.isEmpty) return await _json(req.response, {'ok': false, 'reason': 'niets gevonden'});
          final vanSchijf = body['fromDisk'] == true;
          // Van buiten gaat er nooit iets definitief weg: altijd de prullenbak, en zonder prullenbak
          // alleen thuis. Een gestolen gsm kan zo hoogstens iets in de prullenbak zetten.
          // Je verwijderde het nummer zelf: alles ervan weg ([LibraryStore.verwijderNummers]). Een toestel van vóór
          // 3.9.849 zegt dat niet, maar daar was "Verwijderen" de enige die niet om de prullenbak vroeg. De pc wiste
          // dan alleen de cd, en haalde die daarna zelf opnieuw (Saber, 27-12-2026: "Brother (cd)" kwam telkens terug).
          final heel = body['heelNummer'] == true || body['naarPrullenbak'] != true;
          if (vanBuiten && vanSchijf) {
            if (!prullenbakAanwezig()) {
              return await _json(req.response,
                  {'error': 'Van buitenaf gaat verwijderen alleen naar de prullenbak, en deze pc heeft er geen.'},
                  status: HttpStatus.forbidden);
            }
            var aantal = paths.length;
            if (heel) {
              for (final p in paths) {
                aantal += versies.versiesVan(p).length;
              }
            }
            final teVeel = _quotum(req, kQuotumPrullenbak, aantal);
            if (teVeel != null) return await _teVeel(req, teVeel);
          }
          final naarBak = body['naarPrullenbak'] == true || (vanBuiten && vanSchijf);
          final uit = heel
              ? await library.verwijderNummers(paths, fromDisk: vanSchijf, naarPrullenbak: naarBak)
              : (
                  weg: await library.removeTracks(paths,
                      fromDisk: vanSchijf,
                      naarPrullenbak: naarBak,
                      behoudInEenRij: body['behoudInEenRij'] == true),
                  bleven: 0
                );
          return await _json(req.response, {'ok': true, 'gewist': uit.weg, 'bleven': uit.bleven});
        default:
          return await _json(req.response, {'error': 'Onbekende bewerking: $op'},
              status: HttpStatus.badRequest);
      }
    } catch (e) {
      return _unavailable(req, 'De pc kon dat niet toepassen: $e');
    }
    return _json(req.response, {'ok': true});
  }

  /// What moving these tracks would do on disk — worked out HERE, where the files are.
  ///
  /// Its own call before anything is applied, because the dialog on the other device exists to say
  /// what will happen to which file. A client cannot work that out: it has no folders, no idea
  /// which copy is better, and no way to know that a name is already taken.
  Future<void> _movePlan(HttpRequest req) async {
    final body = await _jsonBody(req);
    if (body == null) return;
    final target = body['albumId'] is String ? catalog.album(body['albumId'] as String) : null;
    if (target == null) {
      return _json(req.response, {'error': 'Dat album staat hier niet (meer).'},
          status: HttpStatus.notFound);
    }
    final tracks = _tracksFor(body['trackIds']);
    if (tracks.isEmpty) return _json(req.response, {'items': []});
    final plan = library.planMove(tracks, target);
    // Built once and turned round: the plan is keyed by track, the client speaks in ids, and doing
    // this lookup per item would walk the whole library for every file being moved.
    final idByPath = {for (final e in catalog.snapshot().trackById.entries) e.value.path: e.key};
    return _json(req.response, {
      'folder': target.tracks.isEmpty ? null : File(target.tracks.first.path).parent.path,
      'items': [
        for (final p in plan)
          {
            'trackId': idByPath[p.track.path],
            'from': p.from,
            'to': p.to,
            'fate': p.fate.name,
          },
      ],
    });
  }

  /// Apply the plan the user actually read.
  ///
  /// The approved `to` and `fate` come back with the request, and the PC works the plan out AGAIN
  /// and compares. Nothing moves unless every item is exactly what this machine would do itself.
  ///
  /// **Waarom vergelijken en niet gewoon aannemen.** Tot 14-10-2026 werd `to` letterlijk uitgevoerd:
  /// wie een sleutel had, kon een bestand uit de bibliotheek naar elke plek op de pc laten schrijven
  /// (`C:\Users\…\Opstarten`, een andere schijf). Opnieuw plannen zonder te vergelijken zou dat
  /// dichten, maar dan verhuist er misschien iets anders dan wat op het scherm stond — precies wat
  /// het meesturen van het plan moest voorkomen. Vergelijken doet beide: wat afwijkt wordt geweigerd
  /// (409), en het toestel vraagt het plan dan opnieuw op.
  Future<void> _moveApply(HttpRequest req) async {
    final config = settings;
    if (config == null) return _unavailable(req, 'Deze pc kan geen wijzigingen aannemen.');
    final body = await _jsonBody(req);
    if (body == null) return;
    final target = body['albumId'] is String ? catalog.album(body['albumId'] as String) : null;
    if (target == null) {
      return _json(req.response, {'error': 'Dat album staat hier niet (meer).'},
          status: HttpStatus.notFound);
    }

    final byId = catalog.snapshot().trackById;
    final approved = <MovePlan>[];
    for (final item in (body['plan'] as List? ?? const [])) {
      if (item is! Map<String, dynamic>) continue;
      final track = byId[item['trackId'] as String? ?? ''];
      if (track == null) continue;
      approved.add(MovePlan(
        track,
        track.path,
        item['to'] as String?,
        MoveFate.values.firstWhere((f) => f.name == item['fate'], orElse: () => MoveFate.moves),
      ));
    }
    final tracks = approved.isNotEmpty
        ? [for (final p in approved) p.track]
        : _tracksFor(body['trackIds']);
    if (tracks.isEmpty) return _json(req.response, {'moved': 0});

    // Het plan van deze pc zelf, voor precies deze nummers. Alleen wat daar letterlijk mee
    // overeenkomt, mag verhuizen; anders wordt het plan van deze pc uitgevoerd en niet dat van het
    // verzoek.
    List<MovePlan>? uitTeVoeren;
    if (approved.isNotEmpty) {
      final eigen = {for (final p in library.planMove(tracks, target)) p.track.path: p};
      final afwijkend = approvedAfwijkend(approved, eigen);
      if (afwijkend > 0) {
        return _json(
            req.response,
            {
              'error': 'Wat er op de pc zou gebeuren is intussen anders dan wat je zag '
                  '($afwijkend ${afwijkend == 1 ? 'bestand' : 'bestanden'}). Er is niets verplaatst — '
                  'open het verplaatsen opnieuw.',
              'afwijkend': afwijkend,
            },
            status: HttpStatus.conflict);
      }
      uitTeVoeren = [for (final p in approved) eigen[p.track.path]!];
    }

    try {
      final moved = await library.moveTracksToAlbum(tracks, target, config,
          moveFiles: body['moveFiles'] != false, plan: uitTeVoeren);
      return await _json(req.response, {'moved': moved});
    } catch (e) {
      return _unavailable(req, 'De pc kon dat niet verplaatsen: $e');
    }
  }

  List<Track> _tracksFor(Object? ids) {
    final out = <Track>[];
    for (final id in (ids as List? ?? const [])) {
      final t = id is String ? catalog.track(id) : null;
      if (t != null) out.add(t);
    }
    return out;
  }

  /// Verkleinde hoezen, op verwijzing + plafond + merkteken van het origineel.
  ///
  /// **Op bytes begrensd en niet op aantal, en de oudst GEBRUIKTE valt eruit.** Eerst stonden hier
  /// tweehonderd plekken met "de eerst ingevoegde eruit". Bij 544 hoezen die in vaste volgorde
  /// langskomen is dat het slechtste geval dat er bestaat: aan het begin van de tweede ronde zitten
  /// hoes 345 tot 544 erin, mist het verzoek om hoes 1, en gooit die precies de hoes eruit die zo
  /// aan de beurt is. Trefkans vrijwel nul, en "eenmalig rekenen" werd elke ronde opnieuw rekenen.
  ///
  /// Tellen op items klopte ook niet: bij `?w=2048` is een item een veelvoud van de 120 KB waar de
  /// rekensom op stond.
  ///
  /// **De grens moet BOVEN de werkverzameling liggen, anders is LRU net zo slecht als FIFO.** Dat
  /// is precies wat er met 48 MiB gebeurde: de verkleinde bibliotheek is 55,4 MiB, dus paste 87
  /// procent erin, en bij een vaste doorloopvolgorde gooit elke misser de hoes eruit die zo aan de
  /// beurt is. Nagebouwd met 43 sleutels van samen 56,6 MiB: tweede ronde nul treffers, 43 missers,
  /// drieënveertig seconden opnieuw rekenen. Zesennegentig is bijna tweemaal de 55,4 MiB die geteld
  /// is — ruimte voor een bibliotheek die groeit en voor een tweede formaat ernaast.
  ///
  /// Het gaat om geheugen dat er in zekere zin al is: `catalog.artwork` geeft de hoes uit de
  /// catalogus, en die 172,4 MiB aan originelen staat sowieso in het geheugen van de pc-app.
  final _kleineHoezen = <String, Uint8List?>{};
  var _kleineHoezenBytes = 0;
  static const _kleineHoezenMaxBytes = 96 * 1024 * 1024;

  /// Wat een plek in de cache minstens weegt.
  ///
  /// **Anders is een leeg antwoord onsterfelijk.** Een hoes die niet kleiner wordt levert null op,
  /// en `null?.length ?? 0` is nul: zulke plekken kwamen nooit in het vizier van de uitwerplus. Bij
  /// het huidige gebruik zijn het er acht en merkt niemand het, maar `?w=` staat 1921 waarden toe —
  /// wie er een tweede formaat bij zet vermenigvuldigt dat meteen, en dan is de grens geen grens.
  static const _kleineHoesMinBytes = 64 * 1024;

  /// Wat er NU berekend wordt, op sleutel. Twee toestellen die tegelijk synchroniseren vroegen
  /// anders elke hoes dubbel op en zetten twee volledige verkleiningen in dezelfde rij.
  final _hoesBezig = <String, Future<Uint8List?>>{};

  static int _weegt(Uint8List? w) =>
      (w?.length ?? 0) < _kleineHoesMinBytes ? _kleineHoesMinBytes : w!.length;

  Future<Uint8List?> _kleineHoes(String sleutel, Uint8List bron, int plafond) {
    if (_kleineHoezen.containsKey(sleutel)) {
      // Opnieuw invoegen, zodat de volgorde van de map de volgorde van GEBRUIK is.
      final w = _kleineHoezen.remove(sleutel);
      _kleineHoezen[sleutel] = w;
      return Future.value(w);
    }
    final loopt = _hoesBezig[sleutel];
    if (loopt != null) return loopt;
    final werk = verkleindeHoesBuitenDeTekendraad(bron, plafond).then((klein) {
      // **Ook een leeg antwoord wordt onthouden.** Een hoes die niet kleiner wordt gaf anders bij
      // elk volgend verzoek opnieuw een volledige decode plus hercodering, voor altijd.
      _kleineHoezen[sleutel] = klein;
      _kleineHoezenBytes += _weegt(klein);
      while (_kleineHoezenBytes > _kleineHoezenMaxBytes && _kleineHoezen.length > 1) {
        final oudste = _kleineHoezen.keys.first;
        _kleineHoezenBytes -= _weegt(_kleineHoezen.remove(oudste));
      }
      return klein;
    });
    _hoesBezig[sleutel] = werk;
    // Een BLOKlichaam en geen pijl: met een pijl geeft de opruimer terug wat `remove` teruggeeft, en
    // dat is op een map van futures de future zelf. Zie `lan/transcode.dart` voor de keer dat dat
    // een wachter voor altijd liet wachten.
    return werk.whenComplete(() {
      _hoesBezig.remove(sleutel);
    });
  }

  /// De foto van een artiest (artiestfoto_kast.dart): ophalen in de maat van het scherm (`?w=`), of doorsturen vanaf een
  /// toestel. De sleutel is de hash van zijn adres, en de pc haalt zelf alleen op wat hier gekozen is: geen doorgeefluik voor
  /// elk adres op het internet.
  Future<void> _artiestFoto(HttpRequest req) async {
    final hash = req.uri.pathSegments.last;
    final kast = library.fotoKast();
    if (!FotoKast.geldigeHash(hash)) {
      return _json(req.response, {'error': 'Ongeldige foto.'}, status: HttpStatus.badRequest);
    }
    if (req.method == 'POST') {
      final teVeel = _quotum(req, kQuotumFotos);
      if (teVeel != null) return _teVeel(req, teVeel);
      if (req.contentLength > kFotoHoogstensBytes) return _teGroot(req, kFotoHoogstensBytes);
      final bytes = BytesBuilder(copy: false);
      await for (final stuk in req) {
        bytes.add(stuk);
        if (bytes.length > kFotoHoogstensBytes) return _teGroot(req, kFotoHoogstensBytes);
      }
      final nee = await kast.bewaar(hash, bytes.takeBytes());
      return _json(req.response, nee == null ? {'ok': true} : {'error': nee},
          status: nee == null ? HttpStatus.ok : HttpStatus.badRequest);
    }
    if (!await kast.heeft(hash)) {
      final adres = library.gekozenFotoAdres(hash);
      if (adres != null) await kast.haal(adres);
    }
    final w = int.tryParse(req.uri.queryParameters['w'] ?? '');
    final bytes = w == null || w < 64 ? await kast.lees(hash) : await kast.opMaat(hash, w);
    final res = req.response;
    if (bytes == null) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    res.headers
      ..set(HttpHeaders.contentTypeHeader, _imageType(bytes))
      // Dezelfde sleutel is voor altijd dezelfde foto.
      ..set(HttpHeaders.cacheControlHeader, 'private, max-age=31536000, immutable');
    res.headers.contentLength = bytes.length;
    if (req.method != 'HEAD') {
      res.add(bytes);
      _telVerzonden(res, Verkeerssoort.hoezen, bytes.length);
    }
    return res.close();
  }

  Future<void> _art(HttpRequest req) async {
    final ref = Uri.decodeComponent(req.uri.pathSegments.last);
    var bytes = catalog.artwork(ref);
    final res = req.response;
    if (bytes == null || bytes.isEmpty) {
      // Not an error: a cover the enricher hasn't reached yet simply isn't there, and the client
      // shows its placeholder.
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    // Een merkteken van de bytes die hier NU liggen, en niet van wat de eigenaar bewust gekozen
    // heeft.
    //
    // **Waarom dat verschil ertoe doet.** `AlbumDto.artTag` is er alleen voor een bewuste keuze —
    // met opzet, want die reist in de vingerafdruk van de catalogus mee en zou anders bij het
    // verrijken van een verse bibliotheek honderden keren gaan bewegen. Maar daardoor kon een
    // toestel niet nagaan of de hoes die het al maanden in zijn cache heeft nog steeds is wat de pc
    // toont: zonder bewuste keuze is er niets om tegenaan te houden. Zo hielden de Mac en de pc
    // hardnekkig twee verschillende hoezen van hetzelfde album vast.
    //
    // Hier kost het niets: dit is één antwoord op één verzoek, geen veld dat elke catalogus naar elk
    // toestel duwt. Het toestel kan met `If-None-Match` in één goedkope 304 te horen krijgen dat het
    // gelijk had — en anders krijgt het meteen de juiste bytes.
    final merk = CoverEnricher.hoesMerk(bytes);

    // **`?w=` — een plafond in pixels.** Zie `verkleindeHoes` in `artwork.dart` voor de meting die
    // hierachter zit: 544 albums, 541 hoezen van samen 172,4 MiB, met een staart tot 14,7 MiB, naar
    // een tegel van 390 pixels. Wie geen plafond meegeeft krijgt onveranderd wat hij altijd al
    // kreeg — een oudere app, de pc zelf, en elk toestel dat het origineel wil.
    //
    // Het merkteken telt het plafond MEE. Zonder dat zou een toestel dat de volle hoes al in zijn
    // cache heeft een 304 krijgen op een verzoek om de kleine, en dus voor altijd de grote houden.
    final gevraagd = int.tryParse(req.uri.queryParameters['w'] ?? '');
    var plafond = gevraagd != null && gevraagd >= 128
        ? (gevraagd > 2048 ? 2048 : gevraagd)
        : null;
    // Van buiten telt alleen een verkleining die nog niet klaarligt, en een geraakt plafond geeft het
    // origineel (met zijn eigen merkteken, zodat het toestel later alsnog de kleine vraagt).
    if (plafond != null &&
        _ingangVan[req] == Ingang.tlsBuiten &&
        !_kleineHoezen.containsKey('$ref|$plafond|$merk') &&
        !_hoesBezig.containsKey('$ref|$plafond|$merk') &&
        _quotum(req, kQuotumHoezen) != null) {
      plafond = null;
    }
    final etag = plafond == null ? '"$merk"' : '"$merk-w$plafond"';

    // **De 304 gaat VOOR het verkleinen, en dat is geen microseconde-werk.** Het merkteken hangt aan
    // de bron en aan het plafond, en die zijn hier allebei al bekend — er is niets uit de verkleinde
    // bytes voor nodig. Stond dit erna, dan betaalde de pc voor elk leeg antwoord een volledige
    // decode plus hercodering: een telefoon die opstart vraagt elke hoes na, dat zijn 544 lege 304's,
    // en dat was gemeten 292 ms per stuk in plaats van 2.
    final heeft = req.headers.value(HttpHeaders.ifNoneMatchHeader);
    // Werd de hoes intussen alleen scherper, en was ze al groot genoeg voor dit plafond, dan ligt daar al hetzelfde beeld
    // (hoes_scherper.dart). Zonder dit haalde elk toestel honderden tegels opnieuw, ook over mobiele data.
    bool zelfdeTegel() =>
        plafond != null &&
        heeft != null &&
        heeft.endsWith('-w$plafond"') &&
        (HoesScherper.maatVan(merk, hoesMerkZonderPlafond(heeft.replaceAll('"', ''))!) ?? 0) >= plafond;
    if (heeft == etag || zelfdeTegel()) {
      res.statusCode = HttpStatus.notModified;
      res.headers.set(HttpHeaders.etagHeader, etag);
      return res.close();
    }

    if (plafond != null) {
      final klein = await _kleineHoes('$ref|$plafond|$merk', bytes, plafond);
      if (klein != null) bytes = klein;
    }

    res.statusCode = HttpStatus.ok;
    res.headers
      ..set(HttpHeaders.contentTypeHeader, _imageType(bytes))
      ..set(HttpHeaders.etagHeader, etag)
      // `must-revalidate` en geen uur meer: een tussenliggende cache die dit een uur vasthoudt zou
      // precies de vraag onbeantwoord laten die we hierboven stellen.
      ..set(HttpHeaders.cacheControlHeader, 'private, max-age=0, must-revalidate');
    res.headers.contentLength = bytes.length;
    if (req.method != 'HEAD') {
      res.add(bytes);
      _telVerzonden(res, Verkeerssoort.hoezen, bytes.length);
    }
    return res.close();
  }

  /// [status] is a parameter and not always 200 because it used to be hardcoded here, which
  /// quietly turned every error body into a successful empty answer: a client asking a PC that
  /// cannot search got `{"error": "..."}` with a 200, read no results in it, and showed "niets
  /// gevonden" instead of the reason.
  /// Een JSON-antwoord, met de statuscode die de aanroeper wil.
  ///
  /// **[status] is bewust nullable, en dat is een reparatie.** Hier stond
  /// `{int status = HttpStatus.ok}` met een onvoorwaardelijke `res.statusCode = status`. Wie de code
  /// ERVOOR zette — en dat deden zes plekken in dit bestand — zag hem stil op 200 terugvallen. Op
  /// 16-09-2026 kwam Saber daardoor zijn telefoon niet meer binnen: `/pair-cloud` antwoordde
  ///
  ///     HTTP 200  {"error":"Je pc is niet ingelogd. Log op de pc in met hetzelfde account."}
  ///
  /// terwijl er in de code `statusCode = HttpStatus.forbidden` boven stond. De telefoon zag een
  /// GESLAAGD antwoord zonder sleutel erin en zei *"De pc gaf geen sleutel terug"* — een zin die
  /// nergens heen wijst, terwijl de pc precies verteld had wat eraan scheelde.
  ///
  /// Niets meegeven laat de code staan die er al stond; dat kan geen enkele weigering meer
  /// wegpoetsen. De zes plekken hieronder geven hem nu expliciet mee.
  Future<void> _json(HttpResponse res, Object body, {int? status}) async {
    var bytes = utf8.encode(jsonEncode(body));
    if (status != null) res.statusCode = status;
    res.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    if (bytes.length >= _inpakkenVanaf && (_magInpakken[res] ?? false)) {
      bytes = Uint8List.fromList(gzip.encode(bytes));
      res.headers
        ..set(HttpHeaders.contentEncodingHeader, 'gzip')
        ..set(HttpHeaders.varyHeader, HttpHeaders.acceptEncodingHeader);
    }
    res.headers.contentLength = bytes.length;
    res.add(bytes);
    _telVerzonden(res, soortVanPad(_padVan[res] ?? '', vanDePc: true), bytes.length);
    return res.close();
  }

  /// Covers come from tags and from the web, so they are whatever the source was. Sniff the magic
  /// bytes rather than assume JPEG — a PNG served as JPEG renders as nothing on some clients.
  static String _imageType(List<int> b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'image/gif';
    if (b.length > 11 && b[8] == 0x57 && b[9] == 0x45) return 'image/webp';
    return 'image/jpeg';
  }

  /// The URLs to hand to the other devices, best first.
  Future<List<String>> addresses() async =>
      [for (final ip in await lanAddresses()) 'http://$ip:$port'];
}

/// Hoeveel items van een meegestuurd verplaatsplan NIET exact zijn wat deze pc zelf zou doen.
///
/// Een item zonder eigen tegenhanger telt als afwijkend; `to` en `fate` moeten allebei gelijk zijn.
/// Apart en openbaar zodat de toets de regel zelf kan raken, naast de route.
@visibleForTesting
int approvedAfwijkend(List<MovePlan> approved, Map<String, MovePlan> eigen) {
  var n = 0;
  for (final p in approved) {
    final e = eigen[p.track.path];
    if (e == null || e.to != p.to || e.fate != p.fate) n++;
  }
  return n;
}

/// A fresh access token. Generated once and kept, so a device stays paired across restarts.
String generateLanToken() {
  final rnd = Random.secure();
  return List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
