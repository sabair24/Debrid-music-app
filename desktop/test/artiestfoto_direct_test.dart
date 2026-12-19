import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/beeldvorm.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/pairing.dart';
import 'package:debridmusic/lan/server.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/zone_lijst.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Saber, 19-12-2026: "als ik een foto kies of bewerk op gelijk welke platform dat het overal aanpast en vlot het moet
/// direct overal goed staan". Een echte server, twee toestellen met een open lijn, en geteld hoe vaak ze de hele catalogus
/// ophalen: die is bij Saber 3,6 MB.
void main() {
  late Directory map;
  late LibraryStore pc;
  late LanServer server;
  late LibraryStore mac, gsm;
  final lijnen = <ZoneVerbinding>[];
  const a = 'https://voorbeeld.be/a.jpg', b = 'https://voorbeeld.be/b.jpg';

  LibraryStore toestel() => LibraryStore()
    ..remote = RemoteClient(RemoteEndpoint(baseUrl: Uri.parse('http://127.0.0.1:${server.boundPort}'), token: 'sleutel'));

  Future<void> tot(bool Function() klaar, String wat) async {
    final eind = DateTime.now().add(const Duration(seconds: 4));
    while (!klaar()) {
      if (DateTime.now().isAfter(eind)) fail('niet binnen vier seconden: $wat');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  void open(LibraryStore lib, String id) {
    final lijst = ZoneLijst(hier: id);
    final l = ZoneVerbinding(
        lijst: lijst, client: () => lib.remote, toestel: id, naam: id, opArtiestVak: lib.neemArtiestVakOver);
    lijnen.add(l);
    l.start();
  }

  setUp(() async {
    FotoKast.vanWeb = (_) async => null;
    map = Directory.systemTemp.createTempSync('dm_direct_');
    pc = LibraryStore()
      ..rootPath = map.path
      ..configDirOverride = map.path;
    pc.tracks.add(Track(
        path: '${map.path}/1.flac', title: 'Glory Box', artist: 'Portishead', album: 'Dummy', trackNo: 1,
        duration: const Duration(seconds: 300), isFlac: true, sizeBytes: 4096, sampleRate: 44100, bitsPerSample: 16));
    pc.rebuildAlbums();
    server = LanServer(
      library: pc,
      token: 'sleutel',
      state: LanStateStore(File('${map.path}/state.json')),
      pairing: PairingStore(),
      port: 0,
      settings: AppSettings(),
    );
    expect(await server.start(), isNull);
    mac = toestel();
    gsm = toestel();
    await mac.loadRemote();
    await gsm.loadRemote();
  });
  tearDown(() async {
    for (final l in lijnen) {
      l.stop();
    }
    lijnen.clear();
    await server.dispose();
    try {
      map.deleteSync(recursive: true);
    } catch (_) {/* Windows houdt soms nog iets vast */}
  });

  test('DE KERN: gekozen op de Mac, en meteen op de gsm, zonder dat iemand de catalogus opnieuw haalt', () async {
    open(mac, 'mac');
    open(gsm, 'gsm');
    await tot(() => server.zones.snapshot()['zones'] is List && lijnen.every((l) => l.lijst.verbonden), 'lijnen open');

    var gemeld = 0;
    gsm.addListener(() => gemeld++);
    await mac.zetArtiestVak('Portishead', metFoto(mac.artiestVak('Portishead'), a, koppen: {'kop_gsm': '0.500,0.300,1.200'}));
    expect(pc.chosenArtistArt('Portishead', kSoortLiggend), a);
    await tot(() => gsm.chosenArtistArt('Portishead', kSoortLiggend) == a, 'de foto op de gsm');
    expect(gsm.kopVoor('Portishead', KopScherm.gsm), const KopInstelling(fx: .5, fy: .3, zoom: 1.2));
    expect(gemeld, greaterThan(0));

    expect(await mac.loadRemote(quiet: true), isFalse, reason: 'de Mac heeft het al: een 304, geen 3,6 MB');
    expect(await gsm.loadRemote(quiet: true), isFalse, reason: 'de gsm ook');
    expect(gsm.chosenArtistArt('Portishead', kSoortLiggend), a);
  });

  test('gekozen op de pc zelf gaat even snel, ook voor wie alleen te gast is', () async {
    open(gsm, 'gsm');
    await tot(() => lijnen.single.lijst.verbonden, 'lijn open');
    await pc.setArtistArt('Pat Krimson', kSoortLiggend, b);
    await tot(() => gsm.chosenArtistArt('Pat Krimson', kSoortLiggend) == b, 'de foto op de gsm');
    await pc.setKop('Pat Krimson', KopScherm.pc, const KopInstelling(fx: .4, fy: .2));
    await tot(() => gsm.kopVoor('Pat Krimson', KopScherm.pc) != null, 'de uitsnede op de gsm');
    await pc.zetArtiestVak('Pat Krimson', zonderFoto(pc.artiestVak('Pat Krimson'), weg: {b}));
    await tot(() => heeftGeenFoto(gsm.artiestVak('Pat Krimson')), 'verwijderd op de gsm');
    expect(await gsm.loadRemote(quiet: true), isFalse);
  });

  test('zonder open lijn komt hij met de volgende catalogus', () async {
    await mac.zetArtiestVak('Portishead', metFoto(const {}, a));
    expect(gsm.chosenArtistArt('Portishead', kSoortLiggend), isNull);
    expect(await gsm.loadRemote(quiet: true), isTrue);
    expect(gsm.chosenArtistArt('Portishead', kSoortLiggend), a);
  });

  test('veranderde er ondertussen nog iets, dan haalt een toestel de catalogus toch', () async {
    open(gsm, 'gsm');
    await tot(() => lijnen.single.lijst.verbonden, 'lijn open');
    pc.tracks.add(Track(
        path: '${map.path}/2.flac', title: 'Roads', artist: 'Portishead', album: 'Dummy', trackNo: 2,
        duration: const Duration(seconds: 300), isFlac: true, sizeBytes: 4096, sampleRate: 44100, bitsPerSample: 16));
    pc.rebuildAlbums();
    pc.notifyListeners();
    await pc.setArtistArt('Portishead', kSoortLiggend, a);
    await tot(() => gsm.chosenArtistArt('Portishead', kSoortLiggend) == a, 'de foto op de gsm');
    expect(await gsm.loadRemote(quiet: true), isTrue, reason: 'anders mist de gsm het nieuwe nummer voor altijd');
    expect(gsm.tracks.map((t) => t.title), contains('Roads'));
  });

  test('wie een melding miste, denkt niet dat hij bij is', () async {
    await pc.setArtistArt('Massive Attack', kSoortLiggend, b); // de lijn staat nog dicht
    open(gsm, 'gsm');
    await tot(() => lijnen.single.lijst.verbonden, 'lijn open');
    await pc.setArtistArt('Portishead', kSoortLiggend, a);
    await tot(() => gsm.chosenArtistArt('Portishead', kSoortLiggend) == a, 'de foto op de gsm');
    expect(await gsm.loadRemote(quiet: true), isTrue);
    expect(gsm.chosenArtistArt('Massive Attack', kSoortLiggend), b);
  });

  test('twee toestellen kort na elkaar: de laatste staat overal, en niets half', () async {
    open(mac, 'mac');
    open(gsm, 'gsm');
    await tot(() => lijnen.every((l) => l.lijst.verbonden), 'lijnen open');
    await mac.zetArtiestVak('Portishead', metFoto(const {}, a, koppen: {'kop_pc': '0.100,0.100,1.000'}));
    await gsm.zetArtiestVak('Portishead', metFoto(const {}, b));
    await tot(() => mac.chosenArtistArt('Portishead', kSoortLiggend) == b, 'de laatste op de Mac');
    for (final l in [pc, mac, gsm]) {
      expect(l.chosenArtistArt('Portishead', kSoortLiggend), b);
      expect(l.kopVoor('Portishead', KopScherm.pc), isNull, reason: 'een uitsnede van de andere foto');
    }
  });

  test('weigert de pc, dan springt het toestel terug en hoor je waarom', () async {
    await mac.zetArtiestVak('Portishead', metFoto(const {}, a));
    await server.stop();
    await expectLater(mac.zetArtiestVak('Portishead', metFoto(const {}, b)), throwsA(isA<RemoteException>()));
    expect(mac.chosenArtistArt('Portishead', kSoortLiggend), a, reason: 'een foto die nergens bewaard is, mag er niet staan');
  });

  test('Bewaar: hij staat er meteen, zonder hem terug te halen', () async {
    artiestFotoHaler = ArtiestFotoHaler(pc: () => mac.remote);
    addTearDown(() => artiestFotoHaler = ArtiestFotoHaler());
    final foto = Uint8List.fromList(img.encodeJpg(img.Image(width: 600, height: 700)));
    await bewaarArtiestFoto(mac, 'Portishead', a, foto, kop: kopFotoLang(tv: false));
    expect(artiestFotoHaler.inGeheugen(a, lang: kopFotoLang(tv: false)), same(foto), reason: 'de grote kop');
    expect(artiestFotoHaler.inGeheugen(a, lang: kPortretLang), isNotNull, reason: 'de rondjes');
    expect(await pc.fotoKast().lees(fotoHash(a)), foto, reason: 'het origineel op de pc');
  });

  test('een eigen foto die de pc niet aanneemt, wordt geen keuze; van een site haalt de pc hem zelf', () async {
    final geenFoto = Uint8List(200);
    await expectLater(
        bewaarArtiestFoto(mac, 'Portishead', eigenFotoAdres('c' * 40), geenFoto, kop: 3840), throwsA(isA<RemoteException>()));
    expect(pc.artiestVak('Portishead'), isEmpty, reason: 'anders overal een foto die nergens ligt');
    await bewaarArtiestFoto(mac, 'Portishead', a, geenFoto, kop: 3840);
    expect(pc.chosenArtistArt('Portishead', kSoortLiggend), a);
  });

  test('een app van voor 3.9.827 kiest een foto: weg met "Geen foto" en met de uitsnede van de vorige', () async {
    Future<void> oud(String soort, String url) =>
        mac.remote!.edit({'op': 'artistArt', 'artist': 'Portishead', 'kind': soort, 'url': url});
    await pc.zetArtiestVak('Portishead', zonderFoto(const {}, weg: {a}));
    await oud(kSoortLiggend, a);
    expect(heeftGeenFoto(pc.artiestVak('Portishead')), isFalse);
    expect(nooitMeer(pc.artiestVak('Portishead')), isEmpty);
    expect(pc.chosenArtistArt('Portishead', kSoortLiggend), a);

    await pc.setKop('Portishead', KopScherm.pc, const KopInstelling(fx: .4, fy: .2));
    await pc.setArtistArt('Portishead', kSoortStaand, a);
    await pc.setKop('Portishead', KopScherm.gsm, const KopInstelling(fx: .6, fy: .2));
    await oud(kSoortLiggend, b);
    expect(pc.kopVoor('Portishead', KopScherm.pc), isNull, reason: 'die sneed de vorige foto uit');
    expect(pc.kopVoor('Portishead', KopScherm.gsm), isNotNull, reason: 'de gsm houdt zijn eigen foto, en dus zijn uitsnede');

    await pc.zetArtiestVak('Portishead', zonderFoto(const {}, weg: {a}));
    await oud(kSoortLiggend, '');
    expect(heeftGeenFoto(pc.artiestVak('Portishead')), isFalse, reason: 'de app kiest weer');
  });

  test('het bestand op de pc', () async {
    await mac.zetArtiestVak('Portishead', metFoto(const {}, a));
    final weer = LibraryStore()..configDirOverride = map.path;
    await weer.loadArtistArtChoice();
    expect(weer.chosenArtistArt('Portishead', kSoortLiggend), a);
    await mac.zetArtiestVak('Portishead', const {});
    await weer.loadArtistArtChoice();
    expect(weer.artiestVak('Portishead'), isEmpty);
  });
}
