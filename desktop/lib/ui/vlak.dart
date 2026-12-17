/// Eén oppervlak, overal hetzelfde.
///
/// **Waarom dit bestand er is.** Een telling: 94 vlakken in de app, negen met een schaduw, waarvan
/// vijf alleen bij muisaanwijzing. In rúst heeft dus vrijwel niets in deze app diepte — een kaart
/// ligt niet op de pagina, hij ís de pagina. En op een bijna zwarte achtergrond helpt "er een
/// zwarte schaduw onder zetten" ook maar half: zwart op zwart is niets.
///
/// Diepte moet daar uit het oppervlak zelf komen: een vulling die bovenaan lichter is dan onderaan
/// (zo vangt een vlak licht), plus een haarfijne lichte bovenrand, plus een schaduw die het optilt.
///
/// **De app bewijst dat zelf al.** `glassSurface` in `main.dart` is het enige element met echte
/// diepte, en het recept is precies dat — het eigen commentaar daar zegt: *"Laat er één van weg en
/// het wordt een grijze rechthoek met ronde hoeken."* Dit bestand maakt dat recept algemeen, met
/// dezelfde tv-uitweg die `glassSurface` al documenteert.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../meetronde.dart' show zonderVoorMeting;

import '../tv.dart';
import 'glas.dart';
import 'kleuren.dart';
import 'maten.dart';

/// Hoe ver iets van de achtergrond af ligt.
enum Niveau {
  /// Naar binnen: een zoekveld, een voortgangsbaan, de goot achter een lijst.
  verzonken,

  /// De gewone kaart, rij of paneel.
  paneel,

  /// Aangewezen, gemarkeerd, geopend, actief.
  hoog,

  /// Wat óver de app heen ligt: een menu, een blad, een dialoog.
  bovenop,
}

/// De kale kleur van een niveau, zonder verloop of rand.
Color kleurVan(Niveau niveau) => switch (niveau) {
      Niveau.verzonken => kVerzonken,
      Niveau.paneel => kPaneel,
      Niveau.hoog => kPaneelHoog,
      Niveau.bovenop => kBovenop,
    };

/// De schaduw die bij een niveau hoort als er niets anders gevraagd wordt.
List<BoxShadow> schaduwVan(Niveau niveau) => switch (niveau) {
      Niveau.verzonken => kGeenSchaduw,
      Niveau.paneel => kSchaduw1,
      Niveau.hoog => kSchaduw2,
      Niveau.bovenop => kSchaduw3,
    };

/// Het oppervlak van een paneel: verloop, rand, schaduw.
///
/// [plat] is de tv-uitweg, en hij staat er om dezelfde reden als in `glassSurface`: een verloop plus
/// twee schaduwlagen op élke tegel van een liggende rij kost beelden op de Tegra X1 van een Shield,
/// en van drie meter afstand is het verschil met een platte vulling er toch niet. Standaard volgt
/// hij [isTv]; een toets kan hem los zetten en hoeft daarvoor geen televisie te simuleren.
///
/// **De lichte bovenrand zit in het verloop en niet in de rand.** Flutter weigert een `Border` met
/// verschillende zijden zodra er een `borderRadius` bij staat ("A borderRadius can only be given for
/// a uniform Border") — dus is de eerste stop van het verloop een tikje wit in plaats van de
/// bovenzijde van de rand. Het oog ziet hetzelfde; het is alleen niet de plek waar je het zou zoeken.
BoxDecoration paneelDecoratie(
  Niveau niveau, {
  double radius = kHoek12,
  bool rand = true,
  List<BoxShadow>? schaduw,
  Color? rondom,
  bool? plat,
}) {
  final basis = kleurVan(niveau);
  final randkleur = rondom ?? (niveau == Niveau.verzonken ? kLijnZacht : kLijn);
  final border = rand ? Border.all(color: randkleur) : null;
  final hoeken = BorderRadius.circular(radius);

  if (plat ?? isTv) {
    return BoxDecoration(color: basis, borderRadius: hoeken, border: border);
  }

  // Verzonken loopt andersom: donkerder bovenaan is wat een gat een gat maakt.
  final omhoog = niveau == Niveau.verzonken;
  return BoxDecoration(
    borderRadius: hoeken,
    border: border,
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: omhoog
          ? [_meng(basis, Colors.black, .22), basis]
          : [_meng(basis, Colors.white, .045), basis, _meng(basis, Colors.black, .12)],
      stops: omhoog ? const [0, 1] : const [0, .55, 1],
    ),
    boxShadow: schaduw ?? schaduwVan(niveau),
  );
}

/// Zoals [paneelDecoratie], maar in een widget die zijn kind omvat en netjes afknipt.
class Vlak extends StatelessWidget {
  const Vlak({
    super.key,
    required this.child,
    this.niveau = Niveau.paneel,
    this.radius = kHoek12,
    this.vulling = const EdgeInsets.all(kRuimte12),
    this.rand = true,
    this.schaduw,
    this.plat,
  });

  final Widget child;
  final Niveau niveau;
  final double radius;
  final EdgeInsetsGeometry vulling;
  final bool rand;
  final List<BoxShadow>? schaduw;
  final bool? plat;

  @override
  Widget build(BuildContext context) => Container(
        padding: vulling,
        decoration: paneelDecoratie(
          niveau,
          radius: radius,
          rand: rand,
          schaduw: schaduw,
          plat: plat,
        ),
        child: child,
      );
}

Color _meng(Color onder, Color boven, double hoeveel) =>
    Color.lerp(onder, boven, hoeveel)!;

// ── De kleurwas ──────────────────────────────────────────────────────────────
//
// **Waarom dit hier staat en niet op de albumpagina.** De was is twee keer nodig — op de
// albumpagina en op het speelscherm — en het zijn precies de getallen die uit elkaar lopen zodra ze
// op twee plekken staan: er wordt er één bijgesteld naar aanleiding van één schermafbeelding, en
// dan tekent dezelfde plaat op twee schermen een andere kleur.

/// De TINT van een hoes, klaargemaakt om achter een scherm te leggen.
///
/// **Niet de donkerte van de hoes, alleen zijn tint.** Gemeten op de eigen platen: No Strings
/// Attached geeft rgb(197,73,45) en dat werkt meteen, maar Thriller geeft rgb(25,37,43) en Adele's
/// 25 geeft rgb(52,44,36). Zulke kleuren op een achtergrond van #07080C leggen verandert niets
/// zichtbaars — je krijgt zwart op zwart en het lijkt alsof de was stuk is, terwijl hij precies doet
/// wat er staat.
///
/// Daarom wordt de helderheid gelijkgetrokken en blijven alleen tint en verzadiging over. Dan wordt
/// Thrillers donkerblauw een zichtbaar blauw en Adele's bruin een zichtbaar bruin, en houdt élke
/// hoes dezelfde kracht. De verzadiging krijgt een ondergrens (anders blijft het grijzig) en een
/// bovengrens (anders schreeuwt een felle hoes de tekst weg).
///
/// Null in, null uit: een zwart-witte hoes hoort géén was te krijgen. Zie `dominantColour` — geen
/// was is beter dan een grijze.
Color? wasBasis(int? kleur) {
  if (kleur == null) return null;
  final hsl = HSLColor.fromColor(Color(kleur));
  return hsl.withLightness(.42).withSaturation(hsl.saturation.clamp(.32, .78)).toColor();
}

