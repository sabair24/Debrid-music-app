import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, min;

import '../organize.dart' show artistKey;
import '../schudvolgorde.dart'
    show kRondeEersteKeer, kSchudWeg, kortId, overslaanCijfer, overslaanDrukNa;

/// Hoe lang de pc de laatste melding van een toestel onthoudt, ook over een herstart heen ([LanStateStore.perToestel]):
/// zo lang als de zonelijst een toestel toont dat weg is (`kZoneTotEenDag`).
const kToestelOnthouden = Duration(hours: 24);

/// A playlist, as every device sees it.
///
/// [deletedAt] is a tombstone rather than a removal: a device that was off when you deleted a
/// playlist has to be told it is gone, and an entry that simply vanished from the list would be
/// read as "I haven't got that one yet" and pushed straight back.
class Playlist {
  Playlist({
    required this.id,
    required this.name,
    required this.trackIds,
    required this.updatedAt,
    this.deletedAt,
    this.ai,
  });

  final String id;
  String name;
  List<String> trackIds;
  int updatedAt;
  int? deletedAt;

  /// Een AI-lijst (ai_lijst.dart; Saber, 23-11-2026): het voorstel zoals `AiLijstVoorstel.toJson` — de regels, ook die
  /// nog niet gehaald zijn, de reserve, de hoeken en de zin. Null bij een gewone lijst. [trackIds] blijft de nummers die
  /// je al hebt: een toestel dat dit veld niet kent, toont en speelt die gewoon, en ze zijn beschermd tegen opruimen.
  Map<String, dynamic>? ai;

  bool get deleted => deletedAt != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'trackIds': trackIds,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
        if (ai != null) 'ai': ai,
      };

  static Playlist fromJson(Map<String, dynamic> m) => Playlist(
        id: m['id'] as String,
        name: (m['name'] ?? '') as String,
        trackIds: [for (final t in (m['trackIds'] as List? ?? const [])) t.toString()],
        updatedAt: (m['updatedAt'] as int?) ?? 0,
        deletedAt: m['deletedAt'] as int?,
        ai: m['ai'] is Map ? Map<String, dynamic>.from(m['ai'] as Map) : null,
      );
}

/// Een verzameling (verzameling.dart): haar naam — ook de naam van haar map op de pc — en de nummers die er als
/// verwijzing in staan zonder dat ze verhuisden ([koppelingen], gedeelde id's; Saber, 21-11-2026: "Ja, mag in meerdere").
/// Wat er in haar MAP staat, hoort er vanzelf bij; dit record is er ook voor een verzameling die nog leeg is.
class VerzamelingInfo {
  VerzamelingInfo({required this.naam, List<String>? koppelingen, required this.updatedAt, this.deletedAt})
      : koppelingen = koppelingen ?? [];

  String naam;
  List<String> koppelingen;
  int updatedAt;
  int? deletedAt;

  bool get deleted => deletedAt != null;

  /// De sleutel in [LanStateStore.verzamelingen]: de naam klein geschreven, zoals het bestandssysteem van Windows.
  String get sleutel => naam.toLowerCase();

  Map<String, dynamic> toJson() => {
        'naam': naam,
        if (koppelingen.isNotEmpty) 'koppelingen': koppelingen,
        'updatedAt': updatedAt,
        if (deletedAt != null) 'deletedAt': deletedAt,
      };

  static VerzamelingInfo fromJson(Map<String, dynamic> m) => VerzamelingInfo(
        naam: (m['naam'] ?? '') as String,
        koppelingen: [for (final t in (m['koppelingen'] as List? ?? const [])) t.toString()],
        updatedAt: (m['updatedAt'] as int?) ?? 0,
        deletedAt: m['deletedAt'] as int?,
      );
}

/// Where you are in a track, and what is queued behind it — the "carry on where you left off"
/// that follows you from the Mac to the iPad.
/// Het merkteken van een wachtrij (de id's op volgorde): hetzelfde merkteken is dezelfde rij. De lengte, en FNV-1a over
/// de id's.
///
/// **Waarom (dataverbruik, 27-10-2026).** Elke stand droeg de hele wachtrij: met een geschudde bibliotheek van 1805
/// nummers 48 KB, elke vijf seconden van de telefoon naar de pc en via de zonestroom weer terug — zo'n 70 MB per uur
/// terwijl je onderweg luistert. Met dit merkteken gaat de rij alleen mee als hij veranderde.
String rijMerk(List<String> rij) {
  var h = 0x811c9dc5;
  for (final id in rij) {
    for (final c in id.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    h = ((h ^ 0x2c) * 0x01000193) & 0xffffffff;
  }
  return '${rij.length}-${h.toRadixString(16)}';
}

/// Een stand van de pc ([PlaybackProgress.toJson]) voor wie de rij met merkteken [heeftAl] al heeft: zonder de rij, met
/// het merkteken erbij (`rijMerk`). Wie het merkteken niet kent of geen [heeftAl] meegaf, krijgt alles.
Map<String, dynamic> standVoor(PlaybackProgress p, {String? heeftAl}) {
  final j = p.toJson();
  final merk = rijMerk(p.queue);
  j['rijMerk'] = merk;
  if (heeftAl != null && heeftAl == merk) j.remove('queue');
  return j;
}

class PlaybackProgress {
  PlaybackProgress({
    this.trackId = '',
    this.positionMs = 0,
    this.queue = const [],
    this.index = 0,
    this.playing = false,
    this.updatedAt = 0,
    this.deviceId = '',
    this.deviceName = '',
    this.shuffle = false,
    this.repeat = 'off',
    this.overname = '',
    this.radio,
    this.volume = -1,
    this.stroom,
    this.volgend = '',
    this.versie = '',
    this.volgt = '',
  });

  /// Dit toestel volgt een ander (verder_luisteren.dart, "na een overname volgen"): het toont de stand van [volgt], maar
  /// speelt zelf niets. Leeg als het zijn eigen muziek meldt. Saber, 12-12-2026, over de Mac, de pc en de tv met
  /// hetzelfde nummer en drie hoezen: "ik zie ze nog 3 maal ??? of is dit omdat ze alledrie actief zijn ??".
  final String volgt;

  /// De versie die klinkt (versies.dart), als dat niet het nummer zelf is: haar id op de pc. Leeg zonder. Voor de
  /// kwaliteit op de zonekaart — anders stond daar "16/44.1" terwijl de vinylrip van 24/192 speelde (26-10-2026).
  final String versie;

  /// Bij een radio: het eerstvolgende nummer (id op de pc). De rij noemt dan alleen het spelende nummer. Leeg zonder.
  final String volgend;

  /// Het appvolume van dat toestel (0–100), of -1 als het dat niet meldde (een oudere app).
  final int volume;

  /// Zet de pc het nummer onderweg om (`stroomGrens` op het toestel): tot welke frequentie (`rate`) en diepte
  /// (`bits`, 0 = die van het bestand). Null als het toestel het origineel krijgt. Voor de zonekaart (zones, stap 3).
  final Map<String, dynamic>? stroom;

  /// Speelt er een radio: rond welke artiest (`artiest`) en hoe hij heet (`naam`). Neemt een ander
  /// toestel over, dan start het dezelfde radio. Null zonder radio.
  final Map<String, dynamic>? radio;

  /// Shuffle en herhalen ('off', 'all', 'one'), zodat ze meegaan als een ander toestel overneemt
  /// (Saber, 17-10-2026).
  final bool shuffle;
  final String repeat;

  /// Van welk toestel dit toestel net overnam ("Hier verder luisteren"): dat toestel pauzeert als
  /// het zichzelf hier ziet staan. Leeg bij een gewone melding. Zie verder_luisteren.dart.
  final String overname;

  final String trackId;
  final int positionMs;
  final List<String> queue;
  final int index;
  final bool playing;
  final int updatedAt;
  final String deviceId;
  final String deviceName;

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'positionMs': positionMs,
        'queue': queue,
        'index': index,
        'playing': playing,
        'updatedAt': updatedAt,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'shuffle': shuffle,
        'repeat': repeat,
        if (overname.isNotEmpty) 'overname': overname,
        if (radio != null) 'radio': radio,
        if (volume >= 0) 'volume': volume,
        if (stroom != null) 'stroom': stroom,
        if (volgend.isNotEmpty) 'volgend': volgend,
        if (versie.isNotEmpty) 'versie': versie,
        if (volgt.isNotEmpty) 'volgt': volgt,
      };

  static PlaybackProgress fromJson(Map<String, dynamic> m) => PlaybackProgress(
        trackId: (m['trackId'] ?? '') as String,
        positionMs: (m['positionMs'] as int?) ?? 0,
        queue: [for (final t in (m['queue'] as List? ?? const [])) t.toString()],
        index: (m['index'] as int?) ?? 0,
        playing: (m['playing'] ?? false) as bool,
        updatedAt: (m['updatedAt'] as int?) ?? 0,
        deviceId: (m['deviceId'] ?? '') as String,
        deviceName: (m['deviceName'] ?? '') as String,
        shuffle: m['shuffle'] == true,
        repeat: (m['repeat'] ?? 'off') as String,
        overname: (m['overname'] ?? '') as String,
        radio: (m['radio'] as Map?)?.cast<String, dynamic>(),
        volume: (m['volume'] as num?)?.toInt() ?? -1,
        stroom: (m['stroom'] as Map?)?.cast<String, dynamic>(),
        volgend: '${m['volgend'] ?? ''}',
        versie: '${m['versie'] ?? ''}',
        volgt: '${m['volgt'] ?? ''}',
      );
}

