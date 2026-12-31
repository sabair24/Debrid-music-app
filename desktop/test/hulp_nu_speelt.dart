/// Het ECHTE speelscherm ([NowPlayingScreen]) en de echte spelerbalk in een toets, op de maat van een toestel.
///
/// **Waarom.** Tot 16-12-2026 keken de toetsen van Nu speelt naar losse stukken (de kop, de naamrij, een nagebouwde
/// rij knoppen). Dat alle stukken samen met de radio aan 300 punten te hoog waren voor een gsm, kon daar niet uit
/// blijken: Saber zag het op de S26 ("3. Ja": de knoppen onderaan vallen weg).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/afspeellijsten.dart';
import 'package:debridmusic/artwork.dart';
import 'package:debridmusic/cachesleutel.dart';
import 'package:debridmusic/dsp_winkel.dart';
import 'package:debridmusic/favorieten.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/oordelen.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/radiosfeer.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/speakers.dart';
import 'package:debridmusic/tv.dart';
import 'package:debridmusic/ui/kleuren.dart';
import 'package:debridmusic/ui/paginawas.dart';
import 'package:debridmusic/ui/typografie.dart';
import 'package:debridmusic/verder_luisteren.dart';
import 'package:debridmusic/zone_lijst.dart';
import 'package:debridmusic/zone_speler.dart';
import 'package:debridmusic/main.dart';
import 'package:flutter/services.dart' show FontLoader, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';

class NepSpeler extends ChangeNotifier implements PlayerStore {
  @override
  Track? current;
  @override
  Uint8List? currentCover;
  @override
  int? get wasKleur => null;
  @override
  List<HoesVlek> get hoesVlekken => const [];
  @override
  Duration position = const Duration(seconds: 9);
  @override
  Duration get duration => current?.duration ?? Duration.zero;
  @override
  bool playing = true;