/// Het verloop dat achter een scherm gaat: de tint bovenaan, de gewone achtergrond onderaan.
///
/// De drie getallen zijn afgestemd op de grijstrap van ronde 1. Toen [kAchtergrond] van #0C0D12 naar
/// #07080C ging, werd de top van de was er absoluut donkerder van — vandaar .38 en niet .34. En de
/// staart mag lang: het einde landt nu op een donkerdere vloer, en dan is de plek waar hij ophoudt
/// eerder een RAND dan een overgang.
///
/// Onder de 78% is er niets meer van over, en dat is met opzet: daaronder staan tracklijsten en
/// grijze regels, en alles wat daar nog kleur draagt gaat van hun leesbaarheid af.
/// De hoes op de achtergrond van "Now playing" laten uitdoven naar onderen — ZONDER masker.
///
/// **Gemeten op 05-10-2026 op Sabers S26:** met een spelende plaat wachtte de tekendraad per beeld
/// gemiddeld 29 ms op de grafische chip (`QueuePresentKHR`), die op 99 % bezet stond, en haalde het
/// scherm bij Scatman's World 30 beelden per seconde. Het duurste dat hier per beeld gebeurde was een
/// `ShaderMask` over het hele scherm: die laat de chip eerst het hele scherm (3120×1440) apart tekenen
/// en dan pas maskeren en overvloeien — en Impeller onthoudt niets tussen twee beelden, dus elke tik
/// van de draaiende cd betaalde dat opnieuw.
///
/// Dit geeft hetzelfde beeld zonder tussenlaag: onder de hoes ligt de was ([kleurWas]); hierover komt
/// DIEZELFDE was terug, met een doorzichtigheid die van 0 op 20 % naar 1 op 72 % van de hoogte loopt
/// — precies de rampen van het oude masker. Uitgerekend: was·(1−α(1−a)) + hoes·α(1−a), en dat is
/// wat het masker deed met een hoes van dekking α.
LinearGradient hoesUitdoving(Color? basis) {
  final was = kleurWas(basis);
  Color op(double y) {
    if (was == null) return kAchtergrond;
    // De kleur van de was op hoogte y: lineair tussen zijn eigen stops.
    final s = was.stops!, c = was.colors;
    if (y <= s.first) return c.first;
    for (var i = 1; i < s.length; i++) {
      if (y <= s[i]) return Color.lerp(c[i - 1], c[i], (y - s[i - 1]) / (s[i] - s[i - 1]))!;
    }
    return c.last;
  }

  const van = .20, tot = .72;
  double a(double y) => y <= van ? 0 : (y >= tot ? 1 : (y - van) / (tot - van));
  const punten = [van, .34, .50, .62, tot, .78];
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: punten,
    colors: [for (final y in punten) op(y).withValues(alpha: a(y))],
  );
}

LinearGradient? kleurWas(Color? basis) {
  if (basis == null) return null;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: const [0, .34, .78],
    colors: [
      Color.lerp(kAchtergrond, basis, .38)!,
      Color.lerp(kAchtergrond, basis, .15)!,
      kAchtergrond,
    ],
  );
}

/// De kleur van de spelerbalk: de vloer met een ZWEEM van wat er speelt.
///
/// **Waarom een zweem en niet de was.** De balk staat permanent onderaan het scherm, over elke
/// pagina heen, en hij is de enige plek die zegt wat er speelt terwijl je iets anders doet. Hem de
/// volle was geven maakt hem een gekleurde balk die met elk nummer van kleur springt en die overal
/// aandacht trekt waar je juist niet kijkt. Een tiende is genoeg om te merken dat hij bij deze plaat
/// hoort, en te weinig om hem te laten schreeuwen.
///
/// Geen kleur betekent gewoon [kVerzonken] — dat is de vloer waar hij altijd op stond.
///
/// **Een kwart, sinds 16-10-2026.** Saber koos "minispeler en onderbalk kleuren sterker mee met de hoes
/// die speelt (nu 10 %)". Een tiende viel op een gsm weg tegen de zwarte vloer; een kwart zegt bij
/// welke plaat je bent zonder dat de balk een gekleurd blok wordt. De onderbalk krijgt dezelfde tint,
/// zodat speler en navigatie samen één vlak zijn.
///
/// **38 %, sinds 18-10-2026.** Saber koos "sterker, 35-40 %" bij het nieuwe glas: de balk kleurt
/// duidelijk mee met de plaat.
const double kBalkZweem = .38;

Color balkKleur(int? kleur) {
  final basis = wasBasis(kleur);
  return basis == null ? kVerzonken : Color.lerp(kVerzonken, basis, kBalkZweem)!;
}

/// De vastgezette balk boven een pagina — glas dat er alleen is als er iets onder doorschuift.
///
/// **Waarom hij bijna altijd niets tekent.** Hij tekende altijd: een half-dekkende tint over de was,
/// van boven tot onder, met een harde rand waar hij ophield. En omdat die tint een DONKERE kleur is
/// (de bovenkant van de was, zie [kleurWas]) werd de strook donkerder dan wat erboven en eronder
/// lag. Zo lag er een baan dwars over het scherm met een lijn aan de onderkant — precies wat er niet
/// mag zijn: van de bovenrand van het venster tot in de pagina hoort één doorlopend geheel te zijn.
///
/// Die baan had ook geen reden om er te zijn. Wat een vastgezette balk moet doen is verhinderen dat
/// je de lijst dwars door de knoppen heen leest, en zolang die lijst bovenaan staat schuift er niets
/// onder. Dus: bij stilstand niets, en het glas komt op naarmate je scrolt.
///
/// **En de onderrand lost op.** De vulling loopt naar volledig doorzichtig in plaats van halverwege
/// op te houden, zodat er ook opgekomen geen streep staat waar de balk eindigt. Wat de leesbaarheid
/// draagt is niet die vulling maar de vervaging: die maakt letters onleesbaar over de hele hoogte,
/// ook waar de kleur al weg is.
///
/// Op een televisie zonder vervaging, om dezelfde reden die overal in dit bestand staat: een
/// `BackdropFilter` is de enige laag die Flutter niet kan bewaren, en op een Tegra X1 is dat het
/// duurste wat er op het scherm staat. Daar dus een dichtere vulling in plaats van glas.
///
/// [op] loopt van 0 (niets) tot 1 (volledig glas).
///
/// **De vulling staat NAAST de vervaging en niet erin, en dat is geen stijlkwestie.**
///
/// Ze stond als kind ván de `BackdropFilter`. Op een pc werkte dat: je zag glas. Op een Android-
/// telefoon liep de albumbeschrijving kraakhelder dwars door de knoppen heen — geen wazigheid en
/// geen kleur. Dat "en geen kleur" is de aanwijzing: een vulling is een gewoon gekleurd vlak en
/// tekent altijd, tenzij hij niet getekend WORDT. Als kind van een vervaging die het toestel laat
/// vallen — en dat gebeurt op Android met een `BackdropFilter` binnen de clip van een scrollende
/// lijst — verdwijnt hij mee.
///
/// Naast elkaar in een `Stack` overleeft de kleur het dus als de vervaging sneuvelt. Wat je dan
/// overhoudt is minder mooi maar wel leesbaar, en dat is precies de goede kant om op te falen.
/// `StackFit.expand` erbij: een `DecoratedBox` zonder kind neemt bij losse randvoorwaarden de
/// KLEINSTE maat aan, en dat is nul — dezelfde stille manier om niets te tekenen.
///
/// [dicht] maakt het glas sterker, en dat is voor de telefoon. Op een pc is deze balk 64 punten hoog
/// boven een breed venster; er schuift per keer weinig onderdoor. Op een telefoon staat de tekst van
/// rand tot rand en is de balk het enige tussen zes witte pictogrammen en een lopende alinea.
///
/// [dichtTot]: tot waar (als deel van de hoogte) de kleur vol blijft voor hij oplost. Standaard twee
/// derde; de albumbalk op een tv loopt sinds 17-10-2026 onder het zwevende menu door en is daardoor
/// 131 punten hoog in plaats van 56, en dan loste hij op precies waar de terugpijl staat.
Widget balkGlas(Color tint, double op, {bool dicht = false, bool plat = false, double dichtTot = .66}) {
  // Helemaal niets, en niet "een doorzichtig vlak": een BackdropFilter met sigma 0 is nog steeds een
  // laag die de achtergrond leest, en dat is op een Shield het duurste wat er op het scherm staat.
  if (op <= .01) return const SizedBox.shrink();
  // Dichter sinds 16-10-2026 (Saber: "alles is veel te transparant", met Somati als voorbeeld): .88
  // en .80, waar het .78 en .62 was. En zonder vervaging dicht zoals op de tv — dan is de vulling het
  // enige wat de alinea eronder tegenhoudt.
  // Op een tv helemaal dicht, en dicht tot [dichtTot] in plaats van daar al 82 %: met 96 % bovenaan en
  // 79 % halverwege schemerde een witte regel ("2000 · 4 nummers") nog boven de capsule door (Shield,
  // 17-10-2026, na "de menubar is te transparant").
  final vol = isTv
      ? 1.0
      : plat || glasZonderVervaging
          ? .96
          : dicht
              ? .88
              : .80;
  final midden = isTv ? vol : vol * .82;
  // In een SizedBox.expand, en dat is de reparatie van een balk die er nooit was (Shield, 17-10-2026).
  // Als `flexibleSpace` van een vastgezette SliverAppBar krijgt dit LOSSE randvoorwaarden (gemeten:
  // 0 ≤ h ≤ 131), en een DecoratedBox zonder kind wordt dan 0 hoog — precies de valkuil die hieronder
  // bij de Stack al beschreven staat. Op de pc ging het goed omdat die Stack eromheen staat; op een tv,
  // een gsm en een iPad komt de vulling kaal terug, en daar liep de albumtekst door de balk heen.
  final vulling = SizedBox.expand(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // Drie stops: bijna de hele hoogte draagt de kleur, en pas het laatste stuk lost op. Recht
          // van vol naar nul zou de knoppen zelf al halverwege hun contrast afnemen.
          stops: [0, dichtTot, 1],
          colors: [
            tint.withValues(alpha: vol * op),
            tint.withValues(alpha: midden * op),
            tint.withValues(alpha: 0),
          ],
        ),
      ),
    ),
  );
  if (isTv) return vulling;
  // Op een telefoon (en op een televisie) alleen de vulling: geen laag die het scherm terugleest.
  //
  // Saber op 12-09-2026 over zijn telefoon: "album pagina heel traag (...) artist pagina scrollen
  // heel stroef niet vloeiend (...) cd draait niet meer vloeiend". De reden staat al uitgeschreven
  // bij `glassSurface` in `main.dart`: een BackdropFilter is de enige laag die Flutter niet mag
  // raster-cachen — hij leest de achtergrond terug en vervaagt hem opnieuw bij élke hertekening. En
  // [_MeeschuivendGlas] bouwt deze balk bij ELKE scrollstap opnieuw op.
  //
  // Het kost daar bijna niets aan uiterlijk: `dicht` zet de vulling op een telefoon al op 78 %
  // dekking, dus van wat eronder vervaagd werd kwam toch nauwelijks iets door.
  // En op elk toestel dat geen bureaublad is: zie [glasZonderVervaging] voor de meting op de iPad.
  if (plat || glasZonderVervaging) return vulling;
  // Pas als er echt iets onder doorschuift. De sterkte groeide hier mee met het scrollen
  // (24 of 30 × [op]), maar elk ander getal is een ander filter, en die worden niet samen
  // teruggelezen. Nu het gedeelde [glasMat], en alleen de kleur loopt mee.
  if (op < .2) return vulling;
  return Stack(
    fit: StackFit.expand,
    children: [
      // Eerst de vervaging, met een LEEG kind: hij hoeft niets te tekenen, alleen te vervagen wat
      // erachter langs schuift.
      ClipRect(
        child: BackdropFilter.grouped(filter: glasMat, child: const SizedBox.expand()),
      ),
      // En dan de kleur eroverheen, als eigen laag. Sneuvelt de vervaging op een toestel, dan staat
      // deze er nog steeds.
      vulling,
    ],
  );
}

