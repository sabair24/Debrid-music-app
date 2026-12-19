import 'package:debridmusic/artiestfoto.dart';
import 'package:debridmusic/beeldvorm.dart';
import 'package:flutter_test/flutter_test.dart';

/// De regels achter "Foto kiezen" (Saber, 19-12-2026): één vak met keuzes per artiest, en wat daar van overblijft als je
/// een nieuwe foto kiest, er een verwijdert of de app laat kiezen.
void main() {
  const a = 'https://voorbeeld.be/a.jpg', b = 'https://voorbeeld.be/b.jpg', c = 'https://voorbeeld.be/c.jpg';

  group('een nieuwe foto voor alles', () {
    final oud = {
      kSoortLiggend: a,
      kSoortStaand: b,
      'portrait': c,
      'logo': 'https://voorbeeld.be/logo.png',
      'kop_pc': '0.500,0.300,1.000',
      'kop_gsm': '0.500,0.300,1.200,500',
      kSoortKopRond: '0.500,0.300,1.000',
    };

    test('staat overal: geen aparte staande foto of portret meer', () {
      final n = metFoto(oud, 'https://x.be/nieuw.jpg');
      expect(n[kSoortLiggend], 'https://x.be/nieuw.jpg');
      expect(n.containsKey(kSoortStaand), isFalse);
      expect(n.containsKey('portrait'), isFalse);
      expect(rondAdres(n), 'https://x.be/nieuw.jpg');
    });

    test('een uitsnede hoort bij de foto waarvoor ze gemaakt is: de oude gaan weg, de nieuwe komen erin', () {
      final n = metFoto(oud, 'https://x.be/nieuw.jpg', koppen: {'kop_tv': '0.400,0.200,1.000'});
      expect(n['kop_tv'], '0.400,0.200,1.000');
      expect(n.keys.where((k) => k.startsWith('kop_')), ['kop_tv']);
    });

    test('dezelfde foto met een andere uitsnede laat de andere uitsneden staan', () {
      final n = metFoto({kSoortLiggend: a, 'kop_pc': '0.500,0.300,1.000', 'kop_tv': '0.1,0.1,1.000'}, a,
          koppen: {'kop_pc': '0.600,0.300,1.000'});
      expect(n['kop_pc'], '0.600,0.300,1.000');
      expect(n['kop_tv'], '0.1,0.1,1.000');
      expect(eerdereFotos(n), isEmpty);
    });

    test('het logo blijft, en wat je hebt gehad staat bij "eerder gekozen", nieuwste eerst', () {
      final n = metFoto(oud, 'https://x.be/nieuw.jpg');
      expect(n['logo'], 'https://voorbeeld.be/logo.png');
      expect(eerdereFotos(n), [a, b, c]);
    });

    test('hoogstens vijf, geen dubbele en nooit de foto die er nu staat', () {
      var v = <String, String>{};
      for (var i = 0; i < 9; i++) {
        v = metFoto(v, 'https://x.be/$i.jpg');
      }
      expect(eerdereFotos(v), [for (var i = 7; i >= 3; i--) 'https://x.be/$i.jpg']);
      v = metFoto(v, 'https://x.be/5.jpg');
      expect(eerdereFotos(v), ['https://x.be/8.jpg', 'https://x.be/7.jpg', 'https://x.be/6.jpg', 'https://x.be/4.jpg',
        'https://x.be/3.jpg']);
    });

    test('het oude vak zelf blijft zoals het was', () {
      final kopie = {...oud};
      metFoto(oud, a);
      expect(oud, kopie);
    });
  });

  group('een foto voor één plek', () {
    test('staand raakt alleen de staande foto en haar uitsneden', () {
      final n = metFoto({kSoortLiggend: a, 'kop_pc': '0.5,0.3,1.000', 'kop_gsm': '0.5,0.3,1.000', 'kop_staand': '0.5,0.3,1.000'}, b,
          plek: Fotoplek.staand);
      expect(n[kSoortLiggend], a);
      expect(n[kSoortStaand], b);
      expect(n['kop_pc'], isNotNull);
      expect(n.containsKey('kop_gsm'), isFalse);
      expect(n.containsKey('kop_staand'), isFalse);
      expect(rondAdres(n), a);
    });
    test('breed houdt op de gsm de foto die daar stond', () {
      final n = metFoto({kSoortLiggend: a}, b, plek: Fotoplek.breed);
      expect(n[kSoortLiggend], b);
      expect(n[kSoortStaand], a, reason: 'de gsm viel terug op de brede foto; die mag niet stil mee veranderen');
      expect(rondAdres(n), a);
    });
    test('rond', () {
      final n = metFoto({kSoortLiggend: a}, b, plek: Fotoplek.rond);
      expect(n[kSoortLiggend], a);
      expect(rondAdres(n), b);
    });
  });

  group('verwijderen', () {
    test('"andere foto": de volgende staat er, en deze komt nooit meer', () {
      final n = zonderFoto({kSoortLiggend: a, kSoortStaand: a, 'kop_pc': '0.5,0.3,1.000'}, weg: {a}, volgende: b);
      expect(n[kSoortLiggend], b);
      expect(n.containsKey(kSoortStaand), isFalse);
      expect(n.containsKey('kop_pc'), isFalse);
      expect(nooitMeer(n), {a});
      expect(heeftGeenFoto(n), isFalse);
      expect(eerdereFotos(n), [a], reason: 'terugdraaien kan via "Eerder gekozen"');
    });
    test('"geen foto": geen adres meer, en de app vult het niet zelf', () {
      final n = zonderFoto({kSoortLiggend: a, kSoortStaand: b, 'portrait': c, 'logo': 'l'}, weg: {a});
      expect(heeftGeenFoto(n), isTrue);
      expect(n[kSoortLiggend], isNull);
      expect(n[kSoortStaand], isNull);
      expect(n['portrait'], isNull);
      expect(n['logo'], 'l');
      expect(rondAdres(n), isNull);
    });
    test('wie een verwijderde foto zelf weer kiest, krijgt hem', () {
      final weg = zonderFoto({kSoortLiggend: a}, weg: {a});
      final n = metFoto(weg, a);
      expect(n[kSoortLiggend], a);
      expect(nooitMeer(n), isEmpty);
      expect(heeftGeenFoto(n), isFalse);
    });
    test('een foto die de app zelf vond (zonder keuze) kan ook weg', () {
      final n = zonderFoto(const {}, weg: {a}, volgende: b);
      expect(n[kSoortLiggend], b);
      expect(nooitMeer(n), {a});
    });
    test('hoogstens zestig onthouden', () {
      var v = <String, String>{};
      for (var i = 0; i < 80; i++) {
        v = zonderFoto(v, weg: {'https://x.be/$i.jpg'}, volgende: b);
      }
      expect(nooitMeer(v).length, 60);
      expect(nooitMeer(v), contains('https://x.be/79.jpg'));
    });
  });

  test('"laat de app kiezen" wist de keuze, maar niet wat nooit meer mag', () {
    final n = appKiest({...zonderFoto({kSoortLiggend: a}, weg: {a}, volgende: b), 'kop_pc': '0.5,0.3,1.000', 'logo': 'l'});
    expect(n[kSoortLiggend], isNull);
    expect(n['kop_pc'], isNull);
    expect(heeftGeenFoto(n), isFalse);
    expect(nooitMeer(n), {a});
    expect(n['logo'], 'l');
    expect(eerdereFotos(n), [b, a]);
  });

  group('een eigen foto', () {
    test('krijgt een adres op de pc, herkenbaar en van buiten toegestaan', () {
      final adres = eigenFotoAdres('a' * 40);
      expect(isEigenFoto(adres), isTrue);
      expect(isEigenFoto(a), isFalse);
      expect(isEigenFoto('https://pc.invalid/stream/x.flac'), isFalse);
      expect(isEigenFoto('https://pc.invalid/artiestfoto/../x.jpg'), isFalse);
    });
    test('de sleutel van een adres is vast', () {
      expect(fotoHash('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d');
    });
  });

  group('wat de pc van een toestel aanneemt', () {
    bool mag(String u) => u.startsWith('https://');
    test('alleen bekende soorten, en alleen adressen die mogen', () {
      final n = schoonVak({
        kSoortLiggend: a,
        kSoortStaand: 'http://192.168.0.1/cgi',
        'portrait': 12,
        'onzin': 'x',
        'kop_pc': '0.5,0.3,1',
        'kop_tv': 'rm -rf',
        kSoortGeenFoto: 'ja',
        kSoortEerder: '$b\nfile:///c:/x\n$c',
      }, mag: mag);
      expect(n, {kSoortLiggend: a, 'kop_pc': '0.500,0.300,1.000', kSoortEerder: '$b\n$c'});
    });
    test('een eigen foto mag, ook al is het geen adres op het internet', () {
      final eigen = eigenFotoAdres('b' * 40);
      expect(schoonVak({kSoortLiggend: eigen}, mag: (_) => false), {kSoortLiggend: eigen});
    });
    test('geen foto én een foto: de foto wint niet stil', () {
      expect(schoonVak({kSoortLiggend: a, kSoortGeenFoto: '1'}, mag: mag), {kSoortGeenFoto: '1'});
    });
  });

  test('alles wat bewaard wordt, reist ook mee naar een toestel', () {
    for (final s in [kSoortGeenFoto, kSoortNooitMeer, kSoortEerder, kSoortKopRond]) {
      expect(kArtSoorten, contains(s));
    }
  });
}
