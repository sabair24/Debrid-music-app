// De klussen kort na het opstarten mogen het scherm niet vastzetten (Saber, 03-12-2026: "debrid reageert heel traag op pc,
// bevriest alsof"). Gemeten: de versie-terugzetter zette 10 minuten na elke start de hoofddraad twee à drie keer 3–4 s vast,
// "één per soort" 3 minuten na de start anderhalve minuut lang in blokjes tot 0,7 s. Zie lib/adem.dart.
//
// Hoe hier gemeten wordt: een timer die elke milliseconde wil tikken, terwijl elke stap van de lus 15 ms synchroon werk doet
// (een tags lezen op een draaiende schijf, het nummer zoeken in de bibliotheek). Het langste gat tussen twee tikken is hoe
// lang het scherm niets kon doen. Zonder ademen is dat het hele werk (20 stappen = 300 ms of meer); met, één stap.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:debridmusic/adem.dart';
import 'package:debridmusic/fingerprint.dart';
import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/versie_opbergen.dart';
import 'package:debridmusic/versie_terugzetter.dart';
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/warm_log.dart';
import 'package:flutter_test/flutter_test.dart';

/// Zo lang duurt één stap van de lus.
const _stapMs = 15;

/// Zoveel stappen: samen ruim boven de grens hieronder, ook op een snelle machine.
const _stappen = 20;

/// Langer mag het scherm niet stilstaan. Eén stap is 15 ms; de rest is ruimte voor de timer van Windows (tot ~16 ms) en een
/// drukke bouwstraat. Zonder ademen is het gat minstens 20 × 15 = 300 ms.
const _grensMs = 150;

void _bezig(int ms) {
  final s = Stopwatch()..start();
  while (s.elapsedMilliseconds < ms) {}
}

/// Het langste gat tussen twee tikken van een timer van 1 ms terwijl [werk] loopt, het stuk tot het einde meegerekend.
Future<int> _langsteGat(Future<void> Function() werk) async {
  final klok = Stopwatch()..start();
  var vorige = 0, langste = 0;
  final t = Timer.periodic(const Duration(milliseconds: 1), (_) {
    final nu = klok.elapsedMilliseconds;
    if (nu - vorige > langste) langste = nu - vorige;
    vorige = nu;
  });
  await werk();
  final nu = klok.elapsedMilliseconds;
  if (nu - vorige > langste) langste = nu - vorige;
  t.cancel();
  return langste;
}

Uint8List _flac({required int hz, required int bits, required Map<String, String> tags}) {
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
  out.add(List.filled(4096, 0x5A));
  return out.toBytes();
}

class _GeenVingerafdruk extends Fingerprinter {
  @override
  bool get available => false;
  @override
  Future<Fingerprint?> of(String path, {bool compressed = false, bool heel = false}) async => null;
}