// ── Glas voor knoppen ────────────────────────────────────────────────────────
//
// **Waarom hier en niet naast `glassSurface` in `main.dart`.** Dit is het bestand van de oppervlakken,
// en het deelt met [balkGlas] de les over de vulling naast de vervaging en de uitweg voor een
// televisie. Drie glasrecepten in drie bestanden is precies hoe hun getallen uit elkaar gaan lopen.

/// Wat het glas van een knop met de achtergrond doet: vervagen, en de lichte plekken eerst laten
/// uitlopen.
///
/// **Waarom `dilate` en geen lens.** Letterlijk "de achtergrond licht vervormd" (Saber, 11-09-2026)
/// is een lens: de achtergrond onder de knop een tikje vergroten met een `ImageFilter.matrix`. Maar
/// zo'n matrix vergroot de achtergrond zoals die in de scène ligt, en niet om het midden van de knop
/// — `BackdropFilterLayer` geeft hem geen eigen transformatie mee. Bij zes procent vergroting en een
/// knop op 650 punten schuift het beeld onder de ruit dan bijna veertig punten weg, en omdat die plek
/// bij elke scrollstap een andere is, drijft het mee. Niet gemeten; wel reden genoeg om het niet uit
/// te leveren voor een effect dat `dilate` zonder dat risico geeft.
///
/// `dilate` kent geen positie. Hij rekt elke pixel op naar de helderste in zijn straal: de lichte
/// plekken van de foto lopen uit vóór ze vervagen — wat glas met licht doet. En de vervaging is
/// scheef, 14 tegen 10: rond vervaagd leest als matglas, een veeg die meer opzij loopt dan omhoog als
/// een gebogen ruit.
///
/// **Waarom 14 en niet de 26 van `glassSurface`.** Die ruit ligt over een rustige strook. Deze knoppen
/// liggen over een foto waarvan er achter de knoppenrij nog maar een paar procent doorkomt, en sigma
/// 26 veegt over een pil van veertig punten élk detail weg dat kleiner is dan de pil zelf. Dan valt er
/// niets meer te vervormen en is het een duurdere manier om een grijs vlak te tekenen.
final ImageFilter glasVervorming = ImageFilter.compose(
  outer: ImageFilter.blur(sigmaX: 14, sigmaY: 10),
  inner: ImageFilter.dilate(radiusX: 2.5, radiusY: 2.5),
);

/// De ruit onder een [GlasKnop], zonder de knop: vervaging, vulling, rand en schaduw.
///
/// **Drie regels, en elk ervan faalt stil als je hem vergeet.**
/// * De vulling staat NAAST de vervaging, niet erin — de les van [balkGlas]. Laat een toestel de
///   vervaging vallen, dan gaat een vulling die er kind van is mee, en staat er een onleesbare knop.
/// * De schaduw valt alleen BUITEN de pil ([BlurStyle.outer]). Een gewone schaduw tekent ook ónder de
///   ruit, en dan vervaagt het glas een achtergrond die de schaduw al voor een kwart zwart gemaakt
///   heeft — precies wat het moest laten zien.
/// * [plat] is de uitweg voor een televisie, om de reden die bij [balkGlas] staat: geen vervaging, wel
///   meer dekking, met dezelfde ophogingen als `glassSurface` — anders lost de pil van drie meter
///   afstand op in het donker.
/// De donkere laag onder plat glas buiten de tv, zie [glasRuit]: de achtergrondkleur op 80 procent
/// (was 60 — "alles is veel te transparant", 16-10-2026).
const kGlasOnderlaag = Color(0xCC07080C);

/// De donkere laag onder VERVAAGD glas: 45 procent. Zonder lag het witte waas direct op de vervaagde
/// foto, en een witte pijl op een lichte hoes is dan een witte pijl op wit. Somati legt zijn witte
/// glans ook over een donkere grond.
const kGlasOnderlaagMat = Color(0x7307080C);

/// Op licht: wit glas. Dicht genoeg dat paarse letters er 4,5:1 halen, ook boven een donkere hoes.
const kGlasOnderlaagLicht = Color(0xC7FFFFFF);

/// Hoe licht het is onder de glasknoppen hier (0 = zwart, 1 = wit; de sRGB-helderheid van de grond).
///
/// Zet een scherm met een lichte grond onder zijn knoppen: dan wordt de donkere onderlaag van elke
/// [GlasKnop] daar dichter ([glasOnderlaagVoor]), zodat witte letters 4,5:1 houden (Saber, 18-10-2026:
/// "automatisch dichter boven licht"). Zonder staat er het donkerste wat de app nu heeft: de kop van
/// een albumpagina, waar zelfs boven een witte hoes 70 % donkering ligt ([kGrondDonkereKop]).
class KnopGrond extends InheritedWidget {
  const KnopGrond({super.key, required this.helderheid, required super.child});
  final double helderheid;

