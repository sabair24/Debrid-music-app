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

  test('een echt "bestaat niet" blijft staan', () async {
    final mb = MusicBrainzService(), gevraagd = <String>[];
    expect(await net(404, '', gevraagd, () => mb.art('bbbb')), isEmpty);
    expect(await net(200, scan, gevraagd, () => opnieuwVragen(() => mb.art('bbbb'))), isEmpty);
    expect(gevraagd.length, 1);
  });
}
