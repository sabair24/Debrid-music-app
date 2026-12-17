/// Wat je hoort na een tik op een liedje in de zoekbalk dat je nog niet hebt (17-12-2026).
///
/// Saber koos: meteen spelen terwijl het binnenkomt, met de rest van de rij erachter; na 15 seconden als volgende; in
/// de gekozen zone; en een strook met Stop. Hier het echte [NieuwSpeler.speelNummer] op een toestel, met een
/// nagebootste pc die zegt wanneer het te horen is en wanneer het er staat.
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show NieuwSpeler;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/netsoort.dart';
import 'package:debridmusic/offline.dart';
import 'package:debridmusic/onderweg.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/zone_lijst.dart';
import 'package:debridmusic/zone_speler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const _groei = 'http://pc.invalid/groei/g7.flac';
Track _t(String titel, {String? pad}) =>
    Track(path: pad ?? 'x/$titel.flac', title: titel, artist: 'Wes', album: 'W', trackNo: 1, isFlac: true);

/// De pc: [klinkbaar] en [klaar] beslist de toets.
class _Pc extends RemoteClient {
  _Pc() : super(RemoteEndpoint(baseUrl: Uri.parse('http://192.168.0.2:47820'), token: 't'));
  bool klinkbaar = false, klaar = false, mislukt = false;
  final vragen = <Map<String, dynamic>>[];
  List<Object?> get ops => [for (final v in vragen) v['op']];

  @override
  Future<Map<String, dynamic>> ask(String path, Map<String, dynamic> body) async {
    vragen.add(body);
    return switch (body['op']) {
      'begin' => {'ok': true},
      'haal' => {'id': 'r1'},
      'stand' when mislukt => {'stand': 'mislukt'},
      'stand' when klaar => {'stand': 'klaar', 'trackId': 'id-alane'},
      'stand' => {'stand': 'onderweg', 'deel': .4, if (klinkbaar) 'groei': 'g7'},
      _ => <String, dynamic>{},
    };
  }
}

class _Lib extends LibraryStore {
  _Lib(this.pc);
  final _Pc pc;
  @override
  RemoteClient? get remote => pc;
  @override
  bool get isRemote => true;
  @override
  Album? albumForPath(String path) => null;
  @override
  void hoesNaLanding(Track t) {}
  @override
  Future<bool> loadRemote({bool quiet = false, bool naEen304 = false, bool vers = false}) async {
    tracks
      ..clear()
      ..add(_t('Alane', pad: 'pc/alane.flac'));
    return true;
  }

  @override
  String? gedeeldId(String path) => path == 'pc/alane.flac' ? 'id-alane' : null;
}

/// De speler van dit toestel. [opent]: gaat de stroom ook echt open (met een duur)?
class _Speler extends ChangeNotifier implements PlayerStore {
  final gedaan = <String>[];
  bool opent = true;
  @override
  int keuzes = 0;
  @override
  Track? current = _t('Wat er speelde');
  @override
  bool playing = true;
  @override
  Duration position = const Duration(seconds: 30);
  @override
  Duration duration = const Duration(seconds: 200);
  @override
  bool get speeltErgens => playing;
  @override
  Duration get positieErgens => position;
  @override
  Duration get duurErgens => duration;
  @override
  bool hasNext = true;
  @override
  bool radioMode = false;
  @override
  bool radioDroog = false;
  @override
  bool naarSpeaker = false;
  @override
  int get currentIndex => 0;
  @override
  List<Track> get queueTracks => [?current];

  void _nu(Track t, {bool open = true}) {
    keuzes++;
    current = t;
    playing = true;
    position = Duration.zero;
    duration = open ? const Duration(seconds: 200) : Duration.zero;
  }

  @override
  Future<void> speelStroomNuMetRest(String adres,
      {required String titel, required String artiest, String album = ''}) async {
    gedaan.add('stroom $adres');
    _nu(_t(titel, pad: adres), open: opent);
  }

  @override
  Future<void> playUrl(String url, {required String title, String artist = '', String album = ''}) async {
    gedaan.add('enkel $url');
    _nu(_t(title, pad: url), open: opent);
  }

  @override
  Future<void> speelNuMetRest(Track t) async {
    gedaan.add('nu ${t.title}');
    _nu(t);
  }

  @override
  void speelHierna(List<Track> l, {bool? aanvulling}) => gedaan.add('hierna ${l.first.title}');
  @override
  void zetAchteraan(List<Track> l, {bool? aanvulling}) {
    if (l.isNotEmpty) gedaan.add('achteraan ${l.first.title}');
  }

  @override
  Future<void> playQueue(List<Track> l, int i, {Object? cover}) async {
    gedaan.add('rij ${l.first.title}');
    _nu(l.first);
  }

  @override
  void wordtLokaal(String adres, Track t) {
    gedaan.add('lokaal ${t.path}');
    if (current?.path == adres) current = t;
  }