void main() {
  late Directory root, config;
  final sep = Platform.pathSeparator;

  File schrijf(String pad, {int hz = 44100, int bits = 16, String titel = 'Africa'}) {
    final f = File(pad)..parent.createSync(recursive: true);
    f.writeAsBytesSync(_flac(hz: hz, bits: bits, tags: {'ARTIST': 'Toto', 'ALBUM': 'Toto IV', 'TITLE': titel}));
    return f;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('dm_adem_');
    config = Directory.systemTemp.createTempSync('dm_adem_cfg_');
    versies.wis();
    resetSoortenVoorToets();
  });
  tearDown(() {
    versies.wis();
    resetSoortenVoorToets();
    try {
      root.deleteSync(recursive: true);
      config.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('Ademhaling: een lus van zware stappen geeft na elke stap de draad vrij', () async {
    final adem = Ademhaling();
    final gat = await _langsteGat(() async {
      for (var i = 0; i < _stappen; i++) {
        await adem.adem();
        _bezig(_stapMs);
      }
    });
    expect(gat, lessThan(_grensMs), reason: 'het scherm mag hoogstens één stap wachten, niet $_stappen');
    expect(adem.langsteMs, greaterThanOrEqualTo(_stapMs), reason: 'het langste stuk zonder ademen staat erin');
    expect(adem.langsteMs, lessThan(_grensMs), reason: 'het langste stuk tussen twee keer ademen, niet alles bij elkaar: '
        'dat getal komt in versies.log');
  });

  test('DE KERN: de versie-terugzetter zet het scherm niet vast over _dubbel vol al nagekeken cd\'s (10 min na de start)',
      () async {
    final anker = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV${sep}10 - Africa.flac';
    schrijf(anker);
    final gedaan = <String>[];
    for (var i = 0; i < _stappen; i++) {
      // Al eens nagekeken en een cd-kop: de lus kijkt of het nummer nog een cd nodig heeft — en dat vraagt eerst het nummer.
      gedaan.add(schrijf('${root.path}$sep${'_dubbel'}${sep}kopie $i${sep}10 - Africa.flac').path);
    }
    final bestand = '${config.path}${sep}versies_dubbel.json';
    File(bestand).writeAsStringSync(jsonEncode(gedaan));
    var gevraagd = 0;
    final logPad = '${config.path}${sep}versies.log';
    final terug = VersieTerugzetter(
      wortel: root.path,
      // Het nummer zoeken in een bibliotheek van 3650 nummers, met een kop lezen op de harde schijf: 15 ms.
      nummerVan: (a, t, {int? seconden}) {
        gevraagd++;
        _bezig(_stapMs);
        return anker;
      },
      klaar: () async {},
      bestand: bestand,
      cdNodig: (_) => false,
      vingerafdruk: _GeenVingerafdruk(),
      log: WarmLog(logPad),
    );
    final gat = await _langsteGat(() async {
      final uit = await terug.ronde();
      expect(uit.bekeken, 0, reason: 'allemaal al nagekeken, en hun nummer heeft een cd');
    });
    expect(gevraagd, _stappen, reason: 'elk bestand kwam aan de beurt — anders meet de toets niets');
    expect(gat, lessThan(_grensMs), reason: 'het scherm stond $gat ms stil; zonder ademen is dat het hele werk');
    expect(File(logPad).readAsStringSync(), contains('langste stuk zonder ademen'), reason: 'na de volgende start staat in versies.log wat '
        'één bestand nog kost');
  });

  test('de versie-terugzetter leest de kop van een al nagekeken bestand niet meer in de lijstopbouw: een niet-cd blijft liggen',
      () async {
    final anker = '${root.path}${sep}Albums${sep}Toto${sep}Toto IV${sep}10 - Africa.flac';
    schrijf(anker);
    final vinyl = schrijf('${root.path}$sep${'_dubbel'}${sep}vinyl${sep}10 - Africa.flac', hz: 96000, bits: 24).path;
    final bestand = '${config.path}${sep}versies_dubbel.json';
    File(bestand).writeAsStringSync(jsonEncode([vinyl]));
    var gevraagd = 0;
    final terug = VersieTerugzetter(
      wortel: root.path,
      nummerVan: (a, t, {int? seconden}) {
        gevraagd++;
        return anker;
      },
      klaar: () async {},
      bestand: bestand,
      cdNodig: (_) => true,
      vingerafdruk: _GeenVingerafdruk(),
    );
    final uit = await terug.ronde();
    expect(uit.bekeken, 0);
    expect(gevraagd, 0, reason: 'al nagekeken en geen cd-kop: niet opnieuw, ook niet als het nummer een cd zoekt');
  });

  test('DE KERN: "één per soort" zet het scherm niet vast over veel versiegroepen (3 min na de start)', () async {
    final ankers = <String>[];
    for (var i = 0; i < _stappen; i++) {
      final anker = schrijf('${root.path}${sep}Albums${sep}Toto${sep}Plaat $i${sep}01 - Nummer $i.flac', titel: 'Nummer $i').path;
      final v = schrijf('${root.path}${sep}Albums${sep}Toto${sep}Plaat $i (vinyl)${sep}01 - Nummer $i.flac',
              hz: 96000, bits: 24, titel: 'Nummer $i')
          .path;
      versies.voegToe(anker, Versie(pad: v, soort: Kopiesoort.vinyl, sindsMs: i), ankerSoort: Kopiesoort.cd);
      zetSoort(anker, Kopiesoort.cd);
      zetSoort(v, Kopiesoort.vinyl);
      ankers.add(anker);
    }
    var gevraagd = 0;
    final gat = await _langsteGat(() async {
      final r = await eenPerSoort(
        dubbel: '${root.path}$sep${'_dubbel'}',
        // Per groep 15 ms synchroon (wat de groep zelf leest en meet), en dan "speelt": de groep wacht, niets verandert.
        inGebruik: (p) {
          gevraagd++;
          _bezig(_stapMs);
          return true;
        },
      );
      expect(r.overgeslagen, _stappen);
    });
    expect(gevraagd, _stappen, reason: 'elke groep kwam aan de beurt — anders meet de toets niets');
    expect(gat, lessThan(_grensMs), reason: 'het scherm stond $gat ms stil; zonder ademen is dat het hele werk');
    for (final a in ankers) {
      expect(File(a).existsSync(), isTrue, reason: 'niets verplaatst');
    }
  });

  test('DE KERN: scheve nummers rechtzetten zet het scherm niet vast (3 min na de start)', () async {
    for (var i = 0; i < _stappen; i++) {
      // Het nummer staat in een versiemap ("Plaat 3 (cd)"): scheef. Het doel bestaat niet, dus de lus vraagt of hij speelt.
      final anker = schrijf('${root.path}${sep}Albums${sep}Toto${sep}Plaat $i (cd)${sep}01 - Nummer $i.flac', titel: 'Nummer $i')
          .path;
      final v = schrijf('${root.path}${sep}Albums${sep}Toto${sep}Plaat $i (vinyl)${sep}01 - Nummer $i.flac',
              hz: 96000, bits: 24, titel: 'Nummer $i')
          .path;
      versies.voegToe(anker, Versie(pad: v, soort: Kopiesoort.vinyl, sindsMs: i), ankerSoort: Kopiesoort.cd);
    }
    var gevraagd = 0;
    late int n;
    final gat = await _langsteGat(() async {
      n = await zetScheveAnkersRecht(inGebruik: (p) {
        gevraagd++;
        _bezig(_stapMs);
        return true;
      });
    });
    expect(gevraagd, _stappen, reason: 'elke scheve groep kwam aan de beurt');
    expect(n, 0, reason: 'ze speelden allemaal: niets verplaatst');
    expect(gat, lessThan(_grensMs), reason: 'het scherm stond $gat ms stil; zonder ademen is dat het hele werk');
  });
}

