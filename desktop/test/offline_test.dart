/// Music kept on the device.
///
/// Against a fake server over a real socket, because the parts worth testing are the ones that
/// only go wrong halfway: a download that is interrupted, a file that disappeared from under the
/// index, a cancel while bytes are still arriving. A copy that plays a truncated file is worse
/// than no copy at all — it sounds like the track is broken.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/offline.dart';
import 'package:debridmusic/paths.dart';

/// A stand-in for the PC's /stream route. Serves [bytes], and can be told to hang up halfway.
///
/// Doet ook `Range`, want de echte server doet dat (`lan/range.dart`) en het is precies waar
/// verdergaan-na-een-afbreking op steunt.
class FakeServer {
  FakeServer(this.bytes);
  List<int> bytes;
  HttpServer? _server;

  /// Close the connection after this many bytes instead of finishing.
  int? cutAfter;

  /// Stuur de koppen en dan nooit meer iets, en hang ook niet op. Een telefoon die van wifi naar
  /// 4G springt laat precies dit achter: een verbinding die openstaat en zwijgt.
  bool zwijgNaKoppen = false;

  /// How long to wait between chunks, so a test can cancel mid-flight.
  Duration chunkDelay = Duration.zero;

  int requests = 0;

  /// Wat er in de laatste `Range`-kop stond, of null. Zo kan een toets zien dat er echt verdergegaan
  /// is en niet stilletjes opnieuw begonnen.
  String? laatsteBereik;

  /// Wat er in de laatste `Authorization`-kop en het laatste adres stond.
  String? laatsteSleutelkop;
  String? laatsteAdres;

  Future<Uri> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = s;
    s.listen((req) async {
      requests++;
      final cut = cutAfter;
      laatsteBereik = req.headers.value(HttpHeaders.rangeHeader);
      laatsteSleutelkop = req.headers.value(HttpHeaders.authorizationHeader);
      laatsteAdres = req.uri.toString();

      var vanaf = 0;
      final m = RegExp(r'^bytes=(\d+)-$').firstMatch(laatsteBereik ?? '');
      if (m != null) vanaf = int.parse(m.group(1)!);

      if (vanaf >= bytes.length) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${bytes.length}');
        await req.response.close();
        return;
      }

      final kop = 'HTTP/1.1 ${vanaf > 0 ? '206 Partial Content' : '200 OK'}\r\n'
          'Content-Type: audio/flac\r\n'
          'Accept-Ranges: bytes\r\n'
          '${vanaf > 0 ? 'Content-Range: bytes $vanaf-${bytes.length - 1}/${bytes.length}\r\n' : ''}'
          // Promised in full even when the connection is about to drop — that is what a real server
          // does, and it is the only thing that makes a truncated download detectable.
          'Content-Length: ${bytes.length - vanaf}\r\n\r\n';

      if (cut != null) {
        // Wat een afgebroken download écht is: de bytes zijn aangekomen, en dán valt de verbinding
        // weg.
        //
        // **Waarom dit langs de sokkel gaat en niet langs HttpResponse.** `close()` op een antwoord
        // dat zijn beloofde lengte niet haalt breekt de verbinding HARD af -- een RST -- en dan
        // gooit de kernel aan de andere kant weg wat er nog ongelezen in de ontvangstbuffer staat.
        // De client kreeg zo NUL bytes en meteen een fout: dat is een mislukte verbinding, niet een
        // afgebroken download, en er viel dus ook niets te hervatten. Vier toetsen maten daardoor
        // iets anders dan ze dachten. Een nette FIN levert wél eerst de bytes af.
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket
          ..add(utf8.encode(kop))
          ..add(bytes.sublist(vanaf, (vanaf + cut).clamp(0, bytes.length)));
        await socket.flush();
        await socket.close();
        return;
      }

      req.response.statusCode = vanaf > 0 ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.contentType = ContentType('audio', 'flac');
      if (vanaf > 0) {
        req.response.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes $vanaf-${bytes.length - 1}/${bytes.length}');
      }
      req.response.contentLength = bytes.length - vanaf;

      if (zwijgNaKoppen) {
        await req.response.flush();
        return; // en verder niets: de verbinding blijft open en zwijgt
      }

      for (var i = vanaf; i < bytes.length; i += 64) {
        final end = (i + 64).clamp(0, bytes.length);
        req.response.add(bytes.sublist(i, end));
        if (chunkDelay > Duration.zero) await Future<void>.delayed(chunkDelay);
      }
      await req.response.close();
    });
    return Uri.parse('http://${s.address.address}:${s.port}/stream/x.flac');
  }

  Future<void> stop() async => _server?.close(force: true);
}

