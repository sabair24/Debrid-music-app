/// schud.log zegt waarom een nummer verlaten werd, als dat niet je eigen tik in de app was.
///
/// Saber, 30-11-2026, onderweg met de gsm: *"Daarnet skipte men song le Lien zomaar"*. Op de pc stond alleen
/// "Grégory Lemarchal — Le Lien: overgeslagen na 0:58 van 3:32"; de reden (een knop van de koptelefoon of de auto, een
/// nummer dat ophield, geen pc) stond alleen in speler.log op de telefoon, en die was onderweg niet te lezen.
library;

import 'dart:io';

import 'package:debridmusic/models.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/schudlog.dart';
import 'package:flutter_test/flutter_test.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  final bib = [
    for (var i = 0; i < 1000; i++) Track(path: '/m/$i.flac', title: 'Nummer $i', artist: 'Artiest $i', album: 'A'),
  ];
  late List<String> regels;
  late SchudLogboek log;

  setUp(() {
    regels = [];
    log = SchudLogboek(schrijf: regels.addAll, bibliotheek: () => 1000);
    log.geschud(bib, hoe: 'Shuffle alles', generatie: 1);
    regels.clear();
  });

  void voorbij(int plek, int sec, {String? waarom}) => log.voorbij(bib[plek],
      plek: plek,
      lengte: 1000,
      shuffle: true,
      generatie: 1,
      geluisterd: Duration(seconds: sec),
      duur: const Duration(minutes: 3, seconds: 32),
      waarom: waarom);

  test('DE KERN: met een reden staat die erachter; zonder (je eigen tik in de app) blijft de regel zoals hij was', () {
    voorbij(117, 58, waarom: kVerderMediaknop);
    voorbij(118, 2);
    expect(regels[0],
        endsWith('118/1000 Artiest 117 — Nummer 117: overgeslagen na 0:58 van 3:32 — knop buiten de app (koptelefoon, auto, '
            'vergrendelscherm of melding)'));
    expect(regels[1], endsWith('119/1000 Artiest 118 — Nummer 118: overgeslagen na 0:02 van 3:32'));
  });

  test('ook bij een nummer dat al meetelde: wie stopte er na 3:00 van 3:32?', () {
    voorbij(5, 180, waarom: 'het nummer hield op bij 3:00 van 3:32 — na 3 pogingen opgegeven');
    expect(regels.single, endsWith('gehoord 3:00 van 3:32 — het nummer hield op bij 3:00 van 3:32 — na 3 pogingen opgegeven'));
  });

  test('een reden hoort alleen bij de wissel die er binnen 15 s op volgt', () {
    final op = DateTime(2026, 11, 30, 11, 3, 55);
    final w = (reden: kVerderGeenPc, op: op);
    expect(redenBijWissel(w, op), kVerderGeenPc);
    expect(redenBijWissel(w, op.add(const Duration(seconds: 15))), kVerderGeenPc);
    expect(redenBijWissel(w, op.add(const Duration(seconds: 16))), isNull, reason: 'een latere tik van jou');
    expect(redenBijWissel(w, op.subtract(const Duration(seconds: 1))), isNull, reason: 'een klok die terugsprong');
    expect(redenBijWissel(null, op), isNull);
    expect(kVerderGeldig, const Duration(seconds: 15));
  });

  test('de speler zet de reden waar hij zelf doorgaat, en geeft hem één keer mee', () {
    final s = _bron('lib/player.dart');
    // Eén keer: meteen weg, ook als er geen vorig nummer was.
    expect(
        s,
        contains('    final vorig = _telNummer;\n    final w = _waaromVerder;\n    _waaromVerder = null;\n'
            '    final waarom = redenBijWissel(w, DateTime.now());\n'));
    expect(s, contains('          duur: _telDuur,\n          waarom: waarom,\n          zelf: _telZelf);'));
    // Geen pc: drie plekken, telkens vlak na de logregel.
    expect(
        "verderOmdat(kVerderGeenPc);".allMatches(s).length, 3);
    expect(
        RegExp(r"_log\?\.line\('NAAR HET VOLGENDE — dat staat al op de telefoon — \$\{t\.title\} sla ik over'\);\n +verderOmdat\(kVerderGeenPc\);")
            .allMatches(s)
            .length,
        3);
    // Een nummer dat ophield en opgegeven werd, en een download die niet verder kwam ([_opgegeven], vanuit _onCompleted).
    expect(s, contains('        if (_hervatpogingen >= _maxHervatpogingen) _opgegeven();'));
    expect(s, contains('      _opgegeven(groei: true);'));
    expect(
        s,
        contains("      _log?.line('OPGEGEVEN na \$_hervatpogingen pogingen — door naar het volgende');\n"
            "      verderOmdat('het nummer hield op bij \${_mmss(position)} van \${_mmss(duration)} — na \$_hervatpogingen pogingen opgegeven');"));
    expect(
        s,
        contains("      _log?.line('GROEISTROOM komt niet verder dan \${position.inSeconds} s — door naar het volgende');\n"
            "      verderOmdat('de download kwam niet verder dan \${_mmss(position)}');"));
  });

  test('een knop van buiten de app (koptelefoon, auto, vergrendelscherm, melding)', () {
    final n = _bron('lib/now_playing.dart');
    expect(
        n,
        contains('  Future<void> skipToNext() {\n'
            '    // Alleen de speler van dit toestel: volgt het een ander toestel (Volgbron), dan gaat de knop daarheen.\n'
            '    if (player case final PlayerStore p) p.verderOmdat(kVerderMediaknop);\n'
            '    return vanKant(Opdrachtkant.mediaknop, player.next);\n'));
  });
}
