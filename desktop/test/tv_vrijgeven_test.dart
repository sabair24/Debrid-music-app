import 'dart:io';

import 'package:debridmusic/player.dart' show RepeatMode, bewaardeWachtrijPaden;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/verder_luisteren.dart';
import 'package:flutter_test/flutter_test.dart';

/// Een Shield die alleen als dienst draait (Saber, 18-12-2026): de bibliotheek blijft op schijf, en wat er ligt gaat
/// weg zodra niemand meer kijkt. Zie `ClientSession.sluimert`, `LibraryStore.begrensHoezen` en Ontvanger.kt.
class _Bron implements VerderBron {
  _Bron(this.kent);
  bool kent;
  final gespeeld = <String>[];

  @override
  String get mijnId => 'shield';
  @override
  bool get ikSpeel => false;
  @override
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal() async => null;
  @override
  Track? nummer(String id) => kent ? Track(path: 'http://pc/stream/$id.flac', title: id, artist: 'A', album: 'B') : null;
  @override
  void pauzeer() {}
  @override
  Future<void> speel(List<Track> rij, int index, Duration positie,
      {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest}) async {
    gespeeld.add(rij[index].title);
  }
}

void main() {
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('wachtrij'));
  tearDown(() => map.deleteSync(recursive: true));

  group('de bewaarde wachtrij lezen zonder bibliotheek', () {
    test('geeft de paden van de rij en van het nummer dat klaarstond', () async {
      File('${map.path}/resume_queue.json').writeAsStringSync('{"order":["a","b"],"shuffle":true}');
      File('${map.path}/resume_pos.json').writeAsStringSync('{"index":1,"path":"c","positionMs":12}');
      expect(await bewaardeWachtrijPaden(map.path), {'a', 'b', 'c'});
    });
    test('zonder bestanden, of met een kapot bestand: leeg, geen fout', () async {
      expect(await bewaardeWachtrijPaden(map.path), isEmpty);
      File('${map.path}/resume_queue.json').writeAsStringSync('{"order":["a"');
      expect(await bewaardeWachtrijPaden(map.path), isEmpty);
    });
  });

  test('"Speel op de Shield" terwijl de bibliotheek nog op schijf staat: eerst laden, dan spelen', () async {
    final bron = _Bron(false);
    final v = VerderLuisteren(bron, klok: () => 1000)
      ..vooraf = () async {
        bron.kent = true;
      };
    addTearDown(v.dispose);
    await v.opStand(null, verzoek: {
      'naar': 'shield', 'at': 900,
      'deviceId': 'gsm', 'deviceName': 'Gsm', 'trackId': 't1', 'queue': ['t1'], 'index': 0,
      'positionMs': 0, 'playing': true, 'updatedAt': 900,
    });
    expect(bron.gespeeld, ['t1']);
  });

  group('bedrading', () {
    final hoofd = File('lib/main.dart').readAsStringSync();
    test('alleen een tv krijgt een grens en een sluimerstand', () {
      final i = hoofd.indexOf('session.bibliotheekOverbodig =');
      expect(i, greaterThan(0));
      expect(hoofd.lastIndexOf('if (isTv', i), greaterThan(i - 3000));
      expect(hoofd, contains('child: isTv ? const PasMetScherm(child: DebridApp()) : const DebridApp(),'));
    });
    test('een opdracht van een andere zone wacht op de bibliotheek', () {
      expect(hoofd, contains('opOpdracht: (op) => unawaited(voerZoneOpdrachtUit(op)),'));
    });
    test('de dienst geeft geheugendruk door, en ruimt pas op nadat Dart losliet', () {
      final kt = File('android/app/src/main/kotlin/com/debridmusic/app/Ontvanger.kt').readAsStringSync();
      expect(kt, contains('override fun onTrimMemory(level: Int)'));
      expect(kt, contains('sendMemoryPressureWarning()'));
      expect(kt, contains('"ruimOp" ->'));
      expect(File('lib/wekker.dart').readAsStringSync(), contains("'ruimOp'"));
    });
  });
}
