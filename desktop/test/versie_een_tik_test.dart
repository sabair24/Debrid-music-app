/// Eén tik op een versie is de keuze (Saber, 27-12-2026, Keep The Faith op "Dangerous" terwijl de tv iets anders
/// speelde: "Ik moet nu 2 keer bevoorbeeld voor LP kiezen voor het veranderd ?? echt onhandig").
///
/// Wie een zone of speaker bediende, kreeg bij elk nummer "speelt nu" te zien. De eerste tik ging dan als wissel naar
/// die zone (die iets anders speelde, dus er gebeurde niets), en pas een tweede ronde door het menu onthield de keuze.
library;

import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/lan/client.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart' show klinktNuVoor, toonVersies, versieMenu, wisselNaarVersie;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/speakers.dart' show SpeakerTarget;
import 'package:debridmusic/versies.dart';
import 'package:debridmusic/zone_lijst.dart';
import 'package:debridmusic/zone_speler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Track _t(String pad, String titel, {int bits = 16, int hz = 44100}) => Track(
    path: pad,
    title: titel,
    artist: 'Michael Jackson',
    album: 'Dangerous',
    isFlac: true,
    bitsPerSample: bits,
    sampleRate: hz);

final _faith = _t('pc/12', 'Keep The Faith');
final _faithVinyl = _t('pc/12v', 'Keep The Faith', bits: 24, hz: 192000);
final _heal = _t('pc/07', 'Heal The World');
final _healVinyl = _t('pc/07v', 'Heal The World', bits: 24, hz: 192000);
final _stuck = _t('pc/99', 'Stuck On You');

class _Pc extends RemoteClient {
  _Pc() : super(RemoteEndpoint(baseUrl: Uri.parse('http://192.168.0.2:47820'), token: 't'));
  final vragen = <String>[];
  @override
  Future<Map<String, dynamic>> ask(String path, Map<String, dynamic> body) async {
    vragen.add('$path ${body['actie']} ${body['trackId']} ${body['versieId']} ${body['bereik']}');
    return {'zin': 'Onthouden voor dit nummer: Vinyl · LP 1991 · 24/192'};
  }
}

class _Lib extends LibraryStore {
  _Lib(this.pc);
  final _Pc pc;

  /// Welke kopie de standaard is, per nummer.
  final standaard = <String, String>{'pc/12': 'pc/12', 'pc/07': 'pc/07'};
  @override
  RemoteClient? get remote => pc;
  @override
  bool get isRemote => true;
  @override
  Future<bool> loadRemote({bool quiet = false, bool naEen304 = false, bool vers = false}) async => true;
  @override
  String? gedeeldId(String path) => 'id-$path';
  @override
  String speelPadVoor(String pad) => standaard[pad] ?? pad;
  @override
  Album? albumForPath(String path) => Album('Dangerous', 'Michael Jackson', [_heal, _faith]);
  @override
  List<VersieInfo> versiesVan(Track t) {
    final v = {'pc/12': _faithVinyl, 'pc/07': _healVinyl}[t.path];
    if (v == null) return const [];
    return [
      VersieInfo(track: t, soort: Kopiesoort.cd, anker: true, standaard: standaard[t.path] == t.path),
      VersieInfo(track: v, soort: Kopiesoort.vinyl, persing: 'LP 1991', standaard: standaard[t.path] == v.path),
    ];
  }
}

class _Speler extends ChangeNotifier implements PlayerStore {
  final gewisseld = <String>[];
  @override
  Track? current = _stuck;
  @override
  String? speelPad;
  @override
  bool naarSpeaker = false;
  @override
  Future<bool> wisselVersie(VersieInfo naar, List<VersieInfo> lijst) async {
    gewisseld.add(naar.label);
    speelPad = naar.track.path;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Zone extends ChangeNotifier implements ZoneSpeler {
  _Zone(this.zoneId);
  @override
  final String zoneId;
  @override
  Track? current = _stuck;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Opstelling {
  _Opstelling(this.t);
  final WidgetTester t;
  final pc = _Pc();
  late final lib = _Lib(pc);
  final speler = _Speler();
  final opdrachten = <String>[];
  late final zones = ZoneLijst(hier: 'dev:mac');
  final tv = _Zone('dev:tv');
  late final gekozen = GekozenZone(lijst: zones, maak: (_) => tv, bewaar: (_) {});
  late BuildContext ctx;

  /// Wat de tv speelt, zoals de pc het doorgeeft.
  void tvSpeelt(Track nummer, {String versie = ''}) {
    tv.current = nummer;
    zones.zet({
      'nu': 1000,
      'zones': [
        ZoneStaat(
                id: 'dev:tv',
                soort: ZoneSoort.tv,
                naam: 'Tv in woonkamer',
                online: true,
                playing: true,
                trackId: 'id-${nummer.path}',
                versieId: versie)
            .toJson(),
      ],
    });
  }

  Future<void> bouw({bool opTv = false}) async {
    zones.stuur = (zone, op) async {
      opdrachten.add('$zone ${op['cmd']} ${op['trackId']} ${op['versieId']}');
      return null;
    };
    tvSpeelt(_stuck, versie: 'id-pc/99');
    if (opTv) gekozen.kies('dev:tv');
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LibraryStore>.value(value: lib),
        ChangeNotifierProvider<PlayerStore>.value(value: speler),
        ChangeNotifierProvider<ZoneLijst>.value(value: zones),
        ChangeNotifierProvider<GekozenZone>.value(value: gekozen),
        ChangeNotifierProvider<SpeakerTarget>(create: (_) => SpeakerTarget()),
      ],
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox.expand();
      }))),
    ));
  }

  List<String> menu(Track n) => [for (final b in versieMenu(ctx, n).blokken) for (final r in b) r.tekst];

  /// Eén keer het menu openen, en op de regel tikken die met [begin] begint.
  Future<void> kies(Track n, String begin) async {
    toonVersies(ctx, n);
    await t.pumpAndSettle();
    await t.tap(find.textContaining(RegExp('^${RegExp.escape(begin)}')).first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }
}

