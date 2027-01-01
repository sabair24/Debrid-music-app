import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../audioformaten.dart' show alsFlacVersturen;
import '../dsp.dart' show VolumeStand, luidheidVoorStand, metEq, speakerSleutel;
import '../dsp_winkel.dart';
import '../luidheid.dart' show kNulDrempel, metGelijk;
import '../models.dart';
import '../schudvolgorde.dart' show telMeeAlsGespeeld;
import '../warm_log.dart';
import 'catalog.dart';
import 'dtos.dart';
import 'google_cast.dart';
import 'kef.dart';
import 'net.dart';
import 'speaker_klok.dart';
import 'speaker_volger.dart';
import 'transcode.dart';
import 'upnp.dart';
import 'zones.dart' show SpeakerStand, plekVoorNummer;

/// The Shield running the DebridMusic TV app.
///
/// Not a UPnP renderer — it takes a plain POST and hands the URL to ExoPlayer, which is the whole
/// reason to send music there rather than to a speaker: bit-perfect FLAC out of the HDMI, with no
/// ceiling on sample rate.
class ShieldTarget {
  const ShieldTarget({required this.host, required this.name});

  final String host;
  final String name;

  /// 8124, not 8123 — the Debrid **Media** app already listens on 8123 on the same Shield.
  static const port = 8124;

  String get id => 'shield:$host';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'model': 'Android TV',
        'manufacturer': 'DebridMusic',
        'kind': 'shield',
        'maxSampleRate': 0,
      };
}

/// The subnets to sweep for a television, from every address this machine has.
///
/// De-duplicated: two addresses on one subnet is one subnet. A plain function so the rule can be
/// stated in a test — the bug this exists for raises nothing and logs nothing, it just returns an
/// empty list as confidently as a correct search would.
Set<String> sweepPrefixes(Iterable<String> addresses) =>
    {for (final a in addresses) a.split('.').take(3).join('.')};

