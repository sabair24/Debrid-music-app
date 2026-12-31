// "Probeer opnieuw" moet ook echt opnieuw vragen (31-12-2026): een storing van MusicBrainz of het archief met scans blijft een
// uur onthouden, zodat een hele veeg niet telkens op dezelfde muur loopt. Wie zelf op de knop drukt, wil daar voorbij.
import 'dart:io';

import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory map;
  final wacht = MusicBrainzService.busyWacht;
  setUp(() {
    map = Directory.systemTemp.createTempSync('opnieuw_vragen');
    setAppDirForTest(map.path);
    MusicBrainzService.busyWacht = (_) async {};
  });
  tearDown(() {
    MusicBrainzService.busyWacht = wacht;
    map.deleteSync(recursive: true);
  });

  Future<T> net<T>(int status, String lijf, List<String> gevraagd, Future<T> Function() werk) =>
      http.runWithClient(
          werk,
          () => MockClient((r) async {
                gevraagd.add(r.url.path);
                return http.Response(lijf, status, headers: {'content-type': 'application/json'});
              }));

  const scan = '{"images":[{"id":1,"types":["Front"],"front":true,"back":false,"image":"https://x/1.jpg","thumbnails":{}}]}';

  test('een storing blijft onthouden, maar niet voor wie het opnieuw vraagt', () async {
    final mb = MusicBrainzService(), gevraagd = <String>[];
    expect(await net(400, '', gevraagd, () => mb.art('aaaa')), isEmpty);
    expect(gevraagd.length, 1);
    expect(await net(200, scan, gevraagd, () => mb.art('aaaa')), isEmpty);
    expect(gevraagd.length, 1, reason: 'onthouden');
    expect(await net(200, scan, gevraagd, () => opnieuwVragen(() => mb.art('aaaa'))), hasLength(1));
  });

  group('een bewaard antwoord van lang geleden', () {
    const meer = '{"images":[{"id":1,"types":["Front"],"front":true,"back":false,"image":"https://x/1.jpg","thumbnails":{}},'
        '{"id":2,"types":["Booklet"],"front":false,"back":false,"image":"https://x/2.jpg","thumbnails":{}}]}';
    const maand = Duration(days: 30);
    final mb = MusicBrainzService();
    Future<void> oud(List<String> gevraagd) async {
      expect(await net(200, scan, gevraagd, () => mb.art('cccc')), hasLength(1));
      for (final f in map.listSync(recursive: true).whereType<File>()) {
        f.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 90)));
      }
    }

    test('gewoon: het blijft, en het zegt dat het oud is', () async {
      final gevraagd = <String>[], v = Versheid(maand);
      await oud(gevraagd);
      expect(await net(200, meer, gevraagd, () => v.run(() => mb.art('cccc'))), hasLength(1));
      expect((v.oud, gevraagd.length), (true, 1));
    });

    test('vers gevraagd: het nieuwe, en dat blijft', () async {
      final gevraagd = <String>[];
      await oud(gevraagd);
      expect(await net(200, meer, gevraagd, () => Versheid(maand, vers: true).run(() => mb.art('cccc'))), hasLength(2));
      final v = Versheid(maand, vers: true);
      expect(await net(200, scan, gevraagd, () => v.run(() => mb.art('cccc'))), hasLength(2));
      expect((v.oud, gevraagd.length), (false, 2));
    });

    test('vers gevraagd en geen antwoord: het oude blijft bruikbaar, ook daarna', () async {
      final gevraagd = <String>[];
      await oud(gevraagd);
      expect(await net(400, '', gevraagd, () => Versheid(maand, vers: true).run(() => mb.art('cccc'))), hasLength(1));
      expect(await net(400, '', gevraagd, () => mb.art('cccc')), hasLength(1));
      expect(gevraagd.length, 2);
    });
  });

  test('een echt "bestaat niet" blijft staan', () async {
    final mb = MusicBrainzService(), gevraagd = <String>[];
    expect(await net(404, '', gevraagd, () => mb.art('bbbb')), isEmpty);
    expect(await net(200, scan, gevraagd, () => opnieuwVragen(() => mb.art('bbbb'))), isEmpty);
    expect(gevraagd.length, 1);
  });
}
