// Het opstarten mag niet op het netwerk wachten, en een vergeefse zoektocht moet onthouden worden.
//
// enrich() was één functie: eerst de schijf, dan een volledige seriële websweep — en enrich() wordt
// awaited tijdens het opstarten. Het herstellen van de wachtrij waar je in stond en het hervatten van
// afgebroken downloads zaten dus achter die sweep. Niemand wacht op een hoes die nog niet in beeld
// is; op zijn muziek wel.
//
// En mislukte zoekacties werden nergens vastgelegd. Sommige platen hebben nergens een hoes, dus die
// werden bij ELKE start opnieuw langs Deezer, Discogs en het archief gestuurd. Gemeten op deze
// bibliotheek: 23 van de 136 vonden niets.
//
// GEEN ENKELE TOETS HIER GAAT HET INTERNET OP (22-12-2026). Ze belden Deezer, TheAudioDB en MusicBrainz echt, en een
// trage dienst liet drie keer een bouw omvallen op een time-out van 30 s (3.9.803, en twee keer rond 3.9.835)
// terwijl de code goed was. Nu gaat elke verbinding uit dit bestand naar [_KentNiets] op deze machine.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/voorrang.dart';

Album albumOf(String artist, String title) => Album(title, artist, [
      Track(path: 'X:\\$artist\\$title.flac', title: 'een', artist: artist, album: title, trackNo: 1),
    ]);

