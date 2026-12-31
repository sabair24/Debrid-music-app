import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'net.dart';

/// A speaker on the network that can be told to play a URL.
class Renderer {
  const Renderer({
    required this.id,
    required this.name,
    required this.host,
    required this.avTransportUrl,
    this.renderingControlUrl,
    this.model = '',
    this.manufacturer = '',
    this.udn = '',
  });

  /// De eigen naam van het apparaat (`RINCON_…` bij een Sonos, zonder `uuid:`). Een Sonos groepeert op
  /// die naam: een lid krijgt `x-rincon:<udn van de leider>` als bron. Leeg als hij er geen gaf.
  final String udn;

  final String id;
  final String name;
  final String host;
  final String avTransportUrl;
  final String? renderingControlUrl;
  final String model;
  final String manufacturer;

  /// Sonos plays FLAC and ALAC up to 24 bit, but only to 48 kHz — and it *skips* a file above
  /// that rather than downsampling it, so a hi-res album would go quiet track by track with no
  /// error anywhere. Knowing which speakers are Sonos is what lets the stream be converted
  /// before it is sent, instead of the music simply not playing.
  bool get isSonos => manufacturer.toLowerCase().contains('sonos');

  /// Een Nest Mini (of een groep uit Google Home) via Google Cast, zie google_cast.dart.
  bool get isCast => avTransportUrl.startsWith('cast://');

  // Een Cast-speaker tot 96 kHz (Saber, 01-11-2026: "origineel tot 24/96"): daarboven zet de pc om.
  int get maxSampleRate => isSonos ? 48000 : (isCast ? 96000 : 0); // 0 = no known ceiling

  /// Het plafond op de BITDIEPTE, en dat is een andere as dan [maxSampleRate].
  ///
  /// Hier zat een gat waar alleen naar de bemonsteringsfrequentie gekeken werd. Gemeld op een KEF
  /// LS50 Wireless II: een bestand van 32 bit / 384 kHz bleef stil, terwijl 384 kHz voor die speaker
  /// helemaal geen probleem is — KEF geeft zelf op dat hij over het netwerk tot 24 bit / 384 kHz
  /// gaat. Niet de frequentie was te hoog dus, maar de diepte.
  ///
  /// **24 en niet 32, voor élke speaker op het netwerk.** Dit is geen merkkwestie zoals de 48 kHz
  /// van Sonos: er bestaat geen DLNA-profiel voor 32-bits PCM, en er is geen netwerkspeler die het
  /// aanneemt. 32 bit komt uit de studio en uit software; wat er aan de andere kant van een kabel
  /// hangt, houdt op bij 24.
  ///
  /// Dit raakt alleen speakers die via UPnP aangestuurd worden. Een televisie met deze app erop is
  /// geen [Renderer] maar een `ShieldTarget`, en daar gaat het bestand ongemoeid naar libmpv — juist
  /// het punt van die weg.
  int get maxBitDepth => 24;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'model': model,
        'manufacturer': manufacturer,
        // Een KEF die via zijn eigen API speelt (kef.dart): 'kef'. Alleen 'shield' wordt ergens gelezen.
        'kind': isSonos ? 'sonos' : (avTransportUrl.startsWith('kef://') ? 'kef' : (isCast ? 'cast' : 'upnp')),
        if (udn.isNotEmpty) 'udn': udn,
        'maxSampleRate': maxSampleRate,
        'maxBitDepth': maxBitDepth,
      };
}

