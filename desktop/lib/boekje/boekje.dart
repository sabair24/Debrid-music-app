/// Een boekje zoals het op schijf staat, en de vraag naar een boekje.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'paren.dart';

/// Waar een bladzijde vandaan komt. Zonder [vol] is het de hoes van het album zelf.
typedef Herkomst = ({String vol, String gewoon, Helft helft});

/// Vanaf zoveel bladzijden is het een boekje; daaronder is het een vouwblad of een losse hoes.
const kMinsteBladzijden = 4;

/// Geen boekje gevonden: zo lang niet opnieuw zoeken.
const kGeenBoekjeBlijft = Duration(days: 30);

/// Gaat omhoog als een boekje anders samengesteld wordt: de pc kijkt dan elk boekje één keer na.
/// 4: onderkanten van cd's en herhaalde reeksen eruit, verloren bladzijden en achterkanten erbij.
/// 5: het digitale boekje gaat voor, en een bladzijde die twee keer gescand is staat er één keer in.
/// 6: een boekje van een andere plaat gaat weg.
/// 7: altijd het scherpste dat er bestaat, ook van wie de cd helemaal inscande, en bewaard op [kBesteHoogte].
/// 8: op volle grootte, en heeft jouw hoes geen boekje, dan dat van een andere hoes van hetzelfde album.
/// 9: een digitaal blaadje wint niet meer van het hele boekje van de cd. Wat van de scans komt hoeft hiervoor niet over: [kScanRegel].
const kBoekjeRegel = 9;
const kScanRegel = 8;

/// Vanaf deze regel is er geen bladzijde meer verloren gegaan. Dan hoeft een boekje alleen nog opnieuw als er een digitaal is, of
/// als `kijkNa` er iets in vindt dat er niet hoort.
const kSamenRegel = 4;

/// Gaat omhoog als er boekjes gevonden worden die eerder gemist werden: een ouder "geen boekje" telt dan niet meer.
const kZoekRegel = 8;

/// Zo hoog wordt een bladzijde hoogstens bewaard: de volle grootte van een scan op 600 punten per duim (MAYHEM: 2824). Van 70
/// boekjes was er één op de dertig groter, tot 6938; op 3000 zie je daarvan elk drukpuntje nog, en groter past op een gsm niet in het
/// geheugen (02-01-2027).
const kBesteHoogte = 3000;

/// Vanaf hier valt er niets meer te winnen.
const kHoogGenoeg = 2600;

/// Lager dan dit is een bladzijde klein: je leest hem niet vlot.
const kKleineBladzijde = 900;

/// En hieronder is er van kleine letters niets over.
const kTeKlein = 450;

/// Zoveel keer hoger moet een bladzijde zijn om een boekje ervoor in te ruilen.
const kScheeltEcht = 1.2;

/// Hoe hoog een boekje van [nieuw] moet zijn om dat van [oud] te vervangen, dat [hoogte] hoog is. Discogs verkleint elke scan en
/// perst hem samen: even hoog is ergens anders al een stuk scherper (Jon Secada, 02-01-2027: 594 tegen 700).
double minstensHoog(String oud, String nieuw, int hoogte) =>
    oud.startsWith('discogs:') && !nieuw.startsWith('discogs:') ? hoogte.toDouble() : hoogte * kScheeltEcht;

/// Hoeveel bladzijden er minstens moeten zijn om een boekje van [nu] bladzijden in te ruilen. Wat je nu kunt lezen, moet er straks
/// ook zijn. Is het klein, dan mag er een blad minder zijn.
int minstensBladzijden(int nu, int hoogte) => hoogte < kKleineBladzijde ? (nu * .75).ceil() : nu;

/// Geeft een scan van [scan] bladzijden, [hoogte] hoog, duidelijk meer te lezen dan het digitale boekje [d]? Een digitaal boekje gaat
/// voor (Saber, 01-01-2027), maar bij "Thriller" is het een blaadje van vier, en heeft de cd er vierentwintig (02-01-2027).
/// Een brede digitale bladzijde is een opengevouwen blad: de zeven van "Feels Like Home" zijn samen de twaalf van de cd.
bool scanIsVoller(int scan, int hoogte, Boekje d) =>
    hoogte >= kKleineBladzijde && d.bladen.nonNulls.length * (d.breed > 1.2 ? 2 : 1) < scan * .75;