void main() {
  late Directory scratch;
  late AppSettings settings;
  late _KentNiets net;

  setUpAll(() async => HttpOverrides.global = net = await _KentNiets.start());
  tearDownAll(() async {
    HttpOverrides.global = null;
    await net.stop();
  });

  setUp(() {
    net.gevraagd.clear();
    // De afstand tussen twee vragen aan MusicBrainz geldt tegen de echte dienst, niet tussen twee toetsen.
    MusicBrainzService.resetLanes();
    scratch = Directory.systemTemp.createTempSync('dm_sweep_');
    setAppDirForTest(scratch.path);
    // Geen tokens: dan doet de zoekketen geen enkel verzoek dat een sleutel nodig heeft.
    settings = AppSettings();
  });

  tearDown(() {
    CoverEnricher.zoekVoorToets = null;
    try {
      scratch.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('een album zonder vondst wordt onthouden', () async {
    final e = CoverEnricher(settings);
    final a = albumOf('Niemand', 'Bestaat Niet');
    expect(await e.searchedAndEmpty(a), isFalse, reason: 'nog nooit gezocht');

    // De hele echte keten, tegen een net dat overal antwoordt en de plaat nergens kent. Met voorrang, anders staat deze
    // vraag 3 s in de rij van TheAudioDB achter die van een andere toets.
    await metVoorrang(() => e.fetchAndCache(a));
    expect(net.gevraagd, ['api.deezer.com', 'www.theaudiodb.com', 'musicbrainz.org'],
        reason: 'elke bron zonder sleutel is gevraagd, en geen andere');
    expect(await e.searchedAndEmpty(a), isTrue,
        reason: 'de volgende start moet dit album kunnen overslaan');
    final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
    expect(marker.readAsStringSync(), '', reason: 'elke bron antwoordde: dit zegt iets over de plaat, dus twee weken');
  });

  // Controle 06-12-2026: elke bron slikte haar fout in, dus "geen verbinding" werd "niets gevonden" — veertien dagen
  // geen hoes na één slechte minuut bij de start. Nu een kort briefje, zoals bij de albuminfo.
  test('zonder verbinding: een kort briefje (een dag), geen twee weken', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final e = CoverEnricher(settings);
      final a = albumOf('Stil', 'Geen Verbinding');
      await metVoorrang(() => e.fetchAndCache(a)); // niet in de rij van TheAudioDB, zie hierboven
      expect(await e.searchedAndEmpty(a), isTrue, reason: 'vandaag niet nog eens de hele keten');
      final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
      expect(marker.readAsStringSync(), 'stil', reason: 'de bronnen bleven stil: dat zegt niets over de plaat');
      marker.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      expect(await e.searchedAndEmpty(a), isFalse, reason: 'na een dag opnieuw zoeken, niet pas na twee weken');
    }, _GeenNet());
  });

  group('wat er op het briefje komt', () {
    test('niets gevonden en geen bron die faalde: een gewoon briefje', () async {
      CoverEnricher.zoekVoorToets = (_, __) async => null;
      final e = CoverEnricher(settings);
      final a = albumOf('Gewoon', 'Niets');
      await e.fetchAndCache(a);
      final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
      expect(marker.readAsStringSync(), '', reason: 'dit zegt wel iets over de plaat: twee weken');
    });

    test('TheAudioDB die stil bleef tijdens het zoeken: een kort briefje', () async {
      final e = CoverEnricher(settings);
      CoverEnricher.zoekVoorToets = (artiest, album) async {
        await e.onthoudGeenAlbumInfo(artiest, album, stil: true);
        return null;
      };
      final a = albumOf('AudioDB', 'Stil');
      await e.fetchAndCache(a);
      final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
      expect(marker.readAsStringSync(), 'stil');
    });

    test('en TheAudioDB die de plaat niet kent, telt niet als stil', () async {
      final e = CoverEnricher(settings);
      CoverEnricher.zoekVoorToets = (artiest, album) async {
        await e.onthoudGeenAlbumInfo(artiest, album);
        return null;
      };
      final a = albumOf('AudioDB', 'Kent Niet');
      await e.fetchAndCache(a);
      final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
      expect(marker.readAsStringSync(), '');
    });
  });

  test('een gewoon briefje (niets gevonden, geen fout) blijft twee weken staan', () async {
    final e = CoverEnricher(settings);
    final a = albumOf('Echt', 'Nergens');
    final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none')
      ..createSync(recursive: true)
      ..writeAsStringSync('');
    marker.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    expect(await e.searchedAndEmpty(a), isTrue, reason: 'na twee dagen nog niet opnieuw de hele keten');
    marker.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 15)));
    expect(await e.searchedAndEmpty(a), isFalse);
  });

  test('een latere vondst haalt het album van de lijst af', () async {
    final e = CoverEnricher(settings);
    final a = albumOf('Later', 'Gevonden');
    CoverEnricher.zoekVoorToets = (_, __) async => null;
    await e.fetchAndCache(a);
    expect(await e.searchedAndEmpty(a), isTrue);

    // Alsof de gebruiker zelf een hoes kiest, of een catalogus er een bij krijgt.
    await e.putCached(a, Uint8List.fromList(List.filled(2000, 3)));
    // putCached zet de hoes; de markering hoort dan te verdwijnen bij de volgende geslaagde fetch.
    final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
    expect(await marker.exists(), isTrue);

    // Rechtstreeks nagaan dat een geslaagde fetch hem opruimt:
    final hoes = Uint8List.fromList(List.filled(2000, 7));
    CoverEnricher.zoekVoorToets = (_, __) async => hoes;
    expect(await e.fetchAndCache(a), hoes);
    expect(await marker.exists(), isFalse, reason: 'wat gevonden is, staat niet meer op de lijst');
    expect(await e.searchedAndEmpty(a), isFalse);
    expect(await e.cached(a), hoes);
  });

  test('enrich() wacht niet op het web', () async {
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\a\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    // Een stopwatch stond hier: onder een seconde was goed. Met een net dat meteen antwoordt zegt die niets meer. Deze
    // zoektocht is pas klaar als de toets dat zegt, dus wie erop wacht, komt niet terug.
    final zoek = _Zoektocht();
    await lib.enrich(settings).timeout(const Duration(seconds: 5),
        onTimeout: () => fail('enrich() is de schijffase; hij mag niet op de sweep wachten'));
    await zoek.begonnen;
    expect(lib.enriching, isTrue, reason: 'de sweep loopt erachter');
    zoek.rondAf();
    await lib.enrichFromWeb(settings);
  });

  test('twee sweeps tegelijk worden één sweep', () async {
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\b\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    final zoek = _Zoektocht();
    final a = lib.enrichFromWeb(settings);
    final b = lib.enrichFromWeb(settings);
    expect(identical(a, b), isTrue,
        reason: 'de tweede aanroeper krijgt het lopende werk, niet een tweede ronde');
    zoek.rondAf();
    await Future.wait([a, b]);
    expect(zoek.aantal, 1, reason: 'dus is de plaat ook maar één keer opgezocht');
  });

  test('en de tweede aanroeper wacht echt, in plaats van meteen klaar te zijn', () async {
    // Dit was de fout in mijn eerste poging: het slot liet de tweede aanroeper direct terugkeren,
    // dus "klaar" betekende "een ander is bezig".
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\c\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    final zoek = _Zoektocht();
    unawaited2(lib.enrichFromWeb(settings));
    await zoek.begonnen;
    var tweedeKlaar = false;
    final tweede = lib.enrichFromWeb(settings).then((_) => tweedeKlaar = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(tweedeKlaar, isFalse, reason: 'de eerste zoekt nog');
    zoek.rondAf();
    await tweede;
    expect(lib.enriching, isFalse, reason: 'na het wachten is de sweep ook echt afgelopen');
  });

  test('een cachebestand dat niet te lezen is, is "niet in de cache" — geen fout die de hoezenronde afbreekt', () async {
    // 25-10-2026: een fout hier brak de ronde af, en dan bleef "Covers ophalen…" staan tot de volgende start.
    final e = CoverEnricher(settings);
    final a = albumOf('Iemand', 'Op slot');
    await e.putCached(a, Uint8List.fromList(List.filled(2000, 5)));
    final f = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.jpg');
    expect(f.existsSync(), isTrue);
    if (Platform.isWindows) {
      // Geen chmod: een slot van een ander handvat maakt het lezen daar onmogelijk (ERROR_LOCK_VIOLATION).
      final slot = f.openSync(mode: FileMode.append)..lockSync(FileLock.exclusive);
      addTearDown(() {
        slot.unlockSync();
        slot.closeSync();
      });
      expect(() => f.readAsBytesSync(), throwsA(isA<FileSystemException>()), reason: 'het slot werkt');
    } else {
      Process.runSync('chmod', ['000', f.path]);
      addTearDown(() => Process.runSync('chmod', ['644', f.path]));
      // Als beheerder leest hij toch: dan valt er hier niets te bewijzen.
      try {
        f.readAsBytesSync();
        markTestSkipped('leesbaar ondanks chmod 000 (beheerder)');
        return;
      } catch (_) {}
    }
    expect(await e.cached(a), isNull);
  });

  test('na de sweep staat de statusregel uit', () async {
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\d\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();
    final zoek = _Zoektocht();
    final sweep = lib.enrichFromWeb(settings);
    await zoek.begonnen;
    expect(lib.enriching, isTrue, reason: 'tijdens het zoeken staat hij aan');
    zoek.rondAf();
    await sweep;
    expect(lib.enriching, isFalse);
  });
}

