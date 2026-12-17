/// Music kept on this device, for when the PC is not there.
///
/// A copy, not a second library. The PC still owns the files, the tags and the grouping — this
/// holds bytes and an index of which library path they belong to, so that everything upstream keeps
/// working from the catalogue the PC serves. Nothing here decides what an album IS.
///
/// The whole point sits in one place: [localFor]. Playback in this app goes through exactly one
/// choke point, [PlayerStore.mediaResolver], so "play the copy if we have it, otherwise stream"
/// is a single decision rather than a branch in every screen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'flac_frames.dart';
import 'lan/stroomstand.dart' show grensUitUrl;
import 'lan/vaste_naam.dart';
import 'paths.dart';

/// Een vraag aan [adres], met de sleutel uit het adres en in de kop (stap 5 van "verbinden zoals Roon ARC"): het adres
/// komt van de speler, die hem voor mpv in het adres zet; een verzoek kan een kop zetten, en een adres met een sleutel
/// erin belandt in logboeken.
http.Request verzoekZonderSleutel(String adres) {
  final ruw = Uri.parse(adres);
  final sleutel = ruw.queryParameters['token'] ?? '';
  final rest = Map<String, String>.of(ruw.queryParameters)..remove('token');
  final req = http.Request(
      'GET',
      Uri(
        scheme: ruw.scheme,
        host: ruw.host,
        port: ruw.hasPort ? ruw.port : null,
        path: ruw.path,
        queryParameters: rest.isEmpty ? null : rest,
      ));
  if (sleutel.isNotEmpty) req.headers[HttpHeaders.authorizationHeader] = 'Bearer $sleutel';
  return req;
}

/// Achter de handtekening ([OfflineTrack.geluid]) van een kopie die haar tags en hoes nog van de uploader heeft
/// ([OfflineStore.neemOver]): anders dan op de pc, dus thuis op wifi komt de echte.
const kEigenKop = '/eigen kop';

/// One track that lives on this device.
class OfflineTrack {
  const OfflineTrack({
    required this.path,
    required this.file,
    required this.bytes,
    required this.title,
    required this.artist,
    required this.album,
    required this.savedAt,
    this.grensRate = 0,
    this.grensBits = 0,
    this.geluid,
  });

  /// De handtekening van het geluid van het bestand op de pc toen deze kopie kwam (nieuw_op_toestel.dart, [geluidVan]),
  /// of null (van vóór 02-11-2026). Anders dan nu op de pc = daar staat een betere kopie, en die vervangt deze.
  final String? geluid;

  /// The library path, exactly as the PC's catalogue gives it. The key to everything: it is what
  /// [Track.path] holds, so a lookup needs no matching on titles.
  final String path;

  /// Where the bytes are on this device.
  final String file;

  final int bytes;
  final String title;
  final String artist;
  final String album;
  final DateTime savedAt;

  /// Naar welke kwaliteit de pc dit nummer omzette voor het hierheen kwam, of 0 als het het origineel
  /// is. Zie [grens].
  final int grensRate;
  final int grensBits;

  /// Wat er in deze kopie zit als het NIET het bestand van de pc is, of null als het dat wel is.
  ///
  /// **Waarom dit bestaat.** Op mobiele data haalt de telefoon het volgende nummer alvast binnen (zie
  /// `vooruithalen.dart`), en dat gaat via dezelfde weg als het spelen: met de grens van de cd-stand
  /// erop. De kopie is dan 16/44.1. Maar zodra hij speelt, geeft de speler een pad op het toestel in
  /// plaats van een adres met `maxRate=` erin, en las het scherm weer het BESTAND: "FLAC · 24/96".
  /// Gemeld op 06-10-2026 met twee schermafdrukken vanaf 5G — *"sommige nummers worden nog altijd
  /// niet omgezet"* — terwijl `stroom.log` op de pc bij allebei "omgezet naar 16/44100" zei.
  ({int rate, int bits})? get grens =>
      grensRate > 0 ? (rate: grensRate, bits: grensBits < 0 ? 0 : grensBits) : null;

  /// Dezelfde kopie op een andere plek (zie [OfflineStore.verhuisNaarOpenbaar]).
  OfflineTrack metBestand(String nieuw) => OfflineTrack(
        path: path,
        file: nieuw,
        bytes: bytes,
        title: title,
        artist: artist,
        album: album,
        savedAt: savedAt,
        grensRate: grensRate,
        grensBits: grensBits,
        geluid: geluid,
      );

  /// Dezelfde kopie met handtekening [g] ([OfflineStore.zetGeluid]).
  OfflineTrack metGeluid(String g) => OfflineTrack(
        path: path,
        file: file,
        bytes: bytes,
        title: title,
        artist: artist,
        album: album,
        savedAt: savedAt,
        grensRate: grensRate,
        grensBits: grensBits,
        geluid: g,
      );

  Map<String, dynamic> toJson() => {
        'path': path,
        'file': file,
        'bytes': bytes,
        'title': title,
        'artist': artist,
        'album': album,
        'savedAt': savedAt.toUtc().toIso8601String(),
        if (grensRate > 0) 'grensRate': grensRate,
        if (grensRate > 0 && grensBits > 0) 'grensBits': grensBits,
        if (geluid != null) 'geluid': geluid,
      };

  static OfflineTrack? fromJson(Map<String, dynamic> j) {
    // Van vóór 14-10-2026 stond hier het adres van de pc in het pad; zie `vaste_naam.dart`.
    final path = normaliseerPcPad((j['path'] ?? '').toString());
    final file = (j['file'] ?? '').toString();
    if (path.isEmpty || file.isEmpty) return null;
    return OfflineTrack(
      path: path,
      file: file,
      bytes: (j['bytes'] as num?)?.toInt() ?? 0,
      title: (j['title'] ?? '').toString(),
      artist: (j['artist'] ?? '').toString(),
      album: (j['album'] ?? '').toString(),
      savedAt: DateTime.tryParse((j['savedAt'] ?? '').toString()) ?? DateTime(1970),
      grensRate: (j['grensRate'] as num?)?.toInt() ?? 0,
      grensBits: (j['grensBits'] as num?)?.toInt() ?? 0,
      geluid: j['geluid'] is String ? j['geluid'] as String : null,
    );
  }
}