  @override
  Future<void> springNaar(int i) async {
    gedaan.add('open $i');
    duration = const Duration(seconds: 200);
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Dm extends ChangeNotifier implements DownloadManager {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Zone extends ChangeNotifier implements ZoneSpeler {
  _Zone(this.zoneId, this.gedaan);
  @override
  final String zoneId;
  final List<String> gedaan;
  @override
  ZoneStaat? get zone => null;
  @override
  Track? current = _t('In de keuken');
  @override
  bool playing = true;
  @override
  bool get speeltErgens => playing;
  @override
  Duration get positieErgens => position;
  @override
  Duration get duurErgens => duration;
  @override
  bool get hasNext => true;
  @override
  bool get radioMode => false;
  @override
  Duration position = const Duration(seconds: 10);
  @override
  Duration duration = const Duration(seconds: 100);
  @override
  Future<void> speelNuMetRest(Track t) async => gedaan.add('nu ${t.title}');
  @override
  void speelHierna(List<Track> l) => gedaan.add('hierna ${l.first.title}');
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// Wat er op de gsm staat: het komt binnen als de toets het zegt.
class _OpGsm extends OfflineStore {
  final gevraagd = <String>[];
  final binnen = Completer<bool>();
  @override
  Future<bool> haalEnWacht(
      {required String libraryPath,
      required String title,
      required String artist,
      required String album,
      Duration tot = const Duration(minutes: 5)}) {
    gevraagd.add(libraryPath);
    return binnen.future;
  }
}

class _Opstelling {
  _Opstelling(this.t, {this.mobiel = false});
  final WidgetTester t;
  final bool mobiel;
  final opGsm = _OpGsm();
  final pc = _Pc();
  final speler = _Speler();
  var klok = DateTime(2026, 12, 17, 12);
  late final onderweg = Onderweg(nu: () => klok);
  late final nieuw = NieuwSpeler(onderweg: onderweg);
  late final zones = ZoneLijst(hier: 'dev:gsm');
  final inKeuken = <String>[];
  late final gekozen = GekozenZone(lijst: zones, maak: (id) => _Zone(id, inKeuken), bewaar: (_) {});
  late BuildContext ctx;
  bool? uit;
  var klaar = false;

  Future<void> bouw() async {
    final c = AppSettings();
    final online = OnlineService(c);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettings>.value(value: c),
        ChangeNotifierProvider<LibraryStore>.value(value: _Lib(pc)),
        ChangeNotifierProvider<PlayerStore>.value(value: speler),
        ChangeNotifierProvider<DownloadManager>.value(value: _Dm()),
        ChangeNotifierProvider<GekozenZone>.value(value: gekozen),
        Provider<OnlineService>.value(value: online),
        if (mobiel) ...[
          ChangeNotifierProvider<NetsoortStore>.value(value: NetsoortStore()..zetVoorToets(Netsoort.mobiel)),
          ChangeNotifierProvider<OfflineStore>.value(value: opGsm),
        ],
      ],
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      }))),
    ));
  }

  Future<void> tik([TikKeuze keuze = TikKeuze.nu]) async {
    nieuw.speelNummer(ctx, artiest: 'Wes', titel: 'Alane', keuze: keuze).then((u) {
      uit = u;
      klaar = true;
    });
    await wacht(1);
  }

  /// [s] seconden verder, ook op de klok van de strook.
  Future<void> wacht(int s) async {
    for (var i = 0; i < s * 4; i++) {
      klok = klok.add(const Duration(milliseconds: 250));
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> opruimen() async {
    pc.mislukt = true;
    await wacht(8);
    await t.pumpWidget(const SizedBox());
    await wacht(6);
  }
}

void main() {
  late Directory map;
  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_tikspeelt_');
    setAppDirForTest(map.path);
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('DE KERN: nu — het klinkt zodra de pc het zegt, met de rest erachter, en wordt daarna je eigen nummer',
      (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik();
    expect(o.pc.vragen.first, {'op': 'begin', 'tik': true}, reason: 'een tik is geen radio');
    expect(o.pc.vragen[1]['meeluisteren'], isTrue);
    await o.wacht(2);
    expect(o.speler.gedaan, isEmpty, reason: 'wat er speelt gaat door');
    expect(o.onderweg.wachtend.single.deel, .4);

    o.pc.klinkbaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['stroom $_groei']);
    expect(o.onderweg.wachtend, isEmpty, reason: 'de strook verdwijnt zodra het speelt');

    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['stroom $_groei', 'lokaal pc/alane.flac'], reason: 'niet opnieuw openen');
    expect(o.uit, isTrue);
    expect(o.pc.ops, isNot(contains('einde')));
    await o.opruimen();
  });

  testWidgets('DE KERN: duurt het langer dan 15 seconden, dan onderbreekt het niets en komt het als volgende', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik();
    await o.wacht(16);
    expect(o.onderweg.wachtend.single.landing, Landing.hierna);
    o.pc.klinkbaar = true;
    await o.wacht(3);
    expect(o.speler.gedaan, isEmpty, reason: 'niet midden in een ander liedje beginnen');
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['hierna Alane']);
    expect(find.textContaining('komt als volgende'), findsOneWidget);
    await o.opruimen();
  });

  testWidgets('na 15 seconden en de rij is intussen afgelopen: dan toch meteen', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik();
    await o.wacht(16);
    o.pc.klinkbaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, isEmpty);
    o.speler
      ..playing = false
      ..hasNext = false
      ..position = o.speler.duration;
    await o.wacht(1);
    expect(o.speler.gedaan, ['stroom $_groei']);
    await o.opruimen();
  });

  testWidgets('je koos intussen zelf iets anders: niets overnemen, alleen in je bibliotheek', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik();
    o.speler.keuzes++;
    o.pc.klinkbaar = true;
    await o.wacht(2);
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, isEmpty);
    expect(find.textContaining('staat nu in je bibliotheek'), findsOneWidget);
    await o.opruimen();
  });

  testWidgets('Stop in de strook: de pc laat het vallen, er speelt niets en er komt geen volgende ronde', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik();
    await o.wacht(1);
    o.onderweg.stop(o.onderweg.wachtend.single);
    await o.wacht(3);
    expect(o.klaar, isTrue);
    expect(o.uit, isNull, reason: 'niet "nergens gevonden"');
    expect(o.pc.ops.where((x) => x == 'haal'), hasLength(1));
    expect(o.pc.ops, contains('laatvallen'));
    expect(o.speler.gedaan, isEmpty);
    expect(find.textContaining('nergens gevonden'), findsNothing);
    await o.opruimen();
  });

  testWidgets('DE KERN: in een andere zone — pas als het helemaal op de pc staat, en daar', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    o.gekozen.kies('sonos:keuken');
    await o.tik();
    expect(o.pc.vragen[1].containsKey('meeluisteren'), isFalse, reason: 'een speaker kan geen half bestand spelen');
    o.pc.klinkbaar = true;
    await o.wacht(2);
    // Intussen terug naar dit toestel: het blijft waar je tikte.
    o.gekozen.kies('dev:gsm');
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.inKeuken, ['nu Alane']);
    expect(o.speler.gedaan, isEmpty);
    await o.opruimen();
  });

  testWidgets('hierna en achteraan onderbreken niets, ook niet met een stroom die al kan klinken', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik(TikKeuze.achteraan);
    o.pc.klinkbaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, isEmpty);
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['achteraan Alane']);
    await o.opruimen();
  });

  testWidgets('nog eens aangetikt terwijl het binnenkomt: geen tweede haal, wel de nieuwe keuze', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik(TikKeuze.achteraan);
    o.pc.klinkbaar = true;
    await o.wacht(2);
    unawaited(o.nieuw.speelNummer(o.ctx, artiest: 'Wes', titel: 'Alane', keuze: TikKeuze.nu));
    expect(o.speler.gedaan, ['stroom $_groei'], reason: 'het kon al klinken: meteen');
    await o.wacht(1);
    expect(o.pc.ops.where((x) => x == 'haal'), hasLength(1));
    expect(o.speler.gedaan, hasLength(1));
    await o.opruimen();
  });

  testWidgets('ging de stroom nooit open, dan speelt het gelande nummer', (t) async {
    final o = _Opstelling(t)..speler.opent = false;
    await o.bouw();
    await o.tik();
    o.pc.klinkbaar = true;
    await o.wacht(2);
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['stroom $_groei', 'lokaal pc/alane.flac', 'open 0']);
    await o.opruimen();
  });

  testWidgets('op mobiele data eerst op je gsm, dan pas spelen (Saber, 02-11-2026)', (t) async {
    final o = _Opstelling(t, mobiel: true);
    await o.bouw();
    await o.tik();
    expect(o.pc.vragen[1].containsKey('meeluisteren'), isFalse);
    o.pc.klaar = true;
    await o.wacht(2);
    expect(o.opGsm.gevraagd, ['pc/alane.flac']);
    expect(o.speler.gedaan, isEmpty, reason: 'nog niet op de gsm');
    o.opGsm.binnen.complete(true);
    await o.wacht(1);
    expect(o.speler.gedaan, ['nu Alane']);
    await o.opruimen();
  });

  testWidgets('"vervangen" speelt het alleen, zoals altijd', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    await o.tik(TikKeuze.vervang);
    o.pc.klinkbaar = true;
    await o.wacht(2);
    expect(o.speler.gedaan, ['enkel $_groei']);
    await o.opruimen();
  });
}
