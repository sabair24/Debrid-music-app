/// Op mobiele data één keer over je bundel: het nummer klinkt terwijl het binnenkomt, en blijft op je gsm staan.
///
/// Saber, 17-12-2026: "Meteen spelen en bewaren". Hier met een echte groeistroom als pc (die het bestand zelf nog
/// binnenkrijgt), een echte groeistroom op het toestel, en een lijn die afbreekt. Een nummer dat half binnenkwam en
/// toch als heel geldt, is erger dan geen nummer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/flac_frames.dart';
import 'package:debridmusic/groeistroom.dart';
import 'package:debridmusic/lan/stroom_hierheen.dart';
import 'package:debridmusic/offline.dart';
import 'package:debridmusic/paths.dart';
import 'package:flutter_test/flutter_test.dart';

/// Een FLAC van [seconden]: STREAMINFO (met [opname] als MD5), een blok van [kopBytes] (tags en hoes), en [audio]
/// bytes.
Uint8List flac(
    {int opname = 1, int kopBytes = 1000, int audio = 3 << 20, int seconden = 60, int bits = 16, int hz = 44100}) {
  final si = ByteData(34)
    ..setUint16(0, 4096)
    ..setUint16(2, 4096)
    ..setUint64(10, (hz << 44) | (1 << 41) | ((bits - 1) << 36) | (seconden * hz))
    ..setUint8(33, opname);
  return (BytesBuilder()
        ..add('fLaC'.codeUnits)
        ..add([0x00, 0, 0, 34])
        ..add(si.buffer.asUint8List())
        ..add([0x84, kopBytes >> 16, (kopBytes >> 8) & 0xFF, kopBytes & 0xFF])
        ..add(Uint8List(kopBytes)..fillRange(0, kopBytes, kopBytes & 0x7F))
        ..add(Uint8List.fromList([for (var i = 0; i < audio; i++) (i * 31 + opname) & 0xFF])))
      .takeBytes();
}

/// De lijn naar de pc, met Range zoals de echte (`lan/range.dart`).
class Lijn {
  Lijn(this.bytes);
  final Uint8List bytes;
  HttpServer? _server;

  /// Na zoveel bytes valt de verbinding weg, netjes: wat er aankwam, is aangekomen.
  int? knip;

  /// Zo lang tussen twee stukken van 64 KB.
  Duration traag = Duration.zero;
  final bereiken = <String?>[];
  int verstuurd = 0;

  Future<String> begin() async {
    final s = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((req) async {
      final bereik = req.headers.value(HttpHeaders.rangeHeader);
      bereiken.add(bereik);
      final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(bereik ?? '');
      final van = m == null ? 0 : int.parse(m.group(1)!);
      final tot = m == null || m.group(2)!.isEmpty ? bytes.length : (int.parse(m.group(2)!) + 1).clamp(0, bytes.length);
      final socket = await req.response.detachSocket(writeHeaders: false);
      try {
        socket.add(utf8.encode('HTTP/1.1 ${m == null ? '200 OK' : '206 Partial Content'}\r\n'
            '${m == null ? '' : 'Content-Range: bytes $van-${tot - 1}/${bytes.length}\r\n'}'
            'Connection: close\r\nContent-Length: ${tot - van}\r\n\r\n'));
        final eind = knip == null ? tot : (van + knip!).clamp(van, tot);
        for (var i = van; i < eind; i += 65536) {
          final stuk = bytes.sublist(i, (i + 65536).clamp(i, eind));
          socket.add(stuk);
          await socket.flush();
          verstuurd += stuk.length;
          if (traag > Duration.zero) await Future<void>.delayed(traag);
        }
        await socket.close();
      } catch (_) {/* de overkant hing op */}
      socket.destroy();
    });
    return 'http://127.0.0.1:${s.port}/stream/x.flac';
  }

  Future<void> stop() async => _server?.close(force: true);
}