  static double van(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KnopGrond>()?.helderheid ??
      (Thema.licht ? kGrondLichteKop : kGrondDonkereKop);

  @override
  bool updateShouldNotify(KnopGrond oud) => oud.helderheid != helderheid;
}

/// De helderheid onder de knoppen van een albumkop in het slechtste geval: een witte hoes onder de
/// donkering van [HoesAchtergrond] (70 % #07080C): 0,30 + 0,70 x 0,03.
const double kGrondDonkereKop = .321;

/// Hetzelfde op licht: een witte hoes onder de waas van gebroken wit (70 % #F3EFE7): 0,30 + 0,70 x 0,94.
/// Daar wordt de onderlaag van een glasknop dus zo dicht als hij kan ([glasOnderlaagVoor]).
const double kGrondLichteKop = .958;

/// De dekking van de donkere onderlaag onder vervaagd glas, voor een grond van [helderheid]: 45 % op een
/// donkere grond (zoals altijd), oplopend tot 82 % boven wit.
double glasOnderlaagVoor(double helderheid) {
  final t = ((helderheid - .35) / .40).clamp(0.0, 1.0);
  return .45 + (.82 - .45) * t;
}

/// Het contrast van witte letters op een glasknop boven een grond van [helderheid], in het slechtste
/// punt van de knop (bovenaan, waar het witte waas 30 % is). Zuiver, voor de toets: in sRGB gemengd,
/// zoals Flutter mengt, en dan de WCAG-formule.
double glasKnopContrast(double helderheid, {double? onderlaag}) {
  final a = onderlaag ?? glasOnderlaagVoor(helderheid);
  const zwart = 0x0C / 255;
  const waas = .30;
  final c1 = helderheid * (1 - a) + zwart * a;
  final c2 = c1 * (1 - waas) + waas;
  double lineair(double c) => c <= .04045 ? c / 12.92 : math.pow((c + .055) / 1.055, 2.4).toDouble();
  final l = lineair(c2);
  return 1.05 / (l + .05);
}

Widget glasRuit({bool? plat, bool lens = false}) {
  // Volgt de stand van het glas: verandert die (de bewaker in ui/glas.dart), dan tekent de ruit
  // meteen opnieuw, en niet pas bij de volgende opbouw van zijn pagina.
  return AnimatedBuilder(
    animation: Listenable.merge([GlasKwaliteit.stand, GlasKwaliteit.bovenop]),
    // Ligt er een glazen menu of blad over, dan is deze ruit dicht: nooit glas op glas.
    builder: (_, __) => _glasRuit(plat: GlasKwaliteit.bovenop.value > 0 ? true : plat, lens: lens),
  );
}

Widget _glasRuit({bool? plat, required bool lens}) {
  // Zonder vervaging op een tv, of als de bewaker het glas plat zette. Sinds 16-10-2026 wél op een
  // gsm en een iPad: alle ruiten delen nu één vervaging ([glasMat] onder één `BackdropGroup`), waar
  // het er tien tot veertien waren. Zie [glasZonderVervaging].
  final tv = (plat ?? isTv) || glasZonderVervaging;
  const hoek = BorderRadius.all(Radius.circular(kHoekRond));
  final vulling = DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: hoek,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        // Drie stops en niet twee, om de reden die bij de actieve navigatiepil staat: een
        // `BoxDecoration` met een `borderRadius` eist een gelijke rand rondom, dus de lichte bovenzijde
        // — waar glas het licht vangt — moet uit het verloop komen. De getallen zijn die van die pil,
        // een tikje terug: dáár ligt glas op glas dat zelf al licht geeft.
        stops: const [0, .10, 1],
        colors: [
          Colors.white.withValues(alpha: tv ? .355 : .30),
          Colors.white.withValues(alpha: tv ? .20 : .17),
          Colors.white.withValues(alpha: tv ? .10 : .07),
        ],
      ),
      // Op licht een donker haarrandje: een wit randje op wit glas is er niet.
      border: Border.all(
          color: Thema.licht ? Colors.black.withValues(alpha: .10) : Colors.white.withValues(alpha: tv ? .32 : .20)),
    ),
  );
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: hoek,
      boxShadow: [
        BoxShadow(
          color: Thema.licht ? const Color(0x24000000) : const Color(0x47000000),
          blurRadius: 10,
          offset: const Offset(0, 3),
          blurStyle: BlurStyle.outer,
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: hoek,
      child: tv
          ? (isTv
              ? vulling
              // Op een gsm en een iPad doet de onderlaag wat de vervaging deed: wat eronder door
              // schuift onleesbaar maken. Met alleen het witte waas las je "Tracklijst opnieuw
              // ophalen" dwars door de ronde knoppen heen (gsm, 11-10-2026). De tv blijft zoals hij
              // goedgekeurd is: daar schuift niets onder een knop door.
              : Stack(
                  fit: StackFit.expand,
                  children: [ColoredBox(color: Thema.licht ? kGlasOnderlaagLicht : kGlasOnderlaag), vulling],
                ))
          : Stack(
              fit: StackFit.expand,
              children: [
                // Eerst de vervaging, met een LEEG kind: zij hoeft niets te tekenen, alleen te
                // vervormen wat erachter ligt. Gegroepeerd en met het gedeelde filter: zie [glasMat].
                BackdropFilter.grouped(filter: glasMat, child: const SizedBox.expand()),
                // De lensrand, alleen als vloeibaar glas en alleen voor een ruit die stil staat.
                if (lens && GlasKwaliteit.stand.value == GlasStand.vloeibaar) const GlasLens(hoek: kHoekRond),
                // Dichter boven een lichte grond ([KnopGrond]); op een donkere 45 %, zoals altijd.
                Builder(
                  builder: (context) {
                    // Op licht wit glas met paarse letters (Saber, gsm, 18-10-2026: "zwarte buttons vind
                    // ik niet mooi"). Op licht is ook de grond licht, dus de donkere onderlaag die hier
                    // witte letters leesbaar hield, hoeft niet meer.
                    if (Thema.licht) return const ColoredBox(color: kGlasOnderlaagLicht);
                    final a = glasOnderlaagVoor(KnopGrond.van(context));
                    return ColoredBox(
                        color: a <= .4501 ? kGlasOnderlaagMat : kGlasOnderlaagMat.withValues(alpha: a));
                  },
                ),
                vulling,
                const GlasKorrelLaag(),
                const RepaintBoundary(child: GlasGlans(vorm: hoek)),
              ],
            ),
    ),
  );
}

/// Een knop van glas: de achtergrond vervaagd en licht vervormd, een lichte bovenrand, een haarfijne
/// rand, en een schaduw die hem van de foto tilt.
///
/// **De knop zelf blijft een `FilledButton` — of een `IconButton` voor [GlasKnop.rond].** Doorzichtig,
/// boven de ruit. Een eigen knop op `Pressable` zou de focusring kwijtraken die `_focusOutline` via
/// het thema op elke knop van dit soort zet, en daarmee ook de inkt, het toetsenbord en de
/// uitgeschakelde stand.
///
/// **En hij staat BUITEN de afknipping van de ruit.** Flutter tekent een focusring op de rand van de
/// knopvorm, voor de helft erbuiten; een afknipping op diezelfde rand halveert hem. Met een
/// afstandsbediening is die ring het enige dat zegt waar je staat.
///
/// **Even groot als zijn ruit, overal.** Op een telefoon en een iPad maakt Flutter een knop van 40
/// punten 48 hoog om hem raakbaar te houden, maar tekent hij zijn inkt op 40 — en dan licht er bij
/// aanwijzen een kleinere pil op binnen een grotere. Dus een vaste 44, zonder die opvulling: het
/// kleinste wat Apple een vinger laat raken, en ruit en knop vallen samen.
/// Hoe lang een ingedrukte glasknop minstens ingedrukt blijft ogen.
///
/// Saber, 16-10-2026: *"Ik zie nooit welke knop Ik intik, is niet duidelijk."* Een vlugge tik duurt
/// 40 tot 80 ms van neer tot los, en de standaardoplichting van Material is boven glas bijna
/// onzichtbaar. Zo lang blijft de knop dus ingeveerd en opgelicht, ook als de vinger al weg is.
const kKnopIngedrukt = Duration(milliseconds: 110);

/// Hoe ver een ingedrukte glasknop inveert, en hoe sterk hij oplicht.
const double kKnopVeer = .94;
const double kKnopLicht = .10;

/// De lichtvlek die vanaf de vinger door de knop uitwaaiert (Saber, 18-10-2026, zoals iOS 26): hoe
/// lang hij loopt en hoe fel hij begint.
const kKnopVlekDuur = Duration(milliseconds: 520);
const double kKnopVlekLicht = .42;

class GlasKnop extends StatefulWidget {
  const GlasKnop({
    super.key,
    required this.icoon,
    required String this.label,
    required this.onPressed,
    this.autofocus = false,
    this.kleur,
  })  : tooltip = null,
        teken = null,
        _rond = false;

  /// Alleen een pictogram, in een rond stukje glas: de terugpijl boven een foto.
  const GlasKnop.rond({
    super.key,
    required this.icoon,
    required this.onPressed,
    this.tooltip,
    this.teken,
    this.autofocus = false,
  })  : label = null,
        kleur = null,
        _rond = true;

  final IconData icoon;
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;

  /// Waar de markering landt als de pagina op een televisie opent — zie Afspelen op de albumpagina.
  final bool autofocus;

