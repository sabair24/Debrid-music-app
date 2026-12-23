/// Jouw smaak: hoe zwaar een artiest weegt, en waarom. Eén gewicht voor Ontdek, Aanbevolen, Nieuwe releases en wat het
/// taalmodel over je hoort.
///
/// Saber, 23-12-2026: *"is het zo dat men app leert van zich zelf, mijn smaken mijn genres, artiesten die ik veel afspeel, of waar
/// ik heel veel nummers heb?"* Gemeten die dag: de app woog op speelbeurten, en die volgen door Shuffle alles bijna precies het
/// aantal nummers (r = 0,95). Zijn keuzes:
///
/// * zwaar: zelf aantikken of opzoeken, een duim of hartje, veel nummers van die artiest;
/// * licht: uitluisteren — ook op speakers en tv — en zijn Last.fm-geschiedenis van 2017 tot 2023;
/// * NIET: wegdrukken (*"gewoon geen zin op dat moment"*), downloaden of Houden;
/// * niets vervaagt: 2018 telt als vorige week.
///
/// Shuffle, zoeken en de keuze van de radio gebruiken dit niet (ook zijn keuze).
library;

import 'dart:math' as math;

import 'artiest_tags.dart' show Groepsoort, groepenVan, kTaggroepen;
import 'nieuwe_releases.dart' show hoofdartiest;
import 'organize.dart' show artistKey;
import 'radiostijl.dart' show familieVan;

/// Wat je zelf op "Jouw smaak" instelde voor een artiest of een hoek (genre of taal).
enum Sturing {
  meer(1.5),
  minder(.5),
  niet(0);

  const Sturing(this.factor);

  /// Het gewicht maal dit. [niet]: nooit om muziek voor te stellen; je eigen nummers blijven gewoon staan.
  final double factor;

  static Sturing? uit(Object? s) => values.where((x) => x.name == s).firstOrNull;
}

double _log2(num x) => math.log(1 + x) / math.ln2;

/// Het gewicht van een artiest. Logaritmisch, zodat een lange lijst nummers de rest niet wegdrukt.
///
/// Nagerekend op Sabers bibliotheek (23-12-2026): Michael Jackson blijft op 1; Stromae van 16 naar 6, Alicia Keys van 47 naar 15
/// en Tracy Chapman van 95 naar 30, door een hartje of door wat hij vroeger veel draaide.
double smaakGewicht({int nummers = 0, int zelf = 0, int geliefd = 0, int beurten = 0, int vroeger = 0, double factor = 1}) =>
    factor * (1.5 * _log2(nummers) + 2 * _log2(zelf) + 2 * _log2(geliefd) + .5 * _log2(beurten + vroeger));

/// De hoek van een artiest: zijn eerste groep uit de Last.fm-tags (een taal gaat voor, zie [groepenVan]), anders de
/// familie die zijn eigen genres het vaakst noemen, anders "overig". Zo krijgt de Nederlandstalige en de Franse hoek
/// zijn eigen zaden, ook al staat daar in de bestanden alleen "Pop".
String hoekVan(List<String> tags, Iterable<String?> genres) {
  final g = groepenVan(tags, genres);
  if (g.isNotEmpty) return g.first;
  final tel = <String, int>{};
  for (final x in genres) {
    final f = familieVan(x);
    if (f != null) tel[f.name] = (tel[f.name] ?? 0) + 1;
  }
  if (tel.isEmpty) return 'overig';
  final l = tel.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
  return _groepVanFamilie(l.first.key);
}

/// Een familie die ook als tag-groep bestaat, is dezelfde hoek. Gemeten op Sabers bibliotheek (23-12-2026): Rock, Hip-hop en Jazz
/// stonden er elk twee keer in, één keer uit de tags en één keer uit de genres in de bestanden. Wie er één op ⊘ zette, hield de
/// andere.
String _groepVanFamilie(String familie) {
  if (familie == 'latin') return 'Spaans en Latijns';
  final naam = hoekNaam(familie);
  return kTaggroepen.any((g) => g.naam == naam) ? naam : familie;
}

/// Is deze hoek een taal ("Frans"), en geen stijl?
bool hoekIsTaal(String hoek) => kTaggroepen.any((g) => g.naam == hoek && g.soort == Groepsoort.taal);

