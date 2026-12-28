/// Vinyl even luid als cd en studio, zonder één piek af te ronden (Saber, 28-12-2026).
///
/// *"Vinyl hoogstens 2 dB luider, cd en studio wat minder zacht … ik wil geen verlies !! op de pieken."* En een album
/// blijft als geheel, behalve een plaat waar vinyl en cd of studio door elkaar staan: daar elk nummer apart. De gsm
/// blijft op Luider, en daar verandert niets.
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

  group('hoogstens 2 dB omhoog', () {
    test('DE KERN: vinyl met veel ruimte gaat 2 dB omhoog, cd en studio zo ver als nodig', () {
      const zacht = Luidheidsmeting(lufs: -20, piek: -8);
      expect(versterking(zacht, -14, maxOp: maxOphogingVoor(Luidheidsstand.normaal, vinyl: true)).db, 2);
      expect(versterking(zacht, -14, maxOp: maxOphogingVoor(Luidheidsstand.normaal, vinyl: false)).db, 6);
    });

    test('DE KERN: nooit een piek boven het plafond — Let a Boy Cry (−15,5, piek −0,75) blijft zoals hij is', () {
      final b = versterking(const Luidheidsmeting(lufs: -15.5, piek: -0.75), -14, maxOp: 2);
      expect(b.db, 0);
      for (var lufs = -30.0; lufs < -5; lufs += 0.7) {
        for (var piek = -12.0; piek < 4; piek += 0.3) {
          final g = versterking(Luidheidsmeting(lufs: lufs, piek: piek), -14, maxOp: 2).db;
          expect(g, lessThanOrEqualTo(2));
          if (g > 0) expect(piek + g, lessThanOrEqualTo(kPiekPlafond + 1e-9), reason: 'LUFS $lufs, piek $piek');
        }
      }
    });

    test('DE GRENS: op Luider (de gsm) verandert er niets', () {
      expect(maxOphogingVoor(Luidheidsstand.luid, vinyl: true), kMaxOphoging);
      final v = plaat([(-20, -8, Kopiesoort.vinyl), (-20, -8, Kopiesoort.vinyl), (-20, -8, Kopiesoort.vinyl)],
          stand: Luidheidsstand.luid);
      expect(v.first.db, closeTo(7, 1e-9), reason: 'tot de piek op −1 staat, zoals voorheen');
    });

    test('een hele plaat vinyl gaat als geheel, en ook hoogstens 2 dB', () {
      final v = plaat([(-19, -8, Kopiesoort.vinyl), (-20, -8, Kopiesoort.vinyl), (-21, -8, Kopiesoort.vinyl)]);
      expect([for (final b in v) b.alsAlbum], everyElement(isTrue));
      expect([for (final b in v) b.db], everyElement(closeTo(2, 1e-9)));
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

  test('DE KERN: de Shield krijgt mee dat het vinyl is, en houdt zich ook aan 2 dB', () {
    final a = t('vinyl', 1);
    zetLuidheidVoorTest(a, Gemeten(const Luidheidsmeting(lufs: -20, piek: -8)));
    zetSoort(a.path, Kopiesoort.vinyl);
    final o = zenderopgaveVoor(a, b: Bijstelling.nul)!;
    expect(o['v'], 1);
    const url = 'http://pc:47820/stream/x.flac?token=t';
    onthoudLuidheidVanZender({url: {...o, 'stand': 'normaal'}});
    final x = Track(path: url, title: 'x', artist: '', album: '');
    final b = bijstellingVoorNummer(x,
        rij: [x], plek: 0, opVolgorde: false, stand: Luidheidsstand.luid, albumGeheel: true, albumVan: (_) => null);
    expect(b.db, closeTo(2, 1e-9));
  });
}