/// How often a track was played, and when last — the shared "recently played".
class PlayStat {
  PlayStat({this.count = 0, this.lastPlayedMs = 0});
  int count;
  int lastPlayedMs;

  Map<String, dynamic> toJson() => {'count': count, 'lastPlayedMs': lastPlayedMs};

  static PlayStat fromJson(Map<String, dynamic> m) => PlayStat(
        count: (m['count'] as int?) ?? 0,
        lastPlayedMs: (m['lastPlayedMs'] as int?) ?? 0,
      );
}

/// The part of the library that is not the files: playlists, favourites, where you are in a
/// track, and what you've been playing. The PC holds it; every device reads and writes it here.
///
/// Two revisions, not one. Playlists and favourites change rarely and are worth telling everyone
/// about; the play position changes several times a second. Sharing one revision would have every
/// device re-fetching the whole state continuously while a track plays, so the position carries
/// its own counter and rides along inside the event instead of triggering a fetch.
class LanStateStore {
  LanStateStore(this.file);

  final File file;

  final Set<String> favoriteTracks = {};
  final Set<String> favoriteAlbums = {};
  final Map<String, Playlist> playlists = {};

  /// De verzamelingen ([VerzamelingInfo]), op [VerzamelingInfo.sleutel].
  final Map<String, VerzamelingInfo> verzamelingen = {};
  final Map<String, PlayStat> plays = {};

  /// Duim omhoog of omlaag per nummer: id → `'up'` of `'down'`.
  ///
  /// Een kaart en geen twee verzamelingen, want een nummer heeft precies één oordeel — met twee
  /// verzamelingen kan het in allebei staan en is er geen antwoord op de vraag wat je ervan vindt.
  final Map<String, String> ratings = {};

  /// "Past / past niet in deze radio", per nummer én context — zie `radiosfeer.dart`. Sleutel →
  /// `{v, n, a, t, z, f, at}`. Een weggehaald oordeel blijft als lege `v` staan, zodat een late op van
  /// een toestel dat offline was het niet terugzet (de laatste op `at` wint).
  final Map<String, Map<String, dynamic>> radioSfeer = {};

  /// De brievenbus: overzichten "Radio afsluiten" voor een ander toestel (Saber, 23-10-2026: het overzicht komt waar
  /// je afsluit, of waar je startte). Sleutel → `{voor, sessie, at}`, met [voor] een zone (`dev:<id>`) of `'gsm'`.
  /// Afgehandeld blijft als `{klaar: true, at}` staan, zodat een late op het niet terugzet. Zie `radio.dart`.
  final Map<String, Map<String, dynamic>> radioOverzichten = {};

  /// Wat er op een van je toestellen opende, gehoord of overgeslagen: id → `{at, dev}` (wanneer, en welk toestel: zijn
  /// deviceId, `spk:<id>` voor een speaker, leeg voor de pc zelf). Elke shuffle houdt er rekening mee (schudvolgorde.dart,
  /// Saber 31-10-2026). Bewaard zolang de ronde loopt ([rondeBegin]), en altijd [kSchudWeg]; ouder valt eruit.
  final Map<String, Map<String, dynamic>> geopend = {};

  /// Sinds wanneer de ronde loopt (ms): wat sindsdien ergens opende of klonk, was al aan de beurt, en komt in elke shuffle
  /// pas na de rest (Saber, 11-12-2026: "eerst alles één keer"). Een toestel dat een lijst schudt die helemaal aan de beurt
  /// was, begint een nieuwe (op `ronde`). Zonder bewaarde ronde: [kRondeEersteKeer] terug.
  int get rondeBegin => _rondeBegin > 0
      ? _rondeBegin
      : (_rondeBegin = DateTime.now().millisecondsSinceEpoch - kRondeEersteKeer.inMilliseconds);
  int _rondeBegin = 0;

