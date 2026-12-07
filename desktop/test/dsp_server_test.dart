// Speaker & Room DSP op de pc zelf (Saber, 07-12-2026): de server krijgt `eq=` op een stroom en maakt er met ffmpeg een
// bewerkte FLAC van — echt gestart, echt opgevraagd, echt gemeten. Dit is de weg van de pc (via zijn eigen lusadres),
// van de Mac en de gsm (via hun stroomadres) en van een speaker.
import 'dart:io';

import 'package:debridmusic/dsp.dart';
import 'package:debridmusic/dsp_winkel.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:flutter_test/flutter_test.dart';

String? _ffmpeg() {
  for (final p in [r'C:\ffmpeg\bin\ffmpeg.exe', r'C:\Program Files\ffmpeg\bin\ffmpeg.exe', '/usr/bin/ffmpeg']) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

({double rms, double piek, String info}) _meet(String ffmpeg, String pad) {
  final r = Process.runSync(ffmpeg, ['-hide_banner', '-nostats', '-i', pad, '-af', 'atrim=start=0.5,astats', '-f', 'null', '-']);
  final uit = '${r.stderr}';
  double laatste(String sleutel) =>
      double.parse(uit.split('\n').where((l) => l.contains(sleutel)).last.trim().split(' ').last);
  final info = uit.split('\n').firstWhere((l) => l.contains('Audio:'), orElse: () => '');
  return (rms: laatste('RMS level dB'), piek: laatste('Peak level dB'), info: info);
}

void main() {
  final ffmpeg = _ffmpeg();
  late Directory root;
  late LanServer server;
  late String bron;
  final client = HttpClient();

  setUp(() async {
    root = Directory.systemTemp.createTempSync('dm_dsp_server_');
    bron = '${root.path}${Platform.pathSeparator}01 Wicked Game.flac';
    if (ffmpeg != null) {
      // Een volle sinus van 130 Hz (amplitude 1,0), 44,1 kHz / 16 bit, 1,5 s.
      final r = Process.runSync(ffmpeg, [
        '-hide_banner', '-y', '-f', 'lavfi', '-i', 'aevalsrc=sin(2*PI*130*t):s=44100:d=1.5',
        '-c:a', 'flac', '-sample_fmt', 's16', bron,
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    } else {
      File(bron).writeAsBytesSync(List<int>.generate(4096, (i) => i % 256));
    }
    final library = LibraryStore()..rootPath = root.path;
    library.tracks.add(Track(
        path: bron,
        title: 'Wicked Game',
        artist: 'Chris Isaak',
        album: 'Heart Shaped World',
        trackNo: 1,
        isFlac: true,
        sizeBytes: File(bron).lengthSync(),
        sampleRate: 44100,
        bitsPerSample: 16));
    library.rebuildAlbums();
    server = LanServer(
        library: library,
        token: 'test-token',
        state: LanStateStore(File('${root.path}${Platform.pathSeparator}state.json')),
        pairing: PairingStore(),
        port: 0,
        version: '1');
    expect(await server.start(), isNull);
  });

  tearDown(() async {
    await server.dispose();
    DspWinkel.lusAdres = null;
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException catch (_) {}
  });

  /// Het lusadres van de pc: op de poort waar de server echt luistert.
  String lus() {
    final a = DspWinkel.lusAdres!(bron)!;
    expect(a, startsWith('http://127.0.0.1:${server.boundPort}/stream/'));
    return a;
  }

  Future<String> haal(String url, String naam) async {
    final res = await (await client.getUrl(Uri.parse(url))).close();
    expect(res.statusCode, 200, reason: url);
    final doel = File('${root.path}${Platform.pathSeparator}$naam');
    await res.pipe(doel.openWrite());
    return doel.path;
  }

  test('de server hangt zijn lusadres in, alleen voor nummers uit de bibliotheek', () {
    expect(DspWinkel.lusAdres, isNotNull);
    expect(DspWinkel.lusAdres!(bron), allOf(startsWith('http://127.0.0.1:'), contains('/stream/'), contains('token=')));
    expect(DspWinkel.lusAdres!(r'D:\Elders\niet in de bibliotheek.flac'), isNull);
  });

  test('DE KERN: met eq= komt er een bewerkte FLAC uit — zoals de app rekent, 16 bit blijft 16 bit, en er clipt niets',
      () async {
    if (ffmpeg == null || !server.transcoder.available) {
      markTestSkipped('geen ffmpeg op dit toestel');
      return;
    }
    final profiel = standaardProfielen().firstWhere((p) => p.id == 'sonos_move');
    final uit = await haal(metEq(lus(), eqCode(profiel)), 'met_eq.flac');
    final voor = _meet(ffmpeg, bron), na = _meet(ffmpeg, uit);
    expect(na.rms - voor.rms, closeTo(curveDb(profiel, 130, fs: 44100) + werkelijkePreamp(profiel), 0.15));
    expect(na.piek, lessThanOrEqualTo(-0.9), reason: 'piek ${na.piek} dBFS');
    expect(na.info, contains('44100 Hz'));
    expect(na.info, contains('s16'), reason: na.info);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('zonder eq=, of met een kapotte code: het origineel, byte voor byte', () async {
    final origineel = File(bron).readAsBytesSync();
    for (final url in [lus(), '${lus()}&eq=kapot', '${lus()}&eq=1~0~0~80~P100_1_1,volume=10']) {
      final pad = await haal(url, 'kaal_${url.hashCode}.flac');
      expect(File(pad).readAsBytesSync(), origineel, reason: url);
    }
  });

  test('Pure (geen bewerking) is ook het origineel: geen onnodige omzetting', () async {
    final pure = standaardProfielen().firstWhere((p) => p.id == kPuurId);
    final pad = await haal(metEq(lus(), eqCode(pure)), 'puur.flac');
    expect(File(pad).readAsBytesSync(), File(bron).readAsBytesSync());
  });
}
