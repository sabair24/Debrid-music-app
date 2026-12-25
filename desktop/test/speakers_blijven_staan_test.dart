/// Een speaker die één zoekronde niet antwoordt, blijft in de lijst staan.
///
/// **Gemeten op 24-12-2026.** De pc zoekt om de tien minuten naar speakers, en verving de lijst telkens door wie die ene
/// ronde antwoordde. Zo waren Hal, Kantoor en de Sonos Move elk vijf tot tien minuten weg uit de zones, terwijl ze gewoon
/// aan stonden (de Sonos Amp antwoordde op dat moment op een ping).
library;

import 'package:debridmusic/lan/cast_manager.dart';
import 'package:debridmusic/lan/catalog.dart';
import 'package:debridmusic/lan/upnp.dart';
import 'package:debridmusic/library.dart';
import 'package:flutter_test/flutter_test.dart';

Renderer _sonos(String naam, String host) =>
    Renderer(id: host, name: naam, host: host, avTransportUrl: 'http://$host/av', manufacturer: 'Sonos, Inc.', udn: naam);

Renderer _nest(String naam, String host, {int poort = 8009}) =>
    Renderer(id: 'cast-$naam', name: naam, host: host, avTransportUrl: 'cast://$host:$poort', manufacturer: 'Google');

class _Upnp extends UpnpControlPoint {
  List<Renderer> er = const [];
  @override
  Future<List<Renderer>> discover({Duration timeout = const Duration(seconds: 3)}) async => er;
  @override
  Future<List<({String leider, List<String> leden})>?> sonosGroepen(Renderer eender) async => const [];
}

void main() {
  final move = _sonos('Sonos Move', '192.168.0.188');
  final amp = _sonos('Sonos Amp', '192.168.0.240');
  final hal = _nest('Hal', '192.168.0.184');

  late _Upnp upnp;
  late List<Renderer> casts;
  late List<Renderer> kefs;
  late DateTime nu;
  late CastManager m;

  setUp(() {
    upnp = _Upnp()..er = [move, amp];
    casts = [hal];
    kefs = [];
    nu = DateTime(2026, 12, 25, 9);
    m = CastManager(
        catalog: LanCatalog(LibraryStore()),
        token: 't',
        port: 1,
        upnp: upnp,
        zoekKef: () async => kefs,
        zoekCast: () async => casts,
        zoekShields: () async => const [],
        klokUs: () => nu.microsecondsSinceEpoch);
  });

  Future<Set<String>> ronde({Duration na = const Duration(minutes: 10)}) async {
    nu = nu.add(na);
    await m.devices();
    return {for (final s in m.bekendeSpeakers) s.naam};
  }

  test('DE KERN: één gemiste ronde, en hij staat er nog', () async {
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal'});
    upnp.er = [amp];
    casts = [];
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal'});
    upnp.er = [move, amp];
    casts = [hal];
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal'});
    // En daarna telt een nieuwe misser weer vanaf nul.
    casts = [];
    expect(await ronde(), contains('Hal'));
  });

  test('twee rondes na elkaar niets: dan is hij weg', () async {
    await ronde();
    casts = [];
    await ronde();
    expect(await ronde(), {'Sonos Move', 'Sonos Amp'});
  });

  test('een paar keer snel de speakerlijst openen telt als één ronde', () async {
    await ronde();
    casts = [];
    for (var i = 0; i < 5; i++) {
      expect(await ronde(na: const Duration(seconds: 5)), contains('Hal'));
    }
    expect(await ronde(), isNot(contains('Hal')));
  });

  test('elke halve minuut gevraagd: de tijd telt vanaf de eerste gemiste ronde, dus ook dan gaat hij weg', () async {
    await ronde();
    casts = [];
    expect(await ronde(), contains('Hal'));
    expect(await ronde(na: const Duration(seconds: 40)), contains('Hal'));
    expect(await ronde(na: const Duration(seconds: 40)), isNot(contains('Hal')));
  });

  test('wie een nieuw adres kreeg, staat er met zijn nieuwe adres', () async {
    await ronde();
    casts = [_nest('Hal', '192.168.0.199')];
    await ronde();
    final d = await m.devices(refresh: false);
    expect([for (final x in d) if (x['name'] == 'Hal') x['host']], ['192.168.0.199']);
  });

  test('antwoordt een KEF even alleen via Cast, dan komt hij er geen tweede keer bij', () async {
    final kef = Renderer(id: 'kef-1', name: 'KEF LS50', host: '192.168.0.100', avTransportUrl: 'kef://192.168.0.100');
    final alsCast = _nest('KEF Cast', '192.168.0.100');
    kefs = [kef];
    casts = [hal, alsCast];
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal', 'KEF LS50'});
    kefs = [];
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal', 'KEF LS50'});
  });

  test('een groep uit Google Home woont op een van zijn leden, op een eigen poort: die staat er wel bij', () async {
    final kef = Renderer(id: 'kef-1', name: 'KEF LS50', host: '192.168.0.100', avTransportUrl: 'kef://192.168.0.100');
    kefs = [kef];
    casts = [hal, _nest('Beneden', '192.168.0.100', poort: 32187)];
    expect(await ronde(), {'Sonos Move', 'Sonos Amp', 'Hal', 'KEF LS50', 'Beneden'});
  });
}