  /// Gaat de muziek zachter omdat je spreekt (inspraak.dart)?
  final demping = <bool>[];
  @override
  void zetDemping(bool aan) => demping.add(aan);
  @override
  bool get shuffle => false;
  @override
  RepeatMode get repeat => RepeatMode.off;
  @override
  String radioStatus = '';
  @override
  bool radioMode = false;
  @override
  bool get radioDroog => false;
  @override
  bool get wilVerder => false;
  @override
  bool get hasNext => true;
  @override
  bool get hasPrev => true;
  @override
  String? speelFout;
  @override
  bool get speeltHerhaling => false;
  @override
  int get currentIndex => 0;
  @override
  List<Track> get queueTracks => [if (current != null) current!];
  @override
  Track? get volgendNummer => null;
  @override
  double get volume => 100;
  @override
  Herkomst? get herkomst => null;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _NepClient implements RemoteClient {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// De speaker van dit toestel. [volumeVan]: casten naar een speaker die zelf een volume heeft.
class NepDoel extends ChangeNotifier implements SpeakerTarget {
  NepDoel({this.volumeVan});

  final int? volumeVan;
  final _c = _NepClient();

  @override
  RemoteClient? get client => _c;
  @override
  bool get isCasting => volumeVan != null;
  @override
  bool get heeftToestellen => true;
  @override
  bool get hasVolume => volumeVan != null;
  @override
  int get volume => volumeVan ?? 0;
  @override
  bool get isPlaying => true;
  @override
  Duration? get position => const Duration(seconds: 9);
  @override
  Duration? get duration => const Duration(seconds: 275);
  @override
  String? get probleem => null;
  @override
  CastDevice? get device =>
      volumeVan == null ? null : const CastDevice(id: 'sonos:1', name: 'Keuken', kind: 'sonos');
  @override
  Future<void> kijkRond({Duration geldig = const Duration(minutes: 10)}) async {}
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// Waar de radio van dit toestel speelt: hier, en niet op een speaker.
class _NepRadiospeler extends ChangeNotifier implements Radiospeler {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// De radio van dit toestel. [haalde]: haalde de radio het nummer dat nu speelt (dan staat er ook "Houden of weg?")?
class NepRadio extends ChangeNotifier implements RadioBesturing {
  NepRadio({this.aan = false, this.haalde = true});

  final bool aan, haalde;

  @override
  bool get loopt => aan;
  @override
  bool doorDezeRadio(String pad) => aan && haalde;
  @override
  final Radiospeler speler = _NepRadiospeler();
  @override
  String get sfeerZaad => 'live';
  @override
  bool get aantalOp => false;
  @override
  String get familie => '';
  @override
  String? doelVoor(String pad, {String? id}) => null;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _NepDm extends ChangeNotifier implements DownloadManager {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// Voor een pagina die ook opzoekt (de albumpagina): niemand weet iets, en er gaat niets naar het internet.
class _NepMb implements MusicBrainzService {
  @override
  dynamic noSuchMethod(Invocation i) => throw const SocketException('toets: geen internet');
}

class _NepSlsk extends SoulseekService {
  _NepSlsk() : super(AppSettings());
  @override
  bool get available => false;
}

class _NepBib extends LibraryStore {
  Album? plaat;
  @override
  Album? albumForPath(String path) => plaat;
}

class _NepFav extends ChangeNotifier implements Favorieten {
  @override
  bool isFavorietTrack(Track t) => false;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _NepVerderBron implements VerderBron {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _NepVerder extends ChangeNotifier implements VerderLuisteren {
  @override
  final VerderBron bron = _NepVerderBron();
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// Een scherm: de maat in punten, en hoeveel de systeembalken er boven en onder af halen.
class Scherm {
  const Scherm(this.naam, this.maat, {this.boven = 0, this.onder = 0, this.tv = false});

  final String naam;
  final Size maat;
  final double boven, onder;
  final bool tv;

  static const gsm = Scherm('gsm', Size(384, 832), boven: 34, onder: 22);
  static const gsmSmal = Scherm('smalle gsm', Size(360, 740), boven: 24, onder: 16);
  static const gsmLiggend = Scherm('gsm liggend', Size(832, 384));
  static const ipadStaand = Scherm('iPad staand', Size(834, 1194), boven: 24, onder: 20);
  static const ipadLiggend = Scherm('iPad liggend', Size(1194, 834), boven: 24, onder: 20);
  static const pc = Scherm('pc', Size(1920, 1040));
  static const mac = Scherm('Mac', Size(1440, 860));
  static const shield = Scherm('Shield', Size(960, 540), tv: true);

  /// Waar het scherm voor vingers ophoudt: boven de systeembalk onderaan.
  double get onderrand => maat.height - onder;
}

/// De echte letters: met het blokjeslettertype van een toets is elke regel te breed en zegt geen enkele hoogte iets.
Future<void> laadLetters() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    inter.addFont(Future.value(ByteData.sublistView(File('fonts/Inter-$w.ttf').readAsBytesSync())));
  }
  await inter.load();
}

/// De map van de app leeg, met per artiest het antwoord "onbekend" of zijn [logos] al op schijf: zo vraagt het scherm
/// niets aan het internet.
void zetArtiesten(Iterable<String> namen, {Map<String, Uint8List> logos = const {}}) {
  final map = Directory('$appDir/artistart')..createSync(recursive: true);
  for (final naam in namen) {
    final h = fnv1a(naam.toLowerCase());
    final logo = logos[naam];
    if (logo == null) {
      File('${map.path}/$h.none').writeAsStringSync('');
    } else {
      File('${map.path}/$h.json').writeAsStringSync(
          '{"v":3,"logo":"https://voorbeeld.test/$h.png","backdrop":null,"thumb":null,"cutout":null,"clearart":null}');
      File('${map.path}/${h}_logo.img').writeAsBytesSync(logo);
      final onbekend = File('${map.path}/$h.none');
      if (onbekend.existsSync()) onbekend.deleteSync();
    }
  }
}

Track nummer(
        {String titel = 'They Stood Up for Love',
        String artiest = 'Live',
        String album = 'The Distance to Here'}) =>
    Track(
        path: 'x/toets.flac',
        title: titel,
        artist: artiest,
        album: album,
        trackNo: 1,
        duration: const Duration(seconds: 275),
        isFlac: true,
        sizeBytes: 1,
        sampleRate: 44100,
        bitsPerSample: 16);

/// Zet [kind] op [s] met alles wat het speelscherm en de spelerbalk nodig hebben, en laat de overgangen uitlopen.
///
/// [opZone]: die zone is gekozen ("Speelt op …"), en alles gaat dus over wat daar speelt.
///
/// [hier]: wat dit toestel zelf nog heeft staan, als dat iets anders is dan [track] (de pc onthoudt zijn eigen nummer
/// terwijl de KEF speelt).
///
/// [rondes]: elke ronde is één stap van de echte schijf of de beelddecoder. Een logo heeft er een stuk of tien nodig.
Future<void> toonOp(
  WidgetTester t,
  Scherm s, {
  required Widget kind,
  Track? track,
  String? plaatArtiest,
  NepSpeler? speler,
  NepDoel? doel,
  NepRadio? radio,
  ZoneStaat? opZone,
  Track? hier,
  int rondes = 8,
}) async {
  for (final k in ['method', 'accelerometer', 'user_accel', 'gyroscope', 'magnetometer', 'barometer']) {
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel('dev.fluttercommunity.plus/sensors/$k'), (_) async => null);
  }
  setTvModeForTest(s.tv);
  addTearDown(() => setTvModeForTest(false));
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = s.maat * 2;
  t.view.padding = FakeViewPadding(top: s.boven * 2, bottom: s.onder * 2);
  t.view.viewPadding = FakeViewPadding(top: s.boven * 2, bottom: s.onder * 2);
  addTearDown(t.view.reset);
  final spelend = track ?? nummer();
  final r = radio ?? NepRadio();
  final sp = (speler ?? NepSpeler())
    ..current = hier ?? spelend
    ..radioMode = r.aan;
  final bib = _NepBib()..plaat = Album(spelend.album, plaatArtiest ?? spelend.artist, [spelend]);
  DspWinkel.huidige = DspWinkel(bestand: File('$appDir/dsp.json'));
  final zones = ZoneLijst(hier: 'dev:ik')
    ..zet({
      'nu': DateTime.now().millisecondsSinceEpoch,
      'zones': [
        {'id': 'dev:ik', 'naam': s.naam, 'soort': s.tv ? 'tv' : 'pc', 'online': true},
        if (opZone != null) opZone.toJson(),
      ],
    });
  final gekozen = GekozenZone(
    lijst: zones,
    bewaar: (_) {},
    maak: (id) => ZoneSpeler(
        lijst: zones,
        zoneId: id,
        nummer: (_) => spelend,
        idVan: (t) => t.title,
        hoesVan: (_) => null,
        stuur: (_) async => null),
  );
  if (opZone != null) gekozen.kies(opZone.id);
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AppSettings>(create: (_) => AppSettings()),
      ChangeNotifierProvider<LibraryStore>.value(value: bib),
      ChangeNotifierProvider<PlayerStore>.value(value: sp),
      ChangeNotifierProvider<SpeakerTarget>.value(value: doel ?? NepDoel()),
      ChangeNotifierProvider<RadioBesturing>.value(value: r),
      ChangeNotifierProvider<RadioSfeer>(create: (_) => RadioSfeer()),
      ChangeNotifierProvider<Favorieten>(create: (_) => _NepFav()),
      ChangeNotifierProvider<Oordelen>(create: (_) => Oordelen()),
      ChangeNotifierProvider<ZoneLijst>.value(value: zones),
      ChangeNotifierProvider<GekozenZone>(create: (_) => gekozen),
      ChangeNotifierProvider<ZonePaneel>(create: (_) => ZonePaneel()),
      ChangeNotifierProvider<PaginaWas>(create: (_) => PaginaWas()),
      Provider<MusicBrainzService>(create: (_) => _NepMb()),
      Provider<SoulseekService>(create: (_) => _NepSlsk()),
      ChangeNotifierProvider<WachtrijPaneel>(create: (_) => WachtrijPaneel()),
      ChangeNotifierProvider<DownloadManager>(create: (_) => _NepDm()),
      ChangeNotifierProvider<VerderLuisteren>(create: (_) => _NepVerder()),
      ChangeNotifierProvider<Afspeellijsten>(create: (_) => Afspeellijsten()),
    ],
    child: MaterialApp(
      // De Shield zet de tekst op 1,35.
      builder: (context, w) => s.tv
          ? MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.35)), child: w!)
          : w!,
      theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kAchtergrond,
          textTheme: kTekstThema,
          fontFamily: 'Inter'),
      home: kind,
    ),
  ));
  for (var i = 0; i < rondes; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 120));
  }
}

/// Het speelscherm weg en de lopende klokken uit, zodat de volgende toets schoon begint.
Future<void> ruimSchermOp(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  // De hoes zoekt naar scans, en wacht tussen twee vragen. Een toets heeft geen internet, dus dat loopt vanzelf af.
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(seconds: 10));
  }
}