  /// Was [id] deze ronde al aan de beurt: geopend of beluisterd sinds [rondeBegin].
  bool alAanDeBeurt(String id) {
    final b = rondeBegin;
    return ((geopend[id]?['at'] as num?)?.toInt() ?? 0) >= b || (plays[id]?.lastPlayedMs ?? 0) >= b;
  }

  /// Overslaan duwt verder weg (Saber, 11-12-2026): id → `{d, at}`, met `d` hoe vaak overgeslagen, weggeëbd tot [at]
  /// ([overslaanDrukNa]). Wat minder dan een kwart weegt, valt eruit.
  final Map<String, Map<String, dynamic>> overgeslagen = {};

  /// Hoe vaak [id] nu nog als overgeslagen telt.
  double overslaanDruk(String id, {int? nuMs}) {
    final o = overgeslagen[id];
    if (o == null) return 0;
    final nu = nuMs ?? DateTime.now().millisecondsSinceEpoch;
    return overslaanDrukNa((o['d'] as num?)?.toDouble() ?? 0, (nu - ((o['at'] as num?)?.toInt() ?? nu)) / Duration.millisecondsPerDay);
  }

  /// Drie cijfers na de komma is genoeg voor een druk, en houdt state.json klein.
  static double _drie(double d) => (d * 1000).roundToDouble() / 1000;

  void _snoeiOvergeslagen(int nu) => overgeslagen.removeWhere((id, _) => overslaanCijfer(overslaanDruk(id, nuMs: nu)) == 0);

  /// Van wie je zelf iets koos — aangetikt, opgezocht, een radio van gestart: artistKey → `{n, at, naam}`. Voor je smaak
  /// (`smaak.dart`, 23-12-2026). Alleen op de pc nodig, dus niet in [snapshot].
  final Map<String, Map<String, dynamic>> zelfGekozen = {};

  /// Hetzelfde gekozen vanaf een ander toestel (een zone op afstand meldt het, en het toestel zelf ook) is één keuze.
  static const _zelfDubbel = 15000;

  /// Wat je op "Jouw smaak" instelde: `artiest:<artistKey>` of `hoek:<hoek>` → `{v, naam, at}`, met `v` een `Sturing` of
  /// leeg (weer gewoon). Leeg blijft staan, zodat een late op van een toestel dat offline was het niet terugzet.
  final Map<String, Map<String, dynamic>> smaakSturing = {};

  final _geopendNu = StreamController<({String trackId, String dev, int at})>.broadcast();

  /// Elk nummer dat ergens opent, meteen: zo schuiven de shuffles die elders lopen het naar achteren (de pc zegt het
  /// over de zonelijnen, zie `LanServer`).
  Stream<({String trackId, String dev, int at})> get geopendNu => _geopendNu.stream;

  /// Wat een radio op een toestel op proef haalde (zijn `RadioBesturing.opProef`), per toestel-id: `{ids, at}`.
  ///
  /// Saber, 20-11-2026, met TiK ToK "Op dit toestel" op zijn gsm terwijl de radio op de Shield liep: *"Kan het zijn dat
  /// hij de nummers opslaat op men gsm ?? Dat mag niet e voor de nummers die ik nog niet heb in men bibliotheek. Enkel na
  /// men beslissing als ik ze hou of niet"*. Een radio op de Shield laat de pc halen, maar zijn notitie staat op de Shield:
  /// de pc kende alleen zijn eigen radio, en de gsm zag die nummers als gewone nieuwe downloads (nieuw_op_toestel.dart).
  /// Op schijf, maar zonder [rev]: dit verandert bij elke landing en geen toestel hoeft daarvoor de staat opnieuw te
  /// halen. Een toestel dat twee weken niets meldde valt eruit.
  final Map<String, Map<String, dynamic>> radioOpProef = {};

  /// Alle id's die ergens een radio op proef heeft ([radioOpProef]).
  Set<String> get radioOpProefIds => _opProefIds ??= {
        for (final v in radioOpProef.values)
          for (final x in (v['ids'] as List? ?? const [])) '$x',
      };
  Set<String>? _opProefIds;

  /// De toestellen die nu slapen (een Shield met het scherm uit, wekker.dart): voor "slaapt" op de zonekaart (Saber,
  /// 31-10-2026). Niet op schijf: na een herstart van de pc meldt elk toestel het opnieuw.
  final Set<String> slapend = {};

  void _snoeiGeopend(int nu) {
    final grens = min(rondeBegin, nu - kSchudWeg.inMilliseconds);
    geopend.removeWhere((_, v) => ((v['at'] as num?)?.toInt() ?? 0) < grens);
  }
  PlaybackProgress progress = PlaybackProgress();

  /// Wat elk toestel het laatst meldde, per toestel-id — de zones (Saber, 21-10-2026: "als ik op de pc
  /// een liedje aan het spelen ben, dat de ander devices dit zien"). [progress] is alleen de laatste
  /// melding van wie dan ook; hier staat elk toestel apart, zodat de gsm ziet wat de pc speelt terwijl
  /// de iPad ook iets speelt. Zie `zones.dart`.
  ///
  /// Op schijf ([bewaarToestellen], `toestellen.json`), het laatste etmaal ([kToestelOnthouden]). Eerst niet: "na een
  /// herstart meldt elk spelend toestel binnen vijf seconden opnieuw" — maar een gepauzeerde gsm op de achtergrond meldt
  /// niets, want Android sluit zijn internet af (zijn verbinding.log, 12-12-2026: "geenInternet", op wifi). Na elke
  /// herstart van de pc was hij dus weg, en kon je pas overnemen als je de app op de gsm opende (Saber, 12-12-2026:
  /// "de app op de gsm moet open staan voor ik kan overnemen op de Mac").
  final Map<String, PlaybackProgress> perToestel = {};

  /// Waar [perToestel] staat: apart van [file], want de rij van een geschudde bibliotheek is groot en elke melding
  /// verandert hem.
  File get _toestellenBestand => File('${file.parent.path}${Platform.pathSeparator}toestellen.json');
  Timer? _toestellenTimer;

  /// Staat er een [bewaarToestellen] klaar (voor de toetsen)?
  bool get toestellenStraks => _toestellenTimer != null;

  void _bewaarToestellenStraks() {
    // Hoogstens om de tien seconden, en niet telkens opnieuw beginnen: een spelend toestel meldt zich om de paar
    // seconden, en dan kwam het bestand er nooit (12-12-2026: de tv stond er na een kwartier spelen nog met 10:39:56).
    _toestellenTimer ??= Timer(const Duration(seconds: 10), bewaarToestellen);
  }