/// Geen enkele bron antwoordde. Dat is geen "er is geen boekje".
class BoekjeStoring implements Exception {
  const BoekjeStoring(this.waar);
  final String waar;
  @override
  String toString() => 'BoekjeStoring: $waar';
}

class BoekjeVraag {
  const BoekjeVraag({
    required this.artiest,
    required this.album,
    this.plaat,
    this.nummers = 0,
    this.mbid,
    this.discogs,
    this.vast = '',
    this.hoes,
  });

  final String artiest, album;

  /// Welke van twee platen met dezelfde naam.
  final String? plaat;
  final int nummers;

  /// De persing die bij dit album hoort: door jou vastgezet, of door de app uitgezocht.
  final String? mbid;
  final int? discogs;

  /// Wat jij vastzette. Alleen dat hoort bij de sleutel: zoekt de app later een andere persing uit, dan blijft het boekje staan.
  final String vast;
  final Uint8List? hoes;

  String get sleutel => sha1.convert(utf8.encode('boekje|$artiest|$album|${plaat ?? ''}|$vast')).toString();
}

class Boekje {
  const Boekje({
    required this.bladen,
    required this.breed,
    required this.bron,
    required this.klaar,
    required this.gekeken,
    required this.versie,
    this.er = const {},
    this.scherp = const {},
    this.helder = const {},
    this.helderKlaar = false,
    this.regel = kBoekjeRegel,
    this.hoog = 0,
  });

  /// Niets gevonden, op [gekeken].
  Boekje.geen(this.gekeken)
      : bladen = const [],
        breed = 1,
        bron = '',
        klaar = true,
        er = const {},
        scherp = const {},
        helder = const {},
        helderKlaar = true,
        regel = kBoekjeRegel,
        hoog = 0,
        versie = 0;

  /// Twee per blad. Null is een lege bladzijde.
  final List<Herkomst?> bladen;

  /// Breedte van een bladzijde, gedeeld door de hoogte.
  final double breed;

  /// `mb:<persing>` of `discogs:<uitgave>`, `ia:<map>` van wie de cd inscande, of `pdf:<uitgave>`.
  final String bron;

  /// Alles geprobeerd: wat er nu niet is, komt niet meer.
  final bool klaar;
  final DateTime gekeken;

  /// Een ander getal bij elk nieuw gemaakt boekje, zodat een toestel zijn oude bladzijden weggooit.
  final int versie;

  /// Welke bladzijden er al staan.
  final Set<int> er;

  /// Welke daarvan niet meer beter worden. Van een dubbele scan staat er eerst een kleine kopie, en dan het origineel.
  final Set<int> scherp;

  /// Van welke bladzijden er een scherpere naast de scan staat ([helderBlad]; boekje/verscherpen.dart).
  final Set<int> helder;

  /// Elke kleine bladzijde is geprobeerd. Wat dan niet in [helder] staat, blijft de scan.
  final bool helderKlaar;

  /// Volgens welke [kBoekjeRegel] dit is samengesteld.
  final int regel;

  /// Hoe hoog de bladzijden bij de bron zijn. Alleen als het net gekozen is; op schijf staat het aan de bladzijden zelf.
  final int hoog;

  bool get bestaat => bladen.isNotEmpty;

  /// Het officiële digitale boekje, geen scans.
  bool get digitaal => bron.startsWith('pdf:');

  /// Al nagekeken volgens de laatste regel die ervoor telt.
  bool get bij => regel == kBoekjeRegel || (regel == kScanRegel && !digitaal);
  bool verlopen(DateTime nu) => !bestaat && nu.difference(gekeken) > kGeenBoekjeBlijft;

  Boekje met({
    double? breed,
    bool? klaar,
    Set<int>? er,
    Set<int>? scherp,
    List<Herkomst?>? bladen,
    Set<int>? helder,
    bool? helderKlaar,
    int? regel,
  }) => Boekje(
      bladen: bladen ?? this.bladen,
      breed: breed ?? this.breed,
      bron: bron,
      klaar: klaar ?? this.klaar,
      gekeken: gekeken,
      versie: versie,
      er: er ?? this.er,
      scherp: scherp ?? this.scherp,
      helder: helder ?? this.helder,
      helderKlaar: helderKlaar ?? this.helderKlaar,
      regel: regel ?? this.regel,
      hoog: hoog);