Future<void> totDat(bool Function() klopt, [String wat = '']) async {
  final eind = DateTime.now().add(const Duration(seconds: 10));
  while (!klopt()) {
    if (DateTime.now().isAfter(eind)) fail('wachtte te lang $wat');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory map;
  late Groeistroom opPc, hier;
  late Groei pc, g;
  setUp(() async {
    map = Directory.systemTemp.createTempSync('dm_hierheen_');
    setAppDirForTest(map.path);
    opPc = Groeistroom(
        wachtOpPoging: const Duration(milliseconds: 300),
        stilGrens: const Duration(seconds: 3),
        peil: const Duration(milliseconds: 10));
    hier = Groeistroom(peil: const Duration(milliseconds: 10));
    pc = await opPc.nieuw('pc');
    g = await hier.nieuw('gsm');
  });
  tearDown(() async {
    await opPc.stop();
    await hier.stop();
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  StroomHierheen haal(
          {String? Function()? adres, Future<bool> Function()? volgende, bool Function(FlacStroominfo)? mag}) =>
      StroomHierheen(
          groei: g,
          map: appSubdir(kStroomMap),
          adres: adres ?? () => pc.adres,
          volgende: volgende ?? () => pc.speelbaarVanaf(Duration.zero),
          mag: mag,
          pauze: const Duration(milliseconds: 20));

  File opPcBestand(String naam) => File('${map.path}${Platform.pathSeparator}$naam');
  List<FileSystemEntity> kladjes() => appSubdir(kStroomMap).listSync();

  test('DE KERN: het klinkt al terwijl de pc het nog binnenkrijgt, en daarna is het hele bestand hier', () async {
    final heel = flac();
    final f = opPcBestand('a.flac')..writeAsBytesSync(heel.sublist(0, 1 << 20));
    pc
      ..poging(pad: f.path, totaal: heel.length)
      ..goedgekeurd(const Duration(seconds: 60), kopBytes: 1046);
    final s = haal();
    var klinkt = false;
    unawaited(g.speelbaar.then((kan) => klinkt = kan));
    // De rest druppelt binnen, en stopt vóór het einde.
    for (var van = 1 << 20; !klinkt && van < 2 << 20; van += 32 << 10) {
      f.writeAsBytesSync(heel.sublist(van, van + (32 << 10)), mode: FileMode.append);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(klinkt, isTrue, reason: 'het mag klinken met een derde binnen');
    expect(g.voortgang, lessThan(1));

    // mpv leest mee terwijl de rest nog komt.
    final c = HttpClient();
    final lijf = BytesBuilder();
    final lezen = c.getUrl(Uri.parse(g.adres)).then((q) => q.close()).then((r) => r.forEach(lijf.add));
    f.writeAsBytesSync(heel.sublist(f.lengthSync()), mode: FileMode.append);
    final klaar = await s.bestand;
    expect(klaar!.readAsBytesSync(), heel);
    await lezen;
    expect(lijf.takeBytes(), heel, reason: 'en wat je hoort is hetzelfde bestand, van begin tot eind');
    c.close(force: true);

    g.bewaardAls('pc/a.flac');
    expect(klaar.existsSync(), isTrue, reason: 'mpv kan nog terugspringen');
    g.sluit();
    expect(kladjes(), isEmpty, reason: 'en daarna ligt er niets meer dubbel');
  });

  test('DE KERN: haakt de uploader op de pc af, dan het bestand van de volgende — nooit twee aan elkaar', () async {
    final eerste = flac(opname: 1), tweede = flac(opname: 2, kopBytes: 5000);
    pc
      ..poging(pad: (opPcBestand('1.flac')..writeAsBytesSync(eerste.sublist(0, 700000))).path, totaal: eerste.length)
      ..goedgekeurd(const Duration(seconds: 60));
    final s = haal();
    await totDat(() => (g.voortgang ?? 0) > .2, 'op het eerste stuk');
    pc.afgebroken();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    pc
      ..poging(pad: (opPcBestand('2.flac')..writeAsBytesSync(tweede)).path, totaal: tweede.length)
      ..goedgekeurd(const Duration(seconds: 60));
    expect((await s.bestand)!.readAsBytesSync(), tweede);
    expect(kladjes(), hasLength(1), reason: 'het halve bestand is weg');
  });

  test('komt er geen uploader meer, dan is er niets, en weet de speler het', () async {
    final eerste = flac();
    pc
      ..poging(pad: (opPcBestand('1.flac')..writeAsBytesSync(eerste.sublist(0, 700000))).path, totaal: eerste.length)
      ..goedgekeurd(const Duration(seconds: 60));
    final s = haal();
    await totDat(() => (g.voortgang ?? 0) > .2);
    pc.opgegeven();
    expect(await s.bestand, isNull);
    expect(await g.speelbaar, isFalse);
  });

  test('DE KERN: valt de verbinding weg, dan gaat het verder waar het was en gaat er niets twee keer over', () async {
    final heel = flac();
    final lijn = Lijn(heel)..knip = 800000;
    final adres = await lijn.begin();
    var weg = false;
    final s = haal(adres: () => weg ? null : adres, volgende: () async => fail('het bestand is er nog'));
    await totDat(() => (g.voortgang ?? 0) > .2);
    weg = true;
    lijn.knip = null;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    weg = false;
    expect((await s.bestand)!.readAsBytesSync(), heel);
    expect(lijn.bereiken.first, isNull);
    expect(lijn.bereiken.last, isNot(anyOf(isNull, 'bytes=0-')));
    expect(lijn.verstuurd, heel.length, reason: 'precies één keer over je bundel');
    await lijn.stop();
  });

  test('blijft de verbinding weg, dan geeft het op', () async {
    final s = haal(adres: () => null);
    expect(await s.bestand, isNull);
  });

  test('te groot voor je bundel (24 bit bij "cd-kwaliteit"): meteen stoppen, niet na 100 MB', () async {
    final heel = flac(bits: 24, hz: 96000);
    final lijn = Lijn(heel)..traag = const Duration(milliseconds: 5);
    final adres = await lijn.begin();
    final s = haal(adres: () => adres, mag: (k) => k.bits <= 16 && k.frequentie <= 48000);
    expect(await s.bestand, isNull);
    expect(await g.speelbaar, isFalse);
    expect(lijn.verstuurd, lessThan(heel.length ~/ 2));
    await lijn.stop();
  });

  test('Stop: er komt niets meer binnen', () async {
    final heel = flac();
    final lijn = Lijn(heel)..traag = const Duration(milliseconds: 20);
    final adres = await lijn.begin();
    final s = haal(adres: () => adres);
    await totDat(() => (g.voortgang ?? 0) > 0);
    s.stop();
    expect(await s.bestand, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(lijn.verstuurd, lessThan(heel.length ~/ 2));
    await lijn.stop();
  });

  test('Stop terwijl de verbinding zwijgt: meteen klaar, niet pas na een minuut', () async {
    final lijn = Lijn(flac())..traag = const Duration(seconds: 30);
    final adres = await lijn.begin();
    final s = haal(adres: () => adres);
    await totDat(() => (g.voortgang ?? 0) > 0);
    final klok = Stopwatch()..start();
    s.stop();
    expect(await s.bestand, isNull);
    expect(klok.elapsedMilliseconds, lessThan(2000));
    await lijn.stop();
  });

  test('bij het opstarten: wat er nog ligt van een app die midden in een nummer stopte, is weg', () {
    File('${appSubdir(kStroomMap).path}${Platform.pathSeparator}oud_1.flac').writeAsBytesSync([1, 2, 3]);
    StroomHierheen.ruimOp(appSubdir(kStroomMap));
    expect(kladjes(), isEmpty);
  });

  group('de kopie op je gsm', () {
    late OfflineStore gsm;
    late File bron;
    const verzoek = OfflineRequest(
        libraryPath: 'http://pc.invalid/stream/abc.flac',
        title: 'Alane',
        artist: 'Wes',
        album: 'W',
        geluid: '44100/16/60000/flac');
    setUp(() {
      gsm = OfflineStore(stilte: const Duration(seconds: 2));
      bron = opPcBestand('bron.flac');
    });

    test('DE KERN: de tags en de hoes van de pc, zonder het nummer nog eens over te halen', () async {
      final opSchijf = flac(kopBytes: 400000);
      bron.writeAsBytesSync(flac(kopBytes: 1000));
      final lijn = Lijn(opSchijf);
      final adres = await lijn.begin();
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron), adresKop: () => adres), isTrue);
      final kopie = gsm.tracks.single;
      expect(File(kopie.file).readAsBytesSync(), opSchijf, reason: 'precies het bestand dat op de pc staat');
      expect(kopie.geluid, verzoek.geluid);
      expect(kopie.bytes, opSchijf.length);
      expect(lijn.verstuurd, lessThan(420000), reason: 'alleen de kop, niet de 3 MB erachter');
      expect(gsm.localFor(verzoek.libraryPath), kopie.file);
      // En na een herstart is hij er nog.
      final later = OfflineStore();
      await later.load();
      expect(later.has(verzoek.libraryPath), isTrue);
      await lijn.stop();
    });

    test('DE KERN: kwam er op de pc intussen een andere opname, dan geen kop van die andere op dit geluid', () async {
      final eigen = flac(opname: 1);
      bron.writeAsBytesSync(eigen);
      final lijn = Lijn(flac(opname: 2));
      final adres = await lijn.begin();
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron), adresKop: () => adres), isTrue);
      expect(File(gsm.tracks.single.file).readAsBytesSync(), eigen);
      expect(gsm.tracks.single.geluid, '${verzoek.geluid}$kEigenKop', reason: 'thuis op wifi komt die van de pc');
      await lijn.stop();
    });

    test('even geen pc: dan met de kop van de uploader, en thuis de echte', () async {
      bron.writeAsBytesSync(flac());
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron), adresKop: () => null), isTrue);
      expect(gsm.tracks.single.geluid, endsWith(kEigenKop));
    });

    test('van de pc zelf (omgezet naar cd-kwaliteit): zoals het kwam, met wat het is', () async {
      bron.writeAsBytesSync(flac());
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron), grens: (rate: 44100, bits: 16)), isTrue);
      expect(gsm.tracks.single.grens, (rate: 44100, bits: 16));
      expect(gsm.tracks.single.geluid, verzoek.geluid);
    });

    test('DE KERN: zolang het binnenkomt, haalt niemand het nog eens', () async {
      final lijn = Lijn(flac());
      final adres = await lijn.begin();
      gsm.adresVoor = (_) => adres;
      bron.writeAsBytesSync(flac());
      final klaar = Completer<File?>();
      final neem = gsm.neemOver(verzoek, bestand: klaar.future);
      expect(gsm.isBusy(verzoek.libraryPath), isTrue);
      gsm.bewaarAlles([verzoek]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(lijn.bereiken, isEmpty);
      klaar.complete(bron);
      expect(await neem, isTrue);
      expect(gsm.isBusy(verzoek.libraryPath), isFalse);
      await lijn.stop();
    });

    test('stond het al in de rij, dan neemt dit het over', () async {
      final lijn = Lijn(flac())..traag = const Duration(milliseconds: 5);
      final adres = await lijn.begin();
      gsm.adresVoor = (_) => adres;
      const ander = OfflineRequest(libraryPath: 'http://pc.invalid/stream/x.flac', title: 'x', artist: 'x', album: 'x');
      gsm.bewaarAlles([ander, verzoek]);
      bron.writeAsBytesSync(flac());
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron)), isTrue);
      await totDat(() => gsm.has(ander.libraryPath));
      expect(lijn.bereiken, hasLength(1));
      await lijn.stop();
    });

    test('wordt het al gehaald, of kwam het niet: dan nee, en het gewone ophalen kan het nog', () async {
      final lijn = Lijn(flac())..traag = const Duration(milliseconds: 5);
      final adres = await lijn.begin();
      gsm.adresVoor = (_) => adres;
      expect(await gsm.neemOver(verzoek, bestand: Future.value(null)), isFalse);
      expect(gsm.isBusy(verzoek.libraryPath), isFalse);
      final haalt = gsm.haalEnWacht(libraryPath: verzoek.libraryPath, title: 'a', artist: 'b', album: 'c');
      bron.writeAsBytesSync(flac());
      expect(await gsm.neemOver(verzoek, bestand: Future.value(bron)), isFalse);
      expect(await haalt, isTrue);
      await lijn.stop();
    });
  });

  test('flacKopEinde: zegt wat er nog nodig is, en waar het geluid begint', () {
    final b = flac(kopBytes: 70000, audio: 10);
    final half = flacKopEinde(b.sublist(0, 100))!;
    expect(half.heel, isFalse);
    expect(half.einde, greaterThan(70000));
    expect(flacKopEinde(b), (einde: b.length - 10, heel: true));
    expect(flacKopEinde(Uint8List.fromList('RIFF....'.codeUnits)), isNull);
  });
}