  /// [perToestel] naar schijf: alleen wat jonger is dan [kToestelOnthouden].
  Future<void> bewaarToestellen() async {
    _toestellenTimer?.cancel();
    _toestellenTimer = null;
    try {
      final grens = DateTime.now().millisecondsSinceEpoch - kToestelOnthouden.inMilliseconds;
      final m = {
        for (final e in perToestel.entries)
          if (e.key.isNotEmpty && e.value.updatedAt >= grens) e.key: e.value.toJson(),
      };
      await file.parent.create(recursive: true);
      final tmp = File('${_toestellenBestand.path}.tmp');
      await tmp.writeAsString(jsonEncode(m));
      await tmp.rename(_toestellenBestand.path);
    } catch (_) {}
  }

  /// Terug van schijf, bij het opstarten. Alles gepauzeerd: wat echt nog speelt, meldt zich binnen vijf seconden zelf.
  Future<void> _laadToestellen() async {
    try {
      final f = _toestellenBestand;
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final grens = DateTime.now().millisecondsSinceEpoch - kToestelOnthouden.inMilliseconds;
      m.forEach((id, v) {
        if (id.isEmpty || v is! Map || perToestel.containsKey(id)) return;
        final p = PlaybackProgress.fromJson({...v.cast<String, dynamic>(), 'playing': false, 'overname': ''});
        if (p.updatedAt >= grens) perToestel[id] = p;
      });
    } catch (_) {}
  }

  final _zoneChanges = StreamController<String>.broadcast();

  /// Het toestel-id telkens als [perToestel] voor dat toestel veranderde.
  Stream<String> get zoneChanges => _zoneChanges.stream;

  final _overnames = StreamController<({String van, String naar, String trackId})>.broadcast();

  /// Een toestel ([naar]) meldt dat het overnam van [van] (een toestel-id, of `spk:<id>` voor een speaker). De pc zegt
  /// het de bron zelf — zie `LanServer` — want het signaal in de gedeelde stand kon de bron missen.
  Stream<({String van, String naar, String trackId})> get overnames => _overnames.stream;

  /// Per toestel hoeveel zijn klok afwijkt van die van de pc (pc min toestel), voor de speelstand.
  final Map<String, int> _klokVerschil = {};

  /// Het laatste "Speel op …" van de pc: welk toestel moet overnemen, met de stand erbij. Niet op
  /// schijf: een verzoek van gisteren voert niemand meer uit. Zie verder_luisteren.dart.
  Map<String, dynamic>? verzoek;

  int rev = 0;
  int progressRev = 0;

  final _changes = StreamController<Map<String, dynamic>>.broadcast();

  /// Bumps of [rev] / [progressRev], for the SSE feed.
  Stream<Map<String, dynamic>> get changes => _changes.stream;

  Timer? _saveTimer;

  /// Tombstones older than this are dropped: every device has long since caught up, and keeping
  /// them forever would grow the file without bound.
  static const _tombstoneTtlMs = 30 * 24 * 60 * 60 * 1000;

  Future<void> load() async {
    await _laadToestellen();
    try {
      if (!await file.exists()) return;
      final m = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      rev = (m['rev'] as int?) ?? 0;
      progressRev = (m['progressRev'] as int?) ?? 0;
      favoriteTracks.addAll([for (final t in (m['favoriteTracks'] as List? ?? const [])) t.toString()]);
      favoriteAlbums.addAll([for (final t in (m['favoriteAlbums'] as List? ?? const [])) t.toString()]);
      for (final p in (m['playlists'] as List? ?? const [])) {
        final pl = Playlist.fromJson((p as Map).cast<String, dynamic>());
        playlists[pl.id] = pl;
      }
      for (final v in (m['verzamelingen'] as List? ?? const [])) {
        final x = VerzamelingInfo.fromJson((v as Map).cast<String, dynamic>());
        if (x.naam.trim().isNotEmpty) verzamelingen[x.sleutel] = x;
      }
      (m['plays'] as Map?)?.forEach((k, v) {
        plays[k.toString()] = PlayStat.fromJson((v as Map).cast<String, dynamic>());
      });
      (m['ratings'] as Map?)?.forEach((k, v) {
        if (v == 'up' || v == 'down') ratings[k.toString()] = v as String;
      });
      final oud = DateTime.now().millisecondsSinceEpoch - _tombstoneTtlMs;
      (m['radioSfeer'] as Map?)?.forEach((k, v) {
        if (v is! Map) return;
        final r = v.cast<String, dynamic>();
        // Een weggehaald oordeel van lang geleden mag weg: elk toestel heeft het intussen gezien.
        if ('${r['v'] ?? ''}'.isEmpty && ((r['at'] as num?) ?? 0) < oud) return;
        radioSfeer[k.toString()] = r;
      });
      (m['radioOverzichten'] as Map?)?.forEach((k, v) {
        if (v is! Map) return;
        final r = v.cast<String, dynamic>();
        // Afgehandeld en lang geleden: elk toestel heeft het intussen gezien.
        if (r['klaar'] == true && ((r['at'] as num?) ?? 0) < oud) return;
        radioOverzichten[k.toString()] = r;
      });
      _rondeBegin = (m['rondeBegin'] as num?)?.toInt() ?? 0;
      (m['geopend'] as Map?)?.forEach((k, v) {
        if (v is Map) geopend[k.toString()] = v.cast<String, dynamic>();
      });
      (m['overgeslagen'] as Map?)?.forEach((k, v) {
        if (v is Map) overgeslagen[k.toString()] = v.cast<String, dynamic>();
      });
      _snoeiOvergeslagen(DateTime.now().millisecondsSinceEpoch);
      (m['zelfGekozen'] as Map?)?.forEach((k, v) {
        if (v is Map) zelfGekozen[k.toString()] = v.cast<String, dynamic>();
      });
      (m['smaakSturing'] as Map?)?.forEach((k, v) {
        if (v is! Map) return;
        final r = v.cast<String, dynamic>();
        if ('${r['v'] ?? ''}'.isEmpty && ((r['at'] as num?) ?? 0) < oud) return;
        smaakSturing[k.toString()] = r;
      });
      final tweeWekenGeleden = DateTime.now().millisecondsSinceEpoch - const Duration(days: 14).inMilliseconds;
      (m['radioOpProef'] as Map?)?.forEach((k, v) {
        if (v is Map && ((v['at'] as num?) ?? 0) >= tweeWekenGeleden) radioOpProef[k.toString()] = v.cast<String, dynamic>();
      });
      _opProefIds = null;
      _snoeiGeopend(DateTime.now().millisecondsSinceEpoch);
      if (m['progress'] != null) {
        progress = PlaybackProgress.fromJson((m['progress'] as Map).cast<String, dynamic>());
      }
    } catch (_) {
      // A truncated or hand-edited file must not stop the app from starting. Losing playlists is
      // bad; refusing to boot is worse, and the next save writes a clean file.
    }
  }