/// A download in flight, so a screen can show it moving.
class OfflineJob {
  OfflineJob(this.verzoek);

  /// Wat er gevraagd is. Blijft bewaard nadat het misging, want anders valt er niets opnieuw te
  /// proberen zonder dat het scherm het adres en de tokens opnieuw moet bouwen.
  final OfflineRequest verzoek;

  String get path => verzoek.libraryPath;
  String get title => verzoek.title;

  /// 0..1, or null while the server has not said how big the file is.
  double? progress;

  /// Waarom het misging, in gewone taal. Zolang dit gevuld is blijft de taak STAAN — dat is het
  /// hele verschil met vroeger, toen hij op hetzelfde moment werd weggegooid en er dus nooit
  /// iemand achter kwam. Zie [OfflineStore.download].
  String? error;
  bool done = false;

  /// Hoeveel bytes er al staan, en hoeveel het er worden. Voor "1,2 van 4,7 GB" — bij een bestand
  /// van gigabytes is een percentage alleen te weinig om te zien of er iets beweegt.
  int gedaan = 0;
  int totaal = 0;

  /// Staat dit nummer nog in de rij, of loopt het al?
  ///
  /// Het verschil hoort op het scherm: een wieltje dat draait voor iets wat nog niet begonnen is
  /// leest als een download die vastzit.
  bool wacht = false;

  /// Loopt hij nu echt? Een mislukte taak staat er nog, maar doet niets.
  bool get bezig => error == null;
}

/// Eén nummer dat opgehaald moet worden, met alles wat [OfflineStore.download] ervoor nodig heeft.
///
/// Bestaat omdat een album als GEHEEL wordt gevraagd. Zonder zoiets moest de aanvrager de nummers
/// zelf één voor één afwachten, en dat is precies waar het misging: die lus stond in de knop op de
/// albumpagina en stopte zodra je die pagina verliet.
/// Wat er opgehaald moet worden. **Zonder adres**, sinds 14-10-2026: dat wordt bij elke poging
/// opnieuw gevraagd ([OfflineStore.adresVoor]). Een album dat thuis begon, had anders het
/// thuisadres van de pc vastgehouden en kwam onderweg niet verder — ook niet via Tailscale.
class OfflineRequest {
  const OfflineRequest({
    required this.libraryPath,
    required this.title,
    required this.artist,
    required this.album,
    this.geluid,
    this.vervang = false,
  });

  final String libraryPath;
  final String title;
  final String artist;
  final String album;

  /// De handtekening van het geluid op de pc ([OfflineTrack.geluid]), of null.
  final String? geluid;

  /// Ook als er al een kopie staat: een betere kopie op de pc vervangt die. De oude speelt tot de nieuwe heel binnen is.
  final bool vervang;
}

/// What this device is holding, and what is on its way.
class OfflineStore extends ChangeNotifier {
  OfflineStore({
    http.Client? client,
    this.stilte = const Duration(seconds: 45),
    this.map = 'offline',
    this.indexNaam = 'offline.json',
  }) : _http = client ?? http.Client();

  final http.Client _http;

  /// Het adres voor een nummer, NU — bij elke poging opnieuw gevraagd. Gezet bij elke verbinding
  /// (`main.dart`, `applyMediaResolver`): voor je offline lijst het origineel van de pc, voor het
  /// vooruithalen het adres met de stand van dat moment. Null of een null-antwoord: er is nu geen
  /// pc, en de poging mislukt met die reden in plaats van een oud adres te proberen.
  String? Function(String libraryPath)? adresVoor;

  /// Waar de bytes en de index staan. Standaard je offline-lijst; de vooruitgehaalde nummers
  /// gebruiken dezelfde machine in een eigen map, zodat ze nooit tussen wat je zelf bewaarde
  /// verschijnen. Zie `vooruithalen.dart`.
  final String map;
  final String indexNaam;

  /// Hoe lang er niets mag binnenkomen voordat het ophalen opgegeven wordt.
  ///
  /// **Zonder deze grens hangt het voor altijd.** Een telefoon die van wifi naar 4G springt, of een
  /// pc die in slaap valt, laat de verbinding open staan zonder ooit nog een byte te sturen: geen
  /// fout, geen einde. `await for (chunk in res.stream)` wacht dan tot het einde der tijden, de taak
  /// blijft in [_jobs] staan, en de knop op de albumpagina blijft "Ophalen 0/1" melden — uitgezet,
  /// dus zelfs opnieuw proberen kan niet meer. Dat is precies wat er gemeld werd.
  ///
  /// Vijfenveertig seconden: ruim genoeg voor een pc die een groot bestand van een trage schijf
  /// moet opzoeken, kort genoeg om niet naar een balk te staren die nooit meer beweegt.
  final Duration stilte;

  final Map<String, OfflineTrack> _tracks = {};
  final Map<String, OfflineJob> _jobs = {};

  /// Cancelled by [remove] and by [clear], so a download that is deleted mid-flight stops writing.
  final Set<String> _cancelled = {};

  bool _loaded = false;

  List<OfflineTrack> get tracks {
    final all = _tracks.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return all;
  }

  /// Alles wat loopt, wacht, of misging. Mislukte taken staan er bewust nog bij.
  List<OfflineJob> get jobs => _jobs.values.toList();

  int get bytes => _tracks.values.fold(0, (sum, t) => sum + t.bytes);

  /// Hoeveel nummers hier staan, zonder [tracks] te sorteren: voor het schudlogboek en de ronde ("alles wat op dit
  /// toestel staat", schudlog.dart `isAlles`).
  int get aantal => _tracks.length;

  bool has(String path) => _tracks.containsKey(path);

  /// [libraryPath] op dit toestel, en wachten tot hij er is — of het mislukte, of [tot] om is. Ook als hij al onderweg
  /// was ([download] geeft dan meteen true). Voor "eerst op je gsm, dan spelen" op mobiele data (Saber, 02-11-2026).
  Future<bool> haalEnWacht(
      {required String libraryPath,
      required String title,
      required String artist,
      required String album,
      Duration tot = const Duration(minutes: 5)}) async {
    final ok = await download(libraryPath: libraryPath, title: title, artist: artist, album: album);
    if (has(libraryPath)) return true;
    if (!ok || foutVoor(libraryPath) != null) return false;
    final klaar = Completer<bool>();
    void kijk() {
      if (klaar.isCompleted) return;
      if (has(libraryPath)) {
        klaar.complete(true);
      } else if (foutVoor(libraryPath) != null) {
        klaar.complete(false);
      }
    }

    addListener(kijk);
    kijk();
    try {
      return await klaar.future.timeout(tot, onTimeout: () => has(libraryPath));
    } finally {
      removeListener(kijk);
    }
  }

