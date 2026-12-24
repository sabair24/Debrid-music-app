/// Een AI-lijst naar een andere zone (Saber, 24-12-2026: "Net een afspeellijst gemaakt voor vanavond kerst, maar lukt
/// niet, stopt aan Billie Jean van Michael Jackson?? Ik had 116 liedjes ??").
///
/// Gemeten: hij startte de lijst op de iPad en verplaatste haar naar de tv. Een AI-lijst speelt als radio zonder
/// artiest, en de overdracht gaf alleen een radio met een artiest als radio door. Hier ging de rij mee die op dat moment
/// klaarstond: de zeven nummers die hij al had, met Billie Jean als laatste. De iPad hield op met halen, en de andere
/// 102 kwamen nooit.
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/afspeellijsten.dart';
import 'package:debridmusic/ai_lijst.dart';
import 'package:debridmusic/ai_lijst_spelen.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/verder_luisteren.dart';
import 'package:flutter_test/flutter_test.dart';

String _lees(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

LijstNummer _l(String a, String t, {String? id}) => LijstNummer(
    artiest: a, titel: t, bron: id == null ? LijstBron.deezer : LijstBron.eigen, eigenId: id, seconden: 200);

Track _t(String a, String t, {String? id}) =>
    Track(path: '${id ?? t}.flac', title: t, artist: a, album: '', duration: const Duration(seconds: 200));

/// De eerste zeven nummers van zijn lijst die hij al had, en wat ertussen stond.
AiLijstVoorstel _kerst() => AiLijstVoorstel(
      naam: 'Kerstavond & Feest',
      zin: 'kerstmuziek en feestmuziek',
      hoeken: const [(naam: 'Kerst', aandeel: 100)],
      nummers: [
        _l('Wham!', 'Last Christmas', id: 'wham'),
        _l('Mariah Carey', 'All I Want for Christmas Is You', id: 'mariah'),
        _l("Shakin' Stevens", 'Merry Christmas Everyone'),
        _l('Band Aid', "Do They Know It's Christmas?"),
        _l('Slade', 'Merry Xmas Everybody', id: 'slade'),
        _l('Michael Jackson', 'Billie Jean', id: 'billie'),
        _l('Chris Rea', 'Driving Home for Christmas'),
        _l('Technotronic', 'Pump Up the Jam', id: 'pump'),
      ],
      reserve: [],
    );

final _bib = {
  'wham': _t('Wham!', 'Last Christmas', id: 'wham'),
  'mariah': _t('Mariah Carey', 'All I Want for Christmas Is You', id: 'mariah'),
  'slade': _t('Slade', 'Merry Xmas Everybody', id: 'slade'),
  'billie': _t('Michael Jackson', 'Billie Jean', id: 'billie'),
  'pump': _t('Technotronic', 'Pump Up the Jam', id: 'pump'),
};

String? _idVan(Track t) {
  for (final e in _bib.entries) {
    if (identical(e.value, t)) return e.key;
  }
  return null;
}

List<Radioplek> _plan(AiLijstVoorstel v, {Track? huidig, List<Track> gehoord = const []}) => aiLijstPlan(v,
    vanId: (id) => _bib[id], eigen: (a, t) => null, idVan: _idVan, huidig: huidig, gehoord: gehoord);

class _Bron implements Radiobron {
  @override
  Future<String?> begin() async => null;
  @override
  void einde() {}
  @override
  void staak() {}
  @override
  Future<Track?> haal(Radioplek p) => Completer<Track?>().future;
  @override
  Future<bool> vergeet({required String pad, required String artiest, required String titel}) async => true;
}

class _Speler implements PlayerStore {
  final rij = <RadioItem>[];
  @override
  Future<List<RadioItem>> Function()? radioExtend;
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  @override
  bool get playing => true;
  @override
  bool get radioDroog => false;
  @override
  bool get wilVerder => false;
  @override
  List<RadioItem> get radioQueue => rij;
  @override
  int get radioIndex => 0;
  @override
  Duration duration = Duration.zero;
  @override
  Duration get positieErgens => Duration.zero;
  @override
  Future<void> playRadio(List<RadioItem> items, {int start = 0}) async => rij
    ..clear()
    ..addAll(items);
  @override
  void voegToeAanRadio(List<RadioItem> meer) => rij.addAll(meer);
  @override
  Future<bool> haalUitRadio(String pad) async => true;
  @override
  bool vervangInRadio(RadioItem oud, RadioItem? nieuw) => false;
  @override
  Future<void> verlaatRadio() async {}
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VerderBron implements VerderBron {
  final gewoon = <List<Track>>[];
  @override
  String get mijnId => 'tv';
  @override
  bool get ikSpeel => false;
  @override
  Track? nummer(String id) => _bib[id];
  @override
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal() async => null;
  @override
  Future<void> speel(List<Track> rij, int index, Duration positie,
          {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest}) async =>
      gewoon.add(rij);
  @override
  void pauzeer() {}
}

Map<String, dynamic> _stand({Object? lijst = 'pl1', int index = 1}) => {
      'trackId': ['wham', 'mariah', 'slade', 'billie'][index],
      'positionMs': 60000,
      'queue': ['wham', 'mariah', 'slade', 'billie'],
      'index': index,
      'playing': true,
      'updatedAt': 1000000,
      'deviceId': 'ipad',
      'deviceName': 'iPad',
      'radio': {'artiest': '', 'naam': 'Kerstavond & Feest', 'lijst': ?lijst},
    };

void main() {
  group('het plan van een AI-lijst', () {
    test('vanaf het begin: de hele lijst op volgorde, met wat je al hebt meteen klaar', () {
      final p = _plan(_kerst());
      expect(p.map((x) => x.titel), [for (final n in _kerst().nummers) n.titel]);
      expect(p.where((x) => x.eigen != null), hasLength(5));
      expect(p.every((x) => x.bron == 'ailijst'), isTrue);
    });

    test('DE KERN: overgenomen bij het tweede nummer: dat eerst, dan alles wat nog niet klonk — ook wat nog niet binnen is',
        () {
      final p = _plan(_kerst(), huidig: _bib['mariah'], gehoord: [_bib['wham']!]);
      expect(p.map((x) => x.titel), [
        'All I Want for Christmas Is You',
        'Merry Christmas Everyone',
        "Do They Know It's Christmas?",
        'Merry Xmas Everybody',
        'Billie Jean',
        'Driving Home for Christmas',
        'Pump Up the Jam',
      ]);
      expect(p.first.eigen, same(_bib['mariah']), reason: 'het speelt al: meteen verder');
    });

    test('bij Billie Jean zijn de overgeslagen nummers ervoor niet weg: die waren nog niet binnen', () {
      final p = _plan(_kerst(), huidig: _bib['billie'], gehoord: [_bib['wham']!, _bib['mariah']!, _bib['slade']!]);
      expect(p.map((x) => x.titel), [
        'Billie Jean',
        'Merry Christmas Everyone',
        "Do They Know It's Christmas?",
        'Driving Home for Christmas',
        'Pump Up the Jam',
      ]);
    });

    test('kent dit toestel het id van een net geland nummer nog niet, dan op artiest en titel', () {
      final geland = _t("Shakin' Stevens", 'Merry Christmas Everyone (Remastered)');
      final p = _plan(_kerst(), huidig: geland, gehoord: [_bib['wham']!]);
      expect(p.first.eigen, same(geland));
      expect(p.where((x) => x.titel.startsWith('Merry Christmas Everyone')), hasLength(1));
      expect(p, hasLength(7));
    });

    test('staat het spelende nummer niet (meer) in de lijst, dan speelt het toch uit, en dan de lijst', () {
      final los = _t('Sade', 'Smooth Operator');
      final p = _plan(_kerst(), huidig: los);
      expect(p.first.titel, 'Smooth Operator');
      expect(p, hasLength(9));
    });

    test('wat uit de lijst gezet is, komt er niet in', () {
      final v = _kerst()..nummers[2].aan = false;
      expect(_plan(v).map((x) => x.titel), isNot(contains('Merry Christmas Everyone')));
    });
  });

  group('de radio weet welke lijst hij speelt', () {
    late Directory wortel;
    setUp(() {
      wortel = Directory.systemTemp.createTempSync('dm_ailijst_zone_');
      setAppDirForTest(wortel.path);
    });
    tearDown(() {
      try {
        wortel.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('hij meldt haar, en een gewone radio erna niet meer', () async {
      final radio = RadioBesturing(speler: _Speler(), bron: _Bron());
      addTearDown(radio.stop);
      expect(await radio.start(_plan(_kerst()), naam: 'Kerstavond & Feest', lijst: 'pl1'), isNull);
      expect(radio.melding, {'artiest': '', 'naam': 'Kerstavond & Feest', 'lijst': 'pl1'});
      await radio.start([Radioplek(artiest: 'Sade', titel: 'Paradise', eigen: _t('Sade', 'Paradise'))],
          naam: 'Sade', zaadArtiest: 'Sade');
      expect(radio.melding, {'artiest': 'Sade', 'naam': 'Sade', 'lijst': ''});
    });
  });

  group('overnemen', () {
    test('DE KERN: een lijst gaat als lijst mee — niet als de rij die toevallig klaarstond', () async {
      final bron = _VerderBron();
      final v = VerderLuisteren(bron, klok: () => 1005000);
      final gevraagd = <(String?, String, List<String>, Duration)>[];
      v.speelLijst = (a, plek) async {
        gevraagd.add((a.radioLijst, a.nummer.title, [for (final t in a.rij.take(a.index)) t.title], plek));
        return true;
      };
      expect(await v.neemOverUit(_stand()), isTrue);
      expect(gevraagd.single.$1, 'pl1');
      expect(gevraagd.single.$2, 'All I Want for Christmas Is You');
      expect(gevraagd.single.$3, ['Last Christmas']);
      expect(gevraagd.single.$4, const Duration(seconds: 65), reason: 'de plek van nu');
      expect(bron.gewoon, isEmpty);
      expect(v.meldNu(speelt: true).overname, 'ipad', reason: 'de iPad moet horen dat hij klaar is');
    });

    test('kan het toestel de lijst niet starten, dan speelt het toch wat klaarstond', () async {
      final bron = _VerderBron();
      final v = VerderLuisteren(bron, klok: () => 1005000)..speelLijst = (a, plek) async => false;
      expect(await v.neemOverUit(_stand()), isTrue);
      expect(bron.gewoon.single, hasLength(4));
    });

    test('zonder lijst: de gewone weg', () async {
      final bron = _VerderBron();
      final v = VerderLuisteren(bron, klok: () => 1005000)..speelLijst = (a, plek) async => fail('geen lijst');
      expect(await v.neemOverUit(_stand(lijst: '')), isTrue);
      expect(bron.gewoon, hasLength(1));
    });

    test('wie de andere volgt, zet een lijst niet klaar als een korte rij', () async {
      final bron = _VerderBron();
      final v = VerderLuisteren(bron, klok: () => 1005000)..speelLijst = (a, plek) async => fail('niet vanzelf spelen');
      v.volg('ipad');
      await v.opStand(_stand());
      expect(bron.gewoon, isEmpty);
    });
  });

  group('een toestel dat de lijst nog niet meldt', () {
    late Directory dir;
    late LanStateStore store;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('dm_ailijst_winkel_');
      store = LanStateStore(File('${dir.path}/state.json'));
      store.applyOps([
        {'type': 'playlist.create', 'id': 'pl1', 'name': 'Kerst', 'trackIds': <String>[], 'at': 1},
        {'type': 'playlist.ai', 'id': 'pl1', 'ai': _kerst().toJson(), 'name': 'Kerstavond & Feest', 'at': 2},
        {'type': 'playlist.create', 'id': 'pl2', 'name': 'Zomer', 'trackIds': <String>['a'], 'at': 1},
      ]);
    });
    tearDown(() async {
      await store.dispose();
      dir.deleteSync(recursive: true);
    });

    Map<String, dynamic>? meld(Map<String, dynamic> radio) {
      store.applyOps([
        {'type': 'progress', 'trackId': 'wham', 'queue': ['wham'], 'index': 0, 'playing': true, 'radio': radio}
      ], deviceId: 'ipad', deviceName: 'iPad');
      return store.perToestel['ipad']!.radio;
    }

    test('de pc herkent haar aan de naam', () {
      expect(meld({'artiest': '', 'naam': 'Kerstavond & Feest'}), {
        'artiest': '',
        'naam': 'Kerstavond & Feest',
        'lijst': 'pl1',
      });
    });

    test('niet bij een radio rond een artiest, een gewone lijst, een onbekende naam of een gewiste lijst', () {
      expect(meld({'artiest': 'Kerstavond & Feest', 'naam': 'Kerstavond & Feest'})!['lijst'], isNull);
      expect(meld({'artiest': '', 'naam': 'Zomer'})!['lijst'], isNull);
      expect(meld({'artiest': '', 'naam': 'Eurodance'})!['lijst'], isNull);
      expect(meld({'artiest': '', 'naam': ''})!['lijst'], isNull);
      // Met de tijd van nu: een oude grafsteen ruimt de winkel meteen op, en dan bewees dit niets.
      store.applyOps([
        {'type': 'playlist.delete', 'id': 'pl1', 'at': DateTime.now().millisecondsSinceEpoch}
      ]);
      expect(store.playlists['pl1']!.deleted, isTrue);
      expect(meld({'artiest': '', 'naam': 'Kerstavond & Feest'})!['lijst'], isNull);
    });

    test('zegt het toestel zelf dat het geen lijst is, dan geldt dat', () {
      expect(meld({'artiest': '', 'naam': 'Kerstavond & Feest', 'lijst': ''})!['lijst'], '');
    });
  });

  group('een lijst die dit toestel nog niet kent', () {
    Map<String, dynamic> ruw() => {'id': 'pl1', 'name': 'Kerstavond & Feest', 'trackIds': const <String>[], 'updatedAt': 1};

    test('eerst vers van de pc', () async {
      final l = Afspeellijsten();
      l.haalVers = () async => l.vanServer([ruw()]);
      expect(l.byId('pl1'), isNull);
      await l.vers();
      expect(l.byId('pl1')?.name, 'Kerstavond & Feest');
    });

    test('een pc die zwijgt of weigert houdt de muziek niet tegen', () async {
      final l = Afspeellijsten()..vanServer([ruw()]);
      l.haalVers = () => Completer<void>().future;
      await l.vers(geduld: const Duration(milliseconds: 20));
      l.haalVers = () async => throw 'weg';
      await l.vers();
      l.haalVers = null;
      await l.vers();
      expect(l.byId('pl1'), isNotNull);
    });

    test('op de pc zelf valt er niets te vragen', () async {
      var gevraagd = 0;
      final l = Afspeellijsten()
        ..winkel = LanStateStore(File('${Directory.systemTemp.path}/bestaat_niet_${pid}_vers.json'))
        ..haalVers = () async => gevraagd++;
      await l.vers();
      expect(gevraagd, 0);
    });
  });

  test('aangesloten in de app', () {
    final m = _lees('lib/main.dart');
    expect('radio: player.radioMode ? radio.melding : null,'.allMatches(m), hasLength(1), reason: 'de pc');
    expect("if (player.radioMode) 'radio': radio.melding,".allMatches(m), hasLength(1), reason: 'een toestel');
    expect(m, contains('  verder.speelLijst = (a, plek) async {'));
    expect(m, contains('      s.radioLijstOpSpeaker = (speaker) {'));
    final s = m.substring(m.indexOf('Future<String?> speelAiLijst('), m.indexOf('Widget _downloadControl('));
    expect(s, contains('  final afstand = hier ? null : _misschien<GekozenZone>(context)?.opAfstand;'));
    expect(s, contains('    return afstand.startLijst(lijstId);'));
    expect(s, contains('  if (hier) await lijsten.vers();'), reason: 'vóór de lijst opgezocht wordt');
    expect(s.indexOf('await lijsten.vers()'), lessThan(s.indexOf('lijsten.byId(lijstId)')));
    expect(m, contains('        ..haalVers = haalFavorieten;'));
    expect(s, contains('      lijst: lijstId,\n'));
    expect(m, isNot(contains('alleenHier: p.ai != null')), reason: 'een AI-lijst speelt waar je kijkt');
  });
}