  Map<String, dynamic> toJson() => {
        'rev': rev,
        'progressRev': progressRev,
        'favoriteTracks': favoriteTracks.toList(),
        'favoriteAlbums': favoriteAlbums.toList(),
        'playlists': [for (final p in playlists.values) p.toJson()],
        if (verzamelingen.isNotEmpty) 'verzamelingen': [for (final v in verzamelingen.values) v.toJson()],
        'plays': {for (final e in plays.entries) e.key: e.value.toJson()},
        'ratings': ratings,
        'radioSfeer': radioSfeer,
        'radioOverzichten': radioOverzichten,
        'geopend': geopend,
        'rondeBegin': rondeBegin,
        if (overgeslagen.isNotEmpty) 'overgeslagen': overgeslagen,
        if (zelfGekozen.isNotEmpty) 'zelfGekozen': zelfGekozen,
        if (smaakSturing.isNotEmpty) 'smaakSturing': smaakSturing,
        if (radioOpProef.isNotEmpty) 'radioOpProef': radioOpProef,
        'progress': progress.toJson(),
      };

  /// Een radio zonder artiest kan een AI-lijst zijn. Een toestel van vóór 24-12-2026 zegt niet welke, alleen hoe ze heet:
  /// dan zoekt de pc haar op die naam, zodat ze toch als lijst naar een andere zone kan.
  Map<String, dynamic>? _metLijst(Map<String, dynamic>? radio) {
    if (radio == null || radio.containsKey('lijst') || '${radio['artiest'] ?? ''}'.trim().isNotEmpty) return radio;
    final naam = '${radio['naam'] ?? ''}'.trim();
    if (naam.isEmpty) return radio;
    Playlist? lijst;
    for (final p in playlists.values) {
      if (p.deleted || p.ai == null || (p.name != naam && p.ai!['naam'] != naam)) continue;
      if (lijst == null || p.updatedAt > lijst.updatedAt) lijst = p;
    }
    return lijst == null ? radio : {...radio, 'lijst': lijst.id};
  }

  /// The whole state a client needs. Small by design — playlists and favourites are ids, and
  /// plays only exist for tracks actually played.
  Map<String, dynamic> snapshot() => {
        'rev': rev,
        'progressRev': progressRev,
        'favoriteTracks': favoriteTracks.toList(),
        'favoriteAlbums': favoriteAlbums.toList(),
        'playlists': [for (final p in playlists.values) p.toJson()],
        if (verzamelingen.isNotEmpty) 'verzamelingen': [for (final v in verzamelingen.values) v.toJson()],
        'plays': {for (final e in plays.entries) e.key: e.value.toJson()},
        'ratings': ratings,
        'radioSfeer': radioSfeer,
        'radioOverzichten': radioOverzichten,
        ...rondeVoorToestellen(DateTime.now().millisecondsSinceEpoch),
        'progress': progress.toJson(),
        if (verzoek != null) 'verzoek': verzoek,
      };

  /// Wat een toestel voor de shuffle krijgt, zo klein mogelijk: dit gaat bij elke wijziging naar elk toestel, ook over
  /// mobiele data (dataverbruik, 27-10-2026).
  ///  * `geopend`: alleen de laatste [kSchudWeg], zoals altijd — de ronde staat apart.
  ///  * `ronde`: het begin, en de korte id's ([kortId]) van wat sindsdien opende. Wat sindsdien klonk, weet het toestel
  ///    al uit `plays`.
  ///  * `overgeslagen`: kort id → [overslaanCijfer], ook als het leeg is.
  Map<String, dynamic> rondeVoorToestellen(int nu) {
    final b = rondeBegin;
    final recent = nu - kSchudWeg.inMilliseconds;
    return {
      'geopend': {
        for (final e in geopend.entries)
          if (((e.value['at'] as num?)?.toInt() ?? 0) >= recent) e.key: e.value,
      },
      'ronde': {
        'begin': b,
        'al': [
          for (final e in geopend.entries)
            if (((e.value['at'] as num?)?.toInt() ?? 0) >= b) kortId(e.key),
        ],
      },
      // Ook leeg: zo weet een toestel dat er niets (meer) overgeslagen is, en houdt het geen oude cijfers vast.
      'overgeslagen': {
        for (final id in overgeslagen.keys)
          if (overslaanCijfer(overslaanDruk(id, nuMs: nu)) case final c when c > 0) kortId(id): c,
      },
    };
  }