  /// [bestand] komt langs een andere weg binnen, en wordt de kopie van [verzoek]: een nummer dat hier al klonk terwijl
  /// het binnenkwam (`lan/stroom_hierheen.dart`). Vanaf nu is het een lopende taak, zodat niemand het nog eens haalt.
  ///
  /// [adresKop]: waar het nummer nu op de pc staat. Die schreef er na het landen zijn eigen tags en hoes in; het geluid
  /// is hetzelfde. Alleen die kop komt dus nog over, en niet het hele nummer. Lukt dat niet, of kwam er op de pc
  /// intussen iets anders, dan blijft de kop van de uploader erin en komt de echte thuis op wifi ([kEigenKop]). Null:
  /// het bestand kwam al van de pc zoals het daar staat.
  ///
  /// [grens]: waarnaar de pc het omzette ([OfflineTrack.grens]).
  ///
  /// False: het bestand kwam er niet, of het nummer wordt al gehaald.
  Future<bool> neemOver(OfflineRequest verzoek,
      {required Future<File?> bestand, String? Function()? adresKop, ({int rate, int bits})? grens}) async {
    final pad = verzoek.libraryPath;
    if (has(pad)) return true;
    final al = _jobs[pad];
    if (al != null && al.bezig && !al.wacht) return false;
    _wachtrij.removeWhere((r) => r.libraryPath == pad);
    _cancelled.remove(pad);
    final job = _jobs[pad] = OfflineJob(verzoek);
    notifyListeners();
    final deel = _deelFor(pad);
    try {
      final bron = await bestand;
      if (bron == null || _cancelled.contains(pad)) return false;
      var geluid = verzoek.geluid;
      ({Uint8List kop, int vanaf})? ander;
      if (adresKop != null) {
        ander = await _kopVanDePc(bron, adresKop).catchError((Object _) => null);
        if (ander == null && geluid != null) geluid = '$geluid$kEigenKop';
      }
      final uit = deel.openWrite();
      try {
        if (ander != null) uit.add(ander.kop);
        await uit.addStream(bron.openRead(ander?.vanaf ?? 0));
      } finally {
        await uit.close();
      }
      if (_cancelled.contains(pad)) return false;
      final naar = _fileFor(pad, _extVan(pad)).path;
      final bytes = await deel.length();
      await _verplaats(deel, naar);
      if (_inOpenbaar(naar)) naWijziging?.call(naar);
      _tracks[pad] = OfflineTrack(
        path: pad,
        file: naar,
        bytes: bytes,
        title: verzoek.title,
        artist: verzoek.artist,
        album: verzoek.album,
        savedAt: DateTime.now(),
        grensRate: grens?.rate ?? 0,
        grensBits: grens?.bits ?? 0,
        geluid: geluid,
      );
      job.done = true;
    } catch (e) {
      debugPrint('Overnemen mislukt voor $pad: $e');
      return false;
    } finally {
      if (identical(_jobs[pad], job)) _jobs.remove(pad);
      if (!has(pad)) await _gooiDeelWeg(pad);
      notifyListeners();
    }
    await _save();
    return true;
  }

  /// De kop van het nummer zoals het nu op de pc staat, en waar in [bron] het geluid begint — als dat geluid hetzelfde
  /// is: zelfde STREAMINFO (met de MD5 van de audio erin), en er komt even veel achter. Anders null.
  Future<({Uint8List kop, int vanaf})?> _kopVanDePc(File bron, String? Function() adres) async {
    Uint8List lees(int n) {
      final f = bron.openSync();
      try {
        return f.readSync(n);
      } finally {
        f.closeSync();
      }
    }

    var eigen = lees(64 * 1024);
    var e = flacKopEinde(eigen);
    for (var i = 0; i < 130 && e != null && !e.heel; i++) {
      eigen = lees(e.einde);
      if (eigen.length < e.einde) return null;
      e = flacKopEinde(eigen);
    }
    if (e == null || !e.heel) return null;

    final b = BytesBuilder();
    var totaal = 0, tot = 64 * 1024;
    ({int einde, bool heel})? pc;
    while (true) {
      final naar = adres();
      if (naar == null) return null;
      final req = verzoekZonderSleutel(naar)..headers[HttpHeaders.rangeHeader] = 'bytes=${b.length}-${tot - 1}';
      final res = await _http.send(req).timeout(stilte);
      final heel = _geheelUit(res, 0);
      if (res.statusCode != HttpStatus.partialContent || (totaal > 0 && heel != totaal)) {
        unawaited(res.stream.listen(null, onError: (_) {}).cancel());
        return null;
      }
      totaal = heel;
      await for (final s in res.stream.timeout(stilte)) {
        b.add(s);
      }
      pc = flacKopEinde(b.toBytes());
      if (pc == null) return null;
      if (pc.heel) break;
      // Een kop van meer dan 32 MB is geen kop meer; en wat er al staat, vraagt niemand nog eens.
      if (pc.einde > 32 * 1024 * 1024 || pc.einde > totaal || b.length < tot) return null;
      tot = pc.einde + 8 * 1024 < totaal ? pc.einde + 8 * 1024 : totaal;
    }
    final kop = Uint8List.sublistView(b.takeBytes(), 0, pc.einde);
    final eigenKop = Uint8List.sublistView(eigen, 0, e.einde);
    final a = flacBlokken(eigenKop), n = flacBlokken(kop);
    if (a == null || n == null || a.first.soort != 0 || n.first.soort != 0) return null;
    Uint8List info(Uint8List k, int begin) => Uint8List.sublistView(k, begin + 4, begin + 4 + 34);
    if (!listEquals(info(eigenKop, a.first.begin), info(kop, n.first.begin))) return null;
    if (totaal - pc.einde != await bron.length() - e.einde) return null;
    return (kop: kop, vanaf: e.einde);
  }