  /// De kleur van letters en teken, voor een knop waarvan de STAND een kleur is: "Offline bewaren"
  /// is rood als het mislukte en turkoois als alles er staat. De ruit blijft voor elke knop dezelfde.
  final Color? kleur;

  /// Iets anders dan een pictogram in het rondje, zoals een draaiend wieltje terwijl er gewerkt wordt.
  final Widget? teken;

  final bool _rond;

  @override
  State<GlasKnop> createState() => _GlasKnopState();
}

class _GlasKnopState extends State<GlasKnop> {
  bool _in = false;

  /// Heeft hij de selectie van de afstandsbediening? Op een tv worden letters en pictogram dan paars
  /// (Saber, 16-10-2026: "paars gekleurde tekst, geen rand, glass look").
  bool _focus = false;

  void _opFocus(bool f) {
    if (mounted && f != _focus) setState(() => _focus = f);
  }

  void _zet(bool v) {
    if (mounted && v != _in) setState(() => _in = v);
  }

  /// Waar de vinger neerkwam, en de hoeveelste keer: elke tik start de lichtvlek opnieuw.
  Offset? _plek;
  int _tik = 0;

  /// Loopt vanaf het neerdrukken [kKnopIngedrukt] lang; zolang hij loopt, blijft de knop ingedrukt
  /// ogen, ook als de vinger al los is.
  ///
  /// **Een klok en geen wandklok.** Eerst werd hier `DateTime.now()` bij het neerdrukken onthouden en
  /// bij het loslaten afgetrokken. Op de bouwstraat (16-10-2026) zat er tussen die twee in een toets
  /// echt meer dan 110 ms, terwijl de toets maar 30 ms liet verstrijken: de knop schoot te vroeg
  /// terug. Een Timer loopt in een toets op de nagebootste tijd, en in de app gewoon.
  Timer? _minimum;
  bool _losGevraagd = false;

  @override
  void dispose() {
    _minimum?.cancel();
    super.dispose();
  }

  void _neer() {
    _losGevraagd = false;
    _minimum?.cancel();
    _minimum = Timer(kKnopIngedrukt, () {
      _minimum = null;
      if (_losGevraagd) _zet(false);
    });
    _zet(true);
  }

  void _los() {
    if (_minimum == null) return _zet(false);
    _losGevraagd = true;
  }

  void _weg() {
    _minimum?.cancel();
    _minimum = null;
    _zet(false);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final onPressed = w.onPressed;
    final icoon = w.icoon, label = w.label, tooltip = w.tooltip, teken = w.teken, autofocus = w.autofocus;
    final tvSelectie = isTv && _focus && onPressed != null;
    final kleur = tvSelectie ? kPaarsOpGlas : w.kleur;
    // Op een tv is de ruit plat glas zonder donkere onderlaag; in het lichte thema zijn witte letters
    // daarop onleesbaar ("Afspelen" en "Radio" in de glasproef op de Shield, 18-10-2026). Daar paars,
    // zoals op de pc en de gsm (19-10-2026, "volledig zoals het is op pc en gsm"; het was zwart). De
    // selectie blijft te zien aan het glas dat oplicht.
    final letters = !Thema.licht
        ? Colors.white
        : w._rond
            ? kTekst
            : kAccent;
    final knop = w._rond
        // Een IconButton kent geen onFocusChange: een Focus erom die alleen meekijkt.
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: _opFocus,
            child: IconButton(
              onPressed: onPressed,
              tooltip: tooltip,
              autofocus: autofocus,
              style: IconButton.styleFrom(
                foregroundColor: tvSelectie ? kPaarsOpGlas : letters,
                minimumSize: const Size(44, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: teken ?? Icon(icoon),
            ),
          )
        : FilledButton.icon(
            autofocus: autofocus,
            onFocusChange: _opFocus,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              foregroundColor: kleur ?? letters,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              minimumSize: const Size(64, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onPressed,
            // De kleur ook op het teken zelf. `foregroundColor` kleurt in deze Flutter alleen de
            // letters; het pictogram hield zijn standaardwit, en dan stond er bij een mislukte
            // download een rode tekst naast een wit teken. Niet bij een uitgeschakelde knop: die
            // hoort grijs te worden, en een vaste kleur hier zou dat tegenhouden.
            icon: Icon(icoon, size: 18, color: onPressed == null ? null : kleur),
            label: Text(label!),
          );
    final aan = _in && onPressed != null;
    // Inveren en oplichten. Alleen een schaal en een doorzichtigheid: geen opbouw van de knop zelf
    // per beeld, en in rust (schaal 1, licht 0) geen enkele extra laag.
    return Listener(
      onPointerDown: onPressed == null
          ? null
          : (e) {
              setState(() {
                _plek = e.localPosition;
                _tik++;
              });
              _neer();
            },
      onPointerUp: (_) => _los(),
      onPointerCancel: (_) => _weg(),
      child: AnimatedScale(
        scale: aan ? kKnopVeer : 1,
        duration: aan ? const Duration(milliseconds: 70) : const Duration(milliseconds: 220),
        curve: aan ? Curves.easeOut : Curves.easeOutBack,
        child: Stack(
          children: [
            // Ook op een gsm echt glas (Saber, 18-10-2026: "overal echt glas"); de bewaker zet het terug
            // als het te veel kost. Alleen de tv blijft plat.
            Positioned.fill(child: IgnorePointer(child: glasRuit(plat: isTv))),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: aan ? 1 : 0,
                  duration: aan ? const Duration(milliseconds: 60) : const Duration(milliseconds: 260),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.fromRGBO(255, 255, 255, kKnopLicht),
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                    ),
                  ),
                ),
              ),
            ),
            // De lichtvlek vanaf de vinger: een zachte ronde gloed die uitwaaiert en uitdooft.
            if (_plek != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(999)),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_tik),
                      tween: Tween(begin: 0, end: 1),
                      duration: kKnopVlekDuur,
                      curve: Curves.easeOutCubic,
                      builder: (_, t, __) => t >= 1
                          ? const SizedBox.shrink()
                          : CustomPaint(painter: KnopLichtvlek(_plek!, t)),
                    ),
                  ),
                ),
              ),
            knop,
          ],
        ),
      ),
    );
  }
}

/// De lichtvlek van een ingedrukte glasknop op moment [t] (0 tot 1): rond [plek], groeit van klein naar
/// ruim de knop, en dooft van [kKnopVlekLicht] naar niets.
class KnopLichtvlek extends CustomPainter {
  KnopLichtvlek(this.plek, this.t);
  final Offset plek;
  final double t;

  /// De straal en de felheid op moment [t]. Publiek voor de toets.
  static ({double straal, double licht}) op(Size size, double t) => (
        straal: 12 + (size.longestSide * 1.3 - 12) * t,
        licht: kKnopVlekLicht * (1 - t),
      );

  @override
  void paint(Canvas canvas, Size size) {
    final o = op(size, t);
    if (o.licht <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white.withValues(alpha: o.licht), Colors.white.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: plek, radius: o.straal)),
    );
  }

  @override
  bool shouldRepaint(KnopLichtvlek oud) => oud.t != t || oud.plek != plek;
}

/// Een ruit ONDER een knop die er al is — voor de pictogrammen in een werkbalk.
///
/// **Waarom niet overal [GlasKnop.rond].** De werkbalk van de albumpagina heeft tot negen
/// pictogrammen, elk met een eigen tooltip, een eigen label voor de afstandsbediening, een
/// uitgeschakelde stand, en één met een draaiend wieltje terwijl hij luistert. Die knoppen deden het
/// goed; wat ontbrak was het glas. Dus komt het glas eronder, op de maat van de knop, en blijft de
/// knop zelf zoals hij was.
///
/// **Gecentreerd**, want een `AppBar` rekt zijn acties op tot de volle hoogte van de werkbalk — dan
/// werd de ruit 56 hoog rond een knop van 40. En **met drie punten lucht ernaast**: anders raken de
/// ruitjes elkaar en leest de rij als een ketting.
///
/// **Niet op een televisie.** Daar zet `TvLabelled` een label ónder de knop zodra hij de markering
/// heeft, en een ruit om die twee samen is geen knop meer maar een tegel.
Widget glasInBalk(Widget knop, {bool plat = false}) {
  if (isTv) return knop;
  return Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Stack(
        children: [
          // Een vastgezette werkbalk staat stil: daar mag de lensrand bij.
          Positioned.fill(child: IgnorePointer(child: glasRuit(plat: plat, lens: true))),
          knop,
        ],
      ),
    ),
  );
}

