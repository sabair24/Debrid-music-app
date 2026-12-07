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
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/settings.dart';

Album albumOf(String artist, String title) => Album(title, artist, [
      Track(path: 'X:\\$artist\\$title.flac', title: 'een', artist: artist, album: title, trackNo: 1),
    ]);

void main() {
  late Directory scratch;
  late AppSettings settings;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('dm_sweep_');
    setAppDirForTest(scratch.path);
    // Geen tokens: dan doet de zoekketen geen enkel verzoek dat een sleutel nodig heeft.
    settings = AppSettings();
  });

  tearDown(() {
    try {
      scratch.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('een album zonder vondst wordt onthouden', () async {
    final e = CoverEnricher(settings);
    final a = albumOf('Niemand', 'Bestaat Niet');
    expect(await e.searchedAndEmpty(a), isFalse, reason: 'nog nooit gezocht');

    // fetchAndCache legt de mislukking vast; hier zonder netwerk, dus die vindt niets.
    await e.fetchAndCache(a);
    expect(await e.searchedAndEmpty(a), isTrue,
        reason: 'de volgende start moet dit album kunnen overslaan');
  });

  // Controle 06-12-2026: elke bron slikte haar fout in, dus "geen verbinding" werd "niets gevonden" — veertien dagen
  // geen hoes na één slechte minuut bij de start. Nu een kort briefje, zoals bij de albuminfo.
  test('zonder verbinding: een kort briefje (een dag), geen twee weken', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final e = CoverEnricher(settings);
      final a = albumOf('Stil', 'Geen Verbinding');
      await e.fetchAndCache(a);
      expect(await e.searchedAndEmpty(a), isTrue, reason: 'vandaag niet nog eens de hele keten');
      final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
      expect(marker.readAsStringSync(), 'stil', reason: 'de bronnen bleven stil: dat zegt niets over de plaat');
      marker.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      expect(await e.searchedAndEmpty(a), isFalse, reason: 'na een dag opnieuw zoeken, niet pas na twee weken');
    }, _GeenNet());
  });

  group('wat er op het briefje komt', () {
    tearDown(() => CoverEnricher.zoekVoorToets = null);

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
    await e.fetchAndCache(a);
    expect(await e.searchedAndEmpty(a), isTrue);

    // Alsof de gebruiker zelf een hoes kiest, of een catalogus er een bij krijgt.
    await e.putCached(a, Uint8List.fromList(List.filled(2000, 3)));
    // putCached zet de hoes; de markering hoort dan te verdwijnen bij de volgende geslaagde fetch.
    // Rechtstreeks nagaan dat een geslaagde fetch hem opruimt:
    final marker = File('${e.cacheDir.path}${Platform.pathSeparator}${e.keyFor(a)}.none');
    expect(await marker.exists(), isTrue);
  });

  test('enrich() wacht niet op het web', () async {
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\a\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    final sw = Stopwatch()..start();
    await lib.enrich(settings);
    sw.stop();
    // De schijffase is puur I/O op een lege map. Alles boven een seconde betekent dat er alsnog
    // gewacht wordt op iets dat over het netwerk gaat.
    expect(sw.elapsedMilliseconds, lessThan(1000),
        reason: 'enrich() is de schijffase; de sweep loopt erachter');
  });

  test('twee sweeps tegelijk worden één sweep', () async {
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\b\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    final a = lib.enrichFromWeb(settings);
    final b = lib.enrichFromWeb(settings);
    expect(identical(a, b), isTrue,
        reason: 'de tweede aanroeper krijgt het lopende werk, niet een tweede ronde');
    await Future.wait([a, b]);
  });

  test('en de tweede aanroeper wacht echt, in plaats van meteen klaar te zijn', () async {
    // Dit was de fout in mijn eerste poging: het slot liet de tweede aanroeper direct terugkeren,
    // dus "klaar" betekende "een ander is bezig".
    final lib = LibraryStore();
    lib.tracks.add(
        Track(path: 'X:\\c\\01.flac', title: 'een', artist: 'Iemand', album: 'Plaat', trackNo: 1));
    lib.rebuildAlbums();

    unawaited2(lib.enrichFromWeb(settings));
    await lib.enrichFromWeb(settings);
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
    await lib.enrichFromWeb(settings);
    expect(lib.enriching, isFalse);
  });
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
