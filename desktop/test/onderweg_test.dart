import 'package:debridmusic/onderweg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Saber, 17-12-2026: een tik op een nummer dat je nog niet hebt speelt meteen, en na 15 seconden als volgende.
class Wereld {
  var nu = DateTime(2026, 12, 17, 12);
  var speelt = true;
  var uitgespeeld = false;
  var keuzes = 0;
  late final o = Onderweg(nu: () => nu);

  Speelstand stand() => (speelt: speelt, uitgespeeld: uitgespeeld, keuzes: keuzes);
  OnderwegNummer tik(String titel, [TikKeuze k = TikKeuze.nu]) =>
      o.begin(titel: titel, artiest: '3T', keuze: k, stand: stand);
  void later(int s) => nu = nu.add(Duration(seconds: s));
}

void main() {
  late Wereld w;
  setUp(() => w = Wereld());
  tearDown(() {
    for (final n in w.o.wachtend) {
      w.o.weg(n);
    }
  });

  group('waar het terechtkomt', () {
    test('binnen 15 seconden: meteen; daarna onderbreekt het niets meer en komt het als volgende', () {
      final n = w.tik('I Need You');
      w.later(15);
      expect(n.landing, Landing.nu);
      w.later(1);
      expect(n.landing, Landing.hierna);
    });

    test('speelde er niets toen je tikte, dan begint het ook na een minuut gewoon', () {
      w.speelt = false;
      final n = w.tik('I Need You');
      w.later(60);
      expect(n.landing, Landing.nu);
    });

    test('was je wachtrij intussen uitgespeeld, dan ook', () {
      final n = w.tik('I Need You');
      w
        ..later(60)
        ..speelt = false
        ..uitgespeeld = true;
      expect(n.landing, Landing.nu);
    });

    test('zette je de muziek intussen zelf op pauze, dan begint er na 15 seconden niets uit zichzelf', () {
      final n = w.tik('I Need You');
      w
        ..later(60)
        ..speelt = false;
      expect(n.landing, Landing.hierna);
    });

    test('drukte je intussen op afspelen, dan telt die muziek ook', () {
      w.speelt = false;
      final n = w.tik('I Need You');
      w
        ..later(60)
        ..speelt = true;
      expect(n.landing, Landing.hierna);
    });

    test('de laatste tik wint: de vorige komt alleen in je bibliotheek', () {
      final a = w.tik('I Need You'), b = w.tik('Anything');
      expect(a.landing, Landing.bibliotheek);
      expect(b.landing, Landing.nu);
    });

    test('koos je zelf andere muziek, dan onderbreekt het die niet', () {
      final n = w.tik('I Need You');
      w.keuzes++;
      expect(n.landing, Landing.bibliotheek);
    });

    test('hierna en achteraan blijven wat ze zijn, en stoppen de vorige tik niet', () {
      final a = w.tik('I Need You');
      final b = w.tik('Anything', TikKeuze.hierna), c = w.tik('24/7', TikKeuze.achteraan);
      w
        ..later(60)
        ..keuzes = 3;
      expect(b.landing, Landing.hierna);
      expect(c.landing, Landing.achteraan);
      w.keuzes = 0;
      expect(a.landing, Landing.hierna, reason: 'nog altijd de laatste tik, alleen te laat');
    });

    test('wachtrij vervangen kies je zelf: dat blijft ook na 15 seconden zo', () {
      final n = w.tik('I Need You', TikKeuze.vervang);
      w.later(60);
      expect(n.landing, Landing.nu);
      w.keuzes++;
      expect(n.landing, Landing.bibliotheek);
    });

    test('nog eens tikken: de nieuwste keuze telt en het geduld begint opnieuw', () {
      final n = w.tik('I Need You', TikKeuze.achteraan);
      w.later(40);
      w.o.opnieuw(n, TikKeuze.nu);
      expect(n.landing, Landing.nu);
      w.later(16);
      expect(n.landing, Landing.hierna);
    });

    test('begint het te klinken, dan is dat geen "je koos iets anders"', () {
      final n = w.tik('I Need You');
      w.keuzes++;
      w.o.klinkt(n);
      expect(n.landing, Landing.nu);
    });
  });

  test('uitgespeeld: op het einde van het laatste nummer, niet bij een pauze', () {
    bool uit({bool nummer = true, bool speelt = false, bool volgend = false, int plek = 239, int duur = 240}) =>
        rijUitgespeeld(
            heeftNummer: nummer,
            speelt: speelt,
            heeftVolgend: volgend,
            plek: Duration(seconds: plek),
            duur: Duration(seconds: duur));
    expect(uit(), isTrue);
    expect(uit(plek: 100), isFalse, reason: 'gepauzeerd');
    expect(uit(volgend: true), isFalse, reason: 'er komt nog iets');
    expect(uit(speelt: true), isFalse);
    expect(uit(duur: 0, plek: 0), isFalse, reason: 'nog aan het openen');
    expect(uit(nummer: false, plek: 0, duur: 0), isTrue, reason: 'een zone die niets meer speelt');
  });

  group('de strook', () {
    test('het laatst aangetikte eerst; wat klinkt of gestopt is, staat er niet meer in', () {
      final a = w.tik('I Need You'), b = w.tik('Anything'), c = w.tik('24/7');
      expect([for (final n in w.o.wachtend) n.titel], ['24/7', 'Anything', 'I Need You']);
      w.o.klinkt(c);
      w.o.stop(b);
      expect(w.o.wachtend, [a]);
      w.o.weg(a);
      expect(w.o.wachtend, isEmpty);
    });

    test('Stop breekt het halen af, ook als je drukte voor het halen begon', () {
      var gestopt = 0;
      final a = w.tik('I Need You');
      w.o.zetStop(a, () => gestopt++);
      w.o
        ..stop(a)
        ..stop(a);
      expect(gestopt, 1);
      final b = w.tik('Anything');
      w.o.stop(b);
      w.o.zetStop(b, () => gestopt++);
      expect(gestopt, 2);
      expect(b.gestopt, isTrue);
    });

    test('de balk tekent per procent, niet bij elke melding', () {
      final n = w.tik('I Need You');
      var gemeld = 0;
      w.o.addListener(() => gemeld++);
      w.o
        ..zetDeel(n, .101)
        ..zetDeel(n, .105)
        ..zetDeel(n, .12);
      expect(gemeld, 2);
      expect(n.deel, .12);
    });

    testWidgets('na 15 seconden zegt hij het zelf', (t) async {
      final n = w.tik('I Need You');
      var gemeld = 0;
      w.o.addListener(() => gemeld++);
      expect(onderwegTekst(n.landing), 'komt eraan');
      w.later(16);
      await t.pump(const Duration(seconds: 16));
      expect(gemeld, 1);
      expect(onderwegTekst(n.landing), 'komt als volgende');
    });

    test('wat er staat', () {
      expect([for (final l in Landing.values) onderwegTekst(l)],
          ['komt eraan', 'komt als volgende', 'komt achteraan', 'komt in je bibliotheek']);
    });
  });
}
