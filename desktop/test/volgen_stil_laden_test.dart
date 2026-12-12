/// Volgen laadt stil: een toestel dat een ander volgt, zet diens nummer klaar zonder te spelen, en dat klaarzetten is
/// geen overname.
///
/// Saber, 03-12-2026: *"streaming flipt volledig, begonnen van ipad naar shield tv, ging niet, hapering en stopte, dan
/// speelt hij zogezegd op shield maar komt op mac"*. zones.log op de pc: om 17:15:47 iPad → Shield, en daarna zes
/// minuten lang om de 10,6 s "overdracht A → B: de bron stopt" in een kring van drie (iPad → Shield → Mac → Shield →
/// iPad …), zonder dat iemand iets aanraakte. De Shield opende Bakhta elke 10,6 s opnieuw (speler.log).
///
/// **De oorzaak.** Sinds 3.9.767 volgt een toestel na een overname wie overnam ([VerderLuisteren.volgt]); de Mac volgde
/// de Shield nog van een eerdere dag. Volgen laadde de stand "gepauzeerd" met `PlayerStore.neemOver(spelen: false)`,
/// maar die opende het nummer met `play: true` (`_openCurrent`) en meldde meteen (`_saveProgress(force: true)`):
/// `playing` = waar. [VerderLuisteren.meldNu] las die eerste spelende melding als "hier op afspelen gedrukt" — een
/// overname terug. De pc stopte dus de Shield, de Shield ging de Mac volgen, laadde diens stand, meldde zo zelf een
/// overname, enzovoort. En tijdens dat openen klonk het echt even: "komt op mac".
library;

import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart' show RepeatMode;
import 'package:debridmusic/verder_luisteren.dart';
import 'package:flutter_test/flutter_test.dart';

Track _t(String id) => Track(path: 'http://pc.invalid/stream/$id.flac', title: 'Nummer $id', artist: 'X', album: 'A');
final _bib = {for (final id in ['a', 'b', 'c', 'd']) id: _t(id)};

/// Een toestel zoals de echte speler laadt: tijdens het openen staat `playing` even aan en gaat er een melding uit, pas
/// daarna pauzeert hij (zo deed `PlayerStore.neemOver` het tot 3.9.779 bij `spelen: false`).
class _Toestel implements VerderBron {
  _Toestel(this.mijnId, this.huis);

  @override
  final String mijnId;
  final _Huis huis;
  late final VerderLuisteren v;

  bool speelt = false;
  List<String> rij = const [];
  int index = 0;
  int geladen = 0;

  String get trackId => rij.isEmpty ? '' : rij[index];

  @override
  bool get ikSpeel => speelt;
  @override
  Track? nummer(String id) => _bib[id];
  @override
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal() async => null;

  @override
  Future<void> speel(List<Track> r, int i, Duration positie,
      {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest}) async {
    geladen++;
    rij = [for (final t in r) t.title.substring(7)];
    index = i;
    speelt = true; // open(play: true)
    huis.meld(this); // _saveProgress(force: true)
    await Future<void>.delayed(Duration.zero);
    if (!spelen) {
      speelt = false; // if (!spelen && playing) pause()
      huis.meld(this);
    }
  }

  @override
  void pauzeer() {
    speelt = false;
    huis.meld(this);
  }
}

/// De pc in het klein: een melding wordt de gedeelde stand en gaat naar elk toestel; noemt ze een overname, dan stopt de
/// pc de bron met 'verplaatst' (server.dart `_bronVerplaatst`, `_stopBron`).
class _Huis {
  int nu = 1000000;
  final toestellen = <String, _Toestel>{};
  final overnames = <String>[];
  final _onderweg = <Map<String, dynamic>>[];

  _Toestel nieuw(String id) {
    final t = _Toestel(id, this);
    t.v = VerderLuisteren(t, klok: () => nu);
    toestellen[id] = t;
    return t;
  }

  void meld(_Toestel t) {
    final m = t.v.meldNu(speelt: t.speelt);
    final over = m.overname ?? '';
    if (over.isNotEmpty && over != t.mijnId) {
      overnames.add('$over → ${t.mijnId}');
      toestellen[over]?.v.isVerplaatst();
    }
    if (m.alleenZone || t.trackId.isEmpty) return;
    _onderweg.add({
      'trackId': t.trackId,
      'positionMs': 30000,
      'queue': t.rij,
      'index': t.index,
      'playing': t.speelt,
      'updatedAt': nu,
      'deviceId': t.mijnId,
      'deviceName': t.mijnId,
      if (over.isNotEmpty) 'overname': over,
    });
  }