/// De donkere rand bovenaan een beeld dat onder de zwevende balk door loopt.
///
/// Daar staan de pillen, de tellingen en de vensterknoppen, en een foto of hoes is juist bovenaan
/// vaak licht: lucht, een studiowand, een witte hoes.
///
/// **Een plateau over de hoogte van de knoppen, en geen verloop vanaf de rand.** Eerst liep hij van
/// 70 naar 55 procent: het donkerst op de bovenste rij, waar niets staat, en al lichter op de hoogte
/// van de tekst. Bij Usher (11-09-2026, geïnstalleerd en bekeken) stonden de tellingen, het tandwiel
/// en de vensterknoppen daardoor in gedempt grijs op het lichtgrijze studiodoek rechtsboven, en was
/// het sluitkruisje nauwelijks te vinden. Nu houdt hij 85 tot 78 procent tot over het midden van de
/// balk — waar de tekst staat — en komt het beeld pas daaronder terug.
///
/// [naarWaas] zegt waar hij op uitkomt. De artiestkop legt onder de balk zijn eigen verloop, dat op
/// 27 procent zwart begint: dan eindigt de rand daarop, en loopt er geen naad. Heeft het beeld eronder
/// zijn eigen donkering over de volle hoogte, dan eindigt hij doorzichtig — anders telt die donkering
/// in de balk dubbel en staat er op de onderrand alsnog een streep.
///
/// Een `Positioned`: hij hoort als direct kind in de `Stack` van het beeld waar hij bovenop ligt.
///
/// [zacht]: achter de statusbalk van een gsm. Daar staan alleen de klok en een paar pictogrammen, en
/// moet de foto zichtbaar blijven tot de bovenrand (Saber, 19-10-2026: "full immersive"): 55 procent
/// in plaats van 85, oplopend naar het verloop van de kop.
Widget randAchterDeBalk(double hoogte, {bool naarWaas = false, bool zacht = false}) => Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: hoogte,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: zacht
                  ? [
                      paginaWaas(0x8C, donker: Colors.black),
                      paginaWaas(naarWaas ? 0x44 : 0x00, donker: Colors.black),
                    ]
                  : [
                      paginaWaas(0xD9, donker: Colors.black),
                      paginaWaas(0xC7, donker: Colors.black),
                      paginaWaas(naarWaas ? 0x44 : 0x00, donker: Colors.black),
                    ],
              stops: zacht ? const [0, 1] : const [0, .55, 1],
            ),
          ),
        ),
      ),
    );

/// De hoes van een plaat als beeld bovenaan zijn pagina: groot, zacht vervaagd, tot achter de
/// zwevende balk, en onderaan overvloeiend in wat eronder ligt.
///
/// **Waarom dit er is.** De artiestpagina kreeg een foto die tot de bovenrand van het venster loopt,
/// en Saber vroeg daarna (11-09-2026): "zelfde op album pagina en waar het kan" — en koos, van drie
/// voorstellen, de vervaagde hoes. Een album heeft geen foto; zijn hoes is het beeld.
///
/// **Waarom vervaagd en niet scherp.** Een hoes is zelden groter dan 1200 pixels in het vierkant.
/// Uitgesneden tot een kop over een scherm van 2560 breed wordt hij meer dan twee keer opgerekt, en
/// dat ziet er korrelig uit. Vervaagd blijft alleen over wat een hoes van ver ook is: zijn kleuren
/// en zijn grote vlakken. De scherpe hoes staat er naast, op ware grootte.
///
/// **Klein gedecodeerd.** Na deze vervaging is er geen detail meer dat een grotere decodering
/// rechtvaardigt — dezelfde afweging als bij `ArtistBackdrop`, dat op 96 punten decodeert.
///
/// **Donker genoeg** dat een witte titel en het glas erop altijd lezen, ook bij een witte hoes; die
/// donkering hoort bij het beeld en lost er dus mee op.
///
/// **Het lost onderaan op met een masker op het beeld zelf** ([vervloeiing]), in de kleurwas van de
/// albumpagina of gewoon in de achtergrond. Een zwart verloop eroverheen had het beeld donker gemaakt
/// in plaats van het te laten verdwijnen, en dan stond er waar het ophoudt alsnog een rand.
///
/// **Het schuift mee met de pagina** ([rol]): het hoort bij de kop, niet bij het venster.
///
/// **Eén keer gebakken, niet elk beeld opnieuw** ([bakHoesAchtergrond]). Gemeten op 05-10-2026 op
/// Sabers S26, met muziek erbij: scrollen bovenaan een albumpagina miste 10–11 beelden per ronde,
/// dezelfde vegen onderaan dezelfde pagina — waar de vervaagde hoes uit beeld is maar dezelfde
/// glazen knoppen er nog staan — 1 tot 3. Dit stond als een `ImageFiltered` met σ30 onder een
/// `ShaderMask`, en de `RepaintBoundary` die het moest sparen spaart onder Impeller niets: die
/// bewaart geen getekend beeld tussen twee frames, dus elke scrollstap vervaagde ruim een miljoen
/// pixels opnieuw en legde er een masker overheen. Nu wordt vervaging, donkering en uitvloeiing
/// één keer in een klein beeld gebakken, en tekent elke stap alleen dat beeld.
/// Hoe snel de kop achter een albumpagina meeschuift, als deel van de pagina: half zo snel.
const double kParallax = .5;

class HoesAchtergrond extends StatefulWidget {
  /// Zie [_HoesAchtergrondState.gebakken].
  static Listenable get opnieuwGebakken => _HoesAchtergrondState.gebakken;

  const HoesAchtergrond({
    super.key,
    required this.beeld,
    required this.hoogte,
    this.balkRuimte = 0,
    this.rol,
    this.waas,
  });

  /// De waas over de vervaagde hoes; zonder is het [donkering].
  final Color? waas;

  /// De hoes, of null als er (nog) geen is — dan tekent dit niets en blijft de pagina zoals hij was.
  final ImageProvider? beeld;

  /// Hoe ver het beeld reikt, gemeten vanaf de bovenrand van de pagina.
  final double hoogte;

  /// Hoeveel ervan achter de zwevende balk ligt; daar komt [randAchterDeBalk] overheen.
  final double balkRuimte;

  /// De scroller van de pagina, zodat het beeld met de kop mee omhoog gaat.
  final ScrollController? rol;

  /// Van een adres naar een beeld, en niets bij geen adres — voor de online albumpagina.
  static ImageProvider? uitUrl(String? url) =>
      url == null || url.isEmpty ? null : NetworkImage(url);

  /// Hoe sterk de hoes vervaagt, in logische punten.
  static const double sigma = 30;

  /// Te ver uitvergroot, want een vervaging trekt aan de randen het zwart van buiten het beeld naar
  /// binnen.
  static const double uitvergroting = 1.2;

  /// De donkering die mee oplost — zie de klasse: een witte titel moet er altijd op lezen.
  ///
  /// Op licht is het een waas van gebroken wit, om dezelfde reden andersom: daar staat de titel in
  /// donkere letters, en die moeten ook boven een zwarte hoes lezen (Saber, 18-10-2026).
  static Color get donkering => Thema.licht ? const Color(0xB3F3EFE7) : const Color(0xB307080C);

  /// De waas achter Nu speelt: 60 % in plaats van 70 %, dus 40 % hoes in plaats van 30 %.
  ///
  /// Saber, 29-10-2026: "dat de hoes op de achtergrond er iets meer doorkomt, niet veel meer, maar
  /// wil iets meer de kleur zien" — en koos van drie voorbeelden op zijn eigen schermafdruk (Gala,
  /// licht thema) "een tikje meer". 50 % hoes maakte de grijze regels bovenaan ("Speelt op…" en de
  /// albumnaam) net te zwak: 2,95:1 tegen 3,86:1 nu; bij 40 % is dat 3,38:1. Waar de titel en de
  /// knoppen staan verandert niets: daar ligt [hoesUitdoving] er al bijna dicht overheen.
  ///
  /// Alleen hier: bovenaan een albumpagina staan witte letters en glasknoppen op de hoes
  /// ([kGrondDonkereKop] rekent met 70 %).
  static Color get nuSpeeltWaas => Thema.licht ? const Color(0x99F3EFE7) : const Color(0x9907080C);

