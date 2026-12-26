// De oude kopieën in _dubbel terug als versie (Saber, 26-10-2026: "_dubbel nakijken en terugzetten").
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/draaitafel.dart';
import 'package:debridmusic/draaitafel_meter.dart';
import 'package:debridmusic/echtheid.dart';
import 'package:debridmusic/echtheid_oordelen.dart';
import 'package:debridmusic/fingerprint.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/organize.dart' show readTags;
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versie_terugzetter.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/vinylspoor.dart' show stilteVan;
import 'package:flutter_test/flutter_test.dart';

Uint8List _flac({required int hz, required int bits, required Map<String, String> tags, int vulling = 4096}) {
  final out = BytesBuilder()..add(ascii.encode('fLaC'));
  void blok(int type, List<int> body, bool laatste) {
    out.add([(laatste ? 0x80 : 0) | type, (body.length >> 16) & 0xFF, (body.length >> 8) & 0xFF, body.length & 0xFF]);
    out.add(body);
  }

  final si = Uint8List(34);
  final totaal = hz * 200;
  si[10] = (hz >> 12) & 0xFF;
  si[11] = (hz >> 4) & 0xFF;
  si[12] = ((hz & 0x0F) << 4) | (1 << 1) | (((bits - 1) >> 4) & 1);
  si[13] = (((bits - 1) & 0x0F) << 4) | ((totaal >> 32) & 0x0F);
  si[14] = (totaal >> 24) & 0xFF;
  si[15] = (totaal >> 16) & 0xFF;
  si[16] = (totaal >> 8) & 0xFF;
  si[17] = totaal & 0xFF;
  blok(0, si, false);
  final b = BytesBuilder();
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final ven = utf8.encode('reference libFLAC 1.4.3');
  u32(ven.length);
  b.add(ven);
  u32(tags.length);
  for (final e in tags.entries) {
    final c = utf8.encode('${e.key}=${e.value}');
    u32(c.length);
    b.add(c);
  }
  blok(4, b.toBytes(), false);
  blok(1, List.filled(64, 0), true);
  out.add(List.filled(vulling, 0x5A));
  return out.toBytes();
}

/// Alles klinkt hetzelfde, behalve wat in [anders] staat.
class _NepVingerafdruk extends Fingerprinter {
  _NepVingerafdruk({this.anders = const {}});
  final Set<String> anders;
  @override
  bool get available => true;
  @override
  Future<Fingerprint?> of(String path, {bool compressed = false, bool heel = false}) async =>
      Fingerprint(200, [for (var i = 0; i < 400; i++) anders.contains(path) ? i * 7919 : i * 31], null);
}

/// Het nummer en een kopie die op 5 van de 32 bits per beeld verschilt: vingerafdruk 0,84 — een andere mastering.
class _AndereMastering extends Fingerprinter {
  _AndereMastering(this.anker);
  final String anker;
  @override
  bool get available => true;
  @override
  Future<Fingerprint?> of(String path, {bool compressed = false, bool heel = false}) async => Fingerprint(
      200, [for (var i = 0; i < 400; i++) ((i * 2654435761) & 0xFFFFFFFF) ^ (path == anker ? 0 : 0x1F)], null);
}