/// De naam van een hoek op het scherm: een familie heet in de code "popsoul".
String hoekNaam(String hoek) => switch (hoek) {
      'dans' => 'Dance',
      'popsoul' => 'Pop',
      'rock' => 'Rock',
      'hiphop' => 'Hip-hop',
      'reggae' => 'Reggae',
      'jazz' => 'Jazz',
      'klassiek' => 'Klassiek',
      'country' => 'Country en folk',
      'schlager' => 'Schlager en levenslied',
      'overig' => 'Zonder genre',
      _ => hoek,
    };

/// Wat er buiten de bibliotheek en de beurten over je smaak bekend is. Alles op [artistKey].
class SmaakGegevens {
  const SmaakGegevens({
    this.zelf = const {},
    this.vroeger = const {},
    this.artiesten = const {},
    this.hoeken = const {},
    this.tags,
  });

  /// Uit de gedeelde staat van de pc (`LanStateStore.zelfGekozen` en `smaakSturing`).
  factory SmaakGegevens.uitStaat(
    Map<String, Map<String, dynamic>> zelf,
    Map<String, Map<String, dynamic>> sturing, {
    Map<String, int> vroeger = const {},
    List<String> Function(String artiest)? tags,
  }) {
    Map<String, Sturing> van(String soort) => {
          for (final e in sturing.entries)
            if (e.key.startsWith('$soort:'))
              if (Sturing.uit(e.value['v']) case final v?) e.key.substring(soort.length + 1): v,
        };
    return SmaakGegevens(
      zelf: {for (final e in zelf.entries) e.key: (e.value['n'] as num?)?.toInt() ?? 0},
      vroeger: vroeger,
      artiesten: van('artiest'),
      hoeken: van('hoek'),
      tags: tags,
    );
  }

  /// Hoe vaak je iets van hem zelf aantikte, opzocht of er een radio van startte.
  final Map<String, int> zelf;

  /// Hoe vaak je hem vóór deze app draaide (`luistergeschiedenis.dart`).
  final Map<String, int> vroeger;
  final Map<String, Sturing> artiesten;
  final Map<String, Sturing> hoeken;

  /// De tags van een artiest, voor zijn hoek.
  final List<String> Function(String artiest)? tags;

  String hoek(String naam, Iterable<String?> genres) => hoekVan(tags?.call(naam) ?? const [], genres);

  double hoekFactor(String hoek) => hoeken[hoek]?.factor ?? 1;

  /// Wat je over de artiest zelf zei, gaat voor wat je over zijn hoek zei.
  double factor(String naam, String hoek) => artiesten[artistKey(naam)]?.factor ?? hoekFactor(hoek);

  /// De artiesten die je niet meer voorgesteld wil krijgen, als [artistKey].
  Set<String> get niet => {for (final e in artiesten.entries) if (e.value == Sturing.niet) e.key};
}

/// Van wie je zelf iets koos, of null als dat niet te zeggen is. [plek]: wat je aantikte; 0 of -1 kan ook "speel alles" of een
/// shuffle zijn, en dan telt het alleen als de hele rij van één artiest is — anders kreeg wie toevallig bovenaan een
/// afspeellijst staat er elke keer een punt bij.
String? gekozenArtiest(List<String> artiesten, int plek) {
  if (plek >= artiesten.length || artiesten.isEmpty) return null;
  final wie = hoofdartiest(artiesten[plek < 0 ? 0 : plek]);
  final k = artistKey(wie);
  if (k.isEmpty) return null;
  if (plek > 0) return wie;
  return artiesten.every((a) => artistKey(hoofdartiest(a)) == k) ? wie : null;
}

/// Waarom een artiest zwaar weegt, in enkele woorden: "75 nummers · 1 hartje of duim · 3 keer zelf gekozen".
String smaakReden({int nummers = 0, int zelf = 0, int geliefd = 0, int vroeger = 0}) => [
      if (nummers > 0) nummers == 1 ? '1 nummer' : '$nummers nummers',
      if (zelf > 0) zelf == 1 ? '1 keer zelf gekozen' : '$zelf keer zelf gekozen',
      if (geliefd > 0) geliefd == 1 ? '1 hartje of duim' : '$geliefd hartjes en duimen',
      if (vroeger > 0) 'vroeger $vroeger keer gedraaid',
    ].join(' · ');