  /// Apply a batch of operations from one device. Returns the resulting revisions.
  ///
  /// Unknown op types are skipped rather than refused: an older PC must keep working with a newer
  /// client, and dropping the one op it doesn't know beats rejecting the whole batch.
  Map<String, int> applyOps(List<dynamic> ops, {String deviceId = '', String deviceName = ''}) {
    var durableChanged = false;
    var progressChanged = false;
    // Wel op schijf, maar geen nieuwe [rev] (zie [radioOpProef]).
    var stilBewaren = false;
    // Een stand zonder rij ("queueMerk" alleen) waarvan de pc de rij niet (meer) heeft: het toestel moet hem opnieuw sturen.
    var rijNodig = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    // Voor wie er een overzicht in de brievenbus kwam: die krijgen een seintje (zie de server).
    final overzichtVoor = <String>{};

    for (final raw in ops) {
      if (raw is! Map) continue;
      final op = raw.cast<String, dynamic>();
      final at = (op['at'] as int?) ?? now;
      switch (op['type']) {
        case 'favorite':
          final id = (op['id'] ?? '') as String;
          if (id.isEmpty) break;
          final set = op['kind'] == 'album' ? favoriteAlbums : favoriteTracks;
          final on = (op['on'] ?? true) as bool;
          durableChanged |= on ? set.add(id) : set.remove(id);

        case 'playlist.create':
          final id = (op['id'] ?? '') as String;
          if (id.isEmpty || playlists.containsKey(id)) break;
          playlists[id] = Playlist(
            id: id,
            name: (op['name'] ?? 'Nieuwe afspeellijst') as String,
            trackIds: [for (final t in (op['trackIds'] as List? ?? const [])) t.toString()],
            updatedAt: at,
          );
          durableChanged = true;

        case 'playlist.rename':
          final p = playlists[op['id']];
          // Last write wins, by the client's clock. An edit older than what we already have is a
          // device that was offline replaying its backlog — its version is genuinely out of date.
          if (p == null || at < p.updatedAt) break;
          p.name = (op['name'] ?? p.name) as String;
          p.updatedAt = at;
          durableChanged = true;

        case 'playlist.setTracks':
          final p = playlists[op['id']];
          if (p == null || at < p.updatedAt) break;
          p.trackIds = [for (final t in (op['trackIds'] as List? ?? const [])) t.toString()];
          p.updatedAt = at;
          durableChanged = true;

        case 'playlist.ai':
          // Een AI-lijst (ai_lijst.dart): het hele voorstel en de nummers die je al hebt in één keer, laatste schrijver
          // wint — zoals setTracks. Een toestel dat deze op niet kent, slaat hem over ([applyOps]: onbekend = overslaan).
          final p = playlists[op['id']];
          if (p == null || at < p.updatedAt) break;
          final ai = op['ai'];
          p.ai = ai is Map ? Map<String, dynamic>.from(ai) : null;
          if (op['trackIds'] is List) p.trackIds = [for (final t in op['trackIds'] as List) t.toString()];
          if (op['name'] is String && (op['name'] as String).trim().isNotEmpty) p.name = op['name'] as String;
          p.updatedAt = at;
          durableChanged = true;

        case 'playlist.add':
          final p = playlists[op['id']];
          if (p == null) break;
          final add = [for (final t in (op['trackIds'] as List? ?? const [])) t.toString()];
          // Adding the same song twice is a real thing to want in a playlist, so no dedupe here.
          p.trackIds = [...p.trackIds, ...add];
          p.updatedAt = at;
          durableChanged = true;

        case 'playlist.remove':
          final p = playlists[op['id']];
          if (p == null) break;
          final drop = {for (final t in (op['trackIds'] as List? ?? const [])) t.toString()};
          p.trackIds = [for (final t in p.trackIds) if (!drop.contains(t)) t];
          p.updatedAt = at;
          durableChanged = true;

        case 'playlist.delete':
          final p = playlists[op['id']];
          if (p == null || p.deleted) break;
          p.deletedAt = at;
          p.trackIds = const [];
          p.updatedAt = at;
          durableChanged = true;

        // Verzamelingen (verzameling.dart, 21-11-2026). Een naam is de sleutel, klein geschreven; een nieuwere bewerking
        // wint, net als bij een afspeellijst. Wat er in de MAP staat, regelt de pc zelf (een verhuizing); dit is de naam,
        // de koppelingen, en een verzameling die nog leeg is.
        case 'verzameling.maak':
          final naam = ((op['naam'] ?? '') as String).trim();
          if (naam.isEmpty) break;
          final v = verzamelingen[naam.toLowerCase()];
          if (v == null) {
            verzamelingen[naam.toLowerCase()] = VerzamelingInfo(naam: naam, updatedAt: at);
            durableChanged = true;
          } else if (v.deleted && at >= v.updatedAt) {
            v
              ..deletedAt = null
              ..naam = naam
              ..koppelingen = []
              ..updatedAt = at;
            durableChanged = true;
          }

        case 'verzameling.koppel':
        case 'verzameling.ontkoppel':
          final naam = ((op['naam'] ?? '') as String).trim();
          if (naam.isEmpty) break;
          final ids = [for (final t in (op['ids'] as List? ?? const [])) t.toString()];
          final v = verzamelingen.putIfAbsent(naam.toLowerCase(), () => VerzamelingInfo(naam: naam, updatedAt: at));
          if (v.deleted) {
            if (at < v.updatedAt) break;
            v.deletedAt = null;
          }
          if (op['type'] == 'verzameling.koppel') {
            final al = v.koppelingen.toSet();
            v.koppelingen = [...v.koppelingen, for (final id in ids) if (al.add(id)) id];
          } else {
            final weg = ids.toSet();
            v.koppelingen = [for (final id in v.koppelingen) if (!weg.contains(id)) id];
          }
          v.updatedAt = at;
          durableChanged = true;

        case 'verzameling.hernoem':
          final van = ((op['van'] ?? '') as String).trim().toLowerCase();
          final naar = ((op['naar'] ?? '') as String).trim();
          final v = verzamelingen[van];
          if (v == null || v.deleted || naar.isEmpty || at < v.updatedAt) break;
          verzamelingen.remove(van);
          final doel = verzamelingen[naar.toLowerCase()];
          verzamelingen[naar.toLowerCase()] = VerzamelingInfo(
            naam: naar,
            koppelingen: [...{...?doel?.koppelingen, ...v.koppelingen}],
            updatedAt: at,
          );
          durableChanged = true;

        case 'verzameling.weg':
          final v = verzamelingen[((op['naam'] ?? '') as String).trim().toLowerCase()];
          if (v == null || v.deleted || at < v.updatedAt) break;
          v
            ..deletedAt = at
            ..koppelingen = []
            ..updatedAt = at;
          durableChanged = true;

        case 'played':
          final id = (op['trackId'] ?? '') as String;
          if (id.isEmpty) break;
          final stat = plays.putIfAbsent(id, PlayStat.new);
          stat.count += 1;
          if (at > stat.lastPlayedMs) stat.lastPlayedMs = at;
          durableChanged = true;

        case 'radioOpProef':
          // Wat de radio op [deviceId] op proef heeft — zie [radioOpProef]. Leeg: niets (meer).
          if (deviceId.isEmpty) break;
          final ids = [for (final x in (op['ids'] as List? ?? const [])) '$x'];
          _opProefIds = null;
          if (ids.isEmpty) {
            if (radioOpProef.remove(deviceId) != null) stilBewaren = true;
          } else {
            radioOpProef[deviceId] = {'ids': ids, 'at': at};
            stilBewaren = true;
          }

        case 'slaapt':
          // Een toestel valt in slaap of wordt wakker. Alleen de zonelijst hoeft het te weten.
          if (deviceId.isEmpty) break;
          final nu = op['value'] == true;
          if (nu ? slapend.add(deviceId) : slapend.remove(deviceId)) _zoneChanges.add(deviceId);

        case 'opened':
          // Een nummer opende op [deviceId] — gehoord of overgeslagen, dat weet niemand nog. Telt NIET als beluisterd
          // (dat is 'played'); alleen om het drie dagen uit elke shuffle te houden (Saber, 31-10-2026).
          final id = (op['trackId'] ?? '') as String;
          if (id.isEmpty) break;
          final was = (geopend[id]?['at'] as num?)?.toInt() ?? 0;
          if (at >= was) geopend[id] = {'at': at, 'dev': deviceId};
          _snoeiGeopend(now);
          _geopendNu.add((trackId: id, dev: deviceId, at: at));
          durableChanged = true;

        case 'skipped':
          // Overgeslagen in een shuffle (Saber, 11-12-2026: "overslaan duwt verder weg"). Geen nieuwe [rev]: het opende
          // net iets anders, en die 'opened' brengt dit mee naar elk toestel.
          final id = (op['trackId'] ?? '') as String;
          if (id.isEmpty) break;
          final o = overgeslagen[id];
          final was = (o?['at'] as num?)?.toInt() ?? at;
          final d = (o?['d'] as num?)?.toDouble() ?? 0;
          // Een late melding (een toestel dat zonder pc speelde) telt mee voor zover ze nog telt, en zet [at] niet terug.
          overgeslagen[id] = at >= was
              ? {'d': _drie(overslaanDrukNa(d, (at - was) / Duration.millisecondsPerDay) + 1), 'at': at}
              : {'d': _drie(d + overslaanDrukNa(1, (was - at) / Duration.millisecondsPerDay)), 'at': was};
          _snoeiOvergeslagen(now);
          stilBewaren = true;

        case 'zelf':
          // Je koos zelf iets van deze artiest — zie [zelfGekozen].
          final naam = '${op['artiest'] ?? ''}'.trim();
          final sleutel = artistKey(naam);
          if (sleutel.isEmpty) break;
          final was = zelfGekozen[sleutel];
          final wanneer = (was?['at'] as num?)?.toInt() ?? 0;
          if (was != null && (at - wanneer).abs() < _zelfDubbel) break;
          zelfGekozen[sleutel] = {
            'n': ((was?['n'] as num?)?.toInt() ?? 0) + 1,
            'at': at > wanneer ? at : wanneer,
            'naam': naam,
          };
          stilBewaren = true;

        case 'smaak':
          // − / + / ⊘ op "Jouw smaak" — zie [smaakSturing]. De laatste op `at` wint.
          final soort = '${op['soort'] ?? ''}', naam = '${op['naam'] ?? ''}'.trim();
          final kern = soort == 'artiest' ? artistKey(naam) : (soort == 'hoek' ? naam : '');
          if (kern.isEmpty) break;
          final was = smaakSturing['$soort:$kern'];
          if (was != null && ((was['at'] as num?) ?? 0) > at) break;
          final v = '${op['v'] ?? ''}';
          smaakSturing['$soort:$kern'] = {
            'v': const {'meer', 'minder', 'niet'}.contains(v) ? v : '',
            'naam': naam,
            'at': at,
          };
          stilBewaren = true;

        case 'ronde':
          // Een toestel schudde een lijst die deze ronde al helemaal aan de beurt was: een nieuwe ronde. Alleen vooruit,
          // en niet in de toekomst (een toestel met een verkeerde klok).
          final begin = (op['begin'] as num?)?.toInt() ?? at;
          if (begin <= rondeBegin || begin > now + 60000) break;
          _rondeBegin = begin;
          _snoeiGeopend(now);
          durableChanged = true;

        case 'rating':
          // Duim omhoog of omlaag. Een lege waarde is "ik vind er toch niets van" en HAALT het
          // oordeel weg — dat is geen derde stand maar het ontbreken van een stand, en zo loopt de
          // kaart niet vol met lege waarden.
          final id = (op['trackId'] ?? '') as String;
          if (id.isEmpty) break;
          final waarde = (op['value'] ?? '') as String;
          if (waarde == 'up' || waarde == 'down') {
            durableChanged |= ratings[id] != waarde;
            ratings[id] = waarde;
          } else {
            durableChanged |= ratings.remove(id) != null;
          }

        case 'radio.overzicht':
          // De brievenbus — zie [radioOverzichten]. De laatste op `at` wint; afgehandeld komt niet terug.
          final sleutel = '${op['key'] ?? ''}';
          final voor = '${op['voor'] ?? ''}';
          final sessie = op['sessie'];
          if (sleutel.isEmpty || voor.isEmpty || sessie is! Map) break;
          final was = radioOverzichten[sleutel];
          if (was != null && (was['klaar'] == true || ((was['at'] as num?) ?? 0) > at)) break;
          radioOverzichten[sleutel] = {'voor': voor, 'sessie': sessie, 'at': at};
          overzichtVoor.add(voor);
          durableChanged = true;

        case 'radio.overzicht.klaar':
          final sleutel = '${op['key'] ?? ''}';
          if (sleutel.isEmpty) break;
          final was = radioOverzichten[sleutel];
          if (was != null && ((was['at'] as num?) ?? 0) > at) break;
          radioOverzichten[sleutel] = {'klaar': true, 'at': at};
          durableChanged = true;

        case 'radio.sfeer':
          // "Past / past niet in deze radio" — zie `radiosfeer.dart`. De laatste op `at` wint.
          final sleutel = (op['key'] ?? '') as String;
          if (sleutel.isEmpty) break;
          final was = radioSfeer[sleutel];
          if (was != null && ((was['at'] as num?) ?? 0) > at) break;
          final v = '${op['v'] ?? ''}';
          radioSfeer[sleutel] = {
            'v': v == 'past' || v == 'pastniet' ? v : '',
            'n': '${op['n'] ?? ''}',
            'a': '${op['a'] ?? ''}',
            't': '${op['t'] ?? ''}',
            'z': '${op['z'] ?? ''}',
            'f': '${op['f'] ?? ''}',
            'at': at,
          };
          durableChanged = true;

        case 'progress':
          // Only ever moves forward. Two devices both reporting means the most recent one is
          // where you actually are; an older report arriving late must not drag you backwards.
          //
          // Op de klok van de PC, sinds 17-10-2026 ("Hier verder luisteren"): een toestel waarvan
          // de klok achterloopt, werd anders stil genegeerd, en dan kon het nooit overnemen. Per
          // toestel wordt onthouden hoeveel zijn klok afwijkt ([_klokVerschil], het kleinste verschil
          // dat ooit gezien is: onderweg komt er alleen vertraging bij). Zo blijft een te late melding
          // van hetzelfde toestel achter, en telt een scheve klok niet meer.
          final verschil = now - at;
          final bekend = _klokVerschil[deviceId];
          final schatting = bekend == null || verschil < bekend ? verschil : bekend;
          _klokVerschil[deviceId] = schatting;
          final opPc = at + schatting;
          // De rij, of — als het toestel alleen zijn merkteken stuurde ([rijMerk]) — de rij die hij de vorige keer meegaf.
          final gestuurd = op['queue'] as List?;
          final merk = op['queueMerk'] as String?;
          final vorige = perToestel[deviceId]?.queue;
          final List<String> rij;
          if (gestuurd != null) {
            rij = [for (final t in gestuurd) t.toString()];
          } else if (merk != null && vorige != null && rijMerk(vorige) == merk) {
            rij = vorige;
          } else {
            rij = vorige ?? const [];
            if (merk != null) rijNodig = true;
          }
          final melding = PlaybackProgress(
            trackId: (op['trackId'] ?? '') as String,
            positionMs: (op['positionMs'] as int?) ?? 0,
            queue: rij,
            index: (op['index'] as int?) ?? 0,
            playing: (op['playing'] ?? false) as bool,
            updatedAt: opPc,
            deviceId: deviceId,
            deviceName: deviceName,
            shuffle: op['shuffle'] == true,
            repeat: (op['repeat'] ?? 'off') as String,
            overname: (op['overname'] ?? '') as String,
            radio: _metLijst((op['radio'] as Map?)?.cast<String, dynamic>()),
            volume: (op['volume'] as num?)?.toInt() ?? -1,
            stroom: (op['stroom'] as Map?)?.cast<String, dynamic>(),
            volgend: '${op['volgend'] ?? ''}',
            versie: '${op['versie'] ?? ''}',
            volgt: '${op['volgt'] ?? ''}',
          );
          // Per toestel eerst: ook een melding die achter de laatste van een ANDER toestel valt, is
          // voor zijn eigen zone nieuw. Alleen een oudere van hetzelfde toestel valt weg.
          final eerder = perToestel[deviceId];
          if (eerder == null || opPc >= eerder.updatedAt) {
            perToestel[deviceId] = melding;
            if (deviceId.isNotEmpty) {
              _zoneChanges.add(deviceId);
              _bewaarToestellenStraks();
            }
          }
          // Nam dit toestel net over: de pc zegt het de bron zelf ([overnames]), want die kon het missen.
          if (melding.overname.isNotEmpty && melding.overname != deviceId) {
            _overnames.add((van: melding.overname, naar: deviceId, trackId: melding.trackId));
          }
          // Alleen voor zijn eigen zone: de bron die net overgenomen werd en pauzeert, meldt dat ([alleenZone]), maar
          // "waar je gebleven bent" blijft bij wie overnam. Zonder dit slikte de bron die melding in (zijn stilvenster
          // van zes seconden), en stond hij in de zonelijst nog als spelend (Saber, 23-10-2026).
          if (op['alleenZone'] == true) break;
          if (opPc < progress.updatedAt) break;
          progress = melding;
          progressChanged = true;

        case 'verzoek':
          // "Speel op …": het toestel [naar] neemt over, met de stand die erbij staat.
          final naar = (op['naar'] ?? '') as String;
          if (naar.isEmpty) break;
          verzoek = {...op, 'at': now, 'deviceId': deviceId, 'deviceName': deviceName}..remove('type');
          progressChanged = true;
      }
    }

    if (stilBewaren && !durableChanged && !progressChanged) _scheduleSave();
    if (durableChanged) rev++;
    if (progressChanged) progressRev++;
    if (durableChanged || progressChanged) {
      _pruneTombstones();
      _scheduleSave();
      _changes.add({
        'rev': rev,
        'progressRev': progressRev,
        if (progressChanged) 'progress': progress.toJson(),
        if (progressChanged && verzoek != null) 'verzoek': verzoek,
        'from': deviceId,
        if (overzichtVoor.isNotEmpty) 'overzichtVoor': overzichtVoor.toList(),
      });
    }
    // [rijApart]: deze pc kent een stand zonder rij ([rijMerk]); een oudere zegt het niet, en krijgt dus altijd de rij.
    return {'rev': rev, 'progressRev': progressRev, 'rijApart': 1, if (rijNodig) 'rijNodig': 1};
  }

