// "Foto kiezen" met de maat erbij, de scherpste eerst, en Wikipedia-foto's (Saber, 19-10-2026, na "de
// foto's zijn vaak niet scherp"). GEMETEN: 28 van zijn 29 gsm-foto's werden meer dan 2,5 keer
// opgerekt; Alabina's Discogs-foto is 339×510 en wordt 4,2 keer opgerekt.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:debridmusic/artiestfoto_bronnen.dart';
import 'package:debridmusic/artiestfoto_haler.dart';
import 'package:debridmusic/artiestfoto_kast.dart';
import 'package:debridmusic/fotomaat.dart';
import 'package:debridmusic/ui/kopfoto.dart';
import 'package:debridmusic/wikifotos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('scherpte op een gsm', () {
    test('de gemeten gevallen', () {
      expect(oprekOpGsm(339, 510), closeTo(4.25, .01), reason: 'Alabina, Discogs');
      expect(oprekOpGsm(1280, 720), closeTo(2.72, .01), reason: 'TheAudioDB-fanart in een staande kop');
      expect(oprekOpGsm(1000, 1000), closeTo(1.96, .01), reason: 'Deezer xl');
      expect(oprekOpGsm(1920, 2560), closeTo(.77, .01), reason: 'een Wikipedia-foto op 1920');
      expect(oprekOpGsm(0, 0), isNull);
    });

    test('DE KERN: de scherpste eerst, onbekend achteraan, verder de oude volgorde', () {
      final uit = scherpsteEerst(const [
        FotoKandidaat('discogs', 339, 510),
        FotoKandidaat('onbekend', 0, 0),
        FotoKandidaat('deezer', 1000, 1000),
        FotoKandidaat('wiki', 1920, 2560),
        FotoKandidaat('discogs2', 339, 510),
      ]);
      expect(uit.map((i) => i.adres), ['wiki', 'deezer', 'discogs', 'discogs2', 'onbekend']);
    });

    test('de bron onder de tegel', () {
      expect(fotoBron('https://i.discogs.com/x.jpeg'), 'Discogs');
      expect(fotoBron('https://r2.theaudiodb.com/images/media/artist/fanart/x.jpg'), 'TheAudioDB');
      expect(fotoBron('https://cdn-images.dzcdn.net/images/artist/x/1000x1000.jpg'), 'Deezer');
      expect(fotoBron('https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/X.jpg/1920px-X.jpg'), 'Wikipedia');
      expect(fotoBron('https://www.hln.be/foto.jpg'), 'hln.be', reason: 'een foto die je op Google vond');
      expect(fotoBron('https://pc.invalid/artiestfoto/ab.jpg'), 'Eigen foto');
    });
  });

  group('Wikipedia: wat Commons teruggeeft', () {
    Map<String, dynamic> pagina(String titel, String mime, int b, int h, {int? tb, int? th}) => {
          'title': titel,
          'imageinfo': [
            {
              'mime': mime,
              'width': b,
              'height': h,
              'url': 'https://upload.wikimedia.org/wikipedia/commons/a/ab/${titel.substring(5)}',
              if (tb != null) 'thumburl': 'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/x/1920px-x.jpg',
              if (tb != null) 'thumbwidth': tb,
              if (th != null) 'thumbheight': th,
              'extmetadata': {
                'Artist': {'value': '<a href="x">Arun</a>'},
                'LicenseShortName': {'value': 'CC BY-SA 4.0'},
              },
            }
          ],
        };

    test('DE KERN: de maat van wat de kop krijgt, een voorbeeld van 400, in de gevraagde volgorde', () {
      final info = {
        'query': {
          'pages': [
            pagina('File:B.jpg', 'image/jpeg', 4000, 5000, tb: 1920, th: 2400),
            pagina('File:A.jpg', 'image/jpeg', 3000, 2000, tb: 1920, th: 1280),
          ]
        }
      };
      final uit = portrettenUitInfo(info, ['File:A.jpg', 'File:B.jpg']);
      expect(uit.map((p) => p.bestand), ['File:A.jpg', 'File:B.jpg']);
      expect((uit.first.breedte, uit.first.hoogte), (1920, 1280), reason: 'de miniatuur, niet het origineel');
      expect(uit.first.voorbeeld, contains('/500px-'), reason: 'Wikimedia weigert 400 (gemeten 19-10-2026)');
      expect(uit.first.vermelding, 'Foto: Arun · CC BY-SA 4.0 · Wikimedia Commons');
    });

    test('een origineel smaller dan 1920 heeft geen miniatuur: dan het origineel', () {
      final uit = portrettenUitInfo({
        'query': {
          'pages': [pagina('File:Klein.jpg', 'image/jpeg', 900, 1200)]
        }
      }, ['File:Klein.jpg']);
      expect((uit.single.breedte, uit.single.hoogte), (900, 1200));
      expect(uit.single.url, endsWith('/Klein.jpg'));
    });

    test('geen svg, geen piepkleine, geen video', () {
      final uit = portrettenUitInfo({
        'query': {
          'pages': [
            pagina('File:Logo.svg', 'image/svg+xml', 2000, 2000),
            pagina('File:Duim.jpg', 'image/jpeg', 300, 400),
            pagina('File:Clip.webm', 'video/webm', 1920, 1080),
          ]
        }
      }, ['File:Logo.svg', 'File:Duim.jpg', 'File:Clip.webm']);
      expect(uit, isEmpty);
    });

    test('een Commons-categorie verzamelt meer dan foto\'s van de artiest', () {
      expect(geenPortret('File:Austria Vienna Michael Jackson concert ticket.png'), isTrue);
      expect(geenPortret('File:Collage of Walk of Fame.png'), isTrue);
      expect(geenPortret('File:Michael Jackson 1983 (3x4 cropped) (contrast).jpg'), isFalse);
      expect(geenPortret('File:32 Michael Jackson 1991 by Arun.jpg'), isFalse);
    });

    test('bewaard en teruggelezen', () {
      const p = WikiPortret(
          bestand: 'File:A.jpg', url: 'u', voorbeeld: 'v', breedte: 1920, hoogte: 1280, maker: 'M', licentie: 'L');
      final terug = WikiPortret.fromJson(p.toJson())!;
      expect((terug.bestand, terug.url, terug.voorbeeld, terug.breedte, terug.hoogte, terug.maker, terug.licentie),
          ('File:A.jpg', 'u', 'v', 1920, 1280, 'M', 'L'));
    });
  });

  test('aangesloten: "Foto kiezen" op de artiestpagina is het nieuwe venster, en haalt alle vier de bronnen', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('kiesArtiestFoto(context, widget.artist.name, logo: _art?.logoBytes)'));
    final bronnen = File('lib/artiestfoto_bronnen.dart').readAsStringSync();
    expect(bronnen, contains('WikiFotoService().portretten(artiest)'));
    expect(bronnen, contains('enr.deezerFotoAdres(artiest)'));
    expect(bronnen, contains('enr.artistArt(artiest)'));
    expect(bronnen, contains('DiscogsService(settings).artist(artiest)'));
  });

  // Saber, 19-12-2026: "de hero kop vooral van de artiestenpagina". De kop las elke foto op hoogstens 1920 breed in: een
  // liggende van 3840 × 2160 heette "Haarscherp" en werd op de gsm 1,8 keer opgerekt, op de Mac 1,5 keer.
  group('wat "Haarscherp" heet, is dat ook in de grote kop', () {
    const koppen = [
      ('pc 24 duim', Size(2560, 1000), 1.0, false),
      ('Mac', Size(1470, 640), 2.0, false),
      ('iPad liggend', Size(1194, 600), 2.0, false),
      ('iPad rechtop', Size(834, 700), 2.0, false),
      ('gsm', Size(411, 560), 3.5, true),
    ];
    for (final (b, h) in const [(3840, 2160), (6000, 4000), (3000, 3000), (2357, 2560), (2400, 3600)]) {
      for (final (naam, vak, dpr, smal) in koppen) {
        test('$b × $h op $naam', () {
          expect(fotoOordeel(b, h), FotoOordeel.haarscherp);
          // Wat dit toestel van de pc krijgt.
          final lang = fotoTrede(kopFotoLang(tv: false));
          final krimp = math.min(1.0, lang / math.max(b, h));
          final maat = Size(b * krimp, h * krimp);
          final grens = smal
              ? null
              : scherpteGrens(tot: kScherpTot, bron: maat, maat: maat, vak: vak.width, pixels: vak.width * dpr);
          final plek = KopFoto.plekVoor(
              vak: vak, maat: maat, blik: null, instelling: null, smal: smal, maxSchaal: grens);
          final nodig = plek.width * dpr, gelezen = math.min(decodeerBreedte(nodig).toDouble(), maat.width);
          expect(nodig / gelezen, lessThanOrEqualTo(1.26));
        });
      }
    }
  });
}