/// Een zoektocht op het net die loopt tot de toets hem afrondt, en dan niets gevonden heeft.
class _Zoektocht {
  _Zoektocht() {
    CoverEnricher.zoekVoorToets = (_, __) async {
      aantal++;
      if (!_begonnen.isCompleted) _begonnen.complete();
      await _mag.future;
      return null;
    };
  }

  final _begonnen = Completer<void>();
  final _mag = Completer<void>();
  int aantal = 0;

  Future<void> get begonnen => _begonnen.future.timeout(const Duration(seconds: 5));

  void rondAf() => _mag.complete();
}

/// Elke bron is bereikbaar en antwoordt netjes, maar kent de plaat niet. Dat is iets anders dan [_GeenNet]: hier hoort
/// een gewoon briefje bij, daar een kort.
///
/// Elke verbinding komt uit bij een servertje op deze machine, ook een `https`: de eigen connectionFactory geeft een
/// gewone verbinding terug, en dan komt er geen TLS aan te pas. Wat Deezer en TheAudioDB hier zeggen, zeiden ze op
/// 22-12-2026 echt over een verzonnen plaat.
class _KentNiets extends HttpOverrides {
  _KentNiets._(this._server) {
    _server.listen(_antwoord);
  }

  static Future<_KentNiets> start() async => _KentNiets._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  static const _niets = {
    'api.deezer.com': {'data': <Object>[], 'total': 0},
    'www.theaudiodb.com': {'album': null},
    'musicbrainz.org': {'count': 0, 'offset': 0, 'releases': <Object>[]},
  };

  final HttpServer _server;

  /// Welke bronnen gevraagd zijn, op volgorde.
  final gevraagd = <String>[];

  void _antwoord(HttpRequest vraag) {
    final bron = vraag.headers.host ?? '';
    gevraagd.add(bron);
    final antwoord = _niets[bron];
    vraag.response
      ..statusCode = antwoord == null ? HttpStatus.badGateway : HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(antwoord));
    vraag.response.close().ignore();
  }

  Future<void> stop() => _server.close(force: true);

  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (uri, proxyHost, proxyPort) => Socket.startConnect(_server.address, _server.port);
}

/// Geen enkele verbinding lukt: elke bron faalt meteen, zoals bij een start zonder internet.
class _GeenNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..connectionFactory = (uri, proxyHost, proxyPort) async => throw const SocketException('geen verbinding (toets)');
}

/// Een future laten lopen zonder erop te wachten, zonder een import alleen daarvoor.
void unawaited2(Future<void> f) {
  f.catchError((_) {});
}