/// Past deze plaat op deze speaker, en zo nee: waar moet hij dan naartoe?
///
/// **Waarom dit een losse functie is.** Dit is de regel waar het casten stil van blijft, en stil is
/// hier het enige symptoom: een speaker die een bestand niet aankan meldt geen fout, hij speelt
/// gewoon niets. Van buitenaf is dat niet te onderscheiden van een netwerkprobleem, een verkeerd
/// token of een lege wachtrij. Een regel die je in een toets kunt uitschrijven, kun je nakijken.
///
/// Er stonden hier tot nu toe twee assen waarvan er één bekeken werd. Gemeld op een KEF LS50
/// Wireless II: 32 bit / 384 kHz bleef stil, terwijl die speaker over het netwerk tot 24 bit /
/// 384 kHz gaat. De frequentie was dus prima en de diepte niet, en de app keek alleen naar de
/// frequentie.
///
/// [maxSampleRate] 0 betekent "geen bekend plafond" — dan blijft de frequentie zoals hij is.
///
/// [onbekendIsTeVeel] zegt wat een ONBEKENDE frequentie of diepte betekent. Voor een speaker niets
/// (zie hieronder); voor een telefoon op mobiele data juist "zet om naar het plafond". Zonder dat
/// ging op 06-10-2026 een APE van 216 MB (24/192, de catalogus wist het niet) onveranderd over 5G,
/// en werd een WavPack van 32 bit zonder bekende frequentie "16/0": 16 bit, maar op 176,4 kHz.
({bool omzetten, int rate, int bits}) castGrenzen({
  required int sampleRate,
  required int bits,
  required int maxSampleRate,
  required int maxBitDepth,
  bool onbekendIsTeVeel = false,
}) {
  final teHoog = maxSampleRate > 0 &&
      (sampleRate > maxSampleRate || (onbekendIsTeVeel && sampleRate <= 0));
  // Standaard is een onbekende diepte geen te grote diepte. Een catalogus van vóór deze versie geeft
  // 0, en dan hoort er bij een speaker niets omgezet te worden op grond van niets.
  final teDiep = maxBitDepth > 0 &&
      (bits > maxBitDepth || (onbekendIsTeVeel && bits <= 0));
  return (
    omzetten: teHoog || teDiep,
    // Wat niet overschreden wordt, blijft staan. Alleen de diepte verlagen en de frequentie met rust
    // laten is precies wat je wilt voor een speaker die 384 kHz best aankan.
    rate: teHoog ? maxSampleRate : sampleRate,
    // Wordt er tóch omgezet (de frequentie is te hoog) en is de diepte onbekend, dan het plafond en
    // niet 0. Met 0 ging er geen `maxBits` mee, en de pc vulde dan zelf 24 in: in de cd-stand van de
    // telefoon kwam er 24/44.1 uit in plaats van 16/44.1 — gemeten op 06-10-2026 bij zeventien
    // nummers waarvan de diepte door een ID3-blok niet gelezen was. Wat al omgezet wordt, mag het
    // plafond van het doel ook in de diepte halen.
    bits: teDiep ? maxBitDepth : (teHoog && bits <= 0 && maxBitDepth > 0 ? maxBitDepth : bits),
  );
}

/// Where a renderer is in a track — what the queue needs to know to advance.
class TransportState {
  const TransportState(this.state);
  final String state; // PLAYING, PAUSED_PLAYBACK, STOPPED, TRANSITIONING, NO_MEDIA_PRESENT

  bool get isStopped => state == 'STOPPED' || state == 'NO_MEDIA_PRESENT';
  bool get isPlaying => state == 'PLAYING';

  /// Hij geeft het geluid van iets anders ([kAndereBron]).
  bool get isAndereBron => state == kAndereBron;
}

/// De speaker staat op een andere ingang (de tv, een draaitafel): er klinkt iets, maar niet ons nummer. Bewust niet
/// "speelt" en ook niet "gestopt": bij "gestopt" opent de pc het volgende nummer, en dan is het geluid van de tv weg.
const kAndereBron = 'ANDERE_BRON';

/// A minimal UPnP control point: finds MediaRenderers over SSDP and drives them with SOAP.
///
/// Ported from the Kotlin server's `cast/UpnpCast.kt`, which was written against these same two
/// Sonos speakers. Plain UPnP, so it speaks to a Sonos and to the KEF alike — no vendor SDK, no
/// cloud account, and nothing that stops working when a manufacturer changes their API.
class UpnpControlPoint {
  static const _ssdpAddress = '239.255.255.250';
  static const _ssdpPort = 1900;

