// Een grote AI-lijst gaat in stukken tegelijk (Saber, 31-12-2026: 300 nummers voor oudejaarsavond, "duurt echt wel lang?").
// Eén antwoord was na 8 minuten nog niet af, en dan brak de app het af.
import 'dart:convert';

import 'package:debridmusic/ai.dart';
import 'package:debridmusic/ai_lijst.dart';
import 'package:debridmusic/radiokeuze.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _plan({int aantal = 300, int minuten = 0, List<(String, String, int)>? stukken}) => {
      'naam': 'Oudejaarsnacht',
      'aantal': aantal,
      'minuten': minuten,
      'hoeken': [
        {'naam': 'Knallers', 'aandeel': 60},
        {'naam': 'Vlaams', 'aandeel': 40},
      ],
      'stukken': [
        for (final (h, w, n)
            in stukken ??
                [for (var i = 0; i < 10; i++) (i < 6 ? 'Knallers' : 'Vlaams', 'soort $i', 30)])
          {'hoek': h, 'wat': w, 'aantal': n}
      ],
    };

/// Hoeveel nummers en reserve een stuk vraagt, uit de vraag zelf.
(int, int) _gevraagd(String prompt) {
  final m = RegExp(r'"nummers": (\d+) nummers\. "reserve": nog (\d+)').firstMatch(prompt)!;
  return (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

Map<String, dynamic> _stuk(String wie, int n, int r) => {
      'nummers': [for (var i = 0; i < n; i++) {'artiest': '$wie artiest $i', 'titel': 'Lied $i', 'jaar': 1990}],
      'reserve': [for (var i = 0; i < r; i++) {'artiest': '$wie reserve $i', 'titel': 'Lied $i', 'jaar': 1990}],
    };

http.Response _antwoord(Object json, {String stop = 'end_turn'}) => http.Response.bytes(
    utf8.encode(jsonEncode({
      'content': [
        {'type': 'text', 'text': jsonEncode(json)}
      ],
      'stop_reason': stop,
      'usage': {'input_tokens': 100, 'output_tokens': 200},
    })),
    200);

typedef _Doe = Future<http.Response> Function(String prompt, int stuk, int keer);

/// Een nep-model: het eerste antwoord is het plan, elk stuk herkent hij aan "soort N".
({AiService ai, List<String> vragen, List<Duration> rust, int Function() tegelijk}) _model(Object plan, {_Doe? stuk, Object? klein}) {
  final vragen = <String>[], rust = <Duration>[], keren = <int, int>{};
  var nu = 0, meest = 0;
  final ai = AiService(() => 'sleutel', rust: (d) async => rust.add(d), client: MockClient((r) async {
    final prompt = ((jsonDecode(r.body) as Map)['messages'] as List).first['content'] as String;
    vragen.add(prompt);
    if (prompt.contains('alleen het PLAN')) return _antwoord(plan);
    if (!prompt.contains('Jij doet alleen dit stuk')) return _antwoord(klein!);
    nu++;
    if (nu > meest) meest = nu;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    nu--;
    final eigen = prompt.split('Jij doet alleen dit stuk:\n')[1].split('\n').first;
    final i = int.parse(RegExp(r'soort (\d+)').firstMatch(eigen)!.group(1)!);
    final keer = keren[i] = (keren[i] ?? 0) + 1;
    if (stuk != null) return stuk(prompt, i, keer);
    final (n, res) = _gevraagd(prompt);
    return _antwoord(_stuk('S$i', n, res));
  }));
  return (ai: ai, vragen: vragen, rust: rust, tegelijk: () => meest);
}

void main() {
  group('het plan', () {
    test('de stukken tellen op tot het aantal, wat de AI er ook van maakte', () {
      final p = leesAiLijstPlan(_plan(stukken: [('Knallers', 'a', 10), ('Knallers', 'b', 10), ('Vlaams', 'c', 20)]))!;
      expect(p.stukken.fold<int>(0, (a, s) => a + s.aantal), greaterThanOrEqualTo(300));
      expect(p.stukken.every((s) => s.aantal <= kAiLijstPerStuk && s.aantal > 0), isTrue);
      expect(p.stukken.fold<int>(0, (a, s) => a + s.reserve), greaterThanOrEqualTo(100));
    });

    test('een te groot stuk wordt verdeeld op beginletter, zonder gat en zonder overlap', () {
      final p = leesAiLijstPlan(_plan(aantal: 90, stukken: [('Knallers', 'jaren 80', 90)]))!;
      expect([for (final s in p.stukken) s.aantal], [30, 30, 30]);
      final grenzen = [for (final s in p.stukken) RegExp('met ([A-Z]) tot en met ([A-Z])').firstMatch(s.wat)!];
      expect(grenzen.first.group(1), 'A');
      expect(grenzen.last.group(2), 'Z');
      for (var i = 1; i < grenzen.length; i++) {
        expect(grenzen[i].group(1)!.codeUnitAt(0), grenzen[i - 1].group(2)!.codeUnitAt(0) + 1);
      }
      expect(p.stukken.every((s) => s.wat.startsWith('jaren 80')), isTrue);
    });

    test('zonder stukken worden het de hoeken; meer dan 300 wordt 300; geen plan is null', () {
      final p = leesAiLijstPlan({..._plan(aantal: 900), 'stukken': []})!;
      expect(p.aantal, 300);
      expect({for (final s in p.stukken) s.hoek}, {'Knallers', 'Vlaams'});
      expect(leesAiLijstPlan({'naam': 'x'}), isNull);
      expect(leesAiLijstPlan('onzin'), isNull);
    });
  });

  test('DE KERN: 300 nummers in tien stukken, hoogstens vijf tegelijk, en elk stuk kent de andere', () async {
    final m = _model(_plan(minuten: 1050));
    final regels = <String>[];
    final v = await m.ai.maakAiLijst('300 liedjes', eigen: ['ABBA — Waterloo'], smaak: ' SMAAK', spoor: regels.add);
    expect(v.nummers.length, 300);
    expect(v.reserve.length, 100);
    expect((v.naam, v.aantal, v.minuten, v.zin), ('Oudejaarsnacht', 300, 1050, '300 liedjes'));
    expect({for (final n in v.nummers) n.hoek}, {'Knallers', 'Vlaams'});
    expect(m.vragen.length, 11);
    expect(m.tegelijk(), kAiLijstTegelijk);
    final stuk = m.vragen[1];
    for (var i = 0; i < 10; i++) {
      expect(stuk, contains('soort $i'));
    }
    expect(stuk, contains('ABBA — Waterloo'));
    expect(stuk, contains('SMAAK'));
    expect(regels.single, allOf(contains('300 van 300'), contains('10 stukken')));
  });

  test('de stukken zijn dooreen geweven, met het begin van elk stuk vooraan', () async {
    final v = await _model(_plan()).ai.maakAiLijst('300 liedjes');
    expect({for (final n in v.nummers.take(10)) n.artiest.split(' ').first}, {for (var i = 0; i < 10; i++) 'S$i'});
    expect(v.nummers.take(10).every((n) => n.titel == 'Lied 0'), isTrue);
    expect(v.nummers.last.titel, 'Lied 29');
  });

  test('een kleine lijst blijft één antwoord, zoals vroeger', () async {
    final m = _model(_plan(aantal: 50, stukken: [('Knallers', 'soort 0', 50)]), klein: {
      'naam': 'Klein',
      'aantal': 50,
      'minuten': 0,
      'hoeken': [],
      'nummers': [for (var i = 0; i < 50; i++) {'artiest': 'K$i', 'titel': 'T', 'jaar': 1990, 'hoek': ''}],
      'reserve': [],
    });
    final v = await m.ai.maakAiLijst('50 liedjes');
    expect((v.naam, v.nummers.length, m.vragen.length), ('Klein', 50, 2));
  });

  test('dubbels tussen de stukken gaan eruit, en de reserve vult het gat', () async {
    final m = _model(_plan(), stuk: (p, i, _) async {
      final (n, r) = _gevraagd(p);
      final s = _stuk('S$i', n, r);
      (s['nummers'] as List)[3] = {'artiest': 'ABBA', 'titel': 'Waterloo', 'jaar': 1974};
      return _antwoord(s);
    });
    final v = await m.ai.maakAiLijst('300 liedjes');
    expect(v.nummers.where((n) => n.titel == 'Waterloo').length, 1);
    expect(v.nummers.length, 300);
    expect(v.reserve.length, 91);
  });

  test('nooit twee keer dezelfde artiest na elkaar als het anders kan', () async {
    // Twee stukken die op dezelfde plek dezelfde artiest kiezen, met een ander liedje.
    final m = _model(_plan(), stuk: (p, i, _) async {
      final (n, r) = _gevraagd(p);
      final s = _stuk('S$i', n, r);
      if (i < 2) (s['nummers'] as List)[4] = {'artiest': 'Queen', 'titel': 'Lied van $i', 'jaar': 1980};
      return _antwoord(s);
    });
    final v = await m.ai.maakAiLijst('300 liedjes');
    expect(v.nummers.where((n) => n.artiest == 'Queen').length, 2);
    for (var i = 1; i < v.nummers.length; i++) {
      expect(artiestSleutel(v.nummers[i].artiest), isNot(artiestSleutel(v.nummers[i - 1].artiest)));
    }
  });

  group('als het misgaat', () {
    test('te druk: even wachten en opnieuw, de lijst wordt toch heel', () async {
      final m = _model(_plan(), stuk: (p, i, keer) async {
        if (i == 2 && keer < 3) return http.Response('{}', 429);
        final (n, r) = _gevraagd(p);
        return _antwoord(_stuk('S$i', n, r));
      });
      expect((await m.ai.maakAiLijst('300 liedjes')).nummers.length, 300);
      expect(m.rust, const [Duration(seconds: 10), Duration(seconds: 20)]);
    });

    test('één stuk dat blijft mislukken kost alleen dat stuk, en krijgt precies één herkansing', () async {
      final m = _model(_plan(), stuk: (p, i, keer) async {
        if (i == 2) return http.Response('{}', 500);
        final (n, r) = _gevraagd(p);
        return _antwoord(_stuk('S$i', n, r));
      });
      final v = await m.ai.maakAiLijst('300 liedjes');
      // 270 van de andere stukken, en hun reserve van 90 vult aan tot 300.
      expect((v.nummers.length, v.reserve.length), (300, 60));
      expect(m.vragen.length, 1 + 9 + 2);
      expect(m.rust, isEmpty);
    });

    test('mislukt het meeste, dan hoor je waarom', () async {
      final m = _model(_plan(), stuk: (p, i, keer) async {
        if (i > 2) return http.Response('{"error":{"message":"kapot"}}', 500);
        final (n, r) = _gevraagd(p);
        return _antwoord(_stuk('S$i', n, r));
      });
      await expectLater(m.ai.maakAiLijst('300 liedjes'), throwsA(isA<AiFout>().having((e) => e.uitleg, 'reden', contains('500'))));
    });
  });
}