void main() {
  late Directory scratch;
  late OfflineStore store;
  late FakeServer server;
  late Uri url;

  // Big enough that it arrives in many chunks, which is what the throttling and the cancel path
  // are about.
  final payload = List<int>.generate(20000, (i) => i % 256);

  setUp(() async {
    scratch = Directory.systemTemp.createTempSync('dm_offline_');
    setAppDirForTest(scratch.path);
    store = OfflineStore();
    await store.load();
    server = FakeServer(payload);
    url = await server.start();
    store.adresVoor = (_) => url.toString();
  });

  tearDown(() async {
    await server.stop();
    store.dispose();
    // Windows keeps a handle for a moment after the last close, so a straight delete failed with
    // "the process cannot access the file" — but only when the suite ran under load, which is the
    // worst kind of red: one that never reproduces on its own. Retry briefly, then let it go; a
    // leftover temp folder is not worth failing a test that has already made its point.
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        scratch.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  /// Wachten tot iets waar is, niet tot de klok op is.
  ///
  /// **Waarom dit er staat.** Twee toetsen over de rij telden 300 rondjes van 10 ms en noemden dat
  /// drie seconden. Op deze machine kost één zo'n rondje eerder 15 ms en duurt één nagebootste
  /// download 1,25 s, dus liep de meting af terwijl het derde nummer nog binnenkwam: "verwacht 3,
  /// kreeg 2" — een rode toets over code die deed wat ze moest doen. Gemeten met een wegwerpmeting:
  /// t=1500ms tracks=1, t=2500ms tracks=2, t=3800ms tracks=3.
  ///
  /// Een ruime bovengrens is geen slordigheid: hij gaat alleen af als het écht hangt, en dan zegt
  /// [wat] wat er niet gebeurde in plaats van een naakte getalvergelijking.
  Future<void> wachtTot(bool Function() klaar, String wat,
      {Duration limiet = const Duration(seconds: 20)}) async {
    final tot = DateTime.now().add(limiet);
    while (!klaar()) {
      if (DateTime.now().isAfter(tot)) fail('binnen ${limiet.inSeconds}s niet gebeurd: $wat');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  const path = r'D:\Flac music 2024\Adele\30\01 Strangers By Nature.flac';

  Future<bool> download() => store.download(
        libraryPath: path,
        url: url.toString(),
        title: 'Strangers By Nature',
        artist: 'Adele',
        album: '30',
      );

  group('a copy on this device', () {
    test('de handtekening van de kopie zegt van welke versie ze is (kopie_versie.dart)', () async {
      expect(await download(), isTrue);
      expect(store.geluidVoor(path), isNull, reason: 'nog geen handtekening');
      await store.zetGeluid({path: '96000/24/353460/flac'});
      expect(store.geluidVoor(path), '96000/24/353460/flac');
      expect(store.geluidVoor('ander'), isNull);
    });

    test('de sleutel gaat in de kop, niet in het adres; de rest van het adres blijft', () async {
      // Het adres komt van de speler, die de sleutel voor mpv in het adres zet. Dit verzoek kan een kop
      // zetten (stap 5 van "verbinden zoals Roon ARC"): een adres met een sleutel erin belandt in logboeken.
      expect(
          await store.download(
              libraryPath: path, url: '$url?token=geheim&maxRate=48000', title: 't', artist: 'a', album: 'b'),
          isTrue);
      expect(server.laatsteSleutelkop, 'Bearer geheim');
      expect(server.laatsteAdres, isNot(contains('token=')));
      expect(server.laatsteAdres, contains('maxRate=48000'));
    });

    test('the bytes arrive whole and the player is pointed at them', () async {
      expect(await download(), isTrue);

      final local = store.localFor(path);
      expect(local, isNotNull);
      expect(File(local!).readAsBytesSync(), payload,
          reason: 'een halve kopie klinkt als een kapot nummer, niet als een fout');
      expect(store.bytes, payload.length);
      expect(store.has(path), isTrue);
    });

    test('the file keeps the extension, because that is how a player knows the format', () async {
      await download();
      // libmpv and AVFoundation both decide from the extension before reading a byte.
      expect(store.localFor(path), endsWith('.flac'));
    });

    test('it survives a restart', () async {
      await download();

      final second = OfflineStore();
      await second.load();
      expect(second.localFor(path), isNotNull);
      expect(second.bytes, payload.length);
      second.dispose();
    });

    test('the same track is not fetched twice', () async {
      await download();
      await download();
      expect(server.requests, 1);
    });
  });

  group('half a copy is no copy', () {
    test('a dropped connection is never offered as a copy', () async {
      server.cutAfter = 5000;
      await download();

      expect(store.has(path), isFalse);
      expect(store.localFor(path), isNull);
      // Wat er WEL blijft staan is het halve bestand, en dat is met opzet — zie de groep hieronder.
      // Wat er niet mag staan is een af bestand: dat zou spelen en dan stoppen, en dat klinkt als
      // een kapot nummer in plaats van als een mislukte download.
      final af = Directory('${scratch.path}/offline')
          .listSync()
          .where((f) => !f.path.contains('.part'))
          .toList();
      expect(af, isEmpty, reason: 'een half bestand mag nooit voor een heel bestand doorgaan');
    });

    test('a file that vanished stops being offered', () async {
      await download();
      final local = store.localFor(path)!;
      // Android reclaims an app's files under storage pressure without telling anybody.
      File(local).deleteSync();

      expect(store.localFor(path), isNull,
          reason: 'anders krijgt libmpv een pad naar niets en weigert het nummer zonder uitleg');
      expect(store.has(path), isFalse);
    });

    test('cancelling mid-download leaves nothing behind', () async {
      server.chunkDelay = const Duration(milliseconds: 2);
      final running = download();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      store.cancel(path);

      expect(await running, isFalse);
      expect(store.has(path), isFalse);
      expect(Directory('${scratch.path}/offline').listSync(), isEmpty);
    });
  });

  group('een hele plaat in de rij', () {
    // Waarom deze groep bestaat: het ophalen van een album zat als lus IN de knop op de
    // albumpagina, met een `mounted`-toets per nummer. Verliet je die pagina, dan stopte het
    // stilletjes. Gemeten op 17-08-2026 met Discovery: 3 van de 14 nummers, geen melding.
    // De rij hoort in de winkel, want die leeft langer dan een scherm.
    List<OfflineRequest> plaat(int n) => [
          for (var i = 1; i <= n; i++)
            OfflineRequest(
              libraryPath: 'D:\\m\\Daft Punk\\Discovery\\$i.flac',
              title: 'Nummer $i',
              artist: 'Daft Punk',
              album: 'Discovery',
            ),
        ];

    test('alle nummers komen binnen, ook al wacht niemand erop', () async {
      store.bewaarAlles(plaat(5));

      // Precies wat de knop deed: aanvragen en weglopen. Niemand awaitet hier iets.
      for (var i = 0; i < 200 && store.tracks.length < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(store.tracks.length, 5, reason: 'de rij hoort door te lopen zonder scherm');
      expect(server.requests, 5);
      expect(store.jobs, isEmpty);
    });

    test('wat al op het toestel staat wordt niet opnieuw gehaald', () async {
      await download();
      final voor = server.requests;

      store.bewaarAlles([
        OfflineRequest(
            libraryPath: path, title: 'x', artist: 'y', album: 'z'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(server.requests, voor);
    });

    test('een nummer dat nog wacht is zichtbaar als wachtend, niet als bezig', () async {
      server.chunkDelay = const Duration(milliseconds: 2);
      store.bewaarAlles(plaat(3));
      await wachtTot(() => store.jobs.any((j) => j.bezig), 'de eerste is begonnen');

      expect(store.jobs.length, 3);
      expect(store.jobs.where((j) => j.wacht).length, 2,
          reason: 'er loopt er één; de andere twee staan in de rij');
      expect(store.wachtend, 2);

      await wachtTot(() => store.tracks.length == 3, 'alle drie binnen');
    });

    test('uit de rij halen betekent dat hij ook niet alsnog begint', () async {
      server.chunkDelay = const Duration(milliseconds: 2);
      final wensen = plaat(3);
      store.bewaarAlles(wensen);
      await wachtTot(() => store.jobs.any((j) => j.bezig), 'de eerste is begonnen');

      store.cancel(wensen.last.libraryPath);

      await wachtTot(() => store.jobs.isEmpty, 'de rij is leeggelopen');
      expect(store.tracks.length, 2);
      expect(store.has(wensen.last.libraryPath), isFalse);
    });
  });

  group('als het misgaat', () {
    // Waarom deze groep bestaat: gemeld op 20-08-2026 met Thriller (MFSL One Step) — één bestand
    // van 32 bit/384 kHz, dus gigabytes. De knop bleef "Ophalen 0/1" melden en was uitgezet, dus
    // opnieuw proberen kon niet eens. Drie dingen misten: een wachtklok, een taak die blijft staan
    // met de reden erbij, en verdergaan waar het stopte.

    test('een mislukking blijft staan, met een reden die iemand kan lezen', () async {
      server.cutAfter = 5000;
      expect(await download(), isFalse);

      final job = store.jobs.singleWhere((j) => j.path == path);
      expect(job.error, isNotNull, reason: 'anders weet niemand ooit dat het misging');
      // Hoever hij kwam, niet hoe de uitzondering heette. De ruwe tekst is
      // "ClientException: Connection closed while receiving data, uri=http://..." en daar heeft
      // niemand op een telefoon iets aan.
      expect(job.error, contains('afgebroken bij'));
      expect(job.error, isNot(contains('Exception')));
      expect(store.foutVoor(path), isNotNull);
      // En hij is NIET bezig, want daar hangt de knop aan: een uitgezette knop na een mislukking
      // laat geen weg terug open.
      expect(store.isBusy(path), isFalse);
      expect(store.mislukt, 1);
    });

    test('opnieuw proberen gaat verder waar hij stopte', () async {
      server.cutAfter = 5000;
      await download();
      expect(server.requests, 1);

      final deel = Directory('${scratch.path}/offline')
          .listSync()
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('.part'));
      final al = deel.lengthSync();
      expect(al, greaterThan(0), reason: 'er stond al wat, en dat is het hele punt');

      server.cutAfter = null;
      expect(await download(), isTrue);

      expect(server.requests, 2);
      expect(server.laatsteBereik, 'bytes=$al-',
          reason: 'zonder Range begint een bestand van gigabytes elke keer weer van voren af aan');
      expect(File(store.localFor(path)!).readAsBytesSync(), payload,
          reason: 'twee helften aan elkaar moeten precies het bestand zijn');
      expect(store.jobs, isEmpty);
    });

    test('een half bestand van een ANDER bestand wordt niet aangeplakt', () async {
      server.cutAfter = 5000;
      await download();

      // De plaat op de pc is vervangen. Verdergaan zou nu twee helften van twee bestanden aan
      // elkaar plakken: dat speelt af als ruis en niets meldt dat er iets mis is.
      server
        ..cutAfter = null
        ..bytes = List<int>.generate(30000, (i) => (i + 7) % 256);

      expect(await download(), isFalse);
      expect(store.foutVoor(path), contains('veranderd'));

      // En de volgende poging begint dan wél schoon.
      expect(await download(), isTrue);
      expect(File(store.localFor(path)!).readAsBytesSync(), server.bytes);
    });

    test('een verbinding die stilvalt blijft niet eeuwig hangen', () async {
      // Dít was de klacht: "Ophalen 0/1" dat blijft staan. Geen fout, geen einde — een verbinding
      // die openstaat en zwijgt laat `await for` wachten tot het einde der tijden.
      server.zwijgNaKoppen = true;
      final geduldig = OfflineStore(stilte: const Duration(milliseconds: 300));

      final klaar = await geduldig
          .download(libraryPath: path, url: url.toString(), title: 't', artist: 'a', album: 'b')
          .timeout(const Duration(seconds: 10));

      expect(klaar, isFalse);
      expect(geduldig.foutVoor(path), 'de verbinding viel stil');
      expect(geduldig.isBusy(path), isFalse);
      geduldig.dispose();
    });

    test('een mislukking wegtikken haalt ook het halve bestand weg', () async {
      server.cutAfter = 5000;
      await download();
      expect(Directory('${scratch.path}/offline').listSync(), isNotEmpty);

      store.cancel(path);
      // cancel ruimt op de achtergrond op.
      for (var i = 0; i < 100 && Directory('${scratch.path}/offline').listSync().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(store.jobs, isEmpty);
      expect(Directory('${scratch.path}/offline').listSync(), isEmpty);
    });

    test('een hele plaat loopt door als er één nummer misgaat', () async {
      // De rij mag niet stoppen op de eerste die niet lukt: dan zijn de andere elf er ook niet.
      server.cutAfter = 5000;
      store.bewaarAlles([
        OfflineRequest(
            libraryPath: r'D:\m\A\B\1.flac', title: '1', artist: 'a',
            album: 'b'),
      ]);
      for (var i = 0; i < 200 && store.mislukt == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      server.cutAfter = null;
      store.bewaarAlles([
        OfflineRequest(
            libraryPath: r'D:\m\A\B\2.flac', title: '2', artist: 'a',
            album: 'b'),
      ]);
      for (var i = 0; i < 200 && store.tracks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(store.has(r'D:\m\A\B\2.flac'), isTrue);
      expect(store.mislukt, 1, reason: 'de mislukte staat er nog, zichtbaar en te herhalen');
    });
  });

  group('removing a copy is not deleting the track', () {
    test('remove takes the bytes and leaves the index consistent', () async {
      await download();
      final local = store.localFor(path)!;

      await store.remove(path);

      expect(File(local).existsSync(), isFalse);
      expect(store.has(path), isFalse);
      expect(store.bytes, 0);

      // And it can be fetched again — removing a copy says nothing about the PC's file.
      expect(await download(), isTrue);
      expect(store.localFor(path), isNotNull);
    });

    test('clear empties the folder', () async {
      await download();
      await store.clear();
      expect(store.tracks, isEmpty);
      expect(Directory('${scratch.path}/offline').listSync(), isEmpty);
    });
  });

  group('what the screen is told', () {
    test('progress moves, and not on every chunk', () async {
      server.chunkDelay = const Duration(milliseconds: 1);
      var notifications = 0;
      store.addListener(() => notifications++);

      await download();

      // 20000 bytes in 64-byte chunks is 313 of them. Reporting each would rebuild the downloads
      // screen 313 times for one track.
      expect(notifications, lessThan(70),
          reason: 'de voortgang mag alleen melden als de balk zichtbaar beweegt');
      expect(notifications, greaterThan(2), reason: 'maar hij moet wel bewegen');
    });

    test('a track being fetched is busy, and afterwards it is not', () async {
      server.chunkDelay = const Duration(milliseconds: 2);
      final running = download();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.isBusy(path), isTrue);

      await running;
      expect(store.isBusy(path), isFalse);
      expect(store.has(path), isTrue);
    });
  });

  group('de vooruitgehaalde nummers', () {
    // 22-09-2026: het volgende nummer alvast op de telefoon, voor de gaten in de verbinding in de
    // sportschool. Dezelfde machine in een eigen map — zie vooruithalen.dart.
    OfflineStore vooruitWinkel() {
      final v = OfflineStore(map: 'vooruit', indexNaam: 'vooruit.json');
      addTearDown(v.dispose);
      return v;
    }

    Future<bool> haal(OfflineStore v, String p) =>
        v.download(libraryPath: p, url: url.toString(), title: p, artist: '', album: '');

    test('DE KERN: een eigen map en een eigen index, los van je offline-lijst', () async {
      final vooruit = vooruitWinkel();
      expect(await haal(vooruit, path), isTrue);

      expect(vooruit.localFor(path),
          contains('${Platform.pathSeparator}vooruit${Platform.pathSeparator}'));
      expect(File(vooruit.localFor(path)!).readAsBytesSync(), payload);
      expect(store.has(path), isFalse,
          reason: 'een vooruitgehaald nummer is niet iets wat jij zelf bewaarde');
      expect(File('${scratch.path}${Platform.pathSeparator}vooruit.json').existsSync(), isTrue);
      expect(File('${scratch.path}${Platform.pathSeparator}offline.json').existsSync(), isFalse,
          reason: 'je offline-lijst hoort er niets van te merken');
    });

    test('DE VAL: alleen wat speelt en wat erna komt blijft staan', () async {
      final vooruit = vooruitWinkel();
      for (final p in ['a.flac', 'b.flac', 'c.flac']) {
        expect(await haal(vooruit, p), isTrue);
      }

      await vooruit.houdAlleen({'b.flac', 'c.flac'});
      expect(vooruit.has('a.flac'), isFalse);
      expect(vooruit.has('b.flac'), isTrue);
      expect(vooruit.has('c.flac'), isTrue);
      expect(Directory('${scratch.path}${Platform.pathSeparator}vooruit').listSync().length, 2,
          reason: 'wat weg is, hoort ook van je telefoon af — anders ligt er na een avond sporten '
              'een gigabyte aan nummers die niemand meer speelt');
    });

    test('DE GRENS: bij het opstarten gaat ook een half bestand weg dat de index niet kent', () async {
      final vooruit = vooruitWinkel();
      final wees = File('${scratch.path}${Platform.pathSeparator}vooruit'
          '${Platform.pathSeparator}0123456789abcdef.flac.part')
        ..createSync(recursive: true)
        ..writeAsStringSync('half');

      await vooruit.leegMap();
      expect(wees.existsSync(), isFalse,
          reason: 'een app die midden in het halen werd afgesloten liet dit achter');
      expect(vooruit.tracks, isEmpty);
    });
  });

  // Saber, 27-10-2026: "ik wil ook in cd kwaliteit kunnen opslaan offline gebruik op de gsm" — en ophalen alleen via wifi.
  // Saber, 02-11-2026: "Eerst op je gsm, dan spelen" — een nummer uit zoeken online op mobiele data.
  group('ophalen en wachten tot hij er is', () {
    test('haalt hem en zegt dat hij er is', () async {
      expect(await store.haalEnWacht(libraryPath: path, title: 't', artist: 'a', album: 'b'), isTrue);
      expect(store.has(path), isTrue);
    });

    test('was hij al onderweg, dan wacht hij op die download in plaats van meteen ja te zeggen', () async {
      server.chunkDelay = const Duration(milliseconds: 2);
      final eerste = download();
      await wachtTot(() => store.taakVoor(path) != null, 'de eerste download loopt');
      expect(store.has(path), isFalse);
      expect(await store.haalEnWacht(libraryPath: path, title: 't', artist: 'a', album: 'b'), isTrue);
      expect(store.has(path), isTrue, reason: 'pas ja als hij er echt is');
      await eerste;
    });

    test('mislukt het, dan nee', () async {
      store.adresVoor = (_) => 'http://127.0.0.1:1/geen.flac';
      expect(await store.haalEnWacht(libraryPath: path, title: 't', artist: 'a', album: 'b'), isFalse);
      expect(store.has(path), isFalse);
    });
  });

  // Saber, 02-11-2026: "Betere kopieën" — komt er een betere versie op de pc, dan vervangt die de kopie op de gsm.
  group('een betere kopie vervangt de kopie hier', () {
    OfflineRequest verzoek({String? geluid, bool vervang = false}) => OfflineRequest(
        libraryPath: path, title: 'Strangers By Nature', artist: 'Adele', album: '30', geluid: geluid, vervang: vervang);

    test('DE KERN: de oude speelt tot de nieuwe heel binnen is; de handtekening gaat mee; zonder vervang niets', () async {
      store.bewaarAlles([verzoek(geluid: '44100/16/200000/flac')]);
      await wachtTot(() => store.has(path), 'de eerste kopie staat er');
      expect(store.tracks.single.geluid, '44100/16/200000/flac');
      final n = server.requests;
      store.bewaarAlles([verzoek(geluid: '44100/16/200000/flac')]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.requests, n, reason: 'staat er al: niets opnieuw');
      final beter = List<int>.generate(30000, (i) => (i * 7) % 256);
      server.bytes = beter;
      server.chunkDelay = const Duration(milliseconds: 2);
      store.bewaarAlles([verzoek(geluid: '96000/24/200011/flac', vervang: true)]);
      await wachtTot(() => server.requests > n, 'de betere kopie wordt gehaald');
      expect(store.has(path), isTrue, reason: 'intussen speelt de oude');
      expect(File(store.localFor(path)!).readAsBytesSync(), payload);
      server.chunkDelay = Duration.zero;
      await wachtTot(() => store.tracks.single.geluid == '96000/24/200011/flac', 'de betere kopie staat er');
      expect(File(store.localFor(path)!).readAsBytesSync(), beter);
    });

    test('een kopie van vóór de handtekening krijgt die van nu, zonder op te halen — en houdt hem na opnieuw laden',
        () async {
      store.bewaarAlles([verzoek()]);
      await wachtTot(() => store.has(path), 'de kopie staat er');
      expect(store.tracks.single.geluid, isNull);
      final n = server.requests;
      await store.zetGeluid({path: '44100/16/200000/flac'});
      expect(server.requests, n);
      final weer = OfflineStore();
      await weer.load();
      expect(weer.tracks.single.geluid, '44100/16/200000/flac');
      weer.dispose();
    });
  });

  group('offline in cd-kwaliteit, alleen via wifi', () {
    OfflineRequest verzoek(String pad) =>
        OfflineRequest(libraryPath: pad, title: 'Strangers By Nature', artist: 'Adele', album: '30');

    test('DE KERN: op mobiele data wacht de rij; weer op wifi gaat hij verder', () async {
      var wifi = false;
      store.magOphalen = () => wifi;
      store.bewaarAlles([verzoek(path)]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.requests, 0, reason: 'niets over je databundel');
      expect(store.wachtOpWifi, isTrue);
      expect(store.isBusy(path), isTrue, reason: 'hij staat in de rij');
      wifi = true;
      store.verder();
      await wachtTot(() => store.has(path), 'het nummer staat er');
      expect(store.wachtOpWifi, isFalse);
      expect(File(store.localFor(path)!).readAsBytesSync(), payload);
    });

    test('midden in een nummer naar mobiel: stoppen, het halve bestand bewaren, later verder met Range', () async {
      var wifi = true;
      store.magOphalen = () => wifi;
      server.chunkDelay = const Duration(milliseconds: 2);
      store.bewaarAlles([verzoek(path)]);
      await wachtTot(() => (store.taakVoor(path)?.gedaan ?? 0) > 2000, 'een stuk binnen');
      wifi = false;
      await wachtTot(() => store.wachtOpWifi, 'de rij wacht');
      expect(store.has(path), isFalse);
      server.chunkDelay = Duration.zero;
      wifi = true;
      store.verder();
      await wachtTot(() => store.has(path), 'het nummer staat er');
      expect(server.laatsteBereik, startsWith('bytes='), reason: 'verder waar hij stopte, niet opnieuw');
      expect(File(store.localFor(path)!).readAsBytesSync(), payload);
    });

    test('een omgezette kopie heet .flac en onthoudt in welke kwaliteit ze kwam', () async {
      const wv = 'http://pc.invalid/stream/abc.wv';
      store.adresVoor = (_) => '$url?maxRate=44100&maxBits=16';
      store.bewaarAlles([verzoek(wv)]);
      await wachtTot(() => store.has(wv), 'de kopie staat er');
      expect(store.localFor(wv), endsWith('.flac'));
      expect(store.grensVoor(wv), (rate: 44100, bits: 16));
    });
  });

  // Sinds 02-11-2026 ook over mobiele data (Saber: "Ja, alles over mobiele data"); de wachtrij kan het nog.
  test('aangesloten: offline bewaren in cd-kwaliteit, ook over mobiele data, thuis het origineel', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');
    final main = bron('lib/main.dart');
    expect(main, contains("        if (settings.offlineKwaliteit != 'cd') return url;"));
    expect(main, contains('            stand: Stroomstand.cd,'));
    expect(main, contains('  offline.magOphalen = () => true;'));
    expect(main, contains('      if (local != null && !thuisBeter(path)) return local;'));
    expect(main, contains('      kopieVoor(path) != null ? offline.grensVoor(library.ankerVoor(path)) : vooruit.grensVoor(path);'));
    expect(bron('lib/settings.dart'), contains("        offlineKwaliteit = (m['offline_kwaliteit'] ?? 'cd') as String;"));
  });
}