  static const _searchTargets = [
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'urn:schemas-upnp-org:device:ZonePlayer:1', // Sonos answers to this one
  ];

  /// Broadcast an M-SEARCH and describe whatever answers.
  ///
  /// One socket per network card, not one bound to 0.0.0.0. A multicast datagram sent from the
  /// wildcard address leaves by whichever single interface the routing table prefers, and on a
  /// Windows PC that is very often not the one the speakers are on — a Hyper-V switch, a VPN
  /// adapter or the second of two network cards will happily win. The search then goes out on a
  /// network with nothing on it, and a Sonos that is plugged in and playing simply never appears.
  ///
  /// Asking on every card costs one extra socket each and removes the guess entirely.
  Future<List<Renderer>> discover({Duration timeout = const Duration(seconds: 3)}) async {
    final locations = <String>{};
    final sockets = <RawDatagramSocket>[];
    final group = InternetAddress(_ssdpAddress);

    void collect(RawDatagramSocket s) {
      s.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = s.receive();
        if (packet == null) return;
        final text = utf8.decode(packet.data, allowMalformed: true);
        for (final line in const LineSplitter().convert(text)) {
          if (line.toLowerCase().startsWith('location:')) {
            locations.add(line.substring(9).trim());
          }
        }
      });
    }

    for (final address in await lanAddresses()) {
      try {
        final s = await RawDatagramSocket.bind(InternetAddress(address), 0);
        s.multicastHops = 2;
        collect(s);
        sockets.add(s);
      } on SocketException catch (e) {
        // One card refusing to bind is not a reason to search on none of them.
        debugPrint('SSDP: cannot search from $address: ${e.message}');
      }
    }

    // A machine with no usable card of its own still gets one try the old way.
    if (sockets.isEmpty) {
      try {
        final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)..multicastHops = 2;
        collect(s);
        sockets.add(s);
      } on SocketException catch (e) {
        debugPrint('SSDP discovery failed: ${e.message}');
      }
    }

    if (sockets.isNotEmpty) {
      for (final target in _searchTargets) {
        final message = 'M-SEARCH * HTTP/1.1\r\n'
            'HOST: $_ssdpAddress:$_ssdpPort\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $target\r\n\r\n';
        // Twice: SSDP is UDP, and a single lost packet means a speaker silently doesn't appear.
        for (var i = 0; i < 2; i++) {
          for (final s in sockets) {
            try {
              s.send(utf8.encode(message), group, _ssdpPort);
            } catch (_) {/* that card is not going to answer; the others still might */}
          }
        }
      }
      await Future<void>.delayed(timeout);
    }
    for (final s in sockets) {
      s.close();
    }

    final byHost = <String, Renderer>{};
    await Future.wait(locations.map((location) async {
      final renderer = await _describe(location);
      // Keyed by host: a Sonos answers both search targets, and the KEF advertises more than one
      // device document. Without this the picker shows the same speaker several times.
      if (renderer != null) byHost.putIfAbsent(renderer.host, () => renderer);
    }));
    return byHost.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Fetch a device description and pull out what we need to drive it.
  Future<Renderer?> _describe(String location) async {
    final xml = await _httpGet(location);
    if (xml == null) return null;
    try {
      final document = XmlDocument.parse(xml);
      final uri = Uri.parse(location);
      final base = document.findAllElements('URLBase').firstOrNull?.innerText.trim();
      final root = (base != null && base.isNotEmpty)
          ? base
          : '${uri.scheme}://${uri.host}:${uri.port}';

      String? avTransport;
      String? renderingControl;
      for (final service in document.findAllElements('service')) {
        final type = service.findElements('serviceType').firstOrNull?.innerText ?? '';
        final control = service.findElements('controlURL').firstOrNull?.innerText.trim() ?? '';
        if (control.isEmpty) continue;
        final absolute = control.startsWith('http')
            ? control
            : '${root.replaceAll(RegExp(r'/+$'), '')}/${control.replaceAll(RegExp(r'^/+'), '')}';
        // Match the service name EXACTLY, not by substring. A Sonos exposes both
        // `RenderingControl` and `GroupRenderingControl`, and a `contains` check lets the group
        // service overwrite the real one — after which GetVolume comes back "401 Invalid
        // Action", which reads like a permissions problem and is nothing of the sort.
        switch (_serviceName(type)) {
          case 'AVTransport':
            avTransport = absolute;
          case 'RenderingControl':
            renderingControl = absolute;
        }
      }
      // No AVTransport, nothing to play on. This is what keeps a Philips Hue bridge — which
      // answers SSDP perfectly happily — out of a list of speakers.
      if (avTransport == null) return null;

      final rawName = document.findAllElements('friendlyName').firstOrNull?.innerText.trim() ?? uri.host;
      return Renderer(
        id: uri.host,
        name: _tidyName(rawName),
        host: uri.host,
        avTransportUrl: avTransport,
        renderingControlUrl: renderingControl,
        model: document.findAllElements('modelName').firstOrNull?.innerText.trim() ?? '',
        manufacturer: document.findAllElements('manufacturer').firstOrNull?.innerText.trim() ?? '',
        // De eerste UDN is die van het apparaat zelf; een Sonos Move noemt er nog een tweede (`…_MS`).
        udn: (document.findAllElements('UDN').firstOrNull?.innerText.trim() ?? '').replaceFirst('uuid:', ''),
      );
    } catch (e) {
      debugPrint('could not read $location: $e');
      return null;
    }
  }

  /// `urn:schemas-upnp-org:service:RenderingControl:1` → `RenderingControl`.
  static String _serviceName(String serviceType) {
    final parts = serviceType.split(':');
    return parts.length >= 2 ? parts[parts.length - 2] : serviceType;
  }

  @visibleForTesting
  static String serviceNameForTest(String serviceType) => _serviceName(serviceType);

  /// Sonos names itself "192.168.0.188 - Sonos Move - RINCON_F0F6…". Keep the middle.
  @visibleForTesting
  static String tidyNameForTest(String raw) => _tidyName(raw);

  @visibleForTesting
  static String didlForTest(
    String url, {
    required String title,
    required String artist,
    required String album,
    required String mime,
    String? artUrl,
    Duration? duration,
  }) =>
      _didl(url,
          title: title,
          artist: artist,
          album: album,
          mime: mime,
          artUrl: artUrl,
          duration: duration);

  static String _tidyName(String raw) {
    final trimmed = raw
        .replaceFirst(RegExp(r'^\d+\.\d+\.\d+\.\d+\s*-\s*'), '')
        .replaceFirst(RegExp(r'\s*-\s*RINCON_\w+$'), '')
        .trim();
    return trimmed.isEmpty ? raw : trimmed;
  }

  // ── Transport ────────────────────────────────────────────────────────────

  Future<void> playUrl(
    Renderer renderer,
    String url, {
    required String title,
    required String artist,
    required String album,
    required String mime,
    String? artUrl,
    Duration? duration,
  }) async {
    final metadata = _didl(url,
        title: title, artist: artist, album: album, mime: mime, artUrl: artUrl, duration: duration);
    await _soap(renderer.avTransportUrl, 'AVTransport', 'SetAVTransportURI',
        '<InstanceID>0</InstanceID><CurrentURI>${_escape(url)}</CurrentURI>'
        '<CurrentURIMetaData>${_escape(metadata)}</CurrentURIMetaData>');
    await _soap(renderer.avTransportUrl, 'AVTransport', 'Play',
        '<InstanceID>0</InstanceID><Speed>1</Speed>');
  }

  /// Queue the next track so the gap between songs is the renderer's, not ours.
  Future<void> setNextUrl(
    Renderer renderer,
    String url, {
    required String title,
    required String artist,
    required String album,
    required String mime,
    String? artUrl,
    Duration? duration,
  }) async {
    final metadata = _didl(url,
        title: title, artist: artist, album: album, mime: mime, artUrl: artUrl, duration: duration);
    await _soap(renderer.avTransportUrl, 'AVTransport', 'SetNextAVTransportURI',
        '<InstanceID>0</InstanceID><NextURI>${_escape(url)}</NextURI>'
        '<NextURIMetaData>${_escape(metadata)}</NextURIMetaData>');
  }

  /// Wat er als volgende klaarstond weer weghalen (een lege NextURI): dan houdt hij op na het huidige nummer. Herhalen
  /// dat uitgaat op het laatste nummer had het eerste al klaargezet ([CastManager.zetHerhaal]).
  Future<void> wisVolgende(Renderer renderer) => _soap(renderer.avTransportUrl, 'AVTransport', 'SetNextAVTransportURI',
      '<InstanceID>0</InstanceID><NextURI></NextURI><NextURIMetaData></NextURIMetaData>');

  Future<void> play(Renderer r) =>
      _soap(r.avTransportUrl, 'AVTransport', 'Play', '<InstanceID>0</InstanceID><Speed>1</Speed>');

  Future<void> pause(Renderer r) =>
      _soap(r.avTransportUrl, 'AVTransport', 'Pause', '<InstanceID>0</InstanceID>');

  Future<void> stop(Renderer r) =>
      _soap(r.avTransportUrl, 'AVTransport', 'Stop', '<InstanceID>0</InstanceID>');

  Future<void> setVolume(Renderer r, int volume) async {
    final url = r.renderingControlUrl;
    if (url == null) return;
    await _soap(url, 'RenderingControl', 'SetVolume',
        '<InstanceID>0</InstanceID><Channel>Master</Channel>'
        '<DesiredVolume>${volume.clamp(0, 100)}</DesiredVolume>');
  }

  /// De eigen klank van een Sonos (Speaker & Room DSP, Saber 07-12-2026): bas en treble −10..+10, loudness aan of uit.
  /// Null als hij niet (volledig) antwoordt.
  Future<({int bas, int treble, bool loudness})?> sonosKlank(Renderer r) async {
    final url = r.renderingControlUrl;
    if (url == null) return null;
    int? getal(String? body, String tag) =>
        int.tryParse(RegExp('<$tag>(-?\\d+)</$tag>').firstMatch(body ?? '')?.group(1) ?? '');
    final bas = getal(await _soap(url, 'RenderingControl', 'GetBass', '<InstanceID>0</InstanceID>'), 'CurrentBass');
    final treble =
        getal(await _soap(url, 'RenderingControl', 'GetTreble', '<InstanceID>0</InstanceID>'), 'CurrentTreble');
    final loud = getal(
        await _soap(url, 'RenderingControl', 'GetLoudness', '<InstanceID>0</InstanceID><Channel>Master</Channel>'),
        'CurrentLoudness');
    if (bas == null || treble == null || loud == null) return null;
    return (bas: bas, treble: treble, loudness: loud == 1);
  }

  /// Bas, treble en/of loudness van een Sonos zetten (alleen wat meegegeven is).
  Future<void> zetSonosKlank(Renderer r, {int? bas, int? treble, bool? loudness}) async {
    final url = r.renderingControlUrl;
    if (url == null) return;
    if (bas != null) {
      await _soap(url, 'RenderingControl', 'SetBass',
          '<InstanceID>0</InstanceID><DesiredBass>${bas.clamp(-10, 10)}</DesiredBass>');
    }
    if (treble != null) {
      await _soap(url, 'RenderingControl', 'SetTreble',
          '<InstanceID>0</InstanceID><DesiredTreble>${treble.clamp(-10, 10)}</DesiredTreble>');
    }
    if (loudness != null) {
      await _soap(url, 'RenderingControl', 'SetLoudness',
          '<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredLoudness>${loudness ? 1 : 0}</DesiredLoudness>');
    }
  }

  /// Waar een Sonos zijn andere diensten heeft: dezelfde host en poort als zijn AVTransport.
  static String _sonosBasis(Renderer r) {
    final u = Uri.parse(r.avTransportUrl);
    return '${u.scheme}://${u.host}:${u.port}';
  }

  /// [lid] gaat spelen wat de Sonos met [leiderUdn] speelt, op de seconde gelijk — de Sonossen regelen dat
  /// onderling (Saber, 21-10-2026: "Sonos onderling", "hoorbaar gelijk in één kamer").
  Future<void> voegToeAanGroep(Renderer lid, String leiderUdn) => _soap(lid.avTransportUrl, 'AVTransport',
      'SetAVTransportURI', '<InstanceID>0</InstanceID><CurrentURI>x-rincon:$leiderUdn</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>');

  /// [r] uit zijn groep: weer een Sonos op zichzelf.
  Future<void> maakLosUitGroep(Renderer r) =>
      _soap(r.avTransportUrl, 'AVTransport', 'BecomeCoordinatorOfStandaloneGroup', '<InstanceID>0</InstanceID>');

  /// Hoe de Sonossen nu gegroepeerd zijn, gevraagd aan [eender] welke Sonos (ze kennen het allemaal).
  Future<List<({String leider, List<String> leden})>?> sonosGroepen(Renderer eender) async {
    final body = await _soap('${_sonosBasis(eender)}/ZoneGroupTopology/Control', 'ZoneGroupTopology',
        'GetZoneGroupState', '');
    return body == null ? null : parseSonosGroepen(body);
  }

  /// Het volume van de hele groep waarvan [leider] de leider is (de Sonossen houden de verhouding).
  Future<void> zetGroepsvolume(Renderer leider, int volume) => _soap(
      '${_sonosBasis(leider)}/MediaRenderer/GroupRenderingControl/Control', 'GroupRenderingControl',
      'SetGroupVolume', '<InstanceID>0</InstanceID><DesiredVolume>${volume.clamp(0, 100)}</DesiredVolume>');

  Future<int?> groepsvolume(Renderer leider) async {
    final body = await _soap('${_sonosBasis(leider)}/MediaRenderer/GroupRenderingControl/Control',
        'GroupRenderingControl', 'GetGroupVolume', '<InstanceID>0</InstanceID>');
    final match = RegExp(r'<CurrentVolume>(\d+)</CurrentVolume>').firstMatch(body ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// De groepen uit een GetZoneGroupState-antwoord: per groep de leider en alle zichtbare leden (de
  /// leider erbij), als UDN. Onzichtbare leden (een sub of surround-speakers) tellen niet mee.
  @visibleForTesting
  static List<({String leider, List<String> leden})> parseSonosGroepen(String body) {
    final xml = body
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
    final uit = <({String leider, List<String> leden})>[];
    for (final g in RegExp(r'<ZoneGroup\b([^>]*)>(.*?)</ZoneGroup>', dotAll: true).allMatches(xml)) {
      final leider = RegExp(r'Coordinator="([^"]+)"').firstMatch(g.group(1)!)?.group(1);
      if (leider == null) continue;
      final leden = <String>[];
      for (final m in RegExp(r'<ZoneGroupMember\b([^>]*?)/?>').allMatches(g.group(2)!)) {
        final attr = m.group(1)!;
        if (attr.contains('Invisible="1"')) continue;
        final uuid = RegExp(r'UUID="([^"]+)"').firstMatch(attr)?.group(1);
        if (uuid != null) leden.add(uuid);
      }
      uit.add((leider: leider, leden: leden));
    }
    return uit;
  }

  Future<int?> getVolume(Renderer r) async {
    final url = r.renderingControlUrl;
    if (url == null) return null;
    final body = await _soap(url, 'RenderingControl', 'GetVolume',
        '<InstanceID>0</InstanceID><Channel>Master</Channel>');
    final match = RegExp(r'<CurrentVolume>(\d+)</CurrentVolume>').firstMatch(body ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Jump to a point in the track that is playing.
  ///
  /// REL_TIME, which is the unit every renderer that seeks at all supports; TRACK_NR exists too but
  /// means something else entirely. A renderer that cannot seek answers with a SOAP fault, which
  /// [_soap] already swallows — the scrubber then simply does nothing rather than breaking playback.
  Future<void> seek(Renderer r, Duration to) async {
    await _soap(r.avTransportUrl, 'AVTransport', 'Seek',
        '<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>${upnpTime(to)}</Target>');
  }

  /// Where the speaker is in the track, and how long the track is.
  ///
  /// Asked of the SPEAKER rather than counted here. This device does not decode the audio, so a
  /// timer of its own would drift away from the truth within a minute — and a progress bar you can
  /// watch being wrong is worse than none.
  /// [trackUri] komt uit dezelfde respons en kost dus geen extra ronde. Hij is de enige manier om te
  /// weten WELK nummer er speelt: geeft de app het volgende nummer alvast mee (SetNextAVTransportURI),
  /// dan schuift de speaker zelf door en gaat van PLAYING naar PLAYING zonder ooit STOPPED te zeggen.
  /// Wie op STOPPED wacht om zijn index te verhogen, loopt vanaf dat moment één nummer achter.
  Future<({Duration? position, Duration duration, String? trackUri})?> positionInfo(Renderer r) async {
    final body = await _soap(r.avTransportUrl, 'AVTransport', 'GetPositionInfo',
        '<InstanceID>0</InstanceID>');
    if (body == null) return null;
    return parsePositionInfo(body);
  }

  /// Wat er in een GetPositionInfo-antwoord staat.
  ///
  /// Apart van de SOAP-aanroep zodat de regels hieronder in een test staan in plaats van in een speaker.
  ///
  /// [position] mag null zijn, en dat is het hele punt van deze functie. Eerder gaf dit bestand het hele
  /// antwoord op zodra RelTime ontbrak -- en daarmee ook de TrackURI, terwijl dáár los van de klok
  /// informatie in zit. Een speaker die zijn positie niet meldt werd zo onvolgbaar: de app kon niet
  /// zien dat hij een nummer verder was en bleef achterlopen tot je zelf iets aanraakte.
  ///
  /// Null blijft null en wordt nooit nul. Als nul gelezen zou een gepauzeerde speaker een nummer tonen
  /// dat naar het begin was gesprongen, en de voortgangsbalk zou elke twee seconden met je vinger vechten.
  static ({Duration? position, Duration duration, String? trackUri})? parsePositionInfo(String body) {
    final position = parseUpnpTime(_tag(body, 'RelTime'));
    final duration = parseUpnpTime(_tag(body, 'TrackDuration'));
    final uri = _tag(body, 'TrackURI')?.trim();
    final schoon = (uri == null || uri.isEmpty) ? null : _unescape(uri);
    // Geen klok én geen URI is geen antwoord.
    if (position == null && schoon == null) return null;
    return (position: position, duration: duration ?? Duration.zero, trackUri: schoon);
  }

  /// De URI komt als XML-tekst terug, dus `&amp;` moet weer een `&` worden voordat je hem vergelijkt
  /// met de URL die je zelf verstuurd hebt.
  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  static String? _tag(String body, String name) =>
      RegExp('<$name>([^<]*)</$name>').firstMatch(body)?.group(1);

  /// UPnP wants H:MM:SS, and answers in it. Hours are not optional in the request.
  static String upnpTime(Duration d) {
    final s = d.isNegative ? Duration.zero : d;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${s.inHours}:${two(s.inMinutes % 60)}:${two(s.inSeconds % 60)}';
  }

  /// The other direction, and the reason this is a named function rather than a one-liner: what
  /// comes back is not one format. Renderers answer "0:01:23" and "00:01:23.000", a Sonos uses a
  /// comma for the fraction, and while nothing is loaded most of them answer "NOT_IMPLEMENTED" —
  /// which parsed as zero would draw a track that had jumped back to the start.
  static Duration? parseUpnpTime(String? text) {
    final t = text?.trim() ?? '';
    if (t.isEmpty || t.toUpperCase().startsWith('NOT_IMPL')) return null;
    final parts = t.split(':');
    if (parts.length != 3) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    // The seconds field may carry a fraction; nobody needs it for a scrubber.
    final s = double.tryParse(parts[2].replaceAll(',', '.'));
    if (h == null || m == null || s == null) return null;
    return Duration(hours: h, minutes: m, seconds: s.floor());
  }

  /// What the speaker is doing — used to notice a track ended and send the next one.
  Future<TransportState?> transportState(Renderer r) async {
    final body = await _soap(r.avTransportUrl, 'AVTransport', 'GetTransportInfo',
        '<InstanceID>0</InstanceID>');
    final match = RegExp(r'<CurrentTransportState>(\w+)</CurrentTransportState>').firstMatch(body ?? '');
    return match == null ? null : TransportState(match.group(1)!);
  }

  // ── plumbing ─────────────────────────────────────────────────────────────

  Future<String?> _soap(String controlUrl, String service, String action, String arguments) async {
    final serviceType = 'urn:schemas-upnp-org:service:$service:1';
    final envelope = '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="$serviceType">$arguments</u:$action></s:Body></s:Envelope>';

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.postUrl(Uri.parse(controlUrl));
      final bytes = utf8.encode(envelope);
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
        ..set('SOAPACTION', '"$serviceType#$action"');
      // Content-Length, explicitly. Without it Dart sends the body chunked, and an embedded UPnP
      // stack — Sonos included — simply waits for a length that never comes: the call hangs
      // until it times out, with no error from either side. The same request via curl, which
      // sets a length, returns in 20 ms.
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('SOAP $action -> ${response.statusCode}: ${body.substring(0, body.length.clamp(0, 300))}');
        throw HttpException('Speaker refused $action (HTTP ${response.statusCode})');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _httpGet(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(const Duration(seconds: 5));
      return await response.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// The track's details, in the form a renderer expects.
  ///
  /// Not decoration: without DIDL a Sonos plays the audio but shows "—" where the title, artist
  /// and sleeve should be, on the speaker and in the Sonos app.
  static String _didl(
    String url, {
    required String title,
    required String artist,
    required String album,
    required String mime,
    String? artUrl,
    Duration? duration,
  }) =>
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="dm-0" parentID="-1" restricted="1">'
      '<dc:title>${_escape(title)}</dc:title>'
      '<dc:creator>${_escape(artist)}</dc:creator>'
      '<upnp:artist>${_escape(artist)}</upnp:artist>'
      '<upnp:album>${_escape(album)}</upnp:album>'
      '${artUrl == null ? '' : '<upnp:albumArtURI>${_escape(artUrl)}</upnp:albumArtURI>'}'
      '<upnp:class>object.item.audioItem.musicTrack</upnp:class>'
      // De lengte hoort in het `res`-element, niet in de stream.
      //
      // Gemeten op de Sonos Amp: met een omgezet bestand loopt de positie netjes, maar
      // TrackDuration blijft 0:00:00 — de renderer leest de lengte hiervandaan, en dit attribuut
      // stond er niet. Zonder lengte is er geen voortgangsbalk en geen "hoe lang nog", en de app
      // moet zelf raden wanneer een nummer klaar is.
      '<res protocolInfo="http-get:*:$mime:*"'
      '${duration == null ? '' : ' duration="${upnpTime(duration)}.000"'}'
      '>${_escape(url)}</res>'
      '</item></DIDL-Lite>';

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull => isEmpty ? null : first;
}
