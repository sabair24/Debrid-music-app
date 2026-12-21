// De veeg die op de pc de discografie van je hele bibliotheek klaarzet (discografie_veeg.dart; Saber, 21-12-2026: "dat laden
// van artiesten duurt toch altijd heel lang").
import 'package:debridmusic/discografie_veeg.dart';
import 'package:debridmusic/voorrang.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final nu = DateTime(2026, 12, 21, 12);

  DiscografieVeeg veeg(
    List<String> namen,
    Map<String, DateTime> bewaard,
    List<String> gebouwd, {
    bool Function(String)? lukt,
    bool Function()? bezig,
    List<Duration>? pauzes,
  }) =>
      DiscografieVeeg(
        artiesten: () => namen,
        bewaardOp: (n) async => bewaard[n],
        bouw: (n) async {
          gebouwd.add(n);
          return lukt?.call(n) ?? true;
        },
        bezig: bezig,
        nu: () => nu,
        wacht: (d) async => pauzes?.add(d),
      );

  test('DE KERN: eerst wie nog niets heeft, dan wie het langst niet ververst is; wie vers is, niet', () async {
    final gebouwd = <String>[];
    final r = await veeg(
      ['Vers', 'Oud', 'Nieuw', 'Heel oud'],
      {
        'Vers': nu.subtract(const Duration(days: 2)),
        'Oud': nu.subtract(const Duration(days: 9)),
        'Heel oud': nu.subtract(const Duration(days: 40)),
      },
      gebouwd,
    ).ronde();
    expect(gebouwd, ['Nieuw', 'Heel oud', 'Oud']);
    expect(r.gebouwd, 3);
    expect(r.nogTeDoen, 0);
  });

  test('zonder voorrang: wat je op een scherm opent, gaat voor', () async {
    final met = <bool>[];
    await metVoorrang(() => DiscografieVeeg(
          artiesten: () => ['A'],
          bewaardOp: (_) async => null,
          bouw: (_) async {
            met.add(heeftVoorrang);
            return true;
          },
          wacht: (_) async {},
        ).ronde());
    expect(met, [false]);
  });

  test('een pauze tussen twee artiesten, niet na de laatste', () async {
    final pauzes = <Duration>[];
    await veeg(['A', 'B', 'C'], const {}, [], pauzes: pauzes).ronde();
    expect(pauzes, hasLength(2));
    expect(pauzes.every((p) => p == const Duration(seconds: 20)), isTrue);
  });

  test('vijf keer na elkaar niets: de rest wacht op de volgende ronde', () async {
    final gebouwd = <String>[];
    final r = await veeg([for (var i = 0; i < 9; i++) 'A$i'], const {}, gebouwd, lukt: (_) => false).ronde();
    expect(gebouwd, hasLength(DiscografieVeeg.kOpgevenNa));
    expect(r.nogTeDoen, 9 - DiscografieVeeg.kOpgevenNa);
  });

  test('een keer mislukt telt niet door na een gelukte', () async {
    final gebouwd = <String>[];
    var n = 0;
    final r = await veeg([for (var i = 0; i < 12; i++) 'A$i'], const {}, gebouwd, lukt: (_) => ++n % 4 == 0).ronde();
    expect(gebouwd, hasLength(12));
    expect(r.gebouwd, 3);
  });

  test('stopt als de bibliotheek ingelezen wordt, en een tweede ronde tegelijk doet niets', () async {
    final gebouwd = <String>[];
    var bezig = false;
    final v = DiscografieVeeg(
      artiesten: () => ['A', 'B', 'C'],
      bewaardOp: (_) async => null,
      bouw: (n) async {
        gebouwd.add(n);
        bezig = true;
        return true;
      },
      bezig: () => bezig,
      wacht: (_) async {},
    );
    final eerste = v.ronde();
    final tweede = await v.ronde();
    expect(tweede.gebouwd, 0);
    final r = await eerste;
    expect(gebouwd, ['A']);
    expect(r.nogTeDoen, 2);
  });

  test('dezelfde naam in een andere schrijfwijze maar één keer', () async {
    final gebouwd = <String>[];
    await veeg(['Abba', 'ABBA', ''], const {}, gebouwd).ronde();
    expect(gebouwd, ['Abba']);
  });
}