const _bewaard = '/api/versie kies id-pc/12 id-pc/12v nummer';

void main() {
  testWidgets('DE KERN: de tv speelt iets anders — één tik op Vinyl onthoudt het, niets naar de tv', (t) async {
    final o = _Opstelling(t);
    await o.bouw(opTv: true);
    expect(o.menu(_faith).where((r) => r.contains('speelt nu')), isEmpty, reason: 'de tv speelt Stuck On You');
    await o.kies(_faith, 'Vinyl');
    expect(o.pc.vragen, [_bewaard]);
    expect(o.opdrachten, isEmpty, reason: 'een wissel van dit nummer zegt de tv niets');
    await t.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('de tv speelt het nummer: één tik wisselt meteen én blijft zo', (t) async {
    final o = _Opstelling(t);
    await o.bouw(opTv: true);
    o.tvSpeelt(_faith, versie: 'id-pc/12');
    expect(o.menu(_faith).first, 'CD · 16/44.1 · speelt nu · standaard');
    await o.kies(_faith, 'Vinyl');
    expect(o.opdrachten, ['dev:tv versie id-pc/12 id-pc/12v']);
    expect(o.pc.vragen, [_bewaard]);
    await t.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('op dit toestel: één tik wisselt met de speler hier én blijft zo', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    o.speler.current = _faith;
    await o.kies(_faith, 'Vinyl');
    expect(o.speler.gewisseld, ['Vinyl · LP 1991 · 24/192']);
    expect(o.pc.vragen, [_bewaard]);
    await t.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('wat al klinkt maar nog geen standaard is (na vegen): één tik houdt het, zonder wissel', (t) async {
    final o = _Opstelling(t);
    await o.bouw();
    o.speler
      ..current = _faith
      ..speelPad = 'pc/12v';
    expect(o.menu(_faith)[1], 'Vinyl · LP 1991 · 24/192 · speelt nu');
    await o.kies(_faith, 'Vinyl');
    expect(o.speler.gewisseld, isEmpty);
    expect(o.pc.vragen, [_bewaard]);
    await t.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('de hele plaat: de melding biedt het aan, en het menu ook', (t) async {
    final o = _Opstelling(t);
    await o.bouw(opTv: true);
    expect(o.menu(_faith).where((r) => r.contains('hele plaat')), isEmpty, reason: 'er is nog niets gekozen');
    await o.kies(_faith, 'Vinyl');
    await t.pumpAndSettle();
    await t.tap(find.text('Voor de hele plaat'));
    await t.pump();
    expect(o.pc.vragen, [_bewaard, '/api/versie kies id-pc/12 id-pc/12v plaat']);
    await t.pumpAndSettle(const Duration(seconds: 10));

    o.lib.standaard['pc/12'] = 'pc/12v';
    expect(o.menu(_faith).last, 'Ook voor de hele plaat: Vinyl · LP 1991 · 24/192');
    o.lib.standaard['pc/07'] = 'pc/07v';
    expect(o.menu(_faith).where((r) => r.contains('hele plaat')), isEmpty, reason: 'elk nummer speelt al vinyl');
  });

  testWidgets('wat er op de tv klinkt, zegt de tv zelf: niet de laatste wissel van hier', (t) async {
    final o = _Opstelling(t);
    await o.bouw(opTv: true);
    o.tvSpeelt(_faith, versie: 'id-pc/12');
    expect(await wisselNaarVersie(o.ctx, _faith, o.lib.versiesVan(_faith).last), isNull);
    expect(klinktNuVoor(o.ctx, _faith), 'pc/12v', reason: 'meteen, nog voor de tv het meldt');
    o.tvSpeelt(_faith, versie: 'id-pc/12v');
    expect(klinktNuVoor(o.ctx, _faith), 'pc/12v');
    o.tvSpeelt(_stuck, versie: 'id-pc/99');
    expect(klinktNuVoor(o.ctx, _faith), 'pc/12', reason: 'het speelt niet meer: dan de standaard');
    o.tvSpeelt(_faith, versie: 'id-pc/12');
    expect(klinktNuVoor(o.ctx, _faith), 'pc/12', reason: 'later opnieuw, en nu speelt de tv de cd');
  });

  testWidgets('wisselen van een nummer dat daar niet speelt: een zin, geen opdracht', (t) async {
    final o = _Opstelling(t);
    await o.bouw(opTv: true);
    expect(await wisselNaarVersie(o.ctx, _faith, o.lib.versiesVan(_faith).last), 'Dit nummer speelt nu niet');
    expect(o.opdrachten, isEmpty);
  });
}
