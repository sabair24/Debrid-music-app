// Saber, 16-12-2026: "Speel X" dat hij niet heeft → "halen en spelen, op proef".
//
// Op proef betekent: het krijgt "Houden", en anders biedt het overzicht het aan om weg te doen. Het gevaarlijke is wat
// er NIET mag gebeuren: muziek die hij al had op proef zetten, de notitie kwijtraken (dan blijft het voorgoed staan
// zonder dat iemand weet waarvandaan), of iets wegdoen zonder overzicht.
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/radiosessie.dart';
import 'package:flutter_test/flutter_test.dart';

class _Speler implements PlayerStore {
  @override
  Future<List<RadioItem>> Function()? radioExtend;
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  @override
  Future<bool> haalUitRadio(String pad) async => false;
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bron implements Radiobron {
  final weg = <String>[];
  @override
  Future<bool> vergeet({required String pad, required String artiest, required String titel}) async {
    weg.add(pad);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Gehaald _g(String naam) => Gehaald(pad: '/m/$naam.flac', artiest: 'Wes', titel: naam, id: naam, bytes: 1);

void main() {
  late Directory map;
  late _Bron bron;
  File f(String naam) => File('${map.path}${Platform.pathSeparator}$naam');
  RadioBesturing nieuw() => RadioBesturing(speler: _Speler(), bron: bron);
  Future<void> even() => Future<void>.delayed(const Duration(milliseconds: 60));
  List<String> paden(RadioSessie? s) => [for (final g in s?.gehaald ?? const <Gehaald>[]) g.titel];

  setUp(() {
    map = Directory.systemTemp.createTempSync('dm_zinproef_');
    setAppDirForTest(map.path);
    bron = _Bron();
  });
  tearDown(() {
    try {
      map.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('het staat op proef, met "Houden", en meteen op schijf; geen overzicht dat zomaar opengaat', () async {
    final r = nieuw()..neemOpProef(_g('Alane'));
    await even();
    expect(r.inNotitie('/m/Alane.flac'), isTrue);
    expect(r.doorDezeRadio('/m/Alane.flac'), isTrue, reason: 'dan toont Nu speelt "Houden"');
    expect(r.doorDezeRadio('/m/Innuendo.flac'), isFalse);
    expect(r.openstaand, isNull);
    expect(f('zin_proef.json').existsSync(), isTrue);
    expect(f('radio_sessie.json').existsSync(), isFalse);
    expect(bron.weg, isEmpty);
    r.neemOpProef(_g('Alane'));
    await even();
    expect((jsonDecode(f('zin_proef.json').readAsStringSync())['gehaald'] as List).length, 1, reason: 'niet dubbel');
  });

  test('bij de volgende start komt het overzicht', () async {
    nieuw()
      ..neemOpProef(_g('Alane'))
      ..neemOpProef(_g('Midiwa Bodo'));
    await even();
    final r = nieuw();
    await r.laadOpenstaand();
    expect(r.openstaand!.naam, kMetZin);
    expect(paden(r.openstaand), ['Alane', 'Midiwa Bodo']);
    expect(f('zin_proef.json').existsSync(), isFalse, reason: 'het staat nu in de gewone notitie');
    // Nog niet beslist en weer afgesloten: dan staat het er de volgende keer nog.
    final later = nieuw();
    await later.laadOpenstaand();
    expect(paden(later.openstaand), ['Alane', 'Midiwa Bodo']);
    await later.vergeetOpenstaand();
    expect(f('radio_sessie.json').existsSync(), isFalse);
  });

  test('samen met wat een radio liet liggen: één overzicht, elk met zijn eigen bestemming', () async {
    f('radio_sessie.json').writeAsStringSync(jsonEncode(
        RadioSessie(naam: 'kerst', begonnenMs: 1, verzameling: 'Kerstmuziek', gehaald: [_g('Slade')]).toJson()));
    nieuw().neemOpProef(_g('Alane'));
    await even();
    final r = nieuw();
    await r.laadOpenstaand();
    expect(r.openstaand!.naam, 'kerst');
    expect(paden(r.openstaand), ['Slade', 'Alane']);
    expect(r.openstaand!.doelVan(r.openstaand!.gehaald.first), 'Kerstmuziek');
    expect(r.openstaand!.doelVan(r.openstaand!.gehaald.last), isNull, reason: 'Alane hoort niet bij de kerstmuziek');
  });

  test('een kapotte notitie van een radio neemt die van jou niet mee', () async {
    f('radio_sessie.json').writeAsStringSync('{kapot');
    nieuw().neemOpProef(_g('Alane'));
    await even();
    final r = nieuw();
    await r.laadOpenstaand();
    expect(paden(r.openstaand), ['Alane']);
  });

  test('duim omlaag: alleen dat nummer, en de notitie klopt daarna', () async {
    final r = nieuw()
      ..neemOpProef(_g('Alane'))
      ..neemOpProef(_g('Midiwa Bodo'));
    Track t(String naam) => Track(path: '/m/$naam.flac', title: naam, artist: 'Wes', album: '');
    expect(await r.gooiWeg(t('Innuendo')), isNull, reason: 'je eigen muziek nooit');
    expect(bron.weg, isEmpty);
    expect(await r.gooiWeg(t('Alane')), isTrue);
    await even();
    expect(bron.weg, ['/m/Alane.flac']);
    expect((jsonDecode(f('zin_proef.json').readAsStringSync())['gehaald'] as List).length, 1);
    expect(await r.gooiWeg(t('Midiwa Bodo')), isTrue);
    await even();
    expect(f('zin_proef.json').existsSync(), isFalse);
  });
}