  static File blad(Directory map, int nr) => File('${map.path}${Platform.pathSeparator}${nr.toString().padLeft(2, '0')}.jpg');

  /// De scherpere van bladzijde [nr], naast de scan: die blijft zoals hij was.
  static File helderBlad(Directory map, int nr) =>
      File('${map.path}${Platform.pathSeparator}${nr.toString().padLeft(2, '0')}.helder.jpg');
  static File _lijst(Directory map) => File('${map.path}${Platform.pathSeparator}boekje.json');

  Map<String, dynamic> toJson() => {
        'v': 1,
        'regel': regel,
        'breed': breed,
        'bron': bron,
        'klaar': klaar,
        'versie': versie,
        'gekeken': gekeken.millisecondsSinceEpoch,
        'scherp': [...scherp],
        if (helder.isNotEmpty) 'helder': [...helder],
        if (helderKlaar) 'helderKlaar': true,
        'bladen': [
          for (final b in bladen) b == null ? null : {'vol': b.vol, 'gewoon': b.gewoon, 'helft': b.helft.name},
        ],
      };

  /// Wat een toestel ervan moet weten: welke bladzijden leeg zijn en welke er al staan, geen adressen.
  /// Met [scherper] ook van welke bladzijden de pc de scherpere toont.
  Map<String, dynamic> voorToestel({bool scherper = true}) => {
        'breed': breed,
        'klaar': klaar,
        'versie': versie,
        'bladen': [for (final (i, b) in bladen.indexed) b == null ? 0 : !er.contains(i) ? 1 : scherp.contains(i) ? 3 : 2],
        if (scherper && helder.isNotEmpty) 'helder': [...helder],
      };

  static Boekje? vanToestel(Map<String, dynamic> j) {
    final l = j['bladen'], breed = j['breed'];
    if (l is! List || breed is! num || l.length.isOdd || l.length > 400) return null;
    return Boekje(
      bladen: [for (final b in l) b == 0 ? null : (vol: '', gewoon: '', helft: Helft.heel)],
      breed: breed.toDouble().clamp(.4, 2.5),
      bron: 'pc',
      klaar: j['klaar'] == true,
      gekeken: DateTime.now(),
      versie: (j['versie'] as num?)?.toInt() ?? 0,
      er: {for (final (i, b) in l.indexed) if (b == 2 || b == 3) i},
      scherp: {for (final (i, b) in l.indexed) if (b == 3) i},
      helder: _nummers(j['helder'], l.length),
    );
  }

  static Set<int> _nummers(Object? l, int n) =>
      {if (l is List) for (final i in l) if (i is num && i >= 0 && i < n) i.toInt()};

  static Future<Boekje?> lees(Directory map) async {
    try {
      final f = _lijst(map);
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map<String, dynamic> || j['v'] != 1) return null;
      final bladen = <Herkomst?>[
        for (final b in j['bladen'] as List)
          b == null
              ? null
              : (vol: b['vol'] as String, gewoon: b['gewoon'] as String, helft: Helft.values.byName(b['helft'] as String)),
      ];
      if (bladen.length.isOdd || (bladen.isEmpty && ((j['regel'] as num?) ?? 0) < kZoekRegel)) return null;
      return Boekje(
        bladen: bladen,
        breed: (j['breed'] as num).toDouble(),
        bron: j['bron'] as String,
        klaar: j['klaar'] == true,
        gekeken: DateTime.fromMillisecondsSinceEpoch((j['gekeken'] as num).toInt()),
        versie: (j['versie'] as num?)?.toInt() ?? 0,
        er: {for (var i = 0; i < bladen.length; i++) if (bladen[i] != null && await blad(map, i).exists()) i},
        scherp: _nummers(j['scherp'], bladen.length),
        helder: _nummers(j['helder'], bladen.length),
        helderKlaar: j['helderKlaar'] == true,
        regel: (j['regel'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> schrijf(Directory map) async {
    await map.create(recursive: true);
    final f = _lijst(map), deel = File('${f.path}.deel');
    await deel.writeAsString(jsonEncode(toJson()));
    await deel.rename(f.path);
  }
}
