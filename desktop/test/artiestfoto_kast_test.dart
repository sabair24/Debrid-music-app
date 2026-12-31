import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/beeldmaat.dart' show imageSize;
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

/// De pc bewaart elke gekozen artiestfoto in volle grootte en deelt hem uit in de maat van het scherm (Saber, 19-12-2026:
/// "download full resolutie via de app").
Uint8List _foto(int b, int h) {
  final im = img.Image(width: b, height: h);
  for (final p in im) {
    p.setRgb((p.x * 255) ~/ b, (p.y * 255) ~/ h, (p.x + p.y) % 256);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

void main() {
  late Directory map;
  setUp(() => map = Directory.systemTemp.createTempSync('dm_fotokast_'));
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {/* Windows houdt soms nog iets vast */}
  });

  const adres = 'https://voorbeeld.be/pat.jpg';

  group('de kast', () {
    test('haalt een foto één keer van het web, ook als er twee tegelijk om vragen', () async {
      var keren = 0;
      final foto = _foto(600, 400);
      final kast = FotoKast(() => map.path, haalWeb: (a) async {
        keren++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return foto;
      });
      final twee = await Future.wait([kast.haal(adres), kast.haal(adres)]);
      expect(twee[0], foto);
      expect(twee[1], foto);
      expect(keren, 1);
      expect(await FotoKast(() => map.path, haalWeb: (_) async => fail('staat al op schijf')).haal(adres), foto,
          reason: 'de site mag verdwijnen');
    });

    test('een pagina in plaats van een foto wordt niet bewaard, en er staat waarom', () async {
      final kast = FotoKast(() => map.path, haalWeb: (_) async => null);
      final html = Uint8List.fromList('<!doctype html>${'x' * 4000}'.codeUnits);
      expect(await kast.bewaar(fotoHash(adres), html), contains('geen foto'));
      expect(await kast.lees(fotoHash(adres)), isNull);
      expect(map.listSync(), isEmpty);
    });

    test('een miniatuur en een veel te zwaar bestand ook niet', () {
      expect(waaromGeenFoto(_foto(40, 40)), contains('miniatuur'));
      expect(waaromGeenFoto(Uint8List(kFotoHoogstensBytes + 1)), contains('te zwaar'));
    });

    test('op maat: kleiner voor een klein scherm, het origineel als dat niet groter is', () async {
      final kast = FotoKast(() => map.path, haalWeb: (_) async => null);
      final groot = _foto(2000, 1500), hash = fotoHash(adres);
      expect(await kast.bewaar(hash, groot), isNull);
      final klein = (await kast.opMaat(hash, 400))!;
      expect(imageSize(klein), (w: 512, h: 384));
      expect(klein.length, lessThan(groot.length));
      expect(await kast.opMaat(hash, 2400), groot);
      expect(await kast.lees(hash), groot, reason: 'het origineel blijft altijd staan');
    });

    test('een kleine die er al ligt, komt zonder het origineel te lezen', () async {
      final kast = FotoKast(() => map.path, haalWeb: (_) async => fail('niet van het web'));
      final hash = fotoHash(adres);
      await kast.bewaar(hash, _foto(2000, 1500));
      final klein = await kast.opMaat(hash, 400);
      // Een origineel dat niet te lezen is: wie hem toch leest, valt hier door de mand.
      File('${map.path}${Platform.pathSeparator}$hash.jpg').writeAsBytesSync([1, 2, 3]);
      expect(await kast.opMaat(hash, 400), klein);
      expect(await ArtiestFotoHaler(kast: () => kast).haal(adres, lang: 400), klein);
    });

    test('een sleutel is een hash, geen pad', () async {
      final kast = FotoKast(() => map.path, haalWeb: (_) async => null);
      expect(await kast.bewaar('../../settings', _foto(200, 200)), isNotNull);
      expect(await kast.lees('../x'), isNull);
    });
  });

  group('van het web halen', () {
    test('volgt een doorverwijzing, en nooit naar binnen', () async {
      final foto = _foto(300, 300);
      final client = MockClient((r) async => switch (r.url.toString()) {
            'https://a.be/1' => http.Response('', 302, headers: {'location': '/2'}),
            'https://a.be/2' => http.Response.bytes(foto, 200),
            'https://a.be/modem' => http.Response('', 302, headers: {'location': 'http://192.168.0.1/foto.jpg'}),
            _ => http.Response.bytes(foto, 200),
          });
      expect(await haalFotoVanWeb('https://a.be/1', client: client), foto);
      expect(await haalFotoVanWeb('https://a.be/modem', client: client), isNull);
      for (final binnen in ['http://127.0.0.1/x', 'http://10.0.0.4/x', 'http://100.97.1.1/x', 'http://modem.home/x',
        'file:///c:/x.jpg', 'http://[::1]/x', 'https://pc.invalid/artiestfoto/x.jpg']) {
        expect(await haalFotoVanWeb(binnen, client: client), isNull, reason: binnen);
      }
    });

    test('een naam die naar het eigen netwerk wijst, is het eigen netwerk', () async {
      final foto = _foto(300, 300);
      var gevraagd = 0;
      final client = MockClient((r) async {
        gevraagd++;
        return http.Response.bytes(foto, 200);
      });
      Future<Uint8List?> haal(String adres, List<String> waar) => haalFotoVanWeb(adres,
          client: client, zoekOp: (_) async => [for (final w in waar) InternetAddress(w)]);
      for (final (adres, waar) in [
        ('http://192-168-0-1.nip.io/x.jpg', ['192.168.0.1']),
        ('http://127.1/x.jpg', ['127.0.0.1']),
        ('http://fritz.box/x.jpg', ['::ffff:192.168.0.1']),
        ('http://camera.be/x.jpg', ['93.184.216.34', '10.0.0.4']),
        ('http://nergens.be/x.jpg', <String>[]),
      ]) {
        expect(await haal(adres, waar), isNull, reason: adres);
      }
      expect(gevraagd, 0);
      expect(await haalFotoVanWeb('http://[::ffff:10.0.0.4]/x.jpg', client: client), isNull);
      expect(await haal('https://a.be/x.jpg', ['93.184.216.34', '2606:2800:220:1::1']), foto);
    });

    test('is het te druk, dan wachten en opnieuw vragen; een dode foto niet', () async {
      final foto = _foto(300, 300);
      var keer = 0;
      http.Client na(int weigeringen, int status) => MockClient((r) async {
            keer++;
            return keer <= weigeringen ? http.Response('Too many', status) : http.Response.bytes(foto, 200);
          });
      const kort = [Duration(milliseconds: 5), Duration(milliseconds: 5)];
      Future<Uint8List?> haal(int weigeringen, int status) {
        keer = 0;
        return haalFotoVanWeb('https://upload.wikimedia.org/x.jpg', client: na(weigeringen, status), opnieuw: kort);
      }

      expect(await haal(2, 429), foto);
      expect(keer, 3);
      expect(await haal(1, 503), foto);
      expect(await haal(9, 429), isNull, reason: 'niet eindeloos');
      expect(keer, 3);
      expect(await haal(9, 404), isNull);
      expect(keer, 1, reason: 'een foto die weg is, komt niet terug');
    });

    test('ook zonder dat iemand het vraagt: elke foto krijgt een tweede kans', () async {
      var keer = 0;
      final client = MockClient((r) async => ++keer == 1 ? http.Response('', 429) : http.Response.bytes(_foto(300, 300), 200));
      expect(await haalFotoVanWeb('https://a.be/x.jpg', client: client), isNotNull);
    });

    test('zegt de site hoelang, dan wachten we zo lang, met een grens', () async {
      final op = <int>[];
      final klok = Stopwatch()..start();
      final client = MockClient((r) async {
        op.add(klok.elapsedMilliseconds);
        return op.length == 1
            ? http.Response('', 429, headers: {'retry-after': '1'})
            : http.Response.bytes(_foto(300, 300), 200);
      });
      expect(await haalFotoVanWeb('https://a.be/x.jpg', client: client, opnieuw: const [Duration(milliseconds: 1)]), isNotNull);
      expect(op.last - op.first, inInclusiveRange(950, 4000));
    });

    test('geeft de pagina mee als verwijzer', () async {
      String? van;
      final client = MockClient((r) async {
        van = r.headers['Referer'];
        return http.Response.bytes(_foto(300, 300), 200);
      });
      await haalFotoVanWeb('https://a.be/x.jpg', client: client, van: 'https://a.be/artikel');
      expect(van, 'https://a.be/artikel');
    });
  });

  group('over de lijn', () {
    late LanServer server;
    late LibraryStore pc;
    late RemoteClient gsm;
    setUp(() async {
      pc = LibraryStore()
        ..rootPath = map.path
        ..configDirOverride = map.path;
      server = LanServer(
        library: pc,
        token: 'sleutel',
        state: LanStateStore(File('${map.path}/state.json')),
        pairing: PairingStore(),
        port: 0,
        settings: AppSettings(),
      );
      expect(await server.start(), isNull);
      gsm = RemoteClient(
          RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'));
    });
    tearDown(() => server.dispose());

    test('een foto van een toestel staat op de pc, en komt in de gevraagde maat terug', () async {
      final foto = _foto(2000, 1500), hash = fotoHash(adres);
      await gsm.stuurArtiestFoto(hash, foto);
      expect(await gsm.artiestFoto(hash), foto);
      expect(imageSize((await gsm.artiestFoto(hash, lang: 500))!), (w: 512, h: 384));
    });

    test('een foto die hier nergens gekozen is, haalt de pc niet op', () async {
      expect(await gsm.artiestFoto(fotoHash('https://ergens.be/vreemd.jpg')), isNull);
    });

    test('wat geen foto is, wordt geweigerd met uitleg', () async {
      await expectLater(gsm.stuurArtiestFoto(fotoHash(adres), Uint8List.fromList(List.filled(3000, 65))),
          throwsA(isA<RemoteException>().having((e) => '$e', 'uitleg', contains('geen foto'))));
    });

    test('zonder sleutel krijg je niets', () async {
      final vreemd = RemoteClient(
          RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'fout'));
      await gsm.stuurArtiestFoto(fotoHash(adres), _foto(300, 300));
      expect(await vreemd.artiestFoto(fotoHash(adres)), isNull);
      await expectLater(vreemd.stuurArtiestFoto(fotoHash(adres), _foto(300, 300)), throwsA(isA<RemoteException>()));
    });

    test('de pc weet bij een hash alleen het adres van wat gekozen is of was', () async {
      await pc.setArtistArt('Pat Krimson', kSoortLiggend, adres);
      expect(pc.gekozenFotoAdres(fotoHash(adres)), adres);
      expect(pc.gekozenFotoAdres(fotoHash('https://ergens.be/vreemd.jpg')), isNull);
    });

    test('ook van buitenshuis', () {
      expect(weigerVanBuiten('/api/artiestfoto/${fotoHash(adres)}', 'GET'), isNull);
      expect(weigerVanBuiten('/api/artiestfoto/${fotoHash(adres)}', 'POST'), isNull);
    });
  });
}