  /// Nummers die op de pc verhuisden en daardoor een ander id kregen (oud → nieuw): alles wat aan het oude hing, hangt
  /// aan het nieuwe. Had het nieuwe ook al iets — het stond er vroeger al eens — dan tellen de keren op en wint de laatste.
  ///
  /// Voor een nummer dat uit een versiemap terug naar zijn album gaat (`zetScheveAnkersRecht`; Saber, 26-12-2026, "Spirit
  /// (cd)"). De rij die een toestel nu speelt blijft zoals het die meldde ([LanCatalog.track] kent het oude id nog).
  void nummersVerhuisd(Map<String, String> ids) {
    var iets = false;
    String naar(String id) {
      final n = ids[id];
      if (n == null) return id;
      iets = true;
      return n;
    }

    List<String> lijst(List<String> l) => {for (final id in l) naar(id)}.toList();
    Object? diep(Object? j) => switch (j) {
          final Map m => {for (final e in m.entries) '${e.key}': e.key == 'id' ? naar('${e.value}') : diep(e.value)},
          final List l => [for (final x in l) diep(x)],
          _ => j,
        };
    int om(Map<String, dynamic>? v) => (v?['at'] as num?)?.toInt() ?? 0;

    final nu = DateTime.now().millisecondsSinceEpoch;
    for (final MapEntry(key: oud, value: nieuw) in ids.entries) {
      if (oud == nieuw) continue;
      if (favoriteTracks.remove(oud)) favoriteTracks.add(naar(oud));
      if (plays.remove(oud) case final p?) {
        final al = plays[naar(oud)] ?? PlayStat();
        plays[nieuw] = PlayStat(count: al.count + p.count, lastPlayedMs: max(al.lastPlayedMs, p.lastPlayedMs));
      }
      if (ratings.remove(oud) case final r?) ratings.putIfAbsent(naar(oud), () => r);
      for (final kaart in [geopend, overgeslagen]) {
        final v = kaart.remove(oud);
        if (v != null && om(v) >= om(kaart[naar(oud)])) kaart[nieuw] = v;
      }
    }
    for (final p in playlists.values) {
      if (!p.trackIds.any(ids.containsKey) && p.ai == null) continue;
      final was = iets;
      iets = false;
      final nummers = lijst(p.trackIds);
      final ai = diep(p.ai) as Map<String, dynamic>?;
      if (iets) {
        p
          ..trackIds = nummers
          ..ai = ai
          ..updatedAt = nu;
      }
      iets = iets || was;
    }
    for (final v in verzamelingen.values) {
      if (!v.koppelingen.any(ids.containsKey)) continue;
      v
        ..koppelingen = lijst(v.koppelingen)
        ..updatedAt = nu;
    }
    if (!iets) return;
    rev++;
    _scheduleSave();
    _changes.add({'rev': rev, 'progressRev': progressRev, 'from': ''});
  }

  void _pruneTombstones() {
    final cutoff = DateTime.now().millisecondsSinceEpoch - _tombstoneTtlMs;
    playlists.removeWhere((_, p) => p.deleted && p.deletedAt! < cutoff);
    verzamelingen.removeWhere((_, v) => v.deleted && v.deletedAt! < cutoff);
  }

  /// Writes are debounced: the play position alone would otherwise hit the disk several times a
  /// second, for a file nothing reads until the next start.
  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), save);
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await file.parent.create(recursive: true);
      // Write beside it and rename: a power cut halfway through a direct write leaves a truncated
      // file, and that file is the only copy of your playlists.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()));
      await tmp.rename(file.path);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await save();
    await bewaarToestellen();
    await _changes.close();
    await _zoneChanges.close();
    await _overnames.close();
    await _geopendNu.close();
  }
}