/// Ask one host whether the music receiver is listening, and what it calls itself.
///
/// Null for anything that is not ours: a closed port, some other web server, or the Debrid **Media**
/// app — which lives on the same television and answers the same shape one port down. Offering that
/// as a speaker would start a video player when somebody picked a place to listen.
Future<String?> probeShield(String host, {int port = ShieldTarget.port}) async {
  final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 600);
  try {
    final request = await client.getUrl(Uri.parse('http://$host:$port/ping'));
    final response = await request.close().timeout(const Duration(milliseconds: 900));
    if (response.statusCode != 200) return null;
    final body = await response.transform(utf8.decoder).join();
    if (!body.contains('debridmusic')) return null;
    // The receiver says what the television calls itself. Use it — "Woonkamer" is what the speaker
    // list should read; an address is what you fall back to, not what you show.
    try {
      final name = (jsonDecode(body) as Map)['name'];
      if (name is String && name.trim().isNotEmpty) return name.trim();
    } catch (_) {/* not JSON we understand; the address still identifies it */}
    return 'Shield ($host)';
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Is de MUZIEK een nummer opgeschoven, of alleen de boekhouding van de speaker?
///
/// Een losse functie omdat dit de regel is waar het casten twee keer op stukliep, en een regel die je in
/// een test kunt uitschrijven is een regel die je kunt controleren. Hij wordt pas gesteld als de speaker
/// de volgende-URL al in TrackURI meldt; de vraag hier is of dat ergens op slaat.
///
/// [top] is de hoogste positie die op het huidige nummer gezien is, [positie] wat de speaker nu meldt,
/// [gespeeld] hoe lang geleden dit nummer geopend werd, [lengte] hoe lang het duurt (null = onbekend).
///
/// Twee wegen, want niet elke speaker meldt hetzelfde:
///
/// * **De positie viel terug.** Het echte bewijs. Een speaker die aan een nieuw nummer begint telt weer
///   vanaf nul; zolang zijn klok dóórloopt speelt hetzelfde nummer nog, wat hij verder ook beweert.
/// * **De klok van hier.** Alleen voor speakers die geen bruikbare positie geven. Zwakker -- pauzeren
///   telt gewoon door -- maar het is dan de enige weg die nog open staat.
///
/// [terugval] staat ruim boven het geruis van een embedded klok en ruim onder de lengte van zelfs een kort
/// nummer. Ruim mag: bij de valse melding is de terugval niet klein maar negatief, want de positie stijgt.
({bool ja, String reden}) muziekIsGewisseld({
  required Duration top,
  required Duration gespeeld,
  Duration? positie,
  Duration? lengte,
  Duration terugval = const Duration(seconds: 10),
  Duration speling = const Duration(seconds: 15),
}) {
  // "Meldt deze speaker een positie?" is niet hetzelfde als "staat de positie hoog?". Op die twee door
  // elkaar te halen ging een eerdere versie hiervan alsnog de mist in: vlak na het begin van een nummer
  // staat de klok laag, en dan zou de klokweg het overnemen en meteen ja zeggen.
  if (positie != null && !(positie == Duration.zero && top == Duration.zero)) {
    if (top >= positie + terugval) {
      return (ja: true, reden: 'positie viel terug ${top.inSeconds}s → ${positie.inSeconds}s');
    }
    return (ja: false, reden: 'positie loopt door (top ${top.inSeconds}s, nu ${positie.inSeconds}s)');
  }
  if (lengte == null || lengte <= Duration.zero) {
    return (ja: true, reden: 'geen positie én geen lengte om aan te toetsen');
  }
  if (gespeeld >= lengte - speling) {
    return (ja: true, reden: 'geen positie, maar ${gespeeld.inSeconds}s van ${lengte.inSeconds}s om');
  }
  return (ja: false, reden: 'geen positie, pas ${gespeeld.inSeconds}s van ${lengte.inSeconds}s gespeeld');
}

/// Herhalen zoals het over de lijn gaat ('off', 'all', 'one'), uit wat er binnenkwam: al het andere is uit.
String herhaalStand(Object? s) => s == 'one' || s == 'all' ? s as String : 'off';

/// De plek die na [index] speelt in een rij van [lengte], zoals een toestel verdergaat (`PlayerStore.next`, en zones.dart
/// `volgendInRij`): bij 'one' dezelfde, aan het eind bij 'all' weer de eerste, anders null. Een [radio] herhaalt niet:
/// die vult zelf aan.
int? volgendeIndex(int index, int lengte, {String herhaal = 'off', bool radio = false}) {
  if (lengte <= 0 || index < 0 || index >= lengte) return null;
  if (!radio && herhaal == 'one') return index;
  if (index + 1 < lengte) return index + 1;
  return !radio && herhaal == 'all' ? 0 : null;
}

/// [id] achteraan [rij] zetten als het daar nog komt, na het volgende nummer (vanaf [index] + 2). Null als er niets
/// verschoof.
///
/// Niet het volgende nummer zelf: dat heeft de speaker al (SetNextAVTransportURI, voor de naadloze overgang), en het
/// daar weghalen zou de rij en wat er klinkt uit elkaar trekken. Voor de shuffles die rekening houden met elkaar
/// (Saber, 31-10-2026): opent [id] op een ander toestel, dan klinkt het hier niet straks nog eens.
List<String>? naarAchterIds(List<String> rij, int index, String id) {
  final van = index + 2;
  if (van >= rij.length - 1) return null;
  final blijft = <String>[], achteraan = <String>[];
  for (var i = van; i < rij.length; i++) {
    (rij[i] == id ? achteraan : blijft).add(rij[i]);
  }
  if (achteraan.isEmpty || blijft.isEmpty) return null;
  final uit = [...rij.take(van), ...blijft, ...achteraan];
  for (var i = van; i < rij.length; i++) {
    if (uit[i] != rij[i]) return uit;
  }
  return null;
}

/// Sends music to a speaker or the TV, and keeps it going.
///
/// The PC does this, not the iPad. Three reasons, in order of how much they matter:
/// the audio then goes straight from here to the speaker instead of being relayed by whatever
/// you happened to tap on; one implementation serves every device in the house; and it sidesteps
/// Apple's multicast entitlement, which SSDP discovery from an iPad would otherwise need.
/// De lijst die naar de Shield gaat: per bekend nummer een adres, en PARALLEL daaraan de
/// luidheidsopgave voor dat adres (gelijk volume). Eén lus met één `continue`, zodat de twee lijsten
/// nooit uit de pas lopen als een nummer niet (meer) in de catalogus staat. Puur, zodat een toets het
/// kan nalopen zonder Shield.
({List<String> urls, List<Map<String, dynamic>?> luidheid}) shieldLijst({
  required List<String> trackIds,
  required List<Track?> tracks,
  required String Function(String id, Track t) adres,
  Map<String, dynamic>? Function(Track t, List<Track> rij, int plek)? opgave,
}) {
  final rij = [for (final t in tracks) if (t != null) t];
  final urls = <String>[];
  final luidheid = <Map<String, dynamic>?>[];
  for (var i = 0; i < trackIds.length && i < tracks.length; i++) {
    final track = tracks[i];
    if (track == null) continue;
    urls.add(adres(trackIds[i], track));
    luidheid.add(opgave?.call(track, rij, urls.length - 1));
  }
  return (urls: urls, luidheid: luidheid);
}

/// Zo lang wacht een speaker die een nummer niet aannam, voor hij het nog één keer krijgt (zie `_openCurrent`).
const kOpnieuwOpenen = Duration(seconds: 1);

/// Waar een bewaarde sessie verdergaat na een herstart ([CastManager.herstelSessies]): de bewaarde plek als de speaker
/// daar nog staat, anders waar hij nu wel staat in de rij, en null als hij iets speelt wat niet in de rij staat.
int? herstelPlek(List<String> rij, int bewaard, String? speeltId) {
  if (speeltId == null) return null;
  if (bewaard >= 0 && bewaard < rij.length && rij[bewaard] == speeltId) return bewaard;
  final i = rij.indexOf(speeltId);
  return i < 0 ? null : i;
}

/// Hoe dicht bij het einde (ms, volgens de speaker) de pc een KEF vaker gaat vragen of hij klaar is ([kEindTik]).
///
/// **Waarom.** Een KEF zet geen volgend nummer klaar: hij stopt, en de pc opent het volgende. Om de seconde vragen gaf
/// 0,15–1,15 s stilte tussen twee nummers, elke wissel anders (gemeten 28-11-2026) — en wie meespeelt, kon dat niet
/// voorspellen: de Shield sprong aan het begin van bijna elk nummer terug (Saber: "In begin van de liedjes verspringt
/// het"). De plek van een KEF is tot een seconde oud ([KefApi.plekMs]): daarom ruim 2,5 s.
const kEindInZicht = Duration(milliseconds: 2500);

/// Hoe vaak de pc een KEF vlak voor het einde vraagt of hij klaar is ([kEindInZicht]). Drie vragen van ~10 ms.
const kEindTik = Duration(milliseconds: 100);

/// Zo lang na een gemiste zoekronde telt een volgende niet als een tweede: wie de speakerlijst een paar keer kort na elkaar
/// opent, zoekt telkens opnieuw, en een speaker die even niet antwoordt was dan alsnog weg.
const kZelfdeRonde = Duration(minutes: 1);

/// Welke speakers er zijn na een zoekronde: wie antwoordde, en wie er één ronde niet was. Pas wie twee rondes na elkaar niet
/// antwoordt, gaat uit de lijst.
///
/// **Waarom (24-12-2026).** De lijst werd elke tien minuten vervangen door wie die ene ronde antwoordde. Hal, Kantoor en de
/// Sonos Move waren zo elk vijf tot tien minuten weg uit de zones, terwijl ze aan stonden.
///
/// [eigenWeg]: gevonden via UPnP of de KEF-API; [casts]: via Google Cast. Een KEF of Sonos die ook Cast spreekt, staat er al
/// via zijn eigen weg (ook als die hem deze ronde miste): niet nog eens als Cast-speaker. [gemist]: wie de vorige ronde niet
/// antwoordde, en wanneer.
({Map<String, Renderer> speakers, Map<String, int> gemist}) speakersNaRonde(
    Map<String, Renderer> vorige, Map<String, int> gemist,
    {required List<Renderer> eigenWeg, required List<Renderer> casts, required int nuUs}) {
  final gevonden = {for (final r in [...eigenWeg, ...casts]) r.id};
  final stil = <String, int>{};
  final blijft = <Renderer>[];
  for (final r in vorige.values) {
    if (gevonden.contains(r.id)) continue;
    final sinds = gemist[r.id];
    if (sinds != null && nuUs - sinds >= kZelfdeRonde.inMicroseconds) continue;
    stil[r.id] = sinds ?? nuUs;
    blijft.add(r);
  }
  final hosts = {
    for (final r in eigenWeg) r.host,
    for (final r in blijft)
      if (!isCast(r)) r.host,
  };
  return (
    speakers: {
      for (final r in blijft) r.id: r,
      for (final r in eigenWeg) r.id: r,
      for (final c in casts)
        if (!hosts.contains(c.host) || castAdres(c).poort != 8009) c.id: c,
    },
    gemist: stil,
  );
}

class CastManager {
  CastManager({
    required this.catalog,
    required this.token,
    required this.port,
    UpnpControlPoint? upnp,
    Transcoder? transcoder,
    String? logPath,
    @visibleForTesting this.startGrace = const Duration(seconds: 8),
    @visibleForTesting int Function()? klokUs,
    @visibleForTesting this.spoelNa = const Duration(seconds: 3),
    @visibleForTesting this.spoelEerst = const Duration(milliseconds: 600),
    @visibleForTesting this.spoelNakijken = const Duration(milliseconds: 1200),
    @visibleForTesting Future<String?> Function(String host)? adresVoor,
    @visibleForTesting this.toeval,
    @visibleForTesting KefBediening? kef,
    @visibleForTesting Future<List<Renderer>> Function()? zoekKef,
    @visibleForTesting CastBediening? cast,
    @visibleForTesting Future<List<Renderer>> Function()? zoekCast,
    @visibleForTesting Future<List<ShieldTarget>> Function()? zoekShields,
    this.sessiePad,
  })  : _upnp = upnp ?? UpnpControlPoint(),
        _kef = kef ?? KefBediening(),
        _zoekKef = zoekKef ?? zoekKefs,
        _cast = cast ?? CastBediening(),
        _zoekCast = zoekCast ?? zoekCasts,
        _zoekShields = zoekShields,
        _transcoder = transcoder ?? Transcoder(),
        _klokUs = klokUs ?? (() => DateTime.now().microsecondsSinceEpoch),
        _adresVoor = adresVoor ?? lanAddressFor,
        _log = logPath == null ? null : WarmLog(logPath);

  /// De klok van de pc (µs) — dezelfde als die van `/api/tijd`, waar elk toestel zijn klok op ijkt.
  final int Function() _klokUs;

  /// Het adres van deze pc zoals [host] het ziet (een toets geeft er een vast adres voor: het netwerk
  /// aflopen is echte IO, en die loopt niet in een stilgezette klok).
  final Future<String?> Function(String host) _adresVoor;

  /// Het toeval van de speakerklok (een toets geeft een vast zaad).
  final Random? toeval;

  /// Hoe lang na het terugzetten (tussendoor, een andere versie, verder na een pauze die stopte) de pc spoelt: een Sonos
  /// negeert een Seek tijdens het laden.
  final Duration spoelNa;

  /// Hoe lang na het starten [play] met `vanafMs` de pc de eerste keer spoelt, en hoe lang daarna hij nakijkt of de
  /// speaker er staat ([_spoelNaStart]).
  final Duration spoelEerst, spoelNakijken;

  final LanCatalog catalog;
  final UpnpControlPoint _upnp;

  /// De KEF via zijn eigen API (zie `kef.dart`): dezelfde handelingen als [_upnp], in die vorm.
  final KefBediening _kef;
  final Future<List<Renderer>> Function() _zoekKef;

  /// De Nest Minis en groepen uit Google Home via Google Cast (zie `google_cast.dart`), in dezelfde vorm.
  final CastBediening _cast;
  final Future<List<Renderer>> Function() _zoekCast;

  /// Voor een toets: de Shields zonder het netwerk af te lopen. Anders [_findShields].
  final Future<List<ShieldTarget>> Function()? _zoekShields;

  /// Wie [r] bedient: Google Cast, de KEF-API of UPnP.
  UpnpControlPoint _voor(Renderer r) => isCast(r) ? _cast : (isKef(r) ? _kef : _upnp);

  /// Een speaker die zijn plek zelf bijhoudt en die we om de seconde vragen (KEF, Cast), in plaats van om de vijf.
  bool _snelVragen(Renderer r) => isKef(r) || isCast(r);
  final Transcoder _transcoder;
  final int port;
  String token;

  /// Waarom de speaker stil bleef, als hij stil bleef.
  ///
  /// Casten faalt bij uitstek zonder klap: de app zet een album op het scherm, de speaker haalt het
  /// bestand op, kan er niets mee, en zwijgt. Tot nu toe stond er in de hele castlaag geen enkel
  /// foutveld — de app KON het je dus niet vertellen, en het enige spoor was `cast.log` op de pc.
  /// Deze reis mee in de status, zodat de speakerkiezer het gewoon kan zeggen.
  String? probleem;

  /// Wat er tussen de app en de speaker gebeurt, in `cast.log` naast de andere staatbestanden.
  ///
  /// Bestaat omdat casten precies het soort fout heeft waar redeneren op stukloopt: alles speelt door,
  /// niets klapt, er verschijnt geen melding -- alleen staat er een ander album op het scherm dan er
  /// klinkt. Van buitenaf is dat één symptoom voor een handvol oorzaken, en een release-build slikt
  /// [debugPrint]. Twee reparaties zijn zo op een vermoeden gemikt.
  ///
  /// Wat hier in gaat is de WAARNEMING, niet het oordeel: welke URI de speaker meldt, waar de positie
  /// staat, wat de sessie denkt. Dan is achteraf te zien of een regel goed besliste op slechte feiten of
  /// andersom.
  final WarmLog? _log;

  Map<String, Renderer> _renderers = {};

  /// Wie de laatste zoekronde niet antwoordde, en wanneer dat was (µs, [_klokUs]) — zie [speakersNaRonde].
  Map<String, int> _gemist = {};
  List<ShieldTarget> _shields = [];

  /// De sessies, per speaker (zones, 21-10-2026: elke speaker is een eigen zone, en twee speakers kunnen
  /// tegelijk iets anders spelen). Elk met zijn eigen tijdklok en zijn eigen slot.
  ///
  /// **De oude speakerkeuze blijft één speaker tegelijk.** Wie in het speakerblad een andere speaker
  /// kiest, laat de vorige ophouden met doorschuiven, zoals altijd ([play] zonder `alsZone`). Alleen een
  /// zone (`/api/zone/cmd`) krijgt een sessie die naast de andere doorloopt.
  final Map<String, _Session> _sessies = {};

  /// Er veranderde iets aan wat de speaker doet (of er is geen sessie meer). Voor de zonelijst.
  void Function()? bijStand;

  /// Speakers waarmee toestellen meespelen (groeperen, stap 3.3, Saber 21-10-2026: "pc + Sonos ongeveer,
  /// met een schuif"). Die krijgen een [SpeakerKlok], ook als hun sessie pas later begint.
  final Set<String> _klokGewenst = {};

  /// Speakers die via de pc met een speaker van een ander merk meespelen (speaker_volger.dart), per volger-id.
  final Map<String, _Volger> _volgers = {};
  Timer? _volgTik;

  /// Hoe vaak de volgers bijgezet worden. Een toets zet hem op een uur, om te zien wat de rest zonder de ronde doet.
  @visibleForTesting
  Duration volgElke = const Duration(milliseconds: 500);

  /// Hoe lang na een pauze de pc nakijkt of ze aankwam ([_houdPauze]). Een toets zet hem korter.
  @visibleForTesting
  Duration pauzeNakijken = kPauzeNakijken;

  /// De schuif per volger (ms; positief = hij later), uit de zones. Zonder: 0.
  int Function(String speakerId)? volgVertraging;

  /// Waar een speaker met meespelers is, veranderde: de server stuurt ze een nieuw anker ([ankerVan]).
  void Function(String speakerId)? bijAnker;

  /// Een nummer begon op een speaker die als zone speelt: [trackId] (het id in de rij) op [speakerId]. main.dart meldt
  /// het aan de gedeelde staat, net als op een toestel (`opened`), zodat elke shuffle het drie dagen achteraan houdt.
  void Function(String trackId, String speakerId)? bijGeopend;

  /// Een nummer is op een speaker die als zone speelt werkelijk beluisterd ([telMeeAlsGespeeld], zoals op een toestel): één keer
  /// per beurt. main.dart telt het als `played`. Saber, 23-12-2026: speakers tellen volledig mee — tot dan telde de KEF, de Move
  /// en de Nest Mini alleen als "geopend".
  void Function(String trackId, String speakerId)? bijGehoord;

  /// De luistertijd op [s] tot deze melding: zoveel als de plek opschoof, en nooit meer dan de klok (plus een seconde, want een
  /// Sonos meldt hele seconden). Zo telt spoelen niet als luisteren, en pauze ook niet.
  void _telLuistertijd(_Session s, Duration? positie, bool nieuw) {
    final nu = _klokUs();
    final vorigeUs = s.telUs, vorige = s.telPlek;
    if (nieuw) {
      s
        ..geluisterd = Duration.zero
        ..geteld = false
        ..telPlek = positie ?? Duration.zero
        ..telUs = nu;
      return;
    }
    if (positie == null) return;
    s
      ..telPlek = positie
      ..telUs = nu;
    if (vorigeUs == null || vorige == null) return;
    final stap = positie - vorige;
    if (stap <= Duration.zero) return;
    final hoogstens = Duration(microseconds: nu - vorigeUs) + const Duration(seconds: 1);
    s.geluisterd += stap < hoogstens ? stap : hoogstens;
    if (s.geteld) return;
    final id = s.queue.elementAtOrNull(s.index);
    if (id == null) return;
    final duur = (s.duur ?? Duration.zero) > Duration.zero ? s.duur : catalog.track(id)?.duration;
    if (!telMeeAlsGespeeld(geluisterd: s.geluisterd, duur: duur)) return;
    s.geteld = true;
    bijGehoord?.call(id, s.renderer.id);
  }

  /// [trackId] opende ergens anders: in elke geschudde zone-sessie (behalve op [behalve]) naar achteren, na het volgende
  /// nummer ([naarAchterIds]). Hoeveel sessies er iets verschoven.
  int schuifNaarAchteren(String trackId, {String? behalve}) {
    var n = 0;
    for (final s in _sessies.values) {
      if (!s.alsZone || !s.geschud || s.radio != null || s.renderer.id == behalve) continue;
      final uit = naarAchterIds(s.queue, s.index, trackId);
      if (uit == null) continue;
      s.queue = uit;
      n++;
    }
    if (n > 0) _bewaarSessies();
    return n;
  }

  /// Wat er met een radiosessie gebeurt (`speaker_radio.dart` volgt hem): de rij of de plek veranderde, hij
  /// staat droog, iemand wil verder (volgende op het laatste nummer), of de sessie is weg (een andere
  /// wachtrij nam de speaker over, of hij werd gestopt).
  Stream<({String id, bool wilVerder, bool weg})> get radioGebeurtenis => _radioGebeurtenis.stream;
  final _radioGebeurtenis = StreamController<({String id, bool wilVerder, bool weg})>.broadcast(sync: true);

  void _meldRadio(_Session s, {bool wilVerder = false, bool weg = false}) {
    if (s.radio == null || _radioGebeurtenis.isClosed) return;
    _radioGebeurtenis.add((id: s.renderer.id, wilVerder: wilVerder, weg: weg));
  }

  /// Staat de radiosessie op [id] droog (de rij is op, de radio vult hem nog aan)?
  bool isDroog(String id) => _sessies[id]?.droog ?? false;

  /// Volgt de pc de klok van speaker [id] omdat er toestellen meespelen ([volgKlok])?
  @visibleForTesting
  bool volgtKlok(String id) => _klokGewenst.contains(id);

  /// Toestellen spelen met speaker [id] mee ([aan]), of niet meer.
  void volgKlok(String id, bool aan) {
    if (aan) {
      _klokGewenst.add(id);
    } else {
      _klokGewenst.remove(id);
    }
    final s = _sessies[id];
    if (s != null) _zetKlok(s);
  }

  void _zetKlok(_Session s) {
    // Ook voor wie via de pc meespeelt: die volgt de plek van deze klok.
    final wil = _klokGewenst.contains(s.renderer.id) || _volgersVan(s.renderer.id).isNotEmpty;
    if (wil && s.klok == null) {
      _log?.line('klok aan voor ${s.renderer.name}');
      s.klok = SpeakerKlok(
        klokUs: _klokUs,
        toeval: toeval,
        // Een KEF werkt zijn plek bij op een eigen klokje (~1 s, blokjes van 48 ms): zie speaker_klok.dart.
        // Een Cast-speaker rekent zijn plek uit op het moment van de vraag, tot op de ms (google_cast.dart): vers, geen
        // blokjes, geen hele seconden.
        houdMs: isKef(s.renderer) ? 1150 : (isCast(s.renderer) ? 100 : 1000),
        korrelMs: isKef(s.renderer) ? 48 : 0,
        gericht: !isKef(s.renderer) && !isCast(s.renderer),
        vraag: () async => (await _voor(s.renderer).positionInfo(s.renderer))?.position?.inMilliseconds,
        bijVerandering: () {
          final p = s.klok?.plekNu;
          if (p != null && p.speelt) s.stilVoorKlok = null;
          // Niet via [_zie]: die voegt regels samen die alleen in getallen verschillen, en juist die getallen
          // (hoe smal de klok wordt) wil je bij een meting zien. Om de 5 s, en meteen bij een andere stand.
          final b = s.klok?.schatting.breedteUs;
          final stand = p == null ? '?' : (p.speelt ? 'speelt' : 'stil');
          final nu = DateTime.now().millisecondsSinceEpoch;
          if (stand != s.klokLogStand || nu - s.klokLogOp >= 5000) {
            s.klokLogStand = stand;
            s.klokLogOp = nu;
            _log?.line('klok ${s.renderer.name}: ${p == null ? '?' : p.speelt ? 'speelt op ${p.positieMs} ms' : 'stil'}'
                '${b == null ? '' : ' ±${(b / 2000).toStringAsFixed(1)} ms'}');
          }
          if (!s.aanloop) bijAnker?.call(s.renderer.id);
        },
        bijBreuk: () => unawaited(_naBreuk(s)),
      )..start();
    } else if (!wil && s.klok != null) {
      s.klok!.stop();
      s.klok = null;
      _log?.line('klok uit voor ${s.renderer.name}');
    }
  }

  /// De plek van [s] viel terug of sprong. Een nieuw nummer ziet de tijdklok pas binnen vijf seconden, en
  /// tot dan zou het anker het OUDE nummer noemen met de plek van het nieuwe: kijk dus meteen, en houd het
  /// anker zolang in.
  Future<void> _naBreuk(_Session s) async {
    if (s.wachtOpNummer) return;
    s.wachtOpNummer = true;
    try {
      for (var i = 0; i < 40 && s.advancing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await _maybeAdvance(s);
    } catch (_) {
      // Dan pakt de tijdklok het op.
    } finally {
      s.wachtOpNummer = false;
    }
    if (!s.aanloop) bijAnker?.call(s.renderer.id);
  }

  /// De wachtrij van [s] veranderde (hierna, achteraan, verplaatst, weg): wie meespeelt, krijgt hem meteen,
  /// niet pas bij de volgende nummerwissel.
  void _rijVeranderd(_Session s) {
    if (s.klok != null && !s.aanloop && !s.wachtOpNummer) bijAnker?.call(s.renderer.id);
  }

  /// De speaker gaat stilstaan op [ms] (een pauze, spoelen of een ander nummer vanaf hier): wie meespeelt,
  /// hoort het meteen en wacht daar tot de speaker weer speelt — in plaats van door te spelen tot de klok
  /// het merkt.
  void _meldStil(_Session s, int ms) {
    final klok = s.klok;
    if (klok == null) return;
    s.stilVoorKlok = ms;
    klok.verstoord();
    if (!s.aanloop) bijAnker?.call(s.renderer.id);
  }

  /// Waar speaker [id] is, voor wie meespeelt (stap 3.3, zie `samen.dart`): in de vorm van
  /// `SamenAnker.toJson`. Null als dat nu niet te zeggen is (geen klok, net een nieuw nummer, nog aan het
  /// laden).
  Map<String, dynamic>? ankerVan(String id) {
    final s = _sessies[id];
    final klok = s?.klok;
    if (s == null || klok == null || s.wachtOpNummer || s.aanloop) return null;
    final tid = s.queue.elementAtOrNull(s.index);
    if (tid == null) return null;
    final stil = s.stilVoorKlok;
    final plek = klok.plekNu ?? (stil == null ? null : (speelt: false, positieMs: stil));
    if (plek == null) return null;
    return {
      'groep': 'spk:$id',
      'trackId': tid,
      // De versie die de speaker echt speelt (een gekozen versie, of de standaard): de volger speelt dezelfde. Saber
      // wisselde op 27-11-2026 om 08:49 "Underneath Your Clothes" naar de cd; de Shield bleef op de vinylrip.
      'speelId': _speelId(s, s.index, tid),
      'rij': List.of(s.queue),
      'index': s.index,
      'positieMs': plek.positieMs,
      'pcMs': _klokUs() ~/ 1000,
      'speelt': plek.speelt,
      // Hoe zeker die plek is (ms, de halve breedte van de schatting): vlak na een wissel ±70, na een paar metingen ±5.
      // De volger springt pas precies als hij dat weet (samen.dart, [kSamenPreciesMs]).
      if (klok.schatting.breedteUs case final b?) 'onzekerMs': (b / 2000).round(),
    };
  }

  /// Wat elke speaker met een sessie het laatst zei — zonder hem iets te vragen: de tijdklok van vijf
  /// seconden en elke statusvraag houden het bij. Zie `zones.dart`.
  /// Is de rij op speaker [id] geschud (gestart met shuffle, of overgedragen van een zone met shuffle aan)?
  bool isGeschud(String id) => _sessies[id]?.geschud ?? false;

  /// Herhalen per speaker ('off', 'all', 'one'), zoals de herhaalknop van een toestel: het blijft staan bij een nieuwe
  /// rij, tot iemand het omzet ([zetHerhaal]) of een overdracht het meegeeft ([play]). Saber, 12-12-2026: "1 ja" op
  /// herhalen voor de KEF en de Move — tot dan zei een speaker "Dat kan nog niet op een speaker", en liet een overdracht
  /// het vallen (reeks X: van de pc met "alles herhalen" naar de KEF, en daar stond het uit).
  final Map<String, String> _herhaal = {};

  /// Wat speaker [id] herhaalt: 'off', 'all' of 'one'.
  String herhaalVan(String id) => _herhaal[id] ?? 'off';

  /// Herhalen op speaker [deviceId] omzetten ('off', 'all' of 'one'). Wat de speaker straks zelf speelt, hangt ervan af
  /// (hetzelfde nummer, het eerste na het laatste, of niets): dat zet [_armNext] opnieuw klaar.
  Future<void> zetHerhaal(String deviceId, String stand) async {
    final h = herhaalStand(stand);
    _herhaal[deviceId] = h;
    final s = _sessies[deviceId];
    _log?.line('herhalen op ${s?.renderer.name ?? _namen[deviceId] ?? deviceId}: $h');
    bijStand?.call();
    if (s == null) return;
    _bewaarSessies();
    await _armNext(s);
  }

  /// De plek die na het huidige nummer van [s] speelt ([volgendeIndex]), of null. Tussendoor (een kopie beluisteren)
  /// speelt één nummer en wacht dan op je keuze: daar geen herhalen.
  int? _volgendeIndex(_Session s) => volgendeIndex(s.index, s.queue.length,
      herhaal: _tussendoor.containsKey(s.renderer.id) ? 'off' : herhaalVan(s.renderer.id), radio: s.radio != null);

  /// [s] naar plek [naar] in zijn rij. Is dat het nummer dat al speelde (herhalen), dan begint het opnieuw: een nieuwe
  /// beurt ([_Session.beurt]), zodat wie meespeelt mee opnieuw begint ([_zag], [_volgerBijNummer]) en het einde nog eens
  /// bewaakt wordt ([_eindInZicht]).
  void _naar(_Session s, int naar) {
    if (naar == s.index) {
      s.beurt++;
      s.eindVoor = -1;
    }
    s.index = naar;
  }

  List<SpeakerStand> get laatsteStanden => [
        for (final sessie in _sessies.values) _standVan(sessie),
        // Wie via de pc meespeelt, staat in de groep van zijn leider (zones.dart): hier alleen voor zijn eigen volume.
        for (final v in _volgers.values)
          if (!_sessies.containsKey(v.renderer.id))
            (
              id: v.renderer.id,
              naam: v.renderer.name,
              trackId: v.trackId,
              index: 0,
              lengte: 0,
              speelt: v.trackId != null && !v.gepauzeerd,
              positieMs: 0,
              duurMs: 0,
              opMs: DateTime.now().millisecondsSinceEpoch,
              volume: v.volume ?? -1,
              radio: '',
            ),
      ];

  SpeakerStand _standVan(_Session s) {
    final tid = s.queue.elementAtOrNull(s.index);
    var duur = s.duur?.inMilliseconds ?? 0;
    if (duur <= 0 && tid != null) duur = catalog.track(tid)?.duration?.inMilliseconds ?? 0;
    return (
      id: s.renderer.id,
      naam: s.renderer.name,
      trackId: tid,
      index: s.index,
      lengte: s.queue.length,
      // Nog niets gehoord: net gestart, dus speelt hij (of gaat hij zo spelen).
      speelt: s.speelt ?? true,
      positieMs: s.positie?.inMilliseconds ?? 0,
      duurMs: duur,
      opMs: s.gezienOp ?? s.startedAt.millisecondsSinceEpoch,
      volume: s.volume ?? -1,
      radio: s.radio ?? '',
    );
  }

  /// De speakers die de pc op het netwerk kent (ook zonder sessie): als zone in de lijst, zodat je er
  /// muziek naartoe kunt sturen. Zie [zoekSpeakers].
  List<({String id, String naam, bool sonos})> get bekendeSpeakers => [
        for (final r in _renderers.values) (id: r.id, naam: r.name, sonos: r.isSonos && r.udn.isNotEmpty),
      ];

  Timer? _zoeker;
  Timer? _groepKijker;

  /// Hoe de Sonossen gegroepeerd zijn (stap 3.1, Saber 21-10-2026: "Sonos onderling"), in renderer-ids:
  /// per groep van meer dan één bekende speaker de leider en alle leden (de leider erbij). Gelezen bij het
  /// zoeken, om de minuut (de Sonos-app kan ze ook veranderen) en na elke wijziging hier.
  ///
  /// Wie via de pc meespeelt ([_volgers]), staat erbij in de groep van zijn leider.
  List<({String leider, List<String> leden})> get speakerGroepen {
    if (_volgers.isEmpty) return _groepen;
    final per = <String, List<String>>{};
    for (final v in _volgers.values) {
      (per[v.leider] ??= []).add(v.renderer.id);
    }
    return [
      for (final g in _groepen) (leider: g.leider, leden: [...g.leden, ...?per.remove(g.leider)]),
      for (final e in per.entries) (leider: e.key, leden: [e.key, ...e.value]),
    ];
  }

  /// Alleen de groepen die de Sonossen zelf vormen.
  List<({String leider, List<String> leden})> _groepen = const [];

  Renderer? _vanUdn(String udn) => _renderers.values.where((r) => r.udn == udn).firstOrNull;

  /// De groep waarvan [id] de leider is, met meer dan één lid; of null.
  ({String leider, List<String> leden})? _groepVan(String id) =>
      _groepen.where((g) => g.leider == id && g.leden.length > 1).firstOrNull;

  Future<void> leesGroepen() async {
    final sonos = _renderers.values.where((r) => r.isSonos && r.udn.isNotEmpty).firstOrNull;
    if (sonos == null) return;
    final g = await _upnp.sonosGroepen(sonos).catchError((Object _) => null);
    if (g == null) return;
    final nieuw = [
      for (final x in g)
        if (_vanUdn(x.leider) case final leider?)
          (leider: leider.id, leden: [for (final l in x.leden) if (_vanUdn(l) case final r?) r.id]),
    ].where((x) => x.leden.length > 1).toList();
    final was = [for (final x in _groepen) '${x.leider}:${x.leden.join(',')}'].join(';');
    final nu = [for (final x in nieuw) '${x.leider}:${x.leden.join(',')}'].join(';');
    if (was == nu) return;
    _groepen = nieuw;
    _log?.line('groepen: ${nieuw.isEmpty ? '(geen)' : nu}');
    bijStand?.call();
  }

  /// [leiderId] met precies [ledenIds] in één groep: wie er nog niet in zat, komt erbij (en houdt op met
  /// zijn eigen muziek); wie er wel in zat en niet in [ledenIds] staat, gaat eruit. Sonossen bij een Sonos
  /// doen het zelf (op de seconde gelijk); een speaker van een ander merk speelt via de pc mee ([_zetVolgers],
  /// speaker_volger.dart, Saber 01-11-2026: de Nest Minis met de Sonos en de KEF).
  ///
  /// **De Sonossen melden een nieuwe groep pas na een paar seconden** (gemeten 21-10-2026: "los" kort na
  /// "samen" deed niets, want de pc zag de groep nog niet). Daarom eerst de echte groepen lezen, dan meteen
  /// tonen wat er gevraagd is, en na 2 en 5 s nog eens nalezen.
  Future<void> groepeer(String leiderId, List<String> ledenIds) async {
    final leider = await _renderer(leiderId);
    // Sonossen bij een Sonos doen het zelf, op de seconde gelijk; de rest speelt via de pc mee (speaker_volger.dart).
    final vanzelf = <String>[], viaPc = <String>[];
    for (final id in {...ledenIds}..remove(leiderId)) {
      (speeltVanzelfMee(leider, await _renderer(id)) ? vanzelf : viaPc).add(id);
    }
    _zetVolgers(leiderId, viaPc);
    if (!leider.isSonos || leider.udn.isEmpty) {
      bijStand?.call();
      return;
    }
    // Wat er net gevraagd was (misschien nog niet door de Sonossen gemeld) én wat ze nu melden.
    final gevraagd = {...?_groepVan(leiderId)?.leden};
    await leesGroepen();
    // Is de leider zelf lid van een andere groep, dan eerst op zichzelf.
    if (_groepen.any((g) => g.leider != leiderId && g.leden.contains(leiderId))) {
      await _upnp.maakLosUitGroep(leider);
    }
    final willen = {...vanzelf};
    final nu = {...gevraagd, ...?_groepVan(leiderId)?.leden}..remove(leiderId);
    for (final id in willen.difference(nu)) {
      final lid = await _renderer(id);
      if (!lid.isSonos || lid.udn.isEmpty) throw StateError('${lid.name} is geen Sonos.');
      final eigen = _sessies[id];
      if (eigen != null) _sluit(eigen);
      await _upnp.voegToeAanGroep(lid, leider.udn);
      _log?.line('groep: ${lid.name} bij ${leider.name}');
    }
    for (final id in nu.difference(willen)) {
      await _upnp.maakLosUitGroep(await _renderer(id));
      _log?.line('groep: ${_renderers[id]?.name ?? id} los van ${leider.name}');
    }
    // Meteen tonen wat er gevraagd is; de Sonossen bevestigen het straks.
    _groepen = [
      for (final g in _groepen)
        if (g.leider != leiderId && !willen.contains(g.leider))
          (leider: g.leider, leden: [for (final l in g.leden) if (l != leiderId && !willen.contains(l)) l]),
      if (willen.isNotEmpty) (leider: leiderId, leden: [leiderId, ...willen]),
    ].where((g) => g.leden.length > 1).toList();
    bijStand?.call();
    for (final na in const [Duration(seconds: 2), Duration(seconds: 5)]) {
      Timer(na, () => unawaited(leesGroepen()));
    }
  }

  // ── Meespelen via de pc: speakers van verschillende merken (speaker_volger.dart) ──

  Iterable<_Volger> _volgersVan(String leiderId) => _volgers.values.where((v) => v.leider == leiderId).toList();

  /// Wie leidt als [ids] samen spelen: de minst precieze ([besteLeider]). Eén speaker leidt zelf, zonder hem op te zoeken.
  Future<String> besteLeiderVan(List<String> ids) async =>
      ids.length == 1 ? ids.single : besteLeider([for (final id in ids) await _renderer(id)]).id;

  /// Wie leidt als [gekozen] samen speelt met [leden]. Is dat een ander dan [gekozen] en speelt [gekozen] iets, dan neemt
  /// die leider het over, op dezelfde plek; [gekozen] volgt hem daarna ([groepeer]). Een radio blijft waar hij is: die
  /// hoort bij zijn speaker (de pc vult hem daar aan), en dan leidt wie je koos.
  Future<String> leiderVoor(String gekozen, List<String> leden) async {
    // Geen andere speakers (alleen toestellen, of los): wie je koos, leidt — zonder hem op te zoeken.
    final beste = await besteLeiderVan([gekozen, ...leden.where((x) => x != gekozen)]);
    if (beste == gekozen) return gekozen;
    final s = _sessies[gekozen];
    if (s != null && s.radio != null) return gekozen;
    if (s != null && s.queue.isNotEmpty) {
      final plek = s.klok?.plekNu?.positieMs ?? _kaartPlekMs(s);
      _log?.line('samen: ${_renderers[beste]?.name ?? beste} leidt en neemt over van ${s.renderer.name} (op $plek ms)');
      await play(beste, s.queue, s.index, alsZone: true, vanafMs: plek, geschud: s.geschud, herhaal: herhaalVan(gekozen));
    }
    return beste;
  }

  /// [ids] spelen via de pc met [leiderId] mee; wie er eerst bij hoorde en nu niet meer, houdt op.
  void _zetVolgers(String leiderId, List<String> ids) {
    for (final v in _volgersVan(leiderId)) {
      if (!ids.contains(v.renderer.id)) _laatVolgerGaan(v, stil: true);
    }
    // De leider volgt zelf niemand.
    final zelf = _volgers[leiderId];
    if (zelf != null) _laatVolgerGaan(zelf, stil: false);
    for (final id in ids) {
      final r = _renderers[id];
      final oud = _volgers[id];
      if (r == null || oud?.leider == leiderId) continue;
      if (oud != null) _laatVolgerGaan(oud, stil: false);
      // Wie meespeelt, heeft geen eigen muziek meer — en geen eigen volgers (net als een Sonos die bij een groep komt).
      final eigen = _sessies[id];
      if (eigen != null) _sluit(eigen);
      for (final w in _volgersVan(id)) {
        _laatVolgerGaan(w, stil: true);
      }
      final v = _volgers[id] = _Volger(r, leiderId);
      _log?.line('samen: ${r.name} speelt via de pc mee met ${_renderers[leiderId]?.name ?? leiderId}');
      unawaited(_volgerVolume(v));
      unawaited(_volgerBijNummer(v));
    }
    final s = _sessies[leiderId];
    if (s != null) _zetKlok(s);
    _zetVolgTik();
  }

  void _laatVolgerGaan(_Volger v, {required bool stil}) {
    v.klok?.stop();
    v.klok = null;
    if (!identical(_volgers[v.renderer.id], v)) return;
    _volgers.remove(v.renderer.id);
    _log?.line('samen: ${v.renderer.name} speelt niet meer mee met ${_renderers[v.leider]?.name ?? v.leider}');
    // Uit de groep is stil, zoals een Sonos die uit een groep gaat.
    if (stil && v.trackId != null) unawaited(_voor(v.renderer).stop(v.renderer).catchError((Object _) {}));
    final s = _sessies[v.leider];
    if (s != null) _zetKlok(s);
    _zetVolgTik();
  }

  void _zetVolgTik() {
    if (_volgers.isEmpty) {
      _volgTik?.cancel();
      _volgTik = null;
    } else {
      _volgTik ??= Timer.periodic(volgElke, (_) => _volgRonde());
    }
  }

  /// De schuif voor [id] veranderde: opnieuw bijzetten mag weer.
  void herijkVolger(String id) => _volgers[id]?.pogingen = 0;

  int _vertraging(_Volger v) => volgVertraging?.call(v.renderer.id) ?? 0;

  /// Het nummer (de versie) dat [s] nu speelt.
  String? _huidigId(_Session s) {
    final a = s.queue.elementAtOrNull(s.index);
    return a == null ? null : _speelId(s, s.index, a);
  }

  Future<void> _volgerVolume(_Volger v) async {
    try {
      v.volume = await _voor(v.renderer).getVolume(v.renderer);
      bijStand?.call();
    } catch (_) {}
  }

  void _volgKlok(_Volger v) {
    final k = v.klok;
    if (k != null) {
      k.verstoord();
      return;
    }
    final r = v.renderer;
    v.klok = SpeakerKlok(
      klokUs: _klokUs,
      toeval: toeval,
      houdMs: isKef(r) ? 1150 : (isCast(r) ? 100 : 1000),
      korrelMs: isKef(r) ? 48 : 0,
      gericht: !isKef(r) && !isCast(r),
      vraag: () async => (await _voor(r).positionInfo(r))?.position?.inMilliseconds,
      bijVerandering: () {},
    )..start();
  }

  /// De volger [v] naar het nummer van zijn leider. Speelt hij het al (zelf naadloos doorgegaan), dan alleen het volgende
  /// klaarzetten; is zijn eigen nummer bijna op, dan even wachten of hij zelf doorgaat.
  Future<void> _volgerBijNummer(_Volger v) async {
    final s = _sessies[v.leider];
    final id = s == null ? null : _huidigId(s);
    final track = id == null ? null : catalog.track(id);
    final nu = _klokUs();
    if (s == null || id == null || track == null || (v.trackId == id && v.beurt == s.beurt) || v.bezig) return;
    if (nu < v.opnieuwNaUs) return;
    v.bezig = true;
    final r = v.renderer;
    var vanaf = 0;
    // Hetzelfde nummer, opnieuw (de leider herhaalt): dan zegt zijn adres niet of hij al opnieuw begon.
    final opnieuw = v.trackId == id;
    try {
      final pos = await _voor(r).positionInfo(r).catchError((Object _) => null);
      var zelf = _idVanUrl(pos?.trackUri) == id;
      var stil = false;
      if (zelf && opnieuw) {
        // Een Sonos die hetzelfde nummer klaar had, begon zelf opnieuw: hij speelt, vooraan. Een KEF kent geen volgende:
        // die staat aan het eind stil, en moet het opnieuw krijgen — meteen, op zijn eigen einde wachten hoeft dan niet.
        final st = await _voor(r).transportState(r).catchError((Object _) => null);
        zelf = st != null && st.isPlaying && (pos?.position ?? Duration.zero) < const Duration(seconds: 5);
        stil = st?.isStopped ?? false;
      }
      if (zelf) {
        _log?.line('samen: ${r.name} ging zelf door naar ${_naam(id)}');
      } else {
        // Ook als hij er precies op of voorbij staat: dan zit hij in de overgang. Gezien 01-11-2026 (3.9.694): Hal stond op
        // 248,18 van 248,18 s, de pc wachtte niet (rest 0) en laadde het volgende opnieuw — Hal 1,4 s te laat.
        final rest = (pos?.duration ?? Duration.zero) - (pos?.position ?? Duration.zero);
        if (!stil && pos?.position != null && pos!.duration > Duration.zero && rest < const Duration(seconds: 3)) {
          // Tot zijn eigen eind plus 0,6 s (wie zelf doorgaat, doet dat binnen ~50 ms van de leider: hij loopt gelijk).
          // Gaat hij dan nog niet zelf door, dan doet hij het niet: Hal bleef
          // met de omgezette "Bad" eindeloos op 248,19 van 248,19 s staan, terwijl het volgende in zijn rij stond.
          final tot = v.wachtTotUs ??= nu + (rest.isNegative ? 0 : rest.inMicroseconds) + 600000;
          if (nu < tot) return;
        }
        final gelijk = _gelijkVoor(r, track, s.queue, s.index);
        final url = await _streamUrlFor(id, track.ext, r, track.sampleRate, track.bitsPerSample, gelijk: gelijk);
        final a = ankerVan(v.leider);
        final bediening = _voor(r);
        // Speelt de leider dit nummer al, dan instappen waar hij is (een Nest kan dat bij het laden). Vlak na een wissel
        // kent zijn klok de plek nog niet (hij begint opnieuw): dan de laatste melding plus de tijd sindsdien — gezien op
        // 3.9.697, waar Hal daardoor toch vanaf 0 begon, 1,4 s achter Kantoor.
        final gezien = s.gezienOp;
        vanaf = bediening is CastBediening
            ? volgerBegintOp(
                leider: a != null
                    ? (trackId: '${a['trackId']}', speelt: a['speelt'] == true, positieMs: a['positieMs'] as int)
                    : (
                        trackId: s.queue.elementAtOrNull(s.index) ?? '',
                        speelt: (s.speelt ?? true) && gezien != null,
                        positieMs: (s.positie?.inMilliseconds ?? 0) +
                            (gezien == null ? 0 : DateTime.now().millisecondsSinceEpoch - gezien),
                      ),
                trackId: s.queue.elementAtOrNull(s.index) ?? '',
                vertragingMs: _vertraging(v),
                voorsprongMs: v.voorsprongMs)
            : 0;
        final hoes = await _artUrlFor(id, r);
        if (bediening is CastBediening && vanaf > 0) {
          await bediening.playUrlVanaf(r, url,
              title: track.title,
              artist: track.artist,
              album: track.album,
              mime: _mimeVoor(track.ext, r, gelijk),
              artUrl: hoes,
              vanaf: Duration(milliseconds: vanaf));
        } else {
          await bediening.playUrl(r, url,
              title: track.title,
              artist: track.artist,
              album: track.album,
              mime: _mimeVoor(track.ext, r, gelijk),
              artUrl: hoes,
              duration: track.duration);
        }
        // Een nieuw nummer van voren is een nieuwe rij op de speaker: wat klaarstond, is weg.
        v.klaarPaar = null;
        _log?.line('samen: ${r.name} speelt mee — ${_naam(id)}${vanaf > 0 ? ' (vanaf $vanaf ms, waar de leider is)' : ''}');
      }
      v.wachtTotUs = null;
      v.trackId = id;
      v.beurt = s.beurt;
      v.pogingen = 0;
      v.gepauzeerd = false;
      // Niet leren van het instappen: Hal negeerde de beginplek (3.9.698: "vanaf 1220 ms", toch vanaf 0), de pc nam die
      // 1,8 s voor spoelvertraging, sprong 2 s te ver en zette het pas na 6 s recht. De voorsprong is van het spoelen.
      v.naSpoelen = false;
      v.gespoeldOpUs = _klokUs();
      _volgKlok(v);
      bijStand?.call();
      await _volgerKlaarzetten(v, s);
    } catch (e) {
      _log?.line('samen: ${r.name} nam ${_naam(id)} niet aan: $e — over 10 s nog eens');
      v.wachtTotUs = null;
      v.opnieuwNaUs = _klokUs() + 10000000;
    } finally {
      v.bezig = false;
    }
  }

  /// Het nummer ná dat van de leider ook klaarzetten op de volger: dan gaan ze allebei naadloos door, en blijft de
  /// afstand die de pc net instelde over de overgang heen staan.
  Future<void> _volgerKlaarzetten(_Volger v, _Session s) async {
    if (v.trackId == null || v.trackId != _huidigId(s)) return;
    final naar = _volgendeIndex(s);
    final volgend = naar == null ? null : s.queue.elementAtOrNull(naar);
    final id = volgend == null ? null : _speelId(s, naar!, volgend);
    final t = id == null ? null : catalog.track(id);
    if (id == null || t == null) return;
    // Eén keer per paar: de cast zet het volgende ook klaar na zijn eigen [_armNext], vaak op hetzelfde moment. Per beurt
    // van de VOLGER: bij één nummer herhalen is het paar telkens hetzelfde, en de leider kan al aan zijn nieuwe beurt
    // beginnen terwijl de volger nog speelt wat hij de vorige keer klaarkreeg — dat is dan nog niet opgebruikt.
    final paar = '${v.trackId}>$id#${v.beurt}';
    if (v.klaarPaar == paar) return;
    v.klaarPaar = paar;
    final r = v.renderer;
    try {
      final gelijk = _gelijkVoor(r, t, s.queue, naar!);
      final url = await _streamUrlFor(id, t.ext, r, t.sampleRate, t.bitsPerSample, gelijk: gelijk);
      await _voor(r).setNextUrl(r, url,
          title: t.title, artist: t.artist, album: t.album, mime: _mimeVoor(t.ext, r, gelijk), duration: t.duration);
    } catch (e) {
      v.klaarPaar = null;
      _log?.line('samen: ${r.name} kreeg het volgende niet mee: $e');
    }
  }

  /// Wat de leider deed, doet de volger ook (pauze, verder, stop, spoelen). Volgende en vorige gaan via het nummer.
  Future<void> _volgerDoet(_Volger v, String action, int? value) async {
    final r = v.renderer;
    try {
      switch (action) {
        case 'pause':
          v.gepauzeerd = true;
          await _voor(r).pause(r);
          _houdPauze(r, () => identical(_volgers[r.id], v) && v.gepauzeerd);
        case 'play':
          if (!v.gepauzeerd) return;
          v.gepauzeerd = false;
          v.pogingen = 0;
          v.gespoeldOpUs = _klokUs();
          await _voor(r).play(r);
        case 'stop':
          v.trackId = null;
          await _voor(r).stop(r);
        case 'seek':
          v.pogingen = 0;
          v.naSpoelen = true;
          v.gespoeldOpUs = _klokUs();
          await _voor(r).seek(r, Duration(milliseconds: (value ?? 0) * 1000 + _vertraging(v) + v.voorsprongMs));
        default:
          return;
      }
      v.klok?.verstoord();
    } catch (e) {
      _log?.line('samen: ${r.name} deed "$action" niet: $e');
    }
  }

  Future<void> _volgerSpoel(_Volger v, int doelMs, int foutMs) async {
    v.bezig = true;
    v.pogingen++;
    final r = v.renderer;
    try {
      await _voor(r).seek(r, Duration(milliseconds: doelMs));
      _log?.line('samen: ${r.name} ${foutMs > 0 ? '+' : ''}$foutMs ms ernaast — gespoeld naar $doelMs ms '
          '(${v.pogingen}/$kVolgPogingen, voorsprong ${v.voorsprongMs} ms)');
    } catch (e) {
      _log?.line('samen: ${r.name} spoelde niet: $e');
    } finally {
      v.naSpoelen = true;
      v.gespoeldOpUs = _klokUs();
      v.klok?.verstoord();
      v.bezig = false;
    }
  }

  /// Om de halve seconde: elke volger bij de plek van zijn leider houden ([volgBesluit]).
  void _volgRonde() {
    final nuUs = _klokUs();
    for (final v in _volgers.values.toList()) {
      final s = _sessies[v.leider];
      if (v.bezig || s == null) continue;
      if (v.trackId != _huidigId(s) || v.beurt != s.beurt) {
        unawaited(_volgerBijNummer(v));
        continue;
      }
      final a = ankerVan(v.leider);
      if (a == null) continue;
      final leider = (speelt: a['speelt'] == true, positieMs: a['positieMs'] as int);
      final p = v.klok?.plekNu;
      final volger = p == null ? null : (speelt: p.speelt, positieMs: p.positieMs);
      final vertraging = _vertraging(v);
      final sinds = (nuUs - v.gespoeldOpUs) ~/ 1000;
      if (v.naSpoelen && volger != null && volger.speelt && leider.speelt && sinds >= kVolgRust) {
        final fout = volger.positieMs - (leider.positieMs + vertraging);
        v.voorsprongMs = leerVoorsprong(v.voorsprongMs, fout);
        v.naSpoelen = false;
        _log?.line('samen: ${v.renderer.name} na spoelen ${fout > 0 ? '+' : ''}$fout ms ernaast — voorsprong nu '
            '${v.voorsprongMs} ms');
      }
      final duur = s.duur?.inMilliseconds ?? catalog.track(v.trackId ?? '')?.duration?.inMilliseconds;
      final b = volgBesluit(
        leider: leider,
        volger: volger,
        vertragingMs: vertraging,
        voorsprongMs: v.voorsprongMs,
        pogingen: v.pogingen,
        sindsSpoelenMs: sinds,
        leiderRestMs: duur == null || duur <= 0 ? null : duur - leider.positieMs,
      );
      switch (b.stap) {
        case VolgStap.niets:
          break;
        case VolgStap.pauze:
          if (!v.gepauzeerd) unawaited(_volgerDoet(v, 'pause', null));
        case VolgStap.verder:
          if (v.gepauzeerd) unawaited(_volgerDoet(v, 'play', null));
        case VolgStap.spoel:
          unawaited(_volgerSpoel(v, b.doelMs, volger!.positieMs - leider.positieMs - vertraging));
      }
    }
  }

  /// Om de [elke] op het netwerk kijken welke speakers er zijn (en meteen één keer). Alleen in de app:
  /// een toets mag het netwerk niet op (zie "toets nooit tegen de echte deur").
  void zoekSpeakers({Duration elke = const Duration(minutes: 10)}) {
    _zoeker?.cancel();
    Future<void> zoek() async {
      try {
        await devices();
      } catch (_) {/* geen netwerk: de vorige lijst blijft */}
    }

    unawaited(zoek());
    _zoeker = Timer.periodic(elke, (_) => unawaited(zoek()));
    _groepKijker?.cancel();
    _groepKijker = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(leesGroepen()));
  }

  /// Onthoud wat de speaker zei, en meld het als het iets nieuws is.
  /// Waar de kaart speaker [s] nu ziet: de plek van de laatste melding, en speelde hij, de tijd sindsdien erbij (niet
  /// voorbij het einde). Zo rekent ook een toestel de tijd op de kaart verder. Voor een pauze en een overname
  /// ([leiderVoor]), als er geen klok is die het preciezer weet.
  int _kaartPlekMs(_Session s) {
    final ms = (s.positie?.inMilliseconds ?? 0) +
        ((s.speelt ?? true) && s.gezienOp != null ? DateTime.now().millisecondsSinceEpoch - s.gezienOp! : 0);
    final duur = s.duur?.inMilliseconds ?? 0;
    return ms < 0 ? 0 : (duur > 0 && ms > duur ? duur : ms);
  }

  void _zag(_Session s, {Duration? positie, Duration? duur, bool? speelt}) {
    // Wat er klaarstaat is nog niet geopend ([_staatKlaar]): wat de speaker intussen zegt, gaat over het vorige nummer.
    if (s.teOpenen) return;
    final nu = DateTime.now().millisecondsSinceEpoch;
    final speeltWas = s.speelt;
    // Waar hij nu zou moeten zijn als hij gewoon doorspeelde: wijkt de melding meer dan drie seconden
    // af, dan is er gespoeld en moet de lijst het ook weten.
    final verwacht = (s.positie?.inMilliseconds ?? 0) +
        ((s.speelt ?? true) && s.gezienOp != null ? nu - s.gezienOp! : 0);
    final gesprongen = positie != null && s.gezienOp != null && (positie.inMilliseconds - verwacht).abs() > 3000;
    if (positie != null) s.positie = positie;
    if (duur != null && duur > Duration.zero) s.duur = duur;
    if (speelt != null) s.speelt = speelt;
    s.gezienOp = nu;
    // Een ander nummer, of hetzelfde opnieuw (herhalen: [_Session.beurt]).
    final nieuw = s.zagIndex != s.index || s.zagBeurt != s.beurt;
    if (s.alsZone) _telLuistertijd(s, positie, nieuw);
    if (speeltWas != s.speelt || nieuw || gesprongen) {
      if (nieuw && s.alsZone) {
        final id = s.queue.elementAtOrNull(s.index);
        if (id != null) bijGeopend?.call(id, s.renderer.id);
      }
      if (nieuw) {
        for (final v in _volgersVan(s.renderer.id)) {
          unawaited(_volgerBijNummer(v));
        }
      }
      s.zagIndex = s.index;
      s.zagBeurt = s.beurt;
      bijStand?.call();
      _meldRadio(s);
    }
  }

  /// Every place the music can go, this device excluded.
  Future<List<Map<String, dynamic>>> devices({bool refresh = true}) async {
    if (refresh || _renderers.isEmpty) {
      // Alle drie tegelijk: elk luistert een paar seconden, na elkaar zou dat optellen.
      final kefsKomen = _zoekKef().catchError((Object _) => <Renderer>[]);
      final castsKomen = _zoekCast().catchError((Object _) => <Renderer>[]);
      final found = await _upnp.discover();
      final kefs = await kefsKomen;
      final casts = await castsKomen;
      final na = speakersNaRonde(_renderers, _gemist, eigenWeg: [...found, ...kefs], casts: casts, nuUs: _klokUs());
      for (final id in na.gemist.keys) {
        if (!_gemist.containsKey(id)) _log?.line('speakers: ${na.speakers[id]?.name} antwoordde niet, blijft nog een ronde staan');
      }
      for (final r in _renderers.values) {
        if (!na.speakers.containsKey(r.id)) _log?.line('speakers: ${r.name} antwoordde twee rondes niet, uit de lijst');
      }
      _renderers = na.speakers;
      _gemist = na.gemist;
      for (final r in _renderers.values) {
        _namen[r.id] = r.name;
      }
      _shields = await (_zoekShields ?? _findShields)();
      bijStand?.call();
      unawaited(leesGroepen());
    }
    return [
      for (final r in _renderers.values) r.toJson(),
      for (final s in _shields) s.toJson(),
    ];
  }

  /// Ask the LAN whether a Shield running the TV app is listening.
  ///
  /// A direct probe of the /24 rather than mDNS: the Shield's receiver is a bare socket with no
  /// service advertisement, and on a home network 254 parallel pings with a short timeout finish
  /// in under a second.
  ///
  /// EVERY /24 this machine is on, not just the first. A PC with a Hyper-V switch, a VPN adapter or
  /// two network cards has several, and [primaryLanAddress] can only guess which one the television
  /// is on — guess wrong and the sweep runs to completion against a subnet with nothing in it, then
  /// reports no Shield with as much confidence as if it had looked in the right place.
  Future<List<ShieldTarget>> _findShields() async {
    final own = await lanAddresses();
    if (own.isEmpty) return [];
    final mine = own.toSet();
    final prefixes = sweepPrefixes(own);
    final found = <ShieldTarget>[];
    await Future.wait([
      for (final prefix in prefixes)
        for (var i = 1; i < 255; i++)
          () async {
            final host = '$prefix.$i';
            if (mine.contains(host)) return;
            final name = await _pingShield(host);
            if (name != null) found.add(ShieldTarget(host: host, name: name));
          }()
    ]);
    found.sort((a, b) => a.host.compareTo(b.host));
    return found;
  }

  Future<String?> _pingShield(String host) => probeShield(host);

  // ── Playing ──────────────────────────────────────────────────────────────

  /// Start [trackIds] on [deviceId] at [index].
  ///
  /// [alsZone]: vanuit de zones. Dan blijven de andere speakers spelen wat ze speelden; anders (de oude
  /// speakerkeuze) houdt de vorige speaker op met doorschuiven, zoals altijd.
  ///
  /// [vanafMs]: zo ver in het nummer beginnen (overdragen, samen spelen). Een Sonos negeert een Seek tijdens
  /// het laden, dus spoelt dit pas na [spoelNa], naar waar de bron dan is. Tot dan krijgt wie meespeelt geen
  /// anker: die speelt gewoon door tot de speaker op zijn plek staat.
  ///
  /// [radio]: een radio van de pc speelt hier (`speaker_radio.dart`), met deze naam. Zo'n sessie blijft open
  /// als de rij op is ([_Session.droog]) — de radio vult hem aan — en meldt wat er gebeurt ([radioGebeurtenis]).
  ///
  /// [herhaal]: 'off', 'all' of 'one', van de zone waar de muziek vandaan komt (een overdracht). Null: wat de speaker al
  /// herhaalde, blijft staan ([herhaalVan]), zoals de herhaalknop van een toestel bij een nieuwe rij.
  Future<void> play(String deviceId, List<String> trackIds, int index,
      {bool alsZone = false, int vanafMs = 0, String? radio, bool geschud = false, String? herhaal}) async {
    if (trackIds.isEmpty) throw ArgumentError('nothing to play');
    _tussendoor.remove(deviceId);
    // Wie via de pc meespeelde en nu zelf iets krijgt, speelt niet meer mee.
    final volgde = _volgers[deviceId];
    if (volgde != null) _laatVolgerGaan(volgde, stil: false);
    if (!alsZone) {
      for (final ander in _sessies.values.where((x) => !x.alsZone && x.renderer.id != deviceId).toList()) {
        _sluit(ander);
      }
    }

    final shield = _shields.where((s) => s.id == deviceId).firstOrNull;
    if (shield != null) {
      await _playOnShield(shield, trackIds, index);
      return;
    }

    final renderer = await _renderer(deviceId);
    if (herhaal != null) _herhaal[renderer.id] = herhaalStand(herhaal);
    _log?.line('── start op ${renderer.name}: ${trackIds.length} nummers, vanaf $index'
        '${alsZone ? ' (zone)' : ''}${herhaalVan(renderer.id) != 'off' ? ', herhalen: ${herhaalVan(renderer.id)}' : ''} ──');
    final oud = _sessies[renderer.id];
    if (oud != null) _sluit(oud, melden: false);
    final session = _Session(
        renderer: renderer,
        queue: List.of(trackIds),
        index: index.clamp(0, trackIds.length - 1),
        alsZone: alsZone);
    session.radio = radio;
    session.geschud = geschud;
    _sessies[renderer.id] = session;
    final spoelen = vanafMs > 3000;
    session.aanloop = spoelen;
    if (spoelen) session.startPlekMs = vanafMs;
    _zetKlok(session);
    bijStand?.call();
    _bewaarSessies();
    try {
      await _openCurrent(session);
    } catch (e) {
      // Een start die niet lukte, laat geen sessie achter: anders staat de speaker in de zones als bron, met een rij en
      // een klok, terwijl hij niets speelt. Gezien op de pc (22-10-2026, 19:01:54): de KEF nam het niet aan, en een
      // kwartier later werd er "overgedragen" van een KEF die nooit begonnen was.
      _log?.line('START MISLUKT op ${renderer.name}: $e');
      _sluit(session);
      rethrow;
    }
    if (spoelen) {
      final begon = _klokUs();
      Timer(spoelEerst, () => unawaited(_spoelNaStart(session, vanafMs, begon)));
    }
    // The renderer plays one track; something has to notice it ended and send the next.
    // Een KEF zet geen volgend nummer klaar (naadloos): hij stopt, en dan opent de cast het volgende. Elke
    // seconde kijken houdt dat gat kort; om de 5 s was het tot 5 s stilte.
    session.advance = Timer.periodic(Duration(seconds: _snelVragen(renderer) ? 1 : 5), (_) => _maybeAdvance(session));
    unawaited(_haalVolume(session));
  }

  /// Een pauze die niet aankwam: kijk na [pauzeNakijken] of de speaker echt stilstaat, en zo niet, nog eens — hoogstens
  /// drie keer, en alleen zolang [nogGepauzeerd]. 12-12-2026: de KEF kreeg de pauze één seconde na het spoelen naar de
  /// plek van een overdracht, en speelde gewoon door (cast.log 11:12:21, "kijk: PLAYING" om 11:12:25). En als volger
  /// van de Move, 25 ms na het bijspoelen (12:48:09): de Move stond vijf seconden stil, de KEF speelde door.
  void _houdPauze(Renderer r, bool Function() nogGepauzeerd, [int poging = 1]) {
    Timer(pauzeNakijken, () async {
      if (!nogGepauzeerd()) return;
      final stand = await _voor(r).transportState(r).catchError((_) => null);
      if (stand == null || !stand.isPlaying || !nogGepauzeerd()) return;
      _log?.line('pauze kwam niet aan bij ${r.name} (speelt nog): nog eens (poging ${poging + 1})');
      try {
        await _voor(r).pause(r);
      } catch (_) {
        // Dan de volgende keer.
      }
      if (poging < 3) _houdPauze(r, nogGepauzeerd, poging + 1);
    });
  }

  /// Na het opnieuw openen (een andere versie, de DSP, tussendoor klaar) weer op pauze, zoals je hem had, en dat ook
  /// onthouden zoals een gewone pauze ([control] `pause`). Anders las de pc het "stopped" dat een KEF een paar seconden
  /// later zelf meldt als het einde van het nummer, en speelde hij het volgende. En de kaart weet het meteen.
  Future<void> _weerOpPauze(_Session s, int plekMs) async {
    await _voor(s.renderer).pause(s.renderer);
    s
      ..gepauzeerd = true
      ..gepauzeerdOpMs = plekMs;
    _zag(s, speelt: false, positie: Duration(milliseconds: plekMs));
    _houdPauze(s.renderer, () => identical(_sessies[s.renderer.id], s) && s.gepauzeerd);
  }

  /// Na het opnieuw openen ([control] `play` na een pauze die stopte): straks naar [plekMs], zoals [_spoelNaStart].
  void _spoelStraksNaar(_Session s, int plekMs) {
    if (plekMs <= 3000) return;
    s.aanloop = true;
    Timer(spoelNa, () async {
      if (!identical(_sessies[s.renderer.id], s)) return;
      final doel = Duration(seconds: plekMs ~/ 1000);
      try {
        s.hoogstePositie = doel;
        await _voor(s.renderer).seek(s.renderer, doel);
        _log?.line('gespoeld naar ${doel.inSeconds}s (verder na een pauze)');
      } catch (_) {
        // Dan speelt hij vanaf het begin van het nummer.
      } finally {
        s.aanloop = false;
        _meldStil(s, doel.inMilliseconds);
      }
    });
  }

  /// Na een start met `vanafMs` ([play]): naar waar de bron nu is, en nakijken of hij er staat — anders nog eens,
  /// hoogstens [kSpoelPogingen] keer.
  ///
  /// **Waarom zo vroeg (12-12-2026).** Tot 3.9.798 spoelde de pc vast 3 s na het starten, omdat een Sonos een Seek
  /// tijdens het laden negeert. Die drie seconden van het begin van het nummer hoorde je bij elke overdracht naar een
  /// speaker. Gemeten op de Move: 113 ms na de overdracht al PLAYING (0:00:00), en om +3,15 s pas gespoeld. Nu na
  /// [spoelEerst]; negeert hij het, dan ziet het nakijken dat, en spoelt de pc opnieuw.
  Future<void> _spoelNaStart(_Session s, int vanafMs, int begonUs, [int poging = 1]) async {
    if (!identical(_sessies[s.renderer.id], s)) return;
    int bronNuMs() => vanafMs + (_klokUs() - begonUs) ~/ 1000;
    // Waar de bron nu is, op een halve seconde afgerond (de Sonos spoelt op hele seconden).
    final doel = (bronNuMs() + 500) ~/ 1000;
    try {
      s.hoogstePositie = Duration(seconds: doel);
      await _voor(s.renderer).seek(s.renderer, Duration(seconds: doel));
      _log?.line('gespoeld naar ${doel}s (na het laden${poging > 1 ? ', poging $poging' : ''})');
    } catch (_) {
      // Dan speelt hij vanaf het begin; wie meespeelt, volgt hem daar.
    } finally {
      s.aanloop = false;
      _meldStil(s, doel * 1000);
      // Ook de kaart meteen: anders toont ze tot het volgende kijken de plek van vóór het spoelen.
      _zag(s, positie: Duration(seconds: doel));
    }
    if (poging >= kSpoelPogingen) return;
    await Future<void>.delayed(spoelNakijken);
    if (!identical(_sessies[s.renderer.id], s)) return;
    final p = await _voor(s.renderer).positionInfo(s.renderer).catchError((_) => null);
    final plek = p?.position?.inMilliseconds;
    if (plek != null && (plek - bronNuMs()).abs() > kSpoelMarge) {
      _log?.line('stond na het spoelen op ${plek ~/ 1000}s in plaats van ${bronNuMs() ~/ 1000}s: nog eens');
      await _spoelNaStart(s, vanafMs, begonUs, poging + 1);
    }
  }

  /// Een sessie beëindigen: geen tijdklok meer, en weg uit de lijst. De speaker zelf krijgt niets te
  /// horen (hij speelt het nummer van nu uit), net als vroeger bij een andere keuze.
  void _sluit(_Session s, {bool melden = true}) {
    s.advance?.cancel();
    s.advance = null;
    s.eindTik?.cancel();
    s.eindTik = null;
    _meldRadio(s, weg: true);
    s.klok?.stop();
    s.klok = null;
    if (identical(_sessies[s.renderer.id], s)) _sessies.remove(s.renderer.id);
    if (melden) bijStand?.call();
    _bewaarSessies();
  }

  /// Waar de speakersessies op schijf staan (`cast_sessies.json`), of null: dan niets bewaren (een toets).
  ///
  /// **Waarom (Saber, 28-10-2026).** *"als ik de app sluit dat de kef wireless verder speelt maar de app ziet wel de kef
  /// maar niet meer wat er speelt"*. De rij, de plek en welke speaker stonden alleen in het geheugen. De KEF speelt na
  /// het sluiten zijn nummer uit; na een herstart wist de app niet meer dat het zijn nummer was, en deed hij niets meer.
  final String? sessiePad;

  /// Wat er het laatst bewaard is, als korte vingerafdruk: bewaren gebeurt alleen bij een verschil.
  String _bewaardAls = '';

  /// Achter elkaar schrijven, nooit twee tegelijk.
  Future<void> _bewaarRij = Future.value();

  /// Voor een toets: klaar met wegschrijven.
  @visibleForTesting
  Future<void> get bewaardVoorToets => _bewaarRij;

  void _bewaarSessies() {
    final pad = sessiePad;
    if (pad == null) return;
    final vinger = [
      for (final s in _sessies.values)
        '${s.renderer.id}|${s.index}|${s.queue.length}|${s.queue.isEmpty ? '' : s.queue.last}|${s.alsZone}'
            '|${herhaalVan(s.renderer.id)}',
    ].join(';');
    if (vinger == _bewaardAls) return;
    _bewaardAls = vinger;
    final tekst = jsonEncode([
      for (final s in _sessies.values)
        {
          'id': s.renderer.id,
          'naam': s.renderer.name,
          'rij': s.queue,
          'plek': s.index,
          'zone': s.alsZone,
          if (herhaalVan(s.renderer.id) != 'off') 'herhaal': herhaalVan(s.renderer.id),
          if (s.geschud) 'geschud': true},
    ]);
    _bewaarRij = _bewaarRij.then((_) async {
      try {
        await File(pad).writeAsString(tekst, flush: true);
      } catch (e) {
        _log?.line('sessies bewaren lukte niet: $e');
      }
    });
  }

  /// Na een herstart van de app: de speakers die nog spelen wat deze pc ze gaf, weer volgen — zonder ze opnieuw te
  /// starten. Een speaker die intussen iets anders speelt (een eigen app, de radio van de KEF) laat hij met rust.
  ///
  /// Welk nummer hij speelt, zegt de speaker zelf: het id in zijn adres (`/stream/<id>.…`). Staat dat in de bewaarde rij,
  /// dan gaat de sessie daar verder; als het nummer op is, opent de app het volgende, zoals altijd.
  Future<void> herstelSessies() async {
    final pad = sessiePad;
    if (pad == null) return;
    List<dynamic> lijst;
    try {
      final f = File(pad);
      if (!await f.exists()) return;
      lijst = jsonDecode(await f.readAsString()) as List<dynamic>;
    } catch (e) {
      _log?.line('herstel: cast_sessies.json niet te lezen: $e');
      return;
    }
    if (lijst.isEmpty) return;
    // Zoeken alleen als er een speaker bij is die hij nog niet kent (na een herstart: allemaal).
    if (lijst.any((e) => e is! Map || !_renderers.containsKey(e['id']))) {
      try {
        await devices();
      } catch (_) {/* dan kent hij alleen wat hij al kende */}
    }
    for (final e in lijst.whereType<Map>()) {
      final id = e['id'];
      if (id is! String || _sessies.containsKey(id)) continue;
      final r = _renderers[id];
      final rij = [for (final x in (e['rij'] as List<dynamic>? ?? const [])) '$x'];
      if (r == null || rij.isEmpty) {
        _log?.line('herstel: ${e['naam'] ?? id} ${r == null ? 'niet gevonden' : 'zonder rij'} — niet gevolgd');
        continue;
      }
      ({Duration? position, Duration duration, String? trackUri})? pos;
      try {
        pos = await _voor(r).positionInfo(r);
      } catch (_) {/* geen antwoord: dan niet */}
      final plek = herstelPlek(rij, (e['plek'] as num?)?.toInt() ?? -1, _idVanUrl(pos?.trackUri));
      if (plek == null) {
        _log?.line('herstel: ${r.name} speelt niet meer uit deze rij — niet gevolgd');
        continue;
      }
      final s = _Session(renderer: r, queue: rij, index: plek, alsZone: e['zone'] == true)..geschud = e['geschud'] == true;
      if (e['herhaal'] != null) _herhaal[r.id] = herhaalStand(e['herhaal']);
      s.currentUrl = pos?.trackUri;
      // Meteen geloven wat hij meldt: hij speelt al lang, er is geen aanloop om af te wachten.
      s.startedAt = DateTime.now().subtract(startGrace);
      _sessies[r.id] = s;
      _zetKlok(s);
      if (pos?.position case final p?) _zag(s, positie: p, duur: pos!.duration);
      s.advance = Timer.periodic(Duration(seconds: _snelVragen(r) ? 1 : 5), (_) => _maybeAdvance(s));
      _log?.line('herstel: volgt ${r.name} weer — ${_naam(rij[plek])} (${plek + 1}/${rij.length})');
      unawaited(_haalVolume(s));
    }
    bijStand?.call();
    _bewaarSessies();
  }

  /// Het volume van de speaker, voor de schuif van zijn zone. Stil bij een speaker zonder volume.
  Future<void> _haalVolume(_Session s) async {
    try {
      // De leider van een groep: het volume van de hele groep.
      final v = _groepVan(s.renderer.id) != null
          ? await _upnp.groepsvolume(s.renderer)
          : await _voor(s.renderer).getVolume(s.renderer);
      if (v != null && v != s.volume) {
        s.volume = v;
        bijStand?.call();
      }
    } catch (_) {}
  }

  /// Nummers in de wachtrij van de speaker zetten: achter het spelende nummer ([hierna]) of achteraan.
  /// Wat er al komt en hetzelfde nummer is, verhuist (zoals op een toestel).
  Future<void> voegToe(String deviceId, List<String> ids, {required bool hierna}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    if (ids.isEmpty) return;
    // Tussendoor: in de rij die terugkomt — de radio vult gewoon aan, en hoort niets van de kopie.
    final td = _tussendoor[deviceId];
    if (td != null) {
      if (hierna) {
        td.queue.insertAll(td.index + 1, ids);
      } else {
        td.queue.addAll(ids);
      }
      return;
    }
    final nieuw = ids.toSet();
    for (var i = s.queue.length - 1; i > s.index; i--) {
      if (nieuw.contains(s.queue[i])) s.queue.removeAt(i);
    }
    final volgendeWas = s.queue.elementAtOrNull(s.index + 1);
    if (hierna) {
      s.queue.insertAll(s.index + 1, ids);
    } else {
      s.queue.addAll(ids);
    }
    if (s.droog && s.index + 1 < s.queue.length) {
      // Een droge radio: het eerste nieuwe nummer meteen.
      s.droog = false;
      s.index++;
      if (s.teOpenen) {
        // Op pauze gezet, en het nummer dat klaarstond ging weg ([vergeet]): het nieuwe staat klaar, en begint niet
        // vanzelf.
        s.beurt++;
        _staatKlaar(s, opnieuw: true);
        _rijGemeld(s);
        return;
      }
      _log?.line('radio weer verder op ${s.renderer.name}');
      await _openCurrent(s);
      bijStand?.call();
      _rijVeranderd(s);
      _meldRadio(s);
      return;
    }
    _log?.line('${hierna ? 'hierna' : 'achteraan'}: ${ids.length} nummers  (nu ${s.queue.length})');
    // De speaker kreeg het volgende nummer al mee; is dat een ander geworden, dan het nieuwe.
    if (s.queue.elementAtOrNull(s.index + 1) != volgendeWas) await _armNext(s);
    bijStand?.call();
    _rijVeranderd(s);
    _meldRadio(s);
  }

  /// Deze nummers zijn weg (Saber, 27-12-2026: *"het moet stoppen en naar het volgende gaan, is er geen volgende moet
  /// het stoppen"*): uit de rij van elke speaker, en speelt er een van, dan meteen door naar het eerste dat blijft. Een
  /// radio zonder volgend nummer wacht op wat hij nog aanvult; staat de speaker op pauze, dan staat het volgende klaar
  /// en blijft het stil. Zie `LanServer.vergeetOveral`.
  Future<void> vergeet(Set<String> ids) async {
    if (ids.isEmpty) return;
    await Future.wait([for (final s in _sessies.values.toList()) _vergeetOp(s, ids)]);
  }

  Future<void> _vergeetOp(_Session s, Set<String> ids) async {
    final id = s.renderer.id;
    // Tussendoor ([tussendoor]): in de rij die terugkomt. Gaat het nummer waarmee je vergeleek zelf weg, of dat waar je
    // naar terug zou gaan, dan is het vergelijken voorbij.
    if (_tussendoor[id] case final td?) {
      final terug = td.queue.elementAtOrNull(td.index);
      if (terug == null || !ids.contains(terug)) {
        td.index -= td.queue.take(td.index).where(ids.contains).length;
        td.queue.removeWhere(ids.contains);
        if (ids.contains(td.a)) await tussendoorKlaar(id);
        return;
      }
      s.speelt = td.speelde;
      _zonderTussendoor(s);
    }
    if (!s.queue.any(ids.contains)) return;
    final was = s.index;
    final huidigWeg = ids.contains(s.queue.elementAtOrNull(was));
    final volgendeWas = _volgendNummer(s);
    // Wat er vóór het spelende nummer overblijft: daar staat hij dan zelf, of — gaat hij weg — het nummer erna.
    final voor = s.queue.take(max(0, was)).where((x) => !ids.contains(x)).length;
    final rest = [for (final x in s.queue) if (!ids.contains(x)) x];
    final wat = '${s.queue.length - rest.length} weg uit de rij van ${s.renderer.name}';

    if (!huidigWeg || s.droog) {
      // Wat speelt, gaat gewoon door. (Droog: er speelt niets, en de plek is die van het laatste nummer.)
      s.queue = rest;
      _plekVerschoven(s, huidigWeg ? voor - 1 : voor);
      _log?.line('$wat (nu ${rest.length})');
      _rijGemeld(s);
      if (_volgendNummer(s) != volgendeWas) await _armNext(s);
      return;
    }

    final naar = voor < rest.length
        ? voor
        : s.radio == null && herhaalVan(id) == 'all' && rest.isNotEmpty
            ? 0
            : null;
    if (naar == null && s.radio == null) {
      _log?.line('$wat: er is geen volgende, dus stop');
      try {
        await control(id, 'stop');
      } catch (e) {
        _log?.line('stoppen lukte niet: $e');
      }
      return;
    }
    // Stond hij stil, dan begint er niets vanzelf.
    final stil = s.gepauzeerd || s.speelt == false;
    _meldStil(s, _kaartPlekMs(s));
    s
      ..queue = rest
      ..index = naar ?? rest.length - 1
      ..beurt += 1
      ..eindVoor = -1
      ..versie = null
      ..nextUrl = null;
    if (naar != null && !stil) {
      _log?.line('$wat: door naar ${_naam(rest[naar])}');
      try {
        await _openCurrent(s);
      } catch (e) {
        // Dan in elk geval niet verder met wat weg moet; de tijdklok probeert het daarna opnieuw.
        _log?.line('het volgende openen lukte niet: $e');
        await _zwijg(s);
      }
      _rijGemeld(s);
      return;
    }
    _log?.line('$wat: ${naar == null ? 'de radio wacht op iets nieuws' : '${_naam(rest[naar])} staat klaar'}'
        '${stil ? ' (op pauze)' : ''}');
    s.droog = naar == null;
    if (stil) {
      s
        ..gepauzeerd = true
        ..gepauzeerdOpMs = 0;
    }
    _staatKlaar(s, opnieuw: stil);
    await _zwijg(s);
    _rijGemeld(s);
  }

  /// Het nummer dat na het spelende komt, of null.
  String? _volgendNummer(_Session s) {
    final i = _volgendeIndex(s);
    return i == null ? null : s.queue.elementAtOrNull(i);
  }

  /// Hetzelfde nummer staat nu op plek [naar]: er begon niets nieuws, alleen de rij werd korter.
  void _plekVerschoven(_Session s, int naar) {
    if (s.zagIndex == s.index) s.zagIndex = naar;
    if (s.eindVoor == s.index) s.eindVoor = naar;
    if (s.versie case final v? when v.index == s.index) s.versie = (index: naar, anker: v.anker, id: v.id);
    s.index = naar;
  }

  /// Het nummer op de plek van [s] staat klaar, stil, op 0:00 — nog niet geopend, dus het telt ook nog niet als
  /// gespeeld. Met [opnieuw] opent "verder" het ([_Session.teOpenen]).
  void _staatKlaar(_Session s, {required bool opnieuw}) {
    final id = s.queue.elementAtOrNull(s.index);
    s
      ..zagIndex = s.index
      ..zagBeurt = s.beurt
      ..hoogstePositie = Duration.zero
      ..duur = id == null ? null : catalog.track(id)?.duration;
    _zag(s, speelt: false, positie: Duration.zero);
    _meldStil(s, 0);
    s.teOpenen = opnieuw;
    bijStand?.call();
  }

  /// De speaker van [s] stil, met wie via de pc meespeelt: hij hoort niet verder te spelen met een nummer dat weg is.
  Future<void> _zwijg(_Session s) async {
    for (final v in _volgersVan(s.renderer.id)) {
      unawaited(_volgerDoet(v, 'pause', null));
    }
    try {
      await _voor(s.renderer).stop(s.renderer);
    } catch (e) {
      _log?.line('stil krijgen van ${s.renderer.name} lukte niet: $e');
    }
  }

  void _rijGemeld(_Session s) {
    bijStand?.call();
    _rijVeranderd(s);
    _meldRadio(s);
    _bewaarSessies();
  }

  /// De wachtrij van een speaker met een sessie, en waar hij is. Null zonder sessie.
  ({List<String> rij, int index})? rijVan(String deviceId) {
    final s = _sessies[deviceId];
    // Tussendoor ([tussendoor]): de rij die terugkomt, niet de kopie die je even hoort.
    final td = _tussendoor[deviceId];
    if (td != null && s != null) return (rij: List.unmodifiable(td.queue), index: td.index);
    return s == null ? null : (rij: List.unmodifiable(s.queue), index: s.index);
  }

  /// Tot welke frequentie (0 = geen) en diepte een speaker het origineel neemt — voor "omgezet" op de zonekaart
  /// (zones, stap 3). Null als de pc de speaker niet kent.
  ({int rate, int bits})? plafondVan(String id) {
    final r = _renderers[id];
    return r == null ? null : (rate: r.maxSampleRate, bits: r.maxBitDepth);
  }

  /// Naar het nummer op [plek] in de wachtrij van de speaker. Met [trackId]: dat nummer, ook als de rij
  /// intussen verschoof ([plekVoorNummer]).
  Future<void> springNaar(String deviceId, int plek, {String trackId = ''}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    _zonderTussendoor(s);
    final i = plekVoorNummer(s.queue, plek, trackId);
    if (i < 0) throw StateError('Dat nummer staat niet meer in de wachtrij.');
    s.index = i;
    await _openCurrent(s);
  }

  /// Een nummer dat nog komt uit de wachtrij van de speaker halen.
  Future<void> haalUit(String deviceId, int plek, {String trackId = ''}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    _zonderTussendoor(s);
    final i = plekVoorNummer(s.queue, plek, trackId);
    if (i < 0 || i == s.index) throw StateError('Dat nummer staat niet (meer) in wat er nog komt.');
    s.queue.removeAt(i);
    if (i < s.index) s.index--;
    if (i == s.index + 1) await _armNext(s);
    bijStand?.call();
    _rijVeranderd(s);
    _meldRadio(s);
  }

  /// Een nummer in de wachtrij van de speaker verplaatsen, van [van] naar [naar].
  Future<void> verplaats(String deviceId, int van, int naar, {String trackId = ''}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    _zonderTussendoor(s);
    final i = plekVoorNummer(s.queue, van, trackId);
    if (i < 0 || i == s.index || naar < 0 || naar >= s.queue.length) {
      throw StateError('Dat nummer staat niet (meer) in wat er nog komt.');
    }
    final volgendeWas = s.queue.elementAtOrNull(s.index + 1);
    final id = s.queue.removeAt(i);
    s.queue.insert(naar, id);
    if (i < s.index && naar >= s.index) {
      s.index--;
    } else if (i > s.index && naar <= s.index) {
      s.index++;
    }
    if (s.queue.elementAtOrNull(s.index + 1) != volgendeWas) await _armNext(s);
    bijStand?.call();
    _rijVeranderd(s);
    _meldRadio(s);
  }

  /// [id] meteen, en de rest laten staan ("Nu spelen, rest laten staan").
  Future<void> speelNu(String deviceId, String id) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    _zonderTussendoor(s);
    for (var i = s.queue.length - 1; i > s.index; i--) {
      if (s.queue[i] == id) s.queue.removeAt(i);
    }
    s.queue.insert(s.index + 1, id);
    s.index++;
    await _openCurrent(s);
  }

  // ── Tussendoor beluisteren ─────────────────────────────────────────────────

  /// Een klaargezette kopie beluisteren op een speaker, zonder zijn rij weg te gooien (Saber, 26-10-2026: "als ik
  /// luister op de kef op de kef … men liedje hervatten en men wachtrij moet er nog staan"). De sessie blijft dezelfde
  /// — een radio erop hoort niet dat hij weg is ([_meldRadio]) en vult de bewaarde rij gewoon aan ([voegToe]) — maar
  /// speelt even [b] (`kandidaat-…`, de nieuwe kopie) of [a] (het nummer zelf), A/B op dezelfde seconde
  /// ([tussendoorAB]). [tussendoorKlaar] zet de rij terug, op het nummer en de seconde waar hij was.
  Future<void> tussendoor(String deviceId, {required String a, required String b}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    var td = _tussendoor[deviceId];
    if (td == null) {
      final plek = s.klok?.plekNu?.positieMs ?? s.positie?.inMilliseconds ?? 0;
      td = _Tussendoor(queue: List.of(s.queue), index: s.index, positieMs: plek, speelde: s.speelt ?? true, a: a, b: b);
      _tussendoor[deviceId] = td;
    }
    td.opB = true;
    _log?.line('tussendoor op ${s.renderer.name}: B ($b); de rij (${td.queue.length}, nummer ${td.index + 1}) wacht '
        'op ${_sec(Duration(milliseconds: td.positieMs))}');
    await _speelTussendoor(s, b, vanafMs: 0);
  }

  /// A en B wisselen bij het tussendoor beluisteren op een speaker, op dezelfde seconde.
  Future<void> tussendoorAB(String deviceId) async {
    final s = _sessies[deviceId];
    final td = _tussendoor[deviceId];
    if (s == null || td == null) throw StateError('Er wordt op die speaker niets tussendoor beluisterd.');
    final pos = await _voor(s.renderer).positionInfo(s.renderer).catchError((_) => null);
    td.opB = !td.opB;
    final plek = pos?.position?.inMilliseconds ?? s.positie?.inMilliseconds ?? 0;
    _log?.line('tussendoor op ${s.renderer.name}: ${td.opB ? 'B' : 'A'} op ${_sec(Duration(milliseconds: plek))}');
    await _speelTussendoor(s, td.opB ? td.b : td.a, vanafMs: plek);
  }

  /// Tussendoor stoppen: de rij terug, op het nummer en de seconde waar hij was. [hervat] = false: daar op pauze.
  Future<void> tussendoorKlaar(String deviceId, {bool hervat = true}) async {
    final s = _sessies[deviceId];
    final td = _tussendoor.remove(deviceId);
    if (s == null || td == null) return;
    s.queue = td.queue;
    s.index = td.index.clamp(0, td.queue.isEmpty ? 0 : td.queue.length - 1);
    final spelen = hervat && td.speelde;
    _log?.line('tussendoor op ${s.renderer.name} klaar: terug naar nummer ${s.index + 1} op '
        '${_sec(Duration(milliseconds: td.positieMs))}${spelen ? '' : ' (op pauze)'}');
    await _openCurrent(s);
    bijStand?.call();
    _rijVeranderd(s);
    if (td.positieMs > 3000 || !spelen) {
      Timer(spoelNa, () async {
        if (!identical(_sessies[s.renderer.id], s)) return;
        try {
          if (td.positieMs > 3000) {
            s.hoogstePositie = Duration(milliseconds: td.positieMs);
            await _voor(s.renderer).seek(s.renderer, Duration(milliseconds: td.positieMs));
          }
          if (!spelen) await _weerOpPauze(s, td.positieMs);
          _meldStil(s, td.positieMs);
        } catch (_) {/* dan speelt hij vanaf het begin van het nummer: niets kwijt */}
      });
    }
  }

  /// Is er op [deviceId] iets tussendoor te horen, en is dat B?
  ({bool opB})? tussendoorVan(String deviceId) {
    final td = _tussendoor[deviceId];
    return td == null ? null : (opB: td.opB);
  }

  final _tussendoor = <String, _Tussendoor>{};

  // ── Versies (versies.dart) ────────────────────────────────────────────

  /// Welke versie er voor een nummer speelt als je niets kiest: het id van die versie, of [id] zelf. Gezet door de
  /// server (`library.speelPadVoor`).
  String Function(String id)? speelVersie;

  /// Waar het moment [ms] van versie [van] in versie [naar] valt (een vinylrip begint vaak later). Gezet door de server;
  /// zonder: dezelfde ms.
  int Function(String van, String naar, int ms)? versiePlek;

  String _speelId(_Session s, int index, String anker) {
    final v = s.versie;
    if (v != null && v.index == index && v.anker == anker) return v.id;
    return speelVersie?.call(anker) ?? anker;
  }

  /// Welke versie er nu klinkt op [deviceId] (het id), of null zonder sessie.
  String? versieVan(String deviceId) {
    final s = _sessies[deviceId];
    final anker = s?.queue.elementAtOrNull(s.index);
    return s == null || anker == null ? null : _speelId(s, s.index, anker);
  }

  /// Een andere versie van het spelende nummer op de speaker (Saber, 26-10-2026: speakers ook, "met ~1 s stilte"): hij
  /// opent [versieId] en spoelt naar hetzelfde moment in de muziek ([versiePlek]). De rij en de radio blijven staan.
  /// [nummer]: van welk nummer het een versie is. Speelt hier intussen iets anders, dan gebeurt er niets (27-12-2026).
  Future<void> wisselVersie(String deviceId, String versieId, {String nummer = ''}) async {
    final s = _sessies[deviceId];
    if (s == null) throw StateError('Die speaker speelt nu niets.');
    if (_tussendoor.containsKey(deviceId)) throw StateError('Er wordt tussendoor iets beluisterd.');
    final anker = s.queue.elementAtOrNull(s.index);
    if (anker == null) return;
    if (nummer.isNotEmpty && nummer != anker) throw StateError('Dat nummer speelt hier niet (meer).');
    final van = _speelId(s, s.index, anker);
    if (van == versieId) return;
    final pos = await _voor(s.renderer).positionInfo(s.renderer).catchError((_) => null);
    final plek = pos?.position?.inMilliseconds ?? s.klok?.plekNu?.positieMs ?? s.positie?.inMilliseconds ?? 0;
    final speelde = s.speelt ?? true;
    final t0 = _klokUs();
    s.versie = (index: s.index, anker: anker, id: versieId);
    _log?.line('versie op ${s.renderer.name}: ${_naam(van)} → ${_naam(versieId)} op ${_sec(Duration(milliseconds: plek))}');
    await _openCurrent(s);
    bijStand?.call();
    Timer(spoelNa, () async {
      if (!identical(_sessies[s.renderer.id], s)) return;
      // Waar de muziek nu zou zijn: de plek van toen, plus de tijd van het openen, in de nieuwe versie.
      final doel = (versiePlek?.call(van, versieId, plek) ?? plek) + (_klokUs() - t0) ~/ 1000;
      try {
        s.hoogstePositie = Duration(milliseconds: doel);
        await _voor(s.renderer).seek(s.renderer, Duration(milliseconds: doel));
        if (!speelde) await _weerOpPauze(s, doel);
        _meldStil(s, doel);
      } catch (_) {/* dan speelt hij vanaf het begin van het nummer: niets kwijt */}
    });
  }

  /// [id] op de speaker van [s], als enige in zijn rij, vanaf [vanafMs].
  Future<void> _speelTussendoor(_Session s, String id, {required int vanafMs}) async {
    s.queue = [id];
    s.index = 0;
    s.droog = false;
    await _openCurrent(s);
    bijStand?.call();
    if (vanafMs > 3000) {
      Timer(spoelNa, () async {
        if (!identical(_sessies[s.renderer.id], s)) return;
        try {
          s.hoogstePositie = Duration(milliseconds: vanafMs);
          await _voor(s.renderer).seek(s.renderer, Duration(milliseconds: vanafMs));
        } catch (_) {}
      });
    }
  }

  /// Iemand bedient de rij (volgende, springen, weghalen): het tussendoor is dan voorbij, en de rij is weer de rij.
  void _zonderTussendoor(_Session s) {
    final td = _tussendoor.remove(s.renderer.id);
    if (td == null) return;
    s.queue = td.queue;
    s.index = td.index.clamp(0, td.queue.isEmpty ? 0 : td.queue.length - 1);
  }

  /// The Shield gets the whole queue at once — it has a real player and can manage its own gaps.
  /// Gelijk volume voor de Shield: de opgave per nummer (meting, plaatwaarde, stand van deze pc), of
  /// null. Ingehangen vanuit main.dart — daar zitten de bibliotheek en de instellingen. Zie
  /// luidheid_winkel.dart `zenderopgaveVoor`. Statisch: de castmanager wordt pas met de server
  /// gemaakt, en dit hoort één keer bij het opstarten gezet te worden.
  static Map<String, dynamic>? Function(Track t, List<Track> rij, int plek)? luidheidOpgave;

  /// Gelijk volume voor een gewone speaker: hoeveel dB dit nummer krijgt, met de instelling van deze pc. Ook ingehangen
  /// vanuit main.dart. Saber moest op 28-12-2026 bij "Let a Boy Cry" de KEF van 36 naar 73 draaien.
  static double Function(Track t, List<Track> rij, int plek)? gelijkVoor;

  /// Laat de pc de kopie voor het volgende nummer alvast maken (server.dart `maakKlaar`).
  static void Function(String url)? maakKlaar;

  /// De bijstelling voor [t], op plek [index] in [rij], op speaker [r]; null als er niets te doen is. Alleen de drie
  /// nummers ervoor en erna gaan mee: genoeg om te zien of je een plaat op volgorde speelt ([speeltAlsAlbum]).
  double? _gelijkVoor(Renderer r, Track t, List<String> rij, int index) {
    final reken = gelijkVoor;
    if (reken == null || !_transcoder.available || index < 0 || index >= rij.length) return null;
    final stand = DspWinkel.huidige?.standVoor(speakerSleutel(r.id)) ?? VolumeStand.normaal;
    final buurt = <Track>[];
    var plek = 0;
    for (var i = max(0, index - 3); i <= min(rij.length - 1, index + 3); i++) {
      final x = i == index ? t : catalog.track(rij[i]);
      if (x == null) continue;
      if (i == index) plek = buurt.length;
      buurt.add(x);
    }
    final db = luidheidVoorStand(stand, reken(t, buurt, plek));
    return db.abs() < kNulDrempel ? null : db;
  }

  /// Een andere keuze voor gelijk volume: geldt op een speaker vanaf het volgende nummer. Het lopende opnieuw openen
  /// zou je horen.
  void gelijkVeranderd() {
    for (final s in [..._sessies.values]) {
      if (_tussendoor.containsKey(s.renderer.id)) continue;
      for (final v in _volgersVan(s.renderer.id)) {
        v.klaarPaar = null;
      }
      unawaited(_armNext(s).catchError((Object e) {
        _log?.line('gelijk volume: ${s.renderer.name} kreeg het volgende niet opnieuw mee: $e');
      }));
    }
  }

  Future<void> _playOnShield(ShieldTarget shield, List<String> trackIds, int index) async {
    final base = await lanAddressFor(shield.host);
    if (base == null) throw StateError('no route to ${shield.host}');
    // De versie die voor elk nummer speelt (versies.dart).
    final ids = [for (final id in trackIds) speelVersie?.call(id) ?? id];
    final tracks = [for (final id in ids) catalog.track(id)];
    final eqShield = _transcoder.available ? DspWinkel.huidige?.codeVoor(speakerSleutel(shield.id)) : null;
    final lijst = shieldLijst(
      trackIds: ids,
      tracks: tracks,
      // Met een profiel een bewerkte FLAC (standaard Bypass op de Shield: de Sonos Amp doet het werk).
      adres: (id, t) => eqShield == null
          ? 'http://$base:$port/stream/$id.${t.ext}?token=$token'
          : metEq('http://$base:$port/stream/$id.flac?token=$token', eqShield),
      opgave: luidheidOpgave,
    );
    final urls = lijst.urls;
    if (urls.isEmpty) throw StateError('none of those tracks are in the library');

    final first = tracks[index.clamp(0, tracks.length - 1)];
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse('http://${shield.host}:${ShieldTarget.port}/play'));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      // Same reason as the SOAP calls: the Shield's receiver reads Content-Length to know how
      // much body to expect, and a chunked request would arrive as an empty one.
      final payload = utf8.encode(jsonEncode({
        'streamUrls': urls,
        'index': index.clamp(0, urls.length - 1),
        'title': first?.title ?? '',
        'artist': first?.artist ?? '',
        'album': first?.album ?? '',
        // Parallel aan streamUrls; een oudere ontvanger negeert hem.
        if (lijst.luidheid.any((o) => o != null)) 'luidheid': lijst.luidheid,
      }));
      request.contentLength = payload.length;
      request.add(payload);
      final response = await request.close().timeout(const Duration(seconds: 8));
      await response.drain<void>();
      if (response.statusCode != 200) {
        throw StateError('de Shield weigerde het (HTTP ${response.statusCode})');
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _openCurrent(_Session session) async {
    final anker = session.queue.elementAtOrNull(session.index);
    // De versie die voor dit nummer speelt (versies.dart): de rij houdt het nummer zelf, alleen het adres verandert.
    final id = anker == null ? null : _speelId(session, session.index, anker);
    final track = id == null ? null : catalog.track(id);
    if (id == null || track == null) return;
    // Een nummer dat opent, speelt: geen pauze meer om te onthouden ([_Session.gepauzeerd]).
    session.gepauzeerd = false;
    session.teOpenen = false;
    // En de lengte is die van dit nummer; wat de speaker zelf meldt, volgt bij de volgende blik. Anders toonde de kaart
    // de lengte van het vorige nummer tot er iets anders gebeurde (12-12-2026, 3.9.801: "Case Of The Ex", 236 s, stond
    // na de wissel op 225 s), en rekende wie meespeelt het einde met de verkeerde lengte uit.
    session.duur = track.duration;
    // Een nieuw nummer op de speaker: meteen in de zonelijst. Begint hij op een plek (een overdracht), dan op die plek:
    // anders toont de kaart 0:00 tot het spoelen ([spoelEerst]) — 12-12-2026, de proef las daar "op 0 s, bron 34 s".
    if (session.zagIndex != session.index || session.zagBeurt != session.beurt) {
      _zag(session, positie: Duration(milliseconds: session.startPlekMs ?? 0));
    }
    session.startPlekMs = null;
    // En wie meespeelt, wacht op het begin ervan.
    _meldStil(session, 0);

    // Stamped BEFORE the SOAP calls, not after. Opening a track is three round trips of up to eight
    // seconds each, and until this line ran the timestamp still described the PREVIOUS track — so
    // the five-second tick arriving mid-open found the grace period long expired, asked a renderer
    // that had not started yet, was told STOPPED, and advanced again. The track being opened was
    // skipped without a sound. It is set again after the calls land, so the grace period is measured
    // from when the speaker actually got the track.
    session.startedAt = DateTime.now();

    final gelijk = _gelijkVoor(session.renderer, track, session.queue, session.index);
    final url = await _streamUrlFor(
        id, track.ext, session.renderer, track.sampleRate, track.bitsPerSample, gelijk: gelijk);
    session.eqCode = _eqVoor(session.renderer);
    final hoes = await _artUrlFor(id, session.renderer);
    Future<void> open() => _voor(session.renderer).playUrl(
          session.renderer,
          url,
          title: track.title,
          artist: track.artist,
          album: track.album,
          mime: _mimeVoor(track.ext, session.renderer, gelijk),
          artUrl: hoes,
          duration: track.duration,
        );
    try {
      await open();
    } catch (e) {
      // Eén keer opnieuw, na een tel. Saber, 22-10-2026, over de KEF: "bij de eerste keer heeft hij een HTTP fout …
      // bij de 2de keer pas ging het" — de tweede tik deed precies dit. Opnieuw openen is onschuldig: dezelfde url,
      // en een speaker die de eerste toch nam, begint hem gewoon opnieuw.
      _log?.line('openen op ${session.renderer.name} mislukte ($e) — over ${kOpnieuwOpenen.inMilliseconds} ms nog eens');
      await Future<void>.delayed(kOpnieuwOpenen);
      if (!identical(_sessies[session.renderer.id], session)) throw StateError('intussen iets anders gekozen');
      await open();
    }
    session.startedAt = DateTime.now();
    session.currentUrl = url;
    session.nextUrl = null;
    // Een nieuw nummer begint weer bij nul, dus het ijkpunt voor de terugval ook. Zou dit blijven staan,
    // dan zou de vorige lengte de eerstvolgende meting al als "teruggevallen" laten tellen.
    session.hoogstePositie = Duration.zero;
    _log?.line('open idx=${session.index}/${session.queue.length} ${_naam(id)}  (${_idVanUrl(url)})');
    // Hij kreeg het nummer en speelt het. Stond de kaart nog op "stil" (de laatste blik zag het vorige nummer eindigen,
    // of een pauze), dan nu "speelt": de eerste [startGrace] kijkt de pc niet, en zo zei de kaart 8,5 s "stil" op 0:00
    // terwijl de KEF allang speelde (12-12-2026, reeks Z; kef_kaart_na_wissel_test.dart).
    // Behalve als je intussen op pauze drukte (hierboven stond [_Session.gepauzeerd] nog uit): dan blijft het "stil",
    // en houdt [_houdPauze] de speaker op pauze (12-12-2026: een pauze precies op de wissel, en de kaart zei 9 s "speelt").
    if (session.speelt == false && !session.gepauzeerd) _zag(session, speelt: true);

    // Hand the renderer the next one straight away, so the gap between two songs is the
    // speaker's own and not a round trip through here.
    await _armNext(session);
  }

  /// Geef de speaker alvast het nummer ná het huidige.
  ///
  /// De URL wordt bewaard, want dit is precies wat de speaker straks zelf gaat spelen zonder het te
  /// melden. Hem terugzien in TrackURI is NODIG om de overgang te zien, maar niet genoeg: een Sonos
  /// meldt hem al zodra hij hem ontvangt. Wat de overgang bewijst staat in [_echtGewisseld].
  Future<void> _armNext(_Session session) async {
    // Met herhalen: bij één nummer hetzelfde nummer, aan het eind bij alles het eerste ([_volgendeIndex]).
    final naar = _volgendeIndex(session);
    final volgend = naar == null ? null : session.queue.elementAtOrNull(naar);
    final nextId = volgend == null ? null : _speelId(session, naar!, volgend);
    final nextTrack = nextId == null ? null : catalog.track(nextId);
    if (nextId == null || nextTrack == null) {
      // Er komt niets meer, maar de speaker had nog iets klaar (herhalen ging uit op het laatste nummer, of het volgende
      // ging weg): weghalen. Anders speelt hij het toch, en staat de zone op een ander nummer dan er klinkt.
      if (session.nextUrl != null) {
        session.nextUrl = null;
        try {
          await _voor(session.renderer).wisVolgende(session.renderer);
          _log?.line('    niets meer na dit nummer: wat klaarstond is weg');
        } catch (e) {
          _log?.line('    wat klaarstond weghalen lukte niet: $e');
        }
      }
      return;
    }
    final gelijk = _gelijkVoor(session.renderer, nextTrack, session.queue, naar!);
    final nextUrl = await _streamUrlFor(
        nextId, nextTrack.ext, session.renderer, nextTrack.sampleRate, nextTrack.bitsPerSample, gelijk: gelijk);
    await _voor(session.renderer).setNextUrl(
      session.renderer,
      nextUrl,
      title: nextTrack.title,
      artist: nextTrack.artist,
      album: nextTrack.album,
      mime: _mimeVoor(nextTrack.ext, session.renderer, gelijk),
      duration: nextTrack.duration,
    );
    session.nextUrl = nextUrl;
    // Een bewerkte of omgezette kopie: nu al maken, niet pas als de speaker erom vraagt.
    if (nextUrl.contains('&cast=1')) maakKlaar?.call(nextUrl);
    _log?.line('    volgende meegegeven: ${_naam(nextId)}  (${_idVanUrl(nextUrl)})');
    for (final v in _volgersVan(session.renderer.id)) {
      unawaited(_volgerKlaarzetten(v, session));
    }
  }

  /// Een andere volgorde voor wat er nog komt, zonder het lopende nummer aan te raken.
  ///
  /// Hiervoor bestond alleen [play], en die opent het huidige nummer opnieuw -- dus druk je tijdens het
  /// casten op shuffle, dan zou het liedje van voren af aan beginnen. Zonder deze weg deed de app iets
  /// ergers: ze schudde haar EIGEN lijst en liet die van de speaker staan. De index die de speaker
  /// terugmeldde wees daarna in twee verschillende lijsten, en dan toont het scherm een ander album dan
  /// er klinkt -- zonder dat er iets hapert of een melding verschijnt.
  ///
  /// De aanroeper zet het spelende nummer op [index]; dat is wat de volgorde hier en daar gelijk houdt.
  Future<void> requeue(String deviceId, List<String> trackIds, int index) async {
    final session = _sessies[deviceId];
    if (session == null || trackIds.isEmpty) return;
    session.queue = List.of(trackIds);
    // Waar staat het nummer dat NU klinkt in de nieuwe lijst? Dat is de index -- ongeacht wat de
    // aanroeper meestuurt. De speaker speelt door, dus de boekhouding hoort zich naar het geluid te
    // voegen en niet andersom. Zo kan één verkeerd gerekende index aan de andere kant hier geen
    // scheefstand meer veroorzaken, en als hij tóch afwijkt staat dat in het logboek.
    final huidig = _idVanUrl(session.currentUrl);
    final plek = huidig == null ? -1 : trackIds.indexOf(huidig);
    session.index = plek >= 0 ? plek : index.clamp(0, trackIds.length - 1);
    session.nextUrl = null;
    _log?.line('wachtrij vervangen: ${trackIds.length} nummers, nu op ${session.index} '
        '${_naam(session.queue.elementAtOrNull(session.index))}'
        '${plek >= 0 && plek != index ? '  (aanroeper zei $index)' : ''}'
        '${plek < 0 ? '  (het spelende nummer zit niet in de nieuwe lijst)' : ''}');
    await _armNext(session);
  }

  /// Is de speaker zelf doorgeschoven naar het nummer dat we hem alvast meegaven?
  ///
  /// De naadloze overgang van SetNextAVTransportURI is onzichtbaar in de transportstatus: PLAYING
  /// blijft PLAYING. Wat wél verandert is TrackURI. Zodra die gelijk is aan de URL die we als "volgende"
  /// hebben doorgegeven, weten we dat de speaker een nummer verder is en verhogen we de index -- en
  /// geven we meteen het nummer daarna mee, zodat de keten niet na twee liedjes ophoudt.
  ///
  /// Dit vervangt de STOPPED-weg niet: een speaker die de volgende-URL niet ondersteunt stopt wél, en
  /// dan is [_maybeAdvance] nog steeds wat de wachtrij doorzet.
  Future<bool> _followedRenderer(_Session session, String? trackUri, Duration? positie) async {
    // Eerst onthouden, en met de waarde van VOOR deze meting verder rekenen -- anders is de terugval
    // die we zoeken al weggeschreven voordat we hem konden zien.
    final top = session.hoogstePositie;
    if (positie != null && positie > top) session.hoogstePositie = positie;
    if (trackUri == null) return false;
    // Een KEF krijgt nooit een volgend nummer vooraf (setNextUrl doet daar niets): hij gaat dus nooit zelf door. Bij één
    // nummer herhalen staat hetzelfde adres "klaar", en een KEF die aan het eind stilstaat, leek dan zelf opnieuw begonnen.
    if (isKef(session.renderer)) return false;
    // Niet binnen de genadeperiode na het openen van een nummer, en dat is niet overdreven
    // voorzichtigheid maar een gemeten fout. Sonos neemt de "volgende"-URL op in zijn EIGEN wachtrij en
    // meldt hem daarna al in TrackURI, terwijl hij nog aan het huidige nummer bezig is. Eén druk op
    // volgende gaf daardoor:
    //
    //     16:09:02  index=4  pos=1s
    //     16:09:04  index=5  pos=1s
    //
    // De positie die dóórloopt in plaats van terug naar nul te springen verraadt het: er wisselde geen
    // nummer, alleen de boekhouding schoof op. Een ECHTE doorschuiving komt altijd aan het eind van een
    // nummer en dus ruim na deze periode, dus dit kost de goede kant niets.
    if (DateTime.now().difference(session.startedAt) < startGrace) return false;
    final volgende = session.nextUrl;
    if (volgende == null || trackUri != volgende) return false;
    // Met herhalen: hetzelfde nummer (één), of het eerste na het laatste (alles).
    final naar = _volgendeIndex(session);
    if (naar == null) return false;
    if (!_echtGewisseld(session, positie, top)) return false;
    _log?.line('volgt speaker: ${session.index} → $naar  ${_naam(session.queue.elementAtOrNull(naar))}');
    _naar(session, naar);
    session.startedAt = DateTime.now();
    session.currentUrl = volgende;
    session.nextUrl = null;
    session.hoogstePositie = Duration.zero;
    // Wat de klok weet, hoort bij het vorige nummer: zonder dit noemde het anker even het nieuwe nummer met
    // de plek van het oude (bijna aan het eind), en spoelde wie meespeelt daarheen.
    session.klok?.verstoord();
    _zag(session, positie: Duration.zero);
    // Alleen de VOLGENDE doorgeven, niet opnieuw openen: de speaker speelt dit nummer al, en er
    // opnieuw een URL op zetten zou hem vanaf nul laten beginnen.
    try {
      await _armNext(session);
    } catch (_) {/* dan stopt de speaker na dit nummer en pakt _maybeAdvance het op */}
    return true;
  }

  /// Is de MUZIEK gewisseld, of alleen de boekhouding van de speaker?
  ///
  /// Dit is de vraag waar het op stukliep. Een Sonos zet de volgende-URL in zijn eigen wachtrij en meldt
  /// hem daarna in TrackURI terwijl het huidige nummer gewoon doorspeelt. "TrackURI is de volgende" was
  /// dus geen bewijs van een overgang maar van een ONTVANGST, en die komt seconden na de start. De
  /// genadeperiode van acht seconden stelde dat alleen maar uit: daarna klopte de voorwaarde nog steeds,
  /// de index schoof op, de app gaf meteen het nummer dáárna mee -- en acht seconden later gebeurde
  /// hetzelfde. Zo wandelde het scherm door de wachtrij terwijl er één nummer speelde. Dat is wat "ik
  /// hoor de Backstreet Boys maar zie Michael Jackson" was.
  ///
  /// Wat een overgang wél verraadt is de positie: die valt terug naar nul. Zolang de klok van de speaker
  /// dóórloopt, speelt hetzelfde nummer nog -- ongeacht welke URI hij noemt.
  bool _echtGewisseld(_Session session, Duration? positie, Duration top) {
    final oordeel = muziekIsGewisseld(
      top: top,
      positie: positie,
      gespeeld: DateTime.now().difference(session.startedAt),
      lengte: catalog.track(session.queue.elementAtOrNull(session.index) ?? '')?.duration,
    );
    if (!oordeel.ja) {
      _zie('nog niet gewisseld: ${oordeel.reden} -- terwijl de speaker de volgende URI al meldt');
      return false;
    }
    _log?.line('wissel gezien: ${oordeel.reden}');
    return true;
  }

  static String _sec(Duration d) => '${d.inSeconds}s';

  /// Hoe een nummer in het logboek heet.
  String _naam(String? id) {
    if (id == null) return '(niets)';
    final t = catalog.track(id);
    return t == null ? id : '${t.artist} - ${t.title}';
  }

  /// De id uit een stream-URL, want de hele URL is drie regels en zegt niet meer.
  String? _idVanUrl(String? url) {
    if (url == null) return null;
    final m = RegExp(r'/stream/([^/.?]+)').firstMatch(url);
    return m?.group(1);
  }

  String _laatsteRegel = '';
  DateTime _laatstGezien = DateTime.fromMillisecondsSinceEpoch(0);

  /// Een waarneming die zichzelf elke twee seconden herhaalt, hooguit twee keer per minuut opschrijven.
  ///
  /// De cijfers eruit gehaald om te vergelijken: "top 12s, nu 12s" en "top 14s, nu 14s" zijn dezelfde
  /// waarneming en horen niet allebei in het logboek. Een gebeurtenis -- een wissel, een opdracht, een
  /// nieuw nummer -- gaat langs deze rem heen, want die is per definitie nieuw.
  void _zie(String regel) {
    final kern = regel.replaceAll(RegExp(r'\d+'), '#');
    final nu = DateTime.now();
    if (kern == _laatsteRegel && nu.difference(_laatstGezien) < const Duration(seconds: 30)) return;
    _laatsteRegel = kern;
    _laatstGezien = nu;
    _log?.line(regel);
  }

  /// The URL to hand the speaker — converted first when the speaker cannot take the original.
  ///
  /// **Twee plafonds, niet één.** Dit keek alleen naar de bemonsteringsfrequentie, en dat is de helft
  /// van het verhaal. Gemeld op een KEF LS50 Wireless II: 32 bit / 384 kHz bleef stil, terwijl die
  /// speaker over het netwerk tot 24 bit / 384 kHz gaat. De frequentie was dus prima; de bitdiepte
  /// niet. Zie [Renderer.maxBitDepth].
  Future<String> _streamUrlFor(
      String id, String ext, Renderer renderer, int sampleRate, int bits, {double? gelijk}) async {
    final base = await _adresVoor(renderer.host);
    final ceiling = renderer.maxSampleRate;
    final bitPlafond = renderer.maxBitDepth;
    // Sonos stops at 48 kHz and SKIPS anything higher — no error, no sound, just nothing. Send
    // it through the converter rather than let a hi-res album play as silence. Een te diepe plaat
    // gedraagt zich net zo: geen fout, geen geluid.
    final grens = castGrenzen(
        sampleRate: sampleRate,
        bits: bits,
        maxSampleRate: ceiling,
        maxBitDepth: bitPlafond);
    final teDiep = grens.bits != bits;
    // Speaker & Room DSP (Saber, 07-12-2026): een speaker met een profiel krijgt een bewerkte FLAC (64-bit float, 24 bit,
    // zelfde frequentie). Een Sonos niet: die krijgt zijn eigen bas/treble (dsp_scherm.dart).
    final eq = _eqVoor(renderer);
    if (eq != null || gelijk != null) {
      probleem = null;
      final plafond = grens.omzetten ? '&maxRate=${grens.rate}&maxBits=${grens.bits}' : '';
      return metGelijk(metEq('http://$base:$port/stream/$id.flac?token=$token$plafond&cast=1', eq), gelijk);
    }
    if (grens.omzetten) {
      if (_transcoder.available) {
        probleem = null;
        // Beide grenzen gaan mee, ook als er maar één overschreden wordt: de omzetter moet weten wat
        // hij mag laten staan.
        // `cast=1` zegt de server WAARVOOR er omgezet wordt. Een speaker krijgt een weggooikopie en
        // wil hem snel; een gekoppeld toestel wil hem klein, want die bytes gaan over iemands
        // databundel. Zie [Omzetrecept] in transcode.dart.
        return 'http://$base:$port/stream/$id.flac'
            '?token=$token&maxRate=${grens.rate}&maxBits=${grens.bits}&cast=1';
      }
      // Hier ging het mis en zei niemand iets. Een Sonos slaat alles boven 48 kHz over zonder
      // foutmelding, dus zonder omzetter stuurden we een bestand waarvan we wisten dat het stil
      // zou blijven. Nu wordt het gezegd — dit is de enige plek die beide helften kent: wat de
      // plaat is, en dat er niets is om hem mee te verlagen.
      probleem = teDiep
          ? 'Deze speaker gaat tot $bitPlafond bit en dit nummer is $bits bit. Zonder ffmpeg op de '
              'pc kan ik het niet omzetten, en dan blijft de speaker stil.'
          : 'Deze speaker gaat tot ${ceiling ~/ 1000} kHz en dit nummer is '
              '${(sampleRate / 1000).round()} kHz. Zonder ffmpeg op de pc kan ik het niet omzetten, '
              'en dan blijft de speaker stil.';
      _log?.line('GEEN OMZETTER: ${bits}bit/${sampleRate}Hz tegen '
          '${bitPlafond}bit/${ceiling}Hz en ffmpeg ontbreekt — $id');
    } else {
      probleem = null;
    }
    // Een formaat dat een speaker niet leest (AIFF, WAV, WavPack, APE …): als FLAC, op dezelfde maat ([alsFlacVersturen]).
    // De Sonos Move stopte op "Sign Of The Times" (AIFF 24/44,1) en de wachtrij sprong door (Saber, 27-11-2026).
    if (alsFlacVersturen(ext) && _transcoder.available) return 'http://$base:$port/stream/$id.flac?token=$token&cast=1';
    return 'http://$base:$port/stream/$id.$ext?token=$token';
  }

  /// Het audiotype dat een speaker voor [ext] hoort: FLAC voor wat [_streamUrlFor] als FLAC stuurt.
  String _mimeVoor(String ext, Renderer r, [double? gelijk]) =>
      mimeForExt(
          (alsFlacVersturen(ext) || gelijk != null || _eqVoor(r) != null) && _transcoder.available ? 'flac' : ext);

  /// De profielcode voor deze speaker, of null: geen profiel, Bypass, bit-perfect, een Sonos, of geen ffmpeg.
  String? _eqVoor(Renderer r) =>
      r.isSonos || !_transcoder.available ? null : DspWinkel.huidige?.codeVoor(speakerSleutel(r.id));

  /// Een profiel of de Bypass is veranderd: elke speaker waarvoor dat iets uitmaakt, begint het spelende nummer opnieuw
  /// op dezelfde plek (Saber, 07-12-2026). Zoals [wisselVersie], maar met hetzelfde nummer.
  void dspVeranderd() {
    for (final s in [..._sessies.values]) {
      if (_tussendoor.containsKey(s.renderer.id) || s.eqCode == _eqVoor(s.renderer)) continue;
      unawaited(_opnieuwOpDezelfdePlek(s).catchError((Object e) {
        _log?.line('dsp: ${s.renderer.name} niet opnieuw geopend: $e');
      }));
    }
  }

  /// De eigen klank van een Sonos, of null (geen Sonos, of hij antwoordt niet).
  Future<SonosKlank?> sonosKlank(String id) async {
    final r = await _renderer(id);
    return r.isSonos ? _upnp.sonosKlank(r) : null;
  }

  /// Zet bas/treble/loudness op een Sonos en geeft terug wat hij daarna zelf meldt (teruggelezen, niet aangenomen).
  Future<SonosKlank?> zetSonosKlank(String id, {int? bas, int? treble, bool? loudness}) async {
    final r = await _renderer(id);
    if (!r.isSonos) return null;
    await _upnp.zetSonosKlank(r, bas: bas, treble: treble, loudness: loudness);
    return _upnp.sonosKlank(r);
  }

  /// Desk/wall mode van een KEF, alleen gelezen; null als het geen KEF is of hij niet antwoordt.
  Future<KefKamer?> kefKamer(String id) async {
    final r = await _renderer(id);
    if (!isKef(r)) return null;
    final api = KefApi(r.host);
    try {
      return await api.kamerCorrectie();
    } finally {
      api.sluit();
    }
  }

  Future<void> _opnieuwOpDezelfdePlek(_Session s) async {
    final pos = await _voor(s.renderer).positionInfo(s.renderer).catchError((_) => null);
    final plek = pos?.position?.inMilliseconds ?? s.klok?.plekNu?.positieMs ?? s.positie?.inMilliseconds ?? 0;
    final speelde = s.speelt ?? true;
    final t0 = _klokUs();
    _log?.line('dsp op ${s.renderer.name}: opnieuw op ${_sec(Duration(milliseconds: plek))}');
    await _openCurrent(s);
    bijStand?.call();
    Timer(spoelNa, () async {
      if (!identical(_sessies[s.renderer.id], s)) return;
      final doel = plek + (_klokUs() - t0) ~/ 1000;
      try {
        s.hoogstePositie = Duration(milliseconds: doel);
        await _voor(s.renderer).seek(s.renderer, Duration(milliseconds: doel));
        if (!speelde) await _weerOpPauze(s, doel);
        _meldStil(s, doel);
      } catch (_) {/* dan speelt hij vanaf het begin van het nummer: niets kwijt */}
    });
  }

  Future<String?> _artUrlFor(String id, Renderer renderer) async {
    final track = catalog.track(id);
    if (track == null) return null;
    final snapshot = catalog.snapshot();
    final dto = snapshot.catalog.tracks.where((t) => t.id == id).firstOrNull;
    if (dto?.artworkRef == null) return null;
    final base = await _adresVoor(renderer.host);
    return 'http://$base:$port/art/${dto!.artworkRef}?token=$token';
  }

  /// True while an advance is in flight, so the five-second tick cannot start a second one.
  ///
  /// Every step of an advance is slow — one state query plus three more round trips to open the next
  /// track, each allowed eight seconds — and the timer kept firing straight through it. Two overlapping
  /// advances each move the index, so the queue walks forward faster than the speaker plays it.
  /// Hoe lang een net geopend nummer met rust wordt gelaten voordat de speaker geloofd wordt.
  ///
  /// Eén constante voor beide vragen die erop leunen -- "is hij gestopt?" en "is hij doorgeschoven?" --
  /// want ze beschermen tegen hetzelfde: een renderer die de eerste seconden nog niets zinnigs meldt.
  /// Een Sonos zegt STOPPED terwijl hij de eerste bytes ophaalt, en meldt de volgende-URL al in
  /// TrackURI terwijl hij nog aan het huidige nummer bezig is. Twee keer uitgeschreven zouden ze
  /// uiteen gaan lopen.
  /// Hoe lang na het openen van een nummer een "STOPPED" of een nieuwe TrackURI niet geloofd wordt. Een
  /// toets zet hem op nul.
  final Duration startGrace;

  /// Vlak voor het einde van het nummer ([kEindInZicht]) een KEF om de [kEindTik] vragen of hij klaar is, één keer per
  /// nummer: dan begint het volgende telkens even snel na het einde, in plaats van ergens binnen een seconde.
  void _eindInZicht(_Session s, Duration? positie, Duration? duur) {
    if (!isKef(s.renderer) || s.eindTik != null || s.eindVoor == s.index) return;
    if (positie == null || duur == null || duur <= Duration.zero) return;
    // De klok weet het preciezer dan de plek, die de KEF eens per seconde bijwerkt (als iemand meespeelt).
    final plek = s.klok?.plekNu;
    final nu = plek != null && plek.speelt ? plek.positieMs : positie.inMilliseconds;
    final rest = duur.inMilliseconds - nu;
    if (rest <= 0 || rest > kEindInZicht.inMilliseconds) return;
    final index = s.index;
    s.eindVoor = index;
    final hoogstens = (rest + 4000) ~/ kEindTik.inMilliseconds;
    var tikken = 0;
    _log?.line('einde in zicht op ${s.renderer.name}: nog $rest ms — om de ${kEindTik.inMilliseconds} ms kijken');
    s.eindTik = Timer.periodic(kEindTik, (t) {
      // Het volgende nummer is open (of de sessie is weg, of hij bleef staan): weer om de seconde.
      if (s.index != index || !identical(_sessies[s.renderer.id], s) || ++tikken > hoogstens) {
        t.cancel();
        if (identical(s.eindTik, t)) s.eindTik = null;
        return;
      }
      unawaited(_maybeAdvance(s, tussendoor: true));
    });
  }

  /// Move to the next track once the speaker says it has finished.
  ///
  /// [tussendoor]: een vraag van [_eindInZicht], naast de gewone tijdklok — die telt niet mee voor het volume.
  Future<void> _maybeAdvance(_Session session, {bool tussendoor = false}) async {
    if (session.advancing) return;
    // Een sessie die intussen vervangen of gesloten is, schuift niets meer door.
    if (!identical(_sessies[session.renderer.id], session)) return;
    // Waar de rij nu staat, op schijf als dat veranderde (volgende, vorige, doorgeschoven). Zie [herstelSessies].
    _bewaarSessies();
    // Om de zes tikken (een halve minuut) het volume: dat verandert zelden vanzelf.
    if (!tussendoor && ++session.tikken % 6 == 0) unawaited(_haalVolume(session));
    // Give the renderer a moment after a start before believing "STOPPED" — a Sonos reports
    // exactly that for a second or two while it fetches the first bytes.
    if (DateTime.now().difference(session.startedAt) < startGrace) return;

    session.advancing = true;
    try {
      // Eerst: is de speaker zelf al doorgeschoven? Dan is er niets te doen behalve bijhouden waar hij
      // is. Deze vraag gaat vóór de transportstatus, want in dat geval staat die nog op PLAYING en zou
      // de rest van deze functie niets doen terwijl de index achterloopt.
      final pos = await _voor(session.renderer).positionInfo(session.renderer).catchError((_) => null);
      if (pos != null) _zag(session, positie: pos.position, duur: pos.duration);
      if (!tussendoor) _eindInZicht(session, pos?.position, pos?.duration);
      if (await _followedRenderer(session, pos?.trackUri, pos?.position)) return;

      final state = await _voor(session.renderer).transportState(session.renderer);
      if (state != null) _zag(session, speelt: state.isPlaying);
      _zie('kijk: ${state?.state ?? '?'} pos=${_sec(pos?.position ?? Duration.zero)} '
          'top=${_sec(session.hoogstePositie)} idx=${session.index}/${session.queue.length} '
          'uri=${_idVanUrl(pos?.trackUri) ?? '-'} nu=${_idVanUrl(session.currentUrl) ?? '-'} '
          'volgende=${_idVanUrl(session.nextUrl) ?? '-'}');
      if (state != null && state.isAndereBron && !session.gepauzeerd) {
        // De tv (of een andere ingang) nam de speaker over: voor ons nummer is dat een pauze. Zonder dit begon er vanzelf
        // muziek zodra de tv uitging: dan zegt hij "stopped", en dat leek het einde van het nummer.
        session
          ..gepauzeerd = true
          ..gepauzeerdOpMs = session.positie?.inMilliseconds ?? 0;
        _log?.line('${session.renderer.name} geeft een andere bron (de tv): ons nummer staat op pauze');
        _meldStil(session, session.gepauzeerdOpMs);
      }
      if (state == null || !state.isStopped) return;
      // Jij pauzeerde ([_Session.gepauzeerd]): een KEF zet zichzelf dan na een paar seconden op "stopped", zonder nummer.
      // Dat is geen einde. Doorschuiven speelde het volgende nummer — vier keer na elkaar, telkens na een pauze (cast.log
      // 08-12-2026, 19:49–19:50; Saber, 12-12-2026: "die bleef maar hervatten terwijl ik op pauze/stop klikte").
      if (session.gepauzeerd) {
        _zag(session, speelt: false);
        return;
      }
      // Tussendoor ([tussendoor]): de kopie is uit, en dan wacht hij op je keuze — niet sluiten, niet doorschuiven.
      if (_tussendoor.containsKey(session.renderer.id)) {
        _zag(session, speelt: false);
        return;
      }
      // Met herhalen: hetzelfde nummer opnieuw (één), of na het laatste het eerste (alles).
      final naar = _volgendeIndex(session);
      if (naar == null) {
        if (session.radio != null) {
          // Een radio houdt open: de radio vult de rij aan ([voegToe]), en dan speelt het volgende meteen.
          if (!session.droog) {
            session.droog = true;
            _log?.line('radio droog op ${session.renderer.name}');
            _zag(session, speelt: false);
            _meldRadio(session);
          }
          return;
        }
        _meldStil(session, session.positie?.inMilliseconds ?? 0);
        _sluit(session);
        return;
      }
      final was = session.index;
      _naar(session, naar);
      try {
        await _openCurrent(session);
      } catch (e) {
        // The index had already moved, and the timer throws the error away — so a renderer that
        // refuses the track (a busy Sonos answers "Transition not available" with an HTTP 500) lost
        // that song silently and the next tick took the one after it. Put the queue back where it
        // was and let the next tick try the same track again.
        session.index = was;
        session.startedAt = DateTime.now();
        debugPrint('cast: kon ${session.queue.elementAtOrNull(naar)} niet openen: $e');
      }
    } finally {
      session.advancing = false;
    }
  }

  Future<void> control(String deviceId, String action, {int? value}) async {
    final shield = _shields.where((s) => s.id == deviceId).firstOrNull;
    if (shield != null) {
      if (action == 'stop') await _postShield(shield, '/stop');
      return;
    }
    final renderer = await _renderer(deviceId);
    final sessie = _sessies[renderer.id];
    _log?.line('opdracht $action${value == null ? '' : ' $value'}  '
        '(idx=${sessie?.index ?? -1})');
    if (sessie != null && (action == 'next' || action == 'previous' || action == 'stop')) _zonderTussendoor(sessie);
    switch (action) {
      case 'play':
        if (sessie != null && sessie.teOpenen) {
          // Het nummer waarop je pauzeerde ging weg ([vergeet]): het volgende opent nu pas.
          sessie.gepauzeerd = false;
          if (sessie.droog) {
            sessie.teOpenen = false;
            _meldRadio(sessie, wilVerder: true);
          } else {
            sessie.beurt++;
            await _openCurrent(sessie);
          }
          break;
        }
        if (sessie != null && sessie.gepauzeerd) {
          sessie.gepauzeerd = false;
          final stand = await _voor(renderer).transportState(renderer).catchError((_) => null);
          if (stand != null && (stand.isStopped || stand.isAndereBron)) {
            // Het nummer is weg (de KEF stopte zelf na de pauze, of hij staat op de tv): opnieuw openen, en terug naar waar je pauzeerde.
            final plek = sessie.gepauzeerdOpMs;
            _log?.line('verder na een pauze die stopte: opnieuw openen, naar ${plek ~/ 1000}s');
            await _openCurrent(sessie);
            _spoelStraksNaar(sessie, plek);
            break;
          }
        }
        await _voor(renderer).play(renderer);
        sessie?.klok?.verstoord();
      case 'pause':
        final plek = sessie?.klok?.plekNu;
        try {
          await _voor(renderer).pause(renderer);
        } catch (e) {
          // Een speaker die al stilstaat (gestopt, of zonder nummer) weigert "Pause" (UPnP 701; de Sonos: HTTP 500). Dan is
          // hij al waar je hem wilde (12-12-2026: "Sonos Amp antwoordt niet" bij pauze op een lege Amp).
          final stand = await _voor(renderer).transportState(renderer).catchError((_) => null);
          if (stand == null) rethrow;
          if (stand.isPlaying) {
            // Speelt hij het geluid van de tv (HDMI), dan valt er niets te pauzeren, en dat zeggen we zo — niet "antwoordt
            // niet" (12-12-2026: de Amp speelde de tv, x-sonos-htastream).
            final spoor = (await _voor(renderer).positionInfo(renderer).catchError((_) => null))?.trackUri ?? '';
            if (spoor.startsWith('x-sonos-htastream:')) {
              throw StateError('speelt het geluid van de tv, en dat kan niet gepauzeerd worden');
            }
            rethrow;
          }
          _log?.line('pauze: stond al stil (${stand.state})');
        }
        if (sessie != null) {
          // De plek zoals de kaart hem zag ([_kaartPlekMs]): de laatste blik alleen is tot 5 s oud, en in de eerste 8 s
          // van een nummer nog 0:00, want dan kijkt de pc niet ([startGrace]).
          final ms = plek?.positieMs ?? _kaartPlekMs(sessie);
          sessie
            ..gepauzeerd = true
            ..gepauzeerdOpMs = ms;
          // En de kaart weet het meteen. Anders zei hij "speelt", met een tijd die doorliep, tot de pc weer keek: 1 s
          // bij een KEF, 5 s bij een Sonos, en 6,9 s bij een pauze vlak na "volgende" (12-12-2026, kef_pauze_meet.js).
          _zag(sessie, speelt: false, positie: Duration(milliseconds: ms));
          _meldStil(sessie, ms);
          _houdPauze(renderer, () => identical(_sessies[renderer.id], sessie) && sessie.gepauzeerd);
        }
      case 'stop':
        if (sessie != null) {
          _meldStil(sessie, sessie.klok?.plekNu?.positieMs ?? 0);
          _sluit(sessie);
        }
        await _voor(renderer).stop(renderer);
      case 'next':
        // Eén verder, ook als je één nummer herhaalt (zoals op een toestel: volgende is volgende); aan het eind bij alles
        // herhalen weer het eerste.
        final naar = sessie == null
            ? null
            : volgendeIndex(sessie.index, sessie.queue.length,
                herhaal: herhaalVan(renderer.id) == 'all' ? 'all' : 'off', radio: sessie.radio != null);
        if (sessie != null && naar != null) {
          _naar(sessie, naar);
          await _openCurrent(sessie);
        } else if (sessie != null && sessie.radio != null) {
          // Het laatste nummer van een radio: de radio moet nu iets nieuws geven ([wilVerder]).
          _meldRadio(sessie, wilVerder: true);
        }
      case 'previous':
        if (sessie != null && sessie.index > 0) {
          sessie.index--;
          await _openCurrent(sessie);
        }
      case 'volume':
        if (_groepVan(renderer.id) != null) {
          await _upnp.zetGroepsvolume(renderer, value ?? 50);
        } else {
          await _voor(renderer).setVolume(renderer, value ?? 50);
        }
        if (sessie != null) {
          sessie.volume = value ?? 50;
          bijStand?.call();
        } else if (_volgers[renderer.id] case final v?) {
          v.volume = value ?? 50;
          bijStand?.call();
        }
      case 'seek':
        // Seconds on the wire rather than a formatted time: the phone has a slider, not a clock,
        // and the H:MM:SS the renderer wants is upnp.dart's business.
        //
        // Het ijkpunt voor de terugval verzetten, want anders is achteruit slepen niet te onderscheiden
        // van een nummer dat afliep: allebei valt de positie terug. Zo verzet slepen de meetlat mee.
        sessie?.hoogstePositie = Duration(seconds: value ?? 0);
        await _voor(renderer).seek(renderer, Duration(seconds: value ?? 0));
        if (sessie != null) {
          _meldStil(sessie, (value ?? 0) * 1000);
          // Ook de kaart meteen, niet pas bij het volgende kijken (tot 10 s later: 12-12-2026, de KEF stond op 1:00 en
          // de kaart zei nog 0:06).
          _zag(sessie, positie: Duration(seconds: value ?? 0));
        }
      default:
        throw ArgumentError('unknown action: $action');
    }
    // Wie via de pc meespeelt, doet hetzelfde. Volgende en vorige gaan via het nummer ([_zag]).
    for (final v in _volgersVan(renderer.id)) {
      unawaited(_volgerDoet(v, action, value));
    }
  }

  /// What the speaker is doing, for a device that is holding the remote.
  ///
  /// Everything here is asked of the SPEAKER. A phone that is only steering does not decode the
  /// audio and cannot know the position; the alternative was a bar that crawled along on a guess,
  /// which is a lie you can sit and watch.
  ///
  /// Every field is optional on purpose. A renderer that answers some questions and not others is
  /// ordinary, and "no volume" must not cost you the play button.
  /// [withVolume] because this is polled while a bar moves on screen, and an embedded UPnP stack is
  /// not a web server. Volume almost never changes on its own, so asking for it every two seconds
  /// is a third more traffic to the speaker for an answer that is nearly always the same one.
  Future<Map<String, dynamic>> status(String deviceId, {bool withVolume = false}) async {
    final out = <String, dynamic>{'casting': false, if (probleem != null) 'probleem': probleem};
    // A Shield runs our own receiver and reports through the shared state, not through UPnP.
    if (_shields.any((s) => s.id == deviceId)) return out;

    final Renderer renderer;
    try {
      renderer = await _renderer(deviceId);
    } catch (_) {
      return out; // gone from the network; the caller shows its own last known state
    }
    final session = _sessies[renderer.id];
    out['casting'] = session != null;
    // Alle drie tegelijk gestart en pas daarna afgewacht: drie ronden naar een embedded stack, één na
    // de ander, is bijna een seconde — en dit wordt gepolst terwijl iemand naar een voortgangsbalk kijkt.
    //
    // Bewust drie losse futures en geen Future.wait met een lijst. Die geeft een List<Object?> terug, en
    // dan is elk element een `as`-cast die de compiler niet kan nakijken. Precies dat ging mis toen
    // positionInfo er een veld bij kreeg: de cast bleef op het oude record staan, de analyzer zag niets,
    // en élke statusvraag over een échte speaker klapte met een 500. De app las dat als "niet
    // bereikbaar", en dan vallen volgende en vorige dood terwijl de muziek doorloopt. Zo geschreven
    // klaagt de compiler de volgende keer wél.
    final bediening = _voor(renderer);
    final posF = bediening.positionInfo(renderer).catchError((_) => null);
    final stateF = bediening.transportState(renderer).catchError((_) => null);
    final volF = withVolume ? bediening.getVolume(renderer).catchError((_) => null) : null;
    final pos = await posF;
    final state = await stateF;
    final volume = volF == null ? null : await volF;
    if (pos != null) {
      // Ontbreekt de klok, dan blijft het veld weg in plaats van nul te worden -- de telefoon leest een
      // ontbrekend veld als "onbekend" en een nul als "terug bij het begin".
      final p = pos.position;
      if (p != null) out['positionMs'] = p.inMilliseconds;
      out['durationMs'] = pos.duration.inMilliseconds;
    }
    if (state != null) out['playing'] = state.isPlaying;
    if (volume != null) out['volume'] = volume;

    // Ook hier kijken of de speaker zelf is doorgeschoven, en niet alleen in de tijdklok van vijf
    // seconden. De positie is net al opgehaald, dus dit kost geen ronde extra -- en een telefoon polst
    // elke twee seconden. Gemeten op de KEF: de positie klapte van 209 naar 1 seconde terwijl de index
    // nog op het vorige nummer stond; die achterstand is nu twee tellen in plaats van vijf.
    //
    // Het antwoord wordt NA deze vraag samengesteld: eerst bijwerken, dan vertellen. Andersom zou deze
    // poll nog de oude index melden en pas de volgende de nieuwe.
    if (session != null) await _followGuarded(session, pos?.trackUri, pos?.position);
    final nu = _sessies[renderer.id];
    if (nu != null) {
      _zag(nu, positie: pos?.position, duur: pos?.duration, speelt: state?.isPlaying);
      out['index'] = nu.index;
      out['queueLength'] = nu.queue.length;
      final tid = nu.queue.elementAtOrNull(nu.index);
      out['trackId'] = tid;

      // Wat de speaker niet weet, weet de bibliotheek wel.
      //
      // Een Sonos geeft geen tracklengte terug -- TrackDuration blijft leeg of nul -- en zonder lengte
      // heeft de voortgangsbalk geen eindpunt en valt er niet in te slepen. Gemeten naast elkaar: de
      // KEF meldt hem wel, de Move niet. Dat is geen fout van de app maar wel iets wat de app kan
      // oplossen, want dit is een nummer van deze pc en zijn lengte staat in de catalogus.
      //
      // Alleen INVULLEN wat ontbreekt, nooit overschrijven. Wat de speaker zelf zegt gaat over het
      // bestand zoals hij het ontvangt, en dat kan korter zijn dan het origineel: een hi-res album gaat
      // voor een Sonos door de omzetter heen.
      if (((out['durationMs'] as int?) ?? 0) <= 0) {
        final lengte = tid == null ? null : catalog.track(tid)?.duration;
        if (lengte != null && lengte > Duration.zero) out['durationMs'] = lengte.inMilliseconds;
      }
    }
    return out;
  }

  /// [_followedRenderer] met hetzelfde slot als de tijdklok ervoor.
  ///
  /// Nodig omdat de status door meerdere toestellen tegelijk gepolst wordt: twee overlappende
  /// doorschuivingen verhogen allebei de index en dan loopt de wachtrij sneller dan de speaker speelt --
  /// exact de fout die de tijdklok eerder maakte en waarvoor [_Session.advancing] bestaat (per speaker).
  Future<void> _followGuarded(_Session session, String? trackUri, Duration? positie) async {
    // Geen `trackUri == null` meer als afslag hierboven: de positie moet óók onthouden worden als de
    // speaker even geen URI meldt, anders mist de terugval straks zijn ijkpunt.
    if (session.advancing) return;
    session.advancing = true;
    try {
      await _followedRenderer(session, trackUri, positie);
    } catch (_) {/* een mislukte doorschuiving mag geen statusvraag laten klappen */} finally {
      session.advancing = false;
    }
  }

  Future<void> _postShield(ShieldTarget shield, String path) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse('http://${shield.host}:${ShieldTarget.port}$path'));
      final response = await request.close().timeout(const Duration(seconds: 5));
      await response.drain<void>();
    } catch (e) {
      debugPrint('shield $path failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  /// De naam van elke speaker die ooit gevonden werd — ook als hij nu weg is, voor een melding die zegt wélke.
  final Map<String, String> _namen = {};

  Future<Renderer> _renderer(String id) async {
    final known = _renderers[id];
    if (known != null) return known;
    await devices();
    final found = _renderers[id];
    // Met de naam (24-10-2026: de Sonos Move sliep, en de melding zei "Sonos Amp antwoordt niet").
    if (found == null) throw StateError('${_namen[id] ?? 'Die speaker'} is niet (meer) op het netwerk — staat hij aan?');
    return found;
  }

  /// Voor een toets: deze speakers kent hij al (zonder op het netwerk te zoeken).
  @visibleForTesting
  void kenSpeakersVoorToets(List<Renderer> r) => _renderers = {for (final x in r) x.id: x};

  /// Voor een toets: met welke instellingen de klok van speaker [id] rekent (zie `speaker_klok.dart`).
  @visibleForTesting
  ({int houdMs, int korrelMs, bool gericht})? klokProfielVoorToets(String id) {
    final k = _sessies[id]?.klok?.schatting;
    return k == null ? null : (houdMs: k.houdMs, korrelMs: k.korrelMs, gericht: k.gericht);
  }

  /// Voor een toets: één ronde van het bijzetten ([_volgRonde]), nu meteen.
  @visibleForTesting
  void volgRondeVoorToets() => _volgRonde();

  /// Voor een toets: wat de tijdklok van vijf seconden doet, nu meteen, voor elke speaker.
  @visibleForTesting
  Future<void> tikVoorToets() async {
    for (final s in _sessies.values.toList()) {
      await _maybeAdvance(s);
    }
  }

  void dispose() {
    _kef.sluit();
    _cast.sluit();
    _volgTik?.cancel();
    for (final v in _volgers.values) {
      v.klok?.stop();
    }
    unawaited(_radioGebeurtenis.close());
    _zoeker?.cancel();
    _groepKijker?.cancel();
    for (final s in _sessies.values) {
      s.advance?.cancel();
      s.eindTik?.cancel();
      s.klok?.stop();
    }
    _sessies.clear();
  }
}

/// Wat een speaker speelde toen er tussendoor iets beluisterd werd ([CastManager.tussendoor]).
class _Tussendoor {
  _Tussendoor({required this.queue, required this.index, required this.positieMs, required this.speelde,
      required this.a, required this.b});
  final List<String> queue;
  int index;
  final int positieMs;
  final bool speelde;
  final String a, b;
  bool opB = true;
}

/// Een speaker die via de pc met een speaker van een ander merk meespeelt ([CastManager.groepeer], speaker_volger.dart).
class _Volger {
  _Volger(this.renderer, this.leider);

  final Renderer renderer;

  /// Het renderer-id van de leider.
  final String leider;

  /// Het nummer (de versie) dat hij van ons speelt, of null; en welke beurt van de leider ([_Session.beurt]).
  String? trackId;
  int beurt = 0;

  /// Zijn eigen plek, zoals die van de leider ([SpeakerKlok]).
  SpeakerKlok? klok;

  /// Hoeveel vóór de plek van de leider hij gespoeld wordt (geleerd: [leerVoorsprong]).
  int voorsprongMs = kVoorsprongStart;

  /// Hoe vaak hij in dit nummer gespoeld is, en wanneer het laatst (µs, pc-klok).
  int pogingen = 0;
  int gespoeldOpUs = 0;

  /// Na het spoelen: de eerstvolgende meting zegt hoeveel de voorsprong moet veranderen.
  bool naSpoelen = false;

  /// Door ons gepauzeerd (met de leider mee): alleen dan "verder".
  bool gepauzeerd = false;

  /// Een opdracht onderweg: de ronde laat hem dan met rust.
  bool bezig = false;

  /// Wachten tot hier (µs) of hij zelf naar het volgende nummer gaat; en na een mislukte poging pas weer na [opnieuwNaUs].
  int? wachtTotUs;
  int opnieuwNaUs = 0;

  /// Welk paar (huidig > volgend) er het laatst klaargezet is.
  String? klaarPaar;

  int? volume;
}

/// Hoe lang na een pauze de pc nakijkt of de speaker echt stilstaat ([CastManager._houdPauze]).
const kPauzeNakijken = Duration(seconds: 2);

/// Hoe vaak de pc na een start met `vanafMs` spoelt ([CastManager._spoelNaStart]), en hoever de speaker daarna naast de
/// bron mag staan (ms).
const kSpoelPogingen = 3;
const kSpoelMarge = 2500;

class _Session {
  _Session({required this.renderer, required this.queue, required this.index, this.alsZone = false});

  final Renderer renderer;

  /// Gestart vanuit de zones: loopt naast de andere sessies door. Zie [CastManager.play].
  final bool alsZone;

  /// Met welk profiel het spelende nummer geopend werd ([CastManager.dspVeranderd]).
  String? eqCode;

  /// "Shuffle alles" vanuit de zones: dan schuift wat elders opent naar achteren ([CastManager.schuifNaarAchteren]). Een
  /// album of een afspeellijst speelt in zijn volgorde.
  bool geschud = false;

  /// De tijdklok die het volgende nummer stuurt, en het slot ertegen dat twee doorschuivingen elkaar
  /// kruisen (vroeger één voor de hele castmanager; nu per speaker).
  Timer? advance;
  bool advancing = false;
  int tikken = 0;

  /// Vlak voor het einde vaker vragen ([CastManager._eindInZicht]): de tijdklok daarvoor, en voor welk nummer (index)
  /// hij al liep — één keer per nummer.
  Timer? eindTik;
  int eindVoor = -1;

  /// Hoe vaak het huidige nummer opnieuw begon (herhalen, [CastManager._naar]): de plek in de rij blijft dan dezelfde,
  /// en toch moet wie meespeelt mee opnieuw beginnen. [zagBeurt]: wat [CastManager._zag] het laatst zag.
  int beurt = 0;
  int zagBeurt = 0;

  /// Het volume van de speaker (0–100), als hij het meldt.
  int? volume;

  /// Niet final: shuffle tijdens het casten geeft een andere volgorde voor wat er nog komt. Zie
  /// [CastManager.requeue].
  List<String> queue;
  int index;
  DateTime startedAt = DateTime.now();

  /// De URL's die deze speaker gekregen heeft voor het huidige en het volgende nummer.
  ///
  /// Nodig om te ZIEN dat de speaker zelf is doorgeschoven. De app geeft het volgende nummer alvast
  /// mee zodat er geen gat valt tussen twee liedjes, en dan gaat een Sonos van PLAYING naar PLAYING
  /// zonder ooit STOPPED te zeggen. Wie alleen op STOPPED let, loopt vanaf dat moment één nummer
  /// achter: de speaker speelt nummer 2, de app toont nummer 1, en "volgende" gaat naar het nummer dat
  /// al klinkt. Bij één album valt dat nauwelijks op, bij shuffle-all is elk nummer een ander album.
  String? currentUrl, nextUrl;

  /// De hoogste positie die op DIT nummer gezien is.
  ///
  /// Dit is wat een echte nummerwissel verraadt. Een speaker die van nummer wisselt begint opnieuw te
  /// tellen, dus de positie valt terug van bijna-de-hele-lengte naar nul. Zolang die terugval niet is
  /// gezien, klinkt hetzelfde nummer nog -- wat de speaker verder ook beweert.
  ///
  /// Het hoogste in plaats van het laatste, zodat één rare meting tussendoor niets kapotmaakt.
  Duration hoogstePositie = Duration.zero;

  /// Wat de speaker het laatst zei, en wanneer. Zie [CastManager.laatsteStand].
  bool? speelt;
  Duration? positie, duur;
  int? gezienOp;

  /// Hoe lang dit nummer op deze speaker werkelijk klonk, of het al meetelde, en vanaf waar verder geteld wordt
  /// ([CastManager._telLuistertijd]).
  Duration geluisterd = Duration.zero;
  bool geteld = false;
  Duration? telPlek;
  int? telUs;

  /// De index bij de laatste melding naar buiten: een nieuw nummer is ook iets nieuws.
  int zagIndex = -1;

  /// Samen spelen (stap 3.3): waar de speaker op de ms is ([SpeakerKlok]), zolang er toestellen meespelen.
  SpeakerKlok? klok;

  /// Wanneer de klok het laatst in cast.log stond, en met welke stand.
  String klokLogStand = '';
  int klokLogOp = 0;

  /// Hij gaat stilstaan op deze plek (ms) en de klok weet het nog niet: wat het anker dan zegt.
  int? stilVoorKlok;

  /// Net een breuk: wacht tot bekend is welk nummer er speelt. Zie [CastManager._naBreuk].
  bool wachtOpNummer = false;

  /// Nog aan het laden en spoelen (zie [CastManager.play] met `vanafMs`): nog geen anker.
  bool aanloop = false;

  /// Waar [CastManager.play] met `vanafMs` begint (ms): voor de kaart bij het openen, daarna weer null.
  int? startPlekMs;

  /// Jij pauzeerde ([CastManager.control] `pause`), en sindsdien opende er niets: een "stopped" van de speaker is dan geen
  /// einde van het nummer. Een KEF zet zichzelf een paar seconden na een pauze op "stopped", zonder nummer.
  bool gepauzeerd = false;

  /// Waar je pauzeerde (ms): daar gaat "verder" heen als de speaker het nummer intussen kwijt is.
  int gepauzeerdOpMs = 0;

  /// Het nummer op [index] staat klaar maar is nog niet geopend: je pauzeerde, en het nummer waarop hij stond ging weg
  /// ([CastManager.vergeet]). "Verder" opent het.
  bool teOpenen = false;

  /// Een radio van de pc (`speaker_radio.dart`): zijn naam. Null bij een gewone wachtrij.
  String? radio;

  /// Een radiosessie waarvan de rij op is: hij blijft open tot de radio aanvult ([CastManager.voegToe]).
  bool droog = false;

  /// Een versie die je tijdens het spelen koos (versies.dart, [CastManager.wisselVersie]): voor het nummer [anker] op plek
  /// [index] in de rij — een ander nummer speelt weer de versie die je voor de plaat of het nummer koos.
  ({int index, String anker, String id})? versie;
}

extension _ElementAtOrNull<E> on List<E> {
  E? elementAtOrNull(int index) => (index >= 0 && index < length) ? this[index] : null;
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull => isEmpty ? null : first;
}