void main() {
  late Directory root, config;
  late String sep, anker, dubbelCd;
  const tags = {'ARTIST': 'Toto', 'ALBUM': 'Toto IV', 'TITLE': 'Africa', 'TRACKNUMBER': '10'};

  File schrijf(String pad, {required int hz, required int bits, int vulling = 4096}) {
    final f = File(pad)..parent.createSync(recursive: true);
    f.writeAsBytesSync(_flac(hz: hz, bits: bits, tags: tags, vulling: vulling));
    return f;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('dm_terug_');
    config = Directory.systemTemp.createTempSync('dm_terug_cfg_');
    sep = Platform.pathSeparator;
    anker = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV${sep}10 - Africa.flac';
    dubbelCd = '${root.path}$sep${'_dubbel'}$sep${'10 - Africa.flac'}';
    versies.wis();
    resetSoortenVoorToets();
  });
  tearDown(() {
    versies.wis();
    resetSoortenVoorToets();
    root.deleteSync(recursive: true);
    config.deleteSync(recursive: true);
  });

  VersieTerugzetter zetter({Set<String> anders = const {}}) => VersieTerugzetter(
        wortel: root.path,
        nummerVan: (a, t, {int? seconden}) => t == 'Africa' ? anker : null,
        klaar: () async {},
        bestand: '${config.path}${sep}versies_dubbel.json',
        vingerafdruk: _NepVingerafdruk(anders: anders),
      );

  test('DE KERN: de cd die een vinylrip verving, wordt weer het nummer; de vinylrip een versie', () async {
    // Vandaag (26-10-2026): een torrent verving de cd door een vinylrip van 24/96 — de cd staat in _dubbel.
    schrijf(anker, hz: 96000, bits: 24, vulling: 40000);
    zetSoort(anker, Kopiesoort.vinyl);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 20000);
    final uit = await zetter().ronde();
    expect(uit.nummers, 1);
    expect(File(dubbelCd).existsSync(), isFalse);
    expect(readFlacKop(anker), (16, 44100), reason: 'de cd staat weer op de plek van het nummer');
    final vinyl = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV (vinyl)${sep}10 - Africa.flac';
    expect(File(vinyl).existsSync(), isTrue);
    expect(versies.ankerVan(vinyl), anker);
    expect(readTags(File(vinyl))?.album, 'Toto IV (vinyl)');
  });

  test('dezelfde versie (twee cd-rips) blijft in _dubbel, en wordt niet nog eens bekeken', () async {
    schrijf(anker, hz: 44100, bits: 16, vulling: 30000);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 20000);
    final z = zetter();
    expect((await z.ronde()).bleven, 1);
    expect(File(dubbelCd).existsSync(), isTrue, reason: 'niets wordt gewist');
    expect(versies.isLeeg, isTrue);
    expect((await z.ronde()).bekeken, 0, reason: 'al nagekeken');
  });

  test('DE KERN: een ander bestand met een naam die er al eens stond, wordt wél bekeken (Hotel California)', () async {
    schrijf(anker, hz: 44100, bits: 16, vulling: 30000);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 20000);
    final z = zetter();
    expect((await z.ronde()).bekeken, 1);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 21000);
    expect((await z.ronde()).bekeken, 1, reason: 'zelfde naam, ander bestand');
    expect((await z.ronde()).bekeken, 0);
  });

  test('wat een oudere versie al nakeek (enkel het pad), geldt nog — tot er een ander bestand staat', () async {
    schrijf(anker, hz: 44100, bits: 16, vulling: 30000);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 20000);
    File('${config.path}${sep}versies_dubbel.json').writeAsStringSync(jsonEncode([dubbelCd]));
    final z = zetter();
    expect((await z.ronde()).bekeken, 0);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 21000);
    expect((await z.ronde()).bekeken, 1);
  });

  test('een cd die een studiokopie verving: de cd komt terug als versie', () async {
    schrijf(anker, hz: 96000, bits: 24, vulling: 40000);
    schrijf(dubbelCd, hz: 44100, bits: 16, vulling: 20000);
    final uit = await zetter().ronde();
    expect(uit.versies, 1);
    final cd = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV (cd)${sep}10 - Africa.flac';
    expect(File(cd).existsSync(), isTrue);
    expect(versies.ankerVan(cd), anker);
  });

  test('DE KERN: een "studiokopie" die van een cd verloor, komt niet terug — die was opgeschaald', () async {
    schrijf(anker, hz: 44100, bits: 16, vulling: 20000);
    final studio = '${root.path}$sep${'_dubbel'}$sep${'(2) 10 - Africa.flac'}';
    schrijf(studio, hz: 96000, bits: 24, vulling: 40000);
    final besluiten = <String>[];
    final z = VersieTerugzetter(
      wortel: root.path,
      nummerVan: (a, t, {int? seconden}) => anker,
      klaar: () async {},
      bestand: '${config.path}${sep}versies_dubbel.json',
      vingerafdruk: _NepVingerafdruk(),
      bijBesluit: (p, b) => besluiten.add(b),
    );
    expect((await z.ronde()).bleven, 1);
    expect(besluiten.single, 'verloor eerder (studio tegen cd)');
    expect(File(studio).existsSync(), isTrue);
  });

  test('vinyl alsnog uit downloads.log: "[LP][24/192]" in de torrentnaam, en het bestand is nog dat bestand', () async {
    schrijf(anker, hz: 192000, bits: 24, vulling: 40000);
    final log = File('${config.path}${sep}downloads.log')
      ..writeAsStringSync('10:40:51.576  "Toto — Africa": vervangen door de kopie uit torrent '
          '"(Pop, Rock) [LP][24/192] Toto - IV - 1982, FLAC (tracks+.cue), lossless"\n'
          '10:41:10.891  "Toto — Rosanna": vervangen door de kopie uit torrent "Toto - IV [24-96]"\n');
    final z = VersieTerugzetter(
      wortel: root.path,
      nummerVan: (a, t, {int? seconden}) => t == 'Africa' ? anker : null,
      klaar: () async {},
      bestand: '${config.path}${sep}versies_dubbel.json',
      vingerafdruk: _NepVingerafdruk(),
      logboek: log.path,
    );
    expect(z.vinylUitLogboek(), 1);
    expect(soortVoor(anker)?.soort, Kopiesoort.vinyl);
    // Sindsdien vervangen door een cd van 16/44,1: dan zegt de regel niets meer over dit bestand.
    resetSoortenVoorToets();
    schrijf(anker, hz: 44100, bits: 16);
    expect(z.vinylUitLogboek(), 0);
    expect(soortVoor(anker), isNull);
    // En een soort die je zelf koos, blijft.
    schrijf(anker, hz: 192000, bits: 24);
    zetSoort(anker, Kopiesoort.studio, gekozen: true);
    expect(z.vinylUitLogboek(), 0);
  });

  test('een andere opname (de vingerafdruk) blijft staan', () async {
    schrijf(anker, hz: 96000, bits: 24);
    zetSoort(anker, Kopiesoort.vinyl);
    schrijf(dubbelCd, hz: 44100, bits: 16);
    expect((await zetter(anders: {dubbelCd}).ronde()).bleven, 1);
    expect(File(dubbelCd).existsSync(), isTrue);
  });

  test('een andere mastering (vingerafdruk 0,84) mag terug als cd voor een nummer zonder cd, niet als hi-res', () async {
    // Saber, 05-11-2026: "Bewaren vanaf 0,80, lengte ±3 s" — alleen voor een cd ([cdAlsVersieGoed]); de rest blijft 0,90.
    schrijf(anker, hz: 96000, bits: 24, vulling: 40000);
    final hires = schrijf('${root.path}$sep${'_dubbel'}$sep${'hires'}$sep${'10 - Africa.flac'}', hz: 96000, bits: 24);
    final cd = schrijf('${root.path}$sep${'_dubbel'}$sep${'cd'}$sep${'10 - Africa.flac'}', hz: 44100, bits: 16);
    final besluiten = <String, String>{};
    await VersieTerugzetter(
      wortel: root.path,
      nummerVan: (a, t, {int? seconden}) => t == 'Africa' ? anker : null,
      klaar: () async {},
      bestand: '${config.path}${sep}versies_dubbel.json',
      cdNodig: (_) => true,
      droog: true,
      bijBesluit: (p, b) => besluiten[p] = b,
      vingerafdruk: _AndereMastering(anker),
    ).ronde();
    expect(besluiten[hires.path], 'andere opname (0.84)');
    expect(besluiten[cd.path], isNot(startsWith('andere opname')), reason: 'een cd die het nummer nog mist: 0,84 is genoeg');
    expect(besluiten[cd.path], isNotNull);
  });

  group('een plaat of studio die in _dubbel belandde (Hotel California en In The Closet, 26-12-2026)', () {
    Draai draai(Draaisoort s) => (soort: s, toeren: 33, golfUs: 351, maal: 49, trilUs: 545, ppm: -955, seconden: 387);
    const hires = Echtheidsoordeel(
        bits: Bitdiepte.spreektNietTegen,
        boven: Bovenband.vol,
        band: Bandbreedte.doorlopend,
        gebruikteBits: 24,
        streng: true,
        ultraMed: -47,
        randDb: 3);
    late String cd;
    late List<String> gemetenProef;
    late Map<String, Draai> bekend;

    /// Het nummer in [soort], met je cd ernaast; de kopie in _dubbel klinkt 0,84 — onder de grens van 0,90.
    void klaar(Kopiesoort soort, {int hz = 192000}) {
      schrijf(anker, hz: hz, bits: 24, vulling: 60000);
      zetSoort(anker, soort);
      cd = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV (cd)${sep}10 - Africa.flac';
      schrijf(cd, hz: 44100, bits: 16, vulling: 9000);
      zetSoort(cd, Kopiesoort.cd);
      versies.voegToe(anker, Versie(pad: cd, soort: Kopiesoort.cd, persing: '', sindsMs: 1), ankerSoort: soort);
      onthoudOordeelVanPc(anker, hires);
      schrijf(dubbelCd, hz: 96000, bits: 24, vulling: 20000);
      onthoudOordeelVanPc(dubbelCd, hires);
    }

    VersieTerugzetter zetter(Map<String, String> besluiten, {Fingerprinter? vingerafdruk}) => VersieTerugzetter(
          wortel: root.path,
          nummerVan: (a, t, {int? seconden}) => t == 'Africa' ? anker : null,
          klaar: () async {},
          bestand: '${config.path}${sep}versies_dubbel.json',
          vingerafdruk: vingerafdruk ?? _AndereMastering(anker),
          bijBesluit: (p, b) => besluiten[p] = b,
        );

    void proef(Draai? uit) => draaiVan = (d, p) async {
          expect(d, cd, reason: 'altijd tegen je cd');
          gemetenProef.add(p);
          if (uit != null) bekend[p] = uit;
          return uit;
        };

    setUp(() {
      gemetenProef = [];
      bekend = {};
      bekendeDraai = (p) => bekend[p];
      stilteVan = (p) async => null;
    });
    tearDown(() {
      draaiVan = null;
      bekendeDraai = null;
      stilteVan = null;
      vergeetOordeel(dubbelCd);
      vergeetOordeel(anker);
    });

    test('DE KERN: 0,84 tegen je studio, maar de proef legt hem op je cd: dezelfde opname, en vinyl', () async {
      klaar(Kopiesoort.studio);
      proef(draai(Draaisoort.plaat));
      final b = <String, String>{};
      expect((await zetter(b).ronde()).versies, 1, reason: '$b');
      final vinyl = versies.versiesVan(anker).singleWhere((v) => v.soort == Kopiesoort.vinyl);
      expect(File(vinyl.pad).existsSync(), isTrue);
      expect(File(dubbelCd).existsSync(), isFalse);
      expect(soortVoor(anker)?.soort, Kopiesoort.studio, reason: 'je studio blijft het nummer');
    });

    test('lukt de proef niet, dan is het een andere opname; ver onder de grens wordt er niet eens gemeten', () async {
      klaar(Kopiesoort.studio);
      proef(null);
      var b = <String, String>{};
      await zetter(b).ronde();
      expect(b[dubbelCd], 'andere opname (0.84)');
      expect(gemetenProef, isNotEmpty);
      gemetenProef.clear();
      schrijf(dubbelCd, hz: 96000, bits: 24, vulling: 21000);
      b = {};
      await zetter(b, vingerafdruk: _NepVingerafdruk(anders: {dubbelCd})).ronde();
      expect(b[dubbelCd], startsWith('andere opname'));
      expect(gemetenProef, isEmpty);
    });

    test('DE KERN: al eens nagekeken, maar je nummer mist die soort: één keer opnieuw', () async {
      for (final (soort, uit, bekendVooraf, verwacht) in [
        (Kopiesoort.studio, Draaisoort.plaat, true, Kopiesoort.vinyl), // Hotel California
        (Kopiesoort.vinyl, Draaisoort.geenDraai, false, Kopiesoort.studio), // In The Closet
      ]) {
        versies.wis();
        resetSoortenVoorToets();
        bekend.clear();
        klaar(soort);
        proef(draai(uit));
        if (bekendVooraf) bekend[dubbelCd] = draai(uit);
        bekend[anker] = draai(soort == Kopiesoort.vinyl ? Draaisoort.plaat : Draaisoort.digitaal);
        final lijst = File('${config.path}${sep}versies_dubbel.json')
          ..writeAsStringSync(jsonEncode(['$dubbelCd|${File(dubbelCd).lengthSync()}']));
        final b = <String, String>{};
        final r = await zetter(b).ronde();
        expect(r.versies + r.nummers, 1, reason: '$soort $b');
        expect({
          soortVoor(anker)?.soort,
          for (final v in versies.versiesVan(anker)) v.soort,
        }, {Kopiesoort.cd, soort, verwacht});
        lijst.deleteSync();
      }
    });

    test('heeft je nummer die soort al, of lukte het de tweede keer niet, dan blijft hij staan zonder nog te meten',
        () async {
      klaar(Kopiesoort.vinyl);
      bekend[dubbelCd] = draai(Draaisoort.plaat);
      proef(null);
      final lijst = File('${config.path}${sep}versies_dubbel.json')
        ..writeAsStringSync(jsonEncode(['$dubbelCd|${File(dubbelCd).lengthSync()}']));
      expect((await zetter({}).ronde()).bekeken, 0, reason: 'er staat al een vinyl');
      expect(gemetenProef, isEmpty);
      // Ook als versie naast je studio.
      zetSoort(anker, Kopiesoort.studio);
      final naast = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV (vinyl)${sep}10 - Africa.flac';
      schrijf(naast, hz: 96000, bits: 24, vulling: 50000);
      versies.voegToe(anker, Versie(pad: naast, soort: Kopiesoort.vinyl, persing: '', sindsMs: 2),
          ankerSoort: Kopiesoort.studio);
      lijst.writeAsStringSync(jsonEncode(['$dubbelCd|${File(dubbelCd).lengthSync()}']));
      expect((await zetter({}).ronde()).bekeken, 0, reason: 'er staat al een vinyl als versie');
      versies.verwijder(naast);
      lijst.writeAsStringSync(jsonEncode(['$dubbelCd|${File(dubbelCd).lengthSync()}']));
      expect((await zetter({}).ronde()).bekeken, 1);
      expect((await zetter({}).ronde()).bekeken, 0, reason: 'één tweede kans, niet bij elke start');
    });
  });

  test('kapot is kapot: _dubbel/afgekeurd komt niet terug', () async {
    schrijf(anker, hz: 96000, bits: 24);
    zetSoort(anker, Kopiesoort.vinyl);
    schrijf('${root.path}$sep${'_dubbel'}$sep${'afgekeurd'}$sep${'10 - Africa.flac'}', hz: 44100, bits: 16);
    expect((await zetter().ronde()).bekeken, 0);
  });
}

/// Diepte en frequentie uit de kop.
(int, int) readFlacKop(String pad) {
  final b = File(pad).readAsBytesSync();
  final hz = (b[18] << 12) | (b[19] << 4) | (b[20] >> 4);
  final bits = (((b[20] & 1) << 4) | (b[21] >> 4)) + 1;
  return (bits, hz);
}