  /// Een kopie van vóór de handtekening krijgt die van nu ([OfflineTrack.geluid]), zonder hem opnieuw te halen: vanaf
  /// dan ziet [nieuw_op_toestel.dart] een betere kopie op de pc.
  Future<void> zetGeluid(Map<String, String> perPad) async {
    var veranderd = false;
    for (final e in perPad.entries) {
      final t = _tracks[e.key];
      if (t == null || t.geluid == e.value) continue;
      _tracks[e.key] = t.metGeluid(e.value);
      veranderd = true;
    }
    if (veranderd) await _save();
  }

  /// Hoeveel ruimte de kopieën van [paden] hier innemen — voor de vraag vóór het weghalen.
  int bytesVan(Iterable<String> paden) => paden.fold(0, (som, p) => som + (_tracks[p]?.bytes ?? 0));

  /// Loopt of wacht dit nummer? **Een mislukte taak is niet bezig.** Anders blijft de knop die
  /// hierop afgaat uitgezet staan en is opnieuw proberen onmogelijk.
  bool isBusy(String path) => _jobs[path]?.bezig ?? false;

  /// Waarom het misging, of null. Wat hier uit komt is bedoeld om op het scherm te zetten.
  String? foutVoor(String path) => _jobs[path]?.error;

  /// De taak van dit nummer, of null. Voor een scherm dat wil laten zien hoever hij is.
  OfflineJob? taakVoor(String path) => _jobs[path];

  /// Nog eens proberen, met wat er al binnen is als beginpunt.
  void opnieuw(String path) {
    final job = _jobs[path];
    if (job == null || job.bezig) return;
    bewaarAlles([job.verzoek]);
  }

  /// Nummers die nog opgehaald moeten worden, in de volgorde waarin ze gevraagd zijn.
  ///
  /// **Waarom deze rij hier staat en niet in de knop.** Een album werd opgehaald door een lus in
  /// `_OfflineAlbumButtonState`, met `if (!mounted) return;` per nummer. Verliet je de albumpagina,
  /// dan viel die lus stil: gemeten op 17-08-2026 met Discovery (14 nummers) — tikken, vier
  /// seconden later terug naar de lijst, en er stonden er 3 op het toestel. Geen melding, geen
  /// mislukte download, niets in de lijst. Later in de auto zijn dat elf nummers die er niet zijn.
  ///
  /// Een winkel leeft langer dan een scherm, dus hier hoort het thuis.
  final List<OfflineRequest> _wachtrij = [];
  bool _pompt = false;

  /// Hoeveel er nog te gaan zijn, voor een scherm dat dat wil zeggen.
  int get wachtend => _wachtrij.length;

  /// Hoeveel er misgingen en nog op een tweede poging wachten.
  int get mislukt => _jobs.values.where((j) => !j.bezig).length;

  /// Mag er nu opgehaald worden? Null = altijd. Voor "Offline bewaren": alleen via wifi (Saber, 27-10-2026) — op
  /// mobiele data wacht de rij, ook midden in een nummer (het halve bestand blijft staan en gaat later verder), tot
  /// [verder] zegt dat het weer mag. Het vooruithalen heeft dit niet: dat bestaat juist voor mobiel.
  bool Function()? magOphalen;

  /// De rij staat stil omdat [magOphalen] nee zei.
  bool get wachtOpWifi => _wachtOpWifi && _wachtrij.isNotEmpty;
  bool _wachtOpWifi = false;

  /// Het netwerk veranderde: mag het weer, dan loopt de rij verder.
  void verder() {
    if (_wachtrij.isEmpty || !(magOphalen?.call() ?? true)) return;
    _wachtOpWifi = false;
    notifyListeners();
    unawaited(_pomp());
  }

  bool get _magNu => magOphalen?.call() ?? true;

  /// Zet deze nummers op het toestel. Keert meteen terug; het ophalen loopt door.
  ///
  /// Eén tegelijk, net als voorheen: een telefoonradio wordt er niet sneller van om vijf bestanden
  /// van honderd megabyte door elkaar te trekken, en zo blijft de volgorde die van de plaat.
  void bewaarAlles(Iterable<OfflineRequest> items) {
    var toegevoegd = 0;
    for (final r in items) {
      if (_tracks.containsKey(r.libraryPath) && !r.vervang) continue;
      // Wat al loopt of nog wacht laten we met rust. Wat MISGING mag wel opnieuw — dat is de hele
      // bedoeling van een tweede keer tikken, en de vorige versie sloeg het stilletjes over.
      final loopt = _jobs[r.libraryPath];
      if (loopt != null && loopt.bezig) continue;
      _jobs[r.libraryPath] = OfflineJob(r)..wacht = true;
      _wachtrij.add(r);
      toegevoegd++;
    }
    if (toegevoegd == 0) return;
    notifyListeners();
    unawaited(_pomp());
  }

  Future<void> _pomp() async {
    if (_pompt) return;
    _pompt = true;
    try {
      while (_wachtrij.isNotEmpty) {
        if (!_magNu) {
          _wachtOpWifi = true;
          notifyListeners();
          break;
        }
        _wachtOpWifi = false;
        final r = _wachtrij.removeAt(0);
        // Nooit gooien: één nummer dat niet lukt mag de rest van de plaat niet meenemen.
        await download(
          libraryPath: r.libraryPath,
          title: r.title,
          artist: r.artist,
          album: r.album,
          geluid: r.geluid,
          vervang: r.vervang,
        );
      }
    } finally {
      _pompt = false;
    }
  }

  /// The file on this device for a library path, or null.
  ///
  /// Checks the disk rather than trusting the index: a copy can be gone — Android reclaims an
  /// app's files under storage pressure without telling anybody — and handing libmpv a path to
  /// nothing produces a track that simply refuses to play, with no way to tell why.
  String? localFor(String libraryPath) {
    final t = _tracks[libraryPath];
    if (t == null) return null;
    if (!File(t.file).existsSync()) {
      _tracks.remove(libraryPath);
      unawaited(_save());
      return null;
    }
    return t.file;
  }