  /// Het masker: tot iets over de helft het volle beeld, daarna naar niets.
  static const LinearGradient vervloeiing = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.white, Colors.white, Colors.transparent],
    stops: [0, .55, 1],
  );

  /// Hoe breed het gebakken beeld hooguit is, in pixels. Na σ30 is er niets meer dat meer vraagt:
  /// opgerekt over een scherm van 2560 is het nog altijd glad, en het kost geen geheugen van belang.
  static const double gebakkenBreedte = 360;

  @override
  State<HoesAchtergrond> createState() => _HoesAchtergrondState();
}

/// De vervaagde hoes als één beeld: [hoes] als `BoxFit.cover` in een vak van [vak] logische punten,
/// [HoesAchtergrond.uitvergroting] keer uitvergroot rond het midden, vervaagd met
/// [HoesAchtergrond.sigma], [HoesAchtergrond.donkering] erover, en dat alles met
/// [HoesAchtergrond.vervloeiing] naar doorzichtig onderaan.
///
/// [schaal] is het aantal pixels per logisch punt van het resultaat; de vervaging schaalt mee, dus
/// het beeld is op elke schaal hetzelfde, alleen grover of fijner.
///
/// In twee stappen, en dat is met opzet: eerst de vervaging op een doek dat ruim genoeg is om alles
/// te bevatten wat hij nodig heeft, pas dan uitsnijden. Een vervaging binnen een uitsnede vraagt de
/// tekenmotor om zelf te bepalen hoeveel er buiten die uitsnede meedoet, en dat doen Skia en Impeller
/// niet gelijk — dan krijg je donkere randen op het ene toestel en niet op het andere.
Future<ui.Image> bakHoesAchtergrond(ui.Image hoes, {required Size vak, required double schaal, Color? donkering}) async {
  // Bij het vragen vastgelegd en niet pas na het eerste await: wisselt het thema intussen, dan hoort
  // dit beeld nog bij het oude, en vraagt de kop zelf een nieuw.
  final waas = donkering ?? HoesAchtergrond.donkering;
  final w = (vak.width * schaal).ceil().clamp(1, 4096);
  final h = (vak.height * schaal).ceil().clamp(1, 4096);
  final doel = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  final sigma = HoesAchtergrond.sigma * schaal;
  // Drie keer sigma rond het vak: wat verder weg ligt, telt in de vervaging niet meer mee.
  final rand = (sigma * 3).ceil() + 2;

  final eerst = ui.PictureRecorder();
  final c = Canvas(eerst)..translate(rand.toDouble(), rand.toDouble());
  c.saveLayer(doel.inflate(rand.toDouble()),
      Paint()..imageFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
  c
    ..translate(doel.center.dx, doel.center.dy)
    ..scale(HoesAchtergrond.uitvergroting)
    ..translate(-doel.center.dx, -doel.center.dy);
  paintImage(canvas: c, rect: doel, image: hoes, fit: BoxFit.cover, filterQuality: FilterQuality.low);
  c.restore();
  final vervaagd = await eerst.endRecording().toImage(w + 2 * rand, h + 2 * rand);

  try {
    final dan = ui.PictureRecorder();
    final d = Canvas(dan);
    d.saveLayer(doel, Paint());
    d.drawImageRect(vervaagd, doel.shift(Offset(rand.toDouble(), rand.toDouble())), doel,
        Paint()..filterQuality = FilterQuality.low);
    d.drawRect(doel, Paint()..color = waas);
    d.drawRect(doel,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = HoesAchtergrond.vervloeiing.createShader(doel));
    d.restore();
    return await dan.endRecording().toImage(w, h);
  } finally {
    vervaagd.dispose();
  }
}

class _HoesAchtergrondState extends State<HoesAchtergrond> {
  /// Telt elke keer dat ergens een achtergrond klaar gebakken is. Nu speelt schuift als foto open
  /// (`FotoTijdensSchuiven` in main.dart): komt de achtergrond pas na de foto, dan neemt die een nieuwe.
  static final gebakken = ValueNotifier<int>(0);

  ImageStream? _stroom;
  ImageStreamListener? _luisteraar;

  /// De gedecodeerde hoes, klein — zie [_hoesStroom].
  ImageInfo? _hoes;

  /// Het gebakken beeld, en voor welke maat. Bij een andere maat blijft het oude staan tot het
  /// nieuwe klaar is: liever een paar beelden een iets uitgerekte waas dan een knipperende kop.
  ui.Image? _gebakken;
  Size? _gebakkenVoor;
  Size? _gevraagdVoor;

  /// Voor licht of donker gebakken: de waas erin verschilt ([HoesAchtergrond.donkering]).
  bool? _gebakkenLicht;
  bool? _gevraagdLicht;

  /// Welke bakbeurt de laatste is. Een venster dat wordt versleept vraagt er veel achter elkaar, en
  /// zonder dit landt een trage oude beurt als laatste.
  int _beurt = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hoesStroom();
  }

  @override
  void didUpdateWidget(HoesAchtergrond oud) {
    super.didUpdateWidget(oud);
    if (oud.beeld != widget.beeld) _hoesStroom();
    if (oud.waas != widget.waas) _gevraagdVoor = _gebakkenVoor = null;
  }

  /// De hoes op 128 pixels breed: na deze vervaging is er geen detail meer dat een grotere
  /// decodering rechtvaardigt — dezelfde afweging als bij `ArtistBackdrop`.
  void _hoesStroom() {
    final b = widget.beeld;
    final nieuw = b == null ? null : ResizeImage(b, width: 128).resolve(createLocalImageConfiguration(context));
    if (nieuw?.key == _stroom?.key) return;
    _laatStroomLos();
    // De gebakken waas van de vorige hoes blijft staan tot de nieuwe klaar is: in Nu speelt wisselt
    // de hoes terwijl je kijkt, en een leeg tussenbeeld knippert dan over het hele scherm.
    _hoes?.dispose();
    _hoes = null;
    _gebakkenVoor = null;
    _gevraagdVoor = null;
    if (nieuw == null) {
      _gebakken?.dispose();
      _gebakken = null;
    }
    _stroom = nieuw;
    if (nieuw == null) return;
    _luisteraar = ImageStreamListener(
      (info, _) {
        if (!mounted) {
          info.dispose();
          return;
        }
        _hoes?.dispose();
        _hoes = info;
        _gevraagdVoor = null;
        _gebakkenVoor = null;
        setState(() {});
      },
      // Een hoes die niet laadt is geen fout op deze pagina: dan blijft de kop gewoon zonder beeld.
      onError: (_, __) {},
    );
    nieuw.addListener(_luisteraar!);
  }

  void _laatStroomLos() {
    final l = _luisteraar;
    if (l != null) _stroom?.removeListener(l);
    _luisteraar = null;
    _stroom = null;
  }

  void _wisHoes() {
    _hoes?.dispose();
    _hoes = null;
    _gebakken?.dispose();
    _gebakken = null;
    _gebakkenVoor = null;
    _gevraagdVoor = null;
  }

  void _bak(Size vak, double dpr) {
    final hoes = _hoes;
    if (hoes == null || vak.isEmpty || (vak == _gevraagdVoor && _gevraagdLicht == Thema.licht)) return;
    _gevraagdVoor = vak;
    final licht = _gevraagdLicht = Thema.licht;
    final beurt = ++_beurt;
    final schaal = math.min(dpr, HoesAchtergrond.gebakkenBreedte / vak.width);
    final bron = hoes.image.clone();
    bakHoesAchtergrond(bron, vak: vak, schaal: schaal, donkering: widget.waas ?? HoesAchtergrond.donkering).then((beeld) {
      if (!mounted || beurt != _beurt) {
        beeld.dispose();
        return;
      }
      setState(() {
        _gebakken?.dispose();
        _gebakken = beeld;
        _gebakkenVoor = vak;
        _gebakkenLicht = licht;
      });
      gebakken.value++;
    }, onError: (Object _) {}).whenComplete(bron.dispose);
  }

  @override
  void dispose() {
    _laatStroomLos();
    _wisHoes();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Een meetronde zonder achtergrond (meetronde.dart).
    if (widget.beeld == null || zonderVoorMeting('achter')) return const SizedBox.shrink();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final vak = RepaintBoundary(
      child: SizedBox(
        height: widget.hoogte,
        width: double.infinity,
        child: LayoutBuilder(builder: (context, maat) {
          final grootte = Size(maat.maxWidth, widget.hoogte);
          if (grootte != _gebakkenVoor || _gebakkenLicht != Thema.licht) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _bak(grootte, dpr);
            });
          }
          final beeld = _gebakken;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (beeld != null)
                RawImage(image: beeld, fit: BoxFit.fill, filterQuality: FilterQuality.low),
              if (widget.balkRuimte > 0) randAchterDeBalk(widget.balkRuimte),
            ],
          );
        }),
      ),
    );
    final rol = widget.rol;
    return Align(
      alignment: Alignment.topCenter,
      child: rol == null
          ? vak
          : AnimatedBuilder(
              animation: rol,
              child: vak,
              builder: (context, kind) {
                // Nooit omlaag: trek je een lijst voorbij zijn bovenrand, dan blijft het beeld staan.
                //
                // Parallax (Saber, 18-10-2026: "parallax-kop"): het beeld schuift half zo snel als de
                // pagina, dus de kop lijkt dieper te liggen dan wat eroverheen gaat. Niet op een tv
                // en niet bij minder beweging: daar schuift hij gewoon mee, zoals altijd.
                final traag = !isTv && !MediaQuery.disableAnimationsOf(context);
                final f = traag ? kParallax : 1.0;
                final schuif = rol.hasClients ? rol.offset.clamp(0.0, widget.hoogte / f) * f : 0.0;
                return Transform.translate(offset: Offset(0, -schuif), child: kind);
              },
            ),
    );
  }
}


