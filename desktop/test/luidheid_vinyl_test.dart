/// Vinyl even luid als cd en studio, zonder één piek af te ronden (Saber, 28-12-2026).
///
/// *"Cd en studio wat minder zacht … ik wil geen verlies !! op de pieken"*, en over vinyl dat verder omhoog kan: *"zolang er
/// geen verlies is doe maar"*. Een album blijft als geheel, behalve een plaat waar vinyl en cd of studio door elkaar
/// staan: daar elk nummer apart. De gsm blijft op Luider, en daar verandert niets.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:debridmusic/kopiesoort.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/luidheid.dart';
import 'package:debridmusic/luidheid_keuze.dart' show luidheidUitleg;
import 'package:debridmusic/luidheid_winkel.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';

void main() {
  late Directory scratch;

  Track t(String naam, int no, {String album = 'Come Into My Life'}) => Track(
        path: '${scratch.path}/$naam.flac',
        title: naam,
        artist: 'Gala',
        album: album,
        trackNo: no,
        trackTotal: 3,
        duration: const Duration(seconds: 240),
        isFlac: true,
        sizeBytes: 5000 + no,
        addedMs: 1700000000000 + no,
        sampleRate: 44100,
        bitsPerSample: 16,
      );

  /// Een plaat van drie nummers met deze metingen en soorten, op volgorde gespeeld; geeft de bijstelling per nummer.
  List<Bijstelling> plaat(List<(double, double, Kopiesoort?)> nummers,
      {Luidheidsstand stand = Luidheidsstand.normaal}) {
    final bib = LibraryStore()
      ..rootPath = scratch.path
      ..configDirOverride = scratch.path;
    bib.tracks.addAll([for (var i = 0; i < nummers.length; i++) t('n$i', i + 1)]);
    bib.rebuildAlbums();
    for (var i = 0; i < nummers.length; i++) {
      zetLuidheidVoorTest(bib.tracks[i], Gemeten(Luidheidsmeting(lufs: nummers[i].$1, piek: nummers[i].$2)));
      zetSoort(bib.tracks[i].path, nummers[i].$3);
    }
    final album = bib.albumForPath(bib.tracks.first.path)!;
    return [
      for (var i = 0; i < nummers.length; i++)
        bijstellingVoorNummer(album.tracks[i],
            rij: album.tracks,
            plek: i,
            opVolgorde: true,
            stand: stand,
            albumGeheel: true,
            albumVan: bib.albumForPath),
    ];
  }

  setUp(() {
    resetLuidheidVoorTest();
    resetSoortenVoorToets();
    scratch = Directory.systemTemp.createTempSync('dm_luidvinyl_');
    setAppDirForTest(scratch.path);
  });
  tearDown(() {
    resetSoortenVoorToets();
    try {
      scratch.deleteSync(recursive: true);
    } on FileSystemException {/* een achtergebleven map is geen gezakte toets waard */}
  });

  group('omhoog zo ver als er ruimte is, en nooit verder', () {
    test('DE KERN: vinyl met veel ruimte komt op dezelfde hoogte uit als cd en studio', () {
      final v = plaat([(-20, -8, Kopiesoort.vinyl), (-20, -8, Kopiesoort.vinyl), (-20, -8, Kopiesoort.vinyl)]);
      expect([for (final b in v) b.db], everyElement(closeTo(6, 1e-9)));
      expect([for (final b in v) b.alsAlbum], everyElement(isTrue), reason: 'een hele plaat vinyl blijft een geheel');
    });

    test('DE KERN: nooit een piek boven het plafond — Let a Boy Cry (−15,5, piek −0,75) blijft zoals hij is', () {
      expect(versterking(const Luidheidsmeting(lufs: -15.5, piek: -0.75), -14).db, 0);
      expect(versterking(const Luidheidsmeting(lufs: -21.9, piek: -6.55), -14).db, closeTo(5.55, 1e-9));
      for (var lufs = -30.0; lufs < -5; lufs += 0.7) {
        for (var piek = -12.0; piek < 4; piek += 0.3) {
          final g = versterking(Luidheidsmeting(lufs: lufs, piek: piek), -14).db;
          if (g > 0) expect(piek + g, lessThanOrEqualTo(kPiekPlafond + 1e-9), reason: 'LUFS $lufs, piek $piek');
        }
      }
    });
  });

  group('een plaat met vinyl en cd of studio door elkaar', () {
    final gemengd = [(-15.5, -4.0, Kopiesoort.vinyl), (-9.0, -0.6, Kopiesoort.cd), (-11.0, -0.6, Kopiesoort.studio)];

    test('DE KERN: op volgorde gespeeld gaat elk nummer apart, en komen ze op dezelfde hoogte uit', () {
      final v = plaat(gemengd);
      expect([for (final b in v) b.alsAlbum], everyElement(isFalse));
      for (var i = 0; i < 3; i++) {
        expect(gemengd[i].$1 + v[i].db, closeTo(-14, 1e-9));
      }
      expect(v.first.gemengd, isTrue);
      expect(luidheidUitleg(v.first), contains('Vinyl en cd of studio door elkaar'));
    });

    test('een nummer zonder bekende soort telt als digitaal', () {
      final v = plaat([(-15.5, -4, Kopiesoort.vinyl), (-9, -0.6, null), (-11, -0.6, null)]);
      expect([for (final b in v) b.alsAlbum], everyElement(isFalse));
    });

    test('DE GRENS: cd en studio door elkaar, of alles onbekend, blijft een plaat als geheel', () {
      expect(plaat([(-9, -1, Kopiesoort.cd), (-11, -1, Kopiesoort.studio), (-10, -1, null)]).first.alsAlbum, isTrue);
      final v = plaat([(-9, -1, null), (-11, -1, null), (-10, -1, null)]);
      expect(v.first.alsAlbum, isTrue);
      expect(v.first.gemengd, isFalse);
    });

    test('DE GRENS: op Luider (de gsm) blijft ook die plaat een geheel', () {
      expect(plaat(gemengd, stand: Luidheidsstand.luid).first.alsAlbum, isTrue);
    });
  });

  test('DE KERN: thuis (pc en tv) gaat Luider één keer naar Gelijk; de gsm en een latere eigen keuze blijven', () {
    expect(luidheidThuis('luid', thuis: true, gedaan: false), 'normaal');
    expect(luidheidThuis('luid', thuis: true, gedaan: true), 'luid', reason: 'daarna kies je zelf');
    expect(luidheidThuis('luid', thuis: false, gedaan: false), 'luid', reason: 'de gsm, voor in de auto');
    expect(luidheidThuis('uit', thuis: true, gedaan: false), 'uit', reason: 'Uit is een bewuste keuze');
  });
}