  /// Naar welke kwaliteit de kopie van [libraryPath] omgezet werd, of null als hier het origineel
  /// staat of er geen kopie is. Zie [OfflineTrack.grens].
  ({int rate, int bits})? grensVoor(String libraryPath) => _tracks[libraryPath]?.grens;

  /// De handtekening van het bestand op de pc waaruit de kopie van [libraryPath] kwam ([OfflineTrack.geluid]), of null.
  /// Zegt van welke versie de kopie is (kopie_versie.dart).
  String? geluidVoor(String libraryPath) => _tracks[libraryPath]?.geluid;

  Directory get _dir => appSubdir(map);

  /// De openbare map voor de kopieën, of null: dan in de eigen map van de app, zoals eerst.
  ///
  /// Saber, 28-10-2026: "ik moet ook direct naar de map kunnen gaan" — een echte map in Bestanden
  /// (Muziek/Debrid Music op een gsm, Op mijn iPad › Debrid Music), met de indeling van de pc ([pcPadVoor]).
  /// Alleen voor wat je zelf bewaart: het vooruithalen blijft in zijn eigen map.
  Directory? Function()? openbareMap;

  /// Waar [libraryPath] op de pc staat, ten opzichte van de bibliotheekmap (`TrackDto.rel`), of null.
  String? Function(String libraryPath)? pcPadVoor;

  /// Na het wegzetten of weghalen van een bestand in de openbare map: Android laat andere apps (en Bestanden) het
  /// pas zien na een mediascan.
  void Function(String bestand)? naWijziging;

  /// Waar de kopie van [libraryPath] in de openbare map hoort, of null als die er niet is of de pc het pad niet
  /// meegaf. De indeling van de pc, met [extensie] in plaats van de eigen (een omgezette APE wordt FLAC).
  String? openbaarPad(String libraryPath, String extensie) {
    final open = openbareMap?.call();
    final rel = pcPadVoor?.call(libraryPath);
    if (open == null || rel == null || rel.trim().isEmpty) return null;
    // Nooit uit de map: geen "..", geen lege stukken, en tekens die gedeelde opslag op Android weigert.
    final stukken = [
      for (final s in rel.replaceAll('\\', '/').split('/'))
        if (s.trim().isNotEmpty && s != '.' && s != '..') s.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_'),
    ];
    if (stukken.isEmpty) return null;
    final laatste = stukken.removeLast();
    final punt = laatste.lastIndexOf('.');
    final stam = punt > 0 ? laatste.substring(0, punt) : laatste;
    final ext = extensie.isEmpty ? 'flac' : extensie;
    return [open.path, ...stukken, '$stam.$ext'].join(Platform.pathSeparator);
  }

  /// Staat [bestand] in de openbare map?
  bool _inOpenbaar(String bestand) {
    final open = openbareMap?.call();
    return open != null && bestand.startsWith('${open.path}${Platform.pathSeparator}');
  }

  /// Verplaatsen, ook naar een andere schijf: op Android liggen de eigen map van de app en Muziek/ op twee
  /// verschillende, en dan weigert hernoemen.
  static Future<void> _verplaats(File van, String naar) async {
    await File(naar).parent.create(recursive: true);
    if (await File(naar).exists()) await File(naar).delete();
    try {
      await van.rename(naar);
    } on FileSystemException {
      await van.copy(naar);
      await van.delete();
    }
  }

  /// Lege mappen opruimen tot aan de openbare map, na het weghalen van [bestand].
  void _ruimLegeMappenOp(String bestand) {
    final open = openbareMap?.call();
    if (open == null) return;
    var map = File(bestand).parent;
    while (map.path.length > open.path.length && map.path.startsWith(open.path)) {
      try {
        if (map.listSync().isNotEmpty) return;
        map.deleteSync();
      } catch (_) {
        return;
      }
      map = map.parent;
    }
  }

  /// Alles wat nog in de eigen map van de app staat, één keer naar de openbare map — zonder opnieuw te
  /// downloaden (Saber, 28-10-2026: "Verhuizen naar de map"). Wat de pc nog niet beschreef ([pcPadVoor] null),
  /// blijft tot een volgende keer staan. Geeft het aantal verhuisde kopieën.
  ///
  /// **Eén ronde tegelijk.** De start, de catalogus en elke terugkeer in de app roepen dit los aan. Twee rondes tegelijk
  /// zagen hetzelfde bestand nog in de eigen map: de tweede wiste in [_verplaats] het (half) gekopieerde doel en faalde
  /// daarna op de al gewiste bron, en de index wees naar een verdwenen bestand (controle 06-12-2026). Wie vraagt terwijl
  /// er een loopt, krijgt een tweede ronde erna (er kan intussen een pad van de pc bijgekomen zijn) en 0 als antwoord:
  /// de eerste vrager telt.
  Future<int> verhuisNaarOpenbaar() {
    final loopt = _verhuizing;
    if (loopt != null) {
      _nogEensVerhuizen = true;
      return loopt.then((_) => 0);
    }
    Future<int> rondes() async {
      var n = 0;
      do {
        _nogEensVerhuizen = false;
        n += await _verhuisEenRonde();
      } while (_nogEensVerhuizen);
      return n;
    }

    final f = rondes().whenComplete(() => _verhuizing = null);
    _verhuizing = f;
    return f;
  }

  Future<int>? _verhuizing;
  bool _nogEensVerhuizen = false;