  /// Elke stand naar elk toestel; tussen twee standen 7 s (het stilvenster na 'verplaatst' is 6 s, in zones.log lag er
  /// 10,6 s tussen twee rondes). Hoogstens [max] standen: een kring houdt nooit vanzelf op.
  Future<void> bezorg({int max = 40}) async {
    for (var n = 0; _onderweg.isNotEmpty && n < max; n++) {
      nu += 7000;
      final s = _onderweg.removeAt(0);
      for (final t in toestellen.values) {
        await t.v.opStand(s);
      }
    }
  }
}

void main() {
  late _Huis huis;
  late _Toestel ipad, shield, mac;

  setUp(() {
    huis = _Huis();
    ipad = huis.nieuw('ipad');
    shield = huis.nieuw('shield');
    mac = huis.nieuw('mac');
  });

  test('DE KERN (03-12): iPad → Shield terwijl de Mac de Shield nog volgde — de Shield blijft spelen, geen kring',
      () async {
    mac.v.volg('shield'); // van een eerdere dag, bewaard in verder_volgt.txt
    ipad
      ..rij = const ['a', 'b', 'c']
      ..index = 1
      ..speelt = true;
    huis.meld(ipad);
    await huis.bezorg();
    final standIpad = {
      'trackId': 'b', 'positionMs': 30000, 'queue': const ['a', 'b', 'c'], 'index': 1, 'playing': true,
      'updatedAt': huis.nu, 'deviceId': 'ipad', 'deviceName': 'iPad',
    };
    // Op de iPad "Speel op Tv in woonkamer": de Shield neemt over.
    expect(await shield.v.neemOverUit(standIpad), isTrue);
    await huis.bezorg();
    expect(huis.overnames, ['ipad → shield'], reason: 'één overname, en geen kring van "de bron stopt"');
    expect(shield.speelt, isTrue, reason: 'de Shield speelt — niet gestopt door de Mac die hem volgde');
    expect(mac.speelt, isFalse, reason: 'de Mac zet het alleen klaar: geen geluid op de Mac');
    expect(ipad.speelt, isFalse);
    expect(mac.geladen, 1, reason: 'de Mac volgt: de stand van de Shield staat er, gepauzeerd');
    expect(mac.trackId, 'b');
    expect(mac.v.volgt, 'shield');
    expect(ipad.v.volgt, 'shield');
  });

  test('het volgende nummer op de Shield: beide volgers laden het stil, de Shield speelt door', () async {
    mac.v.volg('shield');
    ipad.v.volg('shield');
    shield
      ..rij = const ['a', 'b', 'c']
      ..index = 1
      ..speelt = true;
    huis.meld(shield);
    await huis.bezorg();
    shield.index = 2;
    huis.meld(shield);
    await huis.bezorg();
    expect(huis.overnames, isEmpty);
    expect(shield.speelt, isTrue, reason: 'tot nu stopte de muziek bij elk nieuw nummer zodra iemand volgde');
    expect([ipad.trackId, mac.trackId], ['c', 'c']);
    expect([ipad.speelt, mac.speelt], [false, false]);
  });

  test('wél op afspelen drukken op de Mac is nog altijd terug overnemen: de Shield stopt', () async {
    mac.v.volg('shield');
    shield
      ..rij = const ['a', 'b', 'c']
      ..index = 1
      ..speelt = true;
    huis.meld(shield);
    await huis.bezorg();
    expect(mac.geladen, 1);
    huis.nu += 20000;
    mac.speelt = true; // Saber drukt op de Mac op afspelen.
    huis.meld(mac);
    await huis.bezorg();
    expect(huis.overnames, ['shield → mac']);
    expect(shield.speelt, isFalse);
    expect(mac.speelt, isTrue);
    expect(mac.v.volgt, isNull);
    expect(shield.v.volgt, 'mac');
  });

  test('volgt de Mac de Shield en neemt hij over van de pc, dan stopt de pc — niet de Shield', () async {
    final pc = huis.nieuw('pc');
    mac.v.volg('shield');
    pc
      ..rij = const ['a', 'b', 'c']
      ..index = 0
      ..speelt = true;
    huis.meld(pc);
    await huis.bezorg();
    final standPc = {
      'trackId': 'a', 'positionMs': 30000, 'queue': const ['a', 'b', 'c'], 'index': 0, 'playing': true,
      'updatedAt': huis.nu, 'deviceId': 'pc', 'deviceName': 'Pc',
    };
    expect(mac.v.aanbod?.toestel, 'pc', reason: 'de balk "Speelt op de pc"');
    // "Hier verder" op de Mac (of de pc stuurt het naar de Mac: dezelfde neemOverUit).
    expect(await mac.v.neemOverUit(standPc), isTrue);
    await huis.bezorg();
    expect(huis.overnames, ['pc → mac'], reason: 'de overname komt van de pc; de Shield speelde niets');
    expect(pc.speelt, isFalse, reason: 'anders speelt het op twee plaatsen');
    expect(mac.speelt, isTrue);
    expect(mac.v.volgt, isNull, reason: 'wie zelf overneemt, volgt niemand meer');
    expect(pc.v.volgt, 'mac');
  });

  test('een melding tijdens het klaarzetten: alleen voor de zonelijst, ook als de speler even "speelt" zegt', () async {
    final tijdens = <({String? overname, bool alleenZone})>[];
    final plekken = <Duration>[];
    late final VerderLuisteren v;
    final bron = _MeldTijdensLaden('mac2', tijdens, () => v);
    v = VerderLuisteren(bron, klok: () => huis.nu)
      ..volg('shield')
      ..zetPlek = ((t, p) => plekken.add(p));
    await v.opStand({
      'trackId': 'd', 'positionMs': 5000, 'queue': const ['d'], 'index': 0, 'playing': true,
      'updatedAt': huis.nu, 'deviceId': 'shield', 'deviceName': 'Shield',
    });
    expect(tijdens, [(overname: null, alleenZone: true)]);
    expect(v.volgt, 'shield');
    expect(plekken, isEmpty, reason: 'het even "spelen" tijdens het klaarzetten is geen druk op afspelen');
    // Twintig seconden later drukt Saber hier op afspelen: naar waar de Shield nu is.
    huis.nu += 20000;
    bron.speeltNu = true;
    v.spelerVeranderd();
    expect(plekken, [const Duration(seconds: 25)]);
    expect(v.meldNu(speelt: true), (overname: 'shield', alleenZone: false), reason: 'en dat is wél terug overnemen');
  });

  test('de speler opent bij klaarzetten echt gepauzeerd (play: false), zonder groepswekker', () {
    final p = File('lib/player.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final n = p.indexOf('  Future<void> neemOver(List<Track> rij, int index, Duration positie,');
    final neem = p.substring(n, p.indexOf('\n  }\n', n));
    expect(
        neem,
        contains('    final open = _openCurrent(spelen: spelen, vanaf: positie > const Duration(seconds: 1) ? positie : Duration.zero);\n'
            '    final mijn = _openTeller;\n    await open;\n'));
    // 12-12-2026: meteen op de plek openen; spoelen alleen nog als dat niet lukte.
    expect(neem, contains('      if (ernaast && (duration <= Duration.zero || positie < duration)) await _player.seek(positie);'));
    // 12-12-2026: een overname tijdens het klaarzetten — het einde van het klaarzetten pauzeerde haar.
    expect(neem, contains('    if (_openTeller != mijn) return;\n    if (!spelen && playing) await _player.pause();'));
    expect(neem, contains('      if (_openTeller != mijn) return;\n      // Normaal staat hij er al'));
    expect('if (_openTeller != mijn) return;'.allMatches(neem), hasLength(3));
    final o = p.indexOf('  Future<void> _openCurrent({bool spelen = true, Duration vanaf = Duration.zero}) async {');
    expect(o, greaterThan(0));
    final open = p.substring(o, p.indexOf('\n  }\n', o));
    expect(open, contains('    await _player.open(Media(bron, start: start), play: spelen && wacht <= Duration.zero);\n'));
    expect(open, contains('    final start = vanaf > Duration.zero && !Groeistroom.isAdres(bron) && (lengte == null || vanaf < lengte'));
    expect(open, startsWith('  Future<void> _openCurrent({bool spelen = true, Duration vanaf = Duration.zero}) async {\n    _openTeller++;\n'),
        reason: 'elk openen telt, vóór de eerste await');
    expect(open, contains('    if (spelen && wacht > Duration.zero) {\n'));
    expect(open, contains('      return _openCurrent(spelen: spelen);\n'), reason: 'ook als hij doorschuift (alleen hier)');
  });
}

/// Een bron die tijdens het laden (`speel`) zelf een melding vraagt, zoals `PlayerStore.onProgress` dat doet.
class _MeldTijdensLaden implements VerderBron {
  _MeldTijdensLaden(this.mijnId, this.tijdens, this.v);
  final List<({String? overname, bool alleenZone})> tijdens;
  final VerderLuisteren Function() v;

  @override
  final String mijnId;
  bool speeltNu = false;
  @override
  bool get ikSpeel => speeltNu;
  @override
  Track? nummer(String id) => _bib[id];
  @override
  Future<({Map<String, dynamic>? stand, Map<String, dynamic>? verzoek})?> haal() async => null;
  @override
  Future<void> speel(List<Track> r, int i, Duration positie,
      {required bool spelen, required bool shuffle, required RepeatMode herhaal, String? radioArtiest}) async {
    // Zoals de echte speler: even "speelt", en daarbij een melding en een seintje aan wie luistert.
    speeltNu = true;
    tijdens.add(v().meldNu(speelt: true));
    v().spelerVeranderd();
    speeltNu = spelen;
  }

  @override
  void pauzeer() {}
}