/// Een foto als vervaagde achtergrond over een heel vlak: [bron] als `BoxFit.cover` met [uitlijning],
/// [uitvergroting] keer uitvergroot rond het midden (anders vervaagt de rand naar niets), vervaagd met
/// [sigma] logische punten. [schaal] pixels per punt; de vervaging schaalt mee.
///
/// Hetzelfde recept als [bakHoesAchtergrond], zonder waas en zonder vervloeiing: die tekent wie hem
/// gebruikt er zelf overheen, zodat een themawissel niet opnieuw hoeft te bakken.
Future<ui.Image> bakVervaging(ui.Image bron,
    {required Size vak,
    required double schaal,
    required double sigma,
    double uitvergroting = 1.25,
    Alignment uitlijning = Alignment.topCenter}) async {
  final w = (vak.width * schaal).ceil().clamp(1, 4096);
  final h = (vak.height * schaal).ceil().clamp(1, 4096);
  final doel = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  final s = sigma * schaal;
  final rand = (s * 3).ceil() + 2;
  final eerst = ui.PictureRecorder();
  final c = Canvas(eerst)..translate(rand.toDouble(), rand.toDouble());
  c.saveLayer(doel.inflate(rand.toDouble()), Paint()..imageFilter = ImageFilter.blur(sigmaX: s, sigmaY: s));
  c
    ..translate(doel.center.dx, doel.center.dy)
    ..scale(uitvergroting)
    ..translate(-doel.center.dx, -doel.center.dy);
  paintImage(
      canvas: c, rect: doel, image: bron, fit: BoxFit.cover, alignment: uitlijning, filterQuality: FilterQuality.low);
  c.restore();
  final vervaagd = await eerst.endRecording().toImage(w + 2 * rand, h + 2 * rand);
  try {
    final dan = ui.PictureRecorder();
    Canvas(dan).drawImageRect(vervaagd, doel.shift(Offset(rand.toDouble(), rand.toDouble())), doel,
        Paint()..filterQuality = FilterQuality.low);
    return await dan.endRecording().toImage(w, h);
  } finally {
    vervaagd.dispose();
  }
}

/// Een vervaagde foto die het hele vlak vult, één keer gebakken ([bakVervaging]) in plaats van elk
/// beeld opnieuw vervaagd.
///
/// **Waarom (gsm, 19-10-2026).** De artiestpagina lag op een `ImageFiltered` van σ60 over het hele
/// scherm. Onder Impeller wordt zo'n laag elk beeld opnieuw uitgerekend, ook als hij stilstaat: op de
/// S26 kostte tekenen op die pagina 8,6–9,3 ms per beeld zelfs met de kop uit beeld (andere pagina's
/// 3–6 ms; budget bij 120 Hz 8,3 ms), en Saber voelde het schuiven haperen. Gebakken is het één
/// gewone afbeelding per beeld. Zelfde les als de albumkop op 05-10-2026 ([HoesAchtergrond]).
///
/// Bij een andere maat of een ander beeld blijft het vorige staan tot het nieuwe klaar is.
class GebakkenWaas extends StatefulWidget {
  const GebakkenWaas({
    super.key,
    required this.beeld,
    this.sigma = 60,
    this.uitvergroting = 1.25,
    this.uitlijning = Alignment.topCenter,
  });

  final Uint8List beeld;
  final double sigma;
  final double uitvergroting;
  final Alignment uitlijning;

  /// Op welke breedte de foto gedecodeerd wordt: na σ60 heeft niets er meer aan.
  static const int decodeerBreedte = 96;

  /// Hoe breed het gebakken beeld hooguit is, in pixels (zoals [HoesAchtergrond.gebakkenBreedte]).
  static const double gebakkenBreedte = 360;

  /// Hoeveel bakbeurten er gestart zijn: een toets kijkt hiermee dat er niet elk beeld een begint.
  @visibleForTesting
  static int bakBeurten = 0;

  @override
  State<GebakkenWaas> createState() => _GebakkenWaasState();
}

class _GebakkenWaasState extends State<GebakkenWaas> {
  ImageStream? _stroom;
  ImageStreamListener? _luisteraar;
  ImageInfo? _bron;
  ui.Image? _gebakken;
  Size? _gebakkenVoor;
  Size? _gevraagdVoor;
  int _beurt = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bronStroom();
  }

  @override
  void didUpdateWidget(GebakkenWaas oud) {
    super.didUpdateWidget(oud);
    if (!identical(oud.beeld, widget.beeld) ||
        oud.sigma != widget.sigma ||
        oud.uitvergroting != widget.uitvergroting ||
        oud.uitlijning != widget.uitlijning) {
      _gevraagdVoor = null;
      _gebakkenVoor = null;
      _bronStroom();
    }
  }

  void _bronStroom() {
    final nieuw = ResizeImage(MemoryImage(widget.beeld), width: GebakkenWaas.decodeerBreedte)
        .resolve(createLocalImageConfiguration(context));
    if (nieuw.key == _stroom?.key) return;
    _laatLos();
    _bron?.dispose();
    _bron = null;
    _gevraagdVoor = null;
    _gebakkenVoor = null;
    _stroom = nieuw;
    _luisteraar = ImageStreamListener(
      (info, _) {
        if (!mounted) {
          info.dispose();
          return;
        }
        _bron?.dispose();
        _bron = info;
        _gevraagdVoor = null;
        _gebakkenVoor = null;
        setState(() {});
      },
      // Een foto die niet laadt is geen fout: dan blijft het vlak zonder waas.
      onError: (_, __) {},
    );
    nieuw.addListener(_luisteraar!);
  }

  void _laatLos() {
    final l = _luisteraar;
    if (l != null) _stroom?.removeListener(l);
    _luisteraar = null;
    _stroom = null;
  }

  void _bak(Size vak, double dpr) {
    final bron = _bron;
    if (bron == null || vak.isEmpty || !vak.isFinite || vak == _gevraagdVoor) return;
    _gevraagdVoor = vak;
    GebakkenWaas.bakBeurten++;
    final beurt = ++_beurt;
    final schaal = math.min(dpr, GebakkenWaas.gebakkenBreedte / vak.width);
    final beeld = bron.image.clone();
    bakVervaging(beeld,
            vak: vak,
            schaal: schaal,
            sigma: widget.sigma,
            uitvergroting: widget.uitvergroting,
            uitlijning: widget.uitlijning)
        .then((klaar) {
      if (!mounted || beurt != _beurt) {
        klaar.dispose();
        return;
      }
      setState(() {
        _gebakken?.dispose();
        _gebakken = klaar;
        _gebakkenVoor = vak;
      });
    }, onError: (Object _) {}).whenComplete(beeld.dispose);
  }

  @override
  void dispose() {
    _laatLos();
    _bron?.dispose();
    _gebakken?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return RepaintBoundary(
      child: LayoutBuilder(builder: (context, maat) {
        final vak = maat.biggest;
        if (vak != _gebakkenVoor) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _bak(vak, dpr);
          });
        }
        final g = _gebakken;
        return g == null
            ? const SizedBox.expand()
            : RawImage(
                key: const ValueKey('gebakken-waas'),
                image: g,
                width: vak.width,
                height: vak.height,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.low);
      }),
    );
  }
}