  Future<int> _verhuisEenRonde() async {
    if (openbareMap?.call() == null) return 0;
    var n = 0;
    for (final t in List.of(_tracks.values)) {
      if (_inOpenbaar(t.file)) continue;
      final punt = t.file.lastIndexOf('.');
      final naar = openbaarPad(t.path, punt > 0 ? t.file.substring(punt + 1) : 'flac');
      if (naar == null) continue;
      try {
        if (!await File(t.file).exists()) continue;
        await _verplaats(File(t.file), naar);
        _tracks[t.path] = t.metBestand(naar);
        naWijziging?.call(naar);
        n++;
      } catch (e) {
        debugPrint('Offline: niet verhuisd: $e');
      }
    }
    if (n > 0) {
      await _save();
      notifyListeners();
    }
    return n;
  }
  File get _index => appFile(indexNaam);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = _index;
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! List) return;
      for (final e in decoded) {
        if (e is! Map<String, dynamic>) continue;
        final t = OfflineTrack.fromJson(e);
        if (t != null) _tracks[t.path] = t;
      }
      notifyListeners();
    } catch (e) {
      // An unreadable index is an empty one. The bytes are still there and will simply be fetched
      // again; losing the index must never lose the ability to play from the PC.
      debugPrint('Offline index unreadable: $e');
    }
  }

  Future<void> _save() async {
    try {
      await _index.writeAsString(jsonEncode([for (final t in _tracks.values) t.toJson()]));
    } catch (e) {
      debugPrint('Offline index not saved: $e');
    }
  }

  /// Where a track's bytes go.
  ///
  /// Named from a hash of the library path, not from the title. Titles carry slashes, colons and
  /// characters Android's filesystem refuses, and two pressings of one album share a title — the
  /// path is already unique and the index knows what it means.
  File _fileFor(String libraryPath, String extension) {
    final open = openbaarPad(libraryPath, extension.isEmpty ? 'bin' : extension);
    if (open != null) return File(open);
    return _eigenBestand(libraryPath, extension);
  }

  /// Een naam in de eigen map van de app. Daar staan ook altijd de halve bestanden: in de openbare map zou een
  /// `.part` midden in je muziek staan, en een andere speler zou hem proberen te lezen.
  File _eigenBestand(String libraryPath, String extension) {
    final digest = sha1.convert(utf8.encode(libraryPath)).toString().substring(0, 16);
    final ext = extension.isEmpty ? 'bin' : extension;
    return File('${_dir.path}${Platform.pathSeparator}$digest.$ext');
  }

  /// The extension is what tells a player the format — libmpv and AVFoundation both sniff it
  /// before reading a byte — so it is taken from the library path rather than invented.
  static String _extVan(String libraryPath) {
    final dot = libraryPath.lastIndexOf('.');
    return dot > 0 && dot > libraryPath.length - 6 ? libraryPath.substring(dot + 1) : 'flac';
  }

  File _deelFor(String libraryPath) =>
      File('${_eigenBestand(libraryPath, _extVan(libraryPath)).path}.part');

  /// Naast het halve bestand: hoe groot het hele hoort te worden.
  ///
  /// Zonder dit is verdergaan gevaarlijk. Een half bestand van gisteren zegt niets over het bestand
  /// dat er vandaag onder dat pad staat; wordt de plaat op de pc vervangen, dan zou verdergaan twee
  /// helften van twee verschillende bestanden aan elkaar plakken. Dat speelt af als ruis, en niets
  /// meldt dat er iets mis is. De maat vergelijken vangt precies dat geval.
  File _stempelFor(String libraryPath) =>
      File('${_eigenBestand(libraryPath, _extVan(libraryPath)).path}.part.json');

  Future<void> _gooiDeelWeg(String libraryPath) async {
    for (final f in [_deelFor(libraryPath), _stempelFor(libraryPath)]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {/* niets op te ruimen */}
    }
  }

  /// Hoeveel bytes er bruikbaar klaarstaan van een eerdere poging, en hoe groot het geheel hoorde
  /// te worden. Zonder stempel is een half bestand onbruikbaar en gaat het weg.
  Future<({int al, int verwacht})> _deelVan(String libraryPath) async {
    final deel = _deelFor(libraryPath);
    if (!await deel.exists()) return (al: 0, verwacht: 0);
    var verwacht = 0;
    try {
      final j = jsonDecode(await _stempelFor(libraryPath).readAsString());
      if (j is Map && j['totaal'] is num) verwacht = (j['totaal'] as num).toInt();
    } catch (_) {/* geen of onleesbare stempel */}
    if (verwacht <= 0) {
      await _gooiDeelWeg(libraryPath);
      return (al: 0, verwacht: 0);
    }
    return (al: await deel.length(), verwacht: verwacht);
  }

  /// Wat er misging, in woorden waar iemand iets aan heeft.
  ///
  /// `SocketException: Connection reset by peer (OS Error: ...errno = 104)` staat op een telefoon
  /// even ver van de gebruiker af als niets zeggen.
  static String _leesbaar(Object e) {
    final tekst = '$e';
    if (e is TimeoutException) return 'de verbinding viel stil';
    if (tekst.contains('No space left') || tekst.contains('ENOSPC')) {
      return 'geen ruimte meer op dit toestel';
    }
    // Een verbinding die halverwege wegvalt komt hier NIET als SocketException binnen: `package:http`
    // pakt hem in als ClientException, en die tekst — "Connection closed while receiving data,
    // uri=http://192.168.1.8:8080/stream/..." — staat op een telefoon even ver van de gebruiker af
    // als niets zeggen. De bouwstraat wees dit aan; zie offline_test.dart.
    if (tekst.contains('Connection closed') || tekst.contains('Connection reset')) {
      return 'de verbinding viel weg';
    }
    if (e is SocketException || e is http.ClientException) return 'geen verbinding met de pc';
    if (tekst.contains('HTTP 401') || tekst.contains('HTTP 403')) {
      return 'de pc weigerde de sleutel — opnieuw koppelen';
    }
    if (tekst.contains('HTTP 404')) return 'de pc kent dit bestand niet meer';
    if (e is HttpException) return e.message;
    return tekst;
  }

  /// De volle grootte van het bestand, ook als er maar een stuk gevraagd is.
  static int _geheelUit(http.StreamedResponse res, int al) {
    final cr = res.headers['content-range'];
    if (cr != null) {
      final m = RegExp(r'/(\d+)\s*$').firstMatch(cr);
      if (m != null) return int.parse(m.group(1)!);
    }
    final len = res.contentLength;
    return len == null ? 0 : len + al;
  }

  /// Fetch one track onto this device.
  ///
  /// The address comes from [adresVoor], asked at the moment of this attempt — this class
  /// deliberately knows nothing about tokens or which PC is which; the caller does. [url] overrides
  /// that, for a caller (a test) that wants to name the address itself.
  Future<bool> download({
    required String libraryPath,
    // Alleen voor wie zelf een adres wil opgeven (toetsen); anders [adresVoor], nu.
    String? url,
    required String title,
    required String artist,
    required String album,
    String? geluid,
    bool vervang = false,
  }) async {
    if (_tracks.containsKey(libraryPath) && !vervang) return true;

    // Een taak die al WACHT is er eentje uit [_wachtrij] en wordt hier overgenomen; een taak die al
    // LOOPT is een tweede klik op hetzelfde nummer en hoort niets te doen. Een taak die MISLUKTE
    // staat er nog en mag wél opnieuw.
    final bestaand = _jobs[libraryPath];
    if (bestaand != null && !bestaand.wacht && bestaand.bezig) return true;

    final verzoek = OfflineRequest(
      libraryPath: libraryPath,
      title: title,
      artist: artist,
      album: album,
      geluid: geluid,
      vervang: vervang,
    );
    final job = bestaand ?? OfflineJob(verzoek);
    job
      ..wacht = false
      ..error = null;
    _jobs[libraryPath] = job;
    _cancelled.remove(libraryPath);
    notifyListeners();

    var target = _fileFor(libraryPath, _extVan(libraryPath));
    final temp = _deelFor(libraryPath);

    // Held outside the try so the failure path can close it. A connection that drops mid-stream
    // makes `res.stream` throw, which skips the close below — and Windows refuses to delete a file
    // that is still open, so the .part survived and the next attempt found a name it thought it
    // already had. On a Mac the same code passes: unlink does not mind an open handle.
    IOSink? sink;
    // Mag het halve bestand blijven staan voor een volgende poging? Alleen als er echt bytes van
    // DIT bestand in staan; bij een 404 of een geweigerde sleutel is er niets om op verder te gaan.
    var deelBewaren = false;
    try {
      final eerder = await _deelVan(libraryPath);
      var al = eerder.al;

      // Verdergaan waar de vorige poging stopte. Bij een plaat als één bestand van 32 bit/384 kHz
      // gaat het om gigabytes: opnieuw beginnen na een wegvallende wifi betekent dat het nooit af
      // komt, omdat elke poging weer van voren af aan begint.
      final adres = url ?? adresVoor?.call(libraryPath);
      if (adres == null || isVastePcNaam(adres)) {
        throw const HttpException('geen verbinding met de pc — probeer het zo opnieuw');
      }
      // Omgezet (cd-kwaliteit, "Offline bewaren in"): de pc stuurt dan FLAC, ook voor een APE of WavPack.
      if (grensUitUrl(adres) != null && _extVan(libraryPath).toLowerCase() != 'flac') {
        target = _fileFor(libraryPath, 'flac');
      }
      final req = verzoekZonderSleutel(adres);
      if (al > 0) req.headers[HttpHeaders.rangeHeader] = 'bytes=$al-';
      final res = await _http.send(req).timeout(stilte);

      if (al > 0 && res.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        await _gooiDeelWeg(libraryPath);
        throw const HttpException('het bestand op de pc is veranderd — probeer opnieuw');
      }
      if (res.statusCode != HttpStatus.ok && res.statusCode != HttpStatus.partialContent) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      // Een server die het bereik negeert stuurt gewoon alles: dan begint het bestand ook opnieuw.
      if (al > 0 && res.statusCode == HttpStatus.ok) al = 0;

      final total = _geheelUit(res, al);
      if (al > 0 && total > 0 && eerder.verwacht != total) {
        await _gooiDeelWeg(libraryPath);
        throw const HttpException('het bestand op de pc is veranderd — probeer opnieuw');
      }
      if (al == 0 && total > 0) {
        try {
          await _stempelFor(libraryPath).writeAsString(jsonEncode({'totaal': total}));
        } catch (_) {/* dan gaat een volgende poging van voren af aan; erger niet */}
      }

      var written = al;
      job
        ..gedaan = written
        ..totaal = total;
      // Two names for one sink on purpose: `out` is what writes, `sink` is only "there is still a
      // handle to let go of". Nulling `sink` after a clean close is what keeps the failure path
      // below from closing an already-closed sink.
      final out = temp.openWrite(mode: al > 0 ? FileMode.append : FileMode.write);
      sink = out;
      // `timeout` op de stroom is de wachtklok: hij slaat toe als er ZOLANG niets binnenkomt, niet
      // als het geheel lang duurt. Een bestand van vier gigabyte mag uren doen; veertig seconden
      // niets is stuk.
      await for (final chunk in res.stream.timeout(stilte)) {
        if (_cancelled.contains(libraryPath)) {
          await out.close();
          sink = null;
          await _gooiDeelWeg(libraryPath);
          _jobs.remove(libraryPath);
          notifyListeners();
          return false;
        }
        // Van wifi naar mobiel midden in een nummer: stoppen, het halve bestand laten staan, en vooraan terug in de rij.
        if (!_magNu) {
          await out.close();
          sink = null;
          job
            ..wacht = true
            ..progress = total > 0 ? written / total : null;
          _wachtrij.insert(0, verzoek);
          _wachtOpWifi = true;
          notifyListeners();
          return false;
        }
        out.add(chunk);
        written += chunk.length;
        deelBewaren = true;
        // Bijhouden per stuk, MELDEN per twee procent. De teller moet kloppen op het moment dat het
        // misgaat — daar hangt "afgebroken bij ... van ..." aan; het scherm hoeft niet zo vaak te
        // horen dat er iets veranderd is. Een FLAC is tienduizenden stukjes, en een melding per
        // stukje hertekent het downloadscherm net zo vaak.
        job.gedaan = written;
        if (total > 0) {
          final next = written / total;
          if (job.progress == null || next - job.progress! >= 0.02) {
            job.progress = next;
            notifyListeners();
          }
        }
      }
      await out.close();
      sink = null; // closed cleanly — nothing for the failure path below to close again
      job.gedaan = written;

      // The server said how big it would be. Fewer bytes than that means the connection dropped,
      // and a truncated FLAC is worse than no copy at all: it plays and then stops, which sounds
      // like the track is broken rather than like a download that failed.
      if (total > 0 && written < total) {
        throw HttpException('afgebroken bij ${_maat(written)} van ${_maat(total)}');
      }

      // Into place only once it is whole. A half file that a crash left behind would otherwise be
      // indistinguishable from a finished one and would play as a track that stops halfway.
      await _verplaats(temp, target.path);
      if (_inOpenbaar(target.path)) naWijziging?.call(target.path);
      await _gooiDeelWeg(libraryPath); // de stempel hoort bij het halve bestand, niet bij het hele

      // De grens uit het adres waarmee hij gehaald is, zodat het scherm straks kan zeggen wat er in
      // deze kopie zit. Alleen de twee getallen: het adres zelf draagt een sleutel, en die hoort niet
      // in een index op schijf.
      final grens = grensUitUrl(adres);
      // Een betere kopie met een andere naam: de oude gaat weg ([OfflineRequest.vervang]).
      final oud = _tracks[libraryPath];
      if (oud != null && oud.file != target.path) {
        try {
          await File(oud.file).delete();
        } catch (_) {/* dan blijft er een wees, geen gat */}
      }
      _tracks[libraryPath] = OfflineTrack(
        path: libraryPath,
        file: target.path,
        bytes: written,
        title: title,
        artist: artist,
        album: album,
        savedAt: DateTime.now(),
        grensRate: grens?.rate ?? 0,
        grensBits: grens?.bits ?? 0,
        geluid: geluid,
      );
      // Eerst afmelden, dan pas de index wegschrijven. Andersom is er een moment — de tijd van één
      // schrijfactie — waarop dit nummer zowel "staat op het toestel" als "wordt nog opgehaald" is,
      // en dan meldt de knop "Ophalen 1/1" van iets wat al af is.
      job.done = true;
      _jobs.remove(libraryPath);
      notifyListeners();
      await _save();
      return true;
    } catch (e) {
      // **De taak blijft staan.** Vroeger werd hij hier weggegooid op hetzelfde moment dat de fout
      // erin gezet werd, en las niemand hem ooit: de knop sprong terug naar "Offline bewaren" en er
      // stond nergens dat of waarom het mislukt was. Nu blijft hij, met de reden erbij, tot iemand
      // hem opnieuw probeert of weghaalt.
      // Hoever hij kwam gaat vóór wat de fout heette. "Afgebroken bij 1,2 van 4,7 GB" zegt allebei
      // de dingen die ertoe doen — het lukte niet, en hij was ver — waar de naam van de uitzondering
      // alleen het eerste zegt, en dan nog in het Engels.
      job.error = deelBewaren && job.totaal > 0 && job.gedaan < job.totaal
          ? 'afgebroken bij ${_maat(job.gedaan)} van ${_maat(job.totaal)}'
          : _leesbaar(e);
      job.wacht = false;
      // Close before deleting, and swallow what close() rethrows: a sink whose stream errored
      // hands that same error back here, and it is already being reported as job.error.
      try {
        await sink?.close();
      } catch (_) {/* the write already failed — this is only letting go of the handle */}
      if (!deelBewaren) await _gooiDeelWeg(libraryPath);
      notifyListeners();
      debugPrint('Offline download failed for $libraryPath: $e');
      return false;
    }
  }

  /// Bytes in iets wat je kunt uitspreken.
  static String _maat(int bytes) {
    if (bytes >= 1000 * 1000 * 1000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
    if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
    return '${(bytes / 1000).round()} kB';
  }

  /// Stop a download that is still running.
  void cancel(String libraryPath) {
    final job = _jobs[libraryPath];
    if (job == null) return;
    _cancelled.add(libraryPath);
    // Ook uit de rij halen, anders begint hij alsnog zodra hij aan de beurt is — met een vlag die
    // zegt dat hij geannuleerd was. Dan zou "weghalen" een nummer terugbrengen.
    final wachtte = _wachtrij.indexWhere((r) => r.libraryPath == libraryPath);
    if (wachtte >= 0) _wachtrij.removeAt(wachtte);

    // Een taak die LOOPT ruimt zichzelf op zodra hij de vlag ziet; een taak die wacht of al
    // mislukt is doet niets meer, dus die moet hier weg — anders blijft een mislukking staan
    // nadat je hem hebt weggetikt.
    if (job.wacht || !job.bezig) {
      _jobs.remove(libraryPath);
      unawaited(_gooiDeelWeg(libraryPath));
      notifyListeners();
    }
  }

  /// Take a track off this device. The PC's copy is untouched — this is the whole difference
  /// between "remove the download" and "delete the track", and they must never be confused.
  Future<void> remove(String libraryPath) async {
    cancel(libraryPath);
    final t = _tracks.remove(libraryPath);
    notifyListeners();
    await _gooiDeelWeg(libraryPath);
    if (t == null) return;
    try {
      final f = File(t.file);
      if (await f.exists()) await f.delete();
      if (_inOpenbaar(t.file)) {
        _ruimLegeMappenOp(t.file);
        naWijziging?.call(t.file);
      }
    } catch (e) {
      debugPrint('Offline file not deleted: $e');
    }
    await _save();
  }

  /// Alles weg behalve [paden] — ook wat nog aan het binnenkomen is.
  ///
  /// Voor de vooruitgehaalde nummers: daar horen er hooguit een paar te staan (wat speelt en wat
  /// erna komt), en de rest is ruimte op je telefoon die niemand meer gebruikt.
  Future<void> houdAlleen(Set<String> paden) async {
    final weg = {
      ..._tracks.keys,
      ..._jobs.keys,
      for (final r in _wachtrij) r.libraryPath,
    }.where((p) => !paden.contains(p)).toList();
    for (final p in weg) {
      await remove(p);
    }
  }

  /// De hele map leeg, ook wat de index niet kent.
  ///
  /// Voor de vooruitgehaalde nummers bij het opstarten. [clear] ruimt alleen op wat in de index
  /// staat, en een half bestand van een app die midden in het halen werd afgesloten staat daar niet
  /// in — dat bleef liggen en stapelde zich stil op. Nooit voor je offline-lijst: daar staat wat je
  /// zelf bewaarde.
  Future<void> leegMap() async {
    for (final p in {..._jobs.keys, for (final r in _wachtrij) r.libraryPath}) {
      cancel(p);
    }
    _tracks.clear();
    notifyListeners();
    try {
      for (final f in _dir.listSync()) {
        f.deleteSync(recursive: true);
      }
    } catch (e) {
      debugPrint('Map $map niet leeg: $e');
    }
    await _save();
  }

  /// Everything off.
  Future<void> clear() async {
    final paths = _tracks.keys.toList();
    for (final p in paths) {
      await remove(p);
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }
}
