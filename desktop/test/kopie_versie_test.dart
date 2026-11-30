// Van welke versie een kopie op dit toestel is, en wat er dan speelt (kopie_versie.dart).
//
// Saber, 30-11-2026, Trentemøller "Moan" op de gsm, thuis: "cd · FLAC 16/44.1 · op je gsm", terwijl hij twee keer de LP
// (24/96) als standaard koos. De kopie stond onder het nummer (de cd), maar was om 21:43 vervangen door de LP in
// cd-kwaliteit — en de speler speelde "bij een kopie het nummer zelf".
import 'dart:io';

import 'package:debridmusic/kopie_versie.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/nieuw_op_toestel.dart';
import 'package:flutter_test/flutter_test.dart';

const cd = 'http://pc.invalid/stream/31225947e92e78949d85072e.flac';
const lp = 'http://pc.invalid/stream/29c2a1c07ef6dbedb45e91ef.flac';

final cdTrack = Track(
    path: cd,
    title: 'Moan',
    artist: 'TRENTEMØLLER',
    album: 'The Last Resort',
    isFlac: true,
    sampleRate: 44100,
    bitsPerSample: 16,
    duration: const Duration(milliseconds: 350613));
final lpTrack = Track(
    path: lp,
    title: 'Moan',
    artist: 'TRENTEMØLLER',
    album: 'The Last Resort',
    isFlac: true,
    sampleRate: 96000,
    bitsPerSample: 24,
    duration: const Duration(milliseconds: 353460));
final handtekeningen = {cd: geluidVan(cdTrack), lp: geluidVan(lpTrack)};

void main() {
  group('versieVanKopie: wat er in de kopie zit', () {
    test('Moan: de kopie onder de cd draagt de handtekening van de LP → de LP', () {
      expect(versieVanKopie(geluid: geluidVan(lpTrack), anker: cd, gekozen: lp, handtekeningen: handtekeningen), lp);
      expect(versieVanKopie(geluid: geluidVan(lpTrack), anker: cd, gekozen: cd, handtekeningen: handtekeningen), lp,
          reason: 'ook als je daarna weer de cd kiest: de kopie blijft de LP');
    });

    test('een cd-kopie blijft de cd, ook als de LP gekozen is', () {
      expect(versieVanKopie(geluid: geluidVan(cdTrack), anker: cd, gekozen: lp, handtekeningen: handtekeningen), cd);
    });

    test('zonder handtekening (van vóór 02-11-2026): wat nu gekozen is, zoals de rest van de app aanneemt', () {
      expect(versieVanKopie(geluid: null, anker: cd, gekozen: lp, handtekeningen: handtekeningen), lp);
      expect(versieVanKopie(geluid: null, anker: cd, gekozen: cd, handtekeningen: handtekeningen), cd);
    });

    test('past er geen (de pc kreeg intussen een betere cd): het nummer zelf', () {
      expect(versieVanKopie(geluid: '44100/16/349000/flac', anker: cd, gekozen: lp, handtekeningen: handtekeningen), cd);
    });

    test('twee versies met dezelfde handtekening: de gekozen gaat voor', () {
      const remaster = 'http://pc.invalid/stream/remaster.flac';
      final dubbel = {cd: geluidVan(cdTrack), remaster: geluidVan(cdTrack)};
      expect(versieVanKopie(geluid: geluidVan(cdTrack), anker: cd, gekozen: remaster, handtekeningen: dubbel), remaster);
      expect(versieVanKopie(geluid: geluidVan(cdTrack), anker: cd, gekozen: cd, handtekeningen: dubbel), cd);
    });
  });

  group('speelPadHier: wat er speelt', () {
    test('DE KERN: thuis de gekozen versie van de pc, ook met een kopie op de gsm', () {
      expect(speelPadHier(gekozen: lp, kopieVan: cd, thuis: true), lp);
      expect(speelPadHier(gekozen: lp, kopieVan: lp, thuis: true), lp, reason: 'thuis het origineel, niet de kopie in cd-kwaliteit');
    });

    test('onderweg of zonder pc: de versie in de kopie, zodat ook het label klopt', () {
      expect(speelPadHier(gekozen: lp, kopieVan: cd, thuis: false), cd);
      expect(speelPadHier(gekozen: cd, kopieVan: lp, thuis: false), lp, reason: '"vinyl", niet "cd"');
    });

    test('zonder kopie: de gekozen versie', () {
      expect(speelPadHier(gekozen: lp, kopieVan: null, thuis: false), lp);
      expect(speelPadHier(gekozen: cd, kopieVan: null, thuis: true), cd);
    });
  });

  group('aangesloten', () {
    String bron(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

    test('main: de speler kiest via speelPadHier, en alleen de kopie die dit pad draagt speelt', () {
      final m = bron('lib/main.dart');
      expect(m, contains('    ..versieVoor = ((p) => speelPadHier(gekozen: library.speelPadVoor(p), kopieVan: kopieVan(p), thuis: pcThuis()))'));
      expect(m, contains('      final local = kopieVoor(path) ?? vooruit.localFor(path);\n'));
      expect(m, contains('    return kopieVan(anker) == pad ? offline.localFor(anker) : null;\n'));
      expect(m, contains('      geluid: offline.geluidVoor(anker),\n'));
      expect(m, contains('        if (t != null) for (final v in library.versiesVan(t)) v.track.path: geluidVan(v.track),\n'));
      expect(m, contains('        final g = kopieVoor(p) != null ? offline.grensVoor(library.ankerVoor(p)) : vooruit.grensVoor(p);\n'
          '        if (g == null || !pcThuis()) return false;\n'));
      expect(m, contains('  bool pcThuis() => !netStore.onderweg && library.remote != null && library.geenVerbinding == null;\n'));
    });

    test('de speler vraagt de kwaliteit van de kopie van wat er speelt', () {
      final p = bron('lib/player.dart');
      expect(p, contains('    final speelPad = _speelPad(path);\n    final url = mediaResolver(speelPad);\n'));
      expect(p, contains("kopieGrens?.call(speelPad));"));
    });
  });
}
